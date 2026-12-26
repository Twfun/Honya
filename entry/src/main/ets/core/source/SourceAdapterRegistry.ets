import { LegadoComicSource } from '../extension/LegadoRuleContracts';
import { InMemoryLegadoRuleStore, LegadoRuleStore } from './LegadoRuleStore';
import { LegadoSourceAdapter } from './rules/LegadoSourceAdapter';
import { SourceCatalogEntry } from './SourceCatalog';
import { SourceAdapter } from './SourceAdapterContracts';
import { RequestCancellation } from './rules/LegadoHttp';

/** Maps a catalogue entry to the adapter that can actually serve it, and refuses to fake one. */
export class SourceAdapterRegistry {
  private store: LegadoRuleStore = new InMemoryLegadoRuleStore();
  private readonly lifetimes: Map<string, RequestCancellation> = new Map();
  private readonly invalidationListeners: Set<(sourceId: string) => void> = new Set();
  private findStoredMangaIds?: (sourceId: string, remoteIds: string[], urlPaths: string[]) => Promise<Set<string>>;

  configure(findStoredMangaIds?: (sourceId: string, remoteIds: string[], urlPaths: string[]) => Promise<Set<string>>): void {
    this.findStoredMangaIds = findStoredMangaIds;
    this.resetLifetimes();
  }

  setRuleStore(store: LegadoRuleStore): void {
    this.store = store;
    this.resetLifetimes();
  }

  getRuleStore(): LegadoRuleStore { return this.store; }

  invalidate(sourceId: string): void {
    const lifetime = this.lifetimes.get(sourceId);
    this.lifetimes.delete(sourceId);
    lifetime?.cancel();
    this.invalidationListeners.forEach((listener) => listener(sourceId));
  }

  subscribeInvalidation(listener: (sourceId: string) => void): () => void {
    this.invalidationListeners.add(listener);
    return () => { this.invalidationListeners.delete(listener); };
  }

  private resetLifetimes(): void {
    for (const sourceId of this.lifetimes.keys()) this.invalidate(sourceId);
  }

  canResolve(entry: SourceCatalogEntry): boolean {
    return entry.kind === 'legado';
  }

  lifetimeFor(sourceId: string): RequestCancellation {
    let lifetime = this.lifetimes.get(sourceId);
    if (!lifetime) {
      lifetime = new RequestCancellation();
      this.lifetimes.set(sourceId, lifetime);
    }
    return lifetime;
  }

  async resolve(entry: SourceCatalogEntry, binding?: RequestCancellation): Promise<SourceAdapter> {
    if (!this.canResolve(entry)) throw new Error(`「${entry.name}」仅登记了元数据，尚无法验证已安装的运行产物`);
    const lifetime = this.lifetimeFor(entry.sourceId);
    const active = await this.store.getActiveRule?.(entry.sourceId);
    const rules: LegadoComicSource | undefined = this.store.getActiveRule ? active?.rule : await this.store.get(entry.sourceId);
    lifetime.throwIfCancelled();
    binding?.throwIfCancelled();
    if (!rules) throw new Error(`「${entry.name}」还没有配置图源规则，请先在规则仓库安装或导入 JSON`);
    if (!(active?.enabled ?? entry.enabled)) throw new Error(`「${entry.name}」已禁用，请先在浏览页启用`);
    const lookup = this.findStoredMangaIds;
    return new LegadoSourceAdapter(entry.sourceId, rules, active?.formerOrigins,
      lookup ? (remoteIds: string[], urlPaths: string[]): Promise<Set<string>> =>
        lookup(entry.sourceId, remoteIds, urlPaths) : undefined, lifetime, active?.revision, binding);
  }
}

export const sourceAdapterRegistry: SourceAdapterRegistry = new SourceAdapterRegistry();
