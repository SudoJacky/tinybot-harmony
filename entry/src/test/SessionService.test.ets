import { describe, expect, it } from '@ohos/hypium';
import { contextSettings } from '../main/ets/model/ContextSettings';
import { DEFAULT_SYSTEM_PROMPT } from '../main/ets/model/SystemPrompt';
import { CONVERSATION_TITLE_PROMPT, sanitizeConversationTitle, titleCharacters } from '../main/ets/model/ConversationTitle';
import { ModelTurn, ToolCall, ToolDefinition } from '../main/ets/model/Agent';
import { AppData, ThreadData, emptyData, parseAppData } from '../main/ets/model/Conversation';
import { ProviderInfo } from '../main/ets/model/Provider';
import { ProviderProfile, modelConfig } from '../main/ets/model/ProviderProfiles';
import { ExtensionSettings, defaultExtensions } from '../main/ets/model/Skills';
import { AgentTools } from '../main/ets/services/AgentLoop';
import { AgentRuntime } from '../main/ets/services/AgentRuntime';
import { Cancellation, RunCancelledError } from '../main/ets/services/Cancellation';
import { CredentialVault, ProviderDraft } from '../main/ets/services/ProfileSettings';
import { SessionEvent, SessionRepository, SessionResources } from '../main/ets/services/SessionContracts';
import { SessionService } from '../main/ets/services/SessionService';
import { Attachment, ProductivityData, defaultProductivity } from '../main/ets/model/Productivity';
import { AttachmentTools } from '../main/ets/services/AttachmentTools';
import { ToolSet } from '../main/ets/services/ToolSet';
import { ModelProvider, ProviderRequest } from '../main/ets/services/providers/Provider';
import { ProviderRegistry } from '../main/ets/services/providers/ProviderRegistry';
import { defaultAssistantOptions } from '../main/ets/model/AssistantOptions';
import { InteractionTools } from '../main/ets/services/InteractionTools';
import { ToolApproval } from '../main/ets/services/ToolApproval';
import { InputForm } from '../main/ets/model/RichArtifacts';
import { MemoryOperation } from '../main/ets/model/MemoryMaintenance';

function runtimeContext(request: ProviderRequest): string {
  const snapshots = request.messages.filter((message) => message.runtimeContext);
  return snapshots.length ? snapshots[snapshots.length - 1].content : '';
}

class Gate {
  private release: () => void = () => {};
  promise: Promise<void> = new Promise<void>((resolve) => { this.release = resolve; });
  open(): void { this.release(); }
}

// Matches ConversationStore's capture-at-call and ordered write semantics, without platform APIs.
class MemoryRepository implements SessionRepository {
  saved: string;
  writes: AppData[] = [];
  beforeSave: (data: AppData) => Promise<void> = async () => {};
  private pending: Promise<void> = Promise.resolve();
  constructor(data: AppData) { this.saved = JSON.stringify(data); }
  async load(): Promise<AppData> { return parseAppData(this.saved); }
  save(data: AppData): Promise<void> {
    const text = JSON.stringify(data);
    const pending = this.pending.catch(() => {}).then(async () => {
      const snapshot = JSON.parse(text) as AppData;
      await this.beforeSave(snapshot);
      this.saved = text; this.writes.push(snapshot);
    });
    this.pending = pending; return pending;
  }
}

class Keys implements CredentialVault {
  values: Map<string, string> = new Map<string, string>();
  removed: string[] = [];
  async read(alias: string): Promise<string> {
    if (alias.length === 0) { return ''; }
    const value = await this.readOptional(alias);
    if (value === undefined) { throw new Error('missing key'); }
    return value;
  }
  async readOptional(alias: string): Promise<string | undefined> { return this.values.get(alias); }
  async write(alias: string, secret: string): Promise<void> { this.values.set(alias, secret); }
  async remove(alias: string): Promise<void> { this.values.delete(alias); this.removed.push(alias); }
}

class ScriptedProvider implements ModelProvider {
  readonly info: ProviderInfo = { id: 'test', name: 'Test', protocol: 'test', defaultBaseUrl: 'https://example.com/v1', defaultModel: 'model' };
  requests: ProviderRequest[] = [];
  respond: (index: number, signal: Cancellation) => Promise<ModelTurn> = async () => reply();
  endpoint(baseUrl: string): string { return baseUrl + '/chat/completions'; }
  async stream(request: ProviderRequest, signal: Cancellation, onText: (text: string) => void): Promise<ModelTurn> {
    const index = this.requests.length; this.requests.push(request);
    const answer = await this.respond(index, signal); signal.check();
    onText(answer.content); return answer;
  }
}

class EmptyTools implements AgentTools {
  definitions(): ToolDefinition[] { return []; }
  async execute(_call: ToolCall, cancellation: Cancellation): Promise<string> { cancellation.check(); return 'ok'; }
}
class Resources implements SessionResources {
  // Each simulated process needs a distinct ID namespace, including after a restart.
  private static nextInstance: number = 0;
  private readonly idPrefix: string = 'id-' + ++Resources.nextInstance + '-';
  authorizeGeneration?: () => Promise<void>;
  agentTools: AgentTools = new EmptyTools();
  ids: number = 100;
  workspaces: string[] = [];
  errors: string[] = [];
  createId(): string { return this.idPrefix + ++this.ids; }
  async ensureWorkspace(id: string): Promise<void> { this.workspaces.push(id); }
  tools(_id: string, _extensions: ExtensionSettings, _selected: string, _productivity?: ProductivityData, attachments: Attachment[] = []): AgentTools {
    return new ToolSet([this.agentTools, new AttachmentTools(attachments)]);
  }
  configureProviders(_profiles: ProviderProfile[]): void {}
  reportError(_event: string, error: Error | string): void { this.errors.push(typeof error === 'string' ? error : error.message); }
}
class Fixture {
  repository: MemoryRepository;
  keys: Keys = new Keys();
  provider: ScriptedProvider = new ScriptedProvider();
  resources: Resources = new Resources();
  session: SessionService;
  constructor(data: AppData = seed()) {
    this.repository = new MemoryRepository(data);
    const registry = new ProviderRegistry(); registry.register(this.provider);
    this.session = new SessionService(this.repository, new AgentRuntime(registry, this.keys), this.keys, this.resources);
  }
}
function reply(content: string = 'done'): ModelTurn { return { content: content, toolCalls: [] }; }
function seed(): AppData {
  const data = emptyData();
  // Most session tests isolate the main turn; memory-specific tests enable extraction separately.
  data.productivity = defaultProductivity(); data.productivity.options = defaultAssistantOptions();
  data.productivity.options.autoMemory = false;
  const profile: ProviderProfile = { id: 'test', name: 'Test', protocol: 'chat-completions', baseUrl: 'https://example.com/v1',
    credentialAlias: '', noApiKey: true, enabled: true, models: ['model'], contextWindow: 32768 };
  data.providerProfiles = [profile]; data.extensions = defaultExtensions();
  data.config = modelConfig([profile], { providerId: 'test', modelId: 'model' }, data.config);
  data.threads = [{ id: 'thread-1', title: 'Test', updatedAt: 1, messages: [], draft: '',
    modelRef: { providerId: 'test', modelId: 'model' }, pendingInputs: [], queuePaused: false }];
  data.activeThreadId = 'thread-1'; return data;
}
function active(data: AppData): ThreadData {
  const thread = data.threads.find((item) => item.id === data.activeThreadId);
  if (!thread) { throw new Error('missing fixture thread'); } return thread;
}
function providerDraft(): ProviderDraft {
  return { id: 'test', name: 'Edited', protocol: 'chat-completions', baseUrl: 'https://example.com/v1', apiKey: '',
    noApiKey: true, enabled: true, models: 'model', contextWindow: '32768' };
}
function historySeed(): AppData {
  const data = seed();
  for (let i = 0; i < 4; i++) {
    data.threads[0].messages.push({ id: 'user-' + i, role: 'user', content: 'historical input '.repeat(50), status: 'complete', error: '' });
    data.threads[0].messages.push({ id: 'answer-' + i, role: 'assistant', content: 'historical answer '.repeat(50), status: 'complete', error: '' });
  }
  return data;
}

function titleSeed(): AppData {
  const data = seed(); data.threads[0].title = '新对话'; return data;
}
function batchSeed(): AppData {
  const data = seed();
  data.projects = [{ id: 'project', name: 'Project', instructions: '', workspaceId: 'project-workspace', createdAt: 1, updatedAt: 1 }];
  data.threads = ['thread-1', 'selected', 'ordinary', 'remaining', 'archived'].map((id, index): ThreadData => ({
    id: id, title: id, updatedAt: index + 1, messages: [], draft: 'draft-' + id,
    projectId: id === 'ordinary' ? undefined : 'project', archived: id === 'archived',
    modelRef: { providerId: 'test', modelId: 'model' }
  }));
  return data;
}
function isTitleRequest(request: ProviderRequest): boolean {
  return request.messages[0]?.content === CONVERSATION_TITLE_PROMPT;
}
// All fixture IO is promise-based; drain detached auxiliary work without wall-clock sleeps.
async function settleTitles(): Promise<void> {
  for (let i = 0; i < 100; i++) { await Promise.resolve(); }
}

export default function sessionServiceTests(): void {
  describe('SessionService', () => {
    it('batchArchivesAndRestoresInOneCommitWithASameProjectReplacement', 0, async () => {
      const f = new Fixture(batchSeed()); await f.session.initialize();
      const writes = f.repository.writes.length;
      expect(await f.session.archiveThreads(['thread-1', 'selected', 'selected'], true)).assertTrue();
      const archived = await f.repository.load();
      expect(archived.activeThreadId).assertEqual('remaining');
      expect(archived.threads.filter((thread) => thread.archived).length).assertEqual(3);
      expect(archived.threads.find((thread) => thread.id === 'thread-1')?.draft).assertEqual('draft-thread-1');
      expect(f.repository.writes.length).assertEqual(writes + 1);
      expect(await f.session.archiveThreads(['thread-1', 'selected'], true)).assertTrue();
      expect(f.session.snapshot().threads.find((thread) => thread.id === 'selected')?.archived).assertTrue();
      expect(await f.session.archiveThreads(['thread-1', 'selected'], false)).assertTrue();
      expect(f.session.snapshot().activeThreadId).assertEqual('remaining');
      expect(f.session.snapshot().threads.filter((thread) => thread.archived).length).assertEqual(1);
      expect((await f.repository.load()).threads.filter((thread) => thread.archived).length).assertEqual(1);
    });

    it('batchDeletesSelectedChatsWithoutChoosingAnotherSelectedOrArchivedChat', 0, async () => {
      const f = new Fixture(batchSeed()); await f.session.initialize();
      const writes = f.repository.writes.length;
      expect(await f.session.deleteThreads(['thread-1', 'selected', 'selected'])).assertTrue();
      const saved = await f.repository.load();
      expect(saved.activeThreadId).assertEqual('remaining');
      expect(saved.threads.length).assertEqual(3);
      expect(saved.threads.some((thread) => ['thread-1', 'selected'].includes(thread.id))).assertFalse();
      expect(active(saved).projectId).assertEqual('project');
      expect(active(saved).draft).assertEqual('draft-remaining');
      expect(f.repository.writes.length).assertEqual(writes + 1);
    });

    it('batchCreatesOnlyOneReplacementWhenAllChatsAreSelected', 0, async () => {
      for (const remove of [false, true]) {
        const f = new Fixture(batchSeed()); await f.session.initialize();
        const ids = f.session.snapshot().threads.map((thread) => thread.id);
        const nextId = f.resources.ids;
        expect(remove ? await f.session.deleteThreads(ids) : await f.session.archiveThreads(ids, true)).assertTrue();
        const saved = await f.repository.load();
        expect(ids.includes(saved.activeThreadId)).assertFalse();
        expect(f.resources.ids).assertEqual(nextId + 1);
        expect(active(saved).archived === true).assertFalse();
        expect(saved.threads.length).assertEqual(remove ? 1 : ids.length + 1);
        expect(saved.threads.filter((thread) => !thread.archived).length).assertEqual(1);
      }
    });

    it('batchKeepsStateAndPendingTeamSelectionsWhenSavingFails', 0, async () => {
      for (const remove of [false, true]) {
        const f = new Fixture(batchSeed()); await f.session.initialize();
        let publishedTeam = false;
        f.session.subscribe((event: SessionEvent) => {
          if (event.data) { publishedTeam = active(event.data).teamEnabled === true; }
          if (event.thread?.id === 'thread-1') { publishedTeam = event.thread.teamEnabled === true; }
        });
        await f.session.setTeamEnabled(true);
        const before = JSON.stringify(f.session.snapshot()); const saved = f.repository.saved;
        f.repository.beforeSave = async () => { throw new Error('batch disk failure'); };
        expect(remove ? await f.session.deleteThreads(['thread-1', 'selected']) :
          await f.session.archiveThreads(['thread-1', 'selected'], true)).assertFalse();
        expect(JSON.stringify(f.session.snapshot())).assertEqual(before);
        expect(f.repository.saved).assertEqual(saved);
        expect(f.session.state.error.includes('batch disk failure')).assertTrue();
        expect(f.resources.errors.some((error) => error.includes('batch disk failure'))).assertTrue();
        expect(publishedTeam).assertTrue();
      }
    });

    it('batchValidatesAllIdsBeforeChangingAnythingAndRejectsEmptySelections', 0, async () => {
      const f = new Fixture(batchSeed()); await f.session.initialize();
      const before = JSON.stringify(f.session.snapshot()); const writes = f.repository.writes.length;
      const workspaces = f.resources.workspaces.length;
      expect(await f.session.deleteThreads(['thread-1', 'missing'])).assertFalse();
      expect(await f.session.archiveThreads(['thread-1', 'missing'], true)).assertFalse();
      expect(await f.session.deleteThreads([])).assertFalse();
      expect(await f.session.archiveThreads([], true)).assertFalse();
      expect(JSON.stringify(f.session.snapshot())).assertEqual(before);
      expect(f.repository.writes.length).assertEqual(writes);
      expect(f.resources.workspaces.length).assertEqual(workspaces);
    });

    it('batchRejectsConcurrentMutationsAndPreservesTypingDuringCommit', 0, async () => {
      const f = new Fixture(batchSeed()); await f.session.initialize();
      const entered = new Gate(); const release = new Gate(); let blocked = false;
      f.repository.beforeSave = async () => { if (!blocked) { blocked = true; entered.open(); await release.promise; } };
      const saving = f.session.archiveThreads(['selected'], true); await entered.promise;
      expect(await f.session.deleteThreads(['ordinary'])).assertFalse();
      expect(await f.session.archiveThreads(['remaining'], true)).assertFalse();
      f.session.setDraft('typed during batch'); release.open(); expect(await saving).assertTrue();
      const saved = await f.repository.load();
      expect(active(saved).draft).assertEqual('typed during batch');
      expect(saved.threads.some((thread) => thread.id === 'ordinary')).assertTrue();
      expect(saved.threads.find((thread) => thread.id === 'remaining')?.archived === true).assertFalse();
    });

    it('reusesUntouchedActiveChatWithoutWritingOrCreatingWorkspaces', 0, async () => {
      const f = new Fixture(titleSeed()); await f.session.initialize();
      await f.session.setTeamEnabled(true); await f.session.setReasoningEffort('high');
      const before = f.session.snapshot(); const writes = f.repository.writes.length;
      const workspaces = f.resources.workspaces.length; const ids = f.resources.ids;
      for (let i = 0; i < 10; i++) { expect(await f.session.newThread()).assertTrue(); }
      expect(JSON.stringify(f.session.snapshot())).assertEqual(JSON.stringify(before));
      expect(f.repository.writes.length).assertEqual(writes);
      expect(f.resources.workspaces.length).assertEqual(workspaces); expect(f.resources.ids).assertEqual(ids);
      expect(f.session.currentConfig.reasoning).assertEqual('high');
      f.session.setDraft('Keep team choice'); await f.session.send();
      expect(active(f.session.snapshot()).teamEnabled).assertTrue();
    });
    it('newChatPreservesPreparedInputAndNamedOrArchivedChats', 0, async () => {
      const candidates: ThreadData[] = [];
      for (let index = 0; index < 10; index++) { candidates.push(titleSeed().threads[0]); }
      candidates[0].draft = 'unsent draft';
      candidates[1].draft = ' ';
      candidates[2].attachments = [{ id: 'file', name: 'note.txt', mime: 'text/plain', path: 'file.txt', size: 3, text: 'abc' }];
      candidates[3].references = [{ threadId: 'source', title: 'Reference', content: 'Context', capturedAt: 1, truncated: false }];
      candidates[4].pendingInputs = [{ id: 'queued', mode: 'followUp', text: 'Later' }];
      candidates[5].title = 'Named'; candidates[5].titleEdited = true;
      candidates[6].pinned = true;
      candidates[7].archived = true;
      candidates[8].parentThreadId = 'source';
      candidates[9].messages = [
        { id: 'm', role: 'user', content: 'sent', status: 'complete', error: '' },
        { id: 'a', role: 'assistant', content: 'reply', status: 'complete', error: '' }];
      for (const thread of candidates) {
        const data = seed(); data.threads = [thread]; const f = new Fixture(data); await f.session.initialize();
        if (!f.session.state.ready) { throw new Error(f.session.state.error); }
        const original = JSON.stringify(f.session.snapshot().threads.find((item) => item.id === thread.id));
        expect(await f.session.newThread()).assertTrue();
        expect(f.session.snapshot().activeThreadId === thread.id).assertFalse();
        expect(JSON.stringify(f.session.snapshot().threads.find((item) => item.id === thread.id))).assertEqual(original);
        const count = f.session.snapshot().threads.length;
        expect(await f.session.newThread()).assertTrue(); expect(f.session.snapshot().threads.length).assertEqual(count);
      }
    });
    it('newChatReusesOnlyTheRequestedProjectAndSerializesRapidClicks', 0, async () => {
      const f = new Fixture(); await f.session.initialize(); await f.session.saveProject('Project', '');
      const project = f.session.snapshot().projects![0]; const first = f.session.snapshot().activeThreadId;
      expect(await f.session.newThread(project.id)).assertTrue(); expect(f.session.snapshot().activeThreadId).assertEqual(first);
      const entered = new Gate(); const release = new Gate();
      f.repository.beforeSave = async () => { entered.open(); await release.promise; };
      const creating = f.session.newThread(); await entered.promise;
      expect(await f.session.newThread()).assertFalse();
      release.open(); expect(await creating).assertTrue();
      expect(active(f.session.snapshot()).projectId === undefined).assertTrue();
      const count = f.session.snapshot().threads.length;
      expect(await f.session.newThread()).assertTrue(); expect(f.session.snapshot().threads.length).assertEqual(count);
      expect(await f.session.newThread(project.id)).assertTrue();
      expect(active(f.session.snapshot()).projectId).assertEqual(project.id);
      expect(f.provider.requests.length).assertEqual(0);
    });
    it('sharesProjectInstructionsAcrossFreshSessionsWithoutLeakingOtherHistory', 0, async () => {
      const f = new Fixture(); await f.session.initialize();
      expect(await f.session.saveProject('Calculator', 'Use integer cents.')).assertTrue();
      const project = f.session.snapshot().projects![0];
      const firstId = f.session.snapshot().activeThreadId;
      f.session.setDraft('Unique task from session A'); await f.session.send(); await settleTitles();
      expect(runtimeContext(f.provider.requests.filter((request) => !isTitleRequest(request))[0]).includes('Use integer cents.')).assertTrue();
      expect(await f.session.newThread(project.id)).assertTrue();
      f.session.setDraft('Task B'); await f.session.send(); await settleTitles();
      const requests = f.provider.requests.filter((request) => !isTitleRequest(request));
      expect(runtimeContext(requests[requests.length - 1]).includes('Use integer cents.')).assertTrue();
      expect(JSON.stringify(requests[requests.length - 1].messages).includes('Unique task from session A')).assertFalse();
      expect(await f.session.saveProject('Calculator', 'Use decimal strings.', project.id)).assertTrue();
      expect(await f.session.selectThread(firstId)).assertTrue();
      f.session.setDraft('Continue A'); await f.session.send(); await settleTitles();
      const updated = f.provider.requests.filter((request) => !isTitleRequest(request));
      expect(runtimeContext(updated[updated.length - 1]).includes('Use decimal strings.')).assertTrue();
      expect(runtimeContext(updated[updated.length - 1]).includes('Use integer cents.')).assertFalse();
      expect(await f.session.selectThread('thread-1')).assertTrue();
      f.session.setDraft('Standalone'); await f.session.send(); await settleTitles();
      const ordinary = f.provider.requests.filter((request) => !isTitleRequest(request));
      expect(runtimeContext(ordinary[ordinary.length - 1]).includes('Use decimal strings.')).assertFalse();
    });
    it('regeneratesInTheSameProjectConversationAndPreservesTheOriginalReply', 0, async () => {
      const f = new Fixture(); await f.session.initialize();
      expect(await f.session.saveProject('Project', 'Project rule')).assertTrue();
      f.session.setDraft('Original question'); await f.session.send(); await settleTitles();
      const original = active(f.session.snapshot());
      const count = f.session.snapshot().threads.length;
      expect(await f.session.regenerateReply(original.messages[1].id)).assertTrue(); await settleTitles();
      const data = f.session.snapshot(); const current = active(data);
      expect(current.id).assertEqual(original.id); expect(current.projectId).assertEqual(original.projectId);
      expect(data.threads.length).assertEqual(count); expect(current.messages[0].id).assertEqual(original.messages[0].id);
      expect(JSON.stringify(current.messages[0].replyVersions?.others[0].messages[0])).assertEqual(JSON.stringify(original.messages[1]));
      const requests = f.provider.requests.filter((request) => !isTitleRequest(request));
      const prompt = runtimeContext(requests[requests.length - 1]);
      expect(prompt.includes('共享工作区')).assertTrue();
      expect(prompt.includes('独立的新工作区')).assertFalse();
    });
    it('addsGlobalUserDocumentToRequestsAndClearsItWithoutChangingSystemRules', 0, async () => {
      const f = new Fixture(); await f.session.initialize();
      const document = '# About me\nCall me Lin.\n\n# Preferences\nKeep it concise.';
      expect(await f.session.saveSettings(document, true, false)).assertTrue();
      expect((await f.repository.load()).config.userDocument).assertEqual(document);
      expect(f.session.currentConfig.userDocument).assertEqual(document);
      f.session.setDraft('hello'); await f.session.send();
      const first = f.provider.requests[0].messages[0].content;
      expect(first.startsWith('<identity>\n' + DEFAULT_SYSTEM_PROMPT + '\n</identity>')).assertTrue();
      expect(first.includes(JSON.stringify(document))).assertTrue();
      await f.session.newThread();
      expect(f.session.currentConfig.userDocument).assertEqual(document);
      f.session.setDraft('hello again'); await f.session.send(); await settleTitles();
      const chats = f.provider.requests.filter((request) => !isTitleRequest(request));
      expect(chats[1].messages[0].content.includes(JSON.stringify(document))).assertTrue();
      expect(await f.session.saveSettings('', true, false)).assertTrue();
      f.session.setDraft('without preferences'); await f.session.send();
      const cleared = f.provider.requests.filter((request) => !isTitleRequest(request));
      expect(cleared[2].messages[0].content.startsWith('<identity>\n' + DEFAULT_SYSTEM_PROMPT + '\n</identity>')).assertTrue();
      expect(cleared[2].messages[0].content.includes('# USER.md')).assertFalse();
      expect((await f.repository.load()).config.userDocument).assertEqual('');
    });
    it('keepsSavedUserDocumentWhenSavingItsReplacementFails', 0, async () => {
      const f = new Fixture(); await f.session.initialize();
      expect(await f.session.saveSettings('original preferences', true, false)).assertTrue();
      f.repository.beforeSave = async () => { throw new Error('disk full'); };
      expect(await f.session.saveSettings('unsaved replacement', true, false)).assertFalse();
      expect(f.session.snapshot().config.userDocument).assertEqual('original preferences');
      expect((await f.repository.load()).config.userDocument).assertEqual('original preferences');
      expect(f.session.snapshot().config.systemPrompt).assertEqual(DEFAULT_SYSTEM_PROMPT);
    });
    it('restoresBackupPreferencesWithoutOverwritingAnExistingDocument', 0, async () => {
      const f = new Fixture(); await f.session.initialize();
      const imported = emptyData(); imported.config.userDocument = '# Restored preferences';
      imported.productivity = { memories: [], templates: [], servers: [] };
      expect(await f.session.importSnapshot(imported)).assertTrue();
      expect((await f.repository.load()).config.userDocument).assertEqual('# Restored preferences');
      imported.config.userDocument = 'different backup';
      expect(await f.session.importSnapshot(imported)).assertTrue();
      expect((await f.repository.load()).config.userDocument).assertEqual('# Restored preferences');
    });
    it('restoresUsingLocalServicesAndCredentialsWithoutOverwritingSettings', 0, async () => {
      const data = seed(); const profile = (data.providerProfiles as ProviderProfile[])[0];
      profile.noApiKey = false; profile.credentialAlias = 'local-key'; data.config.credentialAlias = 'local-key';
      data.config.userDocument = 'local preferences';
      data.productivity = defaultProductivity(); data.productivity.options = defaultAssistantOptions();
      data.productivity.options.autoMemory = false;
      data.productivity.servers = [{ id: 'local-mcp', name: 'Local MCP', url: 'https://mcp.example.com/api',
        enabled: true, credentialAlias: 'local-token', authType: 'oauth' }];
      const f = new Fixture(data); f.keys.values.set('local-key', 'local-secret'); f.keys.values.set('local-token', 'token-secret');
      await f.session.initialize(); const before = f.session.snapshot();
      const imported = seed(); imported.config.userDocument = 'backup preferences';
      imported.providerProfiles = [{ id: 'remote', name: 'Backup provider', protocol: profile.protocol, baseUrl: profile.baseUrl + '/',
        credentialAlias: '', noApiKey: true, enabled: false, models: ['model'] }];
      imported.threads[0].id = 'restored'; imported.threads[0].modelRef = { providerId: 'remote', modelId: 'model' };
      imported.threads[0].disabledMcpIds = ['remote-mcp'];
      imported.threads[0].messages = [{ id: 'old-question', role: 'user', content: 'saved question', status: 'complete', error: '' },
        { id: 'old-message', role: 'assistant', content: 'saved answer', status: 'complete', error: '',
        modelRef: { providerId: 'remote', modelId: 'model' } }];
      imported.productivity = { memories: [], templates: [], servers: [{ id: 'remote-mcp', name: 'Backup MCP',
        url: 'https://mcp.example.com/api', enabled: false, credentialAlias: '' }] };
      const originalImport = JSON.stringify(imported);
      expect(await f.session.importSnapshot(imported)).assertTrue();
      const saved = await f.repository.load();
      expect(JSON.stringify(saved.providerProfiles)).assertEqual(JSON.stringify(before.providerProfiles));
      expect(JSON.stringify(saved.config)).assertEqual(JSON.stringify(before.config));
      expect(JSON.stringify(saved.productivity)).assertEqual(JSON.stringify(before.productivity));
      expect(saved.activeThreadId).assertEqual(before.activeThreadId);
      const restored = saved.threads.find((thread) => thread.id === 'restored') as ThreadData;
      expect(restored.modelRef?.providerId).assertEqual('test');
      expect(restored.messages[1].modelRef?.providerId).assertEqual('test');
      expect(restored.disabledMcpIds?.[0]).assertEqual('local-mcp');
      expect(JSON.stringify(imported)).assertEqual(originalImport);
      expect(await f.session.selectThread('restored')).assertTrue();
      f.session.setDraft('continue restored conversation'); await f.session.send();
      expect(f.provider.requests[0].apiKey).assertEqual('local-secret');
      expect(f.keys.values.get('local-token')).assertEqual('token-secret'); expect(f.keys.removed.length).assertEqual(0);
    });
    it('doesNotGuessBetweenAccountsAndDoesNotReuseCredentialsForChangedEndpoints', 0, async () => {
      for (const changedEndpoint of [false, true]) {
        const data = seed(); const profiles = data.providerProfiles as ProviderProfile[];
        profiles[0].credentialAlias = 'existing-key'; profiles[0].noApiKey = false;
        profiles.push({ id: 'second', name: 'Second account', protocol: profiles[0].protocol, baseUrl: profiles[0].baseUrl,
          enabled: true, noApiKey: false, credentialAlias: 'second-key', models: ['model'] });
        const f = new Fixture(data); await f.session.initialize(); const before = JSON.stringify(f.session.snapshot().providerProfiles);
        const imported = historySeed(); const profile = (imported.providerProfiles as ProviderProfile[])[0];
        profile.id = changedEndpoint ? 'test' : 'unknown-account';
        if (changedEndpoint) { profile.baseUrl = 'https://different.example.com/v1'; }
        imported.threads[0].id = 'restored'; imported.threads[0].modelRef = { providerId: profile.id, modelId: 'model' };
        imported.productivity = { memories: [], templates: [], servers: [] };
        expect(await f.session.importSnapshot(imported)).assertTrue();
        const saved = f.session.snapshot(); const all = saved.providerProfiles as ProviderProfile[];
        expect(all.length).assertEqual(3); expect(JSON.stringify(all.slice(0, 2))).assertEqual(before);
        expect(all[2].enabled).assertFalse(); expect(all[2].credentialAlias).assertEqual('');
        expect(all[2].id === profile.id).assertEqual(!changedEndpoint);
        expect(saved.threads[1].modelRef?.providerId).assertEqual(all[2].id);
      }
    });
    it('prefersTheOriginalServiceIdAndLeavesLocalDataIntactWhenRestoreSaveFails', 0, async () => {
      const data = seed(); const profiles = data.providerProfiles as ProviderProfile[];
      profiles.push({ id: 'second', name: 'Second account', protocol: profiles[0].protocol, baseUrl: profiles[0].baseUrl,
        enabled: true, noApiKey: false, credentialAlias: 'second-key', models: ['model'] });
      const f = new Fixture(data); f.keys.values.set('second-key', 'preserved'); await f.session.initialize();
      const imported = seed(); imported.threads[0].id = 'restored'; imported.productivity = { memories: [], templates: [], servers: [] };
      const before = JSON.stringify(f.session.snapshot());
      f.repository.beforeSave = async () => { throw new Error('disk full'); };
      expect(await f.session.importSnapshot(imported)).assertFalse();
      expect(JSON.stringify(f.session.snapshot())).assertEqual(before); expect(f.keys.values.get('second-key')).assertEqual('preserved');
      f.repository.beforeSave = async () => {};
      expect(await f.session.importSnapshot(imported)).assertTrue();
      expect(f.session.snapshot().providerProfiles?.length).assertEqual(2);
      expect(f.session.snapshot().threads[1].modelRef?.providerId).assertEqual('test');
    });
    it('normalizesShortTitlesWithoutSplittingUnicodeCharacters', 0, () => {
      expect(sanitizeConversationTitle('  \n **"简短会话标题。"**\nexplanation')).assertEqual('简短会话标题');
      expect(sanitizeConversationTitle('  Fix   login\t failures! ')).assertEqual('Fix login failures');
      expect(sanitizeConversationTitle('***。***')).assertEqual('');
      expect(sanitizeConversationTitle('😀'.repeat(40))).assertEqual('😀'.repeat(28));
      expect(titleCharacters('😀abc', 2)).assertEqual('😀a');
    });
    it('generatesOneDurableTitleUsingTheFirstTurnsModelWithoutBlockingChat', 0, async () => {
      const data = titleSeed(); data.config.reasoning = 'high';
      const f = new Fixture(data); await f.session.initialize();
      const release = new Gate(); const entered = new Gate();
      f.provider.respond = async (index) => {
        if (!isTitleRequest(f.provider.requests[index])) { return reply('normal answer'); }
        expect(active(await f.repository.load()).messages[0].content).assertEqual('帮我排查登录失败的原因');
        entered.open(); await release.promise; return reply('**登录故障排查。**');
      };
      f.session.setDraft('帮我排查登录失败的原因'); await f.session.send(); await entered.promise;
      expect(f.session.state.phase).assertEqual('idle');
      expect(active(f.session.snapshot()).messages[1].content).assertEqual('normal answer');
      expect(active(f.session.snapshot()).title).assertEqual('帮我排查登录失败的原因');
      release.open(); await settleTitles();
      const saved = active(await f.repository.load());
      expect(saved.title).assertEqual('登录故障排查'); expect(saved.messages.length).assertEqual(2);
      expect(saved.titleEdited === true).assertFalse();
      const request = f.provider.requests.find((item) => isTitleRequest(item));
      const conversation = f.provider.requests.find((item) => !isTitleRequest(item));
      expect(request?.usageOrigin?.purpose).assertEqual('title');
      expect(conversation?.usageOrigin?.purpose).assertEqual('conversation');
      expect(request?.usageOrigin?.threadId).assertEqual(saved.id);
      expect(request?.usageOrigin?.turnId).assertEqual(saved.messages[0].id);
      expect(conversation?.usageOrigin?.turnId).assertEqual(saved.messages[0].id);
      expect(request?.model).assertEqual('model'); expect(request?.reasoning).assertEqual('high');
      expect(request?.tools.length).assertEqual(0); expect(request?.messages.length).assertEqual(2);
      expect(request?.maxOutputTokens === undefined).assertTrue();
      f.session.setDraft('继续'); await f.session.send();
      expect(f.provider.requests.filter((item) => isTitleRequest(item)).length).assertEqual(1);
      const restored = new Fixture(await f.repository.load()); await restored.session.initialize();
      expect(active(restored.session.snapshot()).title).assertEqual('登录故障排查');
    });
    it('usesDedicatedTitleModelWithoutChangingTheConversationModel', 0, async () => {
      const data = titleSeed();
      data.providerProfiles![0].models.push('title-model');
      const f = new Fixture(data); await f.session.initialize();
      const productivity = f.session.snapshot().productivity!;
      productivity.options!.title = { providerId: 'test', modelId: 'title-model' };
      expect(await f.session.saveProductivity(productivity)).assertTrue();
      f.provider.respond = async (index) => reply(isTitleRequest(f.provider.requests[index]) ? 'Generated title' : 'Main answer');
      f.session.setDraft('First input'); await f.session.send(); await settleTitles();
      expect(f.provider.requests.find((item) => isTitleRequest(item))?.model).assertEqual('title-model');
      expect(f.provider.requests.find((item) => !isTitleRequest(item))?.model).assertEqual('model');
      const saved = await f.repository.load();
      expect(active(saved).title).assertEqual('Generated title');
      expect(active(saved).messages[1].modelRef?.modelId).assertEqual('model');
      expect(saved.productivity?.options?.title?.modelId).assertEqual('title-model');
    });
    it('keepsForegroundModelRunningWhenTitleGenerationFails', 0, async () => {
      const f = new Fixture(titleSeed()); await f.session.initialize();
      const release = new Gate(); const entered = new Gate();
      f.provider.respond = async (index) => {
        if (isTitleRequest(f.provider.requests[index])) { throw new Error('title offline'); }
        entered.open(); await release.promise; return reply('answer survived');
      };
      f.session.setDraft('hello'); const sending = f.session.send(); await entered.promise; await settleTitles();
      expect(f.session.state.phase).assertEqual('running'); expect(f.session.state.error).assertEqual('');
      release.open(); await sending; await settleTitles();
      expect(active(f.session.snapshot()).title).assertEqual('hello');
      expect(active(f.session.snapshot()).messages[1].status).assertEqual('complete');
      expect(f.resources.errors.some((item) => item.includes('title offline'))).assertTrue();
    });
    it('discardsLateTitlesAfterManualRenameArchiveOrDeletion', 0, async () => {
      for (const action of ['rename', 'archive', 'delete']) {
        const f = new Fixture(titleSeed()); await f.session.initialize(); const release = new Gate();
        f.provider.respond = async (index) => {
          if (!isTitleRequest(f.provider.requests[index])) { return reply(); }
          await release.promise; return reply('late title');
        };
        f.session.setDraft('hello'); await f.session.send();
        if (action === 'rename') { await f.session.renameThread('thread-1', 'Manual'); }
        if (action === 'archive') { await f.session.archiveThread('thread-1'); }
        if (action === 'delete') { await f.session.deleteThread('thread-1'); }
        release.open(); await settleTitles();
        const thread = (await f.repository.load()).threads.find((item) => item.id === 'thread-1');
        expect(thread?.title === 'late title').assertFalse();
        if (action === 'rename') { expect(thread?.title).assertEqual('Manual'); }
        if (action === 'delete') { expect(thread === undefined).assertTrue(); }
      }
    });
    it('mergesLateTitlesAfterSettingsCommitsAndPreservesTypingDuringTitleSave', 0, async () => {
      const f = new Fixture(titleSeed()); await f.session.initialize(); const release = new Gate();
      f.provider.respond = async (index) => {
        if (!isTitleRequest(f.provider.requests[index])) { return reply(); }
        await release.promise; return reply('generated title');
      };
      f.session.setDraft('hello'); await f.session.send();
      const enteredSettings = new Gate(); const releaseSettings = new Gate();
      const enteredTitle = new Gate(); const releaseTitle = new Gate(); let blockedSettings = false;
      f.repository.beforeSave = async (snapshot) => {
        if (!blockedSettings) { blockedSettings = true; enteredSettings.open(); await releaseSettings.promise; }
        else if (active(snapshot).title === 'generated title') { enteredTitle.open(); await releaseTitle.promise; }
      };
      const saving = f.session.saveSettings('new instructions', false, false); await enteredSettings.promise;
      release.open(); await settleTitles();
      expect(active(f.session.snapshot()).title).assertEqual('hello');
      releaseSettings.open(); expect(await saving).assertTrue(); await enteredTitle.promise;
      f.session.setDraft('typed during title save'); releaseTitle.open(); await settleTitles();
      const saved = await f.repository.load();
      expect(saved.config.userDocument).assertEqual('new instructions');
      expect(active(saved).title).assertEqual('generated title');
      expect(active(saved).draft).assertEqual('typed during title save');
    });
    it('keepsFallbackAndChatUsableWhenGeneratedTitleCannotBeSaved', 0, async () => {
      const f = new Fixture(titleSeed()); await f.session.initialize(); const release = new Gate();
      f.provider.respond = async (index) => {
        if (!isTitleRequest(f.provider.requests[index])) { return reply(); }
        await release.promise; return reply('generated title');
      };
      f.session.setDraft('hello'); await f.session.send();
      f.repository.beforeSave = async (snapshot) => {
        if (active(snapshot).title === 'generated title') { throw new Error('title disk failure'); }
      };
      release.open(); await settleTitles();
      expect(active(f.session.snapshot()).title).assertEqual('hello');
      expect(active(await f.repository.load()).title).assertEqual('hello');
      expect(f.session.canMutate).assertTrue(); expect(f.session.state.saveError).assertEqual('');
      expect(f.resources.errors.some((item) => item.includes('title disk failure'))).assertTrue();
    });
    it('doesNotGenerateTitlesForManualOrExistingThreadsOrUnpersistedFirstTurns', 0, async () => {
      const manual = titleSeed(); manual.threads[0].titleEdited = true;
      for (const data of [manual, historySeed(), seed()]) {
        const f = new Fixture(data); await f.session.initialize();
        f.session.setDraft('hello'); await f.session.send(); await settleTitles();
        expect(f.provider.requests.some((item) => isTitleRequest(item))).assertFalse();
      }
      const failed = new Fixture(titleSeed()); await failed.session.initialize();
      failed.repository.beforeSave = async () => { throw new Error('disk failed'); };
      failed.session.setDraft('hello'); await failed.session.send(); await settleTitles();
      expect(failed.provider.requests.length).assertEqual(0);
    });
    it('persistsAutomaticContextAndResolvesModelThenServiceOverrides', 0, async () => {
      const f = new Fixture(); await f.session.initialize();
      const draft = providerDraft(); draft.models = 'model,deepseek-flash'; draft.contextWindow = '';
      expect(await f.session.saveProvider(draft)).assertTrue();
      expect(await f.session.selectModel('test', 'deepseek-flash')).assertTrue();
      expect(contextSettings(f.session.currentConfig).window).assertEqual(1000000);
      const extras = defaultProductivity(); const options = defaultAssistantOptions();
      options.capabilities = [{ providerId: 'test', modelId: 'deepseek-flash', images: true, reasoning: 'default', requestUsage: false }];
      extras.options = options;
      expect(await f.session.saveProductivity(extras)).assertTrue();
      draft.contextWindow = '65536';
      expect(await f.session.saveProvider(draft)).assertTrue();
      expect(contextSettings(f.session.currentConfig).window).assertEqual(65536);
      options.capabilities[0].contextWindow = 128000;
      expect(await f.session.saveProductivity(extras)).assertTrue();
      expect(contextSettings(f.session.currentConfig).window).assertEqual(128000);
      options.capabilities[0].contextWindow = undefined; draft.contextWindow = '';
      expect(await f.session.saveProductivity(extras)).assertTrue();
      expect(await f.session.saveProvider(draft)).assertTrue();
      const restored = new Fixture(await f.repository.load()); await restored.session.initialize();
      expect(contextSettings(restored.session.currentConfig).window).assertEqual(1000000);
      expect(await restored.session.selectModel('test', 'model')).assertTrue();
      expect(contextSettings(restored.session.currentConfig).window).assertEqual(200000);
    });
    it('reasoningSelectionPersistsAndReachesTheRequestAndResetsToModelDefaults', 0, async () => {
      const data = seed(); data.productivity = defaultProductivity();
      const options = defaultAssistantOptions(); options.autoMemory = false;
      options.capabilities = [{ providerId: 'test', modelId: 'model', images: true, reasoning: 'medium', contextWindow: 32768, requestUsage: false }];
      data.productivity.options = options;
      const f = new Fixture(data); await f.session.initialize();
      expect(await f.session.setReasoningEffort('high')).assertTrue();
      const restored = new Fixture(await f.repository.load()); await restored.session.initialize();
      expect(active(restored.session.snapshot()).reasoningEffort).assertEqual('high');
      restored.session.setDraft('hello'); await restored.session.send();
      expect(restored.provider.requests[0].reasoning).assertEqual('high');
      expect(await restored.session.setReasoningEffort('default')).assertTrue();
      expect(active(restored.session.snapshot()).reasoningEffort === undefined).assertTrue();
      restored.session.setDraft('hello again'); await restored.session.send();
      expect(restored.provider.requests[1].reasoning).assertEqual('medium');
    });
    it('anthropicEffortAndSignedHistorySurviveRuntimeAndRestart', 0, async () => {
      const data = seed(); const profile = (data.providerProfiles || [])[0];
      profile.protocol = 'anthropic-messages'; profile.models = ['claude-opus-4-6'];
      data.threads[0].modelRef = { providerId: 'test', modelId: 'claude-opus-4-6' };
      data.config.model = 'claude-opus-4-6';
      const f = new Fixture(data); await f.session.initialize();
      expect(await f.session.setReasoningEffort('max')).assertTrue();
      expect(await f.session.setReasoningEffort('none')).assertFalse();
      f.provider.respond = async (): Promise<ModelTurn> => {
        return { content: 'answer', toolCalls: [], reasoningContent: 'thought', anthropicContent: [
          { type: 'thinking', thinking: 'thought', signature: 'opaque-signature' },
          { type: 'text', text: 'answer' }
        ] };
      };
      f.session.setDraft('hello'); await f.session.send();
      expect(f.provider.requests[0].reasoning).assertEqual('max');
      const restored = new Fixture(await f.repository.load()); await restored.session.initialize();
      expect(restored.session.currentConfig.reasoning).assertEqual('max');
      restored.session.setDraft('continue'); await restored.session.send();
      const answer = restored.provider.requests[0].messages.find((message) => message.role === 'assistant');
      expect(answer?.anthropicContent?.[0].signature).assertEqual('opaque-signature');
    });
    it('reasoningSelectionIsScopedToTheThreadAndSelectedModel', 0, async () => {
      const data = seed(); (data.providerProfiles || [])[0].models.push('another');
      const f = new Fixture(data); await f.session.initialize();
      await f.session.setReasoningEffort('low');
      await f.session.selectModel('test', 'model');
      expect(f.session.currentConfig.reasoning).assertEqual('low');
      await f.session.newThread();
      expect(active(f.session.snapshot()).reasoningEffort).assertEqual('low');
      await f.session.selectThread('thread-1');
      expect(f.session.currentConfig.reasoning).assertEqual('low');
      await f.session.selectModel('test', 'another');
      expect(active(f.session.snapshot()).reasoningEffort === undefined).assertTrue();
    });
    it('reasoningSelectionRejectsUnsupportedValuesAndRollsBackFailedWrites', 0, async () => {
      const f = new Fixture(); await f.session.initialize();
      expect(await f.session.setReasoningEffort('invalid')).assertFalse();
      await f.session.setReasoningEffort('low');
      f.repository.beforeSave = async () => { throw new Error('disk failed'); };
      expect(await f.session.setReasoningEffort('high')).assertFalse();
      expect(f.session.currentConfig.reasoning).assertEqual('low');
      expect(active(await f.repository.load()).reasoningEffort).assertEqual('low');
      const unsupported = seed(); (unsupported.providerProfiles || [])[0].protocol = 'anthropic-messages';
      (unsupported.providerProfiles || [])[0].models = ['claude-haiku-4-5'];
      unsupported.threads[0].modelRef = { providerId: 'test', modelId: 'claude-haiku-4-5' };
      unsupported.config.model = 'claude-haiku-4-5';
      const other = new Fixture(unsupported); await other.session.initialize();
      expect(await other.session.setReasoningEffort('high')).assertFalse();
      const broken = seed(); broken.threads[0].reasoningEffort = '';
      let rejected = false;
      try { parseAppData(JSON.stringify(broken)); } catch (_) { rejected = true; }
      expect(rejected).assertTrue();
    });
    it('preservesNewerReasoningOnLoadAndUnrelatedSavesWhileUsingRuntimeDefaults', 0, async () => {
      const data = historySeed(); data.config.reasoning = 'future-effort'; data.threads[0].reasoningEffort = 'future-effort';
      const f = new Fixture(data); await f.session.initialize();
      expect(f.session.state.ready).assertTrue(); expect(f.session.currentConfig.reasoning).assertEqual('default');
      expect((f.session.state.compatibilityWarnings || []).length > 0).assertTrue();
      expect(await f.session.setSettingsToggle('readOnly', true)).assertTrue();
      const saved = await f.repository.load();
      expect(saved.config.reasoning).assertEqual('future-effort');
      expect(active(saved).reasoningEffort).assertEqual('future-effort');
      const restarted = new Fixture(saved); await restarted.session.initialize();
      expect(restarted.session.state.ready).assertTrue(); expect(restarted.session.currentConfig.reasoning).assertEqual('default');
    });
    it('emptyChatsShareUnsentSelectionsAcrossRestartWithoutLosingDrafts', 0, async () => {
      const data = seed(); (data.providerProfiles || [])[0].models.push('another');
      const f = new Fixture(data); await f.session.initialize();
      f.session.setDraft('keep this draft'); await f.session.flushDraft();
      await f.session.newThread();
      expect(await f.session.selectModel('test', 'another')).assertTrue();
      expect(await f.session.setReasoningEffort('max')).assertTrue();
      expect(f.provider.requests.length).assertEqual(0);
      const saved = await f.repository.load();
      expect(saved.config.model).assertEqual('another'); expect(saved.config.reasoning).assertEqual('max');
      const restored = new Fixture(saved); restored.resources.ids = 1000; await restored.session.initialize();
      await restored.session.selectThread('thread-1');
      expect(restored.session.currentConfig.model).assertEqual('another');
      expect(restored.session.currentConfig.reasoning).assertEqual('max');
      expect(active(restored.session.snapshot()).draft).assertEqual('keep this draft');
      await restored.session.newThread();
      expect(restored.session.currentConfig.model).assertEqual('another');
      expect(restored.session.currentConfig.reasoning).assertEqual('max');
      // Re-selecting the same model preserves effort; changing providers resets it.
      await restored.session.selectModel('test', 'another');
      expect(restored.session.currentConfig.reasoning).assertEqual('max');
      const draft = providerDraft(); draft.id = ''; draft.name = 'Second'; draft.models = 'another';
      await restored.session.saveProvider(draft);
      const second = (restored.session.snapshot().providerProfiles || []).find((item) => item.id !== 'test');
      expect(second !== undefined).assertTrue();
      await restored.session.selectModel(second!.id, 'another');
      expect(restored.session.snapshot().config.providerId).assertEqual(second!.id);
      expect(restored.session.snapshot().config.reasoning === undefined).assertTrue();
      await restored.session.setReasoningEffort('high'); await restored.session.newThread();
      expect(restored.session.currentConfig.providerId).assertEqual(second!.id);
      expect(restored.session.currentConfig.reasoning).assertEqual('high');
    });
    it('usedChatsKeepTheirSelectionAndNeverChangeNewChatPreferences', 0, async () => {
      const data = seed(); (data.providerProfiles || [])[0].models.push('another');
      const f = new Fixture(data); await f.session.initialize();
      await f.session.setReasoningEffort('high'); f.session.setDraft('first'); await f.session.send();
      expect(f.provider.requests[0].reasoning).assertEqual('high');
      await f.session.newThread();
      await f.session.selectModel('test', 'another'); await f.session.setReasoningEffort('max');
      await f.session.selectThread('thread-1');
      expect(f.session.currentConfig.model).assertEqual('model'); expect(f.session.currentConfig.reasoning).assertEqual('high');
      await f.session.setReasoningEffort('low'); f.session.setDraft('second'); await f.session.send();
      expect(f.provider.requests[1].model).assertEqual('model'); expect(f.provider.requests[1].reasoning).assertEqual('low');
      // A failed request in the old chat still must not change the new-chat defaults.
      await f.session.selectModel('test', 'another'); await f.session.setReasoningEffort('medium');
      f.provider.respond = async () => { throw new Error('request failed'); };
      f.session.setDraft('third'); await f.session.send();
      expect(active(f.session.snapshot()).messages[5].status).assertEqual('failed');
      expect(active(f.session.snapshot()).messages[5].error).assertEqual('request failed');
      const saved = await f.repository.load();
      expect(saved.config.model).assertEqual('another'); expect(saved.config.reasoning).assertEqual('max');
      const restored = new Fixture(saved); restored.resources.ids = 1000; await restored.session.initialize();
      expect(restored.session.currentConfig.reasoning).assertEqual('medium');
      await restored.session.newThread(); expect(restored.session.currentConfig.reasoning).assertEqual('max');
      await restored.session.selectModel('test', 'model');
      expect(restored.session.currentConfig.reasoning === undefined).assertTrue();
      await restored.session.selectThread('thread-1');
      expect(restored.session.currentConfig.model).assertEqual('another'); expect(restored.session.currentConfig.reasoning).assertEqual('medium');
    });
    it('emptyPreferenceWritesRollbackTogetherAndProviderEditsPreserveEffort', 0, async () => {
      const data = seed(); (data.providerProfiles || [])[0].models.push('another');
      const f = new Fixture(data); await f.session.initialize(); await f.session.setReasoningEffort('high');
      await f.session.newThread();
      f.repository.beforeSave = async () => { throw new Error('disk failed'); };
      expect(await f.session.setReasoningEffort('low')).assertFalse();
      expect(await f.session.selectModel('test', 'another')).assertFalse();
      expect(f.session.snapshot().config.model).assertEqual('model'); expect(f.session.snapshot().config.reasoning).assertEqual('high');
      expect(f.session.snapshot().threads.every((thread) => thread.modelRef?.modelId === 'model' && thread.reasoningEffort === 'high')).assertTrue();
      expect((await f.repository.load()).config.reasoning).assertEqual('high');
      f.repository.beforeSave = async () => {};
      expect(await f.session.saveProvider(providerDraft())).assertTrue();
      await f.session.newThread(); expect(f.session.currentConfig.reasoning).assertEqual('high');
      await f.session.setReasoningEffort('default');
      expect((await f.repository.load()).config.reasoning === undefined).assertTrue();
      expect(f.session.snapshot().threads.every((thread) => thread.reasoningEffort === undefined)).assertTrue();
    });
    it('initializationSyncsLegacyEmptyChatsButPreservesUsedChats', 0, async () => {
      const data = historySeed(); (data.providerProfiles || [])[0].models.push('another');
      data.threads[0].reasoningEffort = 'high';
      data.threads.push({ id: 'empty', title: 'Draft', updatedAt: 2, messages: [], draft: 'unsent',
        modelRef: { providerId: 'test', modelId: 'another' }, reasoningEffort: 'max' });
      const f = new Fixture(data); await f.session.initialize();
      expect(f.session.currentConfig.reasoning).assertEqual('high');
      await f.session.selectThread('empty');
      expect(f.session.currentConfig.model).assertEqual('model');
      expect(active(f.session.snapshot()).reasoningEffort === undefined).assertTrue();
      expect(active(f.session.snapshot()).draft).assertEqual('unsent');
      const corrupt = seed(); corrupt.config.reasoning = '';
      let rejected = false; try { parseAppData(JSON.stringify(corrupt)); } catch (_) { rejected = true; }
      expect(rejected).assertTrue();
    });
    it('compactSlashCommandSummarizesWithoutCreatingAMessage', 0, async () => {
      const f = new Fixture(historySeed()); await f.session.initialize();
      f.provider.respond = async () => reply('short summary');
      f.session.setDraft(' /compact '); await f.session.send();
      expect(active(f.session.snapshot()).messages.length).assertEqual(8);
      expect(active(f.session.snapshot()).compaction?.summary).assertEqual('short summary');
      expect(active(await f.repository.load()).draft).assertEqual('');
      expect(f.provider.requests[0].messages.some((message) => message.content === '/compact')).assertFalse();
    });
    it('compactKeepsFailedCommandAndRejectsQueueAndArguments', 0, async () => {
      const f = new Fixture(); await f.session.initialize();
      f.session.setDraft('/compact'); await f.session.enqueueInput('followUp');
      expect((active(f.session.snapshot()).pendingInputs || []).length).assertEqual(0);
      await f.session.send(); expect(active(f.session.snapshot()).draft).assertEqual('/compact');
      expect(f.session.state.error.length > 0).assertTrue(); expect(f.provider.requests.length).assertEqual(0);
      f.session.setDraft('/compact later'); await f.session.send();
      expect(active(f.session.snapshot()).messages.length).assertEqual(0); expect(f.provider.requests.length).assertEqual(0);
    });
    it('compactPreservesDraftTypedWhileSummaryIsRunning', 0, async () => {
      const f = new Fixture(historySeed()); await f.session.initialize();
      f.provider.respond = async () => { f.session.setDraft('next task'); return reply('short summary'); };
      f.session.setDraft('/compact'); await f.session.send();
      expect(active(f.session.snapshot()).draft).assertEqual('next task');
    });
    it('referencesPersistAcrossSwitchAndDeletionAndReachModelAsUserContext', 0, async () => {
      const data = seed(); const source = historySeed().threads[0]; source.id = 'source'; source.title = 'Reference source';
      source.messages[7].content = 'unique source answer'; data.threads.push(source);
      const f = new Fixture(data); await f.session.initialize();
      f.session.setDraft('compare @Reference'); expect(await f.session.referenceThread('source')).assertTrue();
      expect(active(f.session.snapshot()).draft).assertEqual('compare ');
      expect(await f.session.referenceThread('source')).assertFalse();
      await f.session.selectThread('source'); await f.session.selectThread('thread-1');
      expect((active(await f.repository.load()).references || []).length).assertEqual(1);
      await f.session.deleteThread('source'); await f.session.send();
      expect(f.provider.requests[0].messages.some((message) => message.role === 'user' && message.content.includes('unique source answer'))).assertTrue();
      expect(f.provider.requests[0].messages.filter((message) => message.role === 'system').some((message) => message.content.includes('unique source answer'))).assertFalse();
      expect((active(f.session.snapshot()).references || []).length).assertEqual(0);
      const user = active(f.session.snapshot()).messages[0]; expect((user.references || []).length).assertEqual(1);
      await f.session.restoreMessageDraft(user.id); expect((active(f.session.snapshot()).references || []).length).assertEqual(1);
      await f.session.enqueueInput('followUp'); expect((active(f.session.snapshot()).pendingInputs || []).length).assertEqual(0);
      expect(await f.session.removeThreadReference('source')).assertTrue();
      expect((active(await f.repository.load()).references || []).length).assertEqual(0);
    });
    it('slashTeamEnablesModeWithoutCallingModelUntilThereIsATask', 0, async () => {
      const f = new Fixture(); await f.session.initialize(); f.session.setDraft('/team'); await f.session.send();
      expect(f.provider.requests.length).assertEqual(0); expect(active(await f.repository.load()).teamEnabled === true).assertFalse();
      expect(active(f.session.snapshot()).draft).assertEqual('');
      f.session.setDraft('简单回答即可'); await f.session.send();
      expect(f.provider.requests[0].tools.some((tool) => tool.function.name === 'team_recruit')).assertTrue();
      expect(await f.session.setTeamEnabled(false)).assertTrue(); f.session.setDraft('普通模式'); await f.session.send();
      expect(f.provider.requests[1].tools.some((tool) => tool.function.name === 'team_recruit')).assertFalse();
      expect(f.provider.requests[1].tools.some((tool) => tool.function.name === 'team_recruit')).assertFalse();
    });
    it('chatCoordinatorRecruitsAndIntegratesWithoutManualPlanOrSecondTurn', 0, async () => {
      const data = seed();
      data.providerProfiles![0].models.push('worker-model');
      data.productivity!.options!.teamWorker = { providerId: 'test', modelId: 'worker-model' };
      const f = new Fixture(data); await f.session.initialize(); let parentRequests = 0;
      const teams: SessionEvent[] = []; const metadata: SessionEvent[] = [];
      f.session.subscribe((event: SessionEvent) => {
        if (event.kind === 'teams') { teams.push(event); }
        if (event.kind === 'thread') { metadata.push(event); }
      });
      f.provider.respond = async (index) => {
        const request = f.provider.requests[index];
        if (request.tools.some((tool) => tool.function.name === 'team_complete_task')) {
          expect(request.model).assertEqual('worker-model');
          expect(request.usageOrigin?.purpose).assertEqual('team_task');
          expect(request.tools.some((tool) => tool.function.name === 'team_recruit')).assertFalse();
          if (request.messages.some((message) => message.role === 'tool')) { return reply('内部草稿'); }
          return { content: '', toolCalls: [{ id: 'handoff', type: 'function', function: { name: 'team_complete_task', arguments: '{"summary":"研究证据已整理","unresolved":[],"artifacts":[]}' } }] };
        }
        expect(request.model).assertEqual('model');
        parentRequests++;
        if (parentRequests === 1) { return { content: '我来招募研究员。', toolCalls: [{ id: 'recruit', type: 'function', function: { name: 'team_recruit', arguments: '{"goal":"研究","members":[{"id":"researcher","displayName":"研究员","instructions":"查证"}],"tasks":[{"id":"facts","title":"整理证据","memberId":"researcher","instructions":"整理后交接","dependencies":[]}]}' } }] }; }
        // The finish guard must turn a premature answer into integration inside this same turn.
        if (parentRequests === 2) { return reply('正在等待。'); }
        expect(JSON.stringify(request.messages).includes('研究证据已整理')).assertTrue(); return reply('根据员工证据，最终结论如下。');
      };
      f.session.setDraft('/team 请招募员工研究'); await f.session.send();
      const thread = active(f.session.snapshot());
      expect(thread.messages.length).assertEqual(2); expect(thread.messages[0].content).assertEqual('请招募员工研究');
      expect(thread.messages[1].status).assertEqual('complete'); expect(thread.messages[1].content.includes('最终结论')).assertTrue();
      expect(thread.teams![0].status).assertEqual('completed'); expect(thread.teams![0].ownerMessageId).assertEqual(thread.messages[1].id);
      const savedTeam = active(await f.repository.load()).teams![0];
      expect(savedTeam.tasks[0].attempts[0].handoff?.summary).assertEqual('研究证据已整理');
      expect(savedTeam.model.modelId).assertEqual('worker-model');
      expect(teams.length > 0).assertTrue(); expect(metadata.length > 0).assertTrue();
      expect(teams.every((event) => event.data === undefined && event.thread === undefined)).assertTrue();
      expect(metadata.every((event) => event.data === undefined && event.thread?.messages.length === 0 && event.thread.teams === undefined)).assertTrue();
      teams[teams.length - 1].teams![0].goal = 'observer edit';
      expect(active(f.session.snapshot()).teams![0].goal === 'observer edit').assertFalse();
    });
    it('memoryProposalDoesNotSaveOrCopyLongAnswersAndIncludesRoleEvidence', 0, async () => {
      const data = seed(); const thread = data.threads[0]; thread.draft = 'keep draft';
      thread.messages = [{ id: 'u', role: 'user', content: '我偏好中文和简短回答', status: 'complete', error: '' },
        { id: 'a', role: 'assistant', content: '回复内容'.repeat(800), status: 'complete', error: '' }];
      data.productivity = defaultProductivity(); data.productivity.memories = [{ id: 'existing', content: '偏好中文', threadId: '', updatedAt: 1 }];
      const f = new Fixture(data); await f.session.initialize(); const before = JSON.stringify(f.session.snapshot()); const writes = f.repository.writes.length;
      f.provider.respond = async () => reply('[" 偏好中文 ","偏好简短回答","偏好简短回答"]');
      const proposed = await f.session.proposeMemory('a'); expect(proposed.join(',')).assertEqual('偏好简短回答');
      expect(f.provider.requests[0].messages[1].content.includes('precedingUserMessage')).assertTrue();
      expect(f.provider.requests[0].messages[1].content.includes('assistant')).assertTrue();
      expect(JSON.stringify(f.session.snapshot())).assertEqual(before); expect(f.repository.writes.length).assertEqual(writes); expect(f.session.state.phase).assertEqual('idle');
      expect(await f.session.saveMemoryDraft('thread-1', 'a', ['偏好简短回答'], false)).assertEqual(1);
      const saved = await f.repository.load(); const memory = saved.productivity?.memories[1];
      expect(memory?.threadId).assertEqual('thread-1'); expect(memory?.sourceMessageId).assertEqual('a'); expect(memory?.automatic).assertFalse();
      expect(active(saved).draft).assertEqual('keep draft'); expect(active(saved).messages.length).assertEqual(2);
      expect(await f.session.saveMemoryDraft('thread-1', 'a', ['偏好简短回答'], false)).assertEqual(0);
    });
    it('emptyOrInvalidMemorySuggestionsNeverFallBackToTheSourceText', 0, async () => {
      const f = new Fixture(historySeed()); await f.session.initialize(); const before = f.repository.saved;
      f.provider.respond = async () => reply('[]'); expect((await f.session.proposeMemory('answer-0')).length).assertEqual(0);
      for (const output of ['not json', '["' + 'x'.repeat(201) + '"]', '[""]']) {
        f.provider.respond = async () => reply(output); let rejected = false;
        try { await f.session.proposeMemory('answer-0'); } catch (_) { rejected = true; }
        expect(rejected).assertTrue(); expect(f.session.state.phase).assertEqual('idle');
      }
      expect(f.repository.saved).assertEqual(before);
    });
    it('cancelsMemoryProposalWithoutSavingOrChangingConversationQueue', 0, async () => {
      const f = new Fixture(historySeed()); await f.session.initialize(); const before = JSON.stringify(f.session.snapshot()); const entered = new Gate();
      f.provider.respond = async (_index, signal) => { entered.open(); await new Promise<void>((resolve) => signal.onCancel(resolve)); signal.check(); return reply('[]'); };
      const proposal = f.session.proposeMemory('answer-0'); await entered.promise;
      expect(f.session.canQueueInput).assertFalse(); f.session.cancelMemoryDraft(); let cancelled = false;
      try { await proposal; } catch (_) { cancelled = true; }
      expect(cancelled).assertTrue(); expect(JSON.stringify(f.session.snapshot())).assertEqual(before); expect(f.session.state.phase).assertEqual('idle');
    });
    it('confirmedMemorySaveIsAtomicAndChecksScopeAndSource', 0, async () => {
      const f = new Fixture(historySeed()); await f.session.initialize(); const before = JSON.stringify(f.session.snapshot());
      f.repository.beforeSave = async () => { throw new Error('disk failed'); }; let rejected = false;
      try { await f.session.saveMemoryDraft('thread-1', 'answer-0', ['short fact'], true); } catch (_) { rejected = true; }
      expect(rejected).assertTrue(); expect(JSON.stringify(f.session.snapshot())).assertEqual(before);
      f.repository.beforeSave = async () => {}; expect(await f.session.saveMemoryDraft('thread-1', 'answer-0', ['short fact'], true)).assertEqual(1);
      expect(f.session.snapshot().productivity?.memories[0].threadId).assertEqual('');
      expect(await f.session.saveMemoryDraft('thread-1', 'answer-0', [' short   fact '], false)).assertEqual(0);
      rejected = false; try { await f.session.saveMemoryDraft('thread-1', 'deleted', ['fact'], false); } catch (_) { rejected = true; }
      expect(rejected).assertTrue(); expect(f.session.snapshot().productivity?.memories.length).assertEqual(1);
    });
    it('resumesInterruptedFormWithoutReplayingWritesOrConsumingDraftAndWaitsThroughContinuation', 0, async () => {
      const data = seed(); const thread = data.threads[0]; thread.draft = 'unsent draft';
      data.providerProfiles![0].models.push('new-model');
      const definition: InputForm = { title: 'Choose', fields: [{ name: 'choice', label: 'Choice', type: 'text', required: true }] };
      const form: ToolCall = { id: 'ask', type: 'function', function: { name: 'request_user_input', arguments: JSON.stringify(definition) } };
      const write: ToolCall = { id: 'write', type: 'function', function: { name: 'write_file', arguments: '{"path":"a.txt","content":"saved"}' } };
      thread.messages = [{ id: 'u', role: 'user', content: 'task', status: 'complete', error: '' },
        { id: 'a', role: 'assistant', content: '', status: 'stopped', error: '', steps: [{ content: '', tools: [
          { call: write, status: 'complete', output: 'saved' }, { call: form, status: 'interrupted', output: '' }] }] }];
      const f = new Fixture(data); const approval = new ToolApproval(); f.resources.agentTools = new InteractionTools(approval); await f.session.initialize();
      const entered = new Gate(); const release = new Gate(); f.provider.respond = async () => { entered.open(); await release.promise; return reply('continued'); };
      const authorization = new Gate(); f.resources.authorizeGeneration = () => authorization.promise;
      const resume = f.session.resumeForm('a', 'ask');
      expect(await f.session.selectModel('test', 'new-model')).assertTrue();
      const started = new Gate();
      const unsubscribe = f.session.subscribe((event) => { if (event.state.phase === 'running') { started.open(); } });
      authorization.open(); await started.promise; unsubscribe();
      let idle = false; const waiting = f.session.waitForIdle().then(() => { idle = true; });
      approval.submit(['yes']); await entered.promise; expect(idle).assertFalse();
      expect(f.provider.requests[0].messages.some((item) => item.toolCallId === 'ask' && item.content.includes('yes'))).assertTrue();
      release.open(); await resume; await waiting; const saved = await f.repository.load();
      expect(active(saved).modelRef?.modelId).assertEqual('new-model'); expect(f.provider.requests[0].model).assertEqual('new-model');
      expect(active(saved).draft).assertEqual('unsent draft'); expect(active(saved).messages[1].steps?.[0].tools[0].output).assertEqual('saved');
      expect(active(saved).messages[1].steps?.[0].tools[1].status).assertEqual('complete'); expect(active(saved).messages[3].content).assertEqual('continued');
    });
    it('memoryToolSavesWithUserProvenanceAndPreservesManualFacts', 0, async () => {
      const data = seed(); data.productivity = defaultProductivity();
      data.productivity.memories = [{ id: 'manual', content: '用户偏好中文', threadId: '', updatedAt: 1 }];
      const f = new Fixture(data); await f.session.initialize();
      const operations: MemoryOperation[] = [
        { action: 'add', scope: 'global', content: '用户偏好中文' }, { action: 'add', scope: 'global', content: '用户喜欢简短回答' }
      ];
      f.provider.respond = async (index) => index === 0 ? { content: '', toolCalls: [{ id: 'remember', type: 'function', function: {
        name: 'memory', arguments: JSON.stringify({ operations: operations }) } }] } : reply('已保存');
      f.session.setDraft('请记住我喜欢简短回答'); await f.session.send();
      expect(f.provider.requests.length).assertEqual(2);
      expect(f.provider.requests[1].messages.some((message) => message.role === 'tool' && message.content.includes('"duplicates":1'))).assertTrue();
      const saved = parseAppData(f.repository.saved); expect(saved.productivity?.memories.length).assertEqual(2);
      expect(saved.productivity?.memories[0].id).assertEqual('manual'); expect(saved.productivity?.memories[1].automatic).assertTrue();
      expect(saved.productivity?.memories[1].sourceMessageId).assertEqual(saved.threads[0].messages[0].id);
    });
    it('failedTurnsDoNotTriggerAutomaticMemory', 0, async () => {
      const data = seed(); data.productivity = defaultProductivity(); data.productivity.options = defaultAssistantOptions(); data.productivity.options.autoMemory = true;
      const f = new Fixture(data); await f.session.initialize(); f.provider.respond = async () => { throw new Error('offline'); };
      f.session.setDraft('fact'); await f.session.send(); expect(f.provider.requests.length).assertEqual(1); expect(f.session.snapshot().productivity?.memories.length).assertEqual(0);
    });
    it('sendsAttachmentsWithoutTextAndRetainsThemForHistory', 0, async () => {
      for (const draft of ['', '/team', '@team']) {
        const f = new Fixture(titleSeed()); await f.session.initialize();
        const attachment: Attachment = { id: 'photo', name: 'photo', path: 'photo.jpg', mime: 'image/jpeg', size: 12 };
        expect(await f.session.setAttachments([attachment])).assertTrue();
        f.session.setDraft(draft); await f.session.send();
        expect(f.provider.requests.length).assertEqual(1);
        expect(f.provider.requests[0].messages[1].content).assertEqual('');
        expect(f.provider.requests[0].messages[1].attachments?.[0].id).assertEqual('photo');
        expect(active(f.session.snapshot()).attachments?.length).assertEqual(0);
        expect(active(f.session.snapshot()).messages[0].content).assertEqual('');
        expect(active(f.session.snapshot()).messages[0].attachments?.length).assertEqual(1);
        const restored = parseAppData(f.repository.saved);
        expect(active(restored).title).assertEqual('新对话');
        expect(active(restored).messages[0].content).assertEqual('');
        expect(active(restored).messages[0].attachments?.[0].path).assertEqual('photo.jpg');
        const reopened = new Fixture(restored); await reopened.session.initialize();
        await reopened.session.restoreMessageDraft(active(restored).messages[0].id);
        expect(active(reopened.session.snapshot()).draft).assertEqual('');
        expect(active(reopened.session.snapshot()).attachments?.[0].id).assertEqual('photo');
        reopened.session.setDraft('请分析附件。'); await reopened.session.send();
        const submitted = reopened.provider.requests[0].messages.filter((message) => message.role === 'user' && !message.runtimeContext);
        expect(submitted[submitted.length - 1].content).assertEqual('请分析附件。');
        expect(active(reopened.session.snapshot()).messages[2].content).assertEqual('请分析附件。');
      }
    });
    it('sendsReferencesWithoutInventingUserText', 0, async () => {
      const data = titleSeed(); const source = historySeed().threads[0]; source.id = 'source'; data.threads.push(source);
      const f = new Fixture(data); await f.session.initialize();
      expect(await f.session.referenceThread('source')).assertTrue(); await f.session.send();
      const user = active(f.session.snapshot()).messages[0];
      expect(user.content).assertEqual(''); expect(user.references?.[0].threadId).assertEqual('source');
      expect(f.provider.requests.length).assertEqual(1);
      const sent = f.provider.requests[0].messages.find((message) => message.role === 'user' && !message.runtimeContext);
      expect(sent?.content.includes('historical answer')).assertTrue();
      expect(sent?.content.includes('请参考引用的会话。')).assertFalse();
      expect(active(await f.repository.load()).messages[0].content).assertEqual('');
    });
    it('readsLargeComposerAttachmentsInNormalAndTeamChats', 0, async () => {
      for (const team of [false, true]) {
        const data = seed(); data.threads[0].teamEnabled = team;
        const f = new Fixture(data); await f.session.initialize();
        const text = 'x'.repeat(70000) + '\nATTACHMENT-END';
        const attachment: Attachment = { id: 'large', name: 'large.txt', path: 'large.txt', mime: 'text/plain', size: text.length, text: text };
        expect(await f.session.setAttachments([attachment])).assertTrue();
        f.provider.respond = async (index) => index === 0 ? { content: '', toolCalls: [{ id: 'read-large', type: 'function',
          function: { name: 'read_attachment', arguments: JSON.stringify({ id: 'large', offset: 2 }) } }] } : reply('Read the end.');
        f.session.setDraft('Read the last line of the attachment.'); await f.session.send();
        expect(f.provider.requests.length).assertEqual(2);
        expect(f.provider.requests[0].tools.some((tool) => tool.function.name === 'read_attachment')).assertTrue();
        expect(f.provider.requests[1].messages.some((message) => message.role === 'tool' && message.content.includes('ATTACHMENT-END'))).assertTrue();
        expect(active(await f.repository.load()).messages[0].attachments?.[0].text).assertEqual(text);
      }
    });
    it('resendsInPlaceAndReplaysOnlyTheSelectedContinuationAcrossRestarts', 0, async () => {
      const data = historySeed();
      const thread = data.threads[0];
      thread.messages[0].content = 'common-prefix';
      thread.messages[2].content = 'question-original'; thread.messages[3].content = 'answer-original';
      thread.messages[4].content = 'followup-original';
      thread.messages[2].references = [{ threadId: 'ref', title: 'Shared', content: 'attached-reference', capturedAt: 1, truncated: false }];
      thread.messages[2].attachments = [{ id: 'note', name: 'note.txt', path: 'note.txt', mime: 'text/plain', size: 4, text: 'note' }];
      thread.compaction = { summary: 'old-summary', firstKeptMessageId: 'user-3', tokensBefore: 900, createdAt: 1 };
      thread.draft = 'draft-to-keep';
      data.productivity!.memories = [{ id: 'private', threadId: thread.id, automatic: true, sourceThreadId: thread.id,
        sourceMessageId: 'user-1', content: 'memory-original', updatedAt: 1 }];
      const f = new Fixture(data); await f.session.initialize();
      f.provider.respond = async () => reply('answer-revised');
      const started: string[] = [];
      await f.session.resendEditedTurn(thread.id, 'user-1', 'question-revised', (id) => { started.push(id); });
      expect(started.length).assertEqual(1);
      const revised = active(await f.repository.load());
      expect(started[0]).assertEqual(revised.messages[2].id);
      expect(revised.id).assertEqual(thread.id); expect(revised.messages.length).assertEqual(4);
      expect(revised.messages[2].attachments?.[0].id).assertEqual('note');
      expect(revised.messages[2].versions?.selected).assertEqual(1);
      expect(revised.draft).assertEqual('draft-to-keep'); expect(f.session.snapshot().threads.length).assertEqual(1);
      const wire = JSON.stringify(f.provider.requests[0].messages);
      for (const visible of ['common-prefix', 'question-revised', 'attached-reference']) { expect(wire.includes(visible)).assertTrue(); }
      for (const hidden of ['question-original', 'answer-original', 'followup-original', 'old-summary', 'memory-original', 'draft-to-keep']) {
        expect(wire.includes(hidden)).assertFalse();
      }
      f.session.setDraft('followup-revised'); await f.session.send();
      const leaf = active(f.session.snapshot()).messages[4].id;
      await f.session.resendEditedTurn(thread.id, leaf, 'followup-nested', () => {});
      expect(await f.session.selectTurnVersion(thread.id, revised.messages[2].id, 0)).assertTrue();
      expect(active(f.session.snapshot()).messages[4].content).assertEqual('followup-original');
      f.session.setDraft('continue-original'); await f.session.send();
      const originalWire = JSON.stringify(f.provider.requests[f.provider.requests.length - 1].messages);
      expect(originalWire.includes('answer-original')).assertTrue(); expect(originalWire.includes('memory-original')).assertTrue();
      expect(originalWire.includes('question-revised')).assertFalse(); expect(originalWire.includes('followup-nested')).assertFalse();
      const reopened = new Fixture(await f.repository.load()); await reopened.session.initialize();
      expect(await reopened.session.selectTurnVersion(thread.id, 'user-1', 1)).assertTrue();
      expect(active(reopened.session.snapshot()).messages[4].content).assertEqual('followup-nested');
      expect(await reopened.session.selectTurnVersion(thread.id, active(reopened.session.snapshot()).messages[4].id, 0)).assertTrue();
      expect(active(reopened.session.snapshot()).messages[4].content).assertEqual('followup-revised');
    });
    it('rejectsUnchangedOrUnsendableEditsWithoutCreatingVersions', 0, async () => {
      const f = new Fixture(historySeed()); await f.session.initialize();
      let started = false;
      const source = active(f.session.snapshot()).messages[0];
      for (const value of [source.content, ' ', '/skill:missing']) {
        await f.session.resendEditedTurn(active(f.session.snapshot()).id, source.id, value, () => { started = true; });
      }
      expect(started).assertFalse(); expect(f.provider.requests.length).assertEqual(0);
      expect(active(f.session.snapshot()).messages[0].versions === undefined).assertTrue();
      expect(active(f.session.snapshot()).messages.length).assertEqual(8);
    });
    it('forksBeforeSelectedUserAndPreservesOriginalAndDraftAttachment', 0, async () => {
      const data = historySeed();
      data.threads[0].messages[2].attachments = [{ id: 'photo', name: 'photo', path: 'photo.jpg', mime: 'image/jpeg', size: 12 }];
      const f = new Fixture(data); await f.session.initialize();
      expect(await f.session.forkThread('user-1')).assertTrue();
      const snapshot = f.session.snapshot(); const branch = active(snapshot);
      expect(branch.parentThreadId).assertEqual('thread-1'); expect(branch.messages.length).assertEqual(2);
      expect(branch.draft).assertEqual(data.threads[0].messages[2].content);
      expect(branch.attachments?.[0].id).assertEqual('photo');
      expect(snapshot.threads.find((item) => item.id === 'thread-1')?.messages.length).assertEqual(8);
      parseAppData(f.repository.saved);
    });
    it('continuesOnlyTheSelectedAnswerAfterRegenerationAndRestart', 0, async () => {
      const data = historySeed(); const original = data.threads[0];
      original.messages[0].content = 'shared prefix';
      original.messages[2].content = 'shared question'; original.messages[3].content = 'first answer';
      original.messages[4].content = 'first followup'; original.messages[5].content = 'first continuation';
      original.draft = 'unfinished next question';
      original.compaction = { summary: 'old path summary', firstKeptMessageId: 'user-3', tokensBefore: 900, createdAt: 1 };
      original.messages[2].attachments = [{ id: 'note', name: 'note.txt', path: 'note.txt', mime: 'text/plain', size: 4, text: 'note' }];
      original.messages[2].references = [{ threadId: 'reference', title: 'Reference', content: 'saved reference context', capturedAt: 1, truncated: false }];
      const f = new Fixture(data); await f.session.initialize();
      f.provider.respond = async () => reply('second answer');
      expect(await f.session.regenerateReply('answer-1')).assertTrue();
      const current = active(await f.repository.load());
      expect(current.id).assertEqual(original.id); expect(current.messages.length).assertEqual(4);
      expect(current.messages[2].id).assertEqual('user-1');
      expect(current.messages[2].versions === undefined).assertTrue();
      expect(current.messages[2].replyVersions?.selected).assertEqual(1);
      expect(current.messages[2].attachments?.[0].text).assertEqual('note');
      expect(current.draft).assertEqual(original.draft); expect(f.session.snapshot().threads.length).assertEqual(1);
      const wire = JSON.stringify(f.provider.requests[0].messages);
      for (const included of ['shared prefix', 'shared question', 'saved reference context']) { expect(wire.includes(included)).assertTrue(); }
      for (const excluded of ['first answer', 'first followup', 'first continuation', 'old path summary', 'unfinished next question']) {
        expect(wire.includes(excluded)).assertFalse();
      }
      f.session.setDraft('second followup'); await f.session.send();
      const secondWire = JSON.stringify(f.provider.requests[1].messages);
      expect(secondWire.includes('second answer')).assertTrue(); expect(secondWire.includes('first followup')).assertFalse();
      const reopened = new Fixture(await f.repository.load()); await reopened.session.initialize();
      expect(await reopened.session.selectTurnVersion(original.id, current.messages[3].id, 0)).assertTrue();
      expect(active(await reopened.repository.load()).messages[4].content).assertEqual('first followup');
      reopened.session.setDraft('continue first'); await reopened.session.send();
      const firstWire = JSON.stringify(reopened.provider.requests[0].messages);
      expect(firstWire.includes('first answer')).assertTrue(); expect(firstWire.includes('first continuation')).assertTrue();
      expect(firstWire.includes('second answer')).assertFalse(); expect(firstWire.includes('second followup')).assertFalse();
      expect(await reopened.session.selectTurnVersion(original.id, 'answer-1', 1)).assertTrue();
      expect(active(await reopened.repository.load()).messages[4].content).assertEqual('second followup');
    });
    it('keepsAnswerVersionsWithTheirOwnEditedQuestion', 0, async () => {
      const f = new Fixture(historySeed()); await f.session.initialize();
      await f.session.resendEditedTurn('thread-1', 'user-1', 'edited question', () => {});
      const question = active(f.session.snapshot()).messages[2];
      const firstAnswer = active(f.session.snapshot()).messages[3];
      expect(await f.session.regenerateReply(firstAnswer.id)).assertTrue();
      const secondAnswer = active(f.session.snapshot()).messages[3];
      expect(await f.session.selectTurnVersion('thread-1', question.id, 0)).assertTrue();
      expect(active(await f.repository.load()).messages[3].id).assertEqual('answer-1');
      const reboot = new Fixture(await f.repository.load()); await reboot.session.initialize();
      expect(await reboot.session.selectTurnVersion('thread-1', 'user-1', 1)).assertTrue();
      expect(active(await reboot.repository.load()).messages[3].id).assertEqual(secondAnswer.id);
      expect(await reboot.session.selectTurnVersion('thread-1', secondAnswer.id, 0)).assertTrue();
      expect(active(await reboot.repository.load()).messages[3].id).assertEqual(firstAnswer.id);
      expect(await reboot.session.regenerateReply(firstAnswer.id)).assertTrue();
      expect(active(await reboot.repository.load()).messages[2].replyVersions?.selected).assertEqual(2);
    });
    it('publishesVersionChangesBeforeSavingAndKeepsRepeatedSwitchesInOrder', 0, async () => {
      const f = new Fixture(historySeed()); await f.session.initialize();
      expect(await f.session.regenerateReply('answer-1')).assertTrue();
      const current = active(f.session.snapshot()).messages[3];
      const gate = new Gate();
      f.repository.beforeSave = async () => { await gate.promise; };
      const events: SessionEvent[] = [];
      f.session.subscribe((event) => { events.push(event); });
      const first = f.session.selectTurnVersion('thread-1', current.id, 0);
      expect(f.session.state.phase).assertEqual('idle');
      expect(f.session.state.canNavigate).assertTrue();
      expect(events.length).assertEqual(1);
      expect(events[0].transcript?.start).assertEqual(3);
      expect(events[0].transcript?.messages[0].data.id).assertEqual('answer-1');
      expect(events[0].transcript?.messages[0].count).assertEqual(2);
      expect(events[0].transcript?.messages[0].selected).assertEqual(0);
      const second = f.session.selectTurnVersion('thread-1', 'answer-1', 1);
      expect(events.length).assertEqual(2);
      expect(events[1].transcript?.messages[0].data.id).assertEqual(current.id);
      expect(active(await f.repository.load()).messages[3].id).assertEqual(current.id);
      gate.open();
      expect(await first).assertTrue();
      expect(await second).assertTrue();
      expect(f.repository.writes[f.repository.writes.length - 2].threads[0].messages[3].id).assertEqual('answer-1');
      expect(active(await f.repository.load()).messages[3].id).assertEqual(current.id);
      f.repository.beforeSave = async () => { throw new Error('disk full'); };
      expect(await f.session.selectTurnVersion('thread-1', current.id, 0)).assertFalse();
      expect(active(f.session.snapshot()).messages[3].id).assertEqual('answer-1');
      expect(f.session.state.saveError.length > 0).assertTrue();
      f.repository.beforeSave = async () => {};
      await f.session.retrySave();
      expect(active(await f.repository.load()).messages[3].id).assertEqual('answer-1');
      expect(f.session.state.saveError).assertEqual('');
    });
    it('preservesTheOriginalWhenTheInitialRegenerationSaveFails', 0, async () => {
      const f = new Fixture(historySeed()); await f.session.initialize();
      expect(await f.session.regenerateReply('user-1')).assertFalse();
      expect(await f.session.regenerateReply('missing')).assertFalse();
      f.repository.beforeSave = async () => { throw new Error('disk full'); };
      expect(await f.session.regenerateReply('answer-1')).assertFalse();
      expect(f.provider.requests.length).assertEqual(0);
      expect(active(await f.repository.load()).messages[3].id).assertEqual('answer-1');
      expect(f.session.state.saveError.length > 0).assertTrue();
      f.repository.beforeSave = async () => {};
      await f.session.retrySave();
      const retained = active(await f.repository.load());
      expect(await f.session.selectTurnVersion(retained.id, retained.messages[3].id, 0)).assertTrue();
      expect(active(await f.repository.load()).messages.length).assertEqual(8);
    });
    it('rejectsRepeatedRegenerationWhileTheFirstRequestIsBeingSaved', 0, async () => {
      const f = new Fixture(historySeed()); await f.session.initialize();
      const gate = new Gate(); f.repository.beforeSave = async () => { await gate.promise; };
      const first = f.session.regenerateReply('answer-1');
      expect(await f.session.regenerateReply('answer-1')).assertFalse(); gate.open(); await first;
      expect(f.provider.requests.length).assertEqual(1); expect(f.session.snapshot().threads.length).assertEqual(1);
    });
    it('injectsOnlyApplicableMemoryIntoTheNextModelRequest', 0, async () => {
      const f = new Fixture(); await f.session.initialize(); const data = defaultProductivity();
      data.memories = [{ id: 'g', content: 'global fact', threadId: '', updatedAt: 1 },
        { id: 'p', content: 'other secret', threadId: 'other', updatedAt: 1 }];
      expect(await f.session.saveProductivity(data)).assertTrue();
      f.session.setDraft('hello'); await f.session.send();
      expect(runtimeContext(f.provider.requests[0]).includes('global fact')).assertTrue();
      expect(runtimeContext(f.provider.requests[0]).includes('other secret')).assertFalse();
    });
    it('queuesAttachmentsWithTheirInstructionAndRestoresThemForEditing', 0, async () => {
      const f = new Fixture(); await f.session.initialize();
      await f.session.setAttachments([{ id: 'photo', name: 'photo', path: 'photo.jpg', mime: 'image/jpeg', size: 12 }]);
      f.session.setDraft('image task'); await f.session.enqueueInput('followUp');
      expect(active(f.session.snapshot()).pendingInputs?.[0].attachments?.[0].id).assertEqual('photo');
      expect(active(f.session.snapshot()).draft).assertEqual('');
      expect(active(f.session.snapshot()).attachments?.length).assertEqual(0);
      await f.session.removePendingInput(active(f.session.snapshot()).pendingInputs![0].id, true);
      expect(active(f.session.snapshot()).draft).assertEqual('image task');
      expect(active(f.session.snapshot()).attachments?.length).assertEqual(1);
    });
    it('runsSteeringAndQueuedTasksThroughTheRealRuntimeWithoutUi', 0, async () => {
      const f = new Fixture(); await f.session.initialize();
      const entered = new Gate(); const release = new Gate();
      f.provider.respond = async (index: number) => { if (index === 0) { entered.open(); await release.promise; } return reply('answer-' + index); };
      f.session.setDraft('first'); const running = f.session.send(); await entered.promise;
      f.session.setDraft('steer'); await f.session.enqueueInput('steer');
      f.session.setDraft('second'); await f.session.enqueueInput('followUp');
      f.session.setDraft('third'); await f.session.enqueueInput('followUp');
      f.session.setDraft('unsent draft');
      expect(await f.session.newThread()).assertTrue();
      expect(await f.session.selectThread('thread-1')).assertTrue();
      expect(await f.session.selectModel('test', 'model')).assertFalse();
      await f.session.send();
      release.open(); await running;
      expect(f.provider.requests.length).assertEqual(4);
      expect(f.provider.requests[1].messages.filter((item) => item.role === 'user' && !item.runtimeContext).map((item) => item.content).join(',')).assertEqual('first,steer');
      const thread = active(f.session.snapshot());
      expect(thread.messages.filter((item) => item.role === 'user').map((item) => item.content).join(',')).assertEqual('first,second,third');
      expect(thread.messages[1].steps?.some((step) => step.steering?.text === 'steer')).assertTrue();
      expect(thread.pendingInputs?.length).assertEqual(0);
      expect(thread.draft).assertEqual('unsent draft');
      expect(active(await f.repository.load()).messages.length).assertEqual(6);
      expect(f.session.state.phase).assertEqual('idle');
    });

    it('waitsForTheWholeQueueAndFinalSaveBeforeReportingIdle', 0, async () => {
      const f = new Fixture(); await f.session.initialize();
      f.session.setDraft('first'); await f.session.enqueueInput('followUp');
      f.session.setDraft('second'); await f.session.enqueueInput('followUp');
      const saving = new Gate(); const saved = new Gate(); const second = new Gate(); const finish = new Gate();
      f.repository.beforeSave = async (data: AppData) => {
        const messages = active(data).messages;
        if (messages.length === 2 && messages[1].status === 'complete') { saving.open(); await saved.promise; }
      };
      f.provider.respond = async (index: number) => { if (index === 1) { second.open(); await finish.promise; } return reply(); };
      const running = f.session.resumeQueue(); await saving.promise;
      let idle = false; const waiting = f.session.waitForIdle().then(() => { idle = true; });
      expect(f.provider.requests.length).assertEqual(1); expect(idle).assertFalse();
      expect(f.session.canNavigate).assertTrue();
      saved.open(); await second.promise;
      expect(idle).assertFalse(); expect(f.session.state.phase).assertEqual('running');
      finish.open(); await running; await waiting;
      expect(idle).assertTrue(); expect(f.session.state.phase).assertEqual('idle');
    });

    it('pausesOnFinalSaveFailureAndRequiresExplicitResumeAfterRetry', 0, async () => {
      const f = new Fixture(); await f.session.initialize();
      f.session.setDraft('first'); await f.session.enqueueInput('followUp');
      f.session.setDraft('second'); await f.session.enqueueInput('followUp');
      f.repository.beforeSave = async (data: AppData) => {
        if (active(data).messages[1]?.status === 'complete') { throw new Error('disk full'); }
      };
      await f.session.resumeQueue();
      const failed = active(f.session.snapshot());
      expect(failed.messages[1].status).assertEqual('failed');
      expect(failed.messages[1].content).assertEqual('done');
      expect(failed.queuePaused).assertTrue(); expect(failed.pendingInputs?.length).assertEqual(1);
      expect(f.session.state.saveError.includes('disk full')).assertTrue();
      await f.session.resumeQueue(); expect(f.provider.requests.length).assertEqual(1);
      f.repository.beforeSave = async () => {}; await f.session.retrySave();
      expect(f.session.state.saveError).assertEqual(''); expect(f.provider.requests.length).assertEqual(1);
      expect(active(await f.repository.load()).messages[1].status).assertEqual('failed');
      await f.session.resumeQueue(); expect(f.provider.requests.length).assertEqual(2);
    });

    it('stopsAndRestoresPendingInputsWithoutAutomaticallySendingThem', 0, async () => {
      const f = new Fixture(); await f.session.initialize(); const entered = new Gate();
      f.provider.respond = async (_index: number, signal: Cancellation) => {
        entered.open();
        await new Promise<void>((_resolve, reject) => { signal.onCancel(() => reject(new RunCancelledError())); });
        return reply();
      };
      f.session.setDraft('first'); const running = f.session.send(); await entered.promise;
      f.session.setDraft('remaining'); await f.session.enqueueInput('followUp');
      await f.session.stop(); await running;
      expect(active(f.session.snapshot()).messages[1].status).assertEqual('stopped');
      const restored = new Fixture(await f.repository.load()); await restored.session.initialize();
      expect(restored.provider.requests.length).assertEqual(0);
      expect(active(restored.session.snapshot()).queuePaused).assertTrue();
      restored.session.setDraft('manual message'); await restored.session.send();
      expect(restored.provider.requests.length).assertEqual(1);
      expect(active(restored.session.snapshot()).pendingInputs?.length).assertEqual(1);
      await restored.session.resumeQueue(); expect(restored.provider.requests.length).assertEqual(2);
    });

    it('abortsOnDraftSaveFailureAndRetainsQueuedWork', 0, async () => {
      const f = new Fixture(); await f.session.initialize(); const entered = new Gate();
      f.provider.respond = async (_index: number, signal: Cancellation) => {
        entered.open();
        await new Promise<void>((_resolve, reject) => { signal.onCancel(() => reject(new RunCancelledError())); });
        return reply();
      };
      f.session.setDraft('first'); const running = f.session.send(); await entered.promise;
      f.session.setDraft('remaining'); await f.session.enqueueInput('followUp');
      f.repository.beforeSave = async () => { throw new Error('disk offline'); };
      f.session.setDraft('unsaved'); await f.session.flushDraft(); await running;
      expect(active(f.session.snapshot()).queuePaused).assertTrue();
      expect(active(f.session.snapshot()).pendingInputs?.length).assertEqual(1);
      expect(f.session.state.saveError.includes('disk offline')).assertTrue();
      expect(f.provider.requests.length).assertEqual(1);
    });

    it('retainsInvalidSkillAtQueueHeadForEditing', 0, async () => {
      const f = new Fixture(); await f.session.initialize();
      f.session.setDraft('/skill:missing task'); await f.session.enqueueInput('followUp');
      const id = active(f.session.snapshot()).pendingInputs?.[0].id || '';
      await f.session.resumeQueue();
      expect(f.provider.requests.length).assertEqual(0);
      expect(active(f.session.snapshot()).pendingInputs?.length).assertEqual(1);
      f.session.setDraft('existing draft'); await f.session.removePendingInput(id, true);
      expect(active(f.session.snapshot()).draft).assertEqual('existing draft');
      expect(active(f.session.snapshot()).pendingInputs?.length).assertEqual(1);
      f.session.setDraft(''); await f.session.removePendingInput(id, true);
      expect(active(f.session.snapshot()).draft).assertEqual('/skill:missing task');
      expect(active(f.session.snapshot()).pendingInputs?.length).assertEqual(0);
    });

    it('isolatesDraftsQueuesAndArchivedSessionsAcrossSwitches', 0, async () => {
      const f = new Fixture(); await f.session.initialize();
      f.session.setDraft('first queue'); await f.session.enqueueInput('followUp');
      f.session.setDraft('first draft'); await f.session.newThread();
      const second = f.session.snapshot().activeThreadId;
      f.session.setDraft('second draft'); await f.session.selectThread('thread-1');
      expect(active(f.session.snapshot()).draft).assertEqual('first draft');
      expect(active(f.session.snapshot()).pendingInputs?.length).assertEqual(1);
      await f.session.archiveThread('thread-1'); expect(f.session.snapshot().activeThreadId).assertEqual(second);
      await f.session.selectThread('thread-1'); f.session.setDraft('forbidden'); await f.session.send();
      expect(active(f.session.snapshot()).draft).assertEqual('first draft'); expect(f.provider.requests.length).assertEqual(0);
      await f.session.deleteThread('thread-1');
      expect(f.session.snapshot().threads.length).assertEqual(1);
      expect(active(await f.repository.load()).draft).assertEqual('second draft');
    });

    it('preservesTypingDuringSettingsCommitAndSerializesItAfterTheNewConfig', 0, async () => {
      const f = new Fixture(); await f.session.initialize();
      const entered = new Gate(); const release = new Gate();
      const enteredFollowUp = new Gate(); const releaseFollowUp = new Gate(); let writes = 0;
      f.repository.beforeSave = async () => {
        writes++;
        if (writes === 1) { entered.open(); await release.promise; }
        else if (writes === 2) { enteredFollowUp.open(); await releaseFollowUp.promise; }
      };
      const saving = f.session.saveSettings('new prompt', false, false); await entered.promise;
      f.session.setDraft('typed during save'); await f.session.flushDraft();
      expect(await f.session.newThread()).assertFalse();
      release.open(); await enteredFollowUp.promise;
      f.session.setDraft('typed during follow-up'); releaseFollowUp.open();
      expect(await saving).assertTrue();
      const saved = await f.repository.load();
      expect(saved.config.userDocument).assertEqual('new prompt'); expect(saved.extensions?.webEnabled).assertFalse();
      expect(active(saved).draft).assertEqual('typed during follow-up');
      expect(active(f.session.snapshot()).draft).assertEqual('typed during follow-up');
    });

    it('routesLateComposerChangesToTheDisplayedThreadDuringASwitch', 0, async () => {
      const data = seed(); data.threads[0].titleEdited = true;
      const f = new Fixture(data); await f.session.initialize(); await f.session.newThread();
      const second = f.session.snapshot().activeThreadId;
      const entered = new Gate(); const release = new Gate(); let blocked = false;
      f.repository.beforeSave = async () => { if (!blocked) { blocked = true; entered.open(); await release.promise; } };
      const switching = f.session.selectThread('thread-1'); await entered.promise;
      f.session.setDraft('late second draft', second);
      release.open(); expect(await switching).assertTrue();
      const saved = await f.repository.load();
      expect(active(saved).draft).assertEqual('');
      expect(saved.threads.find((item) => item.id === second)?.draft).assertEqual('late second draft');
    });

    it('keepsUiEventsDetachedAndReportsObserverFailuresWithoutFailingTheRun', 0, async () => {
      const f = new Fixture(); await f.session.initialize();
      f.session.subscribe((event: SessionEvent) => {
        if (event.data) { event.data.config.systemPrompt = 'changed by view'; }
        if (event.message) { event.message.content = 'changed by view'; }
        if (event.stream?.some((update) => update.content !== undefined)) {
          expect(event.data === undefined).assertTrue(); throw new Error('broken view');
        }
      });
      f.session.setDraft('first'); await f.session.send();
      const copy = f.session.snapshot(); active(copy).draft = 'changed copy';
      expect(active(f.session.snapshot()).draft).assertEqual('');
      expect(active(f.session.snapshot()).messages[1].content).assertEqual('done');
      expect(active(f.session.snapshot()).messages[1].status).assertEqual('complete');
      expect(f.session.snapshot().config.systemPrompt === 'changed by view').assertFalse();
      expect(f.resources.errors.some((error) => error.includes('broken view'))).assertTrue();
    });

    it('commitsCompactionWithoutChangingFullHistoryOrAddingAnAssistantTurn', 0, async () => {
      const f = new Fixture(historySeed()); await f.session.initialize();
      f.provider.respond = async () => reply('short summary');
      const before = JSON.stringify(active(f.session.snapshot()).messages);
      await f.session.compactHistory();
      expect(active(f.session.snapshot()).compaction?.summary).assertEqual('short summary');
      expect(JSON.stringify(active(f.session.snapshot()).messages)).assertEqual(before);
      expect(f.provider.requests.length).assertEqual(1);
      expect(active(await f.repository.load()).compaction?.summary).assertEqual('short summary');
    });

    it('rollsBackCompactionWhenItsSaveFails', 0, async () => {
      const f = new Fixture(historySeed()); await f.session.initialize();
      f.provider.respond = async () => reply('short summary');
      f.repository.beforeSave = async (data: AppData) => { if (active(data).compaction) { throw new Error('summary save failed'); } };
      await f.session.compactHistory();
      expect(active(f.session.snapshot()).compaction === undefined).assertTrue();
      expect(active(await f.repository.load()).compaction === undefined).assertTrue();
      expect(f.session.state.error.includes('summary save failed')).assertTrue();
      expect(f.session.state.phase).assertEqual('idle');
    });

    it('doesNotCommitNewKeysOrSettingsWhenTheConfigWriteFails', 0, async () => {
      const f = new Fixture(); await f.session.initialize();
      const draft = providerDraft(); draft.noApiKey = false; draft.apiKey = 'new-secret';
      f.repository.beforeSave = async () => { throw new Error('config write failed'); };
      expect(await f.session.saveProvider(draft)).assertFalse();
      expect(f.keys.values.size).assertEqual(0); expect(f.keys.removed.length).assertEqual(1);
      expect(f.session.snapshot().providerProfiles?.[0].name).assertEqual('Test');
      expect(f.session.state.error.includes('config write failed')).assertTrue();
      expect(f.session.state.saveError).assertEqual('');
    });

    it('rotatesKeysOnlyAfterCommitAndRejectsReuseAcrossEndpoints', 0, async () => {
      const data = seed(); const profile = data.providerProfiles?.[0];
      if (!profile) { throw new Error('missing profile'); }
      profile.noApiKey = false; profile.credentialAlias = 'old-key';
      const f = new Fixture(data); f.keys.values.set('old-key', 'old-secret'); await f.session.initialize();
      f.repository.beforeSave = async () => { expect(f.keys.values.has('old-key')).assertTrue(); };
      const draft = providerDraft(); draft.noApiKey = false; draft.apiKey = 'new-secret';
      expect(await f.session.saveProvider(draft)).assertTrue();
      expect(f.keys.values.has('old-key')).assertFalse();
      const alias = f.session.snapshot().providerProfiles?.[0].credentialAlias || '';
      expect(await f.keys.read(alias)).assertEqual('new-secret');
      draft.apiKey = ''; draft.baseUrl = 'https://different.example/v1';
      expect(await f.session.saveProvider(draft)).assertFalse();
      expect(f.session.snapshot().providerProfiles?.[0].baseUrl).assertEqual('https://example.com/v1');
      expect(await f.keys.read(alias)).assertEqual('new-secret');
    });

    it('preservesSavedKeyWhenChangingProtocolAndOrdinaryProviderSettings', 0, async () => {
      const f = new Fixture(); await f.session.initialize();
      const draft = providerDraft(); draft.noApiKey = false; draft.apiKey = 'existing-secret';
      expect(await f.session.saveProvider(draft)).assertTrue();
      const alias = f.session.snapshot().providerProfiles?.[0].credentialAlias || '';
      const removals = f.keys.removed.length;
      draft.apiKey = ''; draft.protocol = 'responses'; draft.baseUrl += '/responses/';
      draft.name = 'Renamed'; draft.models = 'model,second-model'; draft.contextWindow = '65536';
      expect(await f.session.saveProvider(draft)).assertTrue();
      expect(f.session.snapshot().providerProfiles?.[0].credentialAlias).assertEqual(alias);
      expect((await f.repository.load()).providerProfiles?.[0].protocol).assertEqual('responses');
      draft.protocol = 'chat-completions'; draft.baseUrl = 'https://example.com/v1'; draft.enabled = false;
      expect(await f.session.saveProvider(draft)).assertTrue();
      expect(f.session.snapshot().providerProfiles?.[0].credentialAlias).assertEqual(alias);
      expect(await f.keys.read(alias)).assertEqual('existing-secret'); expect(f.keys.removed.length).assertEqual(removals);
      draft.baseUrl = 'https://example.com/other-tenant/v1';
      expect(await f.session.saveProvider(draft)).assertFalse();
      expect((await f.repository.load()).providerProfiles?.[0].baseUrl).assertEqual('https://example.com/v1');
    });

    it('requiresReplacingAMissingSavedKeyBeforeKeepingItsAlias', 0, async () => {
      const f = new Fixture(); await f.session.initialize();
      const draft = providerDraft(); draft.noApiKey = false; draft.apiKey = 'old-secret';
      expect(await f.session.saveProvider(draft)).assertTrue();
      const oldAlias = f.session.snapshot().providerProfiles?.[0].credentialAlias || '';
      f.keys.values.delete(oldAlias);
      const before = JSON.stringify(f.session.snapshot());
      const writes = f.repository.writes.length;
      draft.apiKey = ''; draft.name = 'Renamed';
      expect(await f.session.saveProvider(draft)).assertFalse();
      expect(JSON.stringify(f.session.snapshot())).assertEqual(before);
      expect(f.repository.writes.length).assertEqual(writes);
      expect(await f.session.selectModel('test', 'model')).assertFalse();
      draft.apiKey = 'replacement-secret';
      expect(await f.session.saveProvider(draft)).assertTrue();
      const alias = f.session.snapshot().providerProfiles?.[0].credentialAlias || '';
      expect(alias === oldAlias).assertFalse();
      expect(await f.keys.read(alias)).assertEqual('replacement-secret');
      expect(await f.session.selectModel('test', 'model')).assertTrue();
      draft.apiKey = ''; draft.name = 'Retain valid key';
      expect(await f.session.saveProvider(draft)).assertTrue();
      expect(f.session.snapshot().providerProfiles?.[0].credentialAlias).assertEqual(alias);
      f.session.setDraft('recovered'); await f.session.send();
      expect(f.provider.requests.length).assertEqual(1);
      expect(f.provider.requests[0].apiKey).assertEqual('replacement-secret');
    });

    it('persistsSkillsAndRejectsTheirMutationDuringExecution', 0, async () => {
      const f = new Fixture(); await f.session.initialize();
      const initialSkillCount = f.session.snapshot().extensions?.skills.length || 0;
      const document = '---\nname: demo\ndescription: demo skill\n---\nRead the reference.';
      expect(await f.session.saveSkill('', document, [{ path: 'references/a.md', content: 'reference' }])).assertTrue();
      expect(await f.session.saveSkill('', document, [])).assertFalse();
      const entered = new Gate(); const release = new Gate();
      f.provider.respond = async () => { entered.open(); await release.promise; return reply(); };
      f.session.setDraft('/skill:demo task'); const running = f.session.send(); await entered.promise;
      const sent = f.provider.requests[0].messages.find((message) => message.role === 'user')?.content || '';
      expect(sent.includes('<skill name="demo">')).assertTrue();
      expect(sent.includes('Read the reference.')).assertTrue();
      expect(sent.includes('references/a.md')).assertTrue();
      expect(sent.endsWith('task')).assertTrue();
      expect(await f.session.changeSkill('demo', true)).assertFalse(); release.open(); await running;
      expect(await f.session.changeSkill('demo')).assertTrue();
      expect((await f.repository.load()).extensions?.skills.find((skill) => skill.name === 'demo')?.enabled).assertFalse();
      expect(await f.session.changeSkill('demo', true)).assertTrue();
      expect((await f.repository.load()).extensions?.skills.length).assertEqual(initialSkillCount);
      expect(active(await f.repository.load()).messages[0].skillPrompt).assertEqual(sent);
      f.provider.respond = async () => reply();
      f.session.setDraft('continue'); await f.session.send();
      expect(f.provider.requests[1].messages.some((message) => message.content === sent)).assertTrue();
    });
  });
}
