import cryptoFramework from '@ohos.security.cryptoFramework';
import util from '@ohos.util';
import { image } from '@kit.ImageKit';
import { TOONLOOK_STRIP_HEIGHT, toonLookSeed } from './ToonLookPublic';

export function toonLookStripOrder(count: number, seed: number): number[] {
  const order: number[] = [];
  for (let i = 0; i < count; i++) order.push(i);
  let state: number = seed >>> 0;
  for (let i = count - 1; i > 0; i--) {
    state = (state + 0x6d2b79f5) >>> 0;
    let random: number = Math.imul(state ^ (state >>> 15), state | 1);
    random ^= random + Math.imul(random ^ (random >>> 7), random | 61);
    const position: number = Math.floor(((random ^ (random >>> 14)) >>> 0) / 4294967296 * (i + 1));
    const swap: number = order[i];
    order[i] = order[position];
    order[position] = swap;
  }
  return order;
}

export function restoreToonLookStrips(pixels: Uint8Array, rowBytes: number, order: number[]): Uint8Array {
  const stripBytes: number = rowBytes * TOONLOOK_STRIP_HEIGHT;
  const restored: Uint8Array = pixels.slice();
  for (let i = 0; i < order.length; i++) restored.set(pixels.subarray(i * stripBytes, (i + 1) * stripBytes), order[i] * stripBytes);
  return restored;
}

export async function restoreToonLookImage(bytes: ArrayBuffer, target: string): Promise<ArrayBuffer> {
  const key: string = toonLookSeed(target);
  const source: image.ImageSource = image.createImageSource(bytes);
  try {
    const size: image.Size = (await source.getImageInfo()).size;
    if (size.width < 1 || size.height < 1 || size.width * size.height > 8388608) throw new Error('ToonLook 公开图片尺寸无效');
    const strips: number = Math.floor(size.height / TOONLOOK_STRIP_HEIGHT);
    if (strips < 2) return bytes;
    const hash = cryptoFramework.createMd('SHA256');
    await hash.update({ data: new util.TextEncoder().encodeInto(key) });
    const digest: Uint8Array = (await hash.digest()).data;
    const order: number[] = toonLookStripOrder(strips, new DataView(digest.buffer, digest.byteOffset, digest.byteLength).getUint32(0));
    if (order.every((value: number, index: number): boolean => value === index)) return bytes;
    const map: image.PixelMap = await source.createPixelMap({ desiredPixelFormat: image.PixelMapFormat.RGBA_8888 });
    const raw: ArrayBuffer = new ArrayBuffer(size.width * size.height * 4);
    try {
      await map.readPixelsToBuffer(raw);
    } finally {
      await map.release();
    }
    const restored: Uint8Array = restoreToonLookStrips(new Uint8Array(raw), size.width * 4, order);
    const pixels: image.PixelMap = await image.createPixelMap(restored.buffer, { size, pixelFormat: image.PixelMapFormat.RGBA_8888 });
    const packer: image.ImagePacker = image.createImagePacker();
    try {
      return await packer.packToData(pixels, { format: 'image/webp', quality: 90 });
    } finally {
      await packer.release();
      await pixels.release();
    }
  } finally {
    await source.release();
  }
}
