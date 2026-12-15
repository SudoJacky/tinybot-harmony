import { LinuxWebOptions } from '../services/LinuxWeb';
import { LinuxActionPanel } from './LinuxActionPanel';
import { LinuxInk, LinuxSource } from './LinuxSource';
import { insertWebExample, LinuxWebPanel } from './LinuxWebPanel';
import { KeyCode } from '@kit.InputKit';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { PageEnterFrame } from '../common/AnimatedPage';
import { IS_PC } from '../common/DeviceForm';
import { Btn, Font, Motion, Radius, Space } from '../common/Theme';
import { Banner, IconButton } from '../common/Widgets';
import { t } from '../model/I18n';
import { insertScriptKey, LinuxScript, linuxQuote, SCRIPT_LIMIT } from '../viewmodel/LinuxScript';

const PAIRS: string[] = ['Tab', '()', '[]', '{}', ':', '""', "''", '/', '$', '|'];

@Component
export struct LinuxScriptEditor {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink script: LinuxScript;
  @Prop writable: boolean = false;
  @Prop enabledRuntime: boolean = false;
  @Prop canAsk: boolean = false;
  @Prop project: boolean = false;
  @Prop workspaceId: string = '';
  @Prop threadId: string = '';
  @State private codeHeight: number = 0;
  @State private composing: boolean = false;
  @State private focused: boolean = false;
  @State private cursor: number = 0;
  private selectedEnd: number = 0;
  private controller: TextAreaController = new TextAreaController();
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
    if (event.keyCode === KeyCode.KEYCODE_S) {
      if (this.canSave()) { this.onSave(); }
    } else if (event.keyCode === KeyCode.KEYCODE_ENTER || event.keyCode === KeyCode.KEYCODE_NUMPAD_ENTER) {
      if (this.canRun()) { this.run(); }
    } else { return false; }
    event.stopPropagation();
    return true;
  }

  private insert(key: string): void {
    if (this.composing || !this.writable) { return; }
    const edit = insertScriptKey(this.script.source, this.cursor, this.selectedEnd, key);
    this.script.source = edit.text;
    this.script.error = '';
    this.cursor = edit.cursor;
    this.selectedEnd = edit.cursor;
    // ArkUI applies controlled text on the next layout pass and otherwise
    // moves the caret past both delimiters. Keep a newer edit's cursor intact.
    this.getUIContext().postFrameCallback(new PageEnterFrame(() => {
      if (this.focused && !this.composing && this.script.source === edit.text) {
        this.controller.caretPosition(edit.cursor);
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
  private transfer(input: boolean) {
    Column({ space: 4 }) {
      Row({ space: Space.sm }) {
        Text(input ? t('输入文件') : t('输出文件')).fontFamily(this.appearance.fontFamily).fontSize(Font.small)
          .fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
        Text(input ? (this.script.singleInput ? '/work/input' : '/work/inputs/') :
          (this.script.singleOutput ? '/work/output' : '/work/outputs/')).fontFamily('monospace').fontSize(12)
          .fontColor($r('app.color.text_secondary')).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }.width('100%')
      TextArea({ text: input ? this.script.inputs : this.script.outputs, placeholder:
        (input ? this.script.singleInput : this.script.singleOutput) ? t('工作区相对路径') : t('每行一个工作区相对路径') })
        .id(input ? 'linux-script-inputs' : 'linux-script-outputs').width('100%').layoutWeight(1)
        .fontFamily('monospace').fontSize(13).lineHeight(21).padding(10).borderRadius(Radius.md)
        .fontColor($r('app.color.text_primary')).backgroundColor($r('app.color.surface')).enabled(this.writable)
        .onKeyPreIme((event: KeyEvent) => this.shortcut(event))
        .onChange((value: string) => {
          if (input) { this.script.inputs = value; } else { this.script.outputs = value; }
          this.script.error = '';
        }).onFocus(() => this.onFocusChange(true)).onBlur(() => this.onFocusChange(false))
    }.width('100%').layoutWeight(1)
  }

  @Builder
  private sample(id: string, symbol: Resource, title: string, hint: string, color: string) {
    Button() {
      Row({ space: Space.md }) {
        SymbolGlyph(symbol).fontSize(18).fontColor([color])
        Text(title).fontSize(14).fontFamily(this.appearance.fontFamily).fontColor(LinuxInk.text).layoutWeight(1)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(hint).fontFamily('monospace').fontSize(12).fontColor(LinuxInk.muted)
        SymbolGlyph($r('sys.symbol.plus')).fontSize(13).fontColor([LinuxInk.muted])
      }.width('100%').accessibilityLevel('no-hide-descendants')
    }.id('linux-script-' + id).width('100%').type(ButtonType.Normal).height(IS_PC ? 40 : 50)
      .borderRadius(Radius.md).padding({ left: 14, right: 14 }).backgroundColor(LinuxInk.bar)
      .accessibilityText(t('插入示例') + ' · ' + title + ' · ' + hint).enabled(!this.composing)
      .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
      .onClick(() => {
        if (id === 'server') { insertWebExample(this.script); }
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
    return t('{0} 行', [this.script.source.split('\n').length]);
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
        ForEach(PAIRS, (key: string) => {
          Button(key).type(ButtonType.Normal).id('linux-insert-' + key).width(44).height(44).padding(0)
            .fontSize(14).fontFamily('monospace').fontColor($r('app.color.text_primary'))
            .borderRadius(Radius.sm).backgroundColor($r('app.color.surface')).focusOnTouch(false)
            .border({ width: 0.5, color: $r('app.color.divider') }).enabled(!this.composing)
            .clickEffect(this.appearance.effectStrength > 0 ? Motion.pressSmall : null)
            .onClick(() => this.insert(key))
        }, (key: string) => key)
      }
    }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).width('100%').align(Alignment.Start)
  }

  private run(): void {
    if (this.script.webExample) { this.script.section = 'web'; }
    else { this.onRun(); }
  }

  @Builder
  private more() {
    Menu() {
      if (this.script.webExample) {
        MenuItem({ content: t('独立运行') }).id('linux-script-isolated').enabled(this.canRun()).onClick(() => this.onRun())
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

  @Builder
  private actions() {
    Row({ space: Space.sm }) {
      Button(this.script.filesOpen ? t('返回代码') : t('文件和参数') + (this.script.fileCount() ? ' · ' + this.script.fileCount() : ''))
        .id('linux-script-files').type(ButtonType.Normal).borderRadius(Radius.md)
        .height(IS_PC ? 34 : 44).fontSize(Font.small).padding({ left: 14, right: 14 })
        .backgroundColor(this.script.filesOpen ? this.appearance.accentContainer : $r('app.color.surface'))
        .fontColor(this.script.filesOpen ? this.appearance.onAccentContainer : $r('app.color.text_primary'))
        .enabled(!this.composing).onClick(() => {
          this.getUIContext().getFocusController().clearFocus();
          this.script.section = '';
          this.script.filesOpen = !this.script.filesOpen;
        })
      if (this.canAsk) {
        IconButton({ icon: $r('sys.symbol.text_bubble_left_2'), label: t('请助手帮忙'), compId: 'linux-script-ask',
          diameter: IS_PC ? 32 : 44, iconSize: 18, onTap: () => this.ask(), disabled: this.composing })
      }
      Button() {
        SymbolGlyph($r('sys.symbol.ellipsis_circle')).fontSize(19).fontColor([$r('app.color.text_primary')])
      }.id('linux-script-more').backgroundColor(Color.Transparent).width(IS_PC ? 32 : 44).height(IS_PC ? 32 : 44)
        .accessibilityText(t('更多')).enabled(!this.composing && !this.script.saving).bindMenu(this.more, { systemMaterial: this.appearance.menu, mask: false })
      Blank()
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
        Button(t('沙盒管理')).id('linux-script-manage').attributeModifier(Btn.tonalSmall).onClick(() => this.onManage())
      }
    }.width('100%')
  }

  build() {
    Column({ space: Space.sm }) {
      if (this.script.error) { Banner({ text: this.script.error, compId: 'linux-script-error' }) }
      if (this.script.section === 'save' || this.script.section === 'actions') {
        Scroll() {
          LinuxActionPanel({ script: this.script, workspaceId: this.workspaceId, threadId: this.threadId, project: this.project,
            writable: this.writable, create: this.script.section === 'save', onBack: () => { this.script.section = ''; } })
        }.layoutWeight(1).width('100%').align(Alignment.Top)
      } else if (this.script.section === 'web') {
        Scroll() {
          LinuxWebPanel({ script: this.script, writable: this.writable, onStart: (options: LinuxWebOptions) => this.onRun(options),
            onBack: () => { this.script.section = ''; this.script.filesOpen = false; }, onManage: this.onManage })
        }.layoutWeight(1).width('100%').align(Alignment.Top)
      } else if (this.script.filesOpen) {
        TextInput({ text: this.script.parameters, placeholder: 'TINYBOT_ARGS  {"key":"value"}' })
          .id('linux-script-args').fontFamily('monospace').fontSize(Font.small).enabled(this.writable)
          .onChange((value: string) => { this.script.parameters = value; this.script.error = ''; })
        this.transfer(true)
        this.transfer(false)
      } else {
        this.code()
        if (this.focused && !IS_PC && !this.reading()) { this.keyRow() }
      }
      if (!this.script.section || this.reading()) { this.actions() }
    }.width('100%').height('100%').padding({ left: Space.md, right: Space.md, bottom: Space.sm })
      .onKeyEvent((event: KeyEvent) => this.shortcut(event))
  }
}
