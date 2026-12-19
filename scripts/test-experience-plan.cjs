const assert = require('node:assert/strict');
const { createEtsLoader } = require('./arkts-test.cjs');
let data = {}, fail = false, version = '1.4.0';
const store = {
  getSync: (key, fallback) => data[key] ?? fallback,
  getAllSync: () => ({ ...data }), clearSync: () => { data = {}; }, deleteSync: key => { delete data[key]; },
  putSync: (key, value) => { data[key] = value; },
  flushSync() { if (fail) throw Error('disk full'); }
};
const load = createEtsLoader({
  decorators: true, globals: { console, setTimeout, clearTimeout },
  kits: {
    '@kit.ArkTS': { util: { generateRandomUUID: require('node:crypto').randomUUID } },
    '@kit.ArkData': { preferences: { getPreferencesSync: () => store } },
    '@kit.AbilityKit': { bundleManager: { BundleFlag: {}, getBundleInfoForSelfSync: () => ({ versionName: version }) } },
    '@kit.AppGalleryKit': {}
  },
  transform: (file, source) => source.replace('import lazy ', 'import ')
});
const { ExperiencePlan } = load('services/ExperiencePlan');
const { exampleReport, buildReport, measureTurn } = load('model/ExperienceReport');
const events = [];
const open = () => { const plan = new ExperiencePlan(event => events.push(event)); plan.initialize({}); return plan; };
const tool = (name, status) => ({ call: { function: { name, arguments: 'SECRET' } }, status, output: 'SECRET' });
const turn = { content: 'SECRET', steps: [{
  usage: { model: 'test/model-a', alias: 'SECRET', tokens: { input: 100, output: 10 }, firstTokenMs: 20 },
  tools: [tool('read_file','failed'),tool('read_file','complete'),tool('SECRET','complete')]
}] };
let plan = open();
assert.equal(plan.enabled, false);
assert.equal(plan.pending, true);
assert.equal(plan.begin(), undefined);
assert.equal(data.plan, undefined);
plan.decide(false);
plan = open();
assert.equal(plan.pending, false);
assert.equal(plan.begin(), undefined);
fail = true;
assert.throws(() => plan.decide(true), /disk full/);
assert.deepEqual(data, { plan: 'off' });
assert.equal(plan.enabled, false);
fail = false;
plan.decide(true);
const durations = new Map([[turn.steps[0].tools[0], 15], [turn.steps[0].tools[1], 0]]);
plan.begin()('complete', turn, undefined, { model: 'default-model', durations });
assert.deepEqual(data, {plan:'local-memory-v4'});
assert.equal(open().enabled,true);
assert.equal(JSON.parse(open().exportText()).turns.length,0);
assert.equal(events.length,1);
assert.ok(!JSON.stringify(events).includes('SECRET'));
const report = JSON.parse(plan.exportText());
assert.deepEqual(Object.keys(report), Object.keys(exampleReport()));
assert.equal(report.tools.other.complete, 1);
assert.equal(report.tools.read_file.failed, 1);
assert.equal(report.tools.read_file.completedAfterFailure, 0);
assert.equal(report.inputTokens, 100);
assert.equal(report.firstTokenMs, 20);
assert.equal(report.toolErrors.UNKNOWN_ERROR, 1);
assert.equal(report.turns[0].steps[0].calls[2].name, 'other');
assert.deepEqual(report.turns[0].steps[0].calls.map(c => c.durationMs), [15, 0, undefined]);
assert.equal(report.modelTools[0].model, 'test/model-a');
assert.equal(report.modelTools[0].meanDurationMs, 7.5);
assert.equal(report.modelTools[0].timedCalls, 2);
assert.equal(report.modelTools[0].failureRate, 0.5);
assert.equal(report.modelTools[0].errors.UNKNOWN_ERROR, 1);
assert.equal(report.modelTools[1].meanDurationMs, undefined);
const bad = tool('edit_file','failed');
bad.call.function.arguments = JSON.stringify({path:'SECRET.txt'});
const repaired = tool('edit_file','complete');
repaired.call.function.arguments = bad.call.function.arguments;
bad.output = JSON.stringify({ code:'FS_STALE_VERSION', details:'SECRET' });
const { DetailedError } = load('model/DetailedError');
plan.begin()('failed', {steps:[
  {tools:[bad], retries:[{code:'http_503'},{code:'SECRET'}]},
  {tools:[tool('read_file','complete')]},
  {tools:[repaired]}
]}, new DetailedError('SECRET',{httpStatus:429}), { model: 'model-b', durations: new Map() });
const two = JSON.parse(plan.exportText());
assert.equal(two.turns.length, 2);
assert.deepEqual(two.modelTools.filter(g => g.tool === 'read_file').map(g => [g.model, g.failureRate]), [['test/model-a', 0.5], ['model-b', 0]]);
assert.equal(two.turnErrors.http_429, 1);
assert.equal(two.requestErrors.http_503, 1);
assert.equal(two.requestErrors.UNKNOWN_ERROR, 1);
assert.equal(two.toolErrors.FS_STALE_VERSION, 1);
assert.equal(two.tools.edit_file.completedAfterFailure, 1);
assert.ok(!JSON.stringify(data).includes('SECRET'));
assert.equal(two.turns[1].steps[0].calls[0].resourceId,two.turns[1].steps[2].calls[0].resourceId);
assert.ok(!JSON.stringify(two).includes('SECRET'));
for(let i=0;i<199;i++) plan.begin()('stopped',{steps:[]});
const recent=JSON.parse(plan.exportText());
assert.equal(recent.turns.length,200);
assert.equal(recent.turns[0].status,'failed');
assert.equal(recent.complete,0);
assert.deepEqual(data,{plan:'local-memory-v4'});
const finish = plan.begin();
plan.decide(false);
assert.deepEqual(data, { plan: 'off' });
assert.throws(() => plan.exportText());
plan.decide(true);
finish('complete', turn);
assert.equal(JSON.parse(plan.exportText()).steps, 0);
const interrupted = plan.begin();
plan.suspend();
assert.equal(plan.begin(), undefined);
plan.initialize({});
interrupted('complete', turn);
assert.equal(JSON.parse(plan.exportText()).steps, 0);
plan.begin()('stopped', turn);
assert.equal(JSON.parse(plan.exportText()).stopped, 1);
version = '1.4.1';
plan = open();
plan.begin()('failed', turn);
assert.equal(JSON.parse(plan.exportText()).stopped, 0);
assert.equal(JSON.parse(plan.exportText()).failed, 1);
console.log('Experience plan consent, persistence, revocation and report checks passed.');

// Run the page's actual invitation gates and dialog actions with a fake window.
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const { compileModule } = require('./arkts-test.cjs');
const source = name => fs.readFileSync(path.join(__dirname, '../entry/src/main/ets/' + name + '.ets'), 'utf8');
const index = source('pages/Index'), dialog = source('views/ExperienceDialog');
const methods = index.slice(index.indexOf('  private offerExperience('), index.indexOf('  private onboardingPreferences('));
const choose = dialog.slice(dialog.indexOf('  private choose('), dialog.indexOf('  private async source('));
const ui = {}, dialogs = [];
class Controller {
  constructor(options) { this.options = options; }
  open() { dialogs.push(this); }
  close() { this.options.onDidDisappear(); }
}
const env = {
  exports: ui, CustomDialogController: Controller, ExperienceDialog: props => props, DialogAlignment: { Center: 0 },
  WorkbenchLayout: { dialogWidth: () => 0 }, ShareInbox: { peek: () => false },
  announcements: { loading: false, pending: () => null }, experiencePlan: plan, t: k => k
};
vm.runInNewContext(compileModule('export class Page { ' + methods + ' } export class Dialog { ' + choose + ' }'), env);
for (const join of [false, true]) {
  data = {};
  env.experiencePlan = open();
  const page = Object.assign(new ui.Page(), {
    appearance: {}, privacy: { allowed: false }, foreground: true, onboardingChecked: true,
    app: { ready: true, canNavigate: true, draft: '', active: { id: '1', attachments: [], references: [], pendingInputs: [] } },
    approval: {}, paths: { size: () => 0 }, detailTabs: [], chatVisible: true
  });
  dialogs.length = 0;
  page.offerAnnouncement();
  assert.equal(dialogs.length, 0);
  page.privacy.allowed = true;
  env.announcements.loading = true;
  page.offerAnnouncement();
  assert.equal(dialogs.length, 0);
  env.announcements.loading = false;
  page.offerAnnouncement();
  page.offerAnnouncement();
  assert.equal(dialogs.length, 1);
  assert.equal(data.plan, undefined);
  dialogs[0].options.onDidAppear();
  assert.equal(open().pending, false);
  assert.equal(open().enabled, false);
  Object.assign(new ui.Dialog(), { controller: dialogs[0] }).choose(join);
  env.experiencePlan = open();
  assert.equal(env.experiencePlan.enabled, join);
  page.offerAnnouncement();
  assert.equal(dialogs.length, 1);
}
console.log('Experience dialog gating, one-time offer and confirmation passed.');

data = { plan: JSON.stringify(exampleReport()) };
const corrupt = open();
assert.equal(corrupt.enabled, false);
assert.equal(corrupt.begin(), undefined);
assert.match(corrupt.error, /consent/);

data = {plan:'joined:' + JSON.stringify(exampleReport())};
const oldConsent = open();
assert.equal(oldConsent.enabled, false);
assert.equal(oldConsent.pending, true);
assert.equal(oldConsent.begin(), undefined);
assert.deepEqual(data, {});

data = { plan: 'turns-v3:' + version, total: 1 };
const renewed = open();
assert.equal(renewed.pending, true);
assert.equal(renewed.enabled, false);
assert.deepEqual(data, {});

const { captureTurn, RunTrace } = load('model/ExperienceMetrics');
const { defaultConfig } = load('model/Conversation');
const input = {
  config: {...defaultConfig(), customSystemPrompt:'SECRET', providerId:'SECRET-provider'},
  user: {content:'SECRET', attachments:[{name:'SECRET.xlsx', size:1500000, mime:'anything'}]},
  profile:{protocol:'responses',baseUrl:'SECRET'}, source:'conversation', depth:2, project:true, revision:'edit',
  skill:'SECRET', extensions:{webEnabled:true, skills:[{name:'SECRET', enabled:true}]},
  autoMemory:true, readOnly:false, agentMode:'full', approvalMode:'ask', mcpServerCount:1
};
const snapshot = captureTurn(input);
assert.equal(snapshot.task.selectedSkill,'custom');
assert.equal(snapshot.task.attachmentTypes[0],'spreadsheet');
assert.equal(snapshot.task.attachmentSizeBucket,'1-10MiB');
assert.equal(snapshot.harness.customSkillCount,1);
assert.equal(snapshot.harness.providerType,'custom');
assert.equal(snapshot.harness.approvalMode,'ask');
assert.equal(snapshot.harness.customSystemPrompt,true);
assert.ok(!JSON.stringify(snapshot).includes('SECRET'));
const receipt = (name,args,output,status='complete') => ({
  call:{function:{name,arguments:JSON.stringify(args)}},output:JSON.stringify(output),status
});
const fileA = receipt('read_file',{path:'SECRET_A'},{code:'NOT_FOUND'},'failed');
const fileB = receipt('read_file',{path:'SECRET_B'},{content:'SECRET'});
const read = receipt('read_skill',{name:'SECRET',path:'SECRET'},{content:'SECRET'});
const partial = receipt('read_file',{path:'SECRET_A'},{truncated:true,conclusion:{status:'partial'}});
const parent = receipt('orchestrate',{},{}); parent.children = [fileB, read];
const steps = [{tools:[fileA]}, {tools:[parent]}, {tools:[partial]}, {tools:[fileB]}];
const trace = new RunTrace();
trace.attempts.set(steps[0], [
  {status:'failed',durationMs:200}, {status:'complete',durationMs:300,tokens:{input:500,output:10,cached:400}}
]);
const metric = measureTurn('complete',500,{steps},undefined,{trace, snapshot, durations:new Map()});
const summary = buildReport('v',[metric]);
assert.equal(summary.inputTokens,500);
assert.equal(summary.cachedTokens,400);
assert.equal(summary.skills.custom.references,1);
assert.equal(summary.tools.read_file.completedAfterFailure,0);
assert.equal(summary.tools.read_file.partial,1);
assert.equal(summary.tools.read_file.identicalResults,1);
assert.equal(summary.tools.read_file.firstCallFailures,1);
assert.equal(metric.steps[1].calls[1].parentCallIndex,metric.steps[1].calls[0].callIndex);
assert.equal(metric.steps[2].calls[0].truncated,true);
assert.ok(!JSON.stringify(summary).includes('SECRET'));
const protocols = buildReport('v', [metric, {...metric, harness:{...metric.harness, protocol:'chat-completions'}}]);
assert.deepEqual(Array.from(protocols.modelTools.filter(g => g.tool === 'read_file'), g => g.protocol),
  ['responses','chat-completions']);
console.log('PASS in-turn equality, separate resources, child calls, partial results, skill privacy and request usage.');

async function runtimeTiming() {
  renewed.decide(true);
  const { AgentRuntime } = load('services/AgentRuntime');
  const config = load('model/Conversation').defaultConfig();
  config.model = 'runtime-test';
  const calls = ['slow','fast'].map(id => ({id, type:'function', function:{name:'read_file', arguments:'{}'}}));
  let round = 0;
  const provider = { bind: () => ({ stream: async () => round++ === 0 ?
    {content:'', toolCalls:calls} : {content:'done', toolCalls:[]} }) };
  const runtime = new AgentRuntime(provider, {}, {beginRun: () => renewed.begin(), recordTool() {}});
  const tools = {
    definitions: () => [{type:'function',function:{name:'read_file',description:'Read',parameters:{type:'object',properties:{},required:[]}}}],
    async execute(call) {
      if (call.id === 'slow') await new Promise(resolve => setTimeout(resolve, 30));
      return '{}';
    }
  };
  const run = await runtime.run({config, tools, snapshot: () => captureTurn(input), answerId:'SECRET-original', sessionId:'test', messages:[{role:'user',content:'SECRET'}]},
    {prepare:async()=>{}, checkpoint:async()=>{}});
  assert.equal(run.status,'complete',run.error);
  const report = JSON.parse(renewed.exportText());
  const step = report.turns[0].steps[0];
  assert.equal(step.model, 'runtime-test');
  assert.equal(report.modelTools[0].timedCalls,2);
  assert.ok(step.calls[0].durationMs > step.calls[1].durationMs);
  assert.ok(!renewed.exportText().includes('SECRET'));
  assert.equal(renewed.feedback('SECRET-original'), '');
  const first = events.at(-1);
  assert.equal(first.turn.revision, 1);
  assert.equal(first.turn.steps[0].context.availableTools,1);
  assert.equal(first.turn.steps[0].calls[0].batchIndex,first.turn.steps[0].calls[1].batchIndex);
  assert.ok(first.turn.steps[0].context.parts.definitions > 0);
  renewed.rate('SECRET-original', 'good');
  renewed.action('SECRET-original','copied');
  assert.equal(first.turn.feedback, undefined);
  assert.equal(events.at(-1).turn.turnId, first.turn.turnId);
  assert.equal(events.at(-1).turn.revision,3);
  assert.equal(events.at(-1).turn.behavior.copied,1);
  assert.equal(events.at(-1).turn.feedback,'good');
  assert.ok(!JSON.stringify(events).includes('SECRET'));
  renewed.begin()('complete', {steps:[]}, undefined, {answerId:'SECRET-regenerated'});
  renewed.rate('SECRET-regenerated', 'bad');
  const restored = renewed;
  const rated = JSON.parse(restored.exportText());
  assert.equal(rated.goodResponses, 1);
  assert.equal(rated.badResponses, 1);
  assert.deepEqual(rated.turns.map(t => t.feedback), ['good','bad']);
  assert.ok(!restored.exportText().includes('SECRET'));
  assert.equal(open().feedback('SECRET-original'), undefined);
  assert.equal(restored.feedback('SECRET-original'), 'good');
  restored.rate('SECRET-original', 'bad');
  assert.equal(JSON.parse(restored.exportText()).badResponses, 2);
  restored.rate('SECRET-original', 'bad');
  assert.equal(restored.feedback('SECRET-original'), '');
  assert.equal(JSON.parse(restored.exportText()).turns[0].feedback, undefined);
  for (let i=0;i<199;i++) restored.begin()('complete',{steps:[]},undefined,{answerId:'answer-'+i});
  assert.equal(restored.feedback('SECRET-original'), undefined);
  assert.equal(restored.feedback('SECRET-regenerated'), 'bad');
  assert.throws(() => restored.rate('SECRET-original','good'));
  restored.decide(false);
  assert.equal(restored.feedback('SECRET-regenerated'), undefined);
  assert.deepEqual(data,{plan:'off'});
  console.log('PASS in-memory feedback, edit, undo, reply isolation, event revisions, retention and opt-out.');
  const failedRequest = {bind: () => ({async stream(messages, definitions, signal, onText, options) {
    options.onUsage?.({status:'failed', durationMs:412, id:'SECRET', origin:{threadTitle:'SECRET'}});
    throw new DetailedError('SECRET',{httpStatus:401});
  }})};
  const errorRuntime = new AgentRuntime(failedRequest, {}, {beginRun: () => restored.begin(), recordTool() {}});
  const request = {config, tools, sessionId:'SECRET', messages:[{role:'user',content:'SECRET'}],
    snapshot: () => captureTurn(input)};
  const hooks = {prepare:async()=>{}, checkpoint:async()=>{}};
  let captured = false;
  const before = events.length;
  await errorRuntime.run({...request, snapshot: () => {captured = true; return captureTurn(input);}}, hooks);
  assert.equal(captured, false);
  assert.equal(events.length, before);
  restored.decide(true);
  await errorRuntime.run(request, hooks);
  const failure = JSON.parse(restored.exportText());
  assert.equal(failure.requestErrors.http_401, 1);
  assert.equal(failure.turnErrors.http_401, 1);
  assert.equal(failure.turns[0].steps[0].attempts[0].durationMs, 412);
  assert.ok(!JSON.stringify(events.at(-1)).includes('SECRET'));
  restored.decide(false);
  console.log('PASS disabled snapshot gating and final request failure accounting.');
  const { ToolApproval } = load('services/ToolApproval');
  const { Cancellation } = load('services/Cancellation');
  const { executeToolBatch } = load('services/ToolExecution');
  const approval = new ToolApproval();
  const trace = new RunTrace(), durations = new Map();
  const executions = calls.map(call => ({call,status:'pending',output:''}));
  const stepWithApprovals = {tools:executions};
  const gated = {async execute(call, signal) {
    const wait = approval.request('SECRET','SECRET',signal);
    setTimeout(() => approval.respond(call.id === 'slow'), 15);
    await wait;
    return '{}';
  }};
  await executeToolBatch(stepWithApprovals,0,gated,[],new Cancellation(),{
    trace, toolDurations:durations, checkpoint:async()=>{}, event:()=>{}
  },'sequential');
  const timed = measureTurn('complete',100,{steps:[stepWithApprovals]},undefined,{trace,durations}).steps[0].calls;
  assert.equal(timed[0].approvals[0],'approved');
  assert.equal(timed[1].approvals[0],'denied');
  assert.equal(timed[1].error,'USER_DENIED');
  assert.notEqual(timed[0].batchIndex,timed[1].batchIndex);
  assert.ok(timed.every(call=>call.durationMs >= call.approvalWaitMs && call.approvalWaitMs>0));
  assert.ok(timed.every(call=>call.executionMs===call.durationMs-call.approvalWaitMs));
  console.log('PASS per-call approvals, denials and timing separation.');
  console.log('PASS per-call timing for parallel calls to the same tool without provider usage.');
}
async function deliveryChecks() {
  const tick = () => new Promise(resolve => setImmediate(resolve));
  const sent = [];
  const send = async (body, key) => {
    sent.push({body, key});
    return {status: 200};
  };
  data = {plan:'local-memory-v4'};
  const plan = new ExperiencePlan();
  plan.initialize({},send);
  const metrics = {snapshot,durations,model:'model-a',answerId:'SECRET'};
  plan.begin()('complete',turn,undefined,metrics);
  const startedBeforeOptIn = plan.begin();
  assert.equal(sent.length,0);
  fail=true;
  assert.throws(()=>plan.decide(true,true), /disk full/);
  fail=false;
  assert.equal(plan.sharing,false);
  plan.decide(true,true);
  startedBeforeOptIn('complete',turn,undefined,{...metrics,answerId:'old'});
  plan.rate('SECRET','good');
  plan.action('old','copied');
  assert.equal(sent.length,0);
  plan.begin()('complete',turn,undefined,{...metrics,answerId:'new'});
  plan.rate('new','bad');
  plan.action('new','copied');
  await tick();
  assert.equal(sent.length,2);
  const first = JSON.parse(sent[0].body), updated = JSON.parse(sent[1].body);
  assert.equal(first.turn.revision,1);
  assert.equal(updated.turn.revision,3);
  assert.equal(first.turn.turnId, updated.turn.turnId);
  assert.equal(updated.turn.feedback,'bad');
  assert.equal(updated.turn.behavior.copied,1);
  assert.equal(updated.turn.steps[0].model,'test/model-a');
  assert.equal(updated.turn.steps[0].calls[0].executionMs,15);
  assert.equal(updated.turn.harness.providerType,'custom');
  assert.equal(updated.turn.task.inputChars,undefined);
  assert.ok(!sent[0].body.includes('SECRET'));
  assert.equal(sent[0].key,sent[1].key);
  assert.notEqual(sent[0].key,first.turn.turnId);
  assert.ok(!plan.exportText().includes(sent[0].key));
  assert.deepEqual(data,{plan:'push-summary-v1'});
  plan.rate('new','bad');
  await tick();
  assert.equal(JSON.parse(sent.at(-1).body).turn.feedback,undefined);
  const pending=plan.begin();
  plan.decide(true,false);
  plan.decide(true,true);
  pending('stopped',turn,undefined,metrics);
  plan.action('new','copied');
  assert.equal(sent.length,3);
  const restored = new ExperiencePlan();
  restored.initialize({},send);
  assert.equal(restored.sharing,true);
  restored.begin()('failed',turn,undefined,metrics);
  await tick();
  assert.equal(JSON.parse(sent.at(-1).body).turn.status,'failed');
  assert.notEqual(sent.at(-1).key,sent[0].key);
  let aborted=0, requests=0;
  const busy = new ExperiencePlan();
  busy.initialize({},(body,key,register)=>new Promise((resolve,reject)=>{
    requests++;
    register(()=>{aborted++;reject(Error('cancelled'));});
  }));
  busy.begin()('complete',turn,undefined,metrics);
  busy.begin()('complete',turn,undefined,metrics);
  busy.decide(false);
  await tick();
  assert.equal(aborted,1);
  assert.equal(requests,1);
  assert.equal(busy.uploadError,'');
  assert.deepEqual(data,{plan:'off'});
  const backoff = new ExperiencePlan();
  const retries=[];
  backoff.initialize({},async(body,key)=>{
    retries.push(key);
    return retries.length===1?{status:429,retryAfter:5}:{status:200};
  });
  backoff.decide(true,true);
  backoff.begin()('stopped',turn,undefined,metrics);
  await new Promise(resolve=>setTimeout(resolve,30));
  assert.equal(retries.length,2);
  assert.equal(retries[0],retries[1]);
  backoff.suspend();
  assert.equal(backoff.sharing,false);
  console.log('PASS separate sharing consent, in-memory retry, revision coalescing, privacy and cancellation.');
}
runtimeTiming().then(deliveryChecks).catch(error => { console.error(error); process.exitCode = 1; });
