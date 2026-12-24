const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm'), assert = require('node:assert/strict');
const root = path.resolve(__dirname, '..');
const { ts, compileModule, compileScript } = require('./arkts-test.cjs');
function load(file) {
  const exports = {};
  vm.runInNewContext(compileModule(fs.readFileSync(path.join(root, 'entry/src/main/ets', file + '.ets'), 'utf8'), { decorators: true }), { exports, Observed: value => value, require: id => load(path.posix.normalize(path.posix.join(path.posix.dirname(file), id))) });
  return exports;
}
(async () => {
const flush = async () => { await Promise.resolve(); };
const { isMermaidBlock, MarkdownDocument, markdownBlocks, sameMarkdownBlock } = load('model/Markdown');
const { MarkdownChunkModel, MARKDOWN_CHUNK_BLOCKS, fitTableColumns } = load('viewmodel/MarkdownChunkModel');
const { highlightCode } = load('model/CodeHighlight');
const plain = value => JSON.parse(JSON.stringify(value));
// Compare against the existing full parser at every possible arrival boundary.
const documents = [
  '# 标题\r\n\r\n普通 **粗体** 和 `代码`🙂\n\n> 引用\n> 后续\n\n- [x] 完成\n  2. 嵌套\n---\n',
  '前文\n\n| Name | Value |\n| :--- | ---: |\n| A | 中文🙂 |\n\n尾部',
  '开头\n```ts\nconst x = 1;\n// 注释\n```\n尾部\n~~~py\nprint("你好")\n~~~',
  '前文\n```mermaid\nflowchart LR\n  A --> B\n```\n后文',
  'A|B\n---|---\nx|y\n\n>quote\n\ntext\n\n',
  'A|B\n:---|---\nx|y\n',
  'A|B\r\n---|---\r\nx|y\r\ntext|now a row\r\n \n\nend',
  '|table|\n---\nabc|final\n~~~ts\nprint(1)\n~~~no\n~~~~\nnext',
  '~~~js\r\nx\r\n~~~ extra\n~~~\nA|B\n---\nx|y\n\n|two|\n---\n|tail|',
  '前文\n\n![架构图](https://example.com/a.png)\n\n尾部 **粗体**\n'
];
for (const source of documents) {
  for (const chunk of [1, 2, 3, 7, 128]) {
    const document = new MarkdownDocument(); let blocks = [];
    for (let end = 0; end < source.length + chunk; end += chunk) {
      const text = source.slice(0, end), update = document.update(text);
      blocks.splice(update.start, blocks.length - update.start, ...update.blocks);
      assert.deepEqual(plain(blocks), plain(markdownBlocks(text)), `chunk ${chunk}, prefix ${end}: ${text}`);
    }
    for (const text of [source, source.slice(0, 6), '', 'replacement\n\n**new**', source]) {
      const update = document.update(text); blocks.splice(update.start, blocks.length - update.start, ...update.blocks);
      assert.deepEqual(plain(blocks), plain(markdownBlocks(text)), 'replacement/truncation/replay');
    }
  }
}

// Old arrays can belong to a cached reply or a queued ArkUI refresh.
const tableDoc = new MarkdownDocument();
let tableText = '| A | B |\n| --- | --- |\n| one | 1 |\n';
const tableStart = tableDoc.update(tableText).blocks[0];
const original = plain(tableStart);
let latest = tableStart;
for (let i = 2; i <= 1000; i++) {
  tableText += '| row ' + i + ' | ' + i + ' |\n';
  const update = tableDoc.update(tableText);
  assert.equal(update.start, 0);
  latest = update.blocks[0];
  assert.equal(latest.rows[1], tableStart.rows[1], 'a completed row should never be parsed twice');
}
assert.deepEqual(plain(tableStart), original);
assert.deepEqual(plain(latest), plain(markdownBlocks(tableText)[0]));
tableDoc.retainComplete([latest]);
const frozen = new MarkdownDocument().update(tableText, true).blocks[0];
const more = tableDoc.update(tableText + '| new | 1001 |').blocks[0];
assert.equal(more.rows[999], frozen.rows[999]);
assert.equal(frozen.rows.length, 1001);
assert.deepEqual(plain(tableDoc.update(tableText.replace('one', 'other')).blocks), plain(markdownBlocks(tableText.replace('one', 'other'))));

// Use actual row identities from the streaming parser. Counting cell reads guards
// the incremental width calculation without a wall-clock threshold.
let measured = 0;
const wideLine = new Proxy(['一'.repeat(16), 'value'], {
  get(target, key) { if (key === '0') measured++; return Reflect.get(target, key); }
});
const grid = (rows) => ({ kind: 'table', rows, level: 0, text: '' });
const header = ['a', 'b'];
const tableModel = new MarkdownChunkModel([grid([header, wideLine, ['last', 'long'.repeat(10)]])]);
assert.deepEqual(Array.from(tableModel.columnWidths(0)), [220, 220]);
const nextRows = [header, wideLine, ['last', 'short']];
tableModel.update([grid(nextRows)]);
assert.deepEqual(Array.from(tableModel.columnWidths(0)), [220, 88]);
tableModel.update([grid([...nextRows, ['new', 'tail']])]);
assert.deepEqual(Array.from(tableModel.columnWidths(0)), [220, 88]);
assert.equal(measured, 1, 'a stable row is measured only once');
tableModel.update([grid([['new', 'header'], ['small', 'cells']])]);
assert.deepEqual(Array.from(tableModel.columnWidths(0)), [88, 88]);
assert.equal(sameMarkdownBlock(grid(nextRows), grid([header, wideLine, ['last', 'other']])), false);
assert.equal(sameMarkdownBlock(grid(nextRows), grid([header, wideLine, ['last', 'short']])), true);
assert.equal(sameMarkdownBlock(grid(nextRows), grid([['a', 'b'], ['x', 'y'], ['last', 'short']])), false);
const longReply = Array.from({ length: 92 }, (_, i) => `### Section ${i}\n\n${documents[i % documents.length]}`).join('\n\n');
const streamingDocument = new MarkdownDocument();
const savedBlocks = streamingDocument.update(longReply).blocks;
assert.equal(new MarkdownDocument().update(longReply, true).cached, undefined, 'A partial stream does not populate the cache');
streamingDocument.retainComplete(savedBlocks);
const reopenedDocument = new MarkdownDocument();
const reopened = reopenedDocument.update(longReply, true);
assert.equal(reopened.cached, true);
assert.equal(reopened.blocks[0], savedBlocks[0]);
assert.deepEqual(plain(reopened.blocks), plain(markdownBlocks(longReply)));
const edited = longReply + '\n\n**More detail**';
const edit = reopenedDocument.update(edited);
assert.deepEqual(plain(reopened.blocks.slice(0, edit.start).concat(edit.blocks)), plain(markdownBlocks(edited)),
  'A cached document can resume incremental parsing without modifying the cached blocks');
for (let i = 0; i < 90; i++) {
  const reply = `Revision ${i}\n\n` + longReply;
  const document = new MarkdownDocument();
  document.retainComplete(document.update(reply).blocks);
}
assert.equal(new MarkdownDocument().update(longReply, true).cached, undefined, 'Old completed replies are evicted');
assert.equal(new MarkdownDocument().update('Revision 89\n\n' + longReply, true).cached, true);

// Actual emitted ArkUI methods: exercise cache lifetime, clipped highlighting,
// streaming completion, code expansion, offscreen clocks and disposal.
function methods(file, name, names) {
  const source = path.join(root, 'entry/src/main/ets/views', file + '.ets');
  const emitted = path.join(root, 'entry/build/default/cache/default/default@CompileArkTS/esmodule/debug/entry/src/main/ets/views', file + '.ts');
  assert.ok(fs.statSync(emitted).mtimeMs >= fs.statSync(source).mtimeMs, 'Build before renderer tests');
  const tree = ts.createSourceFile(emitted, fs.readFileSync(emitted, 'utf8'), ts.ScriptTarget.Latest, true);
  const cls = tree.statements.find(n => ts.isClassDeclaration(n) && n.name.text === file);
  const members = cls.members.filter(n => names.includes(n.name?.getText(tree))).map(n => n.getText(tree));
  const constructor = cls.members.find(ts.isConstructorDeclaration);
  for (const statement of constructor.body.statements) {
    if (!ts.isExpressionStatement(statement) || !ts.isBinaryExpression(statement.expression)) continue;
    const assignment = statement.expression, name = assignment.left.getText(tree).replace(/^this\./, '');
    if (names.includes(name)) members.push(name + ' = ' + assignment.right.getText(tree) + ';');
  }
  return `class ${name} { ${members.join('\n')} } exports.${name} = ${name};`;
}
const { StreamInk, liveInline } = load('viewmodel/StreamInk');
const { markdownSpans, markdownSpanKey } = load('model/Markdown');
const linkSpan = { kind: 'link', text: 'here', url: 'https://example.com/a' };
const spanKey = markdownSpanKey(linkSpan, 0);
assert.equal(spanKey, markdownSpanKey({ ...linkSpan }, 0));
assert.notEqual(spanKey, markdownSpanKey(linkSpan, 1));
for (const change of [{ text: 'next' }, { kind: 'bold' }, { url: 'https://example.com/b' }, { marked: true }]) {
  assert.notEqual(spanKey, markdownSpanKey({ ...linkSpan, ...change }, 0));
}
assert.notEqual(spanKey, markdownSpanKey({ ...linkSpan, url: linkSpan.url + 'h', text: 'ere' }, 0));
console.log('PASS stable span keys separate duplicates, stream edits, search hits and link targets');
for (const [partial, shown, kind] of [
  ['**16:', '16:', 'bold'], ['**16:20*', '16:20', 'bold'], ['**16:20**', '16:20', 'bold'],
  ['__旅行_', '旅行', 'bold'], ['~~待定', '待定', 'strike'], ['`print()', 'print()', 'code'],
  ['**已读** 和 **新增', '已读 和 新增', 'bold']
]) {
  const spans = markdownSpans(liveInline(partial));
  assert.equal(spans.at(-1).kind, kind);
  assert.equal(spans.map(part => part.text).join(''), shown);
}
for (const plain of ['**已读**正文', '**已读** **完成**', 'x ** 2', 'x__name', '普通文本', '\\**转义', '`a ** b`', '上句**未完成\n下一行']) {
  assert.equal(liveInline(plain), plain, 'Leave completed tokens and ambiguous syntax alone');
}
const ink = new StreamInk();
let text = '京都';
let now = 100;
for (const suffix of ['的', '午后', ' **很美**', '，', '试试', '🍵', '咖啡', 'e', '\u0301', ' ', '👩', '\u200D', '💻', ' 写', '给你', ' ' + '长'.repeat(256)]) {
  const next = text + suffix;
  assert.equal(ink.append(markdownBlocks(text), markdownBlocks(next), now += 15), true);
  const input = markdownSpans(next);
  const copy = JSON.stringify(input);
  const parts = ink.spans('0', next, input);
  assert.equal(JSON.stringify(input), copy, 'Cached spans are immutable');
  assert.equal(parts.map(p => p.text).join(''), input.map(p => p.text).join(''));
  assert.ok(parts.filter(p => p.arrived).length <= 4, 'Unbounded stream still has a bounded edge');
  let length = 0;
  const boundaries = new Set([...new Intl.Segmenter().segment(input.map(p => p.text).join(''))].map(p => p.index));
  for (const part of parts) {
    assert.ok(boundaries.has(length), 'No split inside composite emoji or combining text');
    length += part.text.length;
    if (part.arrived) assert.equal(part.kind, 'text');
  }
  assert.equal(ink.spans('0:1:2', next, input), input);
  text = next;
}
assert.equal(ink.live(now + StreamInk.duration), false);
assert.equal(ink.append(markdownBlocks(text), markdownBlocks('replacement'), now), false);
assert.equal(ink.append(markdownBlocks('plain'), markdownBlocks('plain'), now), false);
assert.equal(ink.append(markdownBlocks('x'), markdownBlocks('x\n\n```ts\nlet x'), now), false);
assert.equal(StreamInk.opacity(0, 0), 1);
assert.ok(StreamInk.opacity(0, 0.35) > StreamInk.opacity(0, 1));
assert.equal(StreamInk.opacity(StreamInk.duration, 1), 1);
for (let time = 0; time < StreamInk.duration; ++time) {
  assert.ok(StreamInk.opacity(time, 1) >= 0.45 && StreamInk.opacity(time + 1, 1) >= StreamInk.opacity(time, 1));
}
console.log('PASS live ink preserves the exact Markdown text, graphemes, styling, block identity and bounded work');
let parseCalls = 0, highlightChars = 0, timers = new Map(), nextTimer = 0;
const sandbox = { StreamInk, liveInline, gradientColor: (_color, alpha) => alpha, Diagnostics: load('model/Diagnostics').Diagnostics, exports: {}, MarkdownDocument, MarkdownChunkModel, MARKDOWN_CHUNK_BLOCKS,
  MarkdownReleaseFrame: class { constructor(action) { this.onIdle = action; } },
  isMermaidBlock, sameMarkdownBlock, fitTableColumns, ...load('model/ConversationNavigation'),
  markdownSpans: text => { parseCalls++; return load('model/Markdown').markdownSpans(text); },
  highlightCode: (text, language) => { highlightChars += text.length; return highlightCode(text, language); },
  codeTokenColor: kind => kind,
  NBSP: '\u00a0', CODE_PREVIEW_LINES: 18,
  setTimeout: fn => { const id = ++nextTimer; timers.set(id, fn); return id; }, clearTimeout: id => timers.delete(id) };
const areaCallbacks = [], visibilityCallbacks = [], placeholderHeights = [];
const noop = new Proxy({}, { get: () => () => {} });
const column = new Proxy({}, { get: (_target, key) => key === 'onAreaChange' ? fn => areaCallbacks.push(fn) : key === 'onVisibleAreaChange' ? (_thresholds, fn) => visibilityCallbacks.push(fn) : () => {} });
const blank = new Proxy({}, { get: (_target, key) => key === 'height' ? height => placeholderHeights.push(height) : () => {} });
const images = [];
const imageNode = new Proxy({}, { get: (_target, key) => (...args) => {
  if (key === 'create') { images.push({ src: args[0], height: 0 }); }
  if (key === 'height' && images.length) { images[images.length - 1].height = args[0]; }
  return imageNode;
} });
Object.assign(sandbox, { Text: noop, ForEach: noop, Column: column, Blank: blank, HorizontalAlign: {}, Row: noop, SymbolGlyph: noop, Divider: noop, Scroll: noop, If: noop, Span: noop,
  Image: imageNode, ImageViewer: noop, ModalTransition: { ALPHA: 0 }, IMAGE_HEIGHT: 220, t: text => text, TextOverflow: {}, ImageFit: {}, FlexAlign: {},
  CopyOptions: { LocalDevice: 1, None: 0 }, Space: {}, Radius: {}, Alignment: {}, BarState: {}, ScrollDirection: {}, Color: {}, FontWeight: {}, FontStyle: {}, TextDecorationType: {} });
const source = methods('MarkdownView', 'DocumentView', ['refresh', 'syncChunks', 'aboutToAppear', 'aboutToDisappear']) + '\n' +
  methods('MarkdownChunkView', 'BlockView', ['refresh', 'refreshMatch', 'refreshCode', 'inlineSpans', 'proseHasMath', 'proseText', 'prose', 'parsedSpans', 'proseSpans', 'proseColor', 'advanceInk', 'clearInk',
    'textOptions', 'textLayout', 'initialRender', 'invalidateMeasure', 'codeBlock', 'codeShown', 'codeLines', 'columnWidths', 'afterRender',
    'setVisibility', 'image', 'imageAlt', 'imageUrl', 'imagePreviewBuilder', 'aboutToAppear', 'aboutToDisappear']) + '\n' +
  methods('ChatPanel', 'ChatLayout', ['messageAreaChanged']);
vm.runInNewContext(compileScript(source), sandbox);
const releaseFrames = [];
const makeBlock = block => Object.assign(new sandbox.exports.BlockView(), {
  getUIContext: () => ({ postFrameCallback: frame => releaseFrames.push(frame) }), visibilityRequest: 0,
  model: new MarkdownChunkModel([block]), index: 0, disposed: false, generation: 0, visible: true,
  inlineCache: new Map(), highlighted: new Map(), tableWidths: [], expanded: [], codeTokens: [], imageFailed: [],
  previewing: false, previewSource: '', copyTimer: -1, inkTime: 0, inkTimer: -1, hitBlock: -1, findText: ''
});
const live = Object.assign(makeBlock(markdownBlocks('在京都')[0]), { streaming: true, appearance: { effectStrength: 1 } });
live.aboutToAppear();
assert.equal(timers.size, 0, 'An existing answer never replays on mount');
live.model.update(markdownBlocks('在京都旅行')); live.refresh();
const fresh = live.proseSpans('0');
assert.deepEqual(Array.from(fresh, part => part.text), ['在京都', '旅行']);
assert.equal(live.proseColor(fresh[0], 'original'), 'original');
const startAlpha = live.proseColor(fresh[1], 'original');
assert.ok(startAlpha >= 0.45 && startAlpha < 1);
const parsesAtStart = parseCalls;
live.advanceInk(fresh[1].arrived + 64);
assert.ok(live.proseColor(fresh[1], 'original') > startAlpha);
assert.equal(parseCalls, parsesAtStart, 'An animation frame cannot reparse the text');
assert.equal(timers.size, 1);
live.advanceInk(fresh[1].arrived + 300);
assert.equal(live.proseColor(fresh[1], 'original'), 'original');
assert.equal(timers.size, 0, 'A pause finishes the last arrival');
live.appearance.effectStrength = 0;
live.model.update(markdownBlocks('在京都旅行吧')); live.refresh();
assert.equal(timers.size, 0);
live.appearance.effectStrength = 1;
live.model.update(markdownBlocks('在京都旅行吧。')); live.refresh();
assert.equal(timers.size, 1);
live.model.update(markdownBlocks('在京都旅行吧。**傍晚')); live.refresh();
assert.equal(live.proseSpans('0').at(-1).kind, 'bold');
live.streaming = false; live.clearInk();
assert.equal(live.proseSpans('0').map(part => part.text).join(''), '在京都旅行吧。**傍晚',
  'Stopping on a partial marker restores the literal source');
assert.equal(timers.size, 0);
live.streaming = true;
live.model.update(markdownBlocks('在京都旅行吧。**傍晚**明天')); live.refresh();
assert.equal(timers.size, 1);
const late = timers.get(live.inkTimer);
live.aboutToDisappear(); late(); assert.equal(timers.size, 0, 'No late ticks after disposal');
console.log('PASS emitted ink callbacks settle on idle, completion or disposal without re-parsing');
const paragraph = '普通 **粗体** `代码`🙂';
const history = makeBlock(markdownBlocks('内容 $x^2$，接着是正文')[0]);
const compact = [88, 88, 88, 88];
assert.equal(fitTableColumns(compact, 334).reduce((a, b) => a + b, 0), 332);
assert.equal(fitTableColumns(compact, 280), compact, 'Narrow screens keep readable horizontally scrollable columns');
assert.equal(fitTableColumns(compact, 900), compact, 'Do not stretch a small table across a desktop');
assert.deepEqual(compact, [88, 88, 88, 88], 'Rotation must not shrink the source widths');
console.log('PASS table sizing fits compact grids while preserving intrinsic widths at extremes');
const beforeHistory = parseCalls;
history.aboutToAppear();
assert.equal(parseCalls, beforeHistory, 'Prose spans are parsed when the block is rendered');
assert.equal(history.proseHasMath('0'), true);
history.inlineSpans(history.proseText('0'));
assert.equal(parseCalls - beforeHistory, 1, 'formula detection and rendering share the parsed spans');
history.aboutToDisappear();
const row = makeBlock(markdownBlocks(paragraph)[0]); row.aboutToAppear();
const spans = row.inlineSpans(paragraph), calls = parseCalls;
assert.equal(row.inlineSpans(paragraph), spans); assert.equal(parseCalls, calls);
row.model.update(markdownBlocks(paragraph + '新')); row.refresh();
assert.equal(row.inlineSpans(paragraph + '新').map(x => x.text).join(''), '普通 粗体 \u00a0代码\u00a0🙂新');
assert.equal(timers.size, 0, 'Live text requires no animation timers');
const code = Array.from({ length: 2000 }, (_, i) => `const x${i} = ${i};`).join('\n');
const codeRow = makeBlock(markdownBlocks('```ts\n' + code + '\n```')[0]);
const beforeHighlight = highlightChars; codeRow.aboutToAppear();
const preview = code.split('\n').slice(0, 18).join('\n');
assert.equal(codeRow.codeTokens[0].map(x => x.text).join(''), preview);
assert.equal(highlightChars - beforeHighlight, preview.length);
const searchCost = highlightChars;
codeRow.findText = 'X1801 ='; codeRow.hitBlock = 0; codeRow.refreshMatch();
const focused = code.split('\n').slice(1792, 1810).join('\n');
assert.equal(codeRow.previewStart, 1792);
assert.equal(codeRow.codeTokens[0].map(x => x.text).join(''), focused);
assert.equal(highlightChars - searchCost, focused.length, 'A deep match only highlights the visible lines');
assert.equal(codeRow.model.blocks[0].text, code, 'The copy source remains intact');
codeRow.findText = 'x1999'; codeRow.refreshMatch();
assert.equal(codeRow.codeTokens[0].map(x => x.text).join(''), code.split('\n').slice(-18).join('\n'));
codeRow.findText = ''; codeRow.hitBlock = -1; codeRow.refreshMatch();
assert.equal(codeRow.codeTokens[0].map(x => x.text).join(''), preview);
// Simulate ArkUI asking retained table cells for their contents after an append.
{
  const document = new MarkdownDocument();
  const prefix = 'Name|Value\n---|---\n' + Array.from({ length: 100 }, (_, i) =>
    'Row ' + i + '|**value ' + i + '**\n').join('');
  const table = makeBlock(document.update(prefix + 'final|a').blocks[0]);
  table.measuredWidth = 0;
  const render = () => {
    table.refresh();
    return table.model.blocks[0].rows.map((line, i) => {
      const key = '0:' + i + ':1';
      assert.equal(table.proseHasMath(key), false);
      return table.proseSpans(key).map(span => span.text).join('');
    });
  };
  assert.equal(render().at(-1), 'a');
  const before = parseCalls;
  table.model.update(document.update(prefix + 'final|abcdefghijklmnop').blocks);
  const updated = render();
  assert.equal(updated[1], 'value 0');
  assert.equal(updated.at(-1), 'abcdefghijklmnop');
  assert.equal(table.tableWidths[0][1], 150);
  assert.equal(parseCalls - before, 1, 'Only the unfinished cell needs another inline parse');
  table.model.update(document.update(prefix.replace('value 0', 'value X') + 'final|b').blocks);
  const replaced = render();
  assert.equal(replaced[1], 'value X');
  assert.equal(replaced.at(-1), 'b');
  assert.ok(table.tableWidths[0][1] < 150);
  table.findText = 'X';
  assert.ok(table.proseSpans('0:1:1').some(span => span.marked));
  table.findText = '';
  assert.ok(table.proseSpans('0:1:1').every(span => !span.marked));
  console.log('PASS immutable table rows reuse inline parsing, replacement text and search marks follow the live cells');
}
const tableRow = makeBlock(markdownBlocks('| id | item |\n|---|---|\n| 1 | reed |\n| 2 | Moss |\n| 3 | Moss |')[0]);
tableRow.hitBlock = 0; tableRow.findText = 'moss'; tableRow.refresh();
assert.equal(tableRow.hitRow, 2);
assert.equal(tableRow.hitColumn, 1);
tableRow.findText = '1'; tableRow.refreshMatch();
assert.equal(tableRow.hitRow, 1);
assert.equal(tableRow.hitColumn, 0);
tableRow.hitBlock = -1; tableRow.refreshMatch();
assert.equal(tableRow.hitRow, -1);
assert.equal(tableRow.hitColumn, -1);
console.log('PASS deep code hits keep a bounded preview and table hits follow the first matching row');
codeRow.expanded = [0]; codeRow.refreshCode(); assert.equal(codeRow.codeTokens[0].map(x => x.text).join(''), code);
codeRow.expanded = []; codeRow.refreshCode(); assert.equal(codeRow.codeTokens[0].map(x => x.text).join(''), preview);
codeRow.model.update(markdownBlocks('prefix\n\n```ts\n' + code + '\n```')); codeRow.refresh();
assert.ok(codeRow.highlighted.has(1));
codeRow.model.update(markdownBlocks('only plain text')); codeRow.refresh(); assert.equal(codeRow.highlighted.size, 0, 'removed code must release retained highlight cache keys');
const documentView = Object.assign(new sandbox.exports.DocumentView(), { document: new MarkdownDocument(), blocks: [], chunks: [], mounted: false,
  renderTimer: -1, content: 'first\n\nsecond\n\nthird', streaming: true });
documentView.aboutToAppear(); const first = documentView.chunks[0], firstBlock = first.blocks[0];
documentView.content += ' grows\n\nfourth'; documentView.refresh();
assert.equal(documentView.chunks[0], first); assert.equal(first.blocks[0], firstBlock, 'stable prefix must retain its block identity');
assert.equal(documentView.blocks.length, 4);
documentView.content = ''; documentView.refresh(); assert.equal(documentView.chunks.length, 0);
documentView.content = '~~~Mermaid\nflowchart LR\nA --> B\n'; documentView.refresh();
const pendingDiagram = documentView.chunks[0].blocks[0];
assert.equal(isMermaidBlock(pendingDiagram), false);
documentView.content += '~~~'; documentView.refresh();
const closedDiagram = documentView.chunks[0].blocks[0];
assert.equal(isMermaidBlock(closedDiagram), true);
assert.notEqual(closedDiagram, pendingDiagram, 'Closing a fence updates the chunk even when the source does not change');
const completedLiveReply = '# Live reply\n\n' + longReply;
documentView.content = completedLiveReply;
documentView.refresh();
assert.equal(new MarkdownDocument().update(completedLiveReply, true).cached, undefined);
documentView.streaming = false;
documentView.refresh();
assert.equal(new MarkdownDocument().update(completedLiveReply, true).cached, true,
  'The actual renderer caches a live reply as soon as the stream completes');
documentView.streaming = true;
assert.equal(isMermaidBlock(markdownBlocks('```mermaid\nflowchart LR\nA --> B\n```extra')[0]), false);
assert.equal(isMermaidBlock(markdownBlocks('```js\nflowchart LR\nA --> B\n```')[0]), false);
// Stream through several group boundaries using the actual document view.
const longSource = (paragraph + '\n\n').repeat(100);
for (let end = 128; end < longSource.length + 128; end += 128) {
  documentView.content = longSource.slice(0, end); documentView.refresh();
  assert.deepEqual(plain(documentView.blocks), plain(markdownBlocks(documentView.content)));
  assert.ok(documentView.chunks.every(chunk => chunk.blocks.length <= MARKDOWN_CHUNK_BLOCKS));
  assert.deepEqual(plain(documentView.chunks.flatMap(chunk => chunk.blocks)), plain(documentView.blocks));
}
const stableGroup = documentView.chunks[0].blocks;
documentView.content += '\n\nlast'; documentView.refresh();
assert.equal(documentView.chunks[0].blocks, stableGroup, 'stable groups must not notify or invalidate their measured height');
// A one-shot answer mounts in bounded batches. Queued work always reads the
// newest document, stops on disposal, and resumes after reappearance.
const drainDocument = () => { let runs = 0; while (documentView.renderTimer !== -1) {
  assert.ok(runs++ < 100); const id = documentView.renderTimer, fn = timers.get(id); timers.delete(id); fn();
} };
documentView.content = ''; documentView.refresh(); drainDocument();
documentView.content = (paragraph + '\n\n').repeat(200); documentView.refresh();
assert.ok(documentView.chunks.flatMap(chunk => chunk.blocks).length <= 32);
assert.ok(documentView.renderTimer !== -1);
const pending = documentView.chunks.length;
documentView.streaming = false; documentView.refresh(); assert.equal(documentView.chunks.length, pending, 'completion must respect the current mount budget');
documentView.content += 'appended during batched rendering'; documentView.refresh(); drainDocument();
assert.deepEqual(plain(documentView.chunks.flatMap(chunk => chunk.blocks)), plain(markdownBlocks(documentView.content)));
documentView.content = (paragraph + '\n\n').repeat(300); documentView.refresh(); documentView.aboutToDisappear();
assert.equal(documentView.renderTimer, -1); const stopped = documentView.chunks.length;
documentView.aboutToAppear(); drainDocument(); assert.ok(documentView.chunks.length > stopped);
documentView.content = (paragraph + '\n\n').repeat(400); documentView.refresh();
assert.ok(documentView.renderTimer !== -1);
documentView.content = 'replacement while queued'; documentView.refresh(); drainDocument();
assert.equal(documentView.chunks.length, 1); assert.equal(documentView.chunks[0].blocks[0].text, documentView.content);
const layout = Object.assign(new sandbox.exports.ChatLayout(), { thread: { records: [{ id: 'old' }, { id: 'new' }] }, follow: () => follows++ });
let follows = 0;
layout.messageAreaChanged('old', { height: 10 }, { height: 20 });
layout.messageAreaChanged('new', { height: 10 }, { height: 10 });
assert.equal(follows, 0);
layout.messageAreaChanged('new', { height: 10 }, { height: 20 }); assert.equal(follows, 1);
// Re-run retained callbacks, as ArkUI does. Builder arguments from the first
// call stay captured, so callbacks must resolve text from the current model.
const callbacks = [], rendered = [];
Object.assign(row, { appearance: {}, observeComponentCreation2: fn => { callbacks.push(fn); fn(1, true); },
  forEachUpdateFunction: (_id, spans) => rendered.push(spans), ifElseBranchUpdateFunction: (_id, fn) => fn() });
row.prose(16, false, {}, '0');
row.model.update(markdownBlocks('changed **bold** text')); row.refresh();
rendered.length = 0; callbacks.forEach(fn => fn(1, false));
assert.equal(rendered.at(-1).map(x => x.text).join(''), 'changed bold text', 'retained prose callback must display the complete current block');
row.model.update(markdownBlocks('Name|Value\n---|---\nA|initial')); row.refresh();
callbacks.length = 0; row.prose(14, false, {}, '0:1:1');
row.model.update(markdownBlocks('Name|Value\n---|---\nA|completed cell')); row.refresh();
rendered.length = 0; callbacks.forEach(fn => fn(1, false));
assert.equal(rendered.at(-1).map(x => x.text).join(''), 'completed cell');
// Test emitted mount/unmount branches and the exact-height spacer, including
// completion while offscreen and width/theme invalidation.
callbacks.length = 0; areaCallbacks.length = 0; row.visible = true; row.measuredHeight = 0; row.measuredWidth = 0;
const branches = []; row.ifElseBranchUpdateFunction = (id, fn) => { branches.push(id); fn(); };
row.initialRender(); const rootBranch = callbacks[1];
const outerArea = areaCallbacks.find(fn => fn.toString().includes('measuredWidth'));
const innerArea = areaCallbacks.find(fn => !fn.toString().includes('measuredWidth'));
innerArea({}, { width: 400, height: 120 }); outerArea({}, { width: 400, height: 120 }); await flush();
visibilityCallbacks.at(-1)(false); await flush();
assert.equal(row.visible, true, 'Visibility false can arrive during native component teardown');
visibilityCallbacks.at(-1)(true); releaseFrames.shift().onIdle();
assert.equal(row.visible, true, 'Returning onscreen cancels the pending spacer');
const removed = makeBlock(markdownBlocks('remove before next frame')[0]);
removed.aboutToAppear(); removed.setVisibility(false); removed.aboutToDisappear();
releaseFrames.shift().onIdle();
assert.equal(removed.visible, true, 'A deleted chunk cannot mount an offscreen spacer');
visibilityCallbacks.at(-1)(false); await flush(); releaseFrames.shift().onIdle(); rootBranch(1, false);
assert.equal(branches.at(-1), 1); assert.equal(placeholderHeights.at(-1), 120);
assert.equal(row.measuredHeight, 120, 'Offscreen content retains its measured height');
row.invalidateMeasure(); assert.equal(row.measuredHeight, 0); rootBranch(1, false); assert.equal(branches.at(-1), 0);
areaCallbacks.at(-1)({}, { width: 400, height: 130 });
outerArea({}, { width: 500, height: 130 }); await flush(); assert.equal(row.measuredHeight, 0, 'width change must remeasure');
row.measuredHeight = 130; row.model.update(markdownBlocks('new content')); row.refresh(); assert.equal(row.measuredHeight, 0);
visibilityCallbacks.at(-1)(true); row.aboutToDisappear(); codeRow.aboutToDisappear(); assert.equal(timers.size, 0);
// An image block renders the parsed URL at the fixed streaming height; after a load error it
// swaps to the tap-through card, and the failed index is dropped once the block is no longer an image.
const imageBranches = [];
const imageRow = makeBlock(markdownBlocks('![架构图](https://example.com/a.png)')[0]);
Object.assign(imageRow, { appearance: {}, loadRemoteImages: true, observeComponentCreation2: fn => fn(1, true),
  ifElseBranchUpdateFunction: (id, fn) => { imageBranches.push(id); fn(); } });
images.length = 0; imageRow.image(0);
assert.equal(imageBranches.at(-1), 2, 'a loading image uses the image branch');
assert.equal(images.length, 1); assert.equal(images[0].src, 'https://example.com/a.png');
assert.equal(images[0].height, sandbox.IMAGE_HEIGHT, 'images keep the fixed streaming height');
assert.equal(imageRow.imageAlt(0), '架构图'); assert.equal(imageRow.imageUrl(0), 'https://example.com/a.png');
imageRow.loadRemoteImages = false; imageRow.image(0);
assert.equal(imageBranches.at(-1), 0, 'skill previews render the image description');
assert.equal(images.length, 1, 'skill previews must not request remote images');
imageRow.loadRemoteImages = true;
imageRow.imageFailed = [0]; imageRow.image(0);
assert.equal(imageBranches.at(-1), 1, 'a failed image switches to the tap-through card');
assert.equal(images.length, 1, 'the failed branch must not request the image again');
imageRow.model.update(markdownBlocks('普通文字')); imageRow.refresh();
assert.equal(imageRow.imageFailed.length, 0, 'failed state is dropped when the block is no longer an image');
row.aboutToAppear();
sandbox.Diagnostics.start();
const same = { width: 400, height: 120 };
for (let index = 0; index < 1000; index++) { innerArea(same, same); layout.messageAreaChanged('old', same, same); }
await flush();
let diagnostics = sandbox.Diagnostics.snapshot();
assert.equal(diagnostics.metrics.find(m => m.name === 'layout.chunkCallback').count, 1000);
assert.equal(diagnostics.metrics.find(m => m.name === 'layout.messageCallback').count, 1000);
assert.equal(diagnostics.events.filter(e => e.name.startsWith('layout.')).length, 0, 'Unchanged geometry must aggregate instead of flooding the timeline');
innerArea(same, { width: 400, height: 121 }); await flush();
assert.equal(sandbox.Diagnostics.snapshot().events.filter(e => e.name === 'layout.chunk').length, 1);
documentView.content = 'diagnostic **render**'; documentView.refresh();
diagnostics = sandbox.Diagnostics.snapshot();
assert.ok(diagnostics.metrics.some(m => m.name === 'markdown.sourceChars' && m.max === documentView.content.length));
assert.ok(diagnostics.events.some(e => e.name === 'markdown.parse'));
sandbox.Diagnostics.stop();
// ArkUI can deliver retained model, geometry and visibility callbacks while tearing down.
const finalHeight = row.measuredHeight, finalChunks = documentView.chunks.length;
row.aboutToDisappear(); documentView.aboutToDisappear();
row.model.update(markdownBlocks('late model change')); row.refresh(); row.refreshCode(); row.invalidateMeasure();
innerArea({}, { width: 1, height: 999 }); outerArea({}, { width: 1, height: 999 });
visibilityCallbacks.at(-1)(true);
documentView.content = 'late document update'; documentView.refresh(); documentView.syncChunks(0); await flush();
assert.equal(row.measuredHeight, finalHeight);
assert.equal(documentView.chunks.length, finalChunks); assert.equal(timers.size, 0, 'Disposed views cannot start another render cycle');
console.log('PASS disposed Markdown views ignore retained model, visibility and geometry callbacks');
const previewRow = makeBlock(markdownBlocks('![test](https://example.com/a.png)')[0]); let previewBuilds = 0;
previewRow.imagePreview = () => { previewBuilds++; };
previewRow.imagePreviewBuilder(); assert.equal(previewBuilds, 0, 'A hidden cover cannot build a new UI subtree');
previewRow.previewing = true; previewRow.imagePreviewBuilder(); assert.equal(previewBuilds, 1);
previewRow.aboutToDisappear(); previewRow.imagePreviewBuilder(); assert.equal(previewBuilds, 1, 'Native cover callbacks cannot build after disposal');
console.log('PASS actual emitted layout callbacks aggregate unchanged geometry; changed geometry and document size survive in diagnostics');
console.log('PASS Markdown: all stream boundaries, tables/fences/CRLF/Unicode, images, replacement, stable groups, live render callbacks, span cache, code preview/expansion, exact-height offscreen release, remeasure, batched mount/cancel/resume and layout following');

})().catch(error => { console.error(error); process.exitCode = 1; });
