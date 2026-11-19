import { DownloadTask, PageDescriptor } from '../domain/Models';

export function moveDownloadSeries(tasks: DownloadTask[], mangaId: string, toTop: boolean): string[] {
  const selected: string[] = [];
  const others: string[] = [];
  for (const task of tasks) {
    (task.mangaId === mangaId ? selected : others).push(task.id);
  }
  return toTop ? selected.concat(others) : others.concat(selected);
}

/**
 * Pure download decisions, kept out of DownloadRuntime so they can be tested
 * without ArkData. Every helper is total: it never throws on malformed input.
 */

/** Space kept free so an almost-full disk cannot corrupt an in-flight write. */
export const DOWNLOAD_HEADROOM_BYTES: number = 8 * 1024 * 1024;

/**
 * Rough per-page budget for the disk-space precheck. Real pages vary widely, so
 * this only rejects downloads that clearly cannot fit; the per-page copy remains
 * the authoritative failure point.
 */
export const ESTIMATED_PAGE_BYTES: number = 512 * 1024;

export function estimateDownloadBytes(pageCount: number): number {
  if (!Number.isFinite(pageCount) || pageCount <= 0) return 0;
  return Math.floor(pageCount) * ESTIMATED_PAGE_BYTES;
}

export function pagesNeedingDownload(pages: PageDescriptor[], missingPositions: number[]): PageDescriptor[] {
  const missing = new Set<number>(missingPositions);
  return pages.filter((page: PageDescriptor, position: number): boolean => !page.localUri || missing.has(position));
}

/**
 * The saved count is displayed while queued. The download audits actual files before it starts.
 */
export function queuedCompletedCount(pages: PageDescriptor[], completedPages: number): number {
  const value: number = Number.isFinite(completedPages) ? Math.floor(completedPages) : 0;
  if (value <= 0) return 0;
  if (value >= pages.length) return pages.length;
  return value;
}

/** True when there is not enough room for `requiredBytes` plus headroom. */
export function isSpaceInsufficient(freeBytes: number | undefined, requiredBytes: number): boolean {
  if (freeBytes === undefined) return false; // Unknown must not block downloads.
  return freeBytes < requiredBytes + DOWNLOAD_HEADROOM_BYTES;
}

/**
 * A chapter with no pages cannot be downloaded. Marking it completed would
 * claim offline availability that does not exist (design §14 forbids fake success).
 */
export function canStartDownload(pages: PageDescriptor[]): boolean {
  return pages.length > 0;
}

export function formatMegabytes(bytes: number): string {
  if (!Number.isFinite(bytes) || bytes < 0) return '0 MB';
  return `${Math.round(bytes / (1024 * 1024))} MB`;
}

/** Human-readable failure text; never claims success. */
export function downloadErrorMessage(error: Error, freeBytes: number | undefined): string {
  const detail: string = error.message.length > 0 ? error.message : String(error);
  if (freeBytes !== undefined && freeBytes < DOWNLOAD_HEADROOM_BYTES) {
    return `存储空间不足（剩余 ${formatMegabytes(freeBytes)}）：${detail}`;
  }
  return `下载失败：${detail}`;
}
