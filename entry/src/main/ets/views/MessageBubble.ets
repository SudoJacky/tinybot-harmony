import { ExperiencePlan, experiencePlan } from '../services/ExperiencePlan';
import { ResponseRating } from '../model/ExperienceReport';
import { Chevron } from '../common/Chevron';
import { materialMenuContent } from '../common/MaterialMenu';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { FileGlyph, filePreviewIcon } from '../common/FileArtwork';
import { AnimatedIcon } from '../common/AnimatedIcon';
import { ToolExecution } from '../model/Agent';
import { t } from '../model/I18n';
import { stepDisplayContent, stepPreviews, PublishedPreview, PublishedAnswerPart, publishedAnswerParts } from '../model/PublishedPreview';
import { PublishedPreviewCard } from './PublishedPreviewCard';
import { PublishedPanel } from '../model/PublishedPanel';
import { PublishedPanelCard } from './PublishedPanelCard';
import { ImageDelivery, PresentedFile, deliveredFiles, latestImageDelivery } from '../model/Deliverables';
import { GeneratedImageCard } from './GeneratedImageCard';
import { Cancellation } from '../services/Cancellation';
import { turnFileChanges } from '../model/TurnFileChanges';
import { TurnChangesCard } from './TurnChangesCard';
import { pasteboard } from '@kit.BasicServicesKit';
import { ImageViewer } from './ImageViewer';
import { InteractiveAnswer } from './InteractiveAnswer';
import { UiValues } from '../model/InteractiveUi';
import { AnswerReferenceParser } from '../model/AnswerReferences';
import { DocumentPreview } from './DocumentPreview';
import { FileAnnotationList } from './FileAnnotationList';
import { FileAnnotation } from '../model/FileAnnotation';
import { BrowserAnnotationCard } from './BrowserAnnotationCard';
import { DataViewCard } from './DataViewCard';
import { Attachment } from '../model/Productivity';
import { Attachments } from '../services/Attachments';
import { AgentStepViewModel, MessageViewModel, ToolExecutionViewModel } from '../viewmodel/ChatViewModel';
import { Btn, Font, Motion, PROCESS_ROW_HEIGHT, Radius, Space, fileSize, gradientColor } from '../common/Theme';
import { markMatches } from '../model/ConversationNavigation';
import { TextMatchLayout } from '../common/TextMatchLayout';
import { MarkdownSpan } from '../model/Markdown';
import { MessageUsage } from './MessageUsage';
import { ThinkingDisclosure } from './ThinkingDisclosure';
import { ThreadReferenceCard } from './ThreadReferenceCard';
import { ThreadReference } from '../model/ThreadReferences';
import { DisclosureState } from '../viewmodel/DisclosureState';
import { LinuxToolRow } from './LinuxToolRow';
import { ToolDetails } from './ToolDetails';
import { OrchestrationReceipts } from './OrchestrationReceipts';
import { ProcessItem, TimelineEntry, durationLabel, elapsedMs, foldsToAnswer, persistentTool, persistentTools,
  summarizeProcess, turnPhase, workflowEntryState } from '../model/ProcessPresentation';
import { toolFavicon, toolStat, toolTitle, toolStatusLabel } from '../model/ToolPresentation';
import { WebsiteIcon } from '../common/WebsiteIcon';
import { ThinkingLine } from '../common/Widgets';
import { SendBubbleMotion, SendOrigin } from '../common/SendBubbleMotion';

interface ToolArguments { path?: string; url?: string; query?: string; pattern?: string; name?: string; tool?: string; prompt?: string; title?: string;
  goal?: string; members?: Object[]; tasks?: Object[]; waitFor?: string; action?: string; }

interface AnswerStepProjection {
  messageId: string;
  steps: AgentStepViewModel[];
  content: string;
  status: string;
  latest: string[];
  parts: PublishedAnswerPart[];
  previews: PublishedPreview[];
  parser: AnswerReferenceParser;
}

function TEAM_ACTIONS(): Record<string, string> { return { 'pause': t("暂停派发"), 'cancel': t("取消员工"), 'retry': t("重试任务") }; }

// The most telling argument (file, link, query…) shown next to the tool name.
function toolDetail(execution: ToolExecutionViewModel): string {
  const name = execution.call.function.name;
  try {
    const args = JSON.parse(execution.call.function.arguments) as ToolArguments;
    if (name === 'team_recruit') {
      const members = args.members?.length || 0; const tasks = args.tasks?.length || 0;
      return members ? t('{0} 位员工 · {1} 个任务', [members, tasks]) : t('{0} 个任务', [tasks]);
    }
    if (name === 'team_wait') { return args.waitFor === 'all_tasks' ? t("全部任务") : t("下一份交接"); }
    if (name === 'team_control') { return TEAM_ACTIONS()[args.action || ''] || ''; }
    if (name.startsWith('team_')) { return ''; }
    return args.path || args.url || args.query || args.pattern || args.tool || args.title || args.name || args.prompt || '';
  } catch (_) { return ''; }
}

function toolIcon(name: string): Resource {
  if (name.startsWith('team_')) { return $r('sys.symbol.person_2'); }
  if (name === 'read_web') { return $r('sys.symbol.magnifyingglass'); }
  if (name === 'read_skill') { return $r('sys.symbol.wand_and_stars'); }
  if (name === 'list_files') { return $r('sys.symbol.rectangle_stack'); }
  if (name === 'write_file' || name === 'edit_file') { return $r('sys.symbol.square_and_pencil'); }
  if (name === 'read_file' || name === 'read_file_lines' || name === 'read_attachment') { return $r('sys.symbol.doc_text'); }
  if (name === 'find_files' || name === 'search_file_content' || name === 'search_user_guide' || name === 'mcp_discover' || name === 'mcp_search_tools') { return $r('sys.symbol.magnifyingglass'); }
  if (name === 'generate_image' || name === 'image_gen' || name === 'view_image') { return $r('sys.symbol.picture'); }
  if (name === 'update_plan') { return $r('sys.symbol.list_bullet'); }
  if (name === 'request_user_input') { return $r('sys.symbol.questionmark_circle'); }
  if (name === 'publish_data_view') { return $r('sys.symbol.grid'); }
  return $r('sys.symbol.connection');
}

function activeTool(tool: ToolExecutionViewModel): boolean { return tool.status === 'running' || tool.status === 'pending'; }

// Results that stay in view even when their process group or the whole answer is folded: charts and forms to resume.
@Component
struct RichToolResult {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop toolName: string = '';
  @Prop status: string = '';
  @Prop output: string = '';
  @Prop callId: string = '';
  onResume: (id: string) => void = () => {};

  build() {
    Column({ space: Space.sm }) {
      if (this.toolName === 'request_user_input' && ['interrupted', 'cancelled'].includes(this.status)) {
        Button() {
          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.arrow_clockwise')).fontSize(15).fontColor([this.appearance.onAccentContainer])
            Text(t("重新填写并继续")).fontFamily(this.appearance.fontFamily).fontSize(13).fontColor(this.appearance.onAccentContainer)
          }
        }.fontFamily(this.appearance.fontFamily).attributeModifier(Btn.tonalSmall).onClick(() => this.onResume(this.callId))
      }
      if (this.status === 'complete' && this.toolName === 'publish_data_view') {
        DataViewCard({ content: this.output })
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}

// One tool inside an opened process group; tapping expands its details in place.
@Component
struct ToolRow {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop webEnabled: boolean = false;
  @ObjectLink @Watch('statusChanged') execution: ToolExecutionViewModel;
  @ObjectLink disclosure: DisclosureState;
  onInspect: () => void = () => {};
  onLinuxTask?: (execution: ToolExecutionViewModel) => void;
  @State private glyphShift: number = 0;
  @State private glyphOpacity: number = 1;
  private lastStatus: string = '';

  aboutToAppear(): void { this.lastStatus = this.execution.status; }

  // Live status changes get feedback; results restored from history mount quietly.
  statusChanged(): void {
    const previous = this.lastStatus;
    const next = this.execution.status;
    this.lastStatus = next;
    if (previous === next || (previous !== 'running' && previous !== 'pending') || this.appearance.effectStrength <= 0) { return; }
    this.glyphShift = 6 * this.appearance.effectStrength; this.glyphOpacity = 0;
    this.getUIContext().animateTo({ duration: 180, curve: Motion.standard }, () => { this.glyphShift = 0; this.glyphOpacity = 1; });
  }

  private name(): string { return this.execution.call.function.name; }
  private stat(): string {
    return toolStat(this.name(), this.execution.call.function.arguments, this.execution.output, this.execution.status, this.execution.fileDiff);
  }

  build() {
    Column() {
      if (this.name() === 'run_linux') {
        LinuxToolRow({ rowId: 'tool-' + this.execution.call.id, argumentsText: this.execution.call.function.arguments,
          output: this.execution.output, status: this.execution.status, transcript: this.execution.linuxTranscript,
          onInspect: this.onInspect, onOpen: this.onLinuxTask ? () => this.onLinuxTask?.(this.execution) : undefined })
      } else {
        Row({ space: 6 }) {
          if (this.name() === 'read_web' && this.execution.status === 'complete') {
            WebsiteIcon({ source: toolFavicon(this.name(), this.execution.websiteIcon, this.execution.status, this.webEnabled) })
            Text(toolTitle(this.name())).fontFamily(this.appearance.fontFamily).fontSize(13).maxLines(1).flexShrink(0)
              .fontColor($r('app.color.text_secondary'))
          } else {
            ThinkingLine({ label: this.execution.status === 'running' ? t('正在{0}', [toolTitle(this.name())]) : toolTitle(this.name()),
              working: activeTool(this.execution), compact: true,
              icon: this.execution.status === 'complete' ? $r('sys.symbol.checkmark') :
                this.execution.status === 'failed' ? $r('sys.symbol.exclamationmark_circle') : toolIcon(this.name()),
              danger: this.execution.status === 'failed' })
          }
          Text(toolDetail(this.execution)).fontFamily(this.appearance.fontFamily).fontSize(12).maxLines(1).layoutWeight(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor($r('app.color.text_tertiary'))
          Stack() {
            if (this.execution.status === 'running') {
              LoadingProgress().width(12).height(12).color(this.appearance.accent).transition(Motion.loadingExit)
            } else if (this.execution.status === 'complete') {
              Text(this.stat()).fontFamily(this.appearance.fontFamily).fontSize(12).fontColor($r('app.color.text_tertiary'))
            } else {
              Text(toolStatusLabel(this.execution.status)).fontFamily(this.appearance.fontFamily).fontSize(12)
                .fontColor(this.execution.status === 'failed' ? $r('app.color.danger') : $r('app.color.text_tertiary'))
            }
          }.translate({ y: this.glyphShift }).opacity(this.glyphOpacity)
          Stack({ alignContent: Alignment.Center }) {
            Chevron({ pointing: 'right', subtle: true })
          }.width(16).height(16).rotate({ angle: this.disclosure.open ? 90 : 0 })
        }.id('tool-' + this.execution.call.id).width('100%').height(PROCESS_ROW_HEIGHT)
        .accessibilityText((this.disclosure.open ? t('收起') : t('展开')) + ' ' + toolTitle(this.name()) + ' ' + toolStatusLabel(this.execution.status))
        .onClick(() => {
          this.onInspect();
          this.getUIContext().animateTo({ duration: this.appearance.effectStrength > 0 ? Motion.medium : 0,
            curve: Motion.standard }, () => { this.disclosure.open = !this.disclosure.open; });
        })
      }
      if (this.disclosure.open) {
        Column() {
          ToolDetails({ disclosure: this.disclosure, identity: this.execution.call.id, name: this.name(), argumentsText: this.execution.call.function.arguments,
            output: this.execution.output, status: this.execution.status, diff: this.execution.fileDiff, onInspect: this.onInspect })
          if (this.execution.children.length > 0) {
            OrchestrationReceipts({ children: this.execution.children, disclosures: this.disclosure.children, onInspect: this.onInspect })
          }
        }.width('100%').padding({ left: 19 })
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}

// The turn header owns process folding; groups only preserve chronological order.
@Component
struct ProcessGroup {
  @Prop webEnabled: boolean = false;
  @ObjectLink message: MessageViewModel;
  @Prop groupKey: string = '';
  // When the whole answer is folded only results that need attention remain.
  @Prop richOnly: boolean = false;
  onResume: (id: string) => void = () => {};
  onInspect: () => void = () => {};
  onLinuxTask?: (execution: ToolExecutionViewModel) => void;

  // Resolved from the message on every render so a growing group never shows a stale snapshot.
  private items(): ProcessItem[] {
    return this.message.timeline.find((entry: TimelineEntry) => entry.key === this.groupKey)?.items || [];
  }
  private toolAt(item: ProcessItem): ToolExecutionViewModel | undefined {
    return item.tool < 0 ? undefined : this.message.stepViews[item.step]?.tools[item.tool];
  }
  private richTools(): ToolExecution[] {
    const tools: ToolExecution[] = [];
    for (const item of this.items()) {
      const tool = this.toolAt(item);
      if (tool) { tools.push(...persistentTools([tool])); }
    }
    return tools;
  }
  private thinkingNow(step: number): boolean {
    const value = this.message.stepViews[step];
    return this.message.status === 'generating' && step === this.message.stepViews.length - 1 &&
      value.tools.length === 0 && value.content.trim().length === 0;
  }

  build() {
    Column({ space: Space.xs }) {
      if (!this.richOnly) {
        ForEach(this.items(), (item: ProcessItem) => {
          if (item.tool < 0) {
            ThinkingDisclosure({ step: this.message.stepViews[item.step],
              disclosure: this.message.disclosures.get('thinking-' + item.step), streaming: this.thinkingNow(item.step),
              identity: this.message.id + '-' + item.step, onInspect: () => { this.message.processOpen = true; this.onInspect(); } })
          } else if (this.toolAt(item)) {
            ToolRow({ execution: this.toolAt(item) as ToolExecutionViewModel, webEnabled: this.webEnabled, onLinuxTask: this.onLinuxTask,
              disclosure: this.message.disclosures.get('tool-' + (this.toolAt(item) as ToolExecutionViewModel).call.id),
              onInspect: () => { this.message.processOpen = true; this.onInspect(); } })
          }
        }, (item: ProcessItem) => item.step + '-' + item.tool)
      }
      ForEach(this.richTools(), (tool: ToolExecution) => {
        RichToolResult({ toolName: tool.call.function.name, status: tool.status, output: tool.output,
          callId: tool.call.id, onResume: this.onResume })
      }, (tool: ToolExecution) => tool.call.id)
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}

export type MemoryAction = 'extract' | 'manual' | 'review';

@Component
export struct MessageBubble {
  @Prop modelName: string = '';
  onGuideLink?: (id: string) => void;
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop latestPreviewIds: string[] = [];
  @Prop @Watch('syncWorkflow') turnStatus: string = '';
  @State private settled: boolean = false;
  @State private workflowCollapsed: boolean = false;
  @Prop sendOrigin: SendOrigin | undefined = undefined;
  onSendReady: () => void = () => {};
  onSendFinish: () => void = () => {};
  @Prop readingMessageId: string = '';
  @Prop located: boolean = false;
  @Prop findText: string = '';
  @Prop hitAnchor: string = '';
  onCodeLayout?: (selected: boolean, collapsedTop?: number) => void;
  onLinuxCode?: (language: string, source: string) => void;
  private promptText?: TextOptions;
  onRead: (id: string) => void = () => {};
  @Prop webEnabled: boolean = false;
  @Prop workspaceRoot: string = '';
  readImageReference?: (path: string, signal: Cancellation) => Promise<Uint8Array>;
  onOpenFile?: (path: string, annotation?: FileAnnotation) => void = undefined;
  onOpenImage: (path: string) => void = () => {};
  onOpenImageReference: (path: string) => void = () => {};
  @Prop previewInspectable: boolean = false;
  @Prop inspectedPreviewId: string = '';
  onInspectPreview: (messageId: string, previewId: string) => void = () => {};
  @Prop actionsEnabled: boolean = true;
  @Prop desktop: boolean = false;
  @State private actionsHovered: boolean = false;
  @State private focusedAction: string = '';
  @State private experience: ExperiencePlan = experiencePlan;
  onRegenerate: (id: string) => void = () => {};
  @Prop uiAvailable: boolean = false;
  onUi: (key: string, values: UiValues, action: string) => Promise<UiValues> = async () => { throw new Error('Interactive UI handler is not connected'); };
  @ObjectLink message: MessageViewModel;
  @Prop canEdit: boolean = true;
  @Prop editBubbleHidden: boolean = false;
  onEdit: (id: string) => void = () => {};
  onVersion: (id: string, version: number) => void = () => {};
  onFork: (id: string) => void = () => {};
  @Prop savedMemoryCount: number = 0;
  onRemember: (messageId: string, action: MemoryAction, selection?: string) => void = () => {};
  onReference: (text: string) => void = () => {};
  onResume: (id: string) => void = () => {};
  onInspect: () => void = () => {};
  onLinuxTask?: (execution: ToolExecutionViewModel) => void;
  @State private documentOpen: boolean = false;
  private pendingSelection: string = '';
  @State private documentName: string = '';
  @State private documentText: string = '';
  @State private selectingText: boolean = false;
  @State private previewPath: string = '';
  @State private previewing: boolean = false;
  @State private previewAnchorId: string = '';
  private previewZoomed: boolean = false;
  @State private branchInteracting: boolean = false;
  @State private copiedId: string = '';
  private copyTimer: number = -1;
  private copySequence: number = 0;
  private answerProjections: Map<number, AnswerStepProjection> = new Map();

  private timeline(): TimelineEntry[] { return this.message.timeline; }
  aboutToAppear(): void {
    this.settled = this.turnStatus === 'complete';
    if (this.message.role === 'user') { this.promptText = { controller: new TextController() }; }
  }

  aboutToDisappear(): void {
    this.copySequence++;
    clearTimeout(this.copyTimer);
    this.copiedId = '';
  }

  private generatedImages(): ImageDelivery[] {
    const latest = latestImageDelivery(this.message.stepViews, this.turnStatus === 'generating');
    return latest ? [latest] : [];
  }

  private generatedImagePath(delivery: ImageDelivery): string {
    const latest = latestImageDelivery(this.message.stepViews, this.turnStatus === 'generating');
    if (latest?.id === delivery.id) { return latest.path; }
    if (delivery.path) { return delivery.path; }
    // A card created as a placeholder may be leaving after its path has already been published.
    const index = Number(delivery.id.slice(0, delivery.id.indexOf('-')));
    const previous = latestImageDelivery(this.message.stepViews.slice(0, index + 1), false);
    return previous?.id === delivery.id ? previous.path : '';
  }
  private workflowDuration(): number {
    if (this.appearance.effectStrength <= 0) { return 0; }
    return this.desktop || this.appearance.effectStrength <= 0.35 ? Motion.fast : Motion.medium;
  }
  private syncWorkflow(): void {
    this.getUIContext().animateTo({ duration: this.workflowDuration(), curve: Motion.standard }, () => {
      this.settled = this.turnStatus === 'complete';
      // Interrupted work remains visible, including errors and pending questions.
      if (this.turnStatus !== 'generating') { this.workflowCollapsed = false; }
    });
  }
  // A finished answer folds its narration and process behind the elapsed time so the reply leads on a phone screen.
  private foldable(): boolean { return this.settled && foldsToAnswer(this.timeline()); }
  private folded(): boolean { return this.workflowCollapsed || (this.foldable() && !this.message.processOpen); }
  private workflowLabel(): string {
    const phase = turnPhase(this.message.status, this.message.stepViews);
    if (phase === 'tools') {
      for (const step of this.message.stepViews) {
        const tool = step.tools.find(activeTool);
        if (tool) { return t('正在{0}', [toolTitle(tool.call.function.name)]); }
      }
    }
    if (phase === 'answer') { return t('正在生成回答'); }
    if (phase === 'thinking') { return t('正在思考'); }
    if (phase === 'retry') { return t('正在重试'); }
    if (phase === 'generating' || phase === 'waiting') { return t('等待模型响应'); }
    if (phase === 'stopped') { return t('已停止'); }
    if (phase === 'failed') { return t('未完成'); }
    return this.processSummary();
  }
  private workflowVisible(): boolean {
    return this.message.status === 'generating' || this.message.stepViews.length > 0;
  }
  private traceEntry(entry: TimelineEntry): boolean {
    const entries = this.timeline();
    return entry.kind !== 'steering' && !(entry.kind === 'text' && entries[entries.length - 1]?.key === entry.key);
  }
  private traceState(entry: TimelineEntry): string {
    const live = this.timeline().find((item: TimelineEntry) => item.key === entry.key) || entry;
    return workflowEntryState(live, this.message.stepViews, this.message.status);
  }
  private entryVisible(entry: TimelineEntry, index: number, count: number): boolean {
    if (!this.folded()) { return true; }
    if (entry.kind === 'text') { return index === count - 1 || stepDisplayContent(this.message.stepViews[entry.step]).includes('```tinybot-ui'); }
    if (entry.kind !== 'process') { return true; }
    // Empty folded groups must not mount: the parent Column adds spacing even to empty children.
    const live = this.timeline().find((item: TimelineEntry) => item.key === entry.key) || entry;
    return live.items.some((item: ProcessItem) => {
      const tool = this.message.stepViews[item.step]?.tools[item.tool];
      return tool !== undefined && persistentTool(tool);
    });
  }
  private answerProjection(index: number): AnswerStepProjection {
    const id = this.message.id;
    const steps = this.message.stepViews;
    const step = steps[index];
    const content = step?.content || '';
    const status = this.message.status;
    const latest = this.latestPreviewIds;
    const previous = this.answerProjections.get(index);
    if (previous && previous.messageId === id && previous.steps === steps && previous.content === content &&
      previous.status === status && previous.latest === latest) { return previous; }
    // Keyed ArkUI callbacks can read current parts without reparsing the reply for
    // each property. Streaming updates may change text within the same step.
    const parser = previous?.messageId === id ? previous.parser : new AnswerReferenceParser();
    const projection: AnswerStepProjection = { messageId: id, steps: steps, content: content, status: status, latest: latest,
      parts: step ? publishedAnswerParts(id, steps, index, status, latest, parser) : [],
      previews: step ? stepPreviews(id, step, index, latest) : [], parser: parser };
    this.answerProjections.set(index, projection);
    return projection;
  }
  private answerParts(index: number): PublishedAnswerPart[] {
    return this.answerProjection(index).parts;
  }
  private answerPreviews(index: number): PublishedPreview[] {
    return this.answerProjection(index).previews;
  }
  private processSummary(): string {
    const elapsed = elapsedMs(this.message.steps);
    return elapsed > 0 ? t('用时 {0}', [durationLabel(elapsed)])
      : t('执行记录 · {0} 次操作', [summarizeProcess(this.message.stepViews).operations]);
  }
  private failures(): number { return summarizeProcess(this.message.stepViews).failures; }
  // A new step has started but the model has not produced anything for it yet.
  private awaitingModel(): boolean {
    const steps = this.message.stepViews;
    const last = steps[steps.length - 1];
    return this.message.status === 'generating' && last !== undefined && last.tools.length === 0 &&
      last.content.trim().length === 0 && last.reasoningContent.trim().length === 0;
  }

  private retryStatus(): string {
    const steps = this.message.stepViews;
    const retries = steps[steps.length - 1]?.retries || [];
    const last = retries[retries.length - 1];
    if (!this.awaitingModel() || !last) { return ''; }
    return last.waiting ? t('连接暂时失败，{0} 秒后重试（{1}/2），可随时停止。', [last.delayMs / 1000, last.attempt]) : t('正在重试（{0}/2）', [last.attempt]);
  }

  private async copy(inline: boolean = false): Promise<void> {
    const request = ++this.copySequence;
    const id = this.message.id;
    try {
      await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, this.message.content));
    } catch (_) {
      if (request === this.copySequence) {
        this.copiedId = '';
        this.getUIContext().getPromptAction().showToast({ systemMaterial: this.appearance.surface, message: t("复制失败，请长按文本选择复制。") });
      }
      return;
    }
    this.experience.action(id, 'copied');
    if (request !== this.copySequence || id !== this.message.id) { return; }
    if (inline) {
      clearTimeout(this.copyTimer);
      this.copiedId = id;
      this.copyTimer = setTimeout(() => { this.copiedId = ''; }, 1500);
    } else {
      this.getUIContext().getPromptAction().showToast({ systemMaterial: this.appearance.surface, message: t("已复制") });
    }
  }

  private images(): Attachment[] { return this.message.attachments.filter((item) => item.mime === 'image/jpeg' && !item.browserAnnotation); }
  private files(): Attachment[] { return this.message.attachments.filter((item) => item.mime !== 'image/jpeg'); }
  private imageAnchor(item: Attachment, group: string): string {
    return 'chat-image-' + this.message.id + ':' + group + ':' + item.id;
  }

  private sharedImageId(item: Attachment, group: string): string {
    return this.previewAnchorId === this.imageAnchor(item, group) ? this.previewAnchorId : '';
  }

  private preview(item: Attachment, group: string = ''): void {
    if (this.previewing) { return; }
    const strength = this.appearance.effectStrength;
    this.previewPath = Attachments.path(item);
    this.previewZoomed = false;
    this.previewAnchorId = strength > 0.35 && group ? this.imageAnchor(item, group) : '';
    if (strength === 0) { this.previewing = true; return; }
    this.getUIContext().animateTo({ duration: strength <= 0.35 ? Motion.desktop : Motion.medium, curve: Motion.standard },
      () => { this.previewing = true; });
  }

  private previewAnchorVisible(): boolean {
    if (!this.previewAnchorId || this.previewZoomed) { return false; }
    const components = this.getUIContext().getComponentUtils();
    const image = components.getRectangleById(this.previewAnchorId);
    const list = components.getRectangleById('message-list');
    return !!image && !!list && image.size.width > 0 && image.size.height > 0 && list.size.width > 0 && list.size.height > 0 &&
      image.windowOffset.x < list.windowOffset.x + list.size.width && image.windowOffset.x + image.size.width > list.windowOffset.x &&
      image.windowOffset.y < list.windowOffset.y + list.size.height && image.windowOffset.y + image.size.height > list.windowOffset.y;
  }

  private closePreview(): void {
    if (!this.previewing) { return; }
    const strength = this.appearance.effectStrength;
    if (strength <= 0.35 || !this.previewAnchorVisible()) { this.previewAnchorId = ''; }
    if (strength === 0) { this.previewing = false; return; }
    this.getUIContext().animateTo({ duration: strength <= 0.35 ? Motion.desktop : Motion.fast, curve: Motion.standard,
      onFinish: () => { if (!this.previewing) { this.previewAnchorId = ''; } } }, () => { this.previewing = false; });
  }
  private selectText(): void {
    this.pendingSelection = '';
    this.selectingText = true; this.documentName = t('消息文本'); this.documentText = this.message.content; this.documentOpen = true;
  }
  private finishSelection(): void {
    const selection = this.pendingSelection;
    this.pendingSelection = '';
    if (selection) { this.onRemember(this.message.id, 'manual', selection); }
  }
  @Builder
  documentViewer() {
    DocumentPreview({ name: this.documentName, content: this.documentText, messageText: this.selectingText,
      canRemember: this.actionsEnabled, onRemember: (value: string) => { this.pendingSelection = value; },
      onReference: this.onReference, onClose: () => { this.documentOpen = false; } })
  }

  @Builder
  actions() {
    Menu() {
      if (this.message.content.length > 0) {
        MenuItem(() => materialMenuContent.bind(this)({ label: t("复制"), icon: $r('sys.symbol.rectangle_on_rectangle') }))
          .onClick(() => this.copy())
        MenuItem(() => materialMenuContent.bind(this)({ label: t('选择文本'), icon: $r('sys.symbol.rectangle_line_2_right_viewfinder') })).onClick(() => this.selectText())
      }
      if (this.message.role === 'user') {
        MenuItem(() => materialMenuContent.bind(this)({ label: t('改写'), icon: $r('sys.symbol.square_and_pencil') }))
          .enabled(this.actionsEnabled && this.canEdit).onClick(() => this.onEdit(this.message.id))
      } else {
        MenuItem(() => materialMenuContent.bind(this)({ label: t("从这里创建分支"), icon: $r('app.media.message_branch'), image: true }))
          .enabled(this.actionsEnabled).onClick(() => this.onFork(this.message.id))
      }
      if (this.message.role === 'assistant' && this.message.status !== 'generating') {
        if (this.message.content.trim().length > 0) {
          MenuItem(() => materialMenuContent.bind(this)({ label: this.readingMessageId === this.message.id ? t('停止朗读') : t('朗读回答'),
            icon: this.readingMessageId === this.message.id ? $r('sys.symbol.stop_circle_fill') : $r('sys.symbol.speaker_wave_2') }))
            .id('read-answer-' + this.message.id).onClick(() => this.onRead(this.message.id))
        }
        MenuItem(() => materialMenuContent.bind(this)({ label: t('重新生成（保留原回答）'), icon: $r('sys.symbol.arrow_clockwise') }))
          .enabled(this.actionsEnabled && this.canEdit).onClick(() => this.onRegenerate(this.message.id))
      }
      if (this.message.content.length > 0) {
        MenuItem(() => materialMenuContent.bind(this)({ label: t("提炼为记忆…"), icon: $r('sys.symbol.lightbulb') }))
          .enabled(this.actionsEnabled).onClick(() => this.onRemember(this.message.id, 'extract'))
        MenuItem(() => materialMenuContent.bind(this)({ label: t('手动记下…'), icon: $r('sys.symbol.pencil_tip') }))
          .enabled(this.actionsEnabled).onClick(() => this.onRemember(this.message.id, 'manual'))
      }
    }
  }

  @Builder
  viewer() {
    ImageViewer({ source: 'file://' + this.previewPath, sharedImageId: this.previewAnchorId, animateCover: true,
      onZoomChanged: (zoomed: boolean) => { this.previewZoomed = zoomed; }, onClose: () => this.closePreview() })
  }

  @Builder
  actionButton(icon: Resource, label: string, compId: string, action: () => void,
    enabled: () => boolean = () => true, iconKind: 'symbol' | 'branch' | 'reading' | 'copy' = 'symbol',
    secondary: boolean = false) {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      if (iconKind === 'branch') {
        AnimatedIcon({ iconName: 'branch', interacting: this.branchInteracting && enabled() })
      } else {
        SymbolGlyph(iconKind === 'copy' && this.copiedId === this.message.id ? $r('sys.symbol.checkmark_circle_fill') :
          iconKind === 'reading' && this.readingMessageId === this.message.id ? $r('sys.symbol.stop_circle_fill') : icon)
          .fontSize(this.desktop ? 16 : 18).fontColor([iconKind === 'copy' && this.copiedId === this.message.id ?
            this.appearance.accent : $r('app.color.text_secondary')])
      }
    }.fontFamily(this.appearance.fontFamily).id(compId).width(this.desktop ? 32 : 36).height(this.desktop ? 32 : 44).padding(0).borderRadius(8).enabled(enabled())
      .backgroundColor(Color.Transparent).hoverEffect(HoverEffect.Highlight)
      .clickEffect(this.appearance.effectStrength > 0 && enabled() ? Motion.press : null)
      .opacity(!secondary || this.actionsHovered || this.focusedAction || this.readingMessageId === this.message.id ? 1 : 0)
      .hitTestBehavior(!secondary || this.actionsHovered || this.focusedAction || this.readingMessageId === this.message.id ?
        HitTestMode.Default : HitTestMode.None)
      .animation({ duration: this.appearance.effectStrength > 0 ? Motion.desktop : 0, curve: Motion.standard })
      .onFocus(() => { this.focusedAction = compId; })
      .onBlur(() => { if (this.focusedAction === compId) { this.focusedAction = ''; } })
      .bindTips(iconKind === 'reading' && this.readingMessageId === this.message.id ? t('停止朗读') : label, { appearingTime: 550 })
      .onHover((hovered: boolean) => { if (iconKind === 'branch') { this.branchInteracting = hovered; } })
      .onTouch((event: TouchEvent) => {
        if (iconKind !== 'branch') { return; }
        if (event.type === TouchType.Down) { this.branchInteracting = true; }
        else if (event.type === TouchType.Up || event.type === TouchType.Cancel) { this.branchInteracting = false; }
      })
      .accessibilityText(iconKind === 'copy' && this.copiedId === this.message.id ? t('已复制') :
        iconKind === 'reading' && this.readingMessageId === this.message.id ? t('停止朗读') : label).onClick(action)
  }

  // Stamps model output at the far end of its action row, on the same line as the controls.
  @Builder
  aiMark() {
    Text('AI').fontFamily(this.appearance.fontFamily).fontSize(11).fontWeight(FontWeight.Bold).letterSpacing(0.8)
      .fontColor($r('app.color.ai_mark')).id('ai-mark-' + this.message.id)
  }

  @Builder
  savedMemory() {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 4 }) {
        SymbolGlyph($r('sys.symbol.lightbulb')).fontSize(15).fontColor([this.appearance.accent])
        Text(t('记忆 {0}', [this.savedMemoryCount])).fontFamily(this.appearance.fontFamily)
          .fontSize(Font.caption).fontWeight(FontWeight.Medium).fontColor(this.appearance.accent)
      }.height(27).padding({ left: 8, right: 10 }).borderRadius(14)
        .backgroundColor(gradientColor(this.appearance.accent, 0.09))
    }.id('saved-memory-' + this.message.id).height(this.desktop ? 34 : 44).padding({ left: 3, right: 3 })
      .backgroundColor(Color.Transparent).borderRadius(18)
      .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
      .transition(this.appearance.effectStrength > 0 ? Motion.pop() : TransitionEffect.IDENTITY)
      .accessibilityText(t('查看这条消息的 {0} 条记忆', [this.savedMemoryCount]))
      .bindTips(t('查看已保存的记忆'), { appearingTime: 550 })
      .onClick(() => this.onRemember(this.message.id, 'review'))
  }

  private rateAnswer(id: string, rating: ResponseRating): void {
    try { this.experience.rate(id, rating); }
    catch (error) {
      this.getUIContext().getPromptAction().showToast({ systemMaterial: this.appearance.surface,
        message: t('无法保存回答评价：{0}', [(error as Error).message]) });
    }
  }

  @Builder
  feedbackMenu() {
    Menu() {
      MenuItem(() => materialMenuContent.bind(this)({ label: this.experience.feedback(this.message.id) === 'good' ? t('取消好评') : t('回答不错'),
        icon: $r('sys.symbol.hand_thumbsup'),
        selected: this.experience.feedback(this.message.id) === 'good' }))
        .id('feedback-good-' + this.message.id).onClick(() => this.rateAnswer(this.message.id, 'good'))
      MenuItem(() => materialMenuContent.bind(this)({ label: this.experience.feedback(this.message.id) === 'bad' ? t('取消差评') : t('回答不佳'),
        icon: $r('sys.symbol.hand_thumbsdown'),
        selected: this.experience.feedback(this.message.id) === 'bad' }))
        .id('feedback-bad-' + this.message.id).onClick(() => this.rateAnswer(this.message.id, 'bad'))
    }
  }

  @Builder
  feedbackButton() {
    Button({ type: ButtonType.Normal }) {
      if (this.experience.feedback(this.message.id)) {
        SymbolGlyph(this.experience.feedback(this.message.id) === 'good' ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsdown_fill'))
          .fontSize(this.desktop ? 16 : 18).fontColor([this.appearance.accent])
      } else {
        SymbolGlyph($r('sys.symbol.hand_thumbsup')).fontSize(this.desktop ? 16 : 18)
          .fontColor([$r('app.color.text_secondary')])
      }
    }.id('feedback-' + this.message.id).width(this.desktop ? 32 : 36).height(this.desktop ? 32 : 44)
      .padding(0).borderRadius(8).backgroundColor(Color.Transparent).hoverEffect(HoverEffect.Highlight)
      .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
      .accessibilityText(this.experience.feedback(this.message.id) === 'good' ? t('回答不错') : this.experience.feedback(this.message.id) === 'bad' ? t('回答不佳') : t('评价回答'))
      .bindTips(t('评价回答'), { appearingTime: 550 })
      .bindMenu(this.feedbackMenu, { systemMaterial: this.appearance.menu, mask: false })
  }

  @Builder
  messageActions() {
    Row() {
      Flex({ wrap: FlexWrap.Wrap, justifyContent: this.message.role === 'user' ? FlexAlign.End : FlexAlign.Start }) {
        if (this.message.content.length > 0) {
          this.actionButton($r('sys.symbol.rectangle_on_rectangle'), t('复制'), 'copy-' + this.message.id, () => this.copy(true),
            () => true, 'copy')
          if (!this.desktop) {
            this.actionButton($r('sys.symbol.rectangle_line_2_right_viewfinder'), t('选择文本'), 'select-text-' + this.message.id, () => this.selectText())
          }
        }
        if (this.message.role === 'assistant' && this.experience.feedback(this.message.id) !== undefined) {
          this.feedbackButton()
        }
        if (!this.desktop && this.message.role === 'assistant' && this.message.content.trim().length > 0) {
          this.actionButton($r('sys.symbol.speaker_wave_2'), t('朗读回答'), 'read-answer-' + this.message.id,
            () => this.onRead(this.message.id), () => true, 'reading')
        }
        if (this.message.role === 'user') {
          this.actionButton($r('sys.symbol.square_and_pencil'), t('改写'), 'edit-' + this.message.id,
            () => this.onEdit(this.message.id), () => this.actionsEnabled && this.canEdit)
        } else {
          this.actionButton($r('sys.symbol.arrow_clockwise'), t('重新生成（保留原回答）'), 'regenerate-' + this.message.id,
            () => this.onRegenerate(this.message.id), () => this.actionsEnabled && this.canEdit)
          if (!this.desktop) {
            this.actionButton($r('app.media.message_branch'), t('分支'), 'fork-' + this.message.id,
              () => this.onFork(this.message.id), () => this.actionsEnabled, 'branch')
          }
        }
        if (this.savedMemoryCount > 0) {
          this.savedMemory()
        } else if (!this.desktop && this.message.role === 'assistant' && this.message.content.length > 0) {
          this.actionButton($r('sys.symbol.lightbulb'), t('提炼为记忆…'), 'remember-' + this.message.id,
            () => this.onRemember(this.message.id, 'extract'), () => this.actionsEnabled)
        }
        if (this.message.versionCount > 1) {
          Row() {
            this.versionArrow(-1)
            Text((this.message.versionIndex + 1) + ' / ' + this.message.versionCount)
              .fontFamily(this.appearance.fontFamily).fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
            this.versionArrow(1)
          }
        }
        if (this.desktop) {
          Button({ type: ButtonType.Normal }) {
            SymbolGlyph($r('sys.symbol.ellipsis_circle')).fontSize(16).fontColor([$r('app.color.text_secondary')])
          }.id('message-actions-' + this.message.id).width(32).height(32).padding(0).borderRadius(8)
            .backgroundColor(Color.Transparent).accessibilityText(t('更多操作')).bindTips(t('更多操作'), { appearingTime: 550 })
            .hoverEffect(HoverEffect.Highlight).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
            .bindMenu(this.actions, { systemMaterial: this.appearance.menu, mask: false })
          // Keep copy, edit/retry and the menu in the same place as the pointer crosses replies.
          if (this.message.role === 'assistant') {
            if (this.message.content.trim().length > 0) {
              this.actionButton($r('sys.symbol.speaker_wave_2'), t('朗读回答'), 'read-answer-' + this.message.id,
                () => this.onRead(this.message.id), () => true, 'reading', true)
            }
            this.actionButton($r('app.media.message_branch'), t('分支'), 'fork-' + this.message.id,
              () => this.onFork(this.message.id), () => this.actionsEnabled, 'branch', true)
            if (this.savedMemoryCount === 0 && this.message.content.length > 0) {
              this.actionButton($r('sys.symbol.lightbulb'), t('提炼为记忆…'), 'remember-' + this.message.id,
                () => this.onRemember(this.message.id, 'extract'), () => this.actionsEnabled, 'symbol', true)
            }
          }
        }
      }.layoutWeight(1).margin({ left: this.message.role === 'user' ? 0 : -2 })
      if (this.message.role === 'assistant') {
        this.aiMark()
      }
    }.width('100%').alignItems(VerticalAlign.Center).margin({ top: this.message.role === 'user' ? 0 : -6 })
  }

  @Builder
  versionArrow(delta: number) {
    Button({ type: ButtonType.Normal }) {
      Chevron({ pointing: delta < 0 ? 'left' : 'right', subtle: true })
    }.id((delta < 0 ? 'previous-version-' : 'next-version-') + this.message.id)
      .width(36).height(this.desktop ? 34 : 44).padding(0).borderRadius(8).backgroundColor(Color.Transparent)
      .accessibilityText(delta < 0 ? t('上一个版本') : t('下一个版本'))
      .enabled(this.actionsEnabled && this.message.versionIndex + delta >= 0 && this.message.versionIndex + delta < this.message.versionCount)
      .onClick(() => this.onVersion(this.message.id, this.message.versionIndex + delta))
  }

  @Builder
  userMessage() {
    Column({ space: 6 }) {
      SendBubbleMotion({ origin: this.sendOrigin, bubbleId: 'sent-bubble-' + this.message.id,
        onReady: this.onSendReady, onFinish: this.onSendFinish }) {
      ForEach(this.message.references, (item: ThreadReference) => {
        ThreadReferenceCard({ reference: item })
      }, (item: ThreadReference) => item.threadId)
      ForEach(this.message.attachments.filter((item) => !!item.browserAnnotation), (item: Attachment) => {
        BrowserAnnotationCard({ item: item, onPreview: () => this.preview(item) })
      }, (item: Attachment) => item.id)
      if (this.images().length === 1) {
        Image('file://' + Attachments.path(this.images()[0])).width(200).constraintSize({ maxHeight: 260 })
          .id(this.imageAnchor(this.images()[0], 'message'))
          .geometryTransition(this.sharedImageId(this.images()[0], 'message'), { follow: true })
          .transition(TransitionEffect.OPACITY)
          .objectFit(ImageFit.Contain).borderRadius(Radius.lg).backgroundColor($r('app.color.surface_variant'))
          .accessibilityText(this.images()[0].name).onClick(() => this.preview(this.images()[0], 'message'))
      } else if (this.images().length > 1) {
        Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.End }) {
          ForEach(this.images(), (item: Attachment) => {
            Image('file://' + Attachments.path(item)).width(108).height(108).objectFit(ImageFit.Contain)
              .id(this.imageAnchor(item, 'message')).geometryTransition(this.sharedImageId(item, 'message'), { follow: true })
              .transition(TransitionEffect.OPACITY)
              .borderRadius(Radius.md).margin(2).backgroundColor($r('app.color.surface_variant'))
              .accessibilityText(item.name).onClick(() => this.preview(item, 'message'))
          }, (item: Attachment) => item.id)
        }.width(224)
      }
      ForEach(this.files(), (item: Attachment) => {
        Row({ space: Space.sm }) {
          SymbolGlyph(filePreviewIcon(item.name)).fontSize(20).fontColor([this.appearance.accent]).accessibilityLevel('no')
          Column({ space: 1 }) {
            Text(item.name).fontFamily(this.appearance.fontFamily).fontSize(13).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              .fontColor($r('app.color.text_primary'))
            Text(fileSize(item.size)).fontFamily(this.appearance.fontFamily).fontSize(11).fontColor($r('app.color.text_tertiary'))
          }.alignItems(HorizontalAlign.Start).flexShrink(1)
        }.padding({ left: 10, right: 12, top: 8, bottom: 8 }).borderRadius(Radius.md)
        .backgroundColor($r('app.color.surface')).border({ width: 0.5, color: $r('app.color.divider') })
        .constraintSize({ maxWidth: 240 })
        .onClick(() => {
          if (item.original) { this.onOpenFile?.(item.path); return; }
          this.selectingText = false; this.documentName = item.name; this.documentText = item.text || ''; this.documentOpen = true;
        })
      }, (item: Attachment) => item.id)
      if (this.message.annotations.length > 0) {
        FileAnnotationList({ items: this.message.annotations, onOpenFile: this.onOpenFile })
      }
      if (this.message.content.length > 0) {
        Text(undefined, this.promptText) {
          if (this.findText) {
            ForEach(markMatches([{ text: this.message.content, kind: 'text', url: '' }], this.findText), (span: MarkdownSpan) => {
              Span(span.text).textBackgroundStyle({ color: span.marked ? this.appearance.accentGlow : Color.Transparent, radius: 4 })
            })
          } else {
            Span(this.message.content)
          }
        }.id('turn-message-bubble-' + this.message.id)
          .customProperty('conversation-text', this.findText && this.promptText ?
            new TextMatchLayout(this.promptText, this.message.content, this.findText, 10) : undefined)
          .fontFamily(this.appearance.fontFamily).fontSize(Font.body).lineHeight(24)
          .fontColor($r('app.color.text_primary')).copyOption(this.desktop ? CopyOptions.LocalDevice : CopyOptions.None)
          .padding({ left: 14, right: 14, top: 10, bottom: 10 })
          .borderRadius({ topLeft: 20, topRight: 20, bottomLeft: 20, bottomRight: 6 })
          .backgroundColor(this.appearance.userBubble)
          .outline({ width: this.located ? 1.5 : 0, color: this.appearance.accentOutline,
            radius: { topLeft: 20, topRight: 20, bottomLeft: 20, bottomRight: 6 } })
          .animation(this.appearance.effectStrength > 0 ? { duration: Motion.fast, curve: Motion.standard } : null)
          .opacity(this.editBubbleHidden ? 0 : 1)
      }
      if (this.message.error.length > 0) {
        Text(this.message.error).fontFamily(this.appearance.fontFamily).fontSize(Font.caption).fontColor($r('app.color.danger'))
      }
      }
      Column() { this.messageActions() }.width('100%').opacity(this.sendOrigin ? 0 : 1)
        .animation(this.appearance.effectStrength > 0 ? { duration: Motion.fast, curve: Motion.standard } : null)
    }.width('100%').alignItems(HorizontalAlign.End).padding({ left: 48 })
  }

  @Builder
  steering(index: number) {
    Column({ space: 4 }) {
      Text(t("追加指令")).fontFamily(this.appearance.fontFamily).fontSize(11).fontColor($r('app.color.text_secondary'))
      ForEach(this.message.stepViews[index]?.steering?.attachments || [], (item: Attachment) => {
        if (item.browserAnnotation) {
          BrowserAnnotationCard({ item: item, onPreview: () => this.preview(item) })
        } else if (item.mime === 'image/jpeg') {
          Image('file://' + Attachments.path(item)).width(200).constraintSize({ maxHeight: 260 }).objectFit(ImageFit.Contain)
            .id(this.imageAnchor(item, 'steering-' + index))
            .geometryTransition(this.sharedImageId(item, 'steering-' + index), { follow: true })
            .transition(TransitionEffect.OPACITY)
            .borderRadius(Radius.md).accessibilityText(item.name).onClick(() => this.preview(item, 'steering-' + index))
        } else { Text(item.name).fontFamily(this.appearance.fontFamily).fontSize(12).fontColor($r('app.color.text_secondary')) }
      }, (item: Attachment) => item.id)
      if (this.message.stepViews[index]?.steering?.annotations?.length) {
        FileAnnotationList({ items: this.message.stepViews[index]?.steering?.annotations || [], onOpenFile: this.onOpenFile })
      }
      if (this.message.stepViews[index]?.steering?.text) {
        Text(this.message.stepViews[index]?.steering?.text || '').fontFamily(this.appearance.fontFamily).fontSize(15).lineHeight(22)
          .copyOption(CopyOptions.LocalDevice).fontColor($r('app.color.text_primary'))
      }
    }
    .alignItems(HorizontalAlign.Start).padding({ left: 14, right: 14, top: 8, bottom: 10 })
    .constraintSize({ maxWidth: '85%' }).borderRadius(Radius.md).backgroundColor(this.appearance.userBubble)
    .alignSelf(ItemAlign.End)
  }

  @Builder
  workflowRail(entry: TimelineEntry) {
    if (this.traceEntry(entry) && !this.folded()) {
      Column() {
        Column().width(1).height('100%').backgroundColor($r('app.color.divider'))
      }.width(16).height('100%').padding({ top: entry.kind === 'process' ? 28 : 24, bottom: 2 })
    }
  }

  @Builder
  assistantMessage() {
    Column({ space: 6 }) {
      ForEach(this.images(), (item: Attachment) => {
        Image('file://' + Attachments.path(item)).width('100%').constraintSize({ maxHeight: 320 }).objectFit(ImageFit.Contain)
          .id(this.imageAnchor(item, 'reply')).geometryTransition(this.sharedImageId(item, 'reply'), { follow: true })
          .transition(TransitionEffect.OPACITY)
          .borderRadius(Radius.md).onClick(() => this.preview(item, 'reply'))
      }, (item: Attachment) => item.id)
      Row({ space: Space.sm }) {
        Image($r('app.media.tinybot')).width(22).height(22)
        Text('Tinybot').fontFamily(this.appearance.fontFamily).fontSize(13).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
        if (this.located) {
          Text(t('当前定位')).fontSize(11).fontFamily(this.appearance.fontFamily).fontColor(this.appearance.onAccentContainer)
            .padding({ left: 7, right: 7, top: 2, bottom: 2 }).backgroundColor(this.appearance.accentContainer).borderRadius(10)
            .transition(this.appearance.effectStrength > 0 ? Motion.rise(0, 3) : TransitionEffect.IDENTITY)
        }
        if (this.message.modelRef) {
          Text(this.modelName || this.message.modelRef.modelId).fontFamily(this.appearance.fontFamily).fontSize(11).maxLines(1).layoutWeight(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor($r('app.color.text_tertiary'))
        } else {
          Blank()
        }
      }.width('100%')
      if (this.workflowVisible()) {
        Row({ space: 6 }) {
          ThinkingLine({ label: this.workflowLabel(), working: this.message.status === 'generating', compact: true,
            icon: this.message.status === 'failed' ? $r('sys.symbol.exclamationmark_circle') :
              this.message.status === 'stopped' ? $r('sys.symbol.stop_circle') :
              this.message.status === 'generating' ? $r('sys.symbol.lightbulb') : $r('sys.symbol.checkmark'),
            danger: this.message.status === 'failed' })
          Blank()
          if (this.failures() > 0) {
            Text(t('{0} 次失败', [this.failures()])).fontFamily(this.appearance.fontFamily).id('process-failures-' + this.message.id)
              .fontSize(12).fontColor($r('app.color.danger'))
          }
          if (this.message.status === 'generating') {
            Text(t("第 {0} 步", [Math.max(1, this.message.stepViews.length)])).fontFamily(this.appearance.fontFamily).fontSize(11)
              .fontColor($r('app.color.text_tertiary'))
          }
          if (this.timeline().length > 0 && (this.message.status === 'generating' || this.foldable())) {
            Stack({ alignContent: Alignment.Center }) {
              Chevron({ pointing: 'right', subtle: true })
            }.width(16).height(16).rotate({ angle: this.folded() ? 0 : 90 })
              .animation({ duration: this.workflowDuration(), curve: Motion.standard })
          }
        }.id('process-' + this.message.id).height(32).width('100%')
        .accessibilityText((this.folded() ? t("查看执行过程，") : t("收起执行过程")) + this.workflowLabel())
        .onClick(() => {
          if (!this.timeline().length || (this.message.status !== 'generating' && !this.foldable())) { return; }
          this.onInspect();
          this.getUIContext().animateTo({ duration: this.workflowDuration(), curve: Motion.standard }, () => {
            if (this.message.status === 'generating') {
              this.workflowCollapsed = !this.workflowCollapsed;
              this.message.processOpen = !this.workflowCollapsed;
            } else { this.message.processOpen = !this.message.processOpen; }
          });
        })
      }
      if (this.message.stepViews.length > 0) {
        ForEach(this.timeline(), (entry: TimelineEntry, index: number) => {
          if (this.entryVisible(entry, index, this.timeline().length)) {
            Row({ space: 10 }) {
              if (this.traceEntry(entry) && !this.folded()) {
                Column() {
                  if (this.traceState(entry) === 'active') {
                    LoadingProgress().width(14).height(14).color(this.appearance.accent).transition(Motion.loadingExit)
                  } else {
                    SymbolGlyph(this.traceState(entry) === 'failed' ? $r('sys.symbol.exclamationmark_circle') :
                      this.traceState(entry) === 'stopped' ? $r('sys.symbol.stop_circle') : $r('sys.symbol.checkmark'))
                      .fontSize(12).fontColor([this.traceState(entry) === 'failed' ? $r('app.color.danger') : $r('app.color.text_tertiary')])
                  }
                }.width(16).height(entry.kind === 'process' ? PROCESS_ROW_HEIGHT : 'auto')
                  .padding({ top: entry.kind === 'process' ? 0 : 5 }).justifyContent(FlexAlign.Center)
              }
              Column() {
              if (entry.kind === 'steering') {
                this.steering(entry.step)
              } else if (entry.kind === 'text') {
                ForEach(this.answerParts(entry.step), (part: PublishedAnswerPart, partIndex: number) => {
                if (this.answerParts(entry.step)[partIndex].kind === 'text') {
                InteractiveAnswer({ onGuideLink: this.onGuideLink, content: this.answerParts(entry.step)[partIndex].content, step: entry.step, selectable: this.desktop,
                  allowSurface: false, chatSpacing: true, findText: this.findText, hitAnchor: this.hitAnchor, onCodeLayout: this.onCodeLayout,
                  onLinuxCode: this.onLinuxCode,
                  validation: this.message.stepViews[entry.step]?.uiValidation || '',
                  saved: this.message.uiStates, presentation: this.message.uiPresentation, available: this.uiAvailable, onInteract: this.onUi,
                  streaming: this.message.status === 'generating' && entry.step === this.message.stepViews.length - 1,
                  interrupted: this.message.status === 'stopped' && entry.step === this.message.stepViews.length - 1 &&
                    partIndex === this.answerParts(entry.step).length - 1 })
                } else if (this.answerParts(entry.step)[partIndex].kind === 'preview') {
                  PublishedPreviewCard({ preview: this.answerParts(entry.step)[partIndex].preview as PublishedPreview, inline: true,
                    inspectable: this.previewInspectable, inspected: this.inspectedPreviewId === this.answerParts(entry.step)[partIndex].preview?.id,
                    onInspect: () => this.onInspectPreview(this.message.id, (this.answerParts(entry.step)[partIndex].preview as PublishedPreview).id),
                    saved: this.message.uiStates,
                    presentation: this.message.uiPresentation, available: this.uiAvailable, onInteract: this.onUi })
                } else if (this.answerParts(entry.step)[partIndex].kind === 'panel') {
                  PublishedPanelCard({ reference: this.answerParts(entry.step)[partIndex].panel as PublishedPanel })
                } else if (this.answerParts(entry.step)[partIndex].kind === 'error') {
                  Text(this.answerParts(entry.step)[partIndex].content).fontSize(13).fontColor($r('app.color.danger'))
                }
                }, (part: PublishedAnswerPart) => part.key)
                ForEach(this.answerPreviews(entry.step),
                  (preview: PublishedPreview) => {
                    PublishedPreviewCard({ preview: this.answerPreviews(entry.step).find((item) => item.id === preview.id) as PublishedPreview,
                      inspectable: this.previewInspectable, inspected: this.inspectedPreviewId === preview.id,
                      onInspect: () => this.onInspectPreview(this.message.id, preview.id),
                      saved: this.message.uiStates,
                      presentation: this.message.uiPresentation, available: this.uiAvailable, onInteract: this.onUi })
                  }, (preview: PublishedPreview) => preview.id)
              } else {
                ProcessGroup({ message: this.message, webEnabled: this.webEnabled, groupKey: entry.key, richOnly: this.folded(),
                  onResume: this.onResume, onInspect: this.onInspect, onLinuxTask: this.onLinuxTask })
              }
              }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            }.width('100%').alignItems(VerticalAlign.Top)
            .background(this.workflowRail(entry), { align: Alignment.TopStart })
            .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -4 }))
              .animation({ duration: this.workflowDuration(), curve: Motion.standard }))
          }
        }, (entry: TimelineEntry) => entry.key)
        if (this.retryStatus()) {
          Text(this.retryStatus()).fontFamily(this.appearance.fontFamily).fontSize(13).fontColor($r('app.color.text_secondary')).id('request-retry-' + this.message.id)
        }
      } else if (this.message.content.length > 0) {
        InteractiveAnswer({ onGuideLink: this.onGuideLink, content: this.message.content, saved: this.message.uiStates, presentation: this.message.uiPresentation,
          available: this.uiAvailable, onInteract: this.onUi, streaming: this.message.status === 'generating',
          interrupted: this.message.status === 'stopped', selectable: this.desktop, allowSurface: false,
          chatSpacing: true, findText: this.findText, hitAnchor: this.hitAnchor,
          onCodeLayout: this.onCodeLayout, onLinuxCode: this.onLinuxCode })
      }
      if (this.workspaceRoot) {
        Stack({ alignContent: Alignment.TopStart }) {
          ForEach(this.generatedImages(), (delivery: ImageDelivery) => {
            Stack({ alignContent: Alignment.TopStart }) {
              GeneratedImageCard({
                path: this.generatedImagePath(delivery) ? this.workspaceRoot + '/' + this.generatedImagePath(delivery) : '',
                ratio: delivery.ratio, cardId: 'generated-image-' + this.message.id + '-' + delivery.id,
                references: delivery.references || [], readReference: this.readImageReference,
                compareReference: delivery.compareReference || '',
                takeReveal: () => this.message.takeImageReveal(delivery.id),
                onOpen: () => {
                  const path = this.generatedImagePath(delivery);
                  if (path) { this.onOpenImage(path); }
                },
                onOpenReference: () => {
                  if (delivery.compareReference) { this.onOpenImageReference(delivery.compareReference); }
                }
              })
            }.width('100%').transition(this.appearance.effectStrength > 0 ?
              TransitionEffect.asymmetric(TransitionEffect.OPACITY.animation({ duration: 180, curve: Motion.standard }),
                TransitionEffect.OPACITY.animation({ duration: 220, curve: Motion.standard })) : TransitionEffect.IDENTITY)
          }, (delivery: ImageDelivery) => delivery.id)
        }.width('100%')
      }
      ForEach(deliveredFiles(this.message.stepViews).filter((file) => !file.generatedImage || !this.workspaceRoot), (file: PresentedFile) => {
        Button() {
          Column() {
            Row({ space: 12 }) {
              if (file.generatedImage) {
                SymbolGlyph($r('sys.symbol.picture')).fontSize(24).fontColor([this.appearance.accent]).accessibilityLevel('no')
              } else {
                FileGlyph({ path: file.path })
              }
              Column({ space: 4 }) {
                Text(file.generatedImage ? t('生成图片') : file.path).fontFamily(this.appearance.fontFamily).fontSize(14)
                  .fontColor($r('app.color.text_primary')).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
                if (file.description) { Text(file.description).fontFamily(this.appearance.fontFamily).fontSize(12).fontColor($r('app.color.text_secondary')).maxLines(3) }
              }.layoutWeight(1).alignItems(HorizontalAlign.Start)
              Chevron({ pointing: 'right', tint: $r('app.color.text_secondary') })
            }.width('100%').padding(14)
          }.width('100%')
        }.fontFamily(this.appearance.fontFamily).width('100%').type(ButtonType.Normal).borderRadius(Radius.md).backgroundColor($r('app.color.surface_variant'))
        .id('deliverable-' + this.message.id + '-' + file.path).onClick(() => this.onOpenFile?.(file.path))
      }, (file: PresentedFile) => file.path)
      if (this.message.error.length > 0) {
        Text(this.message.error).fontFamily(this.appearance.fontFamily).fontSize(13).lineHeight(20).width('100%')
          .padding({ left: Space.md, right: Space.md, top: 8, bottom: 8 }).borderRadius(Radius.sm)
          .fontColor(this.message.status === 'failed' ? $r('app.color.danger') : $r('app.color.text_secondary'))
          .backgroundColor(this.message.status === 'failed' ? $r('app.color.danger_container') : $r('app.color.surface_variant'))
      }
      // One compact icon per action; long press remains an alternate access path.
      if (this.message.status !== 'generating' && turnFileChanges(this.message.steps).length > 0) {
        TurnChangesCard({ changes: turnFileChanges(this.message.steps) })
      }
      if (this.message.status !== 'generating') {
        Column() { this.messageActions() }.width('100%')
        .transition(this.appearance.effectStrength > 0 ? TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 4 }))
          .animation({ duration: Motion.medium, curve: Motion.standard }) : TransitionEffect.IDENTITY)
      }
      MessageUsage({ message: this.message })
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  build() {
    Column() {
      Column() {
        if (this.message.role === 'user') {
          this.userMessage()
        } else {
          this.assistantMessage()
        }
      }.width('100%').bindContextMenu(this.actions, ResponseType.LongPress, {
        systemMaterial: this.appearance.menu, mask: false })
      .bindSheet($$this.documentOpen, this.documentViewer(), { radius: Radius.sheet,
        detents: this.selectingText && this.documentText.length < 120 ? [390, '90%'] : ['90%'], showClose: false,
        preferType: this.desktop ? SheetType.CENTER : SheetType.BOTTOM, dragBar: !this.desktop,
        onDisappear: () => this.finishSelection(), backgroundColor: $r('app.color.page_background') })
    }.width('100%').onHover((hovered: boolean) => { if (this.desktop) { this.actionsHovered = hovered; } })
    .bindContextMenu(this.actions, ResponseType.RightClick, { systemMaterial: this.appearance.menu, mask: false })
    // A closed sheet on the cover's node can dismiss the image preview on API 26.
    .bindContentCover($$this.previewing, this.viewer(), { modalTransition: ModalTransition.NONE,
      onWillDismiss: () => this.closePreview() })
  }
}
