import { showNotice } from '../common/Toast';
import { LinuxWebOptions } from '../services/LinuxWeb';
import { watchAgentWebLog } from '../services/LinuxAgentWeb';
import { Cancellation } from '../services/Cancellation';
import { chevronGlyph } from '../common/Chevron';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { IS_PC } from '../common/DeviceForm';
import { LinuxComputerIcon } from '../common/LinuxComputerIcon';
import { Btn, Font, Motion, Radius, Space, Styles } from '../common/Theme';
import { IconButton, Segmented } from '../common/Widgets';
import { Diagnostics } from '../model/Diagnostics';
import { t } from '../model/I18n';
import { storageSize } from '../model/StoragePlan';
import { toolStatusLabel } from '../model/ToolPresentation';
import { LinuxTask } from '../services/LinuxQueue';
import { linuxRuntime, LinuxRuntimeSnapshot } from '../services/LinuxRuntime';
import { LinuxFile } from '../services/LinuxTransfer';
import { ThreadViewModel, ToolExecutionViewModel } from '../viewmodel/SessionViewModels';
import { LinuxScript } from '../viewmodel/LinuxScript';
import { linuxWebLink } from './LinuxWebPanel';
import { LinuxScriptEditor } from './LinuxScriptEditor';
import { InputListing, ManifestReader } from './LinuxScriptFiles';
import { LinuxCommand, LinuxHistoryItem, LinuxImportIssue, LinuxWorkbenchState, ManualRun, commandFrom, commandPreview,
  linuxArtifacts, linuxDuration, linuxImportIssue, linuxInvocation, linuxLanguage, linuxReceiptQuote, linuxRecords,
  linuxTaskStatus, webLaunch, workspaceWebTask } from '../viewmodel/LinuxWorkbenchState';
import { LinuxConsolePanel } from './LinuxConsolePanel';
import { LinuxToolSheet } from './LinuxToolRow';


@Component
struct TaskDetail {
  @ObjectLink execution: ToolExecutionViewModel;
  @Prop threadId: string = '';
  @Prop workspaceId: string = '';
  @Prop canAsk: boolean = false;
  @Prop writable: boolean = false;
  @Prop served: boolean = false;
  manualRun?: ManualRun;
  @State private serverLog: string = '';
  private unsubscribeLog?: () => void;
  @Prop showBack: boolean = false;
  onPackages: (manager: string) => void = () => {};
  onFocusChange: (focused: boolean) => void = () => {};
  onEdit: (script: LinuxScript) => void = () => {};
  onOpenScript?: (command: LinuxCommand, signal: Cancellation) => Promise<LinuxScript>;
  private opening?: Cancellation;
  onRun: (script: LinuxScript) => void = () => {};
  onExport: (script: LinuxScript) => void = () => {};
  onAsk: (text: string) => void = () => {};
  @State private runtime: LinuxRuntimeSnapshot = linuxRuntime.snapshot();
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  onFile: (path: string) => void = () => {};
  onBack: () => void = () => {};
  private unsubscribe?: () => void;

  aboutToAppear(): void {
    this.unsubscribe = linuxRuntime.subscribe(() => { this.runtime = linuxRuntime.snapshot(); });
    if (this.served && !this.manualRun) {
      this.unsubscribeLog = watchAgentWebLog(this.threadId, this.workspaceId, this.execution.call.id,
        (log: string) => { this.serverLog = log; });
    }
  }

  aboutToDisappear(): void { this.opening?.cancel(); this.unsubscribeLog?.(); this.unsubscribe?.(); }

  private matches(task?: LinuxTask): boolean {
    if (!task || task.threadId !== this.threadId || task.workspaceId !== this.workspaceId ||
      task.callId !== this.execution.call.id) { return false; }
    if (this.execution.status === 'running') { return true; }
    // A successful agent launch returns while the server still owns the channel.
    return task.kind === 'web' && this.execution.status === 'complete' && this.served;
  }

  private address(): string {
    return this.matches(this.runtime.running) && this.runtime.running?.kind === 'web' && !this.runtime.stopping &&
      !this.runtime.fault ? this.runtime.webAddress : '';
  }

  private queuePosition(): number { return this.runtime.queued.findIndex((item) => this.matches(item)); }

  private task(): LinuxTask | undefined {
    return this.matches(this.runtime.running) ? this.runtime.running : this.runtime.queued[this.queuePosition()];
  }

  private displayStatus(): string {
    return linuxTaskStatus(this.execution, this.matches(this.runtime.running) ? this.execution.call.id : '');
  }

  private status(): string {
    if (this.served && this.displayStatus() === 'interrupted') { return t('已停止'); }
    if (this.matches(this.runtime.running) && this.runtime.running?.kind === 'web' && !this.runtime.stopping) {
      return this.runtime.webAddress ? t('Web 应用运行中') : t('正在启动 Web 应用');
    }
    if (this.queuePosition() >= 0) { return t('排队中'); }
    if (this.matches(this.runtime.running) && this.runtime.stopping) { return t('正在停止任务'); }
    if (this.execution.status === 'running' && this.execution.linuxTranscript === undefined) { return toolStatusLabel('pending'); }
    return toolStatusLabel(this.execution.status);
  }

  private waitingMessage(): string {
    if (this.queuePosition() >= 0) { return t('排队中 · 第 {0} 项', [this.queuePosition() + 1]); }
    const task = this.runtime.running;
    if (!task || !this.matches(task) || this.runtime.stopping || this.runtime.webAddress) { return ''; }
    if (this.runtime.starting) {
      return this.runtime.assetsReady ? t('正在启动 Linux') : t('正在准备 Linux 镜像');
    }
    if (task.language === 'tsx') { return t('正在打包网页'); }
    if (task.language === 'javascript') { return t('正在运行 Node.js'); }
    if (task.kind === 'web') { return t('等待服务监听端口'); }
    return '';
  }

  private editable(): boolean {
    const command = commandFrom(this.execution.call.function.arguments);
    return !!command.source || (!!command.script && !command.skill && !command.action && !!this.onOpenScript);
  }

  private async useScript(action: 'edit' | 'inputs' | 'repeat' | 'export', inputHint: string = ''): Promise<void> {
    if (this.opening) { return; }
    const signal = new Cancellation();
    this.opening = signal;
    try {
      const command = commandFrom(this.execution.call.function.arguments);
      const script = command.script && this.onOpenScript ? await this.onOpenScript(command, signal) :
        LinuxScript.fromCommand(command, undefined, this.manualRun?.path);
      if (signal.cancelled || !this.writable) { return; }
      script.filesOpen = action === 'inputs';
      script.inputHint = inputHint;
      if (action === 'export') { this.onExport(script.htmlExport()); }
      else if (action === 'repeat' && this.manualRun && !this.served) { this.onRun(script); }
      else {
        if (action === 'repeat' && this.served) { script.section = 'web'; }
        this.onEdit(script);
      }
    } catch (error) {
      if (!signal.cancelled) {
        showNotice(this.getUIContext(), { message: (error as Error).message, systemMaterial: this.appearance.surface });
      }
    } finally { this.opening = undefined; }
  }

  @Builder
  private importHelp(issue?: LinuxImportIssue) {
    if (issue) {
      Row({ space: Space.md }) {
        Text(issue.message).fontSize(Font.small).lineHeight(20).fontColor($r('app.color.text_primary'))
          .maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
        Button(issue.target === 'inputs' ? t('选择输入文件') : t('工作区依赖')).id('linux-task-imports')
          .attributeModifier(Btn.tonalSmall).height(IS_PC ? 34 : 44)
          .onClick(() => {
            if (issue.target === 'inputs') { this.useScript('inputs', issue.message); }
            else { this.onPackages(issue.target); }
          })
      }.width('100%')
    }
  }

  @Builder
  private fileChip(file: LinuxFile) {
    Button() {
      Row({ space: Space.sm }) {
        SymbolGlyph($r('sys.symbol.doc')).fontSize(18).fontColor([this.appearance.accent])
        Text(file.path).fontFamily(this.appearance.fontFamily).fontSize(Font.small).fontColor($r('app.color.text_primary'))
          .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(storageSize(file.bytes)).fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
        chevronGlyph({ pointing: 'right', subtle: true })
      }.width('100%')
    }.id('linux-file-' + file.path).type(ButtonType.Normal).height(IS_PC ? 40 : 50).width('100%').padding({ left: 14, right: 12 })
      .borderRadius(Radius.md).backgroundColor($r('app.color.surface'))
      .accessibilityText(t('打开') + ' ' + file.path + ' · ' + storageSize(file.bytes)).onClick(() => this.onFile(file.path))
  }

  @Builder
  private artifacts(files: LinuxFile[]) {
    if (files.length === 1) {
      this.fileChip(files[0])
    } else if (files.length > 1) {
      List({ space: Space.sm }) {
        ForEach(files, (file: LinuxFile) => {
          ListItem() { this.fileChip(file) }.width(IS_PC ? 240 : 258)
        }, (file: LinuxFile) => file.path)
      }.listDirection(Axis.Horizontal).height(IS_PC ? 40 : 50).width('100%').scrollBar(BarState.Off)
    }
  }

  build() {
    Column({ space: Space.sm }) {
      Row({ space: 6 }) {
        if (this.showBack) {
          IconButton({ chevron: 'left', label: t('执行记录'), compId: 'linux-tasks-back', diameter: IS_PC ? 32 : 44, onTap: this.onBack })
        }
        if (this.address()) {
          Row() { linuxWebLink({ appearance: this.appearance, ui: this.getUIContext(), url: this.address() }) }.layoutWeight(1)
        } else {
          LinuxComputerIcon({ status: this.displayStatus(), iconSize: 36 })
          Text(this.status()).fontFamily(this.appearance.fontFamily).fontSize(Font.small).fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary')).layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        if (this.address() && this.writable && this.editable()) {
          IconButton({ icon: $r('sys.symbol.square_and_pencil'), iconSize: 17, label: t('编辑脚本'),
            compId: 'linux-task-edit', diameter: IS_PC ? 32 : 44, onTap: () => this.useScript('edit') })
        } else if (this.canAsk) {
          IconButton({ icon: $r('sys.symbol.text_bubble_left_2'), iconSize: 17, label: t('请助手分析结果'),
            compId: 'linux-task-ask', diameter: IS_PC ? 32 : 44,
            onTap: () => this.onAsk(linuxReceiptQuote(this.execution, this.manualRun, this.serverLog)) })
        }
        if (this.task()) {
          Button(this.queuePosition() >= 0 ? t('取消') : t('停止')).id('linux-task-stop')
            .accessibilityText(this.queuePosition() >= 0 ? t('取消排队') : t('停止'))
            .type(ButtonType.Normal).attributeModifier(Styles.ghost).borderRadius(Radius.sm).fontColor($r('app.color.danger'))
            .height(IS_PC ? 32 : 44).padding({ left: 12, right: 12 })
            .enabled(!this.matches(this.runtime.running) || !this.runtime.stopping)
            .onClick(() => {
              const task = this.task();
              if (task) { linuxRuntime.stop(task.id); }
            })
        } else if (this.writable && this.execution.status !== 'running' && this.editable()) {
          IconButton({ icon: $r('sys.symbol.square_and_pencil'), iconSize: 17, label: t('编辑脚本'),
            compId: 'linux-task-edit', diameter: IS_PC ? 32 : 44, onTap: () => this.useScript('edit') })
          if (this.served) {
            Button(t('重新启动')).id('linux-task-repeat').attributeModifier(Btn.tonalSmall)
              .height(IS_PC ? 34 : 44).accessibilityText(t('重新启动 Web 应用')).onClick(() => this.useScript('repeat'))
          } else if (this.manualRun) {
            IconButton({ icon: this.execution.previewContent ? $r('sys.symbol.play_fill') : $r('sys.symbol.arrow_clockwise'),
              label: t('重新运行'), iconSize: this.execution.previewContent ? 14 : 17,
              fill: this.appearance.accentContainer, tint: this.appearance.onAccentContainer,
              compId: 'linux-task-repeat', diameter: IS_PC ? 32 : 44, onTap: () => this.useScript('repeat') })
          }
        }
      }.width('100%')
      LinuxToolSheet({ argumentsText: this.execution.call.function.arguments, output: this.execution.output,
        served: this.served, webAddress: this.served ? this.address() : '',
        webHtml: this.manualRun && this.execution.status === 'complete' ? this.execution.previewContent || '' : '',
        manualRun: this.manualRun, waitingMessage: this.waitingMessage(), startedAt: this.task()?.startedAt ?? 0,
        onFocusChange: this.onFocusChange, onExport: this.writable && this.manualRun ? () => this.useScript('export') : undefined,
        status: this.displayStatus(), transcript: this.serverLog || this.execution.linuxTranscript || '', embedded: true }).layoutWeight(1)
      if (this.manualRun && this.execution.previewExport) { this.fileChip(this.execution.previewExport) }
      else if (this.execution.status === 'complete') { this.artifacts(linuxArtifacts(this.execution.output)) }
      if (this.writable && this.execution.status === 'failed' && this.editable()) {
        this.importHelp(linuxImportIssue(this.execution.output))
      }
    }.width('100%').height('100%').padding({ left: Space.md, right: Space.md, bottom: Space.md })
  }
}

@Component
export struct LinuxWorkbenchPanel {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink @Watch('deskChanged') desk: LinuxWorkbenchState;
  @State private panelShift: number = 0;
  @State private split: boolean = false;
  private lastPage: string = '';
  @State private naming: boolean = false;
  @State private copy: LinuxScript = new LinuxScript();
  private checking?: Cancellation;
  private exportTask?: ToolExecutionViewModel;
  @ObjectLink @Watch('threadChanged') thread: ThreadViewModel;
  @Prop project: boolean = false;
  @Prop @Watch('threadChanged') workspaceId: string = '';
  @Prop writable: boolean = false;
  @Prop canAsk: boolean = false;
  @State private enabledRuntime: boolean = linuxRuntime.toolEnabled;
  @State private queued: LinuxTask[] = [];
  @State private server: LinuxTask | undefined = undefined;
  @State private webAddress: string = '';
  @State private stopping: boolean = false;
  private unsubscribe?: () => void;
  onEdit: (script: LinuxScript) => void = () => {};
  onOpenScript?: (command: LinuxCommand, signal: Cancellation) => Promise<LinuxScript>;
  onSave: () => void = () => {};
  onListInputs?: InputListing;
  onReadManifest?: ManifestReader;
  onCreateWebProject: () => void = () => {};
  onExportPreview?: (execution: ToolExecutionViewModel, path: string, signal: Cancellation) => Promise<void>;
  onOutputConflicts: (path: string, signal: Cancellation) => Promise<string[]> = async () => [];
  onRun: (script: LinuxScript, web?: LinuxWebOptions) => void = () => {};
  onAsk: (text: string) => void = () => {};
  @Prop active: boolean = false;
  @Prop tabbed: boolean = false;
  @Prop sheet: boolean = false;
  onFocusChange: (focused: boolean) => void = () => {};
  onBack: () => void = () => {};
  onManage: () => void = () => {};
  onFile: (path: string) => void = () => {};

  aboutToAppear(): void {
    this.threadChanged();
    this.lastPage = this.pageKey();
    this.runtimeChanged();
    this.unsubscribe = linuxRuntime.subscribe(() => this.runtimeChanged());
  }

  aboutToDisappear(): void { this.checking?.cancel(); this.unsubscribe?.(); }

  private runtimeChanged(): void {
    this.enabledRuntime = linuxRuntime.toolEnabled;
    const runtime = linuxRuntime.snapshot();
    this.server = runtime.running?.kind === 'web' ? runtime.running : undefined;
    this.webAddress = runtime.fault ? '' : runtime.webAddress;
    this.stopping = runtime.stopping;
    const queued = runtime.queued;
    if (this.queued.length || queued.length) { this.queued = queued; }
  }

  private rowStatus(item: LinuxHistoryItem): string {
    return item.status === 'running' && this.queued.some((task: LinuxTask) =>
      task.threadId === this.thread.id && task.callId === item.execution.call.id) ? 'queued' : item.status;
  }

  private liveCallId(): string {
    return workspaceWebTask(this.server, this.thread.id, this.workspaceId)?.callId || '';
  }

  private viewServer(): void {
    const running = linuxRuntime.snapshot().running;
    if (!running || running.id !== this.server?.id) {
      this.notice(t('Web 应用已停止。'));
    } else if (!this.desk.inspectWeb(this.thread, running)) {
      this.notice(t('找不到启动记录，请在沙盒管理中查看当前任务。'));
    }
  }

  private notice(message: string): void {
    try { this.getUIContext().getPromptAction().showToast({ message: message, systemMaterial: this.appearance.surface }); }
    catch (error) { Diagnostics.log('warn', 'linux-workbench', 'notice_failed', {}, error as Error); }
  }

  @Builder
  private webActivity() {
    Row({ space: Space.xs }) {
      if (this.liveCallId()) {
        Text(this.stopping ? t('正在停止任务') : this.webAddress ? t('Web 应用运行中') : t('正在启动 Web 应用'))
          .fontSize(Font.small).fontColor(this.appearance.onAccentContainer).layoutWeight(1).maxLines(2)
        Button(this.webAddress ? t('查看网页') : t('查看当前任务')).id('linux-editor-web-view')
          .attributeModifier(Btn.textSmall).height(IS_PC ? 32 : 44).enabled(!this.stopping).onClick(() => this.viewServer())
        Button(t('停止')).id('linux-editor-web-stop').attributeModifier(Btn.textSmall).fontColor($r('app.color.danger'))
          .height(IS_PC ? 32 : 44).enabled(!this.stopping)
          .onClick(() => { if (this.server && this.liveCallId()) { linuxRuntime.stop(this.server.id); } })
      } else {
        Text(t('其他对话正在运行 Web 应用')).fontSize(Font.small).fontColor(this.appearance.onAccentContainer)
          .layoutWeight(1).maxLines(2)
        Button(t('沙盒管理')).id('linux-editor-web-manage').attributeModifier(Btn.textSmall)
          .height(IS_PC ? 32 : 44).onClick(this.onManage)
      }
    }.width('100%').padding({ left: Space.md, right: Space.xs }).borderRadius(Radius.md)
      .backgroundColor(this.appearance.accentTint)
  }

  private pageKey(): string {
    return this.desk.tab === 'tasks' && this.desk.selected ? 'receipt' : this.desk.tab;
  }

  private deskChanged(): void {
    const page = this.pageKey();
    if (this.lastPage === page) { return; }
    this.lastPage = page;
    if (this.active) {
      Motion.swap(this.getUIContext(), this.appearance.effectStrength, IS_PC, (value: number) => { this.panelShift = value; });
    }
  }

  private threadChanged(): void {
    this.checking?.cancel();
    this.naming = false;
    this.desk.bind(this.thread.id, this.workspaceId);
  }

  private async run(script: LinuxScript, web?: LinuxWebOptions, preview?: ToolExecutionViewModel): Promise<void> {
    if (this.checking) { return; }
    if (!preview && this.server) {
      if (this.liveCallId()) { this.viewServer(); }
      else { this.onManage(); }
      return;
    }
    if (web || !script.oneOutput() || !script.outputs.trim()) { this.onRun(script, web); return; }
    const signal = new Cancellation();
    this.checking = signal;
    const submitted = script.withOutput(script.outputs.trim());
    const confirming = this.naming;
    try {
      if (preview && !this.enabledRuntime) { throw new Error(t('Linux 沙盒不可用或已停用。')); }
      const existing = await this.onOutputConflicts(submitted.outputs, signal);
      if (signal.cancelled || !this.active || !this.writable || !this.enabledRuntime ||
        this.naming !== confirming || !script.sameJob(submitted)) { return; }
      const suggested = this.desk.suggestOutput(submitted, existing);
      if (!suggested) {
        if (preview) {
          if (!this.onExportPreview || this.desk.selected !== preview) { throw new Error(t('预览已失效，请重新运行。')); }
          await this.onExportPreview(preview, submitted.outputs, signal);
        } else { this.onRun(submitted); }
        this.naming = false;
      } else if (confirming) {
        this.copy.error = t('输出文件「{0}」已存在，请更换路径。', [submitted.outputs]);
      } else {
        submitted.outputs = suggested;
        this.exportTask = preview;
        this.copy = submitted;
        this.getUIContext().getFocusController().clearFocus();
        this.naming = true;
      }
    } catch (error) {
      if (signal.cancelled) { return; }
      if (confirming) { this.copy.error = (error as Error).message; }
      else { this.notice((error as Error).message); }
    } finally { this.checking = undefined; }
  }

  private runCopy(): void {
    if (!this.naming || !this.active || !this.writable || !this.enabledRuntime ||
      !this.copy.outputs.trim() || this.copy.configError('outputs') || this.copy.error) { return; }
    this.run(this.copy, undefined, this.exportTask);
  }

  @Builder
  private outputName() {
    Column({ space: Space.sm }) {
      Row({ space: Space.xs }) {
        Text(t('另存运行结果')).fontFamily(this.appearance.fontFamily).fontSize(Font.title).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary')).layoutWeight(1)
        Button(t('取消')).id('linux-output-cancel').attributeModifier(Btn.textSmall).height(IS_PC ? 34 : 44)
          .onClick(() => { this.naming = false; })
        Button(this.copy.language === 'tsx' ? t('导出 HTML') : t('运行')).id('linux-output-confirm')
          .attributeModifier(Btn.primarySmall).height(IS_PC ? 34 : 44)
          .enabled(this.writable && this.enabledRuntime && !!this.copy.outputs.trim() && !this.copy.configError('outputs') && !this.copy.error)
          .onClick(() => this.runCopy())
      }.width('100%')
      Text(this.copy.configError('outputs') || this.copy.error || t('已有文件不会被覆盖。')).fontSize(Font.caption)
        .fontColor(this.copy.configError('outputs') || this.copy.error ? $r('app.color.danger') : $r('app.color.text_secondary'))
      TextInput({ text: this.copy.outputs, placeholder: t('工作区相对路径') }).id('linux-output-filename')
        .fontFamily('monospace').fontSize(15).height(48).borderRadius(Radius.md).caretColor(this.appearance.accent)
        .backgroundColor($r('app.color.surface_variant')).fontColor($r('app.color.text_primary'))
        .accessibilityText(t('输出文件')).enterKeyType(EnterKeyType.Done)
        .onChange((value: string) => { this.copy.outputs = value; this.copy.error = ''; }).onSubmit(() => this.runCopy())
    }.alignItems(HorizontalAlign.Start).width('100%').padding({ left: 20, right: 20, top: 12, bottom: 24 })
  }

  private selectTab(index: number): void {
    const tab = ['terminal', 'script', 'tasks'][index];
    if (tab === 'tasks' && this.desk.tab === tab) { this.desk.inspect(this.thread.id); }
    else if (tab === 'script' && this.desk.tab === tab) { this.desk.script.showCode(); }
    else { this.desk.tab = tab; }
  }

  @Builder
  private header() {
    Row({ space: Space.xs }) {
      if (!this.tabbed) {
        IconButton({ chevron: this.sheet ? 'down' : 'left', label: t('返回'), compId: 'linux-console-back',
          diameter: IS_PC ? 32 : 44, ghost: true, onTap: this.onBack })
      }
      Row() {
        Row() {
          Segmented({ options: [t('终端'), t('脚本'), t('Linux 任务')], selected: this.desk.tab === 'terminal' ? 0 : this.desk.tab === 'script' ? 1 : 2,
            compIdPrefix: 'linux-tabs', optionIds: ['linux-tab-terminal', 'linux-tab-script', 'linux-tab-tasks'],
            controlHeight: IS_PC ? 32 : 44, trackRadius: Radius.md, trackFill: $r('app.color.console_key_bottom'),
            minLabelSize: 10, onSelect: (index: number) => this.selectTab(index) })
        }.width('100%').constraintSize({ maxWidth: IS_PC ? 320 : 390 })
      }.layoutWeight(1)
      IconButton({ animatedIcon: 'folder', iconSize: 18, diameter: IS_PC ? 32 : 44, label: t('工作区文件'),
        compId: 'linux-open-files', ghost: true, onTap: () => this.onFile('') })
      IconButton({ icon: $r('sys.symbol.gearshape'), iconSize: 18, diameter: IS_PC ? 32 : 44, label: t('沙盒管理'),
        compId: 'linux-open-settings', ghost: true, onTap: this.onManage })
    }.width('100%').height(IS_PC ? 48 : 58).padding({ left: this.tabbed ? Space.md : 4, right: 4 })
  }

  private recordLabel(item: LinuxHistoryItem): string {
    const command = commandFrom(item.execution.call.function.arguments);
    let label = item.run ? (item.run.web ? t('Web 应用') : t('手动运行')) : t('助手');
    if (command.web) { label = linuxInvocation(command) + ' · ' + label; }
    else if (!item.run?.path) { label = linuxLanguage(command) + ' · ' + label; }
    if (!item.startedAt) { return label; }
    const time = new Date(item.startedAt);
    const stamp = [time.getHours(), time.getMinutes(), time.getSeconds()].map((v: number) => String(v).padStart(2, '0')).join(':');
    const day = time.toDateString() === new Date().toDateString() ? '' : (time.getMonth() + 1) + '/' + time.getDate() + ' ';
    return label + ' · ' + day + stamp;
  }

  private openRecord(item: LinuxHistoryItem): void {
    if (item.run) { this.desk.inspectRun(item.id); }
    else if (item.record) { this.desk.select(this.thread, item.record); }
  }

  @Builder
  private recordRow(item: LinuxHistoryItem, status: string) {
    Button() {
      Row({ space: Space.md }) {
        LinuxComputerIcon({ status: status, iconSize: 38 })
        Column({ space: 5 }) {
          Text(item.run?.path || commandPreview(item.execution.call.function.arguments) ||
            linuxInvocation(commandFrom(item.execution.call.function.arguments)))
            .fontFamily('monospace').fontSize(14).fontColor($r('app.color.text_primary'))
            .maxLines(1).ellipsisMode(item.run?.path ? EllipsisMode.CENTER : EllipsisMode.END)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.recordLabel(item))
            .fontFamily(this.appearance.fontFamily).fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        Column({ space: 4 }) {
          Text(status === 'queued' ? t('排队中') : status === 'interrupted' ? t('已停止') : toolStatusLabel(status))
            .fontFamily(this.appearance.fontFamily).fontSize(12).fontWeight(FontWeight.Medium)
            .fontColor(status === 'failed' ? $r('app.color.danger') :
              status === 'complete' || status === 'running' ? this.appearance.onAccentContainer : $r('app.color.text_secondary'))
            .backgroundColor(status === 'failed' ? $r('app.color.danger_container') :
              status === 'complete' || status === 'running' ? this.appearance.accentContainer : $r('app.color.surface_variant'))
            .padding({ left: 8, right: 8, top: 4, bottom: 4 }).borderRadius(Radius.sm)
          if (item.run?.elapsedMs !== undefined) {
            Text(linuxDuration(item.run.elapsedMs))
              .fontSize(11).fontColor($r('app.color.text_secondary'))
          }
        }
        if (!this.split) { chevronGlyph({ pointing: 'right', subtle: true }) }
      }.width('100%')
    }.id('linux-history-' + item.id).type(ButtonType.Normal).padding(12)
      .backgroundColor(this.desk.selected?.call.id === item.execution.call.id ? this.appearance.accentTint : $r('app.color.surface'))
      .border({ width: 1, radius: Radius.lg, color: this.desk.selected?.call.id === item.execution.call.id ? this.appearance.accentOutline : Color.Transparent })
      .accessibilitySelected(this.desk.selected?.call.id === item.execution.call.id)
      .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null).onClick(() => this.openRecord(item))
  }

  private hasRecords(): boolean {
    return !!this.thread.activeLinux || this.desk.recentRuns().length > 0 || linuxRecords(this.thread.records).length > 0;
  }

  @Builder
  private records() {
    List({ space: Space.sm }) {
      if (this.thread.activeLinux) {
        ListItem() {
          Button() {
            Row({ space: 10 }) {
              LinuxComputerIcon({ status: 'running', iconSize: 32 })
              Text(t('查看当前任务')).fontFamily(this.appearance.fontFamily).fontSize(Font.small)
                .fontColor(this.appearance.onAccentContainer).layoutWeight(1)
              LoadingProgress().width(18).height(18).color(this.appearance.accent)
            }.width('100%')
          }.id('linux-active-job').type(ButtonType.Normal).padding(12).borderRadius(Radius.md)
            .backgroundColor(this.appearance.accentContainer).onClick(() => this.desk.inspect(this.thread.id, this.thread.activeLinux))
        }
      }
      ForEach(this.desk.history(this.thread.records, this.liveCallId()), (item: LinuxHistoryItem) => {
        ListItem() { this.recordRow(item, this.rowStatus(item)) }
      }, (item: LinuxHistoryItem) => item.id + ':' + item.execution.call.id + ':' + this.rowStatus(item))
    }.id('linux-recent').width('100%').constraintSize({ maxWidth: 780 }).height('100%').padding({ left: Space.md, right: Space.md, bottom: Space.md }).scrollBar(BarState.Auto)
  }

  @Builder
  private history() {
    if (this.desk.selected && this.desk.threadId === this.thread.id) {
      Row() {
        if (this.split && this.hasRecords()) {
          Column() { this.records() }.width('32%').constraintSize({ minWidth: 320, maxWidth: 414 }).height('100%')
        }
        ForEach([this.desk.selected], (execution: ToolExecutionViewModel) => {
          TaskDetail({ execution: execution, threadId: this.thread.id, workspaceId: this.workspaceId, onFile: this.onFile,
            onOpenScript: this.onOpenScript, showBack: !this.split && (this.tabbed || this.sheet),
            canAsk: this.canAsk, writable: this.writable, onFocusChange: this.onFocusChange,
            onPackages: (manager: string) => this.desk.openPackages(manager),
            onEdit: (script: LinuxScript) => {
              const run = this.desk.selectedRun;
              const command = commandFrom(execution.call.function.arguments);
              const restart = script.section === 'web';
              const filesOpen = script.filesOpen;
              const inputHint = script.inputHint;
              const draft = (!script.version || this.desk.script.version === script.version) &&
                this.desk.script.sameJob(script) ? this.desk.script : script;
              draft.showCode();
              draft.filesOpen = filesOpen;
              draft.inputHint = inputHint;
              if (run?.web || webLaunch(command)) {
                draft.webExample = draft.language !== 'tsx';
                // Only retain port numbers. LAN access always needs fresh consent.
                draft.webHost = String(run?.hostPort ?? command.hostPort ?? 8080);
                draft.webGuest = String(run?.guestPort ?? command.guestPort ?? 8000);
                if (restart) { draft.section = 'web'; }
              }
              this.onEdit(draft);
            },
            onExport: (script: LinuxScript) => this.run(script, undefined, execution),
            onRun: (script: LinuxScript) => this.run(script), onAsk: this.onAsk,
            manualRun: this.desk.selectedRun,
            served: this.desk.selectedRun?.web === true || webLaunch(commandFrom(execution.call.function.arguments)),
            onBack: () => this.desk.inspect(this.thread.id) }).layoutWeight(1)
        }, () => this.thread.id + '-' + this.desk.revision)
      }.width('100%').height('100%')
    } else if (this.hasRecords()) {
      this.records()
    } else {
      Column({ space: Space.md }) {
        LinuxComputerIcon({ status: 'complete', iconSize: 72 })
        Text(t('当前对话还没有 Linux 任务')).fontFamily(this.appearance.fontFamily).fontSize(Font.small)
          .fontColor($r('app.color.text_secondary'))
        if (this.writable) {
          Button(t('编辑脚本')).id('linux-empty-edit').attributeModifier(Btn.tonalSmall).onClick(() => { this.desk.tab = 'script'; })
        }
      }.justifyContent(FlexAlign.Center).width('100%').height('100%')
    }
  }

  build() {
    Column() {
      this.header()
      if (this.server && this.desk.tab === 'script') {
        Column() { this.webActivity() }.width('100%').padding({ left: Space.md, right: Space.md, bottom: Space.sm })
      }
      Stack() {
        if (this.desk.tab === 'terminal') {
          LinuxConsolePanel({ active: this.active, onManage: this.onManage, onFocusChange: this.onFocusChange,
            onOpenPackages: () => this.desk.openPackages(),
            canAsk: this.canAsk, onAsk: this.onAsk, allowControl: this.writable, threadId: this.thread.id })
        } else if (this.desk.tab === 'script') {
          ForEach([this.desk.script], (script: LinuxScript) => {
            LinuxScriptEditor({ script: script, packages: this.desk.packages, split: this.split, threadId: this.thread.id, workspaceId: this.workspaceId, project: this.project, writable: this.writable, enabledRuntime: this.enabledRuntime, canAsk: this.canAsk,
              showBack: this.tabbed || this.sheet, serverBusy: !!this.server, onFile: this.onFile,
              onListInputs: this.onListInputs, onReadManifest: this.onReadManifest,
              onNew: () => this.onEdit(new LinuxScript()), onCreateWebProject: this.onCreateWebProject,
              onClosePackages: () => this.desk.back(),
              onExport: (copy: LinuxScript) => this.run(copy),
              onRun: (web?: LinuxWebOptions) => this.run(script, web), onSave: this.onSave,
              onManage: this.onManage, onAsk: this.onAsk, onFocusChange: this.onFocusChange })
          }, () => this.thread.id + '-' + this.desk.revision)
        } else {
          this.history()
        }
      }.width('100%').layoutWeight(1)
        .opacity(1 - this.panelShift * 0.22).translate({ y: this.panelShift * (IS_PC ? 3 : 5) })
    }.width('100%').height('100%').backgroundColor($r('app.color.console_canvas'))
      .onAreaChange((_old: Area, area: Area) => { this.split = Number(area.width) >= 880; })
      .bindSheet($$this.naming, this.outputName(), { height: SheetSize.FIT_CONTENT,
        preferType: IS_PC ? SheetType.CENTER : SheetType.BOTTOM, radius: Radius.sheet,
        keyboardAvoidMode: SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE,
        dragBar: !IS_PC, showClose: false, backgroundColor: $r('app.color.surface') })
  }
}
