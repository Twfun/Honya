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
 * neighbour by reading order instead of by the repository array index.
 *
 * `next` is the next chapter in reading order, which is
 * what "下一话" means to a reader regardless of how the list is stored.
 */
export type ChapterDirection = 'next' | 'previous';
export type BatchDownloadMode = 'unread' | 'all';

export function webtoonEpisodeNumber(chapterId: string): number | undefined {
  const match = /#https:\/\/www\.webtoons\.com\/[^?#]+\/viewer\?(?:[^&#]+&)*episode_no=([1-9]\d*)(?:&|$)/.exec(chapterId);
  const episode = Number(match?.[1]);
  return Number.isSafeInteger(episode) ? episode : undefined;
}

export function readingOrder(chapters: ChapterSummary[]): ChapterSummary[] {
  return chapters.slice().sort((a: ChapterSummary, b: ChapterSummary): number => {
    const order = (webtoonEpisodeNumber(a.id) ?? a.chapterNumber) - (webtoonEpisodeNumber(b.id) ?? b.chapterNumber);
    if (order !== 0) return order;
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
  mode: BatchDownloadMode, includeDownloaded: boolean = false): ChapterSummary[] {
  const candidates: ChapterSummary[] = filterExcludedScanlators(chapters, excludedScanlators)
    .filter((chapter: ChapterSummary): boolean => (includeDownloaded || !chapter.downloaded) && (mode === 'all' || !chapter.read));
  return readingOrder(candidates);
}

export function downloadAheadCandidates(chapters: ChapterSummary[], next: ChapterSummary,
  excludedScanlators: string[], prefs: ChapterPrefs, skipDuplicates: boolean, amount: number): ChapterSummary[] {
  const eligible = filterExcludedScanlators(chapters, excludedScanlators);
  const ordering: ChapterPrefs = { sortKey: prefs.sortKey, direction: 'ASC', raw: prefs.raw,
    unread: 'DISABLED', downloaded: 'DISABLED', bookmarked: 'DISABLED' };
  const ordered = webtoonEpisodeNumber(next.id) !== undefined ? readingOrder(eligible) : prefs.sortKey === 'SOURCE' ?
    eligible.filter((chapter: ChapterSummary): boolean => chapter.sourceOrder !== undefined)
      .sort((a: ChapterSummary, b: ChapterSummary): number => (b.sourceOrder ?? 0) - (a.sourceOrder ?? 0))
      .concat(readingOrder(eligible.filter((chapter: ChapterSummary): boolean => chapter.sourceOrder === undefined))) :
    arrangeChapters(eligible, ordering);
  const start = ordered.findIndex((chapter: ChapterSummary): boolean => chapter.id === next.id);
  if (start < 0 || amount <= 0) return [];
  const remaining = ordered.slice(start).filter((chapter: ChapterSummary): boolean => !chapter.read);
  if (!skipDuplicates) return remaining.slice(0, amount);
  const unique = new Map<number, ChapterSummary>();
  for (const chapter of remaining) {
    const number = webtoonEpisodeNumber(chapter.id) ?? chapter.chapterNumber;
    const previous = unique.get(number);
    if (!previous || chapter.id === next.id ||
      (previous.id !== next.id && previous.scanlator !== next.scanlator && chapter.scanlator === next.scanlator)) {
      unique.set(number, chapter);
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
    const number = webtoonEpisodeNumber(chapter.id) ?? chapter.chapterNumber;
    const previous = unique.get(number);
    if (!previous || chapter.id === selectedId || (previous.id !== selectedId &&
      previous.scanlator !== selected.scanlator && chapter.scanlator === selected.scanlator)) {
      unique.set(number, chapter);
    }
  }
  return Array.from(unique.values());
}

export class ChapterOrder {
  readonly chapters: ChapterSummary[];
  readonly positions: Map<string, number> = new Map();

  constructor(chapters: ChapterSummary[]) {
    this.chapters = readingOrder(chapters);
    this.chapters.forEach((chapter: ChapterSummary, index: number) => {
      this.positions.set(chapter.id, index);
    });
  }

  numberOf(chapterId: string): number {
    return webtoonEpisodeNumber(chapterId) ?? this.chapters[this.positions.get(chapterId) ?? -1]?.chapterNumber ?? -1;
  }
}

/**
 * The neighbour of `currentId` in reading order, or undefined at the ends.
 * Unknown `currentId` yields undefined rather than guessing: a chapter that is
 * not in the list has no position, and jumping somewhere arbitrary would look
 * like a wrong chapter.
 */
export function adjacentChapterId(chapters: ChapterSummary[] | ChapterOrder, currentId: string,
  direction: ChapterDirection): string | undefined {
  const order = chapters instanceof ChapterOrder ? chapters : new ChapterOrder(chapters);
  const index = order.positions.get(currentId) ?? -1;
  if (index < 0) return undefined;
  const target: number = direction === 'next' ? index + 1 : index - 1;
  return order.chapters[target]?.id;
}

/** Whether an explicit button for `direction` should be enabled. */
export function hasAdjacentChapter(chapters: ChapterSummary[] | ChapterOrder, currentId: string,
  direction: ChapterDirection): boolean {
  return adjacentChapterId(chapters, currentId, direction) !== undefined;
}
