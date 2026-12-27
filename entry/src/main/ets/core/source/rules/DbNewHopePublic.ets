import { HtmlDocument, HtmlNode, parseHtml } from './HtmlDocument';
import { fetchText, LegadoRequestSpec, RequestCancellation, resolveUrl } from './LegadoHttp';

export const DB_NEW_HOPE_ORIGIN = 'https://dbnewhope.com';
export const DB_NEW_HOPE_PAGE = 'db-new-hope-public://';
export const DB_NEW_HOPE_CHAPTER = /^https:\/\/dbnewhope\.com\/(english|francais|espanol)\/([1-9]\d{0,8})\/01\.php$/;
const PAGE = /^db-new-hope-public:\/\/(english|francais|espanol)\/([1-9]\d{0,8})\/([1-9]\d?)\/([1-9]\d?)$/;
const MAX_PAGES = 80;

function pageImage(chapter: string, document: HtmlDocument, page: number): string {
  const selected = document.selectAll('.nav select option[selected]');
  const images = document.selectAll('.image-wrapper img.manga-page');
  const raw = images[0]?.attr('src');
  const url = raw ? resolveUrl(chapter, raw) : '';
  const directory = chapter.substring(0, chapter.lastIndexOf('/') + 1);
  if (selected.length !== 1 || selected[0].attr('value') !== '?page=' + page ||
    images.length !== 1 || !url.startsWith(directory) ||
    !/^[\w-]{1,160}\.(?:png|jpe?g|webp)(?:\?v=\d{1,16})?$/i.test(url.substring(directory.length))) {
    throw new Error('DB New Hope 第 ' + page + ' 页内容无效');
  }
  return url;
}

export function dbNewHopePages(chapter: string, document: HtmlDocument, options: HtmlNode[]): string[] {
  const match = DB_NEW_HOPE_CHAPTER.exec(chapter);
  if (!match || options.length < 1 || options.length > MAX_PAGES) throw new Error('DB New Hope 章节或页数无效');
  const prefix = DB_NEW_HOPE_PAGE + match[1] + '/' + match[2] + '/' + options.length + '/';
  return options.map((option: HtmlNode, index: number): string => {
    if (option.attr('value') !== '?page=' + (index + 1)) throw new Error('DB New Hope 页码不连续');
    return index === 0 ? pageImage(chapter, document, 1) : prefix + (index + 1);
  });
}

export async function resolveDbNewHopePage(descriptor: string, cancellation: RequestCancellation): Promise<string> {
  const match = PAGE.exec(descriptor);
  if (!match || Number(match[3]) > MAX_PAGES || Number(match[4]) < 2 || Number(match[4]) > Number(match[3])) {
    throw new Error('DB New Hope 页码无效');
  }
  cancellation.throwIfCancelled();
  const chapter = DB_NEW_HOPE_ORIGIN + '/' + match[1] + '/' + match[2] + '/01.php';
  const address = chapter + '?page=' + match[4];
  const response = await fetchText(new LegadoRequestSpec(address, 'GET', { 'Referer': chapter }, ''), undefined,
    (origin: string): boolean => origin === DB_NEW_HOPE_ORIGIN, undefined, undefined, cancellation);
  cancellation.throwIfCancelled();
  if (response.url !== address) throw new Error('DB New Hope 页图地址无效');
  const document = parseHtml(response.body);
  if (document.selectAll('.nav select option').length !== Number(match[3])) {
    throw new Error('DB New Hope 章节已变化，请刷新页图');
  }
  return pageImage(chapter, document, Number(match[4]));
}
