import { SourceCatalogEntry } from './SourceCatalog';
import { SourceAdapter, SourceMangaResult } from './SourceAdapterContracts';
import type { RequestCancellation } from './rules/LegadoHttp';

export interface SourceSearchTarget {
  readonly entry: SourceCatalogEntry;
  readonly adapter: SourceAdapter;
}

export interface SourceSearchOutcome {
  readonly entry: SourceCatalogEntry;
  readonly items: SourceMangaResult[];
  readonly error: string;
}

export function compareSearchSources(a: SourceCatalogEntry, b: SourceCatalogEntry, pinned: string[]): number {
  const pinOrder: number = Number(pinned.includes(b.sourceId)) - Number(pinned.includes(a.sourceId));
  if (pinOrder !== 0) return pinOrder;
  const nameA: string = `${a.name.toLowerCase()} (${a.lang})`;
  const nameB: string = `${b.name.toLowerCase()} (${b.lang})`;
  if (nameA !== nameB) return nameA < nameB ? -1 : 1;
  return a.sourceId < b.sourceId ? -1 : a.sourceId > b.sourceId ? 1 : 0;
}

export function compareSearchOutcomes(a: SourceSearchOutcome, b: SourceSearchOutcome, pinned: string[]): number {
  const resultOrder: number = Number(b.items.length > 0) - Number(a.items.length > 0);
  return resultOrder !== 0 ? resultOrder : compareSearchSources(a.entry, b.entry, pinned);
}

export function reportSourceSearchOutcome(outcome: SourceSearchOutcome,
  onProgress?: (outcome: SourceSearchOutcome) => void): void {
  if (!onProgress) return;
  try { onProgress(outcome); } catch (_) { /* An observer must not stop a search worker. */ }
}

/**
 * Mihon's cross-source search: query every enabled source through a bounded worker pool and report
 * each source separately, so one broken source cannot hide the results of the others.
 */
export class GlobalSearchRuntime {
  private readonly concurrency: number;

  constructor(concurrency: number) {
    this.concurrency = concurrency < 1 ? 1 : concurrency;
  }

  async run(targets: SourceSearchTarget[], query: string,
    onProgress?: (outcome: SourceSearchOutcome) => void, pinned: string[] = [],
    cancellation?: RequestCancellation): Promise<SourceSearchOutcome[]> {
    const outcomes: SourceSearchOutcome[] = targets.map((target: SourceSearchTarget): SourceSearchOutcome => ({
      entry: target.entry,
      items: [],
      error: ''
    }));
    let cursor: number = 0;
    const worker = async (): Promise<void> => {
      while (cursor < targets.length && !cancellation?.cancelled) {
        const index: number = cursor;
        cursor++;
        const target: SourceSearchTarget = targets[index];
        try {
          const page = await target.adapter.search(query, 1, cancellation);
          outcomes[index] = { entry: target.entry, items: page.items, error: '' };
        } catch (error) {
          outcomes[index] = { entry: target.entry, items: [], error: error instanceof Error ? error.message : String(error) };
        }
        if (!cancellation?.cancelled) reportSourceSearchOutcome(outcomes[index], onProgress);
      }
    };
    const workers: Array<Promise<void>> = [];
    const workerCount: number = Math.min(this.concurrency, targets.length);
    for (let index: number = 0; index < workerCount; index++) workers.push(worker());
    await Promise.all(workers);
    cancellation?.throwIfCancelled();
    return outcomes.sort((a: SourceSearchOutcome, b: SourceSearchOutcome): number => compareSearchOutcomes(a, b, pinned));
  }
}
