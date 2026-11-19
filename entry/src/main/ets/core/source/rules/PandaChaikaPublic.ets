import http from '@ohos.net.http';
import util from '@ohos.util';
import { inflateRawExact } from '../../backup/BackupCodec';
import { crc32 } from '../../backup/BackupEncoder';
import { PageDescriptor } from '../../domain/Models';
import { SourceChapter, SourceMangaDetails } from '../SourceAdapterContracts';
import { HopResponse, httpResponseHeader, requestHttpHop } from './LegadoHttp';

export const PANDA_ORIGIN: string = 'https://panda.chaika.moe';
export const PANDA_PAGE_PREFIX: string = 'panda-archive-public://';
const ARCHIVE: RegExp = /^https:\/\/panda\.chaika\.moe\/archive\/([1-9]\d{0,9})\/?$/;
const PAGE: RegExp = /^panda-archive-public:\/\/([1-9]\d{0,9})\/(\d{1,10})\/(\d{1,10})\/(\d{1,10})\/(\d{1,10})\/(0|8)\/(\d{1,10})$/;
const RANGE: RegExp = /^bytes (\d+)-(\d+)\/(\d+)$/;
const MAX_PAGE_BYTES: number = 5 * 1024 * 1024;
const MAX_DIRECTORY: number = 2 * 1024 * 1024;
const MAX_PAGES: number = 2000;
const TAIL_BYTES: number = 65557;

interface PandaListEntry {
  id?: number;
}

interface PandaCatalogue {
  has_next?: boolean;
}

interface PandaArchive {
  download?: string;
  title?: string;
  tags?: string[];
  category?: string;
  filecount?: number;
  posted?: number;
  expunged?: boolean;
}

interface PandaPart {
  start: number;
  end: number;
  total: number;
  data: ArrayBuffer;
}

interface PandaEntry {
  name: string;
  offset: number;
  compressed: number;
  size: number;
  method: number;
  crc: number;
}

export function pandaArchivePath(value: Object | undefined): string {
  const item: PandaListEntry | undefined = value as PandaListEntry | undefined;
  return item?.id && /^[1-9]\d{0,9}$/.test(String(item.id)) ? '/archive/' + item.id + '/' : '';
}

export function pandaArchiveHasNext(value: Object | undefined): boolean {
  return (value as PandaCatalogue | undefined)?.has_next === true;
}

export function pandaArchiveApi(address: string): string {
  return PANDA_ORIGIN + '/api?archive=' + archiveId(address);
}

export function pandaArchiveDetails(value: Object | undefined, address: string, remoteId: string, sourceId: string): SourceMangaDetails {
  const id: string = archiveId(address);
  const data: PandaArchive = readArchive(value, id);
  const tags: string[] = Array.isArray(data.tags) ? data.tags : [];
  const creators: string[] = tags.filter((tag: string): boolean => typeof tag === 'string' && /^(?:artist|group):/.test(tag))
    .map((tag: string): string => tag.substring(tag.indexOf(':') + 1).replace(/_/g, ' '));
  return {
    remoteId, sourceId, title: data.title ?? '', detailUrl: address, author: creators.join(', ') || undefined,
    coverUri: 'https://static.chaika.moe/media/images/thumbs/archive_' + id + '/thumb2.jpg',
    description: Number.isSafeInteger(data.filecount) ? data.filecount + ' pages' : undefined,
    genres: data.category ? [data.category] : undefined, status: 'completed'
  };
}

export function pandaArchiveChapters(value: Object | undefined, address: string): SourceChapter[] {
  const data: PandaArchive = readArchive(value, archiveId(address));
  return [{ remoteId: address, name: '圖集', chapterNumber: 1, url: address,
    dateUploaded: Number.isFinite(data.posted) ? Number(data.posted) * 1000 : undefined }];
}

function readArchive(value: Object | undefined, id: string): PandaArchive {
  const data: PandaArchive | undefined = value as PandaArchive | undefined;
  if (!data || typeof data.title !== 'string' || !data.title.trim() || data.expunged === true ||
    (data.download !== '/archive/' + id + '/download/' && data.download !== downloadAddress(id))) {
    throw new Error('PandaChaika 未返回公开档案');
  }
  return data;
}

export async function pandaArchivePages(address: string): Promise<PageDescriptor[]> {
  const id: string = archiveId(address);
  const download: string = downloadAddress(id);
  const initial: PandaPart = await readDirectoryPart(download, 'bytes=-' + TAIL_BYTES, TAIL_BYTES);
  const tail: DataView = new DataView(initial.data);
  const eocd: number = locateDirectoryEnd(tail);
  if (eocd < 0 || initial.end !== initial.total - 1 || initial.start !== Math.max(0, initial.total - TAIL_BYTES)) {
    throw new Error('PandaChaika 公开档案 ZIP 尾部无效');
  }
  const count: number = tail.getUint16(eocd + 10, true);
  const size: number = tail.getUint32(eocd + 12, true);
  const start: number = tail.getUint32(eocd + 16, true);
  if (count === 0 || count > MAX_PAGES || size < 46 * count || size > MAX_DIRECTORY ||
    tail.getUint16(eocd + 4, true) !== 0 || tail.getUint16(eocd + 6, true) !== 0 ||
    tail.getUint16(eocd + 8, true) !== count || start + size !== initial.start + eocd) {
    throw new Error('PandaChaika 公开档案 ZIP 目录无效');
  }
  let directory: DataView;
  if (start >= initial.start) {
    directory = new DataView(initial.data, start - initial.start, size);
  } else {
    const end: number = start + size - 1;
    const part: PandaPart = await readDirectoryPart(download, 'bytes=' + start + '-' + end, size);
    verifyRange(part, start, end, initial.total);
    directory = new DataView(part.data);
  }
  const entries: PandaEntry[] = readEntries(directory, count, start);
  if (entries.length === 0) throw new Error('PandaChaika 公开档案没有可读图片');
  entries.sort((one: PandaEntry, two: PandaEntry): number => {
    const left: string = one.name.toLowerCase();
    const right: string = two.name.toLowerCase();
    return left < right ? -1 : left > right ? 1 : 0;
  });
  return entries.map((entry: PandaEntry, index: number): PageDescriptor => ({
    index,
    url: PANDA_PAGE_PREFIX + [id, initial.total, entry.offset, entry.compressed, entry.size, entry.method, entry.crc].join('/')
  }));
}

export async function readPandaArchiveImage(descriptor: string,
  fetchPart: (address: string, range: string) => Promise<HopResponse>): Promise<ArrayBuffer> {
  const match: RegExpExecArray | null = PAGE.exec(descriptor);
  if (!match) throw new Error('PandaChaika 公开档案页图地址无效');
  const total: number = Number(match[2]);
  const offset: number = Number(match[3]);
  const compressed: number = Number(match[4]);
  const size: number = Number(match[5]);
  const method: number = Number(match[6]);
  const checksum: number = Number(match[7]);
  if (compressed > MAX_PAGE_BYTES || size > MAX_PAGE_BYTES) throw new Error('PandaChaika 页图超过 5 MB 读取上限');
  if (total > 0xffffffff || compressed < 1 || size < 1 ||
    offset + 30 + compressed >= total || checksum > 0xffffffff) throw new Error('PandaChaika 公开页图范围无效');
  const address: string = downloadAddress(match[1]);
  const header: PandaPart = readResponse(await fetchPart(address, 'bytes=' + offset + '-' + (offset + 29)), 30);
  verifyRange(header, offset, offset + 29, total);
  const local: DataView = new DataView(header.data);
  if (local.getUint32(0, true) !== 0x04034b50 || (local.getUint16(6, true) & 1) !== 0 || local.getUint16(8, true) !== method) {
    throw new Error('PandaChaika 公开页图本地记录无效');
  }
  const start: number = offset + 30 + local.getUint16(26, true) + local.getUint16(28, true);
  const end: number = start + compressed - 1;
  if (end >= total) throw new Error('PandaChaika 公开页图数据越界');
  const part: PandaPart = readResponse(await fetchPart(address, 'bytes=' + start + '-' + end), compressed);
  verifyRange(part, start, end, total);
  const bytes: Uint8Array = new Uint8Array(part.data);
  const restored: Uint8Array = method === 0 ? bytes : inflateRawExact(bytes, size);
  if (restored.length !== size || crc32(restored) !== checksum) throw new Error('PandaChaika 公开页图 CRC 无效');
  return restored.buffer.slice(restored.byteOffset, restored.byteOffset + restored.byteLength);
}

function archiveId(address: string): string {
  const id: string = ARCHIVE.exec(address)?.[1] ?? '';
  if (!id) throw new Error('PandaChaika 官方档案地址无效');
  return id;
}

function downloadAddress(id: string): string { return PANDA_ORIGIN + '/archive/' + id + '/download/'; }

async function readDirectoryPart(url: string, range: string, limit: number): Promise<PandaPart> {
  const response: HopResponse = await requestHttpHop(url, {
    method: http.RequestMethod.GET, header: { 'Range': range, 'Accept-Encoding': 'identity', 'Referer': PANDA_ORIGIN + '/' },
    expectDataType: http.HttpDataType.ARRAY_BUFFER, maxLimit: limit,
    connectTimeout: 12000, readTimeout: 18000
  });
  return readResponse(response, limit);
}

function readResponse(response: HopResponse, limit: number): PandaPart {
  const range: RegExpExecArray | null = RANGE.exec(httpResponseHeader(response, 'content-range'));
  const data: string | Object | ArrayBuffer | undefined = response.result;
  if (response.responseCode !== 206 || !range || !(data instanceof ArrayBuffer) || data.byteLength < 1 || data.byteLength > limit) {
    throw new Error('PandaChaika 官方档案未返回所需字节范围');
  }
  const start: number = Number(range[1]);
  const end: number = Number(range[2]);
  const total: number = Number(range[3]);
  if (!Number.isSafeInteger(total) || total > 0xffffffff || total <= end || end - start + 1 !== data.byteLength) {
    throw new Error('PandaChaika 官方档案返回范围无效');
  }
  return { start, end, total, data };
}

function verifyRange(part: PandaPart, start: number, end: number, total: number): void {
  if (part.start !== start || part.end !== end || part.total !== total) throw new Error('PandaChaika 官方档案已变更或范围不符');
}

function locateDirectoryEnd(view: DataView): number {
  for (let at: number = view.byteLength - 22; at >= 0; at--) {
    if (view.getUint32(at, true) === 0x06054b50 && at + 22 + view.getUint16(at + 20, true) === view.byteLength) return at;
  }
  return -1;
}

function readEntries(view: DataView, count: number, centralStart: number): PandaEntry[] {
  const entries: PandaEntry[] = [];
  const seen: Set<number> = new Set<number>();
  let at: number = 0;
  const decode = util.TextDecoder.create('utf-8');
  for (let i: number = 0; i < count; i++) {
    if (at + 46 > view.byteLength || view.getUint32(at, true) !== 0x02014b50) throw new Error('PandaChaika 档案目录项目无效');
    const length: number = view.getUint16(at + 28, true);
    const next: number = at + 46 + length + view.getUint16(at + 30, true) + view.getUint16(at + 32, true);
    if (length < 1 || length > 1024 || next > view.byteLength) throw new Error('PandaChaika 档案名称无效');
    const name: string = decode.decodeToString(new Uint8Array(view.buffer, view.byteOffset + at + 46, length));
    if (/\.(?:jpe?g|png|webp|gif|avif)$/i.test(name)) {
      const flags: number = view.getUint16(at + 8, true);
      const method: number = view.getUint16(at + 10, true);
      const crc: number = view.getUint32(at + 16, true);
      const compressed: number = view.getUint32(at + 20, true);
      const size: number = view.getUint32(at + 24, true);
      const offset: number = view.getUint32(at + 42, true);
      if ((flags & 1) !== 0 || (method !== 0 && method !== 8) || view.getUint16(at + 34, true) !== 0 ||
        compressed < 1 || size < 1 ||
        offset + 30 + compressed > centralStart || seen.has(offset)) throw new Error('PandaChaika 档案图片项目无效或超限');
      seen.add(offset);
      entries.push({ name, offset, compressed, size, method, crc });
    }
    at = next;
  }
  if (at !== view.byteLength) throw new Error('PandaChaika 档案目录长度不一致');
  return entries;
}
