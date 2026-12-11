// Run after devecocli build --build-mode release. Exercise the actual obfuscated output.
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm'), assert = require('node:assert/strict');
const studio = process.env.DEVECO_STUDIO_HOME || path.join(process.env.ProgramFiles, 'Huawei/DevEco Studio');
const ts = require(path.join(studio, 'sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'));
const root = path.resolve(__dirname, '..');
const emitted = path.join(root, 'entry/build/default/cache/default/default@CompileArkTS/esmodule/release');
const names = JSON.parse(fs.readFileSync(path.join(emitted, 'obfuscation/nameCache.json'), 'utf8'));
const cache = new Map();
function load(file) {
  file = path.resolve(file);
  if (cache.has(file)) return cache.get(file);
  const exports = {}; cache.set(file, exports);
  const code = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021, experimentalDecorators: true }
  }).outputText;
  vm.runInNewContext(code, { exports, Observed: value => value, console, setTimeout, clearTimeout,
    require: id => {
      const normalized = /^@normalized:N&&&(.+)&$/.exec(id);
      if (normalized) return load(path.join(emitted, normalized[1] + '.ts'));
      if (id.startsWith('.')) return load(path.resolve(path.dirname(file), id + '.ts'));
      throw new Error('Unexpected release dependency: ' + id);
    }
  }, { filename: file });
  return exports;
}
function release(file, symbol, type = 'function') {
  const source = 'entry/src/main/ets/' + file + '.ets';
  const mapping = names[source];
  assert.ok(mapping, 'Missing release name mapping: ' + source);
  assert.ok(fs.statSync(path.join(emitted, mapping.obfName.replace(/\.ets$/, '.ts'))).mtimeMs >=
    fs.statSync(path.join(root, source)).mtimeMs, 'Rebuild release before testing: ' + source);
  const exported = names.PropertyCache[symbol];
  assert.ok(exported && exported !== symbol, 'Expected an obfuscated export: ' + symbol);
  const value = load(path.join(emitted, mapping.obfName.replace(/\.ets$/, '.ts')))[exported];
  assert.equal(typeof value, type, 'Missing release export: ' + symbol);
  return value;
}
const plain = value => JSON.parse(JSON.stringify(value));
const emptyData = release('model/Conversation', 'emptyData');
const parseAppData = release('model/Conversation', 'parseAppData');
const requestHistory = release('model/Conversation', 'requestHistory');
const data = plain(emptyData());
assert.deepEqual(Object.keys(data).sort(), ['activeThreadId', 'config', 'projects', 'threads', 'version']);
assert.equal(data.config.configured, false);
assert.equal(typeof data.config.credentialAlias, 'string');
data.config.userDocument = 'Keep my saved preferences.';
data.activeThreadId = 'saved-chat';
data.threads.push({ id: 'saved-chat', title: 'Saved conversation', updatedAt: 1, draft: 'Unsent text', messages: [
  { id: 'user-1', role: 'user', content: 'Saved question', status: 'complete', error: '' },
  { id: 'answer-1', role: 'assistant', content: 'Saved answer', status: 'complete', error: '' }
] });
const restored = plain(parseAppData(JSON.stringify(data)));
assert.deepEqual(restored, data);
assert.throws(() => parseAppData(JSON.stringify({ ...data, activeThreadId: 'missing' })));
assert.deepEqual(plain(requestHistory(restored.threads[0].messages, 'System instructions')), [
  { role: 'system', content: 'System instructions' }, { role: 'user', content: 'Saved question' },
  { role: 'assistant', content: 'Saved answer' }
]);
console.log('PASS obfuscated release reads existing conversation JSON, preserves drafts and settings, rejects invalid data and replays history');

const chatRequest = release('services/providers/ChatCompletionsProtocol', 'chatRequest');
const responsesRequest = release('services/providers/WireProtocols', 'responsesRequest');
const anthropicRequest = release('services/providers/WireProtocols', 'anthropicRequest');
const tools = [{ type: 'function', function: { name: 'read_file', description: 'Read text',
  parameters: { type: 'object', properties: { path: { type: 'string' } }, required: ['path'] } } }];
const messages = [{ role: 'user', content: 'Describe this', images: ['data:image/jpeg;base64,aGVsbG8='] }];
const chat = plain(chatRequest('test-model', messages, tools));
assert.equal(chat.model, 'test-model'); assert.equal(chat.stream, true);
assert.deepEqual(chat.messages[0].content[1], { type: 'image_url', image_url: { url: messages[0].images[0] } });
assert.deepEqual(chat.tools, tools); assert.equal(chat.tool_choice, 'auto');
const responses = plain(responsesRequest('test-model', messages, tools, 1024));
assert.equal(responses.max_output_tokens, 1024); assert.equal(responses.tools[0].name, 'read_file');
assert.equal(responses.input[0].content[1].image_url, messages[0].images[0]);
const anthropic = plain(anthropicRequest('test-model', messages, tools, 1024));
assert.equal(anthropic.max_tokens, 1024);
assert.deepEqual(anthropic.messages[0].content[1].source, { type: 'base64', media_type: 'image/jpeg', data: 'aGVsbG8=' });
assert.deepEqual(anthropic.tools[0].input_schema, tools[0].function.parameters);
console.log('PASS obfuscated release preserves all three model request schemas, tool parameters and image fields');

const Annotation = release('model/BrowserAnnotation', 'BrowserAnnotation');
const draft = new Annotation(); draft.begin(0.25, 0.5, 0.01); draft.move(0.75, 0.5); draft.end();
assert.deepEqual(plain(draft.strokes), [{ points: [{ x: 0.25, y: 0.5 }, { x: 0.75, y: 0.5 }], width: 0.01 }]);
draft.undo(); assert.equal(draft.dirty(), false);
console.log('PASS obfuscated release keeps annotation model properties and callbacks usable');

// Run the emitted ability startup: ambient global declarations must still resolve
// to the platform global object after top-level name obfuscation.
const initialized = [];
let privacyChanged, refreshRestoredPreferences;
const startupScope = { exports: {}, Date, AppStorage: { setOrCreate() {} }, require: id => {
  if (id === '@ohos:app.ability.UIAbility') return { default: class {} };
  if (id === '@ohos:window') return { default: {} };
  if (id === '@ohos:web.webview') return { default: { WebviewController: {
    initializeWebEngine() { initialized.push('web'); }
  } } };
  const normalized = /^@normalized:N&&&(.+)&$/.exec(id);
  assert.ok(normalized, 'Unexpected ability dependency: ' + id);
  const dependency = Object.entries(names).find(([, mapping]) => mapping?.obfName?.replace(/\.ets$/, '') === normalized[1]);
  assert.ok(dependency, 'Missing ability dependency mapping: ' + id);
  const moduleName = path.basename(dependency[0], '.ets');
  if (moduleName === 'DeviceForm') return { [names.PropertyCache.IS_PC || 'IS_PC']: false };
  if (moduleName === 'NativeDiagnosticLog') {
    return { [names.PropertyCache.configureNativeDiagnosticLog || 'configureNativeDiagnosticLog']: () => {} };
  }
  if (moduleName === 'BackupDeviceState') {
    return { [names.PropertyCache.configureBackupPreferenceRefresh || 'configureBackupPreferenceRefresh']:
      callback => { refreshRestoredPreferences = callback; } };
  }
  const symbol = { NativeActions: 'ShareInbox', HostedPrivacy: 'hostedPrivacy', HuaweiAccount: 'huaweiAccount',
    AutoCloudBackup: 'autoCloudBackup', BackgroundGeneration: 'backgroundGeneration',
    CompletionNotifications: 'completionNotifications' }[moduleName] || moduleName;
  if (symbol === 'hostedPrivacy') {
    return { [names.PropertyCache[symbol] || symbol]: {
      initialize(_context, onChange) { privacyChanged = onChange; }
    } };
  }
  const implementation = symbol === 'Diagnostics' ? { log() {}, acceptsLog: () => false } : {
    initialize() { initialized.push(symbol); }, receive() {}, setForeground() {}, refresh() {}, activate() {}
  };
  return { [names.PropertyCache[symbol] || symbol]: implementation };
} };
const abilityMapping = names['entry/src/main/ets/entryability/EntryAbility.ets'];
const abilityFile = path.join(emitted, abilityMapping.obfName.replace(/\.ets$/, '.ts'));
vm.runInNewContext(ts.transpileModule(fs.readFileSync(abilityFile, 'utf8'), {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }
}).outputText, startupScope, { filename: abilityFile });
const ability = new startupScope.exports.default();
ability.context = { getApplicationContext: () => ({ filesDir: '/test/files' }) };
ability.onCreate({}, {});
assert.equal(refreshRestoredPreferences, undefined, 'Restore preference hooks wait for consent');
assert.equal(startupScope._brushEngineContext, ability.context, 'Pen Kit receives the real global context');
assert.deepEqual(initialized, ['LanguagePreferences', 'AppearancePreferences']);
privacyChanged(true);
assert.deepEqual(initialized, ['LanguagePreferences', 'AppearancePreferences', 'DeveloperDiagnostics']);
assert.equal(typeof refreshRestoredPreferences, 'function', 'Restore preference refresh is registered through the emitted function export');
refreshRestoredPreferences();
assert.deepEqual(initialized.slice(-2), ['AppearancePreferences', 'LanguagePreferences']);
privacyChanged(true);
assert.equal(initialized.filter(item => item === 'web').length, 0);
console.log('PASS obfuscated release initializes global Pen Kit context and preferences, defers business until consent, and leaves Web initialization to its first view');

// Follow the emitted dynamic import across the real release module/export boundary.
// The platform WrappedBuilder is intercepted after module evaluation, without loading Pen Kit on the host.
let drawingCheckFinished = false;
process.once('beforeExit', () => {
  if (!drawingCheckFinished && !process.exitCode) {
    console.error('Release drawing builder check never completed');
    process.exitCode = 1;
  }
});
(async () => {
  const releaseFile = name => {
    const source = 'entry/src/main/ets/views/' + name + '.ets';
    const file = path.join(emitted, names[source].obfName.replace(/\.ets$/, '.ts'));
    assert.ok(fs.statSync(file).mtimeMs >= fs.statSync(path.join(root, source)).mtimeMs, 'Rebuild release: ' + name);
    return file;
  };
  const boardExports = {}, renders = [];
  vm.runInNewContext(ts.transpileModule(fs.readFileSync(releaseFile('DrawingBoard'), 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }
  }).outputText, { exports: boardExports, ViewPU: class {},
    wrapBuilder: builder => { assert.equal(typeof builder, 'function'); return { builder: options => renders.push(options) }; },
    require: () => ({})
  });
  const chatFile = releaseFile('ChatPanel');
  const tree = ts.createSourceFile(chatFile, fs.readFileSync(chatFile, 'utf8'), ts.ScriptTarget.Latest, true);
  const component = tree.statements.find(node => ts.isClassDeclaration(node) && node.members.some(member => member.name?.getText(tree) === 'openDrawing'));
  const methods = ['openDrawing', 'drawingSheet'].map(name => {
    const member = component.members.find(node => node.name?.getText(tree) === name);
    assert.ok(member, 'Missing release method: ' + name); return member.getText(tree);
  }).join('\n');
  const DrawingDraft = release('model/DrawingDraft', 'DrawingDraft');
  let loads = 0;
  const scope = { exports: {}, deviceInfo: { productModel: 'phone' }, canIUse: () => true,
    [names.PropertyCache.MAX_MESSAGE_ATTACHMENTS]: release('model/Productivity', 'MAX_MESSAGE_ATTACHMENTS', 'number'),
    [names.PropertyCache.DrawingDraft]: DrawingDraft, [names.PropertyCache.t]: value => value,
    makeBuilderParameterProxy: (_name, parameters) => Object.fromEntries(Object.entries(parameters).map(([key, read]) => [key, read()])),
    If: { create() {}, pop() {} }, require: id => {
      assert.equal(id, '@normalized:N&&&' + names['entry/src/main/ets/views/DrawingBoard.ets'].obfName.replace(/\.ets$/, '') + '&');
      loads++; return boardExports;
    }
  };
  vm.runInNewContext(ts.transpileModule(`class Composer { ${methods} } exports.Composer = Composer;`, {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }
  }).outputText, scope);
  const composer = Object.assign(new scope.exports.Composer(), {
    thread: { id: 'release-chat', attachments: [] }, app: { error: '' }, showDrawing: false,
    canAttach: () => true, getUIContext: () => ({ getFocusController: () => ({ clearFocus() {} }) }),
    observeComponentCreation2: callback => callback(1, true), ifElseBranchUpdateFunction: (_branch, create) => create()
  });
  await composer.openDrawing();
  assert.equal(composer.app.error, '');
  assert.ok(composer.drawingBuilder, 'Release dynamic import must resolve the exported drawing builder');
  assert.equal(composer.showDrawing, true); assert.equal(composer.drawingOpening, false);
  assert.ok(composer.drawingDraft instanceof DrawingDraft);
  composer.drawingSheet();
  assert.equal(renders.length, 1); assert.equal(renders[0].draft, composer.drawingDraft);
  assert.equal(typeof renders[0].onClose, 'function'); assert.equal(typeof renders[0].onAdd, 'function');
  await composer.openDrawing(); assert.equal(loads, 1, 'An open drawing must not load another screen');
  composer.showDrawing = false; await composer.openDrawing(); composer.drawingSheet();
  assert.equal(loads, 2); assert.equal(renders.length, 2);
  drawingCheckFinished = true;
  console.log('PASS obfuscated release dynamically loads, renders and reopens the actual drawing builder');
})().catch(error => { console.error(error); process.exitCode = 1; });
