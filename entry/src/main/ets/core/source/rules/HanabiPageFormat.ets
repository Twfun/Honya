import cryptoFramework from '@ohos.security.cryptoFramework';
import util from '@ohos.util';
import { image } from '@kit.ImageKit';

const BROWSER_TICKET_KEY = 'bbbd0365d81d8dafda24f7f8d0c16974eaad26faf3610152af92f4571f6dcf45';
const TILE_COLUMNS = 4;
const TILE_COUNT = TILE_COLUMNS * TILE_COLUMNS;

function rotate(value: number, bits: number): number {
  return (value << bits) | (value >>> (32 - bits));
}

function quarterRound(state: Uint32Array, a: number, b: number, c: number, d: number): void {
  state[a] += state[b];
  state[d] = rotate(state[d] ^ state[a], 16);
  state[c] += state[d];
  state[b] = rotate(state[b] ^ state[c], 12);
  state[a] += state[b];
  state[d] = rotate(state[d] ^ state[a], 8);
  state[c] += state[d];
  state[b] = rotate(state[b] ^ state[c], 7);
}

export async function hanabiTilePermutation(wrapped: string, nonce: string): Promise<number[]> {
  const codec = new util.Base64Helper();
  const ticket = codec.decodeSync(wrapped);
  const iv = codec.decodeSync(nonce);
  if (ticket.length !== 32 || iv.length !== 12) throw new Error('花火漫画游客拼图票据无效');
  const keyBytes = new Uint8Array(32);
  for (let i = 0; i < keyBytes.length; i++) keyBytes[i] = Number.parseInt(BROWSER_TICKET_KEY.substring(i * 2, i * 2 + 2), 16);
  const key = await cryptoFramework.createSymKeyGenerator('AES256').convertKey({ data: keyBytes });
  const cipher = cryptoFramework.createCipher('AES256|GCM|NoPadding');
  const params: cryptoFramework.GcmParamsSpec = { algName: 'GcmParamsSpec', iv: { data: iv },
    aad: { data: new Uint8Array() }, authTag: { data: ticket.slice(16) } };
  await cipher.init(cryptoFramework.CryptoMode.DECRYPT_MODE, key, params);
  const seed = await cipher.doFinal({ data: ticket.slice(0, 16) });
  if (seed.data.length !== 16) throw new Error('花火漫画游客拼图材料无效');
  const hash = cryptoFramework.createMd('SHA256');
  await hash.update(seed);
  const digest = (await hash.digest()).data;
  const words = new DataView(digest.buffer, digest.byteOffset, digest.byteLength);
  const start = new Uint32Array([0x61707865, 0x3320646e, 0x79622d32, 0x6b206574, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]);
  for (let i = 0; i < 8; i++) start[i + 4] = words.getUint32(i * 4, true);
  const state = start.slice();
  for (let round = 0; round < 4; round++) {
    quarterRound(state, 0, 4, 8, 12);
    quarterRound(state, 1, 5, 9, 13);
    quarterRound(state, 2, 6, 10, 14);
    quarterRound(state, 3, 7, 11, 15);
    quarterRound(state, 0, 5, 10, 15);
    quarterRound(state, 1, 6, 11, 12);
    quarterRound(state, 2, 7, 8, 13);
    quarterRound(state, 3, 4, 9, 14);
  }
  for (let i = 0; i < state.length; i++) state[i] += start[i];
  const order: number[] = [];
  for (let source = 0; source < TILE_COUNT; source++) order.push(source);
  for (let i = TILE_COUNT - 1; i > 0; i--) {
    const other = state[TILE_COUNT - 1 - i] % (i + 1);
    const previous = order[i];
    order[i] = order[other];
    order[other] = previous;
  }
  return order;
}

export function restoreHanabiTiles(source: Uint8Array, width: number, height: number, order: number[]): Uint8Array {
  const target = new Uint8Array(source.length);
  for (let i = 0; i < TILE_COUNT; i++) {
    const dest = order[i];
    const col = i % TILE_COLUMNS;
    const row = Math.floor(i / TILE_COLUMNS);
    const destCol = dest % TILE_COLUMNS;
    const destRow = Math.floor(dest / TILE_COLUMNS);
    const left = Math.floor(col * width / TILE_COLUMNS);
    const top = Math.floor(row * height / TILE_COLUMNS);
    const destLeft = Math.floor(destCol * width / TILE_COLUMNS);
    const destTop = Math.floor(destRow * height / TILE_COLUMNS);
    const copyBytes = 4 * Math.min(Math.floor((col + 1) * width / TILE_COLUMNS) - left,
      Math.floor((destCol + 1) * width / TILE_COLUMNS) - destLeft);
    const rows = Math.min(Math.floor((row + 1) * height / TILE_COLUMNS) - top,
      Math.floor((destRow + 1) * height / TILE_COLUMNS) - destTop);
    for (let y = 0; y < rows; y++) {
      const start = 4 * ((top + y) * width + left);
      target.set(source.subarray(start, start + copyBytes), 4 * ((destTop + y) * width + destLeft));
    }
  }
  return target;
}

export async function restoreHanabiPages(payload: ArrayBuffer, ticket: string, nonce: string): Promise<ArrayBuffer> {
  const order = await hanabiTilePermutation(ticket, nonce);
  const source = image.createImageSource(payload);
  try {
    const size = (await source.getImageInfo()).size;
    if (size.width < TILE_COLUMNS || size.height < TILE_COLUMNS || size.width * size.height > 8388608) {
      throw new Error('花火漫画游客页图尺寸无效');
    }
    const map = await source.createPixelMap({ desiredPixelFormat: image.PixelMapFormat.RGBA_8888 });
    const raw = new ArrayBuffer(size.width * size.height * 4);
    try {
      await map.readPixelsToBuffer(raw);
    } finally {
      await map.release();
    }
    const restored = restoreHanabiTiles(new Uint8Array(raw), size.width, size.height, order);
    const pixels = await image.createPixelMap(restored.buffer, { size, pixelFormat: image.PixelMapFormat.RGBA_8888 });
    const packer = image.createImagePacker();
    try {
      return await packer.packToData(pixels, { format: 'image/png', quality: 100 });
    } finally {
      await packer.release();
      await pixels.release();
    }
  } finally {
    await source.release();
  }
}
