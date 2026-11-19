import { ChapterSummary, PageDescriptor } from '../domain/Models';
import { LibraryRepository } from '../library/LibraryRepository';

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

export async function refreshChapterPages(repository: LibraryRepository, chapter: ChapterSummary,
  pages: PageDescriptor[]): Promise<ChapterSummary> {
  if (pages.length === 0) throw new Error('来源未返回本章图片地址');
  return storeChapterPages(repository, chapter, pages);
}

/** Persist refreshed pages without resetting reading state or losing valid downloads. */
export async function storeChapterPages(repository: LibraryRepository, chapter: ChapterSummary, pages: PageDescriptor[]): Promise<ChapterSummary> {
  validateChapterPages(pages);
  return repository.runInTransaction<ChapterSummary>(async (): Promise<ChapterSummary> => {
    const chapters = await repository.listChapters(chapter.mangaId);
    const current = chapters.find((item: ChapterSummary): boolean => item.id === chapter.id) ?? chapter;
    const savedPages = await repository.listPages(chapter.id);
    const merged: PageDescriptor[] = [];
    for (const page of pages) {
      const previous = savedPages.find((item: PageDescriptor): boolean => item.index === page.index &&
        item.url === page.url && matchingHeaders(item.headers, page.headers));
      merged.push({ index: page.index, url: page.url, headers: page.headers,
        localUri: page.localUri ?? previous?.localUri });
    }
    const localPages = merged.filter((page: PageDescriptor): boolean => (page.localUri ?? '').length > 0).length;
    const saved: ChapterSummary = {
      id: chapter.id, mangaId: chapter.mangaId, name: chapter.name, chapterNumber: chapter.chapterNumber,
      read: current.read, bookmark: current.bookmark, dateFetch: current.dateFetch, dateUpload: current.dateUpload,
      sourceOrder: current.sourceOrder, scanlator: current.scanlator,
      downloaded: merged.length > 0 && localPages === merged.length,
      pageCount: merged.length
    };
    // Parent chapter must exist before page rows can satisfy their foreign key.
    await repository.saveChapter(saved);
    await repository.clearChapterPages(chapter.id);
    for (const page of merged) await repository.savePage(chapter.id, page);
    await repository.reconcileCompletedDownloads(chapter.id, localPages, merged.length);
    const progress = await repository.getProgress(chapter.mangaId);
    if (progress && progress.chapterId === chapter.id) {
      const lastIndex: number = Math.max(0, merged.length - 1);
      const pageIndex: number = Math.min(lastIndex, Math.max(0, Number.isFinite(progress.pageIndex) ? Math.floor(progress.pageIndex) : 0));
      if (pageIndex !== progress.pageIndex || merged.length === 0) {
        await repository.saveProgress({ mangaId: progress.mangaId, chapterId: progress.chapterId,
          pageIndex: pageIndex, scrollRatio: 0, updatedAt: progress.updatedAt });
      }
    }
    return saved;
  });
}
