import { AppearanceStyle } from '../common/AppearanceStyle';
import { IS_PC } from '../common/DeviceForm';
import { Btn, Font, Radius, Space } from '../common/Theme';
import { Banner, IconButton } from '../common/Widgets';
import { t } from '../model/I18n';
import { Cancellation } from '../services/Cancellation';
import { sortWorkspaceEntries, WorkspaceEntry, WorkspaceListing } from '../services/WorkspaceFiles';
import { LinuxScript } from '../viewmodel/LinuxScript';

export type InputListing = (directory: string, signal: Cancellation, offset: number) => Promise<WorkspaceListing>;

@Component
struct InputPicker {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink script: LinuxScript;
  @Prop writable: boolean = false;
  onListInputs?: InputListing;
  onClose: () => void = () => {};
  @State private entries: WorkspaceEntry[] = [];
  @State private directory: string = '';
  @State private next: number = -1;
  @State private error: string = '';
  @State private pending: boolean = false;
  private request?: Cancellation;
  private scroller: Scroller = new Scroller();

  aboutToAppear(): void { this.list(''); }
  aboutToDisappear(): void { this.request?.cancel(); }

  private async list(directory: string, offset: number = 0): Promise<void> {
    this.request?.cancel();
    const request = new Cancellation();
    this.request = request;
    this.pending = true;
    this.error = '';
    this.directory = directory;
    if (offset === 0) {
      if (this.entries.length) { this.scroller.scrollEdge(Edge.Top); }
      this.entries = [];
      this.next = -1;
    }
    try {
      const page = await this.onListInputs!(directory, request, offset);
      if (request.cancelled) { return; }
      this.entries = sortWorkspaceEntries(this.entries.concat(page.entries), { field: 'name', descending: false });
      this.next = page.nextOffset ?? -1;
    } catch (error) {
      if (!request.cancelled) { this.error = (error as Error).message; }
    } finally {
      if (!request.cancelled) { this.pending = false; }
    }
  }

  private included(entry: WorkspaceEntry): boolean {
    return entry.kind === 'file' && this.script.hasInput(this.directory ? this.directory + '/' + entry.name : entry.name);
  }

  private select(entry: WorkspaceEntry): void {
    if (!this.writable) { return; }
    const path = this.directory ? this.directory + '/' + entry.name : entry.name;
    if (entry.kind === 'directory') { this.list(path); return; }
    try {
      this.script.addInput(path);
      this.script.error = '';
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
        Text(this.directory || t('选择输入文件')).fontFamily(this.appearance.fontFamily).fontSize(Font.title)
          .fontWeight(FontWeight.Medium).layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontColor($r('app.color.text_primary'))
        IconButton({ icon: $r('sys.symbol.xmark'), iconSize: 16, compId: 'linux-input-close',
          label: t('关闭'), onTap: this.onClose })
      }.width('100%')
      if (this.error) { Banner({ text: this.error }) }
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
                } else if (this.included(entry)) {
                  SymbolGlyph($r('sys.symbol.checkmark')).fontSize(15).fontColor([this.appearance.accent])
                } else {
                  SymbolGlyph($r('sys.symbol.plus')).fontSize(14).fontColor([this.appearance.accent])
                }
              }.width('100%')
            }.id('linux-input-' + entry.name).type(ButtonType.Normal).borderRadius(Radius.sm)
              .width('100%').constraintSize({ minHeight: 52 }).padding(Space.sm).enabled(this.writable && !this.included(entry)).accessibilitySelected(this.included(entry))
              .backgroundColor(Color.Transparent).onClick(() => this.select(entry))
          }
        }, (entry: WorkspaceEntry) => this.directory + '/' + entry.name)
        if (this.pending) {
          ListItem() { LoadingProgress().width(28).height(28).color(this.appearance.accent) }
        } else if (this.next >= 0 || this.error) {
          ListItem() {
            Button(this.error ? t('重试') : t('加载更多')).attributeModifier(Btn.textSmall)
              .onClick(() => this.list(this.directory, Math.max(0, this.next)))
          }
        } else if (!this.entries.length) {
          ListItem() {
            Text(t('这里还没有文件')).fontSize(Font.small).fontColor($r('app.color.text_secondary'))
              .textAlign(TextAlign.Center).width('100%').padding(Space.xl)
          }
        }
      }.layoutWeight(1).width('100%').scrollBar(BarState.Auto)
    }.width('100%').height('100%').padding(Space.lg)
  }
}

@Component
export struct LinuxScriptFiles {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink script: LinuxScript;
  @Prop writable: boolean = false;
  onListInputs?: InputListing;
  onFocusChange: (focused: boolean) => void = () => {};
  onShortcut: (event: KeyEvent) => boolean = () => false;
  @State private choosing: boolean = false;
  @State private editing: string = '';

  aboutToDisappear(): void { this.onFocusChange(false); }

  @Builder
  private picker() {
    InputPicker({ script: this.script, writable: this.writable, onListInputs: this.onListInputs,
      onClose: () => { this.choosing = false; } })
  }

  private update(field: string, text: string): void {
    if (field === 'args') { this.script.parameters = text; }
    else if (field === 'inputs') { this.script.inputs = text; }
    else { this.script.outputs = text; }
    this.script.error = '';
  }

  @Builder
  private field(id: string, title: string, location: string, placeholder: string) {
    Column({ space: Space.sm }) {
      Row({ space: Space.sm }) {
        Text(title).fontFamily(this.appearance.fontFamily).fontSize(Font.body).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary')).layoutWeight(1)
        if (id === 'inputs' && this.onListInputs && this.writable && (!this.script.singleInput || !this.script.inputs.trim())) {
          Button(t('添加文件')).id('linux-pick-input').attributeModifier(Btn.textSmall).height(IS_PC ? 32 : 44)
            .onClick(() => {
              this.getUIContext().getFocusController().clearFocus();
              this.choosing = true;
            })
        }
      }.width('100%').constraintSize({ minHeight: IS_PC ? 30 : 36 })
      Text(location).fontFamily('monospace').fontSize(12).fontColor($r('app.color.text_secondary'))
        .copyOption(CopyOptions.LocalDevice)
      TextArea({ text: id === 'args' ? this.script.parameters : id === 'inputs' ? this.script.inputs : this.script.outputs,
        placeholder: placeholder }).id('linux-script-' + id)
        .width('100%').constraintSize({ minHeight: id === 'args' ? 54 : 76, maxHeight: 160 })
        .fontFamily('monospace').fontSize(14).lineHeight(22).padding(Space.md).borderRadius(Radius.sm)
        .backgroundColor($r('app.color.surface_variant')).fontColor($r('app.color.text_primary'))
        .placeholderColor($r('app.color.text_tertiary')).caretColor(this.appearance.accent)
        .border({ width: 1, color: this.editing === id ? this.appearance.accent : Color.Transparent })
        .accessibilityText(title + ' · ' + location).accessibilityDescription(placeholder)
        .enabled(this.writable).onKeyPreIme((event: KeyEvent) => this.onShortcut(event))
        .onFocus(() => { this.editing = id; this.onFocusChange(true); })
        .onBlur(() => { this.editing = ''; this.onFocusChange(false); })
        .onChange((text: string) => this.update(id, text))
      if (this.script.configError(id)) {
        Text(this.script.configError(id)).id('linux-' + id + '-error').fontColor($r('app.color.danger')).fontSize(Font.caption)
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding({ left: 14, right: 14, top: 8, bottom: 14 })
      .backgroundColor($r('app.color.surface')).borderRadius(Radius.lg)
  }

  build() {
    Scroll() {
      Column({ space: Space.md }) {
        this.field('inputs', t('输入文件'), t('工作区') + ' → ' + (this.script.singleInput ? '/work/input' : '/work/inputs/'),
          this.script.singleInput ? t('工作区相对路径') : t('每行一个工作区相对路径'))
        this.field('outputs', t('输出文件'), (this.script.singleOutput ? '/work/output' : '/work/outputs/') + ' → ' + t('工作区'),
          this.script.singleOutput ? t('工作区相对路径') : t('每行一个工作区相对路径'))
        this.field('args', t('参数'), 'TINYBOT_ARGS · JSON', '{"key": "value"}')
      }.width('100%').constraintSize({ maxWidth: 680 }).padding({ bottom: Space.sm })
    }.width('100%').height('100%').scrollBar(BarState.Auto).align(Alignment.Top)
      .bindSheet($$this.choosing, this.picker(), { radius: Radius.sheet, height: '72%', dragBar: true,
        showClose: false, backgroundColor: $r('app.color.surface') })
  }
}
