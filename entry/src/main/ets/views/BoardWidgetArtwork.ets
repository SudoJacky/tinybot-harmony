import { image } from '@kit.ImageKit';
import { WebUiStorage } from '../model/WebUi';
import { PanelRecord } from '../model/LifePanel';
import { t } from '../model/I18n';
import { LifePanelCard } from './LifePanelCard';

export const BOARD_WIDGET_HEIGHT: number = 172;
export function boardWidgetWidth(wide: boolean): number { return wide ? 368 : BOARD_WIDGET_HEIGHT; }

@Component
export struct BoardWidgetArtwork {
  @Prop panel: PanelRecord;
  @Prop wide: boolean = false;
  storage?: WebUiStorage;
  viewStorage?: WebUiStorage;
  onReady: (pixel: image.PixelMap) => void = (pixel: image.PixelMap) => { pixel.release(); };
  onError: (reason: string) => void = () => {};
  private timer: number = -1;
  private timeout: number = -1;
  private mounted: boolean = false;
  private finished: boolean = false;
  private captureId: string = 'widget-artwork-' + this.getUniqueId();

  aboutToAppear(): void {
    this.mounted = true;
    this.timeout = setTimeout(() => this.failed(t('生成桌面预览超时')), 28000);
  }
  aboutToDisappear(): void { this.mounted = false; clearTimeout(this.timer); clearTimeout(this.timeout); }
  private ready(pixel: image.PixelMap): void {
    if (!this.mounted || this.finished) { pixel.release(); return; }
    this.finished = true; clearTimeout(this.timeout); this.onReady(pixel);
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
      viewHeight: BOARD_WIDGET_HEIGHT, frameHeight: BOARD_WIDGET_HEIGHT, snapshotMode: true,
      storage: this.storage, viewStorage: this.viewStorage,
      onSnapshot: (pixel: image.PixelMap) => this.ready(pixel), onSnapshotError: (reason: string) => this.failed(reason) })
      .width(boardWidgetWidth(this.wide)).height(BOARD_WIDGET_HEIGHT).clip(true).id(this.captureId)
      .onAreaChange(() => this.captureNative())
  }
}
