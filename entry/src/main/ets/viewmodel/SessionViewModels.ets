import { SharedTask, SubagentIdentity } from '../model/Subagent';
import { Attachment } from '../model/Productivity';
import { FileAnnotation } from '../model/FileAnnotation';
import { RequestUsage } from '../model/Usage';
import { FileDiff } from '../model/FileDiff';
import { TurnFileChange } from '../model/TurnFileChanges';
import { MemoryReviewRecord } from '../model/MemoryMaintenance';
import { searchExcerpt, ThreadSearchMatch } from '../model/SessionManagement';
import { ThreadReference } from '../model/ThreadReferences';
import { AgentStep, ToolCall, ToolExecution, RequestRetry, PreviewScreenshot, toolReceipts } from '../model/Agent';
import { CompactionData, MessageData, ThreadData } from '../model/Conversation';
import { TeamRun } from '../model/Team';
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
import { TranscriptMessage, TranscriptUpdate } from '../services/SessionContracts';
import { LinuxFile } from '../services/LinuxTransfer';

@Observed
export class ToolExecutionViewModel implements ToolExecution {
  linuxTranscript: string | undefined = undefined;
  // Manual HTML exports are local UI actions, not part of the tool receipt.
  previewExport?: LinuxFile;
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
    this.linuxTranscript = data.linuxTranscript;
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

// Only the local UI inspects unsent inputs. Never read a file or a referenced chat to build its preview.
function unsentMatch(needle: string, text: string, attachments: Attachment[] = [], references: ThreadReference[] = [],
  annotations: FileAnnotation[] = []): ThreadSearchMatch | undefined {
  const names = attachments.map((file) => file.name).concat(references.map((ref) => ref.title),
    annotations.map((note) => note.path));
  for (const value of [text].concat(names)) {
    const excerpt = searchExcerpt(needle ? value : value.trimStart(), needle);
    if (excerpt) { return { messageId: '', excerpt: excerpt }; }
  }
  return undefined;
}

@Observed
export class ThreadViewModel {
  activeLinux: ToolExecutionViewModel | undefined = undefined;
  private linuxOwner: string = '';

  updateLinux(owner: string, tool: ToolExecution): void {
    if (tool.call.function.name !== 'run_linux') { return; }
    const running = tool.status === 'running' && tool.linuxTranscript !== undefined;
    const current = this.activeLinux;
    if (current && this.linuxOwner === owner && current.call.id === tool.call.id) {
      // An open sheet holds this execution even after the composer starts showing another call.
      current.update(tool);
      if (!running) { this.activeLinux = undefined; this.linuxOwner = ''; }
    } else if (!current && running) {
      this.linuxOwner = owner;
      this.activeLinux = new ToolExecutionViewModel(tool);
    }
  }

  syncLinuxTurn(owner: string, steps: AgentStep[], running: boolean): void {
    // Only the latest round can still be executing. Older receipts are only
    // needed to settle an already-open sheet across a full session snapshot.
    if (this.activeLinux && this.linuxOwner === owner) {
      const id = this.activeLinux.call.id;
      let match: ToolExecution | undefined;
      for (let i = steps.length - 1; i >= 0 && !match; i--) {
        match = toolReceipts(steps[i].tools).find((tool) => tool.call.id === id);
      }
      if (match) { this.updateLinux(owner, match); }
      if ((!running || !match) && this.activeLinux) {
        this.activeLinux.status = 'interrupted';
        this.activeLinux = undefined; this.linuxOwner = '';
      }
    }
    if (running && !this.activeLinux && steps.length) {
      for (const tool of toolReceipts(steps[steps.length - 1].tools)) { this.updateLinux(owner, tool); }
    }
  }

  syncLinuxTeams(teams: TeamRun[]): void {
    // A retry can already be visible when the last update for the previous worker arrives.
    if (this.activeLinux && this.linuxOwner.startsWith('team/')) {
      const parts = this.linuxOwner.split('/');
      const team = teams.find((run) => run.id === parts[1]);
      const task = team?.tasks.find((record) => record.task.id === parts[2]);
      const attempt = task?.attempts.find((item) => item.id === parts[3]);
      this.syncLinuxTurn(this.linuxOwner, attempt?.turn.steps || [], attempt?.status === 'running');
    }
    if (this.activeLinux) { return; }
    for (const team of teams) {
      if (team.status !== 'running') { continue; }
      for (const task of team.tasks) {
        const attempt = task.attempts[task.attempts.length - 1];
        if (attempt?.status === 'running') {
          this.syncLinuxTurn('team/' + team.id + '/' + task.task.id + '/' + attempt.id, attempt.turn.steps, true);
          if (this.activeLinux) { return; }
        }
      }
    }
  }

  panelContext?: string;
  latestPreviewIds: string[] = [];
  private previewPathsByMessage: Map<string, Map<string, string>> = new Map();
  private capturePreviews(message: MessageData): boolean {
    const next = new Map<string, string>();
    collectPreviewIds(message.id, message.steps || [], next);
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
    for (const message of this.records) {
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
  pendingMemoryCount: number = 0;
  lastMemoryVersions: string[] = [];
  reasoningEffort: string = 'default';
  references: ThreadReference[] = [];
  get displayTitle(): string {
    return !this.titleEdited && this.records.length === 0 && (this.title === '新对话' || this.title === 'New chat') ? t('新对话') : this.title;
  }
  subagent?: SubagentIdentity;
  subagentIds: string[] = [];
  sharedTasks: SharedTask[] = [];
  get visibleSharedTasks(): SharedTask[] { return this.sharedTasks.filter((task) => task.status !== 'deleted'); }
  parentThreadId?: string;
  sideChat: boolean = false;
  parentMessageId?: string;
  disabledMcpIds: string[] = [];
  attachments: Attachment[] = [];
  annotations: FileAnnotation[] = [];
  id: string = '';
  title: string = '';
  updatedAt: number = 0;
  records: MessageData[] = [];
  historySize?: number;
  private messageViews: Map<string, MessageViewModel> = new Map();
  private transcriptVersions: Map<string, TranscriptMessage> = new Map();
  private materialized?: MessageViewModel[];
  pinned: boolean = false;
  archived: boolean = false;
  titleEdited: boolean = false;
  draft: string = '';
  get hasDraft(): boolean {
    return !!this.draft.trim() || this.attachments.length > 0 || this.annotations.length > 0 || this.references.length > 0;
  }

  searchDraft(needle: string): ThreadSearchMatch | undefined {
    if (!this.hasDraft) { return undefined; }
    return unsentMatch(needle, this.draft, this.attachments, this.references, this.annotations);
  }

  searchQueued(needle: string): ThreadSearchMatch | undefined {
    for (const input of this.pendingInputs) {
      const hit = unsentMatch(needle, input.text, input.attachments, input.references, input.annotations);
      if (hit) { return hit; }
    }
    return undefined;
  }
  compaction?: CompactionData;
  modelRef?: ModelReference;
  pendingInputs: PendingInput[] = [];
  queuePaused: boolean = false;
  constructor(data: ThreadData) { this.update(data); }
  // Full consumers such as the side-chat pane can request all rows. The main
  // transcript only creates the rows requested by the lazy list.
  get messages(): MessageViewModel[] {
    if (!this.materialized) { this.materialized = this.records.map((_record, index) => this.messageAt(index)!); }
    return this.materialized;
  }
  set messages(views: MessageViewModel[]) {
    this.records = views;
    this.materialized = views;
    this.messageViews.clear();
    this.transcriptVersions.clear();
    views.forEach((view) => { this.messageViews.set(view.id, view); });
  }
  private setVersion(view: MessageViewModel, data: MessageData, index: number): void {
    const transcript = this.transcriptVersions.get(data.id);
    const versions = data.role === 'user' ? data.versions : this.records[index - 1]?.replyVersions;
    view.versionIndex = transcript?.selected ?? versions?.selected ?? 0;
    view.versionCount = transcript?.count ?? ((versions?.others.length || 0) + 1);
  }
  messageAt(index: number, supplied?: MessageData): MessageViewModel | undefined {
    const data = this.records[index];
    // A native request can still belong to the outgoing list before its
    // dataset notification. Keep that row on its own key.
    if (supplied && supplied.id !== data?.id) { return new MessageViewModel(supplied); }
    if (!data) { return undefined; }
    let view = this.messageViews.get(data.id);
    if (!view) {
      view = new MessageViewModel(data);
      this.setVersion(view, data, index);
      this.messageViews.set(data.id, view);
    }
    return view;
  }
  private indexOfMessage(id: string | undefined): number {
    const tail = this.records.length - 1;
    return this.records[tail]?.id === id ? tail : this.records.findIndex((message) => message.id === id);
  }
  message(id: string | undefined): MessageViewModel | undefined {
    return this.messageAt(this.indexOfMessage(id));
  }
  updateMessage(data: MessageData): void {
    const index = this.indexOfMessage(data.id);
    if (index < 0) { throw new Error('Message update has no matching row: ' + data.id); }
    this.records[index] = data;
    this.messageViews.get(data.id)?.update(data);
    this.syncLinuxTurn(data.id, data.steps || [], data.status === 'generating');
    if (this.capturePreviews(data)) { this.refreshPreviews(); }
  }
  updateStream(id: string, step: number, content?: string, stepContent?: string, reasoningContent?: string): boolean {
    const record = this.records[this.indexOfMessage(id)];
    if (!record) { return false; }
    const changed = content !== undefined && content !== record.content;
    if (content !== undefined) { record.content = content; }
    const source = record.steps?.[step];
    if (source && stepContent !== undefined) { source.content = stepContent; }
    if (source && reasoningContent !== undefined) { source.reasoningContent = reasoningContent; }
    this.messageViews.get(id)?.updateStream(step, content, stepContent, reasoningContent);
    return changed;
  }
  updateMessageTool(messageId: string | undefined, step: number, tool: ToolExecution, parentId?: string): void {
    const message = this.message(messageId);
    if (!message) { throw new Error('Tool update has no matching message: ' + messageId); }
    if (message.updateTool(step, tool, parentId) && this.capturePreviews(message)) { this.refreshPreviews(); }
    this.updateLinux(message.id, tool);
  }
  updateTranscript(update: TranscriptUpdate): void {
    if (update.start < 0 || update.start > this.records.length) { throw new Error('Invalid transcript offset: ' + update.start); }
    let previewsChanged = false;
    for (let index = update.start; index < this.records.length; index++) {
      const id = this.records[index].id;
      this.messageViews.delete(id);
      this.transcriptVersions.delete(id);
      if (this.previewPathsByMessage.delete(id)) { previewsChanged = true; }
    }
    this.materialized = undefined;
    this.records = this.records.slice(0, update.start).concat(update.messages.map((message) => message.data));
    for (const message of update.messages) {
      this.transcriptVersions.set(message.data.id, message);
      if (this.capturePreviews(message.data)) { previewsChanged = true; }
    }
    this.syncLinuxTranscript();
    if (previewsChanged) { this.refreshPreviews(); }
  }
  updateMetadata(data: ThreadData): void {
    this.panelContext = data.panelContext;
    this.agentMode = data.agentMode || 'full'; this.disabledTools = data.disabledTools || [];
    this.toolApprovalMode = toolApprovalMode(data.toolApprovalMode);
    this.projectId = data.projectId;
    this.importSource = data.importSource;
    this.memoryReview = data.memoryReview;
    this.pendingMemoryCount = data.memoryPending?.length || 0;
    this.lastMemoryVersions = data.lastMemoryVersions || [];
    this.reasoningEffort = data.reasoningEffort || 'default';
    this.references = data.references || [];
    this.subagent = data.subagent; this.subagentIds = data.subagentIds ?? []; this.sharedTasks = data.sharedTasks ?? [];
    this.parentThreadId = data.parentThreadId; this.parentMessageId = data.parentMessageId; this.disabledMcpIds = data.disabledMcpIds || [];
    this.sideChat = data.sideChatContext !== undefined;
    this.historySize = data.deferredHistory?.count;
    this.id = data.id; this.title = data.title; this.updatedAt = data.updatedAt;
    this.pinned = data.pinned === true; this.archived = data.archived === true; this.titleEdited = data.titleEdited === true;
    this.attachments = data.attachments || [];
    this.annotations = data.annotations || [];
    this.draft = data.draft || ''; this.compaction = data.compaction; this.modelRef = data.modelRef;
    this.pendingInputs = data.pendingInputs || []; this.queuePaused = data.queuePaused === true;
  }
  update(data: ThreadData): void {
    this.updateMetadata(data);
    this.records = data.messages;
    this.materialized = undefined;
    this.transcriptVersions.clear();
    const previous = this.messageViews;
    this.messageViews = new Map();
    this.previewPathsByMessage.clear();
    this.records.forEach((message, index) => {
      const view = previous.get(message.id);
      if (view) { view.update(message); this.setVersion(view, message, index); this.messageViews.set(view.id, view); }
      this.capturePreviews(message);
    });
    this.syncLinuxTeams(data.teams || []);
    this.syncLinuxTranscript();
    this.refreshPreviews();
  }

  private syncLinuxTranscript(): void {
    const tail = this.records[this.records.length - 1];
    if (this.activeLinux && this.linuxOwner !== tail?.id && !this.linuxOwner.startsWith('team/')) {
      const previous = this.records.find((message) => message.id === this.linuxOwner);
      this.syncLinuxTurn(this.linuxOwner, previous?.steps || [], previous?.status === 'generating');
    }
    if (tail) { this.syncLinuxTurn(tail.id, tail.steps || [], tail.status === 'generating'); }
  }
}
