// View-model regression checks; ArkUI rendering is verified separately on device.
// Run: node scripts/test-chat-disclosures.cjs
const assert = require('node:assert/strict');
const { createEtsLoader } = require('./arkts-test.cjs');
const load = createEtsLoader({ decorators: true });
const { ThreadViewModel } = load('viewmodel/SessionViewModels');
const { buildTimeline } = load('model/ProcessPresentation');
const call = id => ({ call: { id, type: 'function', function: { name: 'read_file', arguments: '{}' } }, status: 'running', output: '' });
const message = id => ({ id, role: 'assistant', content: '', error: '', status: 'generating',
  steps: [{ content: '', reasoningContent: 'Inspecting files', tools: [call('read-1')] }] });
const data = { id: 'thread', title: 'test', updatedAt: 1, messages: [message('a'), message('b')] };
const thread = new ThreadViewModel(data);
const first = thread.messages[0];
const groupKey = buildTimeline(first.stepViews)[0].key;
const thought = first.disclosures.get('thinking-0');
const tool = first.disclosures.get('tool-read-1');
first.processOpen = true;
first.usageOpen = true;
thought.open = true; thought.limit = 8000;
tool.open = true; tool.limit = 12000;
tool.detailTab = 'raw'; tool.detailPage = 2;
const child = tool.children.get('child'); child.open = true; child.detailPage = 1;

// New streaming snapshots and later steps must not erase existing reading state.
data.messages[0].steps[0].tools[0].output = 'file output';
data.messages[0].steps[0].tools[0].status = 'complete';
data.messages[0].steps.push({ content: '', reasoningContent: 'Continue inspecting', tools: [call('read-2')] });
thread.update(data);
assert.equal(thread.messages[0], first);
assert.equal(buildTimeline(first.stepViews)[0].key, groupKey);
assert.equal(first.disclosures.get('tool-read-1'), tool);
assert.equal(tool.limit, 12000);
assert.equal(tool.detailTab, 'raw'); assert.equal(tool.detailPage, 2);
assert.equal(tool.children.get('child'), child); assert.equal(child.open, true); assert.equal(child.detailPage, 1);
assert.equal(first.disclosures.get('thinking-0').limit, 8000);
assert.equal(first.disclosures.get('thinking-0').open, true);
assert.equal(first.disclosures.get('tool-read-2').open, false);
console.log('PASS streaming updates and new tools preserve prior reading state');

// Whole-process folding retains the thought reading limit and tool details.
first.processOpen = false;
first.processOpen = true;
assert.equal(first.disclosures.get('thinking-0').limit, 8000);
assert.equal(first.disclosures.get('tool-read-1').open, true);
data.messages[0].status = 'complete';
data.messages[0].steps.push({ content: 'Final answer', tools: [] });
thread.update(data);
assert.equal(first.processOpen, true);
assert.equal(first.usageOpen, true);
assert.equal(first.disclosures.get('thinking-0'), thought);
console.log('PASS completion and re-access preserve explicit expansion choices');

// Identical tool IDs in another message and freshly loaded history are isolated.
assert.equal(thread.messages[1].disclosures.get('tool-read-1').open, false);
assert.equal(thread.messages[1].processOpen, false);
const reloaded = new ThreadViewModel(data);
assert.equal(reloaded.messages[0].processOpen, false);
assert.equal(reloaded.messages[0].usageOpen, false);
assert.equal(reloaded.messages[0].disclosures.get('thinking-0').limit, 0);
assert.equal(reloaded.messages[0].disclosures.get('thinking-0').open, false);
assert.equal(reloaded.messages[0].disclosures.get('tool-read-1').detailTab, 'result');
assert.equal(reloaded.messages[0].disclosures.get('tool-read-1').detailPage, 0);
assert.equal(Object.hasOwn(data.messages[0], 'disclosures'), false);
console.log('PASS message isolation and compact history defaults without persisted UI state');

// The composer tracks real execution, including silent and nested Linux commands.
const linuxThread = new ThreadViewModel({ ...data, messages: [] });
const linux = (transcript, status = 'running', output = '') => ({
  call: { id: 'reused', type: 'function', function: { name: 'run_linux', arguments: '{"source":"pwd"}' } },
  status, output, linuxTranscript: transcript
});
linuxThread.updateLinux('a', linux(undefined));
assert.equal(linuxThread.activeLinux, undefined);
linuxThread.updateLinux('a', linux(''));
const opened = linuxThread.activeLinux;
linuxThread.updateLinux('b', linux('unrelated', 'failed'));
assert.equal(linuxThread.activeLinux, opened);
linuxThread.updateLinux('a', linux('/work'));
assert.equal(opened.linuxTranscript, '/work');
linuxThread.updateLinux('a', linux('/work', 'complete', '{"exitCode":0}'));
assert.equal(linuxThread.activeLinux, undefined);
const stepWith = tool => [{ content: '', tools: [{ ...call('parent'), children: [tool] }] }];
const worker = (id, status, tool) => ({ id, status, turn: { steps: stepWith(tool) } });
const team = attempts => [{ id: 'team1', status: 'running', tasks: [{ task: { id: 'task1' }, attempts }] }];
const firstAttempt = worker('attempt1', 'running', linux('worker'));
linuxThread.syncLinuxTeams(team([firstAttempt]));
const workerSheet = linuxThread.activeLinux;
assert.equal(workerSheet.linuxTranscript, 'worker');
assert.equal(opened.status, 'complete');
assert.equal(opened.output, '{"exitCode":0}');
linuxThread.syncLinuxTeams(team([worker('attempt1', 'failed', linux('stderr', 'failed', '{"exitCode":7}')),
  worker('attempt2', 'running', linux('retry'))]));
assert.equal(workerSheet.status, 'failed');
assert.equal(workerSheet.output, '{"exitCode":7}');
assert.equal(linuxThread.activeLinux.linuxTranscript, 'retry');
linuxThread.syncLinuxTeams([]);
assert.equal(linuxThread.activeLinux, undefined);
linuxThread.updateLinux('removed-message', linux('live'));
linuxThread.update({ ...data, messages: [] });
assert.equal(linuxThread.activeLinux, undefined);
const live = { id: 'live-turn', role: 'assistant', status: 'generating', content: '', error: '', steps: stepWith(linux('ready')) };
linuxThread.updateTranscript({ start: 0, messages: [{ data: live, selected: 0, count: 1 }] });
const projectedSheet = linuxThread.activeLinux;
assert.equal(projectedSheet.linuxTranscript, 'ready');
linuxThread.updateMessageTool(live.id, 0, linux('streamed'), 'parent');
assert.equal(projectedSheet.linuxTranscript, 'streamed');
linuxThread.updateMessage({ ...live, status: 'complete', steps: stepWith(linux('streamed', 'complete')) });
assert.equal(projectedSheet.status, 'complete');
assert.equal(linuxThread.activeLinux, undefined);
console.log('PASS Linux composer activity, scoped receipts, team retries and lazy transcript updates keep the open sheet live');

const { LinuxWorkbenchState, linuxRecords, linuxArtifacts } = load('viewmodel/LinuxWorkbenchState');
const archive = new ThreadViewModel({ ...data, messages: Array.from({length: 40}, (_, index) => {
  const row = message('linux-' + index);
  row.steps[0].tools.push(linux('done', 'complete', '{"exitCode":0}'));
  return row;
}) });
const desk = new LinuxWorkbenchState();
const recent = linuxRecords(archive.records);
assert.equal(recent.length, 32);
assert.equal(recent[0].index, 39);
assert.equal(recent.at(-1).index, 8);
assert.equal(new Set(recent.map(record => record.id)).size, 32);
desk.select(archive, recent[0]);
assert.equal(desk.tab, 'tasks');
assert.equal(desk.selected, archive.messageAt(39).stepViews[0].tools[1]);
desk.bind(archive.id);
assert.ok(desk.selected, 're-rendering the same conversation must retain the open receipt');
desk.bind('another');
assert.equal(desk.selected, undefined);
assert.deepEqual(Array.from(linuxArtifacts('{"exitCode":0,"outputPath":"a.txt","bytes":0}'), f => f.path), ['a.txt']);
assert.deepEqual(Array.from(linuxArtifacts('{"exitCode":0,"outputs":[{"path":"a","bytes":5},{"path":"b","bytes":-1},null]}'), f => f.path), ['a']);
assert.equal(linuxArtifacts('{"exitCode":2,"outputPath":"not-committed","bytes":7}').length, 0);
assert.equal(linuxArtifacts('broken').length, 0);
console.log('PASS scoped Linux workbench selection, bounded history and published outputs');

const { summarizeUsage } = load('model/MessageUsage');
const { UsageStream } = load('model/Usage');
const usageRecord = tokens => ({ id: 'u', provider: 'p', model: 'm', startedAt: 1, durationMs: 800, status: 'complete', tokens });
// Unequal inputs must be weighted by tokens, not averaged across requests.
const combined = summarizeUsage([
  usageRecord({ input: 100, output: 20, cached: 90, reasoning: 5 }),
  usageRecord({ input: 900, output: 80, cached: 0 })
]);
assert.equal(combined.cacheHitRate, 9);
assert.equal(combined.durationMs, 1600);
assert.equal(combined.input + combined.output, 1100);
assert.equal(combined.reasoning, 5);
assert.equal(combined.reasoningReports, 1);
// Missing usage, missing cache fields and explicit zero have different meanings.
assert.equal(summarizeUsage([]).requests, 0);
assert.equal(summarizeUsage([undefined]).requests, 0);
assert.equal(summarizeUsage([usageRecord({ input: 10, output: 2, cached: 0 })]).cacheHitRate, 0);
assert.equal(summarizeUsage([usageRecord({ input: 0, output: 0, cached: 0 })]).cacheHitRate, undefined);
const partial = summarizeUsage([usageRecord({ input: 10, output: 2, cached: 5 }), usageRecord(undefined)]);
assert.equal(partial.cacheHitRate, undefined);
assert.equal(partial.reported, 1);
assert.equal(partial.requests, 2);
assert.equal(summarizeUsage([usageRecord({ input: 10, output: 2 })]).cacheHitRate, undefined);
assert.equal(summarizeUsage([usageRecord({ input: 10, output: 2, cached: 11 })]).cacheHitRate, undefined);
// Anthropic's input normalization must include both cache reads and writes once.
const stream = new UsageStream();
stream.push('data: {"message":{"usage":{"input_tokens":10,"output_tokens":0,"cache_read_input_tokens":90,"cache_creation_input_tokens":20}}}\n\n');
stream.push('data: {"usage":{"output_tokens":30}}\n\n');
const anthropic = summarizeUsage([usageRecord(stream.result())]);
assert.equal(anthropic.input, 120);
assert.equal(anthropic.output, 30);
assert.equal(anthropic.cacheWrite, 20);
assert.equal(anthropic.cacheHitRate, 75);
console.log('PASS usage weighting, missing fields, zero input and normalized cache accounting');
