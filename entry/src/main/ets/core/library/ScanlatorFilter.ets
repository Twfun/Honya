import { ChapterSummary } from '../domain/Models';

/**
 * Scanning-group ("scanlator") exclusion, mirroring Mihon's `excluded_scanlators`
 * table and the SQL that consumes it.
 *
 * Upstream keeps this as a real table (`mihon-main/data/src/main/sqldelight/tachiyomi/data/excluded_scanlators.sq`)
 * and joins it into every chapter query:
 *
 *   `getChaptersByMangaId` (chapters.sq):
 *     LEFT JOIN excluded_scanlators ES
 *     ON C.manga_id = ES.manga_id AND C.scanlator = ES.scanlator
 *     WHERE C.manga_id = :mangaId AND (:applyScanlatorFilter = 0 OR ES.scanlator IS NULL)
 *
 * The `= ` join is why a chapter with no scanlator survives every filter: SQL's
 * `NULL = NULL` is unknown, so a NULL chapter.scanlator never matches an exclusion
 * row and `ES.scanlator IS NULL` holds. Reproducing that with a naive
 * `excluded.includes(chapter.scanlator)` would need an explicit undefined guard,
 * which is what `isExcludedFromList` below is.
 *
 * This module holds no state and touches no platform API so the rules are testable
 * as plain functions.
 */

/** The scanlation groups that actually appear on a manga's chapters, de-duplicated and sorted. */
export function availableScanlators(chapters: ChapterSummary[]): string[] {
  const seen: Set<string> = new Set<string>();
  for (const chapter of chapters) {
    const scanlator: string | undefined = chapter.scanlator;
    if (scanlator === undefined) continue;
    // Upstream stores `scanlator?.ifBlank { null }` (Chapter.copyFrom), so a blank
    // string is never a real group and must not become a filter option.
    if (scanlator.trim().length === 0) continue;
    seen.add(scanlator);
  }
  const sorted: string[] = [];
  seen.forEach((value: string): void => { sorted.push(value); });
  // Case-insensitive like upstream `ScanlatorFilterDialog`, which sorts with
  // `String.CASE_INSENSITIVE_ORDER`; ties fall back to a stable code-unit compare.
  sorted.sort((a: string, b: string): number => {
    const left: string = a.toLowerCase();
    const right: string = b.toLowerCase();
    if (left !== right) return left < right ? -1 : 1;
    return a < b ? -1 : a > b ? 1 : 0;
  });
  return sorted;
}

/**
 * True when this chapter is hidden by the exclusion set.
 *
 * Matches the SQL join exactly: only a chapter whose `scanlator` equals an excluded
 * entry is hidden. A chapter with no scanlator (or a blank one) is never hidden.
 */
export function isScanlatorExcluded(chapter: ChapterSummary, excluded: string[]): boolean {
  const scanlator: string | undefined = chapter.scanlator;
  if (scanlator === undefined) return false;
  if (scanlator.trim().length === 0) return false;
  return excluded.includes(scanlator);
}

/** CHAPTER list with excluded groups removed — upstream's `applyScanlatorFilter = true` path. */
export function filterExcludedScanlators(chapters: ChapterSummary[], excluded: string[]): ChapterSummary[] {
  if (excluded.length === 0) return chapters;
  return chapters.filter((chapter: ChapterSummary): boolean => !isScanlatorExcluded(chapter, excluded));
}

/**
 * The exclusion set restricted to groups the manga actually has.
 *
 * Upstream's `scanlatorFilterActive` is
 * `excludedScanlators.intersect(availableScanlators).isNotEmpty()`
 * (MangaViewModel.kt:1171) — an exclusion left over from a group the source no
 * longer publishes does not light up the filter indicator. Keeping stale rows in
 * the table is deliberate: if the group returns, the user's choice still applies.
 */
export function activeExcludedScanlators(chapters: ChapterSummary[], excluded: string[]): string[] {
  if (excluded.length === 0) return [];
  const available: string[] = availableScanlators(chapters);
  return excluded.filter((scanlator: string): boolean => available.includes(scanlator));
}

/** Human summary of the filter state, '' when nothing is hidden. */
export function scanlatorFilterSummary(chapters: ChapterSummary[], excluded: string[]): string {
  const active: string[] = activeExcludedScanlators(chapters, excluded);
  if (active.length === 0) return '';
  if (active.length === 1) return `已隐藏「${active[0]}」`;
  return `已隐藏 ${active.length} 个扫描组`;
}

/**
 * Chapters this sync should report as new to the user.
 *
 * Upstream `SyncChaptersWithSource.kt:235` returns
 * `updatedToAdd.filterNot { it.url in changedOrDuplicateReadUrls || it.scanlator in excludedScanlators }`
 * — so an excluded group's chapters are still WRITTEN to the database, they are only
 * kept out of the "new chapters" list that drives update notifications. Filtering at
 * storage time instead would make the manga lose those chapters entirely, and
 * un-excluding the group later could never bring them back.
 */
export function reportableNewChapters(
  added: ChapterSummary[],
  excluded: string[]
): ChapterSummary[] {
  if (excluded.length === 0) return added;
  return added.filter((chapter: ChapterSummary): boolean => !isScanlatorExcluded(chapter, excluded));
}
