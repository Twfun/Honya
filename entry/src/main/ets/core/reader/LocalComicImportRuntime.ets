import util from '@ohos.util';
import fs from '@ohos.file.fs';
import { BusinessError } from '@kit.BasicServicesKit';
import { libraryRuntime } from '../data/LibraryRuntime';
import { MangaSummary, PageDescriptor } from '../domain/Models';
import { manifestFilePickerRuntime } from '../extension/ManifestFilePicker';
import { LibraryRepository, localComicKey, localComicPagePath } from '../library/LibraryRepository';
import { readDocumentBytes, sha256Hex } from '../platform/DocumentFile';
import { safeFileList, safeFileMkdir, safeFileRename, safeFileUnlink, safeFileWrite } from '../platform/PlatformIo';
import { verifyLocalImageSize } from './Api26ImageCache';
import { CbzPage, MAX_CBZ_BYTES, MAX_PAGE_BYTES, MAX_PAGES, comparePageNames, imageFormat } from './CbzArchive';
import { parseComicArchive } from './DownloadedCbz';

const MAX_LOCAL_PAGE_PIXELS: number = 32_000_000;
const REPAIR_STAGE: string = '.pending/repair-page';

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
  private imageSelectionRevision: number = 0;
  private recovery?: Promise<void>;

  configure(filesDir: string): void {
    this.directory = `${filesDir}/mihon-local-comics`;
  }

  recoverInterruptedImports(): Promise<void> {
    if (!this.recovery) {
      this.recovery = this.cleanupInterruptedImports().catch(() => {
        console.warn('本地漫画导入清理未完成，将在下次启动时重试');
      });
    }
    return this.recovery;
  }

  private async cleanupInterruptedImports(): Promise<void> {
    const database = libraryRuntime.getDatabase();
    if (!database || !this.directory) return;
    const pendingDirectory = `${this.directory}/.pending`;
    await safeFileUnlink(`${this.directory}/${REPAIR_STAGE}`);
    const pending = (await safeFileList(pendingDirectory)).filter((name: string): boolean => localComicKey(name) !== undefined);
    if (pending.length === 0) return;
    let files: string[];
    try { files = await fs.listFile(this.directory); }
    catch (error) { throw error instanceof Error ? error : new Error('无法读取本地漫画目录，已保留待恢复的导入记录'); }
    for (const mangaId of pending) {
      try {
        const references = await database.localImportRecoveryReferences(mangaId, this.directory);
        let hasSharedFiles = false;
        if (references !== undefined) {
          const prefix = `${localComicKey(mangaId)}-`;
          for (const name of files) {
            if (!name.startsWith(prefix)) continue;
            const path = localComicPagePath(`${this.directory}/${name}`, this.directory, mangaId);
            if (!path) continue;
            if (references.has(path)) hasSharedFiles = true;
            else await this.unlinkImportFile(path);
          }
        }
        if (!hasSharedFiles) await this.unlinkImportFile(`${pendingDirectory}/${mangaId}`);
      } catch (_) {
        console.warn('本地漫画导入清理未完成，将在下次启动时重试');
      }
    }
  }

  private async writableRepository(): Promise<LibraryRepository> {
    await libraryRuntime.waitUntilReady();
    if (!libraryRuntime.getDatabase()) throw new Error('本地漫画数据库暂不可用，请重启应用后重试');
    await this.recoverInterruptedImports();
    return libraryRuntime.getRepository();
  }

  private async unlinkImportFile(path: string): Promise<void> {
    try { await fs.unlink(path); } catch (error) {
      if ((error as BusinessError).code !== 13900002) throw new Error('无法清理导入文件');
    }
  }

  async importArchive(): Promise<LocalComicBatchImportResult | undefined> {
    if (this.directory.length === 0) throw new Error('本地漫画存储尚未初始化');
    if (this.importing) throw new Error('已有本地漫画导入正在进行');
    this.importing = true;
    try {
      const uris = await manifestFilePickerRuntime.selectLocalComicArchive();
      if (uris.length === 0) return undefined;
      const repository = await this.writableRepository();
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
    const revision = this.imageSelectionRevision;
    try {
      const selected = await manifestFilePickerRuntime.selectLocalComicImages();
      if (revision !== this.imageSelectionRevision) return 0;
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
        if (revision !== this.imageSelectionRevision) return 0;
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
    this.imageSelectionRevision++;
    this.selectedImages = [];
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
      const repository = await this.writableRepository();
      const hashes: string[] = [];
      for (const page of pages) hashes.push(page.format + ':' + await sha256Hex(page.bytes));
      const fingerprint = await sha256Hex(new util.TextEncoder().encodeInto('images:' + hashes.join(',')));
      const existingId = await repository.findLocalComicByFingerprint(fingerprint);
      const result = existingId === undefined
        ? await this.saveImportedPages(repository, title, fingerprint, pages)
        : await this.restoreImportedComic(repository, existingId, pages);
      this.selectedImages = [];
      return { imported: result ? [result] : [], duplicates: result ? [] : [title], failures: [] };
    } catch (error) {
      return { imported: [], duplicates: [], failures: [{ title, message: error instanceof Error ? error.message : String(error) }] };
    } finally {
      this.importing = false;
    }
  }

  private async importArchiveFile(repository: LibraryRepository, uri: string, title: string, name: string): Promise<LocalComicImportResult | undefined> {
    const file = await readDocumentBytes(uri, MAX_CBZ_BYTES);
    const fingerprint = await sha256Hex(new Uint8Array(file));
    const existingId = await repository.findLocalComicByFingerprint(fingerprint);
    const archive = await parseComicArchive(file, name);
    return existingId === undefined ? this.saveImportedPages(repository, title, fingerprint, archive) :
      this.restoreImportedComic(repository, existingId, archive);
  }

  private async restoreImportedComic(repository: LibraryRepository, mangaId: string,
    archive: CbzPage[]): Promise<LocalComicImportResult | undefined> {
    const manga = (await repository.listManga()).find((item: MangaSummary): boolean => item.id === mangaId);
    const chapters = await repository.listChapters(mangaId);
    const chapter = chapters[0];
    if (!manga || chapters.length !== 1 || chapter.pageCount !== archive.length) {
      throw new Error('无法匹配已导入的漫画');
    }
    const pages = await repository.listPages(chapter.id);
    if (pages.length !== archive.length) throw new Error('无法匹配已导入的页面');
    const paths: string[] = [];
    for (let index = 0; index < archive.length; index++) {
      const path = localComicPagePath(pages[index].url, this.directory, mangaId, index);
      if (!path || !path.endsWith(`.${archive[index].format}`)) throw new Error('无法匹配已导入的页面');
      paths.push(path);
    }
    let repaired = false;
    const stage = `${this.directory}/${REPAIR_STAGE}`;
    for (let index = 0; index < archive.length; index++) {
      const page = archive[index];
      const path = paths[index];
      const existing = await readDocumentBytes(path, page.bytes.byteLength, true).catch((): undefined => undefined);
      if (existing && existing.byteLength === page.bytes.byteLength &&
        new Uint8Array(existing).every((byte: number, position: number): boolean => byte === page.bytes[position])) continue;
      await safeFileMkdir(`${this.directory}/.pending`);
      try {
        await this.writeImportedPage(stage, page, index);
        await safeFileRename(stage, path);
      } finally {
        await safeFileUnlink(stage);
      }
      repaired = true;
    }
    if (!chapter.downloaded || repaired) await repository.markChapterDownloaded(chapter.id, true);
    if (!manga.favorite) await repository.setMangaFavorite(mangaId, true);
    if (!repaired && chapter.downloaded && manga.favorite) return undefined;
    return { mangaId, title: manga.title, pageCount: pages.length };
  }

  private async writeImportedPage(path: string, page: CbzPage, index: number): Promise<void> {
    const buffer = new ArrayBuffer(page.bytes.byteLength);
    new Uint8Array(buffer).set(page.bytes);
    await safeFileWrite(path, buffer, true);
    if (await verifyLocalImageSize(path, true, MAX_LOCAL_PAGE_PIXELS) !== buffer.byteLength) {
      throw new Error(`本地漫画第 ${index + 1} 页图片无法读取，可能超过像素上限或写入不完整`);
    }
  }

  private async saveImportedPages(repository: LibraryRepository, title: string, fingerprint: string,
    archive: CbzPage[]): Promise<LocalComicImportResult | undefined> {
    const key = util.generateRandomUUID();
    const mangaId = `local-cbz-${key}`;
    const chapterId = `${mangaId}#1`;
    const pendingDirectory = `${this.directory}/.pending`;
    const marker = `${pendingDirectory}/${mangaId}`;
    const paths: string[] = [];
    const pages: PageDescriptor[] = [];
    let committing: boolean = false;
    try {
      await safeFileMkdir(pendingDirectory);
      await safeFileWrite(marker, new ArrayBuffer(0), true);
      for (const page of archive) {
        const index = pages.length;
        const path = `${this.directory}/${key}-${index}.${page.format}`;
        paths.push(path);
        await this.writeImportedPage(path, page, index);
        const localUri = `file://${path}`;
        pages.push({ index, url: localUri, localUri });
      }
      committing = true;
      await repository.runInTransaction<void>(async (writer: LibraryRepository): Promise<void> => {
        await writer.saveManga({ id: mangaId, sourceId: '', title, favorite: true, unreadCount: 1,
          coverUri: pages[0].localUri });
        await writer.saveLocalComicFingerprint(fingerprint, mangaId);
        await writer.saveChapter({ id: chapterId, mangaId, name: '第 1 话', chapterNumber: 1,
          read: false, downloaded: true, pageCount: pages.length });
        for (const page of pages) await writer.savePage(chapterId, page);
      });
      await safeFileUnlink(marker);
      return { mangaId, title, pageCount: pages.length };
    } catch (error) {
      const saved = committing ? await repository.listPages(chapterId).catch((): undefined => undefined) : [];
      if (saved !== undefined && saved.length === 0) {
        try {
          for (const path of paths) await this.unlinkImportFile(path);
          await this.unlinkImportFile(marker);
        } catch (_) { /* Keep the marker for startup recovery. */ }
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
    if (this.importing) throw new Error('已有本地漫画操作正在进行');
    const key = localComicKey(mangaId);
    if (!key) return 'missing';
    this.importing = true;
    try {
      const repository = await this.writableRepository();
      const pendingDirectory = `${directory}/.pending`;
      const marker = `${pendingDirectory}/${mangaId}`;
      await safeFileMkdir(pendingDirectory);
      await safeFileWrite(marker, new ArrayBuffer(0), true);
      const paths = await repository.removeLocalComic(mangaId, directory);
      if (paths === undefined) return 'missing';
      let partial: boolean = false;
      for (const candidate of paths) {
        const path = localComicPagePath(candidate, directory, mangaId);
        if (path === undefined) {
          partial = true;
          continue;
        }
        try { await this.unlinkImportFile(path); } catch (_) { partial = true; }
      }
      if (!partial) {
        const remaining = await fs.listFile(directory, { filter: { displayName: [`${key}-*`] } })
          .catch((): undefined => undefined);
        if (remaining && !remaining.some((name: string): boolean =>
          localComicPagePath(`${directory}/${name}`, directory, mangaId) !== undefined)) await safeFileUnlink(marker);
      }
      return partial ? 'partial' : 'removed';
    } finally {
      this.importing = false;
    }
  }

  private fileNameFromUri(uri: string): string {
    const path = uri.split(/[?#]/)[0];
    let name = path.substring(path.lastIndexOf('/') + 1);
    try { name = decodeURIComponent(name); } catch (_) { /* Preserve a malformed display name. */ }
    return name;
  }
}

export const localComicImportRuntime: LocalComicImportRuntime = new LocalComicImportRuntime();
