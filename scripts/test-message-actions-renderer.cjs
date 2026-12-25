const { showNotice } = require('./arkts-test.cjs').createEtsLoader()('common/Toast');
// Run devecocli build first. Exercise the emitted builder and its actual call sites
// with retained buttons and property-read tracking; this does not simulate native painting.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const { ts, compileModule } = require('./arkts-test.cjs');
const root = path.resolve(__dirname, '..');
const source = path.join(root, 'entry/src/main/ets/views/MessageBubble.ets');
const emitted = path.join(root, 'entry/build/default/cache/default/default@CompileArkTS/esmodule/debug/entry/src/main/ets/views/MessageBubble.ts');
if (!fs.existsSync(emitted) || fs.statSync(source).mtimeMs > fs.statSync(emitted).mtimeMs) {
  throw Error('Build MessageBubble before this renderer test.');
}
const tree = ts.createSourceFile(emitted, fs.readFileSync(emitted, 'utf8'), ts.ScriptTarget.Latest, true);
const component = tree.statements.find(node => ts.isClassDeclaration(node) && node.name.text === 'MessageBubble');
const methods = ['feedbackButton', 'feedbackMenu', 'rateAnswer', 'actionButton', 'savedMemory', 'aiMark', 'versionArrow', 'messageActions', 'selectText', 'finishSelection', 'copy', 'aboutToDisappear'].map(name =>
  component.members.find(node => node.name?.getText(tree) === name).getText(tree));

let current;
const effects = new Map(), buttons = new Map(), glyphs = new Map(), subscribers = new Set(), readingSubscribers = new Set();
class ViewPU {
  static create() {}
  constructor() { this.branches = new Map(); }
  observeComponentCreation2(callback) {
    const id = effects.size;
    effects.set(id, callback);
    current = id; callback(id, true); current = undefined;
  }
  ifElseBranchUpdateFunction(branch, create) {
    const id = current;
    if (this.branches.get(id) !== branch) { this.branches.set(id, branch); create(); }
  }
  updateStateVarsOfChildByElmtId() {}
}
const noUi = new Proxy({}, { get: () => () => {} });
const Button = new Proxy({}, { get: (_, method) => value => {
  if (current === undefined) return;
  const button = buttons.get(current) || {};
  button[method] = value; buttons.set(current, button);
} });
const SymbolGlyph = new Proxy({}, { get: (_, method) => method === 'create' ? value => glyphs.set(current, value) : () => {} });
const texts = new Map();
const Text = new Proxy({}, { get: (_, method) => value => {
  if (current === undefined) return;
  if (method === 'create') { texts.set(current, { text: value, id: '', color: undefined, weight: undefined, size: 0, spacing: 0 }); return; }
  const node = texts.get(current);
  if (!node) return;
  if (method === 'id') node.id = value;
  else if (method === 'fontColor') node.color = value;
  else if (method === 'fontWeight') node.weight = value;
  else if (method === 'fontSize') node.size = value;
  else if (method === 'letterSpacing') node.spacing = value;
} });
const globals = { showNotice, exports: {}, makeBuilderParameterProxy: require('./arkts-test.cjs').makeBuilderParameterProxy,
  ViewPU, Button, Flex: noUi, Row: noUi, FlexWrap: {}, FlexAlign: {}, VerticalAlign: { Center: 'Center' }, FontWeight: { Bold: 'Bold' },
  SymbolGlyph, AnimatedIcon: class {}, chevronGlyph() {}, Font: {}, Text, Image: noUi, If: noUi, ButtonType: {}, Color: {}, Motion: {}, ImageFit: {},
  Context: { animation() {} }, HitTestMode: { None: 'none', Default: 'default' }, HoverEffect: { Highlight: 'highlight' },
  t: text => text, gradientColor: () => '', TransitionEffect: { IDENTITY: 0 } };
const probe = `class Probe extends ViewPU { experience = {feedback: () => undefined, action() {}}; ${methods.join('\n')} } exports.Probe = Probe;`;
vm.runInNewContext(compileModule(probe), globals, { filename: emitted });
function rerun(ids) {
  for (const id of ids) {
    current = id; effects.get(id)(id, false); current = undefined;
  }
}
for (const [role, content, expected] of [
  ['assistant', '回答 **文本**', ['copy', 'select-text', 'read-answer', 'regenerate', 'fork', 'remember']],
  ['user', '用户文本', ['copy', 'select-text', 'edit']],
  ['assistant', '', ['regenerate', 'fork']],
  ['user', '', ['edit']]
]) {
  effects.clear(); buttons.clear(); glyphs.clear(); texts.clear(); subscribers.clear(); readingSubscribers.clear();
  const view = new globals.exports.Probe(), invoked = [];
  view.appearance = { fontFamily: '' };
  view.message = { id: 'message', role, content };
  view.canEdit = true;
  view.onEdit = id => invoked.push('edit:' + id);
  view.onFork = id => invoked.push('fork:' + id);
  view.onRegenerate = id => invoked.push('regenerate:' + id);
  view.onRemember = id => invoked.push('remember:' + id);
  view.onRead = id => invoked.push('read:' + id);
  view.copy = inline => { assert.equal(inline, true); invoked.push('copy'); };
  const copySubscribers = new Set();
  let copied = '';
  Object.defineProperty(view, 'copiedId', { get() {
    if (current !== undefined) copySubscribers.add(current);
    return copied;
  } });
  let allowed = false, readingId = '';
  Object.defineProperty(view, 'actionsEnabled', { get() {
    if (current !== undefined) subscribers.add(current);
    return allowed;
  } });
  Object.defineProperty(view, 'readingMessageId', { get() {
    if (current !== undefined) readingSubscribers.add(current);
    return readingId;
  } });
  view.messageActions();
  const allControls = [...buttons.values()].filter(button => button.id);
  const controls = new Map(allControls.map(button => [button.id, button]));
  assert.equal(controls.size, allControls.length, 'No duplicate controls');
  assert.deepEqual([...controls.keys()], expected.map(action => action + '-message'));
  const marks = [...texts.values()].filter(node => node.text === 'AI');
  assert.equal(marks.length, role === 'assistant' ? 1 : 0, 'Only model answers carry the AI mark');
  for (const mark of marks) {
    assert.equal(mark.id, 'ai-mark-message');
    assert.equal(mark.weight, 'Bold');
    assert.equal(mark.size, 11);
    assert.equal(mark.spacing, 0.8);
    assert.equal(mark.color.type, 10001, 'The mark keeps its themed color resource');
  }
  const ids = [...effects.keys()];
  for (const next of [false, true, false, true]) {
    allowed = next; rerun(subscribers);
    for (const action of expected) {
      const button = controls.get(action + '-message');
      assert.equal(button.enabled, ['edit', 'regenerate', 'fork', 'remember'].includes(action) ? next : true);
      assert.equal(button.width, 36); assert.equal(button.height, 44);
      assert.ok(button.accessibilityText);
    }
    assert.deepEqual([...effects.keys()], ids, 'State transitions must not remount controls');
  }
  if (controls.has('copy-message')) {
    const before = [...glyphs.values()].map(icon => icon.id);
    copied = 'message'; rerun(copySubscribers);
    assert.equal(controls.get('copy-message').accessibilityText, '已复制');
    assert.notDeepEqual([...glyphs.values()].map(icon => icon.id), before);
    copied = ''; rerun(copySubscribers);
    assert.equal(controls.get('copy-message').accessibilityText, '复制');
    assert.deepEqual([...glyphs.values()].map(icon => icon.id), before);
    assert.deepEqual([...effects.keys()], ids);
  }
  if (controls.has('read-answer-message')) {
    const before = [...glyphs.values()].map(icon => icon.id);
    readingId = 'another-message'; rerun(readingSubscribers);
    assert.equal(controls.get('read-answer-message').accessibilityText, '朗读回答');
    readingId = 'message'; rerun(readingSubscribers);
    assert.equal(controls.get('read-answer-message').accessibilityText, '停止朗读');
    assert.notDeepEqual([...glyphs.values()].map(icon => icon.id), before, 'Reading must switch the retained icon');
    readingId = ''; rerun(readingSubscribers);
    assert.equal(controls.get('read-answer-message').accessibilityText, '朗读回答');
    assert.deepEqual([...glyphs.values()].map(icon => icon.id), before);
    assert.deepEqual([...effects.keys()], ids);
  }
  view.message.content = '最新消息文本';
  for (const button of controls.values()) button.onClick();
  assert.deepEqual(invoked, expected.filter(action => action !== 'select-text').map(action =>
    action === 'copy' ? 'copy' : (action === 'read-answer' ? 'read' : action) + ':message'));
  if (controls.has('select-text-message')) {
    assert.equal(view.documentOpen, true); assert.equal(view.selectingText, true);
    assert.equal(view.documentText, '最新消息文本', 'Selection opens the current full text');
  }
}
for (const role of ['user', 'assistant']) {
  for (const [index, allowed] of [[0, true], [1, true], [2, true], [1, false]]) {
    effects.clear(); buttons.clear(); texts.clear();
    const view = new globals.exports.Probe(), selections = [];
    Object.assign(view, { message: { id: 'm', role, content: '', versionIndex: index, versionCount: 3 },
      appearance: {}, actionsEnabled: allowed, canEdit: true, onVersion: (id, to) => selections.push([id, to]) });
    view.messageActions();
    assert.ok([...texts.values()].some(node => node.text === (index + 1) + ' / 3'));
    for (const [prefix, delta] of [['previous', -1], ['next', 1]]) {
      const button = [...buttons.values()].find(item => item.id === prefix + '-version-m');
      assert.equal(button.enabled, allowed && index + delta >= 0 && index + delta < 3);
      if (button.enabled) { button.onClick(); assert.deepEqual(selections.pop(), ['m', index + delta]); }
    }
  }
}
console.log('PASS compact message actions: unique assistant/user controls, empty content, live permissions, reading/stop icon, selection, callbacks and the answer-only AI mark');

// Desktop keeps the core actions in place even when the pointer is on a different turn.
for (const role of ['assistant', 'user']) {
  effects.clear(); buttons.clear(); glyphs.clear(); texts.clear();
  const view = Object.assign(new globals.exports.Probe(), { desktop: true, actionsEnabled: true, canEdit: true, actions() {},
    savedMemoryCount: 0, appearance: { effectStrength: 0 }, message: { id: 'm', content: 'Body', role } });
  view.messageActions();
  const controls = [...buttons.values()].filter(item => item.id);
  const expected = role === 'user' ? ['copy', 'edit', 'message-actions'] :
    ['copy', 'regenerate', 'message-actions', 'read-answer', 'fork', 'remember'];
  assert.deepEqual(controls.map(item => item.id), expected.map(name => name + '-m'));
  assert.ok(controls.slice(0, 3).every(item => item.opacity !== 0 && item.hitTestBehavior !== 'none'));
  assert.ok(controls.slice(3).every(item => item.opacity === 0 && item.hitTestBehavior === 'none'));
  view.actionsHovered = true;
  rerun(buttons.keys());
  assert.ok(controls.every(item => item.opacity !== 0 && item.hitTestBehavior !== 'none'));
  view.actionsHovered = false;
  view.focusedAction = 'fork-m';
  rerun(buttons.keys());
  assert.ok(controls.every(item => item.opacity !== 0), 'Keyboard focus reveals the whole toolbar');
}
console.log('PASS desktop primary actions stay anchored and secondary actions reveal on pointer or keyboard focus');

for (const role of ['assistant', 'user']) {
  effects.clear(); buttons.clear(); glyphs.clear(); texts.clear();
  const invoked = [];
  const view = Object.assign(new globals.exports.Probe(), { appearance: { effectStrength: 0 },
    message: { role, id: 'm', content: 'Selected text' }, actionsEnabled: false, savedMemoryCount: 2,
    onRemember: (...args) => invoked.push(args) });
  view.messageActions();
  const saved = [...buttons.values()].find(item => item.id === 'saved-memory-m');
  assert.ok(saved.accessibilityText);
  assert.ok(![...buttons.values()].some(item => item.id === 'remember-m'), 'One memory control per row');
  saved.onClick();
  assert.deepEqual(invoked.pop(), ['m', 'review'], 'Inspection stays local while a model is busy');
  view.selectText(); view.finishSelection();
  assert.equal(invoked.length, 0);
  view.pendingSelection = 'Selected';
  view.finishSelection(); view.finishSelection();
  assert.deepEqual(invoked, [['m', 'manual', 'Selected']]);
}
console.log('PASS saved memories open read-only first from both roles, selected text is forwarded exactly once');

async function copyFeedback() {
  const timers = new Map(), toasts = [];
  let serial = 0;
  globals.setTimeout = fn => { timers.set(++serial, fn); return serial; };
  globals.clearTimeout = id => timers.delete(id);
  globals.pasteboard = { createData: (_, text) => text, getSystemPasteboard: () => globals.pasteboard,
    async setData(text) { assert.equal(text, 'content'); } };
  const view = Object.assign(new globals.exports.Probe(), { message: { id: 'm', content: 'content' },
    appearance: {}, copiedId: '', copySequence: 0, copyTimer: -1,
    getUIContext: () => ({ getPromptAction: () => ({ showToast: item => toasts.push(item.message) }) }) });
  await view.copy(true); await view.copy(true);
  assert.equal(view.copiedId, 'm'); assert.equal(timers.size, 1); assert.deepEqual(toasts, []);
  timers.get(view.copyTimer)();
  assert.equal(view.copiedId, '');
  await view.copy();
  assert.deepEqual(toasts, ['已复制']);
  const pending = view.copy(true);
  view.aboutToDisappear(); await pending;
  assert.equal(timers.size, 0); assert.equal(view.copiedId, '');
  globals.pasteboard.setData = async () => { throw Error('denied'); };
  await view.copy(true);
  assert.match(toasts.at(-1), /复制失败/); assert.equal(view.copiedId, '');
  console.log('PASS inline copy acknowledges once, resets, ignores late writes and reports pasteboard errors');
}
copyFeedback().catch(error => { console.error(error); process.exitCode = 1; });

globals.Menu = noUi;
globals.MenuItem = Button;
let menuLabel;
globals.materialMenuContent = item => { menuLabel = item.label; };
function renderedLabel(item) {
  menuLabel = undefined;
  item.create();
  return menuLabel;
}
for (const desktop of [false, true]) {
  effects.clear(); buttons.clear(); glyphs.clear();
  let rating = '';
  const view = Object.assign(new globals.exports.Probe(), {
    desktop, actions() {}, appearance: {}, message: { role: 'assistant', id: 'reply', content: 'Answer' },
    experience: {
      feedback: id => id === 'reply' ? rating : undefined,
      rate(id, next) { assert.equal(id, 'reply'); rating = rating === next ? '' : next; }
    }
  });
  view.messageActions();
  const button = id => [...buttons.values()].find(b => b.id === id);
  const trigger = button('feedback-reply');
  assert.equal(trigger.accessibilityText, '评价回答');
  trigger.bindMenu.builder();
  for (const [vote, label] of [['good','回答不错'], ['bad','回答不佳'], ['bad','评价回答']]) {
    button('feedback-' + vote + '-reply').onClick();
    rerun([...effects.keys()]);
    assert.equal(trigger.accessibilityText, label);
    assert.equal(renderedLabel(button('feedback-good-reply')), rating === 'good' ? '取消好评' : '回答不错');
    assert.equal(renderedLabel(button('feedback-bad-reply')), rating === 'bad' ? '取消差评' : '回答不佳');
  }
}
console.log('PASS phone and desktop reply feedback menu, rating changes and undo.');
