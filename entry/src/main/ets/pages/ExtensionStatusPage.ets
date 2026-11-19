import { showPageAlert } from './components/PageDialogs';
import type { ExtensionManifest } from '../core/extension/ExtensionContracts';
import { compareExtensionUpstream, extensionUpdateLabel, ExtensionUpdateStatus } from '../core/extension/ExtensionUpdateStatus';
import i18n from '@ohos.i18n';
import { manifestFilePickerRuntime, ManifestInstallStatus } from '../core/extension/ManifestFilePicker';
import { sourcePreferences } from '../core/data/SourcePreferences';
import { clearManwaCookies, MANWA_EXTENSION_ID, MANWA_SOURCE_ID } from '../core/source/ManwaSourceAdapter';
import { sourceRuntime } from '../core/source/SourceRuntime';
import { SourceCatalogEntry } from '../core/source/SourceCatalog';
import { sourceAdapterRegistry } from '../core/source/SourceAdapterRegistry';
import { backDispatcher } from '../core/navigation/BackDispatcher';
import { LegadoImportResult } from '../core/source/LegadoSourceImporter';
import { StoredLegadoSource } from '../core/source/LegadoRuleStore';
import http from '@ohos.net.http';
import util from '@ohos.util';
import { safeHttpRequest } from '../core/platform/PlatformIo';
import {
  decodeKeiyoushiIndex, decodeKeiyoushiList, keiyoushiListUrl, KEIYOUSHI_INDEX_URL,
  KeiyoushiExtension, KeiyoushiIndex, KeiyoushiSource, MAX_KEIYOUSHI_INDEX_BYTES
} from '../core/extension/KeiyoushiIndex';
import { decodeMiyomiDirectory, MIYOMI_DIRECTORY_URL, MiyomiEntry } from '../core/extension/MiyomiDirectory';

interface LocalExtensionRow {
  readonly id: string;
  readonly sources: SourceCatalogEntry[];
  readonly registered: boolean;
  readonly update: ExtensionUpdateStatus;
}

interface AvailableExtensionRow {
  readonly entry: KeiyoushiExtension;
  readonly heading: string;
}

@Component
export struct ExtensionStatusPage {
  @Link open: boolean;
  @Prop embedded: boolean = false;
  @Prop repositoryOnly: boolean = false;
  @StorageProp('appThemeBg') private themeBg: string = '#FFFBFE';
  @State private status: ManifestInstallStatus = manifestFilePickerRuntime.getStatus();
  @State private expectedSha256: string = '';
  @State private publisherFingerprint: string = '';
  @State private publisherKeyMessage: string = '';
  @State private trustedPublishers: string[] = [];
  @State private trustMessage: string = '';
  @State private registeredManifests: ExtensionManifest[] = [];
  @State private catalogEntries: SourceCatalogEntry[] = [];
  @State private removalMessage: string = '';
  @State private legadoMessage: string = '';
  @State private legadoBusy: boolean = false;
  @State private legadoRemoving: boolean = false;
  @State private legadoExporting: boolean = false;
  @State private manifestBusy: boolean = false;
  @State private ruleSources: StoredLegadoSource[] = [];
  @State private upstream: KeiyoushiIndex | undefined = undefined;
  @State private loadingDirectory: string = '';
  @State private upstreamBusy: boolean = false;
  @State private upstreamMessage: string = '';
  @State private upstreamQuery: string = '';
  @State private localQuery: string = '';
  @State private upstreamLimit: number = 20;
  @State private detailsLocalId: string = '';
  @State private detailsDirectoryId: string = '';
  @State private detailsSourceBusy: boolean = false;
  @State private settingsSourceId: string = '';
  @State private settingsPinned: boolean = false;
  @State private settingsManwaBackupRoute: boolean = false;
  @State private settingsReady: boolean = false;
  @State private detailsSourceError: string = '';
  @State private detailsIncognito: boolean = false;
  @State private detailsIncognitoBusy: boolean = false;
  @State private detailsIncognitoError: string = '';
  @State private detailsCookiesMessage: string = '';
  @State private directoryView: string = '';
  @State private toolPage: '' | 'repository' | 'manifest' | 'import' = '';
  @State private miyomiEntries: MiyomiEntry[] = [];
  @State private miyomiQuery: string = '';
  @State private miyomiSelection: string = '';
  @State private miyomiMangaOnly: boolean = true;

  aboutToAppear(): void {
    backDispatcher.register(this.repositoryOnly ? 'settingsExtensionRepository' : 'extensionDetails',
      (): boolean => this.closeDetails());
    if (this.repositoryOnly) {
      this.toolPage = 'repository';
      return;
    }
    if (this.status.state === 'SIGNATURE_VERIFIED' || this.status.state === 'ARTIFACT_VERIFIED' ||
      this.status.state === 'ARTIFACT_INVALID') this.status = manifestFilePickerRuntime.invalidateVerification();
    sourceRuntime.waitUntilReady().then(() => this.refreshRules());
    this.refreshTrustedPublishers();
    this.refreshRegisteredExtensions();
  }

  aboutToDisappear(): void {
    backDispatcher.remove(this.repositoryOnly ? 'settingsExtensionRepository' : 'extensionDetails');
    if (!this.repositoryOnly) manifestFilePickerRuntime.invalidateVerification();
  }

  private closeDetails(): boolean {
    if (this.settingsSourceId) {
      this.settingsSourceId = '';
      this.detailsSourceError = '';
      return true;
    }
    if (!this.detailsLocalId && !this.detailsDirectoryId) {
      if (this.repositoryOnly) {
        this.open = false;
        return true;
      }
      if (!this.toolPage) {
        if (!this.localQuery) return false;
        this.localQuery = '';
        return true;
      }
      if (!this.manifestBusy && !this.legadoBusy && !this.legadoRemoving && !this.legadoExporting) this.toolPage = '';
      return true;
    }
    if (this.detailsIncognitoBusy) return true;
    this.detailsLocalId = '';
    this.detailsDirectoryId = '';
    this.detailsSourceError = '';
    return true;
  }

  private async openLocalDetails(extensionId: string): Promise<void> {
    this.detailsIncognito = false;
    this.detailsIncognitoError = '';
    this.detailsCookiesMessage = '';
    this.detailsIncognitoBusy = true;
    this.detailsLocalId = extensionId;
    try {
      this.detailsIncognito = await sourcePreferences.isExtensionIncognito(extensionId);
    } catch (_) {
      this.detailsIncognitoError = '读取无痕阅读设置失败';
    } finally {
      this.detailsIncognitoBusy = false;
    }
  }

  private async setDetailsIncognito(enabled: boolean): Promise<void> {
    if (this.detailsIncognitoBusy || this.detailsIncognito === enabled) return;
    this.detailsIncognitoBusy = true;
    this.detailsIncognitoError = '';
    try {
      await sourcePreferences.saveExtensionIncognito(this.detailsLocalId, enabled);
      this.detailsIncognito = enabled;
    } catch (_) {
      this.detailsIncognitoError = '保存无痕阅读设置失败';
    } finally {
      this.detailsIncognitoBusy = false;
    }
  }

  private async clearDetailsCookies(): Promise<void> {
    if (this.detailsLocalId !== MANWA_EXTENSION_ID || this.detailsIncognitoBusy) return;
    this.detailsIncognitoBusy = true;
    this.detailsCookiesMessage = '';
    try {
      await clearManwaCookies();
      this.detailsCookiesMessage = '已清理此扩展的 Cookie';
    } catch (_) {
      this.detailsCookiesMessage = '清理 Cookie 失败';
    } finally {
      this.detailsIncognitoBusy = false;
    }
  }

  private currentLocalSources(): SourceCatalogEntry[] {
    return this.catalogEntries.filter((entry: SourceCatalogEntry): boolean =>
      entry.extensionId === this.detailsLocalId && entry.kind === 'native');
  }

  private currentDirectoryExtension(): KeiyoushiExtension | undefined {
    return this.upstream?.extensions.find((entry: KeiyoushiExtension): boolean =>
      entry.packageName === this.detailsDirectoryId);
  }

  private async changeDetailSources(sources: SourceCatalogEntry[], enabled: boolean): Promise<void> {
    if (this.detailsSourceBusy || this.manifestBusy) return;
    const changed = sources.filter((source: SourceCatalogEntry): boolean =>
      source.enabled !== enabled && sourceAdapterRegistry.canResolve(source));
    if (changed.length === 0) return;
    this.detailsSourceBusy = true;
    this.detailsSourceError = '';
    try {
      const catalog = sourceRuntime.getCatalog();
      await catalog.setSourcesEnabled(changed.map((source: SourceCatalogEntry): string => source.sourceId), enabled);
      this.catalogEntries = await catalog.list();
    } catch (_) {
      this.detailsSourceError = '保存书源状态失败';
    } finally {
      this.detailsSourceBusy = false;
    }
  }

  private async openSourceSettings(sourceId: string): Promise<void> {
    this.settingsSourceId = sourceId;
    this.settingsReady = false;
    this.detailsSourceError = '';
    try {
      const pins = await sourcePreferences.getPinnedSources();
      const backup = sourceId === MANWA_SOURCE_ID && await sourcePreferences.prefersManwaBackupImageRoute();
      if (this.settingsSourceId !== sourceId) return;
      this.settingsPinned = pins.includes(sourceId);
      this.settingsManwaBackupRoute = backup;
      this.settingsReady = true;
    } catch (_) {
      if (this.settingsSourceId === sourceId) this.detailsSourceError = '读取书源设置失败';
    }
  }

  private async setSourcePinned(sourceId: string, pinned: boolean): Promise<void> {
    if (this.detailsSourceBusy || !this.settingsReady || pinned === this.settingsPinned) return;
    this.detailsSourceBusy = true;
    this.detailsSourceError = '';
    try {
      const pins = (await sourcePreferences.getPinnedSources()).filter((id: string): boolean => id !== sourceId);
      if (pinned) pins.push(sourceId);
      await sourcePreferences.savePinnedSources(pins);
      if (this.settingsSourceId === sourceId) this.settingsPinned = pinned;
    } catch (_) {
      if (this.settingsSourceId === sourceId) this.detailsSourceError = '保存书源设置失败';
    } finally {
      this.detailsSourceBusy = false;
    }
  }

  private async setManwaBackupRoute(enabled: boolean): Promise<void> {
    if (this.settingsSourceId !== MANWA_SOURCE_ID || this.detailsSourceBusy ||
      !this.settingsReady || enabled === this.settingsManwaBackupRoute) return;
    this.detailsSourceBusy = true;
    this.detailsSourceError = '';
    try {
      await sourcePreferences.saveManwaBackupImageRoute(enabled);
      if (this.settingsSourceId === MANWA_SOURCE_ID) this.settingsManwaBackupRoute = enabled;
    } catch (_) {
      if (this.settingsSourceId === MANWA_SOURCE_ID) this.detailsSourceError = '保存漫蛙图片线路失败';
    } finally {
      this.detailsSourceBusy = false;
    }
  }

  private async refreshTrustedPublishers(): Promise<void> {
    try {
      this.trustedPublishers = await manifestFilePickerRuntime.listTrustedPublishers();
    } catch (error) {
      this.trustMessage = error instanceof Error ? error.message : String(error);
    }
  }

  private async refreshRegisteredExtensions(): Promise<void> {
    try {
      await sourceRuntime.waitUntilReady();
      const values = await Promise.all([manifestFilePickerRuntime.listRegisteredExtensionManifests(), sourceRuntime.getCatalog().list()]);
      this.registeredManifests = values[0];
      this.catalogEntries = values[1];
    } catch (_) {
      this.removalMessage = '无法读取已登记扩展';
    }
  }

  private localExtensionUpdate(id: string): ExtensionUpdateStatus {
    const manifest = this.registeredManifests.find((item: ExtensionManifest): boolean => item.extensionId === id);
    return compareExtensionUpstream(manifest, this.upstream);
  }

  private localExtensions(loaded: boolean): LocalExtensionRow[] {
    const groups = new Map<string, SourceCatalogEntry[]>();
    for (const manifest of this.registeredManifests) groups.set(manifest.extensionId, []);
    for (const entry of this.catalogEntries) {
      if (entry.kind !== 'native' || (!groups.has(entry.extensionId) && !sourceAdapterRegistry.canResolve(entry))) continue;
      const sources = groups.get(entry.extensionId) ?? [];
      sources.push(entry);
      groups.set(entry.extensionId, sources);
    }
    const queries = this.extensionQueries(this.localQuery);
    const rows: LocalExtensionRow[] = [];
    groups.forEach((sources: SourceCatalogEntry[], id: string): void => {
      const canLoad = sources.some((entry: SourceCatalogEntry): boolean => sourceAdapterRegistry.canResolve(entry));
      if (loaded !== canLoad) return;
      if (queries.length > 0 && !queries.some((query: string): boolean =>
        id.toLowerCase().includes(query) || sources.some((entry: SourceCatalogEntry): boolean =>
          entry.name.toLowerCase().includes(query) || entry.lang.toLowerCase().includes(query) ||
          entry.sourceId === query))) return;
      const manifest = this.registeredManifests.find((item: ExtensionManifest): boolean => item.extensionId === id);
      rows.push({ id, sources, registered: manifest !== undefined, update: this.localExtensionUpdate(id) });
    });
    return rows.sort((a: LocalExtensionRow, b: LocalExtensionRow): number =>
      (a.sources[0]?.name ?? a.id).localeCompare(b.sources[0]?.name ?? b.id));
  }

  private extensionLanguage(entry: KeiyoushiExtension): string {
    const first = entry.sources[0]?.language ?? '';
    return entry.sources.some((source: KeiyoushiSource): boolean => source.language !== first) ? 'all' : first;
  }

  private extensionLanguageLabel(language: string): string {
    if (language === 'all') return '多语言';
    if (!language || language === 'other') return '其他语言';
    try {
      return i18n.System.getDisplayLanguage(language, i18n.System.getSystemLanguage()) || language;
    } catch (_) {
      return language;
    }
  }

  private availableExtensions(): AvailableExtensionRow[] {
    const entries = this.upstreamResults().slice();
    const headings = new Map<string, string>();
    for (const entry of entries) {
      const language = this.extensionLanguage(entry);
      if (!headings.has(language)) headings.set(language, this.extensionLanguageLabel(language));
    }
    entries.sort((a: KeiyoushiExtension, b: KeiyoushiExtension): number => {
      const langA = this.extensionLanguage(a);
      const langB = this.extensionLanguage(b);
      if (langA === langB) return a.name.localeCompare(b.name);
      if (langA === 'all' || !langB) return -1;
      if (langB === 'all' || !langA) return 1;
      return (headings.get(langA) ?? langA).localeCompare(headings.get(langB) ?? langB) || langA.localeCompare(langB);
    });
    const rows: AvailableExtensionRow[] = [];
    let previous = '-';
    for (const entry of entries.slice(0, this.upstreamLimit)) {
      const language = this.extensionLanguage(entry);
      rows.push({ entry, heading: language === previous ? '' : (headings.get(language) ?? language) });
      previous = language;
    }
    return rows;
  }

  private confirmRemoveExtension(extensionId: string): void {
    showPageAlert(this.getUIContext(), {
      title: '移除扩展登记',
      message: `移除「${extensionId}」及其来源登记？书架、阅读进度、离线文件和发布者信任将保留。`,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '移除', action: () => { this.removeExtension(extensionId); } }
    });
  }

  private async removeExtension(extensionId: string): Promise<void> {
    if (this.manifestBusy) return;
    this.manifestBusy = true;
    try {
      await manifestFilePickerRuntime.removeRegisteredExtension(extensionId);
      this.removalMessage = '已移除扩展登记';
      if (this.detailsLocalId === extensionId) this.closeDetails();
      await this.refreshRegisteredExtensions();
    } catch (error) {
      this.removalMessage = `移除失败：${error instanceof Error ? error.message : String(error)}`;
    } finally {
      this.manifestBusy = false;
    }
  }

  private async changePublisherTrust(fingerprint?: string): Promise<void> {
    this.manifestBusy = true;
    try {
      if (fingerprint === undefined) {
        await manifestFilePickerRuntime.rememberPublisher();
        this.trustMessage = '已在本机记住此发布者';
      } else {
        await manifestFilePickerRuntime.revokePublisher(fingerprint);
        if (this.publisherFingerprint.trim().toLowerCase() === fingerprint) this.publisherFingerprint = '';
        this.trustMessage = '已撤销此发布者的本机信任';
      }
      await this.refreshTrustedPublishers();
    } catch (error) {
      this.trustMessage = error instanceof Error ? error.message : String(error);
    } finally {
      this.status = manifestFilePickerRuntime.getStatus();
      this.manifestBusy = false;
    }
  }

  private refreshRules(): Promise<void> {
    return sourceRuntime.listLegadoRules().then((items: StoredLegadoSource[]) => { this.ruleSources = items; });
  }

  private async fetchUpstream(url: string): Promise<Uint8Array> {
    const request = http.createHttp();
    try {
      const response = await safeHttpRequest(request, url, {
        method: http.RequestMethod.GET, expectDataType: http.HttpDataType.ARRAY_BUFFER,
        maxLimit: MAX_KEIYOUSHI_INDEX_BYTES, connectTimeout: 10000, readTimeout: 15000, usingCache: false
      });
      if (response.responseCode !== 200) throw new Error(`HTTP ${response.responseCode}`);
      if (!(response.result instanceof ArrayBuffer)) throw new Error('仓库返回的数据不是二进制索引');
      return new Uint8Array(response.result);
    } finally {
      request.destroy();
    }
  }

  private async loadUpstream(): Promise<void> {
    this.upstreamBusy = true;
    this.loadingDirectory = 'Keiyoushi';
    this.upstreamMessage = '';
    try {
      const index = decodeKeiyoushiIndex(await this.fetchUpstream(KEIYOUSHI_INDEX_URL));
      this.upstream = index.listUrl
        ? decodeKeiyoushiList(index.name, await this.fetchUpstream(keiyoushiListUrl(index.listUrl)))
        : index;
      this.upstreamLimit = 20;
      this.directoryView = 'keiyoushi';
    } catch (error) {
      this.upstreamMessage = `读取 Keiyoushi 失败：${error instanceof Error ? error.message : String(error)}`;
    } finally {
      this.upstreamBusy = false;
    }
  }

  private async loadMiyomi(): Promise<void> {
    this.upstreamBusy = true;
    this.loadingDirectory = 'Miyomi';
    this.upstreamMessage = '';
    try {
      const bytes = await this.fetchUpstream(MIYOMI_DIRECTORY_URL);
      const text = util.TextDecoder.create('utf-8', { fatal: true }).decodeToString(bytes);
      this.miyomiEntries = decodeMiyomiDirectory(text);
      this.miyomiSelection = '';
      this.directoryView = 'miyomi';
    } catch (error) {
      this.upstreamMessage = `读取 Miyomi 失败：${error instanceof Error ? error.message : String(error)}`;
    } finally {
      this.upstreamBusy = false;
    }
  }

  private miyomiResults(): MiyomiEntry[] {
    const query = this.miyomiQuery.trim().toLowerCase();
    return this.miyomiEntries.filter((entry: MiyomiEntry): boolean =>
      entry.manga === this.miyomiMangaOnly && (query.length === 0 ||
        entry.name.toLowerCase().includes(query) || entry.slug.includes(query) ||
        entry.hosts.some((host: string): boolean => host.toLowerCase().includes(query))));
  }

  private upstreamResults(): KeiyoushiExtension[] {
    const items = this.upstream?.extensions ?? [];
    const queries = this.extensionQueries(this.upstreamQuery);
    if (queries.length === 0) return items;
    return items.filter((entry: KeiyoushiExtension): boolean =>
      queries.some((query: string): boolean =>
        entry.name.toLowerCase().includes(query) || entry.packageName.toLowerCase().includes(query) ||
        entry.sources.some((source: KeiyoushiSource): boolean => source.id === query ||
          source.name.toLowerCase().includes(query) || source.language.toLowerCase() === query)));
  }

  private extensionQueries(value: string): string[] {
    return value.toLowerCase().split(',').map((query: string): string => query.trim())
      .filter((query: string): boolean => query.length > 0);
  }

  /** Legado book sources are stored as data. Rules are evaluated declaratively; scripts are never executed. */
  private async importLegado(): Promise<void> {
    if (this.legadoBusy || this.legadoRemoving || this.legadoExporting || this.manifestBusy) return;
    this.legadoBusy = true;
    this.legadoMessage = '';
    try {
      const text = await manifestFilePickerRuntime.selectLegadoText();
      if (text === undefined) {
        this.legadoMessage = '用户取消了文件选择';
        return;
      }
      if (!text) {
        this.legadoMessage = '所选文件无法读取为文本';
        return;
      }
      const result: LegadoImportResult = await sourceRuntime.importLegadoJson(text);
      const parts: string[] = [];
      if (result.imported > 0) parts.push(`已导入 ${result.imported} 个书源`);
      if (result.scriptOnly > 0) parts.push(`其中 ${result.scriptOnly} 个含脚本规则，脚本不会执行`);
      if (result.errors.length > 0) parts.push(result.errors.join('；'));
      this.legadoMessage = parts.length > 0 ? parts.join('；') : '没有可导入的书源';
      await this.refreshRules();
    } catch (error) {
      this.legadoMessage = error instanceof Error ? error.message : String(error);
    } finally {
      this.legadoBusy = false;
    }
  }

  private async exportLegado(): Promise<void> {
    if (this.legadoBusy || this.legadoRemoving || this.legadoExporting || this.manifestBusy) return;
    this.legadoExporting = true;
    this.legadoMessage = '';
    try {
      const result = await sourceRuntime.prepareLegadoExport();
      if (result.exported === 0) {
        this.legadoMessage = `没有可导出的匿名书源，跳过 ${result.skipped} 个`;
        return;
      }
      const saved = await manifestFilePickerRuntime.saveLegadoText(result.json);
      this.legadoMessage = saved ? `已导出 ${result.exported} 个书源，跳过 ${result.skipped} 个` : '已取消导出';
    } catch (error) {
      const message = error instanceof Error ? error.message : String(error);
      this.legadoMessage = `导出书源失败（${message}）`;
    } finally {
      this.legadoExporting = false;
    }
  }

  private confirmRemoveLegado(item: StoredLegadoSource): void {
    showPageAlert(this.getUIContext(), {
      title: '移除书源',
      message: `移除「${item.name}」？书架、阅读历史和离线下载会保留。`,
      primaryButton: { value: '取消', action: () => {} },
      secondaryButton: { value: '移除', action: () => { this.removeLegado(item.sourceId); } }
    });
  }

  private async removeLegado(sourceId: string): Promise<void> {
    if (this.legadoBusy || this.legadoRemoving || this.legadoExporting || this.manifestBusy) return;
    this.legadoRemoving = true;
    this.legadoMessage = '';
    let removed: boolean = false;
    try {
      await sourceRuntime.removeLegadoSource(sourceId);
      removed = true;
      this.ruleSources = this.ruleSources.filter((item: StoredLegadoSource): boolean => item.sourceId !== sourceId);
      await this.refreshRules();
      this.legadoMessage = '已移除书源';
    } catch (error) {
      const message = error instanceof Error ? error.message : String(error);
      this.legadoMessage = removed ? `书源已移除，列表刷新失败（${message}）` : `移除书源失败（${message}）`;
    } finally {
      this.legadoRemoving = false;
    }
  }

  private selectManifest(): void {
    this.manifestBusy = true;
    const expected: string = this.expectedSha256.trim();
    manifestFilePickerRuntime.selectManifest(expected.length > 0 ? expected : undefined)
      .then((result: ManifestInstallStatus) => this.status = result)
      .finally(() => this.manifestBusy = false);
  }

  private async selectPublisherKey(): Promise<void> {
    this.manifestBusy = true;
    try {
      if (await manifestFilePickerRuntime.selectPublisherKey()) this.publisherKeyMessage = '已选择发布者公钥';
    } catch (error) {
      this.publisherKeyMessage = error instanceof Error ? error.message : String(error);
    } finally {
      this.status = manifestFilePickerRuntime.getStatus();
      this.manifestBusy = false;
    }
  }

  private async verifyManifest(): Promise<void> {
    this.manifestBusy = true;
    try {
      this.status = await manifestFilePickerRuntime.verify(this.publisherFingerprint, this.expectedSha256);
    } finally {
      this.manifestBusy = false;
    }
  }

  private async importManifest(): Promise<void> {
    if (this.status.state !== 'ARTIFACT_VERIFIED') return;
    this.manifestBusy = true;
    try {
      await sourceRuntime.waitUntilReady();
      this.status = await manifestFilePickerRuntime.commitVerifiedManifest();
      await this.refreshRegisteredExtensions();
    } catch (error) {
      this.status = { state: 'ERROR', uri: this.status.uri, sha256: this.status.sha256,
        message: error instanceof Error ? error.message : String(error) };
    } finally {
      this.manifestBusy = false;
    }
  }

  private async selectArtifact(): Promise<void> {
    this.manifestBusy = true;
    try {
      this.status = await manifestFilePickerRuntime.selectArtifact();
    } finally {
      this.manifestBusy = false;
    }
  }

  @Builder
  private extensionIcon(name: string, size: number) {
    Text(name.slice(0, 1).toUpperCase())
      .width(size).height(size).textAlign(TextAlign.Center)
      .fontSize(size / 2).fontWeight(FontWeight.Medium)
      .fontColor('#4F378B').backgroundColor('#EADDFF').borderRadius(size / 4)
  }

  @Builder
  private localExtensionSection(heading: string, loaded: boolean) {
    if (this.localExtensions(loaded).length > 0) {
      Text(heading).fontSize(14).fontWeight(FontWeight.Medium).fontColor('#6750A4')
        .width('100%').padding({ top: 12, bottom: 8 })
      ForEach(this.localExtensions(loaded), (row: LocalExtensionRow) => {
        Row({ space: 12 }) {
          this.extensionIcon(row.sources[0]?.name ?? row.id, 40)
          Column({ space: 4 }) {
            Text(row.sources[0]?.name ?? row.id).fontSize(16).fontWeight(FontWeight.Medium)
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(extensionUpdateLabel(row.update)).fontSize(12)
              .fontColor(row.update.kind === 'upstream-newer' ? '#6750A4' : '#6B7280')
            if (row.sources.length > 0) {
              Text(`${row.sources[0].version} · ${row.sources.length} 个来源`).fontSize(12).fontColor('#6B7280')

            }
          }
          .alignItems(HorizontalAlign.Start).layoutWeight(1)
          if (row.registered) {
            Button('移除登记').fontSize(12).enabled(!this.manifestBusy)
              .onClick(() => this.confirmRemoveExtension(row.id))
          } else {
            Text('内置').fontSize(12).fontColor('#6B7280')
          }
        }
        .width('100%').constraintSize({ minHeight: 72 }).padding({ top: 8, bottom: 8 })
        .onClick(() => { this.openLocalDetails(row.id); })
      }, (row: LocalExtensionRow) => `${row.id}:${row.sources[0]?.version ?? ''}:${row.sources.length}:${row.update.kind}:${row.update.upstreamVersion ?? ''}`)
    }
  }

  @Builder
  private extensionPrivacy() {
    Row() {
      Column({ space: 4 }) {
        Text('无痕阅读').fontSize(15)
        Text('此扩展的阅读不保留历史和阅读进度，也不同步进度记录').fontSize(12).fontColor('#6B7280')
      }
      .alignItems(HorizontalAlign.Start).layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: this.detailsIncognito })
        .enabled(!this.detailsIncognitoBusy)
        .accessibilityText('扩展无痕阅读')
        .onChange((enabled: boolean) => { this.setDetailsIncognito(enabled); })
    }
    .width('100%').padding(12).backgroundColor('#FFFFFF').borderRadius(10)
    if (this.detailsIncognitoError.length > 0) {
      Text(this.detailsIncognitoError).fontSize(13).fontColor('#B3261E')
    }
    if (this.detailsLocalId === MANWA_EXTENSION_ID) {
      if (this.detailsCookiesMessage) Text(this.detailsCookiesMessage).fontSize(13)
    } else {
      Text('清理 Cookie · 此扩展没有本地 Cookie 会话').fontSize(13).fontColor('#6B7280')
    }
  }

  private extensionMenu(sources: SourceCatalogEntry[]): MenuElement[] {
    const actions: MenuElement[] = [
      { value: '全部启用', action: () => { this.changeDetailSources(sources, true); } },
      { value: '全部禁用', action: () => { this.changeDetailSources(sources, false); } }
    ];
    if (this.detailsLocalId === MANWA_EXTENSION_ID) {
      actions.push({ value: '清理 Cookie', action: () => { this.clearDetailsCookies(); } });
    }
    return actions;
  }

  @Builder
  private extensionDetails(sources: SourceCatalogEntry[], directory: KeiyoushiExtension | undefined) {
    Column() {
      Row() {
        Button('‹').fontSize(25).width(48).height(48).padding(0)
          .backgroundColor(Color.Transparent).fontColor('#1D1B20').accessibilityText('返回')
          .onClick(() => this.closeDetails())
        Text('扩展详情').fontSize(20).fontWeight(FontWeight.Medium).layoutWeight(1).margin({ left: 12 })
        if (sources.some((source: SourceCatalogEntry): boolean => sourceAdapterRegistry.canResolve(source))) {
          Button('⋮').fontSize(22).width(48).height(48).padding(0)
            .backgroundColor(Color.Transparent).fontColor('#1D1B20').accessibilityText('扩展操作')
            .enabled(!this.detailsSourceBusy && !this.manifestBusy && !this.detailsIncognitoBusy)
            .bindMenu(this.extensionMenu(sources))
        }
      }
      .width('100%').padding(16)
      Divider()
      Scroll() {
        Column({ space: 10 }) {
          Column({ space: 6 }) {
            this.extensionIcon(directory?.name ?? sources[0]?.name ?? this.detailsLocalId, 88)
            Text(directory?.name ?? sources[0]?.name ?? this.detailsLocalId)
              .fontSize(22).fontWeight(FontWeight.Medium).textAlign(TextAlign.Center)
            Text(directory?.packageName ?? this.detailsLocalId)
              .fontSize(12).fontColor('#6B7280').textAlign(TextAlign.Center)
          }.width('100%').padding({ top: 4, bottom: 8 })
          Row() {
            Column({ space: 4 }) {
              Text(directory?.version ?? sources[0]?.version ?? '—').fontSize(16)
              Text('版本').fontSize(12).fontColor('#6B7280')
            }.layoutWeight(1)
            Divider().vertical(true).height(24)
            Column({ space: 4 }) {
              Text(directory?.sources[0]?.language ?? sources[0]?.lang ?? '—').fontSize(16)
              Text('语言').fontSize(12).fontColor('#6B7280')
            }.layoutWeight(1)
          }.width('100%').padding({ top: 4, bottom: 4 })
          if (!directory) {
            Text(extensionUpdateLabel(this.localExtensionUpdate(this.detailsLocalId))).fontSize(13)
              .fontColor(this.localExtensionUpdate(this.detailsLocalId).kind === 'upstream-newer' ? '#6750A4' : '#6B7280')
          }
          if (directory) {
            Text('上游 Android APK 目录记录').fontSize(13).fontColor('#6B7280')
          } else if (this.registeredManifests.some((manifest: ExtensionManifest): boolean => manifest.extensionId === this.detailsLocalId)) {
            Button('移除登记').fontSize(13).enabled(!this.manifestBusy && !this.detailsSourceBusy)
              .onClick(() => this.confirmRemoveExtension(this.detailsLocalId))
          } else {
            Text('内置扩展').fontSize(13).fontColor('#6B7280')
          }
          if (!directory && sources.some((source: SourceCatalogEntry): boolean => sourceAdapterRegistry.canResolve(source))) {
            this.extensionPrivacy()
          }
          Divider().margin({ top: 6, bottom: 6 })
          Text(`来源 ${directory?.sources.length ?? sources.length}`).fontSize(16).fontWeight(FontWeight.Medium)
          if (directory) {
            ForEach(directory.sources, (source: KeiyoushiSource) => {
              Column({ space: 4 }) {
                Text(source.name).fontSize(15)
                Text(`${source.language} · ${source.id}`).fontSize(12).fontColor('#6B7280')
              }
              .width('100%').padding(12).alignItems(HorizontalAlign.Start).backgroundColor('#FFFFFF').borderRadius(10)
            }, (source: KeiyoushiSource, index: number) => `${source.id}:${index}`)
          } else {
            ForEach(sources, (source: SourceCatalogEntry) => {
              Row() {
                Column({ space: 4 }) {
                  Text(source.name).fontSize(15)
                  Text(`${source.lang} · ${source.sourceId}`).fontSize(12).fontColor('#6B7280')
                }
                .alignItems(HorizontalAlign.Start).layoutWeight(1)
                if (sourceAdapterRegistry.canResolve(source)) {
                  Button('设置').fontSize(12).accessibilityText(`${source.name}，来源设置`)
                    .enabled(!this.detailsSourceBusy && !this.manifestBusy)
                    .onClick(() => { this.openSourceSettings(source.sourceId); })
                    .margin({ right: 12 })
                  Toggle({ type: ToggleType.Switch, isOn: source.enabled })
                    .enabled(!this.detailsSourceBusy && !this.manifestBusy)
                    .accessibilityText(`${source.name}，${source.enabled ? '已启用' : '已禁用'}`)
                    .onChange((enabled: boolean) => { this.changeDetailSources([source], enabled); })
                } else {
                  Text('未加载').fontSize(13).fontColor('#6B7280')
                }
              }
              .width('100%').constraintSize({ minHeight: 64 }).padding({ top: 8, bottom: 8 })
            }, (source: SourceCatalogEntry) => `${source.sourceId}:${source.enabled}`)
          }
          if ((directory?.sources.length ?? sources.length) === 0) {
            Text('没有可显示的来源').fontSize(14).fontColor('#6B7280')
          }
          if (this.removalMessage.length > 0) Text(this.removalMessage).fontSize(13)
          if (this.detailsSourceError.length > 0) Text(this.detailsSourceError).fontSize(13).fontColor('#B3261E')
        }
        .width('100%').padding(20).alignItems(HorizontalAlign.Start)
      }
      .width('100%').layoutWeight(1).align(Alignment.Top)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }
    .width('100%').height('100%').backgroundColor('#F7F7F7')
    .visibility(this.settingsSourceId ? Visibility.Hidden : Visibility.Visible)
  }

  @Builder
  private sourceSettings(source: SourceCatalogEntry | undefined) {
    Column({ space: 12 }) {
      Row() {
        Button('‹').fontSize(25).width(48).height(48).padding(0)
          .backgroundColor(Color.Transparent).fontColor('#1D1B20').accessibilityText('返回')
          .onClick(() => this.closeDetails())
        Text('来源设置').fontSize(20).fontWeight(FontWeight.Medium).margin({ left: 12 })
      }.width('100%')
      Divider()
      if (source) {
        Text(source.name).fontSize(18).fontWeight(FontWeight.Medium)
        Row() {
          Text('置顶书源').fontSize(15).layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.settingsPinned })
            .enabled(this.settingsReady && !this.detailsSourceBusy)
            .accessibilityText('置顶书源')
            .onChange((pinned: boolean) => { this.setSourcePinned(source.sourceId, pinned); })
        }.width('100%')
        if (source.sourceId === MANWA_SOURCE_ID) {
          Row() {
            Column({ space: 4 }) {
              Text('优先使用备用图片线路').fontSize(15)
              Text('在下次从来源加载章节图片时生效').fontSize(12).fontColor('#6B7280')
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: this.settingsManwaBackupRoute })
              .enabled(this.settingsReady && !this.detailsSourceBusy)
              .accessibilityText('优先使用备用图片线路')
              .onChange((enabled: boolean) => { this.setManwaBackupRoute(enabled); })
          }.width('100%')
        }
      }
      if (this.detailsSourceError) Text(this.detailsSourceError).fontSize(13).fontColor('#B3261E')
    }.alignItems(HorizontalAlign.Start).width('100%').height('100%').padding(16).backgroundColor('#F7F7F7')
  }

  @Builder
  private extensionList() {
    Column() {
      if (!this.embedded) {
        Row() {
          Button('返回').enabled(!this.manifestBusy).onClick(() => this.open = false)
          Blank()
          Text('扩展安装').fontSize(20).fontWeight(FontWeight.Medium)
          Blank()
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 16, bottom: 16 })
        Divider()
      }

      Refresh({ refreshing: this.upstreamBusy }) {
      Scroll() {
        Column() {
        Row() {
          TextInput({ placeholder: '搜索扩展、来源、语言或 ID', text: this.localQuery })
            .layoutWeight(1).enterKeyType(EnterKeyType.Search)
            .onSubmit(() => { this.getUIContext().getFocusController().clearFocus(); })
            .onChange((value: string) => { this.localQuery = value; })
          if (this.localQuery.length > 0) {
            Button({ type: ButtonType.Circle }) {
              SymbolGlyph($r('sys.symbol.xmark')).fontSize(20).fontColor(['#49454F'])
            }.width(48).height(48).backgroundColor(Color.Transparent)
              .accessibilityText('清空搜索').onClick(() => { this.localQuery = ''; })
          }
          Button('⋮').fontSize(22).width(48).height(48).padding(0)
            .backgroundColor(Color.Transparent).fontColor('#49454F').accessibilityText('更多选项')
            .bindMenu([{ value: '扩展仓库', action: () => { this.toolPage = 'repository'; } }])
        }.width('100%').margin({ bottom: 10 })
        this.localExtensionSection('未加载扩展', false)
        this.localExtensionSection('已加载扩展', true)
        if (this.extensionQueries(this.localQuery).length > 0 &&
          this.localExtensions(false).length === 0 && this.localExtensions(true).length === 0) {
          Text('没有匹配的本地扩展').fontSize(13).fontColor('#6B7280')
        }
        if (this.removalMessage) Text(this.removalMessage).fontSize(13).margin({ top: 8 })

        Row() {
          Button('签名登记').fontSize(13).layoutWeight(1).onClick(() => this.toolPage = 'manifest')
          Button('书源导入').fontSize(13).layoutWeight(1).onClick(() => this.toolPage = 'import')
        }.width('100%').margin({ top: 12 })
        if (this.upstreamMessage && !this.toolPage) {
          Text(this.upstreamMessage).fontSize(13).fontColor('#B3261E').margin({ top: 10 })
        }
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 8, bottom: 16 })
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%').height('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Auto)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      }
      .layoutWeight(1)
      .width('100%')
      .pullToRefresh(!this.upstreamBusy && !this.manifestBusy && !this.legadoBusy &&
        !this.legadoRemoving && !this.legadoExporting)
      .onRefreshing(() => {
        if (this.directoryView === 'miyomi') this.loadMiyomi();
        else this.loadUpstream();
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#F7F7F7')
    .visibility(this.detailsLocalId || this.detailsDirectoryId || this.toolPage ? Visibility.Hidden : Visibility.Visible)
  }

  @Builder
  private extensionTools() {
    Column() {
      Row({ space: 12 }) {
        Button('‹').fontSize(25).width(48).height(48).padding(0)
          .backgroundColor(Color.Transparent).fontColor('#1D1B20').accessibilityText('返回')
          .onClick(() => this.closeDetails())
        Text(this.toolPage === 'repository' ? '扩展仓库' : this.toolPage === 'manifest' ? '签名登记' : '书源导入')
          .fontSize(20).fontWeight(FontWeight.Medium).layoutWeight(1)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.toolPage === 'repository') {
          Button() {
            SymbolGlyph($r('sys.symbol.arrow_clockwise')).fontSize(22).fontColor(['#49454F'])
          }.width(48).height(48).padding(0).backgroundColor(Color.Transparent)
            .accessibilityText('刷新目录').enabled(!this.upstreamBusy)
            .onClick(() => {
              if (this.loadingDirectory === 'Miyomi') this.loadMiyomi();
              else this.loadUpstream();
            })
        }
      }.width('100%').padding({ left: 12, right: 16, top: 8, bottom: 8 })
      Divider()
      Scroll() {
        Column() {
          if (this.toolPage === 'repository') {
            if (this.directoryView !== 'miyomi') {
              Row() {
                TextInput({ placeholder: '搜索扩展、来源、语言或 ID', text: this.upstreamQuery })
                  .layoutWeight(1)
                  .enterKeyType(EnterKeyType.Search)
                  .onSubmit(() => { this.getUIContext().getFocusController().clearFocus(); })
                  .onChange((value: string) => { this.upstreamQuery = value; this.upstreamLimit = 20; })
                if (this.upstreamQuery.length > 0) {
                  Button({ type: ButtonType.Circle }) {
                    SymbolGlyph($r('sys.symbol.xmark')).fontSize(20).fontColor(['#49454F'])
                  }.width(48).height(48).backgroundColor(Color.Transparent)
                    .accessibilityText('清空搜索').onClick(() => { this.upstreamQuery = ''; this.upstreamLimit = 20; })
                }
              }.width('100%')
            }
            Button({ type: ButtonType.Normal }) {
              Column({ space: 4 }) {
                Text('Miyomi').fontSize(16).fontColor('#1D1B20')
                Text(this.directoryView === 'miyomi' ? '刷新目录' : '查看目录')
                  .fontSize(13).fontColor('#49454F')
              }.width('100%').alignItems(HorizontalAlign.Start).padding(12)
            }.width('100%').height(64).backgroundColor(Color.Transparent)
              .enabled(!this.upstreamBusy).onClick(() => this.loadMiyomi())
            Button({ type: ButtonType.Normal }) {
              Column({ space: 4 }) {
                Text('Keiyoushi').fontSize(16).fontColor('#1D1B20')
                Text(this.directoryView === 'keiyoushi' ? '刷新目录' : '查看目录')
                  .fontSize(13).fontColor('#49454F')
              }.width('100%').alignItems(HorizontalAlign.Start).padding(12)
            }.width('100%').height(64).backgroundColor(Color.Transparent)
              .enabled(!this.upstreamBusy).onClick(() => this.loadUpstream())
            if (this.upstreamBusy) {
              LoadingProgress().width(32).height(32).margin({ top: 12 }).accessibilityText('正在读取目录')
              Text(`正在读取 ${this.loadingDirectory} 目录…`).fontSize(13)
            }
            if (this.upstreamMessage.length > 0) {
              Text(this.upstreamMessage).fontSize(13).fontColor('#B3261E').margin({ top: 10 })
              Button('重试').enabled(!this.upstreamBusy).onClick(() => {
                if (this.loadingDirectory === 'Miyomi') this.loadMiyomi();
                else this.loadUpstream();
              })
            }
            if (this.directoryView === 'miyomi') {
              Text(`Miyomi · ${this.miyomiEntries.length} 条目录记录`)
                .fontSize(15).margin({ top: 10 })
              Text('用于追溯上游项目，兼容宿主由 Miyomi 标注。')
                .fontSize(13).fontColor('#6B7280').margin({ top: 6 })
              Row({ space: 8 }) {
                Button(`漫画相关 ${this.miyomiEntries.filter((item: MiyomiEntry): boolean => item.manga).length}`)
                  .enabled(!this.miyomiMangaOnly)
                  .onClick(() => { this.miyomiMangaOnly = true; this.miyomiSelection = ''; })
                Button(`其他 ${this.miyomiEntries.filter((item: MiyomiEntry): boolean => !item.manga).length}`)
                  .enabled(this.miyomiMangaOnly)
                  .onClick(() => { this.miyomiMangaOnly = false; this.miyomiSelection = ''; })
              }
              .margin({ top: 10 })
              Row() {
                TextInput({ placeholder: '搜索目录名称或兼容宿主', text: this.miyomiQuery })
                  .layoutWeight(1)
                  .enterKeyType(EnterKeyType.Search)
                  .onSubmit(() => { this.getUIContext().getFocusController().clearFocus(); })
                  .onChange((value: string) => { this.miyomiQuery = value; this.miyomiSelection = ''; })
                if (this.miyomiQuery.length > 0) {
                  Button({ type: ButtonType.Circle }) {
                    SymbolGlyph($r('sys.symbol.xmark')).fontSize(20).fontColor(['#49454F'])
                  }.width(48).height(48).backgroundColor(Color.Transparent)
                    .accessibilityText('清空搜索').onClick(() => { this.miyomiQuery = ''; this.miyomiSelection = ''; })
                }
              }.width('100%').margin({ top: 10, bottom: 10 })
              ForEach(this.miyomiResults(), (entry: MiyomiEntry) => {
                Column() {
                  Text(entry.name).fontSize(15)
                  Text(entry.types.join(' · ') || '未标注类型').fontSize(12).fontColor('#6B7280')
                  if (entry.keiyoushi) {
                    Button('打开已接入的 Keiyoushi 目录').fontSize(12)
                      .enabled(!this.upstreamBusy)
                      .onClick(() => this.loadUpstream())
                  }
                  Button(this.miyomiSelection === entry.slug ? '收起上游资料' : '查看上游资料')
                    .fontSize(12).margin({ top: 6 })
                    .onClick(() => this.miyomiSelection = this.miyomiSelection === entry.slug ? '' : entry.slug)
                  if (this.miyomiSelection === entry.slug) {
                    if (entry.hosts.length > 0) Text(`兼容宿主 ${entry.hosts.join('、')}`).fontSize(12).margin({ top: 6 })
                    if (entry.repoUrl) Text(`仓库 ${entry.repoUrl}`).fontSize(12).margin({ top: 6 })
                    if (entry.sourceUrl && entry.sourceUrl !== entry.repoUrl) Text(`来源 ${entry.sourceUrl}`).fontSize(12).margin({ top: 6 })
                    if (entry.indexUrl) Text(`索引 ${entry.indexUrl}`).fontSize(12).margin({ top: 6 })
                  }
                }
                .width('100%').alignItems(HorizontalAlign.Start).padding(10)
              }, (entry: MiyomiEntry) => JSON.stringify(entry))
              if (!this.upstreamBusy && this.miyomiEntries.length === 0) {
                Text('目录暂无记录').fontSize(13)
              } else if (!this.upstreamBusy && this.miyomiResults().length === 0) {
                Text('没有匹配的目录记录').fontSize(13)
              }
            }
            if (this.directoryView === 'keiyoushi' && this.upstream) {
              Text(`${this.upstream.name} · ${this.upstream.extensions.length} 个扩展 · ${this.upstream.sourceCount} 个来源`)
                .fontSize(15).margin({ top: 10 })
              Text('上游 Android APK 目录，仅供查询。')
                .fontSize(13).fontColor('#6B7280').margin({ top: 6 })
              ForEach(this.availableExtensions(), (row: AvailableExtensionRow) => {
                Column() {
                  if (row.heading.length > 0) {
                    Text(row.heading).fontSize(16).fontWeight(FontWeight.Medium).margin({ top: 8, bottom: 6 })
                  }
                  Text(`${row.entry.name} · ${row.entry.version}`).fontSize(15)
                  Text(row.entry.packageName).fontSize(12).fontColor('#6B7280').margin({ top: 4 })

                }
                .width('100%').alignItems(HorizontalAlign.Start).padding(10)
                .onClick(() => { this.detailsDirectoryId = row.entry.packageName; })
              }, (row: AvailableExtensionRow) => `${row.entry.packageName}:${row.entry.name}:${row.entry.version}:${row.heading}`)
              if (!this.upstreamBusy && this.upstream.extensions.length === 0) {
                Text('目录暂无扩展').fontSize(13).fontColor('#6B7280')
              } else if (!this.upstreamBusy && this.upstreamResults().length === 0) {
                Text('没有匹配的扩展').fontSize(13).fontColor('#6B7280')
              }
              if (this.upstreamResults().length > this.upstreamLimit) {
                Button('显示更多').onClick(() => this.upstreamLimit += 20)
              }
            }
          } else if (this.toolPage === 'manifest') {
            Text('验证鸿蒙扩展 manifest').fontSize(20).fontWeight(FontWeight.Medium)
            Text('选择 mihon-manifest-v1 签名包和发布者 DER 公钥。首次验签时，输入从独立渠道核对的指纹；本机已信任的发布者可留空。')
              .fontSize(14)
              .fontColor('#6B7280')
              .margin({ top: 8, bottom: 18 })

            TextInput({ placeholder: '可选：期望 SHA-256', text: this.expectedSha256 })
              .width('100%')
              .height(44)
              .enabled(!this.manifestBusy)
              .onChange((value: string) => {
                this.expectedSha256 = value;
                this.status = manifestFilePickerRuntime.invalidateVerification();
              })
              .margin({ bottom: 12 })

            Button('选择签名 manifest 文件')
              .width('100%')
              .enabled(!this.manifestBusy && !this.legadoBusy)
              .onClick(() => this.selectManifest())
            Button('选择发布者公钥')
              .width('100%').margin({ top: 8 })
              .enabled(!this.manifestBusy && !this.legadoBusy)
              .onClick(() => this.selectPublisherKey())
            if (this.publisherKeyMessage.length > 0) {
              Text(this.publisherKeyMessage).fontSize(13).margin({ top: 6 })
            }
            TextInput({ placeholder: '发布者公钥 SHA-256 指纹', text: this.publisherFingerprint })
              .width('100%').height(44).margin({ top: 8 })
              .enabled(!this.manifestBusy)
              .onChange((value: string) => {
                this.publisherFingerprint = value;
                this.status = manifestFilePickerRuntime.invalidateVerification();
              })
            Button('验证发布者签名')
              .width('100%').margin({ top: 8 })
              .enabled(!this.manifestBusy && !this.legadoBusy)
              .onClick(() => this.verifyManifest())
            Button('选择扩展产物并校验')
              .width('100%').margin({ top: 8 })
              .enabled(!this.manifestBusy && !this.legadoBusy && (this.status.state === 'SIGNATURE_VERIFIED' ||
                this.status.state === 'ARTIFACT_VERIFIED' || this.status.state === 'ARTIFACT_INVALID'))
              .onClick(() => this.selectArtifact())
            Button('登记或更新已校验来源')
              .width('100%').margin({ top: 8 })
              .enabled(!this.manifestBusy && this.status.state === 'ARTIFACT_VERIFIED')
              .onClick(() => this.importManifest())

            Divider().margin({ top: 20, bottom: 16 })
            Text(`状态：${this.status.state}`).fontSize(16)
            Text(this.status.message)
              .fontSize(14)
              .fontColor(this.status.state === 'HASH_MISMATCH' || this.status.state === 'SIGNATURE_INVALID' ||
                this.status.state === 'ARTIFACT_INVALID' || this.status.state === 'ERROR' ? '#B3261E' : '#6B7280')
              .margin({ top: 8 })
            if (this.status.uri) Text(`URI：${this.status.uri}`).fontSize(12).margin({ top: 12 })
            if (this.status.sha256) Text(`SHA-256：${this.status.sha256}`).fontSize(12).margin({ top: 8 })
            Text('首次登记的来源默认禁用。更新须由原发布者签名、版本更高，并且发布者仍受本机信任。')
              .fontSize(13)
              .fontColor('#8A8A8A')
              .margin({ top: 22 })

            if ((this.status.state === 'SIGNATURE_VERIFIED' || this.status.state === 'ARTIFACT_VERIFIED' ||
              this.status.state === 'ARTIFACT_INVALID' || this.status.state === 'ERROR') &&
              manifestFilePickerRuntime.canRememberPublisher()) {
              Button('在本机记住此发布者').enabled(!this.manifestBusy).margin({ top: 12 })
                .onClick(() => this.changePublisherTrust())
            }
            if (this.trustMessage) Text(this.trustMessage).fontSize(13).margin({ top: 8 })
            if (this.trustedPublishers.length > 0) Text('本机信任的发布者').fontSize(16).margin({ top: 12 })
            ForEach(this.trustedPublishers, (fingerprint: string) => {
              Column() {
                Text(fingerprint).fontSize(12)
                Button('撤销信任').enabled(!this.manifestBusy).margin({ top: 6 })
                  .onClick(() => this.changePublisherTrust(fingerprint))
              }.alignItems(HorizontalAlign.Start).margin({ top: 8 })
            }, (fingerprint: string) => fingerprint)

          } else {
            Text('导入图源规则').fontSize(20).fontWeight(FontWeight.Medium)
            Text('选择图源规则文件（单个或数组）。规则以数据形式保存，运行时只做选择器解析，不执行任何脚本。')
              .fontSize(14)
              .fontColor('#6B7280')
              .margin({ top: 8, bottom: 18 })

            Button(this.legadoBusy ? '正在导入…' : '选择书源 JSON 并导入')
              .width('100%')
              .enabled(!this.legadoBusy && !this.legadoRemoving && !this.legadoExporting && !this.manifestBusy)
              .onClick(() => { this.importLegado(); })

            Text('仅导出无需登录的声明式规则。含请求头、脚本或认证配置的书源会跳过。')
              .fontSize(13)
              .fontColor('#6B7280')
              .margin({ top: 16, bottom: 8 })
            Button(this.legadoExporting ? '正在导出…' : '导出匿名书源 JSON')
              .width('100%')
              .enabled(this.ruleSources.length > 0 && !this.legadoBusy && !this.legadoRemoving && !this.legadoExporting && !this.manifestBusy)
              .onClick(() => { this.exportLegado(); })

            if (this.legadoMessage.length > 0) {
              Text(this.legadoMessage)
                .fontSize(13)
                .fontColor(this.legadoMessage.startsWith('已导入') || this.legadoMessage.startsWith('已移除') ||
                  this.legadoMessage.startsWith('已导出') ? '#15803D' : '#B3261E')
                .width('100%')
                .padding(10)
                .backgroundColor('#FFFFFF')
                .borderRadius(8)
                .margin({ top: 12 })
            }

            Text(`已保存书源 ${this.ruleSources.length} 个`)
              .fontSize(14)
              .fontColor('#6B7280')
              .margin({ top: 20, bottom: 10 })

            ForEach(this.ruleSources, (item: StoredLegadoSource) => {
              Column() {
                Text(item.name).fontSize(15).fontWeight(FontWeight.Medium)
                Text(item.baseUrl).fontSize(12).fontColor('#6B7280').margin({ top: 4 })
                if (item.usesScript) {
                  Text('含脚本规则：脚本部分不会执行，相关阶段可能解析失败')
                    .fontSize(12)
                    .fontColor('#B45309')
                    .margin({ top: 6 })
                }
                Button('移除书源')
                  .fontSize(12)
                  .margin({ top: 8 })
                  .enabled(!this.legadoBusy && !this.legadoRemoving && !this.legadoExporting && !this.manifestBusy)
                  .onClick(() => this.confirmRemoveLegado(item))
              }
              .width('100%')
              .padding(12)
              .backgroundColor('#FFFFFF')
              .borderRadius(10)
              .alignItems(HorizontalAlign.Start)
              .margin({ bottom: 8 })
            }, (item: StoredLegadoSource) => `${item.sourceId}:${item.updatedAt}`)
          }
        }.width('100%').padding(20).alignItems(HorizontalAlign.Start)
      }.width('100%').layoutWeight(1).align(Alignment.Top)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }.width('100%').height('100%').backgroundColor(this.themeBg)
      .visibility(this.detailsDirectoryId ? Visibility.Hidden : Visibility.Visible)
  }

  build() {
    Stack() {
      if (!this.repositoryOnly) this.extensionList()
      if (this.toolPage) this.extensionTools()
      if (this.detailsLocalId || this.detailsDirectoryId) {
        this.extensionDetails(this.currentLocalSources(), this.currentDirectoryExtension())
      }
      if (this.settingsSourceId) {
        this.sourceSettings(this.catalogEntries.find((source: SourceCatalogEntry): boolean => source.sourceId === this.settingsSourceId))
      }
    }
    .width('100%').height('100%')
  }
}
