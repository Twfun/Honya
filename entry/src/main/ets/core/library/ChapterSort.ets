import { ChapterSummary } from '../domain/Models';
import { CHAPTER_SORT_OPTIONS, ChapterPrefs, ChapterSortKey, TriState } from './ChapterFlags';

/**
 * Chapter list ordering and filtering, mirroring Mihon's
 * `ChapterFilter.applyFilters` + `ChapterSort.getChapterSort`.
 *
 * Verified against mihon-main/domain/src/main/java/tachiyomi/domain/chapter/service/ChapterSort.kt:
 *   CHAPTER_SORTING_SOURCE      -> sourceOrder
 *   CHAPTER_SORTING_NUMBER      -> chapterNumber
 *   CHAPTER_SORTING_UPLOAD_DATE -> dateUpload
 *   CHAPTER_SORTING_ALPHABET    -> name (collator compare)
 * and mihon-main/app/src/main/java/eu/kanade/domain/chapter/model/ChapterFilter.kt
 * which filters first, then sorts.
 *
 * Two honest differences from upstream, both forced by this app's data:
 *
 * 1. SOURCE order uses the local `sourceOrder` ordinal captured from the
 *    source's own listing order (upstream `SyncChaptersWithSource:
 *    .copy(sourceOrder = i.toLong())`). This app only recently started storing
 *    it, so rows written before that column existed have no ordinal. Rather
 *    than pretending they are 0 and scrambling them to the front, the
 *    comparator falls back to reading order (chapterNumber ascending) for
 *    missing values, then to the row's position. A stable, explained fallback
 *    beats a wrong-looking list.
 *
 * 2. UPLOAD_DATE sorts on the numeric value of `dateUpload`. That column is
 *    also only populated for newly-synced chapters; when every row is missing
 *    it the comparator degrades to reading order instead of returning noise.
 *
 * The direction applies to the PRIMARY key only. Title is the final tie-break
 * and always ascending — the same asymmetry upstream has
 * (`.let { if (ascending) it else it.reversed() }.thenComparator(sortAlphabetically)`),
 * so descending order still lists equal-valued chapters alphabetically.
 */

/** Reading order: chapterNumber ascending, then name, then id. Never mutates input. */
export function readingOrder(chapters: ChapterSummary[]): ChapterSummary[] {
  return chapters.slice().sort((a: ChapterSummary, b: ChapterSummary): number => {
    const byNumber: number = a.chapterNumber - b.chapterNumber;
    if (byNumber !== 0) return byNumber;
    const byName: number = compareText(a.name, b.name);
    if (byName !== 0) return byName;
    return a.id === b.id ? 0 : (a.id < b.id ? -1 : 1);
  });
}

function compareText(a: string, b: string): number {
  const left: string = (a ?? '').toLowerCase();
  const right: string = (b ?? '').toLowerCase();
  if (left === right) return 0;
  return left < right ? -1 : 1;
}

/** Parses a decimal millisecond string; blank/junk/zero mean "no value". */
export function uploadTimestamp(chapter: ChapterSummary): number | undefined {
  const text: string = (chapter.dateUpload ?? '').trim();
  if (text.length === 0 || !/^[0-9]+$/.test(text)) return undefined;
  const value: number = Number.parseInt(text, 10);
  return Number.isFinite(value) && value > 0 ? value : undefined;
}

/**
 * Applies one TriState to a boolean fact.
 *
 * Careful with the unread dimension: upstream `Manga.unreadFilter` maps
 * CHAPTER_SHOW_UNREAD to `TriState.ENABLED_IS`, but ChapterFilter then tests
 * `!it.read` for ENABLED_IS. So the flag names the *filter*, while the TriState
 * names the *predicate*, and the predicate here is "is unread" — hence callers
 * pass `!chapter.read`, not `chapter.read`. Getting this backwards silently
 * inverts the whole toggle.
 */
function keepsTriState(state: TriState, actual: boolean): boolean {
  if (state === 'ENABLED_IS') return actual;
  if (state === 'ENABLED_NOT') return !actual;
  return true;
}

/** The three independent TriState filters, in upstream's evaluation order. */
export function filterChapters(chapters: ChapterSummary[], prefs: ChapterPrefs): ChapterSummary[] {
  return chapters.filter((chapter: ChapterSummary): boolean => {
    if (!keepsTriState(prefs.unread, !chapter.read)) return false;
    if (!keepsTriState(prefs.downloaded, chapter.downloaded)) return false;
    if (!keepsTriState(prefs.bookmarked, chapter.bookmark === true)) return false;
    return true;
  });
}

/**
 * Rows without a source ordinal sort as if they were listed after the ones that
 * have one, in reading order. Returns undefined when no row carries an ordinal.
 */
function sourceOrderIndex(chapters: ChapterSummary[]): Map<string, number> {
  const map: Map<string, number> = new Map<string, number>();
  const ordered: ChapterSummary[] = readingOrder(chapters);
  for (let index: number = 0; index < ordered.length; index++) {
    const value: number | undefined = ordered[index].sourceOrder;
    if (value !== undefined && Number.isFinite(value)) map.set(ordered[index].id, value);
  }
  return map;
}

function primaryValue(
  chapter: ChapterSummary,
  key: ChapterSortKey,
  ordinal: Map<string, number>,
  fallbackRank: number
): number {
  if (key === 'NUMBER') return chapter.chapterNumber;
  if (key === 'SOURCE') {
    const known: number | undefined = ordinal.get(chapter.id);
    // Missing ordinals get a large base so they land after real ones, keeping
    // reading order among themselves via the small reading-order component.
    return known !== undefined ? known : 1e9 + fallbackRank;
  }
  if (key === 'UPLOAD_DATE') {
    const stamp: number | undefined = uploadTimestamp(chapter);
    // Same "no data sorts last, in reading order" rule as SOURCE.
    return stamp !== undefined ? stamp : 1e15 + fallbackRank;
  }
  return 0;
}

/**
 * Applies filters then sorts. Returns a new array; the input is never mutated.
 * With ALPHABET the primary key IS the title, so the tie-break is skipped.
 */
export function arrangeChapters(chapters: ChapterSummary[], prefs: ChapterPrefs): ChapterSummary[] {
  const filtered: ChapterSummary[] = filterChapters(chapters, prefs);
  const key: ChapterSortKey = prefs.sortKey;
  const ascending: boolean = prefs.direction === 'ASC';
  if (key === 'ALPHABET') {
    const sorted: ChapterSummary[] = filtered.slice().sort((a: ChapterSummary, b: ChapterSummary): number =>
      compareText(a.name, b.name));
    return ascending ? sorted : sorted.reverse();
  }
  const ordinal: Map<string, number> = key === 'SOURCE' ? sourceOrderIndex(filtered) : new Map<string, number>();
  const fallback: Map<string, number> = new Map<string, number>();
  const reading: ChapterSummary[] = readingOrder(filtered);
  for (let index: number = 0; index < reading.length; index++) fallback.set(reading[index].id, index);
  return filtered.slice().sort((a: ChapterSummary, b: ChapterSummary): number => {
    const left: number = primaryValue(a, key, ordinal, fallback.get(a.id) ?? 0);
    const right: number = primaryValue(b, key, ordinal, fallback.get(b.id) ?? 0);
    const primary: number = ascending ? left - right : right - left;
    if (primary !== 0) return primary;
    // Title tie-break stays ascending even when the primary key is descending,
    // matching upstream's `.thenComparator(sortAlphabetically)` placement.
    return compareText(a.name, b.name);
  });
}

/**
 * Honest per-key availability note for the settings panel: says which keys
 * currently have data instead of silently producing an odd-looking list.
 */
export function chapterSortHint(key: ChapterSortKey, chapters: ChapterSummary[]): string {
  const label: string = CHAPTER_SORT_OPTIONS
    .find((option): boolean => option.key === key)?.label ?? key;
  if (key === 'NUMBER' || key === 'ALPHABET') return `${label}：按本机章节数据排序`;
  if (key === 'SOURCE') {
    const counts: number = chapters.filter((chapter: ChapterSummary): boolean =>
      chapter.sourceOrder !== undefined).length;
    if (chapters.length === 0) return `${label}：暂无章节`;
    if (counts === 0) return `${label}：本机尚未记录来源顺序，暂按章节号升序排列`;
    if (counts < chapters.length) return `${label}：${counts}/${chapters.length} 章有来源顺序，其余按章节号升序排在后面`;
    return `${label}：按来源返回顺序排列`;
  }
  const stamped: number = chapters.filter((chapter: ChapterSummary): boolean =>
    uploadTimestamp(chapter) !== undefined).length;
  if (chapters.length === 0) return `${label}：暂无章节`;
  if (stamped === 0) return `${label}：本机尚未记录更新时间，暂按章节号升序排列`;
  if (stamped < chapters.length) return `${label}：${stamped}/${chapters.length} 章有更新时间，其余按章节号升序排在后面`;
  return `${label}：按来源给出的更新时间排列`;
}

/** Counts shown next to each filter toggle so the user sees what is hidden. */
export interface ChapterCounts {
  readonly total: number;
  readonly unread: number;
  readonly read: number;
  readonly downloaded: number;
  readonly bookmarked: number;
}

export function countChapters(chapters: ChapterSummary[]): ChapterCounts {
  let unread: number = 0;
  let downloaded: number = 0;
  let bookmarked: number = 0;
  for (const chapter of chapters) {
    if (!chapter.read) unread++;
    if (chapter.downloaded) downloaded++;
    if (chapter.bookmark === true) bookmarked++;
  }
  return {
    total: chapters.length,
    unread,
    read: chapters.length - unread,
    downloaded,
    bookmarked
  };
}
