// Real session -> repository contract -> view-model projection; selections commit with submitted messages.
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const assert = require('node:assert/strict');
const studio = process.env.DEVECO_STUDIO_HOME || path.join(process.env.ProgramFiles, 'Huawei/DevEco Studio');
const ts = require(path.join(studio, 'sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'));
const root = path.resolve(__dirname, '../entry/src'), cache = new Map();
function load(file) {
  file = path.resolve(file.endsWith('.ets') ? file : file + '.ets');
  if (cache.has(file)) return cache.get(file);
  const exports = {}; cache.set(file, exports);
  let source = fs.readFileSync(file, 'utf8');
  if (file.endsWith('SessionService.test.ets')) source += '\nexport { Fixture, seed };';
  vm.runInNewContext(ts.transpileModule(source, { compilerOptions: {
    module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021, experimentalDecorators: true
  } }).outputText, { exports, Observed: cls => cls, setTimeout, clearTimeout, console, require: id => {
    if (id === '@ohos/hypium') return {};
    if (!id.startsWith('.')) throw Error('Unexpected platform dependency ' + id);
    return load(path.resolve(path.dirname(file), id));
  } }, { filename: file });
  return exports;
}
const { Fixture, seed } = load(path.join(root, 'test/SessionService.test'));
const { ChatViewModel, MessageViewModel } = load(path.join(root, 'main/ets/viewmodel/ChatViewModel'));
const tools = request => request.tools.map(tool => tool.function.name);
(async () => {
  const f = new Fixture(seed()), app = new ChatViewModel(); await app.initialize(f.session);
  const writes = f.repository.writes.length;
  assert.equal(await app.setTeamEnabled(true), true);
  assert.equal(app.active.teamEnabled, true);
  assert.equal(JSON.parse(f.repository.saved).threads[0].teamEnabled, true);
  assert.equal(f.repository.writes.length, writes + 1);
  assert.equal(f.provider.requests.length, 0);
  const restored = new Fixture(await f.repository.load()); await restored.session.initialize();
  assert.equal(restored.session.state.phase, 'idle');
  assert.equal(restored.session.snapshot().threads[0].teamEnabled, true);

  f.session.setDraft('Team task'); await f.session.send();
  assert.ok(tools(f.provider.requests[0]).includes('team_task_create'));
  assert.ok(tools(f.provider.requests[0]).includes('subagent'));
  assert.equal(await app.setTeamEnabled(false), true);
  f.session.setDraft('Ordinary task'); await f.session.send();
  assert.ok(!tools(f.provider.requests[1]).includes('team_task_create'));
  assert.ok(tools(f.provider.requests[1]).includes('subagent'));
  assert.equal(JSON.parse(f.repository.saved).threads[0].teamEnabled, false);

  f.repository.beforeSave = async () => { throw Error('Injected save failure'); };
  assert.equal(await app.setTeamEnabled(true), false);
  assert.equal(app.active.teamEnabled, false);
  assert.equal(JSON.parse(f.repository.saved).threads[0].teamEnabled, false);
  assert.equal(f.provider.requests.length, 2);

  const slash = new Fixture(); await slash.session.initialize();
  slash.session.setDraft('/team'); await slash.session.send();
  assert.equal(JSON.parse(slash.repository.saved).threads[0].teamEnabled, true);
  assert.equal(slash.provider.requests.length, 0);
  console.log('PASS Team persists without a model call, toggles only the task board, and rolls back on save failure');
})().catch(error => { console.error(error); process.exitCode = 1; });
