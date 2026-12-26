import { SourceChapter } from '../SourceAdapterContracts';

export const MANGADOT_ORIGIN = 'https://mangadot.net';
const DETAIL = /^\/manga\/([1-9]\d*)\.data\?_routes=pages(?:%2F|\/)MangaDetailPage$/i;
const READ_PATH = /^\/(?:api\/(uploads|chapters)\/)([1-9]\d*)\/images$/;

interface DotGroup {
  readonly name: string;
}

interface DotChapter {
  readonly id: number;
  readonly chapter_number?: number | string;
  readonly chapter_title?: string;
  readonly language: string;
  readonly group_name?: string;
  readonly groups?: DotGroup[];
  readonly date_added?: string;
  readonly source?: string;
  readonly manga_id?: number;
  readonly status?: string;
  readonly page_count?: number;
}

interface DotImage {
  readonly url: string;
}

interface DotMangaIdentity {
  readonly id: number;
}

interface DotPages {
  readonly type?: string;
  readonly manga?: DotMangaIdentity;
  readonly chapter?: DotChapter;
  readonly images?: DotImage[];
}

export function mangaDotLanguage(lang: string): string {
  if (lang.toLowerCase() === 'zh-hant') return 'zh-hk';
  if (lang.toLowerCase() === 'zh') return 'zh';
  throw new Error('MangaDot 公开语种无效');
}

export function mangaDotWorkId(remoteId: string): number {
  const path = remoteId.startsWith(MANGADOT_ORIGIN + '/') ? remoteId.substring(MANGADOT_ORIGIN.length) : remoteId;
  const match = DETAIL.exec(path);
  const id = match ? Number(match[1]) : 0;
  return Number.isSafeInteger(id) && id > 0 ? id : 0;
}

function workId(remoteId: string): number {
  const id = mangaDotWorkId(remoteId);
  if (!id) throw new Error('MangaDot 作品标识无效');
  return id;
}

export function mangaDotDetailAddress(remoteId: string): string {
  return MANGADOT_ORIGIN + '/manga/' + workId(remoteId) + '.data?_routes=pages%2FMangaDetailPage';
}

export function mangaDotWebAddress(remoteId: string): string {
  return MANGADOT_ORIGIN + '/manga/' + workId(remoteId);
}

export function mangaDotChapterDirectory(remoteId: string, lang: string): string {
  return MANGADOT_ORIGIN + '/api/manga/' + workId(remoteId) + '/chapters/list?lang=' + mangaDotLanguage(lang);
}

export function mangaDotChapterAddress(chapterId: string): string {
  const path = chapterId.startsWith(MANGADOT_ORIGIN + '/') ? chapterId.substring(MANGADOT_ORIGIN.length) : chapterId;
  const match = READ_PATH.exec(path);
  const id = match ? Number(match[2]) : 0;
  if (!Number.isSafeInteger(id) || id < 1) throw new Error('MangaDot 章节标识无效');
  return MANGADOT_ORIGIN + path;
}

function member(table: Object[], node: Object | undefined, key: string): Object | undefined {
  if (!node || typeof node !== 'object' || Array.isArray(node)) return undefined;
  const fields = node as Record<string, Object>;
  for (const name of Object.keys(fields)) {
    if (!/^_\d+$/.test(name) || table[Number(name.substring(1))] !== key) continue;
    const ref = fields[name];
    if (typeof ref === 'number' && Number.isSafeInteger(ref) && ref >= 0 && ref < table.length) return table[ref];
    return undefined;
  }
  return undefined;
}

export function normalizeMangaDotDetails(address: string, body: string): string {
  if (!address.startsWith(MANGADOT_ORIGIN + '/')) throw new Error('MangaDot 官方来源无效');
  const id = workId(address);
  const table = JSON.parse(body) as Object[];
  if (!Array.isArray(table) || table.length === 0 || table.length > 100000) throw new Error('MangaDot 公开详情响应无效');
  const route = member(table, table[0], 'pages/MangaDetailPage');
  const data = member(table, route, 'data');
  const info = member(table, data, 'mangaData');
  const manga = member(table, info, 'manga');
  const title = member(table, manga, 'title');
  if (member(table, manga, 'id') !== id || typeof title !== 'string' || !title.trim()) {
    throw new Error('MangaDot 公开详情作品标识无效');
  }
  const result: Record<string, Object> = {};
  result['id'] = id;
  result['title'] = title;
  for (const key of ['description', 'photo', 'status', 'authors']) {
    const value = member(table, manga, key);
    if (typeof value === 'string') result[key] = value;
  }
  const rawGenres = member(table, manga, 'genres');
  if (Array.isArray(rawGenres)) {
    const genres: string[] = [];
    for (const ref of rawGenres as Object[]) {
      if (typeof ref !== 'number' || !Number.isSafeInteger(ref)) continue;
      const genre = table[ref];
      if (typeof genre === 'string') genres.push(genre);
    }
    result['genres'] = genres;
  }
  const authors = result['authors'];
  if (typeof authors === 'string' && authors.startsWith('[')) {
    try {
      const list = JSON.parse(authors) as string[];
      result['authors'] = Array.isArray(list) ? list.filter((item: string): boolean => typeof item === 'string').join('、') : '';
    } catch (_) {
      result['authors'] = '';
    }
  }
  return JSON.stringify(result);
}

export function readMangaDotChapters(body: string, remoteId: string, address: string, lang: string): SourceChapter[] {
  const language = mangaDotLanguage(lang);
  const id = workId(remoteId);
  if (address !== `${MANGADOT_ORIGIN}/api/manga/${id}/chapters/list?lang=${language}`) {
    throw new Error('MangaDot 中文章目地址无效');
  }
  const rows = JSON.parse(body) as DotChapter[];
  if (!Array.isArray(rows) || rows.length > 8000) throw new Error('MangaDot 公开章目响应无效');
  const chapters: SourceChapter[] = [];
  const seen = new Set<string>();
  for (const chapter of rows) {
    if (!chapter || chapter.language !== language || !Number.isSafeInteger(chapter.id) || chapter.id < 1) continue;
    const user = !chapter.source || chapter.source === 'user';
    const path = `/api/${user ? 'uploads' : 'chapters'}/${chapter.id}/images`;
    if (seen.has(path)) continue;
    seen.add(path);
    const number = Number(chapter.chapter_number ?? 0);
    const title = chapter.chapter_title?.trim() ?? '';
    const date = Date.parse(chapter.date_added?.replace(' ', 'T') ?? '');
    chapters.push({
      remoteId: path,
      name: title || `Chapter ${number}`,
      chapterNumber: Number.isFinite(number) ? number : 0,
      url: `${MANGADOT_ORIGIN}/chapter/${chapter.id}${user ? '?source=user' : ''}`,
      dateUploaded: Number.isFinite(date) ? date : undefined,
      scanlator: chapter.groups?.map((group: DotGroup): string => group.name).join(' • ') || chapter.group_name
    });
  }
  return chapters.reverse();
}

export function readMangaDotPages(body: string, remoteId: string, address: string, lang: string): string[] {
  const language = mangaDotLanguage(lang);
  const id = workId(remoteId);
  const match = address.startsWith(MANGADOT_ORIGIN) ? READ_PATH.exec(address.substring(MANGADOT_ORIGIN.length)) : null;
  const data = JSON.parse(body) as DotPages;
  const chapter = data.chapter;
  if (!match || data?.type !== 'chapter' || !chapter || data.manga?.id !== id || chapter.manga_id !== id || chapter.id !== Number(match[2]) ||
    chapter.language !== language || chapter.status !== 'approved' || !Array.isArray(data.images) ||
    data.images.length !== chapter.page_count || data.images.length === 0 || data.images.length > 2000) {
    throw new Error('MangaDot 公开中文样章归属或页数无效');
  }
  const imagePath = /^\/chapters\/manga_[1-9]\d*\/[A-Za-z0-9_-]+\/[A-Za-z0-9_.-]+\.(?:avif|gif|jpe?g|png|webp)$/i;
  const urls: string[] = [];
  for (const image of data.images) {
    if (!image || typeof image.url !== 'string' || !imagePath.test(image.url) ||
      !image.url.startsWith(`/chapters/manga_${id}/`)) throw new Error('MangaDot 公开页图地址无效');
    urls.push(MANGADOT_ORIGIN + image.url);
  }
  if (new Set(urls).size !== urls.length) throw new Error('MangaDot 公开页图重复');
  return urls;
}
