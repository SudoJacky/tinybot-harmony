import { pasteboard } from '@kit.BasicServicesKit';
import { LinuxComputerIcon } from '../common/LinuxComputerIcon';
import { webview } from '@kit.ArkWeb';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { Chevron } from '../common/Chevron';
import { LinuxResult, commandFrom, commandPreview, linuxInvocation, linuxLanguage, linuxRunDetails, resultFrom } from '../viewmodel/LinuxWorkbenchState';
import { LinuxInk, LinuxSource } from './LinuxSource';
import { IS_PC } from '../common/DeviceForm';
import { Motion, Radius, Space } from '../common/Theme';
import { IconButton } from '../common/Widgets';
import { ThreadViewModel, ToolExecutionViewModel } from '../viewmodel/SessionViewModels';
import { getLocale, t } from '../model/I18n';
import { toolStatusLabel } from '../model/ToolPresentation';

const PAGE = 'resource://rawfile/linux-console/transcript.html';

@Component
export struct LinuxToolSheet {
  @Prop embedded: boolean = false;
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop argumentsText: string = '';
  @Prop scriptPath: string = '';
  @Prop waitingMessage: string = '';
  @Prop @Watch('receiptChanged') output: string = '';
  @Prop @Watch('renderTerminal') transcript: string = '';
  @Prop status: string = '';
  onFocusChange: (focused: boolean) => void = () => {};
  onClose: () => void = () => {};
  @State private page: string = 'output';
  private language: string = '';
  private caption: string = '';
  private source: string = '';
  private details: string = '';
  @State private result: LinuxResult = {};
  @State private webError: string = '';
  private controller: webview.WebviewController = new webview.WebviewController();
  @State private ready: boolean = false;
  private sent: string = '';

  aboutToAppear(): void {
    this.result = resultFrom(this.output);
    const command = commandFrom(this.argumentsText);
    this.language = command.language === 'python' ? 'python' : 'sh';
    this.source = typeof command.source === 'string' ? command.source : '';
    this.details = linuxRunDetails(this.argumentsText);
    const reference = this.source ? '' : commandPreview(this.argumentsText);
    this.caption = this.source ? linuxLanguage(command) + ' · ' + (command.session === 'terminal' ? t('终端') : t('独立任务')) :
      linuxInvocation(command) + (reference ? ' · ' + reference : '');
  }
  aboutToDisappear(): void { this.ready = false; this.onFocusChange(false); }

  private receiptChanged(): void {
    this.result = resultFrom(this.output);
    this.renderTerminal();
  }

  private errorText(): string {
    if (typeof this.result.error !== 'string') { return ''; }
    // A numeric exit already has a localized status and the command's own stderr.
    if (typeof this.result.exitCode === 'number' && this.result.error === 'Tool execution failed') { return ''; }
    return this.result.error;
  }

  private terminalOutput(): string {
    if (this.transcript) { return this.transcript; }
    const out = typeof this.result.stdout === 'string' ? this.result.stdout : '';
    const err = typeof this.result.stderr === 'string' ? this.result.stderr : '';
    return out + (out && err && !out.endsWith('\n') ? '\n' : '') + err;
  }

  private renderTerminal(): void {
    if (!this.ready) { return; }
    const body = this.terminalOutput();
    if (body === this.sent) { return; }
    const append = body.startsWith(this.sent);
    this.evaluate((append ? 'append' : 'replace') + '(' + JSON.stringify(append ? body.slice(this.sent.length) : body) + ')');
    this.sent = body;
  }

  private evaluate(command: string): void {
    this.controller.runJavaScript('window.transcript.' + command).catch((error: Error) => { this.webError = error.message; });
  }

  private loaded(): void {
    if (this.ready) { return; }
    const ui = this.getUIContext();
    const fontSize = Math.round(ui.px2vp(ui.fp2px(14)));
    this.evaluate('configure(' + JSON.stringify(t('输出')) + ',' + JSON.stringify(getLocale()) + ',' +
      JSON.stringify(t('回到最新输出')) + ',' + JSON.stringify(t('查找输出')) + ',' + fontSize + ')');
    this.ready = true;
    this.sent = '';
    this.renderTerminal();
  }

  private copyLabel(): string {
    if (this.page === 'code') { return t('复制代码'); }
    return this.page === 'details' ? t('复制详情') : t('复制输出');
  }

  private async copyRecord(mode: string = this.page): Promise<void> {
    const prompt = this.getUIContext().getPromptAction();
    try {
      let text = mode === 'code' ? this.source : mode === 'raw' ? this.argumentsText : this.details;
      if (mode === 'all' || mode === 'output') {
        const output = this.webError ? this.terminalOutput() :
          JSON.parse(await this.controller.runJavaScript('window.transcript.text()')) as string;
        const parts = mode === 'all' ? [this.caption, this.source, this.details, output] : [output];
        if (this.errorText()) { parts.push(this.errorText()); }
        if (mode === 'all') {
          if (this.result.truncated) { parts.push(t('输出已截断')); }
          parts.push(typeof this.result.exitCode === 'number' ? t('退出码 {0}', [this.result.exitCode]) : toolStatusLabel(this.status));
        }
        text = parts.filter((part: string) => !!part).join('\n\n');
      }
      if (!text) { prompt.showToast({ message: t('当前屏幕没有可复制的文本。') }); return; }
      await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text));
      prompt.showToast({ message: t('已复制') });
    } catch (error) {
      prompt.showToast({ message: t('复制失败：') + (error as Error).message });
    }
  }

  @Builder
  private copyMenu() {
    Menu() {
      MenuItem({ content: t('复制完整记录') }).id('linux-receipt-copy-all').enabled(this.ready || !!this.webError)
        .onClick(() => this.copyRecord('all'))
      if (this.argumentsText) {
        MenuItem({ content: t('复制原始调用参数') }).id('linux-receipt-copy-arguments').onClick(() => this.copyRecord('raw'))
      }
    }
  }

  @Builder
  private mode(id: string, title: string) {
    Button(title).id('linux-receipt-' + id).type(ButtonType.Normal).fontFamily(this.appearance.fontFamily)
      .backgroundColor(this.page === id ? '#354440' : Color.Transparent)
      .fontColor(this.page === id ? LinuxInk.mint : LinuxInk.muted).height(IS_PC ? 32 : 44)
      .fontSize(13).fontWeight(FontWeight.Medium).padding({ left: 12, right: 12 }).borderRadius(Radius.sm)
      .accessibilitySelected(this.page === id).onClick(() => { this.page = id; })
  }

  @Builder
  private receiptBar() {
    Row({ space: 4 }) {
      Scroll() {
        Row({ space: 2 }) {
          this.mode('output', t('输出'))
          if (this.source) { this.mode('code', t('代码')) }
          if (this.details) { this.mode('details', t('详情')) }
        }
      }.layoutWeight(1).align(Alignment.Start).scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
      if (this.page === 'output' && this.ready && !this.webError && this.terminalOutput()) {
        IconButton({ icon: $r('sys.symbol.magnifyingglass'), label: t('查找输出') + (IS_PC ? ' · Ctrl+F' : ''),
          tint: LinuxInk.text, fill: LinuxInk.bar, compId: 'linux-receipt-find', iconSize: 17, diameter: IS_PC ? 32 : 44,
          onTap: () => this.evaluate('find()') })
      }
      IconButton({ icon: $r('sys.symbol.rectangle_on_rectangle'), label: this.copyLabel(), tint: LinuxInk.text, fill: LinuxInk.bar,
        compId: 'linux-receipt-copy', iconSize: 17, diameter: IS_PC ? 32 : 44,
        disabled: this.page === 'output' && ((!this.ready && !this.webError) || (!this.terminalOutput() && !this.errorText())),
        onTap: () => { this.copyRecord(); } })
        .bindContextMenu(this.copyMenu, IS_PC ? ResponseType.RightClick : ResponseType.LongPress,
          { systemMaterial: this.appearance.menu, mask: false })
    }.width('100%').padding({ left: 6, right: 4, top: 4, bottom: 4 }).backgroundColor(LinuxInk.bar)
  }

  @Builder
  private outputStatus() {
    if (this.webError || this.errorText() || this.result.truncated) {
      Scroll() {
        Text([this.webError, this.errorText(), this.result.truncated ? t('输出已截断') : ''].filter((s: string) => !!s).join('\n'))
          .fontSize(13).lineHeight(20).fontFamily(this.appearance.fontFamily).fontColor(this.status === 'failed' || this.webError ?
            '#FFB4AB' : '#F4CF8D').width('100%').copyOption(CopyOptions.LocalDevice)
      }.id('linux-receipt-notice').width('100%').constraintSize({ maxHeight: '30%' })
        .padding({ left: 14, right: 14, top: 10, bottom: 10 }).backgroundColor('#302B29')
    }
  }

  @Builder
  private placeholder() {
    if (!this.ready && this.terminalOutput()) {
      LoadingProgress().width(18).height(18).color(LinuxInk.mint).margin(Space.md).hitTestBehavior(HitTestMode.None)
    } else if (!this.terminalOutput() && !this.errorText() && !this.webError) {
      Row({ space: Space.sm }) {
        if (this.status === 'running' || this.status === 'pending') {
          LoadingProgress().width(16).height(16).color(LinuxInk.mint)
        }
        Text(this.status === 'complete' ? t('命令没有输出') :
          this.status === 'running' ? this.waitingMessage || t('等待输出') : toolStatusLabel(this.status))
          .fontFamily(this.appearance.fontFamily).fontSize(13).fontColor(LinuxInk.muted)
      }.padding(Space.md).hitTestBehavior(HitTestMode.None)
    }
  }

  build() {
    Column({ space: 10 }) {
      if (!this.embedded) {
        Row({ space: 10 }) {
          LinuxComputerIcon({ status: this.status, iconSize: 64 })
          Text(t('Tinybot 的电脑')).id('linux-receipt-title').fontFamily(this.appearance.fontFamily)
            .fontSize(21).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary')).layoutWeight(1)
            .accessibilityDescription(t('只读') + ' · ' + toolStatusLabel(this.status))
          IconButton({ icon: $r('sys.symbol.xmark'), label: t('关闭'), compId: 'linux-receipt-close', onTap: this.onClose })
        }.width('100%')
      }
      Column() {
        this.receiptBar()
        Divider().color(LinuxInk.edge).strokeWidth(0.5)
        if (this.page === 'output') { this.outputStatus() }
        Stack({ alignContent: Alignment.TopStart }) {
          Web({ src: PAGE, controller: this.controller })
            .id('linux-receipt-terminal').width('100%').height('100%').backgroundColor(LinuxInk.canvas)
            .onFocus(() => this.onFocusChange(true)).onBlur(() => this.onFocusChange(false))
            .javaScriptAccess(true).domStorageAccess(false).fileAccess(false).onlineImageAccess(false)
            .blockNetwork(true).multiWindowAccess(false)
            .onLoadIntercept((event) => event.data.isMainFrame() && (this.ready || event.data.getRequestUrl() !== PAGE))
            .onPageEnd(() => this.loaded()).onPermissionRequest((event) => event.request.deny())
            .onErrorReceive((event) => { this.webError = event.error.getErrorInfo(); })
            .onRenderExited(() => { this.ready = false; this.webError = t('终端界面已退出，请重新打开。'); })
            .visibility(this.webError || this.page !== 'output' ? Visibility.Hidden : Visibility.Visible)
          if (this.page === 'code') {
            LinuxSource({ source: this.source, language: this.language })
          } else if (this.page === 'details' || this.webError) {
            Scroll() {
              Text(this.page === 'details' ? this.details : this.terminalOutput())
                .id('linux-task-mappings').width('100%').fontFamily('monospace')
                .fontSize(13).lineHeight(21).fontColor(LinuxInk.text).copyOption(CopyOptions.LocalDevice)
            }.width('100%').height('100%').padding(14).align(Alignment.TopStart)
          } else {
            this.placeholder()
          }
        }.width('100%').layoutWeight(1)
        Divider().color(LinuxInk.edge).strokeWidth(0.5)
        Row({ space: Space.sm }) {
          Text(this.scriptPath || this.caption).fontFamily(this.scriptPath ? 'monospace' : this.appearance.fontFamily)
            .fontSize(12).fontColor(LinuxInk.muted).maxLines(1).ellipsisMode(EllipsisMode.CENTER)
            .textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1).bindTips(this.scriptPath || this.caption, { appearingTime: 450 })
          if (typeof this.result.exitCode === 'number') {
            Text(t('退出码 {0}', [this.result.exitCode as number])).id('linux-receipt-exit')
              .fontSize(12).fontFamily('monospace').fontColor(this.result.exitCode === 0 ? LinuxInk.mint : '#FFB4AB')
          }
        }.width('100%').height(36).padding({ left: 14, right: 14 }).backgroundColor(LinuxInk.bar)
      }.width('100%').layoutWeight(1).backgroundColor(LinuxInk.canvas).borderRadius(Radius.lg).clip(true)
    }.width('100%').height('100%').alignItems(HorizontalAlign.Start)
      .padding(this.embedded ? 0 : { left: 16, right: 16, top: 6, bottom: 20 })
  }
}

@Component
export struct LinuxToolRow {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop argumentsText: string = '';
  @Prop output: string = '';
  @Prop status: string = '';
  @Prop transcript: string | undefined = undefined;
  rowId: string = '';
  onOpen?: () => void;
  onInspect: () => void = () => {};
  @State private open: boolean = false;
  @State private preview: string = '';
  @State private title: string = '';

  aboutToAppear(): void {
    this.preview = commandPreview(this.argumentsText);
    this.title = linuxInvocation(commandFrom(this.argumentsText));
  }

  private computerStatus(): string {
    return this.status === 'running' && this.transcript === undefined ? 'pending' : this.status;
  }

  @Builder
  private sheet() {
    LinuxToolSheet({ argumentsText: this.argumentsText, output: this.output, status: this.computerStatus(),
      transcript: this.transcript || '', onClose: () => { this.open = false; } })
  }

  build() {
    Button() {
      Row({ space: 8 }) {
        LinuxComputerIcon({ status: this.computerStatus(), iconSize: 32 })
        Column({ space: 3 }) {
          Text(this.title).fontFamily(this.appearance.fontFamily).fontSize(13).fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.preview) {
            Text(this.preview).fontFamily('monospace').fontSize(12).maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor($r('app.color.text_secondary'))
          }
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        if (this.status === 'running') { LoadingProgress().width(14).height(14).color(this.appearance.accent) }
        Text(toolStatusLabel(this.computerStatus())).fontFamily(this.appearance.fontFamily).fontSize(12)
          .fontColor(this.status === 'failed' ? $r('app.color.danger') : $r('app.color.text_secondary'))
        Chevron({ pointing: 'right', subtle: true })
      }.width('100%')
    }.id(this.rowId).width('100%').constraintSize({ minHeight: 48 }).type(ButtonType.Normal)
      .padding({ top: 5, bottom: 5 }).backgroundColor(Color.Transparent).borderRadius(Radius.sm)
      .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
      .accessibilityText([this.title, this.preview, toolStatusLabel(this.computerStatus())].join(' · '))
      .onClick(() => {
        this.onInspect();
        if (this.onOpen) { this.onOpen(); } else { this.open = true; }
      })
      .bindSheet($$this.open, this.sheet(), { radius: Radius.sheet, preferType: SheetType.BOTTOM,
        height: '90%', dragBar: true, showClose: false, backgroundColor: $r('app.color.page_background') })
  }
}

@Component
struct ComposerLinuxSheet {
  @ObjectLink execution: ToolExecutionViewModel;
  onClose: () => void = () => {};

  build() {
    LinuxToolSheet({ argumentsText: this.execution.call.function.arguments, output: this.execution.output,
      status: this.execution.status, transcript: this.execution.linuxTranscript || '', onClose: this.onClose })
  }
}

@Component
export struct ComposerLinuxCard {
  onOpen?: (execution: ToolExecutionViewModel) => void;
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink thread: ThreadViewModel;
  @State private open: boolean = false;
  @State private selected: ToolExecutionViewModel | undefined = undefined;

  @Builder
  private sheet() {
    if (this.selected) {
      ComposerLinuxSheet({ execution: this.selected, onClose: () => { this.open = false; } })
    }
  }

  build() {
    if (this.thread.activeLinux || (this.open && this.selected)) {
      Stack() {
        if (this.thread.activeLinux) {
          Button() {
            Row({ space: 8 }) {
              LinuxComputerIcon({ status: this.thread.activeLinux.linuxTranscript === undefined ? 'pending' : 'running',
                iconSize: 32 })
              Text(linuxInvocation(commandFrom(this.thread.activeLinux.call.function.arguments))).fontFamily(this.appearance.fontFamily).fontSize(14)
                .fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary')).layoutWeight(1)
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(toolStatusLabel(this.thread.activeLinux.linuxTranscript === undefined ? 'pending' : 'running'))
                .fontSize(12).fontColor($r('app.color.text_secondary'))
              Chevron({ pointing: 'right', tint: $r('app.color.text_secondary') })
            }.width('100%').constraintSize({ minHeight: 44 }).padding({ left: 12, right: 12, top: 3, bottom: 3 })
          }.id('composer-linux-computer').width('100%').type(ButtonType.Normal).padding(0)
            .backgroundColor(this.appearance.accentTint).borderRadius(12)
            .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
            .onClick(() => {
              if (this.thread.activeLinux) {
                if (this.onOpen) { this.onOpen(this.thread.activeLinux); }
                else { this.selected = this.thread.activeLinux; this.open = true; }
              }
            })
        }
      }.width('100%')
        .bindSheet($$this.open, this.sheet(), { radius: Radius.sheet, preferType: SheetType.BOTTOM,
          height: '90%', dragBar: true, showClose: false, backgroundColor: $r('app.color.page_background'),
          onDisappear: () => { if (!this.open) { this.selected = undefined; } } })
    }
  }
}
