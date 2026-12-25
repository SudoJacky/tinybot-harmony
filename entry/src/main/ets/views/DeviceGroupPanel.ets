import { scanBarcode, scanCore } from '@kit.ScanKit';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { AnimatorResult, ColorMetrics, FrameCallback } from '@kit.ArkUI';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { deviceFormIcon } from '../common/DeviceForm';
import { Btn, Font, Motion, Radius, Space, Styles } from '../common/Theme';
import { noticeBanner, emptyState, GroupCard, IconButton, NavRow, rowDivider } from '../common/Widgets';
import { CollaborationThread, GroupDevice } from '../model/DeviceCollaboration';
import { t } from '../model/I18n';
import { CollaborationSessions } from '../services/CollaborationSessions';
import { DeviceGroup, PairingRequest } from '../services/DeviceGroup';
import { PairingCode } from './PairingCode';

const PANEL_MAX_WIDTH: number = 720;
const INVITATION_MAX_WIDTH: number = 376;
const SCAN_CANCELLED: number = 1000500002;

class InvitationFrame extends FrameCallback {
  private readonly action: () => void;
  constructor(action: () => void) { super(); this.action = action; }
  onIdle(): void { this.action(); }
}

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
export struct DeviceGroupPanel {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink @Watch('groupChanged') group: DeviceGroup;
  @ObjectLink sessions: CollaborationSessions;
  @State private showInvitation: boolean = false;
  @State private invitationProgress: number = 0;
  @State private showConnection: boolean = false;
  @State private endpoint: string = '';
  @State private inviting: boolean = false;
  @State private scanning: boolean = false;
  initialText: string = '';
  onBack: () => void = () => {};
  onOpenChat: (device: GroupDevice, thread: string, draft?: string) => void = () => {};
  private mounted: boolean = false;
  private openingChat: boolean = false;
  private invitationClosing: boolean = false;
  private invitationMotion?: AnimatorResult;

  aboutToAppear(): void { this.mounted = true; }
  aboutToDisappear(): void {
    this.mounted = false;
    this.cancelInvitationMotion();
    this.group.clearInvitation();
    if (!this.openingChat) { this.sessions.select(''); }
  }

  private groupChanged(): void {
    if (!this.group.enabled) { this.dismissInvitation(); this.showConnection = false; }
  }

  private selectedDevice(): GroupDevice | undefined {
    return this.group.peers.find(peer => peer.key === this.sessions.selected);
  }

  private openChat(thread: string): void {
    const device = this.selectedDevice();
    if (!device) { return; }
    this.openingChat = true;
    this.onOpenChat(device, thread, this.initialText || undefined);
  }

  private async invite(): Promise<void> {
    if (this.inviting || this.invitationClosing) { return; }
    this.inviting = true;
    try {
      await this.group.invite();
      if (this.mounted && this.group.invitation && !this.showInvitation) {
        this.invitationProgress = this.appearance.effectStrength === 0 ? 1 : 0;
        this.showInvitation = true;
      }
    } finally { this.inviting = false; }
  }

  private presentInvitation(): void {
    if (this.invitationProgress > 0 || this.appearance.effectStrength === 0) { return; }
    const ui = this.getUIContext();
    ui.postFrameCallback(new InvitationFrame(() => {
      if (!this.mounted || !this.showInvitation || this.invitationClosing) { return; }
      this.animateInvitation(true);
    }));
  }

  private dismissInvitation(): void {
    if (!this.showInvitation || this.invitationClosing) { return; }
    this.invitationClosing = true;
    this.animateInvitation(false, () => {
      if (!this.mounted) { return; }
      this.showInvitation = false;
      this.group.clearInvitation();
      this.invitationClosing = false;
    });
  }

  private cancelInvitationMotion(): void {
    const motion = this.invitationMotion;
    this.invitationMotion = undefined;
    motion?.cancel();
  }

  private animateInvitation(open: boolean, onFinish?: () => void): void {
    this.cancelInvitationMotion();
    const target = open ? 1 : 0;
    if (this.invitationProgress === target || this.appearance.effectStrength === 0) {
      this.invitationProgress = target;
      onFinish?.();
      return;
    }
    const motion = this.getUIContext().createAnimator({ duration: open ? Motion.drawer : Motion.medium,
      easing: open ? 'ease-out' : 'ease-in-out', begin: this.invitationProgress, end: target,
      fill: 'none', direction: 'normal', iterations: 1, delay: 0 });
    this.invitationMotion = motion;
    motion.onFrame = (progress: number) => {
      if (this.invitationMotion === motion) { this.invitationProgress = progress; }
    };
    motion.onFinish = () => {
      if (this.invitationMotion !== motion) { return; }
      this.invitationMotion = undefined;
      this.invitationProgress = target;
      onFinish?.();
    };
    motion.play();
  }

  private async scan(): Promise<void> {
    if (this.scanning) { return; }
    this.scanning = true;
    try {
      if (canIUse('SystemCapability.Multimedia.Scan.ScanBarcode')) {
        const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
        const result = await scanBarcode.startScanForResult(context, { scanTypes: [scanCore.ScanType.QR_CODE], enableMultiMode: false });
        if (this.mounted && this.group.enabled) { this.group.join(result.originalValue); }
      }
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
      MenuItem({ content: t('关闭设备协同') }).onClick(() => this.group.turnOff())
      if (this.group.peers.length > 0) {
        MenuItem({ content: t('离开设备组') }).onClick(() => this.confirmLeave())
      }
    }
  }

  @Builder
  header() {
    Row({ space: Space.sm }) {
      IconButton({ chevron: 'left', label: t('返回'), compId: 'device-group-back', onTap: this.onBack })
      Text(t('设备组')).fontFamily(this.appearance.fontFamily).fontSize(18).fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary')).layoutWeight(1)
      if (this.group.enabled) {
        IconButton({ icon: $r('sys.symbol.ellipsis_circle'), label: t('更多操作') })
          .bindMenu(this.groupMenu, { systemMaterial: this.appearance.menu, mask: false })
      }
    }.width('100%').padding({ top: Space.sm, bottom: Space.sm })
  }

  @Builder
  invitationCard() {
    Scroll() {
      Column({ space: Space.sm }) {
        Row() {
          Blank().width(44)
          Text(t('邀请设备')).layoutWeight(1).fontFamily(this.appearance.fontFamily).fontSize(18)
            .fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary')).textAlign(TextAlign.Center)
          IconButton({ icon: $r('sys.symbol.xmark'), iconSize: 14, label: t('关闭'), compId: 'device-group-close-invitation',
            onTap: () => this.dismissInvitation() })
        }.width('100%')
        if (this.group.error) { noticeBanner({ appearance: this.appearance, text: this.group.error }) }
        if (this.group.joinRequests.length > 0) {
          GroupCard() {
            ForEach(this.group.joinRequests, (request: PairingRequest, index: number) => {
              if (index > 0) { rowDivider() }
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
          PairingCode({ value: this.group.invitation, presented: this.invitationProgress > 0,
            onFailure: (error: Error) => this.group.fail('pairing_code_failed', error) })
          Text(t('5 分钟内可邀请多台设备。批准后，对方可查看组内会话并发起任务。'))
            .fontFamily(this.appearance.fontFamily).fontSize(Font.caption).lineHeight(18).textAlign(TextAlign.Center)
            .fontColor($r('app.color.text_secondary')).width('100%').constraintSize({ maxWidth: 280 })
        } else {
          Text(this.group.address ? t('二维码已过期') : t('请连接同一局域网后重试。'))
            .fontFamily(this.appearance.fontFamily).fontSize(Font.body).fontColor($r('app.color.text_secondary'))
        }
        Button(t('刷新二维码')).id('device-group-refresh').attributeModifier(Btn.text)
          .enabled(!!this.group.address && !this.inviting)
          .onClick(() => this.invite())
      }.width('100%').padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.lg })
    }.id('device-group-invitation-dialog').width('100%').constraintSize({ maxWidth: INVITATION_MAX_WIDTH, maxHeight: '90%' })
      .scrollBar(BarState.Auto).borderRadius(Radius.xl).clip(true)
      .backgroundColor($r('app.color.surface')).border({ width: 0.5, color: $r('app.color.divider') })
      .shadow({ radius: 28, color: '#24000000', offsetY: 10 })
      .opacity(this.invitationProgress)
      .scale({ x: 0.96 + this.invitationProgress * 0.04, y: 0.96 + this.invitationProgress * 0.04 })
  }

  @Builder
  invitationDialog() {
    Stack({ alignContent: Alignment.Center }) {
      Column().id('device-group-invitation-backdrop').width('100%').height('100%')
        .backdropBlur(this.invitationProgress * 12)
        .backgroundColor(ColorMetrics.rgba(0, 0, 0, this.invitationProgress * 0.19).color)
        .accessibilityLevel('no').onClick(() => this.dismissInvitation())
      Stack({ alignContent: Alignment.Center }) {
        this.invitationCard()
      }.width('100%').height('100%').padding({ left: Space.lg, right: Space.lg })
        .hitTestBehavior(HitTestMode.Transparent)
    }.width('100%').height('100%')
  }

  @Builder
  connectionSheet() {
    Column({ space: Space.md }) {
      if (this.group.error) { noticeBanner({ appearance: this.appearance, text: this.group.error }) }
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
        if (index > 0) { rowDivider() }
        NavRow({ title: peer.name, icon: deviceFormIcon(peer.form),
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
      Button(t('新建会话')).attributeModifier(Btn.tonal)
        .enabled(this.sessions.online && !this.sessions.busy)
        .onClick(() => this.openChat(''))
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
          if (index > 0) { rowDivider() }
          NavRow({ title: thread.title, subtitle: collaborationStatus(thread), onTap: () => this.openChat(thread.id) })
        }, (thread: CollaborationThread) => thread.id + ':' + thread.title + ':' + collaborationStatus(thread))
      }
    } else {
      emptyState({ appearance: this.appearance, title: !this.sessions.online ? t('设备离线') :
        this.sessions.hasCatalog ? t('此设备暂无会话') : t('正在同步…') })
    }
  }

  @Builder
  pairingActions() {
    Row({ space: Space.sm }) {
      Button(t('邀请设备')).id('device-group-invite').attributeModifier(Btn.tonal).layoutWeight(1)
        .enabled(!!this.group.address && !this.inviting).onClick(() => this.invite())
      if (canIUse('SystemCapability.Multimedia.Scan.ScanBarcode')) {
        Button(t('扫码加入')).id('device-group-scan').attributeModifier(Btn.tonal).layoutWeight(1)
          .enabled(!this.scanning && !this.group.joiningInvitation).onClick(() => this.scan())
      }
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
            noticeBanner({ appearance: this.appearance, text: t('等待邀请设备确认…'), danger: false, icon: $r('sys.symbol.connection') })
          }
          if (!this.group.address) {
            noticeBanner({ appearance: this.appearance, text: t('请连接同一局域网后重试。'), danger: false, icon: $r('sys.symbol.connection') })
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

  build() {
    Column() {
      Column({ space: Space.xs }) {
        this.header()
        if (this.group.error) { noticeBanner({ appearance: this.appearance, text: this.group.error }) }
        if (this.sessions.catalogWarning) { noticeBanner({ appearance: this.appearance, text: this.sessions.catalogWarning }) }
        this.hub()
      }.width('100%').height('100%').constraintSize({ maxWidth: PANEL_MAX_WIDTH }).padding({ left: Space.page, right: Space.page })
    }.width('100%').height('100%')
      .bindContentCover(this.showInvitation, this.invitationDialog(), { modalTransition: ModalTransition.NONE,
        backgroundColor: Color.Transparent, onAppear: () => this.presentInvitation(),
        onWillDismiss: () => this.dismissInvitation() })
  }
}
