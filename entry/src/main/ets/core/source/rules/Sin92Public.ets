import { parseHtml, HtmlNode } from './HtmlDocument';

export const SIN92_ORIGIN: string = 'https://www.92mh.com';
const CHAPTER: RegExp = /^\/manhua\/([1-9]\d*)\/([1-9]\d*)\.html$/;
const IMAGE_ORIGIN: string = 'https://cover.alltucdn.cc';
const IMAGE_PATH: RegExp = /^\/images\/comic\/\d+\/\d+\/[a-z0-9_%-]+\.(?:jpe?g|png|webp|gif)$/i;

export function sin92ChapterPath(chapterRemoteId: string): string {
  const candidate: string = chapterRemoteId.replace(/^https?:\/\/www\.92mh\.com(?=\/)/i, '');
  if (!CHAPTER.test(candidate)) throw new Error('92漫画章节地址无效');
  return candidate;
}

export function readSin92Pages(body: string, remoteId: string, chapterPath: string, address: string): string[] {
  const match: RegExpExecArray | null = CHAPTER.exec(chapterPath);
  const work: string = remoteId.replace(/^https?:\/\/www\.92mh\.com(?=\/)/i, '');
  if (!match || work !== '/manhua/' + match[1] + '/' || address !== SIN92_ORIGIN + chapterPath) {
    throw new Error('92漫画章节与作品不匹配');
  }
  const scripts: HtmlNode[] = parseHtml(body).selectAll('body > script');
  for (const node of scripts) {
    const script: string = node.textContent();
    const imageList: string = /\bchapterImages\s*=\s*(\[[^;\r\n]+\])\s*;/.exec(script)?.[1] ?? '';
    if (!imageList) continue;
    if (!/\bchapterCanRead\s*=\s*1\s*;/.test(script) || !/\bchapterPrice\s*=\s*0\s*;/.test(script)) {
      throw new Error('92漫画未开放本章游客阅读');
    }
    const own: string = /\bcomicUrl\s*=\s*"https?:\/\/www\.92mh\.com(\/manhua\/\d+\/)"/.exec(script)?.[1] ?? '';
    const prefix: string = /\bchapterPath\s*=\s*"(images\/comic\/\d+\/\d+\/)"/.exec(script)?.[1] ?? '';
    if (own !== work || !prefix.endsWith('/' + match[2] + '/')) throw new Error('92漫画章节与作品不匹配');
    const values: Object = JSON.parse(imageList) as Object;
    if (!Array.isArray(values) || values.length === 0) break;
    return (values as Object[]).map((value: Object): string => {
      if (typeof value !== 'string') throw new Error('92漫画页图地址无效');
      const imagePath: string = value.startsWith('/') ? value : '/' + prefix + value;
      if (!IMAGE_PATH.test(imagePath)) throw new Error('92漫画页图地址无效');
      return IMAGE_ORIGIN + imagePath;
    });
  }
  throw new Error('92漫画未返回可读的公开页图');
}
