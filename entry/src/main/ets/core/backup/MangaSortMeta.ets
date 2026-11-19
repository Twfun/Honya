/**
 * Derive library-sort metadata from a decoded Mihon backup manga.
 *
 * Zero `@ohos` imports: this module is run verbatim by the Node harness.
 *
 * Field mapping verified against:
 *   mihon-main/data/src/main/sqldelight/tachiyomi/view/libraryView.sq
 *   mihon-main/app/src/main/java/eu/kanade/tachiyomi/ui/library/LibraryViewModel.kt
 *
 *   dateAdded         <- BackupManga.dateAdded          (field 13)
 *   lastRead          <- max(BackupHistory.lastRead)    (BackupHistory field 2)
 *   latestUpload      <- max(BackupChapter.dateUpload)  (BackupChapter field 8)
 *   chapterFetchedAt  <- max(BackupChapter.dateFetch)   (BackupChapter field 7)
 *   totalChapters     <- manga.chapters.length          (view: count(*))
 *
 * All Kotlin Longs are DECIMAL STRINGS in the decoded backup. They are clamped
 * through `longToSafeNumber` before becoming JS numbers — a value beyond
 * Number.MAX_SAFE_INTEGER, negative, or non-finite becomes `undefined` (unknown)
 * rather than a lossy number. `undefined` means "no data", never a fabricated 0.
 *
 * DELIBERATELY NOT DERIVED:
 *   - lastUpdate: BackupManga has no such field (the 1.x @ProtoNumber(11) is
 *     commented out upstream), so a backup can never supply it. It is written
 *     only by this device's own chapter sync (LibraryUpdateRuntime). Merging
 *     therefore PRESERVES the local value instead of taking it from the backup —
 *     otherwise every re-import would erase a genuine observation.
 *   - trackerMean: requires each tracker's 10-point score conversion; the app
 *     does not import tracker services (design §10 forbids importing tokens),
 *     so that sort mode remains honestly uncomputable (see CategorySortMode).
 */

import { BackupManga, longToSafeNumber } from './BackupCodec';
import { MangaSortMeta } from '../domain/Models';

/** Clamp a decimal-string Long to a finite, non-negative JS number or unknown. */
function safeTimestamp(value: string): number | undefined {
  const n: number = longToSafeNumber(value, -1);
  if (!Number.isFinite(n) || n < 0) return undefined;
  return n;
}

/** Largest valid timestamp in a list; all-invalid -> undefined. */
function maxTimestamp(values: string[]): number | undefined {
  let best: number | undefined = undefined;
  for (const value of values) {
    const n: number | undefined = safeTimestamp(value);
    if (n !== undefined && (best === undefined || n > best)) best = n;
  }
  return best;
}

/**
 * Merge a freshly derived backup row with the locally stored one.
 *
 * Design §10.2 default merge: history time takes the NEWER value; counts and
 * "first seen" dates keep the larger/local value so a re-import of an older
 * backup cannot shrink data we already have. `totalChapters` takes the max:
 * the local chapter table may have grown since the backup was made.
 */
export function mergeSortMeta(local: MangaSortMeta | undefined, incoming: MangaSortMeta): MangaSortMeta {
  if (!local) return incoming;
  const pickMax = (a: number | undefined, b: number | undefined): number | undefined => {
    if (a === undefined) return b;
    if (b === undefined) return a;
    return a > b ? a : b;
  };
  const merged: MangaSortMeta = {
    dateAdded: pickMax(local.dateAdded, incoming.dateAdded),
    lastRead: pickMax(local.lastRead, incoming.lastRead),
    latestUpload: pickMax(local.latestUpload, incoming.latestUpload),
    chapterFetchedAt: pickMax(local.chapterFetchedAt, incoming.chapterFetchedAt),
    totalChapters: pickMax(local.totalChapters, incoming.totalChapters),
    // A backup never carries lastUpdate, so the local observation always wins.
    lastUpdate: local.lastUpdate,
    fetchInterval: local.fetchInterval,
    nextUpdateAt: local.nextUpdateAt
  };
  return merged;
}

/** Derive the metadata row for one backup manga (no I/O, no side effects). */
export function deriveSortMeta(manga: BackupManga): MangaSortMeta {
  const uploads: string[] = [];
  const fetches: string[] = [];
  for (const chapter of manga.chapters) {
    uploads.push(chapter.dateUpload);
    fetches.push(chapter.dateFetch);
  }
  const reads: string[] = [];
  for (const history of manga.history) reads.push(history.lastRead);

  const meta: MangaSortMeta = {
    dateAdded: safeTimestamp(manga.dateAdded),
    lastRead: maxTimestamp(reads),
    latestUpload: maxTimestamp(uploads),
    chapterFetchedAt: maxTimestamp(fetches),
    totalChapters: manga.chapters.length
    // lastUpdate intentionally omitted: the backup format has no such field.
  };
  return meta;
}
