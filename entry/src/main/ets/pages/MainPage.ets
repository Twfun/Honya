import { HomeTabIcon, HomeTabIconMotion } from './components/HomeTabIcon';
import { EmptyStateFace } from './components/EmptyStateFace';
import { DetailCoverStatus, EMPTY_DETAIL_COVER_STATUS, DetailCoverArtwork } from './components/DetailCoverBackdrop';
import { SearchKeyboardAvoidance } from './components/SearchKeyboardAvoidance';
import { SHEET_EXIT_MS, SHEET_RESIZE_MOTION, TAB_MOTION_MS, bottomSheetMotion, pageMotion, searchMotion, sheetContainerMotion,
  sheetMaskMotion, tabContentOffset } from './components/PageMotion';
import { AnimatorResult, RectShape, uiMaterial } from '@kit.ArkUI';
import { showPageAlert, openPageDialog, hasPageDialog, sheetCloseIcon } from './components/PageDialogs';
import { common } from '@kit.AbilityKit';
import { decodeChapterPrefs } from '../core/library/ChapterFlags';
import { continueChapter } from '../core/reader/ChapterNavigation';
import { filterExcludedScanlators } from '../core/library/ScanlatorFilter';
import type { BackupTracking } from '../core/backup/BackupCodec';
import { LibraryStatsPage } from './LibraryStatsPage';
import { ManwaCoverImage } from './components/ManwaCoverImage';
import { isManwaCoverUri } from '../core/source/ManwaPageFormat';
import { bundleManager } from '@kit.AbilityKit';
import { mangaUpdatesRuntime } from '../core/tracking/MangaUpdatesRuntime';
import { libraryRuntime } from '../core/data/LibraryRuntime';
import { appLock } from '../core/data/AppLock';
import {
  AppDatePreferences, AppTimeFormat, appTimeFormatter, formatAppDate, publishWindowMetrics, readAppDatePreferences,
  readAppTimeFormat, setNavigationTabBarVisible
} from '../core/data/AppearancePreferences';
import { TabletUiMode, readableThemeAccent, resolveTabletUi } from '../core/data/ThemePalette';
import { screenPrivacy } from '../core/data/ScreenPrivacy';
import { runManualUpdateCheck } from '../core/data/ForegroundUpdateCheck';
import { createLibraryUpdater, updatesPreferences } from '../core/data/UpdatesPreferences';
import { downloadRuntime } from '../core/reader/DownloadRuntime';
import { ReaderPage } from './ReaderPage';
import { MangaDetailsPage } from './MangaDetailsPage';
import { BrowsePage } from './BrowsePage';
import { GlobalSearchPage } from './GlobalSearchPage';
import { DownloadQueuePage } from './DownloadQueuePage';
import { SettingsPage } from './SettingsPage';
import { UpdatesPage } from './UpdatesPage';
import { BackupRestorePage } from './BackupRestorePage';
import { LibraryRepository, MANGA_UPDATES_TRACKER_ID, ShelfFilter, ShelfFilters, nextCategoryId } from '../core/library/LibraryRepository';
import {
  CategorySortMode, DEFAULT_SORT_FLAGS, SORT_DIRECTIONS, SORT_TYPES,
  SortDirectionOption, SortTypeOption, decodeSortMode, setSortMode, sortManga, sortModeHint
} from '../core/library/CategorySortMode';
import { isValidFlags } from '../core/library/CategoryFlags';
import { DownloadTask, LibraryCategory, MangaBackupDetails, MangaSortMeta, MangaSummary, OfflineSource, ReadingHistoryItem, UpdateScheduleState } from '../core/domain/Models';
import { SourceCatalogEntry } from '../core/source/SourceCatalog';
import { sourceRuntime } from '../core/source/SourceRuntime';
import { backDispatcher } from '../core/navigation/BackDispatcher';
import preferences from '@ohos.data.preferences';

const HOME_TAB_HEIGHT: number = 56;
const HOME_TAB_BOTTOM_MARGIN: number = 4;
const LIGHT_MORE_BG: string = '#F2F3F5';

type MorePanelPage = 'settings' | 'downloads' | 'categories' | 'stats' | 'help';

const SHELF_FILTER_KEYS: string[] = [
  'pref_filter_library_downloaded_v2', 'pref_filter_library_unread_v2', 'pref_filter_library_started_v2',
  'pref_filter_library_bookmarked_v2', 'pref_filter_library_completed_v2', 'pref_filter_library_interval_custom',
  `pref_filter_library_tracked_${MANGA_UPDATES_TRACKER_ID}_v2`
];
const SHELF_FILTER_LABELS: string[] = ['已下载', '未读', '阅读过', '已添加书签', '已完结', '自定义更新间隔', '已绑定进度记录'];
const SHELF_DISPLAY_MODES: string[] = ['COMPACT_GRID', 'COMFORTABLE_GRID', 'COVER_ONLY_GRID', 'LIST'];
const SHELF_DISPLAY_LABELS: string[] = ['紧凑网格', '松散网格', '封面网格', '列表'];

interface HistoryDisplayRow {
  readonly item: ReadingHistoryItem;
  readonly heading: string;
  readonly time: string;
  readonly manga?: MangaSummary;
}

function historyTrackingKey(track: BackupTracking): string {
  const media = track.mediaId && track.mediaId !== '0' ? track.mediaId : String(track.mediaIdInt);
  return track.syncId > 0 && /^[1-9][0-9]*$/.test(media) ? `${track.syncId}:${media}` : '';
}

@Entry
@Component
struct MainPage {
  @StorageProp('appLockBlocked') private appLockBlocked: boolean = true;
  @StorageProp('appLockBusy') private appLockBusy: boolean = false;
  @StorageProp('appLockError') private appLockError: string = '';
  @StorageProp('appKeyboardVisible') private keyboardVisible: boolean = false;
  @StorageProp('appTopInset') private topInset: number = 0;
  @StorageProp('detailCoverStatus') private detailCoverStatus: DetailCoverStatus = EMPTY_DETAIL_COVER_STATUS;
  @StorageProp('appBottomInset') private bottomInset: number = 0;
  @StorageProp('appThemeBg') private themeBg: string = '#FFFBFE';
  @StorageProp('appThemeShellBg') private themeShellBg: string = '#FFFBFE';
  @StorageProp('appThemeCardBg') private themeCardBg: string = '#F3EDF7';
  @StorageProp('appThemePreset') private themePreset: string = 'default';
  @StorageProp('appThemeDark') private themeDark: boolean = false;
  @StorageProp('appThemeNavBg') private themeNavBg: string = '#EEF2F8';
  @StorageProp('appThemePrimary') private themePrimary: string = '#6750A4';
  @StorageProp('appThemePrimaryContainer') private themePrimaryContainer: string = '#EADDFF';
  @StorageProp('appThemeText') private themeText: string = '#1D1B20';
  @StorageProp('appThemeSubtext') private themeSubtext: string = '#49454F';
  @StorageProp('appThemeDivider') private themeDivider: string = '#E6E0E9';
  @StorageProp('appTabletUiMode') @Watch('onTabletUiModeChanged') private appTabletUiMode: string = 'automatic';
  @StorageProp('incognitoMode') private incognitoMode: boolean = false;
  @StorageProp('pref_showUpdatesCountBadge') private showUpdatesCountBadge: boolean = false;
  @State private mangaList: MangaSummary[] = [];
  @State private searchQuery: string = '';
  @State private shelfSearchOpen: boolean = false;
  private readonly shelfSearchKeyboard: SearchKeyboardAvoidance = new SearchKeyboardAvoidance();
  @State @Watch('onShelfGlobalSearchClosed') private shelfGlobalSearchOpen: boolean = false;
  @State private shelfFilterOpen: boolean = false;
  @State private shelfFilterTab: number = 0;
  @State private downloadedOnly: boolean = false;
  @State private shelfFilters: ShelfFilters = {
    downloaded: 'DISABLED', unread: 'DISABLED', started: 'DISABLED',
    bookmarked: 'DISABLED', completed: 'DISABLED', customInterval: 'DISABLED', mangaUpdates: 'DISABLED'
  };
  @State private showMangaUpdatesFilter: boolean = false;
  @State private showCustomIntervalFilter: boolean = false;
  @State private shelfFiltersBusy: boolean = true;
  @State private checkingShelf: boolean = false;
  @State private shelfShowCategoryTabs: boolean = true;
  @State private shelfShowCounts: boolean = false;
  @State private shelfTabCounts: Map<string, number> = new Map<string, number>();
  @State private shelfTotalCount: number = -1;
  @State private shelfContinueEnabled: boolean = false;
  @State private shelfShowUnreadBadge: boolean = true;
  @State private shelfShowLocalBadge: boolean = false;
  @State private shelfShowLanguageBadge: boolean = false;
  @State private shelfColumnsSetting: number = 0;
  @State private shelfFallbackSortFlags: string = DEFAULT_SORT_FLAGS;
  @State private shelfSourceLangs: Map<string, string> = new Map<string, string>();
  @State private openingShelfChapter: boolean = false;
  @State private shelfDisplayMode: string = 'COMPACT_GRID';
  @State @Watch('syncBrowseNavigationBars') private homeNavigationRail: boolean = false;
  private readonly homeBarMaterial: uiMaterial.ImmersiveMaterial = new uiMaterial.ImmersiveMaterial({
    style: uiMaterial.ImmersiveStyle.THIN, applyShadow: true, interactive: false
  });
  private lastShellWidth: number = 0;
  private lastShellHeight: number = 0;
  @State private shelfGridColumns: number = 3;
  @State private shelfLayoutBusy: boolean = true;
  @State private shelfLoading: boolean = true;
  @State private shelfReadFailed: boolean = false;
  private shelfResultScope: string = '';
  private shelfRefreshRequest: number = 0;
  @State private categories: LibraryCategory[] = [];
  @State private activeCategoryId: string = '';
  private categoryScroller: Scroller = new Scroller();
  @State private categoryAddExpanded: boolean = true;
  @State @Watch('onMorePanelVisibilityChanged') private manageOpen: boolean = false;
  @State private selectingShelf: boolean = false;
  @State private selectedShelfIds: string[] = [];
  private lastShelfSelectionCategory?: string;
  @State private savingShelfCategory: boolean = false;
  @State private shelfCategoryNotice: string = '';
  @State private renamingCategoryId: string = '';
  @State private createCategoryOpen: boolean = false;
  private createCategoryDialogId: number = -1;
  @State private newCategoryName: string = '';
  @State private createCategoryHint: string = '';
  @State private categoryHint: string = '';
  @State private editingFlagsId: string = '';
  @State private sortTypeDraft: string = '';
  @State private sortDirectionDraft: string = '';
  @State private flagsHint: string = '';
  @State private advancedFlagsDraft: string = '';
  @State private readerOpen: boolean = false;
  @State @Watch('onDetailsClosed') private detailsOpen: boolean = false;
  @State private readerTitle: string = '';
  @State private selectedMangaId: string = '';
  @State private selectedMangaSourceId: string = '';
  @State private selectedMangaDetails: MangaBackupDetails | undefined = undefined;
  @State private selectedMangaCover: string = '';
  @State private selectedChapterId: string = '';
  @State private detailsChapterScrollIndex: number = 0;
  @State private detailMigrationOpen: boolean = false;
  @State private migrationReaderOpen: boolean = false;
  @State private migrationMangaId: string = '';
  @State private migrationChapterId: string = '';
  @State private migrationReaderTitle: string = '';

  @State private historyReadError: string = '';
  @State private historyLoaded: boolean = false;
  @State private historyList: ReadingHistoryItem[] = [];
  @State private historyFavoriteSaving: string = '';
  @State private historyFavoriteCategories: LibraryCategory[] = [];
  @State private historyFavoriteSelection: string[] = [];
  private historyFavoriteDialog = -1;
  private historyManga: Map<string, MangaSummary> = new Map();
  @State private visibleHistory: HistoryDisplayRow[] = [];
  @State private historySearchOpen: boolean = false;
  private readonly historySearchKeyboard: SearchKeyboardAvoidance = new SearchKeyboardAvoidance();
  @State private historyQuery: string = '';
  @State private historyNotice: string = '';
  private historyTimeFormat: AppTimeFormat = AppTimeFormat.FollowLanguage;
  private historyDatePreferences: AppDatePreferences = new AppDatePreferences();
  @State private resetMangaHistory: boolean = false;
  private historyDeleteDialogId: number = -1;
  private historyDeleteTarget?: ReadingHistoryItem;
  @State @Watch('onMorePanelVisibilityChanged') private statsOpen: boolean = false;
  @State private downloadQueueSubtitle: string = '';
  private downloadSubtitleTimer?: number;
  private downloadSubtitleRequest: number = 0;
  private downloadSubtitleApplied: number = 0;
  @State @Watch('onDownloadsOpenChanged') private downloadsOpen: boolean = false;
  @State @Watch('onMorePanelVisibilityChanged') private settingsOpen: boolean = false;
  @State private settingsSection: string = '';
  @State private morePanelPage: MorePanelPage = 'settings';
  @State @Watch('onMorePanelVisibilityChanged') private moreHelpOpen: boolean = false;
  @State private morePanelMounted: boolean = false;
  @State private morePanelClosing: boolean = false;
  @State private pickBackupOnOpen: boolean = false;
  @State @Watch('onBackupClosed') private backupOpen: boolean = false;
  @State private updatesOpen: boolean = false;
  @State private offlineSources: OfflineSource[] = [];
  @State private catalogEntries: SourceCatalogEntry[] = [];
  @State private offlineOpen: boolean = false;
  @State private mappingFor: string = '';
  @State private mappingHint: string = '';
  @State @Watch('onActiveTabChanged') private activeTab: number = 0;
  @State @Watch('animateHomeTabIcons') private highlightedHomeTab: number = 0;
  private homeTabIconSelection: number = 0;
  private readonly homeTabIconMotion: HomeTabIconMotion[] = [
    new HomeTabIconMotion(true), new HomeTabIconMotion(), new HomeTabIconMotion(),
    new HomeTabIconMotion(), new HomeTabIconMotion()
  ];
  @State private homeTabHighlightPosition: number = 0;
  @State private homeTabItemWidth: number = 0;
  private homeTabHighlightAnimator?: AnimatorResult;
  private homeTabHighlightTarget: number = 0;
  private homeTabDragOrigin: number = -1;
  private homeTabDragPressY: number = HOME_TAB_HEIGHT / 2;
  private homeTabDragCanDrop: boolean = false;
  private homeTabDropTarget: number = -1;
  private homeTabDropGuardUntil: number = 0;
  @State private incomingHomeTab: number = -1;
  @State private outgoingHomeTab: number = -1;
  @State private homeTabProgress: number = 1;
  @State private homeFaceVisits: number[] = [0, 0, 0, 0, 0];
  private readonly homeTabsController: TabsController = new TabsController();
  private homeTabTransitionRequest: number = 0;
  @State @Watch('syncBrowseNavigationBars') private sourceBrowseOpen: boolean = false;
  @State @Watch('syncBrowseNavigationBars') private browseGlobalSearchOpen: boolean = false;
  private homeShellVisible: boolean = true;

  onBackPress(): boolean {
    if (this.appLockBlocked) return false;
    if (this.morePanelMounted && this.morePanelClosing) return true;
    if (this.migrationReaderOpen) {
      if (!backDispatcher.dispatch(['reader'])) this.migrationReaderOpen = false;
      this.refreshHistory();
      this.refreshLibrary();
      return true;
    }
    if (this.detailMigrationOpen) {
      if (!backDispatcher.dispatch(['detailMigrationSearch'])) this.detailMigrationOpen = false;
      this.refreshLibrary();
      return true;
    }
    if (this.readerOpen) {
      if (!backDispatcher.dispatch(['reader'])) this.readerOpen = false;
      this.refreshHistory();
      this.refreshLibrary();
      return true;
    }
    if (this.shelfGlobalSearchOpen) {
      if (!backDispatcher.dispatch(['shelfGlobalSearch'])) this.shelfGlobalSearchOpen = false;
      this.refreshLibrary();
      return true;
    }
    if (this.detailsOpen) {
      if (!backDispatcher.dispatch(['mangaDetails'])) this.detailsOpen = false;
      return true;
    }
    if (this.backupOpen) { return backDispatcher.dispatch(['backup']); }
    if (this.createCategoryOpen) { this.closeCategoryEditor(); return true; }
    if (this.manageOpen) { this.closeCategoryManager(); return true; }
    if (this.settingsOpen) {
      if (!backDispatcher.dispatch(['settings'])) this.settingsOpen = false;
      return true;
    }
    if (this.statsOpen) { this.statsOpen = false; return true; }
    if (this.downloadsOpen) { this.downloadsOpen = false; return true; }
    if (this.moreHelpOpen) { this.moreHelpOpen = false; return true; }
    if (this.activeTab === 1 && backDispatcher.dispatch(['updates'])) return true;
    if (this.activeTab === 2 && this.historySearchOpen) { this.closeHistorySearch(); return true; }
    if (this.activeTab === 3 && backDispatcher.dispatch(['sourceBrowse', 'globalSearch', 'browse'])) return true;
    if (this.offlineOpen) { this.offlineOpen = false; return true; }
    if (this.selectingShelf) { this.cancelShelfSelection(); return true; }
    if (this.shelfSearchOpen) { this.closeShelfSearch(); return true; }
    if (this.shelfFilterOpen) { this.shelfFilterOpen = false; return true; }
    if (this.activeTab !== 0 || this.incomingHomeTab >= 0) {
      this.homeTabsController.changeIndex(0);
      return true;
    }
    return false;
  }

  aboutToAppear(): void {
    this.loadShelfLayout();
    this.loadShelfFilters();
    libraryRuntime.waitUntilReady().then(() => {
      this.refreshLibrary();
      this.refreshHistory();
      this.refreshCategories();
      this.refreshOfflineSources();
    });
    sourceRuntime.waitUntilReady().then(() => this.refreshShelfSourceLangs()).catch(() => {});
  }

  private async refreshShelfSourceLangs(): Promise<void> {
    try {
      const list = await sourceRuntime.getCatalog().list(false);
      const next = new Map<string, string>();
      for (const item of list) {
        if (item.lang) next.set(item.sourceId, item.lang.toUpperCase());
      }
      this.shelfSourceLangs = next;
    } catch (_) {}
  }

  private async loadShelfLayout(): Promise<void> {
    const context = this.getUIContext().getHostContext();
    try {
      if (context) {
        const store = await preferences.getPreferences(context, { name: 'shelf' });
        this.shelfShowCategoryTabs = (await store.get('display_category_tabs', true)) !== false;
        this.shelfShowCounts = (await store.get('display_number_of_items', false)) === true;
        if (this.shelfShowCounts) this.refreshLibrary();
        this.shelfContinueEnabled = (await store.get('display_continue_reading_button', false)) === true;
        this.shelfShowUnreadBadge = (await store.get('display_unread_badge', true)) !== false;
        this.shelfShowLocalBadge = (await store.get('display_local_badge', false)) === true;
        this.shelfShowLanguageBadge = (await store.get('display_language_badge', false)) === true;
        const storedCols = await store.get('pref_library_portrait_columns', 0);
        if (typeof storedCols === 'number' && Number.isInteger(storedCols) && storedCols >= 0 && storedCols <= 10) {
          this.shelfColumnsSetting = storedCols;
        }
        const fallbackSort = await store.get('pref_library_sorting_fallback', DEFAULT_SORT_FLAGS);
        if (typeof fallbackSort === 'string' && fallbackSort.length > 0) {
          this.shelfFallbackSortFlags = fallbackSort;
        }
        const stored = await store.get('pref_display_mode_library', '');
        if (typeof stored === 'string' && SHELF_DISPLAY_MODES.includes(stored)) {
          this.shelfDisplayMode = stored;
        } else {
          const legacy = await store.get('listMode', '');
          if (legacy === true) this.shelfDisplayMode = 'LIST';
          if (legacy === false) this.shelfDisplayMode = 'COMFORTABLE_GRID';
        }
      }
    } catch (_) {
      this.shelfCategoryNotice = '读取书架布局失败';
    } finally {
      this.shelfLayoutBusy = false;
    }
  }

  private async setShelfDisplayMode(mode: string): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (this.shelfLayoutBusy || !context || mode === this.shelfDisplayMode) return;
    this.shelfLayoutBusy = true;
    try {
      const store = await preferences.getPreferences(context, { name: 'shelf' });
      await store.put('pref_display_mode_library', mode);
      await store.flush();
      this.getUIContext().animateTo(SHEET_RESIZE_MOTION, () => { this.shelfDisplayMode = mode; });
    } catch (_) {
      this.shelfCategoryNotice = '保存书架布局失败';
    } finally {
      this.shelfLayoutBusy = false;
    }
  }

  private async setShelfDisplayToggle(key: string, enabled: boolean): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || this.shelfLayoutBusy) return;
    this.shelfLayoutBusy = true;
    try {
      const store = await preferences.getPreferences(context, { name: 'shelf' });
      await store.put(key, enabled);
      await store.flush();
      if (key === 'display_category_tabs') {
        this.shelfShowCategoryTabs = enabled;
      } else if (key === 'display_number_of_items') {
        this.shelfShowCounts = enabled;
        if (enabled) this.refreshLibrary();
      } else if (key === 'display_unread_badge') {
        this.shelfShowUnreadBadge = enabled;
      } else if (key === 'display_local_badge') {
        this.shelfShowLocalBadge = enabled;
      } else if (key === 'display_language_badge') {
        this.shelfShowLanguageBadge = enabled;
        if (enabled) this.refreshShelfSourceLangs();
      } else {
        this.shelfContinueEnabled = enabled;
      }
    } catch (_) {
      this.shelfCategoryNotice = '保存书架布局失败';
    } finally {
      this.shelfLayoutBusy = false;
    }
  }

  private async setShelfColumnsSetting(columns: number): Promise<void> {
    const normalized = Math.max(0, Math.min(10, Math.round(columns)));
    const context = this.getUIContext().getHostContext();
    this.shelfColumnsSetting = normalized;
    if (!context) return;
    try {
      const store = await preferences.getPreferences(context, { name: 'shelf' });
      await store.put('pref_library_portrait_columns', normalized);
      await store.flush();
    } catch (_) {
      this.shelfCategoryNotice = '保存网格列数失败';
    }
  }

  private resolvedShelfColumns(): number {
    return this.shelfColumnsSetting > 0 ? this.shelfColumnsSetting : this.shelfGridColumns;
  }

  private shelfLangBadge(sourceId: string): string {
    return this.shelfSourceLangs.get(sourceId) ?? '';
  }

  private isLocalLibraryManga(item: MangaSummary): boolean {
    return item.sourceId === 'local' || item.id.startsWith('local-cbz-');
  }

  private activeCategorySortMode(): CategorySortMode {
    const category = this.categories.find((c: LibraryCategory): boolean => c.id === this.activeCategoryId);
    return decodeSortMode(category ? category.flags : this.shelfFallbackSortFlags);
  }

  private async applyDirectShelfSort(typeKey: string): Promise<void> {
    const current = this.activeCategorySortMode();
    const isSame = current.type.key === typeKey;
    const nextDir = typeKey === 'random'
      ? 'asc'
      : isSame
        ? (current.direction.key === 'asc' ? 'desc' : 'asc')
        : current.direction.key;
    const category = this.categories.find((c: LibraryCategory): boolean => c.id === this.activeCategoryId);
    if (category) {
      const updated: LibraryCategory = {
        id: category.id,
        name: category.name,
        sortOrder: category.sortOrder,
        backupOrder: category.backupOrder,
        flags: setSortMode(category.flags, typeKey, nextDir)
      };
      try {
        await libraryRuntime.getRepository().saveCategory(updated);
        this.refreshCategories();
        this.refreshLibrary();
      } catch (error) {
        this.shelfCategoryNotice = error instanceof Error ? error.message : '保存排序失败';
      }
      return;
    }
    const nextFlags = setSortMode(this.shelfFallbackSortFlags, typeKey, nextDir);
    this.shelfFallbackSortFlags = nextFlags;
    const context = this.getUIContext().getHostContext();
    if (context) {
      try {
        const store = await preferences.getPreferences(context, { name: 'shelf' });
        await store.put('pref_library_sorting_fallback', nextFlags);
        await store.flush();
      } catch (_) {}
    }
    this.refreshLibrary();
  }

  private async markSelectedShelfRead(read: boolean): Promise<void> {
    if (this.savingShelfCategory || this.selectedShelfIds.length === 0) return;
    this.savingShelfCategory = true;
    const targets = this.selectedShelfIds.slice();
    try {
      const repo = libraryRuntime.getRepository();
      await repo.runInTransaction(async () => {
        for (const mangaId of targets) {
          const chapters = await repo.listChapters(mangaId);
          for (const ch of chapters) {
            if (ch.read !== read) await repo.markChapterRead(ch.id, read);
          }
        }
      });
      this.shelfCategoryNotice = read ? '已将所选作品标为已读' : '已将所选作品标为未读';
      this.cancelShelfSelection();
      this.refreshLibrary();
    } catch (_) {
      this.shelfCategoryNotice = '批量更新阅读状态失败';
    } finally {
      this.savingShelfCategory = false;
    }
  }

  private confirmRemoveSelectedFromShelf(): void {
    if (this.savingShelfCategory || this.selectedShelfIds.length === 0) return;
    const count = this.selectedShelfIds.length;
    showPageAlert(this.getUIContext(), {
      title: '移出书架',
      message: `确定要将选中的 ${count} 部作品移出书架吗？`,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '移出',
        action: () => { this.removeSelectedFromShelf(); }
      }
    });
  }

  private async removeSelectedFromShelf(): Promise<void> {
    if (this.savingShelfCategory || this.selectedShelfIds.length === 0) return;
    this.savingShelfCategory = true;
    const targets = this.selectedShelfIds.slice();
    try {
      const repo = libraryRuntime.getRepository();
      await repo.runInTransaction(async () => {
        for (const mangaId of targets) {
          await repo.setMangaFavorite(mangaId, false);
        }
      });
      this.shelfCategoryNotice = `已将 ${targets.length} 部作品移出书架`;
      this.cancelShelfSelection();
      this.refreshLibrary();
    } catch (_) {
      this.shelfCategoryNotice = '移出书架失败';
    } finally {
      this.savingShelfCategory = false;
    }
  }

  private async openShelfChapter(item: MangaSummary): Promise<void> {
    if (this.openingShelfChapter || this.readerOpen || this.selectingShelf) return;
    this.openingShelfChapter = true;
    try {
      const repository = libraryRuntime.getRepository();
      const result = await Promise.all([
        repository.listChapters(item.id),
        repository.listExcludedScanlators(item.id),
        repository.getChapterFlags(item.id),
        repository.getProgress(item.id)
      ]);
      const chapter = continueChapter(filterExcludedScanlators(result[0], result[1]), result[3]?.chapterId,
        decodeChapterPrefs(result[2]));
      if (this.activeTab !== 0 || this.readerOpen || this.selectingShelf || this.detailsOpen) return;
      if (!chapter) {
        this.shelfCategoryNotice = '没有可阅读的章节';
        return;
      }
      this.selectedMangaId = item.id;
      this.selectedChapterId = chapter.id;
      this.readerTitle = chapter.name;
      this.readerOpen = true;
    } catch (_) {
      if (this.activeTab === 0) this.shelfCategoryNotice = '打开章节失败';
    } finally {
      this.openingShelfChapter = false;
    }
  }

  @Builder
  private shelfContinueButton(item: MangaSummary, size: number) {
    Button() {
      this.shelfToolbarIcon('M8 5V19L19 12Z', '#434754')
    }.width(size).height(size).borderRadius(8).backgroundColor('#E6D9E2FF')
      .accessibilityText('继续阅读').enabled(!this.openingShelfChapter)
      .onClick(() => this.openShelfChapter(item))
  }

  private onBackupClosed(): void {
    if (!this.backupOpen) {
      this.pickBackupOnOpen = false;
      this.refreshCategories();
      this.refreshLibrary();
      this.refreshHistory();
      // A restore may have introduced offline sources (design §10.2 step 5).
      this.refreshOfflineSources();
    }
  }

  @State private selectedMangaFavorite: boolean = false;
  @State private selectedCustomCover: string = '';

  private openDetails(item: MangaSummary): void {
    this.detailsChapterScrollIndex = 0;
    this.selectedMangaFavorite = item.favorite;
    this.selectedMangaSourceId = item.sourceId;
    this.selectedMangaId = item.id;
    this.selectedMangaDetails = item.backupDetails;
    this.selectedMangaCover = item.coverUri ?? '';
    this.selectedCustomCover = item.customCoverUri ?? '';
    this.readerTitle = item.title;
    this.detailsOpen = true;
  }

  private openUpdateDetails(mangaId: string): void {
    libraryRuntime.getRepository().listManga().then((items: MangaSummary[]) => {
      if (!this.updatesOpen || this.readerOpen || this.detailsOpen) return;
      const item = items.find((manga: MangaSummary): boolean => manga.id === mangaId);
      if (item) this.openDetails(item);
    }).catch((error: Error) => console.error(`Update manga load failed: ${error.message}`));
  }

  private onDetailsClosed(): void {
    if (!this.detailsOpen) this.refreshLibrary();
  }

  private onShelfGlobalSearchClosed(): void {
    if (!this.shelfGlobalSearchOpen) this.refreshLibrary();
  }

  private refreshDownloadQueueSubtitle(): void {
    if (this.activeTab !== 4 || this.downloadsOpen) return;
    const request = ++this.downloadSubtitleRequest;
    libraryRuntime.getRepository().listDownloadTasks().then((tasks: DownloadTask[]) => {
      if (request <= this.downloadSubtitleApplied || this.activeTab !== 4 || this.downloadsOpen) return;
      this.downloadSubtitleApplied = request;
      const active = tasks.some(task => task.state === 'queued' || task.state === 'running');
      const paused = tasks.some(task => task.state === 'paused');
      const pending = tasks.filter(task => task.state === 'queued' || task.state === 'running' || task.state === 'paused').length;
      this.downloadQueueSubtitle = active ? `剩余 ${pending} 章` : paused ? `已暂停 • 剩余 ${pending} 章` : '';
    }).catch(() => {});
  }

  aboutToDisappear(): void {
    this.stopDownloadSubtitleRefresh();
    this.homeTabIconMotion.forEach((motion: HomeTabIconMotion): void => motion.stop());
    this.stopHomeTabHighlight();
  }

  private stopDownloadSubtitleRefresh(): void {
    if (this.downloadSubtitleTimer !== undefined) clearInterval(this.downloadSubtitleTimer);
    this.downloadSubtitleTimer = undefined;
    this.downloadSubtitleApplied = ++this.downloadSubtitleRequest;
  }

  private onActiveTabChanged(): void {
    this.highlightedHomeTab = this.activeTab;
    this.syncBrowseNavigationBars();
    this.stopDownloadSubtitleRefresh();
    if (this.activeTab === 4) {
      this.refreshDownloadQueueSubtitle();
      this.downloadSubtitleTimer = setInterval(() => this.refreshDownloadQueueSubtitle(), 1000);
    }
    this.updatesOpen = this.activeTab === 1;
    if (this.activeTab === 2) this.refreshHistory();
    if (this.activeTab === 0) this.refreshLibrary(true);
    else this.cancelShelfSelection();
  }

  private browseOverlayIsVisible(): boolean {
    return this.activeTab === 3 && (this.sourceBrowseOpen || this.browseGlobalSearchOpen);
  }

  private syncBrowseNavigationBars(): void {
    setNavigationTabBarVisible(this.homeShellVisible && this.homeNavigationRail && !this.browseOverlayIsVisible());
  }

  private cancelShelfSelection(): void {
    if (this.savingShelfCategory) return;
    this.selectedShelfIds = [];
    this.lastShelfSelectionCategory = undefined;
    this.selectingShelf = false;
  }

  private selectVisibleShelf(invert: boolean): void {
    if (this.savingShelfCategory) return;
    const visible = this.mangaList.map((item: MangaSummary): string => item.id);
    const current = this.selectedShelfIds;
    const kept = invert ? current.filter((id: string): boolean => !visible.includes(id)) : current;
    this.selectedShelfIds = kept.concat(visible.filter((id: string): boolean => !current.includes(id)));
    this.lastShelfSelectionCategory = undefined;
    if (this.selectedShelfIds.length === 0) this.cancelShelfSelection();
  }

  private closeShelfSearch(): void {
    this.getUIContext().getFocusController().clearFocus();
    this.shelfSearchOpen = false;
    if (this.searchQuery.length > 0) {
      this.searchQuery = '';
      this.refreshLibrary();
    }
  }

  private normalizeShelfFilter(value: string): ShelfFilter {
    if (value === 'ENABLED_IS' || value === 'ENABLED_NOT') return value;
    return 'DISABLED';
  }

  private async loadShelfFilters(): Promise<void> {
    const context = this.getUIContext().getHostContext();
    try {
      if (!context) return;
      const store = await preferences.getPreferences(context, { name: 'shelf' });
      const values = await Promise.all(SHELF_FILTER_KEYS.map((key: string) => store.get(key, 'DISABLED')));
      this.shelfFilters = {
        downloaded: this.normalizeShelfFilter(String(values[0])),
        unread: this.normalizeShelfFilter(String(values[1])),
        started: this.normalizeShelfFilter(String(values[2])),
        bookmarked: this.normalizeShelfFilter(String(values[3])),
        completed: this.normalizeShelfFilter(String(values[4])),
        customInterval: this.normalizeShelfFilter(String(values[5])),
        mangaUpdates: this.normalizeShelfFilter(String(values[6]))
      };
      await libraryRuntime.waitUntilReady();
      this.refreshLibrary();
    } catch (_) {
      this.shelfCategoryNotice = '读取书架筛选失败';
    } finally {
      this.shelfFiltersBusy = false;
    }
  }

  private shelfFilterAt(index: number): ShelfFilter {
    const filters = this.shelfFilters;
    return [filters.downloaded, filters.unread, filters.started, filters.bookmarked, filters.completed, filters.customInterval ?? 'DISABLED',
      filters.mangaUpdates ?? 'DISABLED'][index];
  }

  private hasShelfFilters(): boolean {
    const filters = this.shelfFilters;
    return this.downloadedOnly || filters.downloaded !== 'DISABLED' || filters.unread !== 'DISABLED' ||
      filters.started !== 'DISABLED' || filters.bookmarked !== 'DISABLED' || filters.completed !== 'DISABLED' ||
      (this.showCustomIntervalFilter && (filters.customInterval ?? 'DISABLED') !== 'DISABLED') ||
      (this.showMangaUpdatesFilter && (filters.mangaUpdates ?? 'DISABLED') !== 'DISABLED');
  }

  private shelfFilterLabel(index: number): string {
    const value = index === 0 && this.downloadedOnly ? 'ENABLED_IS' : this.shelfFilterAt(index);
    if (value === 'ENABLED_IS') return '仅匹配';
    if (value === 'ENABLED_NOT') return '排除';
    return '不限';
  }

  private async toggleShelfFilter(index: number): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || this.shelfFiltersBusy || (index === 0 && this.downloadedOnly)) return;
    const current = this.shelfFilterAt(index);
    const next: ShelfFilter = current === 'DISABLED' ? 'ENABLED_IS' : current === 'ENABLED_IS' ? 'ENABLED_NOT' : 'DISABLED';
    this.shelfFiltersBusy = true;
    this.shelfCategoryNotice = '';
    try {
      const store = await preferences.getPreferences(context, { name: 'shelf' });
      await store.put(SHELF_FILTER_KEYS[index], next);
      await store.flush();
      const old = this.shelfFilters;
      this.shelfFilters = {
        downloaded: index === 0 ? next : old.downloaded,
        unread: index === 1 ? next : old.unread,
        started: index === 2 ? next : old.started,
        bookmarked: index === 3 ? next : old.bookmarked,
        completed: index === 4 ? next : old.completed,
        customInterval: index === 5 ? next : old.customInterval,
        mangaUpdates: index === 6 ? next : old.mangaUpdates
      };
      this.refreshLibrary();
    } catch (_) {
      this.shelfCategoryNotice = '保存书架筛选失败';
    } finally {
      this.shelfFiltersBusy = false;
    }
  }

  private showShelfToast(message: string): void {
    this.shelfCategoryNotice = message;
    try {
      this.getUIContext().getPromptAction().showToast({ message });
    } catch (_) {}
  }

  private hasNonLocalShelfSelection(): boolean {
    return this.mangaList.some((item: MangaSummary): boolean =>
      this.selectedShelfIds.includes(item.id) && !this.isLocalLibraryManga(item));
  }

  private async downloadSelectedShelfUnread(): Promise<void> {
    if (this.savingShelfCategory || this.selectedShelfIds.length === 0 || !this.hasNonLocalShelfSelection()) return;
    this.savingShelfCategory = true;
    const targets = this.mangaList.filter((item: MangaSummary): boolean =>
      this.selectedShelfIds.includes(item.id) && !this.isLocalLibraryManga(item));
    let queued = 0;
    let failed = 0;
    try {
      const repo = libraryRuntime.getRepository();
      for (const manga of targets) {
        const chapters = await repo.listChapters(manga.id);
        for (const ch of chapters) {
          if (!ch.read && !ch.downloaded) {
            try {
              await downloadRuntime.enqueueChapter(manga.title, ch);
              queued++;
            } catch (_) {
              failed++;
            }
          }
        }
      }
      if (failed > 0) {
        this.showShelfToast(`已加入 ${queued} 章下载队列，${failed} 章失败`);
      } else if (queued > 0) {
        this.showShelfToast(`已将 ${queued} 个未读章节加入下载队列`);
      } else {
        this.showShelfToast('所选作品没有可下载的未读章节');
      }
      this.cancelShelfSelection();
    } catch (_) {
      this.showShelfToast('批量加入下载失败');
    } finally {
      this.savingShelfCategory = false;
    }
  }

  private migrateSelectedShelf(): void {
    if (this.savingShelfCategory || this.selectedShelfIds.length === 0) return;
    const target = this.mangaList.find((item: MangaSummary): boolean => this.selectedShelfIds.includes(item.id));
    if (!target) return;
    this.selectedMangaId = target.id;
    this.selectedMangaSourceId = target.sourceId;
    this.readerTitle = target.title;
    this.selectedMangaFavorite = target.favorite;
    this.cancelShelfSelection();
    this.detailMigrationOpen = true;
  }

  private openRandomShelfManga(): void {
    this.shelfFilterOpen = false;
    if (this.mangaList.length === 0) {
      this.showShelfToast('当前分类没有可打开的漫画');
      return;
    }
    this.openDetails(this.mangaList[Math.floor(Math.random() * this.mangaList.length)]);
  }

  private async checkShelfUpdates(categoryOnly: boolean = false): Promise<void> {
    this.shelfFilterOpen = false;
    if (this.checkingShelf) return;
    const categoryId = categoryOnly && this.activeCategoryId.length > 0 ? this.activeCategoryId : undefined;
    const categoryName = categoryId
      ? (this.categories.find((c: LibraryCategory) => c.id === categoryId)?.name ?? '当前分类')
      : '当前分类';
    this.checkingShelf = true;
    this.showShelfToast(categoryOnly ? `正在更新分类「${categoryName}」…` : '正在检查书架更新…');
    try {
      await libraryRuntime.waitUntilReady();
      await sourceRuntime.waitUntilReady();
      const repository = libraryRuntime.getRepository();
      const result = await runManualUpdateCheck(repository,
        async () => (await createLibraryUpdater(repository)).check(undefined, categoryId), Date.now(), !categoryOnly);
      this.showShelfToast(result.summary);
      this.refreshLibrary();
    } catch (_) {
      this.showShelfToast('无法检查书架更新');
    } finally {
      this.checkingShelf = false;
    }
  }

  private chooseShelfFilterTab(tab: number): void {
    this.shelfFilterTab = tab;
    if (tab === 1) {
      const category = this.categories.find((item: LibraryCategory): boolean => item.id === this.activeCategoryId);
      if (category && this.editingFlagsId !== category.id) this.startEditFlags(category);
    }
  }

  private tapShelfItem(item: MangaSummary): void {
    if (!this.selectingShelf) {
      this.openDetails(item);
    } else if (!this.savingShelfCategory) {
      this.selectedShelfIds = this.selectedShelfIds.includes(item.id)
        ? this.selectedShelfIds.filter((id: string) => id !== item.id)
        : this.selectedShelfIds.concat(item.id);
      this.lastShelfSelectionCategory = this.selectedShelfIds.length > 0 ? this.activeCategoryId : undefined;
      if (this.selectedShelfIds.length === 0) this.cancelShelfSelection();
    }
  }

  private longPressShelfItem(item: MangaSummary): void {
    if (this.savingShelfCategory) return;
    if (!this.selectingShelf) this.shelfCategoryNotice = '';
    this.selectingShelf = true;
    const ids = this.mangaList.map((manga: MangaSummary): string => manga.id);
    const anchor = this.lastShelfSelectionCategory === this.activeCategoryId
      ? ids.indexOf(this.selectedShelfIds[this.selectedShelfIds.length - 1] ?? '') : -1;
    const target = ids.indexOf(item.id);
    const range = anchor < 0 || target < 0 ? [item.id]
      : ids.slice(Math.min(anchor, target), Math.max(anchor, target) + 1);
    this.selectedShelfIds = this.selectedShelfIds.concat(
      range.filter((id: string): boolean => !this.selectedShelfIds.includes(id)));
    this.lastShelfSelectionCategory = this.activeCategoryId;
  }

  private shelfCategoryDialogId: number = -1;
  private shelfDialogCategories: LibraryCategory[] = [];
  private shelfCategoryMangaIds: string[] = [];
  private shelfMixedCategories: string[] = [];
  @State private shelfCategoryStates: number[] = [];

  private async openShelfCategoryDialog(): Promise<void> {
    if (this.savingShelfCategory || this.shelfCategoryDialogId >= 0 || !this.selectedShelfIds.length) return;
    this.shelfDialogCategories = this.categories.filter((category: LibraryCategory) => category.id !== '0');
    if (!this.shelfDialogCategories.length) {
      showPageAlert(this.getUIContext(), {
        title: '设置分类',
        message: '还没有创建分类。',
        confirm: { value: '编辑分类', action: () => {
          this.cancelShelfSelection();
          this.manageOpen = true;
        } }
      });
      return;
    }
    this.savingShelfCategory = true;
    this.shelfCategoryMangaIds = this.selectedShelfIds.slice();
    try {
      const repository = libraryRuntime.getRepository();
      const links = await Promise.all(this.shelfCategoryMangaIds.map((id: string) => repository.listMangaCategoryIds(id)));
      if (!this.selectingShelf) return;
      this.shelfMixedCategories = this.shelfDialogCategories.filter((category: LibraryCategory): boolean =>
        links.some((ids: string[]): boolean => ids.includes(category.id)) &&
        !links.every((ids: string[]): boolean => ids.includes(category.id))).map((category: LibraryCategory) => category.id);
      this.shelfCategoryStates = this.shelfDialogCategories.map((category: LibraryCategory): number =>
        this.shelfMixedCategories.includes(category.id) ? 2 :
          links.every((ids: string[]): boolean => ids.includes(category.id)) ? 1 : 0);
      this.shelfCategoryDialogId = await openPageDialog(this.getUIContext(), {
        backgroundColor: Color.Transparent, backgroundBlurStyle: BlurStyle.NONE,
        shadow: { radius: 0, offsetX: 0, offsetY: 0, color: Color.Transparent }, cornerRadius: 0,
        builder: () => { this.shelfCategoryDialog(); },
        onDidDisappear: () => { this.shelfCategoryDialogId = -1; }
      });
    } catch (_) {
      this.shelfCategoryNotice = '读取分类失败';
    } finally {
      this.savingShelfCategory = false;
    }
  }

  private closeShelfCategoryDialog(): void {
    this.getUIContext().getPromptAction().closeCustomDialog(this.shelfCategoryDialogId);
  }

  private async saveShelfCategoryDialog(): Promise<void> {
    const repository = libraryRuntime.getRepository();
    const add = this.shelfDialogCategories.filter((_: LibraryCategory, index: number) => this.shelfCategoryStates[index] === 1);
    const remove = this.shelfDialogCategories.filter((_: LibraryCategory, index: number) => this.shelfCategoryStates[index] === 0);
    this.savingShelfCategory = true;
    this.closeShelfCategoryDialog();
    try {
      await repository.runInTransaction(async () => {
        for (const mangaId of this.shelfCategoryMangaIds) {
          const current = await repository.listMangaCategoryIds(mangaId);
          const next = current.filter((id: string) => !remove.some((category: LibraryCategory) => category.id === id));
          for (const category of add) {
            if (!next.includes(category.id)) next.push(category.id);
          }
          if (current.length !== next.length || current.some((id: string) => !next.includes(id))) {
            await repository.setMangaCategories(mangaId, next);
          }
        }
      });
      this.shelfCategoryNotice = '已更新所选漫画的分类';
      this.selectedShelfIds = [];
      this.selectingShelf = false;
      this.refreshLibrary();
    } catch (_) {
      this.shelfCategoryNotice = '保存分类失败';
    } finally {
      this.savingShelfCategory = false;
    }
  }

  @Builder
  private shelfCategoryDialog() {
    Column({ space: 12 }) {
      Text('设置分类').fontSize(22).width('100%')
      Scroll() {
        Column() {
          ForEach(this.shelfDialogCategories, (category: LibraryCategory, index: number) => {
            Row({ space: 16 }) {
              Stack({ alignContent: Alignment.Center }) {
                if (this.shelfCategoryStates[index] !== 0) {
                  SymbolGlyph(this.shelfCategoryStates[index] === 1 ?
                    $r('sys.symbol.checkmark') : $r('sys.symbol.minus'))
                    .fontSize(14).fontColor([Color.White])
                }
              }.width(18).height(18).borderRadius(2)
                .border({ width: 2, color: this.shelfCategoryStates[index] === 0 ? '#49454F' : '#6750A4' })
                .backgroundColor(this.shelfCategoryStates[index] === 0 ? Color.Transparent : '#6750A4')
                .accessibilityLevel('no')
              Text(category.name).fontSize(16).layoutWeight(1)
            }
            .width('100%').constraintSize({ minHeight: 48 })
            .accessibilityText(category.name + ['，未选中', '，已选中', '，部分选中'][this.shelfCategoryStates[index]])
            .onClick(() => {
              const states = this.shelfCategoryStates.slice();
              states[index] = this.shelfMixedCategories.includes(category.id) ?
                (states[index] + 1) % 3 : 1 - states[index];
              this.shelfCategoryStates = states;
            })
          }, (category: LibraryCategory, index: number): string => `${category.id}:${this.shelfCategoryStates[index]}`)
        }
      }.width('100%').constraintSize({ maxHeight: 'calc(100% - 128vp)' })
      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
        Button('编辑').buttonStyle(ButtonStyleMode.TEXTUAL).onClick(() => {
          this.closeShelfCategoryDialog();
          this.cancelShelfSelection();
          this.manageOpen = true;
        })
        Row() {
          Button('取消').buttonStyle(ButtonStyleMode.TEXTUAL).onClick(() => this.closeShelfCategoryDialog())
          Button('确定').buttonStyle(ButtonStyleMode.TEXTUAL).onClick(() => this.saveShelfCategoryDialog())
        }
      }.width('100%')
    }.width('90%').constraintSize({ maxWidth: 560 }).padding(24).borderRadius(28).backgroundColor('#F7F2FA')
  }

  private refreshHistory(): void {
    // Overview, not raw history: upstream's history screen shows one row per manga
    // (its newest chapter), so two chapters of the same manga never both appear.
    const context = this.getUIContext().getHostContext();
    const format = context ? readAppTimeFormat(context).catch(() => this.historyTimeFormat) :
      Promise.resolve(this.historyTimeFormat);
    Promise.all([libraryRuntime.getRepository().listHistoryOverview(Number.MAX_SAFE_INTEGER), format,
      context ? readAppDatePreferences(context).catch(() => this.historyDatePreferences) : Promise.resolve(this.historyDatePreferences),
      libraryRuntime.getRepository().listManga()])
      .then((result: [ReadingHistoryItem[], AppTimeFormat, AppDatePreferences, MangaSummary[]]) => {
        this.historyManga = new Map();
        for (const manga of result[3]) this.historyManga.set(manga.id, manga);
        this.historyTimeFormat = result[1];
        this.historyDatePreferences = result[2];
        this.historyReadError = '';
        this.setHistoryList(result[0]);
      })
      .catch((error: Error) => this.historyReadError = `读取历史失败：${error.message}`)
      .finally(() => { this.historyLoaded = true; });
  }

  private setHistoryList(items: ReadingHistoryItem[]): void {
    this.historyList = items;
    this.filterHistory();
  }

  private filterHistory(): void {
    const query = this.historyQuery.toLowerCase();
    const rows: HistoryDisplayRow[] = [];
    const time = appTimeFormatter(this.historyTimeFormat);
    let previousDay = '';
    for (const item of this.historyList) {
      if (query.length > 0 && !item.mangaTitle.toLowerCase().includes(query)) continue;
      const day = new Date(item.readAt).toDateString();
      rows.push({ item, heading: day === previousDay ? '' : this.historyDateHeading(item.readAt),
        time: time.format(item.readAt), manga: this.historyManga.get(item.mangaId) });
      previousDay = day;
    }
    this.visibleHistory = rows;
  }

  private async addHistoryFavorite(mangaId: string): Promise<void> {
    if (this.historyFavoriteSaving) return;
    const manga = this.historyManga.get(mangaId);
    if (!manga || manga.favorite) return;
    this.historyFavoriteSaving = mangaId;
    this.historyNotice = '';
    try {
      const favorites = await libraryRuntime.getRepository().listManga(undefined, undefined, true);
      const trackingKeys = new Set<string>((manga.backupDetails?.tracking ?? []).map(historyTrackingKey));
      trackingKeys.delete('');
      const duplicates = favorites.filter((item: MangaSummary): boolean => item.id !== mangaId &&
        (item.title.toLowerCase().includes(manga.title.toLowerCase()) ||
          (item.backupDetails?.tracking ?? []).some((track: BackupTracking): boolean =>
            trackingKeys.has(historyTrackingKey(track)))));
      if (duplicates.length === 0) {
        await this.chooseHistoryFavoriteCategory(mangaId);
        return;
      }
      if (hasPageDialog()) {
        this.historyFavoriteSaving = '';
        return;
      }
      let confirmed = false;
      showPageAlert(this.getUIContext(), {
        title: '可能的重复作品',
        message: `书架中已有可能重复的作品「${duplicates[0].title}」。仍要加入书架吗？`,
        primaryButton: { value: '取消', action: () => { this.historyFavoriteSaving = ''; } },
        secondaryButton: { value: '仍然加入', action: () => { confirmed = true; } },
        onDidDisappear: () => {
          if (confirmed) this.chooseHistoryFavoriteCategory(mangaId);
        },
        cancel: () => { this.historyFavoriteSaving = ''; }
      });
    } catch (_) {
      this.historyNotice = '加入书架失败';
      this.historyFavoriteSaving = '';
    }
  }

  private async chooseHistoryFavoriteCategory(mangaId: string): Promise<void> {
    try {
      const repository = libraryRuntime.getRepository();
      this.historyFavoriteCategories = (await repository.listCategories())
        .filter((category: LibraryCategory): boolean => category.id !== '0');
      const preferred = await updatesPreferences.getDefaultCategory();
      if (this.historyFavoriteCategories.length === 0 || preferred === '0' ||
        this.historyFavoriteCategories.some((category: LibraryCategory): boolean => category.id === preferred)) {
        await this.saveHistoryFavorite(mangaId, preferred === '0' || this.historyFavoriteCategories.length === 0 ?
          [] : [preferred]);
        return;
      }
      this.historyFavoriteSelection = await repository.listMangaCategoryIds(mangaId);
      this.historyFavoriteDialog = await openPageDialog(this.getUIContext(), {
        backgroundColor: Color.Transparent, backgroundBlurStyle: BlurStyle.NONE,
        shadow: { radius: 0, offsetX: 0, offsetY: 0, color: Color.Transparent }, cornerRadius: 0,
        builder: () => { this.historyFavoriteCategoryDialog(); },
        onDidDisappear: () => {
          if (this.historyFavoriteDialog >= 0) this.historyFavoriteSaving = '';
          this.historyFavoriteDialog = -1;
        }
      });
    } catch (_) {
      this.historyNotice = '无法选择书架分类';
      this.historyFavoriteSaving = '';
    }
  }

  private closeHistoryFavoriteCategory(save: boolean): void {
    if (this.historyFavoriteDialog < 0) return;
    const dialog = this.historyFavoriteDialog;
    this.historyFavoriteDialog = -1;
    this.getUIContext().getPromptAction().closeCustomDialog(dialog);
    if (save) this.saveHistoryFavorite(this.historyFavoriteSaving, this.historyFavoriteSelection);
    else this.historyFavoriteSaving = '';
  }

  private async saveHistoryFavorite(mangaId: string, categories: string[]): Promise<void> {
    try {
      const repository = libraryRuntime.getRepository();
      await repository.runInTransaction(async () => {
        await repository.setMangaFavorite(mangaId, true);
        await repository.setMangaCategories(mangaId, categories);
      });
      this.refreshHistory();
      this.refreshLibrary();
    } catch (_) {
      this.historyNotice = '加入书架失败';
    } finally {
      this.historyFavoriteSaving = '';
    }
  }

  @Builder
  private historyFavoriteCategoryDialog() {
    Column({ space: 12 }) {
      Text('选择书架分类').fontSize(20).fontWeight(FontWeight.Medium).fontColor(this.themeText)
      Scroll() {
        Column() {
          Row() {
            Text('默认').fontColor(this.themeText).layoutWeight(1)
            Radio({ value: '0', group: 'historyDefaultCategory' })
              .checked(this.historyFavoriteSelection.length === 0).accessibilityText('默认')
              .onChange((checked: boolean) => { if (checked) this.historyFavoriteSelection = []; })
          }.height(48).onClick(() => { this.historyFavoriteSelection = []; })
          ForEach(this.historyFavoriteCategories, (category: LibraryCategory) => {
            Row() {
              Text(category.name).fontColor(this.themeText).layoutWeight(1)
              Checkbox({ name: category.id })
                .select(this.historyFavoriteSelection.includes(category.id)).accessibilityText(category.name)
                .onChange((checked: boolean) => {
                  this.historyFavoriteSelection = checked ? [...this.historyFavoriteSelection, category.id] :
                    this.historyFavoriteSelection.filter((id: string): boolean => id !== category.id);
                })
            }.height(48)
          }, (category: LibraryCategory): string => category.id)
        }
      }.constraintSize({ maxHeight: 280 })
      Row({ space: 8 }) {
        Blank()
        Button('取消').onClick(() => this.closeHistoryFavoriteCategory(false))
        Button('确定').onClick(() => this.closeHistoryFavoriteCategory(true))
      }.width('100%')
    }.alignItems(HorizontalAlign.Start).width('85%').padding(24).backgroundColor(this.themeBg).borderRadius(24)
  }

  private closeHistorySearch(): void {
    this.getUIContext().getFocusController().clearFocus();
    this.historySearchOpen = false;
    this.historyQuery = '';
    this.filterHistory();
  }

  private historyDateHeading(timestamp: number): string {
    const date = new Date(timestamp);
    if (!this.historyDatePreferences.relative) return formatAppDate(date, this.historyDatePreferences.format);
    const today = new Date();
    const days = (Date.UTC(today.getFullYear(), today.getMonth(), today.getDate()) -
      Date.UTC(date.getFullYear(), date.getMonth(), date.getDate())) / 86400000;
    if (days === 0) return '今天';
    if (days > 0 && days < 7) return `${days} 天前`;
    if (days < 0 && days >= -7) return `${-days} 天后`;
    return formatAppDate(date, this.historyDatePreferences.format);
  }

  private confirmClearHistory(): void {
    showPageAlert(this.getUIContext(), {
      title: '清空全部历史',
      message: '你确定吗？所有历史记录都会丢失。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '确定', action: () => this.clearHistory() }
    });
  }

  private confirmRemoveHistory(item: ReadingHistoryItem): void {
    if (this.historyDeleteTarget) return;
    this.historyDeleteTarget = item;
    this.resetMangaHistory = false;
    openPageDialog(this.getUIContext(), {
      backgroundColor: Color.Transparent, backgroundBlurStyle: BlurStyle.NONE,
      shadow: { radius: 0, offsetX: 0, offsetY: 0, color: Color.Transparent }, cornerRadius: 0,
      builder: () => { this.historyDeleteDialog(); },
      onDidDisappear: () => {
        this.historyDeleteDialogId = -1;
        this.historyDeleteTarget = undefined;
      }
    })
      .then((id: number) => { this.historyDeleteDialogId = id; })
      .catch(() => {
        this.historyDeleteTarget = undefined;
        this.historyNotice = '无法打开移除历史确认';
      });
  }

  private closeHistoryDeleteDialog(remove: boolean): void {
    if (this.historyDeleteDialogId < 0) return;
    const target = this.historyDeleteTarget;
    const reset = this.resetMangaHistory;
    this.getUIContext().getPromptAction().closeCustomDialog(this.historyDeleteDialogId);
    this.historyDeleteDialogId = -1;
    if (!remove || !target) return;
    if (reset) this.removeHistoryByManga(target);
    else this.removeHistoryEntry(target);
  }

  @Builder
  private historyDeleteDialog() {
    Column({ space: 16 }) {
      Text('移除').fontSize(20).fontWeight(FontWeight.Medium).fontColor(this.themeText)
      Text('将会清除此章节的阅读日期，你确定吗？').fontSize(14).fontColor(this.themeSubtext)
      Row({ space: 8 }) {
        Checkbox({ name: 'resetMangaHistory' })
          .select(this.resetMangaHistory)
          .accessibilityText('重置此作品的所有章节')
          .onChange((checked: boolean) => { this.resetMangaHistory = checked; })
        Text('重置此作品的所有章节').fontSize(14).fontColor(this.themeSubtext)
          .onClick(() => { this.resetMangaHistory = !this.resetMangaHistory; })
      }
      Row({ space: 8 }) {
        Blank()
        Button('取消').fontSize(14).onClick(() => this.closeHistoryDeleteDialog(false))
        Button('移除').fontSize(14).onClick(() => this.closeHistoryDeleteDialog(true))
      }
      .width('100%')
    }
    .alignItems(HorizontalAlign.Start)
    .width('85%')
    .padding(24)
    .backgroundColor(this.themeBg)
    .borderRadius(24)
  }

  private removeHistoryEntry(item: ReadingHistoryItem): void {
    const previous: ReadingHistoryItem[] = this.historyList;
    this.setHistoryList(previous.filter((row: ReadingHistoryItem): boolean => row.chapterId !== item.chapterId));
    libraryRuntime.getRepository().removeHistoryEntry(item.chapterId).then(() => {
      // Removing the newest chapter of a manga reveals that manga's previous
      // chapter: the row is per-manga, so the local filter above would leave the
      // list emptier than the database. Re-read the overview instead of guessing.
      this.refreshHistory();
      this.historyNotice = `已从历史移除「${item.chapterName}」；章节的已读标记保留`;
    }).catch((error: Error) => {
      this.setHistoryList(previous);
      this.historyNotice = `移除失败：${error.message}`;
    });
  }

  private removeHistoryByManga(item: ReadingHistoryItem): void {
    const previous: ReadingHistoryItem[] = this.historyList;
    this.setHistoryList(previous.filter((row: ReadingHistoryItem): boolean => row.mangaId !== item.mangaId));
    libraryRuntime.getRepository().removeHistoryByManga(item.mangaId).then(() => {
      this.historyNotice = `已清空「${item.mangaTitle}」的全部历史`;
    }).catch((error: Error) => {
      this.setHistoryList(previous);
      this.historyNotice = `清空失败：${error.message}`;
    });
  }

  private clearHistory(): void {
    const previous: ReadingHistoryItem[] = this.historyList;
    this.setHistoryList([]);
    libraryRuntime.getRepository().clearHistory().then(() => {
      this.historyNotice = '已清空全部阅读历史；章节的已读标记保留';
    }).catch((error: Error) => {
      this.setHistoryList(previous);
      this.historyNotice = `清空失败：${error.message}`;
    });
  }

  private onTabletUiModeChanged(): void {
    if (this.lastShellWidth > 0 && this.lastShellHeight > 0) {
      this.homeNavigationRail = resolveTabletUi((this.appTabletUiMode as TabletUiMode) ?? 'automatic',
        this.lastShellWidth, this.lastShellHeight);
    }
  }

  private toggleIncognitoMode(enabled: boolean): void {
    updatesPreferences.setIncognitoMode(enabled).then(() => {
      return screenPrivacy.setGlobalIncognito(enabled);
    }).catch(() => {
      this.getUIContext().getPromptAction().showToast({ message: '无法更新无痕模式' });
    });
  }

  private refreshLibrary(keepContent: boolean = false): void {
    const request = ++this.shelfRefreshRequest;
    const repository: LibraryRepository = libraryRuntime.getRepository();
    // Only favorites belong on the shelf: browsing a source also creates a
    // non-favorite manga row so chapter writes can satisfy their foreign key.
    // The repository baseline order differs between the in-memory and ArkData
    // backends, so a category's sort mode is applied here, after the query.
    const categoryId: string = this.activeCategoryId;
    const category: LibraryCategory | undefined = this.categories.find(
      (c: LibraryCategory): boolean => c.id === categoryId);
    const mode: CategorySortMode = decodeSortMode(category ? category.flags : this.shelfFallbackSortFlags);
    // Metadata is optional: a failed query degrades to "no data" (all zeros)
    // rather than breaking the shelf. listMangaSortMeta already overlays the
    // live chapter count and local read time on the stored backup values.
    const searchQuery = this.searchQuery;
    const downloadedOnly = this.downloadedOnly;
    const filters = this.shelfFilters;
    const scope = JSON.stringify([categoryId, searchQuery.trim(), downloadedOnly, filters]);
    const sameScope = scope === this.shelfResultScope;
    this.shelfLoading = !keepContent || !sameScope || this.shelfReadFailed;
    if (this.shelfLoading) {
      this.shelfTotalCount = -1;
      this.shelfTabCounts = new Map<string, number>();
    }
    this.shelfReadFailed = false;
    if (!sameScope) {
      this.shelfResultScope = '';
      this.mangaList = [];
    }
    Promise.all([
      Promise.all([repository.getUpdateSchedule(), mangaUpdatesRuntime.isLoggedIn().catch((): boolean => false)])
        .then((values: [UpdateScheduleState, boolean]): Promise<MangaSummary[]> => {
          const mangaUpdatesLoggedIn = values[1];
          const showCustom = values[0].skipOutsideReleasePeriod !== false &&
            bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION).appInfo.debug;
          if (request === this.shelfRefreshRequest) {
            this.showCustomIntervalFilter = showCustom;
            this.showMangaUpdatesFilter = mangaUpdatesLoggedIn;
          }
          const effectiveFilters: ShelfFilters = {
            downloaded: filters.downloaded, unread: filters.unread, started: filters.started,
            bookmarked: filters.bookmarked, completed: filters.completed,
            customInterval: showCustom ? filters.customInterval : 'DISABLED',
            mangaUpdates: mangaUpdatesLoggedIn ? filters.mangaUpdates : 'DISABLED'
          };
          const items = repository.listManga(searchQuery, categoryId, true, downloadedOnly, effectiveFilters);
          if (this.shelfShowCounts || searchQuery.trim().length > 0) {
            const ids = [''].concat(this.categories.map((category: LibraryCategory): string => category.id));
            const counts = new Map<string, number>();
            Promise.all(ids.map(async (id: string): Promise<void> => {
              try {
                const rows = await (id === categoryId ? items :
                  repository.listManga(searchQuery, id, true, downloadedOnly, effectiveFilters));
                counts.set(id, rows.length);
              } catch (_) {}
            })).then(() => {
              if (request === this.shelfRefreshRequest) this.shelfTabCounts = counts;
            });
          }
          if (this.shelfShowCounts) {
            const all = categoryId.length === 0 && !searchQuery.trim() ? items :
              repository.listManga('', '', true, downloadedOnly, effectiveFilters);
            all.then((rows: MangaSummary[]) => {
              if (request === this.shelfRefreshRequest) this.shelfTotalCount = rows.length;
            }).catch(() => {});
          }
          return items;
        }),
      repository.listMangaSortMeta().catch((): Map<string, MangaSortMeta> => new Map<string, MangaSortMeta>())
    ]).then((values: [MangaSummary[], Map<string, MangaSortMeta>]) => {
      if (request !== this.shelfRefreshRequest) return;
      this.shelfResultScope = scope;
      const items: MangaSummary[] = values[0];
      if (categoryId.length === 0) {
        this.mangaList = items;
        return;
      }
      this.mangaList = sortManga(items, mode, values[1]);
    }).catch(() => {
      if (request === this.shelfRefreshRequest) this.shelfReadFailed = true;
    }).finally(() => {
      if (request === this.shelfRefreshRequest) this.shelfLoading = false;
    });
  }

  private refreshCategories(): void {
    libraryRuntime.getRepository().listCategories().then((items: LibraryCategory[]) => {
      if (this.morePanelMounted && this.manageOpen && items.length !== this.categories.length) {
        this.getUIContext().animateTo(SHEET_RESIZE_MOTION, () => { this.categories = items; });
      } else {
        this.categories = items;
      }
      if (this.activeCategoryId.length > 0 && !items.some((c: LibraryCategory): boolean => c.id === this.activeCategoryId)) {
        this.activeCategoryId = '';
        this.refreshLibrary();
      } else if (this.shelfShowCounts || this.searchQuery.trim().length > 0) {
        this.refreshLibrary();
      }
    });
  }

  private shelfTabsScroller: Scroller = new Scroller();
  private shelfTabsWidth: number = 0;

  private revealShelfCategory(): void {
    if (this.shelfTabsWidth <= 0 || this.categories.length === 0 ||
      (!this.shelfShowCategoryTabs && this.searchQuery.trim().length === 0)) return;
    let start = 0;
    let width = this.shelfCategoryTabWidth('全部');
    if (this.activeCategoryId.length > 0) {
      start = width;
      for (const category of this.categories) {
        width = this.shelfCategoryTabWidth(category.name);
        if (category.id === this.activeCategoryId) break;
        start += width;
      }
    }
    const offset = this.shelfTabsScroller.currentOffset().xOffset;
    if (start < offset || start + width > offset + this.shelfTabsWidth) {
      this.shelfTabsScroller.scrollTo({
        xOffset: Math.max(0, start + (width - this.shelfTabsWidth) / 2), yOffset: 0
      });
    }
  }

  private selectCategory(categoryId: string): void {
    this.activeCategoryId = categoryId;
    this.revealShelfCategory();
    if (this.shelfFilterOpen && this.shelfFilterTab === 1) this.chooseShelfFilterTab(1);
    this.refreshLibrary();
  }

  private swipeShelfCategory(event: GestureEvent): void {
    if (this.manageOpen || this.savingShelfCategory || Math.abs(event.offsetX) < 48 ||
      Math.abs(event.offsetX) <= Math.abs(event.offsetY)) return;
    const ids = [''].concat(this.categories.map((item: LibraryCategory): string => item.id));
    const target = ids.indexOf(this.activeCategoryId) + (event.offsetX < 0 ? 1 : -1);
    if (target >= 0 && target < ids.length) this.selectCategory(ids[target]);
  }

  private addCategory(): void {
    const name: string = this.newCategoryName.trim();
    if (name.length === 0) {
      this.createCategoryHint = '请输入分类名称';
      return;
    }
    const original = this.categories.find((c: LibraryCategory): boolean => c.id === this.renamingCategoryId);
    if (this.categories.some((c: LibraryCategory): boolean => c.name === name && c.id !== this.renamingCategoryId)) {
      this.createCategoryHint = '已存在同名分类';
      return;
    }
    const repository: LibraryRepository = libraryRuntime.getRepository();
    const taken: string[] = this.categories.map((c: LibraryCategory): string => c.id);
    const sortOrder: number = this.categories.reduce((max: number, c: LibraryCategory): number => c.sortOrder > max ? c.sortOrder : max, -1) + 1;
    const category: LibraryCategory = {
      id: original?.id ?? nextCategoryId(taken),
      name: name,
      sortOrder: original?.sortOrder ?? sortOrder,
      backupOrder: original?.backupOrder ?? '0',
      // Upstream CreateCategoryWithName.initialFlags uses the default library
      // sort (Alphabetical + Ascending = 64), not an unsorted zero.
      flags: original?.flags ?? DEFAULT_SORT_FLAGS
    };
    repository.saveCategory(category).then(() => {
      this.closeCategoryEditor();
      this.newCategoryName = '';
      this.createCategoryHint = '';
      this.refreshCategories();
    }).catch((error: Error) => {
      this.createCategoryHint = error instanceof Error ? error.message : String(error);
    });
  }

  private removeCategory(categoryId: string): void {
    libraryRuntime.getRepository().removeCategory(categoryId).then(async () => {
      if (this.editingFlagsId === categoryId) {
        this.editingFlagsId = '';
      }
      this.refreshCategories();
      this.refreshLibrary();
      await updatesPreferences.removeDownloadCategory(categoryId);
    }).catch((error: Error) => {
      this.categoryHint = error instanceof Error ? error.message : String(error);
    });
  }

  private startEditFlags(item: LibraryCategory): void {
    if (this.editingFlagsId === item.id) {
      this.editingFlagsId = '';
      this.flagsHint = '';
      return;
    }
    const mode: CategorySortMode = decodeSortMode(item.flags);
    this.editingFlagsId = item.id;
    this.sortTypeDraft = mode.type.key;
    this.sortDirectionDraft = mode.direction.key;
    this.advancedFlagsDraft = mode.flags;
    this.flagsHint = '';
  }

  private chooseSortType(key: string): void {
    this.sortTypeDraft = key;
    this.advancedFlagsDraft = setSortMode(this.advancedFlagsDraft, key, this.sortDirectionDraft);
  }

  private chooseSortDirection(key: string): void {
    this.sortDirectionDraft = key;
    this.advancedFlagsDraft = setSortMode(this.advancedFlagsDraft, this.sortTypeDraft, key);
  }

  private sortHintFor(flags: string): string {
    return sortModeHint(decodeSortMode(flags));
  }

  private saveFlags(item: LibraryCategory): void {
    if (!isValidFlags(this.advancedFlagsDraft)) {
      this.flagsHint = '原始标记值只能是非负十进制整数';
      return;
    }
    // The semantic chips are authoritative; the advanced decimal field is only
    // for preserving unrelated bits (0, 1, 7+) that upstream may have stored.
    const encoded: string = setSortMode(this.advancedFlagsDraft, this.sortTypeDraft, this.sortDirectionDraft);
    const updated: LibraryCategory = {
      id: item.id,
      name: item.name,
      sortOrder: item.sortOrder,
      backupOrder: item.backupOrder,
      flags: encoded
    };
    libraryRuntime.getRepository().saveCategory(updated).then(() => {
      this.editingFlagsId = '';
      this.flagsHint = '';
      this.refreshCategories();
      this.refreshLibrary();
    }).catch((error: Error) => {
      this.flagsHint = error instanceof Error ? error.message : String(error);
    });
  }

  /**
   * Design §10.2 step 5: restored manga whose source was not installed stay on
   * the shelf as offline entries; the user can later bind each one to a local
   * source. Ids are never rewritten — only the source lookup is redirected.
   */
  private refreshOfflineSources(): void {
    sourceRuntime.listOfflineSources().then((items: OfflineSource[]) => {
      this.offlineSources = items;
    }).catch(() => {
      this.offlineSources = [];
    });
  }

  private refreshCatalogEntries(): void {
    sourceRuntime.waitUntilReady()
      .then((): Promise<SourceCatalogEntry[]> => sourceRuntime.getCatalog().list())
      .then((items: SourceCatalogEntry[]) => this.catalogEntries = items)
      .catch(() => this.catalogEntries = []);
  }

  private toggleOfflinePanel(): void {
    this.offlineOpen = !this.offlineOpen;
    if (this.offlineOpen) {
      this.refreshOfflineSources();
      this.refreshCatalogEntries();
    }
  }

  private bindOfflineSource(item: OfflineSource, target: SourceCatalogEntry): void {
    this.mappingHint = '';
    sourceRuntime.mapOfflineSource(item.sourceId, item.declaredName, target.sourceId)
      .then(() => {
        this.mappingFor = '';
        this.mappingHint = `已把来源 ${item.sourceId} 映射到「${target.name}」`;
        this.refreshOfflineSources();
      })
      .catch((error: Error) => {
        this.mappingHint = error instanceof Error ? error.message : String(error);
      });
  }

  private unbindOfflineSource(item: OfflineSource): void {
    this.mappingHint = '';
    sourceRuntime.unmapOfflineSource(item.sourceId, item.declaredName)
      .then(() => {
        this.mappingHint = `已解除来源 ${item.sourceId} 的映射`;
        this.refreshOfflineSources();
      })
      .catch((error: Error) => {
        this.mappingHint = error instanceof Error ? error.message : String(error);
      });
  }

  @Builder
  private shelfSortEditor(item: LibraryCategory) {
    Column() {
      Text(`将保存：${this.sortHintFor(this.advancedFlagsDraft)}`)
        .fontSize(12)
        .fontColor('#6B7280')
      Text(`当前已存：${this.sortHintFor(item.flags)}`)
        .fontSize(11)
        .fontColor('#9CA3AF')
        .margin({ top: 2 })
      Text('排序方式（与 Mihon LibrarySort 对齐）')
        .fontSize(12)
        .fontColor('#374151')
        .margin({ top: 6 })
      Scroll() {
        Row() {
          ForEach(SORT_TYPES, (option: SortTypeOption) => {
            Button(option.label)
              .fontSize(11)
              .height(28)
              .backgroundColor(this.sortTypeDraft === option.key ? '#2563EB' : '#E5E7EB')
              .fontColor(this.sortTypeDraft === option.key ? '#FFFFFF' : '#4B5563')
              .margin({ right: 6 })
              .onClick(() => this.chooseSortType(option.key))
          }, (option: SortTypeOption) => option.key)
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')
      .margin({ top: 4 })
      Text('方向')
        .fontSize(12)
        .fontColor('#374151')
        .margin({ top: 6 })
      Row() {
        ForEach(SORT_DIRECTIONS, (option: SortDirectionOption) => {
          Button(option.label)
            .fontSize(11)
            .height(28)
            .backgroundColor(this.sortDirectionDraft === option.key ? '#2563EB' : '#E5E7EB')
            .fontColor(this.sortDirectionDraft === option.key ? '#FFFFFF' : '#4B5563')
            .margin({ right: 6 })
            .onClick(() => this.chooseSortDirection(option.key))
        }, (option: SortDirectionOption) => option.key)
      }
      .width('100%')
      .margin({ top: 4 })
      Text('日期类排序使用备份导入的 dateAdded / lastRead / dateUpload / dateFetch，章节总数使用本机章节表（含实时覆盖）；「最近更新」使用本机最近一次目录同步时间（与 Mihon 的 last_update 语义一致，不是来源服务器时间）；进度记录评分与随机两种缺少对应数据，保持仓库顺序，不伪造排序。')
        .fontSize(11)
        .fontColor('#9CA3AF')
        .margin({ top: 6 })
      Text(`原始标记（十进制，仅用于保留无关位）：${this.advancedFlagsDraft}`)
        .fontSize(11)
        .fontColor('#9CA3AF')
        .margin({ top: 4 })
      Row() {
        TextInput({ placeholder: '十进制整数', text: this.advancedFlagsDraft })
          .layoutWeight(1)
          .height(32)
          .fontSize(12)
          .onChange((value: string) => this.advancedFlagsDraft = value)
        Button('保存排序')
          .fontSize(12)
          .height(32)
          .margin({ left: 8 })
          .onClick(() => this.saveFlags(item))
      }
      .width('100%')
      .margin({ top: 4 })
      if (this.flagsHint.length > 0) {
        Text(this.flagsHint).fontSize(12).fontColor('#B45309').margin({ top: 4 })
      }
    }
    .width('100%')
    .padding({ left: 8, right: 8, bottom: 8 })
    .backgroundColor('#F9FAFB')
    .borderRadius(8)
  }

  @Builder
  private shelfToolbarIcon(path: string, tint: string) {
    Shape() {
      Path().commands(path).fill(tint).strokeWidth(0)
    }
    .viewPort({ x: 0, y: 0, width: '24px', height: '24px' })
    .width(24)
    .height(24)
  }

  private categoryNameConflict(): boolean {
    const name = this.newCategoryName.trim();
    return this.categories.some((category: LibraryCategory): boolean =>
      category.name === name && category.id !== this.renamingCategoryId);
  }

  private async openCategoryEditor(): Promise<void> {
    if (this.createCategoryOpen) return;
    this.createCategoryOpen = true;
    try {
      this.createCategoryDialogId = await openPageDialog(this.getUIContext(), {
        backgroundColor: Color.Transparent, backgroundBlurStyle: BlurStyle.NONE,
        shadow: { radius: 0, offsetX: 0, offsetY: 0, color: Color.Transparent }, cornerRadius: 0,
        builder: () => { this.createCategoryContent(); },
        alignment: DialogAlignment.Center,
        onDidDisappear: () => {
          this.createCategoryDialogId = -1;
          this.createCategoryOpen = false;
        }
      });
    } catch (_) {
      this.createCategoryOpen = false;
    }
  }

  private closeCategoryEditor(): void {
    if (this.createCategoryDialogId >= 0) {
      this.getUIContext().getPromptAction().closeCustomDialog(this.createCategoryDialogId);
    }
  }

  @Builder
  private createCategoryContent() {
    Column({ space: 8 }) {
      Text(this.renamingCategoryId ? '重命名分类' : '添加分类').fontSize(22)
      Text('名称').fontSize(14)
      TextInput({ placeholder: '名称', text: this.newCategoryName })
        .width('100%').defaultFocus(true)
        .onChange((value: string) => {
          this.newCategoryName = value;
          this.createCategoryHint = '';
        })
      if (this.newCategoryName.trim().length > 0 && this.categoryNameConflict()) {
        Text('已存在同名分类').fontSize(12).fontColor('#B45309')
      } else if (this.createCategoryHint.length > 0) {
        Text(this.createCategoryHint).fontSize(12).fontColor('#B45309')
      } else {
        Text('*必填').fontSize(12)
      }
      Row({ space: 8 }) {
        Button('取消').type(ButtonType.Normal).buttonStyle(ButtonStyleMode.TEXTUAL)
          .onClick(() => this.closeCategoryEditor())
        Button('确定').type(ButtonType.Normal).buttonStyle(ButtonStyleMode.TEXTUAL)
          .enabled(this.newCategoryName.trim().length > 0 &&
            !this.categories.some((category: LibraryCategory): boolean =>
              category.name === this.newCategoryName.trim()))
          .onClick(() => this.addCategory())
      }
      .width('100%')
      .justifyContent(FlexAlign.End)
    }.width('90%').constraintSize({ maxWidth: 560 }).alignItems(HorizontalAlign.Start)
      .padding(24).borderRadius(28).backgroundColor('#F7F2FA')
  }

  @State private draggingCategoryId: string = '';
  @State private categoryDragOffset: number = 0;
  @State private categoryDragScroll: number = 0;
  private categoryDragTimer: number = -1;
  private categoryDragPoint: number | undefined = undefined;
  private categoryDragStartScroll: number = 0;
  private categoryViewportTop: number = 0;
  private categoryViewportHeight: number = 0;
  private categoryCardHeights: Map<string, number> = new Map();
  private categoryRowCenters: Map<string, number> = new Map();
  private savingCategoryOrder: boolean = false;

  private categoryDropIndex(ids: string[], from: number, offset: number): number {
    const id = ids[from];
    const center = this.categoryRowCenters.get(id);
    if (center === undefined) return from;
    const destination = center + offset;
    let to = from;
    let distance = Math.abs(offset);
    for (let index = 0; index < ids.length; index++) {
      const target = this.categoryRowCenters.get(ids[index]);
      if (target === undefined) continue;
      const targetDistance = Math.abs(destination - target);
      if (targetDistance < distance) {
        to = index;
        distance = targetDistance;
      }
    }
    return to;
  }

  private categoryRowOffset(id: string): number {
    if (!this.draggingCategoryId) return 0;
    if (id === this.draggingCategoryId) return this.categoryDragOffset + this.categoryDragScroll;
    const ids = this.categories.map((item: LibraryCategory): string => item.id);
    const from = ids.indexOf(this.draggingCategoryId);
    if (from < 0) return 0;
    const to = this.categoryDropIndex(ids, from, this.categoryDragOffset + this.categoryDragScroll);
    const index = ids.indexOf(id);
    const shift = (this.categoryCardHeights.get(this.draggingCategoryId) ?? 0) + 8;
    if (index > from && index <= to) return -shift;
    if (index < from && index >= to) return shift;
    return 0;
  }

  private moveCategory(id: string, offset: number): void {
    if (this.savingCategoryOrder) return;
    const ids = this.categories.map((item: LibraryCategory): string => item.id);
    const from = ids.indexOf(id);
    if (from < 0) return;
    const to = this.categoryDropIndex(ids, from, offset);
    if (from === to) return;
    ids.splice(from, 1);
    ids.splice(to, 0, id);
    this.savingCategoryOrder = true;
    libraryRuntime.getRepository().saveCategoryOrder(ids).then(() => this.refreshCategories())
      .catch(() => { this.categoryHint = '无法保存分类顺序'; })
      .finally(() => { this.savingCategoryOrder = false; });
  }

  private openCategoryRename(item: LibraryCategory): void {
    this.renamingCategoryId = item.id;
    this.newCategoryName = item.name;
    this.createCategoryHint = '';
    this.openCategoryEditor();
  }

  private startCategoryDrag(id: string): void {
    this.clearCategoryDrag();
    this.draggingCategoryId = id;
    this.categoryDragStartScroll = this.categoryScroller.currentOffset().yOffset;
    this.categoryDragTimer = setInterval(() => {
      const center = this.categoryRowCenters.get(id);
      if (center === undefined || this.categoryViewportHeight <= 0) return;
      const local = (this.categoryDragPoint ?? (center + this.categoryDragOffset)) - this.categoryViewportTop;
      const edge = 56;
      if (local < edge) {
        this.categoryScroller.scrollBy(0, -Math.min(20, (edge - local) / 2));
      } else if (local > this.categoryViewportHeight - edge && !this.categoryScroller.isAtEnd()) {
        this.categoryScroller.scrollBy(0, Math.min(20, (local - this.categoryViewportHeight + edge) / 2));
      }
    }, 24);
  }

  private clearCategoryDrag(): void {
    if (this.categoryDragTimer !== -1) clearInterval(this.categoryDragTimer);
    this.categoryDragTimer = -1;
    this.draggingCategoryId = '';
    this.categoryDragPoint = undefined;
    this.categoryDragOffset = 0;
    this.categoryDragScroll = 0;
  }

  private closeCategoryManager(): void {
    this.clearCategoryDrag();
    if (this.morePanelMounted && this.morePanelPage === 'settings' && this.settingsOpen) {
      this.getUIContext().animateTo(SHEET_RESIZE_MOTION, () => { this.manageOpen = false; });
    } else {
      this.manageOpen = false;
    }
    this.revealShelfCategory();
    this.categoryAddExpanded = true;
    this.categoryRowCenters.clear();
    this.categoryCardHeights.clear();
  }

  @Builder
  private shelfToolbar(inMoreSheet: boolean = false) {
    Row({ space: 4 }) {
      if (this.selectingShelf) {
        Button() {
          SymbolGlyph($r('sys.symbol.xmark')).fontSize(22).fontColor(['#49454F'])
        }.width(48).height(48).buttonStyle(ButtonStyleMode.TEXTUAL)
          .accessibilityText('取消多选').enabled(!this.savingShelfCategory)
          .onClick(() => this.cancelShelfSelection())
        Text(`${this.selectedShelfIds.length}`).fontSize(22).layoutWeight(1).margin({ left: 8 })
        Button() {
          this.shelfToolbarIcon('M3 3H21V5H3Z M3 19H21V21H3Z M3 5H5V19H3Z M19 5H21V19H19Z M7 7H17V17H7Z', '#49454F')
        }.width(48).height(48).buttonStyle(ButtonStyleMode.TEXTUAL)
          .accessibilityText('全选').enabled(!this.savingShelfCategory && this.mangaList.length > 0)
          .onClick(() => this.selectVisibleShelf(false))
        Button() {
          this.shelfToolbarIcon('M3 3H15V5H3Z M3 5H5V15H3Z M6 13H15V15H6Z M13 6H15V13H13Z M9 9H11V19H21V21H9Z M19 9H21V19H19Z M11 9H19V11H11Z', '#49454F')
        }.width(48).height(48).buttonStyle(ButtonStyleMode.TEXTUAL)
          .accessibilityText('反选').enabled(!this.savingShelfCategory && this.mangaList.length > 0)
          .onClick(() => this.selectVisibleShelf(true))
      } else if (this.manageOpen || (this.morePanelMounted && this.morePanelPage === 'categories')) {
        if (this.activeTab !== 4) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.arrow_left')).fontSize(22).fontColor(['#1F2937'])
          }.width(48).height(48).backgroundColor(Color.Transparent).accessibilityText('返回')
            .onClick(() => this.closeCategoryManager())
        }
        Text('编辑分类').fontSize(22).fontWeight(FontWeight.Medium).layoutWeight(1)
        if (this.activeTab === 4) this.moreCloseButton(() => this.closeCategoryManager())
      } else if (this.shelfSearchOpen) {
        Button() {
          SymbolGlyph($r('sys.symbol.arrow_left')).fontSize(22).fontColor([this.themeSubtext])
        }.width(48).height(48).buttonStyle(ButtonStyleMode.TEXTUAL)
          .accessibilityText('返回').onClick(() => this.closeShelfSearch())
        TextInput({ placeholder: '搜索书架', text: this.searchQuery })
          .onFocus(() => this.shelfSearchKeyboard.resize(this.getUIContext()))
          .onBlur(() => this.shelfSearchKeyboard.restore())
          .onDisAppear(() => this.shelfSearchKeyboard.restore())
          .id('shelfSearchInput').layoutWeight(1)
          .fontColor(this.themeText).placeholderColor(this.themeSubtext).backgroundColor(this.themeCardBg)
          .height(44).enterKeyType(EnterKeyType.Search)
          .transition(searchMotion())
          .onAppear(() => { if (this.activeTab === 0 && this.shelfSearchOpen) focusControl.requestFocus('shelfSearchInput'); })
          .onSubmit(() => this.getUIContext().getFocusController().clearFocus())
          .onChange((value: string) => {
            this.searchQuery = value;
            this.refreshLibrary();
          })
        if (this.searchQuery.length > 0) {
          Button() {
            SymbolGlyph($r('sys.symbol.xmark')).fontSize(22).fontColor([this.themeSubtext])
          }.width(48).height(48).buttonStyle(ButtonStyleMode.TEXTUAL)
            .focusOnTouch(false)
            .accessibilityText('清空搜索').onClick(() => {
            this.searchQuery = '';
            this.refreshLibrary();
          })
        }
      } else {
        Row({ space: 8 }) {
          Text(this.shelfShowCategoryTabs ? '书架' :
            this.categories.find((category: LibraryCategory) => category.id === this.activeCategoryId)?.name ?? '全部')
            .fontSize(22).fontWeight(FontWeight.Medium).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            .flexShrink(1)
          if (this.shelfShowCounts && !this.shelfLoading && !this.shelfReadFailed &&
            (!this.shelfShowCategoryTabs || this.shelfTotalCount >= 0)) {
            Text(`${this.shelfShowCategoryTabs ? this.shelfTotalCount : this.mangaList.length}`).fontSize(14)
              .padding({ left: 8, right: 8 })
              .borderRadius(12).backgroundColor('#EEF2F8')
          }
        }.layoutWeight(1)
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.magnifyingglass')).fontSize(22).fontColor([this.themeSubtext]).accessibilityLevel('no')
        }
        .width(48).height(48).backgroundColor(Color.Transparent).accessibilityText('搜索书架')
        .onClick(() => {
          this.shelfFilterOpen = false;
          this.shelfSearchOpen = true;
        })
        Button({ type: ButtonType.Circle }) {
          this.shelfToolbarIcon('M 3 6 H 21 V 8 H 3 Z M 6 11 H 18 V 13 H 6 Z M 10 16 H 14 V 18 H 10 Z',
            this.hasShelfFilters() ? this.themePrimary : '#434754')
        }
        .width(48).height(48).backgroundColor(Color.Transparent).accessibilityText('筛选')
        .accessibilityDescription(this.hasShelfFilters() ? '筛选已生效' : '未启用筛选')
        .onClick(() => {
          this.shelfFilterOpen = !this.shelfFilterOpen;
          if (this.shelfFilterOpen) {
            this.chooseShelfFilterTab(0);
            this.refreshLibrary();
          }
        })
        Button({ type: ButtonType.Circle }) {
          this.shelfToolbarIcon('M12 4 A2 2 0 1 0 12 8 A2 2 0 1 0 12 4 Z M12 10 A2 2 0 1 0 12 14 A2 2 0 1 0 12 10 Z M12 16 A2 2 0 1 0 12 20 A2 2 0 1 0 12 16 Z', '#434754')
        }.width(48).height(48).backgroundColor(Color.Transparent).accessibilityText('书架菜单')
          .bindMenu([
            { value: '更新书架', action: () => { this.checkShelfUpdates(); } },
            { value: '更新分类', action: () => { this.checkShelfUpdates(true); } },
            { value: '随机打开作品', action: () => { this.openRandomShelfManga(); } },
            { value: '多选', action: () => {
              if (this.mangaList.length === 0) return;
              this.shelfFilterOpen = false;
              this.shelfCategoryNotice = '';
              this.selectingShelf = true;
            } },
            { value: '管理分类', action: () => {
              this.shelfFilterOpen = false;
              this.manageOpen = true;
            } },
            { value: '书架设置', action: () => {
              this.shelfFilterOpen = false;
              this.settingsSection = '书架';
              this.settingsOpen = true;
            } }
          ])
      }
    }
    .width('100%')
    .constraintSize({ minHeight: inMoreSheet ? 64 : 56 })
    .padding({ left: 16, right: inMoreSheet ? 16 : 8 })
  }

  @Builder
  private shelfTriStateBox(state: ShelfFilter, locked: boolean) {
    Stack({ alignContent: Alignment.Center }) {
      if (state === 'ENABLED_IS') {
        Column().width(18).height(18).borderRadius(3).backgroundColor(this.themePrimary)
          .border({ width: 2, color: this.themePrimary })
        Text('✓').fontSize(13).fontWeight(FontWeight.Bold).fontColor('#FFFFFF')
      } else if (state === 'ENABLED_NOT') {
        Column().width(18).height(18).borderRadius(3).backgroundColor('#B3261E')
          .border({ width: 2, color: '#B3261E' })
        Text('✕').fontSize(12).fontWeight(FontWeight.Bold).fontColor('#FFFFFF')
      } else {
        Column().width(18).height(18).borderRadius(3).backgroundColor(Color.Transparent)
          .border({ width: 2, color: '#49454F' })
      }
    }
    .width(24).height(24).opacity(locked ? 0.38 : 1)
  }

  private isShelfDisplayChecked(prefKey: string): boolean {
    if (prefKey === 'display_unread_badge') return this.shelfShowUnreadBadge;
    if (prefKey === 'display_local_badge') return this.shelfShowLocalBadge;
    if (prefKey === 'display_language_badge') return this.shelfShowLanguageBadge;
    if (prefKey === 'display_continue_reading_button') return this.shelfContinueEnabled;
    if (prefKey === 'display_category_tabs') return this.shelfShowCategoryTabs;
    return this.shelfShowCounts;
  }

  @Builder
  private shelfDisplayCheckRow(label: string, prefKey: string) {
    Row({ space: 16 }) {
      Stack({ alignContent: Alignment.Center }) {
        if (this.isShelfDisplayChecked(prefKey)) {
          Column().width(18).height(18).borderRadius(3).backgroundColor(this.themePrimary)
            .border({ width: 2, color: this.themePrimary })
          Text('✓').fontSize(13).fontWeight(FontWeight.Bold).fontColor('#FFFFFF')
        } else {
          Column().width(18).height(18).borderRadius(3).backgroundColor(Color.Transparent)
            .border({ width: 2, color: '#49454F' })
        }
      }
      .width(24).height(24).opacity(!this.shelfLayoutBusy ? 1 : 0.38)
      Text(label).fontSize(15).fontColor(this.themeText).layoutWeight(1)
    }
    .width('100%')
    .height(48)
    .padding({ left: 16, right: 16 })
    .accessibilityText(label)
    .enabled(!this.shelfLayoutBusy)
    .onClick(() => { this.setShelfDisplayToggle(prefKey, !this.isShelfDisplayChecked(prefKey)); })
  }

  @Builder
  private shelfFilterPanel() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#4D000000')
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
        .transition(sheetMaskMotion())
        .onClick(() => { this.shelfFilterOpen = false; })

      Stack({ alignContent: Alignment.Bottom }) {
        Column() {
          Column()
            .width(32)
            .height(4)
            .borderRadius(2)
            .backgroundColor('#79747E')
            .opacity(0.4)
            .margin({ top: 12, bottom: 8 })

          Row() {
            ForEach(['筛选', '排序', '显示'], (label: string, index: number) => {
              Column() {
                Text(label)
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.shelfFilterTab === index ? this.themePrimary : this.themeSubtext)
                  .padding({ top: 10, bottom: 10 })
                Column()
                  .width(40)
                  .height(3)
                  .borderRadius({ topLeft: 2, topRight: 2 })
                  .backgroundColor(this.shelfFilterTab === index ? this.themePrimary : Color.Transparent)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Center)
              .onClick(() => {
                this.getUIContext().animateTo(SHEET_RESIZE_MOTION, () => { this.chooseShelfFilterTab(index); });
              })
            }, (label: string, index: number) => `${label}:${index}:${this.shelfFilterTab}`)
          }
          .width('100%')

          Divider().color(this.themeDivider)

          Scroll() {
            Column() {
              if (this.shelfFilterTab === 0) {
                ForEach(SHELF_FILTER_LABELS, (label: string, index: number) => {
                  if ((index !== 5 || this.showCustomIntervalFilter) && (index !== 6 || this.showMangaUpdatesFilter)) {
                    Row({ space: 16 }) {
                      this.shelfTriStateBox(
                        index === 0 && this.downloadedOnly ? 'ENABLED_IS' : this.shelfFilterAt(index),
                        this.shelfFiltersBusy || (index === 0 && this.downloadedOnly)
                      )
                      Text(label).fontSize(15).fontColor(this.themeText).layoutWeight(1)
                    }
                    .width('100%')
                    .height(48)
                    .padding({ left: 16, right: 16 })
                    .accessibilityText(`${label}，${this.shelfFilterLabel(index)}`)
                    .enabled(!this.shelfFiltersBusy && !(index === 0 && this.downloadedOnly))
                    .onClick(() => { this.toggleShelfFilter(index); })
                  }
                }, (label: string, index: number) => `${label}:${this.shelfFilterLabel(index)}`)
              } else if (this.shelfFilterTab === 1) {
                ForEach(SORT_TYPES, (option: SortTypeOption) => {
                  Row({ space: 16 }) {
                    Row() {
                      if (this.activeCategorySortMode().type.key === option.key) {
                        Text(option.key === 'random'
                          ? '↻'
                          : (this.activeCategorySortMode().direction.key === 'asc' ? '↑' : '↓'))
                          .fontSize(16)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(this.themePrimary)
                      }
                    }
                    .width(24)
                    .height(24)
                    .justifyContent(FlexAlign.Center)
                    Text(option.label)
                      .fontSize(15)
                      .layoutWeight(1)
                      .fontColor(this.activeCategorySortMode().type.key === option.key ? this.themePrimary : this.themeText)
                      .fontWeight(this.activeCategorySortMode().type.key === option.key ? FontWeight.Medium : FontWeight.Regular)
                  }
                  .width('100%')
                  .height(48)
                  .padding({ left: 16, right: 16 })
                  .accessibilityText(`${option.label}`)
                  .onClick(() => { this.applyDirectShelfSort(option.key); })
                }, (option: SortTypeOption) => `${option.key}:${this.activeCategorySortMode().type.key}:${this.activeCategorySortMode().direction.key}`)
              } else {
                Column() {
                  Text('显示模式')
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.themePrimary)
                    .width('100%')
                    .padding({ left: 16, right: 16, top: 12, bottom: 8 })

                  Flex({ wrap: FlexWrap.Wrap }) {
                    ForEach(SHELF_DISPLAY_LABELS, (label: string, index: number) => {
                      Button(this.shelfDisplayMode === SHELF_DISPLAY_MODES[index] ? `✓ ${label}` : label)
                        .fontSize(13)
                        .height(34)
                        .borderRadius(8)
                        .margin({ right: 8, bottom: 8 })
                        .backgroundColor(this.shelfDisplayMode === SHELF_DISPLAY_MODES[index]
                          ? this.themePrimaryContainer : Color.Transparent)
                        .fontColor(this.shelfDisplayMode === SHELF_DISPLAY_MODES[index]
                          ? this.themePrimary : this.themeSubtext)
                        .border({
                          width: this.shelfDisplayMode === SHELF_DISPLAY_MODES[index] ? 0 : 1,
                          color: '#79747E'
                        })
                        .enabled(!this.shelfLayoutBusy)
                        .onClick(() => { this.setShelfDisplayMode(SHELF_DISPLAY_MODES[index]); })
                    }, (label: string, index: number) => `${label}:${this.shelfDisplayMode === SHELF_DISPLAY_MODES[index]}`)
                  }
                  .width('100%')
                  .padding({ left: 16, right: 16, bottom: 4 })

                  if (this.shelfDisplayMode !== 'LIST') {
                    Column({ space: 4 }) {
                      Row() {
                        Text('每行数量').fontSize(14).fontColor(this.themeText).layoutWeight(1)
                        Text(this.shelfColumnsSetting === 0 ? '自动' : `${this.shelfColumnsSetting} 列`)
                          .fontSize(13).fontColor(this.themePrimary).fontWeight(FontWeight.Medium)
                      }.width('100%')
                      Slider({ value: this.shelfColumnsSetting, min: 0, max: 10, step: 1, style: SliderStyle.InSet })
                        .width('100%')
                        .selectedColor(this.themePrimary)
                        .onChange((value: number) => { this.setShelfColumnsSetting(value); })
                    }
                    .width('100%')
                    .padding({ left: 16, right: 16, top: 4, bottom: 4 })
                  }

                  Text('角标')
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.themePrimary)
                    .width('100%')
                    .padding({ left: 16, right: 16, top: 10, bottom: 2 })
                  this.shelfDisplayCheckRow('未读数量角标', 'display_unread_badge')
                  this.shelfDisplayCheckRow('本地图源角标', 'display_local_badge')
                  this.shelfDisplayCheckRow('图源语言角标', 'display_language_badge')
                  this.shelfDisplayCheckRow('显示继续阅读按钮', 'display_continue_reading_button')

                  Text('标签页')
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.themePrimary)
                    .width('100%')
                    .padding({ left: 16, right: 16, top: 10, bottom: 2 })
                  this.shelfDisplayCheckRow('显示分类标签', 'display_category_tabs')
                  this.shelfDisplayCheckRow('显示作品数量', 'display_number_of_items')
                }
                .width('100%')
                .padding({ bottom: 8 })
              }
            }
            .width('100%')
            .padding({ top: 4, bottom: 24 + this.bottomInset })
          }
          .width('100%')
          .flexShrink(1)
          .align(Alignment.TopStart)
          .scrollBar(BarState.Auto)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        }
        .width('100%')
        .height(LayoutPolicy.wrapContent)
        .backgroundColor(this.themeBg)
        .borderRadius({ topLeft: 28, topRight: 28 })
        .clip(true)
        .onClick(() => {})
      }
      .width('100%')
      .height(LayoutPolicy.wrapContent)
      .constraintSize({ maxHeight: '78%' })
      .transition(bottomSheetMotion())
    }
    .width('100%')
    .height(LayoutPolicy.matchParent)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.BOTTOM])
    .transition(sheetContainerMotion())
  }

  @Builder
  private shelfCategoryTab(label: string, id: string) {
    Button({ type: ButtonType.Normal }) {
      Column() {
        Row({ space: 4 }) {
          Text(label).fontSize(14).fontWeight(this.activeCategoryId === id ? FontWeight.Medium : FontWeight.Regular)
            .fontColor(this.activeCategoryId === id ?
              readableThemeAccent(this.themePrimary, this.themeShellBg, this.themeText) : this.themeSubtext)
            .textAlign(TextAlign.Center)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if ((this.shelfShowCounts || (this.shelfSearchOpen && this.searchQuery.trim().length > 0)) &&
            this.shelfTabCounts.has(id)) {
            Text(`${this.shelfTabCounts.get(id)}`).fontSize(12).fontColor(this.themeSubtext)
          }
        }.layoutWeight(1).width('100%').padding({ left: 12, right: 12 })
        Column()
          .height(3).width('100%')
          .backgroundColor(this.activeCategoryId === id ? this.themePrimary : Color.Transparent)
          .borderRadius({ topLeft: 3, topRight: 3 })
      }
      .height('100%')
    }
    .height(48)
    .width(this.shelfCategoryTabWidth(label))
    .padding(0)
    .backgroundColor(Color.Transparent)
    .accessibilityText((this.shelfShowCounts || (this.shelfSearchOpen && this.searchQuery.trim().length > 0)) &&
      this.shelfTabCounts.has(id) ?
      `${label}，${this.shelfTabCounts.get(id)} 部` : label)
    .onClick(() => this.selectCategory(id))
  }

  private shelfCategoryTabWidth(label: string): number {
    const ui = this.getUIContext();
    const pixels = ui.getMeasureUtils().measureText({ textContent: label, fontSize: '14fp', fontWeight: FontWeight.Medium });
    return Math.max(64, Math.min(240, Math.ceil(ui.px2vp(pixels)) + 32));
  }

  @Builder
  private categoryManagerContent(inMoreSheet: boolean) {
    Stack({ alignContent: Alignment.BottomEnd }) {
      if (this.categories.length === 0 && !this.categoryHint) {
        Stack() {
          Column({ space: 12 }) {
            EmptyStateFace({ textSize: 44 })
            Text('尚无分类，点击加号按钮创建分类用来管理书架。')
              .fontSize(14).fontColor('#6B7280').textAlign(TextAlign.Center)
          }.padding({ left: 24, right: 24, top: 24, bottom: inMoreSheet ? 76 : 24 })
        }.width('100%').height(inMoreSheet ? LayoutPolicy.wrapContent : '100%').alignContent(Alignment.Center)
      } else {
        Scroll(this.categoryScroller) {
          Column() {
            if (!this.createCategoryOpen && this.categoryHint.length > 0) {
              Text(this.categoryHint).fontSize(12).fontColor('#B45309').margin({ top: 6 })
            }
            ForEach(this.categories, (item: LibraryCategory) => {
              Column() {
                Row() {
                  Row() {
                    SymbolGlyph($r('sys.symbol.line_2_horizontal')).fontSize(24).fontColor(['#49454F'])
                      .accessibilityLevel('no')
                  }.width(48).height(48).justifyContent(FlexAlign.Center)
                    .accessibilityText('拖动排序')
                    .priorityGesture(PanGesture({ direction: PanDirection.Vertical })
                      .onActionStart(() => this.startCategoryDrag(item.id))
                      .onActionUpdate((event: GestureEvent) => {
                        this.categoryDragPoint = event.fingerList[0]?.globalY;
                        this.categoryDragOffset = event.offsetY;
                      })
                      .onActionCancel(() => this.clearCategoryDrag())
                      .onActionEnd((event: GestureEvent) => {
                        const offset = event.offsetY + this.categoryDragScroll;
                        this.clearCategoryDrag();
                        this.moveCategory(item.id, offset);
                      }))
                  Text(item.name).fontSize(16).layoutWeight(1).maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .onClick(() => this.openCategoryRename(item))
                  Button(this.editingFlagsId === item.id ? '收起排序' : '排序')
                    .fontSize(12)
                    .height(28)
                    .margin({ right: 8 })
                    .onClick(() => {
                      if (inMoreSheet) {
                        this.getUIContext().animateTo(SHEET_RESIZE_MOTION, () => this.startEditFlags(item));
                      } else {
                        this.startEditFlags(item);
                      }
                    })
                  Button({ type: ButtonType.Circle }) {
                    SymbolGlyph($r('sys.symbol.square_and_pencil')).fontSize(20).fontColor(['#434754'])
                  }.width(48).height(48).backgroundColor(Color.Transparent).accessibilityText('重命名分类')
                    .onClick(() => this.openCategoryRename(item))
                  Button({ type: ButtonType.Circle }) {
                    SymbolGlyph($r('sys.symbol.trash')).fontSize(20).fontColor(['#434754'])
                  }.width(48).height(48).backgroundColor(Color.Transparent).accessibilityText('删除分类')
                    .onClick(() => showPageAlert(this.getUIContext(), {
                      title: '删除分类',
                      message: `确定要删除 "${item.name}" 分类吗？`,
                      primaryButton: { value: '取消', action: () => {} },
                      secondaryButton: { value: '确定', action: () => this.removeCategory(item.id) }
                    }))
                }
                .width('100%')
                .padding({ top: 6, bottom: 6 })
                .onAreaChange((_: Area, area: Area) => {
                  if (!this.draggingCategoryId) {
                    this.categoryRowCenters.set(item.id, Number(area.globalPosition.y) + Number(area.height) / 2);
                  }
                })
                if (this.editingFlagsId === item.id) {
                  this.shelfSortEditor(item)
                }
              }
              .width('100%').backgroundColor(this.themeCardBg).borderRadius(12).padding({ left: 12, right: 8 })
              .onAreaChange((_: Area, area: Area) => {
                this.categoryCardHeights.set(item.id, Number(area.height));
              })
              .translate({ y: this.categoryRowOffset(item.id) })
              .zIndex(this.draggingCategoryId === item.id ? 1 : 0)
              .margin({ bottom: 8 })
            // ArkUI ForEach reuses a child whenever its key is unchanged, so a
            // key of `item.id` alone keeps the OLD `item` closure after a save
            // (refreshCategories replaces the array with new objects). Include
            // flags so the editor re-runs with the freshly persisted value.
            }, (item: LibraryCategory) => `${item.id}:${item.name}:${item.flags}`)
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 12, bottom: 72 + this.bottomInset })
        }.width('100%').height(inMoreSheet ? LayoutPolicy.wrapContent : '100%').align(Alignment.Top)
          .onAreaChange((_: Area, area: Area) => {
            this.categoryViewportTop = Number(area.globalPosition.y);
            this.categoryViewportHeight = Number(area.height);
          })
          .onDidScroll((_: number, offset: number) => {
            if (this.draggingCategoryId) {
              this.categoryDragScroll = this.categoryScroller.currentOffset().yOffset - this.categoryDragStartScroll;
            }
            if (offset !== 0) this.categoryAddExpanded = offset < 0 || this.categoryScroller.isAtEnd();
          })
          .onReachStart(() => { this.categoryAddExpanded = true; })
          .onReachEnd(() => { this.categoryAddExpanded = true; })
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      }
      Button({ type: ButtonType.Normal }) {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.plus')).fontSize(24).accessibilityLevel('no')
          if (this.categoryAddExpanded) Text('添加').fontSize(14)
        }
      }.height(48).constraintSize({ minWidth: 48 }).borderRadius(12)
        .padding({ left: 12, right: 12 }).backgroundColor('#EADDFF').fontColor('#21005D')
        .accessibilityText('添加分类').margin({ right: 16, bottom: 16 + this.bottomInset })
            .onClick(() => {
              this.renamingCategoryId = '';
              this.newCategoryName = '';
              this.createCategoryHint = '';
              this.openCategoryEditor();
            })
    }.width('100%').layoutWeight(inMoreSheet ? 0 : 1).flexShrink(1)
  }

  private showShelfGlobalSearch(): boolean {
    return this.shelfSearchOpen && !this.selectingShelf && this.searchQuery.trim().length > 0;
  }

  @Builder
  private shelfGlobalSearchEntry() {
    Button(`全局搜索 "${this.searchQuery.trim()}"`).width('100%')
      .buttonStyle(ButtonStyleMode.TEXTUAL)
      .fontColor(readableThemeAccent(this.themePrimary, this.themeShellBg, this.themeText))
      .onClick(() => {
        this.getUIContext().getFocusController().clearFocus();
        this.shelfGlobalSearchOpen = true;
      })
  }

  @Builder
  private libraryContent() {
    Column() {
      this.shelfToolbar()

      if (this.categories.length > 0 && (this.shelfShowCategoryTabs || this.searchQuery.trim().length > 0)) {
        Scroll(this.shelfTabsScroller) {
          Row() {
            this.shelfCategoryTab('全部', '')
            ForEach(this.categories, (item: LibraryCategory) => {
              this.shelfCategoryTab(item.name, item.id)
            }, (item: LibraryCategory) => `${item.id}:${item.name}`)
          }.onSizeChange(() => this.revealShelfCategory())
        }
        .scrollable(ScrollDirection.Horizontal)
        .onAreaChange((_: Area, area: Area) => {
          this.shelfTabsWidth = Number(area.width);
          this.revealShelfCategory();
        })
        .scrollBar(BarState.Off)
        .width('100%')
        .margin({ bottom: 8 })
      }

      if (this.shelfCategoryNotice.length > 0) {
        Text(this.shelfCategoryNotice).fontSize(12).margin({ bottom: 8 })
      }
      if (this.shelfReadFailed && this.mangaList.length > 0) {
        Button('读取书架失败，重试').buttonStyle(ButtonStyleMode.TEXTUAL).onClick(() => this.refreshLibrary())
      }
      if (this.mangaList.length === 0 && (this.shelfLoading || this.shelfReadFailed)) {
        Column({ space: 12 }) {
          if (this.shelfLoading) {
            LoadingProgress().width(32).height(32).accessibilityText('正在读取书架')
          } else {
            Text('读取书架失败').fontSize(14)
            Button('重试').buttonStyle(ButtonStyleMode.TEXTUAL).onClick(() => this.refreshLibrary())
          }
        }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
          .onClick(() => { if (this.shelfSearchOpen) this.getUIContext().getFocusController().clearFocus(); })
      } else if (this.mangaList.length === 0) {
        Column() {
          if (this.showShelfGlobalSearch()) this.shelfGlobalSearchEntry()
          Scroll() {
            Column({ space: 12 }) {
              EmptyStateFace({ visit: this.homeFaceVisits[0] })
              Text(this.searchQuery.trim().length > 0 ? '没有结果'
                : this.hasShelfFilters() ? '没有匹配项'
                  : this.activeCategoryId.length > 0 ? '分类为空' : '书架为空')
                .fontSize(14).textAlign(TextAlign.Center).fontColor(this.themeSubtext)
              if (this.searchQuery.trim().length === 0 && !this.hasShelfFilters() && this.activeCategoryId.length === 0) {
                Text('导入本地内容或从浏览页添加漫画')
                  .fontSize(14).textAlign(TextAlign.Center).fontColor(this.themeSubtext)
              }
            }.width('100%').constraintSize({ minHeight: '100%' })
              .justifyContent(FlexAlign.Center).padding({ left: 24, right: 24, top: 8, bottom: 8 })
          }.width('100%').layoutWeight(1)
            .contentEndOffset(this.selectingShelf ? 0 : this.homeContentEndOffset())
            .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
            .onClick(() => { if (this.shelfSearchOpen) this.getUIContext().getFocusController().clearFocus(); })
        }
        .width('100%')
        .layoutWeight(1)
        .gesture(PanGesture({ fingers: 1, direction: PanDirection.Horizontal })
          .onActionEnd((event: GestureEvent) => this.swipeShelfCategory(event)))
      } else if (this.shelfDisplayMode === 'LIST') {
        List() {
          if (this.showShelfGlobalSearch()) {
            ListItem() { this.shelfGlobalSearchEntry() }
          }
          ForEach(this.mangaList, (item: MangaSummary) => {
            ListItem() {
              Row() {
                if (!item.customCoverUri && isManwaCoverUri(item.coverUri)) {
                  ManwaCoverImage({ uri: item.coverUri ?? '', coverWidth: 40, coverHeight: 40, radius: 4,
                    fallback: item.title.substring(0, 1) })
                } else if (item.customCoverUri || item.coverUri) {
                  Image(item.customCoverUri ?? item.coverUri).width(40).height(40).objectFit(ImageFit.Cover).borderRadius(4)
                } else {
                  Text(item.title.length > 0 ? item.title.substring(0, 1) : '?')
                    .width(40).height(40).textAlign(TextAlign.Center)
                    .fontColor('#6B7280').backgroundColor('#E5E7EB').borderRadius(4)
                }
                Text(item.title)
                  .fontSize(14).layoutWeight(1).maxLines(2)
                  .padding({ left: 16, right: 16 })
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                if (this.shelfShowLocalBadge && this.isLocalLibraryManga(item)) {
                  Text('本地').fontSize(10).fontColor('#FFFFFF').backgroundColor('#475569')
                    .borderRadius(4).padding({ left: 5, right: 5, top: 2, bottom: 2 }).margin({ right: 4 })
                }
                if (this.shelfShowLanguageBadge && this.shelfLangBadge(item.sourceId).length > 0) {
                  Text(this.shelfLangBadge(item.sourceId)).fontSize(10).fontColor('#1E40AF').backgroundColor('#DBEAFE')
                    .borderRadius(4).padding({ left: 5, right: 5, top: 2, bottom: 2 }).margin({ right: 4 })
                }
                if (this.shelfShowUnreadBadge && item.unreadCount > 0) {
                  Text(`${item.unreadCount} 未读`).fontSize(12).fontColor('#2563EB')
                }
                if (this.shelfContinueEnabled && !this.selectingShelf && item.unreadCount > 0) {
                  this.shelfContinueButton(item, 28)
                }
              }
              .width('100%')
              .height(56)
              .padding({ left: 16, right: 16, top: 8, bottom: 8 })
              .backgroundColor(this.selectedShelfIds.includes(item.id) ? this.themePrimaryContainer : this.themeCardBg)
              .accessibilitySelected(this.selectedShelfIds.includes(item.id))
              .priorityGesture(LongPressGesture().onAction(() => this.longPressShelfItem(item)))
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .onClick(() => this.tapShelfItem(item))
            }
          }, (item: MangaSummary) => `${item.id}:${item.title}:${item.customCoverUri ?? item.coverUri}:${item.unreadCount}:${this.shelfShowUnreadBadge}:${this.shelfShowLocalBadge}:${this.shelfShowLanguageBadge}:${this.shelfLangBadge(item.sourceId)}:${this.shelfContinueEnabled}:${this.selectingShelf}`)
        }
        .width('100%')
        .layoutWeight(1)
        .contentEndOffset(this.selectingShelf ? 0 : this.homeContentEndOffset())
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .onClick(() => { if (this.shelfSearchOpen) this.getUIContext().getFocusController().clearFocus(); })
        .gesture(PanGesture({ fingers: 1, direction: PanDirection.Horizontal })
          .onActionEnd((event: GestureEvent) => this.swipeShelfCategory(event)))
      } else {
        Grid(undefined, { regularSize: [1, 1], irregularIndexes: this.showShelfGlobalSearch() ? [0] : [] }) {
          if (this.showShelfGlobalSearch()) {
            GridItem() { this.shelfGlobalSearchEntry() }
          }
          ForEach(this.mangaList, (item: MangaSummary) => {
            GridItem() {
              Column() {
                Stack({ alignContent: Alignment.TopEnd }) {
                  if (!item.customCoverUri && isManwaCoverUri(item.coverUri)) {
                    ManwaCoverImage({ uri: item.coverUri ?? '', coverRatio: 0.7, radius: 6,
                      fallback: item.title.substring(0, 1) })
                      .opacity(this.selectedShelfIds.includes(item.id) ? 0.76 : 1)
                  } else if (item.customCoverUri || item.coverUri) {
                    Image(item.customCoverUri ?? item.coverUri)
                      .width('100%')
                      .aspectRatio(0.7)
                      .objectFit(ImageFit.Cover)
                      .borderRadius(6)
                      .backgroundColor('#E5E7EB')
                      .opacity(this.selectedShelfIds.includes(item.id) ? 0.76 : 1)
                  } else {
                    Column() {
                      Text(item.title.length > 0 ? item.title.substring(0, 1) : '?')
                        .fontSize(30)
                        .fontColor('#9CA3AF')
                    }
                    .width('100%')
                    .aspectRatio(0.7)
                    .borderRadius(6)
                    .backgroundColor('#E5E7EB')
                      .opacity(this.selectedShelfIds.includes(item.id) ? 0.76 : 1)
                    .justifyContent(FlexAlign.Center)
                  }
                  if (this.shelfDisplayMode === 'COMPACT_GRID') {
                    Column() {
                      Text(item.title)
                        .fontSize(12).lineHeight(16).fontColor('#FFFFFF')
                        .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
                        .width('100%').padding({ left: 6, top: 8, bottom: 6,
                          right: this.shelfContinueEnabled && !this.selectingShelf && item.unreadCount > 0 ? 40 : 6 })
                        .linearGradient({ direction: GradientDirection.Bottom, colors: [['#00000000', 0], ['#AA000000', 1]] })
                    }
                    .width('100%').aspectRatio(0.7).justifyContent(FlexAlign.End)
                    .borderRadius(6).clip(true).hitTestBehavior(HitTestMode.None)
                  }
                  if (this.shelfContinueEnabled && !this.selectingShelf && item.unreadCount > 0) {
                    Row() {
                      this.shelfContinueButton(item, this.shelfDisplayMode === 'COMPACT_GRID' ? 28 : 32)
                    }
                    .align(Alignment.BottomEnd)
                    .margin({ right: 6, bottom: 6 })
                  }
                  Row() {
                    Row({ space: 4 }) {
                      if (this.shelfShowLocalBadge && this.isLocalLibraryManga(item)) {
                        Text('本地').fontSize(10).fontColor('#FFFFFF').backgroundColor('#475569')
                          .borderRadius(6).padding({ left: 5, right: 5, top: 2, bottom: 2 })
                      }
                      if (this.shelfShowLanguageBadge && this.shelfLangBadge(item.sourceId).length > 0) {
                        Text(this.shelfLangBadge(item.sourceId)).fontSize(10).fontColor('#FFFFFF').backgroundColor('#0F766E')
                          .borderRadius(6).padding({ left: 5, right: 5, top: 2, bottom: 2 })
                      }
                    }
                    if (this.shelfShowUnreadBadge && item.unreadCount > 0) {
                      Text(`${item.unreadCount}`)
                        .fontSize(11)
                        .fontColor('#FFFFFF')
                        .backgroundColor('#2563EB')
                        .borderRadius(9)
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                    }
                  }
                  .width('100%')
                  .justifyContent(FlexAlign.SpaceBetween)
                  .padding({ left: 6, right: 6, top: 6 })
                  .hitTestBehavior(HitTestMode.None)
                }
                .width('100%')

                if (this.shelfDisplayMode === 'COMFORTABLE_GRID') {
                  Text(item.title)
                    .fontSize(12)
                    .lineHeight(16)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .margin({ top: 6 })
                    .width('100%')
                }
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .border({ width: 2, color: this.selectedShelfIds.includes(item.id) ? '#6750A4' : Color.Transparent,
                radius: 6 })
              .accessibilitySelected(this.selectedShelfIds.includes(item.id))
              .accessibilityText(item.title)
              .priorityGesture(LongPressGesture().onAction(() => this.longPressShelfItem(item)))
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .onClick(() => this.tapShelfItem(item))
            }
            // The badge above renders `item.unreadCount`. A key of just `item.id`
            // makes ArkUI reuse the old child (and its stale closure) when
            // refreshLibrary() replaces the array with fresh objects — the
            // unread number would stay at its previous value until a cold start.
            // This is the same ForEach-key bug already fixed for category flags
            // and chapter read state; include EVERY field the child renders.
          }, (item: MangaSummary) => `${item.id}:${item.title}:${item.unreadCount}:${item.customCoverUri ?? item.coverUri}:${this.shelfShowUnreadBadge}:${this.shelfShowLocalBadge}:${this.shelfShowLanguageBadge}:${this.shelfLangBadge(item.sourceId)}:${this.shelfContinueEnabled}:${this.selectingShelf}`)
        }
        .columnsTemplate('1fr '.repeat(this.resolvedShelfColumns()).trim())
        .onAreaChange((_: Area, area: Area) => {
          this.shelfGridColumns = Math.max(1, Math.floor((Number(area.width) - 12) / 132));
        })
        .padding(8)
        .columnsGap(4)
        .rowsGap(4)
        .width('100%')
        .layoutWeight(1)
        .contentEndOffset(this.selectingShelf ? 0 : this.homeContentEndOffset())
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .onClick(() => { if (this.shelfSearchOpen) this.getUIContext().getFocusController().clearFocus(); })
        .gesture(PanGesture({ fingers: 1, direction: PanDirection.Horizontal })
          .onActionEnd((event: GestureEvent) => this.swipeShelfCategory(event)))
      }
      if (this.selectingShelf) {
        Row({ space: 2 }) {
          Button({ type: ButtonType.Normal }) {
            Column({ space: 2 }) {
              this.shelfToolbarIcon('M 17.5 3 H 5 A 2 2 0 0 0 3 5 V 19 A 2 2 0 0 0 5 21 H 17.5 L 23 12 Z', '#434754')
              Text('分类').fontSize(11).fontColor('#434754')
            }
          }
          .layoutWeight(1).height(52).backgroundColor(Color.Transparent).accessibilityText('设置分类')
          .enabled(!this.savingShelfCategory && this.selectedShelfIds.length > 0)
          .onClick(() => this.openShelfCategoryDialog())

          Button({ type: ButtonType.Normal }) {
            Column({ space: 2 }) {
              this.shelfToolbarIcon('M9 16.17 L4.83 12 L3.41 13.41 L9 19 L21 7 L19.59 5.59 Z', '#434754')
              Text('已读').fontSize(11).fontColor('#434754')
            }
          }
          .layoutWeight(1).height(52).backgroundColor(Color.Transparent).accessibilityText('标为已读')
          .enabled(!this.savingShelfCategory && this.selectedShelfIds.length > 0)
          .onClick(() => { this.markSelectedShelfRead(true); })

          Button({ type: ButtonType.Normal }) {
            Column({ space: 2 }) {
              this.shelfToolbarIcon('M12 4.5 C7 4.5 2.73 7.61 1 12 C2.73 16.39 7 19.5 12 19.5 C17 19.5 21.27 16.39 23 12 C21.27 7.61 17 4.5 12 4.5 Z M12 17 C9.24 17 7 14.76 7 12 C7 9.24 9.24 7 12 7 C14.76 7 17 9.24 17 12 C17 14.76 14.76 17 12 17 Z', '#434754')
              Text('未读').fontSize(11).fontColor('#434754')
            }
          }
          .layoutWeight(1).height(52).backgroundColor(Color.Transparent).accessibilityText('标为未读')
          .enabled(!this.savingShelfCategory && this.selectedShelfIds.length > 0)
          .onClick(() => { this.markSelectedShelfRead(false); })

          Button({ type: ButtonType.Normal }) {
            Column({ space: 2 }) {
              this.shelfToolbarIcon('M5 20 H19 V18 H5 V20 Z M19 9 H15 V3 H9 V9 H5 L12 16 L19 9 Z', '#434754')
              Text('下载').fontSize(11).fontColor('#434754')
            }
          }
          .layoutWeight(1).height(52).backgroundColor(Color.Transparent).accessibilityText('下载未读章节')
          .enabled(!this.savingShelfCategory && this.selectedShelfIds.length > 0 && this.hasNonLocalShelfSelection())
          .opacity(this.hasNonLocalShelfSelection() ? 1 : 0.4)
          .onClick(() => { this.downloadSelectedShelfUnread(); })

          Button({ type: ButtonType.Normal }) {
            Column({ space: 2 }) {
              this.shelfToolbarIcon('M16 17.01 V10 H14 V17.01 H11 L15 21 L19 17.01 H16 Z M9 3 L5 6.99 H8 V14 H10 V6.99 H13 L9 3 Z', '#434754')
              Text('迁移').fontSize(11).fontColor('#434754')
            }
          }
          .layoutWeight(1).height(52).backgroundColor(Color.Transparent).accessibilityText('迁移作品')
          .enabled(!this.savingShelfCategory && this.selectedShelfIds.length > 0)
          .onClick(() => { this.migrateSelectedShelf(); })

          Button({ type: ButtonType.Normal }) {
            Column({ space: 2 }) {
              this.shelfToolbarIcon('M6 19 C6 20.1 6.9 21 8 21 H16 C17.1 21 18 20.1 18 19 V7 H6 V19 Z M19 4 H15.5 L14.5 3 H9.5 L8.5 4 H5 V6 H19 V4 Z', '#B91C1C')
              Text('移出').fontSize(11).fontColor('#B91C1C')
            }
          }
          .layoutWeight(1).height(52).backgroundColor(Color.Transparent).accessibilityText('移出书架')
          .enabled(!this.savingShelfCategory && this.selectedShelfIds.length > 0)
          .onClick(() => { this.confirmRemoveSelectedFromShelf(); })
        }
        .width('100%').backgroundColor(this.themeCardBg).border({ width: { top: 1 }, color: this.themeDivider })
        .padding({ left: 4, right: 4, top: 6, bottom: 8 + this.bottomInset })
      }
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private moreCloseButton(action: () => void) {
    Button({ type: ButtonType.Circle }) {
      sheetCloseIcon(this.themeText, this.themeCardBg)
    }.width(44).height(44).padding(0).backgroundColor(Color.Transparent)
      .accessibilityText('关闭').onClick(action)
  }

  @Builder
  private moreHelpContent() {
    Column() {
      Row({ space: 12 }) {
        Text('使用帮助与常见问题').fontSize(20).fontWeight(FontWeight.Medium).fontColor(this.themeText)
          .layoutWeight(1).maxLines(2)
        this.moreCloseButton(() => { this.moreHelpOpen = false; })
      }.width('100%').height(64)
      Scroll() {
        Text('• 添加本地漫画\n前往「更多 -> 数据与存储」，支持导入 CBZ、EPUB 归档或本地图片文件夹。\n\n' +
          '• 浏览与书架管理\n可在「书架」右上角按已下载、未读、已完结等条件筛选，长按作品进入多选管理。\n\n' +
          '• 图源规则仓库\n在「浏览 -> 规则仓库」中可导入本地规则文件或订阅符合规范的规则仓库。\n\n' +
          '• 备份与迁移\n可在「数据与存储」中创建与还原本地 .tachibk 备份，或导出书架列表为 CSV。')
          .fontSize(14).lineHeight(22).fontColor(this.themeSubtext).width('100%').textAlign(TextAlign.Start)
      }.width('100%').flexShrink(1).align(Alignment.Top).scrollBar(BarState.Auto)
        .edgeEffect(EdgeEffect.Spring)
      Row() {
        Button('知道了', { type: ButtonType.Capsule })
          .constraintSize({ minHeight: 40 }).padding({ left: 16, right: 16 })
          .fontSize(14).fontWeight(FontWeight.Medium)
          .backgroundColor(this.themeCardBg).fontColor(this.themeText)
          .onClick(() => { this.moreHelpOpen = false; })
      }.width('100%').justifyContent(FlexAlign.End)
    }.alignItems(HorizontalAlign.Start).padding({ left: 16, right: 16, bottom: 12 + this.bottomInset })
      .width('100%').height(LayoutPolicy.wrapContent)
  }

  private morePanelOpen(): boolean {
    return this.activeTab === 4 &&
      (this.settingsOpen || this.statsOpen || this.downloadsOpen || this.manageOpen || this.moreHelpOpen);
  }

  private onDownloadsOpenChanged(): void {
    this.refreshDownloadQueueSubtitle();
    this.onMorePanelVisibilityChanged();
  }

  private onMorePanelVisibilityChanged(): void {
    if (this.morePanelOpen()) {
      this.morePanelClosing = false;
      this.morePanelMounted = true;
    } else if (this.morePanelMounted && !this.morePanelClosing) {
      this.getUIContext().animateTo({
        duration: SHEET_EXIT_MS,
        curve: Curve.EaseInOut,
        onFinish: () => {
          if (!this.morePanelOpen()) this.morePanelMounted = false;
        }
      }, () => { this.morePanelClosing = true; });
    }
  }

  private openMorePanel(page: MorePanelPage, section: string = ''): void {
    if (this.morePanelMounted) return;
    this.morePanelPage = page;
    if (page === 'settings') {
      this.settingsSection = section;
      this.settingsOpen = true;
    } else if (page === 'downloads') {
      this.downloadsOpen = true;
    } else if (page === 'categories') {
      this.manageOpen = true;
    } else if (page === 'stats') {
      this.statsOpen = true;
    } else {
      this.moreHelpOpen = true;
    }
  }

  private dismissMorePanel(): void {
    if (this.morePanelClosing || hasPageDialog()) return;
    if (this.manageOpen) {
      this.closeCategoryManager();
    } else if (this.settingsOpen) {
      if (!backDispatcher.dispatch(['settingsDismiss'])) this.settingsOpen = false;
    } else if (this.downloadsOpen) {
      this.downloadsOpen = false;
    } else if (this.statsOpen) {
      this.statsOpen = false;
    } else if (this.moreHelpOpen) {
      this.moreHelpOpen = false;
    }
  }

  @Builder
  private settingsPage(inMoreSheet: boolean) {
    SettingsPage({ open: this.settingsOpen, backupOpen: this.backupOpen, pickBackupOnOpen: this.pickBackupOnOpen,
      initialSection: this.settingsSection, inMoreSheet,
      categoryEditorOpen: this.manageOpen, onEditCategories: () => {
        if (inMoreSheet) {
          this.getUIContext().animateTo(SHEET_RESIZE_MOTION, () => { this.manageOpen = true; });
        } else {
          this.manageOpen = true;
        }
      },
      onLibraryChanged: () => { this.refreshLibrary(); } })
  }

  @Builder
  private categoryManagerPage(inMoreSheet: boolean = false) {
    Column() {
      this.shelfToolbar(inMoreSheet)
      this.categoryManagerContent(inMoreSheet)
    }.width('100%').height(inMoreSheet ? LayoutPolicy.wrapContent : LayoutPolicy.matchParent).backgroundColor(this.themeBg)
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.BOTTOM])
  }

  @Builder
  private morePanel() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%').height('100%')
        .backgroundColor(this.morePanelPage === 'settings' && !this.themeDark ? '#40000000' : '#4D000000')
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
        .opacity(this.morePanelClosing ? 0 : 1)
        .transition(sheetMaskMotion(false))
        .onClick(() => this.dismissMorePanel())
      Column() {
        Stack() {
          if (this.morePanelPage === 'settings') {
            Column() { this.settingsPage(true) }
              .width('100%')
              .visibility(this.manageOpen ? Visibility.None : Visibility.Visible)
              .accessibilityLevel(this.manageOpen ? 'no-hide-descendants' : 'auto')
          } else if (this.morePanelPage === 'downloads') {
            DownloadQueuePage({ open: this.downloadsOpen })
          } else if (this.morePanelPage === 'stats') {
            LibraryStatsPage({ open: this.statsOpen })
          } else if (this.morePanelPage === 'help') {
            this.moreHelpContent()
          }
          if (this.morePanelPage === 'categories' || this.manageOpen) {
            this.categoryManagerPage(true)
          }
        }
        .width('100%')
        .padding({ top: 8 })
        .borderRadius({ topLeft: 28, topRight: 28 }).clip(true)
        .backgroundColor(this.morePanelPage === 'settings' && !this.manageOpen
          ? this.moreSurface() : this.themeBg)
        .translate({ y: this.morePanelClosing ? '100%' : 0 })
        .transition(bottomSheetMotion(false))
        .onClick(() => {})
      }
      .width('100%').constraintSize({ maxHeight: '100%' }).padding({ top: 12 })
      .hitTestBehavior(HitTestMode.None)
    }.width('100%').height(LayoutPolicy.matchParent)
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.BOTTOM])
  }

  @Builder
  private moreRow(icon: string | Resource, title: string, action: () => void, subtitle: string = '', imageIcon: boolean = false) {
    Row({ space: 18 }) {
      if (typeof icon === 'string') {
        Text(icon).fontSize(21).fontColor(this.themePrimary).width(28).textAlign(TextAlign.Center)
          .accessibilityLevel('no')
      } else {
        Stack() {
          if (imageIcon) {
            Image(icon).width(24).height(24).fillColor(this.themePrimary).accessibilityLevel('no')
          } else {
            SymbolGlyph(icon).fontSize(24).fontColor([this.themePrimary]).accessibilityLevel('no')
          }
        }.width(28)
      }
      Column({ space: 2 }) {
        Text(title).fontSize(16).fontColor(this.themeText)
        if (subtitle) Text(subtitle).fontSize(14).fontColor(this.themeSubtext)
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(14).fontColor([this.themeSubtext]).accessibilityLevel('no')
    }
    .width('100%')
    .constraintSize({ minHeight: 56 })
    .padding({ left: 16, right: 16, top: 8, bottom: 8 })
    .accessibilityText(subtitle ? `${title}，${subtitle}` : title)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
    .onClick(action)
  }

  private floatingHomeTabs(): boolean {
    return !this.homeNavigationRail && !this.keyboardVisible && !this.browseOverlayIsVisible() &&
      !this.shelfGlobalSearchOpen && !(this.activeTab === 0 && this.selectingShelf);
  }

  private homeContentEndOffset(): number {
    return this.bottomInset + (this.floatingHomeTabs() ? HOME_TAB_HEIGHT + HOME_TAB_BOTTOM_MARGIN : 0);
  }

  private moreSurface(): string {
    return !this.themeDark && this.themePreset === 'default' ? LIGHT_MORE_BG : this.themeShellBg;
  }

  private homeTabSurface(): string {
    return this.homeNavigationRail || this.themeDark || this.themePreset !== 'default' ? this.themeNavBg : '#FAFAFB';
  }

  private homeTabSelected(index: number): boolean {
    return (this.homeNavigationRail ? this.activeTab : this.highlightedHomeTab) === index;
  }

  private animateHomeTabIcons(): void {
    const next = this.highlightedHomeTab;
    const previous = this.homeTabIconSelection;
    if (previous === next) return;
    this.homeTabIconSelection = next;
    this.moveHomeTabHighlight(next);
    const context = this.getUIContext();
    this.homeTabIconMotion[previous].animate(context, previous, false);
    this.homeTabIconMotion[next].animate(context, next, true);
  }

  private homeTabColor(index: number): string {
    return this.homeTabSelected(index)
      ? readableThemeAccent(this.themePrimary,
        this.homeNavigationRail ? this.homeTabSurface() : this.themePrimaryContainer, this.themeText)
      : this.homeNavigationRail ? this.themeSubtext : this.themeText;
  }

  private homeTabOffset(index: number): string {
    return index === this.incomingHomeTab
      ? tabContentOffset(index, this.outgoingHomeTab, this.incomingHomeTab, this.homeTabProgress) : '0%';
  }

  private slideHomeTab(from: number, to: number): TabContentAnimatedTransition {
    return {
      timeout: TAB_MOTION_MS * 2,
      transition: (proxy: TabContentTransitionProxy) => {
        const request = ++this.homeTabTransitionRequest;
        this.outgoingHomeTab = from;
        this.incomingHomeTab = to;
        this.homeTabProgress = 0;
        this.highlightedHomeTab = to;
        this.getUIContext().animateTo({
          duration: TAB_MOTION_MS,
          curve: Curve.Friction,
          onFinish: () => {
            if (request !== this.homeTabTransitionRequest) return;
            this.activeTab = to;
            proxy.finishTransition();
          }
        }, () => { this.homeTabProgress = 1; });
      }
    };
  }

  private updateHomeTabDrag(index: number, event?: GestureEvent): void {
    if (this.homeTabDragOrigin !== index || !event) return;
    const last = this.homeTabIconMotion.length - 1;
    const position = index + event.offsetX / this.homeTabItemWidth;
    const y = this.homeTabDragPressY + event.offsetY;
    this.homeTabDragCanDrop = y >= 0 && y <= HOME_TAB_HEIGHT && position >= -0.5 && position <= last + 0.5;
    this.homeTabHighlightPosition = Math.max(0, Math.min(last, position));
  }

  private moveHomeTabHighlight(target: number): void {
    if (this.homeTabHighlightAnimator && this.homeTabHighlightTarget === target) return;
    this.stopHomeTabHighlight();
    const distance = Math.abs(this.homeTabHighlightPosition - target);
    if (distance === 0) return;
    this.homeTabHighlightTarget = target;
    const driver = this.getUIContext().createAnimator({
      duration: 210 + Math.min(110, Math.round(distance * 40)),
      easing: 'ease-in-out', delay: 0, fill: 'forwards', direction: 'normal', iterations: 1,
      begin: this.homeTabHighlightPosition, end: target
    });
    this.homeTabHighlightAnimator = driver;
    driver.onFrame = (position: number) => {
      if (this.homeTabHighlightAnimator === driver) this.homeTabHighlightPosition = position;
    };
    driver.onFinish = () => {
      if (this.homeTabHighlightAnimator !== driver) return;
      this.homeTabHighlightPosition = target;
      this.homeTabHighlightAnimator = undefined;
    };
    driver.play();
  }

  private stopHomeTabHighlight(): void {
    const driver = this.homeTabHighlightAnimator;
    this.homeTabHighlightAnimator = undefined;
    driver?.cancel();
  }

  private finishHomeTabDrag(index: number, released: boolean): void {
    if (this.homeTabDragOrigin !== index) return;
    this.homeTabDragOrigin = -1;
    const target = released && this.homeTabDragCanDrop ? Math.round(this.homeTabHighlightPosition) : index;
    this.homeTabDropTarget = target;
    this.homeTabDropGuardUntil = Date.now() + 100;
    this.moveHomeTabHighlight(target);
    if (target !== this.highlightedHomeTab) this.homeTabsController.changeIndex(target);
  }

  @Builder
  private homeTabHighlight(index: number) {
    Stack() {
      Column()
        .width('92%').constraintSize({ maxWidth: 56 }).height(46)
        .borderRadius(18).backgroundColor(this.themePrimaryContainer)
        .opacity(this.homeTabItemWidth > 0 || this.homeTabSelected(index) ? 1 : 0)
        .translate({ x: (this.homeTabHighlightPosition - index) * this.homeTabItemWidth })
    }.width('100%').height('100%')
      .clipShape(this.homeTabItemWidth > 0 ?
        new RectShape({ width: this.homeTabItemWidth + 1, height: HOME_TAB_HEIGHT }).position({ x: -0.5, y: 0 }) :
        undefined)
      .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
  }

  @Builder
  private homeTab(label: string, index: number) {
    Stack({ alignContent: Alignment.Center }) {
      if (!this.homeNavigationRail) {
        this.homeTabHighlight(index)
      }
      Column({ space: this.homeNavigationRail ? 4 : 2 }) {
        Stack({ alignContent: Alignment.Center }) {
          HomeTabIcon({ index, motion: this.homeTabIconMotion[index], color: this.homeTabColor(index) })
          if (index === 1 && this.showUpdatesCountBadge && this.mangaList.some((m: MangaSummary): boolean => m.unreadCount > 0)) {
            Text(`${this.mangaList.reduce((acc: number, m: MangaSummary): number => acc + (m.unreadCount > 0 ? m.unreadCount : 0), 0)}`)
              .fontSize(10)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
              .backgroundColor('#B3261E')
              .padding({ left: 5, right: 5, top: 1, bottom: 1 })
              .borderRadius(8)
              .position({ x: this.homeNavigationRail ? 36 : 32, y: 0 })
          }
        }
        .width(this.homeNavigationRail ? 64 : 52)
        .height(this.homeNavigationRail ? 32 : 26)
        .borderRadius(16)
        .backgroundColor(this.homeNavigationRail && this.homeTabSelected(index) ? this.themePrimaryContainer : Color.Transparent)
        Text(label).fontSize(12).lineHeight(16).maxLines(1)
          .fontWeight(this.homeTabSelected(index) ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(this.homeTabColor(index))
      }
      .width('100%').height('100%').justifyContent(FlexAlign.Center)
    }
    .width('100%')
    .height('100%')
    .onSizeChange((_: SizeOptions, size: SizeOptions) => {
      if (!this.homeNavigationRail && Number(size.width) > 0) this.homeTabItemWidth = Number(size.width);
    })
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) this.homeTabDropGuardUntil = 0;
    })
    .priorityGesture(GestureGroup(GestureMode.Sequence,
      LongPressGesture({ fingers: 1, duration: 400 }).onAction((event?: GestureEvent) => {
        const finger = event?.fingerList.find((item: FingerInfo): boolean => item !== undefined);
        this.homeTabDragPressY = finger?.localY ?? HOME_TAB_HEIGHT / 2;
      }),
      PanGesture({ fingers: 1, direction: PanDirection.All, distance: 4 })
        .onActionStart((event?: GestureEvent) => {
          if (!this.floatingHomeTabs() || !this.homeTabSelected(index) || this.homeTabItemWidth <= 0) return;
          this.stopHomeTabHighlight();
          this.homeTabDragOrigin = index;
          this.homeTabDragCanDrop = true;
          this.updateHomeTabDrag(index, event);
        })
        .onActionUpdate((event?: GestureEvent) => this.updateHomeTabDrag(index, event))
        .onActionEnd((event?: GestureEvent) => {
          this.updateHomeTabDrag(index, event);
          this.finishHomeTabDrag(index, true);
        })
    ).onCancel(() => this.finishHomeTabDrag(index, false)))
    .accessibilityText(label)
    .accessibilitySelected(this.homeTabSelected(index))
  }

  @Builder
  private appContent() {
    // The tab shell is ALWAYS mounted and full-screen pages are stacked on top of
    // it. The previous mutually-exclusive if/else chain unmounted the whole
    // `Column`+`Tabs` subtree whenever the reader opened, which destroyed every
    // @State inside BrowsePage / SourceBrowsePage and sent the user back to the
    // source list on return. Keeping the shell alive preserves in-source browse
    // state (query, results, page, drill-down) across a reader round trip.
    Stack() {
      Column() {
        if (this.downloadedOnly) {
          Row() {
            Text('仅显示已下载').fontSize(12).fontColor('#FFFFFF').fontWeight(FontWeight.Medium)
          }.width('100%').justifyContent(FlexAlign.Center).padding({ top: 4, bottom: 4 }).backgroundColor('#5B5370')
        }
        if (this.incognitoMode) {
          Row() {
            Text('无痕模式已开启').fontSize(12).fontColor('#FFFFFF').fontWeight(FontWeight.Medium)
          }.width('100%').justifyContent(FlexAlign.Center).padding({ top: 4, bottom: 4 }).backgroundColor(this.themePrimary)
        }
        Tabs({
          barPosition: this.homeNavigationRail ? BarPosition.Start : BarPosition.End,
          controller: this.homeTabsController
        }) {
          TabContent() { this.libraryContent() }.tabBar(this.homeTab('书架', 0))
            .backgroundColor(this.themeShellBg)
            .zIndex(this.incomingHomeTab === 0 ? 1 : 0)
            .translate({ x: this.homeTabOffset(0) })
          TabContent() {
            if (this.updatesOpen || this.incomingHomeTab === 1 || this.outgoingHomeTab === 1) {
              UpdatesPage({
                open: this.updatesOpen,
                readerOpen: this.readerOpen,
                selectedMangaId: this.selectedMangaId,
                selectedChapterId: this.selectedChapterId,
                readerTitle: this.readerTitle,
                homeTab: true,
                emptyFaceVisit: this.homeFaceVisits[1],
                bottomSpacing: this.homeContentEndOffset(),
                calendarWide: this.homeNavigationRail,
                onOpenManga: (mangaId: string): void => this.openUpdateDetails(mangaId)
              });
            }
          }.tabBar(this.homeTab('更新', 1))
            .backgroundColor(this.themeShellBg)
            .zIndex(this.incomingHomeTab === 1 ? 1 : 0)
            .translate({ x: this.homeTabOffset(1) })
          TabContent() {
            Column() {
              Row() {
                if (this.historySearchOpen) {
                  Button({ type: ButtonType.Normal }) {
                    SymbolGlyph($r('sys.symbol.arrow_left')).fontSize(22).fontColor([this.themeSubtext])
                  }.width(48).height(48).backgroundColor(Color.Transparent)
                    .accessibilityText('返回').onClick(() => this.closeHistorySearch())
                  TextInput({ placeholder: '搜索历史', text: this.historyQuery })
                    .onFocus(() => this.historySearchKeyboard.resize(this.getUIContext()))
                    .onBlur(() => this.historySearchKeyboard.restore())
                    .onDisAppear(() => this.historySearchKeyboard.restore())
                    .id('historySearchInput').layoutWeight(1).height(44).enterKeyType(EnterKeyType.Search)
                    .transition(searchMotion())
                    .onAppear(() => { if (this.activeTab === 2 && this.historySearchOpen) focusControl.requestFocus('historySearchInput'); })
                    .onSubmit(() => this.getUIContext().getFocusController().clearFocus())
                    .onChange((query: string) => {
                      this.historyQuery = query;
                      this.filterHistory();
                    })
                  if (this.historyQuery.length > 0) {
                    Button({ type: ButtonType.Normal }) {
                      SymbolGlyph($r('sys.symbol.xmark')).fontSize(22).fontColor([this.themeSubtext])
                    }.width(48).height(48).backgroundColor(Color.Transparent)
                      .focusOnTouch(false)
                      .accessibilityText('清空搜索').onClick(() => {
                      this.historyQuery = '';
                      this.filterHistory();
                    })
                  }
                } else {
                  Text('历史').fontSize(22).fontColor(this.themeText).fontWeight(FontWeight.Medium).layoutWeight(1)
                  Button({ type: ButtonType.Normal }) {
                    SymbolGlyph($r('sys.symbol.magnifyingglass')).fontSize(22).fontColor([this.themeSubtext]).accessibilityLevel('no')
                  }
                  .width(48).height(48).backgroundColor('#00000000').accessibilityText('搜索历史')
                  .onClick(() => this.historySearchOpen = true)
                  Button({ type: ButtonType.Normal }) {
                    this.shelfToolbarIcon('M 3 6 H 16 V 8 H 3 Z M 5 9 H 14 L 13 20 H 6 Z M 7 3 H 12 V 5 H 7 Z M 17 10 H 22 V 12 H 17 Z M 17 15 H 21 V 17 H 17 Z', this.themeSubtext)
                  }
                  .width(48).height(48).backgroundColor('#00000000').accessibilityText('清空全部历史')
                  .enabled(this.historyList.length > 0).onClick(() => this.confirmClearHistory())
                }
              }
              .width('100%').height(56).padding({ left: 16, right: 4 })
              if (this.historyReadError && this.visibleHistory.length > 0) {
                Text(this.historyReadError).fontSize(12).fontColor('#B3261E')
              }
              if (this.historyNotice.length > 0) {
                Text(this.historyNotice)
                  .fontSize(12)
                  .fontColor(this.themeSubtext)
                  .margin({ bottom: 10 })
              }
              if (!this.historyLoaded) {
                Column() {
                  LoadingProgress().width(32).height(32).accessibilityText('正在读取历史')
                }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
                  .onClick(() => { if (this.historySearchOpen) this.getUIContext().getFocusController().clearFocus(); })
              } else if (this.historyReadError && this.visibleHistory.length === 0) {
                Column() {
                  Text(this.historyReadError).fontSize(15).fontColor('#B3261E')
                }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center).padding(16)
                  .onClick(() => { if (this.historySearchOpen) this.getUIContext().getFocusController().clearFocus(); })
              } else if (this.visibleHistory.length === 0) {
                Scroll() {
                  Column() {
                    EmptyStateFace({ visit: this.homeFaceVisits[2] })
                    Text(this.historyQuery.length > 0 ? '没有结果' : '最近没有阅读')
                      .fontSize(14).fontColor(this.themeSubtext).textAlign(TextAlign.Center).margin({ top: 8 })
                  }.width('100%').height('100%').justifyContent(FlexAlign.Center)
                }.width('100%').layoutWeight(1).scrollBar(BarState.Off)
                  .contentEndOffset(this.homeContentEndOffset())
                  .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
                  .onClick(() => { if (this.historySearchOpen) this.getUIContext().getFocusController().clearFocus(); })
              } else {
                List() {
                  ForEach(this.visibleHistory, (row: HistoryDisplayRow) => {
                    ListItem() {
                      Column() {
                        if (row.heading.length > 0) {
                          Text(row.heading)
                            .fontSize(13).fontWeight(FontWeight.Medium).fontColor(this.themeSubtext)
                            .width('100%').padding({ left: 16, top: 8, bottom: 8 })
                        }
                        Row({ space: 16 }) {
                          Stack() {
                            Text(row.item.mangaTitle.substring(0, 1)).fontColor(this.themeSubtext)
                            if (!row.manga?.customCoverUri && isManwaCoverUri(row.manga?.coverUri)) {
                              ManwaCoverImage({ uri: row.manga?.coverUri ?? '', coverWidth: 56, coverHeight: 80,
                                radius: 4, fallback: row.item.mangaTitle.substring(0, 1) })
                            } else if (row.manga?.customCoverUri || row.manga?.coverUri) {
                              Image(row.manga?.customCoverUri ?? row.manga?.coverUri)
                                .width(56).height(80).objectFit(ImageFit.Cover).borderRadius(4)
                            }
                          }
                          .width(56).height(80).backgroundColor(this.themeCardBg).borderRadius(4)
                          .accessibilityText('打开漫画详情')
                          .onClick(() => { if (row.manga) this.openDetails(row.manga); })
                          Column({ space: 4 }) {
                            Text(row.item.mangaTitle).fontSize(14).fontColor(this.themeText).fontWeight(600)
                              .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
                            Text(row.item.chapterNumber !== undefined && Number.isFinite(row.item.chapterNumber) && row.item.chapterNumber > -1 ?
                              `第 ${Number(row.item.chapterNumber.toFixed(3))} 章 - ${row.time}` : row.time).fontSize(14).fontColor(this.themeSubtext)
                              .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
                          }
                          .alignItems(HorizontalAlign.Start).justifyContent(FlexAlign.Center).height('100%').layoutWeight(1)
                          .onClick(() => {
                            this.selectedMangaId = row.item.mangaId;
                            this.selectedChapterId = row.item.chapterId;
                            this.readerTitle = row.item.mangaTitle;
                            this.readerOpen = true;
                          })
                          if (row.manga && !row.manga.favorite) {
                            Button({ type: ButtonType.Normal }) {
                              this.shelfToolbarIcon('M 12 21.35 L 10.55 20.03 C 5.4 15.36 2 12.28 2 8.5 A 5.5 5.5 0 0 1 12 5.36 A 5.5 5.5 0 0 1 22 8.5 C 22 12.28 18.6 15.36 13.45 20.04 Z', this.themeSubtext)
                            }
                            .width(48).height(48).backgroundColor('#00000000').accessibilityText('加入书架')
                            .enabled(!this.historyFavoriteSaving)
                            .onClick(() => { this.addHistoryFavorite(row.item.mangaId); })
                          }
                          Button({ type: ButtonType.Normal }) {
                            this.shelfToolbarIcon('M 4 6 H 20 V 8 H 4 Z M 6 9 H 18 L 17 21 H 7 Z M 9 3 H 15 V 5 H 9 Z', this.themeSubtext)
                          }
                          .width(48).height(48).backgroundColor('#00000000').accessibilityText('移除历史')
                          .onClick(() => this.confirmRemoveHistory(row.item))
                        }
                        .width('100%').height(96).padding({ left: 16, right: 4 })

                      }
                    }
                    // readAt is in the key because 继续阅读 targets this very row:
                    // reusing a row whose timestamp changed would open the previous
                    // chapter. chapterId covers the manga-level 清空该漫画 case.
                  }, (row: HistoryDisplayRow) =>
                    `${row.item.mangaId}:${row.item.chapterId}:${row.item.readAt}:${row.heading}:${row.time}:${row.manga?.favorite}:${row.manga?.customCoverUri ?? row.manga?.coverUri ?? ''}`)
                }
                .width('100%')
                .layoutWeight(1)
                .contentEndOffset(this.homeContentEndOffset())
                .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
                .onClick(() => { if (this.historySearchOpen) this.getUIContext().getFocusController().clearFocus(); })
              }
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
          }.tabBar(this.homeTab('历史', 2))
            .backgroundColor(this.themeShellBg)
            .zIndex(this.incomingHomeTab === 2 ? 1 : 0)
            .translate({ x: this.homeTabOffset(2) })
          TabContent() {
            BrowsePage({
              tabletLayout: this.homeNavigationRail,
              sourceOpen: this.sourceBrowseOpen,
              globalOpen: this.browseGlobalSearchOpen,
              bottomSpacing: this.homeContentEndOffset(),
              readerOpen: this.readerOpen,
              selectedMangaId: this.selectedMangaId,
              selectedChapterId: this.selectedChapterId,
              readerTitle: this.readerTitle,
              onOpenManga: (item: MangaSummary): void => this.openDetails(item)
            })
          }.tabBar(this.homeTab('浏览', 3))
            .backgroundColor(this.themeShellBg)
            .zIndex(this.incomingHomeTab === 3 ? 1 : 0)
            .translate({ x: this.homeTabOffset(3) })
          TabContent() {
            Column() {
              Scroll() {
                Column({ space: 10 }) {
                  Row() {
                    Image($r('app.media.about_mihon')).width(64).height(64).objectFit(ImageFit.Contain)
                      .fillColor(this.themeText)
                      .accessibilityLevel('no')
                  }
                  .width('100%')
                  .justifyContent(FlexAlign.Center)
                  .padding({ top: 28, bottom: 28 })
                  Column() {
                    Row({ space: 18 }) {
                      Stack() {
                        Image($r('app.media.more_downloaded_only')).width(24).height(24)
                          .fillColor(this.themePrimary).accessibilityLevel('no')
                      }.width(28)
                      Column({ space: 4 }) {
                        Text('仅显示已下载').fontSize(16).fontColor(this.themeText)
                        Text('书架只显示已下载的漫画').fontSize(13).fontColor(this.themeSubtext)
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                      .onClick(() => {
                        this.downloadedOnly = !this.downloadedOnly;
                        this.refreshLibrary();
                      })
                      Toggle({ type: ToggleType.Switch, isOn: this.downloadedOnly })
                        .selectedColor(this.themePrimary)
                        .accessibilityText('仅显示已下载')
                        .onChange((value: boolean) => {
                          this.downloadedOnly = value;
                          this.refreshLibrary();
                        })
                    }
                    .width('100%')
                    .padding({ left: 16, right: 16, top: 12, bottom: 12 })
                    Divider().color(this.themeDivider).margin({ left: 62, right: 16 })
                    Row({ space: 18 }) {
                      Stack() {
                        SymbolGlyph($r('sys.symbol.eye_slash')).fontSize(24)
                          .fontColor([this.themePrimary]).accessibilityLevel('no')
                      }.width(28)
                      Column({ space: 4 }) {
                        Text('无痕模式').fontSize(16).fontColor(this.themeText)
                        Text('暂停记录阅读历史').fontSize(13).fontColor(this.themeSubtext)
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                      .onClick(() => { this.toggleIncognitoMode(!this.incognitoMode); })
                      Toggle({ type: ToggleType.Switch, isOn: this.incognitoMode })
                        .selectedColor(this.themePrimary)
                        .accessibilityText('无痕模式')
                        .onChange((value: boolean) => {
                          if (value !== this.incognitoMode) this.toggleIncognitoMode(value);
                        })
                    }
                    .width('100%')
                    .padding({ left: 16, right: 16, top: 12, bottom: 12 })

                  }
                  .width('calc(100% - 32vp)').backgroundColor(this.themeDark || this.themePreset !== 'default' ? this.themeCardBg : '#FFFFFF')
                  .borderRadius(20).clip(true)
                  Column() {
                    this.moreRow($r('sys.symbol.arrow_down_to_line'), '下载队列', () => this.openMorePanel('downloads'), this.downloadQueueSubtitle)
                    this.moreRow($r('app.media.more_categories'), '分类', () => this.openMorePanel('categories'), '', true)
                    this.moreRow($r('app.media.more_statistics'), '统计', () => this.openMorePanel('stats'), '', true)
                    this.moreRow($r('sys.symbol.externaldrive'), '数据与存储', () => this.openMorePanel('settings', '数据与存储'))
                  }
                  .width('calc(100% - 32vp)').backgroundColor(this.themeDark || this.themePreset !== 'default' ? this.themeCardBg : '#FFFFFF')
                  .borderRadius(20).clip(true)
                  Column() {
                    this.moreRow($r('sys.symbol.gearshape'), '设置', () => this.openMorePanel('settings'))
                    this.moreRow($r('sys.symbol.info_circle'), '关于', () => this.openMorePanel('settings', '关于'))
                    this.moreRow($r('app.media.more_help'), '帮助', () => this.openMorePanel('help'), '', true)
                  }
                  .width('calc(100% - 32vp)').backgroundColor(this.themeDark || this.themePreset !== 'default' ? this.themeCardBg : '#FFFFFF')
                  .borderRadius(20).clip(true)
                }
                .alignItems(HorizontalAlign.Center)
                .width('100%')
                .padding({ bottom: 20 })
              }
              .align(Alignment.Top)
              .contentEndOffset(this.homeContentEndOffset())
              .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
              .width('100%')
              .layoutWeight(1)
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
            .height('100%')
            .backgroundColor(this.moreSurface())
          }.tabBar(this.homeTab('更多', 4))
            .backgroundColor(this.moreSurface())
            .zIndex(this.incomingHomeTab === 4 ? 1 : 0)
            .translate({ x: this.homeTabOffset(4) })
        }
        .customContentTransition(this.floatingHomeTabs() ?
          (from: number, to: number): TabContentAnimatedTransition => this.slideHomeTab(from, to) : undefined)
        .onContentWillChange((_: number, target: number): boolean =>
          this.homeTabDragOrigin < 0 && (Date.now() >= this.homeTabDropGuardUntil || target === this.homeTabDropTarget))
        .onAnimationStart((_: number, targetIndex: number) => {
          this.highlightedHomeTab = targetIndex;
          this.homeFaceVisits[targetIndex] += 1;
        })
        .onAnimationEnd((index: number) => {
          if (index === this.incomingHomeTab) {
            this.activeTab = index;
            this.incomingHomeTab = -1;
            this.outgoingHomeTab = -1;
          }
        })
        .onChange((index: number) => {
          if (this.incomingHomeTab < 0) this.activeTab = index;
        })
        .barMode(BarMode.Fixed)
        .animationDuration(180)
        .vertical(this.homeNavigationRail)
        .barWidth(this.homeNavigationRail ? (this.browseOverlayIsVisible() || this.shelfGlobalSearchOpen ? 0 : 80) : undefined)
        .barHeight(this.homeNavigationRail ? undefined : this.floatingHomeTabs() ? HOME_TAB_HEIGHT : 0, true)
        .barOverlap(!this.homeNavigationRail)
        .barFloatingStyle(this.floatingHomeTabs() ? {
          barWidth: { smallBarWidth: 316, mediumBarWidth: 328, largeBarWidth: 328 },
          barSideMargin: 16,
          barBottomMargin: HOME_TAB_BOTTOM_MARGIN + this.bottomInset,
          maskColor: Color.Transparent,
          systemMaterial: this.homeBarMaterial
        } : undefined)
        .barBackgroundColor(this.homeTabSurface())
        .barBackgroundBlurStyle(this.homeNavigationRail ? BlurStyle.COMPONENT_THICK : BlurStyle.NONE)
        .scrollable(false)
        .expandSafeArea([SafeAreaType.SYSTEM], this.floatingHomeTabs() ? [] : [SafeAreaEdge.TOP])
        .layoutWeight(1)
      }
      .width('100%')
      .height(LayoutPolicy.matchParent)
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.BOTTOM])
      .backgroundColor(this.activeTab === 4 ? this.moreSurface() : this.themeShellBg)
      .visibility(this.detailsOpen || (!this.morePanelOpen() && (this.settingsOpen || this.manageOpen)) ||
        this.readerOpen || this.backupOpen ||
        this.detailMigrationOpen || this.migrationReaderOpen ? Visibility.Hidden : Visibility.Visible)
      .accessibilityLevel(this.morePanelMounted || this.detailsOpen || this.settingsOpen ||
        this.shelfGlobalSearchOpen || this.readerOpen || this.manageOpen || this.backupOpen ||
        this.detailMigrationOpen || this.migrationReaderOpen ? 'no-hide-descendants' : 'auto')
      .onAreaChange((_: Area, area: Area) => {
        if (SearchKeyboardAvoidance.isActive()) return;
        const width = Number(area.width);
        const height = Number(area.height);
        this.lastShellWidth = width;
        this.lastShellHeight = height;
        publishWindowMetrics(width, height);
        this.homeNavigationRail = resolveTabletUi((this.appTabletUiMode as TabletUiMode) ?? 'automatic', width, height);
      })
      .onVisibleAreaChange([0, 0.5], (isVisible: boolean) => {
        this.homeShellVisible = isVisible;
        this.syncBrowseNavigationBars();
      })

      // Foreground layers. Every page here paints an opaque background, so it is
      // safe to draw them over the still-mounted shell.
      if (this.shelfFilterOpen && this.activeTab === 0 && !this.selectingShelf &&
        !this.manageOpen && !this.detailsOpen && !this.settingsOpen) {
        this.shelfFilterPanel()
      }
      if (this.detailsOpen) {
        Column() {
          MangaDetailsPage({
            tabletLayout: this.homeNavigationRail,
            title: this.readerTitle,
            metadata: this.selectedMangaDetails,
            coverUri: this.selectedMangaCover,
            onRemoteDisplayChanged: (title: string, uri: string) => {
              this.readerTitle = title;
              this.selectedMangaCover = uri;
              this.refreshLibrary();
            },
            customCover: this.selectedCustomCover,
            onCoverChanged: (uri: string) => { this.selectedCustomCover = uri; this.refreshLibrary(); },
            favorite: this.selectedMangaFavorite,
            onFavoriteChanged: (favorite: boolean) => { this.selectedMangaFavorite = favorite; this.refreshLibrary(); this.refreshHistory(); },
            mangaId: this.selectedMangaId,
            detailsOpen: this.detailsOpen,
            detailForeground: !this.detailMigrationOpen && !this.migrationReaderOpen,
            readerOpen: this.readerOpen,
            selectedChapterId: this.selectedChapterId,
            chapterScrollIndex: this.detailsChapterScrollIndex,
            onMigrate: () => { this.detailMigrationOpen = true; }
          })
        }.width('100%').height(LayoutPolicy.matchParent)
          .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.BOTTOM])
          .transition(pageMotion()).visibility(this.readerOpen ? Visibility.Hidden : Visibility.Visible)
          .accessibilityLevel(this.readerOpen ? 'no-hide-descendants' : 'auto')
      } else if (!this.readerOpen && this.settingsOpen && !this.morePanelOpen()) {
        Column() { this.settingsPage(false) }.width('100%').height(LayoutPolicy.matchParent)
          .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.BOTTOM]).transition(pageMotion())
      }
      if (this.shelfGlobalSearchOpen) {
        Column() {
          GlobalSearchPage({
            tabletLayout: this.homeNavigationRail,
            open: this.shelfGlobalSearchOpen,
            initialQuery: this.searchQuery.trim(),
            backHandlerKey: 'shelfGlobalSearch',
            readerOpen: this.readerOpen,
            selectedMangaId: this.selectedMangaId,
            selectedChapterId: this.selectedChapterId,
            readerTitle: this.readerTitle
          })
        }.width('100%').height(LayoutPolicy.matchParent)
          .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.BOTTOM]).transition(searchMotion())
      }
      if (this.readerOpen) {
        ReaderPage({
          title: this.readerTitle,
          mangaId: this.selectedMangaId,
          chapterId: this.selectedChapterId,
          readerOpen: this.readerOpen,
          onOpenDetails: (mangaId: string) => {
            libraryRuntime.getRepository().listManga().then((items: MangaSummary[]) => {
              if (!this.readerOpen || this.selectedMangaId !== mangaId) return;
              const item = items.find((manga: MangaSummary): boolean => manga.id === mangaId);
              if (!item) return;
              this.openDetails(item);
              this.readerOpen = false;
            }).catch(() => {
              this.getUIContext().getPromptAction().showToast({ message: '无法打开作品详情' });
            });
          },
          onCoverChanged: (mangaId: string, uri: string) => {
            if (this.selectedMangaId === mangaId) this.selectedCustomCover = uri;
            this.refreshLibrary();
          }
        }).transition(pageMotion());
      }
      if (this.morePanelMounted && !this.readerOpen) {
        this.morePanel()
      } else if (this.manageOpen) {
        Column() { this.categoryManagerPage() }.width('100%').height(LayoutPolicy.matchParent)
          .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.BOTTOM]).transition(pageMotion())
      }
      if (this.backupOpen) {
        Column() {
          BackupRestorePage({ open: this.backupOpen, pickOnOpen: this.pickBackupOnOpen })
        }.width('100%').height(LayoutPolicy.matchParent)
          .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.BOTTOM]).transition(pageMotion())
      }
      if (this.detailMigrationOpen) {
        Column() {
          GlobalSearchPage({
            tabletLayout: this.homeNavigationRail,
            open: this.detailMigrationOpen,
            initialQuery: this.readerTitle,
            migrationOriginId: this.selectedMangaId,
            migrationOriginSourceId: this.selectedMangaSourceId,
            backHandlerKey: 'detailMigrationSearch',
            onMigrationCommitted: (replaced: boolean): void => {
              if (replaced) this.selectedMangaFavorite = false;
              this.refreshLibrary();
            },
            readerOpen: this.migrationReaderOpen,
            selectedMangaId: this.migrationMangaId,
            selectedChapterId: this.migrationChapterId,
            readerTitle: this.migrationReaderTitle
          })
        }.width('100%').height(LayoutPolicy.matchParent)
          .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.BOTTOM]).transition(pageMotion())
      }
      if (this.migrationReaderOpen) {
        ReaderPage({
          title: this.migrationReaderTitle,
          mangaId: this.migrationMangaId,
          chapterId: this.migrationChapterId,
          readerOpen: this.migrationReaderOpen
        }).transition(pageMotion());
      }
    }
    .width('100%')
    .height('100%')
    .visibility(this.appLockBlocked ? Visibility.Hidden : Visibility.Visible)
    .enabled(!this.appLockBlocked)
    .accessibilityLevel(this.appLockBlocked ? 'no-hide-descendants' : 'auto')
  }

  private hasDetailStatusCover(): boolean {
    return this.detailCoverStatus.uri.length > 0 && !this.readerOpen && !this.migrationReaderOpen &&
      !this.appLockBlocked;
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      if (!this.readerOpen && !this.migrationReaderOpen) {
        Column()
          .width('100%').height('100%')
          .backgroundColor(this.activeTab === 4 && !this.appLockBlocked && !this.backupOpen
            ? this.moreSurface() : this.themeBg)
          .expandSafeArea([SafeAreaType.SYSTEM],
            [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM, SafeAreaEdge.START, SafeAreaEdge.END])
          .hitTestBehavior(HitTestMode.None)
          .accessibilityLevel('no')
      }
      Column() { this.appContent() }
        .width('100%').height('100%').padding({ top: this.hasDetailStatusCover() ? this.topInset : 0 })
      if (this.hasDetailStatusCover() && this.detailCoverStatus.opacity > 0) {
        Stack({ alignContent: Alignment.Top }) {
          DetailCoverArtwork({
            uri: this.detailCoverStatus.uri,
            artworkHeight: this.detailCoverStatus.height + this.topInset
          })
        }
        .width('100%').height(this.topInset).clip(true)
        .opacity(this.detailCoverStatus.opacity)
        .hitTestBehavior(HitTestMode.None).accessibilityLevel('no-hide-descendants')
      }
      if (this.appLockBlocked) {
        Column({ space: 16 }) {
          Text('应用已锁定').fontSize(22).fontWeight(FontWeight.Medium)
          if (this.appLockError) Text(this.appLockError).fontSize(14).fontColor('#B3261E')
          Button(this.appLockBusy ? '认证中…' : '解锁 Honya').enabled(!this.appLockBusy)
            .onClick(() => { appLock.unlock(); })
        }
        .width('100%').height('100%').padding(24).justifyContent(FlexAlign.Center)
        .backgroundColor(this.themeBg)
      }
    }
    .width('100%').height(LayoutPolicy.matchParent)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], this.hasDetailStatusCover() ? [LayoutSafeAreaEdge.TOP] : [])
    .backgroundColor(this.themeBg)
  }
}
