import url from '@ohos.url';

function parseSafeHttpUrl(address: string, base?: string): url.URL {
  let target: url.URL;
  try {
    target = url.URL.parseURL(address, base);
  } catch (_) {
    throw new Error('不支持的 HTTP 地址或地址包含凭据');
  }
  if ((target.protocol !== 'https:' && target.protocol !== 'http:') || target.username || target.password) {
    throw new Error('不支持的 HTTP 地址或地址包含凭据');
  }
  target.hash = '';
  return target;
}

export type RuleSchemaType = 'kazumi-comic-v1' | 'legado-v3';
export type RuleInstallState = 'not_installed' | 'installed' | 'update_available';
export type RuleContentWarning = 'safe' | 'mixed' | 'nsfw';

export const MAX_REPO_INDEX_BYTES: number = 4 * 1024 * 1024;
export const MAX_SINGLE_RULE_BYTES: number = 512 * 1024;
export const MAX_REPO_RULES: number = 5000;
const RULE_ID_PATTERN: RegExp = /^[a-zA-Z0-9._-]{1,80}$/;
const SHA256_PATTERN: RegExp = /^[a-f0-9]{64}$/i;

export interface RuleRepositoryRecord {
  readonly url: string;
  readonly name: string;
  readonly enabled: boolean;
  readonly lastSyncedAt: number;
  readonly lastError?: string;
  readonly cachedIndexJson?: string;
}

export interface RuleFormatRequirements {
  readonly contentFormat?: string;
  readonly imageFormat?: string;
}

export interface RemoteRuleMeta {
  readonly id: string;
  readonly name: string;
  readonly lang: string;
  readonly baseUrl: string;
  readonly version: string;
  readonly versionCode: number;
  readonly schema: RuleSchemaType;
  readonly ruleUrl: string;
  readonly sha256?: string;
  readonly description?: string;
  readonly iconUrl?: string;
  readonly nsfw?: boolean;
  readonly contentWarning?: RuleContentWarning;
  readonly requiredFormats?: RuleFormatRequirements;
}

export interface RemoteRuleIndex {
  readonly formatVersion: number;
  readonly repoName: string;
  readonly updatedAt: string;
  readonly rules: RemoteRuleMeta[];
}

export interface KazumiExploreCategory {
  readonly name: string;
  readonly url: string;
}

export interface KazumiComicRule {
  readonly schema: 'kazumi-comic-v1';
  readonly id: string;
  readonly name: string;
  readonly version: string;
  readonly versionCode: number;
  readonly lang: string;
  readonly baseURL: string;
  readonly allowedHosts?: string[];
  readonly headers?: Record<string, string>;
  readonly imageFormat?: string;
  readonly contentFormat?: string;
  readonly searchURL?: string;
  readonly searchList?: string;
  readonly searchName?: string;
  readonly searchResult?: string;
  readonly searchCover?: string;
  readonly searchAuthor?: string;
  readonly exploreCategories?: KazumiExploreCategory[];
  readonly exploreList?: string;
  readonly exploreName?: string;
  readonly exploreResult?: string;
  readonly exploreCover?: string;
  readonly detailTitle?: string;
  readonly detailCover?: string;
  readonly detailAuthor?: string;
  readonly detailIntro?: string;
  readonly detailAliases?: string;
  readonly detailStatus?: string;
  readonly detailTags?: string;
  readonly tocUrl?: string;
  readonly chapterList: string;
  readonly chapterName: string;
  readonly chapterUrl: string;
  readonly chapterTime?: string;
  readonly chapterReverse?: boolean;
  readonly contentUrl?: string;
  readonly pageList: string;
  readonly description?: string;
  readonly iconUrl?: string;
}

export interface RepoRuleDisplayItem {
  readonly repoUrl: string;
  readonly repoName: string;
  readonly meta: RemoteRuleMeta;
  readonly state: RuleInstallState;
  readonly sourceId: string;
  readonly installedVersion?: string;
  readonly installedVersionCode?: number;
  readonly enabled: boolean;
  readonly compatibilityIssue?: string;
}

export function resolveSafeRepoRuleUrl(rawRuleUrl: string, indexUrl: string): string {
  const indexParsed = parseSafeHttpUrl(indexUrl);
  const resolved = parseSafeHttpUrl(rawRuleUrl, indexParsed.href);
  if (indexParsed.protocol === 'https:' && resolved.protocol !== 'https:') {
    throw new Error('HTTPS 仓库不允许引用非 HTTPS 的单源规则地址');
  }
  return resolved.href;
}

export function normalizeRepositoryUrl(rawUrl: string): string {
  return parseSafeHttpUrl(rawUrl.trim()).href;
}

function parseRequiredFormat(value: Object | undefined, id: string, field: string): string | undefined {
  if (value === undefined) return undefined;
  if (typeof value !== 'string' || !RULE_ID_PATTERN.test(value)) {
    throw new Error(`规则 ${id} 的 requiredFormats.${field} 无效`);
  }
  return value;
}

function parseRequiredFormats(raw: Object | undefined, id: string): RuleFormatRequirements | undefined {
  if (raw === undefined) return undefined;
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) {
    throw new Error(`规则 ${id} 的 requiredFormats 必须是对象`);
  }
  const fields = raw as Record<string, Object | undefined>;
  return {
    contentFormat: parseRequiredFormat(fields['contentFormat'], id, 'contentFormat'),
    imageFormat: parseRequiredFormat(fields['imageFormat'], id, 'imageFormat')
  };
}

export function parseRepositoryIndexJson(text: string, indexUrl: string): RemoteRuleIndex {
  let raw: Object | null;
  try {
    raw = JSON.parse(text) as Object | null;
  } catch (error) {
    throw new Error(`仓库索引 JSON 解析失败：${error instanceof Error ? error.message : String(error)}`);
  }
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) {
    throw new Error('仓库索引必须是 JSON 对象');
  }
  const obj = raw as Record<string, Object | undefined>;
  if (obj['formatVersion'] !== 1) {
    throw new Error('仓库索引 formatVersion 必须为 1');
  }
  const repoName = typeof obj['repoName'] === 'string' ? obj['repoName'].trim() : '';
  if (!repoName || repoName.length > 120) {
    throw new Error('仓库索引缺少有效的 repoName');
  }
  const updatedAt = typeof obj['updatedAt'] === 'string' ? obj['updatedAt'].trim() : '';
  const rawRules = obj['rules'];
  if (!Array.isArray(rawRules)) {
    throw new Error('仓库索引缺少 rules 数组');
  }
  if (rawRules.length > MAX_REPO_RULES) {
    throw new Error(`仓库规则数量超过上限（最多 ${MAX_REPO_RULES} 条）`);
  }
  const seenIds = new Set<string>();
  const rules: RemoteRuleMeta[] = [];
  for (let i = 0; i < rawRules.length; i++) {
    const item = rawRules[i] as Record<string, Object | undefined> | null;
    if (!item || typeof item !== 'object' || Array.isArray(item)) {
      throw new Error(`规则第 ${i + 1} 项不是对象`);
    }
    const id = typeof item['id'] === 'string' ? item['id'].trim() : '';
    if (!RULE_ID_PATTERN.test(id)) {
      throw new Error(`规则 id 无效：${id || `(第 ${i + 1} 项)`}`);
    }
    if (seenIds.has(id)) {
      throw new Error(`仓库索引中存在重复规则 id：${id}`);
    }
    seenIds.add(id);
    const name = typeof item['name'] === 'string' ? item['name'].trim() : '';
    if (!name) throw new Error(`规则 ${id} 缺少 name`);
    const rawBase = typeof item['baseUrl'] === 'string' ? item['baseUrl'].trim() : '';
    if (!rawBase) throw new Error(`规则 ${id} 缺少 baseUrl`);
    const base = parseSafeHttpUrl(rawBase);
    const rawRuleUrl = typeof item['ruleUrl'] === 'string' ? item['ruleUrl'].trim() : '';
    if (!rawRuleUrl) throw new Error(`规则 ${id} 缺少 ruleUrl`);
    const ruleUrl = resolveSafeRepoRuleUrl(rawRuleUrl, indexUrl);
    const lang = typeof item['lang'] === 'string' && item['lang'].trim() ? item['lang'].trim() : 'all';
    const version = typeof item['version'] === 'string' && item['version'].trim() ? item['version'].trim() : '0.0.0';
    const rawCode = item['versionCode'];
    const versionCode = typeof rawCode === 'number' && Number.isSafeInteger(rawCode) && rawCode >= 0 ? rawCode : 0;
    const rawSchema = typeof item['schema'] === 'string' ? item['schema'].trim() : 'kazumi-comic-v1';
    if (rawSchema !== 'kazumi-comic-v1' && rawSchema !== 'legado-v3') {
      throw new Error(`规则 ${id} 的 schema 不受支持：${rawSchema}`);
    }
    const shaRaw = typeof item['sha256'] === 'string' ? item['sha256'].trim() : '';
    if (shaRaw.length > 0 && !SHA256_PATTERN.test(shaRaw)) {
      throw new Error(`规则 ${id} 的 sha256 格式无效`);
    }
    const rawCw = typeof item['contentWarning'] === 'string' ? item['contentWarning'].trim().toLowerCase() : '';
    const nsfwFlag = item['nsfw'] === true || rawCw === 'nsfw';
    const contentWarning: RuleContentWarning =
      rawCw === 'safe' || rawCw === 'mixed' || rawCw === 'nsfw'
        ? rawCw
        : (nsfwFlag ? 'nsfw' : 'safe');
    let iconUrl: string | undefined = undefined;
    const rawIconUrl = typeof item['iconUrl'] === 'string' ? item['iconUrl'].trim() : '';
    if (rawIconUrl.length > 0) {
      try {
        iconUrl = resolveSafeRepoRuleUrl(rawIconUrl, indexUrl);
      } catch (_) {
        iconUrl = undefined;
      }
    }
    rules.push({
      id,
      name,
      lang,
      baseUrl: rawSchema === 'legado-v3' ? base.href : base.origin,
      version,
      versionCode,
      schema: rawSchema,
      ruleUrl,
      sha256: shaRaw ? shaRaw.toLowerCase() : undefined,
      description: typeof item['description'] === 'string' ? item['description'].trim() : undefined,
      iconUrl,
      nsfw: nsfwFlag,
      contentWarning,
      requiredFormats: parseRequiredFormats(item['requiredFormats'], id)
    });
  }
  return { formatVersion: 1, repoName, updatedAt, rules };
}

export function resolveRuleContentWarning(meta: RemoteRuleMeta): RuleContentWarning {
  if (meta.contentWarning === 'safe' || meta.contentWarning === 'mixed' || meta.contentWarning === 'nsfw') {
    return meta.contentWarning;
  }
  return meta.nsfw ? 'nsfw' : 'safe';
}

export function formatRuleLanguageName(lang: string): string {
  const trimmed: string = (lang || 'all').trim() || 'all';
  switch (trimmed.toLowerCase()) {
    case 'all': return '多语言 (All)';
    case 'zh': return '中文 (zh)';
    case 'zh-hans': return '简体中文 (zh-Hans)';
    case 'zh-hant': return '繁體中文 (zh-Hant)';
    case 'zh-cn': return '简体中文 (zh-CN)';
    case 'zh-tw': return '繁體中文 (zh-TW)';
    case 'zh-hk': return '繁體中文 (zh-HK)';
    case 'en': return 'English (en)';
    case 'ja': return '日本語 (ja)';
    case 'ko': return '한국어 (ko)';
    case 'es': return 'Español (es)';
    case 'es-419': return 'Español LatAm (es-419)';
    case 'pt': return 'Português (pt)';
    case 'pt-br': return 'Português BR (pt-BR)';
    case 'fr': return 'Français (fr)';
    case 'de': return 'Deutsch (de)';
    case 'it': return 'Italiano (it)';
    case 'ru': return 'Русский (ru)';
    case 'id': return 'Indonesia (id)';
    case 'vi': return 'Tiếng Việt (vi)';
    case 'th': return 'ไทย (th)';
    case 'ar': return 'العربية (ar)';
    case 'tr': return 'Türkçe (tr)';
    case 'pl': return 'Polski (pl)';
    case 'uk': return 'Українська (uk)';
    case 'other': return '其他 (other)';
    default: return trimmed;
  }
}

export function compareRuleLanguage(a: string, b: string): number {
  const normA: string = (a || 'all').trim() || 'all';
  const normB: string = (b || 'all').trim() || 'all';
  if (normA === normB) return 0;
  if (normA === 'all') return -1;
  if (normB === 'all') return 1;
  if (normA === 'other') return 1;
  if (normB === 'other') return -1;
  return formatRuleLanguageName(normA).localeCompare(formatRuleLanguageName(normB), 'en');
}
