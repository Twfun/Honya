import { HtmlDocument, HtmlNode, parseHtml } from './HtmlDocument';
import { fetchText, LegadoRequestSpec, originOf, RequestCancellation, resolveUrl } from './LegadoHttp';

export const JUNMEITU_ORIGIN: string = 'https://meijuntu.com';
export const JUNMEITU_PAGE: string = 'junmeitu-public://';
const GALLERY_PATH: RegExp = /^https:\/\/meijuntu\.com\/(?:beauty|handsome|news|street)\/[A-Za-z0-9_-]{1,200}\.html$/;
const DEFERRED_PAGE: RegExp = /^junmeitu-public:\/\/((?:beauty|handsome|news|street)\/[A-Za-z0-9_-]{1,200})\/([1-9]\d{0,2})$/;
const MAX_IMAGES: number = 200;
const DESKTOP_AGENT: string = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/149.0.0.0 Safari/537.36';

function mediaAddress(node: HtmlNode, address: string): string {
  const raw: string = node.attr('data-original') || node.attr('data-src') || node.attr('data-lazy-src') || node.attr('src') || '';
  const image: string = resolveUrl(address, raw);
  if (!/^https:\/\/[A-Za-z0-9-]+\.wujituku\.com\/[A-Za-z0-9_./%-]+\.(?:jpe?g|png|webp|gif)$/i.test(image)) {
    throw new Error('俊美图公开图片地址无效');
  }
  return image;
}

function verifyGallery(document: HtmlDocument, address: string, parent: string): void {
  const breadcrumbs: HtmlNode[] = document.selectAll('.position a');
  if (!breadcrumbs.some((item: HtmlNode): boolean => resolveUrl(address, item.attr('href') ?? '') === parent)) {
    throw new Error('俊美图页面不属于选中的公开相册');
  }
}

function albumImage(document: HtmlDocument, address: string, page: number): string {
  const indexes: HtmlNode[] = document.selectAll('.pages > span');
  if ((indexes.length > 0 && Number(indexes[0].textContent().trim()) !== page) || (page > 1 && indexes.length === 0)) {
    throw new Error('俊美图相册页码不匹配');
  }
  const images: HtmlNode[] = document.selectAll('.pictures img');
  if (images.length !== 1) throw new Error('俊美图未提供唯一公开照片');
  return mediaAddress(images[0], address);
}

export async function readJunmeituPages(baseUrl: string, selected: string, chapter: string,
  load: (address: string) => Promise<HtmlDocument>): Promise<string[]> {
  const address: string = resolveUrl(baseUrl, selected);
  const chapterAddress: string = resolveUrl(baseUrl, chapter);
  if (originOf(baseUrl) !== JUNMEITU_ORIGIN || !GALLERY_PATH.test(address) ||
    (chapterAddress !== address && chapterAddress !== address + '#0')) {
    throw new Error('俊美图公开相册地址无效');
  }
  const document: HtmlDocument = await load(address);
  verifyGallery(document, address, address);
  const news: HtmlNode[] = document.selectAll('.news-body img');
  if (news.length > 0) return news.map((node: HtmlNode): string => mediaAddress(node, address));
  const stem: string = address.substring(0, address.length - 5);
  let total: number = 1;
  for (const node of document.selectAll('.pages > a')) {
    const text: string = node.textContent().trim();
    if (!/^[0-9]{1,4}$/.test(text)) continue;
    const n: number = Number(text);
    const url: string = resolveUrl(address, node.attr('href') ?? '');
    if (url !== (n === 1 ? address : stem + '-' + n + '.html')) throw new Error('俊美图相册分页地址无效');
    total = Math.max(total, n);
  }
  if (total > MAX_IMAGES) throw new Error('俊美图相册超过 200 张');
  const output: string[] = [albumImage(document, address, 1)];
  const galleryPath = stem.substring(JUNMEITU_ORIGIN.length + 1);
  for (let page: number = 2; page <= total; page++) {
    output.push(JUNMEITU_PAGE + galleryPath + '/' + page);
  }
  return output;
}

export async function resolveJunmeituPage(value: string, cancellation: RequestCancellation): Promise<string> {
  const match = DEFERRED_PAGE.exec(value);
  const page = Number(match?.[2]);
  if (!match || page < 2 || page > MAX_IMAGES) throw new Error('俊美图公开页码无效');
  const stem = JUNMEITU_ORIGIN + '/' + match[1];
  const target = stem + '-' + page + '.html';
  cancellation.throwIfCancelled();
  const response = await fetchText(new LegadoRequestSpec(target, 'GET', {
    'User-Agent': DESKTOP_AGENT, 'Referer': stem + '.html', 'Accept': 'text/html'
  }, ''), undefined, (origin: string): boolean => origin === JUNMEITU_ORIGIN);
  cancellation.throwIfCancelled();
  if (response.url !== target) throw new Error('俊美图公开图片重定向无效');
  const document = parseHtml(response.body);
  verifyGallery(document, target, stem + '.html');
  return albumImage(document, target, page);
}
