import { scanBarcode, scanCore } from '@kit.ScanKit';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { Btn, Font, Radius, Space, Styles } from '../common/Theme';
import { Banner, EmptyState, GroupCard, IconButton, NavRow, RowDivider } from '../common/Widgets';
import { CollaborationThread, CollaborationMessageState, CollaborationTool, GroupDevice } from '../model/DeviceCollaboration';
import { t } from '../model/I18n';
import { MAX_INPUT_TEXT } from '../model/PendingInput';
import { toolStatusLabel, toolTitle } from '../model/ToolPresentation';
import { CollaborationSessions } from '../services/CollaborationSessions';
import { DeviceGroup, PairingRequest } from '../services/DeviceGroup';
import { MarkdownView } from './MarkdownView';
import { PairingCode } from './PairingCode';

const PANEL_MAX_WIDTH: number = 720;
const SCAN_CANCELLED: number = 1000500002;

export function collaborationStatus(thread: CollaborationThread): string {
  if (thread.phase === 'idle' && thread.status === 'stopped') { return t('已停止'); }
  if (thread.error) { return t('执行出错'); }
  if (thread.waiting) { return t('等待执行设备确认'); }
  if (thread.phase === 'running') { return t('执行中'); }
  if (thread.phase === 'compacting') { return t('压缩中'); }
  if (thread.phase === 'memory') { return t('整理记忆中'); }
  if (thread.status === 'stopped') { return t('已停止'); }
  if (thread.status === 'complete') { return t('已完成'); }
  return '';
}

@Component
struct CollaborationMessageCard {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink message: CollaborationMessageState;

  build() {
    Row() {
      if (this.message.role === 'user') { Blank().layoutWeight(1) }
      Column({ space: Space.sm }) {
        if (this.message.thinking && !this.message.content && this.message.status === 'generating') {
          Text(t('正在思考…')).fontFamily(this.appearance.fontFamily).fontSize(Font.caption)
            .fontColor($r('app.color.text_secondary'))
        }
        ForEach(this.message.tools, (tool: CollaborationTool) => {
          Text(toolTitle(tool.name) + ' · ' + toolStatusLabel(tool.status)).fontFamily(this.appearance.fontFamily)
            .fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
        }, (tool: CollaborationTool) => tool.id + ':' + tool.status)
        if (this.message.content) {
          MarkdownView({ content: this.message.content, streaming: this.message.status === 'generating' })
        }
        if (this.message.error) {
          Text(this.message.error).fontFamily(this.appearance.fontFamily).fontSize(Font.caption)
            .fontColor(this.message.status === 'stopped' ? $r('app.color.text_secondary') : $r('app.color.danger'))
        }
      }.width(this.message.role === 'user' ? '86%' : '100%').alignItems(HorizontalAlign.Start)
        .padding(this.message.role === 'user' ? Space.md : 0).borderRadius(Radius.lg)
        .backgroundColor(this.message.role === 'user' ? this.appearance.userBubble : Color.Transparent)
    }.width('100%')
  }
}

@Component
export struct DeviceGroupPanel {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink @Watch('groupChanged') group: DeviceGroup;
  @ObjectLink sessions: CollaborationSessions;
  @State private showInvitation: boolean = false;
  @State private showConnection: boolean = false;
  @State private endpoint: string = '';
  @State private inviting: boolean = false;
  @State private scanning: boolean = false;
  initialText: string = '';
  onBack: () => void = () => {};
  private mounted: boolean = false;
  private scroller: Scroller = new Scroller();
  private following: boolean = true;

  aboutToAppear(): void { this.mounted = true; }
  aboutToDisappear(): void {
    this.mounted = false;
    this.group.clearInvitation();
    this.sessions.select('');
  }

  private groupChanged(): void {
    if (!this.group.enabled) { this.showInvitation = false; this.showConnection = false; }
  }

  private selectedDevice(): GroupDevice | undefined {
    return this.group.peers.find(peer => peer.key === this.sessions.selected);
  }

  private conversationTitle(): string {
    return this.sessions.current?.title ||
      this.sessions.threads.find(thread => thread.id === this.sessions.threadId)?.title || t('会话');
  }

  private conversationSubtitle(): string {
    const device = this.selectedDevice()?.name || '';
    let status = '';
    if (!this.sessions.online) { status = t('正在重连…'); }
    else if (this.sessions.busy) { status = t('等待执行端确认…'); }
    else if (!this.sessions.current) { status = t('正在同步…'); }
    else if (!this.error() || this.sessions.current.status === 'stopped') { status = collaborationStatus(this.sessions.current); }
    return device && status ? device + ' · ' + status : device || status;
  }

  private error(): string {
    if (this.sessions.threadId) {
      const error = this.sessions.current?.error || '';
      const latest = this.sessions.messages[this.sessions.messages.length - 1];
      return this.sessions.error || (latest?.status === 'stopped' && latest.error === error ? '' : error);
    }
    return this.sessions.error || this.group.error;
  }

  private openThread(): void {
    if (!this.sessions.threadId) { return; }
    if (this.initialText && !this.sessions.draft) { this.sessions.draft = this.initialText; this.initialText = ''; }
    this.following = true;
  }

  private async invite(): Promise<void> {
    if (this.inviting) { return; }
    this.inviting = true;
    try {
      await this.group.invite();
      if (this.mounted && this.group.invitation) { this.showInvitation = true; }
    } finally { this.inviting = false; }
  }

  private dismissInvitation(): void {
    this.showInvitation = false;
    this.group.clearInvitation();
  }

  private async scan(): Promise<void> {
    if (this.scanning) { return; }
    this.scanning = true;
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const result = await scanBarcode.startScanForResult(context, { scanTypes: [scanCore.ScanType.QR_CODE], enableMultiMode: false });
      if (this.mounted && this.group.enabled) { this.group.join(result.originalValue); }
    } catch (error) {
      if (this.mounted && (error as BusinessError).code !== SCAN_CANCELLED) {
        this.group.fail('scan_failed', error as Error);
      }
    } finally { this.scanning = false; }
  }

  private confirmLeave(): void {
    this.getUIContext().showAlertDialog({ message: t('离开此设备组并清除本机的配对记录？'),
      primaryButton: { value: t('取消'), action: () => {} },
      secondaryButton: { value: t('离开设备组'), action: () => this.group.leave() } });
  }

  private confirmRemove(): void {
    const peer = this.selectedDevice();
    if (!peer) { return; }
    this.getUIContext().showAlertDialog({ message: t('断开连接并移除设备「{0}」？', [peer.name]),
      primaryButton: { value: t('取消'), action: () => {} },
      secondaryButton: { value: t('移除此设备'), action: () => {
        this.group.forget(peer.key);
        if (!this.sessions.selected) { this.showConnection = false; }
      } } });
  }

  @Builder
  groupMenu() {
    Menu() {
      MenuItem({ content: t('关闭设备协同') }).onClick(() => this.group.disable())
      if (this.group.peers.length > 0) {
        MenuItem({ content: t('离开设备组') }).onClick(() => this.confirmLeave())
      }
    }
  }

  @Builder
  header() {
    Row({ space: Space.sm }) {
      IconButton({ chevron: 'left', label: t('返回'), compId: 'device-group-back', onTap: this.onBack })
      Column({ space: 2 }) {
        Text(this.sessions.threadId ? this.conversationTitle() : t('设备组')).fontFamily(this.appearance.fontFamily)
          .fontSize(18).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.sessions.threadId && this.conversationSubtitle()) {
          Text(this.conversationSubtitle()).fontFamily(this.appearance.fontFamily).fontSize(Font.caption)
            .fontColor($r('app.color.text_secondary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      if (this.sessions.threadId) {
        if (this.sessions.current?.phase === 'running') {
          IconButton({ icon: $r('sys.symbol.square_fill'), iconSize: 14, label: t('停止生成'),
            disabled: !this.sessions.online || this.sessions.busy, onTap: () => this.sessions.command('stop') })
        }
      } else if (this.group.enabled) {
        IconButton({ icon: $r('sys.symbol.ellipsis_circle'), label: t('更多操作') })
          .bindMenu(this.groupMenu, { systemMaterial: this.appearance.menu, mask: false })
      }
    }.width('100%').padding({ top: Space.sm, bottom: Space.sm })
  }

  @Builder
  invitationSheet() {
    Scroll() {
      Column({ space: Space.md }) {
        if (this.group.error) { Banner({ text: this.group.error }) }
        if (this.group.joinRequests.length > 0) {
          GroupCard() {
            ForEach(this.group.joinRequests, (request: PairingRequest, index: number) => {
              if (index > 0) { RowDivider() }
              Column({ space: Space.sm }) {
                Text(t('「{0}」请求加入设备组', [request.name])).fontFamily(this.appearance.fontFamily)
                  .fontSize(Font.body).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
                  .fontColor($r('app.color.text_primary')).width('100%')
                Row({ space: Space.sm }) {
                  Button(t('拒绝')).attributeModifier(Btn.tonal).layoutWeight(1)
                    .onClick(() => this.group.confirmJoin(request.key, false))
                  Button(t('允许加入')).attributeModifier(Btn.tonal).layoutWeight(1)
                    .onClick(() => this.group.confirmJoin(request.key, true))
                }.width('100%')
              }.width('100%').padding(Space.md)
            }, (request: PairingRequest) => request.key)
          }
        }
        if (this.group.invitation) {
          PairingCode({ value: this.group.invitation })
          Text(t('同一个二维码五分钟内可供多台设备扫码。确认入组后，对方可查看组内会话并发起任务。'))
            .fontFamily(this.appearance.fontFamily).fontSize(Font.caption).lineHeight(19).textAlign(TextAlign.Center)
            .fontColor($r('app.color.text_secondary')).width('100%').constraintSize({ maxWidth: 300 })
        } else {
          Text(this.group.address ? t('二维码已过期') : t('请连接同一局域网后重试。'))
            .fontFamily(this.appearance.fontFamily).fontSize(Font.body).fontColor($r('app.color.text_secondary'))
        }
        Button(t('刷新二维码')).id('device-group-refresh').attributeModifier(Btn.text)
          .enabled(!!this.group.address && !this.inviting)
          .onClick(() => this.invite())
      }.width('100%').padding({ left: Space.page, right: Space.page, top: Space.sm, bottom: Space.xl })
    }.width('100%').scrollBar(BarState.Auto)
  }

  @Builder
  connectionSheet() {
    Column({ space: Space.md }) {
      if (this.group.error) { Banner({ text: this.group.error }) }
      if (this.group.address) {
        Text(this.group.address + ':' + this.group.listenPort).fontFamily(this.appearance.fontFamily)
          .fontSize(Font.caption).fontColor($r('app.color.text_secondary')).copyOption(CopyOptions.LocalDevice)
      }
      TextInput({ text: this.endpoint, placeholder: t('自有转发地址（主机名:端口）') })
        .width('100%').fontFamily(this.appearance.fontFamily).attributeModifier(Styles.input)
        .onChange((value: string) => { this.endpoint = value; })
      Row({ space: Space.sm }) {
        Button(t('移除此设备')).attributeModifier(Btn.danger).onClick(() => this.confirmRemove())
        Blank()
        Button(t('保存')).attributeModifier(Btn.primary).onClick(() => {
          if (this.group.endpoint(this.sessions.selected, this.endpoint)) { this.showConnection = false; }
        })
      }.width('100%')
    }.width('100%').alignItems(HorizontalAlign.Start).padding({ left: Space.page, right: Space.page, bottom: Space.xl })
  }

  @Builder
  devices() {
    GroupCard() {
      ForEach(this.group.peers, (peer: GroupDevice, index: number) => {
        if (index > 0) { RowDivider() }
        NavRow({ title: peer.name, icon: $r('sys.symbol.connection'),
          subtitle: this.group.online.includes(peer.key) ?
            (this.sessions.runningDevices.includes(peer.key) ? t('执行中') : t('在线')) : t('离线'),
          active: this.sessions.selected === peer.key, trailing: 'select', onTap: () => this.sessions.select(peer.key) })
      }, (peer: GroupDevice) => peer.key)
    }
  }

  @Builder
  deviceSessions() {
    Row({ space: Space.sm }) {
      Text(this.selectedDevice()?.name || '').fontFamily(this.appearance.fontFamily).fontSize(Font.body)
        .fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
      Button(this.sessions.busy ? t('正在新建…') : t('新建会话')).attributeModifier(Btn.tonal)
        .enabled(this.sessions.online && !this.sessions.busy)
        .onClick(async () => { await this.sessions.command('create'); this.openThread(); })
      IconButton({ icon: $r('sys.symbol.gearshape'), label: t('连接设置'), onTap: () => {
        this.endpoint = this.selectedDevice()?.endpoint || '';
        this.showConnection = true;
      } })
      .bindSheet($$this.showConnection, this.connectionSheet(), { radius: Radius.sheet, height: SheetSize.FIT_CONTENT,
        title: { title: t('连接设置'), subtitle: this.selectedDevice()?.name },
        keyboardAvoidMode: SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE, dragBar: true,
        backgroundColor: $r('app.color.page_background') })
    }.width('100%')
    if (this.sessions.threads.length) {
      GroupCard() {
        ForEach(this.sessions.threads, (thread: CollaborationThread, index: number) => {
          if (index > 0) { RowDivider() }
          NavRow({ title: thread.title, subtitle: collaborationStatus(thread), onTap: () => {
            this.sessions.select(this.sessions.selected, thread.id);
            this.openThread();
          } })
        }, (thread: CollaborationThread) => thread.id + ':' + thread.title + ':' + collaborationStatus(thread))
      }
    } else {
      EmptyState({ title: !this.sessions.online ? t('设备离线') :
        this.sessions.hasCatalog ? t('此设备暂无会话') : t('正在同步…') })
    }
  }

  @Builder
  pairingActions() {
    Row({ space: Space.sm }) {
      Button(t('邀请设备')).id('device-group-invite').attributeModifier(Btn.tonal).layoutWeight(1)
        .enabled(!!this.group.address && !this.inviting).onClick(() => this.invite())
      Button(t('扫码加入')).id('device-group-scan').attributeModifier(Btn.tonal).layoutWeight(1)
        .enabled(!this.scanning && !this.group.joiningInvitation).onClick(() => this.scan())
    }.width('100%').constraintSize({ maxWidth: 320 })
  }

  @Builder
  pairingCard() {
    GroupCard() {
      Column({ space: Space.md }) {
        Stack() {
          SymbolGlyph($r('sys.symbol.connection')).fontSize(24).fontColor([this.appearance.accent])
            .accessibilityLevel('no')
        }.width(52).height(52).borderRadius(Radius.md).backgroundColor($r('app.color.surface_variant'))
        if (this.group.enabled) {
          Text(t('暂无已配对设备')).fontFamily(this.appearance.fontFamily).fontSize(Font.title)
            .fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary')).textAlign(TextAlign.Center)
        }
        Text(this.group.enabled ? t('用另一台设备扫描邀请二维码。') :
          t('配对同一局域网中的设备，即可跨设备查看会话并发起任务。'))
          .fontFamily(this.appearance.fontFamily).fontSize(Font.small).lineHeight(20)
          .fontColor($r('app.color.text_secondary')).textAlign(TextAlign.Center).constraintSize({ maxWidth: 320 })
        if (this.group.enabled) {
          this.pairingActions()
        } else {
          Button(t('开启设备协同')).id('device-group-enable').attributeModifier(Btn.primary).enabled(!this.group.busy)
            .onClick(() => this.group.enable())
        }
      }.width('100%').padding(Space.xl)
    }
  }

  @Builder
  hub() {
    Scroll() {
      Column({ space: Space.lg }) {
        if (this.group.enabled) {
          if (this.group.joiningInvitation) {
            Banner({ text: t('等待邀请设备确认…'), danger: false, icon: $r('sys.symbol.connection') })
          }
          if (!this.group.address) {
            Banner({ text: t('请连接同一局域网后重试。'), danger: false, icon: $r('sys.symbol.connection') })
          }
        }
        if (this.group.enabled && this.group.peers.length > 0) {
          this.pairingActions()
          this.devices()
          if (this.sessions.selected) { this.deviceSessions() }
        } else {
          this.pairingCard()
        }
      }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: Space.sm, bottom: Space.xl })
    }.layoutWeight(1).width('100%').align(Alignment.Top)
  }

  @Builder
  conversation() {
    Scroll(this.scroller) {
      Column({ space: Space.xl }) {
        ForEach(this.sessions.messages, (message: CollaborationMessageState) => { CollaborationMessageCard({ message: message }) },
          (message: CollaborationMessageState) => this.sessions.threadId + ':' + message.id)
      }.width('100%').padding({ top: Space.md, bottom: Space.lg })
        .onAreaChange(() => { if (this.following) { this.scroller.scrollEdge(Edge.Bottom); } })
    }.layoutWeight(1).width('100%').align(Alignment.Top).onScrollFrameBegin((offset: number, state: ScrollState) => {
      if (state === ScrollState.Scroll) { this.following = false; }
      return { offsetRemain: offset };
    }).onScrollEdge((edge: Edge) => { if (edge === Edge.Bottom) { this.following = true; } })
    Row({ space: Space.xs }) {
      TextArea({ text: this.sessions.draft, placeholder: t('输入消息…') }).id('device-conversation-draft')
        .fontFamily(this.appearance.fontFamily).fontSize(Font.body).fontColor($r('app.color.text_primary'))
        .placeholderColor($r('app.color.text_tertiary')).backgroundColor(Color.Transparent)
        .constraintSize({ minHeight: 44, maxHeight: 116 }).layoutWeight(1).maxLength(MAX_INPUT_TEXT)
        .padding({ left: Space.sm, right: Space.xs, top: Space.sm, bottom: Space.sm })
        .onChange((value: string) => { this.sessions.draft = value; })
      IconButton({ animatedIcon: 'send', label: t('发送'), iconSize: 18, compId: 'device-conversation-send',
        fill: this.appearance.accent, tint: this.appearance.onAccent,
        disabled: !this.sessions.online || !this.sessions.draft.trim() || this.sessions.busy,
        onTap: () => { this.following = true; this.sessions.command('send'); } })
    }.width('100%').alignItems(VerticalAlign.Bottom).padding(Space.xs)
      .backgroundColor($r('app.color.surface')).borderRadius(Radius.xl)
      .border({ width: 0.5, color: $r('app.color.divider') })
      .margin({ bottom: Space.sm })
  }

  build() {
    Column() {
      Column({ space: Space.xs }) {
        this.header()
        if (this.error()) { Banner({ text: this.error() }) }
        if (this.sessions.threadId && this.group.enabled) { this.conversation() }
        else { this.hub() }
      }.width('100%').height('100%').constraintSize({ maxWidth: PANEL_MAX_WIDTH }).padding({ left: Space.page, right: Space.page })
    }.width('100%').height('100%')
      .bindSheet($$this.showInvitation, this.invitationSheet(), { radius: Radius.sheet, height: SheetSize.FIT_CONTENT,
        title: { title: t('邀请设备') }, dragBar: true, backgroundColor: $r('app.color.page_background'),
        onWillDismiss: () => this.dismissInvitation() })
  }
}
