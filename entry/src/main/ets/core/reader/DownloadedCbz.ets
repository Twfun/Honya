import util from '@ohos.util';
import { taskpool } from '@kit.ArkTS';
import type { BusinessError } from '@kit.BasicServicesKit';
import { PageDescriptor } from '../domain/Models';
import { isManagedDownloadPath, managedDownloadUri } from '../library/LibraryRepository';
import { readDocumentBytes, sha256Hex } from '../platform/DocumentFile';
import { safeFileMkdir, safeFileRename, safeFileStat, safeFileUnlink, safeFileWrite } from '../platform/PlatformIo';
import { cbzPageExtension } from './Api26ImageCache';
import { CbzPage, MAX_CBZ_BYTES, MAX_PAGE_BYTES, MAX_PAGES, parseCbt, parseCbz, parseEpub, writeCbz } from './CbzArchive';

@Concurrent
function unpackComicArchive(file: ArrayBuffer, name: string): CbzPage[] {
  const bytes = new Uint8Array(file);
  if (/\.epub$/i.test(name)) return parseEpub(bytes);
  return /\.(?:tar|cbt)$/i.test(name) ? parseCbt(bytes) : parseCbz(bytes);
}

@Concurrent
function packDownloadedCbz(pages: CbzPage[]): ArrayBuffer {
  return writeCbz(pages);
}

async function runArchiveTask(task: taskpool.Task): Promise<Object> {
  try {
    return await taskpool.execute(task);
  } catch (error) {
    if (error instanceof Error) throw error;
    throw new Error((error as BusinessError)?.message || String(error));
  }
}

export async function parseComicArchive(file: ArrayBuffer, name: string = ''): Promise<CbzPage[]> {
  return await runArchiveTask(new taskpool.Task(unpackComicArchive, file, name)) as CbzPage[];
}

export async function readDownloadedCbz(path: string): Promise<CbzPage[]> {
  return parseComicArchive(await readDocumentBytes(path, MAX_CBZ_BYTES, true));
}

export async function writeChapterCbz(pages: PageDescriptor[],
  pagePath: (page: PageDescriptor) => string | undefined): Promise<ArrayBuffer> {
  if (pages.length === 0 || pages.length > MAX_PAGES) throw new Error('本章离线图片不完整或超过 500 页');
  const images: CbzPage[] = [];
  const archives = new Map<string, CbzPage[]>();
  let total = 0;
  for (const page of pages) {
    const index = images.length;
    const path = pagePath(page);
    if (page.index !== index || !path) throw new Error(`第 ${index + 1} 页缺少离线图片`);
    let bytes: Uint8Array;
    let format: string | undefined;
    if (path.endsWith('.cbz')) {
      let archive = archives.get(path);
      if (!archive) {
        archive = await readDownloadedCbz(path);
        archives.set(path, archive);
      }
      const entry = archive[index];
      if (!entry) throw new Error(`第 ${index + 1} 页缺少离线图片`);
      bytes = entry.bytes;
      format = entry.format;
    } else {
      const payload = await readDocumentBytes(path, MAX_PAGE_BYTES, true);
      bytes = new Uint8Array(payload);
      format = await cbzPageExtension(payload);
    }
    if (format !== 'jpeg' && format !== 'png' && format !== 'gif' && format !== 'webp' && format !== 'avif') {
      throw new Error(`第 ${index + 1} 页图片损坏或格式不支持`);
    }
    total += bytes.length;
    if (total > MAX_CBZ_BYTES) throw new Error('漫画压缩包超过 64 MB');
    images.push({ bytes, format, name: `${String(index + 1).padStart(3, '0')}.${format}` });
  }
  return await runArchiveTask(new taskpool.Task(packDownloadedCbz, images)) as ArrayBuffer;
}

export async function archiveDownloadedChapter(pages: PageDescriptor[], directory: string,
  chapterFolder: string): Promise<string> {
  const archive = await writeChapterCbz(pages, (page: PageDescriptor) => managedDownloadUri(page, directory)?.substring(7));
  const folder = directory + chapterFolder;
  const name = await sha256Hex(new util.TextEncoder().encodeInto(util.generateRandomUUID()));
  const path = `${folder}/${name}.cbz`;
  if (!isManagedDownloadPath(path, directory)) throw new Error('下载归档文件名无效');
  const staged = path + '.tmp';
  try {
    await safeFileMkdir(folder);
    await safeFileWrite(staged, archive);
    if ((await safeFileStat(staged))?.size !== archive.byteLength) throw new Error('下载归档写入不完整');
    await safeFileRename(staged, path);
  } finally {
    await safeFileUnlink(staged);
  }
  return `file://${path}`;
}
