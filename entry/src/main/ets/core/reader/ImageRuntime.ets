import { Context } from '@kit.AbilityKit';
import util from '@ohos.util';
import { safeFileCopy, safeFileMkdir, safeFileRename, safeFileStat, safeFileUnlink } from '../platform/PlatformIo';
import { sha256Hex } from '../platform/DocumentFile';
import { PageDescriptor, ResolvedImageSource } from '../domain/Models';
import { isManagedDownloadPath } from '../library/LibraryRepository';
import { Api26ImageCache } from './Api26ImageCache';
import { DirectImageSourceResolver, ImageSourceResolver } from './ImageSourceResolver';
import { nonEmptyFileSize, reusePath } from './PersistPolicy';
import { CbzPage } from './CbzArchive';
import { readDownloadedCbz } from './DownloadedCbz';
import { RequestCancellation } from '../source/rules/LegadoHttp';
import { PreloadImageResolver, ReaderPreloadQueue } from './ReaderPreloadQueue';

/** Routes preloads through the same local-file checks as foreground reads. */
class RuntimeImageResolver implements PreloadImageResolver {
  private readonly runtime: ImageRuntime;
  constructor(runtime: ImageRuntime) { this.runtime = runtime; }
  resolve(page: PageDescriptor, cancellation?: RequestCancellation): Promise<ResolvedImageSource> {
    return this.runtime.resolve(page, undefined, false, undefined, cancellation);
  }
}

class ImageRuntime {
  private downloadDir: string = '';
  private resolver: ImageSourceResolver = new DirectImageSourceResolver();
  private cache: Api26ImageCache | undefined = undefined;
  private archiveKey: string = '';
  private archivePages?: Promise<CbzPage[]>;
  private preloader: ReaderPreloadQueue = new ReaderPreloadQueue(new RuntimeImageResolver(this), 2);

  configure(context: Context): void {
    this.downloadDir = `${context.filesDir}/mihon-downloads`;
    const cache: Api26ImageCache = new Api26ImageCache(context);
    this.cache = cache;
    this.resolver = cache;
    this.preloader = new ReaderPreloadQueue(new RuntimeImageResolver(this), 2);
  }

  /**
   * Trims the on-disk image cache back inside its byte budget and reports how
   * many files were removed. Call it on startup (or from settings) so an
   * oversized cache left by a previous run is cleaned even if no new page is
   * ever downloaded. Never rejects; returns 0 before `configure`.
   */
  async enforceCacheLimit(): Promise<number> {
    const cache: Api26ImageCache | undefined = this.cache;
    if (!cache) return 0;
    try {
      return await cache.enforceLimit();
    } catch (_) {
      return 0;
    }
  }

  async cacheSize(): Promise<number> {
    return this.cache ? this.cache.cacheSize() : 0;
  }

  async clearCache(): Promise<number> {
    return this.cache ? this.cache.clearCache() : 0;
  }

  async resolve(page: PageDescriptor, failedUrl?: string, skipLocal: boolean = false,
    continueDownload?: () => Promise<boolean>, cancellation?: RequestCancellation): Promise<ResolvedImageSource> {
    if (page.localUri && (page.localUri === page.url || (!skipLocal && page.localUri !== failedUrl))) {
      const path: string = page.localUri.startsWith('file://') ? page.localUri.substring(7) : page.localUri;
      if (this.cache && path.endsWith('.cbz') && isManagedDownloadPath(path, `${this.downloadDir}/`)) {
        try {
          const stat = await safeFileStat(path);
          if (!stat?.isFile()) throw new Error('离线归档不存在');
          const key = `${path}:${stat.size}:${stat.mtime}`;
          if (this.archiveKey !== key || !this.archivePages) {
            this.archiveKey = key;
            this.archivePages = readDownloadedCbz(path);
          }
          const pageData = (await this.archivePages)[page.index];
          if (!pageData) throw new Error('离线归档缺少页面');
          cancellation?.throwIfCancelled();
          const extracted = await this.cache.cacheArchivePage(key, page.index, pageData.bytes);
          if (extracted.url !== failedUrl) return extracted;
        } catch (_) {
          if (this.archiveKey.startsWith(path + ':')) this.archivePages = undefined;
          cancellation?.throwIfCancelled();
        }
        const original: PageDescriptor = { index: page.index, url: page.url, headers: page.headers };
        return this.cache.resolve(original, failedUrl, continueDownload, cancellation);
      }
      const stat = await safeFileStat(path);
      let usable: boolean = false;
      try { usable = stat !== undefined && stat.isFile() && stat.size > 0; } catch (_) { usable = false; }
      if (usable) {
        const localSource: ResolvedImageSource = { url: page.localUri, headers: page.headers, cacheKey: `local:${page.localUri}` };
        return localSource;
      }
    }
    // Never pass a stale localUri to the fallback resolver.
    const original: PageDescriptor = { index: page.index, url: page.url, headers: page.headers };
    return this.cache ? this.cache.resolve(original, failedUrl, continueDownload, cancellation) : this.resolver.resolve(original);
  }

  async downloadChapterFolder(mangaId: string, chapterFolder: string): Promise<string> {
    const mangaKey = await sha256Hex(new util.TextEncoder().encodeInto(mangaId));
    return `${mangaKey}/${chapterFolder}`;
  }

  async persist(source: ResolvedImageSource, pageKey: string, chapterFolder?: string): Promise<string> {
    const key = await sha256Hex(new util.TextEncoder().encodeInto(pageKey));
    const directory = chapterFolder ? `${this.downloadDir}/${chapterFolder}` : this.downloadDir;
    const target: string = `${directory}/${key}.img`;
    if (!isManagedDownloadPath(target, `${this.downloadDir}/`)) throw new Error('下载文件名无效');
    const sourcePath = source.url.startsWith('file://') ? source.url.substring(7) : source.url;
    const sourceSize = sourcePath ? nonEmptyFileSize(await safeFileStat(sourcePath)) : undefined;
    if (sourceSize === undefined) throw new Error('下载源文件不存在或为空');
    await safeFileMkdir(directory);
    if (nonEmptyFileSize(await safeFileStat(target)) === sourceSize) return reusePath(target);
    const staged = `${target}.copy.tmp`;
    try {
      await safeFileCopy(sourcePath, staged);
      if (nonEmptyFileSize(await safeFileStat(staged)) !== sourceSize) throw new Error('下载文件复制不完整');
      await safeFileRename(staged, target);
    } catch (error) {
      await safeFileUnlink(staged);
      throw error instanceof Error ? error : new Error(String(error));
    }
    return reusePath(target);
  }

  preload(pages: PageDescriptor[], currentIndex: number, cancellation?: RequestCancellation): void {
    this.preloader.schedule(pages, currentIndex, cancellation);
    this.preloader.cancelOutside(pages, currentIndex);
  }
}

export const imageRuntime: ImageRuntime = new ImageRuntime();

