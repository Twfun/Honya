/**
 * Pure merge/restore logic for Mihon protobuf backups. No @ohos.* imports so the
 * Node harness can execute this file verbatim.
 */

import { MihonBackup, BackupManga, BackupChapter, BackupHistory, BackupCategory, BackupTracking, DecodeDiagnostics, BackupSource, longToSafeNumber } from './BackupCodec';
import { deriveSortMeta, mergeSortMeta } from './MangaSortMeta';
import { LibraryRepository, nextCategoryId } from '../library/LibraryRepository';
import { LibraryCategory, MangaSortMeta, MangaBackupDetails, MangaSummary, ChapterSummary, ReaderProgress, RestoreEntry,
  RestoreSession, readerModeFromViewerFlag } from '../domain/Models';
import { SourceCatalog, SourceCatalogEntry } from '../source/SourceCatalog';

export interface BackupPreview {
  mangaCount: number;
  chapterCount: number;
  historyCount: number;
  categoryCount: number;
  sourceCount: number;
  duplicateMangaIds: string[];
  missingSourceIds: string[];
  trackingCount: number;
  extensionStoreCount: number;
  warnings: string[];
  diagnosticsLine: string;
}

export interface RestoreReport {
  mangaAdded: number;
  mangaMerged: number;
  chaptersAdded: number;
  chaptersMergedRead: number;
  progressRestored: number;
  progressConflicts: number;
  categoriesAdded: number;
  categoriesMerged: number;
  mangaCategorized: number;
  /** Manga rows that gained library-sort metadata (design §95). */
  sortMetaPopulated: number;
  errors: string[];
}

/**
 * Everything needed to make an import resumable (design §10.2 分批事务写入 +
 * 失败恢复). `sessionId` is the backup file's SHA-256 so re-picking the same
 * file continues the same session instead of starting over.
 */
export interface RestoreOptions {
  readonly sessionId: string;
  readonly fileName: string;
  readonly stagedPath: string;
  /** Manga per commit; 0 or less means one manga per transaction. */
  readonly batchSize?: number;
  readonly onProgress?: (done: number, total: number) => void;
}

function mangaIdOf(manga: BackupManga): string {
  return `${manga.source}:${manga.url}`;
}

function backupViewerFlags(manga: BackupManga): number {
  const flags: number = manga.viewerFlags ?? manga.viewer;
  return Number.isInteger(flags) && flags >= 0 && flags <= 2147483647 ? flags : 0;
}

function chapterIdOf(mangaId: string, chapterUrl: string): string {
  return `${mangaId}#${chapterUrl}`;
}

function formatKb(bytes: number): string {
  return `${(bytes / 1024).toFixed(1)} KB`;
}

function hasText(value: string | undefined): boolean {
  return value !== undefined && value.length > 0;
}

export class BackupRestoreRuntime {
  private readonly repository: LibraryRepository;
  private readonly catalog: SourceCatalog | undefined;

  constructor(repository: LibraryRepository, catalog?: SourceCatalog) {
    this.repository = repository;
    this.catalog = catalog;
  }

  async buildPreview(backup: MihonBackup, diagnostics: DecodeDiagnostics): Promise<BackupPreview> {
    const existing: MangaSummary[] = await this.repository.listManga();
    const existingIds: Map<string, boolean> = new Map<string, boolean>();
    for (let i: number = 0; i < existing.length; i++) {
      existingIds.set(existing[i].id, true);
    }

    const declaredSources: Map<string, boolean> = new Map<string, boolean>();
    for (let i: number = 0; i < backup.sources.length; i++) {
      const source: BackupSource = backup.sources[i];
      declaredSources.set(source.sourceId, true);
    }

    // Sources this device cannot open the backup with. Two distinct causes, both
    // reported here because the preview must answer "what will not resolve?":
    //   1. the backup DECLARES a source that is not installed locally — upstream
    //      semantics (BackupFileValidator: backupSources.filterKeys { not installed });
    //   2. a manga REFERENCES a source the backup never declared at all, so there is
    //      nothing to map it by; this is a structural defect in the file.
    // Manga from either cause are still restored whole (design §10.2 step 5) and can
    // later be mapped by hand, so this is a warning list, never a rejection.
    const installedSources: Map<string, boolean> = new Map<string, boolean>();
    if (this.catalog !== undefined) {
      const entries: SourceCatalogEntry[] = await this.catalog.list();
      for (let i: number = 0; i < entries.length; i++) {
        installedSources.set(entries[i].sourceId, true);
      }
    }

    let chapterCount: number = 0;
    let historyCount: number = 0;
    let trackingCount: number = 0;
    let unsupportedViewerCount: number = 0;
    let orientationCount: number = 0;
    let emptyUrlCount: number = 0;
    const duplicateMangaIds: string[] = [];
    const duplicateSeen: Map<string, boolean> = new Map<string, boolean>();
    const missingSourceIds: string[] = [];
    const missingSeen: Map<string, boolean> = new Map<string, boolean>();

    for (let i: number = 0; i < backup.manga.length; i++) {
      const manga: BackupManga = backup.manga[i];
      chapterCount += manga.chapters.length;
      historyCount += manga.history.length;
      trackingCount += manga.tracking.length;
      if (manga.url.length === 0) emptyUrlCount++;
      // A manga referencing a source the file never declared: nothing to map by.
      if (!declaredSources.has(manga.source) && !missingSeen.has(manga.source)) {
        missingSeen.set(manga.source, true);
        missingSourceIds.push(manga.source);
      }
      if (manga.url.length === 0) continue;
      const viewerFlags: number = backupViewerFlags(manga);
      if ((viewerFlags & 7) > 5) unsupportedViewerCount++;
      if ((viewerFlags & 0x38) !== 0) orientationCount++;
      const mangaId: string = mangaIdOf(manga);
      if (existingIds.has(mangaId) && !duplicateSeen.has(mangaId)) {
        duplicateSeen.set(mangaId, true);
        duplicateMangaIds.push(mangaId);
      }
    }

    // Upstream parity: every source the backup DECLARES but this device has not
    // installed is a missing source, even if no manga of the backup uses it yet.
    for (let i: number = 0; i < backup.sources.length; i++) {
      const declaredId: string = backup.sources[i].sourceId;
      if (installedSources.has(declaredId) || missingSeen.has(declaredId)) continue;
      missingSeen.set(declaredId, true);
      missingSourceIds.push(declaredId);
    }
    missingSourceIds.sort();

    const warnings: string[] = [];
    for (let i: number = 0; i < backup.warnings.length; i++) warnings.push(backup.warnings[i]);
    if (trackingCount > 0) warnings.push('进度记录仅保存在本机备份数据中，不恢复账号登录或远端同步');
    if (backup.extensionStores.length > 0 &&
      !warnings.includes(`备份含 ${backup.extensionStores.length} 个扩展仓库地址，未自动执行或安装`)) {
      warnings.push(`扩展仓库不会自动执行或安装：本次跳过 ${backup.extensionStores.length} 个仓库地址`);
    }
    if (unsupportedViewerCount > 0) warnings.push(`有 ${unsupportedViewerCount} 部漫画的阅读模式不受支持，将使用本机设置`);
    if (orientationCount > 0) warnings.push(`有 ${orientationCount} 部漫画含屏幕方向设置，屏幕方向不从备份导入`);
    if (backup.categories.length > 0) {
      warnings.push(`含 ${backup.categories.length} 个分类：按名称合并到本机（重复导入不产生重复分类），漫画分类取并集并保留本机手工归类`);
    }
    if (emptyUrlCount > 0) {
      warnings.push(`有 ${emptyUrlCount} 部漫画缺少 url，导入时将跳过`);
    }

    const compression: string = diagnostics.wasGzip ? 'gzip 压缩' : '未压缩';
    const diagnosticsLine: string = `${compression} · 文件 ${formatKb(diagnostics.fileBytes)} · 解压 ${formatKb(diagnostics.decompressedBytes)} · protobuf ${formatKb(diagnostics.protobufBytes)}`;

    const preview: BackupPreview = {
      mangaCount: backup.manga.length,
      chapterCount: chapterCount,
      historyCount: historyCount,
      categoryCount: backup.categories.length,
      sourceCount: backup.sources.length,
      duplicateMangaIds: duplicateMangaIds,
      missingSourceIds: missingSourceIds,
      trackingCount: trackingCount,
      extensionStoreCount: backup.extensionStores.length,
      warnings: warnings,
      diagnosticsLine: diagnosticsLine
    };
    return preview;
  }

  /**
   * Import the backup in batches, each batch in its own transaction, recording a
   * per-manga journal entry after each commit. Re-running with the same
   * `options.sessionId` resumes: manga already journaled as ok are skipped, so a
   * killed import neither duplicates work nor loses committed rows.
   *
   * Design §10.2 step 4 (分批事务写入 / 成功报告 / 失败恢复) and §14 故障恢复
   * ("写入中杀进程"). Categories are restored once, outside the batches, because
   * manga→category links need them to already exist.
   */
  async restore(backup: MihonBackup, options?: RestoreOptions): Promise<RestoreReport> {
    const report: RestoreReport = {
      mangaAdded: 0,
      mangaMerged: 0,
      chaptersAdded: 0,
      chaptersMergedRead: 0,
      progressRestored: 0,
      progressConflicts: 0,
      categoriesAdded: 0,
      categoriesMerged: 0,
      mangaCategorized: 0,
      sortMetaPopulated: 0,
      errors: []
    };
    const batchSize: number = options !== undefined && (options.batchSize ?? 0) > 0 ? (options.batchSize as number) : 1;
    const session: RestoreSession | undefined = options !== undefined
      ? await this.beginSession(backup, options)
      : undefined;
    // Manga already committed by a previous, interrupted run.
    const alreadyDone: Map<string, boolean> = new Map<string, boolean>();
    if (session) {
      const entries: RestoreEntry[] = await this.repository.listRestoreEntries(session.id);
      for (let i: number = 0; i < entries.length; i++) {
        if (entries[i].ok) alreadyDone.set(entries[i].mangaId, true);
      }
    }

    // Categories are restored FIRST (upstream BackupRestorer joins the category
    // job before manga), then manga rows, then the manga→category links.
    const categoriesById: Map<string, LibraryCategory> = await this.restoreCategories(backup, report);
    // Kept live across batches: each saved manga is folded back in so a later
    // batch sees the merge target even though it committed separately.
    const library: Map<string, MangaSummary> = await this.loadKnownManga();
    // Sort metadata is loaded once and kept live too, so a re-import / resume
    // merges with values committed by earlier batches (take the newer value).
    const sortMetaById: Map<string, MangaSortMeta> = await this.repository.listMangaSortMeta();

    const pending: BackupManga[] = [];
    for (let i: number = 0; i < backup.manga.length; i++) {
      const manga: BackupManga = backup.manga[i];
      if (manga.url.length === 0) {
        report.errors.push(`警告：跳过 url 为空的漫画（来源 ${manga.source}）`);
        continue;
      }
      if (alreadyDone.has(mangaIdOf(manga))) continue;
      pending.push(manga);
    }

    let done: number = alreadyDone.size;
    const total: number = backup.manga.length;
    for (let start: number = 0; start < pending.length; start += batchSize) {
      const batch: BackupManga[] = pending.slice(start, start + batchSize);
      // Counter snapshot: a rolled-back batch must not leave its counts in the
      // report, otherwise the user sees manga that were never persisted.
      const snapshot: RestoreReport = this.copyReport(report);
      const errorCountBefore: number = report.errors.length;
      const knownBefore: Map<string, MangaSummary> = this.copyKnownManga(library);
      const metaBefore: Map<string, MangaSortMeta> = this.copySortMeta(sortMetaById);
      try {
        // One transaction per batch: a failure inside it rolls the whole batch
        // back, so the journal never claims a manga whose rows were undone.
        await this.repository.runInTransaction<number>(async (): Promise<number> => {
          for (let i: number = 0; i < batch.length; i++) {
            const manga: BackupManga = batch[i];
            const mangaId: string = mangaIdOf(manga);
            await this.restoreManga(manga, mangaId, report, library);
            await this.restoreSortMeta(manga, mangaId, sortMetaById, report);
            await this.restoreCategoryLinks(manga, mangaId, categoriesById, report);
          }
          return batch.length;
        });
        for (let i: number = 0; i < batch.length; i++) {
          const manga: BackupManga = batch[i];
          await this.recordEntry(session, mangaIdOf(manga), true, '');
        }
        done += batch.length;
      } catch (error) {
        const message: string = error instanceof Error ? error.message : String(error);
        this.applyReport(report, snapshot);
        report.errors.length = errorCountBefore;
        // The DB rolled back, so the in-memory merge view must roll back too —
        // otherwise a later batch would think the failed manga is on the shelf.
        this.restoreKnownManga(library, knownBefore);
        this.restoreSortMetaView(sortMetaById, metaBefore);
        for (let i: number = 0; i < batch.length; i++) {
          const manga: BackupManga = batch[i];
          const mangaId: string = mangaIdOf(manga);
          report.errors.push(`${mangaId}: ${message}`);
          await this.recordEntry(session, mangaId, false, message);
        }
      }
      if (options && options.onProgress) options.onProgress(done, total);
    }

    if (session) {
      await this.finishSession(session, done, report.errors.length);
    }
    return report;
  }

  /** Counter snapshot used to undo the report side of a rolled-back batch. */
  private copyReport(report: RestoreReport): RestoreReport {
    const copy: RestoreReport = {
      mangaAdded: report.mangaAdded,
      mangaMerged: report.mangaMerged,
      chaptersAdded: report.chaptersAdded,
      chaptersMergedRead: report.chaptersMergedRead,
      progressRestored: report.progressRestored,
      progressConflicts: report.progressConflicts,
      categoriesAdded: report.categoriesAdded,
      categoriesMerged: report.categoriesMerged,
      mangaCategorized: report.mangaCategorized,
      sortMetaPopulated: report.sortMetaPopulated,
      errors: []
    };
    return copy;
  }

  private applyReport(target: RestoreReport, source: RestoreReport): void {
    target.mangaAdded = source.mangaAdded;
    target.mangaMerged = source.mangaMerged;
    target.chaptersAdded = source.chaptersAdded;
    target.chaptersMergedRead = source.chaptersMergedRead;
    target.progressRestored = source.progressRestored;
    target.progressConflicts = source.progressConflicts;
    target.categoriesAdded = source.categoriesAdded;
    target.categoriesMerged = source.categoriesMerged;
    target.mangaCategorized = source.mangaCategorized;
    target.sortMetaPopulated = source.sortMetaPopulated;
  }

  private async beginSession(backup: MihonBackup, options: RestoreOptions): Promise<RestoreSession> {    const existing: RestoreSession | undefined = await this.repository.getRestoreSession(options.sessionId);
    const now: number = Date.now();
    const session: RestoreSession = {
      id: options.sessionId,
      fileName: options.fileName,
      stagedPath: options.stagedPath,
      totalManga: backup.manga.length,
      doneManga: existing ? existing.doneManga : 0,
      failedManga: existing ? existing.failedManga : 0,
      state: 'running',
      createdAt: existing ? existing.createdAt : now,
      updatedAt: now
    };
    await this.repository.saveRestoreSession(session);
    return session;
  }

  private async recordEntry(session: RestoreSession | undefined, mangaId: string, ok: boolean, message: string): Promise<void> {
    if (!session) return;
    const entry: RestoreEntry = { sessionId: session.id, mangaId: mangaId, ok: ok, message: message };
    await this.repository.saveRestoreEntry(entry);
  }

  private async finishSession(session: RestoreSession, done: number, failed: number): Promise<void> {
    const finished: RestoreSession = {
      id: session.id,
      fileName: session.fileName,
      stagedPath: session.stagedPath,
      totalManga: session.totalManga,
      doneManga: done,
      failedManga: failed,
      state: 'completed',
      createdAt: session.createdAt,
      updatedAt: Date.now()
    };
    await this.repository.saveRestoreSession(finished);
  }

  /** Mark an interrupted session abandoned and drop its journal rows. */
  async abandonSession(sessionId: string): Promise<void> {
    await this.repository.clearRestoreSession(sessionId);
  }

  /** Resume metadata for the UI: an unfinished session, if any. */
  async findResumableSession(sessionId: string): Promise<RestoreSession | undefined> {
    const session: RestoreSession | undefined = await this.repository.getRestoreSession(sessionId);
    if (!session || session.state === 'completed') return undefined;
    return session;
  }

  /**
   * Persist backup categories, matching existing local categories BY NAME (the
   * upstream CategoriesRestorer behaviour). backup.order is kept verbatim as a
   * decimal string because it is a Kotlin Long; it is the key used by
   * BackupManga.categories (which stores orders, not ids).
   */
  private async restoreCategories(backup: MihonBackup, report: RestoreReport): Promise<Map<string, LibraryCategory>> {
    const byBackupOrder: Map<string, LibraryCategory> = new Map<string, LibraryCategory>();
    const existing: LibraryCategory[] = await this.repository.listCategories();
    const byName: Map<string, LibraryCategory> = new Map<string, LibraryCategory>();
    const taken: string[] = [];
    let maxSort: number = -1;
    for (let i: number = 0; i < existing.length; i++) {
      byName.set(existing[i].name, existing[i]);
      taken.push(existing[i].id);
      if (existing[i].sortOrder > maxSort) maxSort = existing[i].sortOrder;
    }
    const sorted: BackupCategory[] = backup.categories.slice();
    sorted.sort((a: BackupCategory, b: BackupCategory): number => longToSafeNumber(a.order) - longToSafeNumber(b.order));
    for (let i: number = 0; i < sorted.length; i++) {
      const source: BackupCategory = sorted[i];
      let local: LibraryCategory | undefined = byName.get(source.name);
      if (local) {
        // Refresh the backup order linkage, but never change the stable local id
        // or the user's display order.
        const merged: LibraryCategory = {
          id: local.id,
          name: local.name,
          sortOrder: local.sortOrder,
          backupOrder: source.order,
          flags: source.flags
        };
        await this.repository.saveCategory(merged);
        local = merged;
        report.categoriesMerged++;
      } else {
        maxSort++;
        const created: LibraryCategory = {
          id: nextCategoryId(taken),
          name: source.name,
          sortOrder: maxSort,
          backupOrder: source.order,
          flags: source.flags
        };
        taken.push(created.id);
        await this.repository.saveCategory(created);
        local = created;
        byName.set(created.name, created);
        report.categoriesAdded++;
      }
      byBackupOrder.set(source.order, local);
    }
    return byBackupOrder;
  }

  /**
   * BackupManga.categories holds category ORDERS. Merge them into the manga's
   * local category ids (union with any local manual categorisation), never
   * deleting local assignments.
   */
  private async restoreCategoryLinks(manga: BackupManga, mangaId: string,
    categoriesById: Map<string, LibraryCategory>, report: RestoreReport): Promise<void> {
    if (manga.categories.length === 0) return;
    const merged: string[] = await this.repository.listMangaCategoryIds(mangaId);
    for (let i: number = 0; i < manga.categories.length; i++) {
      const category: LibraryCategory | undefined = categoriesById.get(manga.categories[i]);
      if (category && merged.indexOf(category.id) < 0) merged.push(category.id);
    }
    if (merged.length > 0) {
      await this.repository.setMangaCategories(mangaId, merged);
      report.mangaCategorized++;
    }
  }

  private async loadKnownManga(): Promise<Map<string, MangaSummary>> {
    const rows: MangaSummary[] = await this.repository.listManga();
    const known: Map<string, MangaSummary> = new Map<string, MangaSummary>();
    for (let i: number = 0; i < rows.length; i++) known.set(rows[i].id, rows[i]);
    return known;
  }

  private copyKnownManga(source: Map<string, MangaSummary>): Map<string, MangaSummary> {
    const copy: Map<string, MangaSummary> = new Map<string, MangaSummary>();
    source.forEach((value: MangaSummary, key: string): void => {
      copy.set(key, value);
    });
    return copy;
  }

  private restoreKnownManga(target: Map<string, MangaSummary>, snapshot: Map<string, MangaSummary>): void {
    target.clear();
    snapshot.forEach((value: MangaSummary, key: string): void => {
      target.set(key, value);
    });
  }

  private copySortMeta(source: Map<string, MangaSortMeta>): Map<string, MangaSortMeta> {
    const copy: Map<string, MangaSortMeta> = new Map<string, MangaSortMeta>();
    source.forEach((value: MangaSortMeta, key: string): void => { copy.set(key, value); });
    return copy;
  }

  private restoreSortMetaView(target: Map<string, MangaSortMeta>, snapshot: Map<string, MangaSortMeta>): void {
    target.clear();
    snapshot.forEach((value: MangaSortMeta, key: string): void => { target.set(key, value); });
  }

  /**
   * Persist one manga's library-sort metadata inside the current batch
   * transaction. `deriveSortMeta` clamps every Kotlin Long through
   * `longToSafeNumber`; `mergeSortMeta` keeps the newer/larger value so a
   * re-import of an older backup cannot shrink what we already have.
   */
  private async restoreSortMeta(manga: BackupManga, mangaId: string,
    view: Map<string, MangaSortMeta>, report: RestoreReport): Promise<void> {
    const derived: MangaSortMeta = deriveSortMeta(manga);
    const merged: MangaSortMeta = mergeSortMeta(view.get(mangaId), derived);
    await this.repository.saveMangaSortMeta(mangaId, merged);
    view.set(mangaId, merged);
    report.sortMetaPopulated++;
  }

  private async restoreManga(manga: BackupManga, mangaId: string, report: RestoreReport,
    library: Map<string, MangaSummary>): Promise<void> {
    const current: MangaSummary | undefined = library.get(mangaId);

    const details = current?.backupDetails;
    const tracks: Map<number, BackupTracking> = new Map<number, BackupTracking>();
    for (const track of details?.tracking ?? []) tracks.set(track.syncId, track);
    for (const track of manga.tracking) {
      if (!tracks.has(track.syncId)) tracks.set(track.syncId, track);
    }
    const backupDetails: MangaBackupDetails = {
      tracking: tracks.size > 0 ? Array.from(tracks.values()) : undefined,
      notes: details?.notes ?? (manga.notes.length > 0 ? manga.notes : undefined),
      artist: hasText(details?.artist) ? details?.artist : manga.artist,
      author: hasText(details?.author) ? details?.author : manga.author,
      description: hasText(details?.description) ? details?.description : manga.description,
      genre: details && details.genre.length > 0 ? details.genre : manga.genre,
      status: details && details.status !== 0 ? details.status : manga.status
    };
    if (current) {
      let coverUri: string | undefined = current.coverUri;
      if (!hasText(coverUri) && hasText(manga.thumbnailUrl)) {
        coverUri = manga.thumbnailUrl;
      }
      const merged: MangaSummary = {
        id: mangaId,
        backupDetails,
        sourceId: current.sourceId,
        title: current.title.length > 0 ? current.title : manga.title,
        coverUri: coverUri,
        favorite: current.favorite || manga.favorite,
        unreadCount: current.unreadCount
      };
      await this.repository.saveManga(merged);
      library.set(mangaId, merged);
      report.mangaMerged++;
    } else {
      let coverUri: string | undefined = undefined;
      if (hasText(manga.thumbnailUrl)) coverUri = manga.thumbnailUrl;
      const created: MangaSummary = {
        id: mangaId,
        backupDetails,
        sourceId: manga.source,
        title: manga.title,
        coverUri: coverUri,
        favorite: manga.favorite,
        unreadCount: 0
      };
      await this.repository.saveManga(created);
      library.set(mangaId, created);
      report.mangaAdded++;
    }

    if (Number.isInteger(manga.chapterFlags) && manga.chapterFlags > 0 && manga.chapterFlags <= 2147483647) {
      await this.repository.saveChapterFlagsIfMissing(mangaId, String(manga.chapterFlags));
    }
    const readerMode = readerModeFromViewerFlag(backupViewerFlags(manga) & 7);
    if (readerMode) await this.repository.saveMangaReaderSettingsIfMissing(mangaId, readerMode);
    if (manga.excludedScanlators.length > 0) {
      await this.repository.mergeExcludedScanlators(mangaId, manga.excludedScanlators);
    }

    const stored: ChapterSummary[] = await this.repository.listChapters(mangaId);
    const known: Map<string, ChapterSummary> = new Map<string, ChapterSummary>();
    for (let i: number = 0; i < stored.length; i++) known.set(stored[i].id, stored[i]);
    const chaptersByUrl: Map<string, BackupChapter> = new Map<string, BackupChapter>();
    for (let i: number = 0; i < manga.chapters.length; i++) chaptersByUrl.set(manga.chapters[i].url, manga.chapters[i]);

    for (let i: number = 0; i < manga.chapters.length; i++) {
      const chapter: BackupChapter = manga.chapters[i];
      const chapterId: string = chapterIdOf(mangaId, chapter.url);
      const previous: ChapterSummary | undefined = known.get(chapterId);
      const dateFetch = chapter.dateFetch === '0' ? undefined : chapter.dateFetch;
      const dateUpload = chapter.dateUpload === '0' ? undefined : chapter.dateUpload;
      const scanlator = hasText(chapter.scanlator) ? chapter.scanlator : undefined;
      if (previous) {
        const mergedChapter: ChapterSummary = {
          id: chapterId,
          mangaId: mangaId,
          name: previous.name.length > 0 ? previous.name : chapter.name,
          chapterNumber: chapter.chapterNumber,
          read: previous.read || chapter.read,
          bookmark: previous.bookmark === true || chapter.bookmark,
          downloaded: previous.downloaded,
          pageCount: previous.pageCount,
          dateFetch: previous.dateFetch && previous.dateFetch !== '0' ? previous.dateFetch : dateFetch,
          dateUpload: previous.dateUpload && previous.dateUpload !== '0' ? previous.dateUpload : dateUpload,
          scanlator: hasText(previous.scanlator) ? previous.scanlator : scanlator
        };
        await this.repository.saveChapter(mergedChapter);
        known.set(chapterId, mergedChapter);
        report.chaptersMergedRead++;
      } else {
        const createdChapter: ChapterSummary = {
          id: chapterId,
          mangaId: mangaId,
          name: chapter.name,
          chapterNumber: chapter.chapterNumber,
          read: chapter.read,
          bookmark: chapter.bookmark,
          downloaded: false,
          pageCount: 0,
          dateFetch,
          dateUpload,
          scanlator
        };
        await this.repository.saveChapter(createdChapter);
        known.set(chapterId, createdChapter);
        report.chaptersAdded++;
      }
    }

    const persisted: ChapterSummary[] = await this.repository.listChapters(mangaId);
    const available: Map<string, boolean> = new Map<string, boolean>();
    for (let i: number = 0; i < persisted.length; i++) available.set(persisted[i].id, true);
    for (let i: number = 0; i < manga.chapters.length; i++) {
      available.set(chapterIdOf(mangaId, manga.chapters[i].url), true);
    }

    await this.restoreHistory(manga, mangaId, chaptersByUrl, available, report);
  }

  private async restoreHistory(manga: BackupManga, mangaId: string, chaptersByUrl: Map<string, BackupChapter>, available: Map<string, boolean>, report: RestoreReport): Promise<void> {
    if (manga.history.length === 0) return;
    let latest: ReaderProgress | undefined;
    for (let i: number = 0; i < manga.history.length; i++) {
      const history: BackupHistory = manga.history[i];
      const chapterId: string = chapterIdOf(mangaId, history.url);
      if (!available.has(chapterId)) continue;

      const backupLastRead: number = longToSafeNumber(history.lastRead);
      if (backupLastRead <= 0 || !Number.isFinite(backupLastRead)) {
        report.progressConflicts++;
        report.errors.push(`警告：${chapterId} 缺少有效时间戳，保留本机进度`);
        continue;
      }

      let pageIndex: number = 0;
      const sourceChapter: BackupChapter | undefined = chaptersByUrl.get(history.url);
      if (sourceChapter) pageIndex = longToSafeNumber(sourceChapter.lastPageRead);
      if (!Number.isFinite(pageIndex) || pageIndex < 0) pageIndex = 0;

      const local = await this.repository.getChapterHistoryPosition(mangaId, chapterId);
      let readAt = backupLastRead;
      if (local && local.readAt >= backupLastRead) {
        readAt = local.readAt;
        pageIndex = local.pageIndex;
      } else {
        await this.repository.recordHistory(mangaId, chapterId, pageIndex, backupLastRead);
      }
      if (latest === undefined || readAt >= latest.updatedAt) {
        latest = { mangaId, chapterId, pageIndex, scrollRatio: 0, updatedAt: readAt };
      }
    }
    if (latest === undefined) return;
    const existingProgress = await this.repository.getProgress(mangaId);
    if (existingProgress && (existingProgress.updatedAt > latest.updatedAt ||
      (existingProgress.updatedAt === latest.updatedAt && existingProgress.chapterId === latest.chapterId))) {
      report.progressConflicts++;
      return;
    }
    await this.repository.saveProgress(latest);
    report.progressRestored++;
  }
}
