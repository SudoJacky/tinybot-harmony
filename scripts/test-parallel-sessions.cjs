// Source-only behavioral regressions: real session/runtime/viewmodel, deterministic network and ordered storage.
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm'), assert = require('node:assert/strict');
const { compileModule } = require('./arkts-test.cjs');
const root = path.resolve(__dirname, '../entry/src/main/ets'), cache = new Map();
function load(name) {
  const file = path.resolve(name.endsWith('.ets') ? name : name + '.ets');
  if (cache.has(file)) return cache.get(file);
  const exports = {}; cache.set(file, exports);
  vm.runInNewContext(compileModule(fs.readFileSync(file, 'utf8'), { decorators: true }), { exports, console, setTimeout, clearTimeout, Observed: x => x,
    require: id => id.startsWith('@kit.') ? {} : load(path.resolve(path.dirname(file), id)) }, { filename: file });
  return exports;
}
const from = name => load(path.join(root, name));
const { emptyData, parseAppData } = from('model/Conversation');
const { defaultProductivity } = from('model/Productivity');
const { defaultAssistantOptions } = from('model/AssistantOptions');
const { modelConfig } = from('model/ProviderProfiles');
const { ProviderRegistry } = from('services/providers/ProviderRegistry');
const { AgentRuntime } = from('services/AgentRuntime');
const { SessionService } = from('services/SessionService');
const { ChatViewModel, MessageViewModel } = from('viewmodel/ChatViewModel');
const { Cancellation, RunCancelledError } = from('services/Cancellation');
const { ToolApproval } = from('services/ToolApproval');
const { BrowserSession } = from('services/BrowserSession');
const copy = value => JSON.parse(JSON.stringify(value));
const gate = () => { let open; const promise = new Promise(resolve => { open = resolve; }); return { promise, open }; };
async function until(check) {
  for (let i = 0; i < 100; i++) { if (check()) return; await new Promise(resolve => setTimeout(resolve, 1)); }
  assert.ok(check(), 'Expected asynchronous operation did not reach its barrier');
}
async function fixture(configure = () => {}, approval, requestStreamFrame) {
  const data = emptyData();
  const profile = { id: 'test', name: 'Test', protocol: 'chat-completions', baseUrl: 'https://example.com/v1',
    credentialAlias: '', noApiKey: true, enabled: true, models: ['model-a', 'model-b'], contextWindow: 32768 };
  data.productivity = defaultProductivity(); data.productivity.options = defaultAssistantOptions(); data.productivity.options.autoMemory = false;
  data.providerProfiles = [profile]; data.config = modelConfig([profile], { providerId: 'test', modelId: 'model-a' }, data.config);
  data.threads = ['a', 'b'].map(id => ({ id, title: id, titleEdited: true, updatedAt: 1,
    messages: [], draft: '', pendingInputs: [], modelRef: { providerId: 'test', modelId: 'model-a' } }));
  data.activeThreadId = 'a';
  configure(data);
  let sequence = 0, pending = Promise.resolve(); const errors = [], requests = [], writeScopes = [], writeCheckpoints = [];
  const repository = { saved: JSON.stringify(data), beforeSave: async () => {}, load: async () => parseAppData(repository.saved),
    save(value, threadIds, checkpoints) {
      writeScopes.push(threadIds === undefined ? undefined : Array.from(threadIds));
      writeCheckpoints.push(checkpoints === undefined ? undefined : copy(checkpoints));
      const captured = JSON.stringify(value);
      const result = pending.catch(() => {}).then(async () => { await repository.beforeSave(JSON.parse(captured)); repository.saved = captured; });
      pending = result; return result;
    } };
  const provider = { info: { id: 'test', name: 'Test', protocol: 'test', defaultBaseUrl: '', defaultModel: 'model-a' },
    endpoint: () => 'https://example.com',
    stream(request, cancellation, onText, onReasoning) {
      return new Promise((resolve, reject) => {
        const remove = cancellation.onCancel(() => reject(new RunCancelledError()));
        requests.push({ request, cancellation, text: onText, reasoning: onReasoning,
          finish(content, toolCalls = [], reasoningContent) { remove(); resolve({ content, toolCalls, reasoningContent }); } });
      });
    } };
  const providers = new ProviderRegistry(); providers.register(provider);
  const credentials = { read: async () => '', write: async () => {}, remove: async () => {} };
  const resources = { createId: () => 'id-' + ++sequence, ensureWorkspace: async () => {},
    configureProviders: () => {}, reportError: (event, error) => errors.push({ event, error }),
    tools: () => ({ definitions: () => [], execute: async () => 'ok' }) };
  const createSession = () => new SessionService(repository, new AgentRuntime(providers, credentials), credentials, resources, approval, requestStreamFrame);
  const session = createSession();
  const app = new ChatViewModel(); await app.initialize(session);
  return { session, app, repository, requests, resources, errors, writeScopes, writeCheckpoints, createSession };
}
function thread(f, id, saved = false) { return (saved ? JSON.parse(f.repository.saved) : f.session.snapshot()).threads.find(t => t.id === id); }
async function start(f, id, prompt = id) {
  assert.equal(await f.session.selectThread(id), true);
  f.session.setDraft(prompt);
  return { done: f.session.send() };
}
function legacyTeam(id, ownerMessageId) {
  const task = { id: 'analyse', title: 'Review files', memberId: 'reader', instructions: 'Review the report', dependencies: [] };
  return { id, ownerMessageId, sequence: 1, goal: 'Older Team run', members: [{ id: 'reader', name: 'Reader', instructions: 'Review', toolProfile: 'review' }],
    concurrency: 1, model: { providerId: 'test', modelId: 'model-a' }, revision: 4, status: 'completed', error: '', createdAt: 900,
    finalTaskId: '', planning: { content: 'Original plan', steps: [] }, tasks: [{ task, status: 'succeeded', attempts: [
      { id: 'try-1', status: 'failed', startedAt: 901, finishedAt: 902, error: 'Old error', turn: { content: 'Partial result', steps: [] } },
      { id: 'try-2', status: 'succeeded', startedAt: 903, finishedAt: 904, error: '',
        turn: { content: 'Final result', steps: [{ content: 'Read completed', tools: [{ call: { id: 'read-1', type: 'function',
          function: { name: 'read_file', arguments: '{"path":"result.txt"}' } }, status: 'complete', output: 'Original report' }] }] },
        handoff: { summary: 'Handoff summary', unresolved: ['Verify dates'], artifacts: [{ path: 'result.txt', content: 'Original snapshot' }], sequence: 1 } }
    ] }] };
}
async function turnCheckpoints() {
  const f = await fixture(data => { data.productivity.options.autoMemory = true; });
  const { done } = await start(f, 'a', 'First turn');
  await until(() => f.requests.length === 1);
  assert.equal(thread(f, 'a', true).messages.at(-1).status, 'generating');
  f.requests[0].finish('First answer');
  await done;
  const pending = thread(f, 'a', true).memoryPending;
  assert.equal(pending.length, 1);
  let staged = [];
  f.repository.beforeSave = async data => {
    const row = data.threads[0];
    if (row.memoryPending?.length === 2) {
      staged = row.memoryPending;
      throw Error('final checkpoint rejected');
    }
  };
  f.session.setDraft('Second turn');
  const send = f.session.send();
  await until(() => f.requests.length === 2);
  f.requests[1].finish('Second answer');
  await send;
  assert.equal(staged.length, 2);
  assert.equal(staged[1].answerId, thread(f, 'a').messages.at(-1).id);
  assert.equal(thread(f, 'a').messages.at(-1).status, 'failed');
  assert.equal(thread(f, 'a').queuePaused, true);
  assert.deepEqual(copy(thread(f, 'a').memoryPending), pending);
  f.repository.beforeSave = async () => {};
  await f.session.retrySave();
  assert.deepEqual(thread(f, 'a', true).memoryPending, pending);
  assert.equal(f.requests.length, 2);

  const rejected = await fixture(data => { data.productivity.options.autoMemory = true; });
  rejected.repository.beforeSave = async () => { throw Error('first checkpoint rejected'); };
  rejected.session.setDraft('Never dispatch');
  await rejected.session.send();
  assert.equal(rejected.requests.length, 0);
  assert.ok(!thread(rejected, 'a').memoryPending?.length);

  const guarded = await fixture(data => { data.productivity.options.autoMemory = true; });
  const run = await start(guarded, 'a', 'Test refusal');
  await until(() => guarded.requests.length === 1);
  guarded.requests[0].finish(from('model/ContentGuard').CONTENT_GUARD_REFUSAL);
  await run.done;
  const refused = thread(guarded, 'a', true);
  assert.equal(refused.queuePaused, true);
  assert.ok(!refused.memoryPending?.length);
  console.log('PASS initial and final checkpoint failure, retry, prior memory queue and guard refusal');
}

async function main() {
  await turnCheckpoints();
  {
    let projections = 0;
    const update = MessageViewModel.prototype.update;
    MessageViewModel.prototype.update = function(data) { projections++; return update.call(this, data); };
    try {
      const f = await fixture(data => {
        data.threads = Array.from({ length: 100 }, (_, chat) => ({ ...data.threads[0], id: 'cold-' + chat,
          messages: Array.from({ length: 50 }, (_, i) => ({ id: 'm-' + i, role: i % 2 ? 'assistant' : 'user',
            content: 'History for chat #' + chat, status: 'complete', error: '' })) }));
        data.activeThreadId = 'cold-0';
      });
      assert.equal(projections, 0);
      assert.deepEqual(Array.from(f.app.filteredThreads('chat #99', false), row => row.id), ['cold-99']);
      assert.equal(projections, 0, 'A full search does not allocate any message view models');
      for (let index = 0; index < f.app.active.records.length; index++) { assert.ok(f.app.active.messageAt(index)); }
      assert.equal(projections, 50);
      assert.equal(f.app.active.messageAt(0), f.app.active.message('m-0'));
      assert.equal(projections, 50, 'Accessing the same message reuses the projected row');
    } finally { MessageViewModel.prototype.update = update; }
    console.log('PASS 5,000 cold-start messages are searchable while only 50 requested rows are projected');
  }
  {
    const f = await fixture(data => {
      data.threads[0].messages = Array.from({ length: 2000 }, (_, i) => ({ id: 'm' + i,
        role: i % 2 ? 'assistant' : 'user', content: 'history', status: 'complete', error: '' }));
    });
    assert.equal(await f.app.openMessage('a', 'm1980'), true);
    assert.equal(f.app.visibleMessageCount, 60);
    assert.equal(f.app.historyWindowEnd, 0);
    assert.equal(await f.app.openMessage('a', 'm300'), true);
    assert.equal(f.app.visibleMessageCount, 60);
    assert.equal(f.app.historyWindowEnd, 331);
    f.app.setDraft('Keep this unsent');
    const request = f.app.messageSearchRequest;
    f.app.revealMessage('m1100', '  History  ');
    assert.equal(f.app.searchMessageId, 'm1100');
    assert.equal(f.app.searchQuery, 'History');
    assert.equal(f.app.historyWindowEnd, 1131);
    assert.equal(f.app.messageSearchRequest, request + 1);
    assert.equal(f.app.draft, 'Keep this unsent');
    f.app.revealMessage('m1100', 'a paraphrase', 'note');
    assert.equal(f.app.memorySearch, true);
    assert.equal(f.app.searchMemoryId, 'note');
    f.app.revealMessage('m1100', 'history');
    assert.equal(f.app.memorySearch, false);
    assert.equal(f.app.searchMemoryId, '');
    f.app.revealMessage('m300', '', 'second');
    assert.equal(await f.app.selectThread('b'), true);
    assert.equal(f.app.memorySearch, false);
    assert.equal(f.app.historyWindowEnd, 0);
    assert.equal(f.app.searchQuery, '');
    assert.equal(f.app.searchMessageId, '');
    console.log('PASS seeking recent and early search hits preserves a 60-message window');
  }
  {
    const f = await fixture();
    const app = f.app;
    const id = app.active.id;
    const item = { id: '1', sourceMessageId: 'm', sourceThreadId: id, threadId: '', content: 'Same text' };
    app.productivity.memories = [item, { ...item, id: '2', threadId: id },
      { ...item, id: '3', threadId: 'elsewhere' }, { ...item, id: '4', projectId: 'different' },
      { ...item, id: '5', sourceThreadId: 'elsewhere' }, { ...item, id: '6', sourceMessageId: 'other' },
      { ...item, id: '7', sourceMessageId: undefined }];
    assert.deepEqual(Array.from(app.sourceMemories(id, 'm'), item => item.id), ['1', '2']);
    assert.deepEqual(Array.from(app.sourceMemories(id), item => item.id), ['1', '2', '6']);
    assert.equal(app.sourceMemories('elsewhere', 'm').length, 0);
    app.productivity.memories = [];
    assert.equal(app.sourceMemories(id, 'm').length, 0);
    console.log('PASS source badges exclude unlinked memories, identical IDs in another thread and out-of-scope fork copies');
  }
  {
    const memory = { id: 'note', content: 'Take the train', sourceMessageId: 'ride', sourceThreadId: 'b',
      updatedAt: 1, threadId: 'b' };
    const f = await fixture(data => {
      data.productivity.memories.push(memory);
      data.threads[1].messages = [{ id: 'ride', role: 'user', content: 'train', status: 'complete', error: '' },
        { id: 'answer', role: 'assistant', content: 'OK', status: 'complete', error: '' }];
    });
    assert.equal(f.app.ready, true, f.app.error);
    await assert.rejects(f.app.openMemorySource({ ...memory, sourceThreadId: 'gone' }), /来源消息/);
    await assert.rejects(f.app.openMemorySource({ ...memory, sourceMessageId: 'old-version' }), /来源消息/);
    assert.equal(f.app.active.id, 'a', 'Broken links must not select an unrelated chat');
    await f.app.openMemorySource(memory);
    assert.equal(f.app.active.id, 'b');
    assert.equal(f.app.memorySearch, true);
    assert.equal(f.app.searchMessageId, 'ride');
    assert.equal(f.app.searchMemoryId, 'note');
    await f.app.openMemorySource({ ...memory, id: 'removed' });
    assert.equal(f.app.searchMemoryId, '', 'A deleted note must not highlight a different one from the same message');
    assert.equal(f.app.searchMessageId, 'ride');
    console.log('PASS source links validate the current version before switching chats and restore memory navigation');
    f.app.revealMessage('ride', 'TRAIN', 'note');
    const update = memories => f.app.saveProductivity({ ...f.app.productivity, memories });
    const sibling = { ...memory, id: 'newer', updatedAt: 2, content: 'Another train' };
    assert.equal(await update([memory, sibling]), true, f.app.error);
    assert.equal(f.app.searchQuery, 'TRAIN');
    assert.equal(await update([{ ...memory, updatedAt: 3, content: 'Take the bus' }, sibling]), true, f.app.error);
    assert.equal(f.app.searchQuery, '', 'A stale query should not follow an edit or select a different matching note');
    assert.equal(f.app.searchMemoryId, memory.id);
    assert.equal(f.app.searchMessageId, 'ride');
    assert.equal(await update([sibling]), true, f.app.error);
    assert.equal(f.app.searchMemoryId, '');
    assert.equal(f.app.searchMessageId, '');
    assert.equal(f.app.active.records[0].id, 'ride');
    console.log('PASS memory editing retains the selected note and deletion closes the locator without removing the message');
    f.app.revealMessage('ride', 'train', sibling.id);
    f.repository.beforeSave = async () => { throw Error('injected memory write failure'); };
    assert.equal(await update([]), false);
    assert.equal(f.app.searchQuery, 'train');
    assert.equal(f.app.searchMemoryId, sibling.id);
    assert.equal(f.app.searchMessageId, 'ride');
    assert.equal(f.app.sourceMemories('b', 'ride')[0].id, sibling.id);
    console.log('PASS failed memory removal preserves the saved note, query and current location');
  }
  {
    const f = await fixture();
    const app = f.app;
    const thread = app.active.id;
    const target = { kind:'slide', slide:1, slideId:'256', location:'Slide 1' };
    app.setDraft('Keep this text');
    await app.addFileAnnotation(thread, 'report.pptx', 'v1', target, 'Shorten');
    const initial = app.draftAnnotations;
    assert.equal(initial.length, 1);
    await app.addFileAnnotations(thread, 'report.pptx', 'v2', [{
      target: { ...target, slide:3, location:'Slide 3' }, revision:{ id:initial[0].id, version:'v1' }, comment:'Shorten'
    }]);
    assert.notEqual(app.draftAnnotations, initial);
    assert.equal(app.draftAnnotations[0].version, 'v2');
    assert.equal(app.draftAnnotations[0].slide, 3);
    await app.selectThread('b');
    assert.equal(app.draftAnnotations.length, 0);
    await app.selectThread(thread);
    assert.equal(app.draftAnnotations[0].version, 'v2');
    await app.editFileAnnotation(thread, initial[0].id);
    assert.equal(app.draftAnnotations.length, 0);
    assert.equal(app.draft, 'Keep this text');
    console.log('PASS workspace draft projection follows revisions, deletion and thread selection without changing text');
  }
  {
    const f = await fixture();
    const app = f.app;
    const first = app.active;
    const revision = app.historyStatusRevision;
    assert.equal(first.hasDraft, false);
    assert.equal(app.filteredThreads('moss', false).length, 0);
    app.setDraft('  Pick a Moss Green cover');
    assert.equal(first.hasDraft, true);
    assert.equal(app.historyStatusRevision, revision + 1);
    assert.equal(app.filteredThreads('moss g', false)[0], first, 'Invalidate an extended search miss');
    assert.equal(app.threadSearchMatch(first, 'MOSS').excerpt, 'Pick a Moss Green cover');
    app.setDraft('change to Indigo');
    assert.equal(app.historyStatusRevision, revision + 1, 'Typing inside a draft leaves the status groups alone');
    assert.equal(app.filteredThreads('moss', false).length, 0);
    assert.equal(await app.selectThread('b'), true);
    const hit = app.threadSearchMatch(first, 'indigo');
    assert.equal(hit.messageId, '');
    assert.equal(await app.openMessage('a', hit.messageId, 'indigo'), true);
    assert.equal(app.draft, 'change to Indigo');
    assert.equal(app.searchMessageId, '');
    app.setDraft('   ');
    assert.equal(first.hasDraft, false);
    assert.equal(app.filteredThreads('indigo', false).length, 0);
    await app.flushDraft();
    assert.equal(f.requests.length, 0);
    const file = { name: 'Palette.png', path: 'private-path', text: 'private-content' };
    first.attachments = [file];
    assert.equal(first.hasDraft, true);
    assert.equal(app.threadSearchMatch(first, ''), undefined);
    assert.equal(app.threadSearchMatch(first, '', 'draft').excerpt, 'Palette.png');
    assert.equal(first.searchDraft('palette').excerpt, 'Palette.png');
    assert.equal(first.searchDraft('private'), undefined);
    first.attachments = [];
    first.references = [{ title: 'Source title', content: 'private-reference' }];
    assert.equal(first.searchDraft('title').excerpt, 'Source title');
    assert.equal(first.searchDraft('private'), undefined);
    first.annotations = [{ path: 'drawing.csv', text: 'private-note' }];
    assert.equal(first.searchDraft('drawing').excerpt, 'drawing.csv');
    assert.equal(first.searchDraft('private'), undefined);
    console.log('PASS local search restores unsent drafts and matches only visible names for files, annotations and references');
  }
  {
    const f = await fixture(data => {
      const thread = data.threads[0];
      thread.messages = [{ id: 'prior', role: 'user', content: 'Moss in history', status: 'complete', error: '' },
        { id: 'reply', role: 'assistant', content: 'All set', status: 'complete', error: '' }];
      thread.draft = '   Moss\n\n swatches';
      thread.pendingInputs = [{ id: 'queued', mode: 'followUp', text: 'Moss outdoors' }];
      thread.queuePaused = true;
    });
    const { app } = f;
    assert.equal(await app.selectThread('a'), true);
    const row = app.active;
    assert.equal(app.threadSearchMatch(row, 'moss').messageId, 'prior');
    assert.equal(app.threadSearchMatch(row, ' ', 'pinned'), undefined);
    for (const query of ['', 'Moss']) {
      for (const [filter, preview] of [['draft', 'Moss swatches'], ['queued', 'Moss outdoors']]) {
        const hit = app.threadSearchMatch(row, query, filter);
        assert.equal(hit.excerpt, preview);
        assert.equal(hit.messageId, '');
      }
    }
    assert.equal(app.threadSearchMatch(row, 'moss').messageId, 'prior', 'Scoped previews must not poison the normal cache');
    assert.equal(app.threadSearchMatch(row, 'history', 'draft').messageId, 'prior');
    assert.equal(app.threadSearchMatch(row, 'outdoors').excerpt, 'Moss outdoors');
    row.pendingInputs = [{ id: 'file', mode: 'followUp', text: '', attachments: [
      { name: 'Jade.png', path: 'private-path', text: 'private-body' }] }];
    assert.equal(app.threadSearchMatch(row, '', 'queued').excerpt, 'Jade.png');
    assert.equal(app.filteredThreads('jade', false)[0], row);
    assert.equal(app.filteredThreads('private', false).length, 0);
    app.setDraft('x'.repeat(59) + '🌱🌱');
    assert.equal(app.threadSearchMatch(row, '', 'draft').excerpt, 'x'.repeat(59));
    assert.equal(f.requests.length, 0);
    console.log('PASS unsent previews require an explicit filter and take priority without replacing history matches');
  }
  {
    const f = await fixture(data => {
      for (const chat of data.threads) {
        chat.messages = Array.from({ length: 1000 }, (_, i) => ({ id: chat.id + i, role: i % 2 ? 'assistant' : 'user',
          content: 'history', status: 'complete', error: '' }));
      }
    });
    const chats = f.app.threads.slice();
    let updates = 0;
    const update = MessageViewModel.prototype.update;
    MessageViewModel.prototype.update = function(message) { updates++; return update.call(this, message); };
    try {
      const held = gate();
      const failure = f.repository.beforeSave;
      f.repository.beforeSave = async () => { await held.promise; throw Error('archive write failed'); };
      const failed = f.session.archiveThreads(['a'], true);
      held.open();
      assert.equal(await failed, false);
      assert.equal(f.app.active.id, 'a');
      assert.equal(chats[0].archived, false);
      f.repository.beforeSave = failure;
      assert.equal(await f.session.archiveThreads(['a', 'b'], true), true);
      assert.ok(!['a', 'b'].includes(f.app.active.id), 'Archiving all old chats creates and selects a usable replacement');
      assert.ok(chats.every(chat => chat.archived));
      assert.equal(await f.session.archiveThreads(['a'], false), true);
      assert.equal(chats[0].archived, false);
      assert.deepEqual(f.writeScopes.at(-1), ['a']);
      assert.equal(updates, 0, 'Archiving and restoring do not reproject unchanged history');
    } finally { MessageViewModel.prototype.update = update; }
    console.log('PASS archive rollback, durable replacement selection and restore avoid projecting unchanged transcripts');
  }
  {
    const f = await fixture(data => {
      for (let i = 0; i < 250; i++) data.threads.push({ ...data.threads[1], id: 'row-' + i, title: 'bulk item' });
    });
    const { session, app } = f, surviving = app.active, events = [];
    session.subscribe(event => events.push(event.kind));
    events.length = 0;
    const ids = Array.from(app.filteredThreads('bulk', false), thread => thread.id);
    assert.equal(ids.length, 250);
    ids.push(ids[0]);
    let lookups = 0;
    const lookup = session.requireThread.bind(session);
    session.requireThread = id => { lookups++; return lookup(id); };
    assert.equal(await session.archiveThreads(ids, true), true);
    assert.equal(f.writeScopes.at(-1).length, 250);
    assert.equal(app.filteredThreads('bulk', false).length, 0);
    assert.equal(app.filteredThreads('bulk', true).length, 250);
    assert.equal(await session.archiveThreads(ids, false), true);
    assert.equal(app.filteredThreads('bulk', false).length, 250);
    session.setDraft('Deleted draft', ids[0]);
    const save = f.repository.beforeSave;
    f.repository.beforeSave = async () => { throw Error('delete failure'); };
    assert.equal(await session.deleteThreads(ids), false);
    assert.equal(app.filteredThreads('bulk', false).length, 250);
    assert.match(app.error, /delete failure/);
    f.repository.beforeSave = save;
    assert.equal(await session.deleteThreads(ids), true);
    assert.equal(app.filteredThreads('bulk', false).length, 0);
    assert.deepEqual(f.writeScopes.at(-1), [], 'Deleting rows must not rewrite surviving transcripts or deleted drafts');
    assert.deepEqual(Array.from(app.threads, t => t.id), ['a', 'b']);
    assert.equal(app.active, surviving);
    assert.ok(lookups < 20, 'Batch size must not drive per-id linear lookups: ' + lookups);
    assert.equal(await session.deleteThreads(['a', 'b']), true);
    assert.equal(app.threads.length, 1);
    assert.equal(app.threads[0], app.active);
    assert.deepEqual(f.writeScopes.at(-1), [app.active.id]);
    assert.equal(app.active.id, JSON.parse(f.repository.saved).activeThreadId);
    assert.equal(events.includes('snapshot'), false);
    assert.equal(f.errors.some(e => e.event === 'observer_failed'), false);
    console.log('PASS bulk archive, restore and delete keep search and replacement selection in sync without full snapshots');
  }
  {
    const { session, app } = await fixture();
    let reads = 0;
    const first = session.requireThread('a');
    Object.defineProperty(first, 'id', { enumerable: true, get() { reads++; return 'a'; } });
    for (let i = 0; i < 100; i++) { session.setDraft('Edit ' + i, 'b'); }
    assert.equal(reads, 0, 'Editing one chat cannot scan the other chats on each keystroke');
    assert.equal(session.requireThread('b').draft, 'Edit 99');
    assert.equal(await session.deleteThread('b'), true);
    assert.throws(() => session.requireThread('b'), /b/);
    const imported = { ...first, id: 'b', title: 'New import', messages: [] };
    assert.equal(await session.importDeepSeek([imported], async () => async () => {}), 1);
    session.setDraft('New draft', 'b');
    assert.equal(app.threadIndex.get('b').title, 'New import');
    assert.equal(session.requireThread('b').draft, 'New draft');
    assert.equal(await session.importDeepSeek([imported], async () => assert.fail('Duplicate import')), 0);
    console.log('PASS draft edits use live rows and the same id may be imported again after deletion');
  }
  {
    const { session, repository } = await fixture();
    repository.releaseHistory = () => assert.fail('Blank conversations have no transcript to release');
    const background = session.execution('b');
    background.updateContext({ context: { tokens: 10 }, breakdown: [{ id: 'test', tokens: 10 }] });
    session.touchHistory('b');
    background.state.phase = 'running';
    session.trimHistories();
    assert.equal(session.executions.get('b'), background);
    background.state.phase = 'idle';
    session.application.saveError = 'unsaved';
    session.trimHistories();
    assert.equal(background.state.readContextItems().length, 1);
    session.application.saveError = '';
    background.state.error = 'visible failure';
    session.trimHistories();
    assert.equal(background.state.readContextItems, undefined);
    assert.equal(background.contextRevision, -1);
    assert.equal(session.execution('b').state.error, 'visible failure');
    background.state.error = '';
    session.touchHistory('b');
    session.trimHistories();
    assert.equal(session.executions.has('b'), false);
    console.log('PASS idle context eviction respects running jobs, save failures and user-visible errors');
  }
  for (const action of ['stop', 'stopAll']) {
    const f = await fixture();
    const before = f.repository.saved;
    const loading = gate();
    f.repository.load = async () => { await loading.promise; return parseAppData(f.repository.saved); };
    const session = f.createSession();
    const started = session.initialize();
    await session[action]();
    assert.deepEqual(JSON.parse(f.repository.saved).threads.map(t => t.id), ['a', 'b'], action + ' during startup erased history');
    assert.equal(f.repository.saved, before);
    loading.open();
    await started;
    assert.equal(session.snapshot().activeThreadId, 'a');
  }
  console.log('PASS stopping during cold startup preserves the existing index and provider settings');
  {
    const f = await fixture(() => {}, undefined, () => {});
    const networkFrames = []; f.session.subscribeDeviceStream(update => networkFrames.push(update));
    const controls = f.session.collaborationControls();
    assert.deepEqual(Array.from(controls.models, item => item.modelId), ['model-a', 'model-b']);
    assert.deepEqual(Object.keys(controls.models[0]).sort(), ['modelId', 'providerId', 'providerName']);
    assert.equal(controls.defaults.model.modelId, 'model-a');
    f.session.setDraft('private local draft', 'a');
    const id = await f.session.createCollaborationThread('remote-test', { model: { providerId: 'test', modelId: 'model-b' }, approval: 'full' });
    assert.equal(await f.session.createCollaborationThread(id), id);
    await f.session.renameThread(id, 'Remote execution');
    assert.equal(f.session.snapshot().activeThreadId, 'a');
    const restarted = f.createSession(); await restarted.initialize();
    assert.equal(restarted.collaborationOutput(id).thread.model, 'model-b');
    assert.equal(restarted.collaborationOutput(id).thread.approval, 'full');
    assert.equal(restarted.collaborationControls().defaults.approval, 'ask');
    assert.equal(thread(f, 'a').modelRef.modelId, 'model-a');
    await assert.rejects(f.session.configureCollaborationThread(id, { model: { providerId: 'test', modelId: 'invalid' } }, new Cancellation()), /模型/);
    f.repository.beforeSave = async () => { throw Error('disk full'); };
    await assert.rejects(f.session.configureCollaborationThread(id, { approval: 'ask' }, new Cancellation()), /disk full/);
    assert.equal(f.session.collaborationOutput(id).thread.approval, 'full');
    await assert.rejects(f.session.submitCollaborationInput(id, 'first', 'ticket'), /disk full/);
    assert.equal(thread(f, id).pendingInputs.length, 0);
    assert.equal(f.requests.length, 0);
    f.repository.beforeSave = async () => {};
    await f.session.configureCollaborationThread(id, { approval: 'ask' }, new Cancellation());
    assert.equal(thread(f, id, true).toolApprovalMode, 'ask');
    await f.session.submitCollaborationInput(id, 'first', 'ticket');
    await until(() => f.requests.length > 0 || f.session.collaborationOutput(id).thread.error);
    assert.ok(f.requests.length, JSON.stringify({ errors: f.errors, thread: f.session.collaborationOutput(id) }));
    await f.session.submitCollaborationInput(id, 'first', 'ticket');
    f.requests[0].reasoning('thinking'); f.requests[0].text('streamed');
    assert.ok(networkFrames.some(update => update.threadId === id && update.reasoningContent === 'thinking'));
    assert.ok(networkFrames.some(update => update.threadId === id && update.content === 'streamed' && update.stepContent === 'streamed'));
    f.requests[0].finish('streamed', [], 'thinking');
    await until(() => f.session.collaborationOutput(id).thread.phase === 'idle');
    assert.deepEqual(Array.from(thread(f, id, true).collaborationReceipts), ['ticket']);
    const answer = f.session.collaborationOutput(id).messages.at(-1);
    assert.equal(answer.content, 'streamed');
    assert.equal(answer.steps[0].content, 'streamed');
    assert.equal(answer.steps[0].reasoningContent, 'thinking');
    assert.equal(answer.modelRef?.modelId, 'model-b');
    assert.equal(thread(f, 'a').draft, 'private local draft');
    assert.equal(f.requests.length, 1);
    console.log('PASS remote admission persists before executing, preserves drafts and deduplicates retried commands');
  }
  {
    const f = await fixture(data => {
      data.threads[0].messages = [
        { id: 'user', role: 'user', content: 'Question', status: 'complete', error: '' },
        { id: 'answer', role: 'assistant', content: 'Answer', status: 'complete', error: '' },
      ];
    });
    const threads = f.app.threads;
    const messages = threads[0].messages;
    const events = [];
    f.session.subscribe(event => events.push(event));
    f.session.setDraft('keep this draft', 'a');
    assert.equal(await f.app.selectThread('b'), true);
    assert.deepEqual(f.writeScopes.at(-1), ['a']);
    assert.equal(JSON.parse(f.repository.saved).activeThreadId, 'b');
    assert.equal(thread(f, 'a', true).draft, 'keep this draft');
    assert.equal(f.app.threads, threads);
    assert.equal(threads[0].messages, messages);
    assert.equal(f.app.active.id, 'b');
    assert.ok(events.some(event => event.kind === 'selection'));
    assert.ok(events.every(event => event.data === undefined));
    const writes = f.writeScopes.length;
    assert.equal(await f.app.selectThread('b'), true);
    assert.equal(f.writeScopes.length, writes);
    f.repository.beforeSave = async () => { throw Error('injected index failure'); };
    assert.equal(await f.app.selectThread('a'), false);
    assert.equal(f.app.active.id, 'b');
    assert.match(f.app.error, /injected index failure/);
    console.log('PASS thread selection saves the index and dirty drafts, retains transcript views, and rolls back on write failure');
  }
  {
    const f = await fixture();
    const commit = gate();
    let persisting = false;
    f.repository.beforeSave = async () => { persisting = true; await commit.promise; };
    let opened = '';
    const selection = f.app.selectThread('b', () => { opened = f.app.active.id; });
    await until(() => persisting);
    assert.equal(opened, 'b', 'The destination is shown while the selection write is pending');
    assert.equal(f.session.canNavigate, false, 'Selection owns the service write lock until it commits');
    assert.equal(f.app.canNavigateNow, false);
    assert.equal(await f.session.selectThread('a'), false);
    assert.equal(f.app.active.id, 'b');
    assert.equal(f.app.canNavigate, true, 'A pending selection does not disable the whole interface');
    assert.equal(f.app.busy, false);
    f.session.setDraft('Draft during selection', 'a');
    assert.equal(f.app.busy, false, 'Concurrent events also keep the visual state of the active conversation');
    commit.open();
    assert.equal(await selection, true);
    assert.equal(f.app.active.id, 'b');
    assert.equal(thread(f, 'a', true).draft, 'Draft during selection');
    assert.equal(f.app.canNavigateNow, true);
    console.log('PASS selection shows the chat before storage and keeps the write lock without a global saving state');
  }
  {
    const f = await fixture();
    let inspections = 0;
    const inspect = AgentRuntime.prototype.inspectContext;
    AgentRuntime.prototype.inspectContext = function(...args) { inspections++; return inspect.apply(this, args); };
    f.resources.ensureWorkspace = async () => { throw Error('Workspace is unavailable'); };
    try {
      assert.equal(await f.app.selectThread('b'), true);
      assert.equal(await f.app.selectThread('a'), true);
      assert.equal(await f.app.selectThread('b'), true);
      assert.equal(inspections, 1, 'Revisiting a chat reuses a current estimate');
      assert.equal(await f.session.setSettingsToggle('webEnabled', false), true);
      const afterSettings = inspections;
      assert.equal(await f.app.selectThread('a'), true);
      assert.equal(inspections, afterSettings + 1, 'A changed tool catalog invalidates previous estimates');
      f.session.setDraft('Try using the workspace');
      await f.session.send();
      assert.equal(f.requests.length, 0);
      assert.match(thread(f, 'a').messages.at(-1).error, /Workspace is unavailable/);
    } finally { AgentRuntime.prototype.inspectContext = inspect; }
    console.log('PASS switching reuses current estimates and checks workspace availability when sending');
  }
  {
    const f = await fixture();
    const running = await start(f, 'a', 'Continue while settings are saving');
    await until(() => f.requests.length === 1);
    assert.equal(await f.app.selectThread('b'), true);
    const events = [];
    f.session.subscribe(event => events.push(event));
    const held = gate();
    let savingB = false;
    f.repository.beforeSave = async data => {
      if (data.threads.find(item => item.id === 'b')?.toolApprovalMode === 'full' && !savingB) {
        savingB = true;
        await held.promise;
        throw Error('Approval write rejected');
      }
    };
    const mode = f.app.setToolApprovalMode('full');
    await until(() => savingB);
    assert.equal(f.app.active.toolApprovalMode, 'ask');
    f.session.setDraft('Typed while the approval was saving');
    const beforeFinish = f.writeScopes.length;
    f.requests[0].finish('Saved despite the unrelated settings failure');
    await until(() => thread(f, 'a').messages.at(-1).status === 'complete');
    assert.equal(f.writeScopes.length, beforeFinish, 'A live checkpoint waits through candidate publication');
    held.open();
    assert.equal(await mode, false);
    await running.done;
    assert.equal(thread(f, 'a', true).messages.at(-1).status, 'complete');
    assert.equal(thread(f, 'b', true).draft, 'Typed while the approval was saving');
    assert.ok(events.some(event => event.kind === 'task-complete' && event.threadId === 'a'));
    assert.equal(f.app.active.toolApprovalMode, 'ask');
    assert.equal(f.app.saveError, '');
    assert.ok(events.every(event => event.kind !== 'snapshot' && !(event.kind === 'thread' && event.threadId === 'b')));
    f.repository.beforeSave = async () => {};
    assert.equal(await f.app.setToolApprovalMode('full'), true);
    assert.equal(f.app.active.toolApprovalMode, 'full');
    assert.deepEqual(f.writeCheckpoints.at(-1), [{ threadId: 'b' }]);
    assert.equal(events.at(-1).kind, 'thread');
    assert.equal(events.at(-1).threadId, 'b');
    assert.equal(await f.session.setThreadMcp('test-server', false), true);
    assert.deepEqual(Array.from(f.app.active.disabledMcpIds), ['test-server']);
    assert.deepEqual(f.writeCheckpoints.at(-1), [{ threadId: 'b' }]);
    assert.equal(events.at(-1).kind, 'thread');
    console.log('PASS a rejected metadata write releases a waiting live checkpoint and preserves concurrent drafts');
  }
  {
    const f = await fixture(data => {
      data.threads[0].messages = [
        { id: 'parent-user', role: 'user', content: 'Decide the workspace layout', status: 'complete', error: '' },
        { id: 'parent-answer', role: 'assistant', content: 'Keep the sidebar compact', status: 'complete', error: '' },
      ];
    });
    const mainRun = await start(f, 'a', 'Continue the main task');
    await until(() => f.requests.length === 1);
    let sideWorkspace;
    f.resources.tools = (_id, _ext, _selected, _extras, _attachments, _live, workspace) => {
      sideWorkspace = workspace;
      return { definitions: () => ['read_file', 'write_file', 'mcp_external'].map(name => ({
        type: 'function', function: { name, description: name },
      })), execute: async () => 'ok' };
    };
    const id = await f.app.createSideChat('a');
    assert.ok(id);
    assert.equal(f.app.active.id, 'a');
    assert.equal(f.app.sideChats()[0].id, id);
    assert.equal(f.app.filteredThreads('', false).some(item => item.id === id), false);
    assert.equal(await f.app.selectThread(id), false);
    f.app.setDraft('Why compact?', id);
    const inspect = f.session.runtime.inspectContext.bind(f.session.runtime);
    let sideEstimates = 0;
    f.session.runtime.inspectContext = (source, ...args) => {
      if (source.state.id === id) sideEstimates++;
      return inspect(source, ...args);
    };
    const sideRun = f.app.sendSideChat(id);
    await until(() => f.requests.length === 2);
    assert.equal(sideWorkspace, 'a');
    assert.equal(sideEstimates, 0, 'Dispatch uses prepared request context without a side-chat preview pass');
    assert.ok(f.requests[1].request.messages.some(item => item.runtimeContext && item.content.includes('Keep the sidebar compact')),
      'The prepared side-chat request includes its parent in the dynamic context');
    assert.ok(f.requests[1].request.messages.some(item => item.content.includes('Why compact?')));
    assert.deepEqual(Array.from(f.requests[1].request.tools, tool => tool.function.name), ['read_file']);
    assert.equal(f.app.active.id, 'a');
    assert.equal(await f.app.deleteThread('a'), false);
    assert.equal(await f.app.bringBackSideChat(id), false, 'Bring back waits for the main conversation to be idle');
    f.requests[1].finish('It leaves room for the conversation.');
    await sideRun;
    f.requests[0].finish('Main task complete');
    await mainRun.done;
    f.app.setDraft('Use this @literal');
    assert.equal(await f.app.bringBackSideChat(id), true);
    assert.equal(thread(f, 'a', true).draft, 'Use this @literal');
    assert.equal(thread(f, 'a', true).references[0].threadId, id);
    assert.equal(thread(f, 'a', true).messages.some(item => item.content.includes('Why compact?')), false);
    assert.equal(parseAppData(f.repository.saved).threads.find(item => item.id === id).parentThreadId, 'a');
    assert.equal(await f.app.selectThread('b'), true);
    assert.equal(f.app.sideChats().length, 0);
    assert.equal(await f.app.selectThread('a'), true);
    assert.equal(f.app.sideChats()[0].id, id);
    assert.equal(await f.app.deleteThread('a'), true);
    assert.equal(f.app.threadIndex.get(id), undefined);
    assert.equal(thread(f, id, true), undefined);
    console.log('PASS side chat shares read access, runs independently, stays hidden, and returns context only on request');
  }
  {
    const { parseSkill, expandSkillCommand, defaultExtensions } = from('model/Skills');
    const { estimateTextTokens } = from('model/ConversationContext');
    const skill = parseSkill('---\nname: report\ndescription: Reports\n---\nUse the full report procedure.');
    const f = await fixture(data => { data.extensions = defaultExtensions(); data.extensions.skills = [skill]; });
    let preview;
    const inspect = f.session.runtime.inspectContext.bind(f.session.runtime);
    f.session.runtime.inspectContext = (...args) => { preview = inspect(...args); return preview; };
    f.app.setDraft('/skill:rep');
    assert.equal(preview, undefined, 'Typing a partial Skill name does not rebuild retained history');
    f.app.setDraft('/team /skill:report summarize');
    const draft = f.app.contextDraft.find(row => row.id === 'draft-text');
    assert.equal(draft.tokens, estimateTextTokens(expandSkillCommand('/skill:report summarize', [skill])));
    const draftItems = f.app.contextDraft;
    assert.equal(f.app.contextUsed, f.app.contextTokens + draftItems.reduce((sum, item) => sum + item.tokens, 0));
    assert.equal(f.app.contextDraft, draftItems, 'The meter and details reuse one estimate');
    f.app.setPanelContext('Panel reference');
    assert.notEqual(f.app.contextDraft, draftItems);
    assert.ok(f.app.contextDraft.some(row => row.id === 'draft-references'));
    f.app.setPanelContext('');
    const before = preview.messages.map(m => m.content);
    assert.ok(before.some(text => text.includes('<team>')));
    assert.ok(before.some(text => text.includes('共享任务板')));
    const previewBeforeSend = preview;
    const run = f.session.send(); await until(() => f.requests.length === 1);
    assert.equal(preview, previewBeforeSend, 'Send does not rebuild the preview before the model request');
    const step = thread(f, 'a').messages.at(-1).steps[0];
    assert.equal(f.app.contextTokens, step.context.tokens, 'The composer uses the prepared request estimate');
    assert.ok(f.app.contextItems.length > 0);
    const read = f.session.state.readContextItems;
    const snapshot = read();
    const originalTokens = snapshot[0].tokens;
    snapshot[0].tokens = -1;
    assert.equal(f.session.state.readContextItems, read);
    assert.equal(read()[0].tokens, originalTokens, 'A consumer cannot modify another context snapshot');
    assert.equal(f.app.contextItems[0].tokens, originalTokens);
    f.requests[0].text('partial answer');
    assert.equal(f.session.state.readContextItems, read, 'Streaming must not replace a prepared context');
    for (const content of before) assert.ok(f.requests[0].request.messages.some(m => m.content === content));
    assert.ok(f.requests[0].request.messages.some(m => m.content.includes('Use the full report procedure.')));
    f.requests[0].finish('done'); await run;
    console.log('PASS team and explicit Skill drafts use the same prompt sections and Skill text as the request');
  }
  {
    const f = await fixture(data => {
      data.threads[0].messages = [
        { id: 'prior-question', role: 'user', content: 'Prior approved plan', status: 'complete', error: '' },
        { id: 'prior-answer', role: 'assistant', content: 'Check the inventory', status: 'complete', error: '' }
      ];
    });
    const tool = (id, name, args) => ({ id, type: 'function', function: { name, arguments: JSON.stringify(args) } });
    const main = await start(f, 'a', 'Delegate the inventory check');
    await until(() => f.requests.length === 1);
    const original = copy(f.requests[0].request);
    const names = original.tools.map(entry => entry.function.name);
    assert.ok(names.includes('subagent') && !names.includes('subagent_fork') && names.includes('wait_agent'));
    assert.ok(!names.includes('team_recruit') && names.includes('team_task_create'));
    f.requests[0].finish('', [tool('spawn', 'subagent', { mode: 'fork', name: 'reader', prompt: 'Verify inventory' })]);
    await until(() => thread(f, 'a', true).subagentIds?.length === 1 && f.requests.length === 3);
    const child = thread(f, 'a', true).subagentIds[0];
    const childRequest = f.requests.find(entry => entry.request.usageOrigin.threadId === child);
    const rootFollowup = f.requests.filter(entry => entry.request.usageOrigin.threadId === 'a').at(-1);
    assert.ok(childRequest.request.messages.some(message => message.content === 'Prior approved plan'));
    assert.ok(!childRequest.request.messages.some(message => message.content === 'Delegate the inventory check'));
    const prefixEnd = original.messages.findIndex(message => message.content === 'Check the inventory') + 1;
    assert.ok(prefixEnd > 0);
    assert.deepEqual(copy(childRequest.request.messages.slice(0, prefixEnd)), original.messages.slice(0, prefixEnd),
      'The stable system and inherited turns form an identical wire prefix');
    assert.deepEqual(copy(childRequest.request.tools), original.tools, 'The fork inherits an identical authorized tool catalog');
    assert.ok(!f.app.filteredThreads('', false).some(item => item.id === child), 'Children stay out of the root list');
    const childView = f.app.threads.find(item => item.id === child);
    assert.ok(childView?.records.some(message => message.content === 'Prior approved plan'), 'The live child view includes the fork seed');
    assert.ok(f.app.active.subagentIds.includes(child));
    rootFollowup.finish('', [tool('wait', 'wait_agent', { timeout_ms: 10000 })]);
    childRequest.finish('Inventory verified');
    await until(() => f.requests.length === 4);
    assert.ok(f.requests[3].request.messages.some(message => message.content.includes('Inventory verified')));
    f.requests[3].finish('Summary');
    await main.done;
    await f.session.waitForIdle();
    assert.equal(parseAppData(f.repository.saved).threads.find(item => item.id === child).subagent.name, 'reader');

    const followup = await start(f, child, 'Check the totals as well');
    await until(() => f.requests.length === 5);
    assert.ok(f.requests[4].request.messages.some(message => message.content === 'Inventory verified'));
    f.requests[4].finish('Totals checked');
    await followup.done;
    await until(() => f.requests.length === 6);
    assert.ok(f.requests[5].request.messages.some(message => message.content.includes('Totals checked')));
    f.requests[5].finish('Final totals');
    await f.session.waitForIdle();
    assert.equal(await f.session.archiveThreads(['a'], true), true);
    assert.equal(thread(f, child, true).archived, true);
    assert.notEqual(f.session.active.id, child);
    assert.equal(await f.session.archiveThreads(['a'], false), true);
    assert.equal(thread(f, child, true).archived, false);
    assert.equal(await f.session.deleteThread('a'), true);
    assert.equal(thread(f, child, true), undefined);
    console.log('PASS durable fork, ordinary delegation, result wakeup, independent continuation and root cleanup');
  }
  {
    const f = await fixture(data => { data.productivity.options.maxActiveSubagents = 2; });
    const run = await start(f, 'a', 'Run independent checks');
    const tool = (id, name, args) => ({ id, type: 'function', function: { name, arguments: JSON.stringify(args) } });
    const rootRequest = () => f.requests.filter(entry => entry.request.usageOrigin.threadId === 'a').at(-1);
    await until(() => f.requests.length === 1);
    rootRequest().finish('', ['first', 'second', 'overflow'].map(name => tool(name, 'subagent', { name, prompt: 'Check ' + name })));
    await until(() => f.requests.length === 4);
    const children = thread(f, 'a', true).subagentIds;
    assert.equal(children.length, 2);
    assert.ok(rootRequest().request.messages.some(message => message.role === 'tool' && message.content.includes('LIMIT_EXCEEDED')));
    const first = f.requests.find(entry => entry.request.usageOrigin.threadId === children[0]);
    const second = f.requests.find(entry => entry.request.usageOrigin.threadId === children[1]);
    rootRequest().finish('', [tool('stop', 'interrupt_agent', { agent: 'first' })]);
    await until(() => first.cancellation.cancelled && thread(f, children[0], true).messages.at(-1).status === 'stopped');
    assert.equal(second.cancellation.cancelled, false);
    second.finish('Second finished');
    const hasSecondResult = () => rootRequest().request.messages.some(message => message.content.includes('Second finished'));
    await until(() => f.requests.length >= 5 && (hasSecondResult() ||
      thread(f, 'a', true).pendingInputs?.some(input => input.text.includes('Second finished'))));
    if (!hasSecondResult()) {
      rootRequest().finish('First result received');
      await until(hasSecondResult);
    }
    rootRequest().finish('Checks finished');
    await run.done;
    await f.session.waitForIdle();
    assert.equal(thread(f, children[1], true).messages.at(-1).status, 'complete');
    assert.deepEqual(f.errors, [], 'Child registration and live projection emit no observer errors');
    console.log('PASS concurrent child admission, explicit overflow and stopping one child in isolation');
  }
  {
    const f = await fixture();
    assert.equal(thread(f, 'a', true).sharedTasks, undefined, 'The board starts empty');
    const run = await start(f, 'a', 'Plan some work');
    const tool = (id, name, args) => ({ id, type: 'function', function: { name, arguments: JSON.stringify(args) } });
    await until(() => f.requests.length === 1);
    assert.ok(f.requests[0].request.tools.some(entry => entry.function.name === 'team_task_create'));
    f.requests[0].finish('', [tool('create', 'team_task_create', { title: 'Collect evidence', writeScopes: ['notes'] })]);
    await until(() => f.requests.length === 2);
    const taskId = thread(f, 'a', true).sharedTasks[0].id;
    f.requests[1].finish('', [tool('claim', 'team_task_update', { task_id: taskId, action: 'claim', revision: 1 })]);
    await until(() => f.requests.length === 3);
    assert.equal(thread(f, 'a', true).sharedTasks[0].status, 'in_progress');
    f.requests[2].finish('', [tool('stale', 'team_task_update', { task_id: taskId, action: 'complete', revision: 1 })]);
    await until(() => f.requests.length === 4);
    assert.equal(thread(f, 'a', true).sharedTasks[0].revision, 2, 'A stale update leaves the task untouched');
    f.requests[3].finish('', [tool('complete', 'team_task_update', { task_id: taskId, action: 'complete', revision: 2 })]);
    await until(() => f.requests.length === 5);
    assert.equal(thread(f, 'a', true).sharedTasks[0].status, 'completed');
    f.requests[4].finish('Board updated');
    await run.done;
    assert.equal(thread(f, 'a', true).sharedTasks[0].status, 'completed');
    console.log('PASS on-demand task creation, shared task claims, stale revisions, and retained task history');
  }
  {
    const held = gate();
    const f = await fixture(data => {
      const root = data.threads[0];
      const message = (id, role) => ({ id, role, content: id, status: 'complete', error: '' });
      root.messages = [message('question', 'user'), message('answer', 'assistant')];
      const parkedRun = legacyTeam('parked-run', 'parked-answer');
      parkedRun.status = 'paused'; parkedRun.tasks[0].status = 'pending';
      root.messages[0].replyVersions = { selected: 0, others: [
        { messages: [message('parked-answer', 'assistant')], teams: [parkedRun] }
      ] };
      root.teams = [legacyTeam('run', 'answer')];
      root.sharedTasks = [{ id: 'new-task', title: 'Current task', details: '', dependencies: [], writeScopes: [], revision: 1, status: 'pending' }];
    });
    let migrating = false;
    f.repository.beforeSave = async value => {
      if (value.threads.some(item => item.subagent?.mode === 'history')) { migrating = true; await held.promise; }
    };
    await until(() => migrating);
    assert.equal(thread(f, 'a', true).teams.length, 1);
    assert.equal(thread(f, 'a').teams.length, 1, 'Keep the original records until their replacement is committed');
    assert.equal(f.app.active.subagentIds.length, 0);
    f.session.setDraft('Draft typed during migration');
    held.open();
    await until(() => f.app.active.subagentIds.length === 2);
    const saved = parseAppData(f.repository.saved);
    const root = saved.threads.find(item => item.id === 'a');
    const archives = saved.threads.filter(item => item.subagent?.mode === 'history');
    assert.deepEqual(copy(root.subagentIds), copy(archives.map(item => item.id)));
    assert.equal(root.teams, undefined);
    assert.equal(root.messages[0].replyVersions.others[0].teams, undefined);
    assert.equal(root.messages[0].replyVersions.others[0].messages[0].content, 'parked-answer');
    assert.equal(root.sharedTasks[0].id, 'new-task');
    assert.equal(f.app.draft, 'Draft typed during migration');
    assert.deepEqual(copy(archives.map(item => item.parentMessageId)), ['answer', 'parked-answer']);
    const archive = archives[0];
    assert.equal(archive.archived, true);
    assert.ok(archives[1].messages.some(item => item.content.includes('"status": "pending"')));
    assert.equal(archives[1].pendingInputs, undefined);
    const history = JSON.stringify(archive.messages);
    for (const text of ['Original plan', 'Old error', 'Handoff summary', 'Verify dates', 'Original snapshot', 'Original report', 'Final result']) {
      assert.ok(history.includes(text), text + ' survives the migration');
    }
    assert.equal(await f.session.selectThread(archive.id), true);
    assert.equal(f.app.active.records.length, archive.messages.length);
    assert.equal(f.session.canQueueInput, false);
    assert.equal(await f.session.forkThread(), false);
    await assert.rejects(f.session.proposeMemory(archive.messages[1].id), /无法提炼记忆/);
    assert.equal(await f.session.archiveThreads(['a'], true), true);
    assert.equal(await f.session.archiveThreads(['a'], false), true);
    assert.equal(thread(f, archive.id, true).archived, true);
    const restarted = f.createSession(); await restarted.initialize(true);
    assert.equal(restarted.snapshot().threads.filter(item => item.subagent?.mode === 'history').length, 2);
    assert.equal(f.requests.length, 0);
    assert.deepEqual(f.errors, []);
    console.log('PASS old Team migration preserves parked replies, attempt history, draft changes, and permanent read-only subagent sessions');
  }
  {
    const f = await fixture(data => { data.threads[0].teams = [legacyTeam('run', 'answer')]; });
    f.repository.beforeSave = async value => {
      if (value.threads.some(item => item.subagent?.mode === 'history')) { throw new Error('Injected storage error'); }
    };
    await until(() => f.errors.some(item => item.event === 'team_history_migration_failed'));
    assert.equal(thread(f, 'a', true).teams.length, 1);
    assert.equal(thread(f, 'a').teams.length, 1);
    assert.match(f.app.error, /Injected storage error/);
    assert.equal(f.app.active.subagentIds.length, 0);
    f.repository.beforeSave = async () => {};
    const restarted = f.createSession(); await restarted.initialize(true);
    await until(() => !thread(f, 'a', true).teams);
    assert.equal(restarted.snapshot().threads.filter(item => item.subagent?.mode === 'history').length, 1);
    const backup = emptyData();
    backup.threads = [{ id: 'restored', title: 'Restored Team', updatedAt: 50, messages: [], teams: [legacyTeam('earlier-run', 'answer')] }];
    assert.equal(await restarted.importSnapshot(backup), true);
    await until(() => !thread(f, 'restored', true)?.teams && thread(f, 'restored', true)?.subagentIds?.length === 1);
    assert.equal(f.requests.length, 0);
    console.log('PASS failed Team migration leaves its original data intact and old backups are migrated on import');
  }
  {
    const approval = new ToolApproval();
    const f = await fixture(undefined, approval);
    const writes = [];
    f.resources.tools = () => ({
      definitions: () => [{ type: 'function', function: { name: 'write_file', description: 'Write a file' } }],
      execute: async call => { writes.push(call.function.arguments); return '{"ok":true}'; }
    });
    const write = { id: 'write', type: 'function', function: {
      name: 'write_file', arguments: JSON.stringify({ path: 'note.txt', content: 'hello' })
    } };
    assert.equal(f.app.active.toolApprovalMode, 'ask');
    assert.equal(await f.app.setToolApprovalMode('full'), true);
    assert.equal(thread(f, 'a', true).toolApprovalMode, 'full');
    assert.equal(JSON.parse(f.repository.saved).lastToolApprovalMode, undefined);

    const ask = await start(f, 'b');
    await until(() => f.requests.length === 1);
    f.requests[0].finish('', [write]);
    await until(() => approval.title.includes('write_file'));
    assert.equal(writes.length, 0);
    approval.respond(false);
    await until(() => f.requests.length === 2);
    f.requests[1].finish('No write');
    await ask.done;
    assert.equal(JSON.parse(thread(f, 'b', true).messages.at(-1).steps[0].tools[0].output).code, 'USER_DENIED');
    assert.equal(JSON.parse(f.repository.saved).lastToolApprovalMode, 'ask');

    const full = await start(f, 'a');
    await until(() => f.requests.length === 3);
    f.requests[2].finish('', [write]);
    await until(() => f.requests.length === 4);
    assert.equal(approval.title, '');
    assert.equal(writes.length, 1);
    assert.equal(JSON.parse(f.repository.saved).lastToolApprovalMode, 'full');
    assert.equal(await f.session.newThread(), true);
    assert.equal(f.app.active.toolApprovalMode, 'full');
    assert.equal(await f.app.setToolApprovalMode('ask'), true);
    assert.equal(JSON.parse(f.repository.saved).lastToolApprovalMode, 'full');
    await f.app.selectThread('b');
    assert.equal(f.app.active.toolApprovalMode, 'ask');
    f.requests[3].finish('Wrote the file');
    await full.done;

    f.session.setDraft('Write another file with approval');
    const team = f.session.send();
    await until(() => f.requests.length === 5);
    f.requests[4].finish('', [write]);
    await until(() => approval.title.includes('write_file'));
    approval.respond(true);
    await until(() => f.requests.length === 6);
    assert.equal(writes.length, 2, 'Each main-agent write asks for approval once');
    f.requests[5].finish('Wrote with approval');
    await team;
    assert.equal(await f.session.newThread(), true);
    assert.equal(f.app.active.toolApprovalMode, 'ask');
    console.log('PASS per-chat approval persistence, refusal, direct execution and new-chat inheritance from the last submitted request');
  }
  {
    const f=await fixture(data => { data.threads[0].importSource = 'deepseek'; }),context='Board context: {"boardId":"board-a","description":"Morning"}';
    f.app.setDraft('Update the board');
    const updates = [];
    const unsubscribe = f.session.subscribe(event => updates.push(event));
    f.app.setPanelContext(context);
    unsubscribe();
    assert.deepEqual(updates.map(event => event.kind), ['draft']);
    assert.equal(updates[0].data, undefined);
    assert.equal(updates[0].thread, undefined);
    assert.equal(updates[0].panelContext, context);
    assert.equal(f.app.active.importSource, 'deepseek');
    assert.equal(f.app.active.panelContext, context);
    await f.app.flushDraft();
    assert.equal(thread(f,'a',true).panelContext,context,'Board context persists with the draft');
    await f.app.selectThread('b');assert.equal(f.app.active.panelContext,undefined);await f.app.selectThread('a');
    assert.equal(f.app.draft,'Update the board','Technical context stays outside the editable text');
    const run=f.app.send(()=>{});await until(()=>f.requests.length===1);
    const request=f.requests[0].request.messages.find(m=>m.role==='user');assert.ok(request.content.includes(context));
    assert.equal(thread(f,'a').messages[0].content,'Update the board');assert.equal(thread(f,'a').messages[0].panelContext,context);
    assert.equal(thread(f,'a').panelContext,undefined,'Context is consumed by exactly one submitted message');
    f.requests[0].finish('Updated');await run;
    const saved=thread(f,'a',true);assert.equal(saved.messages[0].panelContext,context,'Replay retains the captured board context');
    const events = [];
    f.session.subscribe(event => events.push(event));
    const messages = f.app.active.messages;
    f.app.setDraft('Clear me'); f.app.setPanelContext(context);
    assert.equal(f.app.active.panelContext, context);
    f.app.setDraft('');
    assert.equal(f.app.active.panelContext, undefined, 'Clearing text also clears the panel context shown in the composer');
    assert.equal(f.session.active.panelContext, undefined);
    const attachment = { id: 'image', name: 'image.jpg', mime: 'image/jpeg', path: 'image.jpg', size: 1 };
    assert.equal(await f.app.setAttachments([attachment]), true);
    assert.equal(f.app.active.attachments[0]?.id, 'image');
    assert.equal(await f.app.setAttachments([]), true);
    assert.equal(f.app.active.attachments.length, 0);
    assert.equal(f.app.active.messages, messages, 'Composer-only changes preserve the transcript array');
    assert.ok(events.every(event => event.data === undefined), 'Composer changes do not publish the full conversation history');
    console.log('PASS board context draft persistence, thread isolation, clean composer text, model delivery, replay and explicit draft clearing');
  }
  {
    const turns = 500;
    const f = await fixture(data => {
      data.providerProfiles[0].contextWindow = 131072;
      for (const row of data.threads) {
        row.messages = Array.from({ length: turns * 2 }, (_, index) => ({
          id: row.id + '-' + index, role: index % 2 ? 'assistant' : 'user',
          content: 'Historical message ' + index, status: 'complete', error: ''
        }));
      }
    });
    const other = f.app.threads.find(row => row.id === 'b');
    const otherMessages = other.messages;
    const retained = f.app.active.messages[0];
    let historicUpdates = 0;
    for (const row of f.app.threads) {
      for (const message of row.messages) {
        const update = message.update.bind(message);
        message.update = data => { historicUpdates++; update(data); };
      }
    }
    const events = [];
    f.session.subscribe(event => events.push(event));
    const order = f.session.data.threads;
    f.app.setDraft('Send after a long history');
    const sent = f.app.send(() => {});
    await until(() => f.requests.length === 1);
    assert.equal(f.requests[0].request.usageOrigin?.purpose, 'conversation');
    const admitted = events.filter(event => event.transcript);
    assert.equal(admitted.length, 1);
    assert.ok(f.session.data.threads === order, 'a turn already at the front keeps the list identity');
    assert.equal(admitted[0].transcript.moveToFront, false);
    assert.equal(admitted[0].transcript.start, turns * 2);
    assert.equal(admitted[0].transcript.messages.length, 2);
    assert.equal(admitted[0].thread.messages.length, 0);
    const wait = f.app.active.messages.at(-1);
    f.requests[0].text('Live answer');
    assert.equal(wait.content, 'Live answer');
    f.requests[0].finish('Live answer'); await sent;
    assert.equal(wait.status, 'complete');
    assert.equal(f.app.active.messages[0], retained);
    assert.equal(other.messages, otherMessages);
    assert.equal(historicUpdates, 0, 'Neither send nor completion reprojects loaded history');
    assert.ok(events.every(event => event.data === undefined), 'Turn events never copy unrelated transcripts');
    assert.equal(thread(f, 'a', true).messages.at(-1).content, 'Live answer');
    console.log('PASS admission and completion preserve 2,000 historical rows and publish only the two new messages');

    f.session.setDraft('other draft', 'b');
    f.session.setDraft('queued draft', 'a');
    await f.session.flushDraft();
    assert.deepEqual(f.writeCheckpoints.at(-1).map(item => item.threadId).sort(), ['a', 'b']);
    assert.ok(f.writeCheckpoints.at(-1).every(item => item.messageId === undefined));
    assert.equal(thread(f, 'b', true).draft, 'other draft');
    await f.session.enqueueInput('followUp');
    assert.deepEqual(f.writeScopes.at(-1), ['a']);
    assert.deepEqual(f.writeCheckpoints.at(-1), [{ threadId: 'a' }]);
    const queued = f.app.active.pendingInputs[0];
    assert.equal(queued.text, 'queued draft');
    assert.equal(thread(f, 'a', true).draft, '');
    assert.equal(await f.session.removePendingInput(queued.id, true), true);
    assert.deepEqual(f.writeCheckpoints.at(-1), [{ threadId: 'a' }]);
    assert.equal(thread(f, 'a', true).draft, 'queued draft');
    assert.equal(f.app.active.pendingInputs.length, 0);
    assert.equal(f.app.draft, 'queued draft');
    assert.equal(historicUpdates, 0);
    assert.ok(events.every(event => event.data === undefined));
    console.log('PASS drafts and queue actions save metadata for the changed chats and preserve 2,000 historical rows');
  }
  {
    const { pendingInputOrder, nextPendingInput } = from('model/PendingInput');
    const items = ['followUp', 'steer', 'followUp', 'steer'].map((mode, index) => ({
      mode, text: 'queued ' + index, id: 'q' + index
    }));
    const remaining = items.slice();
    for (const row of pendingInputOrder(items)) {
      const next = nextPendingInput(remaining, false);
      assert.equal(row, next);
      remaining.splice(remaining.indexOf(next), 1);
    }
    assert.deepEqual(remaining, []);
    assert.equal(items.map(item => item.id).join(''), 'q0q1q2q3', 'Displaying priorities must not rewrite insertion order');
    const f = await fixture(data => { data.threads[0].pendingInputs = items; data.threads[0].queuePaused = true; });
    assert.equal(await f.session.removePendingInput('already-started', true), false);
    assert.equal(f.app.draft, '');
    assert.equal(f.app.active.pendingInputs.length, items.length);
    f.repository.beforeSave = async () => { throw Error('storage busy'); };
    assert.equal(await f.session.removePendingInput('q2', true), false);
    assert.match(f.app.saveError, /storage busy/);
    assert.equal(f.app.active.queuePaused, true);
    f.repository.beforeSave = async () => {};
    await f.session.retrySave();
    assert.equal(thread(f, 'a', true).draft, 'queued 2');
    assert.equal(thread(f, 'a', true).pendingInputs.length, 3);
    console.log('PASS queue display matches execution priority and a failed withdrawal is never reported as saved');
  }
  {
    const f = await fixture(data => {
      data.projects = [{ id: 'project', workspaceId: 'shared-workspace', name: 'Shared',
        instructions: '', createdAt: 1, updatedAt: 1 }];
      data.threads[0].projectId = 'project';
      data.threads[1].projectId = 'project';
      const ordinary = { ...data.threads[0], id: 'ordinary', title: 'Ordinary', projectId: undefined };
      data.threads.push(ordinary, { ...ordinary, id: 'side', parentThreadId: 'ordinary', sideChatContext: 'quoted content' });
    });
    const checked = [];
    f.resources.ensureWorkspace = async (id, workspace) => checked.push(workspace || id);
    const reopened = f.createSession();
    await reopened.initialize(true);
    assert.equal(reopened.state.ready, true);
    assert.deepEqual(checked, ['shared-workspace', 'ordinary']);
    const batches = [];
    f.resources.prepareWorkspaces = async (projects, standalone) => { batches.push([Array.from(projects), Array.from(standalone)]); };
    const batched = f.createSession();
    await batched.initialize(true);
    assert.equal(batched.state.ready, true);
    assert.deepEqual(batches, [[['shared-workspace'], ['ordinary']]]);
    assert.deepEqual(checked, ['shared-workspace', 'ordinary'], 'Batch validation replaces per-workspace validation');
    f.resources.prepareWorkspaces = async () => { throw Error('Missing shared workspace'); };
    const failed = f.createSession();
    await failed.initialize(true);
    assert.equal(failed.state.ready, false);
    assert.match(failed.state.error, /Missing shared workspace/);
    console.log('PASS startup batches distinct workspace checks and reports missing workspaces');
  }
  {
    const f = await fixture(data => {
      data.threads = Array.from({ length: 100 }, (_, thread) => ({
        id: 'search-' + thread, title: 'Thread ' + thread, titleEdited: true, updatedAt: thread,
        messages: Array.from({ length: 200 }, (_, index) => ({
          id: 'history-' + index, role: index % 2 ? 'assistant' : 'user',
          content: 'Ordinary history text ' + index, status: 'complete', error: ''
        }))
      }));
      data.activeThreadId = data.threads[0].id;
    });
    let activeReads = 0, otherReads = 0;
    for (const row of f.app.threads) {
      for (const message of row.records) {
        let content = message.content;
        Object.defineProperty(message, 'content', {
          get() { if (row === f.app.active) activeReads++; else otherReads++; return content; },
          set(value) { content = value; }
        });
      }
    }
    for (const query of ['xyz1', 'xyz12', 'xyz123', 'xyz1234', 'xyz12345']) {
      assert.equal(f.app.filteredThreads(query, false).length, 0);
    }
    assert.equal(activeReads + otherReads, 20_000, 'Extending a miss reuses all known misses');
    activeReads = otherReads = 0;
    const tail = f.app.active.records.at(-1);
    f.app.project({ kind: 'stream', state: f.session.state,
      stream: [{ threadId: f.app.active.id, messageId: tail.id, step: 0, content: 'Found xyz12345 in the reply' }] });
    assert.equal(f.app.filteredThreads('xyz12345', false)[0], f.app.active);
    assert.equal(otherReads, 0, 'Only the modified thread is searched again');
    const match = f.app.threadSearchMatch(f.app.active, 'XYZ12345');
    assert.equal(match.messageId, tail.id);
    assert.equal(match.excerpt, 'Found xyz12345 in the reply');
    assert.ok(activeReads <= 201, 'The result and row share one pass over the affected conversation');
    assert.equal(f.app.filteredThreads('Thread 1', false).some(row => row.id === 'search-1'), true);
    console.log('PASS search reads 20,000 rows once across extended misses and examines one thread after a stream update');
  }
  {
    const f = await fixture(); let updatesA = 0, updatesB = 0;
    f.app.setDraft('A'); const a = f.app.send(() => updatesA++); await until(() => f.requests.length === 1);
    assert.equal(await f.app.selectThread('b'), true); assert.equal(f.app.busy, false); assert.equal(f.session.hasActiveRuns, true);
    assert.equal(await f.app.selectModel('test', 'model-b'), true);
    f.app.setDraft('B'); const b = f.app.send(() => updatesB++); await until(() => f.requests.length === 2);
    assert.deepEqual(copy(f.session.runningThreadIds).sort(), ['a', 'b']);
    assert.equal(f.requests[0].request.model, 'model-a'); assert.equal(f.requests[1].request.model, 'model-b');
    f.requests[0].text('A streaming'); assert.equal(f.app.active.id, 'b'); assert.equal(f.app.busy, true);
    assert.equal(f.app.active.messages.at(-1).content, '');
    assert.equal(f.app.threads.find(t => t.id === 'a').messages.at(-1).content, 'A streaming');
    const runningMessages = f.app.active.messages;
    const photo = { id: 'photo', name: 'photo.jpg', mime: 'image/jpeg', path: 'photo.jpg', size: 1 };
    assert.equal(await f.app.setAttachments([photo]), true);
    assert.equal(f.app.active.attachments[0]?.id, 'photo');
    assert.equal(f.app.active.messages, runningMessages);
    assert.equal(thread(f, 'b', true).attachments[0]?.id, 'photo');
    assert.equal(thread(f, 'a', true).attachments?.length || 0, 0);
    assert.equal(await f.session.deleteThread('a'), false); assert.equal(await f.session.archiveThread('a'), false);
    assert.equal(await f.session.selectThread('a'), true);
    f.session.setDraft('A queued'); await f.session.enqueueInput('followUp');
    await f.session.stop(); await a;
    assert.equal(f.requests[0].cancellation.cancelled, true); assert.equal(f.requests[1].cancellation.cancelled, false);
    assert.equal(thread(f, 'a').pendingInputs.length, 1); assert.equal(thread(f, 'a').queuePaused, true);
    assert.equal(await f.session.selectThread('b'), true);
    const before = updatesB; f.requests[1].text('B streaming'); assert.ok(updatesB > before, 'A completion must retain B output subscription');
    f.requests[1].finish('B complete'); await b;
    assert.equal(thread(f, 'a', true).messages.at(-1).status, 'stopped');
    assert.equal(thread(f, 'b', true).messages.at(-1).content, 'B complete'); assert.equal(f.session.hasActiveRuns, false);
    console.log('PASS simultaneous requests, model isolation, background deltas, independent stop/queue, viewmodel subscriptions and persistence');
  }
  {
    const frames = [], events = [];
    const f = await fixture(undefined, undefined, flush => frames.push(flush));
    f.session.subscribe(event => events.push(event));
    let updatesA = 0, updatesB = 0;
    f.app.setDraft('A'); const a = f.app.send(() => updatesA++); await until(() => f.requests.length === 1);
    assert.equal(await f.app.selectThread('b'), true);
    f.app.setDraft('B'); const b = f.app.send(() => updatesB++); await until(() => f.requests.length === 2);
    const [alpha, beta] = f.requests;
    const view = id => f.app.threads.find(item => item.id === id).messages.at(-1);
    const before = [updatesA, updatesB];
    const publication = events.length;
    alpha.reasoning('思'); alpha.text('甲'); beta.text('乙');
    beta.reasoning('略'); alpha.text('🙂'); beta.text('🧮'); alpha.reasoning('路');
    assert.equal(frames.length, 1, 'Both threads share one pending frame');
    assert.equal(events.length, publication, 'Provider chunks have not published session state');
    assert.equal(view('a').content, ''); assert.equal(view('b').content, '');
    assert.equal(thread(f, 'a').messages.at(-1).content, '甲🙂', 'Canonical output is current before the frame');
    frames.shift()();
    assert.equal(events.length, publication + 1);
    assert.equal(events.at(-1).stream.length, 2);
    assert.deepEqual([view('a').content, view('a').reasoningContent], ['甲🙂', '思路']);
    assert.deepEqual([view('b').content, view('b').reasoningContent], ['乙🧮', '略']);
    assert.deepEqual([updatesA, updatesB], [before[0], before[1] + 1]);

    alpha.text('。');
    const activeNotifications = updatesB;
    frames.shift()();
    assert.equal(updatesB, activeNotifications, 'A background-only frame does not scroll the visible thread');
    alpha.text('中');
    assert.equal(await f.app.selectThread('a'), true);
    assert.equal(f.app.active.messages.at(-1).content, '甲🙂。中', 'Selection publishes pending content before notifying the view');
    assert.equal(frames.length, 1);

    alpha.text('尾'); beta.text('完');
    alpha.finish('甲🙂。中尾', [], '思路'); await a;
    assert.equal(view('a').status, 'complete');
    assert.equal(view('a').content, '甲🙂。中尾', 'Completion publishes the last characters without waiting for the frame');
    assert.equal(view('b').content, '乙🧮完', 'A full message does not discard the other thread’s pending output');
    frames.shift()();
    assert.equal(view('a').content, '甲🙂。中尾', 'The previously scheduled frame cannot overwrite completed output');
    beta.text('结'); beta.finish('乙🧮完结', [], '略'); await b;
    frames.shift()();
    assert.equal(view('b').content, '乙🧮完结');
    assert.equal(thread(f, 'b', true).messages.at(-1).content, '乙🧮完结');
    console.log('PASS frame batching combines text and reasoning across threads, keeps callbacks scoped, and flushes selection and final output');
  }
  {
    const f = await fixture(), a = await start(f, 'a'); await until(() => f.requests.length === 1);
    f.session.setDraft('follow A'); await f.session.enqueueInput('followUp');
    assert.equal(await f.session.selectThread('b'), true); await f.session.selectModel('test', 'model-b');
    const b = await start(f, 'b'); await until(() => f.requests.length === 2);
    f.requests[0].finish('first A'); await until(() => f.requests.length === 3);
    assert.equal(f.requests[2].request.model, 'model-a');
    assert.ok(f.requests[2].request.messages.some(m => m.content === 'follow A'));
    assert.equal(f.app.active.id, 'b'); assert.equal(f.app.generating, true);
    f.requests[2].finish('second A'); await a.done;
    assert.equal(f.app.generating, true, 'A finalization must not mark B idle');
    f.requests[1].finish('B'); await b.done;
    assert.equal(thread(f, 'a', true).messages.length, 4); assert.equal(thread(f, 'b', true).messages.length, 2);
    console.log('PASS background queue uses its original model and finalization cannot overwrite selected-run state');
  }
  {
    const f = await fixture(), a = await start(f, 'a'); await until(() => f.requests.length === 1);
    assert.equal(await f.session.newThread(), true); const id = f.session.snapshot().activeThreadId;
    const blocked = gate(); let saving = false;
    f.repository.beforeSave = async value => { if (value.config.model === 'model-b' && !saving) { saving = true; await blocked.promise; } };
    const choose = f.session.selectModel('test', 'model-b'); await until(() => saving);
    f.requests[0].text('during metadata write'); f.requests[0].finish('A survives');
    f.session.setDraft('new draft', id);
    f.session.setPanelContext('Board context added during settings write');
    blocked.open(); assert.equal(await choose, true); await a.done;
    assert.equal(thread(f, 'a').messages.at(-1).content, 'A survives');
    assert.equal(thread(f, 'a', true).messages.at(-1).content, 'A survives');
    assert.equal(thread(f, id, true).draft, 'new draft');
    assert.equal(thread(f, id, true).panelContext, 'Board context added during settings write');
    assert.equal(f.app.active.panelContext, 'Board context added during settings write');
    console.log('PASS delayed settings commit retains the background transcript, draft and its panel context');
  }
  {
    const f = await fixture(), a = await start(f, 'a'); await until(() => f.requests.length === 1);
    await f.session.selectThread('b'); const workspace = gate(); let replacing = false;
    f.resources.ensureWorkspace = async () => { replacing = true; await workspace.promise; };
    const archive = f.session.archiveThread('b'); await until(() => replacing);
    f.requests[0].finish('Finished during workspace lookup'); await a.done;
    workspace.open(); assert.equal(await archive, true);
    assert.equal(thread(f, 'a').messages.at(-1).content, 'Finished during workspace lookup');
    assert.equal(thread(f, 'a', true).messages.at(-1).status, 'complete');
    console.log('PASS archiving an idle chat cannot restore a stale snapshot of a run completed during workspace IO');
  }
  {
    const f = await fixture(data => {
      for (let i = 0; i < 4; i++) {
        data.threads[0].messages.push({ id: 'u-' + i, role: 'user', content: 'historical input '.repeat(50), status: 'complete', error: '' });
        data.threads[0].messages.push({ id: 'r-' + i, role: 'assistant', content: 'historical answer '.repeat(50), status: 'complete', error: '' });
      }
    });
    const compacting = f.session.compactHistory(); await until(() => f.requests.length === 1);
    const b = await start(f, 'b'); await until(() => f.requests.length === 2);
    f.requests[0].finish('short summary'); await compacting;
    assert.equal(f.app.active.id, 'b'); assert.equal(f.app.generating, true); assert.equal(thread(f, 'b').compaction, undefined);
    f.requests[1].finish('B complete'); await b.done;
    assert.equal(thread(f, 'a', true).compaction.summary, 'short summary'); assert.equal(thread(f, 'a', true).messages.length, 8);
    console.log('PASS manual compaction runs beside another conversation and persists only its own context');
  }
  {
    const f = await fixture(), a = await start(f, 'a'); await until(() => f.requests.length === 1);
    const b = await start(f, 'b'); await until(() => f.requests.length === 2);
    f.repository.beforeSave = async () => { throw Error('disk unavailable'); };
    f.session.setDraft('unsaved'); await f.session.flushDraft(); await Promise.all([a.done, b.done]);
    assert.ok(f.session.state.saveError.includes('disk unavailable'));
    assert.ok(f.requests.every(r => r.cancellation.cancelled)); assert.equal(f.session.canNavigate, false);
    f.repository.beforeSave = async () => {}; await f.session.retrySave();
    assert.equal(f.session.state.saveError, ''); assert.equal(f.session.canNavigate, true);
    assert.equal(thread(f, 'b', true).draft, 'unsaved');
    console.log('PASS shared storage failure cancels every run, retains error until explicit retry and saves recovery state');
  }
  {
    const f = await fixture(), a = await start(f, 'a'); await until(() => f.requests.length === 1);
    const b = await start(f, 'b'); await until(() => f.requests.length === 2);
    const barrier = gate(); let writing = false;
    let fullUpdates = 0;
    f.session.subscribe(event => { if (event.data) fullUpdates++; });
    f.repository.beforeSave = async value => {
      if (!writing && value.extensions.skills.some(s => s.name === 'from-a')) { writing = true; await barrier.promise; }
    };
    const skill = name => ({ id: name, type: 'function', function: { name: 'skill_manage', arguments: JSON.stringify({
      action: 'create', document: `---\nname: ${name}\ndescription: Parallel regression\n---\nUse this skill.` }) } });
    f.requests[0].finish('', [skill('from-a')]); f.requests[1].finish('', [skill('from-b')]);
    await until(() => writing); const permission = f.session.setBrowserPolicy('enabled'); barrier.open(); await permission;
    await until(() => f.requests.length === 4); f.requests[2].finish('done'); f.requests[3].finish('done'); await Promise.all([a.done, b.done]);
    const saved = JSON.parse(f.repository.saved);
    assert.ok(saved.extensions.skills.some(s => s.name === 'from-a')); assert.ok(saved.extensions.skills.some(s => s.name === 'from-b'));
    assert.equal(saved.extensions.browserPolicy, 'enabled');
    assert.equal(fullUpdates, 0, 'Tool resource saves publish only settings');
    assert.ok(f.app.extensions.skills.some(s => s.name === 'from-a'));
    assert.ok(f.app.extensions.skills.some(s => s.name === 'from-b'));
    for (const id of ['a', 'b']) assert.equal(thread(f, id).messages.at(-1).steps[0].tools[0].status, 'complete');
    console.log('PASS concurrent tool resource writes and browser preference commit serialize without lost updates');
  }
  {
    const f = await fixture(), setup = gate(); let discovering = false;
    f.resources.testMcp = async () => { discovering = true; await setup.promise; return 1; };
    const a = await start(f, 'a'); await until(() => f.requests.length === 1);
    f.requests[0].finish('', [{ id: 'mcp', type: 'function', function: { name: 'mcp_manage', arguments: JSON.stringify({
      action: 'save', name: 'Remote', url: 'https://example.com/mcp', auth: 'none' }) } }]);
    await until(() => discovering);
    const b = await start(f, 'b'); await until(() => f.requests.length === 2);
    f.requests[1].finish('B while MCP waits'); await b.done;
    setup.open(); await until(() => f.requests.length === 3); f.requests[2].finish('A with MCP'); await a.done;
    assert.equal(JSON.parse(f.repository.saved).productivity.servers[0].name, 'Remote');
    assert.equal(thread(f, 'b', true).messages.at(-1).content, 'B while MCP waits');
    console.log('PASS slow MCP setup leaves navigation and other conversations available');
  }
  {
    const approval = new ToolApproval(), first = new Cancellation(), second = new Cancellation(), third = new Cancellation();
    const script = { language: 'shell', source: 'pwd', notice: 'Review' };
    const a = approval.request('A', 'first', first, script); await until(() => approval.title === 'A');
    const previous = approval.revision;
    assert.equal(approval.script, script);
    const b = approval.request('B', 'second', second); const rejected = assert.rejects(b, e => e.code === 'CANCELLED');
    const c = approval.request('C', 'third', third); second.cancel(); await rejected;
    assert.equal(approval.title, 'A'); approval.respond(true); await a;
    await until(() => approval.title === 'C');
    assert.equal(approval.script, undefined);
    approval.respond(true, previous);
    assert.equal(approval.title, 'C', 'A stale Linux sheet must not answer the next prompt');
    approval.respond(true); await c;
    console.log('PASS shared interaction queue preserves ownership and removes a cancelled waiting request');
  }
  {
    const browser = new BrowserSession(), owner = new Cancellation(), other = new Cancellation();
    browser.attach({ open: async () => {}, snapshot: async () => ({}), act: async () => {}, userBack: () => false, close: () => {} });
    browser.updatePolicy('enabled'); await browser.acquire('a', 'https://example.com', 'test', owner);
    browser.takeOver(); let ownerResumed = false;
    const waiting = browser.wait(owner).then(() => { ownerResumed = true; });
    await browser.wait(other); assert.equal(ownerResumed, false);
    browser.handoff(); await waiting; browser.release(owner);
    console.log('PASS browser handoff pauses only the owning conversation');
  }
}
const watchdog = setTimeout(() => { throw Error('Parallel session tests did not finish'); }, 30000);
main().catch(error => { console.error(error); process.exitCode = 1; }).finally(() => clearTimeout(watchdog));
