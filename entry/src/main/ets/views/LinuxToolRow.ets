import { pasteboard } from '@kit.BasicServicesKit';
import { LinuxComputerIcon } from '../common/LinuxComputerIcon';
import { webview } from '@kit.ArkWeb';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { Chevron } from '../common/Chevron';
import { Radius } from '../common/Theme';
import { IconButton } from '../common/Widgets';
import { ThreadViewModel, ToolExecutionViewModel } from '../viewmodel/SessionViewModels';
import { t } from '../model/I18n';
import { toolStatusLabel, toolTitle } from '../model/ToolPresentation';

const PAGE = 'resource://rawfile/linux-console/transcript.html';
const SURFACE = '#1C1E20';

interface LinuxCommand { language?: string; source?: string; }
interface LinuxResult { exitCode?: number; stdout?: string; stderr?: string; truncated?: boolean; error?: string; }

function commandFrom(text: string): LinuxCommand {
  try { return (JSON.parse(text) as LinuxCommand) || {}; } catch (_) { return {}; }
}

function commandPreview(text: string): string {
  const source = commandFrom(text).source;
  return typeof source === 'string' ? source.trimStart().split('\n', 1)[0] : '';
}

function resultFrom(text: string): LinuxResult {
  if (!text) { return {}; }
  try { return (JSON.parse(text) as LinuxResult) || {}; } catch (_) { return { error: text }; }
}

@Component
struct LinuxToolSheet {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop argumentsText: string = '';
  @Prop @Watch('receiptChanged') output: string = '';
  @Prop @Watch('renderTerminal') transcript: string = '';
  @Prop status: string = '';
  onClose: () => void = () => {};
  @State private language: string = '';
  @State private result: LinuxResult = {};
  @State private webError: string = '';
  private controller: webview.WebviewController = new webview.WebviewController();
  @State private ready: boolean = false;
  private sent: string = '';

  aboutToAppear(): void {
    this.result = resultFrom(this.output);
    this.language = commandFrom(this.argumentsText).language === 'python' ? 'Python' : 'Shell';
  }
  aboutToDisappear(): void { this.ready = false; }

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
    this.controller.runJavaScript('window.transcript.' + (append ? 'append' : 'replace') +
      '(' + JSON.stringify(append ? body.slice(this.sent.length) : body) + ')')
      .catch((error: Error) => { this.webError = error.message; });
    this.sent = body;
  }

  private loaded(): void {
    if (this.ready) { return; }
    const command = commandFrom(this.argumentsText);
    this.controller.runJavaScript('window.transcript.start(' + JSON.stringify(typeof command.source === 'string' ?
      command.source : this.argumentsText) + ',' + JSON.stringify(command.language === 'python' ? 'python' : 'sh') + ')')
      .then(() => { this.ready = true; this.sent = ''; this.renderTerminal(); })
      .catch((error: Error) => { this.webError = error.message; });
  }

  private fallbackText(): string {
    return [commandFrom(this.argumentsText).source || this.argumentsText, this.terminalOutput()].join('\n\n');
  }

  private async copyRecord(): Promise<void> {
    const prompt = this.getUIContext().getPromptAction();
    try {
      const text = this.webError ? this.fallbackText() :
        JSON.parse(await this.controller.runJavaScript('window.transcript.text()')) as string;
      if (!text) { prompt.showToast({ message: t('当前屏幕没有可复制的文本。') }); return; }
      await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text));
      prompt.showToast({ message: t('已复制') });
    } catch (error) {
      prompt.showToast({ message: t('复制失败：') + (error as Error).message });
    }
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 10 }) {
        LinuxComputerIcon({ status: this.status, iconSize: 64 })
        Text(t('Tinybot 的电脑')).id('linux-receipt-title').fontFamily(this.appearance.fontFamily)
          .fontSize(21).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary')).layoutWeight(1)
          .accessibilityDescription(t('只读') + ' · ' + toolStatusLabel(this.status))
        IconButton({ icon: $r('sys.symbol.xmark'), label: t('关闭'), compId: 'linux-receipt-close', onTap: this.onClose })
      }.width('100%')
      Column() {
        Row({ space: 8 }) {
          Text(this.language).fontFamily('monospace').fontSize(13).fontColor('#D1DBD7').layoutWeight(1)
          IconButton({ icon: $r('sys.symbol.rectangle_on_rectangle'), label: t('复制'), tint: '#D1DBD7',
            compId: 'linux-receipt-copy', iconSize: 17, disabled: !this.ready && !this.webError,
            onTap: () => { this.copyRecord(); } })
        }.width('100%').padding({ left: 14, right: 2 })
        Divider().color('#39443F').strokeWidth(1)
        Stack() {
          Web({ src: PAGE, controller: this.controller })
            .id('linux-receipt-terminal').width('100%').height('100%').backgroundColor(SURFACE)
            .javaScriptAccess(true).domStorageAccess(false).fileAccess(false).onlineImageAccess(false)
            .blockNetwork(true).multiWindowAccess(false)
            .onLoadIntercept((event) => event.data.isMainFrame() && (this.ready || event.data.getRequestUrl() !== PAGE))
            .onPageEnd(() => this.loaded()).onPermissionRequest((event) => event.request.deny())
            .onErrorReceive((event) => { this.webError = event.error.getErrorInfo(); })
            .onRenderExited(() => { this.ready = false; this.webError = t('终端界面已退出，请重新打开。'); })
            .visibility(this.webError ? Visibility.Hidden : Visibility.Visible)
          if (this.webError) {
            Scroll() {
              Text(this.webError + '\n\n' + this.fallbackText()).width('100%').fontFamily('monospace')
                .fontSize(13).lineHeight(19).fontColor('#E4E9E7').copyOption(CopyOptions.LocalDevice)
            }.width('100%').height('100%').padding(12).align(Alignment.TopStart)
          }
        }.width('100%').layoutWeight(1)
        if (typeof this.result.exitCode === 'number') {
          Divider().color('#39443F').strokeWidth(1)
          Text(t('退出码 {0}', [this.result.exitCode as number])).id('linux-receipt-exit')
            .width('100%').fontSize(12).fontFamily('monospace').fontColor(this.result.exitCode === 0 ? '#A8DBB9' : '#F1AB9F')
            .padding({ left: 14, right: 14, top: 8, bottom: 8 })
        }
      }.width('100%').layoutWeight(1).backgroundColor(SURFACE).borderRadius(14).clip(true)
      if (this.errorText() || this.result.truncated || (this.status === 'complete' && !this.terminalOutput())) {
        Text([this.result.truncated ? t('输出已截断') : '', this.errorText(),
          this.status === 'complete' && !this.terminalOutput() ? t('命令没有输出') : ''].filter((s: string) => !!s).join(' · '))
          .width('100%').fontSize(12).fontColor($r('app.color.text_secondary')).copyOption(CopyOptions.LocalDevice)
      }
    }.width('100%').height('100%').alignItems(HorizontalAlign.Start)
      .padding({ left: 16, right: 16, top: 6, bottom: 20 })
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
  onInspect: () => void = () => {};
  @State private open: boolean = false;
  @State private preview: string = '';

  aboutToAppear(): void {
    this.preview = commandPreview(this.argumentsText);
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
    Row({ space: 8 }) {
      LinuxComputerIcon({ status: this.computerStatus(), iconSize: 28 })
      Text(toolTitle('run_linux')).fontFamily(this.appearance.fontFamily).fontSize(13).maxLines(1)
        .fontColor($r('app.color.text_secondary'))
      Text(this.preview).fontFamily('monospace').fontSize(11).maxLines(1).layoutWeight(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor($r('app.color.text_tertiary'))
      if (this.status === 'running') { LoadingProgress().width(14).height(14).color(this.appearance.accent) }
      Text(toolStatusLabel(this.status)).fontFamily(this.appearance.fontFamily).fontSize(12)
        .fontColor(this.status === 'failed' ? $r('app.color.danger') : $r('app.color.text_tertiary'))
      Chevron({ pointing: 'right', subtle: true })
    }.id(this.rowId).width('100%').constraintSize({ minHeight: 44 })
      .accessibilityText(t('Tinybot 的电脑') + ' · ' + toolTitle('run_linux') + ' · ' + toolStatusLabel(this.status))
      .onClick(() => { this.onInspect(); this.open = true; })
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
              LinuxComputerIcon({ status: 'running', iconSize: 28 })
              Text(t('Tinybot 的电脑')).fontFamily(this.appearance.fontFamily).fontSize(14)
                .fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary')).layoutWeight(1)
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              Chevron({ pointing: 'right', tint: $r('app.color.text_secondary') })
            }.width('100%').constraintSize({ minHeight: 36 }).padding({ left: 12, right: 12, top: 3, bottom: 3 })
          }.id('composer-linux-computer').width('100%').type(ButtonType.Normal).padding(0)
            .backgroundColor($r('app.color.surface_variant')).borderRadius(12)
            .onClick(() => {
              if (this.thread.activeLinux) { this.selected = this.thread.activeLinux; this.open = true; }
            })
        }
      }.width('100%')
        .bindSheet($$this.open, this.sheet(), { radius: Radius.sheet, preferType: SheetType.BOTTOM,
          height: '90%', dragBar: true, showClose: false, backgroundColor: $r('app.color.page_background'),
          onDisappear: () => { if (!this.open) { this.selected = undefined; } } })
    }
  }
}
