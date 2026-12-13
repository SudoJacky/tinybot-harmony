import { applyCollaborationUpdate, collaborationUpdate, CollaborationAction, CollaborationControls, CollaborationOptions, CollaborationPacket, CollaborationOutput,
  CollaborationMessage, CollaborationStepUpdate, CollaborationThread, MAX_PACKET_CHARS } from '../model/DeviceCollaboration';
import { AgentStep } from '../model/Agent';
import { Diagnostics } from '../model/Diagnostics';
import { t } from '../model/I18n';
import { Cancellation } from './Cancellation';
import { SessionEvent, SessionStreamUpdate } from './SessionContracts';
import { SessionService } from './SessionService';

export interface CollaborationLink {
  send(packet: CollaborationPacket): Promise<void>;
  close(error?: Error): void;
}
interface PendingCommand { key: string; retryKey: string; resolve: (id: string) => void; reject: (error: Error) => void; timer: number; }
interface OutputFeed { epoch: string; seq: number; value: CollaborationOutput; history: CollaborationPacket[]; size: number; }
interface Viewer {
  link: CollaborationLink; admission: Cancellation; thread: string; watch: string; epoch: string; seq: number;
  catalog: number; sending: boolean;
}
interface UnconfirmedCommand { id: string; text: string; }
interface RemoteView { epoch: string; seq: number; output: CollaborationOutput; }

@Observed
export class CollaborationSessions {
  selected: string = '';
  threadId: string = '';
  threads: CollaborationThread[] = [];
  controls?: CollaborationControls;
  messages: CollaborationMessage[] = [];
  current?: CollaborationThread;
  draft: string = '';
  busy: boolean = false;
  online: boolean = false;
  runningDevices: string[] = [];
  error: string = '';
  onViewChanged: (from?: number) => void = () => {};
  private session?: SessionService;
  private unsubscribe?: () => void;
  private viewers: Map<string, Viewer> = new Map();
  private feeds: Map<string, OutputFeed> = new Map();
  private catalogs: Map<string, CollaborationThread[]> = new Map();
  private controlCatalogs: Map<string, CollaborationControls> = new Map();
  private catalog: CollaborationThread[] = [];
  private localControls?: CollaborationControls;
  private revision: number = 0;
  private unconfirmed: Map<string, UnconfirmedCommand> = new Map();
  private readonly streamBatch: Map<string, SessionStreamUpdate> = new Map();
  private timer: number = -1;
  private stopStream?: () => void;
  private watchId: string = '';
  private remote?: RemoteView;
  private drafts: Map<string, string> = new Map();
  private pending: Map<string, PendingCommand> = new Map();
  private createId: () => string;

  constructor(createId: () => string) { this.createId = createId; }
  get hasCatalog(): boolean { return this.catalogs.has(this.selected); }
  attach(session: SessionService): void {
    if (session === this.session) { return; }
    this.unsubscribe?.(); this.stopStream?.(); this.stopStream = undefined; this.session = session;
    this.unsubscribe = session.subscribe((event) => this.changed(event));
  }
  connect(key: string, link: CollaborationLink): void {
    this.disconnect(key);
    const viewer: Viewer = { link, admission: new Cancellation(), thread: '', watch: '', epoch: '', seq: 0,
      catalog: -1, sending: false };
    this.viewers.set(key, viewer);
    if (!this.stopStream) { this.stopStream = this.session!.subscribeDeviceStream(update => this.queue(update)); }
    this.refreshCatalog();
    this.publish();
    if (this.selected === key) { this.online = true; this.subscribe(); this.onViewChanged(); }
  }
  disconnect(key: string): void {
    this.viewers.get(key)?.admission.cancel(); this.viewers.delete(key);
    this.controlCatalogs.delete(key);
    if (this.selected === key) { this.online = false; this.controls = undefined; this.onViewChanged(); }
    for (const id of this.pending.keys()) {
      const item = this.pending.get(id)!;
      if (item.key === key) {
        clearTimeout(item.timer); this.pending.delete(id);
        item.reject(new Error(t('未收到执行端确认，请先检查会话状态，避免重复提交。')));
      }
    }
    this.prune();
    if (!this.viewers.size) {
      this.stopStream?.(); this.stopStream = undefined; clearTimeout(this.timer); this.timer = -1; this.streamBatch.clear();
    }
  }
  clear(): void {
    for (const key of Array.from(this.viewers.keys())) { this.disconnect(key); }
    this.select('', ''); this.drafts.clear(); this.unconfirmed.clear(); this.catalogs.clear(); this.controlCatalogs.clear(); this.runningDevices = []; this.error = '';
  }
  select(key: string, thread: string = ''): void {
    if (key === this.selected && thread === this.threadId) { return; }
    this.drafts.set(this.selected + '/' + this.threadId, this.draft);
    if (this.selected !== key && this.threadId) {
      this.transmit(this.selected, { version: 2, kind: 'watch', threadId: '', watchId: this.createId() });
    }
    this.selected = key; this.threadId = thread; this.threads = this.catalogs.get(key) || [];
    this.controls = this.controlCatalogs.get(key);
    this.online = this.viewers.has(key); this.remote = undefined; this.messages = []; this.current = undefined;
    this.error = ''; this.draft = this.drafts.get(key + '/' + thread) || ''; this.subscribe(); this.onViewChanged();
  }
  private subscribe(): void {
    this.watchId = this.createId();
    this.transmit(this.selected, { version: 2, kind: 'watch', threadId: this.threadId, watchId: this.watchId,
      epoch: this.remote?.epoch, seq: this.remote?.seq });
  }
  private transmit(key: string, packet: CollaborationPacket): void {
    const link = this.viewers.get(key)?.link;
    if (link) { link.send(packet).catch((error: Error) => link.close(error)); }
  }
  async command(action: CollaborationAction, submitted?: string, options?: CollaborationOptions): Promise<string | undefined> {
    const key = this.selected; const thread = this.threadId; const input = submitted ?? this.draft;
    if (this.busy || !this.online || (action === 'send' && !input.trim())) { return; }
    this.busy = true; this.error = ''; this.onViewChanged();
    try {
      const retryKey = key + '/' + (action === 'create' ? '' : thread) + '/' + action;
      const previous = this.unconfirmed.get(retryKey);
      const text = action === 'send' ? input : options ? JSON.stringify(options) : '';
      const id = previous?.text === text ? previous.id : this.createId();
      if (action !== 'stop') { this.unconfirmed.set(retryKey, { id, text }); }
      const result = await new Promise<string>((resolve, reject) => {
        const timer = setTimeout(() => {
          this.pending.delete(id); reject(new Error(t('未收到执行端确认，请先检查会话状态，避免重复提交。')));
        }, 20000);
        this.pending.set(id, { key, retryKey, resolve, reject, timer });
        this.transmit(key, { version: 2, kind: 'command', requestId: id, action, threadId: thread,
          text: action === 'send' ? input : undefined, options });
      });
      if (this.selected === key && this.threadId === thread) {
        if (action === 'create') {
          const draft = this.draft;
          if (!thread) { this.draft = ''; }
          this.select(key, result);
          if (!thread && this.draft === '') { this.draft = draft; }
        }
        if (action === 'send' && this.draft === input) { this.draft = ''; }
      } else if (action === 'send' && this.drafts.get(key + '/' + thread) === input) { this.drafts.delete(key + '/' + thread); }
      return result;
    } catch (error) {
      if (this.selected === key) { this.error = (error as Error).message; }
      return undefined;
    } finally { this.busy = false; this.onViewChanged(); }
  }
  receive(key: string, packet: CollaborationPacket): void {
    const viewer = this.viewers.get(key);
    if (!viewer) { return; }
    switch (packet.kind) {
      case 'command':
        this.execute(viewer, packet); break;
      case 'receipt': {
        const item = this.pending.get(packet.requestId || '');
        if (!item || item.key !== key) { return; }
        this.pending.delete(packet.requestId!); this.unconfirmed.delete(item.retryKey); clearTimeout(item.timer);
        if (packet.error) { item.reject(new Error(packet.error)); } else { item.resolve(packet.threadId || ''); }
        break;
      }
      case 'watch':
        if (typeof packet.threadId !== 'string' || !packet.watchId) { throw new Error('Invalid watch'); }
        viewer.thread = packet.threadId; viewer.watch = packet.watchId; viewer.epoch = packet.epoch || ''; viewer.seq = packet.seq || 0;
        this.prune(); this.pump(viewer); break;
      case 'catalog':
        if (!Array.isArray(packet.threads)) { throw new Error('Invalid catalog'); }
        this.catalogs.set(key, packet.threads);
        if (packet.controls && Array.isArray(packet.controls.models) && packet.controls.defaults) { this.controlCatalogs.set(key, packet.controls); }
        else { this.controlCatalogs.delete(key); }
        const running = packet.threads.some(thread => thread.phase === 'running');
        if (this.runningDevices.includes(key) !== running) {
          this.runningDevices = running ? this.runningDevices.concat(key) : this.runningDevices.filter(device => device !== key);
        }
        if (this.selected === key) { this.threads = packet.threads; this.controls = this.controlCatalogs.get(key); this.onViewChanged(); }
        break;
      case 'output':
        if (key !== this.selected || packet.watchId !== this.watchId) { return; }
        if (packet.error) { this.error = packet.error; this.onViewChanged(); return; }
        if (packet.output?.thread.id !== this.threadId || !packet.epoch || !Number.isSafeInteger(packet.seq)) { throw new Error('Invalid output'); }
        if (!packet.snapshot && (this.remote?.epoch !== packet.epoch || this.remote.seq + 1 !== packet.seq)) {
          this.remote = undefined; this.subscribe(); return;
        }
        const value = applyCollaborationUpdate(packet.snapshot ? undefined : this.remote?.output, packet);
        this.remote = { epoch: packet.epoch, seq: packet.seq!, output: value };
        this.current = value.thread;
        this.messages = value.messages;
        this.onViewChanged(packet.snapshot ? 0 : packet.from ?? 0);
        break;
      default: throw new Error('Unexpected collaboration packet');
    }
  }
  private async execute(viewer: Viewer, packet: CollaborationPacket): Promise<void> {
    const started = Date.now();
    const id = packet.requestId || '';
    const reply: CollaborationPacket = { version: 2, kind: 'receipt', requestId: id, threadId: packet.threadId };
    try {
      if (!/^[a-zA-Z0-9_-]{1,80}$/.test(id)) { throw new Error('Invalid command ID'); }
      const session = this.session!;
      if (packet.action === 'create') { reply.threadId = await session.createCollaborationThread('remote-' + id, packet.options); }
      else if (!session.hasCollaborationThread(packet.threadId)) { throw new Error(t('协同会话已不存在。')); }
      else if (packet.action === 'configure' && packet.options && (packet.options.model || packet.options.approval !== undefined)) {
        await session.configureCollaborationThread(packet.threadId!, packet.options, viewer.admission);
      }
      else if (packet.action === 'stop') { await session.stop(undefined, packet.threadId); }
      else if (packet.action === 'send' && typeof packet.text === 'string') {
        await session.submitCollaborationInput(packet.threadId!, packet.text, id, viewer.admission);
      } else { throw new Error('Invalid command'); }
      Diagnostics.log('info', 'collaboration', 'admitted', { action: packet.action, durationMs: Date.now() - started });
    } catch (error) {
      reply.error = (error as Error).message; Diagnostics.log('warn', 'collaboration', 'command_failed', {}, error as Error);
    }
    if (!viewer.admission.cancelled) { viewer.link.send(reply).catch((error: Error) => viewer.link.close(error)); }
  }
  private refreshCatalog(event?: SessionEvent): void {
    let threads = this.catalog;
    const id = event?.threadId;
    if (id) {
      const item = this.session!.collaborationThread(id);
      const index = threads.findIndex((entry) => entry.id === id);
      const first = event?.transcript?.moveToFront === true;
      if (!item && index >= 0) { threads = threads.filter((entry) => entry.id !== id); }
      else if (item && (index < 0 || (first && index > 0))) {
        threads = [item].concat(threads.filter((entry) => entry.id !== id));
      } else if (item && JSON.stringify(item) !== JSON.stringify(threads[index])) {
        threads = threads.slice(); threads[index] = item;
      }
    } else {
      const next = this.session!.collaborationThreads();
      if (JSON.stringify(next) !== JSON.stringify(threads)) { threads = next; }
    }
    const controls = this.session!.collaborationControls();
    if (threads !== this.catalog || JSON.stringify(controls) !== JSON.stringify(this.localControls)) {
      this.catalog = threads; this.localControls = controls; this.revision++;
    }
  }
  private changed(event: SessionEvent): void {
    if (!this.viewers.size) { return; }
    if (event.kind === 'stream') { return; }
    this.flushStreams();
    if (!['preferences', 'draft', 'selection'].includes(event.kind) && (!event.modelSelection || event.modelSelection.model)) {
      this.refreshCatalog(event);
      for (const id of this.feeds.keys()) {
        const feed = this.feeds.get(id)!;
        if (event.threadId && event.threadId !== id) { continue; }
        const summary = this.catalog.find((item) => item.id === id);
        if (!summary) { this.feeds.delete(id); continue; }
        this.updateFeed(id, feed, summary, event);
      }
    }
    this.publish();
  }
  private updateFeed(id: string, feed: OutputFeed, summary: CollaborationThread, event: SessionEvent): void {
    const messages = feed.value.messages;
    const length = messages.length;
    let from = length;
    if (event.kind === 'snapshot') { from = 0; }
    else if (event.transcript) { from = event.transcript.start; }
    else if (event.kind === 'message' || event.kind === 'tool') {
      const messageId = event.message?.id ?? event.messageId;
      from = messages[length - 1]?.id === messageId ? length - 1 : messages.findIndex((message) => message.id === messageId);
      if (from < 0) { throw new Error('Collaboration event has no matching message'); }
    }
    const value: CollaborationOutput = from === length && !event.transcript && event.kind !== 'snapshot' ?
      { thread: summary, messages: [] } : this.session!.collaborationOutput(id, from);
    const change = collaborationUpdate(feed.value, value, from);
    if (!change) { return; }
    feed.value.thread = value.thread;
    let position = from;
    for (const message of value.messages) { messages[position++] = message; }
    messages.length = position;
    this.record(feed, change);
  }
  private queue(update: SessionStreamUpdate): void {
    if (!this.feeds.has(update.threadId)) { return; }
    const before = this.streamBatch.get(update.threadId);
    if (before && before.messageId === update.messageId && before.step === update.step) {
      if (update.content !== undefined) { before.content = update.content; }
      if (update.stepContent !== undefined) { before.stepContent = update.stepContent; }
      if (update.reasoningContent !== undefined) { before.reasoningContent = update.reasoningContent; }
    } else {
      if (before) { this.flushStreams(); }
      this.streamBatch.set(update.threadId, { threadId: update.threadId, messageId: update.messageId, step: update.step,
        content: update.content, stepContent: update.stepContent, reasoningContent: update.reasoningContent });
    }
    if (this.timer < 0) { this.timer = setTimeout(() => { this.flushStreams(); this.publish(); }, 32); }
  }
  private flushStreams(): void {
    clearTimeout(this.timer); this.timer = -1;
    for (const update of this.streamBatch.values()) { this.stream(update); }
    this.streamBatch.clear();
  }
  private stream(update: SessionStreamUpdate): void {
    const feed = this.feeds.get(update.threadId);
    if (!feed) { return; }
    const index = feed.value.messages.length - 1; const last = feed.value.messages[index];
    if (!last || last.id !== update.messageId) { return; }
    const text = update.content ?? last.content;
    const thinking = last.thinking || !!update.reasoningContent;
    const steps = last.steps?.slice();
    let stepUpdate: CollaborationStepUpdate | undefined;
    if (steps && update.step <= steps.length && (update.stepContent !== undefined || update.reasoningContent !== undefined)) {
      const before: AgentStep = steps[update.step] || { content: '', tools: [] };
      const content = update.stepContent ?? before.content;
      const oldReasoning = before.reasoningContent || '';
      const reasoning = update.reasoningContent ?? oldReasoning;
      if (content !== before.content || reasoning !== oldReasoning) {
        const contentOffset = content.startsWith(before.content) ? before.content.length : undefined;
        const reasoningOffset = reasoning.startsWith(oldReasoning) ? oldReasoning.length : undefined;
        stepUpdate = { index: update.step, content: contentOffset === undefined ? content : content.slice(contentOffset),
          contentOffset, reasoning: reasoningOffset === undefined ? reasoning : reasoning.slice(reasoningOffset), reasoningOffset };
        steps[update.step] = { content, reasoningContent: reasoning, tools: before.tools,
          requestError: before.requestError, retries: before.retries, usage: before.usage };
      }
    }
    if (text === last.content && thinking === last.thinking && !stepUpdate) { return; }
    const offset = text.startsWith(last.content) ? last.content.length : undefined;
    const message: CollaborationMessage = { id: last.id, role: last.role, status: last.status, error: last.error,
      tools: last.tools, thinking, content: offset === undefined ? text : text.slice(offset), contentOffset: offset,
      steps: stepUpdate ? undefined : last.steps, stepUpdate, modelRef: last.modelRef };
    feed.value.messages[index] = { id: last.id, role: last.role, status: last.status, error: last.error,
      tools: last.tools, content: text, thinking, steps, modelRef: last.modelRef };
    this.record(feed, { version: 2, kind: 'output', from: index, output: { thread: feed.value.thread, messages: [message] } });
  }
  private record(feed: OutputFeed, packet: CollaborationPacket): void {
    packet.epoch = feed.epoch; packet.seq = ++feed.seq;
    feed.history.push(packet); feed.size += JSON.stringify(packet).length;
    while (feed.history.length > 64 || feed.size > 256 * 1024) { feed.size -= JSON.stringify(feed.history.shift()!).length; }
  }
  private prune(): void {
    for (const id of this.feeds.keys()) {
      if (!Array.from(this.viewers.values()).some(viewer => viewer.thread === id)) { this.feeds.delete(id); }
    }
  }
  private publish(): void { for (const viewer of this.viewers.values()) { this.pump(viewer); } }
  private next(viewer: Viewer): CollaborationPacket | undefined {
    if (viewer.catalog !== this.revision) {
      viewer.catalog = this.revision;
      return { version: 2, kind: 'catalog', threads: this.catalog, controls: this.localControls };
    }
    if (!viewer.thread) { return undefined; }
    let feed = this.feeds.get(viewer.thread);
    if (!feed) {
      if (!this.catalog.some(item => item.id === viewer.thread)) {
        viewer.thread = ''; return { version: 2, kind: 'output', watchId: viewer.watch, error: t('协同会话已不存在。') };
      }
      feed = { epoch: this.createId(), seq: 0, value: this.session!.collaborationOutput(viewer.thread), history: [], size: 0 };
      this.feeds.set(viewer.thread, feed);
    }
    if (feed.epoch === viewer.epoch && viewer.seq === feed.seq) { return undefined; }
    const change = feed.epoch === viewer.epoch ? feed.history.find(item => item.seq === viewer.seq + 1) : undefined;
    viewer.epoch = feed.epoch; viewer.seq = change?.seq ?? feed.seq;
    if (change) { return { version: 2, kind: 'output', watchId: viewer.watch, epoch: change.epoch, seq: change.seq, from: change.from, output: change.output }; }
    Diagnostics.log('debug', 'collaboration', 'snapshot_sent', { revision: feed.seq });
    return { kind: 'output', version: 2, epoch: feed.epoch, seq: feed.seq, snapshot: true, watchId: viewer.watch,
      output: { thread: feed.value.thread, messages: feed.value.messages.slice() } };
  }
  private async pump(viewer: Viewer): Promise<void> {
    if (viewer.sending) { return; }
    viewer.sending = true;
    try {
      while (!viewer.admission.cancelled) {
        if (viewer.thread && !this.feeds.has(viewer.thread) && this.catalog.some((item) => item.id === viewer.thread)) {
          const id = viewer.thread;
          await this.session!.loadHistory(id);
          if (viewer.admission.cancelled || viewer.thread !== id) { continue; }
        }
        const packet = this.next(viewer);
        if (!packet) { break; }
        if (packet.kind === 'output' && JSON.stringify(packet).length > MAX_PACKET_CHARS) {
          viewer.thread = ''; this.prune();
          await viewer.link.send({ version: 2, kind: 'output', watchId: viewer.watch, error: t('此会话超出设备协同传输上限。') });
        } else { await viewer.link.send(packet); }
      }
    } catch (error) { viewer.link.close(error as Error); }
    finally { viewer.sending = false; }
  }
}
