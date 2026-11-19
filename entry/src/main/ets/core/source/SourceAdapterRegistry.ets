import { ManwaSourceAdapter, MANWA_SOURCE_ID, MANWA_EXTENSION_ID } from './ManwaSourceAdapter';
import { LegadoComicSource } from '../extension/LegadoRuleContracts';
import { InMemoryLegadoRuleStore, LegadoRuleStore } from './LegadoRuleStore';
import { LegadoSourceAdapter } from './rules/LegadoSourceAdapter';
import { SourceCatalogEntry } from './SourceCatalog';
import { SourceAdapter } from './SourceAdapterContracts';

/** Maps a catalogue entry to the adapter that can actually serve it, and refuses to fake one. */
export class SourceAdapterRegistry {
  private preferManwaBackupImageRoute?: () => Promise<boolean>;
  private store: LegadoRuleStore = new InMemoryLegadoRuleStore();
  private readonly cache: Map<string, SourceAdapter> = new Map<string, SourceAdapter>();

  configure(preferManwaBackupImageRoute?: () => Promise<boolean>): void {
    this.preferManwaBackupImageRoute = preferManwaBackupImageRoute;
    this.cache.clear();
  }

  setRuleStore(store: LegadoRuleStore): void {
    this.store = store;
    this.cache.clear();
  }

  getRuleStore(): LegadoRuleStore { return this.store; }

  invalidate(sourceId: string): void {
    this.cache.delete(sourceId);
  }

  canResolve(entry: SourceCatalogEntry): boolean {
    return entry.kind === 'legado' || (entry.kind === 'native' &&
      entry.extensionId === MANWA_EXTENSION_ID && entry.sourceId === MANWA_SOURCE_ID);
  }

  async resolve(entry: SourceCatalogEntry): Promise<SourceAdapter> {
    if (!this.canResolve(entry)) throw new Error(`「${entry.name}」仅登记了元数据，尚无法验证已安装的运行产物`);
    if (!entry.enabled) throw new Error(`「${entry.name}」已禁用，请先在浏览页启用`);
    if (entry.kind === 'legado') return this.build(entry);
    const cached: SourceAdapter | undefined = this.cache.get(entry.sourceId);
    if (cached) return cached;
    const adapter: SourceAdapter = await this.build(entry);
    this.cache.set(entry.sourceId, adapter);
    return adapter;
  }

  private async build(entry: SourceCatalogEntry): Promise<SourceAdapter> {
    if (entry.kind === 'legado') {
      const rules: LegadoComicSource | undefined = await this.store.get(entry.sourceId);
      if (!rules) throw new Error(`「${entry.name}」还没有配置图源规则，请先在规则仓库安装或导入 JSON`);
      return new LegadoSourceAdapter(entry.sourceId, rules);
    }
    return new ManwaSourceAdapter(this.preferManwaBackupImageRoute);
  }
}

export const sourceAdapterRegistry: SourceAdapterRegistry = new SourceAdapterRegistry();
