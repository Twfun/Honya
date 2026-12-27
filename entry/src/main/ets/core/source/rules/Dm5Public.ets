import { HtmlDocument, HtmlNode, querySelectorAll } from './HtmlDocument';
import { readPackedGallery } from './ManbenPublic';

export const DM5_ORIGIN: string = 'https://m.dm5.com';
const WORK = /^\/(manhua(?:-[a-z0-9-]+|[1-9]\d{0,8}))\/$/i;
const CHAPTER = /^\/m([1-9]\d{0,8})\/$/;
const MEDIA = /^https:\/\/[a-z0-9-]+\.cdndm5\.com\/\d+\/(\d+)\/(\d+)\/[a-z0-9_.%-]+\.(?:jpg|jpeg|png|webp)(?:\?[^\s"'<>#]+)?$/i;

export function readDm5WorkLink(node: HtmlNode): string {
  const link = node.attr('href') || querySelectorAll(node, 'a[href]')[0]?.attr('href') || '';
  const path = link.split('?')[0];
  return WORK.test(path) ? path : '';
}

export function readDm5Pages(work: string, chapter: string, workBody: string, reader: HtmlDocument, readerBody: string): string[] {
  const chapterId = CHAPTER.exec(chapter)?.[1];
  const mangaId = /\bDM5_COMIC_MID\s*=\s*(\d+)\s*;/.exec(workBody)?.[1];
  if (!WORK.test(work) || !chapterId || !mangaId || /\bDM5_CID\s*=\s*(\d+)\s*;/.exec(readerBody)?.[1] !== chapterId ||
    /\bDM5_MID\s*=\s*(\d+)\s*;/.exec(readerBody)?.[1] !== mangaId) {
    throw new Error('动漫屋章节与作品不匹配');
  }
  const gallery = readPackedGallery(reader);
  if (gallery.length < 1 || gallery.length > 2000) throw new Error('动漫屋未提供游客可读页图');
  const pages: string[] = [];
  const seen = new Set<string>();
  for (const raw of gallery) {
    if (typeof raw !== 'string') throw new Error('动漫屋页图来源或归属无效');
    const match = MEDIA.exec(raw);
    if (!match || match[1] !== mangaId || match[2] !== chapterId || seen.has(raw)) {
      throw new Error('动漫屋页图来源或归属无效');
    }
    seen.add(raw);
    pages.push(raw);
  }
  return pages;
}
