import { inflateRawExact } from '../backup/BackupCodec';
import { crc32 } from '../backup/BackupEncoder';

export const MAX_CBZ_BYTES: number = 64 * 1024 * 1024;
export const MAX_PAGE_BYTES: number = 5 * 1024 * 1024;
export const MAX_PAGES: number = 500;
const MAX_ENTRIES: number = 2048;
const MAX_NAME_BYTES: number = 1024;

export type CbzImageFormat = 'jpeg' | 'png' | 'gif' | 'webp' | 'avif';

export interface CbzPage {
  readonly bytes: Uint8Array;
  readonly format: CbzImageFormat;
  readonly name: string;
}

interface ZipEntry {
  readonly name: string;
  readonly format?: CbzImageFormat;
  readonly local: number;
  readonly data: number;
  readonly end: number;
  readonly compressed: number;
  readonly size: number;
  readonly method: number;
  readonly crc: number;
}

export function parseCbz(bytes: Uint8Array): CbzPage[] {
  const pages: ZipEntry[] = readZipEntries(bytes).filter((entry: ZipEntry): boolean => entry.format !== undefined);
  let total: number = 0;
  for (const entry of pages) {
    total += entry.size;
    if (entry.size === 0 || entry.size > MAX_PAGE_BYTES || total > MAX_CBZ_BYTES || pages.length > MAX_PAGES) {
      throw new Error('漫画图片数量或解压大小超过上限');
    }
  }
  if (pages.length === 0) throw new Error('漫画压缩包没有支持的图片');
  pages.sort((left: ZipEntry, right: ZipEntry): number => comparePageNames(left.name, right.name));
  return pages.map((entry: ZipEntry): CbzPage => unpackPage(bytes, entry));
}

function readZipEntries(bytes: Uint8Array): ZipEntry[] {
  if (bytes.length > MAX_CBZ_BYTES) throw new Error('漫画压缩包超过 64 MB');
  const view: DataView = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const eocd: number = findDirectoryEnd(view);
  const count: number = view.getUint16(eocd + 10, true);
  const central: number = view.getUint32(eocd + 16, true);
  const centralSize: number = view.getUint32(eocd + 12, true);
  if (view.getUint16(eocd + 4, true) !== 0 || view.getUint16(eocd + 6, true) !== 0 ||
    view.getUint16(eocd + 8, true) !== count || count === 0xffff || central + centralSize !== eocd) {
    throw new Error('漫画压缩包目录损坏或使用了 ZIP64、分卷格式');
  }
  if (count > MAX_ENTRIES) throw new Error('漫画压缩包文件数超过上限');
  const entries: ZipEntry[] = [];
  const names: Set<string> = new Set<string>();
  let cursor: number = central;
  for (let index: number = 0; index < count; index++) {
    const entry: ZipEntry = readEntry(view, bytes, cursor, central, eocd);
    if (names.has(entry.name)) throw new Error('漫画压缩包存在重复文件名');
    names.add(entry.name);
    entries.push(entry);
    cursor += 46 + view.getUint16(cursor + 28, true) + view.getUint16(cursor + 30, true) +
      view.getUint16(cursor + 32, true);
  }
  if (cursor !== eocd) throw new Error('漫画压缩包目录长度不一致');
  entries.sort((left: ZipEntry, right: ZipEntry): number => left.local - right.local);
  for (let index: number = 1; index < entries.length; index++) {
    if (entries[index - 1].end > entries[index].local) throw new Error('漫画压缩包文件范围重叠');
  }
  return entries;
}

const MAX_EPUB_XML_BYTES: number = 256 * 1024;
const EPUB_XML_ENTITIES = new Map<string, string>([['amp', '&'], ['lt', '<'], ['gt', '>'], ['apos', "'"], ['quot', '"']]);

interface EpubTag {
  readonly name: string;
  readonly parent: string;
  readonly inBody: boolean;
  readonly attributes: Map<string, string>;
}

export function parseEpub(bytes: Uint8Array): CbzPage[] {
  const entries: Map<string, ZipEntry> = new Map<string, ZipEntry>();
  for (const entry of readZipEntries(bytes)) entries.set(entry.name, entry);
  if (entries.has('META-INF/encryption.xml')) throw new Error('EPUB 包含加密内容');
  let total: number = 0;
  const read = (name: string, limit: number): Uint8Array => {
    const entry: ZipEntry | undefined = entries.get(name);
    if (!entry || entry.size === 0 || entry.size > limit ||
      entry.size > Math.max(64 * 1024, entry.compressed * 512) || total + entry.size > MAX_CBZ_BYTES) {
      throw new Error('EPUB 资源缺失或解压大小超过上限');
    }
    total += entry.size;
    return unpackZipEntry(bytes, entry);
  };
  const xml = (name: string, allowHtmlDoctype: boolean = false): EpubTag[] => {
    const data: Uint8Array = read(name, MAX_EPUB_XML_BYTES);
    return epubTags(decodeEntryName(data, 0, data.length, true).replace(/^\uFEFF/, ''), allowHtmlDoctype);
  };
  const media: Uint8Array = read('mimetype', 20);
  if (decodeEntryName(media, 0, media.length, true) !== 'application/epub+zip') throw new Error('EPUB 文件类型无效');

  const container: EpubTag[] = xml('META-INF/container.xml');
  if (container[0]?.name !== 'container') throw new Error('EPUB 缺少容器文档');
  const rootfiles: EpubTag[] = container.filter(
    (tag: EpubTag): boolean => tag.name === 'rootfile' && tag.parent === 'rootfiles');
  if (rootfiles.length !== 1) throw new Error('EPUB 仅支持单一书籍版本');
  const packagePath: string = epubPath('', rootfiles[0].attributes.get('full-path') ?? '');
  const tags: EpubTag[] = xml(packagePath);
  if (tags[0]?.name !== 'package') throw new Error('EPUB 缺少 OPF 文档');
  const manifest: Map<string, EpubTag> = new Map<string, EpubTag>();
  const mediaTypes: Map<string, string> = new Map<string, string>();
  for (const tag of tags) {
    if (tag.name !== 'item' || tag.parent !== 'manifest') continue;
    const id: string = tag.attributes.get('id') ?? '';
    if (id.length === 0 || manifest.has(id)) throw new Error('EPUB 清单项目无效或重复');
    manifest.set(id, tag);
    const path: string = epubPath(packagePath, tag.attributes.get('href') ?? '');
    mediaTypes.set(path, tag.attributes.get('media-type') ?? '');
  }

  const pages: CbzPage[] = [];
  for (const ref of tags) {
    if (ref.name !== 'itemref' || ref.parent !== 'spine') continue;
    const item: EpubTag | undefined = manifest.get(ref.attributes.get('idref') ?? '');
    if (!item || pages.length >= MAX_PAGES) throw new Error('EPUB 阅读顺序无效或页数超过上限');
    let path: string = epubPath(packagePath, item.attributes.get('href') ?? '');
    if (item.attributes.get('media-type') === 'application/xhtml+xml') {
      const wrapper: EpubTag[] = xml(path, true);
      const images: EpubTag[] = wrapper.filter((tag: EpubTag): boolean => tag.name === 'img');
      if (wrapper[0]?.name !== 'html' || images.length !== 1 || !images[0].inBody || images[0].attributes.has('srcset') ||
        wrapper.some((tag: EpubTag): boolean =>
          ['script', 'base', 'iframe', 'object', 'embed', 'video', 'audio', 'svg', 'picture'].includes(tag.name))) {
        throw new Error('EPUB 仅支持单图 XHTML 漫画页');
      }
      path = epubPath(path, images[0].attributes.get('src') ?? '');
    }
    const format: CbzImageFormat | undefined = imageFormat(path);
    if (!format || mediaTypes.get(path) !== 'image/' + format) {
      throw new Error('EPUB 阅读顺序包含未声明或不支持的图片或文档');
    }
    pages.push({ bytes: read(path, MAX_PAGE_BYTES), format, name: path });
  }
  if (pages.length === 0) throw new Error('EPUB 没有可导入的漫画页');
  return pages;
}

function epubPath(document: string, href: string): string {
  if (href.length === 0 || href.length > MAX_NAME_BYTES || /[\\:?#\x00-\x20\x7f]/.test(href)) {
    throw new Error('EPUB 包含无效资源路径');
  }
  const parts: string[] = document.length > 0 ? document.split('/').slice(0, -1) : [];
  for (const segment of href.split('/')) {
    let decoded: string;
    try { decoded = decodeURIComponent(segment); } catch (_) { throw new Error('EPUB 包含无效资源路径'); }
    if (segment === '..' && parts.length > 0) {
      parts.pop();
    } else if (segment !== '.') {
      if (decoded.includes('/')) throw new Error('EPUB 包含无效资源路径');
      validateEntryName(decoded);
      parts.push(decoded);
    }
  }
  const path: string = parts.join('/');
  validateEntryName(path);
  return path;
}

function decodeEpubXmlReferences(value: string): string {
  return value.replace(/&(#x[0-9a-fA-F]+|#[0-9]+|amp|lt|gt|apos|quot);|&/g,
    (_: string, reference?: string): string => {
      if (!reference) throw new Error('EPUB XML 字符引用无效');
      const entity = EPUB_XML_ENTITIES.get(reference);
      if (entity !== undefined) return entity;
      const hex = reference.startsWith('#x');
      const code = Number.parseInt(reference.substring(hex ? 2 : 1), hex ? 16 : 10);
      if (code === 9 || code === 10 || code === 13 || (code >= 0x20 && code <= 0xd7ff) ||
        (code >= 0xe000 && code <= 0xfffd) || (code >= 0x10000 && code <= 0x10ffff)) {
        return String.fromCodePoint(code);
      }
      throw new Error('EPUB XML 字符引用无效');
    });
}

function epubTags(xml: string, allowHtmlDoctype: boolean): EpubTag[] {
  const tags: EpubTag[] = [];
  const stack: string[] = [];
  const token: RegExp = /<!--[\s\S]*?-->|<\?xml\s[^?]*\?>|<!DOCTYPE\s+html\s*>|<\/?[\w:-]+(?:\s+[\w:.-]+\s*=\s*(?:"[^"<]*"|'[^'<]*'))*\s*\/?>|[^<]+/gy;
  const attribute: RegExp = /\s+([\w:.-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')/g;
  let cursor: number = 0;
  while (cursor < xml.length) {
    const match: RegExpExecArray | null = token.exec(xml);
    if (!match) throw new Error('EPUB XML 无效或含有不支持的声明');
    cursor = token.lastIndex;
    const value: string = match[0];
    if (value.startsWith('<!--') || value.startsWith('<?xml')) continue;
    if (value.startsWith('<!DOCTYPE')) {
      if (!allowHtmlDoctype || tags.length > 0) throw new Error('EPUB XML 文档类型声明无效');
      allowHtmlDoctype = false;
      continue;
    }
    if (!value.startsWith('<')) {
      if (stack.length === 0 && value.trim().length > 0) throw new Error('EPUB XML 含有意外内容');
      if (tags[0]?.name === 'html' && stack.some((name: string): boolean => name.split(':').pop() === 'body') &&
        decodeEpubXmlReferences(value).trim().length > 0) {
        throw new Error('EPUB 漫画页包含正文文字');
      }
      continue;
    }
    const rawName: string = /^<\/?([\w:-]+)/.exec(value)?.[1] ?? '';
    if (value.startsWith('</')) {
      if (!/^<\/[\w:-]+\s*>$/.test(value) || stack.pop() !== rawName) throw new Error('EPUB XML 标签不匹配');
      continue;
    }
    if ((tags.length > 0 && stack.length === 0) || stack.length >= 64) throw new Error('EPUB XML 文档结构无效');
    const attributes: Map<string, string> = new Map<string, string>();
    attribute.lastIndex = 0;
    let pair: RegExpExecArray | null;
    while ((pair = attribute.exec(value)) !== null) {
      if (attributes.has(pair[1]) || pair[1] === 'xml:base') throw new Error('EPUB XML 属性无效');
      attributes.set(pair[1], decodeEpubXmlReferences(pair[2] ?? pair[3]));
    }
    const parent: string = stack[stack.length - 1] ?? '';
    tags.push({ name: rawName.split(':').pop() ?? '', parent: parent.split(':').pop() ?? '',
      inBody: stack.some((name: string): boolean => name.split(':').pop() === 'body'), attributes });
    if (!value.endsWith('/>')) stack.push(rawName);
  }
  if (stack.length > 0 || tags.length === 0) throw new Error('EPUB XML 文档不完整');
  return tags;
}

export function parseCbt(bytes: Uint8Array): CbzPage[] {
  if (bytes.length > MAX_CBZ_BYTES) throw new Error('漫画归档超过 64 MB');
  const blockSize: number = 512;
  if (bytes.length % blockSize !== 0) throw new Error('TAR 归档未按块对齐');
  const pages: CbzPage[] = [];
  const names: Set<string> = new Set<string>();
  let entries: number = 0;
  let cursor: number = 0;
  while (cursor + blockSize <= bytes.length) {
    const data: number = cursor + blockSize;
    const header: Uint8Array = bytes.subarray(cursor, data);
    if (header.every((value: number): boolean => value === 0)) {
      if (data + blockSize > bytes.length || bytes.subarray(data).some((value: number): boolean => value !== 0)) {
        throw new Error('TAR 归档结束块无效');
      }
      if (pages.length === 0) throw new Error('漫画归档没有支持的图片');
      return pages.sort((left: CbzPage, right: CbzPage): number => comparePageNames(left.name, right.name));
    }
    if (++entries > MAX_ENTRIES) throw new Error('漫画归档文件数超过上限');
    let checksum: number = 0;
    for (let index: number = 0; index < blockSize; index++) {
      checksum += index >= 148 && index < 156 ? 32 : header[index];
    }
    if (tarOctal(header, 148, 8) !== checksum) throw new Error('TAR 文件头校验失败');
    const size: number = tarOctal(header, 124, 12);
    const end: number = data + Math.ceil(size / blockSize) * blockSize;
    if (end > bytes.length) throw new Error('TAR 文件内容截断');
    const type: number = header[156];
    const directory: boolean = type === 53;
    if (type !== 0 && type !== 48 && !directory) throw new Error('TAR 包含链接或不支持的扩展条目');
    if (directory && size !== 0) throw new Error('TAR 目录大小无效');
    const magic: string = tarField(header, 257, 6);
    let prefix: string = '';
    if (magic === 'ustar') prefix = tarField(header, 345, 155);
    else if (magic !== 'ustar ' && magic !== '') throw new Error('TAR 文件头格式不支持');
    let name: string = tarField(header, 0, 100);
    if (prefix.length > 0) name = prefix + '/' + name;
    while (name.startsWith('./')) name = name.substring(2);
    if (!(directory && (name === '' || name === '.'))) {
      validateEntryName(name);
      if (!directory && name.endsWith('/')) throw new Error('TAR 文件名无效');
      const path: string = name.endsWith('/') ? name.substring(0, name.length - 1) : name;
      if (names.has(path)) throw new Error('漫画归档存在重复文件名');
      names.add(path);
      const format: CbzImageFormat | undefined = directory ? undefined : imageFormat(name);
      if (format) {
        if (size === 0 || size > MAX_PAGE_BYTES || pages.length >= MAX_PAGES) {
          throw new Error('漫画图片数量或大小超过上限');
        }
        pages.push({ name, format, bytes: bytes.subarray(data, data + size) });
      }
    }
    cursor = end;
  }
  throw new Error('TAR 归档缺少结束块');
}

function tarField(header: Uint8Array, offset: number, length: number): string {
  let end: number = offset;
  while (end < offset + length && header[end] !== 0) end++;
  return decodeEntryName(header, offset, end - offset, true);
}

function tarOctal(header: Uint8Array, offset: number, length: number): number {
  let field: string = '';
  for (let index: number = offset; index < offset + length; index++) {
    field += String.fromCharCode(header[index]);
  }
  const digits: string = field.replace(/^ +|[\x00 ]+$/g, '');
  if (!/^[0-7]+$/.test(digits)) throw new Error('TAR 数值字段不支持');
  return parseInt(digits, 8);
}

function findDirectoryEnd(view: DataView): number {
  const first: number = Math.max(0, view.byteLength - 22 - 65535);
  for (let offset: number = view.byteLength - 22; offset >= first; offset--) {
    if (view.getUint32(offset, true) === 0x06054b50 &&
      offset + 22 + view.getUint16(offset + 20, true) === view.byteLength) return offset;
  }
  throw new Error('漫画压缩包缺少 ZIP 目录');
}

function readEntry(view: DataView, bytes: Uint8Array, offset: number, central: number, eocd: number): ZipEntry {
  if (offset + 46 > eocd || view.getUint32(offset, true) !== 0x02014b50) {
    throw new Error('漫画压缩包目录项损坏');
  }
  const flags: number = view.getUint16(offset + 8, true);
  const method: number = view.getUint16(offset + 10, true);
  const crc: number = view.getUint32(offset + 16, true);
  const compressed: number = view.getUint32(offset + 20, true);
  const size: number = view.getUint32(offset + 24, true);
  const nameLength: number = view.getUint16(offset + 28, true);
  const extraLength: number = view.getUint16(offset + 30, true);
  const commentLength: number = view.getUint16(offset + 32, true);
  const local: number = view.getUint32(offset + 42, true);
  const unixType: number = (view.getUint32(offset + 38, true) >>> 16) & 0xf000;
  if (view.getUint8(offset + 5) === 3 && unixType !== 0 && unixType !== 0x4000 && unixType !== 0x8000) {
    throw new Error('漫画压缩包包含链接或特殊文件');
  }
  if ((flags & ~0x080e) !== 0 || (method !== 0 && method !== 8) ||
    (method === 0 && ((flags & 6) !== 0 || compressed !== size)) ||
    view.getUint16(offset + 34, true) !== 0 || size === 0xffffffff || compressed === 0xffffffff) {
    throw new Error('漫画压缩包使用了不支持的 ZIP 特性');
  }
  if (nameLength === 0 || nameLength > MAX_NAME_BYTES || offset + 46 + nameLength + extraLength + commentLength > eocd ||
    local + 30 > central || view.getUint32(local, true) !== 0x04034b50) {
    throw new Error('漫画压缩包文件头越界');
  }
  const centralName: number = offset + 46;
  const localName: number = local + 30;
  const localExtra: number = view.getUint16(local + 28, true);
  const data: number = localName + nameLength + localExtra;
  const dataEnd: number = data + compressed;
  if (view.getUint16(local + 4, true) !== view.getUint16(offset + 6, true) ||
    view.getUint16(local + 6, true) !== flags || view.getUint16(local + 8, true) !== method ||
    view.getUint16(local + 26, true) !== nameLength || dataEnd > central) {
    throw new Error('漫画压缩包文件头与目录不一致');
  }
  for (let index: number = 0; index < nameLength; index++) {
    if (bytes[centralName + index] !== bytes[localName + index]) throw new Error('漫画压缩包文件名不一致');
  }
  checkExtraFields(view, centralName + nameLength, extraLength);
  checkExtraFields(view, localName + nameLength, localExtra);
  const name: string = entryName(bytes, centralName, nameLength, (flags & 0x0800) !== 0);
  const descriptor: boolean = (flags & 8) !== 0;
  if (!matchesMetadata(view, local + 14, crc, compressed, size, descriptor)) {
    throw new Error('漫画压缩包文件大小或 CRC 与目录不一致');
  }
  let end: number = dataEnd;
  if (descriptor) {
    if (dataEnd + 16 <= central && view.getUint32(dataEnd, true) === 0x08074b50 &&
      matchesMetadata(view, dataEnd + 4, crc, compressed, size, false)) {
      end += 16;
    } else if (dataEnd + 12 <= central && matchesMetadata(view, dataEnd, crc, compressed, size, false)) {
      end += 12;
    } else {
      throw new Error('漫画压缩包数据描述符与目录不一致');
    }
  }
  return { name, format: imageFormat(name), local, data, end, compressed, size, method, crc };
}

function matchesMetadata(view: DataView, offset: number, crc: number, compressed: number, size: number, optional: boolean): boolean {
  const localCrc: number = view.getUint32(offset, true);
  const localCompressed: number = view.getUint32(offset + 4, true);
  const localSize: number = view.getUint32(offset + 8, true);
  return (localCrc === crc || (optional && localCrc === 0)) &&
    (localCompressed === compressed || (optional && localCompressed === 0)) &&
    (localSize === size || (optional && localSize === 0));
}

function checkExtraFields(view: DataView, offset: number, length: number): void {
  const end: number = offset + length;
  while (offset < end) {
    if (offset + 4 > end || view.getUint16(offset, true) === 1) throw new Error('漫画压缩包扩展字段损坏或使用了 ZIP64');
    offset += 4 + view.getUint16(offset + 2, true);
  }
  if (offset !== end) throw new Error('漫画压缩包扩展字段长度不一致');
}

function entryName(bytes: Uint8Array, offset: number, length: number, utf8: boolean): string {
  const name: string = decodeEntryName(bytes, offset, length, utf8);
  validateEntryName(name);
  return name;
}

function decodeEntryName(bytes: Uint8Array, offset: number, length: number, utf8: boolean): string {
  let name: string = '';
  if (utf8) {
    let encoded: string = '';
    for (let index: number = offset; index < offset + length; index++) {
      encoded += '%' + bytes[index].toString(16).padStart(2, '0');
    }
    try { name = decodeURIComponent(encoded); } catch (_) { throw new Error('漫画压缩包文件名不是有效 UTF-8'); }
  } else {
    for (let index: number = offset; index < offset + length; index++) name += String.fromCharCode(bytes[index]);
  }
  return name;
}

function validateEntryName(name: string): void {
  const relative: string = name.endsWith('/') ? name.substring(0, name.length - 1) : name;
  if (/[\\:\x00-\x1f\x7f\ufffd]/.test(name) ||
    relative.split('/').some((part: string): boolean => part.length === 0 || part === '.' || part === '..')) {
    throw new Error('漫画压缩包包含无效文件路径');
  }
}

export function imageFormat(name: string): CbzImageFormat | undefined {
  if (name.split('/').some((part: string): boolean => part.startsWith('.') || part === '__MACOSX')) return undefined;
  const dot: number = name.lastIndexOf('.');
  if (dot < 0) return undefined;
  const extension: string = name.substring(dot + 1).toLowerCase();
  if (extension === 'jpg' || extension === 'jpeg') return 'jpeg';
  if (extension === 'png' || extension === 'gif' || extension === 'webp' || extension === 'avif') return extension;
  return undefined;
}

export function comparePageNames(left: string, right: string): number {
  const a: string[] = left.toLowerCase().match(/\d+|\D+/g) ?? [];
  const b: string[] = right.toLowerCase().match(/\d+|\D+/g) ?? [];
  for (let index: number = 0; index < Math.min(a.length, b.length); index++) {
    if (a[index] === b[index]) continue;
    if (/^\d/.test(a[index]) && /^\d/.test(b[index])) {
      const first: string = a[index].replace(/^0+(?=\d)/, '');
      const second: string = b[index].replace(/^0+(?=\d)/, '');
      if (first.length !== second.length) return first.length - second.length;
      if (first !== second) return first < second ? -1 : 1;
      continue;
    }
    return a[index] < b[index] ? -1 : 1;
  }
  if (a.length !== b.length) return a.length - b.length;
  return left < right ? -1 : left > right ? 1 : 0;
}

function unpackPage(bytes: Uint8Array, entry: ZipEntry): CbzPage {
  const format: CbzImageFormat | undefined = entry.format;
  if (!format) throw new Error('漫画压缩包缺少图片格式');
  return { bytes: unpackZipEntry(bytes, entry), format, name: entry.name };
}

function unpackZipEntry(bytes: Uint8Array, entry: ZipEntry): Uint8Array {
  const data: Uint8Array = bytes.subarray(entry.data, entry.data + entry.compressed);
  let payload: Uint8Array;
  try {
    payload = entry.method === 0 ? data : inflateRawExact(data, entry.size);
  } catch (_) {
    throw new Error('漫画压缩包文件解压失败');
  }
  if (crc32(payload) !== entry.crc) throw new Error('漫画压缩包文件 CRC 校验失败');
  return payload;
}

export function writeCbz(pages: CbzPage[]): ArrayBuffer {
  if (pages.length === 0 || pages.length > MAX_PAGES) throw new Error('漫画图片数量超过上限');
  let length = 22;
  for (const page of pages) {
    if (page.bytes.length === 0 || page.bytes.length > MAX_PAGE_BYTES) throw new Error('漫画单页大小超过上限');
    length += page.bytes.length + 76 + page.name.length * 2;
  }
  if (length > MAX_CBZ_BYTES) throw new Error('漫画压缩包超过 64 MB');
  const buffer = new ArrayBuffer(length);
  const bytes = new Uint8Array(buffer);
  const view = new DataView(buffer);
  const offsets: number[] = [];
  const checksums: number[] = [];
  let cursor = 0;
  for (const page of pages) {
    offsets.push(cursor);
    const crc = crc32(page.bytes);
    checksums.push(crc);
    view.setUint32(cursor, 0x04034b50, true);
    view.setUint16(cursor + 4, 20, true);
    view.setUint16(cursor + 12, 33, true);
    view.setUint32(cursor + 14, crc, true);
    view.setUint32(cursor + 18, page.bytes.length, true);
    view.setUint32(cursor + 22, page.bytes.length, true);
    view.setUint16(cursor + 26, page.name.length, true);
    for (let index = 0; index < page.name.length; index++) {
      bytes[cursor + 30 + index] = page.name.charCodeAt(index);
    }
    cursor += 30 + page.name.length;
    bytes.set(page.bytes, cursor);
    cursor += page.bytes.length;
  }
  const central = cursor;
  for (let index = 0; index < pages.length; index++) {
    const page = pages[index];
    view.setUint32(cursor, 0x02014b50, true);
    view.setUint16(cursor + 4, 20, true);
    view.setUint16(cursor + 6, 20, true);
    view.setUint16(cursor + 14, 33, true);
    view.setUint32(cursor + 16, checksums[index], true);
    view.setUint32(cursor + 20, page.bytes.length, true);
    view.setUint32(cursor + 24, page.bytes.length, true);
    view.setUint16(cursor + 28, page.name.length, true);
    view.setUint32(cursor + 42, offsets[index], true);
    bytes.copyWithin(cursor + 46, offsets[index] + 30, offsets[index] + 30 + page.name.length);
    cursor += 46 + page.name.length;
  }
  view.setUint32(cursor, 0x06054b50, true);
  view.setUint16(cursor + 8, pages.length, true);
  view.setUint16(cursor + 10, pages.length, true);
  view.setUint32(cursor + 12, cursor - central, true);
  view.setUint32(cursor + 16, central, true);
  return buffer;
}
