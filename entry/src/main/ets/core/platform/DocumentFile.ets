import fs from '@ohos.file.fs';
import cryptoFramework from '@ohos.security.cryptoFramework';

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

/**
 * SHA-256 requires SystemCapability.Security.CryptoFramework. Both declared
 * target device profiles (default.json for phone, tablet.json) list that
 * capability and its MessageDigest sub-capability. The SDK's dual @syscap
 * JSDoc carries a "[since 9 - 11]" suffix the ArkTS checker cannot match,
 * so it emits 3 multi-device syscap warnings here that do NOT apply on the
 * declared devices; see docs/HarmonyOS-API26-Migration-Design.md §98. We do
 * not suppress them with canIUse/@SuppressWarnings: those either cannot match
 * the suffixed name or would fabricate a capability check that returns false
 * on real devices. Every crypto call is inside try/catch instead: if a device
 * truly lacks the capability the SDK throws and we surface a clear error,
 * never a fabricated hash.
 */
export async function sha256Hex(bytes: Uint8Array): Promise<string> {
  try {
    const digest = cryptoFramework.createMd('SHA256');
    await digest.update({ data: bytes });
    const value = await digest.digest();
    return Array.from(value.data, (byte: number): string => byte.toString(16).padStart(2, '0')).join('');
  } catch (error) {
    throw new Error(`无法计算文件 SHA-256：${error instanceof Error ? error.message : String(error)}`);
  }
}
