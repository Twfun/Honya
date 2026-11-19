import { HtmlDocument, parseHtml } from './HtmlDocument';
import { unpackPublicChapterScript } from './PublicChapterScript';

export const MANBEN_ORIGIN: string = 'https://www.manben.com';
const CHAPTER: RegExp = /^\/m([1-9]\d*)\/$/;
const WORK: RegExp = /^\/mh-[a-z0-9-]+\/$/i;
const SIGNED_IMAGE: RegExp = /^https:\/\/[a-z0-9-]+\.cdndm5\.com\/\d+\/(\d+)\/[a-z0-9_./-]+\?[^\s"'<>]+$/i;

export function readManbenPages(body: string, remoteId: string, chapterRemoteId: string, address: string): string[] {
  const chapterId: string = CHAPTER.exec(chapterRemoteId)?.[1] ?? '';
  if (!chapterId || !WORK.test(remoteId) || address !== MANBEN_ORIGIN + chapterRemoteId) {
    throw new Error('漫本章节地址无效');
  }
  const document = parseHtml(body);
  const workLink: string = document.selectAll('#comicTitle a#chapter')[0]?.attr('href') ?? '';
  if (workLink !== remoteId) throw new Error('漫本章节与作品不匹配');
  const activeChapter: string = /\bCHAPTER_ID\s*=\s*(\d+);/.exec(body)?.[1] ?? '';
  const activeWork: string = /\bCOMIC_MID\s*=\s*(\d+);/.exec(body)?.[1] ?? '';
  if (chapterId !== activeChapter || !activeWork) throw new Error('漫本未返回可读章数据');
  const values: Object[] = readPackedGallery(document);
  if (values.length === 0) throw new Error('漫本未返回已验证的公开图集');
  const pages: string[] = [];
  for (const value of values) {
    if (typeof value !== 'string' || SIGNED_IMAGE.exec(value)?.[1] !== activeWork ||
      !value.substring(value.indexOf('?')).split('&').some((part: string): boolean =>
        part === '?cid=' + chapterId || part === 'cid=' + chapterId)) {
      throw new Error('漫本公开页图与章节不匹配');
    }
    pages.push(value);
  }
  return pages;
}

export function readPackedGallery(document: HtmlDocument): Object[] {
  for (const node of document.selectAll('script')) {
    const raw: string = node.textContent();
    if (!raw.includes('newImgs') || !raw.includes('.split(')) continue;
    const decoded: string = unpackPublicChapterScript(raw);
    const list: string = /^\s*(?:var\s+)?newImgs\s*=\s*(\[[^;\r\n]+\])\s*;?\s*$/.exec(decoded)?.[1] ?? '';
    if (!list) continue;
    const values: Object = JSON.parse(list) as Object;
    if (!Array.isArray(values) || values.length === 0) return [];
    return values as Object[];
  }
  return [];
}
