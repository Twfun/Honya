import { Context } from '@kit.AbilityKit';
import preferences from '@ohos.data.preferences';

const WIFI_ONLY_PRELOAD: string = 'pref_reader_load_ahead_only_over_wifi';

export async function readWifiOnlyPreload(context: Context): Promise<boolean> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  return await store.get(WIFI_ONLY_PRELOAD, true) === true;
}

export async function saveWifiOnlyPreload(context: Context, enabled: boolean): Promise<void> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  await store.put(WIFI_ONLY_PRELOAD, enabled);
  await store.flush();
}

export type ReaderFlashMode = 'BLACK' | 'WHITE' | 'WHITE_BLACK';

export interface ReaderFlashSettings {
  readonly enabled: boolean;
  readonly duration: number;
  readonly interval: number;
  readonly mode: ReaderFlashMode;
}

export const DEFAULT_READER_FLASH: ReaderFlashSettings = { enabled: false, duration: 100, interval: 1, mode: 'BLACK' };

export async function readReaderFlashSettings(context: Context): Promise<ReaderFlashSettings> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  const duration = await store.get('pref_reader_flash_duration', DEFAULT_READER_FLASH.duration);
  const interval = await store.get('pref_reader_flash_interval', DEFAULT_READER_FLASH.interval);
  const mode = await store.get('pref_reader_flash_mode', DEFAULT_READER_FLASH.mode);
  return {
    enabled: await store.get('pref_reader_flash', false) === true,
    duration: typeof duration === 'number' && duration >= 100 && duration <= 1500 && duration % 100 === 0 ? duration : 100,
    interval: typeof interval === 'number' && Number.isInteger(interval) && interval >= 1 && interval <= 10 ? interval : 1,
    mode: mode === 'WHITE' || mode === 'WHITE_BLACK' ? mode : 'BLACK'
  };
}

export async function saveReaderFlashSettings(context: Context, current: ReaderFlashSettings,
  next: ReaderFlashSettings): Promise<void> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  if (current.enabled !== next.enabled) await store.put('pref_reader_flash', next.enabled);
  if (current.duration !== next.duration) await store.put('pref_reader_flash_duration', next.duration);
  if (current.interval !== next.interval) await store.put('pref_reader_flash_interval', next.interval);
  if (current.mode !== next.mode) await store.put('pref_reader_flash_mode', next.mode);
  await store.flush();
}

export interface ReaderColorFilterSettings {
  readonly enabled: boolean;
  readonly color: number;
  readonly mode: number;
  readonly grayscale: boolean;
  readonly inverted: boolean;
}

export const DEFAULT_READER_COLOR_FILTER: ReaderColorFilterSettings = {
  enabled: false, color: 0, mode: 0, grayscale: false, inverted: false
};

let pendingReaderColorFilter: Promise<void> = Promise.resolve();

export async function readReaderColorFilter(context: Context): Promise<ReaderColorFilterSettings> {
  await pendingReaderColorFilter;
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  const color = await store.get('color_filter_value', 0);
  const mode = await store.get('color_filter_mode', 0);
  return {
    enabled: await store.get('pref_color_filter_key', false) === true,
    color: typeof color === 'number' ? color | 0 : 0,
    mode: typeof mode === 'number' && Number.isInteger(mode) && mode >= 0 && mode < 6 ? mode : 0,
    grayscale: await store.get('pref_grayscale', false) === true,
    inverted: await store.get('pref_inverted_colors', false) === true
  };
}

export function saveReaderColorFilter(context: Context, value: ReaderColorFilterSettings): Promise<void> {
  const save = pendingReaderColorFilter.then(async (): Promise<void> => {
    const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
    await store.put('pref_color_filter_key', value.enabled);
    await store.put('color_filter_value', value.color);
    await store.put('color_filter_mode', value.mode);
    await store.put('pref_grayscale', value.grayscale);
    await store.put('pref_inverted_colors', value.inverted);
    await store.flush();
  });
  pendingReaderColorFilter = save.catch(() => {});
  return save;
}

const SHOW_PAGE_NUMBER: string = 'pref_show_page_number_key';

export async function readShowPageNumber(context: Context): Promise<boolean> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  return await store.get(SHOW_PAGE_NUMBER, true) === true;
}

export async function saveShowPageNumber(context: Context, enabled: boolean): Promise<void> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  await store.put(SHOW_PAGE_NUMBER, enabled);
  await store.flush();
}

export interface ReaderVerticalNavigatorSettings {
  readonly modes: string[];
  readonly onLeft: boolean;
  readonly height: number;
}

export async function readReaderVerticalNavigator(context: Context): Promise<ReaderVerticalNavigatorSettings> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  const modes = await store.get('pref_vertical_navigator', '');
  const height = await store.get('pref_vertical_navigator_height', 65);
  return {
    modes: typeof modes === 'string' && modes.length > 0 ? modes.split(',') : [],
    onLeft: await store.get('pref_vertical_navigator_on_left', false) === true,
    height: typeof height === 'number' && height >= 65 && height <= 100 && height % 5 === 0 ? height : 65
  };
}

export async function saveReaderVerticalNavigator(context: Context, settings: ReaderVerticalNavigatorSettings): Promise<void> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  await store.put('pref_vertical_navigator', settings.modes.join(','));
  await store.put('pref_vertical_navigator_on_left', settings.onLeft);
  await store.put('pref_vertical_navigator_height', settings.height);
  await store.flush();
}

export async function readReaderFullscreen(context: Context): Promise<boolean> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  return await store.get('fullscreen', true) === true;
}

export async function saveReaderFullscreen(context: Context, enabled: boolean): Promise<void> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  await store.put('fullscreen', enabled);
  await store.flush();
}

export async function readDrawUnderCutout(context: Context): Promise<boolean> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  return await store.get('cutout_short', true) === true;
}

export async function saveDrawUnderCutout(context: Context, enabled: boolean): Promise<void> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  await store.put('cutout_short', enabled);
  await store.flush();
}

export async function readReaderLongTap(context: Context): Promise<boolean> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  return await store.get('reader_long_tap', true) === true;
}

export async function saveReaderLongTap(context: Context, enabled: boolean): Promise<void> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  await store.put('reader_long_tap', enabled);
  await store.flush();
}

const KEEP_SCREEN_ON: string = 'pref_keep_screen_on_key';

export async function readKeepScreenOn(context: Context): Promise<boolean> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  return await store.get(KEEP_SCREEN_ON, false) === true;
}

export async function saveKeepScreenOn(context: Context, enabled: boolean): Promise<void> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  await store.put(KEEP_SCREEN_ON, enabled);
  await store.flush();
}

const SHOW_READING_MODE: string = 'pref_show_reading_mode';

export async function readShowReadingMode(context: Context): Promise<boolean> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  return await store.get(SHOW_READING_MODE, true) === true;
}

export async function saveShowReadingMode(context: Context, enabled: boolean): Promise<void> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  await store.put(SHOW_READING_MODE, enabled);
  await store.flush();
}

const READER_THEME: string = 'pref_reader_theme_key';

export async function readReaderTheme(context: Context): Promise<number> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  const value = await store.get(READER_THEME, 1);
  return value === 0 || value === 2 || value === 3 ? value : 1;
}

export async function saveReaderTheme(context: Context, theme: number): Promise<void> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  await store.put(READER_THEME, theme);
  await store.flush();
}

const DEFAULT_ORIENTATION: string = 'pref_default_orientation_type_key';
export const READER_ORIENTATION_LABELS: string[] = ['跟随全局设置', '自由旋转', '竖屏自动旋转', '横屏自动旋转',
  '锁定竖屏', '锁定横屏', '反向竖屏'];

export async function readReaderOrientation(context: Context, mangaId?: string): Promise<number> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  const value = await store.get(mangaId === undefined ? DEFAULT_ORIENTATION : `orientation:${mangaId}`,
    mangaId === undefined ? 8 : 0);
  return typeof value === 'number' ? value : 0;
}

export async function saveReaderOrientation(context: Context, orientation: number, mangaId?: string): Promise<void> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  const key = mangaId === undefined ? DEFAULT_ORIENTATION : `orientation:${mangaId}`;
  if (orientation === 0 && mangaId !== undefined) await store.delete(key);
  else await store.put(key, orientation);
  await store.flush();
}

export async function resetMangaReaderOrientations(context: Context): Promise<void> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  const keys = Object.keys(await store.getAll()).filter((key: string): boolean => key.startsWith('orientation:'));
  if (keys.length === 0) return;
  for (const key of keys) await store.delete(key);
  await store.flush();
}

export async function readReaderCrop(context: Context, continuous: boolean): Promise<boolean> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  return await store.get(continuous ? 'crop_borders_webtoon' : 'crop_borders', false) === true;
}

export async function saveReaderCrop(context: Context, continuous: boolean, enabled: boolean): Promise<void> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  await store.put(continuous ? 'crop_borders_webtoon' : 'crop_borders', enabled);
  await store.flush();
}

export interface ReaderChapterSkipSettings {
  readonly read: boolean;
  readonly filtered: boolean;
  readonly duplicates: boolean;
}

export type ReaderChapterSkipKind = 'read' | 'filtered' | 'duplicates';

export const DEFAULT_READER_CHAPTER_SKIPS: ReaderChapterSkipSettings = { read: false, filtered: true, duplicates: false };

export async function readReaderChapterSkips(context: Context): Promise<ReaderChapterSkipSettings> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  return {
    read: await store.get('skip_read', DEFAULT_READER_CHAPTER_SKIPS.read) === true,
    filtered: await store.get('skip_filtered', DEFAULT_READER_CHAPTER_SKIPS.filtered) === true,
    duplicates: await store.get('skip_dupe', DEFAULT_READER_CHAPTER_SKIPS.duplicates) === true
  };
}

export async function saveReaderChapterSkip(context: Context, kind: ReaderChapterSkipKind, enabled: boolean): Promise<void> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  await store.put(kind === 'read' ? 'skip_read' : kind === 'filtered' ? 'skip_filtered' : 'skip_dupe', enabled);
  await store.flush();
}

export interface ReaderBrightness {
  readonly enabled: boolean;
  readonly value: number;
}

export async function readReaderBrightness(context: Context): Promise<ReaderBrightness> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  const value = await store.get('custom_brightness_value', 0);
  return {
    enabled: await store.get('pref_custom_brightness_key', false) === true,
    value: typeof value === 'number' && Number.isFinite(value) ? Math.max(-75, Math.min(100, Math.round(value))) : 0
  };
}

export async function saveReaderBrightness(context: Context, enabled: boolean, value: number): Promise<void> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  await store.put('pref_custom_brightness_key', enabled);
  await store.put('custom_brightness_value', value);
  await store.flush();
}

export async function readWebtoonSidePadding(context: Context): Promise<number> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  const value = await store.get('webtoon_side_padding', 0);
  return typeof value === 'number' && Number.isFinite(value) ? Math.max(0, Math.min(25, Math.round(value))) : 0;
}

export async function saveWebtoonSidePadding(context: Context, value: number): Promise<void> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  await store.put('webtoon_side_padding', Math.max(0, Math.min(25, Math.round(value))));
  await store.flush();
}

export async function readChapterTransition(context: Context): Promise<boolean> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  return await store.get('always_show_chapter_transition', true) === true;
}

export async function saveChapterTransition(context: Context, enabled: boolean): Promise<void> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  await store.put('always_show_chapter_transition', enabled);
  await store.flush();
}

export async function readPageTransitions(context: Context): Promise<boolean> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  return await store.get('pref_enable_transitions_key', true) === true;
}

export async function savePageTransitions(context: Context, enabled: boolean): Promise<void> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  await store.put('pref_enable_transitions_key', enabled);
  await store.flush();
}

export const READER_TAP_ZONES: string[] = ['默认', 'L 形', 'Kindle 风格', '边缘', '左右分区', '禁用'];
export const READER_TAPPING_INVERT_MODES: string[] = ['无', '水平反转', '垂直反转', '双向反转'];
export const READER_IMAGE_SCALE_TYPES: string[] = ['适应屏幕', '拉伸', '适应宽度', '适应高度', '原始大小', '智能适应'];
export const READER_ZOOM_STARTS: string[] = ['自动', '左侧', '右侧', '居中'];

export interface ReaderViewerSettings {
  readonly tapZonePager: number;
  readonly tapInvertPager: number;
  readonly tapZoneWebtoon: number;
  readonly tapInvertWebtoon: number;
  readonly landscapeZoom: boolean;
  readonly navigateToPan: boolean;
  readonly dualPageInvertPaged: boolean;
  readonly dualPageRotateToFit: boolean;
  readonly dualPageRotateToFitInvert: boolean;
  readonly dualPageSplitWebtoon: boolean;
  readonly dualPageInvertWebtoon: boolean;
  readonly webtoonDisableZoomOut: boolean;
}

export const DEFAULT_READER_VIEWER_SETTINGS: ReaderViewerSettings = {
  tapZonePager: 0,
  tapInvertPager: 0,
  tapZoneWebtoon: 0,
  tapInvertWebtoon: 0,
  landscapeZoom: false,
  navigateToPan: true,
  dualPageInvertPaged: false,
  dualPageRotateToFit: false,
  dualPageRotateToFitInvert: false,
  dualPageSplitWebtoon: false,
  dualPageInvertWebtoon: false,
  webtoonDisableZoomOut: false
};

export async function readReaderViewerSettings(context: Context): Promise<ReaderViewerSettings> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  const clampIndex = (val: preferences.ValueType, max: number): number =>
    typeof val === 'number' && Number.isInteger(val) && val >= 0 && val < max ? val : 0;
  return {
    tapZonePager: clampIndex(await store.get('navigation_mode_pager', 0), READER_TAP_ZONES.length),
    tapInvertPager: clampIndex(await store.get('pager_nav_inverted', 0), READER_TAPPING_INVERT_MODES.length),
    tapZoneWebtoon: clampIndex(await store.get('navigation_mode_webtoon', 0), READER_TAP_ZONES.length),
    tapInvertWebtoon: clampIndex(await store.get('webtoon_nav_inverted', 0), READER_TAPPING_INVERT_MODES.length),
    landscapeZoom: await store.get('landscape_zoom', false) === true,
    navigateToPan: await store.get('navigate_pan', true) === true,
    dualPageInvertPaged: await store.get('dual_page_invert_paged', false) === true,
    dualPageRotateToFit: await store.get('dual_page_rotate_to_fit', false) === true,
    dualPageRotateToFitInvert: await store.get('dual_page_rotate_to_fit_invert', false) === true,
    dualPageSplitWebtoon: await store.get('dual_page_split_webtoon', false) === true,
    dualPageInvertWebtoon: await store.get('dual_page_invert_webtoon', false) === true,
    webtoonDisableZoomOut: await store.get('webtoon_disable_zoom_out', false) === true
  };
}

export async function saveReaderViewerSetting(context: Context, key: string, value: number | boolean): Promise<void> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  await store.put(key, value);
  await store.flush();
}

export async function readReaderCinemaHud(context: Context): Promise<boolean> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  return await store.get('reader_cinema_hud', false) === true;
}

export async function saveReaderCinemaHud(context: Context, enabled: boolean): Promise<void> {
  const store = await preferences.getPreferences(context, { name: 'readerDisplay' });
  await store.put('reader_cinema_hud', enabled);
  await store.flush();
}
