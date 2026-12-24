// Build first. Exercise the real command transformation, view model and emitted picker callbacks.
const { loadBuilders } = require('./debug-artifact.cjs');
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm'), assert = require('node:assert/strict');
const { ts, compileModule, makeBuilderParameterProxy } = require('./arkts-test.cjs');
const root = path.resolve(__dirname, '../entry/src/main/ets'), cache = new Map();
const compile = code => compileModule(code, { decorators: true });
function load(file) {
  file = path.resolve(file + '.ets'); if (cache.has(file)) return cache.get(file);
  const exports = {}; cache.set(file, exports);
  vm.runInNewContext(compile(fs.readFileSync(file, 'utf8')), { exports,
    require: id => load(path.resolve(path.dirname(file), id)) });
  return exports;
}
const plain = value => JSON.parse(JSON.stringify(value));
const { skillQuery, skillDraft, matchingSkills, skillDisplayName, skillDescription, skillFragments } = load(root + '/model/SkillCompletion');
for (const token of ['$_reports', '$メモ', '$보고서', '$中文.Test']) {
  assert.equal(skillQuery(token).text, token.slice(1));
}
const { parseSkill } = load(root + '/model/Skills');
const { seedBuiltinSkills, builtinSkillInfo } = load(root + '/model/BuiltinSkills');
const settings = { webEnabled: true, skills: [] }; seedBuiltinSkills(settings);
for (const text of ['$20', 'US$20', 'cost$20', '$20.50', 'abc$notes', '\\$notes', '$ ', 'hello']) assert.equal(skillQuery(text), undefined, text);
assert.deepEqual(plain(skillQuery('$')), { start: 0, end: 1, text: '', token: '$' });
assert.equal(skillQuery('整理\n$随手').text, '随手');
assert.equal(skillQuery('$', 99), undefined);
const mid = '帮我 $modern-web-guidance 改进这个网页', query = skillQuery(mid, '帮我 $modern'.length);
assert.equal(mid.slice(query.start, query.end), '$modern-web-guidance');
// A Chinese sentence normally has no space after a comma. Moving the caret into
// a mention must never replace the following clause, closing punctuation or emoji.
for (const suffix of ['，按季度对比', '。再给出建议', '？', '：用中文', ', compare QoQ', '. Next', '）', '✨']) {
  const draft = '生成 $图表' + suffix;
  const hit = skillQuery(draft, '生成 $图'.length);
  assert.equal(hit.token, '$图表');
  const applied = skillDraft(draft, 'charts', hit);
  assert.equal(applied.text, (suffix === '✨' ? '/skill:charts 生成 ' : '/skill:charts 生成') + suffix);
  assert.equal(applied.text.slice(applied.caret), suffix);
  assert.equal(skillQuery(draft), undefined);
}
assert.equal(skillQuery('用这份数据，$图表').text, '图表');
assert.equal(skillQuery('（$中文.Test）', '（$中'.length).token, '$中文.Test');
assert.equal(skillQuery('搜 $Résumé').text, 'Résumé');
assert.equal(skillQuery('搜 $C++').text, 'C++');
assert.equal(skillQuery('搜 $C#').text, 'C#');
assert.equal(skillQuery('搜 $Excel/XLSX').text, 'Excel/XLSX');
assert.equal(skillQuery('💰 $2,500'), undefined);
const selected = skillDraft(mid, 'modern-web-guidance', query);
assert.equal(selected.text, '/skill:modern-web-guidance 帮我 改进这个网页');
assert.equal(selected.text.slice(selected.caret), '改进这个网页');
assert.equal(skillDraft('$modern', 'modern-web-guidance', skillQuery('$modern')).text, '/skill:modern-web-guidance ');
const replace = '/skill:widget 原有内容 $随手 保留后文';
assert.equal(skillDraft(replace, 'custom-notes', skillQuery(replace, replace.indexOf(' 保留后文'))).text,
  '/skill:custom-notes 原有内容 保留后文');
assert.equal(skillDraft('/skill:widget 原有内容', 'modern-web-guidance').text, '/skill:modern-web-guidance 原有内容');
const fragments = skillFragments('Roadmap [DRAFT] v1.0 · 方案', '[draft] . 方案', true);
assert.equal(fragments.map(part => part.text).join(''), 'Roadmap [DRAFT] v1.0 · 方案');
assert.deepEqual(plain(fragments.filter(part => part.hit).map(part => part.text)), ['[DRAFT]', '.', '方案']);
const snippet = skillFragments('很长的介绍'.repeat(8) + '🌱123456789Weekly', 'weekly', false);
assert.equal(snippet.map(part => part.text).join(''), '…🌱123456789Weekly');
assert.equal(skillFragments('A      B', '', false)[0].text, 'A B');
const manual = parseSkill('---\nname: custom-notes\ndescription: 自定义随手记\ndisable-model-invocation: true\n---\nCustom instructions.');
settings.skills.push(manual);
assert.equal(matchingSkills(settings.skills, '随手').length, 1);
assert.equal(matchingSkills(settings.skills, 'MODERN WEB GUIDANCE')[0].name, 'modern-web-guidance');
manual.enabled = false; assert.equal(matchingSkills(settings.skills, '随手').length, 0);
assert.equal(matchingSkills(settings.skills, 'nothing-matches').length, 0);
const exact = { ...manual, name: 'report', enabled: true };
const prefix = { ...manual, name: 'report-brief', enabled: true };
const described = { ...manual, description: 'Generate a weekly report', enabled: true };
assert.deepEqual(plain(matchingSkills([described, prefix, exact], 'REPORT').map(s => s.name)),
  ['report', 'report-brief', manual.name]);
assert.equal(matchingSkills([manual], 'notes 随手记', true)[0], manual);
assert.equal(matchingSkills([manual], 'notes 随手记').length, 0);
manual.enabled = true;
console.log('PASS cursor-aware $ queries, currency boundaries, Chinese/name/description search, enabled/manual-only Skills and command replacement preserve surrounding text');

const emitted = path.resolve(root, '../../../build/default/cache/default/default@CompileArkTS/esmodule/debug/entry/src/main/ets/views/ChatPanel.ts');
assert.ok(fs.statSync(emitted).mtimeMs >= fs.statSync(root + '/views/ChatPanel.ets').mtimeMs, 'Rebuild ChatPanel');
const tree = ts.createSourceFile(emitted, fs.readFileSync(emitted, 'utf8'), ts.ScriptTarget.Latest, true);
const component = tree.statements.find(node => ts.isClassDeclaration(node) && node.name.text === 'ChatPanel');
const method = name => component.members.find(node => node.name?.getText(tree) === name).getText(tree);
const viewTree = ts.createSourceFile('ChatViewModel.ts', fs.readFileSync(root + '/viewmodel/ChatViewModel.ets', 'utf8'), ts.ScriptTarget.Latest, true);
const viewModel = viewTree.statements.find(node => ts.isClassDeclaration(node) && node.name.text === 'ChatViewModel');
const use = viewModel.members.find(node => node.name?.getText(viewTree) === 'useSkill').getText(viewTree);
const frames = [], focus = [], caret = [], nodes = [], suggestions = []; let active;
const scope = { exports: {}, MAX_INPUT_TEXT: load(root + '/model/PendingInput').MAX_INPUT_TEXT, skillQuery, skillDraft, matchingSkills, skillDisplayName, builtinSkillInfo, t: value => value,
  skillDescription, skillArtwork: skill => skill.name, skillIcon() {}, makeBuilderParameterProxy, ViewPU: { create() {} },
  skillResultText(props) { suggestions.push(props); },
  ScrollAlign: { AUTO: 'auto' }, HoverEffect: {}, FontWeight: {}, ButtonType: {}, TransitionEffect: {},
  KeyType: { Down: 1 }, KeyCode: { KEYCODE_DPAD_UP: 10, KEYCODE_DPAD_DOWN: 11, KEYCODE_ESCAPE: 12 },
  gradientColor: () => 'tint',
  FrameCallback: class {}, HorizontalAlign: {}, TextOverflow: {}, BarState: {}, Radius: {}, Font: {}, Color: { Transparent: 'transparent' } };
// ListItem registers its deferred child builder again while materializing that same row.
const rendered = new Set();
scope.ViewStackProcessor = { StartGetAccessRecordingFor() {}, StopGetAccessRecording() {} };
scope.ListItem = { create(build) {
  if (rendered.has(build)) return;
  rendered.add(build); build(nodes.length, true);
}, pop() {} };
for (const kind of ['Column', 'Row', 'Text', 'SymbolGlyph', 'List', 'Stack', 'Button', 'If', 'ForEach', '__Common__']) scope[kind] = new Proxy({}, {
  get: (_, name) => value => { if (['id', 'onClick'].includes(name)) active[name] = value; }
});
const rows = tree.statements.find(node => ts.isFunctionDeclaration(node) && node.name.text === 'suggestionRows');
const helper = tree.statements.find(node => ts.isClassDeclaration(node) && node.name.text === 'ChatLayoutFrame');
vm.runInNewContext(compile(`${rows.getText(tree)}; ${helper.getText(tree)}; class Model { ${use} } exports.Model = Model;
class Panel { ${['speechActive','currentSkillQuery','skillSuggested','skillMatches','selectSkill','focusDraftRequested','queueComposerFocus',
  'composerActionCurrent','skillSuggestions','suggestionHeader','closeSuggestions','completionKey','completionCount'].map(method).join('\n')} } exports.Panel = Panel;`), scope);
const app = new scope.exports.Model(); let mutable = true;
Object.assign(app, { extensions: settings, active: { id: 'chat', archived: false }, draft: '$modern', busy: false, saveError: '',
  requireSession: () => ({ canMutate: mutable }), setDraft(text) { this.draft = text; }, send() { throw Error('Picker must not send'); } });
const panel = new scope.exports.Panel();
Object.assign(panel, { app, thread: { id: 'chat', archived: false }, appearance: {}, voiceMode: false, speech: { phase: 'idle' },
  composerSelectionStart: -1, composerSelectionEnd: -1, keyboardFocusRequest: 0, speechEnabled: true, foreground: true,
  composerController: { caretPosition: value => caret.push(value) },
  getUIContext: () => ({ postFrameCallback: frame => frames.push(frame), getFocusController: () => ({ requestFocus: id => focus.push(id) }) }),
  observeComponentCreation2(callback) { active = {}; nodes.push(active); callback(nodes.length, true); },
  ifElseBranchUpdateFunction(_branch, build) { build(); }, forEachUpdateFunction(_id, items, build) { items.forEach(build); } });
assert.equal(panel.skillSuggested(), true);
for (const field of ['busy', 'saveError']) {
  app[field] = field === 'busy' ? true : 'disk full'; assert.equal(panel.skillSuggested(), false); app[field] = field === 'busy' ? false : '';
}
panel.thread.archived = true; assert.equal(panel.skillSuggested(), false); panel.thread.archived = false;
panel.voiceMode = true; assert.equal(panel.skillSuggested(), false); panel.voiceMode = false;
panel.speech.phase = 'listening'; assert.equal(panel.skillSuggested(), false); panel.speech.phase = 'idle';
panel.composerSelectionStart = 0; panel.composerSelectionEnd = 2; assert.equal(panel.skillSuggested(), false);
panel.composerSelectionStart = -1; panel.composerSelectionEnd = -1;
let skillLookups = 0;
const lookup = panel.skillMatches.bind(panel);
panel.skillMatches = () => { skillLookups++; return lookup(); };
panel.skillSuggestions();
assert.equal(skillLookups, 1, 'The picker computes one list per render, including the empty state');
assert.ok(suggestions.some(props => props.title && props.compact && props.query === 'modern'));
assert.ok(suggestions.some(props => !props.title && props.compact && props.query === 'modern'));
const close = nodes.find(node => node.id === 'close-suggestions');
assert.ok(close?.onClick);
close.onClick();
assert.equal(app.draft, '$modern'); assert.equal(panel.completionDismissed, '$modern');
panel.commandSearch = true; panel.completionDismissed = '';
const scroll = [];
panel.skillScroller = { scrollToIndex: (...values) => scroll.push(values) };
app.draft = '$';
const last = panel.skillMatches().length - 1;
assert.ok(last > 0);
assert.equal(panel.completionKey({ type: 1, keyCode: 10 }), true);
assert.equal(panel.completionKey({ type: 1, keyCode: 11 }), true);
assert.deepEqual(scroll, [[last, false, 'auto'], [0, false, 'auto']]);
close.onClick(); assert.equal(app.draft, '');
app.draft = 'hello @京都'; close.onClick();
assert.equal(app.draft, 'hello @京都'); assert.equal(panel.completionDismissed, app.draft);
app.draft = '$notasinglematch';
assert.equal(panel.completionKey({ type: 1, keyCode: 12 }), true);
assert.equal(panel.completionDismissed, app.draft);
panel.commandSearch = false; panel.completionDismissed = ''; app.draft = '$modern';
console.log('PASS suggestion dismissal preserves typed drafts, Escape handles no matches and arrows scroll on wrap');
const row = nodes.find(node => node.id === 'mention-skill-modern-web-guidance'); assert.ok(row?.onClick);
mutable = false; row.onClick(); assert.equal(app.draft, '$modern'); assert.equal(frames.length, 0); mutable = true;
row.onClick(); assert.equal(app.draft, '/skill:modern-web-guidance '); assert.equal(focus.length, 0);
frames.shift().onIdle(); assert.deepEqual(focus, ['composer']); assert.equal(caret[0], app.draft.length);
assert.equal(panel.skillSuggested(), false);
app.draft = '$'; panel.composerSelectionStart = -1; panel.composerSelectionEnd = -1; panel.selectSkill('widget');
panel.thread.id = 'different-chat'; frames.shift().onIdle(); assert.equal(focus.length, 1);
console.log('PASS emitted picker rows use the guarded view model, never send, focus after rendering and suppress stale-thread focus');

let marketQuery;
panel.thread.id = 'chat';
panel.completionDismissed = '';
panel.onSkillMarket = value => { marketQuery = value; };
panel.getUIContext = () => ({ getFocusController: () => ({ clearFocus() {} }) });
app.draft = '整理 $周报助手 保留说明';
panel.composerSelectionStart = panel.composerSelectionEnd = '整理 $周报'.length;
panel.skillSuggestions();
const market = nodes.find(node => node.id === 'open-skill-market');
assert.ok(market?.onClick);
assert.equal(marketQuery, undefined);
market.onClick();
assert.equal(marketQuery.text, '周报');
assert.equal(app.draft, '整理 $周报助手 保留说明');
assert.equal(app.useSkill('widget', marketQuery), true);
assert.equal(app.draft, '/skill:widget 整理 保留说明');
app.draft = '整理 $周报模板 保留说明';
assert.equal(app.useSkill('widget', marketQuery), true);
assert.equal(app.draft, '/skill:widget 整理 $周报模板 保留说明');
app.draft = '整理 $周报助手新版 保留说明';
assert.equal(app.useSkill('widget', marketQuery), true);
assert.equal(app.draft, '/skill:widget 整理 $周报助手新版 保留说明');
const returned = '先看 $随手记，保留这一段。';
app.draft = returned;
const returningQuery = skillQuery(returned, returned.indexOf('，'));
assert.equal(app.useSkill('widget', returningQuery), true);
assert.equal(app.draft, '/skill:widget 先看，保留这一段。');
panel.getUIContext = () => ({ postFrameCallback: frame => frames.push(frame),
  getFocusController: () => ({ requestFocus: id => focus.push(id) }) });
panel.focusDraftRequested();
assert.equal(app.pendingSkillFocus, undefined);
frames.shift().onIdle();
assert.equal(caret.at(-1), app.draft.indexOf('，'));
assert.equal(app.draft.slice(caret.at(-1)), '，保留这一段。');
app.draft = returned;
app.useSkill('widget', returningQuery);
app.draft = '用户已经改过草稿';
panel.focusDraftRequested();
assert.equal(frames.length, 0);
assert.equal(app.pendingSkillFocus, undefined);
const original = 'x'.repeat(scope.MAX_INPUT_TEXT - '/skill:widget '.length + 1);
app.draft = original;
const errors = [];
assert.equal(app.useSkill('widget', undefined, message => errors.push(message)), false);
assert.equal(errors.length, 1);
assert.equal(app.draft, original);
assert.equal(app.pendingSkillFocus, undefined);
app.draft = original.slice(1);
assert.equal(app.useSkill('widget', undefined, message => errors.push(message)), true);
assert.equal(app.draft.length, scope.MAX_INPUT_TEXT);
assert.equal(errors.length, 1);
console.log('PASS the composer accepts an exact fit and reports overflow without changing the previous draft');
console.log('PASS returning from SkillHub positions the caret before punctuation, consumes the request once, and rejects changed text');
console.log('PASS opening SkillHub uses only the typed prefix, replaces a complete matching token, and preserves changed drafts');

// Reuse the emitted attribute callbacks so we also catch stale values behind nested builder arguments.
{
  const attr = {}, updates = [], spans = [];
  const stub = (methods = {}) => new Proxy(methods, { get: (target, key) => target[key] || (() => {}) });
  const host = {
    observeComponentCreation2(render) { updates.push(render); render(1, true); },
    ifElseBranchUpdateFunction(_id, render) { render(); },
    forEachUpdateFunction(_id, items, render) { items.forEach(render); }
  };
  const ui = {
    If: stub(), Column: stub(), ForEach: stub(), TextOverflow: {}, HorizontalAlign: {}, HoverEffect: {},
    FontWeight: {}, Font: {}, Space: {}, skillFragments,
    Text: stub({ fontFamily: value => { attr.font = value; } }),
    Span: stub({ create: value => spans.push(value), textBackgroundStyle: style => { attr.fill = style.color; } }),
    Row: stub({ enabled: value => { attr.enabled = value; }, onClick: cb => { attr.click = cb; } })
  };
  const { skillResultText } = loadBuilders('views/SkillResultText', ui);
  const { skillFileRow } = loadBuilders('views/SkillFiles', {
    ...ui, skillResultText, iconBadge() {}, ...load(root + '/model/SkillHub'), ...load(root + '/model/SkillReading')
  });
  const options = { appearance: { fontFamily: 'old', accentContainer: 1 }, split: true, disabled: true,
    query: 'skill', page: { resource: true, file: { path: 'SKILL.md' } }, onFile: () => assert.fail('stale callback') };
  skillFileRow.call(host, makeBuilderParameterProxy('skillFileRow',
    Object.fromEntries(Object.keys(options).map(key => [key, () => options[key]]))));
  assert.equal(attr.enabled, false);
  assert.equal(spans.join(''), 'SKILL.md');
  assert.equal(attr.fill, 1);
  const select = attr.click;
  options.appearance = { fontFamily: 'new', accentContainer: 2 };
  options.disabled = false;
  options.onFile = page => { attr.selected = page; };
  updates.slice().forEach(render => render(1, false));
  assert.equal(attr.enabled, true);
  assert.equal(attr.font, 'new');
  assert.equal(attr.fill, 2);
  select();
  assert.equal(attr.selected, options.page);
  console.log('PASS nested file rows retain current appearance, search highlights, permissions and action callbacks');
}
