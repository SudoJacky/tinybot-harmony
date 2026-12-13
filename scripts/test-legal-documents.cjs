// Build first: exercise the actual emitted local user-agreement reader.
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm'), assert = require('node:assert/strict');
const root = path.resolve(__dirname, '..');
const { ts, compileModule, createEtsLoader } = require('./arkts-test.cjs');
const raw = path.join(root, 'entry/src/main/resources/rawfile');
const source = path.join(root, 'entry/src/main/ets/views/LegalDocumentPanel.ets');
const emitted = path.join(root, 'entry/build/default/cache/default/default@CompileArkTS/esmodule/debug/entry/src/main/ets/views/LegalDocumentPanel.ts');
assert.ok(fs.statSync(emitted).mtimeMs >= fs.statSync(source).mtimeMs, 'Build the legal reader first');
const tree = ts.createSourceFile(emitted, fs.readFileSync(emitted, 'utf8'), ts.ScriptTarget.Latest, true);
const component = tree.statements.find(n => ts.isClassDeclaration(n) && n.name.text === 'LegalDocumentPanel');
const method = component.members.find(n => n.name?.getText(tree) === 'aboutToAppear');
const exportsObject = {};
vm.runInNewContext(compileModule('class Probe {' + method.getText(tree) + '} exports.Probe = Probe;'), {
  exports: exportsObject, t: text => text, util: { TextDecoder: class {
    decodeToString(bytes) { return new TextDecoder('utf-8', { fatal: true }).decode(bytes); }
  } }
});
const load = createEtsLoader();
const markdown = load('model/Markdown');
function reader(read) {
  return Object.assign(new exportsObject.Probe(), { content: '', error: '',
    getUIContext: () => ({ getHostContext: () => ({ resourceManager: { getRawFileContentSync: read } }) }) });
}
const file = 'user-agreement.md';
const bytes = fs.readFileSync(path.join(raw, file));
const view = reader(resource => { assert.equal(resource, file); return bytes; });
view.aboutToAppear(); assert.equal(view.error, ''); assert.ok(view.sections.length > 1);
assert.equal(view.sections.map(section => section.content).join(''), bytes.toString('utf8'), 'The section index retains every clause'); assert.equal(view.content, bytes.toString('utf8'));
const blocks = markdown.markdownBlocks(view.content);
const rendered = blocks.map(block => markdown.markdownSpans(block.text).map(span => span.text).join('')).join('');
const plain = view.content.replace(/^#{1,6} /gm, '').replace(/\*\*/g, '');
assert.equal(rendered.replace(/\s+/g, ''), plain.replace(/\s+/g, ''), 'No text is lost while parsing ' + file);
for (const read of [() => { throw Error('resource unavailable'); }, () => Buffer.alloc(0), () => Buffer.from([0xff])]) {
  const failed = reader(read); failed.aboutToAppear(); assert.ok(failed.error, 'Missing, empty and invalid resources must show an error');
}
assert.ok(!fs.existsSync(path.join(raw, 'privacy-policy.md')), 'Hosted privacy must not ship a second policy');
console.log('PASS emitted user agreement reader, complete Markdown text, visible resource errors and no packaged privacy policy');

const { THIRD_PARTY_LICENSES } = load('model/ThirdPartyLicenses');
for (const item of THIRD_PARTY_LICENSES) {
  assert.ok(fs.readFileSync(path.join(raw, item.resource), 'utf8').trim(), 'Missing notice for ' + item.name);
}
const office = THIRD_PARTY_LICENSES.find(item => item.resource === 'licenses/office-bundle.txt');
const bundle = fs.readFileSync(path.join(raw, office.resource), 'utf8');
assert.match(office.name, /Lucide/);
assert.equal(office.license, 'MIT / ISC');
assert.match(bundle, /^lucide\s+ISC License/m);
assert.match(bundle, /The MIT License \(MIT\)/);
console.log('PASS packaged third-party notices and Office icon credits');
