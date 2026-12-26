import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import picker from '@ohos.file.picker';
import util from '@ohos.util';
import { libraryRuntime } from '../data/LibraryRuntime';
import { readDocumentBytes, sha256Hex } from '../platform/DocumentFile';
import { safeFileList, safeFileMkdir, safeFileRename, safeFileStat, safeFileUnlink, safeFileWrite } from '../platform/PlatformIo';

const MAX_COVER_BYTES: number = 12 * 1024 * 1024;
const MAX_COVER_PIXELS: number = 25 * 1024 * 1024;
const MANAGED_COVER_FILE = /^[a-f0-9]{64}\.img(?:\.[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}\.tmp)?$/;
let coverRecovery: Promise<void> | undefined;

export function recoverUnreferencedMangaCovers(filesDir: string): Promise<void> {
  if (!coverRecovery) {
    coverRecovery = cleanUnreferencedMangaCovers(`${filesDir}/mihon-covers`).catch(() => {
      console.warn('自定义封面清理未完成，将在下次启动时重试');
    });
  }
  return coverRecovery;
}

async function cleanUnreferencedMangaCovers(directory: string): Promise<void> {
  await libraryRuntime.waitUntilReady();
  const database = libraryRuntime.getDatabase();
  if (!database) return;
  const names = (await safeFileList(directory)).filter((name: string): boolean => MANAGED_COVER_FILE.test(name));
  if (names.length === 0) return;
  const references = await database.listManagedFileReferences(directory);
  for (const name of names) {
    const path = `${directory}/${name}`;
    if (!references.has(path)) await safeFileUnlink(path);
  }
}

export async function pickMangaCover(context: common.UIAbilityContext): Promise<string | undefined> {
  const selection = await new picker.DocumentViewPicker(context).select({
    maxSelectNumber: 1,
    fileSuffixFilters: ['图片|.jpg,.jpeg,.png,.webp,.gif,.avif,.heic,.heif']
  });
  if (selection.length === 0) return undefined;
  return storeMangaCover(context, selection[0]);
}

export async function storeMangaCover(context: common.UIAbilityContext, uri: string): Promise<string> {
  await recoverUnreferencedMangaCovers(context.filesDir);
  if (!libraryRuntime.getDatabase()) throw new Error('封面数据库暂不可用，请重启应用后重试');
  const bytes = await readDocumentBytes(uri, MAX_COVER_BYTES);
  const source = image.createImageSource(bytes);
  try {
    const info = await source.getImageInfo();
    const width = info.size.width;
    const height = info.size.height;
    if (width <= 0 || height <= 0 || width * height > MAX_COVER_PIXELS) throw new Error('封面图片尺寸超出限制');
    const ratio = Math.min(1, 384 / Math.max(width, height));
    const preview = await source.createPixelMap({
      desiredSize: { width: Math.max(1, Math.floor(width * ratio)), height: Math.max(1, Math.floor(height * ratio)) }
    });
    await preview.release();
  } finally {
    await source.release();
  }
  const directory = `${context.filesDir}/mihon-covers`;
  await safeFileMkdir(directory);
  const digest = await sha256Hex(new Uint8Array(bytes));
  const path = `${directory}/${digest}.img`;
  const stored = await safeFileStat(path);
  if (stored?.size !== bytes.byteLength) {
    const staged = `${path}.${util.generateRandomUUID()}.tmp`;
    try {
      await safeFileWrite(staged, bytes, true);
      await safeFileRename(staged, path);
    } finally {
      await safeFileUnlink(staged);
    }
  }
  return `file://${path}`;
}
