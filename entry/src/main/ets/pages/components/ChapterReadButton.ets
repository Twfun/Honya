import { curves } from '@kit.ArkUI';
import { BusinessError, deviceInfo, systemDateTime } from '@kit.BasicServicesKit';
import { motion } from '@kit.MultimodalAwarenessKit';
import { updatesPreferences } from '../../core/data/UpdatesPreferences';

const GRIP_WINDOW_MS: number = 60 * 60 * 1000;
const GRIP_LIMIT: number = 3;
const GRIP_RETRY_DELAY_MS: number = 1000;
const GRIP_RETRY_LIMIT: number = 3;
const GRIP_QUOTA_KEY: string = 'chapter_read_grip_quota';
interface GripQuota {
  readonly resetAt: number;
  readonly bootCount?: number;
  readonly resetUptime?: number;
  readonly detections: number;
  readonly left: boolean;
}
let gripResetUptime: number = 0;
let gripDetections: number = 0;
let lastDetectedGripLeft: boolean = false;
let lastGripLeft: boolean = false;
let gripQuotaReady: boolean = false;
let gripQuotaLoad: Promise<void> | undefined;
let gripQuotaSave: Promise<void> = Promise.resolve();
let gripUnavailable: boolean = false;
const gripListeners = new Set<(left: boolean) => void>();
let gripCallback: ((status: motion.HoldingHandStatus) => void) | undefined;
let gripResetTimer: number = -1;
let gripSubscribeTimer: number = -1;
let gripSubscribeFailures: number = 0;
let gripUnsubscribing: boolean = false;

function gripUptime(): number {
  return systemDateTime.getUptime(systemDateTime.TimeType.STARTUP);
}

function gripChanged(status: motion.HoldingHandStatus): void {
  let left: boolean;
  if (canIUse('SystemCapability.MultimodalAwareness.Motion')) {
    if (status !== motion.HoldingHandStatus.LEFT_HAND_HELD && status !== motion.HoldingHandStatus.RIGHT_HAND_HELD) return;
    left = status === motion.HoldingHandStatus.LEFT_HAND_HELD;
  } else { return; }
  const now = gripUptime();
  if (now >= gripResetUptime) {
    gripResetUptime = now + GRIP_WINDOW_MS;
    gripDetections = 0;
  }
  if (gripDetections >= GRIP_LIMIT) {
    syncGripSubscription();
    return;
  }
  if (gripDetections > 0 && left === lastDetectedGripLeft) return;
  gripDetections++;
  lastDetectedGripLeft = left;
  const quota: GripQuota = {
    resetAt: Date.now() + (gripResetUptime - now), bootCount: deviceInfo.bootCount,
    resetUptime: gripResetUptime, detections: gripDetections, left
  };
  gripQuotaSave = gripQuotaSave.then(async (): Promise<void> => {
    await updatesPreferences.setCustomPreference(GRIP_QUOTA_KEY, JSON.stringify(quota));
    if (gripResetUptime !== quota.resetUptime) return;
    lastGripLeft = left;
    for (const listener of gripListeners) listener(left);
  }).catch(() => {});
  if (gripDetections === GRIP_LIMIT) syncGripSubscription();
}

function removeGripCallback(callback: (status: motion.HoldingHandStatus) => void, retries: number): void {
  try {
    if (canIUse('SystemCapability.MultimodalAwareness.Motion')) motion.off('holdingHandChanged', callback);
  } catch (err) {
    const code = (err as BusinessError).code;
    console.warn(`ChapterReadButton: holdingHandChanged unsubscribe failed (${code})`);
    if ((code === 31500001 || code === 31500003) && retries < GRIP_RETRY_LIMIT) {
      setTimeout(() => { removeGripCallback(callback, retries + 1); }, GRIP_RETRY_DELAY_MS);
      return;
    }
    gripUnavailable = true;
  }
  gripUnsubscribing = false;
  if (retries > 0) syncGripSubscription();
}

function stopGripSubscription(): void {
  if (gripResetTimer >= 0) clearTimeout(gripResetTimer);
  gripResetTimer = -1;
  if (gripSubscribeTimer >= 0) clearTimeout(gripSubscribeTimer);
  gripSubscribeTimer = -1;
  gripSubscribeFailures = 0;
  const callback = gripCallback;
  gripCallback = undefined;
  if (!callback) return;
  gripUnsubscribing = true;
  removeGripCallback(callback, 0);
}

function syncGripSubscription(): void {
  if (gripListeners.size === 0 || gripUnavailable) {
    stopGripSubscription();
    return;
  }
  const remaining = gripResetUptime - gripUptime();
  if (gripDetections >= GRIP_LIMIT && remaining > 0) {
    if (gripResetTimer >= 0) return;
    stopGripSubscription();
    if (gripUnavailable) return;
    gripResetTimer = setTimeout(() => {
      gripResetTimer = -1;
      syncGripSubscription();
    }, remaining);
    return;
  }
  if (gripResetTimer >= 0) {
    clearTimeout(gripResetTimer);
    gripResetTimer = -1;
  }
  if (gripCallback || gripUnsubscribing || gripSubscribeTimer >= 0 || gripSubscribeFailures > GRIP_RETRY_LIMIT) return;
  const callback = (status: motion.HoldingHandStatus): void => {
    if (gripCallback !== callback || gripUnavailable) return;
    setTimeout(() => {
      if (gripCallback === callback && !gripUnavailable) gripChanged(status);
    }, 0);
  };
  try {
    if (canIUse('SystemCapability.MultimodalAwareness.Motion')) {
      gripCallback = callback;
      motion.on('holdingHandChanged', callback);
      gripSubscribeFailures = 0;
    } else { gripUnavailable = true; }
  } catch (err) {
    gripCallback = undefined;
    const code = (err as BusinessError).code;
    gripUnavailable = code === 801 || code === 201;
    console.warn(`ChapterReadButton: holdingHandChanged subscribe failed (${code})`);
    if ((code === 31500001 || code === 31500002) && ++gripSubscribeFailures <= GRIP_RETRY_LIMIT) {
      gripSubscribeTimer = setTimeout(() => {
        gripSubscribeTimer = -1;
        syncGripSubscription();
      }, GRIP_RETRY_DELAY_MS);
    }
  }
}

@Component
export struct ChapterReadButton {
  @Prop compact: boolean = false;
  @Prop @Watch('syncGrip') busy: boolean = false;
  @Prop resume: boolean = false;
  @Prop @Watch('syncGrip') gripActive: boolean = true;
  onRead: () => void = (): void => {};
  @StorageProp('appBottomInset') private bottomInset: number = 0;
  @StorageProp('appForeground') @Watch('syncGrip') private foreground: boolean = false;
  @StorageProp('appLockBlocked') @Watch('syncGrip') private appLockBlocked: boolean = true;
  @StorageProp('appThemePrimary') private themePrimary: string = '#6750A4';
  @StorageProp('appThemeOnPrimary') private themeOnPrimary: string = '#FFFFFF';
  @State private left: boolean = lastGripLeft;
  @State private trackWidth: number = 0;
  private mounted: boolean = false;
  private pressed: boolean = false;
  private readonly updateGripSide = (left: boolean): void => {
    if (!this.pressed && !this.busy) this.left = left;
  };
  private readonly expandCurve: ICurve = curves.interpolatingSpring(0, 1, 200, 17);

  aboutToAppear(): void {
    this.mounted = true;
    if (!canIUse('SystemCapability.MultimodalAwareness.Motion')) return;
    if (!gripQuotaLoad) {
      gripQuotaLoad = updatesPreferences.getCustomPreference<string>(GRIP_QUOTA_KEY, '').then((raw: string) => {
        if (!raw) return;
        const quota = JSON.parse(raw) as GripQuota;
        const now = gripUptime();
        const bootCount = deviceInfo.bootCount;
        const remaining = bootCount >= 0 && quota.bootCount === bootCount && quota.resetUptime !== undefined
          ? quota.resetUptime - now : quota.resetAt - Date.now();
        if (remaining > 0 && remaining <= GRIP_WINDOW_MS &&
          Number.isInteger(quota.detections) && quota.detections >= 0 && quota.detections <= GRIP_LIMIT) {
          gripResetUptime = now + remaining;
          gripDetections = quota.detections;
          lastGripLeft = quota.left === true;
          lastDetectedGripLeft = lastGripLeft;
        }
      }).catch(() => {}).finally(() => { gripQuotaReady = true; });
    }
    gripQuotaLoad.then(() => this.syncGrip());
  }

  aboutToDisappear(): void {
    this.mounted = false;
    this.syncGrip();
  }

  private syncGrip(): void {
    if (!this.mounted || !this.foreground || this.appLockBlocked || !this.gripActive ||
      this.busy || !gripQuotaReady || gripUnavailable) {
      this.pressed = false;
      gripListeners.delete(this.updateGripSide);
    } else {
      this.updateGripSide(lastGripLeft);
      gripListeners.add(this.updateGripSide);
    }
    syncGripSubscription();
  }

  private label(): string {
    return this.busy ? '正在打开…' : this.resume ? '继续阅读' : '开始阅读';
  }

  private buttonWidth(): number {
    return this.compact ? 48 : this.busy ? 134 : 90;
  }

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: this.busy ? 8 : 6 }) {
          Shape() {
            Path().commands('M8 5v14l11-7z').fill(this.themeOnPrimary).strokeWidth(0)
          }.viewPort({ x: 0, y: 0, width: '24px', height: '24px' })
            .width(this.compact ? 18 : 16).height(this.compact ? 18 : 16)
            .accessibilityLevel('no')
          Text(this.label()).fontSize(13).fontWeight(FontWeight.Medium).fontColor(this.themeOnPrimary)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            .opacity(this.compact ? 0 : 1)
            .animation({ duration: 140, curve: Curve.Friction })
            .accessibilityLevel('no')
        }.width(this.busy ? 134 : 90).height('100%')
          .alignItems(VerticalAlign.Center)
          .justifyContent(this.compact ? FlexAlign.Start : FlexAlign.Center)
          .padding({ left: this.compact ? 15 : 0, right: this.compact ? 0 : 5 })
      }
      .align(Alignment.Start).padding(0)
      .width(this.buttonWidth()).height(this.compact ? 48 : 55)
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
          if (!this.busy) this.left = lastGripLeft;
        }
      })
      .onClick(() => { this.onRead(); })
    }
    .width('100%').height((this.compact ? 64 : 71) + this.bottomInset)
    .hitTestBehavior(HitTestMode.None)
    .onAreaChange((_: Area, area: Area) => { this.trackWidth = Number(area.width); })
  }
}
