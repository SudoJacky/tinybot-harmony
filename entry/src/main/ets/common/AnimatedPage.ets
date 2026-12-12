import { FrameCallback } from '@kit.ArkUI';
import { Motion } from './Theme';
import { IS_PC } from './DeviceForm';
import { AppearanceStyle } from './AppearanceStyle';
import { fullscreenTransitionDuration } from './FullscreenTransition';

export class PageEnterFrame extends FrameCallback {
  private action: () => void;
  constructor(action: () => void) { super(); this.action = action; }
  onIdle(): void { this.action(); }
}

// Keep the outgoing page alive until its exit finishes. A new request invalidates old callbacks.
@Component
export struct AnimatedPage {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop fullScreen: boolean = false;
  @Prop @Watch('visibilityChanged') visible: boolean = false;
  @Prop @Watch('retentionChanged') retained: boolean = false;
  @Prop vertical: boolean = false;
  @BuilderParam content: () => void;
  onPresenceChanged: (present: boolean) => void = () => {};
  @State private renderContent: boolean = false;
  @State private present: boolean = false;
  @State private progress: number = 0;
  private generation: number = 0;
  aboutToAppear(): void {
    this.renderContent = this.retained;
    this.visibilityChanged();
  }
  aboutToDisappear(): void { this.generation++; }
  private retentionChanged(): void {
    if (!this.present) { this.renderContent = this.retained; }
  }
  private visibilityChanged(): void {
    const generation = ++this.generation;
    if (this.appearance.effectStrength <= 0) {
      // Snap both poses, but never publish presence into a rendering parent.
      const changed = this.present !== this.visible;
      this.renderContent = this.retained || this.visible;
      this.present = this.visible;
      this.progress = this.visible ? 1 : 0;
      if (changed) {
        this.getUIContext().postFrameCallback(new PageEnterFrame(() => {
          if (generation === this.generation) { this.onPresenceChanged(this.visible); }
        }));
      }
      return;
    }
    if (this.visible) {
      const entering = !this.present;
      this.renderContent = true; this.present = true;
      // A prop watcher can run during the parent's render. Publish presence only after
      // that frame, when a newly mounted page has also painted its initial pose.
      this.getUIContext().postFrameCallback(new PageEnterFrame(() => {
        if (generation !== this.generation || !this.visible) { return; }
        this.onPresenceChanged(true);
        if (entering) { this.animate(true, generation); }
      }));
      if (!entering) { this.animate(true, generation); }
    } else if (this.present) { this.animate(false, generation); }
    else { this.renderContent = this.retained; }
  }
  private animate(show: boolean, generation: number): void {
    const ui = this.getUIContext();
    const duration = this.fullScreen ? fullscreenTransitionDuration(ui) :
      IS_PC || this.appearance.effectStrength <= 0.35 ? Motion.desktop : show ? Motion.medium : Motion.fast;
    const curve = this.fullScreen ? Curve.EaseInOut : show ? Motion.enter : Motion.standard;
    ui.animateTo({ duration: duration, curve: curve, onFinish: () => {
        if (generation !== this.generation || this.visible) { return; }
        this.present = false; this.renderContent = this.retained;
        this.onPresenceChanged(false);
      } }, () => { this.progress = show ? 1 : 0; });
  }
  private pageOffset(): number {
    const travel = this.fullScreen ? 24 : IS_PC ? 5 : 12;
    return (1 - this.progress) * travel * this.appearance.effectStrength;
  }
  build() {
    Stack() {
      if (this.renderContent) { this.content() }
    }.width('100%').height('100%')
      .opacity(this.progress)
      .translate({ x: this.vertical ? 0 : this.pageOffset(), y: this.vertical ? this.pageOffset() : 0 })
      .zIndex(this.visible ? 1 : 0)
      .visibility(this.present ? Visibility.Visible : Visibility.Hidden)
      .enabled(this.visible).hitTestBehavior(this.visible ? HitTestMode.Default : HitTestMode.None)
      .accessibilityLevel(this.visible ? 'auto' : 'no-hide-descendants')
  }
}
