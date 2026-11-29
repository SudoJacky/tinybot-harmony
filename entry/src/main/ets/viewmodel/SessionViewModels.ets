import { Attachment } from '../model/Productivity';
import { FileAnnotation } from '../model/FileAnnotation';
import { RequestUsage } from '../model/Usage';
import { FileDiff } from '../model/FileDiff';
import { TurnFileChange } from '../model/TurnFileChanges';
import { MemoryReviewRecord } from '../model/MemoryMaintenance';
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
import { latestPreviewIds } from '../model/PublishedPreview';
import { DisclosureStore } from './DisclosureState';
import { PlanProgressViewModel } from './PlanProgressViewModel';
import { buildTimeline, TimelineEntry } from '../model/ProcessPresentation';

@Observed
export class ToolExecutionViewModel implements ToolExecution {
  linuxTranscript: string | undefined = undefined;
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
export class MessageViewModel {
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
  updateTool(index: number, tool: ToolExecution, parentId?: string): void {
    const step = this.steps[index]; const view = this.stepViews[index];
    if (!step || !view) { throw new Error('Tool update has no matching step: ' + index); }
    const id = parentId || tool.call.id;
    const position = step.tools.findIndex((item) => item.call.id === id ||
      (parentId !== undefined && toolReceipts(item.children || []).some((child) => child.call.id === parentId)));
    const execution = view.tools[position];
    if (position < 0 || !execution) { throw new Error('Tool update has no matching parent: ' + id); }
    if (parentId) {
      const root = step.tools[position];
      const parent = toolReceipts([root]).find((item) => item.call.id === parentId);
      if (!parent) { throw new Error('Tool update has no matching parent: ' + parentId); }
      const children = (parent.children || []).slice();
      const child = children.findIndex((item) => item.call.id === tool.call.id);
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
    if (tool.status === 'complete' && (tool.call.function.name === 'publish_preview' ||
      (tool.children || []).some((child) => child.call.function.name === 'publish_preview'))) {
      this.timeline = buildTimeline(this.stepViews);
    }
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
  refreshPreviews(): void {
    const ids = latestPreviewIds(this.messages);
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
    this.messages = data.messages.map((message: MessageData) => {
      const view = existing.get(message.id);
      if (view) { view.update(message); return view; }
      return new MessageViewModel(message);
    });
    const tail = this.messages[this.messages.length - 1];
    if (this.activeLinux && this.linuxOwner !== tail?.id && !this.linuxOwner.startsWith('team/')) {
      const previous = this.messages.find((message) => message.id === this.linuxOwner);
      this.syncLinuxTurn(this.linuxOwner, previous?.steps || [], previous?.status === 'generating');
    }
    this.syncLinuxTeams(data.teams || []);
    if (tail) { this.syncLinuxTurn(tail.id, tail.steps, tail.status === 'generating'); }
    this.refreshPreviews();
  }
}
