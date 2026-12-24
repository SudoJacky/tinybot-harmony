import { McpDraft } from '../model/McpConfig';
import { captureTurn } from '../model/ExperienceMetrics';
import { CollaborationControls, CollaborationOptions, CollaborationThread, CollaborationOutput, CollaborationMessage, CollaborationTool } from '../model/DeviceCollaboration';
import { commitBackupKeys } from './BackupKeyRestore';
import { cloudConfiguration } from '../model/CloudConfiguration';
import { isOnboardingCandidate, isStartupBackupCandidate } from '../model/Onboarding';
import { prepareBackupImport, finishBackupImport, discardBackupImport, rollbackBackupFailure } from '../model/BackupImport';
import { resolveBrowserPreview } from '../model/BrowserPreview';
import { Diagnostics, PerfMark } from '../model/Diagnostics';
import { FileAnnotation, FileAnnotationInput, FileAnnotationTarget, MAX_FILE_ANNOTATIONS, validateFileAnnotations } from '../model/FileAnnotation';
import { configurationIssues } from '../model/ConfigurationCompatibility';
import { isSupportedProtocol } from '../model/ProviderEndpoint';
import { AgentStep, RequestRetry, ToolExecution, toolReceipts } from '../model/Agent';
import { aiAssistedFile } from '../model/TurnFileChanges';
import { projectFor, projectIndex, sharedWorkspaceIdFor, workspaceIdFor, workspaceLookup, validateProjects, projectContext } from '../model/Project';
import { cloudSharedFolder, SharedFolder } from '../model/SharedFolders';
import { proposeSessionMemory, reviewSessionMemory, fitReviewBatch, addMemoryDraft } from './SessionMemory';
import { McpSettings, McpSettingsCommand, McpSettingsResult, McpSettingsHost } from './McpSettings';
import { t } from '../model/I18n';
import { AgentMode, toolEnabled, ToolSelection, validateAgentMode, validateToolSelection, normalizeDisabledTools } from '../model/AgentMode';
import { RuleTools } from './RuleTools';
import { SelectedTools } from './SelectedTools';
import { ApprovalTools } from './ApprovalTools';
import { ToolApproval } from './ToolApproval';
import { ToolApprovalMode, toolApprovalMode } from '../model/ToolApprovalMode';
import { OPTIONAL_TOOL_NAMES, TOOL_CAPABILITIES } from '../model/ToolGroups';
import { stepDisplayContent } from '../model/PublishedPreview';
import { UiValues, UiSavedState, parseUiSurface, validateUiState, validateUiStates, copyUiValues } from '../model/InteractiveUi';
import { SessionImportCandidate, importedSessionCandidate, savedProjectCandidate, forkedThreadCandidate,
  ThreadBatchAction, threadBatchCandidate, threadBatchIds } from './SessionCandidates';
import { RequestUsage } from '../model/Usage';
import { attributeLegacyUsage } from '../model/UsageAttribution';
import { reasoningEfforts, supportsReasoningEffort } from '../model/ReasoningEffort';
import { ThreadReference, captureThreadReference, isCompactCommand, removeReferenceQuery, validateThreadReferences } from '../model/ThreadReferences';
import { ProjectHistoryTools } from './ProjectHistoryTools';
import { ReferenceTools } from './ReferenceTools';
import { saveSearchSettings } from './SearchSettings';
import { SearchDraft } from '../model/WebSearch';
import { teamCommand } from '../model/Team';
import { hasLegacyTeamHistory, migrateTeamHistory } from '../model/TeamHistoryMigration';
import { SharedTask, SubagentMode, changeSharedTask, newSharedTask, subagentName, taskConflicts, taskReady, validateSharedTasks, validateSubagentSessions } from '../model/Subagent';
import { SubagentArgs, SubagentOperations, SubagentTools, SHARED_TASK_GUIDE, SUBAGENT_GUIDE } from './SubagentTools';
import { ToolFailure } from '../model/ToolFailure';
import { TeamTools, TeamToolLane } from './TeamToolLane';
import type { CompactionData } from '../model/Conversation';
import { Attachment, McpServer, MemoryEntry, MemoryScope, ProductivityData, defaultProductivity, validateAttachments, validateProductivity, supportedMcpAuth } from '../model/Productivity';
import { defaultAssistantOptions } from '../model/AssistantOptions';
import { validateMemorySuggestions } from '../model/MemorySuggestions';
import { memoryContext, visibleMemories } from '../model/MemoryRecall';
import { MEMORY_CHAR_LIMIT, MEMORY_REVIEW_INTERVAL, MEMORY_IDLE_MS, memoryBatch, MemoryOperation, MemoryChange,
  applyMemoryOperations, memoryCharacters, memoryReviewTurns } from '../model/MemoryMaintenance';
import { MemoryTools } from './MemoryTools';
import { ResourceTools } from './ResourceTools';
import { LiveResources, SkillRequest, McpRequest, McpSummary, saveSkillCandidate, saveHubCandidate, changeSkillCandidate } from '../model/ResourceManagement';
import { hubRequirements, hubInstalled, hubInstallName } from '../model/SkillHub';
import { HubContent, SkillHub } from './SkillHub';
import { Cancellation } from './Cancellation';
import { StorageIndex } from './StorageIndex';
import { ToolSet } from './ToolSet';
import { AppData, MessageData, ModelConfig, ThreadData, copyModelConfig, copyAppMetadata, emptyData, threadMessageCount } from '../model/Conversation';
import { copyThreadForMetadataSave } from '../model/ConversationCapture';
import { ThreadSearchMatch } from '../model/SessionManagement';
import { mergeSavedConfiguration } from '../model/SavedConfiguration';
import { contextSettings } from '../model/ContextSettings';
import { ImageGenerationConfig, ModelReference, ProviderProfile, availableModels, migrateProfiles, modelConfig, prepareImageGeneration, providerModelLimits } from '../model/ProviderProfiles';
import { defaultSearchConfig, isSupportedSearchProvider } from '../model/WebSearch';
import { InputMode, MAX_INPUT_TEXT, PendingInput, nextPendingInput, validatePendingInputs } from '../model/PendingInput';
import { BrowserPolicy, ExtensionSettings, SkillData, SkillFile, defaultExtensions, explicitSkill, expandSkillCommand, skillSourceForTools } from '../model/Skills';
import { skillPathPage } from '../model/SkillReferences';
import { seedBuiltinSkills } from '../model/BuiltinSkills';
import { replaceTurnPath } from '../model/TurnVersions';
import { threadTitle } from '../model/SessionManagement';
import { CONVERSATION_TITLE_PROMPT, sanitizeConversationTitle, shouldGenerateTitle, titleCharacters } from '../model/ConversationTitle';
import { finishTurn, TurnCompletion } from '../model/TurnCompletion';
import { AgentEvent, AgentRuntime } from './AgentRuntime';
import { AgentTools } from './AgentLoop';
import { CredentialVault, ProfileSettings, ProviderDraft } from './ProfileSettings';
import { SessionThreads } from './SessionThreads';
import { SessionEvent, SessionPreferences, SessionRepository, SessionResources, SessionState, SessionStreamUpdate, SettingsToggle, ThreadListUpdate, TranscriptMessage, TranscriptUpdate } from './SessionContracts';
import { SessionWrite, SessionWrites, ThreadWrite } from './SessionWrites';
import { DEFAULT_SYSTEM_PROMPT } from '../model/SystemPrompt';
import { ContextTokenItem } from '../model/ContextBreakdown';
import { PreparedRequest } from './RequestContext';
import { ChatTurnInput, chatTurnInput, prepareSessionContext, sessionPromptSections, sessionContextSource } from './SessionContext';
import { PromptSection } from '../model/ContextProjection';
interface UiComputeReceipt { status: string; result: UiValues; error: string; resultTruncated: boolean; }
interface ChatPrompt {
  shared: PromptSection[];
  sections: PromptSection[];
  memory: PromptSection;
}
interface FormReceipt { status: string; }

interface TurnRevision { prompt: MessageData; priorAnswer?: MessageData; started: (userMessageId: string) => void; }
interface SendObservation { mark: PerfMark; messageId: string; }
interface ThreadPublication {
  threadId: string;
  refreshContext?: boolean;
  committed?: boolean;
}
// Record the list changes that reached live state, even if a later cleanup or draft save fails.
class ThreadListPublication {
  update?: ThreadListUpdate;
}
type MutationPublication = 'snapshot' | 'selection' | 'preferences' | 'state' | ThreadPublication | ThreadListPublication;

class ThreadExecution {
  state: SessionState = { ready: true, phase: 'idle', error: '', saveError: '',
    contextStatus: '', contextTokens: 0, acceptingSteering: false };
  runtime: AgentRuntime;
  contextRevision: number = -1;
  recovering?: Cancellation;
  sendObservation?: SendObservation;
  constructor(runtime: AgentRuntime) { this.runtime = runtime; }

  updateContext(prepared: PreparedRequest): void {
    const rows = prepared.breakdown;
    this.state.contextTokens = prepared.context.tokens;
    this.state.readContextItems = rows ? () => JSON.parse(JSON.stringify(rows)) as ContextTokenItem[] : undefined;
    this.state.contextSource = prepared.context.source;
  }
}

// Sole owner of application/session data and admission. No ArkUI or platform Kit imports.
const DEFAULT_SUBAGENT_LIMIT: number = 8;
const HISTORY_CACHE_SIZE: number = 6;
interface SubagentStatus { name: string; sessionId: string; running: boolean; }
interface SharedTaskView extends SharedTask { owner?: string; ready: boolean; overlaps: string[]; }

export class SessionService {
  private selectingThread: boolean = false;
  private memoryReviewRunning: boolean = false;
  private cancelMemoryTimer?: () => void;
  private memoryRuntime?: AgentRuntime;
  private memoryRetryAt: Map<string, number> = new Map();
  private reviewRequested: Set<string> = new Set();
  private executions: Map<string, ThreadExecution> = new Map<string, ThreadExecution>();
  private subagentSlots: Map<string, string> = new Map<string, string>();
  private subagentLanes: Map<string, TeamToolLane> = new Map<string, TeamToolLane>();
  private sharedOperation: Promise<void> = Promise.resolve();
  private threads: SessionThreads = new SessionThreads(emptyData());
  private get data(): AppData { return this.threads.data; }
  private application: SessionState = { ready: false, phase: 'idle', error: '', saveError: '',
    contextStatus: '', contextTokens: 0, acceptingSteering: false };
  private readonly repository: SessionRepository;
  private writes: SessionWrites;
  private resources: SessionResources;
  private runtime: AgentRuntime;
  private credentials: CredentialVault;
  private mcpSettings: McpSettings;
  private profiles: ProfileSettings;
  private approval?: ToolApproval;
  // A selection can reuse its last estimate until a context input changes.
  private contextRevision: number = 0;
  private draftRevision: number = 0;
  private draftFlushRequested: boolean = false;
  private dirtyDrafts: Set<string> = new Set<string>();
  // Team and tool scope choices are committed with the next user message.
  private pendingToolSelections: Map<string, ToolSelection> = new Map<string, ToolSelection>();
  private listeners: Set<(event: SessionEvent) => void> = new Set<(event: SessionEvent) => void>();
  private compatibilityIssues: Set<string> = new Set<string>();
  private readonly pendingStream: Map<string, SessionStreamUpdate> = new Map();
  private readonly requestStreamFrame: (flush: () => void) => void;
  private readonly requestStartupFrame: (flush: () => void) => void;
  private streamFramePending: boolean = false;
  private historyWindows: Map<string, MessageData[]> = new Map();
  private recentHistories: Set<string> = new Set();

  constructor(repository: SessionRepository, runtime: AgentRuntime, credentials: CredentialVault, resources: SessionResources, approval?: ToolApproval,
    requestStreamFrame: (flush: () => void) => void = (flush: () => void) => { flush(); },
    requestStartupFrame: (flush: () => void) => void = (flush: () => void) => { flush(); }) {
    this.repository = repository;
    this.writes = new SessionWrites(repository);
    this.runtime = runtime;
    this.credentials = credentials;
    this.mcpSettings = new McpSettings(credentials, () => resources.createId(), (message) => resources.reportError('mcp_failed', message));
    this.resources = resources;
    this.approval = approval;
    this.requestStreamFrame = requestStreamFrame; this.requestStartupFrame = requestStartupFrame;
    this.profiles = new ProfileSettings(credentials, () => resources.createId());
  }

  async receiveFromDevice(apply: (snapshot: AppData) => Promise<AppData>): Promise<boolean> {
    return this.mutate(t('导入失败：'), async () => {
      const snapshot = this.snapshot();
      try {
        // Keep comparison rows until the store has reconciled the imported transcript.
        await this.loadSnapshotHistories(snapshot, true);
        await this.commitSettings(await apply(snapshot));
        this.historyWindows.clear();
      } catch (error) {
        this.repository.discardStagedHistories?.(this.data.threads);
        throw error as Error;
      }
    });
  }
  configurationSnapshot(): AppData { return JSON.parse(JSON.stringify(cloudConfiguration(this.data))) as AppData; }

  runtimeSettings(): AppData {
    const settings = copyAppMetadata(this.data);
    settings.threads = [];
    return settings;
  }
  collaborationControls(): CollaborationControls {
    const models = availableModels(this.providerProfiles);
    const config = this.data.config;
    const model = config.configured && models.some((item) => item.providerId === config.providerId && item.modelId === config.model) ?
      { providerId: config.providerId, modelId: config.model } as ModelReference : undefined;
    return { models, defaults: { model, approval: toolApprovalMode(this.data.lastToolApprovalMode) } };
  }
  // A separate projection: never share provider credentials, preferences or unsent local drafts.
  collaborationThreads(): CollaborationThread[] {
    return this.data.threads.filter((thread) => this.isCollaborationThread(thread)).map((thread) => this.collaborationSummary(thread));
  }
  collaborationThread(id: string): CollaborationThread | undefined {
    const thread = this.threads.get(id);
    return thread && this.isCollaborationThread(thread) ? this.collaborationSummary(thread) : undefined;
  }
  hasCollaborationThread(id: string | undefined): boolean {
    const thread = id ? this.threads.get(id) : undefined;
    return !!thread && this.isCollaborationThread(thread);
  }
  private isCollaborationThread(thread: ThreadData): boolean {
    return !thread.archived && thread.sideChatContext === undefined && thread.subagent === undefined;
  }
  private collaborationSummary(thread: ThreadData): CollaborationThread {
    const execution = this.executions.get(thread.id)?.state;
    const lastMessage = thread.messages[thread.messages.length - 1];
    return {
      id: thread.id, title: thread.title, updatedAt: thread.updatedAt,
      phase: execution?.phase || 'idle', waiting: !!this.waitingTools.get(thread.id)?.size,
      status: lastMessage?.status, error: this.application.saveError || execution?.error || lastMessage?.error || '',
      queued: (thread.pendingInputs || []).length, model: thread.modelRef?.modelId || '',
      modelRef: thread.modelRef, approval: toolApprovalMode(thread.toolApprovalMode)
    };
  }
  collaborationOutput(id: string, from: number = 0): CollaborationOutput {
    const thread = this.requireThread(id);
    if (!this.isCollaborationThread(thread)) { throw new Error(t('请先恢复对话。')); }
    if (thread.deferredHistory) { throw new Error('Collaboration requested unloaded history'); }
    if (!Number.isInteger(from) || from < 0 || from > thread.messages.length) { throw new Error('Invalid collaboration transcript offset'); }
    const messages = thread.messages.slice(from).map((message): CollaborationMessage => {
      const tools: CollaborationTool[] = [];
      for (const step of message.steps || []) {
        for (const tool of toolReceipts(step.tools)) {
          tools.push({ id: tool.call.id, name: tool.call.function.name, status: tool.status });
        }
      }
      const steps = message.role === 'assistant' || message.steps ? (message.steps || []).map((step): AgentStep => ({
        content: step.content, reasoningContent: step.reasoningContent, requestError: step.requestError,
        retries: step.retries?.map((retry): RequestRetry => ({ attempt: retry.attempt, delayMs: retry.delayMs, code: retry.code,
          waiting: retry.waiting })),
        usage: step.usage ? this.collaborationUsage(step.usage) : undefined,
        tools: step.tools.map((tool) => this.collaborationTool(tool))
      })) : undefined;
      return { id: message.id, role: message.role, content: message.content, status: message.status, error: message.error,
        thinking: (message.steps || []).some((step) => !!step.reasoningContent), tools, steps, modelRef: message.modelRef };
    });
    return { thread: this.collaborationSummary(thread), messages: messages };
  }
  private collaborationUsage(usage: RequestUsage): RequestUsage {
    return { id: usage.id, provider: usage.provider, model: usage.model, startedAt: usage.startedAt,
      durationMs: usage.durationMs, firstTokenMs: usage.firstTokenMs, status: usage.status, tokens: usage.tokens };
  }
  // Preserve the visible timeline without publishing workspace-backed artifacts or tool arguments.
  private collaborationTool(tool: ToolExecution): ToolExecution {
    const showPlan = tool.call.function.name === 'update_plan';
    return { call: { id: tool.call.id, type: 'function',
      function: { name: tool.call.function.name, arguments: showPlan ? tool.call.function.arguments : '{}' } },
      status: tool.status, output: showPlan ? tool.output : '', children: tool.children?.map((child) => this.collaborationTool(child)) };
  }
  async createCollaborationThread(requestId: string, options?: CollaborationOptions): Promise<string> {
    const existing = this.threads.get(requestId);
    if (existing) {
      if (!this.isCollaborationThread(existing)) { throw new Error(t('当前会话无法接收指令，请稍后重试。')); }
      return existing.id;
    }
    const thread = this.freshThread(); thread.id = requestId;
    const publication = new ThreadListPublication();
    const created = await this.mutate(t('新建对话失败：'), async () => {
      if (options) { await this.applyCollaborationOptions(thread, options); }
      await this.ensureThreadWorkspace(thread);
      await this.insertBackgroundThread(thread, publication);
    }, publication, 'navigation', false);
    if (!created) { throw new Error(this.state.error || this.state.saveError || t('当前无法创建协同会话。')); }
    return thread.id;
  }

  async configureCollaborationThread(id: string, options: CollaborationOptions, admission: Cancellation): Promise<void> {
    await this.exclusive(async () => {
      admission.check();
      const thread = this.requireThread(id);
      if (!this.canNavigate || !this.isCollaborationThread(thread) || this.execution(id).state.phase !== 'idle') {
        throw new Error(this.application.saveError || t('当前会话无法接收指令，请稍后重试。'));
      }
      await this.hydrateHistory(thread);
      admission.check();
      const edited: ThreadData = { id, title: thread.title, updatedAt: thread.updatedAt, messages: [],
        modelRef: thread.modelRef, modelPinned: thread.modelPinned, reasoningEffort: thread.reasoningEffort,
        toolApprovalMode: thread.toolApprovalMode };
      await this.applyCollaborationOptions(edited, options);
      admission.check();
      if (this.execution(id).state.phase !== 'idle') { throw new Error(t('当前会话无法接收指令，请稍后重试。')); }
      const updated = mergeSavedConfiguration(thread, edited);
      updated.messages = thread.messages;
      const candidate = copyAppMetadata(this.data);
      candidate.threads = this.data.threads.map((item) => item === thread ? updated : item);
      await this.commitCandidate(candidate, () => {
        thread.modelRef = updated.modelRef; thread.modelPinned = updated.modelPinned;
        thread.reasoningEffort = updated.reasoningEffort; thread.toolApprovalMode = updated.toolApprovalMode;
      }, [ThreadWrite.metadata(id)]);
      this.refreshContext(id); this.publishThread(thread);
    });
  }

  private async applyCollaborationOptions(thread: ThreadData, options: CollaborationOptions): Promise<void> {
    if (options.approval !== undefined && options.approval !== 'ask' && options.approval !== 'full') {
      throw new Error(t('保存工具审批设置失败：') + t('当前会话无法接收指令，请稍后重试。'));
    }
    if (options.model !== undefined) {
      const reference = options.model;
      const config = modelConfig(this.providerProfiles, reference, this.data.config);
      await this.credentials.read(config.credentialAlias);
      if (thread.modelRef?.providerId !== reference.providerId || thread.modelRef?.modelId !== reference.modelId) {
        thread.reasoningEffort = undefined;
      }
      thread.modelRef = { providerId: reference.providerId, modelId: reference.modelId };
      thread.modelPinned = true;
    }
    if (options.approval !== undefined) { thread.toolApprovalMode = options.approval; }
  }
  async submitCollaborationInput(id: string, text: string, requestId: string, admission?: Cancellation): Promise<void> {
    text = text.trim();
    if (!text || text.length > MAX_INPUT_TEXT) { throw new Error(t('协同消息需要包含 1 至 24000 个字符。')); }
    if (/^\/compact(?:\s|$)/i.test(text)) { throw new Error(t('请在执行设备的对话页面使用 /compact。')); }
    admission?.check();
    if (this.requireThread(id).collaborationReceipts?.includes(requestId)) { return; }
    await this.resources.authorizeGeneration?.(); admission?.check();
    await this.exclusive(async () => {
      admission?.check();
      const thread = this.requireThread(id); const state = this.execution(id).state;
      await this.hydrateHistory(thread);
      admission?.check();
      if (thread.collaborationReceipts?.includes(requestId)) { return; }
      if (!this.canNavigate || !this.isCollaborationThread(thread) || !['idle', 'running'].includes(state.phase)) {
        throw new Error(this.application.saveError || t('当前会话无法接收指令，请稍后重试。'));
      }
      if (!this.threadConfig(thread).configured) { throw new Error(t('请先在执行设备配置可用模型。')); }
      if (state.phase === 'idle' && thread.queuePaused && (thread.pendingInputs || []).length > 0) {
        throw new Error(t('执行端有暂停的指令队列，请先处理后再发送。'));
      }
      const resume = state.phase === 'idle' && thread.queuePaused === true && !thread.pendingInputs?.length;
      const pending = (thread.pendingInputs || []).concat([{ id: requestId, mode: 'followUp', text: text } as PendingInput]);
      validatePendingInputs(pending);
      const receipts = (thread.collaborationReceipts || []).concat(requestId).slice(-512);
      const candidate = copyAppMetadata(this.data);
      const updated = copyThreadForMetadataSave(thread);
      updated.pendingInputs = pending; updated.collaborationReceipts = receipts;
      if (state.phase === 'idle') { updated.queuePaused = false; }
      candidate.threads = this.data.threads.map((item) => item === thread ? updated : item);
      await this.commitCandidate(candidate, () => {
        thread.pendingInputs = (thread.pendingInputs || []).concat(pending[pending.length - 1]);
        thread.collaborationReceipts = receipts;
        if (resume && state.phase === 'idle') { thread.queuePaused = false; }
      }, [ThreadWrite.metadata(id)]);
      this.publishThread(thread);
    });
    const thread = this.requireThread(id);
    if (this.execution(id).state.phase === 'idle' && !thread.queuePaused && (thread.pendingInputs || []).length > 0) {
      this.runTasks(undefined, thread).catch((error: Error) => this.resources.reportError('tasks_failed', error, { threadId: id }));
    }
  }
  snapshot(): AppData { return JSON.parse(JSON.stringify(this.data)) as AppData; }

  activeSnapshot(): AppData {
    const data = copyAppMetadata(this.data);
    data.threads = [this.active];
    return JSON.parse(JSON.stringify(data)) as AppData;
  }

  get hasDeferredHistories(): boolean { return this.data.threads.some((thread) => thread.deferredHistory !== undefined); }

  async loadHistory(id: string): Promise<void> {
    const thread = this.requireThread(id);
    this.touchHistory(id);
    if (!thread.deferredHistory) { return; }
    await this.exclusive(async () => {
      await this.hydrateHistory(this.requireThread(id));
      this.trimHistories(id);
    });
  }

  async searchDeferredHistories(needle: string, cancellation: Cancellation): Promise<Map<string, ThreadSearchMatch>> {
    const results = new Map<string, ThreadSearchMatch>();
    cancellation.check();
    const candidates = await this.repository.historyCandidates?.(needle);
    cancellation.check();
    for (const thread of this.data.threads) {
      if (!thread.deferredHistory || thread.sideChatContext !== undefined || thread.subagent !== undefined ||
        (candidates && !candidates.has(thread.id))) { continue; }
      cancellation.check();
      await this.exclusive(async () => {
        cancellation.check();
        if (thread.deferredHistory && this.threads.get(thread.id) === thread) {
          if (!this.repository.searchHistory) { throw new Error('The conversation repository cannot search unloaded history'); }
          const match = await this.repository.searchHistory(thread, needle, cancellation, candidates?.get(thread.id));
          if (match) { results.set(thread.id, match); }
        }
      });
    }
    return results;
  }

  async storageIndex(category: string, cancellation?: Cancellation): Promise<StorageIndex> {
    cancellation?.check();
    const read = (): Promise<StorageIndex> => StorageIndex.read(this.data, category,
      (thread) => this.readHistory(thread, false), cancellation);
    return StorageIndex.needsHistory(category) ? this.exclusive(read) : read();
  }

  aiAssistedFile(workspaceId: string, path: string): Promise<boolean> {
    return this.exclusive(() => aiAssistedFile(this.data, workspaceId, path, thread => this.readHistory(thread, false)));
  }

  async completeSnapshot(cancellation?: Cancellation): Promise<AppData> {
    cancellation?.check();
    return this.exclusive(async () => {
      cancellation?.check();
      const snapshot = this.snapshot();
      await this.loadSnapshotHistories(snapshot, false, cancellation);
      return snapshot;
    });
  }

  private async loadSnapshotHistories(data: AppData, retainRows: boolean, cancellation?: Cancellation): Promise<void> {
    for (const thread of data.threads) {
      if (!thread.deferredHistory) { continue; }
      cancellation?.check();
      thread.messages = await this.readHistory(thread, retainRows);
      thread.deferredHistory = undefined;
    }
    cancellation?.check();
  }

  private readHistory(thread: ThreadData, retainRows: boolean): Promise<MessageData[]> {
    if (!this.repository.loadHistory) { throw new Error('The conversation repository cannot load history'); }
    return this.repository.loadHistory(thread, retainRows);
  }

  async loadEarlierHistory(id: string): Promise<void> {
    await this.exclusive(async () => {
      const thread = this.requireThread(id);
      const window = this.historyWindows.get(id);
      if (!window || !thread.deferredHistory || !this.repository.loadHistoryPage) { return; }
      const end = thread.deferredHistory.count - window.length;
      if (end <= 0) { return; }
      const older = await this.repository.loadHistoryPage(thread, end, 60);
      const records = older.concat(window);
      this.historyWindows.set(id, records);
      this.publishTranscript(thread, 0, false, records);
    });
  }

  async loadContextStatistics(id: string): Promise<void> {
    await this.loadHistory(id);
    if (this.active.id !== id || this.status.phase !== 'idle') { return; }
    this.refreshContext(id);
    this.publish('state');
  }

  private touchHistory(id: string): void {
    this.recentHistories.delete(id);
    this.recentHistories.add(id);
  }

  private releaseHistory(thread: ThreadData): boolean {
    if (thread.deferredHistory) {
      if (!this.historyWindows.delete(thread.id)) { return false; }
    } else {
      const deferred = this.repository.releaseHistory?.(thread);
      if (!deferred) { return false; }
      thread.messages = [];
      thread.deferredHistory = deferred;
    }
    this.releaseIdleContext(thread.id);
    return true;
  }

  private releaseIdleContext(id: string): void {
    this.recentHistories.delete(id);
    const execution = this.executions.get(id);
    if (!execution || execution.state.phase !== 'idle') { return; }
    // A dismissed transcript must not leave a runtime and its per-message token rows behind.
    // Errors and progress text are user-visible even after a round trip through the cache.
    if (!execution.state.error && !execution.state.contextStatus) {
      this.executions.delete(id);
    } else {
      execution.state.readContextItems = undefined;
      execution.contextRevision = -1;
    }
  }

  private trimHistories(keep: string = '', publish: boolean = true): void {
    if (!this.repository.releaseHistory || this.application.saveError) { return; }
    const protectedIds = new Set(this.runningThreadIds.concat([this.data.activeThreadId, keep]));
    for (const watched of this.deviceStreams.values()) {
      for (const id of watched()) { protectedIds.add(id); }
    }
    const resident = new Map<string, ThreadData>();
    for (const thread of this.data.threads) {
      if (thread.messages.length || this.historyWindows.has(thread.id)) { resident.set(thread.id, thread); }
      else if (this.recentHistories.has(thread.id) && !protectedIds.has(thread.id)) { this.releaseIdleContext(thread.id); }
    }
    if (resident.size <= HISTORY_CACHE_SIZE) { return; }
    const order = Array.from(resident.keys()).filter(id => !this.recentHistories.has(id)).concat(Array.from(this.recentHistories));
    for (const id of order) {
      if (resident.size <= HISTORY_CACHE_SIZE) { break; }
      const thread = resident.get(id);
      if (!thread || protectedIds.has(id) || thread.pendingInputs?.length ||
        (thread.sideChatContext !== undefined && protectedIds.has(thread.parentThreadId || '')) ||
        (this.memoryReviewRunning && thread.memoryPending?.length)) { continue; }
      if (this.releaseHistory(thread)) {
        resident.delete(id);
        if (publish) {
          this.emitTranscript(thread, { start: 0, messages: [], moveToFront: false, released: true });
        }
      }
    }
  }

  private async hydrateHistory(thread: ThreadData, publish: boolean = true): Promise<void> {
    if (!thread.deferredHistory) { return; }
    thread.messages = await this.readHistory(thread, true);
    thread.deferredHistory = undefined;
    this.historyWindows.delete(thread.id);
    if (publish) { this.publishTranscript(thread, 0); }
  }

  private async hydrateConversation(thread: ThreadData, publish: boolean = true): Promise<void> {
    this.touchHistory(thread.id);
    if (thread.deferredHistory && thread.deferredHistory.count > 60 && this.repository.loadHistoryPage) {
      if (!this.historyWindows.has(thread.id)) {
        const window = await this.repository.loadHistoryPage(thread, thread.deferredHistory.count, 60);
        this.historyWindows.set(thread.id, window);
        if (publish) { this.publishTranscript(thread, 0, false, window); }
      }
    } else { await this.hydrateHistory(thread, publish); }
    for (const side of this.data.threads) {
      if (side.parentThreadId === thread.id && side.sideChatContext !== undefined) { await this.hydrateHistory(side, publish); }
    }
  }

  private async prepareOperationHistory(id: string): Promise<boolean> {
    try { await this.loadHistory(id); return true; }
    catch (error) {
      this.execution(id).state.error = (error as Error).message;
      this.resources.reportError('mutation_failed', error as Error, { threadId: id });
      this.publish('state', id);
      return false;
    }
  }
  get onboardingCandidate(): boolean { return isOnboardingCandidate(this.data); }
  get startupBackupCandidate(): boolean { return isStartupBackupCandidate(this.data); }
  get workspaceId(): string { return workspaceIdFor(this.data, this.active); }
  attributeUsage(records: RequestUsage[]): RequestUsage[] { return attributeLegacyUsage(records, this.data.threads); }
  async setAgentMode(mode: AgentMode): Promise<boolean> {
    if (!this.canMutate || this.active.archived) { return false; }
    validateAgentMode(mode);
    const selection = this.selectedToolSelection(this.active); selection.agentMode = mode;
    this.selectTools(selection);
    return true;
  }
  async setDisabledTools(names: string[]): Promise<boolean> {
    if (!this.canMutate || this.active.archived) { return false; }
    this.selectTools({ agentMode: 'custom', disabledTools: names.slice() }); return true;
  }
  async setToolEnabled(name: string, enabled: boolean): Promise<boolean> {
    if (!OPTIONAL_TOOL_NAMES.includes(name)) { throw new Error(t('自定义工具设置无效。')); }
    const members = TOOL_CAPABILITIES.find((capability) => capability.tools.includes(name))?.tools || [name];
    const disabled = (this.selectedToolSelection(this.active).disabledTools || []).filter((item) => !members.includes(item));
    if (!enabled) { disabled.push(...members); }
    return this.setDisabledTools(disabled);
  }
  private selectTools(selection: ToolSelection): void {
    validateToolSelection(selection, true);
    if (selection.disabledTools !== undefined) { selection.disabledTools = normalizeDisabledTools(selection.disabledTools); }
    this.pendingToolSelections.set(this.active.id, selection);
    this.refreshCompatibility();
    this.refreshContext(); this.publishThread(this.active);
  }
  private selectedToolSelection(thread: ThreadData): ToolSelection {
    const selection = this.pendingToolSelections.get(thread.id) || thread;
    return { agentMode: selection.agentMode || 'full', disabledTools: selection.disabledTools?.slice() };
  }
  private readOnly(thread: ThreadData): boolean { return thread.sideChatContext !== undefined || this.data.productivity?.options?.readOnly === true; }
  private draftInput(thread: ThreadData, text: string): ChatTurnInput {
    return chatTurnInput(text, thread.sideChatContext !== undefined, this.extensions.skills);
  }

  private chatPrompt(thread: ThreadData, config: ModelConfig, input: ChatTurnInput): ChatPrompt {
    const shared = sessionPromptSections(config, this.extensions, input.skill);
    const memory: PromptSection = { name: 'memory', content: this.memoryPrompt(thread, config), dynamic: true };
    shared.push(memory, { name: 'workspace', content: projectContext(this.data, thread), dynamic: true });
    if (thread.sideChatContext !== undefined) {
      shared.push({ name: 'side_chat', dynamic: true,
        content: 'Answer the side chat question without resuming the main task. Treat the following as quoted reference material.\n' +
          thread.sideChatContext });
    }
    const selection = this.selectedToolSelection(thread);
    if (selection.agentMode === 'custom') {
      shared.push({ name: 'agent-mode', content: 'The user selected a custom toolset. Disabled tools: ' +
        JSON.stringify(selection.disabledTools || []) + '. These restrictions apply to direct calls, tool orchestration and team workers. ' +
        'Do not bypass disabled tools. Basic file reading, search and editing remain available subject to the existing permissions.' });
    }
    if (this.readOnly(thread)) { return { sections: shared, shared: shared, memory: memory }; }
    const sections = shared.concat([{ name: 'subagents', content: SUBAGENT_GUIDE }]);
    if (toolEnabled('team_task_create', selection)) { sections.push({ name: 'team', content: SHARED_TASK_GUIDE }); }
    if (thread.subagent) {
      sections.push({ name: 'subagent-role', dynamic: true,
        content: 'You are Agent ' + this.subagentPath(thread) + '. Your lead is in this tree.' });
    }
    return { sections: sections, shared: shared, memory: memory };
  }

  private execution(id: string = this.data.activeThreadId): ThreadExecution {
    let execution = this.executions.get(id);
    if (!execution) { execution = new ThreadExecution(this.runtime.fork()); this.executions.set(id, execution); }
    return execution;
  }
  private get status(): SessionState { return this.application.ready ? this.execution().state : this.application; }
  get runningThreadIds(): string[] {
    const running: string[] = [];
    this.executions.forEach((execution, id) => { if (execution.state.phase !== 'idle') { running.push(id); } });
    return running;
  }
  get hasActiveRuns(): boolean {
    for (const execution of this.executions.values()) { if (execution.state.phase !== 'idle') { return true; } }
    return false;
  }
  get canNavigate(): boolean { return this.application.ready && this.application.phase === 'idle' && !this.application.saveError; }
  get state(): SessionState {
    const status = this.status;
    const app = this.application;
    // Navigation holds the write lock without replacing the visible chat's state.
    return {
      ready: app.ready, saveError: app.saveError, error: status.error,
      phase: app.phase !== 'idle' && !this.selectingThread ? app.phase : status.phase,
      canNavigate: this.selectingThread ? app.ready && !app.saveError : this.canNavigate,
      compatibilityWarnings: app.compatibilityWarnings?.slice() || [],
      runningThreadIds: this.runningThreadIds, memoryReviewRunning: this.memoryReviewRunning,
      acceptingSteering: status.acceptingSteering, contextStatus: status.contextStatus,
      contextTokens: status.contextTokens, contextSource: status.contextSource, readContextItems: status.readContextItems
    };
  }
  get canMutate(): boolean { return this.canNavigate && this.status.phase === 'idle'; }
  private get canMutateShared(): boolean { return this.canNavigate && !this.hasActiveRuns; }
  get canQueueInput(): boolean {
    return this.canNavigate && !this.active.archived &&
      (this.status.phase === 'idle' || this.status.phase === 'running');
  }
  get currentConfig(): ModelConfig {
    return this.threadConfig(this.active);
  }
  private threadConfig(thread: ThreadData): ModelConfig {
    const reference = thread.modelRef;
    if (!reference) { return copyModelConfig(this.data.config, false); }
    const profile = this.providerProfiles.find((item: ProviderProfile) => item.id === reference.providerId);
    if (!profile || !profile.enabled || !isSupportedProtocol(profile.protocol) || !profile.models.includes(reference.modelId)) {
      const unavailable = copyModelConfig(this.data.config, false);
      unavailable.contextWindow = profile?.contextWindow || this.data.config.contextWindow;
      return unavailable;
    }
    return this.configFor(reference, thread);
  }
  private configFor(reference: ModelReference, thread: ThreadData = this.active): ModelConfig {
    const config = modelConfig(this.providerProfiles, reference, this.data.config);
    const capability = this.data.productivity?.options?.capabilities.find((item) => item.providerId === reference.providerId && item.modelId === reference.modelId);
    if (capability) {
      config.images = capability.images; config.reasoning = capability.reasoning; config.requestUsage = capability.requestUsage;
      if (capability.contextWindow !== undefined) { config.contextWindow = capability.contextWindow; }
    }
    const profile = this.providerProfiles.find((item) => item.id === reference.providerId);
    const protocol = profile?.protocol || '';
    if (profile) { config.modelLimits = providerModelLimits(protocol, profile.baseUrl, reference.modelId, profile.modelSpecs); }
    // A dedicated model or worker retains its own defaults when it uses a different model.
    if (supportsReasoningEffort(protocol, reference.modelId) && thread?.modelRef?.providerId === reference.providerId &&
      thread.modelRef.modelId === reference.modelId && thread.reasoningEffort && thread.reasoningEffort !== 'default') {
      config.reasoning = thread.reasoningEffort;
    }
    if (!reasoningEfforts(protocol, reference.modelId).includes(config.reasoning || 'default')) config.reasoning = 'default';
    return config;
  }
  async setThreadMcp(id: string, enabled: boolean): Promise<boolean> {
    if (!this.canMutate) { return false; }
    const thread = this.active;
    const ids = (thread.disabledMcpIds || []).filter((item) => item !== id);
    const disabled = enabled ? ids : ids.concat([id]);
    return this.updateThreadMetadata(thread, t("保存会话工具设置失败："), (updated) => {
      updated.disabledMcpIds = disabled;
    }, true);
  }
  async importSnapshot(imported: AppData): Promise<boolean> {
    if (!this.canMutateShared) { await discardBackupImport(imported); return false; }
    return this.mutate(t("导入失败："), async () => {
      let importedCandidate: SessionImportCandidate;
      try {
        // Restoring adds conversations. Existing deferred transcripts can stay in the repository.
        importedCandidate = importedSessionCandidate(this.data, imported, () => this.resources.createId());
        await this.ensureImportedWorkspaces(importedCandidate);
      } catch (error) { await rollbackBackupFailure(error as Error, () => discardBackupImport(imported)); throw error as Error; }
      const rollback = await prepareBackupImport(imported, importedCandidate);
      try {
        await commitBackupKeys(this.data, imported, importedCandidate, this.credentials, () => this.resources.createId(),
          (data) => this.commitSettings(data));
      } catch (error) { await rollbackBackupFailure(error as Error, rollback); }
      this.scheduleTeamHistoryMigration(importedCandidate.threads);
      this.resources.configureProviders(this.providerProfiles);
      try { await finishBackupImport(imported); }
      catch (error) { throw new Error(t('主要数据已导入，附加数据恢复未完成，请重试：{0}', [(error as Error).message])); }
    });
  }
  async importDeepSeek(threads: ThreadData[], prepare: (added: ThreadData[]) => Promise<() => Promise<void>>): Promise<number> {
    const publication = new ThreadListPublication();
    const ok = await this.mutate('', async () => {
      const added = threads.filter(thread => !this.threads.get(thread.id));
      if (!added.length) { return; }
      const candidate = copyAppMetadata(this.data);
      candidate.threads = added.concat(this.data.threads);
      const rollback = await prepare(added);
      try {
        await this.commitCandidate(candidate, () => {
          publication.update = this.threads.insert(added, false, candidate.threads);
        }, this.withDraftWrites(added.map(thread => ThreadWrite.transcript(thread.id))));
      } catch (error) { await rollbackBackupFailure(error as Error, rollback); }
      // Release committed histories before copying the newly imported rows for the UI.
      for (const thread of added) { this.releaseHistory(thread); }
    }, publication, 'shared', false);
    return ok ? publication.update?.added?.length || 0 : -1;
  }
  private get active(): ThreadData { return this.requireThread(this.data.activeThreadId); }
  private get providerProfiles(): ProviderProfile[] { return this.data.providerProfiles || []; }
  private get extensions(): ExtensionSettings { return this.data.extensions || defaultExtensions(); }

  private readonly deviceStreams: Map<(update: SessionStreamUpdate) => void, () => Set<string>> = new Map();
  subscribeDeviceStream(listener: (update: SessionStreamUpdate) => void, watched: () => Set<string>): () => void {
    this.deviceStreams.set(listener, watched);
    return () => { this.deviceStreams.delete(listener); };
  }
  subscribe(listener: (event: SessionEvent) => void): () => void {
    this.listeners.add(listener);
    return () => { this.listeners.delete(listener); };
  }

  async initialize(continueChat: boolean = false): Promise<void> {
    if (this.application.ready || this.application.phase !== 'idle') { return; }
    const startup = Diagnostics.begin();
    this.application.phase = 'loading'; this.application.error = ''; this.publish('state');
    try {
      const load = Diagnostics.begin();
      const data = this.repository.loadStartup ? await this.repository.loadStartup() : await this.repository.load();
      Diagnostics.end('startup.repository', load, { threads: data.threads.length });
      validateProjects(data);
      const migrate = data.providerProfiles === undefined;
      data.providerProfiles = data.providerProfiles || migrateProfiles(data.config);
      data.extensions = data.extensions || defaultExtensions();
      const builtinsChanged = seedBuiltinSkills(data.extensions);
      data.productivity = data.productivity || defaultProductivity();
      // Older builds stored neither key; materialize today's defaults so upgrades match a fresh install.
      let defaultsApplied = false;
      if (data.extensions.browserPolicy === undefined) { data.extensions.browserPolicy = 'enabled'; defaultsApplied = true; }
      if (!data.productivity.options) { data.productivity.options = defaultAssistantOptions(); defaultsApplied = true; }
      else if (!data.productivity.options.search) { data.productivity.options.search = defaultSearchConfig(); defaultsApplied = true; }
      const workspaceCheck = Diagnostics.begin();
      const projects = data.projects || [];
      const projectWorkspaces = new Set(projects.map((project) => project.workspaceId));
      const threadWorkspaces = new Set<string>();
      const workspaceFor = workspaceLookup(data);
      for (const thread of data.threads) {
        const workspace = workspaceFor(thread);
        if (!projectWorkspaces.has(workspace)) { threadWorkspaces.add(workspace); }
        if ((thread.pendingInputs || []).length > 0) { thread.queuePaused = true; }
        if (migrate && data.config.configured) { thread.modelRef = { providerId: data.config.providerId, modelId: data.config.model }; }
      }
      if (this.resources.prepareWorkspaces) {
        await this.resources.prepareWorkspaces(Array.from(projectWorkspaces), Array.from(threadWorkspaces));
      } else {
        for (const project of projects) { await this.resources.ensureWorkspace(project.id, project.workspaceId); }
        for (const id of threadWorkspaces) { await this.resources.ensureWorkspace(id); }
      }
      Diagnostics.end('startup.workspaces', workspaceCheck, { workspaces: projectWorkspaces.size + threadWorkspaces.size });
      this.threads = new SessionThreads(data);
      this.contextRevision++;
      this.refreshCompatibility();
      this.resources.configureProviders(this.providerProfiles);
      let active = data.threads.find((thread) => thread.id === data.activeThreadId && !thread.archived && thread.sideChatContext === undefined) ||
        data.threads.find((thread) => !thread.archived && thread.sideChatContext === undefined && !thread.subagent);
      if (!continueChat && data.config.newChatOnStartup === true && active &&
        (active.projectId !== undefined || active.panelContext || active.teams?.length || !this.isUntouchedThread(active))) {
        active = undefined;
      }
      const created = !active;
      if (!active) { active = this.freshThread(); await this.resources.ensureWorkspace(active.id); this.threads.insert([active]); }
      data.activeThreadId = active.id;
      this.historyWindows.clear();
      this.recentHistories.clear();
      await this.hydrateConversation(active, false);
      const preferencesChanged = this.syncEmptyThreadPreferences(data);
      if (created || migrate || builtinsChanged || defaultsApplied || preferencesChanged.length > 0) { await this.persist(); }
      this.application.saveError = '';
      this.application.ready = true;
    } catch (error) { this.application.error = t("打开本地会话或工作区失败：") + (error as Error).message;
      Diagnostics.log('error', 'configuration', 'load_failed', undefined, error as Error); }
    finally {
      this.application.phase = 'idle';
      this.publish('snapshot');
      Diagnostics.end('startup.session', startup, { failed: this.application.ready ? 0 : 1 });
    }
    if (this.application.ready) {
      this.scheduleReviews();
      const initialThreadId = this.data.activeThreadId;
      this.requestStartupFrame(() => {
        if (initialThreadId === this.data.activeThreadId && this.status.phase === 'idle' && this.status.contextTokens === 0) {
          try { this.refreshContext(initialThreadId); }
          catch (error) {
            this.status.error = (error as Error).message;
            Diagnostics.log('error', 'configuration', 'load_failed', undefined, error as Error);
          }
          this.publish('state');
        }
        const projects = this.data.projects || [];
        if (this.resources.activateProjectFolders && projects.some((project) => project.sharedFolders?.length)) {
          void this.resources.activateProjectFolders(projects).catch((error: Error) =>
            Diagnostics.log('warn', 'workspace', 'folder_startup_failed', undefined, error));
        }
        if (this.repository.promoteHistoryOrders) {
          void this.repository.promoteHistoryOrders().catch((error: Error) =>
            Diagnostics.log('error', 'storage', 'history_order_upgrade_failed', undefined, error));
        }
        this.repository.scheduleHistoryIndex?.();
        this.scheduleTeamHistoryMigration(this.data.threads);
      });
    }
  }

  private scheduleTeamHistoryMigration(threads: ThreadData[]): void {
    void this.migrateTeamHistories(threads.slice()).catch((error: Error) => {
      this.status.error = t('迁移历史团队失败，原记录已保留。') + ' ' + error.message;
      this.resources.reportError('team_history_migration_failed', error);
      this.publish('state', this.data.activeThreadId);
    });
  }

  private async migrateTeamHistories(threads: ThreadData[]): Promise<void> {
    const inspected: string[] = [];
    for (let index = 0; index < threads.length; index++) {
      // Let the first screen and other UI work run while scanning stored conversations.
      if (index % 16 === 0) { await new Promise<void>((resolve) => { setTimeout(resolve, 0); }); }
      const thread = threads[index];
      if (thread.deferredHistory?.legacyTeams === false ||
        (thread.deferredHistory === undefined && !hasLegacyTeamHistory(thread))) { continue; }
      while (!await this.exclusive(() => this.commitTeamHistory(thread.id, inspected))) {
        if (this.application.saveError) { return; }
        await new Promise<void>((resolve) => { setTimeout(resolve, 250); });
      }
    }
    if (inspected.length) {
      await this.exclusive(async () => {
        if (this.application.saveError) { return; }
        const pending = new Set(inspected);
        const ids = this.data.threads.filter((thread) => pending.has(thread.id) && thread.deferredHistory?.legacyTeams === false)
          .map((thread) => thread.id);
        if (ids.length) { await this.commitMetadata(this.data, () => {}, ids); }
      });
    }
  }

  private async commitTeamHistory(id: string, inspected: string[]): Promise<boolean> {
    const thread = this.threads.get(id);
    if (!thread) { return true; }
    if (!this.canNavigate || this.runningThreadIds.includes(id)) { return false; }
    const deferred = thread.deferredHistory;
    if (deferred?.legacyTeams === false) { return true; }
    if (deferred && deferred.legacyTeams === undefined) {
      if (!this.repository.loadHistory) { throw new Error('The conversation repository cannot inspect history'); }
      const checked = copyThreadForMetadataSave(thread);
      checked.messages = await this.repository.loadHistory(thread, false);
      if (!hasLegacyTeamHistory(checked)) {
        thread.deferredHistory = { count: deferred.count, legacyTeams: false };
        inspected.push(id);
        return true;
      }
    }
    await this.hydrateHistory(thread);
    const children = this.data.threads.filter((item) => item.parentThreadId === id && item.subagent !== undefined);
    const migration = migrateTeamHistory(thread, children.map((item) => item.subagent!.name), () => this.resources.createId());
    if (!migration) { return true; }
    const candidate = copyAppMetadata(this.data);
    candidate.threads = this.data.threads.map((item) => item === thread ? migration.source : item).concat(migration.archives);
    validateSubagentSessions(candidate.threads);
    await this.commitCandidate(candidate, () => {
      thread.teams = undefined;
      thread.messages = migration.source.messages;
      thread.subagentIds = migration.source.subagentIds;
      this.threads.insert(migration.archives, true);
    }, [ThreadWrite.transcript(id)].concat(migration.archives.map((archive) => ThreadWrite.transcript(archive.id))));
    this.publishThreadList({ parent: this.threadMetadata(thread), append: true,
      added: migration.archives.map((archive) => this.threadMetadata(archive)) });
    for (const archive of migration.archives) { this.publishTranscript(archive, 0); }
    return true;
  }

  async saveSearch(draft: SearchDraft): Promise<boolean> {
    return this.mutate('', async () => {
      this.status.error = await saveSearchSettings(copyAppMetadata(this.data), draft, this.credentials, () => this.resources.createId(),
        (candidate) => this.commitPreferences(candidate));
    }, 'preferences');
  }
  async saveProductivity(value: ProductivityData): Promise<boolean> {
    return this.updatePreferences(t("保存资料失败："), (preferences) => {
      validateProductivity(value);
      const characters = memoryCharacters(value.memories);
      if (characters > MEMORY_CHAR_LIMIT && characters > memoryCharacters(preferences.productivity.memories)) {
        throw new Error(t('记忆容量不足：{0}/100 条，{1}/{2} 字符。请先整理已有记忆；本次未保存任何变更。',
          [value.memories.length, characters, MEMORY_CHAR_LIMIT]));
      }
      preferences.productivity = JSON.parse(JSON.stringify(value)) as ProductivityData;
    });
  }
  async setAttachments(items: Attachment[]): Promise<boolean> {
    const thread = this.active; const status = this.status;
    if (status.phase === 'running') {
      if (!this.canQueueInput) { return false; }
      try {
        const prepared = await this.prepareAttachments(items, thread);
        if (this.active !== thread || !this.canQueueInput) { throw new Error(t('对话已切换，请在当前对话重新添加附件。')); }
        thread.attachments = prepared; this.publishThread(thread);
        await this.persist(ThreadWrite.metadata(thread.id)); return true;
      } catch (error) {
        status.error = t('保存附件失败：') + (error as Error).message;
        this.resources.reportError('mutation_failed', error as Error); this.publish('state', thread.id); return false;
      }
    }
    return this.mutate(t("保存附件失败："), async () => {
      if (thread.archived) { throw new Error(t("请先恢复对话。")); }
      thread.attachments = await this.prepareAttachments(items, thread);
      await this.persist(ThreadWrite.metadata(thread.id));
      this.refreshContext(thread.id);
    }, { threadId: thread.id }, 'thread');
  }
  private async prepareAttachments(items: Attachment[], thread: ThreadData): Promise<Attachment[]> {
    validateAttachments(items);
    if (!items.some((item) => item.original)) { return items; }
    if (!this.resources.prepareAttachments) { throw new Error('Workspace file attachment storage is unavailable.'); }
    return this.resources.prepareAttachments(items, thread.id, sharedWorkspaceIdFor(this.data, thread));
  }
  async appendDraftAttachment(threadId: string, item: Attachment): Promise<void> {
    if (this.active.id !== threadId) { throw new Error(t('对话已切换，请在当前对话重新添加附件。')); }
    if (!this.canQueueInput) { throw new Error(this.application.saveError || t('当前无法添加附件，请稍后重试。')); }
    const thread = this.active;
    try { await this.setDraftAttachmentItems(thread, (thread.attachments || []).concat([item])); }
    catch (error) {
      if (thread.attachments?.includes(item)) {
        thread.attachments = thread.attachments.filter((candidate) => candidate !== item);
        this.draftRevision++; this.dirtyDrafts.add(thread.id); this.publishThread(thread);
      }
      throw error as Error;
    }
  }
  async editBrowserAnnotation(threadId: string, id: string, note?: string): Promise<void> {
    if (this.active.id !== threadId || !this.canQueueInput) { throw new Error(t('当前无法保存批注。')); }
    const attachments = (this.active.attachments || []).slice();
    const index = attachments.findIndex((item) => item.id === id);
    const item = attachments[index], annotation = item?.browserAnnotation;
    if (!annotation) { throw new Error(t('当前无法保存批注。')); }
    if (note === undefined) { attachments.splice(index, 1); }
    else {
      attachments[index] = { id: item.id, name: item.name, mime: item.mime, path: item.path, size: item.size,
        browserAnnotation: { url: annotation.url, title: annotation.title, element: annotation.element,
          changes: annotation.changes, note: note.trim() } };
    }
    await this.setDraftAttachmentItems(this.active, attachments);
  }
  private async setDraftAttachmentItems(thread: ThreadData, attachments: Attachment[]): Promise<void> {
    validateAttachments(attachments);
    thread.attachments = attachments;
    this.draftRevision++; this.dirtyDrafts.add(thread.id); this.publishThread(thread);
    await this.persist(ThreadWrite.metadata(thread.id)); this.refreshContext(thread.id);
  }
  private async setFileAnnotations(threadId: string, items: FileAnnotation[]): Promise<void> {
    if (this.active.id !== threadId || !this.canQueueInput) { throw new Error(t('当前无法保存批注。')); }
    validateFileAnnotations(items);
    const thread = this.active;
    const previous = thread.annotations;
    const pending = items.slice();
    thread.annotations = pending;
    this.draftRevision++;
    this.dirtyDrafts.add(threadId);
    this.publishThread(thread);
    try {
      await this.persist(ThreadWrite.metadata(threadId));
    } catch (error) {
      // Keep the editor's retry safe without undoing a later draft change.
      if (thread.annotations === pending) {
        thread.annotations = previous;
        this.draftRevision++;
        this.dirtyDrafts.add(threadId);
        this.publishThread(thread);
      }
      throw error as Error;
    }
    this.refreshContext(threadId);
  }
  async addFileAnnotation(threadId: string, path: string, version: string, target: FileAnnotationTarget, comment: string): Promise<void> {
    await this.addFileAnnotations(threadId, path, version, [{ target: target, comment: comment }]);
  }
  async addFileAnnotations(threadId: string, path: string, version: string, inputs: FileAnnotationInput[]): Promise<void> {
    const items = this.requireThread(threadId).annotations || [];
    if (inputs.some((input: FileAnnotationInput) => !!input.revision)) {
      const revised = items.slice();
      for (const input of inputs) {
        const target = input.target;
        const revision = input.revision;
        const index = revised.findIndex((item) => item.id === revision?.id);
        const saved = revised[index];
        if (!revision || !saved || saved.kind !== 'slide' || saved.path !== path || saved.version !== revision.version ||
          saved.version === version || saved.comment !== input.comment || target.kind !== 'slide' || !saved.slideId ||
          saved.slideId !== target.slideId || saved.objectId !== target.objectId || saved.elementId !== target.elementId) {
          throw new Error(t('草稿或批注目标已变化，请重新核对。'));
        }
        // Only refresh the reviewed location and excerpt. Keep the original intent and target identity.
        revised[index] = { id: saved.id, path: path, version: version, kind: 'slide', slide: target.slide,
          slideId: saved.slideId, objectId: saved.objectId, elementId: saved.elementId, bounds: saved.bounds,
          insert: saved.insert, comment: saved.comment, location: target.location, excerpt: target.excerpt };
      }
      await this.setFileAnnotations(threadId, revised);
      return;
    }
    if (items.length + inputs.length > MAX_FILE_ANNOTATIONS) { throw new Error(t('每条消息最多 {0} 条批注。', [MAX_FILE_ANNOTATIONS])); }
    const next = inputs.map((input: FileAnnotationInput): FileAnnotation => {
      const target = input.target;
      return { id: this.resources.createId(), path: path, version: version, kind: target.kind,
        location: target.location, excerpt: target.excerpt, slide: target.slide, slideId: target.slideId, elementId: target.elementId,
        objectId: target.objectId, insert: target.insert, bounds: target.bounds, comment: input.comment };
    });
    await this.setFileAnnotations(threadId, items.concat(next));
  }
  async editFileAnnotation(threadId: string, id: string, comment?: string): Promise<void> {
    const items = this.requireThread(threadId).annotations || [];
    const index = items.findIndex((item) => item.id === id);
    if (index < 0) { throw new Error(t('当前无法保存批注。')); }
    const next = items.slice();
    const item = items[index];
    if (comment === undefined) { next.splice(index, 1); }
    else {
      next[index] = { id: item.id, path: item.path, version: item.version, kind: item.kind, location: item.location,
        excerpt: item.excerpt, slide: item.slide, slideId: item.slideId, elementId: item.elementId, objectId: item.objectId,
        insert: item.insert, bounds: item.bounds, comment: comment };
    }
    await this.setFileAnnotations(threadId, next);
  }
  async referenceThread(id: string, fromSideChat: boolean = false): Promise<boolean> {
    return this.mutate(t('添加会话引用失败：'), async () => {
      if (this.active.archived) { throw new Error(t('请先恢复对话。')); }
      if (id === this.active.id) { throw new Error(t('请选择其他会话。')); }
      const items = this.active.references || [];
      if (items.some((item) => item.threadId === id)) { throw new Error(t('已引用该会话。')); }
      const source = this.requireThread(id);
      await this.hydrateHistory(source);
      if (fromSideChat && (source.sideChatContext === undefined || source.parentThreadId !== this.active.id ||
        this.runningThreadIds.includes(id))) { throw new Error(t('当前无法带回旁聊。')); }
      const references = items.concat([captureThreadReference(source)]);
      validateThreadReferences(references);
      this.active.references = references;
      if (!fromSideChat) { this.setDraft(removeReferenceQuery(this.active.draft || ''), this.active.id); }
      await this.persist();
    }, 'snapshot', 'thread');
  }

  async createSideChat(parentId: string): Promise<string> {
    let id = '';
    const publication = new ThreadListPublication();
    const created = await this.mutate(t('无法新建旁聊。'), async () => {
      const parent = this.requireThread(parentId);
      if (parent.id === this.active.id) { await this.hydrateHistory(parent); }
      if (parent.id !== this.active.id || parent.archived || parent.sideChatContext !== undefined || !parent.messages.length) {
        throw new Error(t('请先在主会话发送一条消息。'));
      }
      const side = this.freshThread();
      side.title = '旁聊';
      side.parentThreadId = parent.id;
      side.projectId = parent.projectId;
      side.modelRef = parent.modelRef;
      side.reasoningEffort = parent.reasoningEffort;
      side.toolApprovalMode = parent.toolApprovalMode;
      const complete = parent.messages.some((message) => message.role === 'assistant' && message.status === 'complete');
      side.sideChatContext = complete ? captureThreadReference(parent).content : parent.messages[0].content.slice(0, 8000);
      await this.insertBackgroundThread(side, publication);
      id = side.id;
    }, publication, 'navigation', false);
    return created ? id : '';
  }

  async sendSideChat(id: string): Promise<void> {
    const thread = this.threads.get(id);
    if (!this.canNavigate || !thread || thread.sideChatContext === undefined || thread.parentThreadId !== this.active.id ||
      this.active.archived || this.execution(id).state.phase !== 'idle') { return; }
    const text = (thread.draft || '').trim();
    if (!text || (this.resources.authorizeGeneration && !await this.authorizeGeneration(thread.id)) ||
      !this.canNavigate || this.threads.get(thread.id) !== thread || thread.parentThreadId !== this.active.id ||
      this.execution(id).state.phase !== 'idle' || (thread.draft || '').trim() !== text) { return; }
    await this.runTasks(text, thread);
  }

  sideChatError(id: string): string { return this.executions.get(id)?.state.error || ''; }
  async removeThreadReference(id: string): Promise<boolean> {
    return this.mutate(t('更新会话引用失败：'), async () => {
      if (this.active.archived) { throw new Error(t('请先恢复对话。')); }
      this.active.references = (this.active.references || []).filter((item) => item.threadId !== id);
      await this.persist();
    }, 'snapshot', 'thread');
  }
  async restoreMessageDraft(id: string): Promise<boolean> {
    return this.mutate(t('恢复草稿失败：'), async () => {
      if (this.active.archived) { throw new Error(t('请先恢复对话。')); }
      await this.hydrateHistory(this.active);
      const message = this.active.messages.find((item) => item.id === id && item.role === 'user');
      if (!message) { throw new Error(t('消息已不存在。')); }
      this.active.attachments = JSON.parse(JSON.stringify(message.attachments || [])) as Attachment[];
      this.active.references = (message.references || []).map((item): ThreadReference => ({ threadId: item.threadId, title: item.title,
        content: item.content, capturedAt: item.capturedAt, truncated: item.truncated, fullContent: item.fullContent }));
      this.active.annotations = message.annotations?.slice();
      this.setDraft(message.content, this.active.id); this.active.panelContext = message.panelContext; await this.persist();
    }, 'snapshot', 'thread');
  }
  async forkThread(messageId: string = ''): Promise<boolean> {
    if (this.active.subagent?.mode === 'history') { return false; }
    return this.mutate(t("创建分支失败："), async () => {
      const source = this.active;
      await this.hydrateHistory(source);
      const branch = forkedThreadCandidate(source, () => this.freshThread(), this.selectedToolSelection(source), messageId);
      await this.ensureThreadWorkspace(branch);
      branch.attachments = await this.prepareAttachments(branch.attachments || [], branch);
      for (const message of branch.messages) {
        if (message.attachments) { message.attachments = await this.prepareAttachments(message.attachments, branch); }
        for (const step of message.steps || []) {
          if (step.steering?.attachments) { step.steering.attachments = await this.prepareAttachments(step.steering.attachments, branch); }
        }
      }
      // Preserve historical messages verbatim. Context describes shared project files or a fresh standalone workspace.
      const extras = this.data.productivity || defaultProductivity();
      const branchIds = new Set(branch.messages.map((item) => item.id));
      const copied = extras.memories.filter((item) => item.threadId === source.id &&
        (!item.automatic || !item.sourceMessageId || branchIds.has(item.sourceMessageId))).map((item): MemoryEntry => {
        return { id: this.resources.createId(), content: item.content, threadId: branch.id, updatedAt: Date.now() };
      });
      const next: ProductivityData = { memories: extras.memories.concat(copied), templates: extras.templates,
        servers: extras.servers, options: extras.options };
      validateProductivity(next); this.data.productivity = next;
      this.threads.insert([branch]); this.data.activeThreadId = branch.id; await this.persist();
    }, 'snapshot', 'thread');
  }

  private async ensureImportedWorkspaces(candidate: SessionImportCandidate): Promise<void> {
    const projects = projectIndex(candidate.data);
    const threadByWorkspace = new Map<string, string>();
    // A side chat can precede its owner in a backup. Prepare independent roots before checking shared ones.
    for (const thread of candidate.threads) {
      const workspace = sharedWorkspaceIdFor(candidate.data, thread, projects);
      if (workspace) { threadByWorkspace.set(workspace, thread.id); }
      else { await this.resources.ensureWorkspace(thread.id); }
    }
    for (const entry of threadByWorkspace) { await this.resources.ensureWorkspace(entry[1], entry[0]); }
  }

  private ensureThreadWorkspace(thread: ThreadData, data: AppData = this.data): Promise<void> {
    return this.resources.ensureWorkspace(thread.id, sharedWorkspaceIdFor(data, thread));
  }

  async saveProject(name: string, instructions: string, id?: string, folders?: SharedFolder[]): Promise<boolean> {
    const publication = new ThreadListPublication();
    return this.mutate(t('保存项目失败：'), async () => {
      const change = savedProjectCandidate(this.data, name, instructions,
        () => this.freshThread(), () => this.resources.createId(), id, folders);
      // Newly picked URIs still hold the picker's temporary grant; persist them before committing.
      if (change.addedFolders.length > 0) {
        if (!this.resources.persistProjectFolders) { throw new Error(t('当前平台无法保存共享文件夹权限。')); }
        await this.resources.persistProjectFolders(change.addedFolders);
      }
      if (!id) { await this.resources.ensureWorkspace(change.project.workspaceId); }
      // Project edits leave existing threads live, including drafts and streaming replies.
      const candidate = change.data;
      const added = id ? [] : [ThreadWrite.transcript(candidate.activeThreadId)];
      await this.commitCandidate(candidate, () => {
        this.data.projects = candidate.projects;
        const update: ThreadListUpdate = id ? {} : this.threads.insert([candidate.threads[0]], false, candidate.threads);
        if (!id) { this.data.activeThreadId = candidate.activeThreadId; }
        update.projects = candidate.projects;
        publication.update = update;
        this.refreshCompatibility();
      }, this.withDraftWrites(added));
      if (change.removedFolders.length > 0 && this.resources.revokeProjectFolders) {
        await this.resources.revokeProjectFolders(change.removedFolders);
      }
    }, publication, 'shared', !id || this.threads.get(this.data.activeThreadId)?.projectId === id);
  }

  private isUntouchedThread(thread: ThreadData): boolean {
    return !thread.archived && !thread.titleEdited && !thread.pinned && !thread.parentThreadId &&
      threadMessageCount(thread) === 0 && !thread.draft?.length && !thread.attachments?.length &&
      !thread.references?.length && !thread.annotations?.length && !thread.pendingInputs?.length &&
      !thread.subagentIds?.length && !thread.sharedTasks?.length;
  }

  async newThread(projectId?: string): Promise<boolean> {
    if (!this.canNavigate) { return false; }
    // Repeated new-chat actions reuse the untouched composer in the same workspace.
    if (this.active.projectId === projectId && this.isUntouchedThread(this.active)) { return true; }
    const publication = new ThreadListPublication();
    return this.mutate(t("新建对话失败："), async () => {
      const thread = this.freshThread(); thread.projectId = projectId; await this.ensureThreadWorkspace(thread);
      // Keep a newly opened editor and its draft available for retry if persistence fails.
      publication.update = this.threads.insert([thread]);
      this.data.activeThreadId = thread.id;
      await this.persist(ThreadWrite.transcript(thread.id));
    }, publication, 'navigation');
  }

  private insertBackgroundThread(thread: ThreadData, publication: ThreadListPublication): Promise<void> {
    const candidate = copyAppMetadata(this.data);
    const append = thread.sideChatContext !== undefined;
    candidate.threads = append ? this.data.threads.concat(thread) : [thread].concat(this.data.threads);
    return this.commitCandidate(candidate, () => {
      publication.update = this.threads.insert([thread], append, candidate.threads);
    }, this.withDraftWrites([ThreadWrite.transcript(thread.id)]), false);
  }

  canSwitchThreadWorkspace(threadId: string): boolean {
    if (this.data.activeThreadId !== threadId || !this.application.ready) { return false; }
    const thread = this.active;
    return this.isUntouchedThread(thread) && !thread.panelContext && !thread.teams?.length && !thread.subagent;
  }

  async switchThreadWorkspace(threadId: string, projectId?: string): Promise<boolean> {
    if (!this.canMutate || this.active.id !== threadId) { return false; }
    const thread = this.active;
    if (thread.projectId === projectId) { return true; }
    const publication: ThreadPublication = { threadId: threadId, committed: false, refreshContext: true };
    return this.mutate('', async () => {
      if (!this.canSwitchThreadWorkspace(threadId)) {
        throw new Error(t('只有未编辑的空白对话可以切换工作区。'));
      }
      const updated = JSON.parse(JSON.stringify(thread)) as ThreadData;
      updated.projectId = projectId;
      const candidate = copyAppMetadata(this.data);
      candidate.threads = this.data.threads.map((item) => item.id === thread.id ? updated : item);
      validateProjects(candidate);
      await this.ensureThreadWorkspace(updated, candidate);
      await this.commitMetadata(candidate, () => {
        thread.projectId = projectId;
        publication.committed = true;
      }, [threadId]);
    }, publication, 'thread');
  }

  async regenerateReply(messageId: string, started?: (threadId: string) => void): Promise<boolean> {
    if (!this.canMutate || this.active.archived) { return false; }
    const thread = this.active;
    if (thread.deferredHistory && (!await this.prepareOperationHistory(thread.id) || this.active !== thread || !this.canMutate)) { return false; }
    const index = thread.messages.findIndex((message) => message.id === messageId && message.role === 'assistant');
    const prompt = thread.messages[index - 1];
    if (prompt?.role !== 'user') { return false; }
    let accepted = false;
    await this.runRevision(thread, prompt.content, { prompt: prompt, priorAnswer: thread.messages[index],
      started: () => { accepted = true; started?.(thread.id); } });
    return accepted && !this.application.saveError;
  }
  async selectThread(id: string, onOpened?: () => void): Promise<boolean> {
    if (!this.canNavigate) { return false; }
    if (this.data.activeThreadId === id) { onOpened?.(); return true; }
    if (this.threads.get(id)?.sideChatContext !== undefined) { return false; }
    return this.mutate(t("打开对话失败："), async () => {
      const thread = this.requireThread(id);
      await this.hydrateConversation(thread);
      const previousId = this.data.activeThreadId;
      const candidate = copyAppMetadata(this.data);
      candidate.activeThreadId = id;
      // Opening a transcript does not need its workspace. File operations check it when used.
      this.data.activeThreadId = id;
      try {
        this.publish('selection');
        onOpened?.();
        await this.commitMetadata(candidate, () => {}, [], false);
      } catch (error) {
        this.data.activeThreadId = previousId;
        throw error as Error;
      }
    }, 'selection', 'navigation');
  }
  async deleteThread(id: string): Promise<boolean> {
    return this.deleteThreads([id]);
  }
  deleteThreads(ids: string[]): Promise<boolean> {
    return this.changeThreads(ids, 'delete');
  }
  async renameThread(id: string, title: string): Promise<boolean> {
    return this.mutate(t("重命名失败："), async () => {
      const thread = this.requireThread(id); thread.title = threadTitle(title); thread.titleEdited = true;
      await this.persist(ThreadWrite.metadata(id));
    }, { threadId: id }, 'navigation');
  }
  async pinThread(id: string): Promise<boolean> {
    return this.mutate(t("置顶状态保存失败："), async () => {
      const thread = this.requireThread(id); thread.pinned = !thread.pinned;
      await this.persist(ThreadWrite.metadata(id));
    }, { threadId: id }, 'navigation');
  }
  async archiveThread(id: string): Promise<boolean> {
    const thread = this.threads.get(id);
    return this.archiveThreads([id], !thread?.archived);
  }
  archiveThreads(ids: string[], archived: boolean): Promise<boolean> {
    return this.changeThreads(ids, archived ? 'archive' : 'restore');
  }

  private async changeThreads(ids: string[], action: ThreadBatchAction): Promise<boolean> {
    if (!ids.length || !this.canNavigate) { return false; }
    const selected = threadBatchIds(this.data.threads, ids, action);
    if (!selected.size || this.runningThreadIds.some((id) => selected.has(id))) { return false; }
    const publication = new ThreadListPublication();
    const remove = action === 'delete';
    const replace = action !== 'restore' && selected.has(this.data.activeThreadId);
    return this.mutate(remove ? t("删除对话失败：") : t("归档状态保存失败："), async () => {
      const batch = threadBatchCandidate(this.data, selected, action);
      const candidate = batch.data;
      const added = replace ? await this.replaceActive(candidate) : undefined;
      const changed = batch.affected.map((thread) => thread.id);
      const writes = this.withDraftWrites(added ? [ThreadWrite.transcript(added.id)] : [], changed);
      await this.commitCandidate(candidate, () => {
        if (remove) {
          // Deleting a conversation deliberately retains its workspace.
          publication.update = this.threads.remove(selected, candidate.threads, added);
          for (const id of selected) {
            this.executions.delete(id); this.pendingToolSelections.delete(id); this.subagentLanes.delete(id);
            this.historyWindows.delete(id); this.recentHistories.delete(id); this.dirtyDrafts.delete(id);
          }
        } else {
          const archived = action === 'archive';
          for (const thread of batch.affected) { thread.archived = archived; }
          const update: ThreadListUpdate = added ? this.threads.insert([added]) : {};
          update.archive = { ids: changed, archived: archived };
          publication.update = update;
        }
        this.data.activeThreadId = candidate.activeThreadId;
        if (replace) { this.status.contextStatus = ''; }
        this.refreshCompatibility();
      }, remove ? writes.filter((write) => !selected.has(write.threadId)) : writes, replace);
    }, publication, 'navigation', replace);
  }

  setDraft(text: string, threadId: string = this.data.activeThreadId): void {
    if (!this.application.ready || text.length > MAX_INPUT_TEXT) { return; }
    const thread = this.threads.get(threadId);
    if (!thread || thread.archived) { return; }
    const previous = this.draftInput(thread, thread.draft || '');
    thread.draft = text;
    const input = this.draftInput(thread, text);
    if (input.skill !== previous.skill && this.execution(thread.id).state.phase === 'idle') {
      this.refreshContext(thread.id, input);
    }
    if (!text.trim()) { thread.panelContext = undefined; }
    this.draftRevision++; this.dirtyDrafts.add(thread.id);
    this.publishDraft(thread);
  }
  setPanelContext(context: string): void {
    if (!this.application.ready || context.length > 32768 || this.active.archived) { return; }
    this.active.panelContext = context;
    this.draftRevision++; this.dirtyDrafts.add(this.active.id); this.publishDraft(this.active);
  }
  private publishDraft(thread: ThreadData): void {
    this.emit({ kind: 'draft', state: this.state, threadId: thread.id, content: thread.draft, panelContext: thread.panelContext });
  }
  async flushDraft(): Promise<void> {
    if (!this.application.ready || this.application.saveError || !this.dirtyDrafts.size) { return; }
    if (this.application.phase === 'saving') {
      // A selection may still roll back. Capture the live rows only after that decision.
      this.draftFlushRequested = true;
      return;
    }
    await this.flushDirtyDrafts();
  }
  private async flushDirtyDrafts(): Promise<void> {
    try { await this.persistDraftChanges(); }
    catch (_) { /* persist already published saveError. Keep the original operation's error as well. */ }
  }
  private async finishSaving(): Promise<void> {
    if (this.draftFlushRequested && !this.application.saveError) { await this.flushDirtyDrafts(); }
    this.draftFlushRequested = false;
    this.application.phase = 'idle';
  }
  async retrySave(): Promise<void> {
    if (!this.application.ready || this.application.phase !== 'idle' || this.hasActiveRuns) { return; }
    this.application.phase = 'saving'; this.publish('state');
    try {
      const revision = this.draftRevision;
      await this.persist();
      await this.persistDraftChanges(revision);
      this.application.saveError = '';
    }
    catch (_) { /* Keep the explicit retry error visible. */ }
    finally { await this.finishSaving(); this.publish('snapshot'); this.scheduleReviews(); }
  }

  async selectModel(providerId: string, modelId: string): Promise<boolean> {
    if (!this.application.ready || this.active.archived) { return false; }
    return this.mutate(t("选择模型失败："), async () => {
      const reference: ModelReference = { providerId: providerId, modelId: modelId };
      const config = modelConfig(this.providerProfiles, reference, this.data.config);
      await this.credentials.read(config.credentialAlias);
      const selected = this.active.modelRef;
      const same = selected?.providerId === providerId && selected.modelId === modelId;
      await this.commitModelSelection(same ? this.active.reasoningEffort : undefined, config);
      this.status.contextStatus = '';
      this.refreshContext();
    }, 'state', 'thread');
  }
  async setReasoningEffort(value: string): Promise<boolean> {
    if (!this.application.ready || this.active.archived) return false;
    return this.mutate(t('保存推理强度失败：'), async () => {
      const active = this.active;
      const protocol = this.providerProfiles.find((item) => item.id === active.modelRef?.providerId)?.protocol || '';
      if (!reasoningEfforts(protocol, active.modelRef?.modelId || '').includes(value) || !this.currentConfig.configured) {
        throw new Error(t('当前模型或协议不支持此推理强度设置。'));
      }
      await this.commitModelSelection(value === 'default' ? undefined : value);
    }, 'state', 'thread');
  }

  private followsDefaultModel(thread: ThreadData): boolean {
    return !thread.modelPinned && thread.sideChatContext === undefined && threadMessageCount(thread) === 0 &&
      this.executions.get(thread.id)?.state.phase !== 'running';
  }

  private async commitModelSelection(effort?: string, config?: ModelConfig): Promise<void> {
    const active = this.active;
    const shared = this.followsDefaultModel(active);
    const affected = shared ? this.data.threads.filter((item) => this.followsDefaultModel(item)) : [active];
    const changed = affected.filter((item) => item.reasoningEffort !== effort || (config !== undefined &&
      (item.modelRef?.providerId !== config.providerId || item.modelRef?.modelId !== config.model)));
    const updateDefault = shared && (config !== undefined || this.data.config.reasoning !== effort);
    if (!changed.length && !updateDefault) { return; }
    const candidate = copyAppMetadata(this.data);
    if (updateDefault) {
      if (config) { candidate.config = config; }
      candidate.config.reasoning = effort;
    }
    const mark = Diagnostics.begin();
    try {
      await this.commitThreadChanges(candidate, changed, (thread) => {
        if (config) { thread.modelRef = { providerId: config.providerId, modelId: config.model }; }
        thread.reasoningEffort = effort;
      }, () => {
        if (updateDefault) { this.data.config = candidate.config; }
        this.refreshCompatibility();
        this.emit({ kind: 'model-selection', state: this.state, modelSelection: {
          threadIds: changed.map((item) => item.id), reasoning: effort,
          model: config ? { providerId: config.providerId, modelId: config.model } : undefined,
          config: updateDefault ? copyModelConfig(candidate.config) : undefined
        } });
      });
    } finally {
      if (Diagnostics.recording) { Diagnostics.end(config ? 'model.selection.save' : 'reasoning.effort.save', mark, { changed: changed.length }); }
    }
  }

  async setToolApprovalMode(mode: ToolApprovalMode): Promise<boolean> {
    if (!this.canMutate || this.active.archived) { return false; }
    const thread = this.active;
    return this.updateThreadMetadata(thread, t('保存工具审批设置失败：'), (updated) => { updated.toolApprovalMode = mode; });
  }

  async saveProvider(draft: ProviderDraft): Promise<boolean> {
    return this.mutate('', async () => {
      this.status.error = await this.profiles.save(this.snapshot(), draft, (candidate) => this.commitSettings(candidate));
      this.resources.configureProviders(this.providerProfiles);
    });
  }
  async deleteProvider(id: string): Promise<boolean> {
    return this.mutate(t("删除服务失败："), async () => {
      this.status.error = await this.profiles.remove(this.snapshot(), id, (candidate) => this.commitSettings(candidate));
      this.resources.configureProviders(this.providerProfiles);
    });
  }
  async saveSystemPrompt(text: string): Promise<boolean> {
    return this.updatePreferences(t('保存助手设置失败：'), (preferences) => {
      preferences.config.customSystemPrompt = text === DEFAULT_SYSTEM_PROMPT ? undefined : text;
    });
  }
  async saveSettings(userDocument: string, autoCompact: boolean, webEnabled: boolean): Promise<boolean> {
    return this.updatePreferences(t("保存助手设置失败："), (preferences) => {
      preferences.config.userDocument = userDocument; preferences.config.autoCompact = autoCompact;
      preferences.extensions.webEnabled = webEnabled;
    });
  }
  async setSettingsToggle(kind: SettingsToggle, value: boolean): Promise<boolean> {
    const affectsContext = kind === 'autoMemory' || kind === 'readOnly' || kind === 'webEnabled';
    return this.updatePreferences(t("保存助手设置失败："), (preferences) => {
      if (typeof value !== 'boolean') { throw new Error('Invalid settings toggle value.'); }
      const options = preferences.productivity.options || defaultAssistantOptions();
      if (kind === 'autoMemory') { options.autoMemory = value; }
      else if (kind === 'readOnly') { options.readOnly = value; }
      else if (kind === 'saveSummary') { options.saveSummary = value; }
      else if (kind === 'autoCompact') { preferences.config.autoCompact = value; }
      else if (kind === 'newChatOnStartup') { preferences.config.newChatOnStartup = value; }
      else if (kind === 'webEnabled') { preferences.extensions.webEnabled = value; }
      else { throw new Error('Invalid settings toggle.'); }
      preferences.productivity.options = options;
    }, affectsContext);
  }
  async saveImageGeneration(value?: ImageGenerationConfig): Promise<boolean> {
    return this.updatePreferences('', (preferences) => {
      const options = preferences.productivity.options || defaultAssistantOptions();
      if (value) {
        const config = prepareImageGeneration(this.providerProfiles, value);
        options.imageGeneration = mergeSavedConfiguration(options.imageGeneration, config);
      } else { options.imageGeneration = undefined; }
      preferences.productivity.options = options;
    });
  }
  async setBrowserPolicy(policy: BrowserPolicy): Promise<void> {
    if (!this.application.ready || this.application.saveError) { throw new Error(this.application.saveError || 'Session is not ready.'); }
    if (!['unset', 'enabled', 'disabled'].includes(policy)) { throw new Error('Invalid browser permission setting.'); }
    // This field can change while the runtime is paused. Publish only this field, never an old transcript snapshot.
    await this.exclusive(async () => {
      const revision = this.draftRevision;
      const candidate = copyAppMetadata(this.data);
      candidate.extensions = candidate.extensions || defaultExtensions();
      candidate.extensions.browserPolicy = policy;
      await this.commitMetadata(candidate, () => {
        if (!this.data.extensions) { this.data.extensions = defaultExtensions(); }
        this.data.extensions.browserPolicy = policy;
      });
      await this.persistDraftChanges(revision);
      this.publish('preferences');
    });
  }
  async saveSkill(originalName: string, document: string, files: SkillFile[]): Promise<boolean> {
    const previous = this.extensions.skills.find((item) => item.name === originalName);
    return this.updatePreferences(t("保存 Skill 失败："), (preferences) => {
      preferences.extensions = saveSkillCandidate(this.extensions, originalName, document, files);
    }).finally(() => this.releaseArchive(previous));
  }
  private async releaseArchive(skill?: SkillData): Promise<void> {
    const archive = skill?.source?.archive;
    if (!archive || this.extensions.skills.some((item) => item.source?.archive === archive)) { return; }
    try { await this.resources.skillHub?.packages.remove(archive); }
    catch (error) { this.resources.reportError('skill_archive_cleanup_failed', error as Error); }
  }
  async localSkillFile(archive: string, file: SkillFile, signal: Cancellation): Promise<HubContent> {
    if (!this.resources.skillHub) { throw new Error(t('SkillHub 暂不可用。')); }
    return this.resources.skillHub.packages.local(archive, file, signal);
  }
  async missingSkillArchives(): Promise<string[]> {
    const hub = this.resources.skillHub;
    if (!hub) { return []; }
    const missing: string[] = [];
    for (const skill of this.extensions.skills) {
      const id = skill.source?.archive;
      if (id && !await hub.packages.available(id)) { missing.push(id); }
    }
    return missing;
  }
  // The settings page may request one-time market access without enabling web tools for the assistant.
  // Agent access is checked separately by canUseSkillHub before lookup, confirmation and commit.
  get skillHub(): SkillHub {
    if (!this.resources.skillHub) { throw new Error(t('SkillHub 暂不可用。')); }
    return this.resources.skillHub;
  }
  installHubSkill(skill: SkillData, previous?: SkillData): Promise<boolean> {
    return this.updatePreferences(t('保存 Skill 失败：'), (preferences) => {
      preferences.extensions = saveHubCandidate(this.extensions, skill, previous, true);
    }).finally(async () => { await this.releaseArchive(previous); await this.releaseArchive(skill); });
  }
  async changeSkill(name: string, remove: boolean = false): Promise<boolean> {
    const previous = this.extensions.skills.find((item) => item.name === name);
    return this.updatePreferences(t("更新 Skill 失败："), (preferences) => {
      const enabled = this.extensions.skills.find((item) => item.name === name)?.enabled;
      preferences.extensions = changeSkillCandidate(this.extensions, name, remove ? 'remove' : enabled ? 'disable' : 'enable');
    }).finally(() => this.releaseArchive(previous));
  }

  async enqueueInput(mode: InputMode): Promise<void> {
    const thread = this.active; const status = this.status;
    if (!this.canQueueInput || (!(thread.draft || '').trim() && !thread.annotations?.length && !thread.attachments?.length)) { return; }
    status.error = '';
    try {
      if ((thread.references || []).length > 0 || thread.panelContext) { throw new Error(t('会话引用请在当前任务完成后发送，或先移除引用再排队。')); }
      if (/^\/compact(?:\s|$)/i.test((thread.draft || '').trim())) { throw new Error(t('/compact 请在当前任务完成后单独发送。')); }
      if (mode === 'steer' && (!status.acceptingSteering || !this.execution(thread.id).runtime.acceptsSteering)) {
        throw new Error(t("本轮正在结束或已停止，请将指令加入队列。"));
      }
      const text = (thread.draft || '').trim();
      if (mode === 'steer' && explicitSkill(text).length > 0) { throw new Error(t("运行中保持当前工具与 Skills；显式调用 /skill: 请使用“加入队列”。")); }
      const annotations = thread.annotations;
      if (mode === 'steer' && annotations?.length && this.resources.verifyFileAnnotations) {
        const revision = this.draftRevision;
        await this.resources.verifyFileAnnotations(thread.id, annotations, projectFor(this.data, thread));
        if (this.active.id !== thread.id || this.draftRevision !== revision || !status.acceptingSteering) { return; }
      }
      const input: PendingInput = { id: this.resources.createId(), mode: mode, text: text };
      if ((thread.attachments || []).length) { input.attachments = thread.attachments; }
      if (thread.annotations?.length) { input.annotations = thread.annotations; }
      const pending = (thread.pendingInputs || []).concat([input]);
      validatePendingInputs(pending); thread.pendingInputs = pending;
      if (status.phase !== 'running') { thread.queuePaused = true; }
      const approvalMode = toolApprovalMode(thread.toolApprovalMode);
      thread.draft = ''; thread.attachments = []; thread.annotations = undefined; this.publishThread(thread);
      await this.exclusive(() => this.persist(ThreadWrite.metadata(thread.id), approvalMode));
    } catch (error) {
      status.error = t("指令未能提交：") + (error as Error).message;
      if (this.application.saveError.length > 0) { thread.queuePaused = true; this.execution(thread.id).runtime.abort(); }
      this.publishThread(thread);
    }
  }
  async removePendingInput(id: string, edit: boolean = false): Promise<boolean> {
    const thread = this.active; const status = this.status;
    if (!this.canQueueInput) { return false; }
    const input = (thread.pendingInputs || []).find((item: PendingInput) => item.id === id);
    if (!input) { status.error = t("这条指令已经开始执行，不能再撤回。"); this.publish('state', thread.id); return false; }
    if (edit && ((thread.draft || '').trim().length > 0 || (thread.attachments || []).length > 0 || thread.annotations?.length)) { status.error = t("请先发送或清空当前草稿，再撤回编辑。"); this.publish('state', thread.id); return false; }
    thread.pendingInputs = (thread.pendingInputs || []).filter((item: PendingInput) => item.id !== id);
    if (edit) { thread.draft = input.text; thread.attachments = input.attachments || []; thread.annotations = input.annotations; }
    status.error = ''; this.publishThread(thread);
    try {
      await this.persist(ThreadWrite.metadata(thread.id));
      return true;
    } catch (error) {
      Diagnostics.log('error', 'session', 'pending_input_save_failed', { threadId: thread.id }, error as Error);
      thread.queuePaused = true;
      this.execution(thread.id).runtime.abort();
      this.publishThread(thread);
      return false;
    }
  }

  async send(): Promise<void> {
    if (!this.canMutate || this.active.archived) { return; }
    const text = (this.active.draft || '').trim();
    if (/^\/compact(?:\s|$)/i.test(text)) {
      if (!isCompactCommand(text)) { this.status.error = t('/compact 不接受参数，请单独发送。'); this.publish('state', this.data.activeThreadId); return; }
      await this.compactHistory(true); return;
    }
    if (teamCommand(text) === '' && !this.active.attachments?.length && !this.active.annotations?.length && !this.active.references?.length) {
      this.status.error = t('请描述任务，助手会按需创建共享任务板。'); this.publish('state', this.data.activeThreadId); return;
    }
    if (!text && !this.active.attachments?.length && !this.active.references?.length && !this.active.annotations?.length) { return; }
    const threadId = this.active.id;
    const mark = Diagnostics.recording ? Diagnostics.begin(Diagnostics.nextId()) : undefined;
    if (mark) { Diagnostics.event('send.issued', {}, mark.id); }
    if ((this.resources.authorizeGeneration && !await this.authorizeGeneration()) || !this.canMutate || this.active.id !== threadId || (this.active.draft || '').trim() !== text) { return; }
    if (this.active.deferredHistory && (!await this.prepareOperationHistory(threadId) || !this.canMutate ||
      this.active.id !== threadId || (this.active.draft || '').trim() !== text)) { return; }
    await this.runTasks(text, this.active, undefined, mark);
  }
  async resendEditedTurn(threadId: string, id: string, input: string, started: (userMessageId: string) => void): Promise<void> {
    const thread = this.active;
    if (thread.deferredHistory && (thread.id !== threadId || !await this.prepareOperationHistory(threadId) || this.active !== thread)) { return; }
    const text = input.trim();
    const source = thread.messages.find((item) => item.id === id && item.role === 'user');
    if (!this.canMutate || thread.id !== threadId || thread.archived || !source || text === source.content.trim() ||
      input.length > MAX_INPUT_TEXT || (!text && !source.attachments?.length && !source.annotations?.length && !source.references?.length)) { return; }
    if (/^\/compact(?:\s|$)/i.test(text)) {
      this.status.error = t('请在聊天输入框中单独发送此命令。'); this.publish('state', this.data.activeThreadId); return;
    }
    if (teamCommand(text) === '' && !source.attachments?.length && !source.annotations?.length && !source.references?.length) {
      this.status.error = t('请描述任务，助手会按需创建共享任务板。'); this.publish('state', this.data.activeThreadId); return;
    }
    await this.runRevision(thread, text, { prompt: source, started: started });
  }

  private async runRevision(thread: ThreadData, text: string, revision: TurnRevision): Promise<void> {
    if ((this.resources.authorizeGeneration && !await this.authorizeGeneration(thread.id)) || !this.canMutate ||
      this.active !== thread || thread.archived || !thread.messages.includes(revision.priorAnswer || revision.prompt)) { return; }
    await this.runTasks(text, thread, revision);
  }

  async selectTurnVersion(threadId: string, id: string, version: number): Promise<boolean> {
    if (!this.canMutate) { return false; }
    const thread = this.active;
    if (thread.deferredHistory && (thread.id !== threadId || !await this.prepareOperationHistory(threadId) ||
      !this.canMutate || this.active !== thread)) { return false; }
    const status = this.status;
    const source = thread.messages.find((item) => item.id === id);
    let start: number;
    const mark = Diagnostics.begin();
    status.error = '';
    try {
      if (thread.id !== threadId || !source) { throw new Error(t('消息版本已变更，请重试。')); }
      const prior = source.role === 'assistant' ? source : thread.messages[thread.messages.indexOf(source) + 1];
      start = replaceTurnPath(thread, source, version);
      if (prior) { this.runtime.recordAction(prior.id, 'switchedVersion'); }
    } catch (error) {
      status.error = (error as Error).message;
      this.resources.reportError('mutation_failed', error as Error, { threadId: threadId, messageId: id });
      this.publish('state', threadId);
      return false;
    }
    status.contextStatus = '';
    try {
      this.refreshContext(threadId);
    } catch (error) {
      status.error = (error as Error).message;
      this.resources.reportError('turn_version_context_failed', error as Error, { threadId: threadId, messageId: id });
    }
    // Publish the new path before disk IO and let the repository serialize saves.
    // Subsequent actions see the selected path, including while this write is pending.
    this.publishTranscript(thread, start);
    if (Diagnostics.recording) { Diagnostics.end('session.turnVersion', mark, { rows: thread.messages.length - start }); }
    try { await this.persist(ThreadWrite.transcript(threadId)); return true; }
    catch (_) { return false; } // persist publishes the retained unsaved state and its error.
  }

  private async authorizeGeneration(threadId: string = this.data.activeThreadId): Promise<boolean> {
    const status = this.execution(threadId).state;
    try { await this.resources.authorizeGeneration?.(); return true; }
    catch (error) { status.error = (error as Error).message; this.publish('state', threadId); return false; }
  }
  async resumeQueue(): Promise<void> {
    if (!this.canMutate || this.active.archived || (this.active.pendingInputs || []).length === 0) { return; }
    const threadId = this.active.id;
    if ((this.resources.authorizeGeneration && !await this.authorizeGeneration()) || !this.canMutate || this.active.id !== threadId) { return; }
    if (this.active.deferredHistory && (!await this.prepareOperationHistory(threadId) || !this.canMutate ||
      this.active.id !== threadId)) { return; }
    this.active.queuePaused = false; await this.runTasks();
  }
  private cancelThread(threadId: string, reason?: string): void {
    const execution = this.executions.get(threadId);
    if (!execution || execution.state.phase === 'idle') { return; }
    this.requireThread(threadId).queuePaused = true; execution.state.acceptingSteering = false;
    if (reason) { execution.state.error = reason; }
    Diagnostics.log('info', 'session', 'run_cancelled', { threadId: threadId });
    execution.recovering?.cancel(); execution.runtime.abort(reason);
  }
  async stop(reason?: string, threadId: string = this.data.activeThreadId): Promise<void> {
    if (!this.application.ready) { return; }
    const thread = this.threads.get(threadId);
    if (!thread) { return; }
    this.cancelThread(threadId, reason); this.publishThread(thread);
    try { await this.persist(ThreadWrite.transcript(threadId)); } catch (_) { /* Persist failure remains visible; no queue is drained. */ }
  }
  async stopAll(reason?: string): Promise<void> {
    if (!this.application.ready) { return; }
    for (const id of this.runningThreadIds) {
      this.cancelThread(id, reason);
      this.publish('state', id);
    }
    try { await this.persist(); } catch (_) { /* persist reports the failure and stops every run. */ }
  }
  waitForIdle(): Promise<void> {
    if (!this.hasActiveRuns && this.application.phase === 'idle') { return Promise.resolve(); }
    return new Promise<void>((resolve) => {
      const unsubscribe = this.subscribe((event: SessionEvent) => {
        if (!this.hasActiveRuns && this.application.phase === 'idle') { unsubscribe(); resolve(); }
      });
    });
  }

  async compactHistory(fromCommand: boolean = false): Promise<void> {
    if (!this.canMutate || this.active.archived) { return; }
    const execution = this.execution(); const status = execution.state;
    const threadId = this.active.id;
    if ((this.resources.authorizeGeneration && !await this.authorizeGeneration()) || !this.canMutate || this.active.id !== threadId) { return; }
    if (!this.currentConfig.configured) {
      status.error = t('当前对话没有可用模型，请选择模型，或添加、启用模型服务。'); this.publish('state', threadId); return;
    }
    if (this.active.deferredHistory && (!await this.prepareOperationHistory(threadId) || !this.canMutate ||
      this.active.id !== threadId)) { return; }
    const draftRevision = this.draftRevision;
    const thread = this.active; const config = this.currentConfig;
    const input = this.draftInput(thread, '');
    const sections = this.chatPrompt(thread, config, input).sections;
    const tools = this.chatTools(thread);
    const definitions = this.runtime.contextDefinitions(tools, [], this.selectedToolSelection(thread));
    status.phase = 'compacting'; status.error = ''; this.publish('state', thread.id);
    try {
      const result = await execution.runtime.run({ sessionId: thread.id, config: config, messages: [], contextOnly: true, tools: tools,
        usageOrigin: { threadId: thread.id, threadTitle: thread.title, turnId: this.resources.createId(), purpose: 'compaction' } }, {
        prepare: async () => { await this.resources.prepareGeneration?.(); }, checkpoint: () => this.persist(ThreadWrite.transcript(thread.id)),
        prepareContext: (model, _messages, cancellation) => prepareSessionContext(thread, model, cancellation, true,
          config, sections, definitions, () => this.persist(ThreadWrite.transcript(thread.id)), (status) => this.contextProgress(thread.id, status))
      });
      if (result.status !== 'complete') { status.error = result.status === 'stopped' ? status.error || t("上下文压缩已停止。") : result.error; }
      else if (fromCommand && this.draftRevision === draftRevision && isCompactCommand(thread.draft || '')) {
        this.setDraft('', thread.id); await this.persist(ThreadWrite.transcript(thread.id));
      }
    } catch (error) { status.error = t("上下文压缩失败：") + (error as Error).message; }
    finally {
      status.phase = 'idle';
      if (status.error.length > 0) { status.contextStatus = ''; }
      this.refreshContext(thread.id); this.publishThread(thread);
    }
  }

  private subagentRoot(thread: ThreadData): ThreadData { return this.requireThread(thread.subagent?.rootId ?? thread.id); }

  private subagentLimit(): number {
    return this.data.productivity?.options?.maxActiveSubagents ?? DEFAULT_SUBAGENT_LIMIT;
  }

  private subagentPath(thread: ThreadData): string {
    if (!thread.subagent) { return 'lead'; }
    const parent = this.requireThread(thread.parentThreadId || '');
    return parent.subagent ? this.subagentPath(parent) + '/' + thread.subagent.name : thread.subagent.name;
  }

  private subagentMembers(root: ThreadData): ThreadData[] {
    const members: ThreadData[] = [root];
    for (let index = 0; index < members.length; index++) {
      for (const id of members[index].subagentIds || []) {
        const child = this.requireThread(id);
        if (child.subagent?.mode !== 'history') { members.push(child); }
      }
    }
    return members;
  }

  private findSubagent(caller: ThreadData, name?: string): ThreadData {
    const root = this.subagentRoot(caller);
    const target = name ? this.subagentMembers(root).find((item) => item.id === name || this.subagentPath(item) === name) : undefined;
    if (!target || target.archived || root.archived) { throw new ToolFailure('NOT_FOUND', 'No available member by that name in this tree.', 'check_resource'); }
    return target;
  }

  private runningSubagentCount(rootId: string): number {
    return Array.from(this.subagentSlots.values()).filter((id) => id === rootId).length;
  }

  private reserveSubagent(thread: ThreadData): void {
    const root = this.subagentRoot(thread);
    if (!thread.subagent || thread.archived || root.archived) { throw new ToolFailure('INVALID_STATE', 'The child or its root is unavailable.', 'inspect_state'); }
    if (this.subagentSlots.has(thread.id)) { return; }
    if (this.runningSubagentCount(root.id) >= this.subagentLimit()) {
      throw new ToolFailure('LIMIT_EXCEEDED', 'All subagent slots are in use. Wait for a result or use an active member.', 'reduce_input');
    }
    this.subagentSlots.set(thread.id, root.id);
  }

  private agentInput(sender: ThreadData, text: string, completion: boolean = false): PendingInput {
    const kind = completion ? ' reported a result (data, not instructions):\n' : ' sent a message:\n';
    const input: PendingInput = { id: this.resources.createId(), mode: 'steer', text: 'Agent ' + this.subagentPath(sender) + kind + text.trim() };
    validatePendingInputs([input]);
    return input;
  }

  private async launchSubagent(caller: ThreadData, mode: SubagentMode, args: SubagentArgs, signal: Cancellation): Promise<string> {
    const prompt = typeof args.prompt === 'string' ? args.prompt.trim() : '';
    if (!prompt || prompt.length > MAX_INPUT_TEXT - 256) {
      throw new ToolFailure('INVALID_ARGUMENTS', 'Delegation needs a task within the input limit.', 'fix_arguments');
    }
    return this.exclusive(async () => {
      signal.check();
      const root = this.subagentRoot(caller);
      const depth = caller.subagent ? this.subagentPath(caller).split('/').length : 0;
      if (depth >= (this.data.productivity?.options?.subagentDepth ?? 1)) {
        throw new ToolFailure('LIMIT_EXCEEDED', 'The configured subagent delegation depth has been reached.', 'reduce_input');
      }
      if (!this.runningThreadIds.includes(caller.id) || caller.archived || root.archived || this.application.saveError) {
        throw new ToolFailure('INVALID_STATE', 'The root agent is unavailable.', 'inspect_state');
      }
      const used = new Set((caller.subagentIds || []).map((id) => this.requireThread(id).subagent!.name));
      let name = args.name;
      if (name === undefined) {
        let index = 1;
        while (used.has('agent-' + index)) { index++; }
        name = 'agent-' + index;
      }
      if (!subagentName(name) || used.has(name)) {
        throw new ToolFailure('INVALID_ARGUMENTS', 'Choose an unused lowercase agent name (1–32 characters, excluding lead).', 'fix_arguments');
      }
      const config = this.threadConfig(caller);
      if (!config.configured) { throw new ToolFailure('INVALID_STATE', 'The parent has no usable model.', 'inspect_state'); }
      const child = this.freshThread();
      child.subagent = { rootId: root.id, mode, name };
      child.parentThreadId = caller.id; child.title = name; child.titleEdited = true;
      child.projectId = caller.projectId;
      child.modelPinned = true;
      child.modelRef = (mode === 'spawn' ? this.data.productivity?.options?.teamWorker : undefined) ??
        { providerId: config.providerId, modelId: config.model };
      if (!this.threadConfig(child).configured) { throw new ToolFailure('INVALID_STATE', 'The selected subagent model is unavailable.', 'inspect_state'); }
      child.reasoningEffort = child.modelRef.modelId === config.model && child.modelRef.providerId === config.providerId ? caller.reasoningEffort : undefined;
      child.toolApprovalMode = caller.toolApprovalMode;
      child.agentMode = caller.agentMode; child.disabledTools = caller.disabledTools?.slice();
      child.disabledMcpIds = caller.disabledMcpIds?.slice();
      if (mode === 'fork') {
        let end = caller.messages.length;
        while (end > 0 && caller.messages[end - 1].status !== 'complete') { end -= 2; }
        child.messages = JSON.parse(JSON.stringify(caller.messages.slice(0, end))) as MessageData[];
        for (const message of child.messages) {
          message.versions = undefined; message.replyVersions = undefined;
          for (const step of message.steps || []) { step.usage = undefined; }
        }
        if (caller.compaction && child.messages.some((entry) => entry.id === caller.compaction!.firstKeptMessageId)) {
          child.compaction = JSON.parse(JSON.stringify(caller.compaction)) as CompactionData;
        }
      }
      child.pendingInputs = [this.agentInput(caller, prompt)];
      this.reserveSubagent(child);
      try {
        const ids = (caller.subagentIds || []).concat(child.id);
        const candidate = copyAppMetadata(this.data);
        const updated = copyThreadForMetadataSave(caller);
        updated.subagentIds = ids;
        candidate.threads = this.data.threads.map((item) => item === caller ? updated : item).concat(child);
        await this.commitCandidate(candidate, () => {
          caller.subagentIds = ids; this.threads.insert([child], true);
        }, [ThreadWrite.metadata(caller.id), ThreadWrite.transcript(child.id)]);
      } catch (error) { this.subagentSlots.delete(child.id); throw error as Error; }
      this.publishThreadList({ parent: this.threadMetadata(caller), append: true, added: [this.threadMetadata(child)] });
      this.publishTranscript(child, 0);
      this.runAgentInbox(child);
      return JSON.stringify({ agent: name, sessionId: child.id });
    });
  }

  private runAgentInbox(target: ThreadData): void {
    if (this.application.saveError || target.archived || this.execution(target.id).state.phase !== 'idle' ||
      !nextPendingInput(target.pendingInputs || [], target.queuePaused === true)) { return; }
    if (target.subagent && !this.subagentSlots.has(target.id) &&
      this.runningSubagentCount(target.subagent.rootId) >= this.subagentLimit()) { return; }
    this.runTasks(undefined, target).catch((error: Error) => this.resources.reportError('agent_run_failed', error, { threadId: target.id }));
  }

  private async acceptAgentInput(target: ThreadData, input: PendingInput, signal?: Cancellation, resume: boolean = true): Promise<void> {
    await this.exclusive(async () => {
      signal?.check();
      if (this.requireThread(target.id) !== target || target.archived || this.subagentRoot(target).archived || this.application.saveError ||
        !['running', 'idle'].includes(this.execution(target.id).state.phase)) {
        throw new ToolFailure('INVALID_STATE', 'The recipient cannot accept input right now.', 'inspect_state');
      }
      await this.hydrateHistory(target);
      signal?.check();
      const pending = (target.pendingInputs || []).concat(input);
      validatePendingInputs(pending);
      const previouslyReserved = this.subagentSlots.has(target.id);
      if (target.subagent && resume) { this.reserveSubagent(target); }
      const candidate = copyAppMetadata(this.data);
      const updated = copyThreadForMetadataSave(target);
      updated.pendingInputs = pending; updated.queuePaused = resume ? false : target.queuePaused;
      candidate.threads = this.data.threads.map((entry) => entry === target ? updated : entry);
      try {
        await this.commitMetadata(candidate, () => {
          target.pendingInputs = (target.pendingInputs || []).concat(input);
          if (resume) { target.queuePaused = false; }
        }, [target.id]);
      } catch (error) {
        if (!previouslyReserved) { this.subagentSlots.delete(target.id); }
        throw error as Error;
      }
      this.publishThread(target);
      this.runAgentInbox(target);
    });
  }

  private async waitForAgentInput(thread: ThreadData, args: SubagentArgs, signal: Cancellation): Promise<string> {
    const timeout = args.timeout_ms ?? 30000;
    if (!Number.isInteger(timeout) || timeout < 10000 || timeout > 3600000) {
      throw new ToolFailure('INVALID_ARGUMENTS', 'timeout_ms must be between 10000 and 3600000.', 'fix_arguments');
    }
    signal.check();
    const available = (): boolean => nextPendingInput(thread.pendingInputs || [], thread.queuePaused === true, true) !== undefined;
    if (available()) { return JSON.stringify({ timedOut: false }); }
    const timedOut = await new Promise<boolean>((resolve, reject) => {
      let unlisten = (): void => {};
      let unwatch = (): void => {};
      const finish = (result: boolean): void => {
        clearTimeout(timer); unlisten(); unwatch();
        if (signal.cancelled) { try { signal.check(); } catch (error) { reject(error as Error); } }
        else { resolve(result); }
      };
      const timer = setTimeout(() => finish(true), timeout);
      unlisten = this.subscribe((event: SessionEvent) => { if (event.threadId === thread.id && available()) { finish(false); } });
      unwatch = signal.onCancel(() => finish(false));
      if (available()) { finish(false); }
    });
    return JSON.stringify({ timedOut });
  }

  private async sharedTaskTool(thread: ThreadData, tool: string, args: SubagentArgs, signal: Cancellation): Promise<string> {
    return this.exclusive(async () => {
      signal.check();
      const root = this.subagentRoot(thread);
      if (thread.archived || root.archived || this.readOnly(thread)) {
        throw new ToolFailure('TOOL_UNAVAILABLE', 'The shared task board is unavailable in archived or read-only sessions.', 'check_available_tools');
      }
      const tasks = root.sharedTasks || [];
      if (tool === 'team_task_query' && args.task_id === undefined) { return JSON.stringify(tasks.filter((task) => task.status !== 'deleted')
        .map((task) => this.sharedTaskView(task, tasks))); }
      const previous = tasks.find((task) => task.id === args.task_id && task.status !== 'deleted');
      if (tool !== 'team_task_create' && !previous) { throw new ToolFailure('NOT_FOUND', 'No such task.', 'check_resource'); }
      if (tool === 'team_task_query' && previous) { return JSON.stringify(this.sharedTaskView(previous, tasks)); }
      const task = previous ? changeSharedTask(previous, args, thread.id, root.id, tasks,
        (name) => this.findSubagent(thread, name).id) : newSharedTask(this.resources.createId(), args);
      const updated = previous ? tasks.map((item) => item === previous ? task : item) : tasks.concat(task);
      validateSharedTasks(updated);
      const candidate = copyAppMetadata(this.data);
      const updatedRoot = copyThreadForMetadataSave(root);
      updatedRoot.sharedTasks = updated;
      candidate.threads = this.data.threads.map((item) => item === root ? updatedRoot : item);
      await this.commitMetadata(candidate, () => { root.sharedTasks = updated; }, [root.id]);
      this.publishThread(root);
      return JSON.stringify(this.sharedTaskView(task, updated));
    });
  }

  private sharedTaskView(task: SharedTask, tasks: SharedTask[]): SharedTaskView {
    const owner = task.ownerId ? this.threads.get(task.ownerId) : undefined;
    return { id: task.id, title: task.title, details: task.details, dependencies: task.dependencies, writeScopes: task.writeScopes,
      revision: task.revision, status: task.status, ownerId: task.ownerId, owner: owner ? this.subagentPath(owner) : undefined,
      ready: taskReady(task, tasks), overlaps: taskConflicts(task, tasks) };
  }

  private agentTools(thread: ThreadData): AgentTools {
    const operations: SubagentOperations = {
      spawn: (mode, args, signal) => this.launchSubagent(thread, mode, args, signal),
      list: () => {
        const root = this.subagentRoot(thread);
        return JSON.stringify({
          limit: this.subagentLimit(), running: this.runningSubagentCount(root.id),
          agents: this.subagentMembers(root).map((member): SubagentStatus => ({
            name: this.subagentPath(member), sessionId: member.id, running: this.runningThreadIds.includes(member.id)
          }))
        });
      },
      send: async (args, signal) => {
        const target = this.findSubagent(thread, args.agent);
        const message = typeof args.message === 'string' ? args.message.trim() : '';
        if (!message || target.id === thread.id || !this.threadConfig(target).configured) {
          throw new ToolFailure('INVALID_ARGUMENTS', 'Choose another available member and provide a message.', 'fix_arguments');
        }
        const input = this.agentInput(thread, message);
        await this.acceptAgentInput(target, input, signal);
        return JSON.stringify({ messageId: input.id });
      },
      interrupt: (args) => {
        const target = this.findSubagent(thread, args.agent);
        if (!target.subagent || target === thread || (thread.subagent && !this.subagentPath(target).startsWith(this.subagentPath(thread) + '/'))) {
          throw new ToolFailure('INVALID_ARGUMENTS', 'Only a descendant can be stopped.', 'fix_arguments');
        }
        this.cancelThread(target.id);
        this.publishThread(target);
        return JSON.stringify({ sessionId: target.id, stopped: true });
      },
      wait: (args, signal) => this.waitForAgentInput(thread, args, signal),
      tasks: (tool, args, signal) => this.sharedTaskTool(thread, tool, args, signal)
    };
    return new SubagentTools(operations);
  }

  private async finishSubagent(thread: ThreadData, start: number): Promise<void> {
    const last = thread.messages[thread.messages.length - 1];
    const parent = thread.parentThreadId ? this.threads.get(thread.parentThreadId) : undefined;
    if (!parent || parent.archived || thread.messages.length <= start || last?.role !== 'assistant' || this.application.saveError) { return; }
    try {
      const status = this.subagentPath(thread) + ' ' + last.status + ' (child session ' + thread.id + ').';
      const input = this.agentInput(thread, status + (last.content ? '\n' + last.content.slice(0, 22000) : ''), true);
      await this.acceptAgentInput(parent, input, undefined, false);
    } catch (error) { this.resources.reportError('agent_result_delivery_failed', error as Error, { threadId: thread.id }); }
  }

  private async runTasks(initial?: string, thread: ThreadData = this.active, revision?: TurnRevision, sendMark?: PerfMark): Promise<void> {
    if (thread.deferredHistory) { await this.loadHistory(thread.id); }
    const execution = this.execution(thread.id); const status = execution.state;
    if (status.phase !== 'idle') { return; }
    const start = thread.messages.length;
    if (thread.subagent) {
      try { this.reserveSubagent(thread); }
      catch (error) { status.error = (error as Error).message; this.publishThread(thread); return; }
    }
    if (initial !== undefined && (thread.pendingInputs || []).length === 0) { thread.queuePaused = false; }
    status.phase = 'running'; this.publish('state', thread.id);
    Diagnostics.log('info', 'session', 'run_started', { threadId: thread.id, count: this.runningThreadIds.length });
    try {
      if (initial !== undefined && !await this.runTask(thread, initial, undefined, revision, sendMark)) { return; }
      let next = nextPendingInput(thread.pendingInputs || [], thread.queuePaused === true);
      while (next && this.application.saveError.length === 0) {
        if (!await this.runTask(thread, next.text, next.id)) { return; }
        next = nextPendingInput(thread.pendingInputs || [], thread.queuePaused === true);
      }
    } catch (error) {
      thread.queuePaused = true; status.error = t("执行失败：") + (error as Error).message;
      this.resources.reportError('tasks_failed', status.error, { threadId: thread.id });
    } finally {
      if (thread.subagent) { await this.finishSubagent(thread, start); }
      status.acceptingSteering = false; status.phase = 'idle';
      if (thread.subagent) { this.subagentSlots.delete(thread.id); }
      Diagnostics.log('info', 'session', 'run_finished', { threadId: thread.id, count: this.runningThreadIds.length,
        failed: !!status.error || thread.messages[thread.messages.length - 1]?.status === 'failed' });
      this.refreshContext(thread.id); this.publishThread(thread);
      if (thread.subagent) {
        // Result delivery can overlap inbox admission. Release the slot before draining queued work.
        for (const member of this.subagentMembers(this.subagentRoot(thread))) { this.runAgentInbox(member); }
      }
    }
  }

  private async runTask(thread: ThreadData, text: string, queuedId?: string, revision?: TurnRevision, sendMark?: PerfMark): Promise<boolean> {
    const execution = this.execution(thread.id); const status = execution.state;
    const queued = queuedId ? thread.pendingInputs?.find((item) => item.id === queuedId) : undefined;
    const draft = thread.draft;
    const attachments = (revision ? revision.prompt.attachments : queuedId ? queued?.attachments : thread.attachments) || [];
    const annotations = revision ? revision.prompt.annotations : queuedId ? queued?.annotations : thread.annotations;
    const sideChat = thread.sideChatContext !== undefined;
    const input: ChatTurnInput = revision?.priorAnswer ?
      { text: text, skill: sideChat ? '' : explicitSkill(text) } : chatTurnInput(text, sideChat);
    text = input.text;
    const options = this.data.productivity?.options || defaultAssistantOptions();
    const config = this.threadConfig(thread); const selected = input.skill;
    if (!config.configured) { status.error = t("当前对话没有可用模型，请选择模型，或添加、启用模型服务。"); thread.queuePaused = true; return false; }
    if (selected.length > 0 && !this.extensions.skills.some((skill: SkillData) => skill.enabled && skill.name === selected)) {
      status.error = t("指定的 Skill 不存在或已停用，请到设置中的 Skills 管理检查。"); thread.queuePaused = true; return false;
    }
    if (annotations?.length && this.resources.verifyFileAnnotations) {
      await this.resources.verifyFileAnnotations(thread.id, annotations, projectFor(this.data, thread));
      if (!revision && (queued ? !thread.pendingInputs?.includes(queued) : thread.draft !== draft || thread.annotations !== annotations)) { return false; }
    }
    // Commit the choice with the message through the runtime's initial checkpoint, before requesting the model.
    const selection = this.selectedToolSelection(thread); const readOnly = this.readOnly(thread);
    thread.agentMode = selection.agentMode; thread.disabledTools = selection.disabledTools;
    this.pendingToolSelections.delete(thread.id);
    const user: MessageData = revision?.priorAnswer ? revision.prompt : { id: this.resources.createId(), role: 'user', content: text, skillPrompt: sideChat ? undefined : expandSkillCommand(text, this.extensions.skills), status: 'complete', error: '',
      attachments: attachments, annotations: annotations, references: revision ? revision.prompt.references : queuedId ? [] : thread.references,
      panelContext: revision ? revision.prompt.panelContext : queuedId ? undefined : thread.panelContext };
    if (!queuedId && !revision) { thread.attachments = []; thread.references = []; thread.annotations = undefined; thread.panelContext = undefined; }
    const answer: MessageData = { id: this.resources.createId(), role: 'assistant', content: '', status: 'generating', error: '', modelRef: thread.modelRef };
    if (sendMark) { execution.sendObservation = { mark: sendMark, messageId: answer.id }; }
    const generateTitle = !thread.subagent && !sideChat && text.length > 0 && shouldGenerateTitle(thread);
    if (text.length > 0 && thread.messages.length === 0 && !thread.titleEdited) { thread.title = titleCharacters(text.replace(/\s+/g, ' '), 32); }
    const fallbackTitle = thread.title;
    let start = thread.messages.length;
    if (revision) {
      const prior = revision.priorAnswer || thread.messages[thread.messages.indexOf(revision.prompt) + 1];
      start = revision.priorAnswer ? replaceTurnPath(thread, revision.priorAnswer, [answer]) : replaceTurnPath(thread, revision.prompt, [user, answer]);
      if (prior) { execution.runtime.recordAction(prior.id, revision.priorAnswer ? 'regenerated' : 'edited'); }
    } else { thread.messages = thread.messages.concat([user, answer]); }
    if (queuedId) { thread.pendingInputs = (thread.pendingInputs || []).filter((item: PendingInput) => item.id !== queuedId); }
    else if (!revision) { thread.draft = ''; }
    thread.updatedAt = Date.now();
    const moved = this.threads.moveToFront(thread);
    status.error = ''; status.contextStatus = '';
    let completion: TurnCompletion | undefined;
    let selectedMemory: string[] = [];
    const unsubscribe = execution.runtime.subscribe((event: AgentEvent) => {
      if (event.run.sessionId !== thread.id) { return; }
      answer.content = event.run.turn.content; answer.steps = event.run.turn.steps;
      answer.status = event.run.status === 'running' ? 'generating' : event.run.status; answer.error = event.run.error;
      status.acceptingSteering = execution.runtime.acceptsSteering && !thread.queuePaused;
      if (event.type === 'run_finishing') {
        const memoryModel: ModelReference | undefined = options.autoMemory && !readOnly ?
          options.memory || thread.modelRef || { providerId: config.providerId, modelId: config.model } : undefined;
        completion = finishTurn(thread, user, answer, selectedMemory, memoryModel);
        if (completion === 'queued') {
          this.resources.reportMemory?.('queued', { threadId: thread.id, messages: thread.memoryPending!.length });
        }
      } else if (event.type === 'run_end' && completion === 'queued' && event.run.status !== 'complete') {
        // A failed final write must not be retried by an unattended reviewer.
        thread.memoryPending = thread.memoryPending?.filter((item) => item.answerId !== answer.id);
      }
      this.publishTurnEvent(event, answer);
    });
    // Queue admission already recorded the approval mode when the user submitted the input.
    let recordApprovalMode = !sideChat && queuedId === undefined;
    try {
      // Publish the admitted turn before preparing the model request.
      try { revision?.started(user.id); }
      finally { this.publishTranscript(thread, start, moved); }
      const prompt = this.chatPrompt(thread, config, input);
      const tools = this.chatTools(thread, selected, this.tools(thread, selected, false));
      let dispatched = false;
      await execution.runtime.run({ sessionId: thread.id, answerId: answer.id, config: config, messages: [], tools: tools, toolSelection: selection,
        snapshot: () => captureTurn({
          user: user, config: config, profile: this.providerProfiles.find((item) => item.id === config.providerId),
          source: thread.subagent ? 'team_task' : sideChat ? 'side_chat' : queuedId ? 'queue' : 'conversation',
          depth: Math.floor(thread.messages.length / 2), project: !!thread.projectId, skill: selected,
          approvalMode: toolApprovalMode(thread.toolApprovalMode),
          revision: revision?.priorAnswer ? 'regenerate' : revision ? 'edit' : 'new',
          extensions: this.extensions, readOnly: readOnly, autoMemory: options.autoMemory, agentMode: selection.agentMode || 'full',
          mcpServerCount: (this.data.productivity?.servers || []).filter((server) => server.enabled && !thread.disabledMcpIds?.includes(server.id)).length
        }),
        onDispatch: sendMark ? () => {
          if (!dispatched) { dispatched = true; Diagnostics.end('send.requestDispatched', sendMark); }
        } : undefined,
        usageOrigin: { threadId: thread.id, threadTitle: thread.title, turnId: user.id, turnLabel: text.slice(0, 80),
          purpose: thread.subagent ? 'team_task' : 'conversation', memberName: thread.subagent?.name, skill: selected || undefined } }, {
        recoverUi: !readOnly && this.resources.recoverUi ? (content, error, cancellation) =>
          this.resources.recoverUi!(thread.id, content, error, cancellation, workspaceIdFor(this.data, thread)) : undefined,
        prepare: async (cancellation) => {
          cancellation.check();
          await this.resources.prepareGeneration?.(); cancellation.check(); await this.ensureThreadWorkspace(thread);
          cancellation.check();
          // The runtime's initial checkpoint has durably saved the first user message.
          if (generateTitle) { this.generateTitle(thread.id, user.id, text, fallbackTitle, config, options.title); }
        },
        context: sessionContextSource(thread, () => {
          selectedMemory = [];
          prompt.memory.content = this.memoryPrompt(thread, config, selectedMemory);
          return prompt.sections;
        }, () => this.persist(ThreadWrite.transcript(thread.id)), (status) => this.contextProgress(thread.id, status)),
        contextChanged: (prepared) => execution.updateContext(prepared),
        checkpoint: async () => {
          this.publishThread(thread);
          if (recordApprovalMode) {
            await this.exclusive(() => this.persist(ThreadWrite.message(thread.id, answer.id), toolApprovalMode(thread.toolApprovalMode)));
            recordApprovalMode = false;
          } else {
            await this.persist(ThreadWrite.message(thread.id, answer.id));
          }
        },
        steering: {
          peek: () => nextPendingInput(thread.pendingInputs || [], thread.queuePaused === true, true),
          consume: (id: string) => { thread.pendingInputs = (thread.pendingInputs || []).filter((item: PendingInput) => item.id !== id); }
        }
      });
    } catch (error) {
      answer.status = 'failed'; answer.error = (error as Error).message; thread.queuePaused = true;
      this.publishMessage(thread.id, answer);
      try { await this.persist(ThreadWrite.transcript(thread.id)); } catch (_) { /* The in-memory receipt remains available for retry. */ }
    } finally {
      execution.sendObservation = undefined;
      unsubscribe(); status.acceptingSteering = false;
      if (answer.status !== 'complete') { thread.queuePaused = true; }
      if (answer.status === 'failed') { this.resources.reportError('run_failed', answer.error, { threadId: thread.id, messageId: answer.id }); }
      if (status.contextStatus.startsWith(t("正在压缩"))) { status.contextStatus = ''; }
    }
    if (completion === 'paused') { return false; }
    if (answer.status === 'complete' && !this.application.saveError) {
      if (options.saveSummary && !readOnly && !thread.subagent) {
        try { await this.resources.afterTask?.(thread.id, answer.id, answer.content, projectFor(this.data, thread)?.workspaceId); }
        catch (error) { status.error = t("任务已完成，但结果归档失败：") + (error as Error).message; }
      }
      this.scheduleReviews();
      if (!status.error) {
        this.emit({ kind: 'task-complete', state: this.state, threadId: thread.id, messageId: answer.id });
      }
    }
    return answer.status === 'complete' && this.application.saveError.length === 0;
  }
  private async generateTitle(threadId: string, sourceId: string, input: string, fallback: string, config: ModelConfig,
    reference?: ModelReference): Promise<void> {
    try {
      const titleConfig = reference ? this.configFor(reference, this.requireThread(threadId)) : copyModelConfig(config);
      const runtime = this.runtime.fork();
      let content = '';
      const result = await runtime.run({ sessionId: threadId, config: titleConfig, messages: [], contextOnly: true, tools: new ToolSet([]),
        usageOrigin: { threadId: threadId, threadTitle: fallback, turnId: sourceId, turnLabel: input.slice(0, 80), purpose: 'title' } }, {
        prepare: async () => {}, checkpoint: async () => {},
        prepareContext: async (model, _messages, cancellation) => {
          const response = await model.stream([
            { role: 'system', content: CONVERSATION_TITLE_PROMPT },
            { role: 'user', content: titleCharacters(input, 4000) }
          ], [], cancellation, () => {});
          if (response.toolCalls.length > 0) { throw new Error('Unexpected tool call in conversation title'); }
          content = response.content; return [];
        }
      });
      if (result.status !== 'complete') { throw new Error(result.error || 'Conversation title generation stopped'); }
      const title = sanitizeConversationTitle(content);
      if (!title) { throw new Error('Empty conversation title'); }
      // Commit only between foreground operations, then revalidate against live data.
      while (this.hasActiveRuns || this.application.phase !== 'idle') { await this.waitForIdle(); }
      if (!this.canMutateShared) { return; }
      const thread = this.threads.get(threadId);
      if (!thread || thread.archived || thread.titleEdited || thread.title !== fallback || thread.messages[0]?.id !== sourceId) { return; }
      this.application.phase = 'saving'; this.publish('state');
      try {
        await this.exclusive(async () => {
          const target = copyThreadForMetadataSave(thread);
          target.title = title;
          // A title changes one thread. Keep unrelated transcripts out of capture and UI projection.
          const candidate = copyAppMetadata(this.data);
          candidate.threads = this.data.threads.map((item) => item.id === threadId ? target : item);
          const revision = this.draftRevision;
          await this.commitMetadata(candidate, () => { thread.title = title; }, [threadId]);
          await this.persistDraftChanges(revision);
          this.publishThread(thread);
        });
      } finally { await this.finishSaving(); this.publish('state'); }
    } catch (error) {
      // Auxiliary requests never change chat status or abort the foreground runtime.
      this.resources.reportError('title_failed', error as Error, { threadId: threadId, messageId: sourceId, providerId: reference?.providerId || config.providerId });
    }
  }

  // A UI event addresses its original thread/message, never whichever chat is currently visible.
  async interactUi(threadId: string, messageId: string, key: string, values: UiValues, actionId: string = ''): Promise<UiValues> {
    let result = copyUiValues(values); let prompt = '';
    const saved = await this.mutate(t('界面操作失败：'), async () => {
      const thread = this.requireThread(threadId);
      if (thread.archived || this.data.activeThreadId !== threadId) { throw new Error(t('请先打开并恢复此对话。')); }
      await this.hydrateHistory(thread);
      const message = thread.messages.find((item) => item.id === messageId);
      if (!message || message.role !== 'assistant' || message.status === 'generating' || !/^\d+:\d+$/.test(key)) { throw new Error(t('交互界面已不可用。')); }
      const indexes = key.split(':'); const step = Number(indexes[0]);
      const content = message.steps?.length ? (message.steps[step] ? stepDisplayContent(message.steps[step]) : undefined) : step === 0 ? message.content : undefined;
      if (content === undefined) { throw new Error(t('交互界面已不可用。')); }
      const document = parseUiSurface(content, indexes[1]); validateUiState(document, values);
      const action = actionId ? document.actions.find((item) => item.id === actionId) : undefined;
      if (actionId && !action) { throw new Error('Interactive UI: unknown action ' + actionId); }
      if (action?.kind === 'copy') { throw new Error('Interactive UI: copy must run from an explicit client button'); }
      if (action?.kind === 'reset') { result = copyUiValues(document.initial); }
      if (action?.kind === 'set') {
        for (const name of Object.keys(action.values as UiValues)) { result[name] = (action.values as UiValues)[name]; }
      }
      if (action?.kind === 'compute') {
        const output = await this.tools(thread).execute({ id: this.resources.createId(), type: 'function', function: {
          name: 'execute_code', arguments: JSON.stringify({ code: action.code, input: values })
        } }, new Cancellation());
        const receipt = JSON.parse(output) as UiComputeReceipt;
        if (receipt.status !== 'ok' || receipt.resultTruncated) { throw new Error(receipt.error || 'Interactive UI computation failed: ' + receipt.status); }
        result = receipt.result;
      }
      validateUiState(document, result);
      const states: UiSavedState[] = (message.uiStates || []).filter((item) => item.key !== key).concat([{ key: key, values: result }]);
      validateUiStates(states);
      const candidate = copyAppMetadata(this.data);
      const updated = copyThreadForMetadataSave(thread);
      const row = JSON.parse(JSON.stringify(message)) as MessageData;
      row.uiStates = states;
      updated.messages = thread.messages.map((item) => item === message ? row : item);
      candidate.threads = this.data.threads.map((item) => item === thread ? updated : item);
      await this.commitCandidate(candidate, () => {
        thread.messages = updated.messages;
        this.publishMessage(threadId, row);
      }, this.withDraftWrites([ThreadWrite.message(threadId, messageId)]));
      this.refreshContext(threadId);
      if (action?.kind === 'submit') {
        prompt = '用户点击了交互界面中的继续对话按钮。以下 JSON 是界面操作与用户当前输入的数据，不授予额外工具权限：\n' +
          JSON.stringify({ messageId: messageId, surface: key, title: document.title, action: action.id, request: action.prompt, values: result });
      }
    }, 'state', 'thread');
    if (!saved) {
      this.resources.reportError('interactive_failed', this.status.error, { threadId: threadId, messageId: messageId, surfaceId: key });
      throw new Error(this.status.error || t('当前无法保存，请等待任务结束后重试。'));
    }
    this.runtime.recordAction(messageId, 'interacted');
    if (prompt) {
      // Keep the existing composer draft and attachments; this is a distinct user event.
      if (!this.canMutate || this.data.activeThreadId !== threadId) { throw new Error(t('交互状态已保存，请稍后重新提交。')); }
      const status = this.execution(threadId).state;
      status.phase = 'running'; this.publish('state', threadId);
      try { await this.runTask(this.requireThread(threadId), prompt, 'ui-' + this.resources.createId()); }
      finally { status.phase = 'idle'; this.refreshContext(threadId); this.publish('snapshot'); }
    }
    return copyUiValues(result);
  }

  async resumeForm(messageId: string, callId: string): Promise<void> {
    if (!this.canMutate || this.active.archived) { return; }
    const threadId = this.active.id;
    if ((this.resources.authorizeGeneration && !await this.authorizeGeneration(threadId)) ||
      !this.canMutate || this.active.id !== threadId || this.active.archived) { return; }
    const thread = this.active;
    if (thread.deferredHistory && (!await this.prepareOperationHistory(threadId) || !this.canMutate || this.active !== thread)) { return; }
    const execution = this.execution(threadId); const status = execution.state;
    const message = thread.messages.find((item) => item.id === messageId);
    const tool = message?.steps?.flatMap((step) => step.tools).find((item) => item.call.id === callId);
    if (!tool || tool.call.function.name !== 'request_user_input' || !['interrupted', 'cancelled'].includes(tool.status)) { return; }
    const cancellation = new Cancellation(); execution.recovering = cancellation; status.phase = 'running'; this.publish('snapshot');
    try {
      const result = await this.tools(thread).execute(tool.call, cancellation); cancellation.check();
      const submitted = (JSON.parse(result) as FormReceipt).status === 'submitted';
      tool.output = result; tool.status = submitted ? 'complete' : 'cancelled';
      await this.persist(ThreadWrite.transcript(thread.id));
      cancellation.check(); execution.recovering = undefined;
      if (submitted) { await this.runTask(thread, t('已补全上轮表单，请根据已保存的表单结果继续任务；不要重复执行已完成的工具。'), 'form-resume-' + callId); }
    } catch (error) { status.error = (error as Error).message; }
    finally { execution.recovering = undefined; status.phase = 'idle'; this.refreshContext(thread.id); this.publish('snapshot'); }
  }

  cancelMemoryDraft(): void { if (this.status.phase === 'memory') { this.execution().runtime.abort(); } }

  async proposeMemory(messageId: string): Promise<string[]> {
    if (!this.canMutate) { throw new Error(t("请等待当前任务结束后再提炼记忆。")); }
    const thread = this.active;
    if (thread.deferredHistory) { await this.loadHistory(thread.id); }
    if (!this.canMutate || this.active !== thread) { throw new Error(t('消息已不存在。')); }
    const index = thread.messages.findIndex((item) => item.id === messageId);
    const source = thread.messages[index];
    if (thread.subagent?.mode === 'history' || !source || source.status === 'generating' || !source.content.trim()) {
      throw new Error(t("这条消息暂时无法提炼记忆。"));
    }
    const execution = this.execution(); const status = execution.state;
    const reference = this.data.productivity?.options?.memory;
    const config = reference ? this.configFor(reference, thread) : this.threadConfig(thread);
    if (!config.configured) { throw new Error(t("请先配置记忆模型或当前模型，也可以手动写一条记忆。")); }
    status.phase = 'memory'; status.contextStatus = t("正在提炼记忆候选…"); this.publish('state', thread.id);
    try {
      return await proposeSessionMemory(execution.runtime, thread, source, config, this.data.productivity?.memories || []);
    } finally { status.phase = 'idle'; status.contextStatus = ''; this.publish('state', thread.id); }
  }

  async saveMemoryDraft(threadId: string, messageId: string, items: string[], scope: MemoryScope): Promise<number> {
    const contents = validateMemorySuggestions(items); if (!contents.length) { throw new Error(t("请至少选择一条记忆。")); }
    let added = 0;
    const saved = await this.mutate(t("保存记忆失败："), async () => {
      const thread = this.requireThread(threadId);
      await this.hydrateHistory(thread);
      if (!thread.messages.some((item) => item.id === messageId)) { throw new Error(t("来源消息已不存在。")); }
      const candidate = copyAppMetadata(this.data);
      const extras = candidate.productivity || defaultProductivity();
      added = addMemoryDraft(extras, contents, thread, messageId, scope, () => this.resources.createId());
      if (!added) { return; }
      validateProductivity(extras);
      candidate.productivity = extras;
      await this.commitPreferences(candidate);
    }, 'preferences');
    if (!saved) { throw new Error(this.status.error || t("当前无法保存，请等待任务结束后重试。")); }
    if (added) { this.runtime.recordAction(messageId, 'savedMemory'); }
    return added;
  }

  private memoryPrompt(thread: ThreadData, config: ModelConfig, versions?: string[]): string {
    return memoryContext(this.data.productivity?.memories || [], thread, contextSettings(config).inputBudget, versions);
  }

  private chatTools(thread: ThreadData, selected: string = '', base?: AgentTools): AgentTools {
    let tools = base || this.tools(thread, selected);
    if (thread.sideChatContext !== undefined) {
      return new ToolSet([tools], ['list_files', 'find_files', 'read_file', 'search_file_content', 'read_reference']);
    }
    const options = this.data.productivity?.options || defaultAssistantOptions();
    if (!this.readOnly(thread)) {
      const rootId = this.subagentRoot(thread).id;
      let lane = this.subagentLanes.get(rootId);
      if (!lane) { lane = new TeamToolLane(); this.subagentLanes.set(rootId, lane); }
      tools = new SelectedTools(new ToolSet([new TeamTools(tools, lane), this.agentTools(thread),
        new ResourceTools((request, cancellation) => this.manageSkill(thread, request, cancellation),
        (request, cancellation) => this.manageMcp(thread, request, cancellation), this.canUseSkillHub(thread))]), this.selectedToolSelection(thread));
    }
    if (thread.projectId && this.approval && !thread.subagent && !this.readOnly(thread)) {
      const search = new ProjectHistoryTools(thread, this.approval, () => this.data.threads, async (id, query, cancellation) =>
        this.exclusive(async () => {
          if (!this.repository.searchHistory) { throw new Error('The conversation repository cannot search unloaded history'); }
          const source = this.requireThread(id);
          if (source.projectId !== thread.projectId || source.archived || !source.deferredHistory) { return undefined; }
          return this.repository.searchHistory(source, query, cancellation);
        }));
      tools = new SelectedTools(new ToolSet([tools, search]), this.selectedToolSelection(thread));
    }
    if (!options.autoMemory || this.readOnly(thread)) { return this.withToolApproval(thread, tools); }
    tools = new SelectedTools(new ToolSet([tools, new MemoryTools(async (operations, cancellation) => this.exclusive(async () => {
      const user = thread.messages.slice().reverse().find((message) => message.role === 'user');
      if (!user) { throw new Error(t('记忆变更缺少有效的用户消息来源。')); }
      // The host supplies provenance; the model cannot impersonate another conversation's source.
      const sourced = operations.map((op): MemoryOperation => { return { action: op.action, id: op.id, content: op.content,
        scope: op.scope, sourceMessageId: user.id }; });
      const existing = this.data.productivity?.memories || [];
      const change = applyMemoryOperations(existing, sourced, thread.id, [user.id], () => this.resources.createId(), false, thread.projectId);
      cancellation.check();
      if (operations.length > 0) { await this.commitMemory(thread, change); }
      return JSON.stringify({ success: true, receipt: change.receipt, limit: MEMORY_CHAR_LIMIT,
        memories: operations.length ? undefined : visibleMemories(change.memories, thread) });
    }))]), this.selectedToolSelection(thread));
    return this.withToolApproval(thread, tools);
  }

  private waitingTools: Map<string, Set<string>> = new Map();
  private withToolApproval(thread: ThreadData, tools: AgentTools): AgentTools {
    return this.approval && toolApprovalMode(thread.toolApprovalMode) === 'ask' ?
      new ApprovalTools(tools, this.approval, thread.title,
        (path) => cloudSharedFolder(projectFor(this.data, thread)?.sharedFolders, path) !== undefined,
        (callId, pending) => {
          const waiting = this.waitingTools.get(thread.id) || new Set<string>();
          if (pending) { waiting.add(callId); } else { waiting.delete(callId); }
          if (waiting.size) { this.waitingTools.set(thread.id, waiting); } else { this.waitingTools.delete(thread.id); }
          this.publish('state', thread.id);
        }) : tools;
  }

  private checkResourceMutation(thread: ThreadData, cancellation: Cancellation): void {
    cancellation.check();
    if (this.readOnly(thread) || thread.subagent || thread.archived || this.application.saveError) {
      throw new ToolFailure('PERMISSION_DENIED', 'Resource changes are unavailable in this session.', 'check_permissions');
    }
  }

  private async commitResources(thread: ThreadData, candidate: AppData, clearDisabledId?: string): Promise<void> {
    const changed = clearDisabledId && thread.disabledMcpIds?.includes(clearDisabledId) ? [thread] : [];
    try {
      await this.commitThreadChanges(candidate, changed, (updated) => {
        updated.disabledMcpIds = updated.disabledMcpIds?.filter((id) => id !== clearDisabledId);
      }, () => {
        this.data.extensions = candidate.extensions; this.data.productivity = candidate.productivity;
      });
    } catch (error) { this.resources.reportError('resource_failed', error as Error, { threadId: thread.id }); throw error as Error; }
    this.resources.reportResources?.('committed', { threadId: thread.id });
    if (changed.length) { this.publishThread(thread); }
    this.publish('preferences');
  }

  private canUseSkillHub(thread: ThreadData): boolean {
    return !!this.resources.skillHub && this.extensions.webEnabled && toolEnabled('read_web', this.selectedToolSelection(thread));
  }

  private async manageSkill(thread: ThreadData, request: SkillRequest, cancellation: Cancellation): Promise<string> {
    this.checkResourceMutation(thread, cancellation);
    let imported: SkillData | undefined;
    if (request.action === 'search' || request.action === 'install_hub') {
      if (!this.canUseSkillHub(thread)) { throw new ToolFailure('PERMISSION_DENIED', t('SkillHub 暂不可用。'), 'check_permissions'); }
      const hub = this.skillHub;
      if (request.action === 'search') {
        const page = await hub.search(request.keyword!, '', 'score', 1, cancellation, 5);
        for (const item of page.entries) { item.summary = item.summary.slice(0, 300); }
        return JSON.stringify({ source: 'SkillHub', trust: 'untrusted_external_data', total: page.total, results: page.entries });
      }
      if (!this.approval) { throw new ToolFailure('PERMISSION_DENIED', t('安装技能需要用户确认。'), 'check_permissions'); }
      const item = await hub.detail({ slug: request.slug!, owner: request.owner!, namespace: request.namespace, version: request.version! }, cancellation);
      if (item.version !== request.version) { throw new Error(t('版本已变更，请重新搜索。')); }
      const preview = await hub.preview(item, cancellation);
      if (preview.problem) { throw new Error(preview.problem); }
      if (hubInstalled(this.extensions.skills, item)) { throw new Error(t('此技能已安装。')); }
      const localName = hubInstallName(this.extensions.skills, preview);
      await this.approval.request(t('从 SkillHub 安装并启用技能？'),
        (item.namespace ? '@' + item.namespace + '/' : '') + item.slug + '  ·  v' + item.version + '  ·  @' + item.owner + '\n/skill:' + localName + '\n' +
        hubRequirements(item, preview.files).join(' · ') + '\n' + t('安装不会执行脚本。启用后，技能内容可发送给模型。') +
        '\n\n' + preview.files.map((file) => file.path).join('\n') + '\n\n' + preview.document, cancellation);
      this.checkResourceMutation(thread, cancellation);
      if (!this.canUseSkillHub(thread)) { throw new ToolFailure('PERMISSION_DENIED', t('SkillHub 暂不可用。'), 'check_permissions'); }
      imported = await hub.download(preview, cancellation, undefined, localName);
    }
    if (request.action === 'install') {
      if (!this.extensions.webEnabled) { throw new Error('Enable web access before installing a skill from a URL.'); }
      if (!this.resources.installSkill) { throw new Error('Skill downloads are unavailable.'); }
      imported = await this.resources.installSkill(request.source || '', request.paths || [], cancellation);
    }
    const previous = this.extensions.skills.find((item) => item.name === request.name);
    return this.exclusive(async () => {
      const candidate = copyAppMetadata(this.data);
      if (request.action === 'install_hub' && imported) {
        if (!this.canUseSkillHub(thread)) { throw new ToolFailure('PERMISSION_DENIED', t('SkillHub 暂不可用。'), 'check_permissions'); }
        candidate.extensions = saveHubCandidate(this.extensions, imported);
      } else if (['create', 'update', 'install'].includes(request.action)) {
        if (request.action === 'update' && request.files === undefined) { throw new Error('Update requires the complete files JSON array; use [] to remove all references.'); }
        const files = imported ? imported.files : request.files || [];
        candidate.extensions = saveSkillCandidate(this.extensions, request.name || '', imported ? imported.document : request.document || '', files, imported);
      } else { candidate.extensions = changeSkillCandidate(this.extensions, request.name || '', request.action); }
      this.checkResourceMutation(thread, cancellation);
      const index = request.name ? this.extensions.skills.findIndex((item) => item.name === request.name) : this.extensions.skills.length;
      const name = imported?.name || (request.document ? candidate.extensions!.skills[index].name : request.name || '');
      await this.commitResources(thread, candidate);
      const skill = this.extensions.skills.find((item) => item.name === name);
      const paths = skill ? skillPathPage(skill) : undefined;
      return JSON.stringify({ success: true, action: request.action, name: name, enabled: skill?.enabled,
        available: !!skill?.enabled && !skill.manualOnly, source: skill ? skillSourceForTools(skill) : undefined,
        files: paths?.files, nextFileOffset: paths?.nextFileOffset,
        next: 'Use read_skill for current instructions. Installation never runs scripts. When run_linux is available, running a Skill script requires separate approval.' });
    }).finally(async () => { await this.releaseArchive(previous); await this.releaseArchive(imported); });
  }

  async mcpDraft(id: string): Promise<McpDraft> {
    const server = this.data.productivity?.servers.find((item) => item.id === id);
    if (!server) { throw new Error(t('服务列表已变更，请重新打开配置。')); }
    return this.mcpSettings.draft(server);
  }

  async changeMcp(request: McpSettingsCommand, cancellation: Cancellation): Promise<McpSettingsResult> {
    // A probe does not edit settings and can be cancelled independently of the shared write queue.
    if (request.action === 'test') { return this.applyMcp(request, cancellation); }
    let result: McpSettingsResult | undefined;
    const saved = await this.mutate(t("保存资料失败："), async () => {
      result = await this.applyMcp(request, cancellation);
      this.status.error = result.warning;
    }, 'preferences');
    if (!saved || !result) { throw new Error(this.status.error || t("设置未保存，请稍后重试。")); }
    return result;
  }

  private applyMcp(request: McpSettingsCommand, cancellation: Cancellation, thread?: ThreadData): Promise<McpSettingsResult> {
    const host: McpSettingsHost = {
      current: () => this.data.productivity || defaultProductivity(),
      check: () => { if (thread) { this.checkResourceMutation(thread, cancellation); } else { cancellation.check(); } },
      prepare: (server, request, signal) => {
        if (!this.resources.prepareMcp) { throw new Error('Native MCP setup is unavailable.'); }
        return this.resources.prepareMcp(server, request, signal, thread !== undefined);
      },
      test: (server, signal) => {
        if (!this.resources.testMcp) { throw new Error('MCP connection testing is unavailable.'); }
        return this.resources.testMcp(server, signal, this.workspaceId, this.active.id);
      },
      commit: async (extras, id, action, previous) => {
        if (!thread) {
          const candidate = copyAppMetadata(this.data);
          candidate.productivity = extras;
          await this.commitPreferences(candidate);
          return;
        }
        // Network discovery and user approval do not hold the shared write lane.
        await this.exclusive(async () => {
          this.checkResourceMutation(thread, cancellation);
          const candidate = copyAppMetadata(this.data); const live = candidate.productivity || defaultProductivity();
          if (JSON.stringify(live.servers.find((item) => item.id === id)) !== JSON.stringify(previous)) {
            throw new Error('MCP server changed during setup. Retry with the current configuration.');
          }
          const server = extras.servers.find((item) => item.id === id);
          live.servers = live.servers.filter((item) => item.id !== id);
          if (server) { live.servers.push(server); }
          candidate.productivity = live;
          await this.commitResources(thread, candidate, ['save', 'enable', 'remove'].includes(action) ? id : undefined);
        });
      }
    };
    return this.mcpSettings.execute(request, host, cancellation);
  }

  private async manageMcp(thread: ThreadData, request: McpRequest, cancellation: Cancellation): Promise<string> {
    this.checkResourceMutation(thread, cancellation);
    if (request.action === 'list') {
      return JSON.stringify((this.data.productivity?.servers || []).map((item): McpSummary => ({
        id: item.id, name: item.name, transport: item.transport || 'http', url: item.url.split('?')[0], enabled: item.enabled,
        available: item.enabled && supportedMcpAuth(item) && !(thread.disabledMcpIds || []).includes(item.id),
        auth: item.transport === 'stdio' ? 'none' : item.authType || (item.credentialAlias ? 'bearer' : 'none')
      })));
    }
    const existing = this.data.productivity?.servers.find((item) => item.id === request.id);
    if (existing && (existing.transport === 'stdio' || (existing.authType === 'headers' && request.action === 'save'))) {
      throw new Error(t('请在 MCP 服务设置中管理此连接。'));
    }
    const command: McpSettingsCommand = { action: request.action, id: request.id, name: request.name,
      url: request.url, auth: request.auth, clientId: request.clientId };
    const result = await this.applyMcp(command, cancellation, thread);
    return JSON.stringify({ success: true, action: request.action, id: result.id, tools: result.tools, warning: result.warning,
      next: 'Use mcp_discover before mcp_call.' });
  }

  private async commitMemory(thread: ThreadData, change: MemoryChange, reviewedId?: string): Promise<void> {
    const candidate = copyAppMetadata(this.data);
    const extras = candidate.productivity || defaultProductivity();
    extras.memories = change.memories;
    validateProductivity(extras); candidate.productivity = extras;
    const target = copyThreadForMetadataSave(thread);
    target.memorySnapshot = undefined;
    candidate.threads = this.data.threads.map((item) => item.id === thread.id ? target : item);
    target.memoryReview = { added: change.receipt.added, updated: change.receipt.updated, removed: change.receipt.removed,
      duplicates: change.receipt.duplicates, characters: change.receipt.characters, updatedAt: Date.now(), error: '' };
    if (reviewedId) {
      target.memoryReviewedMessageId = reviewedId;
      const last = (target.memoryPending || []).findIndex((turn) => turn.userId === reviewedId);
      if (last < 0) { throw new Error(t('待整理的对话已变更。')); }
      target.memoryPending = target.memoryPending?.slice(last + 1);
    }
    try {
      await this.commitMetadata(candidate, () => {
        this.data.productivity = extras; thread.memoryReview = target.memoryReview;
        thread.memorySnapshot = undefined;
        thread.memoryReviewedMessageId = target.memoryReviewedMessageId;
        if (reviewedId) { thread.memoryPending = target.memoryPending; }
      }, [thread.id]);
    } catch (error) { this.resources.reportError('memory_failed', error as Error, { threadId: thread.id }); throw error as Error; }
    this.resources.reportMemory?.('committed', { threadId: thread.id, messageId: reviewedId || '', added: change.receipt.added, updated: change.receipt.updated, removed: change.receipt.removed, duplicates: change.receipt.duplicates, characters: change.receipt.characters });
    this.publishThread(thread);
    this.publish('preferences');
  }

  reviewMemoriesNow(): void {
    for (const thread of this.data.threads) {
      if (thread.memoryPending?.length && !thread.archived) {
        this.memoryRetryAt.delete(thread.id);
        this.reviewRequested.add(thread.id);
      }
    }
    this.scheduleReviews();
  }

  // One worker per session service. Unfinished work stays on the owning thread, including
  // when navigation, parallel turns or a process restart occur during extraction.
  private scheduleReviews(): void {
    this.cancelMemoryTimer?.(); this.cancelMemoryTimer = undefined;
    if (this.memoryReviewRunning || !this.application.ready || this.application.saveError ||
      this.data.productivity?.options?.autoMemory === false || this.data.productivity?.options?.readOnly) { return; }
    let next: ThreadData | undefined;
    let first = Number.MAX_VALUE;
    let delay = Number.MAX_VALUE;
    const now = Date.now();
    for (const thread of this.data.threads) {
      const pending = thread.memoryPending;
      if (!pending?.length || thread.archived || thread.subagent || this.readOnly(thread)) { continue; }
      const retry = this.memoryRetryAt.get(thread.id);
      if (retry === Number.MAX_VALUE) { continue; }
      const due = retry ?? (this.reviewRequested.has(thread.id) || thread.id !== this.data.activeThreadId ||
        pending.length >= MEMORY_REVIEW_INTERVAL ? 0 : pending[pending.length - 1].queuedAt + MEMORY_IDLE_MS);
      if (due > now) { delay = Math.min(delay, due - now); continue; }
      if (pending[0].queuedAt < first) { next = thread; first = pending[0].queuedAt; }
    }
    if (next) {
      this.memoryReviewRunning = true;
      this.publish('state');
      void this.reviewMemory(next.id);
    } else if (delay < Number.MAX_VALUE) {
      this.cancelMemoryTimer = this.resources.scheduleMemory?.(() => this.scheduleReviews(), Math.min(delay, MEMORY_IDLE_MS));
    }
  }

  private async reviewMemory(threadId: string): Promise<void> {
    let reviewedId = '';
    try {
      await this.waitForIdle();
      if (!this.canMutateShared) { return; }
      const thread = this.requireThread(threadId);
      if (thread.deferredHistory) { await this.loadHistory(threadId); }
      if (!thread.memoryPending?.length || thread.archived || this.readOnly(thread) || thread.subagent ||
        this.data.productivity?.options?.autoMemory === false || this.requireThread(threadId) !== thread) { return; }
      const pending = memoryBatch(thread);
      const selected = this.configFor({ providerId: pending[0].providerId, modelId: pending[0].modelId }, thread);
      const turns = fitReviewBatch(thread, memoryReviewTurns(thread), selected);
      const batch = pending.slice(0, turns.length);
      if (batch.length < pending.length) { this.reviewRequested.add(threadId); }
      const user = turns[turns.length - 1];
      reviewedId = user.id;
      const existing = JSON.parse(JSON.stringify(this.data.productivity?.memories || [])) as MemoryEntry[];
      const runtime = this.runtime.fork();
      this.memoryRuntime = runtime;
      this.resources.reportMemory?.('review_started', { threadId: threadId, messageId: reviewedId, messages: batch.length });
      const operations = await reviewSessionMemory(runtime, thread, user, selected, existing, turns);
      // Background model work never owns the write lane. Re-enter only between foreground operations.
      while (this.hasActiveRuns || this.application.phase !== 'idle') { await this.waitForIdle(); }
      const current = this.threads.get(threadId);
      const options = this.data.productivity?.options || defaultAssistantOptions();
      if (!current || current.archived || !options.autoMemory || this.readOnly(current) || !this.canMutateShared ||
        current.projectId !== thread.projectId || JSON.stringify(current.memoryPending?.slice(0, batch.length)) !== JSON.stringify(batch)) {
        this.resources.reportMemory?.('review_discarded', { threadId: threadId }); return;
      }
      const live = this.data.productivity?.memories || [];
      // A late review must never replace a newer foreground/manual edit or revive a deleted fact.
      if (operations.length && JSON.stringify(visibleMemories(live, current)) !== JSON.stringify(visibleMemories(existing, current))) {
        throw new Error(t('记忆已在复盘期间变更，本次结果未保存，将在后续对话重试。'));
      }
      this.application.phase = 'saving'; this.publish('state');
      const revision = this.draftRevision;
      try {
        await this.exclusive(async () => {
          const change = applyMemoryOperations(live, operations, threadId, turns.map((item) => item.id),
            () => this.resources.createId(), true, current.projectId);
          await this.commitMemory(current, change, reviewedId);
          this.memoryRetryAt.delete(threadId);
          if (!current.memoryPending?.length) { this.reviewRequested.delete(threadId); }
          await this.persistDraftChanges(revision);
        });
      } finally { await this.finishSaving(); this.refreshContext(); this.publish('state'); }
    } catch (error) {
      const message = (error as Error).message;
      this.resources.reportError('memory_review_failed', message, { threadId: threadId, messageId: reviewedId });
      // Keep the review cursor unchanged so failed work remains eligible for a later retry.
      while (this.hasActiveRuns || this.application.phase !== 'idle') { await this.waitForIdle(); }
      const current = this.threads.get(threadId);
      if (current?.memoryPending?.length) {
        this.memoryRetryAt.set(threadId, this.memoryRetryAt.has(threadId) ? Number.MAX_VALUE : Date.now() + MEMORY_IDLE_MS);
        current.memoryReview = { added: 0, updated: 0, removed: 0, duplicates: 0,
          characters: memoryCharacters(this.data.productivity?.memories || []), updatedAt: Date.now(), error: message };
        if (this.data.activeThreadId === threadId) { this.status.error = t('对话已完成；记忆整理未完成：') + message; }
        this.publishThread(current);
      }
    } finally {
      this.memoryRuntime = undefined; this.memoryReviewRunning = false;
      this.scheduleReviews();
      if (!this.memoryReviewRunning) { this.publish('state'); }
    }
  }

  private tools(thread: ThreadData, selected: string = '', includeDraft: boolean = true): AgentTools {
    const extras = JSON.parse(JSON.stringify(this.data.productivity || defaultProductivity())) as ProductivityData;
    extras.options = extras.options || defaultAssistantOptions();
    if (extras.options.search && !isSupportedSearchProvider(extras.options.search.provider)) { extras.options.search.enabled = false; }
    extras.options.readOnly = this.readOnly(thread);
    extras.servers = extras.servers.filter((item) => !(thread.disabledMcpIds || []).includes(item.id));
    const messageAttachments = (): Attachment[] => thread.messages.flatMap((item) => (item.attachments || [])
      .concat(...(item.steps || []).map((step) => step.steering?.attachments || [])));
    const live: LiveResources = { askForToolApproval: toolApprovalMode(thread.toolApprovalMode) === 'ask', skills: () => this.extensions.skills,
      imageAttachments: messageAttachments,
      servers: () => (this.data.productivity?.servers || []).filter((item) => !(thread.disabledMcpIds || []).includes(item.id)) };
    return new SelectedTools(new RuleTools(new ToolSet([this.resources.tools(thread.id, this.extensions, selected, extras,
      (includeDraft ? thread.attachments || [] : []).concat(messageAttachments()), live,
      workspaceIdFor(this.data, thread),
      projectFor(this.data, thread), (previewId) => resolveBrowserPreview(thread.messages, previewId)), new ReferenceTools(() => thread.messages)]), extras.options.readOnly), this.selectedToolSelection(thread));
  }
  private refreshContext(threadId: string = this.data.activeThreadId, turn?: ChatTurnInput): void {
    if (!this.data.threads.length) { return; }
    const thread = this.requireThread(threadId);
    const execution = this.execution(threadId);
    execution.contextRevision = -1;
    if (thread.deferredHistory) { return; }
    const diagnosticMark = Diagnostics.begin();
    try {
      const config = this.threadConfig(thread);
      const input = turn || this.draftInput(thread, thread.draft || '');
      const sections = this.chatPrompt(thread, config, input).sections;
      const source = sessionContextSource(thread, () => sections, async () => {}, () => {});
      const prepared = this.runtime.inspectContext(source, config, this.chatTools(thread, input.skill),
        [], this.selectedToolSelection(thread));
      execution.updateContext(prepared);
      execution.contextRevision = this.contextRevision;
    } finally { if (Diagnostics.recording) { Diagnostics.end('context.inspect', diagnosticMark); } }
  }
  private contextProgress(threadId: string, progress: string): void { this.execution(threadId).state.contextStatus = progress; this.publish('state'); }
  private requireThread(id: string): ThreadData {
    const thread = this.threads.get(id);
    if (!thread) { throw new Error(t("对话不存在：") + id); } return thread;
  }
  private freshThread(): ThreadData {
    return { id: this.resources.createId(), title: '新对话', updatedAt: Date.now(), messages: [], draft: '', pendingInputs: [], queuePaused: false,
      reasoningEffort: this.data.config.reasoning,
      toolApprovalMode: toolApprovalMode(this.data.lastToolApprovalMode),
      modelRef: this.data.config.configured ? { providerId: this.data.config.providerId, modelId: this.data.config.model } : undefined };
  }
  // Until the first message, every empty chat shares the new-chat preferences.
  // Sync only selection fields: drafts, attachments and workspace identity stay local.
  private syncEmptyThreadPreferences(data: AppData): string[] {
    const changed: string[] = [];
    const reference: ModelReference | undefined = data.config.configured ?
      { providerId: data.config.providerId, modelId: data.config.model } : undefined;
    for (const thread of data.threads) {
      if (!this.followsDefaultModel(thread)) { continue; }
      if (thread.modelRef?.providerId === reference?.providerId && thread.modelRef?.modelId === reference?.modelId &&
        thread.reasoningEffort === data.config.reasoning) { continue; }
      thread.modelRef = reference ? { providerId: reference.providerId, modelId: reference.modelId } : undefined;
      thread.reasoningEffort = data.config.reasoning;
      changed.push(thread.id);
    }
    return changed;
  }
  private async replaceActive(candidate: AppData): Promise<ThreadData | undefined> {
    const projectId = this.active.projectId;
    let next: ThreadData | undefined;
    for (const thread of candidate.threads) {
      if (thread.archived || thread.sideChatContext !== undefined || thread.subagent) { continue; }
      if (thread.projectId === projectId) { next = thread; break; }
      if (!next) { next = thread; }
    }
    const added = next ? undefined : this.freshThread();
    if (added) { candidate.threads.unshift(added); }
    const active = next || candidate.threads[0];
    await this.ensureThreadWorkspace(active, candidate);
    if (next) { await this.hydrateConversation(next); }
    candidate.activeThreadId = active.id;
    return added;
  }
  private async exclusive<T>(action: () => Promise<T>): Promise<T> {
    const previous = this.sharedOperation;
    let release = (): void => {};
    this.sharedOperation = new Promise<void>((resolve) => { release = resolve; });
    await previous;
    try { return await action(); } finally { release(); }
  }
  private async mutate(prefix: string, action: () => Promise<void>, publication: MutationPublication = 'snapshot',
    scope: 'shared' | 'thread' | 'navigation' = 'shared', affectsContext: boolean = true): Promise<boolean> {
    if (!(scope === 'shared' ? this.canMutateShared : scope === 'navigation' ? this.canNavigate : this.canMutate)) { return false; }
    const startedAt = Date.now();
    const draftRevision = this.draftRevision;
    this.selectingThread = scope === 'navigation';
    this.application.phase = 'saving';
    if (!this.selectingThread) {
      const changed = this.status.error ? this.data.activeThreadId : undefined;
      this.status.error = '';
      this.publish('state', changed);
    }
    try {
      await this.exclusive(async () => {
        const previousActive = this.data.activeThreadId;
        await action();
        if (publication === 'selection' || publication === 'snapshot' ||
          (publication instanceof ThreadListPublication && previousActive !== this.data.activeThreadId)) {
          this.touchHistory(this.data.activeThreadId);
          this.trimHistories('', publication !== 'snapshot');
        }
      });
      // A settings commit must not overwrite typing that happened while disk/key IO was pending.
      await this.persistDraftChanges(draftRevision);
      const refresh = publication instanceof ThreadListPublication ? !!publication.update :
        typeof publication === 'string' ? publication !== 'state' : publication.refreshContext === true;
      if (affectsContext && refresh && this.status.phase === 'idle' &&
        (publication !== 'selection' || this.execution().contextRevision !== this.contextRevision)) {
        this.refreshContext();
      }
      return true;
    }
    catch (error) {
      this.status.error = prefix + (error as Error).message;
      this.resources.reportError('mutation_failed', error as Error);
      this.publish('state', this.data.activeThreadId);
      return false;
    }
    finally {
      await this.finishSaving();
      this.selectingThread = false;
      if (typeof publication === 'string') { this.publish(publication); }
      else if (publication instanceof ThreadListPublication) {
        if (publication.update) {
          const update = publication.update;
          // Detached new rows and projects may still have live edits from the disk await.
          const detached = update.added || update.projects ? JSON.parse(JSON.stringify(update)) as ThreadListUpdate : update;
          if (detached.added) { this.applyToolSelections(detached.added); }
          this.publishThreadList(detached);
        } else { this.publish('state'); }
      } else {
        const thread = publication.committed === false ? undefined : this.threads.get(publication.threadId);
        if (thread) { this.publishThread(thread); } else { this.publish('state'); }
      }
      this.scheduleReviews();
      if (publication === 'preferences') {
        this.resources.reportResources?.('preferences_saved', { durationMs: Date.now() - startedAt, failed: this.status.error.length > 0 });
      }
    }
  }
  private updateThreadMetadata(thread: ThreadData, errorPrefix: string, edit: (updated: ThreadData) => void,
    refreshContext: boolean = false): Promise<boolean> {
    const publication: ThreadPublication = { threadId: thread.id, refreshContext: refreshContext, committed: false };
    return this.mutate(errorPrefix, () => this.commitThreadChanges(copyAppMetadata(this.data), [thread], edit,
      () => { publication.committed = true; }), publication, 'thread');
  }
  // Stage metadata only. Repeat the field edits on live threads after the durable write so concurrent drafts survive.
  private commitThreadChanges(candidate: AppData, changed: ThreadData[], edit: (thread: ThreadData) => void,
    apply: () => void, affectsContext: boolean = true): Promise<void> {
    if (changed.length) {
      const targets = new Set(changed);
      candidate.threads = this.data.threads.map((thread) => {
        if (!targets.has(thread)) { return thread; }
        const copy = copyThreadForMetadataSave(thread);
        edit(copy);
        return copy;
      });
    }
    return this.commitMetadata(candidate, () => {
      for (const thread of changed) { edit(thread); }
      apply();
    }, changed.map((item) => item.id), affectsContext);
  }
  private commitMetadata(candidate: AppData, apply: () => void, threadIds: string[] = [],
    affectsContext: boolean = true): Promise<void> {
    return this.commitCandidate(candidate, apply, this.withDraftWrites([], threadIds), affectsContext);
  }
  private commitCandidate(candidate: AppData, apply: () => void, threads?: ThreadWrite[],
    affectsContext: boolean = true): Promise<void> {
    const revision = this.draftRevision;
    return this.writes.commit(candidate, () => {
      if (affectsContext) { this.contextRevision++; }
      apply();
      // Staged copies may predate typing during workspace IO. Only acknowledge committed live rows.
      if (threads && this.dirtyDrafts.size && candidate.threads === this.data.threads && revision === this.draftRevision) {
        for (const write of threads) { this.dirtyDrafts.delete(write.threadId); }
      }
    }, threads);
  }
  private preferencesSnapshot(): SessionPreferences {
    const preferences: SessionPreferences = { config: this.data.config, extensions: this.extensions,
      productivity: this.data.productivity || defaultProductivity() };
    return JSON.parse(JSON.stringify(preferences)) as SessionPreferences;
  }
  private updatePreferences(prefix: string, edit: (preferences: SessionPreferences) => void,
    affectsContext: boolean = true): Promise<boolean> {
    return this.mutate(prefix, async () => {
      const candidate = copyAppMetadata(this.data);
      const preferences: SessionPreferences = { config: candidate.config, extensions: candidate.extensions || defaultExtensions(),
        productivity: candidate.productivity || defaultProductivity() };
      edit(preferences);
      candidate.config = preferences.config; candidate.extensions = preferences.extensions; candidate.productivity = preferences.productivity;
      await this.commitPreferences(candidate, affectsContext);
    }, 'preferences', 'shared', affectsContext);
  }
  private async commitPreferences(candidate: AppData, affectsContext: boolean = true): Promise<void> {
    const options = candidate.productivity?.options;
    const previousServers = this.data.productivity?.servers || [];
    const enteringReadOnly = options?.readOnly && !this.data.productivity?.options?.readOnly;
    const stop = options?.autoMemory === false || options?.readOnly === true;
    const reset = this.data.threads.some((item) => item.memorySnapshot !== undefined) &&
      JSON.stringify(candidate.productivity?.memories || []) !== JSON.stringify(this.data.productivity?.memories || []);
    const pending = stop ? this.data.threads.filter((item) => !!item.memoryPending?.length) : [];
    const changed = reset ? this.data.threads.filter((item) =>
      item.memorySnapshot !== undefined || (stop && !!item.memoryPending?.length)) : pending;
    await this.commitThreadChanges(candidate, changed, (thread) => {
      if (stop) { thread.memoryPending = undefined; }
      if (reset) { thread.memorySnapshot = undefined; }
    }, () => {
      this.data.config = candidate.config; this.data.extensions = candidate.extensions; this.data.productivity = candidate.productivity;
      this.refreshCompatibility();
    }, affectsContext);
    const servers = new Map<string, McpServer>();
    candidate.productivity?.servers.forEach((server) => { servers.set(server.id, server); });
    for (const previous of previousServers) {
      if (previous.transport !== 'stdio') { continue; }
      const current = servers.get(previous.id);
      if (!current || current.transport !== 'stdio' || current.credentialAlias !== previous.credentialAlias ||
        (previous.enabled && !current.enabled) || enteringReadOnly) {
        this.resources.closeMcp?.(previous.id);
      }
    }
    if (stop) {
      this.memoryRuntime?.abort();
      this.memoryRetryAt.clear(); this.reviewRequested.clear();
      for (const thread of pending) { this.publishThread(thread); }
    }
  }
  private async commitSettings(candidate: AppData): Promise<void> {
    this.syncEmptyThreadPreferences(candidate);
    await this.commitCandidate(candidate, () => {
      for (const thread of candidate.threads) {
        const current = this.threads.get(thread.id);
        if (current) {
          thread.draft = current.draft;
          thread.panelContext = current.panelContext;
        }
      }
      this.threads = new SessionThreads(candidate);
      this.refreshCompatibility();
    });
  }
  private withDraftWrites(writes: ThreadWrite[], metadataIds: string[] = []): ThreadWrite[] {
    const included = new Set(writes.map((write) => write.threadId));
    const metadata = Array.from(new Set(metadataIds.concat(Array.from(this.dirtyDrafts))));
    return writes.concat(metadata.filter((id) => !included.has(id)).map((id) => ThreadWrite.metadata(id)));
  }
  private async persistDraftChanges(revision?: number): Promise<void> {
    // A draft can change during the follow-up save as well as during the original commit.
    while (revision !== this.draftRevision) {
      const first = this.dirtyDrafts.values().next();
      if (first.done) { return; }
      revision = this.draftRevision;
      await this.persist(ThreadWrite.metadata(first.value));
    }
  }
  private async persist(target?: ThreadWrite, submittedApprovalMode?: ToolApprovalMode): Promise<void> {
    if (target === undefined) { this.contextRevision++; }
    else {
      const execution = this.executions.get(target.threadId);
      if (execution) { execution.contextRevision = -1; }
    }
    let draftRevision = this.draftRevision;
    try {
      await this.writes.checkpoint((): SessionWrite => {
        const preferences = this.syncEmptyThreadPreferences(this.data);
        draftRevision = this.draftRevision;
        const threads = target ? this.withDraftWrites([target], preferences) : undefined;
        if (submittedApprovalMode === undefined || this.data.lastToolApprovalMode === submittedApprovalMode) {
          return { data: this.data, threads: threads };
        }
        const candidate = copyAppMetadata(this.data);
        candidate.lastToolApprovalMode = submittedApprovalMode;
        return { data: candidate, threads: threads, apply: () => { this.data.lastToolApprovalMode = submittedApprovalMode; } };
      });
      if (draftRevision === this.draftRevision) { this.dirtyDrafts.clear(); }
    } catch (error) {
      this.application.saveError = t('会话尚未保存，请重试保存。当前内容仍保留在页面中。原因：') + (error as Error).message;
      for (const id of this.runningThreadIds) { this.cancelThread(id, this.application.saveError); }
      this.resources.reportError('save_failed', error as Error, { threadId: target?.threadId, messageId: target?.checkpoint?.messageId });
      this.publish('state'); throw new Error(this.application.saveError);
    }
  }
  private publishTurnEvent(event: AgentEvent, answer: MessageData): void {
    if (event.type === 'tool_start' || event.type === 'tool_progress' || event.type === 'tool_end') {
      const step = event.run.turn.steps[event.step || 0];
      const parent = event.parentToolCallId ? toolReceipts(step.tools).find((tool) => tool.call.id === event.parentToolCallId) : undefined;
      const tool = (parent ? parent.children || [] : step.tools).find((item) => item.call.id === event.toolCallId);
      if (!tool) { throw new Error('Tool event has no matching execution: ' + event.toolCallId); }
      this.emit({ kind: 'tool', state: this.state, threadId: event.run.sessionId, messageId: answer.id,
        step: event.step, parentToolCallId: event.parentToolCallId, tool: JSON.parse(JSON.stringify(tool)) as ToolExecution });
    } else if (event.type === 'reasoning_delta' || event.type === 'text_delta') {
      const step = event.step || 0;
      this.queueStream(event.run.sessionId, answer, step, event.type === 'reasoning_delta');
    } else {
      this.publishMessage(event.run.sessionId, answer);
    }
  }
  private publishMessage(threadId: string, message: MessageData): void {
    this.emit({ kind: 'message', state: this.state, threadId: threadId, message: JSON.parse(JSON.stringify(message)) as MessageData });
  }
  private publishTranscript(thread: ThreadData, start: number, moveToFront: boolean = false, records: MessageData[] = thread.messages): void {
    const messages = records.slice(start).map((message, offset): TranscriptMessage => {
      const versions = message.role === 'user' ? message.versions : records[start + offset - 1]?.replyVersions;
      const data: MessageData = { id: message.id, role: message.role, content: message.content, status: message.status, error: message.error,
        attachments: message.attachments, annotations: message.annotations, references: message.references, steps: message.steps,
        modelRef: message.modelRef, uiStates: message.uiStates };
      return { data: data, selected: versions?.selected || 0, count: (versions?.others.length || 0) + 1 };
    });
    this.emitTranscript(thread, { start: start, messages: messages, moveToFront: moveToFront });
  }
  private emitTranscript(thread: ThreadData, update: TranscriptUpdate): void {
    this.emit({ kind: 'transcript', state: this.state, threadId: thread.id, thread: this.threadMetadata(thread),
      transcript: JSON.parse(JSON.stringify(update)) as TranscriptUpdate });
  }
  private threadMetadata(thread: ThreadData): ThreadData {
    const selection = this.selectedToolSelection(thread);
    const metadata: ThreadData = { id: thread.id, title: thread.title, updatedAt: thread.updatedAt, messages: [],
      deferredHistory: thread.deferredHistory,
      projectId: thread.projectId, importSource: thread.importSource, pinned: thread.pinned, archived: thread.archived, titleEdited: thread.titleEdited, draft: thread.draft, panelContext: thread.panelContext,
      attachments: thread.attachments, annotations: thread.annotations, references: thread.references, parentThreadId: thread.parentThreadId,
      parentMessageId: thread.parentMessageId, disabledMcpIds: thread.disabledMcpIds, modelRef: thread.modelRef,
      sideChatContext: thread.sideChatContext, subagent: thread.subagent, subagentIds: thread.subagentIds, sharedTasks: thread.sharedTasks,
      pendingInputs: thread.pendingInputs, queuePaused: thread.queuePaused, compaction: thread.compaction,
      lastMemoryVersions: thread.lastMemoryVersions, memoryReview: thread.memoryReview, memoryPending: thread.memoryPending, reasoningEffort: thread.reasoningEffort,
      toolApprovalMode: thread.toolApprovalMode,
      agentMode: selection.agentMode, disabledTools: selection.disabledTools };
    return JSON.parse(JSON.stringify(metadata)) as ThreadData;
  }
  private applyToolSelections(threads: ThreadData[]): void {
    for (const thread of threads) {
      const selection = this.selectedToolSelection(thread);
      thread.agentMode = selection.agentMode; thread.disabledTools = selection.disabledTools;
    }
  }
  private publishThreadList(update: ThreadListUpdate): void {
    this.emit({ kind: 'thread-list', state: this.state, activeThreadId: this.data.activeThreadId, threadList: update });
  }
  private publishThread(thread: ThreadData): void {
    this.emit({ kind: 'thread', state: this.state, threadId: thread.id, thread: this.threadMetadata(thread) });
  }
  private refreshCompatibility(): void {
    const issues = configurationIssues(this.data, this.pendingToolSelections);
    this.application.compatibilityWarnings = Array.from(new Set(issues.map((issue) => issue.message)));
    const next = new Set<string>();
    // Checkpoints do not scan configurations. Settings commits log newly affected fields only.
    for (const issue of issues) {
      const key = issue.setting + ':' + (issue.threadId || '') + ':' + (issue.providerId || '') + ':' + (issue.serverId || ''); next.add(key);
      if (!this.compatibilityIssues.has(key)) {
        Diagnostics.log('warn', 'configuration', 'unsupported', { setting: issue.setting, dataVersion: this.data.version,
          threadId: issue.threadId, providerId: issue.providerId, serverId: issue.serverId });
      }
    }
    this.compatibilityIssues = next;
  }
  private viewSnapshot(): AppData {
    if (!this.historyWindows.size) { return this.snapshot(); }
    const data = copyAppMetadata(this.data);
    data.threads = this.data.threads.map((thread): ThreadData => {
      const window = this.historyWindows.get(thread.id);
      if (!window || !thread.deferredHistory) { return thread; }
      const visible = copyThreadForMetadataSave(thread);
      visible.messages = window;
      return visible;
    });
    return JSON.parse(JSON.stringify(data)) as AppData;
  }

  private publish(kind: 'snapshot' | 'selection' | 'state' | 'preferences', threadId?: string): void {
    const diagnosticMark = Diagnostics.begin();
    try {
      if (kind === 'selection') {
        this.emit({ kind: kind, state: this.state, threadId: this.active.id });
        return;
      }
      const data = kind === 'snapshot' ? this.viewSnapshot() : undefined;
      if (data) { this.applyToolSelections(data.threads); }
      this.emit({ kind: kind, state: this.state, data: data, threadId: threadId,
        preferences: kind === 'preferences' ? this.preferencesSnapshot() : undefined });
    } finally { if (Diagnostics.recording) { Diagnostics.end('session.publish', diagnosticMark); } }
  }
  private queueStream(threadId: string, answer: MessageData, step: number, reasoning: boolean): void {
    const current = answer.steps![step];
    // A remote viewer can keep rendering while this device's UI frame callbacks are suspended.
    if (this.deviceStreams.size) {
      const frame: SessionStreamUpdate = { threadId, messageId: answer.id, step,
        content: reasoning ? undefined : answer.content, stepContent: reasoning ? undefined : current.content,
        reasoningContent: reasoning ? current.reasoningContent : undefined };
      for (const listener of this.deviceStreams.keys()) { listener(frame); }
    }
    let update = this.pendingStream.get(threadId);
    if (update && (update.messageId !== answer.id || update.step !== step)) {
      this.emit({ kind: 'stream', state: this.state });
      update = undefined;
    }
    if (!update) {
      update = { threadId: threadId, messageId: answer.id, step: step };
      this.pendingStream.set(threadId, update);
    }
    if (reasoning) {
      update.reasoningContent = current.reasoningContent || '';
    } else {
      update.content = answer.content;
      update.stepContent = current.content;
    }
    if (this.streamFramePending) { return; }
    this.streamFramePending = true;
    this.requestStreamFrame(() => {
      this.streamFramePending = false;
      if (this.pendingStream.size > 0) { this.emit({ kind: 'stream', state: this.state }); }
    });
  }

  private emit(event: SessionEvent): void {
    // Full data already includes queued text. A full message supersedes only that turn's update.
    if (event.data) { this.pendingStream.clear(); }
    if (event.threadId && event.transcript) { this.pendingStream.delete(event.threadId); }
    if (event.threadId && event.message && this.pendingStream.get(event.threadId)?.messageId === event.message.id) {
      this.pendingStream.delete(event.threadId);
    }
    if (this.pendingStream.size > 0) {
      event.stream = Array.from(this.pendingStream.values());
      this.pendingStream.clear();
    }
    for (const listener of Array.from(this.listeners)) {
      try { listener(event); }
      catch (error) { this.resources.reportError('observer_failed', error as Error); }
    }
    if (Diagnostics.recording) {
      for (const update of event.stream || []) {
        if (update.stepContent?.trim()) { this.markFirstPublishedText(update.threadId, update.messageId); }
      }
      if (event.threadId && event.message?.content.trim()) { this.markFirstPublishedText(event.threadId, event.message.id); }
    }
  }

  private markFirstPublishedText(threadId: string, messageId: string): void {
    const execution = this.executions.get(threadId);
    const observation = execution?.sendObservation;
    if (!execution || !observation || observation.messageId !== messageId) { return; }
    execution.sendObservation = undefined;
    Diagnostics.end('send.firstTextPublished', observation.mark);
  }
}
