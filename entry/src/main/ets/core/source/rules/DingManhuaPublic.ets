import { SourceChapter } from '../SourceAdapterContracts';
import { HtmlDocument } from './HtmlDocument';

export const DING_ORIGIN = 'https://www.dingmanhua.com';
const BOOK = /^\/comic\/([1-9]\d{0,9})\.html$/;
const CHAPTER = /^\/chapter\/([1-9]\d{0,9})-([1-9]\d{0,9})\.html$/;
const FOLDER = /^https:\/\/image\d+\.dingmanhua\.com\/mh\/([a-z0-9_-]+)\/([^/\\\s"<>]{1,255})\/$/i;

interface DingChapter {
  id: number;
  contentId: number;
  chapterName: string;
  createdAt?: string;
}

interface DingDirectory {
  chapters?: DingChapter[];
}

interface DingResult {
  code: number;
  data?: DingDirectory;
}

export function dingDirectoryPath(remoteId: string): string {
  const work = BOOK.exec(remoteId)?.[1];
  if (!work) throw new Error('顶漫画作品地址无效');
  return '/comic/' + work;
}

export function readDingChapters(json: Object | undefined, remoteId: string, address: string): SourceChapter[] {
  const result = json as DingResult;
  const items = result?.data?.chapters;
  const work = BOOK.exec(remoteId)?.[1];
  if (!work || address !== DING_ORIGIN + dingDirectoryPath(remoteId) || result?.code !== 0 ||
    !Array.isArray(items) || items.length < 1 || items.length > 10000) throw new Error('顶漫画未返回有效目录');
  const seen = new Set<number>();
  return items.map((chapter: DingChapter, i: number): SourceChapter => {
    if (chapter?.contentId !== Number(work) || !Number.isSafeInteger(chapter.id) || chapter.id < 1 ||
      chapter.id > 9999999999 || seen.has(chapter.id) || !chapter.chapterName?.trim()) {
      throw new Error('顶漫画章节与作品不匹配或重复');
    }
    seen.add(chapter.id);
    const path = '/chapter/' + work + '-' + chapter.id + '.html';
    const number = /第\s*(\d+(?:\.\d+)?)\s*[话話回章]/.exec(chapter.chapterName)?.[1];
    const time = Date.parse((chapter.createdAt ?? '').replace(' ', 'T') + '+08:00');
    return { remoteId: path, url: DING_ORIGIN + path, name: chapter.chapterName.trim(),
      chapterNumber: number ? Number(number) : items.length - i, dateUploaded: Number.isFinite(time) ? time : undefined };
  });
}

export function readDingPages(doc: HtmlDocument, remoteId: string, chapter: string, address: string): string[] {
  const work = BOOK.exec(remoteId)?.[1];
  if (!work || CHAPTER.exec(chapter)?.[1] !== work || address !== DING_ORIGIN + chapter ||
    !doc.selectAll('a[href="' + remoteId + '"]').length) throw new Error('顶漫画章节与作品不匹配');
  for (const script of doc.selectAll('script')) {
    const text = script.textContent();
    const folder = /\bvar\s+pasd\s*=\s*"([^"]{1,512})"/.exec(text)?.[1] ?? '';
    if (!folder) continue;
    const count = Number(/\bvar\s+num\s*=\s*eval\("(\d{1,4})"\)/.exec(text)?.[1]);
    const path = FOLDER.exec(folder)?.[2];
    if (!path || path === '.' || path === '..' || !Number.isInteger(count) || count < 1 || count > 2000) break;
    const prefix = folder.slice(0, -path.length - 1) + encodeURIComponent(path) + '/';
    const urls: string[] = [];
    for (let i = 1; i <= count; i++) urls.push(prefix + i + '.webp');
    return urls;
  }
  throw new Error('顶漫画未提供游客可读的公开页图');
}
