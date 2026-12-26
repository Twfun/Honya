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

interface RestoreMangaRow {
  readonly manga: BackupManga;
  readonly mangaId: string;
  readonly key: string;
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

function backupChapterSourceOrder(chapter: BackupChapter): number | undefined {
  const value = chapter.sourceOrder === undefined ? -1 : longToSafeNumber(chapter.sourceOrder, -1);
  return Number.isSafeInteger(value) && value >= 0 ? value : undefined;
}

function omittedZeroChapter(chapters: BackupChapter[]): BackupChapter | undefined {
  if (chapters.length < 2) return undefined;
  let omitted: BackupChapter | undefined;
  for (const chapter of chapters) {
    if (chapter.sourceOrder === undefined) {
      if (omitted !== undefined) return undefined;
      omitted = chapter;
    } else if ((backupChapterSourceOrder(chapter) ?? 0) === 0) {
      return undefined;
    }
  }
  return omitted;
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
    const missingHistoryCount = await this.countHistoryWithoutChapters(backup, existingIds);
    if (missingHistoryCount > 0) {
      warnings.push(`${missingHistoryCount} 条阅读历史缺少对应章节，本次导入将跳过`);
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

  private async countHistoryWithoutChapters(backup: MihonBackup, existingIds: Map<string, boolean>): Promise<number> {
    const missingByManga: Map<string, Set<string>> = new Map<string, Set<string>>();
    for (const manga of backup.manga) {
      if (manga.url.length === 0 || manga.history.length === 0) continue;
      const mangaId = mangaIdOf(manga);
      const missing = missingByManga.get(mangaId) ?? new Set<string>();
      for (const history of manga.history) missing.add(chapterIdOf(mangaId, history.url));
      missingByManga.set(mangaId, missing);
    }

    let count = 0;
    const checkedLocal: Set<string> = new Set<string>();
    for (const manga of backup.manga) {
      if (manga.url.length === 0) continue;
      const mangaId = mangaIdOf(manga);
      const missing = missingByManga.get(mangaId);
      if (missing === undefined || missing.size === 0) continue;
      for (const chapter of manga.chapters) missing.delete(chapterIdOf(mangaId, chapter.url));
      if (manga.history.some((history: BackupHistory): boolean => missing.has(chapterIdOf(mangaId, history.url))) &&
        existingIds.has(mangaId) && !checkedLocal.has(mangaId)) {
        const local = await this.repository.listChapters(mangaId);
        for (const chapter of local) missing.delete(chapter.id);
        checkedLocal.add(mangaId);
      }
      for (const history of manga.history) {
        if (missing.has(chapterIdOf(mangaId, history.url))) count++;
      }
    }
    return count;
  }

  /**
   * Import the backup in batches, committing the manga and their journal entries
   * in one transaction. Re-running with the same
   * `options.sessionId` resumes: backup rows already journaled as ok are skipped, so a
   * killed import neither duplicates work nor loses committed rows.
   *
   * Design §10.2 step 4 (分批事务写入 / 成功报告 / 失败恢复) and §14 故障恢复
   * ("写入中杀进程"). Categories are restored in their own transaction before
   * the manga batches, because manga→category links need them to already exist.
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
    // Backup rows already committed by a previous, interrupted run.
    const alreadyDone: Map<string, boolean> = new Map<string, boolean>();
    const failedBefore: Set<string> = new Set<string>();
    if (session) {
      const entries: RestoreEntry[] = await this.repository.listRestoreEntries(session.id);
      for (let i: number = 0; i < entries.length; i++) {
        if (entries[i].ok) alreadyDone.set(entries[i].mangaId, true);
        else failedBefore.add(entries[i].mangaId);
      }
    }

    // Categories are restored FIRST (upstream BackupRestorer joins the category
    // job before manga), then manga rows, then the manga→category links.
    const categoriesById: Map<string, LibraryCategory> = backup.categories.length === 0
      ? new Map<string, LibraryCategory>()
      : await this.repository.runInTransaction((writer: LibraryRepository) => this.restoreCategories(writer, backup, report));

    const seenIds = new Set<string>();
    const duplicateIds = new Set<string>();
    for (const manga of backup.manga) {
      const id = mangaIdOf(manga);
      if (seenIds.has(id)) duplicateIds.add(id);
      seenIds.add(id);
    }

    const pending: RestoreMangaRow[] = [];
    let done: number = 0;
    for (let i: number = 0; i < backup.manga.length; i++) {
      const manga: BackupManga = backup.manga[i];
      if (manga.url.length === 0) {
        report.errors.push(`警告：跳过 url 为空的漫画（来源 ${manga.source}）`);
        continue;
      }
      const id = mangaIdOf(manga);
      const key = duplicateIds.has(id) ? `@backup-row/${i}` : id;
      if (alreadyDone.has(key)) {
        done++;
      } else {
        pending.push({ manga: manga, mangaId: id, key: key });
      }
    }
    let failed: number = 0;
    const total: number = backup.manga.length;
    const deferredIds = new Set<string>();
    for (let start: number = 0; start < pending.length;) {
      let end: number = start + 1;
      if (!failedBefore.has(pending[start].key)) {
        while (end < pending.length && end - start < batchSize && !failedBefore.has(pending[end].key)) end++;
      }
      const batch: RestoreMangaRow[] = pending.slice(start, end)
        .filter((row: RestoreMangaRow): boolean => !deferredIds.has(row.mangaId));
      start = end;
      if (batch.length === 0) continue;
      // Counter snapshot: a rolled-back batch must not leave its counts in the
      // report, otherwise the user sees manga that were never persisted.
      const snapshot: RestoreReport = this.copyReport(report);
      const errorCountBefore: number = report.errors.length;
      try {
        // One transaction per batch: a failure inside it rolls the whole batch
        // back, so the journal never claims a manga whose rows were undone.
        await this.repository.runInTransaction<void>(async (writer: LibraryRepository): Promise<void> => {
          for (let i: number = 0; i < batch.length; i++) {
            const manga: BackupManga = batch[i].manga;
            const mangaId: string = batch[i].mangaId;
            const sortMeta = await writer.getStoredMangaSortMeta(mangaId);
            await this.restoreManga(writer, manga, mangaId, report,
              backup.explicitChapterSourceOrder === true, backup.historyChaptersOnly === true);
            await this.restoreSortMeta(writer, manga, mangaId, sortMeta, report);
            await this.restoreCategoryLinks(writer, manga, mangaId, categoriesById, report);
            await this.recordEntry(session, batch[i].key, true, '', writer);
          }
          await this.saveSessionCheckpoint(session, done + batch.length, failed, false, writer);
        });
        done += batch.length;
      } catch (error) {
        const message: string = error instanceof Error ? error.message : String(error);
        this.applyReport(report, snapshot);
        report.errors.length = errorCountBefore;
        for (let i: number = 0; i < batch.length; i++) {
          const mangaId: string = batch[i].mangaId;
          if (session && duplicateIds.has(mangaId)) deferredIds.add(mangaId);
          report.errors.push(`${mangaId}: ${message}`);
          await this.recordEntry(session, batch[i].key, false, message);
        }
        failed += batch.length;
        await this.saveSessionCheckpoint(session, done, failed);
      }
      if (options && options.onProgress) options.onProgress(done, total);
    }

    await this.saveSessionCheckpoint(session, done, failed, failed === 0);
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

  private async recordEntry(session: RestoreSession | undefined, key: string, ok: boolean, message: string,
    writer: LibraryRepository = this.repository): Promise<void> {
    if (!session) return;
    const entry: RestoreEntry = { sessionId: session.id, mangaId: key, ok: ok, message: message };
    await writer.saveRestoreEntry(entry);
  }

  private async saveSessionCheckpoint(session: RestoreSession | undefined, done: number, failed: number,
    completed: boolean = false, writer: LibraryRepository = this.repository): Promise<void> {
    if (!session) return;
    const checkpoint: RestoreSession = {
      id: session.id,
      fileName: session.fileName,
      stagedPath: session.stagedPath,
      totalManga: session.totalManga,
      doneManga: done,
      failedManga: failed,
      state: completed ? 'completed' : 'running',
      createdAt: session.createdAt,
      updatedAt: Date.now()
    };
    await writer.saveRestoreSession(checkpoint);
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
  private async restoreCategories(writer: LibraryRepository, backup: MihonBackup, report: RestoreReport): Promise<Map<string, LibraryCategory>> {
    const byBackupOrder: Map<string, LibraryCategory> = new Map<string, LibraryCategory>();
    const existing: LibraryCategory[] = await writer.listCategories();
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
        // Refresh the backup order linkage while preserving local category settings.
        const merged: LibraryCategory = {
          id: local.id,
          name: local.name,
          sortOrder: local.sortOrder,
          backupOrder: source.order,
          flags: local.flags
        };
        await writer.saveCategory(merged);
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
        await writer.saveCategory(created);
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
  private async restoreCategoryLinks(writer: LibraryRepository, manga: BackupManga, mangaId: string,
    categoriesById: Map<string, LibraryCategory>, report: RestoreReport): Promise<void> {
    if (manga.categories.length === 0) return;
    const merged: string[] = await writer.listMangaCategoryIds(mangaId);
    for (let i: number = 0; i < manga.categories.length; i++) {
      const category: LibraryCategory | undefined = categoriesById.get(manga.categories[i]);
      if (category && merged.indexOf(category.id) < 0) merged.push(category.id);
    }
    if (merged.length > 0) {
      await writer.setMangaCategories(mangaId, merged);
      report.mangaCategorized++;
    }
  }

  /**
   * Persist one manga's library-sort metadata inside the current batch
   * transaction. `deriveSortMeta` clamps every Kotlin Long through
   * `longToSafeNumber`; `mergeSortMeta` keeps the newer/larger value so a
   * re-import of an older backup cannot shrink what we already have.
   */
  private async restoreSortMeta(writer: LibraryRepository, manga: BackupManga, mangaId: string,
    current: MangaSortMeta | undefined, report: RestoreReport): Promise<void> {
    const derived: MangaSortMeta = deriveSortMeta(manga);
    const merged: MangaSortMeta = mergeSortMeta(current, derived);
    await writer.saveMangaSortMeta(mangaId, merged);
    report.sortMetaPopulated++;
  }

  private async restoreManga(writer: LibraryRepository, manga: BackupManga, mangaId: string, report: RestoreReport,
    explicitChapterSourceOrder: boolean, historyChaptersOnly: boolean): Promise<void> {
    const current = await writer.getManga(mangaId);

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
      aliases: details?.aliases,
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
      await writer.saveManga(merged);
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
      await writer.saveManga(created);
      report.mangaAdded++;
    }

    if (Number.isInteger(manga.chapterFlags) && manga.chapterFlags > 0 && manga.chapterFlags <= 2147483647) {
      await writer.saveChapterFlagsIfMissing(mangaId, String(manga.chapterFlags));
    }
    const readerMode = readerModeFromViewerFlag(backupViewerFlags(manga) & 7);
    if (readerMode) await writer.saveMangaReaderSettingsIfMissing(mangaId, readerMode);
    if (manga.excludedScanlators.length > 0) {
      await writer.mergeExcludedScanlators(mangaId, manga.excludedScanlators);
    }

    const stored: ChapterSummary[] = await writer.listChapters(mangaId);
    const known: Map<string, ChapterSummary> = new Map<string, ChapterSummary>();
    for (let i: number = 0; i < stored.length; i++) known.set(stored[i].id, stored[i]);
    const chaptersByUrl: Map<string, BackupChapter> = new Map<string, BackupChapter>();
    for (let i: number = 0; i < manga.chapters.length; i++) chaptersByUrl.set(manga.chapters[i].url, manga.chapters[i]);
    const zeroChapter = explicitChapterSourceOrder ? undefined : omittedZeroChapter(manga.chapters);

    for (let i: number = 0; i < manga.chapters.length; i++) {
      const chapter: BackupChapter = manga.chapters[i];
      const chapterId: string = chapterIdOf(mangaId, chapter.url);
      const previous: ChapterSummary | undefined = known.get(chapterId);
      if (previous && historyChaptersOnly) continue;
      const dateFetch = chapter.dateFetch === '0' ? undefined : chapter.dateFetch;
      const dateUpload = chapter.dateUpload === '0' ? undefined : chapter.dateUpload;
      const scanlator = hasText(chapter.scanlator) ? chapter.scanlator : undefined;
      const sourceOrder = chapter === zeroChapter ? 0 : backupChapterSourceOrder(chapter);
      const incomingNumber = chapter.chapterNumber;
      const fallbackNumber = previous?.chapterNumber ?? (incomingNumber === undefined ? 0 : -1);
      const chapterNumber = incomingNumber !== undefined && Number.isFinite(incomingNumber) ? incomingNumber :
        (Number.isFinite(fallbackNumber) ? fallbackNumber : -1);
      if (previous) {
        const mergedChapter: ChapterSummary = {
          id: chapterId,
          mangaId: mangaId,
          name: previous.name.length > 0 ? previous.name : chapter.name,
          chapterNumber,
          read: previous.read || chapter.read,
          bookmark: previous.bookmark === true || chapter.bookmark,
          downloaded: previous.downloaded,
          pageCount: previous.pageCount,
          sourceOrder: previous.sourceOrder ?? sourceOrder,
          dateFetch: previous.dateFetch && previous.dateFetch !== '0' ? previous.dateFetch : dateFetch,
          dateUpload: previous.dateUpload && previous.dateUpload !== '0' ? previous.dateUpload : dateUpload,
          scanlator: hasText(previous.scanlator) ? previous.scanlator : scanlator
        };
        await writer.saveChapter(mergedChapter);
        known.set(chapterId, mergedChapter);
        report.chaptersMergedRead++;
      } else {
        const createdChapter: ChapterSummary = {
          id: chapterId,
          mangaId: mangaId,
          name: chapter.name,
          chapterNumber,
          read: chapter.read,
          bookmark: chapter.bookmark,
          downloaded: false,
          pageCount: 0,
          sourceOrder,
          dateFetch,
          dateUpload,
          scanlator
        };
        await writer.saveChapter(createdChapter);
        known.set(chapterId, createdChapter);
        report.chaptersAdded++;
      }
    }

    await this.restoreHistory(writer, manga, mangaId, chaptersByUrl, known, report, historyChaptersOnly);
    if (!historyChaptersOnly) {
      for (const chapter of manga.chapters) {
        const pageIndex = longToSafeNumber(chapter.lastPageRead, -1);
        if (Number.isSafeInteger(pageIndex) && pageIndex > 0) {
          await writer.saveChapterBackupPageIfMissing(mangaId, chapterIdOf(mangaId, chapter.url), pageIndex);
        }
      }
    }
  }

  private async restoreHistory(writer: LibraryRepository, manga: BackupManga, mangaId: string,
    chaptersByUrl: Map<string, BackupChapter>, known: Map<string, ChapterSummary>, report: RestoreReport,
    historyChaptersOnly: boolean): Promise<void> {
    const checkpoint = historyChaptersOnly ? undefined :
      manga.chapters.find((chapter: BackupChapter): boolean => chapter.resumeUpdatedAt !== undefined && chapter.url.length > 0);
    let resume: ReaderProgress | undefined;
    if (checkpoint) {
      const chapterId = chapterIdOf(mangaId, checkpoint.url);
      const pageIndex = longToSafeNumber(checkpoint.lastPageRead, -1);
      const ratio = checkpoint.resumeScrollRatio ?? 0;
      if (known.has(chapterId) && Number.isSafeInteger(pageIndex) && pageIndex >= 0) {
        resume = { mangaId, chapterId, pageIndex, scrollRatio: ratio > 0 && ratio <= 1 ? ratio : 0,
          updatedAt: Math.max(0, longToSafeNumber(checkpoint.resumeUpdatedAt ?? '0')) };
      }
    }
    if (manga.history.length === 0 && !resume) return;
    const existingProgress = await writer.getProgress(mangaId);
    let latest: ReaderProgress | undefined = resume;
    let missingChapterCount = 0;
    for (let i: number = 0; i < manga.history.length; i++) {
      const history: BackupHistory = manga.history[i];
      const chapterId: string = chapterIdOf(mangaId, history.url);
      if (!known.has(chapterId)) {
        missingChapterCount++;
        continue;
      }

      const backupLastRead: number = longToSafeNumber(history.lastRead);
      if (backupLastRead <= 0 || !Number.isFinite(backupLastRead)) {
        report.progressConflicts++;
        report.errors.push(`警告：${chapterId} 缺少有效时间戳，保留本机进度`);
        continue;
      }

      const sourceChapter: BackupChapter | undefined = chaptersByUrl.get(history.url);
      const backupPage = sourceChapter ? longToSafeNumber(sourceChapter.lastPageRead, -1) : -1;
      const hasBackupPage = Number.isSafeInteger(backupPage) && backupPage >= 0;
      const local = await writer.getChapterHistoryPosition(mangaId, chapterId);
      let pageIndex = hasBackupPage ? backupPage : local?.pageIndex ?? await writer.getChapterBackupPage(mangaId, chapterId);
      if (!hasBackupPage || historyChaptersOnly) {
        if (existingProgress?.chapterId === chapterId && existingProgress.updatedAt >= (local?.readAt ?? 0)) {
          pageIndex = existingProgress.pageIndex;
        } else if (local) {
          pageIndex = local.pageIndex;
        }
      }
      let readAt = backupLastRead;
      if (local && local.readAt >= backupLastRead) {
        readAt = local.readAt;
        pageIndex = local.pageIndex;
        if (resume && readAt > (latest?.updatedAt ?? 0)) {
          latest = { mangaId, chapterId, pageIndex, scrollRatio: 0, updatedAt: readAt };
        }
      } else {
        await writer.recordHistory(mangaId, chapterId, pageIndex, backupLastRead);
      }
      if (!resume && hasBackupPage && (!historyChaptersOnly || existingProgress === undefined) &&
        (latest === undefined || readAt >= latest.updatedAt)) {
        latest = { mangaId, chapterId, pageIndex, scrollRatio: 0, updatedAt: readAt };
      }
    }
    if (missingChapterCount > 0) {
      report.errors.push(`警告：${manga.title} 有 ${missingChapterCount} 条阅读历史缺少对应章节，已跳过`);
    }
    if (latest === undefined) return;
    if (existingProgress && existingProgress.updatedAt >= latest.updatedAt) {
      report.progressConflicts++;
      return;
    }
    await writer.saveProgress(latest);
    report.progressRestored++;
  }
}
