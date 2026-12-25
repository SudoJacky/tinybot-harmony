// Exercises the actual DevEco-emitted component callbacks with keyed ForEach reuse.
// Run devecocli build first. This checks data delivery/lifecycle, not native painting.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const { compileModule } = require('./arkts-test.cjs');
const root = path.resolve(__dirname, '../entry/src/main/ets');
const emitted = path.resolve(__dirname, '../entry/build/default/cache/default/default@CompileArkTS/esmodule/debug/entry/src/main/ets/views/InteractiveAnswer.ts');
if (!fs.existsSync(emitted)) throw Error('Run devecocli build before this renderer regression.');
const source = path.join(root, 'views/InteractiveAnswer.ets');
if (fs.statSync(source).mtimeMs > fs.statSync(emitted).mtimeMs) throw Error('Stale emitted component: rebuild first.');
let serial = 0;
let activeView;
const errors = [];
const clipboard = { values: [], failure: false };
const SliderChangeMode = { Begin: 0, Moving: 1, End: 2, Click: 3 };
class Property {
  constructor(value, owner, name) { this.value = value; this.owner = owner; this.name = name; }
  get() { return this.value; }
  set(value) { const changed = value !== this.value; this.value = value; if (changed) this.owner.watches.get(this.name)?.call(this.owner); }
  reset(value) { this.set(value); }
}
class ViewPU {
  constructor(parent, storage, id) { this.parent = parent; this.id = id; this.watches = new Map(); this.effects = new Map(); this.childViews = new Map(); this.lists = new Map(); this.branches = new Map(); this.uiNodes = new Map(); }
  finalizeConstruction() {}
  createStorageProp(key, value, name) { return new Property(value, this, name); }
  createStorageLink(key, value, name) { return new Property(value, this, name); }
  declareWatch(name, callback) { this.watches.set(name, callback); }
  observeComponentCreation2(callback) { const id = ++serial; this.effects.set(id, callback); this.current = id; const previous=activeView; activeView=this; callback(id, true); activeView=previous; }
  forEachUpdateFunction(id, items, create, key) {
    const previous = this.lists.get(id) || new Set(); const next = new Set();
    items.forEach((item, index) => { const identity = key ? key(item, index) : JSON.stringify(item); next.add(identity); if (!previous.has(identity)) create(item, index); });
    this.lists.set(id, next);
  }
  ifElseBranchUpdateFunction(branch, create) { const id = this.current; if (this.branches.get(id) !== branch) { this.branches.set(id, branch); create(); } }
  updateStateVarsOfChildByElmtId(id, params) { this.childViews.get(id).updateStateVars(params); }
  static create(child) { child.parent.childViews.set(child.id, child); child.aboutToAppear?.(); }
  flush() { for (const [id, effect] of [...this.effects]) { this.current = id; const previous=activeView; activeView=this; effect(id, false); activeView=previous; } }
}
class MarkdownView extends ViewPU {
  constructor(parent, params, storage, id) { super(parent, storage, id); Object.assign(this, params); }
  updateStateVars(params) { Object.assign(this, params); }
}
const noUi = new Proxy({}, { get: () => () => {} });
function nativeControl(type) { return new Proxy({}, { get: (_, method) => (...args) => {
  if(method==='pop')return;
  const nodes=activeView.uiNodes,id=activeView.current,node=nodes.get(id)||{type};nodes.set(id,node);node[method]=args[0];
} }); }
const cache = new Map();
function model(file) {
  file = path.resolve(file + '.ets'); if (cache.has(file)) return cache.get(file);
  const exports = {}; cache.set(file, exports);
  const js = compileModule(fs.readFileSync(file, 'utf8'));
  vm.runInNewContext(js, { exports, Observed: cls => cls, require: id => model(path.resolve(path.dirname(file), id)) }); return exports;
}
const globals = { exports: {}, ViewPU, SynchedPropertySimpleOneWayPU: Property, SynchedPropertyObjectOneWayPU: Property,
  ObservedPropertySimplePU: Property, ObservedPropertyObjectPU: Property, ObservedObject: { GetRawObject: value => value },
  Column: noUi, Row: noUi, Text: nativeControl('Text'), Button: nativeControl('Button'), Checkbox: nativeControl('Checkbox'),
  Flex: nativeControl('Flex'), Scroll: noUi, Progress: noUi, __Common__: noUi, If: noUi, ForEach: noUi, LoadingProgress: noUi,
  HorizontalAlign: {}, FontWeight: {}, Color: {}, FlexWrap: {}, TextAlign: {}, TextDecorationType: {}, ScrollDirection: {}, BarState: {},
  $r: () => '', setTimeout, clearTimeout, SliderChangeMode,
  require: id => {
    if (id.includes('InteractiveUi&')) return model(path.join(root, 'model/InteractiveUi'));
    if (id.includes('Diagnostics&')) return { Diagnostics: { log: (...args) => errors.push(args), acceptsLog: () => false, recording: false, begin: () => 0 } };
    if (id.includes('common/Toast&')) return require('./arkts-test.cjs').createEtsLoader()('common/Toast');
    if (id.includes('I18n&')) return { t: text => text };
    if (id.includes('Theme&')) return { Space: {}, Radius: {}, Btn: {}, Motion: {} };
    if (id.includes('AppearanceStyle&')) return { AppearanceStyle: class { constructor() { this.fontFamily = ''; } } };
    if (id.includes('MaterialAttributes&')) return { systemMaterialAttribute: () => ({}), menuMaterialAttribute: () => ({}) };
    if (id.includes('AppMaterials&')) return { AppMaterials: { control: {}, surface: {} } };
    if (id.includes('MarkdownView&')) return { MarkdownView };
    if (id.includes('DataViewCard&')) return {};
    if (id.includes('UiSceneView&')) return {};
    if (id.includes('WebUiView&')) return {};
    if (id.includes('Cancellation&')) return model(path.join(root, 'services/Cancellation'));
    if (id.includes('Widgets&')) return { Segmented: MarkdownView };
    if (id.includes('NumericSlider&')) return { NumericSlider: MarkdownView };
    if (id === '@ohos:arkui.node') return { LengthMetrics: {vp:value=>value} };
    if (id === '@ohos:pasteboard') return {default:{MIMETYPE_TEXT_PLAIN:'text/plain',createData:(_type,value)=>value,getSystemPasteboard:()=>({setData:async value=>{if(clipboard.failure)throw Error('Clipboard denied');clipboard.values.push(value);}})}};
    if (id === '@ohos:hilog') return { default: { error: (...args) => errors.push(args) } };
    throw Error('Unhandled dependency ' + id);
  }
};
vm.runInNewContext(compileModule(fs.readFileSync(emitted, 'utf8') + '\nexport { UiSurface, UiNodeView };'), globals, { filename: emitted });
const { InteractiveAnswer, UiSurface, UiNodeView } = globals.exports;
const { uiParts } = model(path.join(root, 'model/InteractiveUi'));
const records = [
  { op: 'begin', version: 1, title: 'Counter', state: { count: 1 } },
  { op: 'node', node: { id: 'result', kind: 'text', text: 'First label' } },
  { op: 'node', node: { id: 'result', kind: 'text', text: 'Updated label {{count}}' } },
  { op: 'end' }
];
const wire = records.map(r => JSON.stringify(r)).join('\n') + '\n';
const answer = 'Before the interface.\n```tinybot-ui\n' + wire + '```\nAfter the interface, the complete explanation.';
function mounted(content, streaming) { const view = new InteractiveAnswer(null, { content, streaming, available: true, allowSurface: true }); view.aboutToAppear(); view.initialRender(); return view; }
function update(view, content, streaming) { view.updateStateVars({ content, streaming, available: true, allowSurface: true }); view.flush(); }
let failed = 0;
function test(name, fn) { try { fn(); console.log('PASS ' + name); } catch (error) { failed++; console.error('FAIL ' + name + '\n' + error.stack); } }
test('plain streaming response reaches full final text without remount', () => {
  const view = mounted('B', true); update(view, 'Before the complete explanation.', false);
  assert.equal([...view.childViews.values()][0].content, 'Before the complete explanation.');
});
test('legacy inline surfaces show an explicit error without creating a renderer, including during streaming', () => {
  for (const streaming of [false, true]) {
    const view = new InteractiveAnswer(null, { content: answer, streaming, available: true, allowSurface: false });
    view.aboutToAppear(); view.initialRender();
    assert.equal([...view.childViews.values()].filter(child => child instanceof UiSurface).length, 0);
    assert.ok([...view.uiNodes.values()].some(node => String(node.create).includes('Unsupported preview format')));
    assert.equal([...view.childViews.values()].filter(child => child instanceof MarkdownView).length, 2);
  }
});
test('mixed Markdown and UI completes at arbitrary chunk boundaries without remount', () => {
  for (const stride of [1, 7, 37, 96]) {
    const view = mounted('', true);
    for (let i = stride; i < answer.length; i += stride) update(view, answer.slice(0, i), true);
    update(view, answer, false);
    const parts = uiParts(answer, false); const children = [...view.childViews.values()];
    assert.equal(children.length, parts.length);
    children.forEach((child, i) => {
      if (parts[i].kind === 'text') assert.equal(child.content, parts[i].content);
      else { assert.equal(child.error, '', 'surface failure: ' + child.error); assert.equal(child.complete, true); assert.equal(child.nodes[0].text, 'Updated label {{count}}'); }
    });
  }
});
test('partial first JSON record is never finalized as the finished surface', () => {
  const view = mounted('\x60\x60\x60tinybot-ui\n' + wire.slice(0, 10), true);
  update(view, '\x60\x60\x60tinybot-ui\n' + wire + '\x60\x60\x60', false);
  const child = [...view.childViews.values()].find(v => v instanceof UiSurface);
  assert.equal(child.error, '', 'surface failure: ' + child.error);
  assert.equal(child.complete, true);
});
test('completed history mounts correctly as the differential control', () => {
  const view = mounted(answer, false); const child = [...view.childViews.values()].find(v => v instanceof UiSurface);
  assert.equal(child.complete, true); assert.equal(child.error, '');
});
test('pending and failed validation withhold a surface; passing releases it', () => {
  for(const validation of ['pending','TypeError: startup failed']){
    const view=new InteractiveAnswer(null,{content:answer,streaming:false,validation,available:true,allowSurface:true});view.aboutToAppear();view.initialRender();
    assert.equal([...view.childViews.values()].some(v=>v instanceof UiSurface),false);
    view.updateStateVars({content:answer,streaming:false,validation:'',available:true,allowSurface:true});view.flush();
    assert.ok([...view.childViews.values()].some(v=>v instanceof UiSurface));
  }
});
test('a closed surface still withholds Web execution during streaming', () => {
  const source=[{op:'begin',version:1,title:'Web',state:{}},{op:'node',node:{id:'web',kind:'web',data:JSON.stringify({version:1,html:'',css:'',js:'',library:'none',height:200})}},{op:'end'}].map(r=>JSON.stringify(r)).join('\n');
  const view=new UiSurface(null,{source,closed:true,streaming:true,available:true});view.aboutToAppear();view.initialRender();
  const node=[...view.childViews.values()].find(v=>v instanceof UiNodeView);assert.equal(node.ready,false);
  view.updateStateVars({source,closed:true,streaming:false,available:true});view.flush();assert.equal(node.ready,true);
});
test('same-id node upserts reach existing native child without resetting it', () => {
  const head = records.slice(0, 2).map(r => JSON.stringify(r)).join('\n') + '\n';
  const view = new UiSurface(null, { source: head, closed: false, streaming: true, available: true }); view.aboutToAppear(); view.initialRender();
  const child = [...view.childViews.values()].find(v => v instanceof UiNodeView); assert.ok(child);
  view.updateStateVars({ source: wire, closed: true, streaming: false, available: true }); view.flush();
  assert.equal([...view.childViews.values()].find(v => v instanceof UiNodeView), child);
  assert.equal(child.node.text, 'Updated label {{count}}');
});
test('nested node updates preserve the existing control and its live values', () => {
  const card = { id: 'card', kind: 'card' };
  const input = { id: 'amount', parent: 'card', kind: 'number', text: 'Old label', bind: 'count' };
  const view = new UiNodeView(null, { node: card, nodes: [card, input], values: { count: 1 }, interactive: true });
  view.childrenView();
  const child = [...view.childViews.values()][0];
  view.updateStateVars({ node: card, nodes: [card, { ...input, text: 'New label' }], values: { count: 7 }, interactive: true });
  view.flush();
  assert.equal([...view.childViews.values()][0], child);
  assert.equal(child.node.text, 'New label'); assert.equal(child.values.count, 7);
});
test('malformed finished JSON still reports failure rather than being ignored', () => {
  const view = mounted('\x60\x60\x60tinybot-ui\n{bad json}\n\x60\x60\x60', false);
  const child = [...view.childViews.values()].find(v => v instanceof UiSurface);
  assert.ok(child.error); assert.equal(child.complete, false);
});
test('native stepper buttons commit bounded values and disable at endpoints',()=>{
  const edits=[],node={id:'guests',kind:'stepper',text:'Guests',bind:'guests',min:1,max:3};
  const view=new UiNodeView(null,{node,nodes:[node],values:{guests:2},interactive:true,onEdit:(n,value,commit)=>edits.push({value,commit})});view.initialRender();
  const button=suffix=>[...view.uiNodes.values()].find(n=>n.id==='ui-guests-'+suffix);
  button('increase').onClick();button('decrease').onClick();assert.deepEqual(edits,[{value:3,commit:true},{value:1,commit:true}]);
  view.updateStateVars({node,nodes:[node],values:{guests:3},interactive:true});view.flush();assert.equal(button('increase').enabled,false);assert.equal(button('decrease').enabled,true);
  view.updateStateVars({node,nodes:[node],values:{guests:1},interactive:false});view.flush();assert.equal(button('increase').enabled,false);assert.equal(button('decrease').enabled,false);
});
test('numeric slider previews while moving and commits on release or click', () => {
  const edits = [];
  const node = { id: 'volume', kind: 'slider', text: 'Volume', bind: 'level', min: 5, max: 15, step: 0.5 };
  const view = new UiNodeView(null, { node, nodes: [node], values: { level: 10 }, interactive: true,
    onEdit: (_, value, commit) => edits.push({ value, commit }) });
  view.initialRender();
  const slider = [...view.childViews.values()][0];
  assert.deepEqual([slider.value, slider.min, slider.max, slider.step, slider.label], [10, 5, 15, 0.5, 'Volume']);
  slider.onChange(10.5, SliderChangeMode.Moving);
  slider.onChange(11, SliderChangeMode.End);
  slider.onChange(13, SliderChangeMode.Click);
  assert.deepEqual(edits, [{ value: 10.5, commit: false }, { value: 11, commit: true }, { value: 13, commit: true }]);
  view.updateStateVars({ node, nodes: [node], values: { level: 13 }, interactive: false });
  view.flush();
  assert.equal(slider.value, 13);
  assert.equal(slider.interactive, false);
});
test('native checkbox commits booleans and receives restored selection',()=>{
  const edits=[],node={id:'task',kind:'checkbox',text:'Prepare',bind:'done'};
  const view=new UiNodeView(null,{node,nodes:[node],values:{done:false},interactive:true,onEdit:(n,value,commit)=>edits.push({value,commit})});view.initialRender();
  const box=()=>[...view.uiNodes.values()].find(n=>n.type==='Checkbox');box().onChange(true);assert.deepEqual(edits,[{value:true,commit:true}]);
  view.updateStateVars({node,nodes:[node],values:{done:true},interactive:false});view.flush();assert.equal(box().select,true);assert.equal(box().enabled,false);
});
test('segmented selection is local, reflects restored state and ignores disabled events',()=>{
  const edits=[],node={id:'mode',kind:'segmented',text:'Mode',bind:'tab',options:['One','Two']};
  const view=new UiNodeView(null,{node,nodes:[node],values:{tab:'Two'},interactive:true,onEdit:(n,value,commit)=>edits.push({value,commit})});view.initialRender();
  const control=[...view.childViews.values()][0];assert.equal(control.selected,1);control.onSelect(0);assert.deepEqual(edits,[{value:'One',commit:true}]);
  view.updateStateVars({node,nodes:[node],values:{tab:'One'},interactive:false});view.flush();assert.equal(control.selected,0);control.onSelect(1);assert.equal(edits.length,1);
});
test('rows respond to actual width and omit hidden children without changing visible child identity',()=>{
  const row={id:'row',kind:'row'},left={id:'left',parent:'row',kind:'text',text:'Left'},hidden={id:'hidden',parent:'row',kind:'text',text:'Hidden',visibleKey:'show',visibleValue:true};
  const nodes=[row,left,hidden],view=new UiNodeView(null,{node:row,nodes,values:{show:false},interactive:true});view.initialRender();
  const child=[...view.childViews.values()][0];assert.equal(view.children().length,1);assert.equal(child.layoutWidth,'100%');
  const flex=[...view.uiNodes.values()].find(n=>n.type==='Flex');flex.onAreaChange({}, {width:620});view.flush();assert.equal(child.layoutWidth,304);
  flex.onAreaChange({}, {width:320});view.flush();assert.equal(child.layoutWidth,'100%');assert.equal([...view.childViews.values()][0],child);
  view.updateStateVars({node:row,nodes,values:{show:true},interactive:true});view.flush();assert.equal(view.children().length,2);
});
if (failed) process.exitCode = 1;

// ArkWeb lifecycle regression: attachment loads the host without an initial blank navigation.
(async () => {
  const copySource = [
    {op:'begin',version:1,title:'Copy',state:{people:4,each:30,completed:0}},
    {op:'node',node:{id:'copy',kind:'button',text:'Copy',action:'copyResult'}},
    {op:'action',action:{id:'copyResult',kind:'copy',text:'聚餐：{{people}} 人，每人 {{each}} 元。\n准备进度：{{completed}} / 3 项。'}},
    {op:'end'}
  ].map(record=>JSON.stringify(record)).join('\n');
  let interactions=0,toasts=0;
  const surface=new UiSurface(null,{source:copySource,closed:true,streaming:false,available:true,onInteract:async()=>{interactions++;throw Error('Copy must not call session');}});
  surface.getUIContext=()=>({getPromptAction:()=>({showToast:()=>toasts++})});surface.aboutToAppear();
  assert.equal(clipboard.values.length,0,'copy must never run on mount');
  surface.values={...surface.values,people:6,each:20,completed:2};await surface.interact('copyResult');
  assert.equal(clipboard.values.at(-1),'聚餐：6 人，每人 20 元。\n准备进度：2 / 3 项。');assert.equal(interactions,0);assert.equal(toasts,1);
  clipboard.failure=true;await surface.interact('copyResult');assert.match(surface.error,/复制失败/);assert.equal(toasts,1);assert.equal(surface.busy,false);clipboard.failure=false;
  surface.available=false;await surface.interact('copyResult');assert.equal(clipboard.values.length,1);
  console.log('PASS explicit copy uses current state, stays local and reports clipboard failures');
  const webEmitted = emitted.replace('InteractiveAnswer.ts', 'WebUiView.ts');
  if (fs.statSync(path.join(root, 'views/WebUiView.ets')).mtimeMs > fs.statSync(webEmitted).mtimeMs) throw Error('Rebuild WebUiView before testing.');
  const callbacks = {}, loads = [], sent = [];
  const port = { close() {}, onMessageEvent(fn) { this.receive = fn; }, postMessageEvent(value) { sent.push(JSON.parse(value)); } };
  class Controller {
    loadData(html) { loads.push(html); }
    async runJavaScript() { return 'true'; }
    createWebMessagePorts() { return [port, { close() {} }]; }
    postMessage() {}
    onActive() {}
    onInactive() { this.pauses = (this.pauses || 0) + 1; }
    getSurfaceId() { return 'web-surface'; }
  }
  let captureSurface = async () => ({ release: async () => {} });
  let presented = false;
  const webGlobals = { ...globals, exports: {}, MessageLevel: { Error: 3 }, Stack: noUi, Image: noUi, ImageFit: {}, Alignment: {}, HitTestMode: {}, NestedScrollMode:{SELF_FIRST:1,PARENT_FIRST:2},
    Web: new Proxy({}, { get: (_, name) => (...args) => {
      if (name === 'create') callbacks.source = args[0].src;
      if (name.startsWith('on')) callbacks[name] = args[0];
    } }),
    require: id => {
      if (id === '@ohos:web.webview') return { default: { WebviewController: Controller } };
      if (id === '@ohos:multimedia.image') return { default: { createPixelMapFromSurface: id => { assert.equal(id, 'web-surface'); return captureSurface(); } } };
      if (id === '@ohos:hilog') return { default: { info() {}, warn() {}, error() {} } };
      if (id.includes('WebUi&')) return model(path.join(root, 'model/WebUi'));
      if (id.includes('BrowserScripts&')) return model(path.join(root, 'model/BrowserScripts'));
      if (id.includes('WebAnnotation&')) return model(path.join(root, 'model/WebAnnotation'));
      if (id.includes('WebUiAssets&')) return { webUiAssets: async () => ({ runtime: '', three: '' }) };
      if (id.includes('WidgetSurface&')) return { webFramePresented: async () => presented };
      if (id.includes('ShuffleLoader&')) return { ShuffleLoader: class extends ViewPU {} };
      return globals.require(id);
    }
  };
  vm.runInNewContext(compileModule(fs.readFileSync(webEmitted, 'utf8')), webGlobals, { filename: webEmitted });
  const view = new webGlobals.exports.WebUiView(null, { content: JSON.stringify({version:1,html:'',css:'',js:'',library:'none',height:200}), values:{count:0}, interactive:true,
    onSave: async values => values });
  view.getUIContext = () => ({ getHostContext: () => ({}) });
  const settle = () => new Promise(resolve => setImmediate(resolve));
  const intercept = (url, main = true) => callbacks.onLoadIntercept({data:{getRequestUrl:()=>url,isMainFrame:()=>main}});
  try {
    view.visible = true;
    view.aboutToAppear(); view.initialRender(); callbacks.onControllerAttached(); await settle();
    assert.equal(callbacks.source,'','Do not create an initial blank document');
    assert.equal(loads.length,1,'attachment loads the host directly');
    assert.equal(sent.length,0,'the bridge waits for the host page to finish loading');
    assert.equal(intercept('data:text/html;charset=UTF-8;base64,host',false),true);
    assert.equal(intercept('data:text/html;charset=UTF-8;base64,host'),false);
    assert.equal(intercept('data:text/html;charset=UTF-8;base64,another'),true);
    assert.equal(intercept('https://example.com'),true); assert.equal(intercept('file:///private'),true);
    callbacks.onPageEnd({url:'data:text/html,host'}); await settle();
    assert.equal(sent[0].type,'init'); await port.receive('{"type":"ready"}'); await settle();
    assert.equal(view.ready,false); assert.equal(sent.at(-1).painted,false);
    presented=true; await port.receive('{"type":"ready"}'); await settle();
    assert.equal(sent.at(-1).painted,true);
    assert.equal(view.ready,true); assert.equal(view.error,'');
    const picked = [];
    view.onAnnotationTarget = (target) => { picked.push(target.location); return target.location !== '#rejected'; };
    view.annotationMode = true;
    view.syncAnnotations();
    const select = (location) => port.receive(JSON.stringify({ type: 'annotationTarget',
      target: { kind: 'element', location, excerpt: '', x: 0.5, y: 0.5 } }));
    await select('#rejected');
    assert.equal(sent.at(-1).selected, '');
    await select('#first');
    await select('#second');
    assert.equal(sent.at(-1).selected, '#first');
    assert.deepEqual(picked, ['#rejected', '#first']);
    view.annotationRevision++;
    view.syncAnnotations();
    assert.equal(sent.at(-1).selected, '');
    view.onAnnotationTarget = undefined;
    view.annotationMode = false;
    console.log('PASS ArkWeb locks only an accepted annotation target and releases it on revision changes');
    await view.receive('{"type":"resize","height":100}',view.generation);
    assert.equal(view.heightValue,200,'explicit scene height ignores resize messages');
    view.spec.autoHeight=true; view.interactive=false;
    await view.receive('{"type":"resize","height":123.2}',view.generation);
    assert.equal(view.heightValue,124); assert.equal(view.error,'','layout does not require permission to save');
    await view.receive('{"type":"resize","height":12}',view.generation);
    assert.equal(view.heightValue,48);
    await view.receive('{"type":"resize","height":1200}',view.generation);
    assert.equal(view.heightValue,800);
    await view.receive('{"type":"resize","height":200}',view.generation-1);
    assert.equal(view.heightValue,800,'old document cannot resize the new view');
    view.interactive=true;
    console.log('PASS ArkWeb sizes auto-height previews independently of state saving, bounds height and ignores stale documents');
    assert.equal(loads.length,1,'page completion must not start another navigation');
    console.log('PASS ArkWeb loads the host on attachment and permits exactly one native data load');
    await view.receive('{"type":"save","id":1,"values":{"count":1}}',view.generation);
    const savedAck = sent.find(message => message.type === 'ack' && message.id === 1);
    assert.ok(savedAck); assert.equal(savedAck.values.count,1);
    view.onSave = async () => { throw new Error('Disk write failed'); };
    await view.receive('{"type":"save","id":2,"values":{"count":2}}',view.generation);
    assert.equal(sent.find(message => message.type === 'ack' && message.id === 2).error,'Disk write failed'); assert.equal(view.error,'Disk write failed');
    const post = port.postMessageEvent;
    let attempts = 0, commits = 0;
    try {
      port.postMessageEvent = data => {
        if (JSON.parse(data).type === 'ack') attempts++;
        throw Error('port disconnected');
      };
      await view.receive('{"type":"save","id":3,"values":{"count":3}}',view.generation);
      assert.equal(view.error, 'Disk write failed');
      assert.equal(view.saving, false);
      assert.equal(attempts, 1);
      view.onSave = async values => { commits++; return values; };
      await view.receive('{"type":"save","id":4,"values":{"count":4}}',view.generation);
      assert.equal(commits, 1);
      assert.equal(attempts, 2, 'a failed success acknowledgement must not trigger a second failure acknowledgement');
      assert.equal(view.error, 'port disconnected');
    } finally { port.postMessageEvent = post; }
    console.log('PASS ArkWeb state acknowledgements follow persistence and expose save failures');
    await view.restart(); assert.equal(loads.length,2); assert.equal(intercept('data:text/html,host'),false);
    callbacks.onPageEnd({url:'data:text/html,host'}); await settle();
    assert.equal(sent.at(-1).type,'init'); assert.equal(view.error,'');
    console.log('PASS explicit reload reconnects a new document and clears the prior error');
    const diagnostics=[];view.preflight=true;view.onValidation=error=>diagnostics.push(error);
    await view.receive('{"type":"error","message":"TypeError: constructor failed"}',view.generation);
    await view.receive('{"type":"ready"}',view.generation);
    assert.equal(view.ready,false);assert.deepEqual(diagnostics,['TypeError: constructor failed']);
    console.log('PASS ArkWeb forwards preflight errors and rejects a late ready');
    view.error='';view.snapshotMode=true;diagnostics.length=0;
    await view.receive('{"type":"ready"}',view.generation);
    assert.equal(sent.at(-1).type,'snapshot');assert.equal(diagnostics.length,0);
    let finishCapture, enteredCapture;
    let entered=new Promise(resolve=>enteredCapture=resolve);
    captureSurface=()=>{enteredCapture();return new Promise(resolve=>finishCapture=resolve);};
    const capturing=view.receive('{"type":"snapshotReady"}',view.generation);
    assert.equal(diagnostics.length,0,'capture readiness must wait for Web surface pixels');
    await entered;
    const pixel={release:async()=>{}};finishCapture(pixel);await capturing;
    assert.equal(view.snapshot,pixel);assert.deepEqual(diagnostics,['']);
    diagnostics.length=0;view.snapshot=undefined; await view.restart(); await view.pageReady();
    await view.receive('{"type":"ready"}',view.generation);
    entered=new Promise(resolve=>enteredCapture=resolve);
    const stale=view.receive('{"type":"snapshotReady"}',view.generation);await entered;view.generation++;
    let released=false;finishCapture({release:async()=>{released=true;}});await stale;
    assert.equal(released,true);assert.equal(view.snapshot,undefined);assert.equal(diagnostics.length,0);
    view.error=''; await view.restart(); await view.pageReady(); view.foreground=false;
    await view.receive('{"type":"error","message":"Background startup timed out"}',view.generation);
    await view.receive('{"type":"ready"}',view.generation);
    assert.equal(view.error,'');assert.equal(diagnostics.length,0,'Background render callbacks cannot report source failures');
    view.foreground=true;
    await view.receive('{"type":"ready"}',view.generation);
    entered=new Promise(resolve=>enteredCapture=resolve);
    const backgroundCapture=view.receive('{"type":"snapshotReady"}',view.generation);await entered;
    view.foreground=false;released=false;
    finishCapture({release:async()=>{released=true;}});await backgroundCapture;
    assert.equal(released,true);assert.equal(view.snapshot,undefined);assert.equal(diagnostics.length,0);
    view.foreground=true;
    await view.restart(); await view.pageReady(); captureSurface=async()=>{throw Error('Surface read failed');};view.error='';
    await view.receive('{"type":"ready"}',view.generation);
    await view.receive('{"type":"snapshotReady"}',view.generation);
    assert.deepEqual(diagnostics,['Surface read failed']);
    console.log('PASS preview screenshot readiness waits for pixels, releases stale captures and reports surface failures');
  } finally { view.aboutToDisappear(); }
})().catch(error => { console.error(error); process.exitCode = 1; });
