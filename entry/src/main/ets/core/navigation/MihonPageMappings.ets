import { RouteState } from './MihonRouteController';

export type MihonRoute =
  | 'home'
  | 'library'
  | 'updates'
  | 'history'
  | 'browse'
  | 'globalSearch'
  | 'mangaDetails'
  | 'reader'
  | 'downloads'
  | 'extensions'
  | 'settings'
  | 'backup'
  | 'about';

export interface PageMapping {
  readonly route: MihonRoute;
  readonly sourceFiles: string[];
  readonly status: 'planned' | 'scaffolded' | 'implemented';
  readonly notes: string;
}

export const MIHON_PAGE_MAPPINGS: PageMapping[] = [
  { route: 'home', sourceFiles: ['ui/home/HomeScreen.kt'], status: 'scaffolded', notes: 'Main shell and bottom navigation' },
  { route: 'library', sourceFiles: ['presentation/category/CategoryScreen.kt'], status: 'scaffolded', notes: 'ArkData-backed library list; category behavior pending' },
  { route: 'updates', sourceFiles: ['presentation/updates/UpdatesScreen.kt', 'ui/more/NewUpdateScreen.kt'], status: 'planned', notes: 'Unread chapter update list' },
  { route: 'history', sourceFiles: ['presentation/history/HistoryScreen.kt'], status: 'planned', notes: 'Reading history' },
  { route: 'browse', sourceFiles: ['presentation/browse/SourcesScreen.kt', 'presentation/browse/BrowseSourceScreen.kt', 'ui/browse/source/browse/BrowseSourceScreen.kt'], status: 'scaffolded', notes: 'Extension source catalog' },
  { route: 'globalSearch', sourceFiles: ['presentation/browse/GlobalSearchScreen.kt', 'ui/browse/source/globalsearch/GlobalSearchScreen.kt'], status: 'planned', notes: 'Cross-source search' },
  { route: 'mangaDetails', sourceFiles: ['presentation/manga/MangaScreen.kt', 'ui/manga/MangaScreen.kt'], status: 'planned', notes: 'Manga details and chapters' },
  { route: 'reader', sourceFiles: ['ui/reader/ReaderActivity.kt', 'ui/reader/viewer', 'presentation/reader'], status: 'scaffolded', notes: 'Basic page reader; advanced viewers pending' },
  { route: 'downloads', sourceFiles: ['ui/download/DownloadQueueScreen.kt'], status: 'planned', notes: 'Download queue' },
  { route: 'extensions', sourceFiles: ['presentation/browse/ExtensionsScreen.kt', 'presentation/browse/ExtensionDetailsScreen.kt', 'ui/browse/extension'], status: 'planned', notes: 'Extension lifecycle UI' },
  { route: 'settings', sourceFiles: ['presentation/more/settings', 'ui/setting/SettingsScreen.kt'], status: 'planned', notes: 'Settings hierarchy' },
  { route: 'backup', sourceFiles: ['presentation/more/settings/screen/data'], status: 'implemented', notes: 'protobuf/gzip .tachibk encode+decode, preview, batched transactional merge restore with resume, and local library export (design §10/§79/§96)' },
  { route: 'about', sourceFiles: ['presentation/more/settings/screen/about'], status: 'planned', notes: 'Licenses and diagnostics' }
];

export function routeFromState(state: RouteState): MihonRoute {
  return state.route as MihonRoute;
}
