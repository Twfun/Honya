import { Configuration, ConfigurationConstant } from '@kit.AbilityKit';
import UIAbility from '@ohos.app.ability.UIAbility';
import display from '@ohos.display';
import Window from '@ohos.window';
import { libraryRuntime } from '../core/data/LibraryRuntime';
import {
  AppAppearanceTheme, applySystemColorMode, DEFAULT_APPEARANCE_THEME, publishThemeTokens, publishWindowMetrics,
  readAppAppearanceTheme, registerThemeWindow, unregisterThemeWindow
} from '../core/data/AppearancePreferences';
import { AppThemeMode, AppThemePreset, TabletUiMode } from '../core/data/ThemePalette';
import { appLock } from '../core/data/AppLock';
import { screenPrivacy } from '../core/data/ScreenPrivacy';
import connection from '@ohos.net.connection';
import { sourcePreferences } from '../core/data/SourcePreferences';
import { createLibraryUpdater, updatesPreferences } from '../core/data/UpdatesPreferences';
import { imageRuntime } from '../core/reader/ImageRuntime';
import { sourceRuntime } from '../core/source/SourceRuntime';
import { manifestFilePickerRuntime } from '../core/extension/ManifestFilePicker';
import { backupFileReaderRuntime } from '../core/backup/BackupFileReader';
import { backupFileWriterRuntime } from '../core/backup/BackupFileWriter';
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
  private mainWindow?: Window.Window;
  private readonly avoidAreaChanged = (event: Window.AvoidAreaOptions): void => {
    if (event.type === Window.AvoidAreaType.TYPE_KEYBOARD) {
      AppStorage.setOrCreate<boolean>('appKeyboardVisible', event.area.bottomRect.height > 0);
    }
    if (event.type === Window.AvoidAreaType.TYPE_CUTOUT) this.updateSideCutout(event.area);
    if (event.type === Window.AvoidAreaType.TYPE_SYSTEM ||
      event.type === Window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR) this.updateSystemBarInsets();
  };

  private updateSystemBarInsets(): void {
    if (!this.mainWindow) return;
    const density: number = display.getDefaultDisplaySync().densityPixels || 1;
    const system = this.mainWindow.getWindowAvoidArea(Window.AvoidAreaType.TYPE_SYSTEM);
    const indicator = this.mainWindow.getWindowAvoidArea(Window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
    AppStorage.setOrCreate<number>('appTopInset', system.topRect.height / density);
    AppStorage.setOrCreate<number>('appBottomInset',
      Math.max(system.bottomRect.height, indicator.bottomRect.height) / density);
  }

  private updateSideCutout(area: Window.AvoidArea): void {
    const density: number = display.getDefaultDisplaySync().densityPixels || 1;
    AppStorage.setOrCreate<Padding>('appSideCutoutInsets', {
      left: area.leftRect.width / density,
      right: area.rightRect.width / density
    });
  }

  private updateWindowMetricsFromSize(widthPx: number, heightPx: number): void {
    try {
      const density: number = display.getDefaultDisplaySync().densityPixels || 1;
      publishWindowMetrics(widthPx / density, heightPx / density);
    } catch (_) {
      publishWindowMetrics(360, 800);
    }
  }

  private observeDownloadNetwork(): void {
    try {
      const observer = connection.createNetConnection();
      this.downloadNetwork = observer;
      observer.on('netLost', () => { if (this.downloadNetwork === observer) downloadRuntime.networkRouteLost(); });
      observer.on('netAvailable', () => { if (this.downloadNetwork === observer) downloadRuntime.refreshNetwork(); });
      observer.register((error) => {
        if (error && this.downloadNetwork === observer) this.downloadNetwork = undefined;
      });
    } catch (_) {
      this.downloadNetwork = undefined;
    }
  }

  onWindowStageCreate(windowStage: Window.WindowStage): void {
    const themeReady = readAppAppearanceTheme(this.context).catch(() => DEFAULT_APPEARANCE_THEME)
      .then((theme: AppAppearanceTheme) => {
        const systemDark: boolean = this.context.config?.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
        publishThemeTokens(theme, systemDark);
        applySystemColorMode(this.context, theme.themeMode);
      });
    sourcePreferences.configure(this.context);
    updatesPreferences.configure(this.context);
    screenPrivacy.setGlobalIncognito(updatesPreferences.incognitoMode()).catch(() => {});
    imageRuntime.configure(this.context);
    localComicImportRuntime.configure(this.context.filesDir);
    // The download space precheck must probe a real directory on the volume
    // holding downloaded pages. See DownloadRuntime.freeSpace() for why an empty
    // path silently disabled the §14 low-space guard on API 26.
    downloadRuntime.configure(this.context.filesDir, () => updatesPreferences.downloadNetworkAllowed(),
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
    libraryRuntime.initialize(this.context).then(() => sourceRuntime.initialize(this.context)).then(() => {
      if (this.backgroundDownloads === backgroundDownloads) {
        backgroundDownloads.setForeground(this.foreground);
        backgroundDownloads.start();
      }
      return downloadRuntime.recover();
    }).catch((error: Error) => {
      console.error(`Database init failed: ${error.message}`);
    });
    windowStage.getMainWindow().then(async (mainWindow: Window.Window) => {
      this.mainWindow = mainWindow;
      const rect = mainWindow.getWindowProperties().windowRect;
      this.updateWindowMetricsFromSize(rect.width, rect.height);
      mainWindow.on('avoidAreaChange', this.avoidAreaChanged);
      AppStorage.setOrCreate<boolean>('appKeyboardVisible',
        mainWindow.getWindowAvoidArea(Window.AvoidAreaType.TYPE_KEYBOARD).bottomRect.height > 0);
      this.updateSystemBarInsets();
      this.updateSideCutout(mainWindow.getWindowAvoidArea(Window.AvoidAreaType.TYPE_CUTOUT));
      mainWindow.on('windowSizeChange', (size: Window.Size) => {
        this.updateWindowMetricsFromSize(size.width, size.height);
      });
      mainWindow.setPreferredOrientation(Window.Orientation.AUTO_ROTATION).catch((error: Error) => {
        console.error(`Orientation setup failed: ${error.message}`);
      });
      await screenPrivacy.attach(this.context, mainWindow);
    }).catch((error: Error) => {
      console.error(`Main window setup failed: ${error.message}`);
    }).then(async () => {
      await themeReady;
      await appLock.initialize(this.context);
      windowStage.loadContent('pages/MainPage', (err) => {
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
    this.backgroundDownloads?.setForeground(true);
    appLock.onForeground();
    downloadRuntime.setForeground(true);
    libraryRuntime.waitUntilReady().then(() => sourceRuntime.waitUntilReady()).then(() => {
      const repository = libraryRuntime.getRepository();
      return runForegroundUpdateCheck(repository, async (): Promise<LibraryUpdateOutcome[]> => (await createLibraryUpdater(repository)).check(), Date.now());
    }).then((result: UpdateCheckResult) => {
      if (result.attempted) {
        const state: string = result.completed ? 'completed' : (result.summary ? 'recorded (all failed, will retry)' : 'failed');
        console.info(`Foreground library update: ${state} — ${result.summary || result.reason}`);
      }
    }).catch((error: Error) => {
      // Never surface a modal or fabricate success; the next foreground retries.
      console.error(`Foreground library update skipped: ${error.message}`);
    });
  }

  onBackground(): void {
    this.foreground = false;
    this.backgroundDownloads?.setForeground(false);
    appLock.onBackground();
    downloadRuntime.setForeground(false);
  }

  onWindowStageDestroy(): void {
    try { this.mainWindow?.off('windowSizeChange'); } catch (_) {}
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
