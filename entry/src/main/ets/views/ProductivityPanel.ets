import { PageStyles } from '../common/PageStyles';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { systemMaterialAttribute } from '../common/MaterialAttributes';
import { t } from '../model/I18n';
import { SwipeRow } from '../common/SwipeRow';
import { util } from '@kit.ArkTS';
import { McpOAuth } from '../services/McpOAuth';
import { ChatViewModel } from '../viewmodel/ChatViewModel';
import { appliesToMemoryScope, ProductivityData, MemoryEntry, MemoryScope, McpServer, validateProductivity } from '../model/Productivity';
import { MemoryScopePicker, memoryScopeIcon, memoryScopeColor } from './MemoryScopePicker';
import { MemoryOverview } from './MemoryOverview';
import { Cancellation } from '../services/Cancellation';
import { gradientColor, Motion, Btn, Font, Radius, Space, Styles, shortTime } from '../common/Theme';
import { Banner, BottomBar, EmptyState, IconBadge, Segmented, Tag } from '../common/Widgets';

const TABS: string[] = ['memory', 'mcp'];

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
  @Prop editorOnly: boolean = false;
  @Prop entryId: string = '';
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
  }
  aboutToDisappear(): void { this.cancellation.cancel(); this.token = ''; }

  private locked(): boolean { return this.busy || this.app.sharedBusy; }
  private currentIndex(): number { return Math.max(0, TABS.indexOf(this.tab)); }
  private applyRequestedTab(): void {
    if (!this.editorOnly) { this.selectTab(Math.max(0, TABS.indexOf(this.requestedTab))); }
  }
  private selectTab(index: number): void {
    if (this.tab === TABS[index]) { return; }
    this.swipeRow = ''; this.tab = TABS[index]; this.tabs.changeIndex(index);
  }
  private reset(): void {
    this.editingId = ''; this.name = ''; this.content = ''; this.url = ''; this.token = ''; this.scope = 'global'; this.noAuth = true; this.error = '';
  }
  private openEditor(id: string = ''): void {
    this.getUIContext().getFocusController().clearFocus(); this.error = '';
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
  private memories(): MemoryEntry[] {
    const query = this.memoryQuery.trim().toLowerCase();
    return this.app.productivity.memories.filter((item) => {
      if (query && !item.content.toLowerCase().includes(query)) { return false; }
      if (this.memoryFilter === 1) { return appliesToMemoryScope(item, this.app.active.id, this.app.active.projectId); }
      if (this.memoryFilter === 2) { return !item.threadId && !item.projectId; }
      if (this.memoryFilter === 3) { return !!item.projectId; }
      if (this.memoryFilter === 4) { return appliesToMemoryScope(item, this.app.active.id, this.app.active.projectId) &&
        this.app.active.lastMemoryVersions.includes(item.id + ':' + item.updatedAt); }
      return true;
    }).sort((a, b) => b.updatedAt - a.updatedAt);
  }
  private memoryLabel(threadId: string, projectId?: string): string {
    if (projectId) { return t('项目 · {0}', [this.app.projects.find((p) => p.id === projectId)?.name || t('未知项目')]); }
    if (!threadId) { return t('所有对话'); }
    if (threadId === this.app.active.id) { return t('仅本对话'); }
    return t('对话 · {0}', [this.app.threads.find((chat) => chat.id === threadId)?.displayTitle.slice(0, 12) || t('其他对话')]);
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

  private entryScope(item: MemoryEntry): MemoryScope {
    return item.projectId ? 'project' : item.threadId ? 'thread' : 'global';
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
                .onClick(() => { this.swipeRow = ''; this.memoryFilter = index; })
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
          .onChange((value: string) => { this.memoryQuery = value; this.swipeRow = ''; })
          .onAppear(() => { this.getUIContext().getFocusController().requestFocus('memory-search'); })
          .transition(this.appearance.effectStrength > 0 ? TransitionEffect.OPACITY : TransitionEffect.IDENTITY)
      }
      if (this.memoryFilter === 4 || this.memoryFilter === 1) {
        Text(this.memoryFilter === 4 ? t('本对话上轮完成时提供给模型且仍有效的记忆，不代表模型已采纳。') :
          t('适用于当前对话的全局、项目和对话记忆。')).productivityCaption(this.appearance.fontFamily)
      }
    }.width('100%')
  }

  @Builder
  memoryCard(item: MemoryEntry) {
    SwipeRow({ rowKey: 'memory-' + item.id, label: t('这条记忆'), activeRow: this.swipeRow,
      disabled: this.locked(), onOpen: (key: string) => { this.swipeRow = key; },
      onDelete: () => this.remove(item.id, t('这条记忆')) }) {
      Column({ space: 8 }) {
        Row({ space: 6 }) {
          SymbolGlyph(memoryScopeIcon(this.entryScope(item)))
            .fontSize(15).fontColor([memoryScopeColor(this.entryScope(item), this.appearance.accent)])
          Text(this.memoryLabel(item.threadId, item.projectId)).fontFamily(this.appearance.fontFamily)
            .fontSize(13).fontWeight(FontWeight.Medium).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            .fontColor(memoryScopeColor(this.entryScope(item), this.appearance.accent))
          Text(shortTime(item.updatedAt)).fontFamily(this.appearance.fontFamily).fontSize(Font.caption)
            .fontColor($r('app.color.text_secondary'))
        }.width('100%')
        Text(item.content).fontFamily(this.appearance.fontFamily).fontSize(16).lineHeight(24).maxLines(4)
          .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%').fontColor($r('app.color.text_primary'))
        Row({ space: 5 }) {
          SymbolGlyph(item.automatic ? $r('sys.symbol.wand_and_stars') : $r('sys.symbol.pencil_tip'))
            .fontSize(13).fontColor([$r('app.color.text_secondary')])
          Text(item.automatic ? t('自动提取') : t('手动添加')).fontFamily(this.appearance.fontFamily)
            .fontSize(Font.caption).fontColor($r('app.color.text_secondary')).layoutWeight(1)
          if (item.sourceThreadId && item.sourceMessageId) {
            Button({ type: ButtonType.Capsule }) {
              Row({ space: 4 }) {
                Text(t('来源')).fontFamily(this.appearance.fontFamily).fontSize(12).fontColor(this.appearance.accent)
                SymbolGlyph($r('sys.symbol.arrow_up_right')).fontSize(12).fontColor([this.appearance.accent])
              }
            }.height(28).padding({ left: 10, right: 10 }).backgroundColor(gradientColor(this.appearance.accent, 0.08))
            .responseRegion({ x: -6, y: -6, width: '120%', height: 40 }).id('memory-source-' + item.id)
            .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null).accessibilityText(t('查看记忆来源'))
            .onClick(async () => {
              if (await this.app.openMessage(item.sourceThreadId || '', item.sourceMessageId || '')) { this.onUse(); }
            })
          }
        }.width('100%').constraintSize({ minHeight: 22 })
      }.padding({ left: 16, right: 16, top: 14, bottom: 10 }).width('100%').backgroundColor($r('app.color.surface'))
      .borderRadius(Radius.lg).border({ width: 0.5, color: $r('app.color.divider') })
      .stateStyles({ pressed: { .opacity(0.75) }, normal: { .opacity(1) } })
      .onClick(() => { if (!this.locked()) { this.editMemory(item); } })
    }
  }

  @Builder
  memoryTab() {
    List({ space: 10 }) {
      if (!this.searching) {
        ListItem() { MemoryOverview({ app: this.app }) }
      }
      ListItem() { this.memoryFilters() }
      if (this.memories().length === 0) {
        ListItem() {
          EmptyState({ icon: this.memoryQuery.trim() ? $r('sys.symbol.magnifyingglass') : $r('sys.symbol.bookmark_notepad'),
            title: this.memoryQuery.trim() ? t('没有匹配的记忆') : this.memoryFilter === 0 ? t('还没有记忆') : t('此范围内暂无记忆'),
            caption: !this.memoryQuery.trim() && this.memoryFilter === 0 ? t('添加你的偏好、身份背景或常用约定；也可以长按聊天消息保存。') : '' })
        }
      }
      ForEach(this.memories(), (item: MemoryEntry) => {
        ListItem() { this.memoryCard(item) }
      }, (item: MemoryEntry) => item.id + ':' + item.updatedAt)
    }.width('100%').height('100%').attributeModifier(PageStyles.form).padding({ left: Space.page, right: Space.page })
    .scrollBar(BarState.Off).contentStartOffset(Space.sm).contentEndOffset(Space.lg).edgeEffect(EdgeEffect.Spring)
  }

  @Builder
  serverTab() {
    List({ space: Space.md }) {
      ListItem() { Text(t('远程工具每次调用前都需确认。')).productivityCaption(this.appearance.fontFamily) }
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
        ListItem() { EmptyState({ icon: $r('sys.symbol.connection'), title: t("还没有 MCP 服务"), caption: t("添加远程 MCP 服务后，助手可以调用它提供的工具。") }) }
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
    }.width('100%').height('100%').attributeModifier(PageStyles.form).padding({ left: Space.page, right: Space.page }).scrollBar(BarState.Off)
    .contentEndOffset(Space.lg).edgeEffect(EdgeEffect.Spring)
  }

  @Builder
  fieldLabel(text: string, top: number) {
    Text(text).fontFamily(this.appearance.fontFamily).fontSize(13).fontColor($r('app.color.text_secondary')).width('100%').padding({ left: 4, top: top })
  }

  @Builder
  editorPage() {
    Column() {
      Scroll() {
        Column({ space: Space.sm }) {
          if (this.tab === 'mcp') {
            this.fieldLabel(t("服务名称"), 0)
            TextInput({ text: this.name, placeholder: t("例如：公司知识库") }).fontFamily(this.appearance.fontFamily)
              .id('productivity-name').attributeModifier(Styles.input).backgroundColor($r('app.color.surface'))
              .maxLength(40).onChange((value) => { this.name = value; })
            this.fieldLabel(t("服务地址"), Space.sm)
            TextInput({ text: this.url, placeholder: 'https://example.com/mcp' }).fontFamily(this.appearance.fontFamily).id('mcp-url').type(InputType.URL)
              .attributeModifier(Styles.input).backgroundColor($r('app.color.surface'))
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
                .id('mcp-token').type(InputType.Password).attributeModifier(Styles.input).backgroundColor($r('app.color.surface'))
                .onChange((value) => { this.token = value; })
            }
          } else {
            TextArea({ text: this.content, placeholder: t("例如：回答优先使用中文，代码示例使用 ArkTS。") })
              .fontFamily(this.appearance.fontFamily).id('productivity-content').attributeModifier(Styles.area)
              .backgroundColor($r('app.color.surface')).height(174).fontSize(16).lineHeight(24).showCounter(true)
              .borderRadius(Radius.lg).padding(16).border({ width: 1, color: this.writing ? this.appearance.accentOutline : $r('app.color.divider') })
              .animation({ duration: this.appearance.effectStrength > 0 ? Motion.fast : 0, curve: Motion.standard })
              .onFocus(() => { this.writing = true; }).onBlur(() => { this.writing = false; })
              .maxLength(2000).onChange((value) => { this.content = value; })
            this.fieldLabel(t('生效范围'), Space.lg)
            MemoryScopePicker({ scope: this.scope, disabled: this.locked(), onSelect: (value: MemoryScope) => { this.scope = value; },
              projectLabel: this.projectScope() ? this.memoryLabel('', this.projectScope()) : '',
              threadLabel: this.memoryLabel(this.app.productivity.memories.find((item) => item.id === this.editingId)?.threadId || this.app.active.id) })
          }
          if (this.error.length > 0) {
            Banner({ text: this.error, compId: 'productivity-error' }).margin({ top: Space.sm })
          }
        }.width('100%').padding({ left: Space.page, right: Space.page, top: Space.sm, bottom: Space.lg })
      }.layoutWeight(1).scrollBar(BarState.Off).align(Alignment.Top)
      BottomBar() {
        Row({ space: Space.md }) {
          if (this.editingId.length > 0) {
            Button(t("删除")).fontFamily(this.appearance.fontFamily).attributeModifier(Btn.danger).enabled(!this.locked())
              .onClick(() => this.remove(this.editingId, this.tab === 'memory' ? t("这条记忆") : t("这个 MCP 服务")))
          }
          Button(this.busy ? t("正在保存…") : t("保存")).fontFamily(this.appearance.fontFamily).id('save-productivity').attributeModifier(Btn.primary).layoutWeight(1)
            .enabled(this.canSave()).onClick(() => this.save())
        }.width('100%')
      }
    }.width('100%').height('100%').attributeModifier(PageStyles.form)
  }

  @Builder
  listPage() {
    Column() {
      Segmented({ options: [t("记忆"), 'MCP'], selected: this.currentIndex(), compIdPrefix: 'tab',
        onSelect: (index: number) => this.selectTab(index) })
        .padding({ left: Space.page, right: Space.page, top: Space.xs, bottom: Space.xs })
      Tabs({ index: this.currentIndex(), controller: this.tabs }) {
        TabContent() { this.memoryTab() }
        TabContent() { this.serverTab() }
      }.barHeight(0).layoutWeight(1).animationDuration(this.appearance.effectStrength > 0 ? 250 : 0).scrollable(false)
      .onChange((index: number) => { this.swipeRow = ''; this.tab = TABS[index]; })
      if (this.error.length > 0) {
        Banner({ text: this.error }).padding({ left: Space.page, right: Space.page })
      }
      BottomBar() {
        Button(this.tab === 'memory' ? t("添加记忆") : t("添加 MCP 服务")).fontFamily(this.appearance.fontFamily)
          .id('add-productivity').attributeModifier(Btn.primary).width('100%')
          .enabled(!this.locked() && (this.tab !== 'mcp' || this.app.productivity.servers.length < 10))
          .onClick(() => this.createEntry())
      }
    }.width('100%').height('100%').attributeModifier(PageStyles.form)
  }
  build() {
    if (this.editorOnly) { this.editorPage() }
    else { this.listPage() }
  }
}
