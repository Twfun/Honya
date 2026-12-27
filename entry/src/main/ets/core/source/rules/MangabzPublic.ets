import { PageDescriptor } from '../../domain/Models';
import { fetchText, LegadoRequestSpec, RequestCancellation } from './LegadoHttp';
import { parseHtml } from './HtmlDocument';
import { unpackPublicChapterScript } from './PublicChapterScript';

export const MANGABZ_ORIGIN: string = 'https://yymanhua.com';
export const MANGABZ_MEDIA: string = 'https://image.yymanhua.com';
export const MANGABZ_PAGE: string = 'mangabz-public://';
const BOOK: RegExp = /^\/([1-9]\d*)yy\/$/;
const CHAPTER: RegExp = /^\/m([1-9]\d*)\/$/;
const PAGE: RegExp = /^mangabz-public:\/\/([1-9]\d*)\/([1-9]\d*)\/([1-9]\d{0,3})$/;
const MEDIA_PATH: RegExp = /^\/(\d+)_[a-z0-9_-]+\.(?:jpe?g|png|webp|gif)$/i;
const LANGUAGE: string = 'yymanhua_lang=2';

interface MangabzChapter {
  readonly total: number;
  readonly stamp: string;
  readonly sign: string;
  readonly pages: Map<number, string>;
}
const chapters = new Map<string, MangabzChapter>();
const loading = new Map<string, Promise<void>>();

function saveMangabzChapter(work: string, chapter: string, body: string, url: string): MangabzChapter {
  if (url !== MANGABZ_ORIGIN + '/m' + chapter + '/') throw new Error('Mangabz 官方章节地址无效');
  const document = parseHtml(body);
  const links = document.selectAll('.reader-title a');
  if (links[1]?.attr('href') !== '/' + work + 'yy/' || links[2]?.attr('href') !== '/m' + chapter + '/' ||
    /\bisVip\s*=\s*"([^"]+)"/.exec(body)?.[1] !== 'False' ||
    /\bYYMANHUA_USERID\s*=\s*(\d+)\s*;/.exec(body)?.[1] !== '0') {
    throw new Error('Mangabz 本章未开放游客阅读或归属无效');
  }
  const chapterId: string = /\bYYMANHUA_CID\s*=\s*(\d+)/.exec(body)?.[1] ?? '';
  const workId: string = /\bYYMANHUA_MID\s*=\s*(\d+)/.exec(body)?.[1] ?? '';
  const total: number = Number(/\bYYMANHUA_IMAGE_COUNT\s*=\s*(\d+)\s*;/.exec(body)?.[1] ?? '');
  const stamp: string = /\bYYMANHUA_VIEWSIGN_DT\s*=\s*["']([0-9 :/-]+)["']/.exec(body)?.[1] ?? '';
  const sign: string = /\bYYMANHUA_VIEWSIGN\s*=\s*["']([a-f0-9]{32})["']/i.exec(body)?.[1] ?? '';
  if (chapterId !== chapter || workId !== work || !Number.isSafeInteger(total) || total < 1 || total > 2000 || !stamp || !sign) {
    throw new Error('Mangabz 官方游客章数据无效');
  }
  const state: MangabzChapter = { total, stamp, sign, pages: new Map<number, string>() };
  const key: string = work + '/' + chapter;
  chapters.delete(key);
  if (chapters.size >= 10) chapters.delete(chapters.keys().next().value);
  chapters.set(key, state);
  return state;
}

export function readMangabzPages(remoteId: string, chapterId: string, body: string, url: string): PageDescriptor[] {
  const work: string = BOOK.exec(remoteId)?.[1] ?? '';
  const chapter: string = CHAPTER.exec(chapterId)?.[1] ?? '';
  if (!work || !chapter) throw new Error('Mangabz 作品或章节地址无效');
  const state: MangabzChapter = saveMangabzChapter(work, chapter, body, url);
  const pages: PageDescriptor[] = [];
  for (let i: number = 0; i < state.total; i++) {
    pages.push({ index: i, url: MANGABZ_PAGE + work + '/' + chapter + '/' + (i + 1) });
  }
  return pages;
}

function parseMangabzBatch(body: string, work: string, chapter: string, page: number, total: number): string[] {
  const content: string = unpackPublicChapterScript(body);
  const pix: string = /\bpix="([^"]+)"/.exec(content)?.[1] ?? '';
  const owner: RegExpExecArray | null = /^https:\/\/image\.yymanhua\.com\/\d+\/(\d+)\/(\d+)$/.exec(pix);
  const packed: string = /\bpvalue=(\[[^;\r\n]+\]);/.exec(content)?.[1] ?? '';
  const query: RegExpExecArray | null = /\bpix\+pvalue\[i\]\+"(\?cid=(\d+)&key=[a-f0-9]{32}&uk=)"/i.exec(content);
  if (!owner || owner[1] !== work || owner[2] !== chapter || !query || query[2] !== chapter ||
    !packed || /\b(?:hd_c|isrevtt)\b/.test(content)) throw new Error('Mangabz 官方游客页图响应无效');
  const values: Object = JSON.parse(packed) as Object;
  if (!Array.isArray(values) || values.length < 1 || values.length > 15 || page + values.length - 1 > total) {
    throw new Error('Mangabz 官方页序无效');
  }
  return (values as Object[]).map((value: Object, index: number): string => {
    if (typeof value !== 'string' || Number(MEDIA_PATH.exec(value)?.[1]) !== page + index) {
      throw new Error('Mangabz 官方页序无效');
    }
    return pix + value + query[1];
  });
}

async function loadMangabzBatch(key: string, work: string, chapter: string, page: number, refresh: boolean): Promise<void> {
  const readerUrl: string = MANGABZ_ORIGIN + '/m' + chapter + '/';
  let state: MangabzChapter | undefined = chapters.get(key);
  if (!state || refresh) {
    const reader = await fetchText(new LegadoRequestSpec(readerUrl, 'GET', { 'Cookie': LANGUAGE, 'Referer': readerUrl }, ''),
      undefined, (origin: string): boolean => origin === MANGABZ_ORIGIN);
    state = saveMangabzChapter(work, chapter, reader.body, reader.url);
  }
  if (page > state.total) throw new Error('Mangabz 页码超出官网章节范围');
  const address: string = readerUrl + 'chapterimage.ashx?cid=' + chapter + '&page=' + page + '&key=&_cid=' + chapter +
    '&_mid=' + work + '&_dt=' + encodeURIComponent(state.stamp) + '&_sign=' + state.sign;
  const response = await fetchText(new LegadoRequestSpec(address, 'GET',
    { 'Cookie': LANGUAGE, 'Referer': readerUrl, 'X-Requested-With': 'XMLHttpRequest' }, ''),
    undefined, (origin: string): boolean => origin === MANGABZ_ORIGIN);
  if (response.url !== address) throw new Error('Mangabz 官方页图地址重定向无效');
  const signed: string[] = parseMangabzBatch(response.body, work, chapter, page, state.total);
  for (let i: number = 0; i < signed.length; i++) state.pages.set(page + i, signed[i]);
}

export async function resolveMangabzPage(descriptor: string, cancellation: RequestCancellation,
  staleUrl?: string): Promise<string> {
  const match: RegExpExecArray | null = PAGE.exec(descriptor);
  if (!match) throw new Error('Mangabz 游客页图地址无效');
  const key: string = match[1] + '/' + match[2];
  const page: number = Number(match[3]);
  while (true) {
    cancellation.throwIfCancelled();
    const cached: string | undefined = chapters.get(key)?.pages.get(page);
    if (cached && cached !== staleUrl) return cached;
    const inFlight: Promise<void> | undefined = loading.get(key);
    if (inFlight) {
      await inFlight;
      continue;
    }
    const operation: Promise<void> = loadMangabzBatch(key, match[1], match[2], page, staleUrl !== undefined)
      .finally(() => { loading.delete(key); });
    loading.set(key, operation);
    await operation;
    cancellation.throwIfCancelled();
    const url: string | undefined = chapters.get(key)?.pages.get(page);
    if (!url) throw new Error('Mangabz 官网页图未返回');
    return url;
  }
}

export function mangabzPageReferer(descriptor: string): string {
  const match: RegExpExecArray | null = PAGE.exec(descriptor);
  if (!match) throw new Error('Mangabz 游客页图地址无效');
  return MANGABZ_ORIGIN + '/m' + match[2] + '/';
}
