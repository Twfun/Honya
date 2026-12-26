import type { StoredLegadoSource } from './LegadoRuleStore';

export type SourceKind = 'native' | 'legado';

export interface SourceCatalogEntry {
  readonly sourceId: string;
  readonly extensionId: string;
  readonly name: string;
  readonly lang: string;
  readonly kind: SourceKind;
  readonly version: string;
  readonly enabled: boolean;
  readonly capabilities: string[];
  readonly iconUrl?: string;
}

export interface SourceCatalog {
  list(enabledOnly?: boolean): Promise<SourceCatalogEntry[]>;
  register(entry: SourceCatalogEntry): Promise<void>;
  installImportedLegado?(entry: SourceCatalogEntry, rule: StoredLegadoSource): Promise<void>;
  setEnabled(sourceId: string, enabled: boolean): Promise<void>;
  setSourcesEnabled(sourceIds: string[], enabled: boolean): Promise<void>;
  updateIconUrl?(sourceId: string, iconUrl: string): Promise<void>;
}

export class InMemorySourceCatalog implements SourceCatalog {
  private entries: SourceCatalogEntry[] = [];
  private readonly onRuleChanged?: (sourceId: string) => void;

  constructor(onRuleChanged?: (sourceId: string) => void) {
    this.onRuleChanged = onRuleChanged;
  }

  removeImportedLegado(sourceId: string, removeRule: (sourceId: string) => boolean): boolean {
    const index: number = this.entries.findIndex((entry: SourceCatalogEntry): boolean =>
      entry.sourceId === sourceId && entry.kind === 'legado' && entry.extensionId === `legado-${sourceId}`);
    if (index < 0 || !removeRule(sourceId)) return false;
    this.entries.splice(index, 1);
    return true;
  }

  removeRepoRule(sourceId: string, removeRule: (sourceId: string) => boolean): boolean {
    const index: number = this.entries.findIndex((entry: SourceCatalogEntry): boolean =>
      entry.sourceId === sourceId && entry.kind === 'legado');
    if (index < 0 || !removeRule(sourceId)) return false;
    this.entries.splice(index, 1);
    return true;
  }

  find(sourceId: string): SourceCatalogEntry | undefined {
    return this.entries.find((entry: SourceCatalogEntry): boolean => entry.sourceId === sourceId);
  }

  async list(enabledOnly: boolean = false): Promise<SourceCatalogEntry[]> {
    return (enabledOnly ? this.entries.filter((item: SourceCatalogEntry): boolean => item.enabled) : this.entries).slice();
  }

  async register(entry: SourceCatalogEntry): Promise<void> {
    const index: number = this.entries.findIndex((item: SourceCatalogEntry): boolean => item.sourceId === entry.sourceId);
    if (index >= 0) {
      this.entries[index] = {
        sourceId: entry.sourceId, extensionId: entry.extensionId, name: entry.name, lang: entry.lang,
        kind: entry.kind, version: entry.version, enabled: this.entries[index].enabled, capabilities: entry.capabilities,
        iconUrl: entry.iconUrl ?? this.entries[index].iconUrl
      };
    }
    else this.entries.push(entry);
    this.onRuleChanged?.(entry.sourceId);
  }

  async setEnabled(sourceId: string, enabled: boolean): Promise<void> {
    await this.setSourcesEnabled([sourceId], enabled);
  }

  async setSourcesEnabled(sourceIds: string[], enabled: boolean): Promise<void> {
    const selected = new Set<string>(sourceIds);
    this.entries = this.entries.map((item: SourceCatalogEntry): SourceCatalogEntry => selected.has(item.sourceId) ? {
      sourceId: item.sourceId,
      extensionId: item.extensionId,
      name: item.name,
      lang: item.lang,
      kind: item.kind,
      version: item.version,
      enabled,
      capabilities: item.capabilities,
      iconUrl: item.iconUrl
    } : item);
    for (const sourceId of selected) this.onRuleChanged?.(sourceId);
  }

  async updateIconUrl(sourceId: string, iconUrl: string): Promise<void> {
    this.entries = this.entries.map((item: SourceCatalogEntry): SourceCatalogEntry =>
      item.sourceId === sourceId ? {
        sourceId: item.sourceId,
        extensionId: item.extensionId,
        name: item.name,
        lang: item.lang,
        kind: item.kind,
        version: item.version,
        enabled: item.enabled,
        capabilities: item.capabilities,
        iconUrl
      } : item
    );
  }
}

