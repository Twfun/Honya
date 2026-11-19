import { PageDescriptor } from '../../domain/Models';
import { SourceChapter, SourceMangaDetails } from '../SourceAdapterContracts';
import { HtmlDocument } from './HtmlDocument';

export const DOUJIVA_ORIGIN: string = 'https://doujiva.com';
const SERIES: RegExp = /^https:\/\/doujiva\.com\/manga\/(-?[a-z0-9][a-z0-9-]{0,239})$/;
const SLUG: RegExp = /^-?[a-z0-9][a-z0-9-]{0,239}$/;
const CHAPTER: RegExp = /^[a-z0-9]{18,40}$/;
const MEDIA: RegExp = /^https:\/\/cdn\.doujiva\.com\/(-?[a-z0-9][a-z0-9-]{0,239})\/(?:chapter-[a-z0-9.-]+\/)?[a-z0-9_-]+\.(?:jpe?g|png|webp|gif|avif)$/i;

interface DoujivaTag {
  category: string;
  name: string;
}

interface DoujivaPage {
  number: number;
  imageUrl: string;
}

interface DoujivaChapter {
  id: string;
  number: number;
  pageCount: number;
  title?: string;
  createdAt?: string;
  pages?: DoujivaPage[];
}

interface DoujivaWork {
  slug: string;
  title: string;
  description?: string;
  coverUrl?: string;
  status?: string;
  tags?: DoujivaTag[];
  chapters?: DoujivaChapter[];
}

interface DoujivaReply {
  ok?: boolean;
  data?: DoujivaWork;
  meta?: DoujivaPagination;
}

interface DoujivaPagination {
  totalPages?: number;
}

export function doujivaEntryPath(value: Object | undefined): string {
  const work: DoujivaWork | undefined = value as DoujivaWork | undefined;
  return typeof work?.slug === 'string' && SLUG.test(work.slug) ? '/manga/' + work.slug : '';
}

export function doujivaHasNext(value: Object | undefined, page: number): boolean {
  const response: DoujivaReply | undefined = value as DoujivaReply | undefined;
  const total: number = response?.meta?.totalPages ?? 0;
  return response?.ok === true && Number.isSafeInteger(total) && page < total;
}

export function doujivaApiAddress(address: string): string {
  const slug: string = SERIES.exec(address)?.[1] ?? '';
  if (!slug) throw new Error('Doujiva 官方作品地址无效');
  return DOUJIVA_ORIGIN + '/api/v1/manga/' + slug;
}

export function readDoujivaDetails(value: Object | undefined, address: string, remoteId: string, sourceId: string): SourceMangaDetails {
  const work: DoujivaWork = readWork(value, address);
  const cover: string | undefined = work.coverUrl;
  const creators: string[] = [];
  const genres: string[] = [];
  for (const tag of work.tags ?? []) {
    if (!tag?.name) continue;
    if (tag.category === 'ARTIST' || tag.category === 'GROUP') creators.push(tag.name);
    if (tag.category === 'TAG' || tag.category === 'PARODY') genres.push(tag.name);
  }
  return {
    remoteId, sourceId, title: work.title, description: work.description, detailUrl: address,
    status: work.status?.toLowerCase(), coverUri: cover && MEDIA.exec(cover)?.[1] === work.slug ? cover : undefined,
    author: Array.from(new Set(creators)).join(', ') || undefined, genres: Array.from(new Set(genres))
  };
}

export function readDoujivaChapters(value: Object | undefined, address: string): SourceChapter[] {
  const work: DoujivaWork = readWork(value, address);
  return (work.chapters ?? []).filter((chapter: DoujivaChapter): boolean => CHAPTER.test(chapter.id)).map((chapter: DoujivaChapter): SourceChapter => {
    const url: string = address + '/read/' + chapter.id;
    const uploaded: number = Date.parse(chapter.createdAt ?? '');
    const number: number = Number.isFinite(chapter.number) ? chapter.number : 0;
    const name: string = '第 ' + number + ' 章' + (chapter.title ? ' · ' + chapter.title : '');
    return { remoteId: url, url, name, chapterNumber: number, dateUploaded: Number.isFinite(uploaded) ? uploaded : undefined };
  });
}

export function readDoujivaPages(value: Object | undefined, address: string, chapterUrl: string, viewer: HtmlDocument,
  html: string): PageDescriptor[] {
  const work: DoujivaWork = readWork(value, address);
  const selected: DoujivaChapter | undefined = work.chapters?.find((chapter: DoujivaChapter): boolean =>
    CHAPTER.test(chapter.id) && chapterUrl === address + '/read/' + chapter.id);
  const pages: DoujivaPage[] | undefined = selected?.pages;
  const first: string = viewer.selectAll('img[alt="Page 1"]')[0]?.attr('src') ?? '';
  if (!selected || !Array.isArray(pages) || pages.length === 0 || pages.length > 2000 || pages.length !== selected.pageCount ||
    first !== pages[0].imageUrl) throw new Error('Doujiva 未返回已选择章节的公开网页阅读器');
  const seen: Set<string> = new Set<string>();
  return pages.map((page: DoujivaPage, index: number): PageDescriptor => {
    if (!page || page.number !== index + 1 || MEDIA.exec(page.imageUrl)?.[1] !== work.slug ||
      !html.includes(page.imageUrl) || seen.has(page.imageUrl)) throw new Error('Doujiva 公开网页图片或页序不匹配');
    seen.add(page.imageUrl);
    return { index, url: page.imageUrl, headers: { 'Referer': chapterUrl } };
  });
}

function readWork(value: Object | undefined, address: string): DoujivaWork {
  const response: DoujivaReply | undefined = value as DoujivaReply | undefined;
  const work: DoujivaWork | undefined = response?.data;
  if (!work || response?.ok !== true || typeof work.title !== 'string' || !work.title.trim() ||
    SERIES.exec(address)?.[1] !== work.slug) throw new Error('Doujiva 公开作品无效');
  return work;
}
