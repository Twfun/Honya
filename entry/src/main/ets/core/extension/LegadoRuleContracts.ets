/** Legado book source (阅读 3.0 书源) as imported from JSON. Field names match the upstream format. */
export interface LegadoComicSource {
  readonly bookSourceName: string;
  readonly bookSourceUrl: string;
  readonly bookSourceGroup?: string;
  readonly bookSourceComment?: string;
  /** 0 text, 1 audio, 2 image/comic, 3 file. Absent in some exports; treated as comic. */
  readonly bookSourceType?: number;
  readonly searchUrl?: string;
  readonly exploreUrl?: string;
  /** Raw JSON string, matching Legado's own `header` field. */
  readonly header?: string;
  readonly ruleSearch?: Record<string, string>;
  readonly ruleExplore?: Record<string, string>;
  readonly ruleBookInfo?: Record<string, string>;
  readonly ruleToc?: Record<string, string>;
  readonly ruleContent?: Record<string, string>;
  /** Optional explicitly allowed extra HTTPS hosts for multi-domain sources (redirects/API/CDN). */
  readonly allowedHosts?: string[];
  /** Optional encrypted image transport format such as `manwa-public`. */
  readonly imageFormat?: string;
  /** Optional structured chapter-image response codec such as `hipmh-v2`. */
  readonly contentFormat?: string;
  /** Optional icon image URL for source logo rendering. */
  readonly iconUrl?: string;
  readonly enabled: boolean;
  readonly lastUpdateTime?: number;
}

/**
 * Security boundary for the Legado adapter. Rules are declarative only: no script, no WebView,
 * and document-stage requests must stay on the source's own site.
 */
export interface LegadoRulePolicy {
  readonly allowedDomains: string[];
  readonly allowJavaScript: boolean;
  readonly allowWebView: boolean;
  readonly maxResponseBytes: number;
  readonly timeoutMs: number;
}

const ALLOWED_HOST_PATTERN: RegExp = /^(?:\*\.)?[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+$/;
const MAX_ALLOWED_HOSTS: number = 12;

export function readAllowedHosts(value: Object | undefined): string[] | undefined {
  if (value === undefined) return undefined;
  if (!Array.isArray(value)) throw new Error('图源规则 allowedHosts 必须是字符串数组');
  const hosts: string[] = [];
  for (const entry of value as Object[]) {
    if (typeof entry !== 'string' || !entry.trim()) continue;
    const host = entry.trim().toLowerCase();
    if (!ALLOWED_HOST_PATTERN.test(host) || host.endsWith('.local')) {
      throw new Error('图源规则 allowedHosts 包含无效域名');
    }
    const withoutWildcard = host.startsWith('*.') ? host.substring(2) : host;
    if (/^\d+(?:\.\d+)+$/.test(withoutWildcard)) {
      throw new Error('图源规则 allowedHosts 不支持 IP 地址');
    }
    hosts.push(host);
    if (hosts.length > MAX_ALLOWED_HOSTS) {
      throw new Error(`图源规则 allowedHosts 最多支持 ${MAX_ALLOWED_HOSTS} 个域名`);
    }
  }
  return hosts.length > 0 ? hosts : undefined;
}

export function legadoRuleOf(rules: Record<string, string> | undefined, keys: string[]): string {
  if (!rules) return '';
  for (const key of keys) {
    const value: string | undefined = rules[key];
    if (typeof value === 'string' && value.trim().length > 0) return value.trim();
  }
  return '';
}
