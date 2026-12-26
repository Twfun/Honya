import { Context } from '@kit.AbilityKit';
import { OfflineSource, PageDescriptor, ResolvedImageSource, SourceMapping } from '../domain/Models';
import { libraryRuntime } from '../data/LibraryRuntime';
import type { OnlineImageScope } from '../reader/ImageSourceResolver';
import { sourcePreferences } from '../data/SourcePreferences';
import { ArkDataLegadoRuleStore, ArkDataRuleRepositoryStore, ArkDataSourceCatalog } from '../data/MihonDatabase';
import { OfflineSourceRuntime } from './OfflineSourceRuntime';
import { InMemorySourceCatalog, SourceCatalog, SourceCatalogEntry } from './SourceCatalog';
import { LegadoImportResult, LegadoSourceImporter } from './LegadoSourceImporter';
import { LegadoExportResult, serializeLegadoSources } from './LegadoSourceExporter';
import { adapterSupports, SourceAdapter, SourceChapter } from './SourceAdapterContracts';
import { LegadoSourceAdapter, TOOMICS_GUEST_WORK } from './rules/LegadoSourceAdapter';
import { originOf, RequestCancellation } from './rules/LegadoHttp';
import { isLegacyMangaDexImage } from './rules/MangaDexPublic';
import { kuaikanTopicId } from './rules/KuaikanPublicSsr';
import { lemoonComicId, LEMOON_ORIGIN } from './rules/LemoonPublic';
import { namiComiWorkId } from './rules/NamiComiPublic';
import { GLOBALCOMIX_ORIGIN, globalComixSlug } from './rules/GlobalComixPublic';
import { taddyFeedId } from './rules/TaddyPublic';
import { KOMIIC_ORIGIN } from './rules/KomiicPublic';
import { HYRULE_ORIGIN } from './rules/HistoryOfHyrulePublic';
import { MANGABALL_ORIGIN } from './rules/MangaBallPublic';
import { MANGADOT_ORIGIN, mangaDotWorkId } from './rules/MangaDotPublic';
import { XCOMIC_ORIGIN, xComicWorkId } from './rules/XComicPublic';
import { generateMihonSourceId } from './MihonSourceIdentity';
import { sourceAdapterRegistry } from './SourceAdapterRegistry';
import { InMemoryLegadoRuleStore, StoredLegadoSource } from './LegadoRuleStore';
import { ruleRepositoryRuntime } from './RuleRepositoryRuntime';
import { compareSearchOutcomes, compareSearchSources, GlobalSearchRuntime, reportSourceSearchOutcome, SourceSearchOutcome, SourceSearchTarget } from './GlobalSearchRuntime';

const KUAIKAN_PUBLIC_SOURCE_ID: string =
  generateMihonSourceId('repo-rule:keiyoushi.zh-hans.kuaikanmanhua.preview', 'zh-Hans', 1);

const GLOBALCOMIX_PUBLIC_SOURCE_ID = generateMihonSourceId('repo-rule:keiyoushi.zh-hans.globalcomix', 'zh-Hans', 1);
const MANGADOT_ZH_SOURCE_ID = generateMihonSourceId('repo-rule:keiyoushi.zh.mangadot', 'zh', 1);
const MANGADOT_HANT_SOURCE_ID = generateMihonSourceId('repo-rule:keiyoushi.zh-hant.mangadot', 'zh-Hant', 1);
const LEMOON_PUBLIC_SOURCE_ID = generateMihonSourceId('repo-rule:keiyoushi.all.lemoon', 'all', 1);
const KOMIIC_PUBLIC_SOURCE_ID = generateMihonSourceId('repo-rule:keiyoushi.zh.komiic', 'zh', 1);
const HYRULE_PUBLIC_SOURCE_ID = generateMihonSourceId('repo-rule:keiyoushi.all.historyofhyrule', 'all', 1);
const MANGABALL_PUBLIC_SOURCE_ID = generateMihonSourceId('repo-rule:keiyoushi.zh.mangaball', 'zh', 1);

function knownGuestFormat(sourceId: string, address: string): string {
  if (TOOMICS_GUEST_WORK.test(address)) return 'toomics-free-href';
  if (namiComiWorkId(address)) return 'namicomi-public';
  if (taddyFeedId(address)) return 'taddy-public';
  if (address.startsWith(XCOMIC_ORIGIN + '/') && xComicWorkId(address)) return 'xcomic-public';
  if (sourceId === MANGABALL_PUBLIC_SOURCE_ID || (address.startsWith(MANGABALL_ORIGIN + '/') &&
    /^\/api\/v1\/title\/detail\/[a-f0-9]{24}$/.test(address.substring(MANGABALL_ORIGIN.length)))) return 'mangaball-public';
  if (sourceId === HYRULE_PUBLIC_SOURCE_ID || (address.startsWith(HYRULE_ORIGIN + '/') &&
    /^\/publications\/[a-z0-9_-]+\/(?:index\.html)?$/i.test(address.substring(HYRULE_ORIGIN.length)))) {
    return 'historyofhyrule-public';
  }
  if (sourceId === KOMIIC_PUBLIC_SOURCE_ID || (address.startsWith(KOMIIC_ORIGIN + '/') &&
    /^\/comic\/[1-9]\d*$/.test(address.substring(KOMIIC_ORIGIN.length)))) return 'komiic-public';
  if (sourceId === MANGADOT_ZH_SOURCE_ID || sourceId === MANGADOT_HANT_SOURCE_ID ||
    (address.startsWith(MANGADOT_ORIGIN + '/') && mangaDotWorkId(address))) {
    return 'mangadot-public';
  }
  if (sourceId === GLOBALCOMIX_PUBLIC_SOURCE_ID ||
    (address.startsWith(GLOBALCOMIX_ORIGIN + '/') && globalComixSlug(address))) {
    return 'globalcomix-public';
  }
  if (sourceId === LEMOON_PUBLIC_SOURCE_ID || (address.startsWith(LEMOON_ORIGIN + '/') && lemoonComicId(address))) {
    return 'lemoon-public';
  }
  return '';
}

class SourceRuntime {
  private readonly fallback: InMemorySourceCatalog = new InMemorySourceCatalog(
    (sourceId: string): void => sourceAdapterRegistry.invalidate(sourceId));
  private catalog: SourceCatalog = this.fallback;
  private initPromise?: Promise<void>;
  private modifyingLegado: boolean = false;

  initialize(context: Context): Promise<void> {
    if (this.initPromise) return this.initPromise;
    this.initPromise = this.open(context).catch((error: Error) => {
      this.initPromise = undefined;
      throw error;
    });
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

  async getAdapter(entry: SourceCatalogEntry, binding?: RequestCancellation): Promise<SourceAdapter> {
    await this.waitUntilReady();
    if (this.catalog === this.fallback) {
      const current = this.fallback.find(entry.sourceId);
      if (!current) throw new Error(`「${entry.name}」未安装，请先在浏览页安装图源`);
      return sourceAdapterRegistry.resolve(current, binding);
    }
    return sourceAdapterRegistry.resolve(entry, binding);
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
    await this.waitUntilReady();
    const binding = sourceAdapterRegistry.lifetimeFor(sourceId);
    const entry: SourceCatalogEntry | undefined = await this.findCatalogEntry(sourceId);
    binding.throwIfCancelled();
    if (!entry) throw new Error(`来源 ${sourceId} 不在目录中，请先在浏览页导入或启用`);
    return this.getAdapter(entry, entry.sourceId === sourceId ? undefined : binding);
  }

  observeReaderSource(mangaId: string, changed: () => void): () => void {
    const separator = mangaId.indexOf(':');
    if (separator <= 0) return () => {};
    const sourceId = mangaId.substring(0, separator);
    const mappedSource = async (): Promise<string> => {
      await this.waitUntilReady();
      const mapping = await libraryRuntime.getRepository().getSourceMapping(sourceId);
      const target = mapping?.mappedSourceId ?? '';
      return target && (await this.findCatalogEntry(sourceId))?.sourceId !== sourceId ? target : '';
    };
    let listening = true;
    let mapped = mappedSource().catch((): string => '');
    const unsubscribe = sourceAdapterRegistry.subscribeInvalidation((id: string): void => {
      if (id === sourceId) mapped = mappedSource().catch((): string => '');
      const current = mapped;
      const relevant = id === sourceId ? Promise.resolve(true) : current.then((target: string): boolean =>
        current === mapped && id === target);
      relevant.then((matches: boolean): void => {
        if (listening && matches) changed();
      }).catch(() => console.warn('Reader source invalidation failed'));
    });
    return () => {
      listening = false;
      unsubscribe();
    };
  }

  imageRequestScope(mangaId: string): OnlineImageScope {
    const sourceId = mangaId.substring(0, mangaId.indexOf(':'));
    let adapter: Promise<SourceAdapter> | undefined;
    let revision: string | undefined;
    return async (page: PageDescriptor, work: (request?: RequestCancellation) => Promise<ResolvedImageSource>,
      cancellation?: RequestCancellation): Promise<ResolvedImageSource> => {
      cancellation?.throwIfCancelled();
      if (!sourceId) throw new Error('无法确定页图所属图源');
      if (!adapter || revision !== page.ruleRevision) {
        revision = page.ruleRevision;
        adapter = this.getAdapterForSource(sourceId);
      }
      const pending = adapter;
      const source = await pending.catch((error: Error) => {
        if (adapter === pending) adapter = undefined;
        throw error;
      });
      if (source instanceof LegadoSourceAdapter) {
        if (source.ruleRevision && source.ruleRevision !== page.ruleRevision) {
          throw new Error('本章图片地址来自旧图源规则，请刷新后重试');
        }
        return source.withCurrentRule(work, cancellation);
      }
      return work(cancellation);
    };
  }

  async getChapters(mangaId: string, adapter: SourceAdapter, remoteId: string): Promise<SourceChapter[]> {
    const explicitlyMapped = mangaId.substring(0, mangaId.indexOf(':')) !== adapter.sourceId;
    if (adapter instanceof LegadoSourceAdapter && (explicitlyMapped || adapter.canMatchStoredUrls())) {
      const database = libraryRuntime.getDatabase();
      if (!database) throw new Error('图源数据库暂不可用');
      const existing = await database.listStoredChapterRemoteIds(mangaId);
      return adapter.getMappedChapters(remoteId, existing, !explicitlyMapped);
    }
    return adapter.getChapters(remoteId);
  }

  async needsFreshChapterPages(mangaId: string, pages: PageDescriptor[]): Promise<boolean> {
    if (pages.some((page: PageDescriptor): boolean => isLegacyMangaDexImage(page.url)) ||
      await this.requiresCurrentGuestAccess(mangaId)) return true;
    const separator = mangaId.indexOf(':');
    if (separator <= 0 || !pages.some((page: PageDescriptor): boolean => !!page.url)) return false;
    await this.waitUntilReady();
    const sourceId = mangaId.substring(0, separator);
    const store = sourceAdapterRegistry.getRuleStore();
    let installed = await store.getActiveRule?.(sourceId);
    if (!installed) {
      const mapped = await this.findCatalogEntry(sourceId);
      if (mapped && mapped.sourceId !== sourceId) installed = await store.getActiveRule?.(mapped.sourceId);
    }
    if (!installed) return false;
    const revision = installed.revision;
    if (installed.enabled && revision && pages.some((page: PageDescriptor): boolean =>
      !!page.url && page.ruleRevision !== revision)) return true;
    const formerOrigins = installed.formerOrigins;
    if (installed.rule.contentFormat !== undefined || !formerOrigins.length) return false;
    const current = originOf(installed.rule.bookSourceUrl);
    const former = (url: string): boolean => {
      const origin = originOf(url);
      return origin !== current && formerOrigins.includes(origin);
    };
    return pages.some((page: PageDescriptor): boolean => {
      if (!page.url) return false;
      if (former(page.url)) return true;
      const headers = page.headers ?? {};
      return Object.keys(headers).some((key: string): boolean => key.toLowerCase() === 'referer' && former(headers[key]));
    });
  }

  async requiresCurrentGuestAccess(mangaId: string): Promise<boolean> {
    const separator = mangaId.indexOf(':');
    if (separator <= 0) return false;
    const address = mangaId.substring(separator + 1);
    if (kuaikanTopicId(address)) return true;
    const sourceId = mangaId.substring(0, separator);
    if (sourceId === KUAIKAN_PUBLIC_SOURCE_ID || knownGuestFormat(sourceId, address)) return true;
    const expected = mangaDotWorkId(address) ? 'mangadot-public' :
      globalComixSlug(address) ? 'globalcomix-public' : lemoonComicId(address) ? 'lemoon-public' :
      xComicWorkId(address) ? 'xcomic-public' :
      /^(?:https?:\/\/[^/]+)?\/web\/topic\/[1-9]\d*\/?$/.test(address) ? 'kuaikan-public-ssr' : '';
    if (!expected) return false;
    await this.waitUntilReady();
    const store = sourceAdapterRegistry.getRuleStore();
    const rule = await store.get(sourceId);
    if (rule) return rule.contentFormat === expected;
    const mapped = await this.findCatalogEntry(sourceId);
    return mapped !== undefined && (await store.get(mapped.sourceId))?.contentFormat === expected;
  }

  async getChapterPages(mangaId: string, chapterId: string, cancellation?: RequestCancellation): Promise<PageDescriptor[]> {
    const separator = mangaId.indexOf(':');
    const chapterPrefix = `${mangaId}#`;
    if (separator <= 0 || separator === mangaId.length - 1 ||
      !chapterId.startsWith(chapterPrefix) || chapterId.length === chapterPrefix.length) return [];
    const sourceId = mangaId.substring(0, separator);
    const adapter = await this.getAdapterForSource(sourceId);
    cancellation?.throwIfCancelled();
    const remoteId = mangaId.substring(separator + 1);
    const chapterRemoteId = chapterId.substring(chapterPrefix.length);
    if ((sourceId === KUAIKAN_PUBLIC_SOURCE_ID || kuaikanTopicId(remoteId)) &&
      !(adapter instanceof LegadoSourceAdapter && adapter.supportsKuaikanGuestAccess())) {
      throw new Error('请更新快看图源规则后重试');
    }
    const guestFormat = knownGuestFormat(sourceId, remoteId);
    if (guestFormat && !(adapter instanceof LegadoSourceAdapter && adapter.usesGuestAccess(guestFormat))) {
      throw new Error('请安装或更新官方游客图源规则后重试');
    }
    if (sourceId !== adapter.sourceId && adapter instanceof LegadoSourceAdapter) {
      return adapter.getMappedPages(remoteId, chapterRemoteId, cancellation);
    }
    return adapter.getPages(remoteId, chapterRemoteId, cancellation);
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
    const mapping = await offline.mapSource(originalSourceId, declaredName, target);
    sourceAdapterRegistry.invalidate(originalSourceId);
    return mapping;
  }

  async unmapOfflineSource(originalSourceId: string, declaredName: string): Promise<void> {
    await this.waitUntilReady();
    const offline: OfflineSourceRuntime = await this.requireOffline();
    await offline.unmapSource(originalSourceId, declaredName);
    sourceAdapterRegistry.invalidate(originalSourceId);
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
    pinned: string[] = [], onTargets?: (entries: SourceCatalogEntry[]) => void,
    cancellation?: RequestCancellation): Promise<SourceSearchOutcome[]> {
    await this.waitUntilReady();
    cancellation?.throwIfCancelled();
    const entries: SourceCatalogEntry[] = await this.catalog.list(true);
    cancellation?.throwIfCancelled();
    const targets: SourceSearchTarget[] = [];
    const unusable: SourceSearchOutcome[] = [];
    entries.sort((a: SourceCatalogEntry, b: SourceCatalogEntry): number => compareSearchSources(a, b, pinned));
    const selected = sourceIds === undefined ? entries :
      entries.filter((entry: SourceCatalogEntry): boolean => sourceIds.includes(entry.sourceId));
    onTargets?.(selected);
    for (const entry of selected) {
      cancellation?.throwIfCancelled();
      let failure: SourceSearchOutcome;
      try {
        if (!sourceAdapterRegistry.canResolve(entry)) {
          failure = { entry, items: [], error: '该来源没有可用的适配器' };
        } else {
          const adapter: SourceAdapter = await this.getAdapter(entry);
          if (adapterSupports(adapter, 'search')) {
            targets.push({ entry, adapter });
            continue;
          }
          failure = { entry, items: [], error: '该来源的适配器不支持搜索' };
        }
      } catch (error) {
        failure = { entry, items: [], error: error instanceof Error ? error.message : String(error) };
      }
      cancellation?.throwIfCancelled();
      unusable.push(failure);
      reportSourceSearchOutcome(failure, onProgress);
    }
    const outcomes: SourceSearchOutcome[] = await new GlobalSearchRuntime(4).run(targets, query, onProgress, pinned, cancellation);
    return outcomes.concat(unusable).sort((a: SourceSearchOutcome, b: SourceSearchOutcome): number =>
      compareSearchOutcomes(a, b, pinned));
  }

  async registerDefaults(): Promise<void> {
    // Built-in sources were removed; sources come solely from rule repositories or JSON import.
  }

  private async open(context: Context): Promise<void> {
    await libraryRuntime.waitUntilReady();
    const database = libraryRuntime.getDatabase();
    if (!database) throw new Error('图源数据库暂不可用');
    sourceAdapterRegistry.configure((sourceId: string, remoteIds: string[], urlPaths: string[]): Promise<Set<string>> =>
      database.findStoredMangaIds(sourceId, remoteIds, urlPaths));
    this.catalog = new ArkDataSourceCatalog(database,
      (sourceId: string): void => sourceAdapterRegistry.invalidate(sourceId));
    sourceAdapterRegistry.setRuleStore(new ArkDataLegadoRuleStore(database));
    ruleRepositoryRuntime.configure({
      store: new ArkDataRuleRepositoryStore(database),
      getCatalog: (): SourceCatalog => this.catalog,
      getRuleStore: () => sourceAdapterRegistry.getRuleStore(),
      onRuleChanged: (sourceId: string): void => {
        sourceAdapterRegistry.invalidate(sourceId);
      }
    });
    await this.registerDefaults();
  }
}

export const sourceRuntime: SourceRuntime = new SourceRuntime();
