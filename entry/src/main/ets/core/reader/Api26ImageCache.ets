import { JCOMIC_PAGE, JComicPageTarget, resolveJComicPage } from '../source/rules/JComicPublic';
import { ROUMANWU_MARKER, isRoumanwuImageOrigin, roumanwuBlockCount } from '../source/rules/RoumanwuPublic';
import { restoreBoyloveImage, restoreRoumanwuImage } from '../source/rules/RoumanwuPageFormat';
import { BOYLOVE_MEDIA, BOYLOVE_STRIPS, boyloveImageStripCount } from '../source/rules/BoylovePublic';
import { PANDA_ORIGIN, PANDA_PAGE_PREFIX, readPandaArchiveImage } from '../source/rules/PandaChaikaPublic';
import { FAVCOMIC_MARKER, FAVCOMIC_MEDIA, decodeFavComicImage, isFavComicPageUri } from '../source/rules/FavComicPublic';
import { MANGABZ_MEDIA, MANGABZ_PAGE, mangabzPageReferer, resolveMangabzPage } from '../source/rules/MangabzPublic';
import { restoreToonLookImage } from '../source/rules/ToonLookPageFormat';
import { JUNMEITU_ORIGIN, JUNMEITU_PAGE, resolveJunmeituPage } from '../source/rules/JunmeituPublic';
import { TOONLOOK_STRIP_MARKER, toonLookSeed } from '../source/rules/ToonLookPublic';
import { decodeManwaPublicImage, isManwaCoverUri, isManwaPageUri, MANWA_PAGE_FORMAT_HEADER, MANWA_PAGE_FORMAT } from '../source/ManwaPageFormat';
import { rcp } from '@kit.RemoteCommunicationKit';
import fs from '@ohos.file.fs';
import util from '@ohos.util';
import { Context } from '@kit.AbilityKit';
import { HANABI_MEDIA_ORIGIN, HANABI_ORIGIN, HANABI_PAGE, resolveHanabiPage } from '../source/rules/HanabiPublic';
import { restoreHanabiPages } from '../source/rules/HanabiPageFormat';
import { DBM_CN_ORIGIN, DBM_CN_PAGE, resolveDbmCnImage } from '../source/rules/DbMultiverseCnPublic';
import { readCccPublicImage } from '../source/rules/CccPublic';
import { resolveTerraPage, TERRA_HISTORICUS_ORIGIN, TERRA_HISTORICUS_PAGE } from '../source/rules/TerraHistoricusPublic';
import { resolveUtifaPage, UTIFA_MEDIA_ORIGIN, UTIFA_ORIGIN, UTIFA_PAGE } from '../source/rules/UtifaPublic';
import { image } from '@kit.ImageKit';
import { PageDescriptor, ResolvedImageSource } from '../domain/Models';
import { ImageSourceResolver } from './ImageSourceResolver';
import { safeFileAccess, safeFileMkdir, safeFileRename, safeFileList, safeFileStat, safeFileUnlink, safeFileWrite } from '../platform/PlatformIo';

import { readDocumentBytes, sha256Hex } from '../platform/DocumentFile';
import { getSourceDohEndpoint, getSourceUserAgent, HopResponse, HttpTransportError, httpResponseHeader, isHttpRedirect,
  logSourceHttp, parseHttpUrl, RequestCancellation, resolveHttpRedirect } from '../source/rules/LegadoHttp';

const MAX_IMAGE_RESPONSE_BYTES: number = 5 * 1024 * 1024;
const MAX_IMAGE_REDIRECTS: number = 5;

export interface ImageCacheOptions {
  readonly maxBytes?: number;
  readonly connectTimeoutMs?: number;
  readonly readTimeoutMs?: number;
  readonly maxRetries?: number;
}

/** API 26 HTTP image resolver with application-cache files and in-flight deduplication. */
interface CacheEntry {
  readonly path: string;
  readonly size: number;
  lastAccess: number;
  /** Monotonic access counter: breaks lastAccess ties when the clock has ms granularity. */
  seq: number;
}

interface ImageTransportError {
  readonly code?: number;
  readonly message?: string;
}

interface InFlightImage {
  readonly request: Promise<ResolvedImageSource>;
  readonly cancellation: RequestCancellation;
  subscribers: number;
}

class ImageHttpError extends Error {
  readonly status: number;

  constructor(status: number) {
    super(`Image request failed: HTTP ${status}`);
    this.status = status;
  }
}

export class Api26ImageCache implements ImageSourceResolver {
  private readonly cacheDir: string;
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

  constructor(context: Context, options: ImageCacheOptions = {}) {
    this.cacheDir = `${context.cacheDir}/mihon-images`;
    this.maxBytes = options.maxBytes ?? 256 * 1024 * 1024;
    this.connectTimeoutMs = options.connectTimeoutMs ?? 10000;
    this.readTimeoutMs = options.readTimeoutMs ?? 30000;
    this.maxRetries = options.maxRetries ?? 2;
    this.initializePromise = this.initializeCache();
  }

  async cacheArchivePage(path: string, index: number, bytes: Uint8Array): Promise<ResolvedImageSource> {
    await this.initializePromise;
    const key = await sha256Hex(new util.TextEncoder().encodeInto(`${path}:${index}`));
    const target = `${this.cacheDir}/${key}.img`;
    if (!await safeFileAccess(target)) {
      const staged = `${target}.${util.generateRandomUUID()}.tmp`;
      try {
        await safeFileWrite(staged, bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength));
        await safeFileRename(staged, target);
      } finally {
        await safeFileUnlink(staged);
      }
    }
    this.remember(key, target, bytes.byteLength);
    await this.evictQuietly(key);
    return { url: `file://${target}`, cacheKey: key };
  }

  async resolve(page: PageDescriptor, failedUrl?: string,
    continueDownload?: () => Promise<boolean>, cancellation?: RequestCancellation): Promise<ResolvedImageSource> {
    for (let attempt: number = 0; ; attempt++) {
      cancellation?.throwIfCancelled();
      if (continueDownload && !await continueDownload()) throw new Error('图片下载已中断');
      try {
        return await this.resolveAttempt(page, failedUrl, cancellation);
      } catch (error) {
        cancellation?.throwIfCancelled();
        const transient: boolean = error instanceof ImageHttpError &&
          (error.status === 502 || error.status === 503 || error.status === 504);
        if (attempt >= this.maxRetries || (continueDownload && !transient)) {
          throw error instanceof Error ? error : new Error(String(error));
        }
        await delay(250 * (attempt + 1));
      }
    }
  }

  private async resolveAttempt(page: PageDescriptor, failedUrl?: string,
    cancellation?: RequestCancellation): Promise<ResolvedImageSource> {
    await this.initializePromise;
    if (!page.url) throw new Error('Image URL is empty');
    const cacheKey: string = await sha256Hex(new util.TextEncoder().encodeInto(this.key(page)));
    const filePath: string = `${this.cacheDir}/${cacheKey}.img`;
    for (;;) {
      cancellation?.throwIfCancelled();
      const active = this.inFlight.get(filePath);
      if (active) {
        if (!active.cancellation.cancelled) return this.subscribeImage(active, cancellation);
        await active.request.catch(() => {});
        continue;
      }
      const shared = new RequestCancellation();
      const request = this.resolveFile(page, cacheKey, filePath, failedUrl, shared);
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
    const eviction: Promise<number> | undefined = this.evicting.get(filePath);
    if (eviction) await eviction;
    const fileUrl: string = `file://${filePath}`;
    if (failedUrl !== fileUrl) {
      const known: CacheEntry | undefined = this.entries.get(cacheKey);
      if (known) {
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
    return this.downloadOnce(page, cacheKey, filePath, cancellation);
  }

  private async initializeCache(): Promise<void> {
    await safeFileMkdir(this.cacheDir);
    const names: string[] = await safeFileList(this.cacheDir);
    for (const name of names) {
      if (!name.endsWith('.img')) continue;
      const path: string = `${this.cacheDir}/${name}`;
      const stat = await safeFileStat(path);
      if (stat) this.remember(`disk:${name}`, path, stat.size);
    }
    // The scan itself trims an oversized directory, so remember what it removed:
    // a startup caller asking about the cache should hear the truth, not 0.
    this.pendingEvictions = await this.evictToLimit();
  }

  clearInFlight(): void {
    this.inFlight.clear();
  }

  private async downloadOnce(page: PageDescriptor, cacheKey: string, filePath: string,
    cancellation: RequestCancellation): Promise<ResolvedImageSource> {
    let headers: Record<string, string> = emptyHeaders();
    for (const name of Object.keys(page.headers ?? emptyHeaders())) {
      if (name.toLowerCase() !== MANWA_PAGE_FORMAT_HEADER.toLowerCase()) headers[name] = page.headers?.[name] ?? '';
    }
    const userAgent = Object.keys(headers).find((name: string) => name.toLowerCase() === 'user-agent') ?? 'User-Agent';
    if (!headers[userAgent]?.trim()) headers[userAgent] = getSourceUserAgent();
    const toonlook: boolean = page.url.endsWith(TOONLOOK_STRIP_MARKER);
    let url: string = toonlook ? page.url.slice(0, -TOONLOOK_STRIP_MARKER.length) : page.url;
    if (toonlook) toonLookSeed(url);
    const boyloveBlocks = boyloveImageStripCount(page.url);
    const boylove = boyloveBlocks > 0 || url.startsWith(BOYLOVE_MEDIA + '/');
    if (boyloveBlocks > 0) url = page.url.substring(0, page.url.indexOf(BOYLOVE_STRIPS));
    const roumanwu: boolean = page.url.endsWith(ROUMANWU_MARKER);
    let roumanwuBlocks: number = 0;
    if (roumanwu) {
      url = page.url.slice(0, -ROUMANWU_MARKER.length);
      roumanwuBlocks = roumanwuBlockCount(url);
    }
    const favcomic: boolean = page.url.endsWith(FAVCOMIC_MARKER);
    if (favcomic) {
      url = page.url.slice(0, -FAVCOMIC_MARKER.length);
      if (!isFavComicPageUri(url)) throw new Error('喜漫漫画公开图片地址无效');
    }
    if (page.url.startsWith(JUNMEITU_PAGE)) {
      url = await resolveJunmeituPage(page.url, cancellation);
      headers['Referer'] = JUNMEITU_ORIGIN + '/';
    }
    let payload: ArrayBuffer;
    let contentType: string;
    if (page.url.startsWith(HANABI_PAGE)) {
      const target = await resolveHanabiPage(page.url, cancellation);
      if (parseHttpUrl(target.url).origin !== HANABI_MEDIA_ORIGIN) throw new Error('花火漫画游客图片来源无效');
      const publicHeaders: Record<string, string> = { 'User-Agent': getSourceUserAgent(), 'Referer': HANABI_ORIGIN + '/' };
      const response = await this.requestImageHop(target.url, publicHeaders, cancellation);
      if (response.responseCode !== 200) throw new ImageHttpError(response.responseCode);
      if (!(response.result instanceof ArrayBuffer) || response.result.byteLength > MAX_IMAGE_RESPONSE_BYTES ||
        imageSignatureStatus(new Uint8Array(response.result)) !== true ||
        !httpResponseHeader(response, 'content-type').toLowerCase().startsWith('image/webp')) {
        throw new Error('花火漫画游客图片响应无效');
      }
      cancellation.throwIfCancelled();
      payload = await restoreHanabiPages(response.result, target.ticket, target.nonce);
      contentType = 'image/png';
    } else if (page.url.startsWith(PANDA_PAGE_PREFIX)) {
      payload = await readPandaArchiveImage(page.url, async (address: string, range: string): Promise<HopResponse> => {
        const archiveHeaders: Record<string, string> = { 'User-Agent': getSourceUserAgent(), 'Referer': PANDA_ORIGIN + '/',
          'Range': range, 'Accept-Encoding': 'identity' };
        return this.requestImageHop(address, archiveHeaders, cancellation);
      });
      contentType = 'application/octet-stream';
    } else if (page.url.startsWith(JCOMIC_PAGE)) {
      let target: JComicPageTarget = await resolveJComicPage(page.url, cancellation);
      url = target.url;
      let response: HopResponse = await this.requestImageHop(url, target.headers, cancellation);
      if (response.responseCode === 403) {
        target = await resolveJComicPage(page.url, cancellation, true);
        url = target.url;
        response = await this.requestImageHop(url, target.headers, cancellation);
      }
      if (response.responseCode !== 200) throw new ImageHttpError(response.responseCode);
      if (!(response.result instanceof ArrayBuffer)) throw new Error('JComic 图片数据无效');
      payload = response.result;
      contentType = httpResponseHeader(response, 'content-type');
    } else if (page.url.startsWith('ccc-public:')) {
      payload = await readCccPublicImage(page.url, async (address: string): Promise<ArrayBuffer> => {
        const publicHeaders: Record<string, string> = { 'User-Agent': getSourceUserAgent(), 'Referer': 'https://www.creative-comic.tw/' };
        const response: HopResponse = await this.requestImageHop(address, publicHeaders, cancellation);
        if (response.responseCode !== 200) throw new ImageHttpError(response.responseCode);
        if (!(response.result instanceof ArrayBuffer)) throw new Error('CCC 图片响应格式无效');
        return response.result;
      }, cancellation);
      contentType = 'image/jpeg';
    } else {
      const dbmCn: boolean = page.url.startsWith(DBM_CN_PAGE);
      const terra: boolean = page.url.startsWith(TERRA_HISTORICUS_PAGE);
      const utifa: boolean = page.url.startsWith(UTIFA_PAGE);
      const mangabz: boolean = page.url.startsWith(MANGABZ_PAGE);
      if (mangabz) {
        url = await resolveMangabzPage(page.url, cancellation);
        const agent: string = headers[userAgent];
        headers = emptyHeaders();
        headers[userAgent] = agent;
        headers['Referer'] = mangabzPageReferer(page.url);
      }
      let utifaSigned: string = '';
      if (dbmCn) {
        url = await resolveDbmCnImage(page.url, cancellation);
        headers['Referer'] = DBM_CN_ORIGIN + '/cn/';
      }
      if (terra) {
        url = await resolveTerraPage(page.url, cancellation);
        headers['Referer'] = TERRA_HISTORICUS_ORIGIN + '/';
      }
      if (utifa) {
        utifaSigned = await resolveUtifaPage(page.url, cancellation);
        url = utifaSigned;
        const agent: string = headers[userAgent];
        headers = emptyHeaders();
        headers[userAgent] = agent;
        headers['Referer'] = UTIFA_ORIGIN + '/';
      }
      let response = await this.requestImageHop(url, headers, cancellation);
      if (terra && response.responseCode === 403) {
        url = await resolveTerraPage(page.url, cancellation);
        response = await this.requestImageHop(url, headers, cancellation);
      }
      if (mangabz && response.responseCode === 403) {
        url = await resolveMangabzPage(page.url, cancellation, url);
        response = await this.requestImageHop(url, headers, cancellation);
      }
      let refreshedUtifa: boolean = false;
      for (let redirects: number = 0; isHttpRedirect(response.responseCode) || (utifa && !refreshedUtifa && response.responseCode === 403);) {
        if (response.responseCode === 403) {
          refreshedUtifa = true;
          url = await resolveUtifaPage(page.url, cancellation, utifaSigned);
        } else {
          if (redirects++ >= MAX_IMAGE_REDIRECTS) throw new Error('图片重定向次数超出限制');
          url = resolveHttpRedirect(url, httpResponseHeader(response, 'location'),
            utifa ? (origin: string): boolean => origin === UTIFA_MEDIA_ORIGIN :
              mangabz ? (origin: string): boolean => origin === MANGABZ_MEDIA :
                boylove ? (origin: string): boolean => origin === BOYLOVE_MEDIA :
                roumanwu ? isRoumanwuImageOrigin :
                  favcomic ? (origin: string): boolean => origin === FAVCOMIC_MEDIA :
                  toonlook ? (origin: string): boolean => origin === 'https://img.toonlook.com' : undefined);
        }
        response = await this.requestImageHop(url, headers, cancellation);
      }
      if (response.responseCode < 200 || response.responseCode >= 300) {
        throw new ImageHttpError(response.responseCode);
      }
      if (!(response.result instanceof ArrayBuffer)) throw new Error('Image response is not an ArrayBuffer');
      if (response.result.byteLength === 0) throw new Error('Image response is empty');
      if (response.result.byteLength > MAX_IMAGE_RESPONSE_BYTES) throw new Error('图片响应超出大小限制');
      payload = response.result;
      contentType = httpResponseHeader(response, 'content-type');
    }
    if (payload.byteLength === 0 || payload.byteLength > MAX_IMAGE_RESPONSE_BYTES) throw new Error('图片响应超出大小限制');
    if (favcomic) {
      cancellation.throwIfCancelled();
      payload = await decodeFavComicImage(payload);
    }
    if (!await isImagePayload(payload, contentType)) {
      if (page.headers?.[MANWA_PAGE_FORMAT_HEADER] !== MANWA_PAGE_FORMAT ||
        (!isManwaPageUri(url) && !isManwaCoverUri(url))) throw new Error('Response is not a supported image');
      payload = await decodeManwaPublicImage(payload);
      if (!await isImagePayload(payload, 'image/jpeg')) throw new Error('无效的漫蛙图片内容');
    }
    if (boyloveBlocks > 0) {
      cancellation.throwIfCancelled();
      payload = await restoreBoyloveImage(payload, boyloveBlocks);
      if (payload.byteLength > MAX_IMAGE_RESPONSE_BYTES || !await isImagePayload(payload, 'image/jpeg')) {
        throw new Error('香香腐宅图片重排结果无效');
      }
    }
    if (roumanwu) {
      cancellation.throwIfCancelled();
      payload = await restoreRoumanwuImage(payload, roumanwuBlocks);
      if (payload.byteLength > MAX_IMAGE_RESPONSE_BYTES || !await isImagePayload(payload, contentType)) {
        throw new Error('肉漫屋图片重排结果无效');
      }
    }
    if (toonlook) {
      cancellation.throwIfCancelled();
      payload = await restoreToonLookImage(payload, url);
      if (payload.byteLength > MAX_IMAGE_RESPONSE_BYTES || !await isImagePayload(payload, contentType)) {
        throw new Error('ToonLook 图片重排结果无效');
      }
    }
    const tempPath: string = `${filePath}.tmp`;
    cancellation.throwIfCancelled();
    await safeFileUnlink(tempPath);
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

  private async requestImageHop(address: string, headers: Record<string, string>,
    cancellation: RequestCancellation): Promise<HopResponse> {
    cancellation.throwIfCancelled();
    const target = parseHttpUrl(address);
    const request = new rcp.Request(target.href, 'GET', headers);
    const chunks: ArrayBuffer[] = [];
    let size = 0;
    let oversized = false;
    const started = Date.now();
    const label = `GET ${target.origin}`;
    const endpoint = getSourceDohEndpoint();
    const configuration: rcp.Configuration = {
      transfer: { autoRedirect: false, timeout: { connectMs: this.connectTimeoutMs, transferMs: this.readTimeoutMs } }
    };
    if (endpoint) configuration.dns = { dnsOverHttps: { url: endpoint } };
    const session = rcp.createSession({ requestConfiguration: configuration });
    configuration.tracing = {
      httpEventsHandler: {
        onDataReceive: (data: ArrayBuffer): void => {
          if (oversized || cancellation.cancelled) return;
          if (size + data.byteLength > MAX_IMAGE_RESPONSE_BYTES) {
            oversized = true;
            try { session.cancel(request); } catch (_) {}
            return;
          }
          size += data.byteLength;
          chunks.push(data);
        }
      }
    };
    request.configuration = configuration;
    const unsubscribe = cancellation.subscribe(() => { try { session.cancel(request); } catch (_) {} });
    logSourceHttp(`→ ${label}`, headers);
    try {
      const response = await session.fetch(request);
      cancellation.throwIfCancelled();
      if (oversized) throw new Error('图片响应超出大小限制');
      const normalized: Record<string, string> = {};
      for (const key of Object.keys(response.headers)) {
        const value = response.headers[key];
        if (typeof value === 'string') normalized[key] = value;
        else if (value && value.length > 0) normalized[key] = value[0];
      }
      logSourceHttp(`← ${response.statusCode} ${label} (${Date.now() - started} ms)`, normalized);
      if (size === 0) return { responseCode: response.statusCode, header: normalized, result: response.body };
      const body = new Uint8Array(size);
      let offset = 0;
      for (const chunk of chunks) {
        body.set(new Uint8Array(chunk), offset);
        offset += chunk.byteLength;
      }
      return { responseCode: response.statusCode, header: normalized, result: body.buffer };
    } catch (error) {
      cancellation.throwIfCancelled();
      if (oversized) throw new Error('图片响应超出大小限制');
      const native = error as ImageTransportError;
      logSourceHttp(`← 失败 ${native.code ?? 'unknown'} ${label} (${Date.now() - started} ms)`);
      const message = native.message || '图片请求失败';
      if ([1007900006, 1007900007, 1007900028, 1007900052, 1007900055, 1007900056].includes(native.code ?? 0)) {
        throw new HttpTransportError(message);
      }
      throw new Error(message);
    } finally {
      unsubscribe();
      session.close();
    }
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

  private remember(cacheKey: string, path: string, size: number): void {
    for (const item of this.entries.entries()) {
      const key: string = item[0];
      const entry: CacheEntry = item[1];
      if (key === cacheKey || entry.path === path) {
        this.entries.delete(key);
        this.currentBytes -= entry.size;
      }
    }
    this.entries.set(cacheKey, { path, size, lastAccess: Date.now(), seq: this.accessSeq++ });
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


export async function longPageDecodeSize(uri: string): Promise<image.Size | undefined> {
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
        return { width: Math.max(1, Math.floor(width * scale)), height: Math.floor(height * scale) };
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

export async function decodeReaderTransitionPreview(uri: string): Promise<image.PixelMap | null> {
  const file = await fs.open(uri, fs.OpenMode.READ_ONLY);
  try {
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
  } finally {
    await fs.close(file.fd);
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

function avifContainerStatus(payload: ArrayBuffer): boolean | undefined {
  const view = new DataView(payload);
  if (view.byteLength < 12 || view.getUint32(4) !== 0x66747970) return undefined;
  const avifBrand: number = 0x61766966;
  const brandEnd: number = view.getUint32(0);
  let avif: boolean = view.getUint32(8) === avifBrand;
  for (let offset: number = 16; !avif && offset + 4 <= Math.min(brandEnd, view.byteLength); offset += 4) {
    avif = view.getUint32(offset) === avifBrand;
  }
  if (!avif) return undefined;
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

async function isImagePayload(payload: ArrayBuffer, contentType: string): Promise<boolean> {
  const avif: boolean | undefined = avifContainerStatus(payload);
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

