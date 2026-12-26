import { pageMotion } from './components/PageMotion';
import { showPageAlert, hasPageDialog, pageSheetOptions } from './components/PageDialogs';
import { syncMarkedReadFromPage } from './components/TrackingProgressPrompt';
import { webview } from '@kit.ArkWeb';
import pasteboard from '@ohos.pasteboard';
import { publicWebAddress, publicWebUsesDomStorage } from '../core/source/rules/LegadoHttp';
import { backDispatcher } from '../core/navigation/BackDispatcher';
import { BatchDownloadMode, batchDownloadCandidates, continueChapter } from '../core/reader/ChapterNavigation';
import { CHAPTER_SORT_OPTIONS, ChapterPrefs, ChapterSortOption, DEFAULT_CHAPTER_PREFS, decodeChapterPrefs,
  encodeChapterPrefs, hasActiveChapterFilters, TriState, CHAPTER_DISPLAY_MASK, CHAPTER_DISPLAY_NUMBER,
  parseChapterFlags } from '../core/library/ChapterFlags';
import { arrangeChapters, uploadTimestamp } from '../core/library/ChapterSort';
import { availableScanlators, filterExcludedScanlators } from '../core/library/ScanlatorFilter';
import { ManwaCoverImage } from './components/ManwaCoverImage';
import { ChapterReadButton } from './components/ChapterReadButton';
import { ChapterListDataSource } from './components/ChapterListDataSource';
import { BookDownloadProgress } from './components/BookDownloadProgress';
import { DetailCoverBackdrop } from './components/DetailCoverBackdrop';
import { isManwaCoverUri } from '../core/source/ManwaPageFormat';
import { recordReleaseSync } from '../core/data/ReleasePrediction';
import { setSystemBarOverride } from '../core/data/AppearancePreferences';
import { applyRemoteMangaDisplay, remoteChapterMetadata, remoteMangaMetadata, SourceRefresh, SourceRefreshResult } from '../core/data/LibraryUpdateRuntime';
import { updatesPreferences } from '../core/data/UpdatesPreferences';
import { ChapterSummary, DownloadTask, MangaSummary, PageDescriptor } from '../core/domain/Models';
import { chapterDownloadLabel, chapterDownloadStatusText, hasUnreflectedCompletedDownload } from '../core/reader/DownloadPolicy';
import { LibraryRepository } from '../core/library/LibraryRepository';
import { copyMangaReadingState } from '../core/library/MangaSourceMigration';
import { downloadRuntime } from '../core/reader/DownloadRuntime';
import { storeChapterPages, storeCurrentChapterPages, withChapterPageRefresh } from '../core/reader/ChapterPageStore';
import { ChapterReadTarget, libraryRuntime } from '../core/data/LibraryRuntime';
import { SourceCatalogEntry } from '../core/source/SourceCatalog';
import { SourceAdapter, SourceChapter, SourceMangaDetails } from '../core/source/SourceAdapterContracts';
import { sourceRuntime } from '../core/source/SourceRuntime';

const SRC_FAVORITE: string = 'M12 21.35 10.55 20.03C5.4 15.36 2 12.28 2 8.5 2 5.42 4.42 3 7.5 3c1.74 0 3.41.81 4.5 2.09C13.09 3.81 14.76 3 16.5 3 19.58 3 22 5.42 22 8.5c0 3.78-3.4 6.86-8.55 11.54z';
const SRC_FAVORITE_OUTLINE: string = 'M16.5 3c-1.74 0-3.41.81-4.5 2.09C10.91 3.81 9.24 3 7.5 3 4.42 3 2 5.42 2 8.5c0 3.78 3.4 6.86 8.55 11.54L12 21.35l1.45-1.32C18.6 15.36 22 12.28 22 8.5 22 5.42 19.58 3 16.5 3zM12 18.55l-.1-.1C7.14 14.14 4 11.28 4 8.5 4 6.5 5.5 5 7.5 5c1.54 0 3.04.99 3.57 2.36h1.87C13.46 5.99 14.96 5 16.5 5 18.5 5 20 6.5 20 8.5c0 2.78-3.14 5.64-7.9 9.95z';
const SRC_WEB: string = 'M12 2.5 A9.5 9.5 0 1 0 12 21.5 A9.5 9.5 0 1 0 12 2.5 M2.8 12 L21.2 12 M4.5 7.5 L19.5 7.5 M4.5 16.5 L19.5 16.5 M12 2.5 C8.5 6.5 8.5 17.5 12 21.5 M12 2.5 C15.5 6.5 15.5 17.5 12 21.5';
const SRC_PERSON: string = 'M12 12c2.21 0 4-1.79 4-4s-1.79-4-4-4-4 1.79-4 4 1.79 4 4 4zm0 2c-2.67 0-8 1.34-8 4v2h16v-2c0-2.66-5.33-4-8-4z';
const SRC_BRUSH: string = 'M7 14c-1.66 0-3 1.34-3 3 0 1.31-1.16 2-2 2 .92 1.22 2.49 2 4 2 2.21 0 4-1.79 4-4 0-1.66-1.34-3-3-3zm13.71-9.37-1.34-1.34a.996.996 0 0 0-1.41 0L9 12.25 11.75 15l8.96-8.96a.996.996 0 0 0 0-1.41z';
const SRC_FILTER: string = 'M3 6h18v2H3V6m3 5h12v2H6v-2m4 5h4v2h-4v-2z';
const SRC_MORE: string = 'M12 4 A2 2 0 1 0 12 8 A2 2 0 1 0 12 4 Z M12 10 A2 2 0 1 0 12 14 A2 2 0 1 0 12 10 Z M12 16 A2 2 0 1 0 12 20 A2 2 0 1 0 12 16 Z';
const SRC_CHEVRON_DOWN: string = 'M7.41 8.59 12 13.17l4.59-4.58L18 10l-6 6-6-6z';
const SRC_CHEVRON_UP: string = 'M7.41 15.41 12 10.83l4.59 4.58L18 14l-6-6-6 6z';
const SRC_DOWNLOAD_DONE: string = 'M12 2C6.48 2 2 6.48 2 12s4.48 10 10 10 10-4.48 10-10S17.52 2 12 2zm-2 15-5-5 1.41-1.41L10 14.17l7.59-7.59L19 8l-9 9z';
const SRC_DOWNLOAD_IDLE: string = 'M12 4c4.41 0 8 3.59 8 8s-3.59 8-8 8-8-3.59-8-8 3.59-8 8-8m0-2C6.48 2 2 6.48 2 12s4.48 10 10 10 10-4.48 10-10S17.52 2 12 2zm1 10V8h-2v4H8l4 4 4-4h-3z';
const SRC_STATUS_CLOCK: string = 'M11.99 2C6.47 2 2 6.48 2 12s4.47 10 9.99 10C17.52 22 22 17.52 22 12S17.52 2 11.99 2zM12 20c-4.42 0-8-3.58-8-8s3.58-8 8-8 8 3.58 8 8-3.58 8-8 8zm.5-13H11v6l5.25 3.15.75-1.23-4.5-2.67z';

/** Source-side manga screen: adapter details plus the chapter list, mirroring Mihon's MangaScreen entry point. */
@Component
export struct SourceMangaPage {
  @StorageProp('appBottomInset') private bottomInset: number = 0;
  @StorageProp('appThemeError') private themeError: string = '#AD241D';
  @StorageProp('appThemeBg') private themeBg: string = '#FFFBFE';
  @StorageProp('appThemeShellBg') private themeShellBg: string = '#FFFBFE';
  @StorageProp('appThemeCardBg') private themeCardBg: string = '#F3EDF7';
  @StorageProp('appThemePrimary') private themePrimary: string = '#6750A4';
  @StorageProp('appThemeOnPrimary') private themeOnPrimary: string = '#FFFFFF';
  @StorageProp('appThemeHighlight') private themeHighlight: string = '#EADDFF';
  @StorageProp('appThemeText') private themeText: string = '#1D1B20';
  @StorageProp('appThemeSubtext') private themeSubtext: string = '#49454F';
  @StorageProp('appThemeDivider') private themeDivider: string = '#ECE9EF';
  @Prop source: SourceCatalogEntry = { sourceId: '', extensionId: '', name: '', lang: '', kind: 'native', version: '', enabled: false, capabilities: [] };
  @Prop remoteId: string = '';
  @Prop initialTitle: string = '';
  @Prop migrationOriginId: string = '';
  onMigrationCommitted: (replaced: boolean) => void = (_replaced: boolean): void => {};
  @Link open: boolean;
  @Link @Watch('onReaderChanged') readerOpen: boolean;
  @Link selectedMangaId: string;
  @Link selectedChapterId: string;
  @Link readerTitle: string;
  @State private details: SourceMangaDetails = { remoteId: '', sourceId: '', title: '' };
  @State private chapters: SourceChapter[] = [];
  @State private loading: boolean = false;
  @State private loaded: boolean = false;
  @State @Watch('updateVisibleChapters') private chapterStates: ChapterSummary[] = [];
  @State @Watch('updateVisibleChapters') private chapterPrefs: ChapterPrefs = DEFAULT_CHAPTER_PREFS;
  @State @Watch('updateVisibleChapters') private excludedScanlators: string[] = [];
  @State private visibleChapters: ChapterSummary[] = [];
  private readonly chapterRows: ChapterListDataSource = new ChapterListDataSource();
  @State private prefsOpen: boolean = false;
  @State private chapterFilterTab: number = 0;
  @State @Watch('syncCoverPreviewBars') private coverPreviewOpen: boolean = false;
  @State private savingChapterPrefs: boolean = false;
  @State private selectedChapters: string[] = [];
  @State private selectionMode: string = '';
  @State private editingChapters: boolean = false;
  @State private chapterNotice: string = '';
  @State private savedChapterId: string = '';
  @State private descriptionExpanded: boolean = false;
  @StorageProp('downloadProgressTasks') @Watch('onDownloadTasksChanged') private downloadTasks: DownloadTask[] = [];
  @StorageProp('downloadWaitingForWifi') private downloadWaitingForWifi: boolean = false;
  @State private savingFavorite: boolean = false;
  @State private customCoverFailed: boolean = false;
  @State private coverFailed: boolean = false;
  @State private busyChapter: string = '';
  @State private readButtonCompact: boolean = false;
  @State private coverScrollProgress: number = 0;
  @State private coverHeaderVisible: boolean = true;
  @State private usingSavedChapters: boolean = false;
  @State private errorMessage: string = '';
  @State private failedChapter: string = '';
  @State private inLibrary: boolean = false;
  @State private customCoverUri: string = '';
  @State private migrationCandidates: MangaSummary[] = [];
  @State private migrationOrigin: number = -1;
  @State private migrationOpen: boolean = false;
  @State private migrating: boolean = false;
  @State private migrationNotice: string = '';
  @State private migrationChapters: boolean = true;
  @State private migrationCategories: boolean = true;
  @State private migrationNotes: boolean = false;
  @State private migrationCover: boolean = true;
  @State private migrationReplace: boolean = false;
  @State private migrationRemoveDownloads: boolean = false;
  @State private catalogReady: boolean = false;
  @State private webAddress: string = '';
  @State private webDisplayedAddress: string = '';
  @State private webProgress: number = 0;
  @State private webLoading: boolean = false;
  @State private webFailed: boolean = false;
  private readonly webController: webview.WebviewController = new webview.WebviewController();
  private adapter?: SourceAdapter;
  private readonly detailScroller: Scroller = new Scroller();
  private chapterOpenRequest: number = 0;
  private migrationPromptShown: boolean = false;

  aboutToAppear(): void {
    this.details = { remoteId: this.remoteId, sourceId: this.source.sourceId, title: this.initialTitle };
    backDispatcher.register('sourceManga', (): boolean => this.handleBack());
    this.load();
  }

  aboutToDisappear(): void {
    if (this.coverPreviewOpen && !this.readerOpen) setSystemBarOverride(undefined);
    this.chapterOpenRequest++;
    this.busyChapter = '';
    backDispatcher.remove('sourceManga');
  }

  private syncCoverPreviewBars(): void {
    if (!this.readerOpen) setSystemBarOverride(this.coverPreviewOpen ? '#141414' : undefined);
  }

  private handleBack(): boolean {
    if (this.readerOpen || !this.open) return false;
    if (this.coverPreviewOpen) {
      this.coverPreviewOpen = false;
      return true;
    }
    if (this.webAddress) {
      this.webAddress = '';
      return true;
    }
    if (this.busyChapter) {
      this.chapterOpenRequest++;
      this.busyChapter = '';
      return true;
    }
    if (this.migrating || this.editingChapters) return true;
    if (this.selectionMode) this.cancelChapterSelection();
    else if (this.prefsOpen) this.prefsOpen = false;
    else if (this.migrationReplace) this.migrationReplace = false;
    else if (this.migrationOpen) this.migrationOpen = false;
    else this.open = false;
    return true;
  }

  private openWebPage(): void {
    const address = publicWebAddress(this.details.detailUrl ?? '');
    if (!address) return;
    this.webProgress = 0;
    this.webLoading = true;
    this.webFailed = false;
    this.webDisplayedAddress = address;
    this.webAddress = address;
  }

  private mangaId(): string { return `${this.source.sourceId}:${this.remoteId}`; }

  private async load(): Promise<void> {
    if (this.loading || this.migrationOpen || this.migrating || this.savingFavorite || this.busyChapter ||
      this.selectionMode || this.editingChapters) return;
    this.loading = true;
    this.errorMessage = '';
    this.failedChapter = '';
    const mangaId = this.mangaId();
    const remoteId = this.remoteId;
    const refresh = new SourceRefresh(mangaId);
    try {
      const adapter = await sourceRuntime.getAdapter(this.source);
      if (!this.open || this.mangaId() !== mangaId) return;
      this.adapter = adapter;
      const details = await adapter.getDetails(remoteId);
      if (!this.open || this.mangaId() !== mangaId) return;
      this.showRefreshedDetails(refresh.latestDetails(details));
      const chapters = await sourceRuntime.getChapters(mangaId, adapter, remoteId);
      if (!this.open || this.mangaId() !== mangaId) return;
      const persisted = await this.persistChapters(mangaId, adapter, details, chapters, refresh);
      if (!this.open || this.mangaId() !== mangaId) return;
      if (persisted) {
        await recordReleaseSync(libraryRuntime.getRepository(), mangaId)
          .catch(() => console.warn('Chapter update prediction failed'));
      }
      const current = refresh.latestChapters(chapters);
      await this.refreshReadingState(current);
      await this.loadChapterPrefs();
      if (!this.open || this.mangaId() !== mangaId) return;
      this.showRefreshedDetails(refresh.latestDetails(details));
      this.chapters = current;
      this.usingSavedChapters = false;
      this.loaded = true;
      this.catalogReady = current.length > 0;
      if (this.catalogReady && this.migrationOriginId && !this.migrationPromptShown) {
        this.migrationPromptShown = true;
        await this.chooseMigrationOrigin();
      }
    } catch (error) {
      if (!this.open || this.mangaId() !== mangaId) return;
      this.showRefreshedDetails(refresh.latestDetails(this.details));
      this.errorMessage = error instanceof Error ? error.message : String(error);
      if (this.chapters.length === 0 && !this.migrationOriginId) {
        await this.loadSavedChapters().catch(() => {});
      }
    } finally {
      refresh.finish();
      this.loading = false;
    }
  }

  private showRefreshedDetails(details: SourceMangaDetails): void {
    if (details.coverUri !== this.details.coverUri) this.coverFailed = false;
    this.details = details;
  }

  private async loadSavedChapters(): Promise<void> {
    const repository = libraryRuntime.getRepository();
    const mangaId = this.mangaId();
    const prefix = `${mangaId}#`;
    const saved = (await repository.listChapters(mangaId)).filter((chapter: ChapterSummary): boolean =>
      chapter.id.startsWith(prefix) && chapter.id.length > prefix.length);
    if (!this.open || this.mangaId() !== mangaId || saved.length === 0) return;
    this.chapters = saved.map((chapter: ChapterSummary): SourceChapter => ({
      remoteId: chapter.id.substring(prefix.length), name: chapter.name,
      chapterNumber: chapter.chapterNumber, scanlator: chapter.scanlator
    }));
    this.usingSavedChapters = true;
    this.loaded = true;
    await this.refreshReadingState();
    await this.loadChapterPrefs();
  }

  private onReaderChanged(): void {
    if (!this.readerOpen && this.open) {
      this.refreshReadingState().catch(() => { this.errorMessage = '读取章节进度失败'; });
    }
  }

  private onDownloadTasksChanged(): void {
    if (this.open && hasUnreflectedCompletedDownload(this.chapterStates, this.downloadTasks)) {
      this.refreshReadingState().catch(() => {});
    }
  }

  private async refreshReadingState(chapters: SourceChapter[] = this.chapters): Promise<void> {
    const repository = libraryRuntime.getRepository();
    const results = await repository.listChapters(this.mangaId());
    const progress = await libraryRuntime.getReaderProgress(this.mangaId());
    if (!this.open) return;
    const ids = new Set<string>(chapters.map((chapter: SourceChapter): string => this.chapterId(chapter)));
    this.chapterStates = results.filter((chapter: ChapterSummary): boolean => ids.has(chapter.id));
    this.savedChapterId = progress?.chapterId ?? '';
  }

  private remoteChapter(chapterId: string): SourceChapter | undefined {
    return this.chapters.find((chapter: SourceChapter): boolean => this.chapterId(chapter) === chapterId);
  }

  private nextChapter(): SourceChapter | undefined {
    const chapter = continueChapter(filterExcludedScanlators(this.chapterStates, this.excludedScanlators), this.savedChapterId, this.chapterPrefs);
    return chapter ? this.remoteChapter(chapter.id) : undefined;
  }

  private updateVisibleChapters(): void {
    this.visibleChapters = arrangeChapters(filterExcludedScanlators(this.chapterStates, this.excludedScanlators), this.chapterPrefs);
    this.chapterRows.replace(this.visibleChapters);
  }

  private async loadChapterPrefs(): Promise<void> {
    if (this.savingChapterPrefs) return;
    const repository = libraryRuntime.getRepository();
    try {
      const flags = await repository.getChapterFlags(this.mangaId());
      const excluded = await repository.listExcludedScanlators(this.mangaId());
      if (!this.open) return;
      this.chapterPrefs = decodeChapterPrefs(flags);
      this.excludedScanlators = excluded;
    } catch (_) {
      if (this.open) this.chapterNotice = '读取章节设置失败';
    }
  }

  private async saveChapterPrefs(prefs: ChapterPrefs, excluded?: string[]): Promise<void> {
    if (this.savingChapterPrefs) return;
    const repository = libraryRuntime.getRepository();
    this.savingChapterPrefs = true;
    this.chapterNotice = '';
    try {
      const flags = encodeChapterPrefs(prefs);
      if (flags !== encodeChapterPrefs(this.chapterPrefs)) {
        await repository.saveChapterFlags(this.mangaId(), flags);
        if (this.open) this.chapterPrefs = decodeChapterPrefs(flags);
      }
      if (excluded) {
        await repository.saveExcludedScanlators(this.mangaId(), excluded);
        if (this.open) this.excludedScanlators = excluded;
      }
    } catch (_) {
      if (this.open) this.chapterNotice = '保存章节设置失败';
    } finally {
      this.savingChapterPrefs = false;
    }
  }

  private toggleScanlator(scanlator: string): void {
    const next = this.excludedScanlators.includes(scanlator)
      ? this.excludedScanlators.filter((group: string): boolean => group !== scanlator)
      : this.excludedScanlators.concat(scanlator);
    this.saveChapterPrefs(this.chapterPrefs, next);
  }

  private chapterFilterState(field: string): TriState {
    return field === 'unread' ? this.chapterPrefs.unread :
      field === 'downloaded' ? this.chapterPrefs.downloaded : this.chapterPrefs.bookmarked;
  }

  private cycleChapterFilter(field: string): void {
    const prefs = this.chapterPrefs;
    const current = this.chapterFilterState(field);
    const next: TriState = current === 'DISABLED' ? 'ENABLED_IS' : current === 'ENABLED_IS' ? 'ENABLED_NOT' : 'DISABLED';
    this.saveChapterPrefs({ sortKey: prefs.sortKey, direction: prefs.direction, raw: prefs.raw,
      unread: field === 'unread' ? next : prefs.unread, downloaded: field === 'downloaded' ? next : prefs.downloaded,
      bookmarked: field === 'bookmarked' ? next : prefs.bookmarked });
  }

  private cancelChapterSelection(): void {
    this.selectionMode = '';
    this.selectedChapters = [];
  }

  private selectableChapters(): ChapterSummary[] {
    return this.visibleChapters.filter((chapter: ChapterSummary): boolean =>
      this.selectionMode !== 'download' || !chapter.downloaded);
  }

  private chooseVisibleChapters(invert: boolean): void {
    if (this.editingChapters) return;
    this.selectedChapters = this.selectableChapters().filter((chapter: ChapterSummary): boolean =>
      !invert || !this.selectedChapters.includes(chapter.id)).map((chapter: ChapterSummary): string => chapter.id);
    if (this.selectionMode === 'read' && this.selectedChapters.length === 0) this.cancelChapterSelection();
  }

  private toggleChapterSelection(chapter: ChapterSummary): void {
    if (this.editingChapters || (this.selectionMode === 'download' && chapter.downloaded)) return;
    this.selectedChapters = this.selectedChapters.includes(chapter.id)
      ? this.selectedChapters.filter((id: string): boolean => id !== chapter.id)
      : this.selectedChapters.concat(chapter.id);
    if (this.selectionMode === 'read' && this.selectedChapters.length === 0) this.cancelChapterSelection();
  }

  private longPressChapter(chapter: ChapterSummary): void {
    if (this.loading || this.migrationOpen || this.editingChapters || this.busyChapter ||
      (this.selectionMode === 'download' && chapter.downloaded)) return;
    if (!this.selectionMode) {
      this.prefsOpen = false;
      this.selectionMode = 'read';
    }
    if (this.selectedChapters.includes(chapter.id)) {
      this.toggleChapterSelection(chapter);
      return;
    }
    const chapters = this.selectableChapters();
    const target = chapters.findIndex((item: ChapterSummary): boolean => item.id === chapter.id);
    if (target < 0) return;
    const first = chapters.findIndex((item: ChapterSummary): boolean => this.selectedChapters.includes(item.id));
    let last = -1;
    for (let index = chapters.length - 1; index >= 0; index--) {
      if (this.selectedChapters.includes(chapters[index].id)) { last = index; break; }
    }
    const range = first >= 0 && target < first ? chapters.slice(target, first + 1) :
      last >= 0 && target > last ? chapters.slice(last, target + 1) : [chapter];
    this.selectedChapters = this.selectedChapters.concat(range.map((item: ChapterSummary): string => item.id)
      .filter((id: string): boolean => !this.selectedChapters.includes(id)));
  }

  private selectedRows(): ChapterSummary[] {
    return this.visibleChapters.filter((chapter: ChapterSummary): boolean => this.selectedChapters.includes(chapter.id));
  }

  private async updateSelected(field: string, value: boolean): Promise<void> {
    if (this.editingChapters || this.selectedChapters.length === 0) return;
    const mangaId = this.mangaId();
    const ids = this.selectedChapters.slice();
    const unread = field === 'read' && value ? this.selectedRows()
      .filter((chapter: ChapterSummary): boolean => !chapter.read)
      .map((chapter: ChapterSummary): string => chapter.id) : [];
    const repository = libraryRuntime.getRepository();
    this.editingChapters = true;
    this.chapterNotice = '';
    try {
      if (field === 'read' && !value) {
        await libraryRuntime.markChaptersUnread(ids.map((chapterId: string): ChapterReadTarget => ({ mangaId, chapterId })));
      } else {
        await repository.runInTransaction(async (writer: LibraryRepository) => {
          for (const id of ids) {
            if (field === 'read') await writer.markChapterRead(id, true);
            else await writer.markChapterBookmarked(id, value);
          }
        });
      }
      syncMarkedReadFromPage(this.getUIContext(), [mangaId], unread);
      await downloadRuntime.removeReadDownloads(unread, true);
      await this.refreshReadingState();
      if (!this.open) return;
      this.cancelChapterSelection();
      this.chapterNotice = field === 'read' ? `已将 ${ids.length} 章标为${value ? '已读' : '未读'}` :
        `已${value ? '添加' : '取消'} ${ids.length} 个书签`;
    } catch (_) {
      if (this.open) this.chapterNotice = '更新章节状态失败';
    } finally {
      this.editingChapters = false;
    }
  }

  private copyDetailText(text: string, label?: string): void {
    const clean = text.trim();
    if (!clean) return;
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, clean);
      pasteboard.getSystemPasteboard().setDataSync(data);
      this.chapterNotice = label ? `已复制「${label}」` : '已复制到剪贴板';
    } catch (_) {
      this.chapterNotice = '复制失败';
    }
  }

  private nextUnreadIds(limit: number): string[] {
    return batchDownloadCandidates(this.chapterStates, this.excludedScanlators, 'unread')
      .slice(0, limit)
      .map((c: ChapterSummary): string => c.id);
  }

  private bookmarkedDownloadIds(): string[] {
    return batchDownloadCandidates(this.chapterStates, this.excludedScanlators, 'all')
      .filter((c: ChapterSummary): boolean => c.bookmark === true)
      .map((c: ChapterSummary): string => c.id);
  }

  @Builder
  private downloadBatchMenu() {
    Menu() {
      MenuItem({ content: '下一话' }).onClick(() => {
        const ids = this.nextUnreadIds(1);
        if (ids.length > 0) this.enqueueChapters('all', ids);
        else this.chapterNotice = '没有可下载的下一话';
      })
      MenuItem({ content: '接下来的 5 话' }).onClick(() => {
        const ids = this.nextUnreadIds(5);
        if (ids.length > 0) this.enqueueChapters('all', ids);
        else this.chapterNotice = '没有可下载的未读章节';
      })
      MenuItem({ content: '接下来的 10 话' }).onClick(() => {
        const ids = this.nextUnreadIds(10);
        if (ids.length > 0) this.enqueueChapters('all', ids);
        else this.chapterNotice = '没有可下载的未读章节';
      })
      MenuItem({ content: '接下来的 25 话' }).onClick(() => {
        const ids = this.nextUnreadIds(25);
        if (ids.length > 0) this.enqueueChapters('all', ids);
        else this.chapterNotice = '没有可下载的未读章节';
      })
      MenuItem({ content: '全部未读' }).onClick(() => { this.enqueueChapters('unread'); })
      MenuItem({ content: '已加书签章节' }).onClick(() => {
        const ids = this.bookmarkedDownloadIds();
        if (ids.length > 0) this.enqueueChapters('all', ids);
        else this.chapterNotice = '没有可下载的已加书签章节';
      })
      MenuItem({ content: '全部章节' }).onClick(() => { this.enqueueChapters('all'); })
      MenuItem({ content: '选择章节' }).onClick(() => {
        this.prefsOpen = false;
        this.selectionMode = 'download';
      })
    }
  }

  private async enqueueChapters(mode: BatchDownloadMode, ids?: string[]): Promise<void> {
    if (this.editingChapters) return;
    const wholeBook = mode === 'all' && ids === undefined;
    const chapters = batchDownloadCandidates(this.chapterStates, this.excludedScanlators, mode, wholeBook)
      .filter((chapter: ChapterSummary): boolean => ids === undefined || ids.includes(chapter.id));
    const candidates = wholeBook ? chapters.filter((chapter: ChapterSummary): boolean => !chapter.downloaded) : chapters;
    const mangaId = this.mangaId();
    const title = this.details.title || this.initialTitle;
    this.editingChapters = true;
    this.chapterNotice = '';
    let queued = 0;
    if (wholeBook) {
      try {
        await downloadRuntime.enqueueBookDownload(mangaId, title, chapters);
        queued = candidates.length;
      } catch (_) {}
    } else {
      for (const chapter of candidates) {
        try {
          await downloadRuntime.enqueueChapter(title, chapter);
          queued++;
        } catch (_) {}
      }
    }
    this.editingChapters = false;
    if (!this.open) return;
    this.cancelChapterSelection();
    this.chapterNotice = queued === candidates.length ?
      queued > 0 ? `已处理 ${queued} 章的下载请求` : '没有可下载的章节' :
      `已处理 ${queued} 章下载请求，${candidates.length - queued} 章失败`;
  }

  private confirmRemoveDownloads(chapters: ChapterSummary[]): void {
    const downloaded = chapters.filter((chapter: ChapterSummary): boolean => chapter.downloaded);
    if (!downloaded.length || this.editingChapters) return;
    showPageAlert(this.getUIContext(), {
      title: '删除离线副本',
      message: `删除所选 ${downloaded.length} 章的离线副本？`,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '删除', action: () => { this.removeDownloads(downloaded); } }
    });
  }

  private async removeDownloads(chapters: ChapterSummary[]): Promise<void> {
    if (this.editingChapters) return;
    this.editingChapters = true;
    const removedIds: string[] = [];
    try {
      for (const chapter of chapters) {
        try {
          if (await downloadRuntime.deleteOfflineChapter(chapter) === 'removed') removedIds.push(chapter.id);
        } catch (_) {}
      }
      await this.refreshReadingState();
      if (!this.open) return;
      const removed = removedIds.filter((id: string): boolean =>
        this.chapterStates.some((chapter: ChapterSummary): boolean => chapter.id === id && !chapter.downloaded)).length;
      this.cancelChapterSelection();
      this.chapterNotice = removed === chapters.length ? `已删除 ${removed} 章离线副本` :
        `已删除 ${removed} 章，${chapters.length - removed} 章未完全清理`;
    } catch (_) {
      if (this.open) this.chapterNotice = '无法刷新下载状态';
    } finally {
      this.editingChapters = false;
    }
  }

  private retry(): void {
    const chapter = this.chapters.find((item: SourceChapter): boolean => item.remoteId === this.failedChapter);
    if (chapter) this.openChapter(chapter);
    else this.load();
  }

  /** Chapters are stored locally so the reader can move between them without re-querying the source. */
  private async persistChapters(mangaId: string, adapter: SourceAdapter, details: SourceMangaDetails,
    chapters: SourceChapter[], refresh: SourceRefresh): Promise<boolean | undefined> {
    const repository = libraryRuntime.getRepository();
    const updateTitles = await updatesPreferences.getUpdateMangaTitles().catch(() => false);
    const saved = await refresh.save(repository, adapter.sourceId, adapter, { details, chapters },
      async (writer: LibraryRepository, result: SourceRefreshResult): Promise<boolean | undefined> => {
        if (!this.open || this.mangaId() !== mangaId) return undefined;
        const manga = await this.ensureMangaRow(writer, refresh.latestDetails(details));
        if (!manga) return undefined;
        if (result.details) await applyRemoteMangaDisplay(writer, manga, result.details, manga.favorite && updateTitles);
        if (result.chapters) {
          const fetchedAt = manga.favorite ? Date.now() : undefined;
          await writer.saveRemoteChapters(mangaId, remoteChapterMetadata(mangaId, result.chapters, fetchedAt));
        }
        return result.chapters !== undefined;
      });
    if (saved === undefined) this.showStoredManga(await repository.getManga(mangaId));
    return saved;
  }

  private chapterId(chapter: SourceChapter): string { return `${this.mangaId()}#${chapter.remoteId}`; }

  /**
   * Guarantees the manga row exists before chapters are written into it.
   *
   * Browsing a source and opening a chapter used to persist chapters while the
   * manga was still only a remote item, which the relational store rejected with
   * a foreign-key abort. The row is created as a non-favorite placeholder so it
   * does NOT silently add the manga to the bookshelf; adding to the library still
   * flips `favorite` through `addToLibrary`.
   */
  private async ensureMangaRow(repository: LibraryRepository, details: SourceMangaDetails = this.details): Promise<MangaSummary | undefined> {
    const mangaId: string = this.mangaId();
    const sourceId = this.source.sourceId;
    const title = details.title.length > 0 ? details.title : this.initialTitle;
    let known = await repository.getManga(mangaId);
    if (!known) {
      await repository.saveManga({
        id: mangaId,
        sourceId,
        title,
        coverUri: details.coverUri,
        favorite: false,
        unreadCount: 0,
        backupDetails: remoteMangaMetadata(details)
      }, 'insertIfMissing');
      known = await repository.getManga(mangaId);
    }
    this.showStoredManga(known);
    return known;
  }

  private showStoredManga(known?: MangaSummary): void {
    if (!known || !this.open || this.mangaId() !== known.id) return;
    this.inLibrary = known.favorite;
    if ((known.customCoverUri ?? '') !== this.customCoverUri) this.customCoverFailed = false;
    this.customCoverUri = known.customCoverUri ?? '';
  }

  private changeLibraryMembership(): void {
    if (!this.loaded || this.savingFavorite || this.loading || this.migrating) return;
    this.saveFavorite(!this.inLibrary);
  }

  private async saveFavorite(favorite: boolean): Promise<void> {
    if (this.savingFavorite || this.inLibrary === favorite) return;
    this.savingFavorite = true;
    try {
      const repository = libraryRuntime.getRepository();
      await this.ensureMangaRow(repository);
      await repository.setMangaFavorite(this.mangaId(), favorite);
      if (this.open) this.inLibrary = favorite;
    } catch (_) {
      if (this.open) this.errorMessage = favorite ? '加入书架失败' : '移出书架失败';
    } finally {
      this.savingFavorite = false;
    }
  }

  private async chooseMigrationOrigin(): Promise<void> {
    if (this.migrating || !this.catalogReady) return;
    this.migrating = true;
    this.migrationNotice = '';
    try {
      const favorites = await libraryRuntime.getRepository().listManga(undefined, undefined, true);
      this.migrationCandidates = favorites.filter((item: MangaSummary): boolean =>
        item.id !== this.mangaId() && item.sourceId.length > 0);
      this.migrationOrigin = this.migrationCandidates.findIndex((item: MangaSummary): boolean =>
        item.id === this.migrationOriginId);
      this.migrationChapters = true;
      this.migrationCategories = true;
      this.migrationNotes = false;
      this.migrationCover = true;
      this.migrationReplace = false;
      this.migrationRemoveDownloads = false;
      this.migrationOpen = this.migrationCandidates.length > 0;
      if (!this.migrationOpen) this.migrationNotice = '书架中没有可复制阅读状态的其他来源漫画';
    } catch (_) {
      this.migrationNotice = '读取书架失败，请重试';
    } finally {
      this.migrating = false;
    }
  }

  private async migrateReadingState(replace: boolean): Promise<void> {
    const origin = this.migrationCandidates[this.migrationOrigin];
    if (!this.catalogReady || !origin || this.migrating) return;
    const removeDownloads: boolean = replace && this.migrationRemoveDownloads;
    this.migrating = true;
    this.migrationNotice = '';
    try {
      const changed = await copyMangaReadingState(libraryRuntime.getRepository(), origin.id, this.mangaId(),
        this.chapters.map((chapter: SourceChapter): string => this.chapterId(chapter)), {
          chapters: this.migrationChapters, categories: this.migrationCategories,
          notes: this.migrationNotes, cover: this.migrationCover, replace
        });
      this.inLibrary = true;
      this.migrationOpen = false;
      if (this.migrationCover && origin.customCoverUri) {
        this.customCoverUri = origin.customCoverUri;
        this.customCoverFailed = false;
      }
      await this.refreshReadingState().catch(() => {});
      this.migrationReplace = false;
      this.migrationNotice = replace ? `已替换书架收藏，更新 ${changed} 章的阅读状态` :
        `已加入书架，更新 ${changed} 章的阅读状态`;
      if (removeDownloads) this.migrationNotice += await this.clearMigrationDownloads(origin.id);
      this.onMigrationCommitted(replace);
    } catch (error) {
      this.migrationNotice = error instanceof Error ? error.message : String(error);
    } finally {
      this.migrating = false;
    }
  }

  private async clearMigrationDownloads(originId: string): Promise<string> {
    let chapters: ChapterSummary[];
    try {
      chapters = await libraryRuntime.getRepository().listChapters(originId);
    } catch (_) {
      return '。无法读取旧章节，未清理下载';
    }
    let pending: number = 0;
    for (const chapter of chapters) {
      try {
        if (await downloadRuntime.deleteOfflineChapter(chapter) !== 'removed') pending++;
      } catch (_) {
        pending++;
      }
    }
    return pending === 0 ? '。旧章节的离线下载已清理' :
      `。有 ${pending} 个旧章节的下载未能完全清理`;
  }

  private openChapter(chapter: SourceChapter): void {
    if (this.busyChapter || this.migrating || this.migrationOpen) return;
    const adapter = this.adapter;
    const repository = libraryRuntime.getRepository();
    const chapterId = this.chapterId(chapter);
    const request = ++this.chapterOpenRequest;
    const mangaId = this.mangaId();
    const wanted = (): boolean => this.open && this.chapterOpenRequest === request && this.mangaId() === mangaId;
    this.busyChapter = chapter.remoteId;
    this.errorMessage = '';
    this.failedChapter = '';
    repository.listPages(chapterId).then(async (cached: PageDescriptor[]) => {
      // Write order is forced by foreign keys: chapter.manga_id -> manga(id) and
      // page.chapter_id -> chapter(id). Writing pages before the chapter row (or
      // chapters before the manga row) aborts with
      // "SQLite: Abort due to constraint violation." Only the OpenHarmony
      // relationalStore enforces this, so the ordering bug never showed up in the
      // in-memory repository or the Node harness.
      if (!wanted()) return;
      // The reader also checks chapters opened from the bookshelf and during preloading.
      const verifyGuest = await sourceRuntime.requiresCurrentGuestAccess(mangaId);
      if (!wanted()) return;
      if (!verifyGuest && !cached.some((page: PageDescriptor): boolean => !!page.url || !!page.localUri)) {
        if (!adapter) throw new Error('来源不可用，且本章没有可用的离线页面');
        await withChapterPageRefresh(chapterId, () => adapter.getPages(this.remoteId, chapter.remoteId),
          async (pages: PageDescriptor[], isCurrent: boolean): Promise<boolean | undefined> => {
            if (!wanted() || !isCurrent) return undefined;
            if (!pages.some((page: PageDescriptor): boolean => !!page.url || !!page.localUri)) {
              throw new Error('来源未返回本章图片地址');
            }
            const chapters = await repository.listChapters(mangaId);
            if (!wanted()) return undefined;
            const existing = chapters.find((item: ChapterSummary): boolean => item.id === chapterId);
            if (existing) {
              await storeCurrentChapterPages(repository, existing, pages);
            } else {
              await this.ensureMangaRow(repository);
              if (!wanted()) return undefined;
              await storeChapterPages(repository, {
                id: chapterId, mangaId, name: chapter.name, chapterNumber: chapter.chapterNumber,
                read: false, downloaded: false, pageCount: pages.length
              }, pages);
            }
            return true;
          });
      }
      if (!wanted()) return;
      this.busyChapter = '';
      this.selectedMangaId = this.mangaId();
      this.selectedChapterId = chapterId;
      this.readerTitle = this.details.title.length > 0 ? this.details.title : this.initialTitle;
      // Keep `open` (= SourceBrowsePage.detailsOpen) TRUE here. MainPage draws the
      // reader on its Stack ABOVE the always-mounted browse tab; it does not replace
      // this detail page. Clearing `open` on the reader path would make
      // SourceBrowsePage's if/else render the list instead of the detail, so closing
      // the reader would skip this level and land straight on the source list (the
      // same bookshelf-side bug fixed in MangaDetailsPage.openChapter). Only the
      // 返回 button below (`this.open = false`) may actually exit the detail.
      this.readerOpen = true;
    }).catch((error: Error) => {
      if (!wanted()) return;
      this.busyChapter = '';
      this.failedChapter = chapter.remoteId;
      this.errorMessage = `章节图片解析失败：${error instanceof Error ? error.message : String(error)}`;
      this.detailScroller.scrollEdge(Edge.Top);
    });
  }

  @Prop tabletLayout: boolean = false;

  @Builder
  private content() {
    Column() {
      Stack({ alignContent: Alignment.BottomStart }) {
        Row({ space: 16 }) {
          Stack() {
            if (this.customCoverUri && !this.customCoverFailed) {
              Image(this.customCoverUri).width(100).height(142).borderRadius(8).objectFit(ImageFit.Cover)
                .accessibilityText('自定义封面').onError(() => { this.customCoverFailed = true; })
            } else if (isManwaCoverUri(this.details.coverUri)) {
              ManwaCoverImage({ uri: this.details.coverUri ?? '', coverWidth: 100, coverHeight: 142, radius: 8 })
            } else if (this.details.coverUri && !this.coverFailed) {
              Image(this.details.coverUri)
                .width(100)
                .height(142)
                .borderRadius(8)
                .objectFit(ImageFit.Cover)
                .backgroundColor(this.themeCardBg)
                .accessibilityText('漫画封面').onError(() => { this.coverFailed = true; })
            } else {
              Column() { Text('无封面').fontSize(12).fontColor(this.themeSubtext) }
                .width(100)
                .height(142)
                .borderRadius(8)
                .backgroundColor(this.themeCardBg)
                .justifyContent(FlexAlign.Center)
            }
          }
          .width(100).height(142)
          .accessibilityText('查看漫画封面')
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          .onClick(() => { if (!hasPageDialog()) this.coverPreviewOpen = true; })

          Column({ space: 5 }) {
            Text(this.details.title.length > 0 ? this.details.title : this.initialTitle)
              .fontSize(21).fontWeight(FontWeight.Medium).fontColor(this.themeText)
              .maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis })
              .gesture(LongPressGesture().onAction(() => {
                const text = this.details.title.length > 0 ? this.details.title : this.initialTitle;
                this.copyDetailText(text, text);
              }))
            Row({ space: 6 }) {
              Shape() {
                Path().commands(SRC_PERSON).fill(this.themeSubtext).strokeWidth(0)
              }.viewPort({ x: 0, y: 0, width: '24px', height: '24px' }).width(15).height(15)
              Text(this.details.author?.trim() || '未知作者')
                .fontSize(14).fontColor(this.themeSubtext).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            }
            .width('100%').alignItems(VerticalAlign.Center)
            .gesture(LongPressGesture().onAction(() => {
              if (this.details.author?.trim()) this.copyDetailText(this.details.author.trim(), this.details.author.trim());
            }))
            if (this.details.artist && this.details.artist.length > 0 && this.details.artist !== this.details.author) {
              Row({ space: 6 }) {
                Shape() {
                  Path().commands(SRC_BRUSH).fill(this.themeSubtext).strokeWidth(0)
                }.viewPort({ x: 0, y: 0, width: '24px', height: '24px' }).width(15).height(15)
                Text(this.details.artist)
                  .fontSize(14).fontColor(this.themeSubtext).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
              }
              .width('100%').alignItems(VerticalAlign.Center)
              .gesture(LongPressGesture().onAction(() => this.copyDetailText(this.details.artist ?? '', this.details.artist)))
            }
            Row({ space: 5 }) {
              Shape() {
                Path().commands(SRC_STATUS_CLOCK).fill(this.themeSubtext).strokeWidth(0)
              }.viewPort({ x: 0, y: 0, width: '24px', height: '24px' }).width(14).height(14)
              Text(this.details.status ? `${this.details.status} · ${this.source.name}` : this.source.name)
                .fontSize(12).fontColor(this.themeSubtext).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            }.width('100%').alignItems(VerticalAlign.Center)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 20, bottom: 12 })
        .alignItems(VerticalAlign.Bottom)
      }.width('100%').height(190)
        .onVisibleAreaChange([0, 0.01], (visible: boolean) => { this.coverHeaderVisible = visible; })

      Row() {
        Column({ space: 4 }) {
          Shape() {
            Path().commands(this.inLibrary ? SRC_FAVORITE : SRC_FAVORITE_OUTLINE)
              .fill(this.inLibrary ? this.themePrimary : this.themeSubtext).strokeWidth(0)
          }.viewPort({ x: 0, y: 0, width: '24px', height: '24px' }).width(20).height(20)
          Text(this.inLibrary ? '已在书架' : '加入书架')
            .fontSize(12)
            .fontColor(this.inLibrary ? this.themePrimary : this.themeSubtext)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .padding({ top: 10, bottom: 10, left: 4, right: 4 })
        .borderRadius(12)
        .enabled(this.loaded && !this.loading && !this.savingFavorite && !this.migrating)
        .opacity(this.loaded && !this.loading && !this.savingFavorite && !this.migrating ? 1 : 0.45)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
        .onClick(() => { this.changeLibraryMembership(); })
        if (this.catalogReady && !this.migrationOpen) {
          Column({ space: 4 }) {
            Shape() {
              Path().commands(SRC_STATUS_CLOCK).fill(this.themeSubtext).strokeWidth(0)
            }.viewPort({ x: 0, y: 0, width: '24px', height: '24px' }).width(20).height(20)
            Text('迁移进度')
              .fontSize(12)
              .fontColor(this.themeSubtext)
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .padding({ top: 10, bottom: 10, left: 4, right: 4 })
          .borderRadius(12)
          .enabled(!this.loading && !this.migrating)
          .opacity(!this.loading && !this.migrating ? 1 : 0.45)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          .onClick(() => { this.chooseMigrationOrigin(); })
        }
        if (publicWebAddress(this.details.detailUrl ?? '')) {
          Column({ space: 4 }) {
            Stack({ alignContent: Alignment.Center }) {
              Circle({ width: 18, height: 18 }).fill(Color.Transparent).stroke(this.themeSubtext).strokeWidth(1.6)
              Ellipse({ width: 9, height: 18 }).fill(Color.Transparent).stroke(this.themeSubtext).strokeWidth(1.4)
              Row().width(17).height(1.4).backgroundColor(this.themeSubtext)
            }.width(20).height(20)
            Text('WebView')
              .fontSize(12)
              .fontColor(this.themeSubtext)
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .padding({ top: 10, bottom: 10, left: 4, right: 4 })
          .borderRadius(12)
          .enabled(!this.migrationOpen && !this.migrating)
          .opacity(!this.migrationOpen && !this.migrating ? 1 : 0.45)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          .onClick(() => { this.openWebPage(); })
        }
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 4, bottom: 4 })

      if (this.usingSavedChapters) {
        Text('正在显示已保存的章节').fontSize(13).fontColor(this.themeSubtext).width('100%').padding({ left: 16, right: 16, top: 8, bottom: 4 })
      }

      if (this.errorMessage) {
        Column({ space: 10 }) {
          Text(this.errorMessage).fontSize(14).fontColor(this.themeError).textAlign(TextAlign.Center)
          Button('重试').fontSize(13).onClick(() => { this.retry(); })
        }.width('100%').padding(16)
      }

      if (this.catalogReady && this.migrationOpen) {
        Column({ space: 6 }) {
          Text('选择要迁移的内容')
            .fontSize(13).fontColor(this.themeText)
          Select(this.migrationCandidates.map((item: MangaSummary): SelectOption =>
            ({ value: `${item.title} · ${item.sourceId}` })))
            .value(this.migrationOrigin < 0 ? '选择旧收藏' :
              this.migrationCandidates[this.migrationOrigin].title)
            .enabled(!this.migrating && !this.migrationReplace)
            .onSelect((index: number) => { this.migrationOrigin = index; })
          if (this.migrationReplace) {
            Text(`将「${this.migrationCandidates[this.migrationOrigin].title}」移出书架，旧章节会保留。`)
              .fontSize(13).fontColor(this.themeSubtext).margin({ top: 4 })
            Row() {
              Checkbox().select(this.migrationRemoveDownloads).enabled(!this.migrating)
                .onChange((value: boolean) => { this.migrationRemoveDownloads = value; })
              Text('同时清理旧收藏的离线下载').fontSize(13).fontColor(this.themeText)
            }
            Row({ space: 8 }) {
              Button('确认替换').enabled(!this.migrating).onClick(() => { this.migrateReadingState(true); })
              Button('返回选项').enabled(!this.migrating).onClick(() => { this.migrationReplace = false; })
            }
            .margin({ top: 4 })
          } else {
            Row() {
              Checkbox().select(this.migrationChapters).enabled(!this.migrating)
                .onChange((value: boolean) => { this.migrationChapters = value; })
              Text('同话号的已读状态和书签').fontSize(13).fontColor(this.themeText)
            }
            Row() {
              Checkbox().select(this.migrationCategories).enabled(!this.migrating)
                .onChange((value: boolean) => { this.migrationCategories = value; })
              Text('书架分类').fontSize(13).fontColor(this.themeText)
            }
            if (this.migrationOrigin >= 0 && this.migrationCandidates[this.migrationOrigin].customCoverUri) {
              Row() {
                Checkbox().select(this.migrationCover).enabled(!this.migrating)
                  .onChange((value: boolean) => { this.migrationCover = value; })
                Text('自定义封面（覆盖目标封面）').fontSize(13).fontColor(this.themeText)
              }
            }
            Row() {
              Checkbox().select(this.migrationNotes).enabled(!this.migrating)
                .onChange((value: boolean) => { this.migrationNotes = value; })
              Text('旧收藏备注（覆盖目标备注）').fontSize(13).fontColor(this.themeText)
            }

            Row({ space: 8 }) {
              Button('复制')
                .enabled(this.migrationOrigin >= 0 && !this.migrating)
                .onClick(() => { this.migrateReadingState(false); })
              Button('替换旧收藏')
                .enabled(this.migrationOrigin >= 0 && !this.migrating)
                .onClick(() => {
                  this.migrationRemoveDownloads = false;
                  this.migrationReplace = true;
                })
              Button('取消')
                .enabled(!this.migrating)
                .onClick(() => { this.migrationOpen = false; })
            }
            .margin({ top: 4 })
          }
        }.width('100%').padding({ left: 16, right: 16, top: 8, bottom: 8 }).alignItems(HorizontalAlign.Start)
      }
      if (this.migrationNotice.length > 0) {
        Text(this.migrationNotice).fontSize(13).fontColor(this.themeText)
          .padding({ left: 16, right: 16, top: 6 })
      }

      Column({ space: 4 }) {
        if (this.details.aliases?.length) {
          Text(`别名：${this.details.aliases.join('、')}`).fontSize(13).lineHeight(19)
            .fontColor(this.themeSubtext).width('100%').maxLines(this.descriptionExpanded ? 100 : 2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        Text(this.details.description?.trim() ? this.details.description.trim() : '暂无简介')
          .fontSize(14)
          .fontColor(this.details.description?.trim() ? this.themeSubtext : '#9CA3AF')
          .lineHeight(20)
          .maxLines(this.descriptionExpanded ? 200 : 3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        if ((this.details.aliases?.length ?? 0) > 0 || (this.details.description?.trim().length ?? 0) > 60) {
          Row() {
            Shape() {
              Path().commands(this.descriptionExpanded ? SRC_CHEVRON_UP : SRC_CHEVRON_DOWN)
                .fill(this.themeSubtext).strokeWidth(0)
            }.viewPort({ x: 0, y: 0, width: '24px', height: '24px' }).width(20).height(20)
          }
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .padding({ top: 4, bottom: 2 })
          .onClick(() => { this.descriptionExpanded = !this.descriptionExpanded; })
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 4 })

      if (this.details.genres && this.details.genres.length > 0) {
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(this.details.genres, (genre: string) => {
            Text(genre)
              .fontSize(12)
              .fontColor(this.themeText)
              .backgroundColor(this.themeCardBg)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .borderRadius(8)
              .margin({ right: 6, bottom: 6 })
              .bindMenu([
                { value: '复制标签', action: () => this.copyDetailText(genre, genre) }
              ])
          }, (genre: string) => genre)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 4, bottom: 4 })
      }

    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  private chapterContent() {
    Column() {
      if (this.chapters.length > 0) {
        Row({ space: 8 }) {
          Text(`${this.visibleChapters.length} 章`)
            .fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.themeText)
          if (hasActiveChapterFilters(this.chapterPrefs) || this.excludedScanlators.length > 0) {
            Text('已筛选')
              .fontSize(12).fontColor(this.themePrimary)
          }
          Blank()
        }
        .width('100%').padding({ left: 16, right: 16, top: 12, bottom: 12 })
        .enabled(!this.selectionMode && !this.migrationOpen)
        .onClick(() => { if (!hasPageDialog()) this.prefsOpen = true; })
        BookDownloadProgress({ mangaId: this.mangaId() })
      }

      if (this.loading && this.chapters.length === 0) {
        Column({ space: 12 }) {
          LoadingProgress().width(32).height(32)
          Text('正在从来源加载…').fontSize(14).fontColor(this.themeSubtext)
        }.width('100%').padding({ top: 48, bottom: 48 })
      } else if (this.loaded && this.chapters.length === 0 && !this.errorMessage) {
        Column({ space: 12 }) {
          Text('暂无章节').fontSize(18).fontWeight(FontWeight.Medium).fontColor(this.themeText)
          Button('刷新章节').fontSize(13).onClick(() => { this.load(); })
        }.width('100%').padding({ top: 48, bottom: 48 })
      } else if (this.chapterStates.length > 0 && this.visibleChapters.length === 0) {
        Column({ space: 12 }) {
          Text('没有符合筛选条件的章节').fontSize(16).fontColor(this.themeSubtext)
          Button('清除筛选').fontSize(13).enabled(!this.savingChapterPrefs)
            .onClick(() => { this.clearChapterFilters(); })
        }.width('100%').padding({ top: 28, bottom: 28 })
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 8 })
  }

  private clearChapterFilters(): void {
    const prefs = this.chapterPrefs;
    this.saveChapterPrefs({ sortKey: prefs.sortKey, direction: prefs.direction, raw: prefs.raw,
      unread: 'DISABLED', downloaded: 'DISABLED', bookmarked: 'DISABLED' }, []);
  }

  private setChapterSort(sort: ChapterSortOption, reverse: boolean = false): void {
    const prefs = this.chapterPrefs;
    const direction = reverse ? prefs.direction === 'ASC' ? 'DESC' : 'ASC' : prefs.direction;
    this.saveChapterPrefs({ sortKey: sort.key, direction, raw: prefs.raw,
      unread: prefs.unread, downloaded: prefs.downloaded, bookmarked: prefs.bookmarked });
  }

  @Builder
  private triStateFilterRow(title: string, field: string) {
    Row({ space: 12 }) {
      Stack() {
        Column()
          .width(20).height(20).borderRadius(4)
          .border({
            width: 2,
            color: this.chapterFilterState(field) === 'DISABLED' ? this.themeSubtext : this.themePrimary
          })
          .backgroundColor(this.chapterFilterState(field) === 'DISABLED' ? Color.Transparent : this.themePrimary)
        if (this.chapterFilterState(field) === 'ENABLED_IS') {
          SymbolGlyph($r('sys.symbol.checkmark')).fontSize(13).fontColor([this.themeOnPrimary])
        } else if (this.chapterFilterState(field) === 'ENABLED_NOT') {
          SymbolGlyph($r('sys.symbol.xmark')).fontSize(12).fontColor([this.themeOnPrimary])
        }
      }.width(20).height(20)
      Text(title).fontSize(15).fontColor(this.themeText).layoutWeight(1)
      Text(this.chapterFilterState(field) === 'ENABLED_IS' ? '仅显示' : (this.chapterFilterState(field) === 'ENABLED_NOT' ? '已隐藏' : '不限'))
        .fontSize(12)
        .fontColor(this.chapterFilterState(field) === 'DISABLED' ? this.themeSubtext : this.themePrimary)
    }
    .width('100%')
    .height(48)
    .padding({ left: 16, right: 16 })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
    .onClick(() => this.cycleChapterFilter(field))
  }

  @Builder
  private chapterFilterSheet() {
    Column() {
      Row({ space: 0 }) {
        ForEach(['筛选', '排序', '显示'], (tab: string, index: number) => {
          Column() {
            Text(tab)
              .fontSize(14)
              .fontWeight(this.chapterFilterTab === index ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.chapterFilterTab === index ? this.themePrimary : this.themeSubtext)
              .padding({ top: 12, bottom: 10 })
            Divider()
              .strokeWidth(2)
              .color(this.chapterFilterTab === index ? this.themePrimary : Color.Transparent)
              .width(48)
          }
          .layoutWeight(1)
          .onClick(() => { this.chapterFilterTab = index; })
        }, (tab: string) => tab)
      }
      .width('100%')
      .border({ width: { bottom: 1 }, color: this.themeDivider })

      Scroll() {
        Column() {
          if (this.chapterFilterTab === 0) {
            this.triStateFilterRow('已下载', 'downloaded')
            this.triStateFilterRow('未读', 'unread')
            this.triStateFilterRow('已加书签', 'bookmarked')
            if (availableScanlators(this.chapterStates).length > 0) {
              Text('按扫描组筛选').fontSize(12).fontColor(this.themeSubtext).width('100%')
                .padding({ left: 16, right: 16, top: 12, bottom: 8 })
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(availableScanlators(this.chapterStates), (group: string) => {
                  Button(this.excludedScanlators.includes(group) ? `已隐藏 · ${group}` : group)
                    .fontSize(12)
                    .height(32)
                    .margin({ right: 8, bottom: 8 })
                    .backgroundColor(this.excludedScanlators.includes(group) ? '#B3261E' : this.themeCardBg)
                    .fontColor(this.excludedScanlators.includes(group) ? '#FFFFFF' : this.themeText)
                    .onClick(() => { this.toggleScanlator(group); })
                }, (group: string) => group)
              }
              .width('100%')
              .padding({ left: 16, right: 16 })
            }
          } else if (this.chapterFilterTab === 1) {
            ForEach(CHAPTER_SORT_OPTIONS, (option: ChapterSortOption) => {
              Row({ space: 12 }) {
                Text(this.chapterPrefs.sortKey === option.key ? (this.chapterPrefs.direction === 'ASC' ? '↑' : '↓') : '')
                  .fontSize(16).fontWeight(FontWeight.Bold).fontColor(this.themePrimary)
                  .width(24).textAlign(TextAlign.Center)
                Text(option.label)
                  .fontSize(15)
                  .fontColor(this.chapterPrefs.sortKey === option.key ? this.themePrimary : this.themeText)
                  .fontWeight(this.chapterPrefs.sortKey === option.key ? FontWeight.Medium : FontWeight.Normal)
                  .layoutWeight(1)
              }
              .width('100%').height(48).padding({ left: 16, right: 16 })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
              .onClick(() => {
                if (this.chapterPrefs.sortKey === option.key) this.setChapterSort(option, true);
                else this.setChapterSort(option, false);
              })
            }, (option: ChapterSortOption) => `${option.key}:${this.chapterPrefs.sortKey}:${this.chapterPrefs.direction}`)
          } else {
            ForEach([false, true], (useNumber: boolean) => {
              Row({ space: 12 }) {
                Radio({ value: useNumber ? 'number' : 'title', group: 'sourceChapterDisplayMode' })
                  .checked(this.displaysChapterNumber() === useNumber)
                  .onChange((isChecked: boolean) => {
                    if (isChecked) this.setChapterNumberDisplay(useNumber);
                  })
                Text(useNumber ? '章节编号' : '章节标题')
                  .fontSize(15).fontColor(this.themeText).layoutWeight(1)
              }
              .width('100%').height(48).padding({ left: 16, right: 16 })
              .onClick(() => this.setChapterNumberDisplay(useNumber))
            }, (useNumber: boolean) => `${useNumber}:${this.displaysChapterNumber()}`)
          }
          if (hasActiveChapterFilters(this.chapterPrefs) || this.excludedScanlators.length > 0) {
            Row() {
              Button('重置筛选', { type: ButtonType.Normal })
                .fontSize(13)
                .height(36)
                .padding({ left: 16, right: 16 })
                .borderRadius(18)
                .backgroundColor(this.themeCardBg)
                .fontColor(this.themePrimary)
                .onClick(() => { this.clearChapterFilters(); })
            }.width('100%').padding({ left: 16, right: 16, top: 8, bottom: 16 })
          }
        }.width('100%').padding({ top: 4, bottom: 20 })
      }.flexShrink(1).width('100%').align(Alignment.Top)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }
    .width('100%').height(LayoutPolicy.wrapContent).backgroundColor(this.themeBg)
    .enabled(!this.savingChapterPrefs)
  }

  @Builder
  private coverPreviewOverlay() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%').height('100%')
        .backgroundColor('#EB000000')
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
        .onClick(() => { this.coverPreviewOpen = false; })
      Column() {
        if (this.customCoverUri && !this.customCoverFailed) {
          Image(this.customCoverUri)
            .width('86%').constraintSize({ maxHeight: '72%' }).objectFit(ImageFit.Contain).borderRadius(12)
        } else if (isManwaCoverUri(this.details.coverUri)) {
          ManwaCoverImage({ uri: this.details.coverUri ?? '', coverWidth: 260, coverHeight: 370, radius: 12 })
        } else if (this.details.coverUri && !this.coverFailed) {
          Image(this.details.coverUri)
            .width('86%').constraintSize({ maxHeight: '72%' }).objectFit(ImageFit.Contain).borderRadius(12)
        } else {
          Column() {
            Text('无封面').fontSize(16).fontColor('#CBD5E1')
          }
          .width(220).height(312).borderRadius(12)
          .justifyContent(FlexAlign.Center)
          .backgroundColor('#1E293B')
        }
      }
      .width('100%').height('100%')
      .justifyContent(FlexAlign.Center)
      .onClick(() => { this.coverPreviewOpen = false; })

      Row({ space: 12 }) {
        Button('关闭', { type: ButtonType.Normal })
          .fontSize(14).height(40).padding({ left: 18, right: 18 }).borderRadius(20)
          .backgroundColor('#2B2930').fontColor('#FFFFFF')
          .onClick(() => { this.coverPreviewOpen = false; })
      }
      .margin({ bottom: 32 + this.bottomInset })
    }
    .width('100%').height('100%')
    .transition(pageMotion())
  }

  private displaysChapterNumber(): boolean {
    return (parseChapterFlags(this.chapterPrefs.raw) & CHAPTER_DISPLAY_MASK) === CHAPTER_DISPLAY_NUMBER;
  }

  private setChapterNumberDisplay(enabled: boolean): void {
    const flags = parseChapterFlags(this.chapterPrefs.raw) & ~CHAPTER_DISPLAY_MASK;
    this.saveChapterPrefs(decodeChapterPrefs(String(flags | (enabled ? CHAPTER_DISPLAY_NUMBER : 0))));
  }

  @Builder
  private chapterRow(chapter: ChapterSummary) {
    Column() {
      Row() {
        Column() {
          Row({ space: 4 }) {
            if (!chapter.read) Circle().width(8).height(8).fill(this.themePrimary)
            if (chapter.bookmark) {
              SymbolGlyph($r('sys.symbol.bookmark_fill')).fontSize(16).fontColor([this.themePrimary]).accessibilityText('已添加书签')
            }
            Text(this.displaysChapterNumber() && Number.isFinite(chapter.chapterNumber) && chapter.chapterNumber >= 0 ?
              `第 ${chapter.chapterNumber} 话` : chapter.name).fontSize(14)
              .fontColor(chapter.read ? this.themeSubtext : this.themeText)
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
          }.width('100%')
          if (this.chapterIdIsOpening(chapter.id) || this.chapterSubtitle(chapter)) {
            Text(this.chapterIdIsOpening(chapter.id) ? '正在解析图片…' : this.chapterSubtitle(chapter))
              .fontSize(12).fontColor(this.chapterIdIsOpening(chapter.id) ? this.themePrimary : this.themeSubtext)
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).margin({ top: 4 })
          }
        }.alignItems(HorizontalAlign.Start).justifyContent(FlexAlign.Center).height('100%').layoutWeight(1)
          .priorityGesture(LongPressGesture().onAction(() => { this.longPressChapter(chapter); }))
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
          .onClick(() => {
            if (this.selectionMode) this.toggleChapterSelection(chapter);
            else {
              const remote = this.remoteChapter(chapter.id);
              if (remote) this.openChapter(remote);
            }
          })
        if (this.selectionMode) {
          Checkbox().select(this.selectedChapters.includes(chapter.id))
            .enabled(!this.editingChapters && (this.selectionMode !== 'download' || !chapter.downloaded))
            .accessibilityText(`选择${chapter.name}`)
            .onChange((selected: boolean) => {
              if (selected !== this.selectedChapters.includes(chapter.id)) this.toggleChapterSelection(chapter);
            })
        } else if (this.chapterIdIsOpening(chapter.id)) {
          LoadingProgress().width(20).height(20)
        } else {
          Stack() {
            if (this.chapterDownloadProgress(chapter).length > 0) {
              Text(this.chapterDownloadProgress(chapter)).fontSize(12).fontColor(this.themePrimary)
            } else {
              Shape() {
                Path().commands(chapter.downloaded ? SRC_DOWNLOAD_DONE : SRC_DOWNLOAD_IDLE)
                  .fill(chapter.downloaded ? this.themePrimary : this.themeSubtext)
                  .strokeWidth(0)
              }.viewPort({ x: 0, y: 0, width: '24px', height: '24px' }).width(24).height(24)
            }
          }
            .width(43).height(43)
            .accessibilityText(chapter.downloaded ? '已下载' : `下载 ${this.chapterDownloadProgress(chapter)}`.trim())
            .accessibilityDescription(chapterDownloadStatusText(chapter, this.downloadTasks, this.downloadWaitingForWifi))
            .enabled(!this.editingChapters && !this.migrationOpen)
            .bindMenu([
              { value: '下载', enabled: !chapter.downloaded, action: () => { this.enqueueChapters('all', [chapter.id]); } },
              { value: '删除离线副本', enabled: chapter.downloaded, action: () => { this.confirmRemoveDownloads([chapter]); } }
            ])
        }
      }
      .width('100%').height(62).padding({ left: 16, right: 12 })
      .backgroundColor(this.selectedChapters.includes(chapter.id) ? this.themeHighlight : this.themeShellBg)
      Divider().color(this.themeDivider)
    }.width('100%')
  }

  private chapterIdIsOpening(id: string): boolean {
    return this.busyChapter.length > 0 && id === `${this.mangaId()}#${this.busyChapter}`;
  }

  private chapterDownloadProgress(chapter: ChapterSummary): string {
    if (chapter.downloaded) return '';
    return chapterDownloadLabel(this.downloadTasks.find((task: DownloadTask): boolean => task.chapterId === chapter.id));
  }

  private chapterSubtitle(chapter: ChapterSummary): string {
    const parts: string[] = [];
    const date = new Date(uploadTimestamp(chapter) ?? NaN);
    if (Number.isFinite(date.getTime())) parts.push(date.toLocaleDateString());
    const downloadStatus = chapterDownloadStatusText(chapter, this.downloadTasks, this.downloadWaitingForWifi);
    if (downloadStatus) parts.push(downloadStatus);
    if (chapter.scanlator) parts.push(chapter.scanlator);
    return parts.join(' · ');
  }

  @Builder
  private chapterActions(selected: ChapterSummary[]) {
    Scroll() {
      Row({ space: 6 }) {
        if (this.selectionMode === 'read') {
          if (selected.some((chapter: ChapterSummary): boolean => !chapter.bookmark)) {
            Button('添加书签').fontSize(12).onClick(() => { this.updateSelected('bookmark', true); })
          } else {
            Button('取消书签').fontSize(12).onClick(() => { this.updateSelected('bookmark', false); })
          }
          if (selected.some((chapter: ChapterSummary): boolean => !chapter.read)) {
            Button('标记已读').fontSize(12).onClick(() => { this.updateSelected('read', true); })
          }
          if (selected.some((chapter: ChapterSummary): boolean =>
            chapter.read || (chapter.lastPageRead ?? 0) > 0 || chapter.id === this.savedChapterId)) {
            Button('标记未读').fontSize(12).onClick(() => { this.updateSelected('read', false); })
          }
          if (selected.some((chapter: ChapterSummary): boolean => chapter.downloaded)) {
            Button('删除离线副本').fontSize(12).onClick(() => { this.confirmRemoveDownloads(selected); })
          }
        }
        if (selected.some((chapter: ChapterSummary): boolean => !chapter.downloaded)) {
          Button('下载所选').fontSize(12).onClick(() => { this.enqueueChapters('all', this.selectedChapters.slice()); })
        }
      }.enabled(!this.editingChapters).padding({ left: 12, right: 12, top: 8, bottom: 8 })
    }
    .width('100%')
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .backgroundColor(this.themeCardBg)
    .safeAreaPadding({ bottom: this.bottomInset })
    .border({ width: { top: 1 }, color: this.themeDivider })
  }

  @Builder
  private sourceWebPage() {
    Column() {
      Row({ space: 8 }) {
        Button('‹').fontSize(26).width(48).height(48).padding(0)
          .backgroundColor(Color.Transparent).fontColor(this.themeText).accessibilityText('返回')
          .onClick(() => { this.handleBack(); })
        Column({ space: 2 }) {
          Text('WebView').fontSize(18).fontWeight(FontWeight.Medium).fontColor(this.themeText)
          Text(this.webDisplayedAddress).fontSize(12).fontColor(this.themeSubtext).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      }.width('100%').height(56).padding({ right: 12 })
      Progress({ value: this.webProgress, total: 100, type: ProgressType.Linear })
        .width('100%').height(3).style({ strokeWidth: 3 })
        .visibility(this.webLoading ? Visibility.Visible : Visibility.Hidden)
        .accessibilityText('正在加载 WebView').accessibilityDescription('正在加载 WebView')
      if (this.webFailed) {
        Row({ space: 12 }) {
          Text('WebView 加载失败').fontColor(this.themeError)
          Button('重试').fontSize(12).onClick(() => {
            if (!this.webAddress) return;
            this.webProgress = 0;
            this.webFailed = false;
            this.webLoading = true;
            try {
              this.webController.refresh();
            } catch (_) {
              this.webLoading = false;
              this.webFailed = true;
            }
          })
        }.padding(12)
      }
      Web({ src: this.webAddress, controller: this.webController, incognitoMode: true })
        .width('100%').layoutWeight(1).fileAccess(false).mixedMode(MixedMode.None)
        .domStorageAccess(publicWebUsesDomStorage(this.webAddress))
        .onLoadIntercept((event) => event !== undefined && event.data.isMainFrame() &&
          !publicWebAddress(event.data.getRequestUrl()))
        .onProgressChange((event) => {
          this.webProgress = event.newProgress;
          if (this.webProgress >= 100) this.webLoading = false;
        })
        .onInterceptRequest((event) => {
          if (event?.request.isMainFrame()) {
            this.webProgress = 0;
            this.webLoading = true;
            this.webFailed = false;
          }
          return null;
        })
        .onRefreshAccessedHistory((event) => {
          if (event.isMainFrame !== false) this.webDisplayedAddress = publicWebAddress(event.url);
        })
        .onPageEnd(() => { this.webLoading = false; })
        .onRenderExited(() => { this.webLoading = false; this.webFailed = true; })
        .onErrorReceive((event) => {
          if (event?.request.isMainFrame()) { this.webLoading = false; this.webFailed = true; }
        })
        .onHttpErrorReceive((event) => {
          if (event?.request.isMainFrame()) { this.webLoading = false; this.webFailed = true; }
        })
    }.width('100%').height('100%').backgroundColor(this.themeBg)
    .transition(pageMotion())
  }

  @Builder
  private detailPage() {
    Column() {
      Row() {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r(this.selectionMode ? 'sys.symbol.xmark' : 'sys.symbol.arrow_left'))
            .fontSize(22).fontColor([this.themeText])
        }
          .width(48).height(48).backgroundColor(Color.Transparent)
          .accessibilityText(this.selectionMode ? '退出多选' : '返回')
          .onClick(() => { this.handleBack(); })
        if (this.selectionMode) {
          Text(`已选 ${this.selectedChapters.length} 章`).fontSize(18).fontWeight(FontWeight.Medium).fontColor(this.themeText)
          Blank()
          Button('全选', { type: ButtonType.Normal }).fontSize(14).height(48)
            .backgroundColor(Color.Transparent).fontColor(this.themePrimary)
            .onClick(() => { this.chooseVisibleChapters(false); })
          Button('反选', { type: ButtonType.Normal }).fontSize(14).height(48)
            .backgroundColor(Color.Transparent).fontColor(this.themePrimary)
            .onClick(() => { this.chooseVisibleChapters(true); })
        } else {
          Blank()
          if (this.chapterStates.length > 0) {
            Button({ type: ButtonType.Circle }) {
              SymbolGlyph($r('sys.symbol.arrow_down_to_line')).fontSize(22).fontColor([this.themeText])
            }
              .width(47).height(51).backgroundColor(Color.Transparent)
              .accessibilityText('批量下载').enabled(!this.loading && !this.migrationOpen && !this.editingChapters)
              .bindMenu(this.downloadBatchMenu())
            Button({ type: ButtonType.Circle }) {
              Shape() {
                Path().commands(SRC_FILTER)
                  .fill(hasActiveChapterFilters(this.chapterPrefs) || this.excludedScanlators.length > 0 ? this.themePrimary : this.themeText)
                  .strokeWidth(0)
              }.viewPort({ x: 0, y: 0, width: '24px', height: '24px' }).width(22).height(22)
            }
              .width(44).height(48).backgroundColor(Color.Transparent)
              .accessibilityText('排序筛选').enabled(!this.loading && !this.migrationOpen)
              .onClick(() => { if (!hasPageDialog()) this.prefsOpen = true; })
              .bindSheet($$this.prefsOpen, this.chapterFilterSheet(), pageSheetOptions({
                height: SheetSize.FIT_CONTENT,
                title: { title: '章节筛选与排序' },
                backgroundColor: this.themeBg
              }, 'sourceChapterFilters', () => { this.prefsOpen = false; }))
          }
          Button({ type: ButtonType.Circle }) {
            Shape() {
              Path().commands(SRC_MORE).fill(this.themeText).strokeWidth(0)
            }.viewPort({ x: 0, y: 0, width: '24px', height: '24px' }).width(22).height(22)
          }
            .width(44).height(48).backgroundColor(Color.Transparent)
            .accessibilityText('漫画菜单')
            .bindMenu([
              { value: '刷新章节', enabled: !this.loading && !this.migrationOpen && !this.migrating && !this.savingFavorite && !this.busyChapter,
                action: () => { this.load(); } },
              { value: '从旧收藏迁移', enabled: this.catalogReady && !this.loading && !this.migrating,
                action: () => { this.chooseMigrationOrigin(); this.detailScroller.scrollEdge(Edge.Top); } },
              { value: '移出书架', enabled: this.inLibrary && !this.loading && !this.migrating && !this.savingFavorite,
                action: () => { this.changeLibraryMembership(); } }
            ])
        }
      }.width('100%').height(56).padding({ left: 4, right: 8 })

      if (this.chapterNotice) {
        Text(this.chapterNotice).fontSize(13).fontColor(this.themeText)
          .width('calc(100% - 32vp)').padding(10).backgroundColor(this.themeCardBg).borderRadius(8).margin({ top: 8 })
      }
      Stack({ alignContent: Alignment.BottomEnd }) {
        Refresh({ refreshing: this.loading }) {
          Row() {
            if (this.tabletLayout) {
              Scroll() { this.content() }
                .width('40%').constraintSize({ maxWidth: 450 }).height('100%').align(Alignment.Top)
                .contentEndOffset(this.bottomInset)
                .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
            }
            List({ scroller: this.detailScroller }) {
              ListItem() {
                Column() {
                  if (!this.tabletLayout) this.content()
                  this.chapterContent()
                }.width('100%')
              }
              if (this.chapters.length > 0) {
                LazyForEach(this.chapterRows, (chapter: ChapterSummary) => {
                  ListItem() { this.chapterRow(chapter) }
                }, (chapter: ChapterSummary) =>
                  `${chapter.id}:${chapter.read}:${chapter.bookmark}:${chapter.downloaded}:${chapter.name}:${chapter.chapterNumber}:` +
                  `${chapter.dateUpload ?? ''}:${chapter.scanlator ?? ''}:${this.displaysChapterNumber()}`)
              }
              ListItem() { Column().height(80) }
            }.layoutWeight(1).height('100%').cachedCount(4)
              .contentEndOffset(this.selectionMode && this.selectedChapters.length > 0 ? 0 : this.bottomInset)
              .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
              .onDidScroll(() => {
                const offset = this.detailScroller.currentOffset().yOffset;
                this.coverScrollProgress = Math.max(0, Math.min(1, offset / 64));
                if (!this.readButtonCompact && offset > 24) this.readButtonCompact = true;
              })
              .onReachStart(() => {
                this.coverScrollProgress = 0;
                this.readButtonCompact = false;
              })
          }.width('100%').height('100%')
        }.width('100%').height('100%')
        .pullToRefresh(!this.loading && !this.migrationOpen && !this.migrating && !this.savingFavorite && !this.busyChapter &&
          !this.selectionMode && !this.editingChapters)
        .onRefreshing(() => { this.load(); })

        if (!this.migrationOpen && !this.selectionMode && this.nextChapter()) {
          ChapterReadButton({
            compact: this.readButtonCompact,
            busy: this.busyChapter.length > 0,
            resume: this.savedChapterId.length > 0,
            gripActive: this.open && !this.readerOpen && !this.webAddress && !this.coverPreviewOpen && !this.prefsOpen,
            onRead: (): void => {
              const chapter = this.nextChapter();
              if (chapter) this.openChapter(chapter);
            }
          })
        }
      }.width('100%').layoutWeight(1)
      if (this.selectionMode && this.selectedChapters.length > 0) this.chapterActions(this.selectedRows())
    }.width('100%').height('100%')
      .visibility(this.webAddress ? Visibility.Hidden : Visibility.Visible)
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      if (!this.readerOpen && !this.webAddress && !this.coverPreviewOpen) {
        DetailCoverBackdrop({
          uri: this.customCoverUri && !this.customCoverFailed ? this.customCoverUri :
            this.coverFailed ? '' : (this.details.coverUri ?? ''),
          visibilityFactor: this.coverHeaderVisible ? 1 - this.coverScrollProgress : 0
        })
      }
      this.detailPage()
      if (this.webAddress) this.sourceWebPage()
      if (this.coverPreviewOpen) this.coverPreviewOverlay()
    }.width('100%').height(LayoutPolicy.matchParent).backgroundColor(this.themeBg)
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
  }
}
