import { PageDescriptor } from '../../domain/Models';
import { SourceChapter, SourceMangaDetails, SourceMangaPage, SourceMangaResult } from '../SourceAdapterContracts';
import { fetchText, LegadoRequestSpec, RequestCancellation } from './LegadoHttp';

export const DOUDOU_ORIGIN: string = 'https://doudoudoujin.com';
const MEDIA: RegExp = /^https:\/\/storage-prod\.doudoujin\.ai\/manga-storage-prod\.doudoujin\.ai\/(?:[a-z0-9_-]+\/)*[a-z0-9_-]+\.(?:png|jpe?g|webp|gif|avif)$/i;
const CURSOR: RegExp = /^[0-9A-HJKMNP-TV-Z]{26}$/;
const PART: RegExp = /^[^\s\/?#%\\\u0000-\u001f\u007f]{1,160}$/;

interface DouDouGenre {
  name: string;
}

interface DouDouSeries {
  id: string;
  slug: string;
  title: string;
  author?: string;
  description?: string;
  thumbnailUrl?: string;
  status?: string;
  genres?: DouDouGenre[];
  paidAccessEnabled?: boolean;
}

interface DouDouCatalogue {
  items: DouDouSeries[];
  next?: string;
}

interface DouDouChapter {
  slug: string;
  seriesId: string;
  title: string;
  language?: string;
  status: string;
  chapterNumber?: number;
  publishDate?: string;
  totalPageCount?: number;
  pages?: DouDouImage[];
}

interface DouDouImage {
  pageNumber: number;
  imageUrl: string;
}

interface DouDouDirectory {
  series: DouDouSeries;
  mangas: DouDouChapter[];
}

export async function readDouDouCatalogue(query: string | undefined, page: number, sourceId: string, cancellation?: RequestCancellation): Promise<SourceMangaPage> {
  if (!Number.isSafeInteger(page) || page < 1 || page > 20 || (query !== undefined && page !== 1)) {
    return { items: [], hasNextPage: false };
  }
  const keyword: string = query?.trim().toLowerCase() ?? '';
  const results: Map<string, SourceMangaResult> = new Map<string, SourceMangaResult>();
  const seen: Set<string> = new Set<string>();
  let cursor: string = '';
  for (let index: number = 1; index <= 20; index++) {
    const search: string = cursor ? '?after=' + cursor : '';
    const result: Record<string, Object> = await loadDouDouData('/series', 'routes/_layout.series._index', search, cancellation);
    const catalogue: DouDouCatalogue = result['series'] as DouDouCatalogue;
    if (!catalogue || !Array.isArray(catalogue.items)) throw new Error('DouDouDoujin 公开目录无效');
    const next: string = catalogue.next ?? '';
    if (next && (!CURSOR.test(next) || seen.has(next))) throw new Error('DouDouDoujin 公开目录游标无效');
    if (query !== undefined || index === page) {
      for (const work of catalogue.items) {
        if (!validSeries(work)) continue;
        if (keyword && !work.title.toLowerCase().includes(keyword) && !work.author?.toLowerCase().includes(keyword)) continue;
        const remoteId: string = '/series/' + work.slug;
        results.set(remoteId, {
          remoteId, sourceId, title: work.title, author: work.author,
          detailUrl: DOUDOU_ORIGIN + '/series/' + encodeURIComponent(work.slug), coverUri: media(work.thumbnailUrl)
        });
      }
    }
    if ((query === undefined && index === page) || !next) {
      return { items: Array.from(results.values()), hasNextPage: query === undefined && index < 20 && !!next };
    }
    seen.add(next);
    cursor = next;
  }
  throw new Error('DouDouDoujin 公开目录超过安全分页上限');
}

export async function readDouDouDetails(remoteId: string, sourceId: string, cancellation?: RequestCancellation): Promise<SourceMangaDetails> {
  const directory: DouDouDirectory = await loadDouDouDirectory(remoteId, cancellation);
  const work: DouDouSeries = directory.series;
  return {
    remoteId, sourceId, title: work.title, author: work.author, description: work.description,
    detailUrl: DOUDOU_ORIGIN + '/series/' + encodeURIComponent(work.slug), coverUri: media(work.thumbnailUrl),
    status: work.status, genres: work.genres?.map((genre: DouDouGenre): string => genre.name)
      .filter((name: string): boolean => typeof name === 'string' && name.length > 0)
  };
}

export async function readDouDouChapters(remoteId: string, cancellation?: RequestCancellation): Promise<SourceChapter[]> {
  const directory: DouDouDirectory = await loadDouDouDirectory(remoteId, cancellation);
  if (directory.series.paidAccessEnabled !== false) return [];
  return directory.mangas.filter((chapter: DouDouChapter): boolean => publicChapter(chapter, directory.series.id))
    .sort((first: DouDouChapter, second: DouDouChapter): number => (second.chapterNumber ?? 0) - (first.chapterNumber ?? 0))
    .map((chapter: DouDouChapter): SourceChapter => {
      const published: number = Date.parse(chapter.publishDate ?? '');
      return {
        remoteId: '/mangas/' + chapter.slug, name: chapter.title, chapterNumber: chapter.chapterNumber ?? 0,
        url: DOUDOU_ORIGIN + '/mangas/' + encodeURIComponent(chapter.slug), scanlator: chapter.language || undefined,
        dateUploaded: Number.isFinite(published) ? published : undefined
      };
    });
}

export async function readDouDouPages(remoteId: string, chapterId: string, cancellation?: RequestCancellation): Promise<PageDescriptor[]> {
  const slug: string = resourceSlug(chapterId, '/mangas/');
  const directory: DouDouDirectory = await loadDouDouDirectory(remoteId, cancellation);
  if (directory.series.paidAccessEnabled !== false || !directory.mangas.some((entry: DouDouChapter): boolean =>
    entry.slug === slug && publicChapter(entry, directory.series.id))) throw new Error('DouDouDoujin 所选章节未公开');
  const result: Record<string, Object> = await loadDouDouData('/mangas/' + encodeURIComponent(slug), 'routes/mangas.$id', '', cancellation);
  const chapter: DouDouChapter = result['manga'] as DouDouChapter;
  if (result['isAuthenticated'] !== false || !chapter || !publicChapter(chapter, directory.series.id) || chapter.slug !== slug ||
    !Array.isArray(chapter.pages) || chapter.pages.length === 0 || chapter.pages.length !== chapter.totalPageCount) {
    throw new Error('DouDouDoujin 未返回完整公开页图');
  }
  const pages: DouDouImage[] = chapter.pages.slice().sort((one: DouDouImage, two: DouDouImage): number =>
    one.pageNumber - two.pageNumber);
  return pages.map((page: DouDouImage, index: number): PageDescriptor => {
    const url: string | undefined = media(page.imageUrl);
    if (!url || page.pageNumber !== index + 1) throw new Error('DouDouDoujin 图片来源或页码无效');
    return { index, url, headers: { 'Referer': DOUDOU_ORIGIN + '/mangas/' + encodeURIComponent(slug) } };
  });
}

async function loadDouDouDirectory(remoteId: string, cancellation?: RequestCancellation): Promise<DouDouDirectory> {
  const slug: string = resourceSlug(remoteId, '/series/');
  const result: Record<string, Object> = await loadDouDouData('/series/' + encodeURIComponent(slug), 'routes/_layout.series.$id', '', cancellation);
  const series: DouDouSeries = result['series'] as DouDouSeries;
  const mangas: DouDouChapter[] = result['mangas'] as DouDouChapter[];
  if (!validSeries(series) || series.slug !== slug || !Array.isArray(mangas)) throw new Error('DouDouDoujin 公开作品无效');
  return { series, mangas };
}

function validSeries(work: DouDouSeries): boolean {
  return !!work && CURSOR.test(work.id) && typeof work.slug === 'string' && PART.test(work.slug) &&
    typeof work.title === 'string' && work.title.trim().length > 0;
}

function publicChapter(chapter: DouDouChapter, seriesId: string): boolean {
  return !!chapter && chapter.seriesId === seriesId && chapter.status === 'published' &&
    typeof chapter.slug === 'string' && PART.test(chapter.slug) && typeof chapter.title === 'string' && !!chapter.title.trim();
}

function resourceSlug(path: string, prefix: string): string {
  const relative: string = path.startsWith(DOUDOU_ORIGIN + '/') ? path.substring(DOUDOU_ORIGIN.length) : path;
  const slug: string = relative.startsWith(prefix) ? decodeURIComponent(relative.substring(prefix.length)) : '';
  if (!slug || slug === '.' || slug === '..' || !PART.test(slug)) throw new Error('DouDouDoujin 公开路径无效');
  return slug;
}

function media(address?: string): string | undefined {
  return typeof address === 'string' && MEDIA.test(address) ? address : undefined;
}

async function loadDouDouData(path: string, route: string, query: string = '', cancellation?: RequestCancellation): Promise<Record<string, Object>> {
  const address: string = DOUDOU_ORIGIN + path + '.data' + query;
  const headers: Record<string, string> = { 'Accept': 'application/json', 'Referer': DOUDOU_ORIGIN + path };
  const response = await fetchText(new LegadoRequestSpec(address, 'GET', headers, ''), undefined,
    (origin: string): boolean => origin === DOUDOU_ORIGIN, undefined, undefined, cancellation);
  if (response.url !== address) throw new Error('DouDouDoujin 官方路径重定向无效');
  const table: Object[] = JSON.parse(response.body) as Object[];
  if (!Array.isArray(table) || table.length === 0 || table.length > 20000) throw new Error('DouDouDoujin 数据表无效');
  const root: Record<string, Object> = table[0] as Record<string, Object>;
  const routeKey: string = Object.keys(root).find((key: string): boolean => table[Number(key.substring(1))] === route) ?? '';
  if (!/^_\d+$/.test(routeKey)) throw new Error('DouDouDoujin 数据路由无效');
  const decoder: DouDouStream = new DouDouStream(table);
  const record: Record<string, Object> = decoder.read(root[routeKey], 0) as Record<string, Object>;
  const data: Record<string, Object> = record?.['data'] as Record<string, Object>;
  if (!data || Array.isArray(data) || typeof data !== 'object') throw new Error('DouDouDoujin 公开数据无效');
  return data;
}

class DouDouStream {
  private readonly values: Object[];
  private readonly decoded: Map<number, Object> = new Map<number, Object>();
  private readonly visiting: Set<number> = new Set<number>();

  constructor(values: Object[]) {
    this.values = values;
  }

  read(reference: Object, levels: number): Object | undefined {
    if (typeof reference !== 'number' || !Number.isSafeInteger(reference) || reference >= this.values.length ||
      levels >= 48 || this.visiting.has(reference)) throw new Error('DouDouDoujin 数据引用无效');
    if (reference < 0) return undefined;
    const cached: Object | undefined = this.decoded.get(reference);
    if (cached !== undefined) return cached;
    const value: Object = this.values[reference];
    if (!value || typeof value !== 'object') return value;
    this.visiting.add(reference);
    let result: Object;
    if (Array.isArray(value)) {
      result = (value as Object[]).map((other: Object): Object | undefined => this.read(other, levels + 1));
    } else {
      const pairs: Record<string, Object> = value as Record<string, Object>;
      const fields: Record<string, Object | undefined> = {};
      for (const offset of Object.keys(pairs)) {
        const key: Object = this.values[Number(offset.substring(1))];
        if (!/^_\d+$/.test(offset) || typeof key !== 'string' || key === '__proto__' || key === 'prototype' ||
          key === 'constructor') throw new Error('DouDouDoujin 数据字段无效');
        fields[key] = this.read(pairs[offset], levels + 1);
      }
      result = fields;
    }
    this.visiting.delete(reference);
    this.decoded.set(reference, result);
    return result;
  }
}
