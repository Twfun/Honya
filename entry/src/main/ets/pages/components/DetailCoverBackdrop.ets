import { ManwaCoverImage } from './ManwaCoverImage';
import { isManwaCoverUri } from '../../core/source/ManwaPageFormat';

export interface DetailCoverStatus {
  readonly id: number;
  readonly uri: string;
  readonly height: number;
  readonly opacity: number;
}

export const EMPTY_DETAIL_COVER_STATUS: DetailCoverStatus = { id: 0, uri: '', height: 0, opacity: 0 };

let nextCoverStatusId: number = 0;

@Component
export struct DetailCoverArtwork {
  @Prop @Watch('resetArtwork') uri: string = '';
  @Prop artworkHeight: number = 0;
  @Prop offsetY: number = 0;
  @StorageProp('appThemeBg') private themeBg: string = '#FFFBFE';

  @State private imageReady: boolean = false;

  private resetArtwork(): void { this.imageReady = false; }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      if (isManwaCoverUri(this.uri)) {
        ManwaCoverImage({ uri: this.uri, coverWidth: '100%', coverHeight: '100%', fallback: '' })
          .blur(22).opacity(0.38)
      } else if (this.uri) {
        Image(this.uri).width('100%').height('100%').objectFit(ImageFit.Cover)
          .onComplete(() => { this.imageReady = true; })
          .onError(() => { this.imageReady = false; })
          .blur(22).opacity(this.imageReady ? 0.38 : 0)
      }
      if (this.imageReady || isManwaCoverUri(this.uri)) {
        Column().width('100%').height('100%')
          .linearGradient({ direction: GradientDirection.Bottom,
            colors: [['#00' + this.themeBg.substring(1), 0], ['#00' + this.themeBg.substring(1), 0.35], [this.themeBg, 1]] })
      }
    }.width('100%').height(this.artworkHeight).translate({ y: this.offsetY })
  }
}

@Component
export struct DetailCoverBackdrop {
  @Prop @Watch('publishStatus') uri: string = '';
  @Prop toolbarHeight: number = 56;
  @Prop @Watch('publishStatus') visibilityFactor: number = 1;
  @StorageProp('appTopInset') private topInset: number = 0;
  private readonly coverStatusId: number = ++nextCoverStatusId;

  aboutToAppear(): void { this.publishStatus(); }

  aboutToDisappear(): void {
    if (AppStorage.get<DetailCoverStatus>('detailCoverStatus')?.id === this.coverStatusId) {
      AppStorage.setOrCreate<DetailCoverStatus>('detailCoverStatus', EMPTY_DETAIL_COVER_STATUS);
    }
  }

  private publishStatus(): void {
    AppStorage.setOrCreate<DetailCoverStatus>('detailCoverStatus', {
      id: this.coverStatusId, uri: this.uri, height: this.toolbarHeight + 190, opacity: this.visibilityFactor
    });
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      if (this.uri && this.visibilityFactor > 0) {
        DetailCoverArtwork({
          uri: this.uri,
          artworkHeight: this.topInset + this.toolbarHeight + 190,
          offsetY: -this.topInset
        })
      }
    }
    .width('100%').height(this.toolbarHeight + 190)
    .clip(true).opacity(this.visibilityFactor)
    .hitTestBehavior(HitTestMode.None)
    .accessibilityLevel('no-hide-descendants')
  }
}
