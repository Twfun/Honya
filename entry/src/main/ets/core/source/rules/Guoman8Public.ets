import { SourceChapter } from '../SourceAdapterContracts';
import { HtmlDocument, querySelectorAll } from './HtmlDocument';
import { unpackPublicChapterScript } from './PublicChapterScript';

export const GUOMAN_ORIGIN = 'https://www.guoman8.cc';
const BOOK = /^\/([1-9]\d{0,9})\/$/;
const CHAPTER = /^\/([1-9]\d{0,9})\/([0-9]{1,12})\.html$/;
const CDN = 'https://images.720rs.com';

interface GuomanChapter {
  bid: number;
  cid: string;
  burl: string;
  fc: number;
  fs: string[];
}

export function guomanAddress(remoteId: string, chapterId?: string): string {
  const book = BOOK.exec(remoteId)?.[1];
  if (!book || (chapterId !== undefined && CHAPTER.exec(chapterId)?.[1] !== book)) {
    throw new Error('国漫吧作品或章节地址无效');
  }
  return GUOMAN_ORIGIN + (chapterId ?? remoteId);
}

export function readGuomanChapters(document: HtmlDocument, remoteId: string): SourceChapter[] {
  const book = BOOK.exec(remoteId)?.[1];
  if (!book) throw new Error('国漫吧作品地址无效');
  const entries: SourceChapter[] = [];
  const seen = new Set<string>();
  for (const list of document.selectAll('.chapter-list ul').reverse()) {
    for (const anchor of querySelectorAll(list, 'a')) {
      const path = (anchor.attr('href') ?? '').replace(/^https:\/\/www\.guoman8\.cc\//, '/');
      if (CHAPTER.exec(path)?.[1] !== book || seen.has(path)) continue;
      const name = (anchor.attr('title') ?? '').trim();
      if (!name) continue;
      if (entries.length >= 10000) throw new Error('国漫吧章节过多');
      seen.add(path);
      entries.push({ remoteId: path, name, url: GUOMAN_ORIGIN + path, chapterNumber: 0 });
    }
  }
  if (!entries.length) throw new Error('国漫吧暂无公开章节');
  return entries.map((item: SourceChapter, index: number): SourceChapter =>
    ({ remoteId: item.remoteId, name: item.name, url: item.url, chapterNumber: entries.length - index }));
}

export function readGuomanPages(body: string, remoteId: string, chapterId: string): string[] {
  const book = BOOK.exec(remoteId)?.[1];
  const raw = /^var cInfo=(\{.*\});$/.exec(unpackPublicChapterScript(body))?.[1];
  if (!raw) throw new Error('国漫吧未提供公开图片列表');
  const chapter = JSON.parse(raw) as GuomanChapter;
  if (chapter.bid !== Number(book) || chapter.burl !== remoteId || chapter.cid + '.html' !== chapterId ||
    !Array.isArray(chapter.fs) || chapter.fs.length !== chapter.fc || chapter.fc < 1 || chapter.fc > 2000) {
    throw new Error('国漫吧章节数据不完整');
  }
  return chapter.fs.map((path: string): string => {
    if (typeof path !== 'string' || path.length > 2048 || /%(?:2e|00|2f|5c)/i.test(path)) {
      throw new Error('国漫吧图像地址无效');
    }
    if (/^https?:\/\/tukaobei\.haotu90\.top\/images\/comic\/\d+\/\d+\/[\w-]+\.(?:jpe?g|webp|png)$/i.test(path)) {
      return path.replace(/^http:/, 'https:');
    }
    if (!/^\/(?:ManHuaKu|wangyi)\/[^\s\\?#]+?\.(?:png|webp|jpe?g)$/i.test(path) ||
      /(?:^|\/)\.{1,2}(?:\/|$)/.test(path)) throw new Error('国漫吧图像来源无效');
    return CDN + path;
  });
}
