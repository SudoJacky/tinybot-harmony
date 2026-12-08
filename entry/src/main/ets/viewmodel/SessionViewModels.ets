import { Attachment } from '../model/Productivity';
import { FileAnnotation } from '../model/FileAnnotation';
import { RequestUsage } from '../model/Usage';
import { FileDiff } from '../model/FileDiff';
import { TurnFileChange } from '../model/TurnFileChanges';
import { MemoryReviewRecord } from '../model/MemoryMaintenance';
import { ThreadReference } from '../model/ThreadReferences';
import { AgentStep, ToolCall, ToolExecution, RequestRetry, PreviewScreenshot, toolReceipts } from '../model/Agent';
import { CompactionData, MessageData, ThreadData } from '../model/Conversation';
import { ModelReference } from '../model/ProviderProfiles';
import { PendingInput } from '../model/PendingInput';
import { ToolApprovalMode, toolApprovalMode } from '../model/ToolApprovalMode';
import { t } from '../model/I18n';
import { UiSavedState } from '../model/InteractiveUi';
import { UiPresentation } from '../model/UiPresentation';
import { collectPreviewIds } from '../model/PublishedPreview';
import { DisclosureStore } from './DisclosureState';
import { PlanProgressViewModel } from './PlanProgressViewModel';
import { buildTimeline, TimelineEntry } from '../model/ProcessPresentation';
import { TranscriptUpdate } from '../services/SessionContracts';

@Observed
export class ToolExecutionViewModel implements ToolExecution {
  previewScreenshot?: PreviewScreenshot;
  previewContent?: string;
  turnFileChange?: TurnFileChange;
  fileDiff?: FileDiff;
  websiteIcon?: string;
  call: ToolCall;
  status: string;
  output: string;
  children: ToolExecution[] = [];
  constructor(data: ToolExecution) { this.call = data.call; this.status = data.status; this.output = data.output; this.update(data); }
  update(data: ToolExecution): void {
    this.output = data.output; this.previewScreenshot = data.previewScreenshot; this.previewContent = data.previewContent;
    this.turnFileChange = data.turnFileChange; this.fileDiff = data.fileDiff; this.websiteIcon = data.websiteIcon;
    this.children = data.children?.slice() || [];
    // Publish receipt fields before the status that makes them visible.
    this.status = data.status;
  }
}

@Observed
export class AgentStepViewModel implements AgentStep {
  usage?: RequestUsage;
  retries?: RequestRetry[];
  requestError?: string;
  uiValidation?: string;
  content: string = '';
  reasoningContent: string = '';
  steering?: PendingInput;
  tools: ToolExecutionViewModel[] = [];
  constructor(data: AgentStep) { this.update(data); }
  update(data: AgentStep): void {
    this.usage = data.usage;
    this.retries = data.retries?.map((retry): RequestRetry => ({ attempt: retry.attempt, delayMs: retry.delayMs, code: retry.code, waiting: retry.waiting }));
    this.requestError = data.requestError;
    this.uiValidation = data.uiValidation;
    this.content = data.content; this.reasoningContent = data.reasoningContent || ''; this.steering = data.steering;
    this.tools = data.tools.map((tool: ToolExecution, index: number) => {
      const existing = this.tools[index];
      if (existing && existing.call.id === tool.call.id) {
        existing.update(tool);
        return existing;
      }
      return new ToolExecutionViewModel(tool);
    });
  }
}

@Observed
export class MessageViewModel implements MessageData {
  versionIndex: number = 0;
  versionCount: number = 1;
  uiPresentation: UiPresentation = new UiPresentation();
  plan: PlanProgressViewModel = new PlanProgressViewModel();
  uiStates: UiSavedState[] = [];
  references: ThreadReference[] = [];
  // Deliberately excluded from MessageData: keep reading choices across live updates,
  // while newly loaded history starts with compact defaults.
  processOpen: boolean = false;
  usageOpen: boolean = false;
  disclosures: DisclosureStore = new DisclosureStore();
  // Aggregate only when requested; token updates must not concatenate all prior thoughts.
  get reasoningContent(): string {
    return this.stepViews.filter((step) => !step.requestError).map((step) => step.reasoningContent).filter((text) => text.length > 0).join('\n\n');
  }
  attachments: Attachment[] = [];
  annotations: FileAnnotation[] = [];
  id: string = '';
  role: string = '';
  content: string = '';
  status: string = '';
  error: string = '';
  steps: AgentStep[] = [];
  stepViews: AgentStepViewModel[] = [];
  timeline: TimelineEntry[] = [];
  modelRef?: ModelReference;
  // A fast tool can finish before ArkUI mounts its loading card.
  private imageRevealId: string = '';
  constructor(data: MessageData) { this.update(data); }
  takeImageReveal(id: string): boolean {
    if (this.imageRevealId !== id) { return false; }
    this.imageRevealId = '';
    return true;
  }
  updateStream(index: number, content?: string, stepContent?: string, reasoningContent?: string): void {
    if (content !== undefined) { this.content = content; }
    const step = this.stepViews[index];
    if (!step) { return; }
    let phaseChanged = false;
    if (reasoningContent !== undefined) {
      phaseChanged = (step.reasoningContent.trim().length > 0) !== (reasoningContent.trim().length > 0);
      step.reasoningContent = reasoningContent;
    }
    if (stepContent !== undefined) {
      phaseChanged = ((step.content.trim().length > 0) !== (stepContent.trim().length > 0)) || phaseChanged;
      step.content = stepContent;
    }
    if (phaseChanged) { this.refreshStreamPhase(); }
  }
  private refreshStreamPhase(): void {
    // The workflow header reads the outer array. Keep each step observed by its own row.
    this.stepViews = this.stepViews.slice();
    this.timeline = buildTimeline(this.stepViews);
  }
  updateTool(index: number, tool: ToolExecution, parentId?: string): boolean {
    const step = this.steps[index]; const view = this.stepViews[index];
    if (!step || !view) { throw new Error('Tool update has no matching step: ' + index); }
    const id = parentId || tool.call.id;
    const position = step.tools.findIndex((item) => item.call.id === id ||
      (parentId !== undefined && toolReceipts(item.children || []).some((child) => child.call.id === parentId)));
    const execution = view.tools[position];
    if (position < 0 || !execution) { throw new Error('Tool update has no matching parent: ' + id); }
    let previous: ToolExecution | undefined = step.tools[position];
    if (parentId) {
      const root = step.tools[position];
      const parent = toolReceipts([root]).find((item) => item.call.id === parentId);
      if (!parent) { throw new Error('Tool update has no matching parent: ' + parentId); }
      const children = (parent.children || []).slice();
      const child = children.findIndex((item) => item.call.id === tool.call.id);
      previous = child < 0 ? undefined : children[child];
      if (child < 0) { children.push(tool); } else { children[child] = tool; }
      parent.children = children; execution.children = root.children?.slice() || [];
    } else {
      step.tools[position] = tool; execution.update(tool);
    }
    if (tool.call.function.name === 'update_plan' && tool.status === 'complete') { this.plan.update(this.steps, this.status); }
    if (tool.call.function.name === 'image_gen' && tool.status === 'complete' && this.status === 'generating') {
      this.imageRevealId = index + '-' + tool.call.id;
    }
    // V1 observation needs a shallow invalidation for workflow labels; retain every
    // other step, tool, disclosure and timeline instead of reprojecting the turn.
    this.steps = this.steps.slice();
    this.stepViews = this.stepViews.slice();
    const previewChanged = this.hasPreview(tool) || (previous !== undefined && this.hasPreview(previous));
    if (previewChanged) { this.timeline = buildTimeline(this.stepViews); }
    return previewChanged;
  }
  private hasPreview(tool: ToolExecution): boolean {
    return (tool.status === 'complete' && tool.call.function.name === 'publish_preview' && !!tool.previewContent) ||
      (tool.children || []).some((child) => this.hasPreview(child));
  }
  update(data: MessageData): void {
    this.uiStates = data.uiStates || [];
    this.references = data.references || [];
    this.id = data.id; this.role = data.role; this.content = data.content; this.status = data.status; this.error = data.error;
    if (data.status !== 'generating') { this.imageRevealId = ''; }
    this.attachments = data.attachments || [];
    this.annotations = data.annotations || [];
    this.modelRef = data.modelRef; this.steps = data.steps || [];
    this.plan.update(this.steps, data.status);
    this.stepViews = this.steps.map((step: AgentStep, index: number) => {
      const existing = this.stepViews[index];
      if (existing) { existing.update(step); return existing; }
      return new AgentStepViewModel(step);
    });
    this.timeline = buildTimeline(this.stepViews);
  }
}

@Observed
export class ThreadViewModel {
  panelContext?: string;
  latestPreviewIds: string[] = [];
  private previewPathsByMessage: Map<string, Map<string, string>> = new Map();
  private capturePreviews(message: MessageViewModel): boolean {
    const next = new Map<string, string>();
    collectPreviewIds(message.id, message.steps, next);
    if (next.size === 0) { return this.previewPathsByMessage.delete(message.id); }
    const previous = this.previewPathsByMessage.get(message.id);
    if (previous?.size === next.size) {
      const paths = Array.from(previous.keys());
      if (Array.from(next.keys()).every((path, index) => paths[index] === path && next.get(path) === previous.get(path))) { return false; }
    }
    this.previewPathsByMessage.set(message.id, next);
    return true;
  }
  private refreshPreviews(): void {
    const latest = new Map<string, string>();
    for (const message of this.messages) {
      this.previewPathsByMessage.get(message.id)?.forEach((id, path) => { latest.set(path, id); });
    }
    const ids = Array.from(latest.values());
    if (ids.length !== this.latestPreviewIds.length || ids.some((id, index) => id !== this.latestPreviewIds[index])) {
      this.latestPreviewIds = ids;
    }
  }
  agentMode: string = 'full';
  toolApprovalMode: ToolApprovalMode = 'ask';
  disabledTools: string[] = [];
  projectId?: string;
  importSource?: string;
  memoryReview?: MemoryReviewRecord;
  reasoningEffort: string = 'default';
  references: ThreadReference[] = [];
  get displayTitle(): string {
    return !this.titleEdited && this.messages.length === 0 && (this.title === '新对话' || this.title === 'New chat') ? t('新对话') : this.title;
  }
  teamEnabled: boolean = false;
  parentThreadId?: string;
  sideChat: boolean = false;
  parentMessageId?: string;
  disabledMcpIds: string[] = [];
  attachments: Attachment[] = [];
  annotations: FileAnnotation[] = [];
  id: string = '';
  title: string = '';
  updatedAt: number = 0;
  messages: MessageViewModel[] = [];
  pinned: boolean = false;
  archived: boolean = false;
  titleEdited: boolean = false;
  draft: string = '';
  compaction?: CompactionData;
  modelRef?: ModelReference;
  pendingInputs: PendingInput[] = [];
  queuePaused: boolean = false;
  constructor(data: ThreadData) { this.update(data); }
  message(id: string | undefined): MessageViewModel | undefined {
    const tail = this.messages[this.messages.length - 1];
    return tail?.id === id ? tail : this.messages.find((message) => message.id === id);
  }
  updateMessage(data: MessageData): void {
    const message = this.message(data.id);
    if (!message) { throw new Error('Message update has no matching row: ' + data.id); }
    message.update(data);
    if (this.capturePreviews(message)) { this.refreshPreviews(); }
  }
  updateMessageTool(messageId: string | undefined, step: number, tool: ToolExecution, parentId?: string): void {
    const message = this.message(messageId);
    if (!message) { throw new Error('Tool update has no matching message: ' + messageId); }
    if (message.updateTool(step, tool, parentId) && this.capturePreviews(message)) { this.refreshPreviews(); }
  }
  updateTranscript(update: TranscriptUpdate): void {
    if (update.start < 0 || update.start > this.messages.length) { throw new Error('Invalid transcript offset: ' + update.start); }
    const suffix = update.messages.map((message): MessageViewModel => {
      const view = new MessageViewModel(message.data);
      view.versionIndex = message.selected;
      view.versionCount = message.count;
      return view;
    });
    let previewsChanged = false;
    for (let index = update.start; index < this.messages.length; index++) {
      if (this.previewPathsByMessage.delete(this.messages[index].id)) { previewsChanged = true; }
    }
    this.messages = this.messages.slice(0, update.start).concat(suffix);
    for (const message of suffix) {
      if (this.capturePreviews(message)) { previewsChanged = true; }
    }
    if (previewsChanged) { this.refreshPreviews(); }
  }
  updateMetadata(data: ThreadData): void {
    this.panelContext = data.panelContext;
    this.agentMode = data.agentMode || 'full'; this.disabledTools = data.disabledTools || [];
    this.toolApprovalMode = toolApprovalMode(data.toolApprovalMode);
    this.projectId = data.projectId;
    this.importSource = data.importSource;
    this.memoryReview = data.memoryReview;
    this.reasoningEffort = data.reasoningEffort || 'default';
    this.references = data.references || [];
    this.teamEnabled = data.teamEnabled === true;
    this.parentThreadId = data.parentThreadId; this.parentMessageId = data.parentMessageId; this.disabledMcpIds = data.disabledMcpIds || [];
    this.sideChat = data.sideChatContext !== undefined;
    this.id = data.id; this.title = data.title; this.updatedAt = data.updatedAt;
    this.pinned = data.pinned === true; this.archived = data.archived === true; this.titleEdited = data.titleEdited === true;
    this.attachments = data.attachments || [];
    this.annotations = data.annotations || [];
    this.draft = data.draft || ''; this.compaction = data.compaction; this.modelRef = data.modelRef;
    this.pendingInputs = data.pendingInputs || []; this.queuePaused = data.queuePaused === true;
  }
  update(data: ThreadData): void {
    this.updateMetadata(data);
    const existing = new Map<string, MessageViewModel>();
    for (const message of this.messages) { existing.set(message.id, message); }
    this.messages = data.messages.map((message: MessageData, index: number) => {
      const retained = existing.get(message.id);
      const view = retained || new MessageViewModel(message);
      if (retained) { retained.update(message); }
      const versions = message.role === 'user' ? message.versions : data.messages[index - 1]?.replyVersions;
      view.versionIndex = versions?.selected || 0; view.versionCount = (versions?.others.length || 0) + 1;
      return view;
    });
    this.previewPathsByMessage.clear();
    for (const message of this.messages) { this.capturePreviews(message); }
    this.refreshPreviews();
  }
}
