import { AnimatorResult, curves, PathShape } from '@kit.ArkUI';

const PATH_NUMBER = /-?(?:\d*\.\d+|\d+)(?:[eE][+-]?\d+)?/g;

class PathMorph {
  private readonly segments: string[];
  private readonly starts: number[];
  private readonly deltas: number[];
  private readonly from: string;
  private readonly to: string;

  constructor(from: string, to: string) {
    this.from = from;
    this.to = to;
    this.segments = from.split(PATH_NUMBER);
    this.starts = (from.match(PATH_NUMBER) ?? []).map((value: string): number => Number(value));
    this.deltas = (to.match(PATH_NUMBER) ?? []).map((value: string, index: number): number => Number(value) - this.starts[index]);
  }

  at(progress: number): string {
    if (progress <= 0) return this.from;
    if (progress >= 1) return this.to;
    let path = this.segments[0];
    for (let index = 0; index < this.starts.length; index++) {
      path += (this.starts[index] + progress * this.deltas[index]).toFixed(2) + this.segments[index + 1];
    }
    return path;
  }
}

const LIBRARY_BOOKMARK = new PathMorph(
  'M 634.454 90.84 C 543.069 90.84 451.685 90.84 360.3 90.84 C 310.84 90.84 270.38 131.3 270.38 180.76 C 270.38 360.61 270.38 540.46 270.38 720.31 C 270.38 769.76 310.84 810.23 360.3 810.23 C 540.147 810.23 719.993 810.23 899.84 810.23 C 949.3 810.23 989.77 769.76 989.77 720.31 C 989.77 540.46 989.77 360.61 989.77 180.76 C 989.77 131.3 949.3 90.84 899.84 90.84 C 811.378 90.84 722.916 90.84 634.454 90.84 M 899.84 720.31 C 834.876 720.31 769.913 720.31 704.949 720.31 C 590.066 720.31 475.183 720.31 360.3 720.31 C 360.3 540.46 360.3 360.61 360.3 180.76 C 435.237 180.76 510.173 180.76 585.11 180.76 L 585.11 180.76 C 585.11 315.647 585.11 450.533 585.11 585.42 C 630.073 551.7 675.037 517.98 720 484.26 C 764.96 517.98 809.92 551.7 854.88 585.42 C 854.88 450.533 854.88 315.647 854.88 180.76 C 869.867 180.76 884.853 180.76 899.84 180.76 C 899.84 360.61 899.84 540.46 899.84 720.31',
  'M 900 90 C 720 90 540 90 360 90 C 310.5 90 270 130.5 270 180 C 270 360 270 540 270 720 C 270 769.5 310.5 810 360 810 C 540 810 720 810 900 810 C 949.5 810 990 769.5 990 720 C 990 540 990 360 990 180 C 990 130.5 949.5 90 900 90 C 900 90 900 90 900 90 M 900 540 C 862.5 517.5 825 495 787.5 472.5 C 750 495 712.5 517.5 675 540 C 675 540 675 540 675 540 C 675 471.351 675 402.701 675 334.052 L 675 180 C 675 180 675 180 675 180 C 713.708 180 752.416 180 791.124 180 C 827.416 180 863.708 180 900 180 C 900 233.194 900 286.387 900 339.581 C 900 406.387 900 473.194 900 540 C 900 540 900 540 900 540');

const UPDATES_MARK = new PathMorph(
  'M 23 12 L 20.56 9.22 L 20.9 5.54 L 17.29 4.72 L 15.4 1.54 L 12 3 L 8.6 1.54 L 6.71 4.72 L 3.1 5.53 L 3.44 9.21 L 1 12 L 3.44 14.78 L 3.1 18.47 L 6.71 19.29 L 8.6 22.47 L 12 21 L 15.4 22.46 L 17.29 19.28 L 20.9 18.46 L 20.56 14.78 L 23 12 Z M 9.42 19.93 L 7.99 17.52 L 5.25 16.9 L 5.51 14.1 L 3.66 12 L 5.51 9.88 L 5.25 7.1 L 7.99 6.49 L 9.42 4.08 L 12 5.18 L 14.58 4.07 L 16.01 6.48 L 18.75 7.1 L 18.49 9.89 L 20.34 12 L 18.49 14.11 L 18.49 14.11 L 18.75 16.9 L 16.01 17.52 L 14.58 19.93 L 12 18.82 L 9.42 19.93 M 11 15 L 13 15 L 13 15.5 L 13 16 L 13 17 L 11 17 L 11 15 M 11 7 L 13 7 L 13 13 L 11 13 L 11 7',
  'M 23 12 L 20.56 9.22 L 20.9 5.54 L 17.29 4.72 L 15.4 1.54 L 12 3 L 8.6 1.54 L 6.71 4.72 L 3.1 5.53 L 3.44 9.21 L 1 12 L 3.44 14.78 L 3.1 18.47 L 6.71 19.29 L 8.6 22.47 L 12 21 L 15.4 22.46 L 17.29 19.28 L 20.9 18.46 L 20.56 14.78 L 23 12 Z M 12 13 L 11.5 13 L 11 13 L 11 12 L 11 11 L 11 10 L 11 9 L 11 8 L 11 7 L 12 7 L 13 7 L 13 7.857 L 13 8.714 L 13 9.571 L 13 10.429 L 13 11.286 L 13 12.143 L 13 13 L 13 13 L 13 13 L 12.5 13 L 12 13 M 11 15 L 13 15 L 13 16.058 L 13 17 L 13 17 L 11 17 L 11 15 M 12 10 L 12 10 L 12 10 L 12 10 L 12 10');

const COMPASS = new PathMorph(
  'M 9.99 9.99 C 9.408 11.242 8.827 12.493 8.245 13.745 C 7.663 14.997 7.082 16.248 6.5 17.5 C 6.5 17.5 6.5 17.5 6.5 17.5 C 9.003 16.337 11.507 15.173 14.01 14.01 C 15.173 11.507 16.337 9.003 17.5 6.5 C 14.997 7.663 12.493 8.827 9.99 9.99 M 12 10.9 C 11.39 10.9 10.9 11.39 10.9 12 C 10.9 12.305 11.023 12.58 11.221 12.779 C 11.42 12.977 11.695 13.1 12 13.1 C 12.61 13.1 13.1 12.61 13.1 12 C 13.1 11.39 12.61 10.9 12 10.9 L 12 10.9 M 12 12 L 12 12 L 12 12 L 12 12 L 12 12 L 12 12 L 12 12 M 12 12 L 12 12 C 12 12 12 12 12 12 C 12 12 12 12 12 12 C 12 12 12 12 12 12 C 12 12 12 12 12 12',
  'M 12 2 C 6.48 2 2 6.48 2 12 C 2 17.141 5.886 21.38 10.878 21.938 C 11.247 21.979 11.621 22 12 22 C 17.52 22 22 17.52 22 12 C 22 6.48 17.52 2 12 2 C 12 2 12 2 12 2 M 12 10.9 C 11.695 10.9 11.42 11.023 11.221 11.221 C 11.023 11.42 10.9 11.695 10.9 12 C 10.9 12.61 11.39 13.1 12 13.1 C 12.61 13.1 13.1 12.61 13.1 12 C 13.1 11.39 12.61 10.9 12 10.9 L 12 10.9 M 14.19 14.19 L 6 18 L 6 18 L 9.81 9.81 L 18 6 L 14.19 14.19 L 14.19 14.19 M 12 12 L 12 12 C 12 12 12 12 12 12 C 12 12 12 12 12 12 C 12 12 12 12 12 12 C 12 12 12 12 12 12');

const LIBRARY_PAGES: string = 'M 180.45 270.69 C 180.45 270.69 90.53 270.69 90.53 270.69 C 90.53 270.69 90.53 900.15 90.53 900.15 C 90.53 949.61 131 990.08 180.45 990.08 C 180.45 990.08 809.92 990.08 809.92 990.08 C 809.92 990.08 809.92 900.15 809.92 900.15 C 809.92 900.15 180.45 900.15 180.45 900.15 C 180.45 900.15 180.45 270.69 180.45 270.69';

const HISTORY_ARROW: string = 'M 13 3 C 8.03 3 4 7.03 4 12 L 1 12 L 4.89 15.89 L 4.96 16.03 L 9 12 L 6 12 C 6 8.13 9.13 5 13 5 C 16.87 5 20 8.13 20 12 C 20 15.87 16.87 19 13 19 C 11.07 19 9.32 18.21 8.06 16.94 L 6.64 18.36 C 8.27 19.99 10.51 21 13 21 C 17.97 21 22 16.97 22 12 C 22 7.03 17.97 3 13 3 Z M 13 3 Z';

const HISTORY_HANDS: string = 'M 12 8 L 12 13 L 16.28 15.54 L 17 14.33 L 13.5 12.25 L 13.5 8 L 12 8 Z';

const COMPASS_DOT: string = 'M 12 10.9 C 12.61 10.9 13.1 11.39 13.1 12 C 13.1 12.61 12.61 13.1 12 13.1 C 11.39 13.1 10.9 12.61 10.9 12 C 10.9 11.39 11.39 10.9 12 10.9 Z';

const COMPASS_RING: string = 'M 12 0 C 8.819 0 5.765 1.265 3.515 3.515 C 1.265 5.765 0 8.819 0 12 C 0 15.181 1.265 18.235 3.515 20.485 C 5.765 22.735 8.819 24 12 24 C 15.181 24 18.235 22.735 20.485 20.485 C 22.735 18.235 24 15.181 24 12 C 24 8.819 22.735 5.765 20.485 3.515 C 18.235 1.265 15.181 0 12 0 Z M 12 21.6 C 9.455 21.6 7.012 20.588 5.212 18.788 C 3.412 16.988 2.4 14.545 2.4 12 C 2.4 9.455 3.412 7.012 5.212 5.212 C 7.012 3.412 9.455 2.4 12 2.4 C 14.545 2.4 16.988 3.412 18.788 5.212 C 20.588 7.012 21.6 9.455 21.6 12 C 21.6 14.545 20.588 16.988 18.788 18.788 C 16.988 20.588 14.545 21.6 12 21.6 Z';

const TAB_ICON_DURATIONS: number[] = [230, 210, 360, 250, 310];
const TAB_ICON_EASING = curves.cubicBezierCurve(0.4, 0, 0.2, 1);

function motionPulse(progress: number): number {
  const pulse = Math.sin(Math.PI * Math.max(0, Math.min(1, progress)));
  return pulse * pulse;
}

@Component
struct TabIconPath {
  @Prop path: string = '';
  @Prop viewport: string = '24px';
  @Prop rotation: number = 0;
  @Prop pivot: string = '50%';
  @Prop color: string = '#1D1B20';

  build() {
    Shape() {
      Path().commands(this.path).fill(this.color).strokeWidth(0)
    }.viewPort({ x: 0, y: 0, width: this.viewport, height: this.viewport })
      .width(24).height(24)
      .rotate({ z: 1, angle: this.rotation, centerX: this.pivot, centerY: '50%' })
  }
}

@Observed
export class HomeTabIconMotion {
  progress: number;
  private animator?: AnimatorResult;

  constructor(selected: boolean = false) {
    this.progress = selected ? 1 : 0;
  }

  stop(): void {
    const driver = this.animator;
    this.animator = undefined;
    driver?.cancel();
  }

  animate(context: UIContext, index: number, selected: boolean): void {
    if (index === 2 || index === 4) {
      if (!selected || this.animator) return;
      this.progress = 0;
    }
    this.stop();
    const target = selected ? 1 : 0;
    if (target === this.progress) return;
    const duration = Math.max(1, Math.round(TAB_ICON_DURATIONS[index] * Math.abs(target - this.progress)));
    const driver = context.createAnimator({
      duration, easing: 'linear', delay: 0, fill: 'forwards', direction: 'normal', iterations: 1,
      begin: this.progress, end: target
    });
    this.animator = driver;
    driver.onFrame = (value: number) => {
      if (this.animator === driver) this.progress = value;
    };
    driver.onFinish = () => {
      if (this.animator !== driver) return;
      this.progress = target;
      this.animator = undefined;
    };
    driver.play();
  }
}

@Component
export struct HomeTabIcon {
  @Prop index: number = 0;
  @Prop color: string = '#1D1B20';
  @ObjectLink motion: HomeTabIconMotion;

  private compassClip(): PathShape {
    const scale = this.getUIContext().vp2px(1);
    const mask = 'M 0 0 L 0 24 L 24 24 L 24 0 Z ' + COMPASS_DOT;
    return new PathShape({ commands: mask.replace(PATH_NUMBER, (number: string): string =>
      (Number(number) * scale).toFixed(2)) });
  }

  private compassDotScale(): number {
    const fraction = Math.max(0, Math.min(1, (this.motion.progress - 0.16) / 0.42));
    return 1 - (1 - fraction) * (1 - fraction);
  }

  private moreDotOffset(index: number): number {
    const time = this.motion.progress * TAB_ICON_DURATIONS[4] - index * 45;
    return -2.5 * motionPulse(time / 220);
  }

  build() {
    Stack() {
      if (this.index === 0) {
        TabIconPath({ path: LIBRARY_PAGES, viewport: '1080px', color: this.color })
        TabIconPath({ path: LIBRARY_BOOKMARK.at(TAB_ICON_EASING.interpolate(this.motion.progress)),
          viewport: '1080px', color: this.color })
      } else if (this.index === 1) {
        TabIconPath({ path: UPDATES_MARK.at(TAB_ICON_EASING.interpolate(this.motion.progress)), color: this.color })
      } else if (this.index === 2) {
        TabIconPath({ path: HISTORY_HANDS, color: this.color })
        TabIconPath({ path: HISTORY_ARROW, pivot: '54.17%', color: this.color,
          rotation: -360 * TAB_ICON_EASING.interpolate(this.motion.progress) })
      } else if (this.index === 3) {
        Stack() {
          Stack() { TabIconPath({ path: COMPASS_DOT, color: this.color }) }
            .width(24).height(24).scale({ x: this.compassDotScale(), y: this.compassDotScale() })
          Stack() {
            Stack() { TabIconPath({ path: COMPASS_RING, color: this.color }) }
              .width(24).height(24).scale({ x: 0.833, y: 0.833 })
            TabIconPath({ path: COMPASS.at(TAB_ICON_EASING.interpolate(this.motion.progress)), color: this.color })
          }.width(24).height(24).clipShape(this.compassClip())
        }.width(24).height(24).rotate({ z: 1, angle: 22 * motionPulse(this.motion.progress) })
      } else {
        ForEach([0, 1, 2], (index: number) => {
          Circle().width(4).height(4).fill(this.color)
            .translate({ x: 6 * (index - 1), y: this.moreDotOffset(index) })
        }, (index: number) => String(index))
      }
    }.width(24).height(24).accessibilityLevel('no-hide-descendants')
  }
}
