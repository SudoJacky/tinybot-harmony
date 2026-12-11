import { CollaborationControls, CollaborationHistoryEntry, CollaborationMessage, CollaborationOptions, GroupDevice, collaborationHistoryId } from '../model/DeviceCollaboration';
import { MessageData } from '../model/Conversation';
import { AgentStep, ToolExecution } from '../model/Agent';
import { Diagnostics } from '../model/Diagnostics';
import { InputMode } from '../model/PendingInput';
import { ModelChoice, ModelReference } from '../model/ProviderProfiles';
import { ToolApprovalMode, toolApprovalMode } from '../model/ToolApprovalMode';
import { t } from '../model/I18n';
import { CollaborationHistory } from '../services/CollaborationHistory';
import { CollaborationSessions } from '../services/CollaborationSessions';
import { ChatViewModel, MessageViewModel } from './ChatViewModel';

function messageData(message: CollaborationMessage): MessageData {
  // Older peers send a flat list of tool names and states.
  const steps: AgentStep[] = message.steps || [];
  if (message.steps === undefined && message.tools.length > 0) {
    steps.push({ content: '', tools: message.tools.map((tool): ToolExecution => ({
      call: { id: tool.id, type: 'function', function: { name: tool.name, arguments: '{}' } }, status: tool.status, output: ''
    })) });
  }
  return { id: message.id, role: message.role, content: message.content, error: message.error,
    status: message.status, steps, modelRef: message.modelRef };
}

@Observed
export class CollaborationChatViewModel extends ChatViewModel {
  device?: GroupDevice;
  history: CollaborationHistoryEntry[] = [];
  historyError: string = '';
  online: boolean = false;
  threadId: string = '';
  private store?: CollaborationHistory;
  private started: boolean = false;
  private writes: Promise<void> = Promise.resolve();
  private readonly sessions: CollaborationSessions;
  private remoteControls?: CollaborationControls;
  private draftOptions: Map<string, CollaborationOptions> = new Map();

  constructor(sessions: CollaborationSessions) {
    super();
    this.sessions = sessions;
    this.sessions.onViewChanged = (from?: number) => this.projectRemote(from);
  }

  async loadHistory(store: CollaborationHistory): Promise<void> {
    if (this.store) { return; }
    this.store = store;
    this.writes = this.writes.then(async () => {
      const rows = await store.load();
      this.history = rows.sort((a, b) => b.updatedAt - a.updatedAt);
    }).catch((error: Error) => this.reportHistoryError(error));
    await this.writes;
  }

  open(device: GroupDevice, thread: string = '', draft?: string): void {
    this.device = device;
    this.threadId = thread;
    this.visibleMessageCount = 60;
    this.sessions.select(device.key, thread);
    if (draft !== undefined && !this.sessions.draft) { this.sessions.draft = draft; }
    this.projectRemote(0);
  }

  close(): void {
    if (!this.device) { return; }
    this.device = undefined;
    this.threadId = '';
    this.ready = false;
    this.active.messages = [];
    this.sessions.select('');
  }

  override get configured(): boolean { return true; }
  override get modelChoices(): ModelChoice[] { return this.remoteControls?.models || []; }
  override get defaultChatModel(): ModelReference | undefined { return this.remoteControls?.defaults.model; }
  override get chatControlsAvailable(): boolean { return this.remoteControls !== undefined; }
  override get currentModelLabel(): string { return this.active.modelRef?.modelId || this.sessions.current?.model || t('执行端模型'); }
  override get canQueueInput(): boolean { return this.online && !this.busy && !!this.threadId; }

  override selectModel(providerId: string, modelId: string): Promise<boolean> {
    return this.configure({ model: { providerId, modelId } });
  }

  override setToolApprovalMode(mode: ToolApprovalMode): Promise<boolean> { return this.configure({ approval: mode }); }

  private async configure(options: CollaborationOptions): Promise<boolean> {
    const device = this.device;
    if (!device || !this.online || !this.remoteControls || this.busy || this.generating) { return false; }
    if (this.threadId) { return !!await this.sessions.command('configure', undefined, options); }
    const draft = this.draftOptions.get(device.key);
    this.draftOptions.set(device.key, { model: options.model ?? draft?.model, approval: options.approval ?? draft?.approval });
    this.projectRemote();
    return true;
  }
  override setDraft(text: string, threadId: string = this.active.id): void {
    if (this.device?.key !== this.sessions.selected || threadId !== this.active.id) { return; }
    this.sessions.draft = text; this.draft = text;
  }

  override async send(onUpdate: () => void): Promise<void> {
    const device = this.device;
    const input = this.draft;
    if (!device || !input.trim() || !this.online || this.started || this.sessions.busy) { return; }
    this.started = true;
    this.busy = true;
    try {
      let thread = this.threadId;
      if (!thread) {
        const options = this.draftOptions.get(device.key);
        if (options && !this.remoteControls) { this.sessions.error = t('执行设备尚不支持远端会话设置'); return; }
        const id = await this.sessions.command('create', undefined, options);
        if (!id) { return; }
        this.draftOptions.delete(device.key);
        thread = id;
        await this.remember(device, thread, this.device?.key === device.key && this.threadId === thread ? this.active.title : t('新对话'));
      }
      if (this.device?.key !== device.key || this.sessions.threadId !== thread || this.sessions.selected !== device.key) { return; }
      const title = this.active.title;
      const submitted = await this.sessions.command('send', input);
      if (!submitted) { return; }
      const stillOpen = this.device?.key === device.key && this.threadId === thread;
      if (stillOpen) { onUpdate(); }
      await this.remember(device, thread, stillOpen ? this.active.title : title);
    } finally { this.started = false; this.projectRemote(); }
  }

  override async enqueueInput(mode: InputMode): Promise<void> {
    if (mode === 'followUp') { await this.send(() => {}); }
  }

  override async stop(): Promise<void> { await this.sessions.command('stop'); }

  private projectRemote(from?: number): void {
    if (!this.device) { return; }
    const connected = this.sessions.selected === this.device.key;
    if (connected) { this.threadId = this.sessions.threadId; }
    const id = collaborationHistoryId(this.device.key, this.threadId);
    const history = this.history.find((entry) => entry.id === id);
    const current = connected ? this.sessions.current : undefined;
    const changed = id !== this.active.id;
    this.ready = true;
    this.online = connected && this.sessions.online;
    this.remoteControls = this.online ? this.sessions.controls : undefined;
    this.canNavigate = this.online;
    this.busy = this.started || this.sessions.busy || (this.online && !!this.threadId && !current && !this.sessions.error);
    this.generating = this.online && current?.phase === 'running';
    this.error = !this.online ? t('设备离线') : this.sessions.error ||
      (current?.waiting ? t('等待执行设备确认') : current?.status === 'stopped' ? '' : current?.error || '');
    if (connected) { this.draft = this.sessions.draft; }
    this.active.id = id; this.active.title = current?.title || history?.title || t('新对话');
    this.active.updatedAt = current?.updatedAt || history?.updatedAt || 0;
    const summary = this.threadId ? this.sessions.threads.find((item) => item.id === this.threadId) || current : undefined;
    const draft = this.threadId ? undefined : this.draftOptions.get(this.device.key);
    const model = this.threadId ? summary?.modelRef : draft?.model ?? this.defaultChatModel;
    if (this.active.modelRef?.providerId !== model?.providerId || this.active.modelRef?.modelId !== model?.modelId) { this.active.modelRef = model; }
    this.active.toolApprovalMode = toolApprovalMode(this.threadId ? summary?.approval : draft?.approval ?? this.remoteControls?.defaults.approval);
    if (changed || from !== undefined) {
      const start = changed ? 0 : from ?? 0;
      const existing = changed ? [] : this.active.messages;
      const messages = connected ? this.sessions.messages : [];
      // The shared chat observes each row. Replace the list only when its membership changes.
      let next = changed || existing.length !== messages.length ? existing.slice(0, start) : undefined;
      for (let index = start; index < messages.length; index++) {
        const data = messageData(messages[index]);
        const previous = existing[index];
        if (previous?.id === data.id) {
          previous.update(data);
          next?.push(previous);
        } else {
          if (!next) { next = existing.slice(0, index); }
          next.push(new MessageViewModel(data));
        }
      }
      if (next) { this.active.messages = next; }
    }
    if (current && history && (current.title !== history.title || this.device.name !== history.deviceName || this.device.form !== history.form)) {
      this.saveHistory({ id: history.id, device: history.device, deviceName: this.device.name,
        form: this.device.form, thread: history.thread, title: current.title, updatedAt: history.updatedAt }, false);
    }
  }

  private remember(device: GroupDevice, thread: string, title: string): Promise<void> {
    return this.saveHistory({ id: collaborationHistoryId(device.key, thread), device: device.key, deviceName: device.name,
      form: device.form, thread, title, updatedAt: Date.now() });
  }

  async removeHistory(id: string): Promise<void> {
    const operation = this.writes.then(async () => {
      if (!this.store) { throw new Error(t('远端历史暂时不可用')); }
      await this.store.remove(id);
      this.history = this.history.filter((entry) => entry.id !== id);
      this.historyError = '';
    });
    this.writes = operation.catch((error: Error) => this.reportHistoryError(error));
    await this.writes;
  }

  private saveHistory(entry: CollaborationHistoryEntry, insert: boolean = true): Promise<void> {
    const operation = this.writes.then(async () => {
      const old = this.history.find((item) => item.id === entry.id);
      if (!old && !insert) { return; }
      if (old && JSON.stringify(old) === JSON.stringify(entry)) { return; }
      if (!this.store) { throw new Error(t('远端历史暂时不可用')); }
      await this.store.save(entry);
      this.history = [entry].concat(this.history.filter((item) => item.id !== entry.id)).sort((a, b) => b.updatedAt - a.updatedAt);
      this.historyError = '';
    });
    this.writes = operation.catch((error: Error) => this.reportHistoryError(error));
    return this.writes;
  }

  private reportHistoryError(error: Error): void {
    this.historyError = t('无法保存或读取远端会话历史');
    Diagnostics.log('warn', 'collaboration', 'history_failed', undefined, error);
  }
}
