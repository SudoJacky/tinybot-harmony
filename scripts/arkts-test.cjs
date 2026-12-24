// Only generated JavaScript is shared. Every adapter owns its VM, module instances and native fixtures.
const { createHash } = require('node:crypto');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const studio = process.env.DEVECO_STUDIO_HOME || path.join(process.env.ProgramFiles, 'Huawei/DevEco Studio');
const loader = path.join(studio, 'sdk/default/openharmony/ets/build-tools/ets-loader');
const cache = process.env.TINYBOT_TEST_CACHE;

function compiler() {
  return require(path.join(loader, 'node_modules/typescript'));
}

function compileModule(source, { decorators = false } = {}) {
  // A suite has one SDK and a fresh directory. Hash the exact input (including fixture edits).
  let output;
  if (cache) {
    const digest = createHash('sha256').update(source, 'utf16le').digest('hex');
    output = path.join(cache, (decorators ? 'decorated-' : '') + digest + '.js');
    if (fs.existsSync(output)) return fs.readFileSync(output, 'utf8');
  }
  const ts = compiler();
  const code = ts.transpileModule(source, { compilerOptions: {
    target: ts.ScriptTarget.ES2021, module: ts.ModuleKind.CommonJS, experimentalDecorators: decorators
  } }).outputText;
  if (output) {
    // Concurrent workers may compile the same module. Publish only complete files.
    const temporary = output + '.' + process.pid;
    fs.writeFileSync(temporary, code);
    try {
      fs.linkSync(temporary, output);
    } catch (error) {
      if (error.code !== 'EEXIST' || fs.readFileSync(output, 'utf8') !== code) throw error;
    } finally {
      fs.unlinkSync(temporary);
    }
  }
  return code;
}

function compileScript(source) {
  const ts = compiler();
  return ts.transpileModule(source, { compilerOptions: { target: ts.ScriptTarget.ES2021 } }).outputText;
}

// Load relative imports as ArkTS. Native kits have to be supplied explicitly by the test.
function createEtsLoader({ decorators = false, globals = {}, kits = {}, transform } = {}) {
  const modules = new Map();
  const root = path.resolve(__dirname, '../entry/src/main/ets');
  return function load(name) {
    const file = path.resolve(root, name.endsWith('.ets') ? name : name + '.ets');
    if (modules.has(file)) return modules.get(file);
    const exports = {};
    modules.set(file, exports);
    const source = fs.readFileSync(file, 'utf8');
    const code = compileModule(transform ? transform(file, source) : source, { decorators });
    const context = { ...globals, exports, require(id) {
      if (id.startsWith('.')) return load(path.resolve(path.dirname(file), id));
      if (Object.hasOwn(kits, id)) return kits[id];
      throw Error('Unexpected platform dependency: ' + id + ' in ' + file);
    } };
    if (decorators) context.Observed = value => value;
    vm.runInNewContext(code, context, { filename: file });
    return exports;
  };
}

// Emitted ArkUI builders read menu parameters lazily from their owning component.
function makeBuilderParameterProxy(_name, getters) {
  return new Proxy({}, { get: (_, key) => getters[key]?.() });
}

module.exports = { makeBuilderParameterProxy, loader, get ts() { return compiler(); }, compileModule, compileScript, createEtsLoader };
