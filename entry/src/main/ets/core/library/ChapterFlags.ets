/**
 * Per-manga chapter list preferences, encoded exactly like Mihon's
 * `Manga.chapterFlags` bit field so a backup round-trip and a future
 * cross-device sync keep the same meaning.
 *
 * Verified against mihon-main/domain/src/main/java/tachiyomi/domain/manga/model/Manga.kt
 * (companion object constants) and
 * mihon-main/app/src/main/java/eu/kanade/domain/chapter/model/ChapterFilter.kt.
 *
 *   bit 0        CHAPTER_SORT_ASC (1)  / CHAPTER_SORT_DESC (0)
 *   bits 1-2     unread    filter: SHOW_UNREAD (2)  / SHOW_READ (4)
 *   bits 3-4     downloaded filter: SHOW_DOWNLOADED (8) / SHOW_NOT_DOWNLOADED (16)
 *   bits 5-6     bookmarked filter: SHOW_BOOKMARKED (32) / SHOW_NOT_BOOKMARKED (64)
 *   bits 8-9     sorting: SOURCE (0) / NUMBER (256) / UPLOAD_DATE (512) / ALPHABET (768)
 *   bit 20       display mode (name vs number)
 *
 * Every value is a 32-bit-safe integer, so plain `number` is exact — unlike
 * `LibraryCategory.flags`, which is a Kotlin Long and needs decimal strings.
 * The stored form is still a decimal string for symmetry with that column and
 * to stay valid if upstream ever widens the field.
 */

/** Ascending is bit 0 set; descending (the upstream default) is bit 0 clear. */
export const CHAPTER_SORT_DIR_MASK: number = 0x00000001;
export const CHAPTER_SORT_ASC: number = 0x00000001;
export const CHAPTER_SORT_DESC: number = 0x00000000;

export const CHAPTER_UNREAD_MASK: number = 0x00000006;
export const CHAPTER_SHOW_UNREAD: number = 0x00000002;
export const CHAPTER_SHOW_READ: number = 0x00000004;

export const CHAPTER_DOWNLOADED_MASK: number = 0x00000018;
export const CHAPTER_SHOW_DOWNLOADED: number = 0x00000008;
export const CHAPTER_SHOW_NOT_DOWNLOADED: number = 0x00000010;

export const CHAPTER_BOOKMARKED_MASK: number = 0x00000060;
export const CHAPTER_SHOW_BOOKMARKED: number = 0x00000020;
export const CHAPTER_SHOW_NOT_BOOKMARKED: number = 0x00000040;

export const CHAPTER_SORTING_MASK: number = 0x00000300;
export const CHAPTER_SORTING_SOURCE: number = 0x00000000;
export const CHAPTER_SORTING_NUMBER: number = 0x00000100;
export const CHAPTER_SORTING_UPLOAD_DATE: number = 0x00000200;
export const CHAPTER_SORTING_ALPHABET: number = 0x00000300;

export const CHAPTER_DISPLAY_MASK: number = 0x00100000;
export const CHAPTER_DISPLAY_NAME: number = 0x00000000;
export const CHAPTER_DISPLAY_NUMBER: number = 0x00100000;

/**
 * TriState in Mihon has three values: show only matching, show only
 * non-matching, or do not filter at all. Represented as a named union so the UI
 * cannot accidentally invent a fourth state.
 */
export type TriState = 'DISABLED' | 'ENABLED_IS' | 'ENABLED_NOT';

export type ChapterSortKey = 'SOURCE' | 'NUMBER' | 'UPLOAD_DATE' | 'ALPHABET';

export type ChapterSortDirection = 'ASC' | 'DESC';

/** The decoded form of `chapterFlags` plus the raw string it came from. */
export interface ChapterPrefs {
  readonly sortKey: ChapterSortKey;
  readonly direction: ChapterSortDirection;
  readonly unread: TriState;
  readonly downloaded: TriState;
  readonly bookmarked: TriState;
  /** Decimal string exactly as stored; '0' when never set. */
  readonly raw: string;
}

export interface ChapterSortOption {
  readonly key: ChapterSortKey;
  readonly label: string;
  readonly flag: number;
}

/**
 * Order matches the upstream enum so the choice order in the UI is stable and
 * recognisable to anyone coming from Mihon.
 */
export const CHAPTER_SORT_OPTIONS: ChapterSortOption[] = [
  { key: 'SOURCE', label: '来源顺序', flag: CHAPTER_SORTING_SOURCE },
  { key: 'NUMBER', label: '章节号', flag: CHAPTER_SORTING_NUMBER },
  { key: 'UPLOAD_DATE', label: '更新时间', flag: CHAPTER_SORTING_UPLOAD_DATE },
  { key: 'ALPHABET', label: '标题', flag: CHAPTER_SORTING_ALPHABET }
];

/**
 * Upstream `Manga.create()` starts at chapterFlags = 0, i.e. source order,
 * descending, no filters. Keeping the same default means a fresh install looks
 * like Mihon rather than like this app's previous hard-coded SQL order.
 */
export const DEFAULT_CHAPTER_PREFS: ChapterPrefs = {
  sortKey: 'SOURCE',
  direction: 'DESC',
  unread: 'DISABLED',
  downloaded: 'DISABLED',
  bookmarked: 'DISABLED',
  raw: '0'
};

export const DEFAULT_CHAPTER_FLAGS: string = '0';

function sortOptionOf(key: ChapterSortKey): ChapterSortOption {
  const found: ChapterSortOption | undefined =
    CHAPTER_SORT_OPTIONS.find((option: ChapterSortOption): boolean => option.key === key);
  return found === undefined ? CHAPTER_SORT_OPTIONS[0] : found;
}

function unreadOf(value: number): TriState {
  if (value === CHAPTER_SHOW_UNREAD) return 'ENABLED_IS';
  if (value === CHAPTER_SHOW_READ) return 'ENABLED_NOT';
  return 'DISABLED';
}

function downloadedOf(value: number): TriState {
  if (value === CHAPTER_SHOW_DOWNLOADED) return 'ENABLED_IS';
  if (value === CHAPTER_SHOW_NOT_DOWNLOADED) return 'ENABLED_NOT';
  return 'DISABLED';
}

function bookmarkedOf(value: number): TriState {
  if (value === CHAPTER_SHOW_BOOKMARKED) return 'ENABLED_IS';
  if (value === CHAPTER_SHOW_NOT_BOOKMARKED) return 'ENABLED_NOT';
  return 'DISABLED';
}

function sortKeyOf(value: number): ChapterSortKey {
  if (value === CHAPTER_SORTING_NUMBER) return 'NUMBER';
  if (value === CHAPTER_SORTING_UPLOAD_DATE) return 'UPLOAD_DATE';
  if (value === CHAPTER_SORTING_ALPHABET) return 'ALPHABET';
  // CHAPTER_SORTING_SOURCE is 0, and any unknown bit pattern falls back to it —
  // same "unknown sorts like the default" rule upstream's `when` branch has.
  return 'SOURCE';
}

/** Parses a stored decimal string. Junk, negatives and blanks all mean "unset". */
export function parseChapterFlags(raw: string): number {
  const text: string = (raw ?? '').trim();
  if (text.length === 0) return 0;
  if (!/^[0-9]+$/.test(text)) return 0;
  const value: number = Number.parseInt(text, 10);
  return Number.isFinite(value) && value >= 0 ? value : 0;
}

/**
 * Decodes sort and filter fields and retains the raw display-mode bit.
 */
export function decodeChapterPrefs(raw: string): ChapterPrefs {
  const value: number = parseChapterFlags(raw);
  const ascending: boolean = (value & CHAPTER_SORT_DIR_MASK) === CHAPTER_SORT_ASC;
  return {
    sortKey: sortKeyOf(value & CHAPTER_SORTING_MASK),
    direction: ascending ? 'ASC' : 'DESC',
    unread: unreadOf(value & CHAPTER_UNREAD_MASK),
    downloaded: downloadedOf(value & CHAPTER_DOWNLOADED_MASK),
    bookmarked: bookmarkedOf(value & CHAPTER_BOOKMARKED_MASK),
    raw: String(value)
  };
}

function maskOfTriState(state: TriState, mask: number, yes: number, no: number): number {
  if (state === 'ENABLED_IS') return yes;
  if (state === 'ENABLED_NOT') return no;
  return 0;
}

/**
 * Encodes prefs back into `chapterFlags`. Each field's mask is cleared before
 * the new value is merged, mirroring upstream `Flag.plus` (replace-by-mask, not
 * bitwise-or) so switching from "show unread" to "show read" cannot leave both
 * bits set and become an undefined bit pattern.
 *
 * Preserve the chapter display mode when editing sort and filter fields.
 */
export function encodeChapterPrefs(prefs: ChapterPrefs): string {
  let value: number =
    prefs.direction === 'ASC' ? CHAPTER_SORT_ASC : CHAPTER_SORT_DESC;
  value |= sortOptionOf(prefs.sortKey).flag & CHAPTER_SORTING_MASK;
  value |= maskOfTriState(prefs.unread, CHAPTER_UNREAD_MASK, CHAPTER_SHOW_UNREAD, CHAPTER_SHOW_READ);
  value |= maskOfTriState(prefs.downloaded, CHAPTER_DOWNLOADED_MASK, CHAPTER_SHOW_DOWNLOADED, CHAPTER_SHOW_NOT_DOWNLOADED);
  value |= maskOfTriState(prefs.bookmarked, CHAPTER_BOOKMARKED_MASK, CHAPTER_SHOW_BOOKMARKED, CHAPTER_SHOW_NOT_BOOKMARKED);
  value |= parseChapterFlags(prefs.raw) & CHAPTER_DISPLAY_MASK;
  return String(value);
}

/** True when at least one filter is active, i.e. the list is not showing everything. */
export function hasActiveChapterFilters(prefs: ChapterPrefs): boolean {
  return prefs.unread !== 'DISABLED' || prefs.downloaded !== 'DISABLED' || prefs.bookmarked !== 'DISABLED';
}

function triStateLabel(state: TriState, yes: string, no: string): string {
  if (state === 'ENABLED_IS') return yes;
  if (state === 'ENABLED_NOT') return no;
  return '';
}

/**
 * One-line description for the collapsed summary row. Labels are written per
 * dimension rather than derived by prefixing a noun, because the mechanical
 * inverse of "未读" is "非未读" and nobody says that.
 */
export function chapterPrefsSummary(prefs: ChapterPrefs): string {
  const direction: string = prefs.direction === 'ASC' ? '升序' : '降序';
  const parts: string[] = [`${sortOptionOf(prefs.sortKey).label} · ${direction}`];
  const unread: string = triStateLabel(prefs.unread, '只看未读', '只看已读');
  const downloaded: string = triStateLabel(prefs.downloaded, '只看已下载', '只看未下载');
  const bookmarked: string = triStateLabel(prefs.bookmarked, '只看已加书签', '只看无书签');
  if (unread.length > 0) parts.push(unread);
  if (downloaded.length > 0) parts.push(downloaded);
  if (bookmarked.length > 0) parts.push(bookmarked);
  return parts.join('，');
}
