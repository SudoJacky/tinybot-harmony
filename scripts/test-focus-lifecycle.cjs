const { showNotice } = require('./arkts-test.cjs').createEtsLoader()('common/Toast');
// Build first. Drive emitted callbacks with independent native-render, timer and navigation clocks.
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm'), assert = require('node:assert/strict');
const root = path.resolve(__dirname, '..');
const { ts, compileScript } = require('./arkts-test.cjs');
function fixture(name, names, state) {
  const file = `entry/src/main/ets/views/${name}`;
  const built = path.join(root, 'entry/build/default/cache/default/default@CompileArkTS/esmodule/debug', file + '.ts');
  assert.ok(fs.statSync(built).mtimeMs >= fs.statSync(path.join(root, file + '.ets')).mtimeMs, 'Rebuild ' + name);
  const tree = ts.createSourceFile(built, fs.readFileSync(built, 'utf8'), ts.ScriptTarget.Latest, true);
  const cls = tree.statements.find(n => ts.isClassDeclaration(n) && n.name.text === name);
  const helpers = tree.statements.filter(n => ts.isClassDeclaration(n) && n.heritageClauses?.some(h => h.getText(tree).includes('FrameCallback')));
  const frames = [], timers = [], focus = [], logs = [], exports = {};
  let ready = false;
  vm.runInNewContext(compileScript(helpers.map(n => n.getText(tree)).join('\n') +
    `class Probe { ${cls.members.filter(n => names.includes(n.name?.getText(tree))).map(n => n.getText(tree)).join('\n')} } exports.Probe = Probe;`), {
    exports, showNotice, FrameCallback: class {}, Edge: { Top: 0, Bottom: 1 }, t: text => text,
    curves: { springMotion: (...parameters) => parameters },
    Diagnostics: { acceptsLog: () => true, log: (...args) => logs.push(args) },
    setTimeout: action => timers.push(action), clearTimeout() {}
  });
  const panel = Object.assign(new exports.Probe(), state, {
    getUIContext: () => ({ postFrameCallback: frame => frames.push(frame),
      getPromptAction: () => ({ showToast() {} }), getFocusController: () => ({
        clearFocus() {}, requestFocus(id) { assert.ok(ready, '150003: focus requested before native render'); focus.push(id); }
      }) })
  });
  return { panel, frames, focus, logs, nativeReady() { ready = true; },
    timers() { timers.splice(0).forEach(fn => fn()); },
    render() { ready = true; frames.splice(0).forEach(frame => frame.onIdle()); } };
}
const checks = [];
function check(name, action) { checks.push({ name, action }); }
const searchMethods = ['searchRequested', 'searchAvailabilityChanged', 'searchVisibilityChanged', 'aboutToAppear', 'aboutToDisappear',
  'closeCloudPicker', 'locked', 'searchInputChanged', 'updateQuery'];
function search() { return fixture('ThreadList', searchMethods, { mounted: true, foreground: true, active: true,
  searchOpen: false, focusRequest: 0, searchRequest: 0, searchInputRevision: 0, query: '', selectedIds: new Set(), app: { canNavigate: true } }); }
check('search waits for render instead of a timer and does not swallow failures', () => {
  const f = search(); f.panel.searchRequested(); f.timers(); assert.deepEqual(f.focus, []);
  f.render(); assert.deepEqual(f.focus, ['search-threads']);
  const bad = search(); bad.panel.searchRequested();
  bad.panel.getUIContext = () => ({ getFocusController: () => ({ requestFocus() { throw Error('native failure'); } }) });
  assert.throws(() => bad.render(), /native failure/);
});
check('search cancels locked, hidden, destroyed and close/reopen callbacks', () => {
  for (const change of [p => { p.app.canNavigate = false; }, p => { p.active = false; },
    p => p.aboutToDisappear(), p => { p.searchOpen = false; p.searchVisibilityChanged(); p.searchOpen = true; },
    p => { p.active = false; p.searchAvailabilityChanged(); p.active = true; }]) {
    const f = search(); f.nativeReady(); f.panel.searchRequested(); change(f.panel); f.timers(); f.render(); assert.deepEqual(f.focus, []);
  }
});
check('native search input defers render-time callbacks and ignores obsolete text', async () => {
  const { panel } = search();
  let cancelled = 0;
  panel.app.stopHistorySearch = () => { cancelled++; };
  panel.searchOpen = true;
  panel.searchInputChanged('first'); panel.searchInputChanged('latest');
  assert.equal(panel.query, '');
  await Promise.resolve();
  assert.equal(panel.query, 'latest');
  panel.searchInputChanged('closed editor');
  panel.searchOpen = false; panel.searchVisibilityChanged();
  panel.searchOpen = true;
  await Promise.resolve();
  assert.equal(panel.query, 'latest');
  panel.searchInputChanged('unmounted editor'); panel.aboutToDisappear();
  await Promise.resolve();
  assert.equal(cancelled, 1, 'Unmounting the search drawer cancels its pending history lookup');
  assert.equal(panel.query, 'latest');
});
const providerMethods = ['save', 'locked', 'focusField', 'focusAvailabilityChanged', 'advancedChanged', 'aboutToDisappear'];
function provider(field = 'context') { return fixture('ProviderEditorPanel', providerMethods, {
  alive: true, active: true, foreground: true, page: 'service', advanced: false, focusRequest: 0,
  app: { sharedBusy: false }, discovering: false, appearance: {}, scroller: { scrollEdge() {} },
  editor: { modelInput: '', noApiKey: false, canKeepKey: false, fieldError: name => name === field ? 'invalid' : '' }
}); }
check('provider validation waits for the expanded field render', async () => {
  const f = provider(); await f.panel.save(); f.timers(); assert.deepEqual(f.focus, []);
  f.render(); assert.deepEqual(f.focus, ['context-window']);
});
check('provider cancels collapsed, locked, covered and disposed targets', async () => {
  for (const change of [p => { p.advanced = false; }, p => { p.app.sharedBusy = true; }, p => { p.active = false; },
    p => p.aboutToDisappear(), p => { p.active = false; p.focusAvailabilityChanged(); p.active = true; }]) {
    const f = provider(); f.nativeReady(); await f.panel.save(); change(f.panel); f.timers(); f.render(); assert.deepEqual(f.focus, []);
  }
  const key = provider('key'); key.nativeReady(); await key.panel.save(); key.panel.editor.noApiKey = true;
  key.timers(); key.render(); assert.deepEqual(key.focus, []);
});
function onboarding(field = 'key') { return fixture('OnboardingProviderForm', ['focusInvalidField', 'invalidateFocus', 'aboutToDisappear'], {
  invalidField: field, focusRevision: 0, locked: false, custom: true, advanced: false, manualModel: false,
  editor: { noApiKey: false }
}); }
check('onboarding opens and renders invalid fields before requesting focus', () => {
  for (const field of ['name', 'url', 'key', 'model-id']) {
    const f = onboarding(field); f.panel.focusInvalidField();
    assert.equal(f.panel.advanced, field === 'name' || field === 'url');
    assert.equal(f.panel.manualModel, field === 'model-id');
    assert.deepEqual(f.focus, []);
    f.render(); assert.deepEqual(f.focus, ['onboarding-provider-' + field]);
  }
  for (const change of [p => { p.locked = true; }, p => p.aboutToDisappear(), p => { p.editor.noApiKey = true; },
    p => { p.invalidField = ''; p.focusInvalidField(); }, p => p.invalidateFocus()]) {
    const stale = onboarding(); stale.panel.focusInvalidField(); change(stale.panel); stale.render(); assert.deepEqual(stale.focus, []);
  }
  const absent = onboarding('context'); absent.panel.focusInvalidField(); absent.render(); assert.deepEqual(absent.focus, []);
});
function chat() { return fixture('ChatPanel', ['fork', 'openTurnEditor', 'turnBubbleAnchor', 'closeTurnEditor', 'finishTurnEditor', 'resendEdit', 'focusTurnEditor', 'showSpeechKeyboard', 'speechActive', 'selectSkill', 'focusDraftRequested', 'queuePlusAction', 'finishPlusAction',
  'queueComposerFocus', 'composerActionCurrent', 'speechAvailabilityChanged', 'focusForegroundChanged', 'afterRender'], {
  focusOwner: 0, foreground: true, speechEnabled: true, keyboardFocusRequest: 0, composerMounted: true, lifecycle: 0,
  thread: { id: 'source', messages: [{ id: 'user', role: 'user' }], archived: false, message(id) { return this.messages.find(row => row.id === id); } },
  app: { active: { id: 'source' }, draft: '', forkThread: async () => true, useSkill() {
    this.draft = '/skill:test '; this.pendingSkillFocus = { text: this.draft, caret: this.draft.length }; return true;
  } },
  appearance: {}, speech: { phase: 'idle' }, voiceMode: false, composerController: { caretPosition() {} },
  currentSkillQuery: () => ({}), skillSuggested: () => true, cancelPlusAction() {},
  endSpeech() { this.keyboardFocusRequest++; }, reading: { stop() {} }, receiveVoiceShortcut() {}, syncMessages() {}, follow() {}
}); }
check('opening and cancelling the editor leaves the original chat and draft intact', async () => {
  const f = chat();
  f.panel.app.draft = 'separate draft';
  f.panel.thread.messages[0].content = 'original';
  const requests = [];
  f.panel.app.forkThread = () => { throw Error('Editing must not fork the chat'); };
  f.panel.app.resendEditedTurn = async (thread, id, text, started) => {
    requests.push([thread, id, text]);
    started('edited');
    f.panel.thread.messages = [{ id: 'edited', role: 'user', content: text }];
  };
  f.panel.account = { signedIn: true };
  const ui = f.panel.getUIContext();
  f.panel.getUIContext = () => ({ ...ui, px2vp: x => x, getComponentUtils: () => ({
    getRectangleById: id => ({ windowOffset: { x: id === 'turn-message-bubble-edited' ? 50 : 70, y: 80 },
      size: { width: 150, height: 44 } }) }) });
  f.panel.openTurnEditor('user');
  assert.equal(f.panel.editAnchor.left, 70);
  assert.equal(f.panel.editingMessage.content, 'original'); f.panel.closeTurnEditor();
  assert.equal(f.panel.editClosing, true); assert.equal(f.panel.editingMessage.content, 'original');
  assert.equal(f.panel.editReturnAnchor.left, 70);
  f.panel.finishTurnEditor();
  assert.equal(f.panel.editingMessage, undefined); assert.equal(requests.length, 0);
  f.panel.openTurnEditor('user'); await f.panel.resendEdit('updated');
  assert.deepEqual(requests, [['source', 'user', 'updated']]);
  assert.equal(f.panel.editClosing, false, 'Wait for the replacement to be laid out before closing');
  assert.equal(f.panel.editTargetId, 'edited');
  f.render(); assert.equal(f.panel.editClosing, true);
  assert.equal(f.panel.editReturnAnchor.left, 50);
  f.panel.finishTurnEditor();
  assert.equal(f.panel.editingMessage, undefined); assert.equal(f.panel.app.draft, 'separate draft');
});
check('editing survives an unmounted message bubble', () => {
  const { panel } = chat();
  panel.thread.messages[0].content = 'keep this';
  const ui = panel.getUIContext();
  panel.getUIContext = () => ({ ...ui, getComponentUtils: () => ({ getRectangleById() { throw Error('gone'); } }) });
  panel.openTurnEditor('user');
  assert.equal(panel.editAnchor, undefined);
  assert.equal(panel.editingMessage.content, 'keep this');
  panel.closeTurnEditor();
  assert.equal(panel.editReturnAnchor, undefined);
  panel.finishTurnEditor();
  assert.equal(panel.editingMessage, undefined);
});
check('editing focuses the bubble once rendered and cancellation discards pending focus', () => {
  const normal = chat();
  normal.panel.editingMessage = normal.panel.thread.messages[0];
  normal.panel.focusTurnEditor(); assert.deepEqual(normal.focus, []);
  normal.render(); assert.deepEqual(normal.focus, ['turn-edit-input']);
  for (const change of [p => { p.editingMessage = undefined; }, p => { p.editClosing = true; }, p => { p.foreground = false; },
    p => { p.app.active = { id: 'other' }; }]) {
    const stale = chat(); stale.panel.editingMessage = stale.panel.thread.messages[0];
    stale.panel.focusTurnEditor(); change(stale.panel); stale.render(); assert.deepEqual(stale.focus, []);
  }
});
check('editor springs only after measuring and cancellation reverses an opening spring', () => {
  const animations = [], events = [];
  const f = fixture('TurnEditor', ['openWhenMeasured', 'closingChanged', 'move', 'aboutToDisappear'], {
    widthVp: 0, cardHeight: 0, mounted: true, motionRevision: 0, closing: false, measured: false, expanded: false,
    appearance: { effectStrength: 1 }, onLift: () => events.push('lift'), onOpened: () => events.push('open'),
    onClosed: () => events.push('close')
  });
  const ui = f.panel.getUIContext();
  f.panel.getUIContext = () => ({ ...ui, animateTo(options, update) { animations.push(options); update(); } });
  f.panel.openWhenMeasured(); assert.equal(f.frames.length, 0);
  f.panel.widthVp = 400; f.panel.cardHeight = 130; f.panel.openWhenMeasured(); f.panel.openWhenMeasured();
  assert.equal(f.frames.length, 1); assert.deepEqual(events, []);
  f.render(); assert.equal(f.panel.expanded, true); assert.deepEqual(events, ['lift']);
  f.panel.closing = true; f.panel.closingChanged();
  f.render();
  assert.equal(f.panel.expanded, false); assert.equal(animations.length, 2);
  animations[0].onFinish(); assert.deepEqual(events, ['lift']);
  animations[1].onFinish(); assert.deepEqual(events, ['lift', 'close']);
});
check('explicit fork rejects completion after leaving the chat', async () => {
  const f = chat(); let release;
  f.panel.app.forkThread = () => new Promise(resolve => { release = resolve; });
  const work = f.panel.fork('answer'); f.panel.speechEnabled = false; f.panel.speechAvailabilityChanged();
  f.panel.speechEnabled = true; f.nativeReady(); release(true); await work; f.render(); assert.deepEqual(f.focus, []);
});
check('composer and Skill focus reject covered/background/overlay targets', () => {
  for (const method of ['showSpeechKeyboard', 'selectSkill']) {
    for (const change of [p => { p.speechEnabled = false; }, p => { p.foreground = false; },
      ...['showPlus', 'showPlusMenu', 'showDrawing', 'previewing', 'showContext', 'showQueue', 'showSummary',
        'showMemoryDraft', 'showModelMenu', 'showToolApprovalMode'].map(key => p => { p[key] = true; })]) {
      const f = chat(); f.panel[method]('test'); change(f.panel); f.render(); assert.deepEqual(f.focus, []);
    }
  }
});
check('tablet menu action cannot run after a thread switch or navigation', () => {
  for (const change of [p => { p.thread.id = 'other'; }, p => { p.speechEnabled = false; p.speechAvailabilityChanged(); }]) {
    const f = chat(); let calls = 0;
    f.panel.queuePlusAction(() => calls++); change(f.panel); f.timers(); f.panel.finishPlusAction();
    assert.equal(calls, 0);
  }
});
check('native route visibility is wired to the retained service editor', () => {
  const { debugArtifact } = require('./debug-artifact.cjs');
  function parse(file) {
    const built = debugArtifact(file);
    return ts.createSourceFile(built, fs.readFileSync(built, 'utf8'), ts.ScriptTarget.Latest, true);
  }
  const page = parse('pages/Index'), wrapper = parse('views/SettingsDestination');
  const state = { providerEditorActive: false }, destination = {}, native = {};
  function bind(code, receiver) {
    return vm.runInNewContext(`(function() { return (${code}); }).call(receiver)`, { receiver });
  }
  function findProvider(node) {
    if (ts.isNewExpression(node) && node.expression.getText(page) === 'SettingsDestination') {
      const props = node.arguments[1];
      if (props.getText(page).includes('providerEditorActive')) {
        for (const prop of props.properties) {
          const key = prop.name.getText(page);
          if (key === 'onWillShow' || key === 'onWillHide') destination[key] = bind(prop.initializer.getText(page), state);
        }
        assert.match(props.getText(page), /active: this\.providerEditorActive/);
      }
    }
    ts.forEachChild(node, findProvider);
  }
  function findNative(node) {
    if (ts.isCallExpression(node) && ['NavDestination.onWillShow', 'NavDestination.onWillHide'].includes(node.expression.getText(wrapper))) {
      native[node.expression.name.text] = bind(node.arguments[0].getText(wrapper), destination);
    }
    ts.forEachChild(node, findNative);
  }
  findProvider(page);
  findNative(wrapper);
  for (const [event, expected] of [['onWillShow', true], ['onWillHide', false], ['onWillShow', true]]) {
    assert.ok(destination[event] && native[event], 'Missing provider lifecycle event ' + event);
    native[event]();
    assert.equal(state.providerEditorActive, expected);
  }
  // Sidebar visibility across destinations is covered behaviorally by
  // test-history-drawer: the persistent tablet list stays active on Settings.
});
(async () => { for (const item of checks) { try { await item.action(); console.log('PASS ' + item.name); }
  catch (error) { console.error('FAIL ' + item.name + ': ' + error.message); process.exitCode = 1; } } })();
