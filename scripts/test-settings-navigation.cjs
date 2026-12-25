const { showNotice } = require('./arkts-test.cjs').createEtsLoader()('common/Toast');
// Build first: exercise the emitted controllers across settings subpage boundaries.
const { loadBuilders } = require('./debug-artifact.cjs');
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const assert = require('node:assert/strict');
const root = path.resolve(__dirname, '..');
const { ts, compileScript, createEtsLoader } = require('./arkts-test.cjs');
const model = createEtsLoader({ decorators: true, globals: { $r: key => key } });
const { t } = model('model/I18n');
const { defaultProductivity, validateProductivity } = model('model/Productivity');
const { McpEditorViewModel } = model('viewmodel/McpEditorViewModel');
const { blankMcp, MCP_MASK } = model('model/McpConfig');
const { ProviderEditorViewModel } = model('viewmodel/ProviderEditorViewModel');
const { findSettings, SETTINGS_SHORTCUTS, SHORTCUT_LABELS, GUIDE_SETTINGS } = model('model/SettingsSearch');
function controller(name, names, globals = {}, className = name) {
  const relative = 'entry/src/main/ets/views/' + name;
  const source = path.join(root, relative + '.ets');
  const emitted = path.join(root, 'entry/build/default/cache/default/default@CompileArkTS/esmodule/debug', relative + '.ts');
  assert.ok(fs.statSync(emitted).mtimeMs >= fs.statSync(source).mtimeMs, 'Build ' + name + ' before testing');
  const tree = ts.createSourceFile(emitted, fs.readFileSync(emitted, 'utf8'), ts.ScriptTarget.Latest, true);
  const component = tree.statements.find(node => ts.isClassDeclaration(node) && node.name.text === className);
  const sandbox = { showNotice, exports: {}, t, ...model('model/DataCopy'), ...globals };
  const inputExtensions = tree.statements.filter(node => ts.isFunctionDeclaration(node) && node.name?.text.startsWith('__TextInput__'));
  vm.runInNewContext(compileScript(`'use strict';
  ${inputExtensions.map(node => node.getText(tree)).join('\n')}
  class Page {
    ${component.members.filter(node => names.includes(node.name?.getText(tree))).map(node => node.getText(tree)).join('\n')}
  } exports.Page = Page;`), sandbox);
  return sandbox.exports.Page;
}
const ui = { getHostContext: () => ({}), getFocusController: () => ({ clearFocus() {} }), getPromptAction: () => ({ showToast() {} }) };
const Forms = controller('ProductivityPanel', ['aboutToAppear', 'aboutToDisappear', 'reset', 'loadMcp', 'locked', 'openEditor', 'snapshot', 'save', 'toast', 'projectScope', 'memories',
  'matches', 'supplied', 'filtered', 'split', 'search', 'searchKey', 'selectFilter', 'memoryRows', 'memoryCard', 'requestClose', 'formState', 'focusField'],
  { McpEditorViewModel, validateProductivity, confirmEditorDiscard: model('common/EditorDiscard').confirmEditorDiscard, memoryPattern: model('model/ConversationNavigation').memoryPattern,
    SCOPE_WIDTH: 296, Space: { xl: 24, page: 16 }, KeyType: { Down: 'down' }, KeyCode: { KEYCODE_ESCAPE: 27 },
    If: { create() {}, pop() {} }, ForEach: { create() {}, pop() {} }, memoryExcerpt: model('model/ConversationNavigation').memoryExcerpt,
    Edge: { Top: 'top' }, Motion: { swap: (ui, strength, desktop, shift) => { shift(strength); shift(0); } },
    appliesToMemoryScope: model('model/Productivity').appliesToMemoryScope, util: { generateRandomUUID: () => 'new-record' } });
function form(app, tab, entryId = '') {
  const closed = [];
  const value = Object.assign(new Forms(), { app, tab, entryId, editorOnly: true, mcp: new McpEditorViewModel(), busy: false,
    appearance: {}, memoryQuery: '', cancellation: { cancel() { this.cancelled = true; } },
    getUIContext: () => ui, onClose: warning => closed.push(warning) });
  value.aboutToAppear(); return { value, closed };
}
(async () => {
  const searchProfiles = [{ id: 'my-kimi', name: 'Work Kimi', presetId: 'kimi', protocol: 'chat-completions',
    models: ['fixture-alpha-2'], enabled: false }];
  assert.equal(findSettings('  ', searchProfiles, false).length, 0);
  assert.equal(findSettings('系统提示词', searchProfiles, false)[0].route, 'system-prompt');
  searchProfiles[0].modelAliases = [{ modelId: 'fixture-alpha-2', alias: 'Query helper' }];
  assert.equal(findSettings('Query helper', searchProfiles, false)[0].param, 'my-kimi');
  assert.equal(findSettings('ｍｉｍｏ不存在', searchProfiles, false).length, 0);
  assert.equal(findSettings('生图', searchProfiles, false)[0].route, 'image-generation');
  assert.equal(findSettings('dark mode', searchProfiles, false)[0].param, 'mode');
  assert.equal(findSettings('work  KIMI', searchProfiles, false)[0].param, 'my-kimi');
  assert.equal(findSettings('fixture alpha 2', searchProfiles, false)[0].param, 'my-kimi');
  assert.equal(findSettings('浏览器', searchProfiles, false)[0].id, 'browser-enabled');
  for (const [label, id] of [['启动设置', 'new-chat-on-startup'], ['体验计划', 'experience-plan'], ['用量统计', 'open-usage'],
    ['意见反馈', 'about-feedback'], ['反馈与建议', 'about-feedback'], ['应用评分', 'open-rating'], ['评分和评论', 'open-rating'],
    ['模型服务', 'models'], ['模型分工', 'open-model-settings'], ['工具权限', 'tools'], ['助手设置', 'assistant']]) {
    assert.equal(findSettings(label, searchProfiles, false)[0].id, id, label);
  }
  for (const query of ['冷启动', '上次会话', 'last conversation']) {
    const result = findSettings(query, searchProfiles, false)[0];
    assert.equal(result.id, 'new-chat-on-startup');
    assert.equal(result.section, 'appearance');
  }
  for (const query of ['知识库', 'knowledge base']) {
    assert.equal(findSettings(query, searchProfiles, false)[0].route, 'knowledge-base-settings');
  }
  for (const [query, id] of [['Tencent IMA', 'configure-ima-knowledge-base'], ['ima知识库', 'configure-ima-knowledge-base'],
    ['webdva', 'webdav-backup-settings'], ['ｆｎｏｔ size', 'appearance-font-size'], ['上文窗口', 'capability-context'],
    ['会话命名', 'model-title'], ['默认外观', 'appearance-reset'], ['数据导入', 'import-local-backup'], ['许可证', 'open-third-party-licenses']]) {
    assert.equal(findSettings(query, searchProfiles, false)[0]?.id, id, query);
  }
  assert.equal(findSettings('webdva', searchProfiles, false).length, 1, 'A typo should not keep broad prefix results');
  assert.equal(findSettings('zzzzzz', searchProfiles, false).length, 0);
  assert.equal(findSettings('开发者模式', searchProfiles, false).length, 0);
  assert.equal(findSettings('开发者模式', searchProfiles, true)[0].id, 'open-developer');
  assert.deepEqual(Array.from(SETTINGS_SHORTCUTS, item => item.id), Object.keys(SHORTCUT_LABELS));
  const { EN_MESSAGES } = model('model/LocaleCatalog');
  for (const item of SETTINGS_SHORTCUTS) {
    assert.ok(item.route && GUIDE_SETTINGS.includes(item));
    const label = SHORTCUT_LABELS[item.id];
    for (const query of [label, EN_MESSAGES[label] || label]) {
      assert.equal(findSettings(query, searchProfiles, false)[0].id, item.id, query);
    }
  }
  console.log('PASS settings search matches bilingual titles, aliases and configured services across categories');

  let scale = 1, locale = 'zh-CN';
  const Overview = controller('SettingsOverview', ['updateColumns'], {
    TILE_LABEL_SIZE: 12, Space: { sm: 8 }, getLocale: () => locale
  });
  const overview = Object.assign(new Overview(), {
    getUIContext: () => ({ fp2px: size => size * scale * 3, px2vp: size => size / 3 })
  });
  overview.updateColumns(334);
  assert.equal(overview.tileWidth, '25%');
  scale = 1.3;
  overview.updateColumns(334);
  assert.equal(overview.tileWidth, '33.33%');
  locale = 'en';
  overview.updateColumns(334);
  assert.equal(overview.tileWidth, '50%');
  overview.updateColumns(608);
  assert.equal(overview.tileWidth, '25%');
  console.log('PASS settings grid adapts to label sizes and available width');

  const prompts = model('model/SystemPrompt');
  const PromptEditor = controller('SettingsPanel', ['aboutToAppear', 'save'], prompts, 'SystemPromptPanel');
  let savedPrompt, closes = 0;
  const promptApp = { config: { customSystemPrompt: 'Proofreader' }, error: 'disk full',
    async saveSystemPrompt(value) { savedPrompt = value; return !this.error; } };
  const panel = Object.assign(new PromptEditor(), { app: promptApp, onSaved() { closes++; } });
  panel.aboutToAppear();
  assert.equal(panel.prompt, 'Proofreader');
  panel.prompt = 'Proofreader. Return corrections only.';
  await panel.save();
  assert.equal(panel.error, 'disk full');
  assert.equal(closes, 0);
  promptApp.error = '';
  await panel.save();
  assert.equal(closes, 1);
  assert.equal(savedPrompt, panel.prompt);
  promptApp.config.customSystemPrompt = '';
  panel.aboutToAppear();
  assert.equal(panel.prompt, '');
  delete promptApp.config.customSystemPrompt;
  panel.aboutToAppear();
  assert.equal(panel.prompt, prompts.DEFAULT_SYSTEM_PROMPT);
  console.log('PASS prompt editor distinguishes blank and default prompts and stays open on save failure');

  const node = new Proxy({}, { get: () => () => {} });
  let refreshResults;
  let visibleResults = [];
  const Search = controller('SettingsSearchPanel', ['initialRender'], {
    Column: node, Scroll: node, If: node, Alignment: {}, BarState: {}, Space: {}, PageStyles: {}, findSettings, SETTINGS_SHORTCUTS,
    ViewPU: { create() {} }, SettingsSearchResults: class {
      constructor(_parent, props) { visibleResults = Array.from(props.items, item => item.id); }
    }
  });
  const search = Object.assign(new Search(), { query: 'w', app: { providerProfiles: searchProfiles },
    observeComponentCreation2(render, element) {
      render(1, true);
      if (element.name === 'SettingsSearchResults') refreshResults = () => render(1, false);
    },
    ifElseBranchUpdateFunction(_branch, render) { render(); },
    updateStateVarsOfChildByElmtId(_id, props) { visibleResults = Array.from(props.items, item => item.id); }
  });
  search.initialRender();
  assert.ok(visibleResults.length > 1);
  search.query = 'webdva'; refreshResults();
  assert.deepEqual(visibleResults, ['webdav-backup-settings']);
  search.query = 'zzzzzz'; refreshResults();
  assert.deepEqual(visibleResults, []);
  search.query = '  '; refreshResults();
  assert.deepEqual(visibleResults, Object.keys(SHORTCUT_LABELS));
  const Results = controller('SettingsSearchPanel', ['unavailable', 'select'], {}, 'SettingsSearchResults');
  const shortcutEvents = [];
  const results = Object.assign(new Results(), { editable: false,
    getUIContext: () => ({ getFocusController: () => ({ clearFocus: () => shortcutEvents.push('blur') }) }),
    onSelect: item => shortcutEvents.push([item.route, item.param]) });
  results.select(SETTINGS_SHORTCUTS[0]);
  assert.deepEqual(shortcutEvents, []);
  results.select(SETTINGS_SHORTCUTS.find(item => item.id === 'open-appearance'));
  results.editable = true;
  results.select(SETTINGS_SHORTCUTS[0]);
  assert.deepEqual(shortcutEvents, ['blur', ['appearance', undefined], 'blur', ['productivity', 'memory']]);
  console.log('PASS mounted settings results refresh, restore shortcuts on clear and preserve edit guards');
  const ResultKeys = controller('SettingsSearchPanel', ['unavailable', 'select', 'selection', 'confirmResult', 'handleKey', 'resetSelection'],
    { KeyType: { Down: 'down' }, KeyCode: { KEYCODE_ESCAPE: 27 }, resultStep: (e, visible) => e.page ? visible : e.step, ScrollAlign: { AUTO: 1 },
      Edge: { Top: 0 } }, 'SettingsSearchResults');
  const location = [];
  const finder = Object.assign(new ResultKeys(), { editable: false, composing: true, visibleCount: 3, index: 0,
    items: [{ id: 'locked', requiresEditable: true }, { id: 'a' }, { id: 'disabled', requiresEditable: true }, { id: 'b' }, { id: 'c' }],
    scroller: { scrollToIndex: i => location.push(i), scrollEdge: () => location.push('top') }, getUIContext: results.getUIContext,
    onClose: () => location.push('exit'), onSelect: item => location.push(item.id) });
  const step = (n, overrides = {}) => finder.handleKey({ type: 'down', step: n, stopPropagation() {}, ...overrides });
  assert.equal(finder.selection(), 1);
  assert.equal(step(1), false); finder.confirmResult(); assert.deepEqual(location, []);
  finder.composing = false;
  assert.ok(step(1)); finder.confirmResult();
  assert.ok(step(0, { page: true })); finder.confirmResult(); finder.resetSelection(); finder.confirmResult();
  finder.editable = true; finder.confirmResult();
  assert.ok(step(0, { keyCode: 27 }));
  assert.deepEqual(location, [3, 'b', 4, 'c', 'top', 'a', 'locked', 'exit']);
  finder.items = []; finder.confirmResult(); assert.equal(step(1), false);
  console.log('PASS desktop settings keyboard search skips disabled entries, respects IME and handles empty results');

  const setupLinks = [];
  const setupContext = { openLink: async (url, options) => { setupLinks.push({ url, options }); } };
  const Ima = controller('ImaSettingsPanel', ['openSetup'], {
    IMA_SETUP_URL: 'https://ima.qq.com/agent-interface'
  });
  await Object.assign(new Ima(), { getUIContext: () => ({ getHostContext: () => setupContext }) }).openSetup();
  assert.equal(setupLinks[0].url, 'https://ima.qq.com/agent-interface');
  assert.equal(setupLinks[0].options.appLinkingOnly, false);

  const knowledgeBaseAccess = { enabled: false, initialize() {}, async setEnabled(value) { this.enabled = value; } };
  let providerLoads = 0;
  const KnowledgeBases = controller('KnowledgeBaseSettingsPanel', ['aboutToAppear', 'aboutToDisappear', 'toggle', 'reloadIma'], {
    knowledgeBaseAccess, imaClient: { async load() { providerLoads++; return { enabled: true }; } }
  });
  const knowledge = Object.assign(new KnowledgeBases(), {
    getUIContext: () => ({ getHostContext: () => ({}) })
  });
  knowledge.aboutToAppear();
  assert.equal(knowledge.accessEnabled, false);
  assert.equal(providerLoads, 0);
  await knowledge.toggle(true);
  assert.equal(knowledge.accessEnabled, true);
  assert.equal(knowledge.imaStatus, t('已启用'));
  await knowledge.toggle(false);
  assert.equal(knowledge.accessEnabled, false);
  assert.equal(providerLoads, 1);
  console.log('PASS knowledge base setup opens the official credentials page and defers providers until enabled');

  const Reveal = controller('SettingsPanel', ['revealSearchTarget'], {
    Space: { md: 12 }, SettingsRevealFrame: class { constructor(onIdle) { this.onIdle = onIdle; } }
  });
  const frames = [], offsets = [];
  const reveal = Object.assign(new Reveal(), { active: false, searchTarget: 'browser-enabled', viewportId: 'settings-items-tools',
    scroller: { scrollBy: (_x, y) => offsets.push(y) }, getUIContext: () => ({
      postFrameCallback: frame => frames.push(frame), vp2px: value => value * 2, px2vp: value => value / 2,
      getComponentUtils: () => ({ getRectangleById: id => id === 'settings-items-tools' ?
        { windowOffset: { y: 120 }, size: { height: 300 } } : { windowOffset: { y: 450 }, size: { height: 40 } } })
    }) });
  reveal.revealSearchTarget(); assert.equal(frames.length, 0);
  reveal.active = true; reveal.revealSearchTarget(); frames.shift().onIdle();
  assert.deepEqual(offsets, [47]);
  reveal.revealSearchTarget(); reveal.searchTarget = ''; frames.shift().onIdle();
  assert.deepEqual(offsets, [47], 'A stale frame cannot scroll after leaving the result');
  console.log('PASS a switch result scrolls to its row after the settings page is shown');

  // ArkUI calls createOrGetNode on the view bound to attributeModifier.
  const widget = new Proxy({}, { get: () => () => {} });
  const fields = [];
  const Editor = controller('McpFormFields', ['field'], {
    InputType: { Normal: 0, URL: 1, Password: 2 }, CopyOptions: {}, Color: { Transparent: 0 }, Radius: {}, MCP_MASK, Styles: { input: 'input' },
    TextInput: {
      create() {}, fontFamily() {}, defaultFocus() {}, type() {}, accessibilityText() {}, showPasswordIcon() {}, padding() {},
      backgroundColor() {}, border() {}, borderRadius() {}, onChange() {}, onAppear() {}, onFocus() {}, onBlur() {}, copyOption() {},
      id(id) { fields.push({ id }); },
      attributeModifier(style) { 'use strict'; this.createOrGetNode().style = style; },
      height(height) { fields.at(-1).height = height; }
    }
  });
  for (const desktop of [false, true]) {
    fields.length = 0;
    const editor = Object.assign(new Editor(), { desktop, appearance: {},
      observeComponentCreation2: render => render(1, true), createOrGetNode: () => fields.at(-1)
    });
    const ids = ['productivity-name', 'mcp-url', 'mcp-token', 'mcp-command', 'mcp-arg-1', 'mcp-env-2', 'mcp-cwd'];
    for (const id of ids) editor.field(id, id, () => '', '', () => {}, id === 'mcp-token' ? 2 : 0);
    assert.deepEqual(fields, ids.map(id => ({ id, style: 'input', height: desktop ? 42 : 48 })));
  }
  console.log('PASS MCP editor input modifiers retain the ArkUI view on phone and desktop');

  // Replay a child update during the route's exit, after the parent has released all drafts.
  const Panel = controller('McpEditorPanel', ['formFields'], { If: widget, ForEach: widget, McpFormFields: class {} });
  const batchEditor = new McpEditorViewModel();
  batchEditor.start([]); batchEditor.showJson();
  batchEditor.input(JSON.stringify({ mcpServers: { one: { command: 'a' }, two: { command: 'b' }, three: { command: 'c' } } }));
  batchEditor.showForm(); batchEditor.current = 2;
  const departing = batchEditor.forms[2];
  let finalProps, updateChild;
  Object.assign(new Panel(), { editor: batchEditor, ifElseBranchUpdateFunction() {},
    observeComponentCreation2(update, element) {
      if (element === widget) update(1, false);
      else updateChild = update;
    },
    forEachUpdateFunction(_id, rows, render) { rows.forEach(render); },
    updateStateVarsOfChildByElmtId(_id, props) { finalProps = props; }
  }).formFields();
  batchEditor.dispose(); updateChild(2, false);
  assert.equal(finalProps.form, departing);
  assert.equal(finalProps.form.name, 'three');
  console.log('PASS a departing batch editor never looks up an obsolete form index');

  const library = new Forms();
  const scrolls = [];
  Object.assign(library, { desktop: true, panelWidth: 800, appearance: { effectStrength: 1 }, memoryQuery: '',
    results: { scrollEdge: edge => scrolls.push(edge) }, getUIContext: () => ui,
    app: { active: { id: 'c', projectId: 'p', lastMemoryVersions: ['g:4', 'p:1', 'x:3', 'c:6'] },
      productivity: { memories: [
        { id: 'p', projectId: 'p', content: '旅程 C++', updatedAt: 2 },
        { id: 'g', content: 'C++', updatedAt: 4 },
        { id: 'x', threadId: 'x', content: '旅程 C++', updatedAt: 3 },
        { id: 'c', threadId: 'c', content: 'Plan', updatedAt: 6 }
      ] } } });
  assert.equal(library.split(), true);
  library.panelWidth = 620; assert.equal(library.split(), false);
  library.panelWidth = 1280; library.desktop = false; assert.equal(library.split(), false, 'Wide tablets retain touch controls');
  library.desktop = true;
  assert.deepEqual([0, 1, 2, 3, 4, 5].map(i => library.filtered(i).length), [4, 3, 1, 1, 2, 2]);
  library.selectFilter(4);
  assert.deepEqual(library.memories().map(m => m.id), ['c', 'g'], 'Skip changed versions and foreign chats');
  library.search(' c++ ');
  assert.deepEqual(library.memories().map(m => m.id), ['g']);
  assert.deepEqual([0, 1, 2, 3, 4, 5].map(i => library.filtered(i).length), [3, 2, 1, 1, 1, 1]);
  library.selectFilter(5); library.selectFilter(5);
  assert.deepEqual(library.memories().map(m => m.id), ['x']);
  assert.equal(library.searchKey({ type: 'down', keyCode: 27, stopPropagation() {} }), true);
  assert.equal(library.memoryQuery, '');
  assert.deepEqual(scrolls, Array(4).fill('top'));
  assert.equal(library.resultShift, 0);
  console.log('PASS responsive memory library scopes, current versions, filtered totals, Esc and scroll reset');

  // Replay the compiled observers without reconstructing the builder, as on a retained screen.
  let shown, empty, cardProps;
  const observers = [];
  Object.assign(library, {
    observeComponentCreation2: update => observers.push(update),
    ifElseBranchUpdateFunction: branch => { empty = branch === 0; },
    forEachUpdateFunction: (id, rows, build, key) => { shown = Array.from(rows, key); }
  });
  library.memoryRows();
  const refresh = () => observers.forEach((update, index) => update(index, false));
  refresh(); assert.deepEqual(shown, ['c:6', 'x:3']);
  library.search('旅程'); refresh(); assert.deepEqual(shown, ['x:3']); assert.equal(empty, false);
  library.selectFilter(4); refresh(); assert.deepEqual(shown, []); assert.equal(empty, true);
  library.search('++'); refresh(); assert.deepEqual(shown, ['g:4']); assert.equal(empty, false);
  observers.length = 0;
  library.ifElseBranchUpdateFunction = (branch, invoke) => invoke();
  library.updateStateVarsOfChildByElmtId = (id, props) => { cardProps = props; };
  library.memoryCard(library.memories()[0]);
  observers.shift()(0, true);
  refresh(); assert.equal(cardProps.hit.match, '++');
  library.search('C++'); refresh(); assert.equal(cardProps.hit.match, 'C++');
  library.search(''); refresh(); assert.equal(cardProps.hit, undefined);
  console.log('PASS retained ArkUI observers update memory IDs, empty state and search highlights without rebuilding the screen');

  const app = { busy: false, active: { id: 'chat' }, productivity: defaultProductivity(), error: 'disk unavailable' };
  app.productivity.servers.push({ id: 'server', name: 'MCP', url: 'https://example.com/mcp', credentialAlias: 'saved-alias', enabled: true });
  app.mcpDraft = async id => ({ ...blankMcp(), name: 'MCP', url: 'https://example.com/mcp', auth: 'bearer', token: MCP_MASK });
  let fail = true;
  app.saveProductivity = async data => { if (fail) return false; app.productivity = data; return true; };
  app.productivity.memories.push({ id: 'existing-memory', content: 'previous preference', threadId: '', updatedAt: 1 });
  for (const tab of ['memory', 'mcp']) {
    let close, confirmation, refocused;
    const closed = [];
    const form = Object.assign(new Forms(), { desktop: true, editorOnly: true, tab, app, busy: false, mcp: new McpEditorViewModel(), cancellation: {},
      entryId: tab === 'mcp' ? 'server' : 'existing-memory', appearance: {}, onReady: callback => { close = callback; },
      getUIContext: () => ({ showAlertDialog: options => { confirmation = options; },
        getFocusController: () => ({ requestFocus: id => { refocused = id; } }) }), onClose: x => closed.push(x) });
    form.aboutToAppear(); await new Promise(setImmediate);
    if (tab === 'memory') { form.scope = 'thread'; }
    else { form.mcp.forms[0].token = 'test-input'; form.mcp.changed(); assert.ok(!form.formState().includes('test-input')); }
    form.busy = true; close(); assert.ok(!confirmation);
    form.busy = false; close(); assert.ok(confirmation);
    confirmation.primaryButton.action(); assert.equal(refocused, undefined);
    confirmation.onDidDisappear();
    assert.equal(refocused, tab === 'memory' ? 'productivity-content' : undefined);
    refocused = undefined; close();
    assert.deepEqual(closed, []);
    assert.equal(tab === 'mcp' ? form.mcp.forms[0].token : form.scope, tab === 'mcp' ? 'test-input' : 'thread');
    confirmation.secondaryButton.action(); confirmation.onDidDisappear();
    assert.equal(refocused, undefined);
    assert.deepEqual(closed, ['']);
    form.aboutToAppear(); await new Promise(setImmediate);
    confirmation = undefined; close();
    assert.ok(!confirmation);
    assert.deepEqual(closed, ['', '']);
  }
  console.log('PASS desktop editors retain unsaved content and scope, block dismissal while saving and skip prompts for clean forms');
  const memory = form(app, 'memory', 'existing-memory');
  memory.value.content = 'local preference'; memory.value.scope = 'thread';
  assert.equal(app.productivity.memories[0].content, 'previous preference', 'Opening and typing cannot mutate the saved record');
  await memory.value.save();
  assert.equal(memory.value.error, app.error); assert.equal(memory.closed.length, 0);
  fail = false;
  for (const method of ['getPromptAction', 'showToast']) {
    const editor = form(app, 'memory', 'existing-memory');
    editor.value.content = 'updated ' + method;
    editor.value.getUIContext = () => ({ ...ui, getPromptAction() {
      if (method === 'getPromptAction') throw Error('prompt detached');
      return { showToast() { throw Error('toast detached'); } };
    } });
    await editor.value.save();
    assert.equal(app.productivity.memories[0].content, editor.value.content);
    assert.deepEqual(editor.closed, [''], 'An unavailable prompt must not turn a saved memory into a failed edit');
    assert.equal(editor.value.error, '');
  }
  await memory.value.save();
  assert.equal(app.productivity.memories[0].content, 'local preference'); assert.equal(memory.closed.length, 1);
  assert.equal(app.productivity.memories[0].threadId, 'chat');
  app.active = {id:'elsewhere',projectId:'a'};
  const other = form(app, 'memory', 'existing-memory');
  other.value.memoryFilter = 0; assert.equal(other.value.memories().length,1);
  other.value.memoryQuery = ' LOCAL '; assert.equal(other.value.memories().length, 1);
  other.value.memoryQuery = 'absent'; assert.equal(other.value.memories().length, 0);
  other.value.memoryQuery = '';
  other.value.memoryFilter = 1; assert.equal(other.value.memories().length,0);
  await other.value.save(); assert.equal(app.productivity.memories[0].threadId,'chat');
  other.value.scope = 'project'; await other.value.save();
  assert.equal(app.productivity.memories[0].projectId,'a'); assert.equal(other.value.memories().length,1);
  app.active.projectId = 'b'; assert.equal(other.value.memories().length,0);
  await other.value.save(); assert.equal(app.productivity.memories[0].projectId,'a');
  console.log('PASS editor drafts, failed save/retry, all vs applicable memories and preserving original chat/project scope');

  let returned, route;
  const list = form(app, 'mcp');
  list.value.onEdit = (tab, id, onReturn) => { route = { tab, id }; returned = onReturn; };
  list.value.openEditor('server');
  assert.equal(route.tab, 'mcp'); assert.equal(route.id, 'server');
  const mcp = form(app, 'mcp', 'server');
  await new Promise(setImmediate);
  assert.equal(mcp.value.mcp.forms[0].auth, 'bearer'); assert.equal(mcp.value.mcp.forms[0].token, MCP_MASK);
  const requests = [];
  app.changeMcp = async request => { requests.push(request); return { warning: 'credential cleanup pending' }; };
  await mcp.value.save();
  assert.equal(requests[0].edits[0].id, 'server'); assert.equal(requests[0].edits[0].draft.token, MCP_MASK);
  returned(mcp.closed[0]); assert.equal(list.value.error, 'credential cleanup pending');
  mcp.value.mcp.forms[0].token = 'test-only-token'; mcp.value.mcp.changed(); await mcp.value.save();
  assert.equal(requests[1].edits[0].draft.auth, 'bearer'); assert.equal(requests[1].edits[0].draft.token, 'test-only-token');
  mcp.value.mcp.showJson(); assert.match(mcp.value.mcp.text, /test-only-token/);
  mcp.value.aboutToDisappear();
  assert.equal(mcp.value.mcp.forms[0].token, ''); assert.equal(mcp.value.mcp.text, '');
  assert.equal(mcp.value.mcp.choices.length, 0); assert.equal(mcp.value.cancellation.cancelled, true);
  console.log('PASS MCP saved-credential retention, warning return and raw-token disposal');

  const Provider = controller('ProviderEditorPanel', ['aboutToAppear', 'aboutToDisappear', 'locked', 'discover', 'refreshCatalog',
    'matches', 'toggleFound', 'matchingUnaddedModels', 'allMatchingModelsSelected', 'toggleAllMatchingModels'],
    { Cancellation: model('services/Cancellation').Cancellation, discoverModels: async () => [{ id: 'discovered-model' }], initializeModelCatalog: async () => {}, refreshModelCatalog: async () => false });
  const editor = new ProviderEditorViewModel(); editor.reset();
  editor.baseUrl = 'https://example.com/v1'; editor.apiKey = 'test-only-key'; editor.balanceApiKey = 'test-balance-key';
  let discoveries = 0;
  const provider = Object.assign(new Provider(), { app: { busy: false, providerProfiles: [] }, editor,
    page: 'service', initialModelError: '', discovering: false, getUIContext: () => ui,
    onDiscovered: models => { discoveries++; assert.equal(models[0], 'discovered-model'); } });
  provider.aboutToAppear(); await provider.discover();
  assert.equal(discoveries, 1);
  for (const page of ['models', 'discovery']) {
    const child = Object.assign(new Provider(), { editor, page, initialModelError: '' });
    child.aboutToAppear(); editor.addModels('manual-model'); child.aboutToDisappear();
    assert.equal(editor.apiKey, 'test-only-key', 'Returning from model pages must retain the service draft key');
    assert.equal(editor.balanceApiKey, 'test-balance-key');
  }
  assert.ok(editor.modelList.includes('manual-model'));
  const inFlight = provider.discover();
  const signal = provider.discoverySignal;
  provider.aboutToDisappear();
  await inFlight;
  assert.equal(signal.cancelled, true);
  assert.equal(discoveries, 1, 'Closing discovery prevents late navigation');
  assert.equal(editor.apiKey, ''); assert.equal(editor.balanceApiKey, '');
  console.log('PASS model subpages share the draft and clear its raw key only when leaving the service');

  const discovery = Object.assign(new Provider(), { editor, page: 'discovery', modelQuery: '', selectedModels: new Set(),
    foundModels: ['manual-model', 'new-small', 'new-large', 'extra-model'] });
  discovery.aboutToAppear();
  const allMatchingSelected = () => discovery.allMatchingModelsSelected(discovery.matchingUnaddedModels());
  const selected = () => Array.from(discovery.selectedModels);
  discovery.toggleAllMatchingModels();
  assert.equal(allMatchingSelected(), true);
  assert.deepEqual(selected(), ['new-small', 'new-large', 'extra-model']);
  discovery.modelQuery = ' NEW- ';
  discovery.toggleAllMatchingModels();
  assert.deepEqual(selected(), ['extra-model'], 'Deselecting matches preserves selections outside the search');
  discovery.toggleAllMatchingModels();
  assert.equal(allMatchingSelected(), true);
  discovery.toggleFound('new-small', false);
  assert.equal(allMatchingSelected(), false);
  discovery.toggleAllMatchingModels();
  assert.deepEqual(selected(), ['extra-model', 'new-large', 'new-small'], 'Selecting matches keeps each model once');
  discovery.modelQuery = 'manual';
  assert.equal(discovery.matchingUnaddedModels().length, 0);
  assert.equal(allMatchingSelected(), false);
  discovery.modelQuery = '';
  discovery.toggleAllMatchingModels();
  assert.deepEqual(selected(), []);
  assert.deepEqual(Array.from(editor.modelList), ['manual-model'], 'Selection alone does not add models to the service draft');
  const manyIds = Array.from({ length: 1201 }, (_, i) => 'provider/model-' + i);
  discovery.foundModels = ['manual-model', ...manyIds];
  discovery.toggleAllMatchingModels();
  assert.deepEqual(selected(), manyIds);
  editor.addModels(selected().join('\n'));
  assert.deepEqual(Array.from(editor.modelList), discovery.foundModels);
  console.log('PASS bulk model selection follows search, excludes existing models and preserves other selections');

  const ModelPicker = controller('ModelPickerPanel', ['isDefault', 'modelMedia', 'isCurrent', 'groups',
    'runs', 'expanded', 'toggleGroup', 'filter', 'selectedGroup', 'handleKey', 'confirm', 'choose'], {
    Motion: { fast: 160, desktop: 120 }, KeyType: { Down: 'down' }, KeyCode: { KEYCODE_ESCAPE: 27 },
    resultStep: (event, page) => event.page ? page : event.step, ScrollAlign: { AUTO: 'auto' }, Edge: { Top: 'top' },
    ...model('model/ProviderProfiles'),
    ProviderGroup: class { constructor(providerId, name) { Object.assign(this, { providerId, name, choices: [] }); } }
  });
  const providerProfile = { id: 'hinted', protocol: 'chat-completions', baseUrl: 'https://fixture.invalid',
    modelSpecs: [{ id: 'vision', media: { textInput: true, imageInput: true, textOutput: true } },
      { id: 'art', media: { textInput: true, imageOutput: true } }] };
  const picker = Object.assign(new ModelPicker(), { app: { providerProfiles: [providerProfile],
    defaultChatModel: { providerId: 'hinted', modelId: 'vision' } } });
  assert.equal(picker.isDefault({ providerId: 'hinted', modelId: 'vision' }), true);
  assert.equal(picker.modelMedia({ providerId: 'hinted', modelId: 'vision' }).imageInput, true);
  assert.equal(picker.modelMedia({ providerId: 'hinted', modelId: 'unknown' }), undefined);
  picker.app.modelChoices = [
    { providerId: 'hinted', providerName: 'Primary', modelId: 'vision', alias: 'My Lens' },
    { providerId: 'other', providerName: 'Studio', modelId: 'vision' },
    { providerId: 'other', providerName: 'Studio', modelId: 'chat-pro' }
  ];
  picker.thread = { modelRef: { providerId: 'other', modelId: 'chat-pro' } };
  picker.query = '';
  assert.equal(picker.groups()[0].choices[0].modelId, 'chat-pro');
  assert.equal(picker.app.modelChoices[0].providerId, 'hinted');
  picker.query = 'lens VISION';
  assert.equal(picker.groups().length, 1);
  assert.equal(picker.groups()[0].choices[0].modelId, 'vision');
  assert.equal(picker.groups()[0].providerId, 'hinted');
  picker.query = '  VISION   Studio ';
  assert.equal(picker.groups().length, 1);
  assert.equal(picker.groups()[0].providerId, 'other');
  assert.equal(picker.groups()[0].choices[0].modelId, 'vision');
  console.log('PASS picker prioritizes the active model without changing settings and searches across provider and model');
  const animations = [];
  picker.folded = [];
  picker.appearance = { effectStrength: 1 };
  picker.getUIContext = () => ({ animateTo: (options, update) => { animations.push(options.duration); update(); } });
  picker.query = '';
  picker.toggleGroup('other');
  assert.equal(picker.expanded('other'), false);
  assert.equal(picker.expanded('hinted'), true);
  picker.query = '  Studio  5  5.4  mini  ';
  assert.equal(picker.expanded('other'), true);
  picker.toggleGroup('other');
  assert.deepEqual(Array.from(picker.runs('GPT-5.4-Mini')), ['GPT-', '5.4', '-', 'Mini', '']);
  assert.deepEqual(Array.from(picker.runs('Studio')), ['', 'Studio', '']);
  picker.query = ' ';
  assert.equal(picker.expanded('other'), false);
  picker.appearance.effectStrength = 0;
  picker.toggleGroup('other');
  assert.equal(picker.expanded('other'), true);
  assert.deepEqual(animations, [160, 0]);
  console.log('PASS provider folding survives search, highlights preserve case and reduced motion disables animation');

  const jumps = [], selections = [];
  let pickerReturns = 0, pickerFocus = 0;
  const nav = (step, page = false) => picker.handleKey({ type: 'down', step, page, stopPropagation() {} });
  Object.assign(picker, { desktop: true, hasEffortPage: true, cursor: 0, pageSize: 5, composing: false, scroller: {
    scrollToItemInGroup: (...args) => jumps.push(args), scrollEdge: edge => jumps.push(edge)
  }, onBack: () => pickerReturns++ });
  picker.getUIContext = () => ({ animateTo: (_, change) => change(),
    getFocusController: () => ({ activate: active => { if (active) pickerFocus++; } }) });
  picker.app.selectModel = async (...args) => { selections.push(args); return true; };
  assert.equal(nav(1, true), true);
  assert.deepEqual(jumps.pop(), [1, 0, false, 'auto']);
  await picker.confirm();
  assert.deepEqual(selections.pop(), ['hinted', 'vision']);
  assert.equal(pickerReturns, 1);
  picker.toggleGroup('other'); assert.equal(picker.cursor, 0);
  nav(-1); assert.deepEqual(jumps.pop(), [1, 0, false, 'auto'], 'Collapsed provider headers are not choices');
  picker.filter('vision'); assert.equal(jumps.pop(), 'top');
  nav(1); assert.deepEqual(jumps.pop(), [1, 0, false, 'auto']);
  nav(-1); await picker.confirm();
  assert.deepEqual(selections.pop(), ['other', 'vision'], 'Same model ID under another provider keeps its own identity');
  picker.composing = true; assert.equal(nav(1), false); picker.confirm();
  picker.composing = false; picker.app.busy = true; picker.confirm(); picker.app.busy = false;
  picker.filter('no-results'); assert.equal(nav(1), false); picker.confirm();
  assert.equal(selections.length, 0);
  assert.equal(picker.handleKey({ keyCode: 27, type: 'down', stopPropagation() {} }), true);
  assert.equal(pickerReturns, 3); assert.equal(pickerFocus, 3);
  console.log('PASS desktop model search skips folded groups, respects IME composition and commits only the intended provider');

  const EffortPicker = controller('ReasoningEffortPicker', ['firstRowSize', 'select', 'resetPreview', 'preview']);
  let saveStop;
  const effort = Object.assign(new EffortPicker(), { value: 'default', selectionKey: 'm1', onPreview() {},
    onSelect: value => new Promise(resolve => { selections.push(value); saveStop = resolve; }) });
  for (let count = 1; count <= 8; count++) {
    effort.efforts = Array.from({ length: count }, (_, index) => index ? 'stop-' + index : 'default');
    assert.ok(effort.firstRowSize() <= 4 && count - effort.firstRowSize() <= 4);
    if (count > 4) assert.ok(Math.abs(2 * effort.firstRowSize() - count) <= 1);
  }
  const saving = effort.select(5); await effort.select(7);
  assert.deepEqual(selections, ['stop-5']); assert.equal(effort.previewIndex, 5);
  saveStop(false); await saving; assert.equal(effort.previewIndex, 0);
  effort.busy = true; await effort.select(2); effort.busy = false;
  effort.disabled = true; await effort.select(1); assert.equal(selections.length, 1);
  console.log('PASS effort buttons use balanced rows and the same single-commit and rollback rules as touch');

  const { canReference, matchingReferences } = model('model/ThreadSuggestions');
  const current = { id: 'here', references: [{ threadId: 'linked' }] };
  const lazy = { id: 'earlier', historySize: 6, records: [] };
  assert.equal(canReference(current, lazy), true);
  for (const excluded of [{ id: 'here' }, { id: 'linked' }, { sideChat: true }, { historySize: 0 }]) {
    assert.equal(canReference(current, { ...lazy, ...excluded }), false);
  }
  assert.equal(canReference(current, { id: 'other', records: [{ role: 'assistant', status: 'failed' }] }), false);
  const pool = Array.from({ length: 503 }, (_, i) => ({
    ...lazy, id: String(i), title: i % 3 ? 'Find it' : 'Other', projectId: i % 4 ? 'work' : undefined,
    updatedAt: i * 137 % 37, sideChat: i % 17 === 0, historySize: i % 7 ? 6 : 0
  }));
  for (const projectId of [undefined, 'work', 'empty']) {
    const active = { ...current, projectId };
    for (const query of ['', '  FIND ', 'other', 'none']) {
      for (const list of [pool, pool.slice().reverse(), pool.slice(0, 4)]) {
        const expected = list.filter(item => item.title.toLowerCase().includes(query.trim().toLowerCase()) && canReference(active, item))
          .sort((a, b) => Number(!!projectId && b.projectId === projectId) -
            Number(!!projectId && a.projectId === projectId) || b.updatedAt - a.updatedAt).slice(0, 6);
        assert.deepEqual(Array.from(matchingReferences(list, active, query)), expected);
        assert.equal(matchingReferences(list, active, query, true).length, Number(expected.length > 0));
      }
    }
  }
  const recent = pool.slice(1, 7).map((item, i) => ({ ...item, updatedAt: 99 - i }));
  const older = { ...lazy, id: 'old', updatedAt: 1, get records() { throw Error('Should not inspect low-ranked messages'); } };
  assert.deepEqual(Array.from(matchingReferences(recent.concat(older), current, '')), recent);
  assert.equal(matchingReferences([recent[0], { get updatedAt() { throw Error('Only check existence'); } }], current, '', true).length, 1);
  console.log('PASS bounded references match full ranking including ties, projects, deferred history and exclusions');

  const glyphs = [];
  const picture = 'picture glyph';
  let pictureId;
  const glyphNode = create => new Proxy({ create }, { get: (target, key) => target[key] || (() => {}) });
  const { modelMediaGlyphs } = loadBuilders('views/ModelMediaGlyphs', {
    ...model('model/ModelMetadata'), Row: glyphNode(() => {}), If: glyphNode(() => {}),
    Text: glyphNode(value => glyphs.push(value)), Stack: glyphNode(() => {}),
    SymbolGlyph: glyphNode(resource => {
      // The compact picker renders the picture first. ArkUI resolves system symbols to SDK resource IDs at build time.
      pictureId ??= resource.id;
      glyphs.push(resource.id === pictureId ? picture : '→');
    }),
    $r: name => name, FontWeight: { Medium: 500, Lighter: 300 }, TextAlign: { Center: 1 },
  });
  const badge = { appearance: {}, media: undefined,
    observeComponentCreation2(render) { render(1, true); },
    ifElseBranchUpdateFunction(_branch, render) { render(); },
  };
  const display = media => {
    glyphs.length = 0;
    badge.media = media;
    modelMediaGlyphs.call(badge, badge);
    return glyphs.slice();
  };
  assert.deepEqual(display({ textInput: true, textOutput: true }), ['T', '→', 'T']);
  assert.deepEqual(display(picker.modelMedia({ providerId: 'hinted', modelId: 'art' })), ['T', '→', picture]);
  assert.deepEqual(display(picker.modelMedia({ providerId: 'hinted', modelId: 'vision' })), [picture, 'T', '→', 'T']);
  assert.deepEqual(display({ imageInput: true }), [picture, '→', '?']);
  assert.deepEqual(display(undefined), []);
  badge.framed = true;
  assert.deepEqual(display({ imageInput: true, textInput: true, textOutput: true }), ['T', picture, '→', 'T']);
  assert.deepEqual(display({ imageOutput: true }), ['?', '→', picture]);
  assert.deepEqual(display(undefined), []);
  console.log('PASS chat picker keeps the default marker and renders input and output glyphs in order');

  const Image = controller('ImageGenerationPanel', ['aboutToAppear', 'providers', 'locked', 'knownModels', 'applySelection',
    'chooseProvider', 'addProvider', 'save'], { ...model('model/ProviderEndpoint'), ...model('model/ProviderProfiles') });
  const legacy = { id: 'chat', enabled: true, protocol: 'chat-completions', imageModels: {
    protocol: 'seedream-images', baseUrl: 'https://example.com/images', models: ['legacy-first', 'legacy-selected'] } };
  const imageApp = { providerProfiles: [legacy], productivity: { ...defaultProductivity(), options: {
    imageGeneration: { providerId: legacy.id, modelId: 'legacy-selected' } } } };
  let imageReturn, savedImage, imagePops = 0;
  imageApp.saveImageGeneration = async value => { savedImage = value; return true; };
  const image = Object.assign(new Image(), { app: imageApp, providerId: '', onSaved: () => imagePops++,
    onAddProvider: (protocol, onReturn) => { assert.equal(protocol, 'seedream-images'); imageReturn = onReturn; } });
  image.aboutToAppear();
  assert.equal(image.modelId, 'legacy-selected'); assert.equal(image.baseUrl, legacy.imageModels.baseUrl);
  const unavailable = Object.assign(new Image(), { app: { providerProfiles: [], productivity: { options: {
    imageGeneration: { providerId: 'removed', protocol: 'gemini-images', modelId: 'explicit', baseUrl: 'https://example.com/image' }
  } } } });
  unavailable.aboutToAppear();
  assert.equal(unavailable.providers().length, 0);
  assert.equal(unavailable.providerId, 'removed'); assert.equal(unavailable.protocol, 'gemini-images');
  assert.equal(unavailable.modelId, 'explicit'); assert.equal(unavailable.baseUrl, 'https://example.com/image');
  image.addProvider();
  const added = { id: 'new', enabled: true, protocol: 'openai-images', models: ['new-model'] };
  imageApp.providerProfiles.push(added); imageReturn(added);
  image.aboutToAppear();
  assert.equal(image.modelId, 'new-model'); assert.equal(image.providerId, added.id); assert.equal(image.baseUrl, '');
  assert.equal(imageApp.productivity.options.imageGeneration.providerId, legacy.id);
  await image.save();
  assert.equal(imagePops, 1); assert.equal(savedImage.providerId, 'new'); assert.equal(savedImage.protocol, 'openai-images');
  console.log('PASS image settings load a legacy choice, show unavailable selections and preselect a newly added provider');

  let writes = 0, pops = 0, reject = true;
  let pendingAppearance;
  const Appearance = controller('AppearancePanel', ['save'], { AppearancePreferences: { async select() {
    if (reject) throw Error('storage unavailable');
    writes++;
    await pendingAppearance;
  } } });
  const appearance = Object.assign(new Appearance(), { choice: 'mode', mounted: true, saving: false, error: '', onDone: () => pops++ });
  await appearance.save({ mode: 'dark' }); assert.equal(pops, 0); assert.match(appearance.error, /storage unavailable/);
  reject = false;
  const disk = Promise.withResolvers(); pendingAppearance = disk.promise;
  const saveAppearance = appearance.save({ mode: 'dark' });
  assert.equal(appearance.saving, true); assert.equal(pops, 0);
  await appearance.save({ mode: 'system' }); assert.equal(writes, 1);
  disk.resolve(); await saveAppearance;
  assert.equal(pops, 1); assert.equal(appearance.saving, false);
  appearance.choice = ''; await appearance.save({ accent: 'green' }); assert.equal(pops, 1);
  const lateDisk = Promise.withResolvers(); pendingAppearance = lateDisk.promise;
  appearance.choice = 'mode';
  const lateAppearance = appearance.save({ mode: 'light' });
  appearance.mounted = false;
  lateDisk.resolve(); await lateAppearance;
  assert.equal(pops, 1, 'A completed write cannot dismiss a different page');
  console.log('PASS appearance subpage returns only after a successful save; inline changes stay on the main page');
})().catch(error => { console.error(error); process.exitCode = 1; });
