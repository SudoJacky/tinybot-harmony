import { showNotice } from '../common/Toast';
import { LengthMetrics } from '@kit.ArkUI';
import { LinuxComputerIcon } from '../common/LinuxComputerIcon';
import { linuxKeyStyle } from '../common/LinuxKeyStyle';
import { KeyCode } from '@kit.InputKit';
import { linuxQuote } from '../viewmodel/LinuxScript';
import { WindowViewport } from '../viewmodel/WindowViewport';
import { common } from '@kit.AbilityKit';
import { webview } from '@kit.ArkWeb';
import { preferences } from '@kit.ArkData';
import { pasteboard } from '@kit.BasicServicesKit';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { IS_PC } from '../common/DeviceForm';
import { Btn, Font, Motion, Radius, Space } from '../common/Theme';
import { noticeBanner, IconButton } from '../common/Widgets';
import { Diagnostics } from '../model/Diagnostics';
import { t } from '../model/I18n';
import { ToolFailure } from '../model/ToolFailure';
import { Cancellation, RunCancelledError } from '../services/Cancellation';
import { linuxRuntime } from '../services/LinuxRuntime';
import { LinuxSerialEvents } from '../services/LinuxSerial';
import { linuxNetworkSwitch } from './LinuxSettingsControls';

type ConsolePhase = 'loading' | 'starting' | 'connected' | 'stopping' | 'stopped' | 'failed';
const TERMINAL_BACKGROUND: string = '#1C1E20';
const TOOLBAR_INK: string = '#F2F0EA';
const FONT_SIZES: number[] = [12, 14, 16];
const CURSOR_STYLES: string[] = ['block', 'bar', 'underline'];

interface TerminalAppearance {
  fontSize: number;
  cursor: string;
  shortcutBar?: boolean;
}
const TERMINAL_PAGE: string = 'resource://rawfile/linux-console/index.html';
const OUTPUT_LIMIT: number = 1024 * 1024;
const BATCH_BYTES: number = 48 * 1024;

class ConsoleBridge {
  private input: (text: string) => void;
  private size: (columns: number, rows: number) => void;
  private copy: (text: string, screen: boolean) => void;
  private quote: (text: string) => void;
  constructor(input: (text: string) => void, size: (columns: number, rows: number) => void,
    copy: (text: string, screen: boolean) => void, quote: (text: string) => void) {
    this.input = input;
    this.size = size;
    this.copy = copy;
    this.quote = quote;
  }
  consoleQuote(text: string): void { this.quote(text); }
  consoleInput(text: string): void { this.input(text); }
  consoleSize(columns: number, rows: number): void { this.size(columns, rows); }
  consoleCopy(text: string, screen: boolean): void { this.copy(text, screen); }
}

@Component
export struct LinuxConsolePanel {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @StorageProp('tinybot.locale') private locale: string = 'zh-CN';
  @Prop @Watch('visibilityChanged') active: boolean = false;
  @State private phase: ConsolePhase = 'loading';
  @State private terminalStyle: TerminalAppearance = { fontSize: 12, cursor: 'block' };
  onFocusChange: (focused: boolean) => void = () => {};
  onManage: () => void = () => {};
  onOpenPackages: () => void = () => {};
  @Prop canAsk: boolean = false;
  @Prop allowControl: boolean = false;
  @Prop threadId: string = '';
  onAsk: (text: string) => void = () => {};
  private quoteThread: string = '';
  @State private sandboxEnabled: boolean = linuxRuntime.snapshot().settings.enabled;
  @State private running: boolean = false;
  @State private terminalInUse: boolean = false;
  @State private hardware: boolean = IS_PC;
  @State private barWidth: number = 360;
  @State private viewport: WindowViewport = new WindowViewport();
  @State private online: boolean = false;
  @State private networkLocked: boolean = true;
  @State private packageCommands: boolean = false;
  @State private networkError: string = '';
  @State private startLabel: string = '';
  private unsubscribe?: () => void;
  @State private error: string = '';
  private mounted: boolean = false;
  @State private pageReady: boolean = false;
  private shellAttached: boolean = false;
  private autoStart: boolean = true;
  private controller: webview.WebviewController = new webview.WebviewController();
  private signal?: Cancellation;
  private columns: number = 80;
  private rows: number = 24;
  private output: Uint8Array[] = [];
  private outputBytes: number = 0;
  private historyBytes: number = 0;
  private receipt: number = 0;
  private inFlight: number = 0;
  private outputPorts: webview.WebMessagePort[] = [];
  private outputTimer: number = -1;
  private lastWrite: number = 0;
  private bridge: ConsoleBridge = new ConsoleBridge((text) => this.onInput(text), (columns, rows) => this.onSize(columns, rows),
    (text, screen) => this.copyText(text, screen), (text) => this.quoteOutput(text));

  private requestQuote(): void {
    this.quoteThread = this.threadId;
    this.evaluate('window.tinybotTerminal.quote()');
  }

  private quoteOutput(text: string): void {
    const owner = this.quoteThread;
    this.quoteThread = '';
    if (!this.active || !this.mounted || !this.canAsk || !owner || owner !== this.threadId || typeof text !== 'string') { return; }
    if (!text.trim()) { this.toast(t('当前屏幕没有可复制的文本。')); return; }
    this.onAsk(linuxQuote(t('请解释下面的 Linux 终端输出，给出下一步建议。'), text));
  }

  private styleStore(): preferences.Preferences {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    return preferences.getPreferencesSync(context, { name: 'tinybot-ui' });
  }

  aboutToAppear(): void {
    this.mounted = true;
    this.viewport.onKeyboard = (shown) => { if (shown) { this.hardware = false; } };
    this.viewport.observe(this.getUIContext());
    this.refreshRuntime();
    this.unsubscribe = linuxRuntime.subscribe(() => this.refreshRuntime());
    this.startIfReady();
    try {
      const saved = this.styleStore().getSync('linuxConsoleAppearance', '');
      if (saved === '') { return; }
      const style = JSON.parse(saved as string) as TerminalAppearance;
      if (!style || !FONT_SIZES.includes(style.fontSize) || !CURSOR_STYLES.includes(style.cursor) ||
        (style.shortcutBar !== undefined && typeof style.shortcutBar !== 'boolean')) {
        throw new Error('Invalid Linux terminal appearance');
      }
      this.terminalStyle = style;
    } catch (error) { this.styleError(error as Error); }
  }

  private styleError(error: Error): void {
    Diagnostics.log('warn', 'linux-console', 'appearance_failed', {}, error);
    this.toast(t('终端外观') + ' · ' + error.message);
  }

  private refreshRuntime(): void {
    const runtime = linuxRuntime.snapshot();
    this.online = runtime.networkInUse ?? runtime.settings.allowNetwork;
    this.networkLocked = !runtime.ready || runtime.saving || runtime.starting || !!runtime.running || !!runtime.fault;
    if (this.sandboxEnabled && !runtime.settings.enabled) {
      this.closeOutputPorts();
      this.discardOutput();
      this.autoStart = true;
      this.onFocusChange(false);
    }
    this.sandboxEnabled = runtime.settings.enabled;
    this.startLabel = runtime.memoryInUse !== undefined ? t('正在连接终端') :
      runtime.assetsReady ? t('正在启动 Linux') : t('正在准备 Linux 镜像');
    if (this.terminalInUse !== runtime.terminalInUse) {
      this.terminalInUse = runtime.terminalInUse;
      if (this.phase === 'connected') { this.updateInput(); }
    }
  }

  private applyTerminalStyle(): void {
    this.evaluate('window.tinybotTerminal.setAppearance(' + this.terminalStyle.fontSize + ',' +
      JSON.stringify(this.terminalStyle.cursor) + ')');
  }

  private chooseStyle(fontSize: number, cursor: string, shortcutBar?: boolean): void {
    const next: TerminalAppearance = { fontSize: fontSize, cursor: cursor, shortcutBar: shortcutBar };
    try {
      const store = this.styleStore();
      store.putSync('linuxConsoleAppearance', JSON.stringify(next));
      try { store.flushSync(); }
      catch (error) {
        store.putSync('linuxConsoleAppearance', JSON.stringify(this.terminalStyle));
        throw error as Error;
      }
      this.terminalStyle = next;
      this.applyTerminalStyle();
    } catch (error) { this.styleError(error as Error); }
  }

  aboutToDisappear(): void {
    this.mounted = false;
    this.viewport.dispose();
    this.onFocusChange(false);
    this.unsubscribe?.();
    this.closeOutputPorts();
    this.signal?.cancel();
    this.discardOutput();
  }

  private visibilityChanged(): void {
    if (!this.active) { this.packageCommands = false; this.onFocusChange(false); this.autoStart = true; this.stop(); }
    else {
      this.sandboxEnabled = linuxRuntime.snapshot().settings.enabled;
      this.startIfReady();
    }
  }

  private async pageLoaded(): Promise<void> {
    if (!this.mounted || this.pageReady || !this.sandboxEnabled) { return; }
    try {
      await this.controller.runJavaScript('window.tinybotTerminal.configure(' + JSON.stringify(t('Linux 终端')) + ',' +
        JSON.stringify(this.locale) + ',' + JSON.stringify(t('回到最新输出')) + ',' + String(IS_PC) + ',' +
        JSON.stringify(t('查找终端输出')) + ')');
      if (!this.mounted || !this.sandboxEnabled) { return; }
      this.outputPorts = this.controller.createWebMessagePorts();
      this.outputPorts[0].onMessageEvent((data: webview.WebMessage) => {
        if (typeof data === 'string') { this.onWritten(Number(data)); }
      });
      this.controller.postMessage('tinybot-terminal-output', [this.outputPorts[1]], '*');
      this.pageReady = true;
      this.applyTerminalStyle();
      this.connectPage();
      this.startIfReady();
    } catch (error) { this.fail(error as Error); }
  }

  private startIfReady(): void {
    if (!this.mounted || !this.active || !linuxRuntime.available || !this.sandboxEnabled || !this.autoStart || this.signal) { return; }
    this.autoStart = false;
    this.start();
  }

  private async start(): Promise<void> {
    if (!this.mounted || !this.active || this.signal) { return; }
    this.error = '';
    this.discardOutput();
    this.phase = 'starting';
    this.running = true;
    const signal = new Cancellation();
    this.signal = signal;
    const events: LinuxSerialEvents = {
      ready: () => {
        if (!this.mounted || signal.cancelled) { return; }
        this.shellAttached = true;
        this.connectPage();
      },
      output: (bytes, history) => this.queueOutput(bytes, history),
      failed: (error) => { if (!signal.cancelled) { this.fail(error); } }
    };
    try {
      // A new Web already has an empty terminal. Boot while ArkWeb loads it.
      if (this.pageReady) { await this.controller.runJavaScript('window.tinybotTerminal.reset()'); }
      signal.check();
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      await linuxRuntime.runConsole(context, events, signal);
    } catch (error) {
      if (!(error instanceof RunCancelledError)) { this.fail(error as Error); }
    } finally {
      this.shellAttached = false;
      this.signal = undefined;
      this.finish();
      this.startIfReady();
    }
  }

  private connectPage(): void {
    if (!this.pageReady || !this.shellAttached || this.signal?.cancelled || !this.active) { return; }
    this.phase = 'connected';
    this.updateInput();
    this.onSize(this.columns, this.rows);
    this.flushOutput();
  }

  private finish(): void {
    if (!this.mounted) { return; }
    this.running = false;
    if (this.phase !== 'failed') { this.phase = 'stopped'; }
    this.evaluate('window.tinybotTerminal.setConnected(false)');
  }

  private stop(): void {
    if (!this.signal || this.signal.cancelled) { return; }
    this.phase = 'stopping';
    this.signal.cancel();
  }

  private fail(error: Error): void {
    if (!this.mounted || this.phase === 'failed') { return; }
    Diagnostics.log('warn', 'linux-console', 'session_failed', {}, error);
    this.error = error instanceof ToolFailure && error.code === 'BUSY' ? t('Linux 正在执行另一项任务。') : error.message;
    this.phase = 'failed';
    this.signal?.cancel();
    this.discardOutput();
  }

  private evaluate(script: string): void {
    if (this.mounted && this.pageReady) {
      this.controller.runJavaScript(script).catch((error: Error) => this.fail(error));
    }
  }

  private updateInput(): void {
    this.evaluate('window.tinybotTerminal.setConnected(true,' + String(this.terminalInUse) + ')');
  }

  private onInput(text: string): void {
    if (!this.active || this.phase !== 'connected') { return; }
    if (typeof text === 'string' && text.length > 0) {
      linuxRuntime.input(text).catch((error: Error) => {
        if (error instanceof ToolFailure && error.code === 'BUSY') { this.toast(error.message); }
        else if (error instanceof ToolFailure && error.code === 'LIMIT_EXCEEDED') {
          this.toast(t('这段输入未发送，请分段输入。'));
        } else { this.fail(error); }
      });
    }
  }

  private onSize(columns: number, rows: number): void {
    if (!Number.isInteger(columns) || !Number.isInteger(rows) || columns < 2 || rows < 2) { return; }
    this.columns = Math.min(500, columns);
    this.rows = Math.min(300, rows);
    if (this.active && this.phase === 'connected') {
      linuxRuntime.resize(this.columns, this.rows).catch((error: Error) => this.fail(error));
    }
  }

  private closeOutputPorts(): void {
    this.pageReady = false;
    for (const port of this.outputPorts) { port.close(); }
    this.outputPorts = [];
  }

  private discardOutput(): void {
    if (this.outputTimer !== -1) { clearTimeout(this.outputTimer); this.outputTimer = -1; }
    this.output = [];
    this.outputBytes = 0;
    this.historyBytes = 0;
    this.inFlight = 0;
  }

  private queueOutput(bytes: Uint8Array, history: boolean = false): void {
    if (!this.mounted || this.signal?.cancelled) { return; }
    if (this.outputBytes + bytes.length > OUTPUT_LIMIT) {
      this.fail(new Error(t('终端输出过快，请重新连接。')));
      return;
    }
    if (history) { this.historyBytes += bytes.length; }
    this.output.push(bytes);
    this.outputBytes += bytes.length;
    this.flushOutput();
  }

  private flushOutput(): void {
    if (!this.mounted || !this.pageReady || this.inFlight !== 0 || this.outputBytes === 0) { return; }
    // Show the first keystroke immediately, then coalesce small writes within
    // a display frame. Full batches can proceed as soon as xterm acknowledges.
    const elapsed = Date.now() - this.lastWrite;
    if (elapsed >= 0 && elapsed < 16 && this.outputBytes < BATCH_BYTES) {
      if (this.outputTimer === -1) {
        this.outputTimer = setTimeout(() => { this.outputTimer = -1; this.flushOutput(); }, 16 - elapsed);
      }
      return;
    }
    if (this.outputTimer !== -1) { clearTimeout(this.outputTimer); this.outputTimer = -1; }
    const history = this.historyBytes > 0;
    const size = Math.min(history ? this.historyBytes : this.outputBytes, BATCH_BYTES);
    // Receipt (uint32 LE), history flag, then the original PTY bytes.
    const packet = new Uint8Array(5 + size);
    this.receipt = this.receipt % 0xffffffff + 1;
    new DataView(packet.buffer).setUint32(0, this.receipt, true);
    packet[4] = history ? 1 : 0;
    if (history) { this.historyBytes -= size; }
    let length = 0;
    let consumed = 0;
    while (length < size) {
      const next = this.output[consumed];
      const count = Math.min(size - length, next.length);
      packet.set(next.subarray(0, count), 5 + length);
      if (count === next.length) { consumed++; }
      else { this.output[consumed] = next.subarray(count); }
      length += count;
    }
    this.output.splice(0, consumed);
    this.outputBytes -= size;
    this.inFlight = this.receipt;
    this.lastWrite = Date.now();
    try { this.outputPorts[0].postMessageEvent(packet.buffer as ArrayBuffer); }
    catch (error) { this.fail(error as Error); }
  }

  private onWritten(receipt: number): void {
    if (receipt === this.inFlight) {
      this.inFlight = 0;
      this.flushOutput();
    }
  }

  private toast(message: string): void {
    if (this.mounted) { showNotice(this.getUIContext(), { message: message, systemMaterial: this.appearance.surface }); }
  }

  private async copyText(text: string, screen: boolean): Promise<void> {
    if (!this.mounted || typeof text !== 'string') { return; }
    if (!text) { this.toast(t('当前屏幕没有可复制的文本。')); return; }
    try {
      await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text));
      this.toast(screen ? t('已复制当前屏幕') : t('已复制'));
    } catch (error) { this.clipboardError(error as Error); }
  }

  private async paste(): Promise<void> {
    const connection = this.signal;
    try {
      const data = await pasteboard.getSystemPasteboard().getData();
      const text = data.getPrimaryText();
      if (!text) { this.toast(t('剪贴板没有文本。')); return; }
      if (this.active && connection === this.signal && !connection?.cancelled && this.phase === 'connected' && !this.terminalInUse) {
        this.evaluate('window.tinybotTerminal.paste(' + JSON.stringify(text) + ')');
      }
    } catch (error) { this.clipboardError(error as Error); }
  }

  private clipboardError(error: Error): void {
    Diagnostics.log('warn', 'linux-console', 'clipboard_failed', {}, error);
    this.toast(t('无法访问剪贴板。'));
  }

  private status(): string {
    if (!linuxRuntime.available) { return t('不可用'); }
    if (!this.sandboxEnabled) { return t('已停用'); }
    if (this.phase === 'connected') {
      if (this.terminalInUse) { return t('助手正在执行命令'); }
      return this.online ? t('就绪 · 可联网') : t('就绪 · 离线');
    }
    if (this.phase === 'starting') { return this.startLabel; }
    if (this.phase === 'stopping') { return t('正在断开'); }
    if (this.phase === 'stopped') { return t('终端已断开'); }
    if (this.phase === 'failed') { return t('失败'); }
    return t('正在加载');
  }

  @Builder
  specialKey(name: string, label: string, accessibility: string) {
    Button(label).id('linux-console-key-' + name).attributeModifier(linuxKeyStyle)
      .constraintSize({ minWidth: label.startsWith('Ctrl+') ? 56 : 44 }).fontSize(label.length === 1 ? 17 : 13)
      .clickEffect(this.appearance.effectStrength > 0 ? Motion.pressSmall : null)
      .enabled(this.phase === 'connected' && (!this.terminalInUse || name === 'interrupt')).accessibilityText(accessibility)
      .onClick(() => {
        if (name === 'interrupt' && this.terminalInUse) {
          const task = linuxRuntime.snapshot().running;
          if (task?.kind === 'terminal') { linuxRuntime.stop(task.id); }
        }
        else { this.evaluate('window.tinybotTerminal.key(' + JSON.stringify(name) + ')'); }
      })
  }

  private showKeys(): boolean {
    return this.terminalStyle.shortcutBar ?? !this.hardware;
  }

  private cursorLabel(style: string): string {
    if (style === 'bar') { return t('竖线'); }
    if (style === 'underline') { return t('下划线'); }
    return t('方块');
  }

  @Builder
  packageCommand(label: string, id: string, command: string) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: Space.sm }) {
        Text(label).fontSize(Font.body).fontColor($r('app.color.text_primary'))
        Text(command).maxFontSize(13).minFontSize(10).maxLines(1).fontFamily('monospace').fontColor(this.appearance.accent)
          .layoutWeight(1).textAlign(TextAlign.End)
      }.width('100%')
    }.id('linux-console-apk-' + id).width('100%').height(IS_PC ? 42 : 50).padding({ left: 12, right: 12 })
      .borderRadius(Radius.md).backgroundColor($r('app.color.surface_variant'))
      .enabled(this.active && this.phase === 'connected' && !this.terminalInUse)
      .onClick(() => {
        this.packageCommands = false;
        // Never submit a command into an interactive session on the user's behalf.
        this.evaluate('window.tinybotTerminal.paste(' + JSON.stringify(command + ' ') + ')');
      })
  }

  @Builder
  packageSheet() {
    Scroll() {
      Column({ space: Space.sm }) {
        Row() {
          Text(t('软件包命令')).fontSize(Font.title).fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary')).layoutWeight(1)
          IconButton({ icon: $r('sys.symbol.xmark'), label: t('关闭'), diameter: IS_PC ? 32 : 44, ghost: true,
            onTap: () => { this.packageCommands = false; } })
        }.width('100%')
        linuxNetworkSwitch({ appearance: this.appearance, online: this.online, locked: this.networkLocked, compId: 'linux-console-network',
          onError: (message: string) => { this.networkError = message; } })
        if (this.networkError) { noticeBanner({ appearance: this.appearance, text: this.networkError }) }
        if (this.online) {
          this.packageCommand(t('搜索软件包'), 'search', 'apk update && apk search')
        } else {
          this.packageCommand(t('搜索软件包'), 'search', 'apk search --no-network')
        }
        this.packageCommand(t('安装软件包'), 'add', 'apk add')
        this.packageCommand(t('移除软件包'), 'del', 'apk del --no-network')
        Text(t('点按填入命令，补全包名后按回车执行。终端安装的软件包会在 Linux 重启后清除。'))
          .width('100%').fontSize(Font.small).lineHeight(20).fontColor($r('app.color.text_secondary')).margin({ top: Space.sm })
      }.width('100%').padding({ top: Space.lg, left: Space.lg, right: Space.lg, bottom: 28 })
    }.width('100%')
  }

  @Builder
  styleMenu() {
    Menu() {
      MenuItem({ content: t('软件包命令'), labelInfo: 'apk' }).id('linux-console-packages')
        .enabled(this.phase === 'connected' && !this.terminalInUse)
        .onClick(() => { this.networkError = ''; this.packageCommands = true; })
      MenuItem({ content: t('工作区依赖'), labelInfo: 'npm · pip' }).id('linux-console-workspace-packages')
        .enabled(this.allowControl).onClick(this.onOpenPackages)
      if (this.canAsk) {
        MenuItem({ content: t('请助手分析选区或当前屏幕') }).id('linux-console-quote')
          .enabled(this.pageReady).onClick(() => this.requestQuote())
        if (this.allowControl) {
          MenuItem({ content: t('请助手操作当前终端') }).id('linux-console-handoff')
            .enabled(this.phase === 'connected' && !this.terminalInUse)
            .onClick(() => this.onAsk(t('请使用 run_linux 的 terminal 会话操作当前终端，每条命令等我确认。我的需求是') + ' '))
        }
      }
      if (!this.inlineFind()) {
        MenuItem({ content: t('查找终端输出') }).id('linux-find-menu')
          .enabled(this.pageReady && !this.connecting()).onClick(() => this.evaluate('window.tinybotTerminal.find()'))
      }
      MenuItem({ content: t('显示屏幕快捷键') }).id('linux-console-toggle-keys')
        .selected(this.showKeys()).selectIcon(true)
        .onClick(() => this.chooseStyle(this.terminalStyle.fontSize, this.terminalStyle.cursor, !this.showKeys()))
      MenuItem({ content: t('跟随键盘自动切换') }).id('linux-console-auto-keys')
        .selected(this.terminalStyle.shortcutBar === undefined).selectIcon(true)
        .onClick(() => this.chooseStyle(this.terminalStyle.fontSize, this.terminalStyle.cursor))
      MenuItemGroup({ header: t('字号') }) {
        ForEach(FONT_SIZES, (size: number) => {
          MenuItem({ content: String(size) + ' px' }).id('linux-console-font-' + size)
            .selected(this.terminalStyle.fontSize === size).selectIcon(true)
            .onClick(() => this.chooseStyle(size, this.terminalStyle.cursor, this.terminalStyle.shortcutBar))
        }, (size: number) => String(size))
      }
      MenuItemGroup({ header: t('光标样式') }) {
        ForEach(CURSOR_STYLES, (style: string) => {
          MenuItem({ content: this.cursorLabel(style) }).id('linux-console-cursor-' + style)
            .selected(this.terminalStyle.cursor === style).selectIcon(true)
            .onClick(() => this.chooseStyle(this.terminalStyle.fontSize, style, this.terminalStyle.shortcutBar))
        }, (style: string) => style)
      }
    }
  }

  @Builder
  sessionButton(stop: boolean) {
    IconButton({ icon: $r('sys.symbol.power'), iconSize: 17, diameter: IS_PC ? 32 : 44,
      fill: stop ? TERMINAL_BACKGROUND : this.appearance.accentContainer,
      tint: stop ? TOOLBAR_INK : this.appearance.onAccentContainer,
      label: stop ? t('断开连接') : t('连接终端'), compId: stop ? 'linux-console-stop' : 'linux-console-start',
      disabled: stop ? this.phase === 'stopping' : !this.pageReady || !this.active || this.running,
      onTap: () => { if (stop) { this.autoStart = false; this.stop(); } else { this.start(); } } })
  }

  private inlineFind(): boolean { return this.barWidth >= (IS_PC ? 306 : 330); }

  private connecting(): boolean { return this.phase === 'loading' || this.phase === 'starting'; }

  @Builder
  header() {
    Row({ space: IS_PC ? 4 : 0 }) {
      this.connectionStatus()
      if (this.inlineFind()) {
        IconButton({ icon: $r('sys.symbol.magnifyingglass'), label: t('查找终端输出') + (IS_PC ? ' · Ctrl+F' : ''), compId: 'linux-find',
          tint: TOOLBAR_INK, fill: TERMINAL_BACKGROUND, iconSize: 17, diameter: IS_PC ? 32 : 44,
          disabled: !this.pageReady || this.connecting(), onTap: () => this.evaluate('window.tinybotTerminal.find()') })
      }
      this.clipboardControls()
      if (this.canAsk && this.barWidth >= 425) {
        IconButton({ icon: $r('sys.symbol.text_bubble_left_2'), iconSize: 17, diameter: IS_PC ? 32 : 44, tint: TOOLBAR_INK, fill: TERMINAL_BACKGROUND,
          label: t('请助手分析选区或当前屏幕'), compId: 'linux-quote', disabled: !this.pageReady, onTap: () => this.requestQuote() })
      }
      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.ellipsis_circle')).fontSize(18).fontColor([TOOLBAR_INK])
      }.id('linux-console-appearance').width(IS_PC ? 32 : 44).height(IS_PC ? 32 : 44).padding(0).backgroundColor(Color.Transparent)
        .accessibilityText(t('终端选项')).bindTips(t('终端选项'), { appearingTime: 550 })
        .bindMenu(this.styleMenu, { systemMaterial: this.appearance.menu, mask: false })
      // Recreate the button when its action changes. IconButton retains its
      // initial onTap callback and identifier for the lifetime of the view.
      if (this.phase === 'starting' || this.phase === 'connected' || this.phase === 'stopping') {
        this.sessionButton(true)
      } else {
        this.sessionButton(false)
      }
    }.width('100%').height(IS_PC ? 40 : 48).padding({ left: 12, right: 4 })
      .onAreaChange((_old: Area, area: Area) => { this.barWidth = Number(area.width); })
      .bindSheet($$this.packageCommands, this.packageSheet(), { height: SheetSize.FIT_CONTENT, showClose: false,
        radius: Radius.sheet, dragBar: !IS_PC, preferType: IS_PC ? SheetType.CENTER : SheetType.BOTTOM,
        backgroundColor: $r('app.color.surface') })
  }

  @Builder
  connectionStatus() {
    Row({ space: Space.xs }) {
      Row().width(8).height(8).borderRadius(4).backgroundColor(this.statusColor()).accessibilityLevel('no')
      Text(this.connecting() ? 'Linux' : this.status())
        .id('linux-console-status').fontFamily(this.appearance.fontFamily).margin({ left: 3 })
        .accessibilityText(this.status()).bindTips(this.status(), { appearingTime: 450 })
        .fontSize(13).fontWeight(FontWeight.Medium).fontColor(TOOLBAR_INK)
        .layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
    }.layoutWeight(1)
  }

  private statusColor(): ResourceColor {
    if (this.phase === 'starting' || (this.phase === 'connected' && this.terminalInUse)) {
      return '#E5BE72';
    }
    if (this.phase === 'failed') { return '#F0A090'; }
    if (this.phase === 'connected') { return '#81D996'; }
    return '#A09F99';
  }

  @Builder
  clipboardControls() {
    IconButton({ icon: $r('sys.symbol.rectangle_on_rectangle'), iconSize: 19,
      tint: TOOLBAR_INK, fill: TERMINAL_BACKGROUND, compId: 'linux-console-copy', diameter: IS_PC ? 32 : 44,
      label: t('复制选区或当前屏幕') + (IS_PC ? ' · Ctrl+Insert' : ''),
      disabled: this.phase !== 'connected' && this.phase !== 'stopped',
      onTap: () => this.evaluate('window.tinybotTerminal.copy()') })
    PasteButton({ icon: PasteIconStyle.LINES, buttonType: ButtonType.Normal })
      .id('linux-console-paste').width(IS_PC ? 32 : 44).height(IS_PC ? 32 : 44).iconSize(19)
      .iconColor(TOOLBAR_INK)
      .backgroundColor(TERMINAL_BACKGROUND).borderRadius(8)
      .enabled(this.phase === 'connected' && !this.terminalInUse).onClick((_event: ClickEvent, result: PasteButtonOnClickResult) => {
        if (result === PasteButtonOnClickResult.SUCCESS) { this.paste(); }
        else {
          Diagnostics.log('warn', 'linux-console', 'paste_button_denied', { code: result });
          this.toast(t('无法访问剪贴板。'));
        }
      })
  }

  @Builder
  private boot() {
    Column({ space: Space.md }) {
      LinuxComputerIcon({ status: 'running', iconSize: 68 })
      Row({ space: Space.sm }) {
        LoadingProgress().width(16).height(16).color('#9ADBC5')
        Text(this.status()).id('linux-console-progress').fontFamily(this.appearance.fontFamily)
          .fontSize(Font.small).fontColor(TOOLBAR_INK).maxLines(2).textAlign(TextAlign.Center)
      }
    }.width('100%').height('100%').justifyContent(FlexAlign.Center).backgroundColor(TERMINAL_BACKGROUND)
      .transition(Motion.loadingExit)
  }

  build() {
    Column({ space: Space.sm }) {
      if (this.error) { noticeBanner({ appearance: this.appearance, text: this.error, compId: 'linux-console-error' }) }
      if (linuxRuntime.available && this.sandboxEnabled) {
        Column() {
          this.header()
          Divider().strokeWidth(0.5).color('#3A3F42').width('100%')
          Stack() {
            Web({ src: TERMINAL_PAGE, controller: this.controller })
              .id('linux-console-web').width('100%').height('100%')
              .defaultFocus(IS_PC && this.active)
              .onFocus(() => this.onFocusChange(true)).onBlur(() => this.onFocusChange(false))
              .onKeyEvent((event: KeyEvent) => {
                if (event.type !== KeyType.Down) { return; }
                if (this.viewport.keyboardHeight === 0) { this.hardware = true; }
                if (event.keyCode === KeyCode.KEYCODE_ESCAPE) { event.stopPropagation(); }
              })
              .backgroundColor(TERMINAL_BACKGROUND).javaScriptAccess(true).domStorageAccess(false)
              .fileAccess(false).onlineImageAccess(false).blockNetwork(true).multiWindowAccess(false)
              .javaScriptProxy({ object: this.bridge, name: 'tinybotConsoleHost',
                methodList: ['consoleInput', 'consoleSize', 'consoleCopy', 'consoleQuote'], controller: this.controller })
              .onLoadIntercept((event) => event.data.isMainFrame() && (this.pageReady || event.data.getRequestUrl() !== TERMINAL_PAGE))
              .onPageEnd(() => this.pageLoaded())
              .onPermissionRequest((event) => event.request.deny())
              .onErrorReceive((event) => this.fail(new Error(event.error.getErrorInfo())))
              .onRenderExited(() => {
                this.closeOutputPorts();
                this.fail(new Error(t('终端界面已退出，请重新打开。')));
              })
            if (this.connecting()) { this.boot() }
          }.width('100%').layoutWeight(1)
        }.width('100%').layoutWeight(1).backgroundColor(TERMINAL_BACKGROUND).borderRadius(Radius.lg).clip(true)
        if (this.showKeys()) {
          Scroll() {
            Row({ space: Space.xs }) {
              this.specialKey('esc', 'Esc', t('Escape 键'))
              this.specialKey('tab', 'Tab', t('Tab 键'))
              this.specialKey('interrupt', 'Ctrl+C', t('中断当前命令'))
              this.specialKey('left', '←', t('向左键'))
              this.specialKey('down', '↓', t('向下键'))
              this.specialKey('up', '↑', t('向上键'))
              this.specialKey('right', '→', t('向右键'))
              this.specialKey('lineStart', 'Ctrl+A', t('移到行首'))
              this.specialKey('lineEnd', 'Ctrl+E', t('移到行尾'))
              this.specialKey('clear', 'Ctrl+L', t('清屏'))
              this.specialKey('pipe', '|', t('管道符'))
              this.specialKey('slash', '/', t('斜杠'))
            }.padding({ top: 2, bottom: 3, left: 1, right: 1 }).constraintSize({ minHeight: 44 })
          }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).width('100%')
            .fadingEdge(true, { fadingEdgeLength: LengthMetrics.vp(12) }).align(Alignment.Start)
        }
      } else {
        Column({ space: Space.md }) {
          LinuxComputerIcon({ status: 'pending', iconSize: 72 })
          Text(linuxRuntime.available ? t('启用 Linux 沙盒后即可使用控制台。') : t('当前安装包未包含 Linux 运行时。')).fontFamily(this.appearance.fontFamily)
            .id('linux-console-unavailable').fontSize(Font.body).fontColor($r('app.color.text_secondary')).textAlign(TextAlign.Center)
          if (linuxRuntime.available) {
            Button(t('沙盒管理')).id('linux-console-manage').attributeModifier(Btn.tonal).onClick(() => this.onManage())
          }
        }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center).alignItems(HorizontalAlign.Center)
      }
    }.width('100%').height('100%').padding({ left: Space.md, right: Space.md, bottom: Space.sm })
      .backgroundColor($r('app.color.console_canvas'))
  }
}
