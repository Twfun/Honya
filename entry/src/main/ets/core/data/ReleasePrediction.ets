import { ChapterSummary } from '../domain/Models';
import { LibraryRepository } from '../library/LibraryRepository';

const DAY_MS: number = 86400000;
export const MAX_RELEASE_INTERVAL: number = 28;
const releaseWrites = new Map<LibraryRepository, Map<string, Promise<void>>>();

export interface UpcomingUpdate {
  readonly mangaId: string;
  readonly title: string;
  readonly coverUri?: string;
  readonly nextUpdateAt: number;
  readonly fetchInterval: number;
  readonly categoryIds: string[];
}

function startOfLocalDay(timestamp: number, offset: number = 0): number {
  const date = new Date(timestamp);
  date.setDate(date.getDate() + offset);
  return date.setHours(0, 0, 0, 0);
}

function calendarDay(timestamp: number): number {
  const date = new Date(timestamp);
  return Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()) / DAY_MS;
}

function releaseDays(chapters: ChapterSummary[], upload: boolean, limit: number): number[] {
  const timestamps: number[] = chapters
    .map((chapter: ChapterSummary): number => Number((upload ? chapter.dateUpload : chapter.dateFetch) ?? 0))
    .filter((timestamp: number): boolean => Number.isFinite(timestamp) && timestamp > 0)
    .sort((a: number, b: number): number => b - a);
  const days: Set<number> = new Set();
  for (const timestamp of timestamps) {
    const day = calendarDay(timestamp);
    if (Number.isFinite(day)) days.add(day);
    if (days.size >= limit) break;
  }
  return Array.from(days);
}

export function calculateFetchInterval(chapters: ChapterSummary[]): number {
  const limit = chapters.length <= 8 ? 3 : 10;
  const uploads = releaseDays(chapters, true, limit);
  const days = uploads.length >= 3 ? uploads : releaseDays(chapters, false, limit);
  if (days.length < 3) return 7;
  const gaps: number[] = [];
  for (let i = 1; i < days.length; i++) gaps.push(days[i - 1] - days[i]);
  gaps.sort((a: number, b: number): number => a - b);
  return Math.min(MAX_RELEASE_INTERVAL, Math.max(1, gaps[Math.floor((gaps.length - 1) / 2)]));
}

export function calculateNextUpdate(lastUpdate: number, interval: number, now: number, previous?: number): number {
  if (previous !== undefined && previous >= startOfLocalDay(now, -1) && previous <= releasePeriodUpperBound(now) &&
    previous === startOfLocalDay(previous)) return previous;
  const latest = lastUpdate > 0 ? lastUpdate : now;
  const elapsedDays = calendarDay(now) - calendarDay(latest);
  let delta = Number.isFinite(interval) && Math.abs(interval) >= 1 ? Math.floor(Math.abs(interval)) : 7;
  if (interval >= 0) {
    while (delta < MAX_RELEASE_INTERVAL && Math.floor(elapsedDays / delta) + 1 > 10) {
      delta = Math.min(delta * 2, MAX_RELEASE_INTERVAL);
    }
  }
  return startOfLocalDay(latest, (Math.floor(elapsedDays / delta) + 1) * delta);
}

export function releasePeriodUpperBound(now: number): number {
  return startOfLocalDay(now, 1);
}

export function saveReleaseInterval(repository: LibraryRepository, mangaId: string,
  days: number, now: number = Date.now()): Promise<void> {
  return updateReleaseEstimate(repository, mangaId, now, days);
}

export function recordReleaseSync(repository: LibraryRepository, mangaId: string,
  now: number = Date.now()): Promise<void> {
  return updateReleaseEstimate(repository, mangaId, now);
}

function updateReleaseEstimate(repository: LibraryRepository, mangaId: string, now: number, days?: number): Promise<void> {
  const writes = releaseWrites.get(repository) ?? new Map<string, Promise<void>>();
  releaseWrites.set(repository, writes);
  const pending = (writes.get(mangaId) ?? Promise.resolve()).catch(() => {}).then(async (): Promise<void> => {
    const previous = await repository.getMangaReleaseMeta(mangaId);
    let fetchInterval = days === undefined ? previous?.fetchInterval ?? 0 : -days;
    if (fetchInterval >= 0) {
      const excluded = new Set<string>(await repository.listExcludedScanlators(mangaId));
      const chapters = (await repository.listChapters(mangaId)).filter((chapter: ChapterSummary): boolean =>
        !chapter.scanlator || !excluded.has(chapter.scanlator));
      fetchInterval = calculateFetchInterval(chapters);
    }
    const nextUpdateAt = calculateNextUpdate(previous?.lastUpdate ?? 0, fetchInterval, now,
      days === undefined ? previous?.nextUpdateAt : undefined);
    await repository.saveMangaReleaseMeta(mangaId, fetchInterval, nextUpdateAt);
  }).finally(() => {
    if (writes.get(mangaId) !== pending) return;
    writes.delete(mangaId);
    if (writes.size === 0) releaseWrites.delete(repository);
  });
  writes.set(mangaId, pending);
  return pending;
}

export async function listUpcomingUpdates(repository: LibraryRepository, now: number = Date.now()): Promise<UpcomingUpdate[]> {
  const manga = await repository.listManga(undefined, undefined, true);
  const metadata = await repository.listMangaSortMeta();
  const categoryLinks = await repository.listMangaCategories();
  const start = startOfLocalDay(now);
  const predictions: UpcomingUpdate[] = [];
  for (const item of manga) {
    const status = item.backupDetails?.status;
    if (!item.sourceId || (status !== 1 && status !== 4)) continue;
    const estimate = metadata.get(item.id);
    const fetchInterval = estimate?.fetchInterval ?? 0;
    const nextUpdateAt = estimate?.nextUpdateAt ?? 0;
    if (fetchInterval === 0 || !Number.isFinite(nextUpdateAt) || nextUpdateAt < start) continue;
    predictions.push({
      mangaId: item.id, title: item.title, coverUri: item.coverUri, nextUpdateAt, fetchInterval,
      categoryIds: categoryLinks.get(item.id) ?? []
    });
  }
  return predictions.sort((a: UpcomingUpdate, b: UpcomingUpdate): number => a.nextUpdateAt - b.nextUpdateAt);
}
