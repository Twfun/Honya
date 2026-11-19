import { ChapterSummary, MangaSortMeta } from '../domain/Models';
import { LibraryRepository } from '../library/LibraryRepository';

const DAY_MS: number = 86400000;
export const MAX_RELEASE_INTERVAL: number = 28;

export interface UpcomingUpdate {
  readonly mangaId: string;
  readonly title: string;
  readonly coverUri?: string;
  readonly nextUpdateAt: number;
  readonly fetchInterval: number;
  readonly categoryIds: string[];
}

function startOfLocalDay(timestamp: number): number {
  const date = new Date(timestamp);
  date.setHours(0, 0, 0, 0);
  return date.getTime();
}

function calendarDay(timestamp: number): number {
  const date = new Date(timestamp);
  return Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()) / DAY_MS;
}

function releaseDays(chapters: ChapterSummary[], upload: boolean, limit: number): number[] {
  const timestamps: number[] = chapters
    .map((chapter: ChapterSummary): number => Number((upload ? chapter.dateUpload : chapter.dateFetch) ?? 0))
    .filter((timestamp: number): boolean => Number.isFinite(timestamp) && timestamp >= 0 && (!upload || timestamp > 0))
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
  const today = startOfLocalDay(now);
  if (previous !== undefined && previous >= today - DAY_MS && previous <= today + DAY_MS + 1) return previous;
  const latest = startOfLocalDay(lastUpdate > 0 ? lastUpdate : now);
  const elapsedDays = Math.trunc((now - latest) / DAY_MS);
  let delta = Math.abs(interval);
  if (interval >= 0) {
    while (delta < MAX_RELEASE_INTERVAL && Math.floor(elapsedDays / delta) + 1 > 10) {
      delta = Math.min(delta * 2, MAX_RELEASE_INTERVAL);
    }
  }
  return latest + (Math.floor(elapsedDays / delta) + 1) * Math.abs(interval) * DAY_MS;
}

export function releasePeriodUpperBound(now: number): number {
  return startOfLocalDay(now) + DAY_MS;
}

export async function saveReleaseInterval(repository: LibraryRepository, mangaId: string,
  days: number, now: number = Date.now()): Promise<void> {
  const previous = (await repository.listMangaSortMeta()).get(mangaId);
  const excluded = new Set<string>(await repository.listExcludedScanlators(mangaId));
  const chapters = (await repository.listChapters(mangaId)).filter((chapter: ChapterSummary): boolean =>
    !chapter.scanlator || !excluded.has(chapter.scanlator));
  const fetchInterval = days === 0 ? calculateFetchInterval(chapters) : -days;
  const nextUpdateAt = calculateNextUpdate(previous?.lastUpdate ?? 0, fetchInterval, now, previous?.nextUpdateAt);
  await repository.saveMangaSortMeta(mangaId, {
    dateAdded: previous?.dateAdded, lastRead: previous?.lastRead, latestUpload: previous?.latestUpload,
    chapterFetchedAt: previous?.chapterFetchedAt, totalChapters: previous?.totalChapters, lastUpdate: previous?.lastUpdate,
    fetchInterval, nextUpdateAt
  });
}

export async function recordReleaseSync(repository: LibraryRepository, mangaId: string,
  now: number = Date.now()): Promise<void> {
  const metadata = await repository.listMangaSortMeta();
  const previous = metadata.get(mangaId);
  const excluded = new Set<string>(await repository.listExcludedScanlators(mangaId));
  const chapters = (await repository.listChapters(mangaId)).filter((chapter: ChapterSummary): boolean =>
    !chapter.scanlator || !excluded.has(chapter.scanlator));
  const previousInterval = previous?.fetchInterval ?? 0;
  const fetchInterval = previousInterval < 0 ? previousInterval : calculateFetchInterval(chapters);
  const meta: MangaSortMeta = {
    dateAdded: previous?.dateAdded, lastRead: previous?.lastRead, latestUpload: previous?.latestUpload,
    chapterFetchedAt: previous?.chapterFetchedAt, totalChapters: previous?.totalChapters, lastUpdate: now,
    fetchInterval, nextUpdateAt: calculateNextUpdate(previous?.lastUpdate ?? 0, fetchInterval, now, previous?.nextUpdateAt)
  };
  await repository.saveMangaSortMeta(mangaId, meta);
}

export async function listUpcomingUpdates(repository: LibraryRepository, now: number = Date.now()): Promise<UpcomingUpdate[]> {
  const manga = await repository.listManga(undefined, undefined, true);
  const metadata = await repository.listMangaSortMeta();
  const start = startOfLocalDay(now);
  const predictions: UpcomingUpdate[] = [];
  for (const item of manga) {
    const lastUpdate = metadata.get(item.id)?.lastUpdate ?? 0;
    const status = item.backupDetails?.status;
    if (!item.sourceId || lastUpdate <= 0 || (status !== 1 && status !== 4)) continue;
    const estimate = metadata.get(item.id);
    const fetchInterval = estimate?.fetchInterval ?? 0;
    const nextUpdateAt = estimate?.nextUpdateAt ?? 0;
    if (fetchInterval === 0) continue;
    if (nextUpdateAt < start) continue;
    predictions.push({
      mangaId: item.id, title: item.title, coverUri: item.coverUri, nextUpdateAt, fetchInterval,
      categoryIds: await repository.listMangaCategoryIds(item.id)
    });
  }
  return predictions.sort((a: UpcomingUpdate, b: UpcomingUpdate): number => a.nextUpdateAt - b.nextUpdateAt);
}
