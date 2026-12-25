import { PageEnterFrame } from '../common/AnimatedPage';
import { PageStyles } from '../common/PageStyles';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { systemMaterialAttribute } from '../common/MaterialAttributes';
import { t } from '../model/I18n';
import { common } from '@kit.AbilityKit';
import { picker } from '@kit.CoreFileKit';
import { ChatViewModel } from '../viewmodel/ChatViewModel';
import { SkillEditorViewModel } from '../viewmodel/SkillEditorViewModel';
import { skillCharacters } from '../model/SkillReading';
import { MAX_SKILL_TEXT, MAX_SKILL_REFERENCE, SkillFile } from '../model/Skills';
import { builtinSkillInfo } from '../model/SkillReferences';
import { readSkillImport } from '../services/SkillImport';
import { SkillFilePage, localSkillFile, skillFileIcon, skillFileLabel } from './SkillFiles';
import { Btn, Font, Radius, Space, Styles } from '../common/Theme';
import { noticeBanner, BottomBar, emptyState, Segmented } from '../common/Widgets';

@Component
export struct SkillEditorPanel {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink app: ChatViewModel;
  @ObjectLink editor: SkillEditorViewModel;
  onSaved: (name: string) => void = () => {};
  onFile: (file: SkillFilePage) => void = () => {};
  @State private importing: boolean = false;
  @State private saving: boolean = false;
  @State private references: boolean = false;
  @State private editing: boolean = false;
  @State private wide: boolean = false;
  @State private query: string = '';
  @State private limit: number = 40;
  private list: Scroller = new Scroller();
  private formScroll: Scroller = new Scroller();
  private bodyFocused: boolean = false;
  private alive: boolean = false;

  aboutToAppear(): void { this.alive = true; }
  aboutToDisappear(): void { this.alive = false; }

  private idle(): boolean {
    return !this.importing && !this.saving && !this.app.sharedBusy;
  }

  private select(index: number): void {
    if (!this.idle()) { return; }
    this.getUIContext().getFocusController().clearFocus();
    this.references = index === 2;
    if (!this.references) { this.editor.switchSource(index === 1); }
  }

  private async save(): Promise<void> {
    if (!this.idle()) { return; }
    this.saving = true;
    try {
      if (await this.app.saveSkill()) {
        if (this.alive) { this.onSaved(this.editor.savedName); }
      } else if (this.editor.invalidField && this.alive) {
        this.references = false;
        this.getUIContext().postFrameCallback(new PageEnterFrame(() => {
          if (this.alive && this.editor.invalidField && !this.references) {
            this.getUIContext().getFocusController().requestFocus(this.editor.invalidField);
          }
        }));
      }
    } finally { this.saving = false; }
  }

  private confirmSave(): void {
    const original = this.app.extensions.skills.find((skill) => skill.name === this.editor.originalName);
    const bundled = original ? builtinSkillInfo(original) : undefined;
    if (!bundled?.resources?.length && !bundled?.userGuide) { this.save(); return; }
    this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface, title: t('保存为自定义技能？'),
      message: t('修改后将无法继续读取随应用提供的内置资料，也不会再随应用更新。'),
      primaryButton: { value: t('继续编辑'), action: () => {} },
      secondaryButton: { value: t('保存更改'), action: () => this.save() } });
  }

  private confirmImport(reference: boolean): void {
    if (!(reference ? this.editor.referenceText.length : this.editor.documentChanged)) { this.importText(reference); return; }
    this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface, title: t('替换当前内容？'),
      message: reference ? t('导入后将替换正在编辑的文件内容。') : t('导入后将替换当前的 SKILL.md，保留参考文件。'),
      primaryButton: { value: t('取消'), action: () => {} },
      secondaryButton: { value: t('选择文件'), action: () => this.importText(reference) } });
  }

  private async importText(reference: boolean): Promise<void> {
    if (!this.idle()) { return; }
    this.importing = true;
    this.editor.clearError();
    this.editor.referenceError = '';
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const options: picker.DocumentSelectOptions = { maxSelectNumber: 1 };
      if (!reference) { options.fileSuffixFilters = ['.md']; }
      const selected = await new picker.DocumentViewPicker(context).select(options);
      if (selected.length === 0) { return; }
      const text = await readSkillImport(selected[0], reference);
      if (reference) {
        if (!this.editor.referencePath.trim()) {
          const filename = decodeURIComponent(selected[0].split('/').pop() || '').split('/').pop();
          if (filename) { this.editor.referencePath = 'references/' + filename; }
        }
        this.editor.referenceText = text;
      } else {
        const raw = this.editor.sourceMode;
        this.editor.importDocument(text);
        if (raw) { this.editor.switchSource(true); }
      }
    } catch (error) {
      const message = t('导入失败：') + (error as Error).message;
      if (reference) { this.editor.referenceError = message; } else { this.editor.error = message; }
    } finally { this.importing = false; }
  }

  private openReference(path?: string): void {
    this.getUIContext().getFocusController().clearFocus();
    const file = this.editor.files.find((entry) => entry.path === path);
    if (file?.asset) {
      const original = this.app.extensions.skills.find((item) => item.name === this.editor.originalName);
      this.onFile(localSkillFile(file, original?.source?.archive));
      return;
    }
    this.editor.beginReference(file);
    this.editing = true;
  }

  private dismissReference(action: DismissSheetAction): void {
    if (this.importing) { return; }
    if (!this.editor.referenceChanged) { this.editor.beginReference(); action.dismiss(); return; }
    this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface, title: t('放弃未保存的修改？'),
      message: t('此文件的修改将丢失。'),
      primaryButton: { value: t('继续编辑'), action: () => {} },
      secondaryButton: { value: t('放弃'), fontColor: $r('app.color.danger'),
        action: () => { this.editor.beginReference(); action.dismiss(); } } });
  }

  private remove(file: SkillFile): void {
    this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface, title: t('移除参考文件？'),
      message: file.path, primaryButton: { value: t('取消'), action: () => {} },
      secondaryButton: { value: t('移除'), fontColor: $r('app.color.danger'), action: () => {
        this.editor.files = this.editor.files.filter((item) => item.path !== file.path);
        if (!this.editor.files.length) { this.query = ''; }
      } } });
  }

  private matches(): SkillFile[] {
    const key = this.query.trim().toLowerCase();
    if (!key) { return this.editor.files; }
    const words = key.split(/\s+/);
    return this.editor.files.filter((item) => words.every((word) => item.path.toLowerCase().includes(word)));
  }

  @Builder
  label(title: string) {
    Text(title).fontFamily(this.appearance.fontFamily).fontWeight(FontWeight.Medium).fontSize(14)
      .fontColor($r('app.color.text_primary')).padding({ left: 4 })
  }

  private preview(): void {
    this.getUIContext().getFocusController().clearFocus();
    this.onFile(localSkillFile({ path: 'SKILL.md', content: this.editor.document }));
  }

  @Builder
  documentActions(reference: boolean) {
    if (!reference && (this.editor.sourceMode ? this.editor.sourceText.length : this.editor.body.length)) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.eye')).fontSize(16).fontColor([this.appearance.accent]).accessibilityLevel('no')
          Text(t('预览')).fontSize(13).fontWeight(FontWeight.Medium)
            .fontFamily(this.appearance.fontFamily).fontColor(this.appearance.accent)
        }
      }.id('preview-skill').height(44).padding({ left: 8, right: 8 }).backgroundColor(Color.Transparent)
        .enabled(this.idle()).onClick(() => this.preview())
    }
    Button({ type: ButtonType.Normal }) {
      Row({ space: 5 }) {
        SymbolGlyph($r('sys.symbol.square_and_arrow_down')).fontSize(15).fontColor([this.appearance.accent]).accessibilityLevel('no')
        Text(this.importing ? t('导入中…') : t('从文件导入')).fontSize(13).fontWeight(FontWeight.Medium)
          .fontFamily(this.appearance.fontFamily).fontColor(this.appearance.accent)
      }
    }.id(reference ? 'import-reference' : 'import-skill').height(44).padding({ left: 8, right: 4 })
      .backgroundColor(Color.Transparent).enabled(this.idle()).onClick(() => this.confirmImport(reference))
  }

  @Builder
  fieldError(field: string) {
    if (this.editor.invalidField === field) {
      Text(this.editor.error).fontFamily(this.appearance.fontFamily).fontSize(13).fontColor($r('app.color.danger'))
        .id('skill-error').width('100%').padding({ left: Space.xs, top: 6 })
    }
  }

  @Builder
  form() {
    Scroll(this.formScroll) {
      Column({ space: Space.md }) {
        Column() {
          Row() {
            this.label(t('调用名'))
            Blank()
            this.documentActions(false)
          }.width('100%')
          Row({ space: 3 }) {
            Text('/skill:').fontFamily('monospace').fontSize(15).fontColor(this.appearance.accent)
            TextInput({ text: this.editor.name, placeholder: t('例如，周报助手') }).id('skill-name').attributeModifier(Styles.input)
              .backgroundColor(Color.Transparent).fontFamily(this.appearance.fontFamily).padding({ left: 0, right: 12 })
              .maxLength(128).layoutWeight(1).enabled(this.idle()).accessibilityText(t('调用名'))
              .onChange((value: string) => { this.editor.name = value; this.editor.clearError(); })
          }.width('100%').padding({ left: 14 }).borderRadius(Radius.md).backgroundColor($r('app.color.surface_variant'))
          this.fieldError('skill-name')
          Row() { this.label(t('适用场景')) }.width('100%').margin({ top: Space.lg, bottom: Space.sm })
          TextArea({ text: this.editor.description, placeholder: t('例如，把一周的工作记录整理成周报') })
            .id('skill-description').attributeModifier(Styles.area).fontSize(15).lineHeight(22)
            .backgroundColor($r('app.color.surface_variant')).fontFamily(this.appearance.fontFamily).borderRadius(Radius.md)
            .padding(14).height(88).maxLength(8192).enabled(this.idle()).accessibilityText(t('适用场景'))
            .onChange((value: string) => { this.editor.description = value; this.editor.clearError(); })
          this.fieldError('skill-description')
          Row() {
            this.label(t('工作步骤'))
            Blank()
            Text(skillCharacters(this.editor.body.length)).fontSize(Font.caption).fontColor($r('app.color.text_tertiary'))
          }.width('100%').margin({ top: Space.lg, bottom: Space.sm }).padding({ right: 4 })
          TextArea({ text: this.editor.body, placeholder: t('例如，提取本周进展、遇到的问题和下周计划，按项目分组输出。') })
            .id('skill-body').attributeModifier(Styles.area).fontFamily(this.appearance.fontFamily).fontSize(15).lineHeight(23)
            .backgroundColor($r('app.color.surface_variant')).borderRadius(Radius.md).height(this.wide ? 300 : 204).padding(14)
            .maxLength(MAX_SKILL_TEXT).enabled(this.idle()).accessibilityText(t('工作步骤'))
            .onFocus(() => { this.bodyFocused = true; this.formScroll.scrollEdge(Edge.Bottom); })
            .onBlur(() => { this.bodyFocused = false; })
            .onChange((value: string) => { this.editor.body = value; this.editor.clearError(); })
          this.fieldError('skill-body')
        }.width('100%').padding({ left: Space.lg, right: Space.lg, top: Space.xs, bottom: Space.lg })
          .backgroundColor($r('app.color.surface')).borderRadius(Radius.lg)
        Row({ space: Space.md }) {
          Column({ space: 3 }) {
            Text(t('仅手动调用')).fontFamily(this.appearance.fontFamily).fontWeight(FontWeight.Medium)
              .fontSize(15).fontColor($r('app.color.text_primary'))
            Text(t('仅当你在对话里选中时才使用')).fontFamily(this.appearance.fontFamily)
              .fontSize(13).lineHeight(18).fontColor($r('app.color.text_secondary'))
          }.alignItems(HorizontalAlign.Start).layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.editor.manualOnly }).id('skill-manual')
            .attributeModifier(Styles.toggle).attributeModifier(systemMaterialAttribute<ToggleAttribute>(this.appearance.control))
            .selectedColor(this.appearance.accent).enabled(this.idle()).accessibilityText(t('仅手动调用'))
            .onChange((value: boolean) => { this.editor.manualOnly = value; this.editor.clearError(); })
        }.width('100%').padding(Space.lg).borderRadius(Radius.lg).backgroundColor($r('app.color.surface'))
      }.width('100%').padding({ top: Space.md, bottom: Space.lg })
    }.scrollBar(BarState.Off).width('100%').layoutWeight(1).align(Alignment.Top)
      .onAreaChange((old, area) => {
        if (this.bodyFocused && Number(area.height) < Number(old.height)) { this.formScroll.scrollEdge(Edge.Bottom); }
      })
  }

  @Builder
  raw() {
    Row() {
      Text(skillCharacters(this.editor.sourceText.length)).fontSize(13).fontColor($r('app.color.text_secondary'))
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
      Blank()
      this.documentActions(false)
    }.width('100%').padding({ left: 4 })
    TextArea({ text: this.editor.sourceText, placeholder: t("---\nname: my-skill\ndescription: …\n---\n\n指令正文") })
      .id('skill-document').attributeModifier(Styles.area).backgroundColor($r('app.color.surface'))
      .fontFamily('monospace').fontSize(14).lineHeight(22).padding(16).layoutWeight(1).borderRadius(Radius.lg)
      .maxLength(MAX_SKILL_TEXT).enabled(this.idle()).accessibilityText('SKILL.md').margin({ bottom: Space.md })
      .onChange((value: string) => { this.editor.sourceText = value; this.editor.clearError(); })
  }

  @Builder
  referenceSheet() {
    Column() {
      Column({ space: Space.sm }) {
        this.label(t('相对路径'))
        TextInput({ text: this.editor.referencePath, placeholder: 'references/guide.md' }).attributeModifier(Styles.input)
          .id('skill-reference-path').fontFamily(this.appearance.fontFamily).backgroundColor($r('app.color.surface'))
          .maxLength(1024).enabled(this.idle()).accessibilityText(t('相对路径'))
          .onChange((value: string) => { this.editor.referencePath = value; this.editor.referenceError = ''; })
        Row() {
          this.label(t('文件内容'))
          Blank()
          this.documentActions(true)
        }.width('100%')
        TextArea({ text: this.editor.referenceText, placeholder: t('粘贴参考内容，或从文件导入') })
          .id('skill-reference-text').attributeModifier(Styles.area).fontFamily(this.appearance.fontFamily).fontSize(14)
          .lineHeight(22).layoutWeight(1).padding(14).maxLength(MAX_SKILL_REFERENCE).backgroundColor($r('app.color.surface'))
          .enabled(this.idle()).accessibilityText(t('文件内容'))
          .onChange((value: string) => { this.editor.referenceText = value; this.editor.referenceError = ''; })
        if (this.editor.referenceError) { noticeBanner({ appearance: this.appearance, text: this.editor.referenceError }) }
      }.padding({ left: Space.page, right: Space.page, top: Space.sm, bottom: Space.md })
        .alignItems(HorizontalAlign.Start).width('100%').layoutWeight(1)
      BottomBar({ sheet: true }) {
        Button(t('保存文件编辑')).id('save-skill-reference').attributeModifier(Btn.primary).width('100%')
          .enabled(this.idle()).onClick(() => {
            if (this.editor.saveReference()) {
              this.editing = false;
              this.query = '';
            }
          })
      }
    }.height('100%').width('100%')
  }

  @Builder
  files() {
    if (this.editor.files.length) {
      Row({ space: Space.sm }) {
        Search({ value: this.query, placeholder: this.wide ? t('搜索文件名或路径') : t('搜索文件') }).id('editor-file-search')
          .accessibilityText(t('搜索文件名或路径'))
          .textFont({ family: this.appearance.fontFamily, size: 15 }).placeholderFont({ family: this.appearance.fontFamily, size: 15 })
          .height(44).borderRadius(Radius.md).backgroundColor($r('app.color.surface')).fontColor($r('app.color.text_primary'))
          .placeholderColor($r('app.color.text_tertiary')).layoutWeight(1)
          .onSubmit(() => this.getUIContext().getFocusController().clearFocus())
          .onChange((value) => { this.query = value; this.limit = 40; this.list.scrollToIndex(0); })
        Button({ type: ButtonType.Normal }) {
          SymbolGlyph($r('sys.symbol.plus')).fontSize(20).fontColor([this.appearance.accent])
        }.id('new-skill-reference').height(44).width(44).backgroundColor(this.appearance.accentContainer)
          .borderRadius(Radius.md).accessibilityText(t('添加参考文件')).enabled(this.idle()).onClick(() => this.openReference())
      }.width('100%').margin({ top: Space.md, bottom: Space.md })
    }
    if (this.matches().length) {
      List({ scroller: this.list, space: Space.sm }) {
        ForEach(this.matches().slice(0, this.limit), (file: SkillFile, index: number) => {
          ListItem() {
            Row() {
              Row({ space: Space.md }) {
                skillFileIcon({ appearance: this.appearance, path: file.path })
                Row() { skillFileLabel({ appearance: this.appearance, path: file.path, query: this.query }) }.layoutWeight(1)
                SymbolGlyph(file.asset ? $r('sys.symbol.chevron_right') : $r('sys.symbol.square_and_pencil'))
                  .fontSize(16).fontColor([$r('app.color.text_secondary')])
              }.layoutWeight(1).constraintSize({ minHeight: 56 }).padding({ top: Space.sm, bottom: Space.sm, left: Space.lg, right: Space.sm })
                .id('edit-reference-' + index).accessibilityGroup(true).hoverEffect(HoverEffect.Highlight).enabled(this.idle())
                .onClick(() => this.openReference(file.path))
              Button({ type: ButtonType.Circle }) {
                SymbolGlyph($r('sys.symbol.trash')).fontSize(17).fontColor([$r('app.color.text_secondary')])
              }.id('remove-reference-' + index).width(44).height(44).backgroundColor(Color.Transparent)
                .accessibilityText(t('移除') + ' ' + file.path).enabled(this.idle()).onClick(() => this.remove(file))
            }.width('100%').padding({ right: 6 }).backgroundColor($r('app.color.surface')).borderRadius(Radius.md)
          }
        }, (file: SkillFile, index: number) => index + '/' + file.path)
      }.layoutWeight(1).width('100%').margin({ bottom: Space.md })
        .onScrollStart(() => this.getUIContext().getFocusController().clearFocus())
        .onReachEnd(() => { if (this.limit < this.matches().length) { this.limit += 40; } })
    } else {
      Column() {
        if (this.query.trim()) {
          emptyState({ appearance: this.appearance, icon: $r('sys.symbol.magnifyingglass'), title: t('没有匹配的文件'),
            actionLabel: t('清除筛选'), onAction: () => { this.query = ''; } })
        } else {
          emptyState({ appearance: this.appearance, icon: $r('sys.symbol.folder_badge_plus'), title: t('还没有参考文件'),
            actionLabel: t('添加参考文件'), actionId: 'new-skill-reference', onAction: () => this.openReference() })
        }
      }.layoutWeight(1).width('100%').justifyContent(FlexAlign.Center)
    }
  }

  build() {
    Column() {
      Column() {
        Segmented({ options: [t('表单'), 'SKILL.md', t('文件 · {0}', [this.editor.files.length])],
          selected: this.references ? 2 : this.editor.sourceMode ? 1 : 0, controlHeight: 40,
          optionIds: ['skill-form-tab', 'skill-source-tab', 'skill-files-tab'], minLabelSize: 11,
          onSelect: (index: number) => this.select(index) })
        if (this.references) { this.files() } else if (this.editor.sourceMode) { this.raw() } else { this.form() }
      }.padding({ left: Space.page, right: Space.page, top: Space.sm }).layoutWeight(1).width('100%')
      BottomBar() {
        Column({ space: Space.sm }) {
          if (this.editor.error && (this.editor.sourceMode || !this.editor.invalidField)) {
            noticeBanner({ appearance: this.appearance, text: this.editor.error, compId: 'skill-error' })
          }
          Button(this.saving ? t('正在保存…') : this.editor.originalName ? t('保存更改') : t('创建并启用'))
            .id('save-skill').attributeModifier(Btn.primary).width('100%')
            .enabled(this.idle() && !this.app.saveError && (!this.editor.originalName || this.editor.hasChanges))
            .onClick(() => this.confirmSave())
        }.width('100%')
      }
    }.width('100%').height('100%').attributeModifier(PageStyles.form)
      .onAreaChange((_old, area) => { this.wide = Number(area.width) >= 580; })
      .bindSheet($$this.editing, this.referenceSheet(), {
        title: { title: this.editor.editingPath ? t('编辑参考文件') : t('添加参考文件') },
        radius: Radius.sheet, preferType: this.wide ? SheetType.CENTER : SheetType.BOTTOM, dragBar: !this.wide,
        detents: [SheetSize.LARGE], keyboardAvoidMode: SheetKeyboardAvoidMode.RESIZE_ONLY,
        backgroundColor: $r('app.color.page_background'), onWillDismiss: (action: DismissSheetAction) => this.dismissReference(action)
      })
  }
}
