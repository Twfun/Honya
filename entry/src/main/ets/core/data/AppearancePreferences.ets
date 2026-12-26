import { ConfigurationConstant, Context } from '@kit.AbilityKit';
import { ColorMetrics, ThemeControl } from '@kit.ArkUI';
import { systemDateTime } from '@kit.BasicServicesKit';
import Window from '@ohos.window';
import { PreferenceStore } from '../platform/PreferenceStore';
import i18n from '@ohos.i18n';
import {
  AppThemeMode, AppThemePreset, TabletUiMode, ThemeTokens,
  isAppThemeMode, isAppThemePreset, isLightThemeColor, isTabletUiMode, resolveThemeTokens
} from './ThemePalette';

function resolveAppLocale(): string {
  try {
    return i18n.System.getAppPreferredLanguage() || i18n.System.getSystemLocaleInstance().toString() || 'zh-CN';
  } catch (_) {
    return 'zh-CN';
  }
}

export interface SystemTimeDisplay {
  readonly use24Hours: boolean;
  readonly locale: string;
  readonly timeZone: string;
  readonly today: number;
}

export function localCalendarDay(date: Date): number {
  return Date.UTC(date.getFullYear(), date.getMonth(), date.getDate());
}

export const DEFAULT_SYSTEM_TIME_DISPLAY: SystemTimeDisplay = {
  use24Hours: true, locale: 'zh-CN', timeZone: '', today: localCalendarDay(new Date())
};

export function publishSystemTimeFormat(force: boolean = false): void {
  const previous = AppStorage.get<SystemTimeDisplay>('systemTimeDisplay');
  let use24Hours = previous?.use24Hours ?? DEFAULT_SYSTEM_TIME_DISPLAY.use24Hours;
  let timeZone = previous?.timeZone ?? '';
  try {
    use24Hours = i18n.System.is24HourClock();
  } catch (_) {}
  try {
    timeZone = systemDateTime.getTimezoneSync();
  } catch (_) {}
  const locale = resolveAppLocale();
  const today = localCalendarDay(new Date());
  if (force || !previous || previous.use24Hours !== use24Hours || previous.locale !== locale ||
    previous.timeZone !== timeZone || previous.today !== today) {
    AppStorage.setOrCreate<SystemTimeDisplay>('systemTimeDisplay', { use24Hours, locale, timeZone, today });
  }
}

export function appTimeFormatter(display: SystemTimeDisplay, includeDate: boolean = false): Intl.DateTimeFormat {
  const options: Intl.DateTimeFormatOptions = {
    hour: display.use24Hours ? '2-digit' : 'numeric', minute: '2-digit',
    hourCycle: display.use24Hours ? 'h23' : 'h12', timeZone: display.timeZone || undefined
  };
  if (includeDate) {
    options.year = 'numeric';
    options.month = 'numeric';
    options.day = 'numeric';
    options.second = '2-digit';
  }
  return new Intl.DateTimeFormat(display.locale, options);
}

export const APP_DATE_FORMATS: string[] = ['', 'MM/dd/yy', 'dd/MM/yy', 'yyyy-MM-dd', 'dd MMM yyyy', 'MMM dd, yyyy'];

export class AppDatePreferences {
  readonly format: string;
  readonly relative: boolean;

  constructor(format: string = '', relative: boolean = true) {
    this.format = format;
    this.relative = relative;
  }
}

export async function readAppDatePreferences(context: Context): Promise<AppDatePreferences> {
  const store = await PreferenceStore.open(context, 'appearance');
  const format = await store.get('app_date_format', '');
  const relative = await store.get('relative_time_v2', true);
  return new AppDatePreferences(typeof format === 'string' && APP_DATE_FORMATS.includes(format) ? format : '', relative === true);
}

export async function saveAppDatePreferences(context: Context, value: AppDatePreferences): Promise<void> {
  const store = await PreferenceStore.open(context, 'appearance');
  await store.put('app_date_format', value.format);
  await store.put('relative_time_v2', value.relative);
  await store.flush();
}

export function formatAppDate(date: Date, format: string, display: SystemTimeDisplay): string {
  const year = String(date.getFullYear());
  const month = String(date.getMonth() + 1).padStart(2, '0');
  const day = String(date.getDate()).padStart(2, '0');
  if (format === 'yyyy-MM-dd') return `${year}-${month}-${day}`;
  if (format === 'MM/dd/yy') return `${month}/${day}/${year.slice(-2)}`;
  if (format === 'dd/MM/yy') return `${day}/${month}/${year.slice(-2)}`;
  const timeZone = display.timeZone || undefined;
  if (!format) return new Intl.DateTimeFormat(display.locale, { timeZone }).format(date);
  const shortMonth = new Intl.DateTimeFormat(display.locale, { month: 'short', timeZone }).format(date);
  return format === 'dd MMM yyyy' ? `${day} ${shortMonth} ${year}` : `${shortMonth} ${day}, ${year}`;
}

export interface AppAppearanceTheme {
  readonly themeMode: AppThemeMode;
  readonly appTheme: AppThemePreset;
  readonly themeDarkAmoled: boolean;
  readonly tabletUiMode: TabletUiMode;
  readonly imagesInDescription: boolean;
}

export const DEFAULT_APPEARANCE_THEME: AppAppearanceTheme = {
  themeMode: 'system',
  appTheme: 'default',
  themeDarkAmoled: false,
  tabletUiMode: 'automatic',
  imagesInDescription: true
};

const THEME_MODE_KEY: string = 'app_theme_mode';
const THEME_PRESET_KEY: string = 'app_theme_preset';
const THEME_AMOLED_KEY: string = 'theme_dark_amoled';
const TABLET_UI_MODE_KEY: string = 'tablet_ui_mode';
const IMAGES_IN_DESC_KEY: string = 'images_in_description';

export type WindowBreakpoint = 'compact' | 'medium' | 'expanded';

let boundThemeWindow: Window.Window | undefined = undefined;

export function resolveWindowBreakpoint(widthVp: number): WindowBreakpoint {
  if (widthVp >= 840) return 'expanded';
  if (widthVp >= 600) return 'medium';
  return 'compact';
}

export function publishWindowMetrics(widthVp: number, heightVp: number): void {
  const safeWidth: number = Number.isFinite(widthVp) && widthVp > 0 ? widthVp : 360;
  const safeHeight: number = Number.isFinite(heightVp) && heightVp > 0 ? heightVp : 800;
  const previous = AppStorage.get<Window.SizeInVP>('windowSizeVp');
  if (previous?.width !== safeWidth || previous?.height !== safeHeight) {
    AppStorage.setOrCreate<Window.SizeInVP>('windowSizeVp', { width: safeWidth, height: safeHeight });
  }
  AppStorage.setOrCreate('windowBp', resolveWindowBreakpoint(safeWidth));
}

export function registerThemeWindow(win: Window.Window): void {
  if (boundThemeWindow !== win) appliedWindowBackground = undefined;
  boundThemeWindow = win;
  const isDark: boolean = AppStorage.get<boolean>('appThemeDark') === true;
  const bg: string = AppStorage.get<string>('appThemeBg') ?? (isDark ? '#121212' : '#FFFBFE');
  const navBg: string = AppStorage.get<string>('appThemeNavBg') ?? (isDark ? '#1B1920' : '#EEF2F8');
  syncWindowSystemBarColors(win, isDark, bg, navBg);
}

export function unregisterThemeWindow(): void {
  boundThemeWindow = undefined;
  appliedWindowBackground = undefined;
  if (navigationBarSyncTimer !== undefined) clearTimeout(navigationBarSyncTimer);
  navigationBarSyncTimer = undefined;
}

let barsDark: boolean = false;
let barsBg: string = '#FFFBFE';
let barsNavBg: string = '#EEF2F8';
let tabBarVisible: boolean = true;
let navigationBarSyncTimer: number | undefined;
let appliedWindowBackground: string | undefined;
let barOverride: string | undefined = undefined;
let bottomBarOverride: string | undefined = undefined;
let transparentBottomBar: boolean = false;

/** The home shell shows its tonal tab bar; every other page must blend the gesture-bar strip into its own background. */
export function setNavigationTabBarVisible(visible: boolean): void {
  if (tabBarVisible === visible) return;
  tabBarVisible = visible;
  if (navigationBarSyncTimer !== undefined) return;
  // Visibility callbacks run during layout. Coalesce the window update after that pass.
  navigationBarSyncTimer = setTimeout(() => {
    navigationBarSyncTimer = undefined;
    syncWindowSystemBarColors(boundThemeWindow, barsDark, barsBg, barsNavBg);
  }, 0);
}

/** Full-bleed pages (the reader) tint both bars to their own background; pass undefined to release. */
export function setSystemBarOverride(color: string | undefined, bottomColor: string | undefined = color,
  transparentBottom: boolean = false): void {
  if (barOverride === color && bottomBarOverride === bottomColor && transparentBottomBar === transparentBottom) return;
  barOverride = color;
  bottomBarOverride = bottomColor;
  transparentBottomBar = transparentBottom;
  syncWindowSystemBarColors(boundThemeWindow, barsDark, barsBg, barsNavBg);
}

function syncWindowSystemBarColors(win: Window.Window | undefined, isDark: boolean, statusBg: string, navBg: string): void {
  barsDark = isDark;
  barsBg = statusBg;
  barsNavBg = navBg;
  if (!win) return;
  const topColor: string = barOverride ?? statusBg;
  const bottomColor: string = bottomBarOverride ?? (tabBarVisible ? navBg : statusBg);
  if (appliedWindowBackground !== topColor) {
    try {
      win.setWindowBackgroundColor(topColor);
      appliedWindowBackground = topColor;
    } catch (_) {
      // Hosts without window background control ignore safely.
    }
  }
  try {
    win.setWindowSystemBarProperties({
      statusBarColor: '#00000000',
      statusBarContentColor: isLightThemeColor(topColor) ? '#1C1B1F' : '#E6E1E5',
      navigationBarColor: transparentBottomBar ? '#00000000' : (bottomBarOverride ?? '#00000000'),
      navigationBarContentColor: isLightThemeColor(bottomColor) ? '#1C1B1F' : '#E6E1E5'
    }).catch(() => {});
  } catch (_) {
    // Hosts without system bar property control ignore safely.
  }
}

async function syncStartWindowBackground(color: string): Promise<void> {
  if (!canIUse('SystemCapability.Window.SessionManager')) return;
  try {
    await Window.setStartWindowBackgroundColor('entry', 'EntryAbility', ColorMetrics.resourceColor(color));
  } catch (error) {
    console.warn(`Starting window color update failed: ${(error as Error).message}`);
  }
}

export function publishThemeTokens(theme: AppAppearanceTheme, systemDark: boolean): ThemeTokens {
  const tokens: ThemeTokens = resolveThemeTokens(theme.themeMode, systemDark, theme.themeDarkAmoled, theme.appTheme);
  AppStorage.setOrCreate('appSystemDark', systemDark);
  AppStorage.setOrCreate('appThemeMode', theme.themeMode);
  AppStorage.setOrCreate('appThemePreset', theme.appTheme);
  AppStorage.setOrCreate('appThemeAmoled', theme.themeDarkAmoled);
  AppStorage.setOrCreate('appTabletUiMode', theme.tabletUiMode);
  AppStorage.setOrCreate('appImagesInDescription', theme.imagesInDescription);
  AppStorage.setOrCreate('appThemeDark', tokens.isDark);
  AppStorage.setOrCreate('appThemePrimary', tokens.primary);
  AppStorage.setOrCreate('appThemeOnPrimary', tokens.onPrimary);
  AppStorage.setOrCreate('appThemePrimaryContainer', tokens.primaryContainer);
  AppStorage.setOrCreate('appThemeBg', tokens.background);
  AppStorage.setOrCreate('appThemeShellBg', tokens.shellBackground);
  AppStorage.setOrCreate('appThemeCardBg', tokens.cardBg);
  AppStorage.setOrCreate('appThemeNavBg', tokens.navBg);
  AppStorage.setOrCreate('appThemeText', tokens.textPrimary);
  AppStorage.setOrCreate('appThemeSubtext', tokens.textSecondary);
  AppStorage.setOrCreate('appThemeError', tokens.errorText);
  AppStorage.setOrCreate('appThemeSuccess', tokens.successText);
  AppStorage.setOrCreate('appThemeDivider', tokens.divider);
  AppStorage.setOrCreate('appThemeBorder', tokens.border);
  AppStorage.setOrCreate('appThemeHighlight', tokens.highlightBg);
  ThemeControl.setDefaultTheme({
    colors: {
      brand: tokens.primary, primary: tokens.primary, onPrimary: tokens.onPrimary,
      container: tokens.primaryContainer,
      fontPrimary: tokens.textPrimary, fontSecondary: tokens.textSecondary,
      backgroundPrimary: tokens.background, backgroundSecondary: tokens.cardBg,
      compBackgroundPrimary: tokens.cardBg, compBackgroundSecondary: tokens.navBg
    }
  });
  syncWindowSystemBarColors(boundThemeWindow, tokens.isDark, tokens.background, tokens.navBg);
  syncStartWindowBackground(tokens.background);
  return tokens;
}

export function applySystemColorMode(context: Context, mode: AppThemeMode): void {
  try {
    const appContext = context.getApplicationContext();
    const colorMode = mode === 'dark'
      ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK
      : mode === 'light'
        ? ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT
        : ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
    appContext.setColorMode(colorMode);
  } catch (_) {
    // Host/unsupported contexts omit application color mode switching cleanly.
  }
}

export async function readAppAppearanceTheme(context: Context): Promise<AppAppearanceTheme> {
  const store = await PreferenceStore.open(context, 'appearance');
  const rawMode = String(await store.get(THEME_MODE_KEY, DEFAULT_APPEARANCE_THEME.themeMode));
  const rawPreset = String(await store.get(THEME_PRESET_KEY, DEFAULT_APPEARANCE_THEME.appTheme));
  const rawAmoled = await store.get(THEME_AMOLED_KEY, DEFAULT_APPEARANCE_THEME.themeDarkAmoled);
  const rawTablet = String(await store.get(TABLET_UI_MODE_KEY, DEFAULT_APPEARANCE_THEME.tabletUiMode));
  const rawImages = await store.get(IMAGES_IN_DESC_KEY, DEFAULT_APPEARANCE_THEME.imagesInDescription);
  return {
    themeMode: isAppThemeMode(rawMode) ? rawMode as AppThemeMode : DEFAULT_APPEARANCE_THEME.themeMode,
    appTheme: isAppThemePreset(rawPreset) ? rawPreset as AppThemePreset : DEFAULT_APPEARANCE_THEME.appTheme,
    themeDarkAmoled: rawAmoled === true,
    tabletUiMode: isTabletUiMode(rawTablet) ? rawTablet as TabletUiMode : DEFAULT_APPEARANCE_THEME.tabletUiMode,
    imagesInDescription: rawImages !== false
  };
}

export async function saveAppAppearanceTheme(
  context: Context,
  next: AppAppearanceTheme,
  systemDark?: boolean
): Promise<void> {
  const store = await PreferenceStore.open(context, 'appearance');
  await store.put(THEME_MODE_KEY, next.themeMode);
  await store.put(THEME_PRESET_KEY, next.appTheme);
  await store.put(THEME_AMOLED_KEY, next.themeDarkAmoled);
  await store.put(TABLET_UI_MODE_KEY, next.tabletUiMode);
  await store.put(IMAGES_IN_DESC_KEY, next.imagesInDescription);
  await store.flush();
  applySystemColorMode(context, next.themeMode);
  const currentSystemDark = systemDark !== undefined
    ? systemDark
    : AppStorage.get<boolean>('appSystemDark') === true;
  publishThemeTokens(next, currentSystemDark);
}

