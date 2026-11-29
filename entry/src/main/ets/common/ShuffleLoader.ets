import { AnimatorResult } from '@kit.ArkUI';
import { AppearanceStyle } from './AppearanceStyle';
import { t } from '../model/I18n';

// Three tiles take turns sliding into the empty corner of a 2 × 2 grid.
const cornersX: number[] = [0, 13, 13, 0];
const cornersY: number[] = [0, 0, 13, 13];

@Component
export struct ShuffleLoader {
  @Prop diameter: number = 23;
  @Prop label: string = t('正在加载交互内容…');
  @StorageProp('tinybot.appearance.style') @Watch('updateMotion') private style: AppearanceStyle = new AppearanceStyle();
  @StorageProp('tinybot.foreground') @Watch('updateMotion') private foreground: boolean = true;
  @State private phase: number = 0;
  private visible: boolean = false;
  private animator?: AnimatorResult;

  private updateMotion(): void {
    if (!this.visible || !this.foreground || this.style.effectStrength === 0) {
      this.animator?.cancel(); this.animator = undefined; this.phase = 0; return;
    }
    if (this.animator) { return; }
    const animator = this.getUIContext().createAnimator({ duration: 3600, easing: 'linear', delay: 0,
      fill: 'none', direction: 'normal', iterations: -1, begin: 0, end: 4 });
    animator.onFrame = (value: number): void => { if (this.animator === animator) { this.phase = value; } };
    this.animator = animator; animator.play();
  }
  aboutToDisappear(): void { this.visible = false; this.updateMotion(); }

  private progress(tile: number): number { return (this.phase + tile * 4 / 3) % 4; }
  private slide(tile: number): number {
    const progress = this.progress(tile) % 1;
    const t = Math.min(progress * 5, 1);
    return t * t * (3 - 2 * t);
  }
  private coordinate(tile: number, corners: number[]): number {
    const corner = Math.floor(this.progress(tile));
    return corners[corner] + (corners[(corner + 1) % 4] - corners[corner]) * this.slide(tile);
  }
  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      ForEach([0, 1, 2], (tile: number) => {
        Row().width(this.diameter * 10 / 23).height(this.diameter * 10 / 23).borderRadius(this.diameter * 3 / 23).backgroundColor(this.style.accent)
          .opacity(0.45 + 0.55 * (1 - Math.min((this.progress(tile) % 1) * 3, 1)))
          .translate({ x: this.coordinate(tile, cornersX) * this.diameter / 23, y: this.coordinate(tile, cornersY) * this.diameter / 23 })
      }, (tile: number) => tile.toString())
    }.width(this.diameter).height(this.diameter).accessibilityGroup(true).accessibilityText(this.label)
      .hitTestBehavior(HitTestMode.None)
      .onVisibleAreaChange([0], (visible: boolean) => { this.visible = visible; this.updateMotion(); })
  }
}
