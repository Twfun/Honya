import { recordReleaseSync, releasePeriodUpperBound } from './ReleasePrediction';
import { ChapterSummary, MangaBackupDetails, MangaSortMeta, MangaSummary } from '../domain/Models';
import { LibraryRepository, RemoteChapterMetadata } from '../library/LibraryRepository';
import { reportableNewChapters } from '../library/ScanlatorFilter';
import { SourceCatalogEntry } from '../source/SourceCatalog';
import { adapterSupports, SourceAdapter, SourceChapter, SourceMangaDetails, SourceMangaResult } from '../source/SourceAdapterContracts';
import { sourceRuntime } from '../source/SourceRuntime';
import { LegadoSourceAdapter } from '../source/rules/LegadoSourceAdapter';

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

export type LibraryUpdateAllowed = () => Promise<boolean>;

export interface LibraryCoverRefreshResult {
  readonly checked: number;
  readonly changed: number;
  readonly failed: number;
  readonly skipped: number;
}

function writeCurrentSourceResult<T>(repository: LibraryRepository, sourceId: string, adapter: SourceAdapter,
  work: (writer: LibraryRepository) => Promise<T>): Promise<T> {
  return repository.runInTransaction((writer: LibraryRepository): Promise<T> => {
    if (!(adapter instanceof LegadoSourceAdapter)) return work(writer);
    return adapter.withCurrentRule(async (): Promise<T> => {
      if (adapter.ruleRevision) await writer.assertSourceRule?.(sourceId, adapter.ruleRevision);
      return work(writer);
    });
  });
}

export interface SourceRefreshResult {
  readonly details?: SourceMangaDetails;
  readonly chapters?: SourceChapter[];
}

class SourceRefreshState {
  active: number = 0;
  issued: number = 0;
  detailsOrder: number = 0;
  chaptersOrder: number = 0;
  details?: SourceMangaDetails;
  chapters?: SourceChapter[];
  writes: Promise<void> = Promise.resolve();
}

const sourceRefreshes = new Map<string, SourceRefreshState>();

export class SourceRefresh {
  private readonly mangaId: string;
  private readonly state: SourceRefreshState;
  private readonly order: number;

  constructor(mangaId: string) {
    const state = sourceRefreshes.get(mangaId) ?? new SourceRefreshState();
    sourceRefreshes.set(mangaId, state);
    this.mangaId = mangaId;
    this.state = state;
    state.active++;
    this.order = ++state.issued;
  }

  latestDetails(details: SourceMangaDetails): SourceMangaDetails {
    return this.state.detailsOrder > this.order ? this.state.details ?? details : details;
  }

  latestChapters(chapters: SourceChapter[]): SourceChapter[] {
    return this.state.chaptersOrder > this.order ? this.state.chapters ?? chapters : chapters;
  }

  save<T>(repository: LibraryRepository, sourceId: string, adapter: SourceAdapter, result: SourceRefreshResult,
    work: (writer: LibraryRepository, current: SourceRefreshResult) => Promise<T | undefined>): Promise<T | undefined> {
    const state = this.state;
    const write = state.writes.then(async (): Promise<T | undefined> => {
      const current: SourceRefreshResult = {
        details: this.order > state.detailsOrder ? result.details : undefined,
        chapters: this.order > state.chaptersOrder ? result.chapters : undefined
      };
      if (!current.details && !current.chapters) return undefined;
      const saved = await writeCurrentSourceResult(repository, sourceId, adapter, (writer: LibraryRepository) =>
        work(writer, current));
      if (saved !== undefined) {
        if (current.details) {
          state.details = current.details;
          state.detailsOrder = this.order;
        }
        if (current.chapters) {
          state.chapters = current.chapters;
          state.chaptersOrder = this.order;
        }
      }
      return saved;
    });
    state.writes = write.then(() => {}, () => {});
    return write;
  }

  finish(): void {
    if (--this.state.active === 0) sourceRefreshes.delete(this.mangaId);
  }
}

export function remoteChapterMetadata(mangaId: string, chapters: SourceChapter[], fetchedAt?: number): RemoteChapterMetadata[] {
  return chapters.map((chapter: SourceChapter, index: number): RemoteChapterMetadata => ({
    id: `${mangaId}#${chapter.remoteId}`, mangaId, name: chapter.name, chapterNumber: chapter.chapterNumber,
    dateFetch: fetchedAt === undefined ? undefined : String(fetchedAt + chapters.length - index),
    dateUpload: chapter.dateUploaded !== undefined ? String(chapter.dateUploaded) : undefined,
    sourceOrder: index, scanlator: chapter.scanlator
  }));
}

export async function setSourceMangaFavorite(repository: LibraryRepository, item: SourceMangaResult,
  favorite: boolean): Promise<void> {
  const id = `${item.sourceId}:${item.remoteId}`;
  if (favorite && !(await repository.getManga(id))) {
    await repository.saveManga({ id, sourceId: item.sourceId, title: item.title, coverUri: item.coverUri,
      favorite, unreadCount: 0 }, 'insertIfMissing');
  }
  await repository.setMangaFavorite(id, favorite);
}

export function remoteMangaMetadata(details: SourceMangaDetails, known?: MangaBackupDetails): MangaBackupDetails {
  const statuses = ['未知状态', '连载中', '已完结', '已授权', '出版完毕', '已取消', '休载中'];
  const status = details.status?.trim().toLowerCase() ?? '';
  const localStatus = statuses.indexOf(status);
  const remoteStatus = localStatus > 0 ? localStatus :
    ['unknown', 'ongoing', 'completed', 'licensed', 'publishing finished', 'cancelled', 'hiatus'].indexOf(
      status === 'publishing' || status === '连载' ? 'ongoing' : status === 'finished' || status === '完结' ? 'completed' :
        status === 'on hiatus' || status === '休刊' ? 'hiatus' : status === 'canceled' ? 'cancelled' : status);
  return {
    author: details.author?.trim() || known?.author,
    artist: details.artist?.trim() || known?.artist,
    description: details.description?.trim() || known?.description,
    aliases: details.aliases?.length ? details.aliases : known?.aliases,
    genre: details.genres?.length ? details.genres : (known?.genre ?? []),
    status: remoteStatus > 0 ? remoteStatus : (known?.status ?? 0)
  };
}

export async function applyRemoteMangaDisplay(repository: LibraryRepository, manga: MangaSummary,
  details: SourceMangaDetails, updateTitles: boolean): Promise<boolean> {
  const title = (!manga.favorite || updateTitles) && details.title.trim().length > 0 && details.title !== manga.title
    ? details.title : undefined;
  const cover = details.coverUri && details.coverUri.trim().length > 0 && details.coverUri !== manga.coverUri
    ? details.coverUri : undefined;
  const metadata = remoteMangaMetadata(details, manga.backupDetails);
  const known = manga.backupDetails;
  const changed = metadata.description !== known?.description || metadata.author !== known?.author ||
    metadata.artist !== known?.artist || metadata.status !== (known?.status ?? 0) ||
    JSON.stringify(metadata.aliases ?? []) !== JSON.stringify(known?.aliases ?? []) ||
    JSON.stringify(metadata.genre) !== JSON.stringify(known?.genre ?? []);
  if (title === undefined && cover === undefined && !changed) return false;
  await repository.updateMangaRemoteDisplay(manga.id, manga.sourceId, title, cover, changed ? metadata : undefined);
  return true;
}

function applyFavoriteMangaDisplay(repository: LibraryRepository, manga: MangaSummary, adapter: SourceAdapter,
  details: SourceMangaDetails, updateTitles: boolean, refresh: SourceRefresh): Promise<boolean | undefined> {
  return refresh.save(repository, manga.sourceId, adapter, { details },
    async (writer: LibraryRepository): Promise<boolean | undefined> => {
      const current = await writer.getManga(manga.id);
      if (!current?.favorite) return undefined;
      return applyRemoteMangaDisplay(writer, current, details, updateTitles);
    });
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
        const refresh = new SourceRefresh(manga.id);
        try {
          const entry = await sourceRuntime.findCatalogEntry(manga.sourceId);
          if (!entry || !entry.enabled) {
            skipped++;
            continue;
          }
          const adapter = entry.sourceId === manga.sourceId ? await sourceRuntime.getAdapter(entry)
            : await sourceRuntime.getAdapterForSource(manga.sourceId);
          if (!adapterSupports(adapter, 'details') || !(await repository.getManga(manga.id))?.favorite) {
            skipped++;
            continue;
          }
          const details = await adapter.getDetails(remoteIdOf(manga.id));
          const saved = await applyFavoriteMangaDisplay(repository, manga, adapter, details, updateTitles, refresh);
          if (saved === undefined) {
            skipped++;
            continue;
          }
          if (saved) changed++;
          checked++;
        } catch (_) {
          failed++;
        } finally {
          refresh.finish();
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

export interface LibraryUpdateOptions {
  readonly categories: AutoDownloadScope;
  readonly skipUnread: boolean;
  readonly skipNotStarted: boolean;
  readonly skipCompleted: boolean;
  readonly refreshMetadata: boolean;
  readonly updateTitles: boolean;
}

export class LibraryUpdateRuntime {
  private readonly repository: LibraryRepository;
  private readonly concurrency: number;
  private readonly onCompleted?: (outcomes: LibraryUpdateOutcome[]) => Promise<void>;
  private readonly autoDownloadScope?: AutoDownloadScope;
  private readonly enqueueNewChapter?: (title: string, chapter: ChapterSummary) => Promise<void>;
  private readonly options?: LibraryUpdateOptions;

  constructor(repository: LibraryRepository, concurrency: number,
    enqueueNewChapter?: (title: string, chapter: ChapterSummary) => Promise<void>,
    onCompleted?: (outcomes: LibraryUpdateOutcome[]) => Promise<void>, autoDownloadScope?: AutoDownloadScope,
    options?: LibraryUpdateOptions) {
    this.repository = repository;
    this.concurrency = concurrency < 1 ? 1 : concurrency;
    this.enqueueNewChapter = enqueueNewChapter;
    this.autoDownloadScope = autoDownloadScope;
    this.onCompleted = onCompleted;
    this.options = options;
  }

  async check(onProgress?: (progress: LibraryUpdateProgress) => void, categoryId?: string,
    allowed?: LibraryUpdateAllowed): Promise<LibraryUpdateOutcome[]> {
    // Updating a non-favorite placeholder row is pointless: it is only a
    // parent for chapters, not something the user follows.
    let library: MangaSummary[] = (await this.repository.listManga(undefined, categoryId, true))
      .filter((manga: MangaSummary): boolean => manga.sourceId.length > 0);
    const schedule = await this.repository.getUpdateSchedule();
    const options = this.options;
    if (options?.skipCompleted) {
      library = library.filter((manga: MangaSummary): boolean => manga.backupDetails?.status !== 2);
    }
    if (options?.skipUnread) {
      library = library.filter((manga: MangaSummary): boolean => manga.unreadCount === 0);
    }
    if (schedule.skipOutsideReleasePeriod !== false || options?.skipNotStarted) {
      const metadata = await this.repository.listMangaSortMeta();
      if (schedule.skipOutsideReleasePeriod !== false) {
        const upperBound = releasePeriodUpperBound(Date.now());
        library = library.filter((manga: MangaSummary): boolean =>
          (metadata.get(manga.id)?.nextUpdateAt ?? 0) <= upperBound);
      }
      if (options?.skipNotStarted) {
        const started = await this.repository.listManga(undefined, categoryId, true, undefined, {
          downloaded: 'DISABLED', unread: 'DISABLED', started: 'ENABLED_IS', bookmarked: 'DISABLED', completed: 'DISABLED'
        });
        const startedIds = new Set<string>(started.map((manga: MangaSummary): string => manga.id));
        library = library.filter((manga: MangaSummary): boolean =>
          (metadata.get(manga.id)?.totalChapters ?? 0) === 0 || startedIds.has(manga.id));
      }
    }
    if (!categoryId && options && (options.categories.include.length > 0 || options.categories.exclude.length > 0)) {
      const links = await this.repository.listMangaCategories();
      const categories = options.categories;
      library = library.filter((manga: MangaSummary): boolean =>
        this.matchesCategories(links.get(manga.id) ?? [], categories));
    }
    const outcomes: LibraryUpdateOutcome[] = [];
    let done: number = 0;
    let cursor: number = 0;
    const worker = async (): Promise<void> => {
      while (cursor < library.length) {
        const index: number = cursor;
        cursor++;
        if (allowed && !await allowed()) return;
        const manga: MangaSummary = library[index];
        if (onProgress) onProgress({ done, total: library.length, currentTitle: manga.title });
        const outcome = await this.checkOne(manga, allowed);
        if (outcome) outcomes.push(outcome);
        done++;
        if (onProgress) onProgress({ done, total: library.length, currentTitle: manga.title });
      }
    };
    const workers: Array<Promise<void>> = [];
    const workerCount: number = Math.min(this.concurrency, library.length);
    for (let index: number = 0; index < workerCount; index++) workers.push(worker());
    await Promise.all(workers);
    let canNotify = true;
    if (outcomes.some((outcome: LibraryUpdateOutcome): boolean => outcome.newChapters > 0)) {
      const latestFavorites = await this.repository.listManga(undefined, undefined, true)
        .catch((): MangaSummary[] | undefined => undefined);
      if (latestFavorites) {
        const favoriteIds = new Set<string>(latestFavorites.map((manga: MangaSummary): string => manga.id));
        for (let index = 0; index < outcomes.length; index++) {
          const outcome = outcomes[index];
          if (outcome.newChapters > 0 && !favoriteIds.has(outcome.mangaId)) {
            outcomes[index] = { mangaId: outcome.mangaId, title: outcome.title, newChapters: 0,
              totalChapters: outcome.totalChapters, error: outcome.error };
          }
        }
      } else {
        canNotify = false;
        console.warn('Library update could not verify current favorites');
      }
    }
    outcomes.sort((a: LibraryUpdateOutcome, b: LibraryUpdateOutcome): number => {
      if (a.newChapters !== b.newChapters) return b.newChapters - a.newChapters;
      return a.mangaId < b.mangaId ? -1 : a.mangaId > b.mangaId ? 1 : 0;
    });
    if (this.onCompleted && canNotify) {
      await this.onCompleted(outcomes).catch(() => console.warn('Library update notification failed'));
    }
    return outcomes;
  }

  private matchesCategories(memberships: string[], scope: AutoDownloadScope): boolean {
    const categoryIds = memberships.length === 0 ? ['0'] : memberships;
    return !categoryIds.some((id: string): boolean => scope.exclude.includes(id)) &&
      (scope.include.length === 0 || categoryIds.some((id: string): boolean => scope.include.includes(id)));
  }

  private async eligibleDownloads(mangaId: string, chapters: ChapterSummary[]): Promise<ChapterSummary[]> {
    const scope = this.autoDownloadScope;
    if (!scope || chapters.length === 0) return chapters;
    if ((scope.include.length > 0 || scope.exclude.length > 0) &&
      !this.matchesCategories(await this.repository.listMangaCategoryIds(mangaId), scope)) return [];
    if (!scope.skipReadNumbers) return chapters;
    const readNumbers = new Set<number>();
    for (const chapter of await this.repository.listChapters(mangaId)) {
      if (chapter.read && chapter.chapterNumber >= 0) readNumbers.add(chapter.chapterNumber);
    }
    return chapters.filter((chapter: ChapterSummary): boolean => !readNumbers.has(chapter.chapterNumber));
  }

  private async checkOne(manga: MangaSummary, allowed?: LibraryUpdateAllowed): Promise<LibraryUpdateOutcome | undefined> {
    const refresh = new SourceRefresh(manga.id);
    try {
      if (!(await this.repository.getManga(manga.id))?.favorite) return undefined;
      const remoteId: string = remoteIdOf(manga.id);
      if (remoteId.length === 0) return fail(manga, '书架条目没有记录来源漫画地址');
      const entry: SourceCatalogEntry | undefined = await sourceRuntime.findCatalogEntry(manga.sourceId);
      if (!entry) return fail(manga, `来源 ${manga.sourceId} 已不在目录中`);
      const adapter: SourceAdapter = entry.sourceId === manga.sourceId ? await sourceRuntime.getAdapter(entry)
        : await sourceRuntime.getAdapterForSource(manga.sourceId);
      if (!adapterSupports(adapter, 'chapters')) return fail(manga, '该来源的适配器不支持目录');
      if (!(await this.repository.getManga(manga.id))?.favorite) return undefined;
      if (allowed && !await allowed()) return undefined;
      const chapters = await sourceRuntime.getChapters(manga.id, adapter, remoteId);
      const excluded = await this.repository.listExcludedScanlators(manga.id);
      const added = await this.merge(manga, adapter, chapters, refresh);
      if (added !== undefined) {
        await recordReleaseSync(this.repository, manga.id).catch(() => console.warn('Chapter update prediction failed'));
      }
      if (this.options?.refreshMetadata && adapterSupports(adapter, 'details')) {
        try {
          if ((await this.repository.getManga(manga.id))?.favorite && (!allowed || await allowed())) {
            const details = await adapter.getDetails(remoteId);
            await applyFavoriteMangaDisplay(this.repository, manga, adapter, details, this.options.updateTitles, refresh);
          }
        } catch (_) {
          console.warn('Library metadata refresh failed');
        }
      }
      if (added === undefined) {
        return { mangaId: manga.id, title: manga.title, newChapters: 0,
          totalChapters: refresh.latestChapters(chapters).length, error: '' };
      }
      // Upstream SyncChaptersWithSource.kt:235 filters excluded scanlators out of
      // the list it REPORTS, not out of the list it stores. Using the reported
      // count here means the update badge matches what the chapter list shows,
      // while the chapters themselves stay in the database so un-excluding the
      // group restores them immediately.
      const reportable: ChapterSummary[] = reportableNewChapters(added, excluded);
      if (this.enqueueNewChapter) {
        const eligible = await this.eligibleDownloads(manga.id, reportable).catch((error: Error): ChapterSummary[] => {
          console.error(`Auto-download scope lookup failed: ${String(error)}`);
          return [];
        });
        for (const chapter of eligible) {
          if (chapter.downloaded || chapter.read) continue;
          try {
            if (!(await this.repository.getManga(manga.id))?.favorite) break;
            await this.enqueueNewChapter(manga.title, chapter);
          } catch (error) {
            console.error(`Auto-download enqueue failed: ${String(error)}`);
          }
        }
      }
      return { mangaId: manga.id, title: manga.title, newChapters: reportable.length, totalChapters: chapters.length, error: '' };
    } catch (error) {
      return fail(manga, error instanceof Error ? error.message : String(error));
    } finally {
      refresh.finish();
    }
  }

  /** Returns the chapters this sync ADDED (not the whole list), so the caller can
   *  apply the scanlator exclusion to exactly the new ones like upstream does. */
  private async merge(manga: MangaSummary, adapter: SourceAdapter, chapters: SourceChapter[],
    refresh: SourceRefresh): Promise<ChapterSummary[] | undefined> {
    const mangaId = manga.id;
    const rows = remoteChapterMetadata(mangaId, chapters, Date.now());
    const saved = await refresh.save(this.repository, manga.sourceId, adapter, { chapters },
      async (writer: LibraryRepository): Promise<string[] | undefined> => {
        if (!(await writer.getManga(mangaId))?.favorite) return undefined;
        return writer.saveRemoteChapters(mangaId, rows);
      });
    if (saved === undefined) return undefined;
    const added = new Set<string>(saved);
    return rows.filter((row: RemoteChapterMetadata): boolean => added.delete(row.id))
      .map((row: RemoteChapterMetadata): ChapterSummary => ({
        id: row.id, mangaId, name: row.name, chapterNumber: row.chapterNumber,
        read: false, downloaded: false, pageCount: 0, scanlator: row.scanlator
      }));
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
