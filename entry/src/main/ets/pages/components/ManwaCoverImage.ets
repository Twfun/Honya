@Component
export struct ManwaCoverImage {
  @Prop uri: string = '';
  @Prop coverWidth: number | string = '100%';
  @Prop coverHeight: number | string = 0;
  @Prop coverRatio: number = 0;
  @Prop radius: number = 0;
  @Prop fallback: string = '无封面';
  @StorageProp('appThemeCardBg') private themeCardBg: string = '#F3EDF7';
  @StorageProp('appThemeSubtext') private themeSubtext: string = '#49454F';

  build() {
    Stack() {
      Text(this.fallback).fontSize(12).fontColor(this.themeSubtext)
    }
    .width(this.coverWidth)
    .height(this.coverRatio > 0 ? undefined : this.coverHeight)
    .aspectRatio(this.coverRatio > 0 ? this.coverRatio : undefined)
    .borderRadius(this.radius)
    .backgroundColor(this.fallback ? this.themeCardBg : Color.Transparent)
  }
}
