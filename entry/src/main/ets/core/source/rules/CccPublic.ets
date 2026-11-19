import cryptoFramework from '@ohos.security.cryptoFramework';
import util from '@ohos.util';
import { PageDescriptor } from '../../domain/Models';
import { SourceChapter } from '../SourceAdapterContracts';
import { fetchText, LegadoRequestSpec, RequestCancellation } from './LegadoHttp';

const API: string = 'https://api.creative-comic.tw';
const MEDIA: string = 'https://storage.googleapis.com/ccc-www/fs/chapter_content/encrypt/';
const DESCRIPTOR: RegExp = /^ccc-public:\/\/book\/([1-9]\d{0,9})\/chapter\/([1-9]\d{0,9})\/page\/([1-9]\d{0,9})$/;
const MAX_BYTES: number = 5 * 1024 * 1024;
interface Chapter { id?: number; name?: string; vol_name?: string; is_free?: number; sales_plan?: number; online_at?: string; }
interface CatalogData { chapters?: Chapter[]; }
interface CatalogResponse { code?: number; data?: CatalogData; }
interface Page { id?: number; }
interface ReaderChapter { id?: number; book?: number; is_free?: number; sales_plan?: number; proportion?: Page[]; }
interface ReaderData { chapter?: ReaderChapter; }
interface ReaderResponse { code?: number; data?: ReaderData; }
interface KeyData { key?: string; }
interface KeyResponse { code?: number; data?: KeyData; }
export type CccBinaryFetch = (address: string) => Promise<ArrayBuffer>;

function positiveId(value: number | undefined): boolean {
  return typeof value === 'number' && Number.isSafeInteger(value) && value > 0 && value <= 9999999999;
}
function bookId(address: string): number {
  const path: string = address.startsWith(API + '/') ? address.substring(API.length) : address;
  const match: RegExpExecArray | null = /^\/book\/([1-9]\d{0,9})\/info$/.exec(path);
  if (!match) throw new Error('CCC 官方作品地址无效');
  return Number(match[1]);
}
function chapterId(address: string, book: number): number {
  const match: RegExpExecArray | null = /^\/book\/([1-9]\d{0,9})\/chapter\/([1-9]\d{0,9})$/.exec(address);
  if (!match || Number(match[1]) !== book) throw new Error('CCC 章节不属于作品');
  return Number(match[2]);
}
function freeChapter(chapter: Chapter | ReaderChapter): boolean {
  return chapter.is_free === 1 || chapter.sales_plan === 0;
}
async function text(path: string, cancellation?: RequestCancellation): Promise<string> {
  cancellation?.throwIfCancelled();
  const headers: Record<string, string> = { 'device': 'web_desktop', 'uuid': 'null', 'Accept': 'application/json', 'Referer': 'https://www.creative-comic.tw/' };
  const address: string = API + path;
  const response = await fetchText(new LegadoRequestSpec(address, 'GET', headers, ''), undefined,
    (origin: string): boolean => origin === API);
  cancellation?.throwIfCancelled();
  if (response.url !== address) throw new Error('CCC 官方接口重定向无效');
  return response.body;
}
async function catalog(book: number, cancellation?: RequestCancellation): Promise<Chapter[]> {
  const response: CatalogResponse = JSON.parse(await text(`/book/${book}/chapter`, cancellation)) as CatalogResponse;
  const entries: Chapter[] | undefined = response.data?.chapters;
  if (response.code !== 0 || !Array.isArray(entries) || entries.length === 0 || entries.length > 2000) {
    throw new Error('CCC 官方章节目录无效');
  }
  const seen: Set<number> = new Set<number>();
  for (const entry of entries) {
    if (!positiveId(entry.id) || seen.has(entry.id as number) || typeof entry.name !== 'string' || !entry.name.trim()) {
      throw new Error('CCC 目录章节标识无效或重复');
    }
    seen.add(entry.id as number);
  }
  return entries;
}
async function reader(book: number, chapter: number, cancellation?: RequestCancellation): Promise<Page[]> {
  const entry: Chapter | undefined = (await catalog(book, cancellation)).find((item: Chapter): boolean => item.id === chapter);
  if (!entry || !freeChapter(entry)) throw new Error('CCC 此章节需授权，游客不可读取');
  const response: ReaderResponse = JSON.parse(await text(`/book/chapter/${chapter}`, cancellation)) as ReaderResponse;
  const result: ReaderChapter | undefined = response.data?.chapter;
  const pages: Page[] | undefined = result?.proportion;
  if (response.code !== 0 || result?.id !== chapter || result.book !== book || !freeChapter(result) ||
    !Array.isArray(pages) || pages.length === 0 || pages.length > 1000) throw new Error('CCC 游客阅读权限或页图数据无效');
  const seen: Set<number> = new Set<number>();
  for (const page of pages) {
    if (!positiveId(page.id) || seen.has(page.id as number)) throw new Error('CCC 公开页图标识无效或重复');
    seen.add(page.id as number);
  }
  return pages;
}
export async function readCccChapters(address: string): Promise<SourceChapter[]> {
  const book: number = bookId(address);
  return (await catalog(book)).map((entry: Chapter, index: number): SourceChapter => ({
    remoteId: `/book/${book}/chapter/${entry.id}`,
    name: `${entry.vol_name ?? ''} ${entry.name}${freeChapter(entry) ? '' : '（需授权）'}`.trim(),
    chapterNumber: index + 1, url: `https://www.creative-comic.tw/zh/reader_comic/${entry.id}`
  })).reverse();
}
export async function readCccPages(address: string, chapterAddress: string): Promise<PageDescriptor[]> {
  const book: number = bookId(address);
  const chapter: number = chapterId(chapterAddress, book);
  return (await reader(book, chapter)).map((page: Page, index: number): PageDescriptor => ({
    index, url: `ccc-public://book/${book}/chapter/${chapter}/page/${page.id}`
  }));
}
export function isCccPublicImage(address: string): boolean { return DESCRIPTOR.test(address); }
function decodeHex(value: string): Uint8Array {
  const bytes: Uint8Array = new Uint8Array(value.length / 2);
  for (let index: number = 0; index < bytes.length; index++) bytes[index] = parseInt(value.substring(index * 2, index * 2 + 2), 16);
  return bytes;
}
async function decrypt(bytes: Uint8Array, material: Uint8Array, ivBytes: Uint8Array): Promise<Uint8Array> {
  const key = await cryptoFramework.createSymKeyGenerator('AES256').convertKey({ data: material });
  const cipher = cryptoFramework.createCipher('AES256|CBC|PKCS7');
  const iv: cryptoFramework.IvParamsSpec = { algName: 'IvParamsSpec', iv: { data: ivBytes } };
  await cipher.init(cryptoFramework.CryptoMode.DECRYPT_MODE, key, iv);
  return (await cipher.doFinal({ data: bytes })).data;
}
export async function readCccPublicImage(address: string, binary: CccBinaryFetch,
  cancellation?: RequestCancellation): Promise<ArrayBuffer> {
  const match: RegExpExecArray | null = DESCRIPTOR.exec(address);
  if (!match) throw new Error('CCC 图片描述地址无效');
  const book: number = Number(match[1]), chapter: number = Number(match[2]), page: number = Number(match[3]);
  const pages: Page[] = await reader(book, chapter, cancellation);
  if (!pages.some((item: Page): boolean => item.id === page)) throw new Error('CCC 图片不属于公开章节');
  const response: KeyResponse = JSON.parse(await text(`/book/chapter/image/${page}`, cancellation)) as KeyResponse;
  const wrapped: string | undefined = response.data?.key;
  if (response.code !== 0 || typeof wrapped !== 'string' || wrapped.length === 0 || wrapped.length > 4096 ||
    !/^[A-Za-z0-9+/]+={0,2}$/.test(wrapped)) throw new Error('CCC 官方免费图片材料无效');
  const digest = cryptoFramework.createMd('SHA512');
  await digest.update({ data: new util.TextEncoder().encodeInto('freeforccc2020reading') });
  const guest: Uint8Array = (await digest.digest()).data;
  const base64 = new util.Base64Helper();
  const material: string = util.TextDecoder.create('utf-8').decodeToString(
    await decrypt(base64.decodeSync(wrapped), guest.slice(0, 32), guest.slice(15, 31)));
  const pair: RegExpExecArray | null = /^([a-f0-9]{64}):([a-f0-9]{32})$/i.exec(material);
  if (!pair) throw new Error('CCC 官方免费图片材料格式无效');
  cancellation?.throwIfCancelled();
  const body: ArrayBuffer = await binary(`${MEDIA}${page}/2`);
  cancellation?.throwIfCancelled();
  if (body.byteLength === 0 || body.byteLength > MAX_BYTES || body.byteLength % 16 !== 0) throw new Error('CCC 图片封装无效');
  const data: string = util.TextDecoder.create('utf-8').decodeToString(
    await decrypt(new Uint8Array(body), decodeHex(pair[1]), decodeHex(pair[2])));
  const image: RegExpExecArray | null = /^data:image\/(?:jpeg|png|webp);base64,([A-Za-z0-9+/\r\n]+={0,2})$/.exec(data);
  if (!image) throw new Error('CCC 免费图片内容无效');
  const bytes: Uint8Array = base64.decodeSync(image[1].replace(/[\r\n]/g, ''));
  if (bytes.length === 0 || bytes.length > MAX_BYTES) throw new Error('CCC 免费图片大小无效');
  cancellation?.throwIfCancelled();
  return bytes.slice().buffer as ArrayBuffer;
}
