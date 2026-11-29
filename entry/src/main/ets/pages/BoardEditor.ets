import { common } from '@kit.AbilityKit';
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

@Entry
@Component
struct BoardEditor {
  private widgetId: string = '';
  private editContext?: common.FormEditExtensionContext;
  private previewId: string = '';
  @State private panel?: PanelRecord = undefined;
  @State private problem: string = '';
  @State private ready: boolean = false;
  @State private applying: boolean = false;
  @State private running: boolean = false;
  @State private applied: boolean = false;
  @State private appAction: string = '';
  @State private availableHeight: number = 280;
  private session?: BoardEditorSession;
  private shared?: WebUiStorage;
  private placement?: WebUiStorage;
  private capture?: (aspect: number) => Promise<BoardEditorFrame>;
  private cancellation: Cancellation = new Cancellation();
  private mounted: boolean = false;

  aboutToAppear(): void {
    this.mounted = true;
    const storage = this.getUIContext().getSharedLocalStorage();
    this.editContext = storage?.get<common.FormEditExtensionContext>('editorContext');
    this.widgetId = storage?.get<string>('editorFormId') || '';
    this.previewId = storage?.get<string>('editorPreviewId') || '';
    this.load().catch((error: Error) => { this.problem = error.message; });
  }
  aboutToDisappear(): void { this.mounted = false; this.cancellation.cancel(); }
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
    this.shared = session.storage(false, panel.configRevision);
    this.placement = session.storage(true, panel.configRevision);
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
      if (this.mounted) { this.panel = panel; }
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
  private formHeight(): number { return this.applying && this.session ? this.session.instance.frameHeight : this.availableHeight; }
  private async apply(): Promise<void> {
    if (!this.session || !this.capture || !this.panel || this.applying || this.running) { return; }
    this.problem = ''; this.applied = false; this.applying = true;
    try {
      const frame = await this.capture(this.aspect());
      try {
        if (!this.mounted) { return; }
        await this.session.publish(frame, this.panel, this.previewId);
        this.applied = true;
      } finally { await frame.pixel.release(); }
    } catch (error) { this.problem = (error as Error).message; }
    finally { this.applying = false; }
  }
  build() {
    Column({ space: 6 }) {
      Stack() {
        if (this.panel && this.session) {
          LifePanelCard({ panel: this.panel, detail: true, onBoard: true, busy: this.running, cardSize: 'L', showFooter: false,
            storage: this.shared, viewStorage: this.placement, viewHeight: this.formHeight(), frameHeight: this.formHeight(),
            onRun: (inputs?: PanelInputs) => this.run(inputs),
            onReadMail: (request: MailReadRequest, signal: Cancellation) => this.readMail(request, signal),
            onEditorReady: (capture: (aspect: number) => Promise<BoardEditorFrame>) => { this.capture = capture; this.ready = true; },
            onEditorFinish: () => { this.apply(); }, onRuntimeError: (message: string) => { this.problem = message; } })
            .width(this.applying ? boardWidgetWidth(this.session.instance.size) : '100%').height(this.formHeight())
        } else if (this.appAction) {
          Button(this.appAction === 'choose' ? t('选择看板卡片') : t('打开交互卡片')).onClick(() => {
            if (this.editContext) {
              this.editContext.startAbility({ bundleName: this.editContext.extensionAbilityInfo.bundleName, abilityName: 'EntryAbility',
                parameters: { tinybotAction: 'board-widget', widgetAction: this.appAction, widgetId: this.widgetId } })
                .catch((error: Error) => { this.problem = error.message; });
            }
          })
        } else if (!this.problem) { LoadingProgress().width(24).height(24) }
      }.layoutWeight(1).width('100%').clip(true)
        .onAreaChange((_, area: Area) => {
          if (Number(area.height) > 0) { this.availableHeight = Number(area.height); }
        })
      if (this.problem) { Text(this.problem).fontSize(14).fontColor($r('app.color.danger')).width('100%') }
      if (this.applied) { Text(t('已更新桌面卡片')).fontSize(13).fontColor($r('app.color.text_secondary')).id('editor-applied') }
      if (this.panel) {
        Button(t('显示到桌面')).id('editor-apply').enabled(this.ready && !this.applying && !this.running)
          .onClick(() => { this.apply(); })
      }
    }.width('100%').height('100%').padding({ bottom: 4 })
  }
}
