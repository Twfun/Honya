import { SourceChapter } from '../SourceAdapterContracts';

const API: string = 'https://api.globalcomix.com';
const UUID: string = '[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}';
const READER: RegExp = new RegExp('^/v1/readV2/(' + UUID + ')$');
interface Meta { code?: number; user_id?: number; }
interface Paging { page?: number; per_page?: number; total_pages?: number; total_results?: number; }
interface Page { id?: number; release_id?: number; comic_id?: number; lang_id?: string; order?: number; is_active?: number; is_page_paid?: boolean; display_paid_access_block?: boolean; desktop_image_url?: string; }
interface Release { id?: number; key?: string; comic_id?: number; comic_slug?: string; lang_id?: string; title?: string; chapter?: string; order?: number; premium_only?: number; is_free?: boolean; is_public_now?: boolean; is_open?: number; is_published?: number; is_deleted?: number; page_count?: number; page_objects?: Page[]; }
interface CatalogPayload { results?: Release[]; pagination?: Paging; }
interface CatalogResponse { meta?: Meta; payload?: CatalogPayload; error?: Object | null; }
interface ReaderPayload { results?: Release; }
interface ReaderResponse { meta?: Meta; payload?: ReaderPayload; error?: Object | null; }
function anonymous(meta: Meta | undefined, error: Object | null | undefined): boolean {
  return meta?.code === 200 && meta.user_id === 0 && (error === undefined || error === null);
}
function eligible(release: Release): boolean {
  return release.is_free === true && release.premium_only === 0 && release.is_public_now === true &&
    release.is_open === 1 && release.is_published === 1 && release.is_deleted === 0;
}
function validId(id: number | undefined): boolean { return typeof id === 'number' && Number.isSafeInteger(id) && id > 0; }
function relative(address: string): string { return address.startsWith(API + '/') ? address.substring(API.length) : address; }
export function readGlobalComixChapters(body: string, address: string): SourceChapter[] {
  const match: RegExpExecArray | null = /^\/v1\/comics\/([1-9]\d{0,9})\/releases\?lang_id=cn&all=true$/.exec(relative(address));
  if (!match) throw new Error('GlobalComix 中文目录地址无效');
  const comic: number = Number(match[1]);
  const response: CatalogResponse = JSON.parse(body) as CatalogResponse;
  const entries: Release[] | undefined = response.payload?.results;
  const paging: Paging | undefined = response.payload?.pagination;
  if (!anonymous(response.meta, response.error) || !Array.isArray(entries) || entries.length === 0 || entries.length > 9999 ||
    paging?.page !== 1 || paging.total_pages !== 1 || paging.total_results !== entries.length ||
    typeof paging.per_page !== 'number' || paging.per_page < entries.length) throw new Error('GlobalComix 游客目录不完整或无效');
  const seen: Set<string> = new Set<string>();
  const keyPattern: RegExp = new RegExp('^' + UUID + '$');
  return entries.map((entry: Release, index: number): SourceChapter => {
    if (!validId(entry.id) || entry.comic_id !== comic || entry.lang_id !== 'cn' || typeof entry.key !== 'string' ||
      !keyPattern.test(entry.key) || seen.has(entry.key)) throw new Error('GlobalComix 中文章节标识无效或重复');
    seen.add(entry.key);
    const name: string = [entry.chapter ? `Ch.${entry.chapter}` : '', entry.title ?? ''].filter((part: string): boolean => part.trim().length > 0).join(' - ');
    if (!name) throw new Error('GlobalComix 章节名称无效');
    const number: number = Number(entry.chapter);
    return { remoteId: `/v1/readV2/${entry.key}`, name: name + (eligible(entry) ? '' : '（需授权）'),
      chapterNumber: Number.isFinite(number) && number > 0 ? number : index + 1, url: `https://globalcomix.com/read/${entry.key}` };
  });
}
function publicMediaUrl(address: string, comic: number): string {
  if (address.length > 8192) throw new Error('GlobalComix 图片地址过长');
  const match: RegExpExecArray | null = /^https:\/\/globalcomix-comics-assets-files-desktop\.nyc3\.cdn\.digitaloceanspaces\.com\/([A-Za-z0-9_./-]+\.(?:jpe?g|png|webp))\?([^#]+)$/.exec(address);
  if (!match || !match[1].startsWith(`${comic}/`) || match[1].split('/').some((part: string): boolean => part === '.' || part === '..')) {
    throw new Error('GlobalComix 官方图片域名或路径无效');
  }
  const params: Map<string, string> = new Map<string, string>();
  for (const field of match[2].split('&')) {
    const index: number = field.indexOf('=');
    if (index <= 0) throw new Error('GlobalComix 图片签发参数无效');
    const name: string = field.substring(0, index);
    if (params.has(name)) throw new Error('GlobalComix 图片签发参数重复');
    params.set(name, field.substring(index + 1));
  }
  const expected: string[] = ['X-Amz-Algorithm', 'X-Amz-Credential', 'X-Amz-Date', 'X-Amz-Expires', 'X-Amz-SignedHeaders', 'X-Amz-Signature'];
  const expires: number = Number(params.get('X-Amz-Expires'));
  if (params.size !== expected.length || expected.some((key: string): boolean => !params.get(key)) ||
    params.get('X-Amz-Algorithm') !== 'AWS4-HMAC-SHA256' || params.get('X-Amz-SignedHeaders') !== 'host' ||
    !/^\d{8}T\d{6}Z$/.test(params.get('X-Amz-Date') ?? '') || !/^[a-f0-9]{64}$/i.test(params.get('X-Amz-Signature') ?? '') ||
    !Number.isSafeInteger(expires) || expires <= 0 || expires > 604800) throw new Error('GlobalComix 官方图片签发格式无效');
  return address;
}
export function readGlobalComixPages(body: string, bookAddress: string, chapterAddress: string, responseAddress: string): string[] {
  const book: RegExpExecArray | null = /^\/v1\/read\/([a-z0-9][a-z0-9-]{0,180})$/.exec(relative(bookAddress));
  const chapter: RegExpExecArray | null = READER.exec(relative(chapterAddress));
  if (!book || !chapter || responseAddress !== API + relative(chapterAddress)) throw new Error('GlobalComix 阅读地址无效');
  const response: ReaderResponse = JSON.parse(body) as ReaderResponse;
  const release: Release | undefined = response.payload?.results;
  const pages: Page[] | undefined = release?.page_objects;
  if (!anonymous(response.meta, response.error) || !release || !eligible(release) || release.key !== chapter[1] ||
    release.comic_slug !== book[1] || release.lang_id !== 'cn' || !validId(release.id) || !validId(release.comic_id) ||
    typeof release.page_count !== 'number' || !Number.isSafeInteger(release.page_count) || !Array.isArray(pages) || pages.length === 0 || pages.length > 1000 ||
    release.page_count !== pages.length) throw new Error('GlobalComix 游客无权完整阅读或页数不完整');
  const seen: Set<number> = new Set<number>();
  return pages.map((page: Page, index: number): string => {
    if (!validId(page.id) || seen.has(page.id as number) || page.release_id !== release.id || page.comic_id !== release.comic_id ||
      page.lang_id !== 'cn' || page.is_active !== 1 || page.is_page_paid !== false || page.display_paid_access_block !== false ||
      page.order !== index + 1 || typeof page.desktop_image_url !== 'string') throw new Error('GlobalComix 此页非游客完整免费或顺序无效');
    seen.add(page.id as number);
    return publicMediaUrl(page.desktop_image_url, release.comic_id as number);
  });
}
