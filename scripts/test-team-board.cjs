// Exercise on-demand task creation through the real session, repository and sidebar state.
const { load, Fixture, seed } = require('./session-fixture.cjs');
const assert = require('node:assert/strict');
const { ChatViewModel } = load('viewmodel/ChatViewModel');
const tools = request => request.tools.map(tool => tool.function.name);
const reply = content => ({ content, toolCalls: [] });
const call = (id, name, args) => ({ content: '', toolCalls: [{ id, type: 'function', function: { name, arguments: JSON.stringify(args) } }] });
(async () => {
  const data = seed(); data.threads[0].teamEnabled = false;
  const f = new Fixture(data), app = new ChatViewModel(); await app.initialize(f.session);
  f.session.setDraft('Hello'); await f.session.send();
  assert.ok(tools(f.provider.requests[0]).includes('team_task_create'));
  assert.ok(tools(f.provider.requests[0]).includes('subagent'));
  assert.equal(app.active.visibleSharedTasks.length, 0);
  assert.equal(JSON.parse(f.repository.saved).threads[0].teamEnabled, undefined);
  assert.equal(JSON.parse(f.repository.saved).threads[0].sharedTasks, undefined);

  f.provider.respond = async index => index === 1 ? call('create', 'team_task_create', { title: 'Verify inventory' }) : reply('Task recorded');
  f.session.setDraft('Track the inventory check'); await f.session.send();
  const task = app.active.visibleSharedTasks[0];
  assert.equal(task.title, 'Verify inventory');
  assert.equal(JSON.parse(f.repository.saved).threads[0].sharedTasks[0].id, task.id);

  const requests = f.provider.requests.length;
  f.provider.respond = async index => index === requests ? call('list', 'team_task_query', {}) :
    index === requests + 1 ? call('get', 'team_task_query', { task_id: task.id }) : reply('Checked tasks');
  f.session.setDraft('Read the saved task'); await f.session.send();
  const result = id => JSON.parse(f.provider.requests.at(-1).messages.find(m => m.role === 'tool' && m.toolCallId === id).content);
  assert.equal(result('list')[0].id, task.id);
  assert.equal(result('get').id, task.id);
  assert.equal(app.active.visibleSharedTasks[0].revision, task.revision);
  const prior = await f.repository.load(); prior.threads[0].teamEnabled = false;
  const restored = new Fixture(prior), restoredApp = new ChatViewModel(); await restoredApp.initialize(restored.session);
  assert.equal(restoredApp.active.visibleSharedTasks[0].id, task.id, 'Old off switches do not hide persisted work');
  restored.provider.respond = async index => index === 0 ? call('delete', 'team_task_update',
    { task_id: task.id, action: 'delete', revision: task.revision }) : reply('Task removed');
  restored.session.setDraft('Remove the task'); await restored.session.send();
  assert.equal(restoredApp.active.visibleSharedTasks.length, 0, 'Only deleted tasks no longer show a board');
  assert.equal(JSON.parse(restored.repository.saved).threads[0].sharedTasks[0].status, 'deleted');

  const failed = new Fixture(seed()), failedApp = new ChatViewModel(); await failedApp.initialize(failed.session);
  failed.repository.beforeSave = async data => {
    if (data.threads[0].sharedTasks?.length) { throw Error('Injected board save failure'); }
  };
  failed.provider.respond = async index => index === 0 ? call('failed-create', 'team_task_create', { title: 'Write failed' }) : reply('Could not save task');
  failed.session.setDraft('Track an item'); await failed.session.send();
  assert.equal(failedApp.active.visibleSharedTasks.length, 0);
  assert.equal(JSON.parse(failed.repository.saved).threads[0].sharedTasks, undefined);

  const readOnlyData = seed(); readOnlyData.productivity.options.readOnly = true;
  const readOnly = new Fixture(readOnlyData); await readOnly.session.initialize();
  readOnly.session.setDraft('List tasks'); await readOnly.session.send();
  assert.ok(!tools(readOnly.provider.requests[0]).includes('team_task_query'));
  console.log('PASS on-demand task board, persistence, old switch compatibility, deletion, failed saves and read-only tools');
})().catch(error => { console.error(error); process.exitCode = 1; });
