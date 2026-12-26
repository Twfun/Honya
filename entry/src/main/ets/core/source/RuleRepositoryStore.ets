import { RuleFormatRequirements, RuleRepositoryRecord } from './RuleRepositoryModels';

export interface KazumiRuleIdentity {
  readonly repoUrl: string;
  readonly ruleId: string;
  readonly lang: string;
  readonly baseUrl: string;
  readonly sourceId: string;
}

export interface DetectedRuleFormats {
  readonly repoUrl: string;
  readonly ruleId: string;
  readonly payloadKey: string;
  readonly formats: RuleFormatRequirements;
}

export interface RuleRepositoryStore {
  listRepositories(): Promise<RuleRepositoryRecord[]>;
  getRepository(url: string): Promise<RuleRepositoryRecord | undefined>;
  saveRepository(record: RuleRepositoryRecord): Promise<void>;
  removeRepository(url: string): Promise<void>;
  listDetectedRuleFormats(repoUrl?: string): Promise<DetectedRuleFormats[]>;
  saveDetectedRuleFormats(record: DetectedRuleFormats): Promise<void>;
  listKazumiRuleIdentities(): Promise<KazumiRuleIdentity[]>;
  hasLegacyBooksForOrigin?(sourceId: string, origin: string): Promise<boolean>;
}

export class InMemoryRuleRepositoryStore implements RuleRepositoryStore {
  private records: RuleRepositoryRecord[] = [];
  private identities: KazumiRuleIdentity[] = [];
  private detectedFormats: DetectedRuleFormats[] = [];

  async listKazumiRuleIdentities(): Promise<KazumiRuleIdentity[]> {
    return this.identities.slice();
  }

  rememberKazumiRule(identity: KazumiRuleIdentity): void {
    this.identities = this.identities.filter((row: KazumiRuleIdentity): boolean =>
      (row.repoUrl !== identity.repoUrl || row.ruleId !== identity.ruleId) &&
      (row.sourceId !== identity.sourceId || (row.baseUrl === identity.baseUrl && row.ruleId === identity.ruleId &&
        row.lang.toLowerCase() === identity.lang.toLowerCase())));
    this.identities.push(identity);
  }

  async listRepositories(): Promise<RuleRepositoryRecord[]> {
    return this.records.slice();
  }

  async getRepository(url: string): Promise<RuleRepositoryRecord | undefined> {
    return this.records.find((item: RuleRepositoryRecord): boolean => item.url === url);
  }

  async saveRepository(record: RuleRepositoryRecord): Promise<void> {
    const index: number = this.records.findIndex((item: RuleRepositoryRecord): boolean => item.url === record.url);
    if (index >= 0) this.records[index] = record;
    else this.records.push(record);
  }

  async removeRepository(url: string): Promise<void> {
    const index: number = this.records.findIndex((item: RuleRepositoryRecord): boolean => item.url === url);
    if (index >= 0) this.records.splice(index, 1);
    this.detectedFormats = this.detectedFormats.filter((row: DetectedRuleFormats): boolean => row.repoUrl !== url);
  }

  async listDetectedRuleFormats(repoUrl?: string): Promise<DetectedRuleFormats[]> {
    return this.detectedFormats.filter((row: DetectedRuleFormats): boolean => repoUrl === undefined || row.repoUrl === repoUrl);
  }

  async saveDetectedRuleFormats(record: DetectedRuleFormats): Promise<void> {
    this.detectedFormats = this.detectedFormats.filter((row: DetectedRuleFormats): boolean =>
      row.repoUrl !== record.repoUrl || row.ruleId !== record.ruleId);
    this.detectedFormats.push(record);
  }
}
