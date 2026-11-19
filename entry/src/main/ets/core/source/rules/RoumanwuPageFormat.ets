import { image } from '@kit.ImageKit';

export function restoreRoumanwuRows(pixels: Uint8Array, width: number, height: number, blocks: number): Uint8Array {
  const rowBytes: number = width * 4;
  const stride: number = Math.floor(height / blocks);
  const restored: Uint8Array = new Uint8Array(pixels.length);
  let sourceRow: number = stride * (blocks - 1);
  let targetRow: number = 0;
  for (let i: number = 0; i < blocks; i++) {
    const rows: number = i === 0 ? height - sourceRow : stride;
    restored.set(pixels.subarray(sourceRow * rowBytes, (sourceRow + rows) * rowBytes), targetRow * rowBytes);
    sourceRow -= stride;
    targetRow += rows;
  }
  return restored;
}

export function restoreBoyloveColumns(pixels: Uint8Array, width: number, height: number, blocks: number): Uint8Array {
  const rowBytes = width * 4;
  const stride = Math.floor(width / blocks);
  const restored = new Uint8Array(pixels.length);
  for (let i = 0; i < blocks; i++) {
    const sourceX = i === blocks - 1 ? 0 : width - stride * (i + 1);
    const targetX = stride * i;
    const bytes = (i === blocks - 1 ? width - targetX : stride) * 4;
    for (let y = 0; y < height; y++) {
      const offset = y * rowBytes + sourceX * 4;
      restored.set(pixels.subarray(offset, offset + bytes), y * rowBytes + targetX * 4);
    }
  }
  return restored;
}

export async function restoreRoumanwuImage(payload: ArrayBuffer, blocks: number): Promise<ArrayBuffer> {
  return restoreStripImage(payload, blocks, false);
}

export async function restoreBoyloveImage(payload: ArrayBuffer, blocks: number): Promise<ArrayBuffer> {
  return restoreStripImage(payload, blocks, true);
}

async function restoreStripImage(payload: ArrayBuffer, blocks: number, columns: boolean): Promise<ArrayBuffer> {
  const source: image.ImageSource = image.createImageSource(payload);
  try {
    const size: image.Size = (await source.getImageInfo()).size;
    if (size.width < 1 || size.height < 1 || size.width * size.height > 8388608) {
      throw new Error(columns ? '香香腐宅公开图片尺寸无效' : '肉漫屋公开图片尺寸无效');
    }
    if (columns ? size.height >= 4000 || size.width < blocks : size.height < blocks) return payload;
    const map: image.PixelMap = await source.createPixelMap({ desiredPixelFormat: image.PixelMapFormat.RGBA_8888 });
    const raw: ArrayBuffer = new ArrayBuffer(size.width * size.height * 4);
    try {
      await map.readPixelsToBuffer(raw);
    } finally {
      await map.release();
    }
    const restored: Uint8Array = columns ? restoreBoyloveColumns(new Uint8Array(raw), size.width, size.height, blocks) :
      restoreRoumanwuRows(new Uint8Array(raw), size.width, size.height, blocks);
    const output: image.PixelMap = await image.createPixelMap(restored.buffer, { size, pixelFormat: image.PixelMapFormat.RGBA_8888 });
    const packer: image.ImagePacker = image.createImagePacker();
    try {
      return await packer.packToData(output, { format: 'image/jpeg', quality: 90 });
    } finally {
      await packer.release();
      await output.release();
    }
  } finally {
    await source.release();
  }
}
