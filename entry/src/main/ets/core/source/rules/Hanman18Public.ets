import util from '@ohos.util';
import { HtmlNode, parseHtml } from './HtmlDocument';

export const HANMAN18_ORIGIN: string = 'https://hanman18.com';
const WORK: RegExp = /^\/manhwa\/[1-9]\d{0,8}$/;
const CHAPTER: RegExp = /^\/[1-9]\d{0,8}$/;
const PAGE_LIST: RegExp = /\bvar\s+slides_p_path\s*=\s*\[([^\]]{1,256000})\]/;
const PAGE_TOKEN: RegExp = /^[a-z0-9+/]{1,512}={0,2}$/i;
const PAGE_URL: RegExp = /^https:\/\/(?:azminv2\.)?hanman18\.com\/uploads\/chapters\/(\d{1,10})\/[a-z0-9_-]{1,80}\.(?:jpe?g|png|webp)$/i;

export function readHanman18Pages(body: string, workId: string, chapterId: string, address: string): string[] {
  const work: string = sitePath(workId);
  const chapter: string = sitePath(chapterId);
  if (!WORK.test(work) || !chapter.startsWith(work) || !CHAPTER.test(chapter.slice(work.length)) ||
    address !== HANMAN18_ORIGIN + chapter) throw new Error('HANMAN18 官方章节地址无效');
  const document = parseHtml(body);
  if (!document.selectAll('option[selected][value]').some((option: HtmlNode): boolean => option.attr('value') === address)) {
    throw new Error('HANMAN18 官方章节不匹配或当前访客不可读');
  }
  const list: string = PAGE_LIST.exec(body)?.[1] ?? '';
  if (!list) throw new Error('HANMAN18 未返回公开页图');
  const entries: string[] = list.trim().replace(/,\s*$/, '').split(',');
  if (entries.length > 2000) throw new Error('HANMAN18 官方页图数量超限');
  const decode = new util.Base64Helper();
  const text = util.TextDecoder.create('utf-8');
  let directory: string = '';
  const pages: string[] = entries.map((entry: string): string => {
    const token: string = entry.trim().replace(/^"(.*)"$/, '$1');
    if (!PAGE_TOKEN.test(token)) throw new Error('HANMAN18 官方页图编码无效');
    const decoded: string = text.decodeToString(decode.decodeSync(token));
    const url: string = decoded.startsWith('/') ? HANMAN18_ORIGIN + decoded : decoded;
    const match: RegExpExecArray | null = PAGE_URL.exec(url);
    if (!match || (directory && directory !== match[1])) throw new Error('HANMAN18 官方页图地址或归属无效');
    directory = match[1];
    return url;
  });
  if (new Set<string>(pages).size !== pages.length) throw new Error('HANMAN18 官方页图重复');
  return pages;
}

function sitePath(address: string): string {
  return address.startsWith(HANMAN18_ORIGIN + '/') ? address.slice(HANMAN18_ORIGIN.length) : address;
}
