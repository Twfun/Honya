/**
 * Pure ArkTS decoder for Mihon 0.20.x `.tachibk` backups.
 *
 * The wire format is defined by the Kotlin `@kotlinx.serialization.protobuf.ProtoNumber`
 * annotations in mihon-main/app/src/main/java/eu/kanade/tachiyomi/data/backup/models/*.kt.
 * Backups are protobuf bytes, optionally wrapped in a single gzip member.
 *
 * This module has NO `@ohos.*` imports: it is plain bytes-in / objects-out so the
 * Node harness (tools/backup-restore.test.mjs) can execute the real source verbatim.
 * All 64-bit Kotlin `Long` values are decoded to DECIMAL STRINGS, never JS numbers,
 * because Mihon source ids routinely exceed Number.MAX_SAFE_INTEGER.
 */

export const MAX_BACKUP_FILE_BYTES: number = 64 * 1024 * 1024;
export const MAX_DECOMPRESSED_BYTES: number = 128 * 1024 * 1024;
export const EXPLICIT_CHAPTER_SOURCE_ORDER_FIELD: number = 1201;
export const HISTORY_CHAPTERS_ONLY_FIELD: number = 1202;
export const CHAPTER_RESUME_TIME_FIELD: number = 1203;
export const CHAPTER_RESUME_SCROLL_FIELD: number = 1204;

export function crc32(bytes: Uint8Array): number {
  const table: number[] = [];
  for (let i: number = 0; i < 256; i++) {
    let c: number = i;
    for (let k: number = 0; k < 8; k++) {
      c = (c & 1) !== 0 ? (0xedb88320 ^ (c >>> 1)) : (c >>> 1);
    }
    table.push(c >>> 0);
  }
  let crc: number = 0xffffffff;
  for (let i: number = 0; i < bytes.length; i++) {
    crc = (table[(crc ^ bytes[i]) & 0xff] ^ (crc >>> 8)) >>> 0;
  }
  return (crc ^ 0xffffffff) >>> 0;
}

export interface BackupChapter {
  url: string;
  name: string;
  scanlator?: string;
  read: boolean;
  bookmark: boolean;
  lastPageRead: string;
  resumeUpdatedAt?: string;
  resumeScrollRatio?: number;
  dateFetch: string;
  dateUpload: string;
  chapterNumber?: number;
  sourceOrder?: string;
  lastModifiedAt: string;
  version: string;
  memo?: Uint8Array;
}

export interface BackupHistory {
  url: string;
  lastRead: string;
  readDuration: string;
}

export interface BackupTracking {
  syncId: number;
  libraryId: string;
  mediaIdInt: number;
  trackingUrl: string;
  title: string;
  lastChapterRead: number;
  totalChapters: number;
  score: number;
  status: number;
  startedReadingDate: string;
  finishedReadingDate: string;
  private: boolean;
  mediaId: string;
  localAccountId?: string;
}

export interface BackupManga {
  source: string;
  url: string;
  title: string;
  artist?: string;
  author?: string;
  description?: string;
  genre: string[];
  status: number;
  thumbnailUrl?: string;
  dateAdded: string;
  viewer: number;
  chapters: BackupChapter[];
  categories: string[];
  tracking: BackupTracking[];
  favorite: boolean;
  chapterFlags: number;
  viewerFlags?: number;
  history: BackupHistory[];
  updateStrategy: number;
  lastModifiedAt: string;
  favoriteModifiedAt?: string;
  excludedScanlators: string[];
  version: string;
  notes: string;
  initialized: boolean;
  memo?: Uint8Array;
}

export interface BackupCategory {
  name: string;
  order: string;
  id: string;
  flags: string;
}

export interface BackupSource {
  name: string;
  sourceId: string;
}

export interface BackupExtensionStore {
  indexUrl: string;
  name: string;
  badgeLabel?: string;
  contactWebsite: string;
  signingKey: string;
  contactDiscord?: string;
  isLegacy?: boolean;
  extensionListUrl?: string;
}

export interface MihonBackup {
  manga: BackupManga[];
  categories: BackupCategory[];
  sources: BackupSource[];
  preferences: number;
  sourcePreferences: number;
  extensionStores: BackupExtensionStore[];
  explicitChapterSourceOrder?: boolean;
  historyChaptersOnly?: boolean;
  unknownFields: number[];
  warnings: string[];
}

export interface DecodeDiagnostics {
  readonly fileBytes: number;
  readonly decompressedBytes: number;
  readonly wasGzip: boolean;
  readonly protobufBytes: number;
}

export interface DecodeResult {
  readonly backup: MihonBackup;
  readonly diagnostics: DecodeDiagnostics;
}

interface ParseNotes {
  unknownFields: number[];
  warnings: string[];
}

/** Convert a decimal Long string to a safe JS number, or return the fallback. */
export function longToSafeNumber(value: string, fallback: number = 0): number {
  const parsed: number = Number(value);
  if (!Number.isFinite(parsed)) return fallback;
  if (parsed > Number.MAX_SAFE_INTEGER || parsed < -Number.MAX_SAFE_INTEGER) return fallback;
  return parsed;
}

// ---------------------------------------------------------------------------
// UTF-8 (pure, so no @ohos.util.TextDecoder dependency leaks into the harness)
// ---------------------------------------------------------------------------

function codePointString(cp: number): string {
  if (cp <= 0xffff) return String.fromCharCode(cp);
  const shifted: number = cp - 0x10000;
  return String.fromCharCode(0xd800 + (shifted >> 10), 0xdc00 + (shifted & 0x3ff));
}

function decodeUtf8(bytes: Uint8Array, start: number, end: number): string {
  const chunks: string[] = [];
  const chars: string[] = [];
  let i: number = start;
  while (i < end) {
    if (chars.length === 4096) {
      chunks.push(chars.join(''));
      chars.length = 0;
    }
    const b0: number = bytes[i];
    if (b0 < 0x80) {
      chars.push(String.fromCharCode(b0));
      i++;
      continue;
    }
    if (b0 >= 0xc2 && b0 <= 0xdf && i + 1 < end && (bytes[i + 1] & 0xc0) === 0x80) {
      chars.push(String.fromCharCode(((b0 & 0x1f) << 6) | (bytes[i + 1] & 0x3f)));
      i += 2;
      continue;
    }
    if (b0 >= 0xe0 && b0 <= 0xef && i + 2 < end &&
        (bytes[i + 1] & 0xc0) === 0x80 && (bytes[i + 2] & 0xc0) === 0x80) {
      const cp: number = ((b0 & 0x0f) << 12) | ((bytes[i + 1] & 0x3f) << 6) | (bytes[i + 2] & 0x3f);
      chars.push(codePointString(cp));
      i += 3;
      continue;
    }
    if (b0 >= 0xf0 && b0 <= 0xf4 && i + 3 < end &&
        (bytes[i + 1] & 0xc0) === 0x80 && (bytes[i + 2] & 0xc0) === 0x80 && (bytes[i + 3] & 0xc0) === 0x80) {
      const cp: number = ((b0 & 0x07) << 18) | ((bytes[i + 1] & 0x3f) << 12) |
        ((bytes[i + 2] & 0x3f) << 6) | (bytes[i + 3] & 0x3f);
      chars.push(codePointString(cp));
      i += 4;
      continue;
    }
    chars.push('\ufffd');
    i++;
  }
  if (chunks.length === 0) return chars.join('');
  chunks.push(chars.join(''));
  return chunks.join('');
}

// ---------------------------------------------------------------------------
// 64-bit varint -> decimal string (little-endian byte accumulator, no BigInt)
// ---------------------------------------------------------------------------

function unsignedLeToDecimal(le: number[]): string {
  const digits: number[] = [0];
  for (let i: number = 7; i >= 0; i--) {
    let carry: number = le[i];
    for (let j: number = 0; j < digits.length; j++) {
      const value: number = digits[j] * 256 + carry;
      digits[j] = value % 10;
      carry = Math.floor(value / 10);
    }
    while (carry > 0) {
      digits.push(carry % 10);
      carry = Math.floor(carry / 10);
    }
  }
  while (digits.length > 1 && digits[digits.length - 1] === 0) digits.pop();
  return digits.reverse().join('');
}

/** Assemble up to 10 varint bytes into a signed 64-bit two's-complement decimal string. */
function varintBytesToDecimal(raw: number[]): string {
  if (raw.length <= 7) {
    let value = 0;
    for (let i = raw.length - 1; i >= 0; i--) value = value * 128 + (raw[i] & 0x7f);
    return String(value);
  }
  const le: number[] = [0, 0, 0, 0, 0, 0, 0, 0];
  for (let i: number = 0; i < raw.length; i++) {
    const group: number = raw[i] & 0x7f;
    const bitBase: number = i * 7;
    for (let k: number = 0; k < 7; k++) {
      const bitIndex: number = bitBase + k;
      if (bitIndex >= 64) break;
      if (((group >>> k) & 1) === 1) {
        le[bitIndex >>> 3] |= 1 << (bitIndex & 7);
      }
    }
  }
  if ((le[7] & 0x80) === 0) return unsignedLeToDecimal(le);
  const magnitude: number[] = [0, 0, 0, 0, 0, 0, 0, 0];
  let carry: number = 1;
  for (let i: number = 0; i < 8; i++) {
    const value: number = (~le[i] & 0xff) + carry;
    magnitude[i] = value & 0xff;
    carry = value > 0xff ? 1 : 0;
  }
  return '-' + unsignedLeToDecimal(magnitude);
}

function varintBytesToInt32(raw: number[]): number {
  const le: number[] = [0, 0, 0, 0, 0, 0, 0, 0];
  for (let i: number = 0; i < raw.length; i++) {
    const group: number = raw[i] & 0x7f;
    const bitBase: number = i * 7;
    for (let k: number = 0; k < 7; k++) {
      const bitIndex: number = bitBase + k;
      if (bitIndex >= 64) break;
      if (((group >>> k) & 1) === 1) le[bitIndex >>> 3] |= 1 << (bitIndex & 7);
    }
  }
  const unsigned: number = (le[0] | (le[1] << 8) | (le[2] << 16) | (le[3] << 24)) >>> 0;
  return unsigned | 0;
}

// ---------------------------------------------------------------------------
// Protobuf reader
// ---------------------------------------------------------------------------

const WIRE_VARINT: number = 0;
const WIRE_FIXED64: number = 1;
const WIRE_LENGTH: number = 2;
const WIRE_FIXED32: number = 5;

export class ProtoReader {
  private readonly bytes: Uint8Array;
  private pos: number;
  private readonly end: number;

  constructor(bytes: Uint8Array, start: number, end: number) {
    this.bytes = bytes;
    this.pos = start;
    this.end = end;
  }

  getBytes(): Uint8Array { return this.bytes; }

  eof(): boolean { return this.pos >= this.end; }

  readByte(): number {
    if (this.pos >= this.end) throw new Error('备份 protobuf 数据被截断：读取字节越界');
    return this.bytes[this.pos++];
  }

  readVarintRaw(): number[] {
    const raw: number[] = [];
    for (let i: number = 0; i < 10; i++) {
      if (this.pos >= this.end) throw new Error('备份 protobuf 数据被截断：varint 不完整');
      const b: number = this.bytes[this.pos++];
      raw.push(b);
      if ((b & 0x80) === 0) return raw;
    }
    throw new Error('备份 protobuf 数据损坏：varint 超过 10 字节');
  }

  readSmallVarint(): number {
    let value: number = 0;
    let factor: number = 1;
    for (let i = 0; i < 10; i++) {
      if (this.pos >= this.end) throw new Error('备份 protobuf 数据被截断：varint 不完整');
      const byte = this.bytes[this.pos++];
      value += (byte & 0x7f) * factor;
      if ((byte & 0x80) === 0) return value;
      factor *= 128;
    }
    throw new Error('备份 protobuf 数据损坏：varint 超过 10 字节');
  }

  readLong(): string { return varintBytesToDecimal(this.readVarintRaw()); }

  readInt(): number { return varintBytesToInt32(this.readVarintRaw()); }

  readBool(): boolean { return this.readSmallVarint() !== 0; }

  readFloat(): number {
    const b0: number = this.readByte();
    const b1: number = this.readByte();
    const b2: number = this.readByte();
    const b3: number = this.readByte();
    const bits: number = (b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)) >>> 0;
    const sign: number = (bits >>> 31) === 1 ? -1 : 1;
    const exponent: number = (bits >>> 23) & 0xff;
    const mantissa: number = bits & 0x7fffff;
    if (exponent === 255) return mantissa === 0 ? sign * Number.POSITIVE_INFINITY : Number.NaN;
    if (exponent === 0) return sign * mantissa * Math.pow(2, -149);
    return sign * (1 + mantissa / 8388608) * Math.pow(2, exponent - 127);
  }

  readLengthRange(): number[] {
    const length: number = this.readSmallVarint();
    const start: number = this.pos;
    const end: number = start + length;
    if (end > this.end || end < start) throw new Error('备份 protobuf 数据被截断：长度分隔字段越界');
    this.pos = end;
    return [start, end];
  }

  readString(): string {
    const range: number[] = this.readLengthRange();
    return decodeUtf8(this.bytes, range[0], range[1]);
  }

  readBytes(): Uint8Array {
    const range: number[] = this.readLengthRange();
    return this.bytes.slice(range[0], range[1]);
  }

  subReader(): ProtoReader {
    const range: number[] = this.readLengthRange();
    return new ProtoReader(this.bytes, range[0], range[1]);
  }

  readTag(): number { return this.readSmallVarint(); }

  skip(wireType: number): void {
    if (wireType === WIRE_VARINT) {
      this.readVarintRaw();
    } else if (wireType === WIRE_FIXED64) {
      for (let i: number = 0; i < 8; i++) this.readByte();
    } else if (wireType === WIRE_LENGTH) {
      this.readLengthRange();
    } else if (wireType === WIRE_FIXED32) {
      for (let i: number = 0; i < 4; i++) this.readByte();
    } else {
      throw new Error(`备份 protobuf 含不支持的旧式 group 线类型 ${wireType}`);
    }
  }
}

function noteUnknown(notes: ParseNotes, field: number, scope: string): void {
  notes.unknownFields.push(field);
  if (notes.warnings.length < 24) {
    notes.warnings.push(`未知字段 #${field}（${scope}）已跳过，可能是更新版本或旧版遗留数据`);
  }
}

function fieldNumber(tag: number): number { return tag >>> 3; }
function wireType(tag: number): number { return tag & 7; }

/** ArkTS has no untyped Array holes, so fixed-size numeric arrays are built explicitly. */
function zeros(size: number): number[] {
  const out: number[] = [];
  for (let i: number = 0; i < size; i++) out.push(0);
  return out;
}

/** Read a repeated Long field that kotlinx protobuf emits PACKED (wire type 2). */
function readPackedLongs(reader: ProtoReader, out: string[]): void {
  const range: number[] = reader.readLengthRange();
  const packed: ProtoReader = new ProtoReader(reader.getBytes(), range[0], range[1]);
  while (!packed.eof()) out.push(packed.readLong());
}

// ---------------------------------------------------------------------------
// Message decoders (defaults match the Kotlin data classes for missing fields)
// ---------------------------------------------------------------------------

function decodeChapter(reader: ProtoReader, notes: ParseNotes): BackupChapter {
  const chapter: BackupChapter = {
    url: '', name: '', scanlator: undefined, read: false, bookmark: false,
    lastPageRead: '0', dateFetch: '0', dateUpload: '0',
    lastModifiedAt: '0', version: '0', memo: undefined
  };
  while (!reader.eof()) {
    const tag: number = reader.readTag();
    const field: number = fieldNumber(tag);
    const wire: number = wireType(tag);
    if (field === 1 && wire === WIRE_LENGTH) chapter.url = reader.readString();
    else if (field === 2 && wire === WIRE_LENGTH) chapter.name = reader.readString();
    else if (field === 3 && wire === WIRE_LENGTH) chapter.scanlator = reader.readString();
    else if (field === 4 && wire === WIRE_VARINT) chapter.read = reader.readBool();
    else if (field === 5 && wire === WIRE_VARINT) chapter.bookmark = reader.readBool();
    else if (field === 6 && wire === WIRE_VARINT) chapter.lastPageRead = reader.readLong();
    else if (field === 7 && wire === WIRE_VARINT) chapter.dateFetch = reader.readLong();
    else if (field === 8 && wire === WIRE_VARINT) chapter.dateUpload = reader.readLong();
    else if (field === 9 && wire === WIRE_FIXED32) chapter.chapterNumber = reader.readFloat();
    else if (field === 10 && wire === WIRE_VARINT) chapter.sourceOrder = reader.readLong();
    else if (field === 11 && wire === WIRE_VARINT) chapter.lastModifiedAt = reader.readLong();
    else if (field === 12 && wire === WIRE_VARINT) chapter.version = reader.readLong();
    else if (field === 13 && wire === WIRE_LENGTH) chapter.memo = reader.readBytes();
    else if (field === CHAPTER_RESUME_TIME_FIELD && wire === WIRE_VARINT) chapter.resumeUpdatedAt = reader.readLong();
    else if (field === CHAPTER_RESUME_SCROLL_FIELD && wire === WIRE_FIXED32) chapter.resumeScrollRatio = reader.readFloat();
    else { noteUnknown(notes, field, '章节'); reader.skip(wire); }
  }
  return chapter;
}

function decodeHistory(reader: ProtoReader, notes: ParseNotes): BackupHistory {
  const history: BackupHistory = { url: '', lastRead: '0', readDuration: '0' };
  while (!reader.eof()) {
    const tag: number = reader.readTag();
    const field: number = fieldNumber(tag);
    const wire: number = wireType(tag);
    if (field === 1 && wire === WIRE_LENGTH) history.url = reader.readString();
    else if (field === 2 && wire === WIRE_VARINT) history.lastRead = reader.readLong();
    else if (field === 3 && wire === WIRE_VARINT) history.readDuration = reader.readLong();
    else { noteUnknown(notes, field, '历史'); reader.skip(wire); }
  }
  return history;
}

function readTrackingFloat(reader: ProtoReader, notes: ParseNotes): number {
  const value = reader.readFloat();
  if (Number.isFinite(value)) return value;
  const warning = '备份中的进度记录含非有限的阅读进度或评分，已忽略异常数值';
  if (notes.warnings.length < 24 && !notes.warnings.includes(warning)) notes.warnings.push(warning);
  return 0;
}

function decodeTracking(reader: ProtoReader, notes: ParseNotes): BackupTracking {
  const tracking: BackupTracking = {
    syncId: 0, libraryId: '0', mediaIdInt: 0, trackingUrl: '', title: '',
    lastChapterRead: 0, totalChapters: 0, score: 0, status: 0,
    startedReadingDate: '0', finishedReadingDate: '0', private: false, mediaId: '0'
  };
  while (!reader.eof()) {
    const tag: number = reader.readTag();
    const field: number = fieldNumber(tag);
    const wire: number = wireType(tag);
    if (field === 1 && wire === WIRE_VARINT) tracking.syncId = reader.readInt();
    else if (field === 2 && wire === WIRE_VARINT) tracking.libraryId = reader.readLong();
    else if (field === 3 && wire === WIRE_VARINT) tracking.mediaIdInt = reader.readInt();
    else if (field === 4 && wire === WIRE_LENGTH) tracking.trackingUrl = reader.readString();
    else if (field === 5 && wire === WIRE_LENGTH) tracking.title = reader.readString();
    else if (field === 6 && wire === WIRE_FIXED32) tracking.lastChapterRead = readTrackingFloat(reader, notes);
    else if (field === 7 && wire === WIRE_VARINT) tracking.totalChapters = reader.readInt();
    else if (field === 8 && wire === WIRE_FIXED32) tracking.score = readTrackingFloat(reader, notes);
    else if (field === 9 && wire === WIRE_VARINT) tracking.status = reader.readInt();
    else if (field === 10 && wire === WIRE_VARINT) tracking.startedReadingDate = reader.readLong();
    else if (field === 11 && wire === WIRE_VARINT) tracking.finishedReadingDate = reader.readLong();
    else if (field === 12 && wire === WIRE_VARINT) tracking.private = reader.readBool();
    else if (field === 100 && wire === WIRE_VARINT) tracking.mediaId = reader.readLong();
    else { noteUnknown(notes, field, '进度记录'); reader.skip(wire); }
  }
  return tracking;
}

function newBackupManga(): BackupManga {
  return {
    source: '0', url: '', title: '', artist: undefined, author: undefined,
    description: undefined, genre: [], status: 0, thumbnailUrl: undefined,
    dateAdded: '0', viewer: 0, chapters: [], categories: [], tracking: [],
    favorite: true, chapterFlags: 0, viewerFlags: undefined, history: [],
    updateStrategy: 0, lastModifiedAt: '0', favoriteModifiedAt: undefined,
    excludedScanlators: [], version: '0', notes: '', initialized: false, memo: undefined
  };
}

function decodeMangaField(reader: ProtoReader, notes: ParseNotes, manga: BackupManga): void {
  const tag: number = reader.readTag();
  const field: number = fieldNumber(tag);
  const wire: number = wireType(tag);
  if (field === 1 && wire === WIRE_VARINT) manga.source = reader.readLong();
  else if (field === 2 && wire === WIRE_LENGTH) manga.url = reader.readString();
  else if (field === 3 && wire === WIRE_LENGTH) manga.title = reader.readString();
  else if (field === 4 && wire === WIRE_LENGTH) manga.artist = reader.readString();
  else if (field === 5 && wire === WIRE_LENGTH) manga.author = reader.readString();
  else if (field === 6 && wire === WIRE_LENGTH) manga.description = reader.readString();
  else if (field === 7 && wire === WIRE_LENGTH) manga.genre.push(reader.readString());
  else if (field === 8 && wire === WIRE_VARINT) manga.status = reader.readInt();
  else if (field === 9 && wire === WIRE_LENGTH) manga.thumbnailUrl = reader.readString();
  else if (field === 13 && wire === WIRE_VARINT) manga.dateAdded = reader.readLong();
  else if (field === 14 && wire === WIRE_VARINT) {
    const viewer: number = reader.readSmallVarint();
    manga.viewer = viewer <= 2147483647 ? viewer : 0;
  }
  else if (field === 16 && wire === WIRE_LENGTH) manga.chapters.push(decodeChapter(reader.subReader(), notes));
  else if (field === 17 && wire === WIRE_LENGTH) readPackedLongs(reader, manga.categories);
  else if (field === 17 && wire === WIRE_VARINT) manga.categories.push(reader.readLong());
  else if (field === 18 && wire === WIRE_LENGTH) manga.tracking.push(decodeTracking(reader.subReader(), notes));
  else if (field === 100 && wire === WIRE_VARINT) manga.favorite = reader.readBool();
  else if (field === 101 && wire === WIRE_VARINT) {
    const flags: number = reader.readSmallVarint();
    manga.chapterFlags = flags <= 2147483647 ? flags : 0;
  }
  else if (field === 103 && wire === WIRE_VARINT) {
    const flags: number = reader.readSmallVarint();
    manga.viewerFlags = flags <= 2147483647 ? flags : 0;
  }
  else if (field === 104 && wire === WIRE_LENGTH) manga.history.push(decodeHistory(reader.subReader(), notes));
  else if (field === 105 && wire === WIRE_VARINT) manga.updateStrategy = reader.readInt();
  else if (field === 106 && wire === WIRE_VARINT) manga.lastModifiedAt = reader.readLong();
  else if (field === 107 && wire === WIRE_VARINT) manga.favoriteModifiedAt = reader.readLong();
  else if (field === 108 && wire === WIRE_LENGTH) manga.excludedScanlators.push(reader.readString());
  else if (field === 109 && wire === WIRE_VARINT) manga.version = reader.readLong();
  else if (field === 110 && wire === WIRE_LENGTH) manga.notes = reader.readString();
  else if (field === 111 && wire === WIRE_VARINT) manga.initialized = reader.readBool();
  else if (field === 112 && wire === WIRE_LENGTH) manga.memo = reader.readBytes();
  else { noteUnknown(notes, field, '漫画'); reader.skip(wire); }
}

function decodeCategory(reader: ProtoReader, notes: ParseNotes): BackupCategory {
  const category: BackupCategory = { name: '', order: '0', id: '0', flags: '0' };
  while (!reader.eof()) {
    const tag: number = reader.readTag();
    const field: number = fieldNumber(tag);
    const wire: number = wireType(tag);
    if (field === 1 && wire === WIRE_LENGTH) category.name = reader.readString();
    else if (field === 2 && wire === WIRE_VARINT) category.order = reader.readLong();
    else if (field === 3 && wire === WIRE_VARINT) category.id = reader.readLong();
    else if (field === 100 && wire === WIRE_VARINT) category.flags = reader.readLong();
    else { noteUnknown(notes, field, '分类'); reader.skip(wire); }
  }
  return category;
}

function decodeSource(reader: ProtoReader, notes: ParseNotes): BackupSource {
  const source: BackupSource = { name: '', sourceId: '0' };
  while (!reader.eof()) {
    const tag: number = reader.readTag();
    const field: number = fieldNumber(tag);
    const wire: number = wireType(tag);
    if (field === 1 && wire === WIRE_LENGTH) source.name = reader.readString();
    else if (field === 2 && wire === WIRE_VARINT) source.sourceId = reader.readLong();
    else { noteUnknown(notes, field, '来源'); reader.skip(wire); }
  }
  return source;
}

function decodeExtensionStore(reader: ProtoReader, notes: ParseNotes): BackupExtensionStore {
  const store: BackupExtensionStore = {
    indexUrl: '', name: '', badgeLabel: undefined, contactWebsite: '',
    signingKey: '', contactDiscord: undefined, isLegacy: undefined, extensionListUrl: undefined
  };
  while (!reader.eof()) {
    const tag: number = reader.readTag();
    const field: number = fieldNumber(tag);
    const wire: number = wireType(tag);
    if (field === 1 && wire === WIRE_LENGTH) store.indexUrl = reader.readString();
    else if (field === 2 && wire === WIRE_LENGTH) store.name = reader.readString();
    else if (field === 3 && wire === WIRE_LENGTH) store.badgeLabel = reader.readString();
    else if (field === 4 && wire === WIRE_LENGTH) store.contactWebsite = reader.readString();
    else if (field === 5 && wire === WIRE_LENGTH) store.signingKey = reader.readString();
    else if (field === 6 && wire === WIRE_LENGTH) store.contactDiscord = reader.readString();
    else if (field === 7 && wire === WIRE_VARINT) store.isLegacy = reader.readBool();
    else if (field === 8 && wire === WIRE_LENGTH) store.extensionListUrl = reader.readString();
    else { noteUnknown(notes, field, '扩展仓库'); reader.skip(wire); }
  }
  return store;
}

class BackupMessageReader {
  private readonly reader: ProtoReader;
  private readonly notes: ParseNotes = { unknownFields: [], warnings: [] };
  private mangaReader?: ProtoReader;
  private manga?: BackupManga;
  private readonly backup: MihonBackup = {
    manga: [], categories: [], sources: [], preferences: 0,
    sourcePreferences: 0, extensionStores: [], unknownFields: [], warnings: []
  };

  constructor(bytes: Uint8Array) {
    this.reader = new ProtoReader(bytes, 0, bytes.length);
  }

  readNext(): boolean {
    if (this.mangaReader && this.manga && !this.mangaReader.eof()) {
      decodeMangaField(this.mangaReader, this.notes, this.manga);
      return true;
    }
    const reader = this.reader;
    if (reader.eof()) return false;
    const backup = this.backup;
    const notes = this.notes;
    const tag: number = reader.readTag();
    const field: number = fieldNumber(tag);
    const wire: number = wireType(tag);
    if (field === 1 && wire === WIRE_LENGTH) {
      this.mangaReader = reader.subReader();
      this.manga = newBackupManga();
      backup.manga.push(this.manga);
    }
    else if (field === 2 && wire === WIRE_LENGTH) backup.categories.push(decodeCategory(reader.subReader(), notes));
    else if (field === 101 && wire === WIRE_LENGTH) backup.sources.push(decodeSource(reader.subReader(), notes));
    else if (field === 104 && wire === WIRE_LENGTH) { reader.readLengthRange(); backup.preferences++; }
    else if (field === 105 && wire === WIRE_LENGTH) { reader.readLengthRange(); backup.sourcePreferences++; }
    else if (field === 106 && wire === WIRE_LENGTH) backup.extensionStores.push(decodeExtensionStore(reader.subReader(), notes));
    else if (field === EXPLICIT_CHAPTER_SOURCE_ORDER_FIELD && wire === WIRE_VARINT) {
      backup.explicitChapterSourceOrder = reader.readBool();
    }
    else if (field === HISTORY_CHAPTERS_ONLY_FIELD && wire === WIRE_VARINT) {
      backup.historyChaptersOnly = reader.readBool();
    }
    else { noteUnknown(notes, field, '备份根'); reader.skip(wire); }
    return true;
  }

  result(): MihonBackup {
    const backup = this.backup;
    const notes = this.notes;
    backup.unknownFields = notes.unknownFields;
    backup.warnings = notes.warnings;
    if (backup.preferences > 0) {
      backup.warnings.push(`备份含 ${backup.preferences} 项应用设置，出于安全未导入（不恢复登录令牌与未验证配置）`);
    }
    if (backup.sourcePreferences > 0) {
      backup.warnings.push(`备份含 ${backup.sourcePreferences} 组来源设置，出于安全未导入`);
    }
    if (backup.extensionStores.length > 0) {
      backup.warnings.push(`备份含 ${backup.extensionStores.length} 个扩展仓库地址，未自动执行或安装`);
    }
    return backup;
  }
}

// ---------------------------------------------------------------------------
// DEFLATE / gzip (RFC 1951 + RFC 1952), pure so real .tachibk files decode here
// ---------------------------------------------------------------------------

class BitReader {
  private readonly bytes: Uint8Array;
  private pos: number;
  private readonly end: number;
  private buffer: number = 0;
  private count: number = 0;

  constructor(bytes: Uint8Array, start: number, end: number) {
    this.bytes = bytes;
    this.pos = start;
    this.end = end;
  }

  readBits(n: number): number {
    while (this.count < n) {
      if (this.pos >= this.end) throw new Error('gzip 数据被截断：DEFLATE 位流提前结束');
      this.buffer |= this.bytes[this.pos++] << this.count;
      this.count += 8;
    }
    const mask: number = n === 0 ? 0 : (1 << n) - 1;
    const value: number = this.buffer & mask;
    this.buffer >>>= n;
    this.count -= n;
    return value;
  }

  alignByte(): void {
    this.buffer = 0;
    this.count = 0;
  }

  readByteAligned(): number {
    if (this.pos >= this.end) throw new Error('gzip 数据被截断：存储块字节越界');
    return this.bytes[this.pos++];
  }

  getBytes(): Uint8Array { return this.bytes; }
  getPos(): number { return this.pos; }
  advance(count: number): void {
    this.pos += count;
    if (this.pos > this.end) throw new Error('gzip 数据被截断：存储块内容越界');
  }
}

class ByteWriter {
  private buffer: Uint8Array;
  private length: number = 0;
  private readonly maxBytes: number;

  constructor(initial: number, maxBytes: number) {
    this.maxBytes = maxBytes;
    this.buffer = new Uint8Array(Math.max(initial, 1024));
  }

  private ensure(extra: number): void {
    const needed: number = this.length + extra;
    if (needed > this.maxBytes) {
      throw new Error(`解压总量超过安全上限 ${this.maxBytes} 字节，已拒绝`);
    }
    if (needed <= this.buffer.length) return;
    let capacity: number = this.buffer.length * 2;
    while (capacity < needed) capacity *= 2;
    const next: Uint8Array = new Uint8Array(Math.min(capacity, this.maxBytes));
    next.set(this.buffer.subarray(0, this.length));
    this.buffer = next;
  }

  writeByte(value: number): void {
    this.ensure(1);
    this.buffer[this.length++] = value & 0xff;
  }

  writeBytes(bytes: Uint8Array, start: number, count: number): void {
    this.ensure(count);
    this.buffer.set(bytes.subarray(start, start + count), this.length);
    this.length += count;
  }

  /** LZ77 back-reference copy (byte by byte, so overlapping distances are correct). */
  copyBack(distance: number, count: number): void {
    if (distance <= 0 || distance > this.length) throw new Error('gzip 数据损坏：无效的后向引用距离');
    this.ensure(count);
    let source: number = this.length - distance;
    for (let i: number = 0; i < count; i++) {
      this.buffer[this.length++] = this.buffer[source++];
    }
  }

  getLength(): number { return this.length; }

  toUint8Array(): Uint8Array {
    return this.length === this.buffer.length ? this.buffer : this.buffer.slice(0, this.length);
  }
}

interface HuffmanTable {
  count: number[];
  symbol: number[];
}

function buildHuffman(lengths: number[]): HuffmanTable {
  const count: number[] = zeros(16);
  for (let i: number = 0; i < lengths.length; i++) {
    if (lengths[i] > 0) count[lengths[i]]++;
  }
  count[0] = 0;
  const offsets: number[] = zeros(16);
  for (let len: number = 1; len < 15; len++) offsets[len + 1] = offsets[len] + count[len];
  const symbol: number[] = zeros(lengths.length);
  for (let i: number = 0; i < lengths.length; i++) {
    if (lengths[i] > 0) symbol[offsets[lengths[i]]++] = i;
  }
  const table: HuffmanTable = { count: count, symbol: symbol };
  return table;
}

function decodeSymbol(reader: BitReader, table: HuffmanTable): number {
  let code: number = 0;
  let first: number = 0;
  let index: number = 0;
  for (let len: number = 1; len <= 15; len++) {
    code |= reader.readBits(1);
    const count: number = table.count[len];
    if (code - first < count) return table.symbol[index + (code - first)];
    index += count;
    first = (first + count) << 1;
    code <<= 1;
  }
  throw new Error('gzip 数据损坏：无效的 Huffman 编码');
}

const LENGTH_BASE: number[] = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258];
const LENGTH_EXTRA: number[] = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0];
const DISTANCE_BASE: number[] = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577];
const DISTANCE_EXTRA: number[] = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13];
const CODE_LENGTH_ORDER: number[] = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15];

function fixedTables(): HuffmanTable[] {
  const literalLengths: number[] = zeros(288);
  for (let i: number = 0; i <= 143; i++) literalLengths[i] = 8;
  for (let i: number = 144; i <= 255; i++) literalLengths[i] = 9;
  for (let i: number = 256; i <= 279; i++) literalLengths[i] = 7;
  for (let i: number = 280; i <= 287; i++) literalLengths[i] = 8;
  const distanceLengths: number[] = zeros(32);
  for (let i: number = 0; i < 32; i++) distanceLengths[i] = 5;
  return [buildHuffman(literalLengths), buildHuffman(distanceLengths)];
}

function dynamicTables(reader: BitReader): HuffmanTable[] {
  const hlit: number = reader.readBits(5) + 257;
  const hdist: number = reader.readBits(5) + 1;
  const hclen: number = reader.readBits(4) + 4;
  if (hlit > 286 || hdist > 30) throw new Error('gzip 数据损坏：动态 Huffman 表长度非法');
  const codeLengths: number[] = zeros(19);
  for (let i: number = 0; i < hclen; i++) codeLengths[CODE_LENGTH_ORDER[i]] = reader.readBits(3);
  const codeTable: HuffmanTable = buildHuffman(codeLengths);
  const allLengths: number[] = [];
  while (allLengths.length < hlit + hdist) {
    const symbol: number = decodeSymbol(reader, codeTable);
    if (symbol <= 15) {
      allLengths.push(symbol);
    } else if (symbol === 16) {
      if (allLengths.length === 0) throw new Error('gzip 数据损坏：重复码长缺少前值');
      const previous: number = allLengths[allLengths.length - 1];
      const repeat: number = reader.readBits(2) + 3;
      for (let i: number = 0; i < repeat; i++) allLengths.push(previous);
    } else if (symbol === 17) {
      const repeat: number = reader.readBits(3) + 3;
      for (let i: number = 0; i < repeat; i++) allLengths.push(0);
    } else if (symbol === 18) {
      const repeat: number = reader.readBits(7) + 11;
      for (let i: number = 0; i < repeat; i++) allLengths.push(0);
    } else {
      throw new Error('gzip 数据损坏：无效码长符号');
    }
  }
  if (allLengths[256] === 0) throw new Error('gzip 数据损坏：缺少结束符号码长');
  const literalLengths: number[] = zeros(hlit);
  const distanceLengths: number[] = zeros(hdist);
  for (let i: number = 0; i < hlit; i++) literalLengths[i] = allLengths[i];
  for (let i: number = 0; i < hdist; i++) distanceLengths[i] = allLengths[hlit + i];
  return [buildHuffman(literalLengths), buildHuffman(distanceLengths)];
}

function inflateRaw(reader: BitReader, writer: ByteWriter): void {
  let last: number = 0;
  do {
    last = reader.readBits(1);
    const type: number = reader.readBits(2);
    if (type === 0) {
      reader.alignByte();
      const length: number = reader.readByteAligned() | (reader.readByteAligned() << 8);
      const complement: number = reader.readByteAligned() | (reader.readByteAligned() << 8);
      if ((length ^ 0xffff) !== complement) throw new Error('gzip 数据损坏：存储块长度校验失败');
      const start: number = reader.getPos();
      writer.writeBytes(reader.getBytes(), start, length);
      reader.advance(length);
    } else if (type === 1 || type === 2) {
      const tables: HuffmanTable[] = type === 1 ? fixedTables() : dynamicTables(reader);
      let symbol: number = decodeSymbol(reader, tables[0]);
      while (symbol !== 256) {
        if (symbol < 256) {
          writer.writeByte(symbol);
        } else {
          const index: number = symbol - 257;
          if (index < 0 || index >= LENGTH_BASE.length) throw new Error('gzip 数据损坏：无效长度符号');
          const length: number = LENGTH_BASE[index] + reader.readBits(LENGTH_EXTRA[index]);
          const distSymbol: number = decodeSymbol(reader, tables[1]);
          if (distSymbol < 0 || distSymbol >= DISTANCE_BASE.length) throw new Error('gzip 数据损坏：无效距离符号');
          const distance: number = DISTANCE_BASE[distSymbol] + reader.readBits(DISTANCE_EXTRA[distSymbol]);
          writer.copyBack(distance, length);
        }
        symbol = decodeSymbol(reader, tables[0]);
      }
    } else {
      throw new Error('gzip 数据损坏：保留的 DEFLATE 块类型');
    }
  } while (last === 0);
}

export function inflateRawExact(bytes: Uint8Array, expectedSize: number): Uint8Array {
  const reader: BitReader = new BitReader(bytes, 0, bytes.length);
  const writer: ByteWriter = new ByteWriter(expectedSize, expectedSize);
  inflateRaw(reader, writer);
  if (reader.getPos() !== bytes.length || writer.getLength() !== expectedSize) {
    throw new Error('DEFLATE 数据长度不一致');
  }
  return writer.toUint8Array();
}

export function inflateGzipMember(bytes: Uint8Array, maxBytes: number = MAX_DECOMPRESSED_BYTES): Uint8Array {
  if (bytes.length < 18) throw new Error('gzip 文件过短，不是有效的 .tachibk 备份');
  if (bytes[0] !== 0x1f || bytes[1] !== 0x8b) throw new Error('gzip 魔数不匹配');
  if (bytes[2] !== 8) throw new Error('gzip 使用了不支持的压缩方法');
  const flags: number = bytes[3];
  let pos: number = 10;
  if ((flags & 0x04) !== 0) {
    if (pos + 2 > bytes.length) throw new Error('gzip 数据被截断：FEXTRA 长度缺失');
    const extraLength: number = bytes[pos] | (bytes[pos + 1] << 8);
    pos += 2 + extraLength;
  }
  if ((flags & 0x08) !== 0) { while (pos < bytes.length && bytes[pos] !== 0) pos++; pos++; }
  if ((flags & 0x10) !== 0) { while (pos < bytes.length && bytes[pos] !== 0) pos++; pos++; }
  if ((flags & 0x02) !== 0) pos += 2;
  const trailerStart: number = bytes.length - 8;
  if (pos > trailerStart) throw new Error('gzip 头部声明的可选字段越界');
  const expectedCrc: number = (bytes[trailerStart] | (bytes[trailerStart + 1] << 8) |
    (bytes[trailerStart + 2] << 16) | (bytes[trailerStart + 3] << 24)) >>> 0;
  const isize: number = (bytes[trailerStart + 4] | (bytes[trailerStart + 5] << 8) |
    (bytes[trailerStart + 6] << 16) | (bytes[trailerStart + 7] << 24)) >>> 0;
  const reader: BitReader = new BitReader(bytes, pos, trailerStart);
  const writer: ByteWriter = new ByteWriter(Math.min(isize > 0 ? isize : 65536, maxBytes), maxBytes);
  inflateRaw(reader, writer);
  const output: Uint8Array = writer.toUint8Array();
  if (output.length !== isize) {
    throw new Error(`gzip 解压长度不一致：ISIZE=${isize}，实际=${output.length}`);
  }
  if (crc32(output) !== expectedCrc) throw new Error('gzip 完整性检查失败：CRC32 校验不匹配');
  return output;
}

export interface BackupPayload {
  protobuf: Uint8Array;
  diagnostics: DecodeDiagnostics;
}

export function unpackBackup(bytes: Uint8Array): BackupPayload {
  if (bytes.length > MAX_BACKUP_FILE_BYTES) {
    throw new Error(`备份文件超过安全上限 ${MAX_BACKUP_FILE_BYTES} 字节，已拒绝`);
  }
  if (bytes.length < 2) throw new Error('备份文件为空或过短');

  const first: number = bytes[0];
  const second: number = bytes[1];
  const jsonMagic: boolean = (first === 0x7b && (second === 0x7d || second === 0x22 || second === 0x0a));
  if (jsonMagic) {
    throw new Error('这是旧版 JSON 备份文件，当前版本仅支持 protobuf/gzip 格式');
  }

  const wasGzip: boolean = first === 0x1f && second === 0x8b;
  const protobuf: Uint8Array = wasGzip ? inflateGzipMember(bytes) : bytes;
  if (protobuf.length === 0) throw new Error('备份 protobuf 内容为空');

  const diagnostics: DecodeDiagnostics = {
    fileBytes: bytes.length,
    decompressedBytes: protobuf.length,
    wasGzip: wasGzip,
    protobufBytes: protobuf.length
  };
  return { protobuf: protobuf, diagnostics: diagnostics };
}

function parseError(error: Object): Error {
  return new Error(`备份 protobuf 解析失败：${error instanceof Error ? error.message : String(error)}`);
}

/** Decode a possibly gzip-wrapped Mihon backup. Throws Error with a user-readable message. */
export function decodeBackup(bytes: Uint8Array): DecodeResult {
  const payload = unpackBackup(bytes);
  const reader = new BackupMessageReader(payload.protobuf);
  try {
    while (reader.readNext()) {}
    return { backup: reader.result(), diagnostics: payload.diagnostics };
  } catch (error) {
    throw parseError(error);
  }
}

export async function parseBackupInSlices(protobuf: Uint8Array, diagnostics: DecodeDiagnostics): Promise<DecodeResult> {
  const reader = new BackupMessageReader(protobuf);
  let fields = 0;
  let deadline = Date.now() + 6;
  try {
    while (reader.readNext()) {
      if (++fields % 16 !== 0 || Date.now() < deadline) continue;
      await new Promise<void>((resolve: () => void) => setTimeout(resolve, 0));
      deadline = Date.now() + 6;
    }
    return { backup: reader.result(), diagnostics: diagnostics };
  } catch (error) {
    throw parseError(error);
  }
}
