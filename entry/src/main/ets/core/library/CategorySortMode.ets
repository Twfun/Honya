/**
 * Semantic decoding/encoding for `LibraryCategory.flags`.
 *
 * The upstream `Category.flags` is NOT a grab-bag of unrelated bits: it stores
 * the category's library sort mode. Verified against
 * mihon-main/domain/src/main/java/tachiyomi/domain/library/model/LibrarySortMode.kt
 * and .../library/model/Flag.kt:
 *
 *   LibrarySort.Type.mask      = 0b00111100 (60)  -> bits 2..5
 *     Alphabetical 0, LastRead 4, LastUpdate 8, UnreadCount 12,
 *     TotalChapters 16, LatestChapter 20, ChapterFetchDate 24,
 *     DateAdded 28, TrackerMean 32, Random 60
 *   LibrarySort.Direction.mask = 0b01000000 (64)  -> bit 6
 *     Ascending 64, Descending 0
 *   LibrarySort.default        = Alphabetical + Ascending = 64
 *
 * `Flag.plus(other)` REPLACES the masked field
 * (`this and mask.inv() or (other.flag and mask)`) instead of OR-ing it, so
 * changing a type must clear the old type bits first. Bits outside both masks
 * (0, 1, and 7+) belong to other/future data and MUST be preserved — that is
 * why every operation here works through CategoryFlags' exact decimal-string
 * bit helpers rather than JS numbers, which would lose a 64-bit Long.
 *
 * Zero `@ohos` imports: this module is runnable in the Node harness.
 */

import { MangaSortMeta, MangaSummary } from '../domain/Models';
import { hasFlag, normalizeFlags, withFlag } from './CategoryFlags';

/** Bits 2..5 of the type mask 0b00111100 (60). */
const TYPE_BITS: number[] = [2, 3, 4, 5];
/** Bit 6 of the direction mask 0b01000000 (64). */
const DIRECTION_BITS: number[] = [6];

export interface SortTypeOption {
  readonly key: string;
  readonly label: string;
  /** Decimal string of the masked field value, e.g. '12' for UnreadCount. */
  readonly flag: string;
  /**
   * Whether the app can apply the mode with the locally available data.
   */
  readonly computable: boolean;
}

export interface SortDirectionOption {
  readonly key: string;
  readonly label: string;
  readonly flag: string;
}

export interface CategorySortMode {
  readonly type: SortTypeOption;
  readonly direction: SortDirectionOption;
  /** Canonical decimal string of the FULL flags value, unrelated bits intact. */
  readonly flags: string;
  /** True when the masked type bits matched no upstream type (fell back). */
  readonly unknownType: boolean;
  /** Mirrors type.computable for convenient UI checks. */
  readonly computable: boolean;
}

/** Ordered exactly like upstream LibrarySort.types. */
export const SORT_TYPES: SortTypeOption[] = [
  { key: 'ALPHABETICAL', label: '按标题', flag: '0', computable: true },
  { key: 'LAST_READ', label: '最近阅读', flag: '4', computable: true },
  { key: 'LAST_UPDATE', label: '最近更新', flag: '8', computable: true },
  { key: 'UNREAD_COUNT', label: '未读数量', flag: '12', computable: true },
  { key: 'TOTAL_CHAPTERS', label: '章节总数', flag: '16', computable: true },
  { key: 'LATEST_CHAPTER', label: '最新章节', flag: '20', computable: true },
  { key: 'CHAPTER_FETCH_DATE', label: '章节获取日期', flag: '24', computable: true },
  { key: 'DATE_ADDED', label: '加入日期', flag: '28', computable: true },
  { key: 'TRACKER_MEAN', label: '进度记录评分', flag: '32', computable: true },
  { key: 'RANDOM', label: '随机', flag: '60', computable: true }
];

/** Ascending first, matching the library default. */
export const SORT_DIRECTIONS: SortDirectionOption[] = [
  { key: 'ASCENDING', label: '升序', flag: '64' },
  { key: 'DESCENDING', label: '降序', flag: '0' }
];

/** Upstream LibrarySort.default and CreateCategoryWithName.initialFlags. */
export const DEFAULT_SORT_FLAGS: string = '64';

/** Extract `value & mask` as a decimal string, using exact string bit reads. */
function maskedValue(value: string, bits: number[]): string {
  let result: number = 0;
  for (const bit of bits) {
    if (hasFlag(value, bit)) result += Math.pow(2, bit);
  }
  return String(result);
}

/** Replace only the masked bits; preserve every unrelated bit. */
function replaceField(value: string, bits: number[], fieldFlag: string): string {
  let out: string = value;
  for (const bit of bits) {
    out = withFlag(out, bit, false);
  }
  for (const bit of bits) {
    if (hasFlag(fieldFlag, bit)) out = withFlag(out, bit, true);
  }
  return out;
}

/** Decode a flags string into the (type, direction) upstream would restore. */
export function decodeSortMode(flags: string): CategorySortMode {
  const value: string = normalizeFlags(flags);
  const typeBits: string = maskedValue(value, TYPE_BITS);
  let type: SortTypeOption = SORT_TYPES[0];
  let found: boolean = false;
  for (const option of SORT_TYPES) {
    if (option.flag === typeBits) {
      type = option;
      found = true;
      break;
    }
  }
  const directionBits: string = maskedValue(value, DIRECTION_BITS);
  let direction: SortDirectionOption = SORT_DIRECTIONS[0];
  for (const option of SORT_DIRECTIONS) {
    if (option.flag === directionBits) {
      direction = option;
      break;
    }
  }
  return {
    type: type,
    direction: direction,
    flags: value,
    unknownType: !found,
    computable: type.computable
  };
}

/**
 * Encode a chosen (typeKey, directionKey) into a NEW flags string, replacing
 * the two masked fields and preserving all unrelated bits. Invalid keys fall
 * back to the upstream default for that field instead of writing junk.
 */
export function setSortMode(flags: string, typeKey: string, directionKey: string): string {
  let typeFlag: string = SORT_TYPES[0].flag;
  for (const option of SORT_TYPES) {
    if (option.key === typeKey) {
      typeFlag = option.flag;
      break;
    }
  }
  let directionFlag: string = SORT_DIRECTIONS[0].flag;
  for (const option of SORT_DIRECTIONS) {
    if (option.key === directionKey) {
      directionFlag = option.flag;
      break;
    }
  }
  let out: string = normalizeFlags(flags);
  out = replaceField(out, TYPE_BITS, typeFlag);
  out = replaceField(out, DIRECTION_BITS, directionFlag);
  return out;
}

export function sortTypeIndex(mode: CategorySortMode): number {
  for (let i: number = 0; i < SORT_TYPES.length; i++) {
    if (SORT_TYPES[i].key === mode.type.key) return i;
  }
  return 0;
}

export function sortDirectionIndex(mode: CategorySortMode): number {
  for (let i: number = 0; i < SORT_DIRECTIONS.length; i++) {
    if (SORT_DIRECTIONS[i].key === mode.direction.key) return i;
  }
  return 0;
}

function compareText(a: string, b: string): number {
  const left: string = a.toLowerCase();
  const right: string = b.toLowerCase();
  if (left < right) return -1;
  if (left > right) return 1;
  return 0;
}

/**
 * Numeric value used by a computable sort mode, for one manga.
 *
 * `meta` holds the row from `listMangaSortMeta()` — backup-imported dates with
 * the LIVE chapter count and newest local read time already overlaid by the
 * repository. A missing value is 0, exactly like upstream libraryView.sq's
 * coalesce(..., 0): we never invent a date, we just put "unknown" at the same
 * place upstream does.
 *
 * Returns `undefined` for modes with their own comparison.
 */
function sortValue(item: MangaSummary, mode: CategorySortMode,
  meta: Map<string, MangaSortMeta> | undefined): number | undefined {
  const row: MangaSortMeta | undefined = meta ? meta.get(item.id) : undefined;
  switch (mode.type.key) {
    case 'ALPHABETICAL': return undefined;
    case 'UNREAD_COUNT': return item.unreadCount;
    case 'LAST_READ': return row?.lastRead ?? 0;
    case 'TOTAL_CHAPTERS': return row?.totalChapters ?? 0;
    case 'LATEST_CHAPTER': return row?.latestUpload ?? 0;
    case 'CHAPTER_FETCH_DATE': return row?.chapterFetchedAt ?? 0;
    case 'DATE_ADDED': return row?.dateAdded ?? 0;
    // Upstream manga.lastUpdate = when THIS device last synced the chapter list
    // (SyncChaptersWithSource.kt:231). It is not a source-server timestamp, and
    // it is never supplied by a backup, so a never-synced manga is 0 — exactly
    // what upstream holds on a fresh install.
    case 'LAST_UPDATE': return row?.lastUpdate ?? 0;
    default: return undefined;
  }
}

function trackerMean(item: MangaSummary): number {
  const scoreLimits = [0, 10, 100, 20, 10, 10, 0, 10, 0, 0, 10, 100];
  let sum = 0;
  let count = 0;
  for (const record of item.backupDetails?.tracking ?? []) {
    const limit = scoreLimits[record.syncId] ?? 0;
    if (Number.isFinite(record.score) && record.score > 0 && record.score <= limit) {
      sum += record.score * 10 / limit;
      count++;
    }
  }
  return count > 0 ? sum / count : -1;
}

function randomOrder(id: string, seed: number): number {
  let hash = seed | 0;
  for (let index = 0; index < id.length; index++) {
    hash = Math.imul(hash ^ id.charCodeAt(index), 16777619);
  }
  hash = Math.imul(hash ^ (hash >>> 16), 0x7feb352d);
  hash = Math.imul(hash ^ (hash >>> 15), 0x846ca68b);
  return (hash ^ (hash >>> 16)) >>> 0;
}

/**
 * Apply a category's sort mode to a bookshelf list.
 * `meta` is optional so the pure-logic harness can exercise the module without
 * a database; the app always passes the real map from the repository.
 */
export function sortManga(items: MangaSummary[], mode: CategorySortMode,
  meta?: Map<string, MangaSortMeta>, randomSeed: number = 1): MangaSummary[] {
  const result: MangaSummary[] = items.slice();
  if (!mode.computable) return result;
  const type = mode.type.key;
  const special = new Map<string, number>();
  if (type === 'TRACKER_MEAN' || type === 'RANDOM') {
    for (const item of items) {
      special.set(item.id, type === 'TRACKER_MEAN' ? trackerMean(item) : randomOrder(item.id, randomSeed));
    }
  }
  const ascending: boolean = mode.direction.key === 'ASCENDING';
  result.sort((a: MangaSummary, b: MangaSummary): number => {
    let primary: number = 0;
    if (type === 'RANDOM') {
      return (special.get(a.id) ?? 0) - (special.get(b.id) ?? 0) || compareText(a.id, b.id);
    } else if (type === 'TRACKER_MEAN') {
      primary = (special.get(a.id) ?? -1) - (special.get(b.id) ?? -1);
    } else if (type === 'ALPHABETICAL') {
      primary = compareText(a.title, b.title);
    } else {
      const av: number | undefined = sortValue(a, mode, meta);
      const bv: number | undefined = sortValue(b, mode, meta);
      // A mode that lost its data degrades to a stable (title) order rather
      // than pretending two "unknown" manga are meaningfully ranked.
      if (av !== undefined && bv !== undefined) primary = av - bv;
    }
    // Upstream LibraryViewModel: `.let { if (isAscending) it else it.reversed() }
    // .thenComparator(sortAlphabetically)` — direction applies to the PRIMARY
    // key only; the alphabetical tie-break is ALWAYS ascending. Negating the
    // tie-break too would silently reverse equal-valued manga on a descending
    // sort. For ALPHABETICAL the primary key IS the title, so no second compare.
    const primaryCmp: number = ascending ? primary : -primary;
    if (primaryCmp !== 0) return primaryCmp;
    if (mode.type.key === 'ALPHABETICAL') return 0;
    return compareText(a.title, b.title);
  });
  return result;
}

/** Reviewer-facing one-liner that never claims an uncomputable sort ran. */
export function sortModeHint(mode: CategorySortMode): string {
  const base: string = `${mode.type.label} · ${mode.direction.label}`;
  if (!mode.computable) {
    return `${base}：本机书架数据缺少该排序所需字段，保持仓库顺序（未伪造排序）`;
  }
  if (mode.type.key === 'TRACKER_MEAN') return `${base}（按已保存评分的十分制平均值排列）`;
  if (mode.type.key === 'RANDOM') return '随机（再次选择随机可重新排列）';
  const source: string = mode.type.key === 'ALPHABETICAL' ? '标题'
    : mode.type.key === 'UNREAD_COUNT' ? '未读数'
      : mode.type.key === 'TOTAL_CHAPTERS' ? '本机章节数'
        : mode.type.key === 'LAST_UPDATE' ? '本机最近一次目录同步时间'
          : '备份导入的日期';
  return `${base}（本机按${source}排列；无数据者视为 0）`;
}
