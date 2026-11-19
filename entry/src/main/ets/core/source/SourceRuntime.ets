import { Context } from '@kit.AbilityKit';
import { ChapterSummary, OfflineSource, PageDescriptor, SourceMapping } from '../domain/Models';
import { libraryRuntime } from '../data/LibraryRuntime';
import { sourcePreferences } from '../data/SourcePreferences';
import { ArkDataLegadoRuleStore, ArkDataRuleRepositoryStore, ArkDataSourceCatalog } from '../data/MihonDatabase';
import { OfflineSourceRuntime } from './OfflineSourceRuntime';
import { InMemorySourceCatalog, SourceCatalog, SourceCatalogEntry } from './SourceCatalog';
import { LegadoImportResult, LegadoSourceImporter } from './LegadoSourceImporter';
import { LegadoExportResult, serializeLegadoSources } from './LegadoSourceExporter';
import { adapterSupports, SourceAdapter, SourceChapter } from './SourceAdapterContracts';
import { LegadoSourceAdapter } from './rules/LegadoSourceAdapter';
import { sourceAdapterRegistry } from './SourceAdapterRegistry';
import { InMemoryLegadoRuleStore, StoredLegadoSource } from './LegadoRuleStore';
import { ruleRepositoryRuntime } from './RuleRepositoryRuntime';
import { compareSearchOutcomes, compareSearchSources, GlobalSearchRuntime, reportSourceSearchOutcome, SourceSearchOutcome, SourceSearchTarget } from './GlobalSearchRuntime';

class SourceRuntime {
  private readonly fallback: InMemorySourceCatalog = new InMemorySourceCatalog();
  private catalog: SourceCatalog = this.fallback;
  private initPromise?: Promise<void>;
  private modifyingLegado: boolean = false;

  initialize(context: Context): Promise<void> {
    if (this.initPromise) return this.initPromise;
    this.initPromise = this.open(context);
    ruleRepositoryRuntime.setReadyPromise(this.initPromise);
    return this.initPromise;
  }

  async waitUntilReady(): Promise<void> {
    if (this.initPromise) await this.initPromise;
  }

  getCatalog(): SourceCatalog { return this.catalog; }

  async importLegadoJson(text: string): Promise<LegadoImportResult> {
    await this.waitUntilReady();
    if (this.modifyingLegado) throw new Error('正在处理其他书源导入或移除操作');
    this.modifyingLegado = true;
    try {
      return await new LegadoSourceImporter(this.catalog, sourceAdapterRegistry.getRuleStore()).importJson(text);
    } finally {
      this.modifyingLegado = false;
    }
  }

  async removeLegadoSource(sourceId: string): Promise<void> {
    await this.waitUntilReady();
    if (this.modifyingLegado) throw new Error('正在处理其他书源导入或移除操作');
    this.modifyingLegado = true;
    try {
      const catalog: SourceCatalog = this.catalog;
      const rules = sourceAdapterRegistry.getRuleStore();
      let removed: boolean = false;
      if (catalog instanceof ArkDataSourceCatalog) {
        removed = await catalog.removeImportedLegado(sourceId) || await catalog.uninstallRepoRule(sourceId);
      } else if (catalog === this.fallback && rules instanceof InMemoryLegadoRuleStore) {
        removed = this.fallback.removeImportedLegado(sourceId, (id: string): boolean => rules.removeRecord(id)) ||
          this.fallback.removeRepoRule(sourceId, (id: string): boolean => rules.removeRecord(id));
      }
      if (!removed) throw new Error('该来源不是可移除的规则图源');
      sourceAdapterRegistry.invalidate(sourceId);
    } finally {
      this.modifyingLegado = false;
    }
  }

  async listLegadoRules(): Promise<StoredLegadoSource[]> {
    await this.waitUntilReady();
    return sourceAdapterRegistry.getRuleStore().list();
  }

  async prepareLegadoExport(): Promise<LegadoExportResult> {
    await this.waitUntilReady();
    const records: StoredLegadoSource[] = await sourceAdapterRegistry.getRuleStore().list();
    return serializeLegadoSources(records, await this.catalog.list());
  }

  async getAdapter(entry: SourceCatalogEntry): Promise<SourceAdapter> {
    await this.waitUntilReady();
    return sourceAdapterRegistry.resolve(entry);
  }

  /**
   * Resolves a catalogue entry by id so library rows can find their own source
   * again. An offline source the user manually mapped (design §10.2 step 5)
   * resolves through its binding; ids are never rewritten.
   */
  async findCatalogEntry(sourceId: string): Promise<SourceCatalogEntry | undefined> {
    await this.waitUntilReady();
    const entries: SourceCatalogEntry[] = await this.catalog.list();
    const direct: SourceCatalogEntry | undefined = entries.find((item: SourceCatalogEntry): boolean => item.sourceId === sourceId);
    if (direct) return direct;
    const offline: OfflineSourceRuntime | undefined = await this.offline();
    if (!offline) return undefined;
    return offline.resolveEntry(sourceId);
  }

  async getAdapterForSource(sourceId: string): Promise<SourceAdapter> {
    const entry: SourceCatalogEntry | undefined = await this.findCatalogEntry(sourceId);
    if (!entry) throw new Error(`来源 ${sourceId} 不在目录中，请先在浏览页导入或启用`);
    return this.getAdapter(entry);
  }

  async getChapters(mangaId: string, adapter: SourceAdapter, remoteId: string): Promise<SourceChapter[]> {
    if (mangaId.substring(0, mangaId.indexOf(':')) !== adapter.sourceId && adapter instanceof LegadoSourceAdapter) {
      const prefix = `${mangaId}#`;
      const stored = await libraryRuntime.getRepository().listChapters(mangaId);
      const existingIds = stored.filter((chapter: ChapterSummary): boolean => chapter.id.startsWith(prefix))
        .map((chapter: ChapterSummary): string => chapter.id.substring(prefix.length));
      return adapter.getMappedChapters(remoteId, existingIds);
    }
    return adapter.getChapters(remoteId);
  }

  async getChapterPages(mangaId: string, chapterId: string): Promise<PageDescriptor[]> {
    const separator = mangaId.indexOf(':');
    const chapterPrefix = `${mangaId}#`;
    if (separator <= 0 || separator === mangaId.length - 1 ||
      !chapterId.startsWith(chapterPrefix) || chapterId.length === chapterPrefix.length) return [];
    const sourceId = mangaId.substring(0, separator);
    const adapter = await this.getAdapterForSource(sourceId);
    const remoteId = mangaId.substring(separator + 1);
    const chapterRemoteId = chapterId.substring(chapterPrefix.length);
    if (sourceId !== adapter.sourceId && adapter instanceof LegadoSourceAdapter) {
      return adapter.getMappedPages(remoteId, chapterRemoteId);
    }
    return adapter.getPages(remoteId, chapterRemoteId);
  }

  /** Offline-source view used by the bookshelf mapping panel. */
  async listOfflineSources(): Promise<OfflineSource[]> {
    await this.waitUntilReady();
    const offline: OfflineSourceRuntime | undefined = await this.offline();
    if (!offline) return [];
    return offline.scan();
  }

  async mapOfflineSource(originalSourceId: string, declaredName: string, targetSourceId: string): Promise<SourceMapping> {
    await this.waitUntilReady();
    const offline: OfflineSourceRuntime = await this.requireOffline();
    const entries: SourceCatalogEntry[] = await this.catalog.list();
    const target: SourceCatalogEntry | undefined = entries.find((item: SourceCatalogEntry): boolean => item.sourceId === targetSourceId);
    if (!target) throw new Error(`来源 ${targetSourceId} 不在目录中`);
    return offline.mapSource(originalSourceId, declaredName, target);
  }

  async unmapOfflineSource(originalSourceId: string, declaredName: string): Promise<void> {
    await this.waitUntilReady();
    const offline: OfflineSourceRuntime = await this.requireOffline();
    await offline.unmapSource(originalSourceId, declaredName);
  }

  private async offline(): Promise<OfflineSourceRuntime | undefined> {
    await libraryRuntime.waitUntilReady();
    const repository = libraryRuntime.getRepository();
    if (!repository) return undefined;
    return new OfflineSourceRuntime(repository, this.catalog);
  }

  private async requireOffline(): Promise<OfflineSourceRuntime> {
    const offline: OfflineSourceRuntime | undefined = await this.offline();
    if (!offline) throw new Error('书架存储尚未就绪，无法维护来源映射');
    return offline;
  }

  /** Mihon's cross-source search over every enabled source that has a usable adapter. */
  async searchAll(query: string, onProgress?: (outcome: SourceSearchOutcome) => void, sourceIds?: string[],
    pinned: string[] = [], onTargets?: (entries: SourceCatalogEntry[]) => void): Promise<SourceSearchOutcome[]> {
    await this.waitUntilReady();
    const entries: SourceCatalogEntry[] = await this.catalog.list(true);
    const targets: SourceSearchTarget[] = [];
    const unusable: SourceSearchOutcome[] = [];
    entries.sort((a: SourceCatalogEntry, b: SourceCatalogEntry): number => compareSearchSources(a, b, pinned));
    const selected = sourceIds === undefined ? entries :
      entries.filter((entry: SourceCatalogEntry): boolean => sourceIds.includes(entry.sourceId));
    onTargets?.(selected);
    for (const entry of selected) {
      let failure: SourceSearchOutcome;
      try {
        if (!sourceAdapterRegistry.canResolve(entry)) {
          failure = { entry, items: [], error: '该来源没有可用的适配器' };
        } else {
          const adapter: SourceAdapter = await sourceAdapterRegistry.resolve(entry);
          if (adapterSupports(adapter, 'search')) {
            targets.push({ entry, adapter });
            continue;
          }
          failure = { entry, items: [], error: '该来源的适配器不支持搜索' };
        }
      } catch (error) {
        failure = { entry, items: [], error: error instanceof Error ? error.message : String(error) };
      }
      unusable.push(failure);
      reportSourceSearchOutcome(failure, onProgress);
    }
    const outcomes: SourceSearchOutcome[] = await new GlobalSearchRuntime(4).run(targets, query, onProgress, pinned);
    return outcomes.concat(unusable).sort((a: SourceSearchOutcome, b: SourceSearchOutcome): number =>
      compareSearchOutcomes(a, b, pinned));
  }

  async registerDefaults(): Promise<void> {
    // Built-in sources were removed; sources come solely from rule repositories or JSON import.
  }

  private async open(context: Context): Promise<void> {
    await libraryRuntime.waitUntilReady();
    const database = libraryRuntime.getDatabase();
    sourceAdapterRegistry.configure(
      () => sourcePreferences.prefersManwaBackupImageRoute());
    if (database) {
      this.catalog = new ArkDataSourceCatalog(database);
      sourceAdapterRegistry.setRuleStore(new ArkDataLegadoRuleStore(database));
      ruleRepositoryRuntime.configure({
        store: new ArkDataRuleRepositoryStore(database),
        getCatalog: (): SourceCatalog => this.catalog,
        getRuleStore: () => sourceAdapterRegistry.getRuleStore(),
        onRuleChanged: (sourceId: string): void => {
          sourceAdapterRegistry.invalidate(sourceId);
        }
      });
    }
    await this.registerDefaults();
  }
}

export const sourceRuntime: SourceRuntime = new SourceRuntime();
