// Build first. Replay the real reference-button handler while native dismissal is still pending.
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm'), assert = require('node:assert/strict');
const root = path.resolve(__dirname, '..');
const studio = process.env.DEVECO_STUDIO_HOME || path.join(process.env.ProgramFiles, 'Huawei/DevEco Studio');
const ts = require(path.join(studio, 'sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'));
const source = path.join(root, 'entry/src/main/ets/views/ChatPanel.ets');
const built = path.join(root, 'entry/build/default/cache/default/default@CompileArkTS/esmodule/debug/entry/src/main/ets/views/ChatPanel.ts');
assert.ok(fs.statSync(built).mtimeMs >= fs.statSync(source).mtimeMs, 'Rebuild ChatPanel');
const tree = ts.createSourceFile(built, fs.readFileSync(built, 'utf8'), ts.ScriptTarget.Latest, true);
const cls = tree.statements.find(n => ts.isClassDeclaration(n) && n.name.text === 'ChatPanel');
const names = ['queuePlusAction', 'finishPlusAction', 'cancelPlusAction', 'canAttach', 'endSpeech',
  'addThreadReference', 'showSpeechKeyboard', 'queueComposerFocus', 'composerActionCurrent', 'speechActive',
  'attachmentCellWidth', 'attachmentDetail', 'desktopAttachments', 'regularAttachments',
  'runChatShortcut', 'shortcutAvailable', 'chatShortcutsAvailable', 'voiceOverlayVisible', 'removeAttachment', 'attachmentPopupMotion', 'floatingAttachmentMotion',
  'aboutToDisappear', 'speechAvailabilityChanged', 'speechThreadChanged', 'focusForegroundChanged', 'afterRender'];
const methods = cls.members.filter(n => names.includes(n.name?.getText(tree)));
function find(node, predicate) {
  if (predicate(node)) return node;
  return ts.forEachChild(node, child => find(child, predicate));
}
const tile = cls.members.find(n => n.name?.getText(tree) === 'plusTile');
assert.ok(find(tile, n => ts.isCallExpression(n) && n.expression.getText(tree) === 'Column.onClick' &&
  n.arguments[0]?.getText(tree) === 'action'), 'The sheet tile must bind its action');
const click = find(cls, n => ts.isCallExpression(n) && n.expression.getText(tree) === 'this.plusTile.bind(this)' &&
  n.arguments[3]?.text === 'add-thread-reference')?.arguments.at(-1);
assert.ok(click && ts.isArrowFunction(click), 'Locate the emitted reference sheet action');
const menuClick = find(cls, n => ts.isCallExpression(n) && n.expression.getText(tree) === 'this.plusMenuRow.bind(this)' &&
  n.arguments[2]?.getText(tree) === "'plus-menu-reference'").arguments.at(-1);
assert.ok(menuClick && ts.isArrowFunction(menuClick), 'Locate the emitted reference menu action');
const plusMenu = cls.members.find(n => n.name?.getText(tree) === 'plusMenu');
const menuClosed = find(plusMenu, n => ts.isCallExpression(n) && n.expression.getText(tree) === 'Scroll.onDisAppear')?.arguments[0];
assert.ok(menuClosed, 'The menu must dispatch from native disappearance');
const sheet = find(cls, n => ts.isCallExpression(n) && n.expression.getText(tree).endsWith('.bindSheet') &&
  n.arguments[0]?.getText(tree).includes('this.showPlus')).arguments[2];
function fixture() {
  const timers = [], frames = [], focus = [], logs = [], exports = {};
  const node = () => new Proxy({}, { get: () => () => {} });
  const ForEach = node();
  let dismissed = false;
  const helpers = tree.statements.filter(n => ts.isClassDeclaration(n) && n.name.text === 'ChatLayoutFrame');
  vm.runInNewContext(ts.transpileModule(helpers.map(n => n.getText(tree)).join('\n') +
    `class Panel { ${methods.map(n => n.getText(tree)).join('\n')} }
     exports.Panel = Panel; exports.click = function() { return (${click.getText(tree)})(); };
     exports.menuClick = function() { return (${menuClick.getText(tree)})(); };
     exports.menuClosed = function() { return (${menuClosed.getText(tree)})(); };
     exports.options = function() { return (${sheet.getText(tree)}); };`,
    { compilerOptions: { target: ts.ScriptTarget.ES2021 } }).outputText,
    { exports, FrameCallback: class {}, setTimeout: fn => timers.push(fn), clearTimeout() {},
      Diagnostics: { acceptsLog: () => true, log: (...args) => logs.push(args) },
      fileSize: n => n + ' B', MAX_MESSAGE_ATTACHMENTS: 10, Scroll: node(), Flex: node(), ForEach, If: node(),
      Space: {}, EdgeEffect: {}, BarState: {}, ScrollSnapAlign: {}, LengthMetrics: { vp: x => x }, FlexWrap: {},
      TransitionEffect: { IDENTITY: 'still', OPACITY: { animation: args => args } }, Motion: { fast: 160 },
      Radius: { sheet: {} }, SheetSize: {}, Placement: {}, BlurStyle: {}, referenceQuery: text => text.includes('@') ? '' : undefined });
  const panel = Object.assign(new exports.Panel(), { speechEnabled: true, foreground: true, focusOwner: 0, keyboardFocusRequest: 0,
    composerMounted: true, lifecycle: 0, composerSelectionStart: -1, composerSelectionEnd: -1,
    thread: { id: 'chat', archived: false }, activeThreadId: 'chat', speechThreadId: 'chat', speech: { phase: 'idle', cancel() {} },
    app: { active: { id: 'chat' }, draft: '', busy: false, saveError: '', setDraft(text) { this.draft = text; } },
    showPlus: true, showPlusMenu: false, voiceMode: false, importing: false,
    composerController: { caretPosition() {} },
    cancelAttachmentDrop() {}, setScrollActivity() {}, viewport: { dispose() {} },
    reading: { stop() {} }, receiveVoiceShortcut() {},
    getUIContext: () => ({ postFrameCallback: frame => frames.push(frame), getFocusController: () => ({
      clearFocus() {},
      requestFocus(id) {
        assert.ok(dismissed, '150003: composer unavailable while the native overlay is dismissing');
        assert.ok(!panel.voiceMode && !panel.speechActive() && !panel.thread.archived, '150003: composer hidden or disabled');
        focus.push(id);
      }
    }) }) });
  const options = exports.options.call(panel);
  return { panel, focus, logs, ForEach, frames, click: () => exports.click.call(panel), menuClick: () => exports.menuClick.call(panel),
    advanceTime() { timers.splice(0).forEach(fn => fn()); },
    dismiss() { dismissed = true; options.onDisappear?.(); },
    dismissMenu() { dismissed = true; exports.menuClosed.call(panel); },
    render() { frames.splice(0).forEach(frame => frame.onIdle()); } };
}
{
  const f = fixture(); f.click(); f.advanceTime();
  assert.deepEqual(f.focus, [], 'Elapsed time does not imply native dismissal');
  assert.equal(f.panel.app.draft, '', 'Do not mutate a draft before dismissal');
  f.dismiss(); assert.deepEqual(f.focus, [], 'Wait for the editor render after dismissal');
  f.render(); assert.deepEqual(f.focus, ['composer']); assert.equal(f.panel.app.draft, '@');
  f.dismiss(); f.render(); assert.equal(f.focus.length, 1, 'Consume the action once');
  for (const cancel of [p => p.aboutToDisappear(), p => { p.speechEnabled = false; p.speechAvailabilityChanged(); },
    p => { p.foreground = false; p.focusForegroundChanged(); p.foreground = true; },
    p => { p.thread = { id: 'other' }; p.app.active = p.thread; p.activeThreadId = 'other'; p.speechThreadChanged(); }]) {
    const stale = fixture(); stale.click(); cancel(stale.panel); stale.dismiss(); stale.advanceTime(); stale.render();
    assert.equal(stale.panel.app.draft, ''); assert.deepEqual(stale.focus, []);
  }
  const voice = fixture(); voice.panel.voiceMode = true; voice.click(); voice.dismiss(); voice.render();
  assert.equal(voice.panel.voiceMode, false); assert.deepEqual(voice.focus, ['composer']);
  const disposedFrame = fixture(); disposedFrame.click(); disposedFrame.dismiss(); disposedFrame.panel.aboutToDisappear(); disposedFrame.render();
  assert.deepEqual(disposedFrame.focus, [], 'Disposal also invalidates already-posted focus work');
  for (const invalidate of [p => { p.thread.archived = true; }, p => { p.app.busy = true; },
    p => { p.app.saveError = 'disk full'; }, p => { p.showPlus = true; }]) {
    const stale = fixture(); stale.click(); invalidate(stale.panel); stale.dismiss(); stale.render();
    assert.equal(stale.panel.app.draft, ''); assert.deepEqual(stale.focus, []);
  }
  const passive = fixture(); passive.dismiss(); passive.render(); assert.deepEqual(passive.focus, []);
  const picker = fixture(); let calls = 0;
  picker.panel.queuePlusAction(() => calls++); picker.advanceTime(); assert.equal(calls, 0);
  picker.dismiss(); picker.dismiss(); assert.equal(calls, 1, 'System picker actions use the same dismissal boundary');
  const broken = fixture(), failure = new Error('action failed');
  broken.panel.queuePlusAction(() => { throw failure; }); assert.throws(() => broken.dismiss(), error => error === failure);
  broken.dismiss();
  assert.ok(f.logs.some(log => log[2] === 'sheet_action_queued'));
  assert.ok(f.logs.some(log => log[2] === 'sheet_action_dispatched'));
  console.log('PASS sheet: actual reference handler waits for dismissal/render and cancels stale actions');
  const menu = fixture(); menu.panel.showPlus = false; menu.panel.voiceMode = true; menu.panel.showPlusMenu = true;
  menu.menuClick(); menu.advanceTime();
  assert.equal(menu.panel.app.draft, '', 'No timer may start the action while the popup owns focus');
  menu.dismissMenu(); menu.dismissMenu();
  assert.deepEqual(menu.focus, []); menu.render();
  assert.equal(menu.panel.voiceMode, false); assert.equal(menu.panel.app.draft, '@'); assert.deepEqual(menu.focus, ['composer']);
  console.log('PASS tablet reference action restores the hidden voice-mode editor before requesting focus');
  const interrupted = fixture();
  interrupted.panel.showPlus = false; interrupted.panel.showPlusMenu = true;
  interrupted.menuClick(); interrupted.panel.showPlusMenu = true; interrupted.dismissMenu();
  assert.equal(interrupted.panel.app.draft, '');
  assert.deepEqual(interrupted.focus, []);
  console.log('PASS reopening the menu cancels pending actions from its previous instance');
  const desktop = fixture(), shortcuts = [];
  const surface = desktop.panel;
  Object.assign(surface, { desktop: true, shortcutsEnabled: true, showPlus: false, showPlusMenu: true,
    attach: type => shortcuts.push(type), onFiles: () => shortcuts.push('workspace') });
  surface.thread.attachments = [];
  surface.runChatShortcut('focus'); surface.runChatShortcut('find');
  surface.runChatShortcut('attach'); assert.deepEqual(shortcuts, []);
  desktop.dismissMenu(); assert.deepEqual(shortcuts, ['file']);
  surface.showPlusMenu = true; surface.runChatShortcut('workspace'); assert.equal(surface.showPlusMenu, false);
  assert.deepEqual(shortcuts, ['file', 'workspace']);
  surface.showPlusMenu = true; surface.shortcutsCovered = true; surface.runChatShortcut('workspace');
  assert.equal(shortcuts.length, 2);
  console.log('PASS only the two shortcuts advertised by the desktop add menu work while it owns the chat');
}

(async () => {
  const { panel, ForEach } = fixture();
  panel.appearance = { effectStrength: 0 };
  assert.equal(panel.attachmentPopupMotion(), 'still');
  assert.equal(panel.floatingAttachmentMotion(3), 'still');
  panel.appearance.effectStrength = 0.35;
  assert.equal(panel.attachmentPopupMotion().duration, 160);
  assert.equal(panel.floatingAttachmentMotion(0), 'still');
  panel.panelWidth = 360; assert.equal(panel.attachmentCellWidth(), '100%');
  panel.panelWidth = 490; assert.match(panel.attachmentCellWidth(), /50%/);
  panel.panelWidth = 700; assert.match(panel.attachmentCellWidth(), /33.33%/);
  const annotation = { id: 'note', browserAnnotation: {} };
  const first = { id: 'file', size: 51 }, second = { id: 'other-file', size: 24 };
  panel.panelWidth = 360;
  panel.thread.attachments = [first, annotation, second];
  let update, rendered;
  panel.observeComponentCreation2 = (fn, widget) => { if (widget === ForEach) update = fn; };
  panel.forEachUpdateFunction = (_, items, render, key) => {
    rendered = [];
    for (const [i, item] of items.entries()) { rendered.push(key(item, i)); render(item, i); }
  };
  panel.desktopAttachment = () => {};
  panel.desktopAttachments(panel.regularAttachments());
  update(1, true); assert.deepEqual(rendered, ['file', 'other-file']);
  assert.match(panel.attachmentDetail(second), /2 \/ 2/);
  panel.thread.attachments = [annotation, second];
  update(1, false); assert.deepEqual(rendered, ['other-file']);
  assert.equal(panel.attachmentDetail(second), '24 B');
  panel.thread = { id: 'next-chat', attachments: [{ id: 'third' }] };
  update(1, false); assert.deepEqual(rendered, ['third']);
  console.log('PASS the retained desktop list reads live attachments across deletions and conversation changes');
  panel.thread = { id: 'chat', attachments: [first, annotation] };
  panel.showAttachments = true;
  const writes = [];
  panel.app.setAttachments = async files => { writes.push(files.map(item => item.id)); return true; };
  assert.equal(panel.regularAttachments().length, 1);
  panel.app.busy = true; await panel.removeAttachment('file'); assert.equal(writes.length, 0);
  panel.app.busy = false; await panel.removeAttachment('file');
  assert.deepEqual(writes, [['note']]);
  assert.equal(panel.showAttachments, false, 'A web annotation has its own strip and cannot keep an empty folder open');
  console.log('PASS desktop attachment density, touch popup motion and independent removal of the last plain file');
})().catch(error => { console.error(error); process.exitCode = 1; });
