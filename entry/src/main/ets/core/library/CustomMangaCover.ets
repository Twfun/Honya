import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import picker from '@ohos.file.picker';
import util from '@ohos.util';
import { readDocumentBytes, sha256Hex } from '../platform/DocumentFile';
import { safeFileMkdir, safeFileRename, safeFileStat, safeFileUnlink, safeFileWrite } from '../platform/PlatformIo';

const MAX_COVER_BYTES: number = 12 * 1024 * 1024;
const MAX_COVER_PIXELS: number = 25 * 1024 * 1024;

export async function pickMangaCover(context: common.UIAbilityContext): Promise<string | undefined> {
  const selection = await new picker.DocumentViewPicker(context).select({
    maxSelectNumber: 1,
    fileSuffixFilters: ['图片|.jpg,.jpeg,.png,.webp,.gif,.avif,.heic,.heif']
  });
  if (selection.length === 0) return undefined;
  return storeMangaCover(context, selection[0]);
}

export async function storeMangaCover(context: common.UIAbilityContext, uri: string): Promise<string> {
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
      await safeFileWrite(staged, bytes);
      await safeFileRename(staged, path);
    } finally {
      await safeFileUnlink(staged);
    }
  }
  return `file://${path}`;
}
