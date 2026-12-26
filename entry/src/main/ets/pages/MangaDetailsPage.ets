import { pageMotion } from './components/PageMotion';
import { showPageAlert, hasPageDialog, pageSheetOptions } from './components/PageDialogs';
import { syncMarkedReadFromPage } from './components/TrackingProgressPrompt';
import { webview } from '@kit.ArkWeb';
import pasteboard from '@ohos.pasteboard';
import { pickMangaCover } from '../core/library/CustomMangaCover';
import { ManwaCoverImage } from './components/ManwaCoverImage';
import { isManwaCoverUri } from '../core/source/ManwaPageFormat';
import type { SourceCatalogEntry } from '../core/source/SourceCatalog';
import { common } from '@kit.AbilityKit';
import { uniformTypeDescriptor } from '@kit.ArkData';
import { systemShare } from '@kit.ShareKit';
import { publicWebAddress, publicWebUsesDomStorage } from '../core/source/rules/LegadoHttp';
import { LegadoSourceAdapter } from '../core/source/rules/LegadoSourceAdapter';
import { LEMOON_ORIGIN, lemoonComicId } from '../core/source/rules/LemoonPublic';
import { namiComiWebAddress } from '../core/source/rules/NamiComiPublic';
import { MAX_RELEASE_INTERVAL, recordReleaseSync, saveReleaseInterval } from '../core/data/ReleasePrediction';
import { backDispatcher } from '../core/navigation/BackDispatcher';
import type { BackupTracking } from '../core/backup/BackupCodec';
import { MangaUpdatesSeries, mangaUpdatesRuntime } from '../core/tracking/MangaUpdatesRuntime';
import { exportChapterCbz } from '../core/reader/ChapterCbzExport';
import { ChapterSummary, DownloadTask, LibraryCategory, MangaBackupDetails, MangaSummary, ReaderProgress } from '../core/domain/Models';
import { downloadRuntime } from '../core/reader/DownloadRuntime';
import { chapterDownloadLabel, chapterDownloadStatusText, hasUnreflectedCompletedDownload } from '../core/reader/DownloadPolicy';
import { BookDownloadProgress } from './components/BookDownloadProgress';
import { summarizeCategoryState, toggleCategory } from '../core/library/CategoryAssignment';
import {
  CHAPTER_SORT_OPTIONS, ChapterPrefs, ChapterSortDirection, ChapterSortKey, ChapterSortOption, TriState,
  DEFAULT_CHAPTER_PREFS, chapterPrefsSummary, decodeChapterPrefs, encodeChapterPrefs, hasActiveChapterFilters,
  CHAPTER_DISPLAY_MASK, CHAPTER_DISPLAY_NUMBER, parseChapterFlags
} from '../core/library/ChapterFlags';
import { arrangeChapters, chapterSortHint, uploadTimestamp } from '../core/library/ChapterSort';
import { activeExcludedScanlators, availableScanlators, filterExcludedScanlators, scanlatorFilterSummary } from '../core/library/ScanlatorFilter';
import { LibraryRepository } from '../core/library/LibraryRepository';
import { ChapterReadTarget, libraryRuntime } from '../core/data/LibraryRuntime';
import { applyRemoteMangaDisplay, remoteChapterMetadata, SourceRefresh } from '../core/data/LibraryUpdateRuntime';
import { updatesPreferences } from '../core/data/UpdatesPreferences';
import { adapterSupports, SourceAdapter, SourceChapter } from '../core/source/SourceAdapterContracts';
import { sourceRuntime } from '../core/source/SourceRuntime';
import { localComicImportRuntime } from '../core/reader/LocalComicImportRuntime';
import { BatchDownloadMode, batchDownloadCandidates, continueChapter } from '../core/reader/ChapterNavigation';
import { ChapterReadButton } from './components/ChapterReadButton';
import { ChapterListDataSource } from './components/ChapterListDataSource';
import { DetailCoverBackdrop } from './components/DetailCoverBackdrop';

const DETAIL_TOOLBAR_HEIGHT: number = 56;
const RELEASE_INTERVAL_OPTIONS: string[] = new Array<number>(MAX_RELEASE_INTERVAL + 1).fill(0)
  .map((_: number, index: number): string => index === 0 ? '默认' : String(index));
const DETAIL_FAVORITE: string = 'M12 21.35 10.55 20.03C5.4 15.36 2 12.28 2 8.5 2 5.42 4.42 3 7.5 3c1.74 0 3.41.81 4.5 2.09C13.09 3.81 14.76 3 16.5 3 19.58 3 22 5.42 22 8.5c0 3.78-3.4 6.86-8.55 11.54z';
const DETAIL_FAVORITE_OUTLINE: string = 'M16.5 3c-1.74 0-3.41.81-4.5 2.09C10.91 3.81 9.24 3 7.5 3 4.42 3 2 5.42 2 8.5c0 3.78 3.4 6.86 8.55 11.54L12 21.35l1.45-1.32C18.6 15.36 22 12.28 22 8.5 22 5.42 19.58 3 16.5 3zM12 18.55l-.1-.1C7.14 14.14 4 11.28 4 8.5 4 6.5 5.5 5 7.5 5c1.54 0 3.04.99 3.57 2.36h1.87C13.46 5.99 14.96 5 16.5 5 18.5 5 20 6.5 20 8.5c0 2.78-3.14 5.64-7.9 9.95z';
const DETAIL_PREDICTION: string = 'M6 2v6h.01L10 12l-3.99 4H6v6h12v-6h-.01L14 12l3.99-4H18V2zM16 16.5V20H8v-3.5l4-4zM12 11.5l-4-4V4h8v3.5z';
const DETAIL_TRACKING: string = 'M12 4V1L8 5l4 4V6c3.31 0 6 2.69 6 6 0 1.01-.25 1.97-.7 2.8l1.46 1.46A7.93 7.93 0 0 0 20 12c0-4.42-3.58-8-8-8zM6.7 9.2 5.24 7.74A7.93 7.93 0 0 0 4 12c0 4.42 3.58 8 8 8v3l4-4-4-4v3c-3.31 0-6-2.69-6-6 0-1.01.25-1.97.7-2.8z';
const DETAIL_WEB: string = 'M12 2.5 A9.5 9.5 0 1 0 12 21.5 A9.5 9.5 0 1 0 12 2.5 M2.8 12 L21.2 12 M4.5 7.5 L19.5 7.5 M4.5 16.5 L19.5 16.5 M12 2.5 C8.5 6.5 8.5 17.5 12 21.5 M12 2.5 C15.5 6.5 15.5 17.5 12 21.5';
const DETAIL_TRACKED: string = 'M9 16.17 4.83 12l-1.42 1.41L9 19 21 7l-1.41-1.41z';
const DETAIL_PERSON: string = 'M12 12c2.21 0 4-1.79 4-4s-1.79-4-4-4-4 1.79-4 4 1.79 4 4 4zm0 2c-2.67 0-8 1.34-8 4v2h16v-2c0-2.66-5.33-4-8-4z';
const DETAIL_BRUSH: string = 'M7 14c-1.66 0-3 1.34-3 3 0 1.31-1.16 2-2 2 .92 1.22 2.49 2 4 2 2.21 0 4-1.79 4-4 0-1.66-1.34-3-3-3zm13.71-9.37-1.34-1.34a.996.996 0 0 0-1.41 0L9 12.25 11.75 15l8.96-8.96a.996.996 0 0 0 0-1.41z';
const DETAIL_FILTER: string = 'M3 6h18v2H3V6m3 5h12v2H6v-2m4 5h4v2h-4v-2z';
const DETAIL_MORE: string = 'M12 4 A2 2 0 1 0 12 8 A2 2 0 1 0 12 4 Z M12 10 A2 2 0 1 0 12 14 A2 2 0 1 0 12 10 Z M12 16 A2 2 0 1 0 12 20 A2 2 0 1 0 12 16 Z';
const DETAIL_CHEVRON_DOWN: string = 'M7.41 8.59 12 13.17l4.59-4.58L18 10l-6 6-6-6z';
const DETAIL_CHEVRON_UP: string = 'M7.41 15.41 12 10.83l4.59 4.58L18 14l-6-6-6 6z';
const DETAIL_DOWNLOAD_DONE: string = 'M12 2C6.48 2 2 6.48 2 12s4.48 10 10 10 10-4.48 10-10S17.52 2 12 2zm-2 15-5-5 1.41-1.41L10 14.17l7.59-7.59L19 8l-9 9z';
const DETAIL_DOWNLOAD_IDLE: string = 'M12 4c4.41 0 8 3.59 8 8s-3.59 8-8 8-8-3.59-8-8 3.59-8 8-8m0-2C6.48 2 2 6.48 2 12s4.48 10 10 10 10-4.48 10-10S17.52 2 12 2zm1 10V8h-2v4H8l4 4 4-4h-3z';
const DETAIL_STATUS_ICONS: string[] = [
  'M12 2C6.48 2 2 6.48 2 12s4.48 10 10 10 10-4.48 10-10S17.52 2 12 2zm0 18c-4.42 0-8-3.58-8-8 0-1.85.63-3.55 1.69-4.9L16.9 18.31A7.902 7.902 0 0 1 12 20zm6.31-3.1L7.1 5.69A7.902 7.902 0 0 1 12 4c4.42 0 8 3.58 8 8 0 1.85-.63 3.55-1.69 4.9z',
  'M11.99 2C6.47 2 2 6.48 2 12s4.47 10 9.99 10C17.52 22 22 17.52 22 12S17.52 2 11.99 2zM12 20c-4.42 0-8-3.58-8-8s3.58-8 8-8 8 3.58 8 8-3.58 8-8 8zm.5-13H11v6l5.25 3.15.75-1.23-4.5-2.67z',
  'M18 7l-1.41-1.41-6.34 6.34 1.41 1.41L18 7zm4.24-1.41L11.66 16.17 7.48 12l-1.41 1.41L11.66 19l12-12-1.42-1.41zM.41 13.41L6 19l1.41-1.41L1.83 12 .41 13.41z',
  'M11.8 10.9c-2.27-.59-3-1.2-3-2.15 0-1.09 1.01-1.85 2.7-1.85 1.78 0 2.44.85 2.5 2.1h2.21c-.07-1.72-1.12-3.3-3.21-3.81V3h-3v2.16c-1.94.42-3.5 1.68-3.5 3.61 0 2.31 1.91 3.46 4.7 4.13 2.5.6 3 1.48 3 2.41 0 .69-.49 1.79-2.7 1.79-2.06 0-2.87-.92-2.98-2.1h-2.2c.12 2.19 1.76 3.42 3.68 3.83V21h3v-2.15c1.95-.37 3.5-1.5 3.5-3.55 0-2.84-2.43-3.81-4.7-4.4z',
  'M9 16.17 4.83 12l-1.42 1.41L9 19 21 7l-1.41-1.41z',
  'M19 6.41 17.59 5 12 10.59 6.41 5 5 6.41 10.59 12 5 17.59 6.41 19 12 13.41 17.59 19 19 17.59 13.41 12z',
  'M6 19h4V5H6v14zm8-14v14h4V5h-4z'
];

@Component
export struct MangaDetailsPage {
  @Prop title: string = '漫画详情';
  @Prop favorite: boolean = false;
  @StorageProp('pref_hideMissingChapters') private hideMissingChapters: boolean = false;
  @StorageProp('pref_chapterSwipeStartAction') private chapterSwipeStartAction: string = '标为已读/未读';
  @StorageProp('pref_chapterSwipeEndAction') private chapterSwipeEndAction: string = '切换书签';
  onFavoriteChanged: (favorite: boolean) => void = () => {};
  @State private savingFavorite: boolean = false;
  @State private intervalOpen: boolean = false;
  @State private intervalEditable: boolean = false;
  @State private intervalBusy: boolean = false;
  @State private intervalDraft: number = 0;
  @State private currentInterval: number = 0;
  @State private nextReleaseAt: number = 0;
  @Prop coverUri: string = '';
  onRemoteDisplayChanged: (title: string, coverUri: string, metadata: MangaBackupDetails | undefined) => void = () => {};
  @Prop customCover: string = '';
  onCoverChanged: (uri: string) => void = () => {};
  @State private currentCustomCover: string = '';
  @State private customCoverBusy: boolean = false;
  @State private customCoverFailed: boolean = false;
  @Prop metadata: MangaBackupDetails | undefined = undefined;
  @State private metadataOpen: boolean = false;
  @StorageProp('downloadProgressTasks') @Watch('onDownloadTasksChanged') private downloadTasks: DownloadTask[] = [];
  @StorageProp('downloadWaitingForWifi') private downloadWaitingForWifi: boolean = false;
  @State private coverFailed: boolean = false;
  @State private sourceLabel: string = '';
  @Prop mangaId: string = '';
  @State private chapterList: ChapterSummary[] = [];
  @State private loadingChapters: boolean = false;
  @State private chapterLoadError: string = '';
  @State private trackingOpen: boolean = false;
  @State private trackingBusy: boolean = false;
  @State private trackingSignedIn: boolean = false;
  @State private trackingBinding: BackupTracking | undefined = undefined;
  @State private trackingQuery: string = '';
  @State private trackingResults: MangaUpdatesSeries[] = [];
  @State private trackingNotice: string = '';
  @State private refreshing: boolean = false;
  @State private exportingCbz: boolean = false;
  @State private notice: string = '';
  @State private refreshNotice: string = '';
  private refreshNoticeTimer: number = -1;
  @State private notesOpen: boolean = false;
  @State private notesBusy: boolean = false;
  @State private notesDraft: string = '';
  @State private savedNotes: string = '';
  @State private deletingOffline: boolean = false;
  @State private batchDownloading: boolean = false;
  @State private chapterSelection: string = '';
  @State private savingSelectedRead: boolean = false;
  @State private selectedChapters: string[] = [];
  @State private removingCbz: boolean = false;
  @State private savedChapterId: string = '';
  @State private savedPageIndex: number = 0;
  @State private hasSavedPageOffset: boolean = false;
  @State private openingReading: boolean = false;
  @State private categories: LibraryCategory[] = [];
  @State private categoryIds: string[] = [];
  @State private pendingCategoryIds: string[] = [];
  @State private categoryHint: string = '';
  @State private categoryPanelOpen: boolean = false;
  @State private categoriesLoaded: boolean = false;
  // Chapter list ordering/filtering, backed by upstream's `chapterFlags` bit
  // field. `visibleChapters` is derived: it must be recomputed whenever either
  // the prefs or the chapter rows change, never mutated in place.
  @State private prefs: ChapterPrefs = DEFAULT_CHAPTER_PREFS;
  @State private visibleChapters: ChapterSummary[] = [];
  private readonly chapterRows: ChapterListDataSource = new ChapterListDataSource();
  @State private missingChapterCount: number = 0;
  private readonly missingBeforeNumber: Map<number, number> = new Map();
  @State private sortPanelOpen: boolean = false;
  @State private chapterFilterTab: number = 0;
  @State private coverPreviewOpen: boolean = false;
  @State private sortHint: string = '';
  // Scanlator exclusions are a separate, per-manga set (upstream's own
  // `excluded_scanlators` table), not part of the `chapterFlags` bit field.
  @State private excludedScanlators: string[] = [];
  @State private scanlatorHint: string = '';
  @Link detailsOpen: boolean;
  @Prop detailForeground: boolean = true;
  @Link @Watch('onReaderChanged') readerOpen: boolean;
  @Link selectedChapterId: string;
  @Prop tabletLayout: boolean = false;
  @StorageProp('appImagesInDescription') private imagesInDescription: boolean = true;
  @StorageProp('appBottomInset') private bottomInset: number = 0;
  @StorageProp('appThemeSuccess') private themeSuccess: string = '#126735';
  @StorageProp('appThemeError') private themeError: string = '#AD241D';
  @StorageProp('appThemeBg') private themeBg: string = '#FFFBFE';
  @StorageProp('appSideCutoutInsets') private sideCutoutInsets: Padding = {};
  @StorageProp('appThemeShellBg') private themeShellBg: string = '#FFFBFE';
  @StorageProp('appThemeCardBg') private themeCardBg: string = '#F3EDF7';
  @StorageProp('appThemePrimary') private themePrimary: string = '#6750A4';
  @StorageProp('appThemeOnPrimary') private themeOnPrimary: string = '#FFFFFF';
  @StorageProp('appThemePrimaryContainer') private themePrimaryContainer: string = '#EADDFF';
  @StorageProp('appThemeHighlight') private themeHighlight: string = '#EADDFF';
  @StorageProp('appThemeText') private themeText: string = '#1D1B20';
  @StorageProp('appThemeSubtext') private themeSubtext: string = '#49454F';
  @StorageProp('appThemeDivider') private themeDivider: string = '#ECE9EF';
  @Link chapterScrollIndex: number;
  onMigrate: () => void = () => {};
  @State private sharing: boolean = false;
  @State private webAddress: string = '';
  @State private webDisplayedAddress: string = '';
  @State private webProgress: number = 0;
  @State private webLoading: boolean = false;
  @State private webFailed: boolean = false;
  @State private openingWeb: boolean = false;
  private webRequest: number = 0;
  private readonly webController: webview.WebviewController = new webview.WebviewController();
  private readonly repository: LibraryRepository = libraryRuntime.getRepository();
  private readonly bookmarkWrites: Set<string> = new Set<string>();
  private readingRequest: number = 0;
  private readonly detailScroller: Scroller = new Scroller();
  @State private readButtonCompact: boolean = false;
  @State private coverScrollProgress: number = 0;
  @State private coverHeaderVisible: boolean = true;

  aboutToAppear(): void {
    this.currentCustomCover = this.customCover;
    this.savedNotes = this.metadata?.notes ?? '';
    this.sourceLabel = '';
    backDispatcher.register('mangaDetails', (): boolean => this.handleDetailsBack());
    if (this.mangaId) {
      const mangaId = this.mangaId;
      this.repository.getMangaNotes(mangaId).then((notes: string) => {
        if (this.detailsOpen && this.mangaId === mangaId) this.savedNotes = notes;
      }).catch(() => {});
      const separator = mangaId.indexOf(':');
      if (separator > 0) {
        sourceRuntime.findCatalogEntry(mangaId.substring(0, separator)).then((entry: SourceCatalogEntry | undefined) => {
          if (this.detailsOpen && this.mangaId === mangaId) this.sourceLabel = entry?.name ?? '';
        }).catch(() => {});
        if (!this.isImportedCbz() && (!this.metadata?.description?.trim() || !this.metadata?.genre.length)) {
          sourceRuntime.getAdapterForSource(mangaId.substring(0, separator))
            .then((adapter: SourceAdapter) => this.refreshRemoteMetadata(adapter, mangaId))
            .catch(() => {});
        }
      }
      const request = ++this.readingRequest;
      libraryRuntime.getReaderProgress(mangaId).then((progress: ReaderProgress | undefined) => {
        if (this.isCurrentReadingRequest(mangaId, request)) {
          this.savedChapterId = progress?.chapterId ?? '';
          this.savedPageIndex = progress?.pageIndex ?? 0;
          this.hasSavedPageOffset = (progress?.scrollRatio ?? 0) > 0;
        }
      }).catch((error: Error) => console.error(`Reading progress load failed: ${error.message}`));
      this.loadChapterPrefs();
      this.loadExcludedScanlators();
      this.loadStoredChapters();
    }
    this.refreshCategories();
    if (this.favorite) this.loadReleaseInterval();
  }

  private handleDetailsBack(): boolean {
    if (this.coverPreviewOpen) {
      this.coverPreviewOpen = false;
      return true;
    }
    if (this.webAddress || this.openingWeb) {
      this.webRequest++;
      this.openingWeb = false;
      this.webAddress = '';
      return true;
    }
    if (this.trackingOpen) {
      if (!this.trackingBusy) this.trackingOpen = false;
      return true;
    }
    if (this.notesOpen) {
      if (!this.notesBusy) this.notesOpen = false;
      return true;
    }
    if (this.categoryPanelOpen) {
      this.categoryPanelOpen = false;
      return true;
    }
    if (this.sortPanelOpen) {
      this.sortPanelOpen = false;
      return true;
    }
    if (!this.intervalOpen) return this.cancelChapterSelection();
    if (!this.intervalBusy) this.intervalOpen = false;
    return true;
  }

  private async openTracking(): Promise<void> {
    this.trackingOpen = true;
    this.trackingBusy = true;
    this.trackingQuery = this.title;
    this.trackingNotice = '';
    this.trackingResults = [];
    try {
      this.trackingBinding = await mangaUpdatesRuntime.getBinding(this.mangaId);
      this.trackingSignedIn = await mangaUpdatesRuntime.isLoggedIn();
    } catch (error) {
      this.trackingNotice = error instanceof Error ? error.message : String(error);
    } finally {
      this.trackingBusy = false;
    }
  }

  private async searchTracking(): Promise<void> {
    if (this.trackingBusy || !this.trackingSignedIn || !this.trackingQuery.trim()) return;
    this.trackingBusy = true;
    this.trackingResults = [];
    this.trackingNotice = '';
    try {
      this.trackingResults = await mangaUpdatesRuntime.search(this.trackingQuery.trim());
      if (this.trackingResults.length === 0) this.trackingNotice = '未找到匹配的作品';
    } catch (error) {
      this.trackingNotice = error instanceof Error ? error.message : String(error);
    } finally {
      this.trackingBusy = false;
    }
  }

  private async bindTracking(series: MangaUpdatesSeries): Promise<void> {
    if (this.trackingBusy || !this.trackingSignedIn || this.trackingBinding) return;
    this.trackingBusy = true;
    this.trackingNotice = '';
    try {
      this.trackingBinding = await mangaUpdatesRuntime.bind(this.mangaId, series);
      this.trackingResults = [];
    } catch (error) {
      this.trackingNotice = error instanceof Error ? error.message : String(error);
    } finally {
      this.trackingBusy = false;
    }
  }

  private async removeTrackingBinding(): Promise<void> {
    if (this.trackingBusy) return;
    this.trackingBusy = true;
    this.trackingNotice = '';
    try {
      await mangaUpdatesRuntime.unbind(this.mangaId, false);
      this.trackingBinding = undefined;
    } catch (error) {
      this.trackingNotice = error instanceof Error ? error.message : String(error);
    } finally {
      this.trackingBusy = false;
    }
  }

  private async loadReleaseInterval(open: boolean = false): Promise<void> {
    const mangaId = this.mangaId;
    try {
      const estimate = await this.repository.getMangaReleaseMeta(mangaId);
      if (!this.detailsOpen || this.mangaId !== mangaId) return;
      this.currentInterval = estimate?.fetchInterval ?? 0;
      this.nextReleaseAt = this.metadata?.status === 2 ? 0 : (estimate?.nextUpdateAt ?? 0);
      if (!open) return;
      const schedule = await this.repository.getUpdateSchedule();
      if (!this.detailsOpen || this.mangaId !== mangaId) return;
      this.intervalEditable = this.canRefreshChapters() && this.metadata?.status !== 2 &&
        schedule.skipOutsideReleasePeriod !== false;
      this.intervalDraft = Math.min(MAX_RELEASE_INTERVAL, Math.max(0, -this.currentInterval));
      this.intervalOpen = true;
    } catch (error) {
      if (this.detailsOpen && this.mangaId === mangaId && open) this.notice = '读取更新间隔失败';
    }
  }

  private releaseDaysRemaining(): number {
    const today = new Date();
    today.setHours(0, 0, 0, 0);
    return Math.max(0, Math.round((this.nextReleaseAt - today.getTime()) / 86400000));
  }

  private async commitReleaseInterval(): Promise<void> {
    if (!this.intervalEditable || this.intervalDraft === Math.max(0, -this.currentInterval)) {
      this.intervalOpen = false;
      return;
    }
    if (this.intervalBusy) return;
    this.intervalBusy = true;
    const mangaId = this.mangaId;
    try {
      await saveReleaseInterval(this.repository, mangaId, this.intervalDraft);
      if (!this.detailsOpen || this.mangaId !== mangaId) return;
      this.intervalOpen = false;
      await this.loadReleaseInterval();
    } catch (error) {
      if (this.detailsOpen && this.mangaId === mangaId) this.notice = '保存更新间隔失败';
    } finally {
      this.intervalBusy = false;
    }
  }

  private onReaderChanged(): void {
    if (this.readerOpen || !this.detailsOpen) return;
    const mangaId = this.mangaId;
    const request = ++this.readingRequest;
    libraryRuntime.getReaderProgress(mangaId).then((progress: ReaderProgress | undefined) => {
      if (!this.isCurrentReadingRequest(mangaId, request)) return;
      this.savedChapterId = progress?.chapterId ?? '';
      this.savedPageIndex = progress?.pageIndex ?? 0;
      this.hasSavedPageOffset = (progress?.scrollRatio ?? 0) > 0;
    }).catch((error: Error) => console.error(`Reading progress load failed: ${error.message}`));
    this.loadStoredChapters();
  }

  private async loadStoredChapters(): Promise<void> {
    if (this.loadingChapters) return;
    const mangaId = this.mangaId;
    this.loadingChapters = true;
    this.chapterLoadError = '';
    try {
      const chapters = await this.repository.listChapters(mangaId);
      if (!this.detailsOpen || this.mangaId !== mangaId) return;
      this.chapterList = chapters;
      this.applyPrefs();
    } catch (error) {
      if (!this.detailsOpen || this.mangaId !== mangaId) return;
      this.chapterLoadError = `读取章节失败：${error instanceof Error ? error.message : String(error)}`;
      if (this.chapterList.length > 0) this.notice = this.chapterLoadError;
    } finally {
      this.loadingChapters = false;
    }
  }

  private onDownloadTasksChanged(): void {
    if (this.detailsOpen && hasUnreflectedCompletedDownload(this.chapterList, this.downloadTasks)) {
      this.loadStoredChapters();
    }
  }

  aboutToDisappear(): void {
    backDispatcher.remove('mangaDetails');
    clearTimeout(this.refreshNoticeTimer);
    this.readingRequest++;
    this.openingReading = false;
  }

  /**
   * Recomputes the visible list from `chapterList` + `prefs`.
   *
   * Every write path (load, refresh, mark read, bookmark) must call this,
   * because ArkUI has no derived state: forgetting one leaves the list showing
   * rows that no longer satisfy the active filter. The sort hint is refreshed at
   * the same time so it always describes the rows actually on screen.
   */
  private applyPrefs(): void {
    this.updateMissingChapters();
    // Order matters and mirrors upstream `applyFilters`: the scanlator exclusion
    // is a chapter-list filter, so it runs BEFORE sorting/filtering, and the
    // three TriState filters then see only the surviving rows. Doing it after
    // would let a hidden group's chapters influence the empty-state count.
    const allowed: ChapterSummary[] = filterExcludedScanlators(this.chapterList, this.excludedScanlators);
    this.visibleChapters = arrangeChapters(allowed, this.prefs);
    this.chapterRows.replace(this.visibleChapters);
    if (this.selectedChapters.length > 0) {
      const available = new Set(this.visibleChapters
        .filter((chapter: ChapterSummary) => this.chapterSelection !== 'download' || !chapter.downloaded)
        .map((chapter: ChapterSummary) => chapter.id));
      this.selectedChapters = this.selectedChapters.filter((id: string) => available.has(id));
    }
    this.sortHint = chapterSortHint(this.prefs.sortKey, this.chapterList);
    this.scanlatorHint = scanlatorFilterSummary(this.chapterList, this.excludedScanlators);
  }

  /** The groups this manga actually publishes, for the filter chips. */
  private scanlatorOptions(): string[] {
    return availableScanlators(this.chapterList);
  }

  private loadExcludedScanlators(): void {
    this.repository.listExcludedScanlators(this.mangaId)
      .then((groups: string[]) => {
        this.excludedScanlators = groups;
        this.applyPrefs();
      })
      .catch((error: Error) => console.error(`Excluded scanlators load failed: ${error.message}`));
  }

  /**
   * Toggles one group and persists the whole set. The UI updates first so the
   * list responds immediately; a failed write restores the previous set so the
   * screen never claims a filter that is not actually stored.
   */
  private toggleScanlator(scanlator: string): void {
    const previous: string[] = this.excludedScanlators;
    const next: string[] = previous.includes(scanlator)
      ? previous.filter((item: string): boolean => item !== scanlator)
      : previous.concat([scanlator]);
    this.excludedScanlators = next;
    this.applyPrefs();
    this.repository.saveExcludedScanlators(this.mangaId, next)
      .catch((error: Error) => {
        this.excludedScanlators = previous;
        this.applyPrefs();
        this.notice = `保存扫描组筛选失败：${error.message}`;
        console.error(`Excluded scanlators save failed: ${error.message}`);
      });
  }

  private clearScanlators(): void {
    const previous: string[] = this.excludedScanlators;
    this.excludedScanlators = [];
    this.applyPrefs();
    this.repository.saveExcludedScanlators(this.mangaId, [])
      .catch((error: Error) => {
        this.excludedScanlators = previous;
        this.applyPrefs();
        this.notice = `保存扫描组筛选失败：${error.message}`;
      });
  }

  private loadChapterPrefs(): void {
    this.repository.getChapterFlags(this.mangaId)
      .then((flags: string) => {
        this.prefs = decodeChapterPrefs(flags);
        this.applyPrefs();
      })
      .catch((error: Error) => console.error(`Chapter flags load failed: ${error.message}`));
  }

  /**
   * Persists a new preference set. The UI updates first so a tap feels
   * immediate; a failed write restores nothing because the value is cosmetic
   * (it never affects which chapters exist), but it is logged rather than
   * silently dropped.
   */
  private savePrefs(next: ChapterPrefs): void {
    this.prefs = next;
    this.applyPrefs();
    this.repository.saveChapterFlags(this.mangaId, encodeChapterPrefs(next))
      .catch((error: Error) => console.error(`Chapter flags save failed: ${error.message}`));
  }

  private displaysChapterNumber(): boolean {
    return (parseChapterFlags(this.prefs.raw) & CHAPTER_DISPLAY_MASK) === CHAPTER_DISPLAY_NUMBER;
  }

  private setChapterNumberDisplay(enabled: boolean): void {
    const flags = parseChapterFlags(this.prefs.raw) & ~CHAPTER_DISPLAY_MASK;
    this.savePrefs(decodeChapterPrefs(String(flags | (enabled ? CHAPTER_DISPLAY_NUMBER : 0))));
  }

  private setSortKey(key: ChapterSortKey): void {
    this.savePrefs(decodeChapterPrefs(encodeChapterPrefs({
      sortKey: key, direction: this.prefs.direction,
      unread: this.prefs.unread, downloaded: this.prefs.downloaded, bookmarked: this.prefs.bookmarked,
      raw: this.prefs.raw
    })));
  }

  private toggleSortDirection(): void {
    const nextDirection: ChapterSortDirection = this.prefs.direction === 'ASC' ? 'DESC' : 'ASC';
    this.savePrefs(decodeChapterPrefs(encodeChapterPrefs({
      sortKey: this.prefs.sortKey, direction: nextDirection,
      unread: this.prefs.unread, downloaded: this.prefs.downloaded, bookmarked: this.prefs.bookmarked,
      raw: this.prefs.raw
    })));
  }

  /**
   * Cycles one filter dimension Disabled -> Show -> Hide -> Disabled, the same
   * three states upstream's TriState offers. Cycling keeps three controls on
   * screen instead of nine.
   */
  private cycleFilter(field: string): void {
    const current: TriState = field === 'unread' ? this.prefs.unread
      : (field === 'downloaded' ? this.prefs.downloaded : this.prefs.bookmarked);
    const next: TriState = current === 'DISABLED' ? 'ENABLED_IS'
      : (current === 'ENABLED_IS' ? 'ENABLED_NOT' : 'DISABLED');
    this.savePrefs(decodeChapterPrefs(encodeChapterPrefs({
      sortKey: this.prefs.sortKey, direction: this.prefs.direction,
      unread: field === 'unread' ? next : this.prefs.unread,
      downloaded: field === 'downloaded' ? next : this.prefs.downloaded,
      bookmarked: field === 'bookmarked' ? next : this.prefs.bookmarked,
      raw: this.prefs.raw
    })));
  }

  /**
   * The three labels have to read like a person would say them, so each
   * dimension carries its own pair instead of "只看非未读" (which is what a
   * mechanical inverse produces).
   */
  private filterLabel(field: string): string {
    const state: TriState = field === 'unread' ? this.prefs.unread
      : (field === 'downloaded' ? this.prefs.downloaded : this.prefs.bookmarked);
    if (field === 'unread') {
      if (state === 'ENABLED_IS') return '只看未读';
      if (state === 'ENABLED_NOT') return '只看已读';
      return '全部未读';
    }
    if (field === 'downloaded') {
      if (state === 'ENABLED_IS') return '只看已下载';
      if (state === 'ENABLED_NOT') return '只看未下载';
      return '全部已下载';
    }
    if (state === 'ENABLED_IS') return '只看已加书签';
    if (state === 'ENABLED_NOT') return '只看无书签';
    return '全部书签';
  }

  /**
   * Clears BOTH filter systems. They live in different places (the chapterFlags
   * bit field and the excluded_scanlators table), so a "clear filters" button
   * that only reset one would leave chapters hidden with no visible reason.
   */
  private resetPrefs(): void {
    this.savePrefs(DEFAULT_CHAPTER_PREFS);
    if (this.excludedScanlators.length > 0) this.clearScanlators();
  }

  /** Loads the device's categories and this manga's memberships; never blocks the first frame. */
  private refreshCategories(): void {
    // Wait for ArkData before asking for categories, then re-read the repository:
    // getRepository() hands back the in-memory fallback until open() succeeds.
    libraryRuntime.waitUntilReady()
      .then((): Promise<string[]> => {
        const repository: LibraryRepository = libraryRuntime.getRepository();
        return repository.listCategories()
          .then((categories: LibraryCategory[]): Promise<string[]> => {
            this.categories = categories;
            return repository.listMangaCategoryIds(this.mangaId);
          });
      })
      .then((ids: string[]) => {
        this.categoryIds = ids;
        this.categoriesLoaded = true;
        this.categoryHint = '';
      })
      .catch((error: Error) => {
        this.categoriesLoaded = true;
        this.categoryHint = `分类加载失败：${error instanceof Error ? error.message : String(error)}`;
      });
  }

  /** The 分类 block's one-line state, computed the same way the chips are drawn. */
  private categorySummary(): string {
    return summarizeCategoryState(this.categoryIds, this.categories);
  }

  /** Toggles one category for this manga and rolls the chip state back if the write fails. */
  private toggleCategoryMembership(categoryId: string): void {
    if (this.pendingCategoryIds.includes(categoryId)) return;
    const mangaId = this.mangaId;
    const next = toggleCategory(this.categoryIds, categoryId);
    const selected = next.includes(categoryId);
    this.categoryIds = next;
    this.pendingCategoryIds = this.pendingCategoryIds.concat(categoryId);
    this.categoryHint = '';
    const repository: LibraryRepository = libraryRuntime.getRepository();
    repository.setMangaCategoryMembership(mangaId, categoryId, selected).catch((error: Error) => {
      if (this.mangaId !== mangaId) return;
      if (this.categoryIds.includes(categoryId) === selected) {
        this.categoryIds = toggleCategory(this.categoryIds, categoryId);
      }
      this.categoryHint = `分类保存失败：${error instanceof Error ? error.message : String(error)}`;
    }).finally(() => {
      this.pendingCategoryIds = this.pendingCategoryIds.filter((id: string): boolean => id !== categoryId);
    });
  }

  /** Re-reads the chapter list from the owning source adapter. Only available for `sourceId:remoteId` manga. */
  private async resolveWebAddress(mangaId: string, resolveLocally: boolean = false): Promise<string> {
    const separator = mangaId.indexOf(':');
    if (separator < 1) return '';
    const remoteId = mangaId.substring(separator + 1);
    const namiComi = namiComiWebAddress(remoteId);
    if (namiComi) return namiComi;
    const lemoon = remoteId.startsWith(LEMOON_ORIGIN + '/') ? lemoonComicId(remoteId) : '';
    if (lemoon) return 'https://lemoon.io/series/' + lemoon;
    let address = remoteId;
    if (/^https?:\/\//i.test(address)) {
      const adapter = await sourceRuntime.getAdapterForSource(mangaId.substring(0, separator)).catch(() => undefined);
      if (adapter instanceof LegadoSourceAdapter) address = adapter.rebaseFormerDocument(address);
    } else {
      const adapter = await sourceRuntime.getAdapterForSource(mangaId.substring(0, separator));
      address = resolveLocally && adapter.resolveDetailsUrl
        ? adapter.resolveDetailsUrl(remoteId) : (await adapter.getDetails(remoteId)).detailUrl ?? '';
    }
    return publicWebAddress(address);
  }

  private async openWebPage(): Promise<void> {
    if (this.openingWeb) return;
    const mangaId = this.mangaId;
    const request = ++this.webRequest;
    this.openingWeb = true;
    this.notice = '';
    try {
      const address = await this.resolveWebAddress(mangaId, true);
      if (!this.detailsOpen || this.mangaId !== mangaId || this.webRequest !== request) return;
      if (!address) throw new Error('无法使用该漫画链接');
      this.webProgress = 0;
      this.webLoading = true;
      this.webFailed = false;
      this.webDisplayedAddress = address;
      this.webAddress = address;
    } catch (_) {
      if (this.detailsOpen && this.mangaId === mangaId && this.webRequest === request) this.notice = '无法打开作品的 WebView';
    } finally {
      if (this.webRequest === request) this.openingWeb = false;
    }
  }

  private async shareManga(): Promise<void> {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    const mangaId = this.mangaId;
    const separator = mangaId.indexOf(':');
    if (!context || separator < 1 || this.sharing) return;
    this.sharing = true;
    this.notice = '';
    try {
      const address = await this.resolveWebAddress(mangaId);
      if (!address) throw new Error('无法使用该漫画链接');
      if (!this.detailsOpen || this.mangaId !== mangaId) return;
      const data = new systemShare.SharedData({
        utd: uniformTypeDescriptor.UniformDataType.HYPERLINK,
        content: address,
        title: this.title
      });
      await new systemShare.ShareController(data).show(context, {});
    } catch (_) {
      if (this.detailsOpen && this.mangaId === mangaId) this.notice = '无法分享该漫画链接';
    } finally {
      this.sharing = false;
    }
  }

  private canRefreshChapters(): boolean {
    return !this.isImportedCbz() && this.mangaId.indexOf(':') > 0;
  }

  private refreshFromSource(): void {
    if (this.refreshing) return;
    const separator: number = this.mangaId.indexOf(':');
    if (separator <= 0) { this.notice = '本地漫画没有关联来源，无法刷新'; return; }
    const sourceId: string = this.mangaId.substring(0, separator);
    const remoteId: string = this.mangaId.substring(separator + 1);
    this.refreshing = true;
    this.notice = '';
    clearTimeout(this.refreshNoticeTimer);
    this.refreshNotice = '';
    const mangaId = this.mangaId;
    const refresh = new SourceRefresh(mangaId);
    sourceRuntime.getAdapterForSource(sourceId)
      .then(async (adapter: SourceAdapter): Promise<void> => {
        const chapters = await sourceRuntime.getChapters(mangaId, adapter, remoteId);
        let displayFailed = false;
        try {
          await this.refreshRemoteMetadata(adapter, mangaId);
        } catch (_) {
          displayFailed = true;
        }
        const count = await this.persistChapters(mangaId, adapter, chapters, refresh);
        if (this.detailsOpen && this.mangaId === mangaId) {
          const message = count > 0 ? `已从来源刷新 ${count} 个章节` : '来源没有返回章节';
          if (displayFailed) {
            this.notice = message + '；作品资料刷新失败';
          } else {
            this.refreshNotice = message;
            this.refreshNoticeTimer = setTimeout(() => { this.refreshNotice = ''; }, 2400);
          }
        }
      })
      .catch((error: Error) => {
        if (this.detailsOpen && this.mangaId === mangaId) {
          this.notice = `刷新失败：${error instanceof Error ? error.message : String(error)}`;
        }
      })
      .finally(() => {
        refresh.finish();
        if (this.mangaId === mangaId) this.refreshing = false;
      });
  }

  private async refreshRemoteMetadata(adapter: SourceAdapter, mangaId: string): Promise<void> {
    if (!adapterSupports(adapter, 'details')) return;
    const refresh = new SourceRefresh(mangaId);
    const separator = mangaId.indexOf(':');
    try {
      const details = await adapter.getDetails(mangaId.substring(separator + 1));
      const updateTitles = await updatesPreferences.getUpdateMangaTitles().catch(() => false);
      const changed = await refresh.save(this.repository, mangaId.substring(0, separator), adapter, { details },
        async (writer: LibraryRepository): Promise<boolean | undefined> => {
          const current = await writer.getManga(mangaId);
          if (!current) return undefined;
          return applyRemoteMangaDisplay(writer, current, details, current.favorite && updateTitles);
        });
      if (changed === false || !this.detailsOpen || this.mangaId !== mangaId) return;
      const saved = await this.repository.getManga(mangaId);
      if (saved && this.detailsOpen && this.mangaId === mangaId) {
        this.coverFailed = false;
        this.onRemoteDisplayChanged(saved.title, saved.coverUri ?? '', saved.backupDetails);
      }
    } finally {
      refresh.finish();
    }
  }

  private async persistChapters(mangaId: string, adapter: SourceAdapter, chapters: SourceChapter[],
    refresh: SourceRefresh): Promise<number> {
    const fetchedAt = this.favorite ? Date.now() : undefined;
    const sourceId = mangaId.substring(0, mangaId.indexOf(':'));
    const saved = await refresh.save(this.repository, sourceId, adapter, { chapters }, (writer: LibraryRepository) =>
      writer.saveRemoteChapters(mangaId, remoteChapterMetadata(mangaId, chapters, fetchedAt)));
    if (!this.detailsOpen || this.mangaId !== mangaId) return refresh.latestChapters(chapters).length;
    if (this.favorite && saved !== undefined) {
      await recordReleaseSync(this.repository, mangaId).catch(() => console.warn('Chapter update prediction failed'));
      if (this.detailsOpen && this.mangaId === mangaId) await this.loadReleaseInterval();
    }
    const stored = await this.repository.listChapters(mangaId);
    const current = refresh.latestChapters(chapters);
    if (this.detailsOpen && this.mangaId === mangaId) {
      const ids = new Set<string>(current.map((chapter: SourceChapter): string => `${mangaId}#${chapter.remoteId}`));
      this.chapterList = stored.filter((item: ChapterSummary): boolean => ids.has(item.id));
      this.applyPrefs();
    }
    return current.length;
  }

  private markAllRead(): void {
    const mangaId = this.mangaId;
    const unread = this.chapterList.filter((chapter: ChapterSummary): boolean => !chapter.read)
      .map((chapter: ChapterSummary): string => chapter.id);
    this.repository.runInTransaction(async (writer: LibraryRepository) => {
      for (const id of unread) await writer.markChapterRead(id, true);
    }).then(async () => {
      syncMarkedReadFromPage(this.getUIContext(), [mangaId], unread);
      await downloadRuntime.removeReadDownloads(unread, true);
      const chapters = await this.repository.listChapters(mangaId);
      if (!this.detailsOpen || this.mangaId !== mangaId) return;
      this.chapterList = chapters;
      this.applyPrefs();
    }).catch((error: Error) => {
      this.notice = `全部已读失败：${error.message}`;
      console.error(`Mark all read failed: ${error.message}`);
    });
  }

  private removeFromLibrary(): void {
    if (this.mangaId.length === 0) { this.notice = '本地示例条目无法移出书架'; return; }
    if (this.savingFavorite || this.removingCbz) return;
    if (this.isImportedCbz()) {
      showPageAlert(this.getUIContext(), {
        title: '删除本地漫画',
        message: `删除「${this.title}」的应用内副本和阅读记录？原始漫画归档会保留。`,
        primaryButton: { value: '取消', action: () => {} },
        secondaryButton: { value: '删除', action: () => { this.removeCbz(); } }
      });
      return;
    }
    this.saveFavorite(false);
  }

  private async saveFavorite(favorite: boolean): Promise<void> {
    if (!this.mangaId || this.savingFavorite) return;
    this.savingFavorite = true;
    const mangaId = this.mangaId;
    this.notice = '';
    try {
      await this.repository.setMangaFavorite(mangaId, favorite);
      if (!this.detailsOpen || this.mangaId !== mangaId) return;
      this.onFavoriteChanged(favorite);
      if (favorite) this.loadReleaseInterval();
      else {
        this.categoryPanelOpen = false;
        this.intervalOpen = false;
      }
    } catch (_) {
      if (this.detailsOpen && this.mangaId === mangaId) this.notice = favorite ? '加入书架失败' : '移出书架失败';
    } finally {
      this.savingFavorite = false;
    }
  }

  private isImportedCbz(): boolean {
    return this.mangaId.startsWith('local-cbz-');
  }

  private async removeCbz(): Promise<void> {
    if (this.removingCbz) return;
    this.removingCbz = true;
    try {
      const result = await localComicImportRuntime.removeImportedComic(this.mangaId);
      if (result === 'partial') {
        this.chapterList = [];
        this.applyPrefs();
        this.notice = '已移出书架，部分应用内文件未能清理';
      } else {
        this.detailsOpen = false;
      }
    } catch (error) {
      this.notice = `移出书架失败：${error instanceof Error ? error.message : String(error)}`;
    } finally {
      this.removingCbz = false;
    }
  }

  private toggleChapterSelection(chapterId: string): void {
    this.selectedChapters = this.selectedChapters.includes(chapterId)
      ? this.selectedChapters.filter((id: string) => id !== chapterId)
      : this.selectedChapters.concat(chapterId);
    if (this.chapterSelection === 'read' && this.selectedChapters.length === 0) this.cancelChapterSelection();
  }

  private cancelChapterSelection(): boolean {
    if (this.chapterSelection === '') return false;
    if (!this.savingSelectedRead) {
      this.chapterSelection = '';
      this.selectedChapters = [];
    }
    return true;
  }

  private longPressChapter(chapter: ChapterSummary): void {
    if (this.savingSelectedRead || this.batchDownloading ||
      (this.chapterSelection === 'download' && chapter.downloaded)) return;
    if (this.chapterSelection === '') this.chapterSelection = 'read';
    if (this.selectedChapters.includes(chapter.id)) {
      this.toggleChapterSelection(chapter.id);
      return;
    }
    const target = this.visibleChapters.findIndex((item: ChapterSummary): boolean => item.id === chapter.id);
    if (target < 0) return;
    let first = this.visibleChapters.length;
    let last = -1;
    for (let index = 0; index < this.visibleChapters.length; index++) {
      if (this.selectedChapters.includes(this.visibleChapters[index].id)) {
        first = Math.min(first, index);
        last = index;
      }
    }
    let range: ChapterSummary[] = [chapter];
    if (last >= 0 && target < first) range = this.visibleChapters.slice(target, first + 1);
    if (last >= 0 && target > last) range = this.visibleChapters.slice(last, target + 1);
    this.selectedChapters = this.selectedChapters.concat(range
      .filter((item: ChapterSummary): boolean => !this.selectedChapters.includes(item.id) &&
        (this.chapterSelection !== 'download' || !item.downloaded))
      .map((item: ChapterSummary): string => item.id));
  }

  private async startChapterSelection(mode: string): Promise<void> {
    const mangaId = this.mangaId;
    try {
      const chapters = await this.repository.listChapters(mangaId);
      if (!this.detailsOpen || this.mangaId !== mangaId || this.batchDownloading) return;
      this.chapterList = chapters;
      this.applyPrefs();
      this.selectedChapters = [];
      this.chapterSelection = mode;
    } catch (error) {
      if (this.detailsOpen && this.mangaId === mangaId) {
        this.notice = `无法读取章节：${error instanceof Error ? error.message : String(error)}`;
      }
    }
  }

  private selectableChapters(): ChapterSummary[] {
    return this.visibleChapters.filter((chapter: ChapterSummary): boolean =>
      this.chapterSelection !== 'download' || !chapter.downloaded);
  }

  private selectVisibleChapters(invert: boolean): void {
    if (this.savingSelectedRead) return;
    this.selectedChapters = this.selectableChapters().filter((chapter: ChapterSummary): boolean =>
      !invert || !this.selectedChapters.includes(chapter.id)).map((chapter: ChapterSummary): string => chapter.id);
    if (this.chapterSelection === 'read' && this.selectedChapters.length === 0) this.cancelChapterSelection();
  }

  private selectedRows(): ChapterSummary[] {
    return this.visibleChapters.filter((chapter: ChapterSummary): boolean => this.selectedChapters.includes(chapter.id));
  }

  private async setSelectedBookmark(bookmark: boolean): Promise<void> {
    if (this.savingSelectedRead || this.selectedChapters.length === 0) return;
    this.savingSelectedRead = true;
    const mangaId = this.mangaId;
    const selected = this.selectedChapters.slice();
    try {
      await this.repository.runInTransaction(async (writer: LibraryRepository) => {
        for (const id of selected) await writer.markChapterBookmarked(id, bookmark);
      });
      const chapters = await this.repository.listChapters(mangaId);
      if (!this.detailsOpen || this.mangaId !== mangaId) return;
      this.chapterList = chapters;
      this.chapterSelection = '';
      this.selectedChapters = [];
      this.applyPrefs();
      this.notice = `已${bookmark ? '添加' : '取消'} ${selected.length} 个书签`;
    } catch (_) {
      if (this.detailsOpen && this.mangaId === mangaId) this.notice = '批量更新书签失败';
    } finally {
      this.savingSelectedRead = false;
    }
  }

  private markPreviousRead(): void {
    const inOrder = this.prefs.direction === 'DESC' ? this.visibleChapters.slice().reverse() : this.visibleChapters;
    const pointer = inOrder.findIndex((chapter: ChapterSummary): boolean => chapter.id === this.selectedChapters[0]);
    if (pointer < 0) return;
    this.setSelectedRead(true, inOrder.slice(0, pointer).map((chapter: ChapterSummary): string => chapter.id));
  }

  private async setSelectedRead(read: boolean, ids?: string[]): Promise<void> {
    if (this.savingSelectedRead || this.chapterSelection !== 'read') return;
    const mangaId = this.mangaId;
    const selected = ids ?? this.selectedChapters.slice();
    if (selected.length === 0) {
      this.cancelChapterSelection();
      return;
    }
    this.savingSelectedRead = true;
    try {
      if (read) {
        await this.repository.runInTransaction(async (writer: LibraryRepository) => {
          for (const id of selected) await writer.markChapterRead(id, true);
        });
        const unread = this.chapterList.filter((chapter: ChapterSummary): boolean => !chapter.read && selected.includes(chapter.id))
          .map((chapter: ChapterSummary): string => chapter.id);
        syncMarkedReadFromPage(this.getUIContext(), [mangaId], unread);
        await downloadRuntime.removeReadDownloads(unread, true);
      } else {
        await libraryRuntime.markChaptersUnread(selected.map((chapterId: string): ChapterReadTarget => ({ mangaId, chapterId })));
      }
      const chapters = await this.repository.listChapters(mangaId);
      if (!this.detailsOpen || this.mangaId !== mangaId) return;
      if (!read && selected.includes(this.savedChapterId)) {
        this.savedPageIndex = 0;
        this.hasSavedPageOffset = false;
      }
      this.chapterList = chapters;
      this.chapterSelection = '';
      this.selectedChapters = [];
      this.applyPrefs();
      this.notice = `已将 ${selected.length} 章标为${read ? '已读' : '未读'}`;
    } catch (_) {
      if (this.detailsOpen && this.mangaId === mangaId) this.notice = '批量更新已读状态失败';
    } finally {
      this.savingSelectedRead = false;
    }
  }

  private copyDetailText(value: string, label?: string): void {
    const clean = value.trim();
    if (!clean) return;
    pasteboard.getSystemPasteboard()
      .setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, clean))
      .then(() => {
        this.getUIContext().getPromptAction().showToast({ message: `已复制：${label || clean}` });
      })
      .catch(() => {});
  }

  private statusIconPath(): string {
    const status = this.metadata?.status ?? 0;
    return DETAIL_STATUS_ICONS[status] ?? DETAIL_STATUS_ICONS[0];
  }

  private nextUnreadIds(limit: number): string[] {
    const readingOrder = this.prefs.direction === 'DESC' ? this.visibleChapters.slice().reverse() : this.visibleChapters;
    const unread = readingOrder.filter((c: ChapterSummary): boolean => !c.read && !c.downloaded);
    return unread.slice(0, limit).map((c: ChapterSummary): string => c.id);
  }

  private bookmarkedDownloadIds(): string[] {
    return this.visibleChapters.filter((c: ChapterSummary): boolean => c.bookmark === true && !c.downloaded)
      .map((c: ChapterSummary): string => c.id);
  }

  private swipeActionLabel(chapter: ChapterSummary, action: string): string {
    if (action === '切换书签') return chapter.bookmark ? '取消书签' : '添加书签';
    if (action === '下载') return chapter.downloaded ? '删除离线' : '下载章节';
    return chapter.read ? '标记未读' : '标记已读';
  }

  private executeChapterSwipe(chapter: ChapterSummary, action: string): void {
    if (action === '禁用') return;
    if (action === '切换书签') {
      this.toggleBookmark(chapter);
      return;
    }
    if (action === '下载') {
      if (this.isImportedCbz()) return;
      if (chapter.downloaded) this.confirmDeleteOffline(chapter);
      else this.downloadBatch('all', [chapter.id]);
      return;
    }
    this.toggleRead(chapter);
  }

  @Builder
  private downloadBatchMenu() {
    Menu() {
      MenuItem({ content: '下一话' }).onClick(() => {
        const ids = this.nextUnreadIds(1);
        if (ids.length > 0) this.downloadBatch('all', ids);
        else this.notice = '没有可下载的下一话';
      })
      MenuItem({ content: '接下来的 5 话' }).onClick(() => {
        const ids = this.nextUnreadIds(5);
        if (ids.length > 0) this.downloadBatch('all', ids);
        else this.notice = '没有可下载的未读章节';
      })
      MenuItem({ content: '接下来的 10 话' }).onClick(() => {
        const ids = this.nextUnreadIds(10);
        if (ids.length > 0) this.downloadBatch('all', ids);
        else this.notice = '没有可下载的未读章节';
      })
      MenuItem({ content: '接下来的 25 话' }).onClick(() => {
        const ids = this.nextUnreadIds(25);
        if (ids.length > 0) this.downloadBatch('all', ids);
        else this.notice = '没有可下载的未读章节';
      })
      MenuItem({ content: '全部未读' }).onClick(() => { this.downloadBatch('unread'); })
      MenuItem({ content: '已加书签章节' }).onClick(() => {
        const ids = this.bookmarkedDownloadIds();
        if (ids.length > 0) this.downloadBatch('all', ids);
        else this.notice = '没有可下载的已加书签章节';
      })
      MenuItem({ content: '全部章节' }).onClick(() => { this.downloadBatch('all'); })
      MenuItem({ content: '选择章节' }).onClick(() => { this.startChapterSelection('download'); })
    }
  }

  private async downloadBatch(mode: BatchDownloadMode, selected?: string[]): Promise<void> {
    if (this.batchDownloading || this.isImportedCbz()) return;
    const mangaId = this.mangaId;
    const title = this.title;
    const initialGroups = this.excludedScanlators;
    this.batchDownloading = true;
    this.notice = '';
    try {
      const result: [ChapterSummary[], string[]] = await Promise.all([
        this.repository.listChapters(mangaId),
        this.repository.listExcludedScanlators(mangaId)
      ]);
      const groups = result[1].concat(this.mangaId === mangaId ? this.excludedScanlators : initialGroups);
      const wholeBook = mode === 'all' && selected === undefined;
      const chapters = batchDownloadCandidates(result[0], groups, mode, wholeBook)
        .filter((chapter: ChapterSummary) => selected === undefined || selected.includes(chapter.id));
      let handled: number = 0;
      let failed: number = 0;
      let firstError: string = '';
      if (wholeBook) {
        await downloadRuntime.enqueueBookDownload(mangaId, title, chapters);
        handled = chapters.filter((chapter: ChapterSummary): boolean => !chapter.downloaded).length;
      } else {
        for (const chapter of chapters) {
          try {
            await downloadRuntime.enqueueChapter(title, chapter);
            handled++;
          } catch (error) {
            failed++;
            if (failed === 1) firstError = error instanceof Error ? error.message : String(error);
          }
        }
      }
      if (this.detailsOpen && this.mangaId === mangaId) {
        if (failed > 0) {
          this.notice = `批量下载失败 ${failed} 章，已处理 ${handled} 章（${firstError}）`;
        } else if (handled > 0) {
          this.notice = `已处理 ${handled} 章的下载请求`;
        } else {
          this.notice = mode === 'unread' ? '没有可下载的未读章节' : '没有可下载的章节';
        }
      }
    } catch (error) {
      if (this.detailsOpen && this.mangaId === mangaId) {
        this.notice = `批量下载失败（${error instanceof Error ? error.message : String(error)}）`;
      }
    } finally {
      this.batchDownloading = false;
    }
  }

  private chapterDownloadProgress(chapter: ChapterSummary): string {
    if (chapter.downloaded) return '';
    return chapterDownloadLabel(this.downloadTasks.find((task: DownloadTask): boolean => task.chapterId === chapter.id));
  }

  private confirmDeleteOffline(chapter: ChapterSummary): void {
    showPageAlert(this.getUIContext(), {
      title: '删除离线副本',
      message: `删除「${chapter.name}」已下载的页面？`,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '删除', action: () => { this.deleteOffline(chapter); } }
    });
  }

  private confirmDeleteSelectedOffline(): void {
    if (this.deletingOffline || this.isImportedCbz()) return;
    const chapters = this.selectedRows().filter((chapter: ChapterSummary): boolean => chapter.downloaded);
    if (chapters.length === 0) return;
    showPageAlert(this.getUIContext(), {
      title: '删除离线副本',
      message: `删除所选 ${chapters.length} 章已下载的页面？`,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '删除', action: () => { this.deleteSelectedOffline(chapters); } }
    });
  }

  private async deleteSelectedOffline(chapters: ChapterSummary[]): Promise<void> {
    if (this.deletingOffline) return;
    this.deletingOffline = true;
    const mangaId = this.mangaId;
    let removed = 0;
    let failed = 0;
    try {
      for (const chapter of chapters) {
        try {
          const result = await downloadRuntime.deleteOfflineChapter(chapter);
          if (result === 'busy' || result === 'detached') failed++;
          else removed++;
        } catch (_) {
          failed++;
        }
      }
      const current = await this.repository.listChapters(mangaId);
      if (!this.detailsOpen || this.mangaId !== mangaId) return;
      this.chapterList = current;
      this.cancelChapterSelection();
      this.applyPrefs();
      this.notice = failed > 0 ? `删除或清理未完成 ${failed} 章，已删除 ${removed} 章` : `已删除 ${removed} 章离线副本`;
    } catch (_) {
      if (this.detailsOpen && this.mangaId === mangaId) this.notice = '删除后刷新状态失败';
    } finally {
      this.deletingOffline = false;
    }
  }

  private async exportCbz(chapter: ChapterSummary): Promise<void> {
    if (this.exportingCbz) return;
    const context = this.getUIContext().getHostContext();
    if (!context) return;
    this.exportingCbz = true;
    this.notice = '';
    try {
      if (await exportChapterCbz(context, this.repository, this.title, chapter)) this.notice = '已导出 CBZ';
    } catch (error) {
      this.notice = `导出 CBZ 失败：${error instanceof Error ? error.message : String(error)}`;
    } finally {
      this.exportingCbz = false;
    }
  }

  private async deleteOffline(chapter: ChapterSummary): Promise<void> {
    if (this.deletingOffline) return;
    this.deletingOffline = true;
    this.notice = '';
    try {
      const result = await downloadRuntime.deleteOfflineChapter(chapter);
      if (result === 'busy') {
        this.notice = '删除失败，请等待本章下载操作结束';
        return;
      }
      this.chapterList = await this.repository.listChapters(this.mangaId);
      this.applyPrefs();
      if (result === 'detached') {
        this.notice = '已移除离线记录，部分文件未能清理';
        return;
      }
      this.notice = this.chapterList.some((item: ChapterSummary): boolean => item.id === chapter.id && item.downloaded)
        ? '本章没有可删除的离线副本' : '已删除离线副本';
    } catch (error) {
      this.notice = `删除或刷新状态失败：${error instanceof Error ? error.message : String(error)}`;
    } finally {
      this.deletingOffline = false;
    }
  }

  private openChapter(chapter: ChapterSummary): void {
    if (chapter.pageCount === 0 && this.mangaId.indexOf(':') <= 0) {
      this.notice = '本章没有页面地址，请先刷新章节';
      return;
    }
    this.selectedChapterId = chapter.id;
    this.readerOpen = true;
  }

  private isCurrentReadingRequest(mangaId: string, request: number): boolean {
    return this.detailsOpen && !this.readerOpen && this.mangaId === mangaId && this.readingRequest === request;
  }

  private async openReading(): Promise<void> {
    if (this.openingReading || this.readerOpen) return;
    const mangaId = this.mangaId;
    const request = ++this.readingRequest;
    this.openingReading = true;
    this.notice = '';
    try {
      const result: [ChapterSummary[], string[], ReaderProgress | undefined] = await Promise.all([
        this.repository.listChapters(mangaId),
        this.repository.listExcludedScanlators(mangaId),
        libraryRuntime.getReaderProgress(mangaId)
      ]);
      if (!this.isCurrentReadingRequest(mangaId, request)) return;
      this.savedChapterId = result[2]?.chapterId ?? '';
      this.savedPageIndex = result[2]?.pageIndex ?? 0;
      this.hasSavedPageOffset = (result[2]?.scrollRatio ?? 0) > 0;
      const chapter = continueChapter(filterExcludedScanlators(result[0], result[1].concat(this.excludedScanlators)), this.savedChapterId, this.prefs);
      if (chapter) this.openChapter(chapter);
      else this.notice = '没有可阅读的章节';
    } catch (error) {
      if (this.isCurrentReadingRequest(mangaId, request)) {
        this.notice = `打开章节失败（${error instanceof Error ? error.message : String(error)}）`;
      }
    } finally {
      if (this.mangaId === mangaId && this.readingRequest === request) this.openingReading = false;
    }
  }

  private toggleRead(chapter: ChapterSummary): void {
    const nextRead: boolean = !chapter.read;
    const write = nextRead ? this.repository.markChapterRead(chapter.id, true)
      : libraryRuntime.markChaptersUnread([{ mangaId: chapter.mangaId, chapterId: chapter.id }]);
    write.then(async () => {
      if (nextRead) {
        syncMarkedReadFromPage(this.getUIContext(), [chapter.mangaId], [chapter.id]);
        await downloadRuntime.removeReadDownloads([chapter.id], true);
      }
      const chapters = await this.repository.listChapters(chapter.mangaId);
      if (!this.detailsOpen || this.mangaId !== chapter.mangaId) return;
      if (!nextRead && this.savedChapterId === chapter.id) {
        this.savedPageIndex = 0;
        this.hasSavedPageOffset = false;
      }
      this.chapterList = chapters;
      this.applyPrefs();
    }).catch((error: Error) => {
      this.notice = `更新已读状态失败：${error.message}`;
    });
  }

  private async toggleBookmark(chapter: ChapterSummary): Promise<void> {
    if (this.bookmarkWrites.has(chapter.id)) return;
    this.bookmarkWrites.add(chapter.id);
    const bookmark = chapter.bookmark !== true;
    try {
      await this.repository.markChapterBookmarked(chapter.id, bookmark);
      this.chapterList = this.chapterList.map((item: ChapterSummary): ChapterSummary => item.id === chapter.id
        ? { id: item.id, mangaId: item.mangaId, name: item.name, chapterNumber: item.chapterNumber, read: item.read,
          downloaded: item.downloaded, pageCount: item.pageCount, bookmark,
          dateFetch: item.dateFetch, dateUpload: item.dateUpload, sourceOrder: item.sourceOrder,
            scanlator: item.scanlator }
        : item);
      this.applyPrefs();
    } catch (error) {
      this.notice = `更新书签失败：${error instanceof Error ? error.message : String(error)}`;
    } finally {
      this.bookmarkWrites.delete(chapter.id);
    }
  }

  private async openNotes(): Promise<void> {
    if (this.notesBusy) return;
    const mangaId = this.mangaId;
    this.notesBusy = true;
    try {
      const notes = await this.repository.getMangaNotes(mangaId);
      if (!this.detailsOpen || this.mangaId !== mangaId) return;
      this.notesDraft = notes;
      this.notesOpen = true;
    } catch (_) {
      this.notice = '读取备注失败';
    } finally {
      this.notesBusy = false;
    }
  }

  private async saveNotes(): Promise<void> {
    if (this.notesBusy) return;
    this.notesBusy = true;
    try {
      await this.repository.saveMangaNotes(this.mangaId, this.notesDraft);
      this.savedNotes = this.notesDraft;
      this.notesOpen = false;
      this.notice = '已保存备注';
    } catch (_) {
      this.notice = '保存备注失败';
    } finally {
      this.notesBusy = false;
    }
  }

  @Builder
  private trackingPanel() {
    Column({ space: 8 }) {
      if (this.trackingBinding) {
        Text(this.trackingBinding.title || 'MangaUpdates').fontSize(15).fontWeight(FontWeight.Medium)
        Text(`已读到第 ${this.trackingBinding.lastChapterRead} 章`).fontSize(13).fontColor(this.themeSubtext)
        Button('解除本机绑定').fontSize(12).enabled(!this.trackingBusy).onClick(() => { this.removeTrackingBinding(); })
      } else if (this.trackingSignedIn) {
        Row({ space: 8 }) {
          TextInput({ text: this.trackingQuery, placeholder: '搜索作品标题' })
            .layoutWeight(1).enabled(!this.trackingBusy)
            .onChange((value: string) => { this.trackingQuery = value; this.trackingResults = []; })
            .onSubmit(() => { this.searchTracking(); })
          Button('搜索').enabled(!this.trackingBusy && this.trackingQuery.trim().length > 0)
            .onClick(() => { this.searchTracking(); })
        }
        if (this.trackingResults.length > 0) {
          Scroll() {
            Column() {
              ForEach(this.trackingResults, (series: MangaUpdatesSeries) => {
                Row({ space: 8 }) {
                  Text(series.title).layoutWeight(1).fontSize(14).maxLines(2)
                  Button('绑定').fontSize(12).enabled(!this.trackingBusy)
                    .accessibilityText(`绑定 ${series.title}`)
                    .onClick(() => { this.bindTracking(series); })
                }.width('100%').padding({ top: 4, bottom: 4 })
              }, (series: MangaUpdatesSeries) => series.id)
            }.width('100%')
          }.width('100%').constraintSize({ maxHeight: 156 })
        }
      }
      if (this.trackingBusy) Text('处理中…').fontSize(13).fontColor(this.themeSubtext)
      if (!this.trackingBusy && !this.trackingSignedIn) Text('请先在「设置 → 进度记录」中登录 MangaUpdates').fontSize(13).fontColor(this.themeSubtext)
      if (this.trackingNotice) Text(this.trackingNotice).fontSize(13).fontColor(this.themeSubtext)
    }
    .width('100%').alignItems(HorizontalAlign.Start).padding({ left: 16, right: 16, bottom: 8 })
  }

  private showCoverOptions(): void {
    if (!this.favorite || this.customCoverBusy) return;
    if (this.currentCustomCover) {
      showPageAlert(this.getUIContext(), {
        title: '自定义封面',
        message: '更换封面或恢复来源封面。',
        buttons: [
          { value: '选择图片', action: () => { this.changeCover(false); } },
          { value: '恢复来源封面', action: () => { this.changeCover(true); } },
          { value: '取消', action: () => {} }
        ]
      });
    } else {
      showPageAlert(this.getUIContext(), {
        title: '自定义封面',
        message: '选择本机图片作为书架封面。',
        primaryButton: { value: '取消', action: () => {} },
        secondaryButton: { value: '选择图片', action: () => { this.changeCover(false); } }
      });
    }
  }

  private async changeCover(reset: boolean): Promise<void> {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (!context || !this.favorite || this.customCoverBusy) return;
    const mangaId = this.mangaId;
    this.customCoverBusy = true;
    this.notice = '';
    try {
      const uri = reset ? undefined : await pickMangaCover(context);
      if (!this.detailsOpen || this.mangaId !== mangaId || (!reset && !uri)) return;
      await this.repository.setMangaCustomCover(mangaId, uri);
      if (!this.detailsOpen || this.mangaId !== mangaId) return;
      this.currentCustomCover = uri ?? '';
      this.customCoverFailed = false;
      this.coverFailed = false;
      this.onCoverChanged(this.currentCustomCover);
      this.notice = reset ? '已恢复来源封面' : '已更新封面';
    } catch (_) {
      if (this.detailsOpen && this.mangaId === mangaId) this.notice = '无法设置封面，请选择可读取的图片';
    } finally {
      this.customCoverBusy = false;
    }
  }

  @Builder
  private mangaHeader() {
    Stack({ alignContent: Alignment.BottomStart }) {
      Row({ space: 16 }) {
        Stack() {
          if (this.currentCustomCover && !this.customCoverFailed) {
            Image(this.currentCustomCover)
              .width(100).height(142).objectFit(ImageFit.Cover).borderRadius(8)
              .accessibilityText('自定义封面')
              .onError(() => { this.customCoverFailed = true; })
          } else if (isManwaCoverUri(this.coverUri)) {
            ManwaCoverImage({ uri: this.coverUri, coverWidth: 100, coverHeight: 142, radius: 8 })
              .accessibilityText('漫画封面')
          } else if (this.coverUri && !this.coverFailed) {
            Image(this.coverUri)
              .width(100).height(142).objectFit(ImageFit.Cover).borderRadius(8)
              .accessibilityText('漫画封面')
              .onError(() => { this.coverFailed = true; })
          } else {
            Column() {
              Text('无封面').fontSize(12).fontColor(this.themeSubtext)
            }
            .width(100).height(142).borderRadius(8)
            .justifyContent(FlexAlign.Center)
            .backgroundColor(this.themeCardBg)
          }
        }
        .width(100).height(142)
        .accessibilityText('查看漫画封面')
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
        .onClick(() => { if (!hasPageDialog()) this.coverPreviewOpen = true; })

        Column({ space: 5 }) {
          Text(this.title || '未知标题')
            .fontSize(21).fontWeight(FontWeight.Medium).fontColor(this.themeText)
            .maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis })
            .gesture(LongPressGesture().onAction(() => this.copyDetailText(this.title, this.title)))
          Row({ space: 6 }) {
            Shape() {
              Path().commands(DETAIL_PERSON).fill(this.themeSubtext).strokeWidth(0)
            }.viewPort({ x: 0, y: 0, width: '24px', height: '24px' }).width(15).height(15)
            Text(this.metadata?.author?.trim() || '未知作者')
              .fontSize(14).fontColor(this.themeSubtext).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
          .width('100%').alignItems(VerticalAlign.Center)
          .gesture(LongPressGesture().onAction(() => {
            if (this.metadata?.author?.trim()) this.copyDetailText(this.metadata.author.trim(), this.metadata.author.trim());
          }))
          if (this.metadata?.artist && this.metadata.artist !== this.metadata.author) {
            Row({ space: 6 }) {
              Shape() {
                Path().commands(DETAIL_BRUSH).fill(this.themeSubtext).strokeWidth(0)
              }.viewPort({ x: 0, y: 0, width: '24px', height: '24px' }).width(15).height(15)
              Text(this.metadata.artist)
                .fontSize(14).fontColor(this.themeSubtext).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            }
            .width('100%').alignItems(VerticalAlign.Center)
            .gesture(LongPressGesture().onAction(() => this.copyDetailText(this.metadata?.artist ?? '', this.metadata?.artist)))
          }
          Row({ space: 5 }) {
            Shape() {
              Path().commands(this.statusIconPath()).fill(this.themeSubtext).strokeWidth(0)
            }.viewPort({ x: 0, y: 0, width: '24px', height: '24px' }).width(15).height(15)
            Text(['未知状态', '连载中', '已完结', '已授权', '出版完毕', '已取消', '休载中'][this.metadata?.status ?? 0] ?? '未知状态')
              .fontSize(13).fontColor(this.themeSubtext).maxLines(1)
            if (this.sourceLabel) {
              Text('·').fontSize(13).fontColor(this.themeSubtext)
              Text(this.sourceLabel).fontSize(13).fontColor(this.themeSubtext).maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
            }
          }.width('100%').alignItems(VerticalAlign.Center)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 16, right: 16, top: 16, bottom: 12 })
    }
    .width('100%').height(190)
    .onVisibleAreaChange([0, 0.01], (visible: boolean) => { this.coverHeaderVisible = visible; })
  }

  private descriptionImageUrls(raw: string): string[] {
    const urls: string[] = [];
    const mdPattern = /!\[[^\]]*\]\((https?:\/\/[^\s)]+)\)/gi;
    let match = mdPattern.exec(raw);
    while (match !== null) {
      if (urls.indexOf(match[1]) < 0) urls.push(match[1]);
      match = mdPattern.exec(raw);
    }
    const htmlPattern = /<img[^>]+src=["'](https?:\/\/[^"']+)["'][^>]*>/gi;
    match = htmlPattern.exec(raw);
    while (match !== null) {
      if (urls.indexOf(match[1]) < 0) urls.push(match[1]);
      match = htmlPattern.exec(raw);
    }
    return urls;
  }

  private descriptionText(raw: string): string {
    return raw.replace(/!\[[^\]]*\]\((https?:\/\/[^\s)]+)\)/gi, '')
      .replace(/<img[^>]+src=["']https?:\/\/[^"']+["'][^>]*>/gi, '')
      .replace(/\n{3,}/g, '\n\n')
      .trim();
  }

  @Builder
  private mangaDescription() {
    Column({ space: 8 }) {
      if (this.savedNotes.trim()) {
        Column({ space: 4 }) {
          Text(this.savedNotes).fontSize(14).fontColor(this.themeText).width('100%')
            .copyOption(this.metadataOpen ? CopyOptions.LocalDevice : CopyOptions.None)
            .maxLines(this.metadataOpen ? 10000 : 3).textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.metadataOpen) {
            Button('编辑备注', { type: ButtonType.Normal }).fontSize(13)
              .backgroundColor(Color.Transparent).fontColor(this.themePrimary).padding(0)
              .onClick(() => { this.openNotes(); })
          }
        }.width('100%').alignItems(HorizontalAlign.Start).padding(10).backgroundColor(this.themeCardBg).borderRadius(10)
      }
      Column({ space: 4 }) {
        if (this.metadata?.aliases?.length) {
          Text(`别名：${this.metadata.aliases.join('、')}`).fontSize(13).lineHeight(19)
            .fontColor(this.themeSubtext).width('100%').maxLines(this.metadataOpen ? 100 : 2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        if (this.metadata?.description) {
          if (this.metadataOpen) {
            if (this.descriptionText(this.metadata.description).length > 0) {
              Text(this.descriptionText(this.metadata.description)).fontSize(14).lineHeight(20)
                .fontColor(this.themeSubtext).width('100%')
            }
            if (this.imagesInDescription && this.descriptionImageUrls(this.metadata.description).length > 0) {
              ForEach(this.descriptionImageUrls(this.metadata.description), (imageUrl: string) => {
                Image(imageUrl).width('100%').objectFit(ImageFit.Contain).borderRadius(8)
                  .alt('简介配图')
              }, (imageUrl: string) => imageUrl)
            }
          } else {
            Text(this.descriptionText(this.metadata.description) || this.metadata.description)
              .fontSize(14).lineHeight(20).fontColor(this.themeSubtext)
              .maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
          }
        } else {
          Text('暂无简介').fontSize(14).fontColor(this.themeSubtext).opacity(0.75).width('100%')
        }
        Row() {
          Shape() {
            Path().commands(this.metadataOpen ? DETAIL_CHEVRON_UP : DETAIL_CHEVRON_DOWN)
              .fill(this.themeSubtext).strokeWidth(0)
          }.viewPort({ x: 0, y: 0, width: '24px', height: '24px' }).width(20).height(20)
        }.width('100%').justifyContent(FlexAlign.Center).padding({ top: 2 })
      }
      .width('100%')
      .onClick(() => { this.metadataOpen = !this.metadataOpen; })

      if (this.metadata && this.metadata.genre.length > 0) {
        if (this.metadataOpen) {
          Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Center }) {
            this.genreChips()
          }.width('100%')
        } else {
          Scroll() {
            Row() {
              this.genreChips()
            }
          }.width('100%').scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
        }
      }
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%').padding({ left: 16, right: 16, bottom: 8 })
  }

  @Builder
  private genreChips() {
    ForEach(this.metadata?.genre ?? [], (genre: string) => {
      Text(genre).fontSize(12).fontColor(this.themeText)
        .padding({ left: 10, right: 10, top: 5, bottom: 5 })
        .backgroundColor(this.themeCardBg)
        .border({ width: 1, color: this.themeDivider, radius: 8 })
        .margin({ right: 6, bottom: 6 })
        .bindMenu([
          { value: '复制标签', action: () => { this.copyDetailText(genre, genre); } }
        ])
    }, (genre: string) => genre)
  }

  private chapterSubtitle(chapter: ChapterSummary): string {
    const parts: string[] = [];
    const upload = new Date(uploadTimestamp(chapter) ?? NaN);
    if (Number.isFinite(upload.getTime())) parts.push(upload.toLocaleDateString());
    const downloadStatus = chapterDownloadStatusText(chapter, this.downloadTasks, this.downloadWaitingForWifi);
    if (downloadStatus) parts.push(downloadStatus);
    if (chapter.id === this.savedChapterId && this.savedPageIndex > 0 && !chapter.read) {
      parts.push(`第 ${this.savedPageIndex + 1} 页`);
    }
    if (chapter.scanlator) parts.push(chapter.scanlator);
    return parts.join(' · ');
  }

  private updateMissingChapters(): void {
    const numbers = new Set<number>();
    for (const chapter of this.chapterList) {
      const number = Math.floor(chapter.chapterNumber);
      if (Number.isFinite(number) && number > 0) numbers.add(number);
    }
    const ordered = Array.from(numbers).sort((left: number, right: number): number => left - right);
    this.missingBeforeNumber.clear();
    ordered.forEach((number: number, index: number) => this.missingBeforeNumber.set(number, number - index - 1));
    this.missingChapterCount = (ordered[ordered.length - 1] ?? 0) - ordered.length;
  }

  private gapBeforeChapter(index: number): number {
    if (this.hideMissingChapters) return 0;
    const before = this.visibleChapters[index - 1];
    const after = this.visibleChapters[index];
    const descending = this.prefs.direction === 'DESC';
    const lower = descending ? after : before;
    const higher = descending ? before : after;
    const high = higher?.chapterNumber;
    if (high === undefined || !Number.isFinite(high) || high < 0) return 0;
    const low = lower?.chapterNumber;
    if (low !== undefined && (!Number.isFinite(low) || low < 0)) return 0;
    const missingBeforeHigh = this.missingBeforeNumber.get(Math.floor(high)) ?? 0;
    const missingBeforeLow = this.missingBeforeNumber.get(Math.floor(low ?? 0)) ?? 0;
    return Math.max(0, missingBeforeHigh - missingBeforeLow);
  }

  @Builder
  private chapterGapDivider(count: number) {
    Row({ space: 16 }) {
      Divider().layoutWeight(1).color(this.themeDivider)
      Text(`缺少 ${count} 章`).fontSize(12).fontColor(this.themeSubtext).maxLines(1)
      Divider().layoutWeight(1).color(this.themeDivider)
    }.width('100%').padding({ left: 16, right: 16, top: 8, bottom: 8 })
  }

  @Builder
  private chapterSwipeLabel(label: string) {
    Text(label)
      .fontSize(13).fontColor(this.themePrimary)
      .backgroundColor(this.themePrimaryContainer)
      .width(88).height('100%')
      .textAlign(TextAlign.Center)
  }

  private openCategoryPanel(): void {
    this.categoryPanelOpen = true;
    this.detailScroller.scrollEdge(Edge.Top);
  }

  @Builder
  private detailContentHeader() {
    Column() {
      this.mangaHeader()

      Row() {
        Button({ type: ButtonType.Normal }) {
          Column({ space: 4 }) {
            Shape() {
              Path().commands(this.favorite ? DETAIL_FAVORITE : DETAIL_FAVORITE_OUTLINE)
                .fill(this.favorite ? this.themePrimary : this.themeSubtext).strokeWidth(0)
            }.viewPort({ x: 0, y: 0, width: '24px', height: '24px' }).width(20).height(20)
            Text(this.favorite ? '已在书架' : '加入书架').fontSize(12)
              .fontColor(this.favorite ? this.themePrimary : this.themeSubtext)
              .maxLines(2).textAlign(TextAlign.Center)
          }.width('100%').justifyContent(FlexAlign.Center)
        }
        .layoutWeight(1).height(60).backgroundColor(Color.Transparent)
        .enabled(this.mangaId.length > 0 && !this.savingFavorite && !this.removingCbz)
        .opacity(this.mangaId.length > 0 && !this.savingFavorite && !this.removingCbz ? 1 : 0.65)
        .accessibilityText(this.favorite ? '已在书架，长按编辑分类' : '加入书架')
        .onClick(() => { this.saveFavorite(!this.favorite); })
        .priorityGesture(LongPressGesture().onAction(() => { if (this.favorite) this.openCategoryPanel(); }))

        Button({ type: ButtonType.Normal }) {
          Column({ space: 4 }) {
            Shape() {
              Path().commands(DETAIL_PREDICTION)
                .fill(this.currentInterval < 0 ? this.themePrimary : this.themeSubtext).strokeWidth(0)
            }.viewPort({ x: 0, y: 0, width: '24px', height: '24px' }).width(20).height(20)
            Text(this.nextReleaseAt <= 0 ? '无' : this.releaseDaysRemaining() === 0 ? '即将更新' : `${this.releaseDaysRemaining()} 天`)
              .fontSize(12).fontColor(this.currentInterval < 0 ? this.themePrimary : this.themeSubtext)
              .maxLines(2).textAlign(TextAlign.Center)
          }.width('100%').justifyContent(FlexAlign.Center)
        }
        .layoutWeight(1).height(60).backgroundColor(Color.Transparent)
        .enabled(this.favorite).opacity(this.favorite ? 1 : 0.65)
        .accessibilityText(this.nextReleaseAt <= 0 ? '暂无更新预测' : '更新预测')
        .onClick(() => { this.loadReleaseInterval(true); })

        Button({ type: ButtonType.Normal }) {
          Column({ space: 4 }) {
            Shape() {
              Path().commands(this.trackingBinding ? DETAIL_TRACKED : DETAIL_TRACKING)
                .fill(this.trackingBinding !== undefined ? this.themePrimary : this.themeSubtext).strokeWidth(0)
            }.viewPort({ x: 0, y: 0, width: '24px', height: '24px' }).width(20).height(20)
            Text('进度记录').fontSize(12)
              .fontColor(this.trackingBinding !== undefined ? this.themePrimary : this.themeSubtext)
              .maxLines(2).textAlign(TextAlign.Center)
          }.width('100%').justifyContent(FlexAlign.Center)
        }
        .layoutWeight(1).height(60).backgroundColor(Color.Transparent)
        .enabled(!this.trackingBusy).opacity(!this.trackingBusy ? 1 : 0.65)
        .accessibilityText(this.trackingOpen ? '收起进度记录' : this.trackingBinding ? '进度记录，已绑定 MangaUpdates' : '进度记录')
        .onClick(() => { if (this.trackingOpen) this.trackingOpen = false; else this.openTracking(); })

        if (this.mangaId.indexOf(':') > 0 && !this.isImportedCbz()) {
          Button({ type: ButtonType.Normal }) {
            Column({ space: 4 }) {
              Stack({ alignContent: Alignment.Center }) {
                Circle({ width: 18, height: 18 }).fill(Color.Transparent).stroke(this.themeSubtext).strokeWidth(1.6)
                Ellipse({ width: 9, height: 18 }).fill(Color.Transparent).stroke(this.themeSubtext).strokeWidth(1.4)
                Row().width(17).height(1.4).backgroundColor(this.themeSubtext)
              }.width(20).height(20)
              Text(this.openingWeb ? '正在打开…' : 'WebView').fontSize(12).fontColor(this.themeSubtext)
                .maxLines(2).textAlign(TextAlign.Center)
            }.width('100%').justifyContent(FlexAlign.Center)
          }
          .layoutWeight(1).height(60).backgroundColor(Color.Transparent)
          .enabled(!this.openingWeb).opacity(!this.openingWeb ? 1 : 0.65)
          .accessibilityText('WebView')
          .onClick(() => { this.openWebPage(); })
        }
      }.width('100%').padding({ left: 16, right: 16, top: 8, bottom: 8 })
      if (this.trackingOpen) this.trackingPanel()

      if (this.intervalOpen) {
        Column({ space: 8 }) {
          Text('智能更新').fontSize(16).fontWeight(FontWeight.Medium)
          Text(this.currentInterval < 0 ? `已设置每 ${-this.currentInterval} 天检查一次更新` :
            this.nextReleaseAt > 0 && this.currentInterval > 0 ?
              `预计 ${this.releaseDaysRemaining()} 天后更新，预测间隔 ${this.currentInterval} 天` : '没有可用的自动更新预测')
            .fontSize(13)
          if (this.intervalEditable) {
            Text('自定义更新间隔（天）').fontSize(13)
            TextPicker({ range: RELEASE_INTERVAL_OPTIONS, selected: this.intervalDraft })
              .height(128)
              .enabled(!this.intervalBusy)
              .onChange((_value: string | string[], index: number | number[]) => {
                if (typeof index === 'number') this.intervalDraft = index;
              })
          }
          Row({ space: 8 }) {
            Button('取消').fontSize(12).enabled(!this.intervalBusy).onClick(() => this.intervalOpen = false)
            Button('确定').fontSize(12).enabled(!this.intervalBusy).onClick(() => this.commitReleaseInterval())
          }
        }
        .width('calc(100% - 32vp)')
        .padding(12)
        .backgroundColor(this.themeCardBg)
        .borderRadius(12)
        .margin({ top: 8 })
      }

      this.mangaDescription()

      if (this.categoryPanelOpen) {
        Column() {
          Row() {
            Text('分类').fontSize(13).fontColor(this.themeSubtext)
            Blank()
            if (this.categories.length > 0) {
              Text(this.categorySummary())
                .fontSize(12)
                .fontColor(this.themeSubtext)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .constraintSize({ maxWidth: '60%' })
            }
            Button('完成').fontSize(12).onClick(() => { this.categoryPanelOpen = false; })
          }
          .width('100%')

          if (!this.categoriesLoaded) {
            Text('正在读取分类…').fontSize(12).fontColor(this.themeSubtext).width('100%').margin({ top: 8 })
          } else if (this.categories.length === 0) {
            // summarizeCategoryState() returns the "create one first" hint for an empty list.
            Text(this.categorySummary()).fontSize(12).fontColor(this.themeSubtext).width('100%').margin({ top: 8 })
          } else {
            Scroll() {
              Row() {
                ForEach(this.categories, (item: LibraryCategory) => {
                  Button(item.name)
                    .fontSize(12)
                    .height(30)
                    .backgroundColor(this.categoryIds.indexOf(item.id) >= 0 ? this.themePrimary : this.themeCardBg)
                    .fontColor(this.categoryIds.indexOf(item.id) >= 0 ? this.themeOnPrimary : this.themeText)
                    .enabled(!this.pendingCategoryIds.includes(item.id))
                    .margin({ right: 8 })
                    .onClick(() => this.toggleCategoryMembership(item.id))
                }, (item: LibraryCategory) => item.id)
              }
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .width('100%')
            .margin({ top: 8 })
          }

          if (this.categoryHint.length > 0) {
            Text(this.categoryHint).fontSize(12).fontColor(this.themeError).width('100%').margin({ top: 6 })
          }
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
        .padding({ left: 16, right: 16, top: 12, bottom: 4 })

      }

    }.width('100%')
  }

  @Builder
  private detailChapterHeader() {
    Column() {
      if (this.chapterList.length > 0) {
        Column({ space: 4 }) {
          Row({ space: 8 }) {
            Text(`${this.visibleChapters.length} 章`)
              .fontSize(17).fontWeight(FontWeight.Medium).fontColor(this.themeText)
            if (hasActiveChapterFilters(this.prefs) ||
              activeExcludedScanlators(this.chapterList, this.excludedScanlators).length > 0) {
              Text(chapterPrefsSummary(this.prefs))
                .fontSize(12).fontColor(this.themePrimary)
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
            }
          }.width('100%')
          if (!this.hideMissingChapters && this.missingChapterCount > 0) {
            Text(`缺少 ${this.missingChapterCount} 章`).fontSize(12).fontColor(this.themeError).width('100%')
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 8, bottom: 8 })
        .enabled(this.chapterSelection === '')
        .onClick(() => { if (!hasPageDialog()) this.sortPanelOpen = true; })
        BookDownloadProgress({ mangaId: this.mangaId })
      }
    }.width('100%')
  }

  private chapterFilterState(field: string): TriState {
    return field === 'unread' ? this.prefs.unread :
      field === 'downloaded' ? this.prefs.downloaded : this.prefs.bookmarked;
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
    .onClick(() => this.cycleFilter(field))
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
            if (this.scanlatorOptions().length > 0) {
              Text('按扫描组筛选').fontSize(12).fontColor(this.themeSubtext).width('100%')
                .padding({ left: 16, right: 16, top: 12, bottom: 8 })
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(this.scanlatorOptions(), (group: string) => {
                  Button(this.excludedScanlators.includes(group) ? `已隐藏 · ${group}` : group)
                    .fontSize(12)
                    .height(32)
                    .margin({ right: 8, bottom: 8 })
                    .backgroundColor(this.excludedScanlators.includes(group) ? '#B3261E' : this.themeCardBg)
                    .fontColor(this.excludedScanlators.includes(group) ? '#FFFFFF' : this.themeText)
                    .onClick(() => this.toggleScanlator(group))
                }, (group: string) => group)
              }
              .width('100%')
              .padding({ left: 16, right: 16 })
              if (this.scanlatorHint.length > 0) {
                Text(this.scanlatorHint).fontSize(11).fontColor(this.themeSubtext).width('100%')
                  .padding({ left: 16, right: 16, bottom: 8 })
              }
            }
          } else if (this.chapterFilterTab === 1) {
            ForEach(CHAPTER_SORT_OPTIONS, (option: ChapterSortOption) => {
              Row({ space: 12 }) {
                Text(this.prefs.sortKey === option.key ? (this.prefs.direction === 'ASC' ? '↑' : '↓') : '')
                  .fontSize(16).fontWeight(FontWeight.Bold).fontColor(this.themePrimary)
                  .width(24).textAlign(TextAlign.Center)
                Text(option.label)
                  .fontSize(15)
                  .fontColor(this.prefs.sortKey === option.key ? this.themePrimary : this.themeText)
                  .fontWeight(this.prefs.sortKey === option.key ? FontWeight.Medium : FontWeight.Normal)
                  .layoutWeight(1)
              }
              .width('100%').height(48).padding({ left: 16, right: 16 })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
              .onClick(() => {
                if (this.prefs.sortKey === option.key) this.toggleSortDirection();
                else this.setSortKey(option.key);
              })
            }, (option: ChapterSortOption) => `${option.key}:${this.prefs.sortKey}:${this.prefs.direction}`)
            if (this.sortHint.length > 0) {
              Text(this.sortHint).fontSize(11).fontColor(this.themeSubtext).width('100%')
                .padding({ left: 16, right: 16, top: 4, bottom: 8 })
            }
          } else {
            ForEach([false, true], (useNumber: boolean) => {
              Row({ space: 12 }) {
                Radio({ value: useNumber ? 'number' : 'title', group: 'chapterDisplayMode' })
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
          if (hasActiveChapterFilters(this.prefs) ||
            activeExcludedScanlators(this.chapterList, this.excludedScanlators).length > 0) {
            Row() {
              Button('重置筛选', { type: ButtonType.Normal })
                .fontSize(13)
                .height(36)
                .padding({ left: 16, right: 16 })
                .borderRadius(18)
                .backgroundColor(this.themeCardBg)
                .fontColor(this.themePrimary)
                .onClick(() => this.resetPrefs())
            }.width('100%').padding({ left: 16, right: 16, top: 8, bottom: 16 })
          }
        }.width('100%').padding({ top: 4, bottom: 20 })
      }.flexShrink(1).width('100%').align(Alignment.Top)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }.width('100%').height(LayoutPolicy.wrapContent).backgroundColor(this.themeBg)
  }

  @Builder
  private coverPreviewOverlay() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%').height('100%')
        .backgroundColor('#EB000000')
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
        .onClick(() => { this.coverPreviewOpen = false; })
      Column() {
        if (this.currentCustomCover && !this.customCoverFailed) {
          Image(this.currentCustomCover)
            .width('86%').constraintSize({ maxHeight: '72%' }).objectFit(ImageFit.Contain).borderRadius(12)
        } else if (isManwaCoverUri(this.coverUri)) {
          ManwaCoverImage({ uri: this.coverUri, coverWidth: 260, coverHeight: 370, radius: 12 })
        } else if (this.coverUri && !this.coverFailed) {
          Image(this.coverUri)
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
        if (this.favorite) {
          Button('更换封面', { type: ButtonType.Normal })
            .fontSize(14).height(40).padding({ left: 18, right: 18 }).borderRadius(20)
            .backgroundColor(this.themePrimary).fontColor(this.themeOnPrimary)
            .enabled(!this.customCoverBusy)
            .onClick(() => {
              this.coverPreviewOpen = false;
              this.changeCover(false);
            })
          if (this.currentCustomCover) {
            Button('恢复默认', { type: ButtonType.Normal })
              .fontSize(14).height(40).padding({ left: 18, right: 18 }).borderRadius(20)
              .backgroundColor('#2B2930').fontColor('#F87171')
              .enabled(!this.customCoverBusy)
              .onClick(() => {
                this.coverPreviewOpen = false;
                this.changeCover(true);
              })
          }
        }
      }
      .margin({ bottom: 32 + this.bottomInset })
    }
    .width('100%').height('100%')
    .transition(pageMotion())
  }

  @Builder
  private detailWebPage() {
    Column() {
      Row({ space: 8 }) {
        Button('‹').fontSize(26).width(48).height(48).padding(0)
          .backgroundColor(Color.Transparent).fontColor(this.themeText).accessibilityText('返回')
          .onClick(() => { this.handleDetailsBack(); })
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
  private chapterSelectionAction(icon: Resource, label: string, enabled: boolean, action: () => void) {
    Button({ type: ButtonType.Normal }) {
      SymbolGlyph(icon).fontSize(23).fontColor([this.themeText])
    }.layoutWeight(1).height(44).padding(0).backgroundColor(Color.Transparent)
      .enabled(enabled).accessibilityText(label).onClick(action)
  }

  @Builder
  private detailsToolbar() {
    Row() {
      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r(this.chapterSelection !== '' ? 'sys.symbol.xmark' : 'sys.symbol.arrow_left'))
          .fontSize(22).fontColor([this.themeText])
      }
        .width(48)
        .height(48)
        .backgroundColor(Color.Transparent)
        .accessibilityText(this.chapterSelection !== '' ? '退出多选' : '返回')
        .onClick(() => {
          if (!this.handleDetailsBack()) this.detailsOpen = false;
        })
      if (this.chapterSelection !== '') {
        Text(`已选 ${this.selectedChapters.length} 章`).fontSize(18).fontWeight(FontWeight.Medium).fontColor(this.themeText)
      }
      if (this.chapterSelection === '' && this.visibleChapters.length > 0 && this.chapterScrollIndex > 0) {
        Text(this.title).fontSize(20).fontWeight(FontWeight.Medium).fontColor(this.themeText).layoutWeight(1)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      } else {
        Blank()
      }
      if (this.chapterSelection !== '') {
        Button('全选', { type: ButtonType.Normal }).fontSize(14).height(48)
          .backgroundColor(Color.Transparent).fontColor(this.themePrimary).onClick(() => this.selectVisibleChapters(false))
        Button('反选', { type: ButtonType.Normal }).fontSize(14).height(48)
          .backgroundColor(Color.Transparent).fontColor(this.themePrimary).onClick(() => this.selectVisibleChapters(true))
      } else {
        if (!this.isImportedCbz() && this.chapterList.length > 0) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.arrow_down_to_line')).fontSize(22).fontColor([this.themeText])
          }
            .width(47).height(51).backgroundColor(Color.Transparent).accessibilityText('批量下载')
            .enabled(!this.batchDownloading)
            .bindMenu(this.downloadBatchMenu())
        }
        Button({ type: ButtonType.Circle }) {
          Shape() {
            Path().commands(DETAIL_FILTER)
              .fill(hasActiveChapterFilters(this.prefs) || this.excludedScanlators.length > 0 ? this.themePrimary : this.themeText)
              .strokeWidth(0)
          }.viewPort({ x: 0, y: 0, width: '24px', height: '24px' }).width(22).height(22)
        }
          .width(44).height(48).backgroundColor(Color.Transparent)
          .accessibilityText('排序筛选')
          .enabled(this.chapterList.length > 0)
          .onClick(() => { if (!hasPageDialog()) this.sortPanelOpen = true; })
          .bindSheet($$this.sortPanelOpen, this.chapterFilterSheet(), pageSheetOptions({
            height: SheetSize.FIT_CONTENT,
            title: { title: '章节筛选与排序' },
            backgroundColor: this.themeBg
          }, 'detailChapterFilters', () => { this.sortPanelOpen = false; }))
        Button({ type: ButtonType.Circle }) {
          Shape() {
            Path().commands(DETAIL_MORE).fill(this.themeText).strokeWidth(0)
          }.viewPort({ x: 0, y: 0, width: '24px', height: '24px' }).width(22).height(22)
        }
          .width(44).height(48).backgroundColor(Color.Transparent)
          .accessibilityText('漫画菜单')
          .bindMenu([
            { value: '刷新章节', enabled: !this.refreshing && this.canRefreshChapters(), action: () => this.refreshFromSource() },
            { value: '编辑分类', enabled: this.favorite, action: () => this.openCategoryPanel() },
            { value: '换源', enabled: this.favorite, action: () => this.onMigrate() },
            { value: '编辑封面', enabled: this.favorite && !this.customCoverBusy, action: () => this.showCoverOptions() },
            { value: '分享', enabled: this.mangaId.indexOf(':') > 0 && !this.sharing, action: () => { this.shareManga(); } },
            { value: '备注', action: () => { this.openNotes(); } },
            { value: '全部已读', enabled: this.chapterList.length > 0, action: () => this.markAllRead() },
            { value: this.isImportedCbz() ? '删除本地漫画' : '移出书架',
              enabled: (this.favorite || this.isImportedCbz()) && !this.savingFavorite && !this.removingCbz,
              action: () => this.removeFromLibrary() }
          ])
      }
    }
    .width('100%')
    .height(DETAIL_TOOLBAR_HEIGHT)
    .padding({ left: 4, right: 8 })
  }

  @Builder
  private detailsContent() {
    Column() {
      Blank().height(DETAIL_TOOLBAR_HEIGHT)

      if (this.notice.length > 0) {
        Text(this.notice)
          .fontSize(13)
          .fontColor(this.notice.startsWith('刷新失败') || this.notice.startsWith('删除') ||
            this.notice.startsWith('加入书架失败') || this.notice.startsWith('移出书架失败') || this.notice.startsWith('打开章节失败') ||
            this.notice.startsWith('批量下载失败') || this.notice.startsWith('读取章节失败') ||
            this.notice.startsWith('更新已读状态失败') || this.notice.startsWith('无法分享') || this.notice.startsWith('无法设置封面') ? this.themeError : this.themeSuccess)
          .width('calc(100% - 32vp)')
          .padding(10)
          .backgroundColor(this.themeCardBg)
          .borderRadius(8)
          .margin({ top: 12 })
      }

      Row() {
        if (this.tabletLayout) {
          Scroll() { this.detailContentHeader() }
            .width('40%').constraintSize({ maxWidth: 450 }).height('100%').align(Alignment.Top)
            .contentEndOffset(this.bottomInset)
            .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        }
        Stack({ alignContent: Alignment.BottomEnd }) {
          Refresh({ refreshing: this.refreshing }) {
            List({ scroller: this.detailScroller, initialIndex: Math.min(this.chapterScrollIndex, this.visibleChapters.length) }) {
              ListItem() {
                Column() {
                  if (!this.tabletLayout) this.detailContentHeader()
                  this.detailChapterHeader()
                }.width('100%')
              }
              if (this.visibleChapters.length === 0) {
                ListItem() {
                  Column() {
                    if (this.chapterList.length > 0) {
                      Text('没有符合筛选条件的章节').fontSize(16).fontColor(this.themeSubtext)
                      Button('清除筛选').fontSize(13).margin({ top: 12 }).onClick(() => this.resetPrefs())
                    } else if (this.refreshing || this.loadingChapters) {
                      LoadingProgress().width(32).height(32)
                      Text(this.refreshing ? '正在从来源获取章节…' : '正在读取章节…')
                        .fontSize(14).fontColor(this.themeSubtext).margin({ top: 12 })
                    } else if (this.chapterLoadError.length > 0) {
                      Text(this.chapterLoadError).fontSize(14).fontColor(this.themeError)
                      Button('重试').fontSize(13).margin({ top: 12 }).onClick(() => { this.loadStoredChapters(); })
                    } else {
                      Text('暂无章节').fontSize(18).fontWeight(FontWeight.Medium).fontColor(this.themeText)
                      if (this.canRefreshChapters()) {
                        Button(this.notice.startsWith('刷新失败') ? '重试' : '刷新章节')
                          .fontSize(13).margin({ top: 12 }).onClick(() => { this.refreshFromSource(); })
                      }
                    }
                  }
                  .width('100%').padding({ left: 16, right: 16, top: 48, bottom: 48 })
                }
              }
              LazyForEach(this.chapterRows, (chapter: ChapterSummary, index: number) => {
                ListItem() {
                  Column() {
                    if (this.gapBeforeChapter(index) > 0) this.chapterGapDivider(this.gapBeforeChapter(index))
                    Row() {
                      Column({ space: 6 }) {
                        Row({ space: 4 }) {
                          if (!chapter.read) {
                            Circle().width(8).height(8).fill(this.themePrimary).accessibilityText('未读')
                          }
                          if (chapter.bookmark) {
                            SymbolGlyph($r('sys.symbol.bookmark_fill')).fontSize(16).fontColor([this.themePrimary])
                              .accessibilityText('已添加书签')
                          }
                          Text(this.displaysChapterNumber() && Number.isFinite(chapter.chapterNumber) && chapter.chapterNumber >= 0 ?
                            `第 ${chapter.chapterNumber} 话` : chapter.name)
                            .fontSize(14).fontColor(chapter.read ? this.themeSubtext : this.themeText)
                            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
                        }.width('100%')
                        if (this.chapterSubtitle(chapter)) {
                          Text(this.chapterSubtitle(chapter))
                            .fontSize(12)
                            .fontColor(this.themeSubtext)
                            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                        }
                      }
                      .alignItems(HorizontalAlign.Start)
                      .padding({ top: 12 })
                      .height('100%')
                      .layoutWeight(1)
                      .priorityGesture(LongPressGesture().onAction(() => this.longPressChapter(chapter)))
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
                      .onClick(() => {
                        if (this.chapterSelection !== '') {
                          if (!this.savingSelectedRead && (this.chapterSelection === 'read' || !chapter.downloaded)) {
                            this.toggleChapterSelection(chapter.id);
                          }
                        } else {
                          this.openChapter(chapter);
                        }
                      })
                      if (this.chapterSelection !== '') {
                        Checkbox()
                          .select(this.selectedChapters.includes(chapter.id))
                          .enabled(!this.savingSelectedRead && (this.chapterSelection === 'read' || !chapter.downloaded))
                          .accessibilityText(`选择${chapter.name}`)
                          .onChange((checked: boolean) => {
                            if (checked !== this.selectedChapters.includes(chapter.id)) this.toggleChapterSelection(chapter.id);
                          })
                      } else {
                        if (!this.isImportedCbz() || chapter.downloaded) {
                          Stack() {
                            if (this.chapterDownloadProgress(chapter).length > 0) {
                              Text(this.chapterDownloadProgress(chapter)).fontSize(12).fontColor(this.themePrimary)
                            } else {
                              Shape() {
                                Path().commands(chapter.downloaded ? DETAIL_DOWNLOAD_DONE : DETAIL_DOWNLOAD_IDLE)
                                  .fill(chapter.downloaded ? this.themePrimary : this.themeSubtext)
                                  .strokeWidth(0)
                              }.viewPort({ x: 0, y: 0, width: '24px', height: '24px' }).width(24).height(24)
                            }
                          }
                            .width(43).height(43).margin({ left: 4 })
                            .accessibilityText(chapter.downloaded ? '已下载' : `下载 ${this.chapterDownloadProgress(chapter)}`.trim())
                            .accessibilityDescription(chapterDownloadStatusText(chapter, this.downloadTasks, this.downloadWaitingForWifi))
                            .bindMenu([
                              { value: '下载', enabled: !this.isImportedCbz() && !chapter.downloaded, action: () => { this.downloadBatch('all', [chapter.id]); } },
                              { value: '导出 CBZ', enabled: chapter.downloaded && !this.exportingCbz,
                                action: () => { this.exportCbz(chapter); } },
                              { value: '删除离线副本', enabled: !this.isImportedCbz() && chapter.downloaded && !this.deletingOffline,
                                action: () => this.confirmDeleteOffline(chapter) }
                            ])
                        }
                      }
                    }
                    .width('100%')
                    .height(62)
                    .padding({ left: 16, right: 12 })
                    .backgroundColor(this.selectedChapters.includes(chapter.id) ? this.themeHighlight : this.themeShellBg)
                    if (index === this.visibleChapters.length - 1 && this.gapBeforeChapter(index + 1) > 0) {
                      this.chapterGapDivider(this.gapBeforeChapter(index + 1))
                    }
                  }.width('100%')
                }
                .swipeAction({
                  start: this.chapterSelection === '' && this.chapterSwipeStartAction !== '禁用' ? {
                    builder: () => { this.chapterSwipeLabel(this.swipeActionLabel(chapter, this.chapterSwipeStartAction)); },
                    actionAreaDistance: 32,
                    onAction: () => { if (this.chapterSelection === '') this.executeChapterSwipe(chapter, this.chapterSwipeStartAction); }
                  } : undefined,
                  end: this.chapterSelection === '' && this.chapterSwipeEndAction !== '禁用' ? {
                    builder: () => { this.chapterSwipeLabel(this.swipeActionLabel(chapter, this.chapterSwipeEndAction)); },
                    actionAreaDistance: 32,
                    onAction: () => { if (this.chapterSelection === '') this.executeChapterSwipe(chapter, this.chapterSwipeEndAction); }
                  } : undefined
                })
              }, (chapter: ChapterSummary, index: number) =>
                `${index}:${this.gapBeforeChapter(index)}:${index === this.visibleChapters.length - 1 ? this.gapBeforeChapter(index + 1) : 0}:` +
                `${chapter.id}:${chapter.name}:${chapter.chapterNumber}:${chapter.bookmark === true}:${chapter.read === true}:` +
                `${chapter.downloaded === true}:${chapter.pageCount}:${chapter.dateUpload ?? ''}:${chapter.scanlator ?? ''}:` +
                `${chapter.id === this.savedChapterId ? this.savedPageIndex : 0}:${this.displaysChapterNumber()}`)
              if (this.visibleChapters.length > 0 && this.chapterSelection === '') {
                ListItem() { Column().height(72) }
              }
            }
            .width('100%').height('100%')
            .cachedCount(4)
            .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
            .contentEndOffset(this.chapterSelection !== '' && this.selectedChapters.length > 0 ? 0 : this.bottomInset)
            .divider({ strokeWidth: 1, color: this.themeDivider, startMargin: 16 })
            .onDidScroll(() => {
              const offset = this.detailScroller.currentOffset().yOffset;
              this.coverScrollProgress = Math.max(0, Math.min(1, offset / 64));
              if (!this.readButtonCompact && offset > 24) this.readButtonCompact = true;
            })
            .onReachStart(() => {
              this.coverScrollProgress = 0;
              this.readButtonCompact = false;
            })
            .onScrollIndex((first: number) => {
              if (this.detailsOpen && !this.readerOpen && this.visibleChapters.length > 0 && first >= 0) {
                this.chapterScrollIndex = Math.min(first, this.visibleChapters.length);
              }
            })
          }
          .width('100%').height('100%')
          .pullToRefresh(this.chapterSelection === '' && !this.refreshing && this.canRefreshChapters())
          .onRefreshing(() => {
            if (this.chapterSelection === '' && this.canRefreshChapters()) this.refreshFromSource();
          })
          if (this.visibleChapters.length > 0 && this.chapterSelection === '' && (this.openingReading || continueChapter(
            filterExcludedScanlators(this.chapterList, this.excludedScanlators), this.savedChapterId, this.prefs) !== undefined)) {
            ChapterReadButton({
              compact: this.readButtonCompact,
              busy: this.openingReading,
              resume: this.savedChapterId.length > 0,
              gripActive: this.detailsOpen && this.detailForeground && !this.readerOpen && !this.webAddress &&
                !this.notesOpen && !this.coverPreviewOpen,
              onRead: (): void => { this.openReading(); }
            })
          }
        }
        .width('100%').layoutWeight(1).height('100%')
      }.width('100%').layoutWeight(1)
      if (this.chapterSelection !== '' && this.selectedChapters.length > 0) {
        Row() {
            if (this.chapterSelection === 'read') {
              if (this.selectedRows().some((chapter: ChapterSummary): boolean => !chapter.bookmark)) {
                this.chapterSelectionAction($r('sys.symbol.bookmark'), '添加书签', true, () => { this.setSelectedBookmark(true); })
              } else {
                this.chapterSelectionAction($r('sys.symbol.bookmark_fill'), '取消书签', true, () => { this.setSelectedBookmark(false); })
              }
              if (this.selectedRows().some((chapter: ChapterSummary): boolean => !chapter.read)) {
                this.chapterSelectionAction($r('sys.symbol.checkmark'), '标记已读', true, () => { this.setSelectedRead(true); })
              }
              if (this.selectedRows().some((chapter: ChapterSummary): boolean =>
                chapter.read || (chapter.lastPageRead ?? 0) > 0 ||
                (chapter.id === this.savedChapterId && (this.savedPageIndex > 0 || this.hasSavedPageOffset)))) {
                this.chapterSelectionAction($r('sys.symbol.arrow_2_circlepath'), '标记未读', true, () => { this.setSelectedRead(false); })
              }
              if (this.selectedChapters.length === 1) {
                this.chapterSelectionAction($r('sys.symbol.arrow_left_to_line'), '此前章节已读', true, () => this.markPreviousRead())
              }
            }
            if (!this.isImportedCbz() && this.selectedRows().some((chapter: ChapterSummary): boolean => !chapter.downloaded)) {
              this.chapterSelectionAction($r('sys.symbol.arrow_down_to_line'), '下载所选', true, () => {
                const selected = this.selectedChapters.slice();
                this.cancelChapterSelection();
                this.downloadBatch('all', selected);
              })
            }
            if (!this.isImportedCbz() && this.selectedRows().some((chapter: ChapterSummary): boolean => chapter.downloaded)) {
              this.chapterSelectionAction($r('sys.symbol.trash'), '删除离线副本', !this.deletingOffline,
                () => this.confirmDeleteSelectedOffline())
            }
          }
          .enabled(!this.savingSelectedRead && !this.batchDownloading)
          .padding({ left: 12, right: 12, top: 8, bottom: 8 + this.bottomInset })
        .width('100%')
        .backgroundColor(this.themeCardBg)
        .border({ width: { top: 1 }, color: this.themeDivider })
      }
    }
    .width('100%')
    .height('100%')
    .visibility(this.webAddress || this.notesOpen ? Visibility.Hidden : Visibility.Visible)
  }

  @Builder
  private detailsNotesPage() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Button('‹', { type: ButtonType.Normal }).fontSize(28).width(48).height(48).padding(0)
          .backgroundColor(Color.Transparent).fontColor(this.themeText).accessibilityText('返回')
          .enabled(!this.notesBusy).onClick(() => this.handleDetailsBack())
        Column({ space: 2 }) {
          Text('编辑备注').fontSize(20).fontWeight(FontWeight.Medium).fontColor(this.themeText)
          Text(this.title).fontSize(13).fontColor(this.themeSubtext).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Button('保存备注').fontSize(13).enabled(!this.notesBusy).onClick(() => { this.saveNotes(); })
      }.width('100%').height(56).padding({ right: 16 })
      if (this.notice === '保存备注失败') Text(this.notice).fontSize(13).fontColor(this.themeError)
      TextArea({ text: this.notesDraft, placeholder: '漫画备注' })
        .layoutWeight(1).width('calc(100% - 32vp)')
        .enabled(!this.notesBusy).onChange((value: string) => { this.notesDraft = value; })
        .margin({ bottom: 16 })
    }.width('100%').height('100%').backgroundColor(this.themeBg)
    .transition(pageMotion())
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      if (this.detailForeground && !this.readerOpen && !this.webAddress && !this.notesOpen && !this.coverPreviewOpen) {
        DetailCoverBackdrop({
          uri: this.currentCustomCover && !this.customCoverFailed ? this.currentCustomCover :
            this.coverFailed ? '' : this.coverUri,
          toolbarHeight: DETAIL_TOOLBAR_HEIGHT,
          visibilityFactor: !this.coverHeaderVisible || this.chapterScrollIndex > 0 ? 0 : 1 - this.coverScrollProgress
        })
      }
      this.detailsContent()
      if (!this.webAddress && !this.notesOpen) {
        Column()
          .width('100%').height(this.notice.length > 0 ? DETAIL_TOOLBAR_HEIGHT : DETAIL_TOOLBAR_HEIGHT + 12)
          .linearGradient({ direction: GradientDirection.Bottom, colors: [
            [this.themeBg, 0],
            [this.themeBg, 0.65],
            ['#D2' + this.themeBg.substring(1), 0.74],
            ['#70' + this.themeBg.substring(1), 0.86],
            ['#20' + this.themeBg.substring(1), 0.95],
            ['#00' + this.themeBg.substring(1), 1]
          ] })
          .opacity(this.chapterScrollIndex > 0 ? 1 : this.coverScrollProgress)
          .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
        this.detailsToolbar()
      }
      if (this.refreshNotice && !this.webAddress && !this.notesOpen && !this.coverPreviewOpen && !this.readerOpen) {
        Row({ space: 8 }) {
          SymbolGlyph(this.chapterList.length > 0 ? $r('sys.symbol.checkmark_circle_fill') : $r('sys.symbol.info_circle'))
            .fontSize(18).fontColor([this.themeText]).accessibilityLevel('no')
          Text(this.refreshNotice).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.themeText)
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .constraintSize({ maxWidth: '90%', minHeight: 44 })
        .padding({ left: 14, right: 16, top: 10, bottom: 10 })
        .margin({ top: 64 })
        .backgroundColor(this.themeCardBg).borderRadius(22)
        .border({ width: 1, color: this.themeDivider })
        .hitTestBehavior(HitTestMode.None)
        .transition(TransitionEffect.asymmetric(
          TransitionEffect.translate({ y: -8 }).combine(TransitionEffect.OPACITY)
            .animation({ duration: 220, curve: Curve.EaseOut }),
          TransitionEffect.OPACITY.animation({ duration: 360, curve: Curve.EaseInOut })
        ))
      }
      if (this.webAddress) this.detailWebPage()
      else if (this.notesOpen) this.detailsNotesPage()
      if (this.coverPreviewOpen) this.coverPreviewOverlay()
    }.width('100%').height(LayoutPolicy.matchParent)
    .padding(this.sideCutoutInsets)
    .backgroundColor(this.themeBg)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
  }
}
