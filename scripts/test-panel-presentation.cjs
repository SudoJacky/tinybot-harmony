const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm'), assert = require('node:assert/strict');
const { compileModule } = require('./arkts-test.cjs');
const root = path.resolve(__dirname, '../entry/src/main/ets/model'), cache = new Map();
function load(name) {
  if (cache.has(name)) return cache.get(name);
  const exports = {}; cache.set(name, exports);
  const code = compileModule(fs.readFileSync(path.join(root, name + '.ets'), 'utf8'));
  vm.runInNewContext(code, { exports, Date, require: id => load(path.basename(id)) }); return exports;
}
const { panelMasonry, panelRunLabel, panelErrorText } = load('PanelPresentation');
const { setLocale } = load('I18n');
const { validateMailAccount } = load('Mail');
const account = { id:'test',name:'Work',host:'imap.example.com',port:993,username:'me@example.com',enabled:false,allowBody:false };
validateMailAccount(account);
for (const [field,value,expected] of [['name','',/连接名称/],['host','https://invalid',/IMAP/],['port',0,/端口/],['username','',/登录账号/]]) {
  assert.throws(() => validateMailAccount({...account,[field]:value}),expected,field+' must have a specific error');
}
setLocale('en');assert.throws(() => validateMailAccount({...account,name:''}),/connection name/);setLocale('zh-CN');
assert.throws(() => validateMailAccount({...account,name:12}),/连接名称/);
assert.throws(() => validateMailAccount({...account,username:12}),/登录账号/);
assert.match(panelErrorText('API authentication is not connected for this request. Open the card connection settings.'),/API 尚未连接/);
assert.equal(panelErrorText('User data failed'), 'User data failed', 'Never translate arbitrary source/user errors');
const run = {status:'complete',trigger:'automatic',startedAt:Date.UTC(2026,10,5,9,25,26)};
assert.ok(panelRunLabel(run).includes(new Date(run.startedAt).toLocaleString('zh-CN')));
assert.match(panelRunLabel(run),/自动触发/);
assert.match(panelRunLabel({...run,trigger:'manual'}),/手动触发/);
assert.match(panelRunLabel({...run,trigger:undefined}),/未记录/, 'Do not invent a trigger for historical runs');
const stacked = panelMasonry(719, [120, 0, 90]);
assert.equal(stacked[0].width, 719);
assert.equal(stacked[1].height, 180, 'A card without a measurement has a provisional height');
assert.equal(stacked[2].y, 324);
const layout = panelMasonry(720, [120, 240, 100, 150]);
assert.equal(layout[0].width, 354);
assert.equal(layout[1].x, 366);
assert.equal(layout[2].x, 0);
assert.equal(layout[2].y, 132, 'Fill the shorter column first');
assert.equal(layout[3].y, 244);
const shrunk = panelMasonry(720, [120, 80, 100, 150]);
assert.equal(shrunk[2].y, 92);
assert.equal(shrunk[2].x, 366, 'Measured height changes can move a card to the other column');
for (const rects of [stacked, layout, shrunk]) {
  for (const [i, a] of rects.entries()) for (const b of rects.slice(i + 1)) {
    assert.ok(a.x + a.width <= b.x || b.x + b.width <= a.x || a.y + a.height <= b.y || b.y + b.height <= a.y,
      'Measured cards must never overlap');
  }
}
console.log('PASS localized field errors, historical API errors, locale-aware run dates/triggers, adaptive masonry packing and reflow');
