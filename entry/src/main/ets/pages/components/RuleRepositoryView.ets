import { emitter } from '@kit.BasicServicesKit';
import { SearchKeyboardAvoidance } from './SearchKeyboardAvoidance';
import { showPageAlert } from './PageDialogs';
import { SHEET_RESIZE_MOTION, pageMotion } from './PageMotion';
import { backDispatcher } from '../../core/navigation/BackDispatcher';
import { manifestFilePickerRuntime } from '../../core/extension/ManifestFilePicker';
import { StoredLegadoSource } from '../../core/source/LegadoRuleStore';
import { LegadoImportResult } from '../../core/source/LegadoSourceImporter';
import {
  RepoRuleDisplayItem,
  RuleContentWarning,
  RuleRepositoryRecord,
  formatRuleLanguageName
} from '../../core/source/RuleRepositoryModels';
import {
  filterAndGroupRepoRules,
  RepoRuleCounts,
  RepoRuleFilterOptions,
  RepoRuleLanguageCount,
  RepoRuleSection,
  RepoRuleUpdateResult,
  RepoStateFilter,
  ruleRepositoryRuntime
} from '../../core/source/RuleRepositoryRuntime';
import { sourcePreferences } from '../../core/data/SourcePreferences';
import { appTimeFormatter, DEFAULT_SYSTEM_TIME_DISPLAY, SystemTimeDisplay } from '../../core/data/AppearancePreferences';
import { sourceRuntime } from '../../core/source/SourceRuntime';
import { SourceLogo } from './SourceLogo';

export const RULE_REPOSITORY_CHANGED: string = 'honya.ruleRepositoryChanged';
let nextRuleRepositoryViewId: number = 0;

const PEPPER_CARROT_DEMO_SOURCES_JSON: string = `[
  {
    "bookSourceName": "小辣椒与萝卜头 (Pepper & Carrot · CC-BY 4.0)",
    "bookSourceUrl": "https://www.peppercarrot.com/cn/",
    "bookSourceGroup": "开源示例 (CC-BY 4.0)",
    "bookSourceComment": "David Revoy 创作的开源免费漫画（CC-BY 4.0 授权）",
    "bookSourceType": 2,
    "exploreUrl": "全部剧集 (简体中文)::/cn/webcomics/peppercarrot.html",
    "ruleExplore": {
      "bookList": "@css:html",
      "name": "@css:.gallery-page-container .teaser h2@text",
      "bookUrl": "@css:a.translabutton.active@href",
      "coverUrl": ".gallery-page-container figure.thumbnail img@index.0@src"
    },
    "ruleBookInfo": {
      "name": "@css:.gallery-page-container .teaser h2@text",
      "coverUrl": ".gallery-page-container figure.thumbnail img@index.0@src",
      "intro": "@css:.gallery-page-container .teaser .text-glow@text"
    },
    "ruleToc": {
      "chapterList": "@css:.gallery-page-container figure.thumbnail figcaption",
      "chapterName": "@css:a@text",
      "chapterUrl": "@css:a@href"
    },
    "ruleContent": {
      "content": "@css:.webcomic-page img[title]@src"
    }
  },
  {
    "bookSourceName": "Pepper & Carrot (Official English · CC-BY 4.0)",
    "bookSourceUrl": "https://www.peppercarrot.com/en/",
    "bookSourceGroup": "Open Source Demo (CC-BY 4.0)",
    "bookSourceComment": "Official free & open-source webcomic by David Revoy (CC-BY 4.0).",
    "bookSourceType": 2,
    "exploreUrl": "All Episodes (English)::/en/webcomics/peppercarrot.html",
    "ruleExplore": {
      "bookList": "@css:html",
      "name": "@css:.gallery-page-container .teaser h2@text",
      "bookUrl": "@css:a.translabutton.active@href",
      "coverUrl": ".gallery-page-container figure.thumbnail img@index.0@src"
    },
    "ruleBookInfo": {
      "name": "@css:.gallery-page-container .teaser h2@text",
      "coverUrl": ".gallery-page-container figure.thumbnail img@index.0@src",
      "intro": "@css:.gallery-page-container .teaser .text-glow@text"
    },
    "ruleToc": {
      "chapterList": "@css:.gallery-page-container figure.thumbnail figcaption",
      "chapterName": "@css:a@text",
      "chapterUrl": "@css:a@href"
    },
    "ruleContent": {
      "content": "@css:.webcomic-page img[title]@src"
    }
  }
]`;

@Component
export struct RuleRepositoryView {
  @Link open: boolean;
  @Prop bottomSpacing: number = 0;
  @Prop embedded: boolean = false;
  @Prop managerOnly: boolean = false;
  @Prop inSheet: boolean = false;
  @Prop backHandlerKey: string = 'extensionDetails';
  @Prop @Watch('applyDirectorySearch') directorySearch: string = '';
  onOpenSource: (sourceId: string) => void = (_sourceId: string): void => {};

  @State private resultsWidth: number = 0;
  @StorageProp('appBottomInset') private bottomInset: number = 0;
  @StorageProp('systemTimeDisplay') private systemTimeDisplay: SystemTimeDisplay = DEFAULT_SYSTEM_TIME_DISPLAY;
  @StorageProp('appThemeSuccess') private themeSuccess: string = '#126735';
  @StorageProp('appThemeError') private themeError: string = '#AD241D';
  @StorageProp('appThemeBg') private themeBg: string = '#FFFBFE';
  @StorageProp('appThemeShellBg') private themeShellBg: string = '#FFFBFE';
  @StorageProp('appThemeCardBg') private themeCardBg: string = '#F3EDF7';
  @StorageProp('appThemePrimary') private themePrimary: string = '#6750A4';
  @StorageProp('appThemeOnPrimary') private themeOnPrimary: string = '#FFFFFF';
  @StorageProp('appThemePrimaryContainer') private themePrimaryContainer: string = '#EADDFF';
  @StorageProp('appThemeText') private themeText: string = '#1D1B20';
  @StorageProp('appThemeSubtext') private themeSubtext: string = '#49454F';
  @StorageProp('appThemeBorder') private themeBorder: string = '#E5E7EB';
  @StorageProp('appThemeDivider') private themeDivider: string = '#ECE9EF';

  @State private loading: boolean = true;
  @State private refreshing: boolean = false;
  @State private addingRepo: boolean = false;
  @State private addRepoOpen: boolean = false;
  @State private newRepoUrl: string = '';
  @State private showRepoManager: boolean = false;
  @State private searchQuery: string = '';
  private readonly searchKeyboard: SearchKeyboardAvoidance = new SearchKeyboardAvoidance();
  @State private stateFilter: RepoStateFilter = 'all';
  @State private selectedRepoFilter: string = '';
  @State private selectedLanguages: string[] = [];
  @State private allowSafe: boolean = true;
  @State private allowMixed: boolean = true;
  @State private updatingAll: boolean = false;
  @State private busyRuleId: string = '';
  @State private busyRepoUrl: string = '';
  @State private jsonBusy: boolean = false;
  @State private notice: string = '';
  @State private isError: boolean = false;

  @State private repositories: RuleRepositoryRecord[] = [];
  @State private rules: RepoRuleDisplayItem[] = [];
  @State private localRules: StoredLegadoSource[] = [];
  @State private availableLanguages: RepoRuleLanguageCount[] = [];
  @State private filteredSections: RepoRuleSection[] = [];
  @State private filteredCount: number = 0;
  @State private counts: RepoRuleCounts = { all: 0, updates: 0, installed: 0, available: 0 };
  @State private languageFilterExpanded: boolean = false;
  @State private contentFilterExpanded: boolean = false;
  @State private collapsedSections: string[] = [];
  private loadedInitialContentWarnings: boolean = false;
  private readonly viewId: number = ++nextRuleRepositoryViewId;
  private mounted: boolean = false;
  private reloadRequest: number = 0;
  private readonly onRepositoryChanged = (event: emitter.GenericEventData<number>): void => {
    if (event.data !== this.viewId) this.reload(false);
  };

  aboutToAppear(): void {
    this.mounted = true;
    emitter.on<number>(RULE_REPOSITORY_CHANGED, this.onRepositoryChanged);
    backDispatcher.register(this.backHandlerKey, (): boolean => {
      if (this.addRepoOpen) {
        this.addRepoOpen = false;
        return true;
      }
      if (this.showRepoManager && !this.managerOnly) {
        this.showRepoManager = false;
        return true;
      }
      if (!this.embedded && this.open) {
        this.closeRepositoryView();
        return true;
      }
      return false;
    });
    this.applyDirectorySearch();
    this.reload();
  }

  aboutToDisappear(): void {
    this.mounted = false;
    this.reloadRequest++;
    emitter.off<number>(RULE_REPOSITORY_CHANGED, this.onRepositoryChanged);
    backDispatcher.remove(this.backHandlerKey);
  }

  private setStatus(message: string, error: boolean = false): void {
    this.notice = message;
    this.isError = error;
  }

  private async reload(showLoading: boolean = true): Promise<void> {
    if (!this.mounted) return;
    const request = ++this.reloadRequest;
    if (showLoading) this.loading = true;
    try {
      await sourceRuntime.waitUntilReady();
      const allowed = this.loadedInitialContentWarnings ? undefined :
        await sourcePreferences.getAllowedContentWarnings().catch((): string[] | undefined => undefined);
      const repositories = await ruleRepositoryRuntime.listRepositories();
      const rules = await ruleRepositoryRuntime.listAvailableRules();
      const localRules = await sourceRuntime.listLegadoRules();
      if (request !== this.reloadRequest) return;
      if (!this.loadedInitialContentWarnings) {
        this.loadedInitialContentWarnings = true;
        if (allowed) {
          this.allowSafe = allowed.includes('safe');
          this.allowMixed = allowed.includes('mixed');
        }
      }
      this.repositories = repositories;
      this.rules = rules;
      this.localRules = localRules;
      if (this.selectedRepoFilter && !repositories.some((repo: RuleRepositoryRecord): boolean =>
        repo.url === this.selectedRepoFilter)) this.selectedRepoFilter = '';
      this.applyFilters();
    } catch (error) {
      if (request === this.reloadRequest) this.setStatus(error instanceof Error ? error.message : String(error), true);
    } finally {
      if (request === this.reloadRequest) this.loading = false;
    }
  }

  private reloadAfterChange(showLoading: boolean = true): Promise<void> {
    emitter.emit<number>(RULE_REPOSITORY_CHANGED, { data: this.viewId });
    return this.reload(showLoading);
  }

  private async handleAddRepository(): Promise<void> {
    if (this.addingRepo) return;
    const raw: string = this.newRepoUrl.trim();
    if (!raw) {
      this.setStatus('请输入规则仓库订阅地址', true);
      return;
    }
    this.addingRepo = true;
    this.setStatus('');
    try {
      const record = await ruleRepositoryRuntime.addRepository(raw);
      this.newRepoUrl = '';
      this.addRepoOpen = false;
      this.setStatus(`已订阅「${record.name}」`);
      await this.reloadAfterChange();
    } catch (error) {
      this.setStatus(error instanceof Error ? error.message : String(error), true);
    } finally {
      this.addingRepo = false;
    }
  }

  private async handleRefreshAll(): Promise<void> {
    if (this.refreshing) return;
    this.refreshing = true;
    this.setStatus('');
    try {
      const errors: string[] = await ruleRepositoryRuntime.refreshAllEnabled();
      await this.reloadAfterChange();
      if (errors.length > 0) {
        this.setStatus(`部分仓库刷新失败：${errors.join('；')}`, true);
      } else if (this.repositories.some((repo: RuleRepositoryRecord): boolean => repo.enabled)) {
        this.setStatus('已同步全部启用仓库');
      }
    } catch (error) {
      this.setStatus(error instanceof Error ? error.message : String(error), true);
    } finally {
      this.refreshing = false;
    }
  }

  private async handleRefreshOne(repoUrl: string): Promise<void> {
    if (this.busyRepoUrl) return;
    this.busyRepoUrl = repoUrl;
    this.setStatus('');
    try {
      const updated = await ruleRepositoryRuntime.refreshRepository(repoUrl);
      this.setStatus(`已同步「${updated.name}」`);
    } catch (error) {
      this.setStatus(error instanceof Error ? error.message : String(error), true);
    } finally {
      this.busyRepoUrl = '';
      await this.reloadAfterChange();
    }
  }

  private async handleToggleRepoEnabled(repo: RuleRepositoryRecord, enabled: boolean): Promise<void> {
    try {
      await ruleRepositoryRuntime.setRepositoryEnabled(repo.url, enabled);
      await this.reloadAfterChange();
    } catch (error) {
      this.setStatus(error instanceof Error ? error.message : String(error), true);
    }
  }

  private confirmRemoveRepo(repo: RuleRepositoryRecord): void {
    showPageAlert(this.getUIContext(), {
      title: '移除规则仓库',
      message: `移除「${repo.name}」订阅？已安装的图源会保留，但不再从此仓库检查更新。`,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '移除',
        action: () => {
          ruleRepositoryRuntime.removeRepository(repo.url).then(() => {
            this.setStatus(`已移除「${repo.name}」`);
            return this.reloadAfterChange();
          }).catch((error: Error) => this.setStatus(error.message, true));
        }
      }
    });
  }

  private async handleInstallOrUpdate(item: RepoRuleDisplayItem): Promise<void> {
    if (this.busyRuleId || this.updatingAll || item.compatibilityIssue) return;
    this.busyRuleId = item.sourceId;
    try {
      await ruleRepositoryRuntime.installListedRule(item, this.selectedRepoFilter === '');
      await this.reloadAfterChange(false);
      this.setStatus(item.state === 'update_available' ? `已更新「${item.meta.name}」` : `已安装「${item.meta.name}」`);
    } catch (error) {
      await this.reloadAfterChange(false);
      this.setStatus(error instanceof Error ? error.message : String(error), true);
    } finally {
      this.busyRuleId = '';
    }
  }

  private async handleUpdateAll(): Promise<void> {
    if (this.updatingAll || this.busyRuleId) return;
    this.updatingAll = true;
    this.setStatus('');
    try {
      const result: RepoRuleUpdateResult = await ruleRepositoryRuntime.updateAllPending(this.ruleFilters());
      await this.reloadAfterChange(false);
      if (result.errors.length > 0) {
        this.setStatus(`已更新 ${result.updated} 个，${result.errors.length} 个未更新：${result.errors[0]}`, true);
      } else {
        this.setStatus(result.updated > 0 ? `已批量更新 ${result.updated} 个图源` : '没有待更新的图源');
      }
    } catch (error) {
      this.setStatus(error instanceof Error ? error.message : String(error), true);
    } finally {
      this.updatingAll = false;
    }
  }

  private confirmUninstallRule(sourceId: string, name: string): void {
    showPageAlert(this.getUIContext(), {
      title: '卸载图源',
      message: `卸载「${name}」？书架藏书、阅读历史与离线章节会保留。`,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: {
        value: '卸载',
        action: () => { this.performUninstall(sourceId, name); }
      }
    });
  }

  private async performUninstall(sourceId: string, name: string): Promise<void> {
    if (this.busyRuleId) return;
    this.busyRuleId = sourceId;
    this.setStatus('');
    try {
      await ruleRepositoryRuntime.uninstallRule(sourceId);
      await this.reloadAfterChange(false);
      this.setStatus(`已卸载「${name}」`);
    } catch (error) {
      this.setStatus(error instanceof Error ? error.message : String(error), true);
    } finally {
      this.busyRuleId = '';
    }
  }

  private async importLocalRuleJson(): Promise<void> {
    if (this.jsonBusy) return;
    this.jsonBusy = true;
    this.setStatus('');
    try {
      const text = await manifestFilePickerRuntime.selectLegadoText();
      if (text === undefined) {
        this.setStatus('已取消选择文件');
        return;
      }
      if (!text) {
        this.setStatus('所选文件无法读取为文本', true);
        return;
      }
      const result: LegadoImportResult = await sourceRuntime.importLegadoJson(text);
      const parts: string[] = [];
      if (result.imported > 0) parts.push(`已导入 ${result.imported} 个图源`);
      if (result.scriptOnly > 0) parts.push(`${result.scriptOnly} 个含脚本（不执行）`);
      if (result.errors.length > 0) parts.push(result.errors.join('；'));
      await this.reloadAfterChange();
      this.setStatus(parts.length > 0 ? parts.join('；') : '没有可导入的规则', result.imported === 0);
    } catch (error) {
      this.setStatus(error instanceof Error ? error.message : String(error), true);
    } finally {
      this.jsonBusy = false;
    }
  }

  private async exportLocalRuleJson(): Promise<void> {
    if (this.jsonBusy) return;
    this.jsonBusy = true;
    this.setStatus('');
    try {
      const result = await sourceRuntime.prepareLegadoExport();
      if (result.exported === 0) {
        this.setStatus(`没有可导出的规则（跳过 ${result.skipped} 个）`, true);
        return;
      }
      const saved = await manifestFilePickerRuntime.saveLegadoText(result.json);
      this.setStatus(saved ? `已导出 ${result.exported} 个图源` : '已取消导出');
    } catch (error) {
      this.setStatus(error instanceof Error ? error.message : String(error), true);
    } finally {
      this.jsonBusy = false;
    }
  }

  private async importOpenSourceDemoRules(): Promise<void> {
    if (this.jsonBusy) return;
    this.jsonBusy = true;
    this.setStatus('');
    try {
      const result: LegadoImportResult = await sourceRuntime.importLegadoJson(PEPPER_CARROT_DEMO_SOURCES_JSON);
      await this.reloadAfterChange();
      this.setStatus(
        result.imported > 0
          ? `已导入开源示范源（CC-BY 4.0）：${result.names.join(' / ')}，可返回「图源」标签体验阅读`
          : '开源示范源导入失败',
        result.imported === 0
      );
    } catch (error) {
      this.setStatus(error instanceof Error ? error.message : String(error), true);
    } finally {
      this.jsonBusy = false;
    }
  }

  private enabledContentWarnings(): RuleContentWarning[] {
    const warnings: RuleContentWarning[] = [];
    if (this.allowSafe) warnings.push('safe');
    if (this.allowMixed) warnings.push('mixed');
    return warnings;
  }

  private ruleFilters(): RepoRuleFilterOptions {
    return {
      query: this.searchQuery,
      stateFilter: this.stateFilter,
      repoUrl: this.selectedRepoFilter,
      enabledLanguages: this.selectedLanguages,
      enabledContentWarnings: this.enabledContentWarnings()
    };
  }

  private applyFilters(): void {
    const result = filterAndGroupRepoRules(this.rules, this.ruleFilters());
    this.counts = result.counts;
    this.availableLanguages = result.availableLanguages;
    this.filteredSections = result.sections;
    this.filteredCount = result.items.length;
  }

  private applyDirectorySearch(): void {
    if (!this.directorySearch.trim()) return;
    this.searchQuery = this.directorySearch.trim();
    this.applyFilters();
  }

  private toggleLanguageFilter(lang: string): void {
    const exists: boolean = this.selectedLanguages.some(
      (item: string): boolean => item.toLowerCase() === lang.toLowerCase()
    );
    if (exists) {
      this.selectedLanguages = this.selectedLanguages.filter(
        (item: string): boolean => item.toLowerCase() !== lang.toLowerCase()
      );
    } else {
      this.selectedLanguages = [...this.selectedLanguages, lang];
    }
    this.applyFilters();
  }

  private isLanguageSelected(lang: string): boolean {
    return this.selectedLanguages.some(
      (item: string): boolean => item.toLowerCase() === lang.toLowerCase()
    );
  }

  private isSectionCollapsed(sectionKey: string): boolean {
    return this.collapsedSections.includes(sectionKey);
  }

  private sectionByKey(key: string): RepoRuleSection {
    return this.filteredSections.find((section: RepoRuleSection): boolean => section.key === key) ??
      { key, title: '', kind: 'available', items: [] };
  }

  private toggleSectionCollapsed(sectionKey: string): void {
    if (this.collapsedSections.includes(sectionKey)) {
      this.collapsedSections = this.collapsedSections.filter((key: string): boolean => key !== sectionKey);
    } else {
      this.collapsedSections = [...this.collapsedSections, sectionKey];
    }
  }

  private chunkRulePairs(items: ReadonlyArray<RepoRuleDisplayItem>): RepoRuleDisplayItem[][] {
    const pairs: RepoRuleDisplayItem[][] = [];
    for (let i = 0; i < items.length; i += 2) {
      if (i + 1 < items.length) {
        pairs.push([items[i], items[i + 1]]);
      } else {
        pairs.push([items[i]]);
      }
    }
    return pairs;
  }

  private ruleKey(item: RepoRuleDisplayItem): string {
    return JSON.stringify([item.repoUrl, item.meta, item.sourceId, item.state, item.enabled,
      this.busyRuleId === item.sourceId, item.compatibilityIssue]);
  }

  private hostLabel(url: string): string {
    return url.replace(/^https?:\/\//i, '').replace(/\/+$/, '');
  }

  private formatSyncTime(ts: number): string {
    if (!ts) return '未同步';
    const d = new Date(ts);
    return `${d.getMonth() + 1}/${d.getDate()} ${appTimeFormatter(this.systemTimeDisplay).format(d)}`;
  }

  @Builder
  private noticeBanner() {
    if (this.notice.length > 0) {
      Row() {
        Text(this.notice)
          .fontSize(13)
          .fontColor(this.isError ? this.themeError : this.themeSuccess)
          .layoutWeight(1)
        Text('✕')
          .fontSize(14)
          .fontColor(this.themeSubtext)
          .padding(4)
          .onClick(() => { this.notice = ''; })
      }
      .width('100%')
      .padding({ left: 14, right: 10, top: 8, bottom: 8 })
      .backgroundColor(this.themeCardBg)
      .borderRadius(10)
      .border({ width: 1, color: this.isError ? this.themeError : this.themeBorder })
      .margin({ bottom: 10 })
    }
  }

  @Builder
  private addRepoCard(inManager: boolean) {
    if (inManager || (this.addRepoOpen && !this.showRepoManager)) {
      Column({ space: 10 }) {
        Text('订阅规则仓库').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.themeText)
        Text('输入规则仓库订阅地址，添加后即可浏览并安装漫画图源。')
          .fontSize(12).fontColor(this.themeSubtext)
        TextInput({ placeholder: '输入规范 HTTPS 规则仓库索引地址 (如 index.json)', text: this.newRepoUrl })
          .width('100%').height(42)
          .onChange((value: string) => { this.newRepoUrl = value; })
          .onSubmit(() => { this.handleAddRepository(); })
        Row({ space: 8 }) {
          if (!inManager) {
            Button('取消').fontSize(13).height(36)
              .backgroundColor(this.themeBg).fontColor(this.themeText)
              .onClick(() => { this.addRepoOpen = false; })
          }
          Button(this.addingRepo ? '正在拉取…' : '添加并同步')
            .fontSize(13).height(36)
            .backgroundColor(this.themePrimary).fontColor(this.themeOnPrimary)
            .enabled(!this.addingRepo && this.newRepoUrl.trim().length > 0)
            .onClick(() => { this.handleAddRepository(); })
        }.width('100%').justifyContent(FlexAlign.End)
      }
      .width('100%')
      .padding(14)
      .backgroundColor(this.themeCardBg)
      .borderRadius(14)
      .border({ width: 1, color: this.themeBorder })
      .alignItems(HorizontalAlign.Start)
      .margin({ bottom: 12 })
    }
  }

  private closeRepositoryView(): void {
    if (this.inSheet) {
      this.getUIContext().animateTo(SHEET_RESIZE_MOTION, () => { this.open = false; });
    } else {
      this.open = false;
    }
  }

  @Builder
  private repoManagerView() {
    Column() {
      Row({ space: 8 }) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.arrow_left')).fontSize(20).fontColor([this.themeText])
        }
          .width(44).height(44).padding(0).backgroundColor(Color.Transparent)
          .accessibilityText('返回')
          .onClick(() => {
            if (this.managerOnly) this.closeRepositoryView();
            else this.showRepoManager = false;
          })
        Text('图源规则仓库').fontSize(19).fontWeight(FontWeight.Medium).fontColor(this.themeText)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
        Button(this.refreshing ? '同步中' : '全部同步')
          .fontSize(12).height(34)
          .backgroundColor(this.themePrimaryContainer).fontColor(this.themePrimary)
          .enabled(!this.refreshing && this.repositories.length > 0)
          .onClick(() => { this.handleRefreshAll(); })
      }
      .width('100%').height(this.inSheet ? 64 : this.embedded ? 44 : 52)
      .alignItems(VerticalAlign.Center).padding({ left: 16, right: 16 })

      Scroll() {
        Column({ space: 10 }) {
          this.noticeBanner()
          this.addRepoCard(true)

          if (this.repositories.length === 0) {
            Column({ space: 8 }) {
              Text('尚未订阅任何规则仓库').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.themeText)
              Text('在上方填入仓库索引 URL 后即可同步图源清单。').fontSize(13).fontColor(this.themeSubtext)
            }
            .width('100%').padding(20).backgroundColor(this.themeCardBg).borderRadius(14)
            .border({ width: 1, color: this.themeBorder })
          } else {
            Text(`已订阅仓库 (${this.repositories.length})`)
              .fontSize(13).fontWeight(FontWeight.Medium).fontColor(this.themePrimary)
              .width('100%').margin({ top: 4 })
            ForEach(this.repositories, (repo: RuleRepositoryRecord) => {
              Column({ space: 8 }) {
                Row({ space: 10 }) {
                  Column({ space: 3 }) {
                    Text(repo.name).fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.themeText)
                      .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(repo.url).fontSize(12).fontColor(this.themeSubtext)
                      .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(repo.lastError ? `上次同步失败：${repo.lastError}` : `上次同步：${this.formatSyncTime(repo.lastSyncedAt)}`)
                      .fontSize(11).fontColor(repo.lastError ? this.themeError : this.themeSubtext)
                      .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
                  }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                  Toggle({ type: ToggleType.Switch, isOn: repo.enabled })
                    .accessibilityText(`启用${repo.name}`)
                    .onChange((value: boolean) => {
                      if (value !== repo.enabled) this.handleToggleRepoEnabled(repo, value);
                    })
                }.width('100%')

                Row({ space: 8 }) {
                  Button(this.busyRepoUrl === repo.url ? '同步中…' : '立即同步')
                    .fontSize(12).height(32)
                    .backgroundColor(this.themeBg).fontColor(this.themeText)
                    .enabled(this.busyRepoUrl !== repo.url)
                    .onClick(() => { this.handleRefreshOne(repo.url); })
                  Button('移除订阅')
                    .fontSize(12).height(32)
                    .backgroundColor(Color.Transparent).fontColor(this.themeError)
                    .onClick(() => { this.confirmRemoveRepo(repo); })
                }.width('100%').justifyContent(FlexAlign.End)
              }
              .width('100%').padding(14).backgroundColor(this.themeCardBg).borderRadius(14)
              .border({ width: 1, color: this.themeBorder })
            }, (repo: RuleRepositoryRecord) =>
              `${repo.url}:${repo.name}:${repo.enabled}:${repo.lastSyncedAt}:${repo.lastError ?? ''}`)
          }

          Column({ space: 10 }) {
            Text('本地规则文件').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.themeText)
            Text('支持从本地文件直接导入或导出图源规则。')
              .fontSize(12).fontColor(this.themeSubtext)
            Row({ space: 8 }) {
              Button(this.jsonBusy ? '处理中…' : '导入本地规则')
                .fontSize(13).height(36).layoutWeight(1)
                .backgroundColor(this.themePrimary).fontColor(this.themeOnPrimary)
                .enabled(!this.jsonBusy)
                .onClick(() => { this.importLocalRuleJson(); })
              Button('导出本地规则')
                .fontSize(13).height(36).layoutWeight(1)
                .backgroundColor(this.themeBg).fontColor(this.themeText)
                .enabled(!this.jsonBusy && this.localRules.length > 0)
                .onClick(() => { this.exportLocalRuleJson(); })
            }.width('100%')

            if (this.localRules.length > 0) {
              Divider().color(this.themeDivider).margin({ top: 4, bottom: 2 })
              ForEach(this.localRules, (item: StoredLegadoSource) => {
                Row({ space: 8 }) {
                  Column({ space: 2 }) {
                    Text(item.name).fontSize(14).fontColor(this.themeText).maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(this.hostLabel(item.baseUrl))
                      .fontSize(12).fontColor(this.themeSubtext).maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                  Button('打开')
                    .fontSize(12).height(30)
                    .backgroundColor(this.themePrimaryContainer).fontColor(this.themePrimary)
                    .onClick(() => {
                      this.showRepoManager = false;
                      this.onOpenSource(item.sourceId);
                    })
                  Button('卸载')
                    .fontSize(12).height(30)
                    .backgroundColor(Color.Transparent).fontColor(this.themeError)
                    .onClick(() => { this.confirmUninstallRule(item.sourceId, item.name); })
                }.width('100%').padding({ top: 6, bottom: 6 })
              }, (item: StoredLegadoSource) =>
                `${item.sourceId}:${item.name}:${item.updatedAt}:${item.version ?? ''}:${item.schemaType ?? ''}`)
            }
          }
          .width('100%').padding(14).backgroundColor(this.themeCardBg).borderRadius(14)
          .border({ width: 1, color: this.themeBorder }).alignItems(HorizontalAlign.Start)
        }
        .width('100%').padding({ left: 16, right: 16, bottom: 24 + (this.inSheet ? this.bottomInset : 0) })
      }
      .layoutWeight(this.inSheet ? 0 : 1).flexShrink(1).width('100%').align(Alignment.Top)
      .contentEndOffset(this.inSheet ? 0 : this.bottomSpacing)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }
    .width('100%').height(this.inSheet ? LayoutPolicy.wrapContent : '100%')
    .backgroundColor(this.inSheet ? Color.Transparent : this.themeBg)
    .transition(pageMotion())
  }

  @Builder
  private ruleCard(item: RepoRuleDisplayItem) {
    Column({ space: 4 }) {
      Row({ space: 12 }) {
        SourceLogo({ iconUrl: item.meta.iconUrl ?? '', title: item.meta.name, logoSize: 40, cornerRadius: 10 })
        Column({ space: 4 }) {
          Row({ space: 8 }) {
            Text(item.meta.name).fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.themeText)
              .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
            Text(formatRuleLanguageName(item.meta.lang || 'all'))
              .fontSize(12).fontColor(this.themeSubtext).maxLines(1)
          }.width('100%')
          Text(item.meta.baseUrl.split('?')[0]).fontSize(12).fontColor(this.themeSubtext).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      }.width('100%').alignItems(VerticalAlign.Center)

      if (item.compatibilityIssue) {
        Text(item.state === 'not_installed' ? item.compatibilityIssue : `新版不兼容 · ${item.compatibilityIssue}`)
          .fontSize(12).fontColor(this.themeSubtext).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }

      Row({ space: 8 }) {
        if (this.busyRuleId === item.sourceId) {
          LoadingProgress().width(22).height(22).accessibilityText('正在处理图源').margin({ right: 12 })
        } else if (item.state === 'not_installed') {
          Button(item.compatibilityIssue ? '不兼容' : (item.meta.requiredFormats ? '安装' : '检查并安装'))
            .fontSize(13).height(36).padding({ left: 14, right: 14 })
            .backgroundColor(item.compatibilityIssue ? this.themePrimaryContainer : this.themePrimary)
            .fontColor(item.compatibilityIssue ? this.themeSubtext : this.themeOnPrimary)
            .enabled(!item.compatibilityIssue && !this.updatingAll)
            .onClick(() => { this.handleInstallOrUpdate(item); })
        } else {
          if (item.state === 'update_available') {
            Button(item.meta.requiredFormats ? '更新' : '检查并更新')
              .fontSize(13).height(36).padding({ left: 14, right: 14 })
              .backgroundColor(this.themePrimary).fontColor(this.themeOnPrimary)
              .enabled(!this.updatingAll)
              .onClick(() => { this.handleInstallOrUpdate(item); })
          }
          Button('卸载')
            .fontSize(13).height(36).padding({ left: 10, right: 10 })
            .backgroundColor(Color.Transparent).fontColor(this.themeSubtext)
            .onClick(() => { this.confirmUninstallRule(item.sourceId, item.meta.name); })
          Button('打开')
            .fontSize(13).height(36).padding({ left: 14, right: 14 })
            .backgroundColor(this.themePrimaryContainer).fontColor(this.themeText)
            .onClick(() => { this.onOpenSource(item.sourceId); })
        }
      }.width('100%').height(36).justifyContent(FlexAlign.End)
    }
    .width('100%').padding({ left: 12, right: 12, top: 8, bottom: 4 })
    .backgroundColor(this.themeCardBg).borderRadius(14)
  }

  @Builder
  private marketplaceView() {
    Column() {
      Row({ space: 8 }) {
        TextInput({ placeholder: '搜索图源名称、域名或语言', text: this.searchQuery })
          .onFocus(() => this.searchKeyboard.resize(this.getUIContext()))
          .onBlur(() => this.searchKeyboard.restore())
          .onDisAppear(() => this.searchKeyboard.restore())
          .layoutWeight(1).height(42)
          .enterKeyType(EnterKeyType.Search)
          .onSubmit(() => this.getUIContext().getFocusController().clearFocus())
          .onChange((value: string) => {
            this.searchQuery = value;
            this.applyFilters();
          })
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.arrow_clockwise')).fontSize(20).fontColor([this.themeText])
        }
          .width(42).height(42).backgroundColor(this.themeCardBg)
          .accessibilityText('同步全部仓库')
          .enabled(!this.refreshing && this.repositories.length > 0)
          .onClick(() => { this.handleRefreshAll(); })
        Button(`仓库 (${this.repositories.length})`)
          .fontSize(12).height(38).padding({ left: 12, right: 12 })
          .backgroundColor(this.themePrimaryContainer).fontColor(this.themePrimary)
          .borderRadius(19)
          .onClick(() => { this.showRepoManager = true; })
      }
      .width('100%').padding({ top: 10, bottom: 10 })

      if (this.repositories.length > 0) {
        Scroll() {
          Row({ space: 8 }) {
            this.filterChip('all')
            this.filterChip('updates')
            this.filterChip('installed')
            this.filterChip('available')
            if (this.repositories.length > 1) {
              ForEach(this.repositories, (repo: RuleRepositoryRecord) => {
                Button(repo.name)
                  .fontSize(12).height(30).padding({ left: 12, right: 12 })
                  .backgroundColor(this.selectedRepoFilter === repo.url ? this.themePrimary : this.themeCardBg)
                  .fontColor(this.selectedRepoFilter === repo.url ? this.themeOnPrimary : this.themeText)
                  .borderRadius(15)
                  .onClick(() => {
                    this.selectedRepoFilter = this.selectedRepoFilter === repo.url ? '' : repo.url;
                    this.applyFilters();
                  })
              }, (repo: RuleRepositoryRecord) => `${repo.url}:${repo.name}`)
            }
          }
        }
        .scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
        .width('100%').margin({ bottom: 8 })

        this.secondaryFilterBars()
      }

      this.noticeBanner()

      if (this.loading) {
        this.addRepoCard(false)
        LoadingProgress().width(32).height(32).margin({ top: 48 })
      } else if (this.repositories.length === 0) {
        Scroll() {
          Column() {
            this.addRepoCard(false)
            if (this.localRules.length > 0) {
              Column({ space: 10 }) {
                Row() {
                  Text(`已导入图源规则 (${this.localRules.length})`)
                    .fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.themeText).layoutWeight(1)
                  Text('立即可读').fontSize(12).fontColor(this.themePrimary)
                }.width('100%')
                ForEach(this.localRules, (item: StoredLegadoSource) => {
                  Row({ space: 8 }) {
                    Column({ space: 2 }) {
                      Text(item.name).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.themeText)
                        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                      Text(this.hostLabel(item.baseUrl))
                        .fontSize(12).fontColor(this.themeSubtext).maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }.alignItems(HorizontalAlign.Start).layoutWeight(1)
                    Button('卸载')
                      .fontSize(12).height(32).padding({ left: 10, right: 10 })
                      .backgroundColor(Color.Transparent).fontColor(this.themeError)
                      .onClick(() => { this.confirmUninstallRule(item.sourceId, item.name); })
                    Button('打开')
                      .fontSize(12).height(32).padding({ left: 14, right: 14 })
                      .backgroundColor(this.themePrimary).fontColor(this.themeOnPrimary)
                      .borderRadius(16)
                      .onClick(() => { this.onOpenSource(item.sourceId); })
                  }.width('100%').padding({ top: 6, bottom: 6 })
                }, (item: StoredLegadoSource) =>
                  `${item.sourceId}:${item.name}:${item.updatedAt}:${item.version ?? ''}:${item.schemaType ?? ''}`)
              }
              .width('100%').padding(16).margin({ top: 12 })
              .backgroundColor(this.themeCardBg).borderRadius(16)
              .border({ width: 1, color: this.themeBorder }).alignItems(HorizontalAlign.Start)
            }
            Column({ space: 14 }) {
              Text(this.localRules.length > 0 ? '订阅更多规则仓库' : '暂无已订阅的规则仓库')
                .fontSize(18).fontWeight(FontWeight.Medium).fontColor(this.themeText)
              Text('可一键导入合法开源示范漫画《小辣椒与萝卜头 (Pepper & Carrot · CC-BY 4.0)》立即体验阅读功能，或添加您自己的规则仓库 / 导入本地 JSON 规则。')
                .fontSize(13).fontColor(this.themeSubtext).textAlign(TextAlign.Center)
              Button(this.jsonBusy ? '正在导入示范源…' : '一键体验开源示范源 (Pepper & Carrot · CC-BY 4.0)')
                .fontSize(13).height(40).padding({ left: 18, right: 18 })
                .backgroundColor(this.themePrimaryContainer).fontColor(this.themePrimary)
                .borderRadius(20)
                .enabled(!this.jsonBusy)
                .onClick(() => { this.importOpenSourceDemoRules(); })
              Row({ space: 10 }) {
                Button('添加规则仓库')
                  .fontSize(14).height(40).padding({ left: 18, right: 18 })
                  .backgroundColor(this.themePrimary).fontColor(this.themeOnPrimary)
                  .borderRadius(20)
                  .onClick(() => { this.addRepoOpen = true; })
                Button(this.jsonBusy ? '导入中…' : '导入本地规则')
                  .fontSize(14).height(40).padding({ left: 16, right: 16 })
                  .backgroundColor(this.themeCardBg).fontColor(this.themeText)
                  .border({ width: 1, color: this.themeBorder }).borderRadius(20)
                  .enabled(!this.jsonBusy)
                  .onClick(() => { this.importLocalRuleJson(); })
              }
            }
            .width('100%').padding(24).margin({ top: 16 })
            .backgroundColor(this.themeCardBg).borderRadius(16)
            .border({ width: 1, color: this.themeBorder })
          }.width('100%')
        }.width('100%').layoutWeight(1).align(Alignment.Top)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          .onClick(() => { if (!this.addRepoOpen) this.getUIContext().getFocusController().clearFocus(); })
      } else {
        this.addRepoCard(false)
        this.marketplaceResults()
      }
    }
    .width('100%').height('100%').padding({ left: 16, right: 16 })
    .backgroundColor(this.themeBg)
    .hitTestBehavior(this.showRepoManager ? HitTestMode.None : HitTestMode.Default)
    .accessibilityLevel(this.showRepoManager ? 'no-hide-descendants' : 'auto')
  }

  @Builder
  private secondaryFilterBars() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Button(this.languageFilterExpanded
          ? `语言筛选 (${this.availableLanguages.length}) ▴`
          : `语言筛选 (${this.selectedLanguages.length > 0 ? `已选 ${this.selectedLanguages.length}` : '全部'}) ▾`)
          .fontSize(11).height(28).padding({ left: 10, right: 10 })
          .backgroundColor(this.selectedLanguages.length > 0 ? this.themePrimaryContainer : this.themeCardBg)
          .fontColor(this.selectedLanguages.length > 0 ? this.themePrimary : this.themeText)
          .borderRadius(14)
          .onClick(() => {
            this.languageFilterExpanded = !this.languageFilterExpanded;
          })
        Button(this.contentFilterExpanded ? '内容分级 ▴' : '内容分级 ▾')
          .fontSize(11).height(28).padding({ left: 10, right: 10 })
          .backgroundColor(this.themeCardBg).fontColor(this.themeText).borderRadius(14)
          .onClick(() => { this.contentFilterExpanded = !this.contentFilterExpanded; })
      }
      .width('100%')

      if (this.languageFilterExpanded) {
        Flex({ wrap: FlexWrap.Wrap }) {
          Button('全部语言')
            .fontSize(11).height(28).padding({ left: 10, right: 10 }).margin({ right: 6, bottom: 6 })
            .backgroundColor(this.selectedLanguages.length === 0 ? this.themePrimary : this.themeCardBg)
            .fontColor(this.selectedLanguages.length === 0 ? this.themeOnPrimary : this.themeText)
            .borderRadius(14)
            .onClick(() => {
              this.selectedLanguages = [];
              this.applyFilters();
            })

          ForEach(this.availableLanguages, (langItem: RepoRuleLanguageCount) => {
            Button(`${langItem.label} · ${langItem.count}`)
              .fontSize(11).height(28).padding({ left: 10, right: 10 }).margin({ right: 6, bottom: 6 })
              .backgroundColor(this.isLanguageSelected(langItem.lang) ? this.themePrimaryContainer : this.themeCardBg)
              .fontColor(this.isLanguageSelected(langItem.lang) ? this.themePrimary : this.themeText)
              .border({
                width: this.isLanguageSelected(langItem.lang) ? 1 : 0,
                color: this.themePrimary
              })
              .borderRadius(14)
              .onClick(() => { this.toggleLanguageFilter(langItem.lang); })
          }, (langItem: RepoRuleLanguageCount) => `${langItem.lang}:${langItem.count}:${this.isLanguageSelected(langItem.lang)}`)
        }
        .width('100%')
      }
      if (this.contentFilterExpanded) {
        Row({ space: 8 }) {
          this.contentFilterChip('safe', '全年龄', this.allowSafe)
          this.contentFilterChip('mixed', '混合', this.allowMixed)
        }
        .width('100%')
      }
    }
    .width('100%')
    .margin({ bottom: 10 })
  }

  @Builder
  private contentFilterChip(warning: RuleContentWarning, label: string, active: boolean) {
    Button(label)
      .fontSize(11).height(28).padding({ left: 10, right: 10 })
      .backgroundColor(active ? this.themePrimaryContainer : this.themeCardBg)
      .fontColor(active ? this.themePrimary : this.themeText)
      .border({ width: active ? 1 : 0, color: this.themePrimary })
      .borderRadius(14)
      .onClick(() => {
        if (warning === 'safe') this.allowSafe = !this.allowSafe;
        else if (warning === 'mixed') this.allowMixed = !this.allowMixed;
        this.applyFilters();
      })
  }

  @Builder
  private sectionHeader(section: RepoRuleSection) {
    Row({ space: 8 }) {
      Text(this.isSectionCollapsed(section.key) ? '▸' : '▾')
        .fontSize(13)
        .fontColor(section.kind === 'updates' ? this.themePrimary : this.themeSubtext)
      Text(section.title)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(section.kind === 'updates' ? this.themePrimary : this.themeSubtext)
        .layoutWeight(1)
      if (section.kind === 'updates') {
        Button(this.updatingAll ? '更新中…' : '全部更新')
          .fontSize(11)
          .height(26)
          .padding({ left: 10, right: 10 })
          .backgroundColor(this.themePrimary)
          .fontColor(this.themeOnPrimary)
          .borderRadius(13)
          .enabled(!this.updatingAll)
          .onClick(() => { this.handleUpdateAll(); })
      }
    }
    .width('100%')
    .padding({ top: 8, bottom: 6 })
    .backgroundColor(this.themeBg)
    .onClick(() => { this.toggleSectionCollapsed(section.key); })
  }

  @Builder
  private marketplaceResults() {
    if (this.filteredCount === 0) {
      Column({ space: 8 }) {
        Text('没有符合条件的图源规则').fontSize(16).fontColor(this.themeText)
        Text('可尝试切换状态或语言筛选标签，清除搜索词或在右上角「仓库」中同步更新。')
          .fontSize(13).fontColor(this.themeSubtext).textAlign(TextAlign.Center)
      }.width('100%').layoutWeight(1).padding({ top: 48, bottom: 48 })
        .onClick(() => this.getUIContext().getFocusController().clearFocus())
    } else {
      List({ space: 12 }) {
        ForEach(this.filteredSections.map((section: RepoRuleSection): string => section.key), (key: string) => {
          ListItemGroup({ header: () => this.sectionHeader(this.sectionByKey(key)), space: 10 }) {
            if (!this.isSectionCollapsed(key)) {
              if (this.resultsWidth < 640) {
                ForEach(this.sectionByKey(key).items, (item: RepoRuleDisplayItem) => {
                  ListItem() {
                    this.ruleCard(item)
                  }
                }, (item: RepoRuleDisplayItem) => this.ruleKey(item))
              } else {
                ForEach(this.chunkRulePairs(this.sectionByKey(key).items), (pair: RepoRuleDisplayItem[]) => {
                  ListItem() {
                    Row({ space: 12 }) {
                      Column() {
                        this.ruleCard(pair[0])
                      }.layoutWeight(1)
                      if (pair.length > 1) {
                        Column() {
                          this.ruleCard(pair[1])
                        }.layoutWeight(1)
                      } else {
                        Blank().layoutWeight(1)
                      }
                    }.width('100%').alignItems(VerticalAlign.Top)
                  }
                }, (pair: RepoRuleDisplayItem[]) =>
                  pair.length > 1
                    ? `${this.ruleKey(pair[0])}+${this.ruleKey(pair[1])}`
                    : this.ruleKey(pair[0]))
              }
            }
          }
        }, (key: string) => key)
      }
      .width('100%').constraintSize({ maxWidth: 1120 }).alignSelf(ItemAlign.Center)
      .onSizeChange((_: SizeOptions, size: SizeOptions) => { this.resultsWidth = Number(size.width); })
      .layoutWeight(1)
      .contentEndOffset(this.bottomSpacing)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      .onClick(() => this.getUIContext().getFocusController().clearFocus())
    }
  }

  @Builder
  private filterChip(key: RepoStateFilter) {
    Button(
      key === 'all' ? `全部 (${this.counts.all})` :
        key === 'updates' ? `待更新 (${this.counts.updates})` :
          key === 'installed' ? `已安装 (${this.counts.installed})` : `未安装 (${this.counts.available})`
    )
      .fontSize(12).height(30).padding({ left: 12, right: 12 })
      .backgroundColor(this.stateFilter === key ? this.themePrimary : this.themeCardBg)
      .fontColor(this.stateFilter === key ? this.themeOnPrimary : this.themeText)
      .borderRadius(15)
      .onClick(() => {
        this.stateFilter = key;
        this.applyFilters();
      })
  }

  build() {
    Stack() {
      if (!this.managerOnly) this.marketplaceView()
      if (this.managerOnly || this.showRepoManager) this.repoManagerView()
    }.width('100%').height(this.inSheet ? LayoutPolicy.wrapContent : '100%')
  }
}
