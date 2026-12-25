import { showNotice } from '../common/Toast';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { fileIo as fs, picker } from '@kit.CoreFileKit';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { confirmEditorDiscard } from '../common/EditorDiscard';
import { Motion, Radius, Space, Styles } from '../common/Theme';
import { noticeBanner, Segmented } from '../common/Widgets';
import { t } from '../model/I18n';
import { readBounded, writeBytes } from '../services/FileBytes';
import { McpChoice, McpEditorViewModel, McpForm } from '../viewmodel/McpEditorViewModel';
import { McpFormFields } from './McpFormFields';

const EXAMPLE: string = '{\n  "mcpServers": {\n    "docs": {\n      "type": "http",\n      "url": "https://example.com/mcp"\n    }\n  }\n}';

@Component
export struct McpEditorPanel {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink editor: McpEditorViewModel;
  @Prop desktop: boolean = false;
  @Prop oauth: boolean = false;
  @State private viewport: number = 0;
  @State private focused: boolean = false;
  @State private picking: boolean = false;
  retry: () => void = () => {};
  private scroll: Scroller = new Scroller();

  private mode(index: number): void {
    this.getUIContext().getFocusController().clearFocus();
    if (!index && this.editor.issue) {
      confirmEditorDiscard(this.getUIContext(), this.appearance, () => this.editor.discardJson(), () => {});
      return;
    }
    if (index === 1) { this.editor.showJson(); } else { this.editor.showForm(); }
    this.scroll.scrollEdge(Edge.Top);
  }

  private async file(save: boolean): Promise<void> {
    if (this.picking) { return; }
    this.picking = true; this.editor.error = '';
    try {
      const host = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const files = new picker.DocumentViewPicker(host);
      if (save) {
        const template = this.editor.exportText();
        const target = await files.save({ newFileNames: ['mcp.json'] });
        if (!target.length) { return; }
        await writeBytes(target[0], new util.TextEncoder().encodeInto(template + '\n').buffer as ArrayBuffer);
        showNotice(this.getUIContext(), { systemMaterial: this.appearance.surface,
          message: t('已导出模板，已隐藏凭据、启动参数和网址查询参数。') });
        return;
      }
      const source = await files.select({ maxSelectNumber: 1, fileSuffixFilters: ['JSON|.json'] });
      if (!source.length) { return; }
      const file = await fs.open(source[0], fs.OpenMode.READ_ONLY);
      let text = '';
      try {
        const bytes = await readBounded(file.fd, 2 * 1024 * 1024);
        text = util.TextDecoder.create('utf-8', { fatal: true }).decodeToString(new Uint8Array(bytes));
      } finally { await fs.close(file); }
      if (!text.trim()) { throw new Error(t('所选文件为空。')); }
      if (this.editor.dirty && this.editor.text.trim()) {
        confirmEditorDiscard(this.getUIContext(), this.appearance, () => this.editor.input(text), () => {});
      } else { this.editor.input(text); }
    } catch (error) {
      this.editor.error = (save ? t('导出失败：') : t('导入失败：')) + (error as Error).message;
    } finally { this.picking = false; }
  }

  private rowLabel(item: McpChoice): string {
    if (item.issue) { return item.issue; }
    if (item.target && !this.editor.editing) {
      return item.target.name === item.draft.name.trim() ? t('已存在同名服务') : t('与「{0}」地址相同', [item.target.name]);
    }
    const type = item.draft.type === 'stdio' ? 'STDIO' : 'Streamable HTTP';
    return item.draft.enabled === false ? type + ' · ' + t('已停用') : type;
  }

  private optionLabel(item: McpChoice): string {
    return String(item.index + 1) + ' · ' + (item.draft.name.trim() || t('服务名称'));
  }

  @Builder
  action(title: string, id: string, enabled: () => boolean, onTap: () => void) {
    Button(title).id(id).type(ButtonType.Normal).fontSize(14).fontFamily(this.appearance.fontFamily)
      .fontWeight(FontWeight.Medium).fontColor(this.appearance.accent).height(38)
      .padding({ left: 9, right: 9 }).borderRadius(Radius.sm).backgroundColor(Color.Transparent)
      .hoverEffect(HoverEffect.Highlight).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
      .enabled(enabled() && !this.picking).onClick(() => onTap())
  }

  @Builder
  preview(item: McpChoice) {
    Row({ space: 12 }) {
      if (this.editor.review) {
        Checkbox({ name: 'mcp-' + item.index }).id('select-mcp-' + item.index)
          .select(item.checked).enabled(!item.issue).selectedColor(this.appearance.accent)
          .width(20).height(20).margin(0).accessibilityText(item.draft.name)
          .onChange((value) => this.editor.select(item.index, value))
      } else {
        SymbolGlyph(item.issue ? $r('sys.symbol.exclamationmark_circle') : $r('sys.symbol.checkmark_circle_fill'))
          .fontSize(19).fontColor([item.issue ? $r('app.color.danger') : this.appearance.accent])
      }
      Column({ space: 3 }) {
        Text(item.draft.name || t('服务名称')).fontFamily(this.appearance.fontFamily)
          .fontWeight(FontWeight.Medium).fontSize(15).fontColor($r('app.color.text_primary'))
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.rowLabel(item)).fontFamily(this.appearance.fontFamily).fontSize(13).lineHeight(19)
          .fontColor(item.issue ? $r('app.color.danger') : $r('app.color.text_secondary'))
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      if (this.editor.review && !item.issue) {
        Text(!item.checked ? t('跳过') : item.target ? t('覆盖') : t('新增')).fontFamily(this.appearance.fontFamily)
          .fontSize(13).fontColor(item.checked ? this.appearance.accent : $r('app.color.text_secondary'))
      }
    }.width('100%').padding({ left: 14, right: 14, top: 11, bottom: 11 })
      .borderRadius(Radius.lg).backgroundColor($r('app.color.surface'))
      .onClick(() => { if (this.editor.review && !item.issue) { this.editor.select(item.index, !item.checked); } })
  }

  @Builder
  jsonFields() {
    Row({ space: 2 }) {
      this.action(t('导入文件'), 'mcp-import', () => true, () => this.file(false))
      Blank()
      if (!this.editor.text.trim()) {
        this.action(t('填入示例'), 'mcp-example', () => true, () => this.editor.input(EXAMPLE))
      } else {
        this.action(t('格式化'), 'mcp-format', () => !this.editor.issue, () => this.editor.format())
      }
      this.action(t('导出模板'), 'mcp-export', () => this.editor.count > 0, () => this.file(true))
    }.width('100%')
    TextArea({ text: this.editor.text, placeholder: EXAMPLE }).id('mcp-json-editor')
      .attributeModifier(Styles.area).height(Math.max(220, Math.min(460,
        this.viewport - (this.editor.multiple ? 222 : 144)))).padding(14)
      .fontFamily('monospace').fontSize(14).lineHeight(22).fontColor($r('app.color.text_primary'))
      .border({ width: this.focused ? 1.5 : 1, color: this.editor.issue ? $r('app.color.danger') :
        this.focused ? this.appearance.accent : $r('app.color.divider') })
      .borderRadius(Radius.lg).backgroundColor($r('app.color.surface')).accessibilityText(t('MCP JSON 配置'))
      .onFocus(() => { this.focused = true; }).onBlur(() => { this.focused = false; })
      .onChange((value) => this.editor.input(value))
    if (this.editor.issue) {
      noticeBanner({ appearance: this.appearance, text: this.editor.issue, compId: 'mcp-json-error' })
    } else {
      if (this.editor.multiple) {
        Text(t('已选 {0} / {1}', [this.editor.count, this.editor.choices.length]))
          .fontSize(13).fontFamily(this.appearance.fontFamily).fontColor($r('app.color.text_secondary'))
          .width('100%').padding({ top: 6, left: 3 })
      }
      ForEach(this.editor.choices, (item: McpChoice) => {
        this.preview(item)
      }, (item: McpChoice) => JSON.stringify([item.index, item.draft.name, item.draft.type, item.draft.enabled,
        item.target?.id, item.checked, item.issue]))
    }
  }

  @Builder
  formFields() {
    if (this.editor.review) {
      Row({ space: 10 }) {
        if (this.editor.multiple) {
          Select(this.editor.choices.map((item: McpChoice): SelectOption => ({ value: this.optionLabel(item) })))
            .id('mcp-current').selected(this.editor.current).value(this.optionLabel(this.editor.choices[this.editor.current]))
            .font({ size: 15, weight: FontWeight.Medium }).fontColor(this.appearance.accent)
            .layoutWeight(1).height(42).backgroundColor(Color.Transparent)
            .selectedOptionFontColor(this.appearance.accent).selectedOptionBgColor(this.appearance.accentContainer)
            .onSelect((index: number) => { this.editor.current = index; })
        } else {
          Text(this.rowLabel(this.editor.choices[this.editor.current])).fontFamily(this.appearance.fontFamily)
            .fontSize(14).fontColor($r('app.color.text_primary')).layoutWeight(1).padding({ left: 12 })
        }
        Text(this.editor.choices[this.editor.current].checked ?
          this.editor.choices[this.editor.current].target ? t('覆盖') : t('新增') : t('跳过'))
          .fontFamily(this.appearance.fontFamily).fontSize(14).fontColor($r('app.color.text_secondary'))
        Checkbox({ name: 'selected' }).id('mcp-select-current').width(20).height(20).margin(0)
          .select(this.editor.choices[this.editor.current].checked).enabled(!this.editor.choices[this.editor.current].issue)
          .selectedColor(this.appearance.accent).accessibilityText(this.editor.choices[this.editor.current].draft.name)
          .onChange((value) => this.editor.select(this.editor.current, value))
      }.width('100%').padding({ left: 2, right: 14, top: 3, bottom: 3 }).constraintSize({ minHeight: 48 })
        .backgroundColor($r('app.color.surface')).borderRadius(Radius.md)
      if (this.editor.multiple && this.editor.choices[this.editor.current].target) {
        Text(this.rowLabel(this.editor.choices[this.editor.current])).fontFamily(this.appearance.fontFamily)
          .fontSize(13).fontColor($r('app.color.text_secondary')).width('100%')
      }
    }
    // A departing child may still render after the editor switches or disposes its draft array.
    ForEach([this.editor.forms[this.editor.current]], (form: McpForm) => {
      McpFormFields({ form: form, desktop: this.desktop, oauth: this.oauth, saved: !!this.editor.editing,
        onChange: () => this.editor.changed() })
    }, () => String(this.editor.current))
  }

  build() {
    Column() {
      Segmented({ options: [t('表单'), 'JSON'], selected: this.editor.json ? 1 : 0, compIdPrefix: 'mcp-mode',
        controlHeight: this.desktop ? 36 : 40, onSelect: (index) => this.mode(index) })
        .padding({ left: Space.page, right: Space.page, top: Space.sm, bottom: Space.xs })
        .enabled(!this.editor.loading && !this.editor.loadFailed)
      if (this.editor.loading) {
        LoadingProgress().width(28).height(28).color(this.appearance.accent).margin({ top: 32 })
        Blank()
      } else if (this.editor.loadFailed) {
        this.action(t('重试'), 'mcp-retry', () => true, () => this.retry())
        Blank()
      } else {
        Scroll(this.scroll) {
          Column({ space: this.editor.json ? 10 : Space.lg }) {
            if (this.editor.json) { this.jsonFields() } else { this.formFields() }
          }.width('100%').padding({ left: Space.page, right: Space.page, top: this.editor.json ? 0 : Space.sm, bottom: Space.lg })
        }.layoutWeight(1).scrollBar(this.desktop ? BarState.Auto : BarState.Off).align(Alignment.Top)
          .edgeEffect(this.desktop ? EdgeEffect.None : EdgeEffect.Spring)
          .onAreaChange((_previous, current) => { this.viewport = Number(current.height); })
      }
      if (this.editor.error) {
        noticeBanner({ appearance: this.appearance, text: this.editor.error, compId: 'productivity-error',
          margin: { left: Space.page, right: Space.page, bottom: Space.sm } })
      } else if (!this.editor.json && this.editor.dirty && this.editor.choices[this.editor.current]?.issue &&
        (this.editor.review || this.editor.forms[this.editor.current].command || this.editor.forms[this.editor.current].url)) {
        Text(this.editor.choices[this.editor.current].issue).id('mcp-form-issue').fontFamily(this.appearance.fontFamily)
          .fontSize(13).lineHeight(20).fontColor($r('app.color.danger')).width('100%')
          .padding({ left: Space.page, right: Space.page, top: Space.xs, bottom: Space.sm })
      }
    }.width('100%').height('100%').enabled(!this.picking)
  }
}
