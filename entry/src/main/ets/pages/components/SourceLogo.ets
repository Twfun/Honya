import { readableThemeAccent } from '../../core/data/ThemePalette';

@Component
export struct SourceLogo {
  @Prop @Watch('onIconUrlChanged') iconUrl: string = '';
  @Prop title: string = '';
  @Prop logoSize: number = 40;
  @Prop cornerRadius: number = 10;
  @StorageProp('appThemeCardBg') private themeCardBg: string = '#F3EDF7';
  @StorageProp('appThemeDivider') private themeDivider: string = '#E6E0E9';
  @StorageProp('appThemePrimaryContainer') private themePrimaryContainer: string = '#EADDFF';
  @StorageProp('appThemePrimary') private themePrimary: string = '#6750A4';
  @StorageProp('appThemeText') private themeText: string = '#1D1B20';
  @State private loadFailed: boolean = false;
  @State private loaded: boolean = false;

  private onIconUrlChanged(): void {
    this.loadFailed = false;
    this.loaded = false;
  }

  private monogram(): string {
    return (Array.from(this.title.trim())[0] ?? '漫').toUpperCase();
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (!this.loaded) {
        Text(this.monogram())
          .fontSize(Math.max(13, Math.round(this.logoSize * 0.42)))
          .fontWeight(FontWeight.Medium)
          .fontColor(readableThemeAccent(this.themePrimary, this.themePrimaryContainer, this.themeText))
      }
      if (this.iconUrl.length > 0 && !this.loadFailed) {
        Image(this.iconUrl)
          .width('100%').height('100%').padding(Math.max(3, Math.round(this.logoSize * 0.1)))
          .objectFit(ImageFit.Contain)
          .opacity(this.loaded ? 1 : 0)
          .onComplete((event) => {
            if (event?.loadingStatus === 1) this.loaded = true;
          })
          .onError(() => {
            this.loaded = false;
            this.loadFailed = true;
          })
      }
    }
    .width(this.logoSize)
    .height(this.logoSize)
    .backgroundColor(this.loaded ? this.themeCardBg : this.themePrimaryContainer)
    .border({ width: 1, color: this.themeDivider, radius: this.cornerRadius })
    .clip(true)
    .accessibilityLevel('no')
  }
}
