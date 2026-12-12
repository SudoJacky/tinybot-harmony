// Real session/runtime code with scripted providers: no network, device or paid model requests.
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm'), assert = require('node:assert/strict');
const studio = process.env.DEVECO_STUDIO_HOME || path.join(process.env.ProgramFiles, 'Huawei/DevEco Studio');
const ts = require(path.join(studio, 'sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'));
const root = path.resolve(__dirname, '../entry/src/main/ets'), cache = new Map();
function load(file) {
  file = path.resolve(file.endsWith('.ets') ? file : file + '.ets');
  if (cache.has(file)) return cache.get(file);
  const exports = {}; cache.set(file, exports);
  vm.runInNewContext(ts.transpileModule(fs.readFileSync(file, 'utf8'), { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 } }).outputText,
    { exports, setTimeout, clearTimeout, console, Date, require: id => load(path.resolve(path.dirname(file), id)) }, { filename: file });
  return exports;
}
const from = name => load(path.join(root, name));
const { applyMemoryOperations, parseMemoryOperations, MEMORY_REVIEW_PROMPT, memoryReviewTurns } = from('model/MemoryMaintenance');
const { emptyData, parseAppData } = from('model/Conversation');
const { defaultAssistantOptions } = from('model/AssistantOptions');
const { defaultProductivity } = from('model/Productivity');
const { modelConfig } = from('model/ProviderProfiles');
const { ProviderRegistry } = from('services/providers/ProviderRegistry');
const { AgentRuntime } = from('services/AgentRuntime');
const { SessionService } = from('services/SessionService');
const reply = (content = 'done', toolCalls = []) => ({ content, toolCalls });
const memoryCall = operations => ({ id: 'memory-call-' + ++ids, type: 'function', function: { name: 'memory', arguments: JSON.stringify({ operations }) } });
const entry = (id, content, threadId = '', automatic = true) => ({ id, content, threadId, automatic, updatedAt: 1 });
const op = (action, fields = {}) => ({ action, sourceMessageId: 'user', ...fields });
let ids = 0;
const apply = (memories, ops, background = false) => applyMemoryOperations(memories, ops, 'chat', ['user'], () => 'new-' + ++ids, background);
function seed() {
  const data = emptyData(), profile = { id: 'test', name: 'Test', protocol: 'chat-completions', baseUrl: 'https://example.com/v1',
    credentialAlias: '', noApiKey: true, enabled: true, models: ['model'], contextWindow: 32768 };
  data.productivity = defaultProductivity(); data.productivity.options = defaultAssistantOptions();
  data.providerProfiles = [profile]; data.config = modelConfig([profile], { providerId: 'test', modelId: 'model' }, data.config);
  data.threads = [{ id: 'chat', title: 'Test', titleEdited: true, updatedAt: 1, messages: [], draft: '', modelRef: { providerId: 'test', modelId: 'model' } }];
  data.activeThreadId = 'chat'; return data;
}
async function fixture(data = seed(), approval, scheduleMemory) {
  const requests = [], errors = [], logs = [], writes = [];
  const repository = { saved: JSON.stringify(data), beforeSave: async () => {}, load: async () => parseAppData(repository.saved),
    save: async data => { const text = JSON.stringify(data); await repository.beforeSave(data); repository.saved = text; writes.push(text); } };
  const provider = { info: { id: 'test', name: 'Test', protocol: 'test', defaultBaseUrl: '', defaultModel: 'model' }, endpoint: b => b,
    respond: async request => request.messages[0]?.content === MEMORY_REVIEW_PROMPT ? reply('[]') : reply(),
    stream: async (request, signal, onText) => { requests.push({...request, messages:request.messages.slice()}); const result = await provider.respond(request); signal.check(); onText(result.content); return result; } };
  const registry = new ProviderRegistry(); registry.register(provider);
  const keys = { read: async () => '', write: async () => {}, remove: async () => {} };
  const resources = { scheduleMemory, createId: () => 'id-' + ++ids, ensureWorkspace: async () => {}, configureProviders: () => {},
    tools: () => ({ definitions: () => [], execute: async () => { throw Error('Unexpected tool'); } }), reportError: (_event, error) => errors.push(typeof error === 'string' ? error : error.message), reportMemory: s => logs.push(s) };
  const session = new SessionService(repository, new AgentRuntime(registry, keys), keys, resources, approval); await session.initialize();
  return { session, provider, repository, requests, errors, logs, writes, send: async text => { session.setDraft(text); await session.send(); } };
}
async function settle() { for (let i = 0; i < 300; i++) await Promise.resolve(); }
async function until(test) { for (let i = 0; i < 600; i++) { if (test()) return; await Promise.resolve(); } throw Error('Condition did not settle'); }
function gate() { let open; const promise = new Promise(resolve => { open = resolve; }); return { promise, open }; }
const isReview = request => request.messages[0]?.content === MEMORY_REVIEW_PROMPT;
async function main() {
  await shortChats();
  await projectMemory();
  await historySearch();
  await reviewGuards();
  await reviewQueue();
  await memoryBudget();
  const original = [entry('old', '用户喜欢长回答'), entry('manual', '用户偏好中文', '', false), entry('other', '项目约定', 'other')];
  const changed = apply(original, [op('update', { id: 'old', content: '用户喜欢简短回答' }), op('add', { scope: 'thread', content: '项目使用 ArkTS' })]);
  assert.equal(changed.memories[0].id, 'old'); assert.equal(changed.memories[0].content, '用户喜欢简短回答');
  assert.equal(original[0].content, '用户喜欢长回答'); assert.equal(changed.memories.at(-1).threadId, 'chat');
  assert.equal(changed.memories[0].sourceMessageId, 'user'); assert.equal(changed.receipt.updated, 1);
  for (const id of ['manual', 'other', 'missing']) assert.throws(() => apply(original, [op('update', { id, content: 'wrong' })]));
  assert.throws(() => apply(original, [op('add', { scope: 'global', content: 'new' }), op('remove', { id: 'manual' })]));
  assert.equal(original.length, 3);
  assert.throws(() => apply(original, [op('remove', { id: 'old' })], true));
  assert.throws(() => apply(original, [op('add', { scope: 'global', content: 'x', sourceMessageId: 'assistant' })]));
  for (const bad of ['null', '{}', '[null]', '[{"action":"update","id":"old"}]', '[{"action":"add","scope":"other","content":"x"}]']) assert.throws(() => parseMemoryOperations(bad));
  assert.equal(apply([entry('existing', 'Prefers  Chinese')], [op('add', { scope: 'global', content: 'prefers chinese' })]).receipt.duplicates, 1);
  assert.equal(apply([entry('local', 'same', 'other')], [op('add', { scope: 'global', content: 'same' })]).receipt.added, 1);
  const full = Array.from({ length: 100 }, (_, i) => entry('m' + i, 'fact ' + i));
  assert.throws(() => apply(full, [op('add', { scope: 'global', content: 'overflow' })]), /100/);
  assert.equal(apply(full, [op('add', { scope: 'global', content: 'replacement' }), op('remove', { id: 'm0' })]).memories.length, 100);
  const chars = Array.from({ length: 8 }, (_, i) => entry('m' + i, String(i) + 'x'.repeat(1999)));
  assert.throws(() => apply(chars, [op('add', { scope: 'global', content: 'overflow' })]), /16000/);
  assert.equal(apply(chars, [op('update', { id: 'm0', content: 'short' }), op('add', { scope: 'global', content: 'fits' })]).receipt.added, 1);
  console.log('PASS scoped updates, manual protection, provenance, duplicate detection and atomic count/character budgets');

  const f = await fixture(); let calls = 0;
  f.provider.respond = async () => ++calls === 1 ? reply('', [memoryCall([{ action: 'add', scope: 'global', content: '用户喜欢简短回答' }])]) : reply('saved');
  await f.send('我平时喜欢简短回答。');
  assert.ok(f.requests[0].tools.some(tool => tool.function.name === 'memory'));
  assert.ok(f.requests[0].messages.some(message => message.runtimeContext && message.content.includes('根据本轮用户消息主动判断')));
  assert.equal(f.requests.length, 2); assert.equal(f.session.snapshot().productivity.memories.length, 1);
  const sourceId = f.session.snapshot().threads[0].messages[0].id;
  assert.equal(f.session.snapshot().productivity.memories[0].sourceMessageId, sourceId);
  assert.ok(f.requests[1].messages.some(m => m.role === 'tool' && JSON.parse(m.content).success));
  // Memory is projected into live context, outside the stable system instructions.
  const background = content => content.split('\n\n<tools>')[0];
  const frozen = background(f.requests[1].messages[0].content);
  await f.send('继续'); assert.equal(background(f.requests[2].messages[0].content), frozen);
  const restored = await fixture(await f.repository.load()); await restored.send('重启后继续');
  assert.equal(background(restored.requests[0].messages[0].content), frozen);
  await f.session.newThread(); await f.send('你好'); await settle();
  assert.ok(f.requests.at(-1).messages.filter(message => message.runtimeContext).at(-1).content.includes('用户喜欢简短回答'));
  const edited = f.session.snapshot().productivity; edited.memories[0].content = '手动更新'; edited.memories[0].automatic = false;
  assert.equal(await f.session.saveProductivity(edited), true); await f.send('再继续');
  assert.ok(f.requests.at(-1).messages.filter(message => message.runtimeContext).at(-1).content.includes('手动更新'));
  console.log('PASS real memory tool receipts, immediate durable writes, stable system prompt across restart and manual invalidation');

  const removalData = seed(), obsolete = 'The legacy test environment is active.';
  removalData.productivity.memories = [entry('obsolete', obsolete, 'chat'), entry('manual', 'Keep this preference', '', false)];
  removalData.threads.push({ ...removalData.threads[0], id: 'other', memorySnapshot: 'Other chat snapshot' });
  const approvals = [];
  const removal = await fixture(removalData, { request: async (_title, details) => approvals.push(JSON.parse(details)) });
  const removeObsolete = { action: 'remove', id: 'obsolete' };
  removal.provider.respond = async () => {
    if (removal.requests.length === 1) return reply('', [memoryCall([])]);
    if (removal.requests.length === 2) return reply('', [memoryCall([removeObsolete])]);
    return reply();
  };
  await removal.send('这个项目已经不再使用旧版测试环境。');
  assert.deepEqual(approvals, [{ operations: [removeObsolete] }]);
  assert.ok(removal.requests[0].messages.filter(message => message.runtimeContext).at(-1).content.includes(obsolete));
  const latest = removal.requests[2].messages.filter(message => message.runtimeContext).at(-1).content;
  assert.ok(!latest.includes(obsolete) && latest.includes('Keep this preference'));
  const afterRemoval = await removal.repository.load();
  assert.deepEqual(Array.from(afterRemoval.productivity.memories, item => item.id), ['manual']);
  assert.equal(afterRemoval.threads.find(thread => thread.id === 'chat').memorySnapshot, undefined);
  await removal.send('继续');
  assert.ok(!JSON.stringify(removal.requests.at(-1).messages).includes(obsolete));
  assert.equal(afterRemoval.threads.find(thread => thread.id === 'other').memorySnapshot, 'Other chat snapshot');
  console.log('PASS proactive scoped removal refreshes the live snapshot and only the write requires approval');

  const failed = await fixture(); let attempts = 0;
  failed.provider.respond = async () => ++attempts === 1 ? reply('', [memoryCall([{ action: 'add', scope: 'global', content: 'must not land' }])]) : reply('could not save');
  failed.repository.beforeSave = async data => { if (data.productivity.memories.length) throw Error('disk full'); };
  await failed.send('remember'); assert.equal(failed.session.snapshot().productivity.memories.length, 0);
  assert.equal((await failed.repository.load()).productivity.memories.length, 0); assert.ok(failed.errors.some(e => e.includes('disk full')));
  console.log('PASS failed persistence never publishes a successful memory mutation');

  for (const mode of ['disabled', 'readonly']) {
    const data = seed(); data.productivity.options[mode === 'disabled' ? 'autoMemory' : 'readOnly'] = mode === 'readonly';
    const blocked = await fixture(data);
    for (let i = 0; i < 10; i++) await blocked.send('turn ' + i);
    assert.equal(blocked.requests.length, 10); assert.ok(blocked.requests.every(r => !r.tools.some(t => t.function.name === 'memory')));
  }
  console.log('PASS disabled and read-only modes suppress tool writes and periodic reviews');

  const bg = await fixture(), hold = gate(); let reviewRequest;
  bg.provider.respond = async request => {
    if (!isReview(request)) return reply('Assistant speculation should not become user facts');
    reviewRequest = request; await hold.promise;
    const evidence = JSON.parse(request.messages[1].content).conversation;
    return reply(JSON.stringify([{ action: 'add', scope: 'thread', content: '项目使用 ArkTS', sourceMessageId: evidence.find(m => m.role === 'user').id }]));
  };
  for (let i = 0; i < 4; i++) await bg.send('用户消息 ' + i);
  assert.equal(bg.requests.filter(isReview).length, 0);
  await bg.send('第五轮'); await until(() => reviewRequest);
  assert.equal(bg.session.state.memoryReviewRunning, true);
  assert.equal(bg.session.state.phase, 'idle'); assert.equal(bg.session.snapshot().productivity.memories.length, 0);
  await bg.send('复盘时继续聊天'); assert.equal(bg.session.snapshot().threads[0].messages.length, 12);
  assert.equal(bg.requests.filter(isReview).length, 1);
  const payload = JSON.parse(reviewRequest.messages[1].content);
  assert.equal(payload.conversation.filter(m => m.role === 'user').length, 5);
  assert.ok(payload.conversation.some(m => m.role === 'assistant'));
  hold.open(); await until(() => bg.session.snapshot().productivity.memories.length === 1); await settle();
  assert.equal(bg.session.state.memoryReviewRunning, false);
  assert.equal(bg.session.snapshot().productivity.memories[0].threadId, 'chat');
  const checkpoint = await bg.repository.load(); assert.equal(memoryReviewTurns(checkpoint.threads[0]).length, 1);
  await bg.send('项目用什么？');
  assert.ok(bg.requests.at(-1).messages.some(m=>m.runtimeContext && m.content.includes('项目使用 ArkTS')));
  assert.equal(checkpoint.threads[0].memorySnapshot, undefined);
  const again = await fixture(checkpoint);
  for (let i = 0; i < 3; i++) await again.send('next ' + i);
  assert.equal(again.requests.filter(isReview).length, 0);
  await again.send('next 4'); await settle(); assert.equal(again.requests.filter(isReview).length, 1);
  assert.ok(again.session.snapshot().threads[0].memoryReview);
  console.log('PASS periodic background review, role-labelled context, foreground responsiveness and durable review cursor');

  const raceData = seed(); raceData.productivity.memories = [entry('old', 'before')];
  const race = await fixture(raceData), late = gate(); let started = false;
  race.provider.respond = async request => {
    if (!isReview(request)) return reply(); started = true; await late.promise;
    const source = JSON.parse(request.messages[1].content).conversation[0].id;
    return reply(JSON.stringify([{ action: 'update', id: 'old', content: 'stale automatic update', sourceMessageId: source }]));
  };
  for (let i = 0; i < 5; i++) await race.send('message ' + i);
  await until(() => started);
  const manual = race.session.snapshot().productivity; manual.memories[0].content = 'new manual edit'; manual.memories[0].automatic = false;
  assert.equal(await race.session.saveProductivity(manual), true); late.open(); await settle();
  assert.equal(race.session.snapshot().productivity.memories[0].content, 'new manual edit');
  assert.equal(race.session.snapshot().threads[0].memoryReviewedMessageId, undefined);
  assert.ok(race.session.snapshot().threads[0].memoryReview.error); assert.ok(race.errors.length > 0);
  console.log('PASS late background results cannot overwrite newer edits; failed review remains retryable and observable');
}
main().catch(error => { console.error(error); process.exitCode = 1; });

async function shortChats() {
  const prompt = '我平时都用公制单位，日后默认如此。';
  for (const size of [12, 6, 3, 1]) {
    let clock = 0, scheduled;
    const originalNow = Date.now;
    Date.now = () => 2000000 + clock;
    try {
      const f = await fixture(seed(), undefined, (fn,delay) => {
        scheduled = {fn,delay}; return () => { scheduled = undefined; };
      });
      const seen = [];
      f.provider.respond = async req => {
        if (!isReview(req)) return reply();
        const input = JSON.parse(req.messages[1].content);
        const users = input.conversation.filter(m=>m.role==='user');
        seen.push(...users.map(m=>m.id));
        const metric = users.find(m=>m.content===prompt);
        return reply(JSON.stringify(metric ? [{action:'add',scope:'global',content:'日常默认公制单位',sourceMessageId:metric.id}] : []));
      };
      for(let i=0;i<12;i++) {
        if(i && i%size===0) { assert.ok(await f.session.newThread()); await settle(); }
        await f.send(i ? '换算 '+i+' 英里' : prompt);
        await settle();
      }
      assert.equal(scheduled.delay,60000);
      clock += scheduled.delay; scheduled.fn(); await settle();
      assert.deepEqual(f.errors,[]);
      assert.equal(seen.length,12); assert.equal(new Set(seen).size,12);
      const saved = await f.repository.load();
      assert.equal(saved.productivity.memories.length,1);
      assert.ok(saved.threads.every(t=>!t.memoryPending?.length));
      console.log('PASS '+(12/size)+' chats x '+size+' turns, '+f.requests.filter(isReview).length+' reviews, 12 unique turns, one fact');
    } finally { Date.now = originalNow; }
  }
}

async function projectMemory() {
  const data = seed();
  data.projects = ['a','b'].map(id=>({id,workspaceId:'space-'+id,name:id,instructions:'',createdAt:1,updatedAt:1}));
  data.threads[0].projectId = 'a';
  const f = await fixture(data);
  let issued = false;
  f.provider.respond = async req => {
    if(isReview(req)) return reply('[]');
    if(issued) return reply();
    issued = true;
    return reply('',[memoryCall([{action:'add',scope:'project',content:'海蓝色P7'},{action:'add',scope:'global',content:'公制G4'}])]);
  };
  await f.send('项目用海蓝色，日常用公制');
  const saved = await f.repository.load();
  const project = saved.productivity.memories.find(m=>m.projectId==='a');
  assert.ok(project);
  const source = saved.threads[0].messages[0].id;
  assert.equal(await f.session.saveMemoryDraft('chat', source, ['项目约定D8'], 'project'), 1);
  assert.equal(await f.session.saveMemoryDraft('chat', source, ['项目约定D8'], 'thread'), 0);
  const draft = f.session.snapshot().productivity.memories.find(m=>m.content==='项目约定D8');
  assert.equal(draft.projectId, 'a'); assert.equal(draft.threadId, ''); assert.equal(draft.sourceMessageId, source);
  assert.equal(draft.automatic, false); assert.equal(draft.sourceThreadId, 'chat');
  assert.throws(()=>applyMemoryOperations(saved.productivity.memories,[op('remove',{id:project.id})],'other',['user'],()=>'',false,'b'));
  for(const id of ['a','b',undefined]) {
    assert.ok(await f.session.newThread(id)); await settle();
    await f.send('主色是什么'); await settle();
    const req = f.requests.filter(r=>r.tools?.some(t=>t.function.name==='memory')).at(-1);
    const messages = JSON.stringify(req.messages);
    assert.equal(messages.includes('海蓝色P7'),id==='a');
    assert.equal(messages.includes('项目约定D8'),id==='a');
    assert.ok(messages.includes('公制G4'));
  }
  const base = seed(); base.productivity.memories = [entry('fmt','旧格式V1')];
  const a = await fixture(base);
  await a.send('初次交流'); await settle();
  assert.ok(await a.session.newThread()); await settle();
  let written = false;
  a.provider.respond = async req => {
    if(isReview(req)) return reply('[]');
    if(written || !req.tools?.some(t=>t.function.name==='memory')) return reply();
    written = true;
    return reply('',[memoryCall([{action:'update',id:'fmt',content:'新格式V2'}])]);
  };
  await a.send('改用表格'); await settle();
  const b = await fixture(await a.repository.load());
  assert.ok(await b.session.selectThread('chat')); await settle();
  await b.send('继续'); await settle();
  const context = JSON.stringify(b.requests.at(-1).messages);
  assert.ok(context.includes('新格式V2') && !context.includes('旧格式V1'));
  const edited = b.session.snapshot().productivity; edited.memories = [];
  assert.ok(await b.session.saveProductivity(edited)); await b.send('检查');
  assert.ok(!JSON.stringify(b.requests.at(-1).messages).includes('新格式V2'));
  console.log('PASS project visibility and corrections/deletions in previously opened chats');
}

async function reviewQueue() {
  const f = await fixture(), hold = gate();
  let launched = 0;
  f.provider.respond = async req => {
    if(!isReview(req)) return reply();
    launched++; if(launched===1) await hold.promise;
    return reply('[]');
  };
  await f.send('第一段'); await f.session.newThread(); await until(()=>launched===1);
  await f.send('第二段'); await settle(); assert.ok(await f.session.newThread()); await settle();
  assert.equal(launched,1);
  hold.open(); await until(()=>launched===2); await settle();
  assert.ok((await f.repository.load()).threads.every(t=>!t.memoryPending?.length));
  const old = await fixture(); await old.send('进程退出前');
  const state = await old.repository.load();
  assert.equal(state.threads[0].memoryPending.length,1);
  state.threads[0].memoryPending[0].queuedAt -= 90000;
  const restored = await fixture(state); await settle();
  assert.equal(restored.requests.filter(isReview).length,1);
  await restored.send('手动整理'); restored.session.reviewMemoriesNow(); await settle();
  assert.equal(restored.requests.filter(isReview).length,2);
  await restored.send('关闭前'); assert.ok(await restored.session.setSettingsToggle('autoMemory',false));
  await restored.send('关闭期间'); assert.ok(await restored.session.setSettingsToggle('autoMemory',true));
  await restored.send('重新开启'); restored.session.reviewMemoriesNow(); await settle();
  const users = JSON.parse(restored.requests.filter(isReview).at(-1).messages[1].content).conversation.filter(m=>m.role==='user');
  assert.deepEqual(users.map(m=>m.content),['重新开启']);
  console.log('PASS busy worker queues switched chats, restart, explicit drain and disabled-period isolation');
}

async function memoryBudget() {
  const d = seed();
  d.productivity.memories = Array.from({length:100},(_,i)=>({...entry('item-'+i,(i===0?'番茄酱':String(i).padStart(3,'0'))+'字'.repeat(157)),updatedAt:i+1}));
  const f = await fixture(d); await f.send('番茄酱要买哪种？');
  assert.equal(f.requests.length,1);
  const sent = f.requests[0].messages.find(m=>m.runtimeContext).content;
  assert.ok(sent.includes('"item-0"') && !sent.includes('"item-1"'));
  const versions = f.session.snapshot().threads[0].lastMemoryVersions;
  assert.ok(versions.includes('item-0:1') && !versions.includes('item-1:2'));
  assert.equal(f.session.snapshot().threads[0].messages.at(-1).status,'complete');
  console.log('PASS full Chinese library fits 32K model and selects an old matching fact');
}

async function historySearch() {
  const {ProjectHistoryTools} = from('services/ProjectHistoryTools');
  const {Cancellation} = from('services/Cancellation');
  const origin = {id:'a',projectId:'sun'};
  const chat = (id,override={}) => ({id,projectId:'sun',title:id,updatedAt:2,messages:[{id:'m',content:'蓝色设计 '+id}],...override});
  const chats = [origin,chat('allowed'),chat('secret',{projectId:'moon'}),chat('archived',{archived:true}),
    chat('side',{sideChatContext:'side'}),chat('child',{subagent:{}}),chat('lazy',{deferredHistory:{count:2}})];
  let authorized = false, reads = 0, approvals = 0;
  const tools = new ProjectHistoryTools(origin,{request:async()=>{ approvals++; if(!authorized) throw Error('denied'); }},()=>chats,
    async id => { assert.equal(id,'lazy'); reads++; return {messageId:'m2',excerpt:'蓝色设计'}; });
  const execute = () => tools.execute({function:{name:'session_search',arguments:'{"query":"蓝色"}'}},new Cancellation());
  await assert.rejects(execute(),/denied/);
  assert.equal(reads,0); authorized = true;
  const result = JSON.parse(await execute());
  assert.deepEqual(result.hits.map(h=>h.threadId),['allowed','lazy']);
  assert.equal(reads,1); assert.equal(approvals,2);
  console.log('PASS project history is approval-gated and excludes other projects, archived chats, side chats and children');
}

async function reviewGuards() {
  const denied = await fixture(seed(),{request:async()=>{throw Error('rejected');}});
  let issued = false;
  denied.provider.respond = async req => {
    if(issued) return reply();
    issued = true; return reply('',[memoryCall([{action:'add',scope:'global',content:'不要重试'}])]);
  };
  await denied.send('拒绝新增');
  await denied.session.newThread(); await settle();
  assert.equal(denied.requests.filter(isReview).length,0);
  assert.equal(denied.session.snapshot().productivity.memories.length,0);
  const f = await fixture(), wait = gate();
  f.provider.respond = async req => {
    if(!isReview(req)) return reply();
    const source = JSON.parse(req.messages[1].content).conversation[0].id;
    await wait.promise;
    return reply(JSON.stringify([{action:'add',scope:'global',sourceMessageId:source,content:'过期结果'}]));
  };
  await f.send('开始'); f.session.reviewMemoriesNow(); await until(()=>f.requests.some(isReview));
  assert.ok(await f.session.setSettingsToggle('autoMemory',false));
  assert.ok(await f.session.setSettingsToggle('autoMemory',true)); wait.open(); await settle();
  assert.equal(f.session.snapshot().productivity.memories.length,0);
  assert.ok(!f.session.snapshot().threads[0].memoryPending?.length);
  const q = await fixture();
  await q.send('保留模型标识');
  const restored = await q.repository.load();
  restored.providerProfiles[0].models.push('different');
  restored.threads[0].modelRef.modelId = 'different';
  const back = await fixture(restored);
  back.session.reviewMemoriesNow(); await settle();
  const review = back.requests.find(isReview);
  assert.ok(review);
  assert.equal(review.model,'model');
  console.log('PASS denied writes cannot be retried by review, disabling cancels pending work and restart retains the original model');
}
