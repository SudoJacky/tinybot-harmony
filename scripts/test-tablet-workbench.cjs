// Build first: exercise production window callbacks and emitted editor/preview handlers.
const { loadBuilders } = require('./debug-artifact.cjs');
const { load, Fixture } = require('./session-fixture.cjs');
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm'), assert = require('node:assert/strict');
const root = path.resolve(__dirname, '..');
const { ts, compileModule, compileScript } = require('./arkts-test.cjs');
function sourceModule(file, globals = {}) {
  const exports = {};
  vm.runInNewContext(compileModule(fs.readFileSync(path.join(root, file), 'utf8')), { exports, ...globals });
  return exports;
}
const { DetailTabOrder } = sourceModule('entry/src/main/ets/model/DetailTabOrder.ets');
const { WorkbenchLayout } = sourceModule('entry/src/main/ets/model/WorkbenchLayout.ets');
const { iconPath } = sourceModule('entry/src/main/ets/common/IconArtwork.ets');
const HoverEffect = { None: 'none', Highlight: 'highlight' };
function emitted(file, name) {
  const original = path.join(root, 'entry/src/main/ets', file + '.ets');
  const compiled = path.join(root, 'entry/build/default/cache/default/default@CompileArkTS/esmodule/debug/entry/src/main/ets', file + '.ts');
  assert.ok(fs.statSync(compiled).mtimeMs >= fs.statSync(original).mtimeMs, 'Build before testing ' + file);
  const tree = ts.createSourceFile(compiled, fs.readFileSync(compiled, 'utf8'), ts.ScriptTarget.Latest, true);
  return { tree, cls: tree.statements.find(n => ts.isClassDeclaration(n) && n.name.text === name) };
}
function probe(file, name, methods, globals = {}, constants = []) {
  const { tree, cls } = emitted(file, name), exports = {};
  const selected = cls.members.filter(n => methods.includes(n.name?.getText(tree)));
  assert.equal(selected.length, methods.length);
  const declarations = tree.statements.filter(node => ts.isVariableStatement(node) &&
    node.declarationList.declarations.some(declaration => constants.includes(declaration.name.getText(tree))));
  const source = `${declarations.map(n => n.getText(tree)).join('\n')}
class Probe { ${selected.map(n => n.getText(tree)).join('\n')} } exports.Probe = Probe;`;
  vm.runInNewContext(compileScript(source), { exports, ...globals });
  return exports.Probe;
}

const MouseButton = { Left: 'left', Right: 'right' };
const MouseAction = { Press: 'press', Release: 'release' };
const TouchType = { Down: 'down', Up: 'up', Cancel: 'cancel' };
const SourceType = { Mouse: 'mouse', TouchScreen: 'touch' };
const IconControl = probe('common/Widgets', 'IconButton',
  ['pressed', 'iconScale', 'disabledChanged', 'iconHover', 'iconMouse', 'iconTouch'],
  { MouseButton, MouseAction, TouchType, SourceType });
const iconControl = Object.assign(new IconControl(), {
  appearance: { effectStrength: 1 }, disabled: false, iconHovered: false, mousePressed: false, touchPressed: false
});
iconControl.iconHover(true);
assert.ok(iconControl.iconScale() > 1);
iconControl.iconMouse({ button: MouseButton.Right, action: MouseAction.Press });
assert.equal(iconControl.pressed(), false);
iconControl.iconMouse({ button: MouseButton.Left, action: MouseAction.Press });
iconControl.iconTouch({ source: SourceType.Mouse, type: TouchType.Down });
assert.ok(iconControl.iconScale() < 1);
iconControl.iconHover(false);
assert.equal(iconControl.pressed(), false, 'Dragging a mouse press off the icon clears feedback');
assert.equal(iconControl.iconScale(), 1);
iconControl.iconTouch({ source: SourceType.TouchScreen, type: TouchType.Down });
assert.ok(iconControl.iconScale() < 1);
iconControl.iconTouch({ source: SourceType.TouchScreen, type: TouchType.Cancel });
assert.equal(iconControl.iconScale(), 1);
iconControl.iconHover(true);
iconControl.iconMouse({ button: MouseButton.Left, action: MouseAction.Press });
iconControl.iconMouse({ button: MouseButton.Left, action: MouseAction.Release });
assert.ok(iconControl.iconScale() > 1, 'Releasing the mouse over the button restores the hover state');
iconControl.disabled = true; iconControl.disabledChanged();
iconControl.disabled = false;
assert.equal(iconControl.iconScale(), 1);
iconControl.appearance.effectStrength = 0;
iconControl.iconHover(true);
iconControl.iconTouch({ source: SourceType.TouchScreen, type: TouchType.Down });
assert.equal(iconControl.iconScale(), 1);
for (const name of ['panelLeft', 'panelRight', 'elementPicker', 'draw', 'send', 'backup', 'restore']) {
  const rest = iconPath(name, 1, 1);
  assert.notEqual(iconPath(name, 0.6, 1), rest);
  assert.equal(iconPath(name, 0, 1), rest);
  assert.equal(iconPath(name, 0.6, 0), rest);
}
assert.notEqual(iconPath('panelLeft', 1, 1), iconPath('panelRight', 1, 1));
assert.notEqual(iconPath('backup', 1, 1), iconPath('restore', 1, 1));
console.log('PASS reactive icon geometry, mouse leave/release, touch cancellation, disabled controls, and motion preference');

const RAIL = WorkbenchLayout.RAIL_WIDTH;
const ChatViewportLayout = probe('views/ChatPanel', 'ChatViewportLayout', ['onMeasureSize', 'onPlaceChildren']);
const chatViewport = Object.assign(new ChatViewportLayout(), { centeredHeight: 742 });
let measuredChatHeight, chatOffsetY;
const chatChild = {
  measure({ maxHeight }) { measuredChatHeight = maxHeight; },
  layout({ y }) { chatOffsetY = y; }
};
const resizedChat = { maxWidth: 366, maxHeight: 456 };
assert.equal(chatViewport.onMeasureSize({}, [chatChild], resizedChat).height, 456);
assert.equal(measuredChatHeight, 742, 'A native resize can arrive before the centered composer docks');
chatViewport.onPlaceChildren({}, [chatChild]);
assert.equal(chatOffsetY, 0, 'Do not re-center the previous layout inside the shorter viewport');
chatViewport.centeredHeight = 0;
chatViewport.dockedHeight = 742;
chatViewport.onMeasureSize({}, [chatChild], resizedChat);
assert.equal(measuredChatHeight, 456, 'A docked composer can immediately fit the resized keyboard viewport');
chatViewport.dockedHeight = 456;
const restoredChat = { maxWidth: 366, maxHeight: 742 };
assert.equal(chatViewport.onMeasureSize({}, [chatChild], restoredChat).height, 742);
assert.equal(measuredChatHeight, 456, 'Do not stretch a docked composer when the native viewport restores');
chatViewport.dockedHeight = 0;
chatViewport.centeredHeight = 742;
chatViewport.onMeasureSize({}, [chatChild], restoredChat);
assert.equal(measuredChatHeight, 742, 'The centered composer uses the restored viewport');
console.log('PASS the composer holds its geometry through native keyboard resize in both directions');
for (const width of [320, 600, 839, 840, 960, 979, 980, 1024, 1199, 1200, 1600, 2400]) {
  for (const details of [false, true]) {
    const layout = new WorkbenchLayout(width, details);
    if (width < 840) {
      assert.equal(layout.historyWidth, 0, `Phone keeps no persistent history host at ${width} vp`);
      assert.equal(layout.rail, false);
      assert.equal(layout.docked, false);
      assert.equal(layout.detailX, 0);
      continue;
    }
    assert.equal(layout.docked, details);
    assert.ok(layout.expanded || layout.rail, 'Tablet keeps either the full column or the rail');
    assert.equal(layout.expanded, !layout.rail);
    if (layout.rail) assert.equal(layout.historyWidth, RAIL);
    else assert.ok(layout.historyWidth >= 264 && layout.historyWidth <= 420);
    if (layout.docked) {
      assert.ok(layout.chatWidth >= 440, `Chat keeps its 440 vp minimum at ${width}`);
      assert.ok(layout.detailWidth >= 300, `Detail keeps its 300 vp minimum at ${width}`);
      assert.ok(layout.detailWidth <= width * 0.7 + 0.001, 'Detail stays inside the 70% cap');
      assert.equal(layout.detailX + layout.detailWidth, width);
    } else assert.equal(layout.detailX, 0);
  }
}
assert.equal(new WorkbenchLayout(839, false).historyWidth, 0);
assert.equal(new WorkbenchLayout(840, false).historyWidth, 280);
assert.equal(new WorkbenchLayout(840, true).rail, true, 'A docked pane turns the column into the rail');
assert.equal(new WorkbenchLayout(840, true).historyWidth, RAIL);
assert.equal(new WorkbenchLayout(1019, true).rail, true);
assert.equal(new WorkbenchLayout(1020, true).rail, false, 'The column returns as soon as both panes fit');
assert.equal(new WorkbenchLayout(1199, true).expanded, true);
assert.equal(new WorkbenchLayout(1440, true).historyWidth, 280);
assert.equal(new WorkbenchLayout(1440, true).rail, false);
assert.equal(new WorkbenchLayout(900, true, true).canExpand, false);
assert.equal(new WorkbenchLayout(900, false, false).rail, true, 'The rail survives without a docked pane');
assert.equal(new WorkbenchLayout(1440, true, false).historyWidth, RAIL);
assert.equal(new WorkbenchLayout(1440, true, true, 100).historyWidth, 264, 'History drag clamps low');
assert.equal(new WorkbenchLayout(1440, true, true, 900).historyWidth, 420, 'History drag clamps high');
assert.equal(new WorkbenchLayout(1440, true, true, 280, 2000).detailWidth, 720, 'Detail gives way to the chat minimum');
assert.equal(new WorkbenchLayout(1440, true, true, 280, 2000).chatWidth, 440);
assert.equal(new WorkbenchLayout(1440, true, true, 280, 2000).detailMaxWidth, 720);
assert.equal(new WorkbenchLayout(1440, true, true, 280, 100).detailWidth, 300, 'Detail drag clamps low');
assert.ok(new WorkbenchLayout(1440, true, true, 280).detailWidth > 300, 'First open picks a proportional width');
assert.equal(WorkbenchLayout.dialogWidth(360), 0, 'Phones keep the platform dialog width');
assert.equal(WorkbenchLayout.dialogWidth(599), 0);
assert.equal(WorkbenchLayout.dialogWidth(600), 440, 'The first compact-safe dialog is wider than the 400 vp platform cap');
assert.equal(WorkbenchLayout.dialogWidth(840), 588);
assert.equal(WorkbenchLayout.dialogWidth(1024), 717);
assert.equal(WorkbenchLayout.dialogWidth(1440), 800, 'Wide windows stop at the readable cap');
assert.equal(WorkbenchLayout.dialogWidth(2560), 800);
assert.equal(WorkbenchLayout.dialogWidth(0), 0, 'An unmeasured window keeps the default');
for (const width of [600, 700, 840, 900, 1024, 1200, 1440, 2000]) {
  const dialog = WorkbenchLayout.dialogWidth(width);
  assert.ok(dialog >= 440 && dialog <= 800, 'Dialog stays inside the readable range at ' + width);
  assert.ok(dialog < width, 'Dialog leaves a margin at ' + width);
}
console.log('PASS phone, rail, two-pane and three-pane boundaries, drag clamps, protected minimums and dialog width');

const pcLayout = (width, detailOpen, expanded = true, history = 0, detail = 0) =>
  new WorkbenchLayout(width, detailOpen, expanded, history, detail, true);
assert.equal(pcLayout(719, false).historyWidth, 0);
assert.equal(pcLayout(720, false).historyWidth, 252);
assert.equal(pcLayout(720, false, true, 100).historyWidth, 224);
assert.equal(pcLayout(720, false).historyMaxWidth, 280);
assert.equal(pcLayout(1280, false, true, 900).historyWidth, 360);
assert.equal(pcLayout(795, true).docked, false);
assert.equal(pcLayout(796, true).rail, true);
assert.equal(pcLayout(796, true).chatWidth, 440);
assert.equal(pcLayout(796, true).detailWidth, 300);
assert.equal(pcLayout(963, true).rail, true);
assert.equal(pcLayout(964, true).historyWidth, 224);
assert.equal(pcLayout(991, true).historyWidth, 251);
assert.equal(pcLayout(992, true).historyWidth, 252);
assert.equal(pcLayout(1000, true, true, 360).historyWidth, 260);
assert.equal(pcLayout(1280, true, true, 360).historyWidth, 360);
assert.equal(pcLayout(1280, true, false).historyWidth, RAIL);
for (const width of [796, 840, 992, 1280, 1800, 2400]) {
  const layout = pcLayout(width, true, true, 360, 2000);
  assert.ok(layout.chatWidth >= 440 && layout.detailWidth >= 300);
  assert.equal(layout.historyWidth + layout.chatWidth + layout.detailWidth, width);
}
console.log('PASS PC dock/overlay and history rail boundaries preserve pane minimums');

const desktopValues = new Map();
let desktopFlushes = 0;
const desktopStore = { hasSync: key => desktopValues.has(key), deleteSync: key => desktopValues.delete(key),
  getSync: (key, fallback) => desktopValues.get(key) ?? fallback,
  putSync: (key, value) => desktopValues.set(key, value), flushSync: () => { desktopFlushes++; } };
const { DesktopLayoutPreferences } = sourceModule('entry/src/main/ets/services/DesktopLayoutPreferences.ets', {
  require: id => id === './PreferenceWrite' ? require('./arkts-test.cjs').createEtsLoader()('services/PreferenceWrite') :
    { preferences: { getPreferencesSync: () => desktopStore } }
});
const desktopPrefs = new DesktopLayoutPreferences({});
desktopPrefs.saveWidth(false, 344); desktopPrefs.saveWidth(true, 420); desktopPrefs.saveCollapsed(true);
desktopPrefs.saveWidth(false, 344);
assert.equal(desktopFlushes, 3, 'An unchanged preference avoids a write');
const restoredPrefs = new DesktopLayoutPreferences({});
assert.equal(restoredPrefs.paneWidth(false), 344);
assert.equal(restoredPrefs.paneWidth(true), 420);
assert.equal(restoredPrefs.historyCollapsed(), true);
assert.equal(restoredPrefs.enterToSend(), false, 'Existing desktop drafts keep the original return key');
desktopPrefs.saveEnterToSend(true);
assert.equal(new DesktopLayoutPreferences({}).enterToSend(), true);
const flush = desktopStore.flushSync;
desktopStore.flushSync = () => { throw new Error('write failed'); };
assert.throws(() => desktopPrefs.saveEnterToSend(false), /write failed/);
assert.equal(restoredPrefs.enterToSend(), true, 'A failed write must not silently change a send key');
desktopStore.flushSync = flush;
restoredPrefs.saveWidth(false, 0);
assert.equal(new DesktopLayoutPreferences({}).paneWidth(false), 0, 'Reset restores the default geometry on restart');
desktopPrefs.savePanelSelection({ threadId: 'thread', tab: 'preview', messageId: 'message', previewId: 'preview' });
assert.equal(restoredPrefs.panelSelection().previewId, 'preview');
restoredPrefs.savePanelSelection();
assert.equal(desktopPrefs.panelSelection(), undefined);


// Hidden content retains its slot. Desktop prefers the next visible neighbor, touch the first.
{
  const content = { files: true, preview: true, browser: true, sideChat: tab => tab === 'side:a' };
  const order = ['files', 'side:other', 'preview', 'side:a', 'browser'];
  const tabs = new DetailTabOrder(order, 'preview', content);
  assert.deepEqual(tabs.available(), ['files', 'preview', 'side:a', 'browser']);
  assert.equal(tabs.current(), 'preview');
  assert.equal(tabs.canSelect('side:other'), false);
  assert.equal(tabs.canSelect('linux'), false, 'An unopened tab is not selectable');
  assert.equal(DetailTabOrder.open(order, 'preview'), order);
  assert.deepEqual(DetailTabOrder.open(order, 'linux'), order.concat('linux'));
  assert.equal(tabs.close('preview', false).active, 'files');
  const next = tabs.close('preview', true);
  assert.equal(next.active, 'side:a');
  assert.deepEqual(next.tabs, ['files', 'side:other', 'side:a', 'browser']);
  assert.equal(new DetailTabOrder(next.tabs, next.active, content).close('files', true).active, 'side:a');
  assert.equal(new DetailTabOrder(next.tabs, 'browser', content).close('browser', true).active, 'side:a');
  assert.equal(new DetailTabOrder(['files', 'side:other'], 'files', content).close('files', true).empty, true);
  assert.equal(new DetailTabOrder(order, 'preview', { ...content, preview: false }).current(), 'files');
  assert.equal(tabs.current(), 'preview', 'Closing computes a result without mutating the existing order');
}

const previewActions = [];
const Page = probe('pages/Index', 'Index', ['hasPreview', 'detailOpen', 'compactDetailLauncher', 'openConversationDetails', 'launcherInset', 'workbench', 'windowChanged', 'openFiles', 'openImageFile', 'openPreview', 'closePreview', 'previewPresenceChanged', 'onBackPress',
  'beginResize', 'resizeHistory', 'resizeDetail', 'endResize', 'openDetailTab', 'removeDetailTab', 'closeDetailTab',
  'workspaceClosed', 'toggleDetailPane', 'currentDetailTab', 'detailTabVisible', 'detailTabOrder',
  'sideChatForTab', 'hasDetailTabs', 'hideBrowserTab', 'setDetailPane', 'detailGeometry', 'changeDetailLayout', 'toggleDetailMaximized', 'setHistoryCollapsed', 'saveDesktopPaneWidth',
  'saveDetailSelection', 'restoreDetailSelection', 'addFilesTab', 'handleWorkbenchEscape', 'selectDetailTab'],
  { experiencePlan: { action: (...args) => previewActions.push(args) },
    DetailTabOrder, WorkbenchLayout, LAUNCHER_WIDTH: 320, LAUNCHER_GAP: 12, Motion: { desktop: 120, medium: 220, fast: 160 }, KeyType: { Down: 'down' }, KeyCode: { KEYCODE_ESCAPE: 2070 } });
const draft = { text: 'unsent input', attachments: ['image'] }, active = { id: 'thread', draft, messages: [] };
const session = {}, browser = {};
const page = Object.assign(new Page(), { app: { active }, session, browser, windowWidth: 0, appearance: { effectStrength: 1 },
  workspaceOpen: false, workspaceRequest: 0, workspaceSearchRequest: 0, workspaceCloseRequest: 0,
  detailTabs: [], activeDetailTab: '', detailPaneOpen: false, detailReveal: 0,
  detailClosing: false, detailClosingLauncher: false, detailAnim: 0, workspaceTabCloseRequest: 0,
  previewId: '', previewThreadId: '',
  drawerOpen: true, drawerDragging: true, drawerReveal: 0.6, drawerContentActive: true, drawerAnimation: 4,
  getUIContext: () => ({ getFocusController: () => ({ clearFocus() {} }),
    animateTo(_options, update) { update(); if (_options.onFinish) { _options.onFinish(); } } }),
  setDrawer() {} });
const imageRoutes = [];
const jumpPage = Object.assign(new Page(), { app: { active }, workspaceRequest: 0, getUIContext: page.getUIContext, openDetailTab() {} });
const jump = { id: 'comment', path: 'review.pptx', slideId: '258', kind: 'slide' };
jumpPage.openFiles(jump.path, jump);
assert.equal(jumpPage.workspaceFocus.threadId, active.id);
assert.equal(jumpPage.workspaceFocus.annotation, jump);
assert.equal(jumpPage.workspaceFocus.requestId, jumpPage.workspaceRequest);
jumpPage.openFiles(jump.path, jump);
assert.equal(jumpPage.workspaceFocus.requestId, 2, 'A second click must return to the same slide again');
jumpPage.openFiles('different.pptx');
assert.equal(jumpPage.workspaceFocus, undefined, 'Ordinary file opens must not reuse an annotation');
page.paths = { pushPath(route) { imageRoutes.push({ ...route }); } };
page.openImageFile('generated-images/preview.png');
assert.deepEqual(imageRoutes, [{ name: 'image-file', param: 'generated-images/preview.png' }]);
assert.equal(page.workspaceOpen, false, 'Direct image preview does not open the workspace directory');
page.windowChanged(1200);
assert.equal(page.drawerOpen, false); assert.equal(page.drawerReveal, 0); assert.equal(page.drawerAnimation, 5);
page.openFiles('notes.md'); assert.equal(page.workspaceOpen, true); assert.equal(page.workspacePath, 'notes.md');
for (const width of [840, 400, 1200, 900, 600, 1600]) {
  page.windowChanged(width);
  assert.equal(page.app.active, active); assert.equal(active.draft, draft);
  assert.equal(page.session, session); assert.equal(page.browser, browser);
  assert.equal(page.workspaceOpen, true); assert.equal(page.workspacePath, 'notes.md');
  assert.equal(page.workspaceRequest, 1, 'Resize must not send another editor-open request');
}
assert.equal(page.onBackPress(), true); assert.equal(page.workspaceCloseRequest, 1);
assert.equal(page.workspaceOpen, true, 'Back delegates to the editor so unsaved changes cannot be dropped');
page.openPreview('message', 'preview'); assert.equal(page.hasPreview(), true);
assert.deepEqual(previewActions, [['message', 'openedPreview']]);
active.id = 'other'; assert.equal(page.hasPreview(), false, 'Preview cannot leak into another conversation');
active.id = 'thread'; assert.equal(page.onBackPress(), true);
assert.equal(page.previewVisible, false); assert.equal(page.previewId, 'preview', 'Keep outgoing preview data until its exit finishes');
page.previewPresenceChanged(false); assert.equal(page.previewId, '');
console.log('PASS actual resize/open/back callbacks preserve draft, session and editor, and isolate previews');

page.windowWidth = 1600; page.historyCollapsed = true;
assert.equal(page.workbench().rail, true); assert.equal(page.workbench().historyWidth, 56);
assert.equal(page.detailOpen(), true);
page.historyCollapsed = false; assert.equal(page.workbench().expanded, true);
page.historyPreferredWidth = 0; page.detailPreferredWidth = 0;
page.beginResize(false); page.resizeHistory(80);
assert.equal(page.workbench().historyWidth, 360);
page.endResize(false, false); assert.equal(page.historyPreferredWidth, 360);
page.beginResize(false); page.resizeHistory(264 - 360 - 31);
assert.equal(page.resizeCollapsePane, '', 'Small overshoot keeps the column open');
page.resizeHistory(264 - 360 - 32);
assert.equal(page.resizeCollapsePane, 'history');
page.resizeHistory(264 - 360); page.endResize(false, false);
assert.equal(page.workbench().historyWidth, 264);
page.beginResize(false); page.resizeHistory(-32); page.endResize(false, true);
assert.equal(page.historyCollapsed, false, 'Cancelling an armed drag keeps the column open');
assert.equal(page.historyPreferredWidth, 264);
page.beginResize(false); page.resizeHistory(-32); page.endResize(false, false);
assert.equal(page.workbench().rail, true);
page.setHistoryCollapsed(false);
assert.equal(page.workbench().historyWidth, 264);
page.historyPreferredWidth = 0; page.windowWidth = 1020;
page.beginResize(false); page.resizeHistory(400); page.endResize(false, false);
assert.equal(page.workbench().expanded, true, 'Growing the history pane keeps the chat and detail pane docked');
assert.equal(page.workbench().historyWidth, 280);
assert.equal(page.workbench().detailWidth, 300);
assert.equal(page.workbench().chatWidth, 440);
page.windowWidth = 1600;
page.beginResize(true); page.resizeDetail(-2000);
assert.equal(page.workbench().detailWidth, page.workbench().detailMaxWidth);
assert.equal(page.workbench().chatWidth, 440);
page.endResize(true, false);
const priorDetailWidth = page.detailPreferredWidth;
assert.equal(priorDetailWidth, page.workbench().detailWidth);
page.beginResize(true); page.resizeDetail(priorDetailWidth - 300 + 32);
assert.equal(page.workbench().detailWidth, 300);
assert.equal(page.resizeCollapsePane, 'detail');
page.endResize(true, true);
assert.equal(page.detailPaneOpen, true);
assert.equal(page.detailPreferredWidth, priorDetailWidth);
page.beginResize(true); page.resizeDetail(priorDetailWidth - 300 + 32); page.endResize(true, false);
assert.equal(page.detailPaneOpen, false);
assert.equal(page.workspaceOpen, true);
assert.equal(page.workspacePath, 'notes.md');
assert.equal(active.draft, draft);
page.toggleDetailPane();
assert.equal(page.currentDetailTab(), 'files');
assert.equal(page.workbench().detailWidth, priorDetailWidth);
page.historyCollapsed = true;
assert.equal(page.workbench().rail, true, 'Collapsing keeps the sheet state intact');
console.log('PASS divider overshoot, drag reversal, cancel and reopen preserve widths, tabs and drafts');

const desktopPage = Object.assign(new Page(), page, { desktop: true, windowWidth: 840, historyCollapsed: false,
  historyPreferredWidth: 0, drawerOpen: true, drawerReveal: 1 });
assert.equal(desktopPage.workbench().rail, true);
desktopPage.windowChanged(820);
assert.equal(desktopPage.drawerOpen, true, 'Resizing with a visible history drawer keeps it open beside the rail');
desktopPage.windowChanged(795);
assert.equal(desktopPage.workbench().docked, false);
assert.equal(desktopPage.workbench().expanded, true);
assert.equal(desktopPage.drawerOpen, false, 'An expanded sidebar takes over from the overlay drawer');
assert.equal(desktopPage.currentDetailTab(), 'files');
assert.equal(desktopPage.workspaceRequest, 1, 'Dock/overlay changes retain the current editor');
assert.equal(desktopPage.app.active.draft, draft);
desktopPage.windowChanged(1280);
desktopPage.detailPreferredWidth = 400;
desktopPage.toggleDetailMaximized();
assert.equal(desktopPage.workbench().docked, false);
assert.equal(desktopPage.detailTabVisible('files'), true);
desktopPage.toggleDetailMaximized();
assert.equal(desktopPage.workbench().docked, true);
assert.equal(desktopPage.workbench().detailWidth, 400);
assert.equal(desktopPage.workspaceRequest, 1, 'Maximizing and restoring keep the editor mounted');
desktopPage.deviceGroupVisible = true;
desktopPage.windowChanged(730);
assert.equal(desktopPage.detailOpen(), false, 'The device group stays above the workspace overlay');
assert.equal(desktopPage.onBackPress(), false, 'The device group receives system Back before the retained workspace');
assert.equal(desktopPage.workspaceRequest, 1);
desktopPage.deviceGroupVisible = false;
assert.equal(desktopPage.detailOpen(), true);
assert.equal(desktopPage.detailTabVisible('files'), true);
const refocus = Object.assign(new Page(), desktopPage, {
  getUIContext() { assert.fail('Reopening the active files tab would clear editor focus'); }
});
refocus.addFilesTab(true);
assert.equal(refocus.workspaceSearchRequest, 1);
assert.equal(refocus.workspaceRequest, desktopPage.workspaceRequest);
assert.equal(refocus.detailTabVisible('files'), true);

const restoredPage = Object.assign(new Page(), page, { desktop: true, windowWidth: 1080, detailPaneOpen: false,
  detailTabs: [], activeDetailTab: '', workspaceOpen: false, workspaceRequest: 0, appearance: { effectStrength: 0 },
  desktopLayoutPreferences: desktopPrefs, paths: { size: () => 0 } });
desktopPrefs.savePanelSelection({ threadId: 'other', tab: 'files' });
restoredPage.restoreDetailSelection();
assert.equal(restoredPage.workspaceOpen, false, 'Another conversation’s panel is never restored');
desktopPrefs.savePanelSelection({ threadId: active.id, tab: 'files' });
restoredPage.restoreDetailSelection();
assert.equal(restoredPage.currentDetailTab(), 'files');
assert.equal(restoredPage.workspaceRequest, 1);
const notes = { id: 'notes', sideChat: true, parentThreadId: restoredPage.app.active.id, records: [], pendingInputs: [] };
restoredPage.app = { ...restoredPage.app, threadIndex: { get: id => id === 'notes' ? notes : undefined }, runningThreadIds: [] };
assert.equal(restoredPage.sideChatForTab('side:notes'), notes);
notes.parentThreadId = 'unrelated';
assert.equal(restoredPage.detailTabOrder().present('side:notes'), false);
notes.parentThreadId = restoredPage.app.active.id;
for (const contents of [{ historySize: 80 }, { panelContext: 'pending' }, { hasDraft: true }, { pendingInputs: [{}] }]) {
  let closed = 0;
  const protectedNotes = { ...notes, ...contents };
  const closing = Object.assign(new Page(), { ...restoredPage, app: { ...restoredPage.app,
    threadIndex: { get: () => protectedNotes }, deleteThread: () => assert.fail('Cannot discard a nonempty side chat') },
    removeDetailTab: () => { closed++; } });
  closing.closeDetailTab('side:notes');
  assert.equal(closed, 1);
}
restoredPage.detailTabs = ['files', 'side:notes'];
restoredPage.selectDetailTab('side:notes');
assert.equal(desktopPrefs.panelSelection().tab, 'side:notes', 'Switching mounted tabs updates the cold-start selection');
restoredPage.selectDetailTab('missing');
assert.equal(restoredPage.currentDetailTab(), 'side:notes');
restoredPage.openConversationDetails();
assert.equal(restoredPage.currentDetailTab(), '');
assert.equal(restoredPage.compactDetailLauncher(), false, 'The desktop context uses the space occupied by its tabs');
assert.equal(desktopPrefs.panelSelection().tab, 'side:notes', 'A transient details view does not erase startup selection');
restoredPage.handleWorkbenchEscape({ type: 'down', keyCode: 2070, stopPropagation() {} });
assert.equal(restoredPage.currentDetailTab(), 'side:notes', 'Esc returns to the selected tab, even when it was not first');
assert.equal(restoredPage.detailPaneOpen, true);
const sideWindow = Object.assign(new Page(), restoredPage, { desktop: false, largeScreen: true });
sideWindow.windowChanged(504);
assert.equal(sideWindow.detailTabVisible('side:notes'), true);
sideWindow.setDetailPane(false);
assert.equal(sideWindow.currentDetailTab(), 'side:notes', 'A back action in a compact window only hides the side chat');
sideWindow.toggleDetailPane();
assert.equal(sideWindow.detailTabVisible('side:notes'), true);
restoredPage.openConversationDetails();
restoredPage.addFilesTab();
assert.equal(restoredPage.workspaceRequest, 1, 'The launcher does not reset a retained editor to the root');
assert.equal(restoredPage.currentDetailTab(), 'files');
restoredPage.openConversationDetails();
restoredPage.toggleDetailPane(); restoredPage.toggleDetailPane();
assert.equal(restoredPage.detailTabVisible('files'), true, 'Reopening a collapsed context restores the selected editor');
restoredPage.selectDetailTab('files');
let stopped = false;
restoredPage.handleWorkbenchEscape({ type: 'down', keyCode: 2070, stopPropagation: () => { stopped = true; } });
assert.equal(stopped, true);
assert.equal(restoredPage.detailPaneOpen, false);
assert.equal(restoredPage.workspaceOpen, true, 'Esc collapses the sidebar without closing the editor');
assert.equal(desktopPrefs.panelSelection(), undefined);

const details = Object.assign(new Page(), page, { windowWidth: 1440, historyCollapsed: false, desktop: false, largeScreen: true,
  workspaceOpen: false, workspaceRequest: 0, detailTabs: [], activeDetailTab: '', detailPaneOpen: false, detailReveal: 0 });
details.toggleDetailPane();
assert.equal(details.compactDetailLauncher(), true);
assert.equal(details.launcherInset(), 328, 'Keep all 800vp of conversation while clearing the floating launcher');
details.windowChanged(2000); assert.equal(details.launcherInset(), 0, 'An existing gutter needs no extra movement');
details.windowChanged(960);
assert.equal(details.workbench().docked, true); assert.equal(details.launcherInset(), 0);
details.windowChanged(520);
assert.equal(details.detailOpen(), false, 'A phone-width split must never show a blank launcher over the chat');
details.windowChanged(1440); details.openFiles('keep.md'); details.openPreview('message', 'preview');
const split = details.workbench().chatWidth;
details.openConversationDetails();
assert.equal(details.workbench().chatWidth, split);
assert.equal(details.onBackPress(), true); assert.equal(details.currentDetailTab(), 'preview');
details.openConversationDetails(); details.addFilesTab();
assert.equal(details.workspacePath, 'keep.md'); assert.equal(details.workspaceRequest, 1);
details.app = { ...details.app, activeWorkspaceId: 'project-two' };
details.workspaceOwnerId = 'project-one';
details.addFilesTab();
assert.equal(details.workspaceRequest, 2, 'An existing tab must resolve an explicit request for another workspace');
assert.equal(details.workspaceOwnerId, 'project-one', 'Asking to open is not confirmation that the owner changed');
details.addFilesTab(); assert.equal(details.workspaceRequest, 3, 'Retry after cancelling still targets the new workspace');
details.workspaceOwnerId = 'project-two';
details.addFilesTab(); assert.equal(details.workspaceRequest, 3);
details.openConversationDetails(); details.windowChanged(520);
assert.equal(details.detailTabVisible('files'), true, 'The editor takes over from details in a narrow split');
details.windowChanged(1440); details.toggleDetailMaximized();
details.closePreview(); details.workspaceClosed(); details.addFilesTab();
assert.equal(details.workbench().docked, true, 'A fresh first tab should not inherit a discarded tab’s maximized state');
const motionDurations = [];
details.getUIContext = () => ({ animateTo(options, change) { motionDurations.push(options.duration); change(); } });
details.appearance = { effectStrength: 1 }; details.toggleDetailMaximized();
details.desktop = true; details.toggleDetailMaximized();
details.appearance.effectStrength = 0; details.toggleDetailMaximized();
assert.deepEqual(motionDurations, [220, 120]);
assert.equal(details.detailMaximized, true, 'With motion off the new layout is applied immediately');
console.log('PASS launcher gutter, compact split, context return and mounted editor reuse');

// Docked panes are tabs: opening a second pane keeps the first, the active tab
// falls back on close, collapsing retains tabs, and the last tab closes the pane.
page.openFiles('notes.md');
assert.deepEqual(page.detailTabs, ['files']);
page.openPreview('message', 'preview');
assert.deepEqual(page.detailTabs, ['files', 'preview']);
assert.equal(page.currentDetailTab(), 'preview');
page.openFiles('other.md');
assert.deepEqual(page.detailTabs, ['files', 'preview'], 'Files reuses its tab');
assert.equal(page.currentDetailTab(), 'files');
assert.equal(page.workspacePath, 'other.md');
page.closeDetailTab('preview');
assert.deepEqual(page.detailTabs, ['files']);
assert.equal(page.currentDetailTab(), 'files');
assert.equal(page.detailOpen(), true);
page.toggleDetailPane();
assert.equal(page.detailPaneOpen, false);
assert.deepEqual(page.detailTabs, ['files'], 'Collapsing the column keeps its tabs');
page.toggleDetailPane();
assert.equal(page.detailPaneOpen, true);
assert.equal(page.currentDetailTab(), 'files');
page.workspaceClosed();
assert.deepEqual(page.detailTabs, []);
assert.equal(page.detailPaneOpen, false);
assert.equal(page.detailOpen(), false, 'Closing the last tab releases the docked column');
console.log('PASS files and preview share one tabbed column and collapse without losing their panes');

// A narrow overlay defaults to the center of Stack; anchor the real emitted sidebar at the window origin.
const drawerAttributes = {};
const ui = new Proxy({}, { get: (_, name) => value => { drawerAttributes[name] = value; } });
const gesture = new Proxy({}, { get: () => () => {} });
const Drawer = probe('pages/Index', 'Index', ['drawer'], { Stack: ui, Column: gesture,
  Visibility: { Visible: 'visible', Hidden: 'hidden' },
  If: gesture, Gesture: gesture, PanGesture: gesture, GesturePriority: {}, PanDirection: {}, HitTestMode: {}, Alignment: {} });
let first = true;
Object.assign(new Drawer(), { workbench: () => new WorkbenchLayout(1440, true),
  observeComponentCreation2(callback) { if (first) { first = false; callback(1, true); } } }).drawer();
assert.equal(drawerAttributes.width, 280); assert.equal(drawerAttributes.position.x, 0); assert.equal(drawerAttributes.position.y, 0);
assert.equal(drawerAttributes.visibility,'visible','A persistent sidebar stays visible');
console.log('PASS emitted sidebar is anchored at the window origin rather than centered over chat');
// With a rail host the drawer becomes an overlay again: full-width scrim host,
// an 84% panel and no persistent right edge.
let railFirst = true;
Object.assign(new Drawer(), { workbench: () => new WorkbenchLayout(900, true),
  observeComponentCreation2(callback) { if (railFirst) { railFirst = false; callback(1, true); } } }).drawer();
assert.equal(drawerAttributes.width, '100%');
assert.equal(drawerAttributes.visibility,'hidden','Transparent overlays must not cover the terminal paste button');
for (const active of [true,false]) {
  let root = true;
  Object.assign(new Drawer(), { workbench: () => new WorkbenchLayout(390,false), drawerContentActive:active,
    observeComponentCreation2(callback) { if (root) { root=false; callback(1,true); } } }).drawer();
  assert.equal(drawerAttributes.visibility,active?'visible':'hidden','Retain the phone drawer through its closing animation');
}
console.log('PASS emitted drawer falls back to the overlay host beside the rail');

// The tablet rail keeps its touch layout. A PC exposes workspace and memory directly.
const railProps = [];
class RailButtonStub { constructor(parent, params) { this.params = params; railProps.push(params); } }
const railUi = new Proxy({}, { get: () => () => {} });
const railGlobals = {
  Stack: railUi, Column: railUi, Blank: railUi, Button: railUi, SymbolGlyph: railUi,
  ViewPU: { create() {} }, ViewStackProcessor: { visualState() {} }, HorizontalAlign: { Center: 0 },
  SafeAreaType: { SYSTEM: 0 }, SafeAreaEdge: { TOP: 0, BOTTOM: 1 }, HitTestMode: { None: 0 },
  Color: { Transparent: 0 }, ButtonType: { Normal: 0 }, t: value => value, $r: value => value,
  RailButton: RailButtonStub, If: railUi, Divider: railUi
};
const { historyRail } = loadBuilders('views/HistoryRail', railGlobals);
const actions = [];
const rail = { width: 68,
  active: true, onNewChat: () => actions.push('new'), onSearch: () => actions.push('search'),
  onSettings: () => actions.push('settings'),
  onFiles: () => actions.push('files'), onMemory: () => actions.push('memory'),
  ifElseBranchUpdateFunction(_id, build) { build(); },
  observeComponentCreation2(callback) { callback(1, true); }
};
historyRail.call(rail, rail);
assert.deepEqual(railProps.map((button) => button.compId), ['workbench-rail-new-chat', 'workbench-rail-search', 'workbench-rail-settings']);
for (const button of railProps) { button.onTap(); }
assert.deepEqual(actions, ['new', 'search', 'settings']);
railProps.length = 0;
actions.length = 0;
Object.assign(rail, { desktop: true, canOpenFiles: false, section: 'productivity' });
historyRail.call(rail, rail);
assert.equal(railProps.find(button => button.compId === 'workbench-rail-files').disabled, true);
assert.equal(railProps.find(button => button.compId === 'workbench-rail-memory').selected, true);
for (const button of railProps) button.onTap();
assert.deepEqual(actions, ['new', 'search', 'files', 'memory', 'settings']);
console.log('PASS touch and desktop history rails expose their own actions and selection');

// Exercise the footer trigger and both pages of the same native popup.
const chatSourcePath = path.join(root, 'entry/build/default/cache/default/default@CompileArkTS/esmodule/debug/entry/src/main/ets/views/ChatPanel.ts');
assert.ok(fs.statSync(chatSourcePath).mtimeMs >= fs.statSync(path.join(root, 'entry/src/main/ets/views/ChatPanel.ets')).mtimeMs,
  'Build before testing ChatPanel');
const chatSource = fs.readFileSync(chatSourcePath, 'utf8');
const modelButtonAttributes = {};
const modelButton = new Proxy({}, { get: (_, name) => (...values) => { modelButtonAttributes[name] = values; } });
const modelControls = [];
const modelAnimations = [];
const modelTransition = scale => ({
  combine(effect) { return modelTransition(effect.scale); },
  animation(options) { return { scale, ...options }; }
});
const modelTransitionEffect = {
  IDENTITY: {}, OPACITY: modelTransition(),
  scale: scale => ({ scale }), asymmetric: (enter, exit) => ({ enter, exit })
};
class EffortStub { constructor(_, params) { modelControls.push({ type: 'effort', ...params }); } }
class ModelListStub { constructor(_, params) { modelControls.push({ type: 'models', ...params }); } }
const { reasoningEfforts } = sourceModule('entry/src/main/ets/model/ReasoningEffort.ets');
const Picker = probe('views/ChatPanel', 'ChatPanel', ['modelButton', 'composerFooterTouchRegion', 'toggleModelMenu',
  'canChooseModel', 'hasEffortPage', 'openModelList', 'leaveModelList', 'modelMenu', 'modelMenuMotion', 'setModelMenuPage', 'modelMenuPageMotion', 'modelMenuHeight', 'popupHeightLimit', 'selectedProvider'], {
  Button: modelButton, Row: gesture, Text: gesture, SymbolGlyph: gesture, Column: gesture, If: gesture, __Common__: gesture,
  ViewPU: { create() {} }, Context: { animation() {} }, Motion: { desktop: 120, enter: 'enter', standard: 'standard' },
  Radius: { lg: 18 }, HoverEffect, ButtonType: {}, TextOverflow: {}, Color: {}, BlurStyle: {},
  Placement: { TopRight: 'top-right' }, RenderFit: { BOTTOM: 'bottom' }, TransitionEffect: modelTransitionEffect,
  curves: { springMotion: (...params) => params }, $r: value => value, t: value => value, reasoningEfforts,
  chevronGlyph() {}, providerGlyph() {}, makeBuilderParameterProxy: require('./arkts-test.cjs').makeBuilderParameterProxy, ReasoningEffortPicker: EffortStub, ModelPickerPanel: ModelListStub
}, ['COMPOSER_FOOTER_CONTROL_HEIGHT', 'PHONE_COMPOSER_ACTION_SIZE', 'MODEL_MENU_EXPAND_SPRING', 'MODEL_MENU_COLLAPSE_SPRING']);
const picker = Object.assign(new Picker(), { desktop: false, showModelMenu: false, appearance: { effectStrength: 1 }, panelWidth: 360, panelTop: 0,
  thread: { id: 'chat', modelRef: { providerId: 'openai', modelId: 'gpt-5.4' }, reasoningEffort: 'high' },
  app: { modelDisplayName: load('viewmodel/ChatViewModel').ChatViewModel.prototype.modelDisplayName,
    ready: true, configured: true, error: '', saveError: '', modelChoices: [], providerProfiles: [
    { id: 'openai', protocol: 'responses', presetId: 'openai' },
    { id: 'anthropic', protocol: 'anthropic-messages', presetId: 'anthropic' }
  ] },
  observeComponentCreation2(callback) { callback(1, true); }, ifElseBranchUpdateFunction(_, builder) { builder(); },
  getUIContext: () => ({ animateTo(options, update) { modelAnimations.push(options); update(); } })
});
picker.modelButton();
modelButtonAttributes.onAreaChange[0](undefined, { globalPosition: { x: 240, y: 420 }, width: 108 });
picker.modelButton();
const [showPopup, popup] = modelButtonAttributes.bindPopup;
assert.equal(showPopup, false);
assert.deepEqual(modelButtonAttributes.focusOnTouch, [false]);
assert.equal(popup.focusable, false);
assert.equal(popup.placement, 'top-right'); assert.equal(popup.targetSpace, 4);
for (const phase of [popup.transition.enter, popup.transition.exit]) {
  assert.equal(phase.scale.centerX, 294); assert.equal(phase.scale.centerY, 438);
  assert.ok(phase.scale.x < 1 && phase.scale.y < 1);
  assert.ok(phase.curve[1] < 1, 'Both directions use a lightly damped spring');
}
modelButtonAttributes.onClick[0]();
assert.equal(picker.showModelMenu, true);
const renderPicker = () => { popup.builder.builder(); return modelControls.at(-1); };
const effort = renderPicker();
assert.equal(effort.type, 'effort'); assert.equal(effort.modelName, 'gpt-5.4'); assert.equal(effort.providerPreset, 'openai');
picker.app.providerProfiles[0].modelAliases = [{ modelId: 'gpt-5.4', alias: 'Work' }];
assert.equal(renderPicker().modelName, 'Work');
assert.equal(picker.thread.modelRef.modelId, 'gpt-5.4');
effort.onChooseModel();
const list = renderPicker(); assert.equal(list.type, 'models');
picker.thread.modelRef = { providerId: 'anthropic', modelId: 'claude-sonnet-4-6' };
picker.thread.reasoningEffort = 'default';
list.onBack();
assert.equal(picker.showModelMenu, true, 'Selection returns within the existing popup');
assert.deepEqual(modelAnimations.map(({ curve }) => curve), [popup.transition.enter.curve, popup.transition.exit.curve]);
const nextEffort = renderPicker();
assert.equal(nextEffort.modelName, 'claude-sonnet-4-6'); assert.equal(nextEffort.providerPreset, 'anthropic');
assert.equal(nextEffort.value, 'default'); assert.ok(nextEffort.efforts.includes('max'));
popup.onStateChange({ isVisible: false }); picker.app.configured = false;
modelButtonAttributes.onClick[0](); assert.equal(renderPicker().type, 'models', 'Without a configured model the popup goes straight to the catalog');
picker.appearance.effectStrength = 0;
picker.app.configured = true;
renderPicker().onBack(); assert.equal(renderPicker().type, 'effort');
assert.equal(modelAnimations.length, 2);
assert.equal(picker.modelMenuMotion(), modelTransitionEffect.IDENTITY);
assert.equal(picker.modelMenuPageMotion(), modelTransitionEffect.IDENTITY);
console.log('PASS model popup springs around the trigger, animates catalog navigation, keeps focus, and respects disabled effects');
picker.appearance.effectStrength = 0.35;
assert.equal(picker.modelMenuMotion().enter.duration, 120);
assert.ok(picker.modelMenuMotion().enter.scale.x >= 0.98, 'Gentle touch popups have minimal travel');
picker.desktop = true; picker.appearance.effectStrength = 1; picker.app.configured = true;
picker.modelButton();
const deskPopup = modelButtonAttributes.bindPopup[1];
assert.equal(deskPopup.focusable, true);
assert.equal(deskPopup.transition.enter.duration, 120);
assert.ok(deskPopup.transition.enter.scale.y > 0.95);
assert.equal(deskPopup.transition.exit.duration, 90);
assert.equal(renderPicker().desktop, true);
renderPicker().onChooseModel();
assert.equal(renderPicker().type, 'models');
assert.equal(renderPicker().desktop, true);
renderPicker().onBack();
assert.equal(renderPicker().type, 'effort');
assert.equal(picker.showModelMenu, true);
assert.deepEqual(modelAnimations.slice(-2).map(item => item.duration), [120, 120]);
picker.remoteSession = true; picker.setModelMenuPage(true); renderPicker().onBack();
assert.equal(picker.showModelMenu, false);
picker.remoteSession = false;
picker.thread.modelRef = { providerId: 'openai', modelId: 'gpt-4.1' };
picker.toggleModelMenu(); assert.equal(renderPicker().type, 'models');
assert.equal(renderPicker().hasEffortPage, false);
renderPicker().onBack(); assert.equal(picker.showModelMenu, false);
picker.app.busy = true; picker.openModelList(); assert.equal(picker.showModelMenu, false);
picker.app.busy = false; picker.thread.archived = true; picker.openModelList(); assert.equal(picker.showModelMenu, false);
picker.thread.archived = false; picker.thread.modelRef.modelId = 'gpt-5.4';
picker.openModelList();
assert.equal(renderPicker().type, 'models');
assert.equal(renderPicker().hasEffortPage, true);
console.log('PASS desktop catalog skips empty effort pages, honors locks and provides keyboard access to the catalog');

const headerControls = [];
class HeaderIcon { constructor(_, params) { headerControls.push(params.compId); } }
const Header = probe('pages/Index', 'Index', ['phoneHeader'], {
  Row: gesture, If: gesture, Blank: gesture, SymbolGlyph: gesture,
  Button: new Proxy({}, { get: (_, name) => name === 'id' ? id => headerControls.push(id) : () => {} }),
  IconButton: HeaderIcon, ViewPU: { create() {} }, CHAT_HEADER_HEIGHT: 56, HoverEffect, Motion: {}, HitTestMode: {}, ButtonType: {},
  systemMaterialAttribute() {}, t: value => value
});
const header = Object.assign(new Header(), { appearance: {}, moreMenu() {}, executionButton() {}, drawerReveal: 0,
  remoteChat: { device: undefined },
  app: { ready: true, active: { records: [] } }, browser: { permissionSaving: false },
  observeComponentCreation2(callback) { callback(1, true); }, ifElseBranchUpdateFunction(_, builder) { builder(); }
});
header.phoneHeader(); assert.deepEqual(headerControls.splice(0), ['open-history', 'chat-more', 'empty-open-browser']);
header.app.active.records.push({ role: 'user' });
header.phoneHeader(); assert.deepEqual(headerControls, ['open-history', 'chat-more', 'new-chat']);
console.log('PASS phone header keeps the actions menu available before the first message');

{
  const Editor = probe('views/LinuxScriptEditor', 'LinuxScriptEditor', ['showingFiles', 'toggleFiles', 'run', 'canRun'],
    { SCRIPT_LIMIT: load('viewmodel/LinuxScript').SCRIPT_LIMIT });
  const script = new (load('viewmodel/LinuxScript').LinuxScript)();
  script.insertToolExample();
  const original = script.parameters;
  let runs = 0;
  const editor = Object.assign(new Editor(), { script, filesCollapsed: false, split: false, writable: true, enabledRuntime: true,
    getUIContext: () => ({ getFocusController: () => ({ clearFocus() {} }) }), onRun: () => runs++ });
  assert.equal(editor.showingFiles(), false);
  editor.split = true;
  assert.equal(editor.showingFiles(), true, 'a large editor shows its input fields next to the code');
  editor.toggleFiles();
  assert.equal(editor.showingFiles(), false);
  script.parameters = '{';
  assert.equal(editor.canRun(), true, 'the button can reveal a hidden error');
  editor.run();
  assert.equal(runs, 0);
  assert.equal(editor.canRun(), false, 'visible validation errors disable submission');
  assert.equal(editor.showingFiles(), true, 'invalid parameters reveal a collapsed pane');
  editor.split = false;
  editor.run();
  assert.equal(script.filesOpen, true, 'the same error opens the files page in a narrow editor');
  script.parameters = original;
  assert.equal(editor.canRun(), true);
  editor.serverBusy = true;
  assert.equal(editor.canRun(), false, 'A live server owns the job channel even if the editor has valid code');
  editor.serverBusy = false;
  editor.toggleFiles();
  assert.equal(script.filesOpen, false);
  assert.equal(script.job().args.price, 20, 'resizing keeps the draft and arguments intact');
  script.webExample = true;
  editor.run();
  assert.equal(script.section, 'web');
  script.showCode();
  editor.run(false);
  assert.equal(runs, 1);
  console.log('PASS split and compact Linux editors retain arguments and reveal validation errors before running');
}

async function testExportName() {
  const { LinuxScript } = load('viewmodel/LinuxScript');
  const { LinuxWorkbenchState } = load('viewmodel/LinuxWorkbenchState');
  const runtime = {};
  const Panel = probe('views/LinuxWorkbenchPanel', 'LinuxWorkbenchPanel', ['run', 'threadChanged', 'viewServer'],
    { Cancellation: load('services/Cancellation').Cancellation, t: key => key, linuxRuntime: {snapshot: () => runtime} });
  const csv = new LinuxScript();
  csv.example(true);
  const runs = [];
  const panel = Object.assign(new Panel(), {
    desk: new LinuxWorkbenchState(), thread: { id: 'one' }, workspaceId: 'first', naming: false,
    active: true, enabledRuntime: true, writable: true, onRun: script => runs.push(script.job()),
    onOutputConflicts: async () => ['report.csv', 'report-2.csv'],
    getUIContext: () => ({ getFocusController: () => ({ clearFocus() {} }) })
  });
  panel.threadChanged();
  await panel.run(csv);
  assert.equal(runs.length, 0, 'no execution before naming an existing output');
  assert.equal(panel.copy.outputs, 'report-3.csv');
  panel.copy.outputs = 'report.csv';
  await panel.run(panel.copy);
  assert.ok(panel.copy.error); assert.equal(runs.length, 0);
  panel.copy.outputs = 'renamed.csv'; panel.copy.error = '';
  await panel.run(panel.copy);
  assert.equal(runs[0].outputPath, 'renamed.csv');
  assert.equal(csv.outputs, 'report.csv');
  let finish;
  panel.onOutputConflicts = () => new Promise(resolve => { finish = resolve; });
  const pending = panel.run(csv);
  panel.thread.id = 'two'; panel.threadChanged();
  finish([]);
  await pending;
  assert.equal(runs.length, 1, 'an old workspace check cannot run code in a new conversation');
  assert.equal(panel.naming, false);
  const notices = [];
  panel.notice = text => notices.push(text);
  panel.server = {id: 7};
  runtime.running = {id: 8};
  panel.viewServer();
  assert.match(notices.pop(),/已停止/);
  runtime.running = panel.server;
  panel.viewServer();
  assert.match(notices.pop(),/找不到启动记录/);
  console.log('PASS Linux output conflicts ask before running, keep the draft and cancel on thread changes');
}

async function testUtilityMenu() {
  const runtime = {};
  const linuxRuntime = { snapshot: () => runtime };
  const MenuPage = probe('pages/Index', 'Index', ['openUtilityMenu', 'manageLinux', 'openLinuxConsole',
    'openLinuxFiles', 'closeLinuxFiles', 'desktopCommands', 'runDesktopCommand', 'showLinuxTask', 'inspectLinuxWeb'], {
    linuxRuntime,
    t: value => value, $r: value => value, LaunchMode: { POP_TO_SINGLETON: 'singleton' },
    DesktopCommandItem, chatShortcuts: () => []
  });
  const opened = [];
  const routes = [];
  const docked = [];
  let choice = -1;
  const page = Object.assign(new MenuPage(), {
    app: { ready: true, active: { records: [], modelRef: { providerId: 'local', modelId: 'model-1' } },
      providerProfiles: [{ id: 'local', modelAliases: [{ modelId: 'model-1', alias: 'Work' }] }],
      modelDisplayName: load('viewmodel/ChatViewModel').ChatViewModel.prototype.modelDisplayName },
    foreground: true, browser: {}, canCreateSideChat: () => false,
    desktop: false, largeScreen: false, remoteChat: {}, detailCoversChat: () => false,
    linuxDesk: new (load('viewmodel/LinuxWorkbenchState').LinuxWorkbenchState)(), openDetailTab: tab => docked.push(tab),
    detailOpen: () => !opened.includes(false), setDetailPane: open => opened.push(open), openBrowser: () => opened.push('browser'),
    paths: { size: () => routes.length, pop: () => routes.pop(), pushPath: ({ name }, options) => {
      assert.equal(options.launchMode, 'singleton');
      if (routes.includes(name)) routes.splice(routes.indexOf(name) + 1);
      else routes.push(name);
    } },
    getUIContext: () => ({ getPromptAction: () => ({ showActionMenu: async ({ buttons }) => {
      assert.equal(buttons.map(button => button.text).join(', '), '应用内浏览器, Linux 终端, Linux 脚本, Linux 运行记录');
      return { index: choice };
    } }) })
  });
  await page.openUtilityMenu();
  choice = 0;
  await page.openUtilityMenu();
  choice = 1;
  await page.openUtilityMenu();
  assert.equal(page.linuxDesk.tab, 'terminal');
  choice = 3;
  await page.openUtilityMenu();
  assert.equal(page.linuxDesk.tab, 'tasks');
  choice = 2;
  await page.openUtilityMenu();
  assert.equal(page.linuxDesk.tab, 'script', 'Open the editor directly without instantiating a terminal');
  assert.deepEqual(opened, ['browser', false]);
  assert.deepEqual(routes, ['linux-console']);
  const files = [];
  page.openFiles = path => files.push(path);
  page.workspaceOwnerId = 'hidden-editor';
  page.openLinuxFiles('page', 'result.csv');
  assert.deepEqual(routes, ['linux-console', 'linux-files']);
  page.closeLinuxFiles({ fromSheet: false });
  assert.deepEqual(routes, ['linux-console'], 'An output preview returns directly to the running phone workbench');
  assert.equal(page.linuxDesk.tab, 'script');
  routes.length = 0;
  page.linuxSheetOpen = true;
  page.openLinuxFiles('sheet', 'result.csv');
  assert.equal(page.linuxSheetOpen, false);
  page.closeLinuxFiles({ fromSheet: true });
  assert.equal(page.linuxSheetOpen, true, 'A chat receipt returns to its sheet');
  page.linuxSheetOpen = false;
  const Card = probe('views/LinuxToolRow','ComposerLinuxCard',['updateServer','live','title','status'],{
    t:value=>value,linuxRuntime,...load('viewmodel/LinuxWorkbenchState')
  });
  page.app.active.id = 'conversation';
  page.app.activeWorkspaceId = 'workspace';
  const card = Object.assign(new Card(), {thread:page.app.active, workspaceId:'workspace'});
  const notices=[];
  page.linuxNotice = text => notices.push(text);
  page.linuxDesk.bind('conversation','workspace');
  const execution={call:{id:'web-1'},status:'running'};
  page.linuxDesk.start(execution,true,'server.js',8092,8000);
  runtime.running={id:7,threadId:'conversation',workspaceId:'workspace',kind:'web',callId:'web-1'};
  card.updateServer();
  assert.equal(card.title(),'正在启动 Web 应用');
  page.inspectLinuxWeb(7);
  assert.equal(page.linuxDesk.selected,execution);
  assert.equal(page.linuxSheetOpen,true);
  assert.equal(page.linuxWebSheet,true,'Show progress before the port opens in a full-height phone sheet');
  runtime.webAddress='http://127.0.0.1:8092/';
  card.updateServer();
  assert.equal(card.title(),'Web 应用运行中');
  card.workspaceId='other';
  assert.equal(card.live(),false);
  card.workspaceId='workspace';
  runtime.stopping=true;
  card.updateServer();
  assert.equal(card.live(),false);
  page.linuxSheetOpen=false;
  page.inspectLinuxWeb(7);
  assert.equal(page.linuxSheetOpen,false);
  assert.deepEqual(notices,['Web 应用已停止。']);
  page.desktop = true;
  page.largeScreen = true;
  page.openLinuxFiles('detail', 'result.csv');
  assert.deepEqual(files, ['result.csv'], 'Wide panes reuse the workspace tab without changing navigation');
  const commands = page.desktopCommands();
  for (const action of ['focus', 'model', 'linux-console', 'linux-script']) assert.ok(commands.some(item => item.action === action));
  assert.equal(desktopCommandResults(commands, '> Work', [], [], '')[0].action, 'model');
  const [terminal] = desktopCommandResults(commands, '> Linux', [], [], '');
  assert.equal(terminal.action, 'linux-console');
  await page.runDesktopCommand(terminal);
  assert.equal(page.linuxDesk.tab, 'terminal');
  assert.deepEqual(routes, []);
  assert.deepEqual(docked, ['linux']);
  const [editor] = desktopCommandResults(commands, '> Python', [], [], '');
  assert.equal(editor.action, 'linux-script');
  await page.runDesktopCommand(editor);
  assert.equal(page.linuxDesk.tab, 'script');
  page.desktop = false;
  page.openLinuxConsole();
  assert.deepEqual(docked, ['linux', 'linux', 'linux']);
  assert.equal(page.linuxDesk.tab, 'terminal');
  page.detailMaximized = true;
  page.detailTabVisible = tab => tab === 'linux';
  page.linuxDesk.tab = 'script';
  page.manageLinux('detail');
  assert.equal(page.rootSection, 'settings', 'sandbox management must cover a maximized workbench');
  assert.equal(page.settingsSection, 'tools');
  assert.deepEqual(routes, ['sandbox-management']);
  assert.equal(page.linuxDesk.tab, 'script');
  page.openLinuxConsole('terminal', true);
  assert.deepEqual(routes, [], 'the terminal shortcut must return to the same dock');
  assert.equal(page.linuxDesk.tab, 'terminal');
  assert.equal(page.detailMaximized, true);
  routes.push('sandbox-management');
  page.openLinuxConsole();
  assert.deepEqual(routes, ['sandbox-management', 'linux-console']);
  console.log('PASS Linux is docked on tablets and desktops and stays in phone or settings navigation otherwise');
}

// The tablet plus opens the add menu in place, while the phone opens a sheet.
const addAt = chatSource.indexOf("'add-attachment'");
assert.ok(addAt > 0, 'Locate the emitted composer add trigger');
const addSource = chatSource.slice(addAt - 1200, addAt + 2200);
assert.match(addSource, /this\.showPlusMenu = !this\.showPlusMenu;/, 'The add trigger toggles the tablet menu');
assert.match(addSource, /__Common__\.bindPopup\(this\.showPlusMenu, \{ builder: \{ builder: this\.plusMenu\.bind\(this\) \}/,
  'The add trigger owns the menu popup');
assert.match(addSource, /this\.showPlus = true;/, 'Phones keep the existing add sheet');
const plusRootAt = chatSource.indexOf('plusRootPane(parent = null)');
assert.ok(plusRootAt > 0, 'Locate the emitted add root pane');
const plusRoot = chatSource.slice(plusRootAt, plusRootAt + 12000);
for (const id of ['plus-menu-photo', 'plus-menu-camera', 'plus-menu-text', 'plus-menu-drawing', 'plus-menu-workspace',
  'plus-menu-reference']) {
  assert.ok(plusRoot.includes("'" + id + "'"), 'The add menu keeps ' + id);
}
assert.ok(!plusRoot.includes("'plus-menu-memory'") && !plusRoot.includes("'plus-menu-team'"));
assert.doesNotMatch(chatSource, /plus-menu-templates|manage-templates|use-template-/,
  'Neither composer menu exposes retired prompt templates');
assert.ok(chatSource.includes('plusMenuRow(icon: Resource'), 'Rows share one compact geometry');
console.log('PASS emitted composer plus opens the tablet add menu or phone sheet');

// The docked column exposes files and the browser as tabs: the header toggle
// opens the launcher, the strip adds/closes/activates chips, and the closed host
// can never cover the page. The tool sheet reserves the navigation inset.
const compiledRoot = path.join(root, 'entry/build/default/cache/default/default@CompileArkTS/esmodule/debug/entry/src/main/ets');
const indexSource = fs.readFileSync(path.join(compiledRoot, 'pages/Index.ts'), 'utf8');
// The permanent tablet title occupies its own layout space. Phone scrolling
// still uses the overlay title and its matching message-list inset.
const titleTree = ts.createSourceFile('Index.ts', indexSource, ts.ScriptTarget.Latest, true);
let titleOptions;
const chatInsets = [];
function visitTitle(node) {
  if (ts.isCallExpression(node) && node.expression.getText(titleTree) === 'Navigation.title') {
    titleOptions = node.arguments[1].getText(titleTree);
  }
  if (ts.isPropertyAssignment(node) && node.name.getText(titleTree) === 'topInset') {
    chatInsets.push(node.initializer.getText(titleTree));
  }
  ts.forEachChild(node, visitTitle);
}
visitTitle(titleTree); assert.ok(titleOptions); assert.ok(chatInsets.length >= 2);
const titleProbe = vm.runInNewContext(`(function() {return {options: (${titleOptions}), insets: [${chatInsets.join(',')}]};})`,
  {BarStyle: {STANDARD:'standard',STACK:'stack'},Color:{Transparent:'transparent'},CHAT_HEADER_HEIGHT:56});
for (const largeScreen of [false, true]) {
  for (const width of [360,600,839,840,1116,1600]) {
    const actual = titleProbe.call({ largeScreen, windowWidth: width, appearance: { noMaterial: {} } });
    assert.equal(actual.options.barStyle, largeScreen || width >= 840 ? 'standard' : 'stack');
    assert.ok(actual.insets.every(inset => inset === (largeScreen || width >= 840 ? 0 : 56)),
      'Initial and updated ChatPanel props must match the native title layout');
  }
}
console.log('PASS PC and tablet titles reserve space; phone overlay keeps its matching content inset');
assert.ok(indexSource.includes("'workbench-toggle-detail'"), 'The header exposes the side panel toggle');
assert.match(indexSource, /DetailTabs\(this, \{ tabs: this\.detailTabItems\(\), active: this\.currentDetailTab\(\)/,
  'The strip receives the available tabs and the current one');
assert.match(indexSource, /new DetailLauncher\(this, \{ [^}]*onFiles:/, 'The empty column offers the two entry choices');
assert.match(indexSource, /Visibility\.Hidden/, 'A closed detail host cannot cover the page');
const tabsSource = fs.readFileSync(path.join(compiledRoot, 'views/DetailTabs.ts'), 'utf8');
for (const token of ["'detail-tab-' + tab.id", "'detail-tab-close-' + tab.id", "'detail-add-tab'", "'detail-add-files'",
  "'detail-add-browser'", "'detail-collapse'", "'detail-switch-tab'", "'detail-close-active'"]) {
  assert.ok(tabsSource.includes(token), 'The strip keeps ' + token);
}
const trailing = tabsSource.slice(tabsSource.indexOf('trailingControls('), tabsSource.lastIndexOf('dockedBar('));
assert.ok(trailing.indexOf("'detail-collapse'") < trailing.indexOf("'detail-add-tab'") &&
  trailing.indexOf("'detail-add-tab'") < trailing.indexOf("'detail-toggle-maximized'"),
  'The collapse button cannot displace Add or Restore on maximization');
const Tabs = probe('views/DetailTabs', 'DetailTabs', ['useTabPicker', 'tabFocus', 'labelWidth', 'closeVisible'], { TAB_LABEL_WIDTH: 150 });
const tabs = Object.assign(new Tabs(), { tabs: [{ id: 'files' }, { id: 'preview' }], stripWidth: 320, showMaximize: true, showCollapse: false, touch: false });
assert.equal(tabs.useTabPicker(), true, 'A narrow dock shows an explicit picker even when the window is wide');
tabs.stripWidth = 406;
assert.equal(tabs.useTabPicker(), false, 'Two compact desktop tabs fit in a standard dock');
const compactLabels = tabs.labelWidth();
assert.ok(compactLabels > 56 && compactLabels < 150);
tabs.active = 'files';
assert.equal(tabs.closeVisible('files'), true);
assert.equal(tabs.closeVisible('preview'), false);
tabs.hoveredTab = 'preview';
assert.equal(tabs.closeVisible('preview'), true);
assert.equal(tabs.labelWidth(), compactLabels);
tabs.touch = true;
assert.equal(tabs.closeVisible('preview'), false);
assert.equal(tabs.useTabPicker(), true, 'Touch tabs keep a larger target and their picker');
tabs.touch = false;
tabs.stripWidth = 720;
assert.equal(tabs.useTabPicker(), false);
assert.equal(tabs.tabFocus('files').right, 'detail-tab-preview');
assert.equal(tabs.tabFocus('preview').left, 'detail-tab-files');
const launcherSource = fs.readFileSync(path.join(compiledRoot, 'views/DetailLauncher.ts'), 'utf8');
assert.ok(launcherSource.includes("'detail-launcher-files'"));
assert.ok(launcherSource.includes("'detail-launcher-browser'"));
assert.ok(launcherSource.includes("'detail-launcher-close'"));
const toolScopeSource = fs.readFileSync(path.join(compiledRoot, 'views/ToolScopePanel.ts'), 'utf8');
assert.match(toolScopeSource, /systemInsets/, 'The tool sheet reads the navigation inset');
assert.match(toolScopeSource, /Space\.lg \+ this\.insetBottom/, 'The last capability clears the navigation indicator');
assert.match(toolScopeSource, /embedded: true/, 'The capability list joins the sheet\'s single scroll surface');
assert.match(toolScopeSource, /Scroll\.create\(\)/, 'The tool scope has one outer scroll region');
assert.match(indexSource, /Column\.backgroundColor\(this\.workbench\(\)\.docked \? [^\n;]+ : Color\.Transparent\)/,
  'The outgoing full-screen panel must reveal the chat, even while the host is retained');
assert.match(indexSource, /detailReveal/, 'The column reveal drives one shared animation');
assert.match(indexSource, /this\.detailGeometry\(\)\.detailWidth \* this\.detailReveal/, 'The chat spacer follows the column reveal');
assert.match(indexSource, /this\.windowWidth - this\.detailGeometry\(\)\.detailWidth \* this\.detailReveal/, 'The panel slides from the right edge');
assert.match(indexSource, /this\.desktop \? Motion\.desktop : open \? Motion\.medium : Motion\.fast/, 'The free window uses a short pane transition');
assert.match(indexSource, /detailClosingLauncher/, 'The empty launcher stays visible while the column closes');

// Both long sheets are modal cards: a visible mask dismisses on an outside tap,
// a fixed large detent bounds the scroll viewport, and the content reserves the
// navigation inset. The capability sheet also uses one scroll surface.
assert.ok(indexSource.includes("preferType: this.windowWidth >= 840 ? SheetType.CENTER : SheetType.BOTTOM"));
assert.ok(indexSource.includes("maskColor: '#33000000'"));
assert.ok(indexSource.includes("detents: this.app.active.agentMode === 'custom' ? [SheetSize.LARGE] : undefined"));
assert.ok(chatSource.includes("preferType: this.workbench ? SheetType.CENTER : SheetType.BOTTOM"));
assert.ok(chatSource.includes('detentSelection: SheetSize.LARGE'));
assert.ok(chatSource.includes('detents: this.shortDesktopWindow() ? [SheetSize.LARGE]'),
  'A short 2in1 window must have room for the memory field, scope picker and save controls in bottom-sheet mode');
assert.ok(chatSource.includes("maskColor: '#33000000'"));
assert.match(chatSource, /contextSheet\.call\(this\)/);
console.log('PASS emitted side-panel tabs, launcher entries and modal inset-safe sheets');

const { DesktopCommandItem, desktopCommandResults } = sourceModule('entry/src/main/ets/model/DesktopCommandPalette.ets', {
  require: id => { assert.equal(id, './ThreadSuggestions'); return sourceModule('entry/src/main/ets/model/ThreadSuggestions.ets'); }
});
const commands = [new DesktopCommandItem('files', 'Workspace files'), new DesktopCommandItem('settings', 'Settings')];
commands[0].shortcut = 'Ctrl+Shift+F';
const threads = [
  { id: 'older', displayTitle: 'Earlier chat', updatedAt: 1, messages: [{ id: 'first', content: 'Workspace notes' }] },
  { id: 'current', displayTitle: 'Workspace plan', updatedAt: 2, projectId: 'project', messages: [{ id: 'second', content: 'Workspace plan' }] }
];
const projects = [{ id: 'project', name: 'Tinybot' }];
const results = query => desktopCommandResults(commands, query, threads, projects, 'Standalone');
assert.deepEqual(Array.from(results(''), item => item.id), ['current', 'older', 'files', 'settings']);
assert.deepEqual(Array.from(results(' >  work'), item => item.id), ['files']);
assert.deepEqual(Array.from(results('> ctrl + shift + f'), item => item.id), ['files']);
const matches = results('Workspace');
assert.deepEqual(Array.from(matches, item => item.id), ['files', 'current', 'older']);
assert.equal(matches[1].detail, 'Tinybot');
assert.equal(matches[1].messageId, '', 'Title matches open the conversation');
assert.equal(matches[2].messageId, 'first', 'Content matches jump to the message');
assert.equal(matches[2].query, 'workspace');
assert.equal(matches[2].excerpt, 'Workspace notes');
const manyChats = Array.from({ length: 1000 }, (_, i) => ({ id: 'chat-' + i, updatedAt: (i * 79) % 29,
  displayTitle: i >= 980 ? 'Workspace title' : 'Body hit', get messages() { throw Error('Do not hydrate hidden results'); } }));
const resolved = [];
const visible = desktopCommandResults(commands, 'workspace', manyChats, [], 'Standalone', thread => {
  resolved.push(thread.id);
  return { messageId: 'message-' + thread.id, excerpt: 'Workspace notes' };
});
assert.equal(visible.length, 24);
assert.equal(visible[0].id, 'files');
assert.deepEqual(Array.from(visible.slice(1, 21), item => item.id), manyChats.slice(-20).map(row => row.id));
assert.deepEqual(resolved, ['chat-0', 'chat-1', 'chat-2'], 'Only visible body hits need excerpts');
const recents = desktopCommandResults([], '', manyChats, [], 'Standalone');
assert.deepEqual(Array.from(recents, item => item.id),
  manyChats.slice().sort((a, b) => b.updatedAt - a.updatedAt).slice(0, 6).map(row => row.id));
assert.equal(manyChats[0].id, 'chat-0', 'Opening recent chats never reorders the sidebar');

const paletteKey = { KEYCODE_ESCAPE: 1, KEYCODE_DPAD_UP: 2, KEYCODE_DPAD_DOWN: 3, KEYCODE_PAGE_UP: 4, KEYCODE_PAGE_DOWN: 5 };
const inputKeys = { ...paletteKey, KEYCODE_ENTER: 101, KEYCODE_NUMPAD_ENTER: 102 };
const { resultStep, handleDraftEnter, shortcutGroups } = sourceModule('entry/src/main/ets/common/KeyboardShortcuts.ets', {
  require: () => ({ KeyCode: inputKeys, t: value => value }), KeyType: { Down: 'down' }, ModifierKey: {}, FunctionKey: {}
});
const inputs = [];
function pressDraft(modifiers, afterIme = false, composing = false, extra = {}) {
  const event = { type: 'down', keyCode: inputKeys.KEYCODE_ENTER, getModifierKeyState: keys => keys.every(k => modifiers.includes(k)), ...extra };
  const editor = { getSelection: () => ({ start: 4, end: 8 }), deleteText: range => inputs.push(['delete', range.start, range.end]),
    addText: (text, options) => inputs.push(['insert', text, options.offset]) };
  return handleDraftEnter(event, editor, composing, () => inputs.push('send'), afterIme ? 'afterIme' : 'beforeIme');
}
assert.equal(pressDraft([]), false);
assert.equal(pressDraft(['Shift']), false);
assert.equal(pressDraft(['Ctrl', 'Alt'], true), false);
assert.equal(pressDraft(['Alt', 'Shift'], true), false);
assert.equal(pressDraft([], true, true), false);
assert.equal(pressDraft(['Alt'], true, true), false);
assert.equal(pressDraft([], true, false, { type: 'up' }), false);
assert.equal(pressDraft([], true, false, { metaKey: 1 }), false);
assert.deepEqual(inputs, []);
assert.ok(pressDraft(['Alt']));
assert.equal(pressDraft([], true), false, 'Unmodified Return belongs to the IME, even without PreviewText');
assert.equal(pressDraft([], true, false, { keyCode: inputKeys.KEYCODE_NUMPAD_ENTER }), false);
assert.deepEqual(inputs.splice(0), ['send']);
assert.equal(pressDraft(['Ctrl'], true), false);
assert.equal(pressDraft(['Alt'], true), false);
for (const [modifiers, afterIme] of [[['Ctrl'], false], [['Shift'], true]]) {
  assert.ok(pressDraft(modifiers, afterIme));
  assert.deepEqual(inputs.splice(0), [['delete', 4, 8], ['insert', '\n', 4]]);
}
const enterTypes = { NEW_LINE: 8, Send: 4, Go: 2 };
const Composer = probe('views/ChatPanel', 'ChatPanel', ['submitDraft', 'canCompleteDraft', 'draftEnterType', 'editorActive'], { EnterKeyType: enterTypes });
const typing = Object.assign(new Composer(), { app: { draft: '你', active: { id: 'a' } }, thread: { id: 'a' },
  desktop: true, commandSearch: true, speechEnabled: true, composerMounted: true, completionCount: () => 0,
  canSend: () => true, chatShortcutsAvailable: () => true, send: () => inputs.push('send') });
const submit = (text, thread = 'a', type = enterTypes.Send) => {
  let kept = false;
  typing.submitDraft(thread, type, { text, keepEditableState() { kept = true; } });
  assert.ok(kept);
};
assert.equal(typing.draftEnterType(), enterTypes.NEW_LINE);
submit('你');
typing.enterToSend = true;
assert.equal(typing.draftEnterType(), enterTypes.Send);
submit('你', 'old');
submit('你hao');
for (const field of ['composerHasPreview', 'shortcutsCovered', 'voiceMode']) {
  typing[field] = true; submit('你'); typing[field] = false;
}
typing.app.generating = true; submit('你');
assert.equal(typing.draftEnterType(), enterTypes.NEW_LINE);
typing.app.generating = false;
typing.desktop = false; submit('你');
assert.deepEqual(inputs, []);
typing.desktop = true; submit('你');
assert.deepEqual(inputs.splice(0), ['send']);
typing.app.draft = '@';
typing.completionCount = () => 2;
typing.completionIndex = 1;
typing.skillSuggested = () => false;
typing.referenceSuggested = () => true;
let referenceLookups = 0;
typing.referenceMatches = () => { referenceLookups++; return [{ id: 'a' }, { id: 'b' }]; };
typing.app.referenceThread = id => inputs.push(id);
assert.equal(typing.draftEnterType(), enterTypes.Go);
submit('@');
referenceLookups = 0;
submit('@', 'a', enterTypes.Go);
assert.equal(referenceLookups, 1, 'A reference submission resolves its candidates once');
typing.referenceMatches = () => [];
submit('@', 'a', enterTypes.Go);
assert.deepEqual(inputs, ['b'], 'A committed completion must win over a stale send action');
typing.completionDismissed = '@';
assert.equal(typing.draftEnterType(), enterTypes.Send);
assert.equal(shortcutGroups('ctrl + shift + m', true, false)[0].shortcuts[0].chord, 'Ctrl+Shift+M');
assert.equal(shortcutGroups('ctrl + shift + m', false, false, true).length, 0);
assert.equal(shortcutGroups('shift+enter', true, false).length, 0);
assert.equal(shortcutGroups('shift + enter', true, true)[0].shortcuts[0].chord, 'Shift+Enter');
console.log('PASS desktop send opt-in, IME and selection-safe newlines, saved preference and matching shortcut help');
const Palette = probe('views/DesktopCommandDialog', 'DesktopCommandDialog', ['handleKey', 'choose', 'toggleCommands', 'commandsOnly'],
  { KeyCode: paletteKey, resultStep, KeyType: { Down: 'down' }, ScrollAlign: { AUTO: 'auto' } });
const { matchOffset } = sourceModule('entry/src/main/ets/model/ConversationNavigation.ets', { require: () => ({ t: text => text }) });
const ResultList = probe('views/DesktopCommandDialog', 'DesktopCommandDialog',
  ['updateQuery', 'parts', 'dialogHeight', 'resultHeight', 'secondary'],
  { t: text => text, matchOffset, desktopCommandResults, ScrollAlign: { AUTO: 'auto' }, Edge: { Top: 0 } });
const selectedRows = [], modelChoice = new DesktopCommandItem('model', '选择模型', 'DeepSeek V3.2');
modelChoice.shortcut = 'Ctrl+Shift+M';
const listState = Object.assign(new ResultList(), { desktop: true, compact: true, query: '> 模型', selected: 1,
  results: [modelChoice], commands: [], scroller: { scrollToIndex(index) { selectedRows.push(index); }, scrollEdge() {} } });
assert.equal(listState.secondary(modelChoice), 'DeepSeek V3.2');
assert.equal(listState.resultHeight(modelChoice), 52);
assert.ok(listState.dialogHeight() < 200);
assert.deepEqual(Array.from(listState.parts(modelChoice.label)), ['选择', '模型', '']);
listState.query = 'gPt';
assert.deepEqual(Array.from(listState.parts('01234😃abcdefgGPT-5.4')), ['…😃abcdefg', 'GPT', '-5.4']);
listState.compact = false; assert.equal(listState.secondary(modelChoice), '');
assert.equal(listState.resultHeight(modelChoice), 40);
listState.results = Array(24).fill(modelChoice); assert.equal(listState.dialogHeight(), 482);
const later = id => ({ id, displayTitle: 'topic-' + id, messages: [] });
Object.assign(listState, { app: { canNavigate: true, projects: [], filteredThreads: () => [later('2'), later('3')] } });
listState.updateQuery('topic'); listState.selected = 1;
listState.app.filteredThreads = needle => [later('1'), later('2'), later('3')].filter(item => item.displayTitle.includes(needle));
listState.updateQuery('topic', false);
assert.equal(listState.selected, 2); assert.equal(listState.results[2].id, '3');
assert.deepEqual(selectedRows, [2]);
listState.updateQuery('2'); assert.equal(listState.selected, 0);
console.log('PASS the palette preserves an explicit selection across deferred history hits and protects labels in narrow windows');
const Navigator = probe('views/ConversationNavigator', 'ConversationNavigator', ['handleKey', 'resetPage'],
  { KeyCode: paletteKey, resultStep, KeyType: { Down: 'down' }, ScrollAlign: { AUTO: 'auto' }, Edge: { Top: 0 }, PAGE_SIZE: 36 });
let navigatorClosed = 0;
const moves = [];
const navigator = Object.assign(new Navigator(), { selected: 0, entries: Array(65), limit: 36, visibleResults: 8,
  scroller: { scrollToIndex(i) { moves.push(i); }, scrollEdge() {} }, onClose() { navigatorClosed++; } });
const navigate = (keyCode, overrides = {}) => navigator.handleKey({ keyCode, type: 'down', stopPropagation() {}, ...overrides });
navigator.composing = true;
assert.equal(navigate(paletteKey.KEYCODE_DPAD_DOWN), false);
assert.equal(navigate(paletteKey.KEYCODE_ESCAPE), false);
navigator.composing = false;
assert.equal(navigate(paletteKey.KEYCODE_DPAD_DOWN, { getModifierKeyState: keys => keys.includes('Shift') }), false);
assert.equal(navigate(paletteKey.KEYCODE_DPAD_DOWN, { type: 'up' }), false);
assert.equal(navigate(paletteKey.KEYCODE_DPAD_DOWN), true);
assert.equal(navigate(paletteKey.KEYCODE_PAGE_DOWN), true);
navigator.selected = 35;
assert.equal(navigate(paletteKey.KEYCODE_DPAD_DOWN), true);
assert.equal(navigator.limit, 72);
assert.deepEqual(moves, [1, 9, 36]);
navigator.resetPage();
assert.equal(navigator.selected, 0);
assert.equal(navigator.limit, 36);
assert.equal(navigate(paletteKey.KEYCODE_ESCAPE), true);
assert.equal(navigatorClosed, 1);
console.log('PASS conversation results respect IME, modifiers, paging, search resets and Escape');
const chosen = [], scrolled = [];
let paletteClosed = 0;
const palette = Object.assign(new Palette(), { results: matches, selected: 0, visibleResults: 2, onChoose: item => chosen.push(item.id),
  controller: { close() { paletteClosed++; } }, scroller: { scrollToIndex(index) { scrolled.push(index); } } });
const changesToQuery = [], carets = [];
Object.assign(palette, { query: 'Tokyo', updateQuery: value => { changesToQuery.push(value); palette.query = value; },
  editor: { caretPosition: index => carets.push(index) },
  getUIContext: () => ({ getFocusController: () => ({ requestFocus: id => assert.equal(id, 'desktop-command-input') }) }) });
palette.toggleCommands(); palette.toggleCommands();
palette.composing = true; palette.toggleCommands(); palette.composing = false;
assert.deepEqual(changesToQuery, ['> Tokyo', 'Tokyo']);
assert.deepEqual(carets, [7, 5]);
const press = keyCode => palette.handleKey({ type: 'down', keyCode, stopPropagation() {} });
palette.composing = true;
assert.equal(press(paletteKey.KEYCODE_DPAD_DOWN), false, 'Arrow keys remain available to the IME during composition');
palette.composing = false;
assert.equal(press(paletteKey.KEYCODE_DPAD_DOWN), true);
assert.equal(press(paletteKey.KEYCODE_DPAD_DOWN), true);
assert.equal(press(paletteKey.KEYCODE_DPAD_DOWN), true);
assert.deepEqual(scrolled, [1, 2, 2]);
assert.equal(press(paletteKey.KEYCODE_PAGE_UP), true);
assert.equal(palette.selected, 0);
assert.equal(press(paletteKey.KEYCODE_PAGE_DOWN), true);
assert.equal(palette.selected, 2);
palette.choose(palette.results[palette.selected]);
palette.choose(palette.results[palette.selected]);
assert.deepEqual(chosen, ['older']);
assert.equal(paletteClosed, 1, 'Submitting the same result twice closes and dispatches once');

const PaletteHost = probe('pages/Index', 'Index', ['desktopCommandsAvailable', 'showDesktopCommands'], {
  WorkbenchLayout, DialogAlignment: { Center: 'center' }, Radius: {},
  CustomDialogController: class {
    constructor(options) { this.options = options; }
    open() {}
    dismiss() { this.options.onDidDisappear(); }
  }
});
let announcementsOffered = 0;
const paletteHost = Object.assign(new PaletteHost(), { largeScreen: true, foreground: true, windowWidth: 1100,
  app: { ready: true }, privacyAllowed: true, paths: { size: () => 0 }, appearance: {},
  desktopCommands: () => commands, offerAnnouncement: () => { announcementsOffered++; },
  getUIContext() { throw Error('The detached dialog cannot transfer focus to its host'); }
});
paletteHost.announcementDialog = {};
paletteHost.showDesktopCommands();
assert.equal(paletteHost.desktopCommandsDialog, undefined, 'Search waits for the announcement to close');
paletteHost.announcementDialog = undefined;
paletteHost.showDesktopCommands();
const openedDialog = paletteHost.desktopCommandsDialog;
assert.ok(openedDialog.options.autoCancel, 'Tapping outside can dismiss the modal');
assert.equal(paletteHost.desktopCommandsAvailable(), true, 'The launcher stays focusable during the modal');
paletteHost.showDesktopCommands();
assert.equal(paletteHost.desktopCommandsDialog, openedDialog, 'Repeated activation cannot open another modal');
openedDialog.dismiss();
assert.equal(paletteHost.desktopCommandsOpen, false);
assert.equal(paletteHost.desktopCommandsDialog, undefined);
assert.equal(announcementsOffered, 1);
paletteHost.showDesktopCommands();
assert.notEqual(paletteHost.desktopCommandsDialog, openedDialog, 'The toolbar can reopen search after outside dismissal');

const frames = [];
const SearchProbe = probe('views/ChatPanel', 'ChatPanel', ['messageSearchChanged'], {
  ChatLayoutFrame: class { constructor(action) { this.onFrame = action; } }
});
const chatSearch = Object.assign(new SearchProbe(), { composerMounted: true, messageSearchRequest: 0, windowUpdates: 0,
  app: { active: { id: 'current' }, searchMessageId: '' },
  getUIContext: () => ({ postFrameCallback: frame => frames.push(frame) }),
  syncMessages() { this.windowUpdates++; },
  locate() { this.located = this.app.searchMessageId; } });
chatSearch.app.searchMessageId = 'first'; chatSearch.messageSearchRequest++; chatSearch.messageSearchChanged();
chatSearch.app.searchMessageId = 'second'; chatSearch.messageSearchRequest++; chatSearch.messageSearchChanged();
frames[0].onFrame(); assert.equal(chatSearch.located, undefined);
frames[1].onFrame(); assert.equal(chatSearch.located, 'second');
assert.equal(chatSearch.windowUpdates, 2, 'Each jump prepares its transcript window before positioning');
const unopened = {
  id: 'unopened', displayTitle: 'Older conversation', updatedAt: 1,
  get messages() { throw Error('Command results must not materialize history'); }
};
const storedResult = desktopCommandResults([], 'database', [unopened], [], 'Standalone', (thread, needle) => {
  assert.equal(thread.id, 'unopened');
  assert.equal(needle, 'database');
  return { messageId: 'stored-message', excerpt: 'database results' };
})[0];
assert.equal(storedResult.messageId, 'stored-message');
assert.equal(storedResult.excerpt, 'database results');
console.log('PASS desktop command filtering, message targets and same-conversation jumps');

const dialogs = [], toasts = [];
const Editor = probe('views/WorkspacePanel', 'WorkspacePanel', ['dirty', 'fileName', 'leave', 'requestClose', 'backRequested',
  'requestedSlide', 'openRequested', 'reference', 'ownerName', 'showOwner', 'previewCaption', 'closePreview'], { t: value => value, $r: value => value });
let closed = 0, rebound = 0;
const editor = Object.assign(new Editor(), { embedded: true, busy: false, editing: true, previewing: true,
  content: 'unsaved edit', original: 'original', selected: 'note.md', directory: '', ownerWorkspaceId: 'project-one',
  app: { activeWorkspaceId: 'project-two', active: { draft: 'keep' }, setDraft() { throw Error('Cross-workspace reference'); } },
  onClose() { closed++; }, bindWorkspace() { rebound++; }, toast: text => toasts.push(text),
  getUIContext: () => ({ showAlertDialog: dialog => dialogs.push(dialog) }), appearance: {} });
editor.requestClose(); assert.equal(closed, 0); assert.equal(dialogs.length, 1);
dialogs.at(-1).primaryButton.action(); assert.equal(editor.content, 'unsaved edit'); assert.equal(closed, 0);
const workspaceFocus = [];
editor.focusWorkspaceField = id => workspaceFocus.push(id);
dialogs.at(-1).onDidDisappear();
assert.equal(workspaceFocus.length, 0, 'Returning on touch must not summon the keyboard');
editor.tabbed = true; editor.desktop = true; editor.initialPath = 'note.md'; editor.ownerProject = true;
editor.app.projects = [{ workspaceId: 'project-one', name: 'Keep this project' }];
assert.equal(editor.showOwner(), true); assert.equal(editor.ownerName(), 'Keep this project');
editor.app.activeWorkspaceId = 'project-one';
editor.openRequested(); assert.equal(dialogs.length, 1, 'An explicit link to this draft does not ask to discard it');
assert.equal(rebound, 0);
editor.ownerProject = false; editor.app.active.id = 'another-chat';
editor.app.threadIndex = { get: id => id === 'project-one' ? { id, displayTitle: 'Original conversation' } : undefined };
assert.equal(editor.showOwner(), true); assert.equal(editor.ownerName(), 'Original conversation');
assert.equal(editor.previewCaption(), '编辑中 · 未保存 · Original conversation');
editor.app.activeWorkspaceId = 'project-two';
editor.openRequested(); assert.equal(rebound, 0); assert.equal(dialogs.length, 2);
dialogs.at(-1).secondaryButton.action(); dialogs.at(-1).onDidDisappear(); assert.equal(rebound, 1);
assert.equal(workspaceFocus.length, 0, 'Discarding cannot pull focus back to a closing editor');
editor.closePreview(); dialogs.at(-1).primaryButton.action();
assert.equal(workspaceFocus.length, 0, 'The dialog owns focus until it is gone');
dialogs.at(-1).onDidDisappear(); assert.deepEqual(workspaceFocus, ['workspace-content']);
assert.equal(editor.content, 'unsaved edit');
editor.requestClose(); dialogs.at(-1).secondaryButton.action(); assert.equal(closed, 1);
editor.reference(); assert.equal(editor.app.active.draft, 'keep'); assert.equal(toasts.length, 1);
editor.busy = true; editor.requestClose(); assert.equal(closed, 1);
editor.busy = false;
editor.returnFromPreview = true;
editor.backRequested(); dialogs.at(-1).primaryButton.action();
assert.equal(editor.content, 'unsaved edit'); assert.equal(closed, 1);
editor.backRequested(); dialogs.at(-1).secondaryButton.action();
assert.equal(closed, 2, 'A direct task artifact must pass the unsaved editor guard before returning to Linux');
editor.editing = false;
editor.returnFromPreview = false;
editor.backRequested();
assert.equal(editor.previewing, false);
assert.equal(closed, 2, 'A preview opened inside a folder still goes back to the folder');
console.log('PASS unsaved editor requires explicit discard, cancel retains content, cross-workspace reference is rejected');

const { tree, cls } = emitted('views/PreviewPanel', 'PreviewPanel');
let handler;
function visit(node) {
  if (ts.isPropertyAssignment(node) && node.name.getText(tree) === 'onInteract' && node.initializer.getText(tree).includes('this.app.interactUi')) handler = node.initializer.getText(tree);
  ts.forEachChild(node, visit);
}
visit(cls); assert.ok(handler, 'Locate the actual side-preview interaction handler');
const previewExports = {};
vm.runInNewContext(compileScript('exports.bind = function() { return (' + handler + '); };'), { exports: previewExports });
let interaction;
const preview = { threadId: 'owner-thread', messageId: 'owner-message', app: { active: { id: 'different-thread' },
  interactUi(...args) { interaction = args; } } };
previewExports.bind.call(preview)('surface', { count: 2 }, 'save');
assert.equal(interaction[0], 'owner-thread'); assert.equal(interaction[1], 'owner-message');
assert.equal(interaction[2], 'surface'); assert.equal(interaction[3].count, 2);
console.log('PASS emitted side-preview interactions keep original conversation, message and surface identity');
// Run the actual emitted card render branches: an inspected preview has only one live surface.
let surfaces = 0, label, fullscreenCover, fullscreenBounds, buttonId;
let previewHeight, previewOpacity, previewHitTest, previewPadding, codeHeight, nestedScroll, highlighted, virtualizedCode;
let modeOffset, modeDuration;
let fullscreenProps;
const modeIcons = [];
const toolbarButtons = new Map();
const noopUi = new Proxy({}, { get: () => () => {} });
const captureButton = (props) => Object.assign(toolbarButtons.get(buttonId), props);
const modeRows = [];
const cardGlobals = { IS_PC: false, markdownSpanKey: load('model/Markdown').markdownSpanKey, Column: new Proxy({}, { get: (_, name) => ({
    bindContentCover: (...args) => { fullscreenCover = args; }, padding: value => { previewPadding = value; }
  })[name] || (() => {}) }),
  Row: new Proxy({}, { get: (_, name) => value => {
    if (name === 'create') { modeRows.push({}); return; }
    if (name === 'translate') { modeOffset = value.x; }
    if (['width', 'height', 'borderRadius', 'padding', 'translate'].includes(name)) { modeRows.at(-1)[name] = value; }
  } }),
  Context: { animation(value) { if (value) { modeDuration = value.duration; } } },
  Text: noopUi, Blank: noopUi, SymbolGlyph: noopUi, ForEach: noopUi, Span: noopUi, Stack: noopUi, ListItem: noopUi, Divider: noopUi,
  AnimatedIcon: class { constructor(_parent, props) { modeIcons.push(props); } },
  PreviewFullscreen: class { constructor(_parent, props) { fullscreenProps = props; } },
  ViewPU: { create() {} },
  List: new Proxy({}, { get: (_, name) => ({
    height: value => { codeHeight = value; }, nestedScroll: value => { nestedScroll = value; }
  })[name] || (() => {}) }),
  Repeat: (blocks) => {
    let build;
    return {
      each(builder) { build = builder; return this; },
      key() { return this; },
      virtualScroll() { virtualizedCode = true; return this; },
      render() { build({ item: blocks[0], index: 0 }); }
    };
  },
  If: new Proxy({}, { get: (_, name) => name === 'canRetake' ? () => false : () => {} }),
  Button: new Proxy({}, { get: (_, name) => ({
    createWithLabel: value => { label = value; },
    id: value => { buttonId = value; toolbarButtons.set(value, {}); },
    onClick: onClick => captureButton({ onClick }),
    accessibilityText: text => captureButton({ text }),
    accessibilitySelected: selected => captureButton({ selected }),
    enabled: enabled => captureButton({ enabled }),
    hoverEffect: hover => captureButton({ hover }),
    clickEffect: press => captureButton({ press })
  })[name] || (() => {}) }),
  Btn: {}, Font: {}, Space: { md: 12 }, Motion: { fast: 160, press: 'scale on press' }, HoverEffect, MODE_TARGET: 44, MODE_TRACK_RADIUS: 17, MODE_INSET: 3,
  Radius: {}, HorizontalAlign: {}, ButtonType: {}, Color: {}, ModalTransition: { NONE: 1 }, $r: value => value,
  Alignment: {}, HitTestMode: { None: 'no hit', Default: 'hit' }, EdgeEffect: {}, BarState: {}, WordBreak: {}, CopyOptions: {},
  NestedScrollMode: { SELF_FIRST: 'self first' },
  t: value => value,
  previewFullscreenMotion: (_ui, anchor, animated) => ({ anchor, animated }),
  publishedPreviewSource: preview => ({ text: preview.content, language: 'js' }),
  highlightCodeBlocks: (text, language) => { highlighted = { text, language }; return [[{ text, kind: 'syntax-keyword', url: '' }]]; },
  codeTokenColor: kind => kind,
  NodeContainer: new Proxy({}, { get: (_, name) => ({
    create: () => { surfaces++; }, height: value => { previewHeight = value; }, opacity: value => { previewOpacity = value; },
    hitTestBehavior: value => { previewHitTest = value; }, onAreaChange: callback => { fullscreenBounds = callback; }
  })[name] || (() => {}) }),
  InteractiveAnswer: class { constructor() { throw Error('A preview card must host the existing node, not create another page'); } } };
const Card = probe('views/PublishedPreviewCard', 'PublishedPreviewCard',
  ['initialRender', 'previewToolbar', 'previewModeControl', 'modeButton', 'codeView', 'loadCode', 'selectMode',
    'openFullscreen', 'closeFullscreen', 'fullscreenDidClose', 'fullscreenView'], cardGlobals);
const card = Object.assign(new Card(), { inspectable: true, inspected: false, expanded: true,
  fullscreen: false, showCode: false, inlineHeight: 0, appearance: { effectStrength: 1 },
  surface: { inlineMount: {}, entered: 0, exited: 0, enterFullscreen() { this.entered++; }, exitFullscreen() { this.exited++; } },
  preview: { id: 'preview', path: 'demo.js', content: 'const count = 0;', superseded: false },
  onInspect: () => { card.inspected = true; },
  getUIContext: () => ({}),
  observeComponentCreation2(callback) { callback(1, true); }, ifElseBranchUpdateFunction(_branch, render) { render(); },
  forEachUpdateFunction(_id, items, render) { items.forEach(render); } });
card.initialRender(); assert.equal(surfaces, 1);
const codeModeId = 'preview-mode-code-preview', liveModeId = 'preview-mode-live-preview';
assert.deepEqual([...toolbarButtons.keys()], [codeModeId, liveModeId, 'fullscreen-preview-preview']);
assert.equal(toolbarButtons.get(codeModeId).enabled, false);
assert.equal(toolbarButtons.get(codeModeId).hover, HoverEffect.None);
assert.equal(toolbarButtons.get(codeModeId).press, null);
assert.equal(toolbarButtons.get(liveModeId).hover, HoverEffect.Highlight);
assert.equal(toolbarButtons.get(liveModeId).press, 'scale on press');
assert.equal(toolbarButtons.get(liveModeId).text, '预览');
assert.equal(toolbarButtons.get(liveModeId).selected, true);
assert.equal(toolbarButtons.get(codeModeId).selected, false);
assert.deepEqual(modeIcons.slice(-2).map(icon => [icon.iconName, icon.selected]), [['code', false], ['preview', true]]);
assert.equal(modeOffset, 44); assert.equal(modeDuration, 160);
const track = modeRows.find(row => row.borderRadius === 17);
const thumb = modeRows.find(row => row.translate?.x === modeOffset);
const inset = modeRows.find(row => row.padding?.left === 3).padding.left;
assert.equal(track.borderRadius, thumb.borderRadius + inset);
assert.equal(track.height, thumb.height + inset * 2);
assert.equal(track.width / 2, thumb.width + inset * 2);
assert.equal(track.width - inset - modeOffset - thumb.width, inset);
assert.equal(modeOffset, track.width / 2);
fullscreenBounds({}, { height: 420 }); assert.equal(card.inlineHeight, 420);
card.initialRender();
assert.equal(toolbarButtons.get(codeModeId).text, '代码');
toolbarButtons.get(codeModeId).onClick(); assert.equal(card.showCode, true);
toolbarButtons.get(codeModeId).onClick(); assert.equal(card.showCode, true, 'Reselecting the current side does not switch modes');
assert.deepEqual(highlighted, { text: 'const count = 0;', language: 'js' });
surfaces = 0; card.initialRender();
assert.equal(surfaces, 1); assert.equal(previewOpacity, 0); assert.equal(previewHitTest, 'no hit');
assert.equal(previewHeight, 420); assert.equal(codeHeight, 420);
assert.equal(virtualizedCode, true);
assert.equal(previewPadding.left, 12); assert.equal(previewPadding.right, 12);
assert.equal(nestedScroll.scrollForward, 'self first'); assert.equal(nestedScroll.scrollBackward, 'self first');
assert.equal(toolbarButtons.get(codeModeId).text, '代码');
assert.equal(toolbarButtons.get(codeModeId).selected, true);
assert.equal(toolbarButtons.get(liveModeId).selected, false);
assert.equal(toolbarButtons.get(liveModeId).text, '预览');
assert.deepEqual(modeIcons.slice(-2).map(icon => [icon.iconName, icon.selected]), [['code', true], ['preview', false]]);
assert.equal(modeOffset, 0);
fullscreenBounds({}, { height: 900 }); assert.equal(card.inlineHeight, 420);
toolbarButtons.get(liveModeId).onClick();
card.appearance.effectStrength = 0;
assert.equal(card.showCode, false); card.initialRender(); assert.equal(previewHitTest, 'hit');
assert.equal(modeOffset, 44); assert.equal(modeDuration, 0);
assert.equal(toolbarButtons.get(liveModeId).hover, HoverEffect.Highlight);
assert.equal(toolbarButtons.get(liveModeId).press, null);
for (const icon of ['code', 'preview']) {
  const rest = iconPath(icon, 1, 1);
  assert.notEqual(iconPath(icon, 0.45, 1), rest);
  assert.equal(iconPath(icon, 0, 1), rest);
  assert.equal(iconPath(icon, 0.45, 0), rest);
}
console.log('PASS emitted icon segments select either mode, preserve viewport geometry, and honor disabled motion');

let dockAction;
const DesktopCard = probe('views/PublishedPreviewCard', 'PublishedPreviewCard', ['previewToolbar'], {
  ...cardGlobals, IS_PC: true, IconButton: class { constructor(_, params) { dockAction = params; } }
});
new DesktopCard().previewToolbar.call(card);
assert.equal(dockAction.compId, 'dock-preview-preview');
assert.equal(dockAction.onTap, card.onInspect);
card.inspected = true; surfaces = 0; card.initialRender(); assert.equal(surfaces, 0); assert.equal(label, '查看预览');
card.inspected = false; card.inline = true; card.expanded = false; card.inspectable = false;
card.initialRender(); assert.equal(surfaces, 1);
const fullscreenButton = toolbarButtons.get('fullscreen-preview-preview');
assert.equal(fullscreenButton.text, '全屏预览', 'Fullscreen must be available on phones without the side-panel entry');
card.appearance.effectStrength = 1;
fullscreenButton.onClick(); assert.equal(card.fullscreen, true);
surfaces = 0; card.initialRender(); assert.equal(surfaces, 1, 'The inline host must remain mounted while its page moves to fullscreen');
assert.equal(card.surface.entered, 1);
fullscreenCover[1].builder();
assert.equal(fullscreenProps.motion.anchor, 'preview-card-preview');
assert.equal(fullscreenProps.motion.animated, true);
fullscreenBounds({}, { height: 900 }); assert.equal(card.inlineHeight, 420, 'The inline placeholder must keep the chat row stable');
fullscreenCover[2].onWillDismiss(); assert.equal(card.fullscreen, true, 'System back requests the exit animation');
assert.equal(card.surface.exited, 0, 'Keep the live page in the cover until it disappears');
card.initialRender(); assert.equal(previewHeight, 420, 'The chat placeholder keeps its height during the exit');
fullscreenCover[1].builder(); assert.equal(fullscreenProps.closing, true);
fullscreenProps.onClosed(); assert.equal(card.fullscreen, false, 'Only close the cover when the exit animation ends');
card.openFullscreen(); assert.equal(card.fullscreen, false, 'Do not bind a second cover while the first native host is disappearing');
fullscreenCover[2].onDisappear(); assert.equal(card.fullscreenClosing, false); assert.equal(card.surface.exited, 1);
surfaces = 0; card.initialRender(); assert.equal(surfaces, 1, 'Closing fullscreen restores the inline preview');
console.log('PASS phone preview fullscreen entry, single live surface, stable row geometry and system-back exit');

let fullscreenHost, fullscreenExit, fullscreenArea, resizedHeight;
const previewFrames = [], previewAnimations = [];
const Fullscreen = probe('views/PreviewFullscreen', 'PreviewFullscreen',
  ['initialRender', 'host', 'aboutToAppear', 'closingChanged', 'coverScale'], {
  Column: new Proxy({}, { get: (_, name) => name === 'onAreaChange' ? callback => { fullscreenArea = callback; } : () => {} }),
  Row: noopUi, Text: noopUi, If: new Proxy({}, { get: (_, name) => name === 'canRetake' ? () => false : () => {} }),
  IconButton: class { constructor(_parent, props) { fullscreenExit = props; } },
  NodeContainer: new Proxy({}, { get: (_, name) => name === 'create' ? controller => { fullscreenHost = controller; } : () => {} }),
  InteractiveAnswer: class { constructor() { throw Error('Fullscreen must not create another page'); } },
  FontWeight: {}, TextOverflow: {}, SafeAreaType: {}, SafeAreaEdge: {}, t: value => value, $r: value => value, ViewPU: { create() {} },
  PreviewEnterFrame: class { constructor(action) { this.action = action; } onIdle() { this.action(); } },
  systemInsets: async () => [0, 0], Motion: { enter: 'enter' }, Curve: { EaseInOut: 'exit' }
});
let fullscreenCloseRequested = false, fullscreenClosed = false;
const surface = { fullscreenMount: {}, resizeFullscreen(height) { resizedHeight = height; } };
const fullscreen = Object.assign(new Fullscreen(), { title: 'Preview', surface, appearance: {},
  motion: { x: 0, y: 32, scale: 0.75, duration: 220 },
  getUIContext() { return { postFrameCallback: frame => previewFrames.push(frame), animateTo(options, apply) { previewAnimations.push(options); apply(); } }; },
  onClose() { fullscreenCloseRequested = true; }, onClosed() { fullscreenClosed = true; },
  observeComponentCreation2(callback) { callback(1, true); }, ifElseBranchUpdateFunction(_branch, render) { render(); } });
fullscreen.aboutToAppear(); assert.equal(fullscreen.coverScale(), 0.75);
fullscreen.initialRender(); assert.equal(fullscreenHost, surface.fullscreenMount);
fullscreenArea({}, { height: 520 }); assert.equal(resizedHeight, 520);
previewFrames.shift().onIdle(); assert.equal(fullscreen.coverScale(), 1); assert.equal(previewAnimations[0].duration, 220);
fullscreenExit.onTap(); assert.equal(fullscreenCloseRequested, true); assert.equal(fullscreenExit.label, '退出全屏');
fullscreen.closing = true; fullscreen.closingChanged();
assert.equal(fullscreen.coverScale(), 0.75); assert.equal(fullscreenClosed, false);
previewAnimations[1].onFinish(); assert.equal(fullscreenClosed, true);
console.log('PASS fullscreen viewer expands the live viewport and defers dismissal until the reverse animation ends');

// Exercise the emitted final-answer card arguments, including the real inspect callback.
const bubble = emitted('views/MessageBubble', 'MessageBubble');
let inlineArguments;
function findInlineCard(node) {
  if (ts.isNewExpression(node) && node.expression.getText(bubble.tree) === 'PublishedPreviewCard') {
    const args = node.arguments?.[1];
    if (args && ts.isObjectLiteralExpression(args) && args.properties.some(p => p.name?.getText(bubble.tree) === 'inline')) {
      inlineArguments = args.getText(bubble.tree);
    }
  }
  ts.forEachChild(node, findInlineCard);
}
findInlineCard(bubble.cls); assert.ok(inlineArguments, 'Locate the actual final-answer preview card');
const inlineExports = {};
vm.runInNewContext(compileScript('exports.bind = function(entry, partIndex) { return (' + inlineArguments + '); };'), { exports: inlineExports });
let inspectedTarget;
const inlineBubble = { message: { id: 'answer' }, previewInspectable: true, inspectedPreviewId: 'final-preview',
  answerParts: () => [{ preview: { id: 'final-preview' } }], onInspectPreview: (...args) => { inspectedTarget = args; } };
const inlineProps = inlineExports.bind.call(inlineBubble, { step: 0 }, 0);
assert.equal(inlineProps.inline, true); assert.equal(inlineProps.inspectable, true); assert.equal(inlineProps.inspected, true);
inlineProps.onInspect(); assert.deepEqual(inspectedTarget, ['answer', 'final-preview']);
console.log('PASS emitted final-answer preview wires side-panel availability, active identity and inspect action');


// Use the real session/runtime and a gated streaming provider, without any network or credentials.
(async () => {
  const Visits = probe('views/WindowHistory', 'WindowHistory', ['visited', 'nextVisit', 'move']);
  const history = Object.assign(new Visits(), {
    visits: [], cursor: -1, target: -1, app: { threads: ['a', 'b', 'c', 'd'].map(id => ({ id })) },
    async onOpen(id) { this.app.active = { id }; this.threadId = id; this.visited(); }
  });
  for (const id of ['a', 'b', 'c']) { await history.onOpen(id); }
  await history.move(-1);
  assert.equal(history.threadId, 'b');
  await history.move(1);
  assert.equal(history.threadId, 'c');
  history.app.threads.splice(1, 1);
  await history.move(-1);
  assert.equal(history.threadId, 'a', 'Skip deleted conversations');
  await history.onOpen('d');
  assert.equal(history.nextVisit(1), -1, 'Manual selection replaces forward history');
  history.onOpen = async () => {};
  await history.move(-1);
  assert.equal(history.target, -1, 'A failed switch does not block further navigation');
  assert.equal(history.threadId, 'd');
  console.log('PASS title bar back, forward, deletion, manual selection and failed switching');
  await testUtilityMenu();
  await testExportName();
  const { ChatViewModel } = load('viewmodel/ChatViewModel');
  const { stepPreviews } = load('model/PublishedPreview');
  const SidePreview = probe('views/PreviewPanel', 'PreviewPanel', ['message', 'previews'], { stepPreviews });
  const publishedStep = { content: '', tools: [{ status: 'complete', call: { id: 'publish', function: { name: 'publish_preview' } },
    output: JSON.stringify({ path: 'demo.html', title: 'Demo', previewId: 'pv_final', reference: '[[tinybot-preview:pv_final]]' }),
    previewContent: 'published snapshot' }] };
  const side = Object.assign(new SidePreview(), { messageId: 'answer', previewId: 'answer:publish',
    app: { active: { records: [{ id: 'answer', steps: [publishedStep], stepViews: [publishedStep] }],
      latestPreviewIds: ['answer:publish'], message(id) { return this.records.find(row => row.id === id); } } } });
  assert.equal(stepPreviews('answer', publishedStep, 0, []).length, 0, 'Referenced previews stay out of legacy cards');
  assert.equal(side.previews().length, 1); assert.equal(side.previews()[0].content, 'published snapshot');
  side.previewId = 'foreign-preview'; assert.equal(side.previews().length, 0);
  console.log('PASS emitted side panel resolves final-answer snapshots while excluding unrelated previews');
  const fixture = new Fixture(), app = new ChatViewModel();
  await app.initialize(fixture.session);
  const Chat = probe('views/ChatPanel', 'ChatPanel', ['emptyConversation', 'centeredWelcome', 'composerExpanded',
    'shortDesktopWindow', 'composerEditorSize', 'keyboardVisibleInLayout', 'composerActiveInLayout',
    'keyboardVisibilityChanged', 'updatePanelArea'], {}, ['PHONE_COMPOSER_EDITOR_MIN_HEIGHT']);
  const chat = Object.assign(new Chat(), { app, thread: app.active, workbench: true, panelHeight: 800,
    viewport: { keyboardHeight: 0 }, voiceMode: false, composerFocused: false, importing: false,
    showPlus: false, showContext: false, showReasoning: false, showQueue: false,
    hasDraft: () => app.draft.length > 0, voiceOverlayVisible: () => false });
  assert.equal(chat.centeredWelcome(), true); assert.equal(chat.composerExpanded(), true);
  const editorSize = () => ({ ...chat.composerEditorSize() });
  chat.panelHeight = 275;
  assert.deepEqual(editorSize(), { minHeight: 88, maxHeight: 160 }, 'Touch tablets keep their roomy workbench editor');
  chat.desktop = true;
  assert.equal(chat.composerExpanded(), false);
  assert.deepEqual(editorSize(), { minHeight: 44, maxHeight: 44 });
  chat.composerFocused = true;
  assert.equal(chat.composerExpanded(), true, 'Focus restores the desktop toolbar');
  assert.deepEqual(editorSize(), { minHeight: 44, maxHeight: 55 }, 'Long drafts leave part of the conversation visible');
  chat.composerFocused = false;
  const small = Object.assign(new Chat(), chat, { app: { generating: true, draft: '' }, thread: { pendingInputs: [] } });
  assert.equal(small.composerExpanded(), true, 'Keep stop and queue actions available during generation');
  small.app.generating = false; small.thread.pendingInputs.push({});
  assert.equal(small.composerExpanded(), true);
  small.thread.pendingInputs = []; small.app.draft = 'unsent';
  assert.equal(small.composerExpanded(), true);
  chat.panelHeight = 800;
  assert.deepEqual(editorSize(), { minHeight: 64, maxHeight: 160 }, 'Restoring the window restores the full desktop editor');
  chat.desktop = false; chat.workbench = false;
  assert.deepEqual(editorSize(), { minHeight: 52, maxHeight: 52 });
  console.log('PASS compact desktop composer reserves reading space while keeping draft and queue controls accessible');
  assert.equal(chat.centeredWelcome(), true, 'Phone centers the welcome and composer when there is room');
  assert.equal(chat.composerExpanded(), false, 'Phone retains its compact idle composer');
  chat.showPlus = true;
  assert.equal(chat.composerExpanded(), false, 'The attachment sheet must not move its own trigger');
  chat.showPlus = false;
  chat.showToolApprovalMode = true;
  assert.equal(chat.composerExpanded(), false, 'Opening approval below the composer does not expand the editor');
  chat.showToolApprovalMode = false;
  chat.showModelMenu = true;
  assert.equal(chat.composerExpanded(), false, 'Opening the model popup leaves the composer collapsed');
  app.busy = true;
  assert.equal(chat.centeredWelcome(), true, 'Saving a picker choice keeps the welcome layout centered');
  app.busy = false; chat.showModelMenu = false;
  chat.viewport.keyboardHeight = 300;
  assert.equal(chat.centeredWelcome(), false, 'The phone composer docks above the keyboard');
  chat.composerFocused = true;
  chat.keyboardRestingHeight = chat.panelHeight;
  chat.keyboardVisibilityChanged(true);
  chat.updatePanelArea({ width: 366, height: 456, globalPosition: { y: 39 } });
  chat.composerFocused = false;
  chat.viewport.keyboardHeight = 0;
  chat.keyboardVisibilityChanged(false);
  assert.equal(chat.keyboardVisibleInLayout(), true, 'Keep the docked presentation until ArkUI restores the viewport');
  assert.equal(chat.composerExpanded(), true, 'Do not collapse while the composer is still docked');
  chat.updatePanelArea({ width: 366, height: 800, globalPosition: { y: 39 } });
  assert.equal(chat.centeredWelcome(), true);
  assert.equal(chat.composerExpanded(), false, 'Return to the compact composer with the restored viewport');
  chat.voiceMode = true;
  assert.equal(chat.centeredWelcome(), true, 'Switching to voice keeps the phone composer centered');
  assert.equal(chat.composerExpanded(), false, 'The idle voice controls keep the compact editor footprint');
  chat.voiceOverlayVisible = () => true;
  assert.equal(chat.centeredWelcome(), true, 'Starting a hold keeps the welcome layout centered');
  assert.equal(chat.composerExpanded(), false, 'Recording keeps the compact editor footprint');
  app.setDraft('draft while recording');
  assert.equal(chat.composerExpanded(), true, 'Voice controls preserve the expanded footprint when there is a draft');
  app.setDraft('');
  chat.voiceOverlayVisible = () => false; chat.voiceMode = false;
  chat.workbench = true; app.setDraft('typed without moving the editor');
  assert.equal(chat.centeredWelcome(), true, 'Typing alone must not move the tablet editor');
  chat.viewport.keyboardHeight = 600; assert.equal(chat.centeredWelcome(), false, 'Dock above the soft keyboard');
  chat.viewport.keyboardHeight = 0; chat.panelHeight = 400; assert.equal(chat.centeredWelcome(), false, 'Short windows remain usable');
  chat.panelHeight = 800; assert.equal(chat.centeredWelcome(), true);
  chat.voiceMode = true;
  assert.equal(chat.centeredWelcome(), true, 'Voice mode keeps the welcome composer centered in a wide window');
  assert.equal(chat.composerExpanded(), true, 'Voice mode retains the wide editor footprint');
  chat.voiceMode = false; assert.equal(chat.centeredWelcome(), true);

  let started, finish, calls = 0;
  const streaming = new Promise(resolve => { started = resolve; });
  const hold = new Promise(resolve => { finish = resolve; });
  fixture.provider.stream = async (_request, cancellation, onText) => {
    calls++; onText('first'); started(); await hold; cancellation.check();
    onText('first second'); return { content: 'first second', toolCalls: [] };
  };
  app.setDraft('window resize during answer');
  const sending = app.send(() => {}); await streaming;
  chat.thread = app.active; assert.equal(chat.centeredWelcome(), false, 'The first actual turn docks the same composer');
  app.setDraft('unsent follow-up');
  const runningPage = Object.assign(new Page(), page, { app, session: fixture.session });
  const threadId = app.active.id, answerId = app.active.messages.at(-1).id;
  for (const width of [1440, 960, 500, 840, 1200, 400, 1440]) {
    runningPage.windowChanged(width);
    assert.equal(app.busy, true, 'Resizing must not stop the real runtime');
    assert.equal(app.active.id, threadId); assert.equal(app.active.messages.at(-1).id, answerId);
    assert.equal(app.active.draft, 'unsent follow-up'); assert.equal(calls, 1);
  }
  finish(); await sending; await app.flushDraft();
  assert.equal(app.busy, false); assert.equal(app.active.messages.at(-1).content, 'first second');
  const restored = await fixture.repository.load();
  assert.equal(restored.threads[0].draft, 'unsent follow-up');
  assert.equal(restored.threads[0].messages.at(-1).status, 'complete');
  console.log('PASS native welcome/composer behavior with real session: typing, keyboard, short windows, first turn, streaming and saved drafts');
})().catch(error => { console.error(error); process.exitCode = 1; });
