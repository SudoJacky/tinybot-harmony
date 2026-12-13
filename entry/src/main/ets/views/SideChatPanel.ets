import { KeyCode } from '@kit.InputKit';
import { AnimatedIcon } from '../common/AnimatedIcon';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { handleDraftEnter } from '../common/KeyboardShortcuts';
import { ReplyScroll } from '../common/ReplyScroll';
import { ShuffleLoader } from '../common/ShuffleLoader';
import { Motion, Btn, Radius, Space } from '../common/Theme';
import { IconButton } from '../common/Widgets';
import { Diagnostics } from '../model/Diagnostics';
import { t } from '../model/I18n';
import { ChatViewModel } from '../viewmodel/ChatViewModel';
import { MessageViewModel, ThreadViewModel } from '../viewmodel/SessionViewModels';
import { MarkdownView } from './MarkdownView';

@Component
struct SideChatMessage {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  onGuideLink?: (id: string) => void;
  @ObjectLink message: MessageViewModel;

  build() {
    Column({ space: Space.xs }) {
      if (this.message.role === 'user') {
        Text(this.message.content).fontFamily(this.appearance.fontFamily).fontSize(15).lineHeight(22)
          .fontColor($r('app.color.text_primary')).copyOption(CopyOptions.LocalDevice)
          .constraintSize({ maxWidth: '88%' }).alignSelf(ItemAlign.End)
          .padding({ left: 14, right: 14, top: 9, bottom: 9 }).borderRadius(Radius.md)
          .backgroundColor(this.appearance.userBubble)
      } else if (this.message.content) {
        MarkdownView({ onGuideLink: this.onGuideLink, content: this.message.content, chatSpacing: true,
          streaming: this.message.status === 'generating', interrupted: this.message.status === 'stopped', fontSize: 15 })
      } else if (this.message.status === 'generating') {
        ShuffleLoader({ diameter: 20, label: t('正在执行') })
      }
      if (this.message.error) {
        Text(this.message.error).fontSize(13).fontColor($r('app.color.text_secondary')).copyOption(CopyOptions.LocalDevice)
      } else if (this.message.status === 'stopped') {
        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.stop_circle')).fontSize(14).fontColor([$r('app.color.text_secondary')]).accessibilityLevel('no')
          Text(t('已停止')).fontSize(13).fontColor($r('app.color.text_secondary'))
        }.transition(Motion.rise(0, 3))
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding({ bottom: Space.lg })
  }
}

@Component
export struct SideChatPanel {
  onGuideLink?: (id: string) => void;
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink app: ChatViewModel;
  @ObjectLink thread: ThreadViewModel;
  @Prop desktop: boolean = false;
  @Prop tabbed: boolean = true;
  @Prop active: boolean = true;
  @Prop enterToSend: boolean = false;
  onDelete: () => void = () => {};
  onBack: () => void = () => {};
  @State private focused: boolean = false;
  @State private composing: boolean = false;
  @State private sending: boolean = false;
  @State private reading: boolean = false;
  private editor: TextAreaController = new TextAreaController();
  private scroller: Scroller = new Scroller();
  private scrollTimer: number = -1;
  private mounted: boolean = false;
  private firstLayout: boolean = true;

  aboutToAppear(): void { this.mounted = true; }

  aboutToDisappear(): void {
    this.mounted = false;
    clearTimeout(this.scrollTimer);
    this.scrollTimer = -1;
  }

  private running(): boolean { return this.app.runningThreadIds.includes(this.thread.id); }
  private referenced(): boolean { return this.app.active.references.some((item) => item.threadId === this.thread.id); }
  private canSend(): boolean {
    return this.active && !this.running() && !this.sending && !this.composing && this.app.canNavigate &&
      !this.app.active.archived && this.thread.draft.trim().length > 0;
  }

  private follow(growth: number = 0): void {
    if (!this.active || !this.mounted || this.reading || this.scrollTimer !== -1) { return; }
    this.scrollTimer = setTimeout(() => {
      this.scrollTimer = -1;
      if (!this.active || !this.mounted || this.reading || !this.thread.messages.length) { return; }
      ReplyScroll.toEnd(this.scroller, growth, this.running() && this.appearance.effectStrength > 0);
    }, 40);
  }

  private readingScroll(offset: number, source: ScrollSource): void {
    if (offset >= 0 || !ReplyScroll.userInput(source)) { return; }
    clearTimeout(this.scrollTimer);
    this.scrollTimer = -1;
    this.reading = true;
  }

  private latest(): void {
    this.reading = false;
    this.follow();
  }

  private async send(): Promise<void> {
    if (!this.mounted || !this.canSend()) { return; }
    this.sending = true;
    this.latest();
    try {
      await this.app.sendSideChat(this.thread.id);
    } finally {
      // Content layout drives the scroll. Completion may arrive while reading an earlier answer.
      if (this.mounted) { this.sending = false; }
    }
  }

  private focusNewChat(): void {
    if (!this.firstLayout || !this.active || !this.mounted) { return; }
    this.firstLayout = false;
    if (!this.desktop || this.thread.messages.length || this.app.active.archived) { return; }
    try { this.getUIContext().getFocusController().requestFocus('side-chat-draft-' + this.thread.id); }
    catch (error) { Diagnostics.log('warn', 'focus', 'side_chat_focus_failed', undefined, error as Error); }
  }

  private editorKey(event: KeyEvent, phase: 'beforeIme' | 'afterIme'): boolean {
    if (!this.active || !this.mounted || this.app.active.archived ||
      (phase === 'afterIme' && !(this.desktop && this.enterToSend))) { return false; }
    // While typing in the side panel, never let its stop key cancel the parent.
    if (this.desktop && phase === 'beforeIme' && event.type === KeyType.Down && !event.metaKey &&
      event.getModifierKeyState?.(['Ctrl']) && event.getModifierKeyState?.(['Shift']) &&
      !event.getModifierKeyState?.(['Alt'])) {
      if (event.keyCode === KeyCode.KEYCODE_S) {
        event.stopPropagation();
        if (this.running()) { this.app.stopSideChat(this.thread.id); }
        return true;
      }
      if (event.keyCode === KeyCode.KEYCODE_J) {
        event.stopPropagation();
        this.latest();
        return true;
      }
    }
    return handleDraftEnter(event, this.editor, this.composing, () => { this.send(); }, phase);
  }

  private plainEnter(): boolean { return this.desktop && this.enterToSend && !this.running(); }

  private submit(action: EnterKeyType, event?: SubmitEvent): void {
    if (!this.plainEnter() || action !== EnterKeyType.Send || (event && event.text !== this.thread.draft)) { return; }
    event?.keepEditableState();
    this.send();
  }

  @Builder
  threadActions() {
    Row({ space: 5 }) {
      if (!this.tabbed) {
        IconButton({ chevron: 'left', label: t('返回'), compId: 'side-chat-back', diameter: 44, ghost: true, onTap: this.onBack })
      }
      SymbolGlyph($r('sys.symbol.lock')).fontSize(13).fontColor([$r('app.color.text_secondary')]).accessibilityLevel('no')
      Text(t('工作区只读')).fontFamily(this.appearance.fontFamily).fontSize(12).fontColor($r('app.color.text_secondary'))
        .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      if (this.referenced()) {
        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.checkmark')).fontSize(13).fontColor([this.appearance.accent]).accessibilityLevel('no')
          Text(t('已带回主会话')).fontFamily(this.appearance.fontFamily).fontSize(13).fontColor(this.appearance.accent).maxLines(1)
        }.id('side-chat-referenced').transition(Motion.rise(0, 3))
      } else if (this.thread.messages.some((message) => message.role === 'assistant' && message.status === 'complete')) {
        Button(t('带回主会话')).attributeModifier(Btn.textSmall).id('side-chat-bring-back')
          .enabled(!this.app.busy && !this.running() && !this.app.active.archived)
          .onClick(() => this.app.bringBackSideChat(this.thread.id))
      }
      IconButton({ icon: $r('sys.symbol.trash'), label: t('删除旁聊'), compId: 'side-chat-delete',
        diameter: this.desktop ? 32 : 44, iconSize: 17, ghost: true, disabled: !this.app.canNavigate || this.running(),
        onTap: this.onDelete })
    }.width('100%').height(this.desktop ? 42 : 52).padding({ left: this.tabbed ? Space.lg : Space.xs, right: Space.sm })
  }

  @Builder
  messages() {
    Stack({ alignContent: Alignment.Bottom }) {
      List({ scroller: this.scroller }) {
        ForEach(this.thread.messages, (message: MessageViewModel) => {
          ListItem() { SideChatMessage({ onGuideLink: this.onGuideLink, message: message }) }
            .onAreaChange((previous: Area, current: Area) => {
              if (previous.height !== current.height && this.thread.messages[this.thread.messages.length - 1]?.id === message.id) {
                this.follow(Number(previous.height) > 0 ? Number(current.height) - Number(previous.height) : 0);
              }
            })
        }, (message: MessageViewModel) => message.id)
      }.id('side-chat-messages').width('100%').height('100%').scrollBar(BarState.Auto).cachedCount(2)
        .padding({ left: Space.lg, right: Space.lg }).contentStartOffset(Space.sm)
        .edgeEffect(this.desktop ? EdgeEffect.None : EdgeEffect.Spring)
        .onWillScroll((offset: number, _state: ScrollState, source: ScrollSource) => this.readingScroll(offset, source))
        .onReachEnd(() => { this.reading = false; })
        .onAreaChange((before: Area, now: Area) => {
          if (before.width !== now.width || before.height !== now.height) { this.follow(); }
        })
      if (this.reading) {
        IconButton({ icon: $r('sys.symbol.arrow_down'), label: t('查看最新消息'), compId: 'side-chat-latest',
          diameter: this.desktop ? 32 : 44, iconSize: 17, fill: $r('app.color.surface'), tint: this.appearance.accent,
          onTap: () => this.latest() })
          .borderRadius(24).shadow({ radius: 9, color: '#21000000', offsetY: 2 })
          .margin({ bottom: Space.md }).transition(Motion.pop())
      }
    }.width('100%').layoutWeight(1)
  }

  @Builder
  composer() {
    Row({ space: Space.sm }) {
      TextArea({ text: this.thread.draft, controller: this.editor, placeholder: t('向旁聊提问…') }).id('side-chat-draft-' + this.thread.id)
        .fontFamily(this.appearance.fontFamily).fontSize(15).fontColor($r('app.color.text_primary'))
        .placeholderColor($r('app.color.text_tertiary')).backgroundColor(Color.Transparent).borderRadius(0)
        .constraintSize({ minHeight: this.desktop ? 36 : 44, maxHeight: this.desktop ? 108 : 132 })
        .padding({ left: 9, top: this.desktop ? 7 : 11, bottom: this.desktop ? 7 : 11, right: 0 }).layoutWeight(1)
        .maxLength(24000).enabled(!this.app.active.archived)
        .enterKeyType(this.plainEnter() ? EnterKeyType.Send : EnterKeyType.NEW_LINE)
        .onSubmit((action: EnterKeyType, event?: SubmitEvent) => this.submit(action, event))
        .onKeyPreIme((event: KeyEvent) => this.editorKey(event, 'beforeIme'))
        .onKeyEvent((event: KeyEvent) => this.editorKey(event, 'afterIme'))
        .onChange((text: string, preview?: PreviewText) => {
          this.composing = !!preview?.value;
          if (!this.composing && this.mounted && text !== this.thread.draft) { this.app.setDraft(text, this.thread.id); }
        })
        .onVisibleAreaChange([0], (visible: boolean) => { if (visible) { this.focusNewChat(); } })
        .onFocus(() => { this.focused = true; })
        .onBlur(() => { this.focused = false; this.composing = false; })
      if (this.running()) {
        IconButton({ icon: $r('sys.symbol.square_fill'), label: t('停止生成'), compId: 'side-chat-stop',
          diameter: this.desktop ? 36 : 44, iconSize: 14, fill: $r('app.color.text_primary'), tint: $r('app.color.page_background'),
          onTap: () => { this.app.stopSideChat(this.thread.id); } }).transition(Motion.pop())
      } else {
        IconButton({ animatedIcon: 'send', label: this.desktop ? t('发送') + (this.enterToSend ? ' · Enter' : ' · Alt+Enter') :
          t('发送'), compId: 'side-chat-send', diameter: this.desktop ? 36 : 44, iconSize: 18,
          fill: this.canSend() ? this.appearance.accent : $r('app.color.surface_variant'),
          tint: this.canSend() ? this.appearance.onAccent : $r('app.color.text_tertiary'),
          disabled: !this.canSend(), onTap: () => this.send() }).transition(Motion.pop())
      }
    }.width('100%').padding(6).alignItems(VerticalAlign.Bottom)
      .border({ radius: Radius.xl, width: 1, color: this.focused ? this.appearance.accent : $r('app.color.divider') })
      .backgroundColor($r('app.color.surface'))
      .animation(this.appearance.effectStrength > 0 ? { duration: Motion.desktop, curve: Motion.standard } : null)
  }

  build() {
    Column() {
      this.threadActions()
      if (!this.thread.messages.length) {
        Column({ space: Space.md }) {
          AnimatedIcon({ iconName: 'sideChat', iconSize: 30, tint: this.appearance.accent, playOnAppear: true })
          Text(this.app.active.displayTitle).fontFamily(this.appearance.fontFamily).fontSize(16)
            .fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary')).textAlign(TextAlign.Center)
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center).padding({ left: Space.xl, right: Space.xl })
          .accessibilityGroup(true).accessibilityDescription(t('可以在这里追问主会话，旁聊消息会单独保存。'))
      } else {
        this.messages()
      }
      Column({ space: Space.sm }) {
        if (this.app.saveError || this.app.sideChatError(this.thread.id) || this.app.error) {
          Text(this.app.saveError || this.app.sideChatError(this.thread.id) || this.app.error)
            .width('100%').fontSize(13).fontColor($r('app.color.text_secondary')).copyOption(CopyOptions.LocalDevice)
        }
        this.composer()
      }.width('100%').padding({ left: Space.md, right: Space.md, bottom: Space.md, top: Space.xs })
    }.width('100%').height('100%').backgroundColor($r('app.color.surface'))
  }
}
