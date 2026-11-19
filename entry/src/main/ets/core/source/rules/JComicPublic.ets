import http from '@ohos.net.http';
import util from '@ohos.util';
import { PageDescriptor } from '../../domain/Models';
import { SourceChapter } from '../SourceAdapterContracts';
import { HtmlDocument, HtmlNode, parseHtml } from './HtmlDocument';
import { getSourceUserAgent, HopResponse, parseHttpUrl, requestHttpHop, RequestCancellation, resolveUrl, withDefaultHeaders } from './LegadoHttp';

export const JCOMIC_ORIGIN: string = 'https://jcomic.net';
export const JCOMIC_MEDIA: string = 'https://images.jcomic.net';
export const JCOMIC_PAGE: string = 'jcomic-public://';
const SERIES: RegExp = /^\/(?:eps|page)\/[^/?#]+$/;
const CHAPTER: RegExp = /^\/page\/[^/?#]+(?:\/[1-9]\d*)?$/;
const DESCRIPTOR: RegExp = /^jcomic-public:\/\/([a-z0-9!%()._~*'-]+)\/([1-9]\d{0,3})$/i;
const COOKIE: RegExp = /^jcomic_access=([a-z0-9._=~%+\-]{1,256})(?:;|$)/i;
const MEDIA: RegExp = /^https:\/\/images\.jcomic\.net\/[a-f0-9]{24}\/\d+\/\d+\.(?:jpe?g|png|webp)\?[^\s"'<>#]+$/i;
const SIGNED_DATE: RegExp = /[?&]X-Amz-Date=(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})Z(?:&|$)/;
const COOKIE_NAME: string = 'jcomic_access=';

interface JComicSession {
  readonly cookie: string;
  readonly expiresAt: number;
}
interface JComicChapter {
  readonly urls: string[];
  readonly expiresAt: number;
  readonly cookie: string;
}
export interface JComicPageTarget {
  readonly url: string;
  readonly headers: Record<string, string>;
}

let guest: JComicSession | undefined;
let startingGuest: Promise<JComicSession> | undefined;
const chapters = new Map<string, JComicChapter>();
const loading = new Map<string, Promise<JComicChapter>>();

function readerPath(input: string, pattern: RegExp): string {
  const address = parseHttpUrl(resolveUrl(JCOMIC_ORIGIN, input));
  if (address.origin !== JCOMIC_ORIGIN || address.search || !pattern.test(address.pathname)) {
    throw new Error('JComic 官方作品或章节路径无效');
  }
  return address.pathname;
}

function readGuest(response: HopResponse): JComicSession | undefined {
  const header: Record<string, string | string[]> = response.header as Record<string, string | string[]>;
  const key: string | undefined = Object.keys(header).find((name: string): boolean => name.toLowerCase() === 'set-cookie');
  const value: string | string[] | undefined = key === undefined ? undefined : header[key];
  const candidates: string[] = Array.isArray(value) ? value.slice() : typeof value === 'string' ? [value] : [];
  const nativeValue: string | undefined = (response as http.HttpResponse).cookies;
  if (nativeValue) candidates.push(nativeValue);
  for (const raw of candidates) {
    if (typeof raw !== 'string') continue;
    const token: string = COOKIE.exec(raw.trim())?.[1] ?? '';
    const age: number = Number(/(?:^|;\s*)max-age=(\d+)(?:;|$)/i.exec(raw)?.[1] ?? '');
    if (token && /(?:^|;\s*)domain=\.?jcomic\.net(?:;|$)/i.test(raw) &&
      /(?:^|;\s*)secure(?:;|$)/i.test(raw) && Number.isSafeInteger(age) && age > 0 && age <= 86400) {
      return { cookie: COOKIE_NAME + token, expiresAt: Date.now() + age * 1000 };
    }
  }
  return undefined;
}

async function loadPage(address: string, cookie: string): Promise<HopResponse> {
  const headers: Record<string, string> = withDefaultHeaders({}, JCOMIC_ORIGIN + '/');
  if (cookie) headers['Cookie'] = cookie;
  return requestHttpHop(address, {
    method: http.RequestMethod.GET, header: headers, expectDataType: http.HttpDataType.STRING,
    usingCache: false, connectTimeout: 15000, readTimeout: 15000
  });
}

async function requestGuest(): Promise<JComicSession> {
  const response: HopResponse = await loadPage(JCOMIC_ORIGIN + '/', '');
  if (response.responseCode !== 200) throw new Error('JComic 官网游客会话请求失败：HTTP ' + response.responseCode);
  const observed: JComicSession | undefined = readGuest(response);
  if (!observed) throw new Error('JComic 官网未返回可用的游客会话');
  guest = observed;
  return observed;
}

function currentGuest(refresh: boolean): Promise<JComicSession> {
  if (!refresh && guest && guest.expiresAt > Date.now() + 5000) return Promise.resolve(guest);
  if (!startingGuest) startingGuest = requestGuest().finally(() => { startingGuest = undefined; });
  return startingGuest;
}

function signedExpiry(address: string): number {
  const date: RegExpExecArray | null = SIGNED_DATE.exec(address);
  const seconds: number = Number(/[?&]X-Amz-Expires=(\d{1,3})(?:&|$)/.exec(address)?.[1] ?? '');
  if (!date || seconds < 1 || seconds > 120 || !/[?&]X-Amz-Signature=[a-f0-9]{64}(?:&|$)/i.test(address)) return 0;
  const stamp: number = Date.UTC(Number(date[1]), Number(date[2]) - 1, Number(date[3]),
    Number(date[4]), Number(date[5]), Number(date[6]));
  return stamp + seconds * 1000 - 4000;
}

async function requestChapter(path: string, refresh: boolean): Promise<JComicChapter> {
  const session: JComicSession = await currentGuest(refresh);
  const response: HopResponse = await loadPage(JCOMIC_ORIGIN + path, session.cookie);
  if (response.responseCode !== 200 || typeof response.result !== 'string') {
    throw new Error('JComic 游客章页未返回，HTTP ' + response.responseCode);
  }
  const renewed: JComicSession | undefined = readGuest(response);
  if (renewed) guest = renewed;
  const document = parseHtml(response.result);
  const images: HtmlNode[] = document.selectAll('img.comic-thumb.jcomic-img');
  if (images.length < 1 || images.length > 2000 || !document.selectAll('h1')[0]?.textContent().trim()) {
    throw new Error('JComic 未提供公开章页');
  }
  let expiresAt: number = renewed?.expiresAt ?? session.expiresAt;
  let series: string = '';
  const urls: string[] = images.map((node: HtmlNode): string => {
    const token: string = node.attr('data-locked') ?? '';
    const prefix: string = 'JCOMIC_TRAPS_';
    if (!token.startsWith(prefix)) throw new Error('JComic 官网页图格式变更');
    const encoded: string = token.substring(prefix.length).split('').reverse().join('');
    if (!/^[a-z0-9+/]+={0,2}$/i.test(encoded)) throw new Error('JComic 官网图页编码无效');
    const bytes: Uint8Array = new util.Base64Helper().decodeSync(encoded);
    const url: string = util.TextDecoder.create('utf-8').decodeToString(bytes);
    const folder: string = /^https:\/\/images\.jcomic\.net\/([a-f0-9]{24})\//.exec(url)?.[1] ?? '';
    const expiry: number = signedExpiry(url);
    if (!MEDIA.test(url) || !folder || (series && folder !== series) || expiry <= Date.now()) {
      throw new Error('JComic 官网没有有效临时页图');
    }
    series = folder;
    expiresAt = Math.min(expiresAt, expiry);
    return url;
  });
  if (new Set(urls).size !== urls.length) throw new Error('JComic 官网页序含重复地址');
  const result: JComicChapter = { urls, expiresAt, cookie: renewed?.cookie ?? session.cookie };
  chapters.delete(path);
  if (chapters.size >= 8) chapters.delete(chapters.keys().next().value);
  chapters.set(path, result);
  return result;
}

function currentChapter(path: string, refresh: boolean): Promise<JComicChapter> {
  const saved: JComicChapter | undefined = chapters.get(path);
  if (!refresh && saved && saved.expiresAt > Date.now()) return Promise.resolve(saved);
  let pending: Promise<JComicChapter> | undefined = loading.get(path);
  if (!pending) {
    pending = requestChapter(path, refresh).finally(() => { loading.delete(path); });
    loading.set(path, pending);
  }
  return pending;
}

export function jcomicSingleChapter(remoteId: string): SourceChapter[] | undefined {
  const path: string = readerPath(remoteId, SERIES);
  if (!CHAPTER.test(path)) return undefined;
  return [{ remoteId, name: '单章节', chapterNumber: 1, url: JCOMIC_ORIGIN + path }];
}

export function readJComicSeriesChapters(remoteId: string, document: HtmlDocument, address: string): SourceChapter[] {
  const series: string = readerPath(remoteId, SERIES);
  if (!series.startsWith('/eps/') || address !== JCOMIC_ORIGIN + series) throw new Error('JComic 系列地址无效');
  const links: HtmlNode[] = document.selectAll('div.row.col-md-6 a[href^="/page/"]');
  const entries: SourceChapter[] = [];
  const seen = new Set<string>();
  for (const link of links) {
    const remote: string = link.attr('href') ?? '';
    if (!remote) continue;
    const path: string = readerPath(remote, CHAPTER);
    const number: number = Number(/^\/page\/[^/?#]+\/([1-9]\d*)$/.exec(path)?.[1] ?? '');
    if (!number || seen.has(path)) continue;
    seen.add(path);
    entries.push({ remoteId: remote, name: link.textContent().trim(), chapterNumber: number, url: JCOMIC_ORIGIN + path });
  }
  if (entries.length === 0) {
    const only: string = links[0]?.attr('href') ?? '';
    if (only) return [{ remoteId: only, name: '单章节', chapterNumber: 1, url: JCOMIC_ORIGIN + readerPath(only, CHAPTER) }];
    throw new Error('JComic 系列未返回公开目录');
  }
  return entries;
}

export async function readJComicPages(chapterRemoteId: string): Promise<PageDescriptor[]> {
  const path: string = readerPath(chapterRemoteId, CHAPTER);
  const chapter: JComicChapter = await currentChapter(path, false);
  const prefix: string = JCOMIC_PAGE + encodeURIComponent(path) + '/';
  return chapter.urls.map((_url: string, index: number): PageDescriptor => ({ index, url: prefix + (index + 1) }));
}

export async function resolveJComicPage(descriptor: string, cancellation: RequestCancellation,
  refresh: boolean = false): Promise<JComicPageTarget> {
  const match: RegExpExecArray | null = DESCRIPTOR.exec(descriptor);
  if (!match) throw new Error('JComic 游客页图地址无效');
  const path: string = readerPath(decodeURIComponent(match[1]), CHAPTER);
  cancellation.throwIfCancelled();
  const chapter: JComicChapter = await currentChapter(path, refresh);
  cancellation.throwIfCancelled();
  const address: string | undefined = chapter.urls[Number(match[2]) - 1];
  if (!address) throw new Error('JComic 页码超出官网范围');
  return { url: address, headers: { 'Referer': JCOMIC_ORIGIN + path, 'Cookie': chapter.cookie,
    'User-Agent': getSourceUserAgent(), 'Accept': 'image/*,*/*;q=0.8' } };
}
