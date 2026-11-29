import { Diagnostics } from '../model/Diagnostics';
import { common } from '@kit.AbilityKit';
import { BuilderNode, UIContext } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import { LifePanelCard } from '../views/LifePanelCard';
import { PanelRecord } from '../model/LifePanel';
import { WebUiSnapshot } from '../model/WebUi';
import { PanelValidationStorage } from './PanelValidationStorage';
import { WIDGET_PAINT_STRIP } from './WidgetSurface';

export interface WidgetWebFrame { pixel: image.PixelMap; report: string; }
interface RenderRequest {
  panel: PanelRecord; width: number; height: number; probe: string; context: common.ExtensionContext;
  activation?: Promise<string>;
  shared: PanelValidationStorage; placement: PanelValidationStorage;
  done: (pixel: image.PixelMap, report?: string) => void; fail: (message: string) => void;
}

@Builder
function widgetWeb(request: RenderRequest) {
  Stack() {
    LifePanelCard({ panel: request.panel, interactive: false, onBoard: true, cardSize: 'L', showFooter: false,
      frameHeight: request.height, viewHeight: request.height, snapshotMode: true, desktopArtwork: true, widgetProbe: request.probe,
      widgetContext: request.context, widgetActivation: request.activation, storage: request.shared, viewStorage: request.placement,
      onSnapshot: request.done, onSnapshotError: request.fail })
  }.width(request.width).height(request.height)
}

// A windowless UIContext belongs to the process. Dispose each Web surface before serving the next widget.
export class BoardWidgetRenderer {
  private static queue: Promise<void> = Promise.resolve();
  private static prepared?: PreparedWidget;

  // Keep one empty host briefly for a follow-up action. No card script runs until the next verified tap or refresh.
  static prepare(context: common.ExtensionContext, panel: PanelRecord, placement: WebUiSnapshot | undefined,
    width: number, height: number, key: string): void {
    BoardWidgetRenderer.discardPrepared();
    let activate: (probe: string) => void = () => {};
    const activation = new Promise<string>((resolve) => { activate = resolve; });
    const job = BoardWidgetRenderer.enqueue(context, panel, placement, width, height, '', activation);
    const slot: PreparedWidget = { key: key, job: job, activate: activate,
      timer: setTimeout(() => BoardWidgetRenderer.discardPrepared(), 12000) };
    BoardWidgetRenderer.prepared = slot;
    job.catch((error: Error) => {
      if (BoardWidgetRenderer.prepared === slot) {
        BoardWidgetRenderer.discardPrepared();
        Diagnostics.log('warn', 'widget', 'prepare_failed', {}, error);
      }
    });
  }

  private static discardPrepared(): void {
    const slot = BoardWidgetRenderer.prepared;
    if (!slot) { return; }
    BoardWidgetRenderer.prepared = undefined;
    clearTimeout(slot.timer);
    slot.activate('');
  }

  static render(context: common.ExtensionContext, panel: PanelRecord, placement: WebUiSnapshot | undefined,
    width: number, height: number, probe: string, key: string): Promise<WidgetWebFrame> {
    const slot = BoardWidgetRenderer.prepared;
    if (slot && slot.key === key) {
      BoardWidgetRenderer.prepared = undefined;
      clearTimeout(slot.timer);
      slot.activate(probe);
      return slot.job;
    }
    BoardWidgetRenderer.discardPrepared();
    return BoardWidgetRenderer.enqueue(context, panel, placement, width, height, probe);
  }

  private static enqueue(context: common.ExtensionContext, panel: PanelRecord, placement: WebUiSnapshot | undefined,
    width: number, height: number, probe: string, activation?: Promise<string>): Promise<WidgetWebFrame> {
    const task = BoardWidgetRenderer.queue.then(() => BoardWidgetRenderer.capture(context, panel, placement, width, height, probe, activation));
    BoardWidgetRenderer.queue = task.then(() => {}, () => {});
    return task;
  }
  private static async capture(context: common.ExtensionContext, panel: PanelRecord, placement: WebUiSnapshot | undefined,
    width: number, height: number, probe: string, activation?: Promise<string>): Promise<WidgetWebFrame> {
    const ui = UIContext.createUIContextWithoutWindow(context);
    if (!ui) { throw new Error('Cannot create widget rendering context'); }
    let builder: BuilderNode<[RenderRequest]> | undefined;
    let timer = -1, finished = false;
    try {
      return await new Promise<WidgetWebFrame>((resolve, reject) => {
        const initial: WebUiSnapshot = { revision: 'initial', value: null };
        const fail = (message: string): void => { if (message && !finished) { finished = true; reject(new Error(message)); } };
        const surfaceHeight = height + WIDGET_PAINT_STRIP;
        const request: RenderRequest = { context: context, panel: panel, width: width, height: surfaceHeight, probe: probe, activation: activation,
          shared: new PanelValidationStorage(panel.viewState || initial), placement: new PanelValidationStorage(placement || initial),
          done: (pixel: image.PixelMap, report?: string) => {
            if (finished) { pixel.release(); return; }
            finished = true; resolve({ pixel: pixel, report: report || '' });
          }, fail: fail };
        const startTimer = (): void => { timer = setTimeout(() => fail('Desktop card rendering timed out'), 7500); };
        if (activation) {
          activation.then((button) => {
            if (finished) { return; }
            if (button) { startTimer(); } else { fail('Unused widget host'); }
          });
        } else { startTimer(); }
        builder = new BuilderNode<[RenderRequest]>(ui);
        builder.build(wrapBuilder(widgetWeb), request);
        const size: Size = { width: Math.round(ui.vp2px(width)), height: Math.round(ui.vp2px(surfaceHeight)) };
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

interface PreparedWidget {
  key: string; job: Promise<WidgetWebFrame>; activate: (probe: string) => void; timer: number;
}
