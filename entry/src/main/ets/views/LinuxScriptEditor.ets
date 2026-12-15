import { LinuxWebOptions } from '../services/LinuxWeb';
import { InputListing, LinuxScriptFiles } from './LinuxScriptFiles';
import { LinuxActionPanel } from './LinuxActionPanel';
import { LinuxInk, LinuxSource } from './LinuxSource';
import { LinuxWebPanel } from './LinuxWebPanel';
import { KeyCode } from '@kit.InputKit';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { PageEnterFrame } from '../common/AnimatedPage';
import { IS_PC } from '../common/DeviceForm';
import { Btn, Font, Motion, Radius, Space } from '../common/Theme';
import { Banner, IconButton } from '../common/Widgets';
import { t } from '../model/I18n';
import { insertScriptKey, LinuxScript, linuxQuote, scriptLineLabel, SCRIPT_LIMIT } from '../viewmodel/LinuxScript';
import { linuxKeyStyle } from '../common/LinuxKeyStyle';

const SCRIPT_KEYS: string[] = ['Tab', 'Outdent', '←', '→', '()', '[]', ':', '{}', '""', "''", '/', '$', '|'];

@Component
export struct LinuxScriptEditor {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink script: LinuxScript;
  @Prop writable: boolean = false;
  @Prop enabledRuntime: boolean = false;
  @Prop canAsk: boolean = false;
  @Prop showBack: boolean = false;
  @Prop split: boolean = false;
  @State private filesCollapsed: boolean = false;
  @Prop project: boolean = false;
  @Prop workspaceId: string = '';
  @Prop threadId: string = '';
  @State private codeHeight: number = 0;
  @State private composing: boolean = false;
  @State private focused: boolean = false;
  @State private cursor: number = 0;
  private selectedEnd: number = 0;
  private keySelection?: TextRange;
  private controller: TextAreaController = new TextAreaController();
  onListInputs?: InputListing;
  onFocusChange: (focused: boolean) => void = () => {};
  onNew: () => void = () => {};
  onSave: () => void = () => {};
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
    return this.writable && this.enabledRuntime && !this.composing && !this.script.saving &&
      this.script.source.length <= SCRIPT_LIMIT && !!this.script.source.trim();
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
    this.onAsk(this.script.source.trim() ? linuxQuote(t('帮我检查这段脚本，给出修改后的完整代码。'),
      this.script.source, this.script.language === 'python' ? 'python' : 'sh') :
      t('帮我编写一段在 Linux 沙盒中运行的 {0} 脚本，需求是', [this.script.language === 'python' ? 'Python' : 'Shell']) + ' ');
  }

  @Builder
  private languages() {
    Menu() {
      MenuItem({ content: 'Python' }).id('linux-script-python').selected(this.script.language === 'python').selectIcon(true)
        .onClick(() => this.script.chooseLanguage('python'))
      MenuItem({ content: 'Shell' }).id('linux-script-shell').selected(this.script.language === 'shell').selectIcon(true)
        .onClick(() => this.script.chooseLanguage('shell'))
    }
  }

  @Builder
  private scriptToolbar() {
    Row({ space: Space.xs }) {
      Button() {
        Row({ space: 6 }) {
          Text(this.script.language === 'python' ? 'Python' : 'Shell').fontSize(14)
            .fontWeight(FontWeight.Medium).fontColor(LinuxInk.mint)
          SymbolGlyph($r('sys.symbol.chevron_down')).fontSize(10).fontColor([LinuxInk.mint])
        }
      }.id('linux-script-language').type(ButtonType.Normal).backgroundColor(Color.Transparent)
        .height(IS_PC ? 36 : 44).padding({ left: 12, right: 6 }).borderRadius(Radius.sm)
        .accessibilityText(this.script.language === 'python' ? 'Python' : 'Shell')
        .enabled(this.writable && !this.script.saving && !this.composing)
        .bindMenu(this.languages, { systemMaterial: this.appearance.menu, mask: false })
      Divider().vertical(true).height(16).color(LinuxInk.edge)
      TextInput({ text: this.script.path, placeholder: this.script.language === 'python' ? 'main.py' : 'main.sh' })
        .id('linux-script-path').fontFamily('monospace').fontSize(13).height(IS_PC ? 32 : 44).layoutWeight(1)
        .fontColor(LinuxInk.text).placeholderColor(LinuxInk.muted).caretColor(LinuxInk.mint)
        .backgroundColor(Color.Transparent).padding({ left: 6, right: 2 })
        .accessibilityText(t('脚本路径')).enabled(this.writable && !this.script.saving)
        .onKeyPreIme((event: KeyEvent) => this.shortcut(event))
        .onFocus(() => this.onFocusChange(true)).onBlur(() => this.onFocusChange(false))
        .onChange((path: string) => { this.script.path = path; this.script.error = ''; })
      if (this.script.saving) {
        LoadingProgress().width(16).height(16).color(LinuxInk.mint).accessibilityText(t('保存中…'))
      } else if (this.script.dirty()) {
        Row().width(6).height(6).borderRadius(3).backgroundColor('#FFCA83').accessibilityText(t('未保存'))
      }
      IconButton({ icon: $r('sys.symbol.square_and_arrow_down'), iconSize: 18, diameter: IS_PC ? 32 : 44,
        fill: LinuxInk.bar, tint: LinuxInk.text, label: IS_PC ? t('保存') + ' · Ctrl+S' : t('保存到工作区'),
        compId: 'linux-script-save', disabled: !this.canSave(), onTap: this.onSave })
      IconButton({ icon: $r('sys.symbol.plus'), iconSize: 16, diameter: IS_PC ? 32 : 44, label: t('新建脚本'),
        fill: LinuxInk.bar, tint: LinuxInk.text, compId: 'linux-script-new',
        disabled: !this.writable || this.script.saving || this.composing, onTap: this.onNew })
    }.width('100%').padding({ right: 4 }).height(IS_PC ? 40 : 48).backgroundColor(LinuxInk.bar)
  }

  @Builder
  private sample(id: string, symbol: Resource, title: string, hint: string, color: string) {
    Button() {
      Row({ space: Space.md }) {
        SymbolGlyph(symbol).fontSize(18).fontColor([color])
        Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center, justifyContent: FlexAlign.SpaceBetween }) {
          Text(title).fontSize(14).fontFamily(this.appearance.fontFamily).fontColor(LinuxInk.text).padding({ right: 6 })
          Text(hint).fontFamily('monospace').fontSize(12).fontColor(LinuxInk.muted)
        }.layoutWeight(1)
        SymbolGlyph($r('sys.symbol.plus')).fontSize(13).fontColor([LinuxInk.muted])
      }.width('100%').accessibilityLevel('no-hide-descendants')
    }.id('linux-script-' + id).width('100%').type(ButtonType.Normal).constraintSize({ minHeight: IS_PC ? 40 : 50 })
      .borderRadius(Radius.md).padding({ left: 14, right: 14, top: 6, bottom: 6 }).backgroundColor(LinuxInk.bar)
      .accessibilityText(t('插入示例') + ' · ' + title + ' · ' + hint).enabled(!this.composing)
      .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
      .onClick(() => {
        if (id === 'server') { this.script.insertWebExample(); }
        else if (id === 'tool') { this.script.insertToolExample(); }
        else { this.script.example(id === 'csv'); }
      })
  }

  @Builder
  private examples() {
    Column({ space: Space.sm }) {
      Text(t('插入示例')).fontFamily(this.appearance.fontFamily).fontSize(12).fontColor(LinuxInk.muted)
        .margin({ left: 6, bottom: 2 })
      if (this.script.language === 'python') {
        this.sample('example', $r('sys.symbol.externaldrive'), t('查询 SQLite'), '6 × 7', '#BCA7F6')
        if (!this.script.fileCount() && !this.script.singleOutput) {
          this.sample('csv', $r('sys.symbol.square_grid_2x2'), t('生成 CSV'), 'report.csv', LinuxInk.mint)
        }
        if (!this.script.outputs.trim()) {
          this.sample('server', $r('sys.symbol.worldclock'), t('温度换算'), t('Web 应用'), '#98CCFF')
        }
        if (!this.script.fileCount() && !this.script.parameters.trim() && this.codeHeight >= 354) {
          this.sample('tool', $r('sys.symbol.wrench_and_screwdriver'), t('计算合计'), t('带参数的工具'), '#FFCA83')
        }
      } else {
        this.sample('example', $r('sys.symbol.code_square'), t('查看系统信息'), 'uname', LinuxInk.mint)
      }
    }.constraintSize({ maxWidth: 440 }).width('100%').padding({ left: 16, right: 16 })
      .alignItems(HorizontalAlign.Start)
  }

  private reading(): boolean { return this.script.section === 'preview'; }

  private modeLabel(): string {
    if (this.script.source.length > SCRIPT_LIMIT - 500) { return this.script.source.length + ' / ' + SCRIPT_LIMIT; }
    if (this.focused) { return this.cursorLabel(); }
    if (!this.script.source) { return t('独立任务'); }
    return scriptLineLabel(this.script.source);
  }

  @Builder
  private code() {
    Column() {
      this.scriptToolbar()
      Divider().strokeWidth(0.5).color(LinuxInk.edge)
      Stack() {
        TextArea({ text: this.script.source, controller: this.controller, placeholder: t('在此编写 {0} 代码', [
          this.script.language === 'python' ? 'Python' : 'Shell']) }).id('linux-script-source')
          .fontFamily('monospace').fontSize(IS_PC ? 14 : 15).lineHeight(IS_PC ? 22 : 24)
          .fontColor(LinuxInk.text).placeholderColor(LinuxInk.muted).caretColor(LinuxInk.mint)
          .padding({ left: 14, right: 14, top: 12, bottom: 10 }).backgroundColor(Color.Transparent)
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
      Divider().strokeWidth(0.5).color(LinuxInk.edge)
      Row({ space: Space.sm }) {
        Text('/work').fontSize(12).fontFamily('monospace').fontColor(LinuxInk.mint)
        Text(this.modeLabel()).id('linux-script-position').fontFamily(this.appearance.fontFamily).fontSize(12)
          .fontColor(this.script.source.length > SCRIPT_LIMIT ? '#FF9C98' : LinuxInk.muted)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
        if (this.script.source && this.script.source.length <= SCRIPT_LIMIT) {
          Button() {
            Row({ space: 6 }) {
              SymbolGlyph(this.reading() ? $r('sys.symbol.pencil_tip') : $r('sys.symbol.eye')).fontSize(15)
                .fontColor([LinuxInk.mint])
              Text(this.reading() ? t('编辑') : t('预览')).fontSize(13).fontColor(LinuxInk.mint)
            }
          }.type(ButtonType.Normal).backgroundColor(Color.Transparent).height(IS_PC ? 34 : 44)
            .id('linux-script-preview').padding({ left: 12, right: 12 }).enabled(!this.composing)
            .accessibilityText(this.reading() ? t('编辑脚本') : t('预览代码'))
            .onClick(() => {
              this.getUIContext().getFocusController().clearFocus();
              this.script.section = this.reading() ? '' : 'preview';
            })
        }
      }.width('100%').height(IS_PC ? 34 : 44).padding({ left: 14, right: 4 }).backgroundColor(LinuxInk.bar)
    }.width('100%').layoutWeight(1).borderRadius(Radius.lg).backgroundColor(LinuxInk.canvas).clip(true)
  }

  private cursorLabel(): string {
    const prefix = this.script.source.slice(0, this.cursor);
    return t('行 {0}，列 {1}', [prefix.split('\n').length, prefix.length - prefix.lastIndexOf('\n')]);
  }

  @Builder
  private keyRow() {
    Scroll() {
      Row({ space: 6 }) {
        ForEach(SCRIPT_KEYS, (key: string) => {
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
    }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).width('100%').align(Alignment.Start)
  }

  private run(allowWeb: boolean = true): void {
    if (this.script.configError('inputs') || this.script.configError('outputs') || this.script.configError('args')) {
      this.script.section = '';
      this.filesCollapsed = false;
      this.script.filesOpen = !this.split;
      return;
    }
    if (allowWeb && this.script.webExample) { this.script.section = 'web'; }
    else { this.onRun(); }
  }

  @Builder
  private more() {
    Menu() {
      if (this.script.webExample) {
        MenuItem({ content: t('独立运行') }).id('linux-script-isolated').enabled(this.canRun()).onClick(() => this.run(false))
      } else {
        MenuItem({ content: t('启动 Web 应用') }).id('linux-script-web').enabled(this.enabledRuntime && this.writable)
          .onClick(() => { this.script.error = ''; this.script.section = 'web'; })
      }
      MenuItem({ content: t('保存为工具') }).id('linux-script-save-action').enabled(this.canRun())
        .onClick(() => { this.script.error = ''; this.script.section = 'save'; })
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

  @Builder
  private wideActions() {
    Button(t('我的工具')).id('linux-open-tools').attributeModifier(Btn.textSmall).height(IS_PC ? 34 : 44)
      .enabled(this.enabledRuntime && this.writable && !this.composing && !this.script.saving)
      .onClick(() => { this.script.error = ''; this.script.section = 'actions'; })
    Button(t('保存为工具')).id('linux-save-tool').attributeModifier(Btn.textSmall).height(IS_PC ? 34 : 44)
      .enabled(this.canRun()).onClick(() => { this.script.error = ''; this.script.section = 'save'; })
    if (this.script.webExample) {
      Button(t('独立运行')).id('linux-run-isolated').attributeModifier(Btn.tonalSmall).height(IS_PC ? 34 : 44)
        .enabled(this.canRun()).onClick(() => this.run(false))
    } else {
      Button(t('Web 应用')).id('linux-open-web').attributeModifier(Btn.tonalSmall).height(IS_PC ? 34 : 44)
        .enabled(this.enabledRuntime && this.writable && !this.composing && !this.script.saving)
        .onClick(() => { this.script.error = ''; this.script.section = 'web'; })
    }
  }

  @Builder
  private actions() {
    Row({ space: Space.xs }) {
      Row() {
        Button(this.showingFiles() ? (this.split ? t('收起文件和参数') : t('返回代码')) : t('文件和参数') + (this.script.fileCount() ? ' · ' + this.script.fileCount() : ''))
          .id('linux-script-files').type(ButtonType.Normal).borderRadius(Radius.md)
          .height(IS_PC ? 34 : 44).fontSize(Font.small).padding({ left: 12, right: 12 })
          .constraintSize({ maxWidth: '100%' }).labelStyle({ minFontSize: 11, maxFontSize: Font.small, maxLines: 1 })
          .backgroundColor(this.showingFiles() || !!this.script.parameters.trim() || this.script.fileCount() > 0 ?
            this.appearance.accentContainer : $r('app.color.surface'))
          .fontColor(this.showingFiles() || !!this.script.parameters.trim() || this.script.fileCount() > 0 ?
            this.appearance.onAccentContainer : $r('app.color.text_primary'))
          .enabled(!this.composing).onClick(() => this.toggleFiles())
      }.layoutWeight(1)
      if (this.canAsk) {
        IconButton({ icon: $r('sys.symbol.text_bubble_left_2'), label: t('请助手帮忙'), compId: 'linux-script-ask',
          diameter: IS_PC ? 32 : 44, iconSize: 18, onTap: () => this.ask(), disabled: this.composing })
      }
      if (this.split) {
        this.wideActions()
      } else {
        Button() {
          SymbolGlyph($r('sys.symbol.ellipsis_circle')).fontSize(19).fontColor([$r('app.color.text_primary')])
        }.id('linux-script-more').backgroundColor(Color.Transparent).width(IS_PC ? 32 : 44).height(IS_PC ? 32 : 44)
          .accessibilityText(t('更多')).enabled(!this.composing && !this.script.saving).bindMenu(this.more, { systemMaterial: this.appearance.menu, mask: false })
      }
      if (this.enabledRuntime) {
        Button() {
          Row({ space: 6 }) {
            SymbolGlyph(this.script.webExample ? $r('sys.symbol.worldclock') : $r('sys.symbol.play_fill')).fontSize(14)
              .fontColor([this.canRun() ? this.appearance.onAccent : $r('app.color.text_tertiary')])
            Text(this.script.webExample ? 'Web' : t('运行')).fontFamily(this.appearance.fontFamily).fontSize(14)
              .fontWeight(FontWeight.Medium).fontColor(this.canRun() ? this.appearance.onAccent : $r('app.color.text_tertiary'))
          }
        }.id('linux-script-run').type(ButtonType.Normal).height(IS_PC ? 34 : 44)
          .backgroundColor(this.canRun() ? this.appearance.accent : $r('app.color.console_key_bottom'))
          .borderRadius(Radius.md).padding({ left: 16, right: 16 }).enabled(this.canRun())
          .accessibilityText(this.script.webExample ? t('启动 Web 应用') : t('独立运行'))
          .bindTips((this.script.webExample ? t('启动 Web 应用') : t('独立运行')) + (IS_PC ? ' · Ctrl+Enter' : ''), { appearingTime: 450 })
          .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null).onClick(() => this.run())
      } else {
        Button(t('沙盒')).id('linux-script-manage').attributeModifier(Btn.tonalSmall).height(IS_PC ? 34 : 44)
          .accessibilityText(t('沙盒管理')).bindTips(t('Linux 沙盒不可用或已停用。'), { appearingTime: 450 })
          .onClick(() => this.onManage())
      }
    }.width('100%')
  }

  build() {
    Column({ space: Space.sm }) {
      if (this.script.error) { Banner({ text: this.script.error, compId: 'linux-script-error' }) }
      if (this.script.section === 'save' || this.script.section === 'actions') {
        LinuxActionPanel({ script: this.script, workspaceId: this.workspaceId, threadId: this.threadId, project: this.project,
          writable: this.writable && this.enabledRuntime, showBack: this.showBack, onFocusChange: this.onFocusChange,
          onBack: () => this.script.showCode() }).layoutWeight(1)
      } else if (this.script.section === 'web') {
        Scroll() {
          LinuxWebPanel({ script: this.script, writable: this.writable, showBack: this.showBack,
            onStart: (options: LinuxWebOptions) => this.onRun(options),
            onBack: () => this.script.showCode(), onManage: this.onManage, onFocusChange: this.onFocusChange })
        }.layoutWeight(1).width('100%').align(Alignment.Top)
      } else {
        Row({ space: Space.md }) {
          if (this.split || !this.script.filesOpen) {
            Column() { this.code() }.layoutWeight(1).height('100%')
          }
          if (this.showingFiles()) {
            Column() {
              LinuxScriptFiles({ script: this.script, writable: this.writable, onListInputs: this.onListInputs,
                onFocusChange: this.onFocusChange, onShortcut: (event: KeyEvent) => this.shortcut(event) })
            }.width(this.split ? '35%' : '100%').height('100%')
              .constraintSize(this.split ? { minWidth: 336, maxWidth: 464 } : { maxWidth: '100%' })
          }
        }.width('100%').layoutWeight(1)
        if (this.focused && !IS_PC && !this.reading()) { this.keyRow() }
      }
      if (!this.script.section || this.reading()) { this.actions() }
    }.width('100%').height('100%').padding({ left: Space.md, right: Space.md, bottom: Space.sm })
      .onKeyEvent((event: KeyEvent) => this.shortcut(event))
  }
}
