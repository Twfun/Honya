import { SHEET_RESIZE_MOTION, bottomSheetMotion, pageMotion, panelMotion } from './components/PageMotion';
import { askPageDialog, hasPageDialog } from './components/PageDialogs';
import { LengthMetrics } from '@kit.ArkUI';
import { inputConsumer, KeyCode, KeyEvent as SystemKeyEvent } from '@kit.InputKit';
import { AppThemePreset, readableThemeAccent, resolveThemeTokens } from '../core/data/ThemePalette';
import { READER_ICON_PATHS, READER_MODE_ICONS, READER_ORIENTATION_ICONS } from '../core/reader/ReaderIcons';
import { readReaderCinemaHud, saveReaderCinemaHud } from '../core/reader/ReaderDisplayPreferences';
import { setSystemBarOverride } from '../core/data/AppearancePreferences';
import { readPageTransitions, savePageTransitions } from '../core/reader/ReaderDisplayPreferences';
import { webview } from '@kit.ArkWeb';
import { publicWebAddress, publicWebUsesDomStorage } from '../core/source/rules/LegadoHttp';
import fileUri from '@ohos.file.fileuri';
import { uniformTypeDescriptor } from '@kit.ArkData';
import { systemShare } from '@kit.ShareKit';
import { pasteboard } from '@kit.BasicServicesKit';
import systemDateTime from '@ohos.systemDateTime';
import picker from '@ohos.file.picker';
import { readDocumentBytes } from '../core/platform/DocumentFile';
import { safeFileWrite } from '../core/platform/PlatformIo';
import { cbzPageExtension } from '../core/reader/Api26ImageCache';
import { storeMangaCover } from '../core/library/CustomMangaCover';
import { image } from '@kit.ImageKit';
import { cropReaderBorders } from '../core/reader/ReaderBorderCrop';
import { window } from '@kit.ArkUI';
import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { readReaderLongTap, saveReaderLongTap, readDrawUnderCutout, saveDrawUnderCutout, readReaderFullscreen, saveReaderFullscreen, ReaderVerticalNavigatorSettings, readReaderVerticalNavigator, saveReaderVerticalNavigator, readShowPageNumber, saveShowPageNumber, readKeepScreenOn, saveKeepScreenOn, readShowReadingMode, readReaderTheme, saveReaderTheme, readReaderOrientation, saveReaderOrientation,
  READER_ORIENTATION_LABELS, readReaderCrop, saveReaderCrop, DEFAULT_READER_COLOR_FILTER, ReaderColorFilterSettings,
  readReaderColorFilter, saveReaderColorFilter, readReaderChapterSkips, DEFAULT_READER_CHAPTER_SKIPS,
  ReaderChapterSkipSettings, readWifiOnlyPreload, DEFAULT_READER_FLASH, ReaderFlashSettings,
  readReaderFlashSettings, readReaderBrightness, saveReaderBrightness, ReaderBrightness, readWebtoonSidePadding, saveWebtoonSidePadding, readChapterTransition, saveChapterTransition,
  READER_TAP_ZONES, READER_TAPPING_INVERT_MODES, READER_IMAGE_SCALE_TYPES, READER_ZOOM_STARTS,
  DEFAULT_READER_VIEWER_SETTINGS, ReaderViewerSettings, readReaderViewerSettings, saveReaderViewerSetting } from '../core/reader/ReaderDisplayPreferences';
import { backDispatcher } from '../core/navigation/BackDispatcher';
import { LibraryRepository, localComicKey } from '../core/library/LibraryRepository';
import { ChapterSummary, MangaReaderSettings, PageDescriptor, ReaderCommand, ReaderMode, ReaderModeChoice, ReaderSettings,
  isContinuousReaderMode, readerModeLabel, READER_MODE_CHOICES } from '../core/domain/Models';
import { mangaUpdatesRuntime } from '../core/tracking/MangaUpdatesRuntime';
import { libraryRuntime } from '../core/data/LibraryRuntime';
import { updatesPreferences } from '../core/data/UpdatesPreferences';
import { imageRuntime } from '../core/reader/ImageRuntime';
import { Api26ImageCache, decodeReaderTransitionPreview, hasAvifFileHeader, ImageHttpError, longPageDecodeSize, UnsupportedAvifError }
  from '../core/reader/Api26ImageCache';
import { ReaderLongImage } from './components/ReaderLongImage';
import { downloadRuntime } from '../core/reader/DownloadRuntime';
import { checkDownloadedPages, isUsableLocalFile, localUriToPath } from '../core/reader/DownloadedFileCheck';
import { ChapterDirection, adjacentChapterId, hasAdjacentChapter, readerChapterCandidates, ChapterOrder,
  downloadAheadCandidates, webtoonEpisodeNumber } from '../core/reader/ChapterNavigation';
import { decodeChapterPrefs } from '../core/library/ChapterFlags';
import { refreshChapterPages, samePageRequest, storeCurrentChapterPages, withChapterPageRefresh } from '../core/reader/ChapterPageStore';
import type { OnlineImageScope } from '../core/reader/ImageSourceResolver';
import { isMangaDexPage } from '../core/source/rules/MangaDexPublic';
import { MANGABZ_PAGE } from '../core/source/rules/MangabzPublic';
import { UTIFA_PAGE } from '../core/source/rules/UtifaPublic';
import { DBM_CN_PAGE } from '../core/source/rules/DbMultiverseCnPublic';
import { DB_NEW_HOPE_PAGE } from '../core/source/rules/DbNewHopePublic';
import { TERRA_HISTORICUS_PAGE } from '../core/source/rules/TerraHistoricusPublic';
import { MANGADOT_ORIGIN } from '../core/source/rules/MangaDotPublic';
import { sourceRuntime } from '../core/source/SourceRuntime';
import { sourcePreferences } from '../core/data/SourcePreferences';
import { screenPrivacy } from '../core/data/ScreenPrivacy';
import { RequestCancellation } from '../core/source/rules/LegadoHttp';
import { ReaderFlashOptions } from './components/ReaderFlashOptions';
import { ChapterListDataSource } from './components/ChapterListDataSource';

const READER_SETTINGS_TAB_HEIGHT = 52;
const READER_SHEET_HANDLE_HEIGHT = 24;
const READER_MODE_SHORT_LABELS: string[] = ['全局', '左→右', '右→左', '竖页', '条漫', '有空隙', '双页'];

type ReaderQuickStrip = 'none' | 'mode' | 'orientation' | 'chapterLink';

interface ReaderHudColors {
  dark: boolean;
  scrim: string;
  surface: string;
  border: string;
  accent: string;
  trackRest: string;
  text: string;
  subtext: string;
  activePill: string;
  activeIcon: string;
}

const READER_FILTER_MODES: string[] = ['默认', '正片叠底', '滤色', '叠加', '变亮', '变暗'];
const READER_FILTER_BLEND: BlendMode[] = [
  BlendMode.SRC_OVER, BlendMode.MODULATE, BlendMode.SCREEN, BlendMode.OVERLAY, BlendMode.LIGHTEN, BlendMode.DARKEN
];
const READER_FILTER_CHANNELS: string[] = ['R', 'G', 'B', 'A'];
const READER_FILTER_CHANNEL_NAMES: string[] = ['红色', '绿色', '蓝色', '透明度'];
const READER_FILTER_SHIFTS: number[] = [16, 8, 0, 24];

interface ReaderHudAction {
  icon: string;
  label: string;
  enabled: boolean;
  action: () => void;
  size?: number;
  width?: number;
  height?: number;
  active?: boolean;
  rotation?: number;
}

interface ReaderIconStyle {
  icon: string;
  size: number;
  color: string;
}

interface ReaderTapDiagram {
  index: number;
  vertical: boolean;
  selected: boolean;
}

interface ReaderTapRegion {
  readonly left: number;
  readonly top: number;
  readonly width: number;
  readonly height: number;
  readonly direction: number;
  label: string;
}

interface ReaderSettingOption {
  readonly label: string;
  readonly selected: boolean;
  readonly action: () => void;
}

interface ReaderSwitchOption {
  readonly label: string;
  readonly selected: boolean;
  readonly enabled: boolean;
  readonly onToggle: (checked: boolean) => void;
}

interface ContinuousPosition {
  pageIndex: number;
  scrollRatio: number;
}

interface PageImageState {
  readonly request: number;
  readonly url: string;
  readonly failed: boolean;
  readonly unsupportedAvif?: boolean;
  readonly rateLimited?: boolean;
  readonly failedUrl?: string;
  readonly skipLocal?: boolean;
  readonly decodeSize?: ImageSourceSize;
  readonly region?: image.Region;
  readonly cropped?: image.PixelMap;
  readonly cropEvicted?: boolean;
  readonly transitionPreview?: image.PixelMap | null;
}

interface ReaderChapterPages {
  readonly pages: PageDescriptor[];
  readonly images: PageImageState[];
}

interface ReaderChapterLoad {
  readonly pages: Promise<PageDescriptor[]>;
  readonly cancellation: RequestCancellation;
  readonly wanted: () => boolean;
}

interface ReaderImageLoad {
  readonly task: Promise<void>;
  readonly chapterId: string;
  readonly request: number;
  readonly cancellation: RequestCancellation;
  preloading: boolean;
}

interface ReaderPagePosition {
  readonly chapterId: string;
  readonly index: number;
}

class ContinuousPageIndexes implements IDataSource {
  private items: ReaderPagePosition[] = [];
  private readonly starts: Map<string, number> = new Map();
  private readonly listeners: Set<DataChangeListener> = new Set();

  totalCount(): number { return this.items.length; }
  getData(index: number): ReaderPagePosition { return this.items[index]; }
  indexOf(chapterId: string, index: number = 0): number {
    const start = this.starts.get(chapterId);
    if (start === undefined || index < 0) return -1;
    const position = start + index;
    return this.items[position]?.chapterId === chapterId ? position : -1;
  }

  private updateStarts(): void {
    this.starts.clear();
    this.items.forEach((item: ReaderPagePosition, position: number) => {
      if (item.index === 0) this.starts.set(item.chapterId, position);
    });
  }

  registerDataChangeListener(listener: DataChangeListener): void { this.listeners.add(listener); }
  unregisterDataChangeListener(listener: DataChangeListener): void { this.listeners.delete(listener); }

  reset(chapterId: string, count: number): void {
    this.items = this.positions(chapterId, count);
    this.updateStarts();
    this.listeners.forEach((listener: DataChangeListener) =>
      listener.onDatasetChange([{ type: DataOperationType.RELOAD }]));
  }

  insert(chapterId: string, count: number, before: boolean): void {
    if (count === 0 || this.indexOf(chapterId) >= 0) return;
    const index = before ? 0 : this.items.length;
    const added = this.positions(chapterId, count);
    this.items = before ? added.concat(this.items) : this.items.concat(added);
    this.updateStarts();
    this.listeners.forEach((listener: DataChangeListener) =>
      listener.onDatasetChange([{ type: DataOperationType.ADD, index, count }]));
  }

  remove(chapterId: string): void {
    const index = this.indexOf(chapterId);
    if (index < 0) return;
    const count = this.items.filter((item: ReaderPagePosition): boolean => item.chapterId === chapterId).length;
    this.items.splice(index, count);
    this.updateStarts();
    this.listeners.forEach((listener: DataChangeListener) =>
      listener.onDatasetChange([{ type: DataOperationType.DELETE, index, count }]));
  }

  resize(chapterId: string, count: number): void {
    const start = this.indexOf(chapterId);
    if (start < 0) return;
    const previous = this.items.filter((item: ReaderPagePosition): boolean => item.chapterId === chapterId).length;
    const delta = count - previous;
    if (delta === 0) return;
    const index = start + Math.min(previous, count);
    if (delta < 0) this.items.splice(index, -delta);
    else this.items = this.items.slice(0, index).concat(this.positions(chapterId, count).slice(previous), this.items.slice(index));
    this.updateStarts();
    this.listeners.forEach((listener: DataChangeListener) => listener.onDatasetChange([
      { type: delta < 0 ? DataOperationType.DELETE : DataOperationType.ADD, index, count: Math.abs(delta) }
    ]));
  }

  private positions(chapterId: string, count: number): ReaderPagePosition[] {
    const positions: ReaderPagePosition[] = [];
    for (let index = 0; index < count; index++) positions.push({ chapterId, index });
    return positions;
  }
}

@Component
export struct ReaderPage {
  @StorageProp('appForeground') @Watch('onReaderForegroundChanged') private appForeground: boolean = false;
  @StorageProp('appLockBlocked') @Watch('onReaderForegroundChanged') private appLockBlocked: boolean = true;
  @StorageProp('appReaderPreloadNetwork') @Watch('onReaderPreloadNetworkChanged') private readerPreloadNetwork: boolean = false;
  @StorageProp('appTopInset') @Watch('rememberHudInsets') private topInset: number = 0;
  @StorageProp('appBottomInset') @Watch('rememberHudInsets') private bottomInset: number = 0;
  @StorageProp('appThemeError') private themeError: string = '#AD241D';
  @StorageProp('appThemeBg') @Watch('syncReaderBarColors') private themeBg: string = '#FFFBFE';
  @StorageProp('appThemeCardBg') private themeCardBg: string = '#F3EDF7';
  @StorageProp('appThemePrimary') private themePrimary: string = '#6750A4';
  @StorageProp('appThemeOnPrimary') private themeOnPrimary: string = '#FFFFFF';
  @StorageProp('appThemeHighlight') private themeHighlight: string = '#E8DEF8';
  @StorageProp('appThemeText') private themeText: string = '#1D1B20';
  @StorageProp('appThemeSubtext') private themeSubtext: string = '#49454F';
  @StorageProp('appThemeDivider') private themeDivider: string = '#ECE9EF';
  @StorageProp('appThemeDark') @Watch('syncReaderBarColors') private themeDark: boolean = false;
  @StorageProp('appThemeAmoled') @Watch('syncReaderBarColors') private themeAmoled: boolean = false;
  @StorageProp('appThemePreset') @Watch('syncReaderBarColors') private themePreset: AppThemePreset = 'default';
  @StorageProp('appThemeNavBg') private themeNavBg: string = '#EEF2F8';
  @StorageProp('appThemePrimaryContainer') private themePrimaryContainer: string = '#EADDFF';
  @Prop title: string = '阅读器';
  @Prop mangaId: string = '';
  @Link chapterId: string;
  @Link readerOpen: boolean;
  onOpenDetails: (mangaId: string) => void = () => {};
  onCoverChanged: (mangaId: string, uri: string) => void = () => {};
  @Prop pageCount: number = 0;
  @State @Watch('updateVolumeKeys') private pages: PageDescriptor[] = [];
  @State @Watch('updateChapterDrawerRows') private chapterList: ChapterSummary[] = [];
  /**
   * Navigation excludes hidden groups and applies the reader's skip preferences.
   * The full chapter list still supplies metadata for directly opened chapters.
   */
  private downloadAheadAmount: number = 0;
  private downloadAheadChecks: Set<string> = new Set();
  private downloadAheadChecked: Set<string> = new Set();
  private navChaptersIndex: ChapterOrder = new ChapterOrder([]);
  @State @Watch('updateChapterDrawerRows') private navChapters: ChapterSummary[] = [];
  private readonly chapterDrawerRows: ChapterListDataSource = new ChapterListDataSource();
  @State private pageImages: PageImageState[] = [];
  @State private currentPage: number = 0;
  @State private zoomScale: number = 1;
  private pinchingReader: boolean = false;
  private pinchStartScale: number = 1;
  private pinchCenterX: number = 0;
  private pinchCenterY: number = 0;
  private pinchStartX: number = 0;
  private pinchStartY: number = 0;
  @State private zoomX: number = 0;
  @State private zoomY: number = 0;
  private zoomContentWidth: number = 0;
  private zoomContentHeight: number = 0;
  private zoomSourceWidth: number = 0;
  private zoomSourceHeight: number = 0;
  private zoomViewportWidth: number = 0;
  private zoomViewportHeight: number = 0;
  private panStartX: number = 0;
  private panStartY: number = 0;
  @State private verticalNavigator: ReaderVerticalNavigatorSettings = { modes: [], onLeft: false, height: 65 };
  @State private verticalNavigatorHeightPreview: number = 0;
  @State private verticalNavigatorReady: boolean = false;
  @State private verticalNavigatorReadFailed: boolean = false;
  @State private verticalNavigatorBusy: boolean = false;
  @State @Watch("updateReaderBars") private readerFullscreen: boolean = false;
  @State private fullscreenBusy: boolean = false;
  @State private drawUnderCutout: boolean = true;
  @State private cutoutInsets: Padding = {};
  @State private hasCutout: boolean = false;
  private readonly cutoutChanged = (event: window.AvoidAreaOptions): void => {
    if (event.type === window.AvoidAreaType.TYPE_CUTOUT) this.updateCutout(event.area);
  };
  private barsWindow?: window.Window;
  private barsWork: Promise<void> = Promise.resolve();
  private appliedReaderBars?: boolean;
  private restoreReaderWindowLayout: boolean = false;
  @State private hudTopInset: number = 0;
  @State private hudBottomInset: number = 0;
  @State @Watch("updateReaderBars") private controlsVisible: boolean = false;
  private contentWidth: number = 0;
  @State private contentHeight: number = 0;
  @State @Watch('syncReaderBarColors') private readerBackground: string = '#000000';
  private settingsScroller: Scroller = new Scroller();
  @State private sheetDrag: number = 0;
  @State @Watch('syncReaderBarColors') private settingsTab: number = 0;
  @State @Watch('syncReaderBarColors') private centerSettingsSheet: boolean = false;
  @State @Watch("updateReaderBars") private settingsOpen: boolean = false;
  @State private readerFilter: ReaderColorFilterSettings = DEFAULT_READER_COLOR_FILTER;
  @State private readerFilterReady: boolean = false;
  @State private readerFilterReadFailed: boolean = false;
  @State private failedReaderFilterSave: ReaderColorFilterSettings | undefined = undefined;
  private readerFilterSaveRequest: number = 0;
  private readerFilterBeforeDrag: ReaderColorFilterSettings | undefined = undefined;
  @State private flashOverlay: string = '';
  private readerFlash: ReaderFlashSettings = DEFAULT_READER_FLASH;
  private flashTurns: number = 0;
  private flashHalfTimer?: number;
  private flashEndTimer?: number;
  @State private readerLongTap: boolean = true;
  @State private longTapReady: boolean = false;
  @State private longTapReadFailed: boolean = false;
  @State private longTapBusy: boolean = false;
  @State private keepScreenOn: boolean = false;
  @State private keepScreenReady: boolean = false;
  @State private keepScreenReadFailed: boolean = false;
  @State private keepScreenBusy: boolean = false;
  @State private showPageNumber: boolean = true;
  @State private pageNumberReady: boolean = false;
  @State private pageNumberReadFailed: boolean = false;
  @State private pageNumberBusy: boolean = false;
  @State private privateReading: boolean = false;
  private readonly readingWrites = new RequestCancellation();
  private sessionReadStartedAt: number = 0;
  @State private readerMode: ReaderMode = '单页';
  @State private rtl: boolean = true;
  @State private autoHideControls: boolean = false;
  @State private mangaLayout: boolean = false;
  @State private savingSettings: boolean = false;
  @State private settingsError: string = '';
  @State private ruleSourceMangaId: string = '';
  @State private webCanBack: boolean = false;
  @State private webCanForward: boolean = false;
  @State private webPageTitle: string = '';
  @State private webDisplayedAddress: string = '';
  @State @Watch('updateReaderBars') private webAddress: string = '';
  @State private webProgress: number = 0;
  @State private webLoading: boolean = false;
  @State private webFailed: boolean = false;
  private readonly webController: webview.WebviewController = new webview.WebviewController();
  @State private bookmarkBusy: boolean = false;
  @State @Watch('updateVolumeKeys') private loading: boolean = true;
  @State @Watch('updateVolumeKeys') private errorMessage: string = '';
  @State private restored: boolean = false;
  @State private missingPages: number = 0;
  private downloadAuditRequest: number = 0;
  @State private refreshingImages: boolean = false;
  @State private refreshImagesError: string = '';
  private readonly repository: LibraryRepository = libraryRuntime.getRepository();

  private hideTimer?: number;
  @State @Watch('updateVolumeKeys') private quickStrip: ReaderQuickStrip = 'none';
  @State @Watch('updateReaderBars') private chapterDrawerOpen: boolean = false;
  @State @Watch('syncReaderBarColors') private cinemaHud: boolean = false;
  private readonly continuousScroller: Scroller = new Scroller();
  private readonly continuousPages: ContinuousPageIndexes = new ContinuousPageIndexes();
  private continuousInitialIndex: number = 0;
  private continuousScrolling: boolean = false;
  private continuousZoomScrolling: boolean = false;
  private continuousMovingForward: boolean = false;
  private continuousStartPull: number = 0;
  private lastScrollOffsetCaptureAt: number = 0;
  @State private pageSliderPreview: number = 0;
  private scrollRatio: number = 0;
  private pendingScrollRestore: boolean = false;
  private imageRequest: number = 0;
  private readonly decodedFinalRequests: Map<string, number> = new Map<string, number>();
  private readonly trackingSyncs: Set<string> = new Set<string>();
  private trackingReadChapter: string = '';
  private trackingReadWrite?: Promise<void>;
  private refreshRequest: number = 0;
  private refreshCancellation?: RequestCancellation;
  @State private pagedCrop: boolean = false;
  @State private continuousCrop: boolean = false;
  @State private orientation: number = 0;
  private defaultOrientation: number = 8;
  private orientationWindow?: window.Window;
  private orientationWrite: Promise<void> = Promise.resolve();
  @State private transitionLoading: boolean = false;
  @State private transitionError: string = '';
  private transitionRequest: number = 0;
  private transitionCancellation?: RequestCancellation;
  @State private transitionTarget: string = '';
  private transitionFromBoundary: boolean = false;
  private transitionKeepsViewport: boolean = false;
  private pendingChapterDirection: ChapterDirection | '' = '';
  @State private chapterTransition: ChapterDirection | '' = '';
  @State private showChapterTransition: boolean = true;
  @State private webtoonSidePaddingPreview: number = -1;
  @State private webtoonSidePadding: number = 0;
  @State private viewerSettings: ReaderViewerSettings = DEFAULT_READER_VIEWER_SETTINGS;
  @State private imageScaleType: string = '适应屏幕';
  @State private zoomStart: string = '自动';
  @State private dualPageSplitPaged: boolean = false;
  @State private webtoonDoubleTapZoom: boolean = true;
  @State private customBrightness: boolean = false;
  @State private brightnessValue: number = 0;
  @State private brightnessReady: boolean = false;
  @State private brightnessReadFailed: boolean = false;
  @State private brightnessError: string = '';
  private brightnessRequest: number = 0;
  private brightnessCommitRequest: number = 0;
  private brightnessBeforeDrag: number | undefined = undefined;
  private brightnessWindow?: window.Window;
  private originalBrightness: number = -1;
  private brightnessWork: Promise<void> = Promise.resolve();
  private keptAwakeWindow?: window.Window;
  private readonly completedForDeletion: Set<string> = new Set();
  private readDeletionQueue: Promise<void> = Promise.resolve();
  private settingsRequest: number = 0;
  private imageCancellation: RequestCancellation = new RequestCancellation();
  private prefetchedFrom: string = '';
  private wifiOnlyPreload: boolean = true;
  @State private nearbyChapters: Map<string, ReaderChapterPages> = new Map();
  private readonly chapterLoads: Map<string, ReaderChapterLoad> = new Map();
  private readonly imageLoads: Map<string, ReaderImageLoad> = new Map();
  private sessionImageCache?: Api26ImageCache;
  private onlineImageScope?: OnlineImageScope;
  private stopObservingSource?: () => void;
  private sourceEpoch: number = 0;
  private visibleChapterSourceEpoch: number = 0;
  private checkedSourceEpoch: number = -1;
  private sourceChapterRefresh?: Promise<void>;
  private sourceBoundaryKeepsViewport?: boolean;
  private sourcePreviewRequests: Map<number, number> = new Map();
  private splitTallImages: boolean = false;
  private readonly previewLoads: Map<number, Promise<void>> = new Map();

  private pagePosition(): ReaderPagePosition {
    return { chapterId: this.chapterId, index: this.currentPage };
  }

  private pagesFor(chapterId: string): PageDescriptor[] {
    return chapterId === this.chapterId ? this.pages : this.nearbyChapters.get(chapterId)?.pages ?? [];
  }

  private imagesFor(chapterId: string): PageImageState[] {
    return chapterId === this.chapterId ? this.pageImages : this.nearbyChapters.get(chapterId)?.images ?? [];
  }

  private rememberChapter(chapterId: string, pages: PageDescriptor[], images: PageImageState[]): void {
    const next = new Map(this.nearbyChapters);
    next.set(chapterId, { pages, images });
    this.nearbyChapters = next;
  }

  private discardChapterPreview(chapterId: string, images: PageImageState[]): void {
    this.continuousPages.remove(chapterId);
    this.decodedFinalRequests.delete(chapterId);
    this.releasePageBitmaps(images);
  }

  private trimNearbyChapters(keepAdjacent: boolean = true): void {
    const previous = keepAdjacent ? adjacentChapterId(this.navChaptersIndex, this.chapterId, 'previous') : '';
    const next = keepAdjacent ? adjacentChapterId(this.navChaptersIndex, this.chapterId, 'next') : '';
    const chapters = this.nearbyChapters;
    const kept = new Map<string, ReaderChapterPages>();
    for (const entry of chapters) {
      if (entry[0] === previous || entry[0] === next) kept.set(entry[0], entry[1]);
    }
    this.nearbyChapters = kept;
    for (const entry of chapters) {
      if (entry[0] !== this.chapterId && !kept.has(entry[0])) this.discardChapterPreview(entry[0], entry[1].images);
    }
  }

  private onReadingSourceChanged(): void {
    if (!this.readerOpen) return;
    this.sourceEpoch++;
    this.onlineImageScope = sourceRuntime.imageRequestScope(this.mangaId);
    const target = this.transitionLoading ? this.transitionTarget : '';
    const direction = this.pendingChapterDirection;
    const fromBoundary = this.transitionFromBoundary;
    const keepViewport = this.transitionKeepsViewport;
    if (target) this.dismissChapterTransition();
    for (const load of this.chapterLoads.values()) load.cancellation.cancel();
    this.chapterLoads.clear();
    this.trimNearbyChapters(false);
    this.refreshVisibleChapterSource();
    if (target && direction) this.goToChapter(target, direction, fromBoundary, keepViewport);
    this.prefetchAdjacentChapters();
  }

  private refreshVisibleChapterSource(retry: boolean = false): void {
    const epoch = this.sourceEpoch;
    if (!this.readerOpen || !this.isReaderInteractive() || !this.restored || this.loading || this.pages.length === 0 ||
      this.visibleChapterSourceEpoch === epoch || (this.checkedSourceEpoch === epoch && (!retry || this.sourceChapterRefresh))) return;
    this.checkedSourceEpoch = epoch;
    const chapterId = this.chapterId;
    const pageCount = this.pages.length;
    const pending = this.refreshChapterImages(this.currentPage, true).finally(() => {
      if (this.sourceChapterRefresh !== pending) return;
      this.sourceChapterRefresh = undefined;
      if (this.readerOpen && this.chapterId === chapterId) {
        this.resolveVisibleImages();
        this.markDecodedChapterRead();
        this.resumeSourceBoundary(pageCount);
        this.maybeDownloadAhead();
      }
    });
    this.sourceChapterRefresh = pending;
  }

  private isPageInViewport(index: number): boolean {
    if (index === this.currentPage) return true;
    if (!isContinuousReaderMode(this.readerMode)) {
      return index > this.currentPage && index < this.currentPage + this.pageStep();
    }
    const position = this.continuousIndex(index);
    if (position < 0 || this.pageViewportHeight <= 0) return false;
    try {
      const rect = this.continuousScroller.getItemRect(position);
      return rect.height > 0 && rect.y + rect.height > 0 && rect.y < this.pageViewportHeight / this.zoomScale;
    } catch (_) {
      return false;
    }
  }

  private retireSourcePreviews(keepVisible: boolean): void {
    if (this.sourcePreviewRequests.size === 0) return;
    const images = this.pageImages.slice();
    const retired: PageImageState[] = [];
    for (const entry of this.sourcePreviewRequests) {
      const index = entry[0];
      if (keepVisible && this.isPageInViewport(index)) continue;
      this.sourcePreviewRequests.delete(index);
      const state = images[index];
      if (!state || state.request !== entry[1]) continue;
      retired.push(state);
      images[index] = { request: ++this.imageRequest, url: '', failed: false, decodeSize: state.decodeSize };
    }
    if (retired.length > 0) {
      this.pageImages = images;
      this.releasePageBitmaps(retired);
    }
  }

  private applyChapterPagesInPlace(pages: PageDescriptor[]): void {
    const images: PageImageState[] = [];
    const retired: PageImageState[] = [];
    const retained: Map<number, number> = new Map();
    this.pageImages.forEach((state: PageImageState, index: number): void => {
      const page = pages[index];
      const previous = this.pages[index];
      if (page && previous && state.url && !state.failed && !state.cropEvicted) {
        const unchanged = !this.sourcePreviewRequests.has(index) && previous.localUri === page.localUri &&
          ((!!page.localUri && !state.skipLocal) || samePageRequest(previous, page));
        if (unchanged || this.isPageInViewport(index)) {
          images[index] = state;
          if (!unchanged) retained.set(index, state.request);
          return;
        }
      }
      retired.push(state);
      if (page) {
        const failedAddress = (state.failed ? state.url : '') || state.failedUrl;
        const failedUrl = failedAddress === page.localUri || (previous && samePageRequest(previous, page))
          ? failedAddress : undefined;
        const skipLocal = page.localUri !== undefined && page.localUri === previous?.localUri && state.skipLocal;
        if (state.decodeSize || failedUrl || skipLocal) {
          images[index] = { request: ++this.imageRequest, url: '', failed: false, decodeSize: state.decodeSize,
            failedUrl, skipLocal };
        }
      }
    });
    const last = pages.length - 1;
    if (pages.length !== this.pages.length || retained.has(last) || images[last]?.request !== this.pageImages[last]?.request) {
      this.decodedFinalRequests.delete(this.chapterId);
    }
    this.sourcePreviewRequests = retained;
    this.pages = pages;
    this.pageImages = images;
    this.releasePageBitmaps(retired);
    const moved = this.currentPage > last;
    if (moved) {
      this.currentPage = this.pageStart(last);
      this.scrollRatio = 0;
      this.pendingScrollRestore = false;
      this.continuousScrolling = false;
    }
    if (this.pageSliderPreview > pages.length) this.pageSliderPreview = 0;
    if (isContinuousReaderMode(this.readerMode)) {
      this.continuousPages.resize(this.chapterId, pages.length);
      if (moved) this.continuousScroller.scrollToIndex(this.continuousIndex(this.currentPage), false, ScrollAlign.START);
    }
    if (moved) this.persistProgress();
  }

  private resetContinuousPages(): void {
    this.continuousPages.reset(this.chapterId, this.pages.length);
  }

  private continuousIndex(page: number, chapterId: string = this.chapterId): number {
    return this.continuousPages.indexOf(chapterId, page);
  }

  aboutToAppear(): void {
    this.rememberHudInsets();
    this.imageCancellation = new RequestCancellation();
    this.onlineImageScope = sourceRuntime.imageRequestScope(this.mangaId);
    this.visibleChapterSourceEpoch = this.sourceEpoch;
    this.stopObservingSource = sourceRuntime.observeReaderSource(this.mangaId, () => this.onReadingSourceChanged());
    backDispatcher.register('reader', (): boolean => {
      if (this.webAddress) { this.webAddress = ''; return true; }
      if (this.pageActionIndex >= 0) { this.pageActionIndex = -1; return true; }
      if (this.chapterDrawerOpen) { this.setChapterDrawer(false); return true; }
      if (this.settingsOpen) { this.setSettingsOpen(false); return true; }
      if (this.quickStrip !== 'none') { this.setQuickStrip('none'); return true; }
      if (this.chapterTransition) { this.dismissChapterTransition(); return true; }
      this.persistProgress();
      this.readerOpen = false;
      return true;
    });
    this.loading = true;
    const mangaId: string = this.mangaId;
    const chapterId: string = this.chapterId;
    const sourceSeparator = mangaId.indexOf(':');
    if (sourceSeparator > 0) {
      sourceRuntime.findCatalogEntry(mangaId.substring(0, sourceSeparator)).then(entry => {
        if (this.readerOpen && this.mangaId === mangaId && entry?.kind === 'legado') {
          this.ruleSourceMangaId = mangaId;
        }
      }).catch(() => {});
    }
    const request: number = ++this.settingsRequest;
    const context = this.getUIContext().getHostContext();
    if (context) {
      Promise.all([window.getLastWindow(context), readReaderOrientation(context),
        readReaderOrientation(context, mangaId)]).then((values: [window.Window, number, number]) => {
        if (!this.isCurrentSettings(mangaId, request)) return;
        this.orientationWindow = values[0];
        this.defaultOrientation = values[1];
        this.orientation = values[2];
        this.applyOrientation(this.orientation || this.defaultOrientation);
      }).catch(() => {});
      this.loadReaderBackground();
      readReaderCinemaHud(context).then((enabled: boolean) => {
        if (this.isCurrentSettings(mangaId, request)) this.cinemaHud = enabled;
      }).catch(() => {});
      this.loadChapterTransition();
      this.loadPageTransitions();
      readWebtoonSidePadding(context).then((value: number) => {
        if (this.isCurrentSettings(mangaId, request)) this.webtoonSidePadding = value;
      }).catch(() => {});
      this.loadReaderBrightness();
      this.keepScreenOn = false;
      this.loadReaderLongTap();
      this.loadKeepScreenOn();
      window.getLastWindow(context).then(async (readerWindow: window.Window) => {
        const enabled = await readReaderFullscreen(context);
        const drawUnderCutout = await readDrawUnderCutout(context);
        if (!this.readerOpen || this.settingsRequest !== request) return;
        this.barsWindow = readerWindow;
        this.barsWork = this.barsWork.then(async () => {
          if (this.barsWindow !== readerWindow || !this.readerOpen ||
            readerWindow.getWindowProperties().isLayoutFullScreen) return;
          await readerWindow.setWindowLayoutFullScreen(true);
          this.restoreReaderWindowLayout = true;
        }).catch(() => {});
        this.readerFullscreen = enabled;
        this.updateReaderBars();
        this.drawUnderCutout = drawUnderCutout;
        this.updateCutout(readerWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT));
        readerWindow.on('avoidAreaChange', this.cutoutChanged);
      }).catch(() => {});
      this.loadVerticalNavigator();
      this.loadPageNumber();
      this.loadReaderColorFilter();
      this.loadExtendedViewerSettings(mangaId, request);
    }
    let pageLoadError: string = '';
    Promise.all([
      this.loadPages(chapterId, () => this.isCurrentSettings(mangaId, request) && this.chapterId === chapterId).catch((error: Error) => {
        pageLoadError = error.message || '无法加载章节';
        return [];
      }),
      this.getChapterPosition(chapterId),
      this.repository.getReaderSettings(),
      this.repository.listChapters(mangaId),
      this.repository.listExcludedScanlators(mangaId),
      this.repository.getMangaReaderSettings(mangaId),
      context ? readReaderCrop(context, false).catch(() => false) : Promise.resolve(false),
      context ? readReaderCrop(context, true).catch(() => false) : Promise.resolve(false),
      this.isExtensionIncognito(mangaId),
      context ? readReaderChapterSkips(context).catch(() => DEFAULT_READER_CHAPTER_SKIPS) :
        Promise.resolve(DEFAULT_READER_CHAPTER_SKIPS),
      this.repository.getChapterFlags(mangaId).catch(() => '0'),
      context ? readWifiOnlyPreload(context).catch(() => true) : Promise.resolve(true),
      context ? readReaderFlashSettings(context).catch(() => DEFAULT_READER_FLASH) : Promise.resolve(DEFAULT_READER_FLASH),
      updatesPreferences.getDownloadAheadAmount().catch(() => 0),
      updatesPreferences.getCustomPreference<boolean>('autoClearChapterCache', false),
      updatesPreferences.getCustomPreference<boolean>('splitTallImages', false)
    ]).then(async (result: [PageDescriptor[], ContinuousPosition, ReaderSettings, ChapterSummary[], string[], MangaReaderSettings | undefined,
      boolean, boolean, boolean, ReaderChapterSkipSettings, string, boolean, ReaderFlashSettings, number, boolean, boolean]) => {
      if (!this.isCurrentSettings(mangaId, request) || this.chapterId !== chapterId) return;
      if (result[8]) this.readingWrites.cancel();
      await screenPrivacy.setReaderIncognito(this.readingWrites.cancelled);
      if (!this.isCurrentSettings(mangaId, request) || this.chapterId !== chapterId) return;
      this.privateReading = this.readingWrites.cancelled;
      this.pagedCrop = result[6];
      this.continuousCrop = result[7];
      this.wifiOnlyPreload = result[11];
      this.readerFlash = result[12];
      this.downloadAheadAmount = result[13];
      if (context && result[14]) this.sessionImageCache = new Api26ImageCache(context, {}, true);
      this.splitTallImages = result[15];
      this.pages = result[0];
      const settings: ReaderSettings = result[2];
      const layout: MangaReaderSettings = result[5] ?? settings;
      this.chapterList = result[3];
      const skips = result[9];
      this.navChapters = readerChapterCandidates(this.chapterList, chapterId, result[4], skips.read,
        skips.filtered ? decodeChapterPrefs(result[10]) : undefined, skips.duplicates);
      this.navChaptersIndex = new ChapterOrder(this.navChapters);
      this.readerMode = layout.mode;
      this.announceReadingMode();
      this.rtl = this.horizontalRightToLeft(layout);
      this.mangaLayout = result[5] !== undefined;
      this.autoHideControls = settings.autoHideControls;
      this.resetContinuousPages();
      this.restorePosition(result[1]);
      this.restored = true;
      this.flushReadDuration();
      this.onReaderForegroundChanged();
      this.loading = false;
      this.errorMessage = pageLoadError;
      this.showTapGuide();
      this.auditDownloadedPages();
      this.resolveVisibleImages();
      this.maybeDownloadAhead();
      this.scheduleAutoHide();
    }).catch((error: Error) => {
      if (!this.isCurrentSettings(mangaId, request) || this.chapterId !== chapterId) return;
      this.errorMessage = error.message;
      this.loading = false;
    });
  }

  private isReaderInteractive(): boolean {
    return this.appForeground && !this.appLockBlocked;
  }

  private onReaderForegroundChanged(): void {
    this.updateVolumeKeys();
    if (!this.isReaderInteractive()) {
      this.sourceBoundaryKeepsViewport = undefined;
      this.prefetchedFrom = '';
      this.cancelUnusedChapterLoads();
      this.flushReadDuration();
      if (!this.appForeground && this.readerOpen && this.continuousScrolling) this.captureContinuousOffset(true);
      return;
    }
    if (!this.readerOpen || !this.restored) return;
    this.refreshVisibleChapterSource();
    this.prefetchAdjacentChapters();
    if (this.privateReading) return;
    if (this.sessionReadStartedAt === 0) this.sessionReadStartedAt = systemDateTime.getUptime(systemDateTime.TimeType.ACTIVE);
    this.markDecodedChapterRead();
  }

  private flushReadDuration(continueReading: boolean = false): void {
    const startedAt = this.sessionReadStartedAt;
    if (this.privateReading || startedAt <= 0) return;
    const now = systemDateTime.getUptime(systemDateTime.TimeType.ACTIVE);
    const elapsed = now - startedAt;
    if (continueReading && elapsed < 1000) return;
    this.sessionReadStartedAt = continueReading ? now : 0;
    if (elapsed > 0) updatesPreferences.addReadDurationMs(elapsed).catch(() => {});
  }

  private async isExtensionIncognito(mangaId: string): Promise<boolean> {
    if (await updatesPreferences.getIncognitoMode().catch(() => false)) return true;
    const separator = mangaId.indexOf(':');
    if (separator <= 0) return false;
    const source = await sourceRuntime.findCatalogEntry(mangaId.substring(0, separator));
    return source?.kind === 'native' && await sourcePreferences.isExtensionIncognito(source.extensionId);
  }

  private async loadPages(chapterId: string, isWanted?: () => boolean,
    cancellation: RequestCancellation = this.imageCancellation): Promise<PageDescriptor[]> {
    cancellation.throwIfCancelled();
    const mangaId = this.mangaId;
    const cached = await this.repository.listPages(chapterId);
    const refreshManifest = await sourceRuntime.needsFreshChapterPages(mangaId, cached);
    if (refreshManifest) {
      const offline = await this.verifiedOfflinePages(cached, chapterId);
      if (offline.length > 0) return offline;
    }
    // A page row with neither a URL nor a local file carries no image. Seeded
    // or partially-written rows can look like a cache hit by row count alone,
    // which used to leave the reader permanently on "当前页暂无图片地址".
    // Only trust the cache when at least one page is actually usable.
    if (!refreshManifest && cached.some((page: PageDescriptor): boolean =>
      (page.url ?? '').length > 0 || (page.localUri ?? '').length > 0)) return cached;
    const chapters = await this.repository.listChapters(mangaId);
    const chapter = chapters.find((item: ChapterSummary): boolean => item.id === chapterId);
    if (!chapter) return refreshManifest ? [] : cached;
    if (isWanted && !isWanted()) throw new Error('章节预加载已取消');
    return withChapterPageRefresh(chapterId, () => sourceRuntime.getChapterPages(mangaId, chapterId, cancellation),
      (pages: PageDescriptor[], isCurrent: boolean): Promise<PageDescriptor[]> => {
        cancellation.throwIfCancelled();
        if (isWanted && !isWanted()) throw new Error('章节预加载已取消');
        return isCurrent ? storeCurrentChapterPages(this.repository, chapter, pages) : this.repository.listPages(chapterId);
      });
  }

  private async verifiedOfflinePages(pages: PageDescriptor[], chapterId: string): Promise<PageDescriptor[]> {
    if (pages.length === 0 || pages.some((page: PageDescriptor): boolean => !page.localUri)) return [];
    const context = this.getUIContext().getHostContext();
    const check = await checkDownloadedPages(pages, context ? `${context.filesDir}/mihon-downloads/` : undefined);
    if (!check.complete) {
      if (check.missing.length > 0) await this.reconcileOfflineDownload(chapterId, pages, check.missing);
      return [];
    }
    return pages.map((page: PageDescriptor): PageDescriptor => ({
      index: page.index, url: '', localUri: page.localUri
    }));
  }

  private async retryOpeningChapter(): Promise<void> {
    if (this.loading) return;
    const chapterId = this.chapterId;
    const sourceEpoch = this.sourceEpoch;
    const wanted = (): boolean => this.readerOpen && this.chapterId === chapterId;
    this.loading = true;
    try {
      const pages = await this.loadPages(chapterId, wanted);
      const position = await this.getChapterPosition(chapterId);
      if (wanted()) {
        this.loadChapter(chapterId, pages, position, false);
        this.visibleChapterSourceEpoch = sourceEpoch;
        this.loading = false;
        this.auditDownloadedPages();
        this.resolveVisibleImages();
        this.scheduleAutoHide();
      }
    } catch (error) {
      if (wanted()) this.errorMessage = error instanceof Error ? error.message : String(error);
    } finally {
      if (wanted()) this.loading = false;
    }
  }

  private isCurrentRefresh(chapterId: string, request: number): boolean {
    return this.readerOpen && this.chapterId === chapterId && this.refreshRequest === request;
  }

  private async refreshChapterImages(index: number, inPlace: boolean = false): Promise<void> {
    if (this.refreshingImages && !inPlace) return;
    const chapterId = this.chapterId;
    const sourceEpoch = this.sourceEpoch;
    const chapter = this.chapterList.find((item: ChapterSummary): boolean => item.id === chapterId);
    if (!chapter) return;
    const request = ++this.refreshRequest;
    const wanted = (): boolean => this.isCurrentRefresh(chapterId, request) && this.sourceEpoch === sourceEpoch;
    this.refreshCancellation?.cancel();
    const cancellation = new RequestCancellation();
    this.refreshCancellation = cancellation;
    this.refreshingImages = true;
    this.refreshImagesError = '';
    try {
      let pages: PageDescriptor[];
      let saved: ChapterSummary | undefined;
      if (inPlace) {
        pages = await this.loadPages(chapterId, wanted, cancellation);
        if (!wanted() || pages.length === 0) return;
        saved = (await this.repository.listChapters(chapter.mangaId)).find((item: ChapterSummary) => item.id === chapterId);
      } else {
        saved = await withChapterPageRefresh(chapterId,
          () => sourceRuntime.getChapterPages(chapter.mangaId, chapterId, cancellation),
          async (resolved: PageDescriptor[], isCurrent: boolean): Promise<ChapterSummary | undefined> => {
            if (!wanted()) return undefined;
            if (isCurrent) return refreshChapterPages(this.repository, chapter, resolved);
            return (await this.repository.listChapters(chapter.mangaId)).find((item: ChapterSummary) => item.id === chapterId);
          });
        if (!saved || !wanted()) return;
        pages = await this.repository.listPages(chapterId);
      }
      if (!wanted()) return;
      if (saved) {
        const current = saved;
        this.chapterList = this.chapterList.map((item: ChapterSummary): ChapterSummary => item.id === chapterId ? current : item);
      }
      this.visibleChapterSourceEpoch = sourceEpoch;
      this.onlineImageScope = sourceRuntime.imageRequestScope(this.mangaId);
      this.missingPages = 0;
      if (inPlace) {
        this.applyChapterPagesInPlace(pages);
        this.auditDownloadedPages();
        return;
      }
      const failed = this.pageImages[index];
      const failedLocalUri = this.pages[index]?.localUri;
      this.pages = pages;
      this.resetContinuousPages();
      this.prefetchedFrom = '';
      this.sourcePreviewRequests.clear();
      this.releasePageBitmaps(this.pageImages);
      this.pageImages = [];
      this.currentPage = this.pageStart(Math.max(0, Math.min(this.currentPage, pages.length - 1)));
      this.continuousInitialIndex = this.currentPage;
      if (isContinuousReaderMode(this.readerMode)) {
        this.continuousScrolling = false;
        this.continuousScroller.scrollToIndex(this.continuousInitialIndex, false, ScrollAlign.START);
      }
      if (failed?.failed && index < pages.length) {
        this.setPageImage(index, { request: failed.request, url: failed.url, failed: true, failedUrl: failed.failedUrl,
          skipLocal: failed.skipLocal && failedLocalUri === pages[index].localUri });
        this.resolvePageImage(index, true);
      }
      this.auditDownloadedPages();
      this.resolveVisibleImages();
      this.maybeDownloadAhead();
    } catch (error) {
      if (wanted()) {
        this.refreshImagesError = error instanceof Error ? error.message : String(error);
      }
    } finally {
      if (this.refreshCancellation === cancellation) this.refreshCancellation = undefined;
      if (this.isCurrentRefresh(chapterId, request)) this.refreshingImages = false;
    }
  }

  private async getChapterPosition(chapterId: string): Promise<ContinuousPosition> {
    const progress = await libraryRuntime.getReaderProgress(this.mangaId);
    if (progress?.chapterId === chapterId) return { pageIndex: progress.pageIndex, scrollRatio: progress.scrollRatio };
    const history = await this.repository.getChapterHistoryPosition(this.mangaId, chapterId);
    return { pageIndex: history?.pageIndex ?? await this.repository.getChapterBackupPage(this.mangaId, chapterId), scrollRatio: 0 };
  }

  private restorePosition(position: ContinuousPosition): void {
    this.currentPage = this.pageStart(Math.max(0, Math.min(position.pageIndex, this.effectivePageCount() - 1)));
    this.continuousInitialIndex = Math.max(0, this.continuousIndex(this.currentPage));
    this.scrollRatio = isContinuousReaderMode(this.readerMode) && this.currentPage === position.pageIndex &&
      position.scrollRatio > 0 && position.scrollRatio <= 1 ? position.scrollRatio : 0;
    this.pendingScrollRestore = this.scrollRatio > 0;
  }

  private restoreContinuousOffset(index: number, chapterId: string = this.chapterId): void {
    if (chapterId !== this.chapterId || !this.pendingScrollRestore || !this.restored || index !== this.currentPage ||
      !isContinuousReaderMode(this.readerMode) || !this.pageImages[index]?.url || this.pageImages[index]?.failed) return;
    const position = this.continuousIndex(index);
    if (position < 0) return;
    try {
      const rect = this.continuousScroller.getItemRect(position);
      if (rect.height <= 0) return;
      this.pendingScrollRestore = false;
      if (this.scrollRatio === 1 && index === this.pages.length - 1) {
        this.continuousScroller.scrollToIndex(position, false, ScrollAlign.END);
      } else {
        this.continuousScroller.scrollBy(0, rect.y + rect.height * this.scrollRatio);
      }
    } catch (_) {}
  }

  private continuousAtStart(): boolean {
    try {
      const offset = this.continuousScroller.currentOffset()?.yOffset ?? 0;
      const firstRect = this.continuousScroller.getItemRect(0);
      return offset <= 0 && (firstRect.height <= 0 || firstRect.y >= -1);
    } catch (_) {
      return false;
    }
  }

  private finishContinuousScroll(): void {
    const startPull = this.continuousStartPull;
    this.continuousStartPull = 0;
    if (!this.continuousScrolling) {
      if (this.continuousZoomScrolling) this.captureContinuousOffset();
      this.continuousZoomScrolling = false;
      return;
    }
    if (startPull >= 48 && this.continuousAtStart() && !this.settingsOpen && !this.chapterTransition &&
      this.canStepChapter('previous')) {
      this.continuousScrolling = false;
      this.captureContinuousOffset();
      this.atChapterBoundary('previous', true);
      return;
    }
    const atEnd = this.continuousScroller.isAtEnd();
    const chapterId = this.chapterId;
    const nextChapterId = atEnd ? adjacentChapterId(this.navChaptersIndex, chapterId, 'next') : undefined;
    if (atEnd) {
      const last = this.continuousPages.getData(this.continuousPages.totalCount() - 1);
      if (last && (last.chapterId === chapterId || last.chapterId === nextChapterId)) this.trackContinuousPosition(last);
    }
    this.continuousScrolling = false;
    this.captureContinuousOffset();
    const finalImage = this.pageImages[this.pages.length - 1];
    if (atEnd && this.chapterId === chapterId && finalImage?.url && !finalImage.failed &&
      !this.settingsOpen && !this.chapterTransition && this.continuousIndex(0, nextChapterId) < 0) {
      this.atChapterBoundary('next', true);
    }
  }

  private captureContinuousOffset(backgroundCheckpoint: boolean = false): void {
    if ((!backgroundCheckpoint && !this.isReaderInteractive()) || this.chapterTransition || this.pendingScrollRestore ||
      !this.restored || !this.pageImages[this.currentPage]?.url ||
      this.pageImages[this.currentPage]?.failed) return;
    const position = this.continuousIndex(this.currentPage);
    if (position < 0) return;
    try {
      const rect = this.continuousScroller.getItemRect(position);
      if (rect.height <= 0) return;
      const ratio = Math.max(0, Math.min(1, -rect.y / rect.height));
      if (Math.abs(ratio - this.scrollRatio) < 0.001) return;
      this.scrollRatio = ratio;
      this.queueProgress();
    } catch (_) {}
  }

  private loadChapter(chapterId: string, pages: PageDescriptor[], position: ContinuousPosition,
    keepContinuousList: boolean): void {
    this.retireSourcePreviews(false);
    const images = this.imagesFor(chapterId);
    const previousChapter = this.chapterId;
    const previousImages = this.pageImages;
    const discardPrevious = chapterId !== previousChapter && this.visibleChapterSourceEpoch !== this.sourceEpoch;
    if (chapterId !== previousChapter) {
      if (!discardPrevious) this.rememberChapter(previousChapter, this.pages, previousImages);
      if (this.transitionLoading) this.dismissChapterTransition();
    }
    this.refreshRequest++;
    this.refreshCancellation?.cancel();
    this.refreshCancellation = undefined;
    this.sourceChapterRefresh = undefined;
    this.sourceBoundaryKeepsViewport = undefined;
    this.refreshingImages = false;
    this.refreshImagesError = '';
    this.restored = false;
    if (!keepContinuousList) this.resetZoom();
    this.chapterId = chapterId;
    this.pageSliderPreview = 0;
    this.pages = pages;
    this.pageImages = images;
    this.visibleChapterSourceEpoch = this.sourceEpoch;
    this.errorMessage = pages.length > 0 ? '' : '来源未返回本章图片地址';
    this.missingPages = 0;
    this.prefetchedFrom = '';
    if (!keepContinuousList) {
      this.continuousScrolling = false;
      this.resetContinuousPages();
    }
    if (discardPrevious) this.discardChapterPreview(previousChapter, previousImages);
    this.restorePosition(position);
    this.restored = true;
    this.trimNearbyChapters();
    this.cancelUnusedChapterLoads();
  }

  /**
   * Advance to the neighbouring chapter in READING order.
   *
   * Previously this stepped through `chapterList` by array index, which was
   * wrong twice over: the two repositories return different orders (in-memory
   * = insertion, ArkData = `ORDER BY chapter_number DESC`), so on a device
   * "next" walked backwards through the series. ChapterNavigation derives the
   * neighbour from the chapter number instead.
   */
  private dismissChapterTransition(): void {
    this.sourceBoundaryKeepsViewport = undefined;
    this.transitionRequest++;
    this.transitionCancellation?.cancel();
    this.transitionCancellation = undefined;
    this.pendingChapterDirection = '';
    this.transitionTarget = '';
    this.chapterTransition = '';
    this.transitionLoading = false;
    this.transitionError = '';
    this.cancelUnusedChapterLoads();
  }

  private transitionGap(direction: ChapterDirection): number {
    const target = adjacentChapterId(this.navChaptersIndex, this.chapterId, direction);
    const from = this.navChaptersIndex.numberOf(this.chapterId);
    const to = this.navChaptersIndex.numberOf(target ?? '');
    return from >= 0 && to >= 0 && Number.isFinite(from) && Number.isFinite(to)
      ? Math.max(0, Math.abs(Math.floor(to) - Math.floor(from)) - 1) : 0;
  }

  private atChapterBoundary(direction: ChapterDirection, keepViewport: boolean = false): void {
    this.goToRelativeChapter(direction, true, keepViewport);
  }

  private goToRelativeChapter(direction: ChapterDirection, fromBoundary: boolean = false, keepViewport: boolean = false): void {
    const target = adjacentChapterId(this.navChaptersIndex, this.chapterId, direction) ?? '';
    this.goToChapter(target, direction, fromBoundary, keepViewport);
  }

  private resumeSourceBoundary(previousCount: number): void {
    const keepViewport = this.sourceBoundaryKeepsViewport;
    if (keepViewport === undefined) return;
    if (!this.isReaderInteractive() || this.settingsOpen || this.chapterDrawerOpen || this.webAddress) {
      this.sourceBoundaryKeepsViewport = undefined;
      return;
    }
    const continuous = isContinuousReaderMode(this.readerMode);
    const chapterGrew = this.pages.length > previousCount;
    if (chapterGrew && (continuous ? keepViewport : this.pageStep() > 1 && previousCount === this.currentPage + 1)) {
      if (this.chapterTransition) this.dismissChapterTransition();
      this.sourceBoundaryKeepsViewport = undefined;
      return;
    }
    if (continuous ? !chapterGrew : !this.hasNextPage()) {
      this.goToRelativeChapter('next', true, keepViewport);
      return;
    }
    const origin = this.chapterId;
    const epoch = this.sourceEpoch;
    const index = this.currentPage;
    const target = continuous ? previousCount : index + this.pageStep();
    const wanted = (): boolean => this.sourceBoundaryKeepsViewport !== undefined && this.readerOpen &&
      this.isReaderInteractive() && this.chapterId === origin && this.sourceEpoch === epoch && this.currentPage === index;
    const advance = (): void => {
      if (!wanted()) return;
      this.sourceBoundaryKeepsViewport = undefined;
      if (this.chapterTransition) this.dismissChapterTransition();
      if (continuous) {
        this.continuousScrolling = true;
        this.continuousMovingForward = true;
        this.pendingScrollRestore = false;
        this.continuousScroller.scrollToIndex(this.continuousIndex(target), this.pageTransitions, ScrollAlign.START);
      } else {
        this.seekPage(target, true);
      }
    };
    this.warmChapter(origin, target, this.pageStep(), wanted).then(advance, advance);
  }

  private goToChapter(target: string, direction: ChapterDirection, fromBoundary: boolean = false,
    keepViewport: boolean = false): void {
    if (this.loading || this.transitionLoading || target === this.chapterId) return;
    if (fromBoundary && direction === 'next' && this.sourceChapterRefresh) {
      this.sourceBoundaryKeepsViewport = keepViewport;
      return;
    }
    this.sourceBoundaryKeepsViewport = undefined;
    if (!target) return;
    const origin = this.chapterId;
    const cached = this.pagesFor(target);
    const step = this.pageStep();
    if (fromBoundary && cached.length > 0) {
      const index = direction === 'previous' ? Math.floor((cached.length - 1) / step) * step : 0;
      const images = this.imagesFor(target);
      let ready = true;
      for (let page = index; page < Math.min(index + step, cached.length); page++) {
        const image = images[page];
        if (!image?.url || image.failed || image.cropEvicted ||
          (image.url.startsWith('file://') && !image.cropped && image.transitionPreview === undefined)) {
          ready = false;
          break;
        }
      }
      if (ready) {
        this.enterNeighbor(target, cached, { pageIndex: index, scrollRatio: direction === 'previous' ? 1 : 0 },
          direction, true, keepViewport);
        return;
      }
    }
    const request = ++this.transitionRequest;
    const cancellation = new RequestCancellation();
    this.transitionCancellation = cancellation;
    const wanted = (): boolean => this.readerOpen && this.chapterId === origin &&
      this.transitionRequest === request && this.transitionLoading && !cancellation.cancelled;
    const retrying = this.chapterTransition === direction && this.transitionTarget === target;
    this.transitionTarget = target;
    this.transitionFromBoundary = fromBoundary;
    this.transitionKeepsViewport = keepViewport;
    this.pendingChapterDirection = direction;
    this.transitionLoading = true;
    this.transitionError = '';
    const position = fromBoundary
      ? Promise.resolve<ContinuousPosition>({ pageIndex: 0, scrollRatio: 0 }) : this.getChapterPosition(target);
    Promise.all([this.loadNeighbor(target), position]).then(async (result: [PageDescriptor[], ContinuousPosition]) => {
      if (!wanted()) return;
      let items = result[0];
      const location: ContinuousPosition = fromBoundary && direction === 'previous' ?
        { pageIndex: Math.floor((items.length - 1) / step) * step, scrollRatio: 1 } : result[1];
      location.pageIndex = Math.max(0, Math.min(items.length - 1, location.pageIndex));
      try {
        await this.warmChapter(target, location.pageIndex, step, wanted, false, fromBoundary);
      } catch (error) {
        const chapter = this.chapterList.find((entry: ChapterSummary): boolean => entry.id === target);
        const address = items[location.pageIndex]?.url ?? '';
        const remote = /^https?:\/\//i.test(address) || isMangaDexPage(address) ||
          address.startsWith(UTIFA_PAGE) || address.startsWith(MANGABZ_PAGE) ||
          address.startsWith(DB_NEW_HOPE_PAGE) || address.startsWith(DBM_CN_PAGE) || address.startsWith(TERRA_HISTORICUS_PAGE);
        if (!retrying || !wanted() || !chapter || !remote) {
          throw new Error(error instanceof Error ? error.message : String(error));
        }
        const fresh = await withChapterPageRefresh(target,
          () => sourceRuntime.getChapterPages(chapter.mangaId, target, cancellation),
          async (resolved: PageDescriptor[], isCurrent: boolean): Promise<PageDescriptor[] | undefined> => {
            if (!wanted()) return undefined;
            if (isCurrent) await refreshChapterPages(this.repository, chapter, resolved);
            return this.repository.listPages(target);
          });
        if (!fresh || !wanted()) return;
        items = fresh;
        this.continuousPages.remove(target);
        this.releasePageBitmaps(this.imagesFor(target));
        this.rememberChapter(target, items, []);
        location.pageIndex = fromBoundary && direction === 'previous' ?
          Math.floor((items.length - 1) / step) * step : Math.min(location.pageIndex, items.length - 1);
        await this.warmChapter(target, location.pageIndex, step, wanted, false, fromBoundary);
      }
      if (!wanted()) return;
      this.enterNeighbor(target, items, location, direction, fromBoundary, keepViewport);
    }).catch((error: Error) => {
      if (!wanted()) return;
      this.transitionLoading = false;
      this.cancelUnusedChapterLoads();
      this.pendingChapterDirection = '';
      if (!this.chapterTransition && isContinuousReaderMode(this.readerMode)) this.captureContinuousOffset();
      this.chapterTransition = direction;
      this.transitionError = error.message || '无法加载章节';
    }).finally(() => {
      if (this.transitionCancellation === cancellation) this.transitionCancellation = undefined;
    });
  }

  private enterNeighbor(target: string, items: PageDescriptor[], location: ContinuousPosition,
    direction: ChapterDirection, fromBoundary: boolean, keepViewport: boolean): void {
    const gap = target === adjacentChapterId(this.navChaptersIndex, this.chapterId, direction) ? this.transitionGap(direction) : 0;
    this.dismissChapterTransition();
    this.persistProgress();
    const continuous = isContinuousReaderMode(this.readerMode);
    if (continuous && fromBoundary) {
      this.continuousPages.insert(target, items.length, direction === 'previous');
      if (!keepViewport) {
        this.continuousScrolling = true;
        this.continuousMovingForward = direction === 'next';
        this.pendingScrollRestore = false;
        this.continuousScroller.scrollToIndex(this.continuousIndex(location.pageIndex, target), this.pageTransitions,
          direction === 'previous' ? ScrollAlign.END : ScrollAlign.START);
      }
    } else {
      this.animatePageTurn(direction === 'next' ? 1 : -1, fromBoundary && !continuous, () => {
        this.loadChapter(target, items, location, false);
      });
      if (continuous) {
        this.continuousScroller.scrollToIndex(this.continuousInitialIndex, false, ScrollAlign.START);
      }
      this.flashForPageChange();
      this.auditDownloadedPages();
      this.resolveVisibleImages();
      this.persistProgress();
      this.maybeDownloadAhead();
      this.scheduleAutoHide();
    }
    if (!keepViewport && gap > 0 && this.showChapterTransition) {
      try {
        this.getUIContext().getPromptAction().showToast({ message: `缺少 ${gap} 话`, duration: 1300 });
      } catch (_) {}
    }
  }

  private canStepChapter(direction: ChapterDirection): boolean {
    return !this.loading && hasAdjacentChapter(this.navChaptersIndex, this.chapterId, direction);
  }

  private currentChapterLabel(): string {
    const chapter: ChapterSummary | undefined =
      this.chapterList.find((item: ChapterSummary): boolean => item.id === this.chapterId);
    return chapter ? chapter.name : '';
  }

  private currentBookmark(): boolean {
    return this.chapterList.find((item: ChapterSummary): boolean => item.id === this.chapterId)?.bookmark === true;
  }

  private async toggleCurrentBookmark(): Promise<void> {
    if (this.loading || this.bookmarkBusy || this.currentChapterLabel() === '') return;
    this.bookmarkBusy = true;
    const chapterId = this.chapterId;
    const bookmark = !this.currentBookmark();
    try {
      await this.repository.markChapterBookmarked(chapterId, bookmark);
      this.chapterList = this.chapterList.map((item: ChapterSummary): ChapterSummary => item.id === chapterId
        ? { id: item.id, mangaId: item.mangaId, name: item.name, chapterNumber: item.chapterNumber, read: item.read,
          downloaded: item.downloaded, pageCount: item.pageCount, bookmark, dateFetch: item.dateFetch,
          dateUpload: item.dateUpload, sourceOrder: item.sourceOrder, scanlator: item.scanlator }
        : item);
    } catch (_) {
      if (this.readerOpen) {
        try {
          this.getUIContext().getPromptAction().showToast({ message: '无法更新书签' });
        } catch (_) {}
      }
    } finally {
      this.bookmarkBusy = false;
    }
  }

  /**
   * Read-side audit. A chapter whose downloaded files vanished must not keep
   * silently pretending to be complete: count the lost pages so the reader can
   * say they will be fetched again, and clear the stale "downloaded" flag so the
   * shelf badge stops claiming an offline copy that no longer exists.
   */
  private auditDownloadedPages(afterRepair: boolean = false): void {
    const request = ++this.downloadAuditRequest;
    if (this.pages.length === 0) {
      this.missingPages = 0;
      return;
    }
    const chapterId: string = this.chapterId;
    const pages: PageDescriptor[] = this.pages;
    const context = this.getUIContext().getHostContext();
    const snapshot = pages.every((page: PageDescriptor): boolean => !page.url && !!page.localUri)
      ? this.repository.listPages(chapterId) : Promise.resolve(pages);
    snapshot.then(async (stored: PageDescriptor[]) => {
      if (stored !== pages && (stored.length !== pages.length || stored.some((page: PageDescriptor, index: number): boolean =>
        page.index !== pages[index].index || page.localUri !== pages[index].localUri))) return;
      const check = await checkDownloadedPages(stored, context ? `${context.filesDir}/mihon-downloads/` : undefined);
      // Ignore a result that belongs to a chapter the user already left.
      if (!this.readerOpen || this.chapterId !== chapterId || this.pages !== pages || this.downloadAuditRequest !== request) return;
      this.missingPages = check.missing.length;
      if (check.missing.length > 0 || (afterRepair && check.complete)) {
        await this.reconcileOfflineDownload(chapterId, stored, check.missing);
      }
    }).catch((error: Error) => {
      console.error(`Downloaded page audit failed: ${error.message}`);
      if (this.readerOpen && this.chapterId === chapterId && this.pages === pages && this.downloadAuditRequest === request)
        this.missingPages = 0;
    });
  }

  /** Align the download state with the checked files for this page list. */
  private reconcileOfflineDownload(chapterId: string, pages: PageDescriptor[], missing: number[]): Promise<void> {
    const usable = pages.filter((page: PageDescriptor, index: number): boolean =>
      !!page.localUri && !missing.includes(index)).length;
    return this.repository.reconcileCompletedDownloads(chapterId, usable, pages.length, pages)
      .then(() => downloadRuntime.refreshBookDownloadProgress())
      .catch((error: Error) => console.error(`Offline download reconciliation failed: ${error.message}`));
  }

  private effectivePageCount(): number {
    if (this.pages.length > 0) return this.pages.length;
    const chapter: ChapterSummary | undefined = this.chapterList.find((item: ChapterSummary): boolean => item.id === this.chapterId);
    if (chapter && chapter.pageCount > 0) return chapter.pageCount;
    return this.pageCount;
  }

  private pageStep(): number {
    return this.readerMode === '双页' ? 2 : 1;
  }

  private pageStart(index: number): number {
    const step = this.pageStep();
    return Math.floor(index / step) * step;
  }

  private pageRange(): string {
    const first = this.currentPage + 1;
    return this.pageStep() === 2 && first < this.effectivePageCount() ? `${first}–${first + 1}` : String(first);
  }

  private hasNextPage(): boolean {
    return this.currentPage + this.pageStep() < this.effectivePageCount();
  }

  private contentTouchConsumed: boolean = false;

  @State @Watch('updateReaderBars') private pageActionIndex: number = -1;

  private showPageCoverAction(index: number): void {
    const source = this.pageImages[index];
    if ((!this.controlsVisible && !this.readerLongTap) || this.settingsOpen || this.chapterDrawerOpen || this.quickStrip !== 'none' ||
      this.chapterTransition ||
      !source?.url.startsWith('file://') || source.failed) return;
    if (hasPageDialog() || this.webAddress) return;
    this.pageActionIndex = index;
  }

  private async runPageAction(action: number): Promise<void> {
    const index = this.pageActionIndex;
    this.pageActionIndex = -1;
    const source = this.pageImages[index];
    if (!source?.url.startsWith('file://') || source.failed) return;
    const ui = this.getUIContext();
    const context = ui.getHostContext() as common.UIAbilityContext | undefined;
    if (!context) return;
    const mangaId = this.mangaId;
    const chapterId = this.chapterId;
    try {
      if (action === 1) {
        try {
          const bytes = await readDocumentBytes(source.url, 48 * 1024 * 1024, true);
          const original = image.createImageSource(bytes);
          try {
            const bitmap = await original.createPixelMap();
            try {
              await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_PIXELMAP, bitmap));
            } finally {
              await bitmap.release();
            }
          } finally {
            await original.release();
          }
          ui.getPromptAction().showToast({ message: '已复制图片' });
        } catch (_) {
          ui.getPromptAction().showToast({ message: '无法复制图片' });
        }
        return;
      }
      if (action === 2) {
        try {
          const data = new systemShare.SharedData({
            utd: uniformTypeDescriptor.UniformDataType.IMAGE,
            uri: fileUri.getUriFromPath(source.url.substring(7)),
            title: `第 ${index + 1} 页`
          });
          await new systemShare.ShareController(data).show(context, {});
        } catch (_) {
          ui.getPromptAction().showToast({ message: '无法分享图片' });
        }
        return;
      }
      if (action === 3) {
        try {
          const bytes = await readDocumentBytes(source.url, 48 * 1024 * 1024, true);
          const extension = await cbzPageExtension(bytes);
          if (!extension) throw new Error('无法识别图片格式');
          const uris = await new picker.DocumentViewPicker(context).save({
            newFileNames: [`第 ${index + 1} 页.${extension}`]
          });
          if (uris.length === 0) return;
          await safeFileWrite(uris[0], bytes);
          ui.getPromptAction().showToast({ message: '已保存图片' });
        } catch (_) {
          ui.getPromptAction().showToast({ message: '无法保存图片' });
        }
        return;
      }
      if (action !== 0) return;
      const result = await askPageDialog(ui, {
        message: '要将此页设为封面吗？',
        buttons: [{ text: '取消', color: this.themeSubtext }, { text: '确定', color: this.themePrimary }]
      }).catch(() => undefined);
      if (result?.index !== 1 || !this.readerOpen || this.chapterId !== chapterId || this.mangaId !== mangaId) return;
      const manga = await this.repository.getManga(mangaId);
      if (!manga?.favorite) {
        ui.getPromptAction().showToast({ message: '请先将作品加入书架' });
        return;
      }
      const uri = await storeMangaCover(context, source.url);
      await this.repository.setMangaCustomCover(mangaId, uri);
      this.onCoverChanged(mangaId, uri);
      ui.getPromptAction().showToast({ message: '已更新封面' });
    } catch (_) {
      try {
        ui.getPromptAction().showToast({ message: '无法更新封面' });
      } catch (_) {}
    }
  }

  private doubleTapAnimSpeed: string = '正常';
  private useVolumeKeys: boolean = false;
  private reverseVolumeKeys: boolean = false;
  private volumeKeysSubscribed: boolean = false;
  private readonly volumeUpPressed = (_: SystemKeyEvent): void => { this.handleVolumeKey(false); };
  private readonly volumeDownPressed = (_: SystemKeyEvent): void => { this.handleVolumeKey(true); };
  private tapGuideRequested: boolean = false;
  private tapGuideTimer?: number;
  @State private tapGuideRegions: ReaderTapRegion[] = [];

  private async loadExtendedViewerSettings(mangaId: string, request: number): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context) return;
    Promise.all([
      readReaderViewerSettings(context).catch(() => DEFAULT_READER_VIEWER_SETTINGS),
      updatesPreferences.getCustomPreference<string>('imageScaleType', '适应屏幕'),
      updatesPreferences.getCustomPreference<string>('zoomStart', '自动'),
      updatesPreferences.getCustomPreference<boolean>('dualPageSplitPaged', false),
      updatesPreferences.getCustomPreference<boolean>('webtoonDoubleTapZoom', true),
      updatesPreferences.getCustomPreference<string>('doubleTapAnimSpeed', '正常'),
      updatesPreferences.getCustomPreference<boolean>('readWithVolumeKeys', false),
      updatesPreferences.getCustomPreference<boolean>('readWithVolumeKeysInverted', false),
      updatesPreferences.getCustomPreference<boolean>('showNavigationOverlayOnStart', false)
    ]).then((vals: [ReaderViewerSettings, string, string, boolean, boolean, string, boolean, boolean, boolean]) => {
      if (!this.isCurrentSettings(mangaId, request)) return;
      this.viewerSettings = vals[0];
      this.imageScaleType = vals[1];
      this.zoomStart = vals[2];
      this.dualPageSplitPaged = vals[3];
      this.webtoonDoubleTapZoom = vals[4];
      this.doubleTapAnimSpeed = vals[5];
      this.useVolumeKeys = vals[6];
      this.reverseVolumeKeys = vals[7];
      this.tapGuideRequested = vals[8];
      this.updateVolumeKeys();
      this.showTapGuide();
    }).catch(() => {});
  }

  private canUseVolumeKeys(): boolean {
    return this.isReaderInteractive() && this.readerOpen && this.useVolumeKeys && this.restored && !this.loading && this.pages.length > 0 &&
      !this.errorMessage && !this.settingsOpen && !this.chapterDrawerOpen && this.pageActionIndex < 0 &&
      !this.webAddress && this.quickStrip === 'none';
  }

  private handleVolumeKey(down: boolean): void {
    if (!this.canUseVolumeKeys() || this.pinchingReader || hasPageDialog()) return;
    this.hideTapGuide();
    this.stepContent(down !== this.reverseVolumeKeys ? 1 : -1);
  }

  private updateVolumeKeys(): void {
    if (!this.canUseVolumeKeys()) {
      this.unsubscribeVolumeKeys();
      return;
    }
    if (this.volumeKeysSubscribed) return;
    try {
      inputConsumer.on('keyPressed', { key: KeyCode.KEYCODE_VOLUME_UP, action: 1, isRepeat: false }, this.volumeUpPressed);
      this.volumeKeysSubscribed = true;
      inputConsumer.on('keyPressed', { key: KeyCode.KEYCODE_VOLUME_DOWN, action: 1, isRepeat: false }, this.volumeDownPressed);
    } catch (_) {
      this.unsubscribeVolumeKeys();
      console.warn('Reader volume key subscription unavailable');
    }
  }

  private unsubscribeVolumeKeys(): void {
    if (!this.volumeKeysSubscribed) return;
    this.volumeKeysSubscribed = false;
    try { inputConsumer.off('keyPressed', this.volumeUpPressed); } catch (_) {}
    try { inputConsumer.off('keyPressed', this.volumeDownPressed); } catch (_) {}
  }

  private updateViewerPref(field: keyof ReaderViewerSettings, value: number | boolean): void {
    const next: ReaderViewerSettings = {
      tapZonePager: field === 'tapZonePager' ? value as number : this.viewerSettings.tapZonePager,
      tapInvertPager: field === 'tapInvertPager' ? value as number : this.viewerSettings.tapInvertPager,
      tapZoneWebtoon: field === 'tapZoneWebtoon' ? value as number : this.viewerSettings.tapZoneWebtoon,
      tapInvertWebtoon: field === 'tapInvertWebtoon' ? value as number : this.viewerSettings.tapInvertWebtoon,
      landscapeZoom: field === 'landscapeZoom' ? value as boolean : this.viewerSettings.landscapeZoom,
      navigateToPan: field === 'navigateToPan' ? value as boolean : this.viewerSettings.navigateToPan,
      dualPageInvertPaged: field === 'dualPageInvertPaged' ? value as boolean : this.viewerSettings.dualPageInvertPaged,
      dualPageRotateToFit: field === 'dualPageRotateToFit' ? value as boolean : this.viewerSettings.dualPageRotateToFit,
      dualPageRotateToFitInvert: field === 'dualPageRotateToFitInvert' ? value as boolean : this.viewerSettings.dualPageRotateToFitInvert,
      dualPageSplitWebtoon: field === 'dualPageSplitWebtoon' ? value as boolean : this.viewerSettings.dualPageSplitWebtoon,
      dualPageInvertWebtoon: field === 'dualPageInvertWebtoon' ? value as boolean : this.viewerSettings.dualPageInvertWebtoon,
      webtoonDisableZoomOut: field === 'webtoonDisableZoomOut' ? value as boolean : this.viewerSettings.webtoonDisableZoomOut
    };
    this.viewerSettings = next;
    const keyMap = new Map<string, string>([
      ['tapZonePager', 'navigation_mode_pager'],
      ['tapInvertPager', 'pager_nav_inverted'],
      ['tapZoneWebtoon', 'navigation_mode_webtoon'],
      ['tapInvertWebtoon', 'webtoon_nav_inverted'],
      ['landscapeZoom', 'landscape_zoom'],
      ['navigateToPan', 'navigate_pan'],
      ['dualPageInvertPaged', 'dual_page_invert_paged'],
      ['dualPageRotateToFit', 'dual_page_rotate_to_fit'],
      ['dualPageRotateToFitInvert', 'dual_page_rotate_to_fit_invert'],
      ['dualPageSplitWebtoon', 'dual_page_split_webtoon'],
      ['dualPageInvertWebtoon', 'dual_page_invert_webtoon'],
      ['webtoonDisableZoomOut', 'webtoon_disable_zoom_out']
    ]);
    const context = this.getUIContext().getHostContext();
    const prefKey = keyMap.get(field);
    if (context && prefKey) {
      saveReaderViewerSetting(context, prefKey, value).catch(() => { this.settingsError = '阅读器导航设置'; });
    }
  }

  private effectiveImageFit(): ImageFit {
    if (this.imageScaleType === '拉伸') return ImageFit.Fill;
    if (this.imageScaleType === '原始大小') return ImageFit.None;
    if (this.imageScaleType === '适应宽度' || this.imageScaleType === '适应高度') return ImageFit.Cover;
    return ImageFit.Contain;
  }

  private handleContentTap(event: GestureEvent): void {
    if (this.pinchingReader || this.contentTouchConsumed || this.settingsOpen || this.chapterDrawerOpen ||
      (this.chapterTransition && this.quickStrip === 'none')) return;
    const finger = event.fingerList[0];
    if (!finger || this.loading || !this.restored || this.errorMessage.length > 0 ||
      this.effectivePageCount() === 0 || this.contentWidth <= 0 || this.contentHeight <= 0) {
      this.dispatch('toggleControls');
      return;
    }
    const insets = this.readerContentInsets();
    const left = Number(insets.left ?? 0);
    const top = Number(insets.top ?? 0);
    const width = this.contentWidth - left - Number(insets.right ?? 0);
    const height = this.contentHeight - top - Number(insets.bottom ?? 0);
    const localX = finger.localX - left;
    const localY = finger.localY - top;
    if (localX < 0 || localY < 0 || localX >= width || localY >= height) return;
    const direction = this.tapDirection(localX / width, localY / height);
    if (direction === 0) this.dispatch('toggleControls');
    else this.stepContent(direction, height);
  }

  private tapDirection(rawX: number, rawY: number): number {
    const continuous = isContinuousReaderMode(this.readerMode);
    const verticalPaged = this.readerMode === '纵向单页';
    const zone = continuous ? this.viewerSettings.tapZoneWebtoon : this.viewerSettings.tapZonePager;
    const invert = continuous ? this.viewerSettings.tapInvertWebtoon : this.viewerSettings.tapInvertPager;
    const x = (invert === 1 || invert === 3) ? 1 - rawX : rawX;
    const y = (invert === 2 || invert === 3) ? 1 - rawY : rawY;

    let direction = 0;
    if (zone === 5) {
      direction = 0;
    } else if (zone === 1) {
      if (x >= 0.33 && x < 0.66 && y >= 0.33 && y < 0.66) direction = 0;
      else direction = (y < 0.25 || (y < 0.75 && x < 0.25)) ? -1 : 1;
    } else if (zone === 2) {
      if (x >= 0.33 && x < 0.66 && y >= 0.33 && y < 0.66) direction = 0;
      else direction = x < 0.33 ? -1 : 1;
    } else if (zone === 3) {
      const horizFlip = !continuous && !verticalPaged && this.rtl;
      if (x < 0.2) direction = horizFlip ? 1 : -1;
      else if (x >= 0.8) direction = horizFlip ? -1 : 1;
      else direction = 0;
    } else if (zone === 4) {
      const horizFlip = !continuous && !verticalPaged && this.rtl;
      if (x < 0.33) direction = horizFlip ? 1 : -1;
      else if (x >= 0.66) direction = horizFlip ? -1 : 1;
      else direction = 0;
    } else {
      if (continuous || verticalPaged) {
        direction = y < 0.33 || (y < 0.66 && x < 0.33) ? -1
          : y >= 0.66 || x >= 0.66 ? 1 : 0;
      } else {
        if (x < 0.33 || x >= 0.66) direction = (x < 0.33) === this.rtl ? 1 : -1;
        else direction = 0;
      }
    }

    return direction;
  }

  private stepContent(direction: number, height: number = this.pageViewportHeight || this.contentHeight): void {
    if (direction < 0) this.sourceBoundaryKeepsViewport = undefined;
    if (isContinuousReaderMode(this.readerMode)) {
      if (height <= 0) return;
      const offset = this.continuousScroller.currentOffset()?.yOffset ?? 0;
      if (direction < 0 ? this.continuousAtStart() : this.continuousScroller.isAtEnd()) {
        this.atChapterBoundary(direction > 0 ? 'next' : 'previous');
        return;
      }
      this.continuousScrolling = true;
      this.continuousMovingForward = direction > 0;
      this.pendingScrollRestore = false;
      this.continuousScroller.scrollTo({
        xOffset: 0, yOffset: Math.max(0, offset + direction * height * 0.75),
        animation: this.pageTransitions ? { duration: 240, curve: Curve.EaseOut, canOverScroll: false } : false
      });
    } else {
      this.dispatch(direction > 0 ? 'next' : 'previous');
    }
  }

  private showTapGuide(): void {
    if (!this.tapGuideRequested || this.loading || !this.restored || this.errorMessage || this.pages.length === 0) return;
    this.tapGuideRequested = false;
    const continuous = isContinuousReaderMode(this.readerMode);
    const zone = continuous ? this.viewerSettings.tapZoneWebtoon : this.viewerSettings.tapZonePager;
    if (zone === 5) return;
    const invert = continuous ? this.viewerSettings.tapInvertWebtoon : this.viewerSettings.tapInvertPager;
    const xEdges = zone === 1 ? [0, 0.25, 0.33, 0.66, 1] :
      zone === 3 ? [0, 0.2, 0.8, 1] : [0, 0.33, 0.66, 1];
    const yEdges = zone === 1 ? [0, 0.25, 0.33, 0.66, 0.75, 1] :
      zone === 2 || (zone === 0 && (continuous || this.readerMode === '纵向单页')) ? [0, 0.33, 0.66, 1] : [0, 1];
    if (invert === 1 || invert === 3) xEdges.reverse().forEach((edge: number, index: number) => { xEdges[index] = 1 - edge; });
    if (invert === 2 || invert === 3) yEdges.reverse().forEach((edge: number, index: number) => { yEdges[index] = 1 - edge; });
    const regions: ReaderTapRegion[] = [];
    for (let y = 0; y < yEdges.length - 1; y++) {
      for (let x = 0; x < xEdges.length - 1; x++) {
        const left = xEdges[x];
        const top = yEdges[y];
        const width = xEdges[x + 1] - left;
        const height = yEdges[y + 1] - top;
        regions.push({ left, top, width, height, direction: this.tapDirection(left + width / 2, top + height / 2), label: '' });
      }
    }
    regions.sort((a: ReaderTapRegion, b: ReaderTapRegion): number => b.width * b.height - a.width * a.height);
    for (let direction = -1; direction <= 1; direction++) {
      const region = regions.find((item: ReaderTapRegion): boolean => item.direction === direction);
      if (region) region.label = ['上一页', '呼出菜单', '下一页'][direction + 1];
    }
    this.tapGuideRegions = regions;
    this.tapGuideTimer = setTimeout(() => { this.hideTapGuide(); }, 2600);
  }

  private hideTapGuide(): void {
    if (this.tapGuideTimer !== undefined) clearTimeout(this.tapGuideTimer);
    this.tapGuideTimer = undefined;
    if (this.tapGuideRegions.length > 0) this.tapGuideRegions = [];
  }

  private togglePageZoom(event: GestureEvent): void {
    if (this.contentTouchConsumed) return;
    if (this.pinchingReader || this.settingsOpen || this.loading) return;
    const continuous = isContinuousReaderMode(this.readerMode);
    if (continuous ? !this.webtoonDoubleTapZoom : this.readerMode !== '单页' && this.readerMode !== '纵向单页') return;
    if (!this.pageImages[this.currentPage]?.url || this.pageImages[this.currentPage]?.failed) return;
    const duration = this.doubleTapAnimSpeed === '无动画' ? 0 : this.doubleTapAnimSpeed === '快' ? 120 : 200;
    if (continuous) {
      const finger = event.fingerList[0];
      if (!finger) return;
      const insets = this.readerContentInsets();
      const x = finger.localX - Number(insets.left ?? 0);
      const y = finger.localY - Number(insets.top ?? 0);
      this.rememberZoomOrigin(x, y, true);
      const targetScale = this.zoomScale > 1 ? 1 : 2;
      this.applyContinuousZoom(targetScale, x, y, duration);
      return;
    }
    if (duration === 0) this.applyPageZoom();
    else this.getUIContext().animateTo({ duration, curve: Curve.EaseOut }, () => this.applyPageZoom());
  }

  private applyPageZoom(): void {
    if (this.zoomScale > 1) {
      this.resetZoom();
    } else {
      this.zoomScale = 2;
      const align = this.zoomStart;
      if (align === '左侧') this.clampZoomOffset(this.zoomViewportWidth / 2, 0);
      else if (align === '右侧') this.clampZoomOffset(-this.zoomViewportWidth / 2, 0);
      else if (align === '自动') {
        this.clampZoomOffset(this.rtl ? -this.zoomViewportWidth / 2 : this.zoomViewportWidth / 2, 0);
      }
    }
  }

  private beginPinch(event: GestureEvent): void {
    if (this.settingsOpen || this.loading || this.chapterTransition || this.pageViewportHeight <= 0) return;
    const continuous = isContinuousReaderMode(this.readerMode);
    if (continuous ? !this.restored || this.pages.length === 0 : !this.pageImages[this.currentPage]?.url) return;
    this.rememberZoomOrigin(event.pinchCenterX, event.pinchCenterY, continuous);
    this.contentTouchConsumed = true;
    this.pinchingReader = true;
  }

  private rememberZoomOrigin(x: number, y: number, continuous: boolean): void {
    this.sourceBoundaryKeepsViewport = undefined;
    this.pinchCenterX = x - this.pageViewportWidth / 2;
    this.pinchCenterY = continuous ? y : y - this.pageViewportHeight / 2;
    this.pinchStartScale = this.zoomScale;
    this.pinchStartX = this.zoomX;
    this.pinchStartY = continuous ? (this.continuousScroller.currentOffset()?.yOffset ?? 0) : this.zoomY;
    if (continuous) {
      this.continuousScrolling = false;
      this.pendingScrollRestore = false;
      this.continuousStartPull = 0;
    }
  }

  private applyContinuousZoom(scale: number, x: number, y: number, duration: number = 0): void {
    const update = (): void => {
      this.zoomScale = scale;
      this.clampZoomOffset(x - this.pageViewportWidth / 2 - (this.pinchCenterX - this.pinchStartX) *
        scale / this.pinchStartScale, 0);
    };
    if (duration > 0) this.getUIContext().animateTo({ duration, curve: Curve.EaseOut }, update);
    else update();
    const yOffset = Math.max(0, this.pinchStartY + this.pinchCenterY / this.pinchStartScale - y / scale);
    this.continuousZoomScrolling = this.pinchingReader || yOffset !== this.pinchStartY;
    this.continuousScroller.scrollTo({
      xOffset: 0,
      yOffset,
      animation: duration > 0 ? { duration, curve: Curve.EaseOut, canOverScroll: false } : false
    });
  }

  private updatePinch(event: GestureEvent): void {
    if (!this.pinchingReader || !Number.isFinite(event.scale)) return;
    const continuous = isContinuousReaderMode(this.readerMode);
    const minimum = continuous && !this.viewerSettings.webtoonDisableZoomOut ? 0.75 : 1;
    const scale = Math.max(minimum, Math.min(4, this.pinchStartScale * event.scale));
    if (continuous) {
      this.applyContinuousZoom(scale, event.pinchCenterX, event.pinchCenterY);
      return;
    }
    this.zoomScale = scale;
    const ratio = this.zoomScale / this.pinchStartScale;
    this.clampZoomOffset(event.pinchCenterX - this.pageViewportWidth / 2 - (this.pinchCenterX - this.pinchStartX) * ratio,
      event.pinchCenterY - this.pageViewportHeight / 2 - (this.pinchCenterY - this.pinchStartY) * ratio);
  }

  private finishPinch(): void {
    if (!this.pinchingReader) return;
    this.pinchingReader = false;
    if (this.continuousZoomScrolling) this.captureContinuousOffset();
    this.continuousZoomScrolling = false;
  }

  private turnPageOnSwipe(index: number, event: GestureEvent, chapterId: string = this.chapterId): void {
    const vertical = this.readerMode === '纵向单页';
    const offset = vertical ? event.offsetY : event.offsetX;
    const across = vertical ? event.offsetX : event.offsetY;
    if (this.contentTouchConsumed || this.pinchingReader || chapterId !== this.chapterId || index !== this.currentPage || this.zoomScale > 1 ||
      this.settingsOpen || this.loading || !this.restored ||
      Math.abs(offset) < 48 || Math.abs(offset) <= Math.abs(across)) return;
    this.contentTouchConsumed = true;
    this.dispatch((offset > 0) === (!vertical && this.rtl) ? 'next' : 'previous');
  }

  private dispatch(kind: 'next' | 'previous' | 'toggleControls'): void {
    if (this.chapterTransition && kind !== 'toggleControls') {
      const direction = this.chapterTransition;
      if (direction === kind && this.transitionTarget) this.goToChapter(this.transitionTarget, direction,
        this.transitionFromBoundary, this.transitionKeepsViewport);
      else this.dismissChapterTransition();
      return;
    }
    const command: ReaderCommand = { kind, source: 'touch', issuedAt: Date.now() };
    if (command.kind === 'next') {
      if (!this.hasNextPage()) {
        this.atChapterBoundary('next');
        return;
      }
      this.seekPage(this.currentPage + this.pageStep(), true);
      return;
    } else if (command.kind === 'previous') {
      if (this.currentPage <= 0) {
        this.atChapterBoundary('previous');
        return;
      }
      this.seekPage(Math.max(0, this.currentPage - this.pageStep()), true);
      return;
    } else {
      if (this.settingsOpen) return;
      if (this.quickStrip !== 'none') this.setQuickStrip('none');
      else this.controlsVisible = !this.controlsVisible;
    }
    this.scheduleAutoHide();
  }

  @State private pageTurnOffset: number = 0;
  private pageViewportWidth: number = 0;
  @State private pageViewportHeight: number = 0;

  private updatePageViewport(width: number, height: number): void {
    const previousWidth = this.pageViewportWidth;
    const previousHeight = this.pageViewportHeight;
    if (width <= 0 || height <= 0 || (width === previousWidth && height === previousHeight)) return;
    this.pageViewportWidth = width;
    this.pageViewportHeight = height;
    if (previousWidth <= 0 || previousHeight <= 0) return;
    this.pinchingReader = false;
    if (isContinuousReaderMode(this.readerMode)) {
      this.continuousZoomScrolling = false;
      this.clampZoomOffset(this.zoomX * width / previousWidth, 0);
      const position = this.continuousIndex(this.currentPage);
      if (width !== previousWidth && this.restored && position >= 0) {
        this.continuousScrolling = false;
        this.pendingScrollRestore = true;
        this.restoreContinuousOffset(this.currentPage);
        if (this.pendingScrollRestore) this.continuousScroller.scrollToIndex(position, false, ScrollAlign.START);
      }
      return;
    }
    if (this.readerMode !== '双页' && this.zoomSourceWidth > 0 && this.zoomSourceHeight > 0) {
      this.zoomViewportWidth = width;
      this.zoomViewportHeight = height;
      const fit = this.effectiveImageFit();
      const fitWidth = width / this.zoomSourceWidth;
      const fitHeight = height / this.zoomSourceHeight;
      const scale = fit === ImageFit.None ? 1 : fit === ImageFit.Cover ? Math.max(fitWidth, fitHeight) :
        Math.min(fitWidth, fitHeight);
      this.zoomContentWidth = fit === ImageFit.Fill ? width : this.zoomSourceWidth * scale;
      this.zoomContentHeight = fit === ImageFit.Fill ? height : this.zoomSourceHeight * scale;
    }
    this.clampZoomOffset(this.zoomX * width / previousWidth, this.zoomY * height / previousHeight);
  }

  private seekPage(index: number, adjacent: boolean = false): void {
    const requested = Math.round(index);
    if (!this.restored || this.loading || this.settingsOpen || !Number.isFinite(index) ||
      requested < 0 || requested >= this.effectivePageCount()) return;
    const target = this.pageStart(requested);
    if (target === this.currentPage) return;
    this.sourceBoundaryKeepsViewport = undefined;
    if (this.transitionLoading && this.transitionFromBoundary) this.dismissChapterTransition();
    this.continuousScrolling = false;
    this.resetZoom();
    this.animatePageTurn(target > this.currentPage ? 1 : -1, adjacent && !isContinuousReaderMode(this.readerMode), () => {
      this.currentPage = target;
    });
    this.continuousInitialIndex = Math.max(0, this.continuousIndex(this.currentPage));
    this.flashForPageChange();
    this.scrollRatio = 0;
    this.pendingScrollRestore = false;
    this.errorMessage = '';
    if (isContinuousReaderMode(this.readerMode)) {
      this.continuousScroller.scrollToIndex(this.continuousInitialIndex, false, ScrollAlign.START);
    }
    this.scheduleAutoHide();
    this.resolveVisibleImages();
    this.persistProgress();
    this.maybeDownloadAhead();
  }

  private animatePageTurn(direction: number, animate: boolean, update: () => void): void {
    if (!animate || !this.pageTransitions) {
      this.pageTurnOffset = 0;
      update();
      return;
    }
    const vertical = this.readerMode === '纵向单页';
    const sign = direction * (!vertical && this.rtl ? -1 : 1);
    this.pageTurnOffset = sign * Math.min(24, (vertical ? this.pageViewportHeight : this.pageViewportWidth) * 0.08);
    this.getUIContext().animateTo({ duration: 180, curve: Curve.EaseOut }, update);
  }

  private trackContinuousPosition(position: ReaderPagePosition): void {
    if ((!this.continuousScrolling && !this.continuousZoomScrolling) || this.pendingScrollRestore || !this.restored ||
      this.settingsOpen || this.chapterTransition) return;
    if (position.chapterId === this.chapterId) {
      this.trackContinuousPage(position.index);
      return;
    }
    const chapter = this.nearbyChapters.get(position.chapterId);
    if (!chapter) return;
    if (position.chapterId === adjacentChapterId(this.navChaptersIndex, this.chapterId, 'next')) {
      this.trackContinuousPage(this.pages.length - 1);
    } else if (this.continuousMovingForward && !this.continuousZoomScrolling) {
      return;
    }
    this.persistProgress();
    this.loadChapter(position.chapterId, chapter.pages, { pageIndex: position.index, scrollRatio: 0 }, true);
    if (!this.continuousZoomScrolling) this.flashForPageChange();
    this.auditDownloadedPages();
    this.persistProgress();
    this.maybeDownloadAhead();
  }

  private trackContinuousPage(index: number): void {
    if ((!this.continuousScrolling && !this.continuousZoomScrolling) || this.pendingScrollRestore ||
      !isContinuousReaderMode(this.readerMode) || this.settingsOpen || this.chapterTransition || !this.restored ||
      index < 0 || index >= this.pages.length || index === this.currentPage) return;
    this.currentPage = index;
    if (!this.continuousZoomScrolling) this.flashForPageChange();
    this.scrollRatio = 0;
    this.pendingScrollRestore = false;
    this.persistProgress();
    this.maybeDownloadAhead();
  }

  private onContinuousRange(first: number, last: number): void {
    if (this.chapterTransition || !this.restored || !isContinuousReaderMode(this.readerMode) ||
      this.pages.length === 0 || first < 0 || last < first) return;
    const active = this.continuousIndex(this.currentPage);
    if (!this.continuousScrolling && !this.continuousZoomScrolling && (active < first || active > last)) return;
    const end = this.continuousPages.totalCount() - 1;
    const firstPosition = this.continuousPages.getData(Math.min(first, end));
    const lastPosition = this.continuousPages.getData(Math.min(last, end));
    if (!firstPosition || !lastPosition) return;
    const visiblePages: ReaderPagePosition[] = [];
    const firstBuffered = Math.max(0, first - 1);
    for (let index = firstBuffered; index <= Math.min(end, last + 2); index++) {
      visiblePages.push(this.continuousPages.getData(index));
    }
    this.trackContinuousPosition(firstPosition);
    for (let offset = 0; offset < visiblePages.length; offset++) {
      const position = visiblePages[offset];
      const index = firstBuffered + offset;
      const preloading = position.chapterId !== this.chapterId && (index < first || index > last);
      this.resolvePageImage(position.index, false, position.chapterId, preloading && !this.canLoadAhead(), preloading);
    }
    this.resolveVisibleImages(this.currentPage, lastPosition.chapterId === this.chapterId ? lastPosition.index : this.currentPage);
  }

  private resolveVisibleImages(first: number = this.currentPage, last: number = this.currentPage): void {
    if (this.pages.length === 0) return;
    this.refreshVisibleChapterSource();
    this.retireSourcePreviews(true);
    const start: number = Math.max(0, first - 1);
    const end: number = Math.min(this.pages.length - 1, last + 2);
    if (this.pagedCrop || this.continuousCrop) {
      let next: PageImageState[] | undefined;
      this.pageImages.forEach((state: PageImageState, index: number) => {
        if (!state?.cropped || (index >= start - 2 && index <= end + 2)) return;
        if (!next) next = this.pageImages.slice();
        this.releasePageBitmaps([state]);
        next[index] = { request: state.request, url: state.url, failed: state.failed, decodeSize: state.decodeSize,
          skipLocal: state.skipLocal, failedUrl: state.failedUrl, cropEvicted: true };
      });
      if (next) this.pageImages = next;
    }
    for (let index: number = start; index <= end; index++) {
      this.resolvePageImage(index);
    }
    this.prefetchAdjacentChapters();
  }

  private async maybeDownloadAhead(): Promise<void> {
    const amount = this.downloadAheadAmount;
    const chapterId = this.chapterId;
    if (!amount || !this.isReaderInteractive() || this.privateReading || !this.readerOpen || this.loading ||
      this.currentPage / Math.max(1, this.pages.length) <= 0.25 ||
      this.downloadAheadChecks.has(chapterId) || this.downloadAheadChecked.has(chapterId)) return;
    const nextId = adjacentChapterId(this.navChaptersIndex, chapterId, 'next');
    const context = this.getUIContext().getHostContext();
    if (!nextId || !context) return;
    const request = this.settingsRequest;
    const mangaId = this.mangaId;
    const directory = `${context.filesDir}/mihon-downloads/`;
    this.downloadAheadChecks.add(chapterId);
    try {
      const chapters = await this.repository.listChapters(mangaId);
      const current = chapters.find((chapter: ChapterSummary): boolean => chapter.id === chapterId);
      const next = chapters.find((chapter: ChapterSummary): boolean => chapter.id === nextId);
      if (!current?.downloaded || !next?.downloaded) return;
      const checks = await Promise.all([
        checkDownloadedPages(await this.repository.listPages(chapterId), directory),
        checkDownloadedPages(await this.repository.listPages(nextId), directory)
      ]);
      if (!checks[0].complete || !checks[1].complete) return;
      const excluded = await this.repository.listExcludedScanlators(mangaId);
      const prefs = decodeChapterPrefs(await this.repository.getChapterFlags(mangaId));
      const skips = await readReaderChapterSkips(context);
      const candidates = downloadAheadCandidates(chapters, next, excluded, prefs, skips.duplicates, amount);
      for (const chapter of candidates) {
        if (!this.isReaderInteractive() || this.privateReading || !this.isCurrentSettings(mangaId, request) ||
          this.chapterId !== chapterId) return;
        if (chapter.id !== nextId && !chapter.downloaded) await downloadRuntime.enqueueChapter(this.title, chapter, 'automatic');
      }
      this.downloadAheadChecked.add(chapterId);
    } catch (error) {
      console.error(`Reading download ahead failed: ${String(error)}`);
    } finally {
      this.downloadAheadChecks.delete(chapterId);
    }
  }

  private canLoadAhead(): boolean {
    return !this.wifiOnlyPreload || this.readerPreloadNetwork;
  }

  private onReaderPreloadNetworkChanged(): void {
    if (!this.wifiOnlyPreload) return;
    this.cancelUnusedChapterLoads();
    this.prefetchAdjacentChapters();
  }

  private isChapterLoadWanted(chapterId: string): boolean {
    if (!this.readerOpen) return false;
    return chapterId === this.chapterId || (this.transitionLoading && this.transitionTarget === chapterId) ||
      (this.isReaderInteractive() && this.canLoadAhead() &&
        (adjacentChapterId(this.navChaptersIndex, this.chapterId, 'next') === chapterId ||
          adjacentChapterId(this.navChaptersIndex, this.chapterId, 'previous') === chapterId));
  }

  private cancelUnusedChapterLoads(): void {
    for (const entry of this.chapterLoads) {
      if (!entry[1].wanted()) {
        this.chapterLoads.delete(entry[0]);
        entry[1].cancellation.cancel();
      }
    }
    for (const load of this.imageLoads.values()) {
      if (load.preloading && !this.isChapterLoadWanted(load.chapterId)) load.cancellation.cancel();
    }
  }

  private loadNeighbor(chapterId: string): Promise<PageDescriptor[]> {
    const ready = this.pagesFor(chapterId);
    if (ready.length > 0) return Promise.resolve(ready);
    const pending = this.chapterLoads.get(chapterId);
    if (pending && !pending.cancellation.cancelled && pending.wanted()) return pending.pages;
    pending?.cancellation.cancel();
    const mangaId = this.mangaId;
    const request = this.settingsRequest;
    const cancellation = new RequestCancellation();
    const wanted = (): boolean => this.isCurrentSettings(mangaId, request) && this.isChapterLoadWanted(chapterId);
    const task = this.loadPages(chapterId, wanted, cancellation).then((pages: PageDescriptor[]) => {
      cancellation.throwIfCancelled();
      if (!wanted()) throw new Error('章节预加载已取消');
      if (!pages.some((page: PageDescriptor): boolean => !!page.url || !!page.localUri)) {
        throw new Error('目标章节没有可阅读页面');
      }
      if (chapterId !== this.chapterId) this.rememberChapter(chapterId, pages, []);
      return pages;
    }).finally(() => {
      if (this.chapterLoads.get(chapterId)?.pages === task) this.chapterLoads.delete(chapterId);
    });
    this.chapterLoads.set(chapterId, { pages: task, cancellation, wanted });
    return task;
  }

  private async warmChapter(chapterId: string, start: number, count: number, wanted?: () => boolean,
    localOnly: boolean = false, decode: boolean = true): Promise<void> {
    const pages = this.pagesFor(chapterId);
    for (let index = start; index < Math.min(start + count, pages.length); index++) {
      if (wanted && !wanted()) return;
      const existing = this.imagesFor(chapterId)[index];
      if (existing?.url.startsWith('file://') &&
        !await isUsableLocalFile(localUriToPath(existing.url))) {
        this.failPageImage(index, existing.request, chapterId);
      }
      await this.resolvePageImage(index, true, chapterId, localOnly, true);
      if (wanted && !wanted()) return;
      const image = this.imagesFor(chapterId)[index];
      if (!image?.url || image.failed) throw new Error(`第 ${index + 1} 页加载失败`);
      if (decode && !image.cropped && image.url.startsWith('file://') && image.transitionPreview === undefined) {
        await this.warmTransitionPreview(chapterId, index, image);
      }
    }
  }

  private warmTransitionPreview(chapterId: string, index: number, state: PageImageState): Promise<void> {
    const pending = this.previewLoads.get(state.request);
    if (pending) return pending;
    const task = decodeReaderTransitionPreview(state.url).then((preview) => {
      const current = this.imagesFor(chapterId)[index];
      if (!this.readerOpen || current?.request !== state.request || current.failed || current.cropEvicted) {
        if (preview) preview.release().catch(() => {});
        return;
      }
      this.setPageImage(index, { request: current.request, url: current.url, failed: false,
        failedUrl: current.failedUrl, skipLocal: current.skipLocal, decodeSize: current.decodeSize,
        cropped: current.cropped, transitionPreview: preview, region: current.region }, chapterId);
    }).catch((_error: Error) => {
      this.failPageImage(index, state.request, chapterId);
      throw new Error(`第 ${index + 1} 页解码失败`);
    }).finally(() => { this.previewLoads.delete(state.request); });
    this.previewLoads.set(state.request, task);
    return task;
  }

  private releasePageBitmaps(images: PageImageState[], retained?: PageImageState): void {
    const discarded = new Set<image.PixelMap>();
    for (const state of images) {
      if (state?.cropped) discarded.add(state.cropped);
      if (state?.transitionPreview) discarded.add(state.transitionPreview);
    }
    if (retained?.cropped) discarded.delete(retained.cropped);
    if (retained?.transitionPreview) discarded.delete(retained.transitionPreview);
    if (discarded.size > 0) {
      setTimeout(() => discarded.forEach((bitmap: image.PixelMap) => { bitmap.release().catch(() => {}); }), 250);
    }
  }

  private prefetchAdjacentChapters(): void {
    const origin = this.chapterId;
    if (!this.readerOpen || this.loading || !this.isReaderInteractive() || this.pages.length === 0) return;
    const network = this.canLoadAhead();
    const key = `${origin}:${network}:${this.pageStep()}:${this.sourceEpoch}`;
    if (this.prefetchedFrom === key) return;
    this.prefetchedFrom = key;
    const request = this.settingsRequest;
    const wanted = (): boolean => this.readerOpen && this.isReaderInteractive() &&
      this.settingsRequest === request && this.chapterId === origin &&
      this.prefetchedFrom === key && (!network || this.canLoadAhead());
    this.prefetchChapter(origin, 'next', network, wanted);
    this.prefetchChapter(origin, 'previous', network, wanted);
  }

  private async prefetchChapter(origin: string, direction: ChapterDirection, network: boolean,
    wanted: () => boolean): Promise<void> {
    const target = adjacentChapterId(this.navChaptersIndex, origin, direction);
    if (!target) return;
    try {
      let pages = network ? await this.loadNeighbor(target) : await this.repository.listPages(target);
      if (!network && await sourceRuntime.needsFreshChapterPages(this.mangaId, pages)) {
        pages = await this.verifiedOfflinePages(pages, target);
      }
      if (!wanted() || pages.length === 0) return;
      const continuous = isContinuousReaderMode(this.readerMode);
      const step = this.pageStep();
      const first = direction === 'next' ? 0 : Math.floor((pages.length - 1) / step) * step;
      const start = direction === 'next' ? 0 : Math.max(0, first - 2);
      const count = Math.min(Math.max(3, step * 2), pages.length - start);
      if (!network) {
        const edge = pages.slice(start, start + count);
        if (edge.some((page: PageDescriptor): boolean => !page.localUri)) return;
        if (this.pagesFor(target).length === 0) this.rememberChapter(target, pages, []);
      }
      await this.warmChapter(target, first, step, wanted, !network);
      if (continuous && direction === 'next' && this.sourceChapterRefresh) await this.sourceChapterRefresh;
      if (wanted() && continuous && isContinuousReaderMode(this.readerMode) &&
        (direction === 'previous' || !this.sourceChapterRefresh)) {
        this.continuousPages.insert(target, pages.length, direction === 'previous');
      }
      if (direction === 'previous') {
        await this.warmChapter(target, start, first - start, wanted, !network, false);
      } else {
        await this.warmChapter(target, first + step, count - step, wanted, !network, false);
      }
    } catch (_) {
      // Foreground navigation retries the same neighbour if a background load fails.
    }
  }

  private setPageImage(index: number, state: PageImageState, chapterId: string = this.chapterId): void {
    const next = this.imagesFor(chapterId).slice();
    const old = next[index];
    if (old) this.releasePageBitmaps([old], state);
    next[index] = state;
    if (chapterId === this.chapterId) {
      this.pageImages = next;
    } else {
      const chapter = this.nearbyChapters.get(chapterId);
      if (chapter) this.rememberChapter(chapterId, chapter.pages, next);
    }
  }

  private resolvePageImage(index: number, retry: boolean = false, chapterId: string = this.chapterId,
    localOnly: boolean = false, preloading: boolean = false, refreshOnRetry: boolean = true): Promise<void> {
    if (!this.readerOpen || this.imageCancellation.cancelled) return Promise.resolve();
    if (preloading && !localOnly && !this.isChapterLoadWanted(chapterId)) return Promise.resolve();
    if (chapterId === this.chapterId && !localOnly) {
      if (retry && !preloading && refreshOnRetry) this.refreshVisibleChapterSource(true);
      const refreshing = this.sourceChapterRefresh;
      const current = this.pageImages[index];
      if (refreshing && (!current?.url || current.failed || current.cropEvicted)) {
        return refreshing.then(() => this.chapterId === chapterId ?
          this.resolvePageImage(index, retry, chapterId, localOnly, preloading, false) : undefined);
      }
    }
    const key = `${chapterId}:${index}`;
    const page = this.pagesFor(chapterId)[index];
    const previous = this.imagesFor(chapterId)[index];
    if (!page || (!page.localUri && (localOnly || !page.url))) return Promise.resolve();
    const pending = this.imageLoads.get(key);
    const replace = previous?.cropEvicted || (retry && previous?.failed);
    if (pending && pending.request === previous?.request && !pending.cancellation.cancelled && !replace) {
      if (!preloading) pending.preloading = false;
      return pending.task;
    }
    if (!replace && (previous?.url || previous?.failed)) return Promise.resolve();
    if (pending && pending.cancellation !== this.imageCancellation) {
      pending.cancellation.cancel();
    }
    const request = ++this.imageRequest;
    const failedUrl = previous?.cropEvicted ? previous.failedUrl : previous?.url || previous?.failedUrl;
    const skipLocal = previous?.skipLocal === true ||
      (failedUrl !== undefined && failedUrl === page.localUri && failedUrl !== page.url);
    this.setPageImage(index, { request, url: '', failed: false, failedUrl, skipLocal, decodeSize: previous?.decodeSize }, chapterId);
    const input: PageDescriptor = localOnly ? { index: page.index, url: '', localUri: page.localUri } : page;
    const cancelPreload = preloading && !localOnly && !!page.url;
    const cancellation = cancelPreload ? new RequestCancellation() : this.imageCancellation;
    const unsubscribe = cancelPreload ? this.imageCancellation.subscribe(() => { cancellation.cancel(); }) : undefined;
    let unownedCrop: image.PixelMap | undefined;
    const task = imageRuntime.resolve(input, failedUrl, skipLocal, undefined, cancellation, this.sessionImageCache,
      this.onlineImageScope).then(async (source) => {
      if (cancellation.cancelled || this.imagesFor(chapterId)[index]?.request !== request) return;
      if (!source.url) {
        if (!localOnly) this.failPageImage(index, request, chapterId);
        return;
      }
      const continuous = isContinuousReaderMode(this.readerMode);
      const crop = (continuous ? this.continuousCrop : this.pagedCrop) ? await cropReaderBorders(source.url) : undefined;
      const cropped = crop?.pixelMap;
      unownedCrop = cropped;
      const sourceSize = continuous && (!cropped || this.splitTallImages)
        ? await longPageDecodeSize(source.url, this.splitTallImages) : undefined;
      const regionSize = sourceSize?.regionSize;
      const region: image.Region | undefined = regionSize ? (crop?.region ?? { x: 0, y: 0, size: regionSize }) : undefined;
      const size = continuous && cropped ? (region?.size ?? (await cropped.getImageInfo()).size) : sourceSize;
      if (cancellation.cancelled || this.imagesFor(chapterId)[index]?.request !== request || !this.readerOpen) {
        return;
      }
      const ui = size ? this.getUIContext() : undefined;
      const decodeSize: ImageSourceSize | undefined = size && ui
        ? { width: ui.px2vp(size.width), height: ui.px2vp(size.height) } : undefined;
      const repairLocal = skipLocal || (page.localUri !== undefined && page.localUri !== source.url && !page.localUri.endsWith('.cbz'));
      this.setPageImage(index, { request, url: source.url, failed: false, skipLocal: repairLocal, decodeSize, cropped, region },
        chapterId);
      unownedCrop = undefined;
    }).catch((error: Error) => {
      if (this.readerOpen && !localOnly && !cancellation.cancelled) {
        const rateLimited = error instanceof ImageHttpError && error.status === 429;
        if ((rateLimited || (error instanceof ImageHttpError && error.requestSkipped)) &&
          this.imageLoads.get(key)?.preloading) return;
        this.failPageImage(index, request, chapterId, error instanceof UnsupportedAvifError, rateLimited);
      }
    }).finally(() => {
      unsubscribe?.();
      if (unownedCrop) unownedCrop.release().catch(() => {});
      if (this.imageLoads.get(key)?.task === task) this.imageLoads.delete(key);
    });
    this.imageLoads.set(key, { task, chapterId, request, cancellation, preloading: cancelPreload });
    return task;
  }

  private failPageImage(index: number, request: number, chapterId: string = this.chapterId,
    unsupportedAvif: boolean = false, rateLimited: boolean = false): void {
    const state = this.imagesFor(chapterId)[index];
    if (!state || state.request !== request || state.failed) return;
    this.setPageImage(index, { request, url: state.url, failed: true, failedUrl: state.failedUrl, skipLocal: state.skipLocal,
      decodeSize: state.decodeSize, unsupportedAvif, rateLimited }, chapterId);
    const page = this.pages[index];
    if (chapterId === this.chapterId && page?.localUri && !page.url) this.auditDownloadedPages();
    if (!unsupportedAvif && state.url.startsWith('file://') && !image.getImageSourceSupportedFormats().includes('image/avif')) {
      hasAvifFileHeader(state.url).then((avif: boolean): void => {
        if (!avif || !this.readerOpen || this.imagesFor(chapterId)[index]?.request !== request) return;
        this.setPageImage(index, { request, url: state.url, failed: true, failedUrl: state.failedUrl, skipLocal: state.skipLocal,
          decodeSize: state.decodeSize, unsupportedAvif: true }, chapterId);
      });
    }
  }

  private onPageDecoded(index: number, image: PageImageState, chapterId: string = this.chapterId): void {
    const state = this.imagesFor(chapterId)[index];
    const pages = this.pagesFor(chapterId);
    const page = pages[index];
    if (!this.readerOpen || !state || state.request !== image.request || state.failed || !page) return;
    if (chapterId === this.chapterId && this.sourcePreviewRequests.get(index) === image.request) return;
    if (index === pages.length - 1) this.decodedFinalRequests.set(chapterId, image.request);
    if (chapterId !== this.chapterId) return;
    if (this.pendingScrollRestore && this.scrollRatio === 1) this.restoreContinuousOffset(index);
    if (index === pages.length - 1) this.markDecodedChapterRead();
    if (!state.skipLocal) return;
    this.setPageImage(index, { request: state.request, url: state.url, failed: false, decodeSize: state.decodeSize,
      cropped: state.cropped, transitionPreview: state.transitionPreview, region: state.region });
    this.downloadAuditRequest++;
    downloadRuntime.repairDecodedPage(chapterId, page, state.url)
      .catch((error: Error) => console.error(`Offline page repair failed: ${error.message}`)).finally(() => {
        if (this.readerOpen && this.chapterId === chapterId && this.pages === pages) this.auditDownloadedPages(true);
      });
  }

  private announceReadingMode(): void {
    const context = this.getUIContext().getHostContext();
    if (!context) return;
    const request = this.settingsRequest;
    readShowReadingMode(context).then((enabled: boolean) => {
      if (!enabled || !this.readerOpen || this.settingsRequest !== request) return;
      this.getUIContext().getPromptAction().showToast({ message: readerModeLabel(this.readerMode, this.rtl) });
    }).catch(() => {});
  }

  private scheduleAutoHide(): void {
    if (this.hideTimer !== undefined) clearTimeout(this.hideTimer);
    this.hideTimer = undefined;
    if (!this.readerOpen || !this.autoHideControls || !this.controlsVisible || this.settingsOpen ||
      this.quickStrip !== 'none' || this.chapterDrawerOpen || this.pageActionIndex >= 0 || this.webAddress) return;
    this.hideTimer = setTimeout(() => {
      this.hideTimer = undefined;
      this.controlsVisible = false;
    }, 3000);
  }

  private setSettingsOpen(open: boolean): void {
    if (!open) {
      this.cancelReaderFilterDrag();
      this.cancelBrightnessDrag();
    }
    if (open && (hasPageDialog() || this.webAddress)) return;
    if (open && !this.settingsOpen) {
      this.sourceBoundaryKeepsViewport = undefined;
      this.setQuickStrip('none');
      if (this.transitionLoading && !this.chapterTransition) this.dismissChapterTransition();
      this.pageActionIndex = -1;
    }
    this.settingsOpen = open;
    this.scheduleAutoHide();
  }

  private isCurrentSettings(mangaId: string, request: number): boolean {
    return this.readerOpen && this.mangaId === mangaId && this.settingsRequest === request;
  }

  private async saveMangaLayout(settings?: MangaReaderSettings): Promise<void> {
    if (this.loading || this.savingSettings) return;
    this.sourceBoundaryKeepsViewport = undefined;
    const mangaId: string = this.mangaId;
    const request: number = this.settingsRequest;
    this.savingSettings = true;
    this.settingsError = '';
    try {
      const layout: MangaReaderSettings = settings ?? await this.repository.getReaderSettings();
      if (!this.isCurrentSettings(mangaId, request)) return;
      await this.repository.saveMangaReaderSettings(mangaId, settings);
      if (!this.isCurrentSettings(mangaId, request)) return;
      const wasContinuous = isContinuousReaderMode(this.readerMode);
      const nextContinuous = isContinuousReaderMode(layout.mode);
      if (nextContinuous !== wasContinuous) {
        if (wasContinuous) this.captureContinuousOffset();
        this.pendingScrollRestore = nextContinuous && this.scrollRatio > 0;
        this.releasePageBitmaps(this.pageImages);
        for (const chapter of this.nearbyChapters.values()) this.releasePageBitmaps(chapter.images);
        this.pageImages = [];
        this.nearbyChapters = new Map();
        this.prefetchedFrom = '';
        this.resetContinuousPages();
      }
      this.readerMode = layout.mode;
      this.currentPage = this.pageStart(this.currentPage);
      this.continuousInitialIndex = Math.max(0, this.continuousIndex(this.currentPage));
      this.announceReadingMode();
      this.resetZoom();
      this.rtl = this.horizontalRightToLeft(layout);
      this.mangaLayout = settings !== undefined;
      this.continuousScrolling = false;
      this.resolveVisibleImages();
    } catch (error) {
      if (this.isCurrentSettings(mangaId, request)) this.settingsError = error instanceof Error ? error.message : String(error);
    } finally {
      if (this.isCurrentSettings(mangaId, request)) this.savingSettings = false;
    }
  }

  private async saveAutoHideControls(value: boolean): Promise<void> {
    if (this.loading || this.savingSettings || this.autoHideControls === value) return;
    const mangaId: string = this.mangaId;
    const request: number = this.settingsRequest;
    this.savingSettings = true;
    this.settingsError = '';
    try {
      const global: ReaderSettings = await this.repository.getReaderSettings();
      if (!this.isCurrentSettings(mangaId, request)) return;
      await this.repository.saveReaderSettings({ mode: global.mode, rtl: global.rtl, autoHideControls: value });
      if (!this.isCurrentSettings(mangaId, request)) return;
      this.autoHideControls = value;
      this.scheduleAutoHide();
    } catch (error) {
      if (this.isCurrentSettings(mangaId, request)) this.settingsError = error instanceof Error ? error.message : String(error);
    } finally {
      if (this.isCurrentSettings(mangaId, request)) this.savingSettings = false;
    }
  }

  private persistProgress(): void {
    if (!this.isReaderInteractive() || this.privateReading || !this.restored || this.mangaId.length === 0 ||
      this.chapterId.length === 0 || this.effectivePageCount() === 0) return;
    this.flushReadDuration(true);
    // Hand the snapshot to the journal instead of firing overlapping writes:
    // it keeps one save in flight and collapses a burst of page turns into the
    // latest position, so the row cannot end up behind the visible page.
    this.queueProgress();
    const mangaId = this.mangaId;
    const chapterId = this.chapterId;
    const pageIndex = this.currentPage;
    const readAt = Date.now();
    const canWrite = (): boolean => !this.readingWrites.cancelled;
    libraryRuntime.runHistoryOperation(() => canWrite() ?
      this.repository.recordHistory(mangaId, chapterId, pageIndex, readAt, canWrite) : Promise.resolve())
      .catch((error: Error) => console.error(`History save failed: ${error.message}`));
    this.markDecodedChapterRead();
  }

  private markDecodedChapterRead(): void {
    if (!this.isReaderInteractive() || this.privateReading || !this.restored || this.hasNextPage() ||
      this.sourceChapterRefresh) return;
    const chapterId = this.chapterId;
    const lastPage = this.pageImages[this.effectivePageCount() - 1];
    if (!lastPage || lastPage.failed || lastPage.request !== this.decodedFinalRequests.get(chapterId) ||
      (this.trackingReadChapter === chapterId && this.trackingReadWrite)) return;
    const canWrite = (): boolean => !this.readingWrites.cancelled;
    const save = libraryRuntime.runHistoryOperation(() => canWrite() ?
      this.repository.markChapterRead(chapterId, true, false, canWrite) : Promise.resolve());
    this.trackingReadChapter = chapterId;
    this.trackingReadWrite = save;
    save.catch((error: Error) => {
      if (this.trackingReadWrite === save) this.trackingReadWrite = undefined;
      console.error(`Read state save failed: ${error.message}`);
    });
    this.syncDecodedChapter(chapterId, save);
    this.queueReadDownloadDeletion(chapterId, save);
    this.markExistingDuplicatesRead();
  }

  private queueReadDownloadDeletion(chapterId: string, saved: Promise<void>): void {
    if (this.privateReading || this.chapterId !== chapterId || this.hasNextPage() ||
      this.completedForDeletion.has(chapterId)) return;
    this.completedForDeletion.add(chapterId);
    const ordered = this.navChaptersIndex.chapters;
    const position = this.navChaptersIndex.positions.get(chapterId) ?? -1;
    const chapters = this.chapterList.slice();
    this.readDeletionQueue = this.readDeletionQueue.then(async (): Promise<void> => {
      await saved;
      if (this.readingWrites.cancelled) return;
      const settings = await updatesPreferences.getReadDownloadDeletion();
      if (settings.afterReadSlots < 0 || position < 0) return;
      const target = ordered[position - settings.afterReadSlots];
      if (!target) return;
      const ids = [target.id];
      if (target.chapterNumber >= 0 && webtoonEpisodeNumber(target.id) === undefined &&
        await updatesPreferences.getMarkExistingDuplicatesRead()) {
        for (const chapter of chapters) {
          if (chapter.id !== target.id && chapter.chapterNumber === target.chapterNumber) ids.push(chapter.id);
        }
      }
      if (!this.readingWrites.cancelled) await downloadRuntime.enqueueReadDownloadCleanup(ids, settings.afterReadSlots);
    }).catch((error: Error) => {
      this.completedForDeletion.delete(chapterId);
      console.error(`Read download cleanup scheduling failed: ${error.message}`);
    });
  }

  private syncDecodedChapter(chapterId: string, saved: Promise<void>): void {
    if (this.privateReading || this.chapterId !== chapterId || this.hasNextPage() || this.trackingSyncs.has(chapterId)) return;
    const chapter = this.chapterList.find((item: ChapterSummary): boolean => item.id === chapterId);
    if (!chapter || !Number.isFinite(chapter.chapterNumber) || chapter.chapterNumber <= 0) return;
    const generation = mangaUpdatesRuntime.getSessionGeneration();
    const canSync = (): boolean => !this.privateReading && !this.readingWrites.cancelled;
    this.trackingSyncs.add(chapterId);
    saved.then(async () => {
      const autoSync = await updatesPreferences.getCustomPreference<boolean>('autoUpdateTrack', true);
      if (canSync() && autoSync && generation >= 0 && generation === mangaUpdatesRuntime.getSessionGeneration()) {
        await mangaUpdatesRuntime.syncProgress(chapter.mangaId, chapter.chapterNumber, generation, canSync);
      } else this.trackingSyncs.delete(chapterId);
    }).catch(() => this.trackingSyncs.delete(chapterId));
  }

  private markExistingDuplicatesRead(): void {
    const chapterId = this.chapterId;
    if (this.privateReading || webtoonEpisodeNumber(chapterId) !== undefined) return;
    const canWrite = (): boolean => !this.readingWrites.cancelled;
    libraryRuntime.runHistoryOperation(async () => {
      if (canWrite() && await updatesPreferences.getMarkExistingDuplicatesRead() && canWrite()) {
        await this.repository.markChapterRead(chapterId, true, true, canWrite);
      }
    }).catch((error: Error) => console.error(`Duplicate read state save failed: ${error.message}`));
  }

  private queueProgress(): void {
    if (this.privateReading) return;
    libraryRuntime.readerProgressJournal.push({
      mangaId: this.mangaId,
      chapterId: this.chapterId,
      pageIndex: this.currentPage,
      scrollRatio: isContinuousReaderMode(this.readerMode) ? this.scrollRatio : 0,
      updatedAt: Date.now()
    }, this.readingWrites);
  }

  private enablePrivateReading(): void {
    this.flushReadDuration();
    this.readingWrites.cancel();
    libraryRuntime.readerProgressJournal.discardCancelled();
    this.privateReading = true;
    screenPrivacy.setReaderIncognito(true).catch(() => {
      if (this.readerOpen) this.getUIContext().getPromptAction().showToast({ message: '无法应用隐私界面' });
    });
  }

  private async setCropBorders(enabled: boolean): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || this.savingSettings) return;
    const continuous = isContinuousReaderMode(this.readerMode);
    if (enabled === (continuous ? this.continuousCrop : this.pagedCrop)) return;
    this.savingSettings = true;
    this.settingsError = '';
    try {
      await saveReaderCrop(context, continuous, enabled);
      if (!this.readerOpen) return;
      if (continuous) this.continuousCrop = enabled;
      else this.pagedCrop = enabled;
      this.releasePageBitmaps(this.pageImages);
      this.pageImages = [];
      const neighbors = new Map<string, ReaderChapterPages>();
      for (const entry of this.nearbyChapters) {
        this.releasePageBitmaps(entry[1].images);
        neighbors.set(entry[0], { pages: entry[1].pages, images: [] });
      }
      this.nearbyChapters = neighbors;
      this.prefetchedFrom = '';
      this.resolveVisibleImages();
    } catch (_) {
      this.settingsError = '裁剪边缘';
    } finally {
      this.savingSettings = false;
    }
  }

  private applyOrientation(flag: number): void {
    const readerWindow = this.orientationWindow;
    if (!readerWindow) return;
    const modes: window.Orientation[] = [window.Orientation.AUTO_ROTATION, window.Orientation.AUTO_ROTATION,
      window.Orientation.AUTO_ROTATION_PORTRAIT, window.Orientation.AUTO_ROTATION_LANDSCAPE,
      window.Orientation.PORTRAIT, window.Orientation.LANDSCAPE, window.Orientation.PORTRAIT_INVERTED];
    const mode = modes[flag / 8] ?? window.Orientation.AUTO_ROTATION;
    this.orientationWrite = this.orientationWrite.then(() => readerWindow.setPreferredOrientation(mode)).catch(() => {});
  }

  private async setOrientation(flag: number): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || this.savingSettings || this.orientation === flag) return;
    const mangaId = this.mangaId;
    this.savingSettings = true;
    this.settingsError = '';
    try {
      await saveReaderOrientation(context, flag, mangaId);
      if (!this.readerOpen || this.mangaId !== mangaId) return;
      this.orientation = flag;
      this.applyOrientation(flag || this.defaultOrientation);
    } catch (_) {
      this.settingsError = '屏幕方向';
    } finally {
      this.savingSettings = false;
    }
  }

  private async loadReaderBrightness(): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context) return;
    const mangaId = this.mangaId;
    const request = this.settingsRequest;
    this.brightnessReady = false;
    this.brightnessReadFailed = false;
    try {
      const settings = await readReaderBrightness(context);
      const readerWindow = await window.getLastWindow(context);
      if (!this.isCurrentSettings(mangaId, request)) return;
      this.brightnessWindow = readerWindow;
      this.originalBrightness = readerWindow.getWindowProperties().brightness;
      this.customBrightness = settings.enabled;
      this.brightnessValue = settings.value;
      this.brightnessReady = true;
      if (settings.enabled) this.updateBrightness();
    } catch (_) {
      if (this.isCurrentSettings(mangaId, request)) this.brightnessReadFailed = true;
    }
  }

  private cancelBrightnessDrag(): void {
    if (this.brightnessBeforeDrag === undefined) return;
    this.brightnessValue = this.brightnessBeforeDrag;
    this.brightnessBeforeDrag = undefined;
    this.updateBrightness(false, true);
  }

  private updateBrightness(save: boolean = false, preview: boolean = false): void {
    const enabled = this.customBrightness;
    const value = this.brightnessValue;
    const readerWindow = this.brightnessWindow;
    const context = this.getUIContext().getHostContext();
    const mangaId = this.mangaId;
    const request = this.settingsRequest;
    const operation = ++this.brightnessRequest;
    const commit = preview ? this.brightnessCommitRequest : ++this.brightnessCommitRequest;
    if (!preview) this.brightnessError = '';
    let error = '无法保存自定义亮度';
    this.brightnessWork = this.brightnessWork.then(async (): Promise<void> => {
      if (save && context) await saveReaderBrightness(context, enabled, value);
      if (operation === this.brightnessRequest && readerWindow &&
        this.brightnessWindow === readerWindow && this.isCurrentSettings(mangaId, request)) {
        error = '无法应用自定义亮度';
        await readerWindow.setWindowBrightness(!enabled || value === 0 ? this.originalBrightness :
          value < 0 ? 0.01 : value / 100);
      }
    }).catch(() => {
      if (!preview && this.isCurrentSettings(mangaId, request) && commit === this.brightnessCommitRequest) {
        this.brightnessError = error;
      }
    });
  }

  aboutToDisappear(): void {
    this.stopObservingSource?.();
    this.stopObservingSource = undefined;
    this.unsubscribeVolumeKeys();
    this.hideTapGuide();
    if (this.continuousScrolling) this.captureContinuousOffset();
    this.flushReadDuration();
    this.releasePageBitmaps(this.pageImages);
    for (const chapter of this.nearbyChapters.values()) this.releasePageBitmaps(chapter.images);
    setSystemBarOverride(undefined);
    const brightnessWindow = this.brightnessWindow;
    const originalBrightness = this.originalBrightness;
    this.brightnessWindow = undefined;
    if (brightnessWindow) {
      this.brightnessWork = this.brightnessWork.then(() => brightnessWindow.setWindowBrightness(originalBrightness))
        .catch(() => {});
    }
    this.imageCancellation.cancel();
    imageRuntime.releaseArchive();
    this.refreshCancellation?.cancel();
    this.transitionCancellation?.cancel();
    for (const load of this.chapterLoads.values()) load.cancellation.cancel();
    this.chapterLoads.clear();
    const sessionCache = this.sessionImageCache;
    this.sessionImageCache = undefined;
    if (sessionCache) {
      Promise.all(Array.from(this.imageLoads.values(), (load: ReaderImageLoad): Promise<void> => load.task))
        .then(() => sessionCache.releaseReaderSession()).catch(() => {
          console.warn('Reader session cache cleanup failed');
        });
    }
    this.clearReaderFlash();
    screenPrivacy.setReaderIncognito(false).catch(() => {});
    this.applyOrientation(8);
    this.orientationWindow = undefined;
    const barsWindow = this.barsWindow;
    this.barsWindow = undefined;
    if (barsWindow) {
      barsWindow.off('avoidAreaChange', this.cutoutChanged);
      this.barsWork = this.barsWork.then(async () => {
        if (this.restoreReaderWindowLayout) await barsWindow.setWindowLayoutFullScreen(false).catch(() => {});
        await this.setReaderSystemBars(barsWindow, true);
      }).catch(() => {});
    }
    const readerWindow = this.keptAwakeWindow;
    this.keptAwakeWindow = undefined;
    if (readerWindow) readerWindow.setWindowKeepScreenOn(false).catch(() => {});
    this.settingsRequest++;
    this.savingSettings = false;
    this.refreshRequest++;
    backDispatcher.remove('reader');
    if (this.hideTimer !== undefined) clearTimeout(this.hideTimer);
    this.persistProgress();
    this.readDeletionQueue.then(() => downloadRuntime.drainReadDownloadCleanup())
      .catch((error: Error) => console.error(`Read download cleanup failed: ${error.message}`));
  }

  private updateReaderFlash(settings: ReaderFlashSettings): void {
    if (this.readerFlash.interval !== settings.interval || this.readerFlash.enabled !== settings.enabled) this.flashTurns = 0;
    this.readerFlash = settings;
    if (!settings.enabled) this.clearReaderFlash();
  }

  private flashForPageChange(): void {
    const settings = this.readerFlash;
    if (!settings.enabled) return;
    const due = this.flashTurns % settings.interval === 0;
    this.flashTurns++;
    if (!due || this.flashOverlay) return;
    this.flashOverlay = settings.mode === 'BLACK' ? '#000000' : '#FFFFFF';
    if (settings.mode === 'WHITE_BLACK') {
      this.flashHalfTimer = setTimeout(() => { this.flashOverlay = '#000000'; }, settings.duration / 2);
    }
    this.flashEndTimer = setTimeout(() => { this.clearReaderFlash(); }, settings.duration);
  }

  private clearReaderFlash(): void {
    if (this.flashHalfTimer !== undefined) clearTimeout(this.flashHalfTimer);
    if (this.flashEndTimer !== undefined) clearTimeout(this.flashEndTimer);
    this.flashHalfTimer = undefined;
    this.flashEndTimer = undefined;
    this.flashOverlay = '';
  }

  private async loadReaderColorFilter(): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context) return;
    const mangaId = this.mangaId;
    const request = this.settingsRequest;
    this.readerFilterReady = false;
    this.readerFilterBeforeDrag = undefined;
    this.readerFilterReadFailed = false;
    this.failedReaderFilterSave = undefined;
    try {
      const settings = await readReaderColorFilter(context);
      if (!this.isCurrentSettings(mangaId, request)) return;
      this.readerFilter = settings;
      this.readerFilterReady = true;
    } catch (_) {
      if (this.isCurrentSettings(mangaId, request)) this.readerFilterReadFailed = true;
    }
  }

  private applyReaderColorFilter(settings: ReaderColorFilterSettings, persist: boolean = true): void {
    const context = this.getUIContext().getHostContext();
    if (!context || !this.readerFilterReady) return;
    if (this.settingsOpen && settings.enabled !== this.readerFilter.enabled) {
      this.getUIContext().animateTo(SHEET_RESIZE_MOTION, () => { this.readerFilter = settings; });
    } else {
      this.readerFilter = settings;
    }
    if (!persist) return;
    this.readerFilterBeforeDrag = undefined;
    this.failedReaderFilterSave = undefined;
    const mangaId = this.mangaId;
    const request = this.settingsRequest;
    const saveRequest = ++this.readerFilterSaveRequest;
    saveReaderColorFilter(context, settings).catch(() => {
      if (this.isCurrentSettings(mangaId, request) && saveRequest === this.readerFilterSaveRequest) {
        this.failedReaderFilterSave = settings;
      }
    });
  }

  private changeColorFilterToggle(type: 'enabled' | 'grayscale' | 'inverted', enabled: boolean): void {
    const current = this.readerFilter;
    const settings: ReaderColorFilterSettings = {
      enabled: type === 'enabled' ? enabled : current.enabled,
      color: current.color,
      mode: current.mode,
      grayscale: type === 'grayscale' ? enabled : current.grayscale,
      inverted: type === 'inverted' ? enabled : current.inverted
    };
    this.applyReaderColorFilter(settings);
  }

  private cancelReaderFilterDrag(): void {
    if (!this.readerFilterBeforeDrag) return;
    this.readerFilter = this.readerFilterBeforeDrag;
    this.readerFilterBeforeDrag = undefined;
  }

  private setColorFilterChannel(index: number, value: number, change: SliderChangeMode): void {
    if (!this.readerFilterReady) return;
    const current = this.readerFilter;
    if (change === SliderChangeMode.Begin || change === SliderChangeMode.Moving) {
      this.readerFilterBeforeDrag = this.readerFilterBeforeDrag ?? current;
    }
    const shift = READER_FILTER_SHIFTS[index];
    const color = (current.color & ~(255 << shift)) | (Math.round(value) << shift);
    this.applyReaderColorFilter({
      enabled: current.enabled, color, mode: current.mode, grayscale: current.grayscale, inverted: current.inverted
    }, change === SliderChangeMode.End || change === SliderChangeMode.Click);
  }

  private setColorFilterMode(mode: number): void {
    if (mode === this.readerFilter.mode) return;
    const current = this.readerFilter;
    this.applyReaderColorFilter({
      enabled: current.enabled, color: current.color, mode, grayscale: current.grayscale, inverted: current.inverted
    });
  }

  @Builder
  private readerColorSettings() {
    if (this.brightnessError) {
      Row({ space: 12 }) {
        Text(this.brightnessError).fontSize(13).fontColor(this.themeError).layoutWeight(1)
        Button('重试').enabled(this.brightnessReady).onClick(() => {
          if (!this.brightnessError) return;
          this.cancelBrightnessDrag();
          this.updateBrightness(this.brightnessError === '无法保存自定义亮度');
        })
      }.width('100%')
    }
    if (this.brightnessReadFailed) {
      Row({ space: 12 }) {
        Text('无法读取自定义亮度').fontSize(13).fontColor(this.themeError).layoutWeight(1)
        Button('重试').onClick(() => { this.loadReaderBrightness(); })
      }.width('100%')
    }
    Row() {
      Text('自定义亮度').fontSize(15).fontColor(this.themeText).layoutWeight(1)
        .enabled(this.brightnessReady)
        .onClick(() => this.setCustomBrightness(!this.customBrightness))
      Toggle({ type: ToggleType.Switch, isOn: this.customBrightness })
        .selectedColor(this.themePrimary)
        .enabled(this.brightnessReady).accessibilityText('自定义亮度')
        .onChange((enabled: boolean) => this.setCustomBrightness(enabled))
    }.width('100%')
    if (this.brightnessReady && this.customBrightness) {
      Row({ space: 8 }) {
        Text('自定义亮度').fontSize(14).fontColor(this.themeText).layoutWeight(1)
        Text(String(this.brightnessValue))
          .fontSize(13).fontColor(this.themeSubtext).padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .borderRadius(12).backgroundColor(this.themeCardBg)
      }.width('100%')
      Slider({ value: this.brightnessValue, min: -75, max: 100, step: 1 })
        .width('100%').accessibilityText('自定义亮度数值')
        .onChange((value: number, mode: SliderChangeMode) => {
          if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
            this.brightnessBeforeDrag = this.brightnessBeforeDrag ?? this.brightnessValue;
            this.brightnessValue = Math.round(value);
            this.updateBrightness(false, true);
          } else if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
            this.brightnessBeforeDrag = undefined;
            this.brightnessValue = Math.round(value);
            this.updateBrightness(true);
          }
        })
        .onTouch((event: TouchEvent) => {
          if (event.type === TouchType.Cancel) this.cancelBrightnessDrag();
        })
    }

    Column({ space: 12 }) {
      if (this.failedReaderFilterSave) {
        Row({ space: 12 }) {
          Text('无法保存色彩滤镜').fontSize(13).fontColor(this.themeError).layoutWeight(1)
          Button('重试').onClick(() => {
            const settings = this.failedReaderFilterSave;
            if (settings) this.applyReaderColorFilter(settings);
          })
        }.width('100%')
      }
      if (this.readerFilterReadFailed) {
        Row({ space: 12 }) {
          Text('无法读取色彩滤镜').fontSize(13).fontColor(this.themeError).layoutWeight(1)
          Button('重试').onClick(() => { this.loadReaderColorFilter(); })
        }.width('100%')
      }
      Row() {
        Text('色彩滤镜').fontSize(15).fontColor(this.themeText).layoutWeight(1)
          .enabled(this.readerFilterReady)
          .onClick(() => this.changeColorFilterToggle('enabled', !this.readerFilter.enabled))
        Toggle({ type: ToggleType.Switch, isOn: this.readerFilter.enabled })
          .selectedColor(this.themePrimary)
          .enabled(this.readerFilterReady)
          .accessibilityText('色彩滤镜')
          .onChange((enabled: boolean) => this.changeColorFilterToggle('enabled', enabled))
      }
      .width('100%')
      Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) } }) {
        ForEach(['护眼暖光', '羊皮纸', '夜间柔光', '重置'], (label: string, index: number) => {
          this.readerSettingOption({ label, selected: false, action: () => this.applyFilterPreset(index) })
        }, (label: string) => label)
      }.width('100%').enabled(this.readerFilterReady && this.brightnessReady)
      if (this.readerFilter.enabled) {
        ForEach(READER_FILTER_CHANNELS, (label: string, index: number) => {
          Column({ space: 2 }) {
            Row({ space: 8 }) {
              Text(label).fontSize(14).fontColor(this.themeText).layoutWeight(1)
              Text(String((this.readerFilter.color >>> READER_FILTER_SHIFTS[index]) & 255))
                .fontSize(13).fontColor(this.themeSubtext).padding({ left: 10, right: 10, top: 4, bottom: 4 })
                .borderRadius(12).backgroundColor(this.themeCardBg)
            }.width('100%')
            Slider({ min: 0, max: 255, step: 1,
              value: (this.readerFilter.color >>> READER_FILTER_SHIFTS[index]) & 255 })
              .width('100%')
              .enabled(this.readerFilterReady)
              .accessibilityText(READER_FILTER_CHANNEL_NAMES[index])
              .onChange((value: number, change: SliderChangeMode) => this.setColorFilterChannel(index, value, change))
              .onTouch((event: TouchEvent) => {
                if (event.type === TouchType.Cancel) this.cancelReaderFilterDrag();
              })
          }
          .width('100%')
        }, (label: string) => label)
        Text('滤镜混合模式').fontSize(15).fontColor(this.themeText).width('100%')
        Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) } }) {
          ForEach(READER_FILTER_MODES, (label: string, index: number) => {
            this.readerSettingOption({
              label,
              selected: this.readerFilter.mode === index,
              action: () => { this.setColorFilterMode(index); }
            })
          }, (label: string, index: number) => `${label}:${this.readerFilter.mode === index}`)
        }.width('100%')
          .enabled(this.readerFilterReady)
      }
      Row() {
        Text('灰度').fontSize(15).fontColor(this.themeText).layoutWeight(1)
          .enabled(this.readerFilterReady)
          .onClick(() => this.changeColorFilterToggle('grayscale', !this.readerFilter.grayscale))
        Toggle({ type: ToggleType.Switch, isOn: this.readerFilter.grayscale })
          .selectedColor(this.themePrimary)
          .enabled(this.readerFilterReady)
          .accessibilityText('灰度')
          .onChange((enabled: boolean) => this.changeColorFilterToggle('grayscale', enabled))
      }
      .width('100%')
      Row() {
        Text('反色').fontSize(15).fontColor(this.themeText).layoutWeight(1)
          .enabled(this.readerFilterReady)
          .onClick(() => this.changeColorFilterToggle('inverted', !this.readerFilter.inverted))
        Toggle({ type: ToggleType.Switch, isOn: this.readerFilter.inverted })
          .selectedColor(this.themePrimary)
          .enabled(this.readerFilterReady)
          .accessibilityText('反色')
          .onChange((enabled: boolean) => this.changeColorFilterToggle('inverted', enabled))
      }
      .width('100%')
    }
    .width('100%').margin({ top: 16 })
  }

  private applyFilterPreset(index: number): void {
    if (!this.readerFilterReady || !this.brightnessReady) return;
    const colors: number[] = [0x22FFB56A, 0x34E8C688, 0x226678A0];
    const brightness: number[] = [-8, -12, -28, 0];
    this.cancelReaderFilterDrag();
    this.cancelBrightnessDrag();
    this.applyReaderColorFilter(index === 3 ? DEFAULT_READER_COLOR_FILTER :
      { enabled: true, color: colors[index], mode: 0, grayscale: false, inverted: false });
    this.customBrightness = index !== 3;
    this.brightnessValue = brightness[index];
    this.updateBrightness(true);
  }

  private setCustomBrightness(enabled: boolean): void {
    this.cancelBrightnessDrag();
    this.getUIContext().animateTo(SHEET_RESIZE_MOTION, () => { this.customBrightness = enabled; });
    this.updateBrightness(true);
  }

  private readingModeOptions(override: boolean, mode: ReaderMode, rtl: boolean): ReaderSettingOption[] {
    const selected = override ? readerModeLabel(mode, rtl) : '跟随全局设置';
    return [{
      label: '跟随全局设置',
      selected: !override,
      action: () => { if (this.mangaLayout) this.saveMangaLayout(); }
    }, ...READER_MODE_CHOICES.map((choice: ReaderModeChoice): ReaderSettingOption => ({
      label: choice.label,
      selected: choice.label === selected,
      action: () => { this.selectReadingMode(choice); }
    }))];
  }

  private orientationOptions(orientation: number): ReaderSettingOption[] {
    return READER_ORIENTATION_LABELS.map((label: string, index: number): ReaderSettingOption => ({
      label,
      selected: orientation === index * 8,
      action: () => { this.setOrientation(index * 8); }
    }));
  }

  @Builder
  private readerSettingOption(option: ReaderSettingOption) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 6 }) {
        if (option.selected) {
          SymbolGlyph($r('sys.symbol.checkmark')).fontSize(16).fontColor([this.themeText])
            .accessibilityLevel('no')
        }
        Text(option.label).fontSize(13).fontColor(option.selected ? this.themeText : this.themeSubtext)
          .flexShrink(1).wordBreak(WordBreak.BREAK_WORD)
      }
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
    }
    .padding(0)
    .constraintSize({ minHeight: 40, maxWidth: '100%' })
    .border({ width: 1, radius: 8, color: option.selected ? Color.Transparent : this.themeDivider })
    .backgroundColor(option.selected ? this.themeHighlight : Color.Transparent)
    .enabled(!this.loading && !this.savingSettings)
    .accessibilityText(option.label)
    .accessibilitySelected(option.selected)
    .onClick(option.action)
  }

  @Builder
  private readerSwitchRow($$: ReaderSwitchOption) {
    Row() {
      Text($$.label).fontSize(15).fontColor(this.themeText).layoutWeight(1)
        .enabled($$.enabled)
        .onClick(() => $$.onToggle(!$$.selected))
      Toggle({ type: ToggleType.Switch, isOn: $$.selected })
        .selectedColor(this.themePrimary)
        .accessibilityText($$.label)
        .enabled($$.enabled)
        .onChange((checked: boolean) => { if (checked !== $$.selected) $$.onToggle(checked); })
    }
    .width('100%')
    .constraintSize({ minHeight: 42 })
    .margin({ bottom: 8 })
  }

  @Builder
  private tapZoneDiagram($$: ReaderTapDiagram) {
    Shape() {
      Path().commands('M0 0h24v24H0z').fill(this.themePrimaryContainer).strokeWidth(0)
      Path().commands($$.index === 0 ? ($$.vertical ? 'M0 0h24v8H8v8H0z' : 'M0 0h8v24H0z') :
        $$.index === 1 ? 'M0 0h24v6H6v12H0z' : $$.index === 2 ? 'M0 0h8v24H0z' : 'M0 0h4.8v24H0z')
        .fill(this.themeCardBg).strokeWidth(0)
      Path().commands($$.index === 0 ? ($$.vertical ? 'M8 8h8v8H8z' : 'M8 0h8v24H8z') :
        $$.index < 3 ? 'M8 8h8v8H8z' : 'M4.8 0h14.4v24H4.8z').fill(this.themeBg).strokeWidth(0)
      Path().commands($$.index === 1 || ($$.index === 0 && $$.vertical) ?
        'M9 4l3-2 3 2h-2v2h-2V4zm0 16h2v-2h2v2h2l-3 2z' :
        'M0.6 12l2.2-2.2v1.4H4v1.6H2.8v1.4zM23.4 12l-2.2-2.2v1.4H20v1.6h1.2v1.4z')
        .fill(this.themeText).strokeWidth(0)
      Path().commands('M9.7 10h4.6v1H9.7zm0 1.5h4.6v1H9.7zm0 1.5h4.6v1H9.7z')
        .fill(this.themeSubtext).strokeWidth(0)
    }
    .viewPort({ x: 0, y: 0, width: '24px', height: '24px' })
    .width('100%').height(42)
    .border({ width: 1, color: $$.selected ? this.themePrimary : this.themeDivider })
    .borderRadius(6).clip(true).accessibilityLevel('no')
  }

  @Builder
  private tapZonesSettings(isContinuous: boolean) {
    Text('点击区域').fontSize(15).fontColor(this.themeText).width('100%')
    Row({ space: 6 }) {
      ForEach(READER_TAP_ZONES.slice(0, 4), (label: string, index: number) => {
        Button({ type: ButtonType.Normal }) {
          Column({ space: 5 }) {
            this.tapZoneDiagram({ index, vertical: isContinuous || this.readerMode === '纵向单页',
              selected: (isContinuous ? this.viewerSettings.tapZoneWebtoon : this.viewerSettings.tapZonePager) === index })
            Text(label).fontSize(11).fontColor(this.themeText).maxLines(2).textAlign(TextAlign.Center)
          }.width('100%')
        }
        .layoutWeight(1).height(76).padding(4).borderRadius(10)
        .backgroundColor((isContinuous ? this.viewerSettings.tapZoneWebtoon : this.viewerSettings.tapZonePager) === index ?
          this.themeHighlight : Color.Transparent)
        .accessibilityText(label)
        .accessibilityDescription('点击区域示意图')
        .accessibilitySelected((isContinuous ? this.viewerSettings.tapZoneWebtoon : this.viewerSettings.tapZonePager) === index)
        .onClick(() => this.updateViewerPref(isContinuous ? 'tapZoneWebtoon' : 'tapZonePager', index))
      }, (label: string) => label)
    }.width('100%').margin({ top: 8 })
    Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) } }) {
      ForEach(READER_TAP_ZONES.slice(4), (label: string, index: number) => {
        this.readerSettingOption({
          label,
          selected: (isContinuous ? this.viewerSettings.tapZoneWebtoon : this.viewerSettings.tapZonePager) === index + 4,
          action: () => this.updateViewerPref(isContinuous ? 'tapZoneWebtoon' : 'tapZonePager', index + 4)
        })
      }, (label: string, index: number) => `${label}:${isContinuous ? this.viewerSettings.tapZoneWebtoon === index + 4 : this.viewerSettings.tapZonePager === index + 4}`)
    }.width('100%').margin({ top: 8, bottom: 14 })

    if ((isContinuous ? this.viewerSettings.tapZoneWebtoon : this.viewerSettings.tapZonePager) !== 5) {
      Text('反转点击区域').fontSize(15).fontColor(this.themeText).width('100%')
      Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) } }) {
        ForEach(READER_TAPPING_INVERT_MODES, (label: string, index: number) => {
          this.readerSettingOption({
            label,
            selected: (isContinuous ? this.viewerSettings.tapInvertWebtoon : this.viewerSettings.tapInvertPager) === index,
            action: () => this.updateViewerPref(isContinuous ? 'tapInvertWebtoon' : 'tapInvertPager', index)
          })
        }, (label: string, index: number) => `${label}:${isContinuous ? this.viewerSettings.tapInvertWebtoon === index : this.viewerSettings.tapInvertPager === index}`)
      }.width('100%').margin({ top: 8, bottom: 14 })
    }
  }

  @Builder
  private readingModeSettings() {
    Column() {
      Row() {
        Text('本漫画设置').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.themeText).layoutWeight(1)
        Button('重置本漫画覆盖', { type: ButtonType.Normal })
          .fontSize(13).fontColor(readableThemeAccent(this.themePrimary, this.themeCardBg, this.themeText))
          .backgroundColor(Color.Transparent).height(40)
          .enabled(!this.loading && !this.savingSettings && (this.mangaLayout || this.orientation !== 0))
          .onClick(async () => {
            if (this.mangaLayout) await this.saveMangaLayout();
            if (this.readerOpen && !this.mangaLayout) await this.setOrientation(0);
          })
      }.width('100%').margin({ bottom: 4 })
      Text('阅读模式').fontSize(15).fontColor(this.themeText).width('100%')
      Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) } }) {
        ForEach(this.readingModeOptions(this.mangaLayout, this.readerMode, this.rtl), (option: ReaderSettingOption) => {
          this.readerSettingOption(option)
        }, (option: ReaderSettingOption) => `${option.label}:${option.selected}`)
      }.width('100%')
      .margin({ top: 8, bottom: 14 })

      if (this.readerMode === '双页') {
        Row() {
          Text('从右向左阅读').fontSize(15).fontColor(this.themeText).layoutWeight(1)
            .enabled(!this.loading && !this.savingSettings)
            .onClick(() => this.saveMangaLayout({ mode: '双页', rtl: !this.rtl }))
          Toggle({ type: ToggleType.Switch, isOn: this.rtl })
            .selectedColor(this.themePrimary)
            .accessibilityText('从右向左阅读')
            .enabled(!this.loading && !this.savingSettings)
            .onChange((value: boolean) => {
              if (value !== this.rtl) this.saveMangaLayout({ mode: '双页', rtl: value });
            })
        }
        .width('100%')
        .margin({ bottom: 14 })
      }

      Text('屏幕方向').fontSize(15).fontColor(this.themeText).width('100%')
      Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) } }) {
        ForEach(this.orientationOptions(this.orientation), (option: ReaderSettingOption) => {
          this.readerSettingOption(option)
        }, (option: ReaderSettingOption) => `${option.label}:${option.selected}`)
      }.width('100%')
      .margin({ top: 8, bottom: 16 })
    }.width('100%').padding(14).borderRadius(16).backgroundColor(this.themeCardBg).margin({ bottom: 12 })
    Column() {
      if (isContinuousReaderMode(this.readerMode)) {
        Text('条漫阅读器').fontSize(14).fontColor(this.themePrimary).width('100%').margin({ bottom: 8 })
        this.tapZonesSettings(true)

        Row({ space: 8 }) {
          Text('侧边留白').fontSize(15).fontColor(this.themeText).layoutWeight(1)
          Text(`${this.webtoonSidePaddingPreview >= 0 ? this.webtoonSidePaddingPreview : this.webtoonSidePadding}%`)
            .fontSize(14).fontColor(this.themeText).padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(12).backgroundColor(this.themeCardBg)
        }.width('100%')
        Slider({ value: this.webtoonSidePadding, min: 0, max: 25, step: 1 })
          .width('100%')
          .accessibilityText('侧边留白')
          .onChange((value: number, mode: SliderChangeMode) => {
            if (mode === SliderChangeMode.Moving) this.webtoonSidePaddingPreview = Math.round(value);
            if (mode !== SliderChangeMode.End && mode !== SliderChangeMode.Click) return;
            this.webtoonSidePaddingPreview = -1;
            const context = this.getUIContext().getHostContext();
            if (!context) return;
            this.webtoonSidePadding = Math.round(value);
            saveWebtoonSidePadding(context, this.webtoonSidePadding).catch(() => { this.settingsError = '侧边留白'; });
          })
          .onTouch((event: TouchEvent) => {
            if (event.type === TouchType.Cancel) this.webtoonSidePaddingPreview = -1;
          })

        this.readerSwitchRow({ label: '裁剪边缘', selected: this.continuousCrop, enabled: !this.loading && !this.savingSettings,
          onToggle: (enabled: boolean) => { this.setCropBorders(enabled); } })
        this.readerSwitchRow({ label: '双页拆分宽图', selected: this.viewerSettings.dualPageSplitWebtoon, enabled: !this.loading,
          onToggle: (enabled: boolean) => { this.updateViewerPref('dualPageSplitWebtoon', enabled); } })
        if (this.viewerSettings.dualPageSplitWebtoon) {
          this.readerSwitchRow({ label: '反转双页拆分', selected: this.viewerSettings.dualPageInvertWebtoon, enabled: !this.loading,
            onToggle: (enabled: boolean) => { this.updateViewerPref('dualPageInvertWebtoon', enabled); } })
        }
        this.readerSwitchRow({ label: '双击缩放', selected: this.webtoonDoubleTapZoom, enabled: !this.loading,
          onToggle: (enabled: boolean) => {
            this.webtoonDoubleTapZoom = enabled;
            updatesPreferences.setCustomPreference('webtoonDoubleTapZoom', enabled);
          } })
        this.readerSwitchRow({ label: '禁止缩小页面', selected: this.viewerSettings.webtoonDisableZoomOut, enabled: !this.loading,
          onToggle: (enabled: boolean) => { this.updateViewerPref('webtoonDisableZoomOut', enabled); } })
      } else {
        Text('单页式阅读器').fontSize(14).fontColor(this.themePrimary).width('100%').margin({ bottom: 8 })
        this.tapZonesSettings(false)

        Text('图像缩放类型').fontSize(15).fontColor(this.themeText).width('100%')
        Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) } }) {
          ForEach(READER_IMAGE_SCALE_TYPES, (label: string) => {
            this.readerSettingOption({
              label,
              selected: this.imageScaleType === label,
              action: () => {
                this.imageScaleType = label;
                updatesPreferences.setCustomPreference('imageScaleType', label);
              }
            })
          }, (label: string) => `${label}:${this.imageScaleType === label}`)
        }.width('100%').margin({ top: 8, bottom: 14 })

        Text('缩放起始位置').fontSize(15).fontColor(this.themeText).width('100%')
        Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) } }) {
          ForEach(READER_ZOOM_STARTS, (label: string) => {
            this.readerSettingOption({
              label,
              selected: this.zoomStart === label,
              action: () => {
                this.zoomStart = label;
                updatesPreferences.setCustomPreference('zoomStart', label);
              }
            })
          }, (label: string) => `${label}:${this.zoomStart === label}`)
        }.width('100%').margin({ top: 8, bottom: 14 })

        this.readerSwitchRow({ label: '裁剪边缘', selected: this.pagedCrop, enabled: !this.loading && !this.savingSettings,
          onToggle: (enabled: boolean) => { this.setCropBorders(enabled); } })
        this.readerSwitchRow({ label: '横屏时放大宽图', selected: this.viewerSettings.landscapeZoom, enabled: !this.loading,
          onToggle: (enabled: boolean) => { this.updateViewerPref('landscapeZoom', enabled); } })
        this.readerSwitchRow({ label: '翻页前自动平移', selected: this.viewerSettings.navigateToPan, enabled: !this.loading,
          onToggle: (enabled: boolean) => { this.updateViewerPref('navigateToPan', enabled); } })
        this.readerSwitchRow({ label: '双页拆分宽图', selected: this.dualPageSplitPaged, enabled: !this.loading,
          onToggle: (enabled: boolean) => {
            this.dualPageSplitPaged = enabled;
            updatesPreferences.setCustomPreference('dualPageSplitPaged', enabled);
          } })
        if (this.dualPageSplitPaged) {
          this.readerSwitchRow({ label: '反转双页拆分', selected: this.viewerSettings.dualPageInvertPaged, enabled: !this.loading,
            onToggle: (enabled: boolean) => { this.updateViewerPref('dualPageInvertPaged', enabled); } })
        }
        this.readerSwitchRow({ label: '自动旋转跨页宽图', selected: this.viewerSettings.dualPageRotateToFit, enabled: !this.loading,
          onToggle: (enabled: boolean) => { this.updateViewerPref('dualPageRotateToFit', enabled); } })
        if (this.viewerSettings.dualPageRotateToFit) {
          this.readerSwitchRow({ label: '反向旋转跨页宽图', selected: this.viewerSettings.dualPageRotateToFitInvert, enabled: !this.loading,
            onToggle: (enabled: boolean) => { this.updateViewerPref('dualPageRotateToFitInvert', enabled); } })
        }
      }
    }.width('100%').padding(14).borderRadius(16).backgroundColor(this.themeCardBg)
  }

  private async loadReaderLongTap(): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context) return;
    const mangaId = this.mangaId;
    const request = this.settingsRequest;
    this.longTapReady = false;
    this.longTapReadFailed = false;
    try {
      const enabled = await readReaderLongTap(context);
      if (!this.isCurrentSettings(mangaId, request)) return;
      this.readerLongTap = enabled;
      this.longTapReady = true;
    } catch (_) {
      if (this.isCurrentSettings(mangaId, request)) this.longTapReadFailed = true;
    }
  }

  private changeReaderLongTap(enabled: boolean): void {
    const context = this.getUIContext().getHostContext();
    if (!context || !this.longTapReady || this.longTapBusy || enabled === this.readerLongTap) return;
    this.longTapBusy = true;
    saveReaderLongTap(context, enabled).then(() => {
      this.readerLongTap = enabled;
    }).catch(() => {
      this.getUIContext().getPromptAction().showToast({ message: '无法保存长按设置' });
    }).finally(() => { this.longTapBusy = false; });
  }

  @State private cutoutBusy: boolean = false;

  private async changeDrawUnderCutout(enabled: boolean): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || this.cutoutBusy || this.fullscreenBusy || !this.readerFullscreen ||
      !this.hasCutout || this.drawUnderCutout === enabled) return;
    const mangaId = this.mangaId;
    const request = this.settingsRequest;
    this.cutoutBusy = true;
    if (this.settingsError === '使用刘海区域') this.settingsError = '';
    try {
      await saveDrawUnderCutout(context, enabled);
      if (this.isCurrentSettings(mangaId, request)) this.drawUnderCutout = enabled;
    } catch (_) {
      if (this.isCurrentSettings(mangaId, request)) this.settingsError = '使用刘海区域';
    } finally {
      this.cutoutBusy = false;
    }
  }

  @State private pageTransitions: boolean = true;
  @State private pageTransitionsBusy: boolean = false;

  @State private pageTransitionsReady: boolean = false;
  @State private pageTransitionsReadFailed: boolean = false;

  private async loadPageTransitions(): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context) return;
    const mangaId = this.mangaId;
    const request = this.settingsRequest;
    this.pageTransitionsReady = false;
    this.pageTransitionsReadFailed = false;
    try {
      const enabled = await readPageTransitions(context);
      if (!this.isCurrentSettings(mangaId, request)) return;
      this.pageTransitions = enabled;
      this.pageTransitionsReady = true;
    } catch (_) {
      if (this.isCurrentSettings(mangaId, request)) this.pageTransitionsReadFailed = true;
    }
  }

  private async changePageTransitions(enabled: boolean): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || !this.pageTransitionsReady || this.pageTransitionsBusy || this.pageTransitions === enabled) return;
    const mangaId = this.mangaId;
    const request = this.settingsRequest;
    this.pageTransitionsBusy = true;
    if (this.settingsError === '翻页动画') this.settingsError = '';
    try {
      await savePageTransitions(context, enabled);
      if (this.isCurrentSettings(mangaId, request)) this.pageTransitions = enabled;
    } catch (_) {
      if (this.isCurrentSettings(mangaId, request)) this.settingsError = '翻页动画';
    } finally {
      this.pageTransitionsBusy = false;
    }
  }

  @State private chapterTransitionReady: boolean = false;
  @State private chapterTransitionBusy: boolean = false;
  @State private chapterTransitionError: string = '';

  private async loadChapterTransition(): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context) return;
    const mangaId = this.mangaId;
    const request = this.settingsRequest;
    this.chapterTransitionReady = false;
    this.chapterTransitionError = '';
    try {
      const enabled = await readChapterTransition(context);
      if (!this.isCurrentSettings(mangaId, request)) return;
      this.showChapterTransition = enabled;
      this.chapterTransitionReady = true;
    } catch (_) {
      if (this.isCurrentSettings(mangaId, request)) this.chapterTransitionError = '无法读取章节过渡设置';
    }
  }

  private async changeChapterTransition(enabled: boolean): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || !this.chapterTransitionReady || this.chapterTransitionBusy ||
      this.showChapterTransition === enabled) return;
    const mangaId = this.mangaId;
    const request = this.settingsRequest;
    this.chapterTransitionBusy = true;
    this.chapterTransitionError = '';
    try {
      await saveChapterTransition(context, enabled);
      if (this.isCurrentSettings(mangaId, request)) this.showChapterTransition = enabled;
    } catch (_) {
      if (this.isCurrentSettings(mangaId, request)) this.chapterTransitionError = '无法保存章节过渡设置';
    } finally {
      this.chapterTransitionBusy = false;
    }
  }

  private async loadVerticalNavigator(): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context) return;
    const mangaId = this.mangaId;
    const request = this.settingsRequest;
    this.verticalNavigatorReady = false;
    this.verticalNavigatorReadFailed = false;
    try {
      const settings = await readReaderVerticalNavigator(context);
      if (!this.isCurrentSettings(mangaId, request)) return;
      this.verticalNavigator = settings;
      this.verticalNavigatorReady = true;
    } catch (_) {
      if (this.isCurrentSettings(mangaId, request)) this.verticalNavigatorReadFailed = true;
    }
  }

  private async updateVerticalNavigator(settings: ReaderVerticalNavigatorSettings): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || !this.verticalNavigatorReady || this.verticalNavigatorBusy) return;
    this.verticalNavigatorBusy = true;
    await saveReaderVerticalNavigator(context, settings).then(() => {
      this.verticalNavigator = settings;
    }).catch(() => { this.settingsError = '纵向章节导航'; }).finally(() => {
      this.verticalNavigatorBusy = false;
    });
  }

  private usesVerticalNavigator(): boolean {
    return this.verticalNavigator.modes.includes(readerModeLabel(this.readerMode, this.rtl));
  }

  private async loadKeepScreenOn(): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context) return;
    const mangaId = this.mangaId;
    const request = this.settingsRequest;
    this.keepScreenReady = false;
    this.keepScreenReadFailed = false;
    try {
      const enabled = await readKeepScreenOn(context);
      if (!this.isCurrentSettings(mangaId, request)) return;
      if (enabled) await this.applyKeepScreenOn(true, request);
      if (!this.isCurrentSettings(mangaId, request)) return;
      this.keepScreenOn = enabled;
      this.keepScreenReady = true;
    } catch (_) {
      if (this.isCurrentSettings(mangaId, request)) this.keepScreenReadFailed = true;
    }
  }

  private async applyKeepScreenOn(enabled: boolean, request: number): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context) return;
    try {
      const readerWindow = this.keptAwakeWindow ?? await window.getLastWindow(context);
      if (!this.readerOpen || this.settingsRequest !== request) return;
      this.keptAwakeWindow = readerWindow;
      await readerWindow.setWindowKeepScreenOn(enabled);
    } catch (error) {
      throw error instanceof Error ? error : new Error('无法设置屏幕常亮');
    }
  }

  private async changeKeepScreenOn(enabled: boolean): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || !this.keepScreenReady || this.keepScreenBusy || this.keepScreenOn === enabled) return;
    const request = this.settingsRequest;
    this.keepScreenBusy = true;
    try {
      await saveKeepScreenOn(context, enabled);
      if (!this.readerOpen || this.settingsRequest !== request) return;
      this.keepScreenOn = enabled;
      await this.applyKeepScreenOn(enabled, request);
    } catch (_) {
      if (this.readerOpen && this.settingsRequest === request) this.settingsError = '保持屏幕常亮';
    } finally {
      this.keepScreenBusy = false;
    }
  }

  private updateCutout(area: window.AvoidArea): void {
    const ui = this.getUIContext();
    const left = ui.px2vp(area.leftRect.width);
    const right = ui.px2vp(area.rightRect.width);
    const top = ui.px2vp(area.topRect.height);
    const bottom = ui.px2vp(area.bottomRect.height);
    this.cutoutInsets = { left, right, top, bottom };
    this.hasCutout = left + right + top + bottom > 0;
  }

  private hud(): ReaderHudColors {
    const cinema = this.cinemaHud ? resolveThemeTokens('dark', true, this.themeAmoled, this.themePreset) : undefined;
    const dark = cinema?.isDark ?? this.themeDark;
    const accent = cinema?.primary ?? this.themePrimary;
    const activePill = cinema?.highlightBg ?? this.themeHighlight;
    const text = cinema?.textPrimary ?? this.themeText;
    return {
      dark,
      scrim: cinema?.background ?? this.themeBg,
      surface: this.readerTint(cinema?.navBg ?? this.themeNavBg, dark && this.themeAmoled ? 'F5' : 'EB'),
      border: cinema?.divider ?? this.themeDivider,
      accent,
      trackRest: this.readerTint(accent, dark ? '3D' : '33'),
      text,
      subtext: cinema?.textSecondary ?? this.themeSubtext,
      activePill,
      activeIcon: readableThemeAccent(accent, activePill, text)
    };
  }

  private readerTint(color: string, alpha: string): string {
    return '#' + alpha + color.substring(1);
  }

  private readerTopBarColor(): string {
    if (this.webAddress) return this.themeBg;
    if (this.settingsOpen) {
      if (this.settingsTab === 2) return this.readerBackground;
      return this.readerBackground === '#FFFFFF' ? '#7F7F7F' : '#101012';
    }
    if (this.chapterDrawerOpen || this.pageActionIndex >= 0) {
      if (this.centerSettingsSheet) return this.readerBackground;
      return this.themeDark ? this.themeBg : '#18181D';
    }
    return this.controlsVisible ? this.hud().scrim : this.readerBackground;
  }

  private showsBottomSheet(): boolean {
    return !this.centerSettingsSheet && (this.settingsOpen || this.chapterDrawerOpen || this.pageActionIndex >= 0);
  }

  private readerBottomBarColor(): string {
    if (this.webAddress || this.showsBottomSheet()) return this.themeBg;
    if (this.settingsOpen || this.chapterDrawerOpen || this.pageActionIndex >= 0) return this.readerBackground;
    return this.controlsVisible ? this.hud().scrim : this.readerBackground;
  }

  private readerHudVisible(): boolean {
    return this.controlsVisible && !this.settingsOpen && this.pageActionIndex < 0 && !this.webAddress;
  }

  private rememberHudInsets(): void {
    if (!this.readerFullscreen || this.topInset > 0) this.hudTopInset = this.topInset;
    if (!this.readerFullscreen || this.bottomInset > 0) this.hudBottomInset = this.bottomInset;
  }

  private syncReaderBarColors(): void {
    if (!this.readerOpen) return;
    if ((this.readerFullscreen || this.controlsVisible) && !this.settingsOpen && !this.chapterDrawerOpen &&
      this.pageActionIndex < 0 && !this.webAddress) {
      setSystemBarOverride(this.readerBackground, this.readerBackground, true);
    } else {
      setSystemBarOverride(this.readerTopBarColor(), this.readerBottomBarColor(),
        this.settingsOpen && !this.centerSettingsSheet && !this.webAddress);
    }
  }

  private async changeCinemaHud(enabled: boolean): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context) return;
    try {
      await saveReaderCinemaHud(context, enabled);
      if (this.readerOpen) this.cinemaHud = enabled;
    } catch (_) {
      this.settingsError = 'HUD 配色策略';
    }
  }

  private updateReaderBars(): void {
    this.updateVolumeKeys();
    this.syncReaderBarColors();
    const readerWindow = this.barsWindow;
    if (!readerWindow || !this.readerOpen) return;
    this.barsWork = this.barsWork.then(async () => {
      if (this.barsWindow !== readerWindow || !this.readerOpen) return;
      const show = !this.readerFullscreen || this.controlsVisible || this.settingsOpen || this.chapterDrawerOpen ||
        this.pageActionIndex >= 0 || !!this.webAddress;
      if (this.appliedReaderBars === show) return;
      await this.setReaderSystemBars(readerWindow, show, true);
      this.appliedReaderBars = show;
    }).catch(() => {});
  }

  private async setReaderSystemBars(readerWindow: window.Window, show: boolean, animated: boolean = false): Promise<void> {
    try {
      await Promise.all([
        readerWindow.setSpecificSystemBarEnabled('status', show, animated),
        readerWindow.setSpecificSystemBarEnabled('navigationIndicator', show, animated).catch(() => {})
      ]);
    } catch (error) {
      throw error instanceof Error ? error : new Error('无法切换阅读器系统栏');
    }
  }

  private async changeReaderFullscreen(enabled: boolean): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || this.fullscreenBusy || this.readerFullscreen === enabled) return;
    this.fullscreenBusy = true;
    try {
      await saveReaderFullscreen(context, enabled);
      if (this.readerOpen) this.readerFullscreen = enabled;
    } catch (_) {
      this.settingsError = '全屏';
    } finally {
      this.fullscreenBusy = false;
    }
  }

  @State private readerTheme: number = 1;
  @State private readerThemeReady: boolean = false;
  @State private readerThemeBusy: boolean = false;
  @State private readerThemeError: string = '';

  private applyReaderBackground(theme: number, dark: boolean): void {
    this.readerTheme = theme;
    this.readerBackground = theme === 0 || (theme === 3 && !dark) ? '#FFFFFF' :
      theme === 2 || theme === 3 ? '#202125' : '#000000';
    this.syncReaderBarColors();
  }

  private async loadReaderBackground(): Promise<void> {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (!context) return;
    const mangaId = this.mangaId;
    const request = this.settingsRequest;
    this.readerThemeReady = false;
    this.readerThemeError = '';
    try {
      const theme = await readReaderTheme(context);
      if (!this.isCurrentSettings(mangaId, request)) return;
      this.applyReaderBackground(theme, context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
      this.readerThemeReady = true;
    } catch (_) {
      if (this.isCurrentSettings(mangaId, request)) this.readerThemeError = '无法读取背景颜色';
    }
  }

  private async changeReaderBackground(theme: number): Promise<void> {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (!context || !this.readerThemeReady || this.readerThemeBusy || this.readerTheme === theme) return;
    const mangaId = this.mangaId;
    const request = this.settingsRequest;
    this.readerThemeBusy = true;
    this.readerThemeError = '';
    try {
      await saveReaderTheme(context, theme);
      if (this.isCurrentSettings(mangaId, request)) {
        this.applyReaderBackground(theme, context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
      }
    } catch (_) {
      if (this.isCurrentSettings(mangaId, request)) this.readerThemeError = '无法保存背景颜色';
    } finally {
      this.readerThemeBusy = false;
    }
  }

  private async loadPageNumber(): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context) return;
    const mangaId = this.mangaId;
    const request = this.settingsRequest;
    this.pageNumberReady = false;
    this.pageNumberReadFailed = false;
    try {
      const visible = await readShowPageNumber(context);
      if (!this.isCurrentSettings(mangaId, request)) return;
      this.showPageNumber = visible;
      this.pageNumberReady = true;
    } catch (_) {
      if (this.isCurrentSettings(mangaId, request)) this.pageNumberReadFailed = true;
    }
  }

  private async changePageNumber(enabled: boolean): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || !this.pageNumberReady || this.pageNumberBusy || this.showPageNumber === enabled) return;
    const mangaId = this.mangaId;
    const request = this.settingsRequest;
    this.pageNumberBusy = true;
    if (this.settingsError === '显示页码') this.settingsError = '';
    this.showPageNumber = enabled;
    try {
      await saveShowPageNumber(context, enabled);
    } catch (_) {
      if (this.isCurrentSettings(mangaId, request)) {
        this.showPageNumber = !enabled;
        this.settingsError = '显示页码';
      }
    } finally {
      this.pageNumberBusy = false;
    }
  }

  @Builder
  private generalReaderSettings() {
    Column() {
      Text('显示与外观').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.themeText)
        .width('100%').margin({ bottom: 12 })
      Text('背景颜色').fontSize(15).fontColor(this.themeText).width('100%')
      Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) } }) {
        ForEach(['黑色', '灰色', '白色', '自动'], (label: string, index: number) => {
          this.readerSettingOption({
            label,
            selected: this.readerThemeReady && this.readerTheme === [1, 2, 0, 3][index],
            action: () => { this.changeReaderBackground([1, 2, 0, 3][index]); }
          })
        }, (label: string, index: number) => `${label}:${this.readerThemeReady && this.readerTheme === [1, 2, 0, 3][index]}`)
      }.width('100%')
        .enabled(this.readerThemeReady && !this.readerThemeBusy).margin({ top: 8, bottom: 12 })
      if (this.readerThemeError) {
        Row({ space: 12 }) {
          Text(this.readerThemeError).fontSize(13).fontColor(this.themeError).layoutWeight(1)
          if (!this.readerThemeReady) {
            Button('重试').onClick(() => { this.loadReaderBackground(); })
          }
        }.width('100%').margin({ bottom: 8 })
      }
      if (this.pageNumberReadFailed) {
        Row({ space: 12 }) {
          Text('无法读取页码设置').fontSize(13).fontColor(this.themeError).layoutWeight(1)
          Button('重试').onClick(() => { this.loadPageNumber(); })
        }.width('100%').margin({ bottom: 8 })
      }
      Row() {
        Text('显示页码').fontSize(15).fontColor(this.themeText).layoutWeight(1).enabled(this.pageNumberReady && !this.pageNumberBusy)
          .onClick(() => { this.changePageNumber(!this.showPageNumber); })
        Toggle({ type: ToggleType.Switch, isOn: this.showPageNumber })
          .selectedColor(this.themePrimary)
          .enabled(this.pageNumberReady && !this.pageNumberBusy).accessibilityText('显示页码')
          .onChange((enabled: boolean) => { this.changePageNumber(enabled); })
      }.width('100%').margin({ bottom: 12 })
      Text('纵向章节导航').fontSize(15).fontColor(this.themeText).width('100%')
      if (this.verticalNavigatorReadFailed) {
        Row({ space: 12 }) {
          Text('无法读取纵向章节导航').fontSize(13).fontColor(this.themeError).layoutWeight(1)
          Button('重试').onClick(() => { this.loadVerticalNavigator(); })
        }.width('100%')
      }
      Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) } }) {
        ForEach(READER_MODE_CHOICES, (choice: ReaderModeChoice) => {
          this.readerSettingOption({
            label: choice.label,
            selected: this.verticalNavigator.modes.includes(choice.label),
            action: () => {
              const modes = this.verticalNavigator.modes;
              this.updateVerticalNavigator({
                modes: modes.includes(choice.label) ? modes.filter((label: string) => label !== choice.label) :
                  [...modes, choice.label],
                onLeft: this.verticalNavigator.onLeft,
                height: this.verticalNavigator.height
              });
            }
          })
        }, (choice: ReaderModeChoice) => choice.label + this.verticalNavigator.modes.includes(choice.label))
      }.width('100%').margin({ top: 8, bottom: 12 })
        .enabled(this.verticalNavigatorReady && !this.verticalNavigatorBusy)
      if (this.verticalNavigatorReady && this.verticalNavigator.modes.length > 0) {
        Row() {
          Text('纵向章节导航靠左').fontSize(15).fontColor(this.themeText).layoutWeight(1)
            .enabled(!this.verticalNavigatorBusy)
            .onClick(() => this.updateVerticalNavigator({
              modes: this.verticalNavigator.modes, onLeft: !this.verticalNavigator.onLeft, height: this.verticalNavigator.height
            }))
          Toggle({ type: ToggleType.Switch, isOn: this.verticalNavigator.onLeft })
            .selectedColor(this.themePrimary)
            .accessibilityText('纵向章节导航靠左')
            .enabled(!this.verticalNavigatorBusy)
            .onChange((value: boolean) => this.updateVerticalNavigator({
              modes: this.verticalNavigator.modes, onLeft: value, height: this.verticalNavigator.height
            }))
        }.width('100%')
        Row({ space: 8 }) {
          Text('纵向章节导航高度').fontSize(15).fontColor(this.themeText).layoutWeight(1)
          Text(`${this.verticalNavigatorHeightPreview || this.verticalNavigator.height}%`)
            .fontSize(14).fontColor(this.themeText).padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(12).backgroundColor(this.themeCardBg)
        }.width('100%')
        Slider({ value: this.verticalNavigatorHeightPreview || this.verticalNavigator.height, min: 65, max: 100, step: 5 })
          .width('100%')
          .accessibilityText('纵向章节导航高度')
          .enabled(!this.verticalNavigatorBusy)
          .onChange((value: number, mode: SliderChangeMode) => {
            if (this.verticalNavigatorBusy) return;
            if (mode === SliderChangeMode.Moving) this.verticalNavigatorHeightPreview = Math.round(value);
            if (mode !== SliderChangeMode.End && mode !== SliderChangeMode.Click) return;
            this.verticalNavigatorHeightPreview = Math.round(value);
            this.updateVerticalNavigator({
              modes: this.verticalNavigator.modes, onLeft: this.verticalNavigator.onLeft, height: value
            }).finally(() => { this.verticalNavigatorHeightPreview = 0; });
          })
          .onTouch((event: TouchEvent) => {
            if (event.type === TouchType.Cancel && !this.verticalNavigatorBusy) this.verticalNavigatorHeightPreview = 0;
          })
      }

      Row() {
        Text('全屏').fontSize(15).fontColor(this.themeText).layoutWeight(1)
          .enabled(!this.fullscreenBusy)
          .onClick(() => this.changeReaderFullscreen(!this.readerFullscreen))
        Toggle({ type: ToggleType.Switch, isOn: this.readerFullscreen })
          .selectedColor(this.themePrimary)
          .accessibilityText('全屏').enabled(!this.fullscreenBusy)
          .onChange((enabled: boolean) => this.changeReaderFullscreen(enabled))
      }.width('100%').margin({ bottom: 12 })

      if (this.readerFullscreen && this.hasCutout) {
        Row() {
          Text('使用刘海区域').fontSize(15).fontColor(this.themeText).layoutWeight(1)
            .enabled(!this.cutoutBusy && !this.fullscreenBusy)
            .onClick(() => this.changeDrawUnderCutout(!this.drawUnderCutout))
          Toggle({ type: ToggleType.Switch, isOn: this.drawUnderCutout })
            .selectedColor(this.themePrimary)
            .accessibilityText('使用刘海区域').enabled(!this.cutoutBusy && !this.fullscreenBusy)
            .onChange((enabled: boolean) => this.changeDrawUnderCutout(enabled))
        }.width('100%').margin({ bottom: 12 })
      }

      if (this.keepScreenReadFailed) {
        Row({ space: 12 }) {
          Text('无法载入屏幕常亮设置').fontSize(13).fontColor(this.themeError).layoutWeight(1)
          Button('重试').onClick(() => { this.loadKeepScreenOn(); })
        }.width('100%')
      }
      Row() {
        Text('保持屏幕常亮').fontSize(15).fontColor(this.themeText).layoutWeight(1)
          .enabled(this.keepScreenReady && !this.keepScreenBusy)
          .onClick(() => this.changeKeepScreenOn(!this.keepScreenOn))
        Toggle({ type: ToggleType.Switch, isOn: this.keepScreenOn })
          .selectedColor(this.themePrimary)
          .accessibilityText('保持屏幕常亮')
          .enabled(this.keepScreenReady && !this.keepScreenBusy)
          .onChange((enabled: boolean) => this.changeKeepScreenOn(enabled))
      }.width('100%').margin({ bottom: 12 })
      Text('HUD 配色策略').fontSize(15).fontColor(this.themeText).width('100%')
      Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) } }) {
        ForEach(['跟随主题', '影院暗色 HUD'], (label: string, index: number) => {
          this.readerSettingOption({ label, selected: this.cinemaHud === (index === 1),
            action: () => { this.changeCinemaHud(index === 1); } })
        }, (label: string, index: number) => `${label}:${this.cinemaHud === (index === 1)}`)
      }.width('100%').margin({ top: 8 })
    }.width('100%').padding(14).borderRadius(16).backgroundColor(this.themeCardBg).margin({ bottom: 12 })

    Column() {
      Text('交互、隐私与护眼').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.themeText)
        .width('100%').margin({ bottom: 8 })
      if (this.longTapReadFailed) {
        Row({ space: 12 }) {
          Text('无法读取长按菜单设置').fontSize(13).fontColor(this.themeError).layoutWeight(1)
          Button('重试').onClick(() => { this.loadReaderLongTap(); })
        }.width('100%')
      }
      Row() {
        Text('长按图片打开操作菜单').fontSize(15).fontColor(this.themeText).layoutWeight(1)
          .enabled(this.longTapReady && !this.longTapBusy)
          .onClick(() => this.changeReaderLongTap(!this.readerLongTap))
        Toggle({ type: ToggleType.Switch, isOn: this.readerLongTap })
          .selectedColor(this.themePrimary)
          .accessibilityText('长按图片打开操作菜单')
          .enabled(this.longTapReady && !this.longTapBusy)
          .onChange((enabled: boolean) => this.changeReaderLongTap(enabled))
      }.width('100%').padding({ top: 8, bottom: 8 })

      if (this.chapterTransitionError) {
        Row({ space: 12 }) {
          Text(this.chapterTransitionError).fontSize(13).fontColor(this.themeError).layoutWeight(1)
          if (!this.chapterTransitionReady) {
            Button('重试').onClick(() => { this.loadChapterTransition(); })
          }
        }.width('100%')
      }
      Row() {
        Text('始终显示章节过渡').fontSize(15).fontColor(this.themeText).layoutWeight(1)
          .enabled(this.chapterTransitionReady && !this.chapterTransitionBusy)
          .onClick(() => this.changeChapterTransition(!this.showChapterTransition))
        Toggle({ type: ToggleType.Switch, isOn: this.showChapterTransition })
          .selectedColor(this.themePrimary)
          .accessibilityText('始终显示章节过渡')
          .enabled(this.chapterTransitionReady && !this.chapterTransitionBusy)
          .onChange((enabled: boolean) => this.changeChapterTransition(enabled))
      }.width('100%').margin({ bottom: 12 })

      if (this.pageTransitionsReadFailed) {
        Row({ space: 12 }) {
          Text('无法读取翻页动画设置').fontSize(13).fontColor(this.themeError).layoutWeight(1)
          Button('重试').onClick(() => { this.loadPageTransitions(); })
        }.width('100%')
      }
      Row({ space: 16 }) {
        Text('翻页动画').fontSize(15).fontColor(this.themeText).layoutWeight(1)
          .enabled(this.pageTransitionsReady && !this.pageTransitionsBusy)
          .onClick(() => { this.changePageTransitions(!this.pageTransitions); })
        Toggle({ type: ToggleType.Switch, isOn: this.pageTransitions })
          .selectedColor(this.themePrimary)
          .enabled(this.pageTransitionsReady && !this.pageTransitionsBusy).accessibilityText('翻页动画')
          .onChange((enabled: boolean) => { this.changePageTransitions(enabled); })
      }.width('100%').margin({ bottom: 12 })

      ReaderFlashOptions({ onSettingsChange: (settings: ReaderFlashSettings) => { this.updateReaderFlash(settings); } })

      this.readerSwitchRow({ label: '自动隐藏控制栏（全局）', selected: this.autoHideControls,
        enabled: !this.loading && !this.savingSettings, onToggle: (value: boolean) => { this.saveAutoHideControls(value); } })

      Row({ space: 8 }) {
        Button(this.privateReading ? '无痕阅读已开启' : '开启无痕阅读', { type: ButtonType.Capsule })
          .layoutWeight(1).constraintSize({ minHeight: 40 }).padding({ left: 6, right: 6 })
          .fontSize(13).fontColor(readableThemeAccent(this.themePrimary, this.themePrimaryContainer, this.themeText))
          .backgroundColor(this.themePrimaryContainer).enabled(!this.privateReading)
          .onClick(() => this.enablePrivateReading())
        if (this.restored && this.pages.length > 0 && this.mangaId.indexOf(':') > 0) {
          Button(this.refreshingImages ? '刷新中…' : '刷新本章图片地址', { type: ButtonType.Capsule })
            .layoutWeight(1).constraintSize({ minHeight: 40 }).padding({ left: 6, right: 6 })
            .fontSize(13).fontColor(readableThemeAccent(this.themePrimary, this.themePrimaryContainer, this.themeText))
            .backgroundColor(this.themePrimaryContainer).enabled(!this.refreshingImages)
            .onClick(() => { this.refreshChapterImages(this.currentPage); })
        }
      }.width('100%').margin({ top: 12, bottom: 8 })
      Text('开启无痕后，本次阅读的历史、进度和已读状态不再保存，退出阅读器后结束。')
        .fontSize(12).fontColor(this.themeSubtext).width('100%')
      if (this.restored && this.pages.length > 0 && this.mangaId.indexOf(':') > 0 && this.refreshImagesError.length > 0) {
        Text(`刷新失败：${this.refreshImagesError}`).fontSize(13).fontColor(this.themeError).width('100%').margin({ top: 8 })
      }
    }.width('100%').padding(14).borderRadius(16).backgroundColor(this.themeCardBg)
  }

  @Builder
  private readerSettingsFeedback() {
    if (this.settingsError.length > 0) {
      Text(`保存阅读设置失败（${this.settingsError}）`)
        .fontSize(13).fontColor(this.themeError).width('100%')
        .wordBreak(WordBreak.BREAK_WORD).margin({ bottom: 8 })
    }
  }

  @Builder
  private readerSheetHandle(close: () => void) {
    Row() {
      Row().width(36).height(4).borderRadius(2).backgroundColor(this.themeSubtext).opacity(0.32)
    }
    .height(READER_SHEET_HANDLE_HEIGHT).width('100%').justifyContent(FlexAlign.Center)
    .accessibilityLevel('no')
    .gesture(PanGesture({ direction: PanDirection.Down, distance: 5 })
      .onActionUpdate((event: GestureEvent) => { this.sheetDrag = Math.max(0, event.offsetY); })
      .onActionEnd((event: GestureEvent) => {
        if (event.offsetY > 48) close();
        this.getUIContext().animateTo(SHEET_RESIZE_MOTION, () => { this.sheetDrag = 0; });
      })
      .onActionCancel(() => {
        this.getUIContext().animateTo(SHEET_RESIZE_MOTION, () => { this.sheetDrag = 0; });
      }))
  }

  private changeSettingsTab(index: number): void {
    if (index === this.settingsTab) return;
    this.cancelReaderFilterDrag();
    this.cancelBrightnessDrag();
    this.settingsScroller.scrollTo({ xOffset: 0, yOffset: 0 });
    this.getUIContext().animateTo(SHEET_RESIZE_MOTION, () => { this.settingsTab = index; });
  }

  private settingsScrollHeight(): number {
    const headerHeight = READER_SETTINGS_TAB_HEIGHT + READER_SHEET_HANDLE_HEIGHT;
    const standardHeight = this.contentHeight * 0.72;
    const panelHeight = this.settingsTab === 2 ?
      Math.min(standardHeight, Math.max(this.contentHeight * 0.42, headerHeight + 96)) : standardHeight;
    return Math.max(1, panelHeight - headerHeight + (this.centerSettingsSheet ? 0 : this.bottomInset));
  }

  @Builder
  private settingsPanel() {
    Stack({ alignContent: this.centerSettingsSheet ? Alignment.Center : Alignment.Bottom }) {
      Column().width('100%').height('100%')
        .backgroundColor(this.settingsTab === 2 ? '#14000000' : '#80000000')
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
        .transition(TransitionEffect.opacity(0).animation({ duration: 150, curve: Curve.EaseOut }))
        .onClick(() => this.setSettingsOpen(false))

      Column() {
        this.readerSheetHandle(() => this.setSettingsOpen(false))
        Row({ space: 4 }) {
          ForEach(['阅读模式', '常规', '滤镜'], (label: string, index: number) => {
            Button(label, { type: ButtonType.Normal })
              .layoutWeight(1).height(40).padding({ left: 2, right: 2 })
              .fontSize(14).borderRadius(20)
              .fontColor(this.settingsTab === index ?
                readableThemeAccent(this.themePrimary, this.themeHighlight, this.themeText) : this.themeSubtext)
              .backgroundColor(this.settingsTab === index ? this.themeHighlight : Color.Transparent)
              .accessibilitySelected(this.settingsTab === index)
              .onClick(() => this.changeSettingsTab(index))
          }, (label: string) => label)
        }.width('100%').height(READER_SETTINGS_TAB_HEIGHT).padding({ left: 16, right: 16 })

        Scroll(this.settingsScroller) {
          Column({ space: 12 }) {
            this.readerSettingsFeedback()
            if (this.settingsTab === 0) {
              this.readingModeSettings()
            } else if (this.settingsTab === 1) {
              this.generalReaderSettings()
            } else {
              Column() {
                this.readerColorSettings()
              }.width('100%').padding(14).borderRadius(16).backgroundColor(this.themeCardBg)
            }
          }.width('100%').padding({ left: 16, right: 16, top: 8,
            bottom: 16 + (this.centerSettingsSheet ? 0 : this.bottomInset) })
        }
        .width('100%')
        .height(this.settingsScrollHeight())
        .align(Alignment.Top)
        .edgeEffect(EdgeEffect.Spring)
        .scrollBar(BarState.Auto)
      }
      .width(this.centerSettingsSheet ? 'calc(100% - 32vp)' : '100%')
      .constraintSize({ maxWidth: 520 })
      .backgroundColor(this.themeBg)
      .borderRadius(this.centerSettingsSheet ? 24 : { topLeft: 26, topRight: 26 })
      .clip(true)
      .translate({ y: this.sheetDrag })
      .transition(this.centerSettingsSheet ? panelMotion() : bottomSheetMotion())
      .onClick(() => {})
    }
    .width('100%').height(LayoutPolicy.matchParent)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], this.centerSettingsSheet ? [] : [LayoutSafeAreaEdge.BOTTOM])
  }

  private chapterDate(chapter: ChapterSummary): string {
    const uploaded = Number(chapter.dateUpload ?? 0);
    const date = uploaded > 0 ? uploaded : Number(chapter.dateFetch ?? 0);
    return Number.isFinite(date) && date > 0 ? new Date(date).toLocaleDateString() : '';
  }

  private openDirectoryChapter(chapterId: string): void {
    this.setChapterDrawer(false);
    if (chapterId === this.chapterId) return;
    const current = this.navChaptersIndex.positions.get(this.chapterId) ?? -1;
    const target = this.navChaptersIndex.positions.get(chapterId) ?? -1;
    this.goToChapter(chapterId, target < current ? 'previous' : 'next');
  }

  private updateChapterDrawerRows(): void {
    if (!this.chapterDrawerOpen) return;
    const metadata = new Map<string, ChapterSummary>(this.chapterList.map((chapter: ChapterSummary): [string, ChapterSummary] =>
      [chapter.id, chapter]));
    this.chapterDrawerRows.replace(this.navChapters.map((chapter: ChapterSummary) => metadata.get(chapter.id) ?? chapter));
  }

  @Builder
  private chapterDrawer() {
    Stack({ alignContent: this.centerSettingsSheet ? Alignment.Center : Alignment.Bottom }) {
      Column().width('100%').height('100%').backgroundColor('#80000000')
        .transition(TransitionEffect.opacity(0).animation({ duration: 150, curve: Curve.EaseOut }))
        .onClick(() => this.setChapterDrawer(false))
      Column() {
        this.readerSheetHandle(() => this.setChapterDrawer(false))
        Row() {
          Text('章节目录').fontSize(19).fontWeight(FontWeight.Medium).fontColor(this.themeText).layoutWeight(1)
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.xmark')).fontSize(17).fontColor([this.themeText])
          }.width(40).height(40).backgroundColor(Color.Transparent).accessibilityText('关闭章节目录')
            .onClick(() => this.setChapterDrawer(false))
        }.width('100%').height(44).padding({ left: 20, right: 12 })
        List({ space: 6, initialIndex: Math.min(
          Math.max(0, this.navChapters.findIndex((chapter: ChapterSummary) => chapter.id === this.chapterId)),
          Math.max(0, this.navChapters.length - Math.floor(this.contentHeight * 0.72 / 60) + 1)) }) {
          LazyForEach(this.chapterDrawerRows, (chapter: ChapterSummary) => {
            ListItem() {
              this.chapterDrawerRow(chapter)
            }
          }, (chapter: ChapterSummary) => `${chapter.id}:${chapter.name}:${chapter.chapterNumber}:` +
            `${chapter.dateUpload ?? ''}:${chapter.dateFetch ?? ''}:${chapter.bookmark}:${chapter.read}:${chapter.downloaded}`)
        }
        .width('100%').layoutWeight(1).padding({ left: 16, right: 16, top: 6, bottom: 12 })
        .cachedCount(4)
        .edgeEffect(EdgeEffect.Spring).scrollBar(BarState.Auto)
      }
      .width(this.centerSettingsSheet ? 'calc(100% - 32vp)' : '100%')
      .constraintSize({ maxWidth: 520 })
      .height(Math.min(this.contentHeight * 0.72, 86 + this.navChapters.length * 62) +
        (this.centerSettingsSheet ? 0 : this.bottomInset))
      .padding({ bottom: this.centerSettingsSheet ? 0 : this.bottomInset })
      .backgroundColor(this.themeBg)
      .borderRadius(this.centerSettingsSheet ? 24 : { topLeft: 26, topRight: 26 })
      .clip(true).translate({ y: this.sheetDrag })
      .transition(this.centerSettingsSheet ? panelMotion() : bottomSheetMotion())
      .onClick(() => {})
    }.width('100%').height('100%')
  }

  @Builder
  private chapterDrawerRow(chapter: ChapterSummary) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 8 }) {
        Column({ space: 4 }) {
          Text(chapter.name || '第 ' + chapter.chapterNumber + ' 话')
            .fontSize(15).fontWeight(chapter.id === this.chapterId ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(chapter.id === this.chapterId ?
              readableThemeAccent(this.themePrimary, this.themeHighlight, this.themeText) : this.themeText)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.chapterDate(chapter) || chapter.read || chapter.downloaded) {
            Text([this.chapterDate(chapter), chapter.read ? '已读' : '', chapter.downloaded ? '已下载' : '']
              .filter((part: string) => part.length > 0).join(' · '))
              .fontSize(12).fontColor(this.themeSubtext).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        if (chapter.bookmark) {
          this.readerIcon({ icon: 'bmOn', size: 17, color: readableThemeAccent(this.themePrimary,
            chapter.id === this.chapterId ? this.themeHighlight : this.themeCardBg, this.themeText) })
        }
      }.width('100%')
    }
    .width('100%').height(56).padding({ left: 12, right: 12 }).borderRadius(12)
    .backgroundColor(chapter.id === this.chapterId ? this.themeHighlight : this.themeCardBg)
    .accessibilityText([chapter.name, this.chapterDate(chapter), chapter.bookmark ? '已添加书签' : '',
      chapter.read ? '已读' : '', chapter.downloaded ? '已下载' : '']
      .filter((part: string) => part.length > 0).join('，'))
    .accessibilitySelected(chapter.id === this.chapterId)
    .onClick(() => this.openDirectoryChapter(chapter.id))
  }

  @Builder
  private zoomablePageImage(index: number, image: PageImageState) {
    Stack() {
      Image(image.cropped ?? image.url)
        .width('100%')
        .height('100%')
        .objectFit(this.effectiveImageFit())
        .alt(image.transitionPreview ?? '')
        .scale({ x: this.zoomScale, y: this.zoomScale })
        .translate({ x: this.zoomX, y: this.zoomY })
        .onComplete((event) => {
          if (event?.loadingStatus === 1) this.onPageDecoded(index, image);
          if (event?.loadingStatus !== 1 || index !== this.currentPage ||
            this.pageImages[index]?.request !== image.request) return;
          const ui = this.getUIContext();
          this.zoomSourceWidth = ui.px2vp(event.width);
          this.zoomSourceHeight = ui.px2vp(event.height);
          this.zoomContentWidth = ui.px2vp(event.contentWidth);
          this.zoomContentHeight = ui.px2vp(event.contentHeight);
          this.zoomViewportWidth = ui.px2vp(event.componentWidth);
          this.zoomViewportHeight = ui.px2vp(event.componentHeight);
          this.clampZoomOffset(this.zoomX, this.zoomY);
        })
        .onError(() => this.failPageImage(index, image.request))
    }
    .width('100%')
    .height('100%')
    .clip(true)
    .gesture(
      PanGesture({ fingers: 1, direction: PanDirection.All })
        .onActionStart(() => {
          if (index !== this.currentPage) return;
          this.panStartX = this.zoomX;
          this.panStartY = this.zoomY;
        })
        .onActionUpdate((event: GestureEvent) => {
          if (this.pinchingReader || index !== this.currentPage || this.zoomScale <= 1 || this.settingsOpen) return;
          this.clampZoomOffset(this.panStartX + event.offsetX, this.panStartY + event.offsetY);
        })
        .onActionEnd((event: GestureEvent) => this.turnPageOnSwipe(index, event))
    )
  }

  private clampZoomOffset(x: number, y: number): void {
    if (isContinuousReaderMode(this.readerMode)) {
      const maxX = Math.max(0, (this.zoomScale - 1) * this.pageViewportWidth / 2);
      this.zoomX = Math.max(-maxX, Math.min(maxX, x));
      return;
    }
    const spread = this.readerMode === '双页';
    const viewportW = !spread && this.zoomViewportWidth > 0 ? this.zoomViewportWidth : this.pageViewportWidth;
    const viewportH = !spread && this.zoomViewportHeight > 0 ? this.zoomViewportHeight : this.pageViewportHeight;
    const contentW = !spread && this.zoomContentWidth > 0 ? this.zoomContentWidth : viewportW;
    const contentH = !spread && this.zoomContentHeight > 0 ? this.zoomContentHeight : viewportH;
    const maxX = Math.max(0, (contentW * this.zoomScale - viewportW) / 2);
    const maxY = Math.max(0, (contentH * this.zoomScale - viewportH) / 2);
    this.zoomX = Math.max(-maxX, Math.min(maxX, x));
    this.zoomY = Math.max(-maxY, Math.min(maxY, y));
  }

  private resetZoom(): void {
    this.continuousZoomScrolling = false;
    this.zoomScale = 1;
    this.zoomX = 0;
    this.zoomY = 0;
  }

  @Builder
  private pageImage(index: number, chapterId: string) {
    if (this.imagesFor(chapterId)[index]?.failed) {
      Column({ space: 12 }) {
        Text(this.imagesFor(chapterId)[index]?.unsupportedAvif ?
          '当前设备无法原生显示 AVIF 图片' :
          this.imagesFor(chapterId)[index]?.rateLimited ? '图片站点请求过于频繁，请稍后重试' :
          localComicKey(this.mangaId) && this.missingPages === 0 ?
            `第 ${index + 1} 页加载失败，可重新导入原文件修复` : `第 ${index + 1} 页加载失败`)
          .fontColor(this.readerBackground === '#FFFFFF' ? '#B3261E' : '#FCA5A5')
          .textAlign(TextAlign.Center)
        if (this.canReadMangaDotInWebView(index, chapterId) ||
          (this.imagesFor(chapterId)[index]?.unsupportedAvif && chapterId === this.chapterId &&
            (publicWebAddress(this.chapterWebAddress()) || this.relativeChapterLink()))) {
          Button(this.canReadMangaDotInWebView(index, chapterId) ? '打开 MangaDot 官网章节' : '打开官网章节',
            { type: ButtonType.Capsule }).fontSize(13).constraintSize({ minHeight: 40 })
            .fontColor(readableThemeAccent(this.themePrimary, this.themePrimaryContainer, this.themeText))
            .backgroundColor(this.themePrimaryContainer)
            .onClick(() => { this.openChapterLink('web'); })
        } else {
          Row({ space: 8 }) {
            Button('重试', { type: ButtonType.Capsule }).fontSize(13).constraintSize({ minHeight: 40 })
              .fontColor(readableThemeAccent(this.themePrimary, this.themePrimaryContainer, this.themeText))
              .backgroundColor(this.themePrimaryContainer).accessibilityText(`重试第 ${index + 1} 页`)
              .onClick(() => this.resolvePageImage(index, true, chapterId))
            if (chapterId === this.chapterId && this.mangaId.indexOf(':') > 0) {
              Button(this.refreshingImages ? '刷新中…' : '刷新本章图片地址', { type: ButtonType.Capsule })
                .fontSize(13).constraintSize({ minHeight: 40 })
                .fontColor(readableThemeAccent(this.themePrimary, this.themePrimaryContainer, this.themeText))
                .backgroundColor(this.themePrimaryContainer).enabled(!this.refreshingImages)
                .onClick(() => { this.refreshChapterImages(index); })
            }
          }.width('100%').justifyContent(FlexAlign.Center)
        }
        if (chapterId === this.chapterId && this.mangaId.indexOf(':') > 0 && this.refreshImagesError.length > 0) {
          Text(`刷新失败：${this.refreshImagesError}`).fontSize(13).fontColor(this.readerBackground === '#FFFFFF' ? '#B91C1C' : '#FCA5A5').textAlign(TextAlign.Center)
        }
      }
      .width('100%')
      .constraintSize({ minHeight: 180 })
      .aspectRatio(isContinuousReaderMode(this.readerMode) && this.imagesFor(chapterId)[index]?.decodeSize ?
        (this.imagesFor(chapterId)[index].decodeSize?.width ?? 1) / (this.imagesFor(chapterId)[index].decodeSize?.height ?? 1) : undefined)
      .justifyContent(FlexAlign.Center)
      .padding({ left: 16, right: 16 })
    } else if (isContinuousReaderMode(this.readerMode) && this.imagesFor(chapterId)[index]?.decodeSize &&
      (!this.imagesFor(chapterId)[index].url || this.imagesFor(chapterId)[index].cropEvicted)) {
      Blank()
        .width('100%')
        .aspectRatio((this.imagesFor(chapterId)[index].decodeSize?.width ?? 1) / (this.imagesFor(chapterId)[index].decodeSize?.height ?? 1))
    } else if (this.imagesFor(chapterId)[index]?.url) {
      ForEach([this.imagesFor(chapterId)[index]], (image: PageImageState) => {
        if ((this.readerMode === '单页' || this.readerMode === '纵向单页')) {
          this.zoomablePageImage(index, image)
        } else if (isContinuousReaderMode(this.readerMode) && image.decodeSize && image.region) {
          Stack({ alignContent: Alignment.TopStart }) {
            Image(image.cropped ?? image.url)
              .width('100%').height('100%').objectFit(ImageFit.Fill)
              .sourceSize(image.cropped ? undefined : image.decodeSize)
              .alt(image.transitionPreview ?? '')
              .onComplete((event) => {
                if (event?.loadingStatus === 1) this.onPageDecoded(index, image, chapterId);
              })
              .onError(() => this.failPageImage(index, image.request, chapterId))
            ReaderLongImage({ uri: image.url, region: image.region })
          }.width('100%').aspectRatio(image.region.size.width / image.region.size.height)
        } else if (isContinuousReaderMode(this.readerMode) && image.decodeSize) {
          Image(image.cropped ?? image.url)
            .width('100%')
            .aspectRatio(image.decodeSize.width / image.decodeSize.height)
            .alt(image.transitionPreview ?? '')
            .sourceSize(image.decodeSize.height >= image.decodeSize.width * 3 ? image.decodeSize : undefined)
            .objectFit(ImageFit.Contain)
            .onComplete((event) => {
              if (event?.loadingStatus === 1) this.onPageDecoded(index, image, chapterId);
            })
            .onError(() => this.failPageImage(index, image.request, chapterId))
        } else {
          Image(image.cropped ?? image.url)
            .width('100%')
            .alt(image.transitionPreview ?? '')
            .objectFit(isContinuousReaderMode(this.readerMode) ? ImageFit.Contain : this.effectiveImageFit())
            .onComplete((event) => {
              if (event?.loadingStatus === 1) this.onPageDecoded(index, image, chapterId);
            })
            .onError(() => this.failPageImage(index, image.request, chapterId))
        }
      }, (image: PageImageState) => `${image.request}`)
    } else if (index < this.pagesFor(chapterId).length && (this.pagesFor(chapterId)[index].url || this.pagesFor(chapterId)[index].localUri)) {
      if (isContinuousReaderMode(this.readerMode)) {
        Column() {
          LoadingProgress().width(40).height(40)
            .color(this.readerBackground === '#FFFFFF' ? '#6750A4' : '#D0BCFF')
            .accessibilityText(`正在加载第 ${index + 1} 页`)
        }.width('100%').aspectRatio(0.7).justifyContent(FlexAlign.Center)
      } else {
        Column() {
          LoadingProgress().width(40).height(40)
            .color(this.readerBackground === '#FFFFFF' ? '#6750A4' : '#D0BCFF')
            .accessibilityText(`正在加载第 ${index + 1} 页`)
        }.width('100%').height(180).justifyContent(FlexAlign.Center)
      }
    } else {
      Text('当前页暂无图片地址')
        .width('100%')
        .height(180)
        .fontSize(18)
        .fontColor('#D1D5DB')
        .textAlign(TextAlign.Center)
        .backgroundColor('#1F2937')
    }
  }

  @Builder
  private spreadPage(index: number, chapterId: string) {
    Column() {
      this.pageImage(index, chapterId)
    }
    .layoutWeight(1)
    .height('100%')
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  private chapterTransitionContent() {
    Scroll() {
      Column({ space: 12 }) {
        Text(this.chapterTransition === 'next' ? '下一话' : '上一话')
          .fontSize(20).fontColor(this.readerBackground === '#FFFFFF' ? '#1D1B20' : '#FFFFFF')
        Text(this.navChapters.find((chapter: ChapterSummary): boolean =>
          chapter.id === this.transitionTarget)?.name ?? '')
          .width('100%').textAlign(TextAlign.Center).wordBreak(WordBreak.BREAK_WORD)
          .fontSize(15).fontColor(this.readerBackground === '#FFFFFF' ? '#49454F' : '#D1D5DB')
        if (this.transitionGap(this.chapterTransition === 'previous' ? 'previous' : 'next') > 0) {
          Text(`缺少 ${this.transitionGap(this.chapterTransition === 'previous' ? 'previous' : 'next')} 话`)
            .fontColor(this.readerBackground === '#FFFFFF' ? '#92400E' : '#FDE68A')
        }
        if (this.transitionError) {
          Text(`图片加载失败：${this.transitionError}`).width('100%').wordBreak(WordBreak.BREAK_ALL)
            .fontColor(this.readerBackground === '#FFFFFF' ? '#B3261E' : '#FCA5A5').textAlign(TextAlign.Center)
        }
        if (this.transitionLoading) {
          LoadingProgress().width(40).height(40)
            .color(this.readerBackground === '#FFFFFF' ? '#6750A4' : '#D0BCFF')
            .accessibilityLevel('no')
          Text('正在加载页面…').fontSize(14)
            .fontColor(this.readerBackground === '#FFFFFF' ? '#49454F' : '#D1D5DB')
        } else {
          Button(this.transitionError ? '重试' : '继续阅读').onClick(() => {
            if (this.chapterTransition && this.transitionTarget) {
              this.goToChapter(this.transitionTarget, this.chapterTransition, this.transitionFromBoundary, this.transitionKeepsViewport);
            }
          })
        }
        Button('返回当前页').onClick(() => this.dismissChapterTransition())
      }.width('100%').padding(18).justifyContent(FlexAlign.Center)
    }.width('calc(100% - 32vp)').constraintSize({ maxHeight: '48%' })
      .margin({ bottom: 24 }).borderRadius(20).backgroundColor(this.readerBackground)
      .border({ width: 1, color: this.readerBackground === '#FFFFFF' ? '#D1D5DB' : '#49454F' })
      .transition(panelMotion())
  }

  @Builder
  private readerContent() {
    if (isContinuousReaderMode(this.readerMode)) {
      List({ initialIndex: this.continuousInitialIndex, scroller: this.continuousScroller,
        space: this.readerMode === '连续有间距' ? 15 : 0 }) {
        LazyForEach(this.continuousPages, (position: ReaderPagePosition) => {
          ListItem() {
            Row() {
              Column() { this.pageImage(position.index, position.chapterId) }
                .width(`${100 - 2 * this.webtoonSidePadding}%`)
            }.width('100%').justifyContent(FlexAlign.Center)
          }.onAreaChange(() => this.restoreContinuousOffset(position.index, position.chapterId))
        }, (position: ReaderPagePosition) => `${position.chapterId}:${position.index}`)
        if (!this.canStepChapter('next')) {
          ListItem() {
            Text('没有下一话').fontSize(13)
              .fontColor(this.readerBackground === '#FFFFFF' ? '#4B5563' : '#9CA3AF')
              .width('100%').textAlign(TextAlign.Center).padding({ top: 20, bottom: 20 })
          }
        }
      }
      .width('100%')
      .height(this.pageViewportHeight > 0 ? this.pageViewportHeight / this.zoomScale : '100%')
      .position({ x: 0, y: 0 })
      .scale({ x: this.zoomScale, y: this.zoomScale, centerX: '50%', centerY: '0%' })
      .translate({ x: this.zoomX })
      .cachedCount(6)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      .maintainVisibleContentPosition(true)
      .onWillScroll((offset: number, _state: ScrollState, source: ScrollSource) => {
        if (this.pinchingReader && (source === ScrollSource.DRAG || source === ScrollSource.FLING)) {
          return { offsetRemain: 0 };
        }
        if (source === ScrollSource.DRAG) {
          if (offset < 0) this.sourceBoundaryKeepsViewport = undefined;
          this.continuousStartPull = offset < 0 && this.continuousAtStart() ? this.continuousStartPull - offset : 0;
          if (this.transitionLoading && this.transitionFromBoundary &&
            ((this.pendingChapterDirection === 'next' && offset < 0) ||
              (this.pendingChapterDirection === 'previous' && offset > 0))) this.dismissChapterTransition();
        }
        if (source === ScrollSource.DRAG || source === ScrollSource.FLING ||
          source === ScrollSource.OTHER_USER_INPUT || source === ScrollSource.SCROLL_BAR) {
          this.continuousZoomScrolling = false;
          if (offset !== 0) this.continuousMovingForward = offset > 0;
          this.pendingScrollRestore = false;
          this.continuousScrolling = true;
        }
        return { offsetRemain: offset };
      })
      .onScrollIndex((first: number, last: number) => this.onContinuousRange(first, last))
      .onDidScroll(() => {
        if (!this.continuousScrolling && !this.continuousZoomScrolling) return;
        const now = Date.now();
        const instantZoom = this.continuousZoomScrolling && !this.pinchingReader && this.doubleTapAnimSpeed === '无动画';
        if (!instantZoom && now - this.lastScrollOffsetCaptureAt < 120) return;
        this.lastScrollOffsetCaptureAt = now;
        this.captureContinuousOffset();
        if (instantZoom) this.continuousZoomScrolling = false;
      })
      .onScrollStop(() => this.finishContinuousScroll())
    } else if (this.readerMode === '双页') {
      ForEach([this.pagePosition()], (position: ReaderPagePosition) => {
        Row() {
          if (this.rtl && position.index + 1 < this.pagesFor(position.chapterId).length) {
            this.spreadPage(position.index + 1, position.chapterId)
          }
          this.spreadPage(position.index, position.chapterId)
          if (!this.rtl && position.index + 1 < this.pagesFor(position.chapterId).length) {
            this.spreadPage(position.index + 1, position.chapterId)
          }
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .backgroundColor(this.readerBackground)
        .scale({ x: this.zoomScale, y: this.zoomScale })
        .translate({ x: this.zoomX, y: this.zoomY })
        .transition(TransitionEffect.asymmetric(
          TransitionEffect.translate({ x: this.pageTurnOffset }),
          TransitionEffect.opacity(0.999)))
        .gesture(PanGesture({ fingers: 1, direction: PanDirection.All })
          .onActionStart(() => { this.panStartX = this.zoomX; this.panStartY = this.zoomY; })
          .onActionUpdate((event: GestureEvent) => {
            if (!this.pinchingReader && this.zoomScale > 1) {
              this.clampZoomOffset(this.panStartX + event.offsetX, this.panStartY + event.offsetY);
            }
          })
          .onActionEnd((event: GestureEvent) => this.turnPageOnSwipe(position.index, event, position.chapterId)))
      }, (position: ReaderPagePosition) => `${position.chapterId}:${position.index}`)
    } else {
      ForEach([this.pagePosition()], (position: ReaderPagePosition) => {
        Column() {
          this.pageImage(position.index, position.chapterId)
        }.width('100%').height('100%').justifyContent(FlexAlign.Center)
          .backgroundColor(this.readerBackground)
          .transition(TransitionEffect.asymmetric(
            TransitionEffect.translate({
              x: this.readerMode === '纵向单页' ? 0 : this.pageTurnOffset,
              y: this.readerMode === '纵向单页' ? this.pageTurnOffset : 0
            }), TransitionEffect.opacity(0.999)))
          .gesture(PanGesture({ fingers: 1, direction: PanDirection.All })
            .onActionEnd((event: GestureEvent) => this.turnPageOnSwipe(position.index, event, position.chapterId)))
      }, (position: ReaderPagePosition) => `${position.chapterId}:${position.index}`)
    }
  }

  @Builder
  private readerIcon($$: ReaderIconStyle) {
    Shape() {
      Path().commands(READER_ICON_PATHS.get($$.icon) ?? '').fill($$.color).strokeWidth(0)
    }
    .viewPort({ x: 0, y: 0, width: '24px', height: '24px' })
    .width($$.size).height($$.size).accessibilityLevel('no')
  }

  @Builder
  private readerAction($$: ReaderHudAction) {
    Button({ type: ButtonType.Normal }) {
      Stack() {
        this.readerIcon({ icon: $$.icon, size: $$.size ?? 22,
          color: $$.active ? this.hud().activeIcon : this.hud().text })
      }.rotate({ angle: $$.rotation ?? 0 }).opacity($$.enabled ? 1 : 0.45)
    }
    .width($$.width ?? 48).height($$.height ?? 48).padding(0).borderRadius(999)
    .backgroundColor($$.active ? this.hud().activePill : Color.Transparent)
    .enabled($$.enabled).accessibilityText($$.label).accessibilitySelected($$.active ?? false)
    .onClick(() => $$.action())
  }

  private modeIcon(): string {
    const label = readerModeLabel(this.readerMode, this.rtl);
    return READER_MODE_ICONS[READER_MODE_CHOICES.findIndex((choice: ReaderModeChoice) => choice.label === label) + 1];
  }

  private setQuickStrip(strip: ReaderQuickStrip): void {
    const next: ReaderQuickStrip = this.quickStrip === strip ? 'none' : strip;
    this.getUIContext().animateTo({ duration: 200, curve: Curve.EaseInOut }, () => { this.quickStrip = next; });
    this.scheduleAutoHide();
  }

  private setChapterDrawer(open: boolean): void {
    if (open) {
      this.sourceBoundaryKeepsViewport = undefined;
      this.setQuickStrip('none');
    }
    this.chapterDrawerOpen = open;
    if (open) this.updateChapterDrawerRows();
    this.scheduleAutoHide();
  }

  private horizontalRightToLeft(layout: MangaReaderSettings): boolean {
    return (layout.mode === '单页' || layout.mode === '双页') && layout.rtl;
  }

  private selectReadingMode(choice: ReaderModeChoice): void {
    this.saveMangaLayout({ mode: choice.mode, rtl: choice.mode === '双页' ? this.rtl : choice.rtl });
  }

  private updateChapterWebHistory(address: string): void {
    if (!this.webAddress) return;
    this.webDisplayedAddress = publicWebAddress(address, true);
    try {
      this.webCanBack = this.webController.accessBackward();
      this.webCanForward = this.webController.accessForward();
    } catch (_) {
      this.webCanBack = false;
      this.webCanForward = false;
    }
  }

  private stepChapterWebHistory(forward: boolean): void {
    if (!this.webAddress) return;
    try {
      if (forward) {
        this.webCanForward = this.webController.accessForward();
        if (this.webCanForward) this.webController.forward();
      } else {
        this.webCanBack = this.webController.accessBackward();
        if (this.webCanBack) this.webController.backward();
      }
    } catch (_) {
      this.webCanBack = false;
      this.webCanForward = false;
    }
  }

  private chapterWebMenu(): MenuElement[] {
    const items: MenuElement[] = [{ value: '刷新', action: () => { this.refreshChapterWebPage(); } }];
    if (this.webDisplayedAddress) {
      items.push({ value: '分享链接', action: () => { this.openChapterLink('share', this.webDisplayedAddress); } });
      items.push({ value: '在浏览器中打开', action: () => { this.openChapterLink('browser', this.webDisplayedAddress); } });
    }
    return items;
  }

  private refreshChapterWebPage(): void {
    if (!this.webAddress) return;
    this.webProgress = 0;
    this.webFailed = false;
    this.webLoading = true;
    try {
      this.webController.refresh();
    } catch (_) {
      this.webFailed = true;
      this.webLoading = false;
    }
  }

  @Builder
  private chapterWebPage() {
    Column() {
      Row({ space: 8 }) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark')).fontSize(24).fontColor([this.themeText])
        }.width(48).height(48).padding(0).backgroundColor(Color.Transparent)
          .accessibilityText('关闭 WebView').accessibilityDescription('关闭 WebView')
          .onClick(() => { this.webAddress = ''; })
        Column({ space: 2 }) {
          Text(this.webPageTitle || this.title).fontSize(18).fontWeight(FontWeight.Medium).fontColor(this.themeText).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.webDisplayedAddress).fontSize(12).fontColor(this.themeSubtext).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.arrow_left')).fontSize(24).fontColor([this.themeText])
        }.width(48).height(48).padding(0).backgroundColor(Color.Transparent)
          .enabled(this.webCanBack).accessibilityText('WebView 后退').accessibilityDescription('WebView 后退')
          .onClick(() => { this.stepChapterWebHistory(false); })
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.arrow_right')).fontSize(24).fontColor([this.themeText])
        }.width(48).height(48).padding(0).backgroundColor(Color.Transparent)
          .enabled(this.webCanForward).accessibilityText('WebView 前进').accessibilityDescription('WebView 前进')
          .onClick(() => { this.stepChapterWebHistory(true); })
        Button('⋮', { type: ButtonType.Circle }).width(48).height(48).padding(0)
          .backgroundColor(Color.Transparent).fontColor(this.themeText).accessibilityText('WebView 更多操作')
          .bindMenu(this.chapterWebMenu())
      }.width('100%').height(56).padding({ right: 12 })
      Progress({ value: this.webProgress, total: 100, type: ProgressType.Linear })
        .width('100%').height(3).style({ strokeWidth: 3 })
        .visibility(this.webLoading ? Visibility.Visible : Visibility.Hidden)
        .accessibilityText('正在加载 WebView').accessibilityDescription('正在加载 WebView')
      if (this.webFailed) {
        Row({ space: 12 }) {
          Text('WebView 加载失败').fontColor(this.themeError)
          Button('重试').fontSize(12).onClick(() => { this.refreshChapterWebPage(); })
        }.padding(12)
      }
      Web({ src: this.webAddress, controller: this.webController, incognitoMode: true })
        .width('100%').layoutWeight(1).fileAccess(false).mixedMode(MixedMode.None)
        .domStorageAccess(this.webAddress.startsWith(MANGADOT_ORIGIN + '/chapter/') ||
          publicWebUsesDomStorage(this.webAddress))
        .onLoadIntercept((event) => event !== undefined && event.data.isMainFrame() &&
          !publicWebAddress(event.data.getRequestUrl()))
        .onInterceptRequest((event) => {
          if (event?.request.isMainFrame()) {
            this.webProgress = 0;
            this.webLoading = true;
            this.webFailed = false;
          }
          return null;
        })
        .onProgressChange((event) => {
          this.webProgress = event.newProgress;
          if (this.webProgress >= 100) this.webLoading = false;
        })
        .onRefreshAccessedHistory((event) => {
          if (event.isMainFrame === false) return;
          this.updateChapterWebHistory(event.url);
        })
        .onTitleReceive((event) => {
          if (this.webAddress) this.webPageTitle = event?.title?.trim() ?? '';
        })
        .onPageEnd((event) => {
          if (!this.webAddress) return;
          this.webLoading = false;
          try { this.webPageTitle = this.webController.getTitle().trim(); } catch (_) {}
          this.updateChapterWebHistory(event?.url || this.webDisplayedAddress);
        })
        .onRenderExited(() => {
          if (!this.webAddress) return;
          this.webLoading = false;
          this.webFailed = true;
          this.webCanBack = false;
          this.webCanForward = false;
        })
        .onErrorReceive((event) => {
          if (event?.request.isMainFrame()) { this.webLoading = false; this.webFailed = true; }
        })
        .onHttpErrorReceive((event) => {
          if (event?.request.isMainFrame()) { this.webLoading = false; this.webFailed = true; }
        })
    }.width('100%').height('100%').backgroundColor(this.themeBg)
    .padding(this.readerHudInsets())
    .transition(pageMotion())
  }

  private chapterWebAddress(): string {
    const prefix = this.mangaId + '#';
    if (!this.chapterId.startsWith(prefix)) return '';
    const address = this.chapterId.substring(prefix.length);
    return /^https?:\/\/[^\s/]+/i.test(address) ? address : '';
  }

  private canReadMangaDotInWebView(index: number, chapterId: string): boolean {
    if (chapterId !== this.chapterId || !this.relativeChapterLink()) return false;
    const address = this.pagesFor(chapterId)[index]?.url ?? '';
    return address.startsWith(MANGADOT_ORIGIN + '/chapters/manga_') && /\.avif$/i.test(address) &&
      !image.getImageSourceSupportedFormats().includes('image/avif');
  }

  private relativeChapterLink(): boolean {
    const prefix = this.mangaId + '#';
    if (this.mangaId.indexOf(':') <= 0 || !this.chapterId.startsWith(prefix)) return false;
    const address = this.chapterId.substring(prefix.length);
    return /^(?:\/|\.\.?\/)/.test(address) ||
      /^[^\s:?#/]+(?:\/[^\s]*)?(?:\?[^\s]*)?$/.test(address) &&
      (/[/.?]/.test(address) || (this.ruleSourceMangaId === this.mangaId));
  }

  private async openChapterLink(action: 'web' | 'share' | 'browser', currentAddress?: string): Promise<void> {
    const ui = this.getUIContext();
    const context = ui.getHostContext() as common.UIAbilityContext | undefined;
    if (!context) return;
    const mangaId = this.mangaId;
    const chapterId = this.chapterId;
    let address = currentAddress ?? this.chapterWebAddress();
    try {
      if (!address && this.relativeChapterLink()) {
        const separator = mangaId.indexOf(':');
        const adapter = await sourceRuntime.getAdapterForSource(mangaId.substring(0, separator));
        const chapters = await sourceRuntime.getChapters(mangaId, adapter, mangaId.substring(separator + 1));
        const remoteId = chapterId.substring(mangaId.length + 1);
        address = chapters.find(chapter => chapter.remoteId === remoteId)?.url ?? '';
      }
      if (!this.readerOpen || this.mangaId !== mangaId || this.chapterId !== chapterId) return;
      address = publicWebAddress(address, true);
      if (!address) throw new Error('章节链接不存在');
      if (action === 'web') {
        this.webProgress = 0;
        this.webFailed = false;
        this.webLoading = true;
        this.webCanBack = false;
        this.webCanForward = false;
        this.webPageTitle = '';
        this.webDisplayedAddress = address;
        this.webAddress = address;
      } else if (action === 'share') {
        const data = new systemShare.SharedData({
          utd: uniformTypeDescriptor.UniformDataType.HYPERLINK,
          content: address,
          title: currentAddress ? (this.webPageTitle || this.title) : this.currentChapterLabel()
        });
        await new systemShare.ShareController(data).show(context, {});
      } else {
        await context.openLink(address, { appLinkingOnly: false });
      }
    } catch (_) {
      if (this.readerOpen && this.mangaId === mangaId && this.chapterId === chapterId) {
        try {
          ui.getPromptAction().showToast({ message: '无法打开章节链接' });
        } catch (_) {}
      }
    }
  }

  private chapterLinkOptions(): ReaderSettingOption[] {
    const items: ReaderSettingOption[] = [];
    if (publicWebAddress(this.chapterWebAddress()) || this.relativeChapterLink()) {
      items.push({ label: '在 WebView 中打开', selected: false, action: () => { this.openChapterLink('web'); } });
    }
    items.push({ label: '在浏览器中打开', selected: false, action: () => { this.openChapterLink('browser'); } });
    items.push({ label: '分享', selected: false, action: () => { this.openChapterLink('share'); } });
    return items;
  }

  @Builder
  private readerTopControls() {
    Column() {
      Row() {
        this.readerAction({ icon: 'back', label: '返回', enabled: true, action: () => { backDispatcher.dispatch(['reader']); } })
        Button({ type: ButtonType.Normal }) {
          Column({ space: 2 }) {
            Text(this.title).fontSize(18).fontWeight(FontWeight.Medium).fontColor(this.hud().text)
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.currentChapterLabel()).fontSize(13).fontColor(this.hud().text)
              .maxLines(1).textOverflow({ overflow: TextOverflow.MARQUEE }).marqueeOptions({ start: true, delay: 2000 })
          }.width('100%').alignItems(HorizontalAlign.Start)
        }
        .height(56).padding(0).backgroundColor(Color.Transparent).layoutWeight(1)
        .accessibilityText([this.title, this.currentChapterLabel(), '打开作品详情'].join('，'))
        .onClick(() => { this.persistProgress(); this.onOpenDetails(this.mangaId); })
        this.readerAction({ icon: 'chapters', label: '章节目录', enabled: !this.loading && this.navChapters.length > 0,
          action: () => this.setChapterDrawer(true), active: this.chapterDrawerOpen })
        this.readerAction({ icon: this.currentBookmark() ? 'bmOn' : 'bmOff',
          label: this.currentBookmark() ? '移除书签' : '添加书签',
          enabled: !this.loading && !this.bookmarkBusy && this.currentChapterLabel().length > 0,
          action: () => { this.toggleCurrentBookmark(); }, active: this.currentBookmark() })
        if (this.chapterWebAddress() || this.relativeChapterLink()) {
          this.readerAction({ icon: 'more', label: '章节更多操作', enabled: true,
            action: () => this.setQuickStrip('chapterLink'), active: this.quickStrip === 'chapterLink' })
        }
      }.width('100%').height(56).padding({ right: 4 })
        .constraintSize({ maxWidth: 640 }).borderRadius(24)
        .backgroundEffect({ radius: 24, color: this.readerTint(this.hud().scrim, 'A6') })
    }
    .width('100%')
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  private pageNavigator() {
    Row() {
      this.readerAction({ icon: 'prevCh', label: this.rtl ? '下一话' : '上一话',
        enabled: this.canStepChapter(this.rtl ? 'next' : 'previous'),
        action: () => this.goToRelativeChapter(this.rtl ? 'next' : 'previous'), size: 20, width: 40 })
      Row() {
        if (this.restored && !this.loading && this.pages.length > 1) {
          Text(`${this.rtl ? this.pages.length : (this.pageSliderPreview || this.currentPage + 1)}`)
            .fontSize(12).fontColor(this.hud().text).textAlign(TextAlign.Center).constraintSize({ minWidth: 22 })
          Slider({ value: this.pageSliderPreview || this.currentPage + 1, min: 1, max: this.pages.length,
            step: 1, reverse: this.rtl })
            .layoutWeight(1).margin({ left: 6, right: 6 })
            .trackColor(this.hud().trackRest).selectedColor(this.hud().accent).blockColor(this.hud().accent)
            .showTips(true).accessibilityText('跳到本章页码')
            .onChange((value: number, mode: SliderChangeMode) => this.handlePageSlider(value, mode))
            .onTouch((event: TouchEvent) => {
              if (event.type === TouchType.Cancel) this.pageSliderPreview = 0;
            })
          Text(`${this.rtl ? (this.pageSliderPreview || this.currentPage + 1) : this.pages.length}`)
            .fontSize(12).fontColor(this.hud().text).textAlign(TextAlign.Center).constraintSize({ minWidth: 22 })
        } else if (this.effectivePageCount() > 0) {
          Text(`第 ${this.pageRange()} / ${this.effectivePageCount()} 页`).fontSize(12).fontColor(this.hud().text)
        }
      }.layoutWeight(1).height(40).justifyContent(FlexAlign.Center)
      this.readerAction({ icon: 'nextCh', label: this.rtl ? '上一话' : '下一话',
        enabled: this.canStepChapter(this.rtl ? 'previous' : 'next'),
        action: () => this.goToRelativeChapter(this.rtl ? 'previous' : 'next'), size: 20, width: 40 })
    }.width('100%').height(48)
      .borderRadius(24).backgroundEffect({ radius: 24, color: this.readerTint(this.hud().scrim, 'A6') })
      .transition(TransitionEffect.opacity(0).animation({ duration: 150, curve: Curve.EaseOut }))
  }

  private handlePageSlider(value: number, mode: SliderChangeMode): void {
    if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
      if (this.hideTimer !== undefined) clearTimeout(this.hideTimer);
      this.pageSliderPreview = this.pageStart(Math.round(value) - 1) + 1;
    }
    if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
      this.pageSliderPreview = 0;
      this.seekPage(Math.round(value) - 1);
      this.scheduleAutoHide();
    }
  }

  @Builder
  private readerQuickOptions(orientation: boolean) {
    Scroll() {
      Row({ space: 4 }) {
        ForEach(orientation ? this.orientationOptions(this.orientation) :
          this.readingModeOptions(this.mangaLayout, this.readerMode, this.rtl),
          (option: ReaderSettingOption, index: number) => {
            Button({ type: ButtonType.Normal }) {
              Row({ space: 5 }) {
                this.readerIcon({ icon: (orientation ? READER_ORIENTATION_ICONS : READER_MODE_ICONS)[index], size: 21,
                  color: option.selected ? this.hud().activeIcon : this.hud().text })
                Text(orientation ? option.label : READER_MODE_SHORT_LABELS[index])
                  .fontSize(13).fontColor(option.selected ? this.hud().activeIcon : this.hud().text).maxLines(1)
              }
            }
            .height(36).padding({ left: 10, right: 10 }).borderRadius(16)
            .backgroundColor(option.selected ? this.hud().activePill : Color.Transparent)
            .accessibilityText(option.label).accessibilitySelected(option.selected)
            .onClick(() => { option.action(); this.setQuickStrip('none'); })
          }, (option: ReaderSettingOption) => `${option.label}:${option.selected}`)
      }.height('100%').padding({ left: 5, right: 5 })
    }
    .scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
    .width('100%').height(48)
    .backgroundEffect({ radius: 24, color: this.readerTint(this.hud().scrim, 'A6') })
    .borderRadius(20)
    .border({ width: 1, color: this.hud().border }).clip(true)
    .transition(TransitionEffect.translate({ y: 6 }).combine(TransitionEffect.opacity(0))
      .animation({ duration: 200, curve: Curve.EaseInOut }))
  }

  @Builder
  private readerBottomControls() {
    Column({ space: 6 }) {
      if (this.quickStrip === 'mode' || this.quickStrip === 'orientation' || !this.usesVerticalNavigator()) {
        Stack() {
          if (this.quickStrip === 'mode') this.readerQuickOptions(false)
          else if (this.quickStrip === 'orientation') this.readerQuickOptions(true)
          else this.pageNavigator()
        }.width('100%').height(48)
      }
      Row() {
        this.readerAction({ icon: this.modeIcon(), label: `阅读模式，${readerModeLabel(this.readerMode, this.rtl)}`,
          enabled: !this.loading && !this.savingSettings, action: () => this.setQuickStrip('mode'),
          size: 24, width: 52, height: 38, active: this.quickStrip === 'mode' })
        this.readerAction({ icon: READER_ORIENTATION_ICONS[(this.orientation || this.defaultOrientation) / 8],
          label: '屏幕方向，' + READER_ORIENTATION_LABELS[(this.orientation || this.defaultOrientation) / 8],
          enabled: !this.loading && !this.savingSettings, action: () => this.setQuickStrip('orientation'),
          size: 24, width: 52, height: 38, active: this.quickStrip === 'orientation' })
        this.readerAction({ icon: this.cropEnabled() ? 'cropOn' : 'crop',
          label: this.cropEnabled() ? '裁剪边缘，已开启' : '裁剪边缘，已关闭',
          enabled: !this.loading && !this.savingSettings, action: () => { this.setCropBorders(!this.cropEnabled()); },
          size: 24, width: 52, height: 38, active: this.cropEnabled() })
        this.readerAction({ icon: 'settings', label: '阅读器设置', enabled: true,
          action: () => this.setSettingsOpen(true), size: 24, width: 52, height: 38 })
      }.width('100%').height(44)
        .justifyContent(FlexAlign.SpaceEvenly)
        .borderRadius(22).backgroundEffect({ radius: 24, color: this.readerTint(this.hud().scrim, 'A6') })
    }
    .width('100%').constraintSize({ maxWidth: 380 })
    .hitTestBehavior(HitTestMode.Transparent)
  }

  private readerContentInsets(): Padding {
    const cutout: Padding = !this.readerFullscreen || !this.drawUnderCutout ? this.cutoutInsets : {};
    return {
      left: cutout.left,
      right: cutout.right,
      top: this.readerFullscreen ? cutout.top : Math.max(this.topInset, Number(cutout.top ?? 0)),
      bottom: this.readerFullscreen ? cutout.bottom : Math.max(this.bottomInset, Number(cutout.bottom ?? 0))
    };
  }

  private readerHudInsets(): Padding {
    const insets = this.readerContentInsets();
    return {
      left: insets.left, right: insets.right,
      top: Math.max(this.topInset, Number(insets.top ?? 0)),
      bottom: Math.max(this.bottomInset, Number(insets.bottom ?? 0))
    };
  }

  private cropEnabled(): boolean {
    return isContinuousReaderMode(this.readerMode) ? this.continuousCrop : this.pagedCrop;
  }

  @Builder
  private chapterLinkBubble() {
    Column() {
      ForEach(this.chapterLinkOptions(), (item: ReaderSettingOption) => {
        Button({ type: ButtonType.Normal }) {
          Text(item.label).fontSize(14).fontColor(this.hud().text).width('100%')
        }.width('100%').height(44).borderRadius(12).padding({ left: 14, right: 14 })
          .backgroundColor(Color.Transparent).onClick(() => { this.setQuickStrip('none'); item.action(); })
      }, (item: ReaderSettingOption) => item.label)
    }
    .width(184).padding(4).borderRadius(16).backgroundBlurStyle(BlurStyle.COMPONENT_THIN, {
      colorMode: this.hud().dark ? ThemeColorMode.DARK : ThemeColorMode.LIGHT
    })
    .backgroundColor(this.hud().surface).border({ width: 1, color: this.hud().border })
    .margin({ top: 56, right: 12 })
    .transition(TransitionEffect.translate({ y: -5 }).combine(TransitionEffect.opacity(0))
      .animation({ duration: 160, curve: Curve.EaseOut }))
  }

  @Builder
  private pageActionsPanel() {
    Stack({ alignContent: this.centerSettingsSheet ? Alignment.Center : Alignment.Bottom }) {
      Column().width('100%').height('100%').backgroundColor('#80000000')
        .onClick(() => { this.pageActionIndex = -1; })
      Column() {
        this.readerSheetHandle(() => { this.pageActionIndex = -1; })
        Row({ space: 8 }) {
          ForEach(['设为封面', '复制到剪贴板', '分享', '保存'], (title: string, index: number) => {
            Button({ type: ButtonType.Normal }) {
              Column({ space: 6 }) {
                Image(index === 0 ? $r('app.media.reader_action_photo') :
                  index === 1 ? $r('app.media.reader_action_content_copy') :
                  index === 2 ? $r('app.media.reader_action_share') : $r('app.media.reader_action_save'))
                  .width(24).height(24).fillColor(this.themeSubtext).accessibilityLevel('no')
                Text(title).fontSize(12).fontColor(this.themeSubtext).textAlign(TextAlign.Center).wordBreak(WordBreak.BREAK_WORD)
              }.width('100%')
            }
            .layoutWeight(1).constraintSize({ minHeight: 64 }).padding(2).backgroundColor(Color.Transparent)
            .accessibilityText(title)
            .onClick(() => this.runPageAction(index))
          }, (title: string) => title)
        }
        .width('100%').padding({ left: 16, right: 16, bottom: 14 })
      }
      .width(this.centerSettingsSheet ? 'calc(100% - 32vp)' : '100%').constraintSize({ maxWidth: 520 })
      .backgroundColor(this.themeBg).translate({ y: this.sheetDrag })
      .transition(this.centerSettingsSheet ? panelMotion() : bottomSheetMotion())
      .borderRadius(this.centerSettingsSheet ? 24 : { topLeft: 26, topRight: 26 })
      .onClick(() => {})
    }.width('100%').height('100%')
  }

  build() {
    Stack() {
      Stack({ alignContent: Alignment.Bottom }) {
        Column() {
          if (!this.loading && this.missingPages > 0) {
            Text(localComicKey(this.mangaId) ?
              `有 ${this.missingPages} 页本地文件缺失或损坏，可在「更多 → 数据与存储」重新导入原文件` :
              `有 ${this.missingPages} 页离线文件缺失或损坏，联网后可重新下载本章`)
              .fontSize(13)
              .fontColor(this.readerBackground === '#FFFFFF' ? '#92400E' : '#FDE68A')
              .textAlign(TextAlign.Center)
              .padding({ left: 12, right: 12, top: 8, bottom: 8 })
              .borderRadius(8)
              .backgroundColor('#33F59E0B')
              .margin({ bottom: 12 })
          }
          if (this.loading) {
            LoadingProgress().width(40).height(40)
              .color(this.readerBackground === '#FFFFFF' ? '#6750A4' : '#D0BCFF')
              .accessibilityText('正在加载章节')
          } else if (this.errorMessage.length > 0) {
            Scroll() {
              Text(`加载失败：${this.errorMessage}`)
                .width('100%').padding(24).wordBreak(WordBreak.BREAK_ALL)
                .fontColor(this.readerBackground === '#FFFFFF' ? '#B3261E' : '#FCA5A5')
                .textAlign(TextAlign.Center)
            }.width('100%').constraintSize({ maxHeight: '70%' })
            Button('重试当前章节').margin({ top: 8 }).onClick(() => { this.retryOpeningChapter(); })
          } else if (this.pages.length === 0) {
            Column() {
              Text('没有图片').fontSize(18).fontColor(this.readerBackground === '#FFFFFF' ? '#111827' : '#F9FAFB')
              Text('请在漫画详情页刷新章节，或检查来源是否可用。')
                .fontSize(14)
                .fontColor(this.readerBackground === '#FFFFFF' ? '#4B5563' : '#9CA3AF')
                .margin({ top: 10 })
                .textAlign(TextAlign.Center)
              Button('重试当前章节').margin({ top: 12 }).onClick(() => { this.retryOpeningChapter(); })
            }
            .width('100%')
            .height('100%')
            .padding({ left: 24, right: 24 })
            .justifyContent(FlexAlign.Center)
          } else {
            Stack() {
              this.readerContent()
            }
            .width('100%')
            .layoutWeight(1)
            .clip(true)
            .onAreaChange((_: Area, area: Area) => this.updatePageViewport(Number(area.width), Number(area.height)))
            .parallelGesture(GestureGroup(GestureMode.Parallel,
              PinchGesture({ fingers: 2 })
                .onActionStart((event: GestureEvent) => this.beginPinch(event))
                .onActionUpdate((event: GestureEvent) => this.updatePinch(event))
                .onActionEnd(() => this.finishPinch())
                .onActionCancel(() => this.finishPinch()),
              PanGesture({ fingers: 1, direction: PanDirection.Horizontal })
                .onActionStart(() => { this.panStartX = this.zoomX; })
                .onActionUpdate((event: GestureEvent) => {
                  if (isContinuousReaderMode(this.readerMode) && this.zoomScale > 1 && !this.pinchingReader &&
                    !this.settingsOpen && !this.chapterTransition) this.clampZoomOffset(this.panStartX + event.offsetX, 0);
                })
            ))
          }
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .backgroundColor(this.readerBackground)
        .padding(this.readerContentInsets())
        .id('reader-chapter-content')
        .onTouch((event: TouchEvent) => {
          if (event.type === TouchType.Down) {
            this.contentTouchConsumed = event.touches.length > 1;
            this.hideTapGuide();
          } else if (event.type === TouchType.Cancel) {
            this.contentTouchConsumed = true;
          }
        })
        .grayscale(this.readerFilter.grayscale ? 1 : 0)
        .invert(this.readerFilter.inverted ? 1 : 0)
        .onAreaChange((_: Area, area: Area) => {
          this.contentWidth = Number(area.width);
          this.contentHeight = Number(area.height);
          this.centerSettingsSheet = this.contentWidth >= 600;
        })
        .parallelGesture(GestureGroup(GestureMode.Exclusive,
          LongPressGesture().onAction((event: GestureEvent) => {
            if (this.contentTouchConsumed) return;
            if (!isContinuousReaderMode(this.readerMode)) {
              this.showPageCoverAction(this.currentPage);
              return;
            }
            const finger = event.fingerList[0];
            if (!finger) return;
            const insets = this.readerContentInsets();
            const x = finger.localX - Number(insets.left ?? 0);
            const y = finger.localY - Number(insets.top ?? 0);
            const center = this.pageViewportWidth / 2;
            const position = this.continuousPages.getData(this.continuousScroller.getItemIndex(
              center + (x - center - this.zoomX) / this.zoomScale, y / this.zoomScale));
            if (position?.chapterId === this.chapterId) this.showPageCoverAction(position.index);
          }),
          TapGesture({ count: 2, distanceThreshold: 8 }).onAction((event: GestureEvent) => this.togglePageZoom(event)),
          TapGesture({ distanceThreshold: 8 }).onAction((event: GestureEvent) => this.handleContentTap(event))
        ))
        .enabled(!this.chapterTransition)
        .accessibilityLevel(this.chapterTransition ? 'no-hide-descendants' : 'auto')
        if (this.chapterTransition) this.chapterTransitionContent()
      }
      .width('100%').height('100%')

      if (this.readerFilter.enabled) {
        Rect()
          .width('100%').height('100%')
          .fill(`#${(this.readerFilter.color >>> 0).toString(16).padStart(8, '0')}`)
          .blendMode(READER_FILTER_BLEND[this.readerFilter.mode], BlendApplyType.OFFSCREEN)
          .hitTestBehavior(HitTestMode.None)
          .accessibilityLevel('no')
      }

      if (this.customBrightness && this.brightnessValue < 0) {
        Rect().width('100%').height('100%').fill('#000000')
          .opacity(-this.brightnessValue / 100).hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
      }

      if (this.flashOverlay) {
        Rect().width('100%').height('100%').fill(this.flashOverlay)
          .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
      }

      if (this.tapGuideRegions.length > 0) {
        Stack({ alignContent: Alignment.TopStart }) {
          ForEach(this.tapGuideRegions, (region: ReaderTapRegion) => {
            Stack() {
              if (region.label) {
                Text(region.label).fontSize(13).fontColor(Color.White)
                  .backgroundColor('#B3141217').borderRadius(8).padding({ left: 5, right: 5, top: 3, bottom: 3 })
              }
            }
            .width(`${region.width * 100}%`).height(`${region.height * 100}%`)
            .position({ left: `${region.left * 100}%`, top: `${region.top * 100}%` })
            .backgroundColor(region.direction < 0 ? '#800B3B6C' : region.direction > 0 ? '#80265F54' : '#80604688')
          }, (region: ReaderTapRegion) => `${region.left}:${region.top}`)
        }
        .width('100%').height('100%').padding(this.readerContentInsets())
        .hitTestBehavior(HitTestMode.None).accessibilityLevel('no-hide-descendants')
        .transition(TransitionEffect.opacity(0).animation({ duration: 180, curve: Curve.EaseOut }))
      }

      if (this.readerHudVisible()) {
        Column() {
          this.readerTopControls()
          Blank().layoutWeight(1).hitTestBehavior(HitTestMode.None)
          if (!this.chapterTransition) this.readerBottomControls()
        }
        .width('100%').height('100%')
        .padding({
          top: Math.max(this.hudTopInset, Number(this.readerHudInsets().top ?? 0), Number(this.cutoutInsets.top ?? 0)) + 4,
          bottom: Math.max(this.hudBottomInset, Number(this.readerHudInsets().bottom ?? 0)) + 6,
          left: Number(this.readerHudInsets().left ?? 0) + 10,
          right: Number(this.readerHudInsets().right ?? 0) + 10
        })
        .hitTestBehavior(HitTestMode.Transparent)
        .transition(TransitionEffect.opacity(0).animation({ duration: 180, curve: Curve.EaseOut }))
      }
      if (this.controlsVisible && !this.settingsOpen && !this.chapterDrawerOpen && this.pageActionIndex < 0 &&
        !this.webAddress && !this.chapterTransition && this.quickStrip === 'none' && this.usesVerticalNavigator()) {
        Stack({ alignContent: this.verticalNavigator.onLeft ? Alignment.BottomStart : Alignment.BottomEnd }) {
          Column({ space: 4 }) {
            ForEach([this.canStepChapter('previous')], (enabled: boolean) => {
              this.readerAction({ icon: 'prevCh', label: '上一话', enabled,
                action: () => this.goToRelativeChapter('previous'), size: 20, width: 40, rotation: 90 })
            }, (enabled: boolean) => String(enabled))
            if (this.restored && !this.loading && this.pages.length > 1) {
              Column() {
                Text(`${this.pageSliderPreview || this.currentPage + 1}`).fontSize(12).fontColor(this.hud().text)
                Slider({ value: this.pageSliderPreview || this.currentPage + 1, min: 1, max: this.pages.length, step: 1,
                  direction: Axis.Vertical, reverse: true })
                  .layoutWeight(1)
                  .margin({ top: 8, bottom: 8 })
                  .showTips(true)
                  .trackColor(this.hud().trackRest).selectedColor(this.hud().accent).blockColor(this.hud().accent)
                  .accessibilityText('跳到本章页码')
                  .onClick((event: ClickEvent) => {
                    const height = Number(event.target.area.height);
                    if (height <= 0 || height > 24) return;
                    const fraction = Math.max(0, Math.min(1, 1 - event.y / height));
                    this.seekPage(Math.round(fraction * (this.pages.length - 1)));
                    this.scheduleAutoHide();
                  })
                  .onChange((value: number, mode: SliderChangeMode) => this.handlePageSlider(value, mode))
                  .onTouch((event: TouchEvent) => {
                    if (event.type === TouchType.Cancel) this.pageSliderPreview = 0;
                  })
                Text(`${this.effectivePageCount()}`).fontSize(12).fontColor(this.hud().text)
              }.layoutWeight(1).width('100%').padding({ top: 16, bottom: 16 })
                .backgroundColor(this.hud().surface).borderRadius(24)
            } else {
              Blank().layoutWeight(1).hitTestBehavior(HitTestMode.None)
            }
            ForEach([this.canStepChapter('next')], (enabled: boolean) => {
              this.readerAction({ icon: 'nextCh', label: '下一话', enabled,
                action: () => this.goToRelativeChapter('next'), size: 20, width: 40, rotation: 90 })
            }, (enabled: boolean) => String(enabled))
          }
          .height(`${this.verticalNavigator.height}%`)
          .padding({ top: this.centerSettingsSheet ? 24 : 8, bottom: this.centerSettingsSheet ? 24 : 8 })
          .width(48)
          .margin({ left: 8, right: 8 })
        }.width('100%').height('100%').padding({
          top: 56 + Number(this.readerHudInsets().top ?? 0), bottom: 48 + Number(this.readerHudInsets().bottom ?? 0),
          left: this.readerHudInsets().left, right: this.readerHudInsets().right
        })
          .hitTestBehavior(HitTestMode.Transparent)
      }
      if (!this.controlsVisible && !this.settingsOpen && !this.chapterTransition && this.pageActionIndex < 0 &&
        this.showPageNumber && this.effectivePageCount() > 0) {
        Column() {
          Text(`${this.pageRange()} / ${this.effectivePageCount()}`)
            .fontSize(11).fontWeight(FontWeight.Medium).fontColor('#FFFFFF')
            .textShadow({ radius: 3, color: '#F0000000', offsetY: 1 })
            .margin({ bottom: 5 + Number(this.readerHudInsets().bottom ?? 0) })
            .accessibilityText(`第 ${this.pageRange()} / ${this.effectivePageCount()} 页`)
        }
        .width('100%').height('100%')
        .justifyContent(FlexAlign.End)
        .hitTestBehavior(HitTestMode.None)
      }
      if (this.privateReading) {
        Row() {
          Text('无痕阅读')
            .fontSize(12)
            .fontColor(this.hud().text)
            .backgroundColor(this.hud().surface)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .borderRadius(8)
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .position({ x: 0, y: '9%' })
        .hitTestBehavior(HitTestMode.None)
      }
      if (this.controlsVisible && this.quickStrip === 'chapterLink') {
        Stack({ alignContent: Alignment.TopEnd }) {
          this.chapterLinkBubble()
        }.width('100%').height('100%').padding(this.readerHudInsets()).hitTestBehavior(HitTestMode.Transparent)
      }
      if ((!this.readerHudVisible() || this.chapterDrawerOpen) &&
        (!this.readerFullscreen || this.settingsOpen || this.chapterDrawerOpen || this.pageActionIndex >= 0 ||
          this.webAddress)) {
        Column().width('100%').height(this.topInset).backgroundColor(this.readerTopBarColor())
          .position({ left: 0, top: 0 }).hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
        Column().width('100%').height(this.bottomInset).backgroundColor(this.readerBottomBarColor())
          .position({ left: 0, bottom: 0 }).hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
      }
      if (this.chapterDrawerOpen) this.chapterDrawer()
      if (this.settingsOpen) this.settingsPanel()
      if (this.pageActionIndex >= 0) this.pageActionsPanel()
      if (this.webAddress) this.chapterWebPage()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.readerBackground)
  }
}
