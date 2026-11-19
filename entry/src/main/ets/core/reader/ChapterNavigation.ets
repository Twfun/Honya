import { ChapterSummary } from '../domain/Models';
import { filterExcludedScanlators } from '../library/ScanlatorFilter';
import { ChapterPrefs } from '../library/ChapterFlags';
import { arrangeChapters, filterChapters } from '../library/ChapterSort';

/**
 * Reading-order chapter navigation.
 *
 * The two repository implementations disagree about `listChapters` ordering:
 * the in-memory one returns insertion order, while the ArkData one ends with
 * `ORDER BY chapter_number DESC`. Any navigation built on raw array indexes
 * therefore means different things depending on which backend is active — and
 * on a real device it means "next" walks backwards through the series.
 *
 * So both paths (the explicit 上一话 / 下一话 buttons and the implicit advance
 * that fires when you page past the last page) ask this module for the
 * neighbour by chapter number instead of by index.
 *
 * `next` is the next chapter in reading order (higher chapter number), which is
 * what "下一话" means to a reader regardless of how the list is stored.
 */
export type ChapterDirection = 'next' | 'previous';
export type BatchDownloadMode = 'unread' | 'all';

/** Reading order: ascending chapter number, then name, then id for stability. */
export function readingOrder(chapters: ChapterSummary[]): ChapterSummary[] {
  return chapters.slice().sort((a: ChapterSummary, b: ChapterSummary): number => {
    if (a.chapterNumber !== b.chapterNumber) return a.chapterNumber - b.chapterNumber;
    if (a.name !== b.name) return a.name < b.name ? -1 : 1;
    return a.id < b.id ? -1 : (a.id > b.id ? 1 : 0);
  });
}

export function continueChapter(chapters: ChapterSummary[], savedChapterId?: string, prefs?: ChapterPrefs): ChapterSummary | undefined {
  const eligible = prefs ? filterChapters(chapters, prefs) : chapters;
  const unread: ChapterSummary[] = eligible.filter((chapter: ChapterSummary): boolean =>
    !chapter.read && (chapter.pageCount > 0 || chapter.mangaId.indexOf(':') > 0));
  const saved: ChapterSummary | undefined = unread.find((chapter: ChapterSummary): boolean => chapter.id === savedChapterId);
  return saved ?? readingOrder(unread)[0];
}

export function batchDownloadCandidates(chapters: ChapterSummary[], excludedScanlators: string[],
  mode: BatchDownloadMode): ChapterSummary[] {
  const candidates: ChapterSummary[] = filterExcludedScanlators(chapters, excludedScanlators)
    .filter((chapter: ChapterSummary): boolean => !chapter.downloaded && (mode === 'all' || !chapter.read));
  return readingOrder(candidates);
}

export function downloadAheadCandidates(chapters: ChapterSummary[], next: ChapterSummary,
  excludedScanlators: string[], prefs: ChapterPrefs, skipDuplicates: boolean, amount: number): ChapterSummary[] {
  const unread = filterExcludedScanlators(chapters, excludedScanlators)
    .filter((chapter: ChapterSummary): boolean => !chapter.read);
  const ordering: ChapterPrefs = { sortKey: prefs.sortKey, direction: 'ASC', raw: prefs.raw,
    unread: 'DISABLED', downloaded: 'DISABLED', bookmarked: 'DISABLED' };
  const ordered = prefs.sortKey === 'SOURCE' ?
    unread.filter((chapter: ChapterSummary): boolean => chapter.sourceOrder !== undefined)
      .sort((a: ChapterSummary, b: ChapterSummary): number => (b.sourceOrder ?? 0) - (a.sourceOrder ?? 0))
      .concat(readingOrder(unread.filter((chapter: ChapterSummary): boolean => chapter.sourceOrder === undefined))) :
    arrangeChapters(unread, ordering);
  const start = Math.max(0, ordered.findIndex((chapter: ChapterSummary): boolean => chapter.id === next.id));
  const remaining = ordered.slice(start);
  if (!skipDuplicates) return remaining.slice(0, amount);
  const unique = new Map<number, ChapterSummary>();
  for (const chapter of remaining) {
    const previous = unique.get(chapter.chapterNumber);
    if (!previous || chapter.id === next.id ||
      (previous.id !== next.id && previous.scanlator !== next.scanlator && chapter.scanlator === next.scanlator)) {
      unique.set(chapter.chapterNumber, chapter);
    }
  }
  return Array.from(unique.values()).slice(0, amount);
}

export function readerChapterCandidates(chapters: ChapterSummary[], selectedId: string, excludedScanlators: string[],
  skipRead: boolean, prefs?: ChapterPrefs, skipDuplicates: boolean = false): ChapterSummary[] {
  const scanlatorMatches = filterExcludedScanlators(chapters, excludedScanlators);
  const readMatches = skipRead ? scanlatorMatches.filter((chapter: ChapterSummary): boolean => !chapter.read) :
    scanlatorMatches;
  const candidates = prefs ? filterChapters(readMatches, prefs) : readMatches;
  const selected = chapters.find((chapter: ChapterSummary): boolean => chapter.id === selectedId);
  if (!selected) return candidates;
  const anchored = candidates.some((chapter: ChapterSummary): boolean => chapter.id === selectedId) ? candidates :
    candidates.concat([selected]);
  if (!skipDuplicates) return anchored;
  const unique = new Map<number, ChapterSummary>();
  for (const chapter of readingOrder(anchored)) {
    const previous = unique.get(chapter.chapterNumber);
    if (!previous || chapter.id === selectedId || (previous.id !== selectedId &&
      previous.scanlator !== selected.scanlator && chapter.scanlator === selected.scanlator)) {
      unique.set(chapter.chapterNumber, chapter);
    }
  }
  return Array.from(unique.values());
}

/**
 * The neighbour of `currentId` in reading order, or undefined at the ends.
 * Unknown `currentId` yields undefined rather than guessing: a chapter that is
 * not in the list has no position, and jumping somewhere arbitrary would look
 * like a wrong chapter.
 */
export function adjacentChapterId(chapters: ChapterSummary[], currentId: string,
  direction: ChapterDirection): string | undefined {
  const ordered: ChapterSummary[] = readingOrder(chapters);
  const index: number = ordered.findIndex((item: ChapterSummary): boolean => item.id === currentId);
  if (index < 0) return undefined;
  const target: number = direction === 'next' ? index + 1 : index - 1;
  if (target < 0 || target >= ordered.length) return undefined;
  return ordered[target].id;
}

/** Whether an explicit button for `direction` should be enabled. */
export function hasAdjacentChapter(chapters: ChapterSummary[], currentId: string,
  direction: ChapterDirection): boolean {
  return adjacentChapterId(chapters, currentId, direction) !== undefined;
}
