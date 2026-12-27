import { HtmlNode, parseHtml } from './HtmlDocument';

export const MANHUAWU_ORIGIN: string = 'https://www.mhua5.com';
const WORK: RegExp = /^\/index\.php\/comic\/[a-z0-9-]+$/i;
const CHAPTER: RegExp = /^\/index\.php\/chapter\/([1-9]\d*)$/;
const READER_ACCESS: RegExp = /\breadPic\(\s*\d+\s*,\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*\)\s*;/;
const IMAGE: RegExp = /^https?:\/\/(?:s\d+\.(?:baozimh\.com|bzcdn\.net)|oss\.mkzcdn\.com)\/[a-z0-9_%/.-]+\.(?:jpg|jpeg|webp|png)(?:!cover-\d+)?$/i;

export function readManhuawuPages(body: string, remoteId: string, chapterRemoteId: string, address: string): string[] {
  const chapter: string = CHAPTER.exec(chapterRemoteId)?.[1] ?? '';
  if (!chapter || !WORK.test(remoteId) || address !== MANHUAWU_ORIGIN + chapterRemoteId) {
    throw new Error('漫画屋章节地址无效');
  }
  const document = parseHtml(body);
  if (document.selectAll('.read__crumb a.crumb__title')[0]?.attr('href') !== remoteId ||
    document.selectAll('.read__crumb a.last-crumb')[0]?.attr('href') !== chapterRemoteId) {
    throw new Error('漫画屋章节与作品不匹配');
  }
  const access: RegExpExecArray | null = READER_ACCESS.exec(body);
  const price: string = document.selectAll('.buy-box .price')[0]?.textContent().trim() ?? '';
  if (!access || access[1] !== chapter || access[2] !== '0' || access[3] !== '0' || price !== '0') {
    throw new Error('漫画屋未开放本章游客阅读');
  }
  const count: number = Number(document.selectAll('.page-index__btn .count')[0]?.textContent() ?? '');
  const urls: string[] = document.selectAll('img.lazy-read[data-original]')
    .map((node: HtmlNode): string => node.attr('data-original') ?? '');
  if (urls.length === 0 || urls.length !== count || !urls.every((url: string): boolean => IMAGE.test(url))) {
    throw new Error('漫画屋公开页图数量或地址无效');
  }
  return urls.map((url: string): string => url.replace(/^http:\/\//i, 'https://'));
}
