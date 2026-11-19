import { MangaSummary, OfflineSource, SourceMapping } from '../domain/Models';
import { LibraryRepository } from '../library/LibraryRepository';
import { SourceCatalog, SourceCatalogEntry } from './SourceCatalog';

/**
 * Design §10.2 step 5: 未匹配源保留原 ID/URL/名称为离线书架条目，不丢弃收藏；
 * 用户后来可手动映射源。
 *
 * Restored manga keep the backup's original Long source id inside their id, so
 * chapters, pages, progress and history stay attached no matter what. This
 * runtime detects which of those source ids are not in the local catalogue and
 * records the user's manual binding, without ever rewriting ids.
 *
 * Scope of a mapping (deliberately narrow, and stated in the UI): it redirects
 * the SOURCE lookup only. The remote id is preserved as-is, so a mapping is only
 * useful when the target source can still resolve that remote id — we never
 * pretend a foreign remote id is valid, and a failing lookup surfaces as a
 * normal adapter error.
 */
export class OfflineSourceRuntime {
  private readonly repository: LibraryRepository;
  private readonly catalog: SourceCatalog;

  constructor(repository: LibraryRepository, catalog: SourceCatalog) {
    this.repository = repository;
    this.catalog = catalog;
  }

  /** Library source ids with no catalogue entry, with their shelf footprint. */
  async scan(): Promise<OfflineSource[]> {
    // Only shelf entries count. Browsing a source creates a non-favorite manga row
    // purely so chapter writes satisfy their foreign key; treating that as an
    // offline library would offer the user a mapping they never needed.
    const library: MangaSummary[] = await this.repository.listManga(undefined, undefined, true);
    const entries: SourceCatalogEntry[] = await this.catalog.list();
    const online: Map<string, boolean> = new Map<string, boolean>();
    for (let i: number = 0; i < entries.length; i++) online.set(entries[i].sourceId, true);
    const mappings: SourceMapping[] = await this.repository.listSourceMappings();
    const mapped: Map<string, SourceMapping> = new Map<string, SourceMapping>();
    for (let i: number = 0; i < mappings.length; i++) mapped.set(mappings[i].originalSourceId, mappings[i]);

    const counts: Map<string, number> = new Map<string, number>();
    const order: string[] = [];
    for (let i: number = 0; i < library.length; i++) {
      const sourceId: string = library[i].sourceId;
      // Local-only rows carry no source id at all; they are not "offline".
      if (sourceId.length === 0) continue;
      if (online.has(sourceId)) continue;
      if (!counts.has(sourceId)) {
        counts.set(sourceId, 0);
        order.push(sourceId);
      }
      counts.set(sourceId, (counts.get(sourceId) ?? 0) + 1);
    }

    const rows: OfflineSource[] = [];
    for (let i: number = 0; i < order.length; i++) {
      const sourceId: string = order[i];
      const mapping: SourceMapping | undefined = mapped.get(sourceId);
      rows.push({
        sourceId: sourceId,
        declaredName: mapping ? mapping.declaredName : '',
        mangaCount: counts.get(sourceId) ?? 0,
        mappedSourceId: mapping ? mapping.mappedSourceId : '',
        mappedName: mapping ? mapping.mappedName : ''
      });
    }
    rows.sort((a: OfflineSource, b: OfflineSource): number => {
      if (a.mangaCount !== b.mangaCount) return b.mangaCount - a.mangaCount;
      return a.sourceId < b.sourceId ? -1 : a.sourceId > b.sourceId ? 1 : 0;
    });
    return rows;
  }

  /** Records (or replaces) the user's binding for one offline source. */
  async mapSource(originalSourceId: string, declaredName: string, target: SourceCatalogEntry): Promise<SourceMapping> {
    if (originalSourceId.length === 0) throw new Error('原来源 ID 为空，无法建立映射');
    if (target.sourceId === originalSourceId) throw new Error('目标来源与原来源相同，无需映射');
    const mapping: SourceMapping = {
      originalSourceId: originalSourceId,
      declaredName: declaredName,
      mappedSourceId: target.sourceId,
      mappedName: target.name,
      updatedAt: Date.now()
    };
    await this.repository.saveSourceMapping(mapping);
    return mapping;
  }

  /** Drops the binding but keeps the offline entries on the shelf. */
  async unmapSource(originalSourceId: string, declaredName: string = ''): Promise<void> {
    if (declaredName.length === 0) {
      await this.repository.removeSourceMapping(originalSourceId);
      return;
    }
    const cleared: SourceMapping = {
      originalSourceId: originalSourceId,
      declaredName: declaredName,
      mappedSourceId: '',
      mappedName: '',
      updatedAt: Date.now()
    };
    await this.repository.saveSourceMapping(cleared);
  }

  /**
   * The source id that lookups should actually use: the mapped one when the user
   * bound it and the target is still in the catalogue, otherwise the original.
   * A mapping whose target disappeared is ignored rather than throwing, so a
   * removed extension degrades to "offline" instead of breaking the shelf.
   */
  async effectiveSourceId(originalSourceId: string): Promise<string> {
    const mapping: SourceMapping | undefined = await this.repository.getSourceMapping(originalSourceId);
    if (!mapping || mapping.mappedSourceId.length === 0) return originalSourceId;
    const entries: SourceCatalogEntry[] = await this.catalog.list();
    for (let i: number = 0; i < entries.length; i++) {
      if (entries[i].sourceId === mapping.mappedSourceId) return mapping.mappedSourceId;
    }
    return originalSourceId;
  }

  /** Catalogue entry to serve `originalSourceId`, following the mapping if any. */
  async resolveEntry(originalSourceId: string): Promise<SourceCatalogEntry | undefined> {
    const effective: string = await this.effectiveSourceId(originalSourceId);
    const entries: SourceCatalogEntry[] = await this.catalog.list();
    for (let i: number = 0; i < entries.length; i++) {
      if (entries[i].sourceId === effective) return entries[i];
    }
    return undefined;
  }

  /** Whether any mapping exists for this id (used to label rows in the UI). */
  async isMapped(originalSourceId: string): Promise<boolean> {
    const mapping: SourceMapping | undefined = await this.repository.getSourceMapping(originalSourceId);
    return mapping !== undefined && mapping.mappedSourceId.length > 0;
  }
}
