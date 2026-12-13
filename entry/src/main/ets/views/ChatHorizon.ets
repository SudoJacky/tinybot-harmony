import { AppearanceStyle } from '../common/AppearanceStyle';
import { Motion } from '../common/Theme';

class GliderPose {
  x: number;
  y: number;
  angle: number;
  size: number;
  opacity: number;

  constructor(x: number = 0, y: number = 0, angle: number = 0, size: number = 1, opacity: number = 1) {
    this.x = x;
    this.y = y;
    this.angle = angle;
    this.size = size;
    this.opacity = opacity;
  }
}

@Component
export struct ChatHorizon {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  playEntrance: boolean = true;
  onEntered: () => void = () => {};
  @State private pose: GliderPose = new GliderPose();
  private flying: boolean = false;

  aboutToAppear(): void {
    const strength = this.appearance.effectStrength;
    if (this.playEntrance && strength > 0) {
      this.pose = new GliderPose(-46 * strength, 16 * strength, -12 * strength, 0.94, 0);
    }
  }

  private arrive(): void {
    if (!this.playEntrance) { return; }
    this.onEntered();
    if (this.appearance.effectStrength === 0) { return; }
    this.getUIContext().animateTo({ duration: 540, curve: Motion.enter }, () => {
      this.pose = new GliderPose();
    });
  }

  private fly(): void {
    const strength = this.appearance.effectStrength;
    if (this.flying || strength === 0) { return; }
    this.flying = true;
    // Both sides of the wrap are invisible. Animate transforms on the render thread only.
    this.getUIContext().keyframeAnimateTo({ onFinish: () => { this.flying = false; } }, [
      { duration: 115, curve: Motion.standard, event: () => {
        this.pose = new GliderPose(-10 * strength, 4 * strength, 7 * strength, 0.96);
      } },
      { duration: 265, curve: Curve.EaseIn, event: () => {
        this.pose = new GliderPose(124 * strength, -35 * strength, -14 * strength, 0.72, 0);
      } },
      { duration: 1, event: () => {
        this.pose = new GliderPose(-124 * strength, 5 * strength, 12 * strength, 0.72, 0);
      } },
      { duration: 265, curve: Curve.EaseOut, event: () => {
        this.pose = new GliderPose(-13 * strength, 6 * strength, -6 * strength, 1.03);
      } },
      { duration: 310, curve: Motion.standard, event: () => { this.pose = new GliderPose(); } }
    ]);
  }

  build() {
    Stack() {
      Image($r('app.media.chat_horizon')).objectFit(ImageFit.Contain).width('100%').height('100%')
      Image($r('app.media.chat_glider')).objectFit(ImageFit.Contain).width('100%').height('100%')
        .rotate({ angle: this.pose.angle }).scale({ x: this.pose.size, y: this.pose.size })
        .translate({ x: this.pose.x, y: this.pose.y }).opacity(this.pose.opacity)
    }.id('welcome-glider').width('100%').height('100%').accessibilityLevel('no-hide-descendants')
      .hitTestBehavior(this.appearance.effectStrength > 0 ? HitTestMode.Transparent : HitTestMode.None)
      .onAppear(() => this.arrive()).onClick(() => this.fly())
  }
}
