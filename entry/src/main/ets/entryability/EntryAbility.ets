import { Configuration, ConfigurationConstant } from '@kit.AbilityKit';
import { commonEventManager } from '@kit.BasicServicesKit';
import UIAbility from '@ohos.app.ability.UIAbility';
import display from '@ohos.display';
import preferences from '@ohos.data.preferences';
import Window from '@ohos.window';
import { libraryRuntime, RETRY_LIBRARY_STARTUP_EVENT } from '../core/data/LibraryRuntime';
import { ArkDataLibraryRepository } from '../core/data/MihonDatabase';
import { recoverUnreferencedMangaCovers } from '../core/library/CustomMangaCover';
import {
  AppAppearanceTheme, applySystemColorMode, DEFAULT_APPEARANCE_THEME, publishThemeTokens, publishWindowMetrics,
  publishSystemTimeFormat, readAppAppearanceTheme, registerThemeWindow, unregisterThemeWindow
} from '../core/data/AppearancePreferences';
import { AppThemeMode, AppThemePreset, TabletUiMode } from '../core/data/ThemePalette';
import { appLock } from '../core/data/AppLock';
import { screenPrivacy } from '../core/data/ScreenPrivacy';
import connection from '@ohos.net.connection';
import { sourcePreferences } from '../core/data/SourcePreferences';
import { createLibraryUpdater, isDefaultNetworkWifi, updatesPreferences } from '../core/data/UpdatesPreferences';
import { imageRuntime } from '../core/reader/ImageRuntime';
import { sourceRuntime } from '../core/source/SourceRuntime';
import { manifestFilePickerRuntime } from '../core/extension/ManifestFilePicker';
import { backupFileReaderRuntime } from '../core/backup/BackupFileReader';
import { backupFileWriterRuntime } from '../core/backup/BackupFileWriter';
import { backupIntervalMs, getAutomaticBackupLabel, restoreAutomaticBackupSchedule, writeAutomaticBackup } from '../core/backup/AutomaticBackup';
import { BackgroundDownloadTask } from '../core/reader/BackgroundDownloadTask';
import { downloadRuntime } from '../core/reader/DownloadRuntime';
import { localComicImportRuntime } from '../core/reader/LocalComicImportRuntime';
import { LibraryUpdateOutcome } from '../core/data/LibraryUpdateRuntime';
import { runForegroundUpdateCheck } from '../core/data/ForegroundUpdateCheck';
import { UpdateCheckResult } from '../core/data/ForegroundUpdateCheck';

export default class EntryAbility extends UIAbility {
  private downloadNetwork?: connection.NetConnection;
  private backgroundDownloads?: BackgroundDownloadTask;
  private foreground: boolean = false;
  private foregroundUpdateEpoch: number = 0;
  private mainWindow?: Window.Window;
  private windowStage?: Window.WindowStage;
  private readonly stageChanged = (event: Window.WindowStageEventType): void => {
    if (event === Window.WindowStageEventType.PAUSED || event === Window.WindowStageEventType.INACTIVE) {
      appLock.setPreviewInactive(true);
    } else if (event === Window.WindowStageEventType.RESUMED || event === Window.WindowStageEventType.ACTIVE) {
      appLock.setPreviewInactive(false);
    }
  };
  private privacyReady: Promise<void> = Promise.resolve();
  private dataStartup?: Promise<void>;
  private timeFormatSubscriber?: commonEventManager.CommonEventSubscriber;
  private readonly avoidAreaChanged = (event: Window.AvoidAreaOptions): void => {
    if (event.type === Window.AvoidAreaType.TYPE_KEYBOARD) {
      AppStorage.setOrCreate<boolean>('appKeyboardVisible', event.area.bottomRect.height > 0);
    }
    if (event.type === Window.AvoidAreaType.TYPE_CUTOUT) this.updateSideCutout(event.area);
    if (event.type === Window.AvoidAreaType.TYPE_SYSTEM ||
      event.type === Window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR) this.updateSystemBarInsets();
  };

  private readonly windowSizeChanged = (size: Window.Size): void => {
    this.updateWindowMetricsFromSize(size.width, size.height);
  };

  private readonly systemDensityChanged = (density: number): void => {
    const win = this.mainWindow;
    if (!win) return;
    try {
      const rect = win.getWindowProperties().windowRect;
      this.updateWindowMetricsFromSize(rect.width, rect.height, density);
      this.updateSystemBarInsets(density);
      this.updateSideCutout(win.getWindowAvoidArea(Window.AvoidAreaType.TYPE_CUTOUT), density);
    } catch (_) {}
  };

  private windowDensity(currentDensity?: number): number {
    if (currentDensity !== undefined && currentDensity > 0) return currentDensity;
    try {
      const density = this.mainWindow?.getWindowDensityInfo().systemDensity ?? 0;
      if (density > 0) return density;
    } catch (_) {}
    try { return display.getDefaultDisplaySync().densityPixels || 1; }
    catch (_) { return 1; }
  }

  private updateSystemBarInsets(currentDensity?: number): void {
    if (!this.mainWindow) return;
    try {
      const density: number = this.windowDensity(currentDensity);
      const system = this.mainWindow.getWindowAvoidArea(Window.AvoidAreaType.TYPE_SYSTEM);
      const indicator = this.mainWindow.getWindowAvoidArea(Window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      AppStorage.setOrCreate<number>('appTopInset', system.topRect.height / density);
      AppStorage.setOrCreate<number>('appBottomInset',
        Math.max(system.bottomRect.height, indicator.bottomRect.height) / density);
    } catch (_) {}
  }

  private updateSideCutout(area: Window.AvoidArea, currentDensity?: number): void {
    try {
      const density: number = this.windowDensity(currentDensity);
      AppStorage.setOrCreate<Padding>('appSideCutoutInsets', {
        left: area.leftRect.width / density,
        right: area.rightRect.width / density
      });
    } catch (_) {}
  }

  private updateWindowMetricsFromSize(widthPx: number, heightPx: number, currentDensity?: number): void {
    try {
      const density: number = this.windowDensity(currentDensity);
      publishWindowMetrics(widthPx / density, heightPx / density);
    } catch (_) {
      publishWindowMetrics(360, 800);
    }
  }

  private observeDownloadNetwork(): void {
    this.publishReaderPreloadNetwork();
    try {
      const observer = connection.createNetConnection();
      this.downloadNetwork = observer;
      const refresh = (): void => {
        if (this.downloadNetwork !== observer) return;
        downloadRuntime.refreshNetwork();
        this.publishReaderPreloadNetwork();
      };
      observer.on('netLost', () => {
        if (this.downloadNetwork !== observer) return;
        downloadRuntime.networkRouteLost();
        this.publishReaderPreloadNetwork();
      });
      observer.on('netAvailable', refresh);
      observer.on('netCapabilitiesChange', refresh);
      observer.register((error) => {
        if (error && this.downloadNetwork === observer) this.downloadNetwork = undefined;
      });
    } catch (_) {
      this.downloadNetwork = undefined;
    }
  }

  private publishReaderPreloadNetwork(): void {
    AppStorage.setOrCreate<boolean>('appReaderPreloadNetwork', isDefaultNetworkWifi(true));
  }

  private readonly startAppData = (): void => {
    const backgroundDownloads = this.backgroundDownloads;
    if (!backgroundDownloads || this.dataStartup) return;
    AppStorage.setOrCreate<string>('appDataState', 'loading');
    this.dataStartup = libraryRuntime.initialize(this.context).then(() => sourceRuntime.initialize(this.context))
      .then(() => {
        if (this.backgroundDownloads !== backgroundDownloads) return;
        backupFileReaderRuntime.recoverUnreferencedStaged(Promise.resolve(libraryRuntime.getRepository()));
        void localComicImportRuntime.recoverInterruptedImports();
        void recoverUnreferencedMangaCovers(this.context.filesDir);
        backgroundDownloads.setForeground(this.foreground);
        downloadRuntime.setForeground(this.foreground);
        backgroundDownloads.start();
        void downloadRuntime.recover().catch((error: Error) => {
          console.error(`Download recovery failed: ${error.message}`);
        });
        AppStorage.setOrCreate<string>('appDataState', 'ready');
      }).catch((error: Error) => {
        if (this.backgroundDownloads !== backgroundDownloads) return;
        console.error(`App storage startup failed: ${error.message}`);
        this.dataStartup = undefined;
        AppStorage.setOrCreate<string>('appDataState', 'failed');
      });
  };

  onWindowStageCreate(windowStage: Window.WindowStage): void {
    this.windowStage = windowStage;
    try { windowStage.on('windowStageEvent', this.stageChanged); }
    catch (_) { console.warn('窗口焦点监听不可用，保留前后台保护'); }
    publishSystemTimeFormat();
    const privacyReady = preferences.getPreferences(this.context, { name: 'appearance' })
      .then((pref: preferences.Preferences) => pref.get('privacy_policy_accepted_v1', false))
      .catch((): boolean => false)
      .then((accepted: preferences.ValueType): void => {
        if (this.windowStage === windowStage) AppStorage.setOrCreate<boolean>('appPrivacyAccepted', accepted === true);
      });
    this.privacyReady = privacyReady;
    try {
      this.timeFormatSubscriber = commonEventManager.createSubscriberSync({
        events: [commonEventManager.Support.COMMON_EVENT_TIME_CHANGED, commonEventManager.Support.COMMON_EVENT_TIMEZONE_CHANGED,
          commonEventManager.Support.COMMON_EVENT_TIME_TICK, commonEventManager.Support.COMMON_EVENT_LOCALE_CHANGED]
      });
      commonEventManager.subscribe(this.timeFormatSubscriber, (error, data) => {
        if (!error) publishSystemTimeFormat(data.event === commonEventManager.Support.COMMON_EVENT_TIME_CHANGED);
      });
    } catch (_) {
      console.warn('Could not subscribe to system time changes.');
    }
    const themeReady = readAppAppearanceTheme(this.context).catch(() => DEFAULT_APPEARANCE_THEME)
      .then((theme: AppAppearanceTheme) => {
        if (this.windowStage !== windowStage) return;
        const systemDark: boolean = this.context.config?.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
        publishThemeTokens(theme, systemDark);
        applySystemColorMode(this.context, theme.themeMode);
      });
    sourcePreferences.configure(this.context);
    updatesPreferences.configure(this.context);
    imageRuntime.configure(this.context);
    localComicImportRuntime.configure(this.context.filesDir);
    // The download space precheck must probe a real directory on the volume
    // holding downloaded pages. See DownloadRuntime.freeSpace() for why an empty
    // path silently disabled the §14 low-space guard on API 26.
    downloadRuntime.configure(this.context.filesDir,
      () => AppStorage.get<boolean>('appPrivacyAccepted') === true && updatesPreferences.downloadNetworkAllowed(),
      () => updatesPreferences.downloadNetworkAbsent(), () => updatesPreferences.getDownloadNaming(),
      () => updatesPreferences.saveChaptersAsCBZ(), () => updatesPreferences.getReadDownloadDeletion());
    this.observeDownloadNetwork();
    const backgroundDownloads = new BackgroundDownloadTask(this.context);
    this.backgroundDownloads = backgroundDownloads;
    // Trim an oversized image cache left behind by a previous run, even if the
    // user never opens a page that would trigger eviction on write.
    imageRuntime.enforceCacheLimit().then((removed: number) => {
      if (removed > 0) console.info(`Image cache trimmed ${removed} file(s) at startup`);
    }).catch((error: Error) => console.error(`Image cache trim failed: ${error.message}`));
    manifestFilePickerRuntime.configure(this.context);
    backupFileReaderRuntime.configure(this.context);
    backupFileWriterRuntime.configure(this.context);
    this.context.eventHub.on(RETRY_LIBRARY_STARTUP_EVENT, this.startAppData);
    this.startAppData();
    windowStage.getMainWindow().then(async (mainWindow: Window.Window) => {
      if (this.windowStage !== windowStage) return;
      this.mainWindow = mainWindow;
      const rect = mainWindow.getWindowProperties().windowRect;
      this.updateWindowMetricsFromSize(rect.width, rect.height);
      mainWindow.on('avoidAreaChange', this.avoidAreaChanged);
      AppStorage.setOrCreate<boolean>('appKeyboardVisible',
        mainWindow.getWindowAvoidArea(Window.AvoidAreaType.TYPE_KEYBOARD).bottomRect.height > 0);
      this.updateSystemBarInsets();
      this.updateSideCutout(mainWindow.getWindowAvoidArea(Window.AvoidAreaType.TYPE_CUTOUT));
      mainWindow.on('windowSizeChange', this.windowSizeChanged);
      try { mainWindow.on('systemDensityChange', this.systemDensityChanged); } catch (_) {}
      mainWindow.setPreferredOrientation(Window.Orientation.AUTO_ROTATION).catch((error: Error) => {
        console.error(`Orientation setup failed: ${error.message}`);
      });
      await screenPrivacy.attach(this.context, mainWindow, updatesPreferences.incognitoMode());
    }).catch((error: Error) => {
      if (this.windowStage === windowStage) console.error(`Main window setup failed: ${error.message}`);
    }).then(async () => {
      await themeReady;
      await privacyReady;
      if (this.windowStage !== windowStage) return;
      await appLock.initialize(this.context);
      if (this.windowStage !== windowStage) return;
      windowStage.loadContent('pages/MainPage', (err) => {
        if (this.windowStage !== windowStage) return;
        if (err.code) {
          console.error(`Failed to load MainPage: ${JSON.stringify(err)}`);
        } else {
          if (this.mainWindow) registerThemeWindow(this.mainWindow);
          appLock.setWindowReady(true);
        }
      });
    });
  }

  /**
   * Opt-in foreground library-update check (design §9 / §97). This is NOT a
   * background task: it runs only when the user has enabled the switch and only
   * on a real foreground event, throttled by the last successful check. A
   * disabled switch or a recent success does no network work at all.
   */
  onForeground(): void {
    this.foreground = true;
    const updateEpoch = ++this.foregroundUpdateEpoch;
    publishSystemTimeFormat(true);
    this.publishReaderPreloadNetwork();
    AppStorage.setOrCreate<boolean>('appForeground', true);
    appLock.onForeground();
    restoreAutomaticBackupSchedule(this.context).catch(() => { console.warn('Honya automatic backup schedule could not be restored'); });
    this.privacyReady.then(async (): Promise<UpdateCheckResult | undefined> => {
      if (!this.foreground) return undefined;
      const startup = this.dataStartup;
      await startup;
      if (!this.foreground || this.dataStartup !== startup || AppStorage.get<string>('appDataState') !== 'ready') return undefined;
      await libraryRuntime.getDatabase()?.recoverClosedStore(this.context);
      if (!this.foreground || this.dataStartup !== startup) return undefined;
      this.backgroundDownloads?.setForeground(true);
      downloadRuntime.setForeground(true);
      if (AppStorage.get<boolean>('appPrivacyAccepted') !== true) return undefined;
      void libraryRuntime.retryReaderProgress();
      const repository = libraryRuntime.getRepository();
      if (repository instanceof ArkDataLibraryRepository) {
        getAutomaticBackupLabel(this.context).then((label: string) =>
          writeAutomaticBackup(this.context, repository, backupIntervalMs(label), () => this.foreground)
        ).catch(() => { console.warn('Honya foreground backup could not finish'); });
      }
      await sourceRuntime.waitUntilReady();
      const sameForeground = (): boolean => this.foreground && updateEpoch === this.foregroundUpdateEpoch &&
        this.dataStartup === startup;
      if (!sameForeground()) return undefined;
      return runForegroundUpdateCheck(repository,
        async (allowed): Promise<LibraryUpdateOutcome[]> => (await createLibraryUpdater(repository)).check(undefined, undefined, allowed),
        Date.now(), async (): Promise<boolean> => {
          if (!sameForeground() || !(await repository.getUpdateSchedule()).enabled || !sameForeground()) return false;
          return await updatesPreferences.automaticLibraryUpdateAllowed() && sameForeground();
        });
    }).then((result: UpdateCheckResult | undefined) => {
      if (result && (result.completed || result.newChapters > 0)) {
        const revision = AppStorage.get<number>('foregroundLibraryUpdateRevision') ?? 0;
        AppStorage.setOrCreate<number>('foregroundLibraryUpdateRevision', revision + 1);
      }
      if (result?.attempted) {
        const state: string = result.completed ? 'completed' : result.paused ? 'paused' : 'failed';
        console.info(`Foreground library update: ${state} — ${result.summary || result.reason}`);
      }
    }).catch((error: Error) => {
      // Never surface a modal or fabricate success; the next foreground retries.
      console.error(`Foreground library update skipped: ${error.message}`);
    });
  }

  onBackground(): void {
    this.foreground = false;
    AppStorage.setOrCreate<boolean>('appForeground', false);
    this.backgroundDownloads?.setForeground(false);
    appLock.onBackground();
    downloadRuntime.setForeground(false);
  }

  onMemoryLevel(): void {
    imageRuntime.releaseArchive();
  }

  onWindowStageDestroy(): void {
    imageRuntime.releaseArchive();
    try { this.windowStage?.off('windowStageEvent', this.stageChanged); } catch (_) {}
    this.windowStage = undefined;
    appLock.setPreviewInactive(false);
    this.context.eventHub.off(RETRY_LIBRARY_STARTUP_EVENT, this.startAppData);
    this.dataStartup = undefined;
    if (this.timeFormatSubscriber) {
      try { commonEventManager.unsubscribe(this.timeFormatSubscriber); } catch (_) {}
      this.timeFormatSubscriber = undefined;
    }
    try { this.mainWindow?.off('windowSizeChange', this.windowSizeChanged); } catch (_) {}
    try { this.mainWindow?.off('systemDensityChange', this.systemDensityChanged); } catch (_) {}
    try { this.mainWindow?.off('avoidAreaChange', this.avoidAreaChanged); } catch (_) {}
    this.mainWindow = undefined;
    unregisterThemeWindow();
    this.backgroundDownloads?.dispose();
    this.backgroundDownloads = undefined;
    const observer = this.downloadNetwork;
    this.downloadNetwork = undefined;
    try { observer?.unregister(() => {}); } catch (_) {}

    appLock.setWindowReady(false);
    screenPrivacy.detach();
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    const systemDark: boolean = newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    const current: AppAppearanceTheme = {
      themeMode: (AppStorage.get<string>('appThemeMode') as AppThemeMode) ?? DEFAULT_APPEARANCE_THEME.themeMode,
      appTheme: (AppStorage.get<string>('appThemePreset') as AppThemePreset) ?? DEFAULT_APPEARANCE_THEME.appTheme,
      themeDarkAmoled: AppStorage.get<boolean>('appThemeAmoled') === true,
      tabletUiMode: (AppStorage.get<string>('appTabletUiMode') as TabletUiMode) ?? DEFAULT_APPEARANCE_THEME.tabletUiMode,
      imagesInDescription: AppStorage.get<boolean>('appImagesInDescription') !== false
    };
    publishThemeTokens(current, systemDark);
  }
}
