const { showNotice } = require('./arkts-test.cjs').createEtsLoader()('common/Toast');
// Exercise the built sidebar against real session/view-model data; rendering is checked on device.
const { load, Fixture, seed } = require('./session-fixture.cjs');
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const assert = require('node:assert/strict');
const root = path.resolve(__dirname, '..');
const { ts, compileScript } = require('./arkts-test.cjs');
const source = path.join(root, 'entry/src/main/ets/views/ThreadList.ets');
const emitted = path.join(root, 'entry/build/default/cache/default/default@CompileArkTS/esmodule/debug/entry/src/main/ets/views/ThreadList.ts');
assert.ok(fs.statSync(emitted).mtimeMs >= fs.statSync(source).mtimeMs, 'Build before testing');
const tree = ts.createSourceFile(emitted, fs.readFileSync(emitted, 'utf8'), ts.ScriptTarget.Latest, true);
const cls = name => tree.statements.find(n => ts.isClassDeclaration(n) && n.name.text === name);
const methods = ['filtered', 'grouped', 'matchesFilter', 'threadProject', 'sections', 'section', 'sectionThreads', 'sectionTitle', 'groupOpen', 'visibleCount', 'loadMore',
  'toggleGroup', 'onActivePath', 'lastBranch'];
const globals = { showNotice, exports: {}, t: key => key, Motion: { medium: 220, standard: 'ease' }, Diagnostics: { log() {} } };
globals.DEEPSEEK_IMPORT_GROUP = load('model/DeepSeekImport').DEEPSEEK_IMPORT_GROUP;
vm.runInNewContext(compileScript(`${cls('ThreadSection').getText(tree)}
class Sidebar { ${cls('ThreadList').members.filter(n => methods.includes(n.name?.getText(tree))).map(n => n.getText(tree)).join('\n')} }
exports.Sidebar = Sidebar;`), globals);
const { ChatViewModel } = load('viewmodel/ChatViewModel');
{
  const { ThreadIndex } = load('viewmodel/ThreadIndex');
  const rows = [
    { id: 'child-b', parentThreadId: 'root' }, { id: 'ignored' }, { id: 'root' },
    { id: 'child-a', parentThreadId: 'root' }, { id: 'grandchild', parentThreadId: 'child-b' },
    { id: 'missing', parentThreadId: 'removed' }, { id: 'orphan-root', parentThreadId: 'removed' },
    { id: 'orphan-child', parentThreadId: 'orphan-root' }, { id: 'side', parentThreadId: 'root', sideChat: true },
    { id: 'loop1', parentThreadId: 'loop2' }, { id: 'loop2', parentThreadId: 'loop1' }
  ];
  const index = new ThreadIndex(rows);
  assert.equal(index.get('root'), rows[2]);
  assert.equal(index.sideChats('root')[0], rows[8]);
  assert.equal(index.sideChats('root'), index.sideChats('root'));
  assert.equal(index.sideChats('ignored').length, 0);
  const nestedAgent = { id: 'nested', parentThreadId: 'worker', subagent: { rootId: 'root' } };
  const worker = { id: 'worker', parentThreadId: 'root', subagent: { rootId: 'root' } };
  const agents = new ThreadIndex([...rows, nestedAgent, worker, { id: 'unrelated', subagent: { rootId: 'other' } }]);
  assert.deepEqual(Array.from(agents.subagents('root')), [nestedAgent, worker]);
  assert.equal(agents.subagents('missing').length, 0);
  assert.equal(agents.get(nestedAgent.parentThreadId), worker);
  const tree = index.branches();
  assert.deepEqual(Array.from(tree, row => row.thread.id + ':' + row.depth),
    ['root:0', 'child-b:1', 'grandchild:2', 'child-a:1', 'orphan-root:0', 'orphan-child:1', 'loop1:2', 'loop2:2']);
  assert.equal(index.branches(), tree);
  const deep = new ThreadIndex(Array.from({ length: 3000 }, (_, i) => ({ id: 'node-' + i, parentThreadId: i ? 'node-' + (i - 1) : undefined })));
  assert.equal(deep.branches().length, 3000);
  assert.equal(deep.branches().at(-1).depth, 12);
  console.log('PASS indexed family tree preserves sibling order, isolated side chats, missing parents, cycles and deep chains');
}
const indexSource = path.join(root, 'entry/src/main/ets/pages/Index.ets');
const indexEmitted = path.join(root, 'entry/build/default/cache/default/default@CompileArkTS/esmodule/debug/entry/src/main/ets/pages/Index.ts');
assert.ok(fs.statSync(indexEmitted).mtimeMs >= fs.statSync(indexSource).mtimeMs, 'Build Index before testing');
const indexTree = ts.createSourceFile(indexEmitted, fs.readFileSync(indexEmitted, 'utf8'), ts.ScriptTarget.Latest, true);
const indexClass = indexTree.statements.find(n => ts.isClassDeclaration(n) && n.name.text === 'Index');
const createChat = indexClass.members.find(n => n.name?.getText(indexTree) === 'createChat').getText(indexTree);
const revealChat = indexClass.members.find(n => n.name?.getText(indexTree) === 'revealChat').getText(indexTree);
vm.runInNewContext(compileScript(`class Header { ${createChat} ${revealChat} } exports.Header = Header;`), globals);

async function testWorkspacePicker() {
  const chatSource = path.join(root, 'entry/src/main/ets/views/ChatPanel.ets');
  const chatEmitted = path.join(root, 'entry/build/default/cache/default/default@CompileArkTS/esmodule/debug/entry/src/main/ets/views/ChatPanel.ts');
  assert.ok(fs.statSync(chatEmitted).mtimeMs >= fs.statSync(chatSource).mtimeMs, 'Build ChatPanel before testing');
  const chatTree = ts.createSourceFile(chatEmitted, fs.readFileSync(chatEmitted, 'utf8'), ts.ScriptTarget.Latest, true);
  const chatClass = chatTree.statements.find(n => ts.isClassDeclaration(n) && n.name.text === 'ChatPanel');
  const methods = chatClass.members.filter(n => ['projectMenu', 'switchWorkspace'].includes(n.name?.getText(chatTree)));
  const clicks = [], toasts = [];
  const menu = { create() {}, pop() {} };
  const renderer = { ...globals, Menu: menu, MenuItemGroup: menu, ForEach: menu,
    MenuItem: { ...menu, onClick(handler) { clicks.push(handler); } } };
  vm.runInNewContext(compileScript(`class Picker { ${methods.map(n => n.getText(chatTree)).join('\n')} } exports.Picker = Picker;`), renderer);

  const data = seed();
  data.projects = ['alpha', 'beta'].map(id => ({ id, name: id, instructions: '', workspaceId: 'project-' + id, createdAt: 1, updatedAt: 1 }));
  data.threads[0].toolApprovalMode = 'full';
  const f = new Fixture(data), app = new ChatViewModel(); await app.initialize(f.session);
  const picker = Object.assign(new renderer.exports.Picker(), { app, thread: app.active, composerMounted: true, appearance: { surface: {} },
    projectMenuHeader() {}, observeComponentCreation2(render) { render(0, true); },
    forEachUpdateFunction(_, items, render) { items.forEach(render); },
    getUIContext: () => ({ getPromptAction: () => ({ showToast: value => toasts.push(value.message) }) }) });
  picker.projectMenu();
  const click = async item => {
    clicks[item]();
    await new Promise(setImmediate);
    assert.equal(app.canNavigate, true, 'Workspace selection should finish with the fixture repository');
  };
  for (const item of [1, 2, 0, 1, 2, 0, 2]) {
    await click(item);
    const project = data.projects[item - 1];
    assert.equal(app.active.projectId, project?.id);
    assert.equal(app.activeWorkspaceId, project?.workspaceId || data.activeThreadId);
  }
  assert.equal(app.threads.length, 1, 'Repeated workspace selections must keep a single blank conversation');
  assert.equal(app.active.id, data.activeThreadId);
  assert.equal(app.active.toolApprovalMode, 'full', 'Switching workspaces preserves conversation settings');
  assert.equal(JSON.parse(f.repository.saved).threads[0].projectId, 'beta');
  const writes = f.repository.writes.length;
  await click(2);
  assert.equal(f.repository.writes.length, writes, 'Selecting the current workspace does not write');
  assert.deepEqual(toasts, []);

  f.repository.beforeSave = async () => { throw Error('Disk unavailable'); };
  await click(1);
  assert.match(toasts.at(-1), /Disk unavailable/);
  assert.equal(app.active.projectId, 'beta', 'A failed write keeps the original workspace selected');
  assert.equal(JSON.parse(f.repository.saved).threads[0].projectId, 'beta');
  f.repository.beforeSave = async () => {};
  app.setDraft('Keep this draft');
  await click(1);
  assert.match(toasts.at(-1), /空白对话/);
  assert.equal(app.active.projectId, 'beta');
  assert.equal(app.draft, 'Keep this draft');
  assert.equal(app.threads.length, 1);
  console.log('PASS tablet workspace picker keeps one empty chat, persists its workspace and protects prepared input');
}

(async () => {
  await testWorkspacePicker();
  const navigation = new ChatViewModel();
  navigation.threads = [
    { id: 'old', projectId: 'target', updatedAt: 1 },
    { id: 'active', projectId: 'target', updatedAt: 8 },
    { id: 'tie', projectId: 'target', updatedAt: 8 },
    { id: 'archived', projectId: 'target', updatedAt: 9, archived: true },
    { id: 'side', projectId: 'target', updatedAt: 10, sideChat: true },
    { id: 'agent', projectId: 'target', updatedAt: 11, subagent: {} }
  ];
  navigation.selectThread = async id => 'open-' + id;
  navigation.newThread = async id => 'new-' + id;
  assert.equal(await navigation.openProject('target'), 'open-active');
  assert.equal(await navigation.openProject('empty'), 'new-empty');
  const data = seed();
  data.projects = ['alpha', 'beta', 'empty'].map(id => ({ id, name: 'Same name', instructions: '', workspaceId: 'project-' + id, createdAt: 1, updatedAt: 1 }));
  const { savedProjectCandidate } = load('services/SessionCandidates');
  const original = data.threads[0];
  const projectData = { ...data, threads: [{ ...original, messages: [{
    get content() { throw Error('Project edits must not read message bodies'); }
  }] }] };
  const renamed = savedProjectCandidate(projectData, 'Renamed', '', () => assert.fail(), () => assert.fail(), 'alpha');
  assert.equal(renamed.project.name, 'Renamed');
  assert.equal(projectData.projects[0].name, 'Same name', 'Candidate must not publish before commit');
  const created = savedProjectCandidate(projectData, 'New', '', () => ({ id: 'new-chat', messages: [] }), () => 'new');
  assert.equal(created.data.threads[0].id, 'new-chat');
  assert.equal(projectData.threads.length, 1, 'Creating a candidate must not insert into live threads');
  data.threads = [
    { ...original, id: 'a1', projectId: 'alpha', title: 'Find this', pinned: false, updatedAt: 200 },
    { ...original, id: 'a2', projectId: 'alpha', title: 'Pinned', pinned: true, updatedAt: 100 },
    { ...original, id: 'b1', projectId: 'beta', title: 'Second', updatedAt: 300 },
    { ...original, id: 'ordinary', title: 'Standalone', updatedAt: 400 },
    { ...original, id: 'archive', projectId: 'alpha', archived: true, title: 'Archived' }
  ];
  data.activeThreadId = 'a1';
  const projectFixture = new Fixture(data);
  const projectApp = new ChatViewModel();
  await projectApp.initialize(projectFixture.session);
  const beforeThreads = projectApp.threads;
  const events = [];
  projectFixture.session.subscribe(event => events.push(event.kind));
  events.length = 0;
  const writes = [];
  const store = projectFixture.repository;
  const save = store.save.bind(store);
  store.save = (state, ids) => { writes.push(ids); return save(state); };
  store.beforeSave = async () => {
    store.beforeSave = async () => {};
    projectFixture.session.setDraft('Typed while saving');
  };
  assert.equal(await projectFixture.session.saveProject('Renamed', '', 'alpha'), true);
  assert.deepEqual(Array.from(writes[0]), [], 'An isolated rename requires no transcript writes');
  assert.equal(projectFixture.session.snapshot().threads.find(t => t.id === 'a1').draft, 'Typed while saving');
  assert.equal((await store.load()).threads.find(t => t.id === 'a1').draft, 'Typed while saving');

  assert.equal(projectApp.threads, beforeThreads);
  assert.equal(projectApp.projects[0].name, 'Renamed');
  assert.equal(projectApp.draft, 'Typed while saving');
  projectFixture.session.setDraft('Draft before metadata write');
  const beforeSearch = projectApp.filteredThreads('Find this', false);
  assert.equal(await projectFixture.session.saveProject('Renamed', 'Updated instructions', 'alpha'), true);
  assert.equal(projectApp.filteredThreads('Find this', false), beforeSearch, 'A project edit must not reset chat search');
  assert.deepEqual(Array.from(writes.at(-1)), ['a1']);
  const savedCount = writes.length;
  await projectFixture.session.flushDraft();
  assert.equal(writes.length, savedCount, 'A successful metadata commit already wrote the same draft');
  projectApp.projects[0].name = 'Local edit';
  projectFixture.session.setDraft('Draft on failed commit');
  assert.equal(projectFixture.session.snapshot().projects[0].name, 'Renamed', 'Never expose live project records');
  store.beforeSave = async () => { throw Error('disk full'); };
  assert.equal(await projectFixture.session.saveProject('Not saved', '', 'alpha'), false);
  assert.equal(projectApp.projects[0].name, 'Local edit', 'A rejected write cannot publish a new project list');
  assert.match(projectApp.error, /disk full/);
  store.beforeSave = async () => {};
  await projectFixture.session.flushDraft();
  assert.equal((await store.load()).threads.find(t => t.id === 'a1').draft, 'Draft on failed commit');
  assert.equal(await projectFixture.session.saveProject('Created', ''), true);
  assert.equal(projectApp.active.projectId, projectApp.projects.at(-1).id);
  assert.equal(projectApp.threads[0], projectApp.active);
  assert.equal(projectApp.threads[1], beforeThreads[0]);
  assert.equal(events.includes('snapshot'), false, 'Project changes should not publish unrelated transcripts');
  assert.deepEqual(Array.from(writes.at(-1)), [projectApp.active.id]);
  console.log('PASS project changes publish after commit, retain search, preserve edits in flight and isolate the view');

  const f = new Fixture(data), app = new ChatViewModel(); await app.initialize(f.session);
  const sidebar = Object.assign(new globals.exports.Sidebar(), { app, query: '', archived: false, projectFilter: null,
    appearance: { effectStrength: 1 }, visibleCounts: {}, collapsedProjects: [], collapsedMatches: [],
    getUIContext: () => ({ animateTo: (_, apply) => apply() }) });
  const groups = () => Array.from(sidebar.sections());
  const ids = group => Array.from(group.threads, item => item.id);
  assert.deepEqual(groups().map(g => g.id), ['alpha', 'beta', 'empty', ''], 'Duplicate names must remain distinct and empty projects retained');
  assert.deepEqual(ids(groups()[0]), ['a2', 'a1'], 'Keep pin ordering within each project');
  assert.deepEqual(ids(groups()[3]), ['ordinary']);
  assert.equal(groups()[3].title, '普通聊天');
  sidebar.toggleGroup('alpha'); assert.equal(sidebar.groupOpen('alpha'), false); assert.equal(sidebar.groupOpen('beta'), true);
  sidebar.query = 'Find this'; assert.equal(sidebar.groupOpen('alpha'), true, 'Search reveals collapsed matches');
  assert.deepEqual(groups().map(g => g.id), ['alpha']); assert.deepEqual(ids(groups()[0]), ['a1']);
  sidebar.query = 'no matching title'; assert.equal(groups().length, 0);
  sidebar.query = ''; assert.equal(sidebar.groupOpen('alpha'), false, 'Clearing search restores collapse choice');
  sidebar.archived = true; assert.deepEqual(groups().map(g => g.id), ['alpha']); assert.deepEqual(ids(groups()[0]), ['archive']);
  sidebar.archived = false; sidebar.loadMore('alpha'); assert.equal(sidebar.visibleCount('alpha'), 40); assert.equal(sidebar.visibleCount('beta'), 20);
  sidebar.loadMore('beta'); assert.equal(sidebar.visibleCount('alpha'), 40); assert.equal(sidebar.visibleCount('beta'), 40);
  assert.equal(sidebar.onActivePath('alpha', 'a2'), true); assert.equal(sidebar.onActivePath('beta', 'b1'), false);
  assert.equal(sidebar.lastBranch('alpha', 'a1'), true); assert.equal(sidebar.lastBranch('alpha', 'a2'), false);
  assert.equal(await app.newThread('beta'), true); assert.equal(app.active.projectId, 'beta');
  const projectThreadId = app.active.id;
  assert.equal(await app.newThread(''), true); assert.equal(app.active.projectId, undefined, 'Ordinary new-chat must not inherit the active project');
  assert.ok(ids(groups().find(g => g.id === 'beta')).includes(projectThreadId));
  assert.ok(ids(groups().find(g => g.id === '')).includes(app.active.id));
  assert.equal(f.provider.requests.length, 0);
  const shared = { id: 'mount-one', name: 'Documents', uri: 'file://docs/shared', addedAt: 1 };
  const revoked = [];
  f.resources.persistProjectFolders = async () => {};
  f.resources.revokeProjectFolders = async folders => { revoked.push(...folders); };
  assert.equal(await app.saveProject('Alpha', '', 'alpha', [shared]), true);
  assert.equal(await app.saveProject('Beta', '', 'beta', [{ ...shared, id: 'mount-two' }]), true);
  assert.equal(await app.saveProject('Alpha', '', 'alpha', []), true);
  assert.equal(revoked.length, 0, 'Removing one project mount preserves another project using the same URI');
  assert.equal(await app.saveProject('Beta', '', 'beta', []), true);
  assert.equal(revoked.length, 1, 'The final project removal revokes the unused system grant');
  console.log('PASS project tree: membership, ordinary chats, duplicate names, empty projects, pin order, search, archive, collapse, independent pagination and new-chat destinations');

  const sections = sidebar.sections();
  assert.equal(await app.selectThread('a2'), true);
  assert.equal(sidebar.sections(), sections, 'The history tree reuses grouping when just the selection changes');
  assert.equal(sidebar.onActivePath('alpha', 'a2'), true);
  assert.equal(sidebar.onActivePath('alpha', 'a1'), false);
  assert.equal(await app.archiveThread('a2'), true);
  assert.notEqual(sidebar.sections(), sections, 'Archiving invalidates grouped membership');
  assert.deepEqual(ids(groups().find(g => g.id === 'alpha')), ['a1']);

  const results = app.filteredThreads('Find this', false);
  assert.deepEqual(Array.from(results, item => item.id), ['a1']);
  app.filteredThreads('', true);
  assert.equal(app.filteredThreads('Find this', false), results, 'Repeated grouped lookups reuse the result of scanning the transcript');
  assert.equal(await app.renameThread('a1', 'Renamed conversation'), true);
  assert.equal(app.filteredThreads('Find this', false).length, 0, 'Metadata edits invalidate cached matches');
  assert.deepEqual(Array.from(app.filteredThreads('Renamed conversation', false), item => item.id), ['a1']);

  const empty = seed(); empty.threads[0].title = '新对话';
  const headerFixture = new Fixture(empty), headerApp = new ChatViewModel(); await headerApp.initialize(headerFixture.session);
  const toasts = [];
  const header = Object.assign(new globals.exports.Header(), { app: headerApp, appearance: { surface: {} },
    remoteChat: { device: undefined, close() {} },
    paths: {clear(){}, size: () => 0},setDrawer(){},workbench:()=>({docked:true}),
    getUIContext: () => ({ getPromptAction: () => ({ showToast: value => toasts.push(value.message) }) }) });
  const initialWrites = headerFixture.repository.writes.length;
  await header.createChat(); await header.createChat();
  assert.deepEqual(toasts, ['已在新对话中', '已在新对话中']);
  assert.equal(headerApp.active.id, 'thread-1'); assert.equal(headerApp.threads.length, 1);
  assert.equal(headerFixture.repository.writes.length, initialWrites, 'An untouched chat requires no extra persistence');
  headerApp.setDraft('Keep this unsent draft'); await header.createChat();
  assert.notEqual(headerApp.active.id, 'thread-1'); assert.equal(headerApp.threads.length, 2);
  assert.equal(toasts.length, 2, 'Creating a new chat never claims the previous chat was empty');
  assert.equal(JSON.parse(headerFixture.repository.saved).threads.find(item => item.id === 'thread-1').draft, 'Keep this unsent draft');
  await header.createChat(); assert.equal(toasts.length, 3); assert.equal(headerApp.threads.length, 2);
  const oldHeaderApp = header.app;
  header.app = app; // Reuse the real project/session fixture from above.
  await app.newThread('alpha'); const emptyProjectId = app.active.id;
  await header.createChat(); assert.equal(app.active.id, emptyProjectId); assert.equal(toasts.length, 4);
  app.setDraft('Project draft'); await header.createChat();
  assert.notEqual(app.active.id, emptyProjectId); assert.equal(app.active.projectId, 'alpha'); assert.equal(toasts.length, 4);
  header.app = oldHeaderApp;
  headerApp.setDraft('Must survive a save failure');
  headerFixture.repository.beforeSave = async () => { throw Error('Disk unavailable'); };
  await header.createChat(); assert.equal(toasts.length, 5, 'A failed creation reports its error above the current page');
  assert.ok(headerApp.saveError); assert.equal(toasts.at(-1), headerApp.saveError);
  await header.createChat(); assert.equal(toasts.length, 6); assert.equal(toasts.at(-1), headerApp.saveError);
  headerFixture.repository.beforeSave = async () => {};
  await headerApp.retrySave();
  assert.equal(headerApp.saveError, '');
  const retried = JSON.parse(headerFixture.repository.saved);
  assert.equal(retried.activeThreadId, headerApp.active.id);
  assert.ok(retried.threads.some(thread => thread.draft === 'Must survive a save failure'));
  assert.equal(headerFixture.provider.requests.length, 0);
  console.log('PASS actual header with real sessions: untouched toast, repeated taps, draft persistence, project membership and save failure');
})().catch(error => { console.error(error); process.exitCode = 1; });
