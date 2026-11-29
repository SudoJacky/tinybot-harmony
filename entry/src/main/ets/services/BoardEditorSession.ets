import { common } from '@kit.AbilityKit';
import { BoardEditorFrame } from './WidgetSurface';
import { boardWidgetWidth } from '../model/HomePanel';
import { choiceTargets } from '../model/WidgetChoice';
import { BoardWidgetRenderer } from './BoardWidgetRenderer';
import { PanelRecord } from '../model/LifePanel';
import { WebUiStorage, WebUiSnapshot } from '../model/WebUi';
import { BoardItem } from '../model/LifeBoard';
import { WorkspaceStore } from '../model/WorkspaceStore';
import { t } from '../model/I18n';
import { ArkDataRecords, selectedDatabaseName } from './ArkDataRecords';
import { registerWorkspaceDatabase, workspaceDatabase } from './ArkDataWorkspace';
import { BoardWidgetStore, WidgetInstance, WidgetSelection } from './BoardWidgetStore';
import { requirePlacement, widgetContent, widgetStamp } from './BoardWidgetSource';
import { PanelRepository, LifePanels } from './LifePanels';
import { LifeBoards } from './LifeBoards';

export class BoardEditorSession {
  readonly store: BoardWidgetStore;
  readonly instance: WidgetInstance;
  readonly selection: WidgetSelection;
  readonly repository: PanelRepository;
  readonly boards: LifeBoards;
  readonly id: string;
  private sharedRevision?: string;
  private placementRevision?: string;
  constructor(context: common.Context, id: string) {
    this.id = id;
    const dir = context.getApplicationContext().filesDir;
    this.store = new BoardWidgetStore(dir);
    this.instance = this.store.get(id);
    if (!this.instance.selection) { throw new Error(t('请选择看板卡片')); }
    this.selection = this.instance.selection;
    // The system runs this editor in its own process. Open the selected, already populated workspace database.
    const root = new WorkspaceStore(dir).rootDir;
    if (!workspaceDatabase(root)) {
      let opening: Promise<ArkDataRecords> | undefined;
      registerWorkspaceDatabase(root, () => {
        if (!opening) {
          opening = this.openDatabase(context).catch((error: Error) => { opening = undefined; throw error; });
        }
        return opening;
      });
    }
    this.repository = new LifePanels(dir).repository(this.selection.workspaceId);
    this.boards = new LifeBoards(dir);
  }
  private async openDatabase(context: common.Context): Promise<ArkDataRecords> {
    const name = selectedDatabaseName(context);
    const existing = await ArkDataRecords.open(context, name, true);
    try {
      if (await existing.read('migration', 'version') !== '1') { throw new Error(t('请先在 Tinybot 中打开看板')); }
    } finally { await existing.close(); }
    return ArkDataRecords.open(context, name);
  }
  private async placement(): Promise<BoardItem> {
    const board = await this.boards.get(this.selection.boardWorkspace, this.selection.boardId);
    if (board.archived || !this.store.current(this.id, this.selection.token)) { throw new Error(t('桌面卡片绑定已更改')); }
    return requirePlacement(board.items, this.selection);
  }
  async panel(): Promise<PanelRecord> {
    await this.placement();
    const panel = await this.repository.get(this.selection.panelId);
    if (panel.archived) { throw new Error(t('卡片已归档，请重新选择')); }
    return panel;
  }
  storage(placement: boolean, revision: number, onSaved: () => void): WebUiStorage {
    const binding = placement ? this.boards.binding(this.selection.boardWorkspace, this.selection.boardId, this.selection.mountId) :
      this.repository.binding(this.selection.panelId, revision);
    return new EditorStorage(binding, async () => {
      if ((await this.panel()).configRevision !== revision) { throw new Error(t('卡片已更改，请重新打开')); }
    }, (snapshot: WebUiSnapshot) => {
      if (placement) { this.placementRevision = snapshot.revision; } else { this.sharedRevision = snapshot.revision; }
    }, onSaved);
  }
  async savedFrame(context: common.FormEditExtensionContext): Promise<BoardEditorFrame> {
    const panel = await this.panel(), item = await this.placement();
    const frame = await BoardWidgetRenderer.render(context, panel, item.viewState, boardWidgetWidth(this.instance.size),
      this.instance.frameHeight, panel.definition.source ? '' : '?', '');
    try { return { pixel: frame.pixel, targets: frame.report ? choiceTargets(frame.report) : [], stamp: widgetStamp(panel, item) }; }
    catch (error) { await frame.pixel.release(); throw error as Error; }
  }
  async publish(frame: BoardEditorFrame, displayed: PanelRecord, previewId: string): Promise<void> {
    const panel = await this.panel(), item = await this.placement();
    if ((frame.stamp && frame.stamp !== widgetStamp(panel, item)) ||
      panel.configRevision !== displayed.configRevision || panel.refreshedAt !== displayed.refreshedAt ||
      (this.sharedRevision && this.sharedRevision !== (panel.viewState?.revision || 'initial')) ||
      (this.placementRevision && this.placementRevision !== (item.viewState?.revision || 'initial'))) {
      throw new Error(t('卡片已更改，请重新打开'));
    }
    const token = this.selection.token, content = widgetContent(panel, item, this.selection.preview);
    const artwork = this.selection.preview || !panel.definition.desktop;
    if (artwork) {
      content.imageName = await this.store.writeImage(this.id, token, frame.pixel);
      if (!panel.definition.source) { content.targets = frame.targets; }
    }
    try {
      if (!this.store.current(this.id, token)) { throw new Error(t('桌面卡片绑定已更改')); }
      await this.store.show(this.id, token, content);
    } catch (error) {
      if (content.imageName) { this.store.discardImage(this.id, content.imageName); }
      throw error as Error;
    }
    await this.store.preview(this.id, previewId, content);
  }
}

class EditorStorage implements WebUiStorage {
  private binding: WebUiStorage;
  private validate: () => Promise<void>;
  private observe: (snapshot: WebUiSnapshot) => void;
  private onSaved: () => void;
  constructor(binding: WebUiStorage, validate: () => Promise<void>, observe: (snapshot: WebUiSnapshot) => void, onSaved: () => void) {
    this.binding = binding; this.validate = validate; this.observe = observe; this.onSaved = onSaved;
  }
  async load(): Promise<WebUiSnapshot> {
    await this.validate();
    const snapshot = await this.binding.load(); this.observe(snapshot); return snapshot;
  }
  async save(value: Object | null, revision: string): Promise<WebUiSnapshot> {
    await this.validate();
    const snapshot = await this.binding.save(value, revision); this.observe(snapshot); this.onSaved(); return snapshot;
  }
}
