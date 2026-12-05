// Build first. Check that the compiler wires both execution modes into the shared ArkUI chat.
const fs = require('node:fs'), path = require('node:path'), assert = require('node:assert/strict');
const root = path.resolve(__dirname, '..');
const studio = process.env.DEVECO_STUDIO_HOME || path.join(process.env.ProgramFiles, 'Huawei/DevEco Studio');
const ts = require(path.join(studio, 'sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'));

function componentCalls(relative, name) {
  const source = path.join(root, relative + '.ets');
  const emitted = path.join(root, 'entry/build/default/cache/default/default@CompileArkTS/esmodule/debug', relative + '.ts');
  assert.ok(fs.statSync(emitted).mtimeMs >= fs.statSync(source).mtimeMs, 'Build before testing');
  const tree = ts.createSourceFile(emitted, fs.readFileSync(emitted, 'utf8'), ts.ScriptTarget.Latest, true);
  const calls = [];
  function visit(node) {
    if (ts.isNewExpression(node) && node.expression.getText(tree) === name) { calls.push(node.arguments[1].getText(tree)); }
    ts.forEachChild(node, visit);
  }
  visit(tree);
  return calls;
}

const chat = componentCalls('entry/src/main/ets/pages/Index', 'ChatPanel');
assert.equal(chat.length, 1);
assert.match(chat[0], /app: this\.visibleChat\(remote\), thread: this\.visibleChat\(remote\)\.active, remoteSession: remote/);
const bubbles = componentCalls('entry/src/main/ets/views/ChatPanel', 'MessageBubble');
assert.ok(bubbles.some(options => /message:\s*message\b/.test(options)));
assert.equal(componentCalls('entry/src/main/ets/views/DeviceGroupPanel', 'MessageBubble').length, 0);
console.log('PASS compiled shared ChatPanel and MessageBubble for both execution modes');
