import backgroundTaskManager from '@ohos.resourceschedule.backgroundTaskManager';
import wantAgent from '@ohos.app.ability.wantAgent';
import notificationManager from '@ohos.notificationManager';
import { common } from '@kit.AbilityKit';
import { DownloadTask } from '../domain/Models';
import { libraryRuntime } from '../data/LibraryRuntime';
import { downloadRuntime } from './DownloadRuntime';

export class BackgroundDownloadTask {
  private readonly context: common.UIAbilityContext;

  constructor(context: common.UIAbilityContext) {
    this.context = context;
  }

  start(): void {
    if (this.observing) return;
    try {
      backgroundTaskManager.on('continuousTaskCancel', this.onCancel);
      this.observing = true;
      downloadRuntime.setTransferListener(() => { this.schedule(0); });
      this.schedule(0);
    } catch (error) {
      console.warn(`Download background task unavailable: ${String(error)}`);
    }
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
  private stoppedByUser: boolean = false;
  private lastProgress: string = '';
  private readonly taskIds: Set<string> = new Set();
  private retryAfter: number = 0;
  private stoppingId?: number;
  private readonly onCancel = (info: backgroundTaskManager.ContinuousTaskCancelInfo): void => {
    if (info.id !== this.notification?.continuousTaskId || info.id === this.stoppingId) return;
    this.notification = undefined;
    downloadRuntime.setBackgroundTaskActive(false);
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
    try {
      const all = await libraryRuntime.getRepository().listDownloadTasks();
      if (!this.observing) return;
      const active = all.filter((task: DownloadTask): boolean => task.state === 'running' || task.state === 'queued');
      if (active.length === 0) {
        await this.stopTask();
        if (!this.notification && active.length === 0) this.retryAfter = 0;
        this.taskIds.clear();
        return;
      }
      if (!this.notification && downloadRuntime.hasActiveTransfers() && this.foreground && !this.stoppedByUser &&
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
        if (!this.observing || !this.foreground) return;
        this.notification = await backgroundTaskManager.startBackgroundRunning(this.context, request);
        if (!this.observing) {
          await this.stopTask(true);
          return;
        }
        downloadRuntime.setBackgroundTaskActive(this.notification.continuousTaskId !== undefined);
        this.lastProgress = '';
        console.info(`Download background task started ${JSON.stringify(this.notification)}`);
      }
      const notification = this.notification;
      if (!notification) return;
      for (const task of active) this.taskIds.add(task.id);
      let done = 0;
      let total = 0;
      for (const task of all) {
        if (!this.taskIds.has(task.id) ||
          (task.state !== 'running' && task.state !== 'queued' && task.state !== 'completed')) continue;
        done += task.completedPages;
        total += Math.max(1, task.completedPages, task.totalPages);
      }
      const progressValue = Math.min(100, Math.floor(100 * done / Math.max(1, total)));
      const update = `${done}:${total}:${active.length}`;
      if (this.lastProgress === update || Date.now() < this.retryAfter) return;
      const title = '漫画下载';
      const fileName = `${done}/${total} 页 · ${active.length} 个任务`;
      const progress: notificationManager.NotificationRequest = {
        id: notification.notificationId,
        notificationSlotType: notificationManager.SlotType.LIVE_VIEW,
        content: {
          notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_SYSTEM_LIVE_VIEW,
          systemLiveView: { typeCode: 8, title, text: fileName }
        },
        template: { name: 'downloadTemplate', data: { title, fileName, progressValue } }
      };
      await notificationManager.publish(progress);
      if (this.notification !== notification) return;
      this.lastProgress = update;
      console.info(`Download background task progress ${progressValue} (${done}/${total}) active=${active.length} foreground=${this.foreground}`);
    } catch (error) {
      this.retryAfter = Date.now() + 3000;
      console.error(`Download background task error ${JSON.stringify(error)}`);
    } finally {
      this.updating = false;
      if (!this.observing && this.notification) this.stopTask(true).catch(() => {});
      if (this.observing && (this.notification || downloadRuntime.hasActiveTransfers())) this.schedule();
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
      if (this.notification === notification) {
        this.notification = undefined;
        downloadRuntime.setBackgroundTaskActive(false);
      }
    } finally {
      this.stoppingId = undefined;
    }
    console.info(`Download background task stopped ${id}`);
  }

}
