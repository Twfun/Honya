import util from '@ohos.util';
import { ChapterSummary, DownloadState, DownloadTask, PageDescriptor } from '../domain/Models';
import { DownloadArchiveCommit, isManagedDownloadPath, LibraryRepository, managedDownloadUri, ReadDownloadProtection } from '../library/LibraryRepository';
import { libraryRuntime } from '../data/LibraryRuntime';
import { sourceRuntime } from '../source/SourceRuntime';
import { imageRuntime } from './ImageRuntime';
import { safeFileCopy, safeFileRename, safeFileStat, safeFileUnlink, safeFreeSpace } from '../platform/PlatformIo';
import { nonEmptyFileSize } from './PersistPolicy';
import { archiveDownloadedChapter } from './DownloadedCbz';
import { checkDownloadedPages, localUriToPath } from './DownloadedFileCheck';
import { storeChapterPagesIfMissing } from './ChapterPageStore';
import { downloadErrorMessage, estimateDownloadBytes, isSpaceInsufficient, pagesNeedingDownload } from './DownloadPolicy';
import { chapterDownloadFolder, DEFAULT_DOWNLOAD_NAMING, DownloadNamingOptions } from './DownloadNaming';

import type { ReadDownloadDeletion } from '../data/UpdatesPreferences';
import { HttpTransportError, RequestCancellation } from '../source/rules/LegadoHttp';

export const WAITING_FOR_DOWNLOAD_NETWORK: string = '等待网络连接';

class DownloadSourceSlots {
  private readonly waiters: (() => void)[] = [];
  private available: number;

  readonly capacity: number;

  constructor(capacity: number) {
    this.capacity = capacity;
    this.available = capacity;
  }

  acquire(): Promise<void> {
    if (this.available > 0) {
      this.available--;
      return Promise.resolve();
    }
    return new Promise<void>((resolve: () => void) => { this.waiters.push(resolve); });
  }

  release(): void {
    const next = this.waiters.shift();
    if (next) next();
    else this.available++;
  }
}

class DownloadRuntime {
  private readonly queueing: Set<string> = new Set();
  private readonly deleting: Set<string> = new Set();
  private readonly running: Map<string, string> = new Map();
  private readonly requestCancellation: Map<string, RequestCancellation> = new Map();
  private readonly assigning: Map<string, string> = new Map();
  private readonly sourceSlots: Map<string, DownloadSourceSlots> = new Map();
  private readonly interruptedSources: Set<string> = new Set();
  private readonly stopped: Set<string> = new Set();
  private readonly waitingOffline: Set<string> = new Set();
  private readonly pending: Map<string, DownloadTask> = new Map();
  private maxConcurrentSources: number = 5;
  private maxConcurrentPages: number = 5;
  private readonly activeStates: DownloadState[] = ['queued', 'running'];
  private readonly cancellableStates: DownloadState[] = ['queued', 'running', 'paused', 'failed'];
  private changingQueue: boolean = false;
  private reordering: boolean = false;
  private queueOrderRevision: number = 0;
  private networkAllowed: () => boolean = () => true;
  private networkAbsent: () => boolean = () => false;
  private downloadNaming: () => Promise<DownloadNamingOptions> = () => Promise.resolve(DEFAULT_DOWNLOAD_NAMING);
  private saveChaptersAsCBZ: () => Promise<boolean> = () => Promise.resolve(false);
  private readDownloadDeletion?: () => Promise<ReadDownloadDeletion>;
  private readDownloadDrain: Promise<void> = Promise.resolve();
  private transferListener?: () => void;
  private networkRetry?: number;
  private networkLossGeneration: number = 0;
  private foreground: boolean = true;
  private backgroundTaskActive: boolean = false;
  /**
   * A path that is guaranteed to exist on the volume holding downloaded pages.
   * statvfs.getFreeSize('') throws `No such file or directory` on API 26, which
   * silently turned the §14 low-space precheck into dead code (unknown free
   * space never blocks). EntryAbility passes the app's filesDir at startup.
   */
  private spaceProbePath: string = '';

  /** Must be called before any enqueue/recover; `path` must be an existing dir. */
  configure(spaceProbePath: string, networkAllowed: () => boolean = () => true,
    networkAbsent: () => boolean = () => false,
    downloadNaming: () => Promise<DownloadNamingOptions> = () => Promise.resolve(DEFAULT_DOWNLOAD_NAMING),
    saveChaptersAsCBZ: () => Promise<boolean> = () => Promise.resolve(false),
    readDownloadDeletion?: () => Promise<ReadDownloadDeletion>): void {
    this.spaceProbePath = spaceProbePath;
    this.networkAllowed = networkAllowed;
    this.networkAbsent = networkAbsent;
    this.downloadNaming = downloadNaming;
    this.saveChaptersAsCBZ = saveChaptersAsCBZ;
    this.readDownloadDeletion = readDownloadDeletion;
  }

  setParallelLimits(sources: number, pages: number): void {
    this.maxConcurrentSources = Math.max(1, Math.min(10, Math.trunc(sources)));
    this.maxConcurrentPages = Math.max(1, Math.min(15, Math.trunc(pages)));
    this.pump();
  }

  setForeground(foreground: boolean): void {
    this.foreground = foreground;
    if (foreground) this.refreshNetwork();
  }

  setBackgroundTaskActive(active: boolean): void {
    if (this.backgroundTaskActive === active) return;
    this.backgroundTaskActive = active;
    if (active) this.refreshNetwork();
  }

  networkRouteLost(): void {
    this.networkLossGeneration++;
    this.running.forEach((source: string) => { this.interruptedSources.add(source); });
  }

  refreshNetwork(): void {
    if (this.networkRetry !== undefined) clearTimeout(this.networkRetry);
    this.networkRetry = undefined;
    this.pump();
  }

  waitingForNetwork(): boolean {
    return this.pending.size > 0 && !this.networkAllowed();
  }

  setTransferListener(listener?: () => void): void {
    this.transferListener = listener;
  }

  hasActiveTransfers(): boolean {
    return this.running.size > 0 || this.queueing.size > 0;
  }

  async enqueueChapter(mangaTitle: string, chapter: ChapterSummary, prioritize: boolean = false): Promise<void> {
    const id: string = `download-${chapter.id}`;
    if (this.deleting.has(id) || this.queueing.has(id) || this.pending.has(id) ||
      (this.running.has(id) && !this.stopped.has(id))) return;
    const repository: LibraryRepository = libraryRuntime.getRepository();
    const task: DownloadTask = {
      id,
      mangaId: chapter.mangaId,
      chapterId: chapter.id,
      mangaTitle,
      chapterName: chapter.name,
      state: 'queued',
      completedPages: 0,
      totalPages: chapter.pageCount,
      updatedAt: Date.now()
    };
    this.queueing.add(id);
    try {
      await repository.saveDownloadTask(task);
      const queued = (await repository.listDownloadTasks()).find((item: DownloadTask) => item.id === id);
      if (queued?.state === 'queued') {
        if (prioritize) {
          try {
            await this.prioritizeChapter(queued, true);
          } catch (_) {
            this.start(queued);
            throw new Error('无法优先下载章节');
          }
        } else {
          this.start(queued);
        }
      }
    } finally {
      this.queueing.delete(id);
    }
  }

  async repairDecodedPage(chapterId: string, page: PageDescriptor, replacementUri: string): Promise<void> {
    const directory = this.managedDirectory();
    if (!directory || !replacementUri.startsWith('file://')) return;
    const targetUri = managedDownloadUri(page, directory);
    if (!targetUri || targetUri.endsWith('.cbz') || targetUri === replacementUri) return;
    const id = `download-${chapterId}`;
    if (this.deleting.has(id) || this.queueing.has(id) || this.pending.has(id) || this.running.has(id)) return;
    this.queueing.add(id);
    const target = targetUri.substring(7);
    const staged = `${target}.${util.generateRandomUUID()}.tmp`;
    try {
      const source = replacementUri.substring(7);
      const size = nonEmptyFileSize(await safeFileStat(source));
      if (size === undefined) return;
      await safeFileCopy(source, staged);
      if (nonEmptyFileSize(await safeFileStat(staged)) !== size) return;
      const pages = await libraryRuntime.getRepository().listPages(chapterId);
      if (!pages.some((current: PageDescriptor) => current.index === page.index &&
        current.url === page.url && current.localUri === targetUri &&
        JSON.stringify(current.headers) === JSON.stringify(page.headers))) return;
      await safeFileRename(staged, target);
    } finally {
      await safeFileUnlink(staged);
      this.queueing.delete(id);
    }
  }

  async deleteOfflineChapter(chapter: ChapterSummary): Promise<'removed' | 'busy' | 'detached'> {
    return this.deleteChapterFiles(chapter.id);
  }

  async removeReadDownloads(ids: string[], manuallyMarked: boolean): Promise<void> {
    if (ids.length === 0 || !this.readDownloadDeletion) return;
    try {
      const settings = await this.readDownloadDeletion();
      if (manuallyMarked && !settings.afterMarkedRead) return;
      const protection: ReadDownloadProtection = {
        allowBookmarked: settings.allowBookmarked, excludedCategories: settings.excludedCategories
      };
      for (const id of new Set<string>(ids)) {
        try {
          await this.deleteChapterFiles(id, protection);
        } catch (error) {
          console.error(`Read download cleanup failed: ${String(error)}`);
        }
      }
    } catch (error) {
      console.error(`Read download cleanup preferences unavailable: ${String(error)}`);
    }
  }

  async enqueueReadDownloadCleanup(ids: string[], slots: number): Promise<void> {
    await libraryRuntime.getRepository().enqueueReadDownloadCleanup(ids, slots);
  }

  drainReadDownloadCleanup(): Promise<void> {
    this.readDownloadDrain = this.readDownloadDrain.then(async (): Promise<void> => {
      if (!this.readDownloadDeletion) return;
      const repository = libraryRuntime.getRepository();
      const ids = await repository.listReadDownloadCleanup();
      if (ids.length === 0) return;
      const settings = await this.readDownloadDeletion();
      const protection: ReadDownloadProtection = {
        afterReadSlots: settings.afterReadSlots, allowBookmarked: settings.allowBookmarked, excludedCategories: settings.excludedCategories
      };
      for (const id of ids) {
        try {
          if (settings.afterReadSlots < 0 || await this.deleteChapterFiles(id, protection, true) === 'removed') {
            await repository.finishReadDownloadCleanup(id);
          }
        } catch (error) {
          console.error(`Pending read download cleanup failed: ${String(error)}`);
        }
      }
    }).catch((error: Error) => console.error(`Pending read download cleanup unavailable: ${error.message}`));
    return this.readDownloadDrain;
  }

  private async deleteChapterFiles(chapterId: string, protection?: ReadDownloadProtection, pendingCleanup?: boolean): Promise<'removed' | 'busy' | 'detached'> {
    const id: string = `download-${chapterId}`;
    if (this.deleting.has(id) || this.queueing.has(id) || this.pending.has(id) || this.running.has(id)) return 'busy';
    const managedDirectory = this.managedDirectory();
    if (managedDirectory === undefined) throw new Error('下载存储未就绪');
    this.deleting.add(id);
    try {
      const uris = await libraryRuntime.getRepository().removeChapterDownloads(chapterId, managedDirectory, protection, pendingCleanup);
      if (uris === undefined) return 'busy';
      let retained: boolean = false;
      for (const uri of uris) {
        const path = localUriToPath(uri);
        if (isManagedDownloadPath(path, managedDirectory)) {
          await safeFileUnlink(path);
          if (await safeFileStat(path) !== undefined) retained = true;
        }
      }
      return retained ? 'detached' : 'removed';
    } finally {
      this.deleting.delete(id);
    }
  }

  async cancelTask(task: DownloadTask): Promise<void> {
    await this.stopTask(task, 'cancelled');
  }

  async cancelQueue(mangaId?: string): Promise<void> {
    if (this.changingQueue) return;
    this.changingQueue = true;
    const repository = libraryRuntime.getRepository();
    try {
      const tasks = (await repository.listDownloadTasks()).filter((task: DownloadTask): boolean =>
        this.cancellableStates.includes(task.state) && (mangaId === undefined || task.mangaId === mangaId));
      await this.stopQueueTasks(repository, tasks, 'cancelled');
    } finally {
      this.changingQueue = false;
      this.pump();
    }
  }

  async pauseTask(task: DownloadTask): Promise<void> {
    await this.stopTask(task, 'paused');
  }

  async changeQueue(state: 'paused' | 'queued' | 'retryFailed'): Promise<void> {
    if (this.changingQueue) return;
    this.changingQueue = true;
    const repository = libraryRuntime.getRepository();
    try {
      const tasks = await repository.listDownloadTasks();
      if (state === 'paused') {
        const active = tasks.filter((task: DownloadTask) => this.activeStates.includes(task.state));
        await this.stopQueueTasks(repository, active, 'paused');
      } else {
        const expected: DownloadState = state === 'retryFailed' ? 'failed' : 'paused';
        for (const task of tasks) {
          if (task.state === expected) await this.resumeTask(task, [expected]);
        }
      }
    } finally {
      this.changingQueue = false;
      this.pump();
    }
  }

  private async stopQueueTasks(repository: LibraryRepository, tasks: DownloadTask[],
    state: 'paused' | 'cancelled'): Promise<void> {
    const stoppedByBatch = new Set<string>();
    const waitingByBatch = new Set<string>();
    for (const task of tasks) {
      this.pending.delete(task.id);
      if (this.waitingOffline.delete(task.id)) waitingByBatch.add(task.id);
      if (this.running.has(task.id) && !this.stopped.has(task.id)) {
        this.stopped.add(task.id);
        stoppedByBatch.add(task.id);
      }
    }
    const expected = state === 'paused' ? this.activeStates : this.cancellableStates;
    let failed = false;
    for (const task of tasks) {
      try {
        await repository.updateDownloadTask(task.id, state, undefined, undefined, undefined, expected);
        this.requestCancellation.get(task.id)?.cancel();
      } catch (_) {
        failed = true;
        if (stoppedByBatch.has(task.id)) this.stopped.delete(task.id);
        if (waitingByBatch.has(task.id)) this.waitingOffline.add(task.id);
        if (this.activeStates.includes(task.state)) this.start(task);
      }
    }
    if (failed) throw new Error(state === 'paused' ? '部分任务未能暂停' : '部分任务未能取消');
  }

  async prioritizeChapter(task: DownloadTask, newlyQueued: boolean = false): Promise<void> {
    const tasks = await libraryRuntime.getRepository().listDownloadTasks();
    if (!tasks.some((item: DownloadTask) => item.id === task.id && item.state === 'queued')) return;
    await this.reorderQueue([task.id, ...tasks.filter((item: DownloadTask) => item.id !== task.id)
      .map((item: DownloadTask) => item.id)], newlyQueued ? task : undefined);
  }

  async reorderQueue(ids: string[], newlyQueued?: DownloadTask): Promise<void> {
    const repository = libraryRuntime.getRepository();
    this.reordering = true;
    try {
      await repository.reorderDownloads(ids);
      this.queueOrderRevision++;
      if (newlyQueued) this.pending.set(newlyQueued.id, newlyQueued);
      this.reorderPending(ids);
    } finally {
      this.reordering = false;
      this.pump();
    }
  }

  private reorderPending(ids: string[]): void {
    const pending = new Map<string, DownloadTask>();
    for (const id of ids) {
      const task = this.pending.get(id);
      if (task) pending.set(id, task);
    }
    this.pending.forEach((task: DownloadTask, id: string) => {
      if (!pending.has(id)) pending.set(id, task);
    });
    this.pending.clear();
    pending.forEach((task: DownloadTask, id: string) => this.pending.set(id, task));
  }

  private async stopTask(task: DownloadTask, state: 'paused' | 'cancelled'): Promise<void> {
    this.pending.delete(task.id);
    this.waitingOffline.delete(task.id);
    const cancellation = this.requestCancellation.get(task.id);
    if (cancellation) this.stopped.add(task.id);
    const expected = state === 'paused' ? this.activeStates : this.cancellableStates;
    await libraryRuntime.getRepository().updateDownloadTask(task.id, state, undefined, undefined, undefined, expected);
    cancellation?.cancel();
    this.pump();
  }

  async resumeTask(task: DownloadTask, expected: DownloadState[] = ['paused', 'failed']): Promise<void> {
    if (this.deleting.has(task.id) || this.queueing.has(task.id)) return;
    const repository: LibraryRepository = libraryRuntime.getRepository();
    this.queueing.add(task.id);
    try {
      await repository.updateDownloadTask(task.id, 'queued', undefined, undefined, undefined, expected);
      this.waitingOffline.delete(task.id);
      this.start(task);
    } finally {
      this.queueing.delete(task.id);
    }
  }

  async recover(): Promise<void> {
    const repository: LibraryRepository = libraryRuntime.getRepository();
    const tasks: DownloadTask[] = await repository.listDownloadTasks();
    for (const task of tasks) {
      if (task.state !== 'queued' && task.state !== 'running') continue;
      if (task.state === 'running' && !this.networkAllowed()) {
        await repository.updateDownloadTask(task.id, 'queued', undefined, undefined, undefined, ['running']);
      }
      if (task.error === WAITING_FOR_DOWNLOAD_NETWORK) this.waitingOffline.add(task.id);
      this.start(task);
    }
  }

  private start(task: DownloadTask): void {
    if (this.deleting.has(task.id)) return;
    this.pending.set(task.id, task);
    this.pump();
  }

  private pump(): void {
    this.transferListener?.();
    if (this.changingQueue || this.reordering) return;
    const waitingForWifi = this.waitingForNetwork();
    const canResume = this.foreground || this.backgroundTaskActive;
    const offline = this.waitingOffline.size > 0 && (!canResume || this.networkAbsent());
    if (waitingForWifi || (offline && canResume)) {
      if (this.networkRetry === undefined) this.networkRetry = setTimeout(() => {
        this.networkRetry = undefined;
        this.pump();
      }, 2000);
      if (waitingForWifi) return;
    } else {
      if (this.networkRetry !== undefined) clearTimeout(this.networkRetry);
      this.networkRetry = undefined;
    }
    const waitingSources = new Set<string>();
    for (const item of this.pending.entries()) {
      const id = item[0];
      const task = item[1];
      const source = task.sourceId ? `source:${task.sourceId}` : `manga:${task.mangaId}`;
      if (waitingSources.has(source) || this.assigning.has(source) || this.interruptedSources.has(source)) continue;
      if (this.running.has(id) || (offline && this.waitingOffline.has(id))) {
        waitingSources.add(source);
        continue;
      }
      let slots = this.sourceSlots.get(source);
      if (!slots) {
        if (this.sourceSlots.size >= this.maxConcurrentSources) continue;
        slots = new DownloadSourceSlots(this.maxConcurrentPages);
        this.sourceSlots.set(source, slots);
      }
      this.waitingOffline.delete(id);
      this.pending.delete(id);
      this.running.set(id, source);
      this.assigning.set(source, id);
      const cancellation = new RequestCancellation();
      this.requestCancellation.set(id, cancellation);
      this.run(task, slots, cancellation).finally(() => {
        this.requestCancellation.delete(id);
        this.running.delete(id);
        this.stopped.delete(id);
        if (this.assigning.get(source) === id) this.assigning.delete(source);
        if (!Array.from(this.running.values()).includes(source)) {
          this.sourceSlots.delete(source);
          this.interruptedSources.delete(source);
        }
        this.pump();
      });
    }
  }

  private releaseChapterBarrier(taskId: string): void {
    const source = this.running.get(taskId);
    if (source !== undefined && this.assigning.get(source) === taskId) {
      this.assigning.delete(source);
      this.pump();
    }
  }

  private async canContinue(repository: LibraryRepository, taskId: string): Promise<boolean> {
    if (this.stopped.has(taskId)) return false;
    const tasks = await repository.listDownloadTasks();
    const task = tasks.find((item: DownloadTask): boolean => item.id === taskId);
    if (this.stopped.has(taskId) || !task || !this.activeStates.includes(task.state)) return false;
    if (this.networkAllowed()) return true;
    await this.requeueForNetwork(repository, taskId);
    return false;
  }

  private async requeueForNetwork(repository: LibraryRepository, taskId: string, error?: string): Promise<void> {
    await repository.updateDownloadTask(taskId, 'queued', undefined, error, undefined, this.activeStates);
    while (!this.stopped.has(taskId)) {
      const revision = this.queueOrderRevision;
      const tasks = await repository.listDownloadTasks();
      if (revision !== this.queueOrderRevision) continue;
      const task = tasks.find((item: DownloadTask) => item.id === taskId);
      if (this.stopped.has(taskId) || task?.state !== 'queued') return;
      if (error === WAITING_FOR_DOWNLOAD_NETWORK) this.waitingOffline.add(taskId);
      this.pending.set(taskId, task);
      this.reorderPending(tasks.map((item: DownloadTask): string => item.id));
      return;
    }
  }

  /** Never query statvfs with an empty path — that throws on API 26 and hides low space. */
  private async freeSpace(): Promise<number | undefined> {
    if (this.spaceProbePath.length === 0) return undefined;
    return await safeFreeSpace(this.spaceProbePath);
  }

  private managedDirectory(): string | undefined {
    return this.spaceProbePath.length > 0 ? `${this.spaceProbePath}/mihon-downloads/` : undefined;
  }

  private async chapterFolder(repository: LibraryRepository, task: DownloadTask, pages: PageDescriptor[],
    directory: string | undefined): Promise<string> {
    if (directory) {
      for (const page of pages) {
        const uri = managedDownloadUri(page, directory);
        if (!uri) continue;
        const relative = localUriToPath(uri).substring(directory.length);
        const separator = relative.lastIndexOf('/');
        if (separator > 0) return relative.substring(0, separator);
      }
    }
    const chapters = await repository.listChapters(task.mangaId);
    const chapter = chapters.find((item: ChapterSummary): boolean => item.id === task.chapterId);
    const prefix = `${task.mangaId}#`;
    const chapterUrl = task.chapterId.startsWith(prefix) ? task.chapterId.substring(prefix.length) : task.chapterId;
    const name = chapterDownloadFolder(chapter?.name ?? task.chapterName, chapter?.scanlator, chapterUrl, await this.downloadNaming());
    return imageRuntime.downloadChapterFolder(task.mangaId, name);
  }

  private async run(task: DownloadTask, slots: DownloadSourceSlots, cancellation: RequestCancellation): Promise<void> {
    const chapterGeneration = this.networkLossGeneration;
    const repository: LibraryRepository = libraryRuntime.getRepository();
    let completed: number = 0;
    let totalPages: number = task.totalPages;
    let failedFetchGeneration: number | undefined;
    try {
      if (!await this.canContinue(repository, task.id)) return;
      let pages = await repository.listPages(task.chapterId);
      if (pages.length === 0) {
        if (!await this.canContinue(repository, task.id)) return;
        await repository.updateDownloadTask(task.id, 'running', 0, undefined, undefined, this.activeStates);
        if (!await this.canContinue(repository, task.id)) return;
        const resolved = await sourceRuntime.getChapterPages(task.mangaId, task.chapterId);
        if (!await this.canContinue(repository, task.id)) return;
        pages = await storeChapterPagesIfMissing(repository, task.chapterId, resolved);
      }
      totalPages = pages.length;
      if (totalPages === 0) throw new Error('来源未返回本章可下载的页面');
      const managedDirectory = this.managedDirectory();
      const initial = await checkDownloadedPages(pages, managedDirectory);
      const remaining = pagesNeedingDownload(pages, initial.missing);
      completed = pages.length - remaining.length;
      const free = remaining.length > 0 ? await this.freeSpace() : undefined;
      if (!await this.canContinue(repository, task.id)) return;
      if (!initial.complete) await repository.markChapterDownloaded(task.chapterId, false);
      if (!await this.canContinue(repository, task.id)) return;
      if (isSpaceInsufficient(free, estimateDownloadBytes(remaining.length))) {
        await repository.updateDownloadTask(task.id, 'failed', completed,
          downloadErrorMessage(new Error('可用空间不足'), free), totalPages, this.activeStates);
        return;
      }
      await repository.updateDownloadTask(task.id, 'running', completed, undefined, totalPages, this.activeStates);
      const chapterFolder = remaining.length > 0 ? await this.chapterFolder(repository, task, pages, managedDirectory) : undefined;
      let nextPage = 0;
      let assignedPages = 0;
      if (remaining.length === 0) this.releaseChapterBarrier(task.id);
      let interrupted = false;
      let routeChanged = false;
      let pageError: Error | undefined;
      let commitTail: Promise<void> = Promise.resolve();
      const downloadPages = async (): Promise<void> => {
        while (!interrupted && nextPage < remaining.length) {
          const page = remaining[nextPage++];
          let fetchGeneration: number | undefined;
          let localUri: string | undefined;
          await slots.acquire();
          try {
            if (!await this.canContinue(repository, task.id) || interrupted) {
              interrupted = true;
              return;
            }
            if (chapterGeneration !== this.networkLossGeneration) {
              interrupted = true;
              routeChanged = true;
              return;
            }
            assignedPages++;
            if (assignedPages === remaining.length) this.releaseChapterBarrier(task.id);
            fetchGeneration = this.networkLossGeneration;
            const source = await imageRuntime.resolve(page, undefined, true,
              async (): Promise<boolean> => !interrupted && await this.canContinue(repository, task.id), cancellation);
            fetchGeneration = undefined;
            if (interrupted || !await this.canContinue(repository, task.id)) {
              interrupted = true;
              return;
            }
            const savedUri = await imageRuntime.persist(source, util.generateRandomUUID(), chapterFolder);
            localUri = savedUri;
            const commit = commitTail.then(async (): Promise<boolean> => {
              if (interrupted || this.stopped.has(task.id)) return false;
              const result = await repository.commitDownloadedPage(task.id, task.chapterId, page, savedUri, completed + 1);
              if (result === 'changed') throw new Error('章节页面已更新，请重试下载');
              if (result !== 'saved') return false;
              completed++;
              return true;
            });
            commitTail = commit.then((saved: boolean) => {
              if (!saved) interrupted = true;
            }, (error: Error) => {
              if (!interrupted) {
                interrupted = true;
                pageError = error;
              }
            });
            if (await commit) localUri = undefined;
          } catch (error) {
            if (!interrupted) {
              interrupted = true;
              failedFetchGeneration = fetchGeneration;
              pageError = error instanceof Error ? error : new Error(String(error));
            }
          } finally {
            try {
              if (localUri) await safeFileUnlink(localUri.substring(7));
            } finally {
              slots.release();
            }
          }
        }
      };
      const workers: Promise<void>[] = [];
      for (let worker = 0; worker < Math.min(slots.capacity, remaining.length); worker++) {
        workers.push(downloadPages());
      }
      await Promise.all(workers);
      if (pageError) throw pageError;
      if (routeChanged && !this.stopped.has(task.id)) {
        await this.requeueForNetwork(repository, task.id, WAITING_FOR_DOWNLOAD_NETWORK);
      }
      if (interrupted) return;
      const stored: PageDescriptor[] = await repository.listPages(task.chapterId);
      const final = await checkDownloadedPages(stored, managedDirectory);
      if (!await this.canContinue(repository, task.id)) return;
      const allLocal = final.complete && stored.length === pages.length;
      completed = stored.length - pagesNeedingDownload(stored, final.missing).length;
      let archive: DownloadArchiveCommit | undefined;
      if (allLocal && managedDirectory && !stored.every((page: PageDescriptor) => page.localUri?.endsWith('.cbz'))) {
        try {
          if (await this.saveChaptersAsCBZ()) {
            const folder = chapterFolder ?? await this.chapterFolder(repository, task, stored, managedDirectory);
            const uri = await archiveDownloadedChapter(stored, managedDirectory, folder);
            archive = { uri, retired: [] };
          }
        } catch (_) {
          // A chapter stays readable from its original files if archiving fails.
        }
      }
      if (archive && !await this.canContinue(repository, task.id)) {
        await safeFileUnlink(localUriToPath(archive.uri));
        return;
      }
      const result = await repository.finishDownload(task.id, task.chapterId, stored, completed, totalPages, allLocal, archive);
      if (archive && managedDirectory) {
        if (result !== 'saved') await safeFileUnlink(localUriToPath(archive.uri));
        else for (const uri of archive.retired) {
          const path = localUriToPath(uri);
          if (isManagedDownloadPath(path, managedDirectory)) await safeFileUnlink(path);
        }
      }
      if (result === 'changed') throw new Error('章节页面已更新，请重试下载');
    } catch (error) {
      const free: number | undefined = await this.freeSpace();
      if (!await this.canContinue(repository, task.id)) return;
      if (failedFetchGeneration !== undefined && error instanceof HttpTransportError &&
        (this.networkAbsent() || failedFetchGeneration !== this.networkLossGeneration)) {
        await this.requeueForNetwork(repository, task.id, WAITING_FOR_DOWNLOAD_NETWORK);
        return;
      }
      const message: string = downloadErrorMessage(error instanceof Error ? error : new Error(String(error)), free);
      await repository.updateDownloadTask(task.id, 'failed', completed, message, totalPages, this.activeStates);
    }
  }
}

export const downloadRuntime: DownloadRuntime = new DownloadRuntime();
