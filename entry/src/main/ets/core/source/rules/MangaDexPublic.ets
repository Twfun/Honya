import { systemDateTime } from '@kit.BasicServicesKit';
import http from '@ohos.net.http';
import { sourcePreferences } from '../../data/SourcePreferences';
import { PageDescriptor } from '../../domain/Models';
import { SourceChapter, SourceMangaDetails, SourceMangaPage, SourceMangaResult } from '../SourceAdapterContracts';
import { evaluateJsonValue, requireJsonBody, selectJsonValues } from './JsonPathLite';
import { fetchText, httpResponseHeader, HttpResponseError, httpResponseTime, HttpTransportError,
  IncompleteHttpTransferError, LegadoRequestSpec, parseHttpUrl, RequestCancellation, requestCancellableHop,
  retryAfterMilliseconds } from './LegadoHttp';

const API = 'https://api.mangadex.org';
const WEB = 'https://mangadex.org';
const UPLOADS = 'https://uploads.mangadex.org';
const REPORT = 'https://api.mangadex.network';
export const MANGADEX_USER_AGENT: string = 'Honya (https://github.com/Twfun/Honya)';
const ID = '[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}';
const IDENTIFIER = new RegExp('^' + ID + '$', 'i');
const HASH = /^[0-9a-f]{32}$/i;
const FILE = /^[\w-]+\.(?:png|jpe?g|webp|gif|avif)$/i;
const PAGE_PREFIX = 'mangadex-page://';
const PAGE_ADDRESS = new RegExp('^' + PAGE_PREFIX + '(' + ID + ')/(\\d+)/([0-9a-f]{32})/([\\w.-]+)$', 'i');
const DETAILS_QUERY = '?includes%5B%5D=cover_art';
const PAGE_LIMIT = 20;
const FEED_LIMIT = 500;
const MAX_OFFSET = 10000;
const MANIFEST_TTL = 14 * 60 * 1000;
const CHAPTER_ENDPOINT = '/at-home/server/';
const REPORTING_REQUIRED = '请先从「浏览 → 图源」打开 MangaDex 并同意 CDN 加载报告';
const RATE_LIMITED = 'MangaDex 请求已限流，请稍后再试';
const DEFAULT_RETRY_DELAY = 30 * 1000;
const MAX_PENDING_REPORTS = 8;
const PUBLICATION_STATUS: Record<string, string> = {
  'ongoing': '连载中', 'completed': '已完结', 'hiatus': '暂停连载', 'cancelled': '已停更'
};

interface Manifest {
  readonly base: string;
  readonly hash: string;
  readonly files: string[];
  readonly expiresAt: number;
}

interface PendingManifest {
  readonly request: Promise<Manifest>;
  readonly cancellation: RequestCancellation;
  readonly consent: RequestCancellation;
  subscribers: number;
}

export interface MangaDexImageAddress {
  readonly address: string;
  readonly manifest: Manifest;
}

const manifests = new Map<string, Manifest>();
const loadingManifests = new Map<string, PendingManifest>();
let nextApiRequest: number = 0;
let apiBlockedUntil: number = 0;
let reportBlockedUntil: number = 0;
let reportUnavailableUntil: number = 0;
let pendingReportCount: number = 0;
const reportSlotWaiters = new Set<() => void>();

function uptime(): number {
  return systemDateTime.getUptime(systemDateTime.TimeType.STARTUP);
}

export function requireMangaDexConsent(consent: RequestCancellation =
  sourcePreferences.getMangaDexConsentCancellation()): RequestCancellation {
  if (consent.cancelled || !sourcePreferences.allowsMangaDexReporting()) throw new Error(REPORTING_REQUIRED);
  return consent;
}

function requireMangaDexApiAccess(consent: RequestCancellation): void {
  requireMangaDexConsent(consent);
  if (uptime() < apiBlockedUntil) throw new Error(RATE_LIMITED);
}

function apiRetryDelay(response: HttpResponseError): number {
  const retryAfter = retryAfterMilliseconds(response);
  const header = httpResponseHeader(response, 'x-ratelimit-retry-after');
  const reset = /^\d+$/.test(header) ? Number(header) * 1000 : Number.NaN;
  const resetDelay = Number.isSafeInteger(reset) ? Math.max(0, reset - httpResponseTime(response)) : undefined;
  if (retryAfter === undefined && resetDelay === undefined) return DEFAULT_RETRY_DELAY;
  return Math.max(retryAfter ?? 0, resetDelay ?? 0);
}

function value(row: Object, path: string): string {
  return evaluateJsonValue(row, path, true)[0] ?? '';
}

function texts(row: Object, path: string): string[] {
  return evaluateJsonValue(row, path, true).filter((text: string): boolean => text.length > 0);
}

function data(response: Object): Object {
  const row = selectJsonValues(response, '$.data')[0];
  if (!row || typeof row !== 'object' || Array.isArray(row)) throw new Error('MangaDex 返回了无效的条目');
  return row;
}

async function requestApi(path: string, consent: RequestCancellation, cancellation?: RequestCancellation): Promise<Object> {
  const request = cancellation ? new RequestCancellation() : consent;
  const unlinkConsent = cancellation ? consent.subscribe((): void => { request.cancel(); }) : undefined;
  const unlinkCaller = cancellation?.subscribe((): void => { request.cancel(); });
  try {
    for (;;) {
      requireMangaDexApiAccess(consent);
      request.throwIfCancelled();
      const now = uptime();
      const delay = nextApiRequest - now;
      if (delay <= 0) {
        nextApiRequest = now + 250;
        break;
      }
      await request.wait(delay);
    }
    const spec = new LegadoRequestSpec(API + path, 'GET',
      { 'User-Agent': MANGADEX_USER_AGENT, 'Accept': 'application/json' }, '');
    const response = await fetchText(spec, undefined, (origin: string): boolean => origin === API, 'mangadex-public',
      (): void => { requireMangaDexApiAccess(consent); }, request);
    requireMangaDexConsent(consent);
    request.throwIfCancelled();
    const parsed = requireJsonBody(response.body);
    if (value(parsed, '$.result') !== 'ok') throw new Error('MangaDex 返回了错误响应');
    return parsed;
  } catch (error) {
    requireMangaDexConsent(consent);
    if (error instanceof HttpResponseError && error.responseCode === 429) {
      apiBlockedUntil = Math.max(apiBlockedUntil, uptime() + apiRetryDelay(error));
      throw new Error(RATE_LIMITED);
    }
    throw error instanceof Error ? error : new Error(String(error));
  } finally {
    unlinkConsent?.();
    unlinkCaller?.();
  }
}

function chapterAddress(id: string): string {
  return API + CHAPTER_ENDPOINT + id + '?forcePort443=true';
}

function identifier(input: string, chapter: boolean): string {
  if (IDENTIFIER.test(input)) return input.toLowerCase();
  const address = parseHttpUrl(input);
  const apiPath = chapter ? CHAPTER_ENDPOINT : '/manga/';
  const webPath = chapter ? '/chapter/' : '/title/';
  const prefix = address.origin === API ? apiPath : address.origin === WEB ? webPath : '';
  const id = prefix && address.pathname.startsWith(prefix) ? address.pathname.substring(prefix.length) : '';
  if (!IDENTIFIER.test(id)) throw new Error('MangaDex 条目地址无效');
  return id.toLowerCase();
}

function languageOf(ruleLanguage: string): string {
  if (ruleLanguage.toLowerCase() === 'zh-hans') return 'zh';
  if (ruleLanguage.toLowerCase() === 'zh-hant') return 'zh-hk';
  return '';
}

function languageParameter(name: string, lang: string): string {
  return lang ? '&' + name + '%5B%5D=' + lang : '';
}

function localized(row: Object, path: string, lang: string, aliases: boolean = false): string {
  return (lang ? value(row, path + "['" + lang + "']") : '') ||
    (lang && aliases ? value(row, "$.attributes.altTitles[*]['" + lang + "']") : '') ||
    value(row, path + '.en') || value(row, path + '.*');
}

function mangaResult(row: Object, sourceId: string, lang: string): SourceMangaResult | undefined {
  const id = value(row, '$.id');
  const title = localized(row, '$.attributes.title', lang, true);
  if (!IDENTIFIER.test(id) || !title || value(row, '$.attributes.contentRating') !== 'safe') return undefined;
  const cover = value(row, "$.relationships[?(@.type == 'cover_art')].attributes.fileName");
  const authors = texts(row, "$.relationships[?(@.type == 'author')].attributes.name");
  return {
    remoteId: API + '/manga/' + id + DETAILS_QUERY, sourceId, title,
    author: authors.length ? authors.join('、') : undefined,
    coverUri: FILE.test(cover) ? UPLOADS + '/covers/' + id + '/' + cover : undefined,
    detailUrl: WEB + '/title/' + id
  };
}

function chapterFromRow(row: Object, language: string, fallback: number): SourceChapter | undefined {
  const id = value(row, '$.id');
  const lang = value(row, '$.attributes.translatedLanguage');
  if (!IDENTIFIER.test(id) || (language && lang !== language) || value(row, '$.attributes.externalUrl') ||
    !(Number(value(row, '$.attributes.pages')) > 0)) return undefined;
  const label = value(row, '$.attributes.chapter');
  const title = value(row, '$.attributes.title');
  const number = label ? Number(label) : Number.NaN;
  const date = Date.parse(value(row, '$.attributes.publishAt'));
  const groups = texts(row, "$.relationships[?(@.type == 'scanlation_group')].attributes.name");
  return {
    remoteId: chapterAddress(id), name: title || (label ? '第 ' + label + ' 话' : '第 ' + fallback + ' 话'),
    chapterNumber: Number.isFinite(number) ? number : fallback,
    dateUploaded: Number.isFinite(date) ? date : undefined,
    scanlator: groups.length > 0 ? groups.join('、') : undefined, url: WEB + '/chapter/' + id
  };
}

export class MangaDexPublic {
  private readonly language: string;
  private readonly sourceId: string;

  constructor(sourceId: string, language: string) {
    this.sourceId = sourceId;
    this.language = languageOf(language);
  }

  webAddress(remoteId: string): string {
    return WEB + '/title/' + identifier(remoteId, false);
  }

  async list(page: number, query: string, recent: boolean, cancellation?: RequestCancellation): Promise<SourceMangaPage> {
    const offset = Math.max(0, Math.floor(page) - 1) * PAGE_LIMIT;
    if (!Number.isFinite(offset) || offset + PAGE_LIMIT > MAX_OFFSET) return { items: [], hasNextPage: false };
    const consent = requireMangaDexConsent();
    const filter = languageParameter('availableTranslatedLanguage', this.language) + '&contentRating%5B%5D=safe';
    const order = query ? '&title=' + encodeURIComponent(query) : recent ?
      '&order%5BlatestUploadedChapter%5D=desc' : '&order%5BfollowedCount%5D=desc';
    const response = await requestApi('/manga' + DETAILS_QUERY + '&includes%5B%5D=author&limit=' +
      PAGE_LIMIT + '&offset=' + offset + filter + order, consent, cancellation);
    requireMangaDexConsent(consent);
    const rows = selectJsonValues(response, '$.data[*]');
    const items: SourceMangaResult[] = [];
    for (const row of rows) {
      const item = mangaResult(row, this.sourceId, this.language);
      if (item) items.push(item);
    }
    return { items, hasNextPage: offset + PAGE_LIMIT < Number(value(response, '$.total')) && offset + PAGE_LIMIT < MAX_OFFSET };
  }

  async details(remoteId: string, cancellation?: RequestCancellation): Promise<SourceMangaDetails> {
    const id = identifier(remoteId, false);
    const consent = requireMangaDexConsent();
    const row = data(await requestApi('/manga/' + id + DETAILS_QUERY + '&includes%5B%5D=author&includes%5B%5D=artist',
      consent, cancellation));
    requireMangaDexConsent(consent);
    const item = mangaResult(row, this.sourceId, this.language);
    if (!item || value(row, '$.id') !== id) throw new Error('MangaDex 作品不可用或未公开');
    const aliases = texts(row, '$.attributes.altTitles[*].*').filter((title: string): boolean => title !== item.title);
    const tags = selectJsonValues(row, '$.attributes.tags[*]').map((tag: Object): string =>
      localized(tag, '$.attributes.name', this.language)).filter((tag: string): boolean => tag.length > 0);
    const artists = texts(row, "$.relationships[?(@.type == 'artist')].attributes.name");
    return {
      remoteId, sourceId: this.sourceId, title: item.title, coverUri: item.coverUri, detailUrl: item.detailUrl,
      author: item.author, artist: artists.length > 0 ? artists.join('、') : undefined,
      description: localized(row, '$.attributes.description', this.language) || undefined,
      aliases: Array.from(new Set<string>(aliases)), genres: tags,
      status: PUBLICATION_STATUS[value(row, '$.attributes.status')]
    };
  }

  async chapters(remoteId: string, cancellation?: RequestCancellation): Promise<SourceChapter[]> {
    const id = identifier(remoteId, false);
    const consent = requireMangaDexConsent();
    const chapters: SourceChapter[] = [];
    const seen = new Set<string>();
    const options = '&includes%5B%5D=scanlation_group&contentRating%5B%5D=safe&order%5Bchapter%5D=asc' +
      '&order%5BpublishAt%5D=asc' + languageParameter('translatedLanguage', this.language);
    for (let offset = 0; offset < MAX_OFFSET; offset += FEED_LIMIT) {
      const response = await requestApi('/manga/' + id + '/feed?limit=' + FEED_LIMIT + '&offset=' + offset + options,
        consent, cancellation);
      requireMangaDexConsent(consent);
      const rows = selectJsonValues(response, '$.data[*]');
      let found = 0;
      for (const row of rows) {
        const chapterId = value(row, '$.id');
        if (seen.has(chapterId)) continue;
        seen.add(chapterId);
        found++;
        const chapter = chapterFromRow(row, this.language, chapters.length + 1);
        if (chapter) chapters.push(chapter);
      }
      const total = Number(value(response, '$.total'));
      if (!Number.isSafeInteger(total) || total < 0) throw new Error('MangaDex 章节目录总数无效');
      if (offset + FEED_LIMIT >= total) return chapters;
      if (found === 0) throw new Error('MangaDex 章节目录分页未完成，请重试');
    }
    throw new Error('MangaDex 章节目录超过官方 API 分页上限');
  }

  async pages(remoteId: string, chapterRemoteId: string, cancellation?: RequestCancellation): Promise<PageDescriptor[]> {
    const manga = identifier(remoteId, false);
    const id = identifier(chapterRemoteId, true);
    const consent = requireMangaDexConsent();
    const row = await publicChapter(id, consent, cancellation);
    if (!chapterFromRow(row, this.language, 1) ||
      value(row, "$.relationships[?(@.type == 'manga')].id") !== manga) {
      throw new Error('MangaDex 章节与作品或图源语言不匹配');
    }
    const manifest = await loadManifest(id, true, consent, manifests.get(id), cancellation);
    requireMangaDexConsent(consent);
    return manifest.files.map((file: string, index: number): PageDescriptor => ({
      index, url: PAGE_PREFIX + id + '/' + index + '/' + manifest.hash + '/' + file
    }));
  }
}

async function publicChapter(id: string, consent: RequestCancellation, cancellation?: RequestCancellation): Promise<Object> {
  const row = data(await requestApi('/chapter/' + id + '?includes%5B%5D=manga', consent, cancellation));
  if (value(row, '$.id') !== id || value(row, "$.relationships[?(@.type == 'manga')].attributes.contentRating") !== 'safe' ||
    !chapterFromRow(row, '', 1)) throw new Error('MangaDex 章节不可用或未公开');
  return row;
}

function cdnBase(address: string): string {
  const parsed = parseHttpUrl(address);
  if (parsed.origin !== UPLOADS && !/^https:\/\/[a-z0-9-]+\.mangadex\.network$/.test(parsed.origin)) {
    throw new Error('MangaDex 返回了未识别的页图服务器');
  }
  if (parsed.search || address.includes('#')) throw new Error('MangaDex 页图服务器地址无效');
  return parsed.href.replace(/\/$/, '');
}

async function loadManifest(id: string, verified: boolean, consent: RequestCancellation, previous?: Manifest,
  cancellation?: RequestCancellation): Promise<Manifest> {
  cancellation?.throwIfCancelled();
  requireMangaDexConsent(consent);
  const old = manifests.get(id);
  if (old && old !== previous && old.expiresAt > uptime()) return old;
  const pending = loadingManifests.get(id);
  if (pending?.consent === consent && !pending.cancellation.cancelled) return waitForManifest(pending, cancellation);

  const shared = new RequestCancellation();
  const request = fetchManifest(id, verified, consent, shared).then((manifest: Manifest): Manifest => {
    shared.throwIfCancelled();
    requireMangaDexConsent(consent);
    if (manifests.size >= 32 && !manifests.has(id)) manifests.delete(Array.from(manifests.keys())[0]);
    manifests.set(id, manifest);
    return manifest;
  }).finally((): void => {
    if (loadingManifests.get(id)?.cancellation === shared) loadingManifests.delete(id);
  });
  const entry: PendingManifest = { request, cancellation: shared, consent, subscribers: 0 };
  loadingManifests.set(id, entry);
  return waitForManifest(entry, cancellation);
}

function waitForManifest(entry: PendingManifest, cancellation?: RequestCancellation): Promise<Manifest> {
  entry.subscribers++;
  if (!cancellation) return entry.request.finally((): void => { entry.subscribers--; });
  return new Promise<Manifest>((resolve: (manifest: Manifest) => void, reject: (error: Error) => void) => {
    let subscribed = true;
    let unsubscribe: () => void = () => {};
    const leave = (): boolean => {
      if (!subscribed) return false;
      subscribed = false;
      entry.subscribers--;
      unsubscribe();
      return true;
    };
    unsubscribe = cancellation.subscribe((): void => {
      if (!leave()) return;
      if (entry.subscribers === 0) entry.cancellation.cancel();
      reject(new Error('请求已取消'));
    });
    entry.request.then((manifest: Manifest): void => {
      if (leave()) resolve(manifest);
    }, (error: Error): void => {
      if (leave()) reject(error);
    });
  });
}

async function fetchManifest(id: string, verified: boolean, consent: RequestCancellation,
  cancellation?: RequestCancellation): Promise<Manifest> {
  if (!verified) await publicChapter(id, consent, cancellation);
  const response = await requestApi(CHAPTER_ENDPOINT + id + '?forcePort443=true', consent, cancellation);
  const hash = value(response, '$.chapter.hash');
  const rows = selectJsonValues(response, '$.chapter.data[*]');
  if (!HASH.test(hash) || rows.length === 0 || rows.length > 1000 ||
    rows.some((file: Object): boolean => typeof file !== 'string' || !FILE.test(file as string))) {
    throw new Error('MangaDex 页图清单无效');
  }
  const files = rows.map((file: Object): string => file as string);
  return { base: cdnBase(value(response, '$.baseUrl')), hash, files, expiresAt: uptime() + MANIFEST_TTL };
}

export function isMangaDexPage(url: string): boolean {
  return url.startsWith(PAGE_PREFIX);
}

export function isLegacyMangaDexImage(url: string): boolean {
  return /^https:\/\/(?:uploads\.mangadex\.org|[a-z0-9-]+\.mangadex\.network)\/(?:[^/?#]+\/)*data(?:-saver)?\//i.test(url);
}

export function keepsMangaDexPage(oldUrl: string, currentUrl: string): boolean {
  if (!isLegacyMangaDexImage(oldUrl)) return false;
  const page = PAGE_ADDRESS.exec(currentUrl);
  return page !== null && parseHttpUrl(oldUrl).pathname.endsWith('/data/' + page[3] + '/' + page[4]);
}

export async function mangaDexImageAddress(uri: string, cancellation: RequestCancellation,
  previous?: MangaDexImageAddress): Promise<MangaDexImageAddress> {
  const page = PAGE_ADDRESS.exec(uri);
  if (!page) throw new Error('MangaDex 页图地址无效');
  cancellation.throwIfCancelled();
  const consent = requireMangaDexConsent();
  const manifest = await loadManifest(page[1], previous !== undefined, consent, previous?.manifest, cancellation);
  cancellation.throwIfCancelled();
  requireMangaDexConsent(consent);
  const index = Number(page[2]);
  if (manifest.hash !== page[3] || manifest.files[index] !== page[4]) {
    throw new Error('MangaDex 章节图片已变更，请刷新本章图片地址');
  }
  return { address: manifest.base + '/data/' + manifest.hash + '/' + manifest.files[index], manifest };
}

function needsMangaDexReport(origin: string): boolean {
  return origin.startsWith('https://') && origin.endsWith('.mangadex.network');
}

export function mangaDexReportPauseStatus(origin: string): number {
  if (!needsMangaDexReport(origin)) return 0;
  const now = uptime();
  if (now < reportBlockedUntil) return 429;
  return now < reportUnavailableUntil ? 503 : 0;
}

export async function reserveMangaDexReport(origin: string, cancellation: RequestCancellation): Promise<number | (() => void)> {
  if (!needsMangaDexReport(origin)) return 0;
  for (;;) {
    cancellation.throwIfCancelled();
    requireMangaDexConsent();
    const status = mangaDexReportPauseStatus(origin);
    if (status) return status;
    if (pendingReportCount < MAX_PENDING_REPORTS) {
      pendingReportCount++;
      return (): void => {
        pendingReportCount--;
        reportSlotWaiters.forEach((resume: () => void): void => { resume(); });
      };
    }
    await new Promise<void>((resolve: () => void, reject: (error: Error) => void): void => {
      const resume = (): void => {
        reportSlotWaiters.delete(resume);
        unsubscribe();
        resolve();
      };
      reportSlotWaiters.add(resume);
      const unsubscribe = cancellation.subscribe((): void => {
        reportSlotWaiters.delete(resume);
        reject(new Error('请求已取消'));
      });
    });
  }
}

export async function reportMangaDexImage(url: string, success: boolean, bytes: number, duration: number,
  cached: boolean): Promise<void> {
  if (!sourcePreferences.allowsMangaDexReporting() || uptime() < reportBlockedUntil) return;
  try {
    if (!needsMangaDexReport(parseHttpUrl(url).origin)) return;
    const consent = requireMangaDexConsent();
    const response = await requestCancellableHop(REPORT + '/report', {
      method: http.RequestMethod.POST,
      header: { 'User-Agent': MANGADEX_USER_AGENT, 'Content-Type': 'application/json' },
      extraData: JSON.stringify({ url, success, cached, bytes, duration }),
      connectTimeout: 10000,
      readTimeout: 30000
    }, consent, () => {
      if (uptime() < reportBlockedUntil) throw new Error(RATE_LIMITED);
    }, 'MangaDex CDN 上报');
    if (consent.cancelled) return;
    if (response.responseCode === 429) {
      const wait = retryAfterMilliseconds(response) ?? DEFAULT_RETRY_DELAY;
      reportBlockedUntil = Math.max(reportBlockedUntil, uptime() + wait);
    } else if (response.responseCode === 408 || (response.responseCode >= 500 && response.responseCode < 600)) {
      const wait = retryAfterMilliseconds(response) ?? DEFAULT_RETRY_DELAY;
      reportUnavailableUntil = Math.max(reportUnavailableUntil, uptime() + wait);
    }
  } catch (error) {
    if (error instanceof HttpTransportError || error instanceof IncompleteHttpTransferError) {
      reportUnavailableUntil = Math.max(reportUnavailableUntil, uptime() + DEFAULT_RETRY_DELAY);
    }
  }
}
