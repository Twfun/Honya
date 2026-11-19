import { parseHtml, HtmlNode } from './HtmlDocument';

export const SIN90_ORIGIN: string = 'https://www.90mh.cc';
export const SIN90_MOBILE: string = 'https://m.90mh.cc';
const CHAPTER: RegExp = /^\/manhua\/([a-z0-9-]+)\/([1-9]\d*)\.html$/i;
const IMAGE_PATH: RegExp = /^https?:\/\/[a-z0-9-]+\.(?:haotu90\.top|502215\.com)(\/images\/comic\/\d+\/\d+\/[a-z0-9_%-]+\.(?:jpe?g|png|webp|gif))$/i;

export function sin90ChapterPath(remoteId: string, chapterId: string): string {
  const work: string = remoteId.replace(/^https:\/\/www\.90mh\.cc(?=\/)/, '');
  const path: string = chapterId.replace(/^https:\/\/www\.90mh\.cc(?=\/)/, '');
  const chapter: RegExpExecArray | null = CHAPTER.exec(path);
  if (!chapter || work !== '/manhua/' + chapter[1] + '/') throw new Error('90漫画网章节与作品不匹配');
  return path;
}

export interface Sin90Reader {
  readonly pageCount: number;
  readonly firstImagePath: string;
}

export function readSin90VisibleReader(body: string, chapterPath: string, address: string): Sin90Reader {
  if (address !== SIN90_MOBILE + chapterPath) throw new Error('90漫画网移动章节地址无效');
  const doc = parseHtml(body);
  const work: string = chapterPath.substring(0, chapterPath.lastIndexOf('/') + 1);
  const owner: string = doc.selectAll('.title3 h1 a')[0]?.attr('href') ?? '';
  const count: string = doc.selectAll('#k_total')[0]?.textContent().trim() ?? '';
  const wrap: HtmlNode | undefined = doc.selectAll('#chapter-image')[0];
  const image: string = doc.selectAll('#chapter-image img')[0]?.attr('src') ?? '';
  const path: string = IMAGE_PATH.exec(image)?.[1] ?? '';
  if (owner !== SIN90_MOBILE + work || !/^[1-9]\d*$/.test(count) || !path || !wrap ||
    !/^display:\s*block;?$/i.test(wrap.attr('style')?.trim() ?? '') || doc.selectAll('#ip-body').length > 0) {
    throw new Error('90漫画网移动站未开放游客读图');
  }
  return { pageCount: Number(count), firstImagePath: path };
}

export function readSin90Pages(body: string, chapterPath: string, address: string, reader: Sin90Reader): string[] {
  if (address !== SIN90_ORIGIN + chapterPath) throw new Error('90漫画网章节地址无效');
  const chapter: RegExpExecArray | null = CHAPTER.exec(chapterPath);
  const scripts: HtmlNode[] = parseHtml(body).selectAll('body > script');
  for (const node of scripts) {
    const script: string = node.textContent();
    const imageList: string = /\bchapterImages\s*=\s*(\[[^;\r\n]+\])\s*;/.exec(script)?.[1] ?? '';
    if (!imageList) continue;
    const work: string = /\bcomicUrl\s*=\s*"https?:\/\/www\.90mh\.cc(\/manhua\/[a-z0-9-]+\/)"/i.exec(script)?.[1] ?? '';
    const prefix: string = /\bchapterPath\s*=\s*"(images\/comic\/\d+\/\d+\/)"/.exec(script)?.[1] ?? '';
    if (!chapter || work !== '/manhua/' + chapter[1] + '/' || !prefix.endsWith('/' + chapter[2] + '/')) {
      throw new Error('90漫画网页图与章节不匹配');
    }
    const values: Object = JSON.parse(imageList) as Object;
    if (!Array.isArray(values) || values.length !== reader.pageCount) break;
    const pages: string[] = (values as Object[]).map((value: Object): string => {
      if (typeof value !== 'string' || !IMAGE_PATH.test(value)) throw new Error('90漫画网页图地址无效');
      return value.replace(/^http:/i, 'https:');
    });
    if (IMAGE_PATH.exec(pages[0] ?? '')?.[1] !== reader.firstImagePath) break;
    return pages;
  }
  throw new Error('90漫画网未返回已核对的完整公开页图');
}
