import { emitter } from '@kit.BasicServicesKit';
import { EmptyStateFace } from './components/EmptyStateFace';
import { SearchKeyboardAvoidance } from './components/SearchKeyboardAvoidance';
import { showPageAlert, openPageDialog, hasPageDialog, pageSheetOptions, sheetCloseIcon } from './components/PageDialogs';
import { SHEET_RESIZE_MOTION, searchMotion } from './components/PageMotion';
import { ReaderFlashSettings, readReaderFlashSettings } from '../core/reader/ReaderDisplayPreferences';
import { window } from '@kit.ArkUI';
import statvfs from '@ohos.file.statvfs';
import { bundleManager, common } from '@kit.AbilityKit';
import { webview } from '@kit.ArkWeb';
import deviceInfo from '@ohos.deviceInfo';
import pasteboard from '@ohos.pasteboard';
import util from '@ohos.util';
import { RULE_REPOSITORY_CHANGED, RuleRepositoryView } from './components/RuleRepositoryView';
import { ReaderFlashOptions } from './components/ReaderFlashOptions';
import { MANGADEX_REPORTING_NOTICE, sourcePreferences } from '../core/data/SourcePreferences';
import { ruleRepositoryRuntime } from '../core/source/RuleRepositoryRuntime';
import { DEFAULT_USER_AGENT, SOURCE_DOH_PROVIDERS, SourceDohProvider } from '../core/source/rules/LegadoHttp';
import { mangaUpdatesRuntime } from '../core/tracking/MangaUpdatesRuntime';
import { backDispatcher } from '../core/navigation/BackDispatcher';
import { readReaderLongTap, saveReaderLongTap, readDrawUnderCutout, saveDrawUnderCutout, readReaderFullscreen, saveReaderFullscreen, ReaderVerticalNavigatorSettings, readReaderVerticalNavigator, saveReaderVerticalNavigator, readShowPageNumber, saveShowPageNumber, readKeepScreenOn, saveKeepScreenOn, readShowReadingMode, saveShowReadingMode, readReaderTheme, saveReaderTheme, readReaderOrientation, saveReaderOrientation,
  READER_ORIENTATION_LABELS, readReaderCrop, saveReaderCrop, resetMangaReaderOrientations,
  DEFAULT_READER_CHAPTER_SKIPS, ReaderChapterSkipKind, ReaderChapterSkipSettings,
  readReaderChapterSkips, saveReaderChapterSkip, readWifiOnlyPreload, saveWifiOnlyPreload, readWebtoonSidePadding, saveWebtoonSidePadding, readChapterTransition, saveChapterTransition, readPageTransitions, savePageTransitions } from '../core/reader/ReaderDisplayPreferences';
import { LibraryRepository } from '../core/library/LibraryRepository';
import { LibraryCategory, ReaderModeChoice, readerModeLabel, ReaderSettings, READER_MODE_CHOICES, UpdateScheduleState } from '../core/domain/Models';
import { libraryRuntime } from '../core/data/LibraryRuntime';
import { screenPrivacy, SECURE_SCREEN_LABELS, SecureScreenMode } from '../core/data/ScreenPrivacy';
import { appLock, APP_LOCK_DELAYS, APP_LOCK_DELAY_LABELS } from '../core/data/AppLock';
import { APP_DATE_FORMATS, AppAppearanceTheme, AppDatePreferences, appTimeFormatter,
  DEFAULT_APPEARANCE_THEME, DEFAULT_SYSTEM_TIME_DISPLAY, formatAppDate, readAppAppearanceTheme,
  readAppDatePreferences, saveAppAppearanceTheme, saveAppDatePreferences, SystemTimeDisplay } from '../core/data/AppearancePreferences';
import {
  APP_THEME_OPTIONS, AppThemeMode, AppThemeOption, AppThemePreset, DEFAULT_LIGHT_MORE_BG,
  TABLET_UI_MODE_LABELS, TABLET_UI_MODE_OPTIONS, TabletUiMode, resolveTabletUi
} from '../core/data/ThemePalette';
import { sourceRuntime } from '../core/source/SourceRuntime';
import { DEFAULT_UPDATE_INTERVAL_MS, MAX_UPDATE_INTERVAL_MS, MIN_UPDATE_INTERVAL_MS, normalizeInterval, scheduleDescription, updateIntervalLabel } from '../core/data/UpdateSchedule';
import { activeUpdateCheck, runManualUpdateCheck } from '../core/data/ForegroundUpdateCheck';
import { AutoDownloadScope, LibraryUpdateOutcome, LibraryUpdateProgress, refreshLibraryCovers } from '../core/data/LibraryUpdateRuntime';
import { createLibraryUpdater, DOWNLOAD_AHEAD_AMOUNTS, LIBRARY_UPDATE_DEVICE_OPTIONS, LIBRARY_UPDATE_SKIP_OPTIONS,
  ReadDownloadDeletion, updatesPreferences } from '../core/data/UpdatesPreferences';
import { FeatureState, HarmonyFeatureSnapshot } from '../core/platform/HarmonyFeatures';
import { UnsupportedHarmonyFeatureService } from '../core/platform/UnsupportedHarmonyFeatureService';
import { BackupCreateOptions, canCreateBackupOptions, DEFAULT_BACKUP_CREATE_OPTIONS } from '../core/backup/BackupCreateRuntime';
import { backupFileWriterRuntime, BackupExportResult } from '../core/backup/BackupFileWriter';
import { backupFileReaderRuntime } from '../core/backup/BackupFileReader';
import { AUTOMATIC_BACKUP_LABELS, getAutomaticBackupLabel, setAutomaticBackupLabel } from '../core/backup/AutomaticBackup';
import { localComicImportRuntime } from '../core/reader/LocalComicImportRuntime';
import { imageRuntime } from '../core/reader/ImageRuntime';
import { downloadRuntime } from '../core/reader/DownloadRuntime';
import { DEFAULT_DOWNLOAD_NAMING, DownloadNamingOptions } from '../core/reader/DownloadNaming';

type ExportStage = 'idle' | 'exporting' | 'done' | 'error';

const READ_DOWNLOAD_DELETION_LABELS: string[] = ['关闭', '刚才读完的章节', '倒数第二个已读章节',
  '倒数第三个已读章节', '倒数第四个已读章节', '倒数第五个已读章节'];

interface SettingsSearchEntry {
  alias?: string;
  target?: string;
  title: string;
  section: string;
  summary?: string;
  group?: string;
  requiresAutoDownload?: boolean;
}

const SECURE_SCREEN_SUMMARY = '阻止截屏，并在切换后台时隐藏预览图';
const NOTIFICATION_PRIVACY_SUMMARY = '书架更新通知只显示更新数量';

const FOREGROUND_UPDATE_SUMMARY = '用户显式开启；仅在应用回到前台时按间隔检查，不是后台定时任务';

const RELEASE_PREDICTION_SUMMARY = '检查书架时跳过预测更新日期尚未到来的漫画';

const DOWNLOAD_PARALLEL_PAGES_SUMMARY = '每个图源同时下载的页数';

const AUTO_DOWNLOAD_SUMMARY = '检查更新发现新章节时加入下载队列';

const SETTINGS_SEARCH_SECTION_ORDER: string[] = ['外观', '书架', '阅读器', '下载', '进度记录', '浏览', '数据与存储', '安全', '高级'];

const VERBOSE_LOGGING_SUMMARY = '将书源和图片请求的详细日志打印到系统日志。';

const SENSITIVE_HEADERS_SUMMARY = '隐藏 Authorization 和 Auth 的值，发布构建始终开启。';

const CLEAR_SOURCE_COOKIES_SUMMARY = '清理应用内图源 WebView 的 Cookie，包括隐私会话。';

const CLEAR_WEB_DATA_SUMMARY = '清理 WebView 的 Cookie 和站点存储。';

const EXTENSION_STORES_SUMMARY = '管理规则仓库订阅与本地图源规则';

const RESET_READER_OVERRIDES_SUMMARY = '让所有作品跟随全局阅读模式、翻页方向和屏幕方向。';

const SETTINGS_SEARCH_ENTRIES: SettingsSearchEntry[] = [
  { title: '编辑分类', section: '书架', group: '分类' },
  { title: '默认归入分类', alias: '默认分类', section: '书架', group: '分类' },
  { title: '独立分类显示设置', alias: '按分类保存排序与显示', section: '书架', group: '分类' },
  { title: '检查间隔', alias: '自动更新频率', section: '书架', group: '全局更新' },
  { title: '回到前台时自动检查', section: '书架', group: '全局更新', summary: FOREGROUND_UPDATE_SUMMARY },
  { title: '自动更新设备条件', alias: '仅在连接 Wi-Fi 时 充电时', section: '书架', group: '全局更新' },
  { title: '智能跳过更新', alias: '跳过有未读章节 跳过未开始阅读 跳过已完结', section: '书架', group: '全局更新' },
  { title: '预测下次更新时间', alias: '智能更新', section: '书架', group: '全局更新', summary: RELEASE_PREDICTION_SUMMARY },
  { title: '更新分类', alias: '全局更新包含排除分类', section: '书架', group: '全局更新' },
  { title: '自动刷新元数据', alias: '自动刷新封面与详情', section: '书架', group: '全局更新' },
  { title: '显示更新数量角标', alias: '更新图标角标', section: '书架', group: '全局更新' },
  { title: '章节向左滑动', alias: '滑动章节操作', section: '书架', group: '章节滑动' },
  { title: '章节向右滑动', alias: '滑动章节操作', section: '书架', group: '章节滑动' },
  { title: '将重复的已读章节都标记为已读', alias: '读完时标记同话数的重复章节为已读', summary: '读完一个章节后', section: '书架', group: '行为' },
  { title: '隐藏缺失章节提示', alias: '隐藏缺少章节数', section: '书架', group: '行为' },
  { title: '仅连接 Wi-Fi 时', alias: '仅通过 Wi-Fi 下载', section: '下载' },
  { title: '保存为 CBZ 压缩包', section: '下载' },
  { title: '分割超长图片', alias: '分割长图 条漫切图', section: '下载' },
  { title: '同时下载的图源数量', section: '下载' },
  { title: '同时下载的页数', section: '下载', summary: DOWNLOAD_PARALLEL_PAGES_SUMMARY },
  { title: '删除章节', section: '下载' },
  { title: '手动标记为已读后', section: '下载', group: '删除章节' },
  { title: '读完自动删除', section: '下载', group: '删除章节' },
  { title: '允许删除添加了书签的章节', section: '下载', group: '删除章节' },
  { title: '排除的分类', section: '下载', group: '删除章节' },
  { title: '默认阅读模式', alias: '阅读模式', section: '阅读器' },
  { title: '双击缩放动画速度', section: '阅读器' },
  { title: '阅读模式提示', alias: '显示阅读模式提示', section: '阅读器', summary: '开始阅读时，短暂显示当前阅读模式' },
  { title: '显示点击区域提示', alias: '点击区域引导', section: '阅读器' },
  { title: '翻页动画', alias: '条漫点按滚动动画', section: '阅读器' },
  { title: '仅在 Wi-Fi 或有线网络下预加载', section: '阅读器' },
  { title: '默认屏幕方向', section: '阅读器', group: '显示' },
  { title: '背景颜色', alias: '阅读器背景', section: '阅读器', group: '显示' },
  { title: '全屏', section: '阅读器', group: '显示' },
  { title: '使用刘海区域', section: '阅读器', group: '显示' },
  { title: '保持屏幕常亮', section: '阅读器', group: '显示' },
  { title: '显示页码', section: '阅读器', group: '显示' },
  { title: '翻页时闪烁', section: '阅读器', group: 'E-Ink', summary: '减轻墨水屏上的残影' },
  { title: '闪烁时间', section: '阅读器', group: 'E-Ink' },
  { title: '闪烁时间间隔', section: '阅读器', group: 'E-Ink' },
  { title: '闪烁于', section: '阅读器', group: 'E-Ink' },
  { title: '跳过已读章节', section: '阅读器', group: '阅读' },
  { title: '跳过筛选掉的章节', section: '阅读器', group: '阅读' },
  { title: '跳过重复章节', section: '阅读器', group: '阅读' },
  { title: '始终显示章节过渡', section: '阅读器', group: '阅读' },
  { title: '图像缩放类型', alias: '适应屏幕 适应宽度 适应高度 智能适应', section: '阅读器', group: '单页式' },
  { title: '缩放起始位置', section: '阅读器', group: '单页式' },
  { title: '裁剪边缘', alias: '分页阅读裁剪边缘', target: '分页阅读裁剪边缘', section: '阅读器', group: '单页式' },
  { title: '双页拆分宽图', alias: '宽图拆分双页', section: '阅读器', group: '单页式' },
  { title: '侧边留白', alias: '左右留白', section: '阅读器', group: '条漫' },
  { title: '裁剪边缘', alias: '连续阅读裁剪边缘', target: '连续阅读裁剪边缘', section: '阅读器', group: '条漫' },
  { title: '双击缩放', alias: '条漫双击缩放', section: '阅读器', group: '条漫' },
  { title: '自动下载', section: '下载' },
  { title: '自动下载新章节', section: '下载', group: '自动下载', summary: AUTO_DOWNLOAD_SUMMARY },
  { title: '音量键翻页', section: '阅读器', group: '导航' },
  { title: '反转音量键翻页', section: '阅读器', group: '导航' },
  { title: '纵向章节导航', section: '阅读器', group: '导航' },
  { title: '导出崩溃与运行日志', alias: '导出日志 崩溃日志', section: '高级' },
  { title: '详细日志记录', section: '高级', summary: VERBOSE_LOGGING_SUMMARY },
  { title: '隐藏敏感请求头', section: '高级', summary: SENSITIVE_HEADERS_SUMMARY },
  { title: '调试信息', section: '高级' },
  { title: '管理通知', section: '高级' },
  { title: '重建下载缓存索引', alias: '刷新下载索引', section: '高级', group: '数据' },
  { title: '清理数据库', alias: '删除非书架在线作品记录', section: '高级', group: '数据' },
  { title: '清理书源 Cookie', section: '高级', group: '网络', summary: CLEAR_SOURCE_COOKIES_SUMMARY },
  { title: '清理 WebView 站点数据', section: '高级', group: '网络', summary: CLEAR_WEB_DATA_SUMMARY },
  { title: 'DNS over HTTPS (DoH)', section: '高级', group: '网络' },
  { title: '默认 User Agent 字符串', section: '高级', group: '网络', alias: 'User-Agent' },
  { title: '恢复默认 User Agent 字符串', section: '高级', group: '网络' },
  { title: '刷新书架封面', section: '高级', group: '书架' },
  { title: '重置单本阅读设置', section: '高级', group: '书架', summary: RESET_READER_OVERRIDES_SUMMARY },
  { title: '更新书架作品标题', section: '高级', group: '书架', summary: '读取书源详情时，使用来源提供的最新标题。' },
  { title: '禁用非 ASCII 文件名', section: '高级', group: '书架', summary: '将新下载章节目录的非 ASCII 字符转换为 UTF-8 小写十六进制。' },
  { title: '启用章节名称哈希后缀', section: '高级', group: '书架', summary: '在新下载章节目录名后附加来源章节地址的六位哈希。' },
  { title: '应用锁', section: '安全', group: '安全' },
  { title: '切后台时锁定', section: '安全', group: '安全' },
  { title: '隐藏通知内容', section: '安全', group: '安全', summary: NOTIFICATION_PRIVACY_SUMMARY },
  { title: '隐私界面', section: '安全', group: '安全' },
  { title: '纵向章节导航靠左', section: '阅读器', group: '导航' },
  { title: '纵向章节导航高度', section: '阅读器', group: '导航' },
  { title: '长按显示操作菜单', alias: '长按图片打开操作菜单', section: '阅读器', group: '操作菜单' },
  { title: '主题模式', alias: '深色模式 浅色模式 跟随系统', section: '外观', group: '主题' },
  { title: '主题样式', alias: '配色 主题颜色', section: '外观', group: '主题' },
  { title: '纯黑深色模式', alias: 'AMOLED 纯黑主题', section: '外观', group: '主题' },
  { title: '平板界面', alias: '平板模式 侧边栏 双栏', section: '外观', group: '显示' },
  { title: '日期格式', section: '外观', group: '显示' },
  { title: '相对时间戳', alias: '使用相对日期', section: '外观', group: '显示' },
  { title: '时间格式', section: '外观', group: '显示' },
  { title: '简介显示图片', alias: '在简介中显示图片', section: '外观', group: '显示' },
  { title: '跳过下载重复阅读的章节', section: '下载', group: '自动下载', requiresAutoDownload: true },
  { title: '分类', alias: '自动下载分类', target: '自动下载分类', section: '下载', group: '自动下载', requiresAutoDownload: true },
  { title: '阅读时自动下载', section: '下载', group: '预先下载' },
  { title: '阅读后自动同步进度', alias: '自动同步进度', section: '进度记录' },
  { title: '标记已读时同步进度', section: '进度记录' },
  { title: '隐藏已添加到书架的作品', alias: '隐藏已加入书架的漫画', section: '浏览', group: '图源' },
  { title: '图源规则仓库', section: '浏览', group: '图源', summary: EXTENSION_STORES_SUMMARY },
  { title: '备份', alias: '创建备份 还原备份 恢复备份 Honya Mihon 备份恢复', section: '数据与存储', group: '备份' },
  { title: '自动备份频率', alias: '定时备份 自动备份', section: '数据与存储', group: '备份' },
  { title: '存储占用', section: '数据与存储', group: '存储占用' },
  { title: '清理图片缓存', section: '数据与存储', group: '存储占用' },
  { title: '退出阅读时自动清理缓存', section: '数据与存储', group: '存储占用' },
  { title: '导出书架列表 (CSV)', alias: '导出 CSV 书架列表', section: '数据与存储', group: '导出' },
  { title: '本地漫画导入', alias: '导入本地漫画 导入图片 CBZ EPUB', section: '数据与存储', group: '本地漫画' }
];

@Component
export struct SettingsPage {
  @Link open: boolean;
  @Link backupOpen: boolean;
  @Link pickBackupOnOpen: boolean;
  @Prop @Watch('onCategoryEditorChanged') categoryEditorOpen: boolean = false;
  onEditCategories: () => void = () => {};
  onLibraryChanged: () => void = () => {};
  @Prop initialSection: string = '';
  @Prop inMoreSheet: boolean = false;
  @StorageProp('appThemeError') private themeError: string = '#AD241D';
  @StorageProp('appThemeDark') private themeDark: boolean = false;
  @StorageProp('appBottomInset') private bottomInset: number = 0;
  @StorageProp('appThemeBg') private themeBg: string = '#FFFBFE';
  @StorageProp('appSideCutoutInsets') private sideCutoutInsets: Padding = {};
  @StorageProp('appThemeShellBg') private themeShellBg: string = '#FFFBFE';
  @StorageProp('appThemeCardBg') private themeCardBg: string = '#F7F2FA';
  @StorageProp('appThemePrimary') private themePrimary: string = '#6750A4';
  @StorageProp('appThemeOnPrimary') private themeOnPrimary: string = '#FFFFFF';
  @StorageProp('appThemePrimaryContainer') private themePrimaryContainer: string = '#EADDFF';
  @StorageProp('appThemeText') private themeText: string = '#1D1B20';
  @StorageProp('appThemeSubtext') private themeSubtext: string = '#49454F';
  @StorageProp('appThemeDivider') private themeDivider: string = '#E6E0E9';
  @StorageProp('appTabletUiMode') @Watch('onTabletUiModeChanged') private appTabletUiMode: string = 'automatic';
  @StorageProp('windowSizeVp') @Watch('onTabletUiModeChanged') private windowSize: window.SizeInVP = { width: 360, height: 800 };
  private lastSettingsWidth: number = 0;
  private lastSettingsHeight: number = 0;
  @State private compactSectionRows: boolean = false;
  @State private appearanceTheme: AppAppearanceTheme = DEFAULT_APPEARANCE_THEME;
  @State private appearanceThemeBusy: boolean = false;
  @State private appearanceThemeError: string = '';
  @State private backupOptLibrary: boolean = true;
  @State private backupOptChapters: boolean = true;
  @State private backupOptTracking: boolean = true;
  @State private backupOptHistory: boolean = true;
  @State private backupOptCategories: boolean = true;
  @State private backupOptReadEntries: boolean = true;
  @State private importingLocalComic: boolean = false;
  @State private selectedLocalImages: number = 0;
  @State private localImportBatchOpen: boolean = false;
  @State private localImportNotice: string = '';
  private localImportedCount: number = 0;
  private localDuplicatesCount: number = 0;
  private localFailuresCount: number = 0;
  private localFirstFailure: string = '';
  @State private trackerUser: string = '';
  @State private trackerPassword: string = '';
  @State private trackerUserFocused: boolean = false;
  @State private trackerPasswordFocused: boolean = false;
  @State private trackerAccount: string = '';
  @State private trackerReadFailed: boolean = false;
  @State private trackerBusy: boolean = true;
  @State private trackerMessage: string = '';
  @State private pagedCrop: boolean = false;
  @State private readerChapterSkips: ReaderChapterSkipSettings = DEFAULT_READER_CHAPTER_SKIPS;
  @State private alwaysShowTransition: boolean = true;
  @State private chapterTransitionBusy: boolean = true;
  @State private chapterTransitionError: string = '';
  @State private readerChapterSkipBusy: boolean = true;
  @State private readerChapterSkipError: string = '';
  @State private webtoonSidePaddingPreview: number = -1;
  @State private webtoonPaddingLoaded: boolean = false;
  @State private webtoonPaddingBusy: boolean = false;
  @State private webtoonSidePadding: number = 0;
  @State private webtoonPaddingError: string = '';
  @State private wifiOnlyPreload: boolean = true;
  @State private wifiOnlyPreloadBusy: boolean = true;
  @State private wifiOnlyPreloadError: string = '';
  @State private continuousCrop: boolean = false;
  @State private readerOrientation: number = 8;
  @State private readerTheme: number = 1;
  @State private readerThemeBusy: boolean = true;
  @State private readerThemeError: string = '';
  @State private datePreferences: AppDatePreferences = new AppDatePreferences();
  @State private datePreferencesBusy: boolean = true;
  @State private datePreferencesError: string = '';
  @StorageProp('systemTimeDisplay') private systemTimeDisplay: SystemTimeDisplay = DEFAULT_SYSTEM_TIME_DISPLAY;
  @State private hideNotificationContent: boolean = false;
  @State private notificationPrivacyBusy: boolean = true;
  @State private notificationPermissionBusy: boolean = true;
  @State private notificationPermissionEnabled: boolean = false;
  @State private notificationPrivacyMessage: string = '';
  @State private secureScreenMode: SecureScreenMode = SecureScreenMode.Incognito;
  @State private secureScreenBusy: boolean = false;
  @State private secureScreenError: string = '';
  @State private appLockSupported: boolean = false;
  @State private appLockEnabled: boolean = false;
  @State private appLockDelay: number = 0;
  @State private appLockSettingBusy: boolean = false;
  @State private appLockSettingError: string = '';
  @State private hideInLibrary: boolean = false;
  @State private hideInLibraryBusy: boolean = true;
  @State private browseSettingsError: string = '';
  @State private repoCount: number = 0;
  @State private allowedContentWarnings: string[] = ['safe', 'mixed'];
  @State private applyContentWarningsToInstalled: boolean = false;
  @State private section: string = '';
  @State private defaultCategory: string = '-1';
  @State private defaultCategoryOptions: LibraryCategory[] = [];
  @State private defaultCategoryBusy: boolean = true;
  @State private categoryCountLoaded: boolean = false;
  @State private defaultCategoryLoaded: boolean = false;
  @State private defaultCategoryReadFailed: boolean = false;
  @State private defaultCategoryError: string = '';
  @State private aboutVersion: string = '';
  @State private aboutBuild: string = '';
  @State private aboutNotice: string = '';
  @State private workerCopyNotice: string = '';
  private readonly backupSchemaFields: string =
    'Backup\n1    backupManga\n2    backupCategories\n' +
    '101  backupSources\n104  backupPreferences\n105  backupSourcePreferences\n' +
    '106  backupExtensionStores\n\nBackupManga\n' +
    '1    source\n2    url\n3    title\n' +
    '4    artist\n5    author\n6    description\n' +
    '7    genre\n8    status\n9    thumbnailUrl\n' +
    '13   dateAdded\n14   viewer\n16   chapters\n' +
    '17   categories\n18   tracking\n100  favorite\n' +
    '101  chapterFlags\n103  viewer_flags\n104  history\n' +
    '105  updateStrategy\n106  lastModifiedAt\n107  favoriteModifiedAt\n' +
    '108  excludedScanlators\n109  version\n110  notes\n' +
    '111  initialized\n112  memo\n\n' +
    'BackupChapter\n1    url\n2    name\n' +
    '3    scanlator\n4    read\n5    bookmark\n' +
    '6    lastPageRead\n7    dateFetch\n8    dateUpload\n' +
    '9    chapterNumber\n10   sourceOrder\n11   lastModifiedAt\n' +
    '12   version\n13   memo\n\n' +
    'BackupCategory\n1    name\n2    order\n' +
    '3    id\n100  flags\n\n' +
    'BackupSource\n1    name\n2    sourceId\n' +
    '\nBackupHistory\n1    url\n' +
    '2    lastRead\n3    readDuration\n\n' +
    'BackupTracking\n1    syncId\n2    libraryId\n' +
    '3    mediaIdInt\n4    trackingUrl\n5    title\n' +
    '6    lastChapterRead\n7    totalChapters\n8    score\n' +
    '9    status\n10   startedReadingDate\n11   finishedReadingDate\n' +
    '12   private\n100  mediaId\n\n' +
    'BackupPreference\n1    key\n2    value (PreferenceValue)\n\n' +
    'PreferenceValue\nIntPreferenceValue         Int\nLongPreferenceValue        Long\n' +
    'FloatPreferenceValue       Float\nStringPreferenceValue      String\n' +
    'BooleanPreferenceValue     Boolean\nStringSetPreferenceValue   Set<String>\n' +
    '\nBackupSourcePreferences\n1    sourceKey\n' +
    '2    prefs\n\nBackupExtensionStore\n' +
    '1    indexUrl\n2    name\n3    badgeLabel\n' +
    '4    contactWebsite\n5    signingKey\n6    contactDiscord\n' +
    '7    isLegacy\n8    extensionListUrl';
  @State private backupSchemaCopyNotice: string = '';
  @State private backupSchemaOpen: boolean = false;
  private workerTimer: number = -1;
  @State private workerRunning: boolean = false;
  @State private workerInfoOpen: boolean = false;
  @State private debugOpen: boolean = false;
  @State private debugWebEngine: string = '不可用';
  @State private debugText: string = '';
  private aboutLicensesReturnOffset: number = -1;
  @State private aboutLicensesOpen: boolean = false;
  @State private selectedLicense: string = 'Mihon';
  @State private licenseDetailOpen: boolean = false;
  private readonly licenseScroller: Scroller = new Scroller();
  @State private cc0LicenseText: string = '';
  @State private aboutLicenseText: string = '';
  @State private repositoriesOpen: boolean = false;
  @State private settings: ReaderSettings = { mode: '单页', rtl: true, autoHideControls: false };
  @State private showReadingMode: boolean = true;
  @State private readingModeBusy: boolean = true;
  @State private readingModeError: string = '';
  @State private drawUnderCutout: boolean = true;
  @State private hasCutout: boolean = false;
  @State private cutoutBusy: boolean = false;
  @State private cutoutError: string = '';
  @State private readerFullscreen: boolean = true;
  @State private fullscreenBusy: boolean = false;
  @State private fullscreenError: string = '';
  @State private readerLongTap: boolean = true;
  @State private longTapBusy: boolean = false;
  @State private keepScreenOn: boolean = false;
  @State private keepScreenBusy: boolean = true;
  @State private keepScreenError: string = '';
  @State private verticalNavigator: ReaderVerticalNavigatorSettings = { modes: [], onLeft: false, height: 65 };
  @State private verticalNavigatorDraft: string[] = [];
  @State private verticalNavigatorHeightPreview: number = 0;
  @State private verticalNavigatorLoaded: boolean = false;
  @State private verticalNavigatorBusy: boolean = false;
  @State private verticalNavigatorError: string = '';
  @State private showPageNumber: boolean = true;
  @State private pageNumberBusy: boolean = true;
  @State private pageNumberError: string = '';
  @State private featureSnapshot: HarmonyFeatureSnapshot = { material: { capability: { state: FeatureState.UNAVAILABLE, reason: 'Loading' }, enabled: false } };
  @State private appLanguage: string = '跟随系统';
  @State private categorizedDisplaySettings: boolean = true;
  @State private libraryUpdateCategoriesScope: AutoDownloadScope = { skipReadNumbers: false, include: [], exclude: [] };
  @State private libraryUpdateCategoriesDraft: AutoDownloadScope = { skipReadNumbers: false, include: [], exclude: [] };
  @State private libraryUpdateCategoriesOpen: boolean = false;
  @State private libraryDeviceRestrictions: string[] = ['仅在连接 Wi-Fi 时'];
  @State private librarySmartRestrictions: string[] = [];
  @State private autoUpdateMetadata: boolean = false;
  @State private showUpdatesCountBadge: boolean = false;
  @State private chapterSwipeStartAction: string = '标为已读/未读';
  @State private chapterSwipeEndAction: string = '切换书签';
  @State private hideMissingChapters: boolean = false;
  @State private doubleTapAnimSpeed: string = '正常';
  @State private showNavigationOverlayOnStart: boolean = false;
  @State private imageScaleType: string = '适应屏幕';
  @State private zoomStart: string = '自动';
  @State private dualPageSplitPaged: boolean = false;
  @State private webtoonDoubleTapZoom: boolean = true;
  @State private readWithVolumeKeys: boolean = false;
  @State private readWithVolumeKeysInverted: boolean = false;
  @State private splitTallImages: boolean = false;
  @State private autoUpdateTrack: boolean = true;
  @State private autoUpdateTrackOnMarkRead: string = '总是更新';
  @State private backupIntervalLabel: string = '关闭';
  @State private backupScheduleBusy: boolean = false;
  @State private backupScheduleError: string = '';
  @State private autoClearChapterCache: boolean = false;
  @State private csvExportTitle: boolean = true;
  @State private csvExportAuthor: boolean = true;
  @State private csvExportArtist: boolean = true;
  @State private nonLibraryMangaCount: number = 0;
  @State private exportStage: ExportStage = 'idle';
  @State private exportMessage: string = '';
  private sectionBeforeSearch: string = '';
  @State private searchingSettings: boolean = false;
  private readonly searchKeyboard: SearchKeyboardAvoidance = new SearchKeyboardAvoidance();
  @State private settingsQuery: string = '';
  private advancedDebugReturnOffset: number = -1;
  private debugSchemaReturnOffset: number = -1;
  private settingsScroller: Scroller = new Scroller();
  private searchReturnOffset: number = -1;
  private pendingSettingScroll: string = '';
  @State private highlightedSetting: string = '';
  @State private settingHighlightColor: ResourceColor = Color.Transparent;
  private settingHighlightTimer: number = -1;

  private scrollToSetting(title: string, area: Area, sectionOffset: number = 0): void {
    if (this.pendingSettingScroll !== title) return;
    const offset = Number(area.position.y) + sectionOffset;
    if (!Number.isFinite(offset) || offset < 0) return;
    this.pendingSettingScroll = '';
    this.settingsScroller.scrollTo({
      xOffset: 0, yOffset: offset, animation: { duration: 220, curve: Curve.EaseOut }
    });
    this.settingHighlightColor = Color.Transparent;
    this.highlightedSetting = title;
    this.getUIContext().animateTo({ duration: 180, curve: Curve.EaseOut }, () => {
      this.settingHighlightColor = this.themePrimaryContainer;
    });
    clearTimeout(this.settingHighlightTimer);
    this.settingHighlightTimer = setTimeout(() => {
      this.getUIContext().animateTo({ duration: 320, curve: Curve.EaseOut }, () => {
        this.settingHighlightColor = Color.Transparent;
      });
    }, 1200);
  }

  @State private searchFlashEnabled: boolean = false;

  private loadSearchFlashEnabled(): void {
    this.searchFlashEnabled = false;
    const context = this.getUIContext().getHostContext();
    if (context) {
      readReaderFlashSettings(context).then((settings: ReaderFlashSettings) => {
        this.searchFlashEnabled = settings.enabled;
      }).catch(() => {});
    }
  }

  private relativeTimestampSummary(): string {
    return `显示 "今天" 而不是 "${formatAppDate(new Date(), this.datePreferences.format, this.systemTimeDisplay)}"`;
  }

  @State private pageTransitions: boolean = true;
  @State private pageTransitionsReady: boolean = false;
  @State private pageTransitionsBusy: boolean = false;
  @State private pageTransitionsError: string = '';

  private async loadPageTransitions(): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || this.pageTransitionsBusy) return;
    this.pageTransitionsBusy = true;
    this.pageTransitionsError = '';
    try {
      this.pageTransitions = await readPageTransitions(context);
      this.pageTransitionsReady = true;
    } catch (_) {
      this.pageTransitionsError = '无法读取翻页动画设置';
    } finally {
      this.pageTransitionsBusy = false;
    }
  }

  private async changePageTransitions(enabled: boolean): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || !this.pageTransitionsReady || this.pageTransitionsBusy || enabled === this.pageTransitions) return;
    this.pageTransitionsBusy = true;
    this.pageTransitionsError = '';
    try {
      await savePageTransitions(context, enabled);
      this.pageTransitions = enabled;
    } catch (_) {
      this.pageTransitionsError = '无法保存翻页动画设置';
    } finally {
      this.pageTransitionsBusy = false;
    }
  }

  private async loadWebtoonSidePadding(): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || this.webtoonPaddingBusy) return;
    this.webtoonPaddingBusy = true;
    this.webtoonPaddingError = '';
    try {
      this.webtoonSidePadding = await readWebtoonSidePadding(context);
      this.webtoonPaddingLoaded = true;
    } catch (_) {
      this.webtoonPaddingError = '无法读取侧边留白设置';
    } finally {
      this.webtoonPaddingBusy = false;
    }
  }

  private verticalNavigatorSummary(): string {
    return this.verticalNavigatorLoaded ? (this.verticalNavigator.modes.join('、') || '无') : '—';
  }

  private searchSettings(): SettingsSearchEntry[] {
    const query = this.settingsQuery.trim().toLowerCase();
    return query ? SETTINGS_SEARCH_ENTRIES.filter((entry: SettingsSearchEntry): boolean =>
      (entry.title !== '恢复默认 User Agent 字符串' || this.userAgent !== DEFAULT_USER_AGENT) &&
      (entry.title !== '应用锁' || this.appLockSupported) &&
      (entry.title !== '切后台时锁定' || (this.appLockSupported && this.appLockEnabled)) &&
      (entry.title !== '使用刘海区域' || (this.hasCutout && this.readerFullscreen)) &&
      (entry.group !== 'E-Ink' || entry.title === '翻页时闪烁' || this.searchFlashEnabled) &&
      (!entry.requiresAutoDownload || this.autoDownload) &&
      (this.verticalNavigator.modes.length > 0 ||
        (entry.title !== '纵向章节导航靠左' && entry.title !== '纵向章节导航高度')) &&
      (entry.title.toLowerCase().includes(query) || (entry.summary ?? '').toLowerCase().includes(query) ||
        (entry.alias ?? '').toLowerCase().includes(query) ||
        (entry.title === '日期格式' &&
          this.dateFormatOptions()[APP_DATE_FORMATS.indexOf(this.datePreferences.format)].value.toString().toLowerCase().includes(query)) ||
        (entry.title === '时间格式' && this.systemTimeFormatLabel().toLowerCase().includes(query)) ||
        (entry.title === '相对时间戳' && this.relativeTimestampSummary().toLowerCase().includes(query)) ||
        (entry.title === '纵向章节导航' && this.verticalNavigatorSummary().toLowerCase().includes(query)) ||
        (entry.title === '清理图片缓存' && this.cacheSizeLabel().toLowerCase().includes(query)) ||
        (entry.target === '自动下载分类' && this.autoDownloadCategorySummary().toLowerCase().includes(query)) ||
        (entry.title === '编辑分类' && this.categoryCountLoaded && this.categoryCountSummary().includes(query))))
      .sort((left: SettingsSearchEntry, right: SettingsSearchEntry): number =>
        SETTINGS_SEARCH_SECTION_ORDER.indexOf(left.section) - SETTINGS_SEARCH_SECTION_ORDER.indexOf(right.section))
      .slice(0, 10) : [];
  }

  @State private createBackupOpen: boolean = false;
  @State private exportResult: BackupExportResult | undefined = undefined;
  @State private schedule: UpdateScheduleState = { enabled: false, lastCheckAt: 0, intervalMs: DEFAULT_UPDATE_INTERVAL_MS };
  @State private scheduleReady: boolean = false;
  @State private scheduleBusy: boolean = true;
  @State private scheduleError: string = '';
  @State private autoDownload: boolean = false;
  @State private autoDownloadScope: AutoDownloadScope = { skipReadNumbers: false, include: [], exclude: [] };
  @State private downloadCategoriesOpen: boolean = false;
  @State private downloadCategories: LibraryCategory[] = [];
  @State private downloadCategoryDraft: AutoDownloadScope = { skipReadNumbers: false, include: [], exclude: [] };
  @State private autoDownloadBusy: boolean = true;
  @State private autoDownloadError: string = '';
  @State private markDuplicatesRead: boolean = false;
  @State private markDuplicatesBusy: boolean = true;
  @State private markDuplicatesError: string = '';
  @State private wifiOnly: boolean = false;
  @State private wifiOnlyBusy: boolean = false;
  @State private wifiOnlyError: string = '';
  @State private readDeletion: ReadDownloadDeletion =
    { afterMarkedRead: false, afterReadSlots: -1, allowBookmarked: false, excludedCategories: [] };
  @State private readDeletionBusy: boolean = true;
  @State private readDeletionError: string = '';
  @State private readDeletionCategoriesOpen: boolean = false;
  @State private readDeletionCategoryDraft: string[] = [];
  @State private downloadAheadAmount: number = 0;
  @State private downloadAheadLoaded: boolean = false;
  @State private downloadAheadBusy: boolean = true;
  @State private downloadAheadError: string = '';
  @State private saveAsCbz: boolean = true;
  @State private saveAsCbzLoaded: boolean = false;
  @State private saveAsCbzBusy: boolean = true;
  @State private saveAsCbzError: string = '';
  @State private downloadParallelSources: number = 5;
  @State private downloadParallelSourcesPreview: number = 0;
  @State private downloadParallelPages: number = 5;
  @State private downloadParallelPagesPreview: number = 0;
  @State private downloadParallelBusy: boolean = false;
  @State private downloadParallelError: string = '';
  @State private checking: boolean = false;
  private cacheSizeRequest: number = 0;
  @State private storageTotal: number = 0;
  @State private storageFree: number = 0;
  @State private storageLoading: boolean = false;
  @State private storagePath: string = '';
  @State private cacheBytes: number = -1;
  @State private clearingCache: boolean = false;
  @State private verboseLogging: boolean = false;
  @State private redactSensitiveHeaders: boolean = true;
  @State private advancedBusy: boolean = false;
  @State private advancedNotice: string = '';
  @State private updateMangaTitles: boolean = false;
  @State private updateMangaTitlesReady: boolean = false;
  @State private downloadNaming: DownloadNamingOptions = DEFAULT_DOWNLOAD_NAMING;
  @State private downloadNamingReady: boolean = false;
  @State private userAgent: string = DEFAULT_USER_AGENT;
  @State private dohProviderIndex: number = 0;
  @State private userAgentDraft: string = '';
  @State private cacheNotice: string = '';
  private readonly updateIntervals: number[] = [MIN_UPDATE_INTERVAL_MS, 3600000, 21600000,
    DEFAULT_UPDATE_INTERVAL_MS, 86400000, MAX_UPDATE_INTERVAL_MS];
  private readonly featureService: UnsupportedHarmonyFeatureService = new UnsupportedHarmonyFeatureService();
  private readonly repository: LibraryRepository = libraryRuntime.getRepository();

  aboutToAppear(): void {
    emitter.on<number>(RULE_REPOSITORY_CHANGED, this.onRepositoryChanged);
    this.section = this.initialSection;
    if (!this.section || this.section === '关于') this.loadAbout();
    this.userAgent = sourcePreferences.getDefaultUserAgent();
    const dohProvider = sourcePreferences.getDohProvider();
    this.dohProviderIndex = Math.max(0,
      SOURCE_DOH_PROVIDERS.findIndex((provider: SourceDohProvider): boolean => provider.id === dohProvider));
    const logging = sourcePreferences.getNetworkLogging();
    this.verboseLogging = logging.verbose;
    this.redactSensitiveHeaders = logging.redact;
    if (this.section === '安全') this.loadAppLock();
    this.secureScreenMode = screenPrivacy.getMode();
    this.loadNotificationPrivacy();
    if (screenPrivacy.didStartupFail()) this.secureScreenError = '启动时无法应用隐私界面';
    this.loadHideInLibrary();
    this.loadTrackerAccount();
    backDispatcher.register('settings', (): boolean => this.closeSection());
    backDispatcher.register('settingsDismiss', (): boolean => this.searchKeyboard.dismiss() || this.dismissSettings());
    const context = this.getUIContext().getHostContext();
    if (context) {
      readAppAppearanceTheme(context).then((theme: AppAppearanceTheme) => {
        this.appearanceTheme = theme;
      }).catch(() => {});
      readAppDatePreferences(context).then((value: AppDatePreferences) => {
        this.datePreferences = value;
        this.datePreferencesBusy = false;
      }).catch(() => { this.datePreferencesError = '无法读取日期设置'; });
      this.loadReaderCrop(false);
      this.loadWebtoonSidePadding();
      readWifiOnlyPreload(context).then((enabled: boolean) => {
        this.wifiOnlyPreload = enabled;
        this.wifiOnlyPreloadBusy = false;
      }).catch(() => { this.wifiOnlyPreloadError = '无法读取预加载设置'; });
      this.loadPageTransitions();
      readChapterTransition(context).then((enabled: boolean) => {
        this.alwaysShowTransition = enabled;
        this.chapterTransitionBusy = false;
      }).catch(() => { this.chapterTransitionError = '无法读取章节过渡设置'; });
      readReaderChapterSkips(context).then((value: ReaderChapterSkipSettings) => {
        this.readerChapterSkips = value;
        this.readerChapterSkipBusy = false;
      }).catch(() => { this.readerChapterSkipError = '无法读取跳章设置'; });
      this.loadReaderCrop(true);
      readReaderOrientation(context).then((value: number) => { this.readerOrientation = value; }).catch(() => {});
      readReaderTheme(context).then((theme: number) => {
        this.readerTheme = theme;
        this.readerThemeBusy = false;
      }).catch(() => { this.readerThemeError = '无法读取阅读器背景设置'; });
      readShowReadingMode(context).then((enabled: boolean) => {
        this.showReadingMode = enabled;
        this.readingModeBusy = false;
      }).catch(() => { this.readingModeError = '无法读取阅读模式提示设置'; });
      window.getLastWindow(context).then((settingsWindow: window.Window) => {
        const area = settingsWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT);
        this.hasCutout = area.topRect.height + area.bottomRect.height + area.leftRect.width + area.rightRect.width > 0;
      }).catch(() => { this.hasCutout = false; });
      readDrawUnderCutout(context).then((enabled: boolean) => {
        this.drawUnderCutout = enabled;
      }).catch(() => { this.cutoutError = '无法读取使用刘海区域设置'; });
      readReaderFullscreen(context).then((enabled: boolean) => {
        this.readerFullscreen = enabled;
      }).catch(() => { this.fullscreenError = '无法读取全屏设置'; });
      readReaderLongTap(context).then((enabled: boolean) => {
        this.readerLongTap = enabled;
      }).catch(() => {});
      readKeepScreenOn(context).then((enabled: boolean) => {
        this.keepScreenOn = enabled;
        this.keepScreenBusy = false;
      }).catch(() => { this.keepScreenError = '无法读取保持屏幕常亮设置'; });
      this.loadVerticalNavigator();
      readShowPageNumber(context).then((visible: boolean) => {
        this.showPageNumber = visible;
        this.pageNumberBusy = false;
      }).catch(() => { this.pageNumberError = '无法读取页码设置'; });
    }
    if (this.section === '数据与存储') this.loadCacheSize();
    this.wifiOnly = updatesPreferences.wifiOnlyDownloads();
    this.repository.listCategories().then((categories: LibraryCategory[]) => {
      this.downloadCategories = [{ id: '0', name: '默认', sortOrder: -1, backupOrder: '0', flags: '' },
        ...categories.filter((category: LibraryCategory): boolean => category.id !== '0')];
    }).catch(() => {});
    updatesPreferences.getReadDownloadDeletion().then((settings: ReadDownloadDeletion) => {
      this.readDeletion = settings;
      this.readDeletionBusy = false;
    }).catch(() => { this.readDeletionError = '无法读取删除章节设置'; });
    this.loadDownloadAheadAmount();
    this.loadSaveAsCbz();
    this.downloadParallelSources = updatesPreferences.parallelSourceLimit();
    this.downloadParallelPages = updatesPreferences.parallelPageLimit();
    updatesPreferences.getUpdateMangaTitles().then((enabled: boolean) => {
      this.updateMangaTitles = enabled;
      this.updateMangaTitlesReady = true;
    }).catch(() => { this.advancedNotice = '无法读取书架标题更新设置'; });
    updatesPreferences.getDownloadNaming().then((options: DownloadNamingOptions) => {
      this.downloadNaming = options;
      this.downloadNamingReady = true;
    }).catch(() => { this.advancedNotice = '无法读取下载命名设置'; });
    updatesPreferences.getMarkExistingDuplicatesRead().then((enabled: boolean) => {
      this.markDuplicatesRead = enabled;
      this.markDuplicatesBusy = false;
    }).catch(() => { this.markDuplicatesError = '无法读取重复章节设置'; });
    this.repository.getReaderSettings().then((settings: ReaderSettings) => this.settings = settings);
    this.featureService.getSnapshot().then((snapshot: HarmonyFeatureSnapshot) => this.featureSnapshot = snapshot);
    this.refreshSchedule().finally(() => { this.scheduleBusy = false; });
    updatesPreferences.getAutoDownloadScope().then((scope: AutoDownloadScope): Promise<boolean> => {
      this.autoDownloadScope = scope;
      return updatesPreferences.getAutoDownloadNewChapters();
    }).then((enabled: boolean) => {
      this.autoDownload = enabled;
    }).catch(() => {
      this.autoDownloadError = '无法读取自动下载设置';
    }).finally(() => { this.autoDownloadBusy = false; });
    this.loadExtendedPreferences();
  }

  private loadExtendedPreferences(): void {
    updatesPreferences.getCustomPreference<string>('appLanguage', '跟随系统').then((v) => { this.appLanguage = v; });
    updatesPreferences.getCustomPreference<boolean>('categorizedDisplaySettings', true).then((v) => { this.categorizedDisplaySettings = v; });
    updatesPreferences.getLibraryUpdateCategories().then((scope) => { this.libraryUpdateCategoriesScope = scope; });
    updatesPreferences.getLibraryDeviceRestrictions().then((selected) => { this.libraryDeviceRestrictions = selected; });
    updatesPreferences.getLibrarySmartRestrictions().then((selected) => { this.librarySmartRestrictions = selected; });
    updatesPreferences.getCustomPreference<boolean>('autoUpdateMetadata', false).then((v) => { this.autoUpdateMetadata = v; });
    updatesPreferences.getCustomPreference<boolean>('showUpdatesCountBadge', false).then((v) => { this.showUpdatesCountBadge = v; });
    updatesPreferences.getCustomPreference<string>('chapterSwipeStartAction', '标为已读/未读').then((v) => { this.chapterSwipeStartAction = v; });
    updatesPreferences.getCustomPreference<string>('chapterSwipeEndAction', '切换书签').then((v) => { this.chapterSwipeEndAction = v; });
    updatesPreferences.getCustomPreference<boolean>('hideMissingChapters', false).then((v) => { this.hideMissingChapters = v; });
    updatesPreferences.getCustomPreference<string>('doubleTapAnimSpeed', '正常').then((v) => { this.doubleTapAnimSpeed = v; });
    updatesPreferences.getCustomPreference<boolean>('showNavigationOverlayOnStart', false).then((v) => { this.showNavigationOverlayOnStart = v; });
    updatesPreferences.getCustomPreference<string>('imageScaleType', '适应屏幕').then((v) => { this.imageScaleType = v; });
    updatesPreferences.getCustomPreference<string>('zoomStart', '自动').then((v) => { this.zoomStart = v; });
    updatesPreferences.getCustomPreference<boolean>('dualPageSplitPaged', false).then((v) => { this.dualPageSplitPaged = v; });
    updatesPreferences.getCustomPreference<boolean>('webtoonDoubleTapZoom', true).then((v) => { this.webtoonDoubleTapZoom = v; });
    updatesPreferences.getCustomPreference<boolean>('readWithVolumeKeys', false).then((v) => { this.readWithVolumeKeys = v; });
    updatesPreferences.getCustomPreference<boolean>('readWithVolumeKeysInverted', false).then((v) => { this.readWithVolumeKeysInverted = v; });
    updatesPreferences.getCustomPreference<boolean>('splitTallImages', false).then((v) => { this.splitTallImages = v; });
    updatesPreferences.getCustomPreference<boolean>('autoUpdateTrack', true).then((v) => { this.autoUpdateTrack = v; });
    updatesPreferences.getCustomPreference<string>('autoUpdateTrackOnMarkRead', '总是更新').then((v) => { this.autoUpdateTrackOnMarkRead = v; });
    const context = this.getUIContext().getHostContext();
    if (context) {
      getAutomaticBackupLabel(context).then((label: string) => {
        if (!this.backupScheduleBusy) this.backupIntervalLabel = label;
      }).catch(() => {});
    }
    updatesPreferences.getCustomPreference<boolean>('autoClearChapterCache', false).then((v) => { this.autoClearChapterCache = v; });
    this.refreshNonLibraryCount();
  }

  private refreshNonLibraryCount(): void {
    this.repository.countClearableManga().then((count: number) => {
      this.nonLibraryMangaCount = count;
    }).catch(() => {});
  }

  @State private multiSelectTitle: string = '';
  @State private multiSelectOptions: string[] = [];
  @State private multiSelectDraft: string[] = [];
  private multiSelectOnSave: (next: string[]) => void = () => {};

  @State private infoDialogTitle: string = '';
  @State private infoDialogBody: string = '';

  private showInfoDialog(title: string, body: string): void {
    if (hasPageDialog() || this.licenseDetailOpen) return;
    this.infoDialogTitle = title;
    this.infoDialogBody = body;
    openPageDialog(this.getUIContext(), {
      backgroundColor: Color.Transparent, backgroundBlurStyle: BlurStyle.NONE,
      shadow: { radius: 0, offsetX: 0, offsetY: 0, color: Color.Transparent }, cornerRadius: 0,
      builder: () => { this.infoCustomDialog(); },
      onDidDisappear: () => { this.settingOptionsDialogId = -1; }
    }).then((id: number) => { this.settingOptionsDialogId = id; }).catch(() => {});
  }

  @Builder
  private infoCustomDialog() {
    Column({ space: 12 }) {
      Text(this.infoDialogTitle).fontSize(20).fontWeight(FontWeight.Medium).fontColor(this.themeText).width('100%')
      Scroll() {
        Text(this.infoDialogBody)
          .fontSize(14).lineHeight(22).fontColor(this.themeSubtext).width('100%')
          .textAlign(TextAlign.Start).wordBreak(WordBreak.BREAK_WORD)
      }.width('100%').constraintSize({ maxHeight: '60%' }).scrollBar(BarState.Auto)
      Row() {
        Button('知道了', { type: ButtonType.Normal })
          .backgroundColor(Color.Transparent).fontColor(this.themePrimary)
          .onClick(() => { this.closeSettingOptions(); })
      }.width('100%').justifyContent(FlexAlign.End)
    }.alignItems(HorizontalAlign.Start).padding(24)
    .width('90%').constraintSize({ maxWidth: 420 }).borderRadius(28).backgroundColor(this.themeBg)
  }

  private showSimpleChoiceDialog(title: string, options: string[], current: string, onSelect: (chosen: string) => void): void {
    const selectOptions: SelectOption[] = options.map((opt: string): SelectOption => ({ value: opt }));
    const idx = Math.max(0, options.indexOf(current));
    this.openSettingOptions(title, selectOptions, idx, (index: number) => {
      onSelect(options[index] ?? options[0]);
    });
  }

  private showMultiSelectDialog(title: string, options: string[], selected: string[], onSave: (next: string[]) => void): void {
    if (hasPageDialog() || this.licenseDetailOpen) return;
    this.multiSelectTitle = title;
    this.multiSelectOptions = [...options];
    this.multiSelectDraft = [...selected];
    this.multiSelectOnSave = onSave;
    openPageDialog(this.getUIContext(), {
      backgroundColor: Color.Transparent, backgroundBlurStyle: BlurStyle.NONE,
      shadow: { radius: 0, offsetX: 0, offsetY: 0, color: Color.Transparent }, cornerRadius: 0,
      builder: () => { this.multiSelectDialog(); },
      onDidDisappear: () => { this.settingOptionsDialogId = -1; }
    }).then((id: number) => { this.settingOptionsDialogId = id; }).catch(() => {});
  }

  private setMultiSelectOption(option: string, checked: boolean): void {
    if (checked === this.multiSelectDraft.includes(option)) return;
    this.multiSelectDraft = checked ? [...this.multiSelectDraft, option] :
      this.multiSelectDraft.filter((item: string): boolean => item !== option);
  }

  @Builder
  private multiSelectDialog() {
    Column({ space: 8 }) {
      Text(this.multiSelectTitle).fontSize(20).fontWeight(FontWeight.Medium).fontColor(this.themeText).width('100%').margin({ bottom: 4 })
      ForEach(this.multiSelectOptions, (opt: string) => {
        Row({ space: 12 }) {
          Checkbox({ name: opt }).select(this.multiSelectDraft.includes(opt))
            .onChange((checked: boolean) => this.setMultiSelectOption(opt, checked))
          Text(opt).fontSize(15).fontColor(this.themeText).layoutWeight(1)
            .onClick(() => this.setMultiSelectOption(opt, !this.multiSelectDraft.includes(opt)))
        }.width('100%').constraintSize({ minHeight: 44 })
      }, (opt: string): string => opt)
      Row({ space: 8 }) {
        Button('取消', { type: ButtonType.Normal }).backgroundColor(Color.Transparent).fontColor(this.themePrimary)
          .onClick(() => { this.closeSettingOptions(); })
        Button('确定', { type: ButtonType.Normal }).backgroundColor(Color.Transparent).fontColor(this.themePrimary)
          .onClick(() => {
            this.multiSelectOnSave([...this.multiSelectDraft]);
            this.closeSettingOptions();
          })
      }.width('100%').justifyContent(FlexAlign.End)
    }
    .padding(24).width('90%').constraintSize({ maxWidth: 420 }).borderRadius(28).backgroundColor(this.themeBg)
  }

  private async exportLibraryCsv(): Promise<void> {
    try {
      const mangaList = await this.repository.listManga('', undefined, true);
      const headers: string[] = [];
      if (this.csvExportTitle) headers.push('title');
      if (this.csvExportAuthor) headers.push('author');
      if (this.csvExportArtist) headers.push('artist');
      const escapeCsv = (value: string): string => {
        const field = value || '';
        const text = /^[\s\u0000-\u001f]*[-=+@＝＋－＠\t\r\n]/.test(field) ? `'${field}` : field;
        return `"${text.replace(/"/g, '""')}"`;
      };
      const lines: string[] = [headers.join(',')];
      for (const item of mangaList) {
        const cols: string[] = [];
        if (this.csvExportTitle) cols.push(escapeCsv(item.title));
        if (this.csvExportAuthor) cols.push(escapeCsv(item.backupDetails?.author ?? ''));
        if (this.csvExportArtist) cols.push(escapeCsv(item.backupDetails?.artist ?? ''));
        lines.push(cols.join(','));
      }
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, lines.join('\n'));
      const property = data.getProperty();
      property.shareOption = pasteboard.ShareOption.LOCALDEVICE;
      data.setProperty(property);
      await pasteboard.getSystemPasteboard().setData(data);
      this.getUIContext().getPromptAction().showToast({
        message: `已导出 ${mangaList.length} 部书架作品 CSV 至系统剪贴板`
      });
    } catch (_) {
      try { this.getUIContext().getPromptAction().showToast({ message: '导出 CSV 失败' }); } catch (_) {}
    }
  }

  private async dumpCrashLogs(): Promise<void> {
    try {
      const logContent = `[Honya HarmonyOS Diagnostic Log]\nExportedAt: ${new Date().toISOString()}\n${this.debugInformation()}\n`;
      await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, logContent));
      this.getUIContext().getPromptAction().showToast({ message: '已导出崩溃与运行日志到剪贴板' });
    } catch (_) {
      try { this.getUIContext().getPromptAction().showToast({ message: '导出日志失败' }); } catch (_) {}
    }
  }

  private invalidateDownloadCache(): void {
    try {
      downloadRuntime.refreshNetwork();
      this.getUIContext().getPromptAction().showToast({ message: '已重建下载缓存索引' });
    } catch (_) {
      try { this.getUIContext().getPromptAction().showToast({ message: '重建下载缓存索引失败' }); } catch (_) {}
    }
  }

  private async clearNonLibraryDatabase(): Promise<void> {
    try {
      const count = await this.repository.clearCachedManga();
      this.nonLibraryMangaCount = 0;
      this.getUIContext().getPromptAction().showToast({
        message: count > 0 ? `已清理 ${count} 条在线作品缓存记录` : '数据库中没有需要清理的在线作品缓存'
      });
    } catch (_) {
      try { this.getUIContext().getPromptAction().showToast({ message: '清理数据库失败' }); } catch (_) {}
    }
  }

  aboutToDisappear(): void {
    this.repoCountRequest++;
    emitter.off<number>(RULE_REPOSITORY_CHANGED, this.onRepositoryChanged);
    localComicImportRuntime.cancelImages();
    this.searchKeyboard.restore();
    clearTimeout(this.settingHighlightTimer);
    this.stopWorkerObservation();
    backDispatcher.remove('settings');
    backDispatcher.remove('settingsDismiss');
  }

  private dismissSettings(): boolean {
    if (!this.createBackupOpen || this.exportStage !== 'exporting') this.open = false;
    return true;
  }

  private closeSection(): boolean {
    if (this.createBackupOpen) {
      if (this.exportStage !== 'exporting') {
        this.animateSettingsResize(() => { this.createBackupOpen = false; });
        this.exportStage = 'idle';
        this.exportMessage = '';
        this.exportResult = undefined;
      }
      return true;
    }
    if (this.readDeletionCategoriesOpen) {
      this.closeSettingOptions();
      return true;
    }
    if (this.downloadCategoriesOpen) {
      this.closeSettingOptions();
      return true;
    }
    if (this.backupSchemaOpen) {
      this.backupSchemaOpen = false;
      return true;
    }
    if (this.workerInfoOpen) {
      this.stopWorkerObservation();
      this.workerInfoOpen = false;
      return true;
    }
    if (this.debugOpen) {
      this.debugOpen = false;
      this.advancedNotice = '';
      return true;
    }
    if (this.licenseDetailOpen) {
      this.licenseDetailOpen = false;
      return true;
    }
    if (this.aboutLicensesOpen) {
      this.animateSettingsResize(() => { this.aboutLicensesOpen = false; });
      this.aboutNotice = '';
      return true;
    }
    if (this.repositoriesOpen) {
      if (!backDispatcher.dispatch(['settingsExtensionRepository'])) {
        this.animateSettingsResize(() => { this.repositoriesOpen = false; });
      }
      return true;
    }
    if (!this.section && this.searchingSettings) {
      this.getUIContext().getFocusController().clearFocus();

      this.animateSettingsResize(() => {
        this.searchReturnOffset = -1;
        this.searchingSettings = false;
        this.settingsQuery = '';
        if (this.settingsNavigationWidth > 0) {
          if (!this.sectionBeforeSearch) this.settingsDefaultPane = true;
          this.section = this.sectionBeforeSearch || '外观';
        } else if (!this.settingsDefaultPane) {
          this.section = this.sectionBeforeSearch;
        }
        this.sectionBeforeSearch = '';
      });
      return true;
    }
    this.pendingSettingScroll = '';
    this.highlightedSetting = '';
    if (!this.section || (!this.searchingSettings && (this.initialSection || this.settingsNavigationWidth > 0))) return false;
    this.trackerPassword = '';
    this.changeSettingsSection('');
    return true;
  }

  private animateSettingsResize(change: () => void): void {
    if (this.inMoreSheet) {
      this.getUIContext().animateTo(SHEET_RESIZE_MOTION, change);
    } else {
      change();
    }
  }

  private changeSettingsSection(section: string): void {
    if (this.section !== section) this.animateSettingsResize(() => { this.section = section; });
  }

  private openSettingsSearch(): void {
    if (!this.section && this.searchingSettings) {
      focusControl.requestFocus('settingsSearchInput');
      return;
    }
    if (this.createBackupOpen || this.aboutLicensesOpen) this.closeSection();
    this.repositoriesOpen = false;
    if (!this.searchingSettings) this.sectionBeforeSearch = this.section;
    this.settingsScroller.scrollTo({ xOffset: 0, yOffset: 0 });
    this.loadAppLock();
    this.loadSearchFlashEnabled();
    this.loadCacheSize(false);
    this.loadDefaultCategory();
    this.animateSettingsResize(() => {
      this.section = '';
      this.searchingSettings = true;
    });
  }

  private loadTrackerAccount(): void {
    this.trackerBusy = true;
    this.trackerMessage = '';
    this.trackerReadFailed = false;
    mangaUpdatesRuntime.getUsername().then((account: string) => {
      this.trackerAccount = account;
    }).catch(() => {
      this.trackerReadFailed = true;
    }).finally(() => { this.trackerBusy = false; });
  }

  private async changeTrackerLogin(): Promise<void> {
    if (this.trackerBusy) return;
    this.trackerBusy = true;
    this.trackerMessage = '';
    const signingOut = this.trackerAccount.length > 0;
    try {
      if (signingOut) {
        const revoked = await mangaUpdatesRuntime.logout();
        this.trackerAccount = '';
        if (revoked) this.getUIContext().getPromptAction().showToast({ message: '已退出登录' });
        else this.trackerMessage = '已在本机退出登录，服务端会话注销状态待确认';
      } else {
        this.trackerAccount = await mangaUpdatesRuntime.login(this.trackerUser.trim(), this.trackerPassword);
        this.trackerUser = '';
        this.trackerPassword = '';
      }
    } catch (_) {
      this.trackerMessage = signingOut ? '退出登录失败，请重试' : '登录失败，请检查账号、密码和网络后重试';
    } finally {
      this.trackerBusy = false;
    }
  }

  private repoCountRequest: number = 0;
  private readonly onRepositoryChanged = (): void => { this.loadRepositoryCount().catch(() => {}); };

  private async loadRepositoryCount(): Promise<void> {
    const request = ++this.repoCountRequest;
    const repositories = await ruleRepositoryRuntime.listRepositories();
    if (request === this.repoCountRequest) this.repoCount = repositories.length;
  }

  private async loadHideInLibrary(): Promise<void> {
    this.hideInLibraryBusy = true;
    this.browseSettingsError = '';
    try {
      this.hideInLibrary = await sourcePreferences.hideInLibraryItems();
      await this.loadRepositoryCount();
    } catch (_) {
      this.browseSettingsError = '无法读取浏览设置';
    } finally {
      this.hideInLibraryBusy = false;
    }
  }

  private async setHideInLibrary(enabled: boolean): Promise<void> {
    if (this.hideInLibraryBusy || this.hideInLibrary === enabled) return;
    this.hideInLibraryBusy = true;
    this.browseSettingsError = '';
    try {
      await sourcePreferences.saveHideInLibraryItems(enabled);
      this.hideInLibrary = enabled;
    } catch (_) {
      this.browseSettingsError = '无法保存浏览设置';
    } finally {
      this.hideInLibraryBusy = false;
    }
  }

  @State private settingsNavigationWidth: number = 0;
  private readonly settingsNavigationScroller: Scroller = new Scroller();
  private settingsNavigationPositioned: boolean = false;
  @State private settingsNavigationScrolled: boolean = false;
  private settingsDefaultPane: boolean = false;

  private settingsSurface(): string {
    return this.inMoreSheet && !this.themeDark && this.appearanceTheme.appTheme === 'default' ? DEFAULT_LIGHT_MORE_BG :
      this.themeBg;
  }

  private settingsCardSurface(): string {
    return this.inMoreSheet && !this.themeDark && this.appearanceTheme.appTheme === 'default' ? '#FFFFFF' : this.themeCardBg;
  }

  @Builder
  private settingsSections() {
    this.sectionRow('外观', '主题 • 显示', $r('app.media.settings_palette'))
    this.sectionRow('书架', '分类 • 全局更新 • 章节滑动', $r('app.media.stats_collections_bookmark'))
    this.sectionRow('阅读器', '阅读模式 • 显示 • 翻页', $r('app.media.settings_chrome_reader_mode'))
    this.sectionRow('下载', '自动下载 • 预先下载', $r('app.media.settings_download'))
    this.sectionRow('进度记录', '管理阅读进度同步和服务账号', $r('app.media.settings_sync'))
    this.sectionRow('浏览', '图源 • 规则仓库', $r('app.media.settings_explore'))
    this.sectionRow('数据与存储', '手动与自动备份 • 存储空间', $r('app.media.settings_storage'))
    this.sectionRow('安全', '应用锁 • 隐私界面', $r('app.media.settings_security'))
    this.sectionRow('高级', '导出崩溃日志 • 调试 • 网络 • 数据', $r('app.media.settings_code'))
    this.sectionRow('关于', this.aboutVersion ? `Honya ${this.aboutVersion}` : '版本 • 开源许可证',
      $r('app.media.settings_info'))
  }

  @Builder
  private settingsNavigation() {
    Column() {
      Row() {
        Button() {
          SymbolGlyph($r('sys.symbol.arrow_left')).fontSize(24).fontColor([this.themeText]).accessibilityLevel('no')
        }.width(this.inMoreSheet ? 44 : 48).height(48).backgroundColor(Color.Transparent)
          .accessibilityText('退出设置').onClick(() => { this.open = false; })
        Text('设置').fontSize(22).fontWeight(FontWeight.Normal).fontColor(this.themeText).layoutWeight(1)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Button() {
          SymbolGlyph($r('sys.symbol.magnifyingglass')).fontSize(22).fontColor([this.themeSubtext]).accessibilityLevel('no')
        }.width(48).height(48).backgroundColor(Color.Transparent)
          .accessibilityText('搜索设置').onClick(() => this.openSettingsSearch())
      }.width('100%').height(64).padding({ left: this.inMoreSheet ? 16 : 4, right: 4 })
        .backgroundColor(this.settingsNavigationScrolled ? this.settingsCardSurface() :
          this.inMoreSheet && !this.themeDark ? this.settingsSurface() : this.themeShellBg)
      Scroll(this.settingsNavigationScroller) {
        Column() { this.settingsSections() }.width('100%')
      }.width('100%').layoutWeight(this.inMoreSheet ? 0 : 1).flexShrink(1)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .onDidScroll(() => {
          this.settingsNavigationScrolled = this.settingsNavigationScroller.currentOffset().yOffset > 0;
        })
    }.width(this.settingsNavigationWidth).height(this.inMoreSheet ? LayoutPolicy.wrapContent : '100%')
      .backgroundColor(this.inMoreSheet && !this.themeDark ? this.settingsSurface() : this.themeShellBg)
  }

  @Builder
  private sectionRow(title: string, summary: string, icon: Resource, systemIcon: boolean = false) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 24 }) {
        if (systemIcon) {
          SymbolGlyph(icon).fontSize(24).fontColor([this.themeSubtext]).accessibilityLevel('no')
        } else {
          Image(icon).width(24).height(24).fillColor(this.themePrimary).accessibilityLevel('no')
        }
        Column() {
          Text(title).fontSize(16)
            .fontColor(this.settingsNavigationWidth > 0 && this.section === title ? this.themePrimary : this.themeText)
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(summary).fontSize(12).fontColor(this.themeSubtext).opacity(0.78).maxLines(10)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        if (this.inMoreSheet) {
          SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(14)
            .fontColor([this.themeSubtext]).accessibilityLevel('no')
        }
      }.width('100%')
    }
    .width(this.settingsNavigationWidth > 0 || this.inMoreSheet ? 'calc(100% - 16vp)' : '100%')
    .constraintSize({ minHeight: this.compactSectionRows ? 50 : 56 })
    .padding({
      left: 16,
      right: 16,
      top: this.compactSectionRows ? 9 : 16,
      bottom: this.compactSectionRows ? 9 : 16
    })
    .borderRadius(this.settingsNavigationWidth > 0 ? 24 : this.inMoreSheet ? 16 : 0)
    .backgroundColor(this.settingsNavigationWidth > 0 && this.section === title ? this.themePrimaryContainer :
      this.inMoreSheet ? this.settingsCardSurface() : Color.Transparent)
    .margin({ bottom: this.inMoreSheet ? 6 : 0 })
    .accessibilityText(summary ? `${title}，${summary}` : title)
    .accessibilitySelected(this.settingsNavigationWidth > 0 && this.section === title)

    .onAreaChange((_: Area, area: Area) => {
      if (this.settingsNavigationWidth > 0 && !this.settingsNavigationPositioned && this.section === title) {
        this.settingsNavigationPositioned = true;
        this.settingsNavigationScroller.scrollTo({ xOffset: 0, yOffset: Number(area.position.y) });
      }
    })
    .onClick(() => {
      if (this.createBackupOpen || this.aboutLicensesOpen) this.closeSection();
      this.repositoriesOpen = false;
      if (this.searchingSettings) this.getUIContext().getFocusController().clearFocus();
      this.sectionBeforeSearch = '';
      this.searchReturnOffset = -1;
      this.searchingSettings = false;
      this.settingsQuery = '';
      this.pendingSettingScroll = '';
      this.highlightedSetting = '';
      if (title === '安全') this.loadAppLock();
      if (title === '关于') this.loadAbout();
      if (title === '书架') this.loadDefaultCategory();
      this.settingsDefaultPane = false;
      if (this.section !== title) this.settingsScroller.scrollTo({ xOffset: 0, yOffset: 0 });
      this.changeSettingsSection(title);
      if (title === '数据与存储') this.loadCacheSize();
    })
  }

  private onCategoryEditorChanged(): void {
    if (!this.categoryEditorOpen && this.section === '书架') this.loadDefaultCategory();
  }

  private categoryCountSummary(): string {
    return `${this.defaultCategoryOptions.length} 个分类`;
  }

  private async loadDefaultCategory(): Promise<void> {
    this.defaultCategoryBusy = true;
    this.categoryCountLoaded = false;
    this.defaultCategoryLoaded = false;
    this.defaultCategoryReadFailed = false;
    this.defaultCategoryError = '';
    try {
      const categories = await this.repository.listCategories();
      this.defaultCategoryOptions = categories;
      this.categoryCountLoaded = true;
      const saved = await updatesPreferences.getDefaultCategory();
      this.defaultCategory = saved === '0' || categories.some((item: LibraryCategory): boolean => item.id === saved)
        ? saved : '-1';
      this.defaultCategoryLoaded = true;
    } catch (_) {
      this.defaultCategoryReadFailed = true;
      this.defaultCategoryError = '无法读取默认分类';
    } finally {
      this.defaultCategoryBusy = false;
    }
  }

  private async saveDefaultCategory(index: number): Promise<void> {
    if (this.defaultCategoryBusy) return;
    const value = index === 0 ? '-1' : index === 1 ? '0' : this.defaultCategoryOptions[index - 2]?.id;
    if (!value || value === this.defaultCategory) return;
    this.defaultCategoryBusy = true;
    this.defaultCategoryError = '';
    try {
      await updatesPreferences.saveDefaultCategory(value);
      this.defaultCategory = value;
    } catch (_) {
      this.defaultCategoryError = '无法保存默认分类';
    } finally {
      this.defaultCategoryBusy = false;
    }
  }

  private defaultCategorySelectOptions(): SelectOption[] {
    const options: SelectOption[] = [{ value: '每次都询问' }, { value: '默认' }];
    return options.concat(this.defaultCategoryOptions.map((item: LibraryCategory): SelectOption => ({ value: item.name })));
  }

  private defaultCategoryLabel(): string {
    if (this.defaultCategory === '0') return '默认';
    return this.defaultCategoryOptions.find((item: LibraryCategory): boolean => item.id === this.defaultCategory)?.name
      ?? '每次都询问';
  }

  private async setShowReadingMode(enabled: boolean): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || this.readingModeBusy || this.showReadingMode === enabled) return;
    this.readingModeBusy = true;
    this.readingModeError = '';
    try {
      await saveShowReadingMode(context, enabled);
      this.showReadingMode = enabled;
    } catch (_) {
      this.readingModeError = '无法保存阅读模式提示设置';
    } finally {
      this.readingModeBusy = false;
    }
  }

  private async setDrawUnderCutout(enabled: boolean): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || this.cutoutBusy || this.drawUnderCutout === enabled) return;
    this.cutoutBusy = true;
    this.cutoutError = '';
    try {
      await saveDrawUnderCutout(context, enabled);
      this.drawUnderCutout = enabled;
    } catch (_) {
      this.cutoutError = '无法保存使用刘海区域设置';
    } finally {
      this.cutoutBusy = false;
    }
  }

  private async setReaderFullscreen(enabled: boolean): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || this.fullscreenBusy || this.readerFullscreen === enabled) return;
    this.fullscreenBusy = true;
    this.fullscreenError = '';
    try {
      await saveReaderFullscreen(context, enabled);
      this.readerFullscreen = enabled;
    } catch (_) {
      this.fullscreenError = '无法保存全屏设置';
    } finally {
      this.fullscreenBusy = false;
    }
  }

  private async setKeepScreenOn(enabled: boolean): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || this.keepScreenBusy || this.keepScreenOn === enabled) return;
    this.keepScreenBusy = true;
    this.keepScreenError = '';
    try {
      await saveKeepScreenOn(context, enabled);
      this.keepScreenOn = enabled;
    } catch (_) {
      this.keepScreenError = '无法保存保持屏幕常亮设置';
    } finally {
      this.keepScreenBusy = false;
    }
  }

  private async setReaderTheme(theme: number): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || this.readerThemeBusy || this.readerTheme === theme) return;
    this.readerThemeBusy = true;
    this.readerThemeError = '';
    try {
      await saveReaderTheme(context, theme);
      this.readerTheme = theme;
    } catch (_) {
      this.readerThemeError = '无法保存阅读器背景设置';
    } finally {
      this.readerThemeBusy = false;
    }
  }

  private async setWifiOnlyPreload(enabled: boolean): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || this.wifiOnlyPreloadBusy || this.wifiOnlyPreload === enabled) return;
    this.wifiOnlyPreloadBusy = true;
    this.wifiOnlyPreloadError = '';
    try {
      await saveWifiOnlyPreload(context, enabled);
      this.wifiOnlyPreload = enabled;
    } catch (_) {
      this.wifiOnlyPreloadError = '无法保存预加载设置';
    } finally {
      this.wifiOnlyPreloadBusy = false;
    }
  }

  private async setChapterTransition(enabled: boolean): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || this.chapterTransitionBusy || this.alwaysShowTransition === enabled) return;
    this.chapterTransitionBusy = true;
    this.chapterTransitionError = '';
    try {
      await saveChapterTransition(context, enabled);
      this.alwaysShowTransition = enabled;
    } catch (_) {
      this.chapterTransitionError = '无法保存章节过渡设置';
    } finally {
      this.chapterTransitionBusy = false;
    }
  }

  private async setReaderChapterSkip(kind: ReaderChapterSkipKind, enabled: boolean): Promise<void> {
    const context = this.getUIContext().getHostContext();
    const current = this.readerChapterSkips;
    const previous = kind === 'read' ? current.read : kind === 'filtered' ? current.filtered : current.duplicates;
    if (!context || this.readerChapterSkipBusy || enabled === previous) return;
    this.readerChapterSkipBusy = true;
    this.readerChapterSkipError = '';
    try {
      await saveReaderChapterSkip(context, kind, enabled);
      this.readerChapterSkips = {
        read: kind === 'read' ? enabled : current.read,
        filtered: kind === 'filtered' ? enabled : current.filtered,
        duplicates: kind === 'duplicates' ? enabled : current.duplicates
      };
    } catch (_) {
      this.readerChapterSkipError = '无法保存跳章设置';
    } finally {
      this.readerChapterSkipBusy = false;
    }
  }

  @State private pagedCropLoaded: boolean = false;
  @State private pagedCropError: string = '';
  @State private continuousCropLoaded: boolean = false;
  @State private continuousCropError: string = '';

  private async loadReaderCrop(continuous: boolean): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context) return;
    if (continuous) this.continuousCropError = '';
    else this.pagedCropError = '';
    try {
      const enabled = await readReaderCrop(context, continuous);
      if (continuous) {
        this.continuousCrop = enabled;
        this.continuousCropLoaded = true;
      } else {
        this.pagedCrop = enabled;
        this.pagedCropLoaded = true;
      }
    } catch (_) {
      if (continuous) this.continuousCropError = '无法读取裁剪边缘设置';
      else this.pagedCropError = '无法读取裁剪边缘设置';
    }
  }

  private async setReaderCrop(continuous: boolean, enabled: boolean): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || !(continuous ? this.continuousCropLoaded : this.pagedCropLoaded) ||
      enabled === (continuous ? this.continuousCrop : this.pagedCrop)) return;
    if (continuous) this.continuousCropError = '';
    else this.pagedCropError = '';
    try {
      await saveReaderCrop(context, continuous, enabled);
      if (continuous) this.continuousCrop = enabled;
      else this.pagedCrop = enabled;
    } catch (_) {
      if (continuous) this.continuousCropError = '无法保存裁剪边缘设置';
      else this.pagedCropError = '无法保存裁剪边缘设置';
    }
  }

  private readerThemeLabel(theme: number): string {
    if (theme === 0) return '白色';
    if (theme === 2) return '灰色';
    if (theme === 3) return '自动';
    return '黑色';
  }

  private async setPageNumber(visible: boolean): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || this.pageNumberBusy || this.showPageNumber === visible) return;
    this.pageNumberBusy = true;
    this.pageNumberError = '';
    try {
      await saveShowPageNumber(context, visible);
      this.showPageNumber = visible;
    } catch (_) {
      this.pageNumberError = '无法保存页码设置';
    } finally {
      this.pageNumberBusy = false;
    }
  }

  private async saveDownloadNaming(asciiOnly: boolean, enabled: boolean): Promise<void> {
    if (this.advancedBusy || !this.downloadNamingReady ||
      (asciiOnly ? this.downloadNaming.asciiOnly : this.downloadNaming.chapterHash) === enabled) return;
    this.advancedBusy = true;
    this.advancedNotice = '';
    try {
      await updatesPreferences.setDownloadNaming(asciiOnly, enabled);
      this.downloadNaming = {
        asciiOnly: asciiOnly ? enabled : this.downloadNaming.asciiOnly,
        chapterHash: asciiOnly ? this.downloadNaming.chapterHash : enabled
      };
    } catch (_) {
      this.advancedNotice = '无法保存下载命名设置';
    } finally {
      this.advancedBusy = false;
    }
  }

  private confirmRefreshLibraryCovers(): void {
    showPageAlert(this.getUIContext(), {
      title: '刷新书架封面',
      message: '从当前可用的书源读取收藏作品的最新封面。作品自定义封面会保留。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '刷新', action: () => { this.runLibraryCoverRefresh(); } }
    });
  }

  private async runLibraryCoverRefresh(): Promise<void> {
    if (this.advancedBusy || !this.updateMangaTitlesReady) return;
    this.advancedBusy = true;
    this.advancedNotice = '正在刷新书架封面…';
    try {
      await libraryRuntime.waitUntilReady();
      const result = await refreshLibraryCovers(libraryRuntime.getRepository(), this.updateMangaTitles,
        (progress: LibraryUpdateProgress) => {
          this.advancedNotice = `正在刷新书架封面 ${progress.done}/${progress.total}`;
        });
      this.advancedNotice = `封面刷新完成 · 已检查 ${result.checked} · 已更新 ${result.changed} · 失败 ${result.failed} · 跳过 ${result.skipped}`;
    } catch (_) {
      this.advancedNotice = '刷新书架封面失败';
    } finally {
      this.advancedBusy = false;
    }
  }

  private async saveUpdateMangaTitles(enabled: boolean): Promise<void> {
    if (this.advancedBusy || !this.updateMangaTitlesReady || this.updateMangaTitles === enabled) return;
    this.advancedBusy = true;
    this.advancedNotice = '';
    try {
      await updatesPreferences.setUpdateMangaTitles(enabled);
      this.updateMangaTitles = enabled;
    } catch (_) {
      this.advancedNotice = '无法保存书架标题更新设置';
    } finally {
      this.advancedBusy = false;
    }
  }

  private confirmResetMangaReaderSettings(): void {
    showPageAlert(this.getUIContext(), {
      title: '重置单本阅读设置',
      message: '让所有作品的阅读模式、翻页方向和屏幕方向跟随全局设置。保留书架、阅读进度与下载。',
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '重置', action: () => { this.resetMangaReaderSettings(); } }
    });
  }

  private async resetMangaReaderSettings(): Promise<void> {
    if (this.advancedBusy) return;
    const context = this.getUIContext().getHostContext();
    if (!context) {
      this.advancedNotice = '无法重置单本阅读设置';
      return;
    }
    this.advancedBusy = true;
    this.advancedNotice = '';
    let modeReset = false;
    try {
      await libraryRuntime.waitUntilReady();
      await libraryRuntime.getRepository().resetMangaReaderSettings();
      modeReset = true;
      await resetMangaReaderOrientations(context);
      this.getUIContext().getPromptAction().showToast({ message: '已重置单本阅读设置' });
    } catch (_) {
      this.advancedNotice = modeReset ? '已重置单本阅读模式，屏幕方向重置未完成，可重试' : '重置单本阅读设置失败';
    } finally {
      this.advancedBusy = false;
    }
  }

  private async clearAdvancedNetworkData(webData: boolean): Promise<void> {
    if (this.advancedBusy) return;
    this.advancedBusy = true;
    this.advancedNotice = '';
    try {
      await webview.WebCookieManager.clearAllCookies();
      webview.WebCookieManager.clearAllCookiesSync(true);
      if (webData) {
        webview.WebStorage.deleteAllData(false);
        webview.WebStorage.deleteAllData(true);
      }
      this.advancedNotice = webData ? 'WebView 站点数据已清理' : '书源 Cookie 已清理';
    } catch (_) {
      this.advancedNotice = webData ? '无法完成 WebView 站点数据清理' : '清理书源 Cookie 失败';
    } finally {
      this.advancedBusy = false;
    }
  }

  private setReaderLongTap(enabled: boolean): void {
    const context = this.getUIContext().getHostContext();
    if (!context || this.longTapBusy || enabled === this.readerLongTap) return;
    this.longTapBusy = true;
    saveReaderLongTap(context, enabled).then(() => {
      this.readerLongTap = enabled;
    }).catch(() => {
      this.getUIContext().getPromptAction().showToast({ message: '无法保存长按设置' });
    }).finally(() => { this.longTapBusy = false; });
  }

  private async saveNetworkLogging(verbose: boolean, enabled: boolean): Promise<void> {
    if (this.advancedBusy || (verbose ? this.verboseLogging : this.redactSensitiveHeaders) === enabled) return;
    this.advancedBusy = true;
    this.advancedNotice = '';
    try {
      await sourcePreferences.saveNetworkLogging(verbose, enabled);
      if (verbose) {
        this.verboseLogging = enabled;
        this.getUIContext().getPromptAction().showToast({ message: '重启应用后生效' });
      } else {
        this.redactSensitiveHeaders = enabled;
        this.advancedNotice = '重启应用后生效';
      }
    } catch (_) {
      this.advancedNotice = '无法保存网络日志设置';
    } finally {
      this.advancedBusy = false;
    }
  }

  private async saveDohProvider(index: number): Promise<void> {
    if (this.advancedBusy || this.dohProviderIndex === index) return;
    const provider = SOURCE_DOH_PROVIDERS[index];
    if (!provider) return;
    this.advancedBusy = true;
    this.advancedNotice = '';
    try {
      await sourcePreferences.saveDohProvider(provider.id);
      this.dohProviderIndex = index;
      this.getUIContext().getPromptAction().showToast({ message: '重启应用后生效' });
    } catch (_) {
      this.advancedNotice = '无法保存 DoH 设置';
    } finally {
      this.advancedBusy = false;
    }
  }

  private async saveAdvancedUserAgent(value?: string): Promise<void> {
    if (this.advancedBusy) return;
    this.advancedBusy = true;
    this.advancedNotice = '';
    try {
      await sourcePreferences.saveDefaultUserAgent(value);
      this.userAgent = sourcePreferences.getDefaultUserAgent();
      if (value !== undefined) this.closeSettingOptions();
      this.getUIContext().getPromptAction().showToast({ message: '重启应用后生效' });
    } catch (error) {
      this.advancedNotice = error instanceof Error ? error.message : '无法保存 User Agent';
    } finally {
      this.advancedBusy = false;
    }
  }

  @Builder
  private advancedUserAgent() {
    Button({ type: ButtonType.Normal }) {
      Column({ space: 4 }) {
        Text('默认 User Agent 字符串').fontSize(16).fontColor(this.themeText).width('100%')
        Text(this.userAgent).fontSize(13).fontColor(this.themeSubtext).width('100%')
          .wordBreak(WordBreak.BREAK_ALL).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
      }.width('100%').alignItems(HorizontalAlign.Start)
    }.width('100%').constraintSize({ minHeight: 56 }).padding(16).enabled(!this.advancedBusy)
    .accessibilityText(`默认 User Agent 字符串，${this.userAgent}`)
    .backgroundColor(this.highlightedSetting === '默认 User Agent 字符串' ? this.settingHighlightColor : Color.Transparent)
    .onAreaChange((_: Area, area: Area) => this.scrollToSetting('默认 User Agent 字符串', area))
    .onClick(() => {
      this.userAgentDraft = this.userAgent;
      this.advancedNotice = '';
      openPageDialog(this.getUIContext(), {
        backgroundColor: Color.Transparent, backgroundBlurStyle: BlurStyle.NONE,
        shadow: { radius: 0, offsetX: 0, offsetY: 0, color: Color.Transparent }, cornerRadius: 0,
        builder: () => { this.userAgentDialog(); },
        onDidDisappear: () => { this.settingOptionsDialogId = -1; }
      }).then((id: number) => { this.settingOptionsDialogId = id; })
        .catch(() => { this.advancedNotice = '无法打开 User Agent 编辑'; });
    })
    if (this.userAgent !== DEFAULT_USER_AGENT) {
      Divider()
      Button({ type: ButtonType.Normal }) {
        Text('恢复默认 User Agent 字符串').fontSize(16).fontColor(this.themeText).width('100%')
      }.width('100%').constraintSize({ minHeight: 56 }).padding(16)
        .accessibilityText('恢复默认 User Agent 字符串')
        .backgroundColor(this.highlightedSetting === '恢复默认 User Agent 字符串' ? this.settingHighlightColor : Color.Transparent)
        .onAreaChange((_: Area, area: Area) => this.scrollToSetting('恢复默认 User Agent 字符串', area))
        .enabled(!this.advancedBusy)
        .onClick(() => { this.saveAdvancedUserAgent(); })
    }
  }

  @Builder
  private userAgentDialog() {
    Scroll() {
      Column({ space: 12 }) {
        Text('默认 User Agent 字符串').fontSize(20).fontWeight(FontWeight.Medium).fontColor(this.themeText)
        Row() {
          TextInput({ text: this.userAgentDraft, placeholder: 'User Agent' })
            .layoutWeight(1).enabled(!this.advancedBusy).accessibilityText('User Agent')
            .fontColor(this.themeText)
            .enterKeyType(EnterKeyType.Done)
            .onSubmit(() => this.getUIContext().getFocusController().clearFocus())
            .onChange((value: string) => {
                this.userAgentDraft = value;
                this.advancedNotice = '';
              })
          if (this.userAgentDraft.trim()) {
            Button({ type: ButtonType.Circle }) {
              SymbolGlyph($r('sys.symbol.xmark')).fontSize(20).fontColor([this.themeSubtext])
            }.width(48).height(48).backgroundColor(Color.Transparent).accessibilityText('清空 User Agent')
              .focusOnTouch(false)
              .enabled(!this.advancedBusy && this.userAgentDraft.trim().length > 0)
              .onClick(() => {
                this.userAgentDraft = '';
                this.advancedNotice = '';
              })
          } else {
            Row() {
              SymbolGlyph($r('sys.symbol.exclamationmark_circle')).fontSize(20).fontColor([this.themeError])
                .accessibilityLevel('no')
            }.width(48).height(48).justifyContent(FlexAlign.Center).accessibilityText('User Agent 不能为空')
          }
        }.width('100%')
          .border({ width: 1, color: this.userAgentDraft.trim() ? '#79747E' : this.themeError })
          .borderRadius(8)
        if (this.advancedNotice) Text(this.advancedNotice).fontSize(13).fontColor(this.themeError)
        Row({ space: 8 }) {
          Button('取消').backgroundColor(Color.Transparent).fontColor(this.themePrimary)
            .enabled(!this.advancedBusy).onClick(() => this.closeSettingOptions())
          Button('确定').backgroundColor(Color.Transparent).fontColor(this.themePrimary)
            .enabled(!this.advancedBusy && this.userAgentDraft.trim().length > 0 &&
            this.userAgentDraft.trim() !== this.userAgent)
            .onClick(() => { this.saveAdvancedUserAgent(this.userAgentDraft); })
        }.width('100%').justifyContent(FlexAlign.End)
      }.alignItems(HorizontalAlign.Start).padding(24)
      .width('100%')
    }.width('90%').constraintSize({ maxWidth: 420, maxHeight: '75%' })
      .scrollBar(BarState.Auto).borderRadius(24).backgroundColor(this.themeBg)
  }

  private loadAbout(): void {
    this.aboutNotice = '';
    try {
      const bundle = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_WITH_APPLICATION);
      this.aboutVersion = `${bundle.versionName} (${bundle.versionCode})`;
      this.aboutBuild = bundle.appInfo.debug ? '调试构建' : '发布构建';
    } catch (_) {
      this.aboutVersion = '';
      this.aboutBuild = '';
      this.aboutNotice = '无法读取应用版本';
    }
  }

  private debugInformation(): string {
    const bundle = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
    return `Honya ${bundle.versionName} (${bundle.versionCode})\n${bundle.name}\n${deviceInfo.osFullName}\nAPI ${deviceInfo.sdkApiVersion}\n${deviceInfo.productModel}`;
  }

  private async copyAboutInformation(): Promise<void> {
    try {
      await pasteboard.getSystemPasteboard()
        .setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.debugInformation()));
      this.aboutNotice = '';
      this.getUIContext().getPromptAction().showToast({ message: '已复制调试信息' });
    } catch (_) {
      this.aboutNotice = '复制调试信息失败';
    }
  }

  private openAboutLicenses(): void {
    this.aboutLicensesReturnOffset = this.settingsScroller.currentOffset().yOffset;
    this.settingsScroller.scrollEdge(Edge.Top);
    this.animateSettingsResize(() => { this.aboutLicensesOpen = true; });
    this.aboutNotice = '';
  }

  private async loadAboutLicenses(): Promise<void> {
    this.aboutNotice = '';
    const license = this.selectedLicense;
    const cc0Selected = license === 'Simple Icons';
    if (cc0Selected ? this.cc0LicenseText : this.aboutLicenseText) return;
    try {
      const context = this.getUIContext().getHostContext();
      if (!context) throw new Error('无法读取许可证');
      if (cc0Selected) {
        const cc0 = await context.resourceManager.getRawFileContent('cc0-1.0.txt');
        this.cc0LicenseText = util.TextDecoder.create('utf-8', { fatal: true }).decodeToString(cc0).trim()
          .replace(/([^\r\n])\r?\n[ \t]*(?=[a-zA-Z("])(?![ivx]+\. |[a-d]\. |CC0 1\.0 Universal|Statement of Purpose)/gi, '$1 ');
        return;
      }
      const bytes = await context.resourceManager.getRawFileContent('mihon-apache-2.0.txt');
      const text = util.TextDecoder.create('utf-8', { fatal: true }).decodeToString(bytes);
      this.aboutLicenseText = text.trim().split(/\r?\n[ \t]*\r?\n/)
        .map((paragraph: string, index: number): string => paragraph.trim()
          .replace(/\r?\n[ \t]*/g, index === 0 ? '\n' : ' ')).join('\n\n');
    } catch (_) {
      if (this.licenseDetailOpen && this.selectedLicense === license) this.aboutNotice = '无法读取许可证';
    }
  }

  private async openAboutLink(url: string): Promise<void> {
    this.aboutNotice = '';
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
      if (!context) throw new Error('无法打开链接');
      await context.openLink(url, { appLinkingOnly: false });
    } catch (_) {
      this.aboutNotice = '无法打开链接';
    }
  }

  private queuedWorkerText(): string {
    if (!this.scheduleReady) return this.scheduleError || '正在读取更新计划…';
    return this.schedule.enabled ? this.updateScheduleDescription() : '-';
  }

  private updateScheduleDescription(): string {
    return scheduleDescription(this.schedule, Date.now(), appTimeFormatter(this.systemTimeDisplay, true));
  }

  private finishedWorkerText(): string {
    return this.scheduleReady ? (this.schedule.lastResult || '-') : '-';
  }

  private openWorkerInfo(): void {
    this.workerCopyNotice = '';
    this.workerInfoOpen = true;
    this.stopWorkerObservation();
    this.workerRunning = activeUpdateCheck(libraryRuntime.getRepository()) !== undefined;
    this.refreshSchedule();
    this.workerTimer = setInterval(() => {
      const running = activeUpdateCheck(libraryRuntime.getRepository()) !== undefined;
      if (this.workerRunning && !running) this.refreshSchedule();
      this.workerRunning = running;
    }, 500);
  }

  private stopWorkerObservation(): void {
    if (this.workerTimer < 0) return;
    clearInterval(this.workerTimer);
    this.workerTimer = -1;
  }

  private runningWorkerText(): string {
    return this.workerRunning ? '正在检查书架更新' : '-';
  }

  @Builder
  private workerSection(title: string, value: string) {
    Column() {
      Text(title).fontSize(16).fontWeight(FontWeight.Medium).padding({ top: 8, bottom: 8 })
      Text(value).fontSize(14).fontFamily('monospace').fontColor(this.themeSubtext)
    }.alignItems(HorizontalAlign.Start)
  }

  @Builder
  private debugInfoRow(label: string, value: string) {
    Column({ space: 4 }) {
      Text(label).fontSize(16)
      Text(value).fontSize(12).fontColor(this.themeSubtext).width('100%')
        .wordBreak(WordBreak.BREAK_WORD)
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  private showDebugInformation(): void {
    try {
      this.debugText = this.debugInformation();
      try {
        const engine = webview.WebviewController.getActiveWebEngineVersion();
        this.debugWebEngine = engine === webview.ArkWebEngineVersion.ARKWEB_EVERGREEN ? '系统最新内核' :
          ['系统默认', 'M114', 'M132', 'M144'][engine] ?? '未知版本';
      } catch (_) {
        this.debugWebEngine = '不可用';
      }
      this.advancedNotice = '';
      this.advancedDebugReturnOffset = this.settingsScroller.currentOffset().yOffset;
      this.settingsScroller.scrollTo({ xOffset: 0, yOffset: 0 });
      this.debugOpen = true;
    } catch (_) {
      this.advancedNotice = '读取调试信息失败';
    }
  }

  private loadCacheSize(refreshStorage: boolean = true): void {
    if (this.clearingCache) return;
    const request = ++this.cacheSizeRequest;
    if (refreshStorage) this.loadStorageUsage();
    this.cacheBytes = -1;
    this.cacheNotice = '';
    imageRuntime.cacheSize().then((bytes: number) => {
      if (request === this.cacheSizeRequest) this.cacheBytes = bytes;
    }).catch(() => {
      if (request === this.cacheSizeRequest) this.cacheNotice = '无法读取图片缓存大小';
    });
  }

  private loadStorageUsage(): void {
    if (this.storageLoading) return;
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (context?.filesDir) {
      this.storagePath = context.filesDir;
      this.storageLoading = true;
      Promise.all([statvfs.getFreeSize(context.filesDir), statvfs.getTotalSize(context.filesDir)]).then((sizes: number[]) => {
        this.storageTotal = sizes[1];
        this.storageFree = Math.min(sizes[1], Math.max(0, sizes[0]));
        this.storageLoading = false;
      }).catch(() => {
        this.storageTotal = 0;
        this.storageFree = 0;
        this.storageLoading = false;
      });
    }
  }

  private cacheSizeLabel(): string {
    if (this.clearingCache) return '正在清理图片缓存…';
    if (this.cacheBytes < 0) return this.cacheNotice ? '已用缓存：未知' : '正在读取缓存大小…';
    return `已使用：${this.formatStorageBytes(this.cacheBytes)}`;
  }

  private formatStorageBytes(bytes: number): string {
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    let size = bytes;
    let unit = 0;
    while (size >= 1000 && unit < units.length - 1) {
      size /= 1000;
      unit++;
    }
    return `${size.toLocaleString(undefined, { maximumFractionDigits: 2 })} ${units[unit]}`;
  }

  private async clearImageCache(): Promise<void> {
    if (this.clearingCache) return;
    if (downloadRuntime.hasActiveTransfers()) {
      this.cacheNotice = '下载进行中，请稍后清理';
      return;
    }
    this.clearingCache = true;
    this.cacheNotice = '';
    try {
      this.cacheBytes = await imageRuntime.clearCache();
      this.cacheNotice = this.cacheBytes === 0 ? '图片缓存已清理' : '部分图片缓存仍在使用或无法清理';
    } catch (_) {
      this.cacheNotice = '清理图片缓存失败';
    } finally {
      this.clearingCache = false;
    }
    try {
      this.getUIContext().getPromptAction().showToast({ message: this.cacheNotice });
    } catch (_) {}
  }

  private async saveMarkDuplicatesRead(enabled: boolean): Promise<void> {
    if (this.markDuplicatesBusy || enabled === this.markDuplicatesRead) return;
    this.markDuplicatesBusy = true;
    this.markDuplicatesError = '';
    try {
      await updatesPreferences.setMarkExistingDuplicatesRead(enabled);
      this.markDuplicatesRead = enabled;
    } catch (_) {
      this.markDuplicatesError = '无法保存重复章节设置';
    } finally {
      this.markDuplicatesBusy = false;
    }
  }

  private async saveReadDeletion(setting: 'marked' | 'slots' | 'bookmarks' | 'categories',
    value: boolean | number | string): Promise<void> {
    if (this.readDeletionBusy) return;
    this.readDeletionBusy = true;
    this.readDeletionError = '';
    try {
      await updatesPreferences.setReadDownloadDeletion(setting, value);
      this.readDeletion = await updatesPreferences.getReadDownloadDeletion();
      if (setting === 'categories') this.closeSettingOptions();
    } catch (_) {
      this.readDeletionError = '无法保存删除章节设置';
    } finally {
      this.readDeletionBusy = false;
    }
  }

  private async openReadDeletionCategories(): Promise<void> {
    if (this.readDeletionBusy || this.readDeletionCategoriesOpen) return;
    this.readDeletionBusy = true;
    this.readDeletionError = '';
    try {
      const categories = await this.repository.listCategories();
      this.downloadCategories = [{ id: '0', name: '默认', sortOrder: -1, backupOrder: '0', flags: '' },
        ...categories.filter((category: LibraryCategory): boolean => category.id !== '0')];
      this.downloadCategoriesOpen = false;
      this.readDeletionCategoryDraft = this.readDeletion.excludedCategories.slice();
      this.readDeletionCategoriesOpen = true;
      this.settingOptionsDialogId = await openPageDialog(this.getUIContext(), {
        backgroundColor: Color.Transparent, backgroundBlurStyle: BlurStyle.NONE,
        shadow: { radius: 0, offsetX: 0, offsetY: 0, color: Color.Transparent }, cornerRadius: 0,
        builder: () => { this.readDeletionCategoriesDialog(); },
        onDidDisappear: () => {
          this.settingOptionsDialogId = -1;
          this.readDeletionCategoriesOpen = false;
        }
      });
    } catch (_) {
      this.readDeletionCategoriesOpen = false;
      this.readDeletionError = '无法读取分类';
    } finally {
      this.readDeletionBusy = false;
    }
  }

  private toggleReadDeletionCategory(id: string): void {
    if (this.readDeletionBusy) return;
    const draft = this.readDeletionCategoryDraft;
    this.readDeletionCategoryDraft = draft.includes(id) ?
      draft.filter((value: string): boolean => value !== id) : draft.concat([id]);
  }

  private async loadDownloadAheadAmount(): Promise<void> {
    this.downloadAheadBusy = true;
    this.downloadAheadError = '';
    try {
      this.downloadAheadAmount = await updatesPreferences.getDownloadAheadAmount();
      this.downloadAheadLoaded = true;
    } catch (_) {
      this.downloadAheadError = '无法读取预先下载设置';
    } finally {
      this.downloadAheadBusy = false;
    }
  }

  private async setDownloadAheadAmount(value: number): Promise<void> {
    if (!this.downloadAheadLoaded || this.downloadAheadBusy || value === this.downloadAheadAmount) return;
    this.downloadAheadBusy = true;
    this.downloadAheadError = '';
    try {
      await updatesPreferences.setDownloadAheadAmount(value);
      this.downloadAheadAmount = value;
    } catch (_) {
      this.downloadAheadError = '无法保存预先下载设置';
    } finally {
      this.downloadAheadBusy = false;
    }
  }

  private async loadSaveAsCbz(): Promise<void> {
    this.saveAsCbzBusy = true;
    this.saveAsCbzError = '';
    try {
      this.saveAsCbz = await updatesPreferences.saveChaptersAsCBZ();
      this.saveAsCbzLoaded = true;
    } catch (_) {
      this.saveAsCbzError = '无法读取 CBZ 下载设置';
    } finally {
      this.saveAsCbzBusy = false;
    }
  }

  private async setSaveAsCbz(enabled: boolean): Promise<void> {
    if (!this.saveAsCbzLoaded || this.saveAsCbzBusy || this.saveAsCbz === enabled) return;
    this.saveAsCbzBusy = true;
    this.saveAsCbzError = '';
    try {
      await updatesPreferences.setSaveChaptersAsCBZ(enabled);
      this.saveAsCbz = enabled;
    } catch (_) {
      this.saveAsCbzError = '无法保存 CBZ 下载设置';
    } finally {
      this.saveAsCbzBusy = false;
    }
  }

  private async saveDownloadParallelLimit(sources: boolean, value: number): Promise<void> {
    if (this.downloadParallelBusy ||
      value === (sources ? this.downloadParallelSources : this.downloadParallelPages)) return;
    this.downloadParallelBusy = true;
    this.downloadParallelError = '';
    try {
      await updatesPreferences.setDownloadParallelLimit(sources, value);
      this.downloadParallelSources = updatesPreferences.parallelSourceLimit();
      this.downloadParallelPages = updatesPreferences.parallelPageLimit();
    } catch (_) {
      this.downloadParallelError = '无法保存下载并发设置';
    } finally {
      this.downloadParallelBusy = false;
    }
  }

  private async saveWifiOnly(value: boolean): Promise<void> {
    if (this.wifiOnlyBusy || this.wifiOnly === value) return;
    this.wifiOnlyBusy = true;
    this.wifiOnlyError = '';
    try {
      await updatesPreferences.setWifiOnlyDownloads(value);
      this.wifiOnly = value;
    } catch (_) {
      this.wifiOnlyError = '无法保存 Wi-Fi 下载设置';
    } finally {
      this.wifiOnlyBusy = false;
    }
  }

  private async saveAutoDownloadSkipRead(enabled: boolean): Promise<void> {
    if (this.autoDownloadBusy) return;
    this.autoDownloadBusy = true;
    this.autoDownloadError = '';
    try {
      await updatesPreferences.setAutoDownloadSkipReadNumbers(enabled);
      this.autoDownloadScope = { skipReadNumbers: enabled, include: this.autoDownloadScope.include,
        exclude: this.autoDownloadScope.exclude };
    } catch (_) {
      this.autoDownloadError = '无法保存自动下载设置';
    } finally {
      this.autoDownloadBusy = false;
    }
  }

  private async openDownloadCategories(): Promise<void> {
    if (this.autoDownloadBusy || this.downloadCategoriesOpen) return;
    this.autoDownloadBusy = true;
    this.autoDownloadError = '';
    try {
      const categories = await this.repository.listCategories();
      this.downloadCategories = [{ id: '0', name: '默认', sortOrder: -1, backupOrder: '0', flags: '' },
        ...categories.filter((category: LibraryCategory): boolean => category.id !== '0')];
      this.readDeletionCategoriesOpen = false;
      this.downloadCategoryDraft = this.autoDownloadScope;
      this.downloadCategoriesOpen = true;
      this.settingOptionsDialogId = await openPageDialog(this.getUIContext(), {
        backgroundColor: Color.Transparent, backgroundBlurStyle: BlurStyle.NONE,
        shadow: { radius: 0, offsetX: 0, offsetY: 0, color: Color.Transparent }, cornerRadius: 0,
        builder: () => { this.autoDownloadCategoriesDialog(); },
        onDidDisappear: () => {
          this.settingOptionsDialogId = -1;
          this.downloadCategoriesOpen = false;
        }
      });
    } catch (_) {
      this.downloadCategoriesOpen = false;
      this.autoDownloadError = '无法读取分类';
    } finally {
      this.autoDownloadBusy = false;
    }
  }

  private cycleDownloadCategory(id: string): void {
    if (this.autoDownloadBusy) return;
    const draft = this.downloadCategoryDraft;
    const include = draft.include.filter((value: string): boolean => value !== id);
    const exclude = draft.exclude.filter((value: string): boolean => value !== id);
    if (draft.include.includes(id)) {
      exclude.push(id);
    } else if (!draft.exclude.includes(id)) {
      include.push(id);
    }
    this.downloadCategoryDraft = { skipReadNumbers: draft.skipReadNumbers, include, exclude };
  }

  private async saveDownloadCategories(): Promise<void> {
    if (this.autoDownloadBusy) return;
    this.autoDownloadBusy = true;
    this.autoDownloadError = '';
    try {
      await updatesPreferences.setAutoDownloadCategories(this.downloadCategoryDraft.include, this.downloadCategoryDraft.exclude);
      this.autoDownloadScope = this.downloadCategoryDraft;
      this.closeSettingOptions();
    } catch (_) {
      this.autoDownloadError = '无法保存自动下载分类';
    } finally {
      this.autoDownloadBusy = false;
    }
  }

  private async saveAutoDownload(enabled: boolean): Promise<void> {
    if (this.autoDownloadBusy || this.autoDownload === enabled) return;
    this.autoDownloadBusy = true;
    this.autoDownloadError = '';
    try {
      await updatesPreferences.setAutoDownloadNewChapters(enabled);
      this.autoDownload = enabled;
      if (!enabled) this.downloadCategoriesOpen = false;
    } catch (_) {
      this.autoDownloadError = '无法保存自动下载设置';
    } finally {
      this.autoDownloadBusy = false;
    }
  }

  private async refreshSchedule(): Promise<void> {
    try {
      await libraryRuntime.waitUntilReady();
      this.schedule = await libraryRuntime.getRepository().getUpdateSchedule();
      this.scheduleReady = true;
    } catch (error) {
      this.scheduleError = `无法读取更新设置：${String(error)}`;
    }
  }

  private async saveSchedule(enabled: boolean, intervalMs: number): Promise<void> {
    if (!this.scheduleReady || this.scheduleBusy) return;
    const previous: UpdateScheduleState = this.schedule;
    const interval: number = normalizeInterval(intervalMs);
    if (enabled === previous.enabled && interval === previous.intervalMs) return;
    this.scheduleBusy = true;
    this.scheduleError = '';
    this.schedule = {
      enabled, intervalMs: interval, lastCheckAt: previous.lastCheckAt, lastResult: previous.lastResult,
      skipOutsideReleasePeriod: previous.skipOutsideReleasePeriod
    };
    try {
      await libraryRuntime.getRepository().saveUpdateScheduleSettings(enabled, interval);
      await this.refreshSchedule();
    } catch (error) {
      this.schedule = previous;
      this.scheduleError = `无法保存更新设置：${String(error)}`;
    } finally {
      this.scheduleBusy = false;
    }
  }

  private async saveReleaseRestriction(enabled: boolean): Promise<void> {
    if (!this.scheduleReady || this.scheduleBusy || enabled === (this.schedule.skipOutsideReleasePeriod !== false)) return;
    this.scheduleBusy = true;
    this.scheduleError = '';
    try {
      await libraryRuntime.getRepository().saveReleasePeriodRestriction(enabled);
      await this.refreshSchedule();
    } catch (error) {
      this.scheduleError = `无法保存预测更新时间设置：${String(error)}`;
    } finally {
      this.scheduleBusy = false;
    }
  }

  private async checkNow(): Promise<void> {
    if (this.scheduleBusy) return;
    this.scheduleBusy = true;
    this.scheduleError = '';
    this.checking = true;
    try {
      await libraryRuntime.waitUntilReady();
      const repository: LibraryRepository = libraryRuntime.getRepository();
      await sourceRuntime.waitUntilReady();
      const result = await runManualUpdateCheck(repository, async (): Promise<LibraryUpdateOutcome[]> => (await createLibraryUpdater(repository)).check(), Date.now());
      await this.refreshSchedule();
      if (result.recordError || (!result.completed && result.summary !== this.schedule.lastResult)) {
        this.scheduleError = result.summary;
      }
    } catch (error) {
      this.scheduleError = `无法检查更新：${String(error)}`;
    } finally {
      this.checking = false;
      this.scheduleBusy = false;
    }
  }

  private save(partial: ReaderSettings): void {
    this.settings = partial;
    this.repository.saveReaderSettings(partial).catch((error: Error) => console.error(`Settings save failed: ${error.message}`));
  }

  private async setAutomaticBackupInterval(label: string): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || this.backupScheduleBusy) return;
    this.backupScheduleBusy = true;
    this.backupScheduleError = '';
    try {
      await setAutomaticBackupLabel(context, label);
      this.backupIntervalLabel = label;
    } catch (_) {
      this.backupScheduleError = '无法保存自动备份计划，请重试';
    } finally {
      this.backupScheduleBusy = false;
    }
  }

  private async openRestoreBackup(): Promise<void> {
    const automatic = await backupFileReaderRuntime.hasAutomaticBackup();
    if (!this.open) return;
    this.pickBackupOnOpen = !automatic;
    this.backupOpen = true;
  }

  private openCreateBackup(): void {
    this.exportStage = 'idle';
    this.exportMessage = '';
    this.exportResult = undefined;
    this.animateSettingsResize(() => { this.createBackupOpen = true; });
  }

  private currentCreateBackupOptions(): BackupCreateOptions {
    return {
      libraryEntries: this.backupOptLibrary,
      categories: this.backupOptCategories,
      chapters: this.backupOptLibrary && this.backupOptChapters,
      tracking: this.backupOptLibrary && this.backupOptTracking,
      history: this.backupOptLibrary && this.backupOptHistory,
      readEntries: this.backupOptLibrary && this.backupOptReadEntries
    };
  }

  private updateAppearanceTheme(partial: AppAppearanceTheme): void {
    const context = this.getUIContext().getHostContext();
    if (!context || this.appearanceThemeBusy) return;
    const previous = this.appearanceTheme;
    this.appearanceTheme = partial;
    this.appearanceThemeBusy = true;
    this.appearanceThemeError = '';
    saveAppAppearanceTheme(context, partial).catch(() => {
      this.appearanceTheme = previous;
      this.appearanceThemeError = '无法保存外观主题设置';
    }).finally(() => {
      this.appearanceThemeBusy = false;
    });
  }

  private onTabletUiModeChanged(): void {
    if (this.lastSettingsWidth > 0 && this.lastSettingsHeight > 0) {
      this.applySettingsLayout(this.lastSettingsWidth, this.lastSettingsHeight);
    }
  }

  private applySettingsLayout(width: number, height: number): void {
    const viewportHeight = this.inMoreSheet || SearchKeyboardAvoidance.isActive() ? this.windowSize.height : height;
    const twoPane = resolveTabletUi((this.appTabletUiMode as TabletUiMode) ?? 'automatic', width, viewportHeight);
    if (twoPane && !this.section && !this.searchingSettings) {
      this.settingsDefaultPane = true;
      this.section = '外观';
    }
    if (!twoPane) {
      this.settingsNavigationPositioned = false;
      this.settingsNavigationScrolled = false;
      if (this.settingsDefaultPane && !this.searchingSettings && this.section === '外观') {
        this.settingsDefaultPane = false;
        this.section = '';
      }
    }
    this.settingsNavigationWidth = twoPane ? Math.min(width / 2, 450) : 0;
    this.compactSectionRows = twoPane || (viewportHeight > 0 && viewportHeight < 500);
  }

  private async selectLocalComicImages(): Promise<void> {
    if (this.importingLocalComic) return;
    this.importingLocalComic = true;
    try {
      this.selectedLocalImages = await localComicImportRuntime.selectImages();
    } catch (error) {
      this.localImportNotice = `选择图片失败：${error instanceof Error ? error.message : String(error)}`;
    } finally {
      this.importingLocalComic = false;
    }
  }

  private async importLocalComic(images: boolean): Promise<void> {
    if (this.importingLocalComic) return;
    this.importingLocalComic = true;
    if (!this.localImportBatchOpen) {
      this.localImportNotice = '';
      this.localImportedCount = 0;
      this.localDuplicatesCount = 0;
      this.localFailuresCount = 0;
      this.localFirstFailure = '';
    }
    try {
      const result = await (images ? localComicImportRuntime.commitImages() : localComicImportRuntime.importArchive());
      if (!result) return;
      const imageFailure = images ? result.failures[0] : undefined;
      if (imageFailure) {
        this.localImportNotice = `导入失败：${imageFailure.message}`;
        return;
      }
      if (images) this.selectedLocalImages = 0;
      this.localImportBatchOpen = true;
      this.localImportedCount += result.imported.length;
      this.localDuplicatesCount += result.duplicates.length;
      this.localFailuresCount += result.failures.length;
      const failure = result.failures[0];
      if (failure && !this.localFirstFailure) this.localFirstFailure = `\n${failure.title}：${failure.message}`;
      this.localImportNotice = `已导入 ${this.localImportedCount} 部，跳过重复 ${this.localDuplicatesCount} 份，失败 ${this.localFailuresCount} 份` +
        this.localFirstFailure;
      if (result.imported.length > 0) this.onLibraryChanged();
    } catch (error) {
      this.localImportNotice = `导入失败：${error instanceof Error ? error.message : String(error)}`;
    } finally {
      this.importingLocalComic = false;
    }
  }

  /** One-shot export: collect -> encode -> picker.save -> write. Never fabricates success. */
  private exportBackup(): void {
    const createOptions = this.currentCreateBackupOptions();
    this.settingsScroller.scrollTo({ xOffset: 0, yOffset: 0 });
    this.exportStage = 'exporting';
    this.exportMessage = '正在整理书架并生成 .tachibk 备份…';
    this.exportResult = undefined;
    backupFileWriterRuntime.export(
      () => { this.exportMessage = '请选择备份保存位置。'; },
      () => { this.exportMessage = '正在写入备份文件…'; },
      createOptions
    ).then((result: BackupExportResult | undefined) => {
      if (result === undefined) {
        this.exportStage = 'idle';
        this.exportMessage = '已取消保存位置选择。';
        return;
      }
      this.exportResult = result;
      this.exportStage = 'done';
      this.createBackupOpen = false;
      this.exportMessage = `已导出 ${result.fileName || '备份'}（${(result.bytes / 1024).toFixed(1)} KB）。` +
        `漫画 ${result.stats.mangaCount}、章节 ${result.stats.chapterCount}、历史 ${result.stats.historyCount}、` +
        `分类 ${result.stats.categoryCount}、来源 ${result.stats.sourceCount}。`;
    }).catch((error: Error) => {
      this.exportStage = 'error';
      this.exportMessage = `创建备份失败：${error instanceof Error ? error.message : String(error)}`;
    });
  }

  @Builder
  private backupOptionRow(label: string, checked: boolean, enabled: boolean,
    onToggle: (next: boolean) => void, indent: boolean = false) {
    Row({ space: 12 }) {
      Checkbox({ name: label })
        .select(checked)
        .selectedColor(this.themePrimary)
        .enabled(enabled)
        .onChange((next: boolean) => onToggle(next))
      Text(label)
        .fontSize(15)
        .fontColor(this.themeText)
        .opacity(enabled ? 1 : 0.45)
        .layoutWeight(1)
    }
    .width('100%')
    .constraintSize({ minHeight: 44 })
    .padding({ left: indent ? 28 : 4, right: 4, top: 6, bottom: 6 })
    .onClick(() => {
      if (enabled) onToggle(!checked);
    })
  }

  @Builder
  private appearanceModeButton(label: string, mode: AppThemeMode) {
    Button(label, { type: ButtonType.Capsule })
      .layoutWeight(1)
      .height(38)
      .fontSize(13)
      .fontWeight(FontWeight.Medium)
      .backgroundColor(this.appearanceTheme.themeMode === mode ? this.themePrimaryContainer : this.settingsCardSurface())
      .fontColor(this.appearanceTheme.themeMode === mode ? this.themePrimary : this.themeSubtext)
      .enabled(!this.appearanceThemeBusy)
      .onClick(() => {
        if (this.appearanceTheme.themeMode === mode) return;
        this.updateAppearanceTheme({
          themeMode: mode,
          appTheme: this.appearanceTheme.appTheme,
          themeDarkAmoled: this.appearanceTheme.themeDarkAmoled,
          tabletUiMode: this.appearanceTheme.tabletUiMode,
          imagesInDescription: this.appearanceTheme.imagesInDescription
        });
      })
  }

  @Builder
  private backupExportFeedback(): void {
    Column() {
      Text(this.exportMessage)
        .width('100%').wordBreak(WordBreak.BREAK_WORD)
        .copyOption(this.exportStage === 'error' ? CopyOptions.LocalDevice : CopyOptions.None)
        .fontSize(13)
        .fontColor(this.exportStage === 'error' ? this.themeError : this.themeText)
      if (this.exportResult) {
        Text(this.exportResult.uri).fontSize(11).fontColor('#9CA3AF').margin({ top: 6 })
        if (this.exportResult.warnings.length > 0) {
          Divider().margin({ top: 8, bottom: 8 })
          Text('导出说明').fontSize(12).fontColor(this.themeSubtext)
          this.exportWarnings(this.exportResult.warnings)
        }
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16, bottom: 16 })
  }

  @Builder
  private exportWarnings(warnings: string[]): void {
    Column() {
      ForEach(warnings, (item: string) => {
        Row() {
          Text('•').fontSize(12).fontColor('#B45309').margin({ right: 8 })
          Text(item).fontSize(12).fontColor(this.themeSubtext).layoutWeight(1)
        }
        .width('100%')
        .padding({ top: 3, bottom: 3 })
      }, (item: string) => item)
    }
    .width('100%')
  }

  private dateFormatOptions(): SelectOption[] {
    const now = new Date();
    return APP_DATE_FORMATS.map((format: string): SelectOption =>
      ({ value: `${format || '默认'} (${formatAppDate(now, format, this.systemTimeDisplay)})` }));
  }

  private settingOptionsDialogId: number = -1;

  private async loadVerticalNavigator(): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || this.verticalNavigatorBusy) return;
    this.verticalNavigatorBusy = true;
    this.verticalNavigatorError = '';
    try {
      this.verticalNavigator = await readReaderVerticalNavigator(context);
      this.verticalNavigatorLoaded = true;
    } catch (_) {
      this.verticalNavigatorError = '无法读取纵向章节导航设置';
    } finally {
      this.verticalNavigatorBusy = false;
    }
  }

  private async setVerticalNavigator(settings: ReaderVerticalNavigatorSettings): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || !this.verticalNavigatorLoaded || this.verticalNavigatorBusy) return;
    this.verticalNavigatorBusy = true;
    this.verticalNavigatorError = '';
    try {
      await saveReaderVerticalNavigator(context, settings);
      this.verticalNavigator = settings;
      if (settings.modes === this.verticalNavigatorDraft) this.closeSettingOptions();
    } catch (_) {
      this.verticalNavigatorError = '无法保存纵向章节导航设置';
    } finally {
      this.verticalNavigatorBusy = false;
    }
  }

  private settingOptionsScroller: Scroller = new Scroller();
  @State private settingOptionsOffset: number = 0;
  @State private settingOptionsViewport: number = 0;
  @State private settingOptionsContent: number = 0;

  private openSettingOptions(title: string, options: SelectOption[], selected: number, onSelect: (index: number) => void): void {
    if (hasPageDialog() || this.licenseDetailOpen) return;
    this.settingOptionsOffset = 0;
    this.settingOptionsViewport = 0;
    this.settingOptionsContent = 0;
    openPageDialog(this.getUIContext(), {
      backgroundColor: Color.Transparent, backgroundBlurStyle: BlurStyle.NONE,
      shadow: { radius: 0, offsetX: 0, offsetY: 0, color: Color.Transparent }, cornerRadius: 0,
      builder: () => { this.settingOptionsDialog(title, options, selected, onSelect); },
      onDidDisappear: () => { this.settingOptionsDialogId = -1; }
    }).then((id: number) => { this.settingOptionsDialogId = id; })
      .catch(() => {
        try { this.getUIContext().getPromptAction().showToast({ message: '无法打开' + title }); } catch (_) {}
      });
  }

  private closeSettingOptions(): void {
    if (this.settingOptionsDialogId < 0) return;
    try {
      this.getUIContext().getPromptAction().closeCustomDialog(this.settingOptionsDialogId);
    } catch (_) {}
    this.settingOptionsDialogId = -1;
  }

  @Builder
  private settingOptionsDialog(title: string, options: SelectOption[], selected: number, onSelect: (index: number) => void) {
    Column({ space: 12 }) {
      Text(title).fontSize(24).fontWeight(FontWeight.Normal).fontColor(this.themeText).width('100%')
      Scroll(this.settingOptionsScroller) {
        Column() {
          ForEach(options, (option: SelectOption, index: number) => {
            Row({ space: 24 }) {
              Radio({ group: 'settingOptions', value: String(index) })
                .checked(selected === index)
                .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
              Text(option.value).fontSize(16).fontColor(this.themeText).layoutWeight(1)
            }.width('100%').constraintSize({ minHeight: 48 })
            .accessibilityText(option.value.toString()).accessibilitySelected(selected === index)
            .onClick(() => {
              if (selected !== index) {
                this.closeSettingOptions();
                onSelect(index);
              }
            })
          }, (_: SelectOption, index: number): string => String(index))
        }.onAreaChange((_: Area, area: Area) => { this.settingOptionsContent = Number(area.height); })
      }.width('100%').constraintSize({ maxHeight: '55%' }).scrollBar(BarState.Auto)
        .onAreaChange((_: Area, area: Area) => { this.settingOptionsViewport = Number(area.height); })
        .onDidScroll(() => { this.settingOptionsOffset = this.settingOptionsScroller.currentOffset().yOffset; })
        .border({
          width: { top: 1, bottom: 1 },
          color: {
            top: this.settingOptionsOffset > 1 ? '#CAC4D0' : Color.Transparent,
            bottom: this.settingOptionsViewport > 0 &&
              this.settingOptionsContent - this.settingOptionsViewport - this.settingOptionsOffset > 1 ? '#CAC4D0' : Color.Transparent
          }
        })
      Button('取消', { type: ButtonType.Normal })
        .height(48).fontColor(this.themePrimary).backgroundColor(Color.Transparent)
        .alignSelf(ItemAlign.End).onClick(() => this.closeSettingOptions())
    }.alignItems(HorizontalAlign.Start).padding(24)
    .width('90%').constraintSize({ maxWidth: 420 }).borderRadius(28).backgroundColor(this.themeBg)
  }

  @Builder
  private trackerLoginDialog() {
    Scroll() {
      Column({ space: 12 }) {
        Row() {
          Text(this.trackerAccount ? '要退出 MangaUpdates 吗？' : '登录 MangaUpdates')
            .fontSize(24).fontWeight(FontWeight.Normal).fontColor(this.themeText).layoutWeight(1).textAlign(this.trackerAccount ? TextAlign.Center : TextAlign.Start)
          if (!this.trackerAccount) {
            Button({ type: ButtonType.Normal }) {
              SymbolGlyph($r('sys.symbol.xmark')).fontSize(24).fontColor([this.themeSubtext]).accessibilityLevel('no')
            }.width(48).height(48).backgroundColor(Color.Transparent)
              .accessibilityText('关闭').onClick(() => this.closeSettingOptions())
          }
        }.width('100%')
        if (!this.trackerAccount) {
          Stack({ alignContent: Alignment.TopStart }) {
            TextInput({ text: this.trackerUser, placeholder: this.trackerUserFocused || this.trackerUser.length > 0 ? '' : '用户名' })
              .width('100%').constraintSize({ minHeight: 56 }).borderRadius(4)
              .margin({ top: 8 })
              .backgroundColor(Color.Transparent).fontSize(16).fontColor(this.themeText)
              .accessibilityText('MangaUpdates 用户名')
              .onSubmit(() => this.getUIContext().getFocusController().requestFocus('trackerLoginPassword'))
              .enterKeyType(EnterKeyType.Next).enabled(!this.trackerBusy).onChange((value: string) => { this.trackerUser = value; })
              .border({
                width: this.trackerUserFocused ? 2 : 1,
                color: this.trackerMessage && !this.trackerBusy ? this.themeError : this.trackerUserFocused ? this.themePrimary : '#79747E'
              })
              .onFocus(() => { this.trackerUserFocused = true; })
              .onBlur(() => { this.trackerUserFocused = false; })
            if (this.trackerUserFocused || this.trackerUser.length > 0) {
              Text('用户名').fontSize(12).fontColor(this.trackerMessage && !this.trackerBusy ? this.themeError : this.trackerUserFocused ? this.themePrimary : this.themeSubtext)
                .margin({ left: 12 }).padding({ left: 4, right: 4 }).backgroundColor(this.themeBg)
                .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
            }
          }.width('100%')
          Stack({ alignContent: Alignment.TopStart }) {
            TextInput({ text: this.trackerPassword, placeholder: this.trackerPasswordFocused || this.trackerPassword.length > 0 ? '' : '密码' })
              .width('100%').constraintSize({ minHeight: 56 }).borderRadius(4)
              .margin({ top: 8 })
              .backgroundColor(Color.Transparent).fontSize(16).fontColor(this.themeText)
              .id('trackerLoginPassword')
              .onSubmit(() => this.getUIContext().getFocusController().clearFocus())
              .accessibilityText('MangaUpdates 密码')
              .type(InputType.Password).showPasswordIcon(true).enterKeyType(EnterKeyType.Done).enabled(!this.trackerBusy)
              .onChange((value: string) => { this.trackerPassword = value; })
              .border({
                width: this.trackerPasswordFocused ? 2 : 1,
                color: this.trackerMessage && !this.trackerBusy ? this.themeError : this.trackerPasswordFocused ? this.themePrimary : '#79747E'
              })
              .onFocus(() => { this.trackerPasswordFocused = true; })
              .onBlur(() => { this.trackerPasswordFocused = false; })
            if (this.trackerPasswordFocused || this.trackerPassword.length > 0) {
              Text('密码').fontSize(12).fontColor(this.trackerMessage && !this.trackerBusy ? this.themeError : this.trackerPasswordFocused ? this.themePrimary : this.themeSubtext)
                .margin({ left: 12 }).padding({ left: 4, right: 4 }).backgroundColor(this.themeBg)
                .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
            }
          }.width('100%')
          if (this.trackerMessage && !this.trackerBusy) {
            Text(this.trackerMessage).fontSize(13).fontColor(this.themeError)
          }
        }
        Row({ space: 4 }) {
          if (this.trackerAccount) {
            Button('取消', { type: ButtonType.Capsule })
              .layoutWeight(1).constraintSize({ minHeight: 48 }).fontColor(this.themePrimary).backgroundColor(Color.Transparent)
              .border({ width: 1, color: '#79747E' }).onClick(() => this.closeSettingOptions())
          }
          Button(this.trackerAccount ? '退出登录' : this.trackerBusy ? '正在登录…' : '登录', { type: ButtonType.Capsule })
            .layoutWeight(1).constraintSize({ minHeight: 48 }).backgroundColor(this.trackerAccount ? '#B3261E' : this.themePrimary).fontColor(this.trackerAccount ? Color.White : this.themeOnPrimary)
            .enabled(!this.trackerBusy && (this.trackerAccount.length > 0 ||
              (this.trackerUser.trim().length > 0 && this.trackerPassword.trim().length > 0)))
            .onClick(() => {
              if (this.trackerAccount) {
                this.changeTrackerLogin();
                this.closeSettingOptions();
              } else {
                const dialogId = this.settingOptionsDialogId;
                this.changeTrackerLogin().then(() => {
                  if (this.trackerAccount && this.settingOptionsDialogId === dialogId) this.closeSettingOptions();
                });
              }
            })
        }.width('100%').justifyContent(FlexAlign.End)
      }.alignItems(HorizontalAlign.Start).padding(24)
        .width('100%')
    }.width('90%').constraintSize({ maxWidth: 420, maxHeight: '75%' })
      .scrollBar(BarState.Auto).borderRadius(28).backgroundColor(this.themeBg)
  }

  private autoDownloadCategorySummary(): string {
    const included = this.downloadCategories.filter(category => this.autoDownloadScope.include.includes(category.id));
    const excluded = this.downloadCategories.filter(category => this.autoDownloadScope.exclude.includes(category.id));
    const allExcluded = excluded.length === this.downloadCategories.length;
    const includeLabel = included.length > 0 && included.length !== this.downloadCategories.length
      ? included.map(category => category.name).join(', ')
      : included.length === this.downloadCategories.length || !allExcluded ? '全部' : '无';
    const excludeLabel = excluded.length === 0 ? '无' : allExcluded ? '全部'
      : excluded.map(category => category.name).join(', ');
    return `包含：${includeLabel}\n排除：${excludeLabel}`;
  }

  @Builder
  private autoDownloadCategoriesDialog() {
    Column({ space: 12 }) {
      Text('分类').fontSize(24).fontWeight(FontWeight.Normal).fontColor(this.themeText)
      Text('排除优先于包含，同时属于包含和排除分类的作品不会自动下载。')
        .fontSize(13).fontColor(this.themeSubtext)
      Scroll() {
        Column() {
          ForEach(this.downloadCategories, (category: LibraryCategory) => {
            Row({ space: 20 }) {
              Image(this.downloadCategoryDraft.exclude.includes(category.id) ? $r('app.media.settings_category_exclude') :
                this.downloadCategoryDraft.include.includes(category.id) ? $r('app.media.settings_category_include') :
                  $r('app.media.settings_category_neutral'))
                .width(24).height(24).fillColor(this.downloadCategoryDraft.exclude.includes(category.id) ||
                  this.downloadCategoryDraft.include.includes(category.id) ? this.themePrimary : this.themeSubtext).accessibilityLevel('no')
              Text(category.name).fontSize(16).fontColor(this.themeText).layoutWeight(1).wordBreak(WordBreak.BREAK_WORD)
            }.width('100%').constraintSize({ minHeight: 48 })
              .accessibilityText(category.name + (this.downloadCategoryDraft.exclude.includes(category.id) ? '，排除' :
                this.downloadCategoryDraft.include.includes(category.id) ? '，包含' : '，未选择'))
              .enabled(!this.autoDownloadBusy).onClick(() => this.cycleDownloadCategory(category.id))
          }, (category: LibraryCategory): string => category.id)
        }
      }.width('100%').constraintSize({ maxHeight: '55%' }).scrollBar(BarState.Auto)
      if (this.autoDownloadError) Text(this.autoDownloadError).fontSize(13).fontColor(this.themeError)
      Row({ space: 8 }) {
        Button('取消', { type: ButtonType.Normal }).enabled(!this.autoDownloadBusy)
          .backgroundColor(Color.Transparent).fontColor(this.themePrimary)
          .onClick(() => this.closeSettingOptions())
        Button('确定', { type: ButtonType.Normal }).enabled(!this.autoDownloadBusy)
          .backgroundColor(Color.Transparent).fontColor(this.themePrimary)
          .onClick(() => { this.saveDownloadCategories(); })
      }.width('100%').justifyContent(FlexAlign.End)
    }.alignItems(HorizontalAlign.Start).padding(24)
      .width('90%').constraintSize({ maxWidth: 420 }).borderRadius(28).backgroundColor(this.themeBg)
  }

  @Builder
  private readDeletionCategoriesDialog() {
    Column({ space: 12 }) {
      Text('排除的分类').fontSize(24).fontWeight(FontWeight.Normal).fontColor(this.themeText).width('100%')
      Scroll() {
        Column() {
          ForEach(this.downloadCategories, (category: LibraryCategory) => {
            Row({ space: 8 }) {
              Checkbox({ name: category.id }).select(this.readDeletionCategoryDraft.includes(category.id))
                .hitTestBehavior(HitTestMode.None)
                .accessibilityLevel('no')
              Text(category.name).fontSize(16).fontColor(this.themeText).layoutWeight(1).wordBreak(WordBreak.BREAK_WORD)
            }.width('100%').constraintSize({ minHeight: 48 })
              .accessibilityText(category.name).accessibilitySelected(this.readDeletionCategoryDraft.includes(category.id))
              .enabled(!this.readDeletionBusy).onClick(() => this.toggleReadDeletionCategory(category.id))
          }, (category: LibraryCategory): string => category.id)
        }
      }.width('100%').constraintSize({ maxHeight: '55%' }).scrollBar(BarState.Auto)
      if (this.readDeletionError) Text(this.readDeletionError).fontSize(13).fontColor(this.themeError)
      Row({ space: 8 }) {
        Button('取消', { type: ButtonType.Normal }).enabled(!this.readDeletionBusy)
          .backgroundColor(Color.Transparent).fontColor(this.themePrimary)
          .onClick(() => this.closeSettingOptions())
        Button('确定', { type: ButtonType.Normal }).enabled(!this.readDeletionBusy)
          .backgroundColor(Color.Transparent).fontColor(this.themePrimary)
          .onClick(() => { this.saveReadDeletion('categories', JSON.stringify(this.readDeletionCategoryDraft)); })
      }.width('100%').justifyContent(FlexAlign.End)
    }.alignItems(HorizontalAlign.Start).padding(24)
      .width('90%').constraintSize({ maxWidth: 420 }).borderRadius(28).backgroundColor(this.themeBg)
  }

  private setVerticalNavigatorDraft(label: string, selected: boolean): void {
    if (selected === this.verticalNavigatorDraft.includes(label)) return;
    this.verticalNavigatorDraft = selected ? [...this.verticalNavigatorDraft, label] :
      this.verticalNavigatorDraft.filter((value: string) => value !== label);
  }

  @Builder
  private verticalNavigatorDialog() {
    Column({ space: 12 }) {
      Text('纵向章节导航').fontSize(24).fontWeight(FontWeight.Normal).fontColor(this.themeText).width('100%')
      Scroll() {
        Column() {
          ForEach(READER_MODE_CHOICES, (choice: ReaderModeChoice) => {
            Row({ space: 8 }) {
              Checkbox({ name: choice.label })
                .select(this.verticalNavigatorDraft.includes(choice.label))
                .hitTestBehavior(HitTestMode.None)
                .accessibilityLevel('no')
              Text(choice.label).fontSize(16).fontColor(this.themeText).layoutWeight(1).wordBreak(WordBreak.BREAK_WORD)
            }.width('100%').constraintSize({ minHeight: 48 })
              .accessibilityText(choice.label).accessibilitySelected(this.verticalNavigatorDraft.includes(choice.label))
              .enabled(!this.verticalNavigatorBusy)
              .onClick(() => this.setVerticalNavigatorDraft(choice.label,
                !this.verticalNavigatorDraft.includes(choice.label)))
          }, (choice: ReaderModeChoice) => choice.label)
        }.width('100%')
      }.width('100%').constraintSize({ maxHeight: '55%' }).scrollBar(BarState.Auto)
      if (this.verticalNavigatorError.length > 0) {
        Text(this.verticalNavigatorError).fontSize(13).fontColor(this.themeError)
      }
      Row({ space: 8 }) {
        Button('取消', { type: ButtonType.Normal }).enabled(!this.verticalNavigatorBusy).backgroundColor(Color.Transparent).fontColor(this.themePrimary)
          .onClick(() => { this.closeSettingOptions(); })
        Button('确定', { type: ButtonType.Normal }).enabled(!this.verticalNavigatorBusy).backgroundColor(Color.Transparent).fontColor(this.themePrimary)
          .onClick(() => this.setVerticalNavigator({
            modes: this.verticalNavigatorDraft, onLeft: this.verticalNavigator.onLeft,
            height: this.verticalNavigator.height
          }))
      }.width('100%').justifyContent(FlexAlign.End)
    }.alignItems(HorizontalAlign.Start).padding(24)
    .width('90%').constraintSize({ maxWidth: 420 }).borderRadius(28).backgroundColor(this.themeBg)
  }

  private async setDatePreferences(format: string, relative: boolean): Promise<void> {
    const context = this.getUIContext().getHostContext();
    if (!context || this.datePreferencesBusy) return;
    this.datePreferencesBusy = true;
    this.datePreferencesError = '';
    const next = new AppDatePreferences(format, relative);
    try {
      await saveAppDatePreferences(context, next);
      this.datePreferences = next;
    } catch (_) {
      this.datePreferencesError = '无法保存日期设置';
    } finally {
      this.datePreferencesBusy = false;
    }
  }

  private systemTimeFormatLabel(): string {
    const hours = this.systemTimeDisplay.use24Hours ? '24小时制' : '12小时制';
    return `跟随系统 · ${hours}（${appTimeFormatter(this.systemTimeDisplay).format(Date.now())}）`;
  }

  private async loadNotificationPrivacy(): Promise<void> {
    try {
      this.hideNotificationContent = await updatesPreferences.getHideNotificationContent();
      this.notificationPrivacyBusy = false;
    } catch (_) {
      this.notificationPrivacyMessage = '无法读取通知隐私设置';
    }
    await this.readNotificationPermission();
  }

  private async readNotificationPermission(): Promise<void> {
    try {
      this.notificationPermissionEnabled = await updatesPreferences.isNotificationEnabled();
    } catch (_) {
      this.notificationPrivacyMessage = '无法读取系统通知状态';
    } finally {
      this.notificationPermissionBusy = false;
    }
  }

  private async setHideNotificationContent(hidden: boolean): Promise<void> {
    if (this.notificationPrivacyBusy || this.hideNotificationContent === hidden) return;
    this.notificationPrivacyBusy = true;
    this.notificationPrivacyMessage = '';
    try {
      await updatesPreferences.setHideNotificationContent(hidden);
      this.hideNotificationContent = hidden;
    } catch (error) {
      this.hideNotificationContent = await updatesPreferences.getHideNotificationContent()
        .catch(() => this.hideNotificationContent);
      this.notificationPrivacyMessage = error instanceof Error ? error.message : '无法保存通知隐私设置';
    } finally {
      this.notificationPrivacyBusy = false;
    }
  }

  private async openSystemNotificationSettings(): Promise<void> {
    if (this.notificationPermissionBusy) return;
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
    if (!context) return;
    this.notificationPermissionBusy = true;
    this.notificationPrivacyMessage = '';
    try {
      await updatesPreferences.openNotificationSettings(context);
    } catch (_) {
      this.notificationPrivacyMessage = '无法打开系统通知设置';
    } finally {
      await this.readNotificationPermission();
    }
  }

  private loadAppLock(): void {
    this.appLockSupported = appLock.isSupported();
    this.appLockEnabled = appLock.getEnabled();
    this.appLockDelay = appLock.getDelay();
  }

  private async changeAppLock(enabled?: boolean, delay?: number): Promise<void> {
    if (this.appLockSettingBusy) return;
    this.appLockSettingBusy = true;
    this.appLockSettingError = '';
    try {
      if (enabled !== undefined) {
        this.appLockEnabled = enabled;
        if (!await appLock.setEnabled(enabled)) this.appLockSettingError = '认证未完成';
      } else if (delay !== undefined) {
        this.appLockDelay = delay;
        if (!await appLock.setDelay(delay)) this.appLockSettingError = '认证未完成';
      }
    } catch (_) {
      this.appLockSettingError = '无法保存应用锁设置';
    } finally {
      this.loadAppLock();
      this.appLockSettingBusy = false;
    }
  }

  private async setSecureScreenMode(index: number): Promise<void> {
    if (this.secureScreenBusy || (this.secureScreenMode === index && !this.secureScreenError)) return;
    this.secureScreenBusy = true;
    this.secureScreenError = '';
    try {
      await screenPrivacy.setMode(index as SecureScreenMode);
      this.secureScreenMode = index as SecureScreenMode;
    } catch (_) {
      this.secureScreenError = '无法应用隐私界面';
    } finally {
      this.secureScreenBusy = false;
    }
  }

  @Builder
  private aboutRow(title: string, summary: string, onClick: () => void, description: string = '') {
    Row() {
      Column({ space: 4 }) {
        Text(title).fontSize(16).fontColor(this.themeText)
        if (summary) Text(summary).fontSize(12).fontColor(this.themeSubtext).maxLines(10)
          .wordBreak(WordBreak.BREAK_WORD)
      }
      .alignItems(HorizontalAlign.Start).layoutWeight(1)
    }
    .width('100%').padding({ left: 24, right: 24, top: 14, bottom: 14 })
    .accessibilityText(summary ? `${title}，${summary}` : title)
    .accessibilityDescription(description)
    .onClick(onClick)
  }

  @Builder
  private supportLink(title: string, url: string, icon: Resource) {
    Row({ space: 16 }) {
      Image(icon).width(24).height(24).objectFit(ImageFit.Contain).accessibilityLevel('no')
      Text(title).fontSize(16).fontColor(this.themeText).layoutWeight(1)
      Shape() {
        Path().commands('M 14 3 H 21 V 10 H 19 V 6.4 L 10 15.4 L 8.6 14 L 17.6 5 H 14 Z M 5 5 H 11 V 7 H 5 V 19 H 17 V 13 H 19 V 19 Q 19 21 17 21 H 5 Q 3 21 3 19 V 7 Q 3 5 5 5 Z')
          .fill(this.themeSubtext).strokeWidth(0)
      }.viewPort({ x: 0, y: 0, width: '24px', height: '24px' }).width(24).height(24).accessibilityLevel('no')
    }
    .width('100%').constraintSize({ minHeight: 56 })
    .padding(16)
    .backgroundColor(this.themeCardBg).borderRadius(12)
    .accessibilityText(title + '，在浏览器中打开')
    .onClick(() => { this.openAboutLink(url); })
  }

  @Builder
  private licenseDetail() {
    Scroll(this.licenseScroller) {
      Column() {
        if (this.selectedLicense === 'Simple Icons') {
          Text('Copyright (C) Simple Icons Contributors').fontSize(13).fontColor(this.themeText).width('100%')
          if (this.cc0LicenseText) {
            Text(this.cc0LicenseText).fontSize(13).fontColor(this.themeText).lineHeight(20).width('100%').textAlign(TextAlign.Start)
              .wordBreak(WordBreak.BREAK_WORD)
              .margin({ top: 12 })
          } else if (this.aboutNotice) {
            Text(this.aboutNotice).fontSize(13).fontColor(this.themeSubtext)
            Button('重试').onClick(() => this.loadAboutLicenses())
          } else {
            LoadingProgress().width(28).height(28).accessibilityText('正在读取许可证')
          }
        } else if (this.aboutLicenseText) {
          if (this.selectedLicense === 'Material Symbols') {
            Text('Copyright (C) Google LLC').fontSize(13).fontColor(this.themeText).width('100%').margin({ bottom: 12 })
          }
          Text(this.aboutLicenseText).fontSize(13).fontColor(this.themeText).lineHeight(20).width('100%').textAlign(TextAlign.Start)
              .wordBreak(WordBreak.BREAK_WORD)
        } else if (this.aboutNotice) {
          Text(this.aboutNotice).fontSize(13).fontColor(this.themeSubtext)
          Button('重试').onClick(() => this.loadAboutLicenses())
        } else {
          LoadingProgress().width(28).height(28).accessibilityText('正在读取许可证')
        }
      }.width('100%').padding(24)
    }.width('100%').backgroundColor(this.themeBg)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
  }

  @Builder
  private aboutContent() {
    Column() {
      if (this.aboutLicensesOpen) {
        this.aboutRow('Mihon', 'Apache License 2.0', () => {
          this.selectedLicense = 'Mihon';
          if (!hasPageDialog()) this.licenseDetailOpen = true;
          this.loadAboutLicenses();
        })
        this.aboutRow('Material Symbols', 'Apache License 2.0', () => {
          this.selectedLicense = 'Material Symbols';
          if (!hasPageDialog()) this.licenseDetailOpen = true;
          this.loadAboutLicenses();
        })
        this.aboutRow('Simple Icons', 'CC0 1.0 Universal', () => {
          this.selectedLicense = 'Simple Icons';
          if (!hasPageDialog()) this.licenseDetailOpen = true;
          this.loadAboutLicenses();
        })
      } else {
        Image($r('app.media.about_mihon')).width(64).height(64).objectFit(ImageFit.Contain)
          .fillColor(this.themeText)
          .margin({ top: 56, bottom: 56 }).accessibilityLevel('no')
          .onAreaChange(() => {
            if (this.aboutLicensesReturnOffset < 0) return;
            const offset = this.aboutLicensesReturnOffset;
            this.aboutLicensesReturnOffset = -1;
            this.settingsScroller.scrollTo({ xOffset: 0, yOffset: offset });
          })
        Divider().color(this.themeDivider)
        this.aboutRow('版本', this.aboutBuild ? `${this.aboutVersion} · ${this.aboutBuild}` : this.aboutVersion,
          () => { this.copyAboutInformation(); }, '复制调试信息')
        this.aboutRow('版本更新说明', '查看当前版本功能与兼容特性', () => {
          this.showInfoDialog(
            `版本更新说明 (${this.aboutVersion || '0.1.6'})`,
            '• 支持鸿蒙原生双栏平板布局、15 套主题样式及 AMOLED 纯黑模式\n' +
              '• 支持导入 CBZ、单图页 EPUB 漫画及本地图片\n' +
              '• 支持条漫/单页/双页阅读模式、E-Ink 闪烁抑制与阅读进度记录\n' +
              '• 支持 .tachibk 备份创建与恢复、书架 CSV 导出\n' +
              '• 适配规则仓库订阅、本地规则导入及生物识别应用锁与隐私窗口保护'
          );
        })
        this.aboutRow('开源许可证', '', () => { this.openAboutLicenses(); })
        this.aboutRow('隐私声明', '查看本地数据处理与权限使用说明', () => {
          this.showInfoDialog(
            '隐私政策与声明',
            '本应用高度重视您的个人隐私与数据安全：\n\n' +
              '1. 本地存储优先\n' +
              '书架、分类、阅读历史、阅读进度和偏好设置存储在本地设备沙盒中。本应用未接入第三方统计或广告 SDK。若您主动登录并绑定第三方进度记录服务，Honya 会按您的设置将绑定作品的进度发送给该服务。\n\n' +
              '2. 网络与权限使用说明\n' +
              '• 网络访问（INTERNET / GET_NETWORK_INFO）：用于直连规则仓库、在线图源和您主动使用的第三方进度记录服务；若开启书架自动更新，应用回到前台时会按设定间隔检查图源。下载时会检测网络可用性和 Wi-Fi 策略。\n' +
              '• MangaDex CDN 加载报告仅在您另行同意后启用。' + MANGADEX_REPORTING_NOTICE + '\n' +
              '• 后台数据传输（KEEP_BACKGROUND_RUNNING）：仅在下载队列执行章节缓存期间维持任务运行。\n' +
              '• 生物识别（ACCESS_BIOMETRIC）：仅在您开启「应用锁」后由系统完成本地身份认证，应用不接触您的生物特征信息。\n' +
              '• 隐私窗口（PRIVACY_WINDOW）：仅在您开启「隐私界面」后用于保护多任务缩略图与截屏安全。\n' +
              '• 握持手势感知（DETECT_GESTURE）：仅在设备本地响应单手握持方向变化，用于将详情页阅读按钮调整至舒适一侧，不采集或上传传感器原始数据。\n\n' +
              '3. 数据导出与清理\n' +
              '您可随时在「数据与存储」及「高级」设置中导出、备份或彻底清理本地缓存、Cookie、WebView 数据与非书架记录。'
          );
        })
        this.aboutRow('撤回 MangaDex CDN 授权', '停止后续在线页图请求和加载报告', () => {
          sourcePreferences.setMangaDexReporting(false).then(() => {
            this.aboutNotice = '已撤回 MangaDex CDN 授权';
          }).catch(() => { this.aboutNotice = '保存撤回状态失败，请重试'; });
        })
      }
      if (this.aboutNotice) {
        Text(this.aboutNotice).fontSize(13).fontColor(this.themeSubtext)
          .width('100%').padding({ left: 24, right: 24, top: 10, bottom: 16 })
      }
    }
    .width('100%')
    .bindSheet($$this.licenseDetailOpen, this.licenseDetail(), pageSheetOptions({
      height: SheetSize.FIT_CONTENT,
      backgroundColor: this.themeBg,
      onAppear: () => { this.licenseScroller.scrollEdge(Edge.Top); },
      title: {
        title: this.selectedLicense,
        subtitle: this.selectedLicense === 'Simple Icons' ? 'CC0 1.0 Universal' : 'Apache License 2.0'
      }
    }, 'licenseDetails', () => { this.licenseDetailOpen = false; }))
  }

  @Builder
  private settingsContent() {
    Column() {
      Row({ space: this.inMoreSheet ? 8 : 12 }) {
        if (!this.inMoreSheet || this.section || this.searchingSettings) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.arrow_left')).fontSize(this.searchingSettings && !this.section ? 22 : 24)
              .fontColor([this.themeText]).accessibilityLevel('no')
          }
            .backgroundColor(Color.Transparent).accessibilityText('返回')
            .width(this.inMoreSheet ? 44 : 48).height(48)
            .enabled(!this.createBackupOpen || this.exportStage !== 'exporting')
            .onClick(() => { if (!this.closeSection()) this.open = false; })
        }
        if (!this.section && this.searchingSettings) {
          TextInput({ placeholder: '搜索设置', text: this.settingsQuery })
            .onFocus(() => this.searchKeyboard.resize(this.getUIContext()))
            .onBlur(() => this.searchKeyboard.restore())
            .onDisAppear(() => this.searchKeyboard.restore())
            .id('settingsSearchInput').layoutWeight(1).constraintSize({ minHeight: 48 })
            .accessibilityText('搜索设置').enterKeyType(EnterKeyType.Search)
            .fontSize(16).fontColor(this.themeText).placeholderColor(this.themeSubtext)
            .backgroundColor(Color.Transparent).padding(0)
            .transition(searchMotion())
            .onAppear(() => {
              if (this.open && this.searchingSettings && !this.settingsQuery.length) focusControl.requestFocus('settingsSearchInput');
            })
            .onSubmit(() => { this.getUIContext().getFocusController().clearFocus(); })
            .onChange((query: string) => {
              if (query === this.settingsQuery) return;
              this.searchReturnOffset = -1;
              this.animateSettingsResize(() => { this.settingsQuery = query; });
              this.settingsScroller.scrollTo({ xOffset: 0, yOffset: 0 });
            })
          if (this.settingsQuery.length > 0) {
            Button({ type: ButtonType.Circle }) {
              SymbolGlyph($r('sys.symbol.xmark')).fontSize(22).accessibilityLevel('no').fontColor([this.themeSubtext])
            }.width(48).height(48).backgroundColor(Color.Transparent)
              .focusOnTouch(false)
              .accessibilityText('清空搜索').onClick(() => {
                this.searchReturnOffset = -1;
                this.animateSettingsResize(() => { this.settingsQuery = ''; });
                this.settingsScroller.scrollTo({ xOffset: 0, yOffset: 0 });
              })
          }
        } else {
          Text(this.backupSchemaOpen ? '备份文件结构' : this.workerInfoOpen ? '任务信息' : this.debugOpen ? '调试信息' : this.createBackupOpen ? '创建备份' : this.aboutLicensesOpen ? '开源许可证' : (this.section || (this.searchingSettings ? '搜索设置' : '设置')))
            .fontSize(22).fontWeight(FontWeight.Normal).fontColor(this.themeText).layoutWeight(1)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        if (this.workerInfoOpen || this.backupSchemaOpen) {
          Button({ type: ButtonType.Circle }) {
            Image($r('sys.media.ohos_ic_public_copy')).width(24).height(24).fillColor(this.themeSubtext)
          }.width(48).height(48).backgroundColor(Color.Transparent).accessibilityText('复制到剪贴板')
            .enabled(this.backupSchemaOpen || this.scheduleReady || this.workerRunning)
            .onClick(() => {
              if (this.backupSchemaOpen) {
                pasteboard.getSystemPasteboard()
                  .setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.backupSchemaFields))
                  .then(() => {
                    if (!this.backupSchemaOpen) return;
                    this.backupSchemaCopyNotice = '';
                    this.getUIContext().getPromptAction().showToast({ message: '已复制备份文件结构' });
                  })
                  .catch(() => { if (this.backupSchemaOpen) this.backupSchemaCopyNotice = '复制备份文件结构失败'; });
                return;
              }
              const text = `排队中\n${this.queuedWorkerText()}\n\n已结束\n${this.finishedWorkerText()}` +
                `\n\n运行中\n${this.runningWorkerText()}`;
              pasteboard.getSystemPasteboard()
                .setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text))
                .then(() => {
                  if (!this.workerInfoOpen) return;
                  this.workerCopyNotice = '';
                  this.getUIContext().getPromptAction().showToast({ message: '已复制任务信息' });
                })
                .catch(() => { if (this.workerInfoOpen) this.workerCopyNotice = '复制任务信息失败'; });
            })
        } else if (!this.section && !this.searchingSettings) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.magnifyingglass')).fontSize(22).fontColor([this.themeSubtext]).accessibilityLevel('no')
          }.width(48).height(48).backgroundColor(Color.Transparent).accessibilityText('搜索设置')
            .onClick(() => this.openSettingsSearch())
        }
        if (this.inMoreSheet) {
          Button({ type: ButtonType.Circle }) {
            sheetCloseIcon(() => this.themeText, () => this.settingsCardSurface())
          }.width(44).height(44).padding(0).backgroundColor(Color.Transparent).accessibilityText('关闭设置')
            .enabled(!this.createBackupOpen || this.exportStage !== 'exporting')
            .onClick(() => { this.dismissSettings(); })
        }
      }
      .width('100%')
      .height(this.inMoreSheet || this.createBackupOpen || !this.section ? 64 : 56)
      .padding({
        left: this.inMoreSheet ? 16 : 4,
        right: this.inMoreSheet || this.section ? 16 : 4
      })

      if (!this.section && this.searchingSettings) Divider()

      if (this.backupSchemaOpen && this.backupSchemaCopyNotice) {
        Text(this.backupSchemaCopyNotice).fontSize(13).width('100%')
          .padding({ left: 16, right: 16, bottom: 8 })
      }
      if (!this.section && this.searchingSettings && this.settingsQuery.trim().length === 0) {
        Scroll() {
          Column() {}.width('100%').height(this.inMoreSheet ? 96 : '100%')
        }.width('100%').layoutWeight(this.inMoreSheet ? 0 : 1).flexShrink(1).scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          .onClick(() => this.getUIContext().getFocusController().clearFocus())
      } else if (!this.section && this.searchingSettings && this.settingsQuery.trim() && this.searchSettings().length === 0) {
        Scroll() {
          Column({ space: 12 }) {
            EmptyStateFace()
            Text('没有结果').fontSize(14).lineHeight(20).fontColor(this.themeText).opacity(0.78)
              .textAlign(TextAlign.Center)
          }.width('100%').constraintSize({ minHeight: this.inMoreSheet ? 144 : '100%' })
            .justifyContent(FlexAlign.Center).padding({ left: 24, right: 24, top: 8, bottom: 8 })
        }.width('100%').layoutWeight(this.inMoreSheet ? 0 : 1).flexShrink(1)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          .onClick(() => this.getUIContext().getFocusController().clearFocus())
      } else {
      Scroll(this.settingsScroller) {
        Column() {
          if (this.createBackupOpen) {
            Column({ space: 8 }) {
              if (this.exportMessage.length > 0) this.backupExportFeedback()
              Text('书架').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.themePrimary).width('100%')
              Column({ space: 2 }) {
                this.backupOptionRow('漫画条目', this.backupOptLibrary, this.exportStage !== 'exporting',
                  (next: boolean) => { this.backupOptLibrary = next; })
                this.backupOptionRow('章节', this.backupOptChapters, this.exportStage !== 'exporting' && this.backupOptLibrary,
                  (next: boolean) => { this.backupOptChapters = next; }, true)
                this.backupOptionRow('进度记录', this.backupOptTracking, this.exportStage !== 'exporting' && this.backupOptLibrary,
                  (next: boolean) => { this.backupOptTracking = next; }, true)
                this.backupOptionRow('历史', this.backupOptHistory, this.exportStage !== 'exporting' && this.backupOptLibrary,
                  (next: boolean) => { this.backupOptHistory = next; }, true)
                if (this.backupOptLibrary && this.backupOptHistory && !this.backupOptChapters) {
                  Text('关闭章节时，仍会保存阅读历史对应的章节和页码。')
                    .fontSize(13).fontColor(this.themeSubtext).width('100%').padding({ left: 28, bottom: 8 })
                }
                this.backupOptionRow('分类', this.backupOptCategories, this.exportStage !== 'exporting',
                  (next: boolean) => { this.backupOptCategories = next; })
                this.backupOptionRow('未加入书架的已读条目', this.backupOptReadEntries,
                  this.exportStage !== 'exporting' && this.backupOptLibrary,
                  (next: boolean) => { this.backupOptReadEntries = next; }, true)
              }.width('100%').alignItems(HorizontalAlign.Start).padding(12)
                .backgroundColor(this.themeCardBg).borderRadius(20)
              Text('设置').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.themePrimary).width('100%').margin({ top: 8 })
              Column() {
                Text('进度记录服务的登录凭据、扩展仓库地址、应用设置和来源设置不会随备份导出。')
                  .fontSize(14).fontColor(this.themeSubtext)
              }.width('100%').alignItems(HorizontalAlign.Start).padding(16)
                .backgroundColor(this.themeCardBg).borderRadius(20)
            }.width('100%').padding(16).alignItems(HorizontalAlign.Start)
          } else if (this.backupSchemaOpen) {
            Column({ space: 16 }) {
              Text(this.backupSchemaFields)
                .fontFamily('monospace').fontSize(14).fontColor(this.themeText).width('100%')
                .wordBreak(WordBreak.BREAK_WORD)
              Text('鸿蒙备份读取时仅统计应用设置和来源设置条目，导出时省略这两组字段。')
                .fontSize(13).fontColor(this.themeSubtext).width('100%')
            }.width('100%').alignItems(HorizontalAlign.Start).padding(16)
          } else if (this.workerInfoOpen) {
            Scroll() {
              Column({ space: 16 }) {
                this.workerSection('排队中', this.queuedWorkerText())
                this.workerSection('已结束', this.finishedWorkerText())
                this.workerSection('运行中', this.runningWorkerText())
                if (this.workerCopyNotice) Text(this.workerCopyNotice).fontSize(13).fontColor(this.themeSubtext)
              }.alignItems(HorizontalAlign.Start).padding({ left: 16, right: 16 })
            }.width('100%').scrollable(ScrollDirection.Horizontal)
          } else if (this.debugOpen) {
            Column({ space: 16 }) {
              Text('任务信息').fontSize(16).fontColor(this.themeText).width('100%').constraintSize({ minHeight: 56 }).padding({ top: 16, bottom: 16 })
                .textAlign(TextAlign.Start)
                .onClick(() => { this.openWorkerInfo(); })
              Text('备份文件结构').fontSize(16).fontColor(this.themeText).width('100%').constraintSize({ minHeight: 56 }).padding({ top: 16, bottom: 16 })
                .textAlign(TextAlign.Start)
                .onClick(() => { this.backupSchemaCopyNotice = '';
                  this.debugSchemaReturnOffset = this.settingsScroller.currentOffset().yOffset;
                  this.settingsScroller.scrollTo({ xOffset: 0, yOffset: 0 });
                  this.backupSchemaOpen = true; })
              Divider().color(this.themeDivider)
              Text('应用信息').fontSize(14).fontColor(this.themePrimary).width('100%')
              this.debugInfoRow('版本', this.debugText.split('\n')[0])
              this.debugInfoRow('包名', this.debugText.split('\n')[1])
              this.debugInfoRow('WebView 内核', this.debugWebEngine)
              Divider().color(this.themeDivider)
              Text('设备信息').fontSize(14).fontColor(this.themePrimary).width('100%')
              this.debugInfoRow('设备型号', this.debugText.split('\n')[4])
              this.debugInfoRow('系统版本', this.debugText.split('\n')[2])
              this.debugInfoRow('API 版本', this.debugText.split('\n')[3].replace(/^API /, ''))
              Button('复制').backgroundColor(this.themePrimary).fontColor(this.themeOnPrimary).onClick(() => {
                pasteboard.getSystemPasteboard()
                  .setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.debugText))
                  .then(() => { this.advancedNotice = '已复制调试信息'; })
                  .catch(() => { this.advancedNotice = '复制调试信息失败'; });
              })
              if (this.advancedNotice) Text(this.advancedNotice).fontSize(13).fontColor(this.themeSubtext)
            }.width('100%').alignItems(HorizontalAlign.Start).padding(16)
              .onAreaChange(() => {
                if (this.debugSchemaReturnOffset < 0) return;
                const offset = this.debugSchemaReturnOffset;
                this.debugSchemaReturnOffset = -1;
                this.settingsScroller.scrollTo({ xOffset: 0, yOffset: offset });
              })
          } else if (!this.section && this.searchingSettings) {
            ForEach(this.searchSettings(), (entry: SettingsSearchEntry) => {
              Button({ type: ButtonType.Normal }) {
                Column({ space: 4 }) {
                  Text(entry.title).width('100%').fontSize(16).lineHeight(24).fontWeight(FontWeight.Normal)
                    .fontColor(this.themeText).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(entry.group ? `${entry.section} > ${entry.group}` : entry.section)
                    .width('100%').fontSize(12).lineHeight(16).fontColor(this.themeSubtext).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                }.width('100%').alignItems(HorizontalAlign.Start)
              }.width('100%').backgroundColor(Color.Transparent)
                .padding({ left: 24, right: 24, top: 14, bottom: 14 })
                .onAreaChange(() => {
                  if (this.searchReturnOffset < 0 || !this.searchingSettings || this.section) return;
                  const offset = this.searchReturnOffset;
                  this.searchReturnOffset = -1;
                  this.settingsScroller.scrollTo({ xOffset: 0, yOffset: offset });
                })
                .accessibilityGroup(true)
                .accessibilityText(entry.group ? `${entry.title}，${entry.section}，${entry.group}` :
                  `${entry.title}，${entry.section}`)
                .onClick(() => {
                  this.getUIContext().getFocusController().clearFocus();
                  if (this.searchReturnOffset < 0) {
                    this.searchReturnOffset = this.settingsScroller.currentOffset().yOffset;
                  }
                  this.pendingSettingScroll = entry.target ?? entry.title;
                  this.highlightedSetting = '';
                  clearTimeout(this.settingHighlightTimer);
                  this.settingsScroller.scrollTo({ xOffset: 0, yOffset: 0 });
                  this.changeSettingsSection(entry.section);
                  if (entry.section === '数据与存储') this.loadCacheSize();
                  if (entry.section === '书架') this.loadDefaultCategory();
                  if (entry.section === '安全') this.loadAppLock();
                })
            }, (entry: SettingsSearchEntry) => `${entry.section}:${entry.group ?? ""}:${entry.title}`)
          } else if (!this.section) {
            this.settingsSections()
          } else if (this.section === '关于') {
            this.aboutContent()
          } else if (this.section === '外观') {
            Column() {
              Text('主题').fontSize(14).fontColor(this.themePrimary).width('100%').padding({ top: 20, bottom: 4 })
                .backgroundColor(this.highlightedSetting === '外观主题分组' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('外观主题分组', area))
              Column({ space: 10 }) {
                Text('主题模式').fontSize(16).fontColor(this.themeText).width('100%')
                Row({ space: 8 }) {
                  this.appearanceModeButton('跟随系统', 'system')
                  this.appearanceModeButton('浅色', 'light')
                  this.appearanceModeButton('深色', 'dark')
                }.width('100%')
              }.width('100%').padding({ top: 12, bottom: 12 })
                .backgroundColor(this.highlightedSetting === '主题模式' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('主题模式', area))
              Divider().color(this.themeDivider)
              Column({ space: 10 }) {
                Text('主题样式').fontSize(16).fontColor(this.themeText).width('100%')
                Scroll() {
                  Row({ space: 12 }) {
                    ForEach(APP_THEME_OPTIONS, (option: AppThemeOption) => {
                      Column({ space: 6 }) {
                        Column({ space: 6 }) {
                          Row() {
                            Row().width(24).height(8).borderRadius(4)
                              .backgroundColor(this.themeDark ? option.darkContainer : option.lightContainer)
                            Blank()
                            if (this.appearanceTheme.appTheme === option.id) {
                              SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
                                .fontSize(18).fontColor([this.themeDark ? option.darkPrimary : option.lightPrimary])
                            }
                          }.width('100%')
                          Row({ space: 4 }) {
                            Row().layoutWeight(1).height(30).borderRadius(6)
                              .backgroundColor(this.themeDark ? option.darkPrimary : option.lightPrimary)
                            Row().layoutWeight(1).height(30).borderRadius(6)
                              .backgroundColor(this.themeDark ? option.darkContainer : option.lightContainer)
                          }.width('100%')
                          Row().width('100%').height(14).borderRadius(6)
                            .backgroundColor(this.themeDark ? option.darkCard : option.lightCard)
                        }
                        .width(74)
                        .height(86)
                        .padding(8)
                        .borderRadius(12)
                        .backgroundColor(this.themeDark
                          ? (this.appearanceTheme.themeDarkAmoled ? '#000000' : option.darkBg)
                          : option.lightBg)
                        .border({
                          width: this.appearanceTheme.appTheme === option.id ? 2 : 1,
                          color: this.appearanceTheme.appTheme === option.id ? this.themePrimary : this.themeDivider
                        })
                        Text(option.label)
                          .fontSize(11)
                          .fontColor(this.appearanceTheme.appTheme === option.id ? this.themePrimary : this.themeSubtext)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                      }
                      .width(78)
                      .alignItems(HorizontalAlign.Center)
                      .onClick(() => {
                        if (this.appearanceTheme.appTheme === option.id) return;
                        this.updateAppearanceTheme({
                          themeMode: this.appearanceTheme.themeMode,
                          appTheme: option.id,
                          themeDarkAmoled: this.appearanceTheme.themeDarkAmoled,
                          tabletUiMode: this.appearanceTheme.tabletUiMode,
                          imagesInDescription: this.appearanceTheme.imagesInDescription
                        });
                      })
                    }, (option: AppThemeOption): string => `${option.id}-${this.appearanceTheme.appTheme}-${this.themeDark}-${this.appearanceTheme.themeDarkAmoled}`)
                  }
                }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).width('100%')
              }.width('100%').padding({ top: 12, bottom: 12 })
                .backgroundColor(this.highlightedSetting === '主题样式' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('主题样式', area))
              Divider().color(this.themeDivider)
              Row({ space: 16 }) {
                Column({ space: 4 }) {
                  Text('纯黑深色模式').fontSize(16).fontColor(this.themeText)
                  Text('深色模式下使用 #000000 纯黑背景').fontSize(13).fontColor(this.themeSubtext)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)
                .enabled(!this.appearanceThemeBusy)
                .onClick(() => {
                  this.updateAppearanceTheme({
                    themeMode: this.appearanceTheme.themeMode,
                    appTheme: this.appearanceTheme.appTheme,
                    themeDarkAmoled: !this.appearanceTheme.themeDarkAmoled,
                    tabletUiMode: this.appearanceTheme.tabletUiMode,
                    imagesInDescription: this.appearanceTheme.imagesInDescription
                  });
                })
                Toggle({ type: ToggleType.Switch, isOn: this.appearanceTheme.themeDarkAmoled })
                  .enabled(!this.appearanceThemeBusy)
                  .accessibilityText('纯黑深色模式')
                  .onChange((enabled: boolean) => {
                    if (enabled === this.appearanceTheme.themeDarkAmoled) return;
                    this.updateAppearanceTheme({
                      themeMode: this.appearanceTheme.themeMode,
                      appTheme: this.appearanceTheme.appTheme,
                      themeDarkAmoled: enabled,
                      tabletUiMode: this.appearanceTheme.tabletUiMode,
                      imagesInDescription: this.appearanceTheme.imagesInDescription
                    });
                  })
              }.width('100%').padding({ top: 14, bottom: 14 })
                .backgroundColor(this.highlightedSetting === '纯黑深色模式' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('纯黑深色模式', area))
              if (this.appearanceThemeError) Text(this.appearanceThemeError).fontSize(13).fontColor(this.themeError)

              Divider().color(this.themeDivider)
              Text('显示').fontSize(14).fontColor(this.themePrimary).width('100%').padding({ top: 20, bottom: 4 })
                .backgroundColor(this.highlightedSetting === '外观显示分组' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('外观显示分组', area))
              Button({ type: ButtonType.Normal }) {
                Column({ space: 4 }) {
                  Text('平板界面').fontSize(16).fontColor(this.themeText).width('100%')
                  Text(TABLET_UI_MODE_LABELS[Math.max(0, TABLET_UI_MODE_OPTIONS.indexOf(this.appearanceTheme.tabletUiMode))])
                    .fontSize(13).fontColor(this.themeSubtext).width('100%')
                }.alignItems(HorizontalAlign.Start).width('100%')
              }.width('100%').constraintSize({ minHeight: 56 }).padding({ top: 14, bottom: 14 })
                .accessibilityText('平板界面')
                .enabled(!this.appearanceThemeBusy)
                .onClick(() => {
                  const selected = Math.max(0, TABLET_UI_MODE_OPTIONS.indexOf(this.appearanceTheme.tabletUiMode));
                  const options: SelectOption[] = TABLET_UI_MODE_LABELS.map((label: string): SelectOption => ({ value: label }));
                  this.openSettingOptions('平板界面', options, selected, (index: number) => {
                    this.updateAppearanceTheme({
                      themeMode: this.appearanceTheme.themeMode,
                      appTheme: this.appearanceTheme.appTheme,
                      themeDarkAmoled: this.appearanceTheme.themeDarkAmoled,
                      tabletUiMode: TABLET_UI_MODE_OPTIONS[index] ?? 'automatic',
                      imagesInDescription: this.appearanceTheme.imagesInDescription
                    });
                  });
                })
                .backgroundColor(this.highlightedSetting === '平板界面' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('平板界面', area))
              Divider().color(this.themeDivider)
              Button({ type: ButtonType.Normal }) {
                Column({ space: 4 }) {
                  Text('日期格式').fontSize(16).fontColor(this.themeText).width('100%')
                  Text(this.dateFormatOptions()[APP_DATE_FORMATS.indexOf(this.datePreferences.format)].value)
                    .fontSize(13).fontColor(this.themeSubtext).width('100%')
                }.alignItems(HorizontalAlign.Start).width('100%')
              }.width('100%').constraintSize({ minHeight: 56 }).padding({ top: 14, bottom: 14 })
              .accessibilityText('日期格式，' +
                this.dateFormatOptions()[APP_DATE_FORMATS.indexOf(this.datePreferences.format)].value)
              .enabled(!this.datePreferencesBusy)
              .onClick(() => this.openSettingOptions('日期格式', this.dateFormatOptions(),
                APP_DATE_FORMATS.indexOf(this.datePreferences.format),
                (index: number) => { this.setDatePreferences(APP_DATE_FORMATS[index], this.datePreferences.relative); }))
              .backgroundColor(this.highlightedSetting === '日期格式' ? this.settingHighlightColor : Color.Transparent)
              .onAreaChange((_: Area, area: Area) => this.scrollToSetting('日期格式', area))
              Divider().color(this.themeDivider)
              Row({ space: 16 }) {
                Column({ space: 4 }) {
                  Text('相对时间戳').fontSize(16).fontColor(this.themeText)
                  Text(this.relativeTimestampSummary())
                    .fontSize(13).fontColor(this.themeSubtext)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)
                .enabled(!this.datePreferencesBusy)
                .onClick(() => { this.setDatePreferences(this.datePreferences.format, !this.datePreferences.relative); })
                Toggle({ type: ToggleType.Switch, isOn: this.datePreferences.relative })
                  .enabled(!this.datePreferencesBusy).accessibilityText('相对时间戳')
                  .onChange((enabled: boolean) => { this.setDatePreferences(this.datePreferences.format, enabled); })
              }.width('100%').padding({ top: 14, bottom: 14 })
                .backgroundColor(this.highlightedSetting === '相对时间戳' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('相对时间戳', area))
              if (this.datePreferencesError) Text(this.datePreferencesError).fontSize(13).fontColor(this.themeError)
              Divider().color(this.themeDivider)
              Column({ space: 4 }) {
                Text('时间格式').fontSize(16).fontColor(this.themeText).width('100%')
                Text(this.systemTimeFormatLabel()).fontSize(13).fontColor(this.themeSubtext).width('100%')
              }.alignItems(HorizontalAlign.Start).width('100%').constraintSize({ minHeight: 56 })
                .padding({ top: 14, bottom: 14 })
                .backgroundColor(this.highlightedSetting === '时间格式' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('时间格式', area))
              Divider().color(this.themeDivider)
              Row({ space: 16 }) {
                Column({ space: 4 }) {
                  Text('简介显示图片').fontSize(16).fontColor(this.themeText)
                  Text('在详情页展开作品简介时渲染其中的图片').fontSize(13).fontColor(this.themeSubtext)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)
                .enabled(!this.appearanceThemeBusy)
                .onClick(() => {
                  this.updateAppearanceTheme({
                    themeMode: this.appearanceTheme.themeMode,
                    appTheme: this.appearanceTheme.appTheme,
                    themeDarkAmoled: this.appearanceTheme.themeDarkAmoled,
                    tabletUiMode: this.appearanceTheme.tabletUiMode,
                    imagesInDescription: !this.appearanceTheme.imagesInDescription
                  });
                })
                Toggle({ type: ToggleType.Switch, isOn: this.appearanceTheme.imagesInDescription })
                  .enabled(!this.appearanceThemeBusy).accessibilityText('简介显示图片')
                  .onChange((enabled: boolean) => {
                    if (enabled === this.appearanceTheme.imagesInDescription) return;
                    this.updateAppearanceTheme({
                      themeMode: this.appearanceTheme.themeMode,
                      appTheme: this.appearanceTheme.appTheme,
                      themeDarkAmoled: this.appearanceTheme.themeDarkAmoled,
                      tabletUiMode: this.appearanceTheme.tabletUiMode,
                      imagesInDescription: enabled
                    });
                  })
              }.width('100%').padding({ top: 14, bottom: 14 })
                .backgroundColor(this.highlightedSetting === '简介显示图片' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('简介显示图片', area))
            }
            .width('100%')
            .padding({ left: 16, right: 16 })
          } else if (this.section === '安全') {
            Column() {
              Text('安全').fontSize(14).fontColor(this.themePrimary).width('100%').padding({ top: 20, bottom: 4 })
                .backgroundColor(this.highlightedSetting === '安全' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('安全', area))
              if (this.appLockSupported) {
                Row({ space: 16 }) {
                  Text('应用锁').fontSize(16).fontColor(this.themeText).layoutWeight(1)
                    .enabled(!this.appLockSettingBusy)
                    .onClick(() => this.changeAppLock(!appLock.getEnabled()))
                  Toggle({ type: ToggleType.Switch, isOn: this.appLockEnabled })
                    .accessibilityText('应用锁')
                    .enabled(!this.appLockSettingBusy)
                    .onChange((enabled: boolean) => {
                      if (enabled !== appLock.getEnabled()) this.changeAppLock(enabled);
                    })
                }.width('100%').padding({ top: 16, bottom: 16 })
                    .backgroundColor(this.highlightedSetting === '应用锁' ? this.settingHighlightColor : Color.Transparent)
                    .onAreaChange((_: Area, area: Area) => this.scrollToSetting('应用锁', area))
                if (this.appLockEnabled) {
                  Column({ space: 4 }) {
                    Text('切后台时锁定').fontSize(16).fontColor(this.themeText)
                    Text(APP_LOCK_DELAY_LABELS[APP_LOCK_DELAYS.indexOf(this.appLockDelay)])
                      .fontSize(12).fontColor(this.themeSubtext).opacity(0.78)
                  }.alignItems(HorizontalAlign.Start).width('100%').padding({ top: 16, bottom: 16 })
                    .enabled(!this.appLockSettingBusy)
                    .onClick(() => this.openSettingOptions('切后台时锁定',
                      APP_LOCK_DELAY_LABELS.map((value: string): SelectOption => ({ value })),
                      APP_LOCK_DELAYS.indexOf(this.appLockDelay), (index: number) => {
                        if (APP_LOCK_DELAYS[index] !== appLock.getDelay()) this.changeAppLock(undefined, APP_LOCK_DELAYS[index]);
                      }))
                    .backgroundColor(this.highlightedSetting === '切后台时锁定' ? this.settingHighlightColor : Color.Transparent)
                    .onAreaChange((_: Area, area: Area) => this.scrollToSetting('切后台时锁定', area))
                  }
                if (this.appLockSettingError) Text(this.appLockSettingError).fontSize(13).fontColor(this.themeError)
              }
              Row({ space: 16 }) {
                Column({ space: 4 }) {
                  Text('隐藏通知内容').fontSize(16).fontColor(this.themeText)
                  Text(NOTIFICATION_PRIVACY_SUMMARY).fontSize(12).fontColor(this.themeSubtext).opacity(0.78)
                }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                  .enabled(!this.notificationPrivacyBusy)
                  .onClick(() => { this.setHideNotificationContent(!this.hideNotificationContent); })
                Toggle({ type: ToggleType.Switch, isOn: this.hideNotificationContent })
                  .enabled(!this.notificationPrivacyBusy).accessibilityText('隐藏通知内容')
                  .onChange((hidden: boolean) => { this.setHideNotificationContent(hidden); })
              }.width('100%').padding({ top: 16, bottom: 16 })
                .backgroundColor(this.highlightedSetting === '隐藏通知内容' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('隐藏通知内容', area))
              Row({ space: 8 }) {
                Text(this.notificationPermissionBusy ? '正在读取系统通知状态…' :
                  this.notificationPermissionEnabled ? '系统通知已启用' : '系统通知未启用')
                  .fontSize(13).fontColor(this.themeSubtext).layoutWeight(1)
                Button('系统通知设置').fontSize(12).enabled(!this.notificationPermissionBusy)
                  .onClick(() => { this.openSystemNotificationSettings(); })
              }.width('100%').padding({ top: 10, bottom: 10 })
              if (this.notificationPrivacyMessage) Text(this.notificationPrivacyMessage).fontSize(13).fontColor(this.themeError)
              Column({ space: 4 }) {
                Text('隐私界面').fontSize(16).fontColor(this.themeText)
                Text(SECURE_SCREEN_LABELS[this.secureScreenMode]).fontSize(12).fontColor(this.themeSubtext).opacity(0.78)
              }.alignItems(HorizontalAlign.Start).width('100%').padding({ top: 16, bottom: 16 })
              .backgroundColor(this.highlightedSetting === '隐私界面' ? this.settingHighlightColor : Color.Transparent)
              .enabled(!this.secureScreenBusy)
              .onClick(() => this.openSettingOptions('隐私界面',
                SECURE_SCREEN_LABELS.map((value: string): SelectOption => ({ value })),
                this.secureScreenMode, (index: number) => { this.setSecureScreenMode(index); }))
              .onAreaChange((_: Area, area: Area) => this.scrollToSetting('隐私界面', area))
              Column({ space: 16 }) {
                Image($r('app.media.settings_info')).width(24).height(24).fillColor(this.themeSubtext)
                  .accessibilityLevel('no')
                Text(SECURE_SCREEN_SUMMARY).fontSize(12).fontColor(this.themeSubtext).opacity(0.78)
              }.alignItems(HorizontalAlign.Start).width('100%').padding({ top: 16, bottom: 16 })
                .opacity(0.78)
              if (this.secureScreenError) Text(this.secureScreenError).fontSize(13).fontColor(this.themeError)
            }
            .width('100%')
            .padding({ left: 16, right: 16 })
          } else if (this.section === '浏览') {
            Column() {
              Text('图源').fontSize(14).fontColor(this.themePrimary).width('100%').padding({ top: 20, bottom: 4 })
                .backgroundColor(this.highlightedSetting === '图源' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('图源', area))
              Row({ space: 16 }) {
                Text('隐藏已添加到书架的作品').fontSize(16).fontColor(this.themeText).layoutWeight(1).wordBreak(WordBreak.BREAK_WORD)
                  .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
                  .enabled(!this.hideInLibraryBusy && this.browseSettingsError !== '无法读取浏览设置')
                  .onClick(() => { this.setHideInLibrary(!this.hideInLibrary); })
                if (this.browseSettingsError === '无法读取浏览设置') {
                  Button('重试').onClick(() => { this.loadHideInLibrary(); })
                } else {
                  Toggle({ type: ToggleType.Switch, isOn: this.hideInLibrary })
                    .enabled(!this.hideInLibraryBusy).accessibilityText('隐藏已添加到书架的作品')
                    .onChange((enabled: boolean) => { this.setHideInLibrary(enabled); })
                }
              }.width('100%').padding({ top: 16, bottom: 16 })
                .backgroundColor(this.highlightedSetting === '隐藏已添加到书架的作品' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('隐藏已添加到书架的作品', area))
              if (this.browseSettingsError) Text(this.browseSettingsError).fontSize(13).fontColor(this.themeError)
              Button({ type: ButtonType.Normal }) {
                Column({ space: 4 }) {
                  Text('图源规则仓库').fontSize(16).fontColor(this.themeText).width('100%')
                  Text(`${this.repoCount > 0 ? `${this.repoCount} 个已订阅仓库 · ` : ''}${EXTENSION_STORES_SUMMARY}`)
                    .fontSize(12).fontColor(this.themeSubtext).width('100%')
                }.alignItems(HorizontalAlign.Start).width('100%')
              }.width('100%').constraintSize({ minHeight: 56 }).padding({ top: 16, bottom: 16 })
                .accessibilityText('图源规则仓库，' + EXTENSION_STORES_SUMMARY)
                .backgroundColor(this.highlightedSetting === '图源规则仓库' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('图源规则仓库', area))
                .onClick(() => {
                  this.animateSettingsResize(() => { this.repositoriesOpen = true; });
                })
            }.width('100%').padding({ left: 16, right: 16 })
          } else if (this.section === '进度记录') {
            Column() {
              Row({ space: 16 }) {
                Column({ space: 4 }) {
                  Text('阅读后自动同步进度').fontSize(16).fontColor(this.themeText)
                  Text('阅读章节后自动同步进度到已绑定的服务').fontSize(12).fontColor(this.themeSubtext)
                }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                  .onClick(() => {
                    this.autoUpdateTrack = !this.autoUpdateTrack;
                    updatesPreferences.setCustomPreference('autoUpdateTrack', this.autoUpdateTrack);
                  })
                Toggle({ type: ToggleType.Switch, isOn: this.autoUpdateTrack })
                  .accessibilityText('阅读后自动同步进度')
                  .onChange((enabled: boolean) => {
                    this.autoUpdateTrack = enabled;
                    updatesPreferences.setCustomPreference('autoUpdateTrack', enabled);
                  })
              }.width('100%').padding({ left: 16, right: 16, top: 16, bottom: 16 })
                .backgroundColor(this.highlightedSetting === '阅读后自动同步进度' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('阅读后自动同步进度', area))
              Button({ type: ButtonType.Normal }) {
                Column({ space: 4 }) {
                  Text('标记已读时同步进度').fontSize(16).fontColor(this.themeText).width('100%')
                  Text(this.autoUpdateTrackOnMarkRead).fontSize(12).fontColor(this.themeSubtext).width('100%')
                }.alignItems(HorizontalAlign.Start).width('100%')
              }.width('100%').constraintSize({ minHeight: 56 }).padding({ left: 16, right: 16, top: 14, bottom: 14 })
                .backgroundColor(this.highlightedSetting === '标记已读时同步进度' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('标记已读时同步进度', area))
                .onClick(() => {
                  this.showSimpleChoiceDialog('标记已读时同步进度', ['总是更新', '仅在读完最新章时', '每次询问', '从不'], this.autoUpdateTrackOnMarkRead, (chosen: string) => {
                    this.autoUpdateTrackOnMarkRead = chosen;
                    updatesPreferences.setCustomPreference('autoUpdateTrackOnMarkRead', chosen);
                  });
                })
              Divider().color(this.themeDivider)
              Text('进度记录服务').fontSize(14).fontColor(this.themePrimary).width('100%')
                .padding({ left: 16, right: 16, top: 20, bottom: 4 })
              Button({ type: ButtonType.Normal }) {
                Row({ space: 16 }) {
                  Image($r('app.media.brand_mangaupdates')).width(40).height(40).borderRadius(8)
                    .accessibilityLevel('no')
                  Column() {
                    Text('MangaUpdates').fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.themeText)
                      .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(this.trackerBusy ? '请稍候…' : this.trackerReadFailed ? '无法读取进度记录服务的登录状态，点击重试' : (this.trackerAccount || '点击配置账号登录'))
                      .fontSize(13).fontColor(this.themeSubtext)
                      .maxLines(this.trackerReadFailed ? 2 : 1).textOverflow({ overflow: TextOverflow.Ellipsis })
                  }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                  if (this.trackerAccount && !this.trackerBusy && !this.trackerReadFailed) {
                    SymbolGlyph($r('sys.symbol.checkmark')).fontSize(32).fontColor(['#4CAF50']).width(40).height(40)
                      .accessibilityLevel('no')
                  }
                }.width('100%')
              }.width('100%').constraintSize({ minHeight: 56 }).padding({ left: 16, right: 16, top: 8, bottom: 8 }).backgroundColor(Color.Transparent)
                .accessibilityGroup(true)
                .accessibilityDescription(this.trackerAccount && !this.trackerBusy && !this.trackerReadFailed ? '已登录' : '')
                .enabled(!this.trackerBusy)
                .onClick(() => {
                  if (this.trackerReadFailed) {
                    this.loadTrackerAccount();
                    return;
                  }
                  this.trackerUserFocused = false;
                  this.trackerPasswordFocused = false;
                  this.trackerMessage = '';
                  openPageDialog(this.getUIContext(), {
                    backgroundColor: Color.Transparent, backgroundBlurStyle: BlurStyle.NONE,
                    shadow: { radius: 0, offsetX: 0, offsetY: 0, color: Color.Transparent }, cornerRadius: 0,
                    builder: () => { this.trackerLoginDialog(); },
                    onDidDisappear: () => {
                      this.settingOptionsDialogId = -1;
                      this.trackerPassword = '';
                    }
                  }).then((id: number) => { this.settingOptionsDialogId = id; })
                    .catch(() => { this.trackerMessage = '无法打开进度记录设置'; });
                })
              if (this.trackerMessage && this.settingOptionsDialogId < 0) {
                Text(this.trackerMessage).fontSize(13).fontColor(this.themeError).padding(16)
              }
              Column({ space: 12 }) {
                Image($r('app.media.settings_info')).width(24).height(24).fillColor(this.themeSubtext)
                  .accessibilityLevel('no')
                Text('阅读进度由应用单向同步到已绑定的服务。')
                  .fontSize(12).fontColor(this.themeSubtext).opacity(0.78).width('100%')
              }.alignItems(HorizontalAlign.Start).width('100%').padding({ left: 16, right: 16, top: 16, bottom: 16 })
            }.width('100%')
          } else if (this.section === '阅读器') {
            Column() {
              Button({ type: ButtonType.Normal }) {
                Column({ space: 4 }) {
                  Text('默认阅读模式').fontSize(16).fontColor(this.themeText).width('100%')
                  Text(readerModeLabel(this.settings.mode, this.settings.rtl)).fontSize(13).fontColor(this.themeSubtext).width('100%')
                }.alignItems(HorizontalAlign.Start).width('100%')
              }.width('100%').constraintSize({ minHeight: 56 }).padding({ top: 14, bottom: 14 })
              .accessibilityText('默认阅读模式，' + readerModeLabel(this.settings.mode, this.settings.rtl))
              .onClick(() => this.openSettingOptions('默认阅读模式',
                READER_MODE_CHOICES.map((choice: ReaderModeChoice): SelectOption => ({ value: choice.label })),
                READER_MODE_CHOICES.findIndex((choice: ReaderModeChoice): boolean =>
                  choice.label === readerModeLabel(this.settings.mode, this.settings.rtl)),
                (index: number) => {
                  const choice = READER_MODE_CHOICES[index];
                  this.save({ mode: choice.mode, rtl: choice.mode === '双页' ? this.settings.rtl : choice.rtl,
                    autoHideControls: this.settings.autoHideControls });
                }))
              .backgroundColor(this.highlightedSetting === '默认阅读模式' ? this.settingHighlightColor : Color.Transparent)
              .onAreaChange((_: Area, area: Area) => this.scrollToSetting('默认阅读模式', area))
              Divider().color(this.themeDivider)
              Button({ type: ButtonType.Normal }) {
                Column({ space: 4 }) {
                  Text('双击缩放动画速度').fontSize(16).fontColor(this.themeText).width('100%')
                  Text(this.doubleTapAnimSpeed).fontSize(13).fontColor(this.themeSubtext).width('100%')
                }.alignItems(HorizontalAlign.Start).width('100%')
              }.width('100%').constraintSize({ minHeight: 56 }).padding({ top: 14, bottom: 14 })
                .backgroundColor(this.highlightedSetting === '双击缩放动画速度' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('双击缩放动画速度', area))
                .onClick(() => {
                  this.showSimpleChoiceDialog('双击缩放动画速度', ['无动画', '正常', '快'], this.doubleTapAnimSpeed, (chosen: string) => {
                    this.doubleTapAnimSpeed = chosen;
                    updatesPreferences.setCustomPreference('doubleTapAnimSpeed', chosen);
                  });
                })
              Divider().color(this.themeDivider)
              Row() {
                Column({ space: 4 }) {
                  Text('阅读模式提示').fontSize(16).fontColor(this.themeText)
                  Text('开始阅读时，短暂显示当前阅读模式').fontSize(13).fontColor(this.themeSubtext)
                }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                  .enabled(!this.readingModeBusy)
                  .onClick(() => { this.setShowReadingMode(!this.showReadingMode); })
                Toggle({ type: ToggleType.Switch, isOn: this.showReadingMode })
                  .accessibilityText('阅读模式提示')
                  .enabled(!this.readingModeBusy)
                  .onChange((enabled: boolean) => { this.setShowReadingMode(enabled); })
              }
              .width('100%')
              .padding({ top: 14, bottom: 14 })
                .backgroundColor(this.highlightedSetting === '阅读模式提示' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('阅读模式提示', area))
              if (this.readingModeError.length > 0) {
                Text(this.readingModeError).fontSize(13).fontColor(this.themeError)
              }
              Divider().color(this.themeDivider)
              Row({ space: 16 }) {
                Column({ space: 4 }) {
                  Text('显示点击区域提示').fontSize(16).fontColor(this.themeText)
                  Text('打开阅读器时短暂显示翻页与菜单点击区域引导').fontSize(13).fontColor(this.themeSubtext)
                }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                  .onClick(() => {
                    this.showNavigationOverlayOnStart = !this.showNavigationOverlayOnStart;
                    updatesPreferences.setCustomPreference('showNavigationOverlayOnStart', this.showNavigationOverlayOnStart);
                  })
                Toggle({ type: ToggleType.Switch, isOn: this.showNavigationOverlayOnStart })
                  .accessibilityText('显示点击区域提示')
                  .onChange((enabled: boolean) => {
                    this.showNavigationOverlayOnStart = enabled;
                    updatesPreferences.setCustomPreference('showNavigationOverlayOnStart', enabled);
                  })
              }.width('100%').padding({ top: 14, bottom: 14 })
                .backgroundColor(this.highlightedSetting === '显示点击区域提示' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('显示点击区域提示', area))
              Divider().color(this.themeDivider)
              Row({ space: 16 }) {
                Text('翻页动画').fontSize(16).fontColor(this.themeText).layoutWeight(1)
                  .enabled(this.pageTransitionsReady && !this.pageTransitionsBusy)
                  .onClick(() => { this.changePageTransitions(!this.pageTransitions); })
                Toggle({ type: ToggleType.Switch, isOn: this.pageTransitions })
                  .accessibilityText('翻页动画')
                  .enabled(this.pageTransitionsReady && !this.pageTransitionsBusy)
                  .onChange((enabled: boolean) => { this.changePageTransitions(enabled); })
              }.width('100%').padding({ top: 14, bottom: 14 })
                .backgroundColor(this.highlightedSetting === '翻页动画' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('翻页动画', area))
              if (this.pageTransitionsError) {
                Row({ space: 12 }) {
                  Text(this.pageTransitionsError).fontSize(13).fontColor(this.themeError).layoutWeight(1)
                  if (!this.pageTransitionsReady) {
                    Button('重试').onClick(() => { this.loadPageTransitions(); })
                  }
                }.width('100%')
              }
              Divider().color(this.themeDivider)
              if (this.settings.mode === '双页') {
                Row() {
                  Text('从右向左阅读').fontSize(16).fontColor(this.themeText).layoutWeight(1)
                  Toggle({ type: ToggleType.Switch, isOn: this.settings.rtl })
                    .onChange((value: boolean) => this.save({ mode: '双页', rtl: value,
                      autoHideControls: this.settings.autoHideControls }))
                }
                .width('100%')
                .padding({ top: 14, bottom: 14 })
                Divider().color(this.themeDivider)
              }
              Row() {
                Text('自动隐藏控制栏').fontSize(16).fontColor(this.themeText).layoutWeight(1)
                Toggle({ type: ToggleType.Switch, isOn: this.settings.autoHideControls }).onChange((value: boolean) => this.save({ mode: this.settings.mode, rtl: this.settings.rtl, autoHideControls: value }))
              }
              .width('100%')
              .padding({ top: 14, bottom: 14 })
              Divider().color(this.themeDivider)
              Row() {
                Column({ space: 4 }) {
                  Text('仅在 Wi-Fi 或有线网络下预加载').fontSize(16).fontColor(this.themeText)
                  Text('节省移动数据流量，只加载当前阅读页附近的页面').fontSize(13).fontColor(this.themeSubtext)
                }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                  .enabled(!this.wifiOnlyPreloadBusy)
                  .onClick(() => { this.setWifiOnlyPreload(!this.wifiOnlyPreload); })
                Toggle({ type: ToggleType.Switch, isOn: this.wifiOnlyPreload })
                  .accessibilityText('仅在 Wi-Fi 或有线网络下预加载')
                  .enabled(!this.wifiOnlyPreloadBusy)
                  .onChange((enabled: boolean) => { this.setWifiOnlyPreload(enabled); })
              }.width('100%').padding({ top: 14, bottom: 14 })
                .backgroundColor(this.highlightedSetting === '仅在 Wi-Fi 或有线网络下预加载' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('仅在 Wi-Fi 或有线网络下预加载', area))
              if (this.wifiOnlyPreloadError) Text(this.wifiOnlyPreloadError).fontSize(13).fontColor(this.themeError)
              Text('显示')
                .fontSize(14)
                .fontColor(this.themePrimary)
                .width('100%')
                .padding({ top: 20, bottom: 4 })
                .backgroundColor(this.highlightedSetting === '阅读器显示分组' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('阅读器显示分组', area))
              Divider().color(this.themeDivider)
              Button({ type: ButtonType.Normal }) {
                Column({ space: 4 }) {
                  Text('默认屏幕方向').fontSize(16).fontColor(this.themeText).width('100%')
                  Text(READER_ORIENTATION_LABELS[this.readerOrientation / 8]).fontSize(12).fontColor(this.themeSubtext).opacity(0.78).width('100%')
                }.alignItems(HorizontalAlign.Start).width('100%')
              }.width('100%').constraintSize({ minHeight: 56 }).padding({ top: 14, bottom: 14 })
              .accessibilityText('默认屏幕方向，' + READER_ORIENTATION_LABELS[this.readerOrientation / 8])
              .onClick(() => this.openSettingOptions('默认屏幕方向',
                READER_ORIENTATION_LABELS.slice(1).map((value: string): SelectOption => ({ value })),
                this.readerOrientation / 8 - 1,
                (index: number) => {
                  const context = this.getUIContext().getHostContext();
                  if (!context) return;
                  const value = (index + 1) * 8;
                  saveReaderOrientation(context, value).then(() => {
                    this.readerOrientation = value;
                  }).catch(() => { this.readerThemeError = '无法保存默认屏幕方向'; });
                }))
              .backgroundColor(this.highlightedSetting === '默认屏幕方向' ? this.settingHighlightColor : Color.Transparent)
              .onAreaChange((_: Area, area: Area) => this.scrollToSetting('默认屏幕方向', area))
              Divider().color(this.themeDivider)
              Button({ type: ButtonType.Normal }) {
                Column({ space: 4 }) {
                  Text('背景颜色').fontSize(16).fontColor(this.themeText).width('100%')
                  Text(this.readerThemeLabel(this.readerTheme)).fontSize(12).fontColor(this.themeSubtext).opacity(0.78).width('100%')
                }.alignItems(HorizontalAlign.Start).width('100%')
              }.width('100%').constraintSize({ minHeight: 56 }).padding({ top: 14, bottom: 14 })
              .accessibilityText('背景颜色，' + this.readerThemeLabel(this.readerTheme))
              .enabled(!this.readerThemeBusy)
              .onClick(() => this.openSettingOptions('背景颜色',
                [{ value: '黑色' }, { value: '灰色' }, { value: '白色' }, { value: '自动' }],
                [1, 2, 0, 3].indexOf(this.readerTheme), (index: number) => { this.setReaderTheme([1, 2, 0, 3][index]); }))
              .backgroundColor(this.highlightedSetting === '背景颜色' ? this.settingHighlightColor : Color.Transparent)
              .onAreaChange((_: Area, area: Area) => this.scrollToSetting('背景颜色', area))
              if (this.readerThemeError.length > 0) {
                Text(this.readerThemeError).fontSize(13).fontColor(this.themeError)
              }
              Divider().color(this.themeDivider)
              Row() {
                Text('全屏').fontSize(16).fontColor(this.themeText).layoutWeight(1)
                  .enabled(!this.fullscreenBusy)
                  .onClick(() => this.setReaderFullscreen(!this.readerFullscreen))
                Toggle({ type: ToggleType.Switch, isOn: this.readerFullscreen })
                  .accessibilityText('全屏')
                  .enabled(!this.fullscreenBusy)
                  .onChange((enabled: boolean) => this.setReaderFullscreen(enabled))
              }.width('100%').padding({ top: 14, bottom: 14 })
                .backgroundColor(this.highlightedSetting === '全屏' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('全屏', area))
              if (this.fullscreenError.length > 0) {
                Text(this.fullscreenError).fontSize(13).fontColor(this.themeError)
              }
              Divider().color(this.themeDivider)
              if (this.hasCutout && this.readerFullscreen) {
                Row() {
                  Text('使用刘海区域').fontSize(16).fontColor(this.themeText).layoutWeight(1)
                    .enabled(!this.cutoutBusy)
                    .onClick(() => this.setDrawUnderCutout(!this.drawUnderCutout))
                  Toggle({ type: ToggleType.Switch, isOn: this.drawUnderCutout })
                    .accessibilityText('使用刘海区域')
                    .enabled(!this.cutoutBusy)
                    .onChange((enabled: boolean) => this.setDrawUnderCutout(enabled))
                }.width('100%').padding({ top: 14, bottom: 14 })
                  .backgroundColor(this.highlightedSetting === '使用刘海区域' ? this.settingHighlightColor : Color.Transparent)
                  .onAreaChange((_: Area, area: Area) => this.scrollToSetting('使用刘海区域', area))
                if (this.cutoutError.length > 0) {
                  Text(this.cutoutError).fontSize(13).fontColor(this.themeError)
                }
                Divider().color(this.themeDivider)
              }
              Row() {
                Text('保持屏幕常亮').fontSize(16).fontColor(this.themeText).layoutWeight(1)
                  .enabled(!this.keepScreenBusy)
                  .onClick(() => { this.setKeepScreenOn(!this.keepScreenOn); })
                Toggle({ type: ToggleType.Switch, isOn: this.keepScreenOn })
                  .accessibilityText('保持屏幕常亮')
                  .enabled(!this.keepScreenBusy)
                  .onChange((enabled: boolean) => { this.setKeepScreenOn(enabled); })
              }
              .width('100%')
              .padding({ top: 14, bottom: 14 })
                .backgroundColor(this.highlightedSetting === '保持屏幕常亮' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('保持屏幕常亮', area))
              if (this.keepScreenError.length > 0) {
                Text(this.keepScreenError).fontSize(13).fontColor(this.themeError)
              }
              Divider().color(this.themeDivider)
              Row() {
                Text('显示页码').fontSize(16).fontColor(this.themeText).layoutWeight(1)
                  .enabled(!this.pageNumberBusy)
                  .onClick(() => { this.setPageNumber(!this.showPageNumber); })
                Toggle({ type: ToggleType.Switch, isOn: this.showPageNumber })
                  .accessibilityText('显示页码')
                  .enabled(!this.pageNumberBusy)
                  .onChange((visible: boolean) => { this.setPageNumber(visible); })
              }
              .width('100%')
              .padding({ top: 14, bottom: 14 })
                .backgroundColor(this.highlightedSetting === '显示页码' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('显示页码', area))
              if (this.pageNumberError.length > 0) {
                Text(this.pageNumberError).fontSize(13).fontColor(this.themeError)
              }
              ReaderFlashOptions({ inSettings: true, highlightedSetting: this.highlightedSetting,
                highlightColor: this.settingHighlightColor,
                onOpenOptions: (title: string, options: SelectOption[], selected: number, onSelect: (index: number) => void) =>
                  this.openSettingOptions(title, options, selected, onSelect),
                onSettingArea: (title: string, area: Area, offset: number) => this.scrollToSetting(title, area, offset),
                onSettingsChange: (settings: ReaderFlashSettings) => { this.searchFlashEnabled = settings.enabled; } })
              Text('阅读').fontSize(14).fontColor(this.themePrimary)
                .width('100%').padding({ top: 20, bottom: 4 })
                .backgroundColor(this.highlightedSetting === '阅读器阅读分组' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('阅读器阅读分组', area))
              Row({ space: 16 }) {
                Text('跳过已读章节').fontSize(16).fontColor(this.themeText).layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
                  .enabled(!this.readerChapterSkipBusy)
                  .onClick(() => { this.setReaderChapterSkip('read', !this.readerChapterSkips.read); })
                Toggle({ type: ToggleType.Switch, isOn: this.readerChapterSkips.read })
                  .accessibilityText('跳过已读章节').enabled(!this.readerChapterSkipBusy)
                  .onChange((enabled: boolean) => { this.setReaderChapterSkip('read', enabled); })
              }.width('100%').padding({ top: 16, bottom: 16 })
                .backgroundColor(this.highlightedSetting === '跳过已读章节' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('跳过已读章节', area))
              Row({ space: 16 }) {
                Text('跳过筛选掉的章节').fontSize(16).fontColor(this.themeText).layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
                  .enabled(!this.readerChapterSkipBusy)
                  .onClick(() => { this.setReaderChapterSkip('filtered', !this.readerChapterSkips.filtered); })
                Toggle({ type: ToggleType.Switch, isOn: this.readerChapterSkips.filtered })
                  .accessibilityText('跳过筛选掉的章节').enabled(!this.readerChapterSkipBusy)
                  .onChange((enabled: boolean) => { this.setReaderChapterSkip('filtered', enabled); })
              }.width('100%').padding({ top: 16, bottom: 16 })
                .backgroundColor(this.highlightedSetting === '跳过筛选掉的章节' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('跳过筛选掉的章节', area))
              Row({ space: 16 }) {
                Text('跳过重复章节').fontSize(16).fontColor(this.themeText).layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
                  .enabled(!this.readerChapterSkipBusy)
                  .onClick(() => { this.setReaderChapterSkip('duplicates', !this.readerChapterSkips.duplicates); })
                Toggle({ type: ToggleType.Switch, isOn: this.readerChapterSkips.duplicates })
                  .accessibilityText('跳过重复章节').enabled(!this.readerChapterSkipBusy)
                  .onChange((enabled: boolean) => { this.setReaderChapterSkip('duplicates', enabled); })
              }.width('100%').padding({ top: 16, bottom: 16 })
                .backgroundColor(this.highlightedSetting === '跳过重复章节' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('跳过重复章节', area))
              if (this.readerChapterSkipError) Text(this.readerChapterSkipError).fontSize(13).fontColor(this.themeError)
              Row({ space: 16 }) {
                Text('始终显示章节过渡').fontSize(16).fontColor(this.themeText).layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
                  .enabled(!this.chapterTransitionBusy)
                  .onClick(() => { this.setChapterTransition(!this.alwaysShowTransition); })
                Toggle({ type: ToggleType.Switch, isOn: this.alwaysShowTransition })
                  .accessibilityText('始终显示章节过渡').enabled(!this.chapterTransitionBusy)
                  .onChange((enabled: boolean) => { this.setChapterTransition(enabled); })
              }.width('100%').padding({ top: 16, bottom: 16 })
                .backgroundColor(this.highlightedSetting === '始终显示章节过渡' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('始终显示章节过渡', area))
              if (this.chapterTransitionError) Text(this.chapterTransitionError).fontSize(13).fontColor(this.themeError)
              Text('单页式').fontSize(14).fontColor(this.themePrimary)
                .width('100%').padding({ top: 20, bottom: 4 })
                .backgroundColor(this.highlightedSetting === '阅读器单页式分组' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('阅读器单页式分组', area))
              Button({ type: ButtonType.Normal }) {
                Column({ space: 4 }) {
                  Text('图像缩放类型').fontSize(16).fontColor(this.themeText).width('100%')
                  Text(this.imageScaleType).fontSize(13).fontColor(this.themeSubtext).width('100%')
                }.alignItems(HorizontalAlign.Start).width('100%')
              }.width('100%').constraintSize({ minHeight: 56 }).padding({ top: 14, bottom: 14 })
                .backgroundColor(this.highlightedSetting === '图像缩放类型' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('图像缩放类型', area))
                .onClick(() => {
                  this.showSimpleChoiceDialog('图像缩放类型', ['适应屏幕', '拉伸', '适应宽度', '适应高度', '原始大小', '智能适应'], this.imageScaleType, (chosen: string) => {
                    this.imageScaleType = chosen;
                    updatesPreferences.setCustomPreference('imageScaleType', chosen);
                  });
                })
              Button({ type: ButtonType.Normal }) {
                Column({ space: 4 }) {
                  Text('缩放起始位置').fontSize(16).fontColor(this.themeText).width('100%')
                  Text(this.zoomStart).fontSize(13).fontColor(this.themeSubtext).width('100%')
                }.alignItems(HorizontalAlign.Start).width('100%')
              }.width('100%').constraintSize({ minHeight: 56 }).padding({ top: 14, bottom: 14 })
                .backgroundColor(this.highlightedSetting === '缩放起始位置' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('缩放起始位置', area))
                .onClick(() => {
                  this.showSimpleChoiceDialog('缩放起始位置', ['自动', '左侧', '右侧', '居中'], this.zoomStart, (chosen: string) => {
                    this.zoomStart = chosen;
                    updatesPreferences.setCustomPreference('zoomStart', chosen);
                  });
                })
              Row({ space: 16 }) {
                Text('裁剪边缘').fontSize(16).fontColor(this.themeText).layoutWeight(1)
                  .enabled(this.pagedCropLoaded)
                  .onClick(() => { this.setReaderCrop(false, !this.pagedCrop); })
                Toggle({ type: ToggleType.Switch, isOn: this.pagedCrop })
                  .accessibilityText('分页阅读裁剪边缘').enabled(this.pagedCropLoaded)
                  .onChange((enabled: boolean) => { this.setReaderCrop(false, enabled); })
              }.width('100%').padding({ top: 16, bottom: 16 })
                .backgroundColor(this.highlightedSetting === '分页阅读裁剪边缘' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('分页阅读裁剪边缘', area))
              if (this.pagedCropError) {
                Row({ space: 12 }) {
                  Text(this.pagedCropError).fontSize(13).fontColor(this.themeError).layoutWeight(1)
                  if (!this.pagedCropLoaded) {
                    Button('重试').onClick(() => { this.loadReaderCrop(false); })
                  }
                }.width('100%')
              }
              Row({ space: 16 }) {
                Column({ space: 4 }) {
                  Text('双页拆分宽图').fontSize(16).fontColor(this.themeText)
                  Text('自动将横向跨页宽图拆分为两页显示').fontSize(12).fontColor(this.themeSubtext)
                }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                  .onClick(() => {
                    this.dualPageSplitPaged = !this.dualPageSplitPaged;
                    updatesPreferences.setCustomPreference('dualPageSplitPaged', this.dualPageSplitPaged);
                  })
                Toggle({ type: ToggleType.Switch, isOn: this.dualPageSplitPaged })
                  .accessibilityText('双页拆分宽图')
                  .onChange((enabled: boolean) => {
                    this.dualPageSplitPaged = enabled;
                    updatesPreferences.setCustomPreference('dualPageSplitPaged', enabled);
                  })
              }.width('100%').padding({ top: 16, bottom: 16 })
                .backgroundColor(this.highlightedSetting === '双页拆分宽图' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('双页拆分宽图', area))
              Text('条漫').fontSize(14).fontColor(this.themePrimary)
                .width('100%').padding({ top: 20, bottom: 4 })
                .backgroundColor(this.highlightedSetting === '阅读器条漫分组' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('阅读器条漫分组', area))
              Column({ space: 2 }) {
                Row({ space: 8 }) {
                  Text('侧边留白').fontSize(16).fontColor(this.themeText).layoutWeight(1)
                  Text(this.webtoonPaddingLoaded ?
                    `${this.webtoonSidePaddingPreview >= 0 ? this.webtoonSidePaddingPreview : this.webtoonSidePadding}%` : '—').fontSize(14).fontColor(this.themeText)
                    .margin({ left: 4 }).padding({ left: 6, right: 6, top: 1, bottom: 1 })
                    .borderRadius(28).backgroundColor(this.themeCardBg).accessibilityLevel('no')
                }.width('100%')
                Slider({ value: this.webtoonSidePaddingPreview >= 0 ? this.webtoonSidePaddingPreview : this.webtoonSidePadding,
                  min: 0, max: 25, step: 1 })
                  .enabled(this.webtoonPaddingLoaded && !this.webtoonPaddingBusy)
                  .accessibilityText('侧边留白')
                  .onChange((value: number, mode: SliderChangeMode) => {
                    if (!this.webtoonPaddingLoaded || this.webtoonPaddingBusy) return;
                    if (mode === SliderChangeMode.Moving) this.webtoonSidePaddingPreview = Math.round(value);
                    if (mode !== SliderChangeMode.End && mode !== SliderChangeMode.Click) return;
                    const context = this.getUIContext().getHostContext();
                    if (!context) {
                      this.webtoonSidePaddingPreview = -1;
                      return;
                    }
                    const padding = Math.round(value);
                    this.webtoonSidePaddingPreview = padding;
                    this.webtoonPaddingBusy = true;
                    this.webtoonPaddingError = '';
                    saveWebtoonSidePadding(context, padding).then(() => {
                      this.webtoonSidePadding = padding;
                    }).catch(() => {
                      this.webtoonPaddingError = '无法保存侧边留白设置';
                    }).finally(() => {
                      this.webtoonSidePaddingPreview = -1;
                      this.webtoonPaddingBusy = false;
                    });
                  })
                  .onTouch((event: TouchEvent) => {
                    if (event.type === TouchType.Cancel && !this.webtoonPaddingBusy) this.webtoonSidePaddingPreview = -1;
                  })
              }.width('100%').padding({ top: 16, bottom: 16 })
                .backgroundColor(this.highlightedSetting === '侧边留白' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('侧边留白', area))
              if (this.webtoonPaddingError) {
                Row({ space: 12 }) {
                  Text(this.webtoonPaddingError).fontSize(13).fontColor(this.themeError).layoutWeight(1)
                  if (!this.webtoonPaddingLoaded) {
                    Button('重试').onClick(() => { this.loadWebtoonSidePadding(); })
                  }
                }.width('100%')
              }
              Row({ space: 16 }) {
                Text('裁剪边缘').fontSize(16).fontColor(this.themeText).layoutWeight(1)
                  .enabled(this.continuousCropLoaded)
                  .onClick(() => { this.setReaderCrop(true, !this.continuousCrop); })
                Toggle({ type: ToggleType.Switch, isOn: this.continuousCrop })
                  .accessibilityText('连续阅读裁剪边缘').enabled(this.continuousCropLoaded)
                  .onChange((enabled: boolean) => { this.setReaderCrop(true, enabled); })
              }.width('100%').padding({ top: 16, bottom: 16 })
                .backgroundColor(this.highlightedSetting === '连续阅读裁剪边缘' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('连续阅读裁剪边缘', area))
              if (this.continuousCropError) {
                Row({ space: 12 }) {
                  Text(this.continuousCropError).fontSize(13).fontColor(this.themeError).layoutWeight(1)
                  if (!this.continuousCropLoaded) {
                    Button('重试').onClick(() => { this.loadReaderCrop(true); })
                  }
                }.width('100%')
              }
              Row({ space: 16 }) {
                Text('双击缩放').fontSize(16).fontColor(this.themeText).layoutWeight(1)
                  .onClick(() => {
                    this.webtoonDoubleTapZoom = !this.webtoonDoubleTapZoom;
                    updatesPreferences.setCustomPreference('webtoonDoubleTapZoom', this.webtoonDoubleTapZoom);
                  })
                Toggle({ type: ToggleType.Switch, isOn: this.webtoonDoubleTapZoom })
                  .accessibilityText('双击缩放')
                  .onChange((enabled: boolean) => {
                    this.webtoonDoubleTapZoom = enabled;
                    updatesPreferences.setCustomPreference('webtoonDoubleTapZoom', enabled);
                  })
              }.width('100%').padding({ top: 16, bottom: 16 })
                .backgroundColor(this.highlightedSetting === '双击缩放' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('双击缩放', area))
              Text('导航').fontSize(14).fontColor(this.themePrimary)
                .width('100%').padding({ top: 20, bottom: 4 })
                .backgroundColor(this.highlightedSetting === '阅读器导航分组' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('阅读器导航分组', area))
              Row({ space: 16 }) {
                Text('音量键翻页').fontSize(16).fontColor(this.themeText).layoutWeight(1)
                  .onClick(() => {
                    this.readWithVolumeKeys = !this.readWithVolumeKeys;
                    updatesPreferences.setCustomPreference('readWithVolumeKeys', this.readWithVolumeKeys);
                  })
                Toggle({ type: ToggleType.Switch, isOn: this.readWithVolumeKeys })
                  .accessibilityText('音量键翻页')
                  .onChange((enabled: boolean) => {
                    this.readWithVolumeKeys = enabled;
                    updatesPreferences.setCustomPreference('readWithVolumeKeys', enabled);
                  })
              }.width('100%').padding({ top: 16, bottom: 16 })
                .backgroundColor(this.highlightedSetting === '音量键翻页' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('音量键翻页', area))
              if (this.readWithVolumeKeys) {
                Row({ space: 16 }) {
                  Text('反转音量键翻页').fontSize(16).fontColor(this.themeText).layoutWeight(1)
                    .onClick(() => {
                      this.readWithVolumeKeysInverted = !this.readWithVolumeKeysInverted;
                      updatesPreferences.setCustomPreference('readWithVolumeKeysInverted', this.readWithVolumeKeysInverted);
                    })
                  Toggle({ type: ToggleType.Switch, isOn: this.readWithVolumeKeysInverted })
                    .accessibilityText('反转音量键翻页')
                    .onChange((enabled: boolean) => {
                      this.readWithVolumeKeysInverted = enabled;
                      updatesPreferences.setCustomPreference('readWithVolumeKeysInverted', enabled);
                    })
                }.width('100%').padding({ top: 16, bottom: 16 })
                  .backgroundColor(this.highlightedSetting === '反转音量键翻页' ? this.settingHighlightColor : Color.Transparent)
                  .onAreaChange((_: Area, area: Area) => this.scrollToSetting('反转音量键翻页', area))
              }
              Button({ type: ButtonType.Normal }) {
                Column({ space: 4 }) {
                  Text('纵向章节导航').fontSize(16).fontColor(this.themeText).width('100%')
                  Text(this.verticalNavigatorSummary())
                    .fontSize(13).fontColor(this.themeSubtext).width('100%').wordBreak(WordBreak.BREAK_WORD)
                }.width('100%').alignItems(HorizontalAlign.Start)
              }.width('100%').constraintSize({ minHeight: 56 }).padding({ top: 14, bottom: 14 })
                .accessibilityText('纵向章节导航，' + this.verticalNavigatorSummary())
                .enabled(this.verticalNavigatorLoaded && !this.verticalNavigatorBusy)
                .onClick(() => {
                  if (this.verticalNavigatorBusy) return;
                  this.verticalNavigatorError = '';
                  this.verticalNavigatorDraft = [...this.verticalNavigator.modes];
                  openPageDialog(this.getUIContext(), {
                    backgroundColor: Color.Transparent, backgroundBlurStyle: BlurStyle.NONE,
                    shadow: { radius: 0, offsetX: 0, offsetY: 0, color: Color.Transparent }, cornerRadius: 0,
                    builder: () => { this.verticalNavigatorDialog(); },
                    onDidDisappear: () => { this.settingOptionsDialogId = -1; }
                  }).then((id: number) => { this.settingOptionsDialogId = id; })
                    .catch(() => { this.verticalNavigatorError = '无法打开纵向章节导航设置'; });
                })
                .backgroundColor(this.highlightedSetting === '纵向章节导航' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('纵向章节导航', area))
              if (this.verticalNavigator.modes.length > 0) {
                Row({ space: 16 }) {
                  Text('纵向章节导航靠左').fontSize(16).fontColor(this.themeText).layoutWeight(1)
                    .enabled(this.verticalNavigator.modes.length > 0 && !this.verticalNavigatorBusy)
                    .onClick(() => this.setVerticalNavigator({
                      modes: this.verticalNavigator.modes, onLeft: !this.verticalNavigator.onLeft,
                      height: this.verticalNavigator.height
                    }))
                  Toggle({ type: ToggleType.Switch, isOn: this.verticalNavigator.onLeft })
                    .accessibilityText('纵向章节导航靠左')
                    .enabled(this.verticalNavigator.modes.length > 0 && !this.verticalNavigatorBusy)
                    .onChange((value: boolean) => this.setVerticalNavigator({
                      modes: this.verticalNavigator.modes, onLeft: value, height: this.verticalNavigator.height
                    }))
                }.width('100%').padding({ top: 16, bottom: 16 })
                  .backgroundColor(this.highlightedSetting === '纵向章节导航靠左' ? this.settingHighlightColor : Color.Transparent)
                  .onAreaChange((_: Area, area: Area) => this.scrollToSetting('纵向章节导航靠左', area))
                Column({ space: 2 }) {
                  Row({ space: 8 }) {
                    Text('纵向章节导航高度').fontSize(16).fontColor(this.themeText).layoutWeight(1)
                    Text(`${this.verticalNavigatorHeightPreview || this.verticalNavigator.height}`)
                      .fontSize(14).fontColor(this.themeText).margin({ left: 4 }).padding({ left: 6, right: 6, top: 1, bottom: 1 })
                      .borderRadius(28).backgroundColor(this.themeCardBg).accessibilityLevel('no')
                  }.width('100%').padding({ top: 16, bottom: 16 })
                  Slider({ value: this.verticalNavigatorHeightPreview || this.verticalNavigator.height, min: 65, max: 100, step: 5 })
                    .accessibilityText('纵向章节导航高度')
                    .width('100%').enabled(this.verticalNavigator.modes.length > 0 && !this.verticalNavigatorBusy)
                    .onChange((value: number, mode: SliderChangeMode) => {
                      if (this.verticalNavigatorBusy) return;
                      if (mode === SliderChangeMode.Moving) this.verticalNavigatorHeightPreview = Math.round(value);
                      if (mode !== SliderChangeMode.End && mode !== SliderChangeMode.Click) return;
                      this.verticalNavigatorHeightPreview = Math.round(value);
                      this.setVerticalNavigator({
                        modes: this.verticalNavigator.modes, onLeft: this.verticalNavigator.onLeft, height: value
                      }).finally(() => { this.verticalNavigatorHeightPreview = 0; });
                    })
                    .onTouch((event: TouchEvent) => {
                      if (event.type === TouchType.Cancel && !this.verticalNavigatorBusy) this.verticalNavigatorHeightPreview = 0;
                    })
                }.width('100%').padding({ top: 16, bottom: 16 })
                  .backgroundColor(this.highlightedSetting === '纵向章节导航高度' ? this.settingHighlightColor : Color.Transparent)
                  .onAreaChange((_: Area, area: Area) => this.scrollToSetting('纵向章节导航高度', area))
              }
              if (this.verticalNavigatorError.length > 0) {
                Row({ space: 12 }) {
                  Text(this.verticalNavigatorError).fontSize(13).fontColor(this.themeError).layoutWeight(1)
                  if (!this.verticalNavigatorLoaded) {
                    Button('重试').onClick(() => { this.loadVerticalNavigator(); })
                  }
                }.width('100%')
              }
              Text('操作菜单').fontSize(14).fontColor(this.themePrimary)
                .width('100%').padding({ top: 20, bottom: 4 })
              Row({ space: 16 }) {
                Text('长按显示操作菜单').fontSize(16).fontColor(this.themeText).layoutWeight(1)
                  .enabled(!this.longTapBusy)
                  .onClick(() => { this.setReaderLongTap(!this.readerLongTap); })
                Toggle({ type: ToggleType.Switch, isOn: this.readerLongTap })
                  .accessibilityText('长按显示操作菜单')
                  .enabled(!this.longTapBusy)
                  .onChange((enabled: boolean) => { this.setReaderLongTap(enabled); })
              }.width('100%').padding({ top: 16, bottom: 16 })
                .backgroundColor(this.highlightedSetting === '长按显示操作菜单' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('长按显示操作菜单', area))
            }
            .width('100%')
            .padding({ left: 16, right: 16 })
          } else if (this.section === '鸿蒙增强') {
            Column() {
              Row() {
                Column() { Text('沉浸光感').fontSize(16).fontColor(this.themeText); Text(this.featureSnapshot.material.capability.state).fontSize(12).fontColor(this.themeSubtext).margin({ top: 4 }) }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                Toggle({ type: ToggleType.Switch, isOn: this.featureSnapshot.material.enabled }).enabled(this.featureSnapshot.material.capability.state === FeatureState.SUPPORTED).onChange((value: boolean) => this.featureService.setMaterialEnabled(value).then(() => this.featureService.getSnapshot().then((snapshot: HarmonyFeatureSnapshot) => this.featureSnapshot = snapshot)))
              }.width('100%').padding({ top: 14, bottom: 14 })
              Text('不支持的能力保持禁用，不会用普通效果伪装成系统特性。').fontSize(13).fontColor(this.themeSubtext).margin({ top: 12, bottom: 14 })
            }
            .width('100%')
            .padding({ left: 16, right: 16 })
            .backgroundColor(this.themeCardBg)
            .borderRadius(14)

          } else if (this.section === '下载') {
            Column() {
              Row() {
                Text('仅连接 Wi-Fi 时').fontSize(16).fontColor(this.themeText).layoutWeight(1)
                  .backgroundColor(this.highlightedSetting === '仅连接 Wi-Fi 时' ? this.settingHighlightColor : Color.Transparent)
                  .enabled(!this.wifiOnlyBusy)
                  .onClick(() => { this.saveWifiOnly(!this.wifiOnly); })
                Toggle({ type: ToggleType.Switch, isOn: this.wifiOnly })
                  .accessibilityText('仅连接 Wi-Fi 时')
                  .enabled(!this.wifiOnlyBusy)
                  .onChange((value: boolean) => { this.saveWifiOnly(value); })
              }
              .width('100%')
              .padding(16)
              .onAreaChange((_: Area, area: Area) => this.scrollToSetting('仅连接 Wi-Fi 时', area))
              if (this.wifiOnlyError) Text(this.wifiOnlyError).fontSize(13).fontColor(this.themeError).padding(16)
              Divider().color(this.themeDivider)
              Row() {
                Text('保存为 CBZ 压缩包').fontSize(16).fontColor(this.themeText).layoutWeight(1)
                  .enabled(this.saveAsCbzLoaded && !this.saveAsCbzBusy)
                  .onClick(() => { this.setSaveAsCbz(!this.saveAsCbz); })
                Toggle({ type: ToggleType.Switch, isOn: this.saveAsCbz })
                  .accessibilityText('保存为 CBZ 压缩包').enabled(this.saveAsCbzLoaded && !this.saveAsCbzBusy)
                  .onChange((enabled: boolean) => { this.setSaveAsCbz(enabled); })
              }.width('100%').padding(16)
                .backgroundColor(this.highlightedSetting === '保存为 CBZ 压缩包' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('保存为 CBZ 压缩包', area))
              if (this.saveAsCbzError) {
                Row({ space: 12 }) {
                  Text(this.saveAsCbzError).fontSize(13).fontColor(this.themeError).layoutWeight(1)
                  if (!this.saveAsCbzLoaded) {
                    Button('重试').fontSize(13).onClick(() => { this.loadSaveAsCbz(); })
                  }
                }.width('100%').padding(16)
              }
              Row({ space: 16 }) {
                Column({ space: 4 }) {
                  Text('分割超长图片').fontSize(16).fontColor(this.themeText)
                  Text('分割超长图片以提升阅读器渲染性能').fontSize(12).fontColor(this.themeSubtext)
                }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                  .onClick(() => {
                    this.splitTallImages = !this.splitTallImages;
                    updatesPreferences.setCustomPreference('splitTallImages', this.splitTallImages);
                  })
                Toggle({ type: ToggleType.Switch, isOn: this.splitTallImages })
                  .accessibilityText('分割超长图片')
                  .onChange((enabled: boolean) => {
                    this.splitTallImages = enabled;
                    updatesPreferences.setCustomPreference('splitTallImages', enabled);
                  })
              }.width('100%').padding(16)
                .backgroundColor(this.highlightedSetting === '分割超长图片' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('分割超长图片', area))
              Column({ space: 2 }) {
                Row({ space: 8 }) {
                  Text('同时下载的图源数量').fontSize(16).fontColor(this.themeText).layoutWeight(1)
                  Text(`${this.downloadParallelSourcesPreview || this.downloadParallelSources}`).fontSize(14).fontColor(this.themeSubtext)
                    .margin({ left: 4 }).padding({ left: 6, right: 6, top: 1, bottom: 1 })
                    .borderRadius(28).backgroundColor(this.themeCardBg).accessibilityLevel('no')
                }.width('100%')
                Slider({ min: 1, max: 10, step: 1, value: this.downloadParallelSourcesPreview || this.downloadParallelSources }).width('100%')
                  .accessibilityText('同时下载的图源数量').enabled(!this.downloadParallelBusy)
                  .onChange((value: number, mode: SliderChangeMode) => {
                    if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                      this.downloadParallelSourcesPreview = value;
                      this.saveDownloadParallelLimit(true, value).finally(() => {
                        this.downloadParallelSourcesPreview = 0;
                      });
                    } else if (mode === SliderChangeMode.Moving) {
                      this.downloadParallelSourcesPreview = value;
                    }
                  })
                  .onTouch((event: TouchEvent) => {
                    if (event.type === TouchType.Cancel) this.downloadParallelSourcesPreview = 0;
                  })
              }.width('100%').padding(16)
                .backgroundColor(this.highlightedSetting === '同时下载的图源数量' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('同时下载的图源数量', area))
              Column({ space: 2 }) {
                Row({ space: 8 }) {
                  Column({ space: 2 }) {
                    Text('同时下载的页数').fontSize(16).fontColor(this.themeText)
                    Text(DOWNLOAD_PARALLEL_PAGES_SUMMARY).fontSize(12).fontColor(this.themeSubtext).opacity(0.78)
                  }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                  Text(`${this.downloadParallelPagesPreview || this.downloadParallelPages}`).fontSize(14).fontColor(this.themeSubtext)
                    .margin({ left: 4 }).padding({ left: 6, right: 6, top: 1, bottom: 1 })
                    .borderRadius(28).backgroundColor(this.themeCardBg).accessibilityLevel('no')
                }.width('100%')
                Slider({ min: 1, max: 15, step: 1, value: this.downloadParallelPagesPreview || this.downloadParallelPages }).width('100%')
                  .accessibilityText('同时下载的页数').enabled(!this.downloadParallelBusy)
                  .onChange((value: number, mode: SliderChangeMode) => {
                    if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                      this.downloadParallelPagesPreview = value;
                      this.saveDownloadParallelLimit(false, value).finally(() => {
                        this.downloadParallelPagesPreview = 0;
                      });
                    } else if (mode === SliderChangeMode.Moving) {
                      this.downloadParallelPagesPreview = value;
                    }
                  })
                  .onTouch((event: TouchEvent) => {
                    if (event.type === TouchType.Cancel) this.downloadParallelPagesPreview = 0;
                  })
              }.width('100%').padding(16).alignItems(HorizontalAlign.Start)
                .backgroundColor(this.highlightedSetting === '同时下载的页数' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('同时下载的页数', area))
              if (this.downloadParallelError) {
                Text(this.downloadParallelError).fontSize(13).fontColor(this.themeError).padding(16)
              }
              Divider().color(this.themeDivider)
              Column() {
                Text('删除章节').fontSize(14).fontColor(this.themePrimary).width('100%')
                  .backgroundColor(this.highlightedSetting === '删除章节' ? this.settingHighlightColor : Color.Transparent)
                  .onAreaChange((_: Area, area: Area) => this.scrollToSetting('删除章节', area))
                Row({ space: 16 }) {
                  Text('手动标记为已读后').fontSize(16).fontColor(this.themeText).layoutWeight(1)
                    .enabled(!this.readDeletionBusy)
                    .onClick(() => { this.saveReadDeletion('marked', !this.readDeletion.afterMarkedRead); })
                  Toggle({ type: ToggleType.Switch, isOn: this.readDeletion.afterMarkedRead })
                    .accessibilityText('手动标记为已读后').enabled(!this.readDeletionBusy)
                    .onChange((enabled: boolean) => { this.saveReadDeletion('marked', enabled); })
                }.width('100%').padding({ top: 16, bottom: 16 })
                  .backgroundColor(this.highlightedSetting === '手动标记为已读后' ? this.settingHighlightColor : Color.Transparent)
                  .onAreaChange((_: Area, area: Area) => this.scrollToSetting('手动标记为已读后', area))
                Button({ type: ButtonType.Normal }) {
                  Column({ space: 4 }) {
                    Text('读完自动删除').fontSize(16).fontColor(this.themeText).width('100%')
                    Text(READ_DOWNLOAD_DELETION_LABELS[this.readDeletion.afterReadSlots + 1])
                      .fontSize(12).fontColor(this.themeSubtext).opacity(0.78).width('100%')
                  }.alignItems(HorizontalAlign.Start).width('100%')
                }.width('100%').constraintSize({ minHeight: 56 }).padding({ top: 16, bottom: 16 })
                  .accessibilityText(`读完自动删除，${READ_DOWNLOAD_DELETION_LABELS[this.readDeletion.afterReadSlots + 1]}`)
                  .enabled(!this.readDeletionBusy)
                  .onClick(() => this.openSettingOptions('读完自动删除',
                    READ_DOWNLOAD_DELETION_LABELS.map((value: string): SelectOption => ({ value })),
                    this.readDeletion.afterReadSlots + 1,
                    (index: number) => { this.saveReadDeletion('slots', index - 1); }))
                  .backgroundColor(this.highlightedSetting === '读完自动删除' ? this.settingHighlightColor : Color.Transparent)
                  .onAreaChange((_: Area, area: Area) => this.scrollToSetting('读完自动删除', area))
                Row({ space: 16 }) {
                  Text('允许删除添加了书签的章节').fontSize(16).fontColor(this.themeText).layoutWeight(1)
                    .enabled(!this.readDeletionBusy)
                    .onClick(() => { this.saveReadDeletion('bookmarks', !this.readDeletion.allowBookmarked); })
                  Toggle({ type: ToggleType.Switch, isOn: this.readDeletion.allowBookmarked })
                    .accessibilityText('允许删除添加了书签的章节').enabled(!this.readDeletionBusy)
                    .onChange((enabled: boolean) => { this.saveReadDeletion('bookmarks', enabled); })
                }.width('100%').padding({ top: 16, bottom: 16 })
                  .backgroundColor(this.highlightedSetting === '允许删除添加了书签的章节' ? this.settingHighlightColor : Color.Transparent)
                  .onAreaChange((_: Area, area: Area) => this.scrollToSetting('允许删除添加了书签的章节', area))
                Button({ type: ButtonType.Normal }) {
                  Column({ space: 4 }) {
                    Text('排除的分类').fontSize(16).fontColor(this.themeText).width('100%')
                    Text(this.downloadCategories
                      .filter((category: LibraryCategory): boolean => this.readDeletion.excludedCategories.includes(category.id))
                      .map((category: LibraryCategory): string => category.name).join(', ') || '无')
                      .fontSize(12).fontColor(this.themeSubtext).opacity(0.78).width('100%').wordBreak(WordBreak.BREAK_WORD)
                  }.alignItems(HorizontalAlign.Start).width('100%')
                }.width('100%').constraintSize({ minHeight: 56 }).padding({ top: 16, bottom: 16 })
                  .enabled(!this.readDeletionBusy)
                  .onClick(() => { this.openReadDeletionCategories(); })
                  .backgroundColor(this.highlightedSetting === '排除的分类' ? this.settingHighlightColor : Color.Transparent)
                  .onAreaChange((_: Area, area: Area) => this.scrollToSetting('排除的分类', area))
                if (this.readDeletionError) {
                  Text(this.readDeletionError).fontSize(13).fontColor(this.themeError)
                }
              }.width('100%').padding(16).alignItems(HorizontalAlign.Start)
              Divider().color(this.themeDivider)
              Text('自动下载').fontSize(14).fontColor(this.themePrimary).width('100%')
                .padding({ left: 16, right: 16, top: 16 })
                  .backgroundColor(this.highlightedSetting === '自动下载' ? this.settingHighlightColor : Color.Transparent)
                  .onAreaChange((_: Area, area: Area) => this.scrollToSetting('自动下载', area))
              Row({ space: 16 }) {
                Column() {
                  Text('自动下载新章节').fontSize(16).fontColor(this.themeText)
                  Text(AUTO_DOWNLOAD_SUMMARY).fontSize(12).fontColor(this.themeSubtext).opacity(0.78).margin({ top: 4 })
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)
                  .enabled(!this.autoDownloadBusy)
                  .onClick(() => this.saveAutoDownload(!this.autoDownload))
                Toggle({ type: ToggleType.Switch, isOn: this.autoDownload })
                  .accessibilityText('自动下载新章节')
                  .enabled(!this.autoDownloadBusy)
                  .onChange((value: boolean) => this.saveAutoDownload(value))
              }
              .width('100%')
              .padding(16)
              .backgroundColor(this.highlightedSetting === '自动下载新章节' ? this.settingHighlightColor : Color.Transparent)
              .onAreaChange((_: Area, area: Area) => this.scrollToSetting('自动下载新章节', area))
              if (this.autoDownload) {
                Row({ space: 16 }) {
                  Text('跳过下载重复阅读的章节').fontSize(16).fontColor(this.themeText).layoutWeight(1)
                    .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
                    .enabled(!this.autoDownloadBusy)
                    .onClick(() => { this.saveAutoDownloadSkipRead(!this.autoDownloadScope.skipReadNumbers); })
                  Toggle({ type: ToggleType.Switch, isOn: this.autoDownloadScope.skipReadNumbers })
                    .enabled(!this.autoDownloadBusy).accessibilityText('跳过下载重复阅读的章节')
                    .onChange((enabled: boolean) => { this.saveAutoDownloadSkipRead(enabled); })
                }.width('100%').padding(16)
                  .backgroundColor(this.highlightedSetting === '跳过下载重复阅读的章节' ? this.settingHighlightColor : Color.Transparent)
                  .onAreaChange((_: Area, area: Area) => this.scrollToSetting('跳过下载重复阅读的章节', area))
                Button({ type: ButtonType.Normal }) {
                  Column({ space: 4 }) {
                    Text('分类').fontSize(16).fontColor(this.themeText).width('100%')
                    Text(this.autoDownloadCategorySummary()).fontSize(12).fontColor(this.themeSubtext).opacity(0.78)
                      .width('100%').wordBreak(WordBreak.BREAK_WORD)
                  }.alignItems(HorizontalAlign.Start).width('100%')
                }.width('100%').constraintSize({ minHeight: 56 }).padding(16).enabled(!this.autoDownloadBusy)
                  .accessibilityText(`分类，${this.autoDownloadCategorySummary()}`)
                  .onClick(() => { this.openDownloadCategories(); })
                  .backgroundColor(this.highlightedSetting === '自动下载分类' ? this.settingHighlightColor : Color.Transparent)
                  .onAreaChange((_: Area, area: Area) => this.scrollToSetting('自动下载分类', area))
              }
              if (this.autoDownloadError) {
                Text(this.autoDownloadError).fontSize(13).fontColor(this.themeError).padding({ left: 16, right: 16, bottom: 8 })
              }
              Divider().color(this.themeDivider)
              Column({ space: 8 }) {
                Text('预先下载').fontSize(14).fontColor(this.themePrimary).width('100%')
                  .backgroundColor(this.highlightedSetting === '预先下载' ? this.settingHighlightColor : Color.Transparent)
                  .onAreaChange((_: Area, area: Area) => this.scrollToSetting('预先下载', area))
                Button({ type: ButtonType.Normal }) {
                  Column({ space: 4 }) {
                    Text('阅读时自动下载').fontSize(16).fontColor(this.themeText).width('100%')
                    Text(!this.downloadAheadLoaded ? '—' : this.downloadAheadAmount === 0 ? '关闭' :
                      `后续 ${this.downloadAheadAmount} 个未读章节`)
                      .fontSize(12).fontColor(this.themeSubtext).opacity(0.78).width('100%')
                  }.alignItems(HorizontalAlign.Start).width('100%')
                }.width('100%').constraintSize({ minHeight: 56 }).padding({ top: 14, bottom: 14 })
                  .enabled(this.downloadAheadLoaded && !this.downloadAheadBusy)
                  .onClick(() => this.openSettingOptions('阅读时自动下载',
                    DOWNLOAD_AHEAD_AMOUNTS.map((amount: number): SelectOption =>
                      ({ value: amount === 0 ? '关闭' : `后续 ${amount} 个未读章节` })),
                    DOWNLOAD_AHEAD_AMOUNTS.indexOf(this.downloadAheadAmount),
                    (index: number) => { this.setDownloadAheadAmount(DOWNLOAD_AHEAD_AMOUNTS[index]); }))
                  .backgroundColor(this.highlightedSetting === '阅读时自动下载' ? this.settingHighlightColor : Color.Transparent)
                  .onAreaChange((_: Area, area: Area) => this.scrollToSetting('阅读时自动下载', area))
                Column({ space: 16 }) {
                  Image($r('app.media.settings_info')).width(24).height(24).fillColor(this.themeSubtext)
                    .accessibilityLevel('no')
                  Text('要求当前章节和下一章节都已下载。').fontSize(12).fontColor(this.themeSubtext)
                }.alignItems(HorizontalAlign.Start).width('100%').padding({ top: 16, bottom: 16 })
                  .opacity(0.78)
                if (this.downloadAheadError) {
                  Row({ space: 12 }) {
                    Text(this.downloadAheadError).fontSize(13).fontColor(this.themeError).layoutWeight(1)
                    if (!this.downloadAheadLoaded) {
                      Button('重试').fontSize(13).onClick(() => { this.loadDownloadAheadAmount(); })
                    }
                  }.width('100%')
                }
              }.width('100%').padding(16).alignItems(HorizontalAlign.Start)

            }
            .width('100%')
          } else if (this.section === '书架') {
            Column() {
              Text('分类').fontSize(14).fontColor(this.themePrimary).width('100%')
                .padding({ left: 16, right: 16, top: 16 })
                .backgroundColor(this.highlightedSetting === '书架分类分组' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('书架分类分组', area))
              Button({ type: ButtonType.Normal }) {
                Column({ space: 4 }) {
                  Text('编辑分类').fontSize(16).fontColor(this.themeText).width('100%')
                  if (this.categoryCountLoaded) {
                    Text(this.categoryCountSummary()).fontSize(12).fontColor(this.themeSubtext).opacity(0.78)
                  }
                }.width('100%').alignItems(HorizontalAlign.Start)
              }.width('100%').constraintSize({ minHeight: 56 }).padding(16)
                .backgroundColor(this.highlightedSetting === '编辑分类' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('编辑分类', area))
                .onClick(() => this.onEditCategories())
              Button({ type: ButtonType.Normal }) {
                Column({ space: 4 }) {
                  Text('默认归入分类').fontSize(16).fontColor(this.themeText).width('100%')
                  Text(this.defaultCategoryLoaded ? this.defaultCategoryLabel() : '—').fontSize(12).fontColor(this.themeSubtext).opacity(0.78)
                }.width('100%').alignItems(HorizontalAlign.Start)
              }.width('100%').constraintSize({ minHeight: 56 }).padding(16)
              .enabled(!this.defaultCategoryBusy && !this.defaultCategoryReadFailed)
              .onClick(() => {
                const options = this.defaultCategorySelectOptions();
                const selected = this.defaultCategory === '-1' ? 0 : this.defaultCategory === '0' ? 1 :
                  this.defaultCategoryOptions.findIndex((category: LibraryCategory) => category.id === this.defaultCategory) + 2;
                this.openSettingOptions('默认归入分类', options, selected,
                  (index: number) => { this.saveDefaultCategory(index); });
              })
              .backgroundColor(this.highlightedSetting === '默认归入分类' ? this.settingHighlightColor : Color.Transparent)
              .onAreaChange((_: Area, area: Area) => this.scrollToSetting('默认归入分类', area))
              if (this.defaultCategoryError) {
                Row({ space: 12 }) {
                  Text(this.defaultCategoryError).fontSize(13).fontColor(this.themeError).layoutWeight(1)
                  if (this.defaultCategoryReadFailed) {
                    Button('重试').fontSize(13).onClick(() => { this.loadDefaultCategory(); })
                  }
                }.width('100%').padding({ left: 16, right: 16, bottom: 8 })
              }
              Row({ space: 16 }) {
                Column({ space: 4 }) {
                  Text('独立分类显示设置').fontSize(16).fontColor(this.themeText)
                  Text('每个分类可单独保存自己的排序与显示设置').fontSize(12).fontColor(this.themeSubtext).opacity(0.78)
                }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                  .onClick(() => {
                    this.categorizedDisplaySettings = !this.categorizedDisplaySettings;
                    updatesPreferences.setCustomPreference('categorizedDisplaySettings', this.categorizedDisplaySettings);
                  })
                Toggle({ type: ToggleType.Switch, isOn: this.categorizedDisplaySettings })
                  .accessibilityText('独立分类显示设置')
                  .onChange((enabled: boolean) => {
                    this.categorizedDisplaySettings = enabled;
                    updatesPreferences.setCustomPreference('categorizedDisplaySettings', enabled);
                  })
              }.width('100%').padding(16)
                .backgroundColor(this.highlightedSetting === '独立分类显示设置' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('独立分类显示设置', area))
              Divider().color(this.themeDivider)
              Text('全局更新').fontSize(14).fontColor(this.themePrimary).width('100%')
                .padding({ left: 16, right: 16, top: 16 })
                .backgroundColor(this.highlightedSetting === '书架全局更新分组' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('书架全局更新分组', area))
              Button({ type: ButtonType.Normal }) {
                Column({ space: 4 }) {
                  Text('检查间隔').fontSize(16).fontColor(this.themeText).width('100%')
                  Text(this.scheduleReady ? updateIntervalLabel(this.schedule.intervalMs) : '—')
                    .fontSize(12).fontColor(this.themeSubtext).opacity(0.78).width('100%')
                }.alignItems(HorizontalAlign.Start).width('100%')
              }.width('100%').constraintSize({ minHeight: 56 }).padding(16)
              .enabled(this.scheduleReady && !this.scheduleBusy)
              .onClick(() => this.openSettingOptions('检查间隔',
                this.updateIntervals.map((intervalMs: number): SelectOption => ({ value: updateIntervalLabel(intervalMs) })),
                this.updateIntervals.indexOf(normalizeInterval(this.schedule.intervalMs)),
                (index: number) => { this.saveSchedule(this.schedule.enabled, this.updateIntervals[index]); }))
              .backgroundColor(this.highlightedSetting === '检查间隔' ? this.settingHighlightColor : Color.Transparent)
              .onAreaChange((_: Area, area: Area) => this.scrollToSetting('检查间隔', area))
              Row() {
                Column() {
                  Text('回到前台时自动检查').fontSize(16).fontColor(this.themeText)
                  Text(FOREGROUND_UPDATE_SUMMARY).fontSize(12).fontColor(this.themeSubtext).opacity(0.78).margin({ top: 4 })
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)
                  .enabled(this.scheduleReady && !this.scheduleBusy)
                  .onClick(() => this.saveSchedule(!this.schedule.enabled, this.schedule.intervalMs))
                Toggle({ type: ToggleType.Switch, isOn: this.schedule.enabled })
                  .accessibilityText('回到前台时自动检查')
                  .enabled(this.scheduleReady && !this.scheduleBusy)
                  .onChange((value: boolean) => this.saveSchedule(value, this.schedule.intervalMs))
              }
              .width('100%')
              .padding(16)
              .backgroundColor(this.highlightedSetting === '回到前台时自动检查' ? this.settingHighlightColor : Color.Transparent)
              .onAreaChange((_: Area, area: Area) => this.scrollToSetting('回到前台时自动检查', area))
              Button({ type: ButtonType.Normal }) {
                Column({ space: 4 }) {
                  Text('自动更新设备条件').fontSize(16).fontColor(this.themeText).width('100%')
                  Text(this.libraryDeviceRestrictions.length > 0 ? this.libraryDeviceRestrictions.join('、') : '无限制')
                    .fontSize(12).fontColor(this.themeSubtext).opacity(0.78).width('100%')
                }.alignItems(HorizontalAlign.Start).width('100%')
              }.width('100%').constraintSize({ minHeight: 56 }).padding(16)
                .backgroundColor(this.highlightedSetting === '自动更新设备条件' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('自动更新设备条件', area))
                .onClick(() => {
                  this.showMultiSelectDialog('自动更新设备条件', LIBRARY_UPDATE_DEVICE_OPTIONS, this.libraryDeviceRestrictions, (next: string[]) => {
                    this.libraryDeviceRestrictions = next;
                    updatesPreferences.setCustomPreference('libraryDeviceRestrictions', JSON.stringify(next));
                  });
                })
              Button({ type: ButtonType.Normal }) {
                Column({ space: 4 }) {
                  Text('智能跳过更新').fontSize(16).fontColor(this.themeText).width('100%')
                  Text(this.librarySmartRestrictions.length > 0 ? this.librarySmartRestrictions.join('、') : '不跳过')
                    .fontSize(12).fontColor(this.themeSubtext).opacity(0.78).width('100%')
                }.alignItems(HorizontalAlign.Start).width('100%')
              }.width('100%').constraintSize({ minHeight: 56 }).padding(16)
                .backgroundColor(this.highlightedSetting === '智能跳过更新' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('智能跳过更新', area))
                .onClick(() => {
                  this.showMultiSelectDialog('智能跳过更新', LIBRARY_UPDATE_SKIP_OPTIONS, this.librarySmartRestrictions, (next: string[]) => {
                    this.librarySmartRestrictions = next;
                    updatesPreferences.setCustomPreference('librarySmartRestrictions', JSON.stringify(next));
                  });
                })
              Row() {
                Column({ space: 4 }) {
                  Text('预测下次更新时间').fontSize(16).fontColor(this.themeText)
                  Text(RELEASE_PREDICTION_SUMMARY).fontSize(12).fontColor(this.themeSubtext).opacity(0.78)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)
                  .enabled(this.scheduleReady && !this.scheduleBusy)
                  .onClick(() => this.saveReleaseRestriction(this.schedule.skipOutsideReleasePeriod === false))
                Toggle({ type: ToggleType.Switch, isOn: this.schedule.skipOutsideReleasePeriod !== false })
                  .accessibilityText('预测下次更新时间')
                  .enabled(this.scheduleReady && !this.scheduleBusy)
                  .onChange((value: boolean) => this.saveReleaseRestriction(value))
              }
              .width('100%')
              .padding(16)
              .backgroundColor(this.highlightedSetting === '预测下次更新时间' ? this.settingHighlightColor : Color.Transparent)
              .onAreaChange((_: Area, area: Area) => this.scrollToSetting('预测下次更新时间', area))
              Row({ space: 16 }) {
                Column({ space: 4 }) {
                  Text('自动刷新元数据').fontSize(16).fontColor(this.themeText)
                  Text('更新书架时自动检查新的封面和详情').fontSize(12).fontColor(this.themeSubtext).opacity(0.78)
                }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                  .onClick(() => {
                    this.autoUpdateMetadata = !this.autoUpdateMetadata;
                    updatesPreferences.setCustomPreference('autoUpdateMetadata', this.autoUpdateMetadata);
                  })
                Toggle({ type: ToggleType.Switch, isOn: this.autoUpdateMetadata })
                  .accessibilityText('自动刷新元数据')
                  .onChange((enabled: boolean) => {
                    this.autoUpdateMetadata = enabled;
                    updatesPreferences.setCustomPreference('autoUpdateMetadata', enabled);
                  })
              }.width('100%').padding(16)
                .backgroundColor(this.highlightedSetting === '自动刷新元数据' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('自动刷新元数据', area))
              Row({ space: 16 }) {
                Column({ space: 4 }) {
                  Text('显示更新数量角标').fontSize(16).fontColor(this.themeText)
                  Text('在底部导航栏「更新」图标上显示未读章节数').fontSize(12).fontColor(this.themeSubtext).opacity(0.78)
                }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                  .onClick(() => {
                    this.showUpdatesCountBadge = !this.showUpdatesCountBadge;
                    updatesPreferences.setCustomPreference('showUpdatesCountBadge', this.showUpdatesCountBadge);
                  })
                Toggle({ type: ToggleType.Switch, isOn: this.showUpdatesCountBadge })
                  .accessibilityText('显示更新数量角标')
                  .onChange((enabled: boolean) => {
                    this.showUpdatesCountBadge = enabled;
                    updatesPreferences.setCustomPreference('showUpdatesCountBadge', enabled);
                  })
              }.width('100%').padding(16)
                .backgroundColor(this.highlightedSetting === '显示更新数量角标' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('显示更新数量角标', area))
              if (this.scheduleReady) {
                Text(this.updateScheduleDescription()).fontSize(13).fontColor(this.themeSubtext).padding({ left: 16, right: 16, top: 12, bottom: 4 })
              }
              if (this.schedule.lastResult) {
                Text(`上次结果：${this.schedule.lastResult}`).fontSize(13).fontColor(this.themeSubtext).padding({ left: 16, right: 16, bottom: 8 })
              }
              Row() {
                Text('立即检查').fontSize(16).fontColor(this.themeText).layoutWeight(1)
                  .enabled(!this.scheduleBusy).onClick(() => this.checkNow())
                Button(this.checking ? '检查中…' : '检查').fontSize(13).enabled(!this.scheduleBusy).onClick(() => this.checkNow())
              }
              .width('100%')
              .padding(16)
              if (this.scheduleError.length > 0) {
                Text(this.scheduleError).fontSize(13).fontColor(this.themeError).padding({ left: 16, right: 16, bottom: 8 })
              }
              Divider().color(this.themeDivider)
              Text('章节滑动').fontSize(14).fontColor(this.themePrimary).width('100%')
                .padding({ left: 16, right: 16, top: 16 })
              Button({ type: ButtonType.Normal }) {
                Column({ space: 4 }) {
                  Text('章节向左滑动').fontSize(16).fontColor(this.themeText).width('100%')
                  Text(this.chapterSwipeStartAction).fontSize(12).fontColor(this.themeSubtext).opacity(0.78).width('100%')
                }.alignItems(HorizontalAlign.Start).width('100%')
              }.width('100%').constraintSize({ minHeight: 56 }).padding(16)
                .backgroundColor(this.highlightedSetting === '章节向左滑动' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('章节向左滑动', area))
                .onClick(() => {
                  this.showSimpleChoiceDialog('章节向左滑动', ['禁用', '切换书签', '标为已读/未读', '下载'], this.chapterSwipeStartAction, (chosen: string) => {
                    this.chapterSwipeStartAction = chosen;
                    updatesPreferences.setCustomPreference('chapterSwipeStartAction', chosen);
                  });
                })
              Button({ type: ButtonType.Normal }) {
                Column({ space: 4 }) {
                  Text('章节向右滑动').fontSize(16).fontColor(this.themeText).width('100%')
                  Text(this.chapterSwipeEndAction).fontSize(12).fontColor(this.themeSubtext).opacity(0.78).width('100%')
                }.alignItems(HorizontalAlign.Start).width('100%')
              }.width('100%').constraintSize({ minHeight: 56 }).padding(16)
                .backgroundColor(this.highlightedSetting === '章节向右滑动' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('章节向右滑动', area))
                .onClick(() => {
                  this.showSimpleChoiceDialog('章节向右滑动', ['禁用', '切换书签', '标为已读/未读', '下载'], this.chapterSwipeEndAction, (chosen: string) => {
                    this.chapterSwipeEndAction = chosen;
                    updatesPreferences.setCustomPreference('chapterSwipeEndAction', chosen);
                  });
                })
              Divider().color(this.themeDivider)
              Text('行为').fontSize(14).fontColor(this.themePrimary).width('100%')
                .padding({ left: 16, right: 16, top: 16 })
                .backgroundColor(this.highlightedSetting === '书架行为分组' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('书架行为分组', area))
              Row({ space: 16 }) {
                Column({ space: 4 }) {
                  Text('将重复的已读章节都标记为已读').fontSize(16).fontColor(this.themeText).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text('读完一个章节后').fontSize(12).fontColor(this.themeSubtext).opacity(0.78)
                }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                  .enabled(!this.markDuplicatesBusy)
                  .onClick(() => { this.saveMarkDuplicatesRead(!this.markDuplicatesRead); })
                Toggle({ type: ToggleType.Switch, isOn: this.markDuplicatesRead })
                  .accessibilityText('将重复的已读章节都标记为已读，读完一个章节后')
                  .enabled(!this.markDuplicatesBusy)
                  .onChange((enabled: boolean) => { this.saveMarkDuplicatesRead(enabled); })
              }
              .width('100%')
              .padding(16)
              .backgroundColor(this.highlightedSetting === '将重复的已读章节都标记为已读' ? this.settingHighlightColor : Color.Transparent)
              .onAreaChange((_: Area, area: Area) => this.scrollToSetting('将重复的已读章节都标记为已读', area))
              if (this.markDuplicatesError) {
                Text(this.markDuplicatesError).fontSize(13).fontColor(this.themeError)
              }
              Row({ space: 16 }) {
                Column({ space: 4 }) {
                  Text('隐藏缺失章节提示').fontSize(16).fontColor(this.themeText)
                  Text('隐藏作品详情页中的缺失章节数量提示').fontSize(12).fontColor(this.themeSubtext).opacity(0.78)
                }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                  .onClick(() => {
                    this.hideMissingChapters = !this.hideMissingChapters;
                    updatesPreferences.setCustomPreference('hideMissingChapters', this.hideMissingChapters);
                  })
                Toggle({ type: ToggleType.Switch, isOn: this.hideMissingChapters })
                  .accessibilityText('隐藏缺失章节提示')
                  .onChange((enabled: boolean) => {
                    this.hideMissingChapters = enabled;
                    updatesPreferences.setCustomPreference('hideMissingChapters', enabled);
                  })
              }.width('100%').padding(16)
                .backgroundColor(this.highlightedSetting === '隐藏缺失章节提示' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('隐藏缺失章节提示', area))
            }
            .width('100%')
            .backgroundColor(this.settingsSurface())

          } else if (this.section === '高级') {
            Column() {
              Button({ type: ButtonType.Normal }) {
                Column({ space: 4 }) {
                  Text('导出崩溃与运行日志').fontSize(16).fontColor(this.themeText).width('100%')
                  Text('导出应用运行环境与诊断日志摘要到剪贴板').fontSize(12).fontColor(this.themeSubtext).width('100%')
                }.width('100%').alignItems(HorizontalAlign.Start)
              }.width('100%').constraintSize({ minHeight: 56 }).padding(16)
                .backgroundColor(this.highlightedSetting === '导出崩溃与运行日志' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('导出崩溃与运行日志', area))
                .onClick(() => { this.dumpCrashLogs(); })
              Divider().color(this.themeDivider)
              Row({ space: 8 }) {
                Column({ space: 4 }) {
                  Text('详细日志记录').fontSize(16).fontColor(this.themeText)
                  Text(VERBOSE_LOGGING_SUMMARY).fontSize(13).fontColor(this.themeSubtext)
                }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                  .enabled(!this.advancedBusy)
                  .onClick(() => { this.saveNetworkLogging(true, !this.verboseLogging); })
                Toggle({ type: ToggleType.Switch, isOn: this.verboseLogging })
                  .enabled(!this.advancedBusy).accessibilityText('详细日志记录')
                  .onChange((enabled: boolean) => { this.saveNetworkLogging(true, enabled); })
              }.width('100%').padding(16)
              .backgroundColor(this.highlightedSetting === '详细日志记录' ? this.settingHighlightColor : Color.Transparent)
              .onAreaChange((_: Area, area: Area) => this.scrollToSetting('详细日志记录', area))
              Divider().color(this.themeDivider)
              Row({ space: 8 }) {
                Column({ space: 4 }) {
                  Text('隐藏敏感请求头').fontSize(16).fontColor(this.themeText)
                  Text(SENSITIVE_HEADERS_SUMMARY).fontSize(13).fontColor(this.themeSubtext)
                }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                  .enabled(!this.advancedBusy && sourcePreferences.canShowSensitiveHeaders())
                  .onClick(() => { this.saveNetworkLogging(false, !this.redactSensitiveHeaders); })
                Toggle({ type: ToggleType.Switch, isOn: this.redactSensitiveHeaders })
                  .enabled(!this.advancedBusy && sourcePreferences.canShowSensitiveHeaders())
                  .accessibilityText('隐藏敏感请求头')
                  .onChange((enabled: boolean) => { this.saveNetworkLogging(false, enabled); })
              }.width('100%').padding(16)
                .backgroundColor(this.highlightedSetting === '隐藏敏感请求头' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('隐藏敏感请求头', area))
              Divider().color(this.themeDivider)
              Button({ type: ButtonType.Normal }) {
                Text('调试信息').fontSize(16).fontColor(this.themeText).width('100%')
              }.width('100%').constraintSize({ minHeight: 56 }).padding(16)
                .accessibilityText('调试信息')
                .backgroundColor(this.highlightedSetting === '调试信息' ? this.settingHighlightColor : Color.Transparent)
                .onClick(() => this.showDebugInformation())
                .onAreaChange((_: Area, area: Area) => {
                  if (this.advancedDebugReturnOffset < 0) {
                    this.scrollToSetting('调试信息', area);
                    return;
                  }
                  const offset = this.advancedDebugReturnOffset;
                  this.advancedDebugReturnOffset = -1;
                  this.settingsScroller.scrollTo({ xOffset: 0, yOffset: offset });
                })
              Divider().color(this.themeDivider)
              Button({ type: ButtonType.Normal }) {
                Text('管理通知').fontSize(16).fontColor(this.themeText).width('100%')
              }.width('100%').constraintSize({ minHeight: 56 }).padding(16)
                .accessibilityText('管理通知').enabled(!this.notificationPermissionBusy)
                .backgroundColor(this.highlightedSetting === '管理通知' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('管理通知', area))
                .onClick(() => { this.openSystemNotificationSettings(); })
              if (this.notificationPrivacyMessage) {
                Text(this.notificationPrivacyMessage).fontSize(13).fontColor(this.themeError).width('100%')
                  .padding({ left: 16, right: 16, bottom: 10 })
              }
              Divider().color(this.themeDivider)
              Text('数据').fontSize(14).fontColor(this.themePrimary).width('100%').padding({ left: 16, top: 16, bottom: 6 })
              Button({ type: ButtonType.Normal }) {
                Column({ space: 4 }) {
                  Text('重建下载缓存索引').fontSize(16).fontColor(this.themeText).width('100%')
                  Text('强制应用重新扫描已下载的章节目录').fontSize(12).fontColor(this.themeSubtext).width('100%')
                }.width('100%').alignItems(HorizontalAlign.Start)
              }.width('100%').constraintSize({ minHeight: 56 }).padding(16)
                .backgroundColor(this.highlightedSetting === '重建下载缓存索引' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('重建下载缓存索引', area))
                .onClick(() => { this.invalidateDownloadCache(); })
              Button({ type: ButtonType.Normal }) {
                Column({ space: 4 }) {
                  Text('清理数据库').fontSize(16).fontColor(this.themeText).width('100%')
                  Text(`清理未加入书架的在线作品缓存，保留阅读记录、个人设置和离线内容（当前 ${this.nonLibraryMangaCount} 条）`).fontSize(12).fontColor(this.themeSubtext).width('100%')
                }.width('100%').alignItems(HorizontalAlign.Start)
              }.width('100%').constraintSize({ minHeight: 56 }).padding(16)
                .backgroundColor(this.highlightedSetting === '清理数据库' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('清理数据库', area))
                .onClick(() => { this.clearNonLibraryDatabase(); })
              Divider().color(this.themeDivider)
              Text('网络').fontSize(14).fontColor(this.themePrimary).width('100%').padding({ left: 16, top: 16, bottom: 6 })
                .backgroundColor(this.highlightedSetting === '高级网络分组' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('高级网络分组', area))
              Button({ type: ButtonType.Normal }) {
                Column({ space: 4 }) {
                  Text('清理书源 Cookie').fontSize(16).fontColor(this.themeText).width('100%')
                  Text(CLEAR_SOURCE_COOKIES_SUMMARY).fontSize(12).fontColor(this.themeSubtext).opacity(0.78).width('100%')
                }.width('100%').alignItems(HorizontalAlign.Start)
              }.width('100%').constraintSize({ minHeight: 56 }).padding(16)
              .accessibilityText('清理书源 Cookie，' + CLEAR_SOURCE_COOKIES_SUMMARY)
              .backgroundColor(this.highlightedSetting === '清理书源 Cookie' ? this.settingHighlightColor : Color.Transparent)
              .enabled(!this.advancedBusy)
              .onClick(() => { this.clearAdvancedNetworkData(false); })
              .onAreaChange((_: Area, area: Area) => this.scrollToSetting('清理书源 Cookie', area))
              Button({ type: ButtonType.Normal }) {
                Column({ space: 4 }) {
                  Text('清理 WebView 站点数据').fontSize(16).fontColor(this.themeText).width('100%')
                  Text(CLEAR_WEB_DATA_SUMMARY).fontSize(12).fontColor(this.themeSubtext).opacity(0.78).width('100%')
                }.width('100%').alignItems(HorizontalAlign.Start)
              }.width('100%').constraintSize({ minHeight: 56 }).padding(16)
              .accessibilityText('清理 WebView 站点数据，' + CLEAR_WEB_DATA_SUMMARY)
              .backgroundColor(this.highlightedSetting === '清理 WebView 站点数据' ? this.settingHighlightColor : Color.Transparent)
              .enabled(!this.advancedBusy)
              .onClick(() => { this.clearAdvancedNetworkData(true); })
              .onAreaChange((_: Area, area: Area) => this.scrollToSetting('清理 WebView 站点数据', area))
              Button({ type: ButtonType.Normal }) {
                Column({ space: 4 }) {
                  Text('DNS over HTTPS (DoH)').fontSize(16).fontColor(this.themeText).width('100%')
                  Text(SOURCE_DOH_PROVIDERS[this.dohProviderIndex].label).fontSize(12).fontColor(this.themeSubtext).opacity(0.78).width('100%')
                }.alignItems(HorizontalAlign.Start).width('100%')
              }.width('100%').constraintSize({ minHeight: 56 }).padding(16)
              .accessibilityText(`DNS over HTTPS (DoH)，${SOURCE_DOH_PROVIDERS[this.dohProviderIndex].label}`)
              .backgroundColor(this.highlightedSetting === 'DNS over HTTPS (DoH)' ? this.settingHighlightColor : Color.Transparent)
              .enabled(!this.advancedBusy)
              .onClick(() => this.openSettingOptions('DNS over HTTPS (DoH)',
                SOURCE_DOH_PROVIDERS.map((provider: SourceDohProvider): SelectOption => ({ value: provider.label })),
                this.dohProviderIndex, (index: number) => { this.saveDohProvider(index); }))
              .onAreaChange((_: Area, area: Area) => this.scrollToSetting('DNS over HTTPS (DoH)', area))
              this.advancedUserAgent()
              Divider().color(this.themeDivider)
              Text('书架').fontSize(14).fontColor(this.themePrimary).width('100%').padding({ left: 16, top: 16, bottom: 6 })
                .backgroundColor(this.highlightedSetting === '高级书架分组' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('高级书架分组', area))
              Button({ type: ButtonType.Normal }) {
                Text('刷新书架封面').fontSize(16).fontColor(this.themeText).width('100%')
              }.width('100%').constraintSize({ minHeight: 56 }).padding(16)
                .accessibilityText('刷新书架封面')
                .backgroundColor(this.highlightedSetting === '刷新书架封面' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('刷新书架封面', area))
                .enabled(!this.advancedBusy && this.updateMangaTitlesReady)
                .onClick(() => this.confirmRefreshLibraryCovers())
              Divider().color(this.themeDivider)
              Button({ type: ButtonType.Normal }) {
                Column({ space: 4 }) {
                  Text('重置单本阅读设置').fontSize(16).fontColor(this.themeText).width('100%')
                  Text(RESET_READER_OVERRIDES_SUMMARY).fontSize(13).fontColor(this.themeSubtext).width('100%')
                }.width('100%').alignItems(HorizontalAlign.Start)
              }.width('100%').constraintSize({ minHeight: 56 }).padding(16)
              .accessibilityText('重置单本阅读设置，' + RESET_READER_OVERRIDES_SUMMARY)
              .backgroundColor(this.highlightedSetting === '重置单本阅读设置' ? this.settingHighlightColor : Color.Transparent)
              .enabled(!this.advancedBusy)
              .onAreaChange((_: Area, area: Area) => this.scrollToSetting('重置单本阅读设置', area))
              .onClick(() => this.confirmResetMangaReaderSettings())
              Divider().color(this.themeDivider)
              Row() {
                Column({ space: 4 }) {
                  Text('更新书架作品标题').fontSize(16).fontColor(this.themeText)
                  Text('读取书源详情时，使用来源提供的最新标题。').fontSize(13).fontColor(this.themeSubtext)
                }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                  .enabled(!this.advancedBusy && this.updateMangaTitlesReady)
                  .onClick(() => { this.saveUpdateMangaTitles(!this.updateMangaTitles); })
                Toggle({ type: ToggleType.Switch, isOn: this.updateMangaTitles })
                  .enabled(!this.advancedBusy && this.updateMangaTitlesReady).accessibilityText('更新书架作品标题')
                  .onChange((enabled: boolean) => { this.saveUpdateMangaTitles(enabled); })
              }.width('100%').padding(16)
                .backgroundColor(this.highlightedSetting === '更新书架作品标题' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('更新书架作品标题', area))
              Divider().color(this.themeDivider)
              Row() {
                Column({ space: 4 }) {
                  Text('禁用非 ASCII 文件名').fontSize(16).fontColor(this.themeText)
                  Text('将新下载章节目录的非 ASCII 字符转换为 UTF-8 小写十六进制。').fontSize(13).fontColor(this.themeSubtext)
                }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                  .enabled(!this.advancedBusy && this.downloadNamingReady)
                  .onClick(() => { this.saveDownloadNaming(true, !this.downloadNaming.asciiOnly); })
                Toggle({ type: ToggleType.Switch, isOn: this.downloadNaming.asciiOnly })
                  .enabled(!this.advancedBusy && this.downloadNamingReady).accessibilityText('禁用非 ASCII 文件名')
                  .onChange((enabled: boolean) => { this.saveDownloadNaming(true, enabled); })
              }.width('100%').padding(16)
                .backgroundColor(this.highlightedSetting === '禁用非 ASCII 文件名' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('禁用非 ASCII 文件名', area))
              Divider().color(this.themeDivider)
              Row() {
                Column({ space: 4 }) {
                  Text('启用章节名称哈希后缀').fontSize(16).fontColor(this.themeText)
                  Text('在新下载章节目录名后附加来源章节地址的六位哈希。').fontSize(13).fontColor(this.themeSubtext)
                }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                  .enabled(!this.advancedBusy && this.downloadNamingReady)
                  .onClick(() => { this.saveDownloadNaming(false, !this.downloadNaming.chapterHash); })
                Toggle({ type: ToggleType.Switch, isOn: this.downloadNaming.chapterHash })
                  .enabled(!this.advancedBusy && this.downloadNamingReady).accessibilityText('启用章节名称哈希后缀')
                  .onChange((enabled: boolean) => { this.saveDownloadNaming(false, enabled); })
              }.width('100%').padding(16)
                .backgroundColor(this.highlightedSetting === '启用章节名称哈希后缀' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('启用章节名称哈希后缀', area))
              if (this.advancedNotice.length > 0) {
                Text(this.advancedNotice).fontSize(13).fontColor(this.themeSubtext)
                  .width('100%').padding({ left: 16, right: 16, bottom: 16 })
              }
            }
            .width('100%').backgroundColor(this.settingsSurface())
          } else {
            Column() {
              Text('备份').fontSize(14).fontColor(this.themePrimary).width('100%')
                .padding({ left: 16, right: 16, top: 16, bottom: 6 })
              Flex({ alignItems: ItemAlign.Stretch }) {
                Button({ type: ButtonType.Normal }) {
                  Text('创建备份').fontSize(14).textAlign(TextAlign.Center).fontColor(this.themeText)
                }.layoutWeight(1).constraintSize({ minHeight: 48 })
                  .padding({ left: 8, right: 8, top: 8, bottom: 8 })
                  .backgroundColor(Color.Transparent).fontColor(this.themeText)
                  .border({ width: 1, color: this.themeDivider })
                  .borderRadius({ topLeft: 24, bottomLeft: 24, topRight: 0, bottomRight: 0 })
                  .onClick(() => {
                    if (this.highlightedSetting === '备份') this.highlightedSetting = '';
                    if (this.pendingSettingScroll === '备份') this.pendingSettingScroll = '';
                    this.openCreateBackup();
                  })
                Button({ type: ButtonType.Normal }) {
                  Text('还原备份').fontSize(14).textAlign(TextAlign.Center).fontColor(this.themeText)
                }.layoutWeight(1).constraintSize({ minHeight: 48 })
                  .padding({ left: 8, right: 8, top: 8, bottom: 8 })
                  .backgroundColor(Color.Transparent).fontColor(this.themeText)
                  .border({ width: 1, color: this.themeDivider })
                  .borderRadius({ topLeft: 0, bottomLeft: 0, topRight: 24, bottomRight: 24 })
                  .margin({ left: -1 })
                  .onClick(() => {
                    if (this.highlightedSetting === '备份') this.highlightedSetting = '';
                    if (this.pendingSettingScroll === '备份') this.pendingSettingScroll = '';
                    this.openRestoreBackup();
                  })
              }.width('100%').padding(16)
                .backgroundColor(this.highlightedSetting === '备份' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('备份', area))
              if (this.exportStage === 'done') this.backupExportFeedback()
              Button({ type: ButtonType.Normal }) {
                Column({ space: 4 }) {
                  Text('自动备份频率').fontSize(16).fontColor(this.themeText).width('100%')
                  Text(this.backupIntervalLabel).fontSize(12).fontColor(this.themeSubtext).width('100%')
                  if (this.backupIntervalLabel !== '关闭') {
                    Text('系统调度，逾期会在返回应用时补做').fontSize(12).fontColor(this.themeSubtext).width('100%')
                  }
                  if (this.backupScheduleError) {
                    Text(this.backupScheduleError).fontSize(12).fontColor(this.themeSubtext).width('100%')
                  }
                }.alignItems(HorizontalAlign.Start).width('100%')
              }.width('100%').constraintSize({ minHeight: 56 }).padding(16)
                .backgroundColor(this.highlightedSetting === '自动备份频率' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('自动备份频率', area))
                .enabled(!this.backupScheduleBusy)
                .onClick(() => {
                  this.showSimpleChoiceDialog('自动备份频率', AUTOMATIC_BACKUP_LABELS, this.backupIntervalLabel,
                    (chosen: string) => { this.setAutomaticBackupInterval(chosen); });
                })
              Divider().color(this.themeDivider)
              Text('存储占用').fontSize(14).fontColor(this.themePrimary).width('100%')
                .padding({ left: 16, right: 16, top: 16, bottom: 6 })
              Column({ space: 4 }) {
                if (!this.storageLoading && this.storageTotal > 0) {
                  Text(this.storagePath).fontSize(14).fontWeight(600).fontColor(this.themeSubtext)
                    .wordBreak(WordBreak.BREAK_ALL)
                  Progress({ value: Math.max(0, Math.min(this.storageTotal, this.storageTotal - this.storageFree)),
                    total: this.storageTotal, type: ProgressType.Linear })
                    .width('100%').height(12).style({ strokeWidth: 12 }).color(this.themePrimary)
                    .borderRadius(8).clip(true).accessibilityText('已用存储空间')
                  Text(`${this.formatStorageBytes(this.storageFree)} / ${this.formatStorageBytes(this.storageTotal)}`)
                    .fontSize(12).fontColor(this.themeSubtext).opacity(0.78)
                    .accessibilityText(`可用空间 ${this.formatStorageBytes(this.storageFree)}，总空间 ${this.formatStorageBytes(this.storageTotal)}`)
                } else if (this.storageLoading) {
                  Row({ space: 8 }) {
                    LoadingProgress().width(28).height(28).accessibilityLevel('no')
                    Text('正在读取存储占用…').fontSize(13).fontColor(this.themeSubtext)
                  }.width('100%')
                } else {
                  Text('无法读取存储占用').fontSize(13).fontColor(this.themeSubtext)
                  Button('重试').buttonStyle(ButtonStyleMode.TEXTUAL)
                    .accessibilityText('重试读取存储占用').onClick(() => this.loadStorageUsage())
                }
              }.width('100%').alignItems(HorizontalAlign.Start).padding(16)
                .backgroundColor(this.highlightedSetting === '存储占用' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('存储占用', area))
              Button({ type: ButtonType.Normal }) {
                Column({ space: 4 }) {
                  Text('清理图片缓存').fontSize(16).fontColor(this.themeText).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(this.cacheSizeLabel()).fontSize(12).fontColor(this.themeSubtext)
                }.width('100%').alignItems(HorizontalAlign.Start)
              }.width('100%').constraintSize({ minHeight: 56 }).padding(16)
                .accessibilityText(`清理图片缓存，${this.cacheSizeLabel()}`)
                .backgroundColor(this.highlightedSetting === '清理图片缓存' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('清理图片缓存', area))
              .enabled(this.cacheBytes >= 0 && !this.clearingCache)
              .onClick(() => {
                if (this.cacheBytes === 0) {
                  this.getUIContext().getPromptAction().showToast({ message: '暂无图片缓存可清理' });
                  return;
                }
                this.clearImageCache();
              })
              if (this.cacheNotice.length > 0) {
                Text(this.cacheNotice).fontSize(13).fontColor(this.themeSubtext).width('100%')
                  .padding({ left: 16, right: 16, bottom: 16 })
                if (this.cacheBytes < 0) {
                  Button('重试读取图片缓存大小').buttonStyle(ButtonStyleMode.TEXTUAL)
                    .onClick(() => this.loadCacheSize(false))
                }
              }
              Row({ space: 16 }) {
                Column({ space: 4 }) {
                  Text('退出阅读时自动清理缓存').fontSize(16).fontColor(this.themeText)
                  Text('关闭阅读器时自动清理已缓存的临时章节图片').fontSize(12).fontColor(this.themeSubtext)
                }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                  .onClick(() => {
                    this.autoClearChapterCache = !this.autoClearChapterCache;
                    updatesPreferences.setCustomPreference('autoClearChapterCache', this.autoClearChapterCache);
                  })
                Toggle({ type: ToggleType.Switch, isOn: this.autoClearChapterCache })
                  .accessibilityText('退出阅读时自动清理缓存')
                  .onChange((enabled: boolean) => {
                    this.autoClearChapterCache = enabled;
                    updatesPreferences.setCustomPreference('autoClearChapterCache', enabled);
                  })
              }.width('100%').padding(16)
                .backgroundColor(this.highlightedSetting === '退出阅读时自动清理缓存' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('退出阅读时自动清理缓存', area))
              Divider().color(this.themeDivider)
              Text('导出').fontSize(14).fontColor(this.themePrimary).width('100%')
                .padding({ left: 16, right: 16, top: 16, bottom: 6 })
              Button({ type: ButtonType.Normal }) {
                Column({ space: 4 }) {
                  Text('导出书架列表 (CSV)').fontSize(16).fontColor(this.themeText).width('100%')
                  Text('将书架作品的标题、作者与画师以 CSV 格式复制到系统剪贴板').fontSize(12).fontColor(this.themeSubtext).width('100%')
                }.alignItems(HorizontalAlign.Start).width('100%')
              }.width('100%').constraintSize({ minHeight: 56 }).padding(16)
                .backgroundColor(this.highlightedSetting === '导出书架列表 (CSV)' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('导出书架列表 (CSV)', area))
                .onClick(() => { this.exportLibraryCsv(); })
              Divider().color(this.themeDivider)
              Text('本地漫画').fontSize(14).fontColor(this.themePrimary).width('100%')
                .padding({ left: 16, right: 16, top: 16, bottom: 6 })
              Column({ space: 10 }) {
                Text('导入 CBZ / 单图页 EPUB，或选取本地图片组成一部漫画')
                  .fontSize(12).fontColor(this.themeSubtext).width('100%')
                Row({ space: 8 }) {
                  Button('导入本地漫画归档', { type: ButtonType.Capsule })
                    .layoutWeight(1).height(40).fontSize(13)
                    .backgroundColor(this.themeCardBg).fontColor(this.themeText)
                    .enabled(!this.importingLocalComic)
                    .onClick(() => { this.importLocalComic(false); })
                  Button('选择本地图片', { type: ButtonType.Capsule })
                    .layoutWeight(1).height(40).fontSize(13)
                    .backgroundColor(this.themeCardBg).fontColor(this.themeText)
                    .enabled(!this.importingLocalComic)
                    .onClick(() => { this.selectLocalComicImages(); })
                }.width('100%')
                if (this.selectedLocalImages > 0) {
                  Row({ space: 8 }) {
                    Button(`导入已选 ${this.selectedLocalImages} 张图片`, { type: ButtonType.Capsule })
                      .layoutWeight(1).height(38).fontSize(13)
                      .backgroundColor(this.themePrimary).fontColor(this.themeOnPrimary)
                      .enabled(!this.importingLocalComic)
                      .onClick(() => { this.importLocalComic(true); })
                    Button('清空', { type: ButtonType.Capsule })
                      .height(38).fontSize(13)
                      .backgroundColor(this.themeCardBg).fontColor(this.themeSubtext)
                      .enabled(!this.importingLocalComic)
                      .onClick(() => {
                        localComicImportRuntime.cancelImages();
                        this.selectedLocalImages = 0;
                      })
                  }.width('100%')
                }
                if (this.localImportNotice.length > 0) {
                  Row({ space: 8 }) {
                    Text(this.localImportNotice).fontSize(12).fontColor(this.themeSubtext).layoutWeight(1)
                      .wordBreak(WordBreak.BREAK_WORD)
                    if (this.localImportBatchOpen) {
                      Button('关闭').buttonStyle(ButtonStyleMode.TEXTUAL).fontSize(12)
                        .onClick(() => {
                          this.localImportBatchOpen = false;
                          this.localImportNotice = '';
                        })
                    }
                  }.width('100%')
                }
              }.width('100%').padding({ left: 16, right: 16, top: 4, bottom: 16 })
                .backgroundColor(this.highlightedSetting === '本地漫画导入' ? this.settingHighlightColor : Color.Transparent)
                .onAreaChange((_: Area, area: Area) => this.scrollToSetting('本地漫画导入', area))

            }
            .width('100%')
            .backgroundColor(this.settingsSurface())
            .borderRadius(14)
          }
        }
        .width('100%')
        .padding({ left: this.section ? 16 : 0, right: this.section ? 16 : 0, top: this.section ? 16 : 0,
          bottom: (this.section ? 16 : 0) + (this.createBackupOpen ? 0 : this.bottomInset) })
      }
      .layoutWeight(this.inMoreSheet ? 0 : 1)
      .constraintSize({ maxHeight: this.inMoreSheet
        ? (this.createBackupOpen ? 'calc(100% - 128vp)' : 'calc(100% - 64vp)') : '100%' })
      .flexShrink(1)
      .width('100%')
      .align(Alignment.Top)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      .onClick(() => {
        if (!this.section && this.searchingSettings) this.getUIContext().getFocusController().clearFocus();
      })
      }
      if (this.createBackupOpen) {
        Divider().color(this.themeDivider)
        Row() {
          Button(this.exportStage === 'exporting' ? '正在创建…' : this.exportStage === 'error' ? '重试' : '创建',
            { type: ButtonType.Capsule })
            .width('100%').constraintSize({ minHeight: 48 })
            .fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.themeOnPrimary)
            .backgroundColor(this.themePrimary)
            .enabled(this.exportStage !== 'exporting' && canCreateBackupOptions(this.currentCreateBackupOptions()))
            .onClick(() => this.exportBackup())
        }.width('100%').padding({ left: 16, right: 16, top: 8, bottom: 8 + this.bottomInset })
      }
    }
    .width('100%')
    .height(this.inMoreSheet ? LayoutPolicy.wrapContent : '100%')
    .backgroundColor(this.settingsSurface())
  }

  build() {
    Row() {
      if (this.settingsNavigationWidth > 0 && !(this.createBackupOpen && this.exportStage === 'exporting') && !this.backupSchemaOpen &&
        !this.workerInfoOpen && !this.debugOpen) this.settingsNavigation()
      Stack({ alignContent: Alignment.Bottom }) {
        if (this.inMoreSheet && this.settingsNavigationWidth === 0) {
          ForEach([this.section], (section: string) => {
            Column() { this.settingsContent() }
              .width('100%')
              .visibility(this.repositoriesOpen ? Visibility.None : Visibility.Visible)
              .accessibilityLevel(this.repositoriesOpen ? 'no-hide-descendants' : 'auto')
              .transition(TransitionEffect.move(section ? TransitionEdge.END : TransitionEdge.START))
          }, (section: string) => section)
        } else {
          Column() { this.settingsContent() }.width('100%').height(this.inMoreSheet ? LayoutPolicy.wrapContent : '100%')
            .visibility(this.repositoriesOpen ? Visibility.None : Visibility.Visible)
            .accessibilityLevel(this.repositoriesOpen ? 'no-hide-descendants' : 'auto')
        }
        if (this.repositoriesOpen) {
          RuleRepositoryView({
            open: this.repositoriesOpen,
            managerOnly: true,
            inSheet: this.inMoreSheet,
            backHandlerKey: 'settingsExtensionRepository'
          })
        }
      }.layoutWeight(1).height(this.inMoreSheet ? LayoutPolicy.wrapContent : '100%')
    }.width('100%').height(this.inMoreSheet ? LayoutPolicy.wrapContent : LayoutPolicy.matchParent)
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.BOTTOM])
      .padding(this.sideCutoutInsets)
      .backgroundColor(this.settingsSurface())
      .onAreaChange((_: Area, area: Area) => {
        const width = Number(area.width);
        const height = Number(area.height);
        this.lastSettingsWidth = width;
        this.lastSettingsHeight = height;
        this.applySettingsLayout(width, height);
      })
  }
}
