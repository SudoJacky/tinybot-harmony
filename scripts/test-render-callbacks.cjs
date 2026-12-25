// Run after a Debug build. Exercise emitted ArkUI methods at native callback boundaries.
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm'), assert = require('node:assert/strict');
const { debugArtifact } = require('./debug-artifact.cjs');
const { ts, compileModule, compileScript } = require('./arkts-test.cjs');
function methods(relative, names, className = path.basename(relative)) {
  const file = debugArtifact(relative);
  const tree = ts.createSourceFile(file, fs.readFileSync(file, 'utf8'), ts.ScriptTarget.Latest, true);
  const cls = tree.statements.find(n => ts.isClassDeclaration(n) && n.name.text === className);
  return names.map(name => { const method = cls.members.find(n => n.name?.getText(tree) === name); assert.ok(method, name); return method.getText(tree); }).join('\n');
}
function compile(source, globals = {}) {
  const exports = {};
  vm.runInNewContext(compileScript('class Probe {' + source + '} exports.Probe = Probe;'), { exports, ...globals });
  return exports.Probe;
}
const drain = async () => { await Promise.resolve(); await Promise.resolve(); };
(async () => {
  const moved = [], post = [], rowErrors = [];
  let anchorY = 5600;
  const frame = (y, height) => ({ getPositionToWindow: () => ({ y }), getMeasuredSize: () => ({ height: height * 3.5 }) });
  const HitPanel = compile(methods('views/ChatPanel', ['locate', 'alignHit', 'positionHit', 'hitAnchor', 'codeLayoutChanged', 'measuredRow']), {
    ChatLayoutFrame: class { constructor(callback) { this.callback = callback; } }, Space: { md: 12, sm: 8 },
    ScrollAlign: { CENTER: 0, START: 1 }, LengthMetrics: { vp: n => n },
    Diagnostics: { log: (level, module, event, fields) => rowErrors.push([level, module, event, fields.threadId]) }
  });
  const anchors = new Map();
  const hitPanel = Object.assign(new HitPanel(), { pendingHit: 'a', composerMounted: true, topInset: 56,
    getUniqueId: () => 38, messageSource: { indexOf: () => 13 }, hasEarlierMessages: () => false,
    messageSearchRequest: 1, app: { active: { id: 'thread' }, searchMessageId: 'a', searchQuery: 'word' }, thread: { id: 'thread' },
    getUIContext: () => ({ postFrameCallback: f => post.push(f.callback), px2vp: px => px / 3.5,
      getFrameNodeById: id => id === 'message-list' ? frame(100, 600) : anchors.get(id) }),
    scroller: { getItemRect: () => ({ height: 0 }), scrollToIndex() {}, scrollBy: (x, y) => moved.push([x, y]) } });
  anchors.set(hitPanel.hitAnchor(), frame(anchorY, 20));
  hitPanel.alignHit('a'); post.shift()();
  assert.deepEqual(moved, [[0, 5182]], 'Offscreen paragraph is centered in the usable area in vp');
  hitPanel.pendingHit = 'a'; anchorY = 200;
  anchors.set(hitPanel.hitAnchor(), frame(anchorY, 20));
  hitPanel.alignHit('a'); post.shift()();
  assert.equal(moved.length, 1, 'Do not move a visible paragraph');
  hitPanel.pendingHit = 'a'; anchorY = 950;
  anchors.set(hitPanel.hitAnchor(), frame(anchorY, 20));
  hitPanel.alignHit('a'); hitPanel.pendingHit = ''; post.shift()();
  hitPanel.pendingHit = 'a';
  hitPanel.alignHit('a'); hitPanel.messageSearchRequest++; post.shift()();
  assert.equal(moved.length, 1, 'Finger scroll and subsequent search cancel pending layout adjustments');
  hitPanel.locate(); post.shift()();
  assert.equal(hitPanel.pendingHit, 'a', 'An old code block must not be reused for a new request in the same row');
  anchors.set(hitPanel.hitAnchor(), frame(300, 26));
  hitPanel.alignHit('a'); post.shift()();
  assert.equal(hitPanel.pendingHit, '');
  assert.equal(moved.length, 1);
  hitPanel.scroller.getItemRect = () => ({ height: 10658 });
  hitPanel.scroller.scrollToIndex = () => assert.fail('Do not flash the middle of a mounted long answer');
  hitPanel.locate();
  assert.equal(moved.length, 1);
  anchors.set(hitPanel.hitAnchor(), frame(-3000, 26));
  hitPanel.locate();
  assert.deepEqual(moved[1], [0, -3415]);
  assert.equal(post.length, 0);
  anchors.set(hitPanel.hitAnchor(), { ...frame(100, 2400), getCustomProperty: name => {
    assert.equal(name, 'conversation-text');
    return { inset: 10, firstLine: () => ({ rect: { top: 3500, bottom: 3570 } }) };
  } });
  hitPanel.codeLayoutChanged('other', true);
  assert.equal(post.length, 0);
  hitPanel.codeLayoutChanged('a', true); post.shift()();
  assert.deepEqual(moved[2], [0, 692], 'An expanded code block follows the measured line, including its padding');
  const remounts = [];
  anchors.clear();
  hitPanel.scroller.getItemRect = () => ({ height: 0 });
  hitPanel.scroller.scrollToIndex = index => remounts.push(index);
  hitPanel.codeLayoutChanged('a', true); post.shift()();
  assert.deepEqual(remounts, [13]);
  anchors.set(hitPanel.hitAnchor(), frame(300, 26));
  post.shift()();
  assert.equal(hitPanel.pendingHit, '');
  assert.equal(post.length, 0);
  const horizontal = [];
  const xScroll = { scrollBy: (x, y) => horizontal.push([x, y]), currentOffset: () => ({ xOffset: 20 }) };
  anchors.set(hitPanel.hitAnchor() + '-viewport', { getPositionToWindow: () => ({ x: 20 }),
    getMeasuredSize: () => ({ width: 1050 }), getCustomProperty: () => xScroll });
  let cellX = 460;
  const cell = { getPositionToWindow: () => ({ x: cellX, y: 200 }), getMeasuredSize: () => ({ width: 280, height: 140 }),
    getCustomProperty: () => undefined };
  anchors.set(hitPanel.hitAnchor(), cell);
  hitPanel.pendingHit = 'a'; hitPanel.positionHit();
  assert.deepEqual(horizontal, [[330, 0]], 'Bring an offscreen table column into the viewport');
  cellX = 38; hitPanel.pendingHit = 'a'; hitPanel.positionHit();
  assert.equal(horizontal.length, 1, 'A visible column stays still');
  anchors.set(hitPanel.hitAnchor(), { ...cell, getCustomProperty: () => ({
    firstLine: () => ({ rect: { left: 1750, right: 1890 } }) }) });
  hitPanel.pendingHit = 'a'; hitPanel.positionHit();
  assert.deepEqual(horizontal[1], [362, 0], 'Long code lines include text padding and their current scroll offset');
  const folds = [];
  hitPanel.scroller.getItemRect = () => ({ y: -972, height: 2387 });
  hitPanel.scroller.scrollToIndex = (row, _smooth, align, opts) => folds.push([row, align, opts.extraOffset]);
  hitPanel.codeLayoutChanged('a', false, -800);
  assert.deepEqual(folds, [[13, 1, 68]], 'Anchor a collapsed header to its position in the message, independent of removed lines');
  hitPanel.codeLayoutChanged('a', false, 320);
  assert.equal(folds.length, 1);
  assert.equal(post.length, 0);
  hitPanel.scroller.getItemRect = () => { throw new Error('unbound scroller'); };
  hitPanel.locate();
  assert.deepEqual(rowErrors, [['warn', 'navigation', 'message_row_measure_failed', 'thread']]);
  assert.equal(folds.length, 1, 'A detached list must not receive a scroll request');
  console.log('PASS conversation alignment handles density, long answers, recycled blocks and superseded requests');
  const editorEvents = [];
  const editor = new Proxy({}, { get: (_target, key) => (...args) => {
    if (key === 'create') editorEvents.push({ text: args[0].text });
    if (key === 'onChange' || key === 'onTextSelectionChange') editorEvents.at(-1)[key] = args[0];
  } });
  const positionErrors = [];
  const Panel = compile(methods('views/ChatPanel', ['composerChanged', 'composerSelectionChanged', 'speechActive', 'composerEditor', 'composerEditorSize', 'shortDesktopWindow', 'canCompleteDraft', 'draftEnterType', 'canFollowOutput', 'updateScrollState', 'transcriptAreaChanged', 'messageAreaChanged',
    'afterRender', 'speechThreadChanged', 'receiveVoiceShortcut', 'syncMessages', 'scrollToLatest', 'lastMessageListIndex', 'loadEarlierMessages', 'measuredRow', 'changeTurnVersion',
    'historyEnd', 'hasEarlierMessages', 'hasNewerMessages', 'loadNewerMessages', 'updateMessageSource']), {
    TextArea: editor, EnterKeyType: { NEW_LINE: 8 }, Context: { animation() {} }, Motion: {}, Font: {}, Color: {}, Alignment: {}, Visibility: {},
    PHONE_COMPOSER_EDITOR_MIN_HEIGHT: 52, ATTACHMENT_DROP_TYPES: [], TEXT_DROP_TYPES: [], t: s => s, clearTimeout, ScrollAlign: { END: 'end', START: 'start' }, Diagnostics: { recording: false, log: (...args) => positionErrors.push(args[2]) },
    Space: { sm: 8 }, LengthMetrics: { vp: value => value },
    ChatLayoutFrame: class { constructor(action) { this.action = action; } onIdle() { this.action(); } }
  });
  let building = false, changes = 0, selectionWrites = 0;
  const panel = Object.assign(new Panel(), { composerMounted: true, composerEditRevision: 0, composerSelectionRevision: 0,
    thread: { id: 'a', records: [] }, speech: { phase: 'idle' },
    app: { ready: true, active: { id: 'a' }, draft: 'saved', setDraft(value) {
      assert.equal(building, false, 'No model writes inside a render callback'); this.draft = value; changes++;
    } } });
  for (const key of ['composerSelectionStart', 'composerSelectionEnd']) {
    let value = -1;
    Object.defineProperty(panel, key, { get: () => value, set(next) { assert.equal(building, false); selectionWrites++; value = next; } });
  }
  building = true;
  panel.composerChanged('a', 'saved'); panel.composerSelectionChanged('a', 5, 5);
  assert.equal(changes, 0); assert.equal(selectionWrites, 0);
  building = false; await drain(); assert.equal(selectionWrites, 2);
  panel.composerSelectionChanged('a', 5, 5); await drain(); assert.equal(selectionWrites, 2, 'No duplicate state notifications');
  building = true;
  panel.composerChanged('a', 'first'); panel.composerChanged('a', 'last');
  building = false; await drain(); assert.equal(panel.app.draft, 'last'); assert.equal(changes, 1);
  panel.composerChanged('a', 'stale'); panel.thread.id = panel.app.active.id = 'b'; panel.app.draft = 'other chat';
  await drain(); assert.equal(panel.app.draft, 'other chat');
  panel.composerChanged('a', 'late native callback'); await drain(); assert.equal(panel.app.draft, 'other chat');
  panel.composerChanged('b', 'typing'); panel.app.draft = 'programmatic update'; await drain();
  assert.equal(panel.app.draft, 'programmatic update', 'A queued edit cannot undo sending, dictation or a restored draft');
  panel.composerChanged('b', 'cancelled edit'); panel.composerChanged('b', panel.app.draft); await drain();
  assert.equal(panel.app.draft, 'programmatic update');
  panel.composerChanged('b', 'gone'); panel.composerSelectionChanged('b', 1, 1); panel.composerMounted = false;
  await drain(); assert.equal(panel.app.draft, 'programmatic update'); assert.equal(selectionWrites, 2);
  panel.composerMounted = true; panel.speech.phase = 'listening'; panel.composerChanged('b', 'native preview');
  await drain(); assert.equal(panel.app.draft, 'programmatic update');
  Object.assign(panel, { appearance: {}, composerExpanded: () => true,
    observeComponentCreation2: callback => callback(1, true) });
  panel.speech.phase = 'idle'; panel.composerEditor('b'); const oldEditor = editorEvents.at(-1);
  panel.thread.id = panel.app.active.id = 'c'; panel.app.draft = ''; panel.composerEditor('c');
  editorEvents.at(-1).onChange('new chat draft'); oldEditor.onChange('old chat native event');
  await drain(); assert.equal(panel.app.draft, 'new chat draft', 'A stale editor must not even cancel the current editor update');
  let atEnd = false, bottom = true, follow = false;
  Object.defineProperty(panel, 'atBottom', { get: () => bottom, set(value) { assert.equal(building, false); bottom = value; } });
  Object.defineProperty(panel, 'followOutput', { get: () => follow, set(value) { assert.equal(building, false); follow = value; } });
  panel.scroller = { isAtEnd: () => atEnd };
  const scrollFrames = [];
  panel.getUIContext = () => ({ postFrameCallback: frame => scrollFrames.push(frame) });
  building = true; panel.updateScrollState(); assert.equal(bottom, true);
  await drain(); assert.equal(bottom, true, 'A microtask can still run inside native rendering');
  building = false; scrollFrames.shift().onIdle(); assert.equal(bottom, false);
  atEnd = true; building = true;
  panel.updateScrollState(true);
  panel.transcriptAreaChanged({ width: 760, height: 600 }, { width: 760, height: 940 });
  assert.equal(scrollFrames.length, 1);
  building = false; scrollFrames.shift().onIdle();
  assert.equal(bottom, true); assert.equal(follow, false, 'Growing the viewport must not opt the reader back into following');
  atEnd = false; panel.thread.records = [{ id: 'tail' }]; panel.follow = () => {};
  panel.messageAreaChanged('tail', { height: 94 }, { height: 141 });
  scrollFrames.shift().onIdle(); assert.equal(bottom, false, 'Output growing below a paused view exposes the return button');
  panel.thread.records = [];
  atEnd = true; building = true; panel.updateScrollState(); panel.updateScrollState(true); panel.updateScrollState();
  assert.equal(follow, false); assert.equal(scrollFrames.length, 1);
  building = false; scrollFrames.shift().onIdle(); assert.equal(bottom, true); assert.equal(follow, true);
  atEnd = false; panel.updateScrollState(); panel.thread.id = 'different'; scrollFrames.shift().onIdle(); assert.equal(bottom, true);
  Object.assign(panel, { composerMounted: true, lifecycle: 0, activeThreadId: 'c', voiceRequest: '',
    endSpeech() { assert.equal(building, false); },
    focusOwner: 0, messageSyncRevision: 0, sendingMessageId: '',
    cancelPlusAction() { assert.equal(building, false); }, cancelAttachmentDrop() { assert.equal(building, false); },
    reading: { stop() { assert.equal(building, false); } },
    messageSource: { update() { assert.equal(building, false); }, totalCount() { return 0; } } });
  panel.thread.id = panel.app.active.id = 'c'; panel.thread.records = [];
  building = true; panel.speechThreadChanged(); panel.syncMessages();
  assert.equal(panel.composerSelectionStart, 5, 'Prop watches cannot synchronously reset selection during a render');
  building = false; await drain(); assert.equal(panel.composerSelectionStart, -1);
  let late = 0; panel.afterRender(() => late++); panel.lifecycle++; await drain(); assert.equal(late, 0);
  console.log('PASS emitted composer: render-safe edits, no-op notifications, latest input, stale thread, external draft change, disposal and dictation');

  const frames = [], jumps = [];
  let sourceReady = false, layoutReady = false;
  let currentRows = [];
  let itemRect = { y: 112, height: 50 };
  Object.assign(panel, { positionedThreadId: '', transcriptAttached: false, followOutput: true,
    getUIContext: () => ({ postFrameCallback: frame => frames.push(frame) }),
    topInset: 60, panelHeight: 500,
    messageSource: { update(_id, rows, limit, _replace, end = rows.length) { assert.equal(building, false); sourceReady = true; currentRows = rows.slice(Math.max(0, end - limit), end); },
      getData(index) { return currentRows[index]; }, totalCount() { return currentRows.length; },
      indexOf(id) { return currentRows.findIndex(row => row.id === id); } },
    scroller: { getItemRect() { return itemRect; }, scrollToIndex(...args) {
      assert.ok(sourceReady && layoutReady, 'Position after the data source is ready'); jumps.push(args);
    } } });
  const render = () => { layoutReady = true; frames.splice(0).forEach(frame => frame.onIdle()); };
  panel.thread.records = Array.from({ length: 120 }, (_, id) => ({ id }));
  Object.assign(panel.app, { visibleMessageCount: 60, searchMessageId: '',
    clearMessageLocation() { this.searchMessageId = ''; this.searchQuery = ''; this.memorySearch = false; } });
  building = true; panel.syncMessages(); panel.syncMessages(); building = false;
  await drain(); assert.equal(jumps.length, 0); assert.equal(frames.length, 1);
  render(); assert.deepEqual(jumps.pop(), [60, false, 'end'], 'Cold start targets the unmounted tail, accounting for the earlier-messages row');
  assert.equal(panel.followOutput, true);
  panel.app.historyWindowEnd = 65;
  panel.app.searchMessageId = 'match';
  panel.syncMessages(); await drain();
  assert.equal(currentRows.at(-1).id, 64);
  panel.loadNewerMessages(); await drain();
  assert.equal(currentRows[0].id, 5);
  assert.equal(currentRows.at(-1).id, 119);
  panel.app.visibleMessageCount = 60; panel.app.searchMessageId = '';
  panel.syncMessages(); await drain();
  panel.loadEarlierMessages();
  assert.equal(panel.app.visibleMessageCount, 120); assert.equal(panel.followOutput, false);
  itemRect = { y: 400, height: 50 }; // The original row moved down when the earlier page was inserted.
  panel.syncMessages(); await drain(); render();
  const restored = jumps.pop();
  assert.deepEqual(restored.slice(0, 3), [60, false, 'start'], 'Last page restores the original message without the removed header');
  assert.equal(restored[3].extraOffset, -44, 'History insertion preserves the old message position');
  panel.app.visibleMessageCount = 60;
  panel.syncMessages(); await drain(); render();
  panel.loadEarlierMessages();
  panel.syncMessages(); await drain(); render();
  assert.equal(jumps.length, 0, 'History insertion skips the jump when the row remains at its original position');
  const open = async id => { panel.thread.id = panel.app.active.id = id; panel.syncMessages(); await drain(); };
  panel.transcriptAttached = true;
  await open('already-attached'); assert.equal(frames.length, 0);
  assert.deepEqual(jumps.pop(), [119, false, 'end'], 'An attached List targets the new tail before laying out the previous offset');
  panel.transcriptAttached = false;
  await open('touched'); panel.followOutput = false; render(); assert.equal(jumps.length, 0, 'Touch cancels pending initial positioning');
  panel.app.searchMessageId = 'match'; await open('search'); render(); assert.equal(jumps.length, 0, 'Search owns its initial position');
  panel.app.searchMessageId = ''; await open('late-search'); panel.app.searchMessageId = 'match';
  render(); assert.equal(jumps.length, 0);
  panel.app.searchMessageId = ''; await open('stale'); panel.thread.id = 'different'; render(); assert.equal(jumps.length, 0);
  await open('disposed'); panel.lifecycle++; render(); assert.equal(jumps.length, 0, 'Disposal cancels pending positioning');
  panel.thread.records = [];
  await open('empty'); assert.equal(frames.length, 0);
  panel.thread.records = [{ id: 'first' }];
  panel.syncMessages(); await drain(); assert.equal(frames.length, 0, 'First send remains owned by send motion');
  await open('short'); render(); assert.deepEqual(jumps.pop(), [0, false, 'end']);
  panel.scrollToLatest(); assert.deepEqual(jumps.pop(), [0, true, 'end']); assert.equal(panel.followOutput, false);
  itemRect = { y: 0, height: 2800 };
  panel.scrollToLatest(); assert.deepEqual(jumps.pop(), [0, false, 'end']); assert.equal(panel.followOutput, true);
  itemRect = { y: 0, height: 0 };
  panel.scrollToLatest(); assert.deepEqual(jumps.pop(), [0, false, 'end'], 'An offscreen tail does not animate through intervening rows');
  console.log('PASS emitted chat positioning: cold start, lazy tail, history, touch, search, stale callbacks, empty chat and manual jump');

  const measure = panel.scroller.getItemRect;
  panel.scroller.getItemRect = () => { throw Error('detached row'); };
  panel.scrollToLatest();
  assert.deepEqual(jumps.pop(), [0, false, 'end'], 'Jump directly when the last row cannot be measured');
  panel.scroller.getItemRect = measure;
  const versions = [];
  const detached = Object.assign(new Panel(), { thread: { id: 'switch', records: [{ id: 'turn' }] }, topInset: 4,
    app: { visibleMessageCount: 10, selectTurnVersion: (...args) => versions.push(args) },
    messageSource: { getData: () => ({ id: 'turn' }), indexOf: () => 0 },
    scroller: { getItemRect() { throw Error('detached row'); } }, hasEarlierMessages: () => true, historyEnd: () => 70 });
  detached.loadEarlierMessages();
  assert.equal(detached.app.visibleMessageCount, 70);
  assert.equal(detached.earlierAnchor.y, 12);
  detached.changeTurnVersion('turn', 3);
  assert.deepEqual(versions, [['switch', 'turn', 3]]);
  assert.deepEqual(positionErrors, Array(3).fill('message_row_measure_failed'));
  panel.appearance.effectStrength = 0;
  itemRect = { y: 0, height: 50 };
  panel.scrollToLatest(); assert.deepEqual(jumps.pop(), [0, false, 'end'], 'Disable animated jumps with effects off');

  const Queue = compile(methods('views/InputQueuePanel', ['preview', 'occupied', 'remove']));
  const queueFocus = [];
  const Host = compile(methods('views/ChatPanel', ['editQueuedDraft', 'queueDismissed']));
  const queueHost = Object.assign(new Host(), { showQueue: true, thread: { id: 'active', attachments: [], annotations: [] },
    app: { active: { id: 'active' }, canQueueInput: true, draft: '' },
    queueComposerFocus: (...args) => queueFocus.push(args) });
  const queue = Object.assign(new Queue(), { app: queueHost.app, thread: queueHost.thread,
    onEdited: (id, text) => queueHost.editQueuedDraft(id, text) });
  assert.equal(queue.preview('first\nsecond\nthird\nfourth'), 'first\nsecond\nthird…');
  assert.equal(queue.preview('x'.repeat(95) + '🙂abc'), 'x'.repeat(95) + '🙂…');
  const pending = { id: 'next', text: 'draft 🏕️' };
  queue.app.removePendingInput = async () => false;
  await queue.remove(pending, true); assert.equal(queueHost.showQueue, true);
  queue.app.removePendingInput = async () => { queue.app.draft = pending.text; return true; };
  queue.app.draft = 'keep me'; await queue.remove(pending, true);
  assert.equal(queue.app.draft, 'keep me');
  queue.app.draft = ''; await queue.remove(pending, true);
  assert.equal(queueHost.showQueue, false); assert.deepEqual(queueFocus, []);
  queueHost.queueDismissed(); queueHost.queueDismissed();
  assert.deepEqual(queueFocus, [[pending.text.length, pending.text]]);
  queueHost.showQueue = true; queueHost.editQueuedDraft('active', pending.text);
  queueHost.thread.id = 'another'; queueHost.queueDismissed();
  assert.equal(queueFocus.length, 1, 'A dismissed queue must not focus a different chat');
  console.log('PASS queued drafts focus exactly once after a successful withdrawal and actual dismissal');

  const inlineModule = {};
  vm.runInNewContext(compileModule(fs.readFileSync(debugArtifact('viewmodel/StreamInk'), 'utf8')), { exports: inlineModule });
  const Prose = compile(methods('views/MarkdownChunkView', ['proseText']), { liveInline: inlineModule.liveInline });
  const blocks = [{ text: 'prior **line', rows: [] }, { text: '沿着 **鸭', rows: [['**cell']] }];
  const prose = Object.assign(new Prose(), { model: { blocks }, streaming: true, findText: '' });
  assert.equal(prose.proseText('1'), '沿着 **鸭**');
  prose.streaming = false; prose.interrupted = true;
  assert.equal(prose.proseText('1'), '沿着 **鸭**', 'A stop keeps the in-progress emphasis without changing raw text');
  assert.equal(prose.proseText('0'), 'prior **line');
  assert.equal(prose.proseText('1:0:0'), '**cell');
  prose.findText = '鸭'; assert.equal(prose.proseText('1'), '沿着 **鸭');
  prose.findText = ''; prose.interrupted = false; assert.equal(prose.proseText('1'), '沿着 **鸭');
  prose.interrupted = true; blocks[1].text = '**'; assert.equal(prose.proseText('1'), '**');
  console.log('PASS interrupted inline prose keeps its formatting without altering history, tables or search offsets');

  const ScrollSource = { DRAG: 0, FLING: 1, EDGE_EFFECT: 2, OTHER_USER_INPUT: 3, SCROLL_BAR: 4, SCROLL_BAR_FLING: 5,
    SCROLLER: 6, SCROLLER_ANIMATION: 7 };
  const scheduled = new Map();
  let sequence = 0;
  const ReplyScroll = compile(methods('common/ReplyScroll', ['userInput', 'toEnd']), { ScrollSource, Edge: { Bottom: 'bottom' } });
  const Reader = compile(methods('views/ChatPanel', ['readingScroll', 'canFollowOutput', 'follow',
    'transcriptAreaChanged', 'updateScrollState', 'lastMessageListIndex']), {
    ReplyScroll, Diagnostics: { recording: false }, ScrollAlign: { END: 'end' },
    ChatLayoutFrame: class { constructor(action) { this.onIdle = action; } },
    setTimeout: callback => { scheduled.set(++sequence, callback); return sequence; },
    clearTimeout: id => scheduled.delete(id) });
  const followed = [];
  const reader = Object.assign(new Reader(), { followOutput: true, composerMounted: true, scrollTimer: -1,
    app: { generating: true }, thread: { id: '1', records: [{}] }, appearance: { effectStrength: 1 },
    hasNewerMessages: () => false, scroller: { scrollEdge(edge, options) { followed.push([edge, options?.velocity]); } } });
  const tick = () => { const pending = Array.from(scheduled.values()); scheduled.clear(); pending.forEach(fn => fn()); };
  for (const source of [ScrollSource.OTHER_USER_INPUT, ScrollSource.SCROLL_BAR, ScrollSource.DRAG, ScrollSource.FLING, ScrollSource.SCROLL_BAR_FLING]) {
    reader.followOutput = true; reader.pendingHit = 'anchor'; reader.scrollSample = { reachedEnd: true };
    reader.follow(28); reader.follow(28);
    assert.equal(scheduled.size, 1);
    reader.readingScroll(-12, source);
    assert.equal(reader.followOutput, false);
    assert.equal(reader.pendingHit, '');
    assert.equal(reader.scrollSample.reachedEnd, false);
    assert.equal(scheduled.size, 0, 'An explicit upward scroll cancels a pending follow');
    reader.follow(28); tick(); assert.equal(followed.length, 0);
  }
  reader.followOutput = true;
  for (const source of [ScrollSource.SCROLLER, ScrollSource.SCROLLER_ANIMATION, ScrollSource.EDGE_EFFECT]) {
    reader.readingScroll(-30, source);
  }
  reader.readingScroll(0, ScrollSource.DRAG);
  reader.follow(26); tick(); assert.deepEqual(followed.pop(), ['bottom', 360]);
  reader.follow(204); tick(); assert.deepEqual(followed.pop(), ['bottom', undefined]);
  reader.appearance.effectStrength = 0; reader.follow(26); tick(); assert.deepEqual(followed.pop(), ['bottom', undefined]);
  const wide = { width: 760, height: 600 }, tall = { width: 760, height: 940 };
  const resizedFrames = [], corrections = [];
  Object.assign(reader, { transcriptAttached: true, atBottom: true, scrollSample: undefined,
    hasEarlierMessages: () => true, messageSource: { totalCount: () => 60 },
    getUIContext: () => ({ postFrameCallback: frame => resizedFrames.push(frame) }) });
  Object.assign(reader.scroller, { isAtEnd: () => atEnd, scrollToIndex: (...args) => corrections.push(args) });
  reader.app.generating = false; atEnd = false;
  reader.transcriptAreaChanged({ width: 0, height: 0 }, wide);
  reader.transcriptAreaChanged(wide, { ...wide, y: 30 });
  reader.transcriptAreaChanged(tall, { width: 0, height: 0 });
  assert.equal(resizedFrames.length, 0, 'First layout, translation and hidden viewports must not reposition the list');
  reader.follow(24);
  reader.updateScrollState(true);
  reader.transcriptAreaChanged(tall, wide);
  reader.transcriptAreaChanged(wide, { width: 500, height: 600 });
  assert.equal(resizedFrames.length, 1);
  assert.equal(corrections.length, 0, 'Do not reposition during layout');
  resizedFrames.shift().onIdle();
  assert.deepEqual(corrections.pop(), [60, false, 'end'], 'Rotation targets the tail even if the last row was recycled');
  assert.equal(reader.atBottom, true, 'The return button should not flash during resize');
  assert.equal(scheduled.size, 0, 'Resize replaces a stale growth timer');
  atEnd = true;
  reader.transcriptAreaChanged(wide, { width: 560, height: 600 });
  resizedFrames.shift().onIdle();
  assert.equal(corrections.length, 0, 'No jump when the last message is still visible');
  atEnd = false;
  reader.transcriptAreaChanged(tall, wide);
  reader.readingScroll(-24, ScrollSource.DRAG);
  resizedFrames.shift().onIdle();
  assert.equal(reader.atBottom, false, 'Reading takes precedence even after scheduling the resize');
  reader.followOutput = true;
  for (const [owner, key, value] of [[reader, 'editingMessage', 'edit'], [reader, 'sendingMessageId', 'sending'],
    [reader, 'hasNewerMessages', () => true], [reader.app, 'searchMessageId', 'hit'], [reader, 'transcriptAttached', false]]) {
    const original = owner[key]; owner[key] = value;
    reader.transcriptAreaChanged(tall, wide);
    resizedFrames.shift().onIdle();
    owner[key] = original;
  }
  assert.equal(corrections.length, 0, 'Preserve user scroll, edit, send, history, search and detached states');
  console.log('PASS resize coalesces after layout, anchors a recycled tail and respects user scroll and navigation');
  reader.follow(); reader.thread.id = '2'; tick();
  reader.follow(); reader.app.searchMessageId = 'search'; tick();
  reader.app.searchMessageId = ''; reader.follow(); reader.composerMounted = false; tick();
  assert.equal(followed.length, 0);
  console.log('PASS wheel, scrollbar and touch pause a live reply, with bounded velocity and no cross-thread scroll');

  const Side = compile(methods('views/SideChatPanel', ['running', 'canSend', 'plainEnter', 'send', 'submit',
    'focusNewChat', 'readingScroll', 'latest', 'follow', 'editorKey', 'aboutToDisappear']), {
    ReplyScroll, EnterKeyType: { Send: 'send' }, KeyType: { Down: 'down' },
    KeyCode: { KEYCODE_S: 83, KEYCODE_J: 74 }, handleDraftEnter: () => false,
    setTimeout: callback => { scheduled.set(++sequence, callback); return sequence; },
    clearTimeout: id => scheduled.delete(id)
  });
  const sent = [], focus = [];
  let finish;
  const side = Object.assign(new Side(), {
    desktop: true, enterToSend: true, mounted: true, active: true, firstLayout: true,
    getUIContext: () => ({ getFocusController: () => ({ requestFocus: id => focus.push(id) }) }),
    app: { active: { id: 'parent', draft: 'parent note' }, canNavigate: true, runningThreadIds: [],
      sendSideChat(id) { sent.push(id); return new Promise(resolve => { finish = resolve; }); } },
    thread: { id: 'child', messages: [], draft: 'follow up' }, scroller: reader.scroller,
    appearance: { effectStrength: 1 }, scrollTimer: -1
  });
  side.focusNewChat(); side.focusNewChat();
  assert.deepEqual(focus, ['side-chat-draft-child']);
  const submitSide = (text = 'follow up') => side.submit('send', { text, keepEditableState() {} });
  side.desktop = false; submitSide(); side.desktop = true;
  side.enterToSend = false; submitSide(); side.enterToSend = true;
  side.composing = true; submitSide(); side.composing = false;
  side.active = false; submitSide(); side.active = true;
  side.app.active.archived = true; submitSide(); side.app.active.archived = false;
  submitSide('previous draft'); assert.deepEqual(sent, []);
  submitSide(); submitSide();
  assert.deepEqual(sent, ['child']); assert.equal(side.app.active.draft, 'parent note');
  side.thread.messages.push({ id: 'answer' });
  side.app.runningThreadIds = ['child'];
  assert.equal(side.plainEnter(), false);
  tick(); assert.deepEqual(followed.pop(), ['bottom', undefined]);
  side.follow(36); tick(); assert.deepEqual(followed.pop(), ['bottom', 432]);
  side.follow(28); side.readingScroll(-24, ScrollSource.OTHER_USER_INPUT);
  finish(); await drain(); side.app.runningThreadIds = [];
  side.follow(16); tick();
  assert.equal(followed.length, 0, 'A completed reply must not pull the side chat to the end');
  assert.equal(side.sending, false);
  const stopped = [];
  side.app.stopSideChat = id => stopped.push(id);
  const chord = (keyCode, keys = ['Ctrl', 'Shift']) => side.editorKey({ type: 'down', keyCode, stopPropagation() {},
    getModifierKeyState: ([key]) => keys.includes(key) }, 'beforeIme');
  assert.equal(chord(74), true);
  tick(); assert.deepEqual(followed.pop(), ['bottom', undefined]);
  side.app.runningThreadIds = ['parent'];
  assert.equal(chord(83), true, 'A side shortcut must not fall through to the running parent');
  assert.deepEqual(stopped, []);
  side.app.runningThreadIds.push('child');
  assert.equal(chord(83, ['Ctrl']), false);
  assert.equal(chord(83, ['Ctrl', 'Alt', 'Shift']), false);
  assert.equal(chord(83), true);
  assert.deepEqual(stopped, ['child']);
  side.follow(24); side.active = false; tick();
  side.active = true; side.follow(24); side.aboutToDisappear(); tick();
  assert.equal(scheduled.size, 0); assert.equal(followed.length, 0);
  console.log('PASS side chat preserves composition, addresses the active child once and respects reading during completion');

  const ResponsiveIcon = compile(methods('common/Widgets', ['updateStateVars'], 'IconButton'));
  let diameter = 44, animatedIcon, chevron;
  const icon = Object.assign(new ResponsiveIcon(), {
    __diameter: { reset(value) { diameter = value; } },
    __chevron: { reset(value) { chevron = value; } },
    __animatedIcon: { reset(value) { animatedIcon = value; } }
  });
  for (const key of ['icon', 'tint', 'fill', 'ghost', 'disabled', 'label', 'animatedSelected']) { icon['__' + key] = { reset() {} }; }
  for (const [nextDiameter, nextIcon, nextChevron] of [[36, 'plus'], [44, undefined, 'right'], [36, 'newChat'], [36, 'browser']]) {
    icon.updateStateVars({ diameter: nextDiameter, animatedIcon: nextIcon, chevron: nextChevron });
    assert.equal(diameter, nextDiameter, 'A retained icon button must follow phone/tablet sizing updates');
    assert.equal(animatedIcon, nextIcon, 'A retained icon button must accept icon changes and removal');
    assert.equal(chevron, nextChevron, 'A retained icon button must accept and clear chevron directions');
  }
  console.log('PASS emitted icon button: retained instances accept diameter and animated icon updates');

  let addButton, updateAddButton;
  const AddButton = compile(methods('views/ChatPanel',
    ['composerAddButton', 'composerToolbarHeight', 'composerBorderWidth', 'composerCorners']), {
    PHONE_COMPOSER_ACTION_SIZE: 44, Radius: { lg: 18, xl: 24 }, Space: { sm: 8 },
    IconButton: class extends ResponsiveIcon {
      constructor(_parent, params) {
        super(); addButton = this; this.diameter = params.diameter;
        this.animatedIcon = params.animatedIcon; this.animatedSelected = params.animatedSelected;
        this.__diameter = { reset: value => { this.diameter = value; } };
        this.__animatedIcon = { reset: value => { this.animatedIcon = value; } };
        this.__animatedSelected = { reset: value => { this.animatedSelected = value; } };
        for (const key of ['icon', 'chevron', 'tint', 'fill', 'ghost', 'disabled', 'label']) { this['__' + key] = { reset() {} }; }
      }
    },
    __Common__: { create() {}, onAreaChange() {}, bindPopup() {}, pop() {} }, ViewPU: { create() {} },
    Placement: { TopLeft: 0 }, BlurStyle: { NONE: 0 }, t: value => value
  });
  const composer = Object.assign(new AddButton(), { workbench: false, showPlus: false, showPlusMenu: false, thread: {}, app: { saveError: '' },
    speechActive: () => false, plusMenu() {}, controlMenuMotion() {},
    observeComponentCreation2(callback, component) {
      if (component.name === 'IconButton') { updateAddButton = () => callback(1, false); }
      callback(1, true);
    },
    updateStateVarsOfChildByElmtId(_id, params) { addButton.updateStateVars(params); }
  });
  composer.composerAddButton(); assert.equal(addButton.diameter, 44);
  for (const workbench of [true, false, true, true]) {
    composer.workbench = workbench; updateAddButton();
    assert.equal(addButton.diameter, workbench ? 36 : 44, 'The emitted composer must forward sizing to its existing button');
  }
  assert.equal(addButton.animatedIcon, 'plus');
  for (const state of ['showPlusMenu', 'showPlus']) {
    composer[state] = true; updateAddButton(); assert.equal(addButton.animatedSelected, true);
    composer[state] = false; updateAddButton(); assert.equal(addButton.animatedSelected, false);
  }
  composer.workbench = false; updateAddButton();
  for (const expanded of [false, true]) {
    composer.composerExpanded = () => expanded;
    composer.composerActiveInLayout = () => expanded;
    const corners = composer.composerCorners();
    assert.equal(composer.composerToolbarHeight(), expanded ? 52 : 54);
    assert.equal(corners.topRight, expanded ? 24 : 28);
    assert.equal(corners.bottomRight, addButton.diameter / 2 + 8 + composer.composerBorderWidth());
    assert.equal(corners.bottomLeft, corners.bottomRight);
  }
  composer.voiceMode = true;
  assert.equal(composer.composerCorners().bottomRight, 24);
  console.log('PASS emitted composer: retained icon updates and concentric phone toolbar corners');

  const settingsPages = new Map(), swiperEvents = new Map();
  const component = new Proxy({}, { get: () => () => {} });
  const Settings = compile(methods('pages/Index', ['settingsContent', 'settingsPages']), {
    SettingsPanel: class { constructor(_parent, params, _storage, id) { settingsPages.set(id, params); } }, ViewPU: { create() {} },
    __Common__: { create() {}, layoutWeight() {}, pop() {} },
    Column: component, ForEach: component, EdgeEffect: {}, Curve: {}, Motion: {}, SETTINGS_PAGE_SPRING: {},
    Swiper: new Proxy({}, { get: (_target, key) => value => swiperEvents.set(key, value) }),
    SETTINGS_CATEGORIES: [{ key: 'models' }, { key: 'assistant' }], settingsCategoryIndex: key => key === 'models' ? 0 : 1
  });
  const settingsMoves = [], settingsUpdates = [];
  let settingsElement = 0;
  const settings = Object.assign(new Settings(), { app: { settings: {} }, appearance: { effectStrength: 1 },
    settingsSection: 'models', settingsActive: true, foreground: true,
    settingsPageScrolled(index, position) { settingsMoves.push([index, position]); },
    observeComponentCreation2(callback, element) {
      const id = ++settingsElement;
      if (element.name === 'SettingsPanel') settingsUpdates.push(() => callback(id, false));
      callback(id, true);
    },
    forEachUpdateFunction(_id, items, build) { items.forEach(build); },
    updateStateVarsOfChildByElmtId(id, params) { settingsPages.set(id, { ...settingsPages.get(id), ...params }); }
  });
  settings.settingsPages();
  const displayedSettings = () => Array.from(settingsPages.values()).filter(page => page.active).map(page => page.section);
  assert.deepEqual(Array.from(settingsPages.values()).map(page => page.viewportId), ['settings-items-models', 'settings-items-assistant']);
  assert.deepEqual(displayedSettings(), ['models']);
  assert.equal(swiperEvents.get('loop'), false);
  swiperEvents.get('onContentDidScroll')(0, 1, 0.75);
  assert.deepEqual(settingsMoves, [[1, 0.75]]);
  settings.settingsSection = 'assistant'; settings.settingsSearchTarget = 'auto-memory';
  settingsUpdates.forEach(update => update());
  assert.deepEqual(displayedSettings(), ['assistant']);
  assert.deepEqual(Array.from(settingsPages.values()).map(page => page.searchTarget), ['', 'auto-memory']);
  settings.foreground = false; settingsUpdates.forEach(update => update());
  assert.deepEqual(displayedSettings(), []);
  console.log('PASS emitted settings: retained pages use unique viewports and only the selected page handles active work');

  const Track = compile(methods('views/SettingsNavigation', ['revealOffset', 'scrollTrack', 'reveal', 'pageProgressChanged'], 'SettingsCategoryBar'), {
    SETTINGS_CATEGORIES: [{ key: 'models' }, { key: 'assistant' }], Curve: {}, SegmentedMotion: {}
  });
  let trackOffset = 0;
  const track = Object.assign(new Track(), { selected: 'models', viewportWidth: 180, appearance: {}, stopMotion() {},
    segments: new Map([['models', { left: 60, right: 150 }], ['assistant', { left: 152, right: 262 }]]),
    moveThumb(target) { this.thumb = target; },
    scroller: { currentOffset: () => ({ xOffset: trackOffset }), scrollTo: ({ xOffset }) => { trackOffset = xOffset; } }
  });
  track.pageProgress = 0.5; track.pageProgressChanged();
  assert.equal(track.thumb.left, 106); assert.equal(track.thumb.right, 206); assert.equal(trackOffset, 42.5);
  track.pageProgress = 0; track.pageProgressChanged();
  assert.equal(track.thumb.left, 60); assert.equal(trackOffset, 0, 'A cancelled swipe returns the strip to its starting position');
  track.pageProgress = -1; track.pageProgressChanged();
  assert.equal(track.swipeStartOffset, undefined);
  console.log('PASS settings track and selection follow fractional page progress and reverse on cancellation');

  const ToggleModel = compile(methods('viewmodel/ChatViewModel', ['setSettingsToggle']), { t: value => value });
  const writes = [];
  let finishFirstToggle;
  const toggleModel = Object.assign(new ToggleModel(), { settings: {}, requireSession: () => ({
    async setSettingsToggle(kind, value) {
      writes.push([kind, value]);
      return writes.length === 1 ? new Promise(resolve => { finishFirstToggle = resolve; }) : true;
    }
  }) });
  const firstToggle = toggleModel.setSettingsToggle('autoMemory', false);
  const secondToggle = toggleModel.setSettingsToggle('readOnly', true);
  assert.deepEqual(writes, [['autoMemory', false]], 'Another category must wait for an in-flight settings save');
  finishFirstToggle(false);
  assert.equal(await firstToggle, false);
  assert.equal(await secondToggle, true);
  assert.deepEqual(writes, [['autoMemory', false], ['readOnly', true]]);
  assert.equal(toggleModel.pendingSettingsToggle, undefined);
  console.log('PASS toggles on different settings pages share one save sequence');

  const nodes = new Map(); let current, requests = 0, exits = 0;
  const widget = new Proxy({}, { get: (_target, key) => (...args) => {
    if (key === 'create' || key === 'createWithLabel') current = { label: args[0] };
    if (key === 'id') nodes.set(args[0], current);
    if (key === 'onClick' || key === 'enabled') current[key] = args[0];
    if (key === 'canRetake') return false;
  } });
  const Gate = compile(methods('pages/Index', ['initialRender', 'workspace']), { Stack: widget, Column: widget, Text: widget, Button: widget, If: widget,
    t: s => s, Space: {}, Radius: {}, FontWeight: {}, TextAlign: {}, FlexAlign: {}, Btn: {}, SheetSize: {}, SheetType: {},
    SafeAreaType: { SYSTEM: 0 }, SafeAreaEdge: { TOP: 0, BOTTOM: 1 }, HitTestMode: { None: 0 } });
  const gate = Object.assign(new Gate(), { privacyAllowed: false, appearance: {}, app: { active: {} },
    privacy: { simulatorDebug: false, error: '', busy: false, requestConsent() { requests++; }, exit() { exits++; } },
    observeComponentCreation2: callback => callback(1, true), ifElseBranchUpdateFunction: (_id, callback) => callback() });
  gate.initialRender();
  assert.equal(nodes.get('retry-privacy').label, '继续授权'); assert.equal(nodes.get('retry-privacy').enabled, true);
  assert.match(nodes.get('privacy-status').label, /系统弹窗/);
  nodes.get('retry-privacy').onClick(); assert.equal(requests, 1);
  nodes.get('exit-privacy').onClick(); assert.equal(exits, 1);
  gate.privacy.error = '无法确认系统隐私授权（1006700003），请重试。'; gate.privacy.busy = true; gate.initialRender();
  assert.equal(nodes.get('retry-privacy').label, '重试'); assert.equal(nodes.get('retry-privacy').enabled, false);
  assert.match(nodes.get('privacy-status').label, /1006700003/);
  console.log('PASS emitted re-signing gate offers system consent, shows failures, and disables duplicate requests');
})().catch(error => { console.error(error); process.exitCode = 1; });
