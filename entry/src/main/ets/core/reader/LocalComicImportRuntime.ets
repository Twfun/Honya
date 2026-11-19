import util from '@ohos.util';
import fs from '@ohos.file.fs';
import { BusinessError } from '@kit.BasicServicesKit';
import { libraryRuntime } from '../data/LibraryRuntime';
import { PageDescriptor } from '../domain/Models';
import { manifestFilePickerRuntime } from '../extension/ManifestFilePicker';
import { LibraryRepository, localComicPagePath } from '../library/LibraryRepository';
import { readDocumentBytes, sha256Hex } from '../platform/DocumentFile';
import { safeFileMkdir, safeFileUnlink, safeFileWrite } from '../platform/PlatformIo';
import { verifyLocalImageSize } from './Api26ImageCache';
import { CbzPage, MAX_CBZ_BYTES, MAX_PAGE_BYTES, MAX_PAGES, comparePageNames, imageFormat, parseCbt, parseCbz, parseEpub } from './CbzArchive';

const MAX_LOCAL_PAGE_PIXELS: number = 32_000_000;

export interface LocalComicImportResult {
  readonly mangaId: string;
  readonly title: string;
  readonly pageCount: number;
}

export interface LocalComicImportFailure {
  readonly title: string;
  readonly message: string;
}

export interface LocalComicBatchImportResult {
  readonly imported: LocalComicImportResult[];
  readonly duplicates: string[];
  readonly failures: LocalComicImportFailure[];
}

interface SelectedComicPage extends CbzPage {
  readonly uri: string;
}

class LocalComicImportRuntime {
  private directory: string = '';
  private importing: boolean = false;
  private selectedImages: SelectedComicPage[] = [];

  configure(filesDir: string): void {
    this.directory = `${filesDir}/mihon-local-comics`;
  }

  async importArchive(): Promise<LocalComicBatchImportResult | undefined> {
    if (this.directory.length === 0) throw new Error('本地漫画存储尚未初始化');
    if (this.importing) throw new Error('已有本地漫画导入正在进行');
    this.importing = true;
    try {
      const uris = await manifestFilePickerRuntime.selectLocalComicArchive();
      if (uris.length === 0) return undefined;
      await libraryRuntime.waitUntilReady();
      const repository = libraryRuntime.getRepository();
      const imported: LocalComicImportResult[] = [];
      const duplicates: string[] = [];
      const failures: LocalComicImportFailure[] = [];
      for (const uri of uris) {
        const name = this.fileNameFromUri(uri);
        const title = name.replace(/\.(?:cbz|zip|tar|cbt|epub)$/i, '').trim().slice(0, 120) || '本地漫画';
        try {
          const result = await this.importArchiveFile(repository, uri, title, name);
          if (result === undefined) duplicates.push(title);
          else imported.push(result);
        } catch (error) {
          failures.push({ title, message: error instanceof Error ? error.message : String(error) });
        }
      }
      return { imported, duplicates, failures };
    } finally {
      this.importing = false;
    }
  }

  async selectImages(): Promise<number> {
    if (this.directory.length === 0) throw new Error('本地漫画存储尚未初始化');
    if (this.importing) throw new Error('已有本地漫画导入正在进行');
    this.importing = true;
    try {
      const selected = await manifestFilePickerRuntime.selectLocalComicImages();
      const seen = new Set<string>(this.selectedImages.map((page: SelectedComicPage): string => page.uri));
      const additions: SelectedComicPage[] = [];
      let total: number = this.selectedImages.reduce(
        (sum: number, page: SelectedComicPage): number => sum + page.bytes.byteLength, 0);
      for (const uri of selected) {
        if (seen.has(uri)) continue;
        if (this.selectedImages.length + additions.length >= MAX_PAGES) throw new Error('本地漫画页数超过上限');
        const name = this.fileNameFromUri(uri);
        const format = imageFormat(name);
        if (!format) throw new Error('本地漫画包含不支持的图片');
        const bytes = new Uint8Array(await readDocumentBytes(uri, Math.min(MAX_PAGE_BYTES, MAX_CBZ_BYTES - total), true));
        if (bytes.byteLength === 0) throw new Error('本地漫画包含空图片');
        total += bytes.byteLength;
        additions.push({ name, format, bytes, uri });
        seen.add(uri);
      }
      this.selectedImages = this.selectedImages.concat(additions);
      return this.selectedImages.length;
    } finally {
      this.importing = false;
    }
  }

  cancelImages(): void {
    if (!this.importing) this.selectedImages = [];
  }

  async commitImages(): Promise<LocalComicBatchImportResult | undefined> {
    if (this.directory.length === 0) throw new Error('本地漫画存储尚未初始化');
    if (this.importing) throw new Error('已有本地漫画导入正在进行');
    if (this.selectedImages.length === 0) return undefined;
    this.importing = true;
    let title: string = '本地漫画';
    try {
      const pages: SelectedComicPage[] = this.selectedImages.slice().sort(
        (left: SelectedComicPage, right: SelectedComicPage): number =>
          comparePageNames(left.name, right.name) || comparePageNames(left.uri, right.uri));
      const parent = pages[0].uri.substring(0, pages[0].uri.lastIndexOf('/'));
      const sharedParent = parent.length > 0 && pages.every(
        (page: SelectedComicPage): boolean => page.uri.substring(0, page.uri.lastIndexOf('/')) === parent);
      title = (sharedParent ? this.fileNameFromUri(parent) : pages[0].name.replace(/\.[^.]+$/, ''))
        .trim().slice(0, 120) || '本地漫画';
      const hashes: string[] = [];
      for (const page of pages) hashes.push(page.format + ':' + await sha256Hex(page.bytes));
      const fingerprint = await sha256Hex(new util.TextEncoder().encodeInto('images:' + hashes.join(',')));
      await libraryRuntime.waitUntilReady();
      const repository = libraryRuntime.getRepository();
      const result = await repository.findLocalComicByFingerprint(fingerprint) === undefined
        ? await this.saveImportedPages(repository, title, fingerprint, pages, MAX_LOCAL_PAGE_PIXELS) : undefined;
      return { imported: result ? [result] : [], duplicates: result ? [] : [title], failures: [] };
    } catch (error) {
      return { imported: [], duplicates: [], failures: [{ title, message: error instanceof Error ? error.message : String(error) }] };
    } finally {
      this.selectedImages = [];
      this.importing = false;
    }
  }

  private async importArchiveFile(repository: LibraryRepository, uri: string, title: string, name: string): Promise<LocalComicImportResult | undefined> {
    const bytes = new Uint8Array(await readDocumentBytes(uri, MAX_CBZ_BYTES));
    const fingerprint = await sha256Hex(bytes);
    if (await repository.findLocalComicByFingerprint(fingerprint) !== undefined) return undefined;
    const epub = /\.epub$/i.test(name);
    const archive = epub ? parseEpub(bytes) :
      /\.(?:tar|cbt)$/i.test(name) ? parseCbt(bytes) : parseCbz(bytes);
    return this.saveImportedPages(repository, title, fingerprint, archive, epub ? MAX_LOCAL_PAGE_PIXELS : undefined);
  }

  private async saveImportedPages(repository: LibraryRepository, title: string, fingerprint: string,
    archive: CbzPage[], maxPixels?: number): Promise<LocalComicImportResult | undefined> {
    const key = util.generateRandomUUID();
    const mangaId = `local-cbz-${key}`;
    const chapterId = `${mangaId}#1`;
    const paths: string[] = [];
    const pages: PageDescriptor[] = [];
    let committing: boolean = false;
    try {
      await safeFileMkdir(this.directory);
      for (const page of archive) {
        const index = pages.length;
        const path = `${this.directory}/${key}-${index}.${page.format}`;
        paths.push(path);
        const buffer = new ArrayBuffer(page.bytes.byteLength);
        new Uint8Array(buffer).set(page.bytes);
        await safeFileWrite(path, buffer);
        if (await verifyLocalImageSize(path, true, maxPixels) !== buffer.byteLength) throw new Error(`本地漫画第 ${index + 1} 页图片无效或写入不完整`);
        const localUri = `file://${path}`;
        pages.push({ index, url: localUri, localUri });
      }
      committing = true;
      await repository.runInTransaction<void>(async (): Promise<void> => {
        await repository.saveManga({ id: mangaId, sourceId: '', title, favorite: true, unreadCount: 1,
          coverUri: pages[0].localUri });
        await repository.saveLocalComicFingerprint(fingerprint, mangaId);
        await repository.saveChapter({ id: chapterId, mangaId, name: '第 1 话', chapterNumber: 1,
          read: false, downloaded: true, pageCount: pages.length });
        for (const page of pages) await repository.savePage(chapterId, page);
      });
      return { mangaId, title, pageCount: pages.length };
    } catch (error) {
      const saved = committing ? await repository.listPages(chapterId).catch((): undefined => undefined) : [];
      if (saved !== undefined && saved.length === 0) {
        for (const path of paths) await safeFileUnlink(path);
      }
      if (committing) {
        const winner = await repository.findLocalComicByFingerprint(fingerprint).catch((): undefined => undefined);
        if (winner !== undefined && winner !== mangaId) return undefined;
      }
      throw error instanceof Error ? error : new Error(String(error));
    }
  }

  async removeImportedComic(mangaId: string): Promise<'removed' | 'missing' | 'partial'> {
    const directory = this.directory;
    if (directory.length === 0) throw new Error('本地漫画存储尚未初始化');
    await libraryRuntime.waitUntilReady();
    const paths = await libraryRuntime.getRepository().removeLocalComic(mangaId, directory);
    if (paths === undefined) return 'missing';
    let partial: boolean = false;
    for (const candidate of paths) {
      const path = localComicPagePath(candidate, directory, mangaId);
      if (path === undefined) {
        partial = true;
        continue;
      }
      try {
        await fs.unlink(path);
      } catch (error) {
        if ((error as BusinessError).code !== 13900002) partial = true;
      }
    }
    return partial ? 'partial' : 'removed';
  }

  private fileNameFromUri(uri: string): string {
    const path = uri.split(/[?#]/)[0];
    let name = path.substring(path.lastIndexOf('/') + 1);
    try { name = decodeURIComponent(name); } catch (_) { /* Preserve a malformed display name. */ }
    return name;
  }
}

export const localComicImportRuntime: LocalComicImportRuntime = new LocalComicImportRuntime();
