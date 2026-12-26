import { LegadoComicSource } from '../extension/LegadoRuleContracts';

/** Persisted Legado / Kazumi rule source. Rules are kept as raw JSON so updates and re-import are lossless. */
export interface StoredLegadoSource {
  readonly sourceId: string;
  readonly name: string;
  readonly baseUrl: string;
  readonly rulesJson: string;
  readonly usesScript: boolean;
  readonly updatedAt: number;
  readonly repoUrl?: string;
  readonly remoteRuleId?: string;
  readonly version?: string;
  readonly versionCode?: number;
  readonly schemaType?: 'legado-v3' | 'kazumi-comic-v1';
}

export interface LegadoRuleStore {
  get(sourceId: string): Promise<LegadoComicSource | undefined>;
  getActiveRule?(sourceId: string): Promise<ActiveLegadoRule | undefined>;
  list(): Promise<StoredLegadoSource[]>;
  save(record: StoredLegadoSource): Promise<void>;
  remove(sourceId: string): Promise<void>;
}

export interface ActiveLegadoRule {
  readonly rule: LegadoComicSource;
  readonly formerOrigins: string[];
  readonly enabled: boolean;
  readonly revision: string;
}

export class InMemoryLegadoRuleStore implements LegadoRuleStore {
  private records: StoredLegadoSource[] = [];

  async get(sourceId: string): Promise<LegadoComicSource | undefined> {
    const record: StoredLegadoSource | undefined = this.records.find((item: StoredLegadoSource): boolean => item.sourceId === sourceId);
    if (!record) return undefined;
    try {
      return JSON.parse(record.rulesJson) as LegadoComicSource;
    } catch (error) {
      throw new Error(`书源规则解析失败：${error instanceof Error ? error.message : String(error)}`);
    }
  }

  async list(): Promise<StoredLegadoSource[]> { return this.records.slice(); }

  async save(record: StoredLegadoSource): Promise<void> {
    const index: number = this.records.findIndex((item: StoredLegadoSource): boolean => item.sourceId === record.sourceId);
    if (index >= 0) this.records[index] = record;
    else this.records.push(record);
  }

  async remove(sourceId: string): Promise<void> {
    this.removeRecord(sourceId);
  }

  removeRecord(sourceId: string): boolean {
    const index: number = this.records.findIndex((item: StoredLegadoSource): boolean => item.sourceId === sourceId);
    if (index < 0) return false;
    this.records.splice(index, 1);
    return true;
  }
}
