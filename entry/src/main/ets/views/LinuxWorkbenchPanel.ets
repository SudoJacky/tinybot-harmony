import { LinuxWebOptions } from '../services/LinuxWeb';
import { Cancellation } from '../services/Cancellation';
import { Chevron } from '../common/Chevron';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { IS_PC } from '../common/DeviceForm';
import { LinuxComputerIcon } from '../common/LinuxComputerIcon';
import { Btn, Font, Motion, Radius, Space, Styles } from '../common/Theme';
import { IconButton, Segmented } from '../common/Widgets';
import { t } from '../model/I18n';
import { storageSize } from '../model/StoragePlan';
import { toolStatusLabel } from '../model/ToolPresentation';
import { LinuxTask } from '../services/LinuxQueue';
import { linuxRuntime, LinuxRuntimeSnapshot } from '../services/LinuxRuntime';
import { LinuxFile } from '../services/LinuxTransfer';
import { ThreadViewModel, ToolExecutionViewModel } from '../viewmodel/SessionViewModels';
import { LinuxScript } from '../viewmodel/LinuxScript';
import { LinuxWebLink } from './LinuxWebPanel';
import { LinuxScriptEditor } from './LinuxScriptEditor';
import { InputListing, ManifestReader } from './LinuxScriptFiles';
import { LinuxImportIssue, LinuxRecord, LinuxWorkbenchState, ManualRun, commandFrom, commandPreview, linuxArtifacts, linuxDuration, linuxImportIssue, linuxLanguage, linuxReceiptQuote, linuxRecords } from '../viewmodel/LinuxWorkbenchState';
import { LinuxConsolePanel } from './LinuxConsolePanel';
import { LinuxToolSheet } from './LinuxToolRow';

@Component
struct TaskDetail {
  @ObjectLink execution: ToolExecutionViewModel;
  @Prop threadId: string = '';
  @Prop canAsk: boolean = false;
  @Prop writable: boolean = false;
  @Prop manual: boolean = false;
  @Prop served: boolean = false;
  @Prop scriptPath: string = '';
  @Prop showBack: boolean = false;
  onPackages: (manager: string) => void = () => {};
  onFocusChange: (focused: boolean) => void = () => {};
  onEdit: (script: LinuxScript) => void = () => {};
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
  }

  aboutToDisappear(): void { this.unsubscribe?.(); }

  private matches(task?: LinuxTask): boolean {
    if (!task || task.threadId !== this.threadId || task.callId !== this.execution.call.id) { return false; }
    if (this.execution.status === 'running') { return true; }
    // A successful agent launch returns while the server still owns the channel.
    const web = commandFrom(this.execution.call.function.arguments).web;
    return task.kind === 'web' && this.execution.status === 'complete' && (web === 'local' || web === 'lan');
  }

  private address(): string {
    return this.matches(this.runtime.running) && this.runtime.running?.kind === 'web' && !this.runtime.stopping &&
      !this.runtime.fault ? this.runtime.webAddress : '';
  }

  private queuePosition(): number { return this.runtime.queued.findIndex((item) => this.matches(item)); }

  private task(): LinuxTask | undefined {
    return this.matches(this.runtime.running) ? this.runtime.running : this.runtime.queued[this.queuePosition()];
  }

  private status(): string {
    if (this.served && this.execution.status === 'interrupted') { return t('已停止'); }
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

  private useScript(action: 'edit' | 'inputs' | 'repeat' | 'export'): void {
    try {
      const script = LinuxScript.fromCommand(commandFrom(this.execution.call.function.arguments));
      script.path = this.scriptPath;
      script.filesOpen = action === 'inputs';
      if (action === 'export') { this.onExport(script.htmlExport()); }
      else if (action === 'repeat' && this.manual) { this.onRun(script); }
      else {
        if (action === 'repeat' && this.served) { script.section = 'web'; }
        this.onEdit(script);
      }
    } catch (error) {
      this.getUIContext().getPromptAction().showToast({ message: (error as Error).message, systemMaterial: this.appearance.surface });
    }
  }

  @Builder
  private importHelp(issue?: LinuxImportIssue) {
    if (issue) {
      Row({ space: Space.md }) {
        Text(issue.message).fontSize(Font.small).lineHeight(20).fontColor($r('app.color.text_primary'))
          .maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
        Button(issue.target === 'inputs' ? t('文件和参数') : t('工作区依赖')).id('linux-task-imports')
          .attributeModifier(Btn.tonalSmall).height(IS_PC ? 34 : 44)
          .onClick(() => {
            if (issue.target === 'inputs') { this.useScript('inputs'); }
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
        Chevron({ pointing: 'right', subtle: true })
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
          LinuxWebLink({ url: this.address() }).layoutWeight(1)
        } else {
          LinuxComputerIcon({ status: this.execution.status, iconSize: 36 })
          Text(this.status()).fontFamily(this.appearance.fontFamily).fontSize(Font.small).fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary')).layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        if (this.canAsk) {
          IconButton({ icon: $r('sys.symbol.text_bubble_left_2'), iconSize: 17, label: t('请助手分析结果'),
            compId: 'linux-task-ask', diameter: IS_PC ? 32 : 44, onTap: () => this.onAsk(linuxReceiptQuote(this.execution)) })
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
        } else if (this.writable && this.execution.status !== 'running' && commandFrom(this.execution.call.function.arguments).source) {
          IconButton({ icon: $r('sys.symbol.square_and_pencil'), iconSize: 17, label: t('编辑脚本'),
            compId: 'linux-task-edit', diameter: IS_PC ? 32 : 44, onTap: () => this.useScript('edit') })
          if (this.manual || this.served) {
            IconButton({ icon: this.execution.previewContent ? $r('sys.symbol.play_fill') : $r('sys.symbol.arrow_clockwise'),
              label: this.served ? t('重新启动 Web 应用') : t('重新运行'), iconSize: this.execution.previewContent ? 14 : 17,
              fill: this.appearance.accentContainer, tint: this.appearance.onAccentContainer,
              compId: 'linux-task-repeat', diameter: IS_PC ? 32 : 44, onTap: () => this.useScript('repeat') })
          }
        }
      }.width('100%')
      LinuxToolSheet({ argumentsText: this.execution.call.function.arguments, output: this.execution.output,
        served: this.served, webAddress: this.served ? this.address() : '', webHtml: this.manual && this.execution.status === 'complete' ? this.execution.previewContent || '' : '',
        scriptPath: this.scriptPath, waitingMessage: this.waitingMessage(), startedAt: this.task()?.startedAt ?? 0,
        onFocusChange: this.onFocusChange, onExport: this.writable && this.manual ? () => this.useScript('export') : undefined,
        status: this.execution.status, transcript: this.execution.linuxTranscript || '', embedded: true }).layoutWeight(1)
      if (this.execution.status === 'complete') { this.artifacts(linuxArtifacts(this.execution.output)) }
      if (this.writable && (this.manual || this.served) && this.execution.status === 'failed') {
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
  private unsubscribe?: () => void;
  onEdit: (script: LinuxScript) => void = () => {};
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
    const queued = linuxRuntime.snapshot().queued;
    if (this.queued.length || queued.length) { this.queued = queued; }
  }

  private queuedRun(run: ManualRun): boolean {
    return this.queued.some((task: LinuxTask) => task.threadId === run.threadId && task.callId === run.execution.call.id);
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
      else { this.getUIContext().getPromptAction().showToast({ message: (error as Error).message }); }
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

  private manualLabel(run: ManualRun): string {
    const time = new Date(run.startedAt);
    const stamp = [time.getHours(), time.getMinutes(), time.getSeconds()].map((v: number) => String(v).padStart(2, '0')).join(':');
    return (run.web ? t('Web 应用') : t('手动运行')) + ' · ' + stamp;
  }

  @Builder
  private recordRow(command: string, status: string, owner: string, id: string,
    callId: string, open: () => void, run?: ManualRun) {
    Button() {
      Row({ space: Space.md }) {
        LinuxComputerIcon({ status: status, iconSize: 38 })
        Column({ space: 5 }) {
          Text(run?.path || (run?.web ? t('Web 应用') : commandPreview(command) || t('运行 Linux 脚本')))
            .fontFamily('monospace').fontSize(14).fontColor($r('app.color.text_primary'))
            .maxLines(1).ellipsisMode(run?.path ? EllipsisMode.CENTER : EllipsisMode.END)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(run?.path ? owner : linuxLanguage(commandFrom(command)) + ' · ' + owner)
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
          if (run?.elapsedMs !== undefined) {
            Text(linuxDuration(run.elapsedMs))
              .fontSize(11).fontColor($r('app.color.text_secondary'))
          }
        }
        if (!this.split) { Chevron({ pointing: 'right', subtle: true }) }
      }.width('100%')
    }.id(id).type(ButtonType.Normal).padding(12)
      .backgroundColor(this.desk.selected?.call.id === callId ? this.appearance.accentTint : $r('app.color.surface'))
      .border({ width: 1, radius: Radius.lg, color: this.desk.selected?.call.id === callId ? this.appearance.accentOutline : Color.Transparent })
      .accessibilitySelected(this.desk.selected?.call.id === callId)
      .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null).onClick(open)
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
      ForEach(this.desk.recentRuns(), (run: ManualRun) => {
        ListItem() {
          this.recordRow(run.execution.call.function.arguments, this.queuedRun(run) ? 'queued' : run.execution.status, this.manualLabel(run),
            'linux-history-' + run.execution.call.id, run.execution.call.id, () => this.desk.inspectRun(run.execution.call.id), run)
        }
      }, (run: ManualRun) => run.execution.call.id + ':' + run.execution.status + ':' + this.queuedRun(run))
      ForEach(linuxRecords(this.thread.records), (record: LinuxRecord) => {
        ListItem() {
          this.recordRow(record.execution.call.function.arguments, record.execution.status, t('助手'),
            'linux-history-' + record.id, record.execution.call.id, () => this.desk.select(this.thread, record))
        }
      }, (record: LinuxRecord) => record.id + ':' + record.execution.call.id + ':' + record.execution.status)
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
          TaskDetail({ execution: execution, threadId: this.thread.id, onFile: this.onFile, showBack: !this.split && (this.tabbed || this.sheet),
            canAsk: this.canAsk, writable: this.writable, onFocusChange: this.onFocusChange,
            onPackages: (manager: string) => this.desk.openPackages(manager),
            onEdit: (script: LinuxScript) => {
              const run = this.desk.selectedRun;
              const restart = run?.web && script.section === 'web';
              const filesOpen = script.filesOpen;
              const draft = this.desk.script.sameJob(script) ? this.desk.script : script;
              draft.showCode();
              draft.filesOpen = filesOpen;
              if (run?.web) {
                draft.webExample = draft.language !== 'tsx';
                if (restart) {
                  // Only retain port numbers. LAN access always needs fresh consent.
                  draft.webHost = String(run.hostPort ?? 8080);
                  draft.webGuest = String(run.guestPort ?? 8000);
                  draft.section = 'web';
                }
              }
              this.onEdit(draft);
            },
            onExport: (script: LinuxScript) => this.run(script, undefined, execution),
            onRun: (script: LinuxScript) => this.run(script), onAsk: this.onAsk,
            manual: this.desk.selectedRun?.web === false, served: this.desk.selectedRun?.web === true,
            scriptPath: this.desk.selectedRun?.path || '',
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
      Stack() {
        if (this.desk.tab === 'terminal') {
          LinuxConsolePanel({ active: this.active, onManage: this.onManage, onFocusChange: this.onFocusChange,
            onOpenPackages: () => this.desk.openPackages(),
            canAsk: this.canAsk, onAsk: this.onAsk, allowControl: this.writable, threadId: this.thread.id })
        } else if (this.desk.tab === 'script') {
          ForEach([this.desk.script], (script: LinuxScript) => {
            LinuxScriptEditor({ script: script, packages: this.desk.packages, split: this.split, threadId: this.thread.id, workspaceId: this.workspaceId, project: this.project, writable: this.writable, enabledRuntime: this.enabledRuntime, canAsk: this.canAsk,
              showBack: this.tabbed || this.sheet, onListInputs: this.onListInputs, onReadManifest: this.onReadManifest,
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
