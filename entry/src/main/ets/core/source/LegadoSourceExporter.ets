import { SourceCatalogEntry } from './SourceCatalog';
import { StoredLegadoSource } from './LegadoRuleStore';
import { parseHttpUrl } from './rules/LegadoHttp';

export interface LegadoExportResult {
  readonly json: string;
  readonly exported: number;
  readonly skipped: number;
}

interface RuleFields {
  readonly name: string;
  readonly fields: string[];
}

const LIST_FIELDS: string[] = ['list', 'bookList', 'name', 'bookName', 'title', 'bookUrl', 'url', 'linkUrl',
  'coverUrl', 'cover', 'imgUrl', 'author', 'authorName'];
const RULE_FIELDS: RuleFields[] = [
  { name: 'ruleSearch', fields: LIST_FIELDS },
  { name: 'ruleExplore', fields: LIST_FIELDS },
  { name: 'ruleBookInfo', fields: ['name', 'bookName', 'title', 'author', 'authorName', 'coverUrl', 'cover', 'imgUrl',
    'intro', 'desc', 'description', 'content', 'info', 'kind', 'category', 'tag', 'state', 'status', 'updateStatus', 'tocUrl'] },
  { name: 'ruleToc', fields: ['chapterList', 'list', 'chapters', 'chapterName', 'name', 'title', 'chapterUrl', 'url',
    'bookUrl', 'linkUrl', 'updateTime', 'time', 'date', 'nextTocUrl'] },
  { name: 'ruleContent', fields: ['content', 'imageList', 'imgList', 'images', 'nextContentUrl'] }
];

const AUTH_FIELD = /header|cookie|login|authorization|credential|password|api[_-]?key|(?:access|refresh)[_-]?token|^auth$|^token$|^jslib$/i;
const SCRIPT_MARKER = /@js:|<js>|@jslib:|javascript:/i;

export function serializeLegadoSources(records: StoredLegadoSource[], catalog: SourceCatalogEntry[]): LegadoExportResult {
  const entries: Map<string, SourceCatalogEntry> = new Map<string, SourceCatalogEntry>();
  for (const entry of catalog) {
    if (entry.kind === 'legado') entries.set(entry.sourceId, entry);
  }
  const sources: Record<string, Object>[] = [];
  for (const record of records) {
    const entry: SourceCatalogEntry | undefined = entries.get(record.sourceId);
    if (!entry || record.usesScript || SCRIPT_MARKER.test(record.rulesJson)) continue;
    try {
      const parsed: Object | null = JSON.parse(record.rulesJson) as Object | null;
      if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) continue;
      const source: Record<string, Object> | undefined = anonymousSource(parsed as Record<string, Object>, entry);
      if (source) sources.push(source);
    } catch (_) {
      continue;
    }
  }
  return { json: JSON.stringify(sources, null, 2), exported: sources.length, skipped: records.length - sources.length };
}

function hasAuthFields(fields: Record<string, Object>): boolean {
  return Object.keys(fields).some((key: string): boolean => {
    const value: Object | undefined = fields[key];
    return AUTH_FIELD.test(key) && value !== undefined && value !== null && value !== false &&
      (typeof value !== 'string' || (value as string).trim().length > 0);
  });
}

function anonymousRule(value: string): boolean {
  const decoded: string = decodeURIComponent(value);
  return !SCRIPT_MARKER.test(value) && !SCRIPT_MARKER.test(decoded) &&
    !/,\s*\{/.test(value) && !/(?:https?:\/\/|(?:^|::|&&|[\s"'])\/\/)[^/?#\s]*@/i.test(decoded) &&
    !/[?&;](?:auth(?:orization)?|token|access[_-]?token|refresh[_-]?token|key|api[_-]?key|pass(?:word)?|cookie|session(?:id)?|sign(?:ature)?)=/i.test(decoded);
}

function anonymousSource(source: Record<string, Object>, entry: SourceCatalogEntry): Record<string, Object> | undefined {
  if (hasAuthFields(source)) return undefined;
  const address: Object | undefined = source['bookSourceUrl'];
  if (typeof address !== 'string') return undefined;
  const base: string = (address as string).trim();
  if (!/^https?:\/\/[^/?#]/i.test(base) || /[?#\\\x00-\x20\x7f]/.test(base) || !anonymousRule(base)) return undefined;
  parseHttpUrl(base);
  const exported: Record<string, Object> = {};
  exported['bookSourceName'] = entry.name;
  exported['bookSourceUrl'] = base;
  exported['enabled'] = entry.enabled;
  for (const key of ['bookSourceGroup', 'searchUrl', 'exploreUrl']) {
    const value: Object | undefined = source[key];
    if (value === null || value === undefined) continue;
    if (typeof value !== 'string' || (key !== 'bookSourceGroup' && !anonymousRule(value as string))) return undefined;
    exported[key] = value;
  }
  const type: Object | undefined = source['bookSourceType'];
  if (typeof type === 'number') exported['bookSourceType'] = type;
  for (const container of RULE_FIELDS) {
    const value: Object | undefined = source[container.name];
    if (value === null || value === undefined) continue;
    if (typeof value !== 'object' || Array.isArray(value)) return undefined;
    const fields: Record<string, Object> = value as Record<string, Object>;
    if (hasAuthFields(fields)) return undefined;
    const rules: Record<string, string> = {};
    for (const key of container.fields) {
      const rule: Object | undefined = fields[key];
      if (rule === null || rule === undefined) continue;
      if (typeof rule !== 'string' || !anonymousRule(rule as string)) return undefined;
      rules[key] = rule as string;
    }
    if (Object.keys(rules).length > 0) exported[container.name] = rules;
  }
  return exported;
}
