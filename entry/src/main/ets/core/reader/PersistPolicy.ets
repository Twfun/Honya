import type fs from '@ohos.file.fs';

export function nonEmptyFileSize(file: fs.Stat | undefined): number | undefined {
  if (!file) return undefined;
  try {
    const size = file.size;
    return file.isFile() && Number.isFinite(size) && size > 0 ? size : undefined;
  } catch (_) {
    return undefined;
  }
}

/** `file://` URI for an already-persisted target (never double-prefixed). */
export function reusePath(existingAbsolutePath: string): string {
  return existingAbsolutePath.startsWith('file://') ? existingAbsolutePath : `file://${existingAbsolutePath}`;
}
