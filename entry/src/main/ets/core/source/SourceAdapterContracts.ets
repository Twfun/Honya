import { PageDescriptor } from '../domain/Models';
import type { RequestCancellation } from './rules/LegadoHttp';

export type SourceCapability = 'search' | 'details' | 'chapters' | 'pages' | 'explore' | 'searchPagination';

export interface SourceMangaResult {
  readonly remoteId: string;
  readonly sourceId: string;
  readonly title: string;
  readonly author?: string;
  readonly coverUri?: string;
  readonly detailUrl?: string;
}

export interface SourceMangaDetails {
  readonly remoteId: string;
  readonly sourceId: string;
  readonly title: string;
  readonly author?: string;
  readonly artist?: string;
  readonly description?: string;
  readonly aliases?: string[];
  readonly coverUri?: string;
  readonly detailUrl?: string;
  readonly status?: string;
  readonly genres?: string[];
}

export interface SourceChapter {
  readonly remoteId: string;
  readonly name: string;
  readonly chapterNumber: number;
  readonly url?: string;
  readonly dateUploaded?: number;
  readonly scanlator?: string;
}

export interface SourceMangaPage {
  readonly items: SourceMangaResult[];
  readonly hasNextPage: boolean;
}

export interface SourceExploreCategory {
  readonly id: string;
  readonly name: string;
}

/** Full fetch contract for a catalogue source. Every stage reports its own capability so the UI never pretends. */
export interface SourceAdapter {
  readonly sourceId: string;
  readonly capabilities: SourceCapability[];
  search(query: string, page: number, cancellation?: RequestCancellation): Promise<SourceMangaPage>;
  resolveDetailsUrl?(remoteId: string): string;
  getDetails(remoteId: string): Promise<SourceMangaDetails>;
  getChapters(remoteId: string): Promise<SourceChapter[]>;
  getPages(remoteId: string, chapterRemoteId: string, cancellation?: RequestCancellation): Promise<PageDescriptor[]>;
  listExploreCategories(): Promise<SourceExploreCategory[]>;
  getExplore(categoryId: string, page: number, cancellation?: RequestCancellation): Promise<SourceMangaPage>;
}

export function adapterSupports(adapter: SourceAdapter, capability: SourceCapability): boolean {
  return adapter.capabilities.includes(capability);
}
