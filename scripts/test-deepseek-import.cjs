const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { archive, zlib } = require('./zip-fixture.cjs');
const { compileModule } = require('./arkts-test.cjs');
const sourceRoot = path.resolve(__dirname, '../entry/src/main/ets');
const id = '4986acfc-57fc-447d-85f6-7349e04dfc1d';
const asset = 'chat_sessions/' + id + '_files/pixel.png';
const png = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jQfsAAAAASUVORK5CYII=', 'base64');
const fragment = (type, content) => ({ type, content });
const message = (id, parent_id, role, fragments, status = 'FINISHED') => ({ id, parent_id, role, fragments, status });
const session = { id, title: 'DeepSeek Import Fixture', pinned: true, current_message_id: 3,
  updated_at: '2026-11-24T10:00:00+08:00', messages: [
    message(1, null, 'USER', [fragment('REQUEST', 'Question in the archived conversation.'), { type: 'FILE', files: [
      { export_path: asset, file_name: 'fixture.png', is_image: true }, { export_path: null, file_name: 'unavailable.pdf', is_image: false }
    ] }]),
    message(2, 1, 'ASSISTANT', [fragment('RESPONSE', 'Earlier branch.')]),
    message(3, 1, 'ASSISTANT', [fragment('THINK', 'Stored reasoning.'), fragment('RESPONSE', 'Current reply.'),
      { type: 'TOOL_SEARCH', results: [{ title: 'Example', url: 'https://example.com/result' }] }], 'INCOMPLETE')
  ] };

const entries = [['manifest.json', '{"export_format_version":3}'], ['user.json', '{"email":"account fixture only"}'],
  ['chat_sessions/' + id + '.json', JSON.stringify(session)], [asset, png, true]];
const fixture = archive(entries);
if (process.env.TINYBOT_DEEPSEEK_FIXTURE) fs.writeFileSync(process.env.TINYBOT_DEEPSEEK_FIXTURE, fixture);

const cache = new Map();
let input = fixture, cancelled = false, closeCount = 0, nextAssetId = 0;
const storedFiles = new Set(), openedFiles = [];
const downloaded = new Map(), networkRequests = [];
let closeSessions = 0, cancelDownload = false;
let respond;
const kits = {
  '@kit.CoreFileKit': { fileIo: { OpenMode: { READ_ONLY: 0 },
    open: async name => { openedFiles.push(name); return { fd: downloaded.has(name) ? name : 1 }; },
    close: async () => { closeCount++; },
    stat: async fd => ({ size: (downloaded.get(fd) || input).length, isFile: () => true }),
    access: async name => downloaded.has(name),
    unlink: async name => { downloaded.delete(name); },
    read: async (fd, output, options) => {
      const start = options.offset, end = Math.min(start + options.length, start + 20000);
      const chunk = (downloaded.get(fd) || input).subarray(start, end);
      new Uint8Array(output).set(chunk);
      return chunk.length;
    } },
  picker: { DocumentViewPicker: class { async select() { return cancelled ? [] : ['fixture.zip']; } } } },
  '@kit.ArkTS': { url: { URL: { parseURL: (address, base) => new URL(address, base) } }, util: {
    generateRandomUUID: () => 'download-fixture', TextDecoder: class {
    constructor(encoding, options) { this.decoder = new TextDecoder(encoding, options); }
    decodeToString(bytes) { return this.decoder.decode(bytes); }
  } } },
  '@kit.BasicServicesKit': { zlib },
  '@kit.RemoteCommunicationKit': { rcp: { createSession(config) {
    assert.equal(config.requestConfiguration.transfer.autoRedirect, false);
    assert.equal(config.requestConfiguration.security.remoteValidation, 'system');
    assert.deepEqual(Object.keys(config.headers), ['Accept']);
    return {
      async downloadToFile(address, { file }) {
        networkRequests.push(address);
        downloaded.set(file, fixture);
        return respond(address, config.requestConfiguration.tracing.httpEventsHandler);
      },
      close() { closeSessions++; },
      cancel() { cancelDownload = true; }
    };
  } } },
  '@kit.AbilityKit': {}, '@ohos/hypium': {}
};
const fauxAttachments = {
  async saveImportedFile(bytes, name, photo) {
    assert.ok(bytes.byteLength > 0);
    if (name === 'unreadable.png') return undefined;
    if (name === 'disk-failure.png') throw Error('injected attachment write failure');
    const id = 'fixture-attachment-' + ++nextAssetId;
    const attachment = { id, name, mime: 'image/jpeg', size: 20, path: id + '.jpg' };
    assert.equal(photo, true);
    storedFiles.add(id);
    return attachment;
  },
  async discardImportedFile(item) { assert.ok(storedFiles.delete(item.id)); }
};
function load(file) {
  file = path.resolve(file.endsWith('.ets') ? file : file + '.ets');
  if (file === path.join(sourceRoot, 'services/Attachments.ets')) return { Attachments: fauxAttachments };
  if (cache.has(file)) return cache.get(file);
  const exports = {};
  cache.set(file, exports);
  let contents = fs.readFileSync(file, 'utf8');
  if (file.endsWith('SessionService.test.ets')) contents += '\nexport { Fixture, seed };';
  const code = compileModule(contents, { decorators: true });
  vm.runInNewContext(code, { exports, setTimeout, clearTimeout, Observed: value => value, require: name => {
    if (name in kits) return kits[name];
    if (!name.startsWith('.')) throw Error('Unmocked dependency: ' + name);
    return load(path.resolve(path.dirname(file), name));
  } }, { filename: file });
  return exports;
}
const { chooseDeepSeekArchive, importDeepSeekArchive, readDeepSeekPlan } = load(path.join(sourceRoot, 'services/DeepSeekArchive'));
const { withDeepSeekDownload } = load(path.join(sourceRoot, 'services/DeepSeekDownload'));
const { Diagnostics } = load(path.join(sourceRoot, 'model/Diagnostics'));
const { ZipArchive } = load(path.join(sourceRoot, 'services/ZipArchive'));
const { Fixture, seed } = load(path.resolve(sourceRoot, '../../test/SessionService.test'));

(async () => {
  const { inflateBytes } = load(path.join(sourceRoot, 'services/Inflate'));
  const createZip = zlib.createZipSync;
  const inflateError = Error('inflate failure');
  try {
    zlib.createZipSync = () => ({
      inflateInit2: async () => {},
      inflate: async () => { throw inflateError; },
      inflateEnd: async () => { throw Error('release failure'); }
    });
    await assert.rejects(inflateBytes(new ArrayBuffer(1), 1, 'raw'), error => error === inflateError);
  } finally { zlib.createZipSync = createZip; }
  const existing = seed();
  existing.threads[0].draft = 'An existing unsent draft';
  const app = new Fixture(existing);
  await app.session.initialize();
  const commit = (threads, prepare) => app.session.importDeepSeek(threads, prepare);
  assert.deepEqual({ ...await chooseDeepSeekArchive({}, commit) }, { imported: 2, existing: 0, skipped: 0, skippedFiles: 1 });
  const durable = await app.repository.load();
  const group = durable.threads.filter(thread => thread.importSource === 'deepseek');
  assert.equal(group.length, 2);
  assert.equal(durable.activeThreadId, existing.activeThreadId);
  assert.equal(durable.threads.find(thread => thread.id === existing.activeThreadId).draft, 'An existing unsent draft');
  assert.ok(group.every(thread => thread.projectId === undefined));
  assert.equal(group[0].title, session.title);
  assert.equal(group[0].updatedAt, Date.parse(session.updated_at));
  assert.equal(group[0].pinned, true);
  assert.equal(group[0].messages[1].status, 'stopped');
  assert.equal(group[0].messages[1].steps[0].reasoningContent, 'Stored reasoning.');
  assert.match(group[0].messages[1].content, /https:\/\/example.com\/result/);
  assert.match(group[0].messages[0].content, /unavailable.pdf/);
  assert.equal(group[1].parentThreadId, group[0].id);
  assert.equal(group[1].parentMessageId, group[0].messages[0].id);
  assert.equal(group[1].messages[1].content, 'Earlier branch.');
  assert.deepEqual(Array.from(group, thread => thread.messages[0].attachments[0].id), Array(2).fill('fixture-attachment-1'));
  assert.equal(storedFiles.size, 1, 'Sharing branch history does not duplicate binary attachments');
  assert.deepEqual({ ...await chooseDeepSeekArchive({}, commit) }, { imported: 0, existing: 2, skipped: 0, skippedFiles: 0 });
  assert.equal(storedFiles.size, 1);
  assert.ok(!JSON.stringify(durable).includes('account fixture only'));
  assert.equal(closeCount, 2);
  cancelled = true;
  assert.equal(await chooseDeepSeekArchive({}, commit), undefined);
  assert.equal(openedFiles.length, 2);
  cancelled = false;
  const brokenRepository = new Fixture(seed());
  await brokenRepository.session.initialize();
  brokenRepository.repository.beforeSave = async () => { throw Error('injected disk failure'); };
  assert.equal((await chooseDeepSeekArchive({}, (threads, prepare) => brokenRepository.session.importDeepSeek(threads, prepare))).imported, -1);
  assert.equal(storedFiles.size, 1, 'A failed commit must remove only the newly staged attachment');
  assert.equal(brokenRepository.session.snapshot().threads.length, 1);
  input = archive(entries.concat([entries[2]]));
  await assert.rejects(() => ZipArchive.readDirectory(1), /ZIP/);
  input = Buffer.from(fixture);
  input[input.indexOf(png) + 12] ^= 1;
  const tampered = await ZipArchive.readDirectory(1);
  await assert.rejects(() => tampered.read(tampered.entry(asset), 1024), /ZIP/);
  input = archive(entries.map(([name, bytes]) => [name, name === 'manifest.json' ? '{"export_format_version":4}' : bytes]));
  await assert.rejects(async () => readDeepSeekPlan(await ZipArchive.readDirectory(1)), /版本/);

  const diagnosticEvents = [];
  Diagnostics.configureLogSink(event => diagnosticEvents.push(event));
  const cycle = { ...session, messages: [session.messages[0], session.messages[1], { ...session.messages[2], parent_id: 3 }] };
  const missingParent = { ...session, messages: [session.messages[0], session.messages[1], { ...session.messages[2], parent_id: 99 }] };
  const unsafeAttachment = { ...session, messages: [
    message(1, null, 'USER', [fragment('REQUEST', 'private conversation text'), { type: 'FILE', files: [
      { export_path: 'https://example.com/export?token=private', file_name: 'private.pdf', is_image: true }
    ] }]), session.messages[1], session.messages[2]
  ] };
  for (const [invalid, reason] of [[cycle, 'branch_cycle'], [missingParent, 'missing_parent']]) {
    input = archive(entries.map(([name, bytes]) => [name, name.endsWith(id + '.json') ? JSON.stringify(invalid) : bytes]));
    const plan = await readDeepSeekPlan(await ZipArchive.readDirectory(1));
    assert.equal(plan.skipped, 1);
    assert.equal(plan.threads.length, 1);
    assert.equal(plan.threads[0].messages[1].content, 'Earlier branch.');
    assert.equal(plan.threads[0].parentThreadId, undefined, 'The recovered branch has no dangling parent');
    assert.equal(diagnosticEvents.length, 1, 'Each rejected session reports one warning');
    assert.deepEqual(JSON.parse(JSON.stringify(diagnosticEvents.pop())), {
      level: 'warn', module: 'backup', event: 'deepseek_session_invalid', fields: { reason }
    });
  }
  assert.equal(storedFiles.size, 1, 'Validation failures must not stage attachments');
  const jsonEntry = data => ['chat_sessions/' + data.id + '.json', JSON.stringify(data)];
  input = archive([entries[0], jsonEntry(unsafeAttachment)]);
  const unsafe = await readDeepSeekPlan(await ZipArchive.readDirectory(1));
  assert.equal(unsafe.files.size, 0);
  assert.equal(unsafe.threads.length, 2);
  assert.ok(!JSON.stringify(diagnosticEvents).includes('private'));
  assert.equal(diagnosticEvents.pop().fields.reason, 'attachment_path');
  const badId = id.replace(/^4/, '5'), otherId = id.replace(/^4/, '6');
  const badJson = ['chat_sessions/' + badId + '.json', '{"private":"malformed"'];
  const unanswered = { ...session, id: otherId, messages: [message(1, null, 'USER', [fragment('REQUEST', 'No reply')])],
    current_message_id: 1, title: null, pinned: undefined, updated_at: '', inserted_at: session.updated_at };
  const invalidGraph = { ...session, messages: [{ ...session.messages[2], parent_id: 99 }] };
  input = archive([entries[0], badJson, jsonEntry(invalidGraph)]);
  await assert.rejects(() => chooseDeepSeekArchive({}, () => assert.fail('No valid chats to commit')), /没有可导入/);
  const mixedApp = new Fixture(seed());
  await mixedApp.session.initialize();
  const mixedCommit = (threads, prepare) => mixedApp.session.importDeepSeek(threads, prepare);
  input = archive([entries[0], jsonEntry(session), badJson, jsonEntry(unanswered)]);
  assert.deepEqual({ ...await chooseDeepSeekArchive({}, mixedCommit) }, { imported: 3, existing: 0, skipped: 1, skippedFiles: 2 });
  assert.ok(diagnosticEvents.some(item => item.event === 'deepseek_session_invalid' && item.fields.reason === 'session_json'));
  assert.ok(diagnosticEvents.some(item => item.event === 'deepseek_attachment_skipped' && item.fields.reason === 'attachment_missing'));
  const mixedThreads = (await mixedApp.repository.load()).threads;
  const last = mixedThreads.find(thread => thread.id === 'deepseek-' + otherId);
  assert.equal(last.messages[0].content, 'No reply');
  assert.equal(last.messages[1].status, 'stopped');
  assert.equal(last.messages[1].content, '');
  assert.equal(last.updatedAt, Date.parse(session.updated_at));
  for (const thread of mixedThreads.filter(thread => thread.id.startsWith('deepseek-' + id))) {
    assert.match(thread.messages[0].content, /fixture\.png/);
    assert.equal(thread.messages[0].attachments, undefined);
  }
  assert.deepEqual({ ...await chooseDeepSeekArchive({}, mixedCommit) }, { imported: 0, existing: 3, skipped: 1, skippedFiles: 0 });
  assert.ok(!JSON.stringify(diagnosticEvents).includes('private'), 'No conversation data or unsafe paths in diagnostics');
  const damaged = new Fixture(seed());
  await damaged.session.initialize();
  input = archive([entries[0], [...jsonEntry(unanswered), true], ...entries.slice(2)]);
  input[input.indexOf('No reply')] ^= 1;
  input[input.indexOf(png) + 12] ^= 1;
  assert.deepEqual({ ...await chooseDeepSeekArchive({}, (threads, prepare) => damaged.session.importDeepSeek(threads, prepare)) },
    { imported: 2, existing: 0, skipped: 1, skippedFiles: 2 });
  assert.ok(diagnosticEvents.some(item => item.event === 'deepseek_attachment_skipped' && item.fields.reason === 'attachment_read'));
  assert.equal((await damaged.repository.load()).threads[0].messages[1].content.includes('Current reply.'), true);
  const malformedReasoning = { ...session.messages[2], fragments: [fragment('THINK', null), fragment('RESPONSE', 'Keep this answer')] };
  input = archive([entries[0], jsonEntry({ ...session, messages: [session.messages[0], malformedReasoning,
    message(4, 99, 'ASSISTANT', [fragment('RESPONSE', 'bad sibling')])] })]);
  const retained = await readDeepSeekPlan(await ZipArchive.readDirectory(1));
  assert.equal(retained.threads.length, 1);
  assert.equal(retained.skipped, 1);
  assert.match(retained.threads[0].messages[1].content, /Keep this answer/);
  assert.equal(retained.threads[0].messages[1].steps, undefined);

  const extra = asset.replace('pixel.png', 'second.png');
  const withExtra = name => ({ ...session, messages: [
    message(1, null, 'USER', [{ type: 'FILE', files: [
      session.messages[0].fragments[1].files[0], { export_path: extra, file_name: name, is_image: true }
    ] }]), ...session.messages.slice(1)
  ] });
  const beforeFailure = storedFiles.size;
  input = archive([entries[0], jsonEntry(withExtra('disk-failure.png')), entries[3], [extra, png]]);
  assert.equal((await chooseDeepSeekArchive({}, (threads, prepare) => brokenRepository.session.importDeepSeek(threads, prepare))).imported, -1);
  assert.equal(storedFiles.size, beforeFailure, 'Storage failures roll back previously staged files');
  const partial = new Fixture(seed());
  await partial.session.initialize();
  input = archive([entries[0], jsonEntry(withExtra('unreadable.png')), entries[3], [extra, png]]);
  const result = await chooseDeepSeekArchive({}, (threads, prepare) => partial.session.importDeepSeek(threads, prepare));
  assert.equal(result.skippedFiles, 1);
  assert.equal(storedFiles.size, beforeFailure + 1);
  assert.equal((await partial.repository.load()).threads[0].messages[0].attachments.length, 1);
  console.log('PASS mixed export recovery, missing and broken attachments, skipped branches, incomplete turns and storage rollback');
  console.log('PASS scoped DeepSeek import, message graph, reasoning and sources, attachment sharing, repeat import, rollback, cancellation and invalid archives');
  console.log('PASS session validation reports distinct warning reasons with no archive data');

  const absolute = 'https://chat.deepseek.example/download?token=secret%2f%2B';
  const signedCdn = 'https://archive-cdn.example/file?signature=another%2bvalue';
  const fresh = new Fixture(seed());
  await fresh.session.initialize();
  let serverStatus = 0;
  respond = () => ++serverStatus === 1 ? { statusCode: 302, headers: { Location: [signedCdn] } } :
    { statusCode: 200, headers: { 'content-type': 'application/octet-stream' } };
  const downloadedCount = await withDeepSeekDownload('/cache', ' ' + absolute + ' ', name => {
    assert.equal(name, '/cache/deepseek-download-fixture.zip');
    return importDeepSeekArchive(name, (threads, prepare) => fresh.session.importDeepSeek(threads, prepare));
  });
  assert.equal(downloadedCount.imported, 2);
  assert.deepEqual(networkRequests, [absolute, signedCdn]);
  assert.equal(downloaded.size, 0);
  assert.equal(closeSessions, 2);
  assert.ok(!JSON.stringify(await fresh.repository.load()).includes('another%2bvalue'));
  const rejectLink = address => withDeepSeekDownload('/cache', address, () => assert.fail('Unexpected archive import'));
  respond = () => ({ statusCode: 403, headers: {} });
  await assert.rejects(() => rejectLink(absolute), /可能已过期/);
  respond = () => ({ statusCode: 200, headers: { 'Content-Type': ['text/html; charset=utf-8'] } });
  await assert.rejects(() => rejectLink(absolute), /直接下载链接/);
  respond = () => ({ statusCode: 307, headers: { location: 'http://archive-cdn.example/zip' } });
  await assert.rejects(() => rejectLink(absolute), /有效的 HTTPS/);
  respond = () => ({ statusCode: 307, headers: { location: '/download?token=secret%2f%2B' } });
  await assert.rejects(() => rejectLink(absolute), /重定向异常/);
  await assert.rejects(() => rejectLink('https://127.0.0.1/export.zip'), /有效的 HTTPS/);
  await assert.rejects(() => rejectLink('https://user:password@archive-cdn.example/export.zip'), /有效的 HTTPS/);
  respond = address => { throw Object.assign(Error('native error for ' + address), { code: 2300028 }); };
  await assert.rejects(() => rejectLink(absolute), error => /检查网络/.test(error.message) && !error.message.includes('secret'));
  assert.equal(diagnosticEvents.at(-1).fields.code, 2300028);
  assert.ok(!JSON.stringify(diagnosticEvents).includes('secret'));
  respond = (_address, events) => {
    events.onDownloadProgress(700 * 1024 * 1024, 100);
    throw Error('cancelled by download budget');
  };
  await assert.rejects(() => rejectLink(absolute), /512 MB/);
  assert.equal(cancelDownload, true);
  assert.equal(downloaded.size, 0, 'All failed paths must remove any downloaded data');
  console.log('PASS signed HTTPS link import, redirect validation, response budget, expired and HTML responses, secret redaction and temporary-file cleanup');

  if (process.argv[2]) {
    input = fs.readFileSync(process.argv[2]);
    const actual = await ZipArchive.readDirectory(1);
    const plan = await readDeepSeekPlan(actual);
    const files = new Set();
    for (const attachments of plan.files.values()) for (const item of attachments) files.add(item.path);
    for (const file of files) {
      assert.ok(await actual.read(actual.entry(file), 20 * 1024 * 1024));
    }
    console.log(JSON.stringify({ sessions: plan.threads.filter(thread => !thread.parentThreadId).length,
      branches: plan.threads.filter(thread => thread.parentThreadId).length, embeddedFiles: files.size }));
  }
})().catch(error => { console.error(error); process.exitCode = 1; });
