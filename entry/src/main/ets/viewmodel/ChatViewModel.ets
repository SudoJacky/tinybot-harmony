import { McpDraft } from '../model/McpConfig';
import { Diagnostics } from '../model/Diagnostics';
import { ProjectData } from '../model/Project';
import { SharedFolder } from '../model/SharedFolders';
import { AgentMode } from '../model/AgentMode';
import { ToolApprovalMode } from '../model/ToolApprovalMode';
import { McpSettingsCommand, McpSettingsResult } from '../services/McpSettings';
import { Cancellation } from '../services/Cancellation';
import { StorageIndex } from '../services/StorageIndex';
import { t } from '../model/I18n';
import { SearchDraft } from '../model/WebSearch';
import { UiValues } from '../model/InteractiveUi';
import { RequestUsage } from '../model/Usage';
import { ContextTokenItem, draftBreakdown } from '../model/ContextBreakdown';
import { ThreadReference, referenceContext } from '../model/ThreadReferences';
import { FileAnnotation, FileAnnotationInput, FileAnnotationTarget, fileAnnotationContext } from '../model/FileAnnotation';
import { Attachment, MemoryEntry, MemoryScope, ProductivityData, appliesToMemoryScope, defaultProductivity } from '../model/Productivity';
import { AppData, ModelConfig, ThreadData, defaultConfig, copyModelConfig } from '../model/Conversation';
import { matchOffset } from '../model/ConversationNavigation';
import { contextSettings } from '../model/ContextSettings';
import { ImageGenerationConfig, ModelChoice, ModelReference, ProviderProfile, availableModels, modelAlias } from '../model/ProviderProfiles';
import { ProviderInfo, builtinProviderInfos } from '../model/Provider';
import { ExtensionSettings, SkillData, SkillFile, defaultExtensions, expandSkillCommand } from '../model/Skills';
import { SkillDraft, SkillQuery, skillDraft, skillQuery } from '../model/SkillCompletion';
import { HubContent, SkillHub } from '../services/SkillHub';
import { chatTurnInput } from '../services/SessionContext';
import { InputMode, MAX_INPUT_TEXT } from '../model/PendingInput';
import { compareThreadOrder, searchMessages, ThreadSearchMatch } from '../model/SessionManagement';
import { SessionEvent, SessionPhase, SessionState, SettingsToggle, ThreadListUpdate, TranscriptUpdate } from '../services/SessionContracts';
import { SessionService } from '../services/SessionService';
import { ThreadIndex } from './ThreadIndex';
import { ProviderEditorViewModel } from './ProviderEditorViewModel';
import { SkillEditorViewModel } from './SkillEditorViewModel';
import { ThreadViewModel } from './SessionViewModels';

export { AgentStepViewModel, MessageViewModel, ThreadViewModel, ToolExecutionViewModel } from './SessionViewModels';

export type HistoryFilter = '' | 'draft' | 'pinned' | 'queued';
interface HistorySearch { query: string; cancellation: Cancellation; result: Promise<void>; }

interface ThreadListCache {
  lists: Map<boolean, ThreadViewModel[]>;
  query: string;
  archived: boolean;
  revision: number;
  matches: Map<string, ThreadSearchMatch | null>;
  results?: ThreadViewModel[];
}

interface DraftContextEstimate {
  draft: string;
  sideChat: boolean;
  skills: SkillData[];
  references: ThreadReference[];
  panelContext?: string;
  annotations: FileAnnotation[];
  attachments: Attachment[];
  items: ContextTokenItem[];
  tokens: number;
}

interface DraftContextCache { estimate?: DraftContextEstimate; }

function sameStrings(a: string[], b: string[]): boolean {
  return a === b || (a.length === b.length && a.every((value, index) => value === b[index]));
}

@Observed
export class SettingsViewModel {
  userDocument: string = '';
  autoCompact: boolean = true;
  newChatOnStartup: boolean = false;
  webEnabled: boolean = true;
  error: string = '';
  reset(config: ModelConfig, webEnabled: boolean): void {
    this.userDocument = config.userDocument || ''; this.autoCompact = contextSettings(config).autoCompact;
    this.newChatOnStartup = config.newChatOnStartup === true;
    this.webEnabled = webEnabled; this.error = '';
  }
}

// ArkUI projection and editor drafts only. Durable data and execution belong to SessionService.
@Observed
export class ChatViewModel {
  projects: ProjectData[] = [];
  get activeProject(): ProjectData | undefined { return this.projects.find((item) => item.id === this.active.projectId); }
  get activeWorkspaceId(): string { return this.requireSession().workspaceId; }
  saveProject(name: string, instructions: string, id?: string, folders?: SharedFolder[]): Promise<boolean> {
    return this.requireSession().saveProject(name, instructions, id, folders);
  }
  openProject(projectId: string): Promise<boolean> {
    let thread: ThreadViewModel | undefined;
    for (const item of this.threads) {
      if (item.projectId === projectId && !item.archived && !item.sideChat && !item.subagent &&
        (!thread || item.updatedAt > thread.updatedAt)) { thread = item; }
    }
    return thread ? this.selectThread(thread.id) : this.newThread(projectId);
  }
  productivity: ProductivityData = defaultProductivity();
  ready: boolean = false;
  searchQuery: string = '';
  searchMemoryId: string = '';
  get memorySearch(): boolean { return this.searchMemoryId.length > 0; }
  searchMessageId: string = '';
  messageSearchRequest: number = 0;
  async openMessage(threadId: string, messageId: string, query: string = '', onOpened?: () => void): Promise<boolean> {
    if (!await this.selectThread(threadId)) { return false; }
    if (messageId && this.active.historySize !== undefined && (query.trim() || !this.active.records.some((message) => message.id === messageId))) {
      await this.requireSession().loadHistory(threadId);
      if (this.active.id !== threadId) { return false; }
    }
    this.revealMessage(messageId, query);
    onOpened?.();
    return true;
  }

  revealMessage(messageId: string, query: string = '', memoryId: string = ''): void {
    const length = this.active.records.length;
    const index = this.active.records.findIndex((message) => message.id === messageId);
    const end = index >= 0 && index < length - 60 ? Math.min(length, index + 31) : length;
    this.historyWindowEnd = end < length ? end : 0;
    this.visibleMessageCount = 60;
    this.searchQuery = index >= 0 ? query.trim() : '';
    this.searchMemoryId = index >= 0 ? memoryId : '';
    this.searchMessageId = index >= 0 ? messageId : '';
    this.messageSearchRequest++;
  }
  clearMessageLocation(): void {
    this.searchMessageId = '';
    this.searchQuery = '';
    this.searchMemoryId = '';
  }
  loading: boolean = false;
  busy: boolean = false;
  canNavigate: boolean = false;
  memoryReviewRunning: boolean = false;
  runningThreadIds: string[] = [];
  get sharedBusy(): boolean { return this.busy || this.runningThreadIds.length > 0; }
  generating: boolean = false;
  acceptingSteering: boolean = false;
  error: string = '';
  saveError: string = '';
  compatibilityWarnings: string[] = [];
  draft: string = '';
  // Consumed once by the composer, immediately for suggestions or on return from SkillHub.
  pendingSkillFocus?: SkillDraft;
  // Like draft text, annotation updates must reach workspace views observing the app, even
  // when the active thread, its hasDraft flag and the number of annotations stay the same.
  draftAnnotations: FileAnnotation[] = [];
  contextTokens: number = 0;
  contextItems: ContextTokenItem[] = [];
  private contextReader?: () => ContextTokenItem[];
  private readonly draftContextCache: DraftContextCache = {};
  contextSource: string = 'estimate';
  contextStatus: string = '';
  visibleMessageCount: number = 60;
  historyWindowEnd: number = 0;
  config: ModelConfig = defaultConfig();
  threadIndex: ThreadIndex = new ThreadIndex([]);
  get threads(): ThreadViewModel[] { return this.threadIndex.threads; }
  set threads(threads: ThreadViewModel[]) { this.threadIndex = new ThreadIndex(threads); }
  private threadListCache: ThreadListCache = { query: '', archived: false, revision: 0, lists: new Map(), matches: new Map() };
  private searchRevision: number = 0;
  historyStatusRevision: number = 0;
  active: ThreadViewModel = new ThreadViewModel({ id: '', title: '新对话', updatedAt: 0, messages: [] });
  settings: SettingsViewModel = new SettingsViewModel();
  providerEditor: ProviderEditorViewModel = new ProviderEditorViewModel();
  skillEditor: SkillEditorViewModel = new SkillEditorViewModel();
  extensions: ExtensionSettings = defaultExtensions();
  providerProfiles: ProviderProfile[] = [];
  get providerPresets(): ProviderInfo[] { return builtinProviderInfos(); }
  private session?: SessionService;
  private historySearch?: HistorySearch;
  private historyQuery: string = '';
  private historyMatches: Map<string, Map<string, ThreadSearchMatch>> = new Map();
  searchingHistories: boolean = false;
  private phase: SessionPhase = 'idle';
  setAgentMode(mode: AgentMode): Promise<boolean> { return this.requireSession().setAgentMode(mode); }
  setToolEnabled(name: string, enabled: boolean): Promise<boolean> { return this.requireSession().setToolEnabled(name, enabled); }
  setDisabledTools(names: string[]): Promise<boolean> { return this.requireSession().setDisabledTools(names); }
  get saving(): boolean { return this.phase === 'saving'; }
  private selectedConfig: ModelConfig = defaultConfig();
  private draftTimer: number = -1;
  private outputs: Map<string, () => void> = new Map<string, () => void>();

  async initialize(session: SessionService, continueChat: boolean = false): Promise<void> {
    if (!this.session) { this.session = session; session.subscribe((event: SessionEvent) => this.project(event)); }
    if (this.session !== session) { throw new Error(t("当前界面已经绑定会话服务。")); }
    await session.initialize(continueChat);
  }

  private project(event: SessionEvent): void {
    const diagnosticMark = Diagnostics.begin();
    try {
      if (event.data) {
        this.threadListCache.lists.clear();
        this.invalidateSearch();
      } else if (event.transcript || event.kind === 'message') {
        this.invalidateSearch(event.threadId);
      }
      this.projectState(event.state);
      if (event.data) { this.projectData(event.data); }
      if (event.threadList && event.activeThreadId) {
        this.projectThreadList(event.threadList, event.activeThreadId);
      }
      if (event.kind === 'selection' && event.threadId) { this.projectSelection(event.threadId); }
      if (event.preferences) {
        this.config = event.preferences.config; this.extensions = event.preferences.extensions;
        this.productivity = event.preferences.productivity; this.selectedConfig = this.requireSession().currentConfig;
      }
      if ((event.data || event.preferences) && this.searchMemoryId) {
        // Reconcile only published changes. A failed save leaves the current hit intact.
        const located = this.sourceMemories(this.active.id, this.searchMessageId).find((item) => item.id === this.searchMemoryId);
        if (!located) { this.clearMessageLocation(); }
        else if (this.searchQuery && matchOffset(located.content, this.searchQuery) < 0) { this.searchQuery = ''; }
      }
      if (event.modelSelection) {
        const selection = event.modelSelection;
        for (const id of selection.threadIds) {
          const thread = this.threadIndex.get(id);
          if (!thread) { continue; }
          if (selection.model) { thread.modelRef = selection.model; }
          thread.reasoningEffort = selection.reasoning || 'default';
        }
        if (selection.config) { this.config = selection.config; }
        this.selectedConfig = this.requireSession().currentConfig;
      }
      if (event.thread) { this.projectThread(event.thread, event.transcript); }
      // An evicted thread used to be searched in memory and may be absent from every cached result.
      if (event.data || event.threadList?.added?.some((thread) => thread.deferredHistory !== undefined) ||
        event.transcript?.released) {
        this.historyMatches.clear();
        const query = this.historyQuery;
        this.stopHistorySearch();
        if (query && this.hasDeferredHistories) {
          this.searchConversationHistory(query).catch((error: Error) => { this.error = error.message; });
        }
      }
      if (event.kind === 'draft') {
        const draft = event.content || '';
        const thread = this.threadIndex.get(event.threadId);
        if (thread) {
          const prior = thread.hasDraft;
          if (draft !== thread.draft) { this.invalidateSearch(thread.id); }
          thread.draft = draft; thread.panelContext = event.panelContext;
          if (prior !== thread.hasDraft) { this.historyStatusRevision++; }
        }
        if (thread === this.active) { this.draft = draft; }
      }
      let activeStreamChanged = false;
      for (const update of event.stream || []) {
        const isActive = update.threadId === this.active.id;
        const thread = isActive ? this.active : this.threadIndex.get(update.threadId);
        if (!thread) { continue; }
        if (thread.updateStream(update.messageId, update.step, update.content, update.stepContent, update.reasoningContent)) {
          this.invalidateSearch(thread.id);
        }
        if (isActive) { activeStreamChanged = true; }
      }
      if (event.kind === 'message' && event.message) {
        const thread = this.threadIndex.get(event.threadId);
        thread?.updateMessage(event.message);
      }
      if (event.kind === 'tool' && event.tool) {
        const thread = this.threadIndex.get(event.threadId);
        thread?.updateMessageTool(event.messageId, event.step || 0, event.tool, event.parentToolCallId);
      }
      const activeOutputChanged = (!event.threadId || event.threadId === this.active.id) &&
        ['message', 'tool', 'snapshot', 'selection', 'thread', 'thread-list', 'transcript'].includes(event.kind);
      if (activeStreamChanged || activeOutputChanged) { this.outputs.get(this.active.id)?.(); }
    } finally { if (Diagnostics.recording) { Diagnostics.end('viewmodel.project', diagnosticMark); } }
  }
  private projectThreadList(change: ThreadListUpdate, activeThreadId: string): void {
    if (change.projects) { this.projects = change.projects; }
    if (change.parent) { this.projectThread(change.parent); }
    if (change.archive) {
      for (const id of change.archive.ids) {
        const thread = this.threadIndex.get(id);
        if (thread) { thread.archived = change.archive.archived; }
      }
    }
    let threads = this.threads;
    if (change.removed) {
      const removed = new Set(change.removed);
      threads = threads.filter((thread) => !removed.has(thread.id));
      for (const id of removed) {
        this.threadListCache.matches.delete(id);
        this.historyMatches.forEach((matches) => { matches.delete(id); });
      }
    }
    if (change.added) {
      const added = change.added.map((data) => new ThreadViewModel(data));
      threads = change.append ? threads.concat(added) : added.concat(threads);
    }
    if (change.removed || change.added || change.archive) {
      this.invalidateThreadList();
      if (threads !== this.threads) { this.threads = threads; }
    }
    if (this.active.id !== activeThreadId) { this.projectSelection(activeThreadId); }
  }
  private invalidateThreadList(): void {
    this.threadListCache.lists.clear();
    this.threadListCache.results = undefined;
    if (this.threadListCache.query) { this.searchRevision++; }
  }
  private projectThread(data: ThreadData, transcript?: TranscriptUpdate): void {
    const view = this.threadIndex.get(data.id);
    if (!view) { throw new Error('Thread update has no matching conversation: ' + data.id); }
    const moveToFront = transcript?.moveToFront === true && view !== this.threads[0];
    const familyChanged = view.parentThreadId !== data.parentThreadId || view.sideChat !== (data.sideChatContext !== undefined) ||
      view.subagent?.rootId !== data.subagent?.rootId;
    if (moveToFront || view.title !== data.title || view.pinned !== (data.pinned === true) ||
      view.archived !== (data.archived === true) || view.updatedAt !== data.updatedAt ||
      view.projectId !== data.projectId || familyChanged) {
      this.invalidateThreadList();
    }
    const queue = data.pendingInputs || [];
    const hadDraft = view.hasDraft;
    const hadQueue = view.pendingInputs.length > 0;
    if (view.title !== data.title || view.draft !== (data.draft || '') ||
      (view.attachments !== data.attachments && (view.attachments.length || data.attachments?.length)) ||
      (view.references !== data.references && (view.references.length || data.references?.length)) ||
      (view.annotations !== data.annotations && (view.annotations.length || data.annotations?.length)) ||
      queue.length !== view.pendingInputs.length ||
      queue.some((input, index) => input !== view.pendingInputs[index])) {
      this.invalidateSearch(data.id);
    }
    view.updateMetadata(data);
    if (hadDraft !== view.hasDraft || hadQueue !== (view.pendingInputs.length > 0)) { this.historyStatusRevision++; }
    if (transcript) { view.updateTranscript(transcript); }
    if (moveToFront) { this.threads = [view].concat(this.threads.filter((item) => item !== view)); }
    else if (familyChanged) { this.threadIndex = new ThreadIndex(this.threads); }
    if (view === this.active) {
      this.draft = view.draft;
      if (this.draftAnnotations.length || view.annotations.length) { this.draftAnnotations = view.annotations; }
      if (transcript && this.searchMessageId && !view.records.some((message) => message.id === this.searchMessageId)) {
        this.clearMessageLocation();
      }
    }
  }
  private projectState(state: SessionState): void {
    this.canNavigate = state.canNavigate === true;
    this.memoryReviewRunning = state.memoryReviewRunning === true;
    const running = state.runningThreadIds || [];
    if (!sameStrings(running, this.runningThreadIds)) { this.runningThreadIds = running; }
    this.phase = state.phase;
    this.ready = state.ready; this.loading = state.phase === 'loading'; this.busy = state.phase !== 'idle';
    this.generating = state.phase === 'running' || state.phase === 'compacting';
    this.acceptingSteering = state.acceptingSteering; this.error = state.error; this.saveError = state.saveError;
    const warnings = state.compatibilityWarnings || [];
    if (!sameStrings(warnings, this.compatibilityWarnings)) { this.compatibilityWarnings = warnings; }
    this.contextStatus = state.contextStatus; this.contextTokens = state.contextTokens;
    this.contextSource = state.contextSource || 'estimate';
    if (this.contextReader === state.readContextItems) { return; }
    const items = state.readContextItems?.() || [];
    this.contextReader = state.readContextItems;
    // A recalculated estimate can still have the same rows. Keep the observed array in that case.
    if (items.length !== this.contextItems.length || items.some((item, index) => {
      const previous = this.contextItems[index];
      return item.id !== previous.id || item.kind !== previous.kind || item.tokens !== previous.tokens ||
        item.messageId !== previous.messageId || item.step !== previous.step || item.name !== previous.name;
    })) { this.contextItems = items; }
  }
  private projectData(data: AppData): void {
    this.projects = data.projects || [];
    this.productivity = data.productivity || defaultProductivity();
    this.config = data.config; this.extensions = data.extensions || defaultExtensions(); this.providerProfiles = data.providerProfiles || [];
    this.threads = data.threads.map((thread) => {
      const view = this.threadIndex.get(thread.id);
      if (view) { view.update(thread); return view; }
      return new ThreadViewModel(thread);
    });
    this.projectSelection(data.activeThreadId);
  }
  private projectSelection(id: string): void {
    const active = this.threadIndex.get(id);
    if (active) {
      if (this.active.id !== active.id) { this.visibleMessageCount = 60; this.historyWindowEnd = 0; this.clearMessageLocation(); }
      this.active = active; this.draft = active.draft;
      this.draftAnnotations = active.annotations;
      this.selectedConfig = this.requireSession().currentConfig;
    }
  }

  refreshModelMetadata(): void {
    if (this.ready) { this.selectedConfig = this.requireSession().currentConfig; }
  }

  get currentConfig(): ModelConfig { return this.ready ? this.selectedConfig : copyModelConfig(this.config, false); }
  get configured(): boolean { return this.currentConfig.configured; }
  get modelChoices(): ModelChoice[] { return availableModels(this.providerProfiles, true); }
  get defaultChatModel(): ModelReference | undefined {
    return this.config.configured ? { providerId: this.config.providerId, modelId: this.config.model } : undefined;
  }
  get chatControlsAvailable(): boolean { return true; }
  modelDisplayName(ref?: ModelReference): string {
    if (!ref) { return ''; }
    return modelAlias(this.providerProfiles.find((item) => item.id === ref.providerId), ref.modelId) || ref.modelId;
  }
  get currentModelLabel(): string {
    const ref = this.active.modelRef;
    if (!ref) { return t('选择模型'); }
    const name = this.providerProfiles.find((item) => item.id === ref.providerId)?.name || t('已删除服务');
    return name + ' · ' + this.modelDisplayName(ref) + (this.configured ? '' : t(' · 不可用'));
  }
  private draftContextEstimate(): DraftContextEstimate {
    const draft = this.draft;
    const sideChat = this.active.sideChat;
    const references = this.active.references;
    const panelContext = this.active.panelContext;
    const annotations = this.active.annotations;
    const attachments = this.active.attachments;
    const skills = this.extensions.skills;
    const cached = this.draftContextCache.estimate;
    if (cached && cached.draft === draft && cached.sideChat === sideChat && cached.skills === skills &&
      cached.references === references && cached.panelContext === panelContext && cached.annotations === annotations &&
      cached.attachments === attachments) {
      return cached;
    }
    const input = chatTurnInput(draft, sideChat, skills);
    const text = input.skill ? expandSkillCommand(input.text, skills)! : input.text;
    const items = draftBreakdown(text, referenceContext(references) + (panelContext || '') + fileAnnotationContext(annotations), attachments);
    const estimate: DraftContextEstimate = { draft: draft, sideChat: sideChat, skills: skills, references: references,
      panelContext: panelContext, annotations: annotations, attachments: attachments,
      items: items, tokens: items.reduce((sum, item) => sum + item.tokens, 0) };
    this.draftContextCache.estimate = estimate;
    return estimate;
  }
  get contextDraft(): ContextTokenItem[] { return this.draftContextEstimate().items; }
  get contextDetails(): ContextTokenItem[] { return this.contextItems.concat(this.contextDraft); }
  get contextUsed(): number { return this.contextTokens + this.draftContextEstimate().tokens; }
  get contextWindow(): number { return contextSettings(this.currentConfig).window; }
  get contextLabel(): string { return t('上下文约 {0} / {1} tokens', [this.contextUsed, this.contextWindow]); }
  get canQueueInput(): boolean {
    return this.canNavigate && !this.active.archived && (this.phase === 'idle' || this.phase === 'running');
  }
  filteredThreads(query: string, archived: boolean): ThreadViewModel[] {
    const search = query.trim().toLocaleLowerCase();
    const cache = search ? this.prepareSearch(search) : this.threadListCache;
    const existing = search ? (cache.archived === archived && cache.revision === this.searchRevision ? cache.results : undefined) :
      cache.lists.get(archived);
    if (existing) { return existing; }
    const results = this.threads.filter((thread) => !thread.sideChat && !thread.subagent && thread.archived === archived &&
      (!search || this.searchHit(thread, cache) !== null))
      .sort((a, b) => compareThreadOrder(a.pinned, a.updatedAt, b.pinned, b.updatedAt));
    if (search) { cache.archived = archived; cache.revision = this.searchRevision; cache.results = results; }
    else { cache.lists.set(archived, results); }
    return results;
  }
  threadSearchMatch(thread: ThreadViewModel, query: string, filter: HistoryFilter = ''): ThreadSearchMatch | undefined {
    const needle = query.trim().toLocaleLowerCase();
    // Filter previews take priority without changing the shared history result.
    const preview = filter === 'draft' ? thread.searchDraft(needle) :
      filter === 'queued' ? thread.searchQueued(needle) : undefined;
    if (preview) { return preview; }
    if (!needle) { return undefined; }
    const cache = this.prepareSearch(needle);
    if (cache.revision !== this.searchRevision) { cache.results = undefined; }
    const hit = this.searchHit(thread, cache);
    if (!hit) { return undefined; }
    if (!hit.titleOnly) { return hit; }
    const match = this.contentMatch(thread, needle) || { messageId: '', excerpt: '' } as ThreadSearchMatch;
    cache.matches.set(thread.id, match);
    return match;
  }
  private prepareSearch(needle: string): ThreadListCache {
    const cache = this.threadListCache;
    if (needle === cache.query) { return cache; }
    if (cache.query && needle.startsWith(cache.query)) {
      // A thread that missed the shorter substring cannot match its extension.
      cache.matches.forEach((hit, id) => { if (hit) { cache.matches.delete(id); } });
    } else { cache.matches.clear(); }
    cache.query = needle;
    cache.results = undefined;
    return cache;
  }
  private searchHit(thread: ThreadViewModel, cache: ThreadListCache): ThreadSearchMatch | null {
    const cached = cache.matches.get(thread.id);
    if (cached !== undefined) { return cached; }
    // Only visible rows need an excerpt when the title already matches.
    const match: ThreadSearchMatch | null = thread.title.toLocaleLowerCase().includes(cache.query) ?
      { messageId: '', excerpt: '', titleOnly: true } : this.contentMatch(thread, cache.query) || null;
    // An unread history can still match. Only definite misses apply to longer queries.
    if (match || thread.historySize === undefined || this.historyMatches.has(cache.query)) {
      cache.matches.set(thread.id, match);
    }
    return match;
  }
  private contentMatch(thread: ThreadViewModel, needle: string): ThreadSearchMatch | undefined {
    const stored = thread.historySize === undefined ? undefined : this.historyMatches.get(needle)?.get(thread.id);
    return stored || searchMessages(thread.records, needle) || thread.searchDraft(needle) || thread.searchQueued(needle);
  }
  private invalidateSearch(threadId?: string): void {
    const cache = this.threadListCache;
    if (!cache.query) { return; }
    if (threadId === undefined) { cache.matches.clear(); }
    else if (!cache.matches.delete(threadId) && !cache.results) { return; }
    cache.results = undefined;
    this.searchRevision++;
  }

  mcpDraft(id: string): Promise<McpDraft> { return this.requireSession().mcpDraft(id); }
  changeMcp(request: McpSettingsCommand, cancellation: Cancellation): Promise<McpSettingsResult> { return this.requireSession().changeMcp(request, cancellation); }
  saveProductivity(value: ProductivityData): Promise<boolean> { return this.requireSession().saveProductivity(value); }
  saveImageGeneration(value?: ImageGenerationConfig): Promise<boolean> { return this.requireSession().saveImageGeneration(value); }
  saveSearch(draft: SearchDraft): Promise<boolean> { return this.requireSession().saveSearch(draft); }
  reviewMemoriesNow(): void { this.requireSession().reviewMemoriesNow(); }
  get latestMemoryReview(): ThreadViewModel | undefined {
    let latest: ThreadViewModel | undefined;
    for (const thread of this.threads) {
      if (!thread.archived && thread.memoryReview && thread.memoryReview.updatedAt > (latest?.memoryReview?.updatedAt || 0)) {
        latest = thread;
      }
    }
    return latest;
  }
  get pendingMemoryCount(): number {
    return this.threads.reduce((total: number, thread: ThreadViewModel) => total + (thread.archived ? 0 : thread.pendingMemoryCount), 0);
  }
  // A fork can retain the original source ids as well as its own private copy.
  // Never infer provenance from content or show another thread's scoped copy.
  sourceMemories(threadId: string, messageId?: string): MemoryEntry[] {
    if (this.active.id !== threadId) { return []; }
    return this.productivity.memories.filter((item) => item.sourceThreadId === threadId && !!item.sourceMessageId &&
      (messageId === undefined || item.sourceMessageId === messageId) &&
      appliesToMemoryScope(item, threadId, this.active.projectId));
  }
  async openMemorySource(memory: MemoryEntry): Promise<void> {
    const threadId = memory.sourceThreadId;
    const messageId = memory.sourceMessageId;
    const thread = this.threadIndex.get(threadId);
    if (!thread || !threadId || !messageId) { throw new Error(t('来源消息已不存在。')); }
    // Check the active version before changing chats. Older versions may have
    // retained a memory whose original turn is no longer on the visible path.
    if (thread.historySize !== undefined) { await this.loadConversationHistory(threadId); }
    if (!thread.records.some((item) => item.id === messageId)) {
      throw new Error(t('当前对话版本中找不到这条来源消息。'));
    }
    if (!await this.selectThread(threadId)) { throw new Error(this.error || t('暂时无法打开来源对话。')); }
    const linked = this.sourceMemories(threadId, messageId).some((item) => item.id === memory.id);
    this.revealMessage(messageId, '', linked ? memory.id : '');
  }
  proposeMemory(messageId: string): Promise<string[]> { return this.requireSession().proposeMemory(messageId); }
  cancelMemoryDraft(): void { this.requireSession().cancelMemoryDraft(); }
  saveMemoryDraft(threadId: string, messageId: string, items: string[], scope: MemoryScope): Promise<number> {
    return this.requireSession().saveMemoryDraft(threadId, messageId, items, scope);
  }
  receiveFromDevice(apply: (snapshot: AppData) => Promise<AppData>): Promise<boolean> {
    return this.requireSession().receiveFromDevice(apply);
  }
  configurationSnapshot(): AppData { return this.requireSession().configurationSnapshot(); }
  exportSnapshot(cancellation?: Cancellation): Promise<AppData> { return this.requireSession().completeSnapshot(cancellation); }
  aiAssistedFile(workspaceId: string, path: string): Promise<boolean> {
    return this.requireSession().aiAssistedFile(workspaceId, path);
  }
  storageIndex(category: string, cancellation?: Cancellation): Promise<StorageIndex> {
    return this.requireSession().storageIndex(category, cancellation);
  }
  async activeSnapshot(): Promise<AppData> {
    const id = this.active.id;
    const session = this.requireSession();
    await session.loadHistory(id);
    if (this.active.id !== id) { throw new Error(t('对话不存在：') + id); }
    return session.activeSnapshot();
  }
  loadConversationHistory(id: string): Promise<void> { return this.requireSession().loadHistory(id); }
  loadEarlierHistory(id: string): Promise<void> { return this.requireSession().loadEarlierHistory(id); }
  loadContextStatistics(id: string): Promise<void> { return this.requireSession().loadContextStatistics(id); }
  get hasDeferredHistories(): boolean { return this.session?.hasDeferredHistories === true; }
  stopHistorySearch(): void {
    this.historyQuery = '';
    this.historySearch?.cancellation.cancel();
    this.historySearch = undefined;
    this.searchingHistories = false;
  }
  searchConversationHistory(query: string): Promise<void> {
    const needle = query.trim().toLocaleLowerCase();
    if (needle && this.historySearch?.query === needle) { return this.historySearch.result; }
    this.stopHistorySearch();
    this.historyQuery = needle;
    if (!needle || !this.hasDeferredHistories || this.historyMatches.has(needle)) { return Promise.resolve(); }
    const cancellation = new Cancellation();
    this.searchingHistories = true;
    const result = this.requireSession().searchDeferredHistories(needle, cancellation).then((matches) => {
      if (cancellation.cancelled) { return; }
      if (this.historyMatches.size >= 8) {
        const oldest = this.historyMatches.keys().next();
        if (!oldest.done) { this.historyMatches.delete(oldest.value); }
      }
      this.historyMatches.set(needle, matches);
      this.invalidateSearch();
    }).catch((error: Error) => {
      if (!cancellation.cancelled) { throw error; }
    }).finally(() => {
      if (this.historySearch?.cancellation === cancellation) { this.historySearch = undefined; this.searchingHistories = false; }
    });
    this.historySearch = { query: needle, cancellation: cancellation, result: result };
    return result;
  }
  get onboardingCandidate(): boolean { return this.requireSession().onboardingCandidate; }
  get startupBackupCandidate(): boolean { return this.requireSession().startupBackupCandidate; }
  attributeUsage(records: RequestUsage[]): RequestUsage[] { return this.requireSession().attributeUsage(records); }
  importSnapshot(data: AppData): Promise<boolean> { return this.requireSession().importSnapshot(data); }
  importDeepSeek(threads: ThreadData[], prepare: (added: ThreadData[]) => Promise<() => Promise<void>>): Promise<number> {
    return this.requireSession().importDeepSeek(threads, prepare);
  }
  setThreadMcp(id: string, enabled: boolean): Promise<boolean> { return this.requireSession().setThreadMcp(id, enabled); }
  setAttachments(items: Attachment[]): Promise<boolean> { return this.requireSession().setAttachments(items); }
  appendDraftAttachment(threadId: string, item: Attachment): Promise<void> { return this.requireSession().appendDraftAttachment(threadId, item); }
  editBrowserAnnotation(threadId: string, id: string, note?: string): Promise<void> {
    return this.requireSession().editBrowserAnnotation(threadId, id, note);
  }
  editFileAnnotation(threadId: string, id: string, comment?: string): Promise<void> {
    return this.requireSession().editFileAnnotation(threadId, id, comment);
  }
  addFileAnnotation(threadId: string, path: string, version: string, target: FileAnnotationTarget, comment: string): Promise<void> {
    return this.requireSession().addFileAnnotation(threadId, path, version, target, comment);
  }
  addFileAnnotations(threadId: string, path: string, version: string, inputs: FileAnnotationInput[]): Promise<void> {
    return this.requireSession().addFileAnnotations(threadId, path, version, inputs);
  }
  referenceThread(id: string): Promise<boolean> { return this.requireSession().referenceThread(id); }
  sideChats(): ThreadViewModel[] { return this.threadIndex.sideChats(this.active.id); }
  createSideChat(parentId: string): Promise<string> { return this.requireSession().createSideChat(parentId); }
  sendSideChat(id: string): Promise<void> { return this.requireSession().sendSideChat(id); }
  stopSideChat(id: string): Promise<void> { return this.requireSession().stop(undefined, id); }
  bringBackSideChat(id: string): Promise<boolean> { return this.requireSession().referenceThread(id, true); }
  sideChatError(id: string): string { return this.requireSession().sideChatError(id); }
  removeThreadReference(id: string): Promise<boolean> { return this.requireSession().removeThreadReference(id); }
  forkThread(messageId: string = ''): Promise<boolean> { return this.requireSession().forkThread(messageId); }
  newThread(projectId: string | undefined = this.active.projectId): Promise<boolean> { return this.requireSession().newThread(projectId || undefined); }
  canSwitchThreadWorkspace(threadId: string): boolean {
    return this.session?.canSwitchThreadWorkspace(threadId) === true;
  }
  switchThreadWorkspace(threadId: string, projectId?: string): Promise<boolean> {
    return this.requireSession().switchThreadWorkspace(threadId, projectId);
  }
  get canNavigateNow(): boolean { return this.session?.canNavigate ?? this.canNavigate; }
  selectThread(id: string, onOpened?: () => void): Promise<boolean> { return this.requireSession().selectThread(id, onOpened); }
  deleteThread(id: string): Promise<boolean> { return this.requireSession().deleteThread(id); }
  deleteThreads(ids: string[]): Promise<boolean> { return this.requireSession().deleteThreads(ids); }
  renameThread(id: string, value: string): Promise<boolean> { return this.requireSession().renameThread(id, value); }
  pinThread(id: string): Promise<boolean> { return this.requireSession().pinThread(id); }
  archiveThread(id: string): Promise<boolean> { return this.requireSession().archiveThread(id); }
  archiveThreads(ids: string[], archived: boolean): Promise<boolean> { return this.requireSession().archiveThreads(ids, archived); }
  selectModel(providerId: string, modelId: string): Promise<boolean> { return this.requireSession().selectModel(providerId, modelId); }
  setReasoningEffort(value: string): Promise<boolean> { return this.requireSession().setReasoningEffort(value); }
  setToolApprovalMode(mode: ToolApprovalMode): Promise<boolean> { return this.requireSession().setToolApprovalMode(mode); }
  deleteProvider(id: string): Promise<boolean> { return this.requireSession().deleteProvider(id); }
  changeSkill(name: string, remove: boolean = false): Promise<boolean> { return this.requireSession().changeSkill(name, remove); }
  get skillHub(): SkillHub { return this.requireSession().skillHub; }
  localSkillFile(archive: string, file: SkillFile, signal: Cancellation): Promise<HubContent> {
    return this.requireSession().localSkillFile(archive, file, signal);
  }
  missingSkillArchives(): Promise<string[]> { return this.requireSession().missingSkillArchives(); }
  installHubSkill(skill: SkillData, previous?: SkillData): Promise<boolean> {
    return this.requireSession().installHubSkill(skill, previous);
  }
  enqueueInput(mode: InputMode): Promise<void> { return this.requireSession().enqueueInput(mode); }
  removePendingInput(id: string, edit: boolean = false): Promise<boolean> { return this.requireSession().removePendingInput(id, edit); }
  compactHistory(): Promise<void> { return this.requireSession().compactHistory(); }
  retrySave(): Promise<void> { return this.requireSession().retrySave(); }
  resumeForm(messageId: string, callId: string): Promise<void> { return this.requireSession().resumeForm(messageId, callId); }

  setDraft(text: string, threadId: string = this.active.id): void {
    if (!this.ready) { return; }
    this.requireSession().setDraft(text, threadId);
    clearTimeout(this.draftTimer);
    this.draftTimer = setTimeout(() => { this.draftTimer = -1; this.requireSession().flushDraft(); }, 800);
  }
  setPanelContext(context: string): void { this.requireSession().setPanelContext(context); }
  async flushDraft(): Promise<void> {
    clearTimeout(this.draftTimer); this.draftTimer = -1;
    if (this.session) { await this.session.flushDraft(); }
  }
  async send(onUpdate: () => void): Promise<void> {
    const threadId = this.active.id; this.outputs.set(threadId, onUpdate);
    try { await this.requireSession().send(); } finally { if (this.outputs.get(threadId) === onUpdate) { this.outputs.delete(threadId); } }
  }
  async resendEditedTurn(threadId: string, id: string, text: string, started: (userMessageId: string) => void, onUpdate: () => void): Promise<void> {
    try {
      await this.requireSession().resendEditedTurn(threadId, id, text, (userMessageId: string) => {
        this.outputs.set(threadId, onUpdate); started(userMessageId);
      });
    } finally { if (this.outputs.get(threadId) === onUpdate) { this.outputs.delete(threadId); } }
  }
  selectTurnVersion(threadId: string, id: string, version: number): Promise<boolean> {
    return this.requireSession().selectTurnVersion(threadId, id, version);
  }
  async regenerateReply(id: string, onUpdate: () => void): Promise<boolean> {
    let threadId = '';
    try {
      return await this.requireSession().regenerateReply(id, (id) => { threadId = id; this.outputs.set(id, onUpdate); });
    } finally { if (this.outputs.get(threadId) === onUpdate) { this.outputs.delete(threadId); } }
  }
  async resumeQueue(onUpdate: () => void): Promise<void> {
    const threadId = this.active.id; this.outputs.set(threadId, onUpdate);
    try { await this.requireSession().resumeQueue(); } finally { if (this.outputs.get(threadId) === onUpdate) { this.outputs.delete(threadId); } }
  }
  interactUi(threadId: string, messageId: string, key: string, values: UiValues, actionId: string): Promise<UiValues> {
    return this.requireSession().interactUi(threadId, messageId, key, values, actionId);
  }
  async stop(): Promise<void> { if (this.session) { await this.session.stop(); } }
  retryPrompt(): void {
    if (!this.requireSession().canMutate) { return; }
    if (this.active.records.length >= 2) { this.requireSession().restoreMessageDraft(this.active.records[this.active.records.length - 2].id); }
  }

  openSettings(): void { this.settings.reset(this.config, this.extensions.webEnabled); }
  private pendingSettingsToggle?: Promise<boolean>;
  async setSettingsToggle(kind: SettingsToggle, value: boolean): Promise<boolean> {
    // The settings categories stay mounted and share one save order.
    const save = async (): Promise<boolean> => {
      const saved = await this.requireSession().setSettingsToggle(kind, value);
      this.settings.error = saved ? '' : this.error || t("设置未保存，请稍后重试。");
      return saved;
    };
    const pending = this.pendingSettingsToggle ? this.pendingSettingsToggle.then(save, save) : save();
    this.pendingSettingsToggle = pending;
    try { return await pending; }
    finally { if (this.pendingSettingsToggle === pending) { this.pendingSettingsToggle = undefined; } }
  }
  saveSystemPrompt(text: string): Promise<boolean> { return this.requireSession().saveSystemPrompt(text); }
  async saveSettings(): Promise<boolean> {
    const saved = await this.requireSession().saveSettings(this.settings.userDocument, this.settings.autoCompact, this.settings.webEnabled);
    // A refused save (session busy) reports no session error; still tell the user it did not stick.
    this.settings.error = saved ? '' : this.error || t("设置未保存，请稍后重试。"); return saved;
  }
  // Returns false when the editor was not reset, so callers must not open it with a stale draft.
  beginProvider(presetId: string = '', profileId: string = ''): boolean {
    if (!this.requireSession().canMutate) { return false; }
    const profile = this.providerProfiles.find((item) => item.id === profileId);
    if (profileId.length > 0 && !profile) { throw new Error(t("模型服务不存在。")); }
    this.providerEditor.reset(profile, this.providerPresets.find((preset) => preset.id === presetId));
    return true;
  }
  async saveProvider(): Promise<boolean> {
    const saved = await this.requireSession().saveProvider(this.providerEditor.snapshot());
    this.providerEditor.error = saved ? '' : this.error;
    if (saved) { this.providerEditor.apiKey = ''; this.providerEditor.balanceApiKey = ''; }
    return saved;
  }
  beginSkill(name: string = ''): boolean {
    if (!this.requireSession().canMutate) { return false; }
    const skill = this.extensions.skills.find((item: SkillData) => item.name === name);
    if (name.length > 0 && !skill) { throw new Error(t("Skill 不存在。")); }
    this.skillEditor.reset(skill);
    return true;
  }
  async saveSkill(): Promise<boolean> {
    if (!this.skillEditor.validate(this.extensions.skills)) { return false; }
    const saved = await this.requireSession().saveSkill(this.skillEditor.originalName, this.skillEditor.document, this.skillEditor.files);
    this.skillEditor.error = saved ? '' : this.error; return saved;
  }
  useSkill(name: string, query: SkillQuery | undefined, onError: (message: string) => void): boolean {
    if (!this.requireSession().canMutate || this.active.archived || !this.extensions.skills.some((skill) => skill.name === name && skill.enabled)) { return false; }
    // The draft may have changed while browsing the market. Never cut a prefix out of a longer mention.
    const current = query ? skillQuery(this.draft, query.start + 1 + query.text.length) : undefined;
    const matched = query && current && current.start === query.start && current.token === query.token ? current : undefined;
    const next = skillDraft(this.draft, name, matched);
    if (next.text.length > MAX_INPUT_TEXT) {
      onError(t('添加技能后会超出输入上限，请将草稿缩短至少 {0} 个字符。', [String(next.text.length - MAX_INPUT_TEXT)]));
      return false;
    }
    this.setDraft(next.text);
    this.pendingSkillFocus = next;
    return true;
  }
  private requireSession(): SessionService {
    if (!this.session) { throw new Error(t("会话服务尚未就绪。")); }
    return this.session;
  }
}
