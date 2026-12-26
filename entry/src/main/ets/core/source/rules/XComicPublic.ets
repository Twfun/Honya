import { SourceChapter } from '../SourceAdapterContracts';

export const XCOMIC_ORIGIN: string = 'https://xcomic.me';
const ID: RegExp = /^[a-z0-9]{2,20}$/;
const MAX_EDITIONS: number = 64;
const MAX_PAGES: number = 20;
const PAGE_SIZE: number = 1000;
const TITLE_QUERY: string = 'query($id:ID!){get_title_titleNode(id:$id){id data{id comic_ids}}}';
const EDITION_QUERY: string = 'query($id:ID!){get_comicNode(id:$id){id data{id subName dbStatus isPublic translatedLanguage}}}';
const CHAPTER_QUERY: string = 'query($select:Select_Comic_ChapterList_UniqList){get_comic_chapterList_uniqList(select:$select){paging{next total} items{id data{id dbStatus dname title datePublic chaNum}}}}';
const IMAGE_QUERY: string = 'query($id:ID!){get_chapterNode(id:$id){id data{imageUrls}}}';

export type XComicFetch = (url: string) => Promise<string>;
interface IdVariables { id: string; }
interface ChapterSelect { comic_id: string; page: number; size: number; sortby: string; }
interface ChapterVariables { select: ChapterSelect; }
interface TitleData { id?: string; comic_ids?: string[]; }
interface TitleNode { id?: string; data?: TitleData; }
interface TitleResponse { data?: TitleResponseData; errors?: Object[]; }
interface TitleResponseData { get_title_titleNode?: TitleNode; }
interface EditionData { id?: string; subName?: string; dbStatus?: string; isPublic?: boolean; translatedLanguage?: string; }
interface EditionNode { id?: string; data?: EditionData | null; }
interface EditionResponse { data?: EditionResponseData; errors?: Object[]; }
interface EditionResponseData { get_comicNode?: EditionNode; }
interface ChapterData { id?: string; dbStatus?: string; dname?: string; title?: string; datePublic?: number; chaNum?: number; }
interface ChapterNode { id?: string; data?: ChapterData; }
interface Paging { next?: number; total?: number; }
interface ChapterList { paging?: Paging; items?: ChapterNode[]; }
interface ChapterResponse { data?: ChapterResponseData; errors?: Object[]; }
interface ChapterResponseData { get_comic_chapterList_uniqList?: ChapterList; }
interface ImageData { imageUrls?: string[]; }
interface ImageNode { id?: string; data?: ImageData; }
interface ImageResponse { data?: ImageResponseData; errors?: Object[]; }
interface ImageResponseData { get_chapterNode?: ImageNode; }

function hasErrors(errors: Object[] | undefined): boolean {
  return errors !== undefined && (!Array.isArray(errors) || errors.length > 0);
}

function requestUrl(query: string, variables: IdVariables | ChapterVariables): string {
  return `${XCOMIC_ORIGIN}/query/?query=${encodeURIComponent(query)}&variables=${encodeURIComponent(JSON.stringify(variables))}`;
}

export function xComicWorkId(remoteId: string): string {
  const path: string = remoteId.startsWith(XCOMIC_ORIGIN + '/') ? remoteId.substring(XCOMIC_ORIGIN.length) : remoteId;
  const match: RegExpExecArray | null = /^\/title\/([a-z0-9]{2,20})\/?$/.exec(path);
  return match?.[1] ?? '';
}

function languageCode(language: string): string {
  const lang: string = language.toLowerCase();
  if (lang === 'all') return '';
  if (lang === 'zh-hant') return 'zh_hk';
  if (lang === 'zh') return 'zh';
  throw new Error('XCOMIC 图源语言无效');
}

async function editions(remoteId: string, language: string, fetch: XComicFetch, onlyEdition: string = ''): Promise<EditionNode[]> {
  const expected: string = languageCode(language);
  const id: string = xComicWorkId(remoteId);
  if (!id) throw new Error('XCOMIC 公开作品地址无效');
  const variables: IdVariables = { id };
  const body: TitleResponse = JSON.parse(await fetch(requestUrl(TITLE_QUERY, variables))) as TitleResponse;
  const node: TitleNode | undefined = body.data?.get_title_titleNode;
  if (hasErrors(body.errors) || node?.id !== id || node.data?.id !== id || !Array.isArray(node.data.comic_ids)) {
    throw new Error('XCOMIC 公开作品版本数据无效');
  }
  const ids: string[] = node.data.comic_ids;
  if (ids.length === 0 || ids.length > MAX_EDITIONS || new Set<string>(ids).size !== ids.length ||
    ids.some((item: string): boolean => typeof item !== 'string' || !ID.test(item))) {
    throw new Error('XCOMIC 版本数量为空、无效或超过 64 个');
  }
  if (onlyEdition && !ids.includes(onlyEdition)) throw new Error('XCOMIC 章节版本不属于作品');
  const selected: string[] = onlyEdition ? [onlyEdition] : ids;
  const result: EditionNode[] = [];
  for (let offset: number = 0; offset < selected.length; offset += 4) {
    const batch: (EditionNode | undefined)[] = await Promise.all(selected.slice(offset, offset + 4).map(
      async (editionId: string): Promise<EditionNode | undefined> => {
        const variables: IdVariables = { id: editionId };
        const response: EditionResponse = JSON.parse(await fetch(requestUrl(EDITION_QUERY, variables))) as EditionResponse;
        const edition: EditionNode | undefined = response.data?.get_comicNode;
        if (!hasErrors(response.errors) && edition?.id === editionId && edition.data === null) return undefined;
        if (hasErrors(response.errors) || edition?.id !== editionId || edition.data?.id !== editionId) {
          throw new Error('XCOMIC 版本探测数据无效');
        }
        const data: EditionData = edition.data;
        if (data.isPublic !== true || data.dbStatus !== 'normal') return undefined;
        if (typeof data.translatedLanguage !== 'string' || !/^[a-z]{2,3}(?:_[a-z0-9]{2,4})?$/.test(data.translatedLanguage)) {
          throw new Error('XCOMIC 版本语言无效');
        }
        return !expected || data.translatedLanguage === expected ? edition : undefined;
      }));
    for (const edition of batch) if (edition) result.push(edition);
  }
  if (result.length === 0) throw new Error('XCOMIC 没有可用的公开语言版本');
  return result;
}

export async function readXComicChapters(remoteId: string, language: string, fetch: XComicFetch): Promise<SourceChapter[]> {
  return readEditionChapters(await editions(remoteId, language, fetch), fetch);
}

async function readEditionChapters(sources: EditionNode[], fetch: XComicFetch): Promise<SourceChapter[]> {
  const chapters: SourceChapter[] = [];
  for (const source of sources) {
    const editionId: string = source.id as string;
    const data: EditionData = source.data as EditionData;
    const label: string = typeof data.subName === 'string' && data.subName.trim() ? data.subName.trim() : editionId;
    const seen: Set<string> = new Set<string>();
    let expectedTotal: number = -1;
    let ended: boolean = false;
    for (let page: number = 1; page <= MAX_PAGES; page++) {
      const select: ChapterSelect = { comic_id: editionId, page, size: PAGE_SIZE, sortby: 'chapter_desc' };
      const variables: ChapterVariables = { select };
      const response: ChapterResponse = JSON.parse(await fetch(requestUrl(CHAPTER_QUERY, variables))) as ChapterResponse;
      const list: ChapterList | undefined = response.data?.get_comic_chapterList_uniqList;
      const total: number | undefined = list?.paging?.total;
      const next: number | undefined = list?.paging?.next;
      if (hasErrors(response.errors) || !list || !Array.isArray(list.items) || typeof total !== 'number' ||
        !Number.isInteger(total) || total < 0 || total > MAX_PAGES * PAGE_SIZE ||
        (next !== 0 && next !== page + 1) || list.items.length > PAGE_SIZE ||
        (expectedTotal !== -1 && total !== expectedTotal)) throw new Error('XCOMIC 章节分页数据无效');
      expectedTotal = total;
      for (const item of list.items) {
        const chapter: ChapterData | undefined = item.data;
        if (!item.id || !ID.test(item.id) || chapter?.id !== item.id || seen.has(item.id)) {
          throw new Error('XCOMIC 章节标识无效或重复');
        }
        seen.add(item.id);
        if (chapter.dbStatus !== 'normal') continue;
        if (typeof chapter.dname !== 'string' || !chapter.dname.trim() || typeof chapter.datePublic !== 'number' ||
          !Number.isFinite(chapter.datePublic) || chapter.datePublic <= 0 || typeof chapter.chaNum !== 'number' ||
          !Number.isFinite(chapter.chaNum)) throw new Error('XCOMIC 公开章节元数据无效');
        const name: string = chapter.title ? `${chapter.dname} ${chapter.title}` : chapter.dname;
        chapters.push({ remoteId: `/source/${editionId}/chapter/${item.id}`, name: `${name} [${label}]`,
          chapterNumber: chapter.chaNum, url: `${XCOMIC_ORIGIN}/chapter/${item.id}`, dateUploaded: chapter.datePublic,
          scanlator: `${data.translatedLanguage} · ${label} [${editionId}]` });
      }
      if (next === 0) {
        if (seen.size !== total) throw new Error('XCOMIC 目录数量不完整');
        ended = true;
        break;
      }
      if (list.items.length === 0) throw new Error('XCOMIC 章节分页为空');
    }
    if (!ended) throw new Error('XCOMIC 章节目录超过 20 页');
  }
  if (chapters.length === 0) throw new Error('XCOMIC 没有公开章节');
  return chapters.sort((a: SourceChapter, b: SourceChapter): number => b.chapterNumber - a.chapterNumber);
}

export async function readXComicPages(remoteId: string, chapterRemoteId: string, language: string,
  fetch: XComicFetch): Promise<string[]> {
  const match: RegExpExecArray | null = /^\/source\/([a-z0-9]{2,20})\/chapter\/([a-z0-9]{2,20})$/.exec(chapterRemoteId);
  if (!match) throw new Error('XCOMIC 章节版本地址无效');
  const chapters: SourceChapter[] = await readEditionChapters(await editions(remoteId, language, fetch, match[1]), fetch);
  if (!chapters.some((chapter: SourceChapter): boolean => chapter.remoteId === chapterRemoteId)) {
    throw new Error('XCOMIC 游客无权阅读此版本或章节');
  }
  const variables: IdVariables = { id: match[2] };
  const response: ImageResponse = JSON.parse(await fetch(requestUrl(IMAGE_QUERY, variables))) as ImageResponse;
  const node: ImageNode | undefined = response.data?.get_chapterNode;
  const urls: string[] | undefined = node?.data?.imageUrls;
  if (hasErrors(response.errors) || node?.id !== match[2] || !Array.isArray(urls) || urls.length === 0 || urls.length > 1000) {
    throw new Error('XCOMIC 公开页图数据无效');
  }
  return urls.map((item: string): string => {
    if (typeof item !== 'string' || item.split('/').some((part: string): boolean => part === '.' || part === '..') || !/^(?:https:\/\/i\d{2}\.img0[0-2]\.org)?\/_f\/[a-zA-Z0-9_./-]+\.(?:webp|jpe?g|png|avif)$/.test(item)) {
      throw new Error('XCOMIC 图片地址无效');
    }
    return item.startsWith('/') ? XCOMIC_ORIGIN + item : item;
  });
}
