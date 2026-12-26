import { SourceChapter } from '../SourceAdapterContracts';

export const MANGABALL_ORIGIN: string = 'https://mangaball.com';
export const MANGABALL_DIRECTORY = '/api/v1/chapter/chapter-listing-by-title-id';
export const MANGABALL_LISTING = '/api/v1/title/search-advanced';
const TITLE: RegExp = /^\/api\/v1\/title\/detail\/([a-f0-9]{24})$/;
const CHAPTER: RegExp = /^\/api\/v1\/chapter-detail\?chapter_id=([a-f0-9]{24})$/;
const CHINESE: string[] = ['zh', 'zh-cn', 'zh-hk', 'zh-mo', 'zh-sg', 'zh-tw', 'cn'];

interface MangaBallGroup {
  name?: string;
}

interface MangaBallChapter {
  id: string;
  title_id: string;
  lang: string;
  status?: string;
  number?: number;
  volume?: number;
  name?: string;
  group?: MangaBallGroup;
  group_name?: string;
  created_at?: string;
  pages?: string[];
}

interface MangaBallDirectory {
  status?: string;
  data?: MangaBallChapter[];
}

interface MangaBallReaderData {
  chapter?: MangaBallChapter;
}

interface MangaBallReader {
  status?: string;
  data?: MangaBallReaderData;
}

export function mangaBallTitleId(remoteId: string): string {
  const path = remoteId.startsWith(MANGABALL_ORIGIN + '/') ? remoteId.substring(MANGABALL_ORIGIN.length) : remoteId;
  const id = TITLE.exec(path)?.[1];
  if (!id) throw new Error('Manga Ball 官方作品地址無效');
  return id;
}

export function mangaBallChapterAddress(remoteId: string): string {
  const path = remoteId.startsWith(MANGABALL_ORIGIN + '/') ? remoteId.substring(MANGABALL_ORIGIN.length) : remoteId;
  if (!CHAPTER.test(path)) throw new Error('Manga Ball 官方章節地址無效');
  return MANGABALL_ORIGIN + path;
}

export function readMangaBallChapters(raw: Object | undefined, remoteId: string, url: string): SourceChapter[] {
  const titleId = mangaBallTitleId(remoteId);
  const response: MangaBallDirectory = raw as MangaBallDirectory;
  if (url !== MANGABALL_ORIGIN + MANGABALL_DIRECTORY ||
    response?.status !== 'success' || !Array.isArray(response.data)) {
    throw new Error('Manga Ball 官方目录响应无效');
  }
  const chapters: SourceChapter[] = [];
  const ids: Set<string> = new Set<string>();
  for (const chapter of response.data) {
    if (!chapter || !CHINESE.includes(chapter.lang) || chapter.status !== 'published') continue;
    if (chapter.title_id !== titleId || !/^[a-f0-9]{24}$/.test(chapter.id) || ids.has(chapter.id)) {
      throw new Error('Manga Ball 中文章节标识或归属无效');
    }
    ids.add(chapter.id);
    const number: number = typeof chapter.number === 'number' && Number.isFinite(chapter.number) ? chapter.number : 0;
    const title: string = chapter.name?.trim() ?? '';
    const description: string = title.includes(String(number)) ? title : `Ch. ${number}${title ? ' ' + title : ''}`;
    const volume: string = (chapter.volume ?? 0) > 0 ? `Vol. ${chapter.volume} ` : '';
    const stamp = chapter.created_at ?? '';
    const date = stamp ? Date.parse(/(?:Z|[+-]\d{2}:?\d{2})$/i.test(stamp) ? stamp : stamp + 'Z') : NaN;
    chapters.push({ remoteId: '/api/v1/chapter-detail?chapter_id=' + chapter.id, name: volume + description,
      chapterNumber: number, scanlator: chapter.group?.name ?? chapter.group_name, dateUploaded: Number.isFinite(date) ? date : undefined,
      url: MANGABALL_ORIGIN + '/chapter-detail/' + chapter.id });
  }
  return chapters;
}

export function readMangaBallPages(raw: Object | undefined, remoteId: string, address: string): string[] {
  const titleId = mangaBallTitleId(remoteId);
  const chapterId = CHAPTER.exec(mangaBallChapterAddress(address).substring(MANGABALL_ORIGIN.length))?.[1];
  const response: MangaBallReader = raw as MangaBallReader;
  const chapter: MangaBallChapter | undefined = response?.data?.chapter;
  if (!chapterId || response?.status !== 'success' || !chapter || chapter.id !== chapterId ||
    chapter.title_id !== titleId || !CHINESE.includes(chapter.lang) ||
    (chapter.status !== undefined && chapter.status !== 'published') || !Array.isArray(chapter.pages) ||
    chapter.pages.length === 0 || chapter.pages.length > 500 || new Set<string>(chapter.pages).size !== chapter.pages.length) {
    throw new Error('Manga Ball 中文章节或页图响应无效');
  }
  const prefix: string = 'https://chikorita.red-and-blue.net/storage/' + titleId + '/';
  if (chapter.pages.some((url: string): boolean => typeof url !== 'string' || !url.startsWith(prefix) ||
    !/\/(?:[a-z0-9_.-]+\/)+[a-z0-9_.-]+\.(?:jpe?g|png|webp|gif)$/i.test(url.substring(prefix.length - 1)) ||
    url.split('/').some((part: string): boolean => part === '.' || part === '..'))) {
    throw new Error('Manga Ball 出现未验收的图片服务器或页图路径');
  }
  return chapter.pages;
}
