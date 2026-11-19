import { curves } from '@kit.ArkUI';
import { motion } from '@kit.MultimodalAwarenessKit';

@Component
export struct ChapterReadButton {
  @Prop compact: boolean = false;
  @Prop @Watch('syncGrip') busy: boolean = false;
  @Prop resume: boolean = false;
  @Prop @Watch('syncGrip') gripActive: boolean = true;
  onRead: () => void = (): void => {};
  @StorageProp('appBottomInset') private bottomInset: number = 0;
  @StorageProp('appThemePrimary') private themePrimary: string = '#6750A4';
  @StorageProp('appThemeOnPrimary') private themeOnPrimary: string = '#FFFFFF';
  @State private left: boolean = false;
  @State private trackWidth: number = 0;
  private subscribed: boolean = false;
  private pressed: boolean = false;
  private gripLeft: boolean = false;
  private readonly expandCurve: ICurve = curves.interpolatingSpring(0, 1, 200, 17);

  aboutToAppear(): void {
    this.syncGrip();
  }

  aboutToDisappear(): void {
    this.stopGrip();
  }

  private readonly gripChanged = (status: motion.HoldingHandStatus): void => {
    if (!this.subscribed ||
      (status !== motion.HoldingHandStatus.LEFT_HAND_HELD && status !== motion.HoldingHandStatus.RIGHT_HAND_HELD)) return;
    this.gripLeft = status === motion.HoldingHandStatus.LEFT_HAND_HELD;
    if (!this.pressed && !this.busy) this.left = this.gripLeft;
  };

  private syncGrip(): void {
    if (!this.gripActive) {
      this.stopGrip();
      return;
    }
    if (!this.pressed && !this.busy) this.left = this.gripLeft;
    if (this.subscribed || !canIUse('SystemCapability.MultimodalAwareness.Motion')) return;
    try {
      this.subscribed = true;
      motion.on('holdingHandChanged', this.gripChanged);
    } catch (_) {
      this.subscribed = false;
    }
  }

  private stopGrip(): void {
    this.pressed = false;
    if (!this.subscribed) return;
    this.subscribed = false;
    try { motion.off('holdingHandChanged', this.gripChanged); } catch (_) {}
  }

  private label(): string {
    return this.busy ? '正在打开…' : this.resume ? '继续阅读' : '开始阅读';
  }

  private buttonWidth(): number {
    return this.compact ? 48 : this.busy ? 134 : 120;
  }

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: 8 }) {
          Shape() {
            Path().commands('M8 5v14l11-7z').fill(this.themeOnPrimary).strokeWidth(0)
          }.viewPort({ x: 0, y: 0, width: '24px', height: '24px' }).width(18).height(18)
            .accessibilityLevel('no')
          Text(this.label()).fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.themeOnPrimary)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            .opacity(this.compact ? 0 : 1)
            .animation({ duration: 140, curve: Curve.Friction })
            .accessibilityLevel('no')
        }.width(this.busy ? 134 : 120).height(48).padding({ left: 15 })
      }
      .align(Alignment.Start).padding(0)
      .width(this.buttonWidth()).height(48)
      .backgroundColor(this.themePrimary).borderRadius(this.compact ? 14 : 16).clip(true)
      .margin({ right: 16, bottom: 16 + this.bottomInset })
      .translate({ x: this.left ? -Math.max(0, this.trackWidth - this.buttonWidth() - 32) : 0 })
      .animation({ duration: this.compact ? 160 : 260, curve: this.compact ? Curve.Friction : this.expandCurve })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
      .enabled(!this.busy)
      .accessibilityText(this.label())
      .onTouch((event: TouchEvent) => {
        if (event.type === TouchType.Down) this.pressed = true;
        if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
          this.pressed = false;
          if (!this.busy) this.left = this.gripLeft;
        }
      })
      .onClick(() => { this.onRead(); })
    }
    .width('100%').height(64 + this.bottomInset)
    .hitTestBehavior(HitTestMode.None)
    .onAreaChange((_: Area, area: Area) => { this.trackWidth = Number(area.width); })
  }
}
