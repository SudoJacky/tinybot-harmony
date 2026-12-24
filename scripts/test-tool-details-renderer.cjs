// Execute real DevEco-emitted callbacks with keyed ArkUI reuse; native painting needs a device.
// Run devecocli build first, then node scripts/test-tool-details-renderer.cjs.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const { debugArtifact, loadBuilders } = require('./debug-artifact.cjs');
const { compileModule, makeBuilderParameterProxy } = require('./arkts-test.cjs');
const root = path.resolve(__dirname, '..');
let serial = 0, currentView;
class Property {
  constructor(value) { this.value = value; }
  get() { return this.value; }
  set(value) { this.value = value; }
  reset(value) { this.value = value; }
}
class ViewPU {
  constructor(parent, storage, id) { this.parent = parent; this.id = id; this.effects = new Map(); this.childViews = new Map(); this.lists = new Map(); this.branches = new Map(); this.texts = new Map(); }
  finalizeConstruction() {}
  createStorageProp(_key, value) { return new Property(value); }
  declareWatch() {}
  observeComponentCreation2(callback) { const id = ++serial; this.effects.set(id, callback); this.currentElmt = id; currentView = this; callback(id, true); }
  forEachUpdateFunction(id, items, create, key) {
    const previous = this.lists.get(id) || new Set(), next = new Set();
    items.forEach((item, index) => { const identity = key ? key(item, index) : index + ':' + JSON.stringify(item); next.add(identity); if (!previous.has(identity)) create(item, index); });
    this.lists.set(id, next);
  }
  ifElseBranchUpdateFunction(branch, create) { const id = this.currentElmt; if (this.branches.get(id) !== branch) { this.branches.set(id, branch); create(); } }
  updateStateVarsOfChildByElmtId(id, params) { this.childViews.get(id).updateStateVars(params); }
  static create(child) { child.parent.childViews.set(child.id, child); child.aboutToAppear?.(); }
  flush() { for (const [id, effect] of [...this.effects]) { this.currentElmt = id; currentView = this; effect(id, false); } }
}
class Child extends ViewPU {
  constructor(parent, params, storage, id) { super(parent, storage, id); Object.assign(this, params); }
  updateStateVars(params) { Object.assign(this, params); }
}
class ToolReceipt extends Child {}
const disclosureExports = {};
vm.runInNewContext(compileModule(fs.readFileSync(path.join(root, 'entry/src/main/ets/viewmodel/DisclosureState.ets'), 'utf8'), { decorators: true }), {exports: disclosureExports, Observed: cls => cls});
const noUi = () => new Proxy({}, { get: () => () => {} });
const globals = { exports: {}, ViewPU, makeBuilderParameterProxy, SynchedPropertyNesedObjectPU: Property, SynchedPropertySimpleOneWayPU: Property,
  SynchedPropertyObjectOneWayPU: Property,
  ObservedPropertySimplePU: Property, ObservedPropertyObjectPU: Property,
  require: id => {
    if (id.includes('/common/AppearanceStyle&')) return { AppearanceStyle: class {} };
    if (id.includes('I18n&')) return { t: text => text };
    if (id.includes('Theme&')) return { Radius: {} };
    if (id.includes('ToolReceipt&')) return { ToolReceipt };
    if (id.includes('DisclosureState&')) return disclosureExports;
    if (id.includes('/model/ToolPresentation&')) return loadModel('model/ToolPresentation');
    if (id.includes('/model/ToolDetailContent&')) return loadModel('model/ToolDetailContent');
    if (id.includes('/services/Attachments&')) return { Attachments: { path: () => { throw Error('Unexpected file access'); } } };
    if (id.includes('/views/DataViewCard&')) return { DataViewCard: Child };
    if (id.includes('/views/FileDiffCard&')) return { fileDiffCard };
    throw Error('Unexpected dependency ' + id);
  }
};
for (const name of ['Column', 'Row', 'If', 'ForEach', 'Button', 'Scroll', 'Image']) globals[name] = noUi();
globals.Text = new Proxy({}, { get: (_, name) => name === 'create' ? text => currentView.texts.set(currentView.currentElmt, text) : () => {} });
for (const name of ['HorizontalAlign', 'FontWeight', 'TextOverflow', 'CopyOptions', 'WordBreak', 'Color', 'ButtonType', 'Alignment', 'BarState', 'ImageFit']) globals[name] = {};
globals.Scroller = class { scrollTo() {} };
const { fileDiffCard } = loadBuilders('views/FileDiffCard', {
  ...globals, t: text => text, SymbolGlyph: noUi(), VerticalAlign: {}, TextAlign: {}
});
let failures = 0;
function test(name, run) { try { run(); console.log('PASS '+name); } catch (error) { failures++; console.error('FAIL '+name+'\n'+error.stack); } }
const modelCache = new Map();
function loadModel(name) {
  const file=path.resolve(root,'entry/src/main/ets',name+'.ets');
  if(modelCache.has(file))return modelCache.get(file);
  const exports={};modelCache.set(file,exports);
  vm.runInNewContext(compileModule(fs.readFileSync(file,'utf8')),
    {exports,require:id=>id.endsWith('/I18n')?{t:text=>text}:loadModel(path.relative(path.join(root,'entry/src/main/ets'),path.resolve(path.dirname(file),id))) });
  return exports;
}
function loadView(name) {
  const file = debugArtifact('views/' + name);
  const context={...globals,exports:{}};
  vm.runInNewContext(compileModule(fs.readFileSync(file,'utf8')),context);
  return context.exports[name];
}
test('expanded result sections and rows update without stale ForEach captures', () => {
  const ToolDetails=loadView('ToolDetails'),disclosure=new disclosureExports.DisclosureState();
  const args={disclosure,name:'execute_code',argumentsText:'{"code":"return 1"}',output:'{"result":{"value":1}}',status:'complete',identity:'call'};
  const view=new ToolDetails(null,args);view.aboutToAppear();view.initialRender();
  const valueId = [...view.texts].find(([, value]) => value === '1')[0];
  view.updateStateVars({ ...args, output: '{"result":{"value":2}}' });
  view.refresh();
  view.flush();
  assert.equal(view.texts.get(valueId), '2', 'Retained result fields must display the latest receipt');
  assert.ok(![...view.texts.values()].includes('1'));
  view.select('input');assert.equal(view.pages[0].body,'return 1');view.select('raw');assert.ok(view.pages.some(page=>page.body.includes('2')));
});
test('orchestration child snapshots refresh retained receipt rows', () => {
  const { orchestrationReceipts } = loadBuilders('views/OrchestrationReceipts', { ...globals, ToolReceipt, t: text => text });
  const initial = {
    call: { id: 'call', function: { name: 'read_file', arguments: '{}' } },
    status: 'running', output: 'first result'
  };
  const view = new ViewPU();
  const props = { appearance: {}, children: [initial], disclosures: new disclosureExports.DisclosureStore(), onInspect() {} };
  orchestrationReceipts.call(view, props);
  const child = [...view.childViews.values()][0];
  child.disclosure.open = true;
  props.children = [{ ...initial, status: 'complete', output: 'final child result' },
    { ...initial, call: { ...initial.call, id: 'second' } }];
  view.flush();
  assert.equal(view.childViews.size, 2);
  assert.equal([...view.childViews.values()][0], child);
  assert.equal(child.execution.output, 'final child result');
  assert.equal(child.execution.status, 'complete');
  assert.equal(child.disclosure.open, true);
  assert.equal([...view.childViews.values()][1].disclosure.open, false);
});
test('diffs show only the current page and read updated rows without slicing per cell', () => {
  const rows = Array.from({ length: 83 }, (_, index) => ({
    oldLine: 0, newLine: index + 1, kind: 'added', text: 'line-' + index, noNewline: false
  }));
  const diff = { path: 'test.txt', created: true, added: rows.length, removed: 0, rows };
  const visible = view => [...view.texts.values()].filter(text => String(text).startsWith('line-'));
  function show(page, compact = false) {
    const view = new ViewPU();
    fileDiffCard.call(view, { appearance: {}, page, compact, diff, onExpand() {} });
    return view;
  }
  assert.deepEqual(visible(show(0, true)), rows.slice(0, 10).map(row => row.text));
  const middle = show(1);
  assert.deepEqual(visible(middle), rows.slice(40, 80).map(row => row.text));
  assert.deepEqual(visible(show(2)), ['line-80', 'line-81', 'line-82']);
  diff.rows = rows.map((row, index) => index === 42 ? { ...row, text: 'line-updated' } : row);
  middle.flush();
  assert.equal(visible(middle)[2], 'line-updated');
});
if(failures)process.exitCode=1;
