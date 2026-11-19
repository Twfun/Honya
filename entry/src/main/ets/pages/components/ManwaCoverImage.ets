import { imageRuntime } from '../../core/reader/ImageRuntime';
import { MANWA_PAGE_FORMAT_HEADER, MANWA_PAGE_FORMAT } from '../../core/source/ManwaPageFormat';

@Component
export struct ManwaCoverImage {
  @Prop @Watch('loadCover') uri: string = '';
  @Prop coverWidth: number | string = '100%';
  @Prop coverHeight: number | string = 0;
  @Prop coverRatio: number = 0;
  @Prop radius: number = 0;
  @Prop fallback: string = '无封面';
  @StorageProp('appThemeCardBg') private themeCardBg: string = '#F3EDF7';
  @StorageProp('appThemeSubtext') private themeSubtext: string = '#49454F';
  @State private imageUri: string = '';
  private request: number = 0;

  aboutToAppear(): void { this.loadCover(); }
  aboutToDisappear(): void { this.request++; }

  private loadCover(): void {
    const request = ++this.request;
    this.imageUri = '';
    const headers: Record<string, string> = {};
    headers['Referer'] = this.uri.includes('52.128.238.250') || this.uri.includes('tu.mwzu.cc')
      ? 'https://manwari.cc/' : 'https://manwadz.cc/';
    headers[MANWA_PAGE_FORMAT_HEADER] = MANWA_PAGE_FORMAT;
    imageRuntime.resolve({ index: 0, url: this.uri, headers }).then((image) => {
      if (request === this.request && image.url.startsWith('file://')) this.imageUri = image.url;
    }).catch(() => {});
  }

  build() {
    Stack() {
      if (this.imageUri) {
        Image(this.imageUri).width('100%').height('100%').objectFit(ImageFit.Cover)
          .onError(() => { this.imageUri = ''; })
      } else {
        Text(this.fallback).fontSize(12).fontColor(this.themeSubtext)
      }
    }
    .width(this.coverWidth)
    .height(this.coverRatio > 0 ? undefined : this.coverHeight)
    .aspectRatio(this.coverRatio > 0 ? this.coverRatio : undefined)
    .borderRadius(this.radius)
    .backgroundColor(this.fallback ? this.themeCardBg : Color.Transparent)
    .clip(true)
  }
}
