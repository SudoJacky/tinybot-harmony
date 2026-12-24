import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { chevronGlyph } from '../common/Chevron';
import { IS_PC } from '../common/DeviceForm';
import { LiquidToggle } from '../common/LiquidToggle';
import { Btn, Font, Motion, Radius, Space } from '../common/Theme';
import { noticeBanner, IconButton, settingsSwitch } from '../common/Widgets';
import { linuxLanguageLabel } from '../model/LinuxLanguage';
import { t } from '../model/I18n';
import { LinuxAction, LinuxParameters, actionFields, parseActionFields } from '../model/LinuxAction';
import { ToolResultError } from '../model/ToolFailure';
import { Cancellation, RunCancelledError } from '../services/Cancellation';
import { LinuxActions, linuxActionDefaults } from '../services/LinuxActions';
import { LinuxReceipt } from '../services/LinuxRuntime';
import { LinuxScript } from '../viewmodel/LinuxScript';
import { LinuxResult, resultFrom } from '../viewmodel/LinuxWorkbenchState';
import { LinuxCodeReview, LinuxInk } from './LinuxSource';

@Component
struct LinuxActionRun {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop item: LinuxAction;
  @Prop writable: boolean = false;
  tools?: LinuxActions;
  onFocusChange: (focused: boolean) => void = () => {};
  onRemove: () => void = () => {};
  @State private fields: Record<string, string> = {};
  @State private invalid: string = '';
  @State private error: string = '';
  @State private output: string = '';
  @State private status: string = '';
  @State private running: boolean = false;
  private cancellation?: Cancellation;

  aboutToAppear(): void { this.reset(); }

  aboutToDisappear(): void {
    this.cancellation?.cancel();
    this.onFocusChange(false);
  }

  private reset(): void {
    this.fields = actionFields(this.item);
    this.invalid = '';
    this.clearResult();
  }

  private clearResult(): void {
    this.error = '';
    this.output = '';
    this.status = '';
  }

  private change(key: string, value: string): void {
    if (this.fields[key] === value) { return; }
    this.fields[key] = value;
    this.clearResult();
    try { parseActionFields(this.item, this.fields); this.invalid = ''; }
    catch (error) { this.invalid = (error as Error).message; }
  }

  private async copy(text: string): Promise<void> {
    const prompt = this.getUIContext().getPromptAction();
    try {
      await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text));
      prompt.showToast({ message: t('已复制') });
    } catch (error) { this.error = t('复制失败：') + (error as Error).message; }
  }

  private showResult(receipt: LinuxResult | LinuxReceipt): void {
    this.output = [receipt.stdout, receipt.stderr, receipt.truncated ? t('输出已截断') : '']
      .filter((s: string | undefined) => !!s).join('\n');
    this.status = typeof receipt.exitCode === 'number' ? t('退出码 {0}', [receipt.exitCode]) : '';
    if (receipt.exitCode !== 0) { this.error = this.status || t('失败'); }
  }

  private async run(): Promise<void> {
    if (this.running || !this.writable || !this.tools || this.invalid) { return; }
    this.getUIContext().getFocusController().clearFocus();
    this.running = true;
    this.cancellation = new Cancellation();
    this.clearResult();
    try {
      const args = parseActionFields(this.item, this.fields);
      this.showResult(await this.tools.run(this.item.id, args, this.cancellation, false));
    } catch (error) {
      if (error instanceof RunCancelledError) { this.status = t('已停止'); }
      else if (error instanceof ToolResultError) {
        const receipt = resultFrom(error.output);
        this.showResult(receipt);
        if (!this.status && receipt.error) { this.error = receipt.error; }
      }
      else { this.error = (error as Error).message; }
    } finally { this.running = false; this.cancellation = undefined; }
  }

  @Builder
  private parameter(key: string) {
    if (typeof this.item.defaults[key] === 'boolean') {
      Row({ space: Space.md }) {
        Text(key).fontFamily('monospace').fontSize(14).fontColor($r('app.color.text_primary')).layoutWeight(1)
        LiquidToggle({ isOn: this.fields[key] === 'true', label: key, compId: 'linux-action-input-' + key,
          disabled: this.running || !this.writable, onChange: (value: boolean) => this.change(key, String(value)) })
      }.width('100%').constraintSize({ minHeight: 44 })
    } else {
      Column({ space: 6 }) {
        Row({ space: Space.sm }) {
          Text(key).fontFamily('monospace').fontSize(14).fontColor($r('app.color.text_primary')).layoutWeight(1)
          Text(typeof this.item.defaults[key] === 'number' ? t('数字') : t('文本')).fontSize(Font.caption)
            .fontFamily(this.appearance.fontFamily).fontColor($r('app.color.text_secondary'))
        }.width('100%')
        TextInput({ text: this.fields[key] }).id('linux-action-input-' + key)
          .height(IS_PC ? 36 : 44).fontFamily('monospace').fontSize(15).borderRadius(Radius.sm)
          .fontColor($r('app.color.text_primary')).backgroundColor($r('app.color.surface_variant'))
          .caretColor(this.appearance.accent).enabled(this.writable && !this.running).accessibilityText(key)
          .onFocus(() => this.onFocusChange(true)).onBlur(() => this.onFocusChange(false))
          .onChange((value: string) => this.change(key, value))
      }.width('100%')
    }
  }

  @Builder
  private results() {
    if (this.error && this.error !== this.status) {
      noticeBanner({ appearance: this.appearance, text: this.error, compId: 'linux-action-failed' })
    }
    if (this.status || this.output) {
      Column() {
        Row({ space: Space.md }) {
          Text(this.status).fontFamily(this.appearance.fontFamily).fontSize(13).layoutWeight(1)
            .fontColor(this.error ? '#FFB4AB' : LinuxInk.mint)
          if (this.output) {
            IconButton({ icon: $r('sys.symbol.rectangle_on_rectangle'), label: t('复制输出'), compId: 'linux-action-copy-result',
              iconSize: 16, diameter: IS_PC ? 32 : 44, tint: LinuxInk.text, fill: LinuxInk.bar, onTap: () => this.copy(this.output) })
          }
        }.width('100%').constraintSize({ minHeight: IS_PC ? 34 : 42 }).padding({ left: 14, right: 4 }).backgroundColor(LinuxInk.bar)
        if (this.output) {
          Scroll() {
            Text(this.output.trimEnd()).id('linux-action-output').fontFamily('monospace').fontSize(14).lineHeight(22)
              .fontColor(LinuxInk.text).copyOption(CopyOptions.LocalDevice).width('100%')
          }.width('100%').constraintSize({ maxHeight: 252 }).padding(Space.md)
            .nestedScroll({ scrollForward: NestedScrollMode.SELF_FIRST, scrollBackward: NestedScrollMode.SELF_FIRST })
        }
      }.width('100%').borderRadius(Radius.lg).clip(true).backgroundColor(LinuxInk.canvas)
    }
  }

  build() {
    Column({ space: Space.md }) {
      Column({ space: Space.md }) {
        Row({ space: Space.sm }) {
          Text(this.item.allowPanels ? t('已允许看板调用') : t('未授权看板')).layoutWeight(1)
            .fontFamily(this.appearance.fontFamily).fontSize(13).fontColor($r('app.color.text_secondary'))
          Button(t('复制工具 ID')).id('linux-action-copy').attributeModifier(Btn.textSmall).height(IS_PC ? 32 : 44)
            .onClick(() => this.copy(this.item.id))
          IconButton({ icon: $r('sys.symbol.trash'), label: t('删除'), compId: 'linux-action-remove',
            tint: $r('app.color.danger'), ghost: true, diameter: IS_PC ? 32 : 44, iconSize: 17,
            disabled: this.running || !this.writable, onTap: this.onRemove })
        }.width('100%')
        if (Object.keys(this.item.defaults).length) {
          Divider().color($r('app.color.divider')).strokeWidth(0.5)
          ForEach(Object.keys(this.item.defaults), (key: string) => {
            this.parameter(key)
          }, (key: string) => this.item.id + ':' + key)
        }
        if (this.invalid) {
          Text(this.invalid).id('linux-action-invalid').fontColor($r('app.color.danger')).fontSize(13).width('100%')
        }
        Row({ space: Space.sm }) {
          if (Object.keys(this.item.defaults).length) {
            Button(t('恢复默认')).id('linux-action-reset').attributeModifier(Btn.tonal).layoutWeight(1)
              .padding({ left: 8, right: 8 }).labelStyle({ minFontSize: 11, maxFontSize: 15, maxLines: 1 })
              .enabled(!this.running && this.writable && Object.keys(this.item.defaults).some((key: string) =>
                this.fields[key] !== String(this.item.defaults[key]))).onClick(() => this.reset())
          }
          if (this.running) {
            Button() {
              Row({ space: Space.sm }) {
                LoadingProgress().width(18).height(18).color($r('app.color.danger'))
                Text(t('停止')).fontSize(Font.small).fontColor($r('app.color.danger'))
              }
            }.id('linux-action-stop').height(44).layoutWeight(1).backgroundColor($r('app.color.danger_container'))
              .onClick(() => this.cancellation?.cancel())
          } else {
            Button(t('运行')).id('linux-action-run').attributeModifier(Btn.primary).height(44).layoutWeight(1)
              .enabled(this.writable && !this.invalid).onClick(() => this.run())
          }
        }.width('100%')
      }.width('100%').padding({ left: 14, right: 14, top: 4, bottom: 14 }).backgroundColor($r('app.color.surface')).borderRadius(Radius.lg)
      this.results()
      LinuxCodeReview({ source: this.item.source, language: this.item.language })
    }.width('100%')
  }
}

@Component
export struct LinuxActionPanel {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink script: LinuxScript;
  @Prop workspaceId: string = '';
  @Prop threadId: string = '';
  @Prop project: boolean = false;
  @Prop writable: boolean = false;
  @Prop showBack: boolean = false;
  onBack: () => void = () => {};
  onFocusChange: (focused: boolean) => void = () => {};
  @State private items: LinuxAction[] = [];
  @State private name: string = '';
  @State private allowPanels: boolean = false;
  @State private configError: string = '';
  @State private defaults: LinuxParameters = {};
  @State private error: string = '';
  @State private busy: boolean = false;
  private visible: boolean = false;
  private tools?: LinuxActions;

  aboutToAppear(): void {
    this.visible = true;
    const id = this.workspaceId;
    this.name = this.script.path.split('/').pop()?.replace(/\.(py|sh)$/i, '') || '';
    this.tools = new LinuxActions(this.getUIContext().getHostContext() as common.UIAbilityContext,
      { id: id, project: this.project, threadId: this.threadId }, () => this.visible && this.writable && this.workspaceId === id);
    if (this.creating()) { this.prepareDraft(); } else { this.reload(); }
  }

  aboutToDisappear(): void { this.visible = false; this.onFocusChange(false); }

  private creating(): boolean { return this.script.section === 'save'; }
  private current(): LinuxAction | undefined { return this.items.find((item) => item.id === this.script.toolId); }

  private async reload(): Promise<void> {
    this.busy = true;
    this.error = '';
    try {
      this.items = await this.tools!.list();
      if (this.visible && this.script.toolId && !this.current()) {
        this.script.toolId = '';
        this.error = t('找不到此工作区的 Linux 工具。');
      }
    } catch (error) { this.error = (error as Error).message; }
    finally { this.busy = false; }
  }

  private prepareDraft(): void {
    this.allowPanels = false;
    this.configError = '';
    try { this.defaults = linuxActionDefaults(this.script.job()); }
    catch (error) { this.configError = (error as Error).message; }
  }

  private async save(): Promise<void> {
    if (!this.visible || !this.writable || this.busy || !this.creating()) { return; }
    this.getUIContext().getFocusController().clearFocus();
    this.busy = true;
    this.error = '';
    try {
      const saved = await this.tools!.save(this.name, this.script.job(), this.allowPanels);
      if (!this.visible || !this.creating()) { return; }
      this.script.toolId = saved.id;
      this.script.section = 'actions';
      this.allowPanels = false;
      this.getUIContext().getPromptAction().showToast({ message: t('已保存') + ' · ' + saved.name });
      await this.reload();
    } catch (error) { this.error = (error as Error).message; }
    finally { this.busy = false; }
  }

  private async remove(item: LinuxAction): Promise<void> {
    if (!this.visible || !this.writable || this.busy || item.id !== this.script.toolId) { return; }
    this.busy = true;
    this.error = '';
    try {
      await this.tools!.remove(item.id);
      if (!this.visible) { return; }
      this.script.toolId = '';
      this.items = this.items.filter((tool: LinuxAction) => tool.id !== item.id);
    } catch (error) { this.error = (error as Error).message; }
    finally { this.busy = false; }
  }

  private confirmRemove(item: LinuxAction): void {
    this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface,
      message: item.allowPanels ? t('删除工具 {0}？使用它的看板将无法再刷新。', [item.name]) :
        t('删除工具「{0}」？', [item.name]),
      primaryButton: { value: t('取消'), action: () => {} },
      secondaryButton: { value: t('删除'), fontColor: $r('app.color.danger'), action: () => this.remove(item) } });
  }

  @Builder
  private editor() {
    Column({ space: Space.md }) {
      Text(t('工具名称')).fontFamily(this.appearance.fontFamily).fontSize(Font.small).fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary')).width('100%')
      TextInput({ text: this.name, placeholder: t('工具名称') }).id('linux-action-name').maxLength(64)
        .accessibilityText(t('工具名称')).enabled(this.writable && !this.busy).height(IS_PC ? 40 : 48)
        .backgroundColor($r('app.color.surface_variant')).fontColor($r('app.color.text_primary')).borderRadius(Radius.md)
        .fontSize(Font.body).caretColor(this.appearance.accent)
        .onFocus(() => this.onFocusChange(true)).onBlur(() => this.onFocusChange(false))
        .onChange((value: string) => { this.name = value; this.error = ''; })
      if (this.configError) {
        Text(this.configError).id('linux-action-config-error').fontSize(13).lineHeight(20)
          .fontColor($r('app.color.danger')).width('100%')
        Button(t('文件和参数')).id('linux-action-files').attributeModifier(Btn.tonal).width('100%')
          .onClick(() => { this.script.section = ''; this.script.filesOpen = true; })
      } else if (Object.keys(this.defaults).length) {
        Column({ space: 5 }) {
          Text(t('默认参数')).fontFamily(this.appearance.fontFamily).fontSize(13).fontColor($r('app.color.text_secondary')).width('100%')
          ForEach(Object.keys(this.defaults), (key: string) => {
            Row({ space: Space.md }) {
              Text(key).fontFamily('monospace').fontSize(13).fontColor($r('app.color.text_secondary'))
                .constraintSize({ maxWidth: '45%' })
              Text(JSON.stringify(this.defaults[key])).fontFamily('monospace').fontSize(14)
                .fontColor($r('app.color.text_primary')).textAlign(TextAlign.End).layoutWeight(1).copyOption(CopyOptions.LocalDevice)
            }.width('100%').alignItems(VerticalAlign.Top)
          }, (key: string) => key)
        }.width('100%')
      }
    }.width('100%').padding(14).backgroundColor($r('app.color.surface')).borderRadius(Radius.lg)
    LinuxCodeReview({ source: this.script.source, language: this.script.language })
    Column() {
      settingsSwitch({ appearance: this.appearance, title: t('允许本工作区的看板调用'), isOn: this.allowPanels,
        compId: 'linux-action-allow-panels', disabled: !this.writable || this.busy || !!this.configError,
        subtitle: this.allowPanels ? t('看板可在前台定时运行此代码，无需逐次确认。脚本使用当前沙盒联网权限。') : '',
        onChange: (value: boolean) => { this.allowPanels = value; } })
    }.width('100%').backgroundColor($r('app.color.surface')).borderRadius(Radius.lg)
  }

  @Builder
  private row(item: LinuxAction) {
    Button() {
      Row({ space: Space.md }) {
        Stack() {
          SymbolGlyph($r('sys.symbol.code_square')).fontSize(20).fontColor([this.appearance.onAccentContainer])
        }.width(40).height(40).borderRadius(Radius.md).backgroundColor(this.appearance.accentContainer)
        Column({ space: 5 }) {
          Text(item.name).fontSize(Font.body).fontFamily(this.appearance.fontFamily).fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary')).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(linuxLanguageLabel(item.language) + ' · ' + t('{0} 项参数', [Object.keys(item.defaults).length]) +
            ' · ' + (item.allowPanels ? t('已允许看板调用') : t('未授权看板')))
            .fontSize(Font.caption).fontFamily(this.appearance.fontFamily).fontColor($r('app.color.text_secondary'))
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        chevronGlyph({ pointing: 'right', subtle: true })
      }.width('100%')
    }.id('linux-action-' + item.id).type(ButtonType.Normal).width('100%').padding(Space.md)
      .borderRadius(Radius.lg).backgroundColor($r('app.color.surface'))
      .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
      .onClick(() => { this.error = ''; this.script.toolId = item.id; })
  }

  @Builder
  private list() {
    if (!this.items.length) {
      Column({ space: Space.lg }) {
        SymbolGlyph($r('sys.symbol.wrench_and_screwdriver')).fontSize(36).fontColor([this.appearance.accent])
        Text(t('此工作区还没有保存的工具。')).fontSize(Font.small).fontFamily(this.appearance.fontFamily)
          .fontColor($r('app.color.text_secondary')).textAlign(TextAlign.Center)
        if (this.script.source.trim() && this.writable) {
          Button(t('保存为工具')).id('linux-action-create').attributeModifier(Btn.tonal)
            .onClick(() => { this.prepareDraft(); this.script.section = 'save'; })
        } else if (this.writable && !this.script.source && !this.script.hasDraft()) {
          Button(t('插入示例')).id('linux-action-example').attributeModifier(Btn.tonal)
            .onClick(() => this.script.insertToolExample())
        } else {
          Button(t('返回代码')).id('linux-action-back-code').attributeModifier(Btn.tonal).onClick(this.onBack)
        }
      }.width('100%').padding({ top: 72, bottom: Space.xl })
    } else {
      ForEach(this.items, (item: LinuxAction) => { this.row(item) }, (item: LinuxAction) => item.id)
    }
  }

  build() {
    Column({ space: Space.md }) {
      Row({ space: Space.sm }) {
        if (this.showBack) {
          IconButton({ chevron: 'left', label: t('返回'), compId: 'linux-actions-back', ghost: true,
            diameter: IS_PC ? 32 : 44, onTap: () => {
              if (this.script.toolId) { this.script.toolId = ''; this.error = ''; } else { this.onBack(); }
            } })
        }
        Text(this.creating() ? t('保存为工具') : this.current()?.name || t('我的工具')).fontSize(Font.title)
          .fontFamily(this.appearance.fontFamily).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
          .layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (!this.creating() && !this.script.toolId && !this.busy && !this.error) {
          Text(this.items.length + ' / 16').fontFamily('monospace').fontSize(13).fontColor($r('app.color.text_secondary'))
        }
      }.width('100%').constraintSize({ minHeight: IS_PC ? 32 : 44 })
        .padding({ left: this.showBack ? 0 : Space.sm, right: Space.sm })
      if (this.error) { noticeBanner({ appearance: this.appearance, text: this.error, compId: 'linux-actions-error' }) }
      Scroll() {
        Column({ space: Space.md }) {
          if (this.creating()) {
            this.editor()
          } else if (this.busy) {
            LoadingProgress().width(28).height(28).color(this.appearance.accent).margin(Space.xl)
          } else if (this.current()) {
            ForEach(this.items.filter((item: LinuxAction) => item.id === this.script.toolId), (item: LinuxAction) => {
              LinuxActionRun({ item: item, tools: this.tools, writable: this.writable, onFocusChange: this.onFocusChange,
                onRemove: () => this.confirmRemove(item) })
            }, (item: LinuxAction) => item.id)
          } else if (this.error) {
            Button(t('重试')).id('linux-actions-retry').attributeModifier(Btn.tonal).onClick(() => this.reload())
          } else {
            this.list()
          }
        }.width('100%').padding({ bottom: Space.sm })
      }.layoutWeight(1).width('100%').align(Alignment.Top).scrollBar(BarState.Auto)
      if (this.creating()) {
        Button(this.busy ? t('保存中…') : t('保存为工具')).id('linux-action-save').attributeModifier(Btn.primary)
          .width('100%').enabled(this.writable && !this.busy && !!this.name.trim() && !this.configError)
          .onClick(() => this.save())
      }
    }.width('100%').height('100%').constraintSize({ maxWidth: 630 })
  }
}
