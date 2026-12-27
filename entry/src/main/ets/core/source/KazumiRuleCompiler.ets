import { LegadoComicSource, readAllowedHosts } from '../extension/LegadoRuleContracts';
import { generateMihonSourceId } from './MihonSourceIdentity';
import { parseHttpUrl } from './rules/LegadoHttp';
import { KazumiComicRule, KazumiExploreCategory, RemoteRuleMeta, RuleFormatRequirements } from './RuleRepositoryModels';

const SCRIPT_PATTERN: RegExp = /@js:|<js>|@jsLib:/i;
const RULE_ID_PATTERN: RegExp = /^[a-zA-Z0-9._-]{1,80}$/;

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

export function ruleFormatIssue(origin: string, contentFormat?: string, imageFormat?: string): string | undefined {
  if (imageFormat !== undefined) return `不支持的 imageFormat：${imageFormat}`;
  const supportedContent = (contentFormat === 'comicfury-public' && origin === 'https://comicfury.com') ||
    (contentFormat === 'kuaikan-public-ssr' && origin === 'https://www.kuaikanmanhua.com') ||
    (contentFormat === 'mangadex-at-home' && origin === 'https://mangadex.org') ||
    (contentFormat === 'dbm-cn-public' && origin === 'https://www.dragonball-multiverse.com') ||
    (contentFormat === 'terra-historicus-public' && origin === 'https://comic.hypergryph.com') ||
    (contentFormat === 'lemoon-public' && origin === 'https://api-srv.lemoon.io') ||
    (contentFormat === 'namicomi-public' && origin === 'https://namicomi.com') ||
    (contentFormat === 'globalcomix-public' && origin === 'https://api.globalcomix.com') ||
    (contentFormat === 'taddy-public' && origin === 'https://taddy.org') ||
    (contentFormat === 'mangadot-public' && origin === 'https://mangadot.net') ||
    (contentFormat === 'komiic-public' && origin === 'https://komiic.com') ||
    (contentFormat === 'historyofhyrule-public' && origin === 'https://historyofhyrule.com') ||
    (contentFormat === 'mangaball-public' && (origin === 'https://mangaball.com' || origin === 'https://mangaball.net')) ||
    (contentFormat === 'twicomi-authors' && origin === 'https://api.twicomi.com') ||
    (contentFormat === 'mh160-public' && origin === 'https://m.mh160mh.com') ||
    (contentFormat === 'manhuawu-public' && origin === 'https://www.mhua5.com') ||
    (contentFormat === 'manben-public' && origin === 'https://www.manben.com') ||
    (contentFormat === 'dm5-public' && origin === 'https://m.dm5.com') ||
    (contentFormat === 'zaimanhua-public' && origin === 'https://v4api.zaimanhua.com') ||
    (contentFormat === 'cubari-public-link' && origin === 'https://cubari.moe') ||
    (contentFormat === 'dingmanhua-public' && origin === 'https://www.dingmanhua.com') ||
    (contentFormat === 'indianmanga-public' && origin === 'https://indianmanga.com') ||
    (contentFormat === 'projectsuki-public' && origin === 'https://projectsuki.com') ||
    (contentFormat === 'mangadraft-public' && origin === 'https://www.mangadraft.com') ||
    (contentFormat === 'copymanga-public' && origin === 'https://api.2026copy.com') ||
    (contentFormat === 'comicabc-public' && origin === 'https://www.8comic.com') ||
    (contentFormat === 'guoman8-public' && origin === 'https://www.guoman8.cc') ||
    (contentFormat === 'relamanhua-public' && origin === 'https://api.manga2026.xyz') ||
    (contentFormat === 'doudoudoujin-public' && origin === 'https://doudoudoujin.com') ||
    (contentFormat === 'utifa-public' && origin === 'https://bx.yaimer.com') ||
    (contentFormat === 'mangabz-public' && origin === 'https://yymanhua.com') ||
    (contentFormat === 'xcomic-public' && origin === 'https://xcomic.me');
  if (contentFormat !== undefined && !supportedContent) return `不支持的 contentFormat：${contentFormat}`;
  return undefined;
}

export class UnsupportedRuleFormatError extends Error {
  readonly origin: string;
  readonly formats: RuleFormatRequirements;

  constructor(message: string, origin: string, formats: RuleFormatRequirements) {
    super(message);
    this.origin = origin;
    this.formats = formats;
  }
}

export function assertRuleFormatSupported(origin: string, contentFormat?: string, imageFormat?: string): void {
  const issue = ruleFormatIssue(origin, contentFormat, imageFormat);
  if (issue !== undefined) throw new UnsupportedRuleFormatError(issue, origin, { contentFormat, imageFormat });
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

  const allowedHosts = readAllowedHosts(obj['allowedHosts']);

  const imageFormat = readOptionalString(obj, 'imageFormat');
  const contentFormat = readOptionalString(obj, 'contentFormat');
  assertRuleFormatSupported(baseURL, contentFormat, imageFormat);
  if (contentFormat === 'namicomi-public' && !/^zh-(?:Hans|Hant)$/i.test(lang)) {
    throw new Error('NamiComi 图源语言必须为简体中文或繁体中文');
  }
  if (contentFormat === 'mangadot-public' && !/^zh(?:-Hant)?$/i.test(lang)) {
    throw new Error('MangaDot 图源语言必须为中文或繁体中文');
  }
  if (contentFormat === 'xcomic-public' && !/^(?:all|zh|zh-Hant)$/i.test(lang)) {
    throw new Error('XCOMIC 图源语言必须为全语言、中文或繁体中文');
  }
  const tocUrl = readOptionalString(obj, 'tocUrl');
  const contentUrl = readOptionalString(obj, 'contentUrl');
  const pageList = readRequiredString(obj, 'pageList');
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
    detailAliases: readOptionalString(obj, 'detailAliases'),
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
  if (rule.detailAliases) ruleBookInfo['aliases'] = normalizeKazumiRuleExpr(rule.detailAliases);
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

export function kazumiSiteKey(ruleId: string, lang: string, baseUrl: string): string {
  return JSON.stringify([ruleId, lang.trim().toLowerCase(), parseHttpUrl(baseUrl).origin]);
}

export function deriveKazumiSiteSourceId(site: string, reserved: Set<string>): string {
  let variant = 1;
  let candidate = generateMihonSourceId('repo-rule-site', site, variant);
  while (reserved.has(candidate)) candidate = generateMihonSourceId('repo-rule-site', site, ++variant);
  return candidate;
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
