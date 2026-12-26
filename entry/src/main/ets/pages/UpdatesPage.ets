import { EmptyStateFace } from './components/EmptyStateFace';
import { SearchKeyboardAvoidance } from './components/SearchKeyboardAvoidance';
import { showPageAlert, openPageDialog, askPageDialog, hasPageDialog, pageSheetOptions } from './components/PageDialogs';
import { syncMarkedReadFromPage } from './components/TrackingProgressPrompt';
import { pageMotion, searchMotion } from './components/PageMotion';
import i18n from '@ohos.i18n';
import { AppDatePreferences, appTimeFormatter, DEFAULT_SYSTEM_TIME_DISPLAY, formatAppDate, localCalendarDay,
  readAppDatePreferences, SystemTimeDisplay } from '../core/data/AppearancePreferences';
import { common } from '@kit.AbilityKit';
import { ManwaCoverImage } from './components/ManwaCoverImage';
import { isManwaCoverUri } from '../core/source/ManwaPageFormat';
import preferences from '@ohos.data.preferences';
import { listUpcomingUpdates, UpcomingUpdate } from '../core/data/ReleasePrediction';
import { backDispatcher } from '../core/navigation/BackDispatcher';
import { ChapterSummary, DownloadTask, LibraryCategory, UpdateItem } from '../core/domain/Models';
import { chapterDownloadPercent } from '../core/reader/DownloadPolicy';
import { LibraryRepository } from '../core/library/LibraryRepository';
import { libraryRuntime } from '../core/data/LibraryRuntime';
import { LibraryUpdateOutcome } from '../core/data/LibraryUpdateRuntime';
import { runManualUpdateCheck } from '../core/data/ForegroundUpdateCheck';
import { downloadRuntime } from '../core/reader/DownloadRuntime';
import { sourceRuntime } from '../core/source/SourceRuntime';
import { createLibraryUpdater, updatesPreferences } from '../core/data/UpdatesPreferences';

interface UpcomingDateGroup {
  date: Date;
  items: UpcomingUpdate[];
}

@Component
export struct UpdatesPage {
  @Link open: boolean;
  homeTab: boolean = false;
  @Prop bottomSpacing: number = 0;
  @Prop emptyFaceVisit: number = 0;
  @StorageProp('systemTimeDisplay') private systemTimeDisplay: SystemTimeDisplay = DEFAULT_SYSTEM_TIME_DISPLAY;
  @StorageProp('appThemeOnPrimary') private themeOnPrimary: string = '#FFFFFF';
  @StorageProp('appThemeSuccess') private themeSuccess: string = '#126735';
  @StorageProp('appThemeError') private themeError: string = '#AD241D';
  @StorageProp('appThemeBg') private themeBg: string = '#FFFBFE';
  @StorageProp('appThemeSubtext') private themeSubtext: string = '#49454F';
  @StorageProp('appThemeText') private themeText: string = '#1D1B20';
  @StorageProp('appThemePrimary') private themePrimary: string = '#6750A4';
  @StorageProp('appThemePrimaryContainer') private themePrimaryContainer: string = '#EADDFF';
  @StorageProp('appThemeCardBg') private themeCardBg: string = '#F3EDF7';
  @Link @Watch('onReaderOpenChanged') readerOpen: boolean;
  @Link selectedMangaId: string;
  @Link selectedChapterId: string;
  @Link readerTitle: string;
  onOpenManga: (mangaId: string) => void = (_: string): void => {};
  @State private calendarDatePreferences: AppDatePreferences = new AppDatePreferences();
  @State private calendarFirstWeekday: number = 1;
  @Prop @Watch('onLibraryUpdateChanged') libraryUpdateRevision: number = 0;
  @Prop calendarWide: boolean = false;
  @State private calendarOpen: boolean = false;
  @State private calendarDate: Date = new Date();
  @State private calendarFilters: boolean = false;
  @State private calendarLoading: boolean = false;
  @State private calendarGuideError: string = '';
  @State private calendarError: string = '';
  @State private calendarCategories: LibraryCategory[] = [];
  @State private upcomingUpdates: UpcomingUpdate[] = [];
  @State private includedCategories: string[] = [];
  @State private excludedCategories: string[] = [];
  @State private savingCalendarFilter: boolean = false;
  @State private lastCheckAt: number = 0;
  @State private updates: UpdateItem[] = [];
  @State private filteredUpdates: UpdateItem[] = [];
  @State private query: string = '';
  private readonly searchKeyboard: SearchKeyboardAvoidance = new SearchKeyboardAvoidance();
  @State private filtersOpen: boolean = false;
  @State private checking: boolean = false;
  @State private pullRefreshing: boolean = false;
  @State private initialLoading: boolean = true;
  @State private loadError: string = '';
  @State private checkError: string = '';
  @State private progressText: string = '';
  @State private outcomes: LibraryUpdateOutcome[] = [];
  @State private hideExcludedScanlators: boolean = false;
  @State private filterReady: boolean = false;
  @State private savingFilter: boolean = false;
  @State private refreshingUpdates: boolean = false;
  @State private submittingDownloads: boolean = false;
  @State private downloadNotice: string = '';
  @StorageProp('downloadProgressTasks') @Watch('indexDownloads') private updateDownloadTasks: DownloadTask[] = [];
  @State private tasksByChapter: Map<string, DownloadTask> = new Map();
  @State private filterError: string = '';
  @State private selecting: boolean = false;
  @State private selectedChapterIds: string[] = [];
  @State private savingRead: boolean = false;
  @State private readError: string = '';
  private readonly repository: LibraryRepository = libraryRuntime.getRepository();
  private refreshSequence: number = 0;
  private pullRefreshTimer: number = -1;

  aboutToAppear(): void {
    backDispatcher.register('updates', (): boolean => this.handleBack());
    this.indexDownloads();
    updatesPreferences.getHideExcludedScanlators().then((hidden: boolean) => {
      this.hideExcludedScanlators = hidden;
      this.filterReady = true;
      this.refresh();
    }).catch(() => {
      this.filterError = '读取扫描组筛选设置失败';
      this.filterReady = true;
      this.refresh();
    });
  }

  aboutToDisappear(): void {
    backDispatcher.remove('updates');
    this.refreshSequence++;
    if (this.pullRefreshTimer !== -1) clearTimeout(this.pullRefreshTimer);
  }

  private onLibraryUpdateChanged(): void {
    this.refresh();
  }

  private onReaderOpenChanged(): void {
    if (this.homeTab && !this.readerOpen) this.refresh();
  }

  private async refresh(): Promise<void> {
    if (!this.filterReady) return;
    const sequence: number = ++this.refreshSequence;
    this.refreshingUpdates = true;
    this.loadError = '';
    try {
      const cutoff = new Date();
      cutoff.setMonth(cutoff.getMonth() - 3);
      const recentAfter = cutoff.getTime();
      const schedule = await this.repository.getUpdateSchedule().catch(() => undefined);
      const lastCheckAt = schedule?.lastCheckAt ?? 0;
      const items: UpdateItem[] = await this.repository.listUpdates(this.hideExcludedScanlators, recentAfter, recentAfter);
      if (sequence === this.refreshSequence) {
        this.updates = items;
        this.filterUpdates();
        this.lastCheckAt = lastCheckAt;
      }
    } catch (_) {
      if (sequence === this.refreshSequence) this.loadError = '加载更新失败';
    } finally {
      if (sequence === this.refreshSequence) {
        this.initialLoading = false;
        this.refreshingUpdates = false;
      }
    }
  }

  private dateHeading(timestamp: number): string {
    const date = new Date(timestamp);
    if (!Number.isFinite(date.getTime()) || timestamp <= 0) return '日期未知';
    const elapsedDays = (this.systemTimeDisplay.today - localCalendarDay(date)) / 86400000;
    if (elapsedDays === 0) return '今天';
    if (elapsedDays === 1) return '昨天';
    return formatAppDate(date, '', this.systemTimeDisplay);
  }

  private showDateHeading(item: UpdateItem, index: number): boolean {
    if (index === 0) return true;
    const previous = this.filteredUpdates[index - 1];
    return this.dateHeading(Number(item.dateFetch ?? 0)) !== this.dateHeading(Number(previous.dateFetch ?? 0));
  }

  private async setHideExcludedScanlators(hidden: boolean): Promise<void> {
    if (!this.filterReady || this.savingFilter || this.savingRead || hidden === this.hideExcludedScanlators) return;
    this.savingFilter = true;
    this.filterError = '';
    try {
      await updatesPreferences.setHideExcludedScanlators(hidden);
      this.hideExcludedScanlators = hidden;
      this.updates = [];
      this.filterUpdates();
      await this.refresh();
    } catch (_) {
      this.filterError = '保存扫描组筛选设置失败';
    } finally {
      this.savingFilter = false;
    }
  }

  private indexDownloads(): void {
    const tasks = new Map<string, DownloadTask>();
    for (const task of this.updateDownloadTasks) {
      if (task.state !== 'cancelled' && !tasks.has(task.chapterId)) tasks.set(task.chapterId, task);
    }
    this.tasksByChapter = tasks;
  }

  private downloadActionLabel(item: UpdateItem, task?: DownloadTask): string {
    if (item.downloaded || task?.state === 'completed') return '已下载';
    if (task?.state === 'running') return `下载中 ${chapterDownloadPercent(task)}%`;
    if (task?.state === 'queued') return '等待下载';
    if (task?.state === 'paused') return '继续下载';
    if (task?.state === 'failed') return '重试下载';
    return '下载章节';
  }

  private async changeRowDownload(task: DownloadTask, cancel: boolean): Promise<void> {
    if (this.submittingDownloads || this.savingRead) return;
    this.submittingDownloads = true;
    try {
      if (cancel) await downloadRuntime.cancelTask(task);
      else await downloadRuntime.resumeTask(task);
      this.downloadNotice = '';
    } catch (_) {
      this.downloadNotice = cancel ? '取消下载失败' : '继续下载失败';
    } finally {
      downloadRuntime.refreshBookDownloadProgress();
      this.submittingDownloads = false;
    }
  }

  @Builder
  private rowDownloadGlyph(label: string) {
    if (label.startsWith('下载中 ')) {
      Text(label.substring(4)).fontSize(12).fontColor(this.themeSubtext)
    } else if (label === '等待下载') {
      LoadingProgress().width(20).height(20).color(this.themeSubtext)
    } else {
      SymbolGlyph(label === '已下载' ? $r('sys.symbol.checkmark_circle_fill') :
        label === '重试下载' ? $r('sys.symbol.exclamationmark_circle') : $r('sys.symbol.arrow_down_to_line'))
        .fontSize(22).fontColor([this.themeSubtext])
    }
  }

  private confirmRowDownloadDelete(item: UpdateItem): void {
    askPageDialog(this.getUIContext(), {
      title: '删除下载？',
      message: item.chapterName,
      buttons: [{ text: '取消', color: this.themeSubtext }, { text: '删除', color: this.themePrimary }]
    }).then((result) => {
      if (result.index === 1) this.deleteSelectedOffline([item]);
    }).catch(() => {});
  }

  private async prioritizeRowDownload(task: DownloadTask): Promise<void> {
    try {
      await downloadRuntime.prioritizeChapter(task);
    } catch (_) {
      this.downloadNotice = '无法优先下载章节';
    }
  }

  @Builder
  private rowDownloadAction(item: UpdateItem, task: DownloadTask | undefined, label: string) {
    if (label === '已下载' || label === '等待下载' || label.startsWith('下载中')) {
      Button() {
        this.rowDownloadGlyph(label)
      }.width(48).height(48).buttonStyle(ButtonStyleMode.TEXTUAL)
        .accessibilityText(`${label}，${item.chapterName}`)
        .enabled(!this.savingRead && !this.submittingDownloads)
        .bindMenu(label === '已下载' ? [{ value: '删除下载', action: () => this.confirmRowDownloadDelete(item) }]
          : [{ value: '立即下载', action: () => { if (task) this.prioritizeRowDownload(task); } },
            { value: '取消下载', action: () => { if (task) this.changeRowDownload(task, true); } }])
        .gesture(LongPressGesture().onAction(() => {
          if (label === '已下载') this.confirmRowDownloadDelete(item);
          else if (task) this.changeRowDownload(task, true);
        }))
    } else {
      Button() {
        this.rowDownloadGlyph(label)
      }.width(48).height(48).buttonStyle(ButtonStyleMode.TEXTUAL)
        .accessibilityText(`${label}，${item.chapterName}`)
        .enabled(this.filterReady && !this.savingRead && !this.submittingDownloads && !this.refreshingUpdates && !this.savingFilter)
        .onClick(() => {
          if (task) this.changeRowDownload(task, false);
          else this.downloadUpdates([item]);
        })
        .gesture(LongPressGesture().onAction(() => {
          if (task) this.changeRowDownload(task, false);
          else this.downloadUpdates([item], true);
        }))
    }
  }

  private async downloadUpdates(visible: UpdateItem[], prioritize: boolean = false): Promise<void> {
    if (!this.filterReady || this.savingFilter || this.refreshingUpdates || this.submittingDownloads) return;
    if (visible.length === 0) return;
    this.submittingDownloads = true;
    this.downloadNotice = '';
    let submitted = 0;
    let failed = 0;
    try {
      const tasks = await this.repository.listDownloadTasks();
      const existing = new Set(tasks.filter((task: DownloadTask) => task.state !== 'cancelled').map((task: DownloadTask) => task.chapterId));
      const chapters = new Map<string, ChapterSummary>();
      const mangaIds = new Set(visible.map((item: UpdateItem) => item.mangaId));
      for (const id of mangaIds) {
        for (const chapter of await this.repository.listChapters(id)) chapters.set(chapter.id, chapter);
      }
      for (const item of visible) {
        const chapter = chapters.get(item.chapterId);
        if (!chapter || chapter.downloaded || existing.has(chapter.id)) continue;
        try {
          await downloadRuntime.enqueueChapter(item.mangaTitle, chapter, prioritize ? 'prioritize' : 'manual');
          submitted++;
        } catch (_) {
          failed++;
        }
      }
      this.downloadNotice = `提交 ${submitted} 章，跳过 ${visible.length - submitted - failed} 章，失败 ${failed} 章`;
    } catch (_) {
      this.downloadNotice = '无法读取章节或下载队列';
    } finally {
      downloadRuntime.refreshBookDownloadProgress();
      this.submittingDownloads = false;
    }
  }

  private filterUpdates(): void {
    const value = this.query.trim().toLowerCase();
    this.filteredUpdates = value ? this.updates.filter((item: UpdateItem): boolean =>
      item.mangaTitle.toLowerCase().includes(value) || item.chapterName.toLowerCase().includes(value)) : this.updates;
    if (this.selectedChapterIds.length === 0) return;
    const visibleIds = new Set(this.filteredUpdates.map((item: UpdateItem) => item.chapterId));
    this.selectedChapterIds = this.selectedChapterIds.filter((id: string): boolean => visibleIds.has(id));
  }

  private toggleSelection(): void {
    if (this.savingRead) return;
    this.selecting = !this.selecting;
    this.selectedChapterIds = [];
    this.readError = '';
  }

  private async loadCalendar(): Promise<void> {
    if (this.calendarLoading) return;
    this.calendarFirstWeekday = i18n.System.getFirstDayOfWeek() % 7;
    this.calendarOpen = true;
    this.calendarLoading = true;
    this.calendarError = '';
    try {
      const context = this.getUIContext().getHostContext();
      if (!context) throw new Error('日历设置不可用');
      const store = await preferences.getPreferences(context, { name: 'upcoming' });
      this.calendarDatePreferences = await readAppDatePreferences(context).catch(() => new AppDatePreferences());
      const categories = await this.repository.listCategories();
      const uncategorized: LibraryCategory = { id: '0', name: '未归类', sortOrder: 0, backupOrder: '0', flags: '0' };
      this.calendarCategories = [uncategorized].concat(categories);
      const valid = new Set(this.calendarCategories.map((category: LibraryCategory): string => category.id));
      this.includedCategories = (await store.get('pref_filter_upcoming_included_categories', []) as string[])
        .filter((id: string): boolean => valid.has(id));
      this.excludedCategories = (await store.get('pref_filter_upcoming_excluded_categories', []) as string[])
        .filter((id: string): boolean => valid.has(id));
      this.upcomingUpdates = await listUpcomingUpdates(this.repository);
    } catch (_) {
      this.calendarError = '加载预计更新失败';
    } finally {
      this.calendarLoading = false;
    }
  }

  private async cycleCalendarCategory(id: string): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || this.savingCalendarFilter) return;
    const included = this.includedCategories.includes(id);
    const excluded = this.excludedCategories.includes(id);
    const nextIncluded = included || excluded
      ? this.includedCategories.filter((categoryId: string) => categoryId !== id)
      : this.includedCategories.concat(id);
    const nextExcluded = included && !excluded ? this.excludedCategories.concat(id)
      : included ? this.excludedCategories : this.excludedCategories.filter((categoryId: string) => categoryId !== id);
    this.savingCalendarFilter = true;
    this.calendarError = '';
    try {
      const store = await preferences.getPreferences(context, { name: 'upcoming' });
      await store.put('pref_filter_upcoming_included_categories', nextIncluded);
      await store.put('pref_filter_upcoming_excluded_categories', nextExcluded);
      await store.flush();
      this.includedCategories = nextIncluded;
      this.excludedCategories = nextExcluded;
    } catch (_) {
      this.calendarError = '保存日历筛选失败';
    } finally {
      this.savingCalendarFilter = false;
    }
  }

  private filteredUpcoming(): UpcomingUpdate[] {
    return this.upcomingUpdates.filter((item: UpcomingUpdate): boolean => {
      const ids = item.categoryIds.length > 0 ? item.categoryIds : ['0'];
      return (this.includedCategories.length === 0 || ids.some((id: string): boolean => this.includedCategories.includes(id))) &&
        !ids.some((id: string): boolean => this.excludedCategories.includes(id));
    });
  }

  private readonly upcomingScroller: Scroller = new Scroller();

  private upcomingGroups(): UpcomingDateGroup[] {
    const groups: UpcomingDateGroup[] = [];
    for (const item of this.filteredUpcoming()) {
      const date = new Date(item.nextUpdateAt);
      const last = groups[groups.length - 1];
      if (last && last.date.toDateString() === date.toDateString()) {
        last.items.push(item);
      } else {
        groups.push({ date: date, items: [item] });
      }
    }
    return groups;
  }

  private selectCalendarDate(date: Date): void {
    this.calendarDate = date;
    const index = this.upcomingGroups().findIndex((group: UpcomingDateGroup) =>
      group.date.toDateString() === date.toDateString());
    if (index >= 0) this.upcomingScroller.scrollToIndex(index + (this.calendarWide ? 0 : 1), true, ScrollAlign.START);
  }

  private handleBack(): boolean {
    if (this.calendarOpen && this.calendarFilters) {
      this.calendarFilters = false;
      return true;
    }
    if (this.calendarOpen) {
      this.calendarOpen = false;
      this.calendarGuideError = '';
      return true;
    }
    if (this.cancelSelection()) return true;
    if (this.filtersOpen) {
      this.filtersOpen = false;
      return true;
    }
    return false;
  }

  private cancelSelection(): boolean {
    if (!this.selecting) return false;
    this.toggleSelection();
    return true;
  }

  private toggleChapterSelection(chapterId: string, fromLongPress: boolean = false): void {
    if (this.savingRead || this.refreshingUpdates || this.savingFilter) return;
    if (this.selectedChapterIds.includes(chapterId)) {
      this.selectedChapterIds = this.selectedChapterIds.filter((id: string): boolean => id !== chapterId);
      this.selecting = this.selectedChapterIds.length > 0;
      return;
    }
    const selected = new Set<string>(this.selectedChapterIds);
    if (fromLongPress && selected.size > 0) {
      const items = this.filteredUpdates;
      const index = items.findIndex((item: UpdateItem): boolean => item.chapterId === chapterId);
      const first = items.findIndex((item: UpdateItem): boolean => selected.has(item.chapterId));
      let last = first;
      for (let i = first + 1; i < items.length; i++) {
        if (selected.has(items[i].chapterId)) last = i;
      }
      if (first >= 0 && index >= 0 && (index < first || index > last)) {
        const start = index < first ? index : last + 1;
        const end = index < first ? first : index + 1;
        for (let i = start; i < end; i++) selected.add(items[i].chapterId);
      }
    }
    selected.add(chapterId);
    this.selectedChapterIds = Array.from(selected);
  }

  private selectedUpdates(): UpdateItem[] {
    return this.filteredUpdates.filter((item: UpdateItem): boolean => this.selectedChapterIds.includes(item.chapterId));
  }

  private async bookmarkSelected(items: UpdateItem[], bookmark: boolean): Promise<void> {
    if (this.savingRead || items.length === 0) return;
    this.savingRead = true;
    this.readError = '';
    try {
      await this.repository.runInTransaction(async (writer: LibraryRepository) => {
        for (const item of items) await writer.markChapterBookmarked(item.chapterId, bookmark);
      });
      this.selectedChapterIds = [];
      this.selecting = false;
      await this.refresh();
    } catch (_) {
      this.readError = '更新书签失败，请重试';
    } finally {
      this.savingRead = false;
    }
  }

  private async markSelectedUnread(items: UpdateItem[]): Promise<void> {
    if (this.savingRead || items.length === 0) return;
    this.savingRead = true;
    this.readError = '';
    try {
      await libraryRuntime.markChaptersUnread(items);
      this.selectedChapterIds = [];
      this.selecting = false;
      await this.refresh();
    } catch (_) {
      this.readError = '更新未读状态失败，请重试';
    } finally {
      this.savingRead = false;
    }
  }

  private async deleteSelectedOffline(items: UpdateItem[]): Promise<void> {
    if (this.savingRead || this.submittingDownloads || items.length === 0) return;
    this.savingRead = true;
    this.downloadNotice = '';
    let removed: number = 0;
    let failed: number = 0;
    try {
      const mangaIds = new Set(items.map((item: UpdateItem): string => item.mangaId));
      const selectedIds = new Set(items.map((item: UpdateItem): string => item.chapterId));
      for (const mangaId of mangaIds) {
        for (const chapter of await this.repository.listChapters(mangaId)) {
          if (!chapter.downloaded || !selectedIds.has(chapter.id)) continue;
          try {
            const result = await downloadRuntime.deleteOfflineChapter(chapter);
            if (result === 'removed') removed++;
            else failed++;
          } catch (_) {
            failed++;
          }
        }
      }
      this.downloadNotice = `删除 ${removed} 章，失败 ${failed} 章`;
      if (failed === 0) {
        this.selectedChapterIds = [];
        this.selecting = false;
      }
      await this.refresh();
      downloadRuntime.refreshBookDownloadProgress();
    } catch (_) {
      this.downloadNotice = '无法删除所选章节的离线副本';
    } finally {
      this.savingRead = false;
    }
  }

  private confirmDeleteSelected(items: UpdateItem[]): void {
    showPageAlert(this.getUIContext(), {
      title: '删除离线副本',
      message: '删除所选章节中已下载的页面？',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '删除', action: () => { this.deleteSelectedOffline(items); } }
    });
  }

  private async markRead(chapterIds: string[]): Promise<void> {
    if (!this.filterReady || this.savingFilter || this.refreshingUpdates || this.savingRead || chapterIds.length === 0) return;
    const selected = new Set(chapterIds);
    const marked = this.filteredUpdates.filter((item: UpdateItem): boolean => !item.read && selected.has(item.chapterId));
    const unread = marked.map((item: UpdateItem): string => item.chapterId);
    this.savingRead = true;
    this.readError = '';
    try {
      await this.repository.runInTransaction(async (writer: LibraryRepository) => {
        for (const id of unread) await writer.markChapterRead(id, true);
      });
      syncMarkedReadFromPage(this.getUIContext(), marked.map((item: UpdateItem): string => item.mangaId), unread);
      await downloadRuntime.removeReadDownloads(unread, true);
      this.selecting = false;
      this.selectedChapterIds = [];
      await this.refresh();
    } catch (_) {
      this.readError = '更新已读状态失败，请重试';
    } finally {
      this.savingRead = false;
    }
  }

  /** Mihon's library update: pull the latest chapter list of every library manga from its own source. */
  private checkNow(): void {
    if (this.checking) return;
    this.checking = true;
    this.checkError = '';
    this.progressText = '正在准备来源…';
    this.outcomes = [];
    libraryRuntime.waitUntilReady().then(() => sourceRuntime.waitUntilReady()).then(() => {
      const repository = libraryRuntime.getRepository();
      this.progressText = '正在检查书架…';
      return runManualUpdateCheck(repository, async () => (await createLibraryUpdater(repository)).check((progress) => {
        this.progressText = `正在更新 ${progress.done}/${progress.total}：${progress.currentTitle}`;
      }), Date.now());
    }).then((result) => {
      this.outcomes = result.outcomes;
      this.checking = false;
      this.progressText = result.outcomes.length === 0 ? result.summary : '';
      this.checkError = result.outcomes.length > 0 ? (result.recordError ?? '') : '';
      this.refresh();
    }).catch((error: Error) => {
      this.checking = false;
      this.progressText = '';
      this.checkError = error.message ? `检查更新失败：${error.message}` : '检查更新失败';
    });
  }

  private summary(): string {
    let added: number = 0;
    let failed: number = 0;
    for (const item of this.outcomes) {
      if (item.error.length > 0) failed++;
      else added += item.newChapters;
    }
    if (failed === this.outcomes.length) return `检查失败：${failed} 部均未成功`;
    return failed > 0 ? `更新完成：新增 ${added} 章，${failed} 部检查失败` : `更新完成：新增 ${added} 章`;
  }

  private failures(): LibraryUpdateOutcome[] {
    return this.outcomes.filter((item: LibraryUpdateOutcome): boolean => item.error.length > 0);
  }

  private calendarGuideDialogId: number = -1;

  @Builder
  private calendarGuideDialog() {
    Column({ space: 12 }) {
      Text('预计更新日历说明').fontSize(20).fontWeight(FontWeight.Medium).fontColor(this.themeText).width('100%')
      Text('「即将推出」根据作品历史章节的更新间隔自动推算下一次可能更新的时间。\n\n' +
        '• 仅对已启用「预测下次更新时间」的作品生效\n' +
        '• 若作品暂无足够的更新间隔记录，将不会出现在日历中\n' +
        '• 你可以在右上角筛选器按分类包含或排除预计条目')
        .fontSize(14).lineHeight(22).fontColor(this.themeSubtext).width('100%').textAlign(TextAlign.Start)
      Row() {
        Button('知道了', { type: ButtonType.Normal })
          .backgroundColor(Color.Transparent).fontColor(this.themePrimary)
          .onClick(() => {
            if (this.calendarGuideDialogId >= 0) {
              this.getUIContext().getPromptAction().closeCustomDialog(this.calendarGuideDialogId);
              this.calendarGuideDialogId = -1;
            }
          })
      }.width('100%').justifyContent(FlexAlign.End)
    }.alignItems(HorizontalAlign.Start).padding(24)
    .width('90%').constraintSize({ maxWidth: 420 }).borderRadius(28).backgroundColor(this.themeBg)
  }

  private openCalendarGuide(): void {
    if (this.calendarFilters || hasPageDialog()) return;
    this.calendarGuideError = '';
    openPageDialog(this.getUIContext(), {
      backgroundColor: Color.Transparent, backgroundBlurStyle: BlurStyle.NONE,
      shadow: { radius: 0, offsetX: 0, offsetY: 0, color: Color.Transparent }, cornerRadius: 0,
      builder: () => { this.calendarGuideDialog(); },
      onDidDisappear: () => { this.calendarGuideDialogId = -1; }
    }).then((id: number) => { this.calendarGuideDialogId = id; }).catch(() => {});
  }

  private upcomingDateLabel(date: Date): string {
    const days = (localCalendarDay(date) - this.systemTimeDisplay.today) / 86400000;
    if (this.calendarDatePreferences.relative) {
      if (days === 0) return '今天';
      if (days > 0 && days <= 7) return `${days} 天后`;
      if (days < 0 && days > -7) return `${-days} 天前`;
    }
    return formatAppDate(date, this.calendarDatePreferences.format, this.systemTimeDisplay);
  }

  private calendarWeekdays(): string[] {
    const weekdays = ['日', '一', '二', '三', '四', '五', '六'];
    return weekdays.slice(this.calendarFirstWeekday).concat(weekdays.slice(0, this.calendarFirstWeekday));
  }

  private calendarWeeks(): number[][] {
    const year = this.calendarDate.getFullYear();
    const month = this.calendarDate.getMonth();
    const offset = (new Date(year, month, 1).getDay() + 7 - this.calendarFirstWeekday) % 7;
    const lastDay = new Date(year, month + 1, 0).getDate();
    const weeks: number[][] = [];
    for (let start = 1 - offset; start <= lastDay; start += 7) {
      weeks.push([start, start + 1, start + 2, start + 3, start + 4, start + 5, start + 6]);
    }
    return weeks;
  }

  private changeCalendarMonth(offset: number): void {
    this.calendarDate = new Date(this.calendarDate.getFullYear(), this.calendarDate.getMonth() + offset, 1);
  }

  private calendarDay(day: number): Date {
    return new Date(this.calendarDate.getFullYear(), this.calendarDate.getMonth(), day);
  }

  private calendarDayCount(day: number): number {
    const date = this.calendarDay(day);
    return this.upcomingGroups().find((group: UpcomingDateGroup) =>
      group.date.toDateString() === date.toDateString())?.items.length ?? 0;
  }

  @Builder
  private upcomingMonth() {
    Column() {
      Row() {
        Text(`${this.calendarDate.getFullYear()} 年 ${this.calendarDate.getMonth() + 1} 月`)
          .fontSize(16).fontWeight(FontWeight.Medium).layoutWeight(1)
        Button('‹').width(44).height(44).buttonStyle(ButtonStyleMode.TEXTUAL)
          .accessibilityText('上个月').onClick(() => this.changeCalendarMonth(-1))
        Button('›').width(44).height(44).buttonStyle(ButtonStyleMode.TEXTUAL)
          .accessibilityText('下个月').onClick(() => this.changeCalendarMonth(1))
      }.width('100%')
      Row() {
        ForEach(this.calendarWeekdays(), (day: string) => {
          Text(day).textAlign(TextAlign.Center).fontSize(14).layoutWeight(1)
        }, (day: string) => day)
      }.width('100%').height(28)
      ForEach(this.calendarWeeks(), (week: number[]) => {
        Row() {
          ForEach(week, (day: number) => {
            if (day > 0 && day <= new Date(this.calendarDate.getFullYear(), this.calendarDate.getMonth() + 1, 0).getDate()) {
              Stack() {
                Button({ type: ButtonType.Circle }) {
                  Stack({ alignContent: Alignment.Center }) {
                    if (localCalendarDay(this.calendarDay(day)) === this.systemTimeDisplay.today) {
                      Circle().width(34).height(34).fill(Color.Transparent).stroke(this.themeText).strokeWidth(1)
                        .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
                    }
                    Text(String(day)).fontSize(16).fontWeight(FontWeight.Medium)
                      .fontColor(localCalendarDay(this.calendarDay(day)) < this.systemTimeDisplay.today ? this.themeSubtext : this.themeText)
                    if (this.calendarDayCount(day) > 0) {
                      Column() {
                        Row({ space: 2 }) {
                          ForEach([1, 2, 3], (dot: number) => {
                            if (dot <= this.calendarDayCount(day)) {
                              Circle().width(3).height(3).fill(this.themePrimary)
                            }
                          }, (dot: number) => String(dot))
                        }
                      }.width('100%').height('100%').padding({ bottom: 4 }).justifyContent(FlexAlign.End)
                        .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
                    }
                  }.width('100%').height('100%')
                }.width(36).height(36).borderRadius(18).padding(0).buttonStyle(ButtonStyleMode.TEXTUAL)
                  .accessibilityText(`${day} 日，${this.calendarDayCount(day)} 部预计更新`)
                  .onClick(() => this.selectCalendarDate(this.calendarDay(day)))
              }.layoutWeight(1).height(36)
            } else {
              Blank().layoutWeight(1)
            }
          }, (day: number) => `${this.calendarDate.getMonth()}:${day}:${this.systemTimeDisplay.today}:${this.calendarDayCount(day)}`)
        }.width('100%')
      }, (week: number[]) => `${this.calendarDate.getFullYear()}:${this.calendarDate.getMonth()}:${week[0]}`)
    }.width('100%').constraintSize({ maxWidth: 360 }).padding({ left: 12, right: 12, bottom: 8 })
  }

  @Builder
  private upcomingDateHeading(group: UpcomingDateGroup) {
    Row({ space: 8 }) {
      Text(this.upcomingDateLabel(group.date)).fontSize(14).fontWeight(FontWeight.Medium)
      Text(String(group.items.length)).fontSize(12).fontColor(this.themeOnPrimary)
        .backgroundColor(this.themePrimary).borderRadius(10).padding({ left: 6, right: 6 })
    }.width('100%').padding(8)
  }

  @Builder
  private calendarFilterSheet() {
    List({ space: 8 }) {
      ListItem() {
        Column({ space: 8 }) {
          Text('排除优先。作品同时属于包含和排除的分类时会隐藏。')
            .fontSize(13).fontColor(this.themeSubtext).width('100%')
          Divider()
        }.width('100%')
      }
      ForEach(this.calendarCategories, (category: LibraryCategory) => {
        ListItem() {
          Row({ space: 8 }) {
            Text(category.name).layoutWeight(1).fontSize(14)
            Text(this.includedCategories.includes(category.id) ? '已包含' :
              this.excludedCategories.includes(category.id) ? '已排除' : '不限')
              .fontSize(13).fontColor(this.themePrimary)
          }
          .width('100%').height(48)
          .enabled(!this.savingCalendarFilter)
          .onClick(() => { this.cycleCalendarCategory(category.id); })
        }
      }, (category: LibraryCategory) => `${category.id}:${this.includedCategories.includes(category.id)}:${this.excludedCategories.includes(category.id)}`)
    }
    .width('100%')
    .padding(16)
    .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
  }

  build() {
    Column() {
      if (this.calendarOpen) {
        Column() {
          Row() {
            Button() {
              SymbolGlyph($r('sys.symbol.arrow_left')).fontSize(24).fontColor([this.themeText])
            }
            .width(48).height(48).buttonStyle(ButtonStyleMode.TEXTUAL)
            .accessibilityText('返回').onClick(() => { this.handleBack(); })
            Text('即将推出').fontSize(20).fontWeight(FontWeight.Medium).maxLines(1).layoutWeight(1)
            Button() {
              Shape() {
                Path().commands('M 3 6 H 21 V 8 H 3 Z M 6 11 H 18 V 13 H 6 Z M 10 16 H 14 V 18 H 10 Z')
                  .fill(this.includedCategories.length + this.excludedCategories.length > 0 ? this.themePrimary : this.themeSubtext).strokeWidth(0)
              }
              .viewPort({ x: 0, y: 0, width: '24px', height: '24px' })
              .width(24).height(24)
            }
              .width(48).height(48).buttonStyle(ButtonStyleMode.TEXTUAL)
              .accessibilityText(this.calendarFilters ? '完成筛选' : '分类筛选')
              .enabled(!this.calendarLoading)
              .onClick(() => { if (!hasPageDialog()) this.calendarFilters = true; })
              .bindSheet($$this.calendarFilters, this.calendarFilterSheet(), pageSheetOptions({
                height: SheetSize.FIT_CONTENT, title: { title: '分类' }, backgroundColor: this.themeBg
              }, 'calendarFilters', () => { this.calendarFilters = false; }))
            Button() {
              SymbolGlyph($r('sys.symbol.questionmark_circle')).fontSize(22).fontColor([this.themeSubtext])
            }
            .width(48).height(48).buttonStyle(ButtonStyleMode.TEXTUAL)
            .accessibilityText('日历指南').onClick(() => { this.openCalendarGuide(); })
          }
          .width('100%').height(56).padding({ left: 8, right: 8 })
          if (this.calendarGuideError.length > 0) {
            Text(this.calendarGuideError).fontSize(13).fontColor(this.themeError)
          }
          if (this.calendarError.length > 0) {
            Text(this.calendarError).fontSize(13).fontColor(this.themeError)
            Button('重试').fontSize(12).onClick(() => { this.loadCalendar(); })
          }
          if (this.calendarLoading) {
            Column({ space: 8 }) {
              LoadingProgress().width(32).height(32)
              Text('正在加载预计更新…').fontSize(14)
            }
            .width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
          } else {
            Row() {
              if (this.calendarWide) {
                Column() {
                  this.upcomingMonth()
                }.width('42%').height('100%')
              }
              List({ space: 8, scroller: this.upcomingScroller }) {
                if (!this.calendarWide) {
                  ListItem() {
                    Column() {
                      this.upcomingMonth()
                    }.width('100%')
                  }
                }
                if (this.filteredUpcoming().length === 0) {
                  ListItem() {
                    Text('暂无预计更新').fontSize(16).fontColor(this.themeSubtext)
                      .width('100%').textAlign(TextAlign.Center)
                  }
                }
                ForEach(this.upcomingGroups(), (group: UpcomingDateGroup) => {
                  ListItemGroup({ header: this.upcomingDateHeading(group) }) {
                    ForEach(group.items, (item: UpcomingUpdate) => {
                      ListItem() {
                        Row({ space: 16 }) {
                          Stack() {
                            Text(item.title.substring(0, 1)).fontColor(this.themeSubtext)
                            if (isManwaCoverUri(item.coverUri)) {
                              ManwaCoverImage({ uri: item.coverUri ?? '', coverWidth: 56, coverHeight: 80,
                                fallback: item.title.substring(0, 1) })
                            } else if (item.coverUri) {
                              Image(item.coverUri).width('100%').height('100%').objectFit(ImageFit.Cover)
                            }
                          }.width(56).height(80).backgroundColor(this.themeCardBg).borderRadius(4).clip(true)
                          Text(item.title).fontSize(14).fontWeight(FontWeight.Medium).layoutWeight(1)
                            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
                        }
                        .width('100%').height(96).padding({ left: 16, right: 16 })
                        .onClick(() => this.onOpenManga(item.mangaId))
                      }
                    }, (item: UpcomingUpdate) => item.mangaId)
                  }
                }, (group: UpcomingDateGroup) => group.date.toDateString() + ':' +
                  group.items.map((item: UpcomingUpdate) => item.mangaId + ':' + item.title).join(','))
              }.layoutWeight(1).height('100%').padding(8)
                .contentEndOffset(this.selecting && this.selectedChapterIds.length > 0 ? 0 : this.bottomSpacing)
                .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
            }
            .width('100%').layoutWeight(1)
          }
        }.width('100%').layoutWeight(1).backgroundColor(this.themeBg).transition(pageMotion())
      } else {
        Row() {
          if (this.selecting || !this.homeTab) {
            Button() {
              SymbolGlyph(this.selecting ? $r('sys.symbol.xmark') : $r('sys.symbol.arrow_left'))
                .fontSize(22).fontColor([this.themeSubtext])
            }.width(48).height(48).buttonStyle(ButtonStyleMode.TEXTUAL)
              .accessibilityText(this.selecting ? '取消多选' : '返回')
              .onClick(() => { if (!this.handleBack()) this.open = false; })
          }
          Text(this.selecting ? `已选 ${this.selectedChapterIds.length}` : '最近更新')
            .fontSize(20).fontWeight(FontWeight.Medium).fontColor(this.themeText).maxLines(1).layoutWeight(1)
          if (this.selecting) {
            Button() {
              Shape() {
                Path().commands('M3 3H21V5H3Z M3 19H21V21H3Z M3 5H5V19H3Z M19 5H21V19H19Z M7 7H17V17H7Z').fill(this.themeSubtext).strokeWidth(0)
              }.viewPort({ x: 0, y: 0, width: '24px', height: '24px' }).width(24).height(24)
            }.width(48).height(48).buttonStyle(ButtonStyleMode.TEXTUAL)
              .accessibilityText('全选').enabled(!this.savingRead)
              .onClick(() => { this.selectedChapterIds = this.filteredUpdates.map((item: UpdateItem): string => item.chapterId); })
            Button() {
              Shape() {
                Path().commands('M3 3H15V5H3Z M3 5H5V15H3Z M6 13H15V15H6Z M13 6H15V13H13Z M9 9H11V19H21V21H9Z M19 9H21V19H19Z M11 9H19V11H11Z').fill(this.themeSubtext).strokeWidth(0)
              }.viewPort({ x: 0, y: 0, width: '24px', height: '24px' }).width(24).height(24)
            }.width(48).height(48).buttonStyle(ButtonStyleMode.TEXTUAL)
              .accessibilityText('反选').enabled(!this.savingRead)
              .onClick(() => {
                this.selectedChapterIds = this.filteredUpdates.map((item: UpdateItem): string => item.chapterId)
                  .filter((id: string): boolean => !this.selectedChapterIds.includes(id));
                this.selecting = this.selectedChapterIds.length > 0;
              })
          } else {
            Button() {
              Shape() {
                Path().commands('M 3 6 H 21 V 8 H 3 Z M 6 11 H 18 V 13 H 6 Z M 10 16 H 14 V 18 H 10 Z')
                  .fill(this.hideExcludedScanlators ? this.themePrimary : this.themeSubtext).strokeWidth(0)
              }
              .viewPort({ x: 0, y: 0, width: '24px', height: '24px' })
              .width(24).height(24)
            }
            .width(48).height(48).buttonStyle(ButtonStyleMode.TEXTUAL)
            .accessibilityText(this.filtersOpen ? '完成筛选' : '筛选')
            .onClick(() => { this.filtersOpen = !this.filtersOpen; })
            Button() {
              SymbolGlyph($r('sys.symbol.calendar')).fontSize(22).fontColor([this.themeSubtext])
            }
            .width(48).height(48).buttonStyle(ButtonStyleMode.TEXTUAL)
            .accessibilityText('显示即将推出的更新')
            .onClick(() => { this.loadCalendar(); })
            Button() {
              SymbolGlyph($r('sys.symbol.arrow_clockwise')).fontSize(22).fontColor([this.themeSubtext])
            }
            .width(48).height(48).buttonStyle(ButtonStyleMode.TEXTUAL)
            .accessibilityText(this.checking ? '更新中…' : '更新书架')
            .enabled(!this.checking).onClick(() => this.checkNow())
          }
        }
        .width('100%')
        .height(56)
        .padding({ left: 8, right: 8 })

        if (this.checking) {
          Row() {
            LoadingProgress().width(18).height(18)
            Text(this.progressText).fontSize(13).fontColor(this.themeSubtext).margin({ left: 8 })
          }
          .width('calc(100% - 32vp)')
          .padding({ top: 10, bottom: 4 })
        } else if (this.outcomes.length > 0) {
          Text(this.summary())
            .fontSize(13)
            .fontColor(this.failures().length === this.outcomes.length ? this.themeError : this.themeSuccess)
            .width('calc(100% - 32vp)')
            .padding({ top: 10, bottom: 4 })
          ForEach(this.failures(), (item: LibraryUpdateOutcome) => {
            Text(`${item.title}：${item.error}`)
              .fontSize(12)
              .fontColor(this.themeError)
              .width('calc(100% - 32vp)')
              .padding(8)
              .backgroundColor(this.themeCardBg)
              .borderRadius(8)
              .margin({ bottom: 6 })
          }, (item: LibraryUpdateOutcome) => item.mangaId)
        } else if (this.progressText.length > 0) {
          Text(this.progressText).fontSize(13).fontColor(this.themeSubtext).width('calc(100% - 32vp)')
        }

        if (!this.checking && this.checkError.length > 0) {
          Text(this.checkError).fontSize(13).fontColor(this.themeError).width('calc(100% - 32vp)')
            .padding({ top: 10, bottom: 4 })
        }

        if (this.filtersOpen && !this.selecting) {
          Column({ space: 4 }) {
            TextInput({ placeholder: '搜索漫画或章节', text: this.query })
              .onFocus(() => this.searchKeyboard.resize(this.getUIContext()))
              .onBlur(() => this.searchKeyboard.restore())
              .onDisAppear(() => this.searchKeyboard.restore())
              .width('100%').height(44).enabled(!this.savingRead).enterKeyType(EnterKeyType.Search)
              .onSubmit(() => this.getUIContext().getFocusController().clearFocus())
              .onChange((value: string) => {
                this.query = value;
                this.filterUpdates();
              })
            Row() {
              Text('隐藏已排除的扫描组').fontSize(13).layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.hideExcludedScanlators })
                .accessibilityText('隐藏已排除的扫描组')
                .enabled(this.filterReady && !this.savingFilter && !this.savingRead)
                .onChange((hidden: boolean) => this.setHideExcludedScanlators(hidden))
            }
            .width('100%')
            Row() {
              Button('多选').fontSize(12).fontColor(this.themePrimary).buttonStyle(ButtonStyleMode.TEXTUAL)
                .enabled(!this.savingRead && this.filteredUpdates.length > 0)
                .onClick(() => this.toggleSelection())
              Button(this.query.trim() ? '筛选结果已读' : '全部已读').fontSize(12).fontColor(this.themePrimary).buttonStyle(ButtonStyleMode.TEXTUAL)
                .enabled(this.filterReady && !this.savingFilter && !this.refreshingUpdates && !this.savingRead &&
                  this.filteredUpdates.some((item: UpdateItem): boolean => !item.read))
                .onClick(() => { this.markRead(this.filteredUpdates.map((item: UpdateItem) => item.chapterId)); })
              Button(this.submittingDownloads ? '正在提交下载…' : '下载筛选结果')
                .fontSize(12).fontColor(this.themePrimary).buttonStyle(ButtonStyleMode.TEXTUAL)
                .enabled(this.filterReady && !this.savingFilter && !this.refreshingUpdates &&
                  !this.submittingDownloads && !this.savingRead && this.filteredUpdates.length > 0)
                .onClick(() => { this.downloadUpdates(this.filteredUpdates); })
            }
          }
          .width('100%').padding({ left: 16, right: 16, top: 8, bottom: 8 })
          .transition(searchMotion())
        }

        if (this.readError.length > 0) {
          Text(this.readError).fontSize(13).fontColor(this.themeError).width('calc(100% - 32vp)')
        }

        if (this.downloadNotice.length > 0) {
          Text(this.downloadNotice).fontSize(13).width('calc(100% - 32vp)').margin({ bottom: 6 })
        }

        if (this.loadError.length > 0 && this.updates.length > 0) {
          Text(this.loadError).fontSize(13).fontColor(this.themeError).width('calc(100% - 32vp)')
        }

        if (this.filterError.length > 0) {
          Text(this.filterError).fontSize(13).fontColor(this.themeError).width('calc(100% - 32vp)')
        }

        if (this.initialLoading || (this.refreshingUpdates && this.updates.length === 0)) {
          Column() {
            LoadingProgress().width(24).height(24)
            Text('正在加载更新…').fontSize(14).fontColor(this.themeSubtext).margin({ top: 8 })
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else if (this.loadError.length > 0 && this.updates.length === 0) {
          Column() {
            Text(this.loadError).fontSize(20)
            Button('重试').fontSize(13).margin({ top: 12 }).onClick(() => { this.refresh(); })
          }
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          Refresh({ refreshing: this.pullRefreshing }) {
            if (this.filteredUpdates.length === 0) {
              Scroll() {
                Column() {
                  if (this.lastCheckAt > 0) {
                    Text(`上次检查更新：${appTimeFormatter(this.systemTimeDisplay, true).format(this.lastCheckAt)}`)
                      .fontSize(12).fontColor(this.themeSubtext).width('100%')
                      .padding({ left: 16, right: 16, top: 12, bottom: 12 })
                  }
                  Column() {
                    EmptyStateFace({ visit: this.emptyFaceVisit })
                    Text(this.query.trim().length > 0 || this.hideExcludedScanlators ? '没有匹配的更新' : '最近没有更新')
                      .fontSize(14).fontColor(this.themeSubtext).textAlign(TextAlign.Center).margin({ top: 8 })
                  }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
                }.width('100%').height('100%')
              }.width('100%').height('100%').scrollBar(BarState.Off)
                .contentEndOffset(this.selecting && this.selectedChapterIds.length > 0 ? 0 : this.bottomSpacing)
                .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
            } else {
              List() {
                if (this.lastCheckAt > 0) {
                  ListItem() {
                    Text(`上次检查更新：${appTimeFormatter(this.systemTimeDisplay, true).format(this.lastCheckAt)}`)
                      .fontSize(12).fontColor(this.themeSubtext).padding({ left: 16, right: 16, top: 12, bottom: 12 })
                  }
                }
                ForEach(this.filteredUpdates, (item: UpdateItem, index: number) => {
                  if (this.showDateHeading(item, index)) {
                    ListItem() {
                      Text(this.dateHeading(Number(item.dateFetch ?? 0))).fontSize(13).fontColor(this.themeSubtext)
                        .padding({ left: 16, right: 16, top: 10, bottom: 6 })
                    }
                  }
                  ListItem() {
                    Row({ space: 12 }) {
                      Stack() {
                        if (isManwaCoverUri(item.coverUri)) {
                          ManwaCoverImage({ uri: item.coverUri ?? '', coverWidth: 44, coverHeight: 44,
                            fallback: item.mangaTitle.substring(0, 1) })
                        } else if (item.coverUri) {
                          Image(item.coverUri).width('100%').height('100%').objectFit(ImageFit.Cover)
                        } else {
                          Text(item.mangaTitle.substring(0, 1)).fontColor(this.themeSubtext)
                        }
                      }
                      .width(44).height(44)
                      .backgroundColor(this.themeCardBg).borderRadius(4).clip(true)
                      .accessibilityText(`打开${item.mangaTitle}详情`)
                      .enabled(!this.selecting)
                      .onClick(() => { if (!this.selecting) this.onOpenManga(item.mangaId); })
                      Column({ space: 3 }) {
                        Text(item.mangaTitle).fontSize(14).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                          .fontColor(item.read ? this.themeSubtext : this.themeText)
                        Row({ space: 4 }) {
                          if (!item.read) {
                            Circle().width(6).height(6).fill(this.themePrimary).accessibilityText('未读')
                          }
                          if (item.bookmark) {
                            Text('书签').fontSize(10).fontColor(this.themePrimary)
                          }
                          Text(item.chapterName).fontSize(12).fontColor(this.themeSubtext)
                            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
                          if (!item.read && item.lastPageRead > 0) {
                            Text(`第 ${item.lastPageRead + 1} 页`).fontSize(12).fontColor(this.themeSubtext).maxLines(1)
                          }
                        }
                        .width('100%')
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)
                      .priorityGesture(LongPressGesture().onAction(() => {
                        if (this.savingRead || this.refreshingUpdates || this.savingFilter) return;
                        if (!this.selecting) this.toggleSelection();
                        this.toggleChapterSelection(item.chapterId, true);
                      }))
                      .onClick(() => {
                        if (this.selecting) {
                          this.toggleChapterSelection(item.chapterId);
                          return;
                        }
                        this.selectedMangaId = item.mangaId;
                        this.selectedChapterId = item.chapterId;
                        this.readerTitle = item.mangaTitle;
                        if (!this.homeTab) this.open = false;
                        this.readerOpen = true;
                      })
                      if (this.selecting) {
                        Button(this.selectedChapterIds.includes(item.chapterId) ? '已选' : '选择')
                          .fontSize(12)
                          .accessibilityText(`${this.selectedChapterIds.includes(item.chapterId) ? '取消选择' : '选择'}${item.chapterName}`)
                          .enabled(!this.savingRead)
                          .onClick(() => this.toggleChapterSelection(item.chapterId))
                      } else {
                        this.rowDownloadAction(item, this.tasksByChapter.get(item.chapterId),
                          this.downloadActionLabel(item, this.tasksByChapter.get(item.chapterId)))
                      }
                    }
                    .width('100%')
                    .height(56)
                    .padding({ left: 16, right: 16 })
                    .backgroundColor(this.selectedChapterIds.includes(item.chapterId) ? this.themePrimaryContainer : Color.Transparent)
                  }
                }, (item: UpdateItem, index: number) => `${item.chapterId}:${item.chapterName}:${item.mangaTitle}:${item.coverUri ?? ''}:${this.showDateHeading(item, index)}:${item.dateFetch ?? ''}:${item.read}:${item.bookmark}:${item.lastPageRead}:${this.downloadActionLabel(item, this.tasksByChapter.get(item.chapterId))}:${this.selecting}:${this.selectedChapterIds.includes(item.chapterId)}`)
              }
              .width('100%')
              .contentEndOffset(this.selecting && this.selectedChapterIds.length > 0 ? 0 : this.bottomSpacing)
              .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
            }
          }
          .width('100%')
          .layoutWeight(1)
          .pullToRefresh(!this.selecting && !this.checking && !this.savingRead && !this.savingFilter)
          .onClick(() => { if (this.filtersOpen) this.getUIContext().getFocusController().clearFocus(); })
          .onRefreshing(() => {
            if (this.selecting || this.checking || this.savingRead || this.savingFilter) return;
            this.pullRefreshing = true;
            this.checkNow();
            if (this.pullRefreshTimer !== -1) clearTimeout(this.pullRefreshTimer);
            this.pullRefreshTimer = setTimeout(() => {
              this.pullRefreshing = false;
              this.pullRefreshTimer = -1;
            }, 1000);
          })
        }
        if (this.selecting && this.selectedChapterIds.length > 0) {
          Divider()
          Scroll() {
            Row({ space: 8 }) {
              if (this.selectedUpdates().some((item: UpdateItem): boolean => !item.bookmark)) {
                Button('添加书签').fontSize(12).onClick(() => { this.bookmarkSelected(this.selectedUpdates(), true); })
              } else {
                Button('取消书签').fontSize(12).onClick(() => { this.bookmarkSelected(this.selectedUpdates(), false); })
              }
              if (this.selectedUpdates().some((item: UpdateItem): boolean => !item.read)) {
                Button(`标记所选已读（${this.selectedChapterIds.length}）`).fontSize(12)
                  .onClick(() => { this.markRead(this.selectedChapterIds); })
              }
              if (this.selectedUpdates().some((item: UpdateItem): boolean =>
                item.read || item.lastPageRead > 0 || item.hasPageOffset)) {
                Button('标记未读').fontSize(12).onClick(() => { this.markSelectedUnread(this.selectedUpdates()); })
              }
              if (this.selectedUpdates().some((item: UpdateItem): boolean => !item.downloaded)) {
                Button('下载所选').fontSize(12).onClick(() => { this.downloadUpdates(this.selectedUpdates()); })
              }
              if (this.selectedUpdates().some((item: UpdateItem): boolean => item.downloaded)) {
                Button('删除离线副本').fontSize(12).onClick(() => { this.confirmDeleteSelected(this.selectedUpdates()); })
              }
            }
            .padding({ left: 16, right: 16, top: 8, bottom: 8 })
          }
          .scrollable(ScrollDirection.Horizontal)
          .width('100%').safeAreaPadding({ bottom: this.bottomSpacing })
          .enabled(!this.savingRead && !this.savingFilter && !this.refreshingUpdates && !this.submittingDownloads)
        }
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.themeBg)
  }
}
