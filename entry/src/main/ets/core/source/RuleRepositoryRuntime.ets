import http from '@ohos.net.http';
import util from '@ohos.util';
import { ArkDataSourceCatalog } from '../data/MihonDatabase';
import { LegadoComicSource } from '../extension/LegadoRuleContracts';
import { sha256Hex } from '../platform/DocumentFile';
import { InMemoryLegadoRuleStore, LegadoRuleStore, StoredLegadoSource } from './LegadoRuleStore';
import { detectScript } from './LegadoSourceImporter';
import { generateMihonSourceId } from './MihonSourceIdentity';
import { compareRuleVersion, compileKazumiComicToLegado, deriveRepoSourceId, validateKazumiComicRule } from './KazumiRuleCompiler';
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
import { InMemoryRuleRepositoryStore, RuleRepositoryStore } from './RuleRepositoryStore';
import { InMemorySourceCatalog, SourceCatalog, SourceCatalogEntry } from './SourceCatalog';
import { HopResponse, httpResponseHeader, isHttpRedirect, parseHttpUrl, requestHttpHop } from './rules/LegadoHttp';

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

export interface RepoRuleFilterResult {
  readonly items: RepoRuleDisplayItem[];
  readonly sections: RepoRuleSection[];
  readonly availableLanguages: RepoRuleLanguageCount[];
}

function compareRuleNameIgnoreCase(a: string, b: string): number {
  const lowerA: string = a.toLowerCase();
  const lowerB: string = b.toLowerCase();
  if (lowerA !== lowerB) {
    return lowerA.localeCompare(lowerB);
  }
  return a.localeCompare(b);
}

export function sortRepoDisplayItems(items: ReadonlyArray<RepoRuleDisplayItem>): RepoRuleDisplayItem[] {
  return [...items].sort((a: RepoRuleDisplayItem, b: RepoRuleDisplayItem): number => {
    const rankA: number = a.state === 'update_available' ? 0 : (a.state === 'installed' ? 1 : 2);
    const rankB: number = b.state === 'update_available' ? 0 : (b.state === 'installed' ? 1 : 2);
    if (rankA !== rankB) return rankA - rankB;
    if (rankA === 2) {
      const langCmp: number = compareRuleLanguage(a.meta.lang || 'all', b.meta.lang || 'all');
      if (langCmp !== 0) return langCmp;
    }
    return compareRuleNameIgnoreCase(a.meta.name, b.meta.name);
  });
}

export function filterAndGroupRepoRules(
  items: ReadonlyArray<RepoRuleDisplayItem>,
  options: RepoRuleFilterOptions
): RepoRuleFilterResult {
  const query: string = (options.query ?? '').trim().toLowerCase();
  const stateFilter: RepoStateFilter = options.stateFilter ?? 'all';
  const repoUrl: string = (options.repoUrl ?? '').trim();
  const allowedWarnings: Set<RuleContentWarning> = new Set<RuleContentWarning>(
    options.enabledContentWarnings !== undefined
      ? options.enabledContentWarnings
      : ['safe', 'mixed', 'nsfw']
  );

  const langCounts: Map<string, number> = new Map<string, number>();
  for (const item of items) {
    if (repoUrl && item.repoUrl !== repoUrl) continue;
    const warning: RuleContentWarning = resolveRuleContentWarning(item.meta);
    if (!allowedWarnings.has(warning)) continue;
    if (query) {
      const matchesName: boolean = item.meta.name.toLowerCase().includes(query);
      const matchesId: boolean = item.meta.id.toLowerCase().includes(query);
      const matchesBase: boolean = item.meta.baseUrl.toLowerCase().includes(query);
      const matchesDesc: boolean = (item.meta.description ?? '').toLowerCase().includes(query);
      if (!matchesName && !matchesId && !matchesBase && !matchesDesc) continue;
    }
    const langCode: string = (item.meta.lang || 'all').trim() || 'all';
    langCounts.set(langCode, (langCounts.get(langCode) ?? 0) + 1);
  }

  const availableLanguages: RepoRuleLanguageCount[] = Array.from(langCounts.entries())
    .sort((a: [string, number], b: [string, number]): number => compareRuleLanguage(a[0], b[0]))
    .map((entry: [string, number]): RepoRuleLanguageCount => ({
      lang: entry[0],
      label: formatRuleLanguageName(entry[0]),
      count: entry[1]
    }));

  const hasLangFilter: boolean = Boolean(options.enabledLanguages && options.enabledLanguages.length > 0);
  const allowedLangs: Set<string> = new Set<string>(
    (options.enabledLanguages ?? []).map((lang: string): string => lang.trim().toLowerCase())
  );

  const filtered: RepoRuleDisplayItem[] = [];
  for (const item of items) {
    if (repoUrl && item.repoUrl !== repoUrl) continue;
    if (stateFilter === 'updates' && item.state !== 'update_available') continue;
    if (stateFilter === 'installed' && item.state === 'not_installed') continue;
    if (stateFilter === 'available' && item.state !== 'not_installed') continue;
    const warning: RuleContentWarning = resolveRuleContentWarning(item.meta);
    if (!allowedWarnings.has(warning)) continue;
    const itemLang: string = ((item.meta.lang || 'all').trim() || 'all').toLowerCase();
    if (hasLangFilter && !allowedLangs.has(itemLang)) continue;
    if (query) {
      const matchesName: boolean = item.meta.name.toLowerCase().includes(query);
      const matchesId: boolean = item.meta.id.toLowerCase().includes(query);
      const matchesBase: boolean = item.meta.baseUrl.toLowerCase().includes(query);
      const matchesDesc: boolean = (item.meta.description ?? '').toLowerCase().includes(query);
      if (!matchesName && !matchesId && !matchesBase && !matchesDesc) continue;
    }
    filtered.push(item);
  }

  const sorted: RepoRuleDisplayItem[] = sortRepoDisplayItems(filtered);
  const updates: RepoRuleDisplayItem[] = [];
  const installed: RepoRuleDisplayItem[] = [];
  const availableByLang: Map<string, RepoRuleDisplayItem[]> = new Map<string, RepoRuleDisplayItem[]>();

  for (const item of sorted) {
    if (item.state === 'update_available') {
      updates.push(item);
    } else if (item.state === 'installed') {
      installed.push(item);
    } else {
      const langCode: string = (item.meta.lang || 'all').trim() || 'all';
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
      title: `可更新 (${updates.length})`,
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

  return { items: sorted, sections, availableLanguages };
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
const TWFUN_RAW: string = 'https://raw.githubusercontent.com/Twfun/mihon-for-harmonyos-extebd/main/';
const TWFUN_CDN: string = 'https://cdn.jsdelivr.net/gh/Twfun/mihon-for-harmonyos-extebd@main/';
let cdnUntil: number = 0;

class RepoNetworkError extends Error {}

async function fetchBoundedBytes(targetUrl: string, maxBytes: number, quickConnect: boolean = false): Promise<Uint8Array> {
  let current: string = parseHttpUrl(targetUrl).href;
  for (let hops = 0; hops <= MAX_REPO_REDIRECTS; hops++) {
    let response: HopResponse;
    try {
      response = await requestHttpHop(current, {
        method: http.RequestMethod.GET,
        header: { Accept: 'application/json' },
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        usingCache: false,
        maxLimit: maxBytes,
        connectTimeout: quickConnect ? 4000 : 10000,
        readTimeout: quickConnect ? 6000 : 15000
      });
    } catch (error) {
      throw new RepoNetworkError(error instanceof Error ? error.message : String(error));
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
      const message = `请求规则仓库失败：HTTP ${response.responseCode}`;
      if ([403, 408, 429, 451].includes(response.responseCode) || response.responseCode >= 500) {
        throw new RepoNetworkError(message);
      }
      throw new Error(message);
    }
    if (response.result instanceof ArrayBuffer) {
      if (response.result.byteLength > maxBytes) {
        throw new Error(`规则文件超过安全大小上限（${Math.floor(maxBytes / 1024)} KB）`);
      }
      return new Uint8Array(response.result);
    }
    if (typeof response.result === 'string') {
      const encoded: Uint8Array = new util.TextEncoder().encodeInto(response.result);
      if (encoded.byteLength > maxBytes) {
        throw new Error(`规则文件超过安全大小上限（${Math.floor(maxBytes / 1024)} KB）`);
      }
      return encoded;
    }
    throw new Error('规则仓库响应格式不是有效文本数据');
  }
  throw new Error('规则仓库重定向次数过多');
}

async function defaultFetchBoundedBytes(targetUrl: string, maxBytes: number,
  allowRuleMirror: boolean = false): Promise<Uint8Array> {
  const path = targetUrl.startsWith(TWFUN_RAW) ? targetUrl.substring(TWFUN_RAW.length) : '';
  const index = /^index(?:\.min)?\.json$/.test(path);
  const rule = allowRuleMirror && /^rules\/[a-zA-Z0-9._-]+\.json$/.test(path);
  if (!index && !rule) return fetchBoundedBytes(targetUrl, maxBytes);
  const preferCdn = rule && Date.now() < cdnUntil;
  try {
    const bytes = await fetchBoundedBytes(preferCdn ? TWFUN_CDN + path : targetUrl, maxBytes, !preferCdn);
    if (index) cdnUntil = 0;
    return bytes;
  } catch (error) {
    if (!preferCdn && !(error instanceof RepoNetworkError)) {
      throw (error instanceof Error ? error : new Error(String(error)));
    }
    const bytes = await fetchBoundedBytes(preferCdn ? targetUrl : TWFUN_CDN + path, maxBytes);
    cdnUntil = preferCdn ? 0 : Date.now() + 5 * 60 * 1000;
    return bytes;
  }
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
  parseHttpUrl(url);
  if (detectScript(source)) {
    throw new Error('为安全起见，规则仓库暂不支持包含 JS 脚本的规则');
  }
  return {
    bookSourceName: (source.bookSourceName ?? '').trim() || parseHttpUrl(url).host,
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

  configure(options: RuleRepositoryRuntimeOptions): void {
    this.store = options.store;
    this.getCatalog = options.getCatalog;
    this.getRuleStore = options.getRuleStore;
    this.onRuleChanged = options.onRuleChanged;
    this.fetcher = options.fetcher ?? defaultFetchBoundedBytes;
    this.sha256 = options.sha256 ?? sha256Hex;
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

  async addRepository(rawUrl: string): Promise<RuleRepositoryRecord> {
    await this.waitUntilReady();
    const url: string = normalizeRepositoryUrl(rawUrl);
    const existing: RuleRepositoryRecord | undefined = await this.store.getRepository(url);
    if (existing) {
      throw new Error('该规则仓库已订阅');
    }
    const bytes: Uint8Array = await this.fetcher(url, MAX_REPO_INDEX_BYTES);
    const jsonText: string = decodeUtf8Text(bytes);
    const parsed: RemoteRuleIndex = parseRepositoryIndexJson(jsonText, url);
    const record: RuleRepositoryRecord = {
      url,
      name: parsed.repoName,
      enabled: true,
      lastSyncedAt: Date.now(),
      cachedIndexJson: jsonText
    };
    await this.store.saveRepository(record);
    await this.syncCatalogIcons(url, parsed);
    return record;
  }

  private async syncCatalogIcons(indexUrl: string, index: RemoteRuleIndex): Promise<void> {
    const catalog: SourceCatalog = this.getCatalog();
    if (!catalog.updateIconUrl) return;
    const storedByRuleId = new Map<string, string>();
    try {
      const storedRules: StoredLegadoSource[] = await this.getRuleStore().list();
      for (const rule of storedRules) {
        if (rule.remoteRuleId && (!rule.repoUrl || rule.repoUrl === indexUrl)) {
          storedByRuleId.set(rule.remoteRuleId, rule.sourceId);
        }
      }
    } catch (_) {}
    for (const meta of index.rules) {
      if (!meta.iconUrl) continue;
      const sourceId: string = storedByRuleId.get(meta.id) ?? deriveRepoSourceId(meta);
      try {
        await catalog.updateIconUrl(sourceId, meta.iconUrl);
      } catch (_) {}
    }
  }

  async refreshRepository(rawUrl: string): Promise<RuleRepositoryRecord> {
    await this.waitUntilReady();
    const url: string = normalizeRepositoryUrl(rawUrl);
    const existing: RuleRepositoryRecord | undefined = await this.store.getRepository(url);
    if (!existing) {
      throw new Error('未找到对应的规则仓库');
    }
    try {
      const bytes: Uint8Array = await this.fetcher(url, MAX_REPO_INDEX_BYTES);
      const jsonText: string = decodeUtf8Text(bytes);
      const parsed: RemoteRuleIndex = parseRepositoryIndexJson(jsonText, url);
      const updated: RuleRepositoryRecord = {
        url,
        name: parsed.repoName,
        enabled: existing.enabled,
        lastSyncedAt: Date.now(),
        cachedIndexJson: jsonText
      };
      await this.store.saveRepository(updated);
      await this.syncCatalogIcons(url, parsed);
      return updated;
    } catch (error) {
      const message: string = error instanceof Error ? error.message : String(error);
      await this.store.saveRepository({
        url: existing.url,
        name: existing.name,
        enabled: existing.enabled,
        lastSyncedAt: existing.lastSyncedAt,
        lastError: message,
        cachedIndexJson: existing.cachedIndexJson
      });
      throw new Error(`同步仓库失败：${message}`);
    }
  }

  async refreshAllEnabled(): Promise<string[]> {
    await this.waitUntilReady();
    const repos: RuleRepositoryRecord[] = await this.store.listRepositories();
    const errors: string[] = [];
    for (const repo of repos) {
      if (!repo.enabled) continue;
      try {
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
    const existing: RuleRepositoryRecord | undefined = await this.store.getRepository(url);
    if (!existing) return;
    await this.store.saveRepository({
      url: existing.url,
      name: existing.name,
      enabled,
      lastSyncedAt: existing.lastSyncedAt,
      lastError: existing.lastError,
      cachedIndexJson: existing.cachedIndexJson
    });
  }

  async removeRepository(rawUrl: string): Promise<void> {
    await this.waitUntilReady();
    await this.store.removeRepository(normalizeRepositoryUrl(rawUrl));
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
        const sourceId: string = deriveRepoSourceId(meta);
        const cat: SourceCatalogEntry | undefined = catalogById.get(sourceId);
        const stored: StoredLegadoSource | undefined = storedById.get(sourceId);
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
        items.push({
          repoUrl: repo.url,
          repoName: index.repoName,
          meta,
          state,
          sourceId,
          installedVersion: stored?.version ?? cat?.version,
          installedVersionCode: stored?.versionCode,
          enabled: cat ? cat.enabled : false
        });
      }
    }
    return sortRepoDisplayItems(items);
  }

  async updateAllPending(): Promise<number> {
    const items: RepoRuleDisplayItem[] = await this.listAvailableRules();
    const pending: RepoRuleDisplayItem[] = items.filter(
      (item: RepoRuleDisplayItem): boolean => item.state === 'update_available'
    );
    let updated: number = 0;
    let firstError: Error | null = null;
    for (const item of pending) {
      try {
        await this.installOrUpdateRule(item.repoUrl, item.meta);
        updated += 1;
      } catch (error) {
        if (!firstError) {
          firstError = error instanceof Error ? error : new Error(String(error));
        }
      }
    }
    if (firstError && updated === 0) {
      throw firstError;
    }
    return updated;
  }

  async installOrUpdateRule(repoUrl: string, meta: RemoteRuleMeta): Promise<RepoRuleDisplayItem> {
    await this.waitUntilReady();
    const safeIndexUrl: string = normalizeRepositoryUrl(repoUrl);
    const safeRuleUrl: string = resolveSafeRepoRuleUrl(meta.ruleUrl, safeIndexUrl);
    const bytes: Uint8Array = this.fetcher === defaultFetchBoundedBytes
      ? await defaultFetchBoundedBytes(safeRuleUrl, MAX_SINGLE_RULE_BYTES, !!meta.sha256)
      : await this.fetcher(safeRuleUrl, MAX_SINGLE_RULE_BYTES);

    if (meta.sha256) {
      const actualDigest: string = (await this.sha256(bytes)).toLowerCase();
      if (actualDigest !== meta.sha256.toLowerCase()) {
        throw new Error('规则校验失败：SHA-256 摘要不匹配');
      }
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
    let sourceId: string = deriveRepoSourceId(meta);
    let baseUrl: string = meta.baseUrl;

    if (meta.schema === 'kazumi-comic-v1') {
      const kazumiRule = validateKazumiComicRule(rawJson);
      if (kazumiRule.id !== meta.id) {
        throw new Error(`规则 id 不匹配（索引声明 ${meta.id}，实际为 ${kazumiRule.id}）`);
      }
      compiled = compileKazumiComicToLegado(kazumiRule);
      baseUrl = kazumiRule.baseURL;
      sourceId = generateMihonSourceId(`repo-rule:${kazumiRule.id}`, kazumiRule.lang || 'all', 1);
    } else if (meta.schema === 'legado-v3') {
      compiled = compileSingleLegadoRule(rawJson, meta.baseUrl);
      baseUrl = compiled.bookSourceUrl;
      sourceId = generateMihonSourceId(baseUrl, 'legado', 1);
    } else {
      throw new Error(`不支持的规则协议版本：${meta.schema}`);
    }

    const catalog: SourceCatalog = this.getCatalog();
    const existingEntries: SourceCatalogEntry[] = await catalog.list(false);
    const previousEntry: SourceCatalogEntry | undefined = existingEntries.find(
      (item: SourceCatalogEntry): boolean => item.sourceId === sourceId
    );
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

    if (catalog instanceof ArkDataSourceCatalog) {
      await catalog.installRepoRule(entry, record);
    } else {
      await this.getRuleStore().save(record);
      await catalog.register(entry);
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
