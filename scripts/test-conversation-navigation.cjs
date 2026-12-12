// Run after a Debug build. Exercise the actual search and emitted sheet callbacks.
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm'), assert = require('node:assert/strict');
const { debugArtifact } = require('./debug-artifact.cjs');
const ts = require(path.join(process.env.DEVECO_STUDIO_HOME || path.join(process.env.ProgramFiles, 'Huawei/DevEco Studio'),
  'sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'));
const compilerOptions = { target: ts.ScriptTarget.ES2021, module: ts.ModuleKind.CommonJS };
const logic = {};
vm.runInNewContext(ts.transpileModule(fs.readFileSync('entry/src/main/ets/model/ConversationNavigation.ets', 'utf8'),
  { compilerOptions }).outputText, { exports: logic, require: () => ({ t: s => s }) });
const { conversationEntries, markMatches, memorySources, memoryEntries, conversationExcerpt } = logic;
const records = [
  { id: 's', role: 'system', content: 'not public' },
  { id: 'q', role: 'user', content: 'Chapter [C++]', skillPrompt: 'not public' },
  { id: 'a', role: 'assistant', content: '## Title\n**Chapter**\nChapter', steps: [
    { reasoning: 'not public', content: 'not public' }, { steering: { text: '补充一下摘要' } }] },
  { id: 'f', role: 'user', content: '', references: [{ title: 'Trip', content: 'not public' }], attachments: [{ name: 'Train.csv' }] },
  { id: 'd', role: 'assistant', content: 'İ ' + '🥝'.repeat(55) + ' Maple ' + '🥝'.repeat(120) }
];
const ids = query => Array.from(conversationEntries(records, query), row => row.id);
assert.deepEqual(ids('   '), ['q', 'f']);
assert.deepEqual(ids('  CHapTer  '), ['q', 'a'], 'One result per message');
assert.deepEqual(ids('[C++]'), ['q']);
assert.deepEqual(ids('.*'), []);
assert.deepEqual(ids('not public'), []);
assert.deepEqual(ids('train.CSV'), ['f']);
assert.deepEqual(ids('trip'), ['f']);
assert.deepEqual(ids('附件'), []);
assert.deepEqual(ids('摘要'), ['a']);
assert.equal(conversationEntries(records, '摘要')[0].question, true);
const kiwi = conversationEntries(records, 'maple')[0];
assert.equal(kiwi.match, 'Maple');
assert.equal(kiwi.turn, 2);
assert.ok(kiwi.before.startsWith('…') && kiwi.after.endsWith('…'));
assert.ok((kiwi.before + kiwi.after).isWellFormed());
assert.ok(!conversationEntries(records, 'chapter')[1].before.includes('#'));
console.log('PASS literal multilingual search, attachment-only turns, snippets and private content boundaries');

const link = { kind: 'link', text: '🍵红茶', url: 'https://example.org' };
const spans = [link, { kind: 'bold', text: '拿铁 & 红茶拿铁', url: '' }];
assert.equal(markMatches(spans, ''), spans);
assert.equal(markMatches(spans, '无'), spans);
const found = markMatches(spans, '红茶拿铁');
assert.equal(found.filter(item => item.marked).map(item => item.text).join(''), '红茶拿铁红茶拿铁');
assert.equal(found.map(item => item.text).join(''), '🍵红茶拿铁 & 红茶拿铁');
assert.equal(found[1].url, link.url);
assert.equal(found[2].kind, 'bold');
const many = markMatches([{ ...link, text: 'aa'.repeat(2000) }], 'a');
assert.ok(many.length <= 161);
assert.equal(many.map(item => item.text).join(''), 'aa'.repeat(2000));
console.log('PASS bounded span highlighting preserves links, styles and copy text across token boundaries');

const saved = [
  { id: 'one', sourceMessageId: 'a', updatedAt: 8, content: 'Prefer a short overview' },
  { id: 'two', sourceMessageId: 'a', updatedAt: 7, content: 'Write in C++' },
  { id: 'user', sourceMessageId: 'q', updatedAt: 9, content: 'My [C++] examples' },
  { id: 'hidden', sourceMessageId: 's', updatedAt: 10, content: 'Hidden' },
  { id: 'old', sourceMessageId: 'alt', updatedAt: 10, content: 'Inactive' }
];
const longNote = { id: 'long', content: '🌸'.repeat(230) + ' [C++] 🇨🇳' + '🎨'.repeat(106) };
const match = logic.memoryExcerpt(longNote, ' [c++] ');
assert.equal(match.match, '[C++]');
assert.ok((match.before + match.after).isWellFormed() && match.before.startsWith('…') && match.after.endsWith('…'));
assert.equal(logic.memoryExcerpt(longNote, '.*'), undefined);
assert.equal(logic.memoryExcerpt(longNote, '  '), undefined);
const sources = memorySources(records, saved);
assert.deepEqual(Array.from(sources, item => [item.id, item.memory.id, item.question, item.turn]),
  [['q', 'user', true, 1], ['a', 'two', false, 1], ['a', 'one', false, 1]]);
assert.deepEqual(Array.from(memoryEntries(sources, ' c++ '), item => item.match), ['C++', 'C++']);
assert.deepEqual(Array.from(memoryEntries(sources, '.*')), []);
assert.equal(memoryEntries(sources, 'short')[0].question, false);
assert.equal(conversationExcerpt('## Trip\n\n**Day 1**\n- Lunch'), 'Trip Day 1 Lunch');
assert.equal(conversationExcerpt('a'.repeat(219) + '🥝').length, 219);
console.log('PASS memory search keeps distinct records, visible source turns, literal matches and intact Unicode');

const file = debugArtifact('views/ConversationNavigator');
const tree = ts.createSourceFile(file, fs.readFileSync(file, 'utf8'), ts.ScriptTarget.Latest, true);
function controller(name, keys) {
  const cls = tree.statements.find(item => ts.isClassDeclaration(item) && item.name.text === name);
  const methods = keys.map(key => cls.members.find(item => item.name?.getText(tree) === key).getText(tree));
  const out = {};
  vm.runInNewContext(ts.transpileModule('class Probe {' + methods.join('\n') + '} exports.Probe = Probe;',
    { compilerOptions }).outputText, { exports: out, conversationEntries, memorySources, memoryEntries, PAGE_SIZE: 36, Edge: { Top: 0 } });
  return new out.Probe();
}
(async () => {
  const sheet = controller('ConversationNavigator', ['load', 'filter', 'refreshMemories', 'pick', 'located', 'resetPage', 'aboutToDisappear']);
  const picks = [];
  let closed = 0, finish;
  const app = { active: { id: 'a', records, historySize: 50 },
    loadConversationHistory: () => new Promise(resolve => { finish = resolve; }),
    revealMessage: (id, query, memory = '') => picks.push([id, query, memory]) };
  Object.assign(sheet, { app, owner: 'a', query: '', newestFirst: true, entries: [], saved, scroller: { scrollEdge() {} },
    onClose: () => closed++, onPick: app.revealMessage });
  const initial = sheet.load();
  assert.equal(sheet.loading, true);
  sheet.filter('chapter'); finish(); await initial;
  assert.deepEqual(Array.from(sheet.entries, item => item.id), ['a', 'q']);
  sheet.pick(sheet.entries[0]);
  assert.deepEqual(picks.pop(), ['a', 'chapter', '']);
  sheet.showMemories = true;
  sheet.filter('overview');
  assert.equal(sheet.entries.length, 1);
  sheet.pick(sheet.entries[0]);
  assert.deepEqual(picks.pop(), ['a', 'overview', 'one'], 'Memory results keep a separate query from source text');
  Object.assign(app, { searchMessageId: 'a', searchMemoryId: 'two' });
  sheet.filter('');
  assert.deepEqual(Array.from(sheet.entries.filter(item => sheet.located(item)), item => item.memory.id), ['two']);
  sheet.pick(sheet.entries.find(item => item.memory.id === 'two'));
  assert.deepEqual(picks.pop(), ['a', '', 'two'], 'Selecting the older note preserves its identity');
  sheet.filter('overview');
  sheet.saved = [];
  sheet.refreshMemories();
  assert.equal(sheet.showMemories, false);
  assert.equal(sheet.entries.length, 0);
  sheet.filter('chapter');
  const switched = sheet.load();
  app.active.id = 'b'; finish(); await switched;
  assert.equal(closed, 1);
  sheet.pick(sheet.entries[0]); assert.equal(picks.length, 0);
  app.active.id = 'a';
  app.loadConversationHistory = async () => { throw new Error('read failed'); };
  await sheet.load();
  assert.equal(sheet.error, 'read failed');
  assert.equal(sheet.loading, false);
  app.active.historySize = undefined;
  sheet.query = '';
  await sheet.load();
  assert.equal(sheet.error, '');
  assert.deepEqual(Array.from(sheet.entries, item => item.id), ['f', 'q']);
  sheet.aboutToDisappear(); sheet.pick(sheet.entries[0]); assert.equal(picks.length, 0);
  console.log('PASS deferred history uses the current query, reports errors, retries, and rejects stale selections');
  const bar = controller('MessageLocationBar', ['refresh', 'move']);
  Object.assign(bar, { app, owner: 'a', query: 'chapter', messageId: 'a', memoryTargets: new Map() });
  bar.refresh(); bar.move(1); assert.deepEqual(picks.pop(), ['q', 'chapter', '']);
  bar.messageId = 'q'; bar.move(-1); assert.deepEqual(picks.pop(), ['a', 'chapter', '']);
  Object.assign(bar, { query: '', byMemory: true, saved });
  bar.refresh(); assert.deepEqual(Array.from(bar.matches), ['q', 'a']);
  bar.move(1); assert.deepEqual(picks.pop(), ['a', '', 'one']);
  bar.query = 'C++'; bar.refresh(); bar.move(-1); assert.deepEqual(picks.pop(), ['a', 'C++', 'two']);
  bar.saved = saved.filter(item => item.id !== 'two');
  bar.refresh(); assert.deepEqual(Array.from(bar.matches), ['q']);
  bar.byMemory = false;
  bar.query = ''; bar.refresh(); bar.move(1); assert.deepEqual(picks.pop(), ['f', '', '']);
  assert.equal(bar.memoryTargets.size, 0);
  app.active.records = records.slice(0, 3);
  bar.move(1); assert.equal(picks.length, 0, 'Ignore a removed alternative');
  app.active.id = 'other'; bar.move(1); assert.equal(picks.length, 0);
  console.log('PASS outline and result arrows cycle only through valid destinations in the current thread');
})().catch(error => { console.error(error); process.exitCode = 1; });
