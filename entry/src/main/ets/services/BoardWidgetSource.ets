import { formProvider } from '@kit.FormKit';
import { common } from '@kit.AbilityKit';
import { boardPath, BoardItem, LifeBoard, parseLifeBoard } from '../model/LifeBoard';
import { PanelRecord, parsePanelRecord, panelPath, validatePanelData, validatePanelViewState } from '../model/LifePanel';
import { ChoiceResult, choiceEdit, choiceTargets } from '../model/WidgetChoice';
import { BoardWidgetRenderer } from './BoardWidgetRenderer';
import { WebUiSnapshot } from '../model/WebUi';
import { boardWidgetWidth, desktopLines } from '../model/HomePanel';
import { resolvePanelInputs } from '../model/PanelContract';
import { WorkspaceStore } from '../model/WorkspaceStore';
import { ArkDataRecords, StoredRecord, selectedDatabaseName } from './ArkDataRecords';
import { BoardWidgetStore, WidgetContent, WidgetSelection, widgetTargets } from './BoardWidgetStore';
import { NativeWorkspaceFiles } from './NativeWorkspaceFiles';
import { NativePanelSourceReader } from './LifePanels';
import { Cancellation } from './Cancellation';
import { hostedPrivacy } from './HostedPrivacy';
import { t } from '../model/I18n';

export function widgetStamp(panel: PanelRecord, item: BoardItem): string {
  return JSON.stringify([panel.configRevision, panel.refreshedAt, panel.updatedAt, panel.inputs || {},
    panel.user, panel.viewState?.revision || '', item.viewState?.revision || '']);
}
export function supportsDesktopEditor(panel: PanelRecord): boolean {
  return !!panel.definition.view && !['agent', 'provider-balance'].includes(panel.definition.source?.type || '');
}
export function supportsInlineRefresh(panel: PanelRecord): boolean {
  return !!panel.definition.desktop && ['api', 'json-url'].includes(panel.definition.source?.type || '');
}
export function widgetContent(panel: PanelRecord, item: BoardItem, preview: boolean = false): WidgetContent {
  // Older preview images were rendered into a short thumbnail viewport. Recapture them once.
  const stamp = widgetStamp(panel, item) + (preview || !panel.definition.desktop ? '|full-frame-v1' : '');
  const localWeb = !!panel.definition.view && !panel.definition.source && (preview || !panel.definition.desktop);
  const inline = localWeb || (!preview && supportsInlineRefresh(panel));
  return { title: panel.definition.title, lines: !preview && panel.definition.desktop ? desktopLines(panel.definition.desktop, panel.data) : [],
    imageName: '', editor: supportsDesktopEditor(panel), inlineRefresh: inline, openToRefresh: !inline, stamp: stamp, updated: panel.refreshedAt,
    notice: panel.definition.source && !panel.refreshedAt ? t('尚未刷新') : '' };
}
class UnavailablePlacement extends Error {}
interface WidgetUpdate { manual: boolean; operation?: Promise<void>; }
interface WidgetPlacement { panel: PanelRecord; item: BoardItem; board: LifeBoard; panelRecord: StoredRecord; boardRecord: StoredRecord; }

export function requirePlacement(items: BoardItem[], selection: WidgetSelection): BoardItem {
  const item = items.find((i: BoardItem) => i.mountId === selection.mountId && i.workspaceId === selection.workspaceId && i.panelId === selection.panelId);
  if (!item) { throw new UnavailablePlacement(t('原卡片已移出看板，请重新选择')); }
  return item;
}

async function readPlacement(db: ArkDataRecords, selection: WidgetSelection): Promise<WidgetPlacement> {
  const boardText = await db.read('workspace:' + selection.boardWorkspace, boardPath(selection.boardId));
  const panelText = await db.read('workspace:' + selection.workspaceId, panelPath(selection.panelId));
  if (!boardText || !panelText) { throw new UnavailablePlacement(t('原卡片已移出看板，请重新选择')); }
  const board = parseLifeBoard(boardText, selection.boardId);
  if (board.archived) { throw new UnavailablePlacement(t('看板已归档，请重新选择')); }
  const panel = parsePanelRecord(panelText, selection.panelId);
  if (panel.archived) { throw new UnavailablePlacement(t('卡片已归档，请重新选择')); }
  return { panel: panel, item: requirePlacement(board.items, selection), board: board,
    panelRecord: { scope: 'workspace:' + selection.workspaceId, id: panelPath(selection.panelId), text: panelText },
    boardRecord: { scope: 'workspace:' + selection.boardWorkspace, id: boardPath(selection.boardId), text: boardText } };
}

export class BoardWidgetSource {
  private static choosing = new Set<string>();
  static async choose(context: common.FormExtensionContext, id: string, frame: string, button: string): Promise<void> {
    await BoardWidgetSource.paint(context, id, frame, button);
  }
  private static async paint(context: common.FormExtensionContext, id: string, frame: string, button?: string): Promise<void> {
    if (BoardWidgetSource.choosing.has(id)) { return; }
    const store = new BoardWidgetStore(context.getApplicationContext().filesDir);
    const instance = store.get(id), selection = instance.selection;
    if (!selection) { return; }
    const cached = store.cached(id, selection.token);
    const target = button ? widgetTargets(cached).find((item) => item.id === button) : undefined;
    if (!cached || cached.imageName !== frame || (button && (!instance.interactive || !target))) { return; }
    BoardWidgetSource.choosing.add(id);
    try {
      const db = await ArkDataRecords.open(context, selectedDatabaseName(context), !target);
      try {
        const source = await readPlacement(db, selection);
        if (!source.panel.definition.view || source.panel.definition.source) {
          // Upgrade a cached form that predates the distinction between a local redraw and an app refresh.
          cached.openToRefresh = true;
          await store.show(id, selection.token, cached); return;
        }
        const content = widgetContent(source.panel, source.item, true);
        if (target && cached.stamp && cached.stamp !== content.stamp) { throw new Error(t('卡片已更改，请重新刷新')); }
        const rendered = await BoardWidgetRenderer.render(context, source.panel, source.item.viewState,
          boardWidgetWidth(instance.size), instance.frameHeight, target?.id || '?', frame + content.stamp);
        let picture = '';
        try {
          if (!store.current(id, selection.token) || store.cached(id, selection.token)?.imageName !== frame) { return; }
          let edit: ChoiceResult | undefined;
          if (target) {
            edit = choiceEdit(rendered.report, target);
            if (!edit) {
              // Older launcher caches can still contain buttons that lead to forms or transient DOM interactions.
              await store.show(id, selection.token, cached, t('轻点桌面卡片即可打开半屏表单'));
              if (store.current(id, selection.token)) { formProvider.openFormEditAbility('ability://BoardEditAbility', id); }
              return;
            }
          }
          content.targets = edit ? edit.targets : choiceTargets(rendered.report);
          const latest = await readPlacement(db, selection);
          if (widgetStamp(latest.panel, latest.item) !== widgetStamp(source.panel, source.item)) {
            throw new Error(t('卡片已更改，请重新刷新'));
          }
          picture = await store.writeImage(id, selection.token, rendered.pixel);
          if (!store.current(id, selection.token) || store.cached(id, selection.token)?.imageName !== frame) { return; }
          if (edit) {
            const owner = edit.scope === 'placement' ? source.item : source.panel;
            if ((owner.viewState?.revision || 'initial') !== edit.revision) { throw new Error(t('卡片已更改，请重新刷新')); }
            const next: WebUiSnapshot = { value: edit.value, revision: picture };
            validatePanelViewState(next);
            owner.viewState = next;
            const record = edit.scope === 'placement' ? source.boardRecord : source.panelRecord;
            await db.commit([{ scope: record.scope, id: record.id, text: JSON.stringify(edit.scope === 'placement' ? source.board : source.panel) }],
              [source.boardRecord, source.panelRecord]);
            content.stamp = widgetContent(source.panel, source.item, true).stamp;
          }
          content.imageName = picture;
          await store.show(id, selection.token, content);
          picture = '';
          if (instance.interactive && content.targets.length && store.current(id, selection.token)) {
            BoardWidgetRenderer.prepare(context, source.panel, source.item.viewState, boardWidgetWidth(instance.size),
              instance.frameHeight, content.imageName + content.stamp);
          }
        } finally {
          await rendered.pixel.release();
          if (picture) { store.discardImage(id, picture); }
        }
      } finally { await db.close(); }
    } catch (error) {
      if (store.current(id, selection.token) && store.cached(id, selection.token)?.imageName === frame) {
        if (error instanceof UnavailablePlacement) {
          await store.show(id, selection.token, { title: '', lines: [], stamp: '', imageName: '', inlineRefresh: false,
            updated: 0, notice: error.message });
        } else { await store.show(id, selection.token, cached, (error as Error).message.slice(0, 100)); }
      }
      throw error as Error;
    } finally { BoardWidgetSource.choosing.delete(id); }
  }
  private static pending = new Map<string, WidgetUpdate>();
  static update(context: common.FormExtensionContext, id: string, manual: boolean): Promise<void> {
    const existing = BoardWidgetSource.pending.get(id);
    if (existing) { existing.manual = existing.manual || manual; return existing.operation!; }
    const update: WidgetUpdate = { manual: manual };
    update.operation = BoardWidgetSource.load(context, id, update).finally(() => { BoardWidgetSource.pending.delete(id); });
    BoardWidgetSource.pending.set(id, update); return update.operation;
  }
  private static async load(context: common.FormExtensionContext, id: string, update: WidgetUpdate): Promise<void> {
    const filesDir = context.getApplicationContext().filesDir;
    const store = new BoardWidgetStore(filesDir), selection = store.get(id).selection;
    if (!selection) { return; }
    const cached = store.cached(id, selection.token);
    // The launcher may rebuild its renderer during an upgrade even when no data refresh is due.
    if (!update.manual && cached) { await store.restore(id, selection.token, cached); }
    if (cached?.imageName && ((update.manual && !cached.openToRefresh) ||
      (!update.manual && cached.openToRefresh === undefined && store.get(id).interactive))) {
      await BoardWidgetSource.paint(context, id, cached.imageName); return;
    }
    if (selection.preview) { return; }
    let current: WidgetContent = cached || { title: '', lines: [], imageName: '', inlineRefresh: false, stamp: '', updated: 0 };
    try {
      // A bound widget always refers to records already migrated by the UI. Never migrate or edit the app database here.
      const db = await ArkDataRecords.open(context, selectedDatabaseName(context), true);
      try {
        const placement = await readPlacement(db, selection), panel = placement.panel, item = placement.item;
        if (cached && cached.editor === undefined) {
          cached.editor = supportsDesktopEditor(panel);
          await store.show(id, selection.token, cached);
        }
        if (!supportsInlineRefresh(panel)) { return; }
        if (!cached || cached.stamp !== widgetStamp(panel, item)) { current = widgetContent(panel, item); }
        const minutes = panel.definition.refreshMinutes;
        if (!update.manual && (!minutes || panel.paused || Date.now() < current.updated + minutes * 60000)) { return; }
        if (!hostedPrivacy.widgetNetworkAllowed()) { throw new Error(t('请打开 Tinybot 确认隐私授权')); }
        await store.show(id, selection.token, current, t('刷新中'));
        const root = new WorkspaceStore(filesDir).pathFor(selection.workspaceId);
        const source = new NativePanelSourceReader(new NativeWorkspaceFiles(root), root);
        // Finish before the system releases the form extension after the event.
        const signal = new Cancellation();
        const timer = setTimeout(() => signal.cancel(), 6500);
        let data: Object;
        try { data = await source.read(panel.definition, signal, panel.id, panel.data, resolvePanelInputs(panel.definition.inputs, panel.inputs || {})); }
        catch (error) { if (signal.cancelled) { throw new Error(t('桌面请求超时，请重试')); } throw error as Error; }
        finally { clearTimeout(timer); }
        validatePanelData(panel.definition, data, panel.user);
        const updated = await readPlacement(db, selection);
        if (widgetStamp(updated.panel, updated.item) !== current.stamp) {
          throw new Error(t('卡片已更改，请重新刷新'));
        }
        current.lines = desktopLines(panel.definition.desktop!, data); current.updated = Date.now(); current.notice = '';
        await store.show(id, selection.token, current);
      } finally { await db.close(); }
    } catch (error) {
      if (error instanceof UnavailablePlacement) {
        await store.show(id, selection.token, { title: '', lines: [], stamp: '', imageName: '', inlineRefresh: false, updated: 0, notice: error.message });
      } else {
        await store.show(id, selection.token, current, t('刷新失败：{0}', [(error as Error).message.slice(0, 120)]));
      }
      throw error as Error;
    }
  }
}
