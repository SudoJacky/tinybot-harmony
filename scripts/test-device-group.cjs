// The actual LAN adapter and collaboration controllers, with platform crypto backed by Node AES-GCM.
// Socket fixtures deliberately deliver split frames immediately, including before connect() resolves.
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm'), assert = require('node:assert/strict');
const crypto = require('node:crypto');
const { compileModule } = require('./arkts-test.cjs');
const root = path.resolve(__dirname, '../entry/src/main/ets'), cache = new Map(), servers = new Map(), wire = [];
let currentDevice;
const storage = new Map(), secrets = new Map(), advertisements = new Map();
const diagnostics = [], dialed = [];
class Channel {
  handlers = new Map(); closed = false; peer;
  on(name, callback) { const handlers = this.handlers.get(name) || []; handlers.push(callback); this.handlers.set(name, handlers); }
  emit(name, info) { for (const callback of this.handlers.get(name) || []) callback(info); }
  async bind() {}
  async connect(options) {
    dialed.push(options.address.address + ':' + options.address.port);
    const server = servers.get(options.address.address + ':' + options.address.port); if (!server) throw new Error('Connection refused');
    const peer = new Channel(); peer.peer = this; this.peer = peer; server.emit('connect', peer);
  }
  async send({ data }) {
    if (this.closed || !this.peer || this.peer.closed) throw new Error('Closed socket');
    wire.push(data); const bytes = Buffer.from(data);
    for (let offset = 0; offset < bytes.length; offset += 97) {
      const chunk = Uint8Array.from(bytes.subarray(offset, offset + 97));
      this.peer.emit('message', { message: chunk.buffer });
    }
  }
  async close() {
    if (this.closed) return; this.closed = true;
    this.emit('close');
    if (this.peer && !this.peer.closed) { this.peer.closed = true; this.peer.emit('close'); }
  }
}
class Server extends Channel {
  async listen(options) {
    this.endpoint = options.address + ':' + options.port;
    assert.ok(!servers.has(this.endpoint)); servers.set(this.endpoint, this);
  }
  async close() { servers.delete(this.endpoint); }
}
function nativeKey(key) {
  return { value: key, getEncoded: () => ({ data: key.export({ format: 'der', type: key.type === 'private' ? 'pkcs8' : 'spki' }) }), clearMem() {} };
}
const kits = {
  '@kit.NetworkKit': { socket: { constructTCPSocketInstance: () => new Channel(), constructTCPSocketServerInstance: () => new Server() },
    connection: { getAddressesByName: async name => {
      assert.equal(name, 'relay.example.test'); return [{ family: 1, address: '203.0.113.2' }];
    }, NetBearType: { BEARER_WIFI: 1, BEARER_ETHERNET: 3 }, getNetCapabilities: async () => ({ bearerTypes: [1] }), getDefaultNet: async () => ({ ...currentDevice, netId: 1 }), getConnectionProperties: async device => ({ linkAddresses: [{ address: { address: device.address } }] }) } },
  '@kit.BasicServicesKit': { deviceInfo: {
    get marketName() { return currentDevice.name; }, get deviceType() { return currentDevice.form; },
  } },
  '@kit.ArkData': { preferences: { getPreferencesSync(context) {
    if (!storage.has(context.name)) storage.set(context.name, new Map());
    const values = storage.get(context.name);
    return { hasSync: key => values.has(key), deleteSync: key => values.delete(key),
      getSync: (key, otherwise) => values.get(key) ?? otherwise, putSync: (key, value) => values.set(key, value), flushSync() {} };
  } } },
  '@kit.ArkTS': { util: { generateRandomUUID: () => crypto.randomUUID(),
    TextEncoder: class { encodeInto(value) { return new TextEncoder().encode(value); } },
    TextDecoder: class { constructor(encoding, options) { this.decoder = new TextDecoder(encoding, options); }
      decodeToString(bytes) { return this.decoder.decode(bytes); } },
    Base64Helper: class { encodeToStringSync(bytes) { return Buffer.from(bytes).toString('base64'); } decodeSync(text) { return Uint8Array.from(Buffer.from(text, 'base64')); } } } },
  '@kit.CryptoArchitectureKit': { cryptoFramework: { CryptoMode: { ENCRYPT_MODE: 1, DECRYPT_MODE: 2 },
    createMd() {
      const hash = crypto.createHash('sha256');
      return { async update({ data }) { hash.update(data); }, async digest() { return { data: Uint8Array.from(hash.digest()) }; } };
    },
    createAsyKeyGenerator: () => ({
      async generateKeyPair() {
        const pair = crypto.generateKeyPairSync('ec', { namedCurve: 'prime256v1' });
        return { pubKey: nativeKey(pair.publicKey), priKey: nativeKey(pair.privateKey) };
      },
      async convertKey(pub, priv) {
        return { pubKey: nativeKey(crypto.createPublicKey({ key: pub.data, format: 'der', type: 'spki' })),
          priKey: priv ? nativeKey(crypto.createPrivateKey({ key: priv.data, format: 'der', type: 'pkcs8' })) : undefined };
      }
    }),
    createKeyAgreement: () => ({ generateSecret: async (privateKey, publicKey) => ({
      data: crypto.diffieHellman({ privateKey: privateKey.value, publicKey: publicKey.value }) }) }),
    createKdf: () => ({ generateSecret: async spec => ({ data: new Uint8Array(crypto.hkdfSync('sha256', spec.key, spec.salt, spec.info, spec.keySize)) }) }),
    createRandom: () => ({ generateRandom: async count => ({ data: Uint8Array.from(crypto.randomBytes(count)) }) }),
    createSymKeyGenerator: () => ({ convertKey: async ({ data }) => ({ data: Uint8Array.from(data), clearMem() { this.data.fill(0); } }) }),
    createCipher: () => ({ async init(mode, key, params) { this.mode = mode; this.key = key; this.params = params; },
      async doFinal({ data }) {
        const p = this.params;
        if (this.mode === 1) {
          const cipher = crypto.createCipheriv('aes-256-gcm', this.key.data, p.iv.data); cipher.setAAD(p.aad.data);
          return { data: Uint8Array.from(Buffer.concat([cipher.update(data), cipher.final(), cipher.getAuthTag()])) };
        }
        const cipher = crypto.createDecipheriv('aes-256-gcm', this.key.data, p.iv.data); cipher.setAAD(p.aad.data); cipher.setAuthTag(p.authTag.data);
        return { data: Uint8Array.from(Buffer.concat([cipher.update(data), cipher.final()])) };
      } }) } }
};
kits['@kit.NetworkKit'].mdns = {
  async addLocalService(context, service) { advertisements.set(service.serviceName, context.address); return service; },
  async removeLocalService(context, service) { advertisements.delete(service.serviceName); return service; },
  createDiscoveryService() { return { on() {}, startSearchingMDNS() {}, stopSearchingMDNS() {} }; }
};
function load(name) {
  const file = path.resolve(name.endsWith('.ets') ? name : name + '.ets'); if (cache.has(file)) return cache.get(file);
  if (file.endsWith('CredentialStore.ets')) return { CredentialStore: class {
    async readOptional(alias) { return secrets.get(currentDevice.name + alias); }
    async write(alias, value) { secrets.set(currentDevice.name + alias, value); }
  } };
  if (file.endsWith('Diagnostics.ets')) return { Diagnostics: { log(level, module, event, fields, error) { diagnostics.push({ event, error: error?.message }); } } };
  if (file.endsWith('/ChatViewModel.ets') || file.endsWith('\\ChatViewModel.ets')) {
    return { ChatViewModel: class { active = { id: '', messages: [] }; },
      MessageViewModel: class { constructor(data) { this.update(data); } update(data) { Object.assign(this, data); } } };
  }
  const exports = {}; cache.set(file, exports);
  vm.runInNewContext(compileModule(fs.readFileSync(file, 'utf8'), { decorators: true }), { exports, console, setTimeout, clearTimeout, setInterval, clearInterval, Observed: x => x,
    require: id => id.startsWith('@kit.') ? kits[id] : load(path.resolve(path.dirname(file), id)) }, { filename: file });
  return exports;
}
const from = name => load(path.join(root, name));
const { DeviceGroup } = from('services/DeviceGroup');
const { CollaborationChatViewModel } = from('viewmodel/CollaborationChatViewModel');
const { CollaborationHistory } = from('services/CollaborationHistory');
const { readPairingSwarm } = from('model/PairingSwarm');
const { decodePairingInvitation, encodePairingInvitation } = from('services/PairingInvitation');

function testPairingRaster(modules, width, inset, drawnSize) {
  const expected = [];
  const cells = new Uint8Array(modules * modules);
  for (let row = 0; row < modules; row++) {
    for (let column = 0; column < modules; column++) {
      const finder = (row < 7 && (column < 7 || column >= modules - 7)) || (row >= modules - 7 && column < 7);
      const x = column >= modules - 7 ? column - (modules - 7) : column;
      const y = row >= modules - 7 ? row - (modules - 7) : row;
      const timing = row === 6 || column === 6;
      const index = row === 6 ? column : row;
      const timingDark = index >= 8 && index < modules - 8 && index % 2 === 0;
      if (finder) {
        cells[row * modules + column] = Number(x === 0 || x === 6 || y === 0 || y === 6 ||
          (x >= 2 && x <= 4 && y >= 2 && y <= 4));
      } else if (timing ? timingDark : row > 0 && column > 0 && column !== 7 && (row * 7 + column * 11) % 13 === 0) {
        cells[row * modules + column] = 1;
        expected.push({ x: inset + (column + 0.5) * drawnSize / modules, y: inset + (row + 0.5) * drawnSize / modules });
      }
    }
  }
  const raster = new Uint8ClampedArray(width * width * 4).fill(255);
  for (let y = 0; y < width; y++) {
    for (let x = 0; x < width; x++) {
      const row = Math.floor((y + 0.5 - inset) * modules / drawnSize);
      const column = Math.floor((x + 0.5 - inset) * modules / drawnSize);
      if (row >= 0 && row < modules && column >= 0 && column < modules && cells[row * modules + column]) {
        const offset = (y * width + x) * 4;
        raster.fill(0, offset, offset + 3);
      }
    }
  }
  const grid = readPairingSwarm(raster, width, width);
  assert.equal(grid.finders.length, 3);
  assert.equal(grid.dots.length, expected.length);
  grid.dots.forEach((dot, index) => {
    assert.ok(Math.abs(dot.x * width - expected[index].x) < 1);
    assert.ok(Math.abs(dot.y * width - expected[index].y) < 1);
  });
}

testPairingRaster(21, 92, 4, 84);
testPairingRaster(33, 152, 8, 136);
testPairingRaster(69, 216, 3.2, 211.4);
assert.throws(() => readPairingSwarm(new Uint8ClampedArray(84 * 84 * 4).fill(255), 84, 84), /blank/);

async function until(check) {
  for (let i = 0; i < 300; i++) { if (check()) return; await new Promise(resolve => setTimeout(resolve, 5)); }
  assert.ok(check(), JSON.stringify(diagnostics.slice(-12)));
}
const fixtures = [];
async function device(name, address, form) {
  const group = new DeviceGroup(), context = { name, address, form };
  const messages = [];
  const thread = { id: name, title: name, updatedAt: 1, phase: 'idle', queued: 0, error: '', model: 'test' };
  let notify, streamUpdate;
  const threads = new Map([[name, { thread, messages }]]);
  const models = [{ providerId: name, providerName: 'Host models', modelId: 'host-a' },
    { providerId: name, providerName: 'Host models', modelId: 'host-b' }];
  const defaults = { model: { providerId: name, modelId: 'host-a' }, approval: 'ask' };
  const session = { async loadHistory() {}, subscribeDeviceStream(callback) { streamUpdate = callback; return () => {}; }, subscribe(callback) { notify = callback; return () => {}; },
    collaborationThreads: () => Array.from(threads.values(), entry => ({ ...entry.thread })),
    collaborationThread: id => threads.has(id) ? { ...threads.get(id).thread } : undefined,
    hasCollaborationThread: id => threads.has(id),
    collaborationControls: () => ({ models, defaults }),
    collaborationOutput: (id, from = 0) => structuredClone({
      thread: threads.get(id).thread, messages: threads.get(id).messages.slice(from)
    }),
    async createCollaborationThread(id, options) {
      if (!threads.has(id)) {
        const modelRef = options?.model || defaults.model;
        threads.set(id, { thread: { ...thread, id, title: 'New session', phase: 'idle',
          modelRef, model: modelRef.modelId, approval: options?.approval || defaults.approval }, messages: [] });
      }
      notify({ kind: 'snapshot' });
      return id;
    },
    async configureCollaborationThread(id, options) {
      const target = threads.get(id).thread;
      if (options.model) { target.modelRef = options.model; target.model = options.model.modelId; }
      if (options.approval) { target.approval = options.approval; }
      notify({ kind: 'thread', threadId: id });
    },
    async submitCollaborationInput(id, text) {
      const target = threads.get(id);
      assert.ok(target);
      const start = target.messages.length;
      if (id !== name) {
        target.thread.title = text;
        target.messages.push({ id: 'input-' + target.messages.length, role: 'user', content: text,
          status: 'complete', thinking: false, tools: [], error: '' });
      }
      target.messages.push({ id: id === name ? 'answer' : 'answer-' + target.messages.length, role: 'assistant',
        content: '', status: 'generating', thinking: false, tools: [], steps: [], error: '' });
      target.thread.phase = 'running'; notify({ kind: 'transcript', threadId: id, transcript: { start } });
    } };
  group.initialize(context); group.sessions.attach(session);
  const f = { group, context, session, thread, threads, messages, notify: event => notify(event), stream: update => streamUpdate(update) }; fixtures.push(f);
  currentDevice = context; await group.enable(); assert.equal(group.error, ''); assert.ok(group.enabled);
  return f;
}
async function requestJoin(host, guest, code) {
  guest.group.join(code);
  const key = guest.group.local.key;
  await until(() => host.group.joinRequests.some(request => request.key === key));
  assert.equal(guest.group.online.length, 0, 'A scan alone cannot grant access');
  assert.ok(!host.group.peers.some(peer => peer.key === key));
  return key;
}
async function catalogTest() {
  const { CollaborationSessions } = from('services/CollaborationSessions');
  const { MAX_PACKET_CHARS } = from('model/DeviceCollaboration');
  const summary = { id: 'original', title: 'Test', phase: 'idle', updatedAt: 1, queued: 0, error: '', model: '' };
  const threads = Array.from({ length: 10000 }, (_, i) => ({ ...summary,
    id: '98765432-1234-461a-961b-' + String(i).padStart(12, '0'),
    title: 'Quoted "title" and newline\\n' + '标题'.repeat(48), phase: i ? 'idle' : 'running' }));
  assert.ok(JSON.stringify(threads).length > MAX_PACKET_CHARS);
  const controls = { models: [], defaults: { approval: 'ask' } };
  const { catalogPackets } = from('model/CollaborationCatalog');
  const edge = { ...summary, title: '' };
  const baseSize = JSON.stringify({ version: 2, kind: 'catalog', threads: [edge], controls }).length;
  edge.title = 'x'.repeat(MAX_PACKET_CHARS - baseSize);
  const exact = catalogPackets([edge], controls, 1);
  assert.equal(exact[0].page, undefined);
  assert.equal(JSON.stringify(exact[0]).length, MAX_PACKET_CHARS);
  edge.title += 'x';
  const tooLarge = catalogPackets([edge], controls, 2);
  assert.ok(tooLarge[0].error && !tooLarge[0].threads.length);
  assert.ok(JSON.stringify(tooLarge[0]).length < MAX_PACKET_CHARS);
  const local = (list, send, pagedCatalog = true) => {
    const hub = new CollaborationSessions(() => 'epoch');
    hub.attach({ subscribe() { return () => {}; }, subscribeDeviceStream() { return () => {}; },
      collaborationThreads: () => list, collaborationControls: () => controls });
    hub.connect('peer', { pagedCatalog, send, close: error => assert.fail(error || 'Unexpected close') });
    return hub;
  };
  const sent = [];
  let wholeSerializations = 0;
  const observed = new Proxy(threads, {
    get(rows, key) {
      if (key === 'toJSON') wholeSerializations++;
      return rows[key];
    }
  });
  const sender = local(observed, async packet => { sent.push(structuredClone(packet)); });
  await new Promise(setImmediate);
  assert.equal(wholeSerializations, 0, 'No whole-catalog JSON during comparison or pagination');
  assert.ok(sent.length > 1, 'large catalogs should be sent in bounded packets');
  assert.ok(sent.every(p => p.kind === 'catalog' && JSON.stringify(p).length <= MAX_PACKET_CHARS));
  const receiver = local([], async () => {});
  receiver.select('peer');
  receiver.receive('peer', { version: 2, kind: 'catalog', threads: [summary] });
  const previous = receiver.threads;
  for (const packet of sent.slice(0, -1)) {
    receiver.receive('peer', packet);
    assert.equal(receiver.threads, previous);
    assert.equal(receiver.controls, undefined);
    assert.equal(receiver.runningDevices.length, 0);
  }
  receiver.receive('peer', sent.at(-1));
  assert.deepEqual(Array.from(receiver.threads, item => item.id), threads.map(item => item.id));
  assert.deepEqual(receiver.controls, controls);
  assert.equal(receiver.runningDevices[0], 'peer');

  const missing = local([], async () => {});
  missing.select('peer');
  assert.throws(() => missing.receive('peer', sent.at(-1)), /catalog/i);
  const wrong = local([], async () => {});
  wrong.select('peer');
  wrong.receive('peer', sent[0]);
  const next = structuredClone(sent[1]);
  next.page.revision++;
  assert.throws(() => wrong.receive('peer', next), /catalog/i);
  assert.equal(wrong.hasCatalog, false);

  // A second version may be ready while the first page is still in the transport.
  let changed;
  const pending = Promise.withResolvers();
  const updates = [];
  const live = new CollaborationSessions(() => 'epoch');
  live.attach({ subscribe(listener) { changed = listener; return () => {}; }, subscribeDeviceStream() { return () => {}; },
    collaborationThreads: () => threads, collaborationControls: () => controls,
    collaborationThread: id => ({ ...threads.find(item => item.id === id), title: 'new version' }) });
  live.connect('peer', { pagedCatalog: true, async send(packet) {
    updates.push(structuredClone(packet));
    if (updates.length === 1) await pending.promise;
  }, close: error => assert.fail(error) });
  changed({ kind: 'state', threadId: threads.at(-1).id, state: {} });
  pending.resolve();
  await new Promise(setImmediate);
  const atomic = local([], async () => {});
  atomic.select('peer');
  const count = updates[0].page.count;
  assert.equal(updates.length, count + updates[count].page.count);
  for (const [index, packet] of updates.entries()) {
    atomic.receive('peer', packet);
    if (index + 1 < count) assert.equal(atomic.hasCatalog, false);
    else if (index + 1 < updates.length) assert.equal(atomic.threads.at(-1).title, threads.at(-1).title);
  }
  assert.equal(atomic.threads.at(-1).title, 'new version');
  assert.equal(atomic.threads.length, threads.length);
  live.disconnect('peer'); atomic.disconnect('peer');

  const older = [];
  const legacy = local(threads, async packet => { older.push(packet); }, false);
  await new Promise(setImmediate);
  assert.equal(older.length, 1);
  assert.ok(older[0].error && !older[0].page && older[0].threads.length === 0);
  assert.ok(legacy.catalogWarning);
  const small = [];
  const compatible = local([summary], async packet => { small.push(packet); }, false);
  await new Promise(setImmediate);
  assert.equal(small.length, 1);
  assert.equal(small[0].page, undefined);
  assert.equal(small[0].threads[0].id, summary.id);
  for (const hub of [sender, receiver, wrong, missing, legacy, compatible]) hub.disconnect('peer');
  console.log('PASS catalog batches commit atomically and keep older clients on bounded packets');
}

async function main() {
  await catalogTest();
  const { CollaborationSessions } = from('services/CollaborationSessions');
  const { applyCollaborationUpdate } = from('model/DeviceCollaboration');
  const scoped = new CollaborationSessions(() => 'scoped-epoch');
  let changed, historicalReads = 0;
  const summary = { id: 'scoped', title: 'Long chat', phase: 'idle', updatedAt: 1, queued: 0, error: '', model: '' };
  const message = id => ({ id, role: 'assistant', content: id, status: 'complete', error: '', tools: [], thinking: false });
  const history = Array.from({ length: 1000 }, (_, index) => {
    const id = 'm-' + index;
    return { ...message(id), get content() { historicalReads++; return id; } };
  });
  const starts = [], packets = [];
  scoped.attach({
    subscribe(listener) { changed = listener; return () => {}; },
    subscribeDeviceStream() { return () => {}; },
    collaborationThreads() { return [{ ...summary }]; },
    collaborationThread() { return { ...summary }; },
    collaborationControls() { return { models: [], defaults: {} }; },
    async loadHistory() {},
    collaborationOutput(_id, from = 0) {
      starts.push(from);
      return { thread: { ...summary }, messages: history.slice(from).map(item => ({ ...item })) };
    }
  });
  scoped.connect('watcher', { send: async packet => packets.push(packet), close: error => assert.fail(error || 'Closed') });
  scoped.receive('watcher', { version: 2, kind: 'watch', threadId: summary.id, watchId: 'watch' });
  await until(() => packets.some(packet => packet.snapshot));
  const initialOutput = packets.find(packet => packet.snapshot);
  assert.equal(initialOutput.output.messages.length, 1000);
  historicalReads = 0;
  history.push(message('new'));
  changed({ kind: 'transcript', threadId: summary.id, transcript: { start: 1000 } });
  await until(() => packets.some(packet => packet.from === 1000));
  const append = packets.find(packet => packet.from === 1000);
  assert.equal(append.output.messages.length, 1);
  assert.deepEqual(starts, [0, 1000]);
  assert.equal(historicalReads, 0);
  assert.equal(initialOutput.output.messages.length, 1000, 'Later writes retain an already queued snapshot');
  let received = applyCollaborationUpdate(undefined, structuredClone(initialOutput));
  received = applyCollaborationUpdate(received, append);
  summary.queued = 1;
  changed({ kind: 'thread', threadId: summary.id });
  await until(() => packets.some(packet => packet.from === 1001));
  received = applyCollaborationUpdate(received, packets.find(packet => packet.from === 1001));
  assert.equal(received.thread.queued, 1);
  assert.equal(starts.length, 2, 'Metadata changes do not project any messages');
  history.splice(998, 3, message('revised'));
  changed({ kind: 'transcript', threadId: summary.id, transcript: { start: 998 } });
  await until(() => packets.some(packet => packet.from === 998));
  received = applyCollaborationUpdate(received, packets.find(packet => packet.from === 998));
  assert.equal(received.messages.length, 999);
  assert.equal(received.messages.at(-1).id, 'revised');
  assert.equal(historicalReads, 0);
  scoped.disconnect('watcher');
  console.log('PASS collaboration sends scoped appends, metadata and version replacements without rereading 1,000 historical rows');

  const phone = await device('phone', '192.168.1.2', 'phone'), pad = await device('pad', '192.168.1.3', 'tablet'), pc = await device('pc', '192.168.1.4', '2in1');
  const dismissed = phone.group.invite();
  phone.group.clearInvitation();
  await dismissed;
  assert.equal(phone.group.invitation, '', 'Dismissing during creation must not leave a live QR code');
  await phone.group.invite();
  const sharedCode = phone.group.invitation;
  assert.match(sharedCode, /^TB3:[0-9A-Z $%*+./:-]{102}$/);
  const decoded = decodePairingInvitation(sharedCode);
  assert.equal(decoded.address, phone.context.address);
  assert.equal(decoded.identity, crypto.createHash('sha256').update(phone.group.local.key).digest('hex').slice(0, 32));
  assert.equal(decoded.ticket.length, 64);
  assert.throws(() => decodePairingInvitation(sharedCode.slice(0, -1)), /无效/);
  assert.throws(() => decodePairingInvitation(sharedCode.slice(0, -3) + ':::'), /无效/);
  phone.group.join(sharedCode);
  assert.equal(phone.group.joiningInvitation, false);
  assert.match(phone.group.error, /无效/);
  const wrongPin = (decoded.identity[0] === '0' ? '1' : '0') + decoded.identity.slice(1);
  const beforeMismatch = wire.length;
  pad.group.join(encodePairingInvitation({ ...decoded, identity: wrongPin }));
  await until(() => pad.group.error.includes('identity mismatch'));
  assert.ok(wire.slice(beforeMismatch).every(line => JSON.parse(line).nonce), 'An unverified host receives only public greetings');
  assert.equal(phone.group.joinRequests.length, 0);
  assert.equal(pad.group.peers.length, 0);
  phone.group.confirmJoin(await requestJoin(phone, pad, sharedCode), true);
  await until(() => pad.group.online.includes(phone.group.local.key));
  assert.equal(phone.group.invitation, sharedCode);
  for (const [controller, executor] of [[phone, pad], [pad, phone]]) {
    controller.group.sessions.select(executor.group.local.key, executor.thread.id);
    await until(() => !!controller.group.sessions.current);
    controller.group.sessions.draft = 'run on ' + executor.context.name;
    await controller.group.sessions.command('send');
    await until(() => controller.group.sessions.messages.length === 1);
    assert.equal(executor.messages.length, 1);
  }
  // Exercise negotiated paging through the actual channel under 97-byte socket fragmentation.
  const large = 10000;
  for (let i = 0; i < large; i++) {
    const id = 'embedded-' + i;
    pad.threads.set(id, { thread: { ...pad.thread, id, title: '本地目录'.repeat(28) + i }, messages: [] });
  }
  pad.notify({ kind: 'snapshot' });
  await until(() => phone.group.sessions.threads.length === large + 1);
  assert.equal(phone.group.sessions.threads.at(-1).id, 'embedded-9999');
  assert.equal(phone.group.sessions.threads.at(-1).title, '本地目录'.repeat(28) + '9999');
  assert.equal(phone.group.sessions.catalogWarning, '');
  for (let i = 0; i < large; i++) pad.threads.delete('embedded-' + i);
  pad.notify({ kind: 'snapshot' });
  await until(() => phone.group.sessions.threads.length === 1);
  assert.equal(phone.group.sessions.messages.length, 1);
  console.log('PASS authenticated channel transfers 10,001 rows over fragmented sockets and returns to a single page');
  const legacyCode = 'tinybot-device:2:' + JSON.stringify({ group: decoded.group, ticket: decoded.ticket, device: phone.group.local });
  const pendingPc = await requestJoin(phone, pc, legacyCode);
  await phone.group.invite();
  assert.notEqual(phone.group.invitation, sharedCode);
  assert.ok(phone.group.joinRequests.some(request => request.key === pendingPc));
  phone.group.confirmJoin(pendingPc, true);
  await until(() => fixtures.every(f => f.group.online.length === 2));
  const pcKey = pc.group.local.key;
  assert.equal(phone.group.peers.find(peer => peer.key === pcKey).form, '2in1');
  assert.equal(phone.group.peers.find(peer => peer.key === pad.group.local.key).form, 'tablet');
  assert.equal(pad.group.peers.find(peer => peer.key === phone.group.local.key).form, 'phone');
  for (const watcher of [phone, pad]) {
    watcher.group.sessions.select(pcKey, 'pc'); await until(() => !!watcher.group.sessions.current);
  }
  phone.group.sessions.draft = 'user command'; await phone.group.sessions.command('send');
  assert.equal(pc.messages.length, 1); assert.equal(phone.group.sessions.error, '');
  await until(() => pad.group.sessions.messages.length === 1);
  function stream(text) {
    pc.messages[0].content += text;
    pc.stream({ threadId: 'pc', messageId: 'answer', step: 0, content: pc.messages[0].content });
  }
  stream('first');
  await until(() => [phone,pad].every(f => f.group.sessions.messages[0]?.content === 'first'));
  // Artificially stall one viewer. Its send lane cannot stall the other one.
  const link = pc.group.links.get(phone.group.local.key);
  const original = link.send.bind(link); let unblock;
  link.send = packet => new Promise(resolve => { unblock = () => resolve(original(packet)); });
  stream(' second');
  await until(() => !!unblock && pad.group.sessions.messages[0]?.content === 'first second');
  link.send = original; unblock();
  await until(() => phone.group.sessions.messages[0]?.content === 'first second');
  const deliveries = []; const originalReceive = phone.group.sessions.receive.bind(phone.group.sessions);
  phone.group.sessions.receive = (key, packet) => { deliveries.push(packet); originalReceive(key, packet); };
  phone.group.links.get(pcKey).close();
  stream(' resumed');
  await until(() => pad.group.sessions.messages[0]?.content.endsWith(' resumed'));
  servers.set('203.0.113.2:1443', servers.get(pc.context.address + ':42831'));
  phone.group.endpoint(pcKey, 'relay.example.test:1443');
  await until(() => phone.group.sessions.messages[0]?.content.endsWith(' resumed'));
  assert.ok(dialed.includes('203.0.113.2:1443'));
  assert.ok(deliveries.some(packet => packet.kind === 'output' && packet.seq > 0 && !packet.snapshot));
  assert.equal(deliveries.filter(packet => packet.kind === 'output' && packet.snapshot).length, 0);
  phone.group.disable();
  await until(() => pc.group.online.length === 1 && pad.group.online.length === 1);
  stream(' third'); pc.messages[0].tools.push({ id: 'tool', name: 'read_file', status: 'complete' });
  pc.notify({ kind: 'tool', threadId: 'pc', messageId: 'answer' });
  pc.thread.phase = 'idle'; pc.messages[0].status = 'complete'; pc.notify({ kind: 'snapshot' });
  await until(() => pad.group.sessions.current.phase === 'idle' && pad.group.sessions.messages[0].tools.length === 1);
  assert.equal(pad.group.sessions.messages[0].content, 'first second resumed third');
  currentDevice = phone.context; await phone.group.enable();
  for (const f of fixtures) f.group.connectMembers();
  await until(() => fixtures.every(f => f.group.online.length === 2));
  phone.group.sessions.select(pcKey, 'pc');
  await until(() => phone.group.sessions.messages[0]?.status === 'complete');
  assert.equal(phone.group.sessions.messages[0].content, 'first second resumed third');
  assert.equal(pc.messages.length, 1);
  const phoneKey = phone.group.local.key;
  pc.group.forget(phoneKey);
  for (const f of fixtures) f.group.connectMembers();
  await new Promise(resolve => setTimeout(resolve, 30));
  assert.ok(!pc.group.online.includes(phoneKey)); assert.ok(!pc.group.peers.some(peer => peer.key === phoneKey));
  assert.ok(wire.every(line => !line.includes('user command') && !line.includes('third') && !line.includes('read_file')));
  await testChatHistory(pad, phone);
  const newcomer = await device('newcomer', '192.168.1.5');
  await phone.group.invite();
  const oldCode = phone.group.invitation;
  await phone.group.invite();
  const freshCode = phone.group.invitation;
  assert.ok(freshCode && freshCode !== oldCode);
  newcomer.group.join(oldCode);
  await until(() => newcomer.group.error.includes('二维码已失效'));
  assert.equal(newcomer.group.peers.length, 0);
  assert.equal(phone.group.joinRequests.length, 0);
  phone.group.confirmJoin(await requestJoin(phone, newcomer, freshCode), false);
  await until(() => newcomer.group.error.includes('未获确认'));
  assert.equal(newcomer.group.peers.length, 0);
  assert.equal(phone.group.invitation, freshCode);
  await requestJoin(phone, newcomer, freshCode);
  phone.group.clearInvitation();
  await until(() => newcomer.group.error.includes('未获确认'));
  assert.equal(phone.group.invitation, '');
  assert.equal(phone.group.joinRequests.length, 0);
  assert.equal(newcomer.group.peers.length, 0);
  await phone.group.invite();
  const approved = await requestJoin(phone, newcomer, phone.group.invitation);
  phone.group.confirmJoin(approved, true);
  await until(() => phone.group.online.includes(approved) && newcomer.group.online.includes(phoneKey));
  console.log('PASS reusable and rotated QR with individual approval, authenticated mesh, independent streams, tools and reconnect');
}

async function testChatHistory(controller, executor) {
  const records = new Map();
  const data = { async open() { return {
    async readScope(scope) { assert.equal(scope, 'collaboration-history'); return new Map(records); },
    async commit(changes) { for (const { scope, id, text } of changes) {
      assert.equal(scope, 'collaboration-history');
      if (text === undefined) { records.delete(id); } else { records.set(id, text); }
    } },
  }; } };
  const peer = controller.group.peers.find(member => member.key === executor.group.local.key);
  let chat = new CollaborationChatViewModel(controller.group.sessions);
  await chat.loadHistory(new CollaborationHistory(data));
  chat.open(peer);
  await until(() => chat.chatControlsAvailable);
  assert.ok(chat.modelChoices.every(model => model.providerId === executor.context.name));
  assert.equal(chat.defaultChatModel.modelId, 'host-a');
  assert.equal(await chat.selectModel(executor.context.name, 'host-b'), true);
  assert.equal(await chat.setToolApprovalMode('full'), true);
  assert.equal(chat.active.modelRef.modelId, 'host-b');
  assert.equal(chat.active.toolApprovalMode, 'full');
  assert.equal(executor.threads.size, 1, 'Choosing options in a draft cannot create a conversation');
  chat.setDraft('Remote history test');
  await chat.send(() => {});
  await until(() => chat.active.messages.length === 2 && chat.history[0]?.title === 'Remote history test');
  const thread = chat.threadId;
  const host = executor.threads.get(thread);
  assert.equal(host.thread.model, 'host-b');
  assert.equal(host.thread.approval, 'full');
  assert.equal(chat.defaultChatModel.modelId, 'host-a');
  assert.equal(host.messages[0].content, 'Remote history test');
  assert.equal(chat.draft, '');
  assert.equal(chat.history.length, 1);
  const row = JSON.parse(Array.from(records.values())[0]);
  assert.deepEqual(Object.keys(row).sort(), ['device', 'deviceName', 'form', 'id', 'thread', 'title', 'updatedAt']);
  assert.equal(row.form, 'phone');
  assert.equal(row.thread, thread);

  const transcript = chat.active.messages;
  const received = controller.group.sessions.messages;
  const bubble = transcript[1];
  const answer = host.messages[1];
  const update = { threadId: thread, messageId: answer.id, step: 0 };
  answer.steps.push({ content: '', reasoningContent: '思考', tools: [] });
  executor.stream({ ...update, reasoningContent: '思考' });
  await until(() => bubble.steps[0]?.reasoningContent === '思考');
  assert.equal(chat.active.messages[1], bubble);
  answer.content = '正文'; answer.steps[0].content = '正文'; answer.steps[0].reasoningContent += '完成';
  executor.stream({ ...update, content: answer.content, stepContent: answer.steps[0].content });
  executor.stream({ ...update, reasoningContent: answer.steps[0].reasoningContent });
  await until(() => bubble.content === '正文' && bubble.steps[0]?.reasoningContent === '思考完成');
  assert.equal(bubble.steps[0].content, '正文');
  assert.equal(chat.active.messages, transcript, 'A streamed tail leaves the observed list in place');
  assert.equal(controller.group.sessions.messages, received, 'A delta leaves the protocol transcript in place');
  answer.steps[0].tools.push({ call: { id: 'tool', type: 'function', function: { name: 'respond', arguments: '{}' } }, status: 'complete', output: '' });
  answer.status = 'complete'; host.thread.phase = 'idle'; executor.notify({ kind: 'snapshot' });
  await until(() => bubble.status === 'complete' && bubble.steps[0].tools.length === 1);
  assert.equal(await chat.setToolApprovalMode('ask'), true);
  assert.equal(await chat.selectModel(executor.context.name, 'host-a'), true);
  await until(() => chat.active.toolApprovalMode === 'ask' && chat.active.modelRef?.modelId === 'host-a');

  controller.group.disable();
  chat.close();
  chat = new CollaborationChatViewModel(controller.group.sessions);
  await chat.loadHistory(new CollaborationHistory(data));
  chat.open(peer, chat.history[0].thread);
  assert.equal(chat.online, false);
  assert.equal(chat.active.messages.length, 0, 'The history store contains only an entry, independent of the host transcript');
  currentDevice = controller.context;
  controller.group.restore();
  await until(() => controller.group.enabled);
  executor.group.connectMembers();
  await until(() => chat.online && chat.active.messages[1]?.content === '正文');
  assert.equal(chat.active.messages[1].steps[0].reasoningContent, '思考完成');
  assert.equal(chat.active.toolApprovalMode, 'ask');
  assert.equal(chat.active.modelRef.modelId, 'host-a');
  chat.setDraft('Continue the same remote thread');
  await chat.send(() => {});
  await until(() => chat.active.messages.length === 4);
  assert.equal(host.messages[2].content, 'Continue the same remote thread');
  const extended = chat.active.messages;
  const retained = extended[1];
  host.messages[2] = { ...host.messages[2], id: 'edited', content: 'Revised remote turn' };
  executor.notify({ kind: 'snapshot' });
  await until(() => chat.active.messages[2]?.id === 'edited');
  const revised = chat.active.messages;
  assert.notEqual(revised, extended, 'A replacement publishes a new list even at the same length');
  assert.equal(chat.active.messages[1], retained);
  assert.equal(chat.active.messages[2].content, 'Revised remote turn');
  host.messages.length = 3;
  executor.notify({ kind: 'snapshot' });
  await until(() => chat.active.messages.length === 3);
  assert.notEqual(chat.active.messages, revised, 'A truncation publishes a new list even without replacements');
  assert.equal(chat.active.messages[1], retained);
  await chat.removeHistory(row.id);
  assert.equal(records.size, 0);
  assert.equal(host.messages.length, 3);
  console.log('PASS shared chat projection, structured live steps, history-only persistence and continuation after reconnect');
}
main().catch(error => { console.error(error); process.exitCode = 1; }).finally(() => fixtures.forEach(f => f.group.disable()));
