import { RuleRepositoryRecord } from './RuleRepositoryModels';

export interface RuleRepositoryStore {
  listRepositories(): Promise<RuleRepositoryRecord[]>;
  getRepository(url: string): Promise<RuleRepositoryRecord | undefined>;
  saveRepository(record: RuleRepositoryRecord): Promise<void>;
  removeRepository(url: string): Promise<void>;
}

export class InMemoryRuleRepositoryStore implements RuleRepositoryStore {
  private records: RuleRepositoryRecord[] = [];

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
  }
}
