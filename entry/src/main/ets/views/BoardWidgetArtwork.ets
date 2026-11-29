import { image } from '@kit.ImageKit';
import { BoardWidgetSize, boardWidgetWidth } from '../model/HomePanel';
import { WebUiStorage } from '../model/WebUi';
import { ChoiceTarget, choiceTargets } from '../model/WidgetChoice';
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
  onReady: (pixel: image.PixelMap, choices: ChoiceTarget[]) => void = (pixel: image.PixelMap) => { pixel.release(); };
  onError: (reason: string) => void = () => {};
  private timer: number = -1;
  private timeout: number = -1;
  private mounted: boolean = false;
  private finished: boolean = false;
  private captureId: string = 'widget-artwork-' + this.getUniqueId();

  aboutToAppear(): void {
    this.mounted = true;
    this.watchCapture();
  }
  private watchCapture(): void {
    clearTimeout(this.timeout);
    this.timeout = setTimeout(() => this.failed(t('生成桌面预览超时')), 12000);
  }
  aboutToDisappear(): void { this.mounted = false; clearTimeout(this.timer); clearTimeout(this.timeout); }
  private ready(pixel: image.PixelMap, report?: string): void {
    if (!this.mounted || this.finished) { pixel.release(); return; }
    let targets: ChoiceTarget[] = [];
    try { if (report) { targets = choiceTargets(report); } }
    catch (error) { pixel.release(); this.failed((error as Error).message); return; }
    this.finished = true; clearTimeout(this.timeout); this.onReady(pixel, targets);
  }
  private failed(message: string): void {
    if (!message || !this.mounted || this.finished) { return; }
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
    LifePanelCard({ panel: this.panel, interactive: false, onBoard: true, cardSize: 'L', showFooter: false,
      viewHeight: this.frameHeight, frameHeight: this.frameHeight, snapshotMode: true, desktopArtwork: true,
      storage: this.storage, viewStorage: this.viewStorage,
      widgetProbe: this.panel.definition.view && !this.panel.definition.source ? '?' : '', onSnapshot: (pixel: image.PixelMap, report?: string) => {
        this.ready(pixel, report);
      }, onSnapshotError: (reason: string) => { this.failed(reason); } })
      .width(boardWidgetWidth(this.formSize)).height(this.frameHeight).clip(true).id(this.captureId)
      .onAreaChange(() => this.captureNative())
  }
}
