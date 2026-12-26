import { emitter } from '@kit.BasicServicesKit';
import { SearchKeyboardAvoidance } from './components/SearchKeyboardAvoidance';
import { TAB_MOTION_MS, pageMotion, searchMotion, tabContentOffset } from './components/PageMotion';
import { askPageDialog, showPageAlert } from './components/PageDialogs';
import i18n from '@ohos.i18n';
import pasteboard from '@ohos.pasteboard';
import { MANGADEX_REPORTING_NOTICE, sourcePreferences } from '../core/data/SourcePreferences';
import { readableThemeAccent } from '../core/data/ThemePalette';
import { backDispatcher } from '../core/navigation/BackDispatcher';
import { sourceRuntime } from '../core/source/SourceRuntime';
import { SourceCatalogEntry } from '../core/source/SourceCatalog';
import { sourceAdapterRegistry } from '../core/source/SourceAdapterRegistry';
import { RULE_REPOSITORY_CHANGED, RuleRepositoryView } from './components/RuleRepositoryView';
import { SourceBrowsePage } from './SourceBrowsePage';
import { GlobalSearchPage } from './GlobalSearchPage';
import { libraryRuntime } from '../core/data/LibraryRuntime';
import { MangaSummary } from '../core/domain/Models';
import { isManwaCoverUri } from '../core/source/ManwaPageFormat';
import { ManwaCoverImage } from './components/ManwaCoverImage';
import { SourceLogo } from './components/SourceLogo';
import { matchesRepoRuleQuery, ruleRepositoryRuntime } from '../core/source/RuleRepositoryRuntime';
import { RemoteRuleMeta, RepoRuleDisplayItem, resolveRuleContentWarning } from '../core/source/RuleRepositoryModels';

interface BrowseSourceRow {
  readonly item: SourceCatalogEntry;
  readonly group: string;
  readonly heading: string;
}

interface MigrationSourceRow {
  readonly sourceId: string;
  readonly label: string;
  readonly count: number;
  readonly language: string;
  readonly missing: boolean;
  readonly iconUrl?: string;
}

@Component
export struct BrowsePage {
  @Prop bottomSpacing: number = 0;
  @Prop tabletLayout: boolean = false;
  @StorageProp('appThemeOnPrimary') private themeOnPrimary: string = '#FFFFFF';
  @StorageProp('appThemeError') private themeError: string = '#AD241D';
  @StorageProp('appThemeBg') private themeBg: string = '#FFFBFE';
  @StorageProp('appThemeCardBg') private themeCardBg: string = '#F3EDF7';
  @StorageProp('appThemePrimary') private themePrimary: string = '#6750A4';
  @StorageProp('appThemePrimaryContainer') private themePrimaryContainer: string = '#EADDFF';
  @StorageProp('appThemeText') private themeText: string = '#1D1B20';
  @StorageProp('appThemeSubtext') private themeSubtext: string = '#49454F';
  @StorageProp('appThemeDivider') private themeDivider: string = '#E6E0E9';
  @Link readerOpen: boolean;
  @Link selectedMangaId: string;
  @Link selectedChapterId: string;
  @Link readerTitle: string;
  @Link sourceOpen: boolean;
  @Link globalOpen: boolean;
  @StorageProp('appKeyboardVisible') private keyboardVisible: boolean = false;
  onOpenManga: (item: MangaSummary) => void = (_item: MangaSummary): void => {};
  onSwipeBoundary: (direction: number) => void = (_direction: number): void => {};
  @State private pinnedSources: string[] = [];
  @State private pinsReady: boolean = false;
  @State private savingPin: boolean = false;
  @State private pinError: string = '';
  @State private query: string = '';
  @State private repositorySearch: string = '';
  private repoMetadata: Map<string, RemoteRuleMeta> = new Map<string, RemoteRuleMeta>();
  private readonly searchKeyboard: SearchKeyboardAvoidance = new SearchKeyboardAvoidance();
  @State private entries: SourceCatalogEntry[] = [];
  @State private lastUsedSource: string = '';
  @State private manageDisabled: boolean = false;
  @State private loadingSources: boolean = true;
  @State private savingEnabled: boolean = false;
  @State private sourceError: string = '';
  @State private allowedContentWarnings: string[] = ['safe', 'mixed'];
  @State private filterInstalledByContentWarning: boolean = false;
  @State private sourceContentWarnings: Map<string, string> = new Map<string, string>();
  @State private browseTab: number = 0;
  @State private visitedBrowseTabs: number[] = [0];
  @State private outgoingBrowseTab: number = -1;
  @State private browseTabProgress: number = 1;
  private browseTransitionRequest: number = 0;
  @State private migrationFavorites: MangaSummary[] = [];
  @State private migrationSourceId: string = '';
  @State private migrationOrigin: MangaSummary | undefined = undefined;
  @State private migrationLoading: boolean = true;
  @State private migrationError: string = '';
  @State private sortMigrationByCount: boolean = false;
  @State private reverseMigrationSort: boolean = false;
  @State private migrationSortBusy: boolean = true;
  @State private migrationSortError: string = '';
  @State private statusOpen: boolean = false;
  @State private selectedSource: SourceCatalogEntry = { sourceId: '', extensionId: '', name: '', lang: '', kind: 'native', version: '', enabled: false, capabilities: [] };

  private refreshRequest: number = 0;
  private readonly onRepositoryChanged = (): void => { this.refresh(); };

  aboutToDisappear(): void {
    this.sourceOpenRequest++;
    this.refreshRequest++;
    emitter.off<number>(RULE_REPOSITORY_CHANGED, this.onRepositoryChanged);
    backDispatcher.remove('browse');
  }

  aboutToAppear(): void {
    emitter.on<number>(RULE_REPOSITORY_CHANGED, this.onRepositoryChanged);
    backDispatcher.register('browse', (): boolean => {
      if (this.globalOpen) { this.globalOpen = false; return true; }
      if (this.sourceOpen) { this.sourceOpen = false; return true; }
      if (this.browseTab === 1 && backDispatcher.dispatch(['extensionDetails'])) return true;
      if (this.manageDisabled) { this.manageDisabled = false; return true; }
      if (this.migrationSourceId) { this.migrationSourceId = ''; return true; }
      return false;
    });
    this.refresh();
    this.refreshPins();
    sourcePreferences.getMigrationSort().then((value: string) => {
      this.sortMigrationByCount = value.startsWith('count:');
      this.reverseMigrationSort = value.endsWith(':desc');
    }).catch(() => {
      this.migrationSortError = '读取迁移排序设置失败';
    }).finally(() => { this.migrationSortBusy = false; });
    sourcePreferences.getLastUsedSource().then((sourceId: string) => {
      if (!this.lastUsedSource) this.lastUsedSource = sourceId;
    }).catch(() => {});
  }

  private refreshPins(): void {
    sourcePreferences.getPinnedSources().then((sourceIds: string[]) => {
      this.pinnedSources = sourceIds;
      this.pinsReady = true;
    }).catch(() => this.pinError = '读取书源置顶设置失败');
  }

  private async saveMigrationSort(byCount: boolean, descending: boolean): Promise<void> {
    if (this.migrationSortBusy) return;
    this.migrationSortBusy = true;
    this.migrationSortError = '';
    try {
      await sourcePreferences.saveMigrationSort(byCount, descending);
      this.sortMigrationByCount = byCount;
      this.reverseMigrationSort = descending;
    } catch (_) {
      this.migrationSortError = '保存迁移排序设置失败';
    } finally {
      this.migrationSortBusy = false;
    }
  }

  private chooseBrowseTab(index: number): void {
    if (this.browseTab === index) return;
    if (!this.visitedBrowseTabs.includes(index)) this.visitedBrowseTabs = [...this.visitedBrowseTabs, index];
    const request = ++this.browseTransitionRequest;
    this.outgoingBrowseTab = this.browseTab;
    this.browseTabProgress = 0;
    this.browseTab = index;
    this.getUIContext().animateTo({
      duration: TAB_MOTION_MS,
      curve: Curve.Friction,
      onFinish: () => {
        if (request === this.browseTransitionRequest) this.outgoingBrowseTab = -1;
      }
    }, () => { this.browseTabProgress = 1; });
    this.manageDisabled = false;
    this.migrationSourceId = '';
    if (index === 0) {
      this.refresh();
      this.refreshPins();
    }
    if (index === 2) this.loadMigrationFavorites();
  }

  private async loadMigrationFavorites(): Promise<void> {
    this.migrationLoading = true;
    this.migrationError = '';
    try {
      await libraryRuntime.waitUntilReady();
      this.migrationFavorites = await libraryRuntime.getRepository().listManga(undefined, undefined, true);
    } catch (_) {
      this.migrationError = '无法读取可迁移的收藏';
    } finally {
      this.migrationLoading = false;
    }
  }

  private migrationSources(): MigrationSourceRow[] {
    const counts = new Map<string, number>();
    for (const item of this.migrationFavorites) {
      if (item.sourceId) counts.set(item.sourceId, (counts.get(item.sourceId) ?? 0) + 1);
    }
    const rows: MigrationSourceRow[] = [];
    counts.forEach((count: number, sourceId: string): void => {
      const entry = this.entries.find((source: SourceCatalogEntry): boolean => source.sourceId === sourceId);
      rows.push({ sourceId, label: entry?.name || sourceId, count, language: entry?.lang ?? '', missing: !entry, iconUrl: entry?.iconUrl });
    });
    return rows.sort((a: MigrationSourceRow, b: MigrationSourceRow): number => {
      const order = a.missing === b.missing
        ? (this.sortMigrationByCount ? a.count - b.count : a.label.toLowerCase().localeCompare(b.label.toLowerCase()))
        : (a.missing ? -1 : 1);
      return this.reverseMigrationSort ? -order : order;
    });
  }

  private migrationSourceName(sourceId: string): string {
    return this.entries.find((entry: SourceCatalogEntry): boolean => entry.sourceId === sourceId)?.name ?? sourceId;
  }

  private async copyMigrationSourceId(sourceId: string): Promise<void> {
    try {
      await pasteboard.getSystemPasteboard()
        .setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, sourceId));
      this.getUIContext().getPromptAction().showToast({ message: '已复制书源 ID' });
    } catch (_) {
      try {
        this.getUIContext().getPromptAction().showToast({ message: '无法复制书源 ID' });
      } catch (_) {}
    }
  }

  private openGlobalSearch(origin?: MangaSummary): void {
    this.migrationOrigin = origin;
    this.globalOpen = true;
  }

  private async refresh(): Promise<void> {
    const request = ++this.refreshRequest;
    try {
      await sourceRuntime.waitUntilReady();
      if (request !== this.refreshRequest) return;
      const catalog = sourceRuntime.getCatalog();
      const loaded = await catalog.list();
      const iconBySource = new Map<string, string>();
      const warningsBySource = new Map<string, string>();
      const metadata = new Map<string, RemoteRuleMeta>();
      try {
        const repoItems: RepoRuleDisplayItem[] = await ruleRepositoryRuntime.listAvailableRules();
        for (const repoItem of repoItems) {
          if (repoItem.meta.iconUrl) iconBySource.set(repoItem.sourceId, repoItem.meta.iconUrl);
          warningsBySource.set(repoItem.sourceId, resolveRuleContentWarning(repoItem.meta));
          metadata.set(repoItem.sourceId, repoItem.meta);
        }
      } catch (_) {}
      let allowed = this.allowedContentWarnings;
      let filterInstalled = this.filterInstalledByContentWarning;
      try {
        allowed = await sourcePreferences.getAllowedContentWarnings();
        filterInstalled = await sourcePreferences.applyContentWarningsToInstalled();
      } catch (_) {}
      if (request !== this.refreshRequest) return;
      this.repoMetadata = metadata;
      this.allowedContentWarnings = allowed;
      this.filterInstalledByContentWarning = filterInstalled;
      const enriched: SourceCatalogEntry[] = [];
      for (const item of loaded) {
        const repoIcon = iconBySource.get(item.sourceId);
        const iconUrl = item.iconUrl || repoIcon;
        if (!item.iconUrl && repoIcon && catalog.updateIconUrl) {
          catalog.updateIconUrl(item.sourceId, repoIcon).catch(() => {});
        }
        enriched.push({
          sourceId: item.sourceId,
          extensionId: item.extensionId,
          name: item.name,
          lang: item.lang,
          kind: item.kind,
          version: item.version,
          enabled: item.enabled,
          capabilities: item.capabilities,
          iconUrl
        });
      }
      this.sourceContentWarnings = warningsBySource;
      this.entries = enriched;
      this.sourceError = '';
    } catch (_) {
      if (request === this.refreshRequest) this.sourceError = '读取书源失败';
    } finally {
      if (request === this.refreshRequest) this.loadingSources = false;
    }
  }

  private visibleEntries(): BrowseSourceRow[] {
    const value: string = this.query.trim().toLowerCase();
    const items = this.entries.filter((item: SourceCatalogEntry): boolean =>
      item.extensionId !== 'demo-keiyoushi' &&
      item.extensionId !== 'native-manwayuplus' &&
      sourceAdapterRegistry.canResolve(item) &&
      (this.manageDisabled ? !item.enabled : item.enabled) &&
      (!this.filterInstalledByContentWarning ||
        !this.sourceContentWarnings.has(item.sourceId) ||
        this.allowedContentWarnings.includes(this.sourceContentWarnings.get(item.sourceId) ?? 'safe')) &&
      (!value || item.name.toLowerCase().includes(value) || item.lang.toLowerCase().includes(value) ||
        this.matchesRepositorySource(item.sourceId, value)));
    items.sort((a: SourceCatalogEntry, b: SourceCatalogEntry): number =>
      a.name.toLowerCase().localeCompare(b.name.toLowerCase()));
    const rows: BrowseSourceRow[] = [];
    if (this.manageDisabled) {
      for (const item of items) rows.push({ item, group: 'disabled', heading: '' });
      return rows;
    }
    const last = items.find((item: SourceCatalogEntry): boolean => item.sourceId === this.lastUsedSource);
    if (last) rows.push({ item: last, group: 'recent', heading: '最近使用' });
    const languages = new Map<string, SourceCatalogEntry[]>();
    let firstPinned = true;
    for (const item of items) {
      if (item.sourceId === last?.sourceId) continue;
      if (this.pinnedSources.includes(item.sourceId)) {
        rows.push({ item, group: 'pinned', heading: firstPinned ? '已置顶' : '' });
        firstPinned = false;
      } else {
        const entries = languages.get(item.lang) ?? [];
        entries.push(item);
        languages.set(item.lang, entries);
      }
    }
    const keys = Array.from(languages.keys()).sort((a: string, b: string): number =>
      a.length === 0 ? 1 : b.length === 0 ? -1 : a.localeCompare(b));
    for (const lang of keys) {
      let first = true;
      for (const item of languages.get(lang) ?? []) {
        rows.push({ item, group: `lang:${lang}`, heading: first ? this.languageHeading(lang) : '' });
        first = false;
      }
    }
    return rows;
  }

  private matchesRepositorySource(sourceId: string, query: string): boolean {
    const meta = this.repoMetadata.get(sourceId);
    return meta !== undefined && matchesRepoRuleQuery(meta, query);
  }

  private languageHeading(lang: string): string {
    if (!lang) return '其他语言';
    try {
      return i18n.System.getDisplayLanguage(lang, i18n.System.getSystemLanguage()) || lang;
    } catch (_) {
      return lang;
    }
  }

  private sourceOpenRequest: number = 0;

  private async openSource(item: SourceCatalogEntry): Promise<void> {
    if (this.manageDisabled || !item.enabled || !sourceAdapterRegistry.canResolve(item)) return;
    const request = ++this.sourceOpenRequest;
    if (!sourcePreferences.allowsMangaDexReporting()) {
      try {
        const rule = await sourceAdapterRegistry.getRuleStore().get(item.sourceId);
        if (request !== this.sourceOpenRequest) return;
        if (rule?.contentFormat === 'mangadex-at-home') {
          const result = await askPageDialog(this.getUIContext(), {
            title: 'MangaDex CDN 加载报告',
            message: MANGADEX_REPORTING_NOTICE,
            buttons: [{ text: '不同意', color: this.themeSubtext }, { text: '同意并使用', color: this.themePrimary }]
          }).catch(() => undefined);
          if (result?.index !== 1 || request !== this.sourceOpenRequest) return;
          await sourcePreferences.setMangaDexReporting(true);
          if (!sourcePreferences.allowsMangaDexReporting()) return;
        }
      } catch (_) {
        this.sourceError = '读取图源或保存授权失败，请重试';
        return;
      }
    }
    if (request !== this.sourceOpenRequest) return;
    this.selectedSource = item;
    this.sourceOpen = true;
    this.lastUsedSource = item.sourceId;
    sourcePreferences.saveLastUsedSource(item.sourceId).catch(() => this.sourceError = '保存最近使用图源失败');
  }

  private async openSourceById(sourceId: string): Promise<void> {
    await this.refresh();
    const matched = this.entries.find((item: SourceCatalogEntry): boolean => item.sourceId === sourceId);
    if (!matched) {
      this.sourceError = '未找到已安装的图源';
      return;
    }
    if (!matched.enabled) {
      await sourceRuntime.getCatalog().setEnabled(matched.sourceId, true);
      await this.refresh();
    }
    const fresh = this.entries.find((item: SourceCatalogEntry): boolean => item.sourceId === sourceId) ?? matched;
    this.manageDisabled = false;
    await this.openSource(fresh);
  }

  private async togglePin(sourceId: string): Promise<void> {
    if (!this.pinsReady || this.savingPin) return;
    const next = this.pinnedSources.includes(sourceId)
      ? this.pinnedSources.filter((id: string): boolean => id !== sourceId)
      : this.pinnedSources.concat(sourceId);
    this.savingPin = true;
    this.pinError = '';
    try {
      await sourcePreferences.savePinnedSources(next);
      this.pinnedSources = next;
    } catch (_) {
      this.pinError = '保存书源置顶设置失败';
    } finally {
      this.savingPin = false;
    }
  }

  private async toggle(item: SourceCatalogEntry): Promise<void> {
    if (this.savingEnabled || !sourceAdapterRegistry.canResolve(item)) return;
    this.savingEnabled = true;
    try {
      await sourceRuntime.getCatalog().setEnabled(item.sourceId, !item.enabled);
      await this.refresh();
    } catch (_) {
      this.sourceError = '保存书源启用状态失败';
    } finally {
      this.savingEnabled = false;
    }
  }

  private showSourceOptions(item: SourceCatalogEntry): void {
    if (this.manageDisabled || this.savingEnabled) return;
    showPageAlert(this.getUIContext(), {
      title: item.name,
      message: '',
      autoCancel: true,
      primaryButton: {
        value: this.pinnedSources.includes(item.sourceId) ? '取消置顶' : '置顶',
        action: () => { this.togglePin(item.sourceId); }
      },
      secondaryButton: { value: '禁用', action: () => { this.toggle(item); } }
    });
  }

  @Builder
  private migrationDirectory() {
    Column({ space: 8 }) {
      if (this.migrationSourceId.length > 0) {
        Row({ space: 8 }) {
          Button('‹').fontSize(25).width(48).height(48).padding(0)
            .backgroundColor(Color.Transparent).fontColor(this.themeText).accessibilityText('返回')
            .onClick(() => this.migrationSourceId = '')
          Text(this.migrationSourceName(this.migrationSourceId)).fontSize(18).fontWeight(FontWeight.Medium)
            .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%').padding({ left: 8, right: 16 })
        List() {
          ForEach(this.migrationFavorites
            .filter((item: MangaSummary): boolean => item.sourceId === this.migrationSourceId)
            .sort((a: MangaSummary, b: MangaSummary): number => a.title.toLowerCase().localeCompare(b.title.toLowerCase())),
            (item: MangaSummary) => {
              ListItem() {
                Row({ space: 12 }) {
                  Stack() {
                    if (!item.customCoverUri && isManwaCoverUri(item.coverUri)) {
                      ManwaCoverImage({ uri: item.coverUri ?? '', coverWidth: 40, coverHeight: 56, radius: 4,
                        fallback: item.title.substring(0, 1) })
                    } else if (item.customCoverUri || item.coverUri) {
                      Image(item.customCoverUri ?? item.coverUri)
                        .width(40).height(56).objectFit(ImageFit.Cover).borderRadius(4)
                    } else {
                      Text(item.title.substring(0, 1) || '?').width(40).height(56).textAlign(TextAlign.Center)
                        .fontColor(this.themeSubtext).backgroundColor(this.themeCardBg).borderRadius(4).accessibilityLevel('no')
                    }
                  }
                  .width(48).height(56).accessibilityText('查看作品详情')
                  .onClick(() => this.onOpenManga(item))
                  Column() {
                    Text(item.title).fontSize(16).maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .layoutWeight(1).constraintSize({ minHeight: 56 })
                  .alignItems(HorizontalAlign.Start).justifyContent(FlexAlign.Center)
                  .onClick(() => this.openGlobalSearch(item))
                }
                .width('100%').padding({ left: 16, right: 16, top: 8, bottom: 8 })
              }
            }, (item: MangaSummary) => `${item.id}:${item.title}:${item.customCoverUri ?? item.coverUri ?? ''}`)
        }
        .width('100%').layoutWeight(1)
          .contentEndOffset(this.bottomSpacing)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      } else if (this.migrationLoading) {
        LoadingProgress().width(32).height(32).margin({ top: 24 })
      } else if (this.migrationError.length > 0) {
        Text(this.migrationError).fontSize(14).fontColor(this.themeError)
        Button('重试').fontSize(13).onClick(() => this.loadMigrationFavorites())
      } else if (this.migrationSources().length === 0) {
        Scroll() {
          Text('没有可迁移的收藏').fontSize(15).fontColor(this.themeSubtext).margin({ top: 24 })
        }.width('100%').layoutWeight(1).align(Alignment.Top)
          .contentEndOffset(this.bottomSpacing)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      } else {
        Row({ space: 8 }) {
          Text('选择要迁移的书源').fontSize(14).fontWeight(FontWeight.Medium).layoutWeight(1)
          Button(this.sortMigrationByCount ? '按收藏数量' : '按名称')
            .fontSize(13).backgroundColor(Color.Transparent).fontColor(this.themeSubtext)
            .enabled(!this.migrationSortBusy)
            .onClick(() => this.saveMigrationSort(!this.sortMigrationByCount, this.reverseMigrationSort))
          Button(this.reverseMigrationSort ? '↓' : '↑')
            .fontSize(20).width(48).height(48).padding(0).backgroundColor(Color.Transparent).fontColor(this.themeSubtext)
            .accessibilityText(this.reverseMigrationSort ? '降序' : '升序').enabled(!this.migrationSortBusy)
            .onClick(() => this.saveMigrationSort(this.sortMigrationByCount, !this.reverseMigrationSort))
        }
        .width('100%').padding({ left: 16, right: 8 })
        if (this.migrationSortError) {
          Text(this.migrationSortError).fontSize(13).fontColor(this.themeError)
        }
        List() {
          ForEach(this.migrationSources(), (item: MigrationSourceRow) => {
            ListItem() {
              Row({ space: 12 }) {
                SourceLogo({ iconUrl: item.iconUrl ?? '', title: item.label, logoSize: 36, cornerRadius: 8 })
                Column() {
                  Text(item.label).fontSize(15).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                  Row({ space: 8 }) {
                    if (item.language) {
                      Text(this.languageHeading(item.language)).fontSize(13).fontColor(this.themeSubtext).maxLines(1)
                    }
                    if (item.missing) {
                      Text('未安装').fontSize(13).fontColor(this.themeError)
                    }
                  }
                }
                .alignItems(HorizontalAlign.Start).layoutWeight(1)
                Text(String(item.count)).fontSize(12).fontColor(this.themeSubtext)
                  .padding({ left: 8, right: 8, top: 2, bottom: 2 }).backgroundColor(this.themeCardBg).borderRadius(12)
              }
              .width('100%').constraintSize({ minHeight: 56 })
              .padding({ left: 16, right: 16, top: 8, bottom: 8 })
              .onClick(() => this.migrationSourceId = item.sourceId)
              .gesture(LongPressGesture().onAction(() => this.copyMigrationSourceId(item.sourceId)))
            }
          }, (item: MigrationSourceRow) => `${item.sourceId}:${item.label}:${item.count}:${item.language}:${item.missing}:${item.iconUrl ?? ''}`)
        }
        .width('100%').layoutWeight(1)
          .contentEndOffset(this.bottomSpacing)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      }
    }
    .width('100%').height('100%')
  }

  @Builder
  private sourceDirectory() {
    Column() {
      if (this.manageDisabled) {
        Row({ space: 4 }) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.arrow_left')).fontSize(22).fontColor([this.themeText])
          }.width(48).height(48).backgroundColor(Color.Transparent).accessibilityText('返回')
            .onClick(() => { this.manageDisabled = false; })
          Text('已禁用图源').fontSize(18).fontWeight(FontWeight.Medium).fontColor(this.themeText).layoutWeight(1)
        }.width('100%').padding({ left: 8, right: 16, top: 4, bottom: 4 })
      }

      TextInput({ placeholder: '搜索已安装图源', text: this.query })
        .onFocus(() => this.searchKeyboard.resize(this.getUIContext()))
        .onBlur(() => this.searchKeyboard.restore())
        .onDisAppear(() => this.searchKeyboard.restore())
        .width('100%')
        .height(42)
        .margin({ left: 16, right: 16, top: 8, bottom: 10 })
        .width('calc(100% - 32vp)')
        .enterKeyType(EnterKeyType.Search)
        .onSubmit(() => this.getUIContext().getFocusController().clearFocus())
        .onChange((value: string) => this.query = value)

      if (this.pinError.length > 0) Text(this.pinError).fontSize(13).fontColor(this.themeError)
      if (this.sourceError.length > 0) Text(this.sourceError).fontSize(13).fontColor(this.themeError)

      if (this.loadingSources) {
        LoadingProgress().width(32).height(32).margin({ top: 24 }).alignSelf(ItemAlign.Center)
      } else if (this.visibleEntries().length === 0) {
        Scroll() {
          Column({ space: 10 }) {
            Text(this.query.trim().length > 0 ? '没有匹配的图源' :
              this.manageDisabled ? '没有已禁用的图源' : '尚未安装可用的图源规则').fontSize(17).fontColor(this.themeText)
            if (!this.manageDisabled) {
              if (this.query.trim().length === 0) {
                Text('切换到「规则仓库」订阅仓库并一键安装漫画图源，或导入本地图源规则。')
                  .fontSize(13).fontColor(this.themeSubtext).textAlign(TextAlign.Center)
              }
              Button(this.query.trim().length > 0 ? '在规则仓库搜索' : '前往规则仓库')
                .fontSize(13).height(36).padding({ left: 16, right: 16 })
                .backgroundColor(this.themePrimary).fontColor(this.themeOnPrimary).borderRadius(18)
                .onClick(() => {
                  this.getUIContext().getFocusController().clearFocus();
                  this.repositorySearch = this.query.trim();
                  this.chooseBrowseTab(1);
                })
            }
          }
          .width('100%')
          .padding({ top: 48, bottom: 48, left: 24, right: 24 })
          .alignItems(HorizontalAlign.Center)
        }.width('100%').layoutWeight(1).align(Alignment.Top)
          .contentEndOffset(this.bottomSpacing)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          .onClick(() => this.getUIContext().getFocusController().clearFocus())
      } else {
        List() {
          ForEach(this.visibleEntries(), (row: BrowseSourceRow) => {
            ListItem() {
              Column() {
                if (row.heading.length > 0) {
                  Text(row.heading).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.themePrimary)
                    .width('100%').padding({ left: 16, right: 16, top: 8, bottom: 8 })
                    .accessibilityGroup(false)
                }
                Row({ space: 12 }) {
                  SourceLogo({ iconUrl: row.item.iconUrl ?? '', title: row.item.name, logoSize: 40, cornerRadius: 10 })
                  Column() {
                    Text(row.item.name).fontSize(15).fontColor(this.themeText).maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(this.languageHeading(row.item.lang))
                      .fontSize(13)
                      .fontColor(this.themeSubtext)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  if (this.manageDisabled) {
                    Button('启用').fontSize(13).enabled(!this.savingEnabled).onClick(() => this.toggle(row.item))
                  } else {
                    Button({ type: ButtonType.Circle, stateEffect: true }) {
                      SymbolGlyph(this.pinnedSources.includes(row.item.sourceId) ?
                        $r('sys.symbol.pin_fill') : $r('sys.symbol.pin'))
                        .fontSize(24)
                        .fontColor([this.pinnedSources.includes(row.item.sourceId) ? this.themePrimary : this.themeSubtext])
                    }
                      .width(48)
                      .height(48)
                      .backgroundColor(Color.Transparent)
                      .enabled(this.pinsReady && !this.savingPin)
                      .accessibilityText(`${this.pinnedSources.includes(row.item.sourceId) ? '取消置顶' : '置顶'}${row.item.name}`)
                      .onClick(() => this.togglePin(row.item.sourceId))
                  }
                }
                .width('100%')
                .constraintSize({ minHeight: 56 })
                .padding({ left: 16, right: 16, top: 4, bottom: 4 })
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                .onClick(() => this.openSource(row.item))
                .gesture(LongPressGesture().onAction(() => this.showSourceOptions(row.item)))
              }
            }
          }, (row: BrowseSourceRow) =>
            `${row.group}:${row.item.sourceId}:${row.heading}:${this.pinnedSources.includes(row.item.sourceId)}:${row.item.name}:${row.item.iconUrl ?? ''}`)
        }
        .width('100%')
        .layoutWeight(1)
        .contentEndOffset(this.bottomSpacing)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .onClick(() => this.getUIContext().getFocusController().clearFocus())
      }
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private browseDirectory() {
    Column() {
      Row() {
        Text('浏览').fontSize(22).fontWeight(FontWeight.Medium).fontColor(this.themeText).layoutWeight(1)
        if (this.browseTab === 0 && !this.manageDisabled) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.magnifyingglass')).fontSize(22).fontColor([this.themeSubtext])
          }
            .width(44).height(44).backgroundColor(Color.Transparent)
            .accessibilityText('全局搜索').onClick(() => this.openGlobalSearch())
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.more')).fontSize(22).fontColor([this.themeSubtext])
          }
            .width(44).height(44).backgroundColor(Color.Transparent).accessibilityText('图源管理')
            .bindMenu([{ value: '管理已禁用图源', action: () => { this.manageDisabled = true; } }])
        }
      }
      .width('100%').height(this.tabletLayout ? 44 : 52).padding({ left: 16, right: 8 })
      Row() {
        ForEach(['图源', '规则仓库', '迁移'], (label: string, index: number) => {
          Stack({ alignContent: Alignment.Center }) {
            Column()
              .width(80).height(34)
              .borderRadius(16).backgroundColor(this.themePrimaryContainer)
              .opacity(this.browseTab === index ? 1 : 0)
              .animation({ duration: 180, curve: Curve.EaseOut })
              .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
            Text(label)
              .fontSize(14)
              .fontWeight(this.browseTab === index ? FontWeight.Medium : FontWeight.Regular)
              .fontColor(this.browseTab === index ?
                readableThemeAccent(this.themePrimary, this.themePrimaryContainer, this.themeText) : this.themeSubtext)
          }
          .layoutWeight(1)
          .height('100%')
          .accessibilitySelected(this.browseTab === index)
          .onClick(() => this.chooseBrowseTab(index))
        }, (label: string) => label)
      }
      .width('100%')
      .height(this.tabletLayout ? 44 : 48)
      Divider().color(this.themeDivider)
      Stack() {
        ForEach(this.visitedBrowseTabs, (index: number) => {
          Column() {
            if (index === 0) {
              this.sourceDirectory()
            } else if (index === 1) {
              RuleRepositoryView({
                open: this.statusOpen,
                embedded: true,
                bottomSpacing: this.bottomSpacing,
                backHandlerKey: 'extensionDetails',
                directorySearch: this.repositorySearch,
                onOpenSource: (sourceId: string): void => { this.openSourceById(sourceId); }
              })
            } else {
              this.migrationDirectory()
            }
          }
          .width('100%').height('100%').backgroundColor(this.themeBg)
          .zIndex(this.browseTab === index ? 1 : 0)
          .translate({ x: tabContentOffset(index, this.outgoingBrowseTab, this.browseTab, this.browseTabProgress) })
          .visibility(index === this.browseTab || index === this.outgoingBrowseTab ? Visibility.Visible : Visibility.Hidden)
          .hitTestBehavior(this.browseTab === index ? HitTestMode.Default : HitTestMode.BLOCK_DESCENDANTS)
          .accessibilityLevel(this.browseTab === index ? 'auto' : 'no-hide-descendants')
        }, (index: number) => String(index))
      }
      .width('100%')
      .layoutWeight(1)
      .clip(true)
      .gesture(PanGesture({ fingers: 1, direction: PanDirection.Horizontal })
        .onActionEnd((event: GestureEvent) => {
          if (this.sourceOpen || this.globalOpen || this.keyboardVisible || this.manageDisabled || this.migrationSourceId ||
            Math.abs(event.offsetX) < 48 || Math.abs(event.offsetX) <= Math.abs(event.offsetY)) return;
          const direction = event.offsetX < 0 ? 1 : -1;
          const target = this.browseTab + direction;
          if (target >= 0 && target <= 2) this.chooseBrowseTab(target);
          else this.onSwipeBoundary(direction);
        }))
    }
    .width('100%').height('100%').backgroundColor(this.themeBg)
    .enabled(!this.globalOpen && !this.sourceOpen)
    .accessibilityLevel(this.globalOpen || this.sourceOpen ? 'no-hide-descendants' : 'auto')
  }

  build() {
    Stack() {
      this.browseDirectory()
      if (this.globalOpen) {
        GlobalSearchPage({
          tabletLayout: this.tabletLayout,
          open: this.globalOpen,
          readerOpen: this.readerOpen,
          selectedMangaId: this.selectedMangaId,
          selectedChapterId: this.selectedChapterId,
          readerTitle: this.readerTitle,
          pinnedSources: this.pinnedSources,
          initialQuery: this.migrationOrigin?.title ?? '',
          migrationOriginId: this.migrationOrigin?.id ?? '',
          onMigrationCommitted: (): void => { this.loadMigrationFavorites(); }
        }).transition(searchMotion());
      } else if (this.sourceOpen) {
        SourceBrowsePage({
          tabletLayout: this.tabletLayout,
          source: this.selectedSource,
          open: this.sourceOpen,
          readerOpen: this.readerOpen,
          selectedMangaId: this.selectedMangaId,
          selectedChapterId: this.selectedChapterId,
          readerTitle: this.readerTitle
        }).transition(pageMotion());
      }
    }.width('100%').height(LayoutPolicy.matchParent).backgroundColor(this.themeBg)
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.BOTTOM])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP])
  }
}
