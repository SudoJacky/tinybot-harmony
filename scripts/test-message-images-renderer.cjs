// Run after devecocli build. Replay emitted image properties and native modal ownership.
// This checks the real call sites; it does not simulate native image painting.
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm'), assert = require('node:assert/strict');
const { ts, compileScript } = require('./arkts-test.cjs');
const root = path.resolve(__dirname, '..');
const compile = text => compileScript(text);
function component(name) {
  const relative = 'entry/src/main/ets/views/' + name;
  const source = path.join(root, relative + '.ets');
  const emitted = path.join(root, 'entry/build/default/cache/default/default@CompileArkTS/esmodule/debug', relative + '.ts');
  assert.ok(fs.statSync(emitted).mtimeMs >= fs.statSync(source).mtimeMs, 'Rebuild ' + name);
  const tree = ts.createSourceFile(emitted, fs.readFileSync(emitted, 'utf8'), ts.ScriptTarget.Latest, true);
  const value = tree.statements.find(node => ts.isClassDeclaration(node) && node.name.text === name);
  return { tree, method: name => value.members.find(node => node.name?.getText(tree) === name) };
}
const bubble = component('MessageBubble'), composer = component('ChatPanel');
const image = { id: 'drawing', name: 'Sketch.jpg', path: 'drawing.jpg', mime: 'image/jpeg' };
const attachmentPath = value => '/attachments/' + value.path;
let painted;
const uiImage = new Proxy({}, { get: (_, property) => value => { painted[property] = value; } });
const previewErrors = [];
const scope = { exports: {}, Diagnostics: { log: (...args) => previewErrors.push(args[2]) }, Image: uiImage, ImageFit: { Cover: 'cover', Contain: 'contain' }, Radius: {},
  Attachments: { path: attachmentPath }, TransitionEffect: { OPACITY: 'fade' },
  Motion: { medium: 220, fast: 160, desktop: 120, standard: 'standard' } };
const previewMethods = ['imageAnchor', 'sharedImageId', 'preview', 'previewAnchorVisible', 'closePreview'];
vm.runInNewContext(compile(`exports.Preview = class { ${previewMethods.map(method => bubble.method(method).getText(bubble.tree)).join('\n')} };`), scope);
const animations = [];
let thumbnailY = 40;
function imagePreview(strength) {
  return Object.assign(new scope.exports.Preview(), {
    message: { id: 'message-1' }, appearance: { effectStrength: strength }, previewing: false, previewAnchorId: '',
    getUIContext: () => ({
      animateTo(options, apply) { animations.push(options); apply(); },
      getComponentUtils: () => ({ getRectangleById: id => id === 'message-list'
        ? { size: { width: 300, height: 400 }, windowOffset: { x: 0, y: 20 } }
        : thumbnailY === undefined ? undefined : { size: { width: 100, height: 100 }, windowOffset: { x: 10, y: thumbnailY } } })
    })
  });
}
function callbacks(comp, method, matches) {
  const result = [];
  function visit(node) {
    if (ts.isCallExpression(node) && node.expression.getText(comp.tree) === 'this.observeComponentCreation2') {
      const callback = node.arguments[0];
      if (ts.isArrowFunction(callback) && callback.body.statements.some(statement => matches(statement.getText(comp.tree)))) {
        result.push(callback.getText(comp.tree));
      }
    }
    ts.forEachChild(node, visit);
  }
  visit(comp.method(method));
  return result;
}
const imageCallbacks = (comp, method) => callbacks(comp, method, text => text.startsWith('Image.create(') && text.includes('Attachments.path'));
function replay(callback, view) {
  vm.runInNewContext(compile(`exports.render = function(item) { (${callback})(1, true); };`), scope);
  scope.exports.render.call(view, image);
}
const sent = imageCallbacks(bubble, 'userMessage');
assert.ok(sent.length >= 2, 'Exercise single and multiple sent images');
const failures = [];
for (const callback of sent) {
  painted = {};
  const view = Object.assign(imagePreview(1), { images: () => [image] });
  replay(callback, view);
  assert.equal(painted.create, 'file://' + attachmentPath(image));
  painted.onClick();
  assert.equal(view.previewing, true, 'Sent attachment opens the preview');
  assert.equal(view.previewPath, attachmentPath(image));
  assert.equal(view.previewAnchorId, painted.id, 'Only the pressed thumbnail is paired with the full-screen image');
  assert.equal(view.sharedImageId({ id: 'another-image' }, 'message'), '');
  replay(callback, view);
  assert.equal(painted.geometryTransition, painted.id);
  assert.equal(animations.pop().duration, 220);
  view.closePreview();
  const closing = animations.pop();
  assert.equal(closing.duration, 160);
  assert.equal(view.previewAnchorId, painted.id, 'Keep the geometry pair through the reverse animation');
  closing.onFinish();
  assert.equal(view.previewAnchorId, '');
  if (painted.objectFit !== 'contain') failures.push('Sent attachment crops ink with ' + painted.objectFit);
}
for (const [strength, zoomed, y] of [[1, false, undefined], [1, false, 600], [1, true, 40], [0.35, false, 40], [0, false, 40]]) {
  thumbnailY = y;
  const preview = imagePreview(strength);
  preview.preview(image, 'message');
  preview.previewZoomed = zoomed;
  preview.closePreview();
  assert.equal(preview.previewAnchorId, '', 'A missing anchor, zoomed image or reduced motion uses no geometry pair');
  assert.deepEqual(animations.splice(0).map(options => options.duration),
    strength === 0 ? [] : strength === 0.35 ? [120, 120] : [220, 160]);
}
for (const missing of ['message-list', 'thumbnail', 'components']) {
  const preview = imagePreview(1);
  preview.preview(image, 'message');
  const ui = preview.getUIContext();
  preview.getUIContext = () => ({ ...ui, getComponentUtils() {
    if (missing === 'components') throw Error('detached');
    return { getRectangleById(id) {
      if ((id === 'message-list') === (missing === 'message-list')) throw Error('missing ' + id);
      return ui.getComponentUtils().getRectangleById(id);
    } };
  } });
  preview.closePreview();
  assert.equal(preview.previewing, false);
  assert.equal(preview.previewAnchorId, '');
  assert.equal(animations.splice(0).at(-1).duration, 160);
}
assert.deepEqual(previewErrors, Array(3).fill('preview_measure_failed'));
const thumbnails = imageCallbacks(composer, 'attachmentThumbnail');
assert.equal(thumbnails.length, 1, 'Exercise the shared draft thumbnail');
painted = {};
replay(thumbnails[0], {});
assert.equal(painted.create, 'file://' + attachmentPath(image));
assert.equal(painted.objectFit, 'cover', 'Draft thumbnails fill the tile');
Object.assign(scope, { Button: uiImage, ButtonType: {}, Color: {} });
vm.runInNewContext(compile(`exports.previewDraft = function(item) ${composer.method('previewAttachment').body.getText(composer.tree)};`), scope);
for (const method of ['singleAttachment', 'floatingAttachment']) {
  const previews = callbacks(composer, method, text => text.startsWith('Button.onClick(') && text.includes('previewAttachment(item)'));
  assert.equal(previews.length, 1, method + ' has a preview button');
  const view = { previewAttachment: scope.exports.previewDraft, previewing: false };
  painted = {};
  replay(previews[0], view);
  painted.onClick();
  assert.equal(view.previewing, true);
  assert.equal(view.previewPath, attachmentPath(image));
}

// API 26 removes an open cover when a closed sheet binds to the same native node.
const bindings = bubble.method('initialRender').body.statements.filter(node =>
  /bindContentCover|bindSheet/.test(node.getText(bubble.tree))).map(node => node.getText(bubble.tree)).join('\n');
let owner = 0, cover, sheet;
const overlayUi = new Proxy({}, { get: (_, name) => (...args) => {
  const binding = args[0];
  if (name === 'bindContentCover') {
    if (binding.value) cover = { owner, binding, options: args[2] };
    else if (cover?.owner === owner) cover = undefined;
  }
  if (name === 'bindSheet') {
    if (!binding.value && cover?.owner === owner) cover = undefined;
    if (binding.value) sheet = { owner, binding };
    else if (sheet?.owner === owner) sheet = undefined;
  }
} });
const overlays = { exports: {}, Radius: { sheet: {} }, Column: overlayUi, ModalTransition: {}, ResponseType: {}, SheetType: {}, IS_PC: false, $r: value => value };
vm.runInNewContext(compile(`exports.bind = function() { ${bindings} };`), overlays);
const view = Object.assign(imagePreview(0), { previewing: true, documentOpen: false, actions() {},
  observeComponentCreation2(callback) { callback(++owner, false); } });
const render = () => { owner = 0; overlays.exports.bind.call(view); };
render();
if (!cover) failures.push('closed document sheet dismisses the image preview');
else {
  render(); assert.ok(cover, 'State updates keep the image preview open');
  cover.options.onWillDismiss(); render(); assert.equal(cover, undefined, 'Back dismisses preview through the same transition');
  view.documentOpen = true; render(); assert.ok(sheet, 'Document preview still opens');
  sheet.binding.changeEvent(false); render(); assert.equal(sheet, undefined, 'Document preview dismisses');
  view.previewing = true; render(); assert.ok(cover, 'Image preview reopens after a document');
}
assert.deepEqual(failures, []);
console.log('PASS shared image transitions, offscreen and reduced-motion closes, draft previews and modal ownership');
