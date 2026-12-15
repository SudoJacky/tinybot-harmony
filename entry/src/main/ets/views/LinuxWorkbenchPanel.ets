import { LinuxWebOptions } from '../services/LinuxWeb';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { IS_PC } from '../common/DeviceForm';
import { LinuxComputerIcon } from '../common/LinuxComputerIcon';
import { Btn, Font, Motion, Radius, Space, Styles } from '../common/Theme';
import { IconButton } from '../common/Widgets';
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
import { LinuxRecord, LinuxWorkbenchState, ManualRun, commandFrom, commandPreview, linuxArtifacts, linuxMappings, linuxReceiptQuote, linuxRecords } from '../viewmodel/LinuxWorkbenchState';
import { LinuxConsolePanel } from './LinuxConsolePanel';
import { LinuxToolSheet } from './LinuxToolRow';

@Component
struct TaskDetail {
  @ObjectLink execution: ToolExecutionViewModel;
  @Prop threadId: string = '';
  @Prop canAsk: boolean = false;
  @Prop writable: boolean = false;
  @Prop manual: boolean = false;
  onEdit: (script: LinuxScript) => void = () => {};
  onRun: (script: LinuxScript) => void = () => {};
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
    return this.execution.status === 'running' && task !== undefined && task.threadId === this.threadId &&
      task.callId === this.execution.call.id;
  }

  private queuePosition(): number { return this.runtime.queued.findIndex((item) => this.matches(item)); }

  private task(): LinuxTask | undefined {
    return this.matches(this.runtime.running) ? this.runtime.running : this.runtime.queued[this.queuePosition()];
  }

  private status(): string {
    if (this.matches(this.runtime.running) && this.runtime.running?.web && !this.runtime.stopping) {
      return this.runtime.webAddress ? t('Web 应用运行中') : t('正在启动 Web 应用');
    }
    if (this.queuePosition() >= 0) { return t('排队中 · 第 {0} 项', [this.queuePosition() + 1]); }
    if (this.matches(this.runtime.running) && this.runtime.stopping) { return t('正在停止任务'); }
    if (this.execution.status === 'running' && this.execution.linuxTranscript === undefined) { return toolStatusLabel('pending'); }
    return toolStatusLabel(this.execution.status);
  }

  private useScript(repeat: boolean): void {
    try {
      const script = LinuxScript.fromCommand(commandFrom(this.execution.call.function.arguments));
      if (repeat && this.manual) { this.onRun(script); }
      else { this.onEdit(script); }
    } catch (error) {
      this.getUIContext().getPromptAction().showToast({ message: (error as Error).message, systemMaterial: this.appearance.surface });
    }
  }

  @Builder
  private fileChip(file: LinuxFile) {
    Button() {
      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.doc')).fontSize(17).fontColor([this.appearance.accent])
        Text(file.path).fontFamily(this.appearance.fontFamily).fontSize(Font.small).fontColor($r('app.color.text_primary'))
          .constraintSize({ maxWidth: 180 }).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(storageSize(file.bytes)).fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
      }
    }.id('linux-file-' + file.path).type(ButtonType.Normal).height(IS_PC ? 34 : 44).padding({ left: 12, right: 12 })
      .borderRadius(Radius.md).backgroundColor($r('app.color.surface')).border({ width: 0.5, color: $r('app.color.divider') })
      .accessibilityText(t('打开') + ' ' + file.path).onClick(() => this.onFile(file.path))
  }

  build() {
    Column({ space: Space.sm }) {
      Row({ space: 6 }) {
        IconButton({ chevron: 'left', label: t('执行记录'), compId: 'linux-tasks-back', diameter: IS_PC ? 32 : 44, onTap: this.onBack })
        LinuxComputerIcon({ status: this.execution.status, iconSize: 32 })
        Text(this.status()).fontFamily(this.appearance.fontFamily).fontSize(Font.small).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary')).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.canAsk) {
          IconButton({ icon: $r('sys.symbol.text_bubble_left_2'), iconSize: 17, label: t('请助手分析结果'),
            compId: 'linux-task-ask', diameter: IS_PC ? 32 : 42, onTap: () => this.onAsk(linuxReceiptQuote(this.execution)) })
        }
        if (this.task()) {
          Button(this.queuePosition() >= 0 ? t('取消排队') : t('停止')).id('linux-task-stop')
            .type(ButtonType.Normal).attributeModifier(Styles.ghost).borderRadius(Radius.sm).fontColor($r('app.color.danger'))
            .height(IS_PC ? 32 : 44).padding({ left: 12, right: 12 })
            .enabled(!this.matches(this.runtime.running) || !this.runtime.stopping)
            .onClick(() => {
              const task = this.task();
              if (task) { linuxRuntime.stop(task.id); }
            })
        } else if (this.writable && this.execution.status !== 'running' && commandFrom(this.execution.call.function.arguments).source) {
          IconButton({ icon: $r('sys.symbol.square_and_pencil'), iconSize: 17, label: t('编辑脚本'),
            compId: 'linux-task-edit', diameter: IS_PC ? 32 : 42, onTap: () => this.useScript(false) })
          if (this.manual) {
            IconButton({ icon: $r('sys.symbol.arrow_clockwise'), label: t('重新运行'), iconSize: 17,
              fill: this.appearance.accentContainer, tint: this.appearance.onAccentContainer,
              compId: 'linux-task-repeat', diameter: IS_PC ? 32 : 42, onTap: () => this.useScript(true) })
          }
        }
      }.width('100%')
      if (this.matches(this.runtime.running) && this.runtime.webAddress) {
        LinuxWebLink({ url: this.runtime.webAddress })
      }
      LinuxToolSheet({ argumentsText: this.execution.call.function.arguments, output: this.execution.output,
        status: this.execution.status, transcript: this.execution.linuxTranscript || '', embedded: true }).layoutWeight(1)
      if (this.execution.status !== 'complete' && linuxMappings(commandFrom(this.execution.call.function.arguments)).length) {
        Scroll() {
          Text(linuxMappings(commandFrom(this.execution.call.function.arguments)).join('    ·    '))
            .fontFamily('monospace').fontSize(12).fontColor($r('app.color.text_secondary')).copyOption(CopyOptions.LocalDevice)
        }.id('linux-task-mappings').scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).width('100%').align(Alignment.Start)
      }
      if (this.execution.status === 'complete' && linuxArtifacts(this.execution.output).length) {
        Scroll() {
          Row({ space: Space.sm }) {
            ForEach(linuxArtifacts(this.execution.output), (file: LinuxFile) => {
              this.fileChip(file)
            }, (file: LinuxFile) => file.path)
          }
        }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).width('100%').align(Alignment.Start)
      }
    }.width('100%').height('100%').padding({ left: Space.md, right: Space.md, bottom: Space.md })
  }
}

@Component
export struct LinuxWorkbenchPanel {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink @Watch('deskChanged') desk: LinuxWorkbenchState;
  @State private panelShift: number = 0;
  private lastPage: string = '';
  @ObjectLink @Watch('threadChanged') thread: ThreadViewModel;
  @Prop project: boolean = false;
  @Prop @Watch('threadChanged') workspaceId: string = '';
  @Prop writable: boolean = false;
  @Prop canAsk: boolean = false;
  @State private enabledRuntime: boolean = linuxRuntime.toolEnabled;
  private unsubscribe?: () => void;
  onEdit: (script: LinuxScript) => void = () => {};
  onSave: () => void = () => {};
  onRun: (script: LinuxScript, web?: LinuxWebOptions) => void = () => {};
  onAsk: (text: string) => void = () => {};
  @Prop active: boolean = false;
  @Prop tabbed: boolean = false;
  @Prop sheet: boolean = false;
  onFocusChange: (focused: boolean) => void = () => {};
  @State private hovered: string = '';
  onBack: () => void = () => {};
  onManage: () => void = () => {};
  onFile: (path: string) => void = () => {};

  aboutToAppear(): void {
    this.threadChanged();
    this.lastPage = this.pageKey();
    this.enabledRuntime = linuxRuntime.toolEnabled;
    this.unsubscribe = linuxRuntime.subscribe(() => { this.enabledRuntime = linuxRuntime.toolEnabled; });
  }

  aboutToDisappear(): void { this.unsubscribe?.(); }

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

  private threadChanged(): void { this.desk.bind(this.thread.id, this.workspaceId); }

  @Builder
  private tab(id: string, title: string) {
    Button(title).id('linux-tab-' + id).type(ButtonType.Normal)
      .height(IS_PC ? 32 : 42).padding({ left: this.tabbed ? 12 : 8, right: this.tabbed ? 12 : 8 })
      .fontSize(Font.small).fontFamily(this.appearance.fontFamily).fontWeight(this.desk.tab === id ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(this.desk.tab === id ? this.appearance.accent : $r('app.color.text_secondary'))
      .backgroundColor(this.desk.tab === id ? this.appearance.accentContainer :
        this.hovered === id ? $r('app.color.surface_variant') : Color.Transparent)
      .borderRadius(Radius.md).accessibilitySelected(this.desk.tab === id)
      .animation(this.appearance.effectStrength > 0 ? { duration: Motion.fast, curve: Motion.standard } : null)
      .onHover((inside) => { this.hovered = inside ? id : ''; })
      .onClick(() => {
        if (this.desk.tab === 'tasks' && id === 'tasks') { this.desk.inspect(this.thread.id); }
        else { this.desk.tab = id; }
      })
  }

  @Builder
  private header() {
    Row({ space: 4 }) {
      if (!this.tabbed) {
        IconButton({ chevron: this.sheet ? 'down' : 'left', label: t('返回'), compId: 'linux-console-back',
          diameter: IS_PC ? 32 : 44, onTap: this.onBack })
      }
      Scroll() {
        Row({ space: 4 }) {
          this.tab('terminal', t('终端'))
          this.tab('script', t('脚本'))
          this.tab('tasks', t('任务'))
        }
      }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).layoutWeight(1).align(Alignment.Start)
      IconButton({ animatedIcon: 'folder', iconSize: 18, diameter: IS_PC ? 32 : 44, label: t('工作区文件'),
        compId: 'linux-open-files', onTap: () => this.onFile('') })
      IconButton({ icon: $r('sys.symbol.gearshape'), iconSize: 18, diameter: IS_PC ? 32 : 44, label: t('沙盒管理'),
        compId: 'linux-open-settings', onTap: this.onManage })
    }.width('100%').height(IS_PC ? 44 : 54).padding({ left: Space.sm, right: Space.sm })
  }

  private manualLabel(startedAt: number): string {
    const time = new Date(startedAt);
    return t('手动运行') + ' · ' + String(time.getHours()).padStart(2, '0') + ':' + String(time.getMinutes()).padStart(2, '0');
  }

  @Builder
  private recordRow(command: string, status: string, owner: string, id: string, open: () => void) {
    Button() {
      Row({ space: 12 }) {
        LinuxComputerIcon({ status: status, iconSize: 34 })
        Column({ space: 3 }) {
          Text(commandPreview(command) || t('运行 Linux 脚本'))
            .fontFamily('monospace').fontSize(13).fontColor($r('app.color.text_primary'))
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(owner + '  ·  ' + (commandFrom(command).language === 'python' ? 'Python' : 'Shell') + '  ·  ' + toolStatusLabel(status))
            .fontFamily(this.appearance.fontFamily).fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      }.width('100%')
    }.id(id).type(ButtonType.Normal).backgroundColor($r('app.color.surface')).padding(12).borderRadius(Radius.md)
      .clickEffect(this.appearance.effectStrength > 0 ? Motion.pressSmall : null).onClick(open)
  }

  @Builder
  private history() {
    if (this.desk.selected && this.desk.threadId === this.thread.id) {
      ForEach([this.desk.selected], (execution: ToolExecutionViewModel) => {
        TaskDetail({ execution: execution, threadId: this.thread.id, onFile: this.onFile,
          canAsk: this.canAsk, writable: this.writable,
          onEdit: (script: LinuxScript) => this.onEdit(this.desk.script.sameJob(script) ? this.desk.script : script),
          onRun: this.onRun, onAsk: this.onAsk,
          manual: this.desk.recentRuns().some((run: ManualRun) => !run.web && run.execution.call.id === execution.call.id),
          onBack: () => this.desk.inspect(this.thread.id) })
      }, () => this.thread.id + '-' + this.desk.revision)
    } else if (this.thread.activeLinux || this.desk.recentRuns().length || linuxRecords(this.thread.records).length) {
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
            this.recordRow(run.execution.call.function.arguments, run.execution.status, this.manualLabel(run.startedAt),
              'linux-history-' + run.execution.call.id, () => this.desk.inspect(this.thread.id, run.execution))
          }
        }, (run: ManualRun) => run.execution.call.id + ':' + run.execution.status)
        ForEach(linuxRecords(this.thread.records), (record: LinuxRecord) => {
          ListItem() {
            this.recordRow(record.execution.call.function.arguments, record.execution.status, t('助手'),
              'linux-history-' + record.id, () => this.desk.select(this.thread, record))
          }
        }, (record: LinuxRecord) => record.id + ':' + record.execution.call.id + ':' + record.execution.status)
      }.id('linux-recent').width('100%').height('100%').padding(Space.md).scrollBar(BarState.Auto)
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
            canAsk: this.canAsk, onAsk: this.onAsk, allowControl: this.writable, threadId: this.thread.id })
        } else if (this.desk.tab === 'script') {
          ForEach([this.desk.script], (script: LinuxScript) => {
            LinuxScriptEditor({ script: script, threadId: this.thread.id, workspaceId: this.workspaceId, project: this.project, writable: this.writable, enabledRuntime: this.enabledRuntime, canAsk: this.canAsk,
              onNew: () => this.onEdit(new LinuxScript()), onRun: (web?: LinuxWebOptions) => this.onRun(script, web), onSave: this.onSave,
              onManage: this.onManage, onAsk: this.onAsk, onFocusChange: this.onFocusChange })
          }, () => this.thread.id + '-' + this.desk.revision)
        } else {
          this.history()
        }
      }.width('100%').layoutWeight(1)
        .opacity(1 - this.panelShift * 0.22).translate({ y: this.panelShift * (IS_PC ? 3 : 5) })
    }.width('100%').height('100%').backgroundColor($r('app.color.console_canvas'))
  }
}
