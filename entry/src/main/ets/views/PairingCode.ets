import { AnimatorResult, LengthMetricsUnit } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { generateBarcode, scanCore } from '@kit.ScanKit';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { Radius } from '../common/Theme';
import { Diagnostics } from '../model/Diagnostics';
import { t } from '../model/I18n';
import { PairingMark, readPairingSwarm } from '../model/PairingSwarm';

const CODE_SIZE: number = 152;
// Keep at least four modules of white margin around the smaller grid.
const CODE_INSET: number = 20;
const PAPER_SIZE: number = CODE_SIZE + 2 * CODE_INSET;
const CODE_ID: string = 'device-pairing-qr';
const CODE_COLOR: string = '#18231E';
const RASTER_SIZE: number = 512;
const EMULATOR_BARCODE_UNSUPPORTED: number = 804;
const FLIGHT_ORIGIN_Y: number = PAPER_SIZE - 10;
const FLIGHT_DURATION: number = 480;

interface PairingFlight {
  x: number;
  y: number;
  size: number;
  delay: number;
  startX: number;
  bendX: number;
  bendY: number;
}

interface PairingDrawing {
  dots: PairingFlight[];
  finders: PairingFlight[];
}

function flight(mark: PairingMark): PairingFlight {
  const originX = PAPER_SIZE / 2;
  const x = CODE_INSET + mark.x * CODE_SIZE;
  const y = CODE_INSET + mark.y * CODE_SIZE;
  const drift = Math.sin(mark.x * 511 + mark.y * 293);
  const startX = originX + drift * 18;
  return {
    x, y, size: mark.size * CODE_SIZE,
    delay: Math.min(0.36, Math.hypot(x - originX, y - FLIGHT_ORIGIN_Y) / PAPER_SIZE * 0.36),
    startX, bendX: (startX + x) / 2 + drift * 32, bendY: y - 14 - Math.abs(drift) * 28
  };
}

@Component
export struct PairingCode {
  @StorageProp('tinybot.appearance.style') @Watch('motionChanged') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop @Watch('loadCode') value: string = '';
  @Prop @Watch('presentCode') presented: boolean = false;
  onFailure: (error: Error) => void = () => {};
  private canvas: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private animator?: AnimatorResult;
  private drawing?: PairingDrawing;
  private generation: number = 0;
  private canvasReady: boolean = false;

  aboutToDisappear(): void {
    this.canvasReady = false;
    this.generation++;
    this.cancelMotion();
  }

  private motionChanged(): void {
    if (this.appearance.effectStrength === 0) {
      this.cancelMotion();
      this.presentCode();
    }
  }

  private cancelMotion(): void {
    const animator = this.animator;
    this.animator = undefined;
    animator?.cancel();
  }

  @Builder
  systemCode(value: string) {
    QRCode(value).width(CODE_SIZE).height(CODE_SIZE).color(Color.Black).backgroundColor(Color.White)
  }

  private async generateCode(value: string): Promise<image.PixelMap> {
    try {
      return await generateBarcode.createBarcode(value, {
        scanType: scanCore.ScanType.QR_CODE, level: generateBarcode.ErrorCorrectionLevel.LEVEL_L,
        width: RASTER_SIZE, height: RASTER_SIZE, margin: 1
      });
    } catch (error) {
      if ((error as BusinessError).code !== EMULATOR_BARCODE_UNSUPPORTED) { throw error as Error; }
      return this.getUIContext().getComponentSnapshot().createFromBuilder(() => { this.systemCode(value); }, 0);
    }
  }

  private async loadCode(): Promise<void> {
    if (!this.canvasReady) { return; }
    const generation = ++this.generation;
    this.cancelMotion();
    this.drawing = undefined;
    this.canvas.clearRect(0, 0, PAPER_SIZE, PAPER_SIZE);
    let pixel: image.PixelMap | undefined;
    try {
      pixel = await this.generateCode(this.value);
      if (this.generation !== generation) { return; }
      const size = pixel.getImageInfoSync().size;
      const sample = new OffscreenCanvasRenderingContext2D(size.width, size.height,
        new RenderingContextSettings(false), LengthMetricsUnit.PX);
      sample.fillStyle = '#FFFFFF';
      sample.fillRect(0, 0, size.width, size.height);
      sample.drawImage(pixel, 0, 0, size.width, size.height);
      const raster = sample.getImageData(0, 0, size.width, size.height);
      const grid = readPairingSwarm(raster.data, raster.width, raster.height);
      this.drawing = { dots: grid.dots.map(flight), finders: grid.finders.map(flight) };
      this.presentCode();
    } catch (error) {
      if (this.generation === generation) { this.onFailure(error as Error); }
    } finally {
      if (pixel) {
        await pixel.release().catch((error: Error) =>
          Diagnostics.log('warn', 'collaboration', 'pairing_image_release_failed', undefined, error));
      }
    }
  }

  private presentCode(): void {
    const drawing = this.drawing;
    if (!this.canvasReady || !drawing || this.animator) { return; }
    if (this.appearance.effectStrength === 0) {
      this.draw(drawing.dots, drawing.finders, 1);
      return;
    }
    if (!this.presented) { return; }
    try {
      const animator = this.getUIContext().createAnimator({ duration: FLIGHT_DURATION, easing: 'linear', begin: 0, end: 1,
        delay: 0, fill: 'none', direction: 'normal', iterations: 1 });
      this.animator = animator;
      animator.onFrame = (phase: number) => {
        if (this.animator === animator) { this.draw(drawing.dots, drawing.finders, phase); }
      };
      animator.onFinish = () => {
        if (this.animator === animator) {
          this.animator = undefined;
          this.draw(drawing.dots, drawing.finders, 1);
        }
      };
      animator.play();
    } catch (error) {
      Diagnostics.log('warn', 'collaboration', 'pairing_motion_failed', undefined, error as Error);
      this.cancelMotion();
      this.draw(drawing.dots, drawing.finders, 1);
    }
  }

  private draw(dots: PairingFlight[], finders: PairingFlight[], phase: number): void {
    const context = this.canvas;
    context.clearRect(0, 0, PAPER_SIZE, PAPER_SIZE);
    context.fillStyle = CODE_COLOR;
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
        context.fillStyle = layer === 1 ? '#FFFFFF' : CODE_COLOR;
        context.beginPath();
        context.roundRect(x - side / 2, y - side / 2, side, side, side * 0.2);
        context.fill();
      }
    } else {
      context.roundRect(x - size / 2, y - size / 2, size, size, size * (0.24 + remaining * 0.26));
    }
  }

  build() {
    Canvas(this.canvas).id(CODE_ID).width(PAPER_SIZE).height(PAPER_SIZE)
      .backgroundColor(Color.White).borderRadius(Radius.md).clip(true).accessibilityText(t('设备配对二维码'))
      .onReady(() => { this.canvasReady = true; this.loadCode(); })
  }
}
