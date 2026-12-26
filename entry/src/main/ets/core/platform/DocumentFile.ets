import fs from '@ohos.file.fs';
export { sha256Hex } from './PlatformCrypto';

export async function readDocumentBytes(uri: string, maxBytes: number, regularOnly: boolean = false): Promise<ArrayBuffer> {
  let file: fs.File | undefined;
  let buffer: ArrayBuffer;
  try {
    const flags = regularOnly ? fs.OpenMode.READ_ONLY | fs.OpenMode.NOFOLLOW | fs.OpenMode.NONBLOCK : fs.OpenMode.READ_ONLY;
    file = await fs.open(uri, flags);
    const stat: fs.Stat = await fs.stat(file.fd);
    if (regularOnly && !stat.isFile()) throw new Error('仅支持普通文件');
    if (stat.size > maxBytes) {
      throw new Error(`文件超过安全上限 ${Math.floor(maxBytes / 1024 / 1024)} MB，已拒绝读取`);
    }
    buffer = new ArrayBuffer(stat.size);
    let offset: number = await fs.read(file.fd, buffer);
    while (offset < stat.size) {
      const remaining = new ArrayBuffer(stat.size - offset);
      const readBytes: number = await fs.read(file.fd, remaining);
      if (readBytes <= 0) throw new Error('文件读取不完整');
      new Uint8Array(buffer).set(new Uint8Array(remaining, 0, readBytes), offset);
      offset += readBytes;
    }
  } catch (error) {
    throw new Error(`文件读取失败：${error instanceof Error ? error.message : String(error)}`);
  } finally {
    if (file) {
      try { await fs.close(file.fd); } catch (_) { /* close best effort */ }
    }
  }
  return buffer;
}
