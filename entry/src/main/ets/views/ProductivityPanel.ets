import { confirmEditorDiscard } from '../common/EditorDiscard';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { systemMaterialAttribute } from '../common/MaterialAttributes';
import { t } from '../model/I18n';
import { SwipeRow } from '../common/SwipeRow';
import { util } from '@kit.ArkTS';
import { McpOAuth } from '../services/McpOAuth';
import { ChatViewModel } from '../viewmodel/ChatViewModel';
import { appliesToMemoryScope, ProductivityData, MemoryEntry, MemoryScope, McpServer, validateProductivity } from '../model/Productivity';
import { MemoryScopePicker } from './MemoryScopePicker';
import { AdaptiveUi } from '../model/AdaptiveUi';
import { Diagnostics } from '../model/Diagnostics';
import { memoryExcerpt, memoryPattern } from '../model/ConversationNavigation';
import { Keycap } from '../common/Keycap';
import { KeyCode } from '@kit.InputKit';
import { MemoryCard, memoryLabel } from './MemoryCard';
import { MemoryOverview } from './MemoryOverview';
import { Cancellation } from '../services/Cancellation';
import { gradientColor, Motion, Btn, Font, Radius, Space, Styles } from '../common/Theme';
import { Banner, BottomBar, EmptyState, IconBadge, Segmented, Tag } from '../common/Widgets';

const TABS: string[] = ['memory', 'mcp'];
const SCOPE_WIDTH: number = 296;
const LIBRARY_WIDTH: number = SCOPE_WIDTH + Space.xl + AdaptiveUi.formWidth + Space.page * 2;
const LIBRARY_FILTERS: number[] = [0, 1, 2, 3, 5, 4];

// Keep attributeModifier on each TextInput. @Extend runs without the owning view.
@Extend(TextInput)
function editorField(desktop: boolean) {
  .height(desktop ? 42 : 48)
  .backgroundColor($r('app.color.surface'))
  .border({ width: desktop ? 1 : 0, color: $r('app.color.divider') })
}

@Extend(Text)
function productivityCaption(family: string) {
  .fontFamily(family).fontSize(13).lineHeight(20).fontColor($r('app.color.text_secondary')).width('100%')
    .padding({ left: 4, right: 4, top: Space.sm })
}

export interface ProductivityEditorRoute { tab: string; id: string; }
export function productivityEditorTitle(tab: string, id: string): string {
  return tab === 'memory' ? (id ? t('编辑记忆') : t('添加记忆')) :
    (id ? t('编辑 MCP 服务') : t('添加 MCP 服务'));
}

@Component
export struct ProductivityPanel {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink app: ChatViewModel;
  @State tab: string = 'memory';
  @Prop requestedTab: string = 'memory';
  @Prop @Watch('applyRequestedTab') tabRequest: number = 0;
  @Prop desktop: boolean = false;
  @Prop panelWidth: number = 0;
  @Prop active: boolean = false;
  @Prop editorOnly: boolean = false;
  @Prop inSheet: boolean = false;
  @Prop entryId: string = '';
  onReady?: (dismiss: () => void) => void;
  onUse: () => void = () => {};
  onEdit: (tab: string, id: string, onReturn: (warning: string) => void) => void = () => {};
  onClose: (warning: string) => void = () => {};
  @State private swipeRow: string = '';
  @State private editingId: string = '';
  @State private name: string = '';
  @State private content: string = '';
  @State private scope: MemoryScope = 'global';
  @State private writing: boolean = false;
  @State private searching: boolean = false;
  @State private memoryQuery: string = '';
  @State private memoryFilter: number = 0;
  @State private resultShift: number = 0;
  @State private tabShift: number = 0;
  @State private searchFocused: boolean = false;
  private results: Scroller = new Scroller();
  private initialForm: string = '';
  private editorDialog?: CustomDialogController;
  @State private dialogOpen: boolean = false;
  @State private url: string = '';
  @State private token: string = '';
  @State private noAuth: boolean = true;
  @State private error: string = '';
  @State private busy: boolean = false;
  @State private testingId: string = '';
  @State private testId: string = '';
  @State private testMessage: string = '';
  @State private testOk: boolean = false;
  @State private oauthClientId: string = '';
  @State private oauthCallback: string = '';
  private async login(server: McpServer): Promise<void> {
    if (this.locked()) { return; }
    this.busy = true; this.error = '';
    try {
      const result = await this.app.changeMcp({ action: 'save', id: server.id, name: server.name, url: server.url,
        auth: 'oauth', clientId: this.oauthClientId.trim(), enabled: server.enabled, verify: false }, this.cancellation);
      this.error = result.warning;
      if (!result.warning) { this.toast(t("OAuth 登录成功")); }
    } catch (error) { this.error = (error as Error).message; }
    finally { this.busy = false; this.oauthCallback = ''; }
  }
  private tabs: TabsController = new TabsController();
  private cancellation: Cancellation = new Cancellation();
  aboutToAppear(): void {
    if (!this.editorOnly) { this.applyRequestedTab(); return; }
    this.reset(); this.editingId = this.entryId;
    if (this.tab === 'memory') {
      const item = this.app.productivity.memories.find((item) => item.id === this.entryId);
      this.content = item?.content || ''; this.scope = item?.projectId ? 'project' : item?.threadId ? 'thread' : 'global';
    } else {
      const item = this.app.productivity.servers.find((item) => item.id === this.entryId);
      this.name = item?.name || ''; this.url = item?.url || ''; this.noAuth = !item?.credentialAlias;
    }
    if (this.desktop) { this.initialForm = this.formState(); this.onReady?.(() => this.requestClose()); }
  }
  aboutToDisappear(): void {
    this.cancellation.cancel(); this.token = ''; this.editorDialog?.close();
  }

  private locked(): boolean { return this.busy || this.app.sharedBusy; }
  private currentIndex(): number { return Math.max(0, TABS.indexOf(this.tab)); }
  private applyRequestedTab(): void {
    if (!this.editorOnly) { this.selectTab(Math.max(0, TABS.indexOf(this.requestedTab))); }
  }
  private selectTab(index: number): void {
    if (this.tab === TABS[index]) { return; }
    this.swipeRow = ''; this.tab = TABS[index]; this.tabs.changeIndex(index);
    if (this.desktop && this.active) {
      Motion.swap(this.getUIContext(), this.appearance.effectStrength, true, (value: number) => { this.tabShift = value; });
    }
  }
  private reset(): void {
    this.editingId = ''; this.name = ''; this.content = ''; this.url = ''; this.token = ''; this.scope = 'global'; this.noAuth = true; this.error = '';
  }
  private formState(): string {
    // Tokens always start blank and must not be retained in a second copy.
    return this.tab === 'memory' ? JSON.stringify([this.content, this.scope]) :
      JSON.stringify([this.name, this.url, this.noAuth]);
  }

  private requestClose(): void {
    if (this.busy) { return; }
    if (!this.token && this.formState() === this.initialForm) { this.onClose(''); return; }
    try {
      confirmEditorDiscard(this.getUIContext(), this.appearance, () => this.onClose(''), () => {
        if (this.tab === 'memory') { this.focusField('productivity-content'); }
      });
    } catch (error) {
      Diagnostics.log('error', 'navigation', 'editor_discard_prompt_failed', undefined, error as Error);
      this.error = t('界面操作失败：') + (error as Error).message;
    }
  }

  private editorKey(event: KeyEvent): boolean {
    if (!this.desktop || event.type !== KeyType.Down || event.keyCode !== KeyCode.KEYCODE_ESCAPE) { return false; }
    event.stopPropagation();
    this.requestClose();
    return true;
  }

  private openDialog(id: string): void {
    if (this.editorDialog || this.locked()) { return; }
    let requestClose: (() => void) | undefined;
    try {
      this.dialogOpen = true;
      this.editorDialog = new CustomDialogController({
        builder: ProductivityEditorDialog({ app: this.app, tab: this.tab, entryId: id,
          onReady: (dismiss: () => void) => { requestClose = dismiss; },
          onResult: (warning: string) => { this.error = warning; } }),
        width: Math.min(560, Math.max(312, this.panelWidth - 32)), alignment: DialogAlignment.Center,
        autoCancel: true, cornerRadius: Radius.xl, backgroundColor: $r('app.color.page_background'),
        systemMaterial: this.appearance.noMaterial,
        onWillDismiss: (action: DismissDialogAction) => { if (requestClose) { requestClose(); } else { action.dismiss(); } },
        onDidDisappear: () => { this.editorDialog = undefined; this.dialogOpen = false; }
      });
      this.editorDialog.open();
    } catch (error) {
      this.editorDialog = undefined; this.dialogOpen = false;
      Diagnostics.log('error', 'navigation', 'productivity_editor_open_failed', undefined, error as Error);
      this.error = t('界面操作失败：') + (error as Error).message;
    }
  }

  private openEditor(id: string = ''): void {
    this.getUIContext().getFocusController().clearFocus(); this.error = '';
    if (this.desktop) { this.openDialog(id); return; }
    this.onEdit(this.tab, id, (warning: string) => { this.error = warning; });
  }
  private createEntry(): void { this.openEditor(); }
  private editMemory(item: MemoryEntry): void {
    this.openEditor(item.id);
  }
  private editServer(item: McpServer): void {
    this.openEditor(item.id);
  }
  private toast(message: string): void { this.getUIContext().getPromptAction().showToast({ systemMaterial: this.appearance.surface, message: message }); }
  private split(): boolean { return this.desktop && this.panelWidth >= SCOPE_WIDTH + Space.xl + Space.page * 2 + 420; }

  private supplied(item: MemoryEntry): boolean {
    return appliesToMemoryScope(item, this.app.active.id, this.app.active.projectId) &&
      this.app.active.lastMemoryVersions.includes(item.id + ':' + item.updatedAt);
  }

  private matches(item: MemoryEntry, filter: number): boolean {
    switch (filter) {
      case 1: return appliesToMemoryScope(item, this.app.active.id, this.app.active.projectId);
      case 2: return !item.threadId && !item.projectId;
      case 3: return !!item.projectId;
      case 4: return this.supplied(item);
      case 5: return !!item.threadId;
      default: return true;
    }
  }

  private filtered(filter: number): MemoryEntry[] {
    const pattern = memoryPattern(this.memoryQuery);
    return this.app.productivity.memories.filter((item) => this.matches(item, filter) && (!pattern || pattern.test(item.content)));
  }

  private memories(): MemoryEntry[] {
    return this.filtered(this.memoryFilter).sort((a, b) => b.updatedAt - a.updatedAt);
  }

  private selectFilter(index: number): void {
    if (this.memoryFilter === index) { return; }
    this.swipeRow = ''; this.memoryFilter = index;
    if (this.desktop) { this.results.scrollEdge(Edge.Top); }
    Motion.swap(this.getUIContext(), this.appearance.effectStrength, this.desktop, (value: number) => { this.resultShift = value; });
  }

  private search(value: string): void {
    if (this.memoryQuery === value) { return; }
    this.memoryQuery = value;
    this.swipeRow = '';
    this.results.scrollEdge(Edge.Top);
  }

  private focusField(id: string): void {
    try { this.getUIContext().getFocusController().requestFocus(id); }
    catch (error) { Diagnostics.log('warn', 'focus', 'productivity_field_focus_failed', undefined, error as Error); }
  }

  private searchKey(event: KeyEvent): boolean {
    if (event.type !== KeyType.Down || event.keyCode !== KeyCode.KEYCODE_ESCAPE) { return false; }
    event.stopPropagation();
    if (this.memoryQuery) { this.search(''); }
    else { this.getUIContext().getFocusController().clearFocus(); }
    return true;
  }

  private projectScope(): string | undefined {
    return this.app.productivity.memories.find((item) => item.id === this.editingId)?.projectId || this.app.active.projectId;
  }
  private canSave(): boolean {
    if (this.locked()) { return false; }
    if (this.tab === 'memory') { return this.content.trim().length > 0; }
    return this.name.trim().length > 0 && this.url.trim().length > 0;
  }
  private snapshot(): ProductivityData { return JSON.parse(JSON.stringify(this.app.productivity)) as ProductivityData; }
  private async save(): Promise<void> {
    if (this.locked()) { return; }
    this.busy = true; this.error = ''; const data = this.snapshot(); const id = this.editingId || util.generateRandomUUID();
    try {
      if (this.tab === 'mcp') {
        const existing = data.servers.find((item) => item.id === this.editingId);
        const result = await this.app.changeMcp({ action: 'save', id: this.editingId || undefined,
          name: this.name.trim(), url: this.url.trim(), enabled: existing?.enabled !== false, verify: false,
          auth: this.noAuth ? 'none' : this.token.trim() || !existing?.credentialAlias ? 'bearer' : 'keep',
          token: this.noAuth ? undefined : this.token.trim() || (existing?.credentialAlias ? undefined : '') }, this.cancellation);
        this.token = '';
        if (!result.warning) { this.toast(t("已保存")); }
        this.onClose(result.warning);
        return;
      }
      const prior = data.memories.find((item) => item.id === this.editingId);
      const memory: MemoryEntry = { id: id, content: this.content.trim(), updatedAt: Date.now(), automatic: false,
        threadId: this.scope === 'thread' ? prior?.threadId || this.app.active.id : '',
        projectId: this.scope === 'project' ? this.projectScope() : undefined,
        sourceMessageId: prior?.sourceMessageId, sourceThreadId: prior?.sourceThreadId };
      data.memories = data.memories.filter((item) => item.id !== id).concat([memory]);
      validateProductivity(data);
      if (!await this.app.saveProductivity(data)) { throw new Error(this.app.error); }
      this.toast(t("已保存")); this.onClose('');
    } catch (error) { this.error = (error as Error).message; }
    finally { this.busy = false; }
  }
  private remove(id: string, label: string): void {
    this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface, title: t('删除{0}？', [label]), message: t("删除后将不再使用，且无法恢复。"),
      primaryButton: { value: t("取消"), action: () => {} },
      secondaryButton: { value: t("删除"), fontColor: $r('app.color.danger'), action: () => this.removeNow(id) } });
  }
  private async removeNow(id: string): Promise<void> {
    if (this.locked()) { return; }
    this.busy = true; this.error = '';
    try {
      let warning = '';
      if (this.tab === 'mcp') {
        warning = (await this.app.changeMcp({ action: 'remove', id: id }, this.cancellation)).warning;
      } else {
        const data = this.snapshot();
        data.memories = data.memories.filter((item) => item.id !== id);
        if (!await this.app.saveProductivity(data)) { throw new Error(this.app.error); }
      }
      if (this.editorOnly && this.editingId === id) { this.token = ''; this.onClose(warning); }
      this.error = warning;
      if (!warning) { this.toast(t("已删除")); }
    } catch (error) { this.error = (error as Error).message; }
    finally { this.busy = false; }
  }
  private async toggle(server: McpServer, value: boolean): Promise<void> {
    if (server.enabled === value || this.locked()) { return; }
    try { this.error = (await this.app.changeMcp({ action: value ? 'enable' : 'disable', id: server.id }, this.cancellation)).warning; }
    catch (error) { this.error = (error as Error).message; }
  }
  private async test(server: McpServer): Promise<void> {
    if (this.testingId || this.locked()) { return; }
    this.testingId = server.id; this.testId = server.id; this.testMessage = ''; this.error = '';
    try {
      const result = await this.app.changeMcp({ action: 'test', id: server.id }, this.cancellation);
      this.testOk = true; this.testMessage = t("连接成功 · ") + result.tools + t(" 个工具");
    } catch (error) { this.testOk = false; this.testMessage = (error as Error).message; }
    finally { this.testingId = ''; }
  }

  private toggleSearch(): void {
    this.swipeRow = '';
    if (this.searching) { this.getUIContext().getFocusController().clearFocus(); }
    this.getUIContext().animateTo({ duration: this.appearance.effectStrength > 0 ? Motion.fast : 0, curve: Motion.standard }, () => {
      this.searching = !this.searching;
      this.memoryQuery = '';
    });
  }

  @Builder
  memoryFilters() {
    Column() {
      Row({ space: 4 }) {
        Stack({ alignContent: Alignment.BottomStart }) {
          Row() {
            ForEach([t('全部'), t('适用'), t('全局'), t('项目'), t('上轮')], (label: string, index: number) => {
              Text(label).fontFamily(this.appearance.fontFamily).id('memory-filter-' + index)
                .fontSize(14).minFontSize(11).maxFontSize(14).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                .fontWeight(this.memoryFilter === index ? FontWeight.Bold : FontWeight.Regular)
                .fontColor(this.memoryFilter === index ? this.appearance.accent : $r('app.color.text_secondary'))
                .layoutWeight(1).height(42).textAlign(TextAlign.Center).accessibilitySelected(this.memoryFilter === index)
                .onClick(() => this.selectFilter(index))
            }, (label: string) => label)
          }.width('100%')
          Row() {
            Column().width(22).height(3).borderRadius(2).backgroundColor(this.appearance.accent)
          }.width('20%').justifyContent(FlexAlign.Center).translate({ x: (this.memoryFilter * 100) + '%' })
          .animation({ duration: this.appearance.effectStrength > 0 ? Motion.medium : 0, curve: Motion.enter })
          .hitTestBehavior(HitTestMode.None)
        }.layoutWeight(1)
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph(this.searching ? $r('sys.symbol.xmark') : $r('sys.symbol.magnifyingglass'))
            .fontSize(18).fontColor([this.searching ? this.appearance.accent : $r('app.color.text_secondary')])
        }.id('memory-search-toggle').width(40).height(40).padding(0).backgroundColor(Color.Transparent)
        .clickEffect(this.appearance.effectStrength > 0 ? Motion.pressSmall : null)
        .accessibilityText(this.searching ? t('关闭搜索') : t('搜索记忆')).onClick(() => this.toggleSearch())
      }.width('100%')
      if (this.searching) {
        Search({ value: this.memoryQuery, placeholder: t('搜索记忆') }).id('memory-search')
          .textFont({ family: this.appearance.fontFamily, size: 15 }).height(42).width('100%')
          .backgroundColor($r('app.color.surface')).margin({ top: 10 }).borderRadius(Radius.md)
          .onChange((value: string) => this.search(value))
          .onAppear(() => this.focusField('memory-search'))
          .transition(this.appearance.effectStrength > 0 ? TransitionEffect.OPACITY : TransitionEffect.IDENTITY)
      }
      this.scopeNote()
    }.width('100%')
  }

  @Builder
  scopeNote() {
    if (this.memoryFilter === 4 || this.memoryFilter === 1) {
      Text(this.memoryFilter === 4 ? t('本对话上轮完成时提供给模型且仍有效的记忆，不代表模型已采纳。') :
        t('适用于当前对话的全局、项目和对话记忆。')).productivityCaption(this.appearance.fontFamily)
    }
  }

  private scopeLabel(index: number): string {
    return [t('全部记忆'), t('适用于本对话'), t('全局记忆'), t('项目记忆'), t('上轮已提供'), t('对话记忆')][index];
  }

  private scopeIcon(index: number): Resource {
    return [$r('sys.symbol.bookmark_notepad'), $r('sys.symbol.checkmark_circle'), $r('sys.symbol.worldclock'),
      $r('sys.symbol.folder'), $r('sys.symbol.clock'), $r('sys.symbol.text_bubble_left_2')][index];
  }

  @Builder
  scopeButton(index: number) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 10 }) {
        SymbolGlyph(this.scopeIcon(index)).fontSize(16)
          .fontColor([this.memoryFilter === index ? this.appearance.accent : $r('app.color.text_secondary')])
        Text(this.scopeLabel(index)).fontFamily(this.appearance.fontFamily).fontSize(14)
          .fontColor(this.memoryFilter === index ? this.appearance.accent : $r('app.color.text_primary'))
          .fontWeight(this.memoryFilter === index ? FontWeight.Medium : FontWeight.Regular)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
        Text(String(this.filtered(index).length)).fontFamily(this.appearance.fontFamily).fontSize(13).fontWeight(FontWeight.Medium)
          .fontColor(this.memoryFilter === index ? this.appearance.accent : $r('app.color.text_secondary'))
      }.width('100%').accessibilityLevel('no-hide-descendants')
    }.id('memory-filter-' + index).width('100%').height(40).padding({ left: 12, right: 12 }).borderRadius(Radius.md)
      .accessibilitySelected(this.memoryFilter === index).accessibilityText(this.scopeLabel(index) + ' · ' + this.filtered(index).length)
      .backgroundColor(Color.Transparent).hoverEffect(HoverEffect.Highlight)
      .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
      .onClick(() => this.selectFilter(index))
  }

  @Builder
  memorySidebar() {
    Scroll() {
      Column() {
        MemoryOverview({ app: this.app, desktop: true })
        Stack({ alignContent: Alignment.TopStart }) {
          Column().width('100%').height(40).backgroundColor(gradientColor(this.appearance.accent, 0.10)).borderRadius(Radius.md)
            .translate({ y: LIBRARY_FILTERS.indexOf(this.memoryFilter) * 44 })
            .animation(this.appearance.effectStrength > 0 ? { duration: Motion.fast, curve: Motion.enter } : null)
            .hitTestBehavior(HitTestMode.None)
          Column({ space: 4 }) {
            ForEach(LIBRARY_FILTERS, (index: number) => {
              this.scopeButton(index)
            }, (index: number) => String(index))
          }.width('100%')
        }.width('100%').margin({ top: Space.lg })
        this.scopeNote()
      }.width('100%').padding({ bottom: Space.lg })
    }.id('memory-sidebar').width(SCOPE_WIDTH).height('100%').align(Alignment.Top).scrollBar(BarState.Auto)
      .edgeEffect(EdgeEffect.None)
  }

  @Builder
  compactScopes() {
    Row({ space: 3 }) {
      ForEach(LIBRARY_FILTERS, (index: number) => {
        Button({ type: ButtonType.Normal }) {
          Text([t('全部'), t('适用'), t('全局'), t('项目'), t('上轮'), t('对话')][index])
            .fontFamily(this.appearance.fontFamily).fontSize(13).minFontSize(10).maxFontSize(13).maxLines(1)
            .fontColor(this.memoryFilter === index ? this.appearance.accent : $r('app.color.text_secondary'))
        }.borderRadius(Radius.sm).height(34).padding(0).layoutWeight(1)
          .backgroundColor(this.memoryFilter === index ? gradientColor(this.appearance.accent, 0.10) : Color.Transparent)
          .animation(this.appearance.effectStrength > 0 ? { duration: Motion.desktop, curve: Motion.standard } : null)
          .id('memory-filter-' + index).accessibilityText(this.scopeLabel(index)).accessibilitySelected(this.memoryFilter === index)
          .hoverEffect(HoverEffect.Highlight).onClick(() => this.selectFilter(index))
      }, (index: number) => String(index))
    }.width('100%')
    this.scopeNote()
  }

  @Builder
  desktopSearch() {
    Row({ space: 8 }) {
      SymbolGlyph($r('sys.symbol.magnifyingglass')).fontSize(15).fontColor([$r('app.color.text_secondary')])
      TextInput({ text: this.memoryQuery, placeholder: t('搜索记忆') }).id('memory-search')
        .layoutWeight(1).height(34).padding(0).fontFamily(this.appearance.fontFamily).fontSize(14)
        .backgroundColor(Color.Transparent).fontColor($r('app.color.text_primary')).placeholderColor($r('app.color.text_tertiary'))
        .cancelButton({ style: CancelButtonStyle.INPUT }).accessibilityText(t('搜索记忆'))
        .onKeyEvent((event: KeyEvent) => this.searchKey(event))
        .onChange((value: string, preview?: PreviewText) => { if (!preview?.value) { this.search(value); } })
        .onFocus(() => { this.searchFocused = true; }).onBlur(() => { this.searchFocused = false; })
      if (!this.searchFocused && !this.memoryQuery) { Keycap({ chord: 'Ctrl+F' }) }
      if (this.active && !this.dialogOpen) {
        Column().width(0).height(0).accessibilityLevel('no')
          .keyboardShortcut('f', [ModifierKey.CTRL], () => this.focusField('memory-search'))
      }
    }.layoutWeight(1).height(36).padding({ left: 12, right: 8 }).borderRadius(Radius.md)
      .backgroundColor($r('app.color.surface'))
      .border({ width: 1, color: this.searchFocused ? this.appearance.accentOutline : $r('app.color.divider') })
      .animation(this.appearance.effectStrength > 0 ? { duration: Motion.desktop, curve: Motion.standard } : null)
      .onClick(() => this.focusField('memory-search'))
  }

  @Builder
  memoryCard(item: MemoryEntry) {
    if (this.desktop) {
      MemoryCard({ app: this.app, item: item, desktop: true, hit: memoryExcerpt(item, this.memoryQuery), supplied: this.supplied(item),
        disabledEdit: this.locked(), onUse: this.onUse, onDelete: () => this.remove(item.id, t('这条记忆')),
        onSourceError: (text: string) => { this.error = text; }, onEdit: () => this.editMemory(item) })
    } else {
      SwipeRow({ rowKey: 'memory-' + item.id, label: t('这条记忆'), activeRow: this.swipeRow,
        disabled: this.locked(), onOpen: (key: string) => { this.swipeRow = key; },
        onDelete: () => this.remove(item.id, t('这条记忆')) }) {
        MemoryCard({ app: this.app, item: item, hit: memoryExcerpt(item, this.memoryQuery), supplied: this.supplied(item), disabledEdit: this.locked(),
          onUse: this.onUse, onSourceError: (text: string) => { this.error = text; }, onEdit: () => this.editMemory(item) })
      }
    }
  }

  @Builder
  memoryRows() {
    // Read the query and scope inside the observed nodes. Passing an array to a
    // builder by value would freeze both the empty state and the initial rows.
    if (this.filtered(this.memoryFilter).length === 0) {
      ListItem() {
        EmptyState({ icon: this.memoryQuery.trim() ? $r('sys.symbol.magnifyingglass') : $r('sys.symbol.bookmark_notepad'),
          title: this.memoryQuery.trim() ? t('没有匹配的记忆') : this.memoryFilter === 0 ? t('还没有记忆') : t('此范围内暂无记忆'),
          caption: this.memoryQuery.trim() || this.memoryFilter !== 0 ? '' : this.desktop ?
            t('添加你的偏好、身份背景或常用约定，也可以在对话中保存。') : t('添加你的偏好、身份背景或常用约定；也可以长按聊天消息保存。') })
      }.opacity(1 - this.resultShift * 0.35).translate({ y: this.resultShift * 5 })
    }
    ForEach(this.memories(), (item: MemoryEntry) => {
      ListItem() { this.memoryCard(item) }
        .opacity(1 - this.resultShift * 0.35).translate({ y: this.resultShift * (this.desktop ? 3 : 6) })
    }, (item: MemoryEntry) => item.id + ':' + item.updatedAt)
  }

  @Builder
  memoryTab() {
    if (this.desktop) {
      Row({ space: Space.xl }) {
        if (this.split()) { this.memorySidebar() }
        Column({ space: 10 }) {
          if (!this.split()) {
            this.compactScopes()
          }
          List({ space: 10, scroller: this.results }) {
            if (!this.split() && !this.memoryQuery) {
              ListItem() { MemoryOverview({ app: this.app, desktop: true }) }
            }
            this.memoryRows()
          }.id('memory-results').width('100%').layoutWeight(1).scrollBar(BarState.Auto)
            .contentEndOffset(Space.lg).edgeEffect(EdgeEffect.None)
        }.layoutWeight(1).height('100%')
      }.width('100%').height('100%').padding({ left: Space.page, right: Space.page })
    } else {
      List({ space: 10, scroller: this.results }) {
        if (!this.searching) {
          ListItem() { MemoryOverview({ app: this.app }) }
        }
        ListItem() { this.memoryFilters() }
        this.memoryRows()
      }.width('100%').height('100%').padding({ left: Space.page, right: Space.page })
        .scrollBar(BarState.Off).contentStartOffset(Space.sm).contentEndOffset(Space.lg).edgeEffect(EdgeEffect.Spring)
    }
  }

  @Builder
  serverTab() {
    List({ space: Space.md }) {
      if (!this.desktop || this.app.productivity.servers.length) {
        ListItem() { Text(t('远程工具每次调用前都需确认。')).productivityCaption(this.appearance.fontFamily) }
      }
      if (this.busy) {
        ListItem() {
          Column({ space: Space.sm }) {
            Row({ space: Space.sm }) {
              LoadingProgress().width(18).height(18).color(this.appearance.accent)
              Text(t("正在等待浏览器完成登录…")).fontFamily(this.appearance.fontFamily).fontSize(14).fontWeight(FontWeight.Medium).layoutWeight(1)
                .fontColor(this.appearance.onAccentContainer)
            }.width('100%')
            Text(t("如果浏览器没有自动返回，请复制地址栏中的完整回调地址并粘贴到这里。")).fontFamily(this.appearance.fontFamily).fontSize(Font.caption).lineHeight(18)
              .width('100%').fontColor(this.appearance.onAccentContainer)
            TextInput({ text: this.oauthCallback, placeholder: t("粘贴完整回调地址") }).fontFamily(this.appearance.fontFamily).id('mcp-oauth-callback')
              .attributeModifier(Styles.input).height(44).backgroundColor($r('app.color.surface'))
              .onChange((value) => { this.oauthCallback = value; })
            Button(t("完成登录")).fontFamily(this.appearance.fontFamily).id('mcp-oauth-finish').attributeModifier(Btn.primarySmall).height(40).width('100%')
              .enabled(this.oauthCallback.trim().length > 0).onClick(() => McpOAuth.receive(this.oauthCallback))
          }.width('100%').padding(Space.lg).borderRadius(Radius.lg).backgroundColor(this.appearance.accentContainer)
        }.transition(Motion.loadingExit)
      }
      if (this.app.productivity.servers.length === 0) {
        ListItem() {
          EmptyState({ icon: $r('sys.symbol.connection'), title: t('还没有 MCP 服务'),
            caption: this.desktop ? t('远程工具每次调用前都需确认。') : t('添加远程 MCP 服务后，助手可以调用它提供的工具。') })
        }
      }
      ForEach(this.app.productivity.servers, (item: McpServer) => {
        ListItem() {
          SwipeRow({ rowKey: 'mcp-' + item.id, label: item.name, activeRow: this.swipeRow,
            disabled: this.locked(), onOpen: (key: string) => { this.swipeRow = key; },
            onDelete: () => this.remove(item.id, t('这个 MCP 服务')) }) {
          Column({ space: 10 }) {
            Row({ space: Space.md }) {
              IconBadge({ icon: $r('sys.symbol.connection'),
                tint: item.enabled ? this.appearance.accent : $r('app.color.text_tertiary'),
                fill: item.enabled ? this.appearance.accentContainer : $r('app.color.surface_variant') })
              Column({ space: 3 }) {
                Text(item.name).fontFamily(this.appearance.fontFamily).fontSize(Font.body).fontWeight(FontWeight.Medium).maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor($r('app.color.text_primary'))
                Text(item.url).fontFamily(this.appearance.fontFamily).fontSize(Font.caption).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                  .fontColor($r('app.color.text_tertiary'))
              }.layoutWeight(1).alignItems(HorizontalAlign.Start)
              Toggle({ type: ToggleType.Switch, isOn: item.enabled }).id('toggle-mcp-' + item.id)
                .attributeModifier(Styles.toggle)
                .selectedColor(this.appearance.accent).enabled(!this.locked())
                .attributeModifier(systemMaterialAttribute<ToggleAttribute>(this.appearance.control))
                .onChange((value: boolean) => { this.toggle(item, value); })
            }.width('100%')
            Row({ space: 6 }) {
              Tag({ text: item.authType === 'oauth' ? 'OAuth' : item.credentialAlias ? 'Bearer Token' : t("无需鉴权") })
              if (this.app.active.disabledMcpIds.includes(item.id)) {
                Tag({ text: t("本对话已停用"), danger: true })
              }
            }.width('100%')
            Divider().strokeWidth(0.5).color($r('app.color.divider'))
            Row({ space: Space.xs }) {
              if (this.testingId === item.id) {
                LoadingProgress().width(16).height(16).color(this.appearance.accent).margin({ left: 10 }).transition(Motion.loadingExit)
              }
              Button(this.testingId === item.id ? t("连接中…") : t("测试连接")).fontFamily(this.appearance.fontFamily).id('test-mcp-' + item.id).attributeModifier(Btn.textSmall)
                .padding({ left: 10, right: 10 }).enabled(!this.testingId).onClick(() => this.test(item))
              Button(t("OAuth 登录")).fontFamily(this.appearance.fontFamily).id('login-mcp-' + item.id).attributeModifier(Btn.textSmall).padding({ left: 10, right: 10 })
                .enabled(!this.locked()).onClick(() => this.login(item))
              Blank()
              Button(this.app.active.disabledMcpIds.includes(item.id) ? t("本对话启用") : t("本对话停用")).fontFamily(this.appearance.fontFamily).id('thread-mcp-' + item.id)
                .attributeModifier(Btn.textSmall).padding({ left: 10, right: 10 })
                .fontColor(this.app.active.disabledMcpIds.includes(item.id) ? this.appearance.accent : $r('app.color.text_secondary'))
                .enabled(!this.locked()).onClick(() => this.app.setThreadMcp(item.id, this.app.active.disabledMcpIds.includes(item.id)))
            }.width('100%').margin({ left: -10 })
            if (this.testId === item.id && this.testMessage.length > 0) {
              Row({ space: Space.sm }) {
                SymbolGlyph(this.testOk ? $r('sys.symbol.checkmark_circle_fill') : $r('sys.symbol.exclamationmark_circle'))
                  .fontSize(16).fontColor([this.testOk ? this.appearance.accent : $r('app.color.danger')])
                Text(this.testMessage).fontFamily(this.appearance.fontFamily).fontSize(13).lineHeight(19).layoutWeight(1).maxLines(6)
                  .textOverflow({ overflow: TextOverflow.Ellipsis }).copyOption(CopyOptions.LocalDevice)
                  .fontColor(this.testOk ? $r('app.color.text_primary') : $r('app.color.danger'))
              }.width('100%').alignItems(VerticalAlign.Top).padding(10).borderRadius(Radius.sm)
              .backgroundColor(this.testOk ? $r('app.color.surface_variant') : $r('app.color.danger_container'))
            }
          }.padding({ left: Space.lg, right: Space.md, top: Space.md, bottom: 4 }).width('100%')
          .backgroundColor($r('app.color.surface')).borderRadius(Radius.lg)
          .onClick(() => { if (!this.locked()) { this.editServer(item); } })
          }
        }
      }, (item: McpServer) => JSON.stringify(item))
      if (this.app.productivity.servers.length > 0) {
        ListItem() {
          Column({ space: Space.sm }) {
            Text(t("OAuth 客户端 ID（可选）")).fontFamily(this.appearance.fontFamily).fontSize(13).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_secondary')).width('100%')
            TextInput({ text: this.oauthClientId, placeholder: t("已在服务端注册的公开客户端 ID") }).fontFamily(this.appearance.fontFamily).id('mcp-oauth-client')
              .attributeModifier(Styles.input).height(44).onChange((value) => { this.oauthClientId = value; })
            Text(t('留空时向服务动态注册客户端。')).fontFamily(this.appearance.fontFamily).fontSize(Font.caption).fontColor($r('app.color.text_tertiary')).width('100%')
          }.width('100%').padding(Space.lg).borderRadius(Radius.lg).backgroundColor($r('app.color.surface'))
        }
      }
    }.width('100%').height('100%').padding({ left: Space.page, right: Space.page })
    .scrollBar(this.desktop ? BarState.Auto : BarState.Off)
    .contentEndOffset(Space.lg).edgeEffect(this.desktop ? EdgeEffect.None : EdgeEffect.Spring)
  }

  @Builder
  fieldLabel(text: string, top: number) {
    Text(text).fontFamily(this.appearance.fontFamily).fontSize(13).fontColor($r('app.color.text_secondary')).width('100%').padding({ left: 4, top: top })
  }

  @Builder
  dialogTitle() {
    Row({ space: Space.sm }) {
      SymbolGlyph(this.tab === 'memory' ? $r('sys.symbol.lightbulb') : $r('sys.symbol.wrench_and_screwdriver'))
        .fontSize(19).fontColor([this.appearance.accent])
      Text(productivityEditorTitle(this.tab, this.entryId)).fontFamily(this.appearance.fontFamily).fontSize(18)
        .fontWeight(FontWeight.Bold).fontColor($r('app.color.text_primary')).layoutWeight(1)
      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.xmark')).fontSize(14).fontColor([$r('app.color.text_secondary')])
      }.id('close-productivity-editor').width(32).height(32).padding(0).backgroundColor(Color.Transparent)
        .hoverEffect(HoverEffect.Highlight).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
        .enabled(!this.busy).accessibilityText(t('关闭')).bindTips('Esc', { appearingTime: 450 }).onClick(() => this.requestClose())
    }.width('100%').padding({ left: 20, right: 12, top: 12, bottom: 4 })
  }

  @Builder
  dialogFooter() {
    Row({ space: 10 }) {
      if (this.editingId) {
        Button(t('删除')).type(ButtonType.Normal).height(36).fontSize(14).fontFamily(this.appearance.fontFamily)
          .borderRadius(Radius.md).fontColor($r('app.color.danger')).backgroundColor(Color.Transparent)
          .enabled(!this.locked()).hoverEffect(HoverEffect.Highlight)
          .onClick(() => this.remove(this.editingId, this.tab === 'memory' ? t('这条记忆') : t('这个 MCP 服务')))
      }
      Blank().layoutWeight(1)
      Button(t('取消')).type(ButtonType.Normal).height(36).fontSize(14).fontFamily(this.appearance.fontFamily)
        .borderRadius(Radius.md).fontColor($r('app.color.text_primary')).backgroundColor($r('app.color.surface_variant'))
        .enabled(!this.busy).hoverEffect(HoverEffect.Highlight).onClick(() => this.requestClose())
      Button({ type: ButtonType.Normal }) {
        Row({ space: Space.sm }) {
          if (this.busy) {
            LoadingProgress().width(15).height(15).color(this.appearance.onAccent)
          }
          Text(this.busy ? t('正在保存…') : t('保存')).fontSize(14).fontWeight(FontWeight.Medium)
            .fontFamily(this.appearance.fontFamily).fontColor(this.appearance.onAccent)
          if (!this.busy) {
            Text('Ctrl+S').fontSize(11).fontColor(this.appearance.onAccent).opacity(0.85)
          }
        }.accessibilityLevel('no-hide-descendants')
      }.id('save-productivity').height(36).borderRadius(Radius.md).padding({ left: 14, right: 14 })
        .backgroundColor(this.appearance.accent).hoverEffect(HoverEffect.Highlight)
        .enabled(this.canSave()).accessibilityText(t('保存') + ' · Ctrl+S')
        .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
        .keyboardShortcut('s', [ModifierKey.CTRL], () => { if (this.canSave()) { this.save(); } })
        .onClick(() => this.save())
    }.width('100%').padding({ left: 12, right: Space.page, top: 12, bottom: Space.page })
      .border({ width: { top: 0.5 }, color: $r('app.color.divider') })
  }

  @Builder
  memoryFields() {
    TextArea({ text: this.content, placeholder: t("例如：回答优先使用中文，代码示例使用 ArkTS。") })
      .fontFamily(this.appearance.fontFamily).id('productivity-content').defaultFocus(this.desktop).attributeModifier(Styles.area)
      .backgroundColor($r('app.color.surface')).height(174).layoutWeight(this.desktop ? 1 : 0).fontSize(16).lineHeight(24).showCounter(true)
      .borderRadius(Radius.lg).padding(16).border({ width: 1, color: this.writing ? this.appearance.accentOutline : $r('app.color.divider') })
      .animation({ duration: this.appearance.effectStrength > 0 ? Motion.fast : 0, curve: Motion.standard })
      .onAppear(() => { if (this.desktop && this.inSheet) { this.focusField('productivity-content'); } })
      .onKeyEvent((event: KeyEvent) => this.editorKey(event))
      .onFocus(() => { this.writing = true; }).onBlur(() => { this.writing = false; })
      .maxLength(2000).onChange((value) => { this.content = value; })
    if (!this.desktop) { this.fieldLabel(t('生效范围'), Space.lg) }
    MemoryScopePicker({ scope: this.scope, desktop: this.desktop, disabled: this.locked(), onSelect: (value: MemoryScope) => { this.scope = value; },
      projectLabel: this.projectScope() ? memoryLabel(this.app, '', this.projectScope()) : '',
      threadLabel: memoryLabel(this.app, this.app.productivity.memories.find((item) => item.id === this.editingId)?.threadId || this.app.active.id) })
  }

  @Builder
  scrollingFields() {
    Scroll() {
      Column({ space: Space.sm }) {
        if (this.tab === 'mcp') {
          this.fieldLabel(t("服务名称"), 0)
          TextInput({ text: this.name, placeholder: t("例如：公司知识库") }).fontFamily(this.appearance.fontFamily)
            .id('productivity-name').defaultFocus(this.desktop).attributeModifier(Styles.input).editorField(this.desktop)
            .onKeyEvent((event: KeyEvent) => this.editorKey(event))
            .maxLength(40).onChange((value) => { this.name = value; })
          this.fieldLabel(t("服务地址"), Space.sm)
          TextInput({ text: this.url, placeholder: 'https://example.com/mcp' }).fontFamily(this.appearance.fontFamily).id('mcp-url').type(InputType.URL)
            .attributeModifier(Styles.input).editorField(this.desktop)
            .onKeyEvent((event: KeyEvent) => this.editorKey(event))
            .onChange((value) => { this.url = value; })
          Row({ space: Space.md }) {
            Text(t("使用访问令牌")).fontFamily(this.appearance.fontFamily).fontSize(Font.body)
              .fontColor($r('app.color.text_primary')).layoutWeight(1)
            Toggle({ type: ToggleType.Switch, isOn: !this.noAuth }).id('mcp-no-auth').selectedColor(this.appearance.accent)
              .attributeModifier(Styles.toggle)
              .attributeModifier(systemMaterialAttribute<ToggleAttribute>(this.appearance.control))
              .onChange((value) => { this.noAuth = !value; })
          }.width('100%').padding({ left: Space.lg, right: Space.md, top: 10, bottom: 10 }).margin({ top: Space.sm })
          .borderRadius(Radius.sm).backgroundColor($r('app.color.surface'))
          if (!this.noAuth) {
            TextInput({ text: this.token, placeholder: this.editingId ? t("留空则保留已有 Token") : 'Bearer Token' }).fontFamily(this.appearance.fontFamily)
              .id('mcp-token').type(InputType.Password).attributeModifier(Styles.input).editorField(this.desktop)
              .onKeyEvent((event: KeyEvent) => this.editorKey(event))
              .transition(Motion.rise(0, 5))
              .onChange((value) => { this.token = value; })
          }
        } else {
          this.memoryFields()
        }
        if (this.error.length > 0) {
          Banner({ text: this.error, compId: 'productivity-error' }).margin({ top: Space.sm })
        }
      }.width('100%').padding({ left: Space.page, right: Space.page, top: Space.sm, bottom: Space.lg })
    }.layoutWeight(1).scrollBar(this.desktop ? BarState.Auto : BarState.Off).align(Alignment.Top)
  }

  @Builder
  editorPage() {
    Column() {
      if (this.desktop && !this.inSheet) { this.dialogTitle() }
      if (this.desktop && this.tab === 'memory') {
        Column({ space: Space.md }) {
          this.memoryFields()
          if (this.error) { Banner({ text: this.error, compId: 'productivity-error' }) }
        }.width('100%').layoutWeight(1).padding({ left: Space.page, right: Space.page, top: Space.sm, bottom: Space.md })
      } else {
        this.scrollingFields()
      }
      if (this.desktop) {
        this.dialogFooter()
      } else {
        BottomBar({ sheet: this.inSheet }) {
          Row({ space: Space.md }) {
            if (this.editingId.length > 0) {
              Button(t("删除")).fontFamily(this.appearance.fontFamily).attributeModifier(Btn.danger).enabled(!this.locked())
                .onClick(() => this.remove(this.editingId, this.tab === 'memory' ? t("这条记忆") : t("这个 MCP 服务")))
            }
            Button(this.busy ? t("正在保存…") : t("保存")).fontFamily(this.appearance.fontFamily).id('save-productivity').attributeModifier(Btn.primary).layoutWeight(1)
              .enabled(this.canSave()).onClick(() => this.save())
          }.width('100%')
        }
      }
    }.width('100%').height(this.desktop && !this.inSheet ? (this.tab === 'memory' ? 376 : 440) : '100%')
      .backgroundColor(this.desktop ? $r('app.color.page_background') : Color.Transparent)
      .constraintSize({ maxWidth: AdaptiveUi.formWidth, maxHeight: this.desktop && !this.inSheet ? '88%' : '100%' })
  }

  @Builder
  desktopToolbar() {
    Column({ space: 10 }) {
      Row({ space: this.split() ? Space.xl : Space.md }) {
        if (this.split()) {
          Segmented({ options: [t('记忆'), 'MCP'], selected: this.currentIndex(), compIdPrefix: 'tab',
            onSelect: (index: number) => this.selectTab(index) }).width(SCOPE_WIDTH)
          if (this.tab === 'memory') { this.desktopSearch() }
          else { Blank().layoutWeight(1) }
        } else {
          Segmented({ options: [t('记忆'), 'MCP'], selected: this.currentIndex(), compIdPrefix: 'tab',
            onSelect: (index: number) => this.selectTab(index) }).layoutWeight(1)
        }
        Button({ type: ButtonType.Normal }) {
          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.plus')).fontSize(15).fontWeight(FontWeight.Medium).fontColor([this.appearance.onAccent])
            if (this.panelWidth >= 390) {
              Text(this.tab === 'memory' ? t('添加记忆') : t('添加 MCP 服务')).fontFamily(this.appearance.fontFamily)
                .fontSize(14).fontWeight(FontWeight.Medium).maxLines(1).fontColor(this.appearance.onAccent)
            }
          }.accessibilityLevel('no-hide-descendants')
        }.id('add-productivity').height(36).borderRadius(Radius.md).padding({ left: 14, right: 14 })
          .backgroundColor(this.appearance.accent).hoverEffect(HoverEffect.Highlight)
          .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
          .enabled(!this.locked() && (this.tab !== 'mcp' || this.app.productivity.servers.length < 10))
          .accessibilityText(this.tab === 'memory' ? t('添加记忆') : t('添加 MCP 服务'))
          .bindTips(this.tab === 'memory' ? t('添加记忆') : t('添加 MCP 服务'), { appearingTime: 550 })
          .onClick(() => this.createEntry())
      }.width('100%')
      if (!this.split() && this.tab === 'memory') {
        Row() { this.desktopSearch() }.width('100%')
      }
    }.width('100%').padding({ left: Space.page, right: Space.page, top: 6, bottom: Space.md })
  }

  @Builder
  listPage() {
    Column() {
      if (this.desktop) {
        this.desktopToolbar()
      } else {
        Segmented({ options: [t("记忆"), 'MCP'], selected: this.currentIndex(), compIdPrefix: 'tab',
          onSelect: (index: number) => this.selectTab(index) })
          .padding({ left: Space.page, right: Space.page, top: Space.xs, bottom: Space.xs })
      }
      Tabs({ index: this.currentIndex(), controller: this.tabs }) {
        TabContent() { this.memoryTab() }
        TabContent() { this.serverTab() }
      }.barHeight(0).layoutWeight(1).animationDuration(!this.desktop && this.appearance.effectStrength > 0 ? 250 : 0).scrollable(false)
      .opacity(1 - this.tabShift * 0.3).translate({ y: this.tabShift * 3 })
      .onChange((index: number) => { this.swipeRow = ''; this.tab = TABS[index]; })
      if (this.error.length > 0) {
        Banner({ text: this.error }).padding({ left: Space.page, right: Space.page })
      }
      if (!this.desktop) {
        BottomBar() {
          Button(this.tab === 'memory' ? t("添加记忆") : t("添加 MCP 服务")).fontFamily(this.appearance.fontFamily)
            .id('add-productivity').attributeModifier(Btn.primary).width('100%')
            .enabled(!this.locked() && (this.tab !== 'mcp' || this.app.productivity.servers.length < 10))
            .onClick(() => this.createEntry())
        }
      }
    }.width('100%').height('100%').constraintSize({ maxWidth: this.split() ? LIBRARY_WIDTH : AdaptiveUi.formWidth })
  }
  build() {
    if (this.editorOnly) { this.editorPage() }
    else { this.listPage() }
  }
}

@CustomDialog
struct ProductivityEditorDialog {
  controller?: CustomDialogController;
  @ObjectLink app: ChatViewModel;
  tab: string = 'memory';
  entryId: string = '';
  onReady: (dismiss: () => void) => void = () => {};
  onResult: (warning: string) => void = () => {};

  build() {
    ProductivityPanel({ app: this.app, desktop: true, editorOnly: true, tab: this.tab, entryId: this.entryId,
      onReady: this.onReady, onClose: (warning: string) => { this.controller?.close(); this.onResult(warning); } })
  }
}
