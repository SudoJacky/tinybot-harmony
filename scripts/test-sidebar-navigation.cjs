const { showNotice } = require('./arkts-test.cjs').createEtsLoader()('common/Toast');
// Exercise the real page controllers without a full ArkUI build.
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const assert = require('node:assert/strict');
const { test } = require('node:test');
const { ts, compileModule, compileScript } = require('./arkts-test.cjs');
const original = path.join(__dirname, '../entry/src/main/ets/pages/Index.ets');
const file = process.argv.includes('--built') ? path.join(__dirname,
  '../entry/build/default/cache/default/default@CompileArkTS/esmodule/debug/entry/src/main/ets/pages/Index.ts') : original;
if (file !== original) assert.ok(fs.statSync(file).mtimeMs >= fs.statSync(original).mtimeMs, 'Build Index before testing');
const source = fs.readFileSync(file, 'utf8').replace('struct Index {', 'class Index {');
const tree = ts.createSourceFile(file, source, ts.ScriptTarget.Latest, true);
const cls = tree.statements.find(node => ts.isClassDeclaration(node) && node.name.text === 'Index');
const methods = ['openGuideLink', 'openTools', 'openSettings', 'createChat', 'revealChat',
  'openSkillFiles', 'closeSkillReader', 'showSkillDraft', 'focusSkillDraft', 'leaveRemoteChat',
  'openFiles', 'openDetailTab', 'openHistorySearch', 'toggleHistory', 'setHistoryCollapsed',
  'confirmProviderDiscard', 'confirmSkillDiscard', 'confirmRootNavigation', 'returnFromSettings', 'selectSettingsSection', 'settingsPageChanged',
  'settingsPageScrolled', 'settingsPageScrollState',
  'openSettingPage', 'openOverviewItem', 'openSettingsSearch', 'focusSettingsSearch', 'updateSettingsSearch', 'closeSettingsSearch', 'selectSettingsResult', 'settingsBack'];
const body = methods.map(name => cls.members.find(node => node.name?.getText(tree) === name).getText(tree)).join('\n');
const globals = { showNotice, exports: {}, ...require('./session-fixture.cjs').load('model/DetailTabOrder'),
  t: text => text, $r: value => value, LaunchMode: { POP_TO_SINGLETON: 2 }, Diagnostics: { log() {} }, Motion: {},
  knowledgeBaseAccess: { enabled: false }, ScrollState: { Idle: 0, Scroll: 1, Fling: 2 } };
const categoryFile = path.join(__dirname, '../entry/src/main/ets/views/SettingsNavigation.ets');
const categoryTree = ts.createSourceFile(categoryFile, fs.readFileSync(categoryFile, 'utf8'), ts.ScriptTarget.Latest, true);
const categorySource = categoryTree.statements.filter(ts.isVariableStatement).map(node => node.getText(categoryTree)).join('\n');
vm.runInNewContext(compileModule(categorySource), globals);
globals.SETTINGS_CATEGORIES = globals.exports.SETTINGS_CATEGORIES;
vm.runInNewContext(compileScript(`class Page { ${body} } exports.Page = Page;`), globals);
// Load the shipped settings entries so a changed destination also changes these route checks.
const settingsSource = fs.readFileSync(path.join(__dirname, '../entry/src/main/ets/model/SettingsSearch.ets'), 'utf8');
const settingsTree = ts.createSourceFile('SettingsSearch.ts', settingsSource, ts.ScriptTarget.Latest, true);
const settingsCatalog = settingsTree.statements.filter(ts.isVariableStatement)
  .filter(node => ['ITEMS', 'GUIDE_SETTINGS'].includes(node.declarationList.declarations[0].name.getText(settingsTree)))
  .map(node => node.getText(settingsTree)).join('\n');
vm.runInNewContext(compileModule(settingsCatalog), globals);
globals.GUIDE_SETTINGS = globals.exports.GUIDE_SETTINGS;
function fixture() {
  const routes = [], toasts = [], dialogs = [], focus = [];
  let resets = 0;
  const page = Object.assign(new globals.exports.Page(), {
    app: { canNavigate: true, active: { id: 'chat' }, error: '', saveError: '', busy: false, providerEditor: { hasChanges: false },
      openSettings() { resets++; }, async newThread() { return true; } },
    remoteChat: { device: undefined, close() {} },
    paths: {
      getAllPathName: () => routes.map(route => route.name), size: () => routes.length,
      pushPath(route, options) {
        const at = routes.findIndex(item => item.name === route.name);
        if (options?.launchMode === 2 && at >= 0) routes.splice(at + 1);
        else routes.push(route);
      },
      clear() { routes.length = 0; }, pop() { return routes.pop(); }
    },
    appearance: {}, detailTabs: [], workspaceRequest: 0, historySearchRequest: 0, historyCollapsed: false,
    toolsTab: 'memory', toolsTabRequest: 0, settingsActive: true, foreground: true,
    settingsSearchOpen: false, settingsSearchQuery: '', settingsSearchRevision: 0, settingsPageProgress: -1,
    setDrawer(open) { this.drawerOpen = open; }, setDetailPane(open) { this.detailPaneOpen = open; },
    workbench() { return { docked: true, canExpand: true, expanded: !this.historyCollapsed }; },
    getUIContext: () => ({ showAlertDialog(value) { dialogs.push(value); },
      animateTo(_options, update) { update(); },
      getFocusController: () => ({ clearFocus() { focus.push(null); }, requestFocus(id) { focus.push(id); } }),
      getPromptAction: () => ({ showToast(value) { toasts.push(value.message); } }) })
  });
  return { page, routes, toasts, dialogs, focus, resets: () => resets };
}
test('the compact skill reader consumes Back once and never leaks into the next directory', () => {
  const { page, routes } = fixture();
  const files = { name: 'sample', entries: [] };
  page.singleSkillReader = true;
  page.openSkillFiles(files);
  assert.equal(page.singleSkillReader, false);
  assert.equal(routes.at(-1).param, files);
  assert.equal(page.closeSkillReader(), false);
  page.singleSkillReader = true;
  assert.equal(page.closeSkillReader(), true);
  assert.equal(page.closeSkillReader(), false);
  assert.equal(routes.at(-1).name, 'skill-files');
});

test('using an installed skill restores the composer only after the original conversation is visible', () => {
  const { page, routes } = fixture();
  page.focusDraftRequest = 0;
  page.chatVisible = false;
  routes.push({ name: 'settings' }, { name: 'skills' }, { name: 'skill-market-detail' });
  page.showSkillDraft();
  assert.equal(routes.length, 0);
  assert.equal(page.focusDraftRequest, 0);
  page.chatVisible = true;
  page.focusSkillDraft();
  page.focusSkillDraft();
  assert.equal(page.focusDraftRequest, 1);
  page.chatVisible = false;
  page.app.pendingSkillFocus = { text: '/skill:test ', caret: 12 };
  page.showSkillDraft();
  page.app.active.id = 'different';
  page.chatVisible = true;
  page.focusSkillDraft();
  assert.equal(page.focusDraftRequest, 1);
  assert.equal(page.app.pendingSkillFocus, undefined);
  page.showSkillDraft();
  assert.equal(page.focusDraftRequest, 2);
});
test('files, search and sidebar expansion never add navigation pages', () => {
  const { page, routes } = fixture();
  page.openSettings();
  page.toggleHistory();
  assert.equal(page.historyCollapsed, true);
  for (let i = 0; i < 20; i++) {
    page.openFiles();
    page.openHistorySearch();
    assert.equal(page.drawerOpen, true, 'Search opens the drawer when the history column is collapsed');
    page.toggleHistory();
    assert.equal(page.drawerOpen, false, 'The history toggle closes the open drawer');
  }
  assert.deepEqual(routes.map(route => route.name), ['settings']);
  assert.deepEqual(Array.from(page.detailTabs), ['files']);
  assert.equal(page.workspaceOpen, true);
  assert.equal(page.detailPaneOpen, true);
  assert.equal(page.historyCollapsed, true);
});
test('repeated sidebar tools taps require only one back', () => {
  const { page, routes } = fixture();
  for (let i = 0; i < 20; i++) page.openTools('memory');
  assert.equal(routes.length, 1);
  assert.equal(routes[0].name, 'productivity');
});
test('repeated settings taps preserve the current settings draft', () => {
  const { page, routes, resets } = fixture();
  for (let i = 0; i < 20; i++) page.openSettings();
  assert.equal(routes.length, 1);
  assert.equal(resets(), 1);
});
test('overview tiles push one focused destination and keep the same overview instance', () => {
  const { page, routes, resets } = fixture();
  const { settingsEntry } = require('./arkts-test.cjs').createEtsLoader()('model/SettingsSearch');
  page.openSettings();
  for (const id of ['models', 'assistant', 'tools', 'browser-enabled', 'new-chat-on-startup', 'experience-plan']) {
    const item = settingsEntry(id);
    page.openOverviewItem(item);
    page.openOverviewItem(item);
    assert.deepEqual(routes.map(route => route.name), ['settings', 'settings-detail'], id);
    const detail = page.paths.pop();
    assert.equal(detail.param.id, id);
    assert.equal(detail.param.target, '');
    assert.equal(page.settingsSection, 'overview');
  }
  page.openOverviewItem(settingsEntry('open-appearance'));
  assert.equal(page.paths.pop().name, 'appearance');
  page.settingsActive = false;
  page.openOverviewItem(settingsEntry('models'));
  assert.equal(routes.length, 1, 'A hidden overview ignores taps');
  assert.equal(resets(), 1, 'Returning to the overview preserves settings drafts');
});
test('compact search highlights switches in the same detail page and preserves the query on Back', async () => {
  const { page, routes, resets } = fixture();
  page.historyCollapsed = true;
  page.openSettings();
  page.openSettingsSearch();
  page.updateSettingsSearch('read only');
  await Promise.resolve();
  for (const id of ['read-only', 'web-enabled', 'save-summary', 'auto-memory', 'auto-compact']) {
    const item = globals.GUIDE_SETTINGS.find(item => item.id === id);
    page.selectSettingsResult(item);
    assert.equal(routes.at(-1).name, 'settings-detail');
    const detail = page.paths.pop();
    assert.equal(detail.param.id, item.section);
    assert.equal(detail.param.target, item.id);
    assert.equal(page.settingsSearchOpen, true);
    assert.equal(page.settingsSearchQuery, 'read only');
  }
  assert.equal(page.settingsBack(), true);
  assert.equal(page.settingsSection, 'overview');
  assert.equal(resets(), 1);
});
test('expanded categories and controls retain predictable Back behavior', () => {
  const { page, routes, resets } = fixture();
  page.openSettings();
  assert.equal(page.settingsSection, 'overview');
  page.selectSettingsResult({ id: 'models', section: 'models' });
  assert.equal(page.settingsSection, 'models');
  assert.equal(page.settingsSearchTarget, '');
  page.openSettingsSearch();
  assert.equal(page.settingsBack(), true);
  assert.equal(page.settingsSection, 'models');
  assert.equal(page.settingsBack(), true);
  page.settingsPageChanged(3);
  assert.equal(page.settingsSection, 'overview', 'Late swiper callbacks cannot reopen a category');
  assert.equal(page.settingsBack(), false);
  page.desktop = true;
  page.selectSettingsResult(globals.GUIDE_SETTINGS.find(item => item.id === 'open-usage'));
  assert.equal(routes.at(-1).name, 'usage');
  page.paths.pop();
  assert.equal(page.settingsSection, 'overview');
  page.selectSettingsResult(globals.GUIDE_SETTINGS.find(item => item.id === 'new-chat-on-startup'));
  assert.equal(page.settingsSearchTarget, 'new-chat-on-startup');
  assert.equal(page.settingsBack(), true);
  assert.equal(page.settingsSearchTarget, '');
  assert.equal(resets(), 1);
});
test('inline settings search keeps results on return and locates a switch without changing it', async () => {
  const { page, routes, focus, resets } = fixture();
  page.openSettings();
  page.openSettingsSearch(); page.openSettingsSearch();
  assert.deepEqual(routes.map(route => route.name), ['settings']);
  assert.equal(page.settingsSearchOpen, true);
  assert.equal(focus.length, 0, 'Wait for the mounted input before requesting focus');
  page.focusSettingsSearch(); page.focusSettingsSearch();
  assert.deepEqual(focus, ['settings-search-input']);
  const queries = [];
  Object.defineProperty(page, 'settingsSearchQuery', {
    configurable: true, get: () => queries.at(-1) ?? '', set: value => queries.push(value)
  });
  page.updateSettingsSearch('mo');
  page.updateSettingsSearch('mode');
  page.updateSettingsSearch('model');
  assert.deepEqual(queries, [], 'Do not update a parent during the native input callback');
  await Promise.resolve();
  assert.deepEqual(queries, ['model'], 'A burst of input only projects the final query');
  page.selectSettingsResult({ id: 'open-image-generation', section: 'models', route: 'image-generation' });
  assert.deepEqual(routes.map(route => route.name), ['settings', 'image-generation']);
  page.paths.pop();
  assert.equal(page.settingsSearchQuery, 'model');
  page.selectSettingsResult({ id: 'appearance-mode', section: 'appearance', route: 'appearance-choice', param: 'mode' });
  assert.equal(routes.at(-1).param, 'mode');
  page.paths.pop();
  page.selectSettingsResult({ id: 'configure-ima-knowledge-base', section: 'tools', route: 'ima-settings' });
  assert.equal(routes.at(-1).name, 'knowledge-base-settings');
  page.paths.pop();
  let edited;
  page.app.beginProvider = (preset, id) => { edited = { preset, id }; return true; };
  page.selectSettingsResult({ id: 'edit-provider-kimi', section: 'models', route: 'provider', param: 'kimi' });
  assert.deepEqual(edited, { preset: '', id: 'kimi' });
  assert.equal(routes.at(-1).name, 'provider');
  page.paths.pop();
  page.selectSettingsResult({ id: 'browser-enabled', section: 'tools' });
  assert.deepEqual(routes.map(route => route.name), ['settings']);
  assert.equal(page.settingsSection, 'tools');
  assert.equal(page.settingsSearchTarget, 'browser-enabled');
  assert.equal(page.settingsSearchOpen, false);
  assert.equal(resets(), 1, 'Locating a switch does not reopen settings or reset drafts');
  page.openSettingsSearch();
  page.updateSettingsSearch('late IME update');
  assert.equal(page.closeSettingsSearch(), true);
  page.focusSettingsSearch();
  await Promise.resolve();
  assert.equal(page.settingsSearchQuery, '');
  assert.equal(focus.at(-1), null);
});
test('settings swipes report fractional progress and commit only a settled category', () => {
  const { page, routes, resets } = fixture();
  page.openSettings();
  Object.assign(page, { settingsSection: 'models', settingsSearchTarget: 'previous-result' });
  page.settingsPageScrollState(globals.ScrollState.Scroll);
  page.settingsPageScrolled(1, -0.35);
  assert.equal(page.settingsPageProgress, 1.35);
  page.settingsPageScrolled(2, 0.6501);
  assert.equal(page.settingsPageProgress, 1.35, 'Both visible pages report the same position');
  assert.equal(page.settingsSection, 'models');
  page.settingsPageScrollState(globals.ScrollState.Fling);
  page.settingsPageScrolled(2, -0.04);
  assert.equal(page.settingsPageProgress, 2.04);
  page.settingsPageChanged(2);
  page.settingsPageScrollState(globals.ScrollState.Idle);
  assert.equal(page.settingsSection, 'assistant');
  assert.equal(page.settingsSearchTarget, '');
  assert.equal(page.settingsPageProgress, -1);
  page.settingsPageScrollState(globals.ScrollState.Scroll);
  page.settingsPageScrolled(0, 0.25); assert.equal(page.settingsPageProgress, 0);
  page.settingsPageScrolled(6, -0.15); assert.equal(page.settingsPageProgress, 6);
  page.openSettingsSearch();
  page.settingsPageScrolled(2, -0.25); assert.equal(page.settingsPageProgress, -1);
  page.closeSettingsSearch();
  assert.deepEqual(routes.map(route => route.name), ['settings']);
  assert.equal(resets(), 1);
  page.settingsActive = false;
  routes.push({ name: 'provider' });
  page.settingsPageChanged(3);
  assert.equal(page.settingsSection, 'assistant', 'A hidden settings page cannot change the current category');
  assert.equal(routes.at(-1).name, 'provider');
});
test('switching sidebar destinations reuses existing roots', () => {
  const { page, routes } = fixture();
  page.openTools('memory');
  routes.push({ name: 'productivity-editor' });
  page.openTools('memory');
  assert.deepEqual(routes.map(route => route.name), ['productivity']);
  for (let i = 0; i < 20; i++) { page.openSettings(); page.openTools('memory'); }
  assert.deepEqual(routes.map(route => route.name), ['productivity']);
});
test('returning from a settings child preserves its existing draft', () => {
  const { page, routes, resets } = fixture();
  page.openSettings();
  routes.push({ name: 'user-document' });
  page.openSettings();
  assert.deepEqual(routes.map(route => route.name), ['settings']);
  assert.equal(resets(), 1);
});
test('new chat reveals chat even when the empty conversation is reused', async () => {
  const { page, routes } = fixture();
  for (let i = 0; i < 20; i++) page.openTools('memory');
  await page.createChat();
  assert.equal(routes.length, 0);
});
test('failed new chat reports the error above the covering destination', async () => {
  const { page, routes, toasts } = fixture();
  page.openTools('memory');
  page.app.error = 'Disk write failed';
  page.app.newThread = async () => false;
  await page.createChat();
  assert.equal(routes.length, 1);
  assert.deepEqual(toasts, ['Disk write failed']);
});
test('blocked new chat reports the save error without discarding the current page', async () => {
  const { page, routes, toasts } = fixture();
  page.openTools('memory');
  page.app.canNavigate = false;
  page.app.saveError = 'Unsaved changes';
  page.app.newThread = async () => { assert.fail('Blocked creation must not run'); };
  await page.createChat();
  assert.equal(routes.length, 1);
  assert.deepEqual(toasts, ['Unsaved changes']);
});

const panelOriginal = path.join(__dirname, '../entry/src/main/ets/views/ProductivityPanel.ets');
const panelFile = file === original ? panelOriginal : path.join(path.dirname(file), '../views/ProductivityPanel.ts');
if (panelFile !== panelOriginal) assert.ok(fs.statSync(panelFile).mtimeMs >= fs.statSync(panelOriginal).mtimeMs);
const panelSource = fs.readFileSync(panelFile, 'utf8').replace('struct ProductivityPanel {', 'class ProductivityPanel {');
const panelTree = ts.createSourceFile(panelFile, panelSource, ts.ScriptTarget.Latest, true);
const panelClass = panelTree.statements.find(node => ts.isClassDeclaration(node) && node.name.text === 'ProductivityPanel');
const panelBody = ['applyRequestedTab', 'selectTab'].map(name => panelClass.members.find(node => node.name?.getText(panelTree) === name).getText(panelTree)).join('\n');
const panelGlobals = { exports: {}, TABS: ['memory', 'mcp'] };
vm.runInNewContext(compileScript(`class Panel { ${panelBody} } exports.Panel = Panel;`), panelGlobals);
assert.match(panelSource, file === original ? /@Watch\('applyRequestedTab'\)/ : /declareWatch\(["']tabRequest["'], this.applyRequestedTab\)/);
const bindings = {};
function findBindings(node) {
  ts.forEachChild(node, findBindings);
  if (ts.isPropertyAssignment(node) && ['requestedTab', 'tabRequest'].includes(node.name.getText(tree))) {
    bindings[node.name.getText(tree)] = vm.runInNewContext(`(function() { return ${node.initializer.getText(tree)}; })`);
  }
}
findBindings(tree);
test('settings shortcuts synchronize the retained tools panel and repeated requests', () => {
  const { page, routes } = fixture();
  const indexes = [];
  const panel = Object.assign(new panelGlobals.exports.Panel(), { tab: 'memory', editorOnly: false, tabs: { changeIndex: index => indexes.push(index) } });
  const update = () => {
    panel.requestedTab = bindings.requestedTab.call(page);
    const request = bindings.tabRequest.call(page);
    if (panel.tabRequest !== request) { panel.tabRequest = request; panel.applyRequestedTab(); }
  };
  page.openTools('memory'); update();
  for (const [tab, index] of [['mcp', 1], ['memory', 0]]) {
    page.openSettings(); page.openTools(tab); update();
    assert.equal(panel.tab, tab); assert.equal(indexes.at(-1), index);
    assert.deepEqual(routes.map(route => route.name), ['productivity']);
  }
  panel.selectTab(1);
  page.openTools('memory'); update();
  assert.equal(panel.tab, 'memory', 'Repeat request must override manual tab selection');
});

for (const destination of ['settings', 'productivity']) {
  const navigate = page => destination === 'settings' ? page.openSettings() : page.openTools('mcp');
  test(`${destination} singleton reuse confirms before removing a provider draft`, () => {
    const { page, routes, dialogs } = fixture();
    routes.push({ name: destination }, { name: 'provider' }, { name: 'provider-models' });
    page.app.providerEditor.hasChanges = true;
    navigate(page);
    assert.equal(routes.length, 3);
    assert.equal(dialogs.length, 1);
    dialogs[0].primaryButton.action();
    assert.equal(routes.length, 3, 'Continue editing retains the editor and its children');
    navigate(page); dialogs[1].secondaryButton.action();
    assert.deepEqual(routes.map(route => route.name), [destination]);
  });
  test(`${destination} singleton reuse is blocked during provider operations`, () => {
    const { page, routes, dialogs } = fixture();
    routes.push({ name: destination }, { name: 'provider' });
    page.app.busy = true;
    navigate(page);
    assert.equal(routes.length, 2); assert.equal(dialogs.length, 0);
  });
}

test('opening a new root above the provider retains its draft without a discard prompt', () => {
  const { page, routes, dialogs } = fixture();
  routes.push({ name: 'settings' }, { name: 'provider' });
  page.app.providerEditor.hasChanges = true;
  page.openTools('mcp');
  assert.deepEqual(routes.map(route => route.name), ['settings', 'provider', 'productivity']);
  assert.equal(dialogs.length, 0);
});


test('skill drafts survive cancelled back, tablet category changes and leaving a preview for chat', () => {
  const { page, routes, dialogs } = fixture();
  page.openSettings();
  routes.push({ name: 'skills' }, { name: 'skill-editor' });
  page.app.skillEditor = { hasChanges: false };
  assert.equal(page.confirmSkillDiscard(() => {}), false);
  page.app.skillEditor.hasChanges = true;
  page.app.sharedBusy = true;
  page.selectSettingsSection('appearance');
  assert.equal(dialogs.length, 0);
  assert.equal(routes.length, 3);
  page.app.sharedBusy = false;
  page.selectSettingsSection('appearance');
  dialogs[0].primaryButton.action();
  assert.equal(routes.length, 3);
  routes.push({ name: 'skill-market-file' });
  page.returnFromSettings();
  dialogs[1].primaryButton.action();
  assert.deepEqual(routes.map(route => route.name), ['settings', 'skills', 'skill-editor', 'skill-market-file']);
  page.selectSettingsSection('appearance');
  dialogs[2].secondaryButton.action();
  assert.deepEqual(routes.map(route => route.name), ['settings']);
});

test('tablet settings categories and return-to-chat protect unsaved provider configuration', () => {
  const {page,routes,dialogs}=fixture();page.openSettings();routes.push({name:'provider'});
  page.app.providerEditor.hasChanges=true;
  page.selectSettingsSection('appearance');assert.equal(dialogs.length,1);assert.equal(routes.length,2);
  dialogs[0].secondaryButton.action();assert.equal(page.settingsSection,'appearance');assert.equal(routes.length,1);
  routes.push({name:'provider'});page.returnFromSettings();assert.equal(dialogs.length,2);assert.equal(routes.length,2);
  dialogs[1].secondaryButton.action();assert.equal(routes.length,0);assert.equal(page.rootSection,'');
});

test('tools opened from settings retain the settings navigation; sidebar tools keep their own selection', () => {
 const {page}=fixture();page.openSettings();page.openTools('mcp');assert.equal(page.rootSection,'settings');
 page.rootSection='';page.openTools('memory');assert.equal(page.rootSection,'productivity');
});

test('guide links return directly to chat and respect editor and side-chat restrictions', () => {
  const { page, routes, toasts, resets } = fixture();
  page.app.ready = true;
  page.openGuideLink('read-only');
  assert.equal(page.settingsSearchTarget, 'read-only');
  assert.equal(page.settingsSection, 'tools');
  assert.equal(page.paths.pop().name, 'settings');
  for (const [id, route] of [['open-mail-settings', 'mail-settings'], ['webdav-backup-settings', 'webdav-backup'],
    ['appearance-mode', 'appearance-choice']]) {
    page.openGuideLink(id);
    assert.equal(routes.length, 1);
    assert.equal(page.paths.pop().name, route);
  }
  assert.equal(resets(), 4);
  page.app.sharedBusy = true;
  page.openGuideLink('webdav-backup-settings');
  assert.equal(routes.length, 0);
  assert.equal(toasts.at(-1), '有任务正在进行，完成后可修改设置。');
  page.openGuideLink('tool-scope', true);
  assert.equal(toasts.at(-1), '请在主对话中打开此入口。');
  assert.equal(page.showToolScope, undefined);
  page.openGuideLink('open-developer');
  assert.equal(routes.length, 0);
});
