import { LegadoComicSource } from '../extension/LegadoRuleContracts';
import { SourceCatalog, SourceCatalogEntry } from './SourceCatalog';
import { LegadoRuleStore, StoredLegadoSource } from './LegadoRuleStore';
import { generateMihonSourceId } from './MihonSourceIdentity';
import { compileKazumiComicToLegado, validateKazumiComicRule } from './KazumiRuleCompiler';
import { parseHttpUrl } from './rules/LegadoHttp';

export interface LegadoImportResult {
  readonly imported: number;
  readonly scriptOnly: number;
  readonly errors: string[];
  readonly names: string[];
}

/**
 * Imports Legado (阅读 3.0) book source JSON, either a single object or an array.
 * Rules are stored verbatim; nothing is executed at import time.
 */
export class LegadoSourceImporter {
  private readonly catalog: SourceCatalog;
  private readonly store: LegadoRuleStore;

  constructor(catalog: SourceCatalog, store: LegadoRuleStore) {
    this.catalog = catalog;
    this.store = store;
  }

  async importJson(text: string): Promise<LegadoImportResult> {
    const errors: string[] = [];
    const names: string[] = [];
    let scriptOnly: number = 0;
    let parsed: Object | null = null;
    try {
      parsed = JSON.parse(text) as Object | null;
    } catch (_) {
      return { imported: 0, scriptOnly: 0, errors: ['书源 JSON 无法解析'], names };
    }
    if (parsed === null) return { imported: 0, scriptOnly: 0, errors: ['书源 JSON 内容为空'], names };
    const sources: Object[] = Array.isArray(parsed) ? parsed as Object[] : [parsed];
    let imported: number = 0;
    for (let index: number = 0; index < sources.length; index++) {
      const item: Object = sources[index];
      if (isKazumiRuleObject(item)) {
        try {
          const rule = validateKazumiComicRule(item);
          const compiled = compileKazumiComicToLegado(rule);
          const sourceId = generateMihonSourceId(`repo-rule:${rule.id}`, rule.lang || 'all', 1);
          const record: StoredLegadoSource = {
            sourceId,
            name: rule.name,
            baseUrl: rule.baseURL,
            rulesJson: JSON.stringify(compiled),
            usesScript: false,
            updatedAt: Date.now(),
            remoteRuleId: rule.id,
            version: rule.version,
            versionCode: rule.versionCode,
            schemaType: 'kazumi-comic-v1'
          };
          await this.store.save(record);
          await this.catalog.register({
            sourceId,
            extensionId: `legado-${sourceId}`,
            name: rule.name,
            lang: rule.lang || '未标注',
            kind: 'legado',
            version: rule.version,
            enabled: true,
            capabilities: catalogCapabilities(false, compiled),
            iconUrl: rule.iconUrl
          });
          names.push(rule.name);
          imported++;
        } catch (error) {
          errors.push(`第 ${index + 1} 条：${error instanceof Error ? error.message : String(error)}`);
        }
        continue;
      }
      const invalid: string = invalidSource(item);
      if (invalid.length > 0) {
        errors.push(`第 ${index + 1} 条：${invalid}`);
        continue;
      }
      const source: LegadoComicSource = item as LegadoComicSource;
      const url: string = (source.bookSourceUrl ?? '').trim();
      let host: string;
      try {
        if (!/^https?:\/\/[^/?#]/i.test(url) || /[\\\x00-\x20\x7f]/.test(url)) throw new Error('URL');
        host = parseHttpUrl(url).host;
      } catch (_) {
        errors.push(`第 ${index + 1} 条：bookSourceUrl 必须是有效且不含凭据的 HTTP(S) 地址`);
        continue;
      }
      const name: string = (source.bookSourceName ?? '').trim() || host;
      const sourceId: string = generateMihonSourceId(url, 'legado', 1);
      const usesScript: boolean = detectScript(source);
      if (usesScript) scriptOnly++;
      const record: StoredLegadoSource = {
        sourceId,
        name,
        baseUrl: url,
        rulesJson: JSON.stringify(source),
        usesScript,
        updatedAt: Date.now(),
        schemaType: 'legado-v3'
      };
      await this.store.save(record);
      await this.catalog.register(catalogEntry(sourceId, name, usesScript, source));
      names.push(name);
      imported++;
    }
    return { imported, scriptOnly, errors, names };
  }
}

function invalidSource(item: Object): string {
  if (item === null || typeof item !== 'object' || Array.isArray(item)) return '书源必须是对象';
  const fields: Record<string, Object> = item as Record<string, Object>;
  for (const key of ['bookSourceName', 'bookSourceUrl', 'bookSourceGroup', 'bookSourceComment', 'searchUrl', 'exploreUrl', 'header']) {
    const value: Object | undefined = fields[key];
    if (value !== null && value !== undefined && typeof value !== 'string') return `${key} 必须是字符串`;
  }
  for (const key of ['bookSourceType', 'lastUpdateTime']) {
    const value: Object | undefined = fields[key];
    if (value !== null && value !== undefined && typeof value !== 'number') return `${key} 必须是数字`;
  }
  const enabled: Object | undefined = fields['enabled'];
  if (enabled !== null && enabled !== undefined && typeof enabled !== 'boolean') return 'enabled 必须是布尔值';
  for (const key of ['ruleSearch', 'ruleExplore', 'ruleBookInfo', 'ruleToc', 'ruleContent']) {
    const value: Object | undefined = fields[key];
    if (value === null || value === undefined) continue;
    if (typeof value !== 'object' || Array.isArray(value)) return `${key} 必须是规则对象`;
    const rules: Record<string, Object> = value as Record<string, Object>;
    if (Object.keys(rules).some((name: string): boolean => rules[name] !== null && typeof rules[name] !== 'string')) {
      return `${key} 的规则必须是字符串`;
    }
  }
  return '';
}

function isKazumiRuleObject(item: Object): boolean {
  if (!item || typeof item !== 'object' || Array.isArray(item)) return false;
  const obj = item as Record<string, Object | undefined>;
  if (obj['schema'] === 'kazumi-comic-v1') return true;
  return typeof obj['baseURL'] === 'string' && typeof obj['searchURL'] === 'string' && obj['bookSourceUrl'] === undefined;
}

function catalogCapabilities(usesScript: boolean, source: LegadoComicSource): string[] {
  const capabilities: string[] = [];
  if ((source.searchUrl ?? '').trim().length > 0) capabilities.push('规则搜索');
  if ((source.exploreUrl ?? '').trim().length > 0) capabilities.push('发现分类');
  if (hasRule(source.ruleBookInfo)) capabilities.push('规则详情');
  if (hasRule(source.ruleToc)) capabilities.push('规则目录');
  if (hasRule(source.ruleContent)) capabilities.push('规则图片');
  if (capabilities.length === 0) capabilities.push('仅导入');
  if (usesScript) capabilities.push('含脚本规则（不执行）');
  return capabilities;
}

function catalogEntry(sourceId: string, name: string, usesScript: boolean, source: LegadoComicSource): SourceCatalogEntry {
  const group: string = (source.bookSourceGroup ?? '').trim();
  return {
    sourceId,
    extensionId: `legado-${sourceId}`,
    name,
    lang: group.length > 0 ? group : '未标注',
    kind: 'legado',
    version: 'legado',
    enabled: source.enabled !== false,
    capabilities: catalogCapabilities(usesScript, source)
  };
}

function hasRule(rules: Record<string, string> | undefined): boolean {
  if (!rules) return false;
  for (const key of Object.keys(rules)) {
    const value: string | undefined = rules[key];
    if (typeof value === 'string' && value.trim().length > 0) return true;
  }
  return false;
}

export function detectScript(source: LegadoComicSource): boolean {
  const candidates: string[] = [source.searchUrl ?? '', source.exploreUrl ?? ''];
  collectRules(source.ruleSearch, candidates);
  collectRules(source.ruleExplore, candidates);
  collectRules(source.ruleBookInfo, candidates);
  collectRules(source.ruleToc, candidates);
  collectRules(source.ruleContent, candidates);
  for (const value of candidates) {
    if (value.includes('@js:') || value.includes('<js>') || value.includes('@jsLib:')) return true;
  }
  return false;
}

function collectRules(rules: Record<string, string> | undefined, out: string[]): void {
  if (!rules) return;
  for (const key of Object.keys(rules)) {
    const value: string | undefined = rules[key];
    if (typeof value === 'string') out.push(value);
  }
}
