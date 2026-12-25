// Run with Node. Keep network and Form Kit deterministic while exercising real card definitions and instance storage.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const vm = require('node:vm');
const { randomUUID } = require('node:crypto');
const { compileModule } = require('./arkts-test.cjs');
const root = path.resolve(__dirname, '../entry/src/main/ets');
const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'tinybot-board-widget-'));
const published = new Map(), modules = new Map();
let nextResponse, reads = 0, board, record;
function fileExistsError() { return Object.assign(new Error('File exists'), { code: 13900015 }); }
const mocks = {
  '@kit.ArkGraphics2D': { drawing: { Canvas: class {
    constructor(pixel) { this.pixel = pixel; }
    clear(color) { this.pixel.background = color; }
    drawImage(source, x, y) { assert.deepEqual([x, y], [0, 0]); this.pixel.source = source; }
  } } },
  '@kit.ImageKit': { image: { createImagePacker: () => ({
    packToFile: async (_, fd) => fs.writeSync(fd, 'rendered image'), release: async () => {}
  }) } },
  'services/BoardWidgetRenderer': { BoardWidgetRenderer: { prepare() {}, render: async () => { throw Error('Unexpected Web render'); } } },
  '@kit.ArkTS': { util: { generateRandomUUID: randomUUID, TextEncoder: class { encodeInto(text) { return new Uint8Array(Buffer.from(text)); } } } },
  '@kit.CoreFileKit': { fileIo: { mkdirSync: (p, recurse = false) => {
    if (fs.existsSync(p)) throw fileExistsError(); // HarmonyOS reports EEXIST even with recursion enabled.
    fs.mkdirSync(p, { recursive: recurse });
  }, statSync: fs.statSync,
    accessSync: fs.existsSync, listFileSync: fs.readdirSync, readTextSync: p => fs.readFileSync(p, 'utf8'),
    OpenMode: { CREATE: fs.constants.O_CREAT, WRITE_ONLY: fs.constants.O_WRONLY, READ_ONLY: fs.constants.O_RDONLY },
    openSync: (p, flags) => ({ fd: fs.openSync(p, flags) }), writeSync: (fd, data) => fs.writeSync(fd, Buffer.from(data)),
    closeSync: f => fs.closeSync(f.fd), close: async f => mocks['@kit.CoreFileKit'].fileIo.closeSync(f), unlinkSync: fs.unlinkSync,
    renameSync: (src, dest) => {
      if (fs.statSync(src).isDirectory() && fs.existsSync(dest) && fs.readdirSync(dest).length) {
        throw Object.assign(new Error('Directory not empty'), { code: 13900032 });
      }
      fs.renameSync(src, dest);
    },
    rmdirSync: p => fs.rmSync(p, { recursive: true }) } },
  '@kit.FormKit': { formBindingData: { createFormBindingData: data => data },
    formProvider: { updateForm: async (id, data) => published.set(id, data) } },
  'model/I18n': { t: (text, values=[]) => text.replace(/\{(\d+)\}/g, (_, index) => values[index]) }, 'services/Cancellation': { Cancellation: class {} },
  'services/ArkDataRecords': { selectedDatabaseName: () => 'test', ArkDataRecords: { open: async () => ({
    read: async (_, p) => JSON.stringify(p.startsWith('life-boards/') ? board : record),
    commit: async ([update], expected) => {
      assert.equal(expected.length, 2);
      for (const row of expected) assert.equal(row.text, JSON.stringify(row.id.startsWith('life-boards/') ? board : record));
      if (update.id.startsWith('life-boards/')) board = JSON.parse(update.text); else record = JSON.parse(update.text);
    }, close: async () => {} }) } },
  'services/NativeWorkspaceFiles': { NativeWorkspaceFiles: class {} },
  'services/HostedPrivacy': { hostedPrivacy: { widgetNetworkAllowed: () => true } },
  'services/ProviderBalanceSource': { ProviderBalanceSource: { read: async () => { throw Error('Unexpected balance query'); } } },
  'services/LifePanels': { NativePanelSourceReader: class { async read() { reads++; return nextResponse(); } } }
};
function load(id) {
  if (mocks[id]) return mocks[id];
  if (modules.has(id)) return modules.get(id);
  const exports = {}; modules.set(id, exports);
  const code = compileModule(fs.readFileSync(path.join(root, id + '.ets'), 'utf8'));
  vm.runInThisContext('(function(exports,require){' + code + '\n})', { filename: id })(exports,
    name => load(name.startsWith('.') ? path.posix.join(path.posix.dirname(id), name) : name));
  return exports;
}
async function main() {
  const { captureWidgetSurface, captureEditorDraft, webFramePresented } = load('services/WidgetSurface');
  const framesReleased = [];
  let attempts = 0;
  mocks['@kit.ImageKit'].image.createPixelMapFromSurface = async () => {
    const frame = ++attempts;
    return {
      getImageInfoSync: () => ({ size: { width: 600, height: 606 } }),
      readPixelsSync: ({ pixels, region }) => {
        assert.equal(region.y, 605);
        new Uint8Array(pixels).set(frame === 1 ? [255, 255, 255, 255] : [0, 255, 0, 255]);
      },
      crop: async region => assert.deepEqual(region, { x: 0, y: 0, size: { width: 600, height: 600 } }),
      release: async () => framesReleased.push(frame)
    };
  };
  const presented = await captureWidgetSurface('widget', 202, () => true);
  assert.deepEqual(framesReleased, [1]);
  await presented.release();
  assert.deepEqual(framesReleased, [1, 2]);
  Object.assign(mocks['@kit.ImageKit'].image, { PixelMapFormat: { RGBA_8888: 3 }, createPixelMapSync: options => ({ ...options }) });
  for (const aspect of [1, 2]) {
    const draft = await captureEditorDraft('editor', aspect, false);
    assert.deepEqual(draft.pixel.size, { width: 600, height: 600 / aspect });
    assert.equal(draft.pixel.background, 0xffffffff);
    assert.ok(draft.pixel.source);
    assert.deepEqual(draft.targets, []);
  }
  assert.deepEqual(framesReleased, [1, 2, 3, 4]);
  const surface = mocks['@kit.ImageKit'].image, createDraft = surface.createPixelMapSync;
  const frameError = Error('source frame could not close');
  let discarded = 0;
  surface.createPixelMapFromSurface = async () => ({
    getImageInfoSync: () => ({ size: { width: 16, height: 16 } }), release: async () => { throw frameError; }
  });
  surface.createPixelMapSync = options => ({ ...options, release: async () => { discarded++; throw Error('draft release'); } });
  await assert.rejects(captureEditorDraft('editor', 1, false), error => error === frameError);
  assert.equal(discarded, 1, 'a draft that cannot be returned must also be released');
  surface.createPixelMapSync = createDraft;
  let releasedSamples = 0, sample = [255, 255, 255, 255];
  mocks['@kit.ImageKit'].image.createPixelMapFromSurface = async (id, region) => {
    assert.equal(id, 'editor');
    assert.deepEqual(region, { x: 0, y: 0, size: { width: 1, height: 1 } });
    return { readPixelsToBufferSync: buffer => new Uint8Array(buffer).set(sample), release: async () => releasedSamples++ };
  };
  assert.equal(await webFramePresented('editor'), false);
  sample = [0, 255, 0, 255];
  assert.equal(await webFramePresented('editor'), true);
  assert.equal(releasedSamples, 2);
  assert.equal(await webFramePresented(''), false);
  for (const pending of [62980178, { code: 62980105 }]) {
    mocks['@kit.ImageKit'].image.createPixelMapFromSurface = async () => { throw pending; };
    assert.equal(await webFramePresented('starting'), false);
  }
  mocks['@kit.ImageKit'].image.createPixelMapFromSurface = async () => { throw 401; };
  await assert.rejects(webFramePresented('invalid'), /401/);
  const { desktopLines, boardWidgetWidth, boardWidgetHeight } = load('model/HomePanel');
  const { parsePanelSpec } = load('model/LifePanel');
  const { LaunchActions } = load('services/LaunchActions');
  const fixtures = require('./fixtures/board-widget-api.json');
  const specs = fixtures.map(f => parsePanelSpec(JSON.stringify(f.definition)));
  assert.deepEqual(desktopLines(specs[0].desktop, specs[0].data), ['气温  0 °C', '观测  —']);
  assert.throws(() => desktopLines([{ label: 'invalid', path: '/data' }], specs[0].data), /scalar/);
  const historical = { ...specs[0] }; delete historical.desktop;
  assert.equal(parsePanelSpec(JSON.stringify(historical)).desktop, undefined);
  LaunchActions.receive({ parameters: { 'ohos.extra.param.key.form_identity': '42',
    params: JSON.stringify({ tinybotAction: 'board-widget', widgetAction: 'refresh' }) } });
  assert.deepEqual(LaunchActions.takeWidget(), { id: '42', action: 'refresh' });
  LaunchActions.receive({ parameters: { formId: '43' } });
  assert.deepEqual(LaunchActions.takeWidget(), { id: '43', action: 'choose' });

  const { BoardWidgetStore } = load('services/BoardWidgetStore');
  const { BoardWidgetSource, widgetContent, widgetStamp } = load('services/BoardWidgetSource');
  const store = new BoardWidgetStore(directory);
  const selection = { token: randomUUID(), boardWorkspace: 'owner', boardId: 'board',
    workspaceId: 'author', panelId: 'weather', mountId: 'place' };
  const io = mocks['@kit.CoreFileKit'].fileIo;
  const mkdir = io.mkdirSync, close = io.closeSync;
  const sharedRoot = store.root, instanceDir = sharedRoot + '/39';
  const existing = { id: '39', size: '4*4', interactive: true, frameHeight: 392, selection };
  // The launcher and the binding UI may initialize the same instance in separate processes.
  io.mkdirSync = (p, recurse) => {
    if (!fs.existsSync(sharedRoot)) fs.mkdirSync(sharedRoot);
    if (p === instanceDir && !fs.existsSync(p)) fs.mkdirSync(p);
    mkdir(p, recurse);
  };
  io.closeSync = file => {
    close(file);
    io.closeSync = close;
    store.create('39', existing.size, 368, existing.frameHeight, existing.interactive);
    store.bind('39', selection);
  };
  try { store.create('39', '2*2'); } finally { io.mkdirSync = mkdir; io.closeSync = close; }
  store.create('39', '2*4');
  assert.deepEqual(store.get('39'), existing, 'Repeated initialization preserves the winning binding and dimensions');
  assert.deepEqual(fs.readdirSync(instanceDir), ['state']);
  const write = io.writeSync, state = path.join(instanceDir, 'state');
  const changed = { ...selection, boardWorkspace: '天气🌧' };
  try {
    let written = 0;
    io.writeSync = (fd, bytes) => written++ ? 0 : write(fd, Buffer.from(bytes).subarray(0, 2));
    assert.throws(() => store.bind('39', changed), /write/i);
    assert.deepEqual(store.get('39'), existing, 'a stalled write preserves the old binding');
    assert.deepEqual(fs.readdirSync(state), ['binding'], 'discard incomplete staging files');
    io.writeSync = (fd, bytes) => write(fd, Buffer.from(bytes).subarray(0, 5));
    store.bind('39', changed);
    assert.deepEqual(store.get('39').selection, changed, 'resume a short write at the byte boundary');
  } finally { io.writeSync = write; }
  const imageKit = mocks['@kit.ImageKit'].image, packer = imageKit.createImagePacker;
  const encodeError = Error('image encode failed'), closeError = Error('image close failed');
  let closed = 0, released = 0;
  try {
    io.closeSync = file => { close(file); closed++; throw closeError; };
    imageKit.createImagePacker = () => ({
      packToFile: async () => { throw encodeError; },
      release: async () => { released++; throw Error('image release failed'); }
    });
    await assert.rejects(store.writeImage('39', selection.token, {}), error => error === encodeError);
    assert.equal(released, 1);
    imageKit.createImagePacker = packer;
    await assert.rejects(store.writeImage('39', selection.token, {}), error => error === closeError);
    assert.equal(closed, 2);
    assert.deepEqual(fs.readdirSync(instanceDir), ['state'], 'remove incomplete images even on close failure');
  } finally { imageKit.createImagePacker = packer; io.closeSync = close; }
  const forms = mocks['@kit.FormKit'].formBindingData, bind = forms.createFormBindingData;
  const imageName = 'fixture.jpg', bindingError = Error('binding failed');
  fs.writeFileSync(store.imagePath('39', imageName), 'image');
  let releases = 0;
  try {
    io.closeSync = file => { close(file); releases++; throw Error('secondary failure'); };
    forms.createFormBindingData = () => { throw bindingError; };
    assert.throws(() => store.bindingData('39', { imageName, lines: [] }), e => e === bindingError);
    assert.equal(releases, 1, 'a failed binding must not leak its image descriptor');
  } finally { forms.createFormBindingData = bind; io.closeSync = close; }
  store.remove('39');
  fs.writeFileSync(instanceDir, 'not a directory');
  assert.throws(() => store.create('39', '2*2'), { code: 13900015 });
  fs.unlinkSync(instanceDir);
  const denied = Object.assign(new Error('Permission denied'), { code: 13900012 });
  io.mkdirSync = () => { throw denied; };
  try { assert.throws(() => store.create('39', '2*2'), error => error === denied); }
  finally { io.mkdirSync = mkdir; }
  const item = { workspaceId: 'author', panelId: 'weather', mountId: 'place', x: 0, y: 0, w: 12, h: 4 };
  board = { version: 2, id: 'board', title: 'Custom board', description: '', items: [item], archived: false, createdAt: 1, updatedAt: 1 };
  record = { version: 1, id: 'weather', definition: specs[0], configRevision: 1, sourcePath: 'card.json',
    sourceThreadId: 'author', data: specs[0].data, user: {}, archived: false, createdAt: 1, updatedAt: 1, refreshedAt: 0, attemptedAt: 0, error: '' };
  const linuxCard = widgetContent({ ...record, definition: { ...specs[0], source: { type: 'linux', action: 'lx-example' } } }, item);
  assert.equal(linuxCard.inlineRefresh, false);
  assert.equal(linuxCard.editor, false);
  const context = { getApplicationContext: () => ({ filesDir: directory }) };
  const manifest = JSON.parse(fs.readFileSync(path.join(root, '../resources/base/profile/board_form.json'), 'utf8'));
  assert.deepEqual(Array.from(manifest.forms[0].supportDimensions, size => [size, boardWidgetWidth(size), boardWidgetHeight(size)]),
    [['2*2', 172, 172], ['2*4', 368, 172], ['4*4', 368, 388]]);
  for (const [id, wide, expected] of [['40', false, '2*2'], ['41', true, '2*4']]) {
    const dir = path.join(directory, 'board-widgets', id);
    fs.mkdirSync(dir, { recursive: true });
    fs.writeFileSync(path.join(dir, 'binding'), JSON.stringify({ id, wide, selection }));
    store.create(id, '4*4');
    assert.equal(store.get(id).size, expected);
    assert.equal(store.get(id).frameHeight, 172);
    assert.deepEqual(store.get(id).selection, selection);
    store.remove(id);
  }
  store.create('42', '2*4'); store.create('43', '4*4', 900, 960); store.bind('42', selection);
  nextResponse = async () => ({ timestamp: '11:00', data: [{ value: 28.3 }] });
  await BoardWidgetSource.update(context, '42', false); assert.equal(reads, 0, 'Manual-only source did not auto-poll');
  await Promise.all([BoardWidgetSource.update(context, '42', true), BoardWidgetSource.update(context, '42', true)]);
  assert.equal(reads, 1); assert.equal(published.get('42').line1, '气温  28.3 °C');
  assert.equal(published.has('43'), false); assert.equal(store.get('43').selection, undefined);
  nextResponse = async () => { throw new Error('offline'); };
  await assert.rejects(BoardWidgetSource.update(context, '42', true), /offline/);
  assert.equal(published.get('42').line1, '气温  28.3 °C'); assert.ok(published.get('42').status);
  record.definition.refreshMinutes = 30;
  await BoardWidgetSource.update(context, '42', false); assert.equal(reads, 2, 'Fresh results respect the configured interval');
  record.paused = true; const cached = store.cached('42', selection.token);
  await store.show('42', selection.token, { ...cached, updated: 0 });
  await BoardWidgetSource.update(context, '42', false); assert.equal(reads, 2);
  record.paused = false; nextResponse = async () => specs[0].data;
  await BoardWidgetSource.update(context, '42', false); assert.equal(reads, 3, 'Due scheduled fields refresh without the app UI');
  board.items = []; await assert.rejects(BoardWidgetSource.update(context, '42', true));
  assert.equal(published.get('42').title, '', 'Removing the bound placement clears private cached fields');
  assert.equal(store.cached('42', selection.token).lines.length, 0); board.items = [item];
  let release, started;
  const reading = new Promise(done => { started = done; });
  nextResponse = () => new Promise(done => { release = done; started(); });
  const old = BoardWidgetSource.update(context, '42', true); await reading;
  store.bind('42', { ...selection, token: 'another', panelId: 'github' });
  const before = published.get('42'); release(specs[0].data); await old;
  assert.equal(published.get('42'), before, 'A late result cannot overwrite a rebound widget');
  const artwork = widgetContent(record, item, true);
  const summary = widgetContent(record, item, false);
  assert.notEqual(artwork.stamp, widgetStamp(record, item), 'Regenerate legacy thumbnail crops at the new aspect ratio');
  assert.equal(summary.stamp, widgetStamp(record, item));
  await store.bindAndShow('43', selection, summary);
  assert.deepEqual(store.cached('43', selection.token), summary, 'The first frame is durable on confirmation');
  const provider = mocks['@kit.FormKit'].formProvider;
  const send = provider.updateForm;
  provider.updateForm = async () => { throw new Error('launcher rejected update'); };
  const replaced = { ...selection, token: randomUUID(), preview: true };
  await assert.rejects(store.bindAndShow('43', replaced, artwork), /launcher rejected update/);
  assert.deepEqual(store.get('43').selection, selection);
  assert.deepEqual(store.cached('43', selection.token), summary);
  assert.equal(store.cached('43', replaced.token), undefined);
  provider.updateForm = send;
  const name = replaced.token + '.frame.jpg';
  fs.writeFileSync(store.imagePath('43', name), Buffer.from('cached preview'));
  await store.bindAndShow('43', replaced, { ...artwork, imageName: name });
  assert.equal(store.get('43').size, '4*4');
  assert.equal(store.get('43').frameHeight, 393, 'Preserve the launcher aspect ratio when binding, refreshing and restoring');
  published.delete('43');
  const restoreReads = reads;
  await BoardWidgetSource.update(context, '43', false);
  assert.equal(published.get('43').picture, name, 'A recreated launcher receives the saved full-frame image');
  assert.equal(reads, restoreReads, 'Restoring an original card does not run its network source');

  // A widget bound before upgrading must route a balance refresh in place and retain its last good picture on failure.
  const previousDefinition = record.definition, previousData = record.data;
  const view = load('model/WebUi').webUiPage('wallet.html','<output>Balance</output>');
  record.definition = { ...previousDefinition, source: {type:'provider-balance',providerIds:['wallet']},
    inputs: {providerId:{type:'string',default:'wallet',options:['wallet']}}, desktop:undefined, view };
  await store.bindAndShow('43',replaced,{...artwork, imageName:name, stamp:'old|full-frame-v1', inlineRefresh:false, openToRefresh:true});
  const walletRenderer = mocks['services/BoardWidgetRenderer'].BoardWidgetRenderer;
  walletRenderer.render = async (_,panel) => ({ pixel:{release:async()=>{}},report:'' });
  await BoardWidgetSource.update(context,'43',false);
  assert.equal(published.get('43').inlineRefresh,true);
  const refreshedData = { ...previousData, timestamp:'13:00' };
  const wallet = mocks['services/ProviderBalanceSource'].ProviderBalanceSource;
  wallet.read = async (ids, inputs) => {
    assert.deepEqual(Array.from(ids), ['wallet']);
    assert.equal(inputs.providerId, 'wallet');
    return refreshedData;
  };
  await BoardWidgetSource.update(context,'43',true);
  const goodFace = published.get('43').picture;
  assert.notEqual(goodFace,name);
  assert.equal(record.data.timestamp,'13:00');
  wallet.read = async () => { throw Error('wallet offline'); };
  await assert.rejects(BoardWidgetSource.update(context,'43',true),/wallet offline/);
  assert.equal(published.get('43').picture,goodFace);
  assert.match(published.get('43').choiceError,/wallet offline/);
  record.definition = previousDefinition; record.data = previousData;

  store.create('44', '4*4', 0, 0, true);
  for (const form of manifest.forms) {
    assert.deepEqual([...form.supportDimensions].sort(), ['2*2', '2*4', '4*4']);
    assert.equal(form.formConfigAbility, 'ability://BoardEditAbility');
  }
  assert.ok(manifest.forms.some(form => form.name === 'tiny_board_choices' && form.isDynamic));
  delete record.definition.source;
  delete record.definition.refreshMinutes;
  record.definition.view = load('model/WebUi').webUiPage('example.html', '<button>Card</button>');
  for (const scope of ['shared', 'placement']) {
    const token = randomUUID(), id = '44', binding = {...selection, token, preview: true};
    const draw = { id:'middle', label:'Middle', x:.4, y:.2, w:.2, h:.6 };
    const again = { id:'again', label:'Draw again', x:.7, y:.85, w:.2, h:.1 };
    const content = widgetContent(record, board.items[0], true);
    assert.equal(content.editor, true);
    content.imageName = token + '.back.jpg';
    fs.writeFileSync(store.imagePath(id, content.imageName), 'initial back');
    // Simulate an existing installation that cached only the first tap.
    content.choices = [{ target:draw, edit:{scope,revision:'initial',value:{old:true}}, picture:token+'.old.jpg' }];
    fs.writeFileSync(store.imagePath(id, content.choices[0].picture),'obsolete option');
    await store.bindAndShow(id,binding,content);
    const owner = () => scope === 'shared' ? record : board.items[0];
    const renderer = mocks['services/BoardWidgetRenderer'].BoardWidgetRenderer;
    let draws = 0, paints = 0;
    renderer.render = async (_, panel, placement, w, h, button) => {
      const snapshot = (scope === 'shared' ? panel.viewState : placement) || {revision:'initial',value:null};
      const target = snapshot.value ? again : draw;
      paints++;
      const value = button === draw.id ? {draw:++draws} : null;
      const report = button === '?' ? [target] : {scope, revision:snapshot.revision, target, value, targets:value ? [again] : [draw]};
      return {pixel:{release:async()=>{}},report:JSON.stringify(report)};
    };
    assert.deepEqual(published.get(id).targets,[draw]);
    await store.preview(id, '450', content);
    assert.equal(published.get('450').picture, content.imageName);
    assert.equal(published.get('450').editor, true);
    assert.ok(!JSON.stringify(published.get(id)).includes('"revision"'));
    await BoardWidgetSource.choose(context,id,'old-frame','middle');
    assert.equal(paints,0);
    const render = renderer.render;
    let editorId;
    provider.openFormEditAbility = (ability, id) => { assert.equal(ability, 'ability://BoardEditAbility'); editorId = id; };
    renderer.render = async () => ({ pixel:{release:async()=>{}}, report:'null' });
    await BoardWidgetSource.choose(context,id,content.imageName,draw.id);
    assert.equal(editorId,id,'Previously cached multi-step buttons open the original HTML editor');
    assert.equal(store.cached(id,token).imageName,content.imageName);
    renderer.render = render;
    const updated = record.updatedAt;
    record.updatedAt++;
    await assert.rejects(BoardWidgetSource.choose(context,id,content.imageName,'middle'),/卡片已更改/);
    record.updatedAt=updated;
    await Promise.all([1,2].map(()=>BoardWidgetSource.choose(context,id,content.imageName,'middle')));
    const face = published.get(id).picture, first = {...owner().viewState};
    assert.equal(draws,1);
    assert.deepEqual(first,{value:{draw:1},revision:face});
    assert.deepEqual(published.get(id).targets,[again]);
    assert.ok(!fs.existsSync(store.imagePath(id,content.choices[0].picture)));
    await BoardWidgetSource.update(context,id,true);
    assert.notEqual(published.get(id).picture,face);
    assert.deepEqual(owner().viewState,first,'Refresh preserves the original draw');
    await BoardWidgetSource.choose(context,id,published.get(id).picture,'again');
    assert.equal(owner().viewState.value,null);
    assert.deepEqual(published.get(id).targets,[draw]);
    await BoardWidgetSource.choose(context,id,published.get(id).picture,'middle');
    assert.deepEqual(owner().viewState.value,{draw:2},'The next click executes a fresh draw');
    await BoardWidgetSource.choose(context,id,face,'again');
    assert.deepEqual(owner().viewState.value,{draw:2},'A stale face cannot reset the new draw');
  }
  store.remove('44');
  store.remove('42'); assert.deepEqual(store.ids(), ['43']);
  console.log('PASS custom HTML definitions, launcher intents, native field mapping, per-widget binding, manual refresh, offline errors, rebind races and revision-checked desktop choices');
}
main().catch(error => { console.error(error); process.exitCode = 1; }).finally(() => fs.rmSync(directory, { recursive: true, force: true }));
