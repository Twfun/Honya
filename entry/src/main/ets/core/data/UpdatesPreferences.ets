import { batteryInfo, BusinessError } from '@kit.BasicServicesKit';
import { notificationManager } from '@kit.NotificationKit';
import { Context, common } from '@kit.AbilityKit';
import preferences from '@ohos.data.preferences';
import { PreferenceStore } from '../platform/PreferenceStore';
import connection from '@ohos.net.connection';
import { LibraryRepository } from '../library/LibraryRepository';
import { LibraryCategory } from '../domain/Models';
import { libraryRuntime } from './LibraryRuntime';
import { downloadRuntime } from '../reader/DownloadRuntime';
import { DownloadNamingOptions } from '../reader/DownloadNaming';
import { AutoDownloadScope, libraryUpdateNotificationText, LibraryUpdateOptions, LibraryUpdateOutcome, LibraryUpdateRuntime } from './LibraryUpdateRuntime';

const HIDE_EXCLUDED_SCANLATORS: string = 'hideExcludedScanlators';
const AUTO_DOWNLOAD_NEW_CHAPTERS: string = 'autoDownloadNewChapters';
const DOWNLOAD_SKIP_READ: string = 'download_new_unread_chapters_only';
const DOWNLOAD_CATEGORY_SCOPE: string = 'download_new_category_scope';
const WIFI_ONLY_DOWNLOADS: string = 'wifiOnlyDownloads';
export const DOWNLOAD_AHEAD_AMOUNTS: number[] = [0, 2, 3, 5, 10];
const AUTO_DOWNLOAD_WHILE_READING: string = 'auto_download_while_reading';
const REMOVE_AFTER_MARK_READ: string = 'pref_remove_after_marked_as_read_key';
const REMOVE_AFTER_READ_SLOTS: string = 'remove_after_read_slots';
const REMOVE_BOOKMARKED: string = 'pref_remove_bookmarked';
const REMOVE_EXCLUDE_CATEGORIES: string = 'remove_exclude_categories';

export interface ReadDownloadDeletion {
  readonly afterMarkedRead: boolean;
  readonly afterReadSlots: number;
  readonly allowBookmarked: boolean;
  readonly excludedCategories: string[];
}

const SAVE_CHAPTER_AS_CBZ: string = 'save_chapter_as_cbz';
const DOWNLOAD_PARALLEL_SOURCES: string = 'download_parallel_source_limit';
const DOWNLOAD_PARALLEL_PAGES: string = 'download_parallel_page_limit';
const HIDE_NOTIFICATION_CONTENT: string = 'hideNotificationContent';
const UPDATE_MANGA_TITLES: string = 'pref_update_library_manga_titles';
const DEFAULT_LIBRARY_CATEGORY: string = 'default_category';
const DOWNLOAD_ASCII_NAMES: string = 'disallow_non_ascii_filenames';
const DOWNLOAD_CHAPTER_HASH: string = 'pref_enable_chapter_name_hash';
const INCOGNITO_MODE: string = 'incognito_mode';
const TOTAL_READ_DURATION_MS: string = 'total_read_duration_ms';
const LIBRARY_UPDATE_NOTIFICATION_ID: number = 1042;
const LIBRARY_UPDATE_NOTIFICATION_LABEL: string = 'library-chapter-updates';
export const LIBRARY_UPDATE_DEVICE_OPTIONS: string[] = ['仅在连接 Wi-Fi 时', '充电时'];
export const LIBRARY_UPDATE_SKIP_OPTIONS: string[] = ['跳过有未读章节的作品', '跳过未开始阅读的作品', '跳过已完结作品'];

export function isDefaultNetworkWifi(allowEthernet: boolean = false): boolean {
  try {
    const network = connection.getDefaultNetSync();
    if (network.netId <= 0) return false;
    const bearers = connection.getNetCapabilitiesSync(network).bearerTypes;
    return bearers.includes(connection.NetBearType.BEARER_WIFI) ||
      (allowEthernet && bearers.includes(connection.NetBearType.BEARER_ETHERNET) &&
        !bearers.includes(connection.NetBearType.BEARER_CELLULAR));
  } catch (_) {
    return false;
  }
}

class UpdatesPreferences {
  private context?: Context;
  private wifiOnly: boolean = true;
  private parallelSources: number = 5;
  private parallelPages: number = 5;
  private incognito: boolean = false;
  private notificationWork: Promise<void> = Promise.resolve();
  private readDurationWork: Promise<void> = Promise.resolve();

  configure(context: Context): void {
    this.context = context;
    try {
      const store = preferences.getPreferencesSync(context, { name: 'updates' });
      this.wifiOnly = store.getSync(WIFI_ONLY_DOWNLOADS, true) === true;
      this.incognito = store.getSync(INCOGNITO_MODE, false) === true;
      const sources = store.getSync(DOWNLOAD_PARALLEL_SOURCES, 5);
      const pages = store.getSync(DOWNLOAD_PARALLEL_PAGES, 5);
      this.parallelSources = typeof sources === 'number' && Number.isInteger(sources) && sources >= 1 && sources <= 10
        ? sources : 5;
      this.parallelPages = typeof pages === 'number' && Number.isInteger(pages) && pages >= 1 && pages <= 15
        ? pages : 5;
      AppStorage.setOrCreate('pref_showUpdatesCountBadge', store.getSync('showUpdatesCountBadge', false) === true);
      AppStorage.setOrCreate('pref_hideMissingChapters', store.getSync('hideMissingChapters', false) === true);
      AppStorage.setOrCreate('pref_categorizedDisplaySettings', store.getSync('categorizedDisplaySettings', true) === true);
      const startSwipe = store.getSync('chapterSwipeStartAction', '标为已读/未读');
      const endSwipe = store.getSync('chapterSwipeEndAction', '切换书签');
      AppStorage.setOrCreate('pref_chapterSwipeStartAction', typeof startSwipe === 'string' ? startSwipe : '标为已读/未读');
      AppStorage.setOrCreate('pref_chapterSwipeEndAction', typeof endSwipe === 'string' ? endSwipe : '切换书签');
    } catch (_) {
      this.wifiOnly = true;
      this.incognito = false;
    }
    AppStorage.setOrCreate('incognitoMode', this.incognito);
    downloadRuntime.setParallelLimits(this.parallelSources, this.parallelPages);
  }

  incognitoMode(): boolean { return this.incognito; }

  async getIncognitoMode(): Promise<boolean> {
    try {
      const store = await this.store();
      this.incognito = await store.get(INCOGNITO_MODE, this.incognito) === true;
    } catch (_) {
      // Keep configured value when preferences haven't finished initializing.
    }
    AppStorage.setOrCreate('incognitoMode', this.incognito);
    return this.incognito;
  }

  async setIncognitoMode(enabled: boolean): Promise<void> {
    const store = await this.store();
    await store.put(INCOGNITO_MODE, enabled);
    await store.flush();
    this.incognito = enabled;
    AppStorage.setOrCreate('incognitoMode', enabled);
  }

  async getTotalReadDurationMs(): Promise<number> {
    const store = await this.store();
    const raw = await store.get(TOTAL_READ_DURATION_MS, 0);
    return typeof raw === 'number' && Number.isFinite(raw) && raw > 0 ? Math.floor(raw) : 0;
  }

  async addReadDurationMs(deltaMs: number): Promise<void> {
    if (!Number.isFinite(deltaMs) || deltaMs <= 0) return;
    const clamped = Math.min(Math.floor(deltaMs), 12 * 3600 * 1000);
    if (clamped <= 0) return;
    const operation = this.readDurationWork.then(async (): Promise<void> => {
      const store = await this.store();
      const current = await store.get(TOTAL_READ_DURATION_MS, 0);
      const prev = typeof current === 'number' && Number.isFinite(current) && current > 0 ? Math.floor(current) : 0;
      await store.put(TOTAL_READ_DURATION_MS, prev + clamped);
      await store.flush();
    });
    this.readDurationWork = operation.catch(() => {});
    await operation;
  }

  wifiOnlyDownloads(): boolean { return this.wifiOnly; }

  downloadNetworkAllowed(): boolean {
    return !this.wifiOnly || isDefaultNetworkWifi();
  }

  downloadNetworkAbsent(): boolean {
    try {
      return connection.getDefaultNetSync().netId === 0;
    } catch (_) {
      return false;
    }
  }

  async setWifiOnlyDownloads(enabled: boolean): Promise<void> {
    const store = await this.store();
    await store.put(WIFI_ONLY_DOWNLOADS, enabled);
    await store.flush();
    this.wifiOnly = enabled;
    downloadRuntime.refreshNetwork();
  }

  async getReadDownloadDeletion(): Promise<ReadDownloadDeletion> {
    const store = await this.store();
    const slots = await store.get(REMOVE_AFTER_READ_SLOTS, -1);
    const excludedCategories = JSON.parse(String(await store.get(REMOVE_EXCLUDE_CATEGORIES, '[]'))) as string[];
    const currentIds = await this.currentDownloadCategoryIds(excludedCategories);
    if (currentIds.length !== excludedCategories.length) {
      await this.repairDownloadCategoryPreference(store, REMOVE_EXCLUDE_CATEGORIES, JSON.stringify(currentIds));
    }
    return {
      afterMarkedRead: await store.get(REMOVE_AFTER_MARK_READ, false) === true,
      afterReadSlots: typeof slots === 'number' && Number.isInteger(slots) && slots >= -1 && slots <= 4 ? slots : -1,
      allowBookmarked: await store.get(REMOVE_BOOKMARKED, false) === true,
      excludedCategories: currentIds
    };
  }

  async setReadDownloadDeletion(setting: 'marked' | 'slots' | 'bookmarks' | 'categories',
    value: boolean | number | string): Promise<void> {
    const store = await this.store();
    const key = setting === 'marked' ? REMOVE_AFTER_MARK_READ : setting === 'slots' ? REMOVE_AFTER_READ_SLOTS :
      setting === 'bookmarks' ? REMOVE_BOOKMARKED : REMOVE_EXCLUDE_CATEGORIES;
    await store.put(key, value);
    await store.flush();
  }

  async getDownloadAheadAmount(): Promise<number> {
    const value = await (await this.store()).get(AUTO_DOWNLOAD_WHILE_READING, 0);
    return typeof value === 'number' && DOWNLOAD_AHEAD_AMOUNTS.includes(value) ? value : 0;
  }

  async setDownloadAheadAmount(value: number): Promise<void> {
    const store = await this.store();
    await store.put(AUTO_DOWNLOAD_WHILE_READING, value);
    await store.flush();
  }

  async saveChaptersAsCBZ(): Promise<boolean> {
    return await (await this.store()).get(SAVE_CHAPTER_AS_CBZ, true) === true;
  }

  async setSaveChaptersAsCBZ(enabled: boolean): Promise<void> {
    const store = await this.store();
    await store.put(SAVE_CHAPTER_AS_CBZ, enabled);
    await store.flush();
  }

  parallelSourceLimit(): number { return this.parallelSources; }

  parallelPageLimit(): number { return this.parallelPages; }

  async setDownloadParallelLimit(sources: boolean, limit: number): Promise<void> {
    if (!Number.isInteger(limit) || limit < 1 || limit > (sources ? 10 : 15)) {
      throw new Error('下载并发数超出范围');
    }
    const store = await this.store();
    await store.put(sources ? DOWNLOAD_PARALLEL_SOURCES : DOWNLOAD_PARALLEL_PAGES, limit);
    await store.flush();
    if (sources) {
      this.parallelSources = limit;
    } else {
      this.parallelPages = limit;
    }
    downloadRuntime.setParallelLimits(this.parallelSources, this.parallelPages);
  }

  private async store(): Promise<PreferenceStore> {
    const context = this.context;
    if (!context) throw new Error('更新页设置尚未初始化');
    return PreferenceStore.open(context, 'updates');
  }

  async getUpdateMangaTitles(): Promise<boolean> {
    return await (await this.store()).get(UPDATE_MANGA_TITLES, false) === true;
  }

  async getDefaultCategory(): Promise<string> {
    const value = await (await this.store()).get(DEFAULT_LIBRARY_CATEGORY, '-1');
    return typeof value === 'string' ? value : '-1';
  }

  async saveDefaultCategory(value: string): Promise<void> {
    const store = await this.store();
    await store.put(DEFAULT_LIBRARY_CATEGORY, value);
    await store.flush();
  }

  async setUpdateMangaTitles(enabled: boolean): Promise<void> {
    const store = await this.store();
    await store.put(UPDATE_MANGA_TITLES, enabled);
    await store.flush();
  }

  async getDownloadNaming(): Promise<DownloadNamingOptions> {
    const store = await this.store();
    return {
      asciiOnly: await store.get(DOWNLOAD_ASCII_NAMES, false) === true,
      chapterHash: await store.get(DOWNLOAD_CHAPTER_HASH, false) === true
    };
  }

  async setDownloadNaming(asciiOnly: boolean, enabled: boolean): Promise<void> {
    const store = await this.store();
    await store.put(asciiOnly ? DOWNLOAD_ASCII_NAMES : DOWNLOAD_CHAPTER_HASH, enabled);
    await store.flush();
  }

  async getHideNotificationContent(): Promise<boolean> {
    return await (await this.store()).get(HIDE_NOTIFICATION_CONTENT, false) === true;
  }

  async isNotificationEnabled(): Promise<boolean> {
    try { return await notificationManager.isNotificationEnabled(); }
    catch (error) { throw error instanceof Error ? error : new Error('无法读取通知状态'); }
  }

  async openNotificationSettings(context: common.UIAbilityContext): Promise<void> {
    try { await notificationManager.openNotificationSettingsWithResult(context); }
    catch (error) { throw error instanceof Error ? error : new Error('无法打开通知设置'); }
  }

  async setHideNotificationContent(hidden: boolean): Promise<void> {
    await this.queueNotificationWork(async () => {
      const store = await this.store();
      await store.put(HIDE_NOTIFICATION_CONTENT, hidden);
      await store.flush();
      if (!hidden) return;
      try {
        await notificationManager.cancel(LIBRARY_UPDATE_NOTIFICATION_ID, LIBRARY_UPDATE_NOTIFICATION_LABEL);
      } catch (error) {
        const failure = error as BusinessError;
        if (failure.code !== 1600007) throw new Error('隐藏设置已保存，现有书架更新通知未能撤回');
      }
    });
  }

  publishLibraryUpdates(outcomes: LibraryUpdateOutcome[]): Promise<void> {
    if (!outcomes.some((outcome: LibraryUpdateOutcome): boolean => outcome.newChapters > 0)) return Promise.resolve();
    return this.queueNotificationWork(async () => {
      if (!await this.isNotificationEnabled()) return;
      const hidden = await this.getHideNotificationContent().catch(() => true);
      const text = libraryUpdateNotificationText(outcomes, hidden);
      if (!text) return;
      await notificationManager.publish({
        id: LIBRARY_UPDATE_NOTIFICATION_ID,
        label: LIBRARY_UPDATE_NOTIFICATION_LABEL,
        notificationSlotType: notificationManager.SlotType.CONTENT_INFORMATION,
        content: {
          notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
          normal: { title: '发现新章节', text }
        }
      });
    });
  }

  private queueNotificationWork(work: () => Promise<void>): Promise<void> {
    const result = this.notificationWork.then(work);
    this.notificationWork = result.catch(() => {});
    return result;
  }

  async getMarkExistingDuplicatesRead(): Promise<boolean> {
    const store = await this.store();
    return await store.get('markExistingDuplicatesRead', false) === true;
  }

  async setMarkExistingDuplicatesRead(enabled: boolean): Promise<void> {
    const store = await this.store();
    await store.put('markExistingDuplicatesRead', enabled);
    await store.flush();
  }

  async getHideExcludedScanlators(): Promise<boolean> {
    const store = await this.store();
    return await store.get(HIDE_EXCLUDED_SCANLATORS, false) === true;
  }

  async setHideExcludedScanlators(hidden: boolean): Promise<void> {
    const store = await this.store();
    await store.put(HIDE_EXCLUDED_SCANLATORS, hidden);
    await store.flush();
  }

  async getAutoDownloadScope(): Promise<AutoDownloadScope> {
    const store = await this.store();
    const categories = JSON.parse(String(await store.get(DOWNLOAD_CATEGORY_SCOPE, '{"include":[],"exclude":[]}'))) as AutoDownloadScope;
    const ids = new Set<string>(await this.currentDownloadCategoryIds(categories.include.concat(categories.exclude)));
    const scope: AutoDownloadScope = {
      skipReadNumbers: await store.get(DOWNLOAD_SKIP_READ, false) === true,
      include: categories.include.filter((id: string): boolean => ids.has(id)),
      exclude: categories.exclude.filter((id: string): boolean => ids.has(id))
    };
    if (scope.include.length !== categories.include.length || scope.exclude.length !== categories.exclude.length) {
      await this.repairDownloadCategoryPreference(store, DOWNLOAD_CATEGORY_SCOPE, JSON.stringify(scope));
    }
    return scope;
  }

  private async currentDownloadCategoryIds(ids: string[]): Promise<string[]> {
    if (ids.every((id: string): boolean => id === '0')) return ids;
    await libraryRuntime.waitUntilReady();
    if (!libraryRuntime.getDatabase()) return ids;
    const categories = await libraryRuntime.getRepository().listCategories();
    const current = new Set<string>(categories.map((category: LibraryCategory): string => category.id));
    current.add('0');
    return ids.filter((id: string): boolean => current.has(id));
  }

  private async repairDownloadCategoryPreference(store: PreferenceStore, key: string, value: string): Promise<void> {
    try {
      await store.put(key, value);
      await store.flush();
    } catch (_) {
      console.warn('Download category preference repair could not be saved');
    }
  }

  async setAutoDownloadSkipReadNumbers(enabled: boolean): Promise<void> {
    const store = await this.store();
    await store.put(DOWNLOAD_SKIP_READ, enabled);
    await store.flush();
  }

  async setAutoDownloadCategories(include: string[], exclude: string[]): Promise<void> {
    const store = await this.store();
    const scope: AutoDownloadScope = { skipReadNumbers: false, include, exclude };
    await store.put(DOWNLOAD_CATEGORY_SCOPE, JSON.stringify(scope));
    await store.flush();
  }

  async removeDownloadCategory(categoryId: string): Promise<void> {
    const store = await this.store();
    const scope = JSON.parse(String(await store.get(DOWNLOAD_CATEGORY_SCOPE, '{"include":[],"exclude":[]}'))) as AutoDownloadScope;
    const protectedIds = JSON.parse(String(await store.get(REMOVE_EXCLUDE_CATEGORIES, '[]'))) as string[];
    if (scope.include.includes(categoryId) || scope.exclude.includes(categoryId)) {
      const updated: AutoDownloadScope = {
        skipReadNumbers: false,
        include: scope.include.filter((id: string): boolean => id !== categoryId),
        exclude: scope.exclude.filter((id: string): boolean => id !== categoryId)
      };
      await store.put(DOWNLOAD_CATEGORY_SCOPE, JSON.stringify(updated));
    }
    if (protectedIds.includes(categoryId)) {
      await store.put(REMOVE_EXCLUDE_CATEGORIES, JSON.stringify(protectedIds.filter((id: string): boolean => id !== categoryId)));
    }
    await store.flush();
  }

  async getAutoDownloadNewChapters(): Promise<boolean> {
    const store = await this.store();
    return await store.get(AUTO_DOWNLOAD_NEW_CHAPTERS, false) === true;
  }

  async setAutoDownloadNewChapters(enabled: boolean): Promise<void> {
    const store = await this.store();
    await store.put(AUTO_DOWNLOAD_NEW_CHAPTERS, enabled);
    await store.flush();
  }

  async getCustomPreference<T extends boolean | number | string>(key: string, fallback: T): Promise<T> {
    try {
      const store = await this.store();
      const raw = await store.get(key, fallback);
      return (typeof raw === typeof fallback ? raw : fallback) as T;
    } catch (_) {
      return fallback;
    }
  }

  async setCustomPreference(key: string, value: boolean | number | string): Promise<void> {
    const store = await this.store();
    await store.put(key, value);
    await store.flush();
    AppStorage.setOrCreate(`pref_${key}`, value);
  }

  private async readLibraryRestrictions(key: string, choices: string[], fallback: string[]): Promise<string[]> {
    try {
      const selected = JSON.parse(await this.getCustomPreference<string>(key, JSON.stringify(fallback))) as string[];
      return Array.isArray(selected) ? choices.filter((choice: string): boolean => selected.includes(choice)) : fallback;
    } catch (_) {
      return fallback;
    }
  }

  async getLibraryDeviceRestrictions(): Promise<string[]> {
    return this.readLibraryRestrictions('libraryDeviceRestrictions', LIBRARY_UPDATE_DEVICE_OPTIONS,
      [LIBRARY_UPDATE_DEVICE_OPTIONS[0]]);
  }

  async getLibrarySmartRestrictions(): Promise<string[]> {
    return this.readLibraryRestrictions('librarySmartRestrictions', LIBRARY_UPDATE_SKIP_OPTIONS, []);
  }

  async automaticLibraryUpdateAllowed(): Promise<boolean> {
    const restrictions = await this.getLibraryDeviceRestrictions();
    if (restrictions.includes(LIBRARY_UPDATE_DEVICE_OPTIONS[0]) && !isDefaultNetworkWifi()) return false;
    if (!restrictions.includes(LIBRARY_UPDATE_DEVICE_OPTIONS[1])) return true;
    try {
      const status = batteryInfo.chargingStatus;
      return status === batteryInfo.BatteryChargeState.ENABLE || status === batteryInfo.BatteryChargeState.FULL;
    } catch (_) {
      return false;
    }
  }

  async getLibraryUpdateCategories(): Promise<AutoDownloadScope> {
    try {
      const store = await this.store();
      const raw = JSON.parse(String(await store.get('library_update_categories', '{"include":[],"exclude":[]}'))) as AutoDownloadScope;
      const ids = new Set<string>(await this.currentDownloadCategoryIds(raw.include.concat(raw.exclude)));
      return {
        skipReadNumbers: false,
        include: raw.include.filter((id: string): boolean => ids.has(id)),
        exclude: raw.exclude.filter((id: string): boolean => ids.has(id))
      };
    } catch (_) {
      return { skipReadNumbers: false, include: [], exclude: [] };
    }
  }

  async setLibraryUpdateCategories(include: string[], exclude: string[]): Promise<void> {
    const store = await this.store();
    await store.put('library_update_categories', JSON.stringify({ skipReadNumbers: false, include, exclude }));
    await store.flush();
  }
}

export const updatesPreferences: UpdatesPreferences = new UpdatesPreferences();

export async function createLibraryUpdater(repository: LibraryRepository): Promise<LibraryUpdateRuntime> {
  const enabled = await updatesPreferences.getAutoDownloadNewChapters().catch(() => false);
  const scope = enabled ? await updatesPreferences.getAutoDownloadScope().catch(() => undefined) : undefined;
  const restrictions = await updatesPreferences.getLibrarySmartRestrictions();
  const options: LibraryUpdateOptions = {
    categories: await updatesPreferences.getLibraryUpdateCategories(),
    skipUnread: restrictions.includes(LIBRARY_UPDATE_SKIP_OPTIONS[0]),
    skipNotStarted: restrictions.includes(LIBRARY_UPDATE_SKIP_OPTIONS[1]),
    skipCompleted: restrictions.includes(LIBRARY_UPDATE_SKIP_OPTIONS[2]),
    refreshMetadata: await updatesPreferences.getCustomPreference<boolean>('autoUpdateMetadata', false),
    updateTitles: await updatesPreferences.getUpdateMangaTitles().catch(() => false)
  };
  return new LibraryUpdateRuntime(repository, 3, enabled && scope
    ? (title, chapter) => downloadRuntime.enqueueChapter(title, chapter, 'automatic') : undefined,
    (outcomes) => updatesPreferences.publishLibraryUpdates(outcomes), scope, options);
}
