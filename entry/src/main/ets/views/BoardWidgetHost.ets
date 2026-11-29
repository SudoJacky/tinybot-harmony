import { image } from '@kit.ImageKit';
import { BoardWidgetSize } from '../model/HomePanel';
import { ChoiceTarget } from '../model/WidgetChoice';
import { BoardItem } from '../model/LifeBoard';
import { PanelRecord } from '../model/LifePanel';
import { t } from '../model/I18n';
import { WidgetInstance, WidgetContent, WidgetSelection, BoardWidgetStore } from '../services/BoardWidgetStore';
import { requirePlacement, widgetContent } from '../services/BoardWidgetSource';
import { PanelChanges } from '../services/PanelChanges';
import { LifeBoards } from '../services/LifeBoards';
import { LifePanels } from '../services/LifePanels';
import { BoardWidgetArtwork } from './BoardWidgetArtwork';

interface WidgetRender { key: number; panel: PanelRecord; selection: WidgetSelection; size: BoardWidgetSize; frameHeight: number; interactive: boolean; }
@Component
export struct BoardWidgetHost {
  @StorageProp('tinybot.foreground') @Watch('changed') private foreground: boolean = false;
  @State private renders: WidgetRender[] = [];
  private availableTargets: ChoiceTarget[] = [];
  private sequence: number = 0;
  private mounted: boolean = false;
  private scanning: boolean = false;
  private dirty: boolean = false;
  private unsubscribe?: () => void;
  private settle?: (pixel?: image.PixelMap, error?: Error) => void;
  private filesDir(): string { return this.getUIContext().getHostContext()!.getApplicationContext().filesDir; }
  aboutToAppear(): void {
    this.mounted = true;
    this.unsubscribe = PanelChanges.subscribe(() => this.changed()); this.changed();
  }
  aboutToDisappear(): void { this.mounted = false; this.unsubscribe?.(); this.changed(); }
  private changed(): void {
    if (!this.mounted || !this.foreground) { this.settle?.(undefined, new Error('Widget preview paused')); return; }
    this.dirty = true;
    if (!this.scanning) { this.scan().catch((error: Error) => console.error('Board widget scan failed: ' + error.message)); }
  }
  private async scan(): Promise<void> {
    this.scanning = true;
    const dir = this.filesDir(), store = new BoardWidgetStore(dir);
    try {
      while (this.mounted && this.foreground && this.dirty) {
        this.dirty = false;
        for (const id of store.ids()) {
          if (!this.mounted || !this.foreground) { break; }
          const instance = store.get(id), selection = instance.selection;
          if (!selection) { continue; }
          try { await this.sync(store, instance, selection); }
          catch (error) {
            if (!this.foreground || !this.mounted || !store.current(id, selection.token)) { continue; }
            console.error('Board widget preview failed: ' + (error as Error).message);
            const empty: WidgetContent = { title: '', lines: [], imageName: '', stamp: '', inlineRefresh: false, updated: 0,
              notice: (error as Error).message.slice(0, 120) };
            await store.show(id, selection.token, empty);
          }
        }
      }
    } finally { this.scanning = false; }
  }
  private async sync(store: BoardWidgetStore, instance: WidgetInstance, selection: WidgetSelection): Promise<void> {
    const board = await new LifeBoards(this.filesDir()).get(selection.boardWorkspace, selection.boardId);
    const item: BoardItem = requirePlacement(board.items, selection);
    const panel = await new LifePanels(this.filesDir()).repository(selection.workspaceId).get(selection.panelId);
    if (board.archived || panel.archived) { throw new Error(t('卡片已归档，请重新选择')); }
    const content = widgetContent(panel, item, selection.preview), id = instance.id, cached = store.cached(id, selection.token);
    if (cached?.stamp === content.stamp) { return; }
    if (selection.preview || !panel.definition.desktop) {
      const job: WidgetRender = { key: ++this.sequence, panel: panel, selection: selection, size: instance.size, frameHeight: instance.frameHeight, interactive: !!instance.interactive };
      const pixel = await this.render(job);
      try {
        if (!this.foreground || !store.current(id, selection.token) || store.cached(id, selection.token)?.imageName !== cached?.imageName) { return; }
        content.targets = this.availableTargets;
        content.imageName = await store.writeImage(id, selection.token, pixel);
      } finally { await pixel.release(); }
    }
    await store.show(id, selection.token, content);
  }
  private render(job: WidgetRender): Promise<image.PixelMap> {
    return new Promise<image.PixelMap>((resolve, reject) => {
      this.settle = (pixel?: image.PixelMap, error?: Error) => {
        this.settle = undefined; this.renders = [];
        if (pixel) { resolve(pixel); } else { reject(error || new Error('Empty home widget preview')); }
      };
      this.availableTargets = []; this.renders = [job];
    });
  }
  private finish(key: number, pixel?: image.PixelMap, error?: Error): void {
    if (this.renders[0]?.key === key) { this.settle?.(pixel, error); } else { pixel?.release(); }
  }
  build() {
    Column() {
      ForEach(this.renders, (job: WidgetRender) => {
        BoardWidgetArtwork({ enableChoices: job.interactive, panel: job.panel, formSize: job.size, frameHeight: job.frameHeight,
          storage: new LifePanels(this.filesDir()).repository(job.selection.workspaceId).binding(job.panel.id, job.panel.configRevision),
          viewStorage: new LifeBoards(this.filesDir()).binding(job.selection.boardWorkspace, job.selection.boardId, job.selection.mountId),
          onReady: (pixel: image.PixelMap, choices: ChoiceTarget[]) => {
            if (this.renders[0]?.key === job.key) { this.availableTargets = choices; }
            this.finish(job.key, pixel);
          },
          onError: (message: string) => this.finish(job.key, undefined, new Error(message)) })
      }, (job: WidgetRender) => String(job.key))
    }.hitTestBehavior(HitTestMode.None).accessibilityLevel('no-hide-descendants')
  }
}
