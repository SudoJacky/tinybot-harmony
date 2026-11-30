import { scanBarcode, scanCore } from '@kit.ScanKit';
import { common } from '@kit.AbilityKit';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { Btn } from '../common/Theme';
import { Banner, NavRow } from '../common/Widgets';
import { t } from '../model/I18n';
import { CollaborationThread, CollaborationMessageState, CollaborationTool, GroupDevice } from '../model/DeviceCollaboration';
import { CollaborationSessions } from '../services/CollaborationSessions';
import { DeviceGroup } from '../services/DeviceGroup';
import { MarkdownView } from './MarkdownView';

export function collaborationStatus(thread: CollaborationThread): string {
  if (thread.phase === 'idle' && thread.status === 'stopped') { return t('已停止'); }
  if (thread.error) { return t('执行出错'); }
  if (thread.waiting) { return t('等待执行设备确认'); }
  if (thread.phase === 'running') { return t('执行中'); }
  if (thread.phase === 'compacting') { return t('压缩中'); }
  if (thread.phase === 'memory') { return t('整理记忆中'); }
  if (thread.status === 'stopped') { return t('已停止'); }
  if (thread.status === 'complete') { return t('已完成'); }
  return t('空闲');
}

@Component
struct CollaborationMessageCard {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink message: CollaborationMessageState;
  build() {
    Column({ space: 8 }) {
      Text(this.message.role === 'user' ? t('用户') : t('助手')).fontSize(12).fontColor($r('app.color.text_secondary'))
      if (this.message.thinking && !this.message.content && this.message.status === 'generating') {
        Text(t('正在思考…')).fontSize(13).fontColor($r('app.color.text_secondary'))
      }
      ForEach(this.message.tools, (tool: CollaborationTool) => {
        Text(tool.name + ' · ' + tool.status).fontSize(12).fontColor($r('app.color.text_secondary'))
      }, (tool: CollaborationTool) => tool.id + ':' + tool.status)
      if (this.message.content) { MarkdownView({ content: this.message.content, streaming: this.message.status === 'generating' }) }
      if (this.message.error) {
        Text(this.message.error).fontSize(13)
          .fontColor(this.message.status === 'stopped' ? $r('app.color.text_secondary') : $r('app.color.danger'))
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding(12).borderRadius(12)
      .backgroundColor(this.message.role === 'user' ? this.appearance.accentContainer : $r('app.color.surface'))
  }
}


@Component
export struct DeviceGroupPanel {
  @ObjectLink group: DeviceGroup;
  @ObjectLink sessions: CollaborationSessions;
  @State private settings: boolean = false;
  @State private endpoint: string = '';
  @State private scanning: boolean = false;
  @State private reading: boolean = false;
  initialText: string = '';
  private openThread(): void {
    if (!this.sessions.threadId) { return; }
    if (this.initialText && !this.sessions.draft) { this.sessions.draft = this.initialText; this.initialText = ''; }
    this.following = true; this.reading = true;
  }
  private scroller: Scroller = new Scroller();
  private following: boolean = true;

  private async scan(): Promise<void> {
    if (this.scanning) { return; }
    this.scanning = true;
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const result = await scanBarcode.startScanForResult(context, { scanTypes: [scanCore.ScanType.QR_CODE], enableMultiMode: false });
      if (this.group.enabled) { this.group.join(result.originalValue); }
    } catch (error) { this.group.fail('scan_failed', error as Error); }
    finally { this.scanning = false; }
  }
  private select(peer: GroupDevice): void {
    this.sessions.select(peer.key); this.endpoint = peer.endpoint || ''; this.settings = false;
  }
  private confirmLeave(): void {
    this.getUIContext().showAlertDialog({ message: t('离开此设备组并清除本机的配对记录？'),
      primaryButton: { value: t('取消'), action: () => {} },
      secondaryButton: { value: t('离开设备组'), action: () => this.group.leave() } });
  }
  aboutToDisappear(): void { this.group.clearInvitation(); this.sessions.select(''); }

  @Builder
  controls() {
    Row({ space: 8 }) {
      if (this.group.enabled) {
        Button(t('邀请设备')).attributeModifier(Btn.tonalSmall).enabled(!!this.group.address)
          .onClick(() => this.group.invite())
        Button(t('扫码加入')).attributeModifier(Btn.tonalSmall).enabled(!this.scanning).onClick(() => this.scan())
        Blank()
        Button(t('关闭')).attributeModifier(Btn.textSmall).onClick(() => this.group.disable())
      } else {
        Button(t('开启设备协同')).attributeModifier(Btn.primary).enabled(!this.group.busy).onClick(() => this.group.enable())
      }
    }.width('100%')
    if (this.group.invitation) {
      QRCode(this.group.invitation).width(216).height(216).padding(10).backgroundColor(Color.White)
      Text(t('扫码的设备可查看本组会话并发起任务。二维码五分钟内有效，仅限一台设备。'))
        .fontSize(13).fontColor($r('app.color.text_secondary'))
      Button(t('收起二维码')).attributeModifier(Btn.textSmall).onClick(() => this.group.clearInvitation())
    }
  }
  @Builder
  devices() {
    ForEach(this.group.peers, (peer: GroupDevice) => {
      NavRow({ title: peer.name, subtitle: this.group.online.includes(peer.key) ? (this.sessions.runningDevices.includes(peer.key) ? t('执行中') : t('在线')) : t('离线'),
        active: this.sessions.selected === peer.key, trailing: 'select', onTap: () => this.select(peer) })
    }, (peer: GroupDevice) => peer.key)
    if (this.group.peers.length > 0) {
      Button(t('离开设备组')).attributeModifier(Btn.textSmall).onClick(() => this.confirmLeave())
    }
    if (this.sessions.selected) {
      Row() {
        Button(t('新建会话')).attributeModifier(Btn.tonalSmall).enabled(this.sessions.online && !this.sessions.busy)
          .onClick(async () => { await this.sessions.command('create'); this.openThread(); })
        Blank()
        Button(t('连接设置')).attributeModifier(Btn.textSmall).onClick(() => {
          this.settings = !this.settings;
          this.endpoint = this.group.peers.find(peer => peer.key === this.sessions.selected)?.endpoint || '';
        })
      }.width('100%')
      if (this.settings) {
        if (this.group.address) { Text(this.group.address + ':' + this.group.listenPort).fontSize(13).copyOption(CopyOptions.LocalDevice) }
        TextInput({ text: this.endpoint, placeholder: t('自有转发地址（主机名:端口）') })
          .onChange((value: string) => { this.endpoint = value; })
        Row({ space: 8 }) {
          Button(t('保存')).attributeModifier(Btn.textSmall).onClick(() => this.group.endpoint(this.sessions.selected, this.endpoint))
          Button(t('移除此设备')).attributeModifier(Btn.textSmall).onClick(() => this.group.forget(this.sessions.selected))
        }
      }
      ForEach(this.sessions.threads, (thread: CollaborationThread) => {
        NavRow({ title: thread.title, subtitle: collaborationStatus(thread), onTap: () => {
          this.sessions.select(this.sessions.selected, thread.id); this.openThread();
        } })
      }, (thread: CollaborationThread) => thread.id + ':' + thread.title + ':' + collaborationStatus(thread))
    }
  }
  @Builder
  conversation() {
    Row({ space: 8 }) {
      Button(t('返回')).attributeModifier(Btn.textSmall).onClick(() => {
        this.reading = false; this.sessions.select(this.sessions.selected);
      })
      Text(this.sessions.current?.title || t('正在同步…')).fontSize(18).maxLines(1).layoutWeight(1)
      if (this.sessions.current?.phase === 'running') {
        Button(t('停止')).attributeModifier(Btn.textSmall).enabled(this.sessions.online && !this.sessions.busy)
          .onClick(() => this.sessions.command('stop'))
      }
    }.width('100%')
    if (this.sessions.current?.error) { Banner({ text: this.sessions.current.error, danger: true }) }
    if (this.sessions.current?.waiting) { Banner({ text: t('等待执行设备确认') }) }
    if (!this.sessions.online) { Banner({ text: t('设备连接已断开，远端状态尚未更新。') }) }
    Scroll(this.scroller) {
      Column({ space: 8 }) {
        ForEach(this.sessions.messages, (message: CollaborationMessageState) => { CollaborationMessageCard({ message: message }) },
          (message: CollaborationMessageState) => this.sessions.threadId + ':' + message.id)
      }.width('100%').onAreaChange(() => { if (this.following) { this.scroller.scrollEdge(Edge.Bottom); } })
    }.layoutWeight(1).width('100%').onScrollFrameBegin((offset: number, state: ScrollState) => {
      if (state === ScrollState.Scroll) { this.following = false; } return { offsetRemain: offset };
    }).onScrollEdge((edge: Edge) => { if (edge === Edge.Bottom) { this.following = true; } })
    TextArea({ text: this.sessions.draft, placeholder: t('发送消息') }).maxLength(24000).height(72)
      .onChange((value: string) => { this.sessions.draft = value; })
    Button(t('发送')).attributeModifier(Btn.primary).width('100%')
      .enabled(this.sessions.online && !!this.sessions.draft.trim() && !this.sessions.busy)
      .onClick(() => { this.following = true; this.sessions.command('send'); })
  }
  build() {
    Column({ space: 8 }) {
      if (this.group.error || this.sessions.error) { Banner({ text: this.sessions.error || this.group.error, danger: true }) }
      if (this.reading && this.sessions.threadId && this.group.enabled) {
        this.conversation()
      } else {
        Scroll() {
          Column({ space: 12 }) {
            this.controls()
            if (this.group.enabled) { this.devices() }
          }.width('100%')
        }.layoutWeight(1).width('100%')
      }
    }.width('100%').height('100%').padding(16)
  }
}
