import { EmptyStateFace } from './components/EmptyStateFace';
import { showPageAlert, sheetCloseIcon } from './components/PageDialogs';
import { SHEET_RESIZE_MOTION } from './components/PageMotion';
import { LengthMetrics } from '@kit.ArkUI';
import { DownloadTask } from '../core/domain/Models';
import { LibraryRepository } from '../core/library/LibraryRepository';
import { libraryRuntime } from '../core/data/LibraryRuntime';
import { downloadRuntime } from '../core/reader/DownloadRuntime';
import { chapterDownloadPercent, downloadTaskStatusText, moveDownloadSeries } from '../core/reader/DownloadPolicy';

interface DownloadQueueSection {
  id: string;
  name: string;
  tasks: DownloadTask[];
}

const QUEUE_HEADER_HEIGHT: number = 48;
const QUEUE_ROW_HEIGHT: number = 120;

@Component
export struct DownloadQueuePage {
  @Link open: boolean;
  @StorageProp('appBottomInset') private bottomInset: number = 0;
  @StorageProp('appThemePrimary') private themePrimary: string = '#6750A4';
  @StorageProp('appThemeError') private themeError: string = '#AD241D';
  @StorageProp('appThemePrimaryContainer') private actionBg: string = '#EADDFF';
  @StorageProp('appThemeCardBg') private themeCardBg: string = '#F3EDF7';
  @StorageProp('appThemeText') private themeText: string = '#1D1B20';
  @StorageProp('appThemeSubtext') private themeSubtext: string = '#49454F';
  @StorageProp('downloadWaitingForWifi') private waitingForWifi: boolean = false;
  @State private queueLoaded: boolean = false;
  @State private queueReadFailed: boolean = false;
  private refreshRequest: number = 0;
  private appliedRefresh: number = 0;
  @State private tasks: DownloadTask[] = [];
  @StorageProp('downloadWaitingForStorage') private waitingForStorage: boolean = false;
  @StorageProp('downloadProgressTasks') @Watch('onTasksChanged') private progressTasks: DownloadTask[] = [];
  @State private changingQueue: boolean = false;
  @State private queueNotice: string = '';
  @State private draggedKey: string = '';
  @State private dragOffset: number = 0;
  private dragOrigin: number = 0;
  private dragPoint: number = 0;
  private dragScrollOrigin: number = 0;
  private dragMin: number = 0;
  private dragMax: number = 0;
  private dragSource: string = '';
  private dragTask?: string;
  private dragTimer?: number;
  private listTop: number = 0;
  private listHeight: number = 0;
  private readonly queueScroller: Scroller = new Scroller();
  private readonly repository: LibraryRepository = libraryRuntime.getRepository();
  private pendingSnapshot: boolean = false;

  aboutToAppear(): void {
    this.refresh();
  }

  aboutToDisappear(): void {
    this.pendingSnapshot = false;
    this.appliedRefresh = ++this.refreshRequest;
    this.resetDrag();
  }

  private onTasksChanged(): void {
    if (this.draggedKey !== '') {
      this.pendingSnapshot = true;
      return;
    }
    this.appliedRefresh = ++this.refreshRequest;
    this.applyTasks(this.progressTasks);
  }

  private applyTasks(items: DownloadTask[]): void {
    if (!this.queueLoaded || this.queueReadFailed || items.length !== this.tasks.length) {
      this.getUIContext().animateTo(SHEET_RESIZE_MOTION, () => {
        this.tasks = items;
        this.queueLoaded = true;
        this.queueReadFailed = false;
      });
    } else {
      this.tasks = items;
    }
  }

  private refresh(): void {
    if (this.draggedKey !== '') return;
    const request = ++this.refreshRequest;
    this.repository.listDownloadTasks().then((items: DownloadTask[]) => {
      if (request <= this.appliedRefresh || this.draggedKey !== '') return;
      this.appliedRefresh = request;
      this.applyTasks(items);
    }).catch(() => {
      if (request <= this.appliedRefresh) return;
      this.appliedRefresh = request;
      if (!this.queueReadFailed) {
        this.getUIContext().animateTo(SHEET_RESIZE_MOTION, () => { this.queueReadFailed = true; });
      }
    });
  }

  private sectionTasks(sourceId: string): DownloadTask[] {
    return this.tasks.filter((task: DownloadTask) => (task.sourceId ?? '') === sourceId);
  }

  private sections(): DownloadQueueSection[] {
    const groups = new Map<string, DownloadQueueSection>();
    for (const task of this.tasks) {
      const id = task.sourceId ?? '';
      let section = groups.get(id);
      if (!section) {
        section = { id: id, name: task.sourceName || id || '本地', tasks: [] };
        groups.set(id, section);
      }
      section.tasks.push(task);
    }
    return Array.from(groups.values());
  }

  private reorder(sections: DownloadQueueSection[]): void {
    const ids: string[] = [];
    sections.forEach((section: DownloadQueueSection) =>
      section.tasks.forEach((task: DownloadTask) => ids.push(task.id)));
    this.reorderIds(ids);
  }

  private async reorderIds(ids: string[]): Promise<void> {
    if (this.changingQueue) return;
    this.changingQueue = true;
    this.queueNotice = '';
    try {
      await downloadRuntime.reorderQueue(ids);
    } catch (error) {
      this.queueNotice = error instanceof Error ? error.message : String(error);
    } finally {
      this.refresh();
      this.changingQueue = false;
    }
  }

  private sort(byDate: boolean, descending: boolean): void {
    const sections = this.sections();
    sections.forEach((section: DownloadQueueSection) => section.tasks.sort((left: DownloadTask, right: DownloadTask) => {
      const result = byDate ? Number(left.dateUpload ?? 0) - Number(right.dateUpload ?? 0)
        : (left.chapterNumber ?? -1) - (right.chapterNumber ?? -1);
      return descending ? -result : result;
    }));
    this.reorder(sections);
  }

  private finishDrag(sourceId: string, taskId?: string): void {
    const offset = this.dragOffset;
    this.resetDrag();
    const sections = this.sections();
    const source = sections.findIndex((section: DownloadQueueSection) => section.id === sourceId);
    if (source < 0) return;
    if (taskId !== undefined) {
      const tasks = sections[source].tasks;
      const index = tasks.findIndex((task: DownloadTask) => task.id === taskId);
      if (index < 0) return;
      const slots = Math.sign(offset) * Math.round(Math.abs(offset) / QUEUE_ROW_HEIGHT);
      const target = Math.max(0, Math.min(tasks.length - 1, index + slots));
      if (target === index) return;
      const task = tasks.splice(index, 1)[0];
      tasks.splice(target, 0, task);
    } else {
      let target = source;
      const step = Math.sign(offset);
      let distance = Math.abs(offset);
      while (step !== 0 && target + step >= 0 && target + step < sections.length) {
        const height = QUEUE_HEADER_HEIGHT;
        if (distance < height / 2) break;
        distance -= height;
        target += step;
      }
      if (target === source) return;
      const section = sections.splice(source, 1)[0];
      sections.splice(target, 0, section);
    }
    this.reorder(sections);
  }

  @Builder
  private queueMenu() {
    Menu() {
      if (this.hasCancellableTasks()) {
        MenuItem({ content: '全部取消' }).onClick(() => this.confirmCancelQueue())
      }
      if (this.tasks.some((task: DownloadTask) => task.state === 'completed' || task.state === 'cancelled')) {
        MenuItem({ content: '清理已完成' }).onClick(() => this.clearCompleted())
      }
    }
  }

  @Builder
  private sortMenu() {
    Menu() {
      MenuItem({ content: '按上传日期', builder: () => this.sortDirection(true) })
      MenuItem({ content: '按章节编号', builder: () => this.sortDirection(false) })
    }
  }

  @Builder
  private sortDirection(byDate: boolean) {
    Menu() {
      MenuItem({ content: byDate ? '从新到旧' : '升序' }).onClick(() => this.sort(byDate, byDate))
      MenuItem({ content: byDate ? '从旧到新' : '降序' }).onClick(() => this.sort(byDate, !byDate))
    }
  }

  private moveChapter(task: DownloadTask, toTop: boolean): void {
    const sections = this.sections();
    const section = sections.find((item: DownloadQueueSection) => item.id === (task.sourceId ?? ''));
    if (!section) return;
    const index = section.tasks.findIndex((item: DownloadTask) => item.id === task.id);
    if (index < 0) return;
    const moved = section.tasks.splice(index, 1)[0];
    section.tasks.splice(toTop ? 0 : section.tasks.length, 0, moved);
    this.reorder(sections);
  }

  private moveSeries(task: DownloadTask, toTop: boolean): void {
    const tasks = this.sections().flatMap((section: DownloadQueueSection): DownloadTask[] => section.tasks);
    this.reorderIds(moveDownloadSeries(tasks, task.mangaId, toTop));
  }

  private chapterMenu(task: DownloadTask): MenuElement[] {
    const tasks = this.sectionTasks(task.sourceId ?? '');
    const menu: MenuElement[] = [];
    if (tasks[0]?.id !== task.id) {
      menu.push({ value: '移到顶部', action: () => this.moveChapter(task, true) });
    }
    menu.push({ value: '将作品移到顶部', action: () => this.moveSeries(task, true) });
    if (tasks[tasks.length - 1]?.id !== task.id) {
      menu.push({ value: '移到底部', action: () => this.moveChapter(task, false) });
    }
    menu.push({ value: '将作品移到底部', action: () => this.moveSeries(task, false) });
    if (task.state !== 'completed' && task.state !== 'cancelled') {
      menu.push({ value: '取消', action: () => this.changeState(task, 'cancelled') });
    }
    if (this.hasCancellableTasks(task.mangaId)) {
      menu.push({ value: '取消此作品', action: () => this.confirmCancelQueue(task.mangaId) });
    }
    return menu;
  }

  private hasCancellableTasks(mangaId?: string): boolean {
    return this.tasks.some((task: DownloadTask): boolean => task.state !== 'completed' && task.state !== 'cancelled' &&
      (mangaId === undefined || task.mangaId === mangaId));
  }

  private confirmCancelQueue(mangaId?: string): void {
    if (this.changingQueue || !this.hasCancellableTasks(mangaId)) return;
    showPageAlert(this.getUIContext(), {
      title: mangaId === undefined ? '全部取消' : '取消此作品',
      message: (mangaId === undefined ? '取消队列中所有未完成的下载任务？' : '取消此作品未完成的下载任务？') +
        '已保存的离线页面和已完成任务会保留。',
      primaryButton: { value: '返回', action: () => {} },
      secondaryButton: { value: '取消任务', action: () => { this.cancelQueue(mangaId); } }
    });
  }

  private async cancelQueue(mangaId?: string): Promise<void> {
    if (this.changingQueue) return;
    this.changingQueue = true;
    this.queueNotice = '';
    try {
      await downloadRuntime.cancelQueue(mangaId);
    } catch (error) {
      this.queueNotice = error instanceof Error ? error.message : String(error);
    } finally {
      this.refresh();
      this.changingQueue = false;
    }
  }

  private resetDrag(): void {
    if (this.dragTimer !== undefined) clearInterval(this.dragTimer);
    this.dragTimer = undefined;
    this.draggedKey = '';
    this.dragOffset = 0;
    if (this.pendingSnapshot) {
      this.pendingSnapshot = false;
      this.refresh();
    }
  }

  private updateDragOffset(): void {
    const scroll = this.queueScroller.currentOffset().yOffset - this.dragScrollOrigin;
    const offset = this.dragPoint - this.dragOrigin + scroll;
    this.dragOffset = Math.max(this.dragMin, Math.min(this.dragMax, offset));
  }

  private scrollDuringDrag(): void {
    if (this.dragPoint === this.dragOrigin || this.listHeight <= 0) return;
    this.updateDragOffset();
    const edge = 48;
    const local = this.dragPoint - this.listTop;
    if (local < edge && this.dragOffset > this.dragMin) {
      this.queueScroller.scrollBy(0, -Math.min(20, (edge - local) / 2, this.dragOffset - this.dragMin));
    } else if (local > this.listHeight - edge && this.dragOffset < this.dragMax) {
      this.queueScroller.scrollBy(0, Math.min(20, (local - this.listHeight + edge) / 2, this.dragMax - this.dragOffset));
    }
  }

  private beginDrag(event: TouchEvent, sourceId: string, key: string, taskId?: string): void {
    const point = event.changedTouches[0];
    if (event.type !== TouchType.Down || !point || this.changingQueue || this.draggedKey !== '') return;
    const entries: string[] = taskId === undefined
      ? this.sections().map((section: DownloadQueueSection) => section.id)
      : this.sectionTasks(sourceId).map((task: DownloadTask) => task.id);
    const index = entries.indexOf(taskId ?? sourceId);
    if (index < 0) return;
    const height = taskId === undefined ? QUEUE_HEADER_HEIGHT : QUEUE_ROW_HEIGHT;
    this.dragMin = -index * height;
    this.dragMax = (entries.length - index - 1) * height;
    this.dragSource = sourceId;
    this.dragTask = taskId;
    this.dragOrigin = point.windowY;
    this.dragPoint = point.windowY;
    this.dragScrollOrigin = this.queueScroller.currentOffset().yOffset;
    this.draggedKey = key;
    this.dragTimer = setInterval(() => this.scrollDuringDrag(), 24);
  }

  private handleDrag(event: TouchEvent): void {
    if (this.draggedKey === '') return;
    event.stopPropagation();
    const point = event.changedTouches[0];
    if ((event.type === TouchType.Move || event.type === TouchType.Up) && point) {
      this.dragPoint = point.windowY;
      this.updateDragOffset();
    }
    if (event.type === TouchType.Up) this.finishDrag(this.dragSource, this.dragTask);
    if (event.type === TouchType.Cancel) this.resetDrag();
  }

  @Builder
  private dragHandle(sourceId: string, key: string, taskId?: string) {
    Stack() {
      Image($r('app.media.download_queue_drag')).width(24).height(24)
        .fillColor(this.themeSubtext).accessibilityLevel('no')
    }
      .width(48).height(48)
      .accessibilityText(taskId === undefined ? '拖动来源' : '拖动章节')
      .onTouch((event: TouchEvent) => this.beginDrag(event, sourceId, key, taskId))
  }

  @Builder
  private sectionHeader(section: DownloadQueueSection) {
    Row() {
      if (this.sections().length > 1) {
        this.dragHandle(section.id, 'source:' + section.id)
      }
      Text(`${section.name} (${this.sectionTasks(section.id).length})`).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.themePrimary).layoutWeight(1)
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .height(QUEUE_HEADER_HEIGHT).width('100%').padding({ left: 16, right: 8 })
    .backgroundColor(this.themeCardBg)
    .translate({ y: this.draggedKey === 'source:' + section.id ? this.dragOffset : 0 })
    .zIndex(this.draggedKey === 'source:' + section.id ? 1 : 0)
  }

  private clearCompleted(): void {
    this.queueNotice = '';
    this.repository.clearCompletedDownloads().then(() => {
      downloadRuntime.refreshBookDownloadProgress();
      this.refresh();
    }).catch(() => {
      this.queueNotice = '清理已完成任务失败，请稍后重试';
    });
  }

  private async changeState(task: DownloadTask, state: 'cancelled' | 'queued' | 'paused'): Promise<void> {
    if (this.changingQueue) return;
    this.changingQueue = true;
    this.queueNotice = '';
    try {
      if (state === 'cancelled') await downloadRuntime.cancelTask(task);
      else if (state === 'queued') await downloadRuntime.resumeTask(task);
      else await downloadRuntime.pauseTask(task);
    } catch (error) {
      this.queueNotice = error instanceof Error ? error.message : String(error);
    } finally {
      this.refresh();
      this.changingQueue = false;
    }
  }

  private async changeQueue(state: 'paused' | 'queued' | 'retryFailed'): Promise<void> {
    if (this.changingQueue) return;
    this.changingQueue = true;
    this.queueNotice = '';
    try {
      await downloadRuntime.changeQueue(state);
    } catch (error) {
      this.queueNotice = error instanceof Error ? error.message : String(error);
    } finally {
      this.refresh();
      this.changingQueue = false;
    }
  }

  build() {
    Column() {
      Row() {
        Row() {
          Text('下载队列').fontSize(22).fontColor(this.themeText).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
          if (this.tasks.length > 0) {
            Text(String(this.tasks.length)).fontSize(14).padding({ left: 8, right: 8, top: 2, bottom: 2 })
              .fontColor(this.themeText).backgroundColor(this.themeCardBg).borderRadius(12)
              .margin({ left: 4 }).flexShrink(0).accessibilityText(`队列共 ${this.tasks.length} 项任务`)
          }
        }.layoutWeight(1)
        if (this.tasks.length > 0) {
          Button({ type: ButtonType.Circle }) {
            Image($r('app.media.download_queue_sort')).width(24).height(24)
              .fillColor(this.themeSubtext).accessibilityLevel('no')
          }
            .width(48).height(48).padding(0).backgroundColor(Color.Transparent)
            .accessibilityText('排序').enabled(!this.changingQueue)
            .bindMenu(this.sortMenu)
        }
        if (this.hasCancellableTasks() ||
          this.tasks.some((task: DownloadTask) => task.state === 'completed' || task.state === 'cancelled')) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.more')).fontSize(24).fontColor([this.themeSubtext]).accessibilityLevel('no')
          }
            .width(48).height(48).padding(0)
            .backgroundColor(Color.Transparent)
            .accessibilityText('队列菜单').enabled(!this.changingQueue)
            .bindMenu(this.queueMenu)
        }
        Button({ type: ButtonType.Circle }) {
          sheetCloseIcon(() => this.themeText, () => this.themeCardBg)
        }.width(44).height(44).padding(0).backgroundColor(Color.Transparent)
          .accessibilityText('关闭下载队列').onClick(() => this.open = false)
      }
      .width('100%').height(64).padding({ left: 16, right: 16 })

      if (this.queueLoaded && this.queueReadFailed) {
        Row({ space: 12 }) {
          Text('无法刷新下载队列').fontSize(13).fontColor(this.themeError).layoutWeight(1)
          Button('重试').onClick(() => this.refresh())
        }.width('100%').padding({ left: 16, right: 16, top: 4, bottom: 4 })
      } else if (this.queueLoaded && this.waitingForStorage) {
        Text('等待恢复下载队列').fontSize(13).fontColor(this.themeText)
          .width('100%').padding({ left: 16, right: 16, top: 4, bottom: 4 })
      }
      if (!this.queueLoaded) {
        Column({ space: 12 }) {
          if (this.queueReadFailed) {
            Text('无法读取下载队列').fontSize(14).fontColor(this.themeError)
            Button('重试').onClick(() => this.refresh())
          } else {
            LoadingProgress().width(40).height(40).accessibilityText('正在读取下载队列')
          }
        }.width('100%').padding({ top: 24, left: 24, right: 24, bottom: 24 + this.bottomInset })
          .justifyContent(FlexAlign.Center)
      } else if (this.tasks.length === 0) {
        Scroll() {
          Column({ space: 8 }) {
            EmptyStateFace()
            Text('无下载任务').fontSize(14).fontColor(this.themeSubtext).textAlign(TextAlign.Center)
          }
          .width('100%')
          .padding({ left: 24, right: 24, top: 16, bottom: 24 + this.bottomInset })
          .justifyContent(FlexAlign.Center)
        }
        .width('100%')
        .flexShrink(1)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      } else {
        Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) } }) {
          Button('暂停全部', { type: ButtonType.Capsule })
            .fontSize(13).constraintSize({ minHeight: 40 }).backgroundColor(this.actionBg).fontColor(this.themeText)
            .enabled(!this.changingQueue && this.tasks.some((task: DownloadTask) => task.state === 'queued' || task.state === 'running'))
            .onClick(() => { this.changeQueue('paused'); })
          Button('继续已暂停', { type: ButtonType.Capsule })
            .fontSize(13).constraintSize({ minHeight: 40 }).backgroundColor(this.actionBg).fontColor(this.themeText)
            .enabled(!this.changingQueue && this.tasks.some((task: DownloadTask) => task.state === 'paused'))
            .onClick(() => { this.changeQueue('queued'); })
          Button('重试失败任务', { type: ButtonType.Capsule })
            .fontSize(13).constraintSize({ minHeight: 40 }).backgroundColor(this.actionBg).fontColor(this.themeText)
            .enabled(!this.changingQueue && this.tasks.some((task: DownloadTask) => task.state === 'failed'))
            .onClick(() => { this.changeQueue('retryFailed'); })
        }
        .width('100%')
        .padding({ left: 16, top: 12, right: 16 })
        if (this.queueNotice) {
          Text(this.queueNotice).fontSize(13).fontColor(this.themeError).padding(8)
        }
        List({ scroller: this.queueScroller }) {
          ForEach(this.sections(), (section: DownloadQueueSection) => {
            ListItemGroup({ header: () => this.sectionHeader(section) }) {
              if (!this.draggedKey.startsWith('source:')) {
                ForEach(this.sectionTasks(section.id), (task: DownloadTask) => {
                  ListItem() {
                    Column() {
                      Row() {
                        if (this.sectionTasks(section.id).length > 1) {
                          this.dragHandle(section.id, task.id, task.id)
                        }
                        Column() {
                          Row({ space: 8 }) {
                            Text(task.mangaTitle).fontSize(16).fontWeight(FontWeight.Medium).maxLines(1)
                              .textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
                            Text(`${chapterDownloadPercent(task)}%`).fontSize(12).fontColor(this.themeSubtext)
                              .accessibilityText(task.totalPages > 0 ?
                                `下载进度 ${chapterDownloadPercent(task)}%，已下载 ${task.completedPages} 页，共 ${task.totalPages} 页` :
                                `下载进度 ${chapterDownloadPercent(task)}%`)
                          }
                          .width('100%')
                          Text(task.chapterName).fontSize(12).fontColor(this.themeSubtext).margin({ top: 2 }).maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                          Progress({ value: chapterDownloadPercent(task), total: 100, type: ProgressType.Linear })
                            .width('100%')
                            .margin({ top: 8, bottom: 4 })
                        }
                        .layoutWeight(1).alignItems(HorizontalAlign.Start)
                        Button({ type: ButtonType.Circle }) {
                          SymbolGlyph($r('sys.symbol.more')).fontSize(24).fontColor([this.themeSubtext])
                            .accessibilityLevel('no')
                        }
                          .width(48).height(48).padding(0).backgroundColor(Color.Transparent)
                          .accessibilityText(`章节操作，${task.chapterName}`).enabled(!this.changingQueue)
                          .bindMenu(this.chapterMenu(task))
                      }
                      .width('100%')
                      if (task.state === 'failed' && task.error) {
                        Text(task.error).fontSize(13).fontColor(this.themeError).width('100%').maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis }).accessibilityText(task.error)
                      }
                      Row() {
                        Text(downloadTaskStatusText(task, this.waitingForWifi)).fontSize(13).fontColor(this.themePrimary)
                          .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                        if (task.state === 'running' || task.state === 'queued') {
                          Button('暂停').fontSize(12).enabled(!this.changingQueue).onClick(() => this.changeState(task, 'paused'))
                        } else if (task.state === 'paused') {
                          Button('继续').fontSize(12).enabled(!this.changingQueue).onClick(() => this.changeState(task, 'queued'))
                        } else if (task.state === 'failed') {
                          Button('重试').fontSize(12).enabled(!this.changingQueue).onClick(() => this.changeState(task, 'queued'))
                        }
                      }
                      .width('100%')
                    }
                    .width('100%')
                    .height(QUEUE_ROW_HEIGHT).padding({ left: 16, right: 8 })
                  }
                  .translate({ y: this.draggedKey === task.id ? this.dragOffset : 0 })
                  .zIndex(this.draggedKey === task.id ? 1 : 0)
                }, (task: DownloadTask) => `${task.id}:${task.state}:${task.completedPages}:${task.totalPages}:${task.error ?? ''}`)
              }
            }
          }, (section: DownloadQueueSection) => section.id)
        }
        .width('100%')
        .flexShrink(1)
        .onAreaChange((_: Area, area: Area) => {
          this.listTop = Number(area.globalPosition.y);
          this.listHeight = Number(area.height);
        })
        .onTouch((event: TouchEvent) => this.handleDrag(event))
        .contentEndOffset(this.bottomInset)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .enableScrollInteraction(this.draggedKey === '')
        .onGestureJudgeBegin(() => this.draggedKey === '' ? GestureJudgeResult.CONTINUE : GestureJudgeResult.REJECT)
      }
    }
    .width('100%')
    .height(LayoutPolicy.wrapContent)
  }
}
