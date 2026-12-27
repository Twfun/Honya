import { PageDescriptor } from '../../domain/Models';
import { SourceChapter } from '../SourceAdapterContracts';
import { fetchText, LegadoRequestSpec, RequestCancellation } from './LegadoHttp';

export const UTIFA_ORIGIN: string = 'https://bx.yaimer.com';
export const UTIFA_MEDIA_ORIGIN: string = 'https://my.microsoftpersonalcontent.com';
export const UTIFA_PAGE: string = 'utifa-public://';
const WORK = /^\/api\/manga\/common\/get\?id=([1-9]\d{0,14})$/;
const CHAPTER = /^\/api\/manga\/common\/getChapterList\?chapterId=([1-9]\d{0,14})$/;
const PAGE = /^utifa-public:\/\/([1-9]\d{0,14})\/([1-9]\d{0,14})\/([1-9]\d{0,3})$/;
const MEDIA = /^\/drive\/file\/stream\/(?:oc|gd)\/[A-Za-z0-9._!%()\-\/]+\.(?:jpe?g|png|webp|avif)\?se=(\d{10})&scope=[A-Za-z0-9_%\-]+&sig=[A-Za-z0-9_\-]{43}$/i;

interface UtifaReply<T> { code: number; data?: T; }
interface UtifaWork { id: number; chapters: UtifaChapter[]; }
interface UtifaChapter { id: number; mangaId: number; title: string; updateTime: string; }
interface UtifaReader { mangaId: number; chapterId: number; chapters: UtifaFile[]; }
interface UtifaFile { url: string; encrypt: boolean; }
interface UtifaPages { urls: string[]; expires: number; }
interface UtifaQuery { pageNum: number; pageSize: number; keyword?: string; orderBy: string; order: string; }

const saved = new Map<string, UtifaPages>();
const loading = new Map<string, Promise<UtifaPages>>();

export function utifaLookup(query: string, page: number, recent: boolean): LegadoRequestSpec {
  const request: UtifaQuery = { pageNum: page, pageSize: 24, keyword: query || undefined,
    orderBy: recent ? 'updateTime' : 'views', order: 'desc' };
  return new LegadoRequestSpec(UTIFA_ORIGIN + '/api/manga/common/list', 'POST', {
    'Content-Type': 'application/json', 'Accept': 'application/json', 'Referer': UTIFA_ORIGIN + '/'
  }, JSON.stringify(request));
}

export function utifaHasMore(payload: Object | undefined, page: number): boolean {
  const value = payload as UtifaReply<Record<string, number>> | undefined;
  const last: number = value?.data?.['pages'] ?? -1;
  if (value?.code !== 1000 || value.data?.['current'] !== page || !Number.isSafeInteger(last) || last < 0) {
    throw new Error('Utifa 官方目录页码无效');
  }
  return last > page;
}

export function readUtifaChapters(remoteId: string, payload: Object | undefined): SourceChapter[] {
  const id: number = Number(WORK.exec(remoteId)?.[1]);
  const result = payload as UtifaReply<UtifaWork> | undefined;
  const chapters = result?.data?.chapters;
  if (result?.code !== 1000 || !id || result.data?.id !== id || !Array.isArray(chapters) || chapters.length > 2000) {
    throw new Error('Utifa 官方章目无效');
  }
  const seen = new Set<number>();
  return chapters.map((chapter: UtifaChapter, index: number): SourceChapter => {
    if (chapter.mangaId !== id || !Number.isSafeInteger(chapter.id) || chapter.id < 1 ||
      typeof chapter.title !== 'string' || !chapter.title.trim() || seen.has(chapter.id)) throw new Error('Utifa 章节归属无效');
    seen.add(chapter.id);
    const timestamp = Date.parse(chapter.updateTime);
    return { remoteId: '/api/manga/common/getChapterList?chapterId=' + chapter.id, name: chapter.title,
      chapterNumber: index + 1, url: `${UTIFA_ORIGIN}/manga/chapter/${chapter.id}`,
      dateUploaded: Number.isFinite(timestamp) ? timestamp : undefined };
  }).reverse();
}

function rememberUtifaPages(work: string, chapter: string, payload: Object | undefined): UtifaPages {
  const result = payload as UtifaReply<UtifaReader> | undefined;
  const pages = result?.data?.chapters;
  if (result?.code !== 1000 || result.data?.mangaId !== Number(work) || result.data?.chapterId !== Number(chapter) ||
    !Array.isArray(pages) || pages.length < 1 || pages.length > 2000) throw new Error('Utifa 官方页序或章节归属无效');
  let expires: number = Date.now() + 25 * 60 * 1000;
  const paths = new Set<string>();
  const urls = pages.map((file: UtifaFile): string => {
    const media = typeof file.url === 'string' ? MEDIA.exec(file.url) : null;
    if (file.encrypt !== false || !media || file.url.length > 4096) throw new Error('Utifa 游客图片格式无效');
    const path = file.url.split('?')[0];
    if (paths.has(path) || /%(?:2e|00)/i.test(path) || /(?:^|\/)(?:\.{1,2})(?:\/|$)|%2f|%5c/i.test(path)) throw new Error('Utifa 页图路径无效');
    paths.add(path);
    expires = Math.min(expires, Number(media[1]) * 1000 - 10000);
    return UTIFA_ORIGIN + '/api' + file.url;
  });
  const key = `${work}/${chapter}`;
  if (expires <= Date.now()) throw new Error('Utifa 图片地址已过期，请刷新');
  saved.delete(key);
  if (saved.size >= 8) saved.delete(saved.keys().next().value);
  const verified: UtifaPages = { urls, expires };
  saved.set(key, verified);
  return verified;
}

export function readUtifaPages(remoteId: string, chapterId: string, payload: Object | undefined): PageDescriptor[] {
  const work = WORK.exec(remoteId)?.[1];
  const chapter = CHAPTER.exec(chapterId)?.[1];
  if (!work || !chapter) throw new Error('Utifa 作品或章节地址无效');
  return rememberUtifaPages(work, chapter, payload).urls.map((_url: string, index: number): PageDescriptor => ({
    index, url: `${UTIFA_PAGE}${work}/${chapter}/${index + 1}`
  }));
}

export async function resolveUtifaPage(descriptor: string, cancellation: RequestCancellation, staleUrl?: string): Promise<string> {
  const match = PAGE.exec(descriptor);
  if (!match) throw new Error('Utifa 游客页图地址无效');
  cancellation.throwIfCancelled();
  const index = Number(match[3]) - 1;
  const key = `${match[1]}/${match[2]}`;
  const cached = saved.get(key);
  if (cached && cached.expires > Date.now() && cached.urls[index] && cached.urls[index] !== staleUrl) return cached.urls[index];
  let operation = loading.get(key);
  if (!operation) {
    const address = UTIFA_ORIGIN + '/api/manga/common/getChapterList?chapterId=' + match[2];
    operation = fetchText(new LegadoRequestSpec(address, 'GET', { 'Accept': 'application/json', 'Referer': UTIFA_ORIGIN + '/' }, ''),
      undefined, (origin: string): boolean => origin === UTIFA_ORIGIN).then((reply): UtifaPages => {
      if (reply.url !== address) throw new Error('Utifa 官方页序地址重定向无效');
      return rememberUtifaPages(match[1], match[2], JSON.parse(reply.body) as Object);
    }).finally(() => { loading.delete(key); });
    loading.set(key, operation);
  }
  const updated = await operation;
  cancellation.throwIfCancelled();
  if (!updated.urls[index]) throw new Error('Utifa 游客页码超出范围');
  return updated.urls[index];
}
