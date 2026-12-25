// Deterministic request-boundary integration tests. No device, network or paid model calls.
const assert = require('node:assert/strict');
const { createEtsLoader } = require('./arkts-test.cjs');
const load = createEtsLoader({ globals: { setTimeout, clearTimeout, console } });
const { RequestContext } = load('services/RequestContext');
const { contextBreakdown, draftBreakdown } = load('model/ContextBreakdown');
const { threadEntries, projectedHistory } = load('model/ContextProjection');
const { sessionContextSource } = load('services/SessionContext');
const { estimateTextTokens, estimateContextTokens, planContextCompaction } = load('model/ConversationContext');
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
async function checkCompactionLimits() {
  const thread = fixture();
  thread.messages[1].steps.push({ content: 'x'.repeat(3000), tools: [], uiValidation: '' });
  const manager = new RequestContext(source(thread), config());
  let calls = 0;
  const model = { stream: async () => { calls++; return reply('done'); } };
  await manager.prepare(model, [], new Cancellation());
  for (const input of [6143, 6144]) {
    manager.recordResponse({ ...reply('ok'), usage: { status: 'complete', tokens: { input, output: 1 } } });
    const result = await manager.prepare(model, [], new Cancellation());
    assert.equal(result.context.compactionReason, input === 6144 ? 'threshold' : undefined);
  }
  assert.equal(calls, 1);
  const single = fixture();
  single.messages[0].content = '中'.repeat(3200);
  const original = new RequestContext(source(single), config());
  assert.ok((await original.prepare(model, [], new Cancellation())).context.tokens > 6144);
  await assert.rejects(original.prepare(model, [], new Cancellation(), [], true), /没有可压缩/);
  single.messages[1].steps.push({ content: 'ok', tools: [], uiValidation: '' });
  const disabled = new RequestContext(source(single), { ...config(), autoCompact: false });
  await disabled.prepare(model, [], new Cancellation());
  assert.equal(calls, 1);
  const unchanged = await original.prepare(model, [], new Cancellation());
  assert.ok(calls > 1, 'The oversized prefix can take multiple summary batches');
  assert.equal(single.compaction, undefined);
  assert.equal(unchanged.messages.find(m => m.role === 'user').content, single.messages[0].content);
  const unchangedCalls = calls;
  await original.prepare(model, [], new Cancellation());
  assert.equal(calls, unchangedCalls);
  await assert.rejects(original.prepare({ stream: async () => reply('  ') }, [], new Cancellation(), [], true), /摘要为空/);
  single.messages[0].content = '中'.repeat(4200);
  await assert.rejects(disabled.prepare(model, [], new Cancellation()), /超过预算/);
  console.log('PASS automatic compaction starts at 75%, bypasses unhelpful replacements and respects the off switch');

  for (const limit of [65536, 8192]) {
    const long = fixture();
    long.messages[1].steps.push({ content: '中'.repeat(57000), tools: [], uiValidation: '' });
    const cfg = { ...config(), contextWindow: 200000, modelLimits: { maxOutputTokens: limit === 65536 ? 100000 : limit } };
    const summary = limit === 65536 ? '中'.repeat(33000) : '中'.repeat(2049);
    const compact = new RequestContext(source(long), cfg);
    const result = await compact.prepare({ stream: async (messages, tools, signal, onText, options) => {
      assert.equal(options.maxOutputTokens, limit);
      assert.ok(estimateContextTokens(messages, tools) + options.maxOutputTokens <= cfg.contextWindow);
      return reply(summary);
    } }, [], new Cancellation(), [], true);
    assert.equal(result.context.compactionReason, 'manual');
    const data = emptyData(); data.threads = [long]; data.activeThreadId = long.id;
    const restored = parseAppData(JSON.stringify(data)).threads[0];
    assert.equal(restored.compaction.summary, summary);
    assert.equal(restored.messages[1].steps[0].content, long.messages[1].steps[0].content);
  }
  console.log('PASS 65536 output cap, model limits and reloading summaries above both former cutoffs');

  const small = fixture();
  small.messages.unshift(...['user', 'assistant'].map((role, i) => ({
    id: 'old' + i, role, content: 'x'.repeat(10500), status: 'complete', error: ''
  })));
  const batches = [];
  const summary = '中'.repeat(2049);
  const prepared = await new RequestContext(source(small), config()).prepare({
    stream: async (messages, tools, signal, onText, options) => {
      const payload = JSON.parse(messages[1].content);
      assert.equal(payload.previousSummary, batches.length ? summary : '');
      assert.ok(options.maxOutputTokens > 0 && estimateContextTokens(messages) + options.maxOutputTokens <= 8192);
      batches.push(payload.conversation);
      return reply(summary);
    }
  }, [], new Cancellation());
  assert.ok(batches.length > 1);
  assert.equal(small.compaction.summary, summary);
  assert.ok(prepared.context.tokens < 6144);
  console.log('PASS an 8192-token window can carry the previous 2049-character summary into the next batch');
}
async function checkCompactionCooldown() {
  const { Diagnostics } = load('model/Diagnostics');
  const cfg = { ...config(), contextWindow: 100000 };
  const thread = fixture();
  const step = { content: '', tools: [], uiValidation: '' };
  thread.messages[1].steps.push(step);
  const notices = [];
  const src = source(thread);
  src.progress = message => notices.push(message);
  const manager = new RequestContext(src, cfg);
  const overhead = manager.inspect([]).context.tokens;
  function setUsage(tokens) {
    step.content = 'x'.repeat(3 * (tokens - overhead));
    assert.equal(manager.inspect([]).context.tokens, tokens);
  }
  let attempts = 0;
  const broken = { stream: async () => { attempts++; throw Error('summary unavailable'); } };
  const prepare = (ctx = manager, manual = false, recovery = false) =>
    ctx.prepare(broken, [], new Cancellation(), [], manual, recovery);
  Diagnostics.start();
  setUsage(75000);
  const before = JSON.stringify(thread);
  const initial = await prepare();
  assert.equal(JSON.stringify(thread), before);
  assert.equal(initial.context.compactionReason, undefined);
  assert.ok(initial.messages.some(m => m.content === step.content));
  assert.match(notices.at(-1), /summary unavailable/);
  const warnings = Diagnostics.snapshot().logging.records.filter(r => r.log.event === 'compaction_failed');
  Diagnostics.stop();
  assert.equal(warnings.length, 1);
  assert.equal(warnings[0].log.fields.tokens, 75000);
  assert.ok(!JSON.stringify(warnings).includes('summary unavailable'));
  for (const [tokens, total] of [[75000, 1], [79999, 1], [80000, 2], [92000, 3], [94999, 3],
    [95000, 4], [95001, 4], [99999, 4]]) {
    setUsage(tokens);
    await prepare(new RequestContext(source(thread), cfg));
    assert.equal(attempts, total, 'summary attempts at ' + tokens);
  }
  await assert.rejects(prepare(manager, true), /summary unavailable/);
  await assert.rejects(prepare(manager, false, true), /summary unavailable/);
  assert.equal(attempts, 6);
  setUsage(100001);
  await assert.rejects(prepare(), /summary unavailable/);
  setUsage(74000); await prepare();
  setUsage(75000); await prepare();
  assert.equal(attempts, 8);
  await prepare(new RequestContext(source(JSON.parse(JSON.stringify(thread))), cfg));
  await prepare(new RequestContext(src, { ...cfg, model: 'other' }));
  assert.equal(attempts, 10);
  console.log('PASS failed summaries keep the original request, retry at +5 points or entering 95%, and isolate live conversations and models');

  const single = fixture();
  single.messages[1].steps.push({ content: 'x'.repeat(230000), tools: [], uiValidation: '' });
  const singleManager = new RequestContext(source(single), cfg);
  const cancel = new Cancellation();
  await assert.rejects(singleManager.prepare({ stream: async () => { cancel.cancel(); throw Error('aborted'); } }, [], cancel), /停止/);
  const badSave = new RequestContext(source(single, async () => { throw Error('save failed'); }), cfg);
  await assert.rejects(badSave.prepare({ stream: async () => reply('short') }, [], new Cancellation()), /save failed/);
  assert.equal(single.compaction, undefined);
  let summaries = 0;
  const slight = { stream: async () => { summaries++; return reply('x'.repeat(226000)); } };
  const saved = await singleManager.prepare(slight, [], new Cancellation());
  assert.ok(saved.context.tokens > 75000 && saved.context.tokens < 77000);
  assert.equal(saved.context.compactionReason, 'threshold');
  single.messages[1].steps.push({ content: 'more work', tools: [], uiValidation: '' });
  await singleManager.prepare(slight, [], new Cancellation());
  assert.equal(summaries, 1);
  console.log('PASS small reductions cool down while cancellation and persistence errors remain fatal');
}

async function checkSessionCooldown() {
  const { Fixture, seed } = require('./session-fixture.cjs');
  const data = seed();
  data.threads[0].messages.push(...['user', 'assistant'].map((role, i) => ({
    id: 'old' + i, role, content: 'x'.repeat(36000), status: 'complete', error: ''
  })));
  const f = new Fixture(data);
  let replies = 0, summaries = 0;
  const executed = [];
  f.resources.agentTools = {
    definitions: () => [{ type: 'function', function: { name: 'check', description: 'test', parameters: { type: 'object', properties: {} } } }],
    execute: async tool => { executed.push(tool.id); return 'done'; }
  };
  await f.session.initialize();
  f.provider.respond = async index => {
    if (f.provider.requests[index].usageOrigin?.purpose === 'compaction') {
      summaries++;
      return reply('  ');
    }
    replies++;
    return replies < 3 ? reply('check', [call('t' + replies, 'check', { id: replies })]) : reply('done');
  };
  for (const text of ['first', 'next']) {
    f.session.setDraft(text);
    await f.session.send();
    const active = f.session.snapshot().threads[0];
    assert.equal(active.messages.at(-1).status, 'complete', f.session.state.error);
    assert.equal(active.compaction, undefined);
  }
  assert.equal(summaries, 1);
  assert.equal(replies, 4);
  assert.deepEqual(executed, ['t1', 't2']);
  console.log('PASS one failed summary across three tool-loop requests and the next user message, without replaying tools');
}
async function main() {
  await checkCompactionLimits();
  await checkCompactionCooldown();
  await checkSessionCooldown();
  // A checkpoint may begin inside a turn. Retaining a later step still charges
  // the original user anchor, even though that entry predates the checkpoint.
  const part = (id, step, role, content) => ({ messageId: id, step, messages: role ? [{ role, content }] : [] });
  const compactEntries = [part('a', undefined, 'user', '123456789'), part('a', 0, 'assistant', 'old'),
    part('a', 1), part('a', 2, 'tool', 'receipt'), part('a', 3, 'assistant', '猫'),
    part('b', undefined, 'user', 'abc'), part('b', 0, 'assistant', 'ok'), part('b', 1)];
  const checkpoint = { firstKeptMessageId: 'a', firstKeptStep: 0, summary: 'past' };
  for (const start of [0, 1]) {
    for (let budget = 0; budget <= 95; budget++) {
      const plan = planContextCompaction(compactEntries, start ? checkpoint : undefined, budget, 100);
      // Enumerate legal boundaries independently and compare against the
      // estimator on the *actual retained messages*, including an in-turn anchor.
      const boundaries = compactEntries.slice(start + 1).filter((entry, offset) => {
        const removed = compactEntries.slice(start, start + offset + 1).flatMap(e => e.messages);
        return removed.some(m => ['assistant', 'tool'].includes(m.role)) && (entry.messages.length || entry === compactEntries.at(-1));
      });
      const expected = boundaries.find(entry => {
        const history = compactEntries.slice(compactEntries.indexOf(entry)).flatMap(e => e.messages);
        const anchor = entry.step === undefined ? [] : compactEntries.find(e => e.messageId === entry.messageId && e.step === undefined).messages;
        return estimateContextTokens(anchor.concat(history)) - 3 <= budget;
      }) || boundaries.at(-1);
      assert.equal(plan.firstKeptMessageId, expected.messageId);
      assert.equal(plan.firstKeptStep, expected.step);
    }
  }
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
  assert.ok(requests.every(messages => estimateContextTokens(messages, tools.definitions()) <= 8192));
  thread.messages[1].status = 'complete';
  const data = emptyData(); data.threads = [thread]; data.activeThreadId = thread.id;
  const restored = parseAppData(JSON.stringify(data)).threads[0]; validateCompaction(restored.compaction, restored);
  const replay = projectedHistory(threadEntries(restored), restored.compaction);
  assert.ok(replay.some(m => m.content === 'done')); assert.ok(replay.some(m => m.content.includes('Never repeat writes')));
  assert.equal(restored.messages[1].steps[0].tools[0].output, 'receipt write1');
  console.log('PASS mid-turn compaction, exact user anchor, no repeated side effects, complete transcript survives reload');

  // Huge results stay byte-for-byte in the transcript and reach the model verbatim; nothing is projected.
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
