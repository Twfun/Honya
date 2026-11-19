import cryptoFramework from '@ohos.security.cryptoFramework';
import util from '@ohos.util';

export const MANWA_PAGE_FORMAT_HEADER: string = 'X-Mihon-Image-Format';
export const MANWA_PAGE_FORMAT: string = 'manwa-public';
export const MANWA_STABLE_IMAGE_ORIGIN: string = 'https://mwtuwu.cc';
export const MANWA_BACKUP_IMAGE_ORIGIN: string = 'https://manwauu.cc';

// Mirrors the anonymous chapter viewer's publicly shipped BaseUtil image format.
const BROWSER_FORMAT_KEY: Uint8Array = new util.TextEncoder().encodeInto('0B6666A0-BB59-1381-B746-a0E4C9AC');

export function isManwaPageUri(uri: string): boolean {
  return /^https:\/\/(?:mwtuwu\.cc|manwauu\.cc|tu\.mwzu\.cc|ce\.mwzu\.cc|tu\.mhttu\.cc|52\.128\.238\.250:5367)\/en_images\//.test(uri);
}

export function isManwaCoverUri(uri: string | undefined): boolean {
  return uri !== undefined &&
    /^https:\/\/(?:(?:ce|tu)\.mwzu\.cc|tu\.mhttu\.cc|52\.128\.238\.250:5367)\/en_images\/[^/?#]+\/cover\/[^/?#]+(?:\?[^#]*)?$/.test(uri);
}

export async function decodeManwaPublicImage(body: ArrayBuffer): Promise<ArrayBuffer> {
  if (body.byteLength <= 16 || body.byteLength % 16 !== 0) throw new Error('无效的漫蛙图片封装');
  const key = await cryptoFramework.createSymKeyGenerator('AES256').convertKey({ data: BROWSER_FORMAT_KEY });
  const cipher = cryptoFramework.createCipher('AES256|CBC|PKCS7');
  const iv: cryptoFramework.IvParamsSpec = { algName: 'IvParamsSpec', iv: { data: new Uint8Array(body.slice(0, 16)) } };
  await cipher.init(cryptoFramework.CryptoMode.DECRYPT_MODE, key, iv);
  const bytes = (await cipher.doFinal({ data: new Uint8Array(body.slice(16)) })).data;
  return bytes.slice().buffer as ArrayBuffer;
}
