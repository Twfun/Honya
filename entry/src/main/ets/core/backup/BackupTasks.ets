import { taskpool } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { BackupChapter, BackupHistory, BackupManga, DecodeDiagnostics, DecodeResult, MAX_BACKUP_FILE_BYTES,
  MihonBackup, parseBackupInSlices, unpackBackup } from './BackupCodec';
import { encodeBackupProtobuf, encodeChapterFields, encodeHistoryFields, encodeMangaWithFields,
  wrapBackupProtobuf } from './BackupEncoder';

const RECORDS_PER_TASK = 1024;
const MANGA_PER_TASK = 16;

interface UnpackedBackupFile {
  file: ArrayBuffer;
  protobuf?: ArrayBuffer;
  diagnostics: DecodeDiagnostics;
}

interface DecodedBackupFile {
  file: ArrayBuffer;
  result: DecodeResult;
}

async function runBackupTask(task: taskpool.Task, priority: taskpool.Priority =
  taskpool.Priority.MEDIUM): Promise<Object> {
  try {
    return await taskpool.execute(task, priority);
  } catch (error) {
    if (error instanceof Error) throw error;
    throw new Error((error as BusinessError)?.message || String(error));
  }
}

@Concurrent
function unpackBackupFile(file: ArrayBuffer): UnpackedBackupFile {
  const payload = unpackBackup(new Uint8Array(file));
  return {
    file: file,
    protobuf: payload.diagnostics.wasGzip ? payload.protobuf.buffer : undefined,
    diagnostics: payload.diagnostics
  };
}

export async function decodeBackupFile(file: ArrayBuffer): Promise<DecodedBackupFile> {
  const task = new taskpool.Task(unpackBackupFile, file);
  const unpacked = await runBackupTask(task) as UnpackedBackupFile;
  const result = await parseBackupInSlices(new Uint8Array(unpacked.protobuf ?? unpacked.file), unpacked.diagnostics);
  return { file: unpacked.file, result: result };
}

@Concurrent
function encodeBackupPart(backup: MihonBackup): ArrayBuffer {
  return encodeBackupProtobuf(backup).buffer;
}

@Concurrent
function encodeChapterPart(chapters: BackupChapter[]): ArrayBuffer {
  return encodeChapterFields(chapters).buffer;
}

@Concurrent
function encodeHistoryPart(history: BackupHistory[]): ArrayBuffer {
  return encodeHistoryFields(history).buffer;
}

@Concurrent
function encodeMangaPart(manga: BackupManga, chapters: ArrayBuffer[], history: ArrayBuffer[]): ArrayBuffer {
  return encodeMangaWithFields(manga, chapters, history).buffer;
}

@Concurrent
function packBackupParts(parts: ArrayBuffer[], size: number): ArrayBuffer {
  const protobuf = new Uint8Array(size);
  let offset = 0;
  for (const part of parts) {
    protobuf.set(new Uint8Array(part), offset);
    offset += part.byteLength;
  }
  return wrapBackupProtobuf(protobuf, true).buffer;
}

async function encodeLargeManga(manga: BackupManga, priority: taskpool.Priority): Promise<ArrayBuffer> {
  const chapters: ArrayBuffer[] = [];
  const history: ArrayBuffer[] = [];
  for (let i = 0; i < manga.chapters.length; i += RECORDS_PER_TASK) {
    const task = new taskpool.Task(encodeChapterPart, manga.chapters.slice(i, i + RECORDS_PER_TASK));
    chapters.push(await runBackupTask(task, priority) as ArrayBuffer);
  }
  for (let i = 0; i < manga.history.length; i += RECORDS_PER_TASK) {
    const task = new taskpool.Task(encodeHistoryPart, manga.history.slice(i, i + RECORDS_PER_TASK));
    history.push(await runBackupTask(task, priority) as ArrayBuffer);
  }
  const metadata: BackupManga = {
    source: manga.source, url: manga.url, title: manga.title, artist: manga.artist, author: manga.author,
    description: manga.description, genre: manga.genre, status: manga.status, thumbnailUrl: manga.thumbnailUrl,
    dateAdded: manga.dateAdded, viewer: manga.viewer, chapters: [], categories: manga.categories,
    tracking: manga.tracking, favorite: manga.favorite, chapterFlags: manga.chapterFlags, viewerFlags: manga.viewerFlags,
    history: [], updateStrategy: manga.updateStrategy, lastModifiedAt: manga.lastModifiedAt,
    favoriteModifiedAt: manga.favoriteModifiedAt, excludedScanlators: manga.excludedScanlators, version: manga.version,
    notes: manga.notes, initialized: manga.initialized, memo: manga.memo
  };
  return await runBackupTask(new taskpool.Task(encodeMangaPart, metadata, chapters, history), priority) as ArrayBuffer;
}

export async function encodeBackupFile(backup: MihonBackup, priority: taskpool.Priority =
  taskpool.Priority.MEDIUM): Promise<ArrayBuffer> {
  const parts: ArrayBuffer[] = [];
  let size = 0;
  const append = (part: ArrayBuffer): void => {
    size += part.byteLength;
    if (size > MAX_BACKUP_FILE_BYTES) {
      throw new Error(`备份超过可恢复的文件大小（${MAX_BACKUP_FILE_BYTES / (1024 * 1024)} MB）`);
    }
    parts.push(part);
  };
  let batch: BackupManga[] = [];
  let records = 0;
  for (const manga of backup.manga) {
    const count = 1 + manga.chapters.length + manga.history.length;
    if (batch.length >= MANGA_PER_TASK || (batch.length > 0 && records + count > RECORDS_PER_TASK)) {
      const data: MihonBackup = { manga: batch, categories: [], sources: [], extensionStores: [],
        preferences: 0, sourcePreferences: 0, unknownFields: [], warnings: [] };
      append(await runBackupTask(new taskpool.Task(encodeBackupPart, data), priority) as ArrayBuffer);
      batch = [];
      records = 0;
    }
    if (count > RECORDS_PER_TASK) {
      append(await encodeLargeManga(manga, priority));
    } else {
      batch.push(manga);
      records += count;
    }
  }
  const tail: MihonBackup = {
    manga: batch, categories: backup.categories, sources: backup.sources, extensionStores: backup.extensionStores,
    preferences: 0, sourcePreferences: 0, unknownFields: [], warnings: [],
    explicitChapterSourceOrder: backup.explicitChapterSourceOrder, historyChaptersOnly: backup.historyChaptersOnly
  };
  append(await runBackupTask(new taskpool.Task(encodeBackupPart, tail), priority) as ArrayBuffer);
  return await runBackupTask(new taskpool.Task(packBackupParts, parts, size), priority) as ArrayBuffer;
}
