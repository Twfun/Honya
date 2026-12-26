import util from '@ohos.util';
import fs from '@ohos.file.fs';
import { ChapterSummary, DownloadState, DownloadTask, PageDescriptor, ResolvedImageSource } from '../domain/Models';
import { DownloadArchiveCommit, isManagedDownloadPath, LibraryRepository, managedDownloadUri, ReadDownloadProtection } from '../library/LibraryRepository';
import { libraryRuntime } from '../data/LibraryRuntime';
import { sourceRuntime } from '../source/SourceRuntime';
import { imageRuntime } from './ImageRuntime';
import type { OnlineImageScope } from './ImageSourceResolver';
import { safeFileCopy, safeFileMkdir, safeFileRename, safeFileStat, safeFileUnlink, safeFreeSpace } from '../platform/PlatformIo';
import { nonEmptyFileSize } from './PersistPolicy';
import { archiveDownloadedChapter } from './DownloadedCbz';
import { checkDownloadedPages, localUriToPath } from './DownloadedFileCheck';
import { storeCurrentChapterPages, withChapterPageRefresh } from './ChapterPageStore';
import { downloadErrorMessage, estimateDownloadBytes, isSpaceInsufficient, pagesNeedingDownload,
  WAITING_FOR_DOWNLOAD_NETWORK } from './DownloadPolicy';
import { chapterDownloadFolder, DEFAULT_DOWNLOAD_NAMING, DownloadNamingOptions } from './DownloadNaming';

import type { ReadDownloadDeletion } from '../data/UpdatesPreferences';
import { HttpTransportError, RequestCancellation } from '../source/rules/LegadoHttp';

class DownloadRequest extends RequestCancellation {
  private onlineRequests: number = 0;
  interruptedByNetwork: boolean = false;

  stopOnlineRequests(): void {
    if (this.onlineRequests > 0) this.stopForNetwork();
  }

  private stopForNetwork(): void {
    if (this.cancelled) return;
    this.interruptedByNetwork = true;
    this.cancel();
  }

  async runOnline<T>(networkAbsent: () => boolean, work: () => Promise<T>): Promise<T> {
    if (networkAbsent()) this.stopForNetwork();
    this.throwIfCancelled();
    this.onlineRequests++;
    try {
      return await work();
    } finally {
      this.onlineRequests--;
    }
  }
}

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
  private readonly pageRepairs: Map<string, Promise<void>> = new Map();
  private readonly deleting: Set<string> = new Set();
  private readonly running: Map<string, string> = new Map();
  private readonly requestCancellation: Map<string, DownloadRequest> = new Map();
  private readonly assigning: Map<string, string> = new Map();
  private readonly sourceSlots: Map<string, DownloadSourceSlots> = new Map();
  private readonly interruptedSources: Set<string> = new Set();
  private readonly stopped: Set<string> = new Set();
  private readonly waitingOffline: Set<string> = new Set();
  private readonly pending: Map<string, DownloadTask> = new Map();
  private maxConcurrentSources: number = 5;
  private maxConcurrentPages: number = 5;
  private readonly activeStates: DownloadState[] = ['queued', 'running'];
  private readonly resumableStates: DownloadState[] = ['paused', 'failed'];
  private readonly cancellableStates: DownloadState[] = ['queued', 'running', 'paused', 'failed'];
  private queueChange?: Promise<void>;
  private queueOrderRevision: number = 0;
  private bookBatchRevision: number = 0;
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
  private storageRecovery?: Promise<void>;
  private queueRecovery?: Promise<void>;
  private queueRecoveryTimer?: number;
  private queueRecoveryRequested: boolean = false;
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
    else this.cancelRestrictedTransfers();
  }

  setBackgroundTaskActive(active: boolean): void {
    if (this.backgroundTaskActive === active) return;
    this.backgroundTaskActive = active;
    if (active) this.refreshNetwork();
    else this.cancelRestrictedTransfers();
  }

  private cancelRestrictedTransfers(): void {
    if ((this.foreground || this.backgroundTaskActive) && this.networkAllowed()) {
      if (this.networkAbsent()) this.requestCancellation.forEach((request: DownloadRequest) => request.stopOnlineRequests());
      return;
    }
    this.requestCancellation.forEach((request: DownloadRequest) => request.cancel());
  }

  networkRouteLost(): void {
    this.networkLossGeneration++;
    this.running.forEach((source: string) => { this.interruptedSources.add(source); });
    this.cancelRestrictedTransfers();
  }

  refreshNetwork(): void {
    this.cancelRestrictedTransfers();
    if (this.networkRetry !== undefined) clearTimeout(this.networkRetry);
    this.networkRetry = undefined;
    this.pump();
  }

  waitingForNetwork(): boolean {
    return this.pending.size > 0 && !this.networkAllowed();
  }

  waitingForConnection(): boolean {
    return this.waitingOffline.size > 0 && this.networkAbsent();
  }

  setTransferListener(listener?: () => void): void {
    this.transferListener = listener;
  }

  hasActiveTransfers(): boolean {
    return this.running.size > 0 || this.queueing.size > 0;
  }

  bookDownloadRevision(): number {
    return this.bookBatchRevision;
  }

  refreshBookDownloadProgress(): void {
    this.bookBatchRevision++;
    this.transferListener?.();
  }

  enqueueBookDownload(mangaId: string, mangaTitle: string, chapters: ChapterSummary[]): Promise<void> {
    if (chapters.length === 0) return Promise.resolve();
    return this.runQueueChange(async () => {
      const targets = chapters.filter((chapter: ChapterSummary): boolean => !chapter.downloaded)
        .map((chapter: ChapterSummary): DownloadTask => this.downloadTask(mangaTitle, chapter));
      if (targets.some((task: DownloadTask): boolean => this.deleting.has(task.id) || this.queueing.has(task.id))) {
        throw new Error('部分章节的下载状态正在修改，请稍后重试');
      }
      for (const target of targets) this.queueing.add(target.id);
      try {
        const repository = libraryRuntime.getRepository();
        const tasks = await repository.runInTransaction(async (writer: LibraryRepository): Promise<DownloadTask[]> => {
          const current = new Map<string, DownloadTask>();
          for (const task of await writer.listDownloadTasks()) current.set(task.id, task);
          for (const target of targets) {
            await this.saveQueuedTask(writer, target, current.get(target.id));
          }
          await writer.saveBookDownloadBatch(mangaId, chapters.map((chapter: ChapterSummary): string => chapter.id));
          return writer.listDownloadTasks();
        });
        this.refreshBookDownloadProgress();
        const ids = new Set(targets.map((task: DownloadTask): string => task.id));
        for (const task of tasks) {
          if (ids.has(task.id) && this.activeStates.includes(task.state) &&
            (!this.running.has(task.id) || this.stopped.has(task.id)) &&
            !this.pending.has(task.id)) this.start(task);
        }
        this.reorderPending(tasks.map((task: DownloadTask): string => task.id));
      } finally {
        for (const target of targets) this.queueing.delete(target.id);
      }
    });
  }

  private downloadTask(mangaTitle: string, chapter: ChapterSummary): DownloadTask {
    return {
      id: `download-${chapter.id}`,
      mangaId: chapter.mangaId,
      chapterId: chapter.id,
      mangaTitle,
      chapterName: chapter.name,
      state: 'queued',
      completedPages: 0,
      totalPages: chapter.pageCount,
      updatedAt: Date.now()
    };
  }

  private saveQueuedTask(repository: LibraryRepository, task: DownloadTask, current?: DownloadTask): Promise<void> {
    if (current && this.activeStates.includes(current.state)) return Promise.resolve();
    if (current && this.resumableStates.includes(current.state)) {
      return repository.updateDownloadTask(task.id, 'queued', undefined, undefined, undefined, [current.state]);
    }
    return repository.saveDownloadTask(task);
  }

  async enqueueChapter(mangaTitle: string, chapter: ChapterSummary,
    mode: 'manual' | 'prioritize' | 'automatic' = 'manual'): Promise<void> {
    const task = this.downloadTask(mangaTitle, chapter);
    const id = task.id;
    if (this.deleting.has(id) || this.queueing.has(id) || this.pending.has(id) ||
      (this.running.has(id) && !this.stopped.has(id))) return;
    const repository: LibraryRepository = libraryRuntime.getRepository();
    this.queueing.add(id);
    try {
      const current = await repository.getDownloadTask(id);
      if (mode === 'automatic' && current) return;
      await this.saveQueuedTask(repository, task, current);
      const queued = await repository.getDownloadTask(id);
      if (queued?.state === 'queued') {
        if (mode === 'prioritize') {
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
    const previous = this.pageRepairs.get(id) ?? Promise.resolve();
    const repair = previous.catch(() => {}).then(async (): Promise<void> => {
      await this.waitForStorageRecovery();
      if (this.deleting.has(id) || this.queueing.has(id) || this.pending.has(id) || this.running.has(id)) return;
      this.queueing.add(id);
      const target = targetUri.substring(7);
      const staged = `${target}.${util.generateRandomUUID()}.tmp`;
      try {
        const source = replacementUri.substring(7);
        const size = nonEmptyFileSize(await safeFileStat(source));
        if (size === undefined) return;
        await safeFileMkdir(target.substring(0, target.lastIndexOf('/')));
        await safeFileCopy(source, staged);
        if (nonEmptyFileSize(await safeFileStat(staged)) !== size) return;
        const repository = libraryRuntime.getRepository();
        const pages = await repository.listPages(chapterId);
        if (!pages.some((current: PageDescriptor) => current.index === page.index &&
          current.url === page.url && current.localUri === targetUri &&
          JSON.stringify(current.headers) === JSON.stringify(page.headers))) return;
        await safeFileRename(staged, target);
        if ((await checkDownloadedPages(pages, directory)).complete) {
          await repository.reconcileCompletedDownloads(chapterId, pages.length, pages.length, pages);
          this.refreshBookDownloadProgress();
        }
      } finally {
        await safeFileUnlink(staged);
        this.queueing.delete(id);
      }
    });
    this.pageRepairs.set(id, repair);
    try {
      await repair;
    } finally {
      if (this.pageRepairs.get(id) === repair) this.pageRepairs.delete(id);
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
      this.refreshBookDownloadProgress();
    }
  }

  async cancelTask(task: DownloadTask): Promise<void> {
    await this.stopTask(task, 'cancelled');
  }

  cancelQueue(mangaId?: string): Promise<void> {
    return this.runQueueChange(async (): Promise<void> => {
      const repository = libraryRuntime.getRepository();
      const tasks = (await repository.listDownloadTasks()).filter((task: DownloadTask): boolean =>
        this.cancellableStates.includes(task.state) && (mangaId === undefined || task.mangaId === mangaId));
      await this.stopQueueTasks(repository, tasks, 'cancelled');
    });
  }

  async pauseTask(task: DownloadTask): Promise<void> {
    await this.stopTask(task, 'paused');
  }

  changeQueue(state: 'paused' | 'queued' | 'retryFailed'): Promise<void> {
    return this.runQueueChange(async (): Promise<void> => {
      const repository = libraryRuntime.getRepository();
      const tasks = await repository.listDownloadTasks();
      if (state === 'paused') {
        const active = tasks.filter((task: DownloadTask) => this.activeStates.includes(task.state));
        await this.stopQueueTasks(repository, active, 'paused');
      } else {
        const expected: DownloadState = state === 'retryFailed' ? 'failed' : 'paused';
        for (const task of tasks) {
          if (task.state === expected) await this.resumeQueuedTask(task, [expected]);
        }
      }
    });
  }

  private runQueueChange(change: () => Promise<void>): Promise<void> {
    const operation = (this.queueChange ?? Promise.resolve()).then(change);
    const tail = operation.catch(() => {});
    this.queueChange = tail;
    return operation.finally(() => {
      if (this.queueChange !== tail) return;
      this.queueChange = undefined;
      this.pump();
    });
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
    if (failed) {
      const target = tasks.length === 1 ? '下载任务' : '部分任务';
      throw new Error(state === 'paused' ? `${target}未能暂停` : `${target}未能取消`);
    }
  }

  async prioritizeChapter(task: DownloadTask, newlyQueued: boolean = false): Promise<void> {
    const tasks = await libraryRuntime.getRepository().listDownloadTasks();
    if (!tasks.some((item: DownloadTask) => item.id === task.id && item.state === 'queued')) return;
    await this.reorderQueue([task.id, ...tasks.filter((item: DownloadTask) => item.id !== task.id)
      .map((item: DownloadTask) => item.id)], newlyQueued ? task : undefined);
  }

  reorderQueue(ids: string[], newlyQueued?: DownloadTask): Promise<void> {
    return this.runQueueChange(async (): Promise<void> => {
      const repository = libraryRuntime.getRepository();
      await repository.reorderDownloads(ids);
      this.queueOrderRevision++;
      if (newlyQueued) {
        const current = await repository.getDownloadTask(newlyQueued.id);
        if (current?.state === 'queued') this.pending.set(current.id, current);
      }
      this.reorderPending(ids);
    });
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

  private stopTask(task: DownloadTask, state: 'paused' | 'cancelled'): Promise<void> {
    return this.runQueueChange(() => this.stopQueueTasks(libraryRuntime.getRepository(), [task], state));
  }

  resumeTask(task: DownloadTask, expected: DownloadState[] = this.resumableStates): Promise<void> {
    return this.runQueueChange(() => this.resumeQueuedTask(task, expected));
  }

  private async resumeQueuedTask(task: DownloadTask, expected: DownloadState[]): Promise<void> {
    if (this.deleting.has(task.id) || this.queueing.has(task.id)) return;
    const repository: LibraryRepository = libraryRuntime.getRepository();
    this.queueing.add(task.id);
    try {
      await repository.updateDownloadTask(task.id, 'queued', undefined, undefined, undefined, expected);
      const current = await repository.getDownloadTask(task.id);
      if (current?.state === 'queued') {
        this.waitingOffline.delete(task.id);
        this.start(current);
      }
    } finally {
      this.queueing.delete(task.id);
    }
  }

  recover(): Promise<void> {
    if (!this.queueRecovery) {
      this.queueRecoveryRequested = false;
      this.queueRecovery = this.waitForStorageRecovery()
        .then(() => this.runQueueChange(() => this.restoreActiveTasks()))
        .catch((error: Error) => {
          this.queueRecoveryRequested = true;
          throw error;
        }).finally(() => {
          this.queueRecovery = undefined;
          this.pump();
        });
    }
    return this.queueRecovery;
  }

  waitingForStorage(): boolean {
    return this.queueRecoveryRequested || this.queueRecoveryTimer !== undefined;
  }

  private scheduleQueueRecovery(): void {
    if (this.queueRecoveryTimer !== undefined || this.queueRecovery || (!this.foreground && !this.backgroundTaskActive)) return;
    this.queueRecoveryTimer = setTimeout(() => {
      this.queueRecoveryTimer = undefined;
      if (this.foreground || this.backgroundTaskActive) {
        this.recover().catch((error: Error) => console.warn(`Download queue recovery failed: ${error.message}`));
      }
    }, 2000);
  }

  private async restoreActiveTasks(): Promise<void> {
    const repository: LibraryRepository = libraryRuntime.getRepository();
    const tasks: DownloadTask[] = await repository.listDownloadTasks();
    for (const task of tasks) {
      if (task.state !== 'queued' && task.state !== 'running') continue;
      if (this.running.has(task.id) || this.pending.has(task.id) || this.deleting.has(task.id) ||
        this.queueing.has(task.id)) continue;
      if (task.state === 'running' && !this.networkAllowed()) {
        await repository.updateDownloadTask(task.id, 'queued', undefined, undefined, undefined, ['running']);
      }
      if (task.error === WAITING_FOR_DOWNLOAD_NETWORK) this.waitingOffline.add(task.id);
      this.pending.set(task.id, task);
    }
    this.reorderPending(tasks.map((task: DownloadTask): string => task.id));
  }

  private start(task: DownloadTask): void {
    if (this.deleting.has(task.id)) return;
    this.pending.set(task.id, task);
    this.pump();
  }

  private pump(): void {
    this.transferListener?.();
    if (this.queueRecoveryRequested) {
      this.scheduleQueueRecovery();
      return;
    }
    if (this.queueChange || this.queueRecovery ||
      (!this.foreground && !this.backgroundTaskActive)) return;
    const waitingForWifi = this.waitingForNetwork();
    const offline = this.waitingForConnection();
    if (waitingForWifi || offline) {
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
      const cancellation = new DownloadRequest();
      this.requestCancellation.set(id, cancellation);
      const finish = (): void => {
        this.requestCancellation.delete(id);
        this.running.delete(id);
        this.stopped.delete(id);
        if (this.assigning.get(source) === id) this.assigning.delete(source);
        if (!Array.from(this.running.values()).includes(source)) {
          this.sourceSlots.delete(source);
          this.interruptedSources.delete(source);
        }
        this.pump();
      };
      this.run(task, slots, cancellation).then(finish, (error: Error) => {
        console.warn(`Download worker could not update the queue: ${error.message}`);
        this.queueRecoveryRequested = true;
        finish();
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
    const task = await repository.getDownloadTask(taskId);
    if (this.stopped.has(taskId) || !task || !this.activeStates.includes(task.state)) return false;
    const request = this.requestCancellation.get(taskId);
    if ((this.foreground || this.backgroundTaskActive) &&
      !request?.cancelled && this.networkAllowed()) return true;
    await this.requeueDownload(repository, taskId, request?.interruptedByNetwork ? WAITING_FOR_DOWNLOAD_NETWORK : undefined);
    return false;
  }

  private async requeueDownload(repository: LibraryRepository, taskId: string, error?: string): Promise<void> {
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

  private waitForStorageRecovery(): Promise<void> {
    const directory = this.managedDirectory();
    if (directory === undefined) return Promise.resolve();
    if (!this.storageRecovery) {
      this.storageRecovery = this.cleanUnreferencedDownloads(directory).catch(() => {
        console.warn('下载文件清理未完成，将在下次启动时重试');
      });
    }
    return this.storageRecovery;
  }

  private async isDownloadDirectory(path: string): Promise<boolean> {
    try { return (await fs.lstat(path)).isDirectory(); }
    catch (_) { return false; }
  }

  private async cleanUnreferencedDownloads(directory: string): Promise<void> {
    await libraryRuntime.waitUntilReady();
    const database = libraryRuntime.getDatabase();
    const root = directory.substring(0, directory.length - 1);
    if (!database || !await this.isDownloadDirectory(root)) return;
    let relativePaths: string[];
    try { relativePaths = await fs.listFile(root, { recursion: true, filter: { suffix: ['.img', '.cbz', '.tmp'] } }); }
    catch (error) { throw error instanceof Error ? error : new Error('无法扫描下载目录'); }
    const directories = new Map<string, boolean>();
    let references: Set<string> | undefined;
    let scanned = 0;
    for (const relativePath of relativePaths) {
      if (++scanned % 512 === 0) {
        await new Promise<void>((resolve: () => void) => setTimeout(resolve, 0));
      }
      const path = `${root}${relativePath}`;
      if (references?.has(path)) continue;
      const managed = path.replace(/\.img\.(?:copy|[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12})\.tmp$/, '.img')
        .replace(/\.cbz\.tmp$/, '.cbz');
      if (!isManagedDownloadPath(managed, directory)) continue;
      if (!references) {
        references = await database.listManagedFileReferences(root);
        if (references.has(path)) continue;
      }
      const parts = path.substring(directory.length).split('/');
      if (parts.length === 3) {
        const manga = `${directory}${parts[0]}`;
        const chapter = `${manga}/${parts[1]}`;
        if (!directories.has(manga)) directories.set(manga, await this.isDownloadDirectory(manga));
        if (!directories.get(manga)) continue;
        if (!directories.has(chapter)) directories.set(chapter, await this.isDownloadDirectory(chapter));
        if (!directories.get(chapter)) continue;
      }
      await safeFileUnlink(path);
    }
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

  private async run(task: DownloadTask, slots: DownloadSourceSlots, cancellation: DownloadRequest): Promise<void> {
    const chapterGeneration = this.networkLossGeneration;
    await this.waitForStorageRecovery();
    const repository: LibraryRepository = libraryRuntime.getRepository();
    let completed: number = 0;
    let totalPages: number = task.totalPages;
    let failedFetchGeneration: number | undefined;
    try {
      if (!await this.canContinue(repository, task.id)) return;
      let pages = await repository.listPages(task.chapterId);
      const managedDirectory = this.managedDirectory();
      let initial = await checkDownloadedPages(pages, managedDirectory);
      const refreshManifest = await sourceRuntime.needsFreshChapterPages(task.mangaId, pages);
      if (!pages.some((page: PageDescriptor): boolean => !!page.url || !!page.localUri) ||
        (refreshManifest && !initial.complete)) {
        if (!await this.canContinue(repository, task.id)) return;
        completed = pages.length - pagesNeedingDownload(pages, initial.missing).length;
        await repository.updateDownloadTask(task.id, 'running', completed, undefined, undefined, this.activeStates);
        if (!await this.canContinue(repository, task.id)) return;
        const refreshed = await withChapterPageRefresh(task.chapterId, async (): Promise<PageDescriptor[]> => {
          failedFetchGeneration = this.networkLossGeneration;
          const resolved = await cancellation.runOnline<PageDescriptor[]>(this.networkAbsent,
            () => sourceRuntime.getChapterPages(task.mangaId, task.chapterId, cancellation));
          failedFetchGeneration = undefined;
          return resolved;
        }, async (resolved: PageDescriptor[], isCurrent: boolean): Promise<PageDescriptor[] | undefined> => {
          if (!await this.canContinue(repository, task.id)) return undefined;
          if (!isCurrent) return repository.listPages(task.chapterId);
          if (resolved.length === 0) throw new Error('来源未返回本章可下载的页面');
          const chapters = await repository.listChapters(task.mangaId);
          const chapter = chapters.find((entry: ChapterSummary): boolean => entry.id === task.chapterId);
          if (!chapter) throw new Error('下载章节不存在');
          if (!await this.canContinue(repository, task.id)) return undefined;
          return storeCurrentChapterPages(repository, chapter, resolved);
        });
        if (!refreshed) return;
        pages = refreshed;
        initial = await checkDownloadedPages(pages, managedDirectory);
      }
      totalPages = pages.length;
      if (totalPages === 0) throw new Error('来源未返回本章可下载的页面');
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
      const sourceScope = sourceRuntime.imageRequestScope(task.mangaId);
      const onlineScope: OnlineImageScope = (page, work, request) => {
        if (chapterGeneration !== this.networkLossGeneration) {
          interrupted = true;
          routeChanged = true;
          return Promise.reject(new Error(WAITING_FOR_DOWNLOAD_NETWORK));
        }
        return cancellation.runOnline<ResolvedImageSource>(this.networkAbsent, () => sourceScope(page, work, request));
      };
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
            assignedPages++;
            if (assignedPages === remaining.length) this.releaseChapterBarrier(task.id);
            fetchGeneration = this.networkLossGeneration;
            const source = await imageRuntime.resolve(page, undefined, true,
              async (): Promise<boolean> => !interrupted && await this.canContinue(repository, task.id), cancellation,
              undefined, onlineScope);
            fetchGeneration = undefined;
            if (interrupted || !await this.canContinue(repository, task.id)) {
              interrupted = true;
              return;
            }
            const savedUri = await imageRuntime.persist(source, util.generateRandomUUID(), chapterFolder);
            localUri = savedUri;
            const commit = commitTail.then(async (): Promise<boolean> => {
              if (interrupted || this.stopped.has(task.id)) return false;
              const oldUri = managedDirectory ? managedDownloadUri(page, managedDirectory) : undefined;
              const retired: string[] = [];
              const result = await repository.commitDownloadedPage(task.id, task.chapterId, page, savedUri, completed + 1,
                oldUri ? retired : undefined);
              if (result === 'changed') throw new Error('章节页面已更新，请重试下载');
              if (result !== 'saved') return false;
              for (const uri of retired) await safeFileUnlink(localUriToPath(uri));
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
        await this.requeueDownload(repository, task.id, WAITING_FOR_DOWNLOAD_NETWORK);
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
      let result: 'saved' | 'stopped' | 'changed';
      try {
        result = await repository.finishDownload(task.id, task.chapterId, stored, completed, totalPages, allLocal, archive);
      } catch (error) {
        if (archive) {
          const uri = archive.uri;
          const current = await repository.listPages(task.chapterId).catch((): undefined => undefined);
          if (current && !current.some((page: PageDescriptor): boolean => page.localUri === uri || page.url === uri)) {
            await safeFileUnlink(localUriToPath(uri));
          }
        }
        throw error instanceof Error ? error : new Error(String(error));
      }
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
        await this.requeueDownload(repository, task.id, WAITING_FOR_DOWNLOAD_NETWORK);
        return;
      }
      const message: string = downloadErrorMessage(error instanceof Error ? error : new Error(String(error)), free);
      await repository.updateDownloadTask(task.id, 'failed', completed, message, totalPages, this.activeStates);
    }
  }
}

export const downloadRuntime: DownloadRuntime = new DownloadRuntime();
