import { Diagnostics } from '../model/Diagnostics';
import { common } from '@kit.AbilityKit';
import { ComponentContent, LevelOrder } from '@kit.ArkUI';
import { Motion, Radius } from '../common/Theme';
import { ShuffleLoader } from '../common/ShuffleLoader';
import { BoardEditorFrame } from '../services/WidgetSurface';
import { t } from '../model/I18n';
import { boardWidgetWidth } from '../model/HomePanel';
import { PanelRecord } from '../model/LifePanel';
import { PanelInputs } from '../model/PanelContract';
import { WebUiStorage } from '../model/WebUi';
import { Cancellation } from '../services/Cancellation';
import { hostedPrivacy } from '../services/HostedPrivacy';
import { BoardEditorSession } from '../services/BoardEditorSession';
import { BoardWidgetStore, formIdValid } from '../services/BoardWidgetStore';
import { supportsDesktopEditor } from '../services/BoardWidgetSource';
import { MailBody, MailReadRequest } from '../model/Mail';
import { LifePanelCard } from '../views/LifePanelCard';

interface EditorCornerMask {
  path: string;
}

@Builder
function editorCorner(angle: number, path: string) {
  Path().commands(path).width(Radius.lg).height(Radius.lg)
    .fill($r('sys.color.ohos_id_color_panel_bg')).strokeWidth(0).rotate({ angle: angle })
}

@Builder
function editorCorners(mask: EditorCornerMask) {
  Column() {
    Row() {
      editorCorner(0, mask.path)
      Blank()
      editorCorner(90, mask.path)
    }.width('100%')
    Blank()
    Row() {
      editorCorner(270, mask.path)
      Blank()
      editorCorner(180, mask.path)
    }.width('100%')
  }.width('100%').height('100%').hitTestBehavior(HitTestMode.None).accessibilityLevel('no-hide-descendants')
}

@Entry
@Component
struct BoardEditor {
  private widgetId: string = '';
  private editContext?: common.FormEditExtensionContext;
  private previewId: string = '';
  @State private panel?: PanelRecord = undefined;
  @State private problem: string = '';
  @State private running: boolean = false;
  @State private syncError: string = '';
  private pending: '' | 'draft' | 'saved' = '';
  private failedKind: 'draft' | 'saved' = 'draft';
  private publishing: boolean = false;
  @State private appAction: string = '';
  @State private availableHeight: number = 280;
  private session?: BoardEditorSession;
  private shared?: WebUiStorage;
  private placement?: WebUiStorage;
  private capture?: (aspect: number) => Promise<BoardEditorFrame>;
  private cancellation: Cancellation = new Cancellation();
  private mounted: boolean = false;
  private cornerMask?: ComponentContent<EditorCornerMask>;

  aboutToAppear(): void {
    this.mounted = true;
    const storage = this.getUIContext().getSharedLocalStorage();
    this.editContext = storage?.get<common.FormEditExtensionContext>('editorContext');
    this.widgetId = storage?.get<string>('editorFormId') || '';
    this.previewId = storage?.get<string>('editorPreviewId') || '';
    this.load().catch((error: Error) => { this.problem = error.message; });
  }
  private mountCornerMask(): void {
    if (this.cornerMask) { return; }
    const ui = this.getUIContext();
    // ArkWeb mounts picker dialogs beside the page, above its rounded Stack.
    // Keep the exterior of the same radius in the sheet color above the dialog's dim layer.
    const r = ui.vp2px(Radius.lg);
    const mask: EditorCornerMask = { path: `M0 0H${r}A${r} ${r} 0 0 0 0 ${r}Z` };
    this.cornerMask = new ComponentContent(ui, wrapBuilder(editorCorners), mask);
    ui.getOverlayManager().addComponentContentWithOrder(this.cornerMask, LevelOrder.clamp(1));
  }
  aboutToDisappear(): void {
    if (this.cornerMask) {
      this.getUIContext().getOverlayManager().removeComponentContent(this.cornerMask);
      this.cornerMask.dispose();
      this.cornerMask = undefined;
    }
    this.mounted = false; this.cancellation.cancel();
  }
  private async load(): Promise<void> {
    if (!this.editContext) { throw new Error(t('卡片页面已关闭')); }
    if (!formIdValid(this.widgetId)) { throw new Error(t('未找到这张桌面卡片')); }
    if (!new BoardWidgetStore(this.editContext.getApplicationContext().filesDir).get(this.widgetId).selection) {
      this.appAction = 'choose'; return;
    }
    const session = new BoardEditorSession(this.editContext, this.widgetId);
    const panel = await session.panel();
    if (!this.mounted) { return; }
    if (panel.definition.view && !supportsDesktopEditor(panel)) {
      this.problem = t('此卡片的数据源需要在 Tinybot 中运行');
      this.appAction = 'open'; return;
    }
    if (!panel.definition.view) { this.appAction = 'open'; return; }
    this.session = session;
    this.shared = session.storage(false, panel.configRevision, () => this.changed('saved'));
    this.placement = session.storage(true, panel.configRevision, () => this.changed('saved'));
    this.panel = panel;
    const cached = session.store.cached(session.id, session.selection.token);
    if (cached) { await session.store.preview(session.id, this.previewId, cached); }
  }
  private async run(inputs?: PanelInputs): Promise<void> {
    if (!this.session || this.running) { throw new Error(t('请稍后重试')); }
    const session = this.session;
    this.running = true;
    try {
      const current = await session.panel();
      if (current.configRevision !== this.panel?.configRevision) { throw new Error(t('卡片已更改，请重新打开')); }
      if (current.definition.source?.type !== 'workspace-json' && !hostedPrivacy.widgetNetworkAllowed()) {
        throw new Error(t('请打开 Tinybot 确认隐私授权'));
      }
      const panel = await session.repository.refresh(current.id, this.cancellation, 'manual', inputs);
      this.panel = panel;
      this.changed('saved');
    } finally { this.running = false; }
  }
  private async readMail(request: MailReadRequest, signal: Cancellation): Promise<MailBody> {
    if (!this.session || !this.panel || !this.mounted) { throw new Error(t('卡片页面已关闭')); }
    if (!hostedPrivacy.widgetNetworkAllowed()) { throw new Error(t('请打开 Tinybot 确认隐私授权')); }
    const panel = await this.session.panel();
    if (this.panel.configRevision !== panel.configRevision) { throw new Error(t('卡片已更改，请重新打开')); }
    return this.session.repository.readMail(panel.id, panel.configRevision, request, signal);
  }
  private aspect(): number {
    return this.session ? boardWidgetWidth(this.session.instance.size) / this.session.instance.frameHeight : 1;
  }
  private changed(kind: 'draft' | 'saved'): void {
    this.pending = kind;
    if (!this.publishing) { this.publishChanges(); }
  }
  private async publishChanges(): Promise<void> {
    const session = this.session, context = this.editContext;
    if (!session || !context || !this.panel) { return; }
    this.publishing = true;
    let syncError: string | undefined;
    try {
      while (this.pending) {
        const kind = this.pending, panel = this.panel;
        this.pending = '';
        try {
          if (kind === 'draft' && (!this.mounted || !this.capture)) { continue; }
          const frame = kind === 'saved' ? await session.savedFrame(context) : await this.capture!(this.aspect());
          try {
            await session.publish(frame, panel, this.mounted ? this.previewId : '');
          } finally { await frame.pixel.release(); }
          syncError = '';
        } catch (error) {
          Diagnostics.log('warn', 'widget', 'sync_failed', {}, error as Error);
          this.failedKind = kind;
          syncError = (error as Error).message;
        }
      }
      if (this.mounted && syncError !== undefined) { this.syncError = syncError; }
    } finally { this.publishing = false; }
  }
  build() {
    Column({ space: 6 }) {
      Stack() {
        if (this.panel && this.session) {
          LifePanelCard({ panel: this.panel, detail: true, onBoard: true, busy: this.running, cardSize: 'L', showFooter: false,
            storage: this.shared, viewStorage: this.placement, viewHeight: this.availableHeight, frameHeight: this.availableHeight,
            onRun: (inputs?: PanelInputs) => this.run(inputs),
            onReadMail: (request: MailReadRequest, signal: Cancellation) => this.readMail(request, signal),
            onEditorReady: (capture: (aspect: number) => Promise<BoardEditorFrame>) => { this.capture = capture; },
            onEditorFinish: () => this.changed('draft'), onRuntimeError: (message: string) => { this.problem = message; } })
            .width('100%').height(this.availableHeight).id('board-editor-content')
        } else if (this.appAction) {
          Button(this.appAction === 'choose' ? t('选择看板卡片') : t('打开交互卡片')).onClick(() => {
            if (this.editContext) {
              this.editContext.startAbility({ bundleName: this.editContext.extensionAbilityInfo.bundleName, abilityName: 'EntryAbility',
                parameters: { tinybotAction: 'board-widget', widgetAction: this.appAction, widgetId: this.widgetId } })
                .catch((error: Error) => { this.problem = error.message; });
            }
          })
        } else if (!this.problem) { ShuffleLoader().id('card-shuffle-loader').transition(Motion.loadingExit) }
      }.layoutWeight(1).width('100%').backgroundColor($r('app.color.surface')).borderRadius(Radius.lg).clip(true)
        .onAreaChange((_, area: Area) => {
          if (Number(area.height) > 0) { this.availableHeight = Number(area.height); }
        })
      if (this.problem) { Text(this.problem).fontSize(14).fontColor($r('app.color.danger')).width('100%') }
      if (this.syncError) {
        Row({ space: 8 }) {
          Text(this.syncError).fontSize(14).fontColor($r('app.color.danger')).layoutWeight(1)
          Button(t('重试')).onClick(() => this.changed(this.failedKind))
        }.width('100%')
      }
    }.width('100%').height('100%').backgroundColor($r('sys.color.ohos_id_color_panel_bg'))
      .onAppear(() => this.mountCornerMask())
  }
}
