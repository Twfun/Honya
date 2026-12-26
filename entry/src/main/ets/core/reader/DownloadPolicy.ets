import { ChapterSummary, DownloadTask, PageDescriptor } from '../domain/Models';

export const WAITING_FOR_DOWNLOAD_NETWORK: string = '等待网络连接';

export interface DownloadBatchProgress {
  readonly percent: number;
  readonly completed: number;
  readonly total: number;
}

function chapterDownloadFraction(task: DownloadTask): number {
  if (task.state === 'completed') return 1;
  return task.totalPages > 0 && Number.isFinite(task.completedPages) ?
    Math.max(0, Math.min(1, task.completedPages / task.totalPages)) : 0;
}

export function chapterDownloadPercent(task: DownloadTask): number {
  return task.state === 'completed' ? 100 : Math.min(99, Math.floor(100 * chapterDownloadFraction(task)));
}

export function downloadBatchProgress(tasks: DownloadTask[], chapterIds: string[],
  downloadedChapterIds: string[] = []): DownloadBatchProgress {
  const chapters = new Set<string>(chapterIds);
  const total = chapters.size;
  let completed = 0;
  let progress = 0;
  for (const task of tasks) {
    if (task.state === 'cancelled' || !chapters.delete(task.chapterId)) continue;
    if (task.state === 'completed') completed++;
    progress += chapterDownloadFraction(task);
  }
  for (const id of downloadedChapterIds) {
    if (!chapters.delete(id)) continue;
    completed++;
    progress++;
  }
  const percent = total === 0 ? 0 : completed === total ? 100 : Math.min(99, Math.floor(progress * 100 / total));
  return { percent, completed, total };
}

export function chapterDownloadLabel(task?: DownloadTask): string {
  if (!task || task.state === 'cancelled') return '';
  return `${chapterDownloadPercent(task)}%`;
}

export function downloadTaskStatusText(task: DownloadTask, waitingForWifi: boolean): string {
  switch (task.state) {
    case 'queued':
      if (task.error === WAITING_FOR_DOWNLOAD_NETWORK) return WAITING_FOR_DOWNLOAD_NETWORK;
      return waitingForWifi ? '等待 Wi-Fi' : '排队中';
    case 'running': return '下载中';
    case 'paused': return '已暂停';
    case 'completed': return '已完成';
    case 'failed': return '下载失败';
    case 'cancelled': return '已取消';
  }
}

export function chapterDownloadStatusText(chapter: ChapterSummary, tasks: DownloadTask[], waitingForWifi: boolean): string {
  if (chapter.downloaded) return '';
  const task = tasks.find((item: DownloadTask): boolean => item.chapterId === chapter.id);
  if (!task || task.state === 'cancelled' || task.state === 'completed') return '';
  return downloadTaskStatusText(task, waitingForWifi);
}

export function hasUnreflectedCompletedDownload(chapters: ChapterSummary[], tasks: DownloadTask[]): boolean {
  const pending = new Set<string>(chapters.filter((chapter: ChapterSummary): boolean => !chapter.downloaded)
    .map((chapter: ChapterSummary): string => chapter.id));
  return tasks.some((task: DownloadTask): boolean => task.state === 'completed' && pending.has(task.chapterId));
}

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
