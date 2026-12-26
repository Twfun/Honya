import type { BackupTracking } from '../backup/BackupCodec';

export type ReaderCommandSource = 'touch' | 'key' | 'system';

export interface ReaderCommand {
  readonly kind: 'next' | 'previous' | 'toggleControls' | 'openSettings';
  readonly source: ReaderCommandSource;
  readonly issuedAt: number;
}

export interface ReaderProgress {
  readonly mangaId: string;
  readonly chapterId: string;
  readonly pageIndex: number;
  readonly scrollRatio: number;
  readonly updatedAt: number;
}

export interface MangaBackupDetails {
  readonly tracking?: BackupTracking[];
  readonly notes?: string;
  readonly artist?: string;
  readonly author?: string;
  readonly description?: string;
  readonly aliases?: string[];
  readonly genre: string[];
  readonly status: number;
}

export interface MangaSummary {
  readonly backupDetails?: MangaBackupDetails;
  readonly id: string;
  readonly sourceId: string;
  readonly title: string;
  readonly coverUri?: string;
  readonly customCoverUri?: string;
  readonly favorite: boolean;
  readonly unreadCount: number;
}

/**
 * Optional library-sort metadata, kept OUT of MangaSummary on purpose.
 *
 * MangaSummary is rebuilt by many callers (browse pages, update checks, backup
 * merge) and persisted through `saveManga` as a whole ValuesBucket. Adding these
 * fields there would let any ordinary re-save silently overwrite backup-imported
 * values with null. A separate row + separate repository methods keeps the
 * metadata authoritative and leaves every existing caller untouched.
 *
 * All values are milliseconds or plain counts, already clamped through
 * `longToSafeNumber` (Kotlin Long must never reach a JS number lossy).
 * `undefined` means "no data" — sorting treats it exactly like upstream's
 * `coalesce(..., 0)`, never as a fabricated value.
 *
 * Verified against mihon-main/data/src/main/sqldelight/tachiyomi/view/libraryView.sq
 * and mihon-main/app/src/main/java/eu/kanade/tachiyomi/ui/library/LibraryViewModel.kt:
 *   TOTAL_CHAPTERS   <- count(*) of chapters          (totalCount)
 *   LATEST_CHAPTER   <- max(chapters.date_upload)     (latestUpload)
 *   CHAPTER_FETCH_DATE <- max(chapters.date_fetch)    (chapterFetchedAt)
 *   LAST_READ        <- max(history.last_read)        (lastRead)
 *   DATE_ADDED       <- manga.dateAdded               (backup field 13)
 * LAST_UPDATE / TRACKER_MEAN are deliberately ABSENT: the backup format has no
 * manga.lastUpdate (the 1.x field is commented out) and local `updated_at` is a
 * write timestamp, not the upstream "last update" of the source. Faking either
 * would violate design §14.
 */
export interface MangaSortMeta {
  readonly dateAdded?: number;
  readonly lastRead?: number;
  readonly latestUpload?: number;
  readonly chapterFetchedAt?: number;
  readonly totalChapters?: number;
  /**
   * When this device last observed the chapter list change, mirroring upstream
   * `manga.lastUpdate`. Verified verbatim:
   *   mihon-main/app/src/main/java/eu/kanade/domain/manga/interactor/UpdateManga.kt:38
   *     awaitUpdateLastUpdate -> MangaUpdate(lastUpdate = now)
   *   sole caller SyncChaptersWithSource.kt:231 with the comment
   *     "last_update actually represents last time the chapter list changed at all"
   * It is NOT the source's server-side update time, and it is NOT written by
   * `UpdateMangaFromRemote` (checked: that MangaUpdate carries no lastUpdate).
   * A backup never supplies it (BackupManga's 1.x @ProtoNumber(11) is commented
   * out), so it stays undefined until this device syncs chapters itself —
   * which is exactly what upstream would also find on a fresh install.
   */
  readonly lastUpdate?: number;
  readonly fetchInterval?: number;
  readonly nextUpdateAt?: number;
}

/**
 * A bookshelf category restored from a Mihon BackupCategory.
 *
 * `backupOrder` / `flags` are kept as decimal strings because the upstream Kotlin
 * fields are Long and may exceed Number.MAX_SAFE_INTEGER. `backupOrder` is the
 * linkage key used by BackupManga.categories (those Longs are category *orders*,
 * not ids — see Mihon's CategoriesBackupCreator / MangaRestorer.restoreCategories).
 * `sortOrder` is a small numeric display index assigned locally when the category
 * is first created; it is never used to resolve backup references.
 */
export interface LibraryCategory {
  readonly id: string;
  readonly name: string;
  readonly sortOrder: number;
  readonly backupOrder: string;
  readonly flags: string;
}

/**
 * A backup-import session. One row per imported file, keyed by the file's
 * SHA-256 so re-importing the same backup resumes rather than restarting.
 *
 * Design §10.2 asks for 分批事务写入 with 失败恢复; §14 lists "写入中杀进程" as a
 * fault-recovery case. A session row plus per-manga entries let an interrupted
 * import resume without redoing (or duplicating) finished manga.
 */
export type RestoreSessionState = 'running' | 'completed' | 'abandoned';

export interface RestoreSession {
  /** SHA-256 (hex) of the backup file — stable across re-picks of the same file. */
  readonly id: string;
  readonly fileName: string;
  /** Copy of the picked file kept in app storage so a resume needs no re-pick. */
  readonly stagedPath: string;
  readonly totalManga: number;
  readonly doneManga: number;
  readonly failedManga: number;
  readonly state: RestoreSessionState;
  readonly createdAt: number;
  readonly updatedAt: number;
}

/** Per-manga completion record inside a RestoreSession. */
export interface RestoreEntry {
  readonly sessionId: string;
  readonly mangaId: string;
  readonly ok: boolean;
  readonly message: string;
}

/**
 * A manual binding from a backup's original source id to a source that exists
 * locally (design §10.2 step 5: 未匹配源保留原 ID/URL/名称为离线书架条目，
 * 用户后来可手动映射源).
 *
 * Manga ids are `${sourceId}:${remoteId}`, so a restored manga whose source was
 * not installed keeps the backup's Long source id in its id forever. Rather than
 * rewriting ids (which would orphan chapters, pages, progress and history), we
 * record the user's choice here and resolve it at lookup time.
 */
export interface SourceMapping {
  /** The source id as it appears in the manga id — the backup's original Long. */
  readonly originalSourceId: string;
  /** Name the backup declared for this source (BackupSource.name), '' when unknown. */
  readonly declaredName: string;
  /** Local catalogue source id the user bound it to; '' while still unmapped. */
  readonly mappedSourceId: string;
  /** Display name captured at mapping time, for the offline list. */
  readonly mappedName: string;
  readonly updatedAt: number;
}

/** A library source id that has no catalogue entry, with its shelf footprint. */
export interface OfflineSource {
  readonly sourceId: string;
  /** Name from the backup's BackupSource, when the backup declared one. */
  readonly declaredName: string;
  readonly mangaCount: number;
  /** Empty when the user has not mapped it yet. */
  readonly mappedSourceId: string;
  readonly mappedName: string;
}

export interface ChapterSummary {
  readonly id: string;
  readonly mangaId: string;
  readonly name: string;
  readonly chapterNumber: number;
  readonly read: boolean;
  readonly downloaded: boolean;
  readonly pageCount: number;
  readonly lastPageRead?: number;
  readonly bookmark?: boolean;
  readonly dateFetch?: string;
  readonly dateUpload?: string;
  /**
   * The source's own listing ordinal for this chapter, captured at sync time
   * (upstream `SyncChaptersWithSource: .copy(sourceOrder = i.toLong())`).
   * Undefined for rows written before the column existed — the chapter list
   * falls back to reading order for those rather than inventing 0.
   */
  readonly sourceOrder?: number;
  /**
   * The scanlation group that published this chapter, exactly as the source reported it
   * (upstream `Chapter.scanlator: String?`, stored in `chapters.scanlator`).
   *
   * Mihon keys its scanlator filter off this string: a chapter is hidden from the chapter
   * list when its scanlator appears in that manga's `excluded_scanlators` set. Undefined
   * means the source did not attribute the chapter to any group — such chapters are never
   * filtered out, because the upstream SQL joins on equality and a NULL scanlator matches
   * no exclusion row.
   */
  readonly scanlator?: string;
}

export interface PageDescriptor {
  readonly index: number;
  readonly url: string;
  readonly headers?: Record<string, string>;
  readonly localUri?: string;
  readonly ruleRevision?: string;
}

export interface ReadingHistoryItem {
  readonly chapterNumber?: number;
  readonly id: string;
  readonly mangaId: string;
  readonly chapterId: string;
  readonly mangaTitle: string;
  readonly chapterName: string;
  readonly pageIndex: number;
  readonly readAt: number;
}

export interface ResolvedImageSource {
  readonly url: string;
  readonly headers?: Record<string, string>;
  readonly cacheKey: string;
}

export type ReaderMode = '单页' | '纵向单页' | '连续' | '连续有间距' | '双页';

export interface MangaReaderSettings {
  readonly mode: ReaderMode;
  readonly rtl: boolean;
}

export interface ReaderModeChoice extends MangaReaderSettings {
  readonly label: string;
}

export const READER_MODE_CHOICES: ReaderModeChoice[] = [
  { label: '单页式（从左到右）', mode: '单页', rtl: false },
  { label: '单页式（从右到左）', mode: '单页', rtl: true },
  { label: '单页式（从上到下）', mode: '纵向单页', rtl: false },
  { label: '条漫', mode: '连续', rtl: false },
  { label: '条漫（页间有空隙）', mode: '连续有间距', rtl: false },
  { label: '双页', mode: '双页', rtl: false }
];

export function readerModeLabel(mode: ReaderMode, rtl: boolean): string {
  return READER_MODE_CHOICES.find((choice: ReaderModeChoice): boolean =>
    choice.mode === mode && (mode !== '单页' || choice.rtl === rtl))?.label ?? mode;
}

export function isContinuousReaderMode(mode: ReaderMode): boolean {
  return mode === '连续' || mode === '连续有间距';
}

export function readerModeFromViewerFlag(flag: number): MangaReaderSettings | undefined {
  if (flag < 1 || flag > 5) return undefined;
  const choice = READER_MODE_CHOICES[flag - 1];
  return { mode: choice.mode, rtl: choice.rtl };
}

export function readerModeToViewerFlag(settings: MangaReaderSettings): number | undefined {
  if (settings.mode === '双页') return undefined;
  const index = READER_MODE_CHOICES.findIndex((choice: ReaderModeChoice): boolean =>
    choice.mode === settings.mode && (settings.mode !== '单页' || choice.rtl === settings.rtl));
  return index < 0 ? undefined : index + 1;
}

export interface ReaderSettings extends MangaReaderSettings {
  readonly autoHideControls: boolean;
}

export type DownloadState = 'queued' | 'running' | 'paused' | 'completed' | 'failed' | 'cancelled';

export interface BookDownloadBatch {
  readonly mangaId: string;
  readonly chapterIds: string[];
  readonly downloadedChapterIds: string[];
}

export interface DownloadTask {
  readonly id: string;
  readonly mangaId: string;
  readonly chapterId: string;
  readonly mangaTitle: string;
  readonly chapterName: string;
  readonly state: DownloadState;
  readonly completedPages: number;
  readonly totalPages: number;
  readonly error?: string;
  readonly sourceId?: string;
  readonly sourceName?: string;
  readonly chapterNumber?: number;
  readonly dateUpload?: string;
  readonly updatedAt: number;
}

export interface UpdateItem {
  readonly chapterId: string;
  readonly mangaId: string;
  readonly mangaTitle: string;
  readonly chapterName: string;
  readonly pageCount: number;
  readonly updatedAt: number;
  readonly dateFetch?: string;
  readonly coverUri?: string;
  readonly read: boolean;
  readonly bookmark: boolean;
  readonly downloaded: boolean;
  readonly lastPageRead: number;
  readonly hasPageOffset: boolean;
}

/**
 * Persisted state for the OPTIONAL foreground library-update check (design §9).
 * Kept in the domain layer so both repositories, the throttle policy, and the
 * settings UI share one type without a cross-layer import.
 *
 * This is deliberately NOT a background-task schedule: `enabled` is a user
 * opt-in (default false, never network access without consent), `lastCheckAt`
 * is the epoch ms of the last SUCCESSFUL foreground check (0 = never), and
 * `intervalMs` is a self-chosen throttle (0/unset = the policy's default).
 */
export interface UpdateScheduleState {
  readonly skipOutsideReleasePeriod?: boolean;
  readonly enabled: boolean;
  readonly lastCheckAt: number;
  readonly intervalMs: number;
  /** Human-readable summary of the last check, so results are visible in settings. */
  readonly lastResult?: string;
}

