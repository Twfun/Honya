import fs from '@ohos.file.fs';
import util from '@ohos.util';
import { Context } from '@kit.AbilityKit';
import { systemDateTime } from '@kit.BasicServicesKit';
import { image } from '@kit.ImageKit';
import { PageDescriptor, ResolvedImageSource } from '../domain/Models';
import { ImageSourceResolver, OnlineImageScope } from './ImageSourceResolver';
import { safeFileAccess, safeFileMkdir, safeFileRename, safeFileList, safeFileStat, safeFileUnlink, safeFileWrite } from '../platform/PlatformIo';

import { readDocumentBytes, sha256Hex } from '../platform/DocumentFile';
import { getSourceUserAgent, HopResponse, httpResponseHeader, IncompleteHttpTransferError, isHttpRedirect, originOf,
  RequestCancellation, requestCancellableHop, resolveHttpRedirect, retryAfterMilliseconds } from '../source/rules/LegadoHttp';
import { isLegacyMangaDexImage, isMangaDexPage, MANGADEX_USER_AGENT, mangaDexImageAddress, mangaDexReportPauseStatus,
  reportMangaDexImage, requireMangaDexConsent, reserveMangaDexReport } from '../source/rules/MangaDexPublic';
import { MANGABZ_PAGE, mangabzPageReferer, resolveMangabzPage } from '../source/rules/MangabzPublic';
import { resolveUtifaPage, UTIFA_MEDIA_ORIGIN, UTIFA_ORIGIN, UTIFA_PAGE } from '../source/rules/UtifaPublic';
import { DBM_CN_ORIGIN, DBM_CN_PAGE, resolveDbmCnImage } from '../source/rules/DbMultiverseCnPublic';
import { DB_NEW_HOPE_ORIGIN, DB_NEW_HOPE_PAGE, resolveDbNewHopePage } from '../source/rules/DbNewHopePublic';
import { resolveTerraPage, TERRA_HISTORICUS_ORIGIN, TERRA_HISTORICUS_PAGE } from '../source/rules/TerraHistoricusPublic';

const MAX_IMAGE_RESPONSE_BYTES: number = 5 * 1024 * 1024;
const MAX_IMAGE_REDIRECTS: number = 5;
const MANHUA_PLUS_ORIGIN = 'https://manhuaplus.com';
const WORDPRESS_FILE = /^https:\/\/([a-z0-9-]+)\.files\.wordpress\.com(\/\d{4}\/(?:0[1-9]|1[0-2])\/[\w.-]+\.(?:jpe?g|png|webp|gif))$/i;
const CACHE_UUID: string = '[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}';
const STAGED_IMAGE_NAME: RegExp = new RegExp('^[0-9a-f]{64}\\.img(?:\\.' + CACHE_UUID + ')?\\.tmp$', 'i');
const READER_CACHE_NAME: RegExp = new RegExp('^honya-reader-' + CACHE_UUID + '$', 'i');
const openReaderCacheDirs: Set<string> = new Set<string>();
const imageRetryDeadlines: Map<string, number> = new Map();

export interface ImageCacheOptions {
  readonly maxBytes?: number;
  readonly connectTimeoutMs?: number;
  readonly readTimeoutMs?: number;
  readonly maxRetries?: number;
}

/** API 26 HTTP image resolver with application-cache files and in-flight deduplication. */
interface CacheEntry {
  readonly verified: boolean;
  readonly path: string;
  readonly size: number;
  lastAccess: number;
  /** Monotonic access counter: breaks lastAccess ties when the clock has ms granularity. */
  seq: number;
}

interface InFlightImage {
  readonly request: Promise<ResolvedImageSource>;
  readonly cancellation: RequestCancellation;
  subscribers: number;
}

export class ImageHttpError extends Error {
  readonly status: number;
  readonly requestSkipped: boolean;

  constructor(status: number, requestSkipped: boolean = false) {
    super(status === 429 ? '图片站点请求过于频繁，请稍后重试（HTTP 429）' :
      status === 503 && requestSkipped ? 'MangaDex 加载报告服务暂不可用，请稍后重试（HTTP 503）' :
        `Image request failed: HTTP ${status}`);
    this.status = status;
    this.requestSkipped = requestSkipped;
  }
}

export class UnsupportedAvifError extends Error {
  constructor() {
    super('当前设备无法原生显示 AVIF 图片');
  }
}

export class Api26ImageCache implements ImageSourceResolver {
  private readonly cacheDir: string;
  private readonly temporaryReaderSession: boolean;
  private readonly maxBytes: number;
  private readonly connectTimeoutMs: number;
  private readonly readTimeoutMs: number;
  private readonly maxRetries: number;
  private readonly entries: Map<string, CacheEntry> = new Map();
  private currentBytes: number = 0;
  private accessSeq: number = 0;
  /** Files the startup scan already had to drop, reported by the first enforceLimit call. */
  private pendingEvictions: number = 0;
  private readonly inFlight: Map<string, InFlightImage> = new Map();
  private readonly evicting: Map<string, Promise<number>> = new Map();
  private readonly initializePromise: Promise<void>;
  private readerSessionClosed: boolean = false;

  constructor(context: Context, options: ImageCacheOptions = {}, temporaryReaderSession: boolean = false) {
    this.temporaryReaderSession = temporaryReaderSession;
    this.cacheDir = temporaryReaderSession ? `${context.tempDir}/honya-reader-${util.generateRandomUUID()}` :
      `${context.cacheDir}/mihon-images`;
    this.maxBytes = options.maxBytes ?? 256 * 1024 * 1024;
    this.connectTimeoutMs = options.connectTimeoutMs ?? 10000;
    this.readTimeoutMs = options.readTimeoutMs ?? 30000;
    this.maxRetries = options.maxRetries ?? 2;
    if (temporaryReaderSession) openReaderCacheDirs.add(this.cacheDir);
    this.initializePromise = this.initializeCache(temporaryReaderSession ? undefined : context.tempDir);
  }

  async releaseReaderSession(): Promise<void> {
    if (!this.temporaryReaderSession) return;
    this.readerSessionClosed = true;
    try {
      await this.initializePromise;
      const active = Array.from(this.inFlight.values());
      for (const entry of active) entry.cancellation.cancel();
      await Promise.all(active.map((entry: InFlightImage) => entry.request.catch(() => {})));
      if (await safeFileAccess(this.cacheDir)) await fs.rmdir(this.cacheDir);
    } catch (error) {
      throw error instanceof Error ? error : new Error('释放临时阅读缓存失败');
    } finally {
      openReaderCacheDirs.delete(this.cacheDir);
    }
  }

  async cacheArchivePage(path: string, index: number, bytes: Uint8Array, failedUrl?: string,
    cancellation?: RequestCancellation): Promise<ResolvedImageSource> {
    await this.initializePromise;
    const key = await sha256Hex(new util.TextEncoder().encodeInto(`${path}:${index}`));
    const target = `${this.cacheDir}/${key}.img`;
    return this.requestFile(target, (shared) => this.cacheArchiveFile(key, target, bytes, shared, failedUrl), cancellation);
  }

  private async cacheArchiveFile(key: string, target: string, bytes: Uint8Array, cancellation: RequestCancellation,
    failedUrl?: string): Promise<ResolvedImageSource> {
    const url = `file://${target}`;
    const exists = await safeFileAccess(target);
    if (exists && url === failedUrl) {
      const cached = await readDocumentBytes(target, bytes.byteLength, true).catch((): undefined => undefined);
      if (cached?.byteLength === bytes.byteLength &&
        new Uint8Array(cached).every((byte: number, index: number): boolean => byte === bytes[index])) {
        throw new Error('离线归档页图无法解码');
      }
    }
    if (!exists || url === failedUrl) {
      await safeFileMkdir(this.cacheDir);
      cancellation.throwIfCancelled();
      const staged = `${target}.${util.generateRandomUUID()}.tmp`;
      try {
        await safeFileWrite(staged, bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength));
        cancellation.throwIfCancelled();
        await safeFileRename(staged, target);
      } finally {
        await safeFileUnlink(staged);
      }
    }
    this.remember(key, target, bytes.byteLength);
    await this.evictQuietly(key);
    return { url, cacheKey: key };
  }

  private requireOpenSession(): void {
    if (this.readerSessionClosed) throw new Error('阅读会话已结束');
  }

  async resolve(page: PageDescriptor, failedUrl?: string,
    continueDownload?: () => Promise<boolean>, cancellation?: RequestCancellation,
    onlineScope?: OnlineImageScope): Promise<ResolvedImageSource> {
    cancellation?.throwIfCancelled();
    await this.initializePromise;
    this.requireOpenSession();
    if (!page.url) throw new Error('Image URL is empty');
    const cacheKey: string = await sha256Hex(new util.TextEncoder().encodeInto(this.key(page)));
    const filePath: string = `${this.cacheDir}/${cacheKey}.img`;
    if (onlineScope && !this.evicting.has(filePath)) {
      if (continueDownload && !await continueDownload()) throw new Error('图片下载已中断');
      const cached = await this.cachedImage(page, cacheKey, filePath, failedUrl);
      cancellation?.throwIfCancelled();
      this.requireOpenSession();
      if (cached) return cached;
    }
    const resolve = (request?: RequestCancellation): Promise<ResolvedImageSource> =>
      this.resolveWithRetry(page, cacheKey, filePath, failedUrl, continueDownload, request);
    return onlineScope ? onlineScope(page, resolve, cancellation) : resolve(cancellation);
  }

  private async resolveWithRetry(page: PageDescriptor, cacheKey: string, filePath: string, failedUrl?: string,
    continueDownload?: () => Promise<boolean>, cancellation?: RequestCancellation): Promise<ResolvedImageSource> {
    for (let attempt: number = 0; ; attempt++) {
      cancellation?.throwIfCancelled();
      if (continueDownload && !await continueDownload()) throw new Error('图片下载已中断');
      try {
        return await this.requestFile(filePath, (shared: RequestCancellation): Promise<ResolvedImageSource> =>
          this.resolveFile(page, cacheKey, filePath, failedUrl, shared), cancellation);
      } catch (error) {
        cancellation?.throwIfCancelled();
        const rejected: boolean = error instanceof ImageHttpError && error.status >= 400 &&
          error.status < 500 && error.status !== 408;
        const transient: boolean = error instanceof ImageHttpError &&
          (error.status === 502 || error.status === 503 || error.status === 504);
        const interruptedTransfer = error instanceof IncompleteHttpTransferError && attempt === 0;
        if (this.readerSessionClosed || rejected || error instanceof UnsupportedAvifError || isMangaDexPage(page.url) ||
          isLegacyMangaDexImage(page.url) ||
          page.url.startsWith(UTIFA_PAGE) || page.url.startsWith(MANGABZ_PAGE) ||
          page.url.startsWith(DB_NEW_HOPE_PAGE) || page.url.startsWith(DBM_CN_PAGE) || page.url.startsWith(TERRA_HISTORICUS_PAGE) ||
          attempt >= this.maxRetries || (continueDownload && !transient && !interruptedTransfer)) {
          throw error instanceof Error ? error : new Error(String(error));
        }
        const backoff = 250 * (attempt + 1);
        if (cancellation) await cancellation.wait(backoff);
        else await delay(backoff);
      }
    }
  }

  private async requestFile(filePath: string, load: (shared: RequestCancellation) => Promise<ResolvedImageSource>,
    cancellation?: RequestCancellation): Promise<ResolvedImageSource> {
    for (;;) {
      cancellation?.throwIfCancelled();
      this.requireOpenSession();
      const active = this.inFlight.get(filePath);
      if (active) {
        if (!active.cancellation.cancelled) return this.subscribeImage(active, cancellation);
        await active.request.catch(() => {});
        continue;
      }
      const shared = new RequestCancellation();
      const eviction = this.evicting.get(filePath);
      const request = eviction ? eviction.then(() => {
        shared.throwIfCancelled();
        return load(shared);
      }) : load(shared);
      const entry: InFlightImage = { request, cancellation: shared, subscribers: 0 };
      this.inFlight.set(filePath, entry);
      const clear = (): void => {
        if (this.inFlight.get(filePath) === entry) this.inFlight.delete(filePath);
      };
      request.then(clear, clear);
      return this.subscribeImage(entry, cancellation);
    }
  }

  private subscribeImage(entry: InFlightImage, cancellation?: RequestCancellation): Promise<ResolvedImageSource> {
    entry.subscribers++;
    if (!cancellation) return entry.request.finally(() => { entry.subscribers--; });
    return new Promise<ResolvedImageSource>((resolve: (source: ResolvedImageSource) => void,
      reject: (error: Error) => void) => {
      let subscribed = true;
      let unsubscribe: () => void = () => {};
      const leave = (): boolean => {
        if (!subscribed) return false;
        subscribed = false;
        entry.subscribers--;
        unsubscribe();
        return true;
      };
      unsubscribe = cancellation.subscribe(() => {
        if (!leave()) return;
        const rejectCancelled = (): void => { reject(new Error('图片下载已中断')); };
        if (entry.subscribers > 0) {
          rejectCancelled();
        } else {
          entry.cancellation.cancel();
          entry.request.then(rejectCancelled, rejectCancelled);
        }
      });
      entry.request.then((source: ResolvedImageSource) => {
        if (leave()) resolve(source);
      }, (error: Error) => {
        if (leave()) reject(error);
      });
    });
  }

  private async resolveFile(page: PageDescriptor, cacheKey: string, filePath: string, failedUrl: string | undefined,
    cancellation: RequestCancellation): Promise<ResolvedImageSource> {
    const cached = await this.cachedImage(page, cacheKey, filePath, failedUrl);
    return cached ?? this.downloadOnce(page, cacheKey, filePath, cancellation);
  }

  private async cachedImage(page: PageDescriptor, cacheKey: string, filePath: string,
    failedUrl?: string): Promise<ResolvedImageSource | undefined> {
    const fileUrl: string = `file://${filePath}`;
    if (failedUrl !== fileUrl) {
      const known: CacheEntry | undefined = this.entries.get(cacheKey);
      if (known?.verified) {
        if (await safeFileAccess(filePath)) {
          this.touch(known);
          return { url: fileUrl, headers: page.headers, cacheKey };
        }
      } else {
        const size: number | null | undefined = await verifyLocalImageSize(filePath);
        if (typeof size === 'number') {
          this.remember(cacheKey, filePath, size);
          return { url: fileUrl, headers: page.headers, cacheKey };
        }
      }
    }
    return undefined;
  }

  private async initializeCache(readerTempDir?: string): Promise<void> {
    await safeFileMkdir(this.cacheDir);
    const names: string[] = await safeFileList(this.cacheDir);
    for (const name of names) {
      const staged: boolean = STAGED_IMAGE_NAME.test(name);
      if (!staged && !name.endsWith('.img')) continue;
      const path: string = `${this.cacheDir}/${name}`;
      if (staged) await safeFileUnlink(path);
      const stat = await safeFileStat(path);
      try {
        if (stat?.isFile()) this.remember(staged ? name : name.slice(0, -4), path, stat.size, false);
      } catch (_) { continue; }
    }
    // The scan itself trims an oversized directory, so remember what it removed:
    // a startup caller asking about the cache should hear the truth, not 0.
    this.pendingEvictions = await this.evictToLimit();
    if (!readerTempDir) return;
    for (const name of await safeFileList(readerTempDir)) {
      if (!READER_CACHE_NAME.test(name)) continue;
      const path = `${readerTempDir}/${name}`;
      try {
        if ((await fs.lstat(path)).isDirectory() && !openReaderCacheDirs.has(path)) {
          await fs.rmdir(path);
        }
      } catch (_) {
        // Temporary storage can also be cleared by the system.
      }
    }
  }

  clearInFlight(): void {
    this.inFlight.clear();
  }

  private async downloadOnce(page: PageDescriptor, cacheKey: string, filePath: string,
    cancellation: RequestCancellation): Promise<ResolvedImageSource> {
    const payload = await this.loadImage(page, cancellation);
    const tempPath: string = `${filePath}.${util.generateRandomUUID()}.tmp`;
    await safeFileMkdir(this.cacheDir);
    cancellation.throwIfCancelled();
    try {
      await safeFileWrite(tempPath, payload);
      cancellation.throwIfCancelled();
      await safeFileRename(tempPath, filePath);
    } finally {
      await safeFileUnlink(tempPath);
    }
    this.remember(cacheKey, filePath, payload.byteLength);
    await this.evictQuietly(cacheKey);
    return { url: `file://${filePath}`, headers: page.headers, cacheKey };
  }

  private async loadImage(page: PageDescriptor, cancellation: RequestCancellation): Promise<ArrayBuffer> {
    if (isMangaDexPage(page.url)) {
      const consent = requireMangaDexConsent();
      const unsubscribe = consent.subscribe((): void => { cancellation.cancel(); });
      try {
        const first = await mangaDexImageAddress(page.url, cancellation);
        const headers: Record<string, string> = { 'User-Agent': MANGADEX_USER_AGENT };
        try {
          return await this.fetchImage(first.address, headers, cancellation, true);
        } catch (error) {
          cancellation.throwIfCancelled();
          if (error instanceof UnsupportedAvifError) throw error;
          if (error instanceof ImageHttpError && (error.status === 429 || error.requestSkipped)) throw error;
          const fresh = await mangaDexImageAddress(page.url, cancellation, first);
          return await this.fetchImage(fresh.address, headers, cancellation, true);
        }
      } catch (error) {
        requireMangaDexConsent(consent);
        throw error instanceof Error ? error : new Error(String(error));
      } finally {
        unsubscribe();
      }
    }
    if (isLegacyMangaDexImage(page.url)) throw new Error('请刷新本章 MangaDex 图片地址');
    if (page.url.startsWith(DB_NEW_HOPE_PAGE)) {
      const address = await resolveDbNewHopePage(page.url, cancellation);
      return this.fetchImage(address, { 'Referer': DB_NEW_HOPE_ORIGIN + '/', 'User-Agent': getSourceUserAgent() },
        cancellation, false, DB_NEW_HOPE_ORIGIN);
    }
    if (page.url.startsWith(DBM_CN_PAGE)) {
      const address = await resolveDbmCnImage(page.url, cancellation);
      return this.fetchImage(address, { 'Referer': DBM_CN_ORIGIN + '/', 'User-Agent': getSourceUserAgent() },
        cancellation, false);
    }
    if (page.url.startsWith(UTIFA_PAGE) || page.url.startsWith(MANGABZ_PAGE)) {
      const utifa = page.url.startsWith(UTIFA_PAGE);
      const referer = utifa ? UTIFA_ORIGIN + '/' : mangabzPageReferer(page.url);
      const headers: Record<string, string> = { 'Referer': referer, 'User-Agent': getSourceUserAgent() };
      const resolve = (staleUrl?: string): Promise<string> => utifa ?
        resolveUtifaPage(page.url, cancellation, staleUrl) : resolveMangabzPage(page.url, cancellation, staleUrl);
      const address = await resolve();
      const mediaOrigin = utifa ? UTIFA_MEDIA_ORIGIN : undefined;
      try {
        return await this.fetchImage(address, headers, cancellation, false, mediaOrigin);
      } catch (error) {
        cancellation.throwIfCancelled();
        if (!(error instanceof ImageHttpError) || error.status !== 403) {
          throw error instanceof Error ? error : new Error(String(error));
        }
        return this.fetchImage(await resolve(address), headers, cancellation, false, mediaOrigin);
      }
    }
    if (page.url.startsWith(TERRA_HISTORICUS_PAGE)) {
      const headers: Record<string, string> = { 'Referer': TERRA_HISTORICUS_ORIGIN + '/', 'User-Agent': getSourceUserAgent() };
      const address = await resolveTerraPage(page.url, cancellation);
      try {
        return await this.fetchImage(address, headers, cancellation, false);
      } catch (error) {
        cancellation.throwIfCancelled();
        if (!(error instanceof ImageHttpError) || error.status !== 403) {
          throw error instanceof Error ? error : new Error(String(error));
        }
        return this.fetchImage(await resolveTerraPage(page.url, cancellation), headers, cancellation, false);
      }
    }
    let headers: Record<string, string> = emptyHeaders();
    for (const name of Object.keys(page.headers ?? emptyHeaders())) {
      headers[name] = page.headers?.[name] ?? '';
    }
    const userAgent = Object.keys(headers).find((name: string) => name.toLowerCase() === 'user-agent') ?? 'User-Agent';
    if (!headers[userAgent]?.trim()) headers[userAgent] = getSourceUserAgent();
    const address = headers['Referer'] === 'https://www.woimh.com/' &&
      /^http:\/\/tu\.petatt\.cn\/book\/\d+\/\d+\/[\w-]+\.(?:jpe?g|webp|png)(?:\/\d+)?$/i.test(page.url)
      ? page.url.replace(/^http:/i, 'https:') : page.url;
    return this.fetchImage(address, headers, cancellation, false);
  }

  private async fetchImage(url: string, headers: Record<string, string>, cancellation: RequestCancellation,
    mangaDex: boolean, mediaOrigin?: string): Promise<ArrayBuffer> {
    let started = mangaDex ? systemDateTime.getUptime(systemDateTime.TimeType.STARTUP) : 0;
    let duration: number | undefined;
    let response: HopResponse | undefined;
    let success: boolean = false;
    let requestSkipped = false;
    let releaseReport: (() => void) | undefined;
    try {
      for (let redirects: number = 0; ;) {
        if (mangaDex && !releaseReport) {
          const waiting = systemDateTime.getUptime(systemDateTime.TimeType.STARTUP);
          const slot = await reserveMangaDexReport(originOf(url), cancellation);
          if (typeof slot === 'number') {
            if (slot) throw new ImageHttpError(slot, true);
          } else {
            releaseReport = slot;
          }
          started += systemDateTime.getUptime(systemDateTime.TimeType.STARTUP) - waiting;
        }
        response = await this.requestImageHop(url, headers, cancellation, mangaDex);
        if (!isHttpRedirect(response.responseCode)) break;
        if (redirects++ >= MAX_IMAGE_REDIRECTS) throw new Error('图片重定向次数超出限制');
        const location = httpResponseHeader(response, 'location');
        const upload = mangaDex ? null : WORDPRESS_FILE.exec(url);
        const referer = Object.keys(headers).find((key: string): boolean => key.toLowerCase() === 'referer');
        if (mediaOrigin) {
          const next = resolveHttpRedirect(url, location, (origin: string): boolean => origin === mediaOrigin);
          if (originOf(next) !== originOf(url)) headers = { 'User-Agent': getSourceUserAgent() };
          url = next;
        } else if (upload && referer && originOf(headers[referer]) === MANHUA_PLUS_ORIGIN &&
          location === `https://${upload[1]}.wordpress.com/wp-content/uploads${upload[2]}`) {
          url = location;
          headers = { 'User-Agent': getSourceUserAgent(), 'Referer': `${MANHUA_PLUS_ORIGIN}/` };
        } else {
          url = resolveHttpRedirect(url, location);
        }
      }
      if (mangaDex) duration = systemDateTime.getUptime(systemDateTime.TimeType.STARTUP) - started;
      if (response.responseCode < 200 || response.responseCode >= 300) {
        throw new ImageHttpError(response.responseCode);
      }
      if (!(response.result instanceof ArrayBuffer)) throw new Error('Image response is not an ArrayBuffer');
      if (response.result.byteLength === 0) throw new Error('Image response is empty');
      if (response.result.byteLength > MAX_IMAGE_RESPONSE_BYTES) throw new Error('图片响应超出大小限制');
      const payload: ArrayBuffer = response.result;
      const avif = avifContainerStatus(payload);
      if (avif === true && !image.getImageSourceSupportedFormats().includes('image/avif')) {
        success = true;
        throw new UnsupportedAvifError();
      }
      if (!await isImagePayload(payload, httpResponseHeader(response, 'content-type'), avif)) {
        throw new Error('Response is not a supported image');
      }
      success = true;
      return payload;
    } catch (error) {
      requestSkipped = error instanceof ImageHttpError && error.requestSkipped;
      throw error instanceof Error ? error : new Error(String(error));
    } finally {
      if (releaseReport && !cancellation.cancelled && !requestSkipped) {
        const bytes = response?.result instanceof ArrayBuffer ? response.result.byteLength : 0;
        const cached = response !== undefined && httpResponseHeader(response, 'x-cache').startsWith('HIT');
        reportMangaDexImage(url, success, bytes,
          duration ?? systemDateTime.getUptime(systemDateTime.TimeType.STARTUP) - started, cached).finally(releaseReport);
      } else {
        releaseReport?.();
      }
    }
  }

  private async requestImageHop(address: string, headers: Record<string, string>,
    cancellation: RequestCancellation, mangaDex: boolean): Promise<HopResponse> {
    const origin = originOf(address);
    const response = await requestCancellableHop(address, {
      header: headers, maxLimit: MAX_IMAGE_RESPONSE_BYTES,
      connectTimeout: this.connectTimeoutMs, readTimeout: this.readTimeoutMs
    }, cancellation, () => {
      if (mangaDex) requireMangaDexConsent();
      const previous = imageRetryDeadlines.get(origin);
      if (previous !== undefined && previous > systemDateTime.getUptime(systemDateTime.TimeType.STARTUP)) {
        throw new ImageHttpError(429, true);
      }
      const reportPause = mangaDex ? mangaDexReportPauseStatus(origin) : 0;
      if (reportPause) throw new ImageHttpError(reportPause, true);
      if (previous !== undefined) imageRetryDeadlines.delete(origin);
    }, '图片');
    if (response.responseCode === 429) {
      const wait = retryAfterMilliseconds(response) ?? 0;
      const now = systemDateTime.getUptime(systemDateTime.TimeType.STARTUP);
      if (wait > 0 && Number.isSafeInteger(Math.ceil(now + wait))) {
        for (const entry of imageRetryDeadlines.entries()) {
          if (entry[1] <= now) imageRetryDeadlines.delete(entry[0]);
        }
        imageRetryDeadlines.set(origin, Math.max(now + wait, imageRetryDeadlines.get(origin) ?? 0));
      }
    }
    return response;
  }

  /**
   * Evicts least-recently-used cache files until the directory is back inside
   * the byte budget, and reports how many files it actually removed. Safe to
   * call from startup or a settings page; never rejects, so a failed unlink can
   * never surface as an image load failure.
   */
  async enforceLimit(): Promise<number> {
    try {
      await this.initializePromise;
    } catch (_) {
      return 0;
    }
    const trimFromInit: number = this.pendingEvictions;
    this.pendingEvictions = 0;
    return trimFromInit + await this.evictToLimit();
  }

  private remember(cacheKey: string, path: string, size: number, verified: boolean = true): void {
    const previous = this.entries.get(cacheKey);
    if (previous) this.currentBytes -= previous.size;
    this.entries.set(cacheKey, { path, size, verified, lastAccess: Date.now(), seq: this.accessSeq++ });
    this.currentBytes += size;
  }

  private touch(entry: CacheEntry): void {
    entry.lastAccess = Date.now();
    entry.seq = this.accessSeq++;
  }

  private async evictQuietly(keepCacheKey: string): Promise<void> {
    try {
      // The entry we just wrote is never a candidate in its own pass, or the
      // caller would receive a URL to a file this very call just deleted.
      await this.evictToLimit(keepCacheKey);
    } catch (_) {
      // Eviction is housekeeping: a cache failure must never fail an image load.
    }
  }

  async cacheSize(): Promise<number> {
    await this.initializePromise;
    return this.currentBytes;
  }

  async clearCache(): Promise<number> {
    await this.initializePromise;
    await this.evictToLimit(undefined, 0);
    return this.currentBytes;
  }

  private async evictToLimit(keepCacheKey?: string, limit: number = this.maxBytes): Promise<number> {
    if (this.currentBytes <= limit) return 0;
    const candidates: Array<[string, CacheEntry]> = Array.from(this.entries.entries())
      .sort((a: [string, CacheEntry], b: [string, CacheEntry]): number => {
        if (a[1].lastAccess !== b[1].lastAccess) return a[1].lastAccess - b[1].lastAccess;
        return a[1].seq - b[1].seq;
      });
    let removed: number = 0;
    for (const item of candidates) {
      if (this.currentBytes <= limit) break;
      if (keepCacheKey !== undefined && item[0] === keepCacheKey) continue;
      const entry: CacheEntry = item[1];
      if (this.entries.get(item[0]) !== entry || this.inFlight.has(entry.path) || this.evicting.has(entry.path)) continue;
      const eviction: Promise<number> = this.evictEntry(item[0], entry);
      this.evicting.set(entry.path, eviction);
      try {
        removed += await eviction;
      } finally {
        this.evicting.delete(entry.path);
      }
    }
    return removed;
  }

  private async evictEntry(key: string, entry: CacheEntry): Promise<number> {
    let existed: boolean = false;
    let stillExists: boolean = true;
    try {
      existed = await safeFileAccess(entry.path);
      if (existed) await safeFileUnlink(entry.path);
      stillExists = existed ? await safeFileAccess(entry.path) : false;
    } catch (_) {
      stillExists = existed;
    }
    if (stillExists || this.entries.get(key) !== entry) return 0;
    this.entries.delete(key);
    this.currentBytes = Math.max(0, this.currentBytes - entry.size);
    return existed ? 1 : 0;
  }

  private key(page: PageDescriptor): string {
    const headers: string = page.headers ? JSON.stringify(page.headers) : '';
    return `${page.url}\n${headers}`;
  }
}

function emptyHeaders(): Record<string, string> {
  return {};
}


export interface ReaderImageSize {
  readonly width: number;
  readonly height: number;
  readonly regionSize?: image.Size;
}

export async function longPageDecodeSize(uri: string, split: boolean = false): Promise<ReaderImageSize | undefined> {
  if (!uri.startsWith('file://')) return undefined;
  try {
    const file = await fs.open(uri, fs.OpenMode.READ_ONLY);
    try {
      const source = image.createImageSource(file.fd);
      try {
        const info = await source.getImageInfo();
        const width = info.size.width;
        const height = info.size.height;
        if (width <= 0 || height <= 0) return undefined;
        if ((info.mimeType !== 'image/jpeg' && info.mimeType !== 'image/png') ||
          height < width * 3 || height <= 4096) {
          return { width, height };
        }
        const scale = Math.min(4096 / height, Math.sqrt(4194304 / (width * height)));
        return { width: Math.max(1, Math.floor(width * scale)), height: Math.floor(height * scale),
          regionSize: split && height <= 65536 && width * height <= 80000000 ? info.size : undefined };
      } finally {
        await source.release();
      }
    } finally {
      await fs.close(file.fd);
    }
  } catch (_) {
    return undefined;
  }
}

export async function decodeReaderImageRegion(uri: string, region: image.Region): Promise<image.PixelMap> {
  let file: fs.File | undefined;
  try {
    file = await fs.open(uri, fs.OpenMode.READ_ONLY);
    const source = image.createImageSource(file.fd);
    try {
      const scale = Math.min(1, 1536 / region.size.width);
      return await source.createPixelMap({
        desiredRegion: region,
        desiredSize: {
          width: Math.max(1, Math.round(region.size.width * scale)),
          height: Math.max(1, Math.round(region.size.height * scale))
        },
        cropAndScaleStrategy: image.CropAndScaleStrategy.CROP_FIRST
      });
    } finally {
      await source.release();
    }
  } catch (error) {
    throw error instanceof Error ? error : new Error('分区图片解码失败');
  } finally {
    if (file) {
      try { await fs.close(file); } catch (_) { console.warn('关闭阅读图片文件失败'); }
    }
  }
}

export async function decodeReaderTransitionPreview(uri: string): Promise<image.PixelMap | null> {
  let file: fs.File | undefined;
  try {
    file = await fs.open(uri, fs.OpenMode.READ_ONLY);
    const source = image.createImageSource(file.fd);
    try {
      const info = await source.getImageInfo();
      if (info.mimeType === 'image/gif' || await source.getFrameCount() > 1) return null;
      const width = info.size.width;
      const height = info.size.height;
      const scale = Math.min(1, 960 / width, 3072 / height, Math.sqrt(1048576 / (width * height)));
      return await source.createPixelMap({ desiredSize: {
        width: Math.max(1, Math.round(width * scale)), height: Math.max(1, Math.round(height * scale))
      } });
    } finally {
      await source.release();
    }
  } catch (error) {
    return null;
  } finally {
    if (file) {
      try { await fs.close(file); } catch (_) { console.warn('关闭阅读图片文件失败'); }
    }
  }
}

export async function verifyLocalImageSize(path: string, decodeAvif: boolean = false,
  maxPixels?: number): Promise<number | null | undefined> {
  try {
    const stat = await safeFileStat(path);
    if (!stat || !stat.isFile() || stat.size > MAX_IMAGE_RESPONSE_BYTES) return undefined;
    const payload: ArrayBuffer = await readDocumentBytes(path, MAX_IMAGE_RESPONSE_BYTES);
    if (payload.byteLength === 0) return null;
    const avif: boolean | undefined = avifContainerStatus(payload);
    if (avif !== undefined) return avif && await hasNativeImageMetadata(payload, decodeAvif, maxPixels) ? payload.byteLength : null;
    const bytes: Uint8Array = new Uint8Array(payload);
    const signature: boolean | undefined = imageSignatureStatus(bytes);
    if (signature !== undefined) {
      return signature && (maxPixels === undefined || await hasNativeImageMetadata(payload, false, maxPixels))
        ? payload.byteLength : null;
    }
    let prefix: string = '';
    const start: number = bytes[0] === 0xef && bytes[1] === 0xbb && bytes[2] === 0xbf ? 3 : 0;
    for (let index: number = start; index < Math.min(bytes.length, 256); index++) {
      prefix += String.fromCharCode(bytes[index]);
    }
    if (/^\s*(?:<!doctype\s+html\b|<(?:html|head|body)(?:\s|>))/i.test(prefix)) return null;
    if (await hasNativeImageMetadata(payload, false, maxPixels)) return payload.byteLength;
    if (/^\s*(?:error\s*:|(?:[45]\d{2}\s+)?(?:access denied|unauthorized|forbidden|not found|too many requests|bad gateway|service unavailable)\b)/i.test(prefix)) {
      return null;
    }
  } catch (_) {
    return undefined;
  }
  return undefined;
}

export async function cbzPageExtension(payload: ArrayBuffer):
  Promise<'jpeg' | 'png' | 'gif' | 'webp' | 'avif' | undefined> {
  const avif: boolean | undefined = avifContainerStatus(payload);
  if (avif !== undefined) return avif && await hasNativeImageMetadata(payload) ? 'avif' : undefined;
  const bytes: Uint8Array = new Uint8Array(payload);
  if (imageSignatureStatus(bytes) !== true) return undefined;
  if (bytes[0] === 0xff) return 'jpeg';
  if (bytes[0] === 0x89) return 'png';
  if (bytes[0] === 0x47) return 'gif';
  return 'webp';
}

function avifBrandEnd(view: DataView): number | undefined {
  if (view.byteLength < 12 || view.getUint32(4) !== 0x66747970) return undefined;
  const avifBrand: number = 0x61766966;
  const brandEnd: number = view.getUint32(0);
  let avif: boolean = view.getUint32(8) === avifBrand;
  for (let offset: number = 16; !avif && offset + 4 <= Math.min(brandEnd, view.byteLength); offset += 4) {
    avif = view.getUint32(offset) === avifBrand;
  }
  return avif ? brandEnd : undefined;
}

export async function hasAvifFileHeader(uri: string): Promise<boolean> {
  if (!uri.startsWith('file://')) return false;
  try {
    const file = await fs.open(uri, fs.OpenMode.READ_ONLY);
    try {
      const header = new ArrayBuffer(128);
      const length = await fs.read(file.fd, header);
      return avifBrandEnd(new DataView(header, 0, length)) !== undefined;
    } finally {
      await fs.close(file.fd);
    }
  } catch (_) {
    return false;
  }
}

function avifContainerStatus(payload: ArrayBuffer): boolean | undefined {
  const view = new DataView(payload);
  const brandEnd = avifBrandEnd(view);
  if (brandEnd === undefined) return undefined;
  if (brandEnd < 16 || brandEnd % 4 !== 0 || brandEnd > view.byteLength) return false;

  let sawMetadata: boolean = false;
  for (let offset: number = brandEnd; offset < view.byteLength;) {
    const remaining: number = view.byteLength - offset;
    if (remaining < 8) return false;
    let size: number = view.getUint32(offset);
    let headerSize: number = 8;
    if (size === 1) {
      if (remaining < 16 || view.getUint32(offset + 8) !== 0) return false;
      size = view.getUint32(offset + 12);
      headerSize = 16;
    } else if (size === 0) {
      size = remaining;
    }
    if (size < headerSize || size > remaining) return false;
    if (view.getUint32(offset + 4) === 0x6d657461) {
      if (size < headerSize + 4) return false;
      sawMetadata = true;
    }
    offset += size;
  }
  return sawMetadata;
}

function imageSignatureStatus(bytes: Uint8Array): boolean | undefined {
  if (bytes.length >= 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff) {
    return bytes.length >= 16 && hasBoundedJpegSegments(bytes);
  }
  if (bytes.length >= 8 && bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e && bytes[3] === 0x47 &&
    bytes[4] === 0x0d && bytes[5] === 0x0a && bytes[6] === 0x1a && bytes[7] === 0x0a) return hasCompletePngChunks(bytes);
  if (bytes.length >= 6 && bytes[0] === 0x47 && bytes[1] === 0x49 && bytes[2] === 0x46) {
    return bytes.length >= 14 && bytes[3] === 0x38 && (bytes[4] === 0x37 || bytes[4] === 0x39) &&
      bytes[5] === 0x61 && hasGifTrailer(bytes);
  }
  if (bytes.length >= 12 && bytes[0] === 0x52 && bytes[1] === 0x49 && bytes[2] === 0x46 && bytes[3] === 0x46 &&
    bytes[8] === 0x57 && bytes[9] === 0x45 && bytes[10] === 0x42 && bytes[11] === 0x50) {
    return hasCompleteWebpChunks(bytes);
  }
  return undefined;
}

function hasBoundedJpegSegments(bytes: Uint8Array): boolean {
  let offset: number = 2;
  let scanning: boolean = false;
  let sawScan: boolean = false;
  while (offset < bytes.length) {
    if (scanning) {
      while (offset < bytes.length && bytes[offset] !== 0xff) offset++;
    }
    if (offset >= bytes.length || bytes[offset++] !== 0xff) return false;
    while (offset < bytes.length && bytes[offset] === 0xff) offset++;
    if (offset >= bytes.length) return false;
    const marker: number = bytes[offset++];
    if (marker === 0xd9) return sawScan;
    if (scanning && (marker === 0x00 || (marker >= 0xd0 && marker <= 0xd7))) continue;
    if (marker === 0x01) continue;
    if (marker < 0xc0 || marker === 0xd8 || (marker >= 0xd0 && marker <= 0xd7)) return false;
    if (offset + 2 > bytes.length) return false;
    const length: number = (bytes[offset] << 8) | bytes[offset + 1];
    if (length < 2 || offset + length > bytes.length) return false;
    if (marker === 0xda) sawScan = true;
    if (marker !== 0xdc) scanning = marker === 0xda;
    offset += length;
  }
  return false;
}

function hasCompletePngChunks(bytes: Uint8Array): boolean {
  const view: DataView = new DataView(bytes.buffer);
  const zlibPrefix: Uint8Array = new Uint8Array(7);
  let compressedLength: number = 0;
  for (let offset: number = 8; offset + 12 <= bytes.length;) {
    const length: number = view.getUint32(offset);
    const type: number = view.getUint32(offset + 4);
    const next: number = offset + 12 + length;
    if (next > bytes.length) return false;
    if (offset === 8 && (type !== 0x49484452 || length !== 13)) return false; // IHDR
    if (type === 0x49444154) { // IDAT
      for (let index: number = 0; index < length && compressedLength + index < zlibPrefix.length; index++) {
        zlibPrefix[compressedLength + index] = bytes[offset + 8 + index];
      }
      compressedLength += length;
    }
    if (type === 0x49454e44) return length === 0 && hasPngZlibHeader(zlibPrefix, compressedLength); // IEND
    offset = next;
  }
  return false;
}

function hasPngZlibHeader(prefix: Uint8Array, length: number): boolean {
  if (length < 8) return false;
  const cmf: number = prefix[0];
  const flags: number = prefix[1];
  if ((cmf & 15) !== 8 || (cmf >> 4) > 7 || (flags & 32) !== 0 || ((cmf << 8) | flags) % 31 !== 0) return false;
  const blockType: number = (prefix[2] >> 1) & 3;
  if (blockType === 3) return false;
  if (blockType !== 0) return true;
  const storedLength: number = prefix[3] | (prefix[4] << 8);
  const complement: number = prefix[5] | (prefix[6] << 8);
  return (storedLength ^ complement) === 0xffff && length >= 11 + storedLength;
}

function gifColorTableSize(flags: number): number {
  return (flags & 0x80) !== 0 ? 3 * (2 << (flags & 7)) : 0;
}

function hasGifTrailer(bytes: Uint8Array): boolean {
  let offset: number = 13 + gifColorTableSize(bytes[10]);
  while (offset < bytes.length) {
    const block: number = bytes[offset++];
    if (block === 0x3b) return true;
    if (block === 0x2c) {
      if (offset + 9 >= bytes.length) return false;
      offset += 10 + gifColorTableSize(bytes[offset + 8]);
    } else if (block === 0x21) {
      offset++; // Extension label
    } else {
      return false;
    }
    let terminated: boolean = false;
    while (offset < bytes.length) {
      const length: number = bytes[offset++];
      if (length === 0) {
        terminated = true;
        break;
      }
      offset += length;
    }
    if (!terminated) return false;
  }
  return false;
}

function hasCompleteWebpChunks(bytes: Uint8Array): boolean {
  const view: DataView = new DataView(bytes.buffer);
  const end: number = 8 + view.getUint32(4, true);
  if (end < 20 || end > bytes.length) return false;
  let offset: number = 12;
  while (offset + 8 <= end) {
    const length: number = view.getUint32(offset + 4, true);
    offset += 8 + length + (length & 1);
  }
  return offset === end;
}

async function isImagePayload(payload: ArrayBuffer, contentType: string, avif?: boolean): Promise<boolean> {
  if (avif !== undefined) return avif && await hasNativeImageMetadata(payload);
  const signature: boolean | undefined = imageSignatureStatus(new Uint8Array(payload));
  if (signature !== undefined) return signature;
  return contentType.toLowerCase().startsWith('image/') && await hasNativeImageMetadata(payload);
}

async function hasNativeImageMetadata(payload: ArrayBuffer, decode: boolean = false, maxPixels?: number): Promise<boolean> {
  try {
    const source: image.ImageSource = image.createImageSource(payload);
    if (!source) return false;
    try {
      const info: image.ImageInfo = await source.getImageInfo();
      if (info.size.width <= 0 || info.size.height <= 0 ||
        (maxPixels !== undefined && info.size.width * info.size.height > maxPixels)) return false;
      if (decode) {
        const pixels: image.PixelMap = await source.createPixelMap();
        await pixels.release();
      }
      return true;
    } finally {
      await source.release();
    }
  } catch (_) {
    return false;
  }
}

function delay(ms: number): Promise<void> {
  return new Promise<void>((resolve: () => void) => setTimeout(resolve, ms));
}

