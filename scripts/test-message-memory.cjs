// Run after a debug build. Test the actual callbacks without a keyboard, a provider, or persistent storage.
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm'), assert = require('node:assert/strict');
const { debugArtifact } = require('./debug-artifact.cjs');
const ts = require(path.join(process.env.DEVECO_STUDIO_HOME || path.join(process.env.ProgramFiles, 'Huawei/DevEco Studio'),
  'sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'));
const compilerOptions = { target: ts.ScriptTarget.ES2021, module: ts.ModuleKind.CommonJS };
const t = (text, args = []) => text.replace('{0}', args[0]);
const suggestions = {};
vm.runInNewContext(ts.transpileModule(fs.readFileSync('entry/src/main/ets/model/MemorySuggestions.ets', 'utf8'),
  { compilerOptions }).outputText, { exports: suggestions, require: () => ({ t }) });

function panel(file, name, keys, props) {
  const artifact = debugArtifact('views/' + file);
  const tree = ts.createSourceFile(artifact, fs.readFileSync(artifact, 'utf8'), ts.ScriptTarget.Latest, true);
  const cls = tree.statements.find(item => ts.isClassDeclaration(item) && item.name.text === name);
  const methods = keys.map(key => cls.members.find(item => item.name?.getText(tree) === key).getText(tree));
  const out = {};
  vm.runInNewContext(ts.transpileModule('class Probe {' + methods.join('\n') + '} exports.Probe = Probe;',
    { compilerOptions }).outputText, { exports: out, ...suggestions, t });
  return Object.assign(new out.Probe(), props);
}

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
    events.push([threadId, id, Array.from(suggestions.validateMemorySuggestions(items)), scope]); return 1;
  } };
const draft = panel('MemoryDraftPanel', 'MemoryDraftPanel',
  ['aboutToAppear', 'aboutToDisappear', 'source', 'chosen', 'ready', 'close', 'save'], {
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

  const saved = [{ id: 'a', updatedAt: 1 }, { id: 'b', updatedAt: 2 }];
  app.sourceMemories = (owner, id) => owner === 't' && id === 'm' ? saved.slice() : [];
  const review = panel('MemoryDraftPanel', 'MessageMemories', ['entries', 'focusId', 'locked', 'open'],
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
})().catch(error => { console.error(error); process.exitCode = 1; });
