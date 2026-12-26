import { image } from '@kit.ImageKit';
import { decodeReaderImageRegion } from '../../core/reader/Api26ImageCache';

@Component
struct ReaderLongImageRegion {
  @Prop uri: string = '';
  @Prop region: image.Region = { x: 0, y: 0, size: { width: 1, height: 1 } };
  @State private pixelMap: image.PixelMap | undefined = undefined;
  private visible: boolean = false;
  private loading: boolean = false;

  aboutToDisappear(): void {
    this.updateVisibility(false);
  }

  private updateVisibility(visible: boolean): void {
    this.visible = visible;
    if (!visible) {
      const old = this.pixelMap;
      this.pixelMap = undefined;
      if (old) setTimeout(() => { old.release().catch(() => {}); }, 150);
      return;
    }
    if (this.pixelMap || this.loading) return;
    this.loading = true;
    decodeReaderImageRegion(this.uri, this.region).then((decoded: image.PixelMap) => {
      if (this.visible) this.pixelMap = decoded;
      else decoded.release().catch(() => {});
    }).catch(() => {}).finally(() => { this.loading = false; });
  }

  build() {
    Stack() {
      if (this.pixelMap) Image(this.pixelMap).width('100%').height('100%').objectFit(ImageFit.Fill)
    }
    .width('100%').aspectRatio(this.region.size.width / this.region.size.height)
    .hitTestBehavior(HitTestMode.None).accessibilityLevel('no-hide-descendants')
    .onVisibleAreaChange([0], (_: boolean, ratio: number) => this.updateVisibility(ratio > 0), true)
  }
}

@Component
export struct ReaderLongImage {
  @Prop uri: string = '';
  @Prop region: image.Region = { x: 0, y: 0, size: { width: 1, height: 1 } };

  private regions(): image.Region[] {
    const regions: image.Region[] = [];
    const size = this.region.size;
    const tileHeight = Math.max(1024, Math.ceil(size.height / 64));
    for (let y = 0; y < size.height; y += tileHeight) {
      regions.push({ x: this.region.x, y: this.region.y + y,
        size: { width: size.width, height: Math.min(tileHeight, size.height - y) } });
    }
    return regions;
  }

  build() {
    Column() {
      ForEach(this.regions(), (region: image.Region) => {
        ReaderLongImageRegion({ uri: this.uri, region })
      }, (region: image.Region) => String(region.y))
    }.width('100%').hitTestBehavior(HitTestMode.None)
  }
}
