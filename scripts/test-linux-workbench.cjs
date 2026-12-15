const assert = require('node:assert/strict');
const path = require('node:path');
const { createEtsLoader } = require('./arkts-test.cjs');

// Exercise the production editor, receipt and tool adapters with only the
// filesystem, native runtime and platform bindings replaced.
let nextId = 0, execute, write, captured;
const writes = [];
const { TextDecoder } = require('node:util');
const kits = {
  '@kit.ArkTS': { util: { generateRandomUUID: () => 'manual-' + ++nextId,
    TextDecoder: { create() {
    const decoder = new TextDecoder();
    return { decodeToString: (bytes, options) => decoder.decode(bytes, options) };
  } } } },
  testPlatform: {
    WorkspaceStore: class { pathFor(name) { return 'root/' + name; } },
    NativeWorkspaceFiles: class {
      constructor(name) { this.root = name; }
      isShared(name) { return name === 'shared' || name.startsWith('shared/'); }
      async list(path, signal, offset) {
        signal.check();
        return {path, entries: [{kind:'file',name:'plot.csv'}, {kind:'directory',name:'shared'},
          {kind:'symlink',name:'link'}], nextOffset:offset+3};
      }
      write(name, source, signal, guard) {
        writes.push([this.root, name, source, guard.version]);
        return write();
      }
    },
    Diagnostics: { log() {} },
    linuxRuntime: { runTool(context, job, files, signal, scope, progress, web) {
      captured = { job, root: files.root, scope, web };
      return execute(progress);
    } }
  }
};
const load = createEtsLoader({ decorators: true, kits, globals: { setTimeout, clearTimeout }, transform(file, source) {
  if (['NativeWorkspaceFiles', 'Diagnostics', 'WorkspaceStore', 'LinuxRuntime'].includes(path.basename(file, '.ets'))) {
    return 'Object.assign(exports, require("testPlatform"));';
  }
  return source;
} });
const { LinuxScript, linuxQuote, insertScriptKey, scriptLines, scriptLineLabel } = load('viewmodel/LinuxScript');
const { LinuxScriptActions } = load('viewmodel/LinuxScriptActions');
const { LinuxWorkbenchState, commandFrom, linuxReceiptQuote, linuxMappings, linuxRunDetails, linuxDuration, linuxInvocation } = load('viewmodel/LinuxWorkbenchState');
const { markdownBlocks, linuxCodeLanguage } = load('model/Markdown');
const { ToolFailure, ToolResultError } = load('model/ToolFailure');
const { Cancellation, RunCancelledError } = load('services/Cancellation');

async function main() {
  assert.equal(linuxDuration(875), '875 ms');
  assert.match(linuxDuration(11945), /^11\.9 /);
  for (const [name, expected] of [['python3', 'python'], ['PY', 'python'], ['sh', 'shell'], ['shell', 'shell'],
    ['bash title', 'shell'], ['js', ''], ['console', ''], ['', '']]) {
    const block = markdownBlocks('~~~' + name + '\nprint(42)\n~~~')[0];
    assert.equal(linuxCodeLanguage(block), expected);
  }
  assert.equal(linuxCodeLanguage(markdownBlocks('~~~python\nprint(42)')[0]), '');
  assert.equal(linuxCodeLanguage(markdownBlocks('~~~sh\n\n~~~')[0]), '');
  const quote = linuxQuote('Review', '\x1b[31mred\x1b[0m\r\n~~~\nend\x00');
  assert.equal(quote, 'Review\n\n~~~~text\nred\n~~~\nend\n~~~~');
  assert.ok(linuxQuote('Review', 'a'.repeat(9000) + 'end').length < 8100);
  assert.match(linuxQuote('Review', 'a'.repeat(9000) + 'end'), /end\n~~~$/);
  assert.equal(insertScriptKey('print', 5, 5, '()').cursor, 6);
  assert.equal(insertScriptKey('a猫b', 1, 2, '[]').text, 'a[猫]b');
  assert.equal(insertScriptKey('abc', 0, 0, 'Tab').text, '    abc');
  assert.equal(scriptLineLabel('single'), '1 行');
  assert.equal(scriptLineLabel('a\nb'), '2 行');
  const block = 'head\n猫\n    print(1)\nafter';
  const indented = insertScriptKey(block, 5, block.indexOf('after'), 'Tab');
  assert.equal(indented.text, 'head\n    猫\n        print(1)\nafter');
  assert.equal(indented.text.slice(indented.cursor, indented.selectedEnd), '    猫\n        print(1)');
  assert.equal(insertScriptKey(indented.text, indented.cursor, indented.selectedEnd, 'Outdent').text, block);
  assert.equal(insertScriptKey('x\n\ty', 3, 3, 'Outdent').cursor, 2);
  assert.equal(insertScriptKey('x\n  y', 2, 2, 'Outdent').text, 'x\ny');
  assert.equal(insertScriptKey('foo', 2, 2, 'Indent').cursor, 6);
  assert.equal(insertScriptKey('猫🙂b', 3, 3, '←').cursor, 1);
  assert.equal(insertScriptKey('猫🙂b', 1, 1, '→').cursor, 3);
  assert.equal(insertScriptKey('abc', 0, 2, '→').text, 'abc');
  assert.equal(insertScriptKey('abc', 0, 2, '→').cursor, 2);
  assert.equal(insertScriptKey('abc', 1, 3, '←').cursor, 1);
  assert.equal(insertScriptKey('abc', 0, 0, '←').cursor, 0);
  assert.equal(insertScriptKey('abc', 3, 3, '→').cursor, 3);
  let nested = { text: '', cursor: 0 };
  for (const key of ['()', '[]', "''", '$']) {
    nested = insertScriptKey(nested.text, nested.cursor, nested.cursor, key);
  }
  assert.equal(nested.text, "(['$'])");
  assert.equal(nested.cursor, 4);
  const parameterized = LinuxScript.fromCommand({ language: 'python', source: 'pass', args: { n: 42 } });
  assert.equal(parameterized.job().args.n, 42);
  parameterized.parameters = '[42]';
  assert.throws(() => parameterized.job());
  assert.ok(parameterized.configError('args'));
  parameterized.parameters = JSON.stringify({text: '猫'.repeat(6000)});
  assert.match(parameterized.configError('args'), /16 KiB/);
  for (const part of ['x', '猫', '🎨', '%20']) {
    const count = Math.floor((16384 - Buffer.byteLength('{"x":""}')) / Buffer.byteLength(part));
    parameterized.parameters = JSON.stringify({x: part.repeat(count)});
    assert.equal(parameterized.configError('args'), '');
    parameterized.parameters = JSON.stringify({x: part.repeat(count + 1)});
    assert.match(parameterized.configError('args'), /16 KiB/);
  }
  parameterized.parameters = '{}';
  assert.equal(parameterized.configError('args'), '');
  for (const paths of ['../secret', 'a\na', 'a\na/b', Array.from({ length: 25 }, (_, i) => 'file' + i).join('\n')]) {
    parameterized.inputs = paths;
    assert.ok(parameterized.configError('inputs'));
    assert.equal(parameterized.configError('outputs'), '');
    assert.throws(() => parameterized.job());
  }
  assert.equal(commandFrom('{"script":"main.py"}').language, 'python');
  const isolated = LinuxScript.fromCommand({ session: 'terminal', language: 'shell', source: 'pwd' });
  assert.equal(isolated.job().session, 'workspace');
  assert.equal(isolated.destination(), 'main.sh');
  assert.throws(() => LinuxScript.fromCommand({ language: 'other', source: 'false' }));
  assert.throws(() => LinuxScript.fromCommand({ language: 'shell', source: 'false', inputPaths: 'bad' }));
  assert.throws(() => LinuxScript.fromCommand({ language: 'shell', source: 'false', outputPaths: ['a\nb'] }));
  const legacy = LinuxScript.fromCommand({ language: 'python', source: 'print(42)', inputPath: 'a', outputPath: 'b' });
  assert.equal(legacy.job().inputPath, 'a');
  assert.equal(legacy.job().outputPath, 'b');
  assert.deepEqual(Array.from(linuxMappings(legacy.job())), ['a → /work/input', '/work/output → b']);
  assert.throws(() => legacy.addInput('more'));
  legacy.source = 'x'.repeat(32769);
  assert.throws(() => legacy.job());
  const sampleSource = 'text = """Hello\n\n世界"""\nprint(text)\n';
  const lines = scriptLines(sampleSource, 'python');
  assert.equal(lines.map(line => line.map(token => token.text).join('')).join('\n'), sampleSource);
  assert.equal(lines[2][0].kind, 'syntax-string');
  const example = new LinuxScript();
  example.example();
  assert.equal(example.path, 'query.py');
  assert.equal(example.job().language, 'python');
  assert.ok(example.source.split('\n').every(line => line.length < 32), 'samples fit small terminals');
  example.example(true);
  assert.equal(example.outputs, '', 'an example cannot replace a nonempty draft');
  const csv = new LinuxScript();
  csv.example(true);
  assert.equal(csv.path, 'export.py');
  const named = new LinuxScript();
  named.path = 'reports/feb.py';
  named.example(true);
  assert.equal(named.path, 'reports/feb.py', 'an example must keep the draft name');
  const system = new LinuxScript();
  system.chooseLanguage('shell');
  system.example();
  assert.equal(system.destination(), 'system.sh');
  assert.equal(csv.job().outputPath, 'report.csv');
  assert.match(csv.job().source, /Path\('output'\)/);
  assert.equal(csv.job().session, 'workspace');
  assert.equal(linuxRunDetails(JSON.stringify(csv.job())), '/work/output → report.csv');
  csv.addInput('report.csv');
  assert.match(csv.configError('outputs'), /report\.csv/);
  assert.throws(() => csv.job(), { code: 'INVALID_ARGUMENTS' });
  csv.outputs = 'report-2.csv';
  assert.equal(csv.configError('outputs'), '');
  assert.equal(csv.job().outputPath, 'report-2.csv');
  const exportsDesk = new LinuxWorkbenchState();
  exportsDesk.bind('a', 'workspace');
  const repeated = new LinuxScript();
  repeated.example(true);
  repeated.outputs = 'reports/daily.csv';
  const recordOutput = (name) => exportsDesk.start({ status: 'running', call: { id: name,
    function: { arguments: JSON.stringify({ outputPath: name }) } } });
  assert.equal(exportsDesk.suggestOutput(repeated, []), '');
  assert.equal(exportsDesk.suggestOutput(repeated, ['reports/daily.csv', 'reports/daily-2.csv']), 'reports/daily-3.csv');
  recordOutput('reports/daily.csv');
  assert.equal(exportsDesk.suggestOutput(repeated, []), 'reports/daily-2.csv');
  recordOutput('reports/daily-2.csv');
  repeated.addInput('reports/daily-3.csv');
  assert.equal(exportsDesk.suggestOutput(repeated, []), 'reports/daily-4.csv');
  assert.equal(repeated.outputs, 'reports/daily.csv', 'a suggested copy must not mutate the draft');
  const copy = repeated.withOutput('reports/new.csv');
  assert.equal(JSON.stringify(copy.job()), JSON.stringify({ ...repeated.job(), outputPath: 'reports/new.csv' }));
  copy.outputs = 'reports/daily-3.csv';
  assert.match(copy.configError('outputs'), /daily-3/);
  assert.equal(repeated.outputs, 'reports/daily.csv');
  repeated.outputs = 'reports/daily-2.csv';
  assert.equal(exportsDesk.suggestOutput(repeated, []), 'reports/daily-4.csv');
  repeated.singleOutput = false;
  assert.equal(exportsDesk.suggestOutput(repeated, []), '', 'multi-file paths are part of the script');
  repeated.singleOutput = true;
  exportsDesk.bind('b', 'workspace');
  assert.equal(exportsDesk.suggestOutput(repeated, []), '', 'another thread must not disclose prior filenames');
  assert.equal(linuxRunDetails('{"action":"daily"}'), '工具 ID\ndaily');
  assert.equal(linuxRunDetails('{"action":"daily","args":{"count":2}}'), '工具 ID\ndaily\n\n工具调用参数\n{\n  "count": 2\n}');
  assert.equal(linuxRunDetails('{"script":"scripts/a.py","skill":"table","inputPath":"x.csv"}'),
    'Skill\ntable\n\n脚本路径\nscripts/a.py\n\nx.csv → /work/input');
  assert.equal(linuxRunDetails('{"legacy":true}'), '{"legacy":true}');
  assert.equal(linuxInvocation(commandFrom('{"script":"reports/month.py"}')), '工作区 · Python');
  assert.equal(linuxInvocation(commandFrom('{"skill":"table","script":"scripts/a.sh"}')), 'Skill · Shell');
  assert.equal(linuxInvocation(commandFrom('{"language":"shell","session":"terminal"}')), 'Linux 终端');
  assert.equal(linuxInvocation(commandFrom('{"action":"total"}')), 'Linux 工具');
  assert.equal(linuxRunDetails('{"source":"print(42)"}'), '');
  assert.match(linuxRunDetails('{"source":"pass","args":{"count":2}}'), /TINYBOT_ARGS[\s\S]*"count": 2/);
  const script = LinuxScript.fromFile('demo.py', 'print(42)', 'v1');
  assert.ok(!script.dirty());
  script.addInput('data/a.csv');
  script.addInput('data/a.csv');
  script.addInput('data/b.csv');
  assert.equal(script.hasInput('data/a.csv'), true);
  assert.equal(script.hasInput('a.csv'), false);
  assert.throws(() => script.addInput('data'), 'a directory cannot shadow a file');
  assert.throws(() => script.addInput('../outside'));
  script.outputs = 'summary.csv\nplot.png';
  assert.equal(script.fileCount(), 4);
  assert.deepEqual(Array.from(script.job().inputPaths), ['data/a.csv', 'data/b.csv']);
  assert.ok(script.sameJob(LinuxScript.fromCommand(script.job())));
  script.chooseLanguage('shell');
  assert.equal(script.destination(), 'demo.sh');
  assert.equal(script.writeVersion(script.destination()), null);
  assert.throws(() => script.writeVersion('demo.py'));
  script.chooseLanguage('python');
  assert.equal(script.writeVersion(script.destination()), 'v1');

  const desk = new LinuxWorkbenchState();
  const context = { getApplicationContext: () => ({ filesDir: 'private' }) };
  const app = { active: { id: 'one' }, activeWorkspaceId: 'alpha', activeProject: { sharedFolders: [] },
    productivity: { options: { readOnly: false } }, projects: [], canQueueInput: true };
  desk.bind('one', 'alpha');
  desk.tab = 'script';
  desk.script.parameters = '{"city":"Singapore"}';
  assert.equal(desk.script.hasDraft(), true, 'new script must warn even for an args-only draft');
  desk.script.section = 'web';
  assert.equal(desk.back(), true);
  assert.equal(desk.script.section, '');
  assert.equal(desk.script.parameters, '{"city":"Singapore"}');
  desk.script.insertToolExample();
  assert.equal(desk.script.parameters, '{"city":"Singapore"}', 'A sample must not replace existing parameters');
  const tool = new LinuxScript();
  tool.insertToolExample();
  assert.equal(tool.destination(),'total.py');
  assert.equal(tool.job().args.count,3);
  assert.equal(tool.job().args.discount,false);
  const submitted = LinuxScript.fromCommand(tool.job());
  assert.ok(tool.sameJob(submitted), 'Formatted JSON stays attached to the original draft');
  submitted.path = 'different.py';
  assert.equal(tool.sameJob(submitted), false, 'Do not reuse a saved version for another path');
  submitted.parameters = '{';
  submitted.path = tool.path;
  assert.equal(tool.sameJob(submitted), false, 'A malformed draft cannot bypass replacement confirmation');
  assert.match(tool.source,/TINYBOT_ARGS/);
  desk.script.section='actions'; desk.script.toolId='lx-total';
  assert.ok(desk.back());
  assert.equal(desk.script.section,'actions');
  assert.equal(desk.script.toolId,'');
  assert.ok(desk.back());
  assert.equal(desk.script.section,'');
  desk.script.addInput('report.csv');
  assert.equal(desk.back(), true);
  assert.equal(desk.script.filesOpen, false);
  assert.equal(desk.back(), false);
  desk.edit(script);
  const actions = new LinuxScriptActions(context, app, desk);
  const listing = await actions.listInputs('', new Cancellation(), 0);
  assert.deepEqual(Array.from(listing.entries, e => e.name), ['plot.csv']);
  assert.equal(listing.nextOffset, 3);
  const aborted = new Cancellation();
  aborted.cancel();
  await assert.rejects(actions.listInputs('', aborted, 0), RunCancelledError);
  assert.throws(() => new LinuxScriptActions(context, { ...app, activeWorkspaceId: 'changed' }, desk));
  assert.throws(() => new LinuxScriptActions(context, { ...app, canQueueInput: false }, desk));
  assert.throws(() => new LinuxScriptActions(context, { ...app, productivity: {options: {readOnly: true}} }, desk));
  let finish;
  write = () => new Promise(resolve => { finish = resolve; });
  script.source = 'print(7)';
  const saving = actions.save(script);
  assert.equal(script.saving, true);
  script.source = 'print(8)';
  finish({version: 'v2'});
  await saving;
  assert.deepEqual(writes[0], ['root/alpha', 'demo.py', 'print(7)', 'v1']);
  assert.ok(script.dirty(), 'edits made during save must stay unsaved');
  assert.equal(script.version, 'v2');
  script.path = 'shared/test.py';
  await assert.rejects(actions.save(script));
  assert.equal(writes.length, 1);
  script.path = 'other.py';
  write = () => { throw new ToolFailure('FS_NOT_OBSERVED', 'exists', 'read_file'); };
  await assert.rejects(actions.save(script));
  assert.equal(writes.at(-1)[3], null);
  assert.equal(script.version, 'v2');
  assert.equal(script.saving, false);
  execute = async progress => {
    const cat = Buffer.from('猫');
    progress(cat.subarray(0, 1));
    progress(cat.subarray(1));
    return new Promise(resolve => { finish = resolve; });
  };
  const result = actions.run(desk, script);
  const receipt = desk.selected;
  assert.equal(receipt.status, 'running');
  assert.equal(captured.job.session, 'workspace');
  assert.equal(captured.job.callId, receipt.call.id);
  assert.equal(desk.selectedRun.path, 'other.py');
  assert.ok(!receipt.call.function.arguments.includes('other.py'), 'draft names stay out of the sandbox command');
  script.path = 'changed.py';
  assert.equal(desk.selectedRun.path, 'other.py', 'renaming the editor does not change a running task');
  assert.equal(captured.root, 'root/alpha');
  assert.equal(captured.scope.threadId, 'one');
  desk.bind('two', 'alpha');
  desk.script.source = 'second';
  assert.equal(desk.recentRuns().length, 0);
  desk.inspectRun(receipt.call.id);
  assert.equal(desk.selectedRun, undefined, 'another thread cannot open a historical run');
  finish({exitCode:0, outputs:[{path:'summary.csv', bytes:5}]});
  assert.equal(await result, true);
  assert.equal(desk.selected, undefined);
  assert.equal(receipt.status, 'complete');
  assert.equal(receipt.linuxTranscript, '猫');
  assert.equal(desk.script.source, 'second');
  desk.bind('one', 'beta');
  assert.equal(desk.script.source, '');
  desk.bind('one', 'alpha');
  assert.equal(desk.script, script);
  assert.equal(desk.recentRuns()[0].execution, receipt);
  desk.inspectRun(receipt.call.id);
  assert.equal(desk.selectedRun.path, 'other.py');
  assert.equal(desk.selected, receipt);
  desk.inspect('one', { call: receipt.call });
  assert.equal(desk.selectedRun, undefined, 'reusing a call ID cannot turn an agent task into a manual run');
  assert.ok(desk.recentRuns()[0].elapsedMs >= 0);
  assert.ok(script.sameJob(LinuxScript.fromCommand(commandFrom(receipt.call.function.arguments))));
  assert.match(linuxReceiptQuote(receipt), /\/work\/outputs\/summary\.csv/);
  execute = async () => { throw new ToolResultError('{"exitCode":2,"stderr":"invalid"}'); };
  await actions.run(desk, script);
  assert.equal(desk.selected.status, 'failed');
  assert.match(linuxReceiptQuote(desk.selected), /invalid/);
  execute = async () => { throw new RunCancelledError(); };
  await actions.run(desk, script);
  assert.equal(desk.selected.status, 'interrupted');
  assert.equal(desk.back(), true);
  assert.equal(desk.selected, undefined);
  assert.equal(desk.tab, 'tasks');
  assert.equal(desk.back(), false);
  execute = () => new Promise(resolve => { finish = resolve; });
  const web = {address:'127.0.0.1',hostPort:8080,guestPort:8000};
  const stillRunning = actions.run(desk, script, web);
  assert.equal(captured.web, web);
  assert.equal(desk.recentRuns()[0].web, true);
  assert.equal(JSON.parse(desk.selected.call.function.arguments).web, undefined, 'Replaying a script does not publish it');
  const running = desk.selected;
  execute = async () => ({ exitCode: 0 });
  for (let i = 0; i < 18; i++) { await actions.run(desk, script); }
  assert.equal(desk.recentRuns().length, 17);
  assert.equal(desk.recentRuns().at(-1).execution, running, 'running jobs remain controllable');
  finish({exitCode:0});
  await stillRunning;
  assert.equal(desk.recentRuns().length, 16);
  console.log('PASS Linux script editing, guard versions, job ownership, streaming receipts, cancellation and assistant excerpts');
}
main().catch(error => { console.error(error); process.exitCode = 1; });
