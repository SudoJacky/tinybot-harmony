// Shared native-test adapter: use the production collector and sanitizer rather than logging stubs.
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const { compileModule } = require('./arkts-test.cjs');
const cache = new Map();
function load(file) {
  file = path.resolve(file.endsWith('.ets') ? file : file + '.ets');
  if (cache.has(file)) return cache.get(file);
  const exports = {}; cache.set(file, exports);
  vm.runInNewContext(compileModule(fs.readFileSync(file, 'utf8')), { exports, require: id => load(path.resolve(path.dirname(file), id)) });
  return exports;
}
module.exports = load(path.resolve(__dirname, '../entry/src/main/ets/model/Diagnostics'));
