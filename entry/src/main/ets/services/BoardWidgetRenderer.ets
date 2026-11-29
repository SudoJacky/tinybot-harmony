import { common } from '@kit.AbilityKit';
import { BuilderNode, UIContext } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import { LifePanelCard } from '../views/LifePanelCard';
import { PanelRecord } from '../model/LifePanel';
import { WebUiSnapshot } from '../model/WebUi';
import { PanelValidationStorage } from './PanelValidationStorage';

export interface WidgetWebFrame { pixel: image.PixelMap; report: string; }
interface RenderRequest {
  panel: PanelRecord; width: number; height: number; probe: string; context: common.FormExtensionContext;
  shared: PanelValidationStorage; placement: PanelValidationStorage;
  done: (pixel: image.PixelMap, report?: string) => void; fail: (message: string) => void;
}

@Builder
function widgetWeb(request: RenderRequest) {
  Stack() {
    LifePanelCard({ panel: request.panel, interactive: false, onBoard: true, cardSize: 'L', showFooter: false,
      frameHeight: request.height, viewHeight: request.height, snapshotMode: true, widgetProbe: request.probe,
      widgetContext: request.context, storage: request.shared, viewStorage: request.placement,
      onSnapshot: request.done, onSnapshotError: request.fail })
  }.width(request.width).height(request.height)
}

// A windowless UIContext belongs to the process. Dispose each Web surface before serving the next widget.
export class BoardWidgetRenderer {
  private static queue: Promise<void> = Promise.resolve();
  static render(context: common.FormExtensionContext, panel: PanelRecord, placement: WebUiSnapshot | undefined,
    width: number, height: number, probe: string): Promise<WidgetWebFrame> {
    const task = BoardWidgetRenderer.queue.then(() => BoardWidgetRenderer.capture(context, panel, placement, width, height, probe));
    BoardWidgetRenderer.queue = task.then(() => {}, () => {});
    return task;
  }
  private static async capture(context: common.FormExtensionContext, panel: PanelRecord, placement: WebUiSnapshot | undefined,
    width: number, height: number, probe: string): Promise<WidgetWebFrame> {
    const ui = UIContext.createUIContextWithoutWindow(context);
    if (!ui) { throw new Error('Cannot create widget rendering context'); }
    let builder: BuilderNode<[RenderRequest]> | undefined;
    let timer = -1, finished = false;
    try {
      return await new Promise<WidgetWebFrame>((resolve, reject) => {
        const initial: WebUiSnapshot = { revision: 'initial', value: null };
        const fail = (message: string): void => { if (message && !finished) { finished = true; reject(new Error(message)); } };
        const request: RenderRequest = { context: context, panel: panel, width: width, height: height, probe: probe,
          shared: new PanelValidationStorage(panel.viewState || initial), placement: new PanelValidationStorage(placement || initial),
          done: (pixel: image.PixelMap, report?: string) => {
            if (finished) { pixel.release(); return; }
            finished = true; resolve({ pixel: pixel, report: report || '' });
          }, fail: fail };
        timer = setTimeout(() => fail('Desktop card rendering timed out'), 7500);
        builder = new BuilderNode<[RenderRequest]>(ui);
        builder.build(wrapBuilder(widgetWeb), request);
        const size: Size = { width: Math.round(ui.vp2px(width)), height: Math.round(ui.vp2px(height)) };
        const root = builder.getFrameNode();
        root?.measure({ minSize: size, maxSize: size, percentReference: size });
        root?.layout({ x: 0, y: 0 });
      });
    } finally {
      finished = true; clearTimeout(timer);
      try { builder?.dispose(); } finally { UIContext.destroyUIContextWithoutWindow(); }
    }
  }
}
