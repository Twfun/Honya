import { SourceChapter, SourceMangaPage, SourceMangaResult } from '../SourceAdapterContracts';
import { HtmlDocument, querySelectorAll } from './HtmlDocument';

export const LEMOON_ORIGIN: string = 'https://api-srv.lemoon.io';
export const LEMOON_LATEST: string = 'https://lemoon.io/collections/1685422489-new-releases';
const MEDIA: string = 'https://cdn.lemoon.io/episode-content/';
const EPISODE_PAGE_SIZE: number = 30;
const CONTENT_PAGE_SIZE: number = 60;
const MAX_DIRECTORY_PAGES: number = 50;
const MAX_CONTENT_PAGES: number = 20;

interface LemoonPagination {
  page_number?: number;
  page_last_number?: number;
  total?: number;
}

interface LemoonEpisode {
  public_id?: string;
  comic_translation?: string;
  title?: string;
  format?: string;
  status?: string;
  member_access?: string;
  is_locked?: boolean;
  is_member_locked?: boolean;
  is_mature?: boolean;
  position?: number;
  published_at?: string;
}

interface LemoonDirectory extends LemoonPagination {
  items?: LemoonEpisode[];
}

interface LemoonImage {
  category?: string;
  name?: string;
}

interface LemoonContent {
  position?: number;
  media?: LemoonImage;
}

interface LemoonContents extends LemoonPagination {
  items?: LemoonContent[];
}

export function lemoonComicId(remoteId: string): string {
  return /^(?:https:\/\/api-srv\.lemoon\.io)?\/api\/comic\/([0-9]{1,24})$/.exec(remoteId)?.[1] ?? '';
}

function comicId(remoteId: string): string {
  const id = lemoonComicId(remoteId);
  if (!id) throw new Error('Lemoon 官方作品地址无效');
  return id;
}

function checkPage(pagination: LemoonPagination, page: number, pageSize: number, size: number, limit: number): number {
  const total: number = pagination.total ?? -1;
  const last: number = pagination.page_last_number ?? -1;
  if (pagination.page_number !== page || !Number.isSafeInteger(total) || total < 0 ||
    !Number.isSafeInteger(last) || last < 0 || last > limit ||
    Math.max(last, 1) !== Math.max(Math.ceil(total / pageSize), 1) || page > Math.max(last, 1) ||
    size !== Math.min(pageSize, total - (page - 1) * pageSize)) {
    throw new Error('Lemoon 官方分页不完整或超过支持上限');
  }
  return last;
}

function isPublic(episode: LemoonEpisode): boolean {
  return episode.is_locked === false && episode.is_member_locked === false && episode.is_mature === false &&
    episode.status === 'published' && episode.member_access === 'public';
}

async function readEpisodeList(id: string, load: (address: string) => Promise<Object | undefined>,
  wantedId: string = ''): Promise<LemoonEpisode[]> {
  const episodes: LemoonEpisode[] = [];
  const seen: Set<string> = new Set<string>();
  let expectedTotal: number = -1;
  for (let page: number = 1; page <= MAX_DIRECTORY_PAGES; page++) {
    const address: string = LEMOON_ORIGIN + '/api/episode?comicTranslation=' + id +
      '&order=position-desc&pageSize=' + EPISODE_PAGE_SIZE + '&pageNumber=' + page;
    const directory: LemoonDirectory = await load(address) as LemoonDirectory;
    if (!directory || !Array.isArray(directory.items)) throw new Error('Lemoon 官方目录数据无效');
    const last: number = checkPage(directory, page, EPISODE_PAGE_SIZE, directory.items.length, MAX_DIRECTORY_PAGES);
    if (page === 1) expectedTotal = directory.total ?? -1;
    if (directory.total !== expectedTotal) throw new Error('Lemoon 章节总数已变化，请刷新作品');
    for (const episode of directory.items) {
      const key: string = episode?.public_id ?? '';
      if (!/^[0-9]{1,24}$/.test(key) || episode.comic_translation !== id || episode.format !== 'webtoon' ||
        typeof episode.title !== 'string' || !episode.title.trim() || !Number.isSafeInteger(episode.position) || seen.has(key)) {
        throw new Error('Lemoon 章节归属或标识无效');
      }
      seen.add(key);
      if (key === wantedId) return [episode];
      episodes.push(episode);
    }
    if (page >= last) break;
  }
  return wantedId.length > 0 ? [] : episodes;
}

export async function readLemoonChapters(remoteId: string, load: (address: string) => Promise<Object | undefined>): Promise<SourceChapter[]> {
  const id: string = comicId(remoteId);
  const episodes: LemoonEpisode[] = await readEpisodeList(id, load);
  return episodes.map((episode: LemoonEpisode, index: number): SourceChapter => {
    const address: string = '/series/' + id + '/' + episode.public_id;
    const date: number = Date.parse(episode.published_at ?? '');
    return {
      remoteId: address, url: 'https://lemoon.io' + address,
      name: (episode.title ?? '') + (isPublic(episode) ? '' : '（需授权）'),
      chapterNumber: episode.position ?? episodes.length - index,
      dateUploaded: Number.isFinite(date) ? date : undefined
    };
  });
}

export async function readLemoonPages(remoteId: string, chapterId: string,
  load: (address: string) => Promise<Object | undefined>): Promise<string[]> {
  const id: string = comicId(remoteId);
  const match: RegExpExecArray | null = /^\/series\/([0-9]{1,24})\/([0-9]{1,24})$/.exec(chapterId);
  if (!match || match[1] !== id) throw new Error('Lemoon 章节不属于所选作品');
  const episode: LemoonEpisode | undefined = (await readEpisodeList(id, load, match[2]))[0];
  if (!episode || !isPublic(episode)) throw new Error('Lemoon 此章节未开放游客阅读');
  const urls: string[] = [];
  let expectedTotal: number = -1;
  let lastPosition: number = 0;
  for (let page: number = 1; page <= MAX_CONTENT_PAGES; page++) {
    const address: string = LEMOON_ORIGIN + '/api/episode/' + match[2] +
      '/content?order=position-asc&pageSize=' + CONTENT_PAGE_SIZE + '&pageNumber=' + page;
    const content: LemoonContents = await load(address) as LemoonContents;
    if (!content || !Array.isArray(content.items)) throw new Error('Lemoon 官方正文数据无效');
    const last: number = checkPage(content, page, CONTENT_PAGE_SIZE, content.items.length, MAX_CONTENT_PAGES);
    if (page === 1) expectedTotal = content.total ?? -1;
    if (content.total !== expectedTotal) throw new Error('Lemoon 正文页数已变化，请重新打开章节');
    for (const item of content.items) {
      const media: LemoonImage | undefined = item?.media;
      const position: number = item?.position ?? 0;
      if (!Number.isSafeInteger(position) || position <= lastPosition || media?.category !== 'episode-content' ||
        !/^[A-Za-z0-9_-]+\.(?:jpe?g|png|webp|gif|avif)$/i.test(media.name ?? '')) {
        throw new Error('Lemoon 正文图片来源或页序无效');
      }
      lastPosition = position;
      urls.push(MEDIA + media.name);
    }
    if (page >= last) break;
  }
  if (urls.length === 0) throw new Error('Lemoon 此章节没有公开页图');
  return urls;
}

export function readLemoonLatest(document: HtmlDocument, address: string, sourceId: string): SourceMangaPage {
  if (address !== LEMOON_LATEST) throw new Error('Lemoon 官方新作来源无效');
  const items: SourceMangaResult[] = [];
  const seen = new Set<string>();
  for (const card of document.selectAll('section[aria-labelledby=collection-heading] a[href^="/series/"]')) {
    const path = card.attr('href') ?? '';
    const id: string = /^\/series\/([0-9]{1,24})-[^/?#]+$/.exec(path)?.[1] ?? '';
    const title: string = querySelectorAll(card, 'h2')[0]?.textContent().trim() ?? '';
    if (!id || !title || seen.has(id)) continue;
    seen.add(id);
    const coverUri: string | undefined = /^https:\/\/cdn\.lemoon\.io\/comic-cover\/[A-Za-z0-9_.-]+/.exec(
      querySelectorAll(card, 'img')[0]?.attr('src') ?? '')?.[0];
    const remoteId: string = '/api/comic/' + id;
    items.push({ sourceId, remoteId, title, coverUri, detailUrl: 'https://lemoon.io' + path });
  }
  if (items.length === 0) throw new Error('Lemoon 官方新作目录未返回作品');
  return { items, hasNextPage: false };
}

export function lemoonHasNext(json: Object | undefined, page: number): boolean {
  const pagination: LemoonPagination | undefined = json as LemoonPagination | undefined;
  return pagination?.page_number === page && page < (pagination.page_last_number ?? page);
}
