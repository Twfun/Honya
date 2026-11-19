import { decryptPublicReaderAes128Cbc } from './PublicReaderAes';
import util from '@ohos.util';
import { HtmlNode, parseHtml } from './HtmlDocument';

export const FAVCOMIC_ORIGIN: string = 'https://www.favcomic.com';
export const FAVCOMIC_MEDIA: string = 'https://cdn.favcomic.com';
export const FAVCOMIC_MARKER: string = '#favcomic-public';
const BOOK: RegExp = /^\/comic\/detail\/[a-z0-9-]+$/i;
const CHAPTER: RegExp = /^\/comic\/chapter\/([1-9]\d{14,21})$/;
const MEDIA_PATH: RegExp = /^https:\/\/cdn\.favcomic\.com\/file\/e-media\/app\/comic\/([1-9]\d{14,21}\/\d+)\/(\d+)-[a-z0-9_-]+\.(?:jpe?g|png|webp|gif)$/i;
const PAGE_FORMAT_KEY: string = 'NlgrYjYuRT5ic1hifSs9Tg==';

export function isFavComicPageUri(uri: string): boolean {
  return MEDIA_PATH.test(uri);
}

export function readFavComicPages(body: string, remoteId: string, chapterRemoteId: string, address: string): string[] {
  const chapter: string = CHAPTER.exec(chapterRemoteId)?.[1] ?? '';
  if (!chapter || !BOOK.test(remoteId) || address !== FAVCOMIC_ORIGIN + chapterRemoteId) {
    throw new Error('喜漫漫画官方章节地址无效');
  }
  const document = parseHtml(body);
  const reader: HtmlNode | undefined = document.selectAll('.comic_chapter_box')[0];
  const workLink: string = document.selectAll('a[onclick^="back("]')[0]?.attr('onclick') ?? '';
  if (!reader || workLink !== "back('" + remoteId + "')" || reader.attr('id') !== chapter) {
    throw new Error('喜漫漫画章节与作品不匹配');
  }
  if (reader.attr('code') !== '0') throw new Error('喜漫漫画本章未开放游客阅读');
  const images: HtmlNode[] = document.selectAll('.comic_chapter_box #content > img[data-src]');
  if (images.length === 0) throw new Error('喜漫漫画未返回公开页图');
  let folder: string = '';
  return images.map((node: HtmlNode, index: number): string => {
    const url: string = node.attr('data-src') ?? '';
    const match: RegExpExecArray | null = MEDIA_PATH.exec(url);
    if (!match || match[2] !== String(index + 1) || node.attr('data-index') !== match[2] ||
      (folder && folder !== match[1])) throw new Error('喜漫漫画公开页图地址或页序无效');
    folder = match[1];
    return url + (node.classes().includes('encrypted-image') ? FAVCOMIC_MARKER : '');
  });
}

export async function decodeFavComicImage(body: ArrayBuffer): Promise<ArrayBuffer> {
  if (body.byteLength <= 16 || body.byteLength % 16 !== 0) throw new Error('喜漫漫画图片封装无效');
  const bytesKey: Uint8Array = new util.Base64Helper().decodeSync(PAGE_FORMAT_KEY);
  const bytes: Uint8Array = await decryptPublicReaderAes128Cbc(body, bytesKey);
  return bytes.slice().buffer as ArrayBuffer;
}
