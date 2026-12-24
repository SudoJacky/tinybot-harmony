import { LinuxWebOptions, localWebOptions } from '../services/LinuxWeb';
import { InputListing, LinuxScriptFiles, ManifestReader } from './LinuxScriptFiles';
import { LinuxActionPanel } from './LinuxActionPanel';
import { LinuxInk, LinuxSource } from './LinuxSource';
import { LinuxPackageDraft } from '../viewmodel/LinuxPackageDraft';
import { LinuxPackagesPanel } from './LinuxPackagesPanel';
import { LinuxWebPanel } from './LinuxWebPanel';
import { KeyCode } from '@kit.InputKit';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { PageEnterFrame } from '../common/AnimatedPage';
import { IS_PC } from '../common/DeviceForm';
import { Btn, Font, Motion, Radius, Space } from '../common/Theme';
import { noticeBanner, IconButton } from '../common/Widgets';
import { linuxExtension, linuxLanguageLabel } from '../model/LinuxLanguage';
import { t } from '../model/I18n';
import { insertScriptKey, LinuxScript, SCRIPT_LIMIT } from '../viewmodel/LinuxScript';
import { linuxKeyStyle } from '../common/LinuxKeyStyle';

const SCRIPT_KEYS: string[] = ['Tab', 'Outdent', '←', '→', '()', '[]', ':', '{}', '""', "''", '/', '$', '|'];
const NODE_KEYS: string[] = ['←', '→', '()', '{}', '=>', '[]', 'Tab', 'Outdent', '``', '""', "''", ':', '/', '$', '|'];
const TSX_KEYS: string[] = ['←', '→', '<>', '{}', '()', '/', '=>', '[]', 'Tab', 'Outdent', '=', '""', "''", '``', ':', '$', '|'];

@Component
export struct LinuxScriptEditor {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink script: LinuxScript;
  @ObjectLink packages: LinuxPackageDraft;
  @Prop writable: boolean = false;
  @Prop enabledRuntime: boolean = false;
  @Prop serverBusy: boolean = false;
  @Prop canAsk: boolean = false;
  @Prop showBack: boolean = false;
  @Prop split: boolean = false;
  @State private filesCollapsed: boolean = false;
  @Prop project: boolean = false;
  @Prop workspaceId: string = '';
  @Prop threadId: string = '';
  @State private codeHeight: number = 0;
  @State private toolbarWidth: number = 0;
  @State private composing: boolean = false;
  @State private focused: boolean = false;
  @State private cursor: number = 0;
  private selectedEnd: number = 0;
  private keySelection?: TextRange;
  private controller: TextAreaController = new TextAreaController();
  onListInputs?: InputListing;
  onFile: (path: string) => void = () => {};
  onReadManifest?: ManifestReader;
  onCreateWebProject: () => void = () => {};
  onClosePackages: () => void = () => {};
  onFocusChange: (focused: boolean) => void = () => {};
  onNew: () => void = () => {};
  onSave: () => void = () => {};
  onExport: (script: LinuxScript) => void = () => {};
  onRun: (web?: LinuxWebOptions) => void = () => {};
  onManage: () => void = () => {};
  onAsk: (text: string) => void = () => {};

  aboutToDisappear(): void { this.onFocusChange(false); }

  private focusInput(focused: boolean): void {
    this.focused = focused;
    if (!focused) { this.composing = false; }
    this.onFocusChange(focused);
  }

  private canRun(): boolean {
    return this.writable && this.enabledRuntime && !this.serverBusy && !this.composing && !this.script.saving &&
      this.script.source.length <= SCRIPT_LIMIT && !!this.script.source.trim() &&
      (!this.showingFiles() || !this.script.invalidConfig());
  }

  private canSave(): boolean {
    return this.writable && !this.composing && !this.script.saving && this.script.dirty() && !!this.script.source.trim();
  }

  private shortcut(event: KeyEvent): boolean {
    if ((this.script.section && !this.reading()) || event.type !== KeyType.Down || this.composing || event.metaKey || event.getModifierKeyState?.(['Alt']) ||
      event.getModifierKeyState?.(['Shift']) || !event.getModifierKeyState?.(['Ctrl'])) { return false; }
    if (this.focused && !this.reading() && (event.keyCode === KeyCode.KEYCODE_LEFT_BRACKET ||
      event.keyCode === KeyCode.KEYCODE_RIGHT_BRACKET)) {
      this.insert(event.keyCode === KeyCode.KEYCODE_LEFT_BRACKET ? 'Outdent' : 'Indent');
    } else if (event.keyCode === KeyCode.KEYCODE_S) {
      if (this.canSave()) { this.onSave(); }
    } else if (event.keyCode === KeyCode.KEYCODE_ENTER || event.keyCode === KeyCode.KEYCODE_NUMPAD_ENTER) {
      if (this.canRun()) { this.run(); }
    } else { return false; }
    event.stopPropagation();
    return true;
  }

  private insert(key: string, selection?: TextRange): void {
    if (this.composing || !this.writable) { return; }
    const edit = insertScriptKey(this.script.source, selection?.start ?? this.cursor, selection?.end ?? this.selectedEnd, key);
    if (edit.text === this.script.source) {
      if (key === '←' || key === '→') {
        this.cursor = edit.cursor;
        this.selectedEnd = edit.cursor;
        this.controller.caretPosition(edit.cursor);
      }
      return;
    }
    this.script.source = edit.text;
    this.script.error = '';
    this.cursor = edit.cursor;
    this.selectedEnd = edit.selectedEnd ?? edit.cursor;
    // ArkUI applies controlled text on the next layout pass and otherwise
    // moves the caret past both delimiters. Keep a newer edit's cursor intact.
    this.getUIContext().postFrameCallback(new PageEnterFrame(() => {
      if (this.focused && !this.composing && this.script.source === edit.text) {
        if (edit.selectedEnd !== undefined) {
          this.controller.setTextSelection(edit.cursor, edit.selectedEnd, { menuPolicy: MenuPolicy.HIDE });
        } else { this.controller.caretPosition(edit.cursor); }
      }
    }));
  }

  private ask(): void {
    this.onAsk(this.script.assistantPrompt());
  }

  @Builder
  private languages() {
    Menu() {
      MenuItem({ content: 'Python' }).id('linux-script-python').selected(this.script.language === 'python').selectIcon(true)
        .onClick(() => this.script.chooseLanguage('python'))
      MenuItem({ content: 'Shell' }).id('linux-script-shell').selected(this.script.language === 'shell').selectIcon(true)
        .onClick(() => this.script.chooseLanguage('shell'))
      MenuItem({ content: 'Node.js' }).id('linux-script-javascript').selected(this.script.language === 'javascript').selectIcon(true)
        .onClick(() => this.script.chooseLanguage('javascript'))
      MenuItem({ content: 'TSX · ' + t('网页') }).id('linux-script-tsx').selected(this.script.language === 'tsx').selectIcon(true)
        .onClick(() => this.script.chooseLanguage('tsx'))
    }
  }

  @Builder
  private scriptToolbar() {
    Row({ space: Space.xs }) {
      if (this.typing()) {
        Text(this.cursorLabel()).id('linux-script-position').fontSize(12).fontFamily('monospace')
          .fontColor(LinuxInk.mint).padding({ left: Space.md, right: 6 }).maxLines(1)
      } else {
        Button() {
          Row({ space: 6 }) {
            Text(linuxLanguageLabel(this.script.language)).fontSize(14)
              .fontWeight(FontWeight.Medium).fontColor(LinuxInk.mint)
            SymbolGlyph($r('sys.symbol.chevron_down')).fontSize(10).fontColor([LinuxInk.mint])
          }
        }.id('linux-script-language').type(ButtonType.Normal).backgroundColor(Color.Transparent)
          .height(IS_PC ? 36 : 44).padding({ left: 12, right: 6 }).borderRadius(Radius.sm)
          .accessibilityText(linuxLanguageLabel(this.script.language))
          .enabled(this.writable && !this.script.saving && !this.composing)
          .bindMenu(this.languages, { systemMaterial: this.appearance.menu, mask: false })
      }
      Divider().vertical(true).height(16).color(LinuxInk.edge)
      TextInput({ text: this.script.path, placeholder: 'main' + linuxExtension(this.script.language) })
        .style(TextInputStyle.Inline).maxLines(1).textOverflow(TextOverflow.Ellipsis).ellipsisMode(EllipsisMode.START)
        .id('linux-script-path').fontFamily('monospace').fontSize(13).height(IS_PC ? 32 : 44).layoutWeight(1)
        .fontColor(LinuxInk.text).placeholderColor(LinuxInk.muted).caretColor(LinuxInk.mint)
        .backgroundColor(Color.Transparent).padding({ left: 6, right: 2 })
        .accessibilityText(t('脚本路径')).enabled(this.writable && !this.script.saving)
        .onKeyPreIme((event: KeyEvent) => this.shortcut(event))
        .onFocus(() => this.onFocusChange(true)).onBlur(() => this.onFocusChange(false))
        .onChange((path: string) => this.script.rename(path))
      if (this.script.saving) {
        LoadingProgress().width(16).height(16).color(LinuxInk.mint).accessibilityText(t('保存中…'))
      } else if (this.script.dirty()) {
        Row().width(6).height(6).borderRadius(3).backgroundColor('#FFCA83').accessibilityText(t('未保存'))
      }
      IconButton({ icon: $r('sys.symbol.square_and_arrow_down'), iconSize: 18, diameter: IS_PC ? 32 : 44,
        fill: LinuxInk.bar, tint: LinuxInk.text, label: IS_PC ? t('保存') + ' · Ctrl+S' : t('保存到工作区'),
        compId: 'linux-script-save', disabled: !this.canSave(), onTap: this.onSave })
      if (this.typing()) {
        IconButton({ chevron: 'down', diameter: 44, label: t('收起键盘'), ghost: true,
          fill: LinuxInk.bar, tint: LinuxInk.text, compId: 'linux-script-dismiss-keyboard',
          onTap: () => this.getUIContext().getFocusController().clearFocus() })
      } else if (this.reading()) {
        Button(t('编辑')).id('linux-script-edit').type(ButtonType.Normal).height(IS_PC ? 34 : 44)
          .fontColor(LinuxInk.mint).fontSize(14).backgroundColor(Color.Transparent)
          .onClick(() => this.script.showCode())
      } else {
        IconButton({ icon: $r('sys.symbol.plus'), iconSize: 16, diameter: IS_PC ? 32 : 44, label: t('新建脚本'),
          fill: LinuxInk.bar, tint: LinuxInk.text, compId: 'linux-script-new',
          disabled: !this.writable || this.script.saving || this.composing, onTap: this.onNew })
      }
    }.width('100%').padding({ right: 4 }).height(IS_PC ? 40 : 48).backgroundColor(LinuxInk.bar)
  }

  @Builder
  private sample(id: string, symbol: Resource, title: string, hint: string, color: string) {
    Button() {
      Row({ space: Space.md }) {
        SymbolGlyph(symbol).fontSize(18).fontColor([color])
        Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center, justifyContent: FlexAlign.SpaceBetween }) {
          Text(title).fontSize(14).fontFamily(this.appearance.fontFamily).fontColor(LinuxInk.text).padding({ right: 6 })
          if (hint) { Text(hint).fontFamily('monospace').fontSize(12).fontColor(LinuxInk.muted) }
        }.layoutWeight(1)
        if (id === 'web-examples' || id === 'ask') {
          SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(12).fontColor([LinuxInk.mint])
        }
      }.width('100%').accessibilityLevel('no-hide-descendants')
    }.id('linux-script-' + id).width('100%').type(ButtonType.Normal).constraintSize({ minHeight: IS_PC ? 38 : 46 })
      .borderRadius(0).padding({ left: 14, right: 14, top: 8, bottom: 8 }).backgroundColor(LinuxInk.bar)
      .accessibilityText((id === 'web-examples' || id === 'ask' ? '' : t('插入示例') + ' · ') + title + (hint ? ' · ' + hint : ''))
      .enabled(!this.composing && !this.script.saving)
      .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
      .onClick(() => {
        if (id === 'ask') { this.ask(); }
        else if (id === 'web-examples') { this.script.chooseLanguage('tsx'); }
        else if (id === 'server') { this.script.insertWebExample(); }
        else if (id === 'node') { this.script.insertWebExample('server.js'); }
        else if (id === 'palette') { this.script.insertWebExample('palette.tsx'); }
        else if (id === 'react') { this.script.insertWebExample('split.tsx'); }
        else if (id === 'vue') { this.script.insertWebExample('packing.tsx'); }
        else if (id === 'poll') {
          this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface, title: t('创建午餐投票项目？'),
            message: t('在当前工作区新建文件夹，保存 server.mjs、app.tsx 和 style.css。票数只在服务运行期间保留。'),
            primaryButton: { value: t('取消'), action: () => {} },
            secondaryButton: { value: t('创建并打开'), action: this.onCreateWebProject } });
        }
        else if (id === 'tool') { this.script.insertToolExample(); }
        else { this.script.example(id === 'csv'); }
      })
  }

  @Builder
  private examples() {
    Column() {
      if (this.script.language === 'python') {
        this.sample('example', $r('sys.symbol.externaldrive'), t('查询 SQLite'), '6 × 7', '#BCA7F6')
        if (!this.script.fileCount() && !this.script.singleOutput) {
          this.sample('csv', $r('sys.symbol.square_grid_2x2'), t('生成 CSV'), 'report.csv', LinuxInk.mint)
        }
        if (!this.script.outputs.trim()) {
          this.sample('server', $r('sys.symbol.worldclock'), t('温度换算'), t('Web 应用'), '#98CCFF')
        }
        if (!this.script.fileCount() && !this.script.parameters.trim() && this.codeHeight >= 344) {
          this.sample('tool', $r('sys.symbol.wrench_and_screwdriver'), t('计算合计'), t('带参数的工具'), '#FFCA83')
        }
        if (!this.script.hasDraft() && !this.script.savedPath) {
          Divider().color(LinuxInk.edge).strokeWidth(0.5)
          this.sample('web-examples', $r('sys.symbol.paintpalette'), t('网页示例'), 'React · Vue', LinuxInk.mint)
        }
      } else if (this.script.language === 'javascript') {
        if (!this.script.outputs.trim()) {
          this.sample('node', $r('sys.symbol.worldclock'), t('运行状态接口'), 'Node.js · JSON', '#98CCFF')
        }
        this.sample('example', $r('sys.symbol.code_square'), t('查看系统信息'), 'Node.js', LinuxInk.mint)
      } else if (this.script.language === 'tsx') {
        this.sample('palette', $r('sys.symbol.paintpalette'), t('配色实验室'), t('无需依赖'), LinuxInk.mint)
        if (!this.script.destination().toLowerCase().endsWith('.ts')) {
          this.sample('react', $r('sys.symbol.square_grid_2x2'), t('一起分账'), t('内置 React'), '#98CCFF')
        }
        if (this.codeHeight >= 276 || this.script.destination().toLowerCase().endsWith('.ts')) {
          this.sample('vue', $r('sys.symbol.checkmark_circle_fill'), t('行李清单'), t('内置 Vue'), '#A6E3C1')
        }
      } else {
        this.sample('example', $r('sys.symbol.code_square'), t('查看系统信息'), 'uname', LinuxInk.mint)
      }
      if ((this.script.language === 'javascript' || this.script.language === 'tsx') && !this.script.hasDraft() &&
        !this.script.savedPath && this.writable && this.workspaceId && this.codeHeight >= 286) {
        this.sample('poll', $r('sys.symbol.folder'), t('午餐投票'), 'React + Node.js', '#FFCA83')
      }
      if (this.askSample()) {
        Divider().color(LinuxInk.edge).strokeWidth(0.5)
        this.sample('ask', $r('sys.symbol.text_bubble_left_2'), t('请助手写代码'), '', LinuxInk.mint)
      }
    }.constraintSize({ maxWidth: 420 }).width('90%').borderRadius(Radius.md)
      .clip(true).backgroundColor(LinuxInk.bar).alignItems(HorizontalAlign.Start)
  }

  private openPackages(): void {
    this.getUIContext().getFocusController().clearFocus();
    this.script.error = '';
    this.packages.forScript(this.script.language);
    this.script.section = 'packages';
  }

  private runLabel(): string {
    if (this.script.webExample) { return t('本机启动'); }
    if (this.script.language === 'tsx') { return this.script.previewPage() ? t('预览') : t('导出'); }
    return t('运行');
  }

  private runHint(): string {
    if (this.script.webExample) { return t('仅本机启动'); }
    if (this.script.language === 'tsx') { return this.script.previewPage() ? t('预览网页') : t('导出 HTML'); }
    return t('独立运行');
  }

  private reading(): boolean { return this.script.section === 'preview'; }

  private typing(): boolean {
    return this.focused && !this.reading() && !IS_PC;
  }

  @Builder
  private code() {
    Column() {
      this.scriptToolbar()
      Divider().strokeWidth(0.5).color(LinuxInk.edge)
      Stack() {
        TextArea({ text: this.script.source, controller: this.controller, placeholder: t('在此编写 {0} 代码', [
          linuxLanguageLabel(this.script.language)]) }).id('linux-script-source')
          .fontFamily('monospace').fontSize(14).lineHeight(21)
          .fontColor(LinuxInk.text).placeholderColor(LinuxInk.muted).caretColor(LinuxInk.mint)
          .padding({ left: 12, right: 12, top: 12, bottom: 10 }).backgroundColor(Color.Transparent)
          .width('100%').height('100%').borderRadius(0).enabled(this.writable)
          .visibility(this.reading() ? Visibility.Hidden : Visibility.Visible)
          .onFocus(() => this.focusInput(true)).onBlur(() => this.focusInput(false))
          .onKeyPreIme((event: KeyEvent) => this.shortcut(event))
          .onChange((value: string, preview?: PreviewText) => {
            this.composing = !!preview?.value;
            if (!this.composing) {
              this.script.source = value;
              if (!value) { this.script.webExample = false; }
              this.script.error = '';
            }
          })
          .onTextSelectionChange((start: number, end: number) => { this.cursor = start; this.selectedEnd = end; })
        if (this.reading()) {
          LinuxSource({ source: this.script.source, language: this.script.language })
        } else if (!this.script.source && !this.focused && this.writable && this.codeHeight >= 282) {
          this.examples()
        }
      }.width('100%').layoutWeight(1)
        .onAreaChange((_old: Area, area: Area) => { this.codeHeight = Number(area.height); })
      if (this.script.source.length > SCRIPT_LIMIT - 500) {
        Text(this.script.source.length + ' / ' + SCRIPT_LIMIT).id('linux-script-length')
          .fontSize(12).fontColor(this.script.source.length > SCRIPT_LIMIT ? '#FF9C98' : LinuxInk.muted)
          .textAlign(TextAlign.End).width('100%').padding({ right: Space.md, bottom: Space.sm })
      }
    }.width('100%').layoutWeight(1).borderRadius(Radius.lg).backgroundColor(LinuxInk.canvas).clip(true)
  }

  private cursorLabel(): string {
    const prefix = this.script.source.slice(0, this.cursor);
    return t('行 {0}，列 {1}', [prefix.split('\n').length, prefix.length - prefix.lastIndexOf('\n')]);
  }

  private keys(): string[] {
    if (this.script.language === 'tsx') { return TSX_KEYS; }
    return this.script.language === 'javascript' ? NODE_KEYS : SCRIPT_KEYS;
  }

  @Builder
  private keyRow() {
    Scroll() {
      Row({ space: 6 }) {
        ForEach(this.keys(), (key: string) => {
          Button(key === 'Outdent' ? '⇤' : key).id('linux-insert-' + key).attributeModifier(linuxKeyStyle)
            .fontSize(key === 'Outdent' || key.length === 1 ? 17 : 13).enabled(!this.composing)
            .accessibilityText(key === 'Tab' ? t('增加缩进') : key === 'Outdent' ? t('减少缩进') :
              key === '←' ? t('向左键') : key === '→' ? t('向右键') : t('插入 {0}', [key]))
            .clickEffect(this.appearance.effectStrength > 0 ? Motion.pressSmall : null)
            // An outside touch collapses TextArea's selection before the click.
            // Capture it during hit testing, but only edit after a confirmed tap.
            .onTouchIntercept((event: TouchEvent) => {
              if (event.type === TouchType.Down) { this.keySelection = this.controller.getSelection(); }
              return HitTestMode.Default;
            })
            .onTouch((event: TouchEvent) => { if (event.type === TouchType.Cancel) { this.keySelection = undefined; } })
            .onClick(() => {
              this.insert(key, this.keySelection);
              this.keySelection = undefined;
            })
        }, (key: string) => key)
      }
    }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).layoutWeight(1).align(Alignment.Start)
  }

  private run(allowWeb: boolean = true): void {
    if (this.script.invalidConfig()) {
      this.script.section = '';
      this.filesCollapsed = false;
      this.script.filesOpen = !this.split;
      return;
    }
    this.getUIContext().getFocusController().clearFocus();
    if (!allowWeb || !this.script.webExample) { this.onRun(); return; }
    if (this.script.outputs.trim()) { this.script.section = 'web'; return; }
    let options: LinuxWebOptions;
    try { options = localWebOptions(this.script.webHost, this.script.webGuest); }
    catch (error) {
      this.script.error = (error as Error).message;
      this.script.section = 'web';
      return;
    }
    this.script.showCode();
    this.onRun(options);
  }

  private exportPage(): void {
    if (this.script.invalidConfig()) { this.run(); }
    else { this.onExport(this.script.htmlExport()); }
  }

  private askSample(): boolean {
    return this.canAsk && !this.showingFiles() && this.codeHeight >= 390 && !this.script.hasDraft() && !this.script.savedPath;
  }

  private inlineAsk(): boolean {
    return !this.askSample() && (this.split || this.toolbarWidth >= (this.inlineWeb() ? 410 : 356));
  }

  private inlineWeb(): boolean {
    return !this.script.webExample && (this.split || (this.toolbarWidth >= 334 && !!this.script.source.trim() &&
      !this.script.outputs.trim() && !this.showingFiles()));
  }

  @Builder
  private more() {
    Menu() {
      if (this.canAsk && !this.inlineAsk() && !this.askSample()) {
        MenuItem({ content: t('请助手帮忙') }).id('linux-script-ask').onClick(() => this.ask())
      }
      if (!this.reading() && this.script.source && this.script.source.length <= SCRIPT_LIMIT) {
        MenuItem({ content: t('高亮代码') }).id('linux-script-preview')
          .onClick(() => { this.getUIContext().getFocusController().clearFocus(); this.script.filesOpen = false; this.script.section = 'preview'; })
      }
      if (!this.split && this.script.previewPage() && this.script.source) {
        MenuItem({ content: t('导出 HTML') }).id('linux-script-export').enabled(this.canRun()).onClick(() => this.exportPage())
      }
      if (this.script.webExample) {
        MenuItem({ content: t('端口与局域网') }).id('linux-script-web').enabled(this.enabledRuntime && this.writable)
          .onClick(() => { this.script.error = ''; this.script.section = 'web'; })
        MenuItem({ content: t('独立运行') }).id('linux-script-isolated').enabled(this.canRun()).onClick(() => this.run(false))
      } else if (!this.inlineWeb()) {
        MenuItem({ content: t('启动 Web 应用') }).id('linux-script-web').enabled(this.enabledRuntime && this.writable)
          .onClick(() => { this.script.error = ''; this.script.section = 'web'; })
      }
      if (this.script.language !== 'tsx') {
        MenuItem({ content: t('保存为工具') }).id('linux-script-save-action').enabled(this.canRun())
          .onClick(() => { this.script.error = ''; this.script.section = 'save'; })
      }
      MenuItem({ content: t('我的工具') }).id('linux-script-actions').enabled(this.enabledRuntime && this.writable)
        .onClick(() => { this.script.error = ''; this.script.section = 'actions'; })
    }
  }

  private showingFiles(): boolean {
    return this.script.filesOpen || (this.split && !this.filesCollapsed);
  }

  private toggleFiles(): void {
    this.getUIContext().getFocusController().clearFocus();
    if (this.split) {
      this.filesCollapsed = this.showingFiles();
      this.script.filesOpen = false;
    } else {
      this.script.section = '';
      this.script.filesOpen = !this.script.filesOpen;
    }
  }

  private fileLabel(): string {
    if (this.showingFiles()) { return this.split ? t('收起文件和参数') : t('返回代码'); }
    const count = this.script.fileCount();
    if (count && !this.split) { return t('文件 · {0}', [count]); }
    return t('文件和参数') + (count ? ' · ' + count : '');
  }

  @Builder
  private shortcuts() {
    Row({ space: Space.xs }) {
      Button(this.fileLabel()).id('linux-script-files').type(ButtonType.Normal).borderRadius(Radius.md)
        .height(IS_PC ? 34 : 44).fontSize(Font.small).padding({ left: 8, right: 8 })
        .constraintSize({ minWidth: 44, maxWidth: this.split ? '58%' : this.showingFiles() ? '100%' : '53%' })
        .labelStyle({ minFontSize: 11, maxFontSize: Font.small, maxLines: 1 })
        .backgroundColor(this.showingFiles() || !!this.script.parameters.trim() || this.script.fileCount() > 0 ?
          this.appearance.accentContainer : $r('app.color.surface'))
        .fontColor(this.showingFiles() || !!this.script.parameters.trim() || this.script.fileCount() > 0 ?
          this.appearance.onAccentContainer : $r('app.color.text_primary'))
        .accessibilityText(this.showingFiles() ? this.fileLabel() : t('文件和参数') +
          (this.script.fileCount() ? ' · ' + this.script.fileCount() : ''))
        .bindTips(t('文件和参数'), { appearingTime: 450 }).enabled(!this.composing).onClick(() => this.toggleFiles())
      if (!this.showingFiles() || this.split) {
        Button(this.packages.pending === 'install' ? t('安装中') : t('依赖')).id('linux-script-packages')
          .type(ButtonType.Normal).height(IS_PC ? 34 : 44).fontSize(Font.small).borderRadius(Radius.md)
          .padding({ left: 8, right: 8 }).constraintSize({ minWidth: 44, maxWidth: this.split ? '40%' : '45%' })
          .labelStyle({ minFontSize: 11, maxFontSize: Font.small, maxLines: 1 })
          .backgroundColor(this.packages.pending === 'install' || this.packages.changed() ?
            this.appearance.accentContainer : $r('app.color.surface'))
          .fontColor(this.packages.pending === 'install' || this.packages.changed() ?
            this.appearance.onAccentContainer : $r('app.color.text_primary'))
          .enabled(!this.composing && !this.script.saving && !!this.workspaceId)
          .accessibilityText(t('工作区依赖')).bindTips(t('工作区依赖'), { appearingTime: 450 }).onClick(() => this.openPackages())
      }
    }.layoutWeight(1)
    if (this.split && this.script.previewPage() && this.script.source) {
      Button(t('导出 HTML')).id('linux-script-export').attributeModifier(Btn.tonalSmall).height(IS_PC ? 34 : 44)
        .enabled(this.canRun()).onClick(() => this.exportPage())
    }
    if (this.inlineWeb()) {
      Button(t('Web 应用')).id('linux-open-web').attributeModifier(Btn.tonalSmall).height(IS_PC ? 34 : 44)
        .padding({ left: 8, right: 8 }).accessibilityText(t('启动 Web 应用'))
        .enabled(this.enabledRuntime && this.writable && !this.composing && !this.script.saving)
        .onClick(() => { this.script.error = ''; this.script.section = 'web'; })
    }
    if (this.canAsk && this.inlineAsk()) {
      IconButton({ icon: $r('sys.symbol.text_bubble_left_2'), label: t('请助手帮忙'), compId: 'linux-script-ask',
        diameter: IS_PC ? 32 : 44, iconSize: 18, onTap: () => this.ask(), disabled: this.composing })
    }
    Button() {
      SymbolGlyph($r('sys.symbol.ellipsis_circle')).fontSize(19).fontColor([$r('app.color.text_primary')])
    }.id('linux-script-more').backgroundColor(Color.Transparent).width(IS_PC ? 32 : 44).height(IS_PC ? 32 : 44)
      .accessibilityText(t('更多')).enabled(!this.composing && !this.script.saving)
      .bindMenu(this.more, { systemMaterial: this.appearance.menu, mask: false })
  }

  @Builder
  private actions() {
    Row({ space: Space.xs }) {
      if (this.typing()) {
        this.keyRow()
      } else {
        this.shortcuts()
      }
      if (this.enabledRuntime) {
        Button() {
          Row({ space: 6 }) {
            if (!this.script.webExample || this.toolbarWidth >= 324) {
              SymbolGlyph(this.script.webExample ? $r('sys.symbol.worldclock') : $r('sys.symbol.play_fill')).fontSize(14)
                .fontColor([this.canRun() ? this.appearance.onAccent : $r('app.color.text_tertiary')])
            }
            Text(this.runLabel()).fontFamily(this.appearance.fontFamily).fontSize(14)
              .fontWeight(FontWeight.Medium).fontColor(this.canRun() ? this.appearance.onAccent : $r('app.color.text_tertiary'))
          }
        }.id('linux-script-run').type(ButtonType.Normal).height(IS_PC ? 34 : 44)
          .backgroundColor(this.canRun() ? this.appearance.accent : $r('app.color.console_key_bottom'))
          .borderRadius(Radius.md).padding({ left: 13, right: 13 }).enabled(this.canRun())
          .accessibilityText(this.runHint())
          .bindTips(this.runHint() + (IS_PC ? ' · Ctrl+Enter' : ''), { appearingTime: 450 })
          .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null).onClick(() => this.run())
      } else {
        Button(t('沙盒')).id('linux-script-manage').attributeModifier(Btn.tonalSmall).height(IS_PC ? 34 : 44)
          .accessibilityText(t('沙盒管理')).bindTips(t('Linux 沙盒不可用或已停用。'), { appearingTime: 450 })
          .onClick(() => this.onManage())
      }
    }.width('100%').onAreaChange((_old: Area, area: Area) => { this.toolbarWidth = Number(area.width); })
  }

  build() {
    Column({ space: Space.sm }) {
      if (this.script.error) { noticeBanner({ appearance: this.appearance, text: this.script.error, compId: 'linux-script-error' }) }
      if (this.script.section === 'save' || this.script.section === 'actions') {
        LinuxActionPanel({ script: this.script, workspaceId: this.workspaceId, threadId: this.threadId, project: this.project,
          writable: this.writable && this.enabledRuntime, showBack: this.showBack, onFocusChange: this.onFocusChange,
          onBack: () => this.script.showCode() }).layoutWeight(1)
      } else if (this.script.section === 'packages' || this.script.section === 'terminal-packages') {
        LinuxPackagesPanel({ draft: this.packages, showBack: this.showBack, threadId: this.threadId, workspaceId: this.workspaceId, project: this.project,
          directory: this.script.inputDirectory(), fromTerminal: this.script.section === 'terminal-packages',
          onListInputs: this.onListInputs, onReadManifest: this.onReadManifest,
          writable: this.writable, onBack: this.onClosePackages, onManage: this.onManage,
          onFocusChange: this.onFocusChange }).layoutWeight(1)
      } else if (this.script.section === 'web-files') {
        LinuxScriptFiles({ script: this.script, writable: this.writable, onListInputs: this.onListInputs, onFile: this.onFile,
          onFocusChange: this.onFocusChange }).layoutWeight(1)
        Button(t('返回启动页')).id('linux-web-files-done').attributeModifier(Btn.tonal).width('100%')
          .onClick(() => { this.script.filesOpen = false; this.script.section = 'web'; })
      } else if (this.script.section === 'web') {
        Scroll() {
          LinuxWebPanel({ script: this.script, writable: this.writable, showBack: this.showBack,
            onStart: (options: LinuxWebOptions) => {
              this.script.webExample = this.script.language !== 'tsx';
              this.script.showCode();
              this.onRun(options);
            },
            onBack: () => this.script.showCode(), onManage: this.onManage, onFocusChange: this.onFocusChange })
        }.layoutWeight(1).width('100%').align(Alignment.Top)
      } else {
        Row({ space: Space.md }) {
          if (this.split || !this.script.filesOpen) {
            Column() { this.code() }.layoutWeight(1).height('100%')
          }
          if (this.showingFiles()) {
            Column() {
              LinuxScriptFiles({ script: this.script, writable: this.writable, onListInputs: this.onListInputs, onFile: this.onFile,
                onFocusChange: this.onFocusChange, onShortcut: (event: KeyEvent) => this.shortcut(event) })
            }.width(this.split ? '35%' : '100%').height('100%')
              .constraintSize(this.split ? { minWidth: 336, maxWidth: 464 } : { maxWidth: '100%' })
          }
        }.width('100%').layoutWeight(1)
      }
      if (!this.script.section || this.reading()) { this.actions() }
    }.width('100%').height('100%').padding({ left: Space.md, right: Space.md, bottom: Space.sm })
      .onKeyEvent((event: KeyEvent) => this.shortcut(event))
  }
}
