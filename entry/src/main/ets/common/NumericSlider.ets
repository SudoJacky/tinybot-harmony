const SLIDER_TICKS: number[] = Array.from<number>(new Array<number>(25).keys());
const LAST_TICK = SLIDER_TICKS.length - 1;

@Component
export struct NumericSlider {
  @Prop value: number = 0;
  @Prop min: number = 0;
  @Prop max: number = 100;
  @Prop step: number = 1;
  @Prop interactive: boolean = true;
  @Prop compId: string = '';
  @Prop label: string = '';
  @Prop tip: string | undefined = undefined;
  @Prop accent: ResourceColor = $r('app.color.accent');
  onChange: (value: number, mode: SliderChangeMode) => void = () => {};
  @State private wake: number = 0;
  private previous: number = 0;
  private lastMove: number = 0;
  private settleTimer: number = -1;

  aboutToDisappear(): void {
    clearTimeout(this.settleTimer);
  }

  private progress(value: number): number {
    return this.max > this.min ? Math.max(0, Math.min(1, (value - this.min) / (this.max - this.min))) : 0;
  }

  private tickScale(index: number): number {
    const distance = index - this.progress(this.value) * LAST_TICK;
    const strength = Math.abs(this.wake);
    const reach = (distance * this.wake < 0 ? 1.5 : 0.8) * (2 + 5 * strength);
    const lift = strength * Math.max(0, 1 - Math.abs(distance) / reach) ** 2;
    return 0.3 + 0.7 * lift;
  }

  private move(value: number, mode: SliderChangeMode): void {
    const now = Date.now();
    const progress = this.progress(value);
    clearTimeout(this.settleTimer);
    if (mode === SliderChangeMode.Moving) {
      const velocity = (progress - this.previous) * 260 / Math.max(12, now - this.lastMove);
      this.wake = Math.max(-1, Math.min(1, velocity));
      this.settleTimer = setTimeout(() => { this.wake = 0; }, 90);
    } else {
      this.wake = 0;
    }
    this.previous = progress;
    this.lastMove = now;
    this.onChange(value, mode);
  }

  build() {
    Stack() {
      Row({ space: 3 }) {
        ForEach(SLIDER_TICKS, (index: number) => {
          Row()
            .layoutWeight(1).height(26).borderRadius(3)
            .backgroundColor(index <= Math.round(this.progress(this.value) * LAST_TICK) ?
              this.accent : $r('app.color.numeric_slider_tick'))
            .scale({ x: 1, y: this.tickScale(index) })
            .animation({ duration: this.wake === 0 ? 150 : 45, curve: Curve.EaseOut })
        }, (index: number) => String(index))
      }.width('100%').height(30).padding({ left: 5, right: 5 }).borderRadius(8)
        .backgroundColor($r('app.color.numeric_slider_surface')).opacity(this.interactive ? 1 : 0.55)
        .hitTestBehavior(HitTestMode.None).accessibilityLevel('no-hide-descendants')
      Slider({ value: this.value, min: this.min, max: this.max, step: this.step, style: SliderStyle.OutSet })
        .id(this.compId).width('100%').height(44).enabled(this.interactive)
        .trackColor(Color.Transparent).selectedColor(Color.Transparent)
        .blockColor(this.accent).blockSize({ width: 10, height: 10 })
        .blockBorderColor($r('app.color.surface')).blockBorderWidth(1)
        .showTips(this.tip !== undefined, this.tip).accessibilityText(this.label)
        .onChange((value: number, mode: SliderChangeMode) => this.move(value, mode))
    }.width('100%').height(44)
  }
}
