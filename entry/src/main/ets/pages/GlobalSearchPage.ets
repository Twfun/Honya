import { SearchKeyboardAvoidance } from './components/SearchKeyboardAvoidance';
import { pageMotion, SEARCH_RESULT_MOTION, searchResultMotion } from './components/PageMotion';
import { libraryRuntime } from '../core/data/LibraryRuntime';
import { setSourceMangaFavorite } from '../core/data/LibraryUpdateRuntime';
import { sourcePreferences } from '../core/data/SourcePreferences';
import { readableThemeAccent } from '../core/data/ThemePalette';
import { MangaSummary } from '../core/domain/Models';
import { i18n } from '@kit.LocalizationKit';
import { backDispatcher } from '../core/navigation/BackDispatcher';
import { SourceCatalogEntry } from '../core/source/SourceCatalog';
import { SourceMangaResult } from '../core/source/SourceAdapterContracts';
import { compareSearchOutcomes, SourceSearchOutcome } from '../core/source/GlobalSearchRuntime';
import { sourceRuntime } from '../core/source/SourceRuntime';
import { RequestCancellation } from '../core/source/rules/LegadoHttp';
import { SourceBrowsePage, SourceFavoriteBadge } from './SourceBrowsePage';
import { SourceMangaPage } from './SourceMangaPage';

import { ManwaCoverImage } from './components/ManwaCoverImage';
import { isManwaCoverUri } from '../core/source/ManwaPageFormat';

/** Cross-source search over every enabled source, grouped per source like Mihon's GlobalSearchScreen. */
@Component
export struct GlobalSearchPage {
  @Prop tabletLayout: boolean = false;
  @StorageProp('appBottomInset') private bottomInset: number = 0;
  @StorageProp('appThemeBg') private themeBg: string = '#FFFBFE';
  @StorageProp('appThemeCardBg') private themeCardBg: string = '#F3EDF7';
  @StorageProp('appThemePrimary') private themePrimary: string = '#6750A4';
  @StorageProp('appThemeOnPrimary') private themeOnPrimary: string = '#FFFFFF';
  @StorageProp('appThemeHighlight') private themeHighlight: string = '#EADDFF';
  @StorageProp('appThemeText') private themeText: string = '#1D1B20';
  @StorageProp('appThemeSubtext') private themeSubtext: string = '#49454F';
  @StorageProp('appThemeDivider') private themeDivider: string = '#E6E0E9';
  @Link open: boolean;
  @Link readerOpen: boolean;
  @Link selectedMangaId: string;
  @Link selectedChapterId: string;
  @Link readerTitle: string;
  @Prop initialQuery: string = '';
  @Prop migrationOriginId: string = '';
  @Prop migrationOriginSourceId: string = '';
  onMigrationCommitted: (replaced: boolean) => void = (_replaced: boolean): void => {};
  @Prop backHandlerKey: string = 'globalSearch';
  @State pinnedSources: string[] = [];
  @State private onlyShowHasResults: boolean = false;
  @State private pinnedOnly: boolean = false;
  @State private query: string = '';
  @State private submittedQuery: string = '';
  private readonly searchKeyboard: SearchKeyboardAvoidance = new SearchKeyboardAvoidance();
  @State private outcomes: SourceSearchOutcome[] = [];
  @State private pendingSources: SourceCatalogEntry[] = [];
  @State private loading: boolean = false;
  @State private searched: boolean = false;
  @State private errorMessage: string = '';
  @State @Watch('onDetailsChanged') private sourceOpen: boolean = false;
  @State private favoriteIds: string[] = [];
  @State private savingFavoriteIds: string[] = [];
  @State @Watch('onDetailsChanged') private detailsOpen: boolean = false;
  @State private detailsSource: SourceCatalogEntry = { sourceId: '', extensionId: '', name: '', lang: '', kind: 'native', version: '', enabled: false, capabilities: [] };
  @State private previewOnly: boolean = false;
  @State private detailsRemoteId: string = '';
  @State private detailsTitle: string = '';
  private searchCancellation?: RequestCancellation;
  private favoriteReadId: number = 0;
  private searchedPinnedOnly: boolean = false;
  private resultTimer?: number;
  private resultBatch: SourceSearchOutcome[] = [];

  aboutToAppear(): void {
    this.refreshFavorites();
    if (!this.migrationOriginId && this.pinnedSources.length === 0) {
      sourcePreferences.getPinnedSources().then((ids: string[]) => {
        if (this.open) this.pinnedSources = ids;
      }).catch(() => {});
    }
    backDispatcher.register(this.backHandlerKey, (): boolean => {
      if (this.sourceOpen) {
        if (!backDispatcher.dispatch(['sourceBrowse'])) this.sourceOpen = false;
        return true;
      }
      if (!this.detailsOpen) return false;
      if (backDispatcher.dispatch(['sourceManga'])) return true;
      this.detailsOpen = false;
      return true;
    });
    if (this.initialQuery.length > 0) {
      this.query = this.initialQuery;
      this.run();
    }
  }

  aboutToDisappear(): void {
    this.stopSearch();
    this.favoriteReadId++;
    backDispatcher.remove(this.backHandlerKey);
  }

  private onDetailsChanged(): void {
    if (!this.detailsOpen && !this.sourceOpen) this.refreshFavorites();
  }

  private async refreshFavorites(): Promise<void> {
    const readId = ++this.favoriteReadId;
    try {
      const favorites = await libraryRuntime.getRepository().listManga(undefined, undefined, true);
      if (readId === this.favoriteReadId && this.open) this.favoriteIds = favorites.map((item: MangaSummary): string => item.id);
    } catch (_) {
      // Keep the last known badges if the library cannot be read.
    }
  }

  private async toggleFavorite(item: SourceMangaResult): Promise<void> {
    const id = `${item.sourceId}:${item.remoteId}`;
    if (this.savingFavoriteIds.includes(id)) return;
    const favorite = !this.favoriteIds.includes(id);
    this.savingFavoriteIds = this.savingFavoriteIds.concat([id]);
    try {
      await setSourceMangaFavorite(libraryRuntime.getRepository(), item, favorite);
      if (!this.open) return;
      this.favoriteReadId++;
      const otherIds = this.favoriteIds.filter((itemId: string) => itemId !== id);
      this.favoriteIds = favorite ? otherIds.concat([id]) : otherIds;
    } catch (_) {
      if (this.open) {
        try {
          this.getUIContext().getPromptAction().showToast({ message: favorite ? '加入书架失败' : '移出书架失败' });
        } catch (_) {}
      }
    } finally {
      this.savingFavoriteIds = this.savingFavoriteIds.filter((itemId: string) => itemId !== id);
    }
  }

  private clearResultBatch(): void {
    if (this.resultTimer !== undefined) clearTimeout(this.resultTimer);
    this.resultTimer = undefined;
    this.resultBatch = [];
  }

  private stopSearch(): void {
    const cancellation = this.searchCancellation;
    this.searchCancellation = undefined;
    this.clearResultBatch();
    cancellation?.cancel();
  }

  private changeQuery(value: string): void {
    this.query = value;
    if (value.trim() || !this.searched) return;
    this.stopSearch();
    this.submittedQuery = '';
    this.searchedPinnedOnly = false;
    this.outcomes = [];
    this.pendingSources = [];
    this.errorMessage = '';
    this.loading = false;
    this.searched = false;
  }

  private canSubmit(keyword: string = this.query.trim()): boolean {
    return keyword.length > 0 && (!this.loading || keyword !== this.submittedQuery);
  }

  private setSearchScope(pinnedOnly: boolean): void {
    if (this.pinnedOnly === pinnedOnly) return;
    this.getUIContext().animateTo({ duration: 150, curve: Curve.Friction }, () => {
      this.pinnedOnly = pinnedOnly;
    });
    if (!pinnedOnly && this.searchedPinnedOnly) this.run(this.submittedQuery, true);
  }

  private async run(keyword: string = this.query.trim(), expand: boolean = false): Promise<void> {
    if (!this.open || keyword.length === 0 || (!expand && !this.canSubmit(keyword))) return;
    if (!expand) this.getUIContext().getFocusController().clearFocus();
    const cached = expand ? this.outcomes.concat(this.resultBatch) : [];
    this.stopSearch();
    const cancellation = new RequestCancellation();
    this.searchCancellation = cancellation;
    this.submittedQuery = keyword;
    this.searchedPinnedOnly = !this.migrationOriginId && this.pinnedOnly;
    this.loading = true;
    this.searched = true;
    this.outcomes = cached;
    this.pendingSources = [];
    this.errorMessage = '';
    const pinned: string[] = this.pinnedSources.slice();
    const current = (): boolean => this.searchCancellation === cancellation && this.open;
    const compare = (a: SourceSearchOutcome, b: SourceSearchOutcome): number => compareSearchOutcomes(a, b, pinned);
    try {
      let sourceIds: string[] | undefined = this.searchedPinnedOnly ? pinned : undefined;
      if (expand && cached.length > 0) {
        const loaded = new Set(cached.map((item: SourceSearchOutcome): string => item.entry.sourceId));
        const entries = await sourceRuntime.getCatalog().list(true);
        sourceIds = entries.map((entry: SourceCatalogEntry): string => entry.sourceId)
          .filter((id: string): boolean => !loaded.has(id));
      }
      if (!current()) return;
      const items = await sourceRuntime.searchAll(keyword, (outcome: SourceSearchOutcome): void => {
        if (!current()) return;
        this.resultBatch.push(this.withoutMigrationOrigin(outcome));
        if (this.resultTimer !== undefined) return;
        this.resultTimer = setTimeout(() => {
          if (!current()) return;
          const batch = this.resultBatch;
          const completed = new Set(batch.map((item: SourceSearchOutcome): string => item.entry.sourceId));
          this.clearResultBatch();
          this.pendingSources = this.pendingSources.filter((entry: SourceCatalogEntry): boolean =>
            !completed.has(entry.sourceId));
          this.getUIContext().animateTo(SEARCH_RESULT_MOTION, () => {
            this.outcomes = this.outcomes.concat(batch).sort(compare);
          });
        }, 48);
      }, sourceIds, pinned, (entries: SourceCatalogEntry[]): void => {
        if (current()) this.pendingSources = entries;
      }, cancellation);
      if (!current()) return;
      this.pendingSources = [];
      this.getUIContext().animateTo(SEARCH_RESULT_MOTION, () => {
        this.outcomes = cached.concat(items.map((item: SourceSearchOutcome): SourceSearchOutcome =>
          this.withoutMigrationOrigin(item))).sort(compare);
      });
    } catch (error) {
      if (current()) this.errorMessage = error instanceof Error ? error.message : String(error);
    } finally {
      if (current()) {
        this.searchCancellation = undefined;
        this.clearResultBatch();
        this.pendingSources = [];
        this.loading = false;
      }
    }
  }

  private visibleOutcomes(): SourceSearchOutcome[] {
    return this.outcomes.filter((outcome: SourceSearchOutcome): boolean =>
      (!this.pinnedOnly || this.pinnedSources.includes(outcome.entry.sourceId)) &&
      (!this.onlyShowHasResults || (!outcome.error && outcome.items.length > 0)));
  }

  private withoutMigrationOrigin(outcome: SourceSearchOutcome): SourceSearchOutcome {
    if (this.migrationOriginId.length === 0) return outcome;
    const items = outcome.items.filter((item: SourceMangaResult): boolean =>
      `${outcome.entry.sourceId}:${item.remoteId}` !== this.migrationOriginId);
    return { entry: outcome.entry, items, error: outcome.error };
  }

  private openDetails(outcome: SourceSearchOutcome, item: SourceMangaResult, previewOnly: boolean = false): void {
    if (`${outcome.entry.sourceId}:${item.remoteId}` === this.migrationOriginId) return;
    this.previewOnly = previewOnly;
    this.detailsSource = outcome.entry;
    this.detailsRemoteId = item.remoteId;
    this.detailsTitle = item.title;
    this.detailsOpen = true;
  }

  private sourceLanguage(lang: string): string {
    if (!lang) return '其他语言';
    try {
      return i18n.System.getDisplayLanguage(lang, i18n.System.getSystemLanguage()) || lang;
    } catch (_) {
      return lang;
    }
  }

  private filterSelected(kind: 'pinned' | 'all' | 'matches'): boolean {
    if (kind === 'matches') return this.onlyShowHasResults;
    return kind === 'pinned' ? this.pinnedOnly : !this.pinnedOnly;
  }

  @Builder
  private searchFilter(label: string, icon: Resource, kind: 'pinned' | 'all' | 'matches', action: () => void,
    restingColor: ResourceColor = Color.Transparent) {
    Button({ type: ButtonType.Capsule }) {
      Row({ space: 6 }) {
        Image(icon).width(16).height(16).accessibilityLevel('no')
          .fillColor(this.filterSelected(kind) ?
            readableThemeAccent(this.themePrimary, this.themeHighlight, this.themeText) : this.themeSubtext)
        Text(label).fontSize(13).fontWeight(FontWeight.Medium).maxLines(1)
          .fontColor(this.filterSelected(kind) ?
            readableThemeAccent(this.themePrimary, this.themeHighlight, this.themeText) : this.themeSubtext)
      }.padding({ left: 12, right: 12 })
    }
    .height(44)
    .backgroundColor(this.filterSelected(kind) ? this.themeHighlight : restingColor)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
    .accessibilityText(label)
    .accessibilitySelected(this.filterSelected(kind))
    .onClick(action)
  }

  @Builder
  private sourceHeading(entry: SourceCatalogEntry) {
    Row() {
      Column({ space: 2 }) {
        Text(entry.sourceId === this.migrationOriginSourceId ? `▶ ${entry.name}` : entry.name).fontSize(16).fontWeight(FontWeight.Medium)
          .fontColor(this.themeText).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.sourceLanguage(entry.lang)).fontSize(13).fontColor(this.themeSubtext)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      SymbolGlyph($r('sys.symbol.arrow_right')).fontSize(20).fontColor([this.themeSubtext]).accessibilityLevel('no')
    }
    .accessibilityText(entry.sourceId === this.migrationOriginSourceId ? `搜索原作品来源：${entry.name}` : `搜索来源：${entry.name}`)
    .onClick(() => {
      this.detailsSource = entry;
      this.sourceOpen = true;
    })
    .width('100%')
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
        Column() {
          Stack({ alignContent: Alignment.BottomStart }) {
            Row() {
              Button() {
                SymbolGlyph($r('sys.symbol.arrow_left')).fontSize(22).fontColor([this.themeText]).accessibilityLevel('no')
              }
              .width(48).height(48).backgroundColor(Color.Transparent)
              .accessibilityText('返回').onClick(() => {
                this.getUIContext().getFocusController().clearFocus();
                this.open = false;
              })
              TextInput({ placeholder: '搜索…', text: this.query })
                .onFocus(() => this.searchKeyboard.resize(this.getUIContext()))
                .onBlur(() => this.searchKeyboard.restore())
                .onDisAppear(() => this.searchKeyboard.restore())
                .id('globalSearchInput')
                .layoutWeight(1)
                .height(44)
                .fontSize(18)
                .fontColor(this.themeText).placeholderColor(this.themeSubtext).caretColor(this.themePrimary)
                .backgroundColor(Color.Transparent)
                .accessibilityText(this.migrationOriginId ? '迁移搜索' : '全局搜索')
                .cancelButton({ style: CancelButtonStyle.INPUT })
                .onAppear(() => {
                  if (this.open && !this.initialQuery.trim() && !this.migrationOriginId) focusControl.requestFocus('globalSearchInput');
                })
                .onChange((value: string) => this.changeQuery(value))
                .enterKeyType(EnterKeyType.Search)
                .onSubmit((_key: EnterKeyType, event: SubmitEvent) => { this.changeQuery(event.text); this.run(); })
              Button('搜索', { type: ButtonType.Capsule })
                .height(44)
                .fontSize(14).fontWeight(FontWeight.Medium)
                .fontColor(this.themeOnPrimary).backgroundColor(this.themePrimary)
                .margin({ left: 8 })
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .enabled(this.canSubmit())
                .opacity(this.canSubmit() ? 1 : 0.65)
                .onClick(() => { this.run(); })
            }
            .width('100%')
            .height(64)
            .padding({ left: 4, right: 16 })

            if (this.loading && this.pendingSources.length > 0) {
              Progress({
                value: this.outcomes.length,
                total: this.outcomes.length + this.pendingSources.length,
                type: ProgressType.Linear
              }).width('100%').style({ strokeWidth: 2, enableSmoothEffect: true })
                .color(this.themePrimary).backgroundColor(this.themeDivider)
                .accessibilityText(`已查询 ${this.outcomes.length} 个来源，共 ${this.outcomes.length + this.pendingSources.length} 个`)
            }
          }.width('100%')

          Scroll() {
            Row({ space: 10 }) {
              if (!this.migrationOriginId) {
                Row() {
                  this.searchFilter('仅置顶来源', $r('app.media.mihon_search_push_pin'), 'pinned',
                    () => this.setSearchScope(true))
                  this.searchFilter('全部', $r('app.media.mihon_search_done_all'), 'all',
                    () => this.setSearchScope(false))
                }
                .padding(3).borderRadius(26).backgroundColor(this.themeCardBg)
              }
              this.searchFilter('有结果', $r('app.media.mihon_search_filter_list'), 'matches', () => {
                this.getUIContext().animateTo({ duration: 150, curve: Curve.Friction }, () => {
                  this.onlyShowHasResults = !this.onlyShowHasResults;
                });
              }, this.themeCardBg)
            }.padding({ left: 16, right: 16 })
          }
          .width('100%')
          .align(Alignment.Start)
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .padding({ top: 4, bottom: 12 })

          if (this.searched) {
            if (this.errorMessage.length > 0) {
              Text(this.errorMessage)
                .fontSize(13)
                .fontColor(this.themeText)
                .width('calc(100% - 32vp)')
                .padding(12)
                .backgroundColor(this.themeCardBg)
                .borderRadius(8)
            }
            List({ space: 12 }) {
              if (!this.errorMessage && this.visibleOutcomes().length === 0 &&
                (!this.loading || this.onlyShowHasResults || this.pendingSources.length === 0)) {
                ListItem() {
                  Text(this.pinnedOnly && this.pinnedSources.length === 0 ? '没有置顶来源' :
                    this.loading ? '正在搜索…' : '没有结果')
                    .fontSize(14).fontColor(this.themeSubtext).textAlign(TextAlign.Center)
                    .width('100%').padding(24)
                }
              }
              ForEach(this.visibleOutcomes(), (outcome: SourceSearchOutcome) => {
                ListItem() {
                  Column() {
                    this.sourceHeading(outcome.entry)

                    if (outcome.error.length > 0) {
                      Column({ space: 4 }) {
                        Image($r('app.media.mihon_search_error')).width(24).height(24)
                          .fillColor(this.themeSubtext).accessibilityLevel('no')
                        Text(outcome.error).fontSize(14).fontColor(this.themeSubtext).textAlign(TextAlign.Center)
                      }.width('100%').padding({ top: 8, bottom: 8 })
                    } else if (outcome.items.length === 0) {
                      Text('未找到结果').fontSize(14).fontColor(this.themeSubtext).padding({ top: 8, bottom: 8 })
                    }

                    if (outcome.items.length > 0) {
                      Scroll() {
                        Row({ space: 8 }) {
                          ForEach(outcome.items, (item: SourceMangaResult) => {
                            Column({ space: 4 }) {
                              Stack({ alignContent: this.migrationOriginId ? Alignment.TopStart : Alignment.TopEnd }) {
                                Column() {
                                  if (isManwaCoverUri(item.coverUri)) {
                                    ManwaCoverImage({ uri: item.coverUri ?? '', coverWidth: 96, coverHeight: 144, radius: 6, fallback: '封面' })
                                  } else if (item.coverUri) {
                                    Image(item.coverUri).width(96).height(144).objectFit(ImageFit.Cover)
                                      .borderRadius(6).backgroundColor(this.themeDivider).accessibilityLevel('no')
                                  } else {
                                    Column() { Text('封面').fontSize(12).fontColor(this.themeSubtext) }
                                      .width(96).height(144).borderRadius(6).backgroundColor(this.themeDivider)
                                      .justifyContent(FlexAlign.Center).accessibilityLevel('no')
                                  }
                                }.opacity(this.favoriteIds.includes(`${item.sourceId}:${item.remoteId}`) ? 0.34 : 1)
                                if (!this.migrationOriginId) {
                                  SourceFavoriteBadge({ title: item.title,
                                    favorite: this.favoriteIds.includes(`${item.sourceId}:${item.remoteId}`),
                                    saving: this.savingFavoriteIds.includes(`${item.sourceId}:${item.remoteId}`),
                                    onToggle: () => { this.toggleFavorite(item); } })
                                } else if (this.favoriteIds.includes(`${item.sourceId}:${item.remoteId}`)) {
                                  Image($r('app.media.stats_collections_bookmark')).width(24).height(24)
                                    .padding(4).margin(4).borderRadius(6).backgroundColor(this.themeHighlight)
                                    .fillColor(this.themeText).accessibilityText('已加入书架')
                                }
                              }
                              Text(item.title).width('100%').fontSize(14).fontColor(this.themeText).maxLines(3)
                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                            }.width(96).alignItems(HorizontalAlign.Start)
                              .onClick(() => this.openDetails(outcome, item))
                              .gesture(LongPressGesture().onAction(() => this.openDetails(outcome, item, true)))
                          }, (item: SourceMangaResult) => item.remoteId)
                        }.alignItems(VerticalAlign.Top).padding({ top: 8, bottom: 8 })
                      }.width('100%').align(Alignment.Start)
                        .scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
                    }
                  }
                  .width('100%')
                  .padding(14)
                  .backgroundColor(this.themeCardBg)
                  .borderRadius(12)
                  .alignItems(HorizontalAlign.Start)
                }.transition(outcome.items.length > 0 ? searchResultMotion() : TransitionEffect.IDENTITY)
              }, (outcome: SourceSearchOutcome) => outcome.entry.sourceId)
              if (this.loading && !this.onlyShowHasResults) {
                ForEach(this.pinnedOnly ? this.pendingSources.filter((entry: SourceCatalogEntry): boolean =>
                  this.pinnedSources.includes(entry.sourceId)) : this.pendingSources, (entry: SourceCatalogEntry) => {
                  ListItem() {
                    Column() {
                      this.sourceHeading(entry)
                      Row() {
                        LoadingProgress().width(16).height(16).color(this.themePrimary).accessibilityText('正在搜索')
                      }.width('100%').padding({ top: 16, bottom: 16 }).justifyContent(FlexAlign.Center)
                    }.width('100%').padding(14).alignItems(HorizontalAlign.Start)
                      .backgroundColor(this.themeCardBg).borderRadius(12)
                  }
                }, (entry: SourceCatalogEntry) => entry.sourceId)
              }
            }
            .width('100%')
            .layoutWeight(1)
            .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
            .padding({ left: 16, right: 16 })
            .contentEndOffset(this.bottomInset)
            .onClick(() => this.getUIContext().getFocusController().clearFocus())
          } else {
            Scroll() {
              Text('输入漫画名称开始搜索')
                .fontSize(14).fontColor(this.themeSubtext).textAlign(TextAlign.Center)
                .width('100%').padding(24)
            }.width('100%').layoutWeight(1).align(Alignment.Top)
              .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
              .onClick(() => this.getUIContext().getFocusController().clearFocus())
          }
        }
        .width('100%')
        .height('100%')
        .backgroundColor(this.themeBg)
        .hitTestBehavior(this.sourceOpen || this.detailsOpen ? HitTestMode.None : HitTestMode.Default)
        .accessibilityLevel(this.sourceOpen || this.detailsOpen ? 'no-hide-descendants' : 'auto')
      if (this.sourceOpen) {
        SourceBrowsePage({
          tabletLayout: this.tabletLayout,
          source: this.detailsSource,
          initialQuery: this.submittedQuery,
          migrationOriginId: this.migrationOriginId,
          onMigrationCommitted: this.onMigrationCommitted,
          open: this.sourceOpen,
          readerOpen: this.readerOpen,
          selectedMangaId: this.selectedMangaId,
          selectedChapterId: this.selectedChapterId,
          readerTitle: this.readerTitle
        }).transition(pageMotion())
      } else if (this.detailsOpen) {
        Column() {
          SourceMangaPage({
            tabletLayout: this.tabletLayout,
            source: this.detailsSource,
            remoteId: this.detailsRemoteId,
            initialTitle: this.detailsTitle,
            migrationOriginId: this.previewOnly ? '' : this.migrationOriginId,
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
    }.width('100%').height(LayoutPolicy.matchParent)
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.BOTTOM])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
  }
}
