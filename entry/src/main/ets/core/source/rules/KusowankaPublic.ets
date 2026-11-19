import { HtmlNode, parseHtml, querySelectorAll } from './HtmlDocument';

const SITE: string = 'https://kusowanka.com';
interface Term { id?: string | number; name?: string; }
export type KusowankaFetch = (address: string) => Promise<string>;
function normalized(name: string): string { return name.toLowerCase().replace(/[^\p{L}\p{N}]+/gu, ' ').trim(); }
export async function kusowankaSearchUrl(query: string, page: number, fetch: KusowankaFetch): Promise<string | undefined> {
  if (!Number.isSafeInteger(page) || page < 1) throw new Error('Kusowanka 搜索页码无效');
  const terms: string[] = query.split(',').map((part: string): string => part.trim()).filter((part: string): boolean => part.length > 0);
  if (terms.length > 8 || query.length > 300) throw new Error('Kusowanka 每次最多查询 8 个标签');
  const ids: string[] = [];
  for (const term of terms) {
    const minus: boolean = term.startsWith('-');
    const name: string = normalized(minus ? term.substring(1) : term);
    if (!name) return undefined;
    const words: string = name.split(' ').filter((word: string): boolean => word.length > 2).join(' ');
    const result: Term[] = JSON.parse(await fetch(`${SITE}/inc/search.php?type=tags&name=${encodeURIComponent(words)}`)) as Term[];
    if (!Array.isArray(result) || result.length > 1000) throw new Error('Kusowanka 官方标签响应无效');
    const found: Term | undefined = result.find((item: Term): boolean => typeof item.name === 'string' &&
      normalized(parseHtml(`<span>${item.name}</span>`).root.textContent()) === name);
    const id: string = found?.id === undefined ? '' : String(found.id);
    if (!/^[1-9]\d{0,10}$/.test(id)) return undefined;
    ids.push(`${minus ? '-' : '+'}${id},`);
  }
  return `${SITE}/search/?qt_key=${encodeURIComponent(ids.join(''))}&qa_key=&qc_key=&qp_key=&qm_key=&page=${page}`;
}
export function kusowankaPostUrl(node: HtmlNode): string {
  if ((node.attr('class') ?? '').split(/\s+/).includes('blacklisted') || querySelectorAll(node, '.box_preview.mp4').length > 0) return '';
  const href: string = querySelectorAll(node, 'a[href]')[0]?.attr('href') ?? '';
  const path: string = href.startsWith(SITE + '/') ? href.substring(SITE.length) : href;
  return /^\/post\/[1-9]\d{0,10}\/$/.test(path) ? path : '';
}
export function kusowankaPostTitle(node: HtmlNode): string {
  const href: string = kusowankaPostUrl(node);
  const current: string = querySelectorAll(node, 'button#lk[post_id]')[0]?.attr('post_id') ?? '';
  const id: string = current || (href ? href.split('/')[2] : '');
  return /^[1-9]\d{0,10}$/.test(id) ? `Post ${id}` : '';
}
export function kusowankaChapterTitle(node: HtmlNode): string {
  return 'Post' + (querySelectorAll(node, '.post_image .alert').length > 0 ? '（需授权）' : '');
}
export function readKusowankaPages(body: string, address: string): string[] {
  const match: RegExpExecArray | null = /^https:\/\/kusowanka\.com\/post\/([1-9]\d{0,10})\/$/.exec(address);
  const document = parseHtml(body);
  if (!match || querySelectorAll(document.root, 'button#lk[post_id]')[0]?.attr('post_id') !== match[1] ||
    querySelectorAll(document.root, '.post_image .alert').length > 0 || querySelectorAll(document.root, '.box_preview.mp4').length > 0) {
    throw new Error('Kusowanka 此条目需会员授权、属于视频或来源无效');
  }
  const images: HtmlNode[] = querySelectorAll(document.root, '.preview_image img[data-src]');
  if (images.length !== 1) throw new Error('Kusowanka 未提供游客公开图片');
  let image: string = images[0].attr('data-src') ?? '';
  if (!/^https:\/\/m[1-9]\.kusowanka\.com\/samples\/[A-Za-z0-9_./-]+\.(?:jpe?g|png|webp|gif)$/.test(image) ||
    image.split('/').some((part: string): boolean => part === '.' || part === '..')) throw new Error('Kusowanka 公开图片地址无效');
  const expand: HtmlNode[] = querySelectorAll(document.root, 'button.expand[data-type]');
  if (expand.length > 1) throw new Error('Kusowanka 原图按钮重复');
  if (expand.length === 1) {
    const type: string = expand[0].attr('data-type') ?? '';
    if (!/^(?:jpe?g|png|webp|gif)$/.test(type)) throw new Error('Kusowanka 原图类型不受支持');
    image = image.substring(0, image.lastIndexOf('.')).replace('/samples/', '/original/') + '.' + type;
  }
  return [image];
}
