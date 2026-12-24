// Exercise live session state and a fresh store on the same committed records.
const assert = require('node:assert/strict');
const { test } = require('node:test');
const { Fixture, load, seed } = require('./session-fixture.cjs');
const { createEtsLoader } = require('./arkts-test.cjs');
const { ArkDataConversationStore } = load('services/ArkDataConversationStore');
const { ChatViewModel } = load('viewmodel/ChatViewModel');
const { mergeDeviceData, deviceData } = createEtsLoader({
  decorators: true, kits: { '@kit.ArkTS': {}, '@kit.CryptoArchitectureKit': {} }
})('model/DeviceMerge');

test('snapshots detach nested records and retain the persisted shape of optional data', () => {
  const { copyData } = load('model/DataCopy');
  const attachment = { name: 'one.txt', preview: undefined };
  const custom = JSON.parse('{"__proto__":{"polluted":true},"constructor":{"value":1}}');
  const source = {
    messages: [{ content: '大段消息'.repeat(65536), attachments: [attachment] }],
    draft: attachment, optional: undefined, empty: null, slots: [, undefined, null, NaN, Infinity, -0], custom
  };
  const snapshot = copyData(source);
  assert.deepEqual(structuredClone(snapshot), JSON.parse(JSON.stringify(source)));
  assert.equal(snapshot.custom.polluted, undefined);
  assert.equal(Object.hasOwn(snapshot.custom, '__proto__'), true);
  snapshot.custom.__proto__.polluted = false;
  snapshot.messages[0].attachments[0].name = 'two.txt';
  snapshot.messages.push({ content: 'another message' });
  assert.equal(custom.__proto__.polluted, true);
  assert.equal(attachment.name, 'one.txt');
  assert.equal(snapshot.draft.name, 'one.txt');
  assert.equal(source.messages.length, 1);
});

function library(count = 12, length = 64) {
  const data = seed();
  data.threads = Array.from({ length: count }, (_, i) => ({
    ...data.threads[0], id: 'thread-' + i, title: 'Title ' + i, updatedAt: 1000 - i,
    messages: Array.from({ length }, (_, j) => ({ id: 'm' + j, role: j % 2 ? 'assistant' : 'user',
      status: 'complete', error: '', content: 'body ' + j }))
  }));
  data.activeThreadId = 'thread-0';
  return data;
}

class Records {
  scopes = new Map();
  rows(scope) {
    if (!this.scopes.has(scope)) this.scopes.set(scope, new Map());
    return this.scopes.get(scope);
  }
  async read(scope, id) { return this.rows(scope).get(id); }
  async readScope(scope, ids) {
    const rows = this.rows(scope);
    return new Map(ids ? ids.filter(id => rows.has(id)).map(id => [id, rows.get(id)]) : rows);
  }
  async readScopes(scopes) { return new Map(scopes.map(scope => [scope, new Map(this.rows(scope))])); }
  async commit(entries) {
    await this.beforeCommit?.(entries);
    for (const { scope, id, text } of entries) {
      if (text === undefined) this.rows(scope).delete(id);
      else this.rows(scope).set(id, text);
    }
  }
  inlineMessageIds(id) {
    const orders = this.rows('thread-message-order');
    const record = JSON.parse(this.rows('thread').get(id));
    record.version = 2;
    record.messageIds = JSON.parse(orders.get(id));
    delete record.messageCount;
    this.rows('thread').set(id, JSON.stringify(record));
    orders.delete(id);
  }
  async indexHistoryBatch() { return false; }
  async historyCandidates() { return undefined; }
}

async function open(data = library(), prepare) {
  const records = new Records();
  const store = () => new ArkDataConversationStore(async () => records);
  await store().save(data);
  prepare?.(records);
  const { session, resources } = new Fixture(data);
  const app = new ChatViewModel();
  const repository = store();
  session.repository = session.writes.repository = repository;
  await app.initialize(session, true);
  assert.equal(app.ready, true, app.error);
  return { session, app, repository, records, errors: resources.errors, reopen: () => store().load() };
}

function gate() {
  const entered = Promise.withResolvers(), released = Promise.withResolvers();
  return { entered: entered.promise, release: released.resolve, pause() { entered.resolve(); return released.promise; } };
}

function composer(label) {
  return {
    draft: label, panelContext: label + ' panel',
    references: [{ threadId: 'thread-1', title: 'Example', capturedAt: 1, content: label, truncated: false }],
    annotations: [{ kind: 'text', path: 'notes.txt', id: 'note', location: 'line 1', version: 'v', comment: label }],
    attachments: [{ id: 'pdf', name: 'report.pdf', path: 'attachments/pdf/report.pdf', workspaceId: 'thread-0',
      size: 11, original: true, mime: 'application/pdf' }],
    pendingInputs: [{ id: 'queued', mode: 'followUp', text: label }]
  };
}

test('receiving a newer history preserves the entire local composer, including edits during commit', async () => {
  for (const mode of ['newer', 'blank', 'longer']) {
    const local = library(3, 2), remote = library(3, mode === 'longer' ? 4 : 2);
    const expected = composer('local');
    Object.assign(local.threads[0], expected);
    if (mode !== 'blank') Object.assign(remote.threads[0], composer('remote'));
    remote.threads[0].updatedAt++;
    const { session, app, records, reopen } = await open(local);
    const write = gate();
    records.beforeCommit = () => write.pause();
    const merge = session.receiveFromDevice(async data => (await mergeDeviceData(data, deviceData(remote))).data);
    await write.entered;
    if (mode === 'longer') {
      expected.draft = 'still typing';
      app.setDraft(expected.draft);
      session.setPanelContext(expected.panelContext = 'updated panel');
      await app.flushDraft();
    }
    write.release();
    assert.equal(await merge, true, app.error);
    for (const thread of [session.requireThread('thread-0'), (await reopen()).threads[0]]) {
      assert.equal(thread.messages.length, remote.threads[0].messages.length);
      for (const key of Object.keys(expected)) {
        assert.deepEqual(structuredClone(thread[key]), expected[key], mode + ' ' + key);
      }
    }
  }
});

test('a draft flush during failed navigation survives rollback and another edit during the flush', async () => {
  for (const failFlush of [false, true]) {
    const { session, app, records, reopen } = await open();
    const navigation = gate();
    let attempts = 0;
    records.beforeCommit = async () => {
      if (++attempts === 1) {
        await navigation.pause();
        throw new Error('navigation failed');
      }
      if (attempts === 2) {
        if (failFlush) throw new Error('flush failed');
        session.setDraft('last edit', 'thread-1');
      }
    };
    const selected = session.selectThread('thread-1');
    await navigation.entered;
    assert.equal(app.active.id, 'thread-1');
    app.setDraft('during navigation');
    await app.flushDraft();
    await app.flushDraft();
    navigation.release();
    assert.equal(await selected, false);
    assert.equal(app.active.id, 'thread-0');
    assert.match(app.error, /navigation failed/);
    if (failFlush) {
      assert.match(app.saveError, /flush failed/);
      assert.equal(attempts, 2);
      await session.retrySave();
    }
    assert.equal(app.saveError, '');
    assert.equal(attempts, 3);
    const loaded = await reopen();
    assert.equal(loaded.activeThreadId, 'thread-0');
    assert.equal(loaded.threads[1].draft, failFlush ? 'during navigation' : 'last edit');
  }
});

test('extending an unfinished query cannot hide an earlier disk hit', async () => {
  for (const indexed of [false, true]) for (const archived of [false, true]) {
    const data = library();
    data.threads[7].messages[1].content = '北海蓝鲸报告';
    data.threads[7].archived = archived;
    const { app, records } = await open(data);
    const shorter = gate();
    records.historyCandidates = async query => {
      if (query === '蓝鲸报') await shorter.pause();
      return indexed ? new Map([['thread-7', new Set(['m1'])]]) : undefined;
    };
    const hits = query => Array.from(app.filteredThreads(query, archived), item => item.id);
    await app.searchConversationHistory('蓝鲸报告');
    assert.deepEqual(hits('蓝鲸报告'), ['thread-7']);
    const previous = app.searchConversationHistory('蓝鲸报');
    await shorter.entered;
    assert.deepEqual(hits('蓝鲸报'), []);
    await app.searchConversationHistory('蓝鲸报告');
    shorter.release();
    await previous;
    assert.deepEqual(hits('蓝鲸报告'), ['thread-7']);
  }
});

test('all viewers pin watched history until the last watch changes or disconnects', async () => {
  const { CollaborationSessions } = load('services/CollaborationSessions');
  for (const length of [2, 64]) {
    const { session, app, errors } = await open(library(12, length));
    const hub = new CollaborationSessions(() => 'epoch');
    hub.attach(session);
    const closed = [], released = new Set();
    session.subscribe(event => { if (event.transcript?.released) released.add(event.threadId); });
    function connect(key) {
      const sent = [];
      hub.connect(key, { send: async packet => { sent.push(packet); }, close: error => closed.push(error) });
      return sent;
    }
    function watch(key, threadId) { hub.receive(key, { version: 2, kind: 'watch', threadId, watchId: key + threadId }); }
    const first = connect('one'), second = connect('two');
    watch('one', 'thread-0');
    watch('two', 'thread-0');
    await new Promise(setImmediate);
    for (const packets of [first, second]) assert.equal(packets.find(p => p.snapshot).output.messages.length, length);
    for (let i = 1; i <= 7; i++) assert.ok(await session.selectThread('thread-' + i), app.error);
    assert.deepEqual(Array.from(errors), []);
    assert.equal(session.requireThread('thread-0').messages.length, length);
    released.clear(); // thread-2 was eligible for eviction before this watch.
    watch('one', 'thread-1');
    watch('one', 'thread-2');
    await new Promise(setImmediate);
    assert.equal(first.at(-1).output.thread.id, 'thread-2');
    assert.ok(await session.selectThread('thread-8'), app.error);
    assert.ok(await session.forkThread('m1'), app.error);
    await new Promise(setImmediate);
    assert.equal(second.filter(p => p.kind === 'catalog').at(-1).threads.length, 13);
    assert.equal(session.requireThread('thread-0').messages.length, length);
    hub.disconnect('two');
    for (let i = 3; i <= 11; i++) assert.ok(await session.selectThread('thread-' + i), app.error);
    assert.ok(session.requireThread('thread-0').deferredHistory);
    assert.ok(released.has('thread-0'));
    assert.ok(!released.has('thread-2'));
    assert.equal(session.requireThread('thread-2').messages.length, length);
    watch('one', '');
    assert.ok(await session.selectThread('thread-1'), app.error);
    assert.ok(session.requireThread('thread-2').deferredHistory);
    hub.disconnect('one');
    assert.deepEqual(closed, []);
    assert.deepEqual(Array.from(errors), []);
  }
});

const { Cancellation } = load('services/Cancellation');

test('storage reads only required histories and does not retain complete messages', async () => {
  const data = library();
  const attachment = id => ({ id, name: id + '.jpg', mime: 'image/jpeg', path: id + '.jpg', size: 12 });
  const prompt = data.threads[8].messages[0];
  prompt.attachments = [attachment('a')];
  prompt.versions = { selected: 1, others: [{ messages: [
    { ...prompt, id: 'old-user', attachments: [attachment('old')] },
    { ...data.threads[8].messages[1], id: 'old-answer' }
  ] }] };
  data.threads[10].pendingInputs = [{ id: 'queued', mode: 'followUp', text: 'later', attachments: [attachment('pending')] }];
  const { app, repository, session } = await open(data);
  const read = repository.loadHistory.bind(repository);
  let reads = 0;
  repository.loadHistory = (thread, retain) => { reads++; assert.equal(retain, false); return read(thread, retain); };
  for (const category of ['cache', 'diagnostics', 'usage', 'feedback', 'backups', 'workspace', 'sessions']) {
    const index = await app.storageIndex(category);
    if (category === 'sessions') assert.equal(index.sessions.get('thread-9').count, 64);
    if (category === 'workspace') assert.equal(index.workspaces.get('thread-9'), 'Title 9');
    assert.equal(reads, 0, category);
  }
  for (const category of ['overview', 'attachments']) {
    reads = 0;
    const index = await app.storageIndex(category);
    assert.equal(index.attachments.get('a.jpg'), 'a.jpg');
    assert.equal(index.attachments.get('old.jpg'), 'old.jpg');
    assert.equal(index.attachments.get('pending.jpg'), 'pending.jpg');
    assert.equal(reads, 12);
    assert.ok(session.requireThread('thread-8').deferredHistory);
  }
});

test('a cancelled scan releases queued navigation after the one in-flight read', async () => {
  for (const action of ['overview', 'attachments', 'export']) {
    const { app, session, repository } = await open();
    const read = repository.loadHistory.bind(repository), first = gate();
    let reads = 0;
    repository.loadHistory = async (...args) => { reads++; await first.pause(); return read(...args); };
    const cancellation = new Cancellation();
    const start = () => action === 'export' ? app.exportSnapshot(cancellation) : app.storageIndex(action, cancellation);
    const scanning = start();
    await first.entered;
    const selection = session.selectThread('thread-9');
    cancellation.cancel();
    first.release();
    await assert.rejects(scanning, { code: 'CANCELLED' });
    assert.ok(await selection);
    await assert.rejects(start(), { code: 'CANCELLED' });
    assert.equal(reads, 1);
  }
});

test('workspace file attribution loads only the conversations sharing the requested workspace', async () => {
  const data = library();
  data.projects = [{ id: 'p', workspaceId: 'shared', name: 'Shared', instructions: '', createdAt: 1, updatedAt: 1 }];
  data.threads[3].projectId = data.threads[7].projectId = 'p';
  data.threads[6].parentThreadId = 'thread-4';
  data.threads[6].sideChatContext = 'context';
  for (const i of [3, 6]) {
    data.threads[i].messages[1].steps = [{ content: 'wrote a file', tools: [{ status: 'complete', output: 'ok',
      call: { type: 'function', id: 'write', function: { name: 'write_file', arguments: '{"path":"./result.md"}' } } }] }];
  }
  data.threads[9].messages[0].replyVersions = { selected: 0, others: [{ messages: [
    { ...data.threads[3].messages[1], id: 'earlier-answer' }
  ] }] };
  const { app, repository } = await open(data);
  const read = repository.loadHistory.bind(repository), ids = [];
  repository.loadHistory = (thread, retain) => { assert.equal(retain, false); ids.push(thread.id); return read(thread, retain); };
  assert.equal(await app.aiAssistedFile('shared', 'original.md'), false);
  assert.deepEqual(ids.splice(0), ['thread-3', 'thread-7']);
  assert.equal(await app.aiAssistedFile('shared', 'result.md'), true);
  assert.deepEqual(ids.splice(0), ['thread-3'], 'Stop at the first matching edit');
  assert.equal(await app.aiAssistedFile('thread-4', 'result.md'), true);
  assert.deepEqual(ids.splice(0), ['thread-4', 'thread-6'], 'Include child conversations sharing a workspace');
  assert.equal(await app.aiAssistedFile('thread-2', 'result.md'), false);
  assert.deepEqual(ids.splice(0), ['thread-2']);
  assert.equal(await app.aiAssistedFile('thread-9', 'result.md'), true, 'An alternate reply can leave a file on disk');
  assert.deepEqual(ids, ['thread-9']);
});

test('a bulk workspace lookup visits each project once and rejects missing owners', () => {
  const { workspaceLookup } = load('model/Project');
  let reads = 0;
  const projects = Array.from({ length: 500 }, (_, i) => ({ get id() { reads++; return 'p' + i; }, workspaceId: 'w' + i }));
  const resolve = workspaceLookup({ projects });
  for (let i = 0; i < projects.length; i++) assert.equal(resolve({ projectId: 'p' + i }), 'w' + i);
  assert.ok(reads <= projects.length * 2, reads);
  assert.throws(() => resolve({ projectId: 'missing' }), /项目不存在/);
  assert.equal(resolve({ id: 'child', subagent: { rootId: 'owner' } }), 'owner');
  assert.equal(resolve({ id: 'branch', parentThreadId: 'root' }), 'branch');
});

test('a device merge cannot persist combined assistant data that will fail to reopen', async () => {
  for (const field of ['memories', 'templates']) {
    const local = library(2, 2), remote = library(2, 2);
    const make = id => field === 'memories' ? { id, content: id, threadId: '', updatedAt: 1 } :
      { id, name: id, content: id };
    local.productivity = { memories: [], templates: [], servers: [] };
    remote.productivity = { memories: [], templates: [], servers: [] };
    local.productivity[field] = Array.from({ length: 100 }, (_, i) => make('item-' + i));
    remote.productivity[field] = [make('new')];
    const { app, records, reopen } = await open(local);
    let commits = 0;
    records.beforeCommit = () => { commits++; };
    const receive = () => app.receiveFromDevice(async data => (await mergeDeviceData(data, deviceData(remote))).data);
    const ok = await receive();
    const disk = await reopen();
    assert.equal(ok, false);
    assert.match(app.error, /助手资料数量/);
    assert.equal(commits, 0);
    assert.deepEqual(structuredClone(disk.productivity[field]), local.productivity[field]);
    remote.productivity[field] = [make('item-99')];
    assert.equal(await receive(), true, app.error);
    assert.equal((await reopen()).productivity[field].length, 100);
  }
});

test('merging children on both devices keeps the parent catalog valid regardless of which parent is newer', async () => {
  function team(id, name) {
    const data = library(2, 2);
    const [root, child] = data.threads;
    root.subagentIds = [id];
    child.id = id;
    child.parentThreadId = root.id;
    child.subagent = { rootId: root.id, mode: 'spawn', name };
    return data;
  }
  for (const newer of [true, false]) {
    const { app, reopen } = await open(team('local', 'worker'));
    const remote = team('peer', 'reviewer');
    remote.threads[0].updatedAt += newer ? 1 : -1;
    const receive = () => app.receiveFromDevice(async data => (await mergeDeviceData(data, deviceData(remote))).data);
    assert.equal(await receive(), true, app.error);
    const disk = await reopen();
    assert.deepEqual([...disk.threads[0].subagentIds].sort(), ['local', 'peer']);
    assert.equal(await receive(), true, app.error);
    assert.equal((await reopen()).threads.length, 3);

    // The same sibling name cannot describe two independent workers.
    remote.threads[1].id = 'duplicate';
    remote.threads[0].subagentIds = ['duplicate'];
    assert.equal(await receive(), false);
    assert.match(app.error, /unique among siblings/);
    assert.equal((await reopen()).threads.length, 3);
  }
});

for (const version of [2, 3]) {
  test('failed device imports preserve resident histories and disk records, manifest v' + version, async () => {
    for (const failure of ['read', 'merge', 'commit']) {
      const { app, session, repository, records, reopen } = await open(library(), database => {
        if (version === 2) {
          for (const id of database.rows('thread').keys()) database.inlineMessageIds(id);
        }
      });
      await repository.pending;
      for (const text of records.rows('thread').values()) assert.equal(JSON.parse(text).version, 3);
      await session.loadHistory('thread-2');
      const live = session.requireThread('thread-2');
      const active = app.active.records;
      const transcripts = [];
      session.subscribe(event => { if (event.transcript) transcripts.push(event.threadId); });
      const read = repository.loadHistory.bind(repository);
      repository.loadHistory = async (thread, ...args) => {
        if (failure === 'read' && thread.id === 'thread-5') throw new Error('read failed');
        return read(thread, ...args);
      };
      records.beforeCommit = async () => { throw new Error('commit failed'); };
      const ok = await app.receiveFromDevice(async data => {
        assert.ok(data.threads.every(thread => thread.messages.length === 64));
        data.threads[0].messages[0].content = 'merged';
        data.threads[2].title = 'merged';
        if (failure === 'merge') throw new Error('merge failed');
        return data;
      });
      assert.equal(ok, false);
      assert.match(app.error, new RegExp(failure + ' failed'));
      assert.deepEqual(transcripts, []);
      assert.equal(app.active.records.length, active.length);
      assert.equal(session.requireThread('thread-2'), live);
      assert.equal(live.title, 'Title 2');
      assert.equal(live.messages.length, 64);
      assert.equal(app.threads.filter(t => t.records.length).length, 2);
      for (const [id, saved] of repository.saved) {
        if (id !== 'thread-2') assert.equal(saved.messages, undefined, id);
      }
      assert.ok(Array.from(repository.capture.captured.values()).every(t => !t.messageCount || t.messageCount === 64 &&
        t === repository.saved.get('thread-2').capture));
      records.beforeCommit = undefined;
      session.setDraft('after failure');
      await session.flushDraft();
      assert.ok(await session.selectThread('thread-3'));
      const disk = await reopen();
      assert.equal(disk.threads[0].draft, 'after failure');
      assert.equal(disk.threads[0].messages[0].content, 'body 0');
      assert.equal(disk.threads[2].title, 'Title 2');
      assert.ok(disk.threads.every(thread => thread.messages.length === 64));
    }
  });
}

test('a draft and an incoming transfer survive concurrent order migration in a mixed-format library', async () => {
  // Start with current preferences so no first-run settings save can promote the old order before the startup frame.
  const data = await (await open()).reopen();
  for (const failMigration of [false, true]) {
    for (const failTransfer of [false, true]) {
      const migration = gate();
      const { app, session, reopen } = await open(data, records => {
        records.rows('thread').set('thread-2', JSON.stringify(data.threads[2]));
        records.rows('thread-message-order').delete('thread-2');
        records.scopes.delete('thread-messages:thread-2');
        records.inlineMessageIds('thread-4');
        records.beforeCommit = async entries => {
          if (!entries.some(row => row.scope === 'thread-message-order' && row.id === 'thread-4')) return;
          records.beforeCommit = undefined;
          await migration.pause();
          if (failMigration) throw new Error('migration interrupted');
        };
      });
      await migration.entered;
      const received = app.receiveFromDevice(async candidate => {
        for (const i of [2, 4]) candidate.threads[i].messages[0].content = 'received';
        if (failTransfer) throw new Error('transfer interrupted');
        return candidate;
      });
      session.setDraft('typed during migration');
      await session.flushDraft();
      migration.release();
      assert.equal(await received, !failTransfer, app.error);
      if (failTransfer) assert.match(app.error, /transfer interrupted/);
      const disk = await reopen();
      assert.equal(disk.threads[0].draft, 'typed during migration');
      assert.ok(disk.threads.every(thread => thread.messages.length === 64));
      for (const i of [2, 4]) assert.equal(disk.threads[i].messages[0].content, failTransfer ? 'body 0' : 'received');
    }
  }
});

test('backup workspaces are prepared once per project, with standalone parents ready before shared children', async () => {
  const { session, app, reopen } = await open(library(2, 2));
  const imported = library(64, 2);
  imported.projects = [{ id: 'project', name: 'Project', workspaceId: 'shared', instructions: '', createdAt: 1, updatedAt: 1 }];
  imported.threads.forEach((thread, index) => {
    thread.id = 'added-' + index;
    thread.projectId = 'project';
  });
  imported.activeThreadId = 'added-2';
  Object.assign(imported.threads[0], { projectId: undefined, sideChatContext: 'branch', parentThreadId: 'added-1' });
  imported.threads[1].projectId = undefined;
  const workspaces = [];
  session.resources.ensureWorkspace = async (id, shared) => {
    if (shared === 'added-1') assert.ok(workspaces.includes('added-1'), 'parent workspace must exist first');
    workspaces.push(shared || id);
  };
  assert.equal(await app.importSnapshot(imported), true, app.error);
  assert.equal(workspaces.filter(id => id === 'shared').length, 1);
  assert.equal((await reopen()).threads.length, 66);
});

test('adding a backup keeps existing transcripts deferred on success and rollback', async () => {
  for (const fail of [true, false]) {
    const { app, repository, records, reopen } = await open();
    const incoming = library(1, 2);
    incoming.threads[0].id = incoming.activeThreadId = 'restored';
    repository.loadHistory = async () => { throw new Error('backup should not load existing transcripts'); };
    if (fail) records.beforeCommit = async () => { throw new Error('commit failed'); };
    assert.equal(await app.importSnapshot(incoming), !fail, app.error);
    if (fail) assert.match(app.error, /commit failed/);
    assert.equal(app.active.records.length, 60);
    const disk = await reopen();
    assert.equal(disk.threads.length, fail ? 12 : 13);
    assert.ok(disk.threads.slice(0, 12).every(thread => thread.messages.length === 64));
  }
});

test('collaboration reprojects only the changed thread except for a global save error', async () => {
  const { CollaborationSessions } = load('services/CollaborationSessions');
  const { session } = await open(library(100, 2));
  const hub = new CollaborationSessions(() => 'epoch');
  hub.attach(session);
  const sent = [];
  hub.connect('viewer', { send: async packet => { sent.push(packet); }, close: error => assert.fail(error) });
  await new Promise(setImmediate);
  const original = session.collaborationSummary.bind(session);
  const reads = [];
  session.collaborationSummary = thread => { reads.push(thread.id); return original(thread); };
  session.publish('state');
  session.contextProgress('thread-3', 'estimating');
  session.setDraft('typing');
  assert.deepEqual(reads, []);
  assert.equal(sent.length, 1);
  session.execution('thread-3').state.phase = 'running';
  session.publish('state', 'thread-3');
  await new Promise(setImmediate);
  assert.deepEqual(reads, ['thread-3']);
  assert.equal(sent.at(-1).threads[3].phase, 'running');
  session.application.saveError = 'save failed';
  // Cancelling a running turn can emit a scoped event before the final global state.
  session.publish('state', 'thread-3');
  session.publish('state');
  await new Promise(setImmediate);
  assert.ok(sent.at(-1).threads.every(item => item.error === 'save failed'));
  session.application.saveError = '';
  session.publish('snapshot');
  await new Promise(setImmediate);
  assert.ok(sent.at(-1).threads.every(item => !item.error));
  hub.disconnect('viewer');
});

test('live IDs, order and published rows agree after a failed batch and replacing the last thread', async () => {
  const { session, app, records, reopen } = await open(library(3, 2));
  const changes = [];
  session.subscribe(event => { if (event.threadList) changes.push(event.threadList); });
  async function verify() {
    const order = Array.from(session.data.threads, row => row.id);
    assert.deepEqual(Array.from(app.threads, row => row.id), order);
    assert.deepEqual(Array.from((await reopen()).threads, row => row.id), order);
    assert.equal(app.active.id, session.data.activeThreadId);
    for (const row of session.data.threads) assert.equal(session.requireThread(row.id), row);
  }
  const first = session.requireThread('thread-0');
  records.beforeCommit = () => { throw new Error('offline'); };
  assert.equal(await session.deleteThreads(['thread-0', 'thread-1']), false);
  assert.equal(changes.length, 0);
  await verify();
  records.beforeCommit = undefined;
  assert.ok(await session.archiveThreads(['thread-0', 'thread-1'], true), app.error);
  assert.equal(first.archived, true);
  await verify();
  assert.ok(await session.archiveThreads(['thread-0', 'thread-1'], false), app.error);
  assert.equal(session.requireThread('thread-0'), first);
  await verify();
  const ids = ['thread-0', 'thread-1', 'thread-2'];
  assert.ok(await session.deleteThreads(ids), app.error);
  assert.equal(changes.length, 3);
  assert.deepEqual(Array.from(changes[2].removed), ids);
  assert.equal(changes[2].added[0].id, app.active.id);
  for (const id of ids) assert.throws(() => session.requireThread(id));
  await verify();
});
