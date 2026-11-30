// The actual LAN adapter and collaboration controllers, with platform crypto backed by Node AES-GCM.
// Socket fixtures deliberately deliver split frames immediately, including before connect() resolves.
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm'), assert = require('node:assert/strict');
const crypto = require('node:crypto');
const studio = process.env.DEVECO_STUDIO_HOME || path.join(process.env.ProgramFiles, 'Huawei/DevEco Studio');
const ts = require(path.join(studio, 'sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'));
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
  '@kit.BasicServicesKit': { deviceInfo: { get marketName() { return currentDevice.name; } } },
  '@kit.ArkData': { preferences: { getPreferencesSync(context) {
    if (!storage.has(context.name)) storage.set(context.name, new Map());
    const values = storage.get(context.name);
    return { getSync: (key, otherwise) => values.get(key) ?? otherwise, putSync: (key, value) => values.set(key, value), flushSync() {} };
  } } },
  '@kit.ArkTS': { util: { generateRandomUUID: () => crypto.randomUUID(),
    TextEncoder: class { encodeInto(value) { return new TextEncoder().encode(value); } },
    TextDecoder: class { constructor(encoding, options) { this.decoder = new TextDecoder(encoding, options); }
      decodeToString(bytes) { return this.decoder.decode(bytes); } },
    Base64Helper: class { encodeToStringSync(bytes) { return Buffer.from(bytes).toString('base64'); } decodeSync(text) { return Uint8Array.from(Buffer.from(text, 'base64')); } } } },
  '@kit.CryptoArchitectureKit': { cryptoFramework: { CryptoMode: { ENCRYPT_MODE: 1, DECRYPT_MODE: 2 },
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
  const exports = {}; cache.set(file, exports);
  vm.runInNewContext(ts.transpileModule(fs.readFileSync(file, 'utf8'), { compilerOptions: {
    module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021, experimentalDecorators: true,
  } }).outputText, { exports, console, setTimeout, clearTimeout, setInterval, clearInterval, Observed: x => x,
    require: id => id.startsWith('@kit.') ? kits[id] : load(path.resolve(path.dirname(file), id)) }, { filename: file });
  return exports;
}
const from = name => load(path.join(root, name));
const { DeviceGroup } = from('services/DeviceGroup');
async function until(check) {
  for (let i = 0; i < 300; i++) { if (check()) return; await new Promise(resolve => setTimeout(resolve, 5)); }
  assert.ok(check(), JSON.stringify(diagnostics.slice(-12)));
}
const fixtures = [];
async function device(name, address) {
  const group = new DeviceGroup(), context = { name, address };
  const messages = [];
  const thread = { id: name, title: name, updatedAt: 1, phase: 'idle', queued: 0, error: '', model: 'test' };
  let notify, streamUpdate;
  const session = { subscribeDeviceStream(callback) { streamUpdate = callback; return () => {}; }, subscribe(callback) { notify = callback; return () => {}; }, collaborationThreads: () => [{ ...thread }],
    collaborationOutput: () => ({ thread: { ...thread }, messages: structuredClone(messages) }),
    async submitCollaborationInput(id, text) {
      assert.equal(id, name);
      messages.push({ id: 'answer', role: 'assistant', content: '', status: 'generating', thinking: false, tools: [], error: '' });
      thread.phase = 'running'; notify({ kind: 'snapshot' });
    } };
  group.initialize(context); group.sessions.attach(session);
  const f = { group, context, session, thread, messages, notify: event => notify(event), stream: update => streamUpdate(update) }; fixtures.push(f);
  currentDevice = context; await group.enable(); assert.equal(group.error, ''); assert.ok(group.enabled);
  return f;
}
async function pair(host, guest) {
  await host.group.invite(); const code = host.group.invitation; assert.ok(code);
  guest.group.join(code);
  await until(() => !host.group.invitation && !guest.group.joining && !!guest.group.online.length);
  return code;
}
async function main() {
  const phone = await device('phone', '192.168.1.2'), pad = await device('pad', '192.168.1.3'), pc = await device('pc', '192.168.1.4');
  const used = await pair(phone, pad);
  for (const [controller, executor] of [[phone, pad], [pad, phone]]) {
    controller.group.sessions.select(executor.group.local.key, executor.thread.id);
    await until(() => !!controller.group.sessions.current);
    controller.group.sessions.draft = 'run on ' + executor.context.name;
    await controller.group.sessions.command('send');
    await until(() => controller.group.sessions.messages.length === 1);
    assert.equal(executor.messages.length, 1);
  }
  pc.group.join(used); await until(() => !!pc.group.error); assert.equal(pc.group.peers.length, 0);
  await pair(phone, pc);
  await until(() => fixtures.every(f => f.group.online.length === 2));
  const pcKey = pc.group.local.key;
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
  pc.notify({ kind: 'tool', threadId: 'pc' });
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
  console.log('PASS one-use QR, authenticated three-device mesh, independent streams, tools and reconnect');
}
main().catch(error => { console.error(error); process.exitCode = 1; }).finally(() => fixtures.forEach(f => f.group.disable()));
