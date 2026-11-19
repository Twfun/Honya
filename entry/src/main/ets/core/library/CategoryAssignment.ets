import { LibraryCategory } from '../domain/Models';

/**
 * Manual category assignment for one bookshelf manga.
 *
 * Kept as pure functions with no @ohos / repository dependency so the rules can
 * be exercised under Node (`tools/category-assign.test.mjs`); the page owns the
 * load + persist side effects.
 */

/** Shown when the device has no categories at all — assigning is impossible, so say how to create one. */
export const NO_CATEGORY_HINT: string = '先在书架『管理分类』里创建一个分类';

/** Shown when categories exist but this manga belongs to none of them. */
export const UNCATEGORIZED_LABEL: string = '未归类';

/**
 * Add or remove one category id, returning a NEW array.
 *
 * - already present -> every occurrence is removed, so an imported row that
 *   stored the same category twice cannot leave a half-selected state;
 * - absent -> appended, which keeps the caller's existing display order;
 * - blank ids are dropped and a blank `categoryId` appends nothing, so a chip
 *   tap can never invent an empty membership.
 *
 * The input is never mutated: the page keeps the previous array around to roll
 * back when the write fails.
 */
export function toggleCategory(current: string[], categoryId: string): string[] {
  const target: string = categoryId.trim();
  const next: string[] = [];
  let removed: boolean = false;
  for (const id of current) {
    const value: string = id.trim();
    if (value.length === 0) continue;
    if (value === target) { removed = true; continue; }
    if (next.indexOf(value) < 0) next.push(value);
  }
  if (target.length > 0 && !removed) next.push(target);
  return next;
}

/**
 * One-line readable state for the 分类 block: the categories this manga is in,
 * in the category list's own order. Ids whose category was deleted locally are
 * ignored — a stale membership must never surface as a blank name.
 */
export function summarizeCategoryState(current: string[], categories: LibraryCategory[]): string {
  if (categories.length === 0) return NO_CATEGORY_HINT;
  const names: string[] = [];
  for (const category of categories) {
    if (current.indexOf(category.id) >= 0) names.push(category.name);
  }
  if (names.length === 0) return UNCATEGORIZED_LABEL;
  return `已归类：${names.join('、')}`;
}
