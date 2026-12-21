// Offline tests use production ArkTS, including the entire redirect / hash / UTF-8 path.
const assert = require('node:assert/strict');
const { createHash, randomUUID } = require('node:crypto');
const { archive, zlib } = require('./zip-fixture.cjs');
const disk = new Map();
const io = {
  OpenMode: { READ_ONLY: 1, NOFOLLOW: 2, CREATE: 4, WRITE_ONLY: 8, TRUNC: 16 },
  access: async path => disk.has(path), mkdir: async () => {}, unlink: async path => { disk.delete(path); },
  rename: async (from, to) => { disk.set(to, disk.get(from)); disk.delete(from); },
  open: async (path, flags) => {
    if (flags & 4) disk.set(path, Buffer.alloc(0));
    assert.ok(disk.has(path)); return { fd: path };
  },
  close: async () => {}, fsync: async () => {},
  stat: async path => ({ isFile: () => true, size: disk.get(path).length }),
  write: async (path, value) => { disk.set(path, Buffer.from(value)); return value.byteLength; },
  read: async (path, bytes, { offset }) => {
    const part = disk.get(path).subarray(offset, offset + bytes.byteLength);
    new Uint8Array(bytes).set(part); return part.length;
  }
};
const { createEtsLoader } = require('./arkts-test.cjs');
let triggerSlowRequest;
function schedule(callback, delay) {
  if (delay === 5000) triggerSlowRequest = callback;
  return setTimeout(callback, delay);
}
const load = createEtsLoader({ decorators: true, globals: { setTimeout: schedule, clearTimeout }, kits: {
  '@kit.ArkTS': { url: { URL: { parseURL: (value, base) => new URL(value, base) } }, util: {
    generateRandomUUID: randomUUID,
    TextDecoder: class { decodeToString(bytes) { return new TextDecoder('utf-8', { fatal: true }).decode(bytes); } }
  } },
  '@kit.CryptoArchitectureKit': { cryptoFramework: { createMd(algorithm) {
    const hash = createHash(algorithm);
    return { update: async ({ data }) => hash.update(data), digest: async () => ({ data: hash.digest() }) };
  } } },
  '@kit.BasicServicesKit': { deviceInfo: { sdkApiVersion: 26 }, zlib }, '@kit.CoreFileKit': { fileIo: io },
  '@kit.NetworkKit': {}, '@kit.RemoteCommunicationKit': {}
} });
const { Cancellation } = load('services/Cancellation');
const { SkillHub } = load('services/SkillHub');
const { nativeSkillHub } = load('services/NativeSkillHub');
const { SkillMarketViewModel } = load('viewmodel/SkillMarketViewModel');
const { hubNewer, hubRequirements, hubPackageProblem, hubInstallName, hubInstalled } = load('model/SkillHub');
const { defaultExtensions, explicitSkill, expandSkillCommand, parseSkill, validateExtensions, hubLink } = load('model/Skills');
const { saveHubCandidate, saveSkillCandidate, parseSkillRequest } = load('model/ResourceManagement');
const { SkillTools } = load('services/SkillTools');
const { skillDisplayName, matchingSkills } = load('model/SkillCompletion');

const identity = { slug: 'report-pro', owner: 'user_1', version: '1.2.0' };
const meta = { name: '周报助手', slug: identity.slug, ownerName: identity.owner, version: identity.version,
  description: 'reports', description_zh: '周报', downloads: 20, stars: 2, category: 'office' };
const path = 'references/报告 & #1.md';
const document = '---\r\nname: 周报-2026\r\ndescription: 报告\r\n---\r\nFollow the steps.\r\n';
const files = { 'SKILL.md': document, [path]: '长'.repeat(47000), 'scripts/render.py': 'print(1)' };
const manifest = Object.entries(files).map(([path, text]) => ({ path, size: Buffer.byteLength(text),
  sha256: createHash('sha256').update(text).digest('hex') }));
const responses = {
  '/api/v1/categories': { items: [{ key: 'office', name: '办公', nameEn: 'Office', active: true, sortOrder: 1 }] },
  '/api/skills': { code: 0, data: { total: 1, skills: [meta] } },
  '/api/v1/skills/report-pro': { skill: { slug: meta.slug, displayName: meta.name, summary_zh: '周报',
    category: 'office', stats: { downloads: 20, stars: 2 }, labels: { requires_api_key: 'true' } },
    latestVersion: { version: identity.version }, owner: { handle: identity.owner, displayName: '作者' } },
  '/api/v1/skills/report-pro/files': { files: manifest, count: manifest.length, version: identity.version }
};
const requests = [];
let wrongScope;
let fileOrigin = 'https://skillhub-123.cos.accelerate.myqcloud.com';
function response(status, bytes, header = {}) {
  return { status, header, bytes: new Uint8Array(bytes).buffer };
}
load('services/CompatHttp').CompatHttp.request = async request => {
  requests.push(request);
  const url = new URL(request.url);
  assert.equal(request.redirect, 'return');
  assert.deepEqual(Object.keys(request.headers).sort(), ['Accept', 'User-Agent']);
  if (url.hostname !== 'api.skillhub.cn') {
    assert.equal(url.origin, fileOrigin);
    if (url.pathname === '/bundle.zip') {
      return response(200, archive(Object.entries({ ...files, '_meta.json': 'generated', 'other.txt': 'unlisted' })));
    }
    if (wrongScope === 'budget') throw new (load('model/ToolFailure').ToolFailure)('RESPONSE_BUDGET_EXCEEDED', 'budget', 'increase_download_budget');
    if (wrongScope === 'wrong bytes') return response(200, Buffer.from(document.replace('Follow', 'Change')));
    return response(200, Buffer.from(files[decodeURIComponent(url.pathname.slice(1))]));
  }
  if (url.pathname === '/api/v1/download') {
    assert.equal(url.searchParams.get('slug'), identity.slug);
    assert.equal(url.searchParams.get('version'), identity.version);
    return response(302, [], { Location: fileOrigin + '/bundle.zip' });
  }
  if (/\/files?$/.test(url.pathname)) assert.equal(url.searchParams.get('version'), identity.version);
  if (url.pathname.endsWith('/file')) {
    const target = fileOrigin + '/' + encodeURIComponent(url.searchParams.get('path'));
    return response(302, [], { Location: target });
  }
  const data = responses[url.pathname];
  return data ? response(200, Buffer.from(JSON.stringify(data))) : response(404, []);
};

async function main() {
  const { t } = load('model/I18n');
  for (const item of load('model/BuiltinSkillCatalog').BUILTIN_SKILL_DOCUMENTS) {
    const desc = parseSkill(item.document).description;
    assert.doesNotMatch(t(item.title, [], 'en'), /[\u3400-\u9fff]/, item.name);
    assert.doesNotMatch(t(desc, [], 'en'), /[\u3400-\u9fff]/, item.name);
  }
  const signal = new Cancellation();
  const hub = nativeSkillHub('/private');
  assert.equal((await hub.categories(signal))[0].name, '办公');
  const page = await hub.search('周报 &+?', 'office', 'score', 2, signal);
  const query = new URL(requests[1].url).searchParams;
  assert.equal(query.get('keyword'), '周报 &+?');
  assert.equal(query.get('page'), '2');
  assert.equal(query.get('category'), 'office');
  await hub.search('报告', '', 'downloads', 1, signal, 20, { hidePaid: true, noKey: true });
  const filtered = new URL(requests[requests.length - 1].url).searchParams;
  assert.equal(filtered.get('labels'), 'pricing_type:!paid,pricing_type:!alipay,requires_api_key:false');
  assert.equal(query.get('labels'), null);
  const entry = await hub.detail(page.entries[0], signal);
  assert.equal(entry.author, '作者');
  assert.equal((await hub.review(entry, signal)).scan, '', 'Missing evaluation must not imply a clean scan');
  await assert.rejects(hub.detail({ ...identity, owner: 'another' }, signal), /作者/);
  await assert.rejects(hub.detail({ ...identity, slug: '../other' }, signal), /来源/);
  const labels = responses['/api/v1/skills/report-pro'].skill.labels;
  for (const pricing of ['paid', 'alipay']) {
    labels.pricing_type = pricing;
    const paid = await hub.detail(identity, signal);
    const before = requests.length;
    const blocked = await hub.preview(paid, signal);
    assert.match(blocked.problem, /付费/);
    await assert.rejects(hub.download(blocked, signal), /付费/);
    assert.equal(requests.length, before, 'No paid manifest or file request');
  }
  delete labels.pricing_type;
  const preview = await hub.preview(entry, signal);
  assert.equal(preview.problem, '');
  assert.equal(preview.name, '周报-2026');
  assert.deepEqual(Array.from(hubRequirements(entry, preview.files)), ['含 Linux 脚本', '需要 API Key']);
  const progress = [];
  const skill = await hub.download(preview, signal, count => progress.push(count));
  assert.deepEqual(progress, [1,2,3]);
  assert.equal(skill.files[0].content, '');
  assert.equal(skill.files[0].asset.size, manifest[1].size);
  assert.equal(skill.files.length, 2);
  assert.equal(disk.size, 1);
  assert.ok(!JSON.stringify(skill).includes('长'.repeat(50)));
  assert.equal(skill.document, document);
  const settings = saveHubCandidate(defaultExtensions(), skill);
  assert.equal(explicitSkill('/skill:周报-2026 参数'), skill.name);
  assert.match(expandSkillCommand('/skill:周报-2026 参数', settings.skills), /Follow the steps/);
  assert.equal(skillDisplayName(skill), meta.name);
  assert.equal(matchingSkills(settings.skills, '周报助手').length, 1);
  const readAsset = async (id,file,signal) => (await hub.packages.local(id,file,signal)).text;
  const tools = new SkillTools(settings.skills, '', undefined, undefined, readAsset);
  const beforeRead = requests.length;
  let offset, content = '';
  do {
    const result = JSON.parse(await tools.execute({ function: { name: 'read_skill',
      arguments: JSON.stringify({ name: skill.name, path, offset }) } }, signal));
    assert.ok(result.content.length <= 12000);
    content += result.content; offset = result.nextOffset;
  } while (offset);
  assert.equal(content, files[path]);
  assert.equal(requests.length, beforeRead);
  const many = { ...skill, files: Array.from({ length: 1800 }, (_, i) => ({
    path: 'references/very-long-subdirectory-' + i + '/xyz.md', content: 'short'
  })) };
  const expansion = expandSkillCommand('/skill:周报-2026 内容', [many]);
  assert.ok(expansion.length < 1000 && expansion.includes('fileOffset'));
  const manyTools = new SkillTools([many]);
  const read = async (client, args) => JSON.parse(await client.execute({ function: { name: 'read_skill',
    arguments: JSON.stringify({ name: skill.name, ...args }) } }, signal));
  let pageOfFiles = await read(manyTools, {}), pathsRead = [];
  while (true) {
    assert.ok(JSON.stringify(pageOfFiles.files).length < 8050);
    pathsRead = pathsRead.concat(pageOfFiles.files);
    if (pageOfFiles.nextFileOffset === undefined) break;
    pageOfFiles = await read(manyTools, { fileOffset: pageOfFiles.nextFileOffset });
    assert.equal(pageOfFiles.content, undefined);
  }
  assert.deepEqual(pathsRead, many.files.map(file => file.path));
  await assert.rejects(read(manyTools, { fileOffset: 0, path: 'SKILL.md' }));
  const long = { ...skill, document: document + '文'.repeat(43000), files: [{ path: 'note.md', content: 'a😀b' }] };
  assert.match(expandSkillCommand('/skill:周报-2026 内容', [long]), /read_skill/);
  const longTools = new SkillTools([long]);
  assert.equal((await read(longTools, {})).nextOffset, 12000);
  assert.equal((await read(longTools, { path: 'note.md', limit: 2 })).content, 'a');
  assert.equal((await read(longTools, { path: 'note.md', offset: 1, limit: 1 })).content, '😀');
  const listing = JSON.parse(await tools.execute({ function: { name: 'list_skills', arguments: '{}' } }, signal));
  assert.ok(!listing[0].source.archive && listing[0].source.hub.slug === skill.source.hub.slug);
  console.log('PASS paged 1800-file inventory, long SKILL.md, UTF-16 boundaries and private archive IDs');
  await hub.packages.remove(skill.source.archive);
  await assert.rejects(readAsset(skill.source.archive, skill.files[0], signal), /缺少附件/);
  await hub.packages.restore(skill.source.archive, identity, skill.files, signal);
  assert.equal(await readAsset(skill.source.archive, skill.files[0], signal), files[path]);
  await assert.rejects(hub.packages.remove('../other'), /来源/);
  console.log('PASS SkillHub catalog, exact UTF-8/SHA-256, version pinning, Chinese invocation and long reference paging');

  assert.throws(() => saveHubCandidate(settings, skill), /已安装/);
  assert.throws(() => saveHubCandidate({ ...settings, webEnabled: false }, skill), /开启/);
  const foreign = structuredClone(skill);
  foreign.source.hub.owner = 'other';
  assert.throws(() => saveHubCandidate(settings, foreign), /不会覆盖/);
  const detail = responses['/api/v1/skills/report-pro'];
  const fileSet = responses['/api/v1/skills/report-pro/files'];
  const ns = 'org-print', scoped = { ...identity, namespace: ns };
  const second = { ...identity, owner: 'user_2', namespace: 'org-two' };
  const title = '周报撰写（典藏版） Pro';
  const alternate = document.replace('周报-2026', title);
  assert.equal(parseSkill(alternate, scoped).name, identity.slug);
  assert.throws(() => parseSkill(alternate), /技能名/);
  assert.equal(hubLink(scoped), 'https://skillhub.cn/skills/@org-print/report-pro');
  assert.equal(parseSkillRequest(JSON.stringify({ action: 'install_hub', ...scoped })).namespace, ns);
  assert.throws(() => parseSkillRequest(JSON.stringify({ action: 'install_hub', ...scoped, namespace: '../org' })));
  detail.namespace = fileSet.namespace = meta.namespace = { handle: ns };
  detail.publisher = meta.publisher = { name: '发布工作室' };
  const scopedList = await hub.search('studio', '', 'score', 1, signal);
  assert.equal(scopedList.entries[0].namespace, ns);
  assert.equal(scopedList.entries[0].author, '发布工作室');
  await assert.rejects(hub.detail({ ...scoped, namespace: 'org-duplicated' }, signal), /作者/);
  const start = requests.length;
  const publisher = await hub.detail(scoped, signal);
  assert.equal(publisher.author, '发布工作室');
  fileSet.namespace = { handle: 'other' };
  await assert.rejects(hub.preview(publisher, signal), e => e.code === 'INVALID_RESPONSE');
  fileSet.namespace = detail.namespace;
  for (wrongScope of ['budget', 'wrong bytes']) {
    const fixed = await hub.preview(publisher, signal);
    assert.equal(fixed.document, document);
    assert.equal(disk.size, 1, 'No preview ZIP remains after validating the exact scoped file');
  }
  wrongScope = undefined;
  for (const req of requests.slice(start).map(r => new URL(r.url)).filter(url => url.hostname === 'api.skillhub.cn')) {
    assert.equal(req.searchParams.get('namespace'), ns, req.href);
  }
  const copy = { ...preview, entry: { ...entry, ...second }, files: [manifest[0]] };
  const alias = hubInstallName(settings.skills, copy);
  assert.equal(alias, 'report-pro');
  const parallel = await hub.download(copy, signal, undefined, alias);
  const both = saveHubCandidate(settings, parallel);
  assert.equal(both.skills.length, 2);
  assert.equal(hubInstalled(both.skills, second).name, alias);
  assert.equal(hubInstalled(both.skills, identity).name, skill.name);
  assert.equal(hubInstallName(both.skills, { ...preview, entry: { ...entry, owner: 'third' } }), 'report-pro-2');
  const edited = saveSkillCandidate(both, alias, document + 'edited', []);
  assert.equal(edited.skills[1].name, alias);
  const renamed = saveSkillCandidate(edited, alias, document.replace('周报-2026', 'renamed'), []);
  assert.equal(renamed.skills[1].name, 'renamed');
  assert.equal(renamed.skills[1].source.alias, undefined);
  const spoof = structuredClone(both);
  spoof.skills[1].source.alias = '../invalid';
  assert.throws(() => validateExtensions(spoof), /来源/);
  delete detail.namespace; delete fileSet.namespace; delete meta.namespace; delete detail.publisher; delete meta.publisher;
  assert.ok(hubNewer('1.2.1', '1.2') && hubNewer('2', '1.9.9') && !hubNewer('1.0', '1.0.0'));
  console.log('PASS publisher namespaces, verified archive retrieval, Unicode names, alias collisions and renames');

  const update = structuredClone(skill);
  update.source.hub.version = '1.10.0';
  settings.skills[0].enabled = false;
  const modified = saveSkillCandidate(settings, skill.name, document + 'local', skill.files);
  assert.equal(modified.skills[0].source.modified, true);
  assert.throws(() => saveHubCandidate(modified, update, settings.skills[0]), /发生变化/);
  const updated = saveHubCandidate(modified, update, modified.skills[0]);
  assert.equal(updated.skills[0].enabled, false);
  assert.equal(updated.skills[0].source.modified, false);
  assert.equal(modified.skills[0].document, document + 'local');
  assert.throws(() => saveHubCandidate(updated, skill, updated.skills[0]), /发生变化/);
  assert.ok(hubNewer('1.0.0', '1.0.0-rc.2') && hubNewer('1.0.0-rc.10', '1.0.0-rc.2'));
  assert.ok(!hubNewer('1.0.0-rc.1', '1.0.0') && !hubNewer('1.0.0+build', '1.0.0'));
  console.log('PASS conflicting sources, stale updates, preserved disabled state, local edits and downgrade protection');

  for (const args of [{ action: 'search', keyword: ' ' }, { action: 'search', keyword: 'x', source: 'a' },
    { action: 'install_hub', ...identity, paths: [] }, { action: 'install_hub', ...identity, slug: 'a?b' }]) {
    assert.throws(() => parseSkillRequest(JSON.stringify(args)));
  }
  assert.throws(() => hubPackageProblem([manifest[0], manifest[0]]), /重复/);
  assert.throws(() => hubPackageProblem([{ ...manifest[0], path: '../file' }]), /相对路径/);
  assert.equal(hubPackageProblem([manifest[0], { ...manifest[1], path: 'photo.png' }]), '');
  assert.equal(hubPackageProblem([manifest[0], { ...manifest[1], size: 300000 }]), '');
  assert.equal(hubPackageProblem([manifest[0], ...Array.from({ length: 120 }, (_, i) => ({ ...manifest[1], path: i + '.md' }))]), '');
  assert.match(hubPackageProblem([manifest[0], { ...manifest[1], size: 33554433 }]), /32 MiB/);
  const list = responses['/api/v1/skills/report-pro/files'];
  list.version = '1.1.1';
  await assert.rejects(hub.preview(entry, signal), error => error.code === 'INVALID_RESPONSE');
  list.version = identity.version;
  for (const data of [Buffer.from('x'.repeat(262145)), Buffer.from([0xff]), Buffer.from('a\0b')]) {
    files['SKILL.md'] = data;
    list.files = [{ ...manifest[0], size: data.length, sha256: createHash('sha256').update(data).digest('hex') }, ...manifest.slice(1)];
    const unsupported = await hub.preview(entry, signal);
    assert.match(unsupported.problem, data.length > 262144 ? /262144/ : /UTF-8/);
    await assert.rejects(hub.download(unsupported, signal));
  }
  list.files = manifest;
  files['SKILL.md'] = document;
  const owned = { ...files };
  const data = Buffer.from([0, 255, 210, 1]);
  files['media/photo.png'] = data;
  files['_meta.json'] = 'published';
  for (let i = 0; i < 86; i++) files['refs/ref-' + i + '.json'] = '{}';
  const mixed = { ...preview, files: Object.entries(files).map(([path, text]) => ({ path, size: Buffer.byteLength(text),
    sha256: createHash('sha256').update(text).digest('hex') })) };
  const large = await hub.download(mixed, signal);
  assert.equal(large.files.length, 90);
  assert.equal(large.files.find(file => file.path === '_meta.json').content, 'published');
  const photo = large.files.find(file => file.path === 'media/photo.png');
  const photoFile = await hub.packages.local(large.source.archive, photo, signal);
  assert.equal(photoFile.text, undefined);
  assert.deepEqual(Buffer.from(photoFile.bytes), data);
  const mixedTools = new SkillTools([large], '', undefined, undefined, readAsset);
  const attachment = JSON.parse(await mixedTools.execute({ function: { name: 'read_skill',
    arguments: JSON.stringify({ name: large.name, path: photo.path }) } }, signal));
  assert.equal(attachment.kind, 'binary_attachment');
  assert.equal(attachment.content, undefined);
  await hub.packages.remove(large.source.archive);
  const cancelled = new Cancellation();
  await assert.rejects(hub.download(mixed, cancelled, done => { if (done === 5) cancelled.cancel(); }), e => e.code === 'CANCELLED');
  assert.equal(disk.size, 1);
  for (const name of Object.keys(files)) if (!Object.hasOwn(owned, name)) delete files[name];
  console.log('PASS large bundles, offline assets, publisher metadata, binary export, verified restore and cancellation cleanup');
  files[path] = '短'.repeat(47000);
  await assert.rejects(hub.download(preview, signal), /校验失败/);
  assert.equal(disk.size, 1);
  for (const bad of ['http://api.skillhub.cn', 'https://localhost', 'https://skillhub-123.cos.accelerate.myqcloud.com.evil.test']) {
    fileOrigin = bad;
    await assert.rejects(hub.file(entry, preview.files[1], signal), /不受信任/);
    assert.ok(!requests.some(request => new URL(request.url).origin === bad));
  }
  const aborted = new Cancellation();
  await assert.rejects(hub.download(preview, aborted, () => aborted.cancel()), e => e.code === 'CANCELLED');
  console.log('PASS untrusted redirects, digest mismatch, unsafe paths, cancellation, quotas and malformed tool requests');

  const http = load('services/CompatHttp').CompatHttp;
  const request = http.request;
  let timeouts = 0;
  http.request = async () => {
    timeouts++;
    throw new (load('model/ToolFailure').ToolFailure)('TIMEOUT', 'timeout', 'check_connection');
  };
  await assert.rejects(hub.search('', '', 'score', 1, signal), e => e.code === 'TIMEOUT' && /SkillHub/.test(e.message));
  assert.equal(timeouts, 1, 'Do not silently wait for another 30s when the first request has timed out');
  http.request = request;

  const model = new SkillMarketViewModel();
  const pending = [];
  const delayed = new SkillHub(() => new Promise(resolve => pending.push(resolve)), hub.packages);
  model.search(delayed, 'first', false);
  model.search(delayed, 'second', false);
  const results = (...skills) => JSON.stringify({ code: 0, data: { total: 30, skills } });
  pending[1](results(meta, meta, { ...meta, ownerName: 'other' }));
  await new Promise(setImmediate);
  pending[0](results({ ...meta, name: 'stale' }));
  await new Promise(setImmediate);
  assert.equal(model.entries.length, 2);
  assert.equal(model.entries[0].title, meta.name);
  assert.equal(model.more, true);
  const slow = model.next(delayed);
  triggerSlowRequest();
  assert.equal(model.slow, true);
  const next = model.next(delayed, true);
  pending[2](results({ ...meta, slug: 'discarded' }));
  await slow;
  assert.equal(model.slow, false);
  assert.equal(model.busy, true);
  assert.equal(model.entries.length, 2, 'Retry page two without losing the first page or including cancelled results');
  pending[3](results(meta, { ...meta, slug: 'other' }));
  await next;
  assert.equal(model.page, 2);
  assert.equal(model.entries.length, 3);
  assert.equal(model.more, false);
  model.search(delayed, 'old', false);
  model.search(delayed, 'typing', true);
  pending[4](results(meta));
  await new Promise(setImmediate);
  assert.equal(model.busy, true, 'A cancelled response cannot display the empty state during the next debounce');
  assert.equal(model.entries.length, 0);
  model.cancel();
  assert.equal(model.busy, false);
  console.log('PASS slow retries, stale search isolation, pagination, deduplication and owner-specific identity');
  const calls = [];
  const filterClient = new SkillHub(url => { calls.push(new URL(url, 'https://api.skillhub.cn/api/')); return Promise.resolve(results(meta)); }, hub.packages);
  model.search(filterClient, 'report', true);
  model.submit(filterClient, 'report');
  model.submit(filterClient, 'report');
  await new Promise(setImmediate);
  assert.equal(calls.length, 1, 'Submitting flushes the debounce but preserves any pending request');
  model.applyFilters(filterClient, 'office', true, true);
  model.applyFilters(filterClient, 'office', true, true);
  await new Promise(setImmediate);
  assert.equal(calls.length, 2, 'One request applies all changes; confirming the same options is a no-op');
  assert.equal(calls[1].searchParams.get('category'), 'office');
  assert.match(decodeURIComponent(calls[1].href), /requires_api_key:false/);
  assert.match(decodeURIComponent(calls[1].href), /pricing_type:!paid/);
  assert.equal(model.keyword, 'report');
  model.applyFilters(filterClient, 'pay-skill', true, true);
  await new Promise(setImmediate);
  assert.equal(model.hidePaid, false);
  assert.equal(model.noKey, true);
  assert.doesNotMatch(decodeURIComponent(calls[2].href), /pricing_type:!paid/);
  model.cancel();
  assert.equal(model.page, 1);
  assert.equal(model.entries[0].slug, meta.slug);
  console.log('PASS combined filters, paid category exclusion, submit deduplication and tab retention');
}
main().catch(error => { console.error(error); process.exitCode = 1; });
