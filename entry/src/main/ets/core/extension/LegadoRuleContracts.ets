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

export function legadoRuleOf(rules: Record<string, string> | undefined, keys: string[]): string {
  if (!rules) return '';
  for (const key of keys) {
    const value: string | undefined = rules[key];
    if (typeof value === 'string' && value.trim().length > 0) return value.trim();
  }
  return '';
}
