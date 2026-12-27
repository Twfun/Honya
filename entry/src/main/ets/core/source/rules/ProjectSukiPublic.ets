import { HtmlDocument, HtmlNode, parseHtml } from './HtmlDocument';

export const SUKI_ORIGIN = 'https://projectsuki.com';
const BOOK = /^\/book\/([1-9]\d{0,9})$/;
const READER = /^\/read\/([1-9]\d{0,9})\/([1-9]\d{0,9})\/1$/;
const IMAGE = /^https:\/\/projectsuki\.com\/images\/gallery\/([1-9]\d{0,9})\/([a-f0-9]{32})\/(\d{1,6})(?:\?\d*)?$/;

interface SukiImages {
  src: string;
  chapter_id: number;
}

export function sukiRequest(remoteId: string, chapter: string, doc: HtmlDocument): string {
  const work = BOOK.exec(remoteId)?.[1];
  const match = READER.exec(chapter);
  const first = doc.selectAll('img[src*="/images/gallery/"]').some((node: HtmlNode): boolean => {
    const image = IMAGE.exec(node.attr('src') ?? '');
    return !!image && image[1] === work && Number(image[3]) === 1;
  });
  if (!work || !match || work !== match[1] || !first) throw new Error('Project Suki 没有提供本章公开首图');
  return JSON.stringify({ bookid: Number(work), chapterid: Number(match[2]), first: 'true' });
}

export function readSukiPages(json: Object | undefined, chapter: string): string[] {
  const match = READER.exec(chapter);
  const payload = json as SukiImages;
  if (!match || !payload || payload.chapter_id !== Number(match[2]) || typeof payload.src !== 'string' ||
    payload.src.length > 2 * 1024 * 1024) throw new Error('Project Suki 章节与作品不匹配');
  const nodes = parseHtml(payload.src).selectAll('img[src]');
  if (!nodes.length || nodes.length > 2000) throw new Error('Project Suki 章节图片为空或超限');
  let folder = '';
  return nodes.map((node: HtmlNode, index: number): string => {
    const src = node.attr('src') ?? '';
    const image = IMAGE.exec(src);
    if (!image || image[1] !== match[1] || (folder && image[2] !== folder) || Number(image[3]) !== index + 1) {
      throw new Error('Project Suki 本章公开图片不连续或来源有误');
    }
    folder = image[2];
    return src;
  });
}
