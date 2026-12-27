import { PageDescriptor } from '../../domain/Models';
import { SourceChapter } from '../SourceAdapterContracts';
import { fetchText, RequestCancellation, getSourceUserAgent, LegadoRequestSpec, originOf, parseHttpUrl, resolveUrl } from './LegadoHttp';

const ORIGIN: string = 'https://api.2026copy.com';
const PAGE_SIZE: number = 500;
const MAX_CHAPTERS: number = 20000;
const MAX_IMAGES: number = 1000;
const PATH_WORD: string = '[A-Za-z0-9_-]+';
const UUID: string = '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}';
const BOOK_URL: RegExp = new RegExp('^https://api\\.2026copy\\.com/api/v3/comic2/(' + PATH_WORD + ')(?:\\?platform=1)?$');
const CHAPTER_URL: RegExp = new RegExp('^https://api\\.2026copy\\.com/api/v3/comic/(' + PATH_WORD + ')/chapter2/(' + UUID + ')\\?platform=1$', 'i');
const GROUP: RegExp = new RegExp('^' + PATH_WORD + '$');
const CHAPTER_ID: RegExp = new RegExp('^' + UUID + '$', 'i');

interface CopyResponse { readonly code: number; readonly results: Object; }
interface CopyGroup { readonly path_word: string; readonly count: number; readonly name: string; }
interface CopyBook { readonly groups: Record<string, CopyGroup>; }
interface CopyChapter {
  readonly uuid: string;
  readonly comic_path_word: string;
  readonly name: string;
  readonly datetime_created?: string;
}
interface CopyChapterList { readonly total: number; readonly offset: number; readonly list: CopyChapter[]; }
interface CopyImage { readonly url: string; }
interface CopyImageChapter {
  readonly uuid: string;
  readonly comic_path_word: string;
  readonly size: number;
  readonly contents: CopyImage[];
  readonly words: number[];
}
interface CopyPages {
  readonly is_lock: boolean;
  readonly is_banned: boolean;
  readonly chapter: CopyImageChapter;
}
interface OrderedImage { readonly position: number; readonly url: string; }

export class CopymangaPublicClient {
  private readonly headers: Record<string, string>;

  private readonly cancellation?: RequestCancellation;

  constructor(headers: Record<string, string>, cancellation?: RequestCancellation) {
    this.cancellation = cancellation;
    const requestHeaders: Record<string, string> = {};
    requestHeaders['User-Agent'] = headers['User-Agent'] ?? getSourceUserAgent();
    requestHeaders['Referer'] = ORIGIN + '/';
    requestHeaders['platform'] = '1';
    requestHeaders['version'] = '2026.10.16';
    requestHeaders['webp'] = '1';
    this.headers = requestHeaders;
  }

  async getChapters(remoteId: string): Promise<SourceChapter[]> {
    const book: RegExpExecArray | null = BOOK_URL.exec(resolveUrl(ORIGIN, remoteId));
    if (!book) throw new Error('拷贝漫画作品地址无效');
    const path: string = book[1];
    const detail = await this.request('/api/v3/comic2/' + path + '?platform=1') as CopyBook;
    if (!detail.groups || typeof detail.groups !== 'object' || Array.isArray(detail.groups)) throw new Error('拷贝漫画章节分组无效');
    const groups: CopyGroup[] = Object.keys(detail.groups).map((key: string): CopyGroup => detail.groups[key]);
    if (groups.length === 0 || groups.length > 32) throw new Error('拷贝漫画章节分组数量无效');
    let expected: number = 0;
    const groupNames: Set<string> = new Set<string>();
    for (const group of groups) {
      if (!group || typeof group.path_word !== 'string' || typeof group.name !== 'string' || !GROUP.test(group.path_word) || !Number.isSafeInteger(group.count) || group.count < 0 || groupNames.has(group.path_word)) {
        throw new Error('拷贝漫画章节分组格式无效');
      }
      groupNames.add(group.path_word);
      expected += group.count;
    }
    if (expected > MAX_CHAPTERS) throw new Error('拷贝漫画目录超过支持的20000章，请等待分组浏览支持');
    const chapters: SourceChapter[] = [];
    const seen: Set<string> = new Set<string>();
    for (const group of groups) {
      let offset: number = 0;
      while (offset < group.count) {
        const page = await this.request('/api/v3/comic/' + path + '/group/' + group.path_word + '/chapters?limit=' + PAGE_SIZE + '&offset=' + offset) as CopyChapterList;
        if (page.total !== group.count || page.offset !== offset || !Array.isArray(page.list) || page.list.length === 0 ||
          page.list.length > PAGE_SIZE || offset + page.list.length > page.total) throw new Error('拷贝漫画目录数量变化或分页不完整，请刷新重试');
        for (const row of page.list) {
          if (!row || !CHAPTER_ID.test(row.uuid) || row.comic_path_word !== path || typeof row.name !== 'string' || seen.has(row.uuid)) {
            throw new Error('拷贝漫画章节归属或标识无效');
          }
          seen.add(row.uuid);
          const address: string = '/api/v3/comic/' + path + '/chapter2/' + row.uuid + '?platform=1';
          const uploaded: number = Date.parse(row.datetime_created ?? '');
          chapters.push({ remoteId: address, url: ORIGIN + address,
            name: group.path_word === 'default' ? row.name : group.name + ' - ' + row.name,
            chapterNumber: chapters.length + 1, dateUploaded: Number.isFinite(uploaded) ? uploaded : undefined });
        }
        offset += page.list.length;
      }
    }
    if (chapters.length !== expected) throw new Error('拷贝漫画目录不完整');
    return chapters;
  }

  async getPages(remoteId: string, chapterId: string): Promise<PageDescriptor[]> {
    const book: RegExpExecArray | null = BOOK_URL.exec(resolveUrl(ORIGIN, remoteId));
    const chapter: RegExpExecArray | null = CHAPTER_URL.exec(resolveUrl(ORIGIN, chapterId));
    if (!book || !chapter || book[1] !== chapter[1]) throw new Error('拷贝漫画章节与作品不匹配');
    const data = await this.request('/api/v3/comic/' + chapter[1] + '/chapter2/' + chapter[2] + '?platform=1') as CopyPages;
    if (data.is_lock !== false || data.is_banned !== false) throw new Error('拷贝漫画当前章节不支持游客读取');
    const info: CopyImageChapter = data.chapter;
    if (!info || info.uuid !== chapter[2] || info.comic_path_word !== book[1] || !Number.isSafeInteger(info.size) ||
      info.size < 1 || info.size > MAX_IMAGES || !Array.isArray(info.contents) || !Array.isArray(info.words) ||
      info.contents.length !== info.size || info.words.length !== info.size) throw new Error('拷贝漫画页图未返回完整章节');
    const positions: Set<number> = new Set<number>();
    const images: OrderedImage[] = info.contents.map((image: CopyImage, index: number): OrderedImage => {
      const position: number = info.words[index];
      if (!Number.isSafeInteger(position) || position < 0 || position >= info.size || positions.has(position)) throw new Error('拷贝漫画页图排序无效');
      positions.add(position);
      const url = parseHttpUrl(image.url);
      if (!/^https:\/\/[a-z0-9]+\.mangafunb\.fun$/.test(url.origin)) throw new Error('拷贝漫画页图来源无效');
      return { position, url: url.href };
    });
    images.sort((left: OrderedImage, right: OrderedImage): number => left.position - right.position);
    const headers: Record<string, string> = {};
    headers['Referer'] = ORIGIN + '/';
    headers['User-Agent'] = this.headers['User-Agent'];
    return images.map((image: OrderedImage, index: number): PageDescriptor => ({ index, url: image.url, headers }));
  }

  private async request(path: string): Promise<Object> {
    const address: string = ORIGIN + path;
    const response = await fetchText(new LegadoRequestSpec(address, 'GET', this.headers, ''), undefined,
      (origin: string): boolean => origin === ORIGIN, undefined, undefined, this.cancellation);
    if (originOf(response.url) !== ORIGIN || response.url !== address) throw new Error('拷贝漫画接口来源无效');
    const parsed = JSON.parse(response.body) as CopyResponse;
    if (parsed.code !== 200 || !parsed.results || typeof parsed.results !== 'object') throw new Error('拷贝漫画公开接口返回错误');
    return parsed.results;
  }
}
