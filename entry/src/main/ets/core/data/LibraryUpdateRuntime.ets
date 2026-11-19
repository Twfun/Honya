import { recordReleaseSync, releasePeriodUpperBound } from './ReleasePrediction';
import { ChapterSummary, MangaSortMeta, MangaSummary } from '../domain/Models';
import { LibraryRepository } from '../library/LibraryRepository';
import { reportableNewChapters } from '../library/ScanlatorFilter';
import { SourceCatalogEntry } from '../source/SourceCatalog';
import { adapterSupports, SourceAdapter, SourceChapter, SourceMangaDetails } from '../source/SourceAdapterContracts';
import { sourceRuntime } from '../source/SourceRuntime';

export interface LibraryUpdateOutcome {
  readonly mangaId: string;
  readonly title: string;
  readonly newChapters: number;
  readonly totalChapters: number;
  readonly error: string;
}

export function libraryUpdateNotificationText(outcomes: LibraryUpdateOutcome[], hidden: boolean): string {
  const updated = outcomes.filter((outcome: LibraryUpdateOutcome): boolean => outcome.newChapters > 0);
  if (updated.length === 0) return '';
  const summary = `${updated.length} 部漫画有更新`;
  if (hidden) return summary;
  const titles = updated.slice(0, 3).map((outcome: LibraryUpdateOutcome): string =>
    outcome.title.replace(/\s+/g, ' ').trim().slice(0, 72)).filter((title: string): boolean => title.length > 0);
  if (titles.length === 0) return summary;
  if (updated.length === 1) return titles[0];
  return `${summary}：${titles.join('、')}`;
}

export interface LibraryUpdateProgress {
  readonly done: number;
  readonly total: number;
  readonly currentTitle: string;
}

export interface LibraryCoverRefreshResult {
  readonly checked: number;
  readonly changed: number;
  readonly failed: number;
  readonly skipped: number;
}

export async function applyRemoteMangaDisplay(repository: LibraryRepository, manga: MangaSummary,
  details: SourceMangaDetails, updateTitles: boolean): Promise<boolean> {
  const title = (!manga.favorite || updateTitles) && details.title.trim().length > 0 && details.title !== manga.title
    ? details.title : undefined;
  const cover = details.coverUri && details.coverUri.trim().length > 0 && details.coverUri !== manga.coverUri
    ? details.coverUri : undefined;
  if (title === undefined && cover === undefined) return false;
  await repository.updateMangaRemoteDisplay(manga.id, manga.sourceId, title, cover);
  return true;
}

let activeCoverRefresh: Promise<LibraryCoverRefreshResult> | undefined;

export function refreshLibraryCovers(repository: LibraryRepository, updateTitles: boolean,
  onProgress?: (progress: LibraryUpdateProgress) => void): Promise<LibraryCoverRefreshResult> {
  if (activeCoverRefresh) return activeCoverRefresh;
  activeCoverRefresh = checkLibraryCovers(repository, updateTitles, onProgress).finally(() => {
    activeCoverRefresh = undefined;
  });
  return activeCoverRefresh;
}

async function checkLibraryCovers(repository: LibraryRepository, updateTitles: boolean,
  onProgress?: (progress: LibraryUpdateProgress) => void): Promise<LibraryCoverRefreshResult> {
  const favorites = await repository.listManga(undefined, undefined, true);
  const bySource = new Map<string, MangaSummary[]>();
  let skipped = 0;
  for (const manga of favorites) {
    if (!manga.sourceId || !remoteIdOf(manga.id)) {
      skipped++;
      continue;
    }
    const group = bySource.get(manga.sourceId) ?? [];
    group.push(manga);
    bySource.set(manga.sourceId, group);
  }
  const groups = Array.from(bySource.values());
  const total = favorites.length - skipped;
  let next = 0;
  let done = 0;
  let checked = 0;
  let changed = 0;
  let failed = 0;
  const work = async (): Promise<void> => {
    while (next < groups.length) {
      const group = groups[next++];
      for (const manga of group) {
        if (onProgress) onProgress({ done, total, currentTitle: manga.title });
        try {
          const entry = await sourceRuntime.findCatalogEntry(manga.sourceId);
          if (!entry || !entry.enabled) {
            skipped++;
            continue;
          }
          const adapter = await sourceRuntime.getAdapter(entry);
          if (!adapterSupports(adapter, 'details')) {
            skipped++;
            continue;
          }
          const details = await adapter.getDetails(remoteIdOf(manga.id));
          if (await applyRemoteMangaDisplay(repository, manga, details, updateTitles)) changed++;
          checked++;
        } catch (_) {
          failed++;
        } finally {
          done++;
          if (onProgress) onProgress({ done, total, currentTitle: manga.title });
        }
      }
    }
  };
  const workers: Promise<void>[] = [];
  for (let i = 0; i < Math.min(3, groups.length); i++) workers.push(work());
  await Promise.all(workers);
  return { checked, changed, failed, skipped };
}

/**
 * Mihon's library update: re-read the chapter list of every library manga from its own source,
 * insert the chapters that are new locally and keep read/downloaded/page state untouched.
 * Sources are queried through a bounded pool, and one failing manga never aborts the run.
 */
export interface AutoDownloadScope {
  readonly skipReadNumbers: boolean;
  readonly include: string[];
  readonly exclude: string[];
}

export class LibraryUpdateRuntime {
  private readonly repository: LibraryRepository;
  private readonly concurrency: number;
  private readonly onCompleted?: (outcomes: LibraryUpdateOutcome[]) => Promise<void>;
  private readonly autoDownloadScope?: AutoDownloadScope;
  private readonly enqueueNewChapter?: (title: string, chapter: ChapterSummary) => Promise<void>;

  constructor(repository: LibraryRepository, concurrency: number,
    enqueueNewChapter?: (title: string, chapter: ChapterSummary) => Promise<void>,
    onCompleted?: (outcomes: LibraryUpdateOutcome[]) => Promise<void>, autoDownloadScope?: AutoDownloadScope) {
    this.repository = repository;
    this.concurrency = concurrency < 1 ? 1 : concurrency;
    this.enqueueNewChapter = enqueueNewChapter;
    this.autoDownloadScope = autoDownloadScope;
    this.onCompleted = onCompleted;
  }

  async check(onProgress?: (progress: LibraryUpdateProgress) => void, categoryId?: string): Promise<LibraryUpdateOutcome[]> {
    // Updating a non-favorite placeholder row is pointless: it is only a
    // parent for chapters, not something the user follows.
    let library: MangaSummary[] = (await this.repository.listManga(undefined, categoryId, true))
      .filter((manga: MangaSummary): boolean => manga.sourceId.length > 0);
    const schedule = await this.repository.getUpdateSchedule();
    if (schedule.skipOutsideReleasePeriod !== false) {
      const metadata = await this.repository.listMangaSortMeta();
      const upperBound = releasePeriodUpperBound(Date.now());
      library = library.filter((manga: MangaSummary): boolean =>
        (metadata.get(manga.id)?.nextUpdateAt ?? 0) <= upperBound);
    }
    const outcomes: LibraryUpdateOutcome[] = [];
    let done: number = 0;
    let cursor: number = 0;
    const worker = async (): Promise<void> => {
      while (cursor < library.length) {
        const index: number = cursor;
        cursor++;
        const manga: MangaSummary = library[index];
        if (onProgress) onProgress({ done, total: library.length, currentTitle: manga.title });
        const outcome: LibraryUpdateOutcome = await this.checkOne(manga);
        outcomes.push(outcome);
        done++;
        if (onProgress) onProgress({ done, total: library.length, currentTitle: manga.title });
      }
    };
    const workers: Array<Promise<void>> = [];
    const workerCount: number = Math.min(this.concurrency, library.length);
    for (let index: number = 0; index < workerCount; index++) workers.push(worker());
    await Promise.all(workers);
    outcomes.sort((a: LibraryUpdateOutcome, b: LibraryUpdateOutcome): number => {
      if (a.newChapters !== b.newChapters) return b.newChapters - a.newChapters;
      return a.mangaId < b.mangaId ? -1 : a.mangaId > b.mangaId ? 1 : 0;
    });
    if (this.onCompleted) {
      await this.onCompleted(outcomes).catch(() => console.warn('Library update notification failed'));
    }
    return outcomes;
  }

  private async eligibleDownloads(mangaId: string, chapters: ChapterSummary[]): Promise<ChapterSummary[]> {
    const scope = this.autoDownloadScope;
    if (!scope || chapters.length === 0) return chapters;
    if (scope.include.length > 0 || scope.exclude.length > 0) {
      const memberships = await this.repository.listMangaCategoryIds(mangaId);
      const categoryIds = memberships.length === 0 ? ['0'] : memberships;
      if (categoryIds.some((id: string): boolean => scope.exclude.includes(id)) ||
        (scope.include.length > 0 && !categoryIds.some((id: string): boolean => scope.include.includes(id)))) {
        return [];
      }
    }
    if (!scope.skipReadNumbers) return chapters;
    const readNumbers = new Set<number>();
    for (const chapter of await this.repository.listChapters(mangaId)) {
      if (chapter.read && chapter.chapterNumber >= 0) readNumbers.add(chapter.chapterNumber);
    }
    return chapters.filter((chapter: ChapterSummary): boolean => !readNumbers.has(chapter.chapterNumber));
  }

  private async checkOne(manga: MangaSummary): Promise<LibraryUpdateOutcome> {
    try {
      const remoteId: string = remoteIdOf(manga.id);
      if (remoteId.length === 0) return fail(manga, '书架条目没有记录来源漫画地址');
      const entry: SourceCatalogEntry | undefined = await sourceRuntime.findCatalogEntry(manga.sourceId);
      if (!entry) return fail(manga, `来源 ${manga.sourceId} 已不在目录中`);
      const adapter: SourceAdapter = await sourceRuntime.getAdapter(entry);
      if (!adapterSupports(adapter, 'chapters')) return fail(manga, '该来源的适配器不支持目录');
      const chapters = await sourceRuntime.getChapters(manga.id, adapter, remoteId);
      const added: ChapterSummary[] = await this.merge(manga.id, chapters);
      await recordReleaseSync(this.repository, manga.id);
      // Upstream SyncChaptersWithSource.kt:235 filters excluded scanlators out of
      // the list it REPORTS, not out of the list it stores. Using the reported
      // count here means the update badge matches what the chapter list shows,
      // while the chapters themselves stay in the database so un-excluding the
      // group restores them immediately.
      const excluded: string[] = await this.repository.listExcludedScanlators(manga.id);
      const reportable: ChapterSummary[] = reportableNewChapters(added, excluded);
      if (this.enqueueNewChapter) {
        const eligible = await this.eligibleDownloads(manga.id, reportable).catch((error: Error): ChapterSummary[] => {
          console.error(`Auto-download scope lookup failed: ${String(error)}`);
          return [];
        });
        for (const chapter of eligible) {
          if (chapter.downloaded || chapter.read) continue;
          try {
            await this.enqueueNewChapter(manga.title, chapter);
          } catch (error) {
            console.error(`Auto-download enqueue failed: ${String(error)}`);
          }
        }
      }
      return { mangaId: manga.id, title: manga.title, newChapters: reportable.length, totalChapters: chapters.length, error: '' };
    } catch (error) {
      return fail(manga, error instanceof Error ? error.message : String(error));
    }
  }

  /** Returns the chapters this sync ADDED (not the whole list), so the caller can
   *  apply the scanlator exclusion to exactly the new ones like upstream does. */
  private async merge(mangaId: string, chapters: SourceChapter[]): Promise<ChapterSummary[]> {
    const existing: ChapterSummary[] = await this.repository.listChapters(mangaId);
    const known: Map<string, ChapterSummary> = new Map<string, ChapterSummary>();
    for (const item of existing) known.set(item.id, item);
    const added: ChapterSummary[] = [];
    const fetchedAt: number = Date.now();
    for (let index: number = 0; index < chapters.length; index++) {
      const chapter: SourceChapter = chapters[index];
      const id: string = `${mangaId}#${chapter.remoteId}`;
      const previous: ChapterSummary | undefined = known.get(id);
      await this.repository.saveChapter({
        id,
        mangaId,
        name: chapter.name,
        chapterNumber: chapter.chapterNumber,
        read: previous ? previous.read : false,
        downloaded: previous ? previous.downloaded : false,
        pageCount: previous ? previous.pageCount : 0,
        dateFetch: previous ? previous.dateFetch : String(fetchedAt + chapters.length - index),
        // The source told us when it published this chapter; the reader used to
        // drop it, leaving date_upload permanently empty and making "更新时间"
        // sorting impossible. Undefined stays undefined so a later sync can
        // still fill it in, and saveChapter keeps the previous value otherwise.
        dateUpload: chapter.dateUploaded !== undefined ? String(chapter.dateUploaded) : undefined,
        // Upstream records the source's own listing ordinal here
        // (SyncChaptersWithSource: .copy(sourceOrder = i.toLong())), which is
        // what CHAPTER_SORTING_SOURCE orders by.
        sourceOrder: index,
        // The scanlation group, needed by the scanlator filter. It rides along on
        // `saveChapter`'s update path too, so a source that starts attributing an
        // existing chapter (or stops) is reflected without dropping local state.
        scanlator: chapter.scanlator
      });
      if (!previous) {
        // saveChapter wrote the row, but the CALLER needs the same shape the
        // repository returns so `reportableNewChapters` can read `scanlator`.
        added.push({
          id,
          mangaId,
          name: chapter.name,
          chapterNumber: chapter.chapterNumber,
          read: false,
          downloaded: false,
          pageCount: 0,
          scanlator: chapter.scanlator
        });
      }
    }
    return added;
  }
}

/** Library manga ids are `${sourceId}:${remoteId}`; the remote id may itself contain colons. */
export function remoteIdOf(mangaId: string): string {
  const separator: number = mangaId.indexOf(':');
  return separator < 0 ? '' : mangaId.substring(separator + 1);
}

function fail(manga: MangaSummary, message: string): LibraryUpdateOutcome {
  return { mangaId: manga.id, title: manga.title, newChapters: 0, totalChapters: 0, error: message };
}
