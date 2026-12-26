import { ChapterSummary, PageDescriptor } from '../domain/Models';
import { LibraryRepository } from '../library/LibraryRepository';
import { keepsMangaDexPage } from '../source/rules/MangaDexPublic';

class ChapterPageRefreshState {
  active: number = 0;
  issued: number = 0;
  saved: number = 0;
  writes: Promise<void> = Promise.resolve();
}

const chapterPageRefreshes = new Map<string, ChapterPageRefreshState>();

export async function withChapterPageRefresh<T>(chapterId: string, load: () => Promise<PageDescriptor[]>,
  apply: (pages: PageDescriptor[], isCurrent: boolean) => Promise<T>): Promise<T> {
  const state = chapterPageRefreshes.get(chapterId) ?? new ChapterPageRefreshState();
  chapterPageRefreshes.set(chapterId, state);
  const order = ++state.issued;
  state.active++;
  try {
    const pages = await load();
    const pending = state.writes.then(async (): Promise<T> => {
      const isCurrent = order > state.saved;
      const result = await apply(pages, isCurrent);
      if (isCurrent && result !== undefined) state.saved = order;
      return result;
    });
    state.writes = pending.then(() => {}, () => {});
    return await pending;
  } finally {
    if (--state.active === 0) chapterPageRefreshes.delete(chapterId);
  }
}

function validateChapterPages(pages: PageDescriptor[]): void {
  const indexes: Set<number> = new Set<number>();
  for (const page of pages) {
    if (!Number.isInteger(page.index) || page.index < 0 || page.index >= pages.length || indexes.has(page.index) || page.url.trim().length === 0) {
      throw new Error('章节页面列表无效：页码必须连续且唯一，图片地址不能为空');
    }
    indexes.add(page.index);
  }
}

export async function storeChapterPagesIfMissing(repository: LibraryRepository, chapterId: string,
  pages: PageDescriptor[]): Promise<PageDescriptor[]> {
  validateChapterPages(pages);
  return repository.saveChapterPagesIfMissing(chapterId, pages);
}

function matchingHeaders(left: Record<string, string> = {}, right: Record<string, string> = {}): boolean {
  const remaining = new Map<string, string>();
  for (const key of Object.keys(right)) {
    const name = key.toLowerCase();
    if (remaining.has(name)) return false;
    remaining.set(name, right[key]);
  }
  for (const key of Object.keys(left)) {
    const name = key.toLowerCase();
    if (remaining.get(name) !== left[key]) return false;
    remaining.delete(name);
  }
  return remaining.size === 0;
}

export function samePageRequest(left: PageDescriptor, right: PageDescriptor): boolean {
  return left.url === right.url && matchingHeaders(left.headers, right.headers);
}

export async function storeCurrentChapterPages(repository: LibraryRepository, chapter: ChapterSummary,
  current: PageDescriptor[]): Promise<PageDescriptor[]> {
  if (current.length === 0) throw new Error('来源未返回本章图片地址');
  const cached = await repository.listPages(chapter.id);
  const stored = cached.length > 0 ? cached : await storeChapterPagesIfMissing(repository, chapter.id, current);
  if (stored.length === current.length && stored.every((page: PageDescriptor, index: number): boolean => {
    const latest = current[index];
    return page.index === latest.index && page.ruleRevision === latest.ruleRevision && samePageRequest(page, latest);
  })) return stored;
  await refreshChapterPages(repository, chapter, current);
  return repository.listPages(chapter.id);
}

export async function refreshChapterPages(repository: LibraryRepository, chapter: ChapterSummary,
  pages: PageDescriptor[]): Promise<ChapterSummary> {
  if (pages.length === 0) throw new Error('来源未返回本章图片地址');
  return storeChapterPages(repository, chapter, pages);
}

/** Persist refreshed pages without resetting reading state or losing valid downloads. */
export async function storeChapterPages(repository: LibraryRepository, chapter: ChapterSummary, pages: PageDescriptor[]): Promise<ChapterSummary> {
  validateChapterPages(pages);
  return repository.runInTransaction<ChapterSummary>(async (writer: LibraryRepository): Promise<ChapterSummary> => {
    const chapters = await writer.listChapters(chapter.mangaId);
    const current = chapters.find((item: ChapterSummary): boolean => item.id === chapter.id) ?? chapter;
    const savedPages = new Map<number, PageDescriptor>();
    for (const page of await writer.listPages(chapter.id)) savedPages.set(page.index, page);
    const merged: PageDescriptor[] = [];
    for (const page of pages) {
      const previous = savedPages.get(page.index);
      const matched = previous !== undefined && (samePageRequest(previous, page) || keepsMangaDexPage(previous.url, page.url));
      merged.push({ index: page.index, url: page.url, headers: page.headers, ruleRevision: page.ruleRevision,
        localUri: page.localUri ?? (matched ? previous?.localUri : undefined) });
    }
    const localPages = merged.filter((page: PageDescriptor): boolean => (page.localUri ?? '').length > 0).length;
    const saved: ChapterSummary = {
      id: chapter.id, mangaId: chapter.mangaId, name: current.name, chapterNumber: current.chapterNumber,
      read: current.read, bookmark: current.bookmark, dateFetch: current.dateFetch, dateUpload: current.dateUpload,
      sourceOrder: current.sourceOrder, scanlator: current.scanlator,
      downloaded: merged.length > 0 && localPages === merged.length,
      pageCount: merged.length
    };
    // Parent chapter must exist before page rows can satisfy their foreign key.
    await writer.saveChapter(saved);
    const revision = pages[0]?.ruleRevision;
    if (revision) await writer.assertChapterPageRule?.(chapter.id, revision);
    await writer.clearChapterPages(chapter.id);
    for (const page of merged) await writer.savePage(chapter.id, page);
    await writer.reconcileCompletedDownloads(chapter.id, localPages, merged.length);
    const progress = await writer.getProgress(chapter.mangaId);
    if (progress && progress.chapterId === chapter.id) {
      const lastIndex: number = Math.max(0, merged.length - 1);
      const pageIndex: number = Math.min(lastIndex, Math.max(0, Number.isFinite(progress.pageIndex) ? Math.floor(progress.pageIndex) : 0));
      if (pageIndex !== progress.pageIndex || merged.length === 0) {
        await writer.saveProgress({ mangaId: progress.mangaId, chapterId: progress.chapterId,
          pageIndex: pageIndex, scrollRatio: 0, updatedAt: progress.updatedAt });
      }
    }
    return saved;
  });
}
