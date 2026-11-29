import { image } from '@kit.ImageKit';
import { BoardWidgetSize, boardWidgetWidth } from '../model/HomePanel';
import { WebUiStorage } from '../model/WebUi';
import { ChoiceTarget, PreparedChoice, choiceEdit, choiceTargets } from '../model/WidgetChoice';
import { PanelRecord } from '../model/LifePanel';
import { t } from '../model/I18n';
import { LifePanelCard } from './LifePanelCard';

@Component
export struct BoardWidgetArtwork {
  @Prop panel: PanelRecord;
  @Prop formSize: BoardWidgetSize = '2*2';
  @Prop frameHeight: number = 172;
  storage?: WebUiStorage;
  viewStorage?: WebUiStorage;
  enableChoices: boolean = false;
  @State private probe: string = '';
  private base?: image.PixelMap;
  private targets: ChoiceTarget[] = [];
  private branches: PreparedChoice[] = [];
  private index: number = 0;
  onReady: (pixel: image.PixelMap, choices: PreparedChoice[]) => void = (pixel: image.PixelMap) => { pixel.release(); };
  onError: (reason: string) => void = () => {};
  private timer: number = -1;
  private timeout: number = -1;
  private mounted: boolean = false;
  private finished: boolean = false;
  private captureId: string = 'widget-artwork-' + this.getUniqueId();

  aboutToAppear(): void {
    this.mounted = true;
    if (this.enableChoices && this.panel.definition.view && !this.panel.definition.source) { this.probe = '?'; }
    this.watchCapture();
  }
  private watchCapture(): void {
    clearTimeout(this.timeout);
    this.timeout = setTimeout(() => this.failed(t('生成桌面预览超时')), 12000);
  }
  aboutToDisappear(): void { this.mounted = false; this.base?.release(); this.base = undefined; clearTimeout(this.timer); clearTimeout(this.timeout); }
  private ready(pixel: image.PixelMap): void {
    if (!this.mounted || this.finished) { pixel.release(); return; }
    this.finished = true; clearTimeout(this.timeout); this.onReady(pixel, this.branches);
  }
  private async captured(probe: string, pixel: image.PixelMap, report?: string): Promise<void> {
    if (!this.mounted || this.finished || probe !== this.probe) { pixel.release(); return; }
    clearTimeout(this.timeout);
    if (!this.probe) { this.ready(pixel); return; }
    if (this.probe === '?') {
      this.base = pixel;
      this.targets = choiceTargets(report || '[]');
    } else {
      try {
        const edit = choiceEdit(report || '', this.targets[this.index]);
        if (edit) {
          const packer = image.createImagePacker();
          try {
            const jpeg = await packer.packToData(pixel, { format: 'image/jpeg', quality: 90 });
            this.branches.push({ target: this.targets[this.index], edit: edit, jpeg: jpeg });
          } finally { await packer.release(); }
        }
      } finally { pixel.release(); }
      this.index++;
    }
    if (!this.mounted) { return; }
    this.nextChoice();
  }
  private nextChoice(): void {
    if (this.index < this.targets.length) { this.probe = this.targets[this.index].id; this.watchCapture(); return; }
    const base = this.base!;
    this.base = undefined; this.ready(base);
  }
  private failed(message: string): void {
    if (!message || !this.mounted || this.finished) { return; }
    if (this.base && this.probe !== '?' && this.index < this.targets.length) {
      console.warn('Desktop choice unavailable: ' + message); this.index++; this.nextChoice(); return;
    }
    this.finished = true; clearTimeout(this.timeout); this.onError(message);
  }
  private captureNative(): void {
    if (this.panel.definition.view || this.finished) { return; }
    clearTimeout(this.timer);
    this.timer = setTimeout(() => {
      this.getUIContext().getComponentSnapshot().get(this.captureId, { waitUntilRenderFinished: true })
        .then((pixel: image.PixelMap) => this.ready(pixel)).catch((error: Error) => this.failed(error.message));
    }, 200);
  }
  build() {
    ForEach([this.probe], (probe: string) => {
    LifePanelCard({ panel: this.panel, interactive: false, onBoard: true, cardSize: 'L', showFooter: false,
      viewHeight: this.frameHeight, frameHeight: this.frameHeight, snapshotMode: true,
      storage: this.storage, viewStorage: this.viewStorage,
      widgetProbe: probe, onSnapshot: (pixel: image.PixelMap, report?: string) => {
        this.captured(probe, pixel, report).catch((error: Error) => { if (this.probe === probe) { this.failed(error.message); } });
      }, onSnapshotError: (reason: string) => { if (this.probe === probe) { this.failed(reason); } } })
      .width(boardWidgetWidth(this.formSize)).height(this.frameHeight).clip(true).id(this.captureId)
      .onAreaChange(() => this.captureNative())
    }, (probe: string) => probe)
  }
}
