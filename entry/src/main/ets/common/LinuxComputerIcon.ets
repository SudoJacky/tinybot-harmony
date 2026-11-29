import { AppearanceStyle } from './AppearanceStyle';

// Each cell is one design pixel. The case and glass keep their shape as the face changes.
const CASE: string[] = [
  '..........................kkkkk',
  '.................kkkkkkkkkhhhhhkk',
  '............kkkkkkhhhhhhhhhhhhhbkk',
  '.........kkkkhhhhhhhhhhhhhhbbbbbbkk',
  '.......kkkbbhhhhhhhbbbbbbbbbbbbbhbk',
  '.....kkkbbbhhhbbbbbbbbbbbbbbbbbbhbk',
  '...kkkbbbbbhhbbbbbbbbbbbbbbbbbbbhbk',
  '..kksbbbbbbbbbbbbbbbbbbbbbbbbbbbbhk',
  '.kksmbbbmmbbbbbbbbbbbbbbbbbbbbbbbhk',
  '.kssmbmmmmbbbbbbbbbbbbbbbbbbbbbbbhk',
  '.kssmmmmmmbbbbbbbbbbbbbbbbbbbbbbbhk',
  '.kssmmmmmmbbbbbbbbbbbbbbbbbbbbbbbhk',
  '.kssvvmmmmbbbbbbbbbbbbbbbbbbbbbbbbkk',
  '.kssmmvvmmbbbbbbbbbbbbbbbbbbbbbbbbbk',
  '.kssmmmmmmbbbbbbbbbbbbbbbbbbbbbbbbbk',
  '.kssvvmmmmbbbbbbbbbbbbbbbbbbbbbbbbbk',
  '.kssmmvvmmbbbbbbbbbbbbbbbbbbbbbbbbbk',
  '.kssmmmmmmbbbbbbbbbbbbbbbbbbbbbbbbbk',
  '.kssvvmmmmbbbbbbbbbbbbbbbbbbbbbbbbbk',
  '.kssmmvvmmbbbbbbbbbbbbbbbbbbbbbbbbbk',
  '.kssmmmmmmbbbbbbbbbbbbbbbbbbbbbmmmkk',
  '.kkssmmmmmbmbbbbbbbbbbbbmmmmmmmmmkk',
  '..kksssmmmsmmmbbbbmmmmmmmmmmmmkkkk',
  '...kkksssssbmmmmmmmmmmmkkkkkkkk',
  '.....kkkssssbmmmmkkkkkkkkkssskk',
  '.......kkkkkkkkkkkkkkssssskkkkkkkk',
  '........kkkkkkkkssskkkkkkkbbbbbbbmk',
  '........kkssskkkkkkkbbbbbttvttvttbmk',
  '.....zzzkkkkkkbbbbvttvttvvvvvvttvvbmk',
  '..zzzzzzkkkbbbvvttvvvvvvttvttvvvvttbmk',
  '.zzzzzzzzzkmbbbvvvttvttvvvvvvvvbbbmmmmk',
  '.zzzzzzzzzkkmbbbbvvvvvtttttbmmmmmmmkkkk',
  '.zzzzzzzzzzkkmmmmbbbbbbmmmmmmkkkkkkkz',
  '....zzzzzzzzkkkkkmmmmmmkkkkkkz',
  '.........zzzzzzzkkkkkkk'
];

const GLASS: string[] = [
  '..........................kkkkk',
  '..................kkkkkkkkggggkk',
  '.............kkkkkkgggggggaaaagk',
  '............kkgggggallaaaaaaaaak',
  '............kggalllllaaaaaaaaaak',
  '............kgalllaaaaaaaaaaaaak',
  '............kgaaaaaaaaaaaaaaaaak',
  '............kgaaaaaaaaaaaaaaaaakk',
  '............kgaaaaaaaaaaaaaaaaagk',
  '............kgaaaaaaaaaaaaaaaaagk',
  '............kkgaaaaaaaaaaaaaaaagk',
  '.............kgaaaaaaaaaaaaaaaagk',
  '.............kgaaaaaaaaaaaaaaaagk',
  '.............kgaaaaaaaaaaaaagggkk',
  '.............kgaaaaaaaaggggkkkkk',
  '.............kgaaagkkkkkkkkkk',
  '.............kkkkkkkkkk',
  '..............kkkk'
];

const COLORS: Record<string, string> = {
  'k': '#3E323D', 'h': '#FFF2D9', 'b': '#EEDABB', 'm': '#CFB89C', 's': '#AE9588',
  'v': '#756576', 't': '#B4DFBD', 'z': 'rgba(89,69,74,0.24)',
  'g': '#579886', 'a': '#9EE2B9', 'l': '#CCF4D4'
};
const INK: string = '#254B46';
const BLUSH: string = '#F3BB88';

@Component
export struct LinuxComputerIcon {
  @StorageProp('tinybot.appearance.style') @Watch('syncMotion') private appearance: AppearanceStyle = new AppearanceStyle();
  @StorageProp('tinybot.foreground') @Watch('syncMotion') private foreground: boolean = true;
  @Prop @Watch('syncMotion') status: string = '';
  iconSize: number = 64;
  private canvas: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(false));

  private ready: boolean = false;
  private visible: boolean = false;
  private phase: 'rest' | 'flash' | 'blink' = 'rest';
  private timer: number = -1;

  aboutToDisappear(): void {
    this.ready = false;
    this.syncMotion();
  }

  private syncMotion(): void {
    clearTimeout(this.timer);
    this.phase = 'rest';
    if (!this.ready) { return; }
    this.draw();
    if (this.visible && this.foreground && this.appearance.effectStrength > 0 && this.status === 'running') {
      this.timer = setTimeout(() => this.advance(), 900 + Math.random() * 700);
    }
  }

  // Only the three pose changes wake the canvas; it sleeps between blinks.
  private advance(): void {
    let delay: number;
    if (this.phase === 'rest') {
      this.phase = 'flash';
      delay = 100;
    } else if (this.phase === 'flash') {
      this.phase = 'blink';
      delay = 140;
    } else {
      this.phase = 'rest';
      delay = 3200 + Math.random() * 2700;
    }
    this.draw();
    this.timer = setTimeout(() => this.advance(), delay);
  }

  private layer(rows: string[], top: number): void {
    for (let y = 0; y < rows.length; y++) {
      const row = rows[y];
      let x = 0;
      while (x < row.length) {
        const color = row[x];
        let end = x + 1;
        while (end < row.length && row[end] === color) { end++; }
        if (color !== '.') {
          this.canvas.fillStyle = COLORS[color];
          this.canvas.fillRect(x, top + y, end - x, 1);
        }
        x = end;
      }
    }
  }

  private face(): void {
    const ctx = this.canvas;
    ctx.fillStyle = BLUSH;
    ctx.fillRect(16, 15, 2, 1);
    ctx.fillRect(29, 13, 2, 1);
    ctx.fillStyle = INK;
    if (this.status === 'running') {
      if (this.phase === 'blink') {
        ctx.fillRect(19, 13, 3, 1);
        ctx.fillRect(27, 12, 3, 1);
      } else {
        ctx.fillRect(20, 11, 2, 3);
        ctx.fillRect(28, 10, 2, 3);
      }
      ctx.fillRect(23, 15, 3, 1);
    } else if (this.status === 'failed') {
      ctx.fillRect(17, 10, 2, 1);
      ctx.fillRect(19, 12, 2, 2);
      ctx.fillRect(27, 10, 2, 3);
      ctx.fillRect(22, 15, 3, 1);
      ctx.fillRect(21, 16, 1, 1);
    } else if (this.status === 'complete') {
      ctx.fillRect(18, 12, 2, 2);
      ctx.fillRect(27, 10, 2, 2);
      ctx.fillRect(21, 15, 1, 1);
      ctx.fillRect(22, 16, 2, 1);
      ctx.fillRect(24, 15, 1, 1);
    } else {
      ctx.fillRect(17, 13, 3, 1);
      ctx.fillRect(27, 11, 3, 1);
      ctx.fillRect(22, 16, 2, 1);
    }
  }

  private light(): void {
    this.canvas.fillStyle = this.status === 'failed' ? '#B24E4A' : this.status === 'running' ? '#B86F2F' :
      this.status === 'complete' ? '#328062' : '#887B73';
    if (this.phase !== 'rest') {
      this.canvas.fillStyle = '#FFE5A0';
      this.canvas.fillRect(29, 20, 2, 1);
    }
    this.canvas.fillRect(29, 21, 2, 1);
  }

  private draw(): void {
    const ctx = this.canvas;
    if (!ctx.width || !ctx.height) { return; }
    ctx.clearRect(0, 0, ctx.width, ctx.height);
    // Align the sprite grid to physical pixels on both the compact row and the larger sheet.
    const density = this.getUIContext().vp2px(1);
    const available = Math.min(ctx.width / 40, ctx.height / 36) * density;
    const dot = (available >= 1 ? Math.floor(available) : available) / density;
    ctx.save();
    ctx.translate(Math.round((ctx.width - dot * 40) * density / 2) / density,
      Math.round((ctx.height - dot * 36) * density / 2) / density);
    ctx.scale(dot, dot);
    this.layer(CASE, 0);
    this.layer(GLASS, 4);
    this.face();
    this.light();
    ctx.restore();
  }

  build() {
    Canvas(this.canvas).width(this.iconSize).height(this.iconSize)
      .onReady(() => { this.ready = true; this.syncMotion(); })
      .onVisibleAreaChange([0], (visible: boolean) => { this.visible = visible; this.syncMotion(); })
      .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
  }
}
