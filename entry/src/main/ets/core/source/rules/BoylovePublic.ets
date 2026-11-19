import { SourceChapter } from '../SourceAdapterContracts';
import { HtmlDocument, HtmlNode, querySelectorAll } from './HtmlDocument';

export const BOYLOVE_ORIGIN = 'https://boylove.cc';
export const BOYLOVE_MEDIA = 'https://img.boylove.cc';
export const BOYLOVE_STRIPS = '#boylove-strips-';
const WORK = /^\/home\/book\/index\/id\/([1-9]\d{0,11})$/;
const CHAPTER = /^\/home\/book\/capter\/id\/[1-9]\d{0,11}$/;
const COVER = /^\/(?:bookimages\/(?:Uploads\/)?img)\/\d{8}\/[A-Za-z0-9_-]+\.(?:jpe?g|png|webp)$/i;
const MEDIA = /^https:\/\/img\.boylove\.cc\/bookimages\/(?:img\/)?\d{8}\/[A-Za-z0-9_-]+\.(?:jpe?g|png|webp)(?:\?w=\d{1,5}_\d{1,5}(?:\.\d+)?)?$/i;
const CATALOG = /\/home\/(?:api\/(?:getpage\/tp\/1-topestmh-\d+|searchk\?)|Api\/getDailyUpdate\.html\?)/;

interface BoyloveCatalogItem {
  readonly id: number;
  readonly title: string;
  readonly image?: string;
  readonly auther?: string;
}

interface BoyloveCatalogPage {
  readonly list: BoyloveCatalogItem[];
  readonly lastPage: boolean;
}

interface BoyloveListing {
  readonly succ: boolean;
  readonly result: BoyloveCatalogPage | BoyloveCatalogItem[];
}

interface BoyloveChapter {
  readonly id: number;
  readonly title: string;
  readonly isvip: string | number;
  readonly score: number;
  readonly create_time: string;
}

interface BoyloveDirectory {
  readonly succ: boolean;
  readonly result?: BoyloveDirectoryPage;
}

interface BoyloveDirectoryPage {
  readonly list: BoyloveChapter[];
}

interface BoyloveCanvasPage {
  readonly id: number;
  readonly src: string;
}

export function normalizeBoyloveListing(url: string, body: string): string {
  if (!CATALOG.test(url)) return body;
  const listing = JSON.parse(body) as BoyloveListing;
  const daily = Array.isArray(listing.result);
  const page = listing.result as BoyloveCatalogPage;
  const rows = daily ? listing.result as BoyloveCatalogItem[] : page?.list;
  if (listing.succ !== true || !Array.isArray(rows)) throw new Error('香香腐宅公开检索结果无效');
  const items = rows.filter((item: BoyloveCatalogItem): boolean => Number.isSafeInteger(item?.id) &&
    item.id > 0 && typeof item.title === 'string' && item.title.trim().length > 0).map(
    (item: BoyloveCatalogItem): BoyloveCatalogItem => {
      const cover = (item.image ?? '').replace(BOYLOVE_MEDIA, '');
      return { id: item.id, title: item.title, auther: item.auther, image: COVER.test(cover) ? BOYLOVE_MEDIA + cover : '' };
    });
  const lastPage = daily ? rows.length < 10 : page.lastPage !== false;
  return JSON.stringify({ items, lastPage });
}

export function boyloveWorkId(remoteId: string): string {
  const path = remoteId.startsWith(BOYLOVE_ORIGIN + '/') ? remoteId.substring(BOYLOVE_ORIGIN.length) : remoteId;
  const match = WORK.exec(path);
  if (!match) throw new Error('香香腐宅公开作品地址无效');
  return match[1];
}

export function readBoyloveChapters(body: string, guestChapter?: string): SourceChapter[] {
  const directory = JSON.parse(body) as BoyloveDirectory;
  const rows = directory.result?.list;
  if (directory.succ !== true || !Array.isArray(rows)) throw new Error('香香腐宅公开目录无效');
  const result: SourceChapter[] = [];
  const seen = new Set<number>();
  for (const row of rows) {
    if (!Number.isSafeInteger(row?.id) || row.id < 1 || typeof row.title !== 'string' || !row.title.trim() ||
      seen.has(row.id)) continue;
    seen.add(row.id);
    const path = '/home/book/capter/id/' + row.id;
    const guest = (row.isvip === '0' || row.isvip === 0) && row.score === 0;
    if (guestChapter !== undefined && (!guest || path !== guestChapter)) continue;
    const date = Date.parse((row.create_time ?? '').replace(' ', 'T') + '+08:00');
    result.push({ remoteId: path, url: BOYLOVE_ORIGIN + path, name: row.title + (guest ? '' : '（需授权）'),
      chapterNumber: seen.size, dateUploaded: Number.isFinite(date) ? date : undefined });
  }
  return result.reverse();
}

export function readBoylovePages(document: HtmlDocument, body: string, remoteId: string, chapter: string): string[] {
  const owner = boyloveWorkId(remoteId);
  if (!CHAPTER.test(chapter)) throw new Error('香香腐宅公开章节地址无效');
  const chapterId = chapter.substring('/home/book/capter/id/'.length);
  const feedback = '/home/user/feedback.html?manhua_id=' + owner + '&capter_id=' + chapterId;
  if (!document.selectAll('a[href^="/home/user/feedback.html?"]').some((link: HtmlNode): boolean =>
    link.attr('href') === feedback)) throw new Error('香香腐宅公开章节归属无效');
  const slots = document.selectAll('section.reader-cartoon-chapter .reader-cartoon-image[data-page]');
  if (slots.length === 0 || slots.length > 1000) throw new Error('香香腐宅章节未提供公开页图');
  const view = /function firstMergeImg\s*\(scrollTop\)\s*\{([\s\S]*?)\}\s*\$\(window\)\.scroll/.exec(body)?.[1];
  if (view === undefined) throw new Error('香香腐宅公开阅读器格式无效');
  let strips = 0;
  let canvasPages: BoyloveCanvasPage[] = [];
  if (view.trim()) {
    const imageData = /\bvar imageData\s*=\s*(\[[^\r\n]*\]);/.exec(view)?.[1];
    strips = Number(/\bvar randomClass\s*=\s*(\d{1,2});/.exec(view)?.[1]);
    if (!imageData || !Number.isInteger(strips) || strips < 2 || strips > 64) {
      throw new Error('香香腐宅公开图片条带参数无效');
    }
    canvasPages = JSON.parse(imageData) as BoyloveCanvasPage[];
    if (!Array.isArray(canvasPages) || canvasPages.length !== slots.length) throw new Error('香香腐宅公开图片条带列表无效');
  }
  return slots.map((slot: HtmlNode, index: number): string => {
    const n = index + 1;
    const image = querySelectorAll(slot, 'img[id="webp' + n + '"]')[0];
    const url = image?.attr('data-original') ?? '';
    if (slot.attr('data-page') !== String(n) || image?.attr('src') !== BOYLOVE_MEDIA + '/static/images/load.png' ||
      !MEDIA.test(url)) throw new Error('香香腐宅公开图片地址或顺序无效');
    if (strips === 0) return url;
    if (canvasPages[index]?.id !== index || canvasPages[index]?.src !== url) throw new Error('香香腐宅公开图片条带与页序不符');
    return url + BOYLOVE_STRIPS + strips;
  });
}

export function boyloveImageStripCount(markedUrl: string): number {
  const separator = markedUrl.indexOf(BOYLOVE_STRIPS);
  if (separator < 0) return 0;
  const parts = markedUrl.substring(separator + BOYLOVE_STRIPS.length);
  if (!MEDIA.test(markedUrl.substring(0, separator)) || !/^\d{1,2}$/.test(parts) || Number(parts) < 2 || Number(parts) > 64) {
    throw new Error('香香腐宅公开图片条带地址无效');
  }
  return Number(parts);
}
