import fs from '@ohos.file.fs';
import { image } from '@kit.ImageKit';

interface CroppedReaderImage {
  readonly pixelMap: image.PixelMap;
  readonly region: image.Region;
}

function cropPreviewSize(size: image.Size): image.Size {
  const ratio = Math.min(1, 4096 / Math.max(size.width, size.height), Math.sqrt(4194304 / (size.width * size.height)));
  return { width: Math.max(1, Math.floor(size.width * ratio)), height: Math.max(1, Math.floor(size.height * ratio)) };
}

function borderLength(pixels: Uint8Array, width: number, height: number, vertical: boolean, reverse: boolean): number {
  const length = vertical ? width : height;
  const cross = vertical ? height : width;
  let border = 0;
  for (let offset = 0; offset < length / 4; offset++) {
    const coordinate = reverse ? length - 1 - offset : offset;
    let white = true;
    let black = true;
    for (let index = 0; index < cross && (white || black); index++) {
      const byte = (vertical ? index * width + coordinate : coordinate * width + index) * 4;
      if (pixels[byte + 3] <= 8) {
        black = false;
      } else {
        white = white && pixels[byte] >= 244 && pixels[byte + 1] >= 244 && pixels[byte + 2] >= 244;
        black = black && pixels[byte] <= 12 && pixels[byte + 1] <= 12 && pixels[byte + 2] <= 12;
      }
    }
    if (!white && !black) break;
    border++;
  }
  return border > 1 && border < length / 4 ? border - 1 : 0;
}

export async function cropReaderBorders(uri: string): Promise<CroppedReaderImage | undefined> {
  if (!uri.startsWith('file://')) return undefined;
  try {
    const file = await fs.open(uri, fs.OpenMode.READ_ONLY);
    try {
      const source = image.createImageSource(file.fd);
      try {
        const info = await source.getImageInfo();
        if (info.mimeType === 'image/gif' || await source.getFrameCount() > 1) return undefined;
        const scale = Math.min(1, 384 / Math.max(info.size.width, info.size.height));
        const width = Math.max(1, Math.round(info.size.width * scale));
        const height = Math.max(1, Math.round(info.size.height * scale));
        const preview = await source.createPixelMap({ desiredSize: { width, height },
          desiredPixelFormat: image.PixelMapFormat.RGBA_8888 });
        const buffer = new ArrayBuffer(width * height * 4);
        try {
          const size = (await preview.getImageInfo()).size;
          if (size.width !== width || size.height !== height) return undefined;
          await preview.readPixelsToBuffer(buffer);
        } finally {
          await preview.release();
        }
        const pixels = new Uint8Array(buffer);
        const left = Math.floor(borderLength(pixels, width, height, true, false) * info.size.width / width);
        const right = Math.floor(borderLength(pixels, width, height, true, true) * info.size.width / width);
        const top = Math.floor(borderLength(pixels, width, height, false, false) * info.size.height / height);
        const bottom = Math.floor(borderLength(pixels, width, height, false, true) * info.size.height / height);
        if (left + right + top + bottom === 0) return undefined;
        const size: image.Size = { width: info.size.width - left - right, height: info.size.height - top - bottom };
        const region: image.Region = { x: left, y: top, size };
        try {
          const pixelMap = await source.createPixelMap({
            desiredRegion: region,
            desiredSize: cropPreviewSize(size),
            cropAndScaleStrategy: image.CropAndScaleStrategy.CROP_FIRST
          });
          return { pixelMap, region };
        } catch (_) {
          const pixelMap = await source.createPixelMap({ desiredSize: cropPreviewSize(info.size), editable: true });
          try {
            const scaled = (await pixelMap.getImageInfo()).size;
            const x = Math.floor(left * scaled.width / info.size.width);
            const y = Math.floor(top * scaled.height / info.size.height);
            await pixelMap.applyCrop({ x, y, size: {
              width: scaled.width - x - Math.floor(right * scaled.width / info.size.width),
              height: scaled.height - y - Math.floor(bottom * scaled.height / info.size.height)
            } });
            return { pixelMap, region };
          } catch (_) {
            await pixelMap.release();
            return undefined;
          }
        }
      } finally {
        await source.release();
      }
    } finally {
      await fs.close(file.fd);
    }
  } catch (_) {
    return undefined;
  }
}
