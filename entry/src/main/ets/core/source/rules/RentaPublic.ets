import { SourceChapter } from '../SourceAdapterContracts';
import { HtmlDocument, querySelectorAll } from './HtmlDocument';

export const RENTA_ORIGIN = 'https://tw.myrenta.com';
const SAMPLE_URL = 'https://re-reader.myrenta.com/epub/sample/{{@data-tid}}?caps=webp,jpeg';

export function isRentaSampleTemplate(rule: string): boolean {
  return rule === '@tmpl:' + SAMPLE_URL || rule === '@tmpl:' + SAMPLE_URL.replace('caps=webp', 'caps=avif,webp');
}

export function rentaSampleAddress(address: string): string {
  return /^https:\/\/re-reader\.myrenta\.com\/epub\/sample\/[1-9]\d{0,11}\?caps=avif,webp,jpeg$/.test(address)
    ? address.replace('caps=avif,webp', 'caps=webp') : address;
}

export function readRentaSamples(document: HtmlDocument, remoteId: string): SourceChapter[] {
  const book = /^\/(item|title)\/([1-9]\d{0,11})$/.exec(remoteId);
  const info = document.selectAll('#book-info[data-is-adult="0"]')[0];
  if (!book || !info || info.attr(book[1] === 'item' ? 'data-sid' : 'data-tid') !== book[2]) {
    throw new Error('亂搭未提供该作品的普通级公开试阅');
  }
  const list = document.selectAll('ul#title-list')[0];
  if (!list) throw new Error('亂搭没有公开卷次');
  const entries = querySelectorAll(list, 'li[id^="product-title-"]');
  if (entries.length > 2000) throw new Error('亂搭卷次超过上限');
  if (list.attr('data-order') === 'desc') entries.reverse();
  const chapters: SourceChapter[] = [];
  const seen = new Set<string>();
  for (let i = 0; i < entries.length; i++) {
    const item = entries[i];
    const tid = /^product-title-([1-9]\d{0,11})$/.exec(item.id())?.[1];
    if (!tid || seen.has(tid)) continue;
    const preview = querySelectorAll(item, '[data-preview="true"] a[data-gtm="sample"]')[0];
    const title = querySelectorAll(item, 'h3 a')[0];
    if (preview?.attr('href') !== RENTA_ORIGIN + '/smpl/' + tid || title?.attr('href') !== '/title/' + tid) continue;
    const name = title.textContent().trim();
    const url = SAMPLE_URL.replace('{{@data-tid}}', tid);
    seen.add(tid);
    chapters.push({ remoteId: url, url, name: name || '第 ' + (i + 1) + ' 卷', chapterNumber: i + 1 });
  }
  if (!chapters.length) throw new Error('亂搭当前没有可以公开试阅的卷次');
  return chapters.reverse();
}
