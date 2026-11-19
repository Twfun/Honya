import { LegadoComicSource } from '../extension/LegadoRuleContracts';
import { generateMihonSourceId } from './MihonSourceIdentity';
import { parseHttpUrl } from './rules/LegadoHttp';
import { KazumiComicRule, KazumiExploreCategory, RemoteRuleMeta } from './RuleRepositoryModels';

const SCRIPT_PATTERN: RegExp = /@js:|<js>|@jsLib:/i;
const RULE_ID_PATTERN: RegExp = /^[a-zA-Z0-9._-]{1,80}$/;
const ALLOWED_HOST_PATTERN: RegExp = /^(?:\*\.)?[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+$/;
const MAX_ALLOWED_HOSTS: number = 12;

function validateAllowedHost(rawHost: string): string {
  const host: string = rawHost.trim().toLowerCase();
  if (!ALLOWED_HOST_PATTERN.test(host) || host === 'localhost' || host.endsWith('.local')) {
    throw new Error(`图源规则 allowedHosts 包含无效域名：${rawHost}`);
  }
  const withoutWildcard: string = host.startsWith('*.') ? host.substring(2) : host;
  if (/^\d+(?:\.\d+){3}$/.test(withoutWildcard)) {
    throw new Error(`图源规则 allowedHosts 不支持 IP 地址：${rawHost}`);
  }
  return host;
}

function assertSafeRuleText(value: string, field: string): void {
  if (SCRIPT_PATTERN.test(value)) {
    throw new Error(`规则包含脚本代码（${field}），出于安全边界不支持安装`);
  }
}

function splitRulePreservingQuotes(expr: string, delimiter: string): string[] {
  const parts: string[] = [];
  let start: number = 0;
  let quote: string = '';
  for (let i = 0; i < expr.length; i++) {
    const ch: string = expr[i];
    if (quote.length > 0) {
      if (ch === quote) quote = '';
    } else if (ch === '\'' || ch === '"') {
      quote = ch;
    } else if (expr.startsWith(delimiter, i)) {
      parts.push(expr.substring(start, i));
      start = i + delimiter.length;
      i = start - 1;
    }
  }
  parts.push(expr.substring(start));
  return parts;
}

export function normalizeKazumiUrlTemplate(template: string): string {
  assertSafeRuleText(template, 'url');
  return template.replace(/@keyword\b/g, '{{key}}').replace(/@page\b/g, '{{page}}');
}

function prefixXPathSegment(segment: string): string {
  const trimmed: string = segment.trim();
  if (trimmed.length === 0) return '';
  if (/^(?:@xpath:|@css:|@json:|\$)/i.test(trimmed)) return trimmed;
  if (trimmed.startsWith('//') || trimmed.startsWith('.//') || trimmed.startsWith('./') || trimmed === '.') {
    return `@xpath:${trimmed}`;
  }
  return trimmed;
}

export function normalizeKazumiRuleExpr(expr: string | undefined): string {
  if (!expr) return '';
  const trimmed: string = expr.trim();
  if (trimmed.length === 0) return '';
  assertSafeRuleText(trimmed, 'rule');
  if (trimmed.startsWith('@tmpl:')) return trimmed;
  const alts: string[] = splitRulePreservingQuotes(trimmed, '||');
  const normalizedAlts: string[] = [];
  for (const alt of alts) {
    const joins: string[] = splitRulePreservingQuotes(alt, '&&');
    const normalizedJoins: string[] = [];
    for (const join of joins) {
      const val = prefixXPathSegment(join);
      if (val.length > 0) normalizedJoins.push(val);
    }
    if (normalizedJoins.length > 0) normalizedAlts.push(normalizedJoins.join('&&'));
  }
  return normalizedAlts.join('||');
}

function readRequiredString(obj: Record<string, Object | undefined>, key: string): string {
  const value = obj[key];
  if (typeof value !== 'string' || !value.trim()) {
    throw new Error(`图源规则缺少必填字段 ${key}`);
  }
  assertSafeRuleText(value, key);
  return value.trim();
}

function readOptionalString(obj: Record<string, Object | undefined>, key: string): string | undefined {
  const value = obj[key];
  if (typeof value !== 'string') return undefined;
  const trimmed = value.trim();
  if (!trimmed) return undefined;
  assertSafeRuleText(trimmed, key);
  return trimmed;
}

export function validateKazumiComicRule(raw: Object): KazumiComicRule {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) {
    throw new Error('单源规则必须是 JSON 对象');
  }
  const obj = raw as Record<string, Object | undefined>;
  const id = readRequiredString(obj, 'id');
  if (!RULE_ID_PATTERN.test(id)) {
    throw new Error(`图源规则 id 格式无效：${id}`);
  }
  const name = readRequiredString(obj, 'name');
  const rawBaseUrl = readRequiredString(obj, 'baseURL');
  const baseURL = parseHttpUrl(rawBaseUrl).origin;
  const version = readOptionalString(obj, 'version') ?? '0.0.0';
  const rawCode = obj['versionCode'];
  const versionCode = typeof rawCode === 'number' && Number.isSafeInteger(rawCode) && rawCode >= 0 ? rawCode : 0;
  const lang = readOptionalString(obj, 'lang') ?? 'all';

  let headers: Record<string, string> | undefined = undefined;
  const rawHeaders = obj['headers'];
  if (rawHeaders !== undefined) {
    if (!rawHeaders || typeof rawHeaders !== 'object' || Array.isArray(rawHeaders)) {
      throw new Error('图源规则 headers 必须是对象');
    }
    const hdrObj = rawHeaders as Record<string, Object | undefined>;
    const cleanHeaders: Record<string, string> = {};
    for (const k of Object.keys(hdrObj)) {
      const v = hdrObj[k];
      if (typeof v === 'string') {
        assertSafeRuleText(v, `headers.${k}`);
        cleanHeaders[k] = v;
      }
    }
    if (Object.keys(cleanHeaders).length > 0) headers = cleanHeaders;
  }

  let exploreCategories: KazumiExploreCategory[] | undefined = undefined;
  const rawCategories = obj['exploreCategories'];
  if (Array.isArray(rawCategories)) {
    const rawCatList: Array<Object | undefined> = rawCategories as Array<Object | undefined>;
    const items: KazumiExploreCategory[] = [];
    for (const cat of rawCatList) {
      if (!cat || typeof cat !== 'object' || Array.isArray(cat)) continue;
      const catRec = cat as Record<string, Object | undefined>;
      const catName = typeof catRec['name'] === 'string' ? catRec['name'].trim() : '';
      const catUrl = typeof catRec['url'] === 'string' ? catRec['url'].trim() : '';
      if (catName && catUrl) {
        assertSafeRuleText(catUrl, `exploreCategories.${catName}`);
        items.push({ name: catName, url: catUrl });
      }
    }
    if (items.length > 0) exploreCategories = items;
  }

  let allowedHosts: string[] | undefined = undefined;
  const rawAllowedHosts = obj['allowedHosts'];
  if (rawAllowedHosts !== undefined) {
    if (!Array.isArray(rawAllowedHosts)) {
      throw new Error('图源规则 allowedHosts 必须是字符串数组');
    }
    const cleanHosts: string[] = [];
    for (const entry of rawAllowedHosts as Object[]) {
      if (typeof entry !== 'string' || !entry.trim()) continue;
      cleanHosts.push(validateAllowedHost(entry));
      if (cleanHosts.length > MAX_ALLOWED_HOSTS) {
        throw new Error(`图源规则 allowedHosts 最多支持 ${MAX_ALLOWED_HOSTS} 个域名`);
      }
    }
    if (cleanHosts.length > 0) allowedHosts = cleanHosts;
  }

  const imageFormat = readOptionalString(obj, 'imageFormat');
  if (imageFormat !== undefined && imageFormat !== 'manwa-public') {
    throw new Error(`不支持的 imageFormat：${imageFormat}`);
  }
  const contentFormat = readOptionalString(obj, 'contentFormat');
  if (contentFormat !== undefined && contentFormat !== 'mangatoon-public' && contentFormat !== 'zaimanhua-public' && contentFormat !== 'iqiyi-public' && contentFormat !== 'cubari-public-link' && contentFormat !== 'junmeitu-public' && contentFormat !== 'pandachaika-public' && contentFormat !== 'doujiva-public' && contentFormat !== 'naisho-public' && contentFormat !== 'toonlook-public' && contentFormat !== 'ahri-gallery-public' && contentFormat !== 'doudoudoujin-public' && contentFormat !== 'roku-public' && contentFormat !== 'hentainame-public' && contentFormat !== 'historyofhyrule-public' &&
    contentFormat !== 'kusowanka-public' && contentFormat !== 'twicomi-authors' && contentFormat !== 'dm5-public' && contentFormat !== 'kanman-public' &&
    contentFormat !== 'goda-public' && contentFormat !== 'mh160-public' && contentFormat !== 'manben-public' && contentFormat !== 'manhuawu-public' && contentFormat !== 'sin92-public' && contentFormat !== 'sin90-public' && contentFormat !== 'mangabz-public' && contentFormat !== 'favcomic-public' && contentFormat !== 'rumanhua-clone-public' && contentFormat !== 'boylove-public' && contentFormat !== 'roumanwu-public' && contentFormat !== 'hanman18-public' && contentFormat !== 'jcomic-public' && contentFormat !== 'mangaball-public' && contentFormat !== 'relamanhua-public' && contentFormat !== 'comicfury-public' && contentFormat !== 'dbm-cn-public' && contentFormat !== 'toptoon-public' && contentFormat !== 'hanabi-public' && contentFormat !== 'comicabc-public' &&
    contentFormat !== 'terra-historicus-public' && contentFormat !== 'utifa-public' && contentFormat !== 'mangadot-public' &&
    contentFormat !== 'hentaienvy-public' && contentFormat !== 'hentaizap-public' && contentFormat !== 'globalcomix-public' &&
    contentFormat !== 'comick-public' && contentFormat !== 'ccc-public' &&
    contentFormat !== 'hipmh-v2' && contentFormat !== 'mangadex-at-home' &&
    contentFormat !== 'namicomi-public' && contentFormat !== 'kuaikan-public-ssr' &&
    contentFormat !== 'komiic-public' && contentFormat !== 'tongli-guest' && contentFormat !== 'xcomic-public' &&
    contentFormat !== 'cmanhua-public' && contentFormat !== '3hentai-full' && contentFormat !== 'hentairox-public' &&
    contentFormat !== 'nhentai-website-full' && contentFormat !== 'tencent-public-data' &&
    contentFormat !== 'copymanga-public' && contentFormat !== 'hcomic-public' &&
    contentFormat !== 'taddy-public' && contentFormat !== 'hentaifox-public' &&
    contentFormat !== 'nhentai-to-full' && contentFormat !== 'nhentai-xxx-public' && contentFormat !== 'wnacg-public' && contentFormat !== 'lemoon-public') {
    throw new Error(`不支持的 contentFormat：${contentFormat}`);
  }
  const tocUrl = readOptionalString(obj, 'tocUrl');
  const contentUrl = readOptionalString(obj, 'contentUrl');
  const pageList = contentFormat === 'hipmh-v2'
    ? (readOptionalString(obj, 'pageList') ?? '$.data.images')
    : contentFormat === 'mangadex-at-home' ? '$.chapter.data[*]'
    : contentFormat === 'namicomi-public' ? '$.data.source[*].filename'
    : contentFormat === 'kuaikan-public-ssr' ? '$.comic_images[*].url'
    : readRequiredString(obj, 'pageList');
  const searchRequired: boolean = !exploreCategories?.length ||
    ['searchURL', 'searchList', 'searchName', 'searchResult'].some((key: string): boolean => obj[key] !== undefined);

  return {
    schema: 'kazumi-comic-v1',
    id,
    name,
    version,
    versionCode,
    lang,
    baseURL,
    allowedHosts,
    headers,
    imageFormat,
    contentFormat,
    searchURL: searchRequired ? readRequiredString(obj, 'searchURL') : undefined,
    searchList: searchRequired ? readRequiredString(obj, 'searchList') : undefined,
    searchName: searchRequired ? readRequiredString(obj, 'searchName') : undefined,
    searchResult: searchRequired ? readRequiredString(obj, 'searchResult') : undefined,
    searchCover: readOptionalString(obj, 'searchCover'),
    searchAuthor: readOptionalString(obj, 'searchAuthor'),
    exploreCategories,
    exploreList: searchRequired ? readOptionalString(obj, 'exploreList') : readRequiredString(obj, 'exploreList'),
    exploreName: searchRequired ? readOptionalString(obj, 'exploreName') : readRequiredString(obj, 'exploreName'),
    exploreResult: searchRequired ? readOptionalString(obj, 'exploreResult') : readRequiredString(obj, 'exploreResult'),
    exploreCover: readOptionalString(obj, 'exploreCover'),
    detailTitle: readOptionalString(obj, 'detailTitle'),
    detailCover: readOptionalString(obj, 'detailCover'),
    detailAuthor: readOptionalString(obj, 'detailAuthor'),
    detailIntro: readOptionalString(obj, 'detailIntro'),
    detailStatus: readOptionalString(obj, 'detailStatus'),
    detailTags: readOptionalString(obj, 'detailTags'),
    tocUrl,
    chapterList: readRequiredString(obj, 'chapterList'),
    chapterName: readRequiredString(obj, 'chapterName'),
    chapterUrl: readRequiredString(obj, 'chapterUrl'),
    chapterTime: readOptionalString(obj, 'chapterTime'),
    chapterReverse: obj['chapterReverse'] === true,
    contentUrl,
    pageList,
    description: readOptionalString(obj, 'description'),
    iconUrl: readOptionalString(obj, 'iconUrl')
  };
}

export function compileKazumiComicToLegado(rule: KazumiComicRule): LegadoComicSource {
  const ruleSearch: Record<string, string> = {};
  ruleSearch['bookList'] = normalizeKazumiRuleExpr(rule.searchList);
  ruleSearch['name'] = normalizeKazumiRuleExpr(rule.searchName);
  ruleSearch['bookUrl'] = normalizeKazumiRuleExpr(rule.searchResult);
  if (rule.searchCover) ruleSearch['coverUrl'] = normalizeKazumiRuleExpr(rule.searchCover);
  if (rule.searchAuthor) ruleSearch['author'] = normalizeKazumiRuleExpr(rule.searchAuthor);

  let exploreUrl: string | undefined = undefined;
  if (rule.exploreCategories && rule.exploreCategories.length > 0) {
    exploreUrl = rule.exploreCategories.map((cat: KazumiExploreCategory): string =>
      `${cat.name}::${normalizeKazumiUrlTemplate(cat.url)}`
    ).join('\n');
  }

  let ruleExplore: Record<string, string> | undefined = undefined;
  const exploreList = normalizeKazumiRuleExpr(rule.exploreList);
  const exploreName = normalizeKazumiRuleExpr(rule.exploreName);
  const exploreResult = normalizeKazumiRuleExpr(rule.exploreResult);
  const exploreCover = normalizeKazumiRuleExpr(rule.exploreCover);
  if (exploreList || exploreName || exploreResult || exploreCover) {
    ruleExplore = {};
    if (exploreList) ruleExplore['bookList'] = exploreList;
    if (exploreName) ruleExplore['name'] = exploreName;
    if (exploreResult) ruleExplore['bookUrl'] = exploreResult;
    if (exploreCover) ruleExplore['coverUrl'] = exploreCover;
  }

  const ruleBookInfo: Record<string, string> = {};
  if (rule.detailTitle) ruleBookInfo['name'] = normalizeKazumiRuleExpr(rule.detailTitle);
  if (rule.detailCover) ruleBookInfo['coverUrl'] = normalizeKazumiRuleExpr(rule.detailCover);
  if (rule.detailAuthor) ruleBookInfo['author'] = normalizeKazumiRuleExpr(rule.detailAuthor);
  if (rule.detailIntro) ruleBookInfo['intro'] = normalizeKazumiRuleExpr(rule.detailIntro);
  if (rule.detailStatus) ruleBookInfo['state'] = normalizeKazumiRuleExpr(rule.detailStatus);
  if (rule.detailTags) ruleBookInfo['kind'] = normalizeKazumiRuleExpr(rule.detailTags);
  if (rule.tocUrl) ruleBookInfo['tocUrl'] = normalizeKazumiRuleExpr(rule.tocUrl);

  let chapterListExpr: string = normalizeKazumiRuleExpr(rule.chapterList);
  if (rule.chapterReverse) {
    const prefixed = /^@(?:css|xpath|json):/i.test(chapterListExpr)
      ? chapterListExpr
      : `@css:${chapterListExpr}`;
    chapterListExpr = `-${prefixed}`;
  }
  const ruleToc: Record<string, string> = {};
  ruleToc['chapterList'] = chapterListExpr;
  ruleToc['chapterName'] = normalizeKazumiRuleExpr(rule.chapterName);
  ruleToc['chapterUrl'] = normalizeKazumiRuleExpr(rule.chapterUrl);
  if (rule.chapterTime) ruleToc['updateTime'] = normalizeKazumiRuleExpr(rule.chapterTime);

  const ruleContent: Record<string, string> = {};
  if (rule.contentUrl) ruleContent['contentUrl'] = normalizeKazumiRuleExpr(rule.contentUrl);
  ruleContent['content'] = normalizeKazumiRuleExpr(rule.pageList);

  return {
    bookSourceName: rule.name,
    bookSourceUrl: rule.baseURL,
    bookSourceGroup: rule.lang,
    bookSourceComment: rule.description,
    bookSourceType: 2,
    searchUrl: rule.searchURL ? normalizeKazumiUrlTemplate(rule.searchURL) : undefined,
    exploreUrl,
    header: rule.headers ? JSON.stringify(rule.headers) : undefined,
    ruleSearch: rule.searchURL ? ruleSearch : undefined,
    ruleExplore,
    ruleBookInfo: Object.keys(ruleBookInfo).length > 0 ? ruleBookInfo : undefined,
    ruleToc,
    ruleContent,
    allowedHosts: rule.allowedHosts,
    imageFormat: rule.imageFormat,
    contentFormat: rule.contentFormat,
    iconUrl: rule.iconUrl,
    enabled: true,
    lastUpdateTime: Date.now()
  };
}

export function deriveRepoSourceId(meta: RemoteRuleMeta): string {
  if (meta.schema === 'kazumi-comic-v1') {
    return generateMihonSourceId(`repo-rule:${meta.id}`, meta.lang || 'all', 1);
  }
  return generateMihonSourceId(meta.baseUrl, 'legado', 1);
}

export function compareRuleVersion(
  remoteCode: number,
  remoteVer: string,
  localCode: number,
  localVer: string
): number {
  if (remoteCode !== localCode && (remoteCode > 0 || localCode > 0)) {
    return remoteCode > localCode ? 1 : -1;
  }
  const aParts = remoteVer.trim().replace(/^v/i, '').split('.').map((p: string): number => Number.parseInt(p, 10) || 0);
  const bParts = localVer.trim().replace(/^v/i, '').split('.').map((p: string): number => Number.parseInt(p, 10) || 0);
  const len = Math.max(aParts.length, bParts.length);
  for (let i = 0; i < len; i++) {
    const a = aParts[i] ?? 0;
    const b = bParts[i] ?? 0;
    if (a !== b) return a > b ? 1 : -1;
  }
  const normA = remoteVer.trim();
  const normB = localVer.trim();
  if (normA === normB) return 0;
  return normA > normB ? 1 : -1;
}
