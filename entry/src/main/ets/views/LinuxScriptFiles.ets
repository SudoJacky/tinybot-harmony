import { AppearanceStyle } from '../common/AppearanceStyle';
import { IS_PC } from '../common/DeviceForm';
import { Btn, Font, Radius, Space } from '../common/Theme';
import { noticeBanner, IconButton, settingsSwitch } from '../common/Widgets';
import { t } from '../model/I18n';
import { Cancellation } from '../services/Cancellation';
import { sortWorkspaceEntries, WorkspaceEntry, WorkspaceListing } from '../services/WorkspaceFiles';
import { LinuxScript } from '../viewmodel/LinuxScript';

export type InputListing = (directory: string, signal: Cancellation, offset: number) => Promise<WorkspaceListing>;
export type ManifestReader = (path: string) => Promise<string>;

@Component
export struct LinuxInputPicker {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop writable: boolean = false;
  @Prop single: boolean = false;
  @Prop title: string = '';
  @Prop hint: string = '';
  @Prop initialDirectory: string = '';
  accept: (name: string) => boolean = () => true;
  isEntry: (path: string) => boolean = () => false;
  hasInput: (path: string) => boolean = () => false;
  onAdd: (paths: string[]) => void = () => {};
  onListInputs?: InputListing;
  onClose: () => void = () => {};
  @State private entries: WorkspaceEntry[] = [];
  @State private picked: string[] = [];
  @State private directory: string = '';
  @State private next: number = -1;
  @State private error: string = '';
  @State private loadFailed: boolean = false;
  @State private pending: boolean = false;
  private request?: Cancellation;
  private scroller: Scroller = new Scroller();

  aboutToAppear(): void { this.list(this.initialDirectory); }
  aboutToDisappear(): void { this.request?.cancel(); }

  private async list(directory: string, offset: number = 0): Promise<void> {
    this.request?.cancel();
    const request = new Cancellation();
    this.request = request;
    this.pending = true;
    this.loadFailed = false;
    this.error = '';
    this.directory = directory;
    if (offset === 0) {
      if (this.entries.length) { this.scroller.scrollEdge(Edge.Top); }
      this.entries = [];
      this.next = -1;
    }
    try {
      const listing: Promise<WorkspaceListing> = this.onListInputs!(directory, request, offset);
      const page = await listing;
      if (request.cancelled) { return; }
      const entries = page.entries.filter((item: WorkspaceEntry) => item.kind === 'directory' || this.accept(item.name));
      this.entries = sortWorkspaceEntries(this.entries.concat(entries), { field: 'name', descending: false });
      this.next = page.nextOffset ?? -1;
    } catch (error) {
      if (!request.cancelled) { this.loadFailed = true; this.error = (error as Error).message; }
    } finally {
      if (!request.cancelled) { this.pending = false; }
    }
  }

  private path(entry: WorkspaceEntry): string {
    return this.directory ? this.directory + '/' + entry.name : entry.name;
  }

  private included(entry: WorkspaceEntry): boolean {
    return entry.kind === 'file' && (this.hasInput(this.path(entry)) || this.isEntry(this.path(entry)));
  }

  private availableFiles(): string[] {
    return this.entries.filter((item: WorkspaceEntry) => item.kind === 'file' && !this.included(item))
      .map((item: WorkspaceEntry) => this.path(item));
  }

  private selectedAll(): boolean {
    const picked = new Set<string>(this.picked);
    return this.availableFiles().every((path: string) => picked.has(path));
  }

  private toggleAll(): void {
    const files = this.availableFiles();
    const picked = new Set<string>(this.picked);
    if (files.every((path: string) => picked.has(path))) {
      for (const path of files) { picked.delete(path); }
    } else {
      for (const path of files) { picked.add(path); }
    }
    this.picked = Array.from(picked);
    this.error = '';
  }

  private select(entry: WorkspaceEntry): void {
    if (!this.writable) { return; }
    const path = this.path(entry);
    if (entry.kind === 'directory') { this.list(path); return; }
    this.error = '';
    if (this.single) { this.add([path]); return; }
    if (this.picked.includes(path)) { this.picked = this.picked.filter((item: string) => item !== path); }
    else { this.picked = this.picked.concat([path]); }
  }

  private add(paths: string[]): void {
    if (!this.writable || !paths.length) { return; }
    try {
      this.onAdd(paths);
      this.onClose();
    } catch (error) { this.error = (error as Error).message; }
  }

  build() {
    Column({ space: Space.sm }) {
      Row({ space: Space.sm }) {
        if (this.directory) {
          IconButton({ chevron: 'left', compId: 'linux-input-up', label: t('上一级'),
            onTap: () => this.list(this.directory.split('/').slice(0, -1).join('/')) })
        }
        Text(this.directory || this.title || t('选择输入文件')).fontFamily(this.appearance.fontFamily).fontSize(Font.title)
          .fontWeight(FontWeight.Medium).layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontColor($r('app.color.text_primary'))
        if (!this.single && !this.pending && !this.loadFailed && this.next < 0 && this.availableFiles().length > 1) {
          Button(this.selectedAll() ? t('取消全选') : t('全选')).id('linux-input-all')
            .attributeModifier(Btn.textSmall).height(IS_PC ? 32 : 44).enabled(this.writable)
            .onClick(() => this.toggleAll())
        }
        IconButton({ icon: $r('sys.symbol.xmark'), iconSize: 16, compId: 'linux-input-close',
          label: t('关闭'), onTap: this.onClose })
      }.width('100%')
      if (this.hint) {
        Text(this.hint).id('linux-input-hint').fontSize(Font.small).fontColor($r('app.color.text_secondary'))
          .width('100%').maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis }).copyOption(CopyOptions.LocalDevice)
      }
      if (this.error) { noticeBanner({ appearance: this.appearance, text: this.error }) }
      List({ scroller: this.scroller }) {
        ForEach(this.entries, (entry: WorkspaceEntry) => {
          ListItem() {
            Button() {
              Row({ space: Space.md }) {
                SymbolGlyph(entry.kind === 'directory' ? $r('sys.symbol.folder') : $r('sys.symbol.doc'))
                  .fontSize(18).fontColor([this.appearance.accent]).accessibilityLevel('no')
                Text(entry.name).layoutWeight(1).fontFamily(this.appearance.fontFamily).fontSize(Font.small)
                  .fontColor($r('app.color.text_primary')).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
                if (entry.kind === 'directory') {
                  SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(13).fontColor([$r('app.color.text_secondary')])
                } else if (this.isEntry(this.path(entry))) {
                  Text(t('入口脚本')).fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
                } else if (this.included(entry) || this.picked.includes(this.path(entry))) {
                  SymbolGlyph($r('sys.symbol.checkmark')).fontSize(15).fontColor([this.appearance.accent])
                } else {
                  SymbolGlyph($r('sys.symbol.plus')).fontSize(14).fontColor([this.appearance.accent])
                }
              }.width('100%')
            }.id('linux-input-' + entry.name).type(ButtonType.Normal).borderRadius(Radius.sm)
              .width('100%').constraintSize({ minHeight: 52 }).padding(Space.sm).enabled(this.writable && !this.included(entry))
              .accessibilitySelected(this.included(entry) || this.picked.includes(this.path(entry)))
              .backgroundColor(Color.Transparent).onClick(() => this.select(entry))
          }
        }, (entry: WorkspaceEntry) => this.directory + '/' + entry.name)
        if (this.pending) {
          ListItem() { LoadingProgress().width(28).height(28).color(this.appearance.accent) }
        } else if (this.next >= 0 || this.loadFailed) {
          ListItem() {
            Button(this.loadFailed ? t('重试') : t('加载更多')).attributeModifier(Btn.textSmall)
              .onClick(() => this.list(this.directory, Math.max(0, this.next)))
          }
        } else if (!this.entries.length) {
          ListItem() {
            Text(this.title ? t('当前目录没有匹配的清单文件。') : t('这里还没有文件')).fontSize(Font.small).fontColor($r('app.color.text_secondary'))
              .textAlign(TextAlign.Center).width('100%').padding(Space.xl)
          }
        }
      }.layoutWeight(1).width('100%').scrollBar(BarState.Auto)
      if (!this.single) {
        Button(t('添加所选文件（{0}）', [this.picked.length])).id('linux-input-add').attributeModifier(Btn.primary)
          .width('100%').enabled(this.writable && !!this.picked.length).onClick(() => this.add(this.picked))
      }
    }.width('100%').height('100%').padding(Space.lg)
  }
}

@Component
export struct LinuxScriptFiles {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink script: LinuxScript;
  @Prop writable: boolean = false;
  onListInputs?: InputListing;
  onFile: (path: string) => void = () => {};
  onFocusChange: (focused: boolean) => void = () => {};
  onShortcut: (event: KeyEvent) => boolean = () => false;
  @State private choosing: boolean = false;
  @State private inputsOpen: boolean = false;
  @State private inputHint: string = '';
  @State private editing: string = '';
  @State private typingPaths: boolean = false;
  @State private outputsOpen: boolean | undefined = undefined;
  @State private argsOpen: boolean | undefined = undefined;

  aboutToAppear(): void {
    this.typingPaths = !this.onListInputs || !!this.script.configError('inputs');
    // Treat stderr as a hint only. The picker still starts at the saved entry.
    this.inputHint = this.script.inputHint;
    this.inputsOpen = !!this.inputHint || !!this.script.inputs.trim() || this.typingPaths;
    this.script.inputHint = '';
    if (this.inputHint && this.writable && !this.typingPaths && (!this.script.singleInput || !this.script.inputs.trim())) {
      this.choosing = true;
    }
  }

  aboutToDisappear(): void { this.onFocusChange(false); }

  @Builder
  private picker() {
    LinuxInputPicker({ single: this.script.singleInput, writable: this.writable, onListInputs: this.onListInputs,
      initialDirectory: this.script.inputDirectory(), hint: this.inputHint,
      hasInput: (path: string) => this.script.hasInput(path), isEntry: (path: string) => this.script.isEntry(path),
      onAdd: (paths: string[]) => {
        this.script.addInputs(paths);
        this.script.error = '';
        this.inputHint = '';
        this.typingPaths = false;
      },
      onClose: () => { this.choosing = false; } })
  }

  private update(field: string, text: string): void {
    if (field === 'args') { this.script.parameters = text; }
    else if (field === 'inputs') { this.script.inputs = text; this.inputHint = ''; }
    else { this.script.outputs = text; }
    this.script.error = '';
  }

  private location(id: string): string {
    if (id === 'args') { return 'TINYBOT_ARGS · JSON'; }
    if (id === 'inputs') { return t('工作区') + ' → ' + (this.script.singleInput ? '/work/input' : '/work/inputs/'); }
    return (this.script.oneOutput() ? '/work/output' : '/work/outputs/') + ' → ' + t('工作区');
  }

  private placeholder(id: string): string {
    if (id === 'args') { return '{"key": "value"}'; }
    if (id === 'outputs' && this.script.language === 'tsx') { return t('留空预览，或填入页面路径，如 index.html'); }
    const single = id === 'inputs' ? this.script.singleInput : this.script.oneOutput();
    return single ? t('工作区相对路径') : t('每行一个工作区相对路径');
  }

  @Builder
  private editor(id: string, title: string) {
    Column({ space: Space.sm }) {
      Text(this.location(id)).fontFamily('monospace').fontSize(12).fontColor($r('app.color.text_secondary'))
        .copyOption(CopyOptions.LocalDevice)
      TextArea({ text: id === 'args' ? this.script.parameters : id === 'inputs' ? this.script.inputs : this.script.outputs,
        placeholder: this.placeholder(id) }).id('linux-script-' + id)
        .width('100%').constraintSize({ minHeight: id === 'args' || (id === 'outputs' && this.script.oneOutput()) ? 52 : 76, maxHeight: 160 })
        .fontFamily('monospace').fontSize(14).lineHeight(22).padding(Space.md)
        .backgroundColor($r('app.color.surface_variant')).fontColor($r('app.color.text_primary'))
        .placeholderColor($r('app.color.text_tertiary')).caretColor(this.appearance.accent)
        .border({ width: 1, radius: Radius.sm, color: this.editing === id ? this.appearance.accent : Color.Transparent })
        .accessibilityText(title + ' · ' + this.location(id)).accessibilityDescription(this.placeholder(id))
        .enabled(this.writable).onKeyPreIme((event: KeyEvent) => this.onShortcut(event))
        .onFocus(() => {
          if (id === 'args') { this.argsOpen = true; }
          if (id === 'outputs') { this.outputsOpen = true; }
          this.editing = id;
          this.onFocusChange(true);
        })
        .onBlur(() => { this.editing = ''; this.onFocusChange(false); })
        .onChange((text: string) => this.update(id, text))
      if (this.script.configError(id)) {
        Text(this.script.configError(id)).id('linux-' + id + '-error').fontColor($r('app.color.danger')).fontSize(Font.caption)
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding({ bottom: Space.md })
  }

  @Builder
  private inputOptions() {
    if (!this.script.autoDirectory() || this.inputsOpen || this.script.inputs.trim() || this.script.configError('inputs')) {
      this.inputs()
    } else {
      Button() {
        Row() {
          Text(t('额外输入文件')).fontSize(Font.body).fontColor($r('app.color.text_primary')).layoutWeight(1)
          SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(12).fontColor([$r('app.color.text_secondary')])
        }.width('100%')
      }.id('linux-extra-inputs').type(ButtonType.Normal).backgroundColor(Color.Transparent)
        .width('100%').height(IS_PC ? 44 : 54).padding(0).onClick(() => { this.inputsOpen = true; })
    }
  }

  @Builder
  private inputs() {
    Row({ space: Space.xs }) {
      Text(this.script.autoDirectory() ? t('额外输入文件') : t('输入文件')).fontFamily(this.appearance.fontFamily).fontSize(Font.body).fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary')).layoutWeight(1)
      if (this.onListInputs && this.writable) {
        Button(this.typingPaths ? t('完成') : t('填写路径')).id('linux-input-paths')
          .attributeModifier(Btn.textSmall).height(IS_PC ? 34 : 44)
          .enabled(!this.script.configError('inputs')).onClick(() => {
            this.getUIContext().getFocusController().clearFocus();
            this.typingPaths = !this.typingPaths;
          })
        if (!this.script.singleInput || !this.script.inputs.trim()) {
          Button(t('添加文件')).id('linux-pick-input').attributeModifier(Btn.tonalSmall).height(IS_PC ? 34 : 44)
            .onClick(() => { this.getUIContext().getFocusController().clearFocus(); this.choosing = true; })
        }
      }
    }.width('100%').constraintSize({ minHeight: IS_PC ? 46 : 60 })
    if (this.inputHint && !this.choosing) {
      Text(this.inputHint).width('100%').fontSize(Font.small).fontColor($r('app.color.text_secondary'))
        .padding({ bottom: Space.md }).copyOption(CopyOptions.LocalDevice)
    }
    if (this.typingPaths || this.script.configError('inputs')) {
      this.editor('inputs', t('输入文件'))
    } else {
      ForEach(this.script.inputFiles(), (path: string) => {
        Row({ space: Space.sm }) {
          Row({ space: Space.sm }) {
            SymbolGlyph($r('sys.symbol.doc')).fontSize(16).fontColor([this.appearance.accent])
            Text(path).fontFamily('monospace').fontSize(13).fontColor($r('app.color.text_primary')).layoutWeight(1)
              .wordBreak(WordBreak.BREAK_ALL).copyOption(CopyOptions.LocalDevice)
            SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(12).fontColor([$r('app.color.text_secondary')])
          }.id('linux-input-open-' + path).padding({ top: 6, bottom: 6, right: 4 }).layoutWeight(1)
            .constraintSize({ minHeight: IS_PC ? 36 : 44 }).accessibilityGroup(true).accessibilityText(t('打开') + ' ' + path)
            .parallelGesture(TapGesture().onAction(() => this.onFile(path)))
          if (this.writable) {
            IconButton({ icon: $r('sys.symbol.xmark'), iconSize: 13, diameter: IS_PC ? 32 : 44, ghost: true,
              label: t('移除 {0}', [path]), compId: 'linux-input-remove-' + path, onTap: () => this.script.removeInput(path) })
          }
        }.width('100%').constraintSize({ minHeight: IS_PC ? 36 : 44 })
      }, (path: string) => path)
    }
  }

  private expanded(id: string): boolean {
    if (this.script.configError(id)) { return true; }
    return id === 'args' ? this.argsOpen ?? !!this.script.parameters.trim() : this.outputsOpen ?? !!this.script.outputs.trim();
  }

  @Builder
  private optional(id: string, title: string) {
    Divider().color($r('app.color.divider')).strokeWidth(0.5)
    Button() {
      Row({ space: Space.sm }) {
        Text(title).fontFamily(this.appearance.fontFamily).fontSize(Font.body).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
        Text(this.expanded(id) ? '' : id === 'args' ? this.script.parameters.trim() || 'JSON' : this.script.outputs.trim())
          .fontFamily('monospace').fontSize(13).fontColor($r('app.color.text_secondary'))
          .textAlign(TextAlign.End).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          .ellipsisMode(EllipsisMode.CENTER).layoutWeight(1)
        SymbolGlyph(this.expanded(id) ? $r('sys.symbol.chevron_down') : $r('sys.symbol.chevron_right')).fontSize(12)
          .fontColor([$r('app.color.text_secondary')])
      }.width('100%')
    }.id('linux-toggle-' + id).type(ButtonType.Normal).padding(0).borderRadius(Radius.sm)
      .height(IS_PC ? 44 : 54).width('100%').backgroundColor(Color.Transparent)
      .accessibilityText(title).accessibilitySelected(this.expanded(id))
      .onClick(() => {
        this.getUIContext().getFocusController().clearFocus();
        if (this.script.configError(id)) { return; }
        if (id === 'args') { this.argsOpen = !this.expanded(id); }
        else { this.outputsOpen = !this.expanded(id); }
      })
    if (this.expanded(id)) {
      this.editor(id, title)
    }
  }

  build() {
    Scroll() {
      Column() {
        if (this.script.projectDirectory()) {
          settingsSwitch({ appearance: this.appearance, title: t('自动导入项目文件'), subtitle: this.script.projectDirectory() + '/',
            compId: 'linux-project-files', disabled: !this.writable, isOn: this.script.projectFiles,
            onChange: (value: boolean) => { this.script.projectFiles = value; this.script.error = ''; } })
        }
        Column() {
          if (this.script.projectDirectory()) { Divider().strokeWidth(0.5).color($r('app.color.divider')) }
          this.inputOptions()
          if (this.script.section !== 'web-files' || this.script.outputs.trim() || this.editing === 'outputs') {
            this.optional('outputs', t('输出文件'))
          }
          this.optional('args', t('参数'))
        }.width('100%').padding({ left: Space.lg, right: Space.md })
      }.width('100%').constraintSize({ maxWidth: 680 })
        .backgroundColor($r('app.color.surface')).borderRadius(Radius.lg)
    }.width('100%').height('100%').scrollBar(BarState.Auto).align(Alignment.Top)
      .bindSheet($$this.choosing, this.picker(), { radius: Radius.sheet, height: '72%', dragBar: true,
        showClose: false, backgroundColor: $r('app.color.surface') })
  }
}
