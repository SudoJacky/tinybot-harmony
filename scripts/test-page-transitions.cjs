// Build first. Exercise the emitted presence lifecycle, including interrupted and zero-duration animation.
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm'), assert = require('node:assert/strict');
const { debugArtifact } = require('./debug-artifact.cjs');
const root = path.resolve(__dirname, '..');
const { ts, compileModule } = require('./arkts-test.cjs');
function probe(file, name, methods, globals = {}, extra = []) {
  const built = debugArtifact(file);
  const tree = ts.createSourceFile(built, fs.readFileSync(built, 'utf8'), ts.ScriptTarget.Latest, true);
  const classes = tree.statements.filter(ts.isClassDeclaration), cls = classes.find(n => n.name.text === name);
  const selected = cls.members.filter(n => methods.includes(n.name?.getText(tree)));
  assert.equal(selected.length, methods.length);
  const exports = {};
  vm.runInNewContext(compileModule(classes.filter(n => extra.includes(n.name.text)).map(n => n.getText(tree)).join('\n') +
    'class Probe {' + selected.map(n => n.getText(tree)).join('\n') + '} exports.Probe = Probe;'), { exports, ...globals });
  return exports.Probe;
}
const timing = { desktop: 120, enter: 'enter' };
let strength = 0;
const Transition = probe('common/Theme', 'Motion', ['swap', 'rise', 'pop'], {
  Motion: timing, Curve: { Linear: 'linear' }, TransitionEffect: { IDENTITY: 'identity' },
  currentAppearanceStyle: () => ({ effectStrength: strength })
});
assert.equal(Transition.rise(), 'identity');
assert.equal(Transition.pop(), 'identity');
for (const [level, desktop, expected] of [[1, true, 120], [1, false, 180], [0.35, false, 120], [0, false, 0]]) {
  const shifts = [];
  let duration = 0;
  Transition.swap({ keyframeAnimateTo(_options, frames) {
    duration = frames.at(-1).duration;
    for (const entry of frames) entry.event();
  } }, level, desktop, value => shifts.push(value));
  assert.equal(duration, expected);
  assert.deepEqual(shifts, level === 0 ? [0] : [level, 0]);
}
// The same transition drives the overview, nested settings and system Back.
const operation = { PUSH: 1, POP: 2, REPLACE: 3 };
function destination(root = false, level = 1, desktop = false, names = ['settings', 'settings-detail']) {
  const Destination = probe('views/SettingsDestination', 'SettingsDestination', ['motion', 'back'], {
    NavigationOperation: operation, IS_PC: desktop, Motion: { desktop: 120, medium: 220 },
    Curve: { EaseOut: 'out', FastOutSlowIn: 'slide' }
  });
  return Object.assign(new Destination(), { root, depth: 0, slide: 0, fade: 0, appearance: { effectStrength: level },
    paths: { getAllPathName: () => names, pop: () => names.pop() }, onBack: () => false });
}
for (const root of [true, false]) {
  const parent = destination(root), child = destination();
  const [sink] = parent.motion(operation.PUSH, false);
  const [cover] = child.motion(operation.PUSH, true);
  assert.deepEqual([parent.depth, child.slide], [0, 1]);
  assert.ok(cover.delay > 0 && cover.delay < sink.duration, 'The page starts to recede before the child covers it');
  sink.event(); cover.event();
  assert.deepEqual([parent.depth, child.slide], [1, 0]);
  const [leave] = child.motion(operation.POP, false);
  const [rise] = parent.motion(operation.POP, true);
  assert.deepEqual([parent.depth, child.slide], [1, 0]);
  assert.ok(rise.delay > 0 && rise.delay < leave.duration);
  leave.event(); rise.event();
  assert.deepEqual([parent.depth, child.slide], [0, 1]);
}
const replacement = destination();
const [replace] = replacement.motion(operation.REPLACE, true);
assert.equal(replacement.slide, 1);
replace.event();
assert.equal(replacement.slide, 0);
assert.equal(destination(true).motion(operation.PUSH, true), undefined);
assert.equal(destination(true).motion(operation.POP, false), undefined);
assert.equal(destination(false, 1, false, ['skills']).motion(operation.PUSH, true), undefined);
assert.equal(destination(false, 0).motion(operation.PUSH, true), undefined);
for (const [level, desktop] of [[0.35, false], [1, true]]) {
  const child = destination(false, level, desktop), parent = destination(true, level, desktop);
  const [appear] = child.motion(operation.PUSH, true);
  assert.deepEqual([child.fade, child.slide, appear.duration], [1, 0, 120]);
  appear.event();
  assert.equal(child.fade, 0);
  parent.motion(operation.PUSH, false)[0].event();
  assert.deepEqual([parent.depth, parent.fade], [0, 0]);
  child.motion(operation.POP, false)[0].event();
  assert.deepEqual([child.fade, child.slide], [1, 0]);
}
const guarded = destination();
guarded.onBack = () => true;
guarded.back();
assert.equal(guarded.paths.getAllPathName().length, 2, 'A pending discard confirmation must consume Back');
guarded.onBack = () => false;
guarded.back();
assert.deepEqual(guarded.paths.getAllPathName(), ['settings']);
console.log('PASS settings depth, nested navigation, reduced motion and Back guards');

const Nav = probe('pages/Index', 'Index', ['navigationMotionChanged', 'settingsSectionChanged'], { Motion: Transition });
const disabled = [], changes = [];
const nav = Object.assign(new Nav(), { paths: { disableAnimation: value => disabled.push(value) },
  getUIContext: () => ({ keyframeAnimateTo(_options, frames) { changes.push(frames.at(-1).duration); } }),
  desktop: true, settingsActive: true, appearance: { effectStrength: 0 } });
nav.navigationMotionChanged();
nav.appearance.effectStrength = 1; nav.navigationMotionChanged();
assert.deepEqual(disabled, [true, false]);
nav.settingsSectionChanged();
nav.settingsSearchOpen = true; nav.settingsSectionChanged();
nav.settingsSearchOpen = false; nav.desktop = false; nav.settingsSectionChanged();
assert.deepEqual(changes, [120], 'Touch swipes and hidden settings cannot trigger desktop content motion');
console.log('PASS navigation observes live effect changes and limits replacement motion to visible content');

const screenExports = {};
let displayId = 7;
const displays = new Map([[7, { width: 1019, height: 1360, xDPI: 200, yDPI: 200 }]]);
const fallbackScreen = { width: 1440, height: 1920, xDPI: 200, yDPI: 200 };
const warnings = [];
const screenSource = path.join(root, 'entry/src/main/ets/common/FullscreenTransition.ets');
vm.runInNewContext(compileModule(fs.readFileSync(screenSource, 'utf8')), { exports: screenExports, require(name) {
  if (name === '../model/Diagnostics') { return { Diagnostics: { log: (...args) => warnings.push(args) } }; }
  assert.equal(name, '@kit.ArkUI');
  return { display: { getDisplayByIdSync(id) {
    if (!displays.has(id)) { throw new Error('Display disconnected'); }
    return displays.get(id);
  }, getDefaultDisplaySync: () => fallbackScreen }, window: { findWindow(name) {
    assert.equal(name, 'main');
    return { getWindowProperties: () => ({ displayId, windowRect: { width: 1000, height: 1800 } }) };
  } } };
} }, { filename: screenSource });
const { fullscreenTransitionDuration, previewFullscreenMotion } = screenExports;
const ui = { getWindowName: () => 'main' };

const Page = probe('common/AnimatedPage', 'AnimatedPage',
  ['aboutToAppear', 'aboutToDisappear', 'retentionChanged', 'visibilityChanged', 'animate'],
  { FrameCallback: class {}, IS_PC: false, Motion: { desktop: 120, medium: 220, fast: 160, enter: 'enter', standard: 'exit' },
    Curve: { EaseInOut: 'ease-in-out' }, fullscreenTransitionDuration }, ['PageEnterFrame']);
function fixture(retained = false, immediate = false, fullScreen = false) {
  const frames = [], animations = [], presence = [];
  const page = Object.assign(new Page(), { visible: false, retained, fullScreen, renderContent: false, present: false, progress: 0, generation: 0,
    appearance: { effectStrength: 1 },
    onPresenceChanged: value => presence.push(value),
    getUIContext: () => ({ ...ui, postFrameCallback: frame => frames.push(frame), animateTo(options, update) {
      update(); animations.push(options); if (immediate) options.onFinish();
    } }) });
  page.aboutToAppear();
  return { page, frames, animations, presence, show() { page.visible = true; page.visibilityChanged(); },
    hide() { page.visible = false; page.visibilityChanged(); } };
}
for (const retained of [true, false]) {
  const quiet = fixture(retained, false, true);
  quiet.page.appearance.effectStrength = 0;
  quiet.show();
  assert.equal(quiet.page.progress, 1);
  assert.equal(quiet.page.renderContent, true);
  assert.deepEqual(quiet.presence, [], 'Disabled animations still cannot write into a rendering parent');
  quiet.hide(); quiet.show();
  quiet.frames.splice(0).forEach(frame => frame.onIdle());
  assert.deepEqual(quiet.presence, [true]);
  quiet.hide(); assert.equal(quiet.page.present, false); assert.equal(quiet.page.progress, 0);
  assert.equal(quiet.page.renderContent, retained);
  quiet.frames.shift().onIdle(); assert.deepEqual(quiet.presence, [true, false]);
  assert.equal(quiet.animations.length, 0);
}
const gentle = fixture();
gentle.page.appearance.effectStrength = 0.35;
gentle.show(); gentle.frames.shift().onIdle();
assert.equal(gentle.animations.at(-1).duration, 120);
console.log('PASS reduced-motion panes snap without hidden animations, stale callbacks or discarded editors');
const f = fixture(); assert.equal(f.page.renderContent, false);
f.show(); assert.equal(f.page.renderContent, true); assert.equal(f.page.present, true); assert.equal(f.page.progress, 0);
assert.deepEqual(f.presence, [], 'A prop watch cannot write to the rendering parent');
assert.equal(f.animations.length, 0, 'A new page must paint its initial pose before entering');
f.frames.shift().onIdle(); assert.equal(f.page.progress, 1); assert.equal(f.animations.at(-1).duration, 220);
f.hide(); assert.equal(f.page.progress, 0); assert.equal(f.animations.at(-1).duration, 160);
assert.equal(f.page.renderContent, true); assert.equal(f.page.present, true, 'Outgoing page remains visible during exit');
f.animations.at(-1).onFinish(); assert.equal(f.page.renderContent, false); assert.equal(f.page.present, false);
assert.deepEqual(f.presence, [true, false]);
const reversed = fixture();
reversed.show(); reversed.hide(); reversed.show();
reversed.frames.shift().onIdle();
assert.deepEqual(reversed.presence, [], 'A superseded entrance cannot publish presence');
reversed.frames.shift().onIdle();
assert.deepEqual(reversed.presence, [true], 'Reversing an exit before first paint still reports the active page');
console.log('PASS actual enter/exit lifecycle paints an initial frame and defers outgoing disposal');

for (const [width, height, duration] of [[1019, 1360, 220], [1020, 1360, 270], [1440, 1920, 270], [1441, 1920, 320]]) {
  displays.set(7, { width, height, xDPI: 200, yDPI: 200 });
  const full = fixture(true, false, true);
  full.show(); full.frames.shift().onIdle();
  assert.equal(full.animations.at(-1).duration, duration);
  full.hide();
  assert.equal(full.animations.at(-1).duration, duration);
  assert.equal(full.animations.at(-1).curve, 'ease-in-out');
  assert.equal(full.page.present, true);
  full.animations.at(-1).onFinish();
  assert.equal(full.page.present, false);
  assert.equal(full.page.renderContent, true, 'The hidden Web host stays mounted');
}
displayId = undefined;
assert.equal(fullscreenTransitionDuration(ui), 270);
displayId = 8;
assert.equal(fullscreenTransitionDuration(ui), 320, 'Unplugged displays use the longest duration');
displays.set(8, { width: 500, height: 500, xDPI: 0, yDPI: 100 });
assert.equal(fullscreenTransitionDuration(ui), 320, 'Missing physical density uses the longest duration');
assert.deepEqual(warnings.map(args => args.slice(0, 3)), Array.from({ length: 2 }, () => ['warn', 'navigation', 'transition_screen_failed']));
console.log('PASS full-screen entry and exit use the current display diagonal and report unavailable metrics');

displayId = 7;
displays.set(7, { width: 1019, height: 1360, xDPI: 200, yDPI: 200 });
const previewUi = { ...ui, px2vp: px => px / 2, getComponentUtils: () => ({ getRectangleById(id) {
  if (id === 'message-list') { return { windowOffset: { x: 0, y: 100 }, size: { width: 1000, height: 1200 } }; }
  assert.equal(id, 'preview-card');
  return { windowOffset: { x: 80, y: 540 }, size: { width: 640, height: 1200 } };
} }) };
const preview = previewFullscreenMotion(previewUi, 'preview-card', true);
assert.equal(preview.duration, 220);
assert.equal(preview.x, -50); assert.equal(preview.y, 10);
assert.equal(preview.scale, 0.72);
assert.equal(previewFullscreenMotion({}, 'preview-card', false), undefined);
console.log('PASS preview cover scales proportionally around the visible card and supports instant transitions');

const interrupted = fixture(); interrupted.show(); interrupted.frames.shift().onIdle(); interrupted.hide();
const staleExit = interrupted.animations.at(-1);
interrupted.show(); staleExit.onFinish();
assert.equal(interrupted.page.present, true); assert.equal(interrupted.page.renderContent, true);
assert.equal(interrupted.page.progress, 1);
interrupted.hide(); interrupted.animations.at(-1).onFinish(); assert.equal(interrupted.page.renderContent, false);
const early = fixture(); early.show(); const staleFrame = early.frames.shift(); early.hide(); staleFrame.onIdle();
assert.equal(early.animations.length, 1, 'A closed page cannot be reopened by its old post-frame callback');
early.animations[0].onFinish(); assert.equal(early.page.present, false);
console.log('PASS rapid close/reopen and close-before-first-frame do not blank or resurrect a page');

const kept = fixture(true); assert.equal(kept.page.renderContent, true);
kept.show(); kept.frames.shift().onIdle(); kept.hide(); kept.animations.at(-1).onFinish();
assert.equal(kept.page.renderContent, true); assert.equal(kept.page.present, false);
kept.page.retained = false; kept.page.retentionChanged(); assert.equal(kept.page.renderContent, false);
const disposed = fixture(); disposed.show(); disposed.page.aboutToDisappear(); disposed.frames.shift().onIdle();
assert.equal(disposed.animations.length, 0, 'Disposal cancels queued entry work');
const zero = fixture(false, true); zero.show(); zero.frames.shift().onIdle(); zero.hide();
assert.equal(zero.page.present, false); assert.equal(zero.page.renderContent, false);
console.log('PASS hidden retained editors/Web hosts survive, disposed callbacks are inert, synchronous completion releases correctly');

const Browser = probe('pages/Index', 'Index', ['currentDetailTab', 'closeBrowser', 'browserPresenceChanged', 'revealBrowserTab', 'openDetailTab',
  'removeDetailTab', 'sideChatForTab', 'hasDetailTabs', 'detailTabOrder', 'hasPreview', 'setDetailPane', 'compactDetailLauncher', 'hideBrowserTab', 'saveDetailSelection'],
  { ...require('./session-fixture.cjs').load('model/DetailTabOrder'), Motion: { medium: 220, fast: 160 } });
const calls = [];
const browser = Object.assign(new Browser(), { browserPresent: true, browserClosing: false,
  appearance: { effectStrength: 1 },
  detailTabs: ['browser'], activeDetailTab: 'browser', detailPaneOpen: true, detailReveal: 1,
  detailClosing: false, detailClosingLauncher: false, detailAnim: 0,
  browser: { open: true, takeOver: () => calls.push('pause'), close() { this.open = false; calls.push('close'); } },
  offerAnnouncement() {}, setDrawer() {},
  getUIContext: () => ({ getFocusController: () => ({ clearFocus() {} }),
    animateTo(_options, update) { update(); if (_options.onFinish) { _options.onFinish(); } } }) });
browser.closeBrowser(); assert.deepEqual(calls, ['pause']); assert.equal(browser.detailTabs.includes('browser'), false);
browser.browserPresenceChanged(false); assert.deepEqual(calls, ['pause', 'close']);
browser.browser.open = true; browser.revealBrowserTab(); browser.browserPresenceChanged(true);
browser.closeBrowser(); browser.revealBrowserTab(); browser.browserPresenceChanged(false);
assert.deepEqual(calls, ['pause', 'close', 'pause'], 'Reopening cancels a pending close');
console.log('PASS browser pauses immediately, closes after exit, and keeps a reopened session alive');

browser.browser.open = false; browser.browserPresenceChanged(false);
assert.equal(browser.detailTabs.includes('browser'), false, 'Agent/policy closure also releases the visible inspector');
console.log('PASS external browser closure cannot leave an empty inspector reserved');

Object.assign(browser, { largeScreen: true, windowWidth: 1400, browserPresent: true,
  detailTabs: ['browser'], detailPaneOpen: true, activeDetailTab: 'browser' });
browser.browser.open = true;
browser.hideBrowserTab();
assert.equal(browser.compactDetailLauncher(), false, 'A maximized tab cannot shrink to a floating card while exiting');
browser.browserPresenceChanged(false);
assert.equal(browser.compactDetailLauncher(), true, 'The compact launcher is available again after exit');
assert.equal(browser.browser.open, true);
assert.deepEqual(calls, ['pause', 'close', 'pause'], 'Collapse does not close the browser session');
console.log('PASS a wide browser keeps its geometry through collapse without closing the session');

Object.assign(browser, { detailTabs: ['files', 'browser'], activeDetailTab: 'files', detailPaneOpen: true, workspaceOpen: true });
let inactiveBlurs = 0;
browser.getUIContext = () => ({ getFocusController: () => ({ clearFocus() { inactiveBlurs++; } }) });
browser.closeBrowser();
assert.equal(inactiveBlurs, 0, 'A background close must not blur the active editor');
assert.equal(browser.browser.open, false, 'Closing an inactive browser cannot wait for another exit callback');
assert.equal(browser.detailTabs.includes('browser'), false);
assert.equal(browser.detailPaneOpen, true);
assert.equal(browser.activeDetailTab, 'files');
browser.browserPresenceChanged(false);
assert.deepEqual(calls.slice(3), ['pause', 'close'], 'No second close is issued');
console.log('PASS closing the inactive browser tab releases the session and leaves the selected file editor open');
