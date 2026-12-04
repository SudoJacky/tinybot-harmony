import { AnimatorResult, LengthMetricsUnit } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { Radius } from '../common/Theme';
import { Diagnostics } from '../model/Diagnostics';
import { t } from '../model/I18n';
import { PairingMark, readPairingSwarm } from '../model/PairingSwarm';

const PAPER_SIZE: number = 248;
const CODE_SIZE: number = 216;
const CODE_ID: string = 'device-pairing-qr';
const FLIGHT_ORIGIN_Y: number = PAPER_SIZE - 10;
const FLIGHT_DURATION: number = 380;

interface PairingFlight {
  x: number;
  y: number;
  size: number;
  delay: number;
  startX: number;
  bendX: number;
  bendY: number;
}

function flight(mark: PairingMark): PairingFlight {
  const inset = (PAPER_SIZE - CODE_SIZE) / 2;
  const originX = PAPER_SIZE / 2;
  const x = inset + mark.x * CODE_SIZE;
  const y = inset + mark.y * CODE_SIZE;
  const drift = Math.sin(mark.x * 511 + mark.y * 293);
  const startX = originX + drift * 24;
  return {
    x, y, size: mark.size * CODE_SIZE,
    delay: Math.min(0.36, Math.hypot(x - originX, y - FLIGHT_ORIGIN_Y) / PAPER_SIZE * 0.36),
    startX, bendX: (startX + x) / 2 + drift * 43, bendY: y - 18 - Math.abs(drift) * 38
  };
}

@Component
export struct PairingCode {
  @StorageProp('tinybot.appearance.style') @Watch('motionChanged') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop @Watch('stopMotion') value: string = '';
  @State private animating: boolean = false;
  private canvas: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private animator?: AnimatorResult;
  private prepareTimer: number = -1;
  private mounted: boolean = false;

  aboutToAppear(): void {
    this.mounted = true;
    this.animating = this.appearance.effectStrength > 0;
  }

  aboutToDisappear(): void {
    this.mounted = false;
    this.stopMotion();
  }

  private motionChanged(): void {
    if (this.appearance.effectStrength === 0) { this.stopMotion(); }
  }

  private stopMotion(): void {
    clearTimeout(this.prepareTimer);
    this.prepareTimer = -1;
    const animator = this.animator;
    this.animator = undefined;
    animator?.cancel();
    this.animating = false;
  }

  private motionFailed(error: Error): void {
    if (!this.mounted || !this.animating) { return; }
    Diagnostics.log('warn', 'collaboration', 'pairing_motion_failed', undefined, error);
    this.stopMotion();
  }

  private async prepareMotion(): Promise<void> {
    if (!this.animating || this.prepareTimer >= 0 || this.animator) { return; }
    // The steady QR must remain available even if capturing a frame for the animation stalls.
    this.prepareTimer = setTimeout(() => this.motionFailed(new Error('Pairing QR motion preparation timed out')), 200);
    let pixel: image.PixelMap | undefined;
    try {
      const ui = this.getUIContext();
      pixel = await ui.getComponentSnapshot().get(CODE_ID, { waitUntilRenderFinished: true });
      if (!this.mounted || !this.animating) { return; }
      const size = pixel.getImageInfoSync().size;
      const sample = new OffscreenCanvasRenderingContext2D(size.width, size.height,
        new RenderingContextSettings(false), LengthMetricsUnit.PX);
      sample.fillStyle = '#FFFFFF';
      sample.fillRect(0, 0, size.width, size.height);
      sample.drawImage(pixel, 0, 0, size.width, size.height);
      const raster = sample.getImageData(0, 0, size.width, size.height);
      const grid = readPairingSwarm(raster.data, raster.width, raster.height);
      const dots = grid.dots.map(flight);
      const finders = grid.finders.map(flight);
      clearTimeout(this.prepareTimer);
      this.prepareTimer = -1;
      const animator = ui.createAnimator({ duration: FLIGHT_DURATION, easing: 'linear', begin: 0, end: 1,
        delay: 0, fill: 'none', direction: 'normal', iterations: 1 });
      this.animator = animator;
      animator.onFrame = (phase: number) => {
        if (this.animator === animator) { this.draw(dots, finders, phase); }
      };
      animator.onFinish = () => {
        if (this.animator === animator) { this.stopMotion(); }
      };
      animator.play();
    } catch (error) { this.motionFailed(error as Error); }
    finally {
      if (pixel) {
        await pixel.release().catch((error: Error) =>
          Diagnostics.log('warn', 'collaboration', 'pairing_snapshot_release_failed', undefined, error));
      }
    }
  }

  private draw(dots: PairingFlight[], finders: PairingFlight[], phase: number): void {
    const context = this.canvas;
    context.clearRect(0, 0, PAPER_SIZE, PAPER_SIZE);
    context.fillStyle = '#000000';
    context.beginPath();
    for (const dot of dots) { this.drawMark(dot, phase, false); }
    context.fill();
    for (const finder of finders) { this.drawMark(finder, phase, true); }
  }

  private drawMark(mark: PairingFlight, phase: number, finder: boolean): void {
    if (phase <= mark.delay) { return; }
    const progress = Math.min(1, (phase - mark.delay) / (1 - mark.delay));
    const travel = 1 - (1 - progress) ** 3;
    const remaining = 1 - travel;
    const x = remaining * remaining * mark.startX + 2 * remaining * travel * mark.bendX + travel * travel * mark.x;
    const y = remaining * remaining * FLIGHT_ORIGIN_Y + 2 * remaining * travel * mark.bendY + travel * travel * mark.y;
    const size = mark.size * (0.26 + travel * 0.74);
    const context = this.canvas;
    if (finder) {
      for (let layer = 0; layer < 3; layer++) {
        const side = size * (7 - 2 * layer) / 7;
        context.fillStyle = layer === 1 ? '#FFFFFF' : '#000000';
        context.beginPath();
        context.roundRect(x - side / 2, y - side / 2, side, side, side * remaining * 0.22);
        context.fill();
      }
    } else {
      context.roundRect(x - size / 2, y - size / 2, size, size, size * remaining / 2);
    }
  }

  build() {
    Stack() {
      QRCode(this.value).id(CODE_ID).width(CODE_SIZE).height(CODE_SIZE)
        .color(Color.Black).backgroundColor(Color.White).accessibilityText(t('设备配对二维码'))
      if (this.animating) {
        Canvas(this.canvas).width('100%').height('100%').backgroundColor(Color.White)
          .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
          .onReady(() => { this.prepareMotion(); })
      }
    }.width(PAPER_SIZE).height(PAPER_SIZE).backgroundColor(Color.White).borderRadius(Radius.xl).clip(true)
  }
}
