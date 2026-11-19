import { SourceChapter, SourceMangaDetails } from '../SourceAdapterContracts';
import { parseHtml } from './HtmlDocument';

const ORIGIN: string = 'https://comick.live';
const CDN: string = 'https://cdn1.comicknew.pictures/';
const MAX_LIST_PAGES: number = 100;
export type ComickFetch = (url: string) => Promise<string>;
interface NamedPerson { name?: string; }
interface ComickWork { id: number; slug: string; title: string; desc?: string; default_thumbnail?: string; authors?: NamedPerson[]; }
interface ChapterRow { hid: string; chap: string; lang: string; title?: string | null; publish_at?: string | null; }
interface Paging { current_page: number; per_page: number; last_page: number; total: number; }
interface ChapterResponse { data: ChapterRow[]; pagination: Paging; }
interface Image { url: string; }
interface ReaderComic { id: number; slug: string; }
interface ReaderChapter extends ChapterRow { hid: string; chap: string; lang: string; status: string | null; external_type: string | null;
  publish_at: string | null; comic: ReaderComic; images: Image[]; locked?: boolean; requires_login?: boolean; }
interface ReaderData { chapter: ReaderChapter; }

function workUrl(remoteId: string): string {
  const url: string = remoteId.startsWith('/') ? ORIGIN + remoteId : remoteId;
  if (!/^https:\/\/comick\.live\/comic\/[a-z0-9][a-z0-9-]{0,299}\/?$/.test(url)) throw new Error('Comick 作品地址无效');
  return url.replace(/\/$/, '');
}

function inert(body: string, id: string): string {
  const nodes = parseHtml(body).selectAll(`script#${id}[type="application/json"]`);
  if (nodes.length !== 1) throw new Error('Comick 缺少唯一公开 JSON 数据');
  const value: string = nodes[0].textContent();
  if (value.length < 2 || value.length > 1000000) throw new Error('Comick 公开数据大小无效');
  return value;
}

async function work(remoteId: string, fetch: ComickFetch): Promise<ComickWork> {
  const url: string = workUrl(remoteId);
  const body: string = await fetch(url);
  const links = parseHtml(body).selectAll('link[rel=canonical]');
  const canonical: string = links.length === 1 ? (links[0].attr('href') ?? '') : '';
  const value: ComickWork = JSON.parse(inert(body, 'comic-data')) as ComickWork;
  if (!Number.isSafeInteger(value.id) || value.id < 1 || typeof value.slug !== 'string' ||
    workUrl(ORIGIN + '/comic/' + value.slug) !== canonical ||
    typeof value.title !== 'string' || !value.title.trim()) throw new Error('Comick 作品标识或规范地址不匹配');
  return value;
}

function published(value: string | null | undefined): boolean {
  if (value === null || value === undefined) return true;
  const time: number = Date.parse(value);
  if (!Number.isFinite(time)) throw new Error('Comick 章节公开时间无效');
  return time <= Date.now();
}

function chapterPath(slug: string, row: ChapterRow): string {
  if (typeof row.hid !== 'string' || !/^[a-zA-Z0-9_-]{1,30}$/.test(row.hid) ||
    typeof row.chap !== 'string' || !/^-?\d+(?:\.\d+)?$/.test(row.chap) ||
    typeof row.lang !== 'string' || !/^[a-z]{2,3}(?:-[a-z0-9]{2,4})?$/.test(row.lang)) throw new Error('Comick 章节标识无效');
  return `${ORIGIN}/comic/${slug}/${row.hid}-chapter-${row.chap}-${row.lang}`;
}

function list(body: string, page: number, expected?: Paging): ChapterResponse {
  const value: ChapterResponse = JSON.parse(body) as ChapterResponse;
  const paging: Paging = value.pagination;
  if (!paging || !Array.isArray(value.data) || !Number.isSafeInteger(paging.current_page) || paging.current_page !== page ||
    !Number.isSafeInteger(paging.per_page) || paging.per_page < 1 || paging.per_page > 100 ||
    !Number.isSafeInteger(paging.last_page) || paging.last_page < 1 || paging.last_page > MAX_LIST_PAGES ||
    !Number.isSafeInteger(paging.total) || paging.total < 1 ||
    Math.ceil(paging.total / paging.per_page) !== paging.last_page ||
    value.data.length !== Math.min(paging.per_page, paging.total - (page - 1) * paging.per_page)) {
    throw new Error('Comick 完整章节分页无效或超过 100 页');
  }
  if (expected && (paging.total !== expected.total || paging.per_page !== expected.per_page || paging.last_page !== expected.last_page)) {
    throw new Error('Comick 章节分页总数发生变化，请重试');
  }
  return value;
}

export async function readComickDetails(remoteId: string, sourceId: string, fetch: ComickFetch): Promise<SourceMangaDetails> {
  const data: ComickWork = await work(remoteId, fetch);
  const cover: string | undefined = typeof data.default_thumbnail === 'string' && data.default_thumbnail.startsWith(CDN)
    ? data.default_thumbnail : undefined;
  return { sourceId, remoteId, title: data.title, detailUrl: ORIGIN + '/comic/' + data.slug, coverUri: cover,
    description: typeof data.desc === 'string' ? parseHtml(data.desc).root.textContent() : undefined,
    author: Array.isArray(data.authors) ? data.authors.map((person: NamedPerson): string => typeof person.name === 'string' ? person.name : '').filter((name: string): boolean => !!name).join(', ') : undefined };
}

export async function readComickChapters(remoteId: string, fetch: ComickFetch): Promise<SourceChapter[]> {
  const data: ComickWork = await work(remoteId, fetch);
  const base: string = `${ORIGIN}/api/comics/${data.slug}/chapter-list?page=`;
  const first: ChapterResponse = list(await fetch(base + '1'), 1);
  const rows: ChapterRow[] = first.data.slice();
  for (let start: number = 2; start <= first.pagination.last_page; start += 4) {
    const pages: number[] = [];
    for (let page: number = start; page < start + 4 && page <= first.pagination.last_page; page++) pages.push(page);
    const batch: ChapterResponse[] = await Promise.all(pages.map(async (page: number): Promise<ChapterResponse> =>
      list(await fetch(base + page), page, first.pagination)));
    for (const part of batch) rows.push(...part.data);
  }
  const ids: Set<string> = new Set<string>();
  const chapters: SourceChapter[] = [];
  for (const row of rows) {
    const url: string = chapterPath(data.slug, row);
    if (ids.has(row.hid)) throw new Error('Comick 章节标识重复');
    ids.add(row.hid);
    if (!published(row.publish_at)) continue;
    chapters.push({ remoteId: url, url, name: `[${row.lang}] Ch. ${row.chap}${row.title ? ' ' + row.title : ''}`,
      chapterNumber: Number(row.chap) });
  }
  if (ids.size !== first.pagination.total || chapters.length === 0) throw new Error('Comick 完整章节数量不匹配');
  return chapters;
}

export async function readComickPages(remoteId: string, chapterRemoteId: string, fetch: ComickFetch): Promise<string[]> {
  const data: ComickWork = await work(remoteId, fetch);
  if (!chapterRemoteId.startsWith(`${ORIGIN}/comic/${data.slug}/`) || chapterRemoteId.includes('?') || chapterRemoteId.includes('#')) {
    throw new Error('Comick 章节不属于当前作品入口');
  }
  const body: ReaderData = JSON.parse(inert(await fetch(chapterRemoteId), 'sv-data')) as ReaderData;
  const chapter: ReaderChapter = body.chapter;
  if (!chapter || chapter.comic?.id !== data.id || chapter.comic.slug !== data.slug ||
    chapterPath(data.slug, chapter) !== chapterRemoteId || chapter.status !== null || chapter.external_type !== null ||
    chapter.locked === true || chapter.requires_login === true || !published(chapter.publish_at) ||
    !Array.isArray(chapter.images) || chapter.images.length < 1 || chapter.images.length > 1000) {
    throw new Error('Comick 章节归属、公开状态或图片数量无效');
  }
  const urls: string[] = chapter.images.map((item: Image): string => item.url);
  const prefix: string = `${CDN}${data.slug}/`;
  if (urls.some((url: string): boolean => typeof url !== 'string' || !url.startsWith(prefix) ||
    url.includes('/../') || url.includes('/./') || !/^https:\/\/cdn1\.comicknew\.pictures\/[a-zA-Z0-9_./-]+\.(?:jpg|jpeg|png|webp|avif|gif)$/.test(url)) ||
    new Set<string>(urls).size !== urls.length) throw new Error('Comick 原图主机、路径或页序无效');
  return urls;
}
