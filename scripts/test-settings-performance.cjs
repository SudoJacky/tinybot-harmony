const { showNotice } = require('./arkts-test.cjs').createEtsLoader()('common/Toast');
// Real session and view-model code; hold disk IO to inspect the settings page mid-save.
const { load, Fixture, seed } = require('./session-fixture.cjs');
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm'), assert = require('node:assert/strict');
const { performance } = require('node:perf_hooks');
const root = path.resolve(__dirname, '..');
const { ts, compileScript } = require('./arkts-test.cjs');
const { ChatViewModel } = load('viewmodel/ChatViewModel');
const { MessageViewModel } = load('viewmodel/SessionViewModels');
const { ConversationCapture } = load('model/ConversationCapture');
const { defaultAssistantOptions } = load('model/AssistantOptions');
const panelSource = path.join(root, 'entry/src/main/ets/views/SettingsPanel.ets');
const emitted = path.join(root, 'entry/build/default/cache/default/default@CompileArkTS/esmodule/debug/entry/src/main/ets/views/SettingsPanel.ts');
assert.ok(fs.statSync(emitted).mtimeMs >= fs.statSync(panelSource).mtimeMs, 'Build before testing the UI callbacks');
const tree = ts.createSourceFile(emitted, fs.readFileSync(emitted, 'utf8'), ts.ScriptTarget.Latest, true);
const declaration = tree.statements.find(n => ts.isClassDeclaration(n) && n.name.text === 'SettingsPanel');
const names = ['blocked', 'canEdit', 'resetAssistantDraft', 'saveToggle', 'setToggleDraft', 'savedToggleValue'];
const globals = { showNotice, exports: {}, defaultAssistantOptions, ...load('model/DataCopy') };
vm.runInNewContext(compileScript(`class Panel {
${declaration.members.filter(n => names.includes(n.name?.getText(tree))).map(n => n.getText(tree)).join('\n')}
} exports.Panel = Panel;`), globals);
function holdSave() {
  const entered = Promise.withResolvers();
  const release = Promise.withResolvers();
  return {
    pause() { entered.resolve(); return release.promise; },
    resume: release.resolve,
    waitForEntry(work) {
      return Promise.race([entered.promise, work.then(() => assert.fail('Save finished before reaching the repository'))]);
    }
  };
}
function panel(app) {
  const toasts = [];
  const value = Object.assign(new globals.exports.Panel(), { app, settings: app.settings,
    toggleRevisions: new Map(), appearance: {},
    getUIContext: () => ({ getPromptAction: () => ({ showToast: value => toasts.push(value.message) }) }) });
  value.resetAssistantDraft(); return { value, toasts };
}
async function setup() {
  const f = new Fixture(), app = new ChatViewModel(); await app.initialize(f.session); app.openSettings();
  return { f, app, ...panel(app) };
}
const watchdog = setTimeout(() => { throw Error('Settings performance tests did not finish'); }, 30000);
(async () => {
  const data = seed();
  data.threads = Array.from({ length: 20 }, (_, index) => ({ ...data.threads[0], id: 'chat-' + index,
    messages: Array.from({ length: 50 }, (_, i) => ({ id: 'message-' + i, role: i % 2 ? 'assistant' : 'user',
      content: 'history '.repeat(256), status: 'complete', error: '' })) }));
  data.activeThreadId = 'chat-0';
  data.threads[12].memorySnapshot = 'legacy snapshot';
  data.providerProfiles[0].models.push('another');
  const f = new Fixture(data), app = new ChatViewModel(); await app.initialize(f.session); app.openSettings();
  const ui = panel(app), held = holdSave(); let snapshots = 0, messageUpdates = 0, contextMs = 0;
  const snapshot = f.session.snapshot.bind(f.session), refresh = f.session.refreshContext.bind(f.session);
  f.session.snapshot = () => { snapshots++; return snapshot(); };
  f.session.refreshContext = () => { const start = performance.now(); refresh(); contextMs += performance.now() - start; };
  const threadViews = app.threads, messages = app.active.messages, captureIds = [];
  const update = MessageViewModel.prototype.update;
  MessageViewModel.prototype.update = function(data) { messageUpdates++; return update.call(this, data); };
  f.repository.beforeSave = held.pause;
  const save = f.repository.save.bind(f.repository);
  const checkpoints = [];
  f.repository.save = (data, ids, changes) => { captureIds.push(ids); checkpoints.push(changes); return save(data, ids, changes); };
  const start = performance.now();
  const toggleSave = ui.value.saveToggle('readOnly', true);
  await held.waitForEntry(toggleSave);
  const editableDuringSave = ui.value.canEdit();
  held.resume(); await toggleSave;
  console.log(JSON.stringify({ editableDuringSave, snapshots, messageUpdates, contextMs: Math.round(contextMs), saveMs: Math.round(performance.now() - start) }));
  assert.equal(editableDuringSave, true, 'Saving one toggle must leave unrelated settings editable');
  assert.equal(snapshots, 0, 'A preference change must not copy all transcripts');
  assert.equal(messageUpdates, 0, 'A preference change must not reproject historical messages');
  assert.equal(app.productivity.options.readOnly, true);
  assert.equal(app.threads, threadViews); assert.equal(app.active.messages, messages);
  assert.equal(captureIds.length, 1); assert.equal(captureIds[0].length, 0, 'Reuse unchanged transcript files');
  await app.flushDraft();
  assert.equal(captureIds.length, 1, 'A clean draft does not trigger a save before changing the language');
  const productivity = { ...app.productivity, options: { ...app.productivity.options,
    title: { providerId: 'fixture-provider', modelId: 'fixture-model' } } };
  assert.equal(await f.session.saveProductivity(productivity), true, f.session.state.error);
  assert.equal(await f.session.saveSearch({ provider: 'bing-browser', enabled: true, baseUrl: '', apiKey: '' }),
    true, f.session.state.error);
  assert.equal(app.productivity.options.title.modelId, 'fixture-model');
  assert.equal(app.productivity.options.search.provider, 'bing-browser');
  assert.equal(snapshots, 0, 'Model and search settings reuse the existing transcripts');
  assert.equal(messageUpdates, 0, 'Model and search settings do not update message views');
  assert.equal(app.threads, threadViews);
  assert.equal(app.active.messages, messages);
  assert.equal(captureIds.length, 3);
  assert.ok(captureIds.every(ids => ids.length === 0));
  const saveDraft = () => app.saveMemoryDraft('chat-0', 'message-1', ['Short answers'], 'thread');
  f.repository.beforeSave = async () => { throw Error('memory disk full'); };
  await assert.rejects(saveDraft(), /memory disk full/);
  assert.equal(app.productivity.memories.length, 0);
  assert.equal((await f.repository.load()).threads[12].memorySnapshot, 'legacy snapshot');
  f.repository.beforeSave = async () => {};
  assert.equal(await saveDraft(), 1);
  assert.equal(await saveDraft(), 0, 'A duplicate memory causes no additional write');
  assert.equal(app.productivity.memories[0].sourceMessageId, 'message-1');
  assert.equal((await f.repository.load()).threads[12].memorySnapshot, undefined);
  assert.equal(await app.saveProductivity({ ...app.productivity, memories: [] }), true);
  assert.equal(app.productivity.memories.length, 0);
  const document = '---\nname: demo\ndescription: demo skill\n---\nRead the reference.';
  assert.equal(await f.session.saveSkill('', document, []), true, f.session.state.error);
  assert.equal(app.extensions.skills.find(s => s.name === 'demo').enabled, true);
  assert.equal(await app.changeSkill('demo'), true);
  assert.equal(app.extensions.skills.find(s => s.name === 'demo').enabled, false);
  await f.session.setBrowserPolicy('disabled');
  assert.equal(app.extensions.browserPolicy, 'disabled');
  assert.equal(snapshots, 0, 'Memory, skill and permission edits must not clone the session');
  assert.equal(messageUpdates, 0, 'History must not be projected again');
  assert.equal(app.threads, threadViews);
  assert.equal(app.active.messages, messages);
  assert.deepEqual(JSON.parse(JSON.stringify(captureIds.slice(3))), [['chat-12'], ['chat-12'], [], [], [], []]);
  assert.deepEqual(JSON.parse(JSON.stringify(checkpoints[4])), [{ threadId: 'chat-12' }]);
  MessageViewModel.prototype.update = update;
  console.log('PASS preference edits across 1,000 messages reuse history and invalidate only affected memory metadata');

  const pending = seed();
  pending.productivity.options.autoMemory = true;
  pending.threads[0].messages = data.threads[0].messages.slice(0, 2);
  pending.threads[0].memoryPending = [{ userId: 'message-0', answerId: 'message-1',
    providerId: 'test', modelId: 'model', queuedAt: Date.now() }];
  const review = new Fixture(pending), reviewApp = new ChatViewModel();
  await reviewApp.initialize(review.session);
  const reviewRows = reviewApp.active.messages;
  assert.equal(reviewApp.pendingMemoryCount, 1);
  review.repository.beforeSave = async () => { throw Error('toggle disk full'); };
  assert.equal(await review.session.setSettingsToggle('autoMemory', false), false);
  assert.equal(reviewApp.pendingMemoryCount, 1);
  assert.equal((await review.repository.load()).threads[0].memoryPending.length, 1);
  review.repository.beforeSave = async () => {};
  assert.equal(await review.session.setSettingsToggle('autoMemory', false), true);
  assert.equal(reviewApp.pendingMemoryCount, 0);
  assert.equal((await review.repository.load()).threads[0].memoryPending, undefined);
  assert.equal(reviewApp.active.messages, reviewRows);
  console.log('PASS the pending memory count follows committed preferences through failure and retry');

  const startupData = seed();
  startupData.threads[0].draft = 'Keep this unsent draft';
  const startup = new Fixture(startupData), startupApp = new ChatViewModel();
  await startupApp.initialize(startup.session);
  startupApp.openSettings();
  assert.equal(startupApp.active.id, 'thread-1', 'Older settings resume the last chat by default');
  assert.equal(startupApp.settings.newChatOnStartup, false);
  const startupPanel = panel(startupApp).value;
  let startupContextRefreshes = 0;
  const refreshStartupContext = startup.session.refreshContext.bind(startup.session);
  startup.session.refreshContext = () => { startupContextRefreshes++; refreshStartupContext(); };
  await startupPanel.saveToggle('newChatOnStartup', true);
  assert.equal(startupContextRefreshes, 0, 'Startup preferences do not change the current request context');
  assert.equal(startupApp.active.id, 'thread-1', 'Saving only affects the next cold launch');
  const savedStartup = await startup.repository.load();
  assert.equal(savedStartup.config.newChatOnStartup, true);
  const continued = new Fixture(savedStartup);
  await continued.session.initialize(true);
  assert.equal(continued.session.snapshot().activeThreadId, 'thread-1', 'Continue chat overrides the startup preference');
  assert.equal(continued.session.snapshot().threads.length, 1);
  const cold = new Fixture(savedStartup);
  await cold.session.initialize();
  const coldData = await cold.repository.load();
  assert.notEqual(coldData.activeThreadId, 'thread-1');
  const blank = coldData.threads.find(thread => thread.id === coldData.activeThreadId);
  assert.equal(blank.messages.length, 0);
  assert.equal(blank.draft, '');
  assert.equal(coldData.threads.find(thread => thread.id === 'thread-1').draft, 'Keep this unsent draft');
  const repeated = new Fixture(coldData);
  await repeated.session.initialize();
  assert.equal(repeated.session.snapshot().activeThreadId, blank.id);
  assert.equal(repeated.session.snapshot().threads.length, 2, 'An untouched startup chat is reused');
  await startupPanel.saveToggle('newChatOnStartup', false);
  const reopened = new Fixture(await startup.repository.load());
  await reopened.session.initialize();
  assert.equal(reopened.session.snapshot().activeThreadId, 'thread-1');
  console.log('PASS startup preference persists, preserves drafts, and respects an explicit continue-chat launch');

  const effortFixture = new Fixture(data), effortApp = new ChatViewModel();
  await effortApp.initialize(effortFixture.session);
  const effortViews = effortApp.threads, effortMessages = effortApp.active.messages, effortCaptures = [];
  const capture = new ConversationCapture();
  let captured = capture.captureRecords(effortFixture.session.data);
  const effortSnapshot = effortFixture.session.snapshot.bind(effortFixture.session);
  const effortRefresh = effortFixture.session.refreshContext.bind(effortFixture.session);
  const effortSave = effortFixture.repository.save.bind(effortFixture.repository);
  let effortSnapshots = 0, effortUpdates = 0, contextRefreshes = 0;
  effortFixture.session.snapshot = () => { effortSnapshots++; return effortSnapshot(); };
  effortFixture.session.refreshContext = () => { contextRefreshes++; return effortRefresh(); };
  MessageViewModel.prototype.update = function(data) { effortUpdates++; return update.call(this, data); };
  effortFixture.repository.save = (data, ids, checkpoints) => {
    const next = capture.captureRecords(data, ids, checkpoints);
    const activeId = effortApp.active.id;
    const retainedActiveRows = next.threads.get(activeId).sameRows(captured.threads.get(activeId));
    effortCaptures.push({ ids, checkpoints, retainedActiveRows });
    captured = next;
    return effortSave(data);
  };
  try { assert.equal(await effortApp.setReasoningEffort('high'), true); }
  finally { MessageViewModel.prototype.update = update; }
  assert.equal(effortSnapshots, 0, 'Changing effort must not clone transcripts');
  assert.equal(effortUpdates, 0, 'Changing effort must not update historical message views');
  assert.equal(contextRefreshes, 0, 'Changing effort alone does not change retained context');
  assert.equal(effortCaptures.length, 1);
  assert.deepEqual(Array.from(effortCaptures[0].ids), [effortApp.active.id]);
  assert.deepEqual(Array.from(effortCaptures[0].checkpoints, item => [item.threadId, item.messageId]), [[effortApp.active.id, undefined]]);
  assert.equal(effortApp.threads, effortViews); assert.equal(effortApp.active.messages, effortMessages);
  assert.equal(effortApp.active.reasoningEffort, 'high'); assert.equal(effortApp.currentConfig.reasoning, 'high');
  assert.equal((await effortFixture.repository.load()).threads[0].reasoningEffort, 'high');
  console.log('PASS reasoning effort saves do not traverse unrelated transcripts or reproject messages');

  const other = effortApp.threads[1], otherMessages = other.messages;
  const updatedMessages = MessageViewModel.prototype.update;
  MessageViewModel.prototype.update = function(message) { effortUpdates++; return updatedMessages.call(this, message); };
  try {
    assert.equal(await effortApp.renameThread(other.id, 'Target title'), true);
    assert.equal(await effortApp.pinThread(other.id), true);
  } finally { MessageViewModel.prototype.update = updatedMessages; }
  assert.equal(effortSnapshots, 0); assert.equal(effortUpdates, 0); assert.equal(contextRefreshes, 0);
  assert.equal(effortApp.threads, effortViews); assert.equal(other.messages, otherMessages);
  assert.equal(effortCaptures.length, 3);
  for (const write of effortCaptures.slice(1)) {
    assert.deepEqual(Array.from(write.ids), [other.id]);
    assert.deepEqual(Array.from(write.checkpoints, item => [item.threadId, item.messageId]), [[other.id, undefined]]);
  }
  assert.equal(effortApp.filteredThreads('Target title', false)[0], other);
  assert.equal(effortApp.filteredThreads('', false)[0], other);
  const savedOther = (await effortFixture.repository.load()).threads.find(t => t.id === other.id);
  assert.equal(savedOther.title, 'Target title'); assert.equal(savedOther.pinned, true);
  console.log('PASS rename and pin target one thread without updating any of 1,000 historical messages');

  assert.equal(await effortApp.setToolApprovalMode('full'), true);
  const approvalWrite = effortCaptures.at(-1);
  assert.deepEqual(Array.from(approvalWrite.ids), [effortApp.active.id]);
  assert.deepEqual(Array.from(approvalWrite.checkpoints, item => [item.threadId, item.messageId]), [[effortApp.active.id, undefined]]);
  assert.equal(approvalWrite.retainedActiveRows, true, 'Approval changes reuse the active transcript in storage');
  assert.equal(effortApp.threads, effortViews);
  assert.equal(effortApp.active.messages, effortMessages);
  assert.equal(effortApp.active.toolApprovalMode, 'full');
  assert.equal((await effortFixture.repository.load()).threads[0].toolApprovalMode, 'full');
  assert.equal(effortSnapshots, 0); assert.equal(contextRefreshes, 0);
  effortFixture.repository.beforeSave = async () => { throw Error('Approval write failed'); };
  assert.equal(await effortApp.setToolApprovalMode('ask'), false);
  assert.equal(effortApp.active.toolApprovalMode, 'full');
  assert.match(effortApp.error, /Approval write failed/);
  console.log('PASS approval changes preserve transcript rows and retain the current mode if storage fails');

  const modelWrite = holdSave(), originalModel = effortApp.active.modelRef.modelId;
  effortFixture.repository.beforeSave = modelWrite.pause;
  const switching = effortApp.selectModel('test', 'another');
  await modelWrite.waitForEntry(switching);
  assert.equal(effortApp.active.modelRef.modelId, originalModel);
  effortFixture.session.setDraft('typed during model selection');
  modelWrite.resume();
  assert.equal(await switching, true);
  assert.equal(effortApp.active.modelRef.modelId, 'another');
  assert.equal(effortApp.active.reasoningEffort, 'default');
  assert.equal(effortApp.currentConfig.model, 'another');
  assert.equal(effortApp.config.model, originalModel);
  assert.equal(effortApp.active.messages, effortMessages);
  assert.equal(effortApp.threads, effortViews);
  assert.equal((await effortFixture.repository.load()).threads.find(t => t.id === effortApp.active.id).draft, 'typed during model selection');
  assert.equal(effortSnapshots, 0);
  assert.ok(effortCaptures.at(-2).retainedActiveRows);
  assert.deepEqual(Array.from(effortCaptures.at(-2).ids), [effortApp.active.id]);
  effortFixture.repository.beforeSave = async () => { throw Error('model disk failed'); };
  assert.equal(await effortApp.selectModel('test', originalModel), false);
  assert.equal(effortApp.active.modelRef.modelId, 'another');
  console.log('PASS model switches retain history, drafts and prior selection on write failure');

  const empty = await setup(); await empty.f.session.newThread();
  const emptyViews = empty.app.threads;
  const pendingEffort = holdSave();
  empty.f.repository.beforeSave = pendingEffort.pause;
  const effortWrite = empty.app.setReasoningEffort('low'); await pendingEffort.waitForEntry(effortWrite);
  assert.ok(emptyViews.every(thread => thread.reasoningEffort === 'default'));
  empty.f.session.setDraft('typed during effort save'); pendingEffort.resume();
  assert.equal(await effortWrite, true);
  assert.equal(empty.app.threads, emptyViews);
  assert.ok(emptyViews.every(thread => thread.reasoningEffort === 'low'));
  assert.equal(empty.app.config.reasoning, 'low');
  const savedEffort = await empty.f.repository.load();
  assert.equal(savedEffort.threads.find(thread => thread.id === empty.app.active.id).draft, 'typed during effort save');
  empty.f.repository.beforeSave = async () => { throw Error('effort write failed'); };
  assert.equal(await empty.app.setReasoningEffort('high'), false);
  assert.ok(emptyViews.every(thread => thread.reasoningEffort === 'low'));
  assert.equal(empty.app.config.reasoning, 'low');
  assert.match(empty.app.error, /effort write failed/);
  console.log('PASS empty chat effort changes publish together after saving, retain concurrent typing and report failed writes');

  const rapid = await setup(), first = holdSave(); let attempts = 0;
  rapid.f.repository.beforeSave = async () => { if (++attempts === 1) await first.pause(); };
  const firstRapidSave = rapid.value.saveToggle('readOnly', true);
  await first.waitForEntry(firstRapidSave);
  const rapidSaves = [firstRapidSave, rapid.value.saveToggle('autoMemory', true), rapid.value.saveToggle('readOnly', false),
    rapid.value.saveToggle('saveSummary', true), rapid.value.saveToggle('webEnabled', false), rapid.value.saveToggle('autoCompact', false)];
  assert.equal(rapid.value.assistantDraft.readOnly, false);
  assert.equal(rapid.value.assistantDraft.autoMemory, true); assert.equal(rapid.app.settings.webEnabled, false);
  first.resume(); await Promise.all(rapidSaves);
  const saved = await rapid.f.repository.load();
  assert.equal(attempts, 6); assert.equal(saved.productivity.options.readOnly, false);
  assert.equal(saved.productivity.options.autoMemory, true); assert.equal(saved.productivity.options.saveSummary, true);
  assert.equal(saved.extensions.webEnabled, false); assert.equal(saved.config.autoCompact, false);
  assert.equal(rapid.app.currentConfig.autoCompact, false); assert.equal(rapid.toasts.length, 0);
  console.log('PASS rapid mixed toggles retain the latest values and preserve other fields');

  const failed = await setup(), lateFailure = holdSave(); let writes = 0;
  failed.f.repository.beforeSave = async () => { if (++writes === 1) { await lateFailure.pause(); throw Error('disk unavailable'); } };
  const firstFailedSave = failed.value.saveToggle('readOnly', true);
  await lateFailure.waitForEntry(firstFailedSave);
  const afterFailure = [failed.value.saveToggle('readOnly', false), failed.value.saveToggle('autoMemory', true)];
  lateFailure.resume(); await Promise.all([firstFailedSave, ...afterFailure]);
  assert.equal(failed.value.assistantDraft.readOnly, false); assert.equal(failed.app.productivity.options.readOnly, false);
  assert.equal(failed.value.assistantDraft.autoMemory, true); assert.equal(failed.app.productivity.options.autoMemory, true);
  assert.equal(failed.toasts.length, 1); assert.match(failed.toasts[0], /disk unavailable/);
  assert.ok(failed.f.resources.errors.some(message => message.includes('disk unavailable')));
  failed.f.repository.beforeSave = async () => { throw Error('still unavailable'); };
  await Promise.all([failed.value.saveToggle('autoMemory', false), failed.value.saveToggle('webEnabled', false)]);
  assert.equal(failed.value.assistantDraft.autoMemory, true); assert.equal(failed.app.settings.webEnabled, true);
  failed.f.repository.beforeSave = async () => {};
  await failed.value.saveToggle('saveSummary', true);
  assert.equal(failed.app.productivity.options.saveSummary, true, 'A failed save must not poison later saves');
  console.log('PASS failed saves report errors, roll back only their field and leave the queue usable');

  const drafts = await setup(), pendingDisk = holdSave(); let diskWrites = 0;
  drafts.f.session.setDraft('before save');
  const changed = [], originalSave = drafts.f.repository.save.bind(drafts.f.repository);
  drafts.f.repository.save = (data, ids) => { changed.push(ids); return originalSave(data); };
  drafts.f.repository.beforeSave = async () => { if (++diskWrites === 1) await pendingDisk.pause(); };
  const saveWithDraft = drafts.value.saveToggle('readOnly', true);
  await pendingDisk.waitForEntry(saveWithDraft);
  drafts.f.session.setDraft('typed during save'); pendingDisk.resume(); await saveWithDraft;
  assert.equal(changed.length, 2);
  assert.ok(changed.every(ids => ids?.length === 1 && ids[0] === drafts.app.active.id),
    'Capture only the dirty draft during the original and follow-up writes');
  assert.equal((await drafts.f.repository.load()).threads[0].draft, 'typed during save');
  assert.equal(drafts.app.draft, 'typed during save'); assert.equal(drafts.app.productivity.options.readOnly, true);
  assert.equal(drafts.app.busy, false);
  await drafts.app.saveSettings();
  assert.equal((await drafts.f.repository.load()).productivity.options.readOnly, true, 'USER.md saves retain assistant options');
  console.log('PASS preference saves preserve typing during disk IO and USER.md saves retain toggle choices');

  // A detached title request finishes beside the chat UI; it must not copy/reproject all history.
  const titleData = seed();
  titleData.threads = data.threads.map(thread => JSON.parse(JSON.stringify(thread)));
  titleData.activeThreadId = data.activeThreadId;
  const titleFixture = new Fixture(titleData), titleApp = new ChatViewModel();
  await titleApp.initialize(titleFixture.session);
  const titleThread = titleApp.active, titleMessages = titleThread.messages;
  const titleViews = titleApp.threads, titleGate = holdSave(), titleCaptures = [];
  let titleSnapshots = 0, titleUpdates = 0;
  const titleSnapshot = titleFixture.session.snapshot.bind(titleFixture.session);
  titleFixture.session.snapshot = () => { titleSnapshots++; return titleSnapshot(); };
  MessageViewModel.prototype.update = function(data) { titleUpdates++; return update.call(this, data); };
  const titleSave = titleFixture.repository.save.bind(titleFixture.repository);
  titleFixture.repository.save = (data, ids) => { titleCaptures.push(ids); return titleSave(data); };
  titleFixture.repository.beforeSave = titleGate.pause;
  titleFixture.provider.respond = async () => ({ content: 'Generated title', toolCalls: [] });
  const titleWork = titleFixture.session.generateTitle(titleThread.id, titleMessages[0].id, 'input',
    titleThread.title, titleFixture.session.currentConfig);
  await titleGate.waitForEntry(titleWork); titleFixture.session.setDraft('typed during title save');
  titleGate.resume(); await titleWork;
  MessageViewModel.prototype.update = update;
  assert.equal(titleSnapshots, 0, 'Generating a title must not copy all transcripts');
  assert.equal(titleUpdates, 0, 'Generating a title must not reproject historical messages');
  assert.ok(titleCaptures.length >= 1);
  assert.ok(titleCaptures.every(ids => ids?.length > 0 && ids.every(id => id === titleThread.id)), 'Only capture the renamed thread');
  assert.equal(titleApp.active, titleThread); assert.equal(titleApp.threads, titleViews);
  assert.equal(titleApp.active.messages, titleMessages); assert.equal(titleThread.title, 'Generated title');
  assert.equal(titleApp.draft, 'typed during title save'); assert.equal(titleApp.busy, false);
  const titled = (await titleFixture.repository.load()).threads.find(thread => thread.id === titleThread.id);
  assert.equal(titled.title, 'Generated title'); assert.equal(titled.draft, 'typed during title save');
  console.log('PASS title saves capture only the changed thread, retain UI identity and preserve concurrent typing');

})().catch(error => { console.error(error); process.exitCode = 1; }).finally(() => clearTimeout(watchdog));
