// Deterministic request-boundary integration tests. No device, network or paid model calls.
const assert = require('node:assert/strict');
const { createEtsLoader } = require('./arkts-test.cjs');
const load = createEtsLoader({ globals: { setTimeout, clearTimeout, console } });
const { RequestContext } = load('services/RequestContext');
const { contextBreakdown, draftBreakdown } = load('model/ContextBreakdown');
const { threadEntries, projectedHistory } = load('model/ContextProjection');
const { sessionContextSource } = load('services/SessionContext');
const { estimateTextTokens, estimateContextTokens } = load('model/ConversationContext');
const { validateCompaction } = load('model/ContextCheckpoint');
const { emptyData, parseAppData } = load('model/Conversation');
const { Cancellation } = load('services/Cancellation');
const { runAgentLoop } = load('services/AgentLoop');
const { AgentRuntime } = load('services/AgentRuntime');
const { ProviderRegistry } = load('services/providers/ProviderRegistry');
const config = () => ({ configured: true, providerId: 'test', model: 'test', baseUrl: '', credentialAlias: '', systemPrompt: '', contextWindow: 8192 });
const call = (id, name = 'execute_code', args = {}) => ({ id, type: 'function', function: { name, arguments: JSON.stringify(args) } });
const reply = (content, toolCalls = []) => ({ content, toolCalls });
function fixture() {
  return { id: 'chat', title: 'Test', updatedAt: 1, messages: [
    { id: 'u1', role: 'user', content: 'Keep working. Never repeat writes.', status: 'complete', error: '' },
    { id: 'a1', role: 'assistant', content: '', status: 'generating', error: '', steps: [] }
  ] };
}
function source(thread, persist = async () => {}) { return sessionContextSource(thread, () => [{ name: 'rules', content: 'Follow the user.' }], persist, () => {}); }
async function main() {
  const schemaTools = Array.from({ length: 48 }, (_, i) => ({
    type: 'function', function: { name: 'fixture_' + i, description: '混合 ABC 😀 '.repeat(i % 9) + '\n"x"',
      parameters: { type: 'object', properties: {}, additionalProperties: false } }
  }));
  let previous = 0;
  const definitions = contextBreakdown([], schemaTools, [], [], false).filter(row => row.kind === 'definitions');
  schemaTools.forEach((_tool, index) => {
    const complete = JSON.stringify(schemaTools.slice(0, index + 1));
    const total = estimateTextTokens(index === schemaTools.length - 1 ? complete : complete.slice(0, -1));
    assert.equal(definitions[index].tokens, total - previous);
    previous = total;
  });
  assert.equal(previous, estimateContextTokens([], schemaTools) - 3);
  console.log('PASS single-pass tool estimates preserve every marginal prefix and the total');
  const retained = fixture();
  const earlier = { id: 'u0', role: 'user', content: 'old and expensive', status: 'complete', error: '' };
  retained.messages.unshift(earlier, { id: 'a0', role: 'assistant', content: 'historical answer', status: 'complete', error: '' });
  retained.messages[3].status = 'complete';
  retained.messages[3].steps = [{ content: 'retained response', tools: [] }];
  let oldContentReads = 0;
  Object.defineProperty(earlier, 'content', { get() { oldContentReads++; return 'old and expensive'; } });
  for (const firstKeptStep of [undefined, 0, 1]) {
    retained.compaction = { firstKeptMessageId: 'u1', firstKeptStep, summary: 'Summarized past', createdAt: 1, tokensBefore: 100 };
    const baseline = { ...source(retained), entries: () => threadEntries(retained) };
    const expected = new RequestContext(baseline, config()).inspect([]);
    const readsAfterBaseline = oldContentReads;
    const actual = new RequestContext(source(retained), config()).inspect([]);
    assert.equal(oldContentReads, readsAfterBaseline, 'Compacted history must not project messages before its boundary');
    assert.equal(JSON.stringify(actual), JSON.stringify(expected), 'Preserve exact prompt and attribution at message and step boundaries');
  }
  retained.compaction.firstKeptMessageId = 'missing';
  assert.throws(() => new RequestContext(source(retained), config()).inspect([]), /checkpoint boundary is missing/);
  console.log('PASS checkpoint-bounded projection matches full projection and skips older content');

  const detailThread = fixture(); detailThread.messages[1].status = 'complete';
  detailThread.messages[0].references = [{threadId:'other',title:'Other',content:'quoted context',capturedAt:1,truncated:false}];
  detailThread.messages[1].steps = [{ content:'answer',reasoningContent:'thinking',tools:[
    {call:call('outer','orchestrate'),status:'complete',output:'summary only',children:[
      {call:call('child','read_file'),status:'complete',output:'private full child output'.repeat(100)}]}] }];
  const detailTools = [{type:'function',function:{name:'orchestrate',description:'compose tools',parameters:{type:'object',properties:{}}}}];
  const detailManager = new RequestContext(source(detailThread), config());
  const inspection = detailManager.inspect(detailTools);
  assert.equal(inspection.breakdown.reduce((sum,row)=>sum+row.tokens,0),inspection.context.heuristicTokens);
  const outputRows = inspection.breakdown.filter(row=>row.kind==='results');
  assert.equal(outputRows.length,1); assert.equal(outputRows[0].name,'orchestrate');
  assert.equal(outputRows[0].messageId,'u1'); assert.equal(outputRows[0].step,0);
  assert.equal(outputRows[0].tokens,estimateTextTokens('summary only'));
  assert.ok(inspection.breakdown.some(row=>row.name==='reasoning'&&row.kind==='assistant'));
  assert.ok(inspection.breakdown.some(row=>row.name==='history_references'&&row.kind==='attachments'));
  assert.equal(inspection.breakdown.find(row=>row.kind==='user').tokens,estimateTextTokens(detailThread.messages[0].content));
  assert.ok(!JSON.stringify(inspection.breakdown).includes('private full child output'));
  assert.ok(!JSON.stringify(inspection.breakdown).includes('Follow the user.'));
  const draft = draftBreakdown('hello','reference',[{id:'a',name:'photo',mime:'image/jpeg'}]);
  assert.equal(draft.find(row=>row.id==='draft-attachment-0').tokens,1800);
  assert.equal(draft.find(row=>row.id==='draft-frame').tokens,8);
  assert.equal(draftBreakdown('', '', []).length,0);
  detailThread.compaction = {firstKeptMessageId:'u1',firstKeptStep:0,summary:'Older work',tokensBefore:1000,createdAt:1};
  const compactDetails = detailManager.inspect(detailTools);
  assert.equal(compactDetails.breakdown.filter(row=>row.kind==='summary').length,1);
  assert.ok(compactDetails.breakdown.some(row=>row.kind==='user'&&row.messageId==='u1'));
  assert.equal(compactDetails.breakdown.reduce((sum,row)=>sum+row.tokens,0),compactDetails.context.heuristicTokens);
  console.log('PASS request composition totals, retained tool receipts, source attribution, draft attachments and summary separation');
  // A long single user turn compacts inside the turn, then continues without replaying any tool.
  const thread = fixture(), turn = { content: '', steps: [] }, requests = [], writes = [], saved = [];
  const manager = new RequestContext(source(thread, async () => saved.push(JSON.stringify(thread))), config());
  const tools = { definitions: () => [], execute: async c => { writes.push(c.id); return 'receipt ' + c.id; } };
  let modelCalls = 0, summaries = 0;
  const model = { stream: async (messages, definitions, signal, onText, options) => {
    if (options?.usagePurpose === 'compaction') { summaries++; return reply('Completed writes are recorded. Continue remaining work; do not repeat writes.'); }
    requests.push(JSON.parse(JSON.stringify(messages))); modelCalls++;
    return modelCalls <= 4 ? reply('analysis '.repeat(1000), [call('write' + modelCalls)]) : reply('done');
  } };
  await runAgentLoop({ model, tools, turn, messages: [], maxSteps: 8, contextWindow: 8192,
    prepareRequest: (defs, pending, signal) => manager.prepare(model, defs, signal, pending), recordResponse: r => manager.recordResponse(r) }, new Cancellation(), {
    event: () => { thread.messages[1].steps = turn.steps; thread.messages[1].content = turn.content; },
    checkpoint: async () => saved.push(JSON.stringify(thread))
  });
  assert.equal(modelCalls, 5); assert.ok(summaries >= 1); assert.equal(new Set(writes).size, 4); assert.equal(writes.length, 4);
  assert.ok(thread.compaction.firstKeptStep > 0); assert.equal(turn.steps.length, 5);
  assert.ok(requests.every(messages => estimateContextTokens(messages, tools.definitions()) <= 4096));
  thread.messages[1].status = 'complete';
  const data = emptyData(); data.threads = [thread]; data.activeThreadId = thread.id;
  const restored = parseAppData(JSON.stringify(data)).threads[0]; validateCompaction(restored.compaction, restored);
  const replay = projectedHistory(threadEntries(restored), restored.compaction);
  assert.ok(replay.some(m => m.content === 'done')); assert.ok(replay.some(m => m.content.includes('Never repeat writes')));
  assert.equal(restored.messages[1].steps[0].tools[0].output, 'receipt write1');
  console.log('PASS mid-turn compaction, exact user anchor, no repeated side effects, complete transcript survives reload');

  // A live turn keeps all evidence. Completed turns can refer to later duplicate observations.
  const observed = fixture(), history = observed.messages[1], text = 'source '.repeat(1000);
  const record = (id,name,result,status='complete') => ({content:'',tools:[{call:call(id,name),status,output:JSON.stringify(result)}]});
  const file = {path:'data.txt',content:text,truncated:false};
  const web = {url:'https://example.org',content:text,offset:0};
  const snapshot = id => ({page:{url:web.url,text,snapshotId:id,elements:[{id:3}]}});
  history.steps = [record('r','read_file',file),record('w','edit_file',{path:file.path,written:true}),
    record('a','read_web',web),record('b','read_web',web),record('c','read_web',{...web,offset:8000}),
    record('s1','browser_snapshot',snapshot('one')),record('s2','browser_snapshot',snapshot('two')),
    record('p','read_file',{...file,truncated:true,nextOffset:2}),record('n','read_file',file),
    record('f','write_file',{path:file.path,written:true},'failed'),
    record('o','orchestrate',{result:text,issues:[{receipt:file}]})];
  const projected = () => projectedHistory(threadEntries(observed)).filter(m=>m.role==='tool');
  const liveReceipts = projected();
  assert.deepEqual(Array.from(liveReceipts,m=>m.content),history.steps.map(s=>s.tools[0].output));
  history.status='complete';
  const persisted = JSON.stringify(observed), reduced=projected();
  assert.deepEqual(Array.from(reduced,m=>m.toolCallId),Array.from(liveReceipts,m=>m.toolCallId));
  const output = id=>JSON.parse(reduced.find(m=>m.toolCallId===id).content);
  assert.match(output('r').history,/Superseded/);
  assert.equal(output('a').laterCallId,'b');
  assert.equal(output('s1').laterSnapshotId,'two');
  for (const id of ['w','b','c','s2','p','n','f','o']) {
    assert.equal(reduced.find(m=>m.toolCallId===id).content,liveReceipts.find(m=>m.toolCallId===id).content,id);
  }
  assert.equal(JSON.stringify(observed),persisted);
  assert.ok(estimateContextTokens(reduced) < estimateContextTokens(liveReceipts));
  const inspect = new RequestContext(source(observed), {...config(),contextWindow:400000});
  assert.equal(inspect.inspect([]).context.tokens,(await inspect.prepare({},[],new Cancellation())).context.tokens);
  assert.equal(JSON.stringify(projected()),JSON.stringify(reduced));
  console.log('PASS completed history projection preserves call pairing, pagination, writes, failures, live input and persisted receipts');

  // Unique computation results still reach the model verbatim.
  const big = 'BEGIN\n' + '中文😀'.repeat(14000) + '\nEND';
  const resultThread = fixture(); resultThread.messages[1].status = 'complete';
  resultThread.messages[1].steps = [{ content: '', tools: [{ call: call('large'), status: 'complete', output: big }] }];
  const original = JSON.stringify(resultThread);
  const largeManager = new RequestContext(source(resultThread), { ...config(), contextWindow: 400000 });
  const large = await largeManager.prepare({ stream: async () => { throw Error('Unexpected compaction'); } }, [], new Cancellation());
  const largeMessage = large.messages.find(message => message.role === 'tool' && message.toolCallId === 'large');
  assert.equal(largeMessage.content, big);
  assert.ok(!JSON.stringify(large.messages).includes('contextPreview'));
  assert.equal(JSON.stringify(resultThread), original);
  console.log('PASS complete large Unicode result reaches the model verbatim without projection or paging');

  // Usage calibrates only an unchanged request prefix. Prompt/tool changes invalidate it.
  const usageThread = fixture(), usageManager = new RequestContext(source(usageThread), config());
  const usageModel = { stream: async () => { throw Error('Unexpected compaction'); } };
  await usageManager.prepare(usageModel, [], new Cancellation());
  usageManager.recordResponse({ ...reply('ok'), usage: { status: 'complete', tokens: { input: 100, output: 1 } } });
  usageThread.messages[1].steps = [{ content: 'ok', uiValidation: '', tools: [] }];
  let prepared = await usageManager.prepare(usageModel, [], new Cancellation());
  assert.equal(prepared.context.source, 'usage+estimate'); assert.ok(prepared.context.tokens >= 100);
  prepared = await usageManager.prepare(usageModel, detailTools, new Cancellation());
  assert.equal(prepared.context.source, 'estimate'); assert.ok(prepared.context.sections.rules > 0);
  assert.ok(!JSON.stringify(prepared.context).includes('Follow the user'));
  console.log('PASS usage calibration, invalidation on tool change, content-free section diagnostics');

  // Failed persistence rolls back only the checkpoint, never receipts; cancellation does not commit it.
  const failureThread = JSON.parse(original); failureThread.messages[1].steps[0].content = 'x'.repeat(30000);
  const before = JSON.stringify(failureThread);
  const broken = new RequestContext(source(failureThread, async () => { throw Error('disk full'); }), config());
  const summaryModel = { stream: async () => reply('short summary') };
  await assert.rejects(broken.prepare(summaryModel, [], new Cancellation()), /disk full/);
  assert.equal(JSON.stringify(failureThread), before);
  const cancelled = new Cancellation();
  const cancelManager = new RequestContext(source(failureThread), config());
  await assert.rejects(cancelManager.prepare({ stream: async () => { cancelled.cancel(); return reply('summary'); } }, [], cancelled));
  assert.equal(JSON.stringify(failureThread), before);
  console.log('PASS failed checkpoint write and cancelled compaction preserve original history');

  // Runtime's default (team-worker) path receives the same context machinery.
  const registry = new ProviderRegistry(); let invocations = 0, toolRuns = 0;
  registry.register({ info: { id: 'test', name: 'Test' }, endpoint: () => '', stream: async req => {
    if (req.usageOrigin?.purpose === 'compaction') return reply('saved work');
    invocations++; return invocations === 1 ? reply('computing', [call('worker', 'execute_code', { code: '/*' + 'x'.repeat(128 * 1024) + '*/return 42;' })]) : reply('worker complete');
  } });
  const runtime = new AgentRuntime(registry, { read: async () => '' });
  const result = await runtime.run({ sessionId: 'worker', config: config(), messages: [{ role: 'user', content: 'work' }],
    tools: { definitions: () => [], execute: async () => { toolRuns++; return 'saved'; } } }, { prepare: async () => {}, checkpoint: async () => {} });
  assert.equal(result.status, 'complete', result.error); assert.equal(toolRuns, 1); assert.ok(result.turn.compaction);
  assert.ok(result.turn.steps[0].tools[0].call.function.arguments.length > 128 * 1024);
  console.log('PASS default runtime/team-worker path batches oversized code history and continues without altering arguments');

  // A checkpoint at the next step survives a crash while that response is still partial.
  const crashed = JSON.parse(JSON.stringify(thread));
  crashed.compaction.firstKeptStep = crashed.messages[1].steps.length;
  crashed.messages[1].steps.push({ content: 'partial text must not replay', tools: [], uiValidation: 'pending' });
  crashed.messages[1].status = 'generating';
  data.threads = [crashed];
  const recovered = parseAppData(JSON.stringify(data)).threads[0];
  const afterCrash = projectedHistory(threadEntries(recovered), recovered.compaction);
  assert.ok(!afterCrash.some(m => m.content.includes('partial text')));
  assert.ok(afterCrash.some(m => m.content.includes('Never repeat writes')));
  console.log('PASS interrupted next-step boundary remains valid on reload without replaying partial prose');

  // Steering is checked during preparation, consumed only on successful admission, and sent once.
  const steerThread = fixture(), steerTurn = { content: '', steps: [] };
  steerThread.messages[1].steps = steerTurn.steps;
  const annotation = { id: 'note1', path: 'report.xlsx', version: 'v1', kind: 'cells', location: 'B2', comment: 'Fix the total' };
  let pending = { id: 's1', mode: 'steer', text: 'New instruction', annotations: [annotation] }, consumed = 0;
  const steerManager = new RequestContext(source(steerThread), config());
  const steeringModel = { stream: async messages => {
    const inputs = messages.filter(m => m.role === 'user' && m.content === 'New instruction');
    assert.equal(inputs.length, 1);
    assert.deepEqual(inputs[0].annotations, [annotation]);
    return reply('done');
  } };
  await runAgentLoop({ model: steeringModel, tools: { definitions: () => [], execute: async () => '' }, messages: [], turn: steerTurn, maxSteps: 2,
    prepareRequest: (defs, extra, signal) => steerManager.prepare(steeringModel, defs, signal, extra) }, new Cancellation(), {
    event: () => { steerThread.messages[1].steps = steerTurn.steps; }, checkpoint: async () => {},
    steering: { peek: () => pending, consume: () => { pending = undefined; consumed++; } }
  });
  assert.equal(consumed, 1); assert.equal(steerTurn.steps[0].steering.text, 'New instruction');
  let annotationOnly = { id: 's3', mode: 'steer', text: '', annotations: [annotation] };
  await runAgentLoop({
    model: { stream: async messages => {
      assert.equal(messages.length, 1);
      assert.equal(messages[0].content, '');
      assert.deepEqual(messages[0].annotations, [annotation]);
      return reply('done');
    } },
    tools: { definitions: () => [], execute: async () => '' },
    messages: [], turn: { content: '', steps: [] }, maxSteps: 2
  }, new Cancellation(), {
    event: () => {}, checkpoint: async () => {},
    steering: { peek: () => annotationOnly, consume: () => { annotationOnly = undefined; } }
  });
  let kept = { id: 's2', mode: 'steer', text: 'keep me' };
  await assert.rejects(runAgentLoop({ model: steeringModel, tools: { definitions: () => [], execute: async () => '' }, messages: [], turn: { content: '', steps: [] }, maxSteps: 2,
    prepareRequest: async () => { throw Error('preparation failed'); } }, new Cancellation(), {
    event: () => {}, checkpoint: async () => {}, steering: { peek: () => kept, consume: () => { kept = undefined; } }
  }), /preparation failed/);
  assert.equal(kept.text, 'keep me');
  console.log('PASS steering preserves annotations, appears exactly once and stays queued on failed preparation');

  // No usage estimate from before compaction leaks into subsequent requests.
  const resetThread = fixture(), resetManager = new RequestContext(source(resetThread), config());
  await resetManager.prepare(summaryModel, [], new Cancellation());
  resetManager.recordResponse({ ...reply(''), usage: { status: 'complete', tokens: { input: 100, output: 1 } } });
  resetThread.messages[1].steps.push({ content: 'large '.repeat(4000), tools: [], uiValidation: '' });
  const reset = await resetManager.prepare(summaryModel, [], new Cancellation());
  assert.ok(resetThread.compaction); assert.equal(reset.context.source, 'estimate');
  console.log('PASS compaction invalidates earlier provider usage');
}
main().catch(error => { console.error(error); process.exitCode = 1; });
