import backgroundTaskManager from '@ohos.resourceschedule.backgroundTaskManager';
import wantAgent from '@ohos.app.ability.wantAgent';
import notificationManager from '@ohos.notificationManager';
import { common } from '@kit.AbilityKit';
import { BookDownloadBatch, DownloadTask } from '../domain/Models';
import { libraryRuntime } from '../data/LibraryRuntime';
import { downloadRuntime } from './DownloadRuntime';
import { chapterDownloadPercent, downloadBatchProgress } from './DownloadPolicy';

export class BackgroundDownloadTask {
  private readonly context: common.UIAbilityContext;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  start(): void {
    if (this.observing) return;
    this.observing = true;
    try {
      backgroundTaskManager.on('continuousTaskCancel', this.onCancel);
    } catch (error) {
      console.warn(`Download background task unavailable: ${String(error)}`);
    }
    downloadRuntime.setTransferListener(() => { this.schedule(0); });
    this.schedule(0);
  }

  setForeground(foreground: boolean): void {
    this.foreground = foreground;
    if (foreground) this.schedule(0);
  }

  dispose(): void {
    if (!this.observing) return;
    this.observing = false;
    downloadRuntime.setTransferListener(undefined);
    downloadRuntime.setBackgroundTaskActive(false);
    if (this.timer !== undefined) clearTimeout(this.timer);
    this.timer = undefined;
    try { backgroundTaskManager.off('continuousTaskCancel', this.onCancel); } catch (_) {}
    if (!this.updating) this.stopTask(true).catch(() => {});
  }

  private schedule(delay: number = 350): void {
    if (!this.observing || this.timer !== undefined) return;
    if (this.updating) {
      this.refreshPending = true;
      return;
    }
    this.timer = setTimeout(() => {
      this.timer = undefined;
      this.update();
    }, delay);
  }

  private foreground: boolean = false;
  private timer?: number;
  private observing: boolean = false;
  private notification?: backgroundTaskManager.ContinuousTaskNotification;
  private updating: boolean = false;
  private refreshPending: boolean = false;
  private stoppedByUser: boolean = false;
  private lastProgress: string = '';
  private progressBookId?: string;
  private lastTaskSnapshot: string = '';
  private readonly taskIds: Set<string> = new Set();
  private retryAfter: number = 0;
  private stoppingId?: number;
  private readonly onCancel = (info: backgroundTaskManager.ContinuousTaskCancelInfo): void => {
    if (info.id !== this.notification?.continuousTaskId) return;
    this.notification = undefined;
    downloadRuntime.setBackgroundTaskActive(false);
    if (info.id === this.stoppingId) return;
    const user = info.reason === backgroundTaskManager.ContinuousTaskCancelReason.USER_CANCEL ||
      info.reason === backgroundTaskManager.ContinuousTaskCancelReason.USER_CANCEL_REMOVE_NOTIFICATION;
    this.stoppedByUser = user;
    this.retryAfter = Date.now() + 3000;
    this.taskIds.clear();
    console.info(`Download background task cancel id=${info.id} reason=${info.reason} detail=${info.detailedReason}`);
    if (!user) return;
    downloadRuntime.changeQueue('paused').catch((error: Error) => {
      console.error(`Download background task pause failed ${error.message}`);
    }).finally(() => {
      this.stoppedByUser = false;
      this.schedule(0);
    });
  };

  private async update(): Promise<void> {
    if (this.updating || !this.observing) return;
    this.updating = true;
    this.refreshPending = false;
    try {
      AppStorage.setOrCreate<boolean>('downloadWaitingForWifi', downloadRuntime.waitingForNetwork());
      AppStorage.setOrCreate<boolean>('downloadWaitingForStorage', downloadRuntime.waitingForStorage());
      const revision = downloadRuntime.bookDownloadRevision();
      const repository = libraryRuntime.getRepository();
      const all = await repository.listDownloadTasks();
      if (!this.observing) return;
      const snapshot = `${revision}:${JSON.stringify(all)}`;
      if (snapshot !== this.lastTaskSnapshot) {
        const batches = await repository.listBookDownloadBatches();
        if (!this.observing) return;
        this.lastTaskSnapshot = snapshot;
        AppStorage.setOrCreate<BookDownloadBatch[]>('bookDownloadBatches', batches);
        AppStorage.setOrCreate<DownloadTask[]>('downloadProgressTasks', all);
        const pending = all.filter((task: DownloadTask): boolean =>
          task.state === 'queued' || task.state === 'running' || task.state === 'paused');
        const paused = pending.every((task: DownloadTask): boolean => task.state === 'paused');
        AppStorage.setOrCreate<string>('downloadQueueSubtitle', pending.length === 0 ? '' :
          `${paused ? '已暂停 • ' : ''}剩余 ${pending.length} 章`);
      }
      const active = all.filter((task: DownloadTask): boolean => task.state === 'running' || task.state === 'queued');
      const hasTransfers = downloadRuntime.hasActiveTransfers();
      const networkBlocked = !hasTransfers && this.notification !== undefined &&
        (downloadRuntime.waitingForNetwork() || downloadRuntime.waitingForConnection());
      if (active.length === 0 || networkBlocked) {
        if (hasTransfers || (this.notification && Date.now() < this.retryAfter)) return;
        try {
          if (active.length === 0 && this.notification) {
            const finished = all.filter((task: DownloadTask): boolean => this.taskIds.has(task.id));
            const book = (AppStorage.get<BookDownloadBatch[]>('bookDownloadBatches') ?? [])
              .find((item: BookDownloadBatch): boolean => item.mangaId === this.progressBookId);
            const finishedBook = book && downloadBatchProgress(all, book.chapterIds, book.downloadedChapterIds).percent === 100
              ? book : undefined;
            if (finishedBook || (finished.length === this.taskIds.size && finished.length > 0 &&
              finished.every((task: DownloadTask): boolean => task.state === 'completed'))) {
              await this.publishProgress(all, finished, finishedBook);
            }
          }
        } finally {
          await this.stopTask(true);
          if (!this.notification) this.retryAfter = 0;
          this.taskIds.clear();
        }
        return;
      }
      if (!this.notification && hasTransfers && this.foreground && !this.stoppedByUser &&
        Date.now() >= this.retryAfter) {
        const agent = await wantAgent.getWantAgent({
          wants: [{ bundleName: this.context.abilityInfo.bundleName, abilityName: this.context.abilityInfo.name }],
          operationType: wantAgent.OperationType.START_ABILITY,
          requestCode: 260,
          wantAgentFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
        });
        const request = new backgroundTaskManager.ContinuousTaskRequest();
        request.backgroundTaskModes = [backgroundTaskManager.BackgroundTaskMode.MODE_DATA_TRANSFER];
        request.backgroundTaskSubmodes = [backgroundTaskManager.BackgroundTaskSubmode.SUBMODE_LIVE_VIEW_NOTIFICATION];
        request.wantAgent = agent;
        if (!this.observing || !this.foreground || !downloadRuntime.hasActiveTransfers()) return;
        this.notification = await backgroundTaskManager.startBackgroundRunning(this.context, request);
        if (!this.observing) {
          await this.stopTask(true);
          return;
        }
        downloadRuntime.setBackgroundTaskActive(this.notification.continuousTaskId !== undefined);
        this.lastProgress = '';
        this.progressBookId = undefined;
        console.info(`Download background task started ${JSON.stringify(this.notification)}`);
      }
      if (!this.notification) return;
      for (const task of active) this.taskIds.add(task.id);
      await this.publishProgress(all, active);
    } catch (error) {
      this.retryAfter = Date.now() + 3000;
      console.error(`Download background task error ${JSON.stringify(error)}`);
    } finally {
      this.updating = false;
      if (!this.observing && this.notification) this.stopTask(true).catch(() => {});
      if (this.refreshPending) this.schedule(0);
      else if (this.notification || downloadRuntime.hasActiveTransfers()) this.schedule();
    }
  }

  private async publishProgress(all: DownloadTask[], focus: DownloadTask[], finishedBook?: BookDownloadBatch): Promise<void> {
    const notification = this.notification;
    if (!notification || Date.now() < this.retryAfter) return;
    const batches = AppStorage.get<BookDownloadBatch[]>('bookDownloadBatches') ?? [];
    const batch = finishedBook ?? batches.find((item: BookDownloadBatch): boolean => focus.length > 0 &&
      focus.every((task: DownloadTask): boolean => task.mangaId === item.mangaId && item.chapterIds.includes(task.chapterId)));
    this.progressBookId = batch?.mangaId;
    const tasks = all.filter((task: DownloadTask): boolean => this.taskIds.has(task.id) && task.state !== 'cancelled');
    const single = !batch && tasks.length === 1 ? tasks[0] : undefined;
    const summary = downloadBatchProgress(all,
      batch?.chapterIds ?? tasks.map((task: DownloadTask): string => task.chapterId), batch?.downloadedChapterIds);
    const percent = single ? chapterDownloadPercent(single) : summary.percent;
    const title = `${batch ? '全书下载' : single ? '章节下载' : '下载队列'} ${percent}%`;
    const fileName = single ? (single.totalPages > 0 ? `${single.completedPages}/${single.totalPages} 页` : '正在获取页数') :
      `已完成 ${summary.completed}/${summary.total} 章`;
    const update = `${title}:${fileName}`;
    if (this.lastProgress === update) return;
    const request: notificationManager.NotificationRequest = {
      id: notification.notificationId,
      notificationSlotType: notificationManager.SlotType.LIVE_VIEW,
      content: {
        notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_SYSTEM_LIVE_VIEW,
        systemLiveView: { typeCode: 8, title, text: fileName }
      },
      template: { name: 'downloadTemplate', data: { title, fileName, progressValue: percent } }
    };
    try {
      await notificationManager.publish(request);
      if (this.notification === notification) this.lastProgress = update;
      console.info(`Download background task progress ${percent}% foreground=${this.foreground}`);
    } catch (error) {
      // Do not fail or tight-loop the continuous task if live-view notifications are disabled.
      if (this.notification === notification) this.lastProgress = update;
      console.warn(`Download live notification skipped: ${JSON.stringify(error)}`);
    }
  }

  private async stopTask(force: boolean = false): Promise<void> {
    const notification = this.notification;
    const id = notification?.continuousTaskId;
    if (id === undefined) return;
    if (!force && Date.now() < this.retryAfter) return;
    this.stoppingId = id;
    try {
      await backgroundTaskManager.stopBackgroundRunning(this.context, id);
    } catch (error) {
      if (this.notification === notification) {
        let tasks: backgroundTaskManager.ContinuousTaskInfo[] | undefined;
        try { tasks = await backgroundTaskManager.getAllContinuousTasks(this.context, true); } catch (_) {}
        if (this.notification === notification &&
          (!tasks || tasks.some((task: backgroundTaskManager.ContinuousTaskInfo): boolean => task.continuousTaskId === id))) {
          throw error instanceof Error ? error : new Error(String(error));
        }
      }
    } finally {
      this.stoppingId = undefined;
    }
    if (this.notification === notification) {
      this.notification = undefined;
      downloadRuntime.setBackgroundTaskActive(false);
    }
    console.info(`Download background task stopped ${id}`);
  }

}
