// Build first: exercise the emitted ArkUI lifecycle methods, with deterministic visibility and timers.
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm'), assert = require('node:assert/strict');
const root = path.resolve(__dirname, '..');
const { ts, compileModule, compileScript } = require('./arkts-test.cjs');
const srcRoot = path.join(root, 'entry/src/main/ets'), cache = new Map();
function load(name) {
  const file = path.resolve(name + '.ets');
  if (cache.has(file)) return cache.get(file);
  const exports = {}; cache.set(file, exports);
  vm.runInNewContext(compileModule(fs.readFileSync(file, 'utf8'), { decorators: true }), { exports, Observed: c => c, DataOperationType: { ADD: 'add', DELETE: 'delete', RELOAD: 'reload' },
    require: id => load(path.resolve(path.dirname(file), id)) });
  return exports;
}
const from = name => load(path.join(srcRoot, name));
function native(file, name, methods, context) {
  const emitted = path.join(root, 'entry/build/default/cache/default/default@CompileArkTS/esmodule/debug/entry/src/main/ets/views', file + '.ts');
  assert.ok(fs.statSync(emitted).mtimeMs >= fs.statSync(path.join(srcRoot, 'views', file + '.ets')).mtimeMs, 'Build before testing ' + file);
  const tree = ts.createSourceFile(emitted, fs.readFileSync(emitted, 'utf8'), ts.ScriptTarget.Latest, true);
  const component = tree.statements.find(n => ts.isClassDeclaration(n) && n.name.text === name);
  assert.ok(component, 'Missing emitted component ' + name);
  const selected = component.members.filter(n => methods.includes(n.name?.getText(tree)));
  assert.equal(selected.length, methods.length);
  context.exports = {};
  vm.runInNewContext(compileScript('class Probe {' + selected.map(n => n.getText(tree)).join('\n') + '} exports.Probe = Probe;'), context);
  return context.exports.Probe;
}
const { uiParts, UiCompiler, copyUiValues, validateUiState } = from('model/InteractiveUi');
const { stepDisplayContent, latestPreviewIds, stepPreviews } = from('model/PublishedPreview');
const { ThreadViewModel } = from('viewmodel/SessionViewModels');
const { MessageListSource } = from('viewmodel/MessageListSource');
const { UiPresentation } = from('model/UiPresentation');
const surface = title => '```tinybot-ui\n' + [
  { op: 'begin', version: 1, title, state: { count: 1 } },
  { op: 'node', node: { id: 'count', kind: 'stepper', text: 'Count', bind: 'count', min: 0, max: 100 } }, { op: 'end' }
].map(x => JSON.stringify(x)).join('\n') + '\n```';
const publication = (id, file, content, status = 'complete') => ({ call: { id, type: 'function', function: {
  name: 'publish_preview', arguments: JSON.stringify({ path: file })
} }, status, output: JSON.stringify({ published: true, path: file, title: file }), previewContent: content });
const messages = [
  { id: 'a', steps: [{ content: surface('Inline'), tools: [publication('v1', 'art.svg', surface('One') + '\n\n' + surface('Two')), publication('other', 'other.svg', surface('Other'))] }] },
  { id: 'b', steps: [{ content: '', tools: [publication('v2', 'art.svg', surface('New'))] }] },
  { id: 'c', steps: [{ content: '', tools: [publication('v3', 'art.svg', surface('Failed'), 'failed')] }] }
];
const latest = latestPreviewIds(messages);
assert.deepEqual(Array.from(latest), ['b:v2', 'a:other']);
const previews = stepPreviews('a', messages[0].steps[0], 0, latest);
assert.equal(previews[0].superseded, true); assert.equal(previews[1].superseded, false);
assert.deepEqual(Array.from(previews, p => p.surfaceOffset), [1, 3]);
const originalParts = uiParts(stepDisplayContent(messages[0].steps[0]), false).filter(p => p.kind === 'ui');
for (const preview of previews) {
  const parts = uiParts(preview.content, false).filter(p => p.kind === 'ui');
  for (const part of parts) assert.equal(originalParts[Number(part.key) + preview.surfaceOffset].content, part.content);
}
const revisions = Array.from({ length: 40 }, (_, i) => ({ id: 'r' + i, steps: [{ content: '', tools: [publication('call' + i, 'art.svg', surface('Revision'))] }] }));
assert.equal(latestPreviewIds(revisions).length, 1);
assert.equal(revisions.flatMap(m => stepPreviews(m.id, m.steps[0], 0, latestPreviewIds(revisions))).filter(p => !p.superseded).length, 1);
assert.equal(stepPreviews('c', messages[2].steps[0], 0, latest).length, 0);
console.log('PASS repeated and failed publications, distinct artifacts, immutable history and original multi-surface state keys');

{
  const view = new ThreadViewModel({ id: 'published', title: 'Published', updatedAt: 0, messages: structuredClone(messages).map(m =>
    ({ ...m, role: 'assistant', content: '', status: 'complete', error: '' })) });
  const oldReceipt = view.messages[0].steps[0].tools[0];
  const output = oldReceipt.output;
  let historicalReads = 0;
  Object.defineProperty(oldReceipt, 'output', { get() { historicalReads++; return output; } });
  const latest = view.latestPreviewIds;
  const call = { id: 'script', type: 'function', function: { name: 'execute_code', arguments: '{}' } };
  const container = { call, status: 'running', output: '' };
  const data = { id: 'd', role: 'assistant', content: '', error: '', status: 'generating', steps: [{ content: '', tools: [container] }] };
  view.updateTranscript({ start: 3, moveToFront: false, messages: [{ data, selected: 0, count: 1 }] });
  for (let index = 0; index < 50; index++) view.updateMessage({ ...data, content: 'Narration ' + index });
  assert.equal(view.latestPreviewIds, latest);
  const nested = { call: { ...call, id: 'nested' }, status: 'complete', output: '',
    children: [publication('v4', 'art.svg', surface('Nested'))] };
  view.updateMessageTool('d', 0, nested, 'script');
  assert.deepEqual(Array.from(view.latestPreviewIds), ['d:v4', 'a:other']);
  assert.ok(view.messages.at(-1).timeline.some(entry => entry.kind === 'text'), 'A nested publication adds its preview timeline entry');
  view.updateTranscript({ start: 3, moveToFront: false, messages: [] });
  assert.deepEqual(Array.from(view.latestPreviewIds), ['b:v2', 'a:other'], 'Removing the suffix restores the last visible revision');
  assert.equal(historicalReads, 0, 'Current-row updates never parse retained publication receipts again');
  console.log('PASS preview revisions follow nested tool completion and suffix changes without rereading historical receipts');
}

const data = { id: 'thread', title: 'Test', updatedAt: 0, messages: messages.map(m => ({ ...m, role: 'assistant', content: '', status: 'complete', error: '' })) };
const thread = new ThreadViewModel(data), source = new MessageListSource();
let reloads = 0;
const additions = [];
const listener = { onDatasetChange([operation]) {
  if (operation.type === 'reload') { reloads++; }
  else { additions.push([operation.index, operation.count]); }
} };
source.registerDataChangeListener(listener); source.update(thread.id, thread.messages);
source.update(thread.id, thread.messages.slice()); assert.equal(reloads, 1, 'Streaming must not reload identical lazy rows');
const retained = source.getData(0); retained.disclosures.get('preview').open = true;
retained.uiPresentation.webHeights.set('0:1/web', 640);
thread.update(data); source.update(thread.id, thread.messages);
assert.equal(reloads, 1); assert.equal(source.getData(0), retained); assert.equal(retained.uiPresentation.webHeights.get('0:1/web'), 640);
assert.equal(retained.disclosures.get('preview').open, true);
source.update(thread.id, [{ id: 'older' }, ...thread.messages]);
assert.deepEqual(additions, [[0, 1]]);
assert.equal(source.getData(1), retained, 'prepending keeps mounted row identities');
source.update(thread.id, [{ id: 'older' }, ...thread.messages]);
assert.equal(reloads, 2, 'replaced rows require key reconciliation');
const previous = [source.getData(0), ...thread.messages];
source.update(thread.id, [...previous, { id: 'last' }]);
assert.deepEqual(additions, [[0, 1], [previous.length, 1]]);
source.update('other-thread', thread.messages); assert.equal(reloads, 3);
source.unregisterDataChangeListener(listener); source.update('third-thread', []); assert.equal(reloads, 3);
console.log('PASS lazy row identity, retained disclosure/height state, thread switch and listener cleanup');

{
  const source = new MessageListSource();
  const batches = [];
  source.registerDataChangeListener({ onDatasetChange(operations) {
    batches.push(Array.from(operations, ({ type, index, count }) => [type, index, count]));
  } });
  const message = id => ({ id, role: 'assistant', content: id, status: 'complete', error: '' });
  const thread = new ThreadViewModel({ ...data, messages: ['hidden', 'shared', 'original'].map(message) });
  const shared = thread.messages[1];
  shared.processOpen = true;
  source.update(thread.id, thread.messages, 2);
  thread.updateMetadata({ ...data, updatedAt: 2, queuePaused: true });
  thread.updateTranscript({ start: 2, moveToFront: false, messages: [
    { data: message('revision'), selected: 1, count: 2 }, { data: message('followup'), selected: 0, count: 1 }
  ] });
  source.update(thread.id, thread.messages, 3, true);
  assert.deepEqual(batches.at(-1), [['delete', 1, 1], ['add', 2, 2]]);
  assert.equal(source.getData(0), shared);
  assert.equal(shared.processOpen, true);
  assert.equal(source.getData(1).id, 'revision');
  assert.equal(source.getData(1).versionIndex, 1);
  assert.equal(source.getData(1).versionCount, 2);
  assert.equal(thread.queuePaused, true);
  thread.updateMetadata({ ...data, updatedAt: 3, queuePaused: true });
  thread.updateTranscript({ start: 2, moveToFront: false, messages: [
    { data: message('original'), selected: 0, count: 2 }
  ] });
  source.update(thread.id, thread.messages, 2, true);
  assert.deepEqual(batches.at(-1), [['delete', 1, 2], ['add', 3, 1]]);
  assert.equal(source.getData(0), shared);
  assert.equal(source.getData(1).id, 'original');
  console.log('PASS version changes replace only the displayed suffix, including longer and shorter continuations');
}

{
  const row = id => ({ id, role: 'assistant', content: id, status: 'complete', error: '' });
  const thread = new ThreadViewModel({ ...data, messages: [row('before')] });
  const source = new MessageListSource();
  const project = (index, record) => thread.messageAt(index, record);
  source.update(thread.id, thread.records, 1, false, 1, project);
  thread.updateTranscript({ start: 0, messages: [{ data: row('after'), selected: 0, count: 1 }] });
  assert.equal(source.getData(0).id, 'before', 'An outgoing source never projects the replacement under the old row');
  source.update(thread.id, thread.records, 1, true, 1, project);
  assert.equal(source.getData(0).id, 'after');
}

{
  let rowReads = 0;
  const rows = new Proxy(Array.from({ length: 2400 }, (_, id) => ({ id: String(id) })), {
    get(target, key) {
      if (typeof key === 'string' && /^\d+$/.test(key)) rowReads++;
      return Reflect.get(target, key);
    }
  });
  const source = new MessageListSource();
  const operations = [];
  source.registerDataChangeListener({ onDatasetChange([change]) { operations.push(change); } });
  source.update('long', rows, 60);
  assert.equal(source.totalCount(), 60);
  assert.equal(source.getData(0).id, '2340');
  assert.equal(source.getData(-1), undefined);
  assert.equal(source.indexOf('2300'), -1);
  source.update('long', rows, 120);
  assert.deepEqual([operations.at(-1).type, operations.at(-1).index, operations.at(-1).count], ['add', 0, 60]);
  assert.equal(source.indexOf('2340'), 60);
  source.update('long', rows, rows.length);
  rowReads = 0;
  for (let i = 0; i < 50; i++) source.update('long', rows, rows.length);
  assert.equal(rowReads, 0, 'Unrelated chat state changes must not scan the full search window');
}

{
  let starts = 0;
  let nextTimer = 0;
  const timers = new Map();
  const clock = { setTimeout(fn, delay) { timers.set(++nextTimer, { fn, delay }); return nextTimer; },
    clearTimeout(id) { timers.delete(id); } };
  const frame = () => { for (const [id, timer] of [...timers]) { if (timer.delay === 16) { timers.delete(id); timer.fn(); } } };
  const resources = { exports: {}, require: () => ({ Diagnostics: { log() {} } }), ...clock };
  vm.runInNewContext(compileModule(fs.readFileSync(path.join(srcRoot, 'services/MermaidResources.ets'), 'utf8')), resources);
  const { mermaidStartup, mermaidPreviews, mermaidPreviewHasContent } = resources.exports;
  const Mermaid = native('MermaidView', 'MermaidView', ['aboutToAppear', 'activate', 'aboutToDisappear', 'available', 'snapshotKey', 'releasePreview'], {
    mermaidStartup, mermaidPreviews, ...clock,
    webview: { WebviewController: class { constructor() { starts++; } } },
  });
  const make = (instanceId, visibleRatio, content) => {
    const chart = Object.assign(new Mermaid(), { instanceId, visibleRatio, content, widthPx: 300, dark: false, lifetime: 0,
      revision: 0, foreground: true, scrolling: true, timeout: -1, capturePreview() {} });
    chart.aboutToAppear(); return chart;
  };
  const chart = make(1, 0.6, 'first'), next = make(2, 0.9, 'second');
  chart.activate(); frame();
  assert.equal(starts, 0, 'Scrolling past a chart does not initialize ArkWeb');
  chart.scrolling = next.scrolling = false;
  chart.activate(); next.activate(); frame();
  assert.equal(starts, 1);
  assert.ok(next.controller, 'Start the more visible chart first');
  assert.equal(chart.controller, undefined, 'Only one chart starts at a time');
  chart.scrolling = true; chart.activate();
  next.aboutToDisappear(); frame();
  assert.equal(starts, 1, 'A queued chart is dropped when scrolling restarts');
  chart.scrolling = false; chart.activate(); frame();
  assert.equal(starts, 2);
  chart.aboutToDisappear();
  assert.equal(chart.controller, undefined);
  assert.equal(timers.size, 0);

  const released = [];
  const pixel = id => ({ id, getPixelBytesNumber: () => 8 * 1024 * 1024, async release() { released.push(id); } });
  const cached = make(3, 1, 'first');
  mermaidPreviews.store(cached.snapshotKey(), pixel('cached'), 120);
  cached.scrolling = false; cached.activate(); frame();
  assert.equal(starts, 2, 'A warm diagram appears without a Web controller');
  assert.equal(cached.diagramHeight, 120);
  assert.equal(cached.preview.pixel.id, 'cached');
  for (const key of ['one', 'two', 'three', 'four']) { mermaidPreviews.store(key, pixel(key), 120); }
  assert.ok(!released.includes('cached') && released.includes('one'), 'A displayed preview survives eviction of older unpinned images');
  cached.useLive = true; cached.activate(); frame();
  assert.equal(starts, 3, 'The original Web remains available when the user opens a warm diagram');
  assert.equal(cached.preview.pixel.id, 'cached', 'Retain the image while the original Web loads');
  cached.aboutToDisappear();
  console.log('PASS Mermaid startup is staggered, clears on scroll, and reuses pinned images with live selection on demand');
  (async () => {
    let submitted = 0;
    const sample = colors => ({ async createScaledPixelMap() {
      return { getPixelBytesNumber: () => colors.length, async readPixelsToBuffer(out) { new Uint8Array(out).set(colors); },
        async release() { submitted++; } };
    } });
    assert.equal(await mermaidPreviewHasContent(sample([240, 240, 240, 255, 240, 240, 240, 255]), 2, 1), false);
    assert.equal(await mermaidPreviewHasContent(sample([240, 240, 240, 255, 100, 72, 110, 255]), 2, 1), true);
    assert.equal(submitted, 2);
    console.log('PASS Mermaid rejects flat snapshots and releases sampled pixel maps');
  })().catch(error => { console.error(error); process.exitCode = 1; });
}

let now = 0, sequence = 0, controllers = 0; const timers = new Map();
const logs = [], context = { Diagnostics: from('model/Diagnostics').Diagnostics,
  Cancellation: from('services/Cancellation').Cancellation,
  activeWebViews: 0,
  ...from('model/WebUi'), hilog: { info: (...args) => logs.push(args), error: (...args) => logs.push(args) }, t: x => x,
  webview: { WebviewController: class { constructor() { controllers++; this.activations = 0; this.pauses = 0; }
    onActive() { this.activations++; } onInactive() { this.pauses++; }
    loadData() { this.loads = (this.loads || 0) + 1; } } },
  webUiAssets: async () => ({ runtime: 'fixture runtime', three: '' }),
  setTimeout(fn, delay) { const id = ++sequence; timers.set(id, { fn, at: now + delay }); return id; },
  clearTimeout(id) { timers.delete(id); }
};
function advance(ms) { now += ms; for (const [id, timer] of [...timers]) if (timer.at <= now) { timers.delete(id); timer.fn(); } }
const Web = native('WebUiView', 'WebUiView', ['renderActive', 'viewportChanged', 'aboutToAppear', 'aboutToDisappear', 'releaseWeb', 'visibilityChanged', 'foregroundChanged', 'startReadyTimer', 'syncActivity', 'closePorts', 'sync', 'report', 'receive', 'restart'], context);
const spec = JSON.stringify({ version: 1, html: '<p>Preview</p>', css: '', js: '', library: 'none', height: 400, autoHeight: true });
const make = (extra = {}) => Object.assign(new Web(), { content: spec, mounted: false, visible: false, foreground: true, scrolling: false, preflight: false, snapshotMode: false,
  renderWeb: false, saving: false, error: '', generation: 0, ports: [], timer: -1, releaseTimer: -1, retainedHeight: 650, reloadPending: false,
  onHeight() {}, onValidation() {}, onRuntimeError(message) { throw Error(message); }, ...extra });
const web = make(); web.aboutToAppear(); assert.equal(controllers, 0); assert.equal(web.heightValue, 650);
web.visible = true; web.visibilityChanged(); assert.equal(controllers, 1);
web.visibilityChanged(); assert.equal(controllers, 1, 'Do not duplicate an active Web');
const port = { closed: false, messages: [], close() { this.closed = true; }, postMessageEvent(m) { this.messages.push(JSON.parse(m)); } };
web.ports = [port]; web.interactive = true; web.values = { count: 7 };
web.attached = true; web.syncActivity(); assert.equal(web.controller.activations, 1);
web.scrolling = true; web.visibilityChanged();
assert.equal(web.renderWeb, true); assert.equal(web.controller.pauses, 0); assert.equal(port.messages.at(-1).active, true);
web.scrolling = false; web.visibilityChanged();
assert.equal(web.controller.activations, 1); assert.equal(port.messages.at(-1).active, true);
// Background frames may never commit renderWeb=false. Retain the actual bound
// controller, ports and ready state instead of trusting a boolean false -> true.
web.ready = true;
const boundController = web.controller, boundGeneration = web.generation;
for (const delay of [300, 700, 1700, 30000]) {
  web.foreground = false; web.foregroundChanged(); advance(delay);
  assert.equal(web.renderWeb, true); assert.equal(web.controller, boundController);
  assert.equal(web.ready, true); assert.equal(port.closed, false);
  assert.equal(port.messages.at(-1).active, false);
  web.foreground = true; web.foregroundChanged();
  assert.equal(web.controller, boundController); assert.equal(web.generation, boundGeneration);
  assert.equal(web.attached, true); assert.equal(web.ready, true);
  assert.equal(port.messages.at(-1).active, true);
}
for (let pass = 0; pass < 6; pass++) {
  web.visible = false; web.visibilityChanged(); advance(800);
  web.visible = true; web.visibilityChanged();
}
assert.equal(controllers, 1, 'Quick repeated scroll reversals must reuse the same native Web');
assert.equal(port.closed, false);
web.visible = false; web.visibilityChanged(); assert.equal(port.messages.at(-1).active, false);
advance(599); assert.equal(web.renderWeb, true);
web.visible = true; web.visibilityChanged(); advance(1); assert.equal(web.renderWeb, true); assert.equal(port.closed, false);
web.visible = false; web.visibilityChanged(); advance(4999); assert.equal(web.renderWeb, true);
web.scrolling = true; web.visibilityChanged();
advance(1); assert.equal(web.renderWeb, false); assert.equal(port.closed, true);
web.scrolling = false;
const detachedGeneration = web.generation;
web.visible = true; web.visibilityChanged(); assert.equal(controllers, 2); assert.equal(web.heightValue, 650);
web.visible = false; web.visibilityChanged(); advance(1000);
web.foreground = false; web.foregroundChanged(); advance(600); assert.equal(web.renderWeb, true);
web.visible = true;
web.foreground = true; web.foregroundChanged(); assert.equal(controllers, 2);
web.saving = true; web.visible = false; web.visibilityChanged(); advance(600); assert.equal(web.renderWeb, true, 'Finish pending saves before releasing Web');
web.saving = false; web.visibilityChanged(); advance(5000); assert.equal(web.renderWeb, false);
web.visible = true; web.visibilityChanged(); web.aboutToDisappear(); advance(1000); assert.equal(web.mounted, false); assert.equal(web.renderWeb, false);
const check = make({ preflight: true, foreground: false }); check.aboutToAppear();
assert.equal(check.renderWeb, false, 'Background validation must wait for a foreground render host');
check.visibilityChanged(); advance(30000); assert.equal(check.renderWeb, false);
check.foreground = true; check.foregroundChanged(); assert.equal(check.renderWeb, true, 'Foreground validation renders even while its host is visually hidden');
check.aboutToDisappear(); assert.equal(check.renderWeb, false); assert.equal(timers.size, 0); assert.equal(context.activeWebViews, 0);
const scrolling = make({ visible: true, scrolling: true }); const beforeScroll = controllers;
scrolling.aboutToAppear(); assert.equal(controllers, beforeScroll); assert.equal(scrolling.renderWeb, false);
scrolling.scrolling = false; scrolling.visibilityChanged(); assert.equal(controllers, beforeScroll + 1);
scrolling.aboutToDisappear();
const preflight = make({ preflight: true, scrolling: true }); preflight.aboutToAppear(); assert.equal(preflight.renderWeb, true);
preflight.aboutToDisappear(); assert.equal(context.activeWebViews, 0);
console.log('PASS visible Web paints while scrolling, background preserves bound controller/ready/ports, foreground offscreen release and deferred cold loads');

// Attribute console failures without suppressing them or exporting page URLs/content.
const { LogSanitizer, knownLogEvent } = from('model/DiagnosticLog');
const consoleLogs = [], sanitizer = new LogSanitizer();
const ConsoleWeb = native('WebUiView', 'WebUiView', ['consoleError', 'report'], {
  WEB_UI_ORIGIN: context.WEB_UI_ORIGIN, clearTimeout() {},
  Diagnostics: { log(level, module, event, fields, error) {
    assert.ok(knownLogEvent(module, event));
    consoleLogs.push({ event, fields: sanitizer.sanitize(fields, error, true) });
  } }
});
const consoleWeb = Object.assign(new ConsoleWeb(), { instanceId: 7, generation: 3, ready: true, preflight: true,
  mounted: true, attached: true, visible: false, foreground: false, onValidation(error) { this.validationError = error; } });
const observerError = 'Uncaught TypeError: window._pageSceneObservers[k].disconnect is not function';
const consoleMessage = (source, detail = observerError) => ({ getSourceId: () => source, getLineNumber: () => 42, getMessage: () => detail });
consoleWeb.consoleError(consoleMessage('injected-scene.js'));
assert.equal(consoleWeb.error, observerError + '\n[source: injected-scene.js, line: 42]');
assert.equal(consoleWeb.validationError, consoleWeb.error); assert.equal(consoleWeb.ready, false);
const { errorKind: consoleErrorKind, ...consoleFields } = JSON.parse(JSON.stringify(consoleLogs[0].fields));
assert.deepEqual(consoleFields, { instanceId: 7, generation: 3,
  scriptSource: 'other', line: 42, ready: true, preflight: true, mounted: true, attached: true,
  visible: false, foreground: false, pageSceneObserver: true });
for (const [source, category] of [['tinybot-generated.js', 'generated'], [context.WEB_UI_ORIGIN, 'host'],
  ['about:srcdoc', 'frame'], ['about:blank', 'blank'], ['data:text/html,PRIVATE_PAGE', 'data'],
  ['https://example.invalid/PRIVATE_PAGE?secret=PRIVATE_KEY', 'other'], ['', 'unknown']]) {
  consoleLogs.length = 0;
  consoleWeb.consoleError(consoleMessage(source, 'User script failed'));
  assert.equal(consoleLogs[0].fields.scriptSource, category);
  assert.equal(consoleLogs[0].fields.pageSceneObserver, false);
  assert.ok(!JSON.stringify(consoleLogs).includes('PRIVATE_'));
  if (category === 'data') assert.ok(!consoleWeb.error.includes('PRIVATE_PAGE'));
}
assert.ok(fs.readFileSync(path.join(srcRoot, 'views/WebUiView.ets'), 'utf8').includes('this.consoleError(event.message)'));
console.log('PASS Web console source/line/lifecycle attribution, retained error handling and diagnostic privacy');

// Follow the actual List event callbacks into the storage observed by WebUiView.
const scrollState = new Map(), scrollChanges = [];
const Chat = native('ChatPanel', 'ChatPanel', ['setScrollActivity', 'stopScrollActivity', 'aboutToDisappear'], {
  Diagnostics: context.Diagnostics, clearTimeout: context.clearTimeout, setTimeout: context.setTimeout,
  AppStorage: { get: key => scrollState.get(key), setOrCreate(key, value) { scrollState.set(key, value); scrollChanges.push(value); } }
});
const chat = Object.assign(new Chat(), { focusOwner: 0, scrollStopTimer: -1, viewport: { dispose() {} }, endSpeech() {}, reading: { stop() {} }, cancelAttachmentDrop() {}, cancelPlusAction() {} });
const chatFile = path.join(root, 'entry/build/default/cache/default/default@CompileArkTS/esmodule/debug/entry/src/main/ets/views/ChatPanel.ts');
const chatTree = ts.createSourceFile(chatFile, fs.readFileSync(chatFile, 'utf8'), ts.ScriptTarget.Latest, true);
const scrollCallbacks = {};
(function visit(node) {
  if (ts.isCallExpression(node) && ['List.onScrollStart', 'List.onScrollStop'].includes(node.expression.getText(chatTree))) {
    const callback = { exports: {} };
    vm.runInNewContext('exports.run = function() { return (' + node.arguments[0].getText(chatTree) + ')(); };', callback);
    scrollCallbacks[node.expression.getText(chatTree)] = callback.exports.run;
  }
  ts.forEachChild(node, visit);
})(chatTree);
assert.ok(scrollCallbacks['List.onScrollStart'] && scrollCallbacks['List.onScrollStop']);
scrollCallbacks['List.onScrollStart'].call(chat); scrollCallbacks['List.onScrollStart'].call(chat);
assert.equal(scrollState.get('tinybot.chat.scrolling'), true);
scrollCallbacks['List.onScrollStop'].call(chat); advance(199); assert.equal(scrollState.get('tinybot.chat.scrolling'), true);
scrollCallbacks['List.onScrollStart'].call(chat); advance(1); assert.equal(scrollState.get('tinybot.chat.scrolling'), true, 'A new gesture cancels the pending resume');
scrollCallbacks['List.onScrollStop'].call(chat); advance(199); assert.equal(scrollState.get('tinybot.chat.scrolling'), true);
advance(1); assert.equal(scrollState.get('tinybot.chat.scrolling'), false);
scrollCallbacks['List.onScrollStart'].call(chat); scrollCallbacks['List.onScrollStop'].call(chat); chat.aboutToDisappear(); advance(200);
assert.deepEqual(scrollChanges, [true, false, true, false]);
assert.equal(timers.size, 0);
console.log('PASS emitted List callbacks wait for 200ms of rest, cancel on a new gesture and clear pending work when leaving chat');

(async () => {
  const starts = [], dialogs = [];
  const WebPanel = native('LinuxWebPanel','LinuxWebPanel',['start','blocked','aboutToDisappear'],{
    t: text => text, webUrl: o => 'http://' + o.address + ':8080/',
    webOptions: async (host, guest, lan) => ({address:lan?'192.168.1.20':'127.0.0.1',hostPort:+host,guestPort:+guest})
  });
  const editor = new (from('viewmodel/LinuxScript').LinuxScript)();
  const runtime = {available:true,settings:{enabled:true,allowNetwork:false},queued:[]};
  const page = Object.assign(new WebPanel(), { script:editor,appearance:{},writable:true,visible:true,runtime,
    onFocusChange() {}, onStart: options => starts.push(options),getUIContext:()=>({showAlertDialog:d=>dialogs.push(d)}) });
  assert.equal(page.blocked(),'', 'Loopback works with sandbox networking disabled');
  runtime.settings.enabled = false; assert.match(page.blocked(),/已停用/);
  runtime.settings.enabled = true; runtime.running = {};
  assert.match(page.blocked(),/停止当前任务/);
  runtime.running = undefined; assert.equal(page.blocked(),'');
  editor.insertWebExample();
  assert.match(editor.source,/HTTPServer/); assert.equal(editor.language,'python');
  assert.equal(editor.webExample,true); assert.equal(editor.webGuest,'8000');
  assert.equal(editor.path,'server.py');
  await page.start(false); assert.equal(starts[0].address,'127.0.0.1'); assert.equal(dialogs.length,0);
  assert.equal(runtime.settings.allowNetwork,false);
  await page.start(true);
  assert.match(editor.error,/局域网分享需要开启沙盒联网/);
  assert.equal(starts.length,1); assert.equal(dialogs.length,0);
  runtime.settings.allowNetwork = true;
  editor.outputs='result.json'; await page.start(false); assert.match(editor.error,/输入文件/); editor.outputs='';
  for (const choice of ['dismiss','cancel','changed','ports','accept','closed']) {
    const pending = page.start(true);
    await new Promise(resolve=>setImmediate(resolve));
    const dialog = dialogs.pop(); assert.match(dialog.message,/192\.168\.1\.20:8080/);
    assert.equal(page.checking,true); await page.start(false);
    if(choice==='changed') editor.source+='\n# changed';
    if(choice==='ports') editor.webHost='8081';
    if(choice==='closed') page.aboutToDisappear();
    if(choice==='dismiss') dialog.cancel();
    else if(choice==='cancel') dialog.primaryButton.action();
    else dialog.secondaryButton.action();
    await pending; assert.equal(page.checking,false);
    if(choice==='changed'||choice==='ports') assert.match(editor.error,/已更改/);
    editor.webHost='8080';
    assert.equal(starts.length,['accept','closed'].includes(choice)?2:1);
  }
  assert.equal(starts[1].address,'192.168.1.20');
  console.log('PASS web app example, offline local launch, LAN consent, changed scripts, cancellation and closed views');
  const Files = native('LinuxScriptFiles','LinuxScriptFiles',['aboutToAppear','expanded','update'],{});
  const fields = Object.assign(new Files(),{script:editor});
  assert.equal(fields.expanded('args'),false);
  assert.equal(fields.expanded('outputs'),false);
  fields.update('outputs','report.csv');
  assert.equal(fields.expanded('outputs'),true,'A newly populated field opens on a wide editor');
  fields.outputsOpen = false;
  assert.equal(fields.expanded('outputs'),false);
  assert.equal(editor.outputs,'report.csv');
  fields.update('outputs','');
  fields.argsOpen = false;
  fields.update('args','not-json');
  assert.equal(fields.expanded('args'),true,'An invalid field cannot be hidden');

  const recovery = Object.assign(new Files(), {script:editor,writable:true,onListInputs:assert.fail,choosing:false});
  editor.inputHint='Missing public/index.html';
  recovery.aboutToAppear();
  assert.equal(recovery.choosing,true);
  assert.equal(recovery.inputHint,'Missing public/index.html');
  assert.equal(editor.inputHint,'','Returning from a preview must not reopen the picker');
  const Picker = native('LinuxScriptFiles','LinuxInputPicker',['path','included','availableFiles','selectedAll','toggleAll'],
    {t:text=>text});
  const picker = Object.assign(new Picker(),{directory:'src',picked:['assets/a.png','src/index.css'],
    entries:['main.tsx','index.css','already.ts','counter.ts'].map(name=>({kind:'file',name})).concat({kind:'directory',name:'icons'}),
    hasInput:path=>path==='src/already.ts', isEntry:path=>path==='src/main.tsx'});
  assert.equal(picker.selectedAll(),false);
  picker.toggleAll();
  assert.equal(picker.selectedAll(),true);
  assert.deepEqual(Array.from(picker.picked),['assets/a.png','src/index.css','src/counter.ts']);
  picker.toggleAll();
  assert.deepEqual(Array.from(picker.picked),['assets/a.png'],'Deselecting a directory preserves earlier picks elsewhere');
  picker.entries=Array.from({length:300},(_,i)=>({kind:'file',name:i+'.txt'}));
  picker.toggleAll();
  assert.equal(picker.selectedAll(),true);
  assert.equal(picker.picked.length,301);
  picker.toggleAll();
  assert.deepEqual(Array.from(picker.picked),['assets/a.png']);

  const launches = [];
  const ScriptEditor = native('LinuxScriptEditor','LinuxScriptEditor',['run','runLabel'],{
    t: text => text,
    localWebOptions: (host,guest) => {
      if (host === '0') throw new Error('Invalid port');
      return {host,guest};
    }
  });
  const controls = Object.assign(new ScriptEditor(),{script:editor,split:false,
    getUIContext:()=>({getFocusController:()=>({clearFocus(){}})}),onRun:options=>launches.push(options)});
  controls.run();
  assert.equal(editor.filesOpen,true);
  assert.equal(launches.length,0);
  fields.update('args','{}');
  assert.equal(controls.runLabel(),'本机启动');
  controls.run();
  assert.deepEqual(launches,[{host:'8080',guest:'8000'}]);
  assert.equal(editor.filesOpen,false);
  editor.webHost = '0';
  controls.run();
  assert.equal(editor.section,'web');
  assert.equal(editor.error,'Invalid port');
  assert.equal(launches.length,1);
  editor.showCode();
  controls.run(false);
  assert.equal(launches[1],undefined,'Standalone run does not start a server');
  console.log('PASS file disclosures, invalid field recovery and one-tap local server controls');
  const { ToolApproval, requestScript } = from('services/ToolApproval');
  const { Cancellation } = from('services/Cancellation');
  const FilePreview = native('HtmlFilePreview','HtmlFilePreview',['review','aboutToDisappear'], {
    requestScript, t: (message, args) => message.replace('{0}', args[0])
  });
  const filePreview = Object.assign(new FilePreview(), { path:'views/totals.html',
    viewport:{dispose(){}}, approval:new ToolApproval() });
  for (const reply of ['cancel','deny','disappear','allow']) {
    const signal = new Cancellation();
    const review = filePreview.review({name:'sum',language:'python',source:'print(2)'},{amount:2},signal);
    const pending = filePreview.approval;
    assert.match(pending.script.notice,/views\/totals\.html/);
    assert.equal(pending.script.source,'print(2)');
    assert.equal(JSON.parse(pending.script.parameters).amount,2);
    if (reply === 'cancel') signal.cancel();
    else if (reply === 'disappear') filePreview.aboutToDisappear();
    else pending.respond(reply === 'allow',pending.revision);
    if (reply === 'allow') await review;
    else await assert.rejects(review, error => error.code === (reply === 'cancel' ? 'CANCELLED' : 'USER_DENIED'));
    assert.equal(pending.script,undefined);
  }
  console.log('PASS file preview discloses the receiving page, full Linux script and arguments, then releases each request');
  const replies = [];
  const port = { close() {}, postMessageEvent(data) { replies.push(JSON.parse(data)); } };
  let calls = 0;
  const preview = { mounted:true, ready:true, visible:true, interactive:true, ports:[port],
    onLinuxRun:async (action, inputs, signal) => { signal.check(); calls++; return {action, total:inputs.value*2}; } };
  const request = JSON.stringify({type:'linuxRun',id:1,action:'lx-demo',inputs:{value:21}});
  await make(preview).receive(request,0);
  assert.equal(replies.at(-1).result.total,42);
  for (const restriction of [{preflight:true},{snapshotMode:true},{foreground:false},{visible:false},{ready:false},
    {interactive:false},{panelContext:{}},{browserRuntime:{}},{widgetContext:{}},{onLinuxRun:undefined}]) {
    const view = make({...preview,...restriction});
    await view.receive(request,0);
    assert.match(replies.at(-1).error,/unavailable/);
  }
  assert.equal(calls,1);
  for (const hide of [true,false]) {
    let finish;
    const view=make({...preview,ports:[port],onLinuxRun:()=>new Promise(resolve=>{finish=resolve;})});
    const pending=view.receive(request,0),signal=view.linuxRequest;
    await view.receive(request,0);
    assert.match(replies.at(-1).error,/already in progress/);
    if(hide){ view.visible=false;view.sync(); }else{view.generation++;view.closePorts();}
    assert.equal(signal.cancelled,true);
    finish({mustNotEscape:true});await pending;
    assert.ok(!replies.some(message=>message.result?.mustNotEscape));
  }
  console.log('PASS native Linux bridge rejects background, panel, browser, preflight and duplicate requests and cancels stale results');
  const mailMessages=[],mailPort={close(){},postMessageEvent(value){mailMessages.push(JSON.parse(value));}};
  let reads=0;
  const mailView=make({mounted:true,visible:true,interactive:true,ports:[mailPort],panelContext:{canReadMail:true},
    onPanelReadMail:async(request,signal)=>{signal.check();reads++;return {message:{uid:request.uid,uidValidity:request.uidValidity},text:'Native mail body'};}});
  const readMessage=JSON.stringify({type:'panelMailRead',id:1,mail:{uidValidity:42,uid:9}});
  await mailView.receive(readMessage,0);assert.equal(reads,1);assert.equal(mailMessages.at(-1).mail.text,'Native mail body');
  for(const restriction of [{preflight:true},{snapshotMode:true},{foreground:false},{visible:false},{interactive:false},{panelContext:{canReadMail:false}},{onPanelReadMail:undefined}]){
    const restricted=make({mounted:true,visible:true,interactive:true,ports:[mailPort],panelContext:{canReadMail:true},onPanelReadMail:mailView.onPanelReadMail,...restriction});
    await restricted.receive(readMessage,0);assert.ok(mailMessages.at(-1).error.includes('unavailable'));assert.equal(mailMessages.at(-1).mail,undefined);
  }
  assert.equal(reads,1,'Native receive rejects restricted views even when generated JS bypasses the public API');
  for(const action of ['sync','closePorts']){
    let finish;
    mailView.onPanelReadMail=async(_request,signal)=>{reads++;await new Promise(resolve=>finish=resolve);signal.check();return {text:'Must not escape'};};
    mailView.ports=[mailPort];mailView.interactive=true;mailView.visible=true;
    const pending=mailView.receive(readMessage,0);const requestSignal=mailView.mailRequest;
    await mailView.receive(JSON.stringify({type:'panelMailRead',id:2,mail:{uidValidity:42,uid:9}}),0);
    assert.ok(mailMessages.at(-1).error.includes('already in progress'));
    if(action==='sync'){mailView.visible=false;mailView.sync();}else{mailView.generation++;mailView.closePorts();}
    assert.equal(requestSignal.cancelled,true);finish();await pending;
    assert.ok(!mailMessages.some(message=>message.mail?.text==='Must not escape'));
    mailView.generation=0;
  }
  console.log('PASS emitted native mail bridge: body handoff, direct-message restrictions, concurrent request rejection, hidden/disposed cancellation and no stale body delivery');
  // Execute the emitted Web callbacks: attachment starts the host load without a
  // throwaway document; page-end notifications must never initiate another load.
  const webFile = path.join(root, 'entry/build/default/cache/default/default@CompileArkTS/esmodule/debug/entry/src/main/ets/views/WebUiView.ts');
  const webTree = ts.createSourceFile(webFile, fs.readFileSync(webFile, 'utf8'), ts.ScriptTarget.Latest, true);
  const webCallbacks = {};
  (function visit(node) {
    if (ts.isCallExpression(node) && ['Web.create', 'Web.onControllerAttached', 'Web.onPageEnd'].includes(node.expression.getText(webTree))) {
      const callback = { exports: {}, Diagnostics: context.Diagnostics };
      vm.runInNewContext('exports.run = function(event) { const value = (' + node.arguments[0].getText(webTree) + '); return typeof value === "function" ? value(event) : value; };', callback);
      webCallbacks[node.expression.getText(webTree)] = callback.exports.run;
    }
    ts.forEachChild(node, visit);
  })(webTree);
  const cold = make({ visible: true, getUIContext: () => ({ getHostContext: () => ({}) }) });
  cold.aboutToAppear();
  assert.equal(webCallbacks['Web.create'].call(cold).src, '', 'Do not navigate to about:blank before loading the host');
  await cold.restart(); assert.equal(cold.controller.loads || 0, 0, 'Wait for the native controller to attach');
  webCallbacks['Web.onControllerAttached'].call(cold);
  for (let i = 0; i < 8; i++) await Promise.resolve();
  assert.equal(cold.controller.loads, 1, 'Attachment loads the host without waiting for a blank page-end');
  assert.equal(cold.hostNavigationPending, true);
  let probes = 0; cold.pageReady = () => { probes++; };
  webCallbacks['Web.onPageEnd'].call(cold, { url: context.WEB_UI_ORIGIN });
  webCallbacks['Web.onPageEnd'].call(cold, { url: 'about:srcdoc' });
  assert.equal(probes, 2); assert.equal(cold.controller.loads, 1, 'Page-end only probes readiness');
  cold.aboutToDisappear();
  console.log('PASS emitted Web attachment loads one host document without an initial blank navigation');
  const fullscreen = make({ visible: true, viewportHeight: 1040 }); fullscreen.aboutToAppear();
  assert.equal(fullscreen.heightValue, 1040, 'Fullscreen must exceed the normal card height limit');
  const fullscreenController = fullscreen.controller, fullscreenGeneration = fullscreen.generation;
  fullscreen.viewportHeight = 470; fullscreen.viewportChanged();
  assert.equal(fullscreen.heightValue, 470); assert.equal(fullscreen.controller, fullscreenController);
  assert.equal(fullscreen.generation, fullscreenGeneration, 'Resizing the viewport must not reload the page');
  let measured = 0; fullscreen.onHeight = () => { measured++; };
  await fullscreen.receive(JSON.stringify({ type: 'resize', height: 120 }), fullscreen.generation);
  assert.equal(fullscreen.heightValue, 470); assert.equal(measured, 0, 'Fullscreen measurement must not overwrite inline height retention');
  fullscreen.viewportHeight = 0; fullscreen.viewportChanged(); assert.equal(fullscreen.heightValue, 120);
  assert.equal(measured, 1, 'Exit must retain changes to content height made during fullscreen');
  fullscreen.aboutToDisappear();
  console.log('PASS fullscreen viewport follows available height without reloading or overwriting inline height retention');
  const deferred = make({ visible: true, attached: true,
    getUIContext: () => ({ getHostContext: () => ({}) }) });
  deferred.aboutToAppear();
  const originalAssets = context.webUiAssets;
  let assetsReady;
  context.webUiAssets = () => new Promise(resolve => { assetsReady = resolve; });
  const preparing = deferred.restart();
  for (let i = 0; i < 4; i++) { await Promise.resolve(); }
  assert.ok(assetsReady);
  deferred.scrolling = true; deferred.visibilityChanged();
  assetsReady(await originalAssets()); await preparing;
  assert.equal(deferred.controller.loads || 0, 0, 'Scrolling that starts during asset IO must defer loadData');
  assert.equal(deferred.reloadPending, true);
  context.webUiAssets = originalAssets;
  deferred.scrolling = false; deferred.visibilityChanged();
  for (let i = 0; i < 8; i++) { await Promise.resolve(); }
  assert.equal(deferred.controller.loads, 1); assert.equal(deferred.reloadPending, false);
  deferred.aboutToDisappear(); assert.equal(context.activeWebViews, 0);
  console.log('PASS async resource reads recheck scrolling and resume one page load only after rest');
  await web.receive(JSON.stringify({ type: 'resize', height: 123 }), detachedGeneration);
  assert.equal(web.heightValue, 650, 'Late events cannot mutate a disposed/recreated Web');
  const savingWeb = make({ visible: true, interactive: true }); savingWeb.aboutToAppear();
  let finishSave;
  savingWeb.ports = [{ close() {}, postMessageEvent() {} }];
  savingWeb.onSave = () => new Promise(resolve => { finishSave = resolve; });
  const pendingSave = savingWeb.receive(JSON.stringify({ type: 'save', id: 1, values: { count: 7 } }), savingWeb.generation);
  savingWeb.visible = false; savingWeb.visibilityChanged(); advance(1000);
  assert.equal(savingWeb.renderWeb, true); assert.equal(savingWeb.saving, true);
  finishSave({ count: 7 }); await pendingSave; advance(5000);
  assert.equal(savingWeb.renderWeb, false); assert.equal(context.activeWebViews, 0);
  const Ui = native('InteractiveAnswer', 'UiSurface', ['aboutToAppear', 'aboutToDisappear', 'refresh', 'report', 'saveWeb'], {
    UiCompiler, copyUiValues, validateUiState, hilog: context.hilog, t: x => x, clearTimeout: context.clearTimeout
  });
  const presentation = new UiPresentation(), content = uiParts(surface('Saved inputs'), false)[0].content;
  const makeUi = () => Object.assign(new Ui(), { presentation, surfaceKey: '0:3', source: content, closed: true, streaming: false,
    initialized: false, failed: false, saved: [{ key: '0:3', values: { count: 7 } }], compiler: new UiCompiler(),
    dirty: false, invalid: [], mounted: false, available: true, busy: false });
  const ui = makeUi(); ui.aboutToAppear(); assert.equal(ui.values.count, 7);
  ui.values = { count: 8 }; ui.dirty = true; ui.aboutToDisappear();
  const reopened = makeUi(); reopened.aboutToAppear(); assert.equal(reopened.values.count, 8); assert.equal(reopened.dirty, true);
  reopened.onInteract = async (key, values) => { assert.equal(key, '0:3'); return values; };
  await reopened.saveWeb({ count: 9 }); assert.equal(presentation.drafts.has('0:3'), false); assert.equal(reopened.values.count, 9);
  const Card = native('PublishedPreviewCard', 'PublishedPreviewCard', ['surfaceChanged', 'aboutToAppear', 'revisionChanged', 'thumbnailSize'], {
    PreviewSurfaceOptions: class { constructor(preview) { this.preview = preview; } }
  });
  const card = Object.assign(new Card(), { preview: { superseded: false }, surface: { setOptions() {} } }); card.aboutToAppear(); assert.equal(card.expanded, true);
  card.preview = { superseded: true }; card.revisionChanged(); assert.equal(card.expanded, false);
  card.expanded = true; card.revisionChanged(); assert.equal(card.expanded, true, 'Updates must preserve explicitly opened history');
  card.preview.screenshot = { width: 719, height: 1600 };
  assert.ok(card.thumbnailSize().width <= 264); assert.equal(card.thumbnailSize().height, 192);
  card.preview.screenshot = { width: 1600, height: 400 };
  assert.equal(card.thumbnailSize().width, 264); assert.equal(card.thumbnailSize().height, 66);
  console.log('PASS lazy form draft restoration, saved revision identity, obsolete Web events and superseded card lifecycle');
})().catch(error => { console.error(error); process.exitCode = 1; });
