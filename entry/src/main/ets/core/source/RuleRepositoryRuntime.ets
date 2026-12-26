import http from '@ohos.net.http';
import util from '@ohos.util';
import { ArkDataSourceCatalog } from '../data/MihonDatabase';
import { LegadoComicSource, readAllowedHosts } from '../extension/LegadoRuleContracts';
import { sha256Hex } from '../platform/DocumentFile';
import { InMemoryLegadoRuleStore, LegadoRuleStore, StoredLegadoSource } from './LegadoRuleStore';
import { detectScript } from './LegadoSourceImporter';
import { generateMihonSourceId } from './MihonSourceIdentity';
import { assertRuleFormatSupported, compareRuleVersion, compileKazumiComicToLegado, deriveKazumiSiteSourceId, deriveRepoSourceId,
  kazumiSiteKey, ruleFormatIssue, UnsupportedRuleFormatError, validateKazumiComicRule } from './KazumiRuleCompiler';
import {
  compareRuleLanguage,
  formatRuleLanguageName,
  MAX_REPO_INDEX_BYTES,
  MAX_SINGLE_RULE_BYTES,
  normalizeRepositoryUrl,
  parseRepositoryIndexJson,
  RemoteRuleIndex,
  RemoteRuleMeta,
  RepoRuleDisplayItem,
  resolveRuleContentWarning,
  resolveSafeRepoRuleUrl,
  RuleContentWarning,
  RuleInstallState,
  RuleRepositoryRecord
} from './RuleRepositoryModels';
import { DetectedRuleFormats, InMemoryRuleRepositoryStore, KazumiRuleIdentity, RuleRepositoryStore } from './RuleRepositoryStore';
import { InMemorySourceCatalog, SourceCatalog, SourceCatalogEntry } from './SourceCatalog';
import { HopResponse, httpResponseHeader, HttpResponseError, HttpTransportError, IncompleteHttpTransferError, isHttpRedirect,
  parseHttpUrl, requestHttpHop } from './rules/LegadoHttp';

export type RuleRepoByteFetcher = (url: string, maxBytes: number) => Promise<Uint8Array>;
export type RuleRepoDigestFn = (bytes: Uint8Array) => Promise<string>;
export type RepoStateFilter = 'all' | 'updates' | 'installed' | 'available';

export interface RepoRuleFilterOptions {
  readonly query?: string;
  readonly stateFilter?: RepoStateFilter;
  readonly repoUrl?: string;
  readonly enabledLanguages?: ReadonlyArray<string>;
  readonly enabledContentWarnings?: ReadonlyArray<RuleContentWarning>;
}

export interface RepoRuleSection {
  readonly key: string;
  readonly title: string;
  readonly kind: 'updates' | 'installed' | 'available';
  readonly lang?: string;
  readonly items: RepoRuleDisplayItem[];
}

export interface RepoRuleLanguageCount {
  readonly lang: string;
  readonly label: string;
  readonly count: number;
}

export interface RepoRuleCounts {
  all: number;
  updates: number;
  installed: number;
  available: number;
}

export interface RepoRuleFilterResult {
  readonly items: RepoRuleDisplayItem[];
  readonly sections: RepoRuleSection[];
  readonly availableLanguages: RepoRuleLanguageCount[];
  readonly counts: RepoRuleCounts;
}

export interface RepoRuleUpdateResult {
  readonly updated: number;
  readonly errors: string[];
}

interface RulePayloadIssue {
  readonly metadata: string;
  readonly message: string;
}

function detectedFormatPayloadKey(meta: RemoteRuleMeta): string {
  return JSON.stringify([meta.sha256, meta.schema, meta.baseUrl]);
}

interface KazumiIdentityIndex {
  readonly subscriptions: Map<string, string>;
  readonly sites: Map<string, string | null>;
  readonly reserved: Set<string>;
}

function compareRuleNameIgnoreCase(a: string, b: string): number {
  const lowerA: string = a.toLowerCase();
  const lowerB: string = b.toLowerCase();
  if (lowerA !== lowerB) {
    return lowerA.localeCompare(lowerB);
  }
  return a.localeCompare(b);
}

function repoRuleStateRank(item: RepoRuleDisplayItem): number {
  return item.state === 'update_available' ? 0 : (item.state === 'installed' ? 1 : (item.compatibilityIssue ? 3 : 2));
}

export function sortRepoDisplayItems(items: ReadonlyArray<RepoRuleDisplayItem>): RepoRuleDisplayItem[] {
  return [...items].sort((a: RepoRuleDisplayItem, b: RepoRuleDisplayItem): number => {
    const rankA = repoRuleStateRank(a);
    const rankB = repoRuleStateRank(b);
    if (rankA !== rankB) return rankA - rankB;
    if (rankA >= 2) {
      const langCmp: number = compareRuleLanguage(a.meta.lang || 'all', b.meta.lang || 'all');
      if (langCmp !== 0) return langCmp;
    }
    return compareRuleNameIgnoreCase(a.meta.name, b.meta.name);
  });
}

export function matchesRepoRuleQuery(meta: RemoteRuleMeta, query: string): boolean {
  return [meta.name, meta.id, meta.baseUrl, meta.description ?? '', meta.lang, formatRuleLanguageName(meta.lang)]
    .some((field: string): boolean => field.toLowerCase().includes(query));
}

function repoRuleCandidates(items: ReadonlyArray<RepoRuleDisplayItem>, options: RepoRuleFilterOptions): RepoRuleDisplayItem[] {
  const query = (options.query ?? '').trim().toLowerCase();
  const repoUrl = (options.repoUrl ?? '').trim();
  const warnings = new Set<RuleContentWarning>(options.enabledContentWarnings ?? ['safe', 'mixed']);
  return items.filter((item: RepoRuleDisplayItem): boolean => {
    if (repoUrl && item.repoUrl !== repoUrl) return false;
    const warning = resolveRuleContentWarning(item.meta);
    return warning !== 'nsfw' && warnings.has(warning) && (!query || matchesRepoRuleQuery(item.meta, query));
  });
}

function repoRuleLanguage(item: RepoRuleDisplayItem): string {
  return item.meta.lang.trim().toLowerCase() || 'all';
}

function filterRepoRuleLanguages(items: RepoRuleDisplayItem[], languages?: ReadonlyArray<string>): RepoRuleDisplayItem[] {
  if (!languages || languages.length === 0) return items;
  const allowed = new Set<string>(languages.map((lang: string): string => lang.trim().toLowerCase()));
  return items.filter((item: RepoRuleDisplayItem): boolean => allowed.has(repoRuleLanguage(item)));
}

export function filterAndGroupRepoRules(
  items: ReadonlyArray<RepoRuleDisplayItem>,
  options: RepoRuleFilterOptions
): RepoRuleFilterResult {
  const candidates = repoRuleCandidates(items, options);
  const idsByLanguage = new Map<string, Set<string>>();
  for (const item of candidates) {
    const language = repoRuleLanguage(item);
    const ids = idsByLanguage.get(language) ?? new Set<string>();
    ids.add(item.sourceId);
    idsByLanguage.set(language, ids);
  }
  const availableLanguages: RepoRuleLanguageCount[] = Array.from(idsByLanguage.keys()).sort(compareRuleLanguage)
    .map((language: string): RepoRuleLanguageCount => ({
      lang: language, label: formatRuleLanguageName(language), count: idsByLanguage.get(language)?.size ?? 0
    }));

  const bySource = new Map<string, RepoRuleDisplayItem>();
  for (const item of filterRepoRuleLanguages(candidates, options.enabledLanguages)) {
    const current = bySource.get(item.sourceId);
    if (!current || repoRuleStateRank(item) < repoRuleStateRank(current) ||
      (repoRuleStateRank(item) === repoRuleStateRank(current) && compareRuleVersion(item.meta.versionCode, item.meta.version,
        current.meta.versionCode, current.meta.version) > 0)) {
      bySource.set(item.sourceId, item);
    }
  }

  const stateFilter = options.stateFilter ?? 'all';
  const counts: RepoRuleCounts = { all: bySource.size, updates: 0, installed: 0, available: 0 };
  const filtered: RepoRuleDisplayItem[] = [];
  for (const item of bySource.values()) {
    if (item.state === 'update_available') counts.updates += 1;
    const state = item.state === 'not_installed' ? 'available' : 'installed';
    if (state === 'available') counts.available += 1;
    else counts.installed += 1;
    if (stateFilter === 'all' || stateFilter === state ||
      (stateFilter === 'updates' && item.state === 'update_available')) filtered.push(item);
  }

  const sorted = sortRepoDisplayItems(filtered);
  const updates: RepoRuleDisplayItem[] = [];
  const installed: RepoRuleDisplayItem[] = [];
  const availableByLang: Map<string, RepoRuleDisplayItem[]> = new Map<string, RepoRuleDisplayItem[]>();

  for (const item of sorted) {
    if (item.state === 'update_available') {
      updates.push(item);
    } else if (item.state === 'installed') {
      installed.push(item);
    } else {
      const langCode = repoRuleLanguage(item);
      const bucket: RepoRuleDisplayItem[] | undefined = availableByLang.get(langCode);
      if (bucket) {
        bucket.push(item);
      } else {
        availableByLang.set(langCode, [item]);
      }
    }
  }

  const sections: RepoRuleSection[] = [];
  if (updates.length > 0) {
    sections.push({
      key: 'updates',
      title: `待更新 (${updates.length})`,
      kind: 'updates',
      items: updates
    });
  }
  if (installed.length > 0) {
    sections.push({
      key: 'installed',
      title: `已安装 (${installed.length})`,
      kind: 'installed',
      items: installed
    });
  }
  const orderedLangs: string[] = Array.from(availableByLang.keys()).sort(compareRuleLanguage);
  for (const langCode of orderedLangs) {
    const langItems: RepoRuleDisplayItem[] = availableByLang.get(langCode) ?? [];
    if (langItems.length === 0) continue;
    sections.push({
      key: `available:${langCode}`,
      title: `${formatRuleLanguageName(langCode)} (${langItems.length})`,
      kind: 'available',
      lang: langCode,
      items: langItems
    });
  }

  return { items: sorted, sections, availableLanguages, counts };
}

export interface RuleRepositoryRuntimeOptions {
  readonly store: RuleRepositoryStore;
  readonly getCatalog: () => SourceCatalog;
  readonly getRuleStore: () => LegadoRuleStore;
  readonly onRuleChanged?: (sourceId: string) => void;
  readonly fetcher?: RuleRepoByteFetcher;
  readonly sha256?: RuleRepoDigestFn;
}

const MAX_REPO_REDIRECTS: number = 5;

interface RuleRepoResponse {
  readonly url: string;
  readonly bytes: Uint8Array;
}

interface DownloadedRuleIndex {
  readonly index: RemoteRuleIndex;
  readonly cachedJson: string;
}

async function fetchBoundedResponse(targetUrl: string, maxBytes: number): Promise<RuleRepoResponse> {
  let current: string = parseHttpUrl(targetUrl).href;
  let retryIncomplete = true;
  for (let hops = 0; hops <= MAX_REPO_REDIRECTS; hops++) {
    let response: HopResponse;
    try {
      response = await requestHttpHop(current, {
        method: http.RequestMethod.GET,
        header: { Accept: 'application/json' },
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        usingCache: false,
        maxLimit: maxBytes,
        connectTimeout: 10000,
        readTimeout: 15000
      });
    } catch (error) {
      if (!retryIncomplete || !(error instanceof IncompleteHttpTransferError)) {
        throw error instanceof Error ? error : new Error(String(error));
      }
      retryIncomplete = false;
      hops--;
      await new Promise<void>((resolve: () => void) => { setTimeout(resolve, 250); });
      continue;
    }
    if (isHttpRedirect(response.responseCode)) {
      if (hops === MAX_REPO_REDIRECTS) {
        throw new Error('规则仓库重定向次数过多');
      }
      const location: string = httpResponseHeader(response, 'location');
      if (!location) {
        throw new Error('规则仓库重定向缺少 Location 头');
      }
      const currentParsed = parseHttpUrl(current);
      const nextParsed = parseHttpUrl(location, currentParsed.href);
      if (currentParsed.protocol === 'https:' && nextParsed.protocol !== 'https:') {
        throw new Error('HTTPS 规则仓库不允许重定向到 HTTP 地址');
      }
      current = nextParsed.href;
      continue;
    }
    if (response.responseCode < 200 || response.responseCode >= 300) {
      throw new HttpResponseError(parseHttpUrl(current).origin, response);
    }
    if (response.result instanceof ArrayBuffer) {
      if (response.result.byteLength > maxBytes) {
        throw new Error(`规则文件超过安全大小上限（${Math.floor(maxBytes / 1024)} KB）`);
      }
      return { url: current, bytes: new Uint8Array(response.result) };
    }
    if (typeof response.result === 'string') {
      const encoded: Uint8Array = new util.TextEncoder().encodeInto(response.result);
      if (encoded.byteLength > maxBytes) {
        throw new Error(`规则文件超过安全大小上限（${Math.floor(maxBytes / 1024)} KB）`);
      }
      return { url: current, bytes: encoded };
    }
    throw new Error('规则仓库响应格式不是有效文本数据');
  }
  throw new Error('规则仓库重定向次数过多');
}

async function defaultFetchBoundedBytes(targetUrl: string, maxBytes: number): Promise<Uint8Array> {
  return (await fetchBoundedResponse(targetUrl, maxBytes)).bytes;
}

function canRetryRuleDownload(error: Error): boolean {
  if (error instanceof HttpTransportError) return true;
  if (!(error instanceof HttpResponseError)) return false;
  const status = error.responseCode;
  return (status >= 500 && status < 600) || [404, 408, 410].includes(status);
}

function decodeUtf8Text(bytes: Uint8Array): string {
  return bytes.byteLength === 0 ? '' : util.TextDecoder.create('utf-8').decodeToString(bytes);
}

function compileSingleLegadoRule(raw: Object, fallbackBaseUrl: string): LegadoComicSource {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) {
    throw new Error('单源规则必须是单个 JSON 对象');
  }
  const source: LegadoComicSource = raw as LegadoComicSource;
  const fields: Record<string, Object | undefined> = raw as Record<string, Object | undefined>;
  const url: string = typeof fields['bookSourceUrl'] === 'string' && fields['bookSourceUrl'].trim()
    ? fields['bookSourceUrl'].trim()
    : fallbackBaseUrl;
  const address = parseHttpUrl(url);
  if (detectScript(source)) {
    throw new Error('为安全起见，规则仓库暂不支持包含 JS 脚本的规则');
  }
  const contentFormat = typeof fields['contentFormat'] === 'string' ? fields['contentFormat'].trim() || undefined : undefined;
  const imageFormat = typeof fields['imageFormat'] === 'string' ? fields['imageFormat'].trim() || undefined : undefined;
  assertRuleFormatSupported(address.origin, contentFormat, imageFormat);
  return {
    bookSourceName: (source.bookSourceName ?? '').trim() || address.host,
    bookSourceUrl: url,
    bookSourceGroup: source.bookSourceGroup,
    bookSourceComment: source.bookSourceComment,
    bookSourceType: source.bookSourceType ?? 2,
    searchUrl: source.searchUrl,
    exploreUrl: source.exploreUrl,
    header: source.header,
    ruleSearch: source.ruleSearch,
    ruleExplore: source.ruleExplore,
    ruleBookInfo: source.ruleBookInfo,
    ruleToc: source.ruleToc,
    ruleContent: source.ruleContent,
    allowedHosts: readAllowedHosts(fields['allowedHosts'] ?? undefined),
    contentFormat,
    iconUrl: typeof fields['iconUrl'] === 'string' && fields['iconUrl'].trim() ? fields['iconUrl'].trim() : undefined,
    enabled: true,
    lastUpdateTime: Date.now()
  };
}

function extractCapabilities(compiled: LegadoComicSource): string[] {
  const caps: string[] = [];
  if ((compiled.searchUrl ?? '').trim().length > 0) caps.push('规则搜索');
  if ((compiled.exploreUrl ?? '').trim().length > 0) caps.push('发现分类');
  if (compiled.ruleBookInfo && Object.keys(compiled.ruleBookInfo).length > 0) caps.push('规则详情');
  if (compiled.ruleToc && Object.keys(compiled.ruleToc).length > 0) caps.push('规则目录');
  if (compiled.ruleContent && Object.keys(compiled.ruleContent).length > 0) caps.push('规则图片');
  return caps.length > 0 ? caps : ['规则图源'];
}

export class RuleRepositoryRuntime {
  private store: RuleRepositoryStore = new InMemoryRuleRepositoryStore();
  private getCatalog: () => SourceCatalog = () => new InMemorySourceCatalog();
  private getRuleStore: () => LegadoRuleStore = () => {
    throw new Error('RuleRepositoryRuntime 尚未初始化 ruleStore');
  };
  private onRuleChanged?: (sourceId: string) => void;
  private fetcher: RuleRepoByteFetcher = defaultFetchBoundedBytes;
  private sha256: RuleRepoDigestFn = sha256Hex;
  private ready: Promise<void> = Promise.resolve();
  private repositoryWrites: Promise<void> = Promise.resolve();
  private refreshing: Map<string, Promise<RuleRepositoryRecord>> = new Map();
  private readonly subscriptionTokens = new Map<string, number>();
  private readonly incompatiblePayloads = new Map<string, RulePayloadIssue>();
  private nextSubscriptionToken: number = 0;

  configure(options: RuleRepositoryRuntimeOptions): void {
    this.store = options.store;
    this.getCatalog = options.getCatalog;
    this.getRuleStore = options.getRuleStore;
    this.onRuleChanged = options.onRuleChanged;
    this.fetcher = options.fetcher ?? defaultFetchBoundedBytes;
    this.sha256 = options.sha256 ?? sha256Hex;
    this.refreshing.clear();
    this.subscriptionTokens.clear();
    this.incompatiblePayloads.clear();
  }

  setReadyPromise(promise: Promise<void>): void {
    this.ready = promise;
  }

  async waitUntilReady(): Promise<void> {
    await this.ready;
  }

  async listRepositories(): Promise<RuleRepositoryRecord[]> {
    await this.waitUntilReady();
    return this.store.listRepositories();
  }

  private writeRepository<T>(write: () => Promise<T>): Promise<T> {
    const pending = this.repositoryWrites.then(write);
    this.repositoryWrites = pending.then(() => {}, () => {});
    return pending;
  }

  private async downloadIndex(url: string): Promise<DownloadedRuleIndex> {
    const response: RuleRepoResponse = this.fetcher === defaultFetchBoundedBytes
      ? await fetchBoundedResponse(url, MAX_REPO_INDEX_BYTES)
      : { url, bytes: await this.fetcher(url, MAX_REPO_INDEX_BYTES) };
    const text = decodeUtf8Text(response.bytes);
    const index = parseRepositoryIndexJson(text, response.url);
    return { index, cachedJson: response.url === url ? text : JSON.stringify(index) };
  }

  async addRepository(rawUrl: string): Promise<RuleRepositoryRecord> {
    await this.waitUntilReady();
    const url: string = normalizeRepositoryUrl(rawUrl);
    const existing: RuleRepositoryRecord | undefined = await this.store.getRepository(url);
    if (existing) {
      throw new Error('该规则仓库已订阅');
    }
    const downloaded = await this.downloadIndex(url);
    const record: RuleRepositoryRecord = {
      url,
      name: downloaded.index.repoName,
      enabled: true,
      lastSyncedAt: Date.now(),
      cachedIndexJson: downloaded.cachedJson
    };
    await this.writeRepository(async (): Promise<void> => {
      if (await this.store.getRepository(url)) throw new Error('该规则仓库已订阅');
      await this.store.saveRepository(record);
      await this.syncCatalogIcons(url, downloaded.index);
    });
    return record;
  }

  private async syncCatalogIcons(indexUrl: string, index: RemoteRuleIndex): Promise<void> {
    const catalog: SourceCatalog = this.getCatalog();
    if (!catalog.updateIconUrl) return;
    let storedRules: StoredLegadoSource[];
    try {
      storedRules = await this.getRuleStore().list();
    } catch (_) { return; }
    const byId = new Map<string, StoredLegadoSource>();
    const legacyByRuleId = new Map<string, StoredLegadoSource>();
    for (const rule of storedRules) {
      byId.set(rule.sourceId, rule);
      if (!rule.repoUrl && rule.remoteRuleId) legacyByRuleId.set(rule.remoteRuleId, rule);
    }
    const bindings = this.rulesBySubscription(storedRules);
    for (const meta of index.rules) {
      if (!meta.iconUrl) continue;
      const rule = bindings.get(`${indexUrl}\n${meta.id}`) ?? legacyByRuleId.get(meta.id) ??
        byId.get(deriveRepoSourceId(meta));
      if (!rule || (rule.repoUrl && (rule.repoUrl !== indexUrl || rule.remoteRuleId !== meta.id))) continue;
      try {
        await catalog.updateIconUrl(rule.sourceId, meta.iconUrl);
      } catch (_) {}
    }
  }

  async refreshRepository(rawUrl: string): Promise<RuleRepositoryRecord> {
    await this.waitUntilReady();
    const url: string = normalizeRepositoryUrl(rawUrl);
    const pending = this.refreshing.get(url);
    if (pending) return pending;
    const request: Promise<RuleRepositoryRecord> = this.fetchRepositoryRefresh(url,
      (): boolean => this.refreshing.get(url) === request);
    this.refreshing.set(url, request);
    try {
      return await request;
    } finally {
      if (this.refreshing.get(url) === request) this.refreshing.delete(url);
    }
  }

  private async fetchRepositoryRefresh(url: string, isCurrent: () => boolean): Promise<RuleRepositoryRecord> {
    if (!await this.store.getRepository(url)) {
      throw new Error('未找到对应的规则仓库');
    }
    let downloaded: DownloadedRuleIndex | undefined;
    let lastError: string | undefined;
    try {
      downloaded = await this.downloadIndex(url);
    } catch (error) {
      lastError = error instanceof Error ? error.message : String(error);
    }
    const updated = await this.writeRepository(async (): Promise<RuleRepositoryRecord> => {
      const current = await this.store.getRepository(url);
      if (!current || !isCurrent()) throw new Error('规则仓库订阅已移除或变更');
      const record: RuleRepositoryRecord = {
        url,
        name: downloaded?.index.repoName ?? current.name,
        enabled: current.enabled,
        lastSyncedAt: downloaded ? Date.now() : current.lastSyncedAt,
        lastError,
        cachedIndexJson: downloaded?.cachedJson ?? current.cachedIndexJson
      };
      await this.store.saveRepository(record);
      if (downloaded) await this.syncCatalogIcons(url, downloaded.index);
      return record;
    });
    if (!downloaded) throw new Error(`同步仓库失败：${lastError ?? ''}`);
    return updated;
  }

  async refreshAllEnabled(): Promise<string[]> {
    await this.waitUntilReady();
    const repos: RuleRepositoryRecord[] = await this.store.listRepositories();
    const errors: string[] = [];
    for (const repo of repos) {
      if (!repo.enabled) continue;
      try {
        if (!(await this.store.getRepository(repo.url))?.enabled) continue;
        await this.refreshRepository(repo.url);
      } catch (error) {
        errors.push(`${repo.name}：${error instanceof Error ? error.message : String(error)}`);
      }
    }
    return errors;
  }

  async setRepositoryEnabled(rawUrl: string, enabled: boolean): Promise<void> {
    await this.waitUntilReady();
    const url: string = normalizeRepositoryUrl(rawUrl);
    await this.writeRepository(async (): Promise<void> => {
      const existing = await this.store.getRepository(url);
      if (!existing || existing.enabled === enabled) return;
      await this.store.saveRepository({
        url,
        name: existing.name,
        enabled,
        lastSyncedAt: existing.lastSyncedAt,
        lastError: existing.lastError,
        cachedIndexJson: existing.cachedIndexJson
      });
      this.subscriptionTokens.delete(url);
    });
  }

  async removeRepository(rawUrl: string): Promise<void> {
    await this.waitUntilReady();
    const url = normalizeRepositoryUrl(rawUrl);
    await this.writeRepository(async (): Promise<void> => {
      await this.store.removeRepository(url);
      this.refreshing.delete(url);
      this.subscriptionTokens.delete(url);
      for (const key of this.incompatiblePayloads.keys()) {
        if (key.startsWith(`${url}\n`)) this.incompatiblePayloads.delete(key);
      }
    });
  }

  private rulesBySubscription(rules: StoredLegadoSource[]): Map<string, StoredLegadoSource> {
    const bindings = new Map<string, StoredLegadoSource>();
    for (const rule of rules) {
      if (!rule.repoUrl || !rule.remoteRuleId) continue;
      const key = `${rule.repoUrl}\n${rule.remoteRuleId}`;
      const current = bindings.get(key);
      if (!current || rule.updatedAt > current.updatedAt) bindings.set(key, rule);
    }
    return bindings;
  }

  private legadoRulesByAddress(rules: StoredLegadoSource[]): Map<string, StoredLegadoSource | null> {
    const byAddress = new Map<string, StoredLegadoSource | null>();
    for (const rule of rules) {
      if (rule.schemaType === 'kazumi-comic-v1') continue;
      try {
        const address = normalizeRepositoryUrl(rule.baseUrl);
        byAddress.set(address, byAddress.has(address) ? null : rule);
      } catch (_) {}
    }
    return byAddress;
  }

  private async indexKazumiIdentities(stored: Map<string, StoredLegadoSource>,
    catalog: Map<string, SourceCatalogEntry>): Promise<KazumiIdentityIndex> {
    const subscriptions = new Map<string, string>();
    const sites = new Map<string, string | null>();
    const reserved = new Set<string>();
    for (const key of catalog.keys()) reserved.add(key);
    const aliases = await this.store.listKazumiRuleIdentities();
    for (const rule of stored.values()) {
      reserved.add(rule.sourceId);
      if (rule.schemaType !== 'kazumi-comic-v1' || !rule.remoteRuleId) continue;
      aliases.push({repoUrl: rule.repoUrl ?? '', ruleId: rule.remoteRuleId, sourceId: rule.sourceId,
        lang: catalog.get(rule.sourceId)?.lang ?? 'all', baseUrl: rule.baseUrl});
    }
    for (const alias of aliases) {
      reserved.add(alias.sourceId);
      const active = stored.get(alias.sourceId);
      if (active && active.schemaType !== 'kazumi-comic-v1') continue;
      let site: string;
      try { site = kazumiSiteKey(alias.ruleId, alias.lang, alias.baseUrl); } catch (_) { continue; }
      if (alias.repoUrl) subscriptions.set(`${alias.repoUrl}\n${alias.ruleId}`, alias.sourceId);
      const matching = sites.get(site);
      sites.set(site, matching === undefined || matching === alias.sourceId ? alias.sourceId : null);
    }
    return { subscriptions, sites, reserved };
  }

  private kazumiSourceId(repoUrl: string, meta: RemoteRuleMeta, identities: KazumiIdentityIndex): string {
    const binding = identities.subscriptions.get(`${repoUrl}\n${meta.id}`);
    if (binding !== undefined) return binding;
    const site = kazumiSiteKey(meta.id, meta.lang, meta.baseUrl);
    const known = identities.sites.get(site);
    if (known) return known;
    return deriveKazumiSiteSourceId(site, identities.reserved);
  }

  async listAvailableRules(): Promise<RepoRuleDisplayItem[]> {
    await this.waitUntilReady();
    const repos: RuleRepositoryRecord[] = await this.store.listRepositories();
    const catalogEntries: SourceCatalogEntry[] = await this.getCatalog().list(false);
    const storedRules: StoredLegadoSource[] = await this.getRuleStore().list();

    const catalogById = new Map<string, SourceCatalogEntry>();
    for (const entry of catalogEntries) catalogById.set(entry.sourceId, entry);
    const storedById = new Map<string, StoredLegadoSource>();
    for (const rule of storedRules) storedById.set(rule.sourceId, rule);
    const bindings = this.rulesBySubscription(storedRules);
    const legadoByAddress = this.legadoRulesByAddress(storedRules);
    const kazumi = await this.indexKazumiIdentities(storedById, catalogById);
    const detected = new Map<string, DetectedRuleFormats>();
    for (const record of await this.store.listDetectedRuleFormats()) {
      detected.set(`${record.repoUrl}\n${record.ruleId}`, record);
    }

    const items: RepoRuleDisplayItem[] = [];
    for (const repo of repos) {
      if (!repo.enabled || !repo.cachedIndexJson) continue;
      let index: RemoteRuleIndex;
      try {
        index = parseRepositoryIndexJson(repo.cachedIndexJson, repo.url);
      } catch (_) {
        continue;
      }
      for (const meta of index.rules) {
        if (resolveRuleContentWarning(meta) === 'nsfw') continue;
        const binding = bindings.get(`${repo.url}\n${meta.id}`);
        const candidateId = meta.schema === 'legado-v3' ? deriveRepoSourceId(meta) : this.kazumiSourceId(repo.url, meta, kazumi);
        const stored = binding ?? (meta.schema === 'legado-v3'
          ? legadoByAddress.get(meta.baseUrl) : storedById.get(candidateId));
        const sourceId = stored?.sourceId ?? candidateId;
        const cat = catalogById.get(sourceId);
        let state: RuleInstallState = 'not_installed';
        if (cat && stored) {
          const cmp: number = compareRuleVersion(
            meta.versionCode,
            meta.version,
            stored.versionCode ?? 0,
            stored.version ?? cat.version
          );
          state = cmp > 0 ? 'update_available' : 'installed';
        }
        const compatibilityIssue = state === 'installed' ? undefined :
          this.compatibilityIssue(repo.url, meta, detected.get(`${repo.url}\n${meta.id}`));
        if (state === 'update_available' && compatibilityIssue) state = 'installed';
        items.push({
          repoUrl: repo.url,
          repoName: index.repoName,
          meta,
          state,
          sourceId,
          installedVersion: stored?.version ?? cat?.version,
          installedVersionCode: stored?.versionCode,
          enabled: cat ? cat.enabled : false,
          compatibilityIssue
        });
      }
    }
    return sortRepoDisplayItems(items);
  }

  private compatibilityIssue(repoUrl: string, meta: RemoteRuleMeta, detected?: DetectedRuleFormats): string | undefined {
    const observed = meta.sha256 && detected?.payloadKey === detectedFormatPayloadKey(meta) ? detected.formats : undefined;
    const formats = meta.requiredFormats ?? observed;
    if (formats) {
      const issue = ruleFormatIssue(parseHttpUrl(meta.baseUrl).origin, formats.contentFormat, formats.imageFormat);
      if (issue !== undefined) return issue;
    }
    const cached = this.incompatiblePayloads.get(`${repoUrl}\n${meta.id}`);
    return cached?.metadata === JSON.stringify(meta) ? cached.message : undefined;
  }

  async installListedRule(item: RepoRuleDisplayItem, allowMirror: boolean): Promise<RepoRuleDisplayItem> {
    const meta = item.meta;
    const expectedSourceId = item.state === 'update_available' ? item.sourceId : undefined;
    try {
      return await this.installOrUpdateRule(item.repoUrl, meta, expectedSourceId);
    } catch (error) {
      const failure = error instanceof Error ? error : new Error(String(error));
      if (!allowMirror || !meta.sha256 || !canRetryRuleDownload(failure)) throw failure;
      for (const mirror of await this.listAvailableRules()) {
        const other = mirror.meta;
        if (mirror.repoUrl === item.repoUrl || mirror.sourceId !== item.sourceId ||
          mirror.state !== item.state || mirror.compatibilityIssue || other.ruleUrl === meta.ruleUrl || other.id !== meta.id ||
          (meta.ruleUrl.startsWith('https://') && !other.ruleUrl.startsWith('https://')) ||
          other.schema !== meta.schema || other.baseUrl !== meta.baseUrl || other.lang.toLowerCase() !== meta.lang.toLowerCase() ||
          other.versionCode !== meta.versionCode || other.version !== meta.version || other.sha256 !== meta.sha256 ||
          resolveRuleContentWarning(other) !== resolveRuleContentWarning(meta)) continue;
        try {
          return await this.installOrUpdateRule(mirror.repoUrl, other, expectedSourceId);
        } catch (mirrorError) {
          const mirrorFailure = mirrorError instanceof Error ? mirrorError : new Error(String(mirrorError));
          if (!canRetryRuleDownload(mirrorFailure)) throw mirrorFailure;
        }
      }
      throw failure;
    }
  }

  async updateAllPending(options: RepoRuleFilterOptions = {}): Promise<RepoRuleUpdateResult> {
    const items = await this.listAvailableRules();
    const candidates = filterRepoRuleLanguages(repoRuleCandidates(items, options), options.enabledLanguages);
    const pending = candidates.filter((item: RepoRuleDisplayItem): boolean => item.state === 'update_available')
      .sort((a: RepoRuleDisplayItem, b: RepoRuleDisplayItem): number =>
        compareRuleVersion(b.meta.versionCode, b.meta.version, a.meta.versionCode, a.meta.version));
    const bySource = new Map<string, RepoRuleDisplayItem[]>();
    for (const item of pending) {
      const group = bySource.get(item.sourceId);
      if (!group) {
        bySource.set(item.sourceId, [item]);
      } else if (compareRuleVersion(item.meta.versionCode, item.meta.version,
        group[0].meta.versionCode, group[0].meta.version) === 0) {
        group.push(item);
      }
    }
    let updated: number = 0;
    const errors: string[] = [];
    for (const candidates of bySource.values()) {
      let failure: string | undefined;
      for (const item of candidates) {
        try {
          await this.installOrUpdateRule(item.repoUrl, item.meta, item.sourceId);
          updated += 1;
          failure = undefined;
          break;
        } catch (error) {
          failure = failure ?? `${item.meta.name}：${error instanceof Error ? error.message : String(error)}`;
        }
      }
      if (failure !== undefined) errors.push(failure);
    }
    return { updated, errors };
  }

  async installOrUpdateRule(repoUrl: string, meta: RemoteRuleMeta,
    expectedSourceId?: string): Promise<RepoRuleDisplayItem> {
    await this.waitUntilReady();
    if (resolveRuleContentWarning(meta) === 'nsfw') {
      throw new Error('根据应用内容安全规范，不支持安装限制级规则');
    }
    const safeIndexUrl: string = normalizeRepositoryUrl(repoUrl);
    let token: number = 0;
    const repo = await this.writeRepository(async (): Promise<RuleRepositoryRecord> => {
      const current = await this.store.getRepository(safeIndexUrl);
      if (!current?.enabled) throw new Error('规则仓库已停用或移除');
      this.requireIndexedRule(current, meta);
      const detected = meta.sha256 && !meta.requiredFormats ? (await this.store.listDetectedRuleFormats(safeIndexUrl))
        .find((record: DetectedRuleFormats): boolean => record.ruleId === meta.id) : undefined;
      const issue = this.compatibilityIssue(safeIndexUrl, meta, detected);
      if (issue) throw new Error(issue);
      token = this.subscriptionTokens.get(safeIndexUrl) ?? ++this.nextSubscriptionToken;
      this.subscriptionTokens.set(safeIndexUrl, token);
      return current;
    });
    const safeRuleUrl: string = resolveSafeRepoRuleUrl(meta.ruleUrl, safeIndexUrl);
    const expectedDigest = meta.sha256?.toLowerCase();
    const bytes = await this.fetcher(safeRuleUrl, MAX_SINGLE_RULE_BYTES);
    if (expectedDigest && (await this.sha256(bytes)).toLowerCase() !== expectedDigest) {
      throw new Error('规则校验失败：SHA-256 摘要不匹配');
    }

    let rawJson: Object | null = null;
    try {
      rawJson = JSON.parse(decodeUtf8Text(bytes)) as Object | null;
    } catch (error) {
      throw new Error(`单源规则 JSON 解析失败：${error instanceof Error ? error.message : String(error)}`);
    }
    if (!rawJson || typeof rawJson !== 'object') {
      throw new Error('单源规则文件内容无效');
    }

    let compiled: LegadoComicSource;
    let baseUrl: string = meta.baseUrl;

    try {
      if (meta.schema === 'kazumi-comic-v1') {
        const kazumiRule = validateKazumiComicRule(rawJson);
        if (kazumiRule.id !== meta.id) {
          throw new Error(`规则 id 不匹配（索引声明 ${meta.id}，实际为 ${kazumiRule.id}）`);
        }
        if (kazumiRule.baseURL !== meta.baseUrl || kazumiRule.lang.toLowerCase() !== meta.lang.toLowerCase()) {
          throw new Error('规则文件的站点或语言与仓库索引声明不一致');
        }
        const fields = rawJson as Record<string, Object | undefined>;
        if ((meta.versionCode > 0 && fields['versionCode'] !== undefined && kazumiRule.versionCode !== meta.versionCode) ||
          (meta.version !== '0.0.0' && fields['version'] !== undefined && kazumiRule.version !== meta.version)) {
          throw new Error('规则文件的版本与仓库索引声明不一致');
        }
        compiled = compileKazumiComicToLegado(kazumiRule);
        baseUrl = kazumiRule.baseURL;
      } else {
        compiled = compileSingleLegadoRule(rawJson, meta.baseUrl);
        baseUrl = compiled.bookSourceUrl;
        if (normalizeRepositoryUrl(baseUrl) !== meta.baseUrl) {
          throw new Error('规则文件的站点与仓库索引声明不一致');
        }
      }
      const formats = meta.requiredFormats;
      if (formats && (formats.contentFormat !== compiled.contentFormat || formats.imageFormat !== compiled.imageFormat)) {
        throw new Error('规则文件的解析格式与仓库索引声明不一致');
      }
    } catch (error) {
      const failure = error instanceof Error ? error : new Error(String(error));
      if (expectedDigest) {
        await this.writeRepository(async (): Promise<void> => {
          const current = await this.store.getRepository(safeIndexUrl);
          if (!current?.enabled || this.subscriptionTokens.get(safeIndexUrl) !== token) return;
          if (current.cachedIndexJson !== repo.cachedIndexJson) this.requireIndexedRule(current, meta);
          this.incompatiblePayloads.set(`${safeIndexUrl}\n${meta.id}`, { metadata: JSON.stringify(meta), message: failure.message });
          if (!meta.requiredFormats && failure instanceof UnsupportedRuleFormatError &&
            failure.origin === parseHttpUrl(meta.baseUrl).origin) {
            await this.store.saveDetectedRuleFormats({
              repoUrl: safeIndexUrl,
              ruleId: meta.id,
              payloadKey: detectedFormatPayloadKey(meta),
              formats: failure.formats
            });
          }
        }).catch((): void => {});
      }
      throw failure;
    }

    return this.writeRepository(async (): Promise<RepoRuleDisplayItem> => {
      const current = await this.store.getRepository(safeIndexUrl);
      if (!current?.enabled) throw new Error('规则仓库已停用或移除');
      if (this.subscriptionTokens.get(safeIndexUrl) !== token) throw new Error('规则仓库订阅已变更，请重试');
      if (current.cachedIndexJson !== repo.cachedIndexJson) this.requireIndexedRule(current, meta);
      return this.saveRepositoryRule(safeIndexUrl, meta, compiled, baseUrl, expectedSourceId);
    });
  }

  private requireIndexedRule(repo: RuleRepositoryRecord, selected: RemoteRuleMeta): void {
    const index = parseRepositoryIndexJson(repo.cachedIndexJson ?? '', repo.url);
    const current = index.rules.find((meta: RemoteRuleMeta): boolean => meta.id === selected.id);
    if (!current || JSON.stringify(current) !== JSON.stringify(selected)) {
      throw new Error('规则索引已变更，请刷新列表后重试');
    }
  }

  private async saveRepositoryRule(safeIndexUrl: string, meta: RemoteRuleMeta, compiled: LegadoComicSource,
    baseUrl: string, expectedSourceId?: string): Promise<RepoRuleDisplayItem> {
    const storedRules = this.getRuleStore();
    const records = await storedRules.list();
    const binding = this.rulesBySubscription(records).get(`${safeIndexUrl}\n${meta.id}`);
    const isLegado = meta.schema === 'legado-v3';
    const addressMatch = isLegado && !binding ? this.legadoRulesByAddress(records).get(normalizeRepositoryUrl(baseUrl)) : undefined;
    const catalog: SourceCatalog = this.getCatalog();
    const existingEntries: SourceCatalogEntry[] = await catalog.list(false);
    const catalogById = new Map<string, SourceCatalogEntry>();
    for (const entry of existingEntries) catalogById.set(entry.sourceId, entry);
    const storedById = new Map<string, StoredLegadoSource>();
    for (const rule of records) storedById.set(rule.sourceId, rule);
    let sourceId = binding?.sourceId ?? addressMatch?.sourceId;
    if (sourceId === undefined) {
      if (isLegado) {
        sourceId = generateMihonSourceId(baseUrl, 'legado', 1);
      } else {
        const identities = await this.indexKazumiIdentities(storedById, catalogById);
        sourceId = this.kazumiSourceId(safeIndexUrl, meta, identities);
        const legacyId = deriveRepoSourceId(meta);
        if (!expectedSourceId && !identities.reserved.has(sourceId) && !identities.reserved.has(legacyId) &&
          await this.store.hasLegacyBooksForOrigin?.(legacyId, meta.baseUrl)) sourceId = legacyId;
      }
    }
    const previousEntry = catalogById.get(sourceId);
    const previousRule = storedById.get(sourceId);
    if (isLegado && !binding && !addressMatch && previousRule) {
      throw new Error('同一图源标识已关联到其他地址');
    }
    if (expectedSourceId && (sourceId !== expectedSourceId || !previousEntry || !previousRule)) {
      throw new Error('图源已卸载或变更');
    }
    if (previousRule && (expectedSourceId !== undefined || previousRule.repoUrl !== undefined) &&
      compareRuleVersion(meta.versionCode, meta.version, previousRule.versionCode ?? 0,
        previousRule.version ?? previousEntry?.version ?? '') <= 0) {
      throw new Error('图源当前版本已达到或高于此次更新版本');
    }
    const effectiveEnabled: boolean = previousEntry ? previousEntry.enabled : true;

    const record: StoredLegadoSource = {
      sourceId,
      name: meta.name,
      baseUrl,
      rulesJson: JSON.stringify(compiled),
      usesScript: false,
      updatedAt: Date.now(),
      repoUrl: safeIndexUrl,
      remoteRuleId: meta.id,
      version: meta.version,
      versionCode: meta.versionCode,
      schemaType: meta.schema
    };
    const entry: SourceCatalogEntry = {
      sourceId,
      extensionId: `repo:${safeIndexUrl}`,
      name: meta.name,
      lang: meta.lang || 'all',
      kind: 'legado',
      version: meta.version,
      enabled: effectiveEnabled,
      capabilities: extractCapabilities(compiled),
      iconUrl: meta.iconUrl ?? compiled.iconUrl
    };

    const identity: KazumiRuleIdentity | undefined = isLegado ? undefined :
      {repoUrl: safeIndexUrl, ruleId: meta.id, lang: meta.lang, baseUrl, sourceId};
    if (catalog instanceof ArkDataSourceCatalog) {
      await catalog.installRepoRule(entry, record, identity);
    } else {
      await storedRules.save(record);
      await catalog.register(entry);
      if (identity && this.store instanceof InMemoryRuleRepositoryStore) this.store.rememberKazumiRule(identity);
    }
    this.onRuleChanged?.(sourceId);

    return {
      repoUrl: safeIndexUrl,
      repoName: '',
      meta,
      state: 'installed',
      sourceId,
      installedVersion: meta.version,
      installedVersionCode: meta.versionCode,
      enabled: effectiveEnabled
    };
  }

  async uninstallRule(sourceId: string): Promise<void> {
    await this.waitUntilReady();
    await this.writeRepository((): Promise<void> => this.removeInstalledRule(sourceId));
  }

  private async removeInstalledRule(sourceId: string): Promise<void> {
    const catalog: SourceCatalog = this.getCatalog();
    const rules: LegadoRuleStore = this.getRuleStore();
    if (catalog instanceof ArkDataSourceCatalog) {
      const removed: boolean = await catalog.uninstallRepoRule(sourceId);
      if (!removed) {
        throw new Error('该图源不是可卸载的规则来源');
      }
    } else if (catalog instanceof InMemorySourceCatalog && rules instanceof InMemoryLegadoRuleStore) {
      const removed: boolean = catalog.removeRepoRule(sourceId, (id: string): boolean => rules.removeRecord(id));
      if (!removed) {
        await rules.remove(sourceId);
      }
    } else {
      await rules.remove(sourceId);
    }
    this.onRuleChanged?.(sourceId);
  }
}

export const ruleRepositoryRuntime: RuleRepositoryRuntime = new RuleRepositoryRuntime();
