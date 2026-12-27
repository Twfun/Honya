import { SourceChapter } from '../SourceAdapterContracts';
import { HtmlDocument } from './HtmlDocument';

export const INDIAN_ORIGIN = 'https://indianmanga.com';
const BOOK = /^\/api\/manga\/([a-z0-9_-]{1,180})$/i;
const READER = /^\/manga\/([a-z0-9_-]{1,180})\/chapter\/(\d+(?:\.\d+)?)$/i;
const UUID = /^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/;
const MEDIA = /^\/panels\/[a-f0-9-]{36}\/([a-f0-9-]{36})\/[A-Za-z0-9._-]+\.(?:webp|png|jpe?g)(?:\?[A-Za-z0-9_.%&=-]+)?$/;

interface IndianBook {
  id: string;
  slug: string;
}

interface IndianChapter {
  id: string;
  manga_id: string;
  title?: string;
  chapter_number: number;
  is_free: boolean;
  is_hidden: boolean;
  is_premium: boolean;
  is_scheduled: boolean;
  review_status: string;
  published_at: string;
}

interface IndianDirectory {
  items: IndianChapter[];
  total: number;
}

interface IndianPanel {
  chapter_id: string;
  panel_order: number;
  image_url: string;
}

interface IndianReader {
  manga: IndianBook;
  chapter: IndianChapter;
  panels: IndianPanel[];
}

function isOpen(chapter: IndianChapter): boolean {
  return chapter?.is_free === true && chapter.is_premium === false && chapter.is_hidden === false &&
    chapter.is_scheduled === false && chapter.review_status === 'approved' && UUID.test(chapter.id) &&
    UUID.test(chapter.manga_id) && Number.isFinite(chapter.chapter_number) && chapter.chapter_number >= 0 &&
    Date.parse(chapter.published_at) <= Date.now();
}

export function indianWebPath(remoteId: string): string {
  const slug = BOOK.exec(remoteId)?.[1];
  if (!slug) throw new Error('IndianManga 作品标识无效');
  return '/manga/' + slug;
}

export function readIndianChapters(json: Object | undefined, remoteId: string): SourceChapter[] {
  const result = json as IndianDirectory;
  const work = indianWebPath(remoteId);
  if (!Array.isArray(result?.items) || result.items.length !== result.total || result.total > 500) {
    throw new Error('IndianManga 章节目录不完整');
  }
  const seen = new Set<number>();
  const chapters: SourceChapter[] = [];
  for (const item of result.items) {
    if (!isOpen(item)) continue;
    const number = item.chapter_number;
    if (seen.has(number) || item.manga_id !== result.items[0].manga_id) throw new Error('IndianManga 章节重复或归属无效');
    seen.add(number);
    const path = work + '/chapter/' + number;
    const name = item.title?.trim() ?? '';
    chapters.push({ remoteId: path, name: 'Ch. ' + number + (name ? ' ' + name : ''),
      chapterNumber: number, url: INDIAN_ORIGIN + path, dateUploaded: Date.parse(item.published_at) });
  }
  if (!chapters.length) throw new Error('IndianManga 暂无游客可读章节');
  return chapters.sort((a: SourceChapter, b: SourceChapter): number => b.chapterNumber - a.chapterNumber);
}

function findReader(node: Object, depth: number): IndianReader | undefined {
  if (!node || typeof node !== 'object' || depth > 20) return undefined;
  const reader = node as IndianReader;
  if (reader.manga && reader.chapter && Array.isArray(reader.panels)) return reader;
  const record = node as Record<string, Object>;
  for (const key of Object.keys(record)) {
    const found = findReader(record[key], depth + 1);
    if (found) return found;
  }
  return undefined;
}

function readerData(doc: HtmlDocument): IndianReader | undefined {
  const chunks: string[] = [];
  for (const script of doc.selectAll('script')) {
    const text = script.textContent().trim().replace(/;$/, '');
    if (!text.startsWith('self.__next_f.push([1,') || !text.endsWith('])')) continue;
    const chunk = JSON.parse(text.slice(text.indexOf('['), -1)) as Object[];
    if (typeof chunk[1] === 'string') chunks.push(chunk[1]);
  }
  for (const line of chunks.join('').split('\n')) {
    if (!line.includes('"panels":') || !/^[a-f0-9]+:[\[{]/.test(line)) continue;
    const reader = findReader(JSON.parse(line.slice(line.indexOf(':') + 1)) as Object, 0);
    if (reader) return reader;
  }
  return undefined;
}

export function readIndianPages(doc: HtmlDocument, remoteId: string, chapter: string, address: string): string[] {
  const match = READER.exec(chapter);
  const slug = BOOK.exec(remoteId)?.[1];
  if (!slug || !match || match[1] !== slug || address !== INDIAN_ORIGIN + chapter) {
    throw new Error('IndianManga 章节地址与作品不匹配');
  }
  const data = readerData(doc);
  if (!data || !isOpen(data.chapter) || data.manga.slug !== slug || data.chapter.manga_id !== data.manga.id ||
    data.chapter.chapter_number !== Number(match[2]) || data.panels.length < 1 || data.panels.length > 2000) {
    throw new Error('IndianManga 未提供本章的公开图片');
  }
  data.panels.sort((a: IndianPanel, b: IndianPanel): number => a.panel_order - b.panel_order);
  const base = data.panels[0].panel_order;
  return data.panels.map((panel: IndianPanel, i: number): string => {
    if (panel.chapter_id !== data.chapter.id || (base !== 0 && base !== 1) || panel.panel_order !== base + i ||
      MEDIA.exec(panel.image_url)?.[1] !== data.manga.id) throw new Error('IndianManga 图片顺序或归属无效');
    return INDIAN_ORIGIN + panel.image_url;
  });
}
