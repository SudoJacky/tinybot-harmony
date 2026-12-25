// Exercise the real ability callbacks with the old context and the incoming new theme.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const { compileModule } = require('./arkts-test.cjs');
const file = path.resolve(__dirname, '../entry/src/main/ets/entryability/EntryAbility.ets');
const colors = [], failures = []; let dark = false, pc = false, tablet = false;
let privacyAllowed = false, privacyChanged;
const storage = new Map(), notificationForeground = [], transferForeground = [];
const windowEvents = { SHOWN: 1, HIDDEN: 4 };
const noOp = () => {};
const kits = {
  '../common/DeviceForm': { get IS_PC() { return pc; }, get IS_TABLET() { return tablet; }, WORKBENCH_HEADER_HEIGHT: 48 },
  '../common/ApiLevel': { ApiLevel: { sdk: 26 } },
  '../model/Diagnostics': require('./load-diagnostics.cjs'),
  '../services/NativeDiagnosticLog': { configureNativeDiagnosticLog: noOp },
  '../services/AppearancePreferences': { AppearancePreferences: { initialize: noOp, refresh: config => { dark = config.colorMode === 0; }, activate: () => { dark = ability.context.config.colorMode === 0; } } },
  '@kit.AbilityKit': {
    UIAbility: class {},
    ConfigurationConstant: { ColorMode: { COLOR_MODE_DARK: 0, COLOR_MODE_LIGHT: 1 } }
  },
  '@kit.PerformanceAnalysisKit': { hilog: { info() {}, error: (...args) => failures.push(args) } },
  '@kit.ArkUI': { window: { WindowStageLifecycleEventType: windowEvents, PixelUnit: { VP: 1 } } },
  '../services/LanguagePreferences': { LanguagePreferences: { initialize: noOp, refresh: noOp } },
  '../services/BackupDeviceState': { configureBackupPreferenceRefresh: noOp },
  '../services/AutoCloudBackup': { autoCloudBackup: { setForeground: noOp } },
  '../services/BackgroundGeneration': { backgroundGeneration: { setForeground: value => transferForeground.push(value) } },
  '../services/CompletionNotifications': { completionNotifications: { setForeground: value => notificationForeground.push(value) } },
  '../services/HostedPrivacy': { hostedPrivacy: {
    get allowed() { return privacyAllowed; },
    initialize: (_context, onChange) => { privacyChanged = onChange; }
  } },
  '../services/DeveloperDiagnostics': { DeveloperDiagnostics: { initialize: noOp, setForeground: noOp } },
  '../services/WebUiPreflight': { WebUiPreflight: { setForeground: noOp } },
  '../services/PreviewCapture': { PreviewCapture: { setForeground: noOp } },
  '../services/LaunchActions': { LaunchActions: { receive: noOp, setForeground: noOp } }
};
const exportsObject = {};
const compiled = compileModule(fs.readFileSync(file, 'utf8'));
vm.runInNewContext(compiled, { AppStorage: { get: key => storage.get(key) ?? dark, setOrCreate: (key, value) => storage.set(key, value) },
  exports: exportsObject, require: id => kits[id] }, { filename: file });
const ability = new exportsObject.default();
const backgrounds = [];
const nativeWindow = { isInFreeWindowMode: () => false, on: noOp, off: noOp,
  setWindowBackgroundColor: color => backgrounds.push(color), setWindowSystemBarProperties: properties => {
  assert.equal(properties.navigationBarColor, '#00000000');
  colors.push(properties.statusBarContentColor);
  return Promise.resolve();
} };
const stage = { loadContent: (_page, callback) => callback({ code: 0 }), getMainWindowSync: () => nativeWindow };

ability.context = { config: { colorMode: 1 } };
ability.onWindowStageCreate(stage);
assert.equal(colors.at(-1), '#000000', 'Light startup must use dark status text');
ability.onConfigurationUpdate({ colorMode: 0 });
assert.equal(colors.at(-1), '#FFFFFF', 'Dark event must override the still-light context');
ability.context.config.colorMode = 0;
ability.onConfigurationUpdate({ colorMode: 1 });
assert.equal(colors.at(-1), '#000000', 'Light event must override the still-dark context');
ability.onWindowStageCreate(stage);
assert.equal(colors.at(-1), '#FFFFFF', 'Dark startup must use light status text');
assert.deepEqual(backgrounds,['#F7F8FA','#151719','#F7F8FA','#151719']);
assert.equal(failures.length, 0);
console.log('PASS light/dark startup and both theme transitions while context.config is stale');

{
  const transient = new exportsObject.default();
  transient.context = ability.context;
  let reads = 0, complete;
  const loading = {
    getMainWindowSync: () => {
      if (++reads === 1) throw Error('window not ready');
      return nativeWindow;
    },
    loadContent: (page, callback) => { assert.equal(page, 'pages/Index'); complete = callback; }
  };
  transient.onWindowStageCreate(loading);
  assert.equal(reads, 1);
  complete({ code: 0 });
  assert.equal(reads, 2, 'retry a failed lookup once when the stage reports content ready');
  assert.equal(transient.mainWindow, nativeWindow);
  transient.onWindowStageWillDestroy(loading);
  reads = 0;
  transient.onWindowStageCreate(loading);
  transient.onWindowStageWillDestroy(loading);
  complete({ code: 0 });
  assert.equal(reads, 1, 'a stale load callback cannot attach listeners to a destroyed window');
  console.log('PASS delayed window availability and teardown before page readiness');
}

async function checkPcWindow() {
  pc = true;
  let listener, statusListener, titleListener, limits, freeWindow = true;
  const decorations = [];
  let rect = { width: 120, right: 9.5, top: 4, height: 40 };
  const pcStage = {
    ...stage,
    on(event, callback) { assert.equal(event, 'windowStageLifecycleEvent'); listener = callback; },
    off(event, callback) { assert.equal(event, 'windowStageLifecycleEvent'); assert.equal(callback, listener); listener = undefined; },
    getMainWindowSync: () => ({
      ...nativeWindow,
      isInFreeWindowMode: () => freeWindow,
      on(event, callback) {
        if (event === 'windowTitleButtonRectChange') { titleListener = callback; return; }
        assert.equal(event, 'windowStatusChange'); statusListener = callback;
      },
      off(event, callback) {
        if (event === 'windowTitleButtonRectChange') { assert.equal(callback, titleListener); titleListener = undefined; return; }
        assert.equal(event, 'windowStatusChange'); assert.equal(callback, statusListener); statusListener = undefined;
      },
      getTitleButtonRect() { return rect; },
      setWindowDecorHeight(height) { decorations.push(height); },
      setWindowDecorVisible(visible) { decorations.push(visible); },
      async setWindowLimits(value) { limits = { ...value }; return value; }
    })
  };
  ability.onCreate({}, {});
  ability.onWindowStageCreate(pcStage);
  ability.onForeground();
  assert.deepEqual(notificationForeground, [], 'Notifications must wait for privacy consent');
  assert.deepEqual(transferForeground, [], 'Background services must wait for privacy consent');
  privacyAllowed = true;
  privacyChanged(true);
  await Promise.resolve();
  assert.deepEqual(limits, { minWidth: 360, minHeight: 360, pixelUnit: 1 });
  assert.equal(storage.get('tinybot.freeWindow'), true);
  assert.deepEqual(decorations, [48, false]);
  assert.equal(storage.get('tinybot.windowButtonInset'), 130, 'Round up the right edge in vp');
  titleListener({ width: 0, height: 0, right: 12 });
  assert.equal(storage.get('tinybot.windowButtonInset'), 0, 'Fullscreen has no permanent caption buttons');
  rect = { ...rect, width: 104 };
  titleListener(rect);
  assert.equal(storage.get('tinybot.windowButtonInset'), 114);
  freeWindow = false; statusListener();
  assert.equal(storage.get('tinybot.freeWindow'), false);
  listener(windowEvents.HIDDEN);
  assert.equal(storage.get('tinybot.pcWindowVisible'), false);
  assert.equal(storage.get('tinybot.foreground'), true);
  assert.equal(notificationForeground.at(-1), false);
  listener(windowEvents.SHOWN);
  assert.equal(storage.get('tinybot.pcWindowVisible'), true);
  assert.equal(notificationForeground.at(-1), true);
  assert.deepEqual(transferForeground, [true], 'Window visibility must not put active transfers in the background');
  ability.onWindowStageWillDestroy(pcStage);
  assert.equal(listener, undefined);
  assert.equal(statusListener, undefined);
  assert.equal(titleListener, undefined);
  assert.equal(storage.get('tinybot.windowButtonInset'), 0);
  pc = false; tablet = true;
  ability.onWindowStageCreate(pcStage);
  assert.equal(storage.get('tinybot.windowButtonInset'), 0, 'A normal tablet keeps the existing navigation bar');
  freeWindow = true; statusListener();
  assert.equal(storage.get('tinybot.windowButtonInset'), 114);
  freeWindow = false; statusListener();
  assert.equal(storage.get('tinybot.windowButtonInset'), 0);
  ability.onWindowStageWillDestroy(pcStage);
  assert.equal(titleListener, undefined);
  console.log('PASS PC window limits, visibility, completion notification routing, and listener teardown');
}
checkPcWindow().catch(error => { console.error(error); process.exitCode = 1; });
