import { ProtoReader, inflateGzipMember } from '../backup/BackupCodec';

export interface KeiyoushiSource {
  id: string;
  name: string;
  language: string;
}

export interface KeiyoushiExtension {
  packageName: string;
  name: string;
  version: string;
  versionCode: string;
  sources: KeiyoushiSource[];
}

export interface KeiyoushiIndex {
  name: string;
  extensions: KeiyoushiExtension[];
  sourceCount: number;
  listUrl?: string;
}

export const KEIYOUSHI_INDEX_URL: string = 'https://raw.githubusercontent.com/keiyoushi/extensions/repo/index.pb';
export const MAX_KEIYOUSHI_INDEX_BYTES: number = 4 * 1024 * 1024;

export function keiyoushiListUrl(value: string): string {
  const match = /^(?:https:\/\/raw\.githubusercontent\.com\/keiyoushi\/extensions\/|https:\/\/github\.com\/keiyoushi\/extensions\/raw\/)(?:refs\/heads\/)?repo\/([a-zA-Z0-9_-]+\.pb(?:\.gz)?)$/.exec(value);
  if (!match) throw new Error('独立扩展列表不在 Keiyoushi 官方仓库路径下');
  return `https://raw.githubusercontent.com/keiyoushi/extensions/repo/${match[1]}`;
}

function openIndex(bytes: Uint8Array): ProtoReader {
  if (bytes.length === 0 || bytes.length > MAX_KEIYOUSHI_INDEX_BYTES) {
    throw new Error('仓库索引为空或超过 4 MB');
  }
  const data = bytes[0] === 0x1f && bytes[1] === 0x8b ? inflateGzipMember(bytes, MAX_KEIYOUSHI_INDEX_BYTES) : bytes;
  return new ProtoReader(data, 0, data.length);
}

export function decodeKeiyoushiIndex(bytes: Uint8Array): KeiyoushiIndex {
  const index: KeiyoushiIndex = { name: '', extensions: [], sourceCount: 0 };
  const reader = openIndex(bytes);
  while (!reader.eof()) {
    const tag = reader.readTag();
    if (tag === 10) index.name = reader.readString();
    else if (tag === 810) readExtensions(reader.subReader(), index);
    else if (tag === 818) index.listUrl = reader.readString();
    else reader.skip(tag & 7);
  }
  if (index.name.length === 0 || (index.extensions.length === 0 && !index.listUrl)) {
    throw new Error('仓库索引缺少名称或扩展列表');
  }
  return index;
}

export function decodeKeiyoushiList(name: string, bytes: Uint8Array): KeiyoushiIndex {
  const index: KeiyoushiIndex = { name, extensions: [], sourceCount: 0 };
  readExtensions(openIndex(bytes), index);
  if (index.extensions.length === 0) throw new Error('仓库的独立扩展列表为空');
  return index;
}

function readExtensions(reader: ProtoReader, index: KeiyoushiIndex): void {
  while (!reader.eof()) {
    const tag = reader.readTag();
    if (tag !== 10) {
      reader.skip(tag & 7);
      continue;
    }
    const entry = readExtension(reader.subReader());
    if (entry.packageName.length === 0 || entry.name.length === 0) throw new Error('扩展缺少包名或名称');
    index.extensions.push(entry);
    index.sourceCount += entry.sources.length;
  }
}

function readExtension(reader: ProtoReader): KeiyoushiExtension {
  const entry: KeiyoushiExtension = { packageName: '', name: '', version: '', versionCode: '0', sources: [] };
  while (!reader.eof()) {
    const tag = reader.readTag();
    if (tag === 10) entry.name = reader.readString();
    else if (tag === 18) entry.packageName = reader.readString();
    else if (tag === 40) entry.versionCode = reader.readLong();
    else if (tag === 50) entry.version = reader.readString();
    else if (tag === 66) entry.sources.push(readSource(reader.subReader()));
    else reader.skip(tag & 7);
  }
  return entry;
}

function readSource(reader: ProtoReader): KeiyoushiSource {
  const source: KeiyoushiSource = { id: '', name: '', language: '' };
  while (!reader.eof()) {
    const tag = reader.readTag();
    if (tag === 8) source.id = reader.readLong();
    else if (tag === 18) source.name = reader.readString();
    else if (tag === 26) source.language = reader.readString();
    else reader.skip(tag & 7);
  }
  if (source.id.length === 0 || source.name.length === 0) throw new Error('扩展来源缺少 ID 或名称');
  return source;
}
