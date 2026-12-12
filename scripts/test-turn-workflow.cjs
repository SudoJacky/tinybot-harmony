// View-model regression checks; ArkUI rendering is verified separately on device.
// Run: node scripts/test-chat-disclosures.cjs
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const studio = process.env.DEVECO_STUDIO_HOME || path.join(process.env.ProgramFiles, 'Huawei/DevEco Studio');
const ts = require(path.join(studio, 'sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'));
const root = path.resolve(__dirname, '../entry/src/main/ets');
const cache = new Map();
function load(file) {
  file = path.resolve(file.endsWith('.ets') ? file : file + '.ets');
  if (cache.has(file)) return cache.get(file);
  const exports = {};
  cache.set(file, exports);
  const compiled = ts.transpileModule(fs.readFileSync(file, 'utf8'), { compilerOptions: {
    module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021, experimentalDecorators: true
  } }).outputText;
  vm.runInNewContext(compiled, { exports, Observed: cls => cls,
    require: id => {
      if (!id.startsWith('.')) throw Error('Unexpected platform dependency: ' + id);
      return load(path.resolve(path.dirname(file), id));
    }
  }, { filename: file });
  return exports;
}

const { buildTimeline, thoughtTail, turnPhase, workflowEntryState } = load(path.join(root, 'model/ProcessPresentation'));
const { MessageViewModel, ThreadViewModel } = load(path.join(root, 'viewmodel/SessionViewModels'));
const { ChatViewModel } = load(path.join(root, 'viewmodel/ChatViewModel'));
const chat = new ChatViewModel();
const state = { phase: 'running', ready: true, acceptingSteering: true, error: '', saveError: '',
  contextStatus: '', contextTokens: 120, contextSource: 'estimate',
  contextBreakdown: [{ id: 'prompt', kind: 'message', tokens: 120, messageId: 'm', step: 0, name: 'Prompt' }] };
chat.project({ kind: 'state', state });
const contextItems = chat.contextItems;
for (let i = 0; i < 1000; i++) chat.project({ kind: 'stream', state: JSON.parse(JSON.stringify(state)) });
assert.equal(chat.contextItems, contextItems, 'Token snapshots retain equal observed context rows');
for (const [field, value] of Object.entries({ id: 'next', kind: 'tool', tokens: 121, messageId: 'n', step: 1, name: 'Tool' })) {
  const changed = JSON.parse(JSON.stringify(state)); changed.contextBreakdown[0][field] = value;
  chat.project({ kind: 'state', state: changed });
  assert.equal(chat.contextItems[0][field], value, 'Changed context field updates: ' + field);
  chat.project({ kind: 'state', state });
}
chat.project({ kind: 'state', state: { ...state, phase: 'idle', acceptingSteering: false, contextTokens: 0, contextBreakdown: [] } });
assert.equal(chat.contextItems.length, 0); assert.equal(chat.contextTokens, 0);
assert.equal(chat.generating, false); assert.equal(chat.acceptingSteering, false);
console.log('PASS stream snapshots retain equal context rows while projecting changed rows, tokens and run state');
const tool = (id, status = 'running') => ({ call: { id, type: 'function', function: { name: 'read_file', arguments: '{}' } }, status, output: '' });
const step = (content = '', tools = [], reasoningContent = '') => ({ content, tools, reasoningContent });
const steps = [];
assert.equal(turnPhase('generating', steps), 'waiting');
steps.push(step('', [], 'Plan'));
assert.equal(turnPhase('generating', steps), 'thinking');
steps[0].content = 'Read files'; steps[0].tools.push(tool('one'), tool('two', 'pending'));
assert.equal(turnPhase('generating', steps), 'tools');
steps[0].tools[0].status = 'complete';
assert.equal(turnPhase('generating', steps), 'tools', 'Pending sibling keeps the turn active');
steps[0].tools[1].status = 'complete';
assert.equal(turnPhase('generating', steps), 'waiting');
steps.push(step('', [], 'Check results'));
const group = buildTimeline(steps).find(e => e.kind === 'process' && e.items.some(i => i.tool >= 0));
assert.equal(workflowEntryState(group, steps, 'generating'), 'active', 'Group spanning two model steps tracks newest thought');
assert.equal(workflowEntryState(group, steps, 'stopped'), 'stopped');
steps[1].content = 'Answer';
assert.equal(turnPhase('generating', steps), 'answer');
assert.equal(workflowEntryState(group, steps, 'generating'), 'complete');
steps[0].tools[0].status = 'failed';
assert.equal(workflowEntryState(group, steps, 'complete'), 'failed', 'Recovered failures remain visible');
steps[0].tools[0].status = 'interrupted';
assert.equal(workflowEntryState(group, steps, 'complete'), 'stopped');
steps.push(step()); steps[2].retries = [{ waiting: true, attempt: 1, delayMs: 1000 }];
assert.equal(turnPhase('generating', steps), 'retry');
for (const status of ['stopped', 'failed', 'complete']) assert.equal(turnPhase(status, steps), status);

// Exercise the real stream projection methods, including first deltas that change
// grouping, long later thoughts, whitespace removal and a completed publication.
const thinkingThread = new ThreadViewModel({ id: 'thinking-thread', title: 'Thinking', updatedAt: 0,
  messages: [{ id: 'stream', role: 'assistant', content: '', error: '', status: 'generating', steps: [step('', [], '')] }] });
const streaming = thinkingThread.messages[0];
chat.threads = [thinkingThread];
const thoughtDelta = { threadId: 'thinking-thread', messageId: streaming.id, step: 0, reasoningContent: 'First thought' };
chat.project({ kind: 'stream', state, stream: [thoughtDelta] });
assert.equal(turnPhase(streaming.status, streaming.stepViews), 'thinking');
assert.equal(streaming.reasoningContent, 'First thought');
const retry = step();
retry.retries = [{ waiting: true, attempt: 1, delayMs: 1000 }];
chat.project({ kind: 'message', state, threadId: thoughtDelta.threadId,
  message: { id: streaming.id, role: 'assistant', content: '', error: '', status: 'generating', steps: [retry] } });
assert.equal(turnPhase(streaming.status, streaming.stepViews), 'retry');
chat.project({ kind: 'stream', state, stream: [thoughtDelta] });
assert.equal(turnPhase(streaming.status, streaming.stepViews), 'thinking');
assert.equal(streaming.timeline[0].items[0].tool, -1);
const thoughtTimeline = streaming.timeline;
const liveStepViews = streaming.stepViews;
for (let i = 0; i < 1000; i++) streaming.updateStream(0, undefined, undefined, 'First thought ' + i);
assert.equal(streaming.timeline, thoughtTimeline, 'Further thought deltas retain the derived timeline');
assert.equal(streaming.stepViews, liveStepViews, 'Further thought deltas leave the workflow header dependencies stable');
assert.equal(streaming.reasoningContent, 'First thought 999');
streaming.updateStream(0, 'Narration', 'Narration');
assert.equal(streaming.timeline.map(e => e.kind).join(','), 'process,text');
const narrationTimeline = streaming.timeline;
streaming.updateStream(0, 'Narration continued', 'Narration continued');
assert.equal(streaming.timeline, narrationTimeline);
streaming.updateStream(0, ' ', ' ');
assert.equal(streaming.timeline.map(e => e.kind).join(','), 'process');
streaming.updateStream(0, undefined, undefined, ' '); assert.equal(streaming.timeline.length, 0);
const publication = { ...tool('published', 'complete'), previewContent: '```tinybot-ui\n' + 'x'.repeat(30000),
  call: { id: 'published', function: { name: 'publish_preview', arguments: '{}' } }, output: '{"path":"view.html","title":"View"}' };
streaming.update({ id: 'stream', role: 'assistant', content: '', error: '', status: 'generating', steps: [step('', [publication])] });
assert.equal(streaming.timeline.map(e => e.kind).join(','), 'text,process', 'Publication creates a text entry without narration');
console.log('PASS actual message projection caches streaming structure and refreshes first text/thought, removals and publication');

const referenceTail = (text, max) => {
  const last = text.split('\n').map(line => line.trim()).filter(Boolean).at(-1) || '';
  return last.length > max ? '…' + last.slice(last.length - max) : last;
};
for (const text of ['\r\n \t\n', 'earlier\n    indented\r\n \t', 'left     right', ' spaces\u3000', '😀汉字\n😀 emoji',
  'past\n'.repeat(50_000) + 'current words', 'long '.repeat(70_000) + 'end']) {
  for (const limit of [0, 1, 4, 48, 160]) { assert.equal(thoughtTail(text, limit), referenceTail(text, limit)); }
}
console.log('PASS reasoning ticker returns the same tail for long lines, long multiline streams, indentation and Unicode whitespace');

// Exercise the actual compiled view methods, including stale keyed-group callbacks and live completion.
const source = path.join(root, 'views/MessageBubble.ets');
const emitted = path.resolve(__dirname, '../entry/build/default/cache/default/default@CompileArkTS/esmodule/debug/entry/src/main/ets/views/MessageBubble.ts');
assert.ok(fs.statSync(emitted).mtimeMs >= fs.statSync(source).mtimeMs, 'Build before testing');
const tree = ts.createSourceFile(emitted, fs.readFileSync(emitted, 'utf8'), ts.ScriptTarget.Latest, true);
const component = tree.statements.find(n => ts.isClassDeclaration(n) && n.name.text === 'MessageBubble');
const methods = ['aboutToAppear', 'workflowDuration', 'syncWorkflow', 'timeline', 'foldable', 'folded', 'entryVisible', 'traceState', 'workflowLabel', 'awaitingModel'];
const context = { exports: {}, ...load(path.join(root, 'model/ProcessPresentation')),
  t: text => text, stepDisplayContent: s => s.content, Motion: { standard: 'ease', medium: 220, fast: 160 } };
vm.runInNewContext(ts.transpileModule(`class Probe { ${component.members.filter(n => methods.includes(n.name?.getText(tree))).map(n => n.getText(tree)).join('\n')} } exports.Probe = Probe;`,
  { compilerOptions: { target: ts.ScriptTarget.ES2021 } }).outputText, context);
const messageData = { id: 'workflow', role: 'assistant', content: '', error: '', status: 'generating', steps: [step('', [tool('read')])] };
const message = new MessageViewModel(messageData);
const calls = [];
const probe = Object.assign(new context.exports.Probe(), { message, turnStatus: 'generating', workflowCollapsed: false,
  appearance: { effectStrength: 1 },
  getUIContext: () => ({ animateTo: (options, update) => { calls.push(options); update(); } }) });
const firstStep = new MessageViewModel({ ...messageData, steps: [step()] });
probe.message = firstStep;
assert.equal(probe.workflowLabel(), '等待模型响应');
assert.equal(probe.awaitingModel(), true);
const initialStepViews = firstStep.stepViews;
firstStep.updateStream(0, undefined, undefined, 'First thought');
assert.notEqual(firstStep.stepViews, initialStepViews, 'The first chunk invalidates ArkUI workflow bindings');
assert.equal(firstStep.stepViews[0], initialStepViews[0], 'The thought row keeps its observed step');
assert.equal(probe.workflowLabel(), '正在思考');
assert.equal(probe.awaitingModel(), false);
assert.equal(firstStep.timeline[0].items[0].tool, -1, 'The first chunk creates the live thinking row');
probe.message = message;
probe.aboutToAppear();
const capturedGroup = probe.timeline()[0];
messageData.steps[0].tools[0].status = 'complete';
messageData.steps.push(step('', [], 'Continue')); message.update(messageData);
assert.equal(probe.traceState(capturedGroup), 'active', 'Retained ForEach resolves live items');
messageData.steps[1].tools.push({ ...tool('preview', 'complete'), call: { id: 'preview', function: { name: 'publish_data_view', arguments: '{}' } } });
messageData.steps.push(step('Final answer'));
messageData.status = 'complete'; message.update(messageData); probe.turnStatus = 'complete'; probe.syncWorkflow();
assert.equal(probe.folded(), true); assert.equal(calls[0].duration, 220);
probe.desktop = true;
assert.equal(probe.workflowDuration(), 160);
probe.appearance.effectStrength = 0;
assert.equal(probe.workflowDuration(), 0);
assert.equal(probe.entryVisible(capturedGroup, 0, probe.timeline().length), true, 'Published preview survives folding even in a retained group');
message.processOpen = true;
assert.equal(probe.folded(), false, 'Explicit reading survives completion');
probe.workflowCollapsed = true; message.status = probe.turnStatus = 'failed'; probe.syncWorkflow();
assert.equal(probe.folded(), false, 'Errors reopen a manually collapsed live trace');
probe.turnStatus = 'complete'; probe.aboutToAppear(); assert.equal(probe.settled, true, 'History initializes settled');
console.log('PASS turn workflow: actual phases, parallel tools, retry/stop/failure, retained groups, persistent preview, animated completion and manual reading');

// Opening the turn reveals sibling thought/tool rows, without another group toggle.
const processComponent = tree.statements.find(n => ts.isClassDeclaration(n) && n.name.text === 'ProcessGroup');
const processMethods = ['items', 'toolAt', 'richTools', 'thinkingNow', 'initialRender'];
let serial = 0, activeView, activeElement;
class RenderView {
  constructor() { this.effects = new Map(); this.branches = new Map(); this.lists = new Map(); this.texts = new Map(); this.rows = new Map(); this.children = new Map(); }
  observeComponentCreation2(fn) { const id = ++serial; this.effects.set(id, fn); activeView = this; activeElement = id; fn(id, true); }
  ifElseBranchUpdateFunction(branch, create) {
    const id = activeElement;
    if (this.branches.get(id) !== branch) { this.branches.set(id, branch); create(); }
  }
  forEachUpdateFunction(id, items, create, key) {
    const previous = this.lists.get(id) || new Set(), next = new Set();
    items.forEach(item => { const identity = key(item); next.add(identity); if (!previous.has(identity)) create(item); });
    this.lists.set(id, next);
  }
  updateStateVarsOfChildByElmtId(id, params) { Object.assign(this.children.get(id), params); }
  flush() { for (const [id, fn] of [...this.effects]) { activeView = this; activeElement = id; fn(id, false); } }
  static create(child) { child.parent.children.set(child.id, child); }
}
class Child {
  constructor(parent, params, _storage, id) { this.parent = parent; this.id = id; Object.assign(this, params); }
}
class ToolRow extends Child {}
class RichToolResult extends Child {}
class ThinkingDisclosure extends Child {}
const noUi = new Proxy({}, { get: () => () => {} });
const textUi = new Proxy({}, { get: (_target, name) => value => {
  const node = activeView.texts.get(activeElement) || {}; node[name] = value; activeView.texts.set(activeElement, node);
} });
Object.assign(context, { RenderView, ViewPU: RenderView, ToolRow, RichToolResult, ThinkingDisclosure, Column: noUi, ForEach: noUi, If: noUi,
  Text: textUi, HorizontalAlign: {}, CopyOptions: {}, Space: { xs: 4, sm: 8 }, t: text => text });
vm.runInNewContext(ts.transpileModule(`class ProcessProbe extends RenderView {
  ${processComponent.members.filter(n => processMethods.includes(n.name?.getText(tree))).map(n => n.getText(tree)).join('\n')}
} exports.ProcessProbe = ProcessProbe;`, { compilerOptions: { target: ts.ScriptTarget.ES2021 } }).outputText, context);
const { DisclosureStore } = load(path.join(root, 'viewmodel/DisclosureState'));
const processData = { id: 'turn', role: 'assistant', content: '', error: '', status: 'generating', steps: [step('', [tool('one')], '思'.repeat(5100))] };
const processMessage = new MessageViewModel(processData);
function mountProcess(richOnly = false) {
  const view = Object.assign(new context.exports.ProcessProbe(), { message: processMessage, richOnly,
    groupKey: buildTimeline(processMessage.stepViews)[0].key, appearance: {}, onInspect() {} });
  view.initialRender(); return view;
}
const processView = mountProcess();
const firstThought = [...processView.children.values()].find(child => child instanceof ThinkingDisclosure);
assert.equal(firstThought.disclosure.open, false, 'Thought starts folded, like a tool row');
assert.equal(processView.texts.size, 0, 'No intermediate process group heading');
const firstTool = [...processView.children.values()].find(child => child instanceof ToolRow);
assert.equal(firstTool.execution.call.id, 'one', 'Tool row is visible without a group click');
assert.equal(firstTool.disclosure.open, false);
assert.ok(!fs.readFileSync(emitted, 'utf8').includes('StepUsage'), 'Speed appears only in the turn footer');
firstThought.disclosure.open = true; firstThought.disclosure.limit = 8000;
processData.steps[0] = step('', [{ ...tool('one', 'complete'), output: 'latest' }, tool('two', 'failed')], '最新思考');
processData.steps.push(step('', [], '下一步思考')); processMessage.update(processData);
processView.flush();
assert.equal(firstThought.step.reasoningContent, '最新思考');
assert.equal(firstThought.disclosure.open, true, 'Live updates preserve an explicitly opened thought');
assert.equal([...processView.children.values()].find(child => child instanceof ToolRow && child.execution.call.id === 'one'), firstTool);
assert.equal(firstTool.execution.output, 'latest');
assert.equal([...processView.children.values()].filter(child => child instanceof ToolRow).length, 2);
const nextThought = [...processView.children.values()].find(child => child instanceof ThinkingDisclosure && child.identity === 'turn-1');
assert.equal(nextThought.step.reasoningContent, '下一步思考'); assert.equal(nextThought.disclosure.open, false);
assert.equal(nextThought.streaming, true); assert.equal(firstThought.streaming, false);
const preview = tool('preview', 'complete'); preview.call.function.name = 'publish_data_view';
processData.steps[1].tools.push(preview); processMessage.update(processData);
const foldedView = mountProcess(true);
assert.equal(foldedView.texts.size, 0, 'Folding hides all ordinary process text');
assert.equal([...foldedView.children.values()].filter(child => child instanceof ToolRow).length, 0);
assert.equal([...foldedView.children.values()].filter(child => child instanceof ThinkingDisclosure).length, 0);
assert.equal([...foldedView.children.values()].filter(child => child instanceof RichToolResult).length, 1,
  'Published content remains available while the process is folded');
const nestedChart = tool('nested-chart', 'complete'); nestedChart.call.function.name = 'publish_data_view';
const outer = tool('nested-workflow', 'failed'); outer.call.function.name = 'orchestrate'; outer.children = [nestedChart];
processData.steps[1].tools = [outer]; processMessage.update(processData);
const foldedNested = mountProcess(true);
const richNested = [...foldedNested.children.values()].filter(child => child instanceof RichToolResult);
assert.equal(richNested.length, 1, 'Committed child chart survives a folded failed orchestration');
assert.equal(richNested[0].toolName, 'publish_data_view');
assert.equal(richNested[0].callId, 'nested-chart');

// The actual thought component handles its own compact toggle and bounded body.
const thoughtSource = path.join(root, 'views/ThinkingDisclosure.ets');
const thoughtEmitted = emitted.replace(/MessageBubble\.ts$/, 'ThinkingDisclosure.ts');
assert.ok(fs.statSync(thoughtEmitted).mtimeMs >= fs.statSync(thoughtSource).mtimeMs, 'Build thought component before testing');
const thoughtText = fs.readFileSync(thoughtEmitted, 'utf8');
assert.match(thoughtText, /this\.step\.reasoningContent/, 'The thought line observes the step reasoning directly');
assert.match(thoughtText, /scrollEdge\(Edge\.End\)/, 'The live thought line advances to its newest words');
assert.match(thoughtText, /ScrollDirection\.Horizontal/, 'The live thought line scrolls inside one row');
const thoughtTree = ts.createSourceFile(thoughtEmitted, thoughtText, ts.ScriptTarget.Latest, true);
const thoughtComponent = thoughtTree.statements.find(n => ts.isClassDeclaration(n) && n.name.text === 'ThinkingDisclosure');
const rowUi = new Proxy({}, { get: (_target, name) => value => {
  const node = activeView.rows.get(activeElement) || {}; node[name] = value; activeView.rows.set(activeElement, node);
} });
const transition = { combine() { return this; }, animation() { return this; } };
const themeSource = fs.readFileSync(path.join(root, 'common/Theme.ets'), 'utf8');
const processRowHeight = Number(themeSource.match(/export const PROCESS_ROW_HEIGHT: number = (\d+);/)[1]);
Object.assign(context, { Row: rowUi, Blank: noUi, Stack: noUi, SymbolGlyph: noUi, Chevron: Child, __Common__: noUi,
  TextOverflow: {}, Alignment: {},
  Context: noUi, ThinkingLine: class extends Child {}, TransitionEffect: { OPACITY: transition, translate() {} },
  PROCESS_ROW_HEIGHT: processRowHeight });
const thoughtMethods = ['initialRender', 'lineText', 'scrollLineEnd'].map(name =>
  thoughtComponent.members.find(n => n.name?.getText(thoughtTree) === name).getText(thoughtTree)).join('\n');
vm.runInNewContext(ts.transpileModule(`class ThoughtProbe extends RenderView {
  ${thoughtMethods}
} exports.ThoughtProbe = ThoughtProbe;`, { compilerOptions: { target: ts.ScriptTarget.ES2021 } }).outputText, context);
const thoughtDisclosure = new DisclosureStore().get('thought');
function mountThought() {
  const view = Object.assign(new context.exports.ThoughtProbe(), { step: { reasoningContent: '思'.repeat(5100) },
    identity: 'thought', streaming: false,
    disclosure: thoughtDisclosure, appearance: {}, onInspect() {}, getUIContext: () => ({ animateTo: (_options, update) => update() }) });
  view.initialRender(); return view;
}
const thoughtView = mountThought();
const thoughtBody = () => [...thoughtView.texts.values()].find(node => node.id === 'thinking-content-thought');
const thoughtToggle = [...thoughtView.rows.values()].find(node => node.id === 'thinking-toggle-thought');
assert.equal(thoughtToggle.height, 38); assert.equal(thoughtBody(), undefined);
thoughtToggle.onClick(); thoughtView.flush();
assert.equal(thoughtDisclosure.open, true); assert.equal(thoughtBody().create.length, 4000);
[...thoughtView.texts.values()].find(node => node.id === 'thinking-more-thought').onClick(); thoughtView.flush();
assert.equal(thoughtBody().create.length, 5100);
thoughtView.step.reasoningContent = '更新后的思考'; thoughtView.flush(); assert.equal(thoughtBody().create, '更新后的思考');
thoughtToggle.onClick(); thoughtView.flush(); assert.equal(thoughtDisclosure.open, false);
assert.ok(![...mountThought().texts.values()].some(node => node.id === 'thinking-content-thought'), 'Remount preserves explicit collapse');
thoughtToggle.onClick(); assert.equal(thoughtDisclosure.limit, 8000, 'Reopening retains the reading limit');
assert.ok([...mountThought().texts.values()].some(node => node.id === 'thinking-content-thought'), 'Remount preserves explicit expansion');
console.log('PASS process rows: sibling collapsed thought/tools, compact thought toggle/continuation, retained live rows, later steps and persistent results');

// Render the shared footer as model requests complete during a turn.
const usageEmitted = emitted.replace(/MessageBubble\.ts$/, 'MessageUsage.ts');
const usageSource = path.join(root, 'views/MessageUsage.ets');
assert.ok(fs.statSync(usageEmitted).mtimeMs >= fs.statSync(usageSource).mtimeMs, 'Rebuild usage footer');
const usageTree = ts.createSourceFile(usageEmitted, fs.readFileSync(usageEmitted, 'utf8'), ts.ScriptTarget.Latest, true);
const usageComponent = usageTree.statements.find(n => ts.isClassDeclaration(n) && n.name.text === 'MessageUsage');
Object.assign(context, load(path.join(root, 'model/MessageUsage')), {
  Flex: noUi, Button: noUi, FlexWrap: {}, ItemAlign: {}, ButtonType: {}, Color: {}, TextAlign: {}, VerticalAlign: {},
  LengthMetrics: { vp: value => value }, Radius: {}, Motion: {}, compactNumber: String,
  t: (text, args = []) => text.replace(/\{(\d+)\}/g, (_match, index) => String(args[index]))
});
const usageMethods = ['usage', 'rate', 'summary', 'tokens', 'speed', 'metric', 'detail', 'initialRender'];
vm.runInNewContext(ts.transpileModule('class UsageProbe extends RenderView { ' +
  usageComponent.members.filter(n => usageMethods.includes(n.name?.getText(usageTree))).map(n => n.getText(usageTree)).join('\n') +
  ' } exports.UsageProbe = UsageProbe;', { compilerOptions: { target: ts.ScriptTarget.ES2021 } }).outputText, context);
const usageData = { id: 'speed', role: 'assistant', status: 'generating', content: '', error: '', steps: [step('Answer')] };
const usageMessage = new MessageViewModel(usageData);
const usageView = Object.assign(new context.exports.UsageProbe(), { message: usageMessage, appearance: {} });
usageView.initialRender(); assert.equal(usageView.texts.size, 0, 'No invented speed during the first request');
const record = { status: 'complete', firstTokenMs: 1000, durationMs: 4000, tokens: { input: 10, output: 60 } };
usageData.steps[0].usage = record; usageMessage.update(usageData); usageView.flush();
assert.ok([...usageView.texts.values()].some(node => node.create === '20.0 tok/s'));
assert.match(usageView.summary(), /输出速度 20.0 tok\/s/);
usageData.steps.push(step('Next')); usageMessage.update(usageData); usageView.flush();
assert.equal(usageView.speed(), '20.0 tok/s');
usageData.steps[1].usage = { ...record, tokens: { input: 20, output: 120 } };
usageMessage.update(usageData); usageView.flush();
assert.equal(usageView.speed(), '40.0 tok/s');
assert.ok([...usageView.texts.values()].some(node => node.create === '40.0 tok/s'));
for (const value of ['8.0s', '输入 30', '输出 180', '缓存命中 未报告']) {
  assert.ok([...usageView.texts.values()].some(node => node.create === value), 'Rendered cumulative metric refreshes: ' + value);
}
assert.match(usageView.summary(), /模型用时 8.0s.*输出速度 40.0 tok\/s.*输入 30.*输出 180/);
assert.ok(![...usageView.texts.values()].some(node => String(node.create).includes('模型用时')), 'Elapsed time stays compact; the accessible summary names it');
usageMessage.usageOpen = true; usageView.flush();
assert.ok([...usageView.texts.values()].some(node => node.create === '输出速度'), 'Expanded details retain full labels');
usageData.steps.push({ ...step('Final'), usage: { ...record, tokens: { input: 5, output: 30 } } });
usageMessage.update(usageData); usageView.flush();
assert.equal([...usageView.texts.values()].filter(node => node.create === '10.0 tok/s').length, 2,
  'Both the retained footer and already-open details refresh on the next response');
assert.ok(![...usageView.texts.values()].some(node => node.create === '40.0 tok/s'));
console.log('PASS shared usage footer: latest per-request speed refreshes while cumulative time/tokens and accessible details remain available');

// Tool rows actually connect their execution state to the shared motion component.
const toolComponent = tree.statements.find(n => ts.isClassDeclaration(n) && n.name.text === 'ToolRow');
const toolMethods = ['aboutToAppear', 'statusChanged', 'name', 'stat', 'initialRender'];
class MotionLine extends Child {}
Object.assign(context, { ThinkingLine: MotionLine, LoadingProgress: noUi, activeTool: execution => ['pending', 'running'].includes(execution.status),
  toolTitle: name => name, toolDetail: () => '', toolStat: () => '', toolStatusLabel: status => status, toolIcon: () => ({ id: 'tool-icon' }),
  t: (text, args = []) => text.replace(/\{(\d+)\}/g, (_match, index) => String(args[index])) });
vm.runInNewContext(ts.transpileModule(`class ToolProbe extends RenderView {
  ${toolComponent.members.filter(n => toolMethods.includes(n.name?.getText(tree))).map(n => n.getText(tree)).join('\n')}
} exports.ToolProbe = ToolProbe;`, { compilerOptions: { target: ts.ScriptTarget.ES2021 } }).outputText, context);
const toolView = Object.assign(new context.exports.ToolProbe(), { execution: tool('animated'), appearance: {},
  disclosure: new DisclosureStore().get('tool'), glyphShift: 0, glyphOpacity: 1,
  getUIContext: () => ({ animateTo: (_options, update) => update() }) });
toolView.aboutToAppear(); toolView.initialRender();
const toolToggle = [...toolView.rows.values()].find(node => node.id === 'tool-animated');
assert.equal(toolToggle.height, thoughtToggle.height, 'Thoughts and tool calls share a row height');
const toolLine = [...toolView.children.values()].find(child => child instanceof MotionLine);
assert.equal(toolLine.working, true); assert.equal(toolLine.label, '正在read_file');
toolView.execution.status = 'complete'; toolView.statusChanged(); toolView.flush();
assert.equal(toolLine.working, false); assert.equal(toolLine.label, 'read_file');
assert.notEqual(toolLine.icon.id, 'tool-icon', 'Completed tool uses a completion mark');
toolView.execution.status = 'failed'; toolView.statusChanged(); toolView.flush();
assert.equal(toolLine.danger, true); assert.equal(toolLine.working, false);
toolView.execution.status = 'pending'; toolView.statusChanged(); toolView.flush();
assert.equal(toolLine.danger, false); assert.equal(toolLine.working, true);
assert.equal([...toolView.children.values()].find(child => child instanceof MotionLine), toolLine, 'Status updates retain the motion component');
console.log('PASS actual tool row motion: live title, completion mark, failure warning, pending state and retained component');
