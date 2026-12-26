/**
 * Pure ArkTS encoder for Mihon protobuf backups (.tachibk). Zero @ohos.*
 * imports so the Node harness can run this file verbatim.
 *
 * Wire format is pinned to the frozen Mihon 0.20.4 Kotlin models (see
 * mihon-main/app/src/main/java/eu/kanade/tachiyomi/data/backup/models/*.kt).
 * kotlinx.serialization.protobuf is constructed WITHOUT encodeDefaults, so a
 * field equal to its Kotlin default is OMITTED. The decoder in BackupCodec.ets
 * applies those same defaults. Honya writes a known source order of zero
 * explicitly so a round-trip can distinguish it from an unavailable ordinal.
 *
 * The gzip wrapper uses DEFLATE *stored* (uncompressed) blocks — valid per RFC
 * 1951, handled by BackupCodec.inflateRaw, and accepted by standard zlib. This
 * keeps the encoder small and dependency-free; it does not claim compression
 * ratio parity with okio's deflater.
 */

import {
  CHAPTER_RESUME_SCROLL_FIELD, CHAPTER_RESUME_TIME_FIELD,
  BackupCategory, BackupChapter, BackupExtensionStore, BackupHistory,
  BackupManga, BackupSource, BackupTracking, MihonBackup, EXPLICIT_CHAPTER_SOURCE_ORDER_FIELD, HISTORY_CHAPTERS_ONLY_FIELD,
  MAX_BACKUP_FILE_BYTES, crc32
} from './BackupCodec';

export { crc32 } from './BackupCodec';

const WIRE_VARINT: number = 0;
const WIRE_FIXED32: number = 5;
const WIRE_LENGTH: number = 2;
const MAX_STORED_BLOCK_BYTES: number = 65535;

// ---------------------------------------------------------------------------
// Byte sink
// ---------------------------------------------------------------------------

class ByteSink {
  private buffer: Uint8Array;
  private length: number = 0;

  constructor(capacity: number = 64) {
    this.buffer = new Uint8Array(capacity);
  }

  private ensure(extra: number): void {
    const needed: number = this.length + extra;
    if (needed <= this.buffer.length) return;
    let capacity: number = this.buffer.length * 2;
    while (capacity < needed) capacity *= 2;
    const next: Uint8Array = new Uint8Array(capacity);
    next.set(this.buffer.subarray(0, this.length));
    this.buffer = next;
  }

  writeByte(value: number): void {
    this.ensure(1);
    this.buffer[this.length++] = value & 0xff;
  }

  writeBytes(src: Uint8Array, start: number, count: number): void {
    this.ensure(count);
    const segment = start === 0 && count === src.length ? src : src.subarray(start, start + count);
    this.buffer.set(segment, this.length);
    this.length += count;
  }

  toUint8Array(): Uint8Array {
    return this.length === this.buffer.length ? this.buffer : this.buffer.slice(0, this.length);
  }
}

// ---------------------------------------------------------------------------
// Primitive encoders
// ---------------------------------------------------------------------------

/** Parse a signed decimal Long string into 8 little-endian two's-complement bytes. */
function decimalToLe(text: string): number[] {
  let s: string = text.trim();
  let negative: boolean = false;
  if (s.length > 0 && s.charAt(0) === '-') {
    negative = true;
    s = s.substring(1);
  } else if (s.length > 0 && s.charAt(0) === '+') {
    s = s.substring(1);
  }
  if (s.length === 0) s = '0';
  const le: number[] = [0, 0, 0, 0, 0, 0, 0, 0];
  for (let i: number = 0; i < s.length; i++) {
    const code: number = s.charCodeAt(i) - 48;
    if (code < 0 || code > 9) throw new Error(`备份 Long 字段不是合法十进制数：${text}`);
    let carry: number = code;
    for (let j: number = 0; j < 8; j++) {
      const value: number = le[j] * 10 + carry;
      le[j] = value & 0xff;
      carry = Math.floor(value / 256);
    }
    if (carry !== 0) throw new Error(`备份 Long 字段超出 64 位范围：${text}`);
  }
  if (negative) {
    let c: number = 1;
    for (let i: number = 0; i < 8; i++) {
      const value: number = (~le[i] & 0xff) + c;
      le[i] = value & 0xff;
      c = value > 0xff ? 1 : 0;
    }
  }
  // Validate the signed int64 range: a non-negative value must have bit 63
  // clear, a negative one must have bit 63 set. Without this, 2^63 would be
  // silently emitted and decoded back as -2^63, and -2^63-1 would wrap to a
  // positive number. Failing loudly is required by design §14 (no silent
  // corruption of source ids / timestamps).
  const signBit: boolean = (le[7] & 0x80) !== 0;
  if (signBit !== negative) {
    throw new Error(`备份 Long 字段超出有符号 64 位范围：${text}`);
  }
  return le;
}

/**
 * LEB128 of a signed 64-bit decimal string. Negative values are sign-extended
 * to the full 10 bytes (protobuf int64), matching kotlinx and the decoder's
 * varintBytesToDecimal (which reads the low 32 bits for Int fields).
 * Bits above 63 are zero: -1 encodes as ff*9 + 01, not ff*10.
 */
export function decimalToVarint(text: string): number[] {
  const out: number[] = [];
  let value = Number(text);
  if (Number.isSafeInteger(value) && value >= 0 && String(value) === text) {
    while (value >= 128) {
      out.push((value % 128) | 0x80);
      value = Math.floor(value / 128);
    }
    out.push(value);
    return out;
  }
  const le: number[] = decimalToLe(text);
  let pos: number = 0;
  while (true) {
    let byte: number = 0;
    for (let k: number = 0; k < 7; k++) {
      const idx: number = pos + k;
      if (idx < 64) byte |= ((le[idx >>> 3] >>> (idx & 7)) & 1) << k;
    }
    pos += 7;
    let more: boolean = false;
    for (let idx: number = pos; idx < 64; idx++) {
      if (((le[idx >>> 3] >>> (idx & 7)) & 1) === 1) { more = true; break; }
    }
    if (more) out.push(byte | 0x80);
    else { out.push(byte); break; }
  }
  return out;
}

/** Exact IEEE-754 binary32 bits, computed with plain arithmetic (no DataView). */
export function float32Bits(value: number): number {
  if (value !== value) return 0x7fc00000;          // NaN
  if (value === Number.POSITIVE_INFINITY) return 0x7f800000;
  if (value === Number.NEGATIVE_INFINITY) return 0xff800000;
  if (value === 0) return 0;                       // -0 collapses to +0
  const sign: number = value < 0 ? 1 : 0;
  const abs: number = Math.abs(value);
  let e: number = 0;
  let m: number = abs;
  while (m >= 2) { m = m / 2; e++; }
  while (m < 1) { m = m * 2; e--; }
  // Now 1 <= m < 2 and abs = m * 2^e.
  if (e > 127) return ((sign << 31) | 0x7f800000) >>> 0;
  let expField: number;
  let mantissa: number;
  if (e >= -126) {
    let frac: number = (m - 1) * 8388608;
    mantissa = Math.round(frac);
    if (mantissa >= 8388608) {
      mantissa = 0;
      e++;
      if (e > 127) return ((sign << 31) | 0x7f800000) >>> 0;
    }
    expField = e + 127;
  } else {
    // Subnormal: value / 2^-149. `Math.pow(2,149)` is exact in float64.
    const scaled: number = abs * Math.pow(2, 149);
    mantissa = Math.round(scaled);
    if (mantissa >= 8388608) { expField = 1; mantissa = 0; }
    else expField = 0;
  }
  return ((sign << 31) | ((expField & 0xff) << 23) | (mantissa & 0x7fffff)) >>> 0;
}

/** UTF-8 encode without @ohos.util.TextDecoder/TextEncoder, so this stays pure. */
export function encodeUtf8(text: string): Uint8Array {
  const sink: ByteSink = new ByteSink();
  for (let i: number = 0; i < text.length; i++) {
    let cp: number = text.charCodeAt(i);
    if (cp >= 0xd800 && cp <= 0xdbff && i + 1 < text.length) {
      const low: number = text.charCodeAt(i + 1);
      if (low >= 0xdc00 && low <= 0xdfff) {
        cp = 0x10000 + ((cp - 0xd800) << 10) + (low - 0xdc00);
        i++;
      }
    }
    if (cp < 0x80) {
      sink.writeByte(cp);
    } else if (cp < 0x800) {
      sink.writeByte(0xc0 | (cp >>> 6));
      sink.writeByte(0x80 | (cp & 0x3f));
    } else if (cp < 0x10000) {
      sink.writeByte(0xe0 | (cp >>> 12));
      sink.writeByte(0x80 | ((cp >>> 6) & 0x3f));
      sink.writeByte(0x80 | (cp & 0x3f));
    } else {
      sink.writeByte(0xf0 | (cp >>> 18));
      sink.writeByte(0x80 | ((cp >>> 12) & 0x3f));
      sink.writeByte(0x80 | ((cp >>> 6) & 0x3f));
      sink.writeByte(0x80 | (cp & 0x3f));
    }
  }
  return sink.toUint8Array();
}

// ---------------------------------------------------------------------------
// Protobuf field writer
// ---------------------------------------------------------------------------

class ProtoWriter {
  private readonly sink: ByteSink = new ByteSink();

  private writeSmallVarint(value: number): void {
    let v: number = value >>> 0;
    while (v >= 128) {
      this.sink.writeByte((v & 0x7f) | 0x80);
      v = Math.floor(v / 128);
    }
    this.sink.writeByte(v);
  }

  private writeRaw(raw: number[]): void {
    for (let i: number = 0; i < raw.length; i++) this.sink.writeByte(raw[i]);
  }

  private tag(field: number, wire: number): void {
    this.writeSmallVarint((field << 3) | wire);
  }

  writeLong(field: number, decimal: string): void {
    this.tag(field, WIRE_VARINT);
    this.writeRaw(decimalToVarint(decimal));
  }

  writeInt(field: number, value: number): void {
    this.tag(field, WIRE_VARINT);
    this.writeRaw(decimalToVarint(String(Math.trunc(value))));
  }

  writeBool(field: number, value: boolean): void {
    this.tag(field, WIRE_VARINT);
    this.writeSmallVarint(value ? 1 : 0);
  }

  writeFloat(field: number, value: number): void {
    if (!Number.isFinite(value)) return;
    const rounded = Math.fround(value);
    if (!Number.isFinite(rounded)) return;
    this.tag(field, WIRE_FIXED32);
    const bits: number = float32Bits(rounded);
    this.sink.writeByte(bits & 0xff);
    this.sink.writeByte((bits >>> 8) & 0xff);
    this.sink.writeByte((bits >>> 16) & 0xff);
    this.sink.writeByte((bits >>> 24) & 0xff);
  }

  writeString(field: number, value: string): void {
    const bytes: Uint8Array = encodeUtf8(value);
    this.writeLengthDelimited(field, bytes);
  }

  writeLengthDelimited(field: number, payload: Uint8Array): void {
    this.tag(field, WIRE_LENGTH);
    this.writeSmallVarint(payload.length);
    this.sink.writeBytes(payload, 0, payload.length);
  }

  append(payload: Uint8Array): void {
    this.sink.writeBytes(payload, 0, payload.length);
  }

  toUint8Array(): Uint8Array { return this.sink.toUint8Array(); }
}

/** Long field whose Kotlin default is 0 — omitted when equal to the default. */
function writeLongDefault(w: ProtoWriter, field: number, value: string, def: string): void {
  if (value.trim() !== def) w.writeLong(field, value);
}

function writeIntDefault(w: ProtoWriter, field: number, value: number, def: number): void {
  if (value !== def) w.writeInt(field, value);
}

function writeBoolDefault(w: ProtoWriter, field: number, value: boolean, def: boolean): void {
  if (value !== def) w.writeBool(field, value);
}

function writeStringDefault(w: ProtoWriter, field: number, value: string, def: string): void {
  if (value !== def) w.writeString(field, value);
}

// ---------------------------------------------------------------------------
// Message encoders (fields in ascending ProtoNumber order)
// ---------------------------------------------------------------------------

function encodeChapter(chapter: BackupChapter): Uint8Array {
  const w: ProtoWriter = new ProtoWriter();
  w.writeString(1, chapter.url);                       // required
  w.writeString(2, chapter.name);                      // required
  if (chapter.scanlator !== undefined) w.writeString(3, chapter.scanlator);
  writeBoolDefault(w, 4, chapter.read, false);
  writeBoolDefault(w, 5, chapter.bookmark, false);
  writeLongDefault(w, 6, chapter.lastPageRead, '0');
  writeLongDefault(w, 7, chapter.dateFetch, '0');
  writeLongDefault(w, 8, chapter.dateUpload, '0');
  if (chapter.chapterNumber !== undefined) w.writeFloat(9, chapter.chapterNumber);
  if (chapter.sourceOrder !== undefined) w.writeLong(10, chapter.sourceOrder);
  writeLongDefault(w, 11, chapter.lastModifiedAt, '0');
  writeLongDefault(w, 12, chapter.version, '0');
  if (chapter.memo !== undefined && chapter.memo.length > 0) w.writeLengthDelimited(13, chapter.memo);
  if (chapter.resumeUpdatedAt !== undefined) w.writeLong(CHAPTER_RESUME_TIME_FIELD, chapter.resumeUpdatedAt);
  if (chapter.resumeScrollRatio !== undefined) w.writeFloat(CHAPTER_RESUME_SCROLL_FIELD, chapter.resumeScrollRatio);
  return w.toUint8Array();
}

function encodeHistory(history: BackupHistory): Uint8Array {
  const w: ProtoWriter = new ProtoWriter();
  w.writeString(1, history.url);                      // required
  w.writeLong(2, history.lastRead);                   // required
  writeLongDefault(w, 3, history.readDuration, '0');
  return w.toUint8Array();
}

function encodeTracking(tracking: BackupTracking): Uint8Array {
  const w: ProtoWriter = new ProtoWriter();
  writeIntDefault(w, 1, tracking.syncId, 0);
  writeLongDefault(w, 2, tracking.libraryId, '0');
  writeIntDefault(w, 3, tracking.mediaIdInt, 0);
  writeStringDefault(w, 4, tracking.trackingUrl, '');
  writeStringDefault(w, 5, tracking.title, '');
  if (tracking.lastChapterRead !== 0) w.writeFloat(6, tracking.lastChapterRead);
  writeIntDefault(w, 7, tracking.totalChapters, 0);
  if (tracking.score !== 0) w.writeFloat(8, tracking.score);
  writeIntDefault(w, 9, tracking.status, 0);
  writeLongDefault(w, 10, tracking.startedReadingDate, '0');
  writeLongDefault(w, 11, tracking.finishedReadingDate, '0');
  writeBoolDefault(w, 12, tracking.private, false);
  writeLongDefault(w, 100, tracking.mediaId, '0');
  return w.toUint8Array();
}

function writeChapters(w: ProtoWriter, chapters: BackupChapter[]): void {
  for (const chapter of chapters) w.writeLengthDelimited(16, encodeChapter(chapter));
}

function writeHistory(w: ProtoWriter, history: BackupHistory[]): void {
  for (const entry of history) w.writeLengthDelimited(104, encodeHistory(entry));
}

export function encodeChapterFields(chapters: BackupChapter[]): Uint8Array {
  const w = new ProtoWriter();
  writeChapters(w, chapters);
  return w.toUint8Array();
}

export function encodeHistoryFields(history: BackupHistory[]): Uint8Array {
  const w = new ProtoWriter();
  writeHistory(w, history);
  return w.toUint8Array();
}

function encodeManga(manga: BackupManga, chapterFields?: ArrayBuffer[], historyFields?: ArrayBuffer[]): Uint8Array {
  const w: ProtoWriter = new ProtoWriter();
  w.writeLong(1, manga.source);                       // required
  w.writeString(2, manga.url);                        // required
  writeStringDefault(w, 3, manga.title, '');
  if (manga.artist !== undefined) w.writeString(4, manga.artist);
  if (manga.author !== undefined) w.writeString(5, manga.author);
  if (manga.description !== undefined) w.writeString(6, manga.description);
  for (let i: number = 0; i < manga.genre.length; i++) w.writeString(7, manga.genre[i]);
  writeIntDefault(w, 8, manga.status, 0);
  if (manga.thumbnailUrl !== undefined) w.writeString(9, manga.thumbnailUrl);
  writeLongDefault(w, 13, manga.dateAdded, '0');
  writeIntDefault(w, 14, manga.viewer, 0);
  if (chapterFields) {
    for (const bytes of chapterFields) w.append(new Uint8Array(bytes));
  } else {
    writeChapters(w, manga.chapters);
  }
  // Field 17 (List<Long> categories) is PACKED in kotlinx protobuf.
  if (manga.categories.length > 0) {
    const sink: ByteSink = new ByteSink();
    for (let i: number = 0; i < manga.categories.length; i++) {
      const raw: number[] = decimalToVarint(manga.categories[i]);
      for (let k: number = 0; k < raw.length; k++) sink.writeByte(raw[k]);
    }
    w.writeLengthDelimited(17, sink.toUint8Array());
  }
  for (let i: number = 0; i < manga.tracking.length; i++) {
    w.writeLengthDelimited(18, encodeTracking(manga.tracking[i]));
  }
  writeBoolDefault(w, 100, manga.favorite, true);     // Kotlin default is true
  writeIntDefault(w, 101, manga.chapterFlags, 0);
  if (manga.viewerFlags !== undefined) w.writeInt(103, manga.viewerFlags);
  if (historyFields) {
    for (const bytes of historyFields) w.append(new Uint8Array(bytes));
  } else {
    writeHistory(w, manga.history);
  }
  writeIntDefault(w, 105, manga.updateStrategy, 0);
  writeLongDefault(w, 106, manga.lastModifiedAt, '0');
  if (manga.favoriteModifiedAt !== undefined) w.writeLong(107, manga.favoriteModifiedAt);
  for (let i: number = 0; i < manga.excludedScanlators.length; i++) {
    w.writeString(108, manga.excludedScanlators[i]);
  }
  writeLongDefault(w, 109, manga.version, '0');
  writeStringDefault(w, 110, manga.notes, '');
  writeBoolDefault(w, 111, manga.initialized, false);
  if (manga.memo !== undefined && manga.memo.length > 0) w.writeLengthDelimited(112, manga.memo);
  return w.toUint8Array();
}

export function encodeMangaWithFields(manga: BackupManga, chapters: ArrayBuffer[], history: ArrayBuffer[]): Uint8Array {
  const w = new ProtoWriter();
  w.writeLengthDelimited(1, encodeManga(manga, chapters, history));
  return w.toUint8Array();
}

function encodeCategory(category: BackupCategory): Uint8Array {
  const w: ProtoWriter = new ProtoWriter();
  w.writeString(1, category.name);                    // required
  writeLongDefault(w, 2, category.order, '0');
  writeLongDefault(w, 3, category.id, '0');
  writeLongDefault(w, 100, category.flags, '0');
  return w.toUint8Array();
}

function encodeSource(source: BackupSource): Uint8Array {
  const w: ProtoWriter = new ProtoWriter();
  writeStringDefault(w, 1, source.name, '');
  w.writeLong(2, source.sourceId);                    // required
  return w.toUint8Array();
}

function encodeExtensionStore(store: BackupExtensionStore): Uint8Array {
  const w: ProtoWriter = new ProtoWriter();
  w.writeString(1, store.indexUrl);                   // required (no default)
  w.writeString(2, store.name);                       // required
  if (store.badgeLabel !== undefined) w.writeString(3, store.badgeLabel);
  w.writeString(4, store.contactWebsite);             // required
  w.writeString(5, store.signingKey);                 // required
  if (store.contactDiscord !== undefined) w.writeString(6, store.contactDiscord);
  if (store.isLegacy !== undefined) w.writeBool(7, store.isLegacy);
  if (store.extensionListUrl !== undefined) w.writeString(8, store.extensionListUrl);
  return w.toUint8Array();
}

/** Encode the root Backup message as raw protobuf bytes (no gzip wrapper). */
export function encodeBackupProtobuf(backup: MihonBackup): Uint8Array {
  const w: ProtoWriter = new ProtoWriter();
  // Field 1: backupManga (required List, one length-delimited entry each).
  for (let i: number = 0; i < backup.manga.length; i++) {
    w.writeLengthDelimited(1, encodeManga(backup.manga[i]));
  }
  // Field 2: backupCategories.
  for (let i: number = 0; i < backup.categories.length; i++) {
    w.writeLengthDelimited(2, encodeCategory(backup.categories[i]));
  }
  // Field 101: backupSources.
  for (let i: number = 0; i < backup.sources.length; i++) {
    w.writeLengthDelimited(101, encodeSource(backup.sources[i]));
  }
  // Fields 104 / 105 (app + source preferences) are deliberately NOT written:
  // design §10 forbids exporting login tokens and unverified settings. The
  // decoder only counts them, so omitting is lossless for our own round-trip.
  // Field 106: extensionStores (addresses only, never auto-executed).
  for (let i: number = 0; i < backup.extensionStores.length; i++) {
    w.writeLengthDelimited(106, encodeExtensionStore(backup.extensionStores[i]));
  }
  if (backup.explicitChapterSourceOrder) w.writeBool(EXPLICIT_CHAPTER_SOURCE_ORDER_FIELD, true);
  if (backup.historyChaptersOnly) w.writeBool(HISTORY_CHAPTERS_ONLY_FIELD, true);
  return w.toUint8Array();
}

// ---------------------------------------------------------------------------
// gzip wrapper (RFC 1952 + stored DEFLATE blocks)
// ---------------------------------------------------------------------------

/** Wrap bytes in a single gzip member using stored (uncompressed) DEFLATE blocks. */
export function gzipBytes(data: Uint8Array): Uint8Array {
  const out: ByteSink = new ByteSink(data.length + gzipFramingBytes(data.length));
  // Header: magic, CM=8, FLG=0 (no optional fields), MTIME=0, XFL=0, OS=0xff.
  out.writeByte(0x1f); out.writeByte(0x8b); out.writeByte(8); out.writeByte(0);
  out.writeByte(0); out.writeByte(0); out.writeByte(0); out.writeByte(0);
  out.writeByte(0); out.writeByte(0xff);
  if (data.length === 0) {
    out.writeByte(1);            // BFINAL=1, BTYPE=00
    out.writeByte(0); out.writeByte(0); out.writeByte(0xff); out.writeByte(0xff);
  } else {
    let pos: number = 0;
    while (pos < data.length) {
      const remaining: number = data.length - pos;
      const chunk: number = Math.min(remaining, MAX_STORED_BLOCK_BYTES);
      const finalBlock: number = (pos + chunk >= data.length) ? 1 : 0;
      out.writeByte(finalBlock);  // BFINAL in bit 0, BTYPE=00 in bits 1..2
      out.writeByte(chunk & 0xff);
      out.writeByte((chunk >>> 8) & 0xff);
      out.writeByte((~chunk) & 0xff);
      out.writeByte(((~chunk) >>> 8) & 0xff);
      out.writeBytes(data, pos, chunk);
      pos += chunk;
    }
  }
  const crc: number = crc32(data);
  out.writeByte(crc & 0xff);
  out.writeByte((crc >>> 8) & 0xff);
  out.writeByte((crc >>> 16) & 0xff);
  out.writeByte((crc >>> 24) & 0xff);
  const size: number = data.length >>> 0;
  out.writeByte(size & 0xff);
  out.writeByte((size >>> 8) & 0xff);
  out.writeByte((size >>> 16) & 0xff);
  out.writeByte((size >>> 24) & 0xff);
  return out.toUint8Array();
}

function gzipFramingBytes(length: number): number {
  return 18 + 5 * Math.max(1, Math.ceil(length / MAX_STORED_BLOCK_BYTES));
}

export function wrapBackupProtobuf(protobuf: Uint8Array, useGzip: boolean): Uint8Array {
  const framingBytes: number = useGzip ? gzipFramingBytes(protobuf.length) : 0;
  if (protobuf.length + framingBytes > MAX_BACKUP_FILE_BYTES) {
    throw new Error(`备份超过可恢复的文件大小（${MAX_BACKUP_FILE_BYTES / (1024 * 1024)} MB）`);
  }
  return useGzip ? gzipBytes(protobuf) : protobuf;
}

/** Encode a backup to .tachibk bytes. `useGzip` defaults to true (Mihon's format). */
export function encodeBackup(backup: MihonBackup, useGzip: boolean = true): Uint8Array {
  return wrapBackupProtobuf(encodeBackupProtobuf(backup), useGzip);
}
