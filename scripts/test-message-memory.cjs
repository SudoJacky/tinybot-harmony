const { showNotice } = require('./arkts-test.cjs').createEtsLoader()('common/Toast');
// Run after a debug build. Test the actual callbacks without a keyboard, a provider, or persistent storage.
const fs = require('node:fs'), vm = require('node:vm'), assert = require('node:assert/strict');
const { debugArtifact, loadBuilders } = require('./debug-artifact.cjs');
const { ts, compileModule } = require('./arkts-test.cjs');
const t = (text, args = []) => text.replace('{0}', args[0]);
const helpers = {};
for (const file of ['model/MemorySuggestions', 'common/EditorDiscard']) {
  vm.runInNewContext(compileModule(fs.readFileSync('entry/src/main/ets/' + file + '.ets', 'utf8')), { exports: helpers, require: () => ({ t }), $r: key => key });
}

const logs = [];
function panel(file, name, keys, props) {
  const artifact = debugArtifact('views/' + file);
  const tree = ts.createSourceFile(artifact, fs.readFileSync(artifact, 'utf8'), ts.ScriptTarget.Latest, true);
  const cls = tree.statements.find(item => ts.isClassDeclaration(item) && item.name.text === name);
  const methods = keys.map(key => cls.members.find(item => item.name?.getText(tree) === key).getText(tree));
  const out = {};
  vm.runInNewContext(compileModule('class Probe {' + methods.join('\n') + '} exports.Probe = Probe;'), { showNotice, exports: out, ...helpers, t, Space: { sm: 8 }, Diagnostics: { log: (...args) => logs.push(args) } });
  return Object.assign(new out.Probe(), props);
}

for (const reply of ['DO_NOT_ECHO_13 invalid', '{"content":"DO_NOT_ECHO_13"}', '["a", false]', '', 'null']) {
  assert.throws(() => helpers.parseMemorySuggestions(reply), error => /记忆格式有误/.test(error.message) &&
    !error.message.includes('DO_NOT_ECHO_13'));
}
assert.deepEqual(Array.from(helpers.parseMemorySuggestions('```json\n["Tea", " tea "]\n```')), ['Tea']);
assert.deepEqual(Array.from(helpers.parseMemorySuggestions('[]')), []);
assert.throws(() => helpers.parseMemorySuggestions(JSON.stringify(['x'.repeat(201)])), /1–200/);
console.log('PASS invalid model output is distinguished from empty candidates without quoting the response');

let selector, selection;
const noop = new Proxy({}, { get: () => () => {} });
const { memoryScopePicker } = loadBuilders('views/MemoryScopePicker', {
  t: text => text, If: noop, __Common__: noop, ViewPU: { create() {} },
  Segmented: class { constructor(_owner, props) { selector = props; } }
});
const scope = { desktop: true, threadLabel: '', projectLabel: '', scope: 'thread', disabled: false,
  onSelect: key => { selection = key; },
  observeComponentCreation2(render) { render(1, true); }, ifElseBranchUpdateFunction(_index, render) { render(); } };
memoryScopePicker.call(scope, scope);
assert.deepEqual(Array.from(selector.optionIds), ['memory-scope-global', 'memory-scope-thread']);
assert.equal(selector.selected, 1);
scope.threadLabel = '对话 · 春日旅行'; scope.projectLabel = '项目 · 京都';
memoryScopePicker.call(scope, scope);
assert.deepEqual(Array.from(selector.optionIds), ['memory-scope-global', 'memory-scope-project', 'memory-scope-thread']);
assert.deepEqual(Array.from(selector.options), ['所有对话', scope.projectLabel, scope.threadLabel]);
assert.equal(selector.selected, 2);
selector.onSelect(1);
assert.equal(selection, 'project');
scope.disabled = true;
selector.onSelect(0);
assert.equal(selection, 'project');
console.log('PASS desktop scope selection retains the source conversation and optional project');

const events = [];
const preview = panel('DocumentPreview', 'DocumentPreview', ['selectText', 'rememberSelection'], {
  content: 'Header\n  A short note  \n' + 'x'.repeat(201), messageText: true, canRemember: true,
  onRemember: text => events.push(text), onClose: () => events.push('close') });
preview.selectText(7, 23);
assert.equal(preview.location, '第 2 行');
preview.rememberSelection();
assert.deepEqual(events.splice(0), ['A short note', 'close']);
for (const [begin, end] of [[-1, -1], [5, 2], [7, 9], [24, 225]]) {
  preview.selectText(begin, end); preview.rememberSelection();
}
preview.selectText(24, 224); preview.rememberSelection();
assert.deepEqual(events.splice(0), ['x'.repeat(200), 'close']);
preview.canRemember = false; preview.rememberSelection();
preview.canRemember = true; preview.messageText = false; preview.rememberSelection();
assert.equal(events.length, 0);
console.log('PASS select a message excerpt, reject empty, disabled, attachment and oversized selections without truncating');

const active = { id: 't', records: [{ id: 'm', content: '  tea  ' }] };
const app = { active, sharedBusy: false, proposeMemory() { throw Error('unexpected model request'); },
  cancelMemoryDraft() { events.push('cancel'); },
  async saveMemoryDraft(threadId, id, items, scope) {
    events.push([threadId, id, Array.from(helpers.validateMemorySuggestions(items)), scope]); return 1;
  } };
const draft = panel('MemoryDraftPanel', 'MemoryDraftPanel',
  ['aboutToAppear', 'aboutToDisappear', 'source', 'chosen', 'ready', 'close', 'requestClose', 'focusDraft', 'revealDraft', 'save'], {
    app, threadId: 't', messageId: 'm', selection: '', manual: true, loading: true, saving: false,
    appearance: {}, scope: 'thread', onClose: () => events.push('close'),
    getUIContext: () => ({ getPromptAction: () => ({ showToast() {} }) }) });
draft.aboutToAppear();
assert.equal(draft.loading, false);
assert.deepEqual(Array.from(draft.items), ['tea']);
active.records[0].content = 'a'.repeat(201);
draft.aboutToAppear();
assert.equal(draft.ready(), false);
assert.equal(draft.items[0], '');
draft.selection = '  exact selection  ';
draft.aboutToAppear();
assert.equal(draft.ready(), true);
assert.equal(events.length, 0);
app.sharedBusy = true;
assert.equal(draft.ready(), false);
app.sharedBusy = false;
(async () => {
  await draft.save();
  draft.aboutToDisappear();
  assert.deepEqual(events.splice(0), [['t', 'm', ['exact selection'], 'thread'], 'close']);
  console.log('PASS manual drafts preserve selections, never truncate long messages, and use no model before or after confirmation');

  let attempts = 0;
  const proposals = panel('MemoryDraftPanel', 'MemoryDraftPanel', ['prepare', 'retry', 'addDraft', 'chosen', 'ready'], {
    app: { sharedBusy: false, async proposeMemory() {
      attempts++;
      return helpers.parseMemorySuggestions(attempts === 1 ? 'invalid reply' : '["one"]');
    } },
    loading: true, saving: false, disposed: false, items: [], selected: [], error: ''
  });
  await proposals.prepare();
  assert.match(proposals.error, /记忆格式有误/); assert.equal(attempts, 1);
  proposals.app.sharedBusy = true; proposals.retry(); assert.equal(attempts, 1);
  proposals.app.sharedBusy = false;
  proposals.retry(); proposals.retry(); proposals.addDraft();
  assert.equal(attempts, 2); assert.equal(proposals.loading, true); assert.equal(proposals.items.length, 0);
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(proposals.ready(), true); assert.equal(proposals.error, '');
  assert.deepEqual(Array.from(proposals.chosen()), ['one']);
  proposals.error = 'save failed'; proposals.retry();
  assert.equal(attempts, 2, 'Save errors preserve the edited proposals without requesting replacements');
  Object.assign(proposals, { items: [], selected: [], error: 'proposal failed' });
  proposals.addDraft(); proposals.retry();
  assert.equal(attempts, 2); assert.equal(proposals.error, '');
  assert.deepEqual(Array.from(proposals.chosen()), ['']); assert.equal(proposals.ready(), false);
  assert.deepEqual(events, []);
  console.log('PASS extraction retries require a click, stay single-flight and never replace a manual draft');

  const requested = [];
  Object.assign(draft, { desktop: false, disposed: false, manual: false, initialItems: ['Tea'], items: ['Tea'],
    getUIContext: () => ({ getFocusController: () => ({ requestFocus: id => requested.push(id) }) }) });
  draft.focusDraft(0, true); assert.deepEqual(requested, [], 'Reviewing a suggestion keeps the touch keyboard closed');
  draft.items.push(''); draft.focusDraft(1, true); draft.focusDraft(0, true);
  assert.deepEqual(requested, ['memory-draft-1'], 'An explicit add focuses only the new draft');
  draft.disposed = true; draft.focusDraft(1, true); assert.equal(requested.length, 1);
  draft.manual = true;
  console.log('PASS touch draft focus follows an explicit add without opening the keyboard for suggestions');

  const offsets = [];
  const area = (y, height) => ({ windowOffset: { y }, size: { height } });
  const rectangles = { 'memory-draft-list': area(400, 660), 'memory-draft-3': area(944, 216) };
  Object.assign(draft, { activeDraft: 3, draftFocused: true, disposed: false, drafts: { scrollBy(x, y) { offsets.push([x, y]); } },
    getUIContext: () => ({ px2vp: px => px / 3, getComponentUtils: () => ({ getRectangleById: id => rectangles[id] }) }) });
  draft.revealDraft();
  assert.ok(Math.abs(offsets[0][1] - (100 / 3 + 8)) < 0.01, 'Expose the field above the footer in logical units');
  rectangles['memory-draft-3'] = area(450, 220); draft.revealDraft();
  rectangles['memory-draft-3'] = area(300, 770); draft.revealDraft();
  rectangles['memory-draft-3'] = area(250, 220); draft.draftFocused = false; draft.revealDraft();
  assert.equal(offsets.length, 1, 'Visible, oversized and unfocused fields must not take over scrolling');
  draft.draftFocused = true; draft.revealDraft(); assert.deepEqual(offsets[1], [0, -58]);
  assert.equal(logs.length, 0);
  draft.getUIContext = () => ({ getComponentUtils() { return { getRectangleById() { throw Error('unmounted'); } }; } });
  draft.revealDraft();
  assert.equal(offsets.length, 2);
  assert.deepEqual(logs.pop().slice(0, 4), ['warn', 'focus', 'memory_draft_reveal_failed', undefined]);
  console.log('PASS draft reveal makes the minimum adjustment for clipped fields without chasing manual scroll');

  const saved = [{ id: 'a', updatedAt: 1 }, { id: 'b', updatedAt: 2 }];
  app.sourceMemories = (owner, id) => owner === 't' && id === 'm' ? saved.slice() : [];
  const review = panel('MemoryDraftPanel', 'MessageMemories', ['entries', 'focusId', 'locked', 'open', 'detailTitle', 'closeDetail'],
    { app, threadId: 't', messageId: 'm', showDetail: false });
  assert.deepEqual(Array.from(review.entries(), item => item.id), ['b', 'a']);
  assert.equal(saved[0].id, 'a');
  app.searchMessageId = 'm'; app.searchMemoryId = 'a';
  assert.deepEqual(Array.from(review.entries(), item => item.id), ['a', 'b'], 'Show the exact selection before newer notes');
  app.searchMemoryId = 'deleted';
  assert.deepEqual(Array.from(review.entries(), item => item.id), ['b', 'a']);
  app.searchMemoryId = 'a'; app.searchMessageId = 'other';
  assert.deepEqual(Array.from(review.entries(), item => item.id), ['b', 'a']);
  assert.equal(review.focusId(), '');
  console.log('PASS review gives only the selected memory priority, without changing stored order after deletion or navigation');
  app.sharedBusy = true; review.open('b'); assert.equal(review.showDetail, false);
  app.sharedBusy = false; app.saveError = 'error'; review.open(); assert.equal(review.showDetail, false);
  app.saveError = ''; review.open('a'); review.open('b');
  assert.equal(review.editing, 'a');
  review.showDetail = false; review.open('', true); assert.equal(review.manual, true);
  review.showDetail = false; active.id = 'other'; review.open('b'); assert.equal(review.showDetail, false);
  assert.equal(events.length, 0);
  console.log('PASS memory review reads current entries with no side effects and blocks nested or cross-thread edits');

  active.id = 't';
  let title, dismiss, alert, swaps = 0;
  Object.assign(review, { desktop: true, swap: () => swaps++,
    onDetail(next, close) { title = next; dismiss = close; } });
  review.open('b'); assert.equal(title, '编辑记忆');
  let guarded = 0;
  review.closeEditor = () => guarded++;
  dismiss(); assert.equal(guarded, 1); assert.equal(review.showDetail, true);
  review.closeDetail(); assert.equal(dismiss, undefined); assert.equal(title, '');
  review.open('', true); assert.equal(title, '手动记下');
  const focuses = [];
  Object.assign(draft, { desktop: true, disposed: false, initialItems: [], selection: 'starting text',
    onReady: close => { review.closeEditor = close; }, onClose: () => review.closeDetail(),
    getUIContext: () => ({ showAlertDialog: options => { alert = options; },
      getFocusController: () => ({ requestFocus: id => focuses.push(id) }) }) });
  draft.aboutToAppear();
  draft.items.push('work in progress', 'another note'); draft.activeDraft = 1;
  draft.saving = true; dismiss(); assert.equal(alert, undefined); assert.equal(review.showDetail, true);
  draft.saving = false; dismiss();
  alert.primaryButton.action(); assert.equal(draft.items[1], 'work in progress'); assert.equal(review.showDetail, true);
  assert.deepEqual(focuses, []); alert.onDidDisappear();
  assert.deepEqual(focuses, ['memory-draft-1'], 'Refocus the edited draft only after the prompt disappears');
  alert = undefined; dismiss(); alert.secondaryButton.action(); alert.onDidDisappear();
  assert.equal(focuses.length, 1, 'Discard must not return focus to a closing editor');
  assert.equal(review.showDetail, false); assert.equal(dismiss, undefined); assert.equal(swaps, 4);
  review.open('', true); draft.disposed = false; draft.aboutToAppear(); alert = undefined;
  dismiss(); assert.equal(alert, undefined); assert.equal(review.showDetail, false, 'Clean forms return immediately');
  assert.equal(events.length, 0);
  console.log('PASS desktop message memory returns to the list, guards active saves and preserves drafts until discard');
})().catch(error => { console.error(error); process.exitCode = 1; });
