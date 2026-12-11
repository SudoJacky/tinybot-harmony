// Execute real DevEco-emitted callbacks with keyed ArkUI reuse; native painting needs a device.
// Run devecocli build first, then node scripts/test-tool-details-renderer.cjs.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const { debugArtifact } = require('./debug-artifact.cjs');
const studio = process.env.DEVECO_STUDIO_HOME || path.join(process.env.ProgramFiles, 'Huawei/DevEco Studio');
const ts = require(path.join(studio, 'sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'));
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
vm.runInNewContext(ts.transpileModule(fs.readFileSync(path.join(root, 'entry/src/main/ets/viewmodel/DisclosureState.ets'), 'utf8'), {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021, experimentalDecorators: true }
}).outputText, {exports: disclosureExports, Observed: cls => cls});
const noUi = () => new Proxy({}, { get: () => () => {} });
const globals = { exports: {}, ViewPU, SynchedPropertyNesedObjectPU: Property, SynchedPropertySimpleOneWayPU: Property,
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
    if (id.includes('/views/FileDiffCard&')) return { FileDiffCard: Child };
    throw Error('Unexpected dependency ' + id);
  }
};
for (const name of ['Column', 'Row', 'If', 'ForEach', 'Button', 'Scroll', 'Image']) globals[name] = noUi();
globals.Text = new Proxy({}, { get: (_, name) => name === 'create' ? text => currentView.texts.set(currentView.currentElmt, text) : () => {} });
for (const name of ['HorizontalAlign', 'FontWeight', 'TextOverflow', 'CopyOptions', 'WordBreak', 'Color', 'ButtonType', 'Alignment', 'BarState', 'ImageFit']) globals[name] = {};
globals.Scroller = class { scrollTo() {} };
let failures = 0;
function test(name, run) { try { run(); console.log('PASS '+name); } catch (error) { failures++; console.error('FAIL '+name+'\n'+error.stack); } }
const modelCache = new Map();
function loadModel(name) {
  const file=path.resolve(root,'entry/src/main/ets',name+'.ets');
  if(modelCache.has(file))return modelCache.get(file);
  const exports={};modelCache.set(file,exports);
  vm.runInNewContext(ts.transpileModule(fs.readFileSync(file,'utf8'),{compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2021}}).outputText,
    {exports,require:id=>id.endsWith('/I18n')?{t:text=>text}:loadModel(path.relative(path.join(root,'entry/src/main/ets'),path.resolve(path.dirname(file),id))) });
  return exports;
}
function loadView(name) {
  const file = debugArtifact('views/' + name);
  const context={...globals,exports:{}};
  vm.runInNewContext(ts.transpileModule(fs.readFileSync(file,'utf8'),{compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2021}}).outputText,context);
  return context.exports[name];
}
test('expanded result sections and rows update without stale ForEach captures', () => {
  const ToolDetails=loadView('ToolDetails'),disclosure=new disclosureExports.DisclosureState();
  const args={disclosure,name:'execute_code',argumentsText:'{"code":"return 1"}',output:'{"result":{"value":1}}',status:'complete',identity:'call'};
  const view=new ToolDetails(null,args);view.aboutToAppear();view.initialRender();
  const section=[...view.childViews.values()][0];section.initialRender();
  assert.ok([...section.texts.values()].includes('1'));
  view.updateStateVars({...args,output:'{"result":{"value":2}}'});view.refresh();view.flush();section.flush();
  assert.equal([...view.childViews.values()][0],section);assert.ok([...section.texts.values()].includes('2'));
  assert.ok(![...section.texts.values()].includes('1'),'retained result fields must display the latest receipt');
  view.select('input');assert.equal(view.pages[0].body,'return 1');view.select('raw');assert.ok(view.pages.some(page=>page.body.includes('2')));
});
test('orchestration child snapshots refresh retained receipt rows', () => {
  const Receipts=loadView('OrchestrationReceipts');
  const initial = {
    call: { id: 'call', function: { name: 'read_file', arguments: '{}' } },
    status: 'running', output: 'first result'
  };
  const view=new Receipts(null,{children:[initial],disclosures:new disclosureExports.DisclosureStore()});view.initialRender();
  const child=[...view.childViews.values()][0];child.disclosure.open=true;
  view.updateStateVars({children:[{...initial,status:'complete',output:'final child result'}]});view.flush();
  assert.equal([...view.childViews.values()][0],child);assert.equal(child.execution.output,'final child result');assert.equal(child.execution.status,'complete');assert.equal(child.disclosure.open,true);
});
if(failures)process.exitCode=1;
