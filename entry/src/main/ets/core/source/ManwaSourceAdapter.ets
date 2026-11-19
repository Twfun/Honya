import { PageDescriptor } from '../domain/Models';
import { SourceAdapter, SourceCapability, SourceChapter, SourceExploreCategory, SourceMangaDetails, SourceMangaPage,
  SourceMangaResult } from './SourceAdapterContracts';
import { HtmlDocument, parseHtml } from './rules/HtmlDocument';
import { fetchText, HttpCookieSession, LegadoRequestSpec, originOf, resolveUrl } from './rules/LegadoHttp';
import { MANWA_PAGE_FORMAT_HEADER, MANWA_PAGE_FORMAT, MANWA_STABLE_IMAGE_ORIGIN,
  MANWA_BACKUP_IMAGE_ORIGIN } from './ManwaPageFormat';

export const MANWA_SOURCE_ID: string = '3626981005458690352';
export const MANWA_EXTENSION_ID: string = 'native-manwayuplus';

const ORIGIN: string = 'https://manwadz.cc';
const cookieSession: HttpCookieSession = new HttpCookieSession(ORIGIN);

export function clearManwaCookies(): Promise<void> {
  return cookieSession.clear();
}
const SEARCH_SIZE: number = 20;
const IMAGE_SIZE: number = 60;

interface SearchResponse {
  code?: number;
  data?: SearchData;
}

interface SearchData {
  total?: number;
  list?: SearchEntry[];
}

interface SearchEntry {
  id?: number;
  title?: string;
  author?: string;
  cover?: string;
}

interface ImageRoute {
  url?: string;
  type?: string;
}

interface ImageResponse {
  code?: number;
  data?: ImageData;
}

interface ImageData {
  images?: ImageEntry[];
  pagination?: ImagePagination;
}

interface ImageEntry {
  url?: string;
}

interface ImagePagination {
  current_page?: number;
  total?: number;
  total_pages?: number;
}

function comicPath(remoteId: string): string {
  if (/^\d+$/.test(remoteId)) return `/comic/${remoteId}`;
  if (/^\/comic\/\d+$/.test(remoteId)) return remoteId;
  throw new Error('漫蛙漫画编号无效');
}

function chapterPath(comic: string, remoteId: string): string {
  if (/^\d+$/.test(remoteId)) return `${comic}/${remoteId}`;
  if (remoteId.startsWith(`${comic}/`) && /^\/comic\/\d+\/\d+$/.test(remoteId)) return remoteId;
  throw new Error('漫蛙章节编号无效');
}

export class ManwaSourceAdapter implements SourceAdapter {
  readonly sourceId: string = MANWA_SOURCE_ID;
  readonly capabilities: SourceCapability[] = ['search', 'searchPagination', 'details', 'chapters', 'pages'];

  private readonly preferBackupImageRoute: () => Promise<boolean>;

  constructor(preferBackupImageRoute: () => Promise<boolean> = (): Promise<boolean> => Promise.resolve(false)) {
    this.preferBackupImageRoute = preferBackupImageRoute;
  }

  async search(query: string, page: number): Promise<SourceMangaPage> {
    const keyword = query.trim();
    if (!keyword) return { items: [], hasNextPage: false };
    const address = `${ORIGIN}/api/search?keyword=${encodeURIComponent(keyword)}&page=${page}&page_size=${SEARCH_SIZE}`;
    const data = JSON.parse((await fetchText(new LegadoRequestSpec(address, 'GET', {}, ''), cookieSession)).body) as SearchResponse;
    if (data.code !== 200 || !data.data?.list) throw new Error('漫蛙搜索返回异常');
    const items: SourceMangaResult[] = [];
    for (const row of data.data.list) {
      if (!row.id || !row.title) continue;
      const remoteId = comicPath(String(row.id));
      items.push({ sourceId: this.sourceId, remoteId, title: row.title, author: row.author,
        coverUri: row.cover, detailUrl: ORIGIN + remoteId });
    }
    return { items, hasNextPage: data.data.list.length === SEARCH_SIZE && (data.data.total ?? 0) > page * SEARCH_SIZE };
  }

  async getDetails(remoteId: string): Promise<SourceMangaDetails> {
    const path = comicPath(remoteId);
    const payload = await fetchText(new LegadoRequestSpec(ORIGIN + path, 'GET', {}, ''), cookieSession);
    const document = parseHtml(payload.body);
    const title = document.selectAll('#page-title')[0]?.textContent().trim();
    if (!title) throw new Error('漫蛙详情页缺少标题');
    const cover = document.selectAll('.comic-cover')[0]?.attr('data-src');
    return { sourceId: this.sourceId, remoteId: path, title, detailUrl: payload.url,
      coverUri: cover ? resolveUrl(payload.url, cover) : undefined,
      author: document.selectAll('#author-container')[0]?.textContent().trim(),
      description: document.selectAll('.comic-desc')[0]?.textContent().trim(),
      status: document.selectAll('#status')[0]?.textContent().trim(),
      genres: document.selectAll('#tagsContainer .tag').map((node): string => node.textContent().trim()) };
  }

  async getChapters(remoteId: string): Promise<SourceChapter[]> {
    const path = comicPath(remoteId);
    const payload = await fetchText(new LegadoRequestSpec(ORIGIN + path, 'GET', {}, ''), cookieSession);
    const document = parseHtml(payload.body);
    this.assertDetail(document);
    const chapters: SourceChapter[] = [];
    for (const node of document.selectAll('a.chapter-item')) {
      const id = node.attr('data-id');
      const href = node.attr('href');
      const name = node.attr('data-title')?.trim();
      if (!id || !/^\d+$/.test(id) || href !== `${path}/${id}` || !name) continue;
      const number = /(?:第\s*)?(\d+(?:\.\d+)?)\s*[话話章节節回]/.exec(name);
      const day = /\d{4}-\d{2}-\d{2}/.exec(node.textContent());
      const date = day ? Date.parse(`${day[0]}T00:00:00+08:00`) : 0;
      chapters.push({ remoteId: href, name, chapterNumber: number ? Number(number[1]) : -1,
        url: resolveUrl(payload.url, href), dateUploaded: Number.isFinite(date) ? date : 0 });
    }
    return chapters;
  }

  async getPages(remoteId: string, chapterRemoteId: string): Promise<PageDescriptor[]> {
    const comic = comicPath(remoteId);
    const chapter = chapterPath(comic, chapterRemoteId);
    const detail = await fetchText(new LegadoRequestSpec(ORIGIN + comic, 'GET', {}, ''), cookieSession);
    const document = parseHtml(detail.body);
    this.assertDetail(document);
    const access = document.selectAll('a.chapter-item').find((node): boolean => node.attr('href') === chapter);
    if (access?.attr('data-locked') !== 'false') throw new Error('漫蛙未公开该章节的页图');
    const payload = await fetchText(new LegadoRequestSpec(ORIGIN + chapter, 'GET', {}, ''), cookieSession);
    const routesJson = /window\.IMAGE_SOURCES\s*=\s*(\[[^\r\n]*\]);/.exec(payload.body)?.[1];
    const routes: ImageRoute[] = routesJson ? JSON.parse(routesJson) as ImageRoute[] : [];
    const available = routes.filter((route: ImageRoute): boolean => route.type === 'no').map((route): string => route.url ?? '');
    const preferred = await this.preferBackupImageRoute()
      ? MANWA_BACKUP_IMAGE_ORIGIN : MANWA_STABLE_IMAGE_ORIGIN;
    const alternate = preferred === MANWA_BACKUP_IMAGE_ORIGIN ? MANWA_STABLE_IMAGE_ORIGIN : MANWA_BACKUP_IMAGE_ORIGIN;
    const imageOrigin = available.includes(preferred) ? preferred : available.includes(alternate) ? alternate : '';
    if (!imageOrigin) throw new Error('漫蛙章节未提供受支持的公开图片线路');
    const id = chapter.slice(chapter.lastIndexOf('/') + 1);
    const pages: PageDescriptor[] = [];
    const headers: Record<string, string> = {};
    headers['Referer'] = payload.url;
    headers[MANWA_PAGE_FORMAT_HEADER] = MANWA_PAGE_FORMAT;
    const apiHeaders: Record<string, string> = {};
    apiHeaders['Referer'] = payload.url;
    const origin = originOf(payload.url);
    let totalPages = 1;
    let totalImages = 0;
    for (let page = 1; page <= totalPages; page++) {
      const address = `${origin}/api/comic/image/${id}?page=${page}&page_size=${IMAGE_SIZE}&image_source=${encodeURIComponent(imageOrigin)}`;
      const response = await fetchText(new LegadoRequestSpec(address, 'GET', apiHeaders, ''), cookieSession);
      const envelope = JSON.parse(response.body) as ImageResponse;
      const data = envelope.data;
      if (envelope.code !== 200 || !data?.images || !data.pagination || data.pagination.current_page !== page) {
        throw new Error('漫蛙页图列表不可用');
      }
      if (page === 1) {
        totalPages = data.pagination.total_pages ?? 0;
        totalImages = data.pagination.total ?? 0;
        if (totalPages < 1 || totalPages > 30 || totalImages < 1) throw new Error('漫蛙页图分页超出范围');
      }
      for (const entry of data.images) {
        if (!entry.url || originOf(entry.url) !== imageOrigin) throw new Error('漫蛙页图地址超出公开线路');
        pages.push({ index: pages.length, url: entry.url, headers });
      }
    }
    if (pages.length !== totalImages) throw new Error('漫蛙页图列表不完整，请刷新重试');
    return pages;
  }

  async listExploreCategories(): Promise<SourceExploreCategory[]> { return []; }

  async getExplore(_categoryId: string, _page: number): Promise<SourceMangaPage> {
    return { items: [], hasNextPage: false };
  }

  private assertDetail(document: HtmlDocument): void {
    if (document.selectAll('#page-title').length === 0) throw new Error('漫蛙详情页不可用');
  }
}
