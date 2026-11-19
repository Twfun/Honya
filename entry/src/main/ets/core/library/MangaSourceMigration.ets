import { ChapterSummary, MangaSummary } from '../domain/Models';
import { LibraryRepository } from './LibraryRepository';

function countChaptersByNumber(chapters: ChapterSummary[]): Map<number, number> {
  const counts: Map<number, number> = new Map<number, number>();
  for (const chapter of chapters) {
    const number = chapter.chapterNumber;
    if (Number.isFinite(number) && number >= 0) counts.set(number, (counts.get(number) ?? 0) + 1);
  }
  return counts;
}

export interface MangaMigrationOptions {
  readonly chapters: boolean;
  readonly categories: boolean;
  readonly notes: boolean;
  readonly cover?: boolean;
  readonly replace: boolean;
}

export async function copyMangaReadingState(repository: LibraryRepository, originId: string, targetId: string,
  targetChapterIds: string[], options: MangaMigrationOptions = {
    chapters: true, categories: true, notes: false, replace: false
  }): Promise<number> {
  if (originId === targetId || targetChapterIds.length === 0) throw new Error('请选择有章节的其他作品');
  return repository.runInTransaction<number>(async (): Promise<number> => {
    const manga = await repository.listManga();
    const origin = manga.find((item: MangaSummary): boolean => item.id === originId);
    const target = manga.find((item: MangaSummary): boolean => item.id === targetId);
    if (!origin || !origin.favorite || !target || !target.sourceId) throw new Error('原书架作品或目标作品已不可用');

    const catalog = new Set<string>(targetChapterIds);
    const targetChapters = (await repository.listChapters(targetId)).filter(
      (chapter: ChapterSummary): boolean => catalog.has(chapter.id));
    if (targetChapters.length === 0) throw new Error('目标作品暂无可用章节');
    let changed: number = 0;
    if (options.chapters) {
      const originChapters = await repository.listChapters(originId);
      const originCounts = countChaptersByNumber(originChapters);
      const targetCounts = countChaptersByNumber(targetChapters);
      const matches: Map<number, ChapterSummary> = new Map<number, ChapterSummary>();
      for (const chapter of originChapters) {
        if (originCounts.get(chapter.chapterNumber) === 1) matches.set(chapter.chapterNumber, chapter);
      }

      for (const chapter of targetChapters) {
        const previous = matches.get(chapter.chapterNumber);
        if (!previous || targetCounts.get(chapter.chapterNumber) !== 1) continue;
        const copyRead = previous.read && !chapter.read;
        const copyBookmark = previous.bookmark === true && chapter.bookmark !== true;
        if (copyRead) await repository.markChapterRead(chapter.id, true);
        if (copyBookmark) await repository.markChapterBookmarked(chapter.id, true);
        if (copyRead || copyBookmark) changed++;
      }
    }

    if (!target.favorite) {
      await repository.saveManga({
        id: target.id, sourceId: target.sourceId, title: target.title, coverUri: target.coverUri,
        favorite: true, unreadCount: target.unreadCount, backupDetails: target.backupDetails
      });
    }
    if (options.categories) {
      const targetCategories = await repository.listMangaCategoryIds(targetId);
      const addedCategories = (await repository.listMangaCategoryIds(originId)).filter(
        (categoryId: string): boolean => !targetCategories.includes(categoryId));
      if (addedCategories.length > 0) {
        await repository.setMangaCategories(targetId, targetCategories.concat(addedCategories));
      }
    }
    if (options.cover && origin.customCoverUri) {
      await repository.setMangaCustomCover(targetId, origin.customCoverUri);
    }
    if (options.notes) {
      const notes: string = await repository.getMangaNotes(originId);
      if (notes.trim().length > 0) await repository.saveMangaNotes(targetId, notes);
    }
    if (options.replace) {
      await repository.saveManga({
        id: origin.id, sourceId: origin.sourceId, title: origin.title, coverUri: origin.coverUri,
        favorite: false, unreadCount: origin.unreadCount, backupDetails: origin.backupDetails
      });
    }
    return changed;
  });
}
