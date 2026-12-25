import { showNotice } from '../common/Toast';
import { ReplyScroll } from '../common/ReplyScroll';
import { ShuffleLoader } from '../common/ShuffleLoader';
import { chevronGlyph } from '../common/Chevron';
import { FileAnnotationList } from './FileAnnotationList';
import { FileAnnotation } from '../model/FileAnnotation';
import { filePreviewIcon } from '../common/FileArtwork';
import { KeyCode } from '@kit.InputKit';
import { TextMatchLayout } from '../common/TextMatchLayout';
import { keycap } from '../common/Keycap';
import { ChatShortcut, ChatShortcutAction, NavigationShortcut, chatShortcuts, handleDraftEnter } from '../common/KeyboardShortcuts';
import { AdaptiveUi } from '../model/AdaptiveUi';
import { materialMenuContent, materialMenuHeader } from '../common/MaterialMenu';
import { Diagnostics } from '../model/Diagnostics';
import { HuaweiAccount } from '../services/HuaweiAccount';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { systemMaterialAttribute } from '../common/MaterialAttributes';
import { t } from '../model/I18n';
import { ToolApprovalMode, toolApprovalModeName } from '../model/ToolApprovalMode';
import { ProjectData } from '../model/Project';
import { AnswerSpeech } from '../services/AnswerSpeech';
import { LaunchActions } from '../services/LaunchActions';
import { isHighestReasoningEffort, reasoningEfforts } from '../model/ReasoningEffort';
import { ProviderProfile } from '../model/ProviderProfiles';
import { WorkspaceStore } from '../model/WorkspaceStore';
import { NativeWorkspaceFiles } from '../services/NativeWorkspaceFiles';
import { conversationPhoto, NativeImageWorkspace } from '../services/NativeImageWorkspace';
import { Cancellation } from '../services/Cancellation';
import { workspaceRelativePath } from '../services/WorkspaceTools';
import { MAX_IMAGE_BYTES, rasterMime } from '../services/ImageGenerationTools';
import { ComposerGlow } from '../common/ComposerGlow';
import { ModelPickerPanel } from './ModelPickerPanel';
import { ReasoningEffortPicker } from './ReasoningEffortPicker';
import { SpeechInput } from '../services/SpeechInput';
import { ComposerDictation, DictationResult, dictationOwner } from '../model/DictationDraft';
import { VoiceHoldButton } from '../common/VoiceHoldButton';
import { voiceRecordingOverlay } from '../common/VoiceRecordingOverlay';
import { VoiceAction, VoiceTargetRect, voiceActionAtPoint } from '../model/VoiceGesture';
import { pasteboard } from '@kit.BasicServicesKit';
import { MAX_THREAD_REFERENCES, ThreadReference, referenceQuery } from '../model/ThreadReferences';
import { canReference, matchingReferences } from '../model/ThreadSuggestions';
import { ThreadReferenceCard } from './ThreadReferenceCard';
import { curves, FrameCallback, LengthMetrics, SymbolGlyphModifier } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { Attachment, MAX_MESSAGE_ATTACHMENTS } from '../model/Productivity';
import { BrowserAnnotationCard } from './BrowserAnnotationCard';
import { Attachments } from '../services/Attachments';
import { AttachmentDrop, ATTACHMENT_DROP_TYPES, TEXT_DROP_TYPES, importDroppedAttachments } from '../services/AttachmentDrop';
import { image } from '@kit.ImageKit';
import { DrawingBoardOptions, DrawingDraft } from '../model/DrawingDraft';
import { deviceInfo } from '@kit.BasicServicesKit';
import { SkillData } from '../model/Skills';
import { SkillQuery, matchingSkills, skillDisplayName, skillDescription, skillQuery } from '../model/SkillCompletion';
import { skillIcon, skillArtwork } from './SkillIcon';
import { skillResultText } from './SkillResultText';
import { selectAttachments } from '../services/NativeActions';
import { captureAttachment } from '../services/CameraCapture';
import { ToolApproval } from '../services/ToolApproval';
import { BrowserSession } from '../services/BrowserSession';
import { ComposerLinuxCard } from './LinuxToolRow';
import lazy { LinuxApprovalCard } from './LinuxApprovalCard';
import { BrowserStatusCard } from './BrowserPanel';
import { InputFormCard } from './InputFormCard';
import { SubagentPanel } from './SubagentPanel';
import { ChatPlanPanel } from './ChatPlanPanel';
import { MemoryDraftPanel, MessageMemories } from './MemoryDraftPanel';
import { ConversationNavigator, MessageLocationBar } from './ConversationNavigator';
import { ChatViewModel, MessageViewModel, ThreadViewModel, ToolExecutionViewModel } from '../viewmodel/ChatViewModel';
import { UiValues } from '../model/InteractiveUi';
import { BubbleAnchor, TurnEditor } from './TurnEditor';
import { MemoryAction, MessageBubble } from './MessageBubble';
import { ImageViewer } from './ImageViewer';
import { InputQueuePanel } from './InputQueuePanel';
import { ContextDetails } from './ContextDetails';
import { Btn, Font, Motion, Radius, Space, fileSize, gradientColor, shortTime } from '../common/Theme';
import { ChatHorizon } from './ChatHorizon';
import { providerGlyph } from '../common/ProviderBrand';
import { noticeBanner, iconBadge, IconButton } from '../common/Widgets';
import { WindowViewport } from '../viewmodel/WindowViewport';
import { MessageData } from '../model/Conversation';
import { MessageListSource } from '../viewmodel/MessageListSource';
import { SendFrame, SendOrigin } from '../common/SendBubbleMotion';

// An empty state occupies one list row, so ArkUI needs only one reactive match calculation.
function suggestionRows<T>(matches: T[]): (T | undefined)[] {
  return matches.length ? matches : [undefined];
}

// onFrame precedes dirty-property updates; focus and list positioning need the completed layout.
class ChatLayoutFrame extends FrameCallback {
  private action: () => void;
  constructor(action: () => void) { super(); this.action = action; }
  onIdle(): void { this.action(); }
}

interface PendingComposerAction { owner: number; threadId: string; run: () => void; }
interface HistoryPageAnchor { threadId: string; messageId: string; y: number; }
interface ScrollSample { threadId: string; lifecycle: number; reachedEnd: boolean; resized: boolean; }
interface VersionEntrance { messages: MessageData[]; ids: Set<string>; }

const PHONE_COMPOSER_ACTION_SIZE: number = 44;
const PHONE_COMPOSER_EDITOR_MIN_HEIGHT: number = 52;
const COMPACT_COMPOSER_EDITOR_INSET: number = 6;
const COMPOSER_FOOTER_CONTROL_HEIGHT: number = 36;
const ATTACHMENT_FOLDER_WIDTH: number = 104;
const ATTACHMENT_FOLDER_HEIGHT: number = 66;
const ATTACHMENT_FLAP_SPRING: ICurve = curves.interpolatingSpring(0, 1, 420, 33);
const MODEL_MENU_EXPAND_SPRING: ICurve = curves.springMotion(0.30, 0.84);
const MODEL_MENU_COLLAPSE_SPRING: ICurve = curves.springMotion(0.24, 0.90);

// Measuring and placing the composer during keyboard resize requires ArkUI layout callbacks.
@Component
// eslint-disable-next-line @performance/avoid-overusing-custom-component-check
struct ChatViewportLayout {
  @Prop centeredHeight: number = 0;
  @Prop dockedHeight: number = 0;
  @BuilderParam content: () => void;

  onMeasureSize(_geometry: GeometryInfo, children: Measurable[], constraint: ConstraintSizeOptions): SizeResult {
    const width = Number(constraint.maxWidth);
    const height = Number(constraint.maxHeight);
    // Keep the old layout during a native resize until its state catches up.
    // The docked layout can shrink on entry but must wait before growing on dismissal.
    const contentHeight = this.centeredHeight || Math.min(height, this.dockedHeight || height);
    children[0].measure({ minWidth: width, maxWidth: width, minHeight: contentHeight, maxHeight: contentHeight });
    return { width: width, height: height };
  }

  onPlaceChildren(_geometry: GeometryInfo, children: Layoutable[]): void {
    children[0].layout({ x: 0, y: 0 });
  }

  build() {
    this.content()
  }
}

@Component
export struct ChatPanel {
  onGuideLink?: (id: string) => void;
  @ObjectLink account: HuaweiAccount;
  onAccount: () => void = () => {};
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink @Watch('syncMessages') app: ChatViewModel;
  @ObjectLink @Watch('syncMessages') thread: ThreadViewModel;
  @State private editingMessage?: MessageViewModel = undefined;
  @State private submittingEdit: boolean = false;
  @State private editError: string = '';
  @State private editTargetId: string = '';
  @State private editBubbleLifted: boolean = false;
  @State private editClosing: boolean = false;
  @State private editReturnAnchor?: BubbleAnchor = undefined;
  private editAnchor?: BubbleAnchor;
  private messageSource: MessageListSource = new MessageListSource();
  private messageSyncRevision: number = 0;
  private positionedThreadId: string = '';
  private greetedThreadId: string = '';
  @State private workspaceScale: number = 1;
  private transcriptAttached: boolean = false;
  private earlierAnchor?: HistoryPageAnchor;
  private loadingEarlierHistory: boolean = false;
  private versionEntrance?: VersionEntrance;

  private historyEnd(): number { return Math.min(this.app.historyWindowEnd || this.thread.records.length, this.thread.records.length); }
  private hasEarlierMessages(): boolean {
    return this.app.visibleMessageCount < this.historyEnd() || (this.thread.historySize ?? 0) > this.thread.records.length;
  }
  private hasNewerMessages(): boolean { return this.historyEnd() < this.thread.records.length; }
  private updateMessageSource(replaceSuffix: boolean = false): void {
    const thread = this.thread;
    this.messageSource.update(thread.id, thread.records, this.app.visibleMessageCount, replaceSuffix, this.historyEnd(),
      (index, record) => thread.messageAt(index, record));
  }

  private loadEarlierMessages(): void {
    if (!this.hasEarlierMessages() || this.loadingEarlierHistory) { return; }
    const first = this.messageSource.getData(0);
    if (first) {
      const rect = this.measuredRow(1); // The earlier-history button occupies index zero.
      this.earlierAnchor = { threadId: this.thread.id, messageId: first.id,
        y: rect && rect.height > 0 ? rect.y : this.topInset + Space.sm };
    }
    this.followOutput = false;
    clearTimeout(this.scrollTimer); this.scrollTimer = -1;
    const end = this.historyEnd();
    const visible = this.app.visibleMessageCount;
    if (end < visible + 60 && (this.thread.historySize ?? 0) > this.thread.records.length) {
      const id = this.thread.id;
      this.loadingEarlierHistory = true;
      this.app.visibleMessageCount = visible + 60;
      this.app.loadEarlierHistory(id).then(() => {
        if (this.thread.id === id) { this.app.visibleMessageCount = Math.min(this.historyEnd(), visible + 60); }
      }).catch((error: Error) => {
        if (this.thread.id === id) { this.app.visibleMessageCount = visible; this.earlierAnchor = undefined; }
        this.app.error = error.message;
      }).finally(() => { this.loadingEarlierHistory = false; });
      return;
    }
    this.app.visibleMessageCount = Math.min(end, visible + 60);
  }

  private loadNewerMessages(): void {
    const end = this.historyEnd();
    const next = Math.min(this.thread.records.length, end + 60);
    const start = Math.max(0, end - this.app.visibleMessageCount);
    this.app.visibleMessageCount = next - start;
    this.app.historyWindowEnd = next === this.thread.records.length ? 0 : next;
    this.syncMessages();
  }

  private syncMessages(): void {
    const revision = ++this.messageSyncRevision;
    this.afterRender(() => {
      if (revision !== this.messageSyncRevision || this.thread.id !== this.app.active.id) { return; }
      const attached = this.transcriptAttached && !!this.positionedThreadId && this.messageSource.totalCount() > 0;
      let editedSuffix = false;
      if (this.editingMessage && this.editTargetId !== this.editingMessage.id) {
        const previous = this.messageSource.indexOf(this.editingMessage.id);
        const replacement = this.thread.records.findIndex((message) => message.id === this.editTargetId);
        if (previous >= 0 && replacement >= 0) {
          const hidden = replacement - previous;
          this.app.historyWindowEnd = 0;
          this.app.visibleMessageCount = hidden > 0 ? this.thread.records.length - hidden :
            Math.max(this.app.visibleMessageCount, this.thread.records.length);
          editedSuffix = true;
        }
      }
      const entrance = this.versionEntrance;
      this.updateMessageSource(editedSuffix || entrance?.messages === this.thread.records);
      if (entrance) {
        this.getUIContext().postFrameCallback(new ChatLayoutFrame(() => {
          if (entrance === this.versionEntrance) { this.versionEntrance = undefined; }
        }));
      }
      const visibleCount = this.messageSource.totalCount();
      const anchor = this.earlierAnchor;
      if (anchor) {
        this.earlierAnchor = undefined;
        if (anchor.threadId === this.thread.id) {
          const index = this.messageSource.indexOf(anchor.messageId);
          if (index >= 0) {
            const destination = index + (this.hasEarlierMessages() ? 1 : 0);
            const lifetime = this.lifecycle;
            const messages = this.thread.records;
            const searchRequest = this.messageSearchRequest;
            // Anchor to the previous message, even when the button itself stayed visible.
            this.getUIContext().postFrameCallback(new ChatLayoutFrame(() => {
              if (!this.composerMounted || this.lifecycle !== lifetime || this.thread.id !== anchor.threadId ||
                this.thread.records !== messages || this.messageSource.totalCount() !== visibleCount || this.messageSearchRequest !== searchRequest) { return; }
              const rect = this.scroller.getItemRect(destination);
              if (rect.height <= 0 || Math.abs(rect.y - anchor.y) > 1) {
                this.scroller.scrollToIndex(destination, false, ScrollAlign.START,
                  { extraOffset: LengthMetrics.vp(this.topInset + Space.sm - anchor.y) });
              }
            }));
          }
        }
      }
      if (this.showBrowserAnnotations && (this.positionedThreadId !== this.thread.id ||
        !this.thread.attachments.some((item) => !!item.browserAnnotation))) {
        this.showBrowserAnnotations = false;
      }
      if (this.positionedThreadId === this.thread.id) { return; }
      if (this.positionedThreadId && this.foreground && !this.app.searchMessageId) {
        Motion.swap(this.getUIContext(), this.appearance.effectStrength, this.desktop, (value: number) => {
          this.transcriptShift = value;
        });
      }
      this.positionedThreadId = this.thread.id;
      this.inspectingOutput = false;
      this.followOutput = !this.app.searchMessageId;
      if (visibleCount === 0 || this.app.searchMessageId) { return; }
      if (attached) {
        // Replace the previous transcript's scroll offset before laying out the new data.
        if (Diagnostics.recording) { Diagnostics.event('scroll.open', { rows: visibleCount }); }
        this.scrollToLatest(false);
        return;
      }
      const threadId = this.thread.id;
      const lifecycle = this.lifecycle;
      // LazyForEach has not mounted the tail yet, so its area callback cannot initiate this jump.
      this.getUIContext().postFrameCallback(new ChatLayoutFrame(() => {
        if (!this.composerMounted || this.lifecycle !== lifecycle || this.thread.id !== threadId ||
          !this.followOutput || this.app.searchMessageId) { return; }
        if (Diagnostics.recording) { Diagnostics.event('scroll.open', { rows: this.messageSource.totalCount() }); }
        this.scrollToLatest(false);
      }));
    });
  }
  @Prop topInset: number = 0;
  @Prop workbench: boolean = false;
  @Prop desktop: boolean = false;
  @Prop commandSearch: boolean = false;
  @Prop enterToSend: boolean = false;
  onEnterToSend: (enabled: boolean) => void = () => {};
  @State private completionIndex: number = 0;
  @State private completionDismissed: string = '';
  private skillScroller: Scroller = new Scroller();
  private referenceScroller: Scroller = new Scroller();
  @Prop shortcutsEnabled: boolean = false;
  @Prop shortcutsCovered: boolean = false;
  @Prop @Watch('messageSearchChanged') messageSearchRequest: number = 0;
  @Prop @Watch('openNavigator') navigatorRequest: number = 0;
  @State private showNavigator: boolean = false;
  private focusNavigatorSearch: boolean = false;
  @Prop linuxFocus: boolean = false;
  onLinuxTask?: (execution: ToolExecutionViewModel) => void;
  onLinuxWeb?: (taskId: number) => void;
  onLinuxCode?: (language: string, source: string) => void;
  onNavigationShortcut: (action: NavigationShortcut) => void = () => {};
  @Prop @Watch('focusDraftRequested') focusDraftRequest: number = 0;
  @Prop @Watch('openModelList') modelPickerRequest: number = 0;
  @State private panelHeight: number = 0;
  @State private panelWidth: number = 0;
  @State private panelTop: number = 0;
  @State private composerWindowTop: number = 0;
  @State private keyboardClosing: boolean = false;
  @State private composerKeyboardActive: boolean = false;
  private keyboardRestingHeight: number = 0;

  private keyboardVisibleInLayout(): boolean {
    return this.viewport.keyboardHeight > 0 || this.keyboardClosing;
  }

  private composerActiveInLayout(): boolean {
    return this.composerFocused || (this.composerKeyboardActive && this.keyboardVisibleInLayout());
  }

  private keyboardVisibilityChanged(shown: boolean): void {
    if (shown) {
      this.composerKeyboardActive = this.composerFocused;
      this.keyboardClosing = false;
    } else {
      // The IME can report zero height before ArkUI returns the space to the chat.
      this.keyboardClosing = this.composerKeyboardActive && this.panelHeight < this.keyboardRestingHeight;
    }
  }

  private updatePanelArea(area: Area): void {
    const height = Number(area.height);
    const width = Number(area.width);
    if (this.keyboardClosing && (height > this.panelHeight || width !== this.panelWidth)) {
      this.keyboardClosing = false;
    }
    this.panelHeight = height;
    this.panelWidth = width;
    this.panelTop = Number(area.globalPosition.y);
    if (!this.keyboardVisibleInLayout() && !this.composerFocused) { this.keyboardRestingHeight = height; }
  }

  @Prop devicesOnline: boolean = false;
  @Prop remoteSession: boolean = false;
  onDeviceGroup: (text: string) => void = () => {};
  private canRouteText(): boolean {
    return this.thread.attachments.length === 0 && this.thread.references.length === 0 && this.thread.annotations.length === 0;
  }
  onToolScope: () => void = () => {};
  @Prop @Watch('speechAvailabilityChanged') speechEnabled: boolean = true;
  @StorageProp('tinybot.foreground') @Watch('focusForegroundChanged') private foreground: boolean = true;
  private focusOwner: number = 0;
  @Prop @Watch('speechThreadChanged') activeThreadId: string = '';
  @Prop @Watch('receiveVoiceShortcut') voiceRequest: string = '';
  private consumedVoiceRequest: string = '';
  onVoiceShortcutConsumed: () => void = () => {};
  onSettings: () => void = () => {};
  onSkillMarket?: (query: SkillQuery) => void;
  onHistoryDragStart: (event: GestureEvent) => void = () => {};
  onHistoryDragUpdate: (event: GestureEvent) => void = () => {};
  onHistoryDragEnd: (event: GestureEvent) => void = () => {};
  onHistoryDragCancel: () => void = () => {};
  onFiles: () => void = () => {};
  onOpenFile: (path: string, annotation?: FileAnnotation) => void = () => {};
  onOpenImage: (path: string) => void = () => {};
  @Prop previewInspectable: boolean = false;
  @Prop inspectedPreviewId: string = '';
  onInspectPreview: (messageId: string, previewId: string) => void = () => {};
  @ObjectLink approval: ToolApproval;
  @ObjectLink browser: BrowserSession;
  onBrowser: () => void = () => {};
  @State private importing: boolean = false;
  @State private dropHover: boolean = false;
  private attachmentDrop: AttachmentDrop = new AttachmentDrop();
  private dropGeneration: number = 0;
  @State private showPlus: boolean = false;
  @State private showAttachments: boolean = false;
  @State private showBrowserAnnotations: boolean = false;
  @State private browserAnnotationHeight: number = 0;
  @State private attachmentFolderLeft: number = 0;
  @State private attachmentFolderTop: number = 0;
  private pendingPlusAction?: PendingComposerAction;
  @State private plusButtonTop: number = 0;
  // Tablets open the add actions as a menu above the plus; phones keep the sheet.
  @State private showPlusMenu: boolean = false;
  @State private showModelMenu: boolean = false;
  @State private showModelList: boolean = false;
  @State private modelButtonTop: number = 0;
  @State private modelButtonCenterX: number = 0;
  @State private showDrawing: boolean = false;
  @State private drawingDraft: DrawingDraft = new DrawingDraft();
  private drawingThreadId: string = '';
  private drawingOpening: boolean = false;
  private drawingBuilder?: WrappedBuilder<[DrawingBoardOptions]>;
  @State private speech: SpeechInput = new SpeechInput();
  @State private voiceMode: boolean = false;
  @State private speechHolding: boolean = false;
  @State private speechTarget: VoiceAction = 'send';
  private composerController: TextAreaController = new TextAreaController();
  private composerHasPreview: boolean = false;
  private keyboardFocusRequest: number = 0;
  @State private reading: AnswerSpeech = new AnswerSpeech();
  @State private unwrittenSpeech: string = '';
  private dictation?: ComposerDictation;
  @State private showApprovalDetails: boolean = false;
  @State private previewing: boolean = false;
  @State private previewPath: string = '';
  private inspectingOutput: boolean = false;
  // Scroll intent is consumed by layout callbacks. Only atBottom drives rendered controls.
  private followOutput: boolean = true;
  @State private atBottom: boolean = true;
  @State private transcriptShift: number = 0;
  @State private showContext: boolean = false;
  @State private showQueue: boolean = false;
  private afterQueue?: () => void;
  @State private showSummary: boolean = false;
  @State private showMemoryDraft: boolean = false;
  @State private memoryAction: MemoryAction = 'extract';
  @State private compactMemory: boolean = false;
  @State private memoryDetailTitle: string = '';
  private dismissMemoryDetail?: () => void;
  private memorySelection: string = '';
  @State private memoryMessageId: string = '';
  @State private memoryThreadId: string = '';
  @State private composerFocused: boolean = false;
  @State private composerSelectionStart: number = -1;
  @State private composerSelectionEnd: number = -1;
  private composerMounted: boolean = false;
  private lifecycle: number = 0;
  private composerEditRevision: number = 0;
  private composerSelectionRevision: number = 0;
  @State private sendingMessageId: string = '';
  @State private sendOrigin: SendOrigin | undefined = undefined;
  @State private viewport: WindowViewport = new WindowViewport();
  @State private showToolApprovalMode: boolean = false;

  private scroller: Scroller = new Scroller();
  private scrollTimer: number = -1;
  private scrollStopTimer: number = -1;
  // Messages already on screen when a thread opens render in place; only later ones animate in.
  private baselineThread: string = '';
  private baseline: Set<string> = new Set<string>();
  private isLive(id: string): boolean {
    if (this.baselineThread !== this.thread.id) {
      this.baselineThread = this.thread.id;
      this.baseline = new Set<string>(this.thread.records.map((item) => item.id));
    }
    return !this.baseline.has(id);
  }
  // The user's turn lifts in first; the answer follows a beat later.
  private messageEnter(message: MessageViewModel): TransitionEffect {
    if (message.id === this.editTargetId) { return TransitionEffect.IDENTITY; }
    if (this.versionEntrance?.messages === this.thread.records && this.versionEntrance.ids.has(message.id)) {
      return this.appearance.effectStrength > 0 ? TransitionEffect.asymmetric(
        TransitionEffect.opacity(0.65).animation({ duration: Motion.fast, curve: Motion.enter }),
        TransitionEffect.IDENTITY) : TransitionEffect.IDENTITY;
    }
    if (message.id === this.sendingMessageId) { return TransitionEffect.IDENTITY; }
    if (!this.isLive(message.id)) { return TransitionEffect.IDENTITY; }
    if (this.desktop) { return Motion.rise(0, 5); }
    return message.role === 'user' ? Motion.rise(0, 16) : Motion.rise(1, 10);
  }
  private pendingHit: string = '';

  // A recycled row can keep its old frame node while the next result is being
  // measured. Each jump needs its own anchor, including a new query in the same row.
  private hitAnchor(): string {
    return 'conversation-hit-' + this.getUniqueId() + '-' + this.messageSearchRequest;
  }

  private measuredRow(row: number): RectResult | undefined {
    try { return this.scroller.getItemRect(row); }
    catch (error) {
      Diagnostics.log('warn', 'navigation', 'message_row_measure_failed', { threadId: this.thread.id }, error as Error);
      return undefined;
    }
  }

  private locate(): void {
    const index = this.messageSource.indexOf(this.app.searchMessageId);
    if (index < 0) { return; }
    this.followOutput = false;
    this.pendingHit = !this.app.memorySearch && this.app.searchQuery ? this.app.searchMessageId : '';
    const row = index + (this.hasEarlierMessages() ? 1 : 0);
    if (this.pendingHit) {
      const rect = this.measuredRow(row);
      if (!rect) { return; }
      // Centering a multi-screen answer first would flash an unrelated paragraph.
      if (rect.height > 0 && this.positionHit(rect.height)) { return; }
    }
    this.scroller.scrollToIndex(row, false, ScrollAlign.CENTER);
    if (this.pendingHit) { this.alignHit(this.pendingHit); }
  }

  // Long answers mount in batches. Once the matched paragraph is measured, bring it
  // into the unobstructed viewport without taking over a scroll the reader has begun.
  private alignHit(id: string, reflow: boolean = false): void {
    const context = this.getUIContext();
    const request = this.messageSearchRequest;
    context.postFrameCallback(new ChatLayoutFrame(() => {
      if (!this.composerMounted || this.pendingHit !== id || this.app.searchMessageId !== id ||
        request !== this.messageSearchRequest || this.thread.id !== this.app.active.id) { return; }
      // Collapsing a long code block can move its entire row out of the mounted list.
      if (!this.positionHit() && reflow) { this.locate(); }
    }));
  }

  private codeLayoutChanged(id: string, selected: boolean, collapsedTop?: number): void {
    // Move the header into view in the same frame that removes the extra lines.
    // Waiting until the shorter row is laid out can expose the following message.
    if (collapsedTop !== undefined) {
      const list = this.getUIContext().getFrameNodeById('message-list');
      const index = this.messageSource.indexOf(id);
      if (list && index >= 0) {
        const top = collapsedTop - list.getPositionToWindow().y;
        if (top < this.topInset + Space.md) {
          const row = index + (this.hasEarlierMessages() ? 1 : 0);
          const rect = this.measuredRow(row);
          if (!rect) { return; }
          // Only the content below the header shrinks. Its offset within the row is stable.
          this.scroller.scrollToIndex(row, false, ScrollAlign.START,
            { extraOffset: LengthMetrics.vp(top - rect.y + Space.sm - Space.md) });
        }
      }
    }
    if (!selected || id !== this.app.searchMessageId || this.app.memorySearch || !this.app.searchQuery) { return; }
    this.pendingHit = id;
    this.alignHit(id, true);
  }

  private positionHit(mountedRowHeight: number = 0): boolean {
    const context = this.getUIContext();
    const list = context.getFrameNodeById('message-list');
    if (!list) { return false; }
    // FrameNode positions use vp, measured sizes use px.
    const top = this.topInset + Space.md;
    const bottom = context.px2vp(list.getMeasuredSize().height) - Space.md;
    if (bottom <= top || (mountedRowHeight > 0 && mountedRowHeight <= bottom - top)) { return false; }
    const target = context.getFrameNodeById(this.hitAnchor()) ||
      context.getFrameNodeById('turn-message-bubble-' + this.pendingHit);
    if (!target || !target.getMeasuredSize().height) { return false; }
    let y = target.getPositionToWindow().y - list.getPositionToWindow().y;
    let height = context.px2vp(target.getMeasuredSize().height);
    const viewport = context.getFrameNodeById(this.hitAnchor() + '-viewport');
    const pixel = context.px2vp(1);
    if (height > bottom - top || viewport) {
      const match = target.getCustomProperty('conversation-text') as TextMatchLayout | undefined;
      const box = match?.firstLine()?.rect;
      if (match && box && height > bottom - top) {
        y += match.inset + context.px2vp(box.top);
        height = context.px2vp(box.bottom - box.top);
      }
      if (viewport) {
        const scroll = viewport.getCustomProperty('conversation-scroll') as Scroller;
        const available = context.px2vp(viewport.getMeasuredSize().width);
        // Code uses the glyph range inside the scroll view. A table cell has its own frame.
        const x = box ? context.px2vp(box.left) + Space.md - scroll.currentOffset().xOffset :
          target.getPositionToWindow().x - viewport.getPositionToWindow().x;
        const width = context.px2vp(box ? box.right - box.left : target.getMeasuredSize().width);
        if (x < -pixel || x + width > available + pixel) { scroll.scrollBy(x - Math.max(0, (available - width) / 2), 0); }
      }
    }
    this.pendingHit = '';
    if (y < top - pixel || y + height > bottom + pixel) {
      const desired = top + Math.max(0, (bottom - top - height) / 2);
      this.scroller.scrollBy(0, y - desired);
    }
    return true;
  }

  private openNavigator(): void {
    this.presentNavigator(false);
  }

  private presentNavigator(focusSearch: boolean): void {
    if (this.remoteSession || !this.app.ready || !this.thread.records.length || this.showNavigator) { return; }
    this.getUIContext().getFocusController().clearFocus();
    this.focusNavigatorSearch = focusSearch;
    this.showNavigator = true;
  }

  @Builder
  navigatorSheet() {
    ConversationNavigator({ app: this.app, saved: this.app.sourceMemories(this.thread.id),
      focusMessages: this.focusNavigatorSearch, desktop: this.desktop,
      bottomInset: this.viewport.keyboardHeight > 0 ? Space.sm : AdaptiveUi.bottomControlPadding(this.viewport.bottom, Space.md, true),
      onClose: () => { this.showNavigator = false; },
      onPick: (id: string, query: string, memoryId: string) => {
        this.getUIContext().getFocusController().clearFocus();
        this.showNavigator = false;
        this.app.revealMessage(id, query, memoryId);
      }
    })
  }

  private messageSearchChanged(): void {
    if (!this.app.searchMessageId) { return; }
    this.syncMessages();
    const request = this.messageSearchRequest;
    const threadId = this.app.active.id;
    this.getUIContext().postFrameCallback(new ChatLayoutFrame(() => {
      if (this.composerMounted && request === this.messageSearchRequest && this.app.active.id === threadId) { this.locate(); }
    }));
  }

  aboutToAppear(): void {
    this.lifecycle++;
    this.composerMounted = true;
    // The initial index must refer to rows already present in the data source.
    if (this.thread.id === this.app.active.id) {
      this.updateMessageSource();
    }
    this.syncMessages();
    this.messageSearchChanged();
    this.viewport.onKeyboard = (shown: boolean): void => {
      this.keyboardVisibilityChanged(shown);
      this.afterRender(() => {
        if (shown && this.composerFocused) { this.follow(); }
      });
    };
    this.viewport.observe(this.getUIContext());
    // Partial results stay in the overlay until a release or an interruption.
    this.speech.onResult = (): void => {
      if (!this.dictation || this.dictation.threadId !== this.speechOwner()) { this.endSpeech(); }
    };
    this.speech.onComplete = (): void => { if (!this.speechHolding) { this.completeSpeech(); } };
    this.speech.onError = (): void => this.completeSpeech(true);
    this.speech.onBackground = (): void => this.endSpeech();
    this.receiveVoiceShortcut();
  }

  aboutToDisappear(): void {
    this.lifecycle++;
    this.composerMounted = false;
    this.transcriptAttached = false;
    this.composerEditRevision++; this.composerSelectionRevision++;
    this.focusOwner++;
    if (this.editingMessage) { this.finishTurnEditor(false); }
    this.cancelPlusAction();
    this.cancelAttachmentDrop();
    this.setScrollActivity(false);
    this.viewport.dispose();
    this.endSpeech();
    this.reading.stop();
    clearTimeout(this.scrollTimer); this.scrollTimer = -1;
    this.scrollSample = undefined;
  }

  private setScrollActivity(scrolling: boolean): void {
    clearTimeout(this.scrollStopTimer); this.scrollStopTimer = -1;
    if (AppStorage.get<boolean>('tinybot.chat.scrolling') === scrolling) { return; }
    AppStorage.setOrCreate('tinybot.chat.scrolling', scrolling);
    if (Diagnostics.recording) { Diagnostics.event('scroll.activity', { enabled: scrolling ? 1 : 0 }); }
  }

  private stopScrollActivity(): void {
    clearTimeout(this.scrollStopTimer);
    // A brief pause between successive gestures must not cold-start a preview.
    this.scrollStopTimer = setTimeout(() => { this.setScrollActivity(false); }, 200);
  }

  private voiceOverlayVisible(): boolean { return this.speechHolding || this.speechActive(); }

  private speechActive(): boolean {
    return this.speech.phase === 'preparing' || this.speech.phase === 'listening' || this.speech.phase === 'finishing';
  }
  private speechAvailabilityChanged(): void {
    if (!this.speechEnabled) { this.focusOwner++; }
    this.afterRender(() => {
      if (!this.speechEnabled) { this.cancelPlusAction(); this.endSpeech(); this.reading.stop(); }
      else { this.receiveVoiceShortcut(); }
    });
  }
  private focusForegroundChanged(): void {
    if (!this.foreground) {
      this.focusOwner++; this.keyboardFocusRequest++;
      this.afterRender(() => { if (!this.foreground) { this.cancelPlusAction(); } });
    }
  }
  private speechThreadChanged(): void {
    this.composerEditRevision++; this.composerSelectionRevision++;
    this.focusOwner++;
    this.composerHasPreview = false;
    const threadId = this.activeThreadId;
    this.afterRender(() => {
      if (this.activeThreadId !== threadId) { return; }
      this.completionDismissed = '';
      this.completionIndex = 0;
      this.cancelPlusAction(); this.cancelAttachmentDrop();
      if (this.editingMessage) { this.finishTurnEditor(false); }
      if (this.showAttachments) { this.showAttachments = false; }
      if (this.composerSelectionStart !== -1) { this.composerSelectionStart = -1; }
      if (this.composerSelectionEnd !== -1) { this.composerSelectionEnd = -1; }
      if (this.showModelMenu) { this.showModelMenu = false; }
      if (this.sendingMessageId) { this.sendingMessageId = ''; }
      if (this.sendOrigin) { this.sendOrigin = undefined; }
      if (this.dictation?.threadId !== this.activeThreadId) { this.endSpeech(); }
      this.reading.stop(); this.receiveVoiceShortcut();
    });
  }
  private receiveVoiceShortcut(): void {
    this.afterRender(() => {
    if (!this.voiceRequest || this.voiceRequest === this.consumedVoiceRequest ||
      this.voiceRequest !== this.activeThreadId || this.voiceRequest !== this.thread.id || !this.speechEnabled) { return; }
    this.consumedVoiceRequest = this.voiceRequest;
    this.onVoiceShortcutConsumed();
    if (LaunchActions.isForeground()) { this.enterVoiceMode(); }
    });
  }
  private afterRender(action: () => void): void {
    const lifecycle = this.lifecycle;
    Promise.resolve().then(() => { if (this.composerMounted && lifecycle === this.lifecycle) { action(); } });
  }
  private readAnswer(id: string): void {
    if (this.reading.messageId === id) { this.reading.stop(); return; }
    const message = this.thread.records.find((item) => item.id === id);
    if (!message || message.role !== 'assistant' || message.status === 'generating' || !this.speechEnabled) { return; }
    this.endSpeech();
    this.reading.start(this.getUIContext().getHostContext() as common.UIAbilityContext, id, message.content);
  }
  private enterVoiceMode(): void {
    this.keyboardFocusRequest++;
    this.getUIContext().getFocusController().clearFocus();
    this.composerFocused = false; this.voiceMode = true;
  }
  private showSpeechKeyboard(): void {
    this.voiceMode = false;
    this.queueComposerFocus();
  }
  private composerActionCurrent(owner: number, threadId: string): boolean {
    return owner === this.focusOwner && this.speechEnabled && this.foreground &&
      this.thread.id === threadId && this.app.active.id === threadId;
  }
  private queueComposerFocus(caret?: number, expectedDraft?: string): void {
    const owner = this.focusOwner;
    const threadId = this.thread.id;
    const request = ++this.keyboardFocusRequest;
    this.getUIContext().postFrameCallback(new ChatLayoutFrame(() => {
      if (request !== this.keyboardFocusRequest || !this.composerActionCurrent(owner, threadId) ||
        this.showPlus || this.showPlusMenu || this.showDrawing || this.previewing || this.editingMessage ||
        this.showAttachments || this.showContext || this.showQueue || this.showSummary || this.showMemoryDraft || this.showNavigator ||
        this.showModelMenu || this.showToolApprovalMode || (expectedDraft !== undefined && this.app.draft !== expectedDraft) ||
        this.thread.archived || this.voiceMode || this.speechActive()) { return; }
      if (expectedDraft === undefined && Diagnostics.acceptsLog('debug')) {
        Diagnostics.log('debug', 'voice', 'focus_requested', { request: request });
      }
      this.getUIContext().getFocusController().requestFocus('composer');
      this.composerController.caretPosition(caret ?? this.app.draft.length);
    }));
  }

  private focusDraftRequested(): void {
    const next = this.app.pendingSkillFocus;
    if (!next) {
      if (!this.thread.archived) { this.showSpeechKeyboard(); }
      return;
    }
    this.app.pendingSkillFocus = undefined;
    if (this.thread.archived || this.app.draft !== next.text) { return; }
    this.voiceMode = false;
    this.composerSelectionStart = next.caret; this.composerSelectionEnd = next.caret;
    this.queueComposerFocus(next.caret, next.text);
  }
  private speechOwner(): string {
    return dictationOwner(this.app.active.id, this.activeThreadId, this.thread.id, this.speechEnabled && !this.thread.archived);
  }
  private canRecordSpeech(): boolean {
    return this.app.ready && !!this.speechOwner() && !this.app.saveError && !this.importing &&
      !this.speech.permissionSettingsPending && (!this.app.busy || this.app.canQueueInput);
  }
  private startSpeech(): boolean {
    if (this.dictation || this.speechActive() || !this.canRecordSpeech()) { return false; }
    this.reading.stop();
    this.getUIContext().getFocusController().clearFocus();
    this.voiceMode = true; this.speechHolding = true; this.speechTarget = 'send';
    this.dictation = new ComposerDictation(this.app.active.id, this.app.draft);
    this.unwrittenSpeech = '';
    this.speech.start(this.getUIContext().getHostContext() as common.UIAbilityContext);
    return true;
  }
  private voiceTargetRect(action: VoiceAction): VoiceTargetRect | undefined {
    const context = this.getUIContext();
    const node = context.getAttachedFrameNodeById('voice-target-' + action);
    if (!node) { return undefined; }
    // The overlay is positioned outside normal layout. Read the drawn position in the touch event's window coordinates.
    const position = node.getPositionToWindowWithTransform();
    const size = node.getMeasuredSize();
    return { x: position.x, y: position.y, width: context.px2vp(size.width), height: context.px2vp(size.height) };
  }
  private moveSpeech(x: number, y: number): void {
    if (this.speechHolding) {
      this.speechTarget = voiceActionAtPoint(x, y, this.voiceTargetRect('cancel'), this.voiceTargetRect('edit'));
    }
  }
  private cancelSpeechHold(): void { if (this.speechHolding) { this.endSpeech(); } }
  private releaseSpeech(action: VoiceAction = this.speechTarget): void {
    if (!this.dictation || !this.speechHolding) { return; }
    this.speechHolding = false;
    if (Diagnostics.acceptsLog('debug')) { Diagnostics.log('debug', 'voice', 'released', { action: action, phase: this.speech.phase, chars: this.speech.text.length }); };
    if (!this.dictation.release(action, this.speech.phase === 'preparing')) {
      this.endSpeech();
      if (action === 'edit') { this.showSpeechKeyboard(); }
      return;
    }
    if (this.speech.phase === 'complete') { this.completeSpeech(); }
    else { this.speech.finish(); }
  }
  private completeSpeech(interrupted: boolean = false): void {
    const recording = this.dictation;
    if (!recording) { return; }
    this.dictation = undefined; this.speechHolding = false; this.speechTarget = 'send';
    let result: DictationResult | undefined;
    try {
      result = recording.finish(this.speechOwner(), this.app.draft, this.speech.text, interrupted);
      if (result?.draft !== undefined) { this.app.setDraft(result.draft); }
    } catch (error) {
      this.unwrittenSpeech = this.speech.text; this.speech.error = (error as Error).message; this.speech.phase = 'error';
      Diagnostics.log('error', 'voice', 'draft_failed', undefined, this.speech.error);
      return;
    }
    if (!result) { this.endSpeech(); return; }
    if (result.action === 'recover') {
      if (result.draft !== undefined) { this.voiceMode = false; this.app.flushDraft(); }
      return;
    }
    if (result.draft === undefined) {
      this.endSpeech();
      if (result.action === 'edit') { this.showSpeechKeyboard(); }
      else { showNotice(this.getUIContext(), { systemMaterial: this.appearance.surface, message: t('未识别到文字，请重试。') }); }
      return;
    }
    this.speech.cancel();
    if (result.action === 'edit') { this.showSpeechKeyboard(); this.app.flushDraft(); }
    else if (this.canSend()) { this.send(); }
    else if (this.app.generating && this.app.canQueueInput) { this.app.enqueueInput('followUp'); }
    else {
      this.voiceMode = false; this.app.flushDraft();
      this.speech.error = t('识别文字已保留为草稿，当前无法发送。');
    }
  }
  private endSpeech(): void {
    this.keyboardFocusRequest++;
    this.dictation = undefined; this.speechHolding = false; this.speechTarget = 'send';
    this.unwrittenSpeech = '';
    this.speech.cancel();
  }
  private async speechErrorAction(): Promise<void> {
    if (this.unwrittenSpeech) {
      try {
        await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.unwrittenSpeech));
        showNotice(this.getUIContext(), { systemMaterial: this.appearance.surface, message: t('已复制') });
        this.unwrittenSpeech = ''; this.speech.error = '';
      } catch (error) { this.speech.error = t('复制失败：') + (error as Error).message; }
    } else if (this.speech.permissionDenied) {
      this.enterVoiceMode();
      await this.speech.requestPermissionSetting(this.getUIContext().getHostContext() as common.UIAbilityContext);
    }
    else { this.speech.error = ''; }
  }

  private readingScroll(offset: number, source: ScrollSource): void {
    if (!offset || !ReplyScroll.userInput(source)) { return; }
    this.pendingHit = '';
    this.inspectingOutput = false;
    if (offset < 0) {
      this.followOutput = false;
      clearTimeout(this.scrollTimer); this.scrollTimer = -1;
      if (this.scrollSample) { this.scrollSample.reachedEnd = false; }
    }
  }

  private canFollowOutput(): boolean {
    return this.followOutput && !this.hasNewerMessages() && !this.app.searchMessageId && !this.editingMessage && !this.sendingMessageId;
  }

  private follow(growth: number = 0): void {
    if (!this.canFollowOutput() || this.scrollTimer !== -1) { return; }
    const owner = this.thread.id;
    this.scrollTimer = setTimeout(() => {
      this.scrollTimer = -1;
      if (!this.composerMounted || this.thread.id !== owner || !this.canFollowOutput() || !this.thread.records.length) { return; }
      if (Diagnostics.recording) { Diagnostics.event('scroll.follow'); }
      ReplyScroll.toEnd(this.scroller, growth, this.app.generating && this.appearance.effectStrength > 0);
    }, 40);
  }

  private transcriptAreaChanged(previous: Area, current: Area): void {
    // A resize can move the last row offscreen without scrolling or resizing the row itself.
    if (previous.width === current.width && previous.height === current.height) { return; }
    if (Number(previous.height) <= 0 || Number(current.height) <= 0 || Number(current.width) <= 0) { return; }
    this.updateScrollState(false, true);
  }

  private messageAreaChanged(id: string, previous: Area, current: Area): void {
    if (this.pendingHit === id && previous.height !== current.height) { this.alignHit(id); }
    if (Diagnostics.recording) {
      Diagnostics.measure('layout.messageCallback', 1, 'count');
      if (previous.height !== current.height || previous.width !== current.width) {
        Diagnostics.event('layout.message', { previousHeightVp: Number(previous.height), heightVp: Number(current.height), following: this.followOutput ? 1 : 0 });
      }
    }
    if (previous.height !== current.height && id === this.thread.records[this.thread.records.length - 1]?.id) {
      if (!this.followOutput && this.atBottom) { this.updateScrollState(); }
      this.follow(Number(previous.height) > 0 ? Number(current.height) - Number(previous.height) : 0);
    }
  }

  private scrollToLatest(smooth: boolean = true): void {
    this.pendingHit = '';
    this.app.clearMessageLocation();
    if (this.hasNewerMessages()) {
      this.app.historyWindowEnd = 0;
      this.app.visibleMessageCount = 60;
      const threadId = this.thread.id;
      this.updateMessageSource();
      this.getUIContext().postFrameCallback(new ChatLayoutFrame(() => {
        if (this.composerMounted && this.thread.id === threadId && !this.app.searchMessageId) { this.scrollToLatest(false); }
      }));
      return;
    }
    const lastIndex = this.lastMessageListIndex();
    if (lastIndex < 0) { return; }
    if (this.appearance.effectStrength === 0) { smooth = false; }
    if (smooth) {
      const tail = this.measuredRow(lastIndex);
      // ArkUI measures every row crossed by an animated scrollToIndex.
      smooth = !!tail && tail.height > 0 && tail.y + tail.height <= this.panelHeight * 2;
    }
    this.inspectingOutput = false;
    // Resume following at onReachEnd so streaming updates cannot interrupt the native spring's soft landing.
    this.followOutput = !smooth;
    clearTimeout(this.scrollTimer); this.scrollTimer = -1;
    this.scroller.scrollToIndex(lastIndex, smooth, ScrollAlign.END);
  }
  private lastMessageListIndex(): number {
    const visible = this.messageSource.totalCount();
    const earlier = this.hasEarlierMessages() ? 1 : 0;
    return earlier + visible - 1;
  }

  private scrollSample?: ScrollSample;
  private updateScrollState(reachedEnd: boolean = false, resized: boolean = false): void {
    // ArkUI may flush microtasks inside a render when replacing the transcript.
    // Sample the final position once after layout, keeping any reach-end signal.
    if (this.scrollSample?.threadId === this.thread.id && this.scrollSample.lifecycle === this.lifecycle) {
      this.scrollSample.reachedEnd = this.scrollSample.reachedEnd || reachedEnd;
      this.scrollSample.resized = this.scrollSample.resized || resized;
      return;
    }
    const sample: ScrollSample = { threadId: this.thread.id, lifecycle: this.lifecycle, reachedEnd, resized };
    this.scrollSample = sample;
    this.getUIContext().postFrameCallback(new ChatLayoutFrame(() => {
      if (this.scrollSample !== sample) { return; }
      this.scrollSample = undefined;
      if (!this.composerMounted || this.thread.id !== sample.threadId || this.lifecycle !== sample.lifecycle) { return; }
      const atEnd = !this.hasNewerMessages() && this.scroller.isAtEnd();
      // A resize can unmount the tail of the lazy list. Align the new layout before showing the return button.
      if (sample.resized && !atEnd && this.canFollowOutput() && this.transcriptAttached && this.messageSource.totalCount() > 0) {
        clearTimeout(this.scrollTimer); this.scrollTimer = -1;
        this.scroller.scrollToIndex(this.lastMessageListIndex(), false, ScrollAlign.END);
        return;
      }
      // A taller viewport can expose the last row without the reader scrolling to it.
      if (sample.reachedEnd && !sample.resized && atEnd && !this.inspectingOutput && !this.app.searchMessageId) {
        this.followOutput = true;
      }
      const caughtUp = atEnd || (this.followOutput && this.app.generating && !this.hasNewerMessages());
      if (this.atBottom !== caughtUp) { this.atBottom = caughtUp; }
    }));
  }
  private uiHandler(threadId: string, messageId: string): (key: string, values: UiValues, action: string) => Promise<UiValues> {
    return (key: string, values: UiValues, action: string) => this.app.interactUi(threadId, messageId, key, values, action);
  }
  private send(): void {
    if (this.speechActive() || !this.app.canNavigateNow) { return; }
    if (!this.remoteSession && !this.account.signedIn) { this.onAccount(); return; }
    if (this.hasNewerMessages() || this.app.searchMessageId) { this.scrollToLatest(false); }
    this.inspectingOutput = false; this.followOutput = true;
    const context = this.getUIContext();
    let origin: SendOrigin | undefined;
    try {
      const components = context.getComponentUtils();
      const composer = components.getRectangleById('composer');
      const viewportHeight = this.centeredWelcome() ? this.panelHeight :
        context.px2vp(components.getRectangleById('chat-swipe-area').size.height);
      if (composer.size.width > 0 && composer.size.height > 0 && viewportHeight > 0) {
        origin = { x: context.px2vp(composer.windowOffset.x + composer.size.width / 2),
          y: context.px2vp(composer.windowOffset.y + composer.size.height / 2),
          height: context.px2vp(composer.size.height), viewportHeight: viewportHeight };
      }
    } catch (error) {
      Diagnostics.log('warn', 'navigation', 'send_measure_failed', { threadId: this.thread.id }, error as Error);
    }
    const threadId = this.thread.id;
    const previous = new Set(this.thread.records.map((message) => message.id));
    let accepted = false;
    this.app.send(() => {
      if (!this.composerMounted || (!this.remoteSession && this.thread.id !== threadId)) { return; }
      const sendThreadId = this.thread.id;
      if (!accepted) {
        const lastUser = this.thread.records[this.thread.records.length - 2];
        const message = lastUser?.role === 'user' && !previous.has(lastUser.id) ? lastUser : undefined;
        if (this.remoteSession || message) {
          this.keyboardFocusRequest++;
          context.getFocusController().clearFocus(); this.composerFocused = false;
        }
        if (message) {
          accepted = true; this.sendOrigin = origin; this.sendingMessageId = origin ? message.id : '';
          clearTimeout(this.scrollTimer); this.scrollTimer = -1;
          if (origin) {
            context.postFrameCallback(new SendFrame(() => {
              if (this.thread.id === sendThreadId && this.sendingMessageId === message.id) { this.scroller.scrollEdge(Edge.Bottom); }
            }));
          }
        }
      }
      this.follow();
    });
  }

  private finishSendFlight(id: string): void {
    if (this.sendingMessageId !== id) { return; }
    this.sendingMessageId = ''; this.sendOrigin = undefined; this.follow();
  }

  // Use methods: ordinary accessors in a V1 @Component are omitted by the ArkUI compiler.
  private hasDraft(): boolean {
    return this.app.draft.trim().length > 0 || this.thread.attachments.length > 0 || this.thread.references.length > 0 || this.thread.annotations.length > 0;
  }

  private shortDesktopWindow(): boolean {
    return this.desktop && this.panelHeight > 0 && this.panelHeight < 420;
  }

  private composerExpanded(): boolean {
    return (this.workbench && !this.shortDesktopWindow()) || this.composerActiveInLayout() ||
      this.app.draft.length > 0 || this.hasDraft() || this.importing || this.app.generating ||
      this.thread.pendingInputs.length > 0 || this.showContext || this.showQueue;
  }

  private composerEditorSize(): ConstraintSizeOptions {
    const expanded = this.composerExpanded();
    if (!this.workbench) {
      return { minHeight: PHONE_COMPOSER_EDITOR_MIN_HEIGHT, maxHeight: expanded ? 160 : PHONE_COMPOSER_EDITOR_MIN_HEIGHT };
    }
    if (!expanded) { return { minHeight: 44, maxHeight: 44 }; }
    // Reserve space for the transcript, actions and footer even with a multiline draft.
    if (this.shortDesktopWindow()) { return { minHeight: 44, maxHeight: Math.max(44, Math.min(160, this.panelHeight - 220)) }; }
    return { minHeight: this.voiceMode ? 44 : this.desktop ? 64 : 88, maxHeight: 160 };
  }

  private canSend(): boolean {
    return !this.speechActive() && this.app.ready && (!this.remoteSession || this.app.canNavigate) &&
      !this.app.busy && !this.importing && !this.thread.archived && this.hasDraft() && this.app.saveError.length === 0;
  }

  private chatShortcutsAvailable(plusMenuAction: boolean = false): boolean {
    return this.shortcutsEnabled && this.foreground && !this.editingMessage && !this.showDrawing && !this.previewing &&
      !this.showPlus && (!this.showPlusMenu || plusMenuAction) && !this.showAttachments && !this.showContext && !this.showQueue && !this.showMemoryDraft && !this.showNavigator &&
      !this.showModelMenu && !this.showToolApprovalMode && !this.voiceOverlayVisible();
  }

  private runChatShortcut(action: ChatShortcutAction): void {
    if (!this.shortcutAvailable(action)) { return; }
    if (this.showPlusMenu) {
      if (action === 'attach' && this.canAttach() && this.thread.attachments.length < MAX_MESSAGE_ATTACHMENTS) {
        this.queuePlusAction(() => this.attach('file'));
      } else if (action === 'workspace' && !this.app.busy) {
        this.showPlusMenu = false;
        this.onFiles();
      }
      return;
    }
    switch (action) {
      case 'focus':
        if (this.speechEnabled && !this.composerFocused && !this.thread.archived) { this.showSpeechKeyboard(); }
        break;
      case 'attach':
        if (this.speechEnabled) { this.attach('file'); }
        break;
      case 'model':
        this.openModelList();
        break;
      case 'find':
        this.presentNavigator(true);
        break;
      case 'latest':
        if (this.speechEnabled && (!this.atBottom || this.app.searchMessageId)) { this.scrollToLatest(); }
        break;
      case 'stop':
        if (this.app.generating) { this.app.stop(); }
        break;
      default:
        this.onNavigationShortcut(action);
    }
  }

  private shortcutAvailable(action: ChatShortcutAction): boolean {
    if (this.linuxFocus && action !== 'linux-console') { return false; }
    const menuAction = this.desktop && (action === 'attach' || action === 'workspace');
    return this.chatShortcutsAvailable(menuAction) && (!this.shortcutsCovered || (this.commandSearch && (action === 'search' || action === 'linux-console')));
  }

  @Builder
  shortcutBindings() {
    // ArkUI also dispatches to retained nodes, so disable the bindings while another surface owns the chat.
    ForEach(chatShortcuts(this.desktop, this.commandSearch), (shortcut: ChatShortcut) => {
      Column().width(0).height(0).accessibilityLevel('no').enabled(this.shortcutAvailable(shortcut.action))
        .keyboardShortcut(shortcut.key, shortcut.modifiers, () => this.runChatShortcut(shortcut.action))
    }, (shortcut: ChatShortcut) => shortcut.action)
  }

  private cancelAttachmentDrop(): void {
    this.dropGeneration++; this.dropHover = false;
    try { this.attachmentDrop.cancel(this.getUIContext()); }
    catch (error) { this.app.error = t('添加拖入附件失败：') + (error as Error).message; }
  }

  private dropEditable(): boolean {
    return this.app.ready && !this.app.busy && !this.speechActive() && !this.thread.archived &&
      !this.showDrawing && !this.previewing && this.app.saveError.length === 0;
  }

  private nativeTextDrop(event: DragEvent): boolean {
    const types = Object.keys(event.getSummary().summary);
    return types.length > 0 && types.every((type: string) => TEXT_DROP_TYPES.includes(type));
  }

  private dragAttachment(event: DragEvent, editor: boolean = false): void {
    if (this.remoteSession) { return; }
    if (editor && this.nativeTextDrop(event)) { this.dropHover = false; return; }
    this.dropHover = this.dropEditable() && !this.importing && this.thread.attachments.length < MAX_MESSAGE_ATTACHMENTS;
    event.setResult(this.dropHover ? DragResult.DROP_ENABLED : DragResult.DROP_DISABLED);
    event.dragBehavior = DragBehavior.COPY;
  }

  private async composerDrop(event: DragEvent): Promise<void> {
    if (this.remoteSession) { return; }
    this.dropHover = false;
    if (this.nativeTextDrop(event)) { return; }
    await this.receiveAttachmentDrop(event, true);
  }

  private async addImportedAttachments(items: Attachment[]): Promise<void> {
    const thread = this.thread;
    if (!await this.app.setAttachments(thread.attachments.concat(items))) {
      throw new Error(this.app.saveError || this.app.error || t('添加附件失败，请重试。'));
    }
    // Release only staged originals confirmed in the saved workspace. Photos
    // use their original storage path, and a failed save may still be retried.
    for (const item of items) {
      if (!item.original || item.workspaceId ||
        !thread.attachments.some(saved => saved.id === item.id && saved.path === item.path && !!saved.workspaceId)) { continue; }
      try { await Attachments.discardImportedFile(item); }
      catch (error) { Diagnostics.log('warn', 'composer', 'attachment_cleanup_failed', undefined, error as Error); }
    }
  }

  private async receiveAttachmentDrop(event: DragEvent, prefetched: boolean = false): Promise<void> {
    if (this.remoteSession) { return; }
    this.dropHover = false;
    event.dragBehavior = DragBehavior.COPY;
    if (!this.dropEditable() || this.importing || this.thread.attachments.length >= MAX_MESSAGE_ATTACHMENTS) {
      event.setResult(DragResult.DRAG_FAILED);
      this.app.error = this.thread.attachments.length >= MAX_MESSAGE_ATTACHMENTS ?
        t('每条消息最多添加 {0} 个附件。', [MAX_MESSAGE_ATTACHMENTS]) : t('当前无法添加附件，请稍后重试。');
      return;
    }
    const threadId = this.thread.id; const generation = this.dropGeneration;
    const maximum = MAX_MESSAGE_ATTACHMENTS - this.thread.attachments.length;
    this.importing = true;
    try {
      // TextArea prefetches data for native text insertion. Only the chat surface
      // disables prefetch and needs to initiate asynchronous data loading.
      const pending = prefetched ? Promise.resolve(event.getData()) : this.attachmentDrop.load(event);
      // This acknowledges ownership of the drop; the attachment strip stays busy until persistence completes.
      event.setResult(DragResult.DRAG_SUCCESSFUL);
      const data = await pending;
      await importDroppedAttachments(data, maximum,
        () => generation === this.dropGeneration && threadId === this.app.active.id && this.dropEditable(),
        (items: Attachment[]) => this.addImportedAttachments(items));
    } catch (error) { this.app.error = t('添加拖入附件失败：') + (error as Error).message; }
    finally { this.importing = false; }
  }

  private async attach(source: 'photo' | 'file' | 'camera'): Promise<void> {
    if (!this.canAttach() || this.thread.attachments.length >= MAX_MESSAGE_ATTACHMENTS) { return; }
    this.importing = true; const id = this.thread.id;
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const items = source === 'camera' ? await captureAttachment(context) :
        await selectAttachments(context, source === 'photo', MAX_MESSAGE_ATTACHMENTS - this.thread.attachments.length,
          () => id === this.app.active.id);
      if (!items.length) { return; }
      if (id !== this.app.active.id) { throw new Error(t("对话已切换，请在当前对话重新添加附件。")); }
      await this.addImportedAttachments(items);
    } catch (error) { this.app.error = (source === 'camera' ? t('拍照失败：') : '') + (error as Error).message; }
    finally { this.importing = false; }
  }
  private remember(messageId: string, action: MemoryAction, selection: string = ''): void {
    if (this.remoteSession || this.thread.id !== this.app.active.id || this.showMemoryDraft) { return; }
    if (selection && !this.thread.records.some((item) => item.id === messageId && item.content.includes(selection))) { return; }
    if (action !== 'review' && (this.app.busy || this.app.saveError)) {
      this.app.error = t("请等待当前任务完成并保存后再提炼记忆。"); return;
    }
    this.getUIContext().getFocusController().clearFocus();
    this.memoryAction = action;
    this.memoryDetailTitle = '';
    this.dismissMemoryDetail = undefined;
    this.compactMemory = action === 'review' && this.app.sourceMemories(this.thread.id, messageId).length === 1;
    this.memorySelection = selection;
    this.memoryMessageId = messageId; this.memoryThreadId = this.thread.id; this.showMemoryDraft = true;
  }
  private async openDrawing(): Promise<void> {
    if (this.drawingOpening || this.showDrawing || !this.canAttach() || this.thread.attachments.length >= MAX_MESSAGE_ATTACHMENTS) { return; }
    if (deviceInfo.productModel === 'emulator' || !canIUse('SystemCapability.Stylus.Handwrite')) {
      this.app.error = t('此设备不支持系统手写画板。'); return;
    }
    const threadId = this.thread.id;
    this.drawingOpening = true;
    try {
      // Pen Kit is a system HSP absent from emulators. Keep it outside the startup module graph.
      const board = await import('./DrawingBoard');
      if (!this.canAttach() || this.thread.id !== threadId || this.thread.attachments.length >= MAX_MESSAGE_ATTACHMENTS) { return; }
      this.drawingBuilder = board.drawingBoardBuilder;
      this.getUIContext().getFocusController().clearFocus();
      this.drawingThreadId = threadId; this.drawingDraft = new DrawingDraft(); this.showDrawing = true;
    } catch (error) { this.app.error = (error as Error).message; }
    finally { this.drawingOpening = false; }
  }
  private closeDrawing(): void {
    if (this.drawingDraft.saving) { return; }
    if (!this.drawingDraft.dirty()) { this.showDrawing = false; return; }
    this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface, title: t('放弃这次绘画？'),
      message: t('尚未添加到消息的绘画将丢失。'), primaryButton: { value: t('继续绘画'), action: () => {} },
      secondaryButton: { value: t('放弃'), action: () => { this.showDrawing = false; } } });
  }
  private async addDrawing(pixel: image.PixelMap): Promise<void> {
    if (this.drawingThreadId !== this.app.active.id) { throw new Error(t('对话已切换，请在当前对话重新添加附件。')); }
    if (!this.canAttach() || this.thread.attachments.length >= MAX_MESSAGE_ATTACHMENTS) { throw new Error(t('当前无法添加附件，请稍后重试。')); }
    this.importing = true;
    try {
      const item = await Attachments.saveDrawing(pixel);
      if (this.drawingThreadId !== this.app.active.id) { throw new Error(t('对话已切换，请在当前对话重新添加附件。')); }
      if (!await this.app.setAttachments(this.thread.attachments.concat([item]))) {
        throw new Error(this.app.saveError || this.app.error || t('添加附件失败，请重试。'));
      }
      this.showDrawing = false;
    } finally { this.importing = false; }
  }
  @Builder
  drawingSheet() {
    if (this.drawingBuilder) {
      this.drawingBuilder.builder({ draft: this.drawingDraft, onClose: () => this.closeDrawing(),
        onAdd: (pixel: image.PixelMap) => this.addDrawing(pixel) })
    }
  }
  @Builder
  chatCover() {
    if (this.editingMessage) {
      TurnEditor({ anchor: this.editAnchor, returnAnchor: this.editReturnAnchor, committed: this.editTargetId !== this.editingMessage.id,
        closing: this.editClosing, original: this.editingMessage.content,
        hasAttachmentsOrContext: !!(this.editingMessage.attachments.length || this.editingMessage.references.length || this.editingMessage.annotations.length),
        submitting: this.submittingEdit, error: this.editError, onCancel: () => this.closeTurnEditor(),
        onSubmit: (text: string) => this.resendEdit(text), onLift: () => { this.editBubbleLifted = true; },
        onOpened: () => this.focusTurnEditor(), onClosed: () => this.finishTurnEditor() })
    } else if (this.showDrawing) { this.drawingSheet() }
    else { this.imageViewer() }
  }
  @Builder
  memoryDraftSheet() {
    if (this.memoryAction === 'review') {
      MessageMemories({ app: this.app, threadId: this.memoryThreadId, messageId: this.memoryMessageId,
        desktop: this.desktop, keyboardVisible: this.viewport.keyboardHeight > 0,
        onDetail: (title: string, close?: () => void) => {
          this.memoryDetailTitle = title; this.dismissMemoryDetail = close;
        } })
    } else {
      MemoryDraftPanel({ app: this.app, threadId: this.memoryThreadId, messageId: this.memoryMessageId,
        desktop: this.desktop, manual: this.memoryAction === 'manual', selection: this.memorySelection,
        onReady: (close: () => void) => { this.dismissMemoryDetail = close; },
        onClose: () => { this.showMemoryDraft = false; } })
    }
  }
  private openTurnEditor(id: string): void {
    const source = this.thread.message(id);
    if (!source || source.role !== 'user' || this.editingMessage || this.thread.archived || this.app.busy || this.app.saveError) { return; }
    this.editAnchor = this.turnBubbleAnchor(source);
    this.editTargetId = id;
    this.keyboardFocusRequest++; this.reading.stop(); this.editError = ''; this.editingMessage = source;
  }

  private turnBubbleAnchor(message: MessageViewModel): BubbleAnchor | undefined {
    try {
      const ui = this.getUIContext();
      const rect = ui.getComponentUtils().getRectangleById((message.content.length > 0 ? 'turn-message-bubble-' : 'sent-bubble-') + message.id);
      if (rect.size.width <= 0 || rect.size.height <= 0) {
        Diagnostics.log('warn', 'composer', 'edit_bubble_origin_unavailable', { messageId: message.id });
        return undefined;
      }
      return { left: ui.px2vp(rect.windowOffset.x), top: ui.px2vp(rect.windowOffset.y),
        width: ui.px2vp(rect.size.width), height: ui.px2vp(rect.size.height) };
    } catch (error) {
      Diagnostics.log('warn', 'composer', 'edit_bubble_origin_unavailable', { messageId: message.id }, error as Error);
      return undefined;
    }
  }

  private focusTurnEditor(): void {
    const source = this.editingMessage;
    if (!source || this.editClosing) { return; }
    const owner = this.focusOwner;
    const threadId = this.thread.id;
    this.getUIContext().postFrameCallback(new ChatLayoutFrame(() => {
      if (this.editingMessage === source && !this.editClosing && this.composerActionCurrent(owner, threadId)) {
        this.getUIContext().getFocusController().requestFocus('turn-edit-input');
      }
    }));
  }

  private closeTurnEditor(): void {
    const source = this.editingMessage;
    if (!source || this.editClosing || (this.submittingEdit && this.editTargetId === source.id)) { return; }
    const target = this.thread.message(this.editTargetId);
    this.editReturnAnchor = target ? this.turnBubbleAnchor(target) : undefined;
    this.editClosing = true;
  }

  private finishTurnEditor(resumeOutput: boolean = true): void {
    const source = this.editingMessage;
    if (!source) { return; }
    const sent = this.editTargetId !== source.id;
    if (resumeOutput) { this.getUIContext().getFocusController().clearFocus(); }
    this.editingMessage = undefined; this.editError = ''; this.submittingEdit = false;
    this.editTargetId = ''; this.editBubbleLifted = false; this.editClosing = false; this.editReturnAnchor = undefined;
    if (sent && resumeOutput) {
      this.inspectingOutput = false; this.followOutput = true;
      this.follow();
    }
  }

  private async resendEdit(text: string): Promise<void> {
    const source = this.editingMessage;
    if (!source || this.editClosing || this.submittingEdit || this.app.busy || this.app.saveError) { return; }
    if (!this.account.signedIn) { this.editError = t('登录华为账号后即可使用 AI 生成功能。'); return; }
    const threadId = this.thread.id;
    this.submittingEdit = true; this.editError = '';
    try {
      await this.app.resendEditedTurn(threadId, source.id, text, (userMessageId: string) => {
        if (this.thread.id !== threadId || this.editingMessage !== source) { return; }
        this.editTargetId = userMessageId;
        // Let the replacement bubble lay out before measuring the return destination.
        this.afterRender(() => {
          this.syncMessages();
          this.getUIContext().postFrameCallback(new ChatLayoutFrame(() => {
            if (this.composerMounted && this.thread.id === threadId && this.editingMessage === source) { this.closeTurnEditor(); }
          }));
        });
      }, () => this.follow());
    } finally {
      if (this.thread.id === threadId && this.editingMessage === source && this.editTargetId === source.id) {
        this.submittingEdit = false; this.editError = this.app.saveError || this.app.error;
      }
    }
  }

  private changeTurnVersion(id: string, version: number): void {
    const threadId = this.thread.id;
    const previous = this.thread.records;
    const position = previous.findIndex((item) => item.id === id);
    const index = this.messageSource.indexOf(id);
    if (position < 0 || index < 0) { return; }
    const hidden = position - index;
    const rect = this.measuredRow(index + (hidden > 0 ? 1 : 0));
    // The service publishes the selected path synchronously and saves it in the background.
    this.app.selectTurnVersion(threadId, id, version);
    const current = this.thread.records;
    if (current === previous) { return; }
    this.reading.stop(); this.followOutput = false;
    clearTimeout(this.scrollTimer); this.scrollTimer = -1;
    const ids = new Set<string>();
    for (let i = position; i < current.length; i++) {
      ids.add(current[i].id);
      this.baseline.add(current[i].id);
    }
    this.versionEntrance = { messages: current, ids: ids };
    // Keep the same history window so the shared prefix stays in the list when the suffix changes length.
    this.app.historyWindowEnd = 0;
    this.app.visibleMessageCount = hidden > 0 ? current.length - hidden : Math.max(this.app.visibleMessageCount, current.length);
    if (rect && rect.height > 0) {
      this.earlierAnchor = { threadId: threadId, messageId: current[position].id, y: Math.max(rect.y, this.topInset + Space.sm) };
    }
    this.syncMessages();
  }

  private async fork(id: string): Promise<void> {
    const owner = this.focusOwner;
    if (await this.app.forkThread(id) && owner === this.focusOwner && this.speechEnabled && this.foreground) {
      showNotice(this.getUIContext(), { systemMaterial: this.appearance.surface, message: t("已切换到新分支，原对话保留在列表中") });
    }
  }
  private async regenerate(id: string): Promise<void> {
    if (!this.account.signedIn) { this.onAccount(); return; }
    this.reading.stop();
    this.getUIContext().getFocusController().clearFocus();
    this.inspectingOutput = false; this.followOutput = true;
    await this.app.regenerateReply(id, () => this.follow());
  }
  private canAttach(): boolean {
    return !this.speechActive() && !this.app.busy && !this.importing && !this.thread.archived && this.app.saveError.length === 0;
  }
  // A fixed delay can expire while the native sheet still owns the focus scope.
  // Let the native sheet or popup release focus before the next surface or editor takes it.
  private queuePlusAction(action: () => void): void {
    this.pendingPlusAction = { owner: this.focusOwner, threadId: this.thread.id, run: action };
    Diagnostics.log('info', 'composer', 'sheet_action_queued');
    this.showPlus = false; this.showPlusMenu = false;
  }
  private finishPlusAction(): void {
    const action = this.pendingPlusAction;
    this.pendingPlusAction = undefined;
    if (!action) { return; }
    if (this.showPlus || this.showPlusMenu || !this.composerActionCurrent(action.owner, action.threadId) || !this.canAttach()) {
      Diagnostics.log('info', 'composer', 'sheet_action_cancelled');
      return;
    }
    Diagnostics.log('info', 'composer', 'sheet_action_dispatched');
    action.run();
  }
  private cancelPlusAction(): void {
    if (this.pendingPlusAction) { Diagnostics.log('info', 'composer', 'sheet_action_cancelled'); }
    this.pendingPlusAction = undefined;
  }
  private addThreadReference(): void {
    this.completionDismissed = '';
    this.completionIndex = 0;
    if (referenceQuery(this.app.draft) === undefined) { this.app.setDraft(this.app.draft + (this.app.draft ? ' @' : '@')); }
    this.showSpeechKeyboard();
  }

  private startSkill(): void {
    if (this.app.draft || !this.canAttach()) { return; }
    this.completionDismissed = '';
    this.completionIndex = 0;
    this.app.setDraft('$');
    this.composerSelectionStart = 1;
    this.composerSelectionEnd = 1;
    this.queueComposerFocus(1, '$');
  }

  private async removeAttachment(id: string): Promise<void> {
    const threadId = this.thread.id;
    if (this.app.active.id !== threadId || !this.canAttach()) { return; }
    const remaining = this.thread.attachments.filter((file: Attachment) => file.id !== id);
    const saved = await this.app.setAttachments(remaining);
    if (this.app.active.id !== threadId) { return; }
    if (saved) {
      if (!remaining.some((item) => !item.browserAnnotation)) { this.showAttachments = false; }
    } else if (this.showAttachments && (this.app.saveError || this.app.error)) {
      showNotice(this.getUIContext(), { message: this.app.saveError || this.app.error });
    }
  }

  private previewAttachment(item: Attachment): void {
    this.previewPath = Attachments.path(item);
    this.previewing = true;
  }

  private contextRatio(): number {
    return this.app.contextWindow > 0 ? Math.min(1, this.app.contextUsed / this.app.contextWindow) : 0;
  }

  private confirmCompact(): void {
    const threadId = this.thread.id;
    this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface,
      title: t("压缩较早对话？"),
      message: t("将调用当前模型生成摘要，消耗 Token。完整记录保留，之后请求使用摘要和最近消息。"),
      primaryButton: { value: t("取消"), action: () => {} },
      secondaryButton: { value: t("压缩"), action: () => {
        if (this.app.active.id === threadId) { this.app.compactHistory(); }
      } }
    });
  }

  private emptyConversation(): boolean {
    return this.thread.records.length === 0;
  }

  private centeredWelcome(): boolean {
    return this.emptyConversation() &&
      this.panelHeight >= 540 && !this.keyboardVisibleInLayout() && !this.app.generating;
  }

  private async switchWorkspace(projectId?: string): Promise<void> {
    const id = this.thread.id;
    if (projectId === this.thread.projectId) { return; }
    const changed = await this.app.switchThreadWorkspace(id, projectId);
    if (!this.composerMounted || id !== this.thread.id) { return; }
    if (!changed) {
      showNotice(this.getUIContext(), { systemMaterial: this.appearance.surface,
        message: this.app.saveError || this.app.error || t('切换工作区失败。') });
    } else if (!this.workbench && this.appearance.effectStrength > 0) {
      this.getUIContext().keyframeAnimateTo({}, [
        { duration: 100, curve: Motion.standard, event: () => { this.workspaceScale = 1 + this.appearance.effectStrength * 0.19; } },
        { duration: 210, curve: Motion.standard, event: () => { this.workspaceScale = 1; } }
      ]);
    }
  }

  @Builder
  projectMenuHeader() {
    materialMenuHeader(t('工作区'))
  }

  @Builder
  projectMenu() {
    Menu() {
      MenuItemGroup({ header: this.projectMenuHeader }) {
        MenuItem(materialMenuContent({ label: t('普通聊天'), icon: $r('sys.symbol.text_bubble_left_2'),
          selected: !this.thread.projectId })).onClick(() => { this.switchWorkspace(); })
        ForEach(this.app.projects, (project: ProjectData) => {
          MenuItem(materialMenuContent({ label: project.name, icon: $r('sys.symbol.folder'),
            selected: this.thread.projectId === project.id })).onClick(() => { this.switchWorkspace(project.id); })
        }, (project: ProjectData) => project.id)
      }
    }
  }

  @Builder
  workbenchContext() {
    Row({ space: 8 }) {
      Button() {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.folder')).fontSize(17).fontColor([$r('app.color.text_primary')])
          Text(this.app.activeProject?.name || t('普通聊天')).fontSize(14).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          chevronGlyph({ pointing: 'down', tint: $r('app.color.text_secondary') })
        }.constraintSize({ maxWidth: 240 })
      }.id('workbench-project-picker').height(40).padding({ left: 10, right: 10 }).borderRadius(10)
        .backgroundColor(Color.Transparent).fontColor($r('app.color.text_primary')).enabled(!this.app.busy && !this.app.saveError)
        .bindMenu(this.projectMenu, { systemMaterial: this.appearance.menu, mask: false })
    }.width('100%').padding({ left: 6, bottom: 4 })
  }

  @Builder
  phoneWorkspace() {
    Button({ type: ButtonType.Capsule }) {
      Row({ space: 6 }) {
        SymbolGlyph(this.thread.projectId ? $r('sys.symbol.folder') : $r('sys.symbol.text_bubble_left_2'))
          .fontSize(15).fontColor([this.appearance.accent])
          .scale({ x: this.workspaceScale, y: this.workspaceScale })
        Text(this.app.activeProject?.name || t('普通聊天')).fontFamily(this.appearance.fontFamily).fontSize(13)
          .fontColor(this.appearance.accent).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: Math.max(100, Math.min(220, this.panelWidth - 140)) })
        chevronGlyph({ pointing: 'down', tint: this.appearance.accent, subtle: true })
      }
    }.id('phone-project-picker').height(36).padding({ left: 13, right: 12 })
    .backgroundColor(gradientColor(this.appearance.accent, 0.085))
    .enabled(!this.app.busy && !this.app.saveError)
    .accessibilityText(t('工作区') + ' · ' + (this.app.activeProject?.name || t('普通聊天')))
    .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
    .bindMenu(this.projectMenu, { systemMaterial: this.appearance.menu, mask: false })
  }

  @Builder
  welcome() {
    if (this.workbench) {
      Column({ space: 12 }) {
        Row({ space: 12 }) {
          Image($r('app.media.tinybot')).width(38).height(38)
          Text(t('今天想一起做点什么？')).fontFamily(this.appearance.fontFamily).fontSize(28).fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary')).maxLines(2).textAlign(TextAlign.Center)
        }.justifyContent(FlexAlign.Center).width('100%')
        if (!this.app.configured) {
          Button(t('连接你的模型')).id('setup-workbench-model').attributeModifier(Btn.textSmall).onClick(this.onSettings)
        }
      }.id('workbench-welcome').width('100%').layoutWeight(this.centeredWelcome() ? 0 : 1).justifyContent(FlexAlign.Center)
        .padding({ left: 20, right: 20, bottom: this.centeredWelcome() ? Space.lg : 0 })
    } else {
      Scroll() {
        Column({ space: Space.md }) {
          if (!this.centeredWelcome()) { Blank().layoutWeight(1) }
          if (this.centeredWelcome() && this.panelHeight >= 620) {
            ChatHorizon({ playEntrance: this.greetedThreadId !== this.thread.id,
              onEntered: () => { this.greetedThreadId = this.thread.id; } })
              .width('88%').constraintSize({ maxWidth: 270 }).height(this.panelHeight >= 700 ? 136 : 106)
          } else if (!this.keyboardVisibleInLayout()) {
            Image($r('app.media.tinybot')).width(48).height(48)
          }
          Text(t("今天想一起做点什么？")).fontFamily(this.appearance.fontFamily).fontSize(Font.headline).fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary')).textAlign(TextAlign.Center)
            .transition(this.appearance.effectStrength > 0 ? Motion.rise(1) : TransitionEffect.IDENTITY)
          if (!this.remoteSession && this.app.projects.length > 0 && !this.keyboardVisibleInLayout()) {
            if (!this.hasDraft() && !this.app.draft.length && this.app.canSwitchThreadWorkspace(this.thread.id)) {
              this.phoneWorkspace()
            } else if (this.thread.projectId) {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.folder')).fontSize(15).fontColor([$r('app.color.text_secondary')])
                Text(this.app.activeProject?.name).fontFamily(this.appearance.fontFamily).fontSize(13)
                  .fontColor($r('app.color.text_secondary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              }.height(36).constraintSize({ maxWidth: '90%' })
            }
          }
          if (!this.app.configured) {
            Column({ space: 10 }) {
              Text(t("先连接一个模型服务")).fontFamily(this.appearance.fontFamily).fontSize(15).fontWeight(FontWeight.Medium)
                .fontColor(this.appearance.onAccentContainer)
              Text(t("支持 OpenAI、Anthropic 等协议，密钥保存在系统安全存储中。")).fontFamily(this.appearance.fontFamily).fontSize(13).lineHeight(19)
                .textAlign(TextAlign.Center).fontColor(this.appearance.onAccentContainer)
              Button(t("连接你的模型")).fontFamily(this.appearance.fontFamily).id('setup-model').attributeModifier(Btn.primary).width('100%')
                .onClick(() => this.onSettings())
            }.width('100%').padding(Space.lg).borderRadius(Radius.lg).backgroundColor(this.appearance.accentContainer)
            .transition(this.appearance.effectStrength > 0 ? Motion.rise(2) : TransitionEffect.IDENTITY)
          }
          if (!this.centeredWelcome()) { Blank().layoutWeight(1) }
        }.width('100%').constraintSize({ minHeight: this.centeredWelcome() ? 0 : '100%' })
        .padding({ left: 20, right: 20, top: this.centeredWelcome() ? 0 : this.topInset + Space.lg, bottom: Space.md })
      }.layoutWeight(this.centeredWelcome() ? 0 : 1).width('100%').scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring)
    }
  }

  private messageWorkspaceRoot(): string {
    if (this.remoteSession) { return ''; }
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    return new WorkspaceStore(context.getApplicationContext().filesDir).pathFor(this.app.activeWorkspaceId);
  }

  private imageAttachments(): Attachment[] {
    return this.thread.records.flatMap((message) =>
      (message.attachments || []).concat(...(message.steps || []).map((step) => step.steering?.attachments || [])));
  }

  private latestPlanMessage(): MessageViewModel[] {
    const index = this.thread.records.length - 1;
    if (this.thread.records[index]?.role !== 'assistant') { return []; }
    const view = this.thread.messageAt(index);
    return view ? [view] : [];
  }

  private openImageReference(path: string): void {
    const photo = conversationPhoto(this.imageAttachments(), path);
    if (photo) {
      this.previewPath = Attachments.path(photo);
      this.previewing = true;
    } else { this.onOpenImage(path); }
  }

  private async readImageReference(root: string, path: string, signal: Cancellation): Promise<Uint8Array> {
    const workspace = new NativeImageWorkspace(new NativeWorkspaceFiles(root), () => this.imageAttachments());
    const bytes = await workspace.readJobInput(workspaceRelativePath(path, false), MAX_IMAGE_BYTES, signal);
    if (!rasterMime(bytes)) { throw new Error('Invalid image reference.'); }
    return bytes;
  }

  @Builder
  messageList() {
    Stack({ alignContent: Alignment.Bottom }) {
      List({ space: 22, scroller: this.scroller,
        initialIndex: this.app.searchMessageId ? 0 : Math.max(0, this.lastMessageListIndex()) }) {
        if (this.hasEarlierMessages()) {
          ListItem() {
            Button(t("加载更早的消息")).fontFamily(this.appearance.fontFamily).id('load-earlier-messages').attributeModifier(Btn.textSmall)
              .onClick(() => this.loadEarlierMessages())
          }.width('100%')
        }
        LazyForEach(this.messageSource, (message: MessageViewModel) => {
          ListItem() {
            // Each bubble owns message-bound selection, preview callbacks and copy timers until it disappears.
            // eslint-disable-next-line @performance/hp-arkui-use-reusable-component
            MessageBubble({ onGuideLink: this.onGuideLink, onLinuxTask: this.onLinuxTask, onLinuxCode: this.onLinuxCode,
              message: message, modelName: this.app.modelDisplayName(message.modelRef),
              latestPreviewIds: this.thread.latestPreviewIds, turnStatus: message.status, webEnabled: this.app.extensions.webEnabled, desktop: this.desktop, onOpenFile: this.remoteSession ? undefined : this.onOpenFile,
              located: this.app.searchMessageId === message.id,
              findText: !this.app.memorySearch && this.app.searchMessageId === message.id ? this.app.searchQuery : '',
              hitAnchor: this.app.searchMessageId === message.id ? this.hitAnchor() : '',
              onCodeLayout: (selected: boolean, top?: number) => this.codeLayoutChanged(message.id, selected, top),
              workspaceRoot: this.messageWorkspaceRoot(),
              readImageReference: this.remoteSession ? undefined : (path: string, signal: Cancellation) => this.readImageReference(this.messageWorkspaceRoot(), path, signal),
              onOpenImage: this.onOpenImage, onOpenImageReference: (path: string) => this.openImageReference(path),
              previewInspectable: this.previewInspectable, inspectedPreviewId: this.inspectedPreviewId,
              onInspectPreview: this.onInspectPreview, uiAvailable: !this.remoteSession && !this.app.busy && !this.thread.archived,
              sendOrigin: this.sendingMessageId === message.id ? this.sendOrigin : undefined,
              onSendReady: (): void => { this.scroller.scrollEdge(Edge.Bottom); }, onSendFinish: (): void => { this.finishSendFlight(message.id); },
              readingMessageId: this.reading.messageId, onRead: (id: string) => this.readAnswer(id),
              canEdit: !this.remoteSession && !this.thread.archived, onEdit: (id: string) => this.openTurnEditor(id),
              editBubbleHidden: this.editBubbleLifted && this.editTargetId === message.id,
              onVersion: (id: string, version: number) => this.changeTurnVersion(id, version),
              actionsEnabled: !this.remoteSession && !this.app.busy && !this.app.saveError && this.thread.subagent?.mode !== 'history',
              onRegenerate: (id: string) => this.regenerate(id),
              onUi: this.uiHandler(this.thread.id, message.id), onFork: (id: string) => { this.fork(id); },
              savedMemoryCount: this.remoteSession ? 0 : this.app.sourceMemories(this.thread.id, message.id).length,
              onRemember: (id: string, action: MemoryAction, selection?: string) => { this.remember(id, action, selection); },
              onInspect: () => { this.inspectingOutput = true; this.followOutput = false; clearTimeout(this.scrollTimer); this.scrollTimer = -1; },
              onReference: (text: string) => this.app.setDraft(this.app.draft + text), onResume: (id: string) => this.app.resumeForm(message.id, id) })
          }
            .onAreaChange((previous: Area, current: Area) => this.messageAreaChanged(message.id, previous, current))
            .transition(this.messageEnter(message))
            .onAppear(() => { this.baseline.add(message.id); })
        }, (message: MessageViewModel) => this.thread.id + ":" + message.id)
        if (this.hasNewerMessages()) {
          ListItem() {
            Button(t('加载更多')).fontFamily(this.appearance.fontFamily).id('load-newer-messages').attributeModifier(Btn.textSmall)
              .onClick(() => this.loadNewerMessages())
          }.width('100%')
        }
      }
      .id('message-list').width('100%').height('100%').clip(!this.sendingMessageId)
      .padding({ left: this.desktop ? 24 : Space.page, right: this.desktop ? 24 : Space.page })
      // Scroll the leading space away so messages can pass beneath the floating title bar.
      .contentStartOffset(this.topInset + Space.sm)
      // Only the end of the transcript clears the floating controls; messages scroll behind them.
      .contentEndOffset(this.desktop ? 24 : 48)
      .scrollBar(this.desktop ? BarState.Auto : BarState.Off)
      .edgeEffect(this.desktop ? EdgeEffect.None : EdgeEffect.Spring)
      .cachedCount(1).maintainVisibleContentPosition(true)
      .onAppear(() => { this.transcriptAttached = true; })
      .onDisAppear(() => { this.transcriptAttached = false; })
      .onScrollStart(() => this.setScrollActivity(true))
      .onScrollStop(() => this.stopScrollActivity())
      .onWillScroll((offset: number, _state: ScrollState, source: ScrollSource) => this.readingScroll(offset, source))
      .onReachEnd(() => this.updateScrollState(true))
      .onDidScroll(() => this.updateScrollState())
      .onAreaChange((previous: Area, current: Area) => this.transcriptAreaChanged(previous, current))
      if (this.topInset > 0) {
        Column().width('100%').height(this.topInset + 14).position({ x: 0, y: 0 })
          .linearGradient({ direction: GradientDirection.Bottom, colors: [
            [$r('app.color.page_background'), 0], [gradientColor($r('app.color.page_background'), 0.97), 0.58],
            [gradientColor($r('app.color.page_background'), 0), 1]
          ] }).hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
      }
      if (!this.app.searchMessageId && (!this.atBottom || this.hasNewerMessages())) {
        // Toggle supports native immersive material outside navigation bars; expose this momentary action as a button.
        Toggle({ type: ToggleType.Button, isOn: false }) {
          Stack({ alignContent: Alignment.TopEnd }) {
            SymbolGlyph($r('sys.symbol.arrow_down')).fontSize(18).fontColor([this.appearance.accent])
            if (this.app.generating) {
              Circle().width(7).height(7).fill(this.appearance.accent).offset({ x: 4, y: -3 })
                .transition(this.appearance.effectStrength > 0 ? Motion.pop() : TransitionEffect.IDENTITY)
            }
          }.hitTestBehavior(HitTestMode.None).accessibilityLevel('no-hide-descendants')
        }.id('scroll-to-latest').width(this.desktop ? 34 : 44).height(this.desktop ? 34 : 44).padding(0).borderRadius(22)
        .backgroundColor($r('app.color.surface')).selectedColor($r('app.color.surface'))
        .border({ width: 0.5, color: $r('app.color.divider') })
        .shadow({ radius: 10, offsetY: 3, color: '#15000000' })
        .attributeModifier(systemMaterialAttribute<ToggleAttribute>(this.appearance.control))
        .hoverEffect(HoverEffect.Highlight).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
        .bindTips(this.desktop ? t('查看最新消息') + ' · Ctrl+Shift+J' : t('查看最新消息'), { appearingTime: 500 })
        .accessibilityText(t('查看最新消息') + (this.app.generating ? ' · ' + t('正在生成回答') : ''))
        .accessibilityRole(AccessibilityRoleType.BUTTON)
        .onClick(() => { this.scrollToLatest(); })
        .margin({ bottom: Space.md })
        .transition(this.appearance.effectStrength > 0 ? TransitionEffect.asymmetric(Motion.rise(0, 8),
          TransitionEffect.OPACITY.animation({ duration: Motion.desktop })) : TransitionEffect.IDENTITY)
      }
    }.layoutWeight(1).width('100%')
  }

  @Builder
  contextSheet() {
    Scroll() {
      Column({ space: Space.lg }) {
        ContextDetails({ app: this.app, onCompact: () => this.confirmCompact() })
        if (this.thread.compaction) {
          Column({ space: 10 }) {
            Row({ space: Space.sm }) {
              Text(t("较早对话使用摘要")).fontFamily(this.appearance.fontFamily).fontSize(15).fontWeight(FontWeight.Medium).layoutWeight(1)
                .fontColor($r('app.color.text_primary'))
              Button(this.showSummary ? t("收起") : t("查看摘要")).fontFamily(this.appearance.fontFamily).attributeModifier(Btn.textSmall)
                .onClick(() => { this.showSummary = !this.showSummary; })
            }.width('100%')
            Text(t("完整记录仍保留在本机，只有发送给模型时使用摘要。")).fontFamily(this.appearance.fontFamily).fontSize(Font.caption)
              .fontColor($r('app.color.text_secondary')).width('100%')
            if (this.showSummary) {
              Scroll() {
                Text(this.thread.compaction.summary).fontFamily(this.appearance.fontFamily).fontSize(13).lineHeight(20).width('100%')
                  .copyOption(CopyOptions.LocalDevice).fontColor($r('app.color.text_primary'))
              }.constraintSize({ maxHeight: 240 }).width('100%').align(Alignment.TopStart)
              .padding(Space.md).borderRadius(Radius.sm).backgroundColor($r('app.color.surface_variant'))
            }
          }.padding(Space.lg).borderRadius(Radius.lg).backgroundColor($r('app.color.surface'))
        }
      }.width('100%').padding({ left: Space.page, right: Space.page, bottom: AdaptiveUi.bottomControlPadding(this.viewport.bottom, Space.xl, true) })
    }.width('100%').height('100%').scrollBar(BarState.Off)
  }

  private editQueuedDraft(id: string, text: string): void {
    if (!this.showQueue || this.thread.id !== id || this.app.draft !== text) { return; }
    this.afterQueue = () => { if (this.thread.id === id) { this.queueComposerFocus(text.length, text); } };
    this.showQueue = false;
  }

  private queueDismissed(): void {
    const next = this.afterQueue;
    this.afterQueue = undefined;
    next?.();
  }

  @Builder
  queueSheet() {
    InputQueuePanel({ app: this.app, thread: this.thread, desktop: this.desktop, panelHeight: this.panelHeight,
      onContinue: () => {
        this.showQueue = false;
        this.followOutput = true;
        this.app.resumeQueue(() => this.follow());
      },
      onEdited: (id: string, text: string) => this.editQueuedDraft(id, text) })
  }

  @Builder
  shortcutMenu() {
    Menu() {
      MenuItem({ content: t('按 Alt+Enter 发送') }).id('pc-send-alt-enter').selected(!this.enterToSend).selectIcon(true)
        .onClick(() => this.onEnterToSend(false))
      MenuItem({ content: t('按 Enter 发送') }).id('pc-send-enter').selected(this.enterToSend).selectIcon(true)
        .onClick(() => this.onEnterToSend(true))
    }
  }

  @Builder
  sendShortcut() {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 5 }) {
        keycap({ appearance: this.appearance, chord: this.enterToSend ? 'Enter' : 'Alt+Enter' })
        chevronGlyph({ pointing: 'down', subtle: true })
      }.accessibilityLevel('no-hide-descendants')
    }.id('pc-send-shortcut').height(32).padding({ left: 7, right: 7 }).borderRadius(Radius.sm)
      .backgroundColor(Color.Transparent).hoverEffect(HoverEffect.Highlight)
      .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
      .accessibilityText(t('发送快捷键') + ' · ' + (this.enterToSend ? t('按 Enter 发送') : t('按 Alt+Enter 发送')))
      .bindTips(t('发送快捷键'), { appearingTime: 450 }).focusOnTouch(false)
      .bindMenu(this.shortcutMenu, { systemMaterial: this.appearance.menu, mask: false })
  }

  @Builder
  sendMenu() {
    Menu() {
      MenuItem(materialMenuContent({ label: t("加入队列"), icon: $r('sys.symbol.text_and_plus') }))
        .enabled(this.app.canQueueInput && this.hasDraft())
        .onClick(() => this.app.enqueueInput('followUp'))
      if (this.desktop) {
        MenuItem({ content: t('发送快捷键'), builder: this.shortcutMenu })
      }
    }
  }

  @Builder
  plusTile(icon: Resource, tint: ResourceColor, label: string, compId: string, enabled: boolean, action: () => void) {
    Column({ space: 8 }) {
      Stack() {
        SymbolGlyph(icon).fontSize(23).fontColor([tint])
      }.width(50).height(50).borderRadius(17)
        .linearGradient({ angle: 145, colors: [[gradientColor(tint, 0.075), 0], [gradientColor(tint, 0.16), 1]] })
        .border({ width: 0.5, color: gradientColor(tint, 0.08) })
      Text(label).fontFamily(this.appearance.fontFamily).fontSize(14).fontColor($r('app.color.text_primary'))
        .maxLines(2).textAlign(TextAlign.Center).textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .id(compId).layoutWeight(1).padding({ top: 8, bottom: 8, left: 4, right: 4 }).borderRadius(Radius.lg)
    .opacity(enabled ? 1 : 0.4).enabled(enabled).accessibilityGroup(true).accessibilityText(label)
    .hoverEffect(enabled ? HoverEffect.Highlight : HoverEffect.None)
    .clickEffect(enabled && this.appearance.effectStrength > 0 ? Motion.pressSmall : null)
    .onClick(action)
  }

  @Builder
  plusMenuRow(icon: Resource, label: string, compId: string, enabled: boolean, withChevron: boolean,
              action: () => void) {
    Row({ space: 10 }) {
      SymbolGlyph(icon).fontSize(18).fontColor([enabled ? this.appearance.accent : $r('app.color.text_tertiary')])
      Text(label).fontFamily(this.appearance.fontFamily).fontSize(14).maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
        .fontColor(enabled ? $r('app.color.text_primary') : $r('app.color.text_tertiary'))
      if (this.desktop && (compId === 'plus-menu-workspace' || compId === 'plus-menu-text')) {
        keycap({ appearance: this.appearance, chord: compId === 'plus-menu-text' ? 'Ctrl+O' : 'Ctrl+Shift+F' })
      } else if (withChevron) {
        chevronGlyph({ pointing: 'right' })
      }
    }
    .id(compId).width('100%').height(this.desktop ? 36 : 46).padding({ left: 10, right: 8 }).borderRadius(10)
    .focusable(enabled).focusOnTouch(false).accessibilityGroup(true).accessibilityText(label)
    .hoverEffect(enabled ? HoverEffect.Highlight : HoverEffect.None)
    .stateStyles({ pressed: { .backgroundColor($r('app.color.surface_variant')) }, normal: { .backgroundColor(Color.Transparent) } })
    .opacity(enabled ? 1 : 0.45).enabled(enabled).onClick(action)
  }

  @Builder
  plusRootPane() {
    Column({ space: 2 }) {
      if (this.devicesOnline) {
        this.plusMenuRow($r('sys.symbol.connection'), t('在其他设备执行'), 'plus-menu-device', this.canRouteText(), true,
          () => this.queuePlusAction(() => this.onDeviceGroup(this.app.draft)))
      }
      if (AdaptiveUi.compactComposer(this.panelWidth)) {
        this.plusMenuRow($r('sys.symbol.wrench_and_screwdriver'), t('工具范围'), 'plus-menu-tools', !this.app.busy, true,
          () => this.queuePlusAction(this.onToolScope))
      }
      this.plusMenuRow($r('sys.symbol.picture'), t('图片'), 'plus-menu-photo',
        this.canAttach() && this.thread.attachments.length < MAX_MESSAGE_ATTACHMENTS, false,
        () => this.queuePlusAction(() => this.attach('photo')))
      this.plusMenuRow($r('sys.symbol.camera'), t('拍照'), 'plus-menu-camera',
        this.canAttach() && this.thread.attachments.length < MAX_MESSAGE_ATTACHMENTS, false,
        () => this.queuePlusAction(() => this.attach('camera')))
      this.plusMenuRow($r('sys.symbol.doc_text'), t('文件'), 'plus-menu-text',
        this.canAttach() && this.thread.attachments.length < MAX_MESSAGE_ATTACHMENTS, false,
        () => this.queuePlusAction(() => this.attach('file')))
      this.plusMenuRow($r('sys.symbol.pencil_tip'), t('画板'), 'plus-menu-drawing',
        this.canAttach() && this.thread.attachments.length < MAX_MESSAGE_ATTACHMENTS, false,
        () => this.queuePlusAction(() => this.openDrawing()))
      Divider().strokeWidth(0.5).color($r('app.color.divider')).margin({ left: 10, right: 10, top: 4, bottom: 4 })
      this.plusMenuRow($r('sys.symbol.folder'), t('工作区'), 'plus-menu-workspace', !this.app.busy, true,
        () => { this.showPlusMenu = false; this.onFiles(); })
      Divider().strokeWidth(0.5).color($r('app.color.divider')).margin({ left: 10, right: 10, top: 4, bottom: 4 })
      this.plusMenuRow($r('sys.symbol.link'), t('引用其他会话'), 'plus-menu-reference',
        this.canAttach() && this.thread.references.length < MAX_THREAD_REFERENCES, false, () => this.queuePlusAction(() => this.addThreadReference()))
      if (!this.desktop || this.thread.attachments.length >= MAX_MESSAGE_ATTACHMENTS) {
        Text(this.thread.attachments.length >= MAX_MESSAGE_ATTACHMENTS ? t('已达到每条消息 {0} 个附件的上限', [MAX_MESSAGE_ATTACHMENTS]) :
          t('每条消息最多 {0} 个附件。', [MAX_MESSAGE_ATTACHMENTS]))
          .fontFamily(this.appearance.fontFamily).fontSize(11).lineHeight(16).fontColor($r('app.color.text_tertiary'))
          .width('100%').padding({ left: 10, right: 10, top: 6, bottom: 8 })
      }
    }.width('100%')
  }

  @Builder
  plusMenu() {
    Scroll() {
      this.plusRootPane()
    }.width(this.desktop ? 268 : 320).constraintSize({ maxHeight: this.popupHeightLimit(this.plusButtonTop, 480) })
      .scrollBar(BarState.Auto).edgeEffect(this.desktop ? EdgeEffect.None : EdgeEffect.Spring)
      .align(Alignment.Top).padding(this.desktop ? 6 : 4).borderRadius(this.desktop ? 16 : 20).clip(true)
      .onDisAppear(() => this.finishPlusAction())
  }

  @Builder
  plusSheet() {
    Column({ space: Space.md }) {
      Row({ space: 10 }) {
        this.plusTile($r('sys.symbol.picture'), $r('app.color.model_image_ink'), t("图片"), 'attach-photo',
          this.canAttach() && this.thread.attachments.length < MAX_MESSAGE_ATTACHMENTS, () => this.queuePlusAction(() => this.attach('photo')))
        this.plusTile($r('sys.symbol.camera'), this.appearance.accent, t('拍照'), 'attach-camera',
          this.canAttach() && this.thread.attachments.length < MAX_MESSAGE_ATTACHMENTS, () => this.queuePlusAction(() => this.attach('camera')))
        this.plusTile($r('sys.symbol.doc_text'), $r('app.color.model_text_ink'), t("文件"), 'attach-text',
          this.canAttach() && this.thread.attachments.length < MAX_MESSAGE_ATTACHMENTS, () => this.queuePlusAction(() => this.attach('file')))
      }.width('100%').alignItems(VerticalAlign.Top)
        .transition(this.appearance.effectStrength > 0 ? TransitionEffect.asymmetric(Motion.rise(0, 6), TransitionEffect.IDENTITY) : TransitionEffect.IDENTITY)
      Row({ space: 10 }) {
        this.plusTile($r('sys.symbol.pencil_tip'), $r('app.color.warning'), t('手绘'), 'attach-drawing',
          this.canAttach() && this.thread.attachments.length < MAX_MESSAGE_ATTACHMENTS, () => this.queuePlusAction(() => this.openDrawing()))
        this.plusTile($r('sys.symbol.folder'), $r('app.color.model_text_ink'), t("工作区"), 'open-workspace', !this.app.busy,
          () => { this.showPlus = false; this.onFiles(); })
        this.plusTile($r('sys.symbol.link'), this.appearance.accent, t('引用对话'), 'add-thread-reference',
          this.canAttach() && this.thread.references.length < MAX_THREAD_REFERENCES, () => this.queuePlusAction(() => this.addThreadReference()))
      }.width('100%').alignItems(VerticalAlign.Top)
        .transition(this.appearance.effectStrength > 0 ? TransitionEffect.asymmetric(Motion.rise(1, 8), TransitionEffect.IDENTITY) : TransitionEffect.IDENTITY)
      Text(this.thread.attachments.length >= MAX_MESSAGE_ATTACHMENTS ? t('已达到每条消息 {0} 个附件的上限', [MAX_MESSAGE_ATTACHMENTS]) : t('每条消息最多 {0} 个附件。', [MAX_MESSAGE_ATTACHMENTS])).fontFamily(this.appearance.fontFamily)
        .fontSize(Font.caption).fontColor($r('app.color.text_tertiary')).width('100%').textAlign(TextAlign.Center)
      if (this.devicesOnline) {
        Button(t('在其他设备执行')).attributeModifier(Btn.tonal).width('100%').enabled(this.canRouteText())
          .onClick(() => this.queuePlusAction(() => this.onDeviceGroup(this.app.draft)))
      }
    }.width('100%').padding({ left: Space.page, right: Space.page, top: Space.sm, bottom: Space.xl })
  }

  @Builder
  attachmentThumbnail(item: Attachment, size: number, radius: number) {
    Stack() {
      if (item.mime === 'image/jpeg') {
        Image('file://' + Attachments.path(item)).width('100%').height('100%').objectFit(ImageFit.Cover)
      } else {
        SymbolGlyph(filePreviewIcon(item.name)).fontSize(size < 32 ? 14 : 20).fontColor([this.appearance.accent]).accessibilityLevel('no')
      }
    }.width(size).height(size).borderRadius(radius).clip(true).backgroundColor($r('app.color.surface_variant'))
  }

  private regularAttachments(): Attachment[] { return this.thread.attachments.filter((item) => !item.browserAnnotation); }

  @Builder
  browserAnnotations(items: Attachment[], threadId: string) {
    Column() {
      Scroll() {
        Column({ space: Space.xs }) {
          ForEach(items, (item: Attachment) => {
            BrowserAnnotationCard({ item: item, editable: true, disabled: !this.app.canQueueInput || this.importing,
              onPreview: () => this.previewAttachment(item),
              onChange: (note?: string) => this.app.editBrowserAnnotation(threadId, item.id, note) })
          }, (item: Attachment) => item.id + ':' + item.browserAnnotation?.note)
        }.width('100%').onAreaChange((_previous: Area, area: Area) => {
          const height = Math.min(180, Number(area.height));
          if (height !== this.browserAnnotationHeight) { this.browserAnnotationHeight = height; }
        })
      }.width('100%').height(this.showBrowserAnnotations ? this.browserAnnotationHeight : 0)
        .margin({ bottom: this.showBrowserAnnotations ? Space.xs : 0 }).clip(true).scrollBar(BarState.Auto)
        .opacity(this.showBrowserAnnotations ? 1 : 0).enabled(this.showBrowserAnnotations)
        .accessibilityLevel(this.showBrowserAnnotations ? 'auto' : 'no-hide-descendants')
      Button({ type: ButtonType.Normal }) {
        Row({ space: Space.xs }) {
          Text(t('{0} 条网页批注', [items.length])).fontFamily(this.appearance.fontFamily)
            .fontSize(Font.small).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
          chevronGlyph({ pointing: 'down', tint: $r('app.color.text_secondary'), angle: this.showBrowserAnnotations ? 0 : 180 })
        }
      }.id('draft-browser-annotations').attributeModifier(Btn.tonalSmall)
        .accessibilityText((this.showBrowserAnnotations ? t('收起') : t('展开')) + ' ' + t('{0} 条网页批注', [items.length]))
        .onClick(() => {
          this.getUIContext().animateTo({ duration: this.appearance.effectStrength === 0 ? 0 :
            this.desktop ? Motion.desktop : Motion.medium, curve: Motion.standard }, () => {
            this.showBrowserAnnotations = !this.showBrowserAnnotations;
          });
        })
    }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 4, bottom: 4 }).clip(true)
  }

  @Builder
  singleAttachment(item: Attachment) {
    Stack({ alignContent: Alignment.TopEnd }) {
      if (item.mime === 'image/jpeg') {
        Button({ type: ButtonType.Normal }) {
          this.attachmentThumbnail(item, 64, Radius.md)
        }.id('preview-draft-attachment').width(64).height(64).borderRadius(Radius.md).padding(0)
          .backgroundColor(Color.Transparent).accessibilityText(item.name).onClick(() => this.previewAttachment(item))
      } else {
        Column({ space: 2 }) {
          SymbolGlyph(filePreviewIcon(item.name)).fontSize(18).fontColor([this.appearance.accent]).accessibilityLevel('no')
          Text(item.name).fontFamily(this.appearance.fontFamily).fontSize(11).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor($r('app.color.text_primary'))
          Text(fileSize(item.size)).fontFamily(this.appearance.fontFamily).fontSize(10).fontColor($r('app.color.text_tertiary'))
        }.width(112).height(64).padding({ left: 10, right: 14, top: 8, bottom: 8 })
          .alignItems(HorizontalAlign.Start).borderRadius(Radius.md).backgroundColor($r('app.color.surface_variant'))
      }
      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.xmark')).fontSize(16).fontColor([Color.White]).accessibilityLevel('no')
      }.id('remove-attachment-' + item.id).width(20).height(20).padding(0).backgroundColor('#99000000')
        .margin({ top: 4, right: 4 }).accessibilityText(t('移除 ') + item.name)
        .bindTips(t('移除 ') + item.name, { appearingTime: 550 })
        .hitTestBehavior(HitTestMode.Block).responseRegion({ x: -20, y: -4, width: 44, height: 44 })
        .enabled(this.canAttach()).onClick(() => this.removeAttachment(item.id))
    }.enabled(!this.app.busy)
  }

  @Builder
  attachmentFolder() {
    Button({ type: ButtonType.Normal }) {
      Stack({ alignContent: Alignment.TopStart }) {
        Stack({ alignContent: Alignment.TopStart }) {
          Row().width(37).height(17).borderRadius(8).backgroundColor(this.appearance.accentContainer)
            .position({ x: 5, y: 10 })
          Row().width(94).height(48).borderRadius(11).backgroundColor(this.appearance.accentContainer)
            .position({ x: 5, y: 16 })
          Row().width(86).height(28).borderRadius(8)
            .linearGradient({ direction: GradientDirection.Bottom, colors: [
              [this.appearance.accentOutline, 0], [this.appearance.accentContainer, 1]
            ] }).position({ x: 9, y: 20 })
        }.width('100%').height('100%').translate({ y: this.showAttachments ? -3 * this.appearance.effectStrength : 0 })
          .animation(this.appearance.effectStrength > 0 ? { duration: Motion.medium, curve: Motion.standard } : null)
        ForEach(this.regularAttachments().slice(0, 3), (item: Attachment, index: number) => {
          Stack() {
            this.attachmentThumbnail(item, 25, 4)
          }.width(29).height(29).borderRadius(6).backgroundColor($r('app.color.surface'))
            .border({ width: 0.5, color: $r('app.color.divider') })
            .shadow({ radius: 3, color: '#20000000', offsetY: 2 })
            .position({ x: 17 + index * 20, y: index === 1 ? 5 : 10 })
            .translate({ x: this.showAttachments ? (index - 1) * 4 * this.appearance.effectStrength : 0,
              y: this.showAttachments ? -14 * this.appearance.effectStrength : 0 })
            .rotate({ angle: (index - 1) * (this.showAttachments ? 8 + 6 * this.appearance.effectStrength : 8) })
            .opacity(this.showAttachments ? 0 : 1)
            .animation(this.appearance.effectStrength > 0 ? { duration: Motion.fast,
              delay: this.appearance.effectStrength > 0.35 ? (this.showAttachments ? index * 12 : 48) : 0, curve: Motion.standard } : null)
        }, (item: Attachment, index: number) => item.id + ':' + index)
        Row({ space: 6 }) {
          Text(t('附件')).fontFamily(this.appearance.fontFamily).fontSize(Font.caption).fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text(String(this.regularAttachments().length)).fontFamily(this.appearance.fontFamily).fontSize(11)
            .fontColor(this.appearance.onAccentContainer).padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .borderRadius(9).backgroundColor(this.appearance.accentTint)
        }.width('100%').height(37).padding({ left: 11, right: 9 }).borderRadius(Radius.md)
          .linearGradient({ direction: GradientDirection.Bottom, colors: [
            [$r('app.color.surface'), 0], [$r('app.color.surface_variant'), 1]
          ] }).border({ width: 0.5, color: $r('app.color.divider') })
          .shadow({ radius: 7, color: '#21000000', offsetY: 3 })
          .position({ x: 0, y: 29 })
          .rotate({ x: 1, y: 0, z: 0, angle: this.showAttachments ? -6 - 25 * this.appearance.effectStrength : -6, centerY: '100%' })
          .animation(this.appearance.effectStrength > 0 ? { duration: Motion.medium, curve: ATTACHMENT_FLAP_SPRING } : null)
      }.width('100%').height('100%').accessibilityLevel('no-hide-descendants')
    }.id('draft-attachment-folder').width(ATTACHMENT_FOLDER_WIDTH).height(ATTACHMENT_FOLDER_HEIGHT).padding(0)
      .borderRadius(Radius.md)
      .backgroundColor(Color.Transparent).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
      .accessibilityText(t('附件') + ' · ' + t('{0} 项', [this.regularAttachments().length]))
      .enabled(!this.app.busy)
      .onAreaChange((_old: Area, area: Area) => {
        this.attachmentFolderLeft = Number(area.globalPosition.x);
        this.attachmentFolderTop = Number(area.globalPosition.y);
      })
      .onClick(() => {
        this.getUIContext().getFocusController().clearFocus();
        this.showAttachments = !this.showAttachments;
      })
      .bindPopup(this.showAttachments, { builder: this.attachmentPopup, placement: Placement.TopLeft,
        targetSpace: 0, offset: { x: 0, y: 5 }, avoidTarget: AvoidanceMode.AVOID_AROUND_TARGET, enableArrow: false,
        popupColor: Color.Transparent, backgroundBlurStyle: BlurStyle.NONE, shadow: { radius: 0, color: Color.Transparent },
        radius: 0, autoCancel: true, mask: true, focusable: true, followTransformOfTarget: true,
        transition: this.attachmentPopupMotion(),
        onStateChange: (event) => { if (!event.isVisible) { this.showAttachments = false; } } })
  }

  private attachmentPopupMotion(): TransitionEffect {
    if (!this.appearance.effectStrength) { return TransitionEffect.IDENTITY; }
    if (this.appearance.effectStrength <= 0.35) {
      return TransitionEffect.OPACITY.animation({ duration: Motion.fast, curve: Motion.standard });
    }
    // The native popup runs its transition in window coordinates.
    const centerX = this.attachmentFolderLeft + ATTACHMENT_FOLDER_WIDTH / 2;
    const centerY = this.attachmentFolderTop + 16;
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.30, y: 0.30, centerX, centerY }))
        .animation({ duration: 280, curve: Motion.enter }),
      TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.28, y: 0.28, centerX, centerY }))
        .animation({ duration: 175, curve: Curve.EaseIn }))
  }

  private floatingAttachmentMotion(index: number): TransitionEffect {
    if (this.appearance.effectStrength <= 0.35) { return TransitionEffect.IDENTITY; }
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.combine(TransitionEffect.translate({ x: index % 2 === 0 ? 5 : -14, y: 22 }))
        .combine(TransitionEffect.rotate({ angle: index % 2 === 0 ? -5 : 5, centerY: '100%' }))
        .animation({ duration: 240, delay: Math.min(index, 4) * 25, curve: Motion.enter }),
      TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.94, y: 0.94 }))
        .animation({ duration: Motion.fast, curve: Motion.standard }))
  }

  @Builder
  floatingAttachment(item: Attachment, index: number) {
    Row({ space: 6 }) {
      if (item.mime === 'image/jpeg') {
        Button({ type: ButtonType.Normal }) {
          this.attachmentThumbnail(item, 32, Radius.sm)
        }.id('preview-attachment-' + item.id).width(36).height(44).padding(0).borderRadius(Radius.sm)
          .backgroundColor(Color.Transparent).accessibilityText(item.name).onClick(() => this.previewAttachment(item))
      } else {
        this.attachmentThumbnail(item, 32, Radius.sm)
      }
      Column({ space: 1 }) {
        Text(item.name).fontFamily(this.appearance.fontFamily).fontSize(Font.caption).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary')).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(fileSize(item.size)).fontFamily(this.appearance.fontFamily).fontSize(10)
          .fontColor($r('app.color.text_secondary'))
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      IconButton({ icon: $r('sys.symbol.xmark'), label: t('移除 ') + item.name, compId: 'remove-attachment-' + item.id,
        iconSize: 15, fill: '#00000000', tint: $r('app.color.text_secondary'), disabled: !this.canAttach(),
        onTap: () => this.removeAttachment(item.id) })
    }.width(this.panelWidth >= 330 ? 'calc(50% - 4vp)' : '100%').constraintSize({ minHeight: 48 })
      .padding({ left: 8, right: 2, top: 2, bottom: 2 }).backgroundColor($r('app.color.surface')).borderRadius(24)
      .border({ width: 0.5, color: $r('app.color.divider') }).shadow({ radius: 12, color: '#1A000000', offsetY: 4 })
      .rotate({ angle: index % 2 === 0 ? -1.5 : 1.5 })
      .transition(this.floatingAttachmentMotion(index))
  }

  @Builder
  attachmentPopup() {
    Scroll() {
      Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(10) } }) {
        ForEach(this.regularAttachments(), (item: Attachment, index: number) => {
          this.floatingAttachment(item, index)
        }, (item: Attachment) => item.id)
      }.width('100%').padding({ left: 8, right: 8, top: 10, bottom: 12 })
    }.id('draft-attachment-popup').width(Math.min(340, this.panelWidth - 36))
      .constraintSize({ maxHeight: this.popupHeightLimit(this.attachmentFolderTop, 326) })
      .scrollBar(BarState.Auto).align(Alignment.Top)
  }

  private attachmentCellWidth(): Length {
    if (this.panelWidth < 408) { return '100%'; }
    return this.panelWidth < 622 ? 'calc(50% - 3vp)' : 'calc(33.33% - 4vp)';
  }

  private attachmentDetail(item: Attachment): string {
    const size = fileSize(item.size);
    if (this.panelWidth >= 408) { return size; }
    const items = this.regularAttachments();
    const index = items.findIndex((attachment) => attachment.id === item.id);
    return items.length > 1 && index >= 0 ? size + '   ·   ' + (index + 1) + ' / ' + items.length : size;
  }

  @Builder
  desktopAttachment(item: Attachment) {
    Row({ space: 4 }) {
      Row({ space: 8 }) {
        this.attachmentThumbnail(item, 30, 7)
        Column({ space: 1 }) {
          Text(item.name).fontFamily(this.appearance.fontFamily).fontSize(13).fontColor($r('app.color.text_primary'))
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).ellipsisMode(EllipsisMode.CENTER)
          Text(this.attachmentDetail(item))
            .fontFamily(this.appearance.fontFamily).fontSize(11).fontColor($r('app.color.text_secondary')).maxLines(1)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      }.layoutWeight(1).height(38).padding({ left: 4 }).borderRadius(8)
        .bindTips(item.name, { appearingTime: 500 }).accessibilityGroup(true).accessibilityText(item.name + ' · ' + fileSize(item.size))
        .focusable(item.mime === 'image/jpeg').focusOnTouch(false)
        .hoverEffect(item.mime === 'image/jpeg' ? HoverEffect.Highlight : HoverEffect.None)
        .onClick(item.mime === 'image/jpeg' ? () => this.previewAttachment(item) : undefined)
      IconButton({ icon: $r('sys.symbol.xmark'), label: t('移除 ') + item.name, compId: 'remove-attachment-' + item.id,
        ghost: true, diameter: 28, iconSize: 14, tint: $r('app.color.text_secondary'), disabled: !this.canAttach(),
        onTap: () => this.removeAttachment(item.id) })
    }.id('draft-attachment-' + item.id).width(this.attachmentCellWidth())
      .height(44).padding({ left: 3, right: 5 }).borderRadius(Radius.sm)
      .backgroundColor($r('app.color.surface')).border({ width: 0.5, color: $r('app.color.divider') })
      .transition(this.controlMenuMotion() || TransitionEffect.IDENTITY)
  }

  @Builder
  desktopAttachments() {
    Scroll() {
      Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(6) } }) {
        // Read the observed thread in the ForEach update, not a builder snapshot from the first render.
        ForEach(this.regularAttachments(), (item: Attachment) => {
          this.desktopAttachment(item)
        }, (item: Attachment) => item.id)
        if (this.importing) {
          Column() { ShuffleLoader({ diameter: 20, label: t('等待中') }) }
            .width(44).height(44).justifyContent(FlexAlign.Center).borderRadius(Radius.sm)
            .backgroundColor($r('app.color.surface_variant'))
        }
      }.width('100%').padding({ left: 2, right: 6, top: 2, bottom: 2 })
    }.id('draft-attachments').width('100%').constraintSize({ maxHeight: this.panelHeight >= 520 ? 98 : 48 })
      .margin({ top: Space.sm }).padding({ left: 10, right: 6 }).scrollBar(BarState.On).edgeEffect(EdgeEffect.None)
      .scrollSnap({ snapAlign: ScrollSnapAlign.START, snapPagination: 50 })
  }

  @Builder
  attachmentStrip() {
    Column() {
      if (this.desktop && (this.regularAttachments().length > 0 || this.importing)) {
        this.desktopAttachments()
      } else if (this.regularAttachments().length > 0 || this.importing) {
        Row({ space: Space.sm }) {
          if (this.regularAttachments().length > 1 || (this.regularAttachments().length === 1 && this.showAttachments)) {
            this.attachmentFolder()
          } else if (this.regularAttachments().length === 1) {
            this.singleAttachment(this.regularAttachments()[0])
          }
          if (this.importing) {
            Column() { ShuffleLoader({ diameter: 24, label: t('等待中') }) }
              .width(64).height(64).justifyContent(FlexAlign.Center).borderRadius(Radius.md)
              .backgroundColor($r('app.color.surface_variant')).transition(Motion.loadingExit)
          }
        }.width('100%').padding({ left: Space.md, top: Space.sm })
      }
    }.width('100%')
  }

  @Builder
  imageViewer() {
    ImageViewer({ source: 'file://' + this.previewPath, onClose: () => { this.previewing = false; } })
  }

  private commandSuggested(command: string): boolean {
    const draft = this.app.draft.trim().toLowerCase();
    return !this.speechActive() && !this.app.busy && !this.thread.archived && this.app.saveError.length === 0 && draft.startsWith('/') && command.startsWith(draft);
  }
  private referenceSuggested(): boolean {
    return this.canAttach() && this.thread.references.length < MAX_THREAD_REFERENCES && !this.skillSuggested() && referenceQuery(this.app.draft) !== undefined;
  }
  private currentSkillQuery(): SkillQuery | undefined {
    if (this.composerSelectionStart !== this.composerSelectionEnd) { return undefined; }
    return skillQuery(this.app.draft, this.composerSelectionEnd < 0 ? this.app.draft.length : this.composerSelectionEnd);
  }
  private skillSuggested(): boolean {
    return !this.voiceMode && !this.speechActive() && !this.app.busy && !this.thread.archived &&
      this.app.saveError.length === 0 && this.currentSkillQuery() !== undefined;
  }
  private skillMatches(): SkillData[] {
    return matchingSkills(this.app.extensions.skills, this.currentSkillQuery()?.text || '');
  }
  private selectSkill(name: string): void {
    const query = this.currentSkillQuery();
    if (!this.skillSuggested() || !query) { return; }
    const applied = this.app.useSkill(name, query, (message: string) => {
      showNotice(this.getUIContext(), { message: message, systemMaterial: this.appearance.surface });
    });
    if (applied) { this.focusDraftRequested(); }
  }
  private referenceMatches(existenceOnly: boolean = false): ThreadViewModel[] {
    return matchingReferences(this.app.threads, this.thread, referenceQuery(this.app.draft) || '', existenceOnly);
  }

  private completionCount(existenceOnly: boolean = false): number {
    if (this.skillSuggested()) { return this.skillMatches().length; }
    if (this.referenceSuggested()) { return this.referenceMatches(existenceOnly).length; }
    return Number(this.commandSuggested('/compact'));
  }

  private completionKey(event: KeyEvent): boolean {
    if (!this.commandSearch || event.type !== KeyType.Down || this.composerHasPreview ||
      this.completionDismissed === this.app.draft || event.getModifierKeyState?.(['Alt']) ||
      event.getModifierKeyState?.(['Ctrl']) || event.getModifierKeyState?.(['Shift']) || event.metaKey) { return false; }
    if (event.keyCode === KeyCode.KEYCODE_ESCAPE && (this.skillSuggested() || this.referenceSuggested() ||
      this.commandSuggested('/compact'))) {
      this.completionDismissed = this.app.draft;
      return true;
    }
    if (event.keyCode !== KeyCode.KEYCODE_DPAD_DOWN && event.keyCode !== KeyCode.KEYCODE_DPAD_UP) { return false; }
    const count = this.completionCount();
    if (!count) { return false; }
    this.completionIndex = (this.completionIndex + (event.keyCode === KeyCode.KEYCODE_DPAD_DOWN ? 1 : count - 1)) % count;
    if (this.skillSuggested()) { this.skillScroller.scrollToIndex(this.completionIndex, false, ScrollAlign.AUTO); }
    else if (this.referenceSuggested()) { this.referenceScroller.scrollToIndex(this.completionIndex, false, ScrollAlign.AUTO); }
    return true;
  }

  private editorActive(threadId: string): boolean {
    return this.composerMounted && this.thread.id === threadId && this.app.active.id === threadId && !this.voiceMode &&
      !this.shortcutsCovered && (this.remoteSession || (this.chatShortcutsAvailable() && this.speechEnabled));
  }

  private canCompleteDraft(): boolean {
    return !this.remoteSession && this.commandSearch && this.completionDismissed !== this.app.draft;
  }

  private draftEnterType(): EnterKeyType {
    if (this.canCompleteDraft() && this.completionCount(true)) {
      return EnterKeyType.Go;
    }
    return this.desktop && this.enterToSend && !this.app.generating ? EnterKeyType.Send : EnterKeyType.NEW_LINE;
  }

  private editorKey(threadId: string, event: KeyEvent, phase: 'beforeIme' | 'afterIme'): boolean {
    if (event.type !== KeyType.Down) { return false; }
    if (event.keyCode !== KeyCode.KEYCODE_ENTER && event.keyCode !== KeyCode.KEYCODE_NUMPAD_ENTER) {
      return phase === 'afterIme' && !this.remoteSession && (event.keyCode === KeyCode.KEYCODE_ESCAPE ||
        event.keyCode === KeyCode.KEYCODE_DPAD_UP || event.keyCode === KeyCode.KEYCODE_DPAD_DOWN) &&
        this.editorActive(threadId) && this.completionKey(event);
    }
    if ((phase === 'afterIme' && !(this.desktop && this.enterToSend)) || !this.editorActive(threadId)) { return false; }
    return handleDraftEnter(event, this.composerController, this.composerHasPreview, () => {
      if (!this.app.generating && this.canSend()) { this.send(); }
    }, phase);
  }

  private submitDraft(threadId: string, action: EnterKeyType, event?: SubmitEvent): void {
    event?.keepEditableState();
    if (!this.editorActive(threadId) || this.composerHasPreview || (event && event.text !== this.app.draft)) { return; }
    if (action === EnterKeyType.Send && this.draftEnterType() === action && this.canSend()) { this.send(); }
    if (action !== EnterKeyType.Go || !this.canCompleteDraft()) { return; }
    if (this.skillSuggested()) {
      const skills = this.skillMatches();
      if (skills.length) { this.selectSkill(skills[Math.min(this.completionIndex, skills.length - 1)].name); }
    } else if (this.referenceSuggested()) {
      const threads = this.referenceMatches();
      if (threads.length) { this.app.referenceThread(threads[Math.min(this.completionIndex, threads.length - 1)].id); }
    } else if (this.commandSuggested('/compact')) {
      this.app.setDraft('/compact'); this.send();
    }
  }

  private closeSuggestions(): void {
    this.completionIndex = 0;
    if (this.app.draft === '@' || this.app.draft === '$') {
      this.app.setDraft('');
    } else {
      this.completionDismissed = this.app.draft;
    }
  }

  @Builder
  suggestionHeader(label: string, market: boolean = false) {
    Row() {
      Text(label).fontFamily(this.appearance.fontFamily).fontSize(13).fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_secondary')).layoutWeight(1)
      if (market && this.onSkillMarket) {
        Button(this.currentSkillQuery()?.text ? t('在 SkillHub 搜索') : t('技能市场')).id('open-skill-market')
          .fontFamily(this.appearance.fontFamily).fontSize(13).fontColor(this.appearance.accent)
          .height(36).backgroundColor(Color.Transparent).padding({ left: 8, right: 8 }).focusOnTouch(false)
          .onClick(() => {
            const query = this.currentSkillQuery();
            if (!query || !this.skillSuggested()) { return; }
            this.closeSuggestions();
            this.getUIContext().getFocusController().clearFocus();
            this.onSkillMarket?.(query);
          })
      }
      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.xmark')).fontSize(13).fontColor([$r('app.color.text_secondary')])
      }.id('close-suggestions').width(36).height(36).padding(0).backgroundColor(Color.Transparent)
        .accessibilityText(t('关闭')).focusOnTouch(false).onClick(() => this.closeSuggestions())
    }.width('100%').padding({ left: 12, right: 2 })
  }

  @Builder
  skillSuggestions() {
    Column() {
      this.suggestionHeader(t('技能'), true)
      List({ scroller: this.skillScroller }) {
        ForEach(suggestionRows(this.skillMatches()), (skill: SkillData | undefined, index: number) => {
          ListItem() {
            if (skill) {
              Row({ space: 8 }) {
                skillIcon({ appearance: this.appearance, category: skillArtwork(skill), diameter: 34 })
                Column({ space: 2 }) {
                  Row({ space: 6 }) {
                    Row() {
                      skillResultText({ appearance: this.appearance, content: skillDisplayName(skill),
                        query: this.currentSkillQuery()?.text || '', title: true, compact: true })
                    }.layoutWeight(1)
                    if (skill.manualOnly || skill.source?.alias) {
                      Text(skill.source?.alias || t('仅手动调用')).fontFamily(this.appearance.fontFamily).fontSize(11)
                        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor(this.appearance.accent)
                        .constraintSize({ maxWidth: '40%' })
                    }
                  }
                  skillResultText({ appearance: this.appearance, content: skillDescription(skill),
                    query: this.currentSkillQuery()?.text || '', compact: true })
                }.layoutWeight(1).alignItems(HorizontalAlign.Start)
              }.id('mention-skill-' + skill.name).constraintSize({ minHeight: 56 }).accessibilityGroup(true).width('100%').padding({ left: 12, right: 12 })
                .borderRadius(Radius.md).hoverEffect(HoverEffect.Highlight)
                .backgroundColor(this.commandSearch && index === this.completionIndex ? $r('app.color.selection') : Color.Transparent)
                .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
                .focusOnTouch(false).onClick(() => this.selectSkill(skill.name))
            } else {
              Text(t('没有匹配的已启用技能')).fontFamily(this.appearance.fontFamily).fontSize(13)
                .fontColor($r('app.color.text_tertiary')).padding(12)
            }
          }
        }, (skill: SkillData | undefined, index: number) => index + ':' + (skill?.name || ''))
      }.width('100%').constraintSize({ maxHeight: 176 }).scrollBar(BarState.Auto)
    }.id('skill-suggestions').width('100%').alignItems(HorizontalAlign.Start)
      .padding({ left: 4, right: 4, bottom: 4 })
      .borderRadius(Radius.lg).backgroundColor($r('app.color.surface'))
      .border({ width: 0.5, color: $r('app.color.divider') })
      .transition(this.appearance.effectStrength > 0 ? TransitionEffect.asymmetric(Motion.rise(0, 6), TransitionEffect.IDENTITY) : TransitionEffect.IDENTITY)
  }

  @Builder
  referenceSuggestions() {
    Column() {
      this.suggestionHeader(t('引用对话'))
      List({ scroller: this.referenceScroller }) {
        ForEach(suggestionRows(this.referenceMatches()), (item: ThreadViewModel | undefined, index: number) => {
          ListItem() {
            if (item) {
              Row({ space: 8 }) {
                SymbolGlyph(item.projectId ? $r('sys.symbol.folder') : $r('sys.symbol.ellipsis_message'))
                  .fontSize(16).fontColor([item.projectId ? $r('app.color.model_text_ink') : this.appearance.accent])
                Text(item.displayTitle).fontFamily(this.appearance.fontFamily).fontSize(14).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                  .fontColor($r('app.color.text_primary')).layoutWeight(1)
                if (item.projectId) {
                  Text(this.app.projects.find((project: ProjectData) => project.id === item.projectId)?.name || '')
                    .fontFamily(this.appearance.fontFamily).fontSize(11).fontColor($r('app.color.model_text_ink'))
                    .constraintSize({ maxWidth: '23%' }).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                Text(item.archived ? t('已归档') : shortTime(item.updatedAt)).fontFamily(this.appearance.fontFamily)
                  .fontSize(11).fontColor($r('app.color.text_secondary')).maxLines(1)
              }.id('mention-thread-' + item.id).height(44).width('100%').padding({ left: 12, right: 12 })
                .borderRadius(Radius.md).hoverEffect(HoverEffect.Highlight)
                .backgroundColor(this.commandSearch && index === this.completionIndex ? $r('app.color.selection') : Color.Transparent)
                .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
                .onClick(() => { this.app.referenceThread(item.id); })
            } else {
              Text(t('没有可引用的匹配会话')).fontFamily(this.appearance.fontFamily).fontSize(13).fontColor($r('app.color.text_tertiary')).padding(12)
            }
          }
        }, (item: ThreadViewModel | undefined, index: number) => index + ':' + (item?.id || ''))
      }.width('100%').constraintSize({ maxHeight: 176 }).scrollBar(BarState.Auto)
    }.id('reference-suggestions').width('100%').alignItems(HorizontalAlign.Start)
      .padding({ left: 4, right: 4, bottom: 4 })
      .borderRadius(Radius.lg).backgroundColor($r('app.color.surface'))
      .border({ width: 0.5, color: $r('app.color.divider') })
      .transition(this.appearance.effectStrength > 0 ? TransitionEffect.asymmetric(Motion.rise(0, 6), TransitionEffect.IDENTITY) : TransitionEffect.IDENTITY)
  }

  @Builder
  compactSuggestion() {
    Row({ space: Space.md }) {
      iconBadge({ appearance: this.appearance, icon: $r('sys.symbol.doc_text'), diameter: 36 })
      Column({ space: 2 }) {
        Text('/compact').fontSize(14).fontWeight(FontWeight.Medium).fontFamily('monospace').fontColor($r('app.color.text_primary'))
        Text(t('压缩较早对话，保留完整记录')).fontFamily(this.appearance.fontFamily).fontSize(12).fontColor($r('app.color.text_secondary'))
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
    }.id('slash-compact').width('100%').padding(12).borderRadius(Radius.lg)
    .backgroundColor(this.commandSearch && this.completionIndex === 0 ? $r('app.color.selection') : $r('app.color.surface'))
    .border({ width: 0.5, color: $r('app.color.divider') })
    .onClick(() => { this.app.setDraft('/compact'); this.send(); })
  }

  private selectedProvider(): ProviderProfile | undefined {
    return this.app.providerProfiles.find((item) => item.id === this.thread.modelRef?.providerId);
  }

  private canChooseModel(): boolean {
    return this.app.ready && !this.app.busy && !this.thread.archived && !this.app.saveError &&
      (!this.remoteSession || (this.app.canNavigate && !this.app.generating));
  }

  private hasEffortPage(): boolean {
    return !this.remoteSession && this.app.configured && (!this.desktop ||
      reasoningEfforts(this.selectedProvider()?.protocol || '', this.thread.modelRef?.modelId || '').length > 1);
  }

  private openModelList(): void {
    if (!this.desktop || !this.canChooseModel() || this.remoteSession || this.showModelMenu) { return; }
    this.showModelList = true;
    this.showModelMenu = true;
  }

  private toggleModelMenu(): void {
    if (!this.showModelMenu) { this.showModelList = !this.hasEffortPage(); }
    this.showModelMenu = !this.showModelMenu;
  }

  private leaveModelList(): void {
    if (this.hasEffortPage()) { this.setModelMenuPage(false); }
    else { this.showModelMenu = false; }
  }

  private modelMenuMotion(): TransitionEffect {
    if (this.appearance.effectStrength === 0) { return TransitionEffect.IDENTITY; }
    // Native popup transitions use window coordinates, including the trigger's actual width.
    const centerX = this.modelButtonCenterX;
    const centerY = this.modelButtonTop + COMPOSER_FOOTER_CONTROL_HEIGHT / 2;
    if (this.desktop || this.appearance.effectStrength <= 0.35) {
      const size = 1 - this.appearance.effectStrength * 0.045;
      return TransitionEffect.asymmetric(
        TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: size, y: size, centerX: centerX, centerY: centerY }))
          .animation({ duration: Motion.desktop, curve: Motion.enter }),
        TransitionEffect.OPACITY.animation({ duration: 90, curve: Motion.standard }));
    }
    const scale: ScaleOptions = { x: 0.44, y: 0.32, centerX: centerX, centerY: centerY };
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.combine(TransitionEffect.scale(scale)).animation({ curve: MODEL_MENU_EXPAND_SPRING }),
      TransitionEffect.OPACITY.combine(TransitionEffect.scale(scale)).animation({ curve: MODEL_MENU_COLLAPSE_SPRING }));
  }

  private setModelMenuPage(models: boolean): void {
    if (!this.showModelMenu || this.showModelList === models) { return; }
    if (this.appearance.effectStrength === 0) {
      this.showModelList = models;
      return;
    }
    this.getUIContext().animateTo(this.desktop || this.appearance.effectStrength <= 0.35 ?
      { duration: Motion.desktop, curve: Motion.standard } :
      { curve: models ? MODEL_MENU_EXPAND_SPRING : MODEL_MENU_COLLAPSE_SPRING },
      () => { this.showModelList = models; });
  }

  private modelMenuPageMotion(): TransitionEffect {
    if (this.appearance.effectStrength === 0) { return TransitionEffect.IDENTITY; }
    if (this.desktop || this.appearance.effectStrength <= 0.35) {
      return TransitionEffect.OPACITY.animation({ duration: Motion.desktop, curve: Motion.standard });
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.97, y: 0.92, centerX: '100%', centerY: '100%' }))
        .animation({ duration: Motion.fast, curve: Motion.enter }),
      TransitionEffect.OPACITY.animation({ duration: 100, curve: Motion.standard }));
  }

  @Builder
  modelMenu() {
    Column() {
      if (this.showModelList) {
        Column() {
          ModelPickerPanel({ app: this.app, thread: this.thread, remote: this.remoteSession, desktop: this.desktop,
            hasEffortPage: this.hasEffortPage(), onBack: () => this.leaveModelList(),
            onSettings: () => { this.showModelMenu = false; this.onSettings(); } })
        }.width('100%').height(this.modelMenuHeight()).transition(this.modelMenuPageMotion())
      } else {
        Column() {
          ReasoningEffortPicker({ value: this.thread.reasoningEffort, desktop: this.desktop,
            modelName: this.app.modelDisplayName(this.thread.modelRef),
            providerPreset: this.selectedProvider()?.presetId || '',
            selectionKey: JSON.stringify([this.thread.id, this.thread.modelRef?.providerId, this.thread.modelRef?.modelId]),
            efforts: reasoningEfforts(this.selectedProvider()?.protocol || '', this.thread.modelRef?.modelId || ''),
            busy: this.app.busy, disabled: this.thread.archived || this.app.saveError.length > 0,
            onChooseModel: () => this.setModelMenuPage(true),
            onSelect: (value: string): Promise<boolean> => this.app.setReasoningEffort(value) })
        }.width('100%').transition(this.modelMenuPageMotion())
      }
    }.width(Math.min(this.desktop ? 352 : 320, Math.max(240, this.panelWidth - 24)))
      .backgroundColor($r('app.color.surface')).borderRadius(this.desktop ? Radius.lg : 20).clip(true).renderFit(RenderFit.BOTTOM)
      .shadow({ radius: 12, color: '#1A000000', offsetY: 4 })
  }

  // Size the card to the catalog instead of reserving a full menu's height: two
  // models must not leave a blank half-screen, and a long catalog still scrolls.
  private modelMenuHeight(): number {
    const choices = this.app.modelChoices;
    const providerCount = new Set(choices.map((choice) => choice.providerId)).size;
    const height = choices.length === 0 ? 240 : Math.max(188, 82 + providerCount * 38 + choices.length * 54);
    return Math.min(this.popupHeightLimit(this.modelButtonTop, 380), height + (this.app.error.length > 0 ? 56 : 0));
  }

  private popupHeightLimit(anchorTop: number, maxHeight: number): number {
    // Global positions can include the area above the drawable content, such as a window title bar.
    return anchorTop > this.panelTop ? Math.min(maxHeight, Math.max(120, anchorTop - this.panelTop - 16)) : maxHeight;
  }

  private highestEffort(): boolean {
    return this.app.configured && !this.thread.archived && isHighestReasoningEffort(
      this.selectedProvider()?.protocol || '',
      this.thread.modelRef?.modelId || '', this.thread.reasoningEffort);
  }

  private composerFooterTouchRegion(): Rectangle {
    const height = this.workbench ? COMPOSER_FOOTER_CONTROL_HEIGHT : PHONE_COMPOSER_ACTION_SIZE;
    return { x: 0, y: (COMPOSER_FOOTER_CONTROL_HEIGHT - height) / 2, width: '100%', height: height };
  }

  @Builder
  modelButton() {
    Button({ type: ButtonType.Capsule }) {
      Row({ space: 6 }) {
        providerGlyph({ preset: this.selectedProvider()?.presetId || '', iconSize: 15 })
        Text(this.app.modelDisplayName(this.thread.modelRef) || t('选择模型')).fontFamily(this.appearance.fontFamily).fontSize(13).maxLines(1)
          .flexShrink(1).fontColor($r('app.color.text_primary')).textOverflow({ overflow: TextOverflow.Ellipsis })
        chevronGlyph({ pointing: 'down', subtle: true, tint: $r('app.color.text_secondary'), angle: this.showModelMenu ? 180 : 0,
          animation: { duration: this.appearance.effectStrength > 0 ? Motion.fast : 0, curve: Motion.standard } })
      }
    }.id('composer-model-picker').height(COMPOSER_FOOTER_CONTROL_HEIGHT)
      .responseRegion(this.composerFooterTouchRegion())
      .constraintSize({ minWidth: 64, maxWidth: Math.max(64, Math.min(220, this.panelWidth / 2)) })
      .padding({ left: 10, right: 8 }).backgroundColor(this.showModelMenu ? this.appearance.accentTint : $r('app.color.surface'))
      .border({ width: 0.5, color: $r('app.color.divider') }).focusOnTouch(false)
      .hoverEffect(HoverEffect.Highlight).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
      .enabled(this.canChooseModel())
      .bindTips(this.desktop && !this.remoteSession ? t('选择模型') + ' · Ctrl+Shift+M' : t('选择模型'), { appearingTime: 550 })
      .accessibilityText(this.thread.modelRef ? t('选择模型') + '：' + this.app.currentModelLabel : t('选择模型'))
      .onAreaChange((_previous: Area, current: Area) => {
        this.modelButtonTop = Number(current.globalPosition.y);
        this.modelButtonCenterX = Number(current.globalPosition.x) + Number(current.width) / 2;
      })
      .onClick(() => this.toggleModelMenu())
      .bindPopup(this.showModelMenu, { builder: this.modelMenu, placement: Placement.TopRight, targetSpace: 4,
        popupColor: Color.Transparent, backgroundBlurStyle: BlurStyle.NONE, shadow: { radius: 0, color: Color.Transparent },
        radius: this.desktop ? Radius.lg : 20, enableArrow: false, autoCancel: true, mask: false,
        focusable: this.desktop, followTransformOfTarget: true, transition: this.modelMenuMotion(),
        onStateChange: (event) => { if (!event.isVisible) { this.showModelMenu = false; } } })
  }

  private async applyToolApprovalMode(mode: ToolApprovalMode, threadId: string): Promise<void> {
    if (this.app.active.id !== threadId || mode === this.thread.toolApprovalMode) { return; }
    if (!await this.app.setToolApprovalMode(mode) && this.app.error) {
      showNotice(this.getUIContext(), { systemMaterial: this.appearance.surface, message: this.app.error });
    }
  }

  private selectToolApprovalMode(mode: ToolApprovalMode): void {
    this.showToolApprovalMode = false;
    if (mode === this.thread.toolApprovalMode) { return; }
    const threadId = this.thread.id;
    if (mode === 'ask') { this.applyToolApprovalMode(mode, threadId); return; }
    this.getUIContext().showAlertDialog({
      systemMaterial: this.appearance.surface, title: t('开启完全访问？'),
      message: t('此会话会直接执行已授权的操作，包括写入项目共享目录。只读模式和禁用的工具仍然生效。'),
      primaryButton: { value: t('取消'), action: () => {} },
      secondaryButton: { value: t('开启完全访问'), action: () => this.applyToolApprovalMode(mode, threadId) }
    });
  }

  @Builder
  toolApprovalOption(mode: ToolApprovalMode, description: string) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 12 }) {
        SymbolGlyph(mode === 'ask' ? $r('sys.symbol.lock') : $r('sys.symbol.checkmark_shield')).fontSize(18).width(20)
          .fontColor([$r('sys.color.icon_primary')]).accessibilityLevel('no')
        Column({ space: 4 }) {
          Text(toolApprovalModeName(mode)).fontFamily(this.appearance.fontFamily).fontSize(14)
            .fontWeight(FontWeight.Medium).fontColor($r('sys.color.font_primary'))
          Text(description).fontFamily(this.appearance.fontFamily).fontSize(12).lineHeight(17)
            .fontColor($r('sys.color.font_secondary'))
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        SymbolGlyph($r('sys.symbol.checkmark')).fontSize(16).width(18).fontColor([$r('sys.color.icon_primary')])
          .visibility(this.thread.toolApprovalMode === mode ? Visibility.Visible : Visibility.Hidden).accessibilityLevel('no')
      }.width('100%')
    }.id('tool-approval-' + mode).width('100%').constraintSize({ minHeight: 52 }).padding({ left: 12, right: 12, top: 10, bottom: 10 })
      .backgroundColor(Color.Transparent)
      .accessibilityText(toolApprovalModeName(mode) + '。' + description)
      .accessibilitySelected(this.thread.toolApprovalMode === mode)
      .onClick(() => this.selectToolApprovalMode(mode))
  }

  @Builder
  toolApprovalMenu() {
    Column() {
      materialMenuHeader(t('工具审批'))
      this.toolApprovalOption('ask', t('写入共享目录或调用需审批的工具前询问。'))
      this.toolApprovalOption('full', t('直接执行已授权的操作，包括写入共享目录。'))
    }.width(280).padding(8).alignItems(HorizontalAlign.Start)
  }

  @Builder
  toolApprovalButton() {
    Button({ type: ButtonType.Capsule }) {
      Row({ space: 5 }) {
        SymbolGlyph(this.thread.toolApprovalMode === 'full' ? $r('sys.symbol.checkmark_shield') : $r('sys.symbol.lock'))
          .fontSize(14).fontColor([this.thread.toolApprovalMode === 'full' ? this.appearance.accent : $r('app.color.text_secondary')])
          .accessibilityLevel('no')
        Text(toolApprovalModeName(this.thread.toolApprovalMode)).fontFamily(this.appearance.fontFamily)
          .fontSize(12).maxLines(1).fontColor($r('app.color.text_primary')).textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }.id('composer-tool-approval').height(COMPOSER_FOOTER_CONTROL_HEIGHT)
      .responseRegion(this.composerFooterTouchRegion()).constraintSize({ minWidth: this.workbench ? 36 : 44 })
      .padding({ left: 8, right: 8 }).focusOnTouch(false)
      .backgroundColor(Color.Transparent)
      .hoverEffect(HoverEffect.Highlight).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
      .enabled(this.app.ready && !this.app.busy && !this.thread.archived && this.app.saveError.length === 0 &&
        (!this.remoteSession || (this.app.canNavigate && !this.app.generating)))
      .accessibilityText(t('工具审批') + '：' + toolApprovalModeName(this.thread.toolApprovalMode))
      .bindTips(t('工具审批') + '：' + toolApprovalModeName(this.thread.toolApprovalMode), { appearingTime: 550 })
      .onClick(() => { this.showToolApprovalMode = !this.showToolApprovalMode; })
      .bindPopup(this.showToolApprovalMode, { builder: this.toolApprovalMenu, placement: Placement.Top,
        systemMaterial: this.appearance.menu, popupColor: $r('app.color.surface'), radius: this.desktop ? 16 : 20,
        enableArrow: false, autoCancel: true, mask: false, focusable: this.desktop, transition: this.controlMenuMotion(),
        onStateChange: (event) => { this.showToolApprovalMode = event.isVisible; } })
  }

  @Builder
  composerOptions() {
    Menu() {
      MenuItem({ content: t('工具范围'),
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.wrench_and_screwdriver')) }).id('composer-tool-scope-option')
        .enabled(this.app.ready && !this.app.busy && !this.thread.archived && this.app.saveError.length === 0)
        .onClick(this.onToolScope)
    }
  }

  @Builder
  composerOptionsButton() {
    Button({ type: ButtonType.Circle }) {
      SymbolGlyph($r('sys.symbol.ellipsis_circle')).fontSize(18).fontColor([$r('app.color.text_secondary')])
    }.id('composer-options').width(this.workbench ? 36 : PHONE_COMPOSER_ACTION_SIZE)
      .height(this.workbench ? 36 : PHONE_COMPOSER_ACTION_SIZE)
      .backgroundColor(Color.Transparent).accessibilityText(t('输入选项'))
      .hoverEffect(HoverEffect.Highlight).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
      .bindTips(t('输入选项'), { appearingTime: 550 })
      .bindMenu(this.composerOptions, { systemMaterial: this.appearance.menu, mask: false })
  }

  @Builder
  pendingInputActions() {
    Menu() {
      MenuItem({ content: t('追加') }).id('pc-steer-message').enabled(this.app.acceptingSteering)
        .onClick(() => this.app.enqueueInput('steer'))
      MenuItem({ content: t('排队') }).id('pc-queue-message').enabled(this.app.canQueueInput)
        .onClick(() => this.app.enqueueInput('followUp'))
    }
  }

  @Builder
  contextUsageButton() {
    Button({ type: ButtonType.Circle }) {
      Progress({ value: this.contextRatio() * 100, total: 100, type: ProgressType.Ring })
        .width(17).height(17).style({ strokeWidth: 1.5 })
        .color(this.contextRatio() >= 0.85 ? $r('app.color.danger') : this.appearance.accent)
        .backgroundColor($r('app.color.divider')).accessibilityLevel('no')
    }.id('context-usage').width(this.workbench ? 36 : 44).height(this.workbench ? 36 : 44)
      .padding(0).backgroundColor(Color.Transparent)
      .hoverEffect(HoverEffect.Highlight).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
      .focusOnTouch(false).accessibilityText(this.app.contextLabel)
      .onClick(() => {
        if (this.remoteSession || this.thread.historySize === undefined) { this.showContext = true; return; }
        const id = this.thread.id;
        this.app.loadContextStatistics(id).then(() => {
          if (this.thread.id === id) { this.showContext = true; }
        }).catch((error: Error) => { this.app.error = error.message; });
      })
      .bindSheet($$this.showContext, this.contextSheet(), { radius: Radius.sheet,
        title: { title: t('上下文') }, detents: [SheetSize.LARGE, SheetSize.MEDIUM],
        detentSelection: SheetSize.LARGE, preferType: this.workbench ? SheetType.CENTER : SheetType.BOTTOM,
        maskColor: '#33000000', dragBar: true, backgroundColor: $r('app.color.page_background'),
        onDisappear: () => { this.showSummary = false; } })
  }

  private controlMenuMotion(): TransitionEffect | undefined {
    if (!this.appearance.effectStrength) { return TransitionEffect.IDENTITY; }
    if (!this.desktop && this.appearance.effectStrength > 0.35) { return undefined; }
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 4 * this.appearance.effectStrength }))
        .animation({ duration: Motion.desktop, curve: Motion.enter }),
      TransitionEffect.OPACITY.animation({ duration: 90, curve: Motion.standard }));
  }

  @Builder
  composerAddButton() {
    IconButton({ icon: $r('sys.symbol.plus'), label: t('添加图片、画板或文件'), compId: 'add-attachment',
      diameter: this.workbench ? 36 : PHONE_COMPOSER_ACTION_SIZE,
      iconSize: 18, fill: '#00000000', animatedIcon: 'plus', animatedSelected: this.showPlus || this.showPlusMenu,
      disabled: this.thread.archived || this.app.saveError.length > 0 || this.speechActive() || this.speechHolding,
      onTap: () => {
        this.getUIContext().getFocusController().clearFocus();
        if (this.workbench) {
          this.showPlusMenu = !this.showPlusMenu;
        } else { this.showPlus = true; }
      } })
      .onAreaChange((_previous: Area, current: Area) => { this.plusButtonTop = Number(current.globalPosition.y); })
      .bindPopup(this.showPlusMenu, { builder: this.plusMenu, placement: Placement.TopLeft,
        popupColor: this.desktop ? $r('app.color.surface') : $r('app.color.page_background'), backgroundBlurStyle: BlurStyle.NONE,
        radius: this.desktop ? 16 : 20, enableArrow: false, autoCancel: true, mask: false, targetSpace: 8,
        transition: this.controlMenuMotion(), focusable: this.desktop, followTransformOfTarget: true,
        onStateChange: (event) => { if (!event.isVisible) { this.showPlusMenu = false; } } })
  }

  // TextArea can report text/selection synchronously while ArkUI rebuilds it.
  // Commit after that render, and never apply an old editor callback to a new chat.
  private composerChanged(threadId: string, value: string): void {
    if (!this.composerMounted || !this.app.ready || this.thread.id !== threadId ||
      this.app.active.id !== threadId || this.speechActive()) { return; }
    const revision = ++this.composerEditRevision;
    const previous = this.app.draft;
    if (previous === value) { return; }
    Promise.resolve().then(() => {
      if (!this.composerMounted || !this.app.ready || revision !== this.composerEditRevision ||
        this.thread.id !== threadId || this.app.active.id !== threadId || this.app.draft !== previous || this.speechActive()) { return; }
      this.app.setDraft(value);
    });
  }

  private composerSelectionChanged(threadId: string, start: number, end: number): void {
    if (!this.composerMounted || this.thread.id !== threadId || this.app.active.id !== threadId) { return; }
    const revision = ++this.composerSelectionRevision;
    Promise.resolve().then(() => {
      if (!this.composerMounted || revision !== this.composerSelectionRevision ||
        this.thread.id !== threadId || this.app.active.id !== threadId) { return; }
      if (this.composerSelectionStart !== start) { this.composerSelectionStart = start; }
      if (this.composerSelectionEnd !== end) { this.composerSelectionEnd = end; }
    });
  }

  @Builder
  composerEditor(threadId: string) {
      TextArea({ text: this.app.draft, controller: this.composerController,
        placeholder: this.speechActive() ? t('请说出要输入的内容') : this.thread.archived ? t("已归档的对话无法继续") : this.app.generating ? t("补充要求，或排队下一项任务…")
          : this.remoteSession || !this.composerExpanded() ? t('输入消息…') : t('输入消息，/ 命令，$ 技能，@ 引用会话') }).fontFamily(this.appearance.fontFamily)
        .id('composer').fontSize(this.desktop ? 15 : Font.body).fontColor($r('app.color.text_primary'))
        .allowDrop(ATTACHMENT_DROP_TYPES.concat(TEXT_DROP_TYPES))
        .onDragEnter((event: DragEvent) => this.dragAttachment(event, true))
        .onDragLeave(() => { this.dropHover = false; })
        .onDrop((event: DragEvent) => this.composerDrop(event))
        .placeholderColor($r('app.color.text_tertiary')).backgroundColor(Color.Transparent)
        .width('100%')
        .constraintSize(this.composerEditorSize()).maxLength(24000)
        .padding({ left: this.remoteSession || this.composerExpanded() ? 6 : this.workbench ? 46 : 54,
          right: this.composerExpanded() ? 6 : this.workbench ? (this.remoteSession ? 46 : 86) : 50,
          top: 10, bottom: this.composerExpanded() ? 4 : 10 }).borderRadius(0)
        .align(this.composerExpanded() ? Alignment.TopStart : Alignment.Start)
        .animation({ duration: this.appearance.effectStrength > 0 ? Motion.medium : 0, curve: Motion.standard })
        .visibility(this.voiceMode ? Visibility.Hidden : Visibility.Visible)
        .enabled(!this.thread.archived).focusable(!this.voiceMode && !this.speechActive()).enableKeyboardOnFocus(!this.voiceMode && !this.speechActive())
        .onWillChange((value: EditableTextChangeValue) => !this.speechActive() || value.content === this.app.draft)
        // A desktop IME can consume Return without exposing PreviewText. Only modified chords
        // run before the IME. Native submit and post-IME navigation leave candidates in control.
        .enterKeyType(this.draftEnterType())
        .onSubmit((action: EnterKeyType, event?: SubmitEvent) => this.submitDraft(threadId, action, event))
        .onKeyPreIme((event: KeyEvent) => this.editorKey(threadId, event, 'beforeIme'))
        .onKeyEvent((event: KeyEvent) => this.editorKey(threadId, event, 'afterIme'))
        .onChange((value: string, preview?: PreviewText) => {
          if (this.app.active.id === threadId) { this.composerHasPreview = !!preview?.value; }
          if (value !== this.app.draft) { this.completionIndex = 0; this.completionDismissed = ''; }
          this.composerChanged(threadId, value);
        })
        .onTextSelectionChange((start: number, end: number) => this.composerSelectionChanged(threadId, start, end))
        .onFocus(() => { this.composerFocused = true; this.follow(); })
        .onBlur(() => { this.composerHasPreview = false; this.composerFocused = false; })
        .onEditChange((editing: boolean) => { this.composerFocused = editing; })
  }

  private composerToolbarHeight(): number {
    if (this.speechActive()) { return this.workbench ? 48 : 56; }
    if (this.composerExpanded()) { return this.workbench ? 44 : 52; }
    return this.workbench ? 46 : 54;
  }

  private composerToolbarBottomInset(): number {
    return this.composerExpanded() ? Space.sm :
      COMPACT_COMPOSER_EDITOR_INSET + (PHONE_COMPOSER_EDITOR_MIN_HEIGHT - PHONE_COMPOSER_ACTION_SIZE) / 2;
  }

  private composerBorderWidth(): number {
    return this.composerActiveInLayout() ? 1 : 0.5;
  }

  private composerCorners(): BorderRadiuses {
    const top = this.desktop ? Radius.lg : this.composerExpanded() ? Radius.xl : 28;
    const bottom = this.workbench || this.voiceMode ? top :
      PHONE_COMPOSER_ACTION_SIZE / 2 + Space.sm + this.composerBorderWidth();
    return { topLeft: top, topRight: top, bottomLeft: bottom, bottomRight: bottom };
  }

  @Builder
  composer() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (this.highestEffort() && this.composerExpanded()) {
        ComposerGlow({ active: true })
          .transition(TransitionEffect.OPACITY.animation({ duration: this.appearance.effectStrength > 0 ? Motion.medium : 0, curve: Motion.standard }))
      }
    // Keep the editor and toolbar mounted. Animate reserved space, never switch layout modes.
    Column() {
      if (this.thread.attachments.some((item) => !!item.browserAnnotation)) {
        this.browserAnnotations(this.thread.attachments.filter((item) => !!item.browserAnnotation), this.thread.id)
      }
      if (this.thread.annotations.length > 0) {
        ForEach([this.thread.id], (threadId: string) => {
          Row() {
            FileAnnotationList({ items: this.thread.annotations, editable: true, disabled: !this.app.canQueueInput,
              onOpenFile: this.remoteSession ? undefined : this.onOpenFile,
              onChange: (id, comment) => this.app.editFileAnnotation(threadId, id, comment) })
          }.width('100%')
        }, (threadId: string) => threadId)
      }
      if (this.thread.references.length > 0) {
        Scroll() {
          Column({ space: 4 }) {
            ForEach(this.thread.references, (item: ThreadReference) => {
              ThreadReferenceCard({ reference: item, removable: true, disabled: !this.canAttach(),
                onRemove: () => { this.app.removeThreadReference(item.threadId); } })
            }, (item: ThreadReference) => item.threadId)
          }.width('100%')
        }.width('100%').constraintSize({ maxHeight: 104 }).scrollBar(BarState.Auto)
      }
      this.attachmentStrip()
      Stack() {
        // The hidden editor still sizes the input when voice controls cover it.
        Column() {
          ForEach([this.thread.id], (threadId: string) => {
            this.composerEditor(threadId)
          }, (threadId: string) => threadId)
        }.width('100%').padding({ bottom: this.composerExpanded() ? this.workbench ? 48 : 56 : COMPACT_COMPOSER_EDITOR_INSET })
          .animation({ duration: this.appearance.effectStrength > 0 ? Motion.medium : 0, curve: Motion.standard })
        if (this.voiceMode) {
          this.voiceControls()
        }
      }.width('100%')
    }.width('100%').padding({ left: 8, right: 8, top: this.composerExpanded() ? 4 : COMPACT_COMPOSER_EDITOR_INSET })
      .animation({ duration: this.appearance.effectStrength > 0 ? Motion.medium : 0, curve: Motion.standard })
      if (!this.voiceMode) {
      Row() {
        if (this.remoteSession || this.speechActive()) {
          Blank().layoutWeight(1)
        } else {
        this.composerAddButton()
        Scroll() {
        Row({ space: 4 }) {
        this.contextUsageButton()
        this.composerOptionsButton()
        if (this.thread.pendingInputs.length > 0) {
          Button({ type: ButtonType.Capsule }) {
            Row({ space: 4 }) {
              SymbolGlyph(this.thread.queuePaused ? $r('sys.symbol.pause_circle') : $r('sys.symbol.clock'))
                .fontSize(14).fontColor([this.appearance.onAccentContainer]).accessibilityLevel('no')
              Text(this.desktop && AdaptiveUi.compactComposer(this.panelWidth) ? String(this.thread.pendingInputs.length) :
                `${this.thread.queuePaused ? t("已暂停") : t("待发送")} ${this.thread.pendingInputs.length}`)
                .fontFamily(this.appearance.fontFamily).fontSize(Font.caption).fontWeight(FontWeight.Medium)
                .maxLines(1).fontColor(this.appearance.onAccentContainer)
            }
          }.id('toggle-input-queue').height(this.desktop ? 30 : 34).padding({ left: 10, right: 12 })
          .backgroundColor(this.appearance.accentContainer).hoverEffect(HoverEffect.Highlight)
          .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null).transition(Motion.pop())
          .accessibilityText(`${this.thread.queuePaused ? t('已暂停') : t('待发送')} ${this.thread.pendingInputs.length}`)
          .bindTips(t('待发送队列'), { appearingTime: 550 })
          .onClick(() => { this.showQueue = true; })
        }
        }
        }.constraintSize({ minWidth: 96 }).layoutWeight(1).margin({ left: 4 }).align(Alignment.Start).scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
          .opacity(this.composerExpanded() ? 1 : 0)
          .translate({ y: this.composerExpanded() ? 0 : 4 })
          .animation({ duration: this.appearance.effectStrength > 0 ? Motion.fast : 0, curve: Motion.standard })
          .enabled(this.composerExpanded())
          .accessibilityLevel(this.composerExpanded() ? 'auto' : 'no-hide-descendants')
          .hitTestBehavior(this.composerExpanded() ? HitTestMode.Default : HitTestMode.None)
        }
        if (this.desktop && this.composerExpanded() && !this.speechActive() && !this.app.generating &&
          !AdaptiveUi.compactComposer(this.panelWidth) && !this.thread.pendingInputs.length) {
          this.sendShortcut()
        }
        if (!this.remoteSession) {
        IconButton({ icon: $r('sys.symbol.mic'), label: t('切换到语音输入'), compId: 'start-speech',
          diameter: this.workbench ? 36 : PHONE_COMPOSER_ACTION_SIZE, iconSize: 19, fill: $r('app.color.surface_variant'), disabled: !this.canRecordSpeech(),
          onTap: () => this.enterVoiceMode() })
          .margin({ left: 4 })
        }
        if (this.app.generating) {
          if (!this.speechActive() && this.hasDraft() && this.app.canQueueInput) {
            if (!this.remoteSession && this.desktop && AdaptiveUi.compactComposer(this.panelWidth)) {
              Button({ type: ButtonType.Normal }) {
                SymbolGlyph($r('sys.symbol.clock')).fontSize(16).fontColor([$r('app.color.text_primary')])
              }.id('pc-pending-input-actions').width(36).height(36).padding(0).margin({ left: 4 }).borderRadius(Radius.sm)
                .backgroundColor($r('app.color.surface_variant')).accessibilityText(t('追加') + ' / ' + t('排队'))
                .bindMenu(this.pendingInputActions, { systemMaterial: this.appearance.menu, mask: false })
            } else {
              if (!this.remoteSession) {
              Button(t("追加")).fontFamily(this.appearance.fontFamily).id('steer-message').attributeModifier(Btn.tonalSmall)
                .margin({ left: 4 })
                .enabled(this.app.acceptingSteering).onClick(() => this.app.enqueueInput('steer'))
              }
              Button(t("排队")).fontFamily(this.appearance.fontFamily).id('queue-message').attributeModifier(Btn.plainSmall)
                .margin({ left: 4 })
                .onClick(() => this.app.enqueueInput('followUp'))
            }
          }
          IconButton({ icon: $r('sys.symbol.square_fill'), label: t('停止生成'), compId: 'stop-generation',
            diameter: this.workbench ? 36 : PHONE_COMPOSER_ACTION_SIZE, iconSize: 14, fill: $r('app.color.text_primary'), tint: $r('app.color.page_background'),
            onTap: () => { this.app.stop(); } })
            .margin({ left: 4 })
            .transition(this.appearance.effectStrength > 0 ? Motion.pop() : TransitionEffect.IDENTITY)
        } else {
          if (!this.speechActive() && this.thread.pendingInputs.length > 0 && this.hasDraft()) {
            Button(t("排队")).fontFamily(this.appearance.fontFamily).id('queue-message').attributeModifier(Btn.plainSmall)
              .margin({ left: 4 })
              .enabled(this.app.canQueueInput).onClick(() => this.app.enqueueInput('followUp'))
          }
          Row() {
          IconButton({ animatedIcon: 'send', label: this.desktop ?
            t('发送') + (this.enterToSend ? ' · Enter' : ' · Alt+Enter') : t('发送'), compId: 'send-message',
            diameter: this.workbench ? 36 : PHONE_COMPOSER_ACTION_SIZE, iconSize: 18,
            fill: this.canSend() ? this.appearance.accent : $r('app.color.surface_variant'),
            tint: this.canSend() ? this.appearance.onAccent : $r('app.color.text_tertiary'),
            disabled: !this.canSend(), onTap: () => this.send() })
            .bindContextMenu(this.sendMenu, this.desktop ? ResponseType.RightClick : ResponseType.LongPress, {
              systemMaterial: this.appearance.menu, mask: false })
          }.width((this.workbench || this.hasDraft()) && !this.speechActive() ? this.workbench ? 40 : PHONE_COMPOSER_ACTION_SIZE + 4 : 0)
            .height(this.workbench ? 36 : PHONE_COMPOSER_ACTION_SIZE)
            .padding({ left: (this.workbench || this.hasDraft()) && !this.speechActive() ? 4 : 0 }).clip(true)
            .opacity((this.workbench || this.hasDraft()) && !this.speechActive() ? 1 : 0)
            .animation({ duration: this.appearance.effectStrength > 0 ? Motion.fast : 0, curve: Motion.standard })
            .hitTestBehavior((this.workbench || this.hasDraft()) && !this.speechActive() ? HitTestMode.Default : HitTestMode.None)
            .accessibilityLevel((this.workbench || this.hasDraft()) && !this.speechActive() ? 'auto' : 'no-hide-descendants')
        }
      }.width('100%').height(this.composerToolbarHeight())
        .padding({ left: Space.sm, right: Space.sm,
          top: this.workbench ? 0 : this.composerToolbarHeight() - PHONE_COMPOSER_ACTION_SIZE - this.composerToolbarBottomInset(),
          bottom: this.composerToolbarBottomInset() })
        .animation({ duration: this.appearance.effectStrength > 0 ? Motion.medium : 0, curve: Motion.standard })
        .hitTestBehavior(this.composerExpanded() ? HitTestMode.Default : HitTestMode.Transparent)
      }
    }.id('composer-shell').width('100%').borderRadius(this.composerCorners()).clip(true)
    .onAreaChange((_previous: Area, current: Area) => { this.composerWindowTop = Number(current.globalPosition.y); })
    .backgroundColor($r('app.color.surface'))
    .border({ width: this.composerBorderWidth(),
      color: this.composerActiveInLayout() ? this.appearance.accentOutline : $r('app.color.divider') })
    .shadow(this.desktop ? { radius: 8, color: '#0A000000', offsetY: 2 }
      : this.composerActiveInLayout() ? { radius: 28, color: this.appearance.accentGlow, offsetY: 4 }
        : { radius: 12, color: '#0A000000', offsetY: 2 })
    .animation({ duration: this.appearance.effectStrength > 0 ? Motion.medium : 0, curve: Motion.standard })
    // Anchor the sheet to the stable shell, not an add button that moves when the composer expands.
    .bindSheet($$this.showPlus, this.plusSheet(), { radius: Radius.sheet,
      height: SheetSize.FIT_CONTENT, dragBar: true, showClose: false,
      backgroundColor: $r('app.color.surface'), onDisappear: () => this.finishPlusAction()
    })
  }

  @Builder
  voiceControls() {
    Row({ space: 4 }) {
      this.composerAddButton()
      VoiceHoldButton({ phase: this.speech.phase, action: this.speechTarget, disabled: !this.canRecordSpeech(),
        controlHeight: this.workbench ? 44 : 52, onHold: (): boolean => this.startSpeech(),
        onMove: (x: number, y: number): void => this.moveSpeech(x, y),
        onRelease: (): void => this.releaseSpeech(), onCancel: (): void => this.cancelSpeechHold() }).layoutWeight(1)
      IconButton({ icon: $r('sys.symbol.keyboard'), label: t('切换到键盘输入'), compId: 'voice-keyboard', diameter: this.workbench ? 36 : 44,
        iconSize: 20, fill: $r('app.color.surface_variant'), disabled: this.voiceOverlayVisible(),
        onTap: () => this.showSpeechKeyboard() })
      if (this.app.generating) {
        IconButton({ icon: $r('sys.symbol.square_fill'), label: t('停止生成'), compId: 'stop-generation', diameter: this.workbench ? 36 : 44,
          iconSize: 14, fill: $r('app.color.text_primary'), tint: $r('app.color.page_background'),
          onTap: () => { this.app.stop(); } })
          .transition(Motion.pop())
      }
    }.position({ top: 0, bottom: 0, left: 0, right: 0 }).padding({ bottom: 6 })
  }

  @Builder
  approvalCard() {
    Column() {
      Column({ space: Space.sm }) {
        Row({ space: Space.sm }) {
          Stack() {
            SymbolGlyph($r('sys.symbol.lock')).fontSize(16).fontColor([this.appearance.accent])
          }.width(32).height(32).borderRadius(Radius.sm).backgroundColor($r('app.color.surface_variant'))
            .accessibilityLevel('no-hide-descendants')
          Column({ space: Space.xs }) {
            Text(t('允许调用工具？')).fontFamily(this.appearance.fontFamily)
              .fontSize(Font.small).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
            Text(this.approval.title).fontFamily(this.appearance.fontFamily).id('approval-title').fontSize(Font.caption)
              .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor($r('app.color.text_secondary'))
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          Button(this.showApprovalDetails ? t("收起") : t("详情")).fontFamily(this.appearance.fontFamily)
            .attributeModifier(Btn.textSmall).constraintSize({ minHeight: 44 })
            .onClick(() => { this.showApprovalDetails = !this.showApprovalDetails; })
        }.width('100%')
        if (this.showApprovalDetails) {
          Scroll() {
            Text(this.approval.details).fontSize(Font.caption).lineHeight(18).fontFamily('monospace').width('100%')
              .copyOption(CopyOptions.LocalDevice).fontColor($r('app.color.text_secondary'))
          }.constraintSize({ maxHeight: 160 }).width('100%').align(Alignment.TopStart).padding(Space.md)
            .borderRadius(Radius.sm).backgroundColor($r('app.color.surface_variant'))
        }
      }.width('100%').padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
      Divider().strokeWidth(0.5).color($r('app.color.divider'))
      Row({ space: Space.sm }) {
        Blank().layoutWeight(1)
        Button(t("拒绝")).fontFamily(this.appearance.fontFamily).id('deny-tool').attributeModifier(Btn.plainSmall)
          .constraintSize({ minHeight: 44 })
          .onClick(() => { this.showApprovalDetails = false; this.approval.respond(false); })
        Button(t("允许本次")).fontFamily(this.appearance.fontFamily).id('approve-tool').attributeModifier(Btn.primarySmall)
          .constraintSize({ minHeight: 44 })
          .onClick(() => { this.showApprovalDetails = false; this.approval.respond(true); })
      }.width('100%').padding(Space.sm)
    }.width('100%').backgroundColor($r('app.color.surface')).borderRadius(Radius.lg)
    .border({ width: 1, color: $r('app.color.divider') })
    .transition(Motion.rise(0, 24))
  }

  @Builder
  historySwipeSpace() {
    Blank().height(0).layoutWeight(this.centeredWelcome() ? 1 : 0).width('100%')
      .gesture(PanGesture({ fingers: 1, isFingerCountLimited: true, direction: PanDirection.Right, distance: 8 })
        .onActionStart((event: GestureEvent) => this.onHistoryDragStart(event))
        .onActionUpdate((event: GestureEvent) => this.onHistoryDragUpdate(event))
        .onActionEnd((event: GestureEvent) => this.onHistoryDragEnd(event))
        .onActionCancel(() => this.onHistoryDragCancel()))
  }

  @Builder
  quickAction(icon: Resource, tint: ResourceColor, label: string, id: string, action: () => void) {
    Button({ type: ButtonType.Capsule }) {
      Row({ space: 5 }) {
        SymbolGlyph(icon).fontSize(15).fontColor([tint])
        Text(label).fontFamily(this.appearance.fontFamily).fontSize(13).fontColor($r('app.color.text_secondary'))
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }.id(id).height(38).flexShrink(1).padding({ left: 11, right: 11 }).backgroundColor($r('app.color.surface'))
      .border({ width: 0.5, color: $r('app.color.divider') }).accessibilityText(label)
      .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null).onClick(action)
  }

  @Builder
  quickActions() {
    Row({ space: 8 }) {
      if (this.onSkillMarket || this.app.extensions.skills.some((item: SkillData) => item.enabled)) {
        this.quickAction($r('sys.symbol.wand_and_stars'), $r('app.color.model_image_ink'), t('技能'), 'welcome-skills', () => this.startSkill())
      }
      this.quickAction($r('sys.symbol.pencil_tip'), $r('app.color.warning'), t('手绘'), 'welcome-draw', () => this.openDrawing())
      if (this.app.threads.some((item: ThreadViewModel) => canReference(this.thread, item))) {
        this.quickAction($r('sys.symbol.text_bubble_left_2'), this.appearance.accent, t('引用对话'), 'welcome-reference', () => this.addThreadReference())
      }
    }.width('100%').justifyContent(FlexAlign.Center).margin({ top: 12 })
  }

  @Builder
  chatBody() {
    Column() {
      this.historySwipeSpace()
      Stack({ alignContent: Alignment.BottomStart }) {
        Column() {
          if (this.emptyConversation()) {
            this.welcome()
          } else {
            this.messageList()
          }
        }.width('100%').height(this.centeredWelcome() ? 'auto' : '100%').zIndex(this.sendingMessageId ? 1 : 0)
          .opacity(1 - this.transcriptShift * (this.desktop ? 0.38 : 0.46))
          .translate({ y: this.transcriptShift * (this.desktop ? 4 : 8) })
          .visibility(this.emptyConversation() && (this.voiceOverlayVisible() ||
            (!this.workbench && this.keyboardVisibleInLayout() && this.completionDismissed !== this.app.draft &&
              (this.skillSuggested() || this.referenceSuggested()))) ?
            Visibility.Hidden : Visibility.Visible)
      }.id('chat-swipe-area').layoutWeight(this.centeredWelcome() ? 0 : 1).width('100%').zIndex(this.sendingMessageId ? 1 : 0)
      .bindSheet($$this.showNavigator, this.navigatorSheet(), { radius: Radius.sheet, title: { title: t('对话目录') },
        preferType: this.workbench ? SheetType.CENTER : SheetType.BOTTOM, detents: [SheetSize.LARGE], dragBar: !this.desktop,
        onAppear: () => {
          if ((this.desktop || this.focusNavigatorSearch) && this.showNavigator) {
            this.getUIContext().getFocusController().requestFocus('conversation-search');
          }
        },
        keyboardAvoidMode: SheetKeyboardAvoidMode.RESIZE_ONLY, backgroundColor: $r('app.color.page_background') })
      // Normal priority lets nested horizontal scrollers keep their gestures. The composer
      // stays outside this region so selecting or moving through draft text does not open history.
      .gesture(PanGesture({ fingers: 1, isFingerCountLimited: true, direction: PanDirection.Right, distance: 8 })
        .onActionStart((event: GestureEvent) => this.onHistoryDragStart(event))
        .onActionUpdate((event: GestureEvent) => this.onHistoryDragUpdate(event))
        .onActionEnd((event: GestureEvent) => this.onHistoryDragEnd(event))
        .onActionCancel(() => this.onHistoryDragCancel()))
      Column({ space: Space.sm }) {
        if (!this.remoteSession && (this.thread.subagent || this.thread.subagentIds.length > 0 || this.thread.visibleSharedTasks.length > 0)) {
          SubagentPanel({ app: this.app, thread: this.thread })
        }
        if (this.app.searchMessageId) {
          Row({ space: Space.sm }) {
            MessageLocationBar({ app: this.app, owner: this.thread.id, query: this.app.searchQuery, messageId: this.app.searchMessageId,
              byMemory: this.app.memorySearch, saved: this.app.memorySearch ? this.app.sourceMemories(this.thread.id) : [],
              onOpen: () => this.openNavigator(), onLocate: () => this.locate(),
              onDismiss: () => { this.pendingHit = ''; this.app.clearMessageLocation(); } }).layoutWeight(1)
            if (!this.atBottom || this.hasNewerMessages()) {
              IconButton({ icon: $r('sys.symbol.arrow_down'), iconSize: 18, label: t('查看最新消息'), compId: 'scroll-to-latest',
                fill: $r('app.color.surface'), tint: this.appearance.accent, onTap: () => this.scrollToLatest() })
            }
          }.width('100%')
        }
        if (!this.remoteSession && (this.browser.permissionPending || (this.browser.open && (this.browser.owner === 'agent' || this.browser.hasTask ||
          (this.browser.url !== '' && this.browser.url !== 'about:blank'))) || this.browser.error)) {
          BrowserStatusCard({ browser: this.browser, onOpen: this.onBrowser })
        }
        if (!this.remoteSession && this.approval.form) { InputFormCard({ approval: this.approval }) }
        if (!this.remoteSession && this.approval.script) {
          LinuxApprovalCard({ approval: this.approval })
        } else if (!this.remoteSession && this.approval.title) {
          this.approvalCard()
        }
        if (this.thread.subagent?.mode === 'history') {
          noticeBanner({ appearance: this.appearance, text: t('历史团队') + ' · ' + t('只读'), danger: false })
        } else if (this.thread.archived) {
          noticeBanner({ appearance: this.appearance, text: t("这段对话已归档"), danger: false, actionLabel: t("恢复对话"),
            actionId: 'restore-thread',
            actionEnabled: !this.app.busy && this.app.saveError.length === 0,
            onAction: () => { this.app.archiveThread(this.thread.subagent?.rootId ?? this.thread.id); } })
        }
        if (this.app.compatibilityWarnings.length > 0) {
          noticeBanner({ appearance: this.appearance, text: t('部分配置来自较新版本，相关功能暂不可用。原配置已保留。'), danger: false,
            compId: 'configuration-compatibility', actionLabel: t('查看详情'), actionId: 'configuration-compatibility-details',
            onAction: () => this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface,
              title: t('配置兼容性'), message: this.app.compatibilityWarnings.join('\n\n'),
              confirm: { value: t('知道了'), action: () => {} } }) })
        }
        if (this.app.error.length > 0) {
          noticeBanner({ appearance: this.appearance, text: this.app.error, compId: 'chat-error', actionLabel: t("关闭"),
            actionId: 'dismiss-error',
            onAction: () => { this.app.error = ''; } })
        }
        if (this.reading.messageId) {
          noticeBanner({ appearance: this.appearance, text: this.reading.preparing ? t('正在准备朗读…') : t('正在朗读回答'), danger: false,
            compId: 'answer-speech', actionId: 'stop-answer-speech', actionLabel: t('停止朗读'), onAction: () => this.reading.stop() })
        }
        if (this.reading.error) {
          noticeBanner({ appearance: this.appearance, text: this.reading.error, compId: 'answer-speech-error', actionLabel: t('关闭'),
            onAction: () => { this.reading.error = ''; } })
        }
        if (this.speech.error.length > 0) {
          noticeBanner({ appearance: this.appearance, text: this.speech.error, compId: 'speech-error', actionId: 'speech-error-action',
            actionLabel: this.unwrittenSpeech ? t('复制识别文字') : this.speech.permissionDenied ? t('允许麦克风') : t('关闭'),
            onAction: () => this.speechErrorAction() })
        }
        if (this.app.saveError.length > 0) {
          noticeBanner({ appearance: this.appearance, text: this.app.saveError, actionLabel: t("重试保存"), actionId: 'retry-save',
            actionEnabled: !this.app.busy, onAction: () => { this.app.retrySave(); } })
        }
        if (!this.remoteSession && !this.app.busy && this.thread.records.length > 0
          && this.thread.records[this.thread.records.length - 1].status !== 'complete') {
          Button() {
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.arrow_clockwise')).fontSize(15).fontColor([this.appearance.onAccentContainer])
              Text(t("重新编辑并发送")).fontFamily(this.appearance.fontFamily).fontSize(13).fontColor(this.appearance.onAccentContainer)
            }
          }.fontFamily(this.appearance.fontFamily).id('retry-message').attributeModifier(Btn.tonalSmall).clickEffect(Motion.press)
          .transition(Motion.rise()).onClick(() => this.app.retryPrompt())
        }
        if (!this.remoteSession && this.completionDismissed !== this.app.draft) {
          if (this.commandSuggested('/compact')) { this.compactSuggestion() }
          if (this.skillSuggested()) { this.skillSuggestions() }
          if (this.referenceSuggested()) { this.referenceSuggestions() }
        }
        // The latest turn's plan stays beside the composer, outside the scrolling transcript.
        ForEach(this.latestPlanMessage(), (message: MessageViewModel) => {
          ChatPlanPanel({ plan: message.plan })
        }, (message: MessageViewModel) => this.thread.id + ':' + message.id)
        if (!this.remoteSession && this.account.ready && !this.account.signedIn && !this.workbench) {
          noticeBanner({ appearance: this.appearance, text: t('登录华为账号后即可使用 AI 生成功能。'), danger: false, compId: 'chat-login-required',
            actionLabel: t('去登录'), actionId: 'chat-open-account', onAction: this.onAccount })
        }
        if (!this.remoteSession && this.workbench && this.thread.records.length === 0) { this.workbenchContext() }
        ForEach([this.thread], (thread: ThreadViewModel) => {
          ComposerLinuxCard({ thread: thread, workspaceId: this.app.activeWorkspaceId, onOpen: this.onLinuxTask,
            onOpenWeb: this.onLinuxWeb })
        }, (thread: ThreadViewModel) => thread.id)
        this.composer()
        Row() {
          if (this.remoteSession && !this.app.chatControlsAvailable) {
            Blank()
            Text(this.app.currentModelLabel).fontFamily(this.appearance.fontFamily).fontSize(Font.caption)
              .fontColor($r('app.color.text_secondary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          } else {
            this.toolApprovalButton()
            this.modelButton()
          }
        }.id('composer-footer').width('100%').justifyContent(FlexAlign.SpaceBetween)
          .responseRegion(this.composerFooterTouchRegion())
          .enabled(!this.voiceOverlayVisible())
          .hitTestBehavior(this.voiceOverlayVisible() ? HitTestMode.None : HitTestMode.Default)
          .accessibilityLevel(this.voiceOverlayVisible() ? 'no-hide-descendants' : 'auto')
        if (!this.workbench && !this.remoteSession && this.centeredWelcome() && this.panelHeight >= 660 &&
          this.panelWidth >= 316 && this.app.configured && !this.composerExpanded() && !this.voiceMode && this.canAttach()) {
          this.quickActions()
        }
        if (!this.remoteSession && this.workbench && this.account.ready && !this.account.signedIn) {
          Row({ space: 8 }) {
            Text(t('登录华为账号后即可使用 AI 生成功能。')).fontSize(12).fontColor($r('app.color.text_secondary')).layoutWeight(1)
            Button(t('去登录')).id('workbench-open-account').attributeModifier(Btn.textSmall).onClick(this.onAccount)
          }.width('100%').padding({ left: 8, right: 8 })
        }
      }.width('100%').padding({ left: this.workbench ? 24 : 10, right: this.workbench ? 24 : 10, bottom: Space.sm })
      this.historySwipeSpace()
      Text(t('AI生成内容可能有误，请仔细鉴别。')).fontFamily(this.appearance.fontFamily).id('ai-disclaimer')
        .fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
        .textAlign(TextAlign.Center).width('100%')
        .padding({ left: Space.sm + (this.workbench ? 24 : 10), right: Space.sm + (this.workbench ? 24 : 10) })
        .margin({ bottom: this.desktop ? Space.sm : AdaptiveUi.bottomControlPadding(this.viewport.bottom, Space.sm) })
        .visibility(this.keyboardVisibleInLayout() ? Visibility.None : Visibility.Visible)
    }.height('100%').width('100%').padding({ top: this.centeredWelcome() ? this.topInset : 0 })
      .bindSheet($$this.showMemoryDraft, this.memoryDraftSheet(), { radius: Radius.sheet,
        title: { title: this.memoryAction === 'review' ? this.memoryDetailTitle || t('来自这条消息的记忆') :
          this.memoryAction === 'manual' ? t('手动记下') : t('提炼并确认记忆') },
        detents: this.shortDesktopWindow() ? [SheetSize.LARGE] :
          this.memoryAction === 'review' ? [this.compactMemory ? 360 : SheetSize.MEDIUM, SheetSize.LARGE] :
          this.memoryAction === 'manual' && this.viewport.keyboardHeight === 0 ? ['73%', SheetSize.LARGE] : [SheetSize.LARGE],
        preferType: this.desktop ? SheetType.CENTER : SheetType.BOTTOM, dragBar: !this.desktop,
        onWillDismiss: (action: DismissSheetAction) => {
          if (this.dismissMemoryDetail) { this.dismissMemoryDetail(); } else { action.dismiss(); }
        },
        onDisappear: () => { this.dismissMemoryDetail = undefined; },
        keyboardAvoidMode: SheetKeyboardAvoidMode.RESIZE_ONLY, backgroundColor: $r('app.color.page_background') })
  }

  build() {
    // Keep the cover on its own node: a false bindSheet on the same node removes an active cover on device.
    Stack() {
      ChatViewportLayout({ centeredHeight: this.centeredWelcome() ? this.panelHeight : 0,
        dockedHeight: this.keyboardVisibleInLayout() ? this.panelHeight : 0,
        content: () => { this.chatBody() } }).width('100%').height('100%')
        // Keep the sheet alive while the last pending row is being saved or restored.
        .bindSheet($$this.showQueue, this.queueSheet(), { radius: Radius.sheet,
          title: { title: t('待发送队列') }, dragBar: !this.desktop,
          height: this.desktop ? SheetSize.FIT_CONTENT : SheetSize.MEDIUM,
          detents: this.desktop ? undefined : [SheetSize.MEDIUM, SheetSize.LARGE],
          preferType: this.desktop ? SheetType.CENTER : SheetType.BOTTOM,
          backgroundColor: $r('app.color.page_background'), onDisappear: () => this.queueDismissed()
        })
      this.shortcutBindings()
      if (this.voiceOverlayVisible()) {
        Column() {
          voiceRecordingOverlay({ appearance: this.appearance, phase: this.speech.phase === 'complete' ? 'finishing' : this.speech.phase,
            text: this.speech.text, speaking: this.speech.speaking, action: this.speechTarget,
            onCancel: (): void => this.releaseSpeech('cancel'), onEdit: (): void => this.releaseSpeech('edit') })
        }.width(this.workbench ? 'calc(100% - 48vp)' : 'calc(100% - 20vp)')
          .position({ left: this.workbench ? 24 : 10, bottom: this.panelTop + this.panelHeight - this.composerWindowTop })
          .zIndex(5).transition(this.appearance.effectStrength > 0 ? TransitionEffect.OPACITY.animation({
            duration: this.desktop ? Motion.desktop : Motion.fast, curve: Motion.standard }) : TransitionEffect.IDENTITY)
      }
      if (this.dropHover) {
        Column() {
          Row({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.folder')).fontSize(20).fontColor([this.appearance.accent]).accessibilityLevel('no')
            Text(t('松开以添加到当前会话，还可添加 {0} 个附件', [MAX_MESSAGE_ATTACHMENTS - this.thread.attachments.length]))
              .fontFamily(this.appearance.fontFamily).fontSize(this.desktop ? 15 : Font.body)
              .fontColor($r('app.color.text_primary')).flexShrink(1)
          }.padding({ left: 18, right: 18, top: 14, bottom: 14 }).backgroundColor($r('app.color.surface'))
            .borderRadius(Radius.lg).shadow({ radius: 18, offsetY: 6, color: '#18000000' })
        }.width('100%').height('100%').justifyContent(FlexAlign.Center).padding(16)
          .backgroundColor(gradientColor(this.appearance.accent, 0.08)).borderRadius(Radius.lg)
          .border({ width: 1.5, color: this.appearance.accentOutline, style: BorderStyle.Dashed })
          .hitTestBehavior(HitTestMode.None).id('attachment-drop-hint')
          .transition(this.appearance.effectStrength > 0 ? TransitionEffect.OPACITY.animation({
            duration: Motion.desktop, curve: Motion.standard }) : TransitionEffect.IDENTITY)
      }
    }.width('100%').height('100%')
      .allowDrop(ATTACHMENT_DROP_TYPES)
      .onDragEnter((event: DragEvent) => this.dragAttachment(event))
      .onDragMove((event: DragEvent) => this.dragAttachment(event))
      .onDragLeave(() => { this.dropHover = false; })
      .onDrop((event: DragEvent) => { this.receiveAttachmentDrop(event); }, { disableDataPrefetch: true })
      .onAreaChange((_old: Area, area: Area) => this.updatePanelArea(area))
      .bindContentCover(!!this.editingMessage || this.showDrawing || this.previewing, this.chatCover(), {
        modalTransition: this.editingMessage ? ModalTransition.NONE : ModalTransition.ALPHA,
        backgroundColor: this.editingMessage ? Color.Transparent : $r('app.color.page_background'),
        onWillDismiss: () => {
          if (this.editingMessage) { if (!this.submittingEdit) { this.closeTurnEditor(); } }
          else if (this.showDrawing) { this.closeDrawing(); } else { this.previewing = false; }
        } })
  }
}
