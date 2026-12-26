import type { BookDownloadBatch, MangaBackupDetails } from '../domain/Models';
import type { BackupTracking } from '../backup/BackupCodec';
import { ChapterSummary, LibraryCategory, MangaReaderSettings, MangaSortMeta, MangaSummary, PageDescriptor, DownloadState, DownloadTask, ReadingHistoryItem, ReaderProgress, ReaderSettings, RestoreEntry, RestoreSession, SourceMapping, UpdateItem, UpdateScheduleState } from '../domain/Models';

export const MANGA_UPDATES_TRACKER_ID: number = 7;

export type ShelfFilter = 'DISABLED' | 'ENABLED_IS' | 'ENABLED_NOT';

export interface ShelfFilters {
  readonly downloaded: ShelfFilter;
  readonly unread: ShelfFilter;
  readonly started: ShelfFilter;
  readonly bookmarked: ShelfFilter;
  readonly completed: ShelfFilter;
  readonly customInterval?: ShelfFilter;
  readonly mangaUpdates?: ShelfFilter;
  readonly mangaUpdatesAccountId?: string;
}

function matchesShelfFilter(filter: ShelfFilter, match: boolean): boolean {
  return filter === 'DISABLED' || match === (filter === 'ENABLED_IS');
}

export interface ChapterHistoryPosition {
  readonly pageIndex: number;
  readonly readAt: number;
}

export interface ReadDownloadProtection {
  readonly afterReadSlots?: number;
  readonly allowBookmarked: boolean;
  readonly excludedCategories: string[];
}

interface PendingReadCleanup {
  readonly slots: number;
  readonly snapshot: string;
  retired: string[];
}

export function readCleanupSnapshot(pages: PageDescriptor[]): string {
  return JSON.stringify(pages.map((page: PageDescriptor): string => page.localUri ?? ''));
}

export interface DownloadArchiveCommit {
  readonly uri: string;
  readonly retired: string[];
}

export interface RemoteChapterMetadata {
  readonly id: string;
  readonly mangaId: string;
  readonly name: string;
  readonly chapterNumber: number;
  readonly dateFetch?: string;
  readonly dateUpload?: string;
  readonly sourceOrder: number;
  readonly scanlator?: string;
}

export interface LibraryRepository {
  /** `categoryId` is optional so all existing callers keep working unchanged. */
  /**
   * @param favoriteOnly when true, only bookshelf entries (favorite = true) are
   *   returned. Browsing a source creates a non-favorite manga row so chapters
   *   can satisfy their foreign key without appearing on the shelf.
   */
  listManga(query?: string, categoryId?: string, favoriteOnly?: boolean, downloadedOnly?: boolean,
    filters?: ShelfFilters): Promise<MangaSummary[]>;
  getManga(mangaId: string): Promise<MangaSummary | undefined>;
  saveManga(manga: MangaSummary, mode?: 'insertIfMissing'): Promise<void>;
  updateMangaRemoteDisplay(mangaId: string, sourceId: string, title?: string, coverUri?: string,
    metadata?: MangaBackupDetails): Promise<void>;
  setMangaFavorite(mangaId: string, favorite: boolean): Promise<void>;
  setMangaCustomCover(mangaId: string, uri?: string): Promise<void>;
  getTracking(mangaId: string, trackerId: number): Promise<BackupTracking | undefined>;
  saveTracking(mangaId: string, trackerId: number, tracking?: BackupTracking): Promise<void>;
  getMangaNotes(mangaId: string): Promise<string>;
  saveMangaNotes(mangaId: string, notes: string): Promise<void>;
  /**
   * Optional library-sort metadata, one row per manga. Stored separately from
   * `manga` so an ordinary `saveManga` cannot wipe backup-imported values.
   * `listMangaSortMeta()` returns only rows that exist; missing ids mean "no
   * data" and `sortManga` treats them as upstream's coalesce(...,0).
   */
  saveMangaSortMeta(mangaId: string, meta: MangaSortMeta): Promise<void>;
  getStoredMangaSortMeta(mangaId: string): Promise<MangaSortMeta | undefined>;
  getMangaReleaseMeta(mangaId: string): Promise<MangaSortMeta | undefined>;
  saveMangaReleaseMeta(mangaId: string, fetchInterval: number, nextUpdateAt: number, lastUpdate?: number): Promise<void>;
  /**
   * Sort metadata keyed by manga id, LIVE-overlaid: the stored backup dates are
   * combined with the current chapter count and the newest local read time, so
   * TOTAL_CHAPTERS / LAST_READ work even for manga never seen in a backup and
   * stay fresh after reading locally. Manga with no data at all are omitted.
   */
  listMangaSortMeta(): Promise<Map<string, MangaSortMeta>>;
  removeManga(mangaId: string): Promise<void>;
  countClearableManga(): Promise<number>;
  clearCachedManga(): Promise<number>;
  removeLocalComic(mangaId: string, directory: string): Promise<string[] | undefined>;
  findLocalComicByFingerprint(fingerprint: string): Promise<string | undefined>;
  saveLocalComicFingerprint(fingerprint: string, mangaId: string): Promise<void>;
  listChapters(mangaId: string): Promise<ChapterSummary[]>;
  /**
   * Per-manga chapter list preferences (`chapterFlags` in Mihon), stored as the
   * same bit field so a backup or a future sync keeps the meaning. Kept in its
   * own table because `saveManga` rewrites the whole manga row.
   * Returns the raw decimal string; `decodeChapterPrefs` interprets it.
   */
  getChapterFlags(mangaId: string): Promise<string>;
  saveChapterFlags(mangaId: string, flags: string): Promise<void>;
  saveChapterFlagsIfMissing(mangaId: string, flags: string): Promise<void>;
  /**
   * Scanlation groups this user hides for one manga (upstream `excluded_scanlators`).
   *
   * They are excluded from the CHAPTER LIST, not deleted: upstream's SQL hides them
   * with a join (`getChaptersByMangaId ... AND ES.scanlator IS NULL`) while the rows
   * stay in `chapters`, so un-excluding a group brings its chapters straight back.
   */
  listExcludedScanlators(mangaId: string): Promise<string[]>;
  /** Replace the whole exclusion set for one manga, atomically. */
  saveExcludedScanlators(mangaId: string, scanlators: string[]): Promise<void>;
  mergeExcludedScanlators(mangaId: string, scanlators: string[]): Promise<void>;
  listUpdates(hideExcludedScanlators?: boolean, recentAfter?: number, fetchedAfter?: number): Promise<UpdateItem[]>;
  saveChapter(chapter: ChapterSummary): Promise<void>;
  saveRemoteChapter(chapter: RemoteChapterMetadata): Promise<void>;
  saveRemoteChapters(mangaId: string, chapters: RemoteChapterMetadata[]): Promise<string[]>;
  markChapterRead(chapterId: string, read: boolean, includeDuplicates?: boolean, canWrite?: () => boolean): Promise<void>;
  markChapterBookmarked(chapterId: string, bookmark: boolean): Promise<void>;
  markChapterDownloaded(chapterId: string, downloaded: boolean): Promise<void>;
  listPages(chapterId: string): Promise<PageDescriptor[]>;
  savePage(chapterId: string, page: PageDescriptor): Promise<void>;
  commitDownloadedPage(taskId: string, chapterId: string, page: PageDescriptor, localUri: string,
    completedPages: number, retiredFiles?: string[]): Promise<'saved' | 'stopped' | 'changed'>;
  finishDownload(taskId: string, chapterId: string, auditedPages: PageDescriptor[], completedPages: number,
    totalPages: number, allLocal: boolean, archive?: DownloadArchiveCommit): Promise<'saved' | 'stopped' | 'changed'>;
  reconcileCompletedDownloads(chapterId: string, localPages: number, totalPages: number, auditedPages?: PageDescriptor[]): Promise<void>;
  saveChapterPagesIfMissing(chapterId: string, pages: PageDescriptor[]): Promise<PageDescriptor[]>;
  assertChapterPageRule?(chapterId: string, revision: string): Promise<void>;
  assertSourceRule?(sourceId: string, revision: string): Promise<void>;
  clearChapterPages(chapterId: string): Promise<void>;
  getProgress(mangaId: string): Promise<ReaderProgress | undefined>;
  saveProgress(progress: ReaderProgress, canWrite?: () => boolean): Promise<void>;
  /**
   * @param readAt optional real read timestamp (ms). Omitted = now. Backup
   * restore passes the backup's `history.lastRead` so the local history (and
   * therefore the LAST_READ sort) reflects the original date, not import time.
   */
  recordHistory(mangaId: string, chapterId: string, pageIndex: number, readAt?: number,
    canWrite?: () => boolean): Promise<void>;
  /**
   * Every history row, newest first. Used by backup export, which needs each
   * chapter's own timestamp — not the per-manga summary the history screen shows.
   */
  getChapterHistoryPosition(mangaId: string, chapterId: string): Promise<ChapterHistoryPosition | undefined>;
  getChapterBackupPage(mangaId: string, chapterId: string): Promise<number>;
  saveChapterBackupPageIfMissing(mangaId: string, chapterId: string, pageIndex: number): Promise<void>;
  listHistory(limit?: number): Promise<ReadingHistoryItem[]>;
  /**
   * One row per manga: the most recently read chapter, newest first. This mirrors
   * upstream `historyView` (which keeps only `maxReadAtChapterId` per manga), so
   * the 历史 tab matches Mihon instead of listing every chapter ever opened.
   */
  listHistoryOverview(limit?: number): Promise<ReadingHistoryItem[]>;
  /**
   * Removes one chapter's history row. Only the history entry goes away — the
   * chapter's own read flag lives in `chapter.is_read` and is deliberately kept,
   * matching upstream `resetHistory`, which clears `last_read` rather than
   * unmarking the chapter.
   */
  removeHistoryEntry(chapterId: string): Promise<void>;
  /** Removes every history row belonging to one manga. */
  removeHistoryByManga(mangaId: string): Promise<void>;
  /** Removes all history rows. Read flags are untouched. */
  clearHistory(): Promise<void>;
  getReaderSettings(): Promise<ReaderSettings>;
  saveReaderSettings(settings: ReaderSettings): Promise<void>;
  getMangaReaderSettings(mangaId: string): Promise<MangaReaderSettings | undefined>;
  saveMangaReaderSettings(mangaId: string, settings: MangaReaderSettings | undefined): Promise<void>;
  resetMangaReaderSettings(): Promise<void>;
  saveMangaReaderSettingsIfMissing(mangaId: string, settings: MangaReaderSettings): Promise<void>;
  /**
   * Persisted state of the OPTIONAL foreground library-update check (design §9).
   * A singleton row; absent row → the caller's default (disabled / never).
   * Stored separately from reader settings so a settings rewrite cannot
   * accidentally enable network access.
   */
  getUpdateSchedule(): Promise<UpdateScheduleState>;
  saveReleasePeriodRestriction(enabled: boolean): Promise<void>;
  saveUpdateScheduleSettings(enabled: boolean, intervalMs: number): Promise<void>;
  saveUpdateCheckResult(lastCheckAt: number | undefined, lastResult: string): Promise<void>;
  getDownloadTask(id: string): Promise<DownloadTask | undefined>;
  listDownloadTasks(): Promise<DownloadTask[]>;
  listBookDownloadBatches(): Promise<BookDownloadBatch[]>;
  saveBookDownloadBatch(mangaId: string, chapterIds: string[]): Promise<void>;
  reorderDownloads(ids: string[]): Promise<void>;
  saveDownloadTask(task: DownloadTask): Promise<void>;
  updateDownloadTask(id: string, state: DownloadState, completedPages?: number, error?: string, totalPages?: number, expectedStates?: DownloadState[]): Promise<void>;
  clearCompletedDownloads(): Promise<void>;
  enqueueReadDownloadCleanup(chapterIds: string[], slots: number): Promise<void>;
  listReadDownloadCleanup(): Promise<string[]>;
  finishReadDownloadCleanup(chapterId: string): Promise<void>;
  removeChapterDownloads(chapterId: string, managedDirectory: string, protection?: ReadDownloadProtection,
    pendingCleanup?: boolean): Promise<string[] | undefined>;
  /** Bookshelf categories. `listManga(query, categoryId)` filters by membership. */
  listCategories(): Promise<LibraryCategory[]>;
  saveCategory(category: LibraryCategory): Promise<void>;
  saveCategoryOrder(ids: string[]): Promise<void>;
  removeCategory(categoryId: string): Promise<void>;
  listMangaCategoryIds(mangaId: string): Promise<string[]>;
  listMangaCategories(): Promise<Map<string, string[]>>;
  setMangaCategories(mangaId: string, categoryIds: string[]): Promise<void>;
  setMangaCategoryMembership(mangaId: string, categoryId: string, selected: boolean): Promise<void>;
  addMangaToCategory(mangaIds: string[], categoryId: string): Promise<void>;
  /** Count of manga in each category (for the manage UI). */
  categoryCounts(): Promise<Map<string, number>>;
  /**
   * Run `work` inside ONE database transaction: commit when it resolves, roll
   * back when it rejects. Design §10.2 requires 分批事务写入 so an interrupted
   * import never leaves a manga half-written.
   *
   * Use the repository passed to `work` for all operations in the transaction.
   */
  runInTransaction<T>(work: (repository: LibraryRepository) => Promise<T>): Promise<T>;
  /** Backup-import journal (design §10.2 失败恢复 / 断点续传). */
  getLatestRunningRestoreSession(): Promise<RestoreSession | undefined>;
  getRestoreSession(sessionId: string): Promise<RestoreSession | undefined>;
  saveRestoreSession(session: RestoreSession): Promise<void>;
  listRestoreEntries(sessionId: string): Promise<RestoreEntry[]>;
  saveRestoreEntry(entry: RestoreEntry): Promise<void>;
  /** Drop a finished or abandoned session and its entries. */
  clearRestoreSession(sessionId: string): Promise<void>;
  /**
   * Age-based retention for the import journal. Design §79 recorded the gap:
   * `restore_session` had no retention policy, so every finished import kept one
   * row (plus one staged copy of the backup file) forever.
   *
   * Deletes exactly the sessions that are BOTH `completed` and older than
   * `now - maxAgeMs`, minus anything named in `keepIds` (the session the caller
   * is currently resuming). `running` sessions are never touched: they are
   * resumable state, not garbage.
   *
   * Returns the ids it deleted. `onPruned`, when passed, is called with each
   * session before its row disappears — `stagedPath` is stored nowhere else, so
   * that is how the caller learns which staged files to unlink.
   */
  pruneRestoreSessions(keepIds: string[], maxAgeMs: number, onPruned?: (session: RestoreSession) => void): Promise<string[]>;
  /**
   * Manual binding of an offline (unmatched) source to a local one, design
   * §10.2 step 5. Manga ids are never rewritten; lookups consult this table.
   */
  listSourceMappings(): Promise<SourceMapping[]>;
  getSourceMapping(originalSourceId: string): Promise<SourceMapping | undefined>;
  saveSourceMapping(mapping: SourceMapping): Promise<void>;
  removeSourceMapping(originalSourceId: string): Promise<void>;
}

/**
 * Allocate a free, stable local category id. Both the restore runtime and the UI
 * use this so ids never collide with existing rows. Not derived from the backup
 * Long id: Mihon matches categories by NAME, and local ids must survive repeated
 * imports of the same backup without duplicating rows.
 */
export function nextCategoryId(taken: string[]): string {
  let n: number = 1;
  let candidate: string = `cat-${n}`;
  while (taken.indexOf(candidate) >= 0) {
    n++;
    candidate = `cat-${n}`;
  }
  return candidate;
}

/** Temporary deterministic repository used until ArkData is wired in. */
export const OFFLINE_DOWNLOAD_DAMAGED: string = '离线页面缺失或损坏，请重试下载';

export function matchingPageSnapshot(before: PageDescriptor[], after: PageDescriptor[]): boolean {
  return before.length === after.length && before.every((page: PageDescriptor, position: number): boolean => {
    const current = after[position];
    return page.index === current.index && page.url === current.url && page.localUri === current.localUri &&
      page.ruleRevision === current.ruleRevision &&
      JSON.stringify(page.headers) === JSON.stringify(current.headers);
  });
}

export function isManagedDownloadPath(path: string, managedDirectory: string): boolean {
  if (!managedDirectory.startsWith('/') || !managedDirectory.endsWith('/') || !path.startsWith(managedDirectory)) return false;
  const parts = path.substring(managedDirectory.length).split('/');
  if (!/^[a-f0-9]{64}\.(?:img|cbz)$/.test(parts[parts.length - 1])) return false;
  if (parts.length === 1) return parts[0].endsWith('.img');
  return parts.length === 3 && /^[a-f0-9]{64}$/.test(parts[0]) && parts[1] !== '.' && parts[1] !== '..' &&
    /^[^\u0000-\u001f\u007f"*/:<>?\\|#%]+$/.test(parts[1]);
}

export function managedDownloadUri(page: PageDescriptor, managedDirectory: string): string | undefined {
  const uri = page.localUri;
  if (!uri || !uri.startsWith('file://') || !isManagedDownloadPath(uri.substring(7), managedDirectory) ||
    page.url === uri || page.url === uri.substring(7)) return undefined;
  return uri;
}

export function localComicKey(mangaId: string): string | undefined {
  const match: RegExpExecArray | null = /^local-cbz-([0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12})$/.exec(mangaId);
  return match ? match[1] : undefined;
}

export function localComicPagePath(uri: string, directory: string, mangaId: string, pageIndex?: number): string | undefined {
  const key: string | undefined = localComicKey(mangaId);
  if (!key || !directory.startsWith('/') || !directory.endsWith('/mihon-local-comics') ||
    /(?:^|\/)\.\.?(?:\/|$)|[\\\x00-\x1f]/.test(directory)) return undefined;
  const prefix: string = `${directory}/${key}-`;
  const path: string = uri.startsWith('file://') ? uri.substring(7) : uri;
  if (!path.startsWith(prefix)) return undefined;
  const file: RegExpExecArray | null = /^(0|[1-9]\d{0,2})\.(jpeg|png|gif|webp|avif)$/.exec(path.substring(prefix.length));
  if (!file) return undefined;
  const index: number = Number(file[1]);
  return index < 500 && (pageIndex === undefined || index === pageIndex) ? path : undefined;
}

export class InMemoryLibraryRepository implements LibraryRepository {
  private manga: MangaSummary[] = [];
  private chapters: ChapterSummary[] = [];
  private chapterBackupPages: Map<string, number> = new Map<string, number>();
  private pages: Map<string, PageDescriptor[]> = new Map();
  private readonly pendingReadCleanup: Map<string, PendingReadCleanup> = new Map();
  private progress: Map<string, ReaderProgress> = new Map();
  private history: ReadingHistoryItem[] = [];
  private readerSettings: ReaderSettings = { mode: '单页', rtl: true, autoHideControls: false };
  private mangaReaderSettings: Map<string, MangaReaderSettings> = new Map<string, MangaReaderSettings>();
  private localComicFingerprints: Map<string, string> = new Map<string, string>();
  private downloads: DownloadTask[] = [];
  private bookDownloadBatches: Map<string, string[]> = new Map();
  private categories: LibraryCategory[] = [];
  private mangaCategories: Map<string, string[]> = new Map();
  private restoreSessions: Map<string, RestoreSession> = new Map();
  private restoreEntries: RestoreEntry[] = [];
  private sourceMappings: Map<string, SourceMapping> = new Map();
  private sortMeta: Map<string, MangaSortMeta> = new Map();
  private chapterFlags: Map<string, string> = new Map();
  private excludedScanlators: Map<string, string[]> = new Map();
  private updateSchedule: UpdateScheduleState = { enabled: false, lastCheckAt: 0, intervalMs: 0 };

  /**
   * Mirrors the `LEFT JOIN ... IS NULL` in ArkData's MANGA_SELECT /
   * listMangaSortMeta (and upstream `libraryView.sq`).
   *
   * A chapter is hidden only when its scanlator EQUALS an excluded group. The
   * equality is NULL-safe in exactly the SQL sense: a chapter with no scanlator
   * (or a blank one) can never match an exclusion row, so it is never hidden.
   * This is kept local rather than importing ScanlatorFilter because this class
   * deliberately mirrors every ArkData rule inline (FK order, live overlays,
   * snapshots) — and because several harness suites load it without that file.
   */
  private isChapterVisible(chapter: ChapterSummary): boolean {
    const excluded: string[] | undefined = this.excludedScanlators.get(chapter.mangaId);
    if (excluded === undefined || excluded.length === 0) return true;
    const scanlator: string | undefined = chapter.scanlator;
    if (scanlator === undefined || scanlator.trim().length === 0) return true;
    return !excluded.includes(scanlator);
  }

  async listManga(query?: string, categoryId?: string, favoriteOnly?: boolean, downloadedOnly?: boolean,
    filters?: ShelfFilters): Promise<MangaSummary[]> {
    const normalized: string = query?.trim().toLowerCase() ?? '';
    let matched: MangaSummary[] = favoriteOnly === true
      ? this.manga.filter((item: MangaSummary): boolean => item.favorite)
      : this.manga.slice();
    if (normalized) {
      matched = matched.filter((item: MangaSummary): boolean => item.title.toLowerCase().includes(normalized));
    }
    if (categoryId !== undefined && categoryId.length > 0) {
      matched = matched.filter((item: MangaSummary): boolean => {
        const ids: string[] = this.mangaCategories.get(item.id) ?? [];
        return ids.indexOf(categoryId) >= 0;
      });
    }
    if (downloadedOnly === true) {
      const downloadedIds = new Set(this.chapters.filter((chapter: ChapterSummary) => chapter.downloaded)
        .map((chapter: ChapterSummary) => chapter.mangaId));
      matched = matched.filter((item: MangaSummary) => localComicKey(item.id) !== undefined || downloadedIds.has(item.id));
    }
    if (filters) {
      const current = filters;
      const accountId = current.mangaUpdatesAccountId;
      const unreadIds = new Set<string>();
      const startedIds = new Set<string>();
      const bookmarkedIds = new Set<string>();
      const downloadedIds = new Set<string>();
      for (const chapter of this.chapters) {
        if (chapter.downloaded) downloadedIds.add(chapter.mangaId);
        if (!this.isChapterVisible(chapter)) continue;
        if (chapter.read) startedIds.add(chapter.mangaId);
        else unreadIds.add(chapter.mangaId);
        if (chapter.bookmark === true) bookmarkedIds.add(chapter.mangaId);
      }
      matched = matched.filter((item: MangaSummary): boolean =>
        (downloadedOnly === true || matchesShelfFilter(current.downloaded, localComicKey(item.id) !== undefined ||
          downloadedIds.has(item.id))) &&
        matchesShelfFilter(current.unread, unreadIds.has(item.id)) &&
        matchesShelfFilter(current.started, startedIds.has(item.id)) &&
        matchesShelfFilter(current.bookmarked, bookmarkedIds.has(item.id)) &&
        matchesShelfFilter(current.completed, item.backupDetails?.status === 2) &&
        matchesShelfFilter(current.customInterval ?? 'DISABLED', (this.sortMeta.get(item.id)?.fetchInterval ?? 0) < 0) &&
        (!accountId || matchesShelfFilter(current.mangaUpdates ?? 'DISABLED',
          item.backupDetails?.tracking?.some((track): boolean => track.syncId === MANGA_UPDATES_TRACKER_ID &&
            track.localAccountId === accountId) ?? false)));
    }
    return matched.map((item: MangaSummary): MangaSummary => ({
      backupDetails: item.backupDetails,
      id: item.id,
      sourceId: item.sourceId,
      title: item.title,
      coverUri: item.coverUri,
      customCoverUri: item.customCoverUri,
      favorite: item.favorite,
      // Hidden scanlation groups must not inflate the unread badge: upstream
      // libraryView.sq anti-joins excluded_scanlators before counting (§112.6).
      unreadCount: this.chapters.filter((chapter: ChapterSummary): boolean =>
        chapter.mangaId === item.id && !chapter.read && this.isChapterVisible(chapter)).length
    }));
  }

  async getTracking(mangaId: string, trackerId: number): Promise<BackupTracking | undefined> {
    const track = this.manga.find((item: MangaSummary) => item.id === mangaId)?.backupDetails?.tracking
      ?.find((item: BackupTracking) => item.syncId === trackerId);
    return track ? JSON.parse(JSON.stringify(track)) as BackupTracking : undefined;
  }

  async saveTracking(mangaId: string, trackerId: number, tracking?: BackupTracking): Promise<void> {
    const index = this.manga.findIndex((item: MangaSummary) => item.id === mangaId);
    if (index < 0) throw new Error('漫画不存在');
    const manga = this.manga[index];
    const details: MangaBackupDetails = manga.backupDetails ?? { genre: [], status: 0 };
    const tracks = (details.tracking ?? []).filter((item: BackupTracking) => item.syncId !== trackerId);
    if (tracking) tracks.push(tracking);
    await this.saveManga({
      id: manga.id, title: manga.title, sourceId: manga.sourceId, coverUri: manga.coverUri,
      favorite: manga.favorite, unreadCount: manga.unreadCount,
      backupDetails: { artist: details.artist, author: details.author, description: details.description,
        aliases: details.aliases, genre: details.genre, status: details.status, tracking: tracks, notes: details.notes }
    });
  }

  async getMangaNotes(mangaId: string): Promise<string> {
    return this.manga.find((item: MangaSummary) => item.id === mangaId)?.backupDetails?.notes ?? '';
  }

  async saveMangaNotes(mangaId: string, notes: string): Promise<void> {
    const manga = this.manga.find((item: MangaSummary) => item.id === mangaId);
    if (!manga) throw new Error('漫画不存在');
    const details = manga.backupDetails;
    await this.saveManga({
      id: manga.id, title: manga.title, sourceId: manga.sourceId, coverUri: manga.coverUri,
      favorite: manga.favorite, unreadCount: manga.unreadCount,
      backupDetails: { artist: details?.artist, author: details?.author, description: details?.description,
        aliases: details?.aliases, genre: details?.genre ?? [], status: details?.status ?? 0, tracking: details?.tracking, notes }
    });
  }

  async setMangaCustomCover(mangaId: string, uri?: string): Promise<void> {
    const index = this.manga.findIndex((manga: MangaSummary): boolean => manga.id === mangaId);
    if (index < 0) return;
    const manga = this.manga[index];
    this.manga[index] = { id: manga.id, title: manga.title, sourceId: manga.sourceId, coverUri: manga.coverUri,
      customCoverUri: uri, favorite: manga.favorite, unreadCount: manga.unreadCount, backupDetails: manga.backupDetails };
  }

  async setMangaFavorite(mangaId: string, favorite: boolean): Promise<void> {
    const manga = this.manga.find((item: MangaSummary): boolean => item.id === mangaId);
    if (manga) await this.saveManga({
      id: manga.id, sourceId: manga.sourceId, title: manga.title, coverUri: manga.coverUri,
      favorite, unreadCount: manga.unreadCount, backupDetails: manga.backupDetails
    });
  }

  async getManga(mangaId: string): Promise<MangaSummary | undefined> {
    return this.manga.find((row: MangaSummary): boolean => row.id === mangaId);
  }

  async saveManga(manga: MangaSummary, mode?: 'insertIfMissing'): Promise<void> {
    const index: number = this.manga.findIndex((item: MangaSummary): boolean => item.id === manga.id);
    const previous = this.manga[index];
    if (previous && mode === 'insertIfMissing') return;
    const meta = this.sortMeta.get(manga.id);
    if (previous ? previous.favorite !== manga.favorite : manga.favorite && !(meta?.dateAdded && meta.dateAdded > 0)) {
      this.sortMeta.set(manga.id, {
        dateAdded: manga.favorite ? Date.now() : undefined,
        lastRead: meta?.lastRead, latestUpload: meta?.latestUpload, chapterFetchedAt: meta?.chapterFetchedAt,
        totalChapters: meta?.totalChapters, lastUpdate: meta?.lastUpdate, fetchInterval: meta?.fetchInterval,
        nextUpdateAt: meta?.nextUpdateAt
      });
    }
    if (index >= 0) this.manga[index] = {
      id: manga.id, sourceId: manga.sourceId, title: manga.title, coverUri: manga.coverUri,
      favorite: manga.favorite, unreadCount: manga.unreadCount,
      customCoverUri: this.manga[index].customCoverUri,
      backupDetails: manga.backupDetails ?? this.manga[index].backupDetails
    };
    else this.manga.push(manga);
  }

  async updateMangaRemoteDisplay(mangaId: string, sourceId: string, title?: string, coverUri?: string,
    metadata?: MangaBackupDetails): Promise<void> {
    const index = this.manga.findIndex((item: MangaSummary): boolean => item.id === mangaId && item.sourceId === sourceId);
    if (index < 0) return;
    const item = this.manga[index];
    this.manga[index] = {
      id: item.id, sourceId: item.sourceId, title: title ?? item.title, coverUri: coverUri ?? item.coverUri,
      customCoverUri: item.customCoverUri, favorite: item.favorite, unreadCount: item.unreadCount,
      backupDetails: metadata ? {
        author: metadata.author, artist: metadata.artist, description: metadata.description, aliases: metadata.aliases,
        genre: metadata.genre, status: metadata.status, tracking: item.backupDetails?.tracking, notes: item.backupDetails?.notes
      } : item.backupDetails
    };
  }

  async saveMangaSortMeta(mangaId: string, meta: MangaSortMeta): Promise<void> {
    this.sortMeta.set(mangaId, meta);
  }

  async getStoredMangaSortMeta(mangaId: string): Promise<MangaSortMeta | undefined> {
    return this.sortMeta.get(mangaId);
  }

  async getMangaReleaseMeta(mangaId: string): Promise<MangaSortMeta | undefined> {
    const previous = this.sortMeta.get(mangaId);
    if (!previous) return undefined;
    return { lastUpdate: previous.lastUpdate, fetchInterval: previous.fetchInterval, nextUpdateAt: previous.nextUpdateAt };
  }

  async saveMangaReleaseMeta(mangaId: string, fetchInterval: number, nextUpdateAt: number, lastUpdate?: number): Promise<void> {
    const previous = this.sortMeta.get(mangaId);
    this.sortMeta.set(mangaId, {
      dateAdded: previous?.dateAdded, lastRead: previous?.lastRead, latestUpload: previous?.latestUpload,
      chapterFetchedAt: previous?.chapterFetchedAt, totalChapters: previous?.totalChapters,
      lastUpdate: lastUpdate ?? previous?.lastUpdate, fetchInterval, nextUpdateAt
    });
  }

  async listMangaSortMeta(): Promise<Map<string, MangaSortMeta>> {
    const copy: Map<string, MangaSortMeta> = new Map<string, MangaSortMeta>();
    this.sortMeta.forEach((value: MangaSortMeta, key: string): void => { copy.set(key, value); });

    // Live overlays: local chapters and local reading history must win over a
    // backup snapshot, otherwise a manga added/imported later sorts as 0.
    const counts: Map<string, number> = new Map<string, number>();
    for (const chapter of this.chapters) {
      // Register EVERY manga that has chapters, even when all of them are
      // hidden. Otherwise a stale backup snapshot survives; upstream's
      // coalesce(C.total, 0) yields 0 in that case.
      if (!counts.has(chapter.mangaId)) counts.set(chapter.mangaId, 0);
      // Hidden scanlation groups do not count toward TOTAL_CHAPTERS, matching
      // the shelf's unread badge and the chapter list itself (§112.6).
      if (this.isChapterVisible(chapter)) {
        counts.set(chapter.mangaId, (counts.get(chapter.mangaId) ?? 0) + 1);
      }
    }
    const reads: Map<string, number> = new Map<string, number>();
    for (const entry of this.history) {
      const prev: number = reads.get(entry.mangaId) ?? 0;
      if (entry.readAt > prev) reads.set(entry.mangaId, entry.readAt);
    }
    counts.forEach((count: number, mangaId: string): void => {
      const row: MangaSortMeta | undefined = copy.get(mangaId);
      // Every field must be carried over explicitly: ArkTS forbids object spread,
      // so a field omitted here is silently dropped by this overlay. `lastUpdate`
      // in particular is only ever written by a chapter sync, never derived —
      // losing it would make LAST_UPDATE sorting forget a real observation.
      const withCount: MangaSortMeta = {
        dateAdded: row ? row.dateAdded : undefined,
        lastRead: row ? row.lastRead : undefined,
        latestUpload: row ? row.latestUpload : undefined,
        chapterFetchedAt: row ? row.chapterFetchedAt : undefined,
        totalChapters: count,
        lastUpdate: row ? row.lastUpdate : undefined,
        fetchInterval: row?.fetchInterval,
        nextUpdateAt: row?.nextUpdateAt
      };
      copy.set(mangaId, withCount);
    });
    reads.forEach((readAt: number, mangaId: string): void => {
      const row: MangaSortMeta | undefined = copy.get(mangaId);
      const stale: number = row && row.lastRead !== undefined ? row.lastRead : 0;
      if (readAt > stale) {
        const withRead: MangaSortMeta = {
          dateAdded: row ? row.dateAdded : undefined,
          lastRead: readAt,
          latestUpload: row ? row.latestUpload : undefined,
          chapterFetchedAt: row ? row.chapterFetchedAt : undefined,
          totalChapters: row ? row.totalChapters : undefined,
          lastUpdate: row ? row.lastUpdate : undefined,
          fetchInterval: row?.fetchInterval,
          nextUpdateAt: row?.nextUpdateAt
        };
        copy.set(mangaId, withRead);
      }
    });
    return copy;
  }

  async removeManga(mangaId: string): Promise<void> {
    this.detachManga(mangaId);
  }

  private clearableMangaIds(): string[] {
    const protectedIds = new Set<string>(this.progress.keys());
    for (const entry of this.history) protectedIds.add(entry.mangaId);
    for (const chapter of this.chapters) {
      if (chapter.downloaded || chapter.read || chapter.bookmark === true || (this.chapterBackupPages.get(chapter.id) ?? 0) > 0 ||
        this.pendingReadCleanup.has(chapter.id) ||
        (this.pages.get(chapter.id) ?? []).some((page: PageDescriptor): boolean => (page.localUri ?? '') !== '')) {
        protectedIds.add(chapter.mangaId);
      }
    }
    for (const task of this.downloads) {
      protectedIds.add(task.mangaId);
    }
    return this.manga.filter((manga: MangaSummary): boolean => {
      const id = manga.id;
      const sort = this.sortMeta.get(id);
      return !manga.favorite && manga.sourceId !== '' && !protectedIds.has(id) && !manga.customCoverUri &&
        !manga.backupDetails?.notes && !manga.backupDetails?.tracking?.length &&
        !this.mangaCategories.get(id)?.length && !this.mangaReaderSettings.has(id) &&
        (this.chapterFlags.get(id) ?? '0') === '0' && !this.excludedScanlators.get(id)?.length &&
        (sort?.lastRead ?? 0) <= 0 && (sort?.fetchInterval ?? 0) >= 0;
    }).map((manga: MangaSummary): string => manga.id);
  }

  async countClearableManga(): Promise<number> {
    return this.clearableMangaIds().length;
  }

  async clearCachedManga(): Promise<number> {
    const ids = this.clearableMangaIds();
    for (const id of ids) this.detachManga(id);
    return ids.length;
  }

  async removeLocalComic(mangaId: string, directory: string): Promise<string[] | undefined> {
    if (!localComicKey(mangaId) || !this.manga.some((item: MangaSummary): boolean => item.id === mangaId && item.sourceId === '')) {
      return undefined;
    }
    const candidates: Set<string> = new Set<string>();
    for (const chapter of this.chapters) {
      if (chapter.mangaId !== mangaId) continue;
      for (const page of this.pages.get(chapter.id) ?? []) {
        for (const uri of [page.url, page.localUri ?? '']) {
          const path: string | undefined = localComicPagePath(uri, directory, mangaId, page.index);
          if (path) candidates.add(path);
        }
      }
    }
    this.detachManga(mangaId);
    for (const manga of this.manga) {
      for (const uri of [manga.coverUri ?? '', manga.customCoverUri ?? '']) {
        const cover = localComicPagePath(uri, directory, mangaId);
        if (cover) candidates.delete(cover);
      }
    }
    this.pages.forEach((pages: PageDescriptor[]): void => {
      for (const page of pages) {
        for (const uri of [page.url, page.localUri ?? '']) {
          const path: string | undefined = localComicPagePath(uri, directory, mangaId);
          if (path) candidates.delete(path);
        }
      }
    });
    return Array.from(candidates);
  }

  async findLocalComicByFingerprint(fingerprint: string): Promise<string | undefined> {
    return this.localComicFingerprints.get(fingerprint);
  }

  async saveLocalComicFingerprint(fingerprint: string, mangaId: string): Promise<void> {
    if (!/^[0-9a-f]{64}$/.test(fingerprint) || !localComicKey(mangaId) ||
      !this.manga.some((item: MangaSummary): boolean => item.id === mangaId && item.sourceId === '')) {
      throw new Error('本地漫画指纹无效');
    }
    if (this.localComicFingerprints.has(fingerprint) || Array.from(this.localComicFingerprints.values()).includes(mangaId)) {
      throw new Error('本地漫画指纹已存在');
    }
    this.localComicFingerprints.set(fingerprint, mangaId);
  }

  private detachManga(mangaId: string): void {
    this.manga = this.manga.filter((item: MangaSummary): boolean => item.id !== mangaId);
    this.sortMeta.delete(mangaId);
    for (const chapter of this.chapters) {
      if (chapter.mangaId === mangaId) {
        this.pages.delete(chapter.id);
        this.chapterBackupPages.delete(chapter.id);
      }
    }
    this.chapters = this.chapters.filter((item: ChapterSummary): boolean => item.mangaId !== mangaId);
    // Mirror the DB's ON DELETE CASCADE: chapter/page/history rows go away with
    // the manga. Otherwise the live read-time overlay in listMangaSortMeta
    // would resurrect a metadata row for a manga that no longer exists.
    this.history = this.history.filter((item: ReadingHistoryItem): boolean => item.mangaId !== mangaId);
    this.progress.delete(mangaId);
    this.mangaCategories.delete(mangaId);
    this.excludedScanlators.delete(mangaId);
    this.chapterFlags.delete(mangaId);
    this.mangaReaderSettings.delete(mangaId);
    this.localComicFingerprints.forEach((id: string, fingerprint: string): void => {
      if (id === mangaId) this.localComicFingerprints.delete(fingerprint);
    });
    this.downloads = this.downloads.filter((item: DownloadTask): boolean => item.mangaId !== mangaId);
    this.bookDownloadBatches.delete(mangaId);
  }

  async listChapters(mangaId: string): Promise<ChapterSummary[]> {
    const history = new Map<string, number>();
    for (const item of this.history) {
      if (item.mangaId === mangaId) history.set(item.chapterId, item.pageIndex);
    }
    return this.chapters.filter((item: ChapterSummary): boolean => item.mangaId === mangaId)
      .map((item: ChapterSummary): ChapterSummary => ({
        id: item.id, mangaId: item.mangaId, name: item.name, chapterNumber: item.chapterNumber,
        read: item.read, downloaded: item.downloaded, pageCount: item.pageCount, bookmark: item.bookmark,
        dateFetch: item.dateFetch, dateUpload: item.dateUpload, sourceOrder: item.sourceOrder,
        scanlator: item.scanlator, lastPageRead: history.get(item.id) ?? this.chapterBackupPages.get(item.id)
      }));
  }

  async getChapterFlags(mangaId: string): Promise<string> {
    const stored: string | undefined = this.chapterFlags.get(mangaId);
    // Upstream `Manga.create()` starts at 0: source order, descending, unfiltered.
    return stored === undefined ? '0' : stored;
  }

  async saveChapterFlags(mangaId: string, flags: string): Promise<void> {
    this.chapterFlags.set(mangaId, flags);
  }

  async saveChapterFlagsIfMissing(mangaId: string, flags: string): Promise<void> {
    if (!this.chapterFlags.has(mangaId)) this.chapterFlags.set(mangaId, flags);
  }

  async listExcludedScanlators(mangaId: string): Promise<string[]> {
    const stored: string[] | undefined = this.excludedScanlators.get(mangaId);
    if (stored === undefined) return [];
    // Sorted to match the ArkData implementation's `ORDER BY scanlator`; the two
    // repositories must agree on what the UI shows, not just on the contents.
    return stored.slice().sort((a: string, b: string): number => a < b ? -1 : a > b ? 1 : 0);
  }

  async saveExcludedScanlators(mangaId: string, scanlators: string[]): Promise<void> {
    // Same normalization as ArkData: a whitespace-only name is not a real
    // scanlation group (upstream `ifBlank { null }`), so it must never become
    // an exclusion row. Keeping the two repositories byte-for-byte equivalent
    // here matters because their badge numbers are compared in tests.
    const cleaned: string[] = scanlators.filter((item: string): boolean => item.trim().length > 0);
    this.excludedScanlators.set(mangaId, cleaned);
  }

  async mergeExcludedScanlators(mangaId: string, scanlators: string[]): Promise<void> {
    const merged = new Set<string>(this.excludedScanlators.get(mangaId) ?? []);
    for (const scanlator of scanlators) {
      if (scanlator.trim().length > 0) merged.add(scanlator);
    }
    if (merged.size > 0) this.excludedScanlators.set(mangaId, Array.from(merged));
  }

  async listUpdates(hideExcludedScanlators: boolean = false, recentAfter?: number, fetchedAfter?: number): Promise<UpdateItem[]> {
    const rows: UpdateItem[] = [];
    for (const chapter of this.chapters) {
      if (hideExcludedScanlators && !this.isChapterVisible(chapter)) continue;
      const manga = this.manga.find((item: MangaSummary): boolean => item.id === chapter.mangaId);
      if (!manga) continue;
      const fetched = Number(chapter.dateFetch ?? 0);
      const published = Number(chapter.dateUpload ?? 0) || fetched;
      if (recentAfter === undefined ? chapter.read : (!manga.favorite ||
        fetched <= (this.sortMeta.get(chapter.mangaId)?.dateAdded ?? 0) ||
        !(published > recentAfter || (fetchedAfter !== undefined && fetched > fetchedAfter)))) continue;
      const progress = this.progress.get(chapter.mangaId);
      const lastPageRead = progress?.chapterId === chapter.id ? progress.pageIndex :
        this.history.find((item: ReadingHistoryItem): boolean => item.chapterId === chapter.id)?.pageIndex ??
        this.chapterBackupPages.get(chapter.id) ?? 0;
      rows.push({
        chapterId: chapter.id, mangaId: chapter.mangaId, mangaTitle: manga.title, chapterName: chapter.name,
        pageCount: chapter.pageCount, updatedAt: Date.now(), dateFetch: chapter.dateFetch, coverUri: manga.customCoverUri ?? manga.coverUri,
        read: chapter.read, bookmark: chapter.bookmark ?? false, downloaded: chapter.downloaded, lastPageRead,
        hasPageOffset: progress?.chapterId === chapter.id && progress.scrollRatio > 0
      });
    }
    rows.sort((a: UpdateItem, b: UpdateItem): number => Number(b.dateFetch ?? 0) - Number(a.dateFetch ?? 0));
    return recentAfter === undefined ? rows : rows.slice(0, 500);
  }

  async saveChapter(chapter: ChapterSummary): Promise<void> {
    // Mirrors the ArkData schema, where `chapter.manga_id` is a foreign key on
    // `manga(id)`. Without this the in-memory repository accepted orphan chapters
    // and the same ordering mistake only surfaced on a device as
    // "SQLite: Abort due to constraint violation."
    if (!this.manga.some((item: MangaSummary): boolean => item.id === chapter.mangaId)) {
      throw new Error(`chapter ${chapter.id} references missing manga ${chapter.mangaId}`);
    }
    const index: number = this.chapters.findIndex((item: ChapterSummary): boolean => item.id === chapter.id);
    if (index >= 0) {
      const previous: ChapterSummary = this.chapters[index];
      this.chapters[index] = {
        id: chapter.id,
        mangaId: chapter.mangaId,
        name: chapter.name,
        chapterNumber: chapter.chapterNumber,
        read: chapter.read,
        downloaded: chapter.downloaded,
        pageCount: chapter.pageCount,
        bookmark: chapter.bookmark ?? previous.bookmark,
        dateFetch: chapter.dateFetch ?? previous.dateFetch,
        dateUpload: chapter.dateUpload ?? previous.dateUpload,
        // ArkTS forbids object spread, so every field that saveChapter can carry
        // MUST be listed here. Dropping sourceOrder/scanlator on an update would
        // silently erase the sort key and the scanlation group — the same class
        // of bug as the three rebuild sites in MangaDetailsPage (§111/§112).
        sourceOrder: chapter.sourceOrder ?? previous.sourceOrder,
        scanlator: chapter.scanlator ?? previous.scanlator
      };
    } else this.chapters.push(chapter);
  }

  async saveRemoteChapter(chapter: RemoteChapterMetadata): Promise<void> {
    await this.saveRemoteChapters(chapter.mangaId, [chapter]);
  }

  async saveRemoteChapters(mangaId: string, chapters: RemoteChapterMetadata[]): Promise<string[]> {
    if (chapters.length === 0) return [];
    if (!this.manga.some((manga: MangaSummary): boolean => manga.id === mangaId)) {
      throw new Error(`章节所属漫画不存在：${mangaId}`);
    }
    const positions = new Map<string, number>();
    for (let index = 0; index < this.chapters.length; index++) positions.set(this.chapters[index].id, index);
    const added: string[] = [];
    let changed = false;
    for (const chapter of chapters) {
      const position = positions.get(chapter.id);
      const previous = position === undefined ? undefined : this.chapters[position];
      const updated: ChapterSummary = {
        id: chapter.id, mangaId, name: chapter.name, chapterNumber: chapter.chapterNumber,
        read: previous?.read ?? false, downloaded: previous?.downloaded ?? false, pageCount: previous?.pageCount ?? 0,
        bookmark: previous?.bookmark, dateFetch: previous ? previous.dateFetch : chapter.dateFetch,
        dateUpload: chapter.dateUpload ?? previous?.dateUpload, sourceOrder: chapter.sourceOrder,
        scanlator: chapter.scanlator ?? previous?.scanlator
      };
      if (!previous || previous.name !== updated.name || previous.chapterNumber !== updated.chapterNumber ||
        previous.sourceOrder !== updated.sourceOrder || previous.dateUpload !== updated.dateUpload ||
        previous.scanlator !== updated.scanlator) changed = true;
      if (position !== undefined) this.chapters[position] = updated;
      else {
        positions.set(chapter.id, this.chapters.length);
        this.chapters.push(updated);
        added.push(chapter.id);
      }
    }
    if (changed) {
      const meta = this.sortMeta.get(mangaId);
      this.sortMeta.set(mangaId, {
        dateAdded: meta?.dateAdded, lastRead: meta?.lastRead, latestUpload: meta?.latestUpload,
        chapterFetchedAt: meta?.chapterFetchedAt, totalChapters: meta?.totalChapters,
        fetchInterval: meta?.fetchInterval, nextUpdateAt: meta?.nextUpdateAt, lastUpdate: Date.now()
      });
    }
    return added;
  }

  async markChapterRead(chapterId: string, read: boolean, includeDuplicates: boolean = false,
    canWrite?: () => boolean): Promise<void> {
    if (canWrite?.() === false) return;
    // Route through saveChapter instead of rebuilding the object here: ArkTS
    // forbids object spread, and every hand-written rebuild kept dropping newly
    // added fields (sourceOrder, scanlator). saveChapter's `?? previous` merge
    // preserves all optional metadata, so this can never erase the scanlation
    // group again — which would otherwise un-hide a chapter behind the user's
    // back and make the unread badge jump (§112.6).
    const chapter: ChapterSummary | undefined = this.chapters.find((item: ChapterSummary): boolean => item.id === chapterId);
    if (!chapter) return;
    if (read && includeDuplicates && chapter.chapterNumber >= 0) {
      const duplicates = this.chapters.filter((item: ChapterSummary): boolean => !item.read &&
        item.id !== chapterId && item.mangaId === chapter.mangaId && item.chapterNumber === chapter.chapterNumber);
      for (const duplicate of duplicates) await this.markChapterRead(duplicate.id, true, false, canWrite);
      if (canWrite?.() === false) return;
    }
    await this.saveChapter({
      id: chapter.id, mangaId: chapter.mangaId, name: chapter.name,
      chapterNumber: chapter.chapterNumber, read,
      downloaded: chapter.downloaded, pageCount: chapter.pageCount
    });
    if (!read && this.chapterBackupPages.has(chapterId)) this.chapterBackupPages.set(chapterId, 0);
  }

  async markChapterBookmarked(chapterId: string, bookmark: boolean): Promise<void> {
    const chapter = this.chapters.find((item: ChapterSummary): boolean => item.id === chapterId);
    if (chapter) await this.saveChapter({
      id: chapter.id, mangaId: chapter.mangaId, name: chapter.name, chapterNumber: chapter.chapterNumber,
      read: chapter.read, downloaded: chapter.downloaded, pageCount: chapter.pageCount, bookmark
    });
  }

  async markChapterDownloaded(chapterId: string, downloaded: boolean): Promise<void> {
    // Same reason as markChapterRead: let saveChapter preserve optional metadata.
    const chapter: ChapterSummary | undefined = this.chapters.find((item: ChapterSummary): boolean => item.id === chapterId);
    if (chapter) await this.saveChapter({
      id: chapter.id, mangaId: chapter.mangaId, name: chapter.name,
      chapterNumber: chapter.chapterNumber, read: chapter.read,
      downloaded, pageCount: chapter.pageCount
    });
  }

  async listPages(chapterId: string): Promise<PageDescriptor[]> {
    return (this.pages.get(chapterId) ?? []).slice();
  }

  async saveChapterPagesIfMissing(chapterId: string, pages: PageDescriptor[]): Promise<PageDescriptor[]> {
    const existing = this.pages.get(chapterId);
    // Rows with neither a URL nor a local file carry no image (seeded or
    // partially written); they must not count as a populated cache.
    if (existing && existing.some((page: PageDescriptor): boolean =>
      (page.url ?? '').length > 0 || (page.localUri ?? '').length > 0)) return existing.slice();
    if (pages.length === 0) return [];
    const index = this.chapters.findIndex((chapter: ChapterSummary): boolean => chapter.id === chapterId);
    if (index < 0) throw new Error('下载章节不存在');
    const chapter = this.chapters[index];
    const ordered = pages.slice().sort((a: PageDescriptor, b: PageDescriptor): number => a.index - b.index);
    this.chapters[index] = {
      id: chapter.id, mangaId: chapter.mangaId, name: chapter.name, chapterNumber: chapter.chapterNumber,
      read: chapter.read, downloaded: chapter.downloaded, pageCount: ordered.length,
      bookmark: chapter.bookmark, dateFetch: chapter.dateFetch, dateUpload: chapter.dateUpload,
      // Preserve sort/scanlation metadata: ArkTS has no object spread, so a
      // missing field here is silently dropped on every page-cache rebuild.
      sourceOrder: chapter.sourceOrder, scanlator: chapter.scanlator
    };
    this.pages.set(chapterId, ordered);
    return ordered.slice();
  }

  async clearChapterPages(chapterId: string): Promise<void> {
    this.pages.delete(chapterId);
  }

  async savePage(chapterId: string, page: PageDescriptor): Promise<void> {
    // Mirrors `page.chapter_id` being a foreign key on `chapter(id)`.
    if (!this.chapters.some((item: ChapterSummary): boolean => item.id === chapterId)) {
      throw new Error(`page ${page.index} references missing chapter ${chapterId}`);
    }
    const current: PageDescriptor[] = this.pages.get(chapterId) ?? [];
    const index: number = current.findIndex((item: PageDescriptor): boolean => item.index === page.index);
    if (index >= 0) current[index] = page;
    else current.push(page);
    current.sort((a: PageDescriptor, b: PageDescriptor): number => a.index - b.index);
    this.pages.set(chapterId, current);
  }

  async commitDownloadedPage(taskId: string, chapterId: string, page: PageDescriptor, localUri: string,
    completedPages: number, retiredFiles?: string[]): Promise<'saved' | 'stopped' | 'changed'> {
    const taskIndex = this.downloads.findIndex((task: DownloadTask): boolean =>
      task.id === taskId && task.chapterId === chapterId && task.state === 'running');
    if (taskIndex < 0) return 'stopped';
    const pages = this.pages.get(chapterId);
    if (!pages) return 'changed';
    const index = pages.findIndex((item: PageDescriptor): boolean => item.index === page.index);
    const current = pages[index];
    if (!current || current.url !== page.url || current.localUri !== page.localUri || current.ruleRevision !== page.ruleRevision ||
      JSON.stringify(current.headers) !== JSON.stringify(page.headers)) return 'changed';
    pages[index] = { index: current.index, url: current.url, headers: current.headers, localUri, ruleRevision: current.ruleRevision };
    const task = this.downloads[taskIndex];
    await this.updateDownloadTask(task.id, task.state, completedPages, task.error);
    const previousUri = retiredFiles && page.localUri?.startsWith('file://') ? page.localUri : undefined;
    if (previousUri && previousUri !== localUri) {
      const path = previousUri.substring(7);
      const referenced = Array.from(this.pages.values()).some((chapterPages: PageDescriptor[]): boolean =>
        chapterPages.some((item: PageDescriptor): boolean => item.localUri === previousUri || item.localUri === path ||
          item.url === previousUri || item.url === path));
      if (!referenced) retiredFiles?.push(previousUri);
    }
    return 'saved';
  }

  async finishDownload(taskId: string, chapterId: string, auditedPages: PageDescriptor[], completedPages: number,
    totalPages: number, allLocal: boolean, archive?: DownloadArchiveCommit): Promise<'saved' | 'stopped' | 'changed'> {
    if (!this.downloads.some((task: DownloadTask): boolean =>
      task.id === taskId && task.chapterId === chapterId && task.state === 'running')) return 'stopped';
    if (!matchingPageSnapshot(auditedPages, this.pages.get(chapterId) ?? []) ||
      !this.chapters.some((chapter: ChapterSummary): boolean => chapter.id === chapterId)) return 'changed';
    if (allLocal && archive) {
      this.pages.set(chapterId, auditedPages.map((page: PageDescriptor): PageDescriptor => ({
        index: page.index, url: page.url, headers: page.headers, localUri: archive.uri, ruleRevision: page.ruleRevision
      })));
      const retired = new Set<string>();
      for (const page of auditedPages) {
        if (page.localUri) retired.add(page.localUri);
      }
      this.pages.forEach((entries: PageDescriptor[]): void => {
        for (const page of entries) {
          retired.delete(page.url.startsWith('file://') ? page.url : `file://${page.url}`);
          if (page.localUri) retired.delete(page.localUri.startsWith('file://') ? page.localUri : `file://${page.localUri}`);
        }
      });
      for (const uri of retired) archive.retired.push(uri);
    }
    await Promise.all([
      this.markChapterDownloaded(chapterId, allLocal),
      this.updateDownloadTask(taskId, allLocal ? 'completed' : 'failed', completedPages,
        allLocal ? undefined : '部分页面仍未保存到本地', totalPages)
    ]);
    return 'saved';
  }

  async reconcileCompletedDownloads(chapterId: string, localPages: number, totalPages: number, auditedPages?: PageDescriptor[]): Promise<void> {
    const complete: boolean = totalPages > 0 && localPages === totalPages;
    if (auditedPages) {
      if (!matchingPageSnapshot(auditedPages, this.pages.get(chapterId) ?? [])) return;
      const affected = this.downloads.filter((task: DownloadTask): boolean => task.chapterId === chapterId &&
        (complete ? task.state === 'failed' && task.error === OFFLINE_DOWNLOAD_DAMAGED : task.state === 'completed'));
      if (!complete || affected.length > 0) await this.markChapterDownloaded(chapterId, complete);
      for (const task of affected) {
        await this.updateDownloadTask(task.id, complete ? 'completed' : 'failed', localPages,
          complete ? undefined : OFFLINE_DOWNLOAD_DAMAGED, totalPages);
      }
      return;
    }
    for (const task of this.downloads) {
      if (task.chapterId !== chapterId || task.state !== 'completed' ||
        (complete && task.completedPages === localPages && task.totalPages === totalPages)) continue;
      await this.updateDownloadTask(task.id, complete ? 'completed' : 'failed', localPages,
        complete ? undefined : '章节图片已更新，请重试下载', totalPages);
    }
  }

  async getProgress(mangaId: string): Promise<ReaderProgress | undefined> { return this.progress.get(mangaId); }
  async saveProgress(progress: ReaderProgress, canWrite?: () => boolean): Promise<void> {
    if (canWrite?.() !== false) this.progress.set(progress.mangaId, progress);
  }

  async getChapterBackupPage(mangaId: string, chapterId: string): Promise<number> {
    return this.chapters.some((item: ChapterSummary): boolean => item.id === chapterId && item.mangaId === mangaId)
      ? this.chapterBackupPages.get(chapterId) ?? 0 : 0;
  }

  async saveChapterBackupPageIfMissing(mangaId: string, chapterId: string, pageIndex: number): Promise<void> {
    if (this.chapterBackupPages.has(chapterId) || this.progress.get(mangaId)?.chapterId === chapterId ||
      this.history.some((item: ReadingHistoryItem): boolean => item.chapterId === chapterId && item.mangaId === mangaId)) return;
    if (this.chapters.some((item: ChapterSummary): boolean => item.id === chapterId && item.mangaId === mangaId)) {
      this.chapterBackupPages.set(chapterId, pageIndex);
    }
  }

  async recordHistory(mangaId: string, chapterId: string, pageIndex: number, readAt?: number,
    canWrite?: () => boolean): Promise<void> {
    if (canWrite?.() === false) return;
    const manga: MangaSummary | undefined = this.manga.find((item: MangaSummary): boolean => item.id === mangaId);
    const chapter: ChapterSummary | undefined = this.chapters.find((item: ChapterSummary): boolean => item.id === chapterId);
    if (!manga || !chapter) return;
    if (this.chapterBackupPages.has(chapterId)) this.chapterBackupPages.set(chapterId, 0);
    const when: number = readAt !== undefined && Number.isFinite(readAt) && readAt > 0 ? readAt : Date.now();
    this.history = this.history.filter((item: ReadingHistoryItem): boolean => item.chapterId !== chapterId);
    this.history.unshift({
      id: `${mangaId}-${chapterId}`,
      mangaId,
      chapterId,
      mangaTitle: manga.title,
      chapterName: chapter.name,
      chapterNumber: chapter.chapterNumber,
      pageIndex,
      readAt: when
    });
    this.history.sort((a: ReadingHistoryItem, b: ReadingHistoryItem): number => b.readAt - a.readAt);
  }

  async getChapterHistoryPosition(mangaId: string, chapterId: string): Promise<ChapterHistoryPosition | undefined> {
    return this.history.find((item: ReadingHistoryItem): boolean =>
      item.mangaId === mangaId && item.chapterId === chapterId);
  }

  async listHistory(limit: number = 30): Promise<ReadingHistoryItem[]> {
    return this.history.slice(0, Math.max(limit, 0));
  }

  async listHistoryOverview(limit: number = 30): Promise<ReadingHistoryItem[]> {
    const cap: number = Math.max(limit, 0);
    if (cap === 0) return [];
    // `this.history` is already sorted newest-first, so the first row seen for a
    // manga is its most recent chapter — no second pass or re-sort needed.
    const seen: Set<string> = new Set<string>();
    const rows: ReadingHistoryItem[] = [];
    for (const item of this.history) {
      if (seen.has(item.mangaId)) continue;
      seen.add(item.mangaId);
      rows.push(item);
      if (rows.length >= cap) break;
    }
    return rows;
  }

  async removeHistoryEntry(chapterId: string): Promise<void> {
    this.history = this.history.filter((item: ReadingHistoryItem): boolean => item.chapterId !== chapterId);
  }

  async removeHistoryByManga(mangaId: string): Promise<void> {
    this.history = this.history.filter((item: ReadingHistoryItem): boolean => item.mangaId !== mangaId);
  }

  async clearHistory(): Promise<void> {
    this.history = [];
  }

  async getReaderSettings(): Promise<ReaderSettings> { return this.readerSettings; }
  async saveReaderSettings(settings: ReaderSettings): Promise<void> { this.readerSettings = settings; }

  async getMangaReaderSettings(mangaId: string): Promise<MangaReaderSettings | undefined> {
    return this.mangaReaderSettings.get(mangaId);
  }

  async saveMangaReaderSettings(mangaId: string, settings: MangaReaderSettings | undefined): Promise<void> {
    if (settings === undefined) {
      this.mangaReaderSettings.delete(mangaId);
    } else if (this.manga.some((item: MangaSummary): boolean => item.id === mangaId)) {
      this.mangaReaderSettings.set(mangaId, { mode: settings.mode, rtl: settings.rtl });
    }
  }

  async saveMangaReaderSettingsIfMissing(mangaId: string, settings: MangaReaderSettings): Promise<void> {
    if (!this.mangaReaderSettings.has(mangaId)) await this.saveMangaReaderSettings(mangaId, settings);
  }
  async resetMangaReaderSettings(): Promise<void> {
    this.mangaReaderSettings.clear();
  }
  async getUpdateSchedule(): Promise<UpdateScheduleState> { return this.updateSchedule; }
  async saveReleasePeriodRestriction(enabled: boolean): Promise<void> {
    this.updateSchedule = {
      enabled: this.updateSchedule.enabled,
      intervalMs: this.updateSchedule.intervalMs,
      lastCheckAt: this.updateSchedule.lastCheckAt,
      lastResult: this.updateSchedule.lastResult,
      skipOutsideReleasePeriod: enabled
    };
  }
  async saveUpdateScheduleSettings(enabled: boolean, intervalMs: number): Promise<void> {
    this.updateSchedule = {
      skipOutsideReleasePeriod: this.updateSchedule.skipOutsideReleasePeriod,
      enabled,
      intervalMs,
      lastCheckAt: this.updateSchedule.lastCheckAt,
      lastResult: this.updateSchedule.lastResult
    };
  }
  async saveUpdateCheckResult(lastCheckAt: number | undefined, lastResult: string): Promise<void> {
    this.updateSchedule = {
      skipOutsideReleasePeriod: this.updateSchedule.skipOutsideReleasePeriod,
      enabled: this.updateSchedule.enabled,
      intervalMs: this.updateSchedule.intervalMs,
      lastCheckAt: lastCheckAt ?? this.updateSchedule.lastCheckAt,
      lastResult
    };
  }
  async getDownloadTask(id: string): Promise<DownloadTask | undefined> {
    return this.downloads.find((task: DownloadTask): boolean => task.id === id);
  }
  async listDownloadTasks(): Promise<DownloadTask[]> { return this.downloads.slice(); }
  async listBookDownloadBatches(): Promise<BookDownloadBatch[]> {
    const result: BookDownloadBatch[] = [];
    for (const entry of this.bookDownloadBatches.entries()) {
      const mangaId = entry[0];
      const ids = new Set(entry[1]);
      const chapters = this.chapters.filter((chapter: ChapterSummary): boolean =>
        chapter.mangaId === mangaId && ids.has(chapter.id));
      if (chapters.length === 0) continue;
      result.push({
        mangaId,
        chapterIds: chapters.map((chapter: ChapterSummary): string => chapter.id),
        downloadedChapterIds: chapters.filter((chapter: ChapterSummary): boolean => chapter.downloaded)
          .map((chapter: ChapterSummary): string => chapter.id)
      });
    }
    return result;
  }
  async saveBookDownloadBatch(mangaId: string, chapterIds: string[]): Promise<void> {
    this.bookDownloadBatches.set(mangaId, chapterIds.slice());
  }
  async reorderDownloads(ids: string[]): Promise<void> {
    const order = new Map<string, number>();
    ids.forEach((id: string, index: number) => order.set(id, index));
    this.downloads.sort((left: DownloadTask, right: DownloadTask) =>
      (order.get(left.id) ?? ids.length) - (order.get(right.id) ?? ids.length));
  }
  async saveDownloadTask(task: DownloadTask): Promise<void> {
    const index: number = this.downloads.findIndex((item: DownloadTask): boolean => item.id === task.id);
    if (index >= 0) this.downloads[index] = task; else this.downloads.push(task);
  }
  async clearCompletedDownloads(): Promise<void> { this.downloads = this.downloads.filter((item: DownloadTask): boolean => item.state !== 'completed'); }

  async enqueueReadDownloadCleanup(chapterIds: string[], slots: number): Promise<void> {
    for (const id of chapterIds) {
      if (!this.pendingReadCleanup.has(id) && this.chapters.some((chapter: ChapterSummary): boolean => chapter.id === id && chapter.read)) {
        this.pendingReadCleanup.set(id, { slots, snapshot: readCleanupSnapshot(this.pages.get(id) ?? []), retired: [] });
      }
    }
  }

  async listReadDownloadCleanup(): Promise<string[]> {
    return Array.from(this.pendingReadCleanup.keys());
  }

  async finishReadDownloadCleanup(chapterId: string): Promise<void> {
    this.pendingReadCleanup.delete(chapterId);
  }

  async removeChapterDownloads(chapterId: string, managedDirectory: string, protection?: ReadDownloadProtection,
    pendingCleanup?: boolean): Promise<string[] | undefined> {
    if (this.downloads.some((task: DownloadTask): boolean => task.chapterId === chapterId &&
      (task.state === 'queued' || task.state === 'running'))) return undefined;
    if (protection) {
      const chapter = this.chapters.find((item: ChapterSummary): boolean => item.id === chapterId);
      if (!chapter?.read || (!protection.allowBookmarked && chapter.bookmark)) return [];
      const categories = await this.listMangaCategoryIds(chapter.mangaId);
      if ((categories.length > 0 ? categories : ['0']).some((id: string) => protection.excludedCategories.includes(id))) return [];
    }
    const pages = this.pages.get(chapterId) ?? [];
    const pending = pendingCleanup ? this.pendingReadCleanup.get(chapterId) : undefined;
    if (pendingCleanup && (!pending || pending.slots !== protection?.afterReadSlots)) return [];
    const detachEligible = !pending || pending.snapshot === readCleanupSnapshot(pages);
    const detached = new Set<string>();
    const remaining = pages.map((page: PageDescriptor): PageDescriptor => {
      const uri = managedDownloadUri(page, managedDirectory);
      if (!detachEligible || uri === undefined) return page;
      detached.add(uri);
      return { index: page.index, url: page.url, headers: page.headers, ruleRevision: page.ruleRevision };
    });
    if (detached.size > 0) {
      this.pages.set(chapterId, remaining);
      this.downloads = this.downloads.filter((task: DownloadTask): boolean => task.chapterId !== chapterId);
      await this.markChapterDownloaded(chapterId, false);
    }
    if (pendingCleanup) {
      for (const uri of pending?.retired ?? []) {
        if (uri.startsWith('file://') && isManagedDownloadPath(uri.substring(7), managedDirectory)) detached.add(uri);
      }
    }
    if (detached.size === 0) return [];
    this.pages.forEach((entries: PageDescriptor[]): void => {
      for (const page of entries) {
        detached.delete(page.url.startsWith('file://') ? page.url : `file://${page.url}`);
        const uri = page.localUri;
        if (uri) detached.delete(uri.startsWith('file://') ? uri : `file://${uri}`);
      }
    });
    const unreferenced = Array.from(detached);
    if (pending) pending.retired = unreferenced;
    return unreferenced;
  }

  async updateDownloadTask(id: string, state: DownloadState, completedPages?: number, error?: string, totalPages?: number, expectedStates?: DownloadState[]): Promise<void> {
    const item: DownloadTask | undefined = this.downloads.find((task: DownloadTask): boolean => task.id === id);
    if (!item || (expectedStates !== undefined && !expectedStates.includes(item.state))) return;
    await this.saveDownloadTask({ id: item.id, mangaId: item.mangaId, chapterId: item.chapterId, mangaTitle: item.mangaTitle,
      chapterName: item.chapterName, state, completedPages: completedPages ?? item.completedPages,
      totalPages: totalPages ?? item.totalPages, error, sourceId: item.sourceId, sourceName: item.sourceName,
      chapterNumber: item.chapterNumber, dateUpload: item.dateUpload, updatedAt: Date.now() });
  }

  async listCategories(): Promise<LibraryCategory[]> {
    const rows: LibraryCategory[] = this.categories.slice();
    rows.sort((a: LibraryCategory, b: LibraryCategory): number => a.sortOrder - b.sortOrder);
    return rows;
  }

  async saveCategory(category: LibraryCategory): Promise<void> {
    const index: number = this.categories.findIndex((item: LibraryCategory): boolean => item.id === category.id);
    if (index >= 0) this.categories[index] = category;
    else this.categories.push(category);
  }

  async saveCategoryOrder(ids: string[]): Promise<void> {
    this.categories = this.categories.map((item: LibraryCategory): LibraryCategory => {
      const index = ids.indexOf(item.id);
      if (index < 0) return item;
      return { id: item.id, name: item.name, sortOrder: index, backupOrder: item.backupOrder, flags: item.flags };
    });
  }

  async removeCategory(categoryId: string): Promise<void> {
    this.categories = this.categories.filter((item: LibraryCategory): boolean => item.id !== categoryId);
    this.mangaCategories.forEach((ids: string[], mangaId: string): void => {
      const kept: string[] = ids.filter((id: string): boolean => id !== categoryId);
      this.mangaCategories.set(mangaId, kept);
    });
  }

  async listMangaCategories(): Promise<Map<string, string[]>> {
    const links = new Map<string, string[]>();
    this.mangaCategories.forEach((ids: string[], mangaId: string) => { links.set(mangaId, ids.slice()); });
    return links;
  }

  async listMangaCategoryIds(mangaId: string): Promise<string[]> {
    return (this.mangaCategories.get(mangaId) ?? []).slice();
  }

  async setMangaCategories(mangaId: string, categoryIds: string[]): Promise<void> {
    this.mangaCategories.set(mangaId, categoryIds.slice());
  }

  async setMangaCategoryMembership(mangaId: string, categoryId: string, selected: boolean): Promise<void> {
    const current = this.mangaCategories.get(mangaId) ?? [];
    if (!selected) {
      this.mangaCategories.set(mangaId, current.filter((id: string): boolean => id !== categoryId));
    } else if (!current.includes(categoryId)) {
      this.mangaCategories.set(mangaId, current.concat(categoryId));
    }
  }

  async addMangaToCategory(mangaIds: string[], categoryId: string): Promise<void> {
    if (!this.categories.some((category: LibraryCategory) => category.id === categoryId)) return;
    for (const mangaId of mangaIds) {
      if (!this.manga.some((item: MangaSummary) => item.id === mangaId && item.favorite)) continue;
      const current = this.mangaCategories.get(mangaId) ?? [];
      if (!current.includes(categoryId)) this.mangaCategories.set(mangaId, current.concat(categoryId));
    }
  }

  async categoryCounts(): Promise<Map<string, number>> {
    const counts: Map<string, number> = new Map();
    this.mangaCategories.forEach((ids: string[]): void => {
      for (let i: number = 0; i < ids.length; i++) {
        counts.set(ids[i], (counts.get(ids[i]) ?? 0) + 1);
      }
    });
    return counts;
  }

  /**
   * In-memory equivalent of a DB transaction: snapshot everything, restore the
   * snapshot if `work` throws. Keeps the harness able to test rollback semantics
   * without ArkData.
   */
  async runInTransaction<T>(work: (repository: LibraryRepository) => Promise<T>): Promise<T> {
    const mangaSnapshot: MangaSummary[] = this.manga.map((item: MangaSummary): MangaSummary => item);
    const chapterSnapshot: ChapterSummary[] = this.chapters.map((item: ChapterSummary): ChapterSummary => item);
    const chapterBackupPagesSnapshot = new Map(this.chapterBackupPages);
    const downloadSnapshot: DownloadTask[] = this.downloads.slice();
    const bookBatchSnapshot = new Map(this.bookDownloadBatches);
    const categorySnapshot: LibraryCategory[] = this.categories.map((item: LibraryCategory): LibraryCategory => item);
    const linkSnapshot: Map<string, string[]> = new Map<string, string[]>();
    this.mangaCategories.forEach((ids: string[], mangaId: string): void => {
      linkSnapshot.set(mangaId, ids.slice());
    });
    const progressSnapshot: Map<string, ReaderProgress> = new Map<string, ReaderProgress>();
    this.progress.forEach((value: ReaderProgress, key: string): void => {
      progressSnapshot.set(key, value);
    });
    const pageSnapshot: Map<string, PageDescriptor[]> = new Map<string, PageDescriptor[]>();
    this.pages.forEach((pages: PageDescriptor[], key: string): void => { pageSnapshot.set(key, pages.slice()); });
    const sortMetaSnapshot: Map<string, MangaSortMeta> = new Map<string, MangaSortMeta>();
    this.sortMeta.forEach((value: MangaSortMeta, key: string): void => { sortMetaSnapshot.set(key, value); });
    const chapterFlagsSnapshot: Map<string, string> = new Map<string, string>();
    this.chapterFlags.forEach((value: string, key: string): void => { chapterFlagsSnapshot.set(key, value); });
    const mangaReaderSettingsSnapshot: Map<string, MangaReaderSettings> = new Map<string, MangaReaderSettings>();
    this.mangaReaderSettings.forEach((value: MangaReaderSettings, key: string): void => {
      mangaReaderSettingsSnapshot.set(key, value);
    });
    const fingerprintSnapshot: Map<string, string> = new Map<string, string>();
    this.localComicFingerprints.forEach((id: string, fingerprint: string): void => { fingerprintSnapshot.set(fingerprint, id); });
    const scanlatorSnapshot: Map<string, string[]> = new Map<string, string[]>();
    this.excludedScanlators.forEach((value: string[], key: string): void => { scanlatorSnapshot.set(key, value.slice()); });
    const historySnapshot: ReadingHistoryItem[] = this.history.map((item: ReadingHistoryItem): ReadingHistoryItem => item);
    const restoreSessionSnapshot = new Map<string, RestoreSession>(this.restoreSessions);
    const restoreEntrySnapshot = this.restoreEntries.slice();
    try {
      return await work(this);
    } catch (error) {
      this.manga = mangaSnapshot;
      this.chapters = chapterSnapshot;
      this.chapterBackupPages = chapterBackupPagesSnapshot;
      this.downloads = downloadSnapshot;
      this.bookDownloadBatches = bookBatchSnapshot;
      this.categories = categorySnapshot;
      this.mangaCategories = linkSnapshot;
      this.progress = progressSnapshot;
      this.history = historySnapshot;
      this.pages = pageSnapshot;
      this.sortMeta = sortMetaSnapshot;
      this.chapterFlags = chapterFlagsSnapshot;
      this.mangaReaderSettings = mangaReaderSettingsSnapshot;
      this.localComicFingerprints = fingerprintSnapshot;
      this.excludedScanlators = scanlatorSnapshot;
      this.restoreSessions = restoreSessionSnapshot;
      this.restoreEntries = restoreEntrySnapshot;
      // ArkTS (arkts-limited-throw) forbids rethrowing an untyped catch value.
      throw error instanceof Error ? error : new Error(String(error));
    }
  }

  async getLatestRunningRestoreSession(): Promise<RestoreSession | undefined> {
    return Array.from(this.restoreSessions.values())
      .filter((session: RestoreSession): boolean => session.state === 'running')
      .sort((a: RestoreSession, b: RestoreSession): number => b.updatedAt - a.updatedAt || a.id.localeCompare(b.id))[0];
  }

  async getRestoreSession(sessionId: string): Promise<RestoreSession | undefined> {
    return this.restoreSessions.get(sessionId);
  }

  async saveRestoreSession(session: RestoreSession): Promise<void> {
    this.restoreSessions.set(session.id, session);
  }

  async listRestoreEntries(sessionId: string): Promise<RestoreEntry[]> {
    return this.restoreEntries.filter((item: RestoreEntry): boolean => item.sessionId === sessionId).slice();
  }

  async saveRestoreEntry(entry: RestoreEntry): Promise<void> {
    const index: number = this.restoreEntries.findIndex((item: RestoreEntry): boolean =>
      item.sessionId === entry.sessionId && item.mangaId === entry.mangaId);
    if (index >= 0) this.restoreEntries[index] = entry;
    else this.restoreEntries.push(entry);
  }

  async clearRestoreSession(sessionId: string): Promise<void> {
    this.restoreSessions.delete(sessionId);
    this.restoreEntries = this.restoreEntries.filter((item: RestoreEntry): boolean => item.sessionId !== sessionId);
  }

  async pruneRestoreSessions(keepIds: string[], maxAgeMs: number, onPruned?: (session: RestoreSession) => void): Promise<string[]> {
    // A negative retention window would put the cutoff in the future and wipe
    // sessions that are only seconds old, so treat it as "expire immediately".
    const cutoff: number = Date.now() - Math.max(0, maxAgeMs);
    const victims: RestoreSession[] = [];
    this.restoreSessions.forEach((session: RestoreSession): void => {
      if (session.state !== 'completed') return;
      if (session.updatedAt >= cutoff) return;
      if (keepIds.includes(session.id)) return;
      victims.push(session);
    });
    victims.sort((a: RestoreSession, b: RestoreSession): number => a.updatedAt - b.updatedAt);
    const pruned: string[] = [];
    victims.forEach((session: RestoreSession): void => {
      if (onPruned !== undefined) {
        onPruned(session);
      }
      this.restoreSessions.delete(session.id);
      this.restoreEntries = this.restoreEntries.filter((item: RestoreEntry): boolean => item.sessionId !== session.id);
      pruned.push(session.id);
    });
    return pruned;
  }

  async listSourceMappings(): Promise<SourceMapping[]> {
    const rows: SourceMapping[] = [];
    this.sourceMappings.forEach((mapping: SourceMapping): void => {
      rows.push(mapping);
    });
    rows.sort((a: SourceMapping, b: SourceMapping): number => a.originalSourceId < b.originalSourceId ? -1 : a.originalSourceId > b.originalSourceId ? 1 : 0);
    return rows;
  }

  async getSourceMapping(originalSourceId: string): Promise<SourceMapping | undefined> {
    return this.sourceMappings.get(originalSourceId);
  }

  async saveSourceMapping(mapping: SourceMapping): Promise<void> {
    this.sourceMappings.set(mapping.originalSourceId, mapping);
  }

  async removeSourceMapping(originalSourceId: string): Promise<void> {
    this.sourceMappings.delete(originalSourceId);
  }
}
