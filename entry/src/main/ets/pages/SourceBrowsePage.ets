import { SearchKeyboardAvoidance } from './components/SearchKeyboardAvoidance';
import { sourcePreferences } from '../core/data/SourcePreferences';
import { ManwaCoverImage } from './components/ManwaCoverImage';
import { isManwaCoverUri } from '../core/source/ManwaPageFormat';
import { backDispatcher } from '../core/navigation/BackDispatcher';
import { SourceCatalogEntry } from '../core/source/SourceCatalog';
import { adapterSupports, SourceAdapter, SourceExploreCategory, SourceMangaPage, SourceMangaResult } from '../core/source/SourceAdapterContracts';
import { sourceRuntime } from '../core/source/SourceRuntime';
import { RequestCancellation } from '../core/source/rules/LegadoHttp';
import { LibraryRepository } from '../core/library/LibraryRepository';
import { MangaSummary } from '../core/domain/Models';
import { libraryRuntime } from '../core/data/LibraryRuntime';
import { setSourceMangaFavorite } from '../core/data/LibraryUpdateRuntime';
import { readableThemeAccent } from '../core/data/ThemePalette';
import { SourceMangaPage as SourceMangaDetailPage } from './SourceMangaPage';
import { SourceLogo } from './components/SourceLogo';
import { pageMotion, searchMotion, searchResultMotion } from './components/PageMotion';

const RESULT_BATCH_SIZE: number = 16;

@Component
struct SourceBrowseCover {
  @Prop @Watch('resetImage') uri: string = '';
  @StorageProp('appThemeCardBg') private themeCardBg: string = '#F3EDF7';
  @StorageProp('appThemeSubtext') private themeSubtext: string = '#49454F';
  @State private loaded: boolean = false;
  @State private failed: boolean = false;

  private resetImage(): void {
    this.loaded = false;
    this.failed = false;
  }

  build() {
    Stack() {
      if (isManwaCoverUri(this.uri)) {
        ManwaCoverImage({ uri: this.uri, coverRatio: 0.75, fallback: '无封面' })
      } else {
        if (!this.loaded) {
          Text(this.uri && !this.failed ? '封面加载中' : '无封面').fontSize(11).fontColor(this.themeSubtext)
        }
        if (this.uri && !this.failed) {
          Image(this.uri).width('100%').height('100%').objectFit(ImageFit.Cover)
            .opacity(this.loaded ? 1 : 0)
            .animation({ duration: 130, curve: Curve.Friction })
            .onComplete((event) => { if (event?.loadingStatus === 1) this.loaded = true; })
            .onError(() => {
              this.loaded = false;
              this.failed = true;
            })
        }
      }
    }
    .width('100%').aspectRatio(0.75).backgroundColor(this.themeCardBg)
    .accessibilityLevel('no-hide-descendants')
  }
}

@Component
export struct SourceFavoriteBadge {
  @Prop title: string = '';
  @Prop favorite: boolean = false;
  @Prop saving: boolean = false;
  onToggle: () => void = (): void => {};
  @StorageProp('appThemeCardBg') private themeCardBg: string = '#F3EDF7';
  @StorageProp('appThemeDivider') private themeDivider: string = '#E6E0E9';
  @StorageProp('appThemePrimary') private themePrimary: string = '#6750A4';
  @StorageProp('appThemeOnPrimary') private themeOnPrimary: string = '#FFFFFF';

  build() {
    Button({ type: ButtonType.Circle }) {
      Stack() {
        if (this.saving) {
          LoadingProgress().width(12).height(12).color(this.favorite ? this.themeOnPrimary : this.themePrimary)
        } else {
          SymbolGlyph(this.favorite ? $r('sys.symbol.checkmark') : $r('sys.symbol.plus'))
            .fontSize(12).fontColor([this.favorite ? this.themeOnPrimary : this.themePrimary])
        }
      }
      .width(20).height(20).borderRadius(10)
      .translate({ x: 3, y: -3 })
      .backgroundColor(this.favorite ? this.themePrimary : '#E6' + this.themeCardBg.substring(1))
      .border({ width: this.favorite ? 0 : 1, color: this.themeDivider, radius: 10 })
    }
    .width(34).height(34).padding(0).margin({ top: 4, right: 4 })
    .backgroundColor(Color.Transparent)
    .accessibilityText(this.saving ? '正在更新书架' :
      (this.favorite ? `将${this.title}移出书架` : `将${this.title}加入书架`))
    .accessibilitySelected(this.favorite)
    .hitTestBehavior(HitTestMode.Block)
    .onClick(() => { if (!this.saving) this.onToggle(); })
  }
}

@Component
export struct SourceBrowsePage {
  @Prop tabletLayout: boolean = false;
  @StorageProp('appBottomInset') private bottomInset: number = 0;
  @StorageProp('appThemeBg') private themeBg: string = '#FFFBFE';
  @StorageProp('appThemeCardBg') private themeCardBg: string = '#F3EDF7';
  @StorageProp('appThemeText') private themeText: string = '#1D1B20';
  @StorageProp('appThemeSubtext') private themeSubtext: string = '#49454F';
  @StorageProp('appThemeDivider') private themeDivider: string = '#E6E0E9';
  @StorageProp('appThemePrimary') private themePrimary: string = '#6750A4';
  @StorageProp('appThemePrimaryContainer') private themePrimaryContainer: string = '#EADDFF';
  @StorageProp('appThemeOnPrimary') private themeOnPrimary: string = '#FFFFFF';
  @StorageProp('appThemeDark') private dark: boolean = false;
  @Prop source: SourceCatalogEntry = { sourceId: '', extensionId: '', name: '', lang: '', kind: 'native', version: '', enabled: false, capabilities: [] };
  @Prop initialQuery: string = '';
  @Prop migrationOriginId: string = '';
  onMigrationCommitted: (replaced: boolean) => void = (_replaced: boolean): void => {};
  @Link open: boolean;
  @Link readerOpen: boolean;
  @Link selectedMangaId: string;
  @Link selectedChapterId: string;
  @Link readerTitle: string;
  @State private query: string = '';
  private readonly searchKeyboard: SearchKeyboardAvoidance = new SearchKeyboardAvoidance();
  @State private results: SourceMangaResult[] = [];
  @State private loading: boolean = false;
  @State private supportsExplore: boolean = false;
  @State private supportsSearch: boolean = true;
  @State private adapterReady: boolean = false;
  @State private searched: boolean = false;
  @State private shelfError: string = '';
  @State private errorMessage: string = '';
  @State private mode: string = '搜索';
  @State private categories: SourceExploreCategory[] = [];
  @State private activeCategory: string = '';
  @State private page: number = 1;
  @State private visibleLimit: number = RESULT_BATCH_SIZE;
  @State private hasNextPage: boolean = false;
  @State private savingFavoriteIds: string[] = [];
  @State private favoriteIds: string[] = [];
  @State private hideInLibrary: boolean = false;
  @State @Watch('onDetailsChanged') private detailsOpen: boolean = false;
  @State private detailsRemoteId: string = '';
  @State private detailsTitle: string = '';
  private readonly repository: LibraryRepository = libraryRuntime.getRepository();
  private readonly resultsScroller: Scroller = new Scroller();
  private adapter?: SourceAdapter;
  private submittedQuery: string = '';
  private shelfReadId: number = 0;
  private listGeneration: number = 0;
  private requestId: number = 0;
  private listRequest?: RequestCancellation;
  private focusSearchOnMount: boolean = false;
  private retryRequest?: () => void;

  aboutToDisappear(): void {
    this.requestId++;
    this.shelfReadId++;
    this.listGeneration++;
    this.cancelListRequest();
    backDispatcher.remove('sourceBrowse');
  }

  aboutToAppear(): void {
    backDispatcher.register('sourceBrowse', (): boolean => {
      // Defensive: MainPage.onBackPress checks the readerOpen branch FIRST and
      // returns before dispatching to the browse tab, so the 'reader' handler owns
      // the first back. Never consume a back while the reader is still open — that
      // would collapse two levels (reader + detail) into one press and skip the
      // detail page. `readerOpen` is a two-way @Link from MainPage, so it is already
      // false when the next back legitimately reaches this handler.
      if (this.readerOpen) return false;
      if (!this.detailsOpen) return false;
      if (backDispatcher.dispatch(['sourceManga'])) return true;
      this.detailsOpen = false;
      return true;
    });
    if (this.initialQuery) this.query = this.initialQuery;
    sourcePreferences.hideInLibraryItems().then((enabled: boolean) => {
      this.hideInLibrary = enabled;
      return this.refreshFavorites();
    }).catch(() => { this.shelfError = '无法读取浏览设置'; });
    this.initAdapter();
  }

  private initAdapter(): void {
    const initialRequest = ++this.requestId;
    this.retryRequest = undefined;
    this.loading = true;
    this.errorMessage = '';
    sourceRuntime.getAdapter(this.source).then((adapter: SourceAdapter) => {
      if (initialRequest !== this.requestId || !this.open) return;
      this.adapter = adapter;
      this.adapterReady = true;
      this.supportsExplore = adapterSupports(adapter, 'explore');
      this.supportsSearch = adapterSupports(adapter, 'search');
      if (this.supportsSearch && this.query.trim().length > 0) {
        this.search();
      } else if (this.supportsExplore) {
        this.switchMode('发现');
      } else {
        this.loading = false;
      }
    }).catch((error: Error) => {
      if (initialRequest !== this.requestId || !this.open) return;
      this.errorMessage = error.message || '无法打开图源';
      this.loading = false;
      this.retryRequest = () => this.initAdapter();
    });
  }

  private changeListContext(): void {
    this.listGeneration++;
    this.requestId++;
    this.cancelListRequest();
    this.results = [];
    this.visibleLimit = RESULT_BATCH_SIZE;
    this.hasNextPage = false;
    this.searched = false;
    this.loading = false;
    this.errorMessage = '';
    this.retryRequest = undefined;
    this.page = 1;
    this.resultsScroller.scrollTo({ xOffset: 0, yOffset: 0 });
    if (this.shelfError === '加入书架失败' || this.shelfError === '移出书架失败' ||
      this.shelfError === '书架已更新，但无法刷新状态') {
      this.shelfError = '';
    }
  }

  private cancelListRequest(): void {
    this.listRequest?.cancel();
    this.listRequest = undefined;
  }

  private changeQuery(value: string): void {
    this.query = value;
    if (!value.trim() && this.submittedQuery.length > 0) this.search();
  }

  private search(): void {
    const adapter: SourceAdapter | undefined = this.adapter;
    if (!adapter || !this.supportsSearch) return;
    this.changeListContext();
    const query = this.query.trim();
    this.submittedQuery = query;
    if (query) this.run((cancellation: RequestCancellation) => adapter.search(query, 1, cancellation));
  }

  private submitSearch(): void {
    this.getUIContext().getFocusController().clearFocus();
    this.search();
  }

  private loadExplore(categoryId: string): void {
    this.changeListContext();
    const adapter: SourceAdapter | undefined = this.adapter;
    if (!adapter) return;
    this.activeCategory = categoryId;
    this.mode = '发现';
    this.run((cancellation: RequestCancellation) => adapter.getExplore(categoryId, 1, cancellation));
  }

  private loadMore(): void {
    const adapter: SourceAdapter | undefined = this.adapter;
    if (!adapter || this.loading) return;
    if (this.visibleResults().length > this.visibleLimit) {
      this.visibleLimit += RESULT_BATCH_SIZE;
      return;
    }
    if (!this.hasNextPage) return;
    const next: number = this.page + 1;
    const category = this.activeCategory;
    const query = this.submittedQuery;
    this.run(this.mode === '发现' ? (cancellation: RequestCancellation) => adapter.getExplore(category, next, cancellation) :
      (cancellation: RequestCancellation) => adapter.search(query, next, cancellation), true);
  }

  private run(request: (cancellation: RequestCancellation) => Promise<SourceMangaPage>, append: boolean = false): void {
    const id = ++this.requestId;
    this.cancelListRequest();
    const cancellation = new RequestCancellation();
    this.listRequest = cancellation;
    this.retryRequest = undefined;
    this.loading = true;
    this.errorMessage = '';
    const priorCount: number = Math.min(this.visibleLimit, this.visibleResults().length);
    request(cancellation).then((result: SourceMangaPage) => {
      if (id !== this.requestId || !this.open) return;
      const seen: Set<string> = new Set<string>();
      const items = append ? this.results.concat(result.items) : result.items;
      this.results = items.filter((item: SourceMangaResult): boolean => {
        if (seen.has(item.remoteId)) return false;
        seen.add(item.remoteId);
        return true;
      });
      if (append) this.visibleLimit = priorCount + RESULT_BATCH_SIZE;
      this.page = append ? this.page + 1 : 1;
      this.hasNextPage = result.hasNextPage;
      this.loading = false;
      this.searched = this.mode === '发现' || this.submittedQuery.length > 0;
    }).catch((error: Error) => {
      if (id !== this.requestId || !this.open) return;
      if (!append) this.results = [];
      this.hasNextPage = false;
      this.retryRequest = () => this.run(request, append);
      this.errorMessage = error.message || '无法加载书源结果';
      this.loading = false;
      this.searched = true;
    }).finally(() => {
      if (this.listRequest === cancellation) this.listRequest = undefined;
    });
  }

  private async refreshFavorites(saveGeneration?: number): Promise<void> {
    const id = ++this.shelfReadId;
    try {
      const favorites = await this.repository.listManga(undefined, undefined, true);
      if (id !== this.shelfReadId || !this.open) return;
      if (this.shelfError === '无法读取书架状态' || this.shelfError === '书架已更新，但无法刷新状态') {
        this.shelfError = '';
      }
      this.favoriteIds = favorites.filter((item: MangaSummary): boolean =>
        item.sourceId === this.source.sourceId).map((item: MangaSummary): string => item.id);
    } catch (_) {
      if (id === this.shelfReadId && this.open &&
        (saveGeneration === undefined || saveGeneration === this.listGeneration)) {
        this.shelfError = saveGeneration === undefined ? '无法读取书架状态' : '书架已更新，但无法刷新状态';
      }
    }
  }

  private onDetailsChanged(): void {
    if (!this.detailsOpen) this.refreshFavorites();
  }

  private visibleResults(): SourceMangaResult[] {
    return this.results.filter((item: SourceMangaResult): boolean =>
      !this.hideInLibrary || !this.favoriteIds.includes(`${item.sourceId}:${item.remoteId}`));
  }

  private toggleFavorite(item: SourceMangaResult): void {
    const id = `${item.sourceId}:${item.remoteId}`;
    if (this.savingFavoriteIds.includes(id)) return;
    const favorite = !this.favoriteIds.includes(id);
    const generation = this.listGeneration;
    this.savingFavoriteIds = this.savingFavoriteIds.concat([id]);
    this.shelfError = '';
    setSourceMangaFavorite(this.repository, item, favorite)
      .then(() => {
        if (!this.open) return;
        const otherIds = this.favoriteIds.filter((itemId: string) => itemId !== id);
        this.favoriteIds = favorite ? otherIds.concat([id]) : otherIds;
        return this.refreshFavorites(generation);
      })
      .catch(() => {
        if (this.open && generation === this.listGeneration) {
          this.shelfError = favorite ? '加入书架失败' : '移出书架失败';
        }
      })
      .finally(() => { this.savingFavoriteIds = this.savingFavoriteIds.filter((itemId: string) => itemId !== id); });
  }

  private openDetails(item: SourceMangaResult): void {
    this.detailsRemoteId = item.remoteId;
    this.detailsTitle = item.title;
    this.detailsOpen = true;
  }

  private switchMode(mode: string): void {
    if (this.mode === mode) return;
    this.mode = mode;
    this.submittedQuery = '';
    if (mode === '发现' && this.activeCategory) {
      this.loadExplore(this.activeCategory);
      return;
    }
    this.changeListContext();
    const adapter: SourceAdapter | undefined = this.adapter;
    if (mode !== '发现' || !adapter) return;
    this.run(async (cancellation: RequestCancellation): Promise<SourceMangaPage> => {
      const items = await adapter.listExploreCategories();
      cancellation.throwIfCancelled();
      if (!this.open) return { items: [], hasNextPage: false };
      this.categories = items;
      if (items.length > 0) {
        this.activeCategory = items[0].id;
        return adapter.getExplore(items[0].id, 1, cancellation);
      }
      if (this.supportsSearch) {
        this.supportsExplore = false;
        this.mode = '搜索';
      }
      return { items: [], hasNextPage: false };
    });
  }

  private emptyHint(): string {
    if (this.mode === '发现') return '该分类暂时没有内容';
    if (!this.supportsSearch) return '此图源暂时没有可用的浏览入口';
    return this.searched ? '没有找到相关漫画' : '输入关键词搜索漫画';
  }

  private accentOn(surface: string): string {
    return readableThemeAccent(this.themePrimary, surface, this.themeText);
  }

  @Builder
  private header() {
    Column({ space: 8 }) {
      Row({ space: 7 }) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.arrow_left')).fontSize(20).fontColor([this.themeText])
        }
        .width(44).height(44).padding(0).backgroundColor(Color.Transparent)
        .accessibilityText('返回').onClick(() => { this.open = false; })
        SourceLogo({ iconUrl: this.source.iconUrl ?? '', title: this.source.name, logoSize: 30, cornerRadius: 8 })
        Text(this.source.name)
          .fontSize(18).fontWeight(FontWeight.Medium).fontColor(this.themeText)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
        if (this.supportsSearch && this.supportsExplore) {
          Row({ space: 2 }) {
            ForEach(['发现', '搜索'], (item: string) => {
              Button() {
                Row({ space: 4 }) {
                  if (item === '搜索') {
                    SymbolGlyph($r('sys.symbol.magnifyingglass')).fontSize(16)
                      .fontColor([this.mode === item ? this.accentOn(this.themePrimaryContainer) : this.themeSubtext])
                      .accessibilityLevel('no')
                  }
                  Text(item).fontSize(13).fontWeight(this.mode === item ? FontWeight.Medium : FontWeight.Regular)
                    .fontColor(this.mode === item ? this.accentOn(this.themePrimaryContainer) : this.themeSubtext)
                }
              }
                .height(38).padding({ left: 10, right: 10 })
                .backgroundColor(this.mode === item ? this.themePrimaryContainer : Color.Transparent)
                .accessibilitySelected(this.mode === item)
                .onClick(() => {
                  if (item === '搜索' && this.mode === item) {
                    focusControl.requestFocus('sourceBrowseSearchInput');
                    return;
                  }
                  this.focusSearchOnMount = item === '搜索';
                  if (!this.focusSearchOnMount) this.getUIContext().getFocusController().clearFocus();
                  this.switchMode(item);
                })
            }, (item: string) => item)
          }
          .padding(2).borderRadius(24).backgroundColor(this.themeCardBg)
        } else if (this.adapterReady) {
          Text(this.source.kind === 'legado' ? '图源规则' : '内置书源')
            .fontSize(12).fontColor(this.themeSubtext).padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .borderRadius(18).backgroundColor(this.themeCardBg)
        }
      }
      .width('100%').height(48)
      if (this.mode === '发现' && this.categories.length > 0) {
        Scroll() {
          Row({ space: 8 }) {
            ForEach(this.categories, (item: SourceExploreCategory) => {
              Button(item.name)
                .height(36).fontSize(13).padding({ left: 13, right: 13 })
                .backgroundColor(this.activeCategory === item.id ? this.themePrimaryContainer : this.themeCardBg)
                .fontColor(this.activeCategory === item.id ? this.accentOn(this.themePrimaryContainer) : this.themeSubtext)
                .accessibilitySelected(this.activeCategory === item.id)
                .onClick(() => { if (this.activeCategory !== item.id) this.loadExplore(item.id); })
            }, (item: SourceExploreCategory) => item.id)
          }
        }
        .width('100%').align(Alignment.Start).scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
      } else if (this.mode === '搜索' && this.supportsSearch) {
        Row({ space: 8 }) {
          TextInput({ placeholder: '搜索漫画', text: this.query })
            .onFocus(() => this.searchKeyboard.resize(this.getUIContext()))
            .onBlur(() => this.searchKeyboard.restore())
            .onDisAppear(() => this.searchKeyboard.restore())
            .id('sourceBrowseSearchInput').height(42).layoutWeight(1).fontSize(14).fontColor(this.themeText)
            .placeholderColor(this.themeSubtext).caretColor(this.themePrimary)
            .backgroundColor(this.themeCardBg).border({ width: 1, color: this.themeDivider, radius: 22 })
            .enterKeyType(EnterKeyType.Search)
            .onAppear(() => {
              if (!this.open || !this.focusSearchOnMount) return;
              this.focusSearchOnMount = false;
              focusControl.requestFocus('sourceBrowseSearchInput');
            })
            .onChange((value: string) => this.changeQuery(value))
            .onSubmit((_key: EnterKeyType, event: SubmitEvent) => { this.query = event.text; this.submitSearch(); })
          Button('搜索')
            .height(42).fontSize(14).backgroundColor(this.themePrimary).fontColor(this.themeOnPrimary)
            .enabled(this.adapterReady).onClick(() => this.submitSearch())
        }
        .width('100%').transition(searchMotion())
      }
    }
    .width('100%').padding({ left: 12, right: 12, bottom: 9 }).backgroundColor(this.themeBg)
  }

  @Builder
  private resultCard(item: SourceMangaResult, id: string) {
    Stack({ alignContent: Alignment.TopEnd }) {
      Column() {
        SourceBrowseCover({ uri: item.coverUri ?? '' })
        Text(item.title).width('100%').height(34).padding({ left: 5, right: 5 }).fontSize(12).lineHeight(16)
          .fontWeight(FontWeight.Medium).fontColor(this.themeText)
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          .accessibilityText(item.title)
        Text(item.author ?? '').width('100%').height(15).padding({ left: 5, right: 5 }).fontSize(10).fontColor(this.themeSubtext)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%').padding({ bottom: 5, left: 0, right: 0 })
      .onClick(() => this.openDetails(item))
      SourceFavoriteBadge({ title: item.title, favorite: this.favoriteIds.includes(id),
        saving: this.savingFavoriteIds.includes(id), onToggle: () => { this.toggleFavorite(item); } })
    }
    .width('100%').backgroundColor(this.themeCardBg)
    .border({ width: 1, color: this.themeDivider, radius: 10 }).clip(true)
  }

  @Builder
  private errorBanner(message: string, retry: boolean) {
    Row({ space: 8 }) {
      Text(message).fontSize(13).fontColor(this.dark ? '#FFB4AB' : '#B3261E').layoutWeight(1)
      if (retry) {
        Button('重试').height(36).fontSize(13)
          .fontColor(this.accentOn(this.themeCardBg)).backgroundColor(this.themeCardBg)
          .onClick(() => { this.retryRequest?.(); })
      }
    }
    .width('100%').padding(10).borderRadius(10)
    .backgroundColor(this.dark ? '#3B1419' : '#FEE2E2')
  }

  @Builder
  private browse() {
    Column() {
      this.header()
      Divider().color(this.themeDivider)
      Scroll(this.resultsScroller) {
        Column({ space: 12 }) {
          if (this.shelfError) this.errorBanner(this.shelfError, false)
          GridRow({ columns: 4, gutter: { x: 8, y: 10 } }) {
            ForEach(this.visibleResults().slice(0, this.visibleLimit), (item: SourceMangaResult) => {
              GridCol({ span: 1 }) {
                this.resultCard(item, item.sourceId + ':' + item.remoteId)
              }.transition(this.mode === '搜索' ? searchResultMotion() : TransitionEffect.IDENTITY)
            }, (item: SourceMangaResult) => item.remoteId + ':' + (item.coverUri ?? ''))
          }
          .width('100%').alignItems(ItemAlign.Start)
          if (this.errorMessage) {
            this.errorBanner(this.errorMessage, this.retryRequest !== undefined)
          } else if (this.loading) {
            Row({ space: 8 }) {
              LoadingProgress().width(22).height(22).color(this.themePrimary)
              Text('正在加载作品…').fontSize(14).fontColor(this.themeSubtext)
            }
            .padding(14)
          } else {
            if (this.visibleResults().length === 0) {
              Text(this.emptyHint()).fontSize(15).fontColor(this.themeSubtext).padding(20)
            }
            if (this.hasNextPage || this.visibleResults().length > this.visibleLimit) {
              Button('加载更多')
                .height(42).fontSize(14).fontColor(this.accentOn(this.themeCardBg)).backgroundColor(this.themeCardBg)
                .padding({ left: 22, right: 22 }).onClick(() => this.loadMore())
            }
          }
        }
        .width('100%').constraintSize({ maxWidth: 560 })
        .padding({ left: 12, right: 12, top: 12, bottom: 16 })
      }
      .width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off)
      .contentEndOffset(this.bottomInset)
      .onClick(() => { if (this.mode === '搜索') this.getUIContext().getFocusController().clearFocus(); })
    }
    .width('100%').height('100%').backgroundColor(this.themeBg)
    .enabled(!this.detailsOpen)
    .accessibilityLevel(this.detailsOpen ? 'no-hide-descendants' : 'auto')
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      this.browse()
      if (this.detailsOpen) {
        Column() {
          SourceMangaDetailPage({
            tabletLayout: this.tabletLayout,
            source: this.source,
            remoteId: this.detailsRemoteId,
            initialTitle: this.detailsTitle,
            migrationOriginId: this.migrationOriginId,
            onMigrationCommitted: this.onMigrationCommitted,
            open: this.detailsOpen,
            readerOpen: this.readerOpen,
            selectedMangaId: this.selectedMangaId,
            selectedChapterId: this.selectedChapterId,
            readerTitle: this.readerTitle
          })
        }.width('100%').height(LayoutPolicy.matchParent)
          .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.BOTTOM]).transition(pageMotion())
      }
    }
    .width('100%').height(LayoutPolicy.matchParent).backgroundColor(this.themeBg)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.BOTTOM])
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
  }
}
