// Build first. Check that the compiler wires both execution modes into the shared ArkUI chat.
const fs = require('node:fs'), path = require('node:path'), assert = require('node:assert/strict');
const root = path.resolve(__dirname, '..');
const studio = process.env.DEVECO_STUDIO_HOME || path.join(process.env.ProgramFiles, 'Huawei/DevEco Studio');
const ts = require(path.join(studio, 'sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'));

function compiledTree(relative) {
  const source = path.join(root, relative + '.ets');
  const emitted = path.join(root, 'entry/build/default/cache/default/default@CompileArkTS/esmodule/debug', relative + '.ts');
  assert.ok(fs.statSync(emitted).mtimeMs >= fs.statSync(source).mtimeMs, 'Build before testing');
  return ts.createSourceFile(emitted, fs.readFileSync(emitted, 'utf8'), ts.ScriptTarget.Latest, true);
}

function componentCalls(relative, name) {
  const tree = compiledTree(relative);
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

const index = compiledTree('entry/src/main/ets/pages/Index');
const header = index.statements.find((node) => ts.isClassDeclaration(node) && node.name.text === 'Index');
const executionButton = header.members.find((node) => node.name?.getText(index) === 'executionButton');
let condition;
function findVisibility(node) {
  if (ts.isIfStatement(node) && node.expression.getText(index).includes('deviceGroup.online')) condition = node.expression.getText(index);
  ts.forEachChild(node, findVisibility);
}
findVisibility(executionButton);
assert.ok(condition);
const visible = new Function('return ' + condition);
const state = { app: { ready: true }, deviceGroup: { peers: [{ key: 'peer' }], online: [] }, remoteChat: { device: { key: 'peer' } } };
assert.equal(visible.call(state), false, 'A paired but offline device does not keep its selector visible');
state.deviceGroup.online = ['peer'];
assert.equal(visible.call(state), true);
state.deviceGroup.online = [];
assert.equal(visible.call(state), false, 'The selector disappears when the last peer disconnects');
assert.match(executionButton.getText(index), /systemMaterialAttribute<ButtonAttribute>\(this\.appearance\.control\)/);
console.log('PASS the execution device selector follows live peers and uses the shared title bar material');
