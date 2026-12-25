const backupAccount = { openID: 'fixture-openid-A', error: undefined, async backupOpenID() { if (this.error) throw this.error; if (!this.openID) throw Error('请登录创建备份时使用的华为账号。'); return this.openID; } };
const { legacyBackupFixture, backupCrypto } = require('./backup-fixture.cjs');
// Real workspace bytes and production attachment/read/backup code; only Harmony APIs are replaced.
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const assert = require('node:assert/strict'), crypto = require('node:crypto');
const { archive: createArchive, zlib } = require('./zip-fixture.cjs');
const { ts, compileModule } = require('./arkts-test.cjs');
const source = path.resolve(__dirname, '../entry/src/main/ets');
const fixture = path.resolve(__dirname, '../.hvigor/file-attachments-' + crypto.randomUUID());
fs.mkdirSync(fixture, { recursive: true });
const disk = value => value.startsWith('file://') ? disk(value.slice(7)) : value.startsWith('/sandbox/') ? path.join(fixture, value.slice(9)) : value;
const handles = new Map(), cache = new Map();
let copyFailure = false, pdfReads = 0, pdfPages = [], jsReads = 0;
let scanText = '', releasedBitmaps = 0, releasedConversions = 0;
let selectedUris = [], sharedRecords = [], pickerMaximum;
let cameraOutcome = 'photo', cameraPath, expectedCameraPosition = 1;
let cameraDevices = [];
const cameraDeviceInfo = { deviceType: 'phone', sdkApiVersion: 26 };
const fileIo = {
  rmdir: async p => {
    const target = path.resolve(disk(p));
    assert.ok(target.startsWith(fixture + path.sep));
    await fs.promises.rm(target, { recursive: true });
  },
  OpenMode: { READ_ONLY: 1, CREATE: 2, WRITE_ONLY: 4, TRUNC: 8, NOFOLLOW: 16 },
  access: async p => fs.existsSync(disk(p)), mkdir: (p, recursive = false) => fs.promises.mkdir(disk(p), { recursive }),
  lstat: async p => { try { return await fs.promises.lstat(disk(p)); } catch (error) { if (error.code === 'ENOENT') error.code = 13900002; throw error; } },
  stat: p => typeof p === 'number' ? handles.get(p).stat() : fs.promises.stat(disk(p)),
  open: async (p, flags) => { const handle = await fs.promises.open(disk(p), flags & 4 ? 'w' : 'r'); handles.set(handle.fd, handle); return { fd: handle.fd }; },
  close: async file => { const fd = typeof file === 'number' ? file : file.fd; const handle = handles.get(fd); handles.delete(fd); await handle.close(); },
  read: async (fd, bytes, options) => {
    jsReads++;
    return (await handles.get(fd).read(new Uint8Array(bytes), 0, bytes.byteLength, options?.offset ?? null)).bytesRead;
  },
  write: async (fd, bytes, options) => (await handles.get(fd).write(new Uint8Array(bytes), 0, bytes.byteLength, options.offset)).bytesWritten,
  fsync: fd => handles.get(fd).sync(), unlink: p => fs.promises.unlink(disk(p)),
  listFile: p => fs.promises.readdir(disk(p)), rename: (a, b) => fs.promises.rename(disk(a), disk(b)),
  copyFile: async (input, output) => {
    const buffer = new Uint8Array(64 * 1024);
    while (true) {
      const { bytesRead } = await handles.get(input).read(buffer); if (!bytesRead) break;
      await handles.get(output).write(buffer.subarray(0, bytesRead));
      if (copyFailure) throw Error('injected copy failure');
    }
  }
};
const kits = {
  '@kit.NetworkKit': {},
  '@kit.RemoteCommunicationKit': {},
  '@kit.AssetStoreKit': { asset: { Tag: { ALIAS: 1, RETURN_TYPE: 2 }, ReturnType: { ALL: 1 }, ErrorCode: { NOT_FOUND: 404 },
    query: async () => { throw Object.assign(Error('No optional connection'), { code: 404 }); } } },
  '@kit.ArkData': {
    preferences: { getPreferencesSync: () => ({ getSync: (_key, fallback) => fallback }) },
    uniformTypeDescriptor: { getTypeDescriptor: type => ({ belongsTo: parent => type === parent ||
      (parent === 'general.image' && ['general.jpeg', 'general.png', 'general.heic'].includes(type)) }) },
    unifiedDataChannel: { ProgressIndicator: { NONE: 0 }, ListenerStatus: { FINISHED: 0, PROCESSING: 1, CANCELED: 2 } }
  },
  '@kit.CoreFileKit': { fileIo, fileUri: { getUriFromPath: p => 'file://' + p }, picker: { DocumentViewPicker: class {
    async select(options) {
      assert.equal(options.fileSuffixFilters, undefined, 'The file picker must allow arbitrary regular files');
      pickerMaximum = options.maxSelectNumber;
      return selectedUris;
    }
  } } },
  '@kit.CameraKit': { camera: { CameraPosition: { CAMERA_POSITION_BACK: 1, CAMERA_POSITION_FRONT: 2 },
    getCameraManager: () => ({ getSupportedCameras: () => cameraDevices }) }, cameraPicker: {
    PickerMediaType: { PHOTO: 'photo' }, pick: async (context, mediaTypes, profile) => {
      assert.equal(mediaTypes.length, 1); assert.equal(mediaTypes[0], 'photo');
      assert.equal(profile.cameraPosition, expectedCameraPosition);
      cameraPath = disk(profile.saveUri); assert.ok(fs.existsSync(cameraPath));
      if (cameraOutcome === 'error') throw Error('injected camera failure');
      if (cameraOutcome === 'cancel') return { resultCode: -1, resultUri: '', mediaType: 'photo' };
      if (cameraOutcome === 'invalid') return { resultCode: 0, resultUri: '', mediaType: 'photo' };
      if (cameraOutcome === 'unreadable') return { resultCode: 0, resultUri: profile.saveUri + '.missing', mediaType: 'photo' };
      fs.writeFileSync(cameraPath, Buffer.from([255, 216, 255]));
      return { resultCode: 0, resultUri: profile.saveUri, mediaType: 'photo' };
    }
  } },
  '@kit.MediaLibraryKit': { photoAccessHelper: { PhotoViewMIMETypes: { IMAGE_TYPE: 1 }, PhotoViewPicker: class {
    async select(options) { pickerMaximum = options.maxSelectNumber; return { photoUris: selectedUris }; }
  } } },
  '@kit.ShareKit': { systemShare: { getSharedData: async () => ({ getRecords: () => sharedRecords }) } },
  '@kit.ImageKit': { image: {
    PixelMapFormat: { RGBA_8888: 3 }, createPixelMap: async (pixels, options) => {
      assert.equal(options.srcPixelFormat, 4); assert.equal(options.pixelFormat, 3);
      return { rgba: true, release: async () => { releasedConversions++; } };
    },
    createImageSource: () => ({ getImageInfo: async () => ({ size: { width: 16, height: 16 } }),
      createPixelMap: async () => ({ getImageInfo: async () => ({ size: { width: 16, height: 16 } }),
        release: async () => {} }), release: async () => {} }),
    createImagePacker: () => ({ packToData: async () => Uint8Array.from([255, 216, 255]).buffer, release: async () => {} })
  } }, '@kit.ArkGraphics2D': { drawing: {} },
  '@kit.ArkTS': { util: {
    generateRandomUUID: () => crypto.randomUUID(),
    TextEncoder: class { encodeInto(text) { return new TextEncoder().encode(text); } },
    TextDecoder: class { constructor(encoding, options) { this.decoder = new TextDecoder(encoding, options); } decodeToString(bytes, options) { return this.decoder.decode(bytes, options); } },
    Base64Helper: class { encodeToStringSync(bytes) { return Buffer.from(bytes).toString('base64'); } async encodeToString(bytes) { return this.encodeToStringSync(bytes); } decodeSync(text) { return Uint8Array.from(Buffer.from(text, 'base64')); } }
  } },
  '@kit.CryptoArchitectureKit': { cryptoFramework: { ...backupCrypto, createMd: () => { const hash = crypto.createHash('sha256'); return {
    update: async value => hash.update(value.data), digest: async () => ({ data: Uint8Array.from(hash.digest()) })
  }; } } },
  '@kit.BasicServicesKit': { deviceInfo: cameraDeviceInfo, zlib },
  '@kit.CoreVisionKit': { textRecognition: { recognizeText: async ({ pixelMap }) => {
    assert.equal(pixelMap.rgba, true, 'OCR only accepts RGBA pixels');
    if (scanText instanceof Error) throw scanText;
    return { value: scanText };
  } } },
  '@kit.PDFKit': { pdfService: { ParseResult: { PARSE_SUCCESS: 0 }, PdfMatrix: class {}, PdfDocument: class {
    loadDocument(p) { this.path = disk(p); assert.equal(fs.readFileSync(this.path).subarray(0, 4).toString(), '%PDF'); pdfReads++; return 0; }
    getPageCount() { return pdfPages.length; }
    getPage(i) { return { getTextContent: () => pdfPages[i], getWidth: () => 960, getHeight: () => 540,
      getAreaPixelMap: (area, width, height) => {
        assert.ok(fs.existsSync(this.path), 'Snapshot remains open across asynchronous page reads');
        assert.deepEqual([area.width, area.height, width, height], [960, 540, 2560, 1440]);
        return { getImageInfo: async () => ({ size: { width, height }, pixelFormat: 4 }),
          getPixelBytesNumber: () => 4, readPixelsToBuffer: async () => {},
          release: async () => { releasedBitmaps++; } };
      }, release() {} }; }
    releaseDocument() {}
  } } }
};
const t = (text, values = []) => text.replace(/\{(\d+)\}/g, (_, i) => String(values[i]));
function mock(name, value) { cache.set(path.join(source, name + '.ets'), value); }
mock('model/I18n', { t }); mock('model/Diagnostics', { Diagnostics: { acceptsLog: () => false, log() {}, begin: () => 0, end() {} } });
mock('services/ProjectFolderAccess', { ProjectFolderAccess: { activate: async () => {} } });
mock('services/NativeActions', { exportFile: async () => {} });
function compile(text) { return compileModule(text, { decorators: true }); }
function load(name) {
  const file = path.resolve(source, name.endsWith('.ets') ? name : name + '.ets');
  if (cache.has(file)) return cache.get(file);
  const exports = {}; cache.set(file, exports);
  vm.runInNewContext(compile(fs.readFileSync(file, 'utf8')), { exports, ArrayBuffer, Uint8Array, DataView, Error, Map, Set, console,
    setTimeout, clearTimeout, Observed: cls => cls, canIUse: capability =>
      ['SystemCapability.Multimedia.Camera.Core', 'SystemCapability.AI.OCR.TextRecognition'].includes(capability),
    require: id => id === './HuaweiAccount' ? { huaweiAccount: backupAccount } : id.startsWith('.') ? load(path.resolve(path.dirname(file), id)) : assert.ok(id in kits, id) || kits[id]
  }, { filename: file });
  return exports;
}
const zip = parts => createArchive(Object.entries(parts), { descriptor: false });
const { Attachments } = load('services/Attachments'), { WorkspaceStore } = load('model/WorkspaceStore');
const { NativeWorkspaceFiles } = load('services/NativeWorkspaceFiles'), { WorkspaceTools } = load('services/WorkspaceTools');
const { Cancellation } = load('services/Cancellation'), { validateAttachments } = load('model/Productivity');
const { emptyData } = load('model/Conversation');
const root = '/sandbox/app', workspace = new WorkspaceStore(root);
const files = id => new NativeWorkspaceFiles(workspace.pathFor(id));
const tools = id => new WorkspaceTools(files(id));
const invoke = (toolset, name, args) => toolset.execute({ id: 'call', function: { name, arguments: JSON.stringify(args) } }, new Cancellation());
async function attach(name, bytes, id = 'chat') {
  const uri = root + '/' + name; fs.writeFileSync(disk(uri), bytes);
  const staged = await Attachments.import(uri, false);
  await workspace.ensureThread(id);
  return (await Attachments.inWorkspace([staged], id))[0];
}
async function backupWorkspaceOrderTest(createBackupFile) {
  const { WorkspaceRetention } = load('services/WorkspaceRetention');
  const inventory = WorkspaceRetention.inventory;
  const app = '/sandbox/backup-order';
  const context = { cacheDir: app + '/cache', getApplicationContext: () => ({ filesDir: app }) };
  fs.mkdirSync(disk(context.cacheDir), { recursive: true });
  const data = emptyData();
  data.activeThreadId = 'chat';
  data.threads = [{ id: 'chat', title: 'Chat', messages: [], updatedAt: 1 }];
  const rows = [
    ['orphan', []], ['source', []], ['board', ['life-boards']], ['chat', ['mini-apps']],
    ['panel', ['life-panels', 'life-boards'], ['source', 'chat', 'board', 'source']],
    ['legacy', ['mini-apps', 'life-panels']]
  ];
  for (const [id] of rows) {
    const dir = disk(app + '/workspace/' + id);
    fs.mkdirSync(dir, { recursive: true });
    fs.writeFileSync(path.join(dir, 'note.txt'), id);
  }
  try {
    WorkspaceRetention.inventory = async () => rows.map(([id, manifests, sources = []]) => ({ id, manifests, sources }));
    const file = await createBackupFile(context, data);
    const result = legacyBackupFixture(fs.readFileSync(disk(file)));
    assert.deepEqual(result.files.map(item => item.workspaceId), ['chat', 'legacy', 'panel', 'board', 'source', 'orphan']);
    assert.deepEqual(result.miniAppWorkspaceIds, ['legacy']);
    assert.deepEqual(result.lifePanelWorkspaceIds, ['panel']);
    assert.deepEqual(result.lifeBoardWorkspaceIds, ['board']);
    assert.deepEqual(result.lifePanelSourceWorkspaceIds, ['source']);
    assert.deepEqual(result.orphanWorkspaceIds, ['orphan']);
  } finally { WorkspaceRetention.inventory = inventory; }
}

async function workspaceCommitFailures() {
  const id = 'file-writes';
  await workspace.ensureThread(id);
  const dir = disk(workspace.pathFor(id)), store = files(id);
  const { write, close, rename } = fileIo;
  const { writeConversationFile } = load('services/ConversationWriter');
  try {
    fileIo.rename = async () => { throw Error('baseline rename failed'); };
    await assert.rejects(store.write('note.txt', 'test', new Cancellation()), /baseline rename failed/);
    assert.deepEqual(fs.readdirSync(path.join(dir, '.tinybot-review')), [], 'discard an unpublished baseline');
    assert.ok(!fs.existsSync(path.join(dir, 'note.txt')));
    fileIo.rename = rename;
    const failure = Object.assign(Error('short disk'), { code: 999 });
    fileIo.write = async () => { throw failure; };
    fileIo.close = async file => { await close(file); throw Error('secondary close'); };
    await assert.rejects(store.createJobOutput('error.bin', Uint8Array.of(42), new Cancellation()), err => err === failure);
    const conversation = workspace.pathFor(id) + '/conversation.json';
    await assert.rejects(writeConversationFile(conversation, '{}'), err => err === failure);
    fileIo.close = close;
    const large = new Uint8Array(2 * 1024 * 1024 + 17);
    large[large.length - 1] = 91;
    let largestRetry = 0, first;
    fileIo.write = (fd, data, options) => {
      if (!options.offset) first = data;
      else largestRetry = Math.max(largestRetry, data.byteLength);
      return write(fd, data.slice(0, 64 * 1024), options);
    };
    await store.createJobOutput('large.bin', large, new Cancellation());
    assert.ok(first === large.buffer, 'the normal full write reuses the original buffer');
    assert.ok(largestRetry > 0 && largestRetry <= 256 * 1024, 'largest retry buffer: ' + largestRetry);
    assert.ok(fs.readFileSync(path.join(dir, 'large.bin')).equals(Buffer.from(large)));
    fileIo.write = (fd, data, options) => write(fd, data.slice(0, 2), options);
    const text = JSON.stringify({ title: '聊天🚲' });
    assert.equal(await writeConversationFile(conversation, text), Buffer.byteLength(text));
    assert.equal(fs.readFileSync(disk(conversation), 'utf8'), text);
    const view = Uint8Array.of(0, 1, 2, 3, 4, 5).subarray(1, 5);
    await store.createJobOutput('slice.bin', view, new Cancellation());
    assert.deepEqual([...fs.readFileSync(path.join(dir, 'slice.bin'))], [...view], 'write only the requested byte range');
    await store.write('note.txt', '中文 📝', new Cancellation());
    assert.equal(fs.readFileSync(path.join(dir, 'note.txt'), 'utf8'), '中文 📝');
    assert.ok(!fs.readdirSync(dir).some(name => name.endsWith('.tmp')));
    assert.equal(handles.size, 0);
  } finally { Object.assign(fileIo, { write, close, rename }); }
  console.log('PASS workspace baseline and job outputs commit complete byte ranges or discard temporary files');
}

async function main() {
  fs.mkdirSync(disk(root + '/cache'), { recursive: true }); Attachments.configure(root);
  const imageKit = kits['@kit.ImageKit'].image;
  const originalSource = imageKit.createImageSource, originalWrite = fileIo.write;
  const originalPacker = imageKit.createImagePacker, primary = Error('encoding failed');
  const disposed = [];
  try {
    const failRelease = name => async () => { disposed.push(name); throw Error(name + ' release failed'); };
    imageKit.createImageSource = () => ({
      getImageInfo: async () => ({ size: { width: 12, height: 9 } }), release: failRelease('source'),
      createPixelMap: async () => ({
        getImageInfo: async () => ({ size: { width: 12, height: 9 } }), release: failRelease('pixel')
      })
    });
    imageKit.createImagePacker = () => ({ packToData: async () => { throw primary; }, release: failRelease('packer') });
    await assert.rejects(Attachments.saveInspection(new Uint8Array(4), 'photo.jpg'), error => error === primary);
    assert.deepEqual(disposed, ['packer', 'pixel', 'source']);
  } finally { imageKit.createImagePacker = originalPacker; imageKit.createImageSource = originalSource; }
  try {
    imageKit.createImageSource = () => { throw Error('Cannot decode image'); };
    assert.equal(await Attachments.saveImportedFile(new ArrayBuffer(3), 'bad.png', true), undefined);
    imageKit.createImageSource = originalSource;
    fileIo.write = async () => { throw Error('Device full'); };
    await assert.rejects(Attachments.saveImportedFile(new ArrayBuffer(3), 'ok.png', true), /Device full/);
  } finally {
    imageKit.createImageSource = originalSource;
    fileIo.write = originalWrite;
  }
  console.log('PASS DeepSeek skips undecodable images but reports storage failures');
  await workspace.ensureThread('existing');
  await workspaceCommitFailures();
  await workspace.ensureThread('linux-exports');
  const batch = files('linux-exports');
  const exportsRoot = disk(workspace.pathFor('linux-exports'));
  const probe = name => batch.jobOutputConflicts(name, new Cancellation());
  assert.equal((await probe('new/deep/file.csv')).length, 0);
  assert.deepEqual(fs.readdirSync(exportsRoot), [], 'An output check cannot create directories');
  const names = ['first.txt', 'second.txt'];
  const fill = async (i, fd) => { await fileIo.write(fd, new TextEncoder().encode('data-' + i), { offset: 0 }); };
  const publish = (commit = async () => {}, signal = new Cancellation()) =>
    batch.createJobOutputs(names, signal, fill, commit);
  await assert.rejects(publish(async () => { throw Error('snapshot commit failed'); }), /snapshot commit failed/);
  assert.deepEqual(fs.readdirSync(exportsRoot), [], 'Rollback includes all new outputs and staging files');
  const cancelled = new Cancellation();
  await assert.rejects(batch.createJobOutputs(names, cancelled, async (i, fd) => {
    await fill(i, fd);
    cancelled.cancel();
  }, assert.fail), { code: 'CANCELLED' });
  assert.deepEqual(fs.readdirSync(exportsRoot), []);
  fs.writeFileSync(path.join(exportsRoot, names[1]), 'preserve');
  await assert.rejects(publish(), { code: 'FS_NOT_OBSERVED' });
  assert.deepEqual(fs.readdirSync(exportsRoot), [names[1]]);
  assert.equal(fs.readFileSync(path.join(exportsRoot, names[1]), 'utf8'), 'preserve');
  fs.unlinkSync(path.join(exportsRoot, names[1]));
  await publish();
  assert.deepEqual(names.map(name => fs.readFileSync(path.join(exportsRoot, name), 'utf8')), ['data-0', 'data-1']);
  assert.deepEqual(Array.from(await probe('first.txt')).sort(), names);
  assert.equal((await probe('third.txt')).length, 0);
  await assert.rejects(probe('first.txt/sub.txt'));
  fs.mkdirSync(path.join(exportsRoot, 'nested'));
  fs.writeFileSync(path.join(exportsRoot, 'nested', 'first.txt'), 'preserve');
  assert.deepEqual(Array.from(await probe('nested/first.txt')), ['nested/first.txt']);
  await assert.rejects(batch.jobOutputConflicts('first.txt', cancelled), { code: 'CANCELLED' });
  for (const invalid of ['attachments/input', '../escape', '.tinybot-control', 'life-boards/b/data']) {
    await assert.rejects(probe(invalid), { code: 'FS_INVALID_PATH' });
    await assert.rejects(batch.createJobOutputs([invalid], new Cancellation(), assert.fail, assert.fail), { code: 'FS_INVALID_PATH' });
  }
  const originalAccess = fileIo.access, originalStat = fileIo.lstat;
  let lookups = 0;
  try {
    fileIo.access = () => assert.fail('An existing directory needs only lstat');
    fileIo.lstat = async path => { lookups++; return originalStat(path); };
    await workspace.ensureThread('existing');
    await workspace.requireWorkspace('existing');
    assert.equal(lookups, 4, 'One lookup per root and workspace for each caller');
    await assert.rejects(workspace.requireWorkspace('absent'), /从备份恢复/);
    fileIo.lstat = async () => { throw Object.assign(Error('Denied'), { code: 13900013 }); };
    await assert.rejects(workspace.ensureThread('denied'), { code: 13900013 });
    assert.ok(!fs.existsSync(disk(workspace.pathFor('denied'))));
  } finally { fileIo.access = originalAccess; fileIo.lstat = originalStat; }
  const raw = Buffer.from('\uFEFFalpha\r\n中文🙂\r\nEND');
  const item = await attach('资料.txt', raw);
  assert.deepEqual(fs.readFileSync(disk(Attachments.path(item))), raw);
  assert.equal(item.text, undefined); assert.equal(item.workspaceId, 'chat');
  fs.unlinkSync(disk(root + '/资料.txt'));
  const hydrated = (await Attachments.hydrate([{ role: 'user', content: 'read', attachments: [item] }]))[0];
  assert.ok(hydrated.content.includes(item.path)); assert.ok(!hydrated.content.includes('alpha'));
  assert.equal(JSON.parse(await invoke(tools('chat'), 'read_file', { path: item.path })).content, 'alpha\r\n中文🙂\r\nEND');
  await assert.rejects(invoke(tools('chat'), 'write_file', { path: item.path, content: 'overwrite' }), /Original attachments/);
  const duplicate = await attach('资料.txt', 'different'); assert.notEqual(duplicate.path, item.path);
  assert.deepEqual(fs.readFileSync(disk(Attachments.path(item))), raw);
  await workspace.ensureThread('branch');
  const branchItem = (await Attachments.inWorkspace([item], 'branch'))[0];
  assert.equal(branchItem.path, item.path); assert.deepEqual(fs.readFileSync(disk(Attachments.path(branchItem))), raw);
  assert.equal((await Attachments.inWorkspace([item], 'branch'))[0].workspaceId, 'branch');
  for (const patch of [{ path: '../escape' }, { name: '../escape' }, { workspaceId: '../escape' }, { text: 'inline' }]) {
    assert.throws(() => validateAttachments([{ ...item, ...patch }]));
  }
  console.log('PASS byte-preserving imports, path-only model input, same-name files, branch copies and write protection');

  const documents = [
    ['report.docx', { 'word/document.xml': '<w:document><w:p><w:t>' + 'x'.repeat(40000) + 'END_DOC</w:t></w:p></w:document>' }, 'END_DOC'],
    ['slides.pptx', { 'ppt/slides/slide1.xml': '<a:p><a:t>Slide one</a:t></a:p>', 'ppt/slides/slide2.xml': '<a:p><a:t>Slide two</a:t></a:p>' }, 'Slide two'],
    ['table.xlsx', { 'xl/sharedStrings.xml': '<sst><si><t>Revenue</t></si></sst>', 'xl/worksheets/sheet1.xml': '<worksheet><row><c r="A1" t="s"><v>0</v></c><c r="B1" s="1"/><c r="C1"><v>42</v></c></row></worksheet>' }, 'A1: Revenue\nC1: 42']
  ];
  for (const [name, parts, expected] of documents) {
    const bytes = zip(parts), doc = await attach(name, bytes); let offset = 1, column = 1, joined = '';
    while (true) {
      const page = JSON.parse(await invoke(tools('chat'), 'read_file', { path: doc.path, offset, column, maxBytes: 1024 }));
      joined += page.content; if (!page.truncated) break;
      offset = page.nextOffset; column = page.nextColumn;
    }
    assert.ok(joined.includes(expected)); assert.deepEqual(fs.readFileSync(disk(Attachments.path(doc))), bytes);
  }
  pdfPages = Array.from({ length: 105 }, (_, index) => 'page-' + (index + 1) + '-' + 'x'.repeat(400));
  const pdf = await attach('paper.pdf', '%PDF fixture'); assert.equal(pdfReads, 0);
  const pdfText = JSON.parse(await invoke(tools('chat'), 'read_file', { path: pdf.path, maxBytes: 100000 })).content;
  assert.ok(pdfText.includes('page-105')); assert.ok(pdfText.length > 31000); assert.equal(pdfReads, 1);
  assert.ok(!fs.readdirSync(disk(workspace.pathFor('chat'))).some(name => name.startsWith('.tinybot-pdf-')));
  pdfPages = ['']; await assert.rejects(invoke(tools('chat'), 'read_file', { path: pdf.path }), /没有可提取的文字/);
  pdfPages = ['native', ' ', '']; scanText = '扫描内容';
  const mixed = JSON.parse(await invoke(tools('chat'), 'read_file', { path: pdf.path })).content;
  assert.equal(mixed, '\n[第 1 页]\nnative\n[第 2 页]\n扫描内容\n[第 3 页]\n扫描内容');
  assert.equal(releasedBitmaps, 3, 'Only image-only pages render a bitmap, including the blank test');
  scanText = Error('OCR service unavailable');
  await assert.rejects(invoke(tools('chat'), 'read_file', { path: pdf.path }), /第 2 页文字识别失败.*OCR service unavailable/);
  assert.equal(releasedBitmaps, 4, 'An OCR failure also releases the bitmap');
  assert.equal(releasedConversions, releasedBitmaps, 'Every converted OCR input was released');
  const convert = imageKit.createPixelMap;
  const released = [];
  try {
    const { recognizePage } = load('services/PdfOcr');
    imageKit.createPixelMap = async () => ({ rgba: true, release: async () => { released.push('rgba'); throw Error('release'); } });
    await assert.rejects(recognizePage({
      getWidth: () => 10, getHeight: () => 10, getAreaPixelMap: () => ({
        getImageInfo: async () => ({ size: { width: 10, height: 10 }, pixelFormat: 4 }),
        getPixelBytesNumber: () => 4, readPixelsToBuffer: async () => {},
        release: async () => { released.push('original'); throw Error('release'); }
      })
    }), error => error === scanText);
    assert.deepEqual(released, ['rgba', 'original']);
  } finally { imageKit.createPixelMap = convert; }
  const readSchema = tools('chat').definitions().find(def => def.function.name === 'read_file').function.parameters;
  assert.equal(readSchema.properties.forceOcr.type, 'boolean');
  assert.ok(!readSchema.required.includes('forceOcr'));
  pdfPages = ['Title only']; scanText = 'Title only\nText inside diagram';
  const readPdf = async args => JSON.parse(await invoke(tools('chat'), 'read_file', { path: pdf.path, ...args }));
  assert.equal((await readPdf({ forceOcr: false })).content, '\n[第 1 页]\nTitle only');
  const forced = await readPdf({ forceOcr: true, limit: 3 });
  assert.equal(forced.content, '\n[第 1 页]\nTitle only\n');
  assert.ok(forced.truncated);
  assert.equal((await readPdf({ forceOcr: true, offset: forced.nextOffset, column: forced.nextColumn })).content, 'Text inside diagram');
  assert.equal((await readPdf({})).content, '\n[第 1 页]\nTitle only', 'Forced OCR only affects one call');
  await assert.rejects(readPdf({ forceOcr: 'true' }), /forceOcr/);
  await assert.rejects(invoke(tools('chat'), 'read_file', { path: item.path, forceOcr: true }), /forceOcr/);
  const emptyOffice = [
    ['empty.docx', { 'word/document.xml': '<w:document><w:body><w:p/></w:body></w:document>' }],
    ['empty.pptx', { 'ppt/slides/slide1.xml': '<a:p><a:t> </a:t></a:p>' }],
    ['empty.xlsx', { 'xl/worksheets/sheet1.xml': '<worksheet><row><c r="A1" t="inlineStr"><is><t> </t></is></c></row></worksheet>' }]
  ];
  for (const [name, parts] of emptyOffice) {
    const document = await attach(name, zip(parts));
    await assert.rejects(invoke(tools('chat'), 'read_file', { path: document.path }), /没有可提取的文字/);
  }
  const broken = await attach('broken.docx', 'not a zip'); await assert.rejects(invoke(tools('chat'), 'read_file', { path: broken.path }));
  const binary = await attach('binary.dat', Buffer.from([0xff, 0, 0xfe])); await assert.rejects(invoke(tools('chat'), 'read_file', { path: binary.path }));
  const closeFile = fileIo.close, deleteFile = fileIo.unlink, deleteFolder = fileIo.rmdir;
  let closes = 0, unlinks = 0, removals = 0;
  copyFailure = true;
  try {
    await assert.rejects(attach('copy-error.bin', 'partial'), /injected copy failure/);
    assert.equal(handles.size, 0);
    fileIo.close = async file => { await closeFile(file); closes++; throw Error('close failed'); };
    fileIo.unlink = async path => { await deleteFile(path); unlinks++; throw Error('unlink failed'); };
    fileIo.rmdir = async path => { await deleteFolder(path); removals++; throw Error('cleanup failed'); };
    await assert.rejects(attach('failure.bin', 'partial'), /injected copy failure/);
    assert.deepEqual([closes, unlinks, removals], [2, 1, 1], 'try each cleanup exactly once even after another fails');
  } finally {
    fileIo.close = closeFile; fileIo.unlink = deleteFile; fileIo.rmdir = deleteFolder;
    copyFailure = false;
  }
  assert.equal(handles.size, 0);
  console.log('PASS lazy PDF/Office extraction, pagination past old cutoffs, scan/invalid-file errors and copy failure cleanup');

  const largeId = 'large-documents';
  const largePdfBytes = Buffer.concat([Buffer.from('%PDF fixture'), Buffer.alloc(9 * 1024 * 1024)]);
  const largePdf = await attach('large.pdf', largePdfBytes, largeId); pdfPages = ['large PDF text'];
  const previousReads = jsReads;
  assert.equal(JSON.parse(await invoke(tools(largeId), 'read_file', { path: largePdf.path })).content.trim(), '[第 1 页]\nlarge PDF text');
  assert.equal(jsReads, previousReads, 'PDF source bytes use native copying without a JS full-file read');
  const archive = zip({ 'word/document.xml': '<w:p><w:t>Large archive text</w:t></w:p>', 'word/media/photo.bin': crypto.randomBytes(9 * 1024 * 1024) });
  assert.ok(archive.length > 8 * 1024 * 1024);
  const largeDoc = await attach('large.docx', archive, largeId);
  assert.match(JSON.parse(await invoke(tools(largeId), 'read_file', { path: largeDoc.path })).content, /Large archive text/);
  const expandedParts = {};
  for (let index = 1; index <= 4; index++) expandedParts['ppt/slides/slide' + index + '.xml'] = '<a:p><a:t>' + 'x'.repeat(2 * 1024 * 1024 + 40) + 'END_' + index + '</a:t></a:p>';
  const expanded = await attach('large-text.pptx', zip(expandedParts), largeId);
  const expandedText = JSON.parse(await invoke(tools(largeId), 'read_file', { path: expanded.path, maxBytes: 12 * 1024 * 1024 }));
  assert.ok(expandedText.content.length > 8 * 1024 * 1024); assert.match(expandedText.content, /END_4/); assert.equal(expandedText.truncated, false);
  const manyParts = { 'word/document.xml': '<w:p><w:t>Many entries</w:t></w:p>' };
  for (let index = 0; index < 3001; index++) manyParts['word/media/' + index + '.bin'] = 'x';
  const manyDoc = await attach('many-parts.docx', zip(manyParts), largeId);
  assert.match(JSON.parse(await invoke(tools(largeId), 'read_file', { path: manyDoc.path })).content, /Many entries/);
  assert.equal(handles.size, 0);
  console.log('PASS PDF/Office above 8 MiB, XML above 2 MiB, extracted text above 8 MiB and archives above 3000 entries');

  const { createBackupFile, readBackupFile } = load('services/Backup');
  const data = emptyData(); data.activeThreadId = 'chat';
  data.threads = [{ id: 'chat', title: 'Files', updatedAt: 1, messages: [], attachments: [item, pdf] },
    { id: 'branch', title: 'Branch', updatedAt: 1, messages: [], attachments: [branchItem] }];
  const context = { cacheDir: root + '/cache', getApplicationContext: () => ({ filesDir: root }) };
  await skillArchiveBackupTest(context);
  await backupWorkspaceOrderTest(createBackupFile);
  const backup = await createBackupFile(context, data), envelope = legacyBackupFixture(fs.readFileSync(disk(backup)));
  assert.equal(envelope.attachments.length, 2); assert.ok(!envelope.files.some(file => file.path === item.path));
  const restoredRoot = '/sandbox/restored'; fs.mkdirSync(disk(restoredRoot + '/cache'), { recursive: true });
  const restoredContext = { cacheDir: restoredRoot + '/cache', getApplicationContext: () => ({ filesDir: restoredRoot }) };
  Attachments.configure(restoredRoot);
  const restored = await readBackupFile(restoredContext, backup, emptyData());
  for (const thread of restored.threads) {
    assert.equal(thread.attachments[0].workspaceId, thread.id);
    assert.deepEqual(fs.readFileSync(disk(Attachments.path(thread.attachments[0]))), raw);
  }
  assert.equal((await readBackupFile(restoredContext, backup, restored)).threads.length, 0);
  console.log('PASS backup stores original bytes once, restores each branch path and skips already-restored chats');

  const legacy = { id: 'legacy', name: 'old.txt', path: 'legacy.txt', mime: 'text/plain', size: 3, text: 'old' };
  validateAttachments([legacy]);
  const legacyTools = new (load('services/AttachmentTools').AttachmentTools)([legacy]);
  assert.equal(JSON.parse(await invoke(legacyTools, 'read_attachment', { id: 'legacy' })).content, 'old');
  const photo = { id: 'photo', name: 'photo.jpg', path: 'photo.jpg', mime: 'image/jpeg', size: 3 };
  fs.writeFileSync(disk(restoredRoot + '/attachments/photo.jpg'), Buffer.from([255, 216, 255]));
  assert.equal((await Attachments.hydrate([{ role: 'user', content: '', attachments: [photo] }]))[0].images[0], 'data:image/jpeg;base64,/9j/');
  assert.equal(handles.size, 0);
  console.log('PASS historical text attachments and image model input remain readable');

  // Exercise the actual session admission/fork lifecycle; provider generation is not used here.
  Attachments.configure(root);
  const { SessionService } = load('services/SessionService');
  let saved = emptyData(); saved.activeThreadId = 'session';
  saved.threads = [{ id: 'session', title: 'Session', updatedAt: 1, messages: [], attachments: [] }];
  const repository = { load: async () => JSON.parse(JSON.stringify(saved)), save: async value => { saved = JSON.parse(JSON.stringify(value)); } };
  const resources = {
    createId: () => crypto.randomUUID(), configureProviders() {}, reportError() {},
    ensureWorkspace: (id, workspaceId) => workspace.ensureThread(workspaceId || id),
    prepareAttachments: async (items, id, workspaceId) => { await workspace.ensureThread(workspaceId || id); return Attachments.inWorkspace(items, workspaceId || id); }
  };
  const runtime = { fork() { return this; } };
  const session = new SessionService(repository, runtime, {}, resources);
  session.refreshContext = () => {}; // Model projection itself is verified above against Attachments.hydrate.
  await session.initialize();
  fs.writeFileSync(disk(root + '/session.txt'), 'session document');
  const pending = await Attachments.import(root + '/session.txt', false);
  assert.equal(await session.setAttachments([pending]), true);
  assert.equal(saved.threads[0].attachments[0].workspaceId, 'session');
  const beforeFailure = JSON.stringify(saved);
  const rejected = await Attachments.import(root + '/session.txt', false);
  copyFailure = true; assert.equal(await session.setAttachments([rejected]), false); copyFailure = false;
  assert.equal(JSON.stringify(saved), beforeFailure, 'A failed copy never becomes a persisted attachment');
  const committed = saved.threads[0].attachments[0];
  const history = session.snapshot();
  history.threads[0].messages = [{ id: 'user', role: 'user', content: 'Read', status: 'complete', error: '', attachments: [committed] },
    { id: 'answer', role: 'assistant', content: 'Done', status: 'complete', error: '' }];
  saved = history;
  const reopened = new SessionService(repository, runtime, {}, resources); reopened.refreshContext = () => {};
  await reopened.initialize(); assert.equal(await reopened.forkThread('answer'), true);
  const fork = saved.threads.find(thread => thread.id === saved.activeThreadId), copied = fork.messages[0].attachments[0];
  assert.equal(copied.workspaceId, fork.id); assert.equal(copied.path, committed.path);
  assert.equal(fs.readFileSync(disk(Attachments.path(copied)), 'utf8'), 'session document');
  console.log('PASS session commits only prepared files, retains drafts on copy failure and copies historical files into forks');

  const projectItem = await attach('project.xlsx', zip({ 'xl/worksheets/sheet1.xml': '<worksheet><c r="A1"><v>42</v></c></worksheet>' }), 'project-original');
  const projectData = emptyData(); projectData.activeThreadId = 'project-chat';
  projectData.projects = [{ id: 'project', workspaceId: 'project-original', name: 'Project', instructions: '', createdAt: 1, updatedAt: 1 }];
  projectData.threads = [{ id: 'project-chat', projectId: 'project', title: 'Project', updatedAt: 1, messages: [], attachments: [projectItem] }];
  const projectBackup = await createBackupFile(context, projectData);
  Attachments.configure(restoredRoot);
  const restoredProject = await readBackupFile(restoredContext, projectBackup, emptyData());
  const projectCopy = restoredProject.threads[0].attachments[0];
  assert.notEqual(projectCopy.workspaceId, 'project-original');
  assert.equal(projectCopy.workspaceId, restoredProject.projects[0].workspaceId);
  assert.equal(projectCopy.path, projectItem.path);
  assert.deepEqual(fs.readFileSync(disk(Attachments.path(projectCopy))), fs.readFileSync(disk(root + '/project.xlsx')));
  const existingProject = emptyData(); existingProject.projects = [{ ...projectData.projects[0], workspaceId: 'project-existing' }];
  await new WorkspaceStore(restoredRoot).ensureThread('project-existing');
  const intoExisting = await readBackupFile(restoredContext, projectBackup, existingProject);
  assert.equal(intoExisting.threads[0].attachments[0].workspaceId, 'project-existing');
  assert.ok(fs.existsSync(disk(Attachments.path(intoExisting.threads[0].attachments[0]))));
  assert.equal(handles.size, 0);
  console.log('PASS original attachments restore into fresh and existing project workspaces');

  // Exercise real selection, import, session persistence and model hydration at the shared limit.
  {
  cache.delete(path.join(source, 'services/NativeActions.ets'));
  const { selectAttachments, ShareInbox } = load('services/NativeActions');
  const { MAX_MESSAGE_ATTACHMENTS } = load('model/Productivity');
  Attachments.configure(root);
  const { captureAttachment } = load('services/CameraCapture');
  const captured = await captureAttachment({ cacheDir: root });
  assert.equal(captured.length, 1); validateAttachments(captured);
  assert.equal(captured[0].mime, 'image/jpeg'); assert.ok(!fs.existsSync(cameraPath));
  assert.equal(await reopened.setAttachments(captured), true);
  assert.equal((await Attachments.hydrate([{ role: 'user', content: '', attachments: captured }]))[0].images.length, 1);
  cameraOutcome = 'cancel';
  assert.equal((await captureAttachment({ cacheDir: root })).length, 0); assert.ok(!fs.existsSync(cameraPath));
  for (const outcome of ['error', 'invalid', 'unreadable']) {
    cameraOutcome = outcome;
    await assert.rejects(captureAttachment({ cacheDir: root }), outcome === 'error' ? /injected camera failure/ : outcome === 'invalid' ? /相机未返回有效照片/ : /ENOENT/);
    assert.ok(!fs.existsSync(cameraPath));
  }
  console.log('PASS captured photo persists and hydrates; cancellation, invalid results and camera/import failures clean temporary files');

  cameraDeviceInfo.deviceType = '2in1';
  cache.delete(path.join(source, 'common/DeviceForm.ets'));
  cache.delete(path.join(source, 'services/CameraCapture.ets'));
  const captureOnPc = load('services/CameraCapture').captureAttachment;
  cameraOutcome = 'photo';
  cameraDevices = [{ cameraPosition: 2 }];
  expectedCameraPosition = 2;
  assert.equal((await captureOnPc({ cacheDir: root })).length, 1);
  cameraDevices = [];
  await assert.rejects(captureOnPc({ cacheDir: root }), /当前设备没有可用的摄像头/);
  assert.equal(fs.readdirSync(disk(root)).some(name => name.startsWith('camera-')), false);
  cameraDeviceInfo.deviceType = 'phone';
  console.log('PASS a front-only PC can capture an attachment and a PC with no camera reports the error');
  selectedUris = Array.from({ length: 10 }, (_, index) => {
    const uri = root + '/selected-' + index + '.jpg'; fs.writeFileSync(disk(uri), Buffer.from([255, 216, 255])); return uri;
  });
  const photos = await selectAttachments({}, true, MAX_MESSAGE_ATTACHMENTS);
  assert.equal(pickerMaximum, 10); assert.equal(photos.length, 10); validateAttachments(photos);
  assert.equal(await reopened.setAttachments(photos), true);
  assert.equal(load('model/Conversation').parseAppData(JSON.stringify(saved)).threads.find(t => t.id === saved.activeThreadId).attachments.length, 10);
  assert.equal((await Attachments.hydrate([{ role: 'user', content: '', attachments: photos }]))[0].images.length, 10);
  const beforeOverflow = JSON.stringify(saved);
  assert.equal(await reopened.setAttachments(photos.concat([{ ...photos[0], id: 'eleventh', path: 'eleventh.jpg' }])), false);
  assert.match(reopened.state.error, /10/); assert.equal(JSON.stringify(saved), beforeOverflow);
  selectedUris = Array(10).fill(root + '/session.txt');
  const documents = await selectAttachments({}, false, MAX_MESSAGE_ATTACHMENTS);
  assert.equal(pickerMaximum, 10); assert.equal(documents.length, 10);
  assert.equal(await reopened.setAttachments(documents), true);
  assert.equal(await reopened.setAttachments(documents.slice(0, 5).concat(photos.slice(0, 5))), true);
  await assert.rejects(selectAttachments({}, false, 0), /10/);
  console.log('PASS ten images, ten files and mixed attachments persist and reload; ten images reach model input and an eleventh cannot replace the draft');

  const names = ['代码.py', 'app.ts', 'config.yaml', 'data.sql', 'index.html', 'logo.svg', 'Makefile', 'data.zip', 'clip.mp4', 'scan.jpg'];
  selectedUris = names.map((name, index) => {
    const uri = root + '/' + name;
    fs.writeFileSync(disk(uri), index < 7 ? 'original-body-' + index : Buffer.from([0xff, 0, index]));
    return uri;
  });
  const originals = await selectAttachments({}, false, 10);
  assert.equal(await reopened.setAttachments(originals), true);
  const attached = reopened.active.attachments;
  const request = (await Attachments.hydrate([{ role: 'user', content: 'Inspect', attachments: attached }]))[0];
  assert.equal(attached.length, 10);
  assert.ok(!request.content.includes('original-body-') && !request.images?.length);
  for (const [index, item] of attached.entries()) {
    assert.equal(item.original, true);
    assert.equal(item.workspaceId, reopened.active.id);
    assert.equal(item.path, 'attachments/' + item.id + '/' + names[index]);
    assert.ok(request.content.includes(item.path));
    assert.deepEqual(fs.readFileSync(disk(Attachments.path(item))), fs.readFileSync(disk(selectedUris[index])));
  }
  assert.equal(JSON.parse(await invoke(tools(reopened.active.id), 'read_file', { path: attached[0].path })).content, 'original-body-0');
  const staging = disk(root + '/attachments/attachments');
  const beforeCancel = fs.readdirSync(staging);
  let current = true;
  await assert.rejects(selectAttachments({}, false, 10, () => { const prior = current; current = false; return prior; }), /对话已切换/);
  selectedUris = [root + '/代码.py', root + '/missing.zip'];
  await assert.rejects(selectAttachments({}, false, 10), /ENOENT/);
  assert.deepEqual(fs.readdirSync(staging), beforeCancel, 'Canceled and failed batches leave no partial files or directories');
  console.log('PASS arbitrary file extensions, binary originals, workspace paths in requests, and picker rollback');

  for (const photo of [false, true]) {
    sharedRecords = Array.from({ length: 10 }, (_, index) => ({ utd: photo ? 'general.image' : 'general.text',
      uri: 'file://' + root + (photo ? '/selected-' + index + '.jpg' : '/session.txt') }));
    await ShareInbox.receive({ action: 'ohos.want.action.sendData' }, root);
    const received = ShareInbox.take(); assert.equal(received.error, ''); assert.equal(received.attachments.length, 10);
    validateAttachments(received.attachments);
  }
  sharedRecords.push(sharedRecords[0]);
  await ShareInbox.receive({ action: 'ohos.want.action.sendData' }, root);
  const overflow = ShareInbox.take(); assert.match(overflow.error, /10/); assert.equal(overflow.attachments.length, 0);
  const manifest = fs.readFileSync(path.resolve(source, '../module.json5'), 'utf8');
  const limits = [...manifest.matchAll(/"maxFileSupported":\s*(\d+)/g)].map(match => Number(match[1]));
  assert.equal(limits.length, 7); assert.ok(limits.every(limit => limit === MAX_MESSAGE_ATTACHMENTS));
  assert.equal(handles.size, 0);
  console.log('PASS system share accepts ten images/files, rejects eleven before importing, and all declared share types match the limit');

  const { AttachmentDrop, droppedFiles, importDroppedAttachments, ATTACHMENT_DROP_TYPES, TEXT_DROP_TYPES } = load('services/AttachmentDrop');
  const record = (uri, type = 'general.file') => ({ getTypes: () => ['general.file-uri', type],
    getType: () => type, getEntry: () => ({ oriUri: uri, fileType: type }) });
  const dragData = records => ({ getRecords: () => records });
  const uri = 'file://' + root + '/session.txt', photoUri = 'file://' + root + '/selected-0.jpg';
  const mixed = dragData([record(uri), record(photoUri, 'general.jpeg'), record(uri)]);
  assert.equal(droppedFiles(mixed, 2).length, 2);
  assert.throws(() => droppedFiles(mixed, 1), /10/);
  assert.throws(() => droppedFiles(dragData([]), 10), /没有收到/);
  assert.throws(() => droppedFiles(dragData([record('https://example.com/image.png', 'general.png')]), 10), /本地/);
  const legacyImage = { getTypes: () => ['general.image'], getType: () => 'general.image', imageUri: photoUri };
  assert.equal(droppedFiles(dragData([legacyImage]), 10)[0].photo, true);
  const legacy = (type, fields) => ({ getTypes: () => [type], getType: () => type, ...fields });
  const audio = legacy('general.audio', { audioUri: 'file:///music.mp3' });
  const video = legacy('general.video', { videoUri: 'file:///movie.mp4' });
  const caption = legacy('general.plain-text', { textContent: 'file:///untrusted.txt' });
  const archive = legacy('general.archive', { uri: 'file:///archive.zip' });
  for (const file of [audio, video, archive]) { assert.ok(ATTACHMENT_DROP_TYPES.includes(file.getType())); }
  const dragFiles = droppedFiles(dragData([caption, audio, video, archive, record(video.videoUri)]), 3);
  assert.deepEqual(Array.from(dragFiles, file => file.uri), [audio.audioUri, video.videoUri, archive.uri]);
  assert.ok(dragFiles.every(file => !file.photo));
  assert.throws(() => droppedFiles(dragData([caption]), 10), /没有收到/);
  assert.throws(() => droppedFiles(dragData([record('file:///directory', 'general.folder')]), 10), /文件夹/);
  assert.equal(droppedFiles(dragData([record('file:///photo.PNG?source=files')]), 1)[0].photo, true);
  assert.equal(droppedFiles(dragData([record('file:///logo.svg', 'general.image')]), 1)[0].photo, false);
  const bitmap = { getTypes: () => ['openharmony.pixel-map'], getType: () => 'openharmony.pixel-map' };
  assert.throws(() => droppedFiles(dragData([bitmap]), 10), /纯位图/);
  await importDroppedAttachments(mixed, 10, () => true, async items => {
    assert.equal(await reopened.setAttachments(items), true);
    assert.equal(reopened.active.attachments.length, 2);
    assert.equal(reopened.active.attachments[1].mime, 'image/jpeg');
  });
  assert.equal(load('model/Conversation').parseAppData(JSON.stringify(saved)).threads.find(t => t.id === saved.activeThreadId).attachments.length, 2);

  const originalImport = Attachments.import; const importedPaths = [];
  Attachments.import = async (...args) => { const item = await originalImport(...args); importedPaths.push(Attachments.path(item)); return item; };
  try {
    let committed = false, checks = 0;
    await assert.rejects(importDroppedAttachments(mixed, 10, () => ++checks < 2, async () => { committed = true; }), /对话已切换/);
    assert.equal(committed, false); assert.equal(fs.existsSync(disk(importedPaths.at(-1))), false);
    await assert.rejects(importDroppedAttachments(dragData([record(photoUri, 'general.jpeg'), record('file:///missing-file')]),
      10, () => true, async () => { committed = true; }), /ENOENT/);
    assert.equal(fs.existsSync(disk(importedPaths.at(-1))), false); assert.equal(committed, false);
    await assert.rejects(importDroppedAttachments(dragData([record(photoUri, 'general.jpeg')]), 10, () => true,
      async () => { throw Error('save failed'); }), /save failed/);
    assert.equal(fs.existsSync(disk(importedPaths.at(-1))), true, 'Keep adopted draft files for retry save');
  } finally { Attachments.import = originalImport; }

  let listener; const event = { startDataLoading: options => { listener = options.dataProgressListener; return 'drop-key'; } };
  const receiver = new AttachmentDrop();
  const pending = receiver.load(event);
  listener({ status: 1, progress: 25 }, null);
  listener({ status: 0, progress: 100 }, mixed);
  listener({ status: 0, progress: 100 }, dragData([]));
  assert.equal(await pending, mixed);
  const canceled = receiver.load(event); const late = listener; let canceledKey = '';
  assert.doesNotThrow(() => receiver.cancel({ getDragController: () => ({
    cancelDataLoading: key => { canceledKey = key; throw Error('drag already ended'); }
  }) }));
  await assert.rejects(canceled, /对话已切换/); assert.equal(canceledKey, 'drop-key');
  late({ status: 0, progress: 100 }, mixed);
  const failed = receiver.load(event); listener({ status: 204, progress: -1 }, null);
  await assert.rejects(failed, /204/);
  await assert.rejects(receiver.load({ startDataLoading: () => { throw Error('native load failed'); } }), /native load failed/);
  console.log('PASS drag records, mixed imports and persisted drafts; overflow, unsupported data, navigation cleanup, partial failures, save retry, native cancellation and late callbacks');

  await largeBackupTest();
  await encryptedBackupTest();
  if (process.argv.includes('--ui')) {
    const panelSource = path.join(source, 'views/ChatPanel.ets');
    const emitted = path.resolve(source, '../../../build/default/cache/default/default@CompileArkTS/esmodule/debug/entry/src/main/ets/views/ChatPanel.ts');
    assert.ok(fs.statSync(emitted).mtimeMs >= fs.statSync(panelSource).mtimeMs, 'Rebuild ChatPanel');
    const tree = ts.createSourceFile(emitted, fs.readFileSync(emitted, 'utf8'), ts.ScriptTarget.Latest, true);
    const panel = tree.statements.find(node => ts.isClassDeclaration(node) && node.name.text === 'ChatPanel');
    const methods = ['dropEditable', 'nativeTextDrop', 'dragAttachment', 'composerDrop', 'addImportedAttachments', 'receiveAttachmentDrop', 'cancelAttachmentDrop'];
    const selected = panel.members.filter(member => member.name && methods.includes(member.name.getText(tree)));
    assert.equal(selected.length, methods.length);
    const exports = {}, DragResult = { DRAG_FAILED: 1, DRAG_SUCCESSFUL: 0, DROP_ENABLED: 4, DROP_DISABLED: 5 };
    vm.runInNewContext(compile('class Panel {' + selected.map(member => member.getText(tree)).join('\n') + '} exports.Panel = Panel;'),
      { exports, t, Error, Object, Attachments, MAX_MESSAGE_ATTACHMENTS, TEXT_DROP_TYPES, DragResult, DragBehavior: { COPY: 1 }, importDroppedAttachments });
    const ui = new exports.Panel(); let commits = 0, staged;
    Object.assign(ui, { attachmentDrop: new AttachmentDrop(), dropGeneration: 0, importing: false,
      speechActive: () => false, getUIContext: () => ({ getDragController: () => ({ cancelDataLoading() {} }) }),
      thread: { id: 'drop-chat', archived: false, attachments: [] },
      app: { ready: true, busy: false, saveError: '', error: '', active: { id: 'drop-chat' },
        setAttachments: async items => {
          commits++; staged = items;
          ui.thread.attachments = await Attachments.inWorkspace(items, 'chat');
          return true;
        } } });
    const nativeEvent = { ...event, setResult(value) { this.result = value; } };
    ui.dragAttachment(nativeEvent); assert.equal(ui.dropHover, true);
    let run = ui.receiveAttachmentDrop(nativeEvent);
    assert.equal(ui.importing, true); assert.equal(ui.dropHover, false);
    listener({ status: 0, progress: 100 }, mixed); await run;
    assert.equal(commits, 1); assert.equal(ui.thread.attachments.length, 2); assert.equal(ui.importing, false);
    assert.ok(!fs.existsSync(disk(Attachments.path(staged[0]))), 'The temporary file was removed');
    assert.ok(fs.existsSync(disk(Attachments.path(staged[1]))), 'A photo is still needed for model hydration');
    assert.ok(fs.existsSync(disk(Attachments.path(ui.thread.attachments[0]))), 'The workspace original is intact');
    run = ui.receiveAttachmentDrop(nativeEvent); ui.app.active.id = 'other'; ui.cancelAttachmentDrop(); await run;
    assert.equal(commits, 1); assert.match(ui.app.error, /对话已切换/);
    ui.app.active.id = 'drop-chat'; ui.thread.attachments = Array(10).fill({});
    await ui.receiveAttachmentDrop(nativeEvent); assert.equal(nativeEvent.result, DragResult.DRAG_FAILED); assert.equal(commits, 1);
    await ui.composerDrop({ getSummary: () => ({ summary: { 'general.plain-text': 4 } }), setResult() { assert.fail('Native text drop was intercepted'); } });
    ui.thread.attachments = []; ui.app.error = '';
    const editor = { getSummary: () => ({ summary: { 'general.file-uri': 1, 'general.plain-text': 1 } }),
      getData: () => dragData([caption, record('file://' + root + '/app.ts')]),
      startDataLoading() { assert.fail('TextArea already prefetched the drop'); }, setResult(result) { this.result = result; } };
    ui.dragAttachment(editor, true); assert.equal(ui.dropHover, true);
    await ui.composerDrop(editor);
    assert.equal(ui.app.error, ''); assert.equal(commits, 2);
    assert.equal(editor.result, DragResult.DRAG_SUCCESSFUL); assert.equal(ui.dropHover, false);
    assert.equal(ui.thread.attachments[0].name, 'app.ts'); assert.equal(ui.thread.attachments[0].original, true);
    console.log('PASS compiled ChatPanel callbacks: hover, attachment strip, current conversation, navigation cancellation, full draft and native text drop');
  }
  }
}
async function skillArchiveBackupTest(context) {
  const { createBackupFile, readBackupFile } = load('services/Backup');
  const { discardBackupImport } = load('model/BackupImport');
  const { parseSkill, hubLink } = load('model/Skills');
  const archive = crypto.randomUUID(), hub = { slug: 'kit', namespace: 'studio', owner: 'user_22', version: '1.2.0' };
  const raw = Buffer.from([255, 0, 3, 100]), path = 'assets/file.bin';
  const skill = parseSkill('---\nname: kit\ndescription: Example\n---\nTest');
  skill.source = { archive, hub, url: hubLink(hub), modified: false, installedAt: 1 };
  skill.files = [{ path, content: '', asset: {
    binary: true, size: raw.length, sha256: crypto.createHash('sha256').update(raw).digest('hex') } }];
  const data = emptyData();
  data.extensions = { webEnabled: false, skills: [skill] };
  const filesDir = '/sandbox/kit-restore', restoredContext = { cacheDir: filesDir + '/cache', getApplicationContext: () => ({ filesDir }) };
  const original = disk(root + '/skillhub/' + archive + '.zip');
  const folder = disk(filesDir + '/skillhub');
  fs.mkdirSync(disk(restoredContext.cacheDir), { recursive: true });
  fs.mkdirSync(disk(root + '/skillhub'), { recursive: true });
  const blob = zip({ 'SKILL.md': skill.document, [path]: raw });
  fs.writeFileSync(original, blob);
  const backup = await createBackupFile(context, data);
  const restored = await readBackupFile(restoredContext, backup, emptyData());
  const restoredId = restored.extensions.skills[0].source.archive;
  assert.notEqual(restoredId, archive);
  assert.deepEqual(fs.readFileSync(folder + '/' + restoredId + '.zip'), blob);
  const duplicate = await readBackupFile(restoredContext, backup, restored);
  assert.equal(fs.readdirSync(folder).length, 1);
  await discardBackupImport(duplicate);
  await discardBackupImport(restored);
  assert.deepEqual(fs.readdirSync(folder), []);
  fs.writeFileSync(original, zip({ [path]: Buffer.from([1, 0, 3, 100]) }));
  const invalid = await createBackupFile(context, data);
  await assert.rejects(readBackupFile(restoredContext, invalid, emptyData()), /校验失败/);
  assert.deepEqual(fs.readdirSync(folder), []);
  console.log('PASS full backup restores offline SkillHub assets to fresh private IDs, rejects tampering and cleans up rollback');
}

async function backupCopyIdentity() {
  const { resolveBackupConflicts } = load('services/BackupConflicts');
  const { Cancellation } = load('services/Cancellation');
  const original = { id: 'chat', title: 'Saved', updatedAt: 20, pendingInputs: [], queuePaused: true,
    messages: [{ id: 'm', role: 'user', content: 'Saved “text”', status: 'complete', error: '' },
      { id: 'a', role: 'assistant', content: 'Reply', status: 'complete', error: '' }],
    toolApprovalMode: 'ask', draft: 'notes' };
  const incoming = () => ({ ...emptyData(), activeThreadId: 'chat', threads: [structuredClone(original)] });
  const local = incoming();
  local.threads[0].title = 'Edited locally';
  const stable = structuredClone(original);
  delete stable.pendingInputs;
  delete stable.queuePaused;
  delete stable.toolApprovalMode;
  const oldId = 'restore-' + crypto.createHash('sha256').update(JSON.stringify(stable)).digest('base64url');
  const candidate = incoming(), report = {};
  await resolveBackupConflicts(local, candidate, true, report, new Cancellation());
  assert.equal(candidate.threads[0].id, oldId);
  assert.equal(candidate.activeThreadId, oldId);
  assert.equal(report.copied, 1);
  local.threads.push(candidate.threads[0]);
  const repeated = incoming();
  repeated.threads[0].queuePaused = false;
  await resolveBackupConflicts(local, repeated, true, report, new Cancellation());
  assert.equal(repeated.threads.length, 0);
  assert.equal(report.skipped, 1);
  assert.equal(local.threads[0].title, 'Edited locally');
  console.log('PASS copied backup IDs survive queue state changes and repeated restores');
}

async function largeBackupTest() {
  await backupCopyIdentity();
  const { createBackupFile, readBackupFile, exportBackup } = load('services/Backup');
  const { writeBackupArchive, openBackupArchive } = load('services/BackupArchive');
  const { Cancellation } = load('services/Cancellation');
  const app = '/sandbox/large-backup', target = '/sandbox/large-restored';
  fs.mkdirSync(disk(app + '/workspace/large'), { recursive: true });
  fs.mkdirSync(disk(app + '/cache'), { recursive: true });
  fs.mkdirSync(disk(target + '/cache'), { recursive: true });
  const context = { cacheDir: app + '/cache', getApplicationContext: () => ({ filesDir: app }) };
  const restoreContext = { cacheDir: target + '/cache', getApplicationContext: () => ({ filesDir: target }) };
  // Preparation must stay linear even when none of the archived IDs exist locally.
  const incoming = emptyData(), previous = emptyData();
  const count = 256;
  const makeThreads = prefix => Array.from({ length: count }, (_, i) =>
    ({ id: prefix + i, title: 'Chat', updatedAt: i, messages: [] }));
  incoming.threads = makeThreads('archive-');
  incoming.activeThreadId = incoming.threads[0].id;
  previous.activeThreadId = 'local-0';
  let visits = 0;
  previous.threads = new Proxy(makeThreads('local-'), {
    get(target, name) {
      if (typeof name === 'string' && /^\d+$/.test(name)) visits++;
      return Reflect.get(target, name);
    }
  });
  const library = app + '/cache/library.json';
  fs.writeFileSync(disk(library), JSON.stringify({
    format: 'tinybot-harmony.backup.v2', data: incoming, files: [], attachments: []
  }));
  await assert.rejects(readBackupFile(restoreContext, library, previous, undefined, 'copy', new Cancellation(), async report => {
    assert.deepEqual({ ...report }, { added: count, skipped: 0, copied: 0 });
    return false;
  }), { code: 'CANCELLED' });
  assert.ok(visits <= 6 * count, 'local thread visits during conflict planning: ' + visits);
  const shared = { id: 'duplicate', name: 'shared.txt', path: 'duplicate.txt', mime: 'text/plain', size: 3 };
  incoming.threads[0].attachments = [{ ...shared, size: 4 }];
  incoming.threads[1].attachments = [shared];
  fs.writeFileSync(disk(library), JSON.stringify({
    format: 'tinybot-harmony.backup.v2', data: incoming, files: [], attachments: [{ id: shared.id, bytes: 'YWJj' }]
  }));
  await assert.rejects(readBackupFile(restoreContext, library, previous, undefined, 'copy', new Cancellation(),
    async () => assert.fail('a conflicting attachment size must be rejected before approval')), /备份缺少附件或大小不一致/);

  const sourceFile = app + '/workspace/large/payload.bin';
  const payload = crypto.randomBytes(24 * 1024 * 1024 + 17);
  fs.writeFileSync(disk(sourceFile), payload);
  fs.writeFileSync(disk(app + '/workspace/large/empty.txt'), '');
  const data = emptyData(); data.activeThreadId = 'large';
  data.threads = [{ id: 'large', title: 'Large backup', messages: [
    { id: 'prompt', role: 'user', content: 'Check the restored file.', status: 'complete', error: '' },
    { id: 'answer', role: 'assistant', content: 'The file is ready.', status: 'complete', error: '' }
  ], updatedAt: 1 }];
  const originalRead = fileIo.read, originalWrite = fileIo.write;
  let maximumRead = 0, maximumWrite = 0, bytesWritten = 0;
  let duringRead;
  fileIo.read = async (fd, bytes, options) => {
    maximumRead = Math.max(maximumRead, bytes.byteLength);
    const count = await originalRead(fd, bytes, options);
    duringRead?.(options, count);
    return count;
  };
  fileIo.write = async (fd, bytes, options) => {
    maximumWrite = Math.max(maximumWrite, bytes.byteLength);
    const written = await originalWrite(fd, bytes, options);
    bytesWritten += written;
    return written;
  };
  try {
    const backup = await createBackupFile(context, data);
    assert.ok(backup.endsWith('.tinybot'));
    const size = fs.statSync(disk(backup)).size;
    assert.ok(size > 20 * 1024 * 1024 && size < payload.length + 4096, 'raw files have no Base64 expansion');
    bytesWritten = 0;
    await assert.rejects(readBackupFile(restoreContext, backup, emptyData(), undefined, 'copy', new Cancellation(), async report => {
      assert.equal(report.added, 1);
      assert.equal(bytesWritten, 0, 'the confirmation is shown before staging');
      return false;
    }), { code: 'CANCELLED' });
    assert.deepEqual(fs.readdirSync(disk(target)), ['cache']);
    assert.equal(handles.size, 0);
    const signal = new Cancellation();
    duringRead = (options, count) => { if (!options && count === 256 * 1024) signal.cancel(); };
    await assert.rejects(readBackupFile(restoreContext, backup, emptyData(), undefined, 'copy', signal), { code: 'CANCELLED' });
    assert.deepEqual(fs.readdirSync(disk(target)), ['cache']);
    assert.equal(handles.size, 0);
    const stagingSignal = new Cancellation();
    duringRead = options => { if (options) stagingSignal.cancel(); };
    await assert.rejects(readBackupFile(restoreContext, backup, emptyData(), undefined, 'copy', stagingSignal), { code: 'CANCELLED' });
    assert.deepEqual(fs.readdirSync(disk(restoreContext.cacheDir)), []);
    assert.equal(fs.existsSync(disk(target + '/workspace/large/payload.bin')), false);
    assert.equal(fs.existsSync(disk(target + '/workspace/large/empty.txt')), false);
    assert.equal(handles.size, 0);
    duringRead = undefined;
    bytesWritten = 0;
    const restored = await readBackupFile(restoreContext, backup, emptyData());
    assert.equal(restored.threads[0].id, 'large');
    assert.deepEqual(fs.readFileSync(disk(target + '/workspace/large/payload.bin')), payload);
    assert.equal(fs.statSync(disk(target + '/workspace/large/empty.txt')).size, 0);
    assert.ok(maximumRead <= 256 * 1024 && maximumWrite <= 256 * 1024, 'binary I/O stays bounded');
    assert.deepEqual(fs.readdirSync(disk(target + '/cache')), [], 'successful restore cleans staging');
    assert.equal(bytesWritten, payload.length);
    bytesWritten = 0;
    const { backupRestoreReport } = load('model/BackupRestoreReport');
    const { messages, ...metadata } = restored.threads[0];
    const persisted = { ...restored, threads: [{ ...metadata, disabledMcpIds: [], messages: messages.map(message => ({
      role: message.role, ...message
    })) }] };
    const repeated = await readBackupFile(restoreContext, backup, persisted, undefined, 'copy');
    assert.equal(repeated.threads.length, 0);
    assert.deepEqual({ ...backupRestoreReport(repeated) }, { added: 0, skipped: 1, copied: 0 });
    assert.equal(bytesWritten, 0, 'repeat import verifies, then skips staging existing workspace files');
    persisted.threads[0].disabledMcpIds = ['local-server'];
    await assert.rejects(readBackupFile(restoreContext, backup, persisted, undefined, 'copy', new Cancellation(), async report => {
      assert.equal(report.copied, 1, 'a changed MCP setting still counts as a conflict');
      return false;
    }), { code: 'CANCELLED' });
    assert.equal(bytesWritten, 0, 'cancelling the genuine conflict leaves workspace files alone');
    const picker = kits['@kit.CoreFileKit'].picker.DocumentViewPicker.prototype;
    picker.save = async options => { assert.ok(options.newFileNames[0].endsWith('.tinybot')); return [app + '/exported.tinybot']; };
    await exportBackup(context, data);
    assert.deepEqual(fs.readFileSync(disk(app + '/exported.tinybot')), fs.readFileSync(disk(backup)));
    picker.save = async () => [];
    const cacheBefore = fs.readdirSync(disk(context.cacheDir));
    await exportBackup(context, data);
    assert.deepEqual(fs.readdirSync(disk(context.cacheDir)), cacheBefore, 'cancelled export cleans its temporary archive');
    assert.ok(maximumRead <= 256 * 1024, 'export does not call the old bounded whole-file reader');

    const pristine = fs.readFileSync(disk(backup));
    const corrupt = Buffer.from(pristine); corrupt[corrupt.length - 33] ^= 1;
    const bad = app + '/cache/bad.tinybot';
    const rejected = '/sandbox/rejected-backup'; fs.mkdirSync(disk(rejected + '/cache'), { recursive: true });
    const rejectContext = { cacheDir: rejected + '/cache', getApplicationContext: () => ({ filesDir: rejected }) };
    fs.writeFileSync(disk(bad), pristine);
    await assert.rejects(readBackupFile(rejectContext, bad, emptyData(), undefined, 'copy', new Cancellation(), async () => {
      const modified = fs.openSync(disk(bad), 'r+');
      try { fs.writeSync(modified, corrupt.subarray(-33, -32), 0, 1, corrupt.length - 33); }
      finally { fs.closeSync(modified); }
      return true;
    }), /不完整或已损坏/);
    assert.deepEqual(fs.readdirSync(disk(rejectContext.cacheDir)), [], 'changed bytes are rejected and staging is removed');
    const separate = '/sandbox/unverified-backup'; fs.mkdirSync(disk(separate + '/cache'), { recursive: true });
    const unverified = { cacheDir: separate + '/cache', getApplicationContext: () => ({ filesDir: separate }) };
    for (const bytes of [corrupt, pristine.subarray(0, -1), Buffer.concat([pristine, Buffer.from([0])])]) {
      fs.writeFileSync(disk(bad), bytes);
      await assert.rejects(readBackupFile(unverified, bad, emptyData()), /不完整或已损坏/);
      assert.deepEqual(fs.readdirSync(disk(separate)), ['cache'], 'corruption never reaches app files');
      assert.deepEqual(fs.readdirSync(disk(unverified.cacheDir)), [], 'failed restore cleans staging');
    }
    const invalidIndex = Buffer.from(pristine.subarray(0, 12)); invalidIndex.writeUInt32LE(0xffffffff, 8);
    fs.writeFileSync(disk(bad), invalidIndex);
    await assert.rejects(readBackupFile(rejectContext, bad, emptyData()), /不完整或已损坏/);

    // A valid checksum does not authorize unsafe paths or invalid blob references.
    const envelope = { format: 'tinybot-harmony.backup.v3', data, attachments: [],
      files: [{ workspaceId: 'large', path: '../escape', bytes: '0' }] };
    await writeBackupArchive(bad, JSON.stringify(envelope), [app + '/workspace/large/empty.txt']);
    await assert.rejects(readBackupFile(rejectContext, bad, emptyData()), /路径/);
    envelope.files[0].path = 'valid.txt'; envelope.files[0].bytes = '1';
    await writeBackupArchive(bad, JSON.stringify(envelope), [app + '/workspace/large/empty.txt']);
    await assert.rejects(readBackupFile(rejectContext, bad, emptyData()), /备份文件无效/);
    assert.deepEqual(fs.readdirSync(disk(rejected + '/cache')), []);

    // Native APIs can return short reads/writes without an error.
    fileIo.read = async (fd, bytes, options) => {
      const part = new ArrayBuffer(Math.min(7, bytes.byteLength));
      const count = await originalRead(fd, part, options); new Uint8Array(bytes).set(new Uint8Array(part, 0, count)); return count;
    };
    fileIo.write = (fd, bytes, options) => originalWrite(fd, bytes.slice(0, 11), options);
    envelope.files[0].bytes = '0';
    await writeBackupArchive(bad, JSON.stringify(envelope), [new Uint8Array(43).fill(7)]);
    await readBackupFile(rejectContext, bad, emptyData());
    assert.deepEqual(fs.readFileSync(disk(rejected + '/workspace/large/valid.txt')), Buffer.alloc(43, 7));
    fileIo.read = originalRead;
    fileIo.write = async () => { throw Error('injected backup disk full'); };
    const failed = app + '/cache/failed.tinybot';
    await assert.rejects(writeBackupArchive(failed, JSON.stringify(envelope), [sourceFile]), /disk full/);
    assert.equal(fs.existsSync(disk(failed)), false, 'failed writes never leave a completed backup');
    const { close, unlink } = fileIo;
    let closes = 0;
    try {
      fileIo.close = async file => { await close(file); closes++; throw Error('backup close failed'); };
      fileIo.unlink = async path => { await unlink(path); throw Error('backup cleanup failed'); };
      await assert.rejects(writeBackupArchive(failed, '{}', []), /disk full/);
      assert.equal(closes, 1);
      assert.equal(fs.existsSync(disk(failed)), false);
      fileIo.write = originalWrite;
      await assert.rejects(writeBackupArchive(failed, '{}', []), /backup close failed/);
      assert.equal(closes, 2);
      assert.equal(fs.existsSync(disk(failed)), false, 'An incomplete close cannot leave a usable-looking backup');
      const invalid = app + '/cache/invalid-index.tinybot';
      fs.writeFileSync(disk(invalid), Buffer.from([...fs.readFileSync(disk(bad)).subarray(0, 8), 0, 0, 0, 0]));
      await assert.rejects(openBackupArchive(invalid, app + '/cache'), /备份不完整/);
      assert.equal(closes, 3);
    } finally { Object.assign(fileIo, { close, unlink, write: originalWrite }); }
    fileIo.write = async () => 0;
    await assert.rejects(writeBackupArchive(failed, JSON.stringify(envelope), []), /写入未完成/);
    assert.equal(fs.existsSync(disk(failed)), false);
    fileIo.write = originalWrite;
    // These exceed the former limits using real files, not source-text assertions.
    const metadataLength = 64 * 1024 * 1024 + 1;
    await writeBackupArchive(bad, 'x'.repeat(metadataLength), []);
    const opened = await openBackupArchive(bad, context.cacheDir);
    assert.equal(opened.metadata.length, metadataLength);
    await opened.close();
    const legacyData = emptyData(); legacyData.config.userDocument = 'y'.repeat(20 * 1024 * 1024 + 1);
    fs.writeFileSync(disk(bad), JSON.stringify({ format:'tinybot-harmony.backup.v2', data:legacyData, attachments:[], files:[] }));
    const legacyRestored = await readBackupFile(restoreContext, bad, emptyData());
    assert.equal(legacyRestored.config.userDocument.length, legacyData.config.userDocument.length);
    assert.equal(handles.size, 0, 'all descriptors are released');
    console.log('PASS >20 MiB backup/export/legacy import, >64 MiB index, bounded I/O, corruption rejection and failure cleanup');
  } finally { fileIo.read = originalRead; fileIo.write = originalWrite; }
}
async function encryptedBackupTest() {
  const {createBackupFile,readBackupFile}=load('services/Backup');
  const {SessionService}=load('services/SessionService');
  const app='/sandbox/encrypted-backup';fs.mkdirSync(disk(app+'/cache'),{recursive:true});
  const context={cacheDir:app+'/cache',getApplicationContext:()=>({filesDir:app})};
  const data=emptyData();data.providerProfiles=[{id:'api',name:'My API',protocol:'chat-completions',baseUrl:'https://api.example.com/v1',
    credentialAlias:'original-alias',noApiKey:false,enabled:true,models:['model-a'],
    balance:{mode:'newapi-account',userId:'7'},balanceCredentialAlias:'original-balance-alias'}];
  data.config={...data.config,configured:true,providerId:'api',model:'model-a',baseUrl:'https://api.example.com/v1',credentialAlias:'original-alias'};
  const secret='sk-PRIVATE-DO-NOT-WRITE-PLAINTEXT',openID='fixture-openid-A';
  const balanceSecret='PRIVATE-BALANCE-ACCESS-TOKEN';
  const stored=new Map([['original-alias',secret],['original-balance-alias',balanceSecret]]);
  const vault={read:async id=>stored.get(id)||'',readOptional:async id=>stored.get(id),
    write:async(id,value)=>{assert.ok(!stored.has(id));stored.set(id,value);},remove:async id=>stored.delete(id)};
  const before=JSON.stringify(data);
  const backup=await createBackupFile(context,data,vault);
  const bytes=fs.readFileSync(disk(backup));assert.ok(!bytes.includes(Buffer.from(secret)));assert.ok(!bytes.includes(Buffer.from(openID)));
  assert.ok(!bytes.includes(Buffer.from(balanceSecret)));assert.ok(!bytes.includes(Buffer.from('original-balance-alias')));
  assert.ok(bytes.includes(Buffer.from('https://api.example.com/v1')),'public API configuration stays readable');
  assert.equal(JSON.stringify(data),before);
  const again=await createBackupFile(context,data,vault);
  assert.notDeepEqual(fs.readFileSync(disk(again)),bytes,'fresh salt and nonce for each backup');
  const cacheBefore=fs.readdirSync(disk(context.cacheDir));
  backupAccount.openID='';await assert.rejects(readBackupFile(context,backup,emptyData()),/请登录/);
  backupAccount.openID='fixture-openid-B';await assert.rejects(readBackupFile(context,backup,emptyData()),/账号与备份不匹配/);
  backupAccount.openID=openID;
  assert.deepEqual(fs.readdirSync(disk(context.cacheDir)),cacheBefore,'wrong account is rejected before extraction');
  const bad=legacyBackupFixture(bytes),modified=app+'/modified.json';
  bad.data.providerProfiles[0].baseUrl='https://attacker.invalid/v1';fs.writeFileSync(disk(modified),JSON.stringify(bad));
  await assert.rejects(readBackupFile(context,modified,emptyData()),/配置不一致/);
  bad.data.providerProfiles[0].baseUrl='https://api.example.com/v1';
  const ciphertext=Buffer.from(bad.protectedKeys.ciphertext,'base64');ciphertext[0]^=1;bad.protectedKeys.ciphertext=ciphertext.toString('base64');
  fs.writeFileSync(disk(modified),JSON.stringify(bad));await assert.rejects(readBackupFile(context,modified,emptyData()),/账号与备份不匹配/);
  assert.equal(stored.size,2,'read/validation alone never writes credentials');
  let saved=emptyData(),failSave=false;
  const repository={load:async()=>JSON.parse(JSON.stringify(saved)),save:async value=>{
    if(failSave)throw Error('injected backup settings failure');
    assert.ok(!JSON.stringify(value).includes(secret));assert.ok(!JSON.stringify(value).includes(balanceSecret));saved=JSON.parse(JSON.stringify(value));
  }};
  const {ProviderRegistry}=load('services/providers/ProviderRegistry');
  const registry=new ProviderRegistry();let sent;
  const resources={createId:()=>crypto.randomUUID(),configureProviders(profiles){
    for(const item of registry.list())registry.unregister(item.id);
    for(const profile of profiles)registry.register({info:{id:profile.id,name:profile.name,protocol:profile.protocol,
      defaultBaseUrl:profile.baseUrl,defaultModel:profile.models[0],models:profile.models},
      endpoint:base=>base+'/chat/completions',async stream(request){sent=request;return {content:'restored service works',toolCalls:[]};}});
  },reportError(){},ensureWorkspace:async()=>{}};
  const session=new SessionService(repository,{fork(){return this;}},vault,resources);session.refreshContext=()=>{};await session.initialize();
  const imported=await readBackupFile(context,backup,session.snapshot());
  assert.ok(!JSON.stringify(imported).includes(secret),'AppData never contains raw keys');
  failSave=true;assert.equal(await session.importSnapshot(imported),false);assert.equal(stored.size,2,'failed commit removes new aliases');
  assert.equal(saved.providerProfiles.length,0);
  assert.equal(registry.list().length,0,'a failed restore must not expose uncommitted services');
  failSave=false;assert.equal(await session.importSnapshot(imported),true,session.state.error);
  const profile=saved.providerProfiles[0];assert.notEqual(profile.credentialAlias,'original-alias');assert.equal(stored.get(profile.credentialAlias),secret);
  assert.notEqual(profile.balanceCredentialAlias,'original-balance-alias');
  assert.equal(stored.get(profile.balanceCredentialAlias),balanceSecret);
  assert.equal(profile.enabled,true);assert.equal(profile.noApiKey,false);assert.equal(profile.name,'My API');
  assert.equal(saved.config.configured,true);assert.equal(saved.config.model,'model-a');
  assert.equal(saved.threads.find(t=>t.id===saved.activeThreadId).modelRef.providerId,profile.id);
  const {Cancellation}=load('services/Cancellation');
  const answer=await registry.bind(session.currentConfig,vault).stream([{role:'user',content:'hello'}],[],new Cancellation(),()=>{});
  assert.equal(answer.content,'restored service works','the restored model is usable before restarting or editing settings');
  assert.equal(sent.model,'model-a');assert.equal(sent.baseUrl,'https://api.example.com/v1');assert.equal(sent.apiKey,secret);
  const existingCount=stored.size,existingAlias=profile.credentialAlias;
  stored.set(existingAlias,'LOCAL-KEY');stored.set(profile.balanceCredentialAlias,'LOCAL-BALANCE-KEY');
  const repeated=await readBackupFile(context,backup,session.snapshot());
  assert.equal(await session.importSnapshot(repeated),true,session.state.error);assert.equal(stored.size,existingCount);
  assert.equal(stored.get(existingAlias),'LOCAL-KEY','matching local services and credentials always win');
  assert.equal(stored.get(profile.balanceCredentialAlias),'LOCAL-BALANCE-KEY');
  backupAccount.openID='';await assert.rejects(createBackupFile(context,data,vault),/请登录/);backupAccount.openID=openID;
  const noKey=JSON.parse(JSON.stringify(data));noKey.providerProfiles[0].noApiKey=true;noKey.providerProfiles[0].credentialAlias='';
  const noKeyPath=await createBackupFile(context,noKey,vault);assert.equal(legacyBackupFixture(fs.readFileSync(disk(noKeyPath))).protectedKeys.version,2);
  console.log('PASS encrypted API keys, fresh nonces, no plaintext secrets, account/tamper rejection, secure-store restore, transactional rollback and local-key preservation');
}
main().catch(error => { console.error(error); process.exitCode = 1; }).finally(() => console.log('Fixtures: ' + fixture));
