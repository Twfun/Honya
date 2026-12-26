/**
 * Pure UI appearance tokens and layout breakpoint helpers matching Mihon
 * `ThemeMode`, `AppTheme`, and `TabletUiMode` without `@ohos.*` imports so host
 * unit tests can verify them directly.
 */

export type AppThemeMode = 'system' | 'light' | 'dark';

export type AppThemePreset =
  'default' | 'monet' | 'catppuccin' | 'green_apple' | 'lavender' |
  'midnight_dusk' | 'nord' | 'strawberry_daiquiri' | 'tako' | 'tealturquoise' |
  'tidal_wave' | 'yinyang' | 'yotsuba' | 'tokyonight' | 'monochrome';

export type TabletUiMode = 'automatic' | 'always' | 'landscape' | 'never';

export interface AppThemeOption {
  readonly id: AppThemePreset;
  readonly label: string;
  readonly lightPrimary: string;
  readonly darkPrimary: string;
  readonly lightContainer: string;
  readonly darkContainer: string;
  readonly lightBg: string;
  readonly lightCard: string;
  readonly lightNav: string;
  readonly lightDivider: string;
  readonly darkBg: string;
  readonly darkCard: string;
}

export const DEFAULT_LIGHT_MORE_BG: string = '#F5F5F7';

export const APP_THEME_OPTIONS: AppThemeOption[] = [
  { id: 'default', label: '默认', lightPrimary: '#654DA1', darkPrimary: '#D0BCFF', lightContainer: '#E7DAFB', darkContainer: '#4F378B', lightBg: '#FFFBFE', lightCard: '#F2ECF6', lightNav: '#F6F1F8', lightDivider: '#E3DBE7', darkBg: '#141218', darkCard: '#1D1B20' },
  { id: 'monet', label: '莫奈动态', lightPrimary: '#3F5AA9', darkPrimary: '#B8C4FF', lightContainer: '#DDE1FF', darkContainer: '#254190', lightBg: '#FAF9FF', lightCard: '#EEF0FC', lightNav: '#E7EBF9', lightDivider: '#D9DDEF', darkBg: '#121318', darkCard: '#1A1B22' },
  { id: 'catppuccin', label: 'Catppuccin', lightPrimary: '#8839EF', darkPrimary: '#CBA6F7', lightContainer: '#E8D6FF', darkContainer: '#4A2B7A', lightBg: '#E6E9EF', lightCard: '#EFF1F5', lightNav: '#DCE0E8', lightDivider: '#ACB0BE', darkBg: '#1E1E2E', darkCard: '#28283D' },
  { id: 'green_apple', label: '青苹果', lightPrimary: '#188140', darkPrimary: '#7AE096', lightContainer: '#B7F4C4', darkContainer: '#0E5528', lightBg: '#F6FBF2', lightCard: '#F0F5EC', lightNav: '#EAEFE6', lightDivider: '#C9D7C6', darkBg: '#111512', darkCard: '#19201B' },
  { id: 'lavender', label: '薰衣草', lightPrimary: '#7B46AF', darkPrimary: '#DFB7FF', lightContainer: '#F2DAFF', darkContainer: '#5A2B8A', lightBg: '#EDE2FF', lightCard: '#DED0F1', lightNav: '#E4D5F8', lightDivider: '#CBC3D6', darkBg: '#16121A', darkCard: '#201B26' },
  { id: 'midnight_dusk', label: '午夜暮光', lightPrimary: '#BB0054', darkPrimary: '#FF85AB', lightContainer: '#FFD9E2', darkContainer: '#8E003F', lightBg: '#FFF6FA', lightCard: '#F9E6F1', lightNav: '#F5DFEA', lightDivider: '#E9CCDF', darkBg: '#161115', darkCard: '#21181F' },
  { id: 'nord', label: 'Nord', lightPrimary: '#4C6F91', darkPrimary: '#90BEEA', lightContainer: '#D2E4F8', darkContainer: '#2E4F6F', lightBg: '#E5E9F0', lightCard: '#DAE0EA', lightNav: '#D6DCE6', lightDivider: '#CBD4E1', darkBg: '#1A1F28', darkCard: '#232934' },
  { id: 'strawberry_daiquiri', label: '草莓大福', lightPrimary: '#B61E40', darkPrimary: '#FFB2BE', lightContainer: '#FFD9DE', darkContainer: '#8D102D', lightBg: '#FFF7F8', lightCard: '#F6EAED', lightNav: '#F5DFE4', lightDivider: '#E1BEC0', darkBg: '#191114', darkCard: '#24191D' },
  { id: 'tako', label: 'Tako', lightPrimary: '#66577E', darkPrimary: '#F3B375', lightContainer: '#E9DDFF', darkContainer: '#4F4068', lightBg: '#F7F5FF', lightCard: '#E8E0EB', lightNav: '#DFD8E2', lightDivider: '#D8CEDC', darkBg: '#1D1A24', darkCard: '#282432' },
  { id: 'tealturquoise', label: '青蓝绿松石', lightPrimary: '#006874', darkPrimary: '#4FD8EB', lightContainer: '#97F0FF', darkContainer: '#004F58', lightBg: '#F2F9F7', lightCard: '#E6EEEC', lightNav: '#DFEFEC', lightDivider: '#CBDCD8', darkBg: '#101517', darkCard: '#172023' },
  { id: 'tidal_wave', label: '潮汐波', lightPrimary: '#0061A4', darkPrimary: '#9ECAFF', lightContainer: '#D1E4FF', darkContainer: '#00497D', lightBg: '#F6FAFF', lightCard: '#E8EFF5', lightNav: '#E5ECF1', lightDivider: '#CADAEA', darkBg: '#0E141B', darkCard: '#161E29' },
  { id: 'yinyang', label: '阴阳', lightPrimary: '#000000', darkPrimary: '#FFFFFF', lightContainer: '#E2E2E2', darkContainer: '#3A3A3A', lightBg: '#FDFDFD', lightCard: '#EEEEEE', lightNav: '#E8E8E8', lightDivider: '#DADADA', darkBg: '#121212', darkCard: '#1E1E1E' },
  { id: 'yotsuba', label: '四叶', lightPrimary: '#AE3200', darkPrimary: '#FFB59D', lightContainer: '#FFDBCF', darkContainer: '#852400', lightBg: '#FFFAF6', lightCard: '#F6EBE7', lightNav: '#F1E7E4', lightDivider: '#E4D4CB', darkBg: '#191210', darkCard: '#241A17' },
  { id: 'tokyonight', label: '东京夜', lightPrimary: '#2E59A8', darkPrimary: '#7AA2F7', lightContainer: '#D7E2FF', darkContainer: '#1F3B73', lightBg: '#E1E2E7', lightCard: '#D0D5E3', lightNav: '#C1C9DF', lightDivider: '#A8AECB', darkBg: '#161822', darkCard: '#1F2335' },
  { id: 'monochrome', label: '单色', lightPrimary: '#262626', darkPrimary: '#E5E5E5', lightContainer: '#E0E0E0', darkContainer: '#3B3B3B', lightBg: '#FFFFFF', lightCard: '#F4F4F4', lightNav: '#ECECEC', lightDivider: '#DADADA', darkBg: '#121212', darkCard: '#1C1C1C' }
];

export const TABLET_UI_MODE_OPTIONS: TabletUiMode[] = ['automatic', 'always', 'landscape', 'never'];
export const TABLET_UI_MODE_LABELS: string[] = ['自动', '始终开启', '仅横屏', '关闭'];

export interface ThemeTokens {
  readonly isDark: boolean;
  readonly amoled: boolean;
  readonly preset: AppThemePreset;
  readonly primary: string;
  readonly onPrimary: string;
  readonly primaryContainer: string;
  readonly background: string;
  readonly shellBackground: string;
  readonly cardBg: string;
  readonly navBg: string;
  readonly textPrimary: string;
  readonly textSecondary: string;
  readonly errorText: string;
  readonly successText: string;
  readonly divider: string;
  readonly border: string;
  readonly highlightBg: string;
}

export function isAppThemeMode(value: string): boolean {
  return value === 'system' || value === 'light' || value === 'dark';
}

export function isAppThemePreset(value: string): boolean {
  return APP_THEME_OPTIONS.some((option: AppThemeOption): boolean => option.id === value);
}

export function isTabletUiMode(value: string): boolean {
  return value === 'automatic' || value === 'always' || value === 'landscape' || value === 'never';
}

export function findThemeOption(preset: AppThemePreset): AppThemeOption {
  const matched = APP_THEME_OPTIONS.find((option: AppThemeOption): boolean => option.id === preset);
  return matched ?? APP_THEME_OPTIONS[0];
}

export function readableThemeAccent(accent: string, surface: string, text: string): string {
  const foreground: number = themeLuminance(accent);
  const background: number = themeLuminance(surface);
  const contrast: number = (Math.max(foreground, background) + 0.05) / (Math.min(foreground, background) + 0.05);
  return contrast >= 4.5 ? accent : text;
}

export function isLightThemeColor(color: string): boolean {
  return /^#[0-9a-f]{6}$/i.test(color) && themeLuminance(color) > 0.5;
}

function themeLuminance(color: string): number {
  const components: number[] = [1, 3, 5].map((index: number): number => {
    const value: number = Number.parseInt(color.substring(index, index + 2), 16) / 255;
    return value <= 0.04045 ? value / 12.92 : Math.pow((value + 0.055) / 1.055, 2.4);
  });
  return 0.2126 * components[0] + 0.7152 * components[1] + 0.0722 * components[2];
}

export function resolveThemeTokens(
  mode: AppThemeMode,
  systemDark: boolean,
  amoled: boolean,
  preset: AppThemePreset
): ThemeTokens {
  const isDark: boolean = mode === 'dark' || (mode === 'system' && systemDark);
  const option: AppThemeOption = findThemeOption(preset);
  if (!isDark) {
    return {
      isDark: false,
      amoled: false,
      preset: option.id,
      primary: option.lightPrimary,
      onPrimary: '#FFFFFF',
      primaryContainer: option.lightContainer,
      background: option.lightBg,
      shellBackground: option.lightBg,
      cardBg: option.lightCard,
      navBg: option.lightNav,
      textPrimary: '#1D1B20',
      textSecondary: '#49454F',
      errorText: '#AD241D',
      successText: '#126735',
      divider: option.lightDivider,
      border: option.id === 'default' ? '#847D89' : '#79747E',
      highlightBg: option.lightContainer
    };
  }
  const pureBlack: boolean = amoled;
  return {
    isDark: true,
    amoled: pureBlack,
    preset: option.id,
    primary: option.darkPrimary,
    onPrimary: option.id === 'yinyang' || option.id === 'monochrome' ? '#000000' : '#1D1B20',
    primaryContainer: option.darkContainer,
    background: pureBlack ? '#000000' : option.darkBg,
    shellBackground: pureBlack ? '#000000' : option.darkBg,
    cardBg: pureBlack ? '#121212' : option.darkCard,
    navBg: pureBlack ? '#0A0A0A' : option.darkCard,
    textPrimary: '#E6E0E9',
    textSecondary: '#CAC4D0',
    errorText: '#FFB4AB',
    successText: '#81D99F',
    divider: pureBlack ? '#262626' : '#36323D',
    border: '#938F99',
    highlightBg: option.darkContainer
  };
}

export function resolveTabletUi(mode: TabletUiMode, width: number, height: number): boolean {
  if (mode === 'always') return true;
  if (mode === 'never') return false;
  if (mode === 'landscape') return width > height;
  return width >= 840 || (width >= 600 && height >= 700);
}
