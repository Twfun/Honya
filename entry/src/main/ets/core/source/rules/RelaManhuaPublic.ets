import { SourceChapter } from '../SourceAdapterContracts';

export const RELA_ORIGIN: string = 'https://api.manga2026.xyz';
const API: string = RELA_ORIGIN + '/api/v3';
const DETAIL: RegExp = /^\/api\/v3\/comic2\/([a-z0-9_-]+)\?platform=1$/i;
const UUID: RegExp = /^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i;
const CHAPTER: RegExp = /^https:\/\/api\.manga2026\.xyz\/api\/v3\/comic\/([a-z0-9_-]+)\/chapter\/([a-f0-9-]+)\?platform=1$/i;
const CHAPTER_PAGE_SIZE: number = 500;

interface RelaResponse {
  code?: number;
  results?: Object;
}

interface RelaComic {
  path_word: string;
  uuid: string;
}

interface RelaGroup {
  path_word: string;
  name: string;
  count: number;
}

interface RelaDetail {
  comic: RelaComic;
  groups: Record<string, RelaGroup>;
}

interface RelaImage {
  url: string;
}

interface RelaChapter {
  uuid: string;
  index: number;
  name: string;
  comic_id: string;
  comic_path_word: string;
  group_path_word: string;
  datetime_created?: string;
  size?: number;
  contents?: RelaImage[];
}

interface RelaDirectory {
  list: RelaChapter[];
  total: number;
  offset: number;
}

interface RelaReader {
  is_lock?: boolean;
  chapter: RelaChapter;
  comic: RelaComic;
}

function readResults(raw: Object | undefined): Object {
  const reply: RelaResponse = raw as RelaResponse;
  if (reply?.code !== 200 || !reply.results) throw new Error('熱辣漫畫官方响应无效');
  return reply.results;
}

export function relaAddress(remoteId: string, chapterId?: string): string {
  const work = DETAIL.exec(remoteId)?.[1];
  if (!work) throw new Error('熱辣漫畫作品地址无效');
  if (chapterId === undefined) return RELA_ORIGIN + remoteId;
  const url = RELA_ORIGIN + chapterId;
  const target = CHAPTER.exec(url);
  if (!target || target[1] !== work || !UUID.test(target[2])) throw new Error('熱辣漫畫章节地址无效');
  return url;
}

export async function readRelaChapters(raw: Object | undefined, remoteId: string,
  load: (address: string) => Promise<Object | undefined>): Promise<SourceChapter[]> {
  const slug: string = DETAIL.exec(remoteId)?.[1] ?? '';
  const detail: RelaDetail = readResults(raw) as RelaDetail;
  if (!slug || detail.comic?.path_word !== slug || !UUID.test(detail.comic.uuid) || !detail.groups) {
    throw new Error('熱辣漫畫作品或目录字段无效');
  }
  const chapters: SourceChapter[] = [];
  const seen: Set<string> = new Set<string>();
  const groups: string[] = Object.keys(detail.groups);
  if (groups.length > 30) throw new Error('熱辣漫畫目录分组超过支持上限');
  for (const key of groups) {
    const group: RelaGroup = detail.groups[key];
    if (!group || !/^[a-z0-9_-]+$/i.test(group.path_word) || !Number.isSafeInteger(group.count) ||
      group.count < 0 || group.count > 5000) throw new Error('熱辣漫畫目录分组无效或超限');
    if (seen.size + group.count > 20000) throw new Error('熱辣漫畫章节数量超限');
    const entries: SourceChapter[] = [];
    for (let offset: number = 0; offset < group.count; offset += CHAPTER_PAGE_SIZE) {
      const address: string = `${API}/comic/${slug}/group/${group.path_word}/chapters?limit=${CHAPTER_PAGE_SIZE}&offset=${offset}`;
      const page: RelaDirectory = readResults(await load(address)) as RelaDirectory;
      if (page.total !== group.count || page.offset !== offset ||
        !Array.isArray(page.list) || page.list.length !== Math.min(CHAPTER_PAGE_SIZE, page.total - offset)) {
        throw new Error('熱辣漫畫目录分页不完整，请刷新目录');
      }
      for (const chapter of page.list) {
        if (!chapter || !UUID.test(chapter.uuid) || chapter.comic_id !== detail.comic.uuid || chapter.comic_path_word !== slug ||
          chapter.group_path_word !== group.path_word || !chapter.name?.trim() || seen.has(chapter.uuid)) {
          throw new Error('熱辣漫畫章节标识或归属无效');
        }
        const chapterId: string = `/api/v3/comic/${slug}/chapter/${chapter.uuid}?platform=1`;
        const date: number = chapter.datetime_created ? Date.parse(chapter.datetime_created + 'T00:00:00+08:00') : NaN;
        entries.push({ remoteId: chapterId, name: group.path_word === 'default' ? chapter.name : `${group.name}：${chapter.name}`,
          chapterNumber: entries.length + 1, dateUploaded: Number.isFinite(date) ? date : undefined,
          url: `https://m.2024manga.com/v2h5/comicContent/${slug}/${chapter.uuid}` });
        seen.add(chapter.uuid);
      }
    }
    chapters.push(...entries.reverse());
  }
  return chapters;
}

export function readRelaPages(raw: Object | undefined, remoteId: string, address: string): string[] {
  const work: string = DETAIL.exec(remoteId)?.[1] ?? '';
  const target: RegExpExecArray | null = CHAPTER.exec(address);
  const reader: RelaReader = readResults(raw) as RelaReader;
  if (reader.is_lock !== false) throw new Error('熱辣漫畫此章节需授权');
  const chapter: RelaChapter = reader.chapter;
  if (!work || !target || target[1] !== work || !UUID.test(target[2]) || chapter?.uuid !== target[2] ||
    chapter.comic_path_word !== work || reader.comic?.path_word !== work || reader.comic.uuid !== chapter.comic_id ||
    !Array.isArray(chapter.contents) || chapter.contents.length !== chapter.size || chapter.contents.length === 0 ||
    chapter.contents.length > 2000) throw new Error('熱辣漫畫章节归属或页图数量无效');
  const urls: string[] = [];
  for (const page of chapter.contents) {
    if (!page?.url || !/^https:\/\/[a-z0-9]+\.mangafunb\.fun\/[a-z0-9_./-]+\.(?:jpe?g|png|webp|gif)$/i.test(page.url) ||
      page.url.split('/').some((part: string): boolean => part === '.' || part === '..')) {
      throw new Error('熱辣漫畫出现未验收的页图服务器或地址');
    }
    urls.push(page.url);
  }
  return urls;
}
