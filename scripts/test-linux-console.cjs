const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const studio = process.env.DEVECO_STUDIO_HOME || path.join(process.env.ProgramFiles, 'Huawei/DevEco Studio');
const ts = require(path.join(studio, 'sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'));
const root = path.resolve(__dirname, '../entry/src/main/ets');
const sockets = [];

class LocalSocket {
  constructor() { this.handlers = new Map(); this.sent = []; sockets.push(this); }
  on(name, handler) { this.handlers.set(name, handler); }
  async connect() {}
  async close() { this.closed = true; this.handlers.get('close')(); }
  async send({ data }) { this.sent.push(Buffer.from(data)); }
  emit(bytes) { this.handlers.get('message')({ message: Uint8Array.from(bytes).buffer }); }
}

const platform = {
  '@kit.ArkTS': { util: { TextDecoder: class { static create() { return new this(); } decodeToString(bytes) { return new TextDecoder().decode(bytes); } }, TextEncoder: class { encodeInto(value) { return new TextEncoder().encode(value); } } } },
  '@kit.NetworkKit': { socket: { constructLocalSocketInstance: () => new LocalSocket() } },
  '@kit.CoreFileKit': { fileIo: { access: async name => name.endsWith('/tty') || name.endsWith('/qmp') } }
};

const modules = new Map();
function load(file) {
  if (modules.has(file)) return modules.get(file);
  const exports = {};
  modules.set(file, exports);
  const { outputText } = ts.transpileModule(fs.readFileSync(file + '.ets', 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }
  });
  vm.runInNewContext(outputText, { exports, setTimeout, clearTimeout, require: id => {
    if (Object.hasOwn(platform, id)) return platform[id];
    if (!id.startsWith('.')) throw new Error('Unexpected dependency ' + id);
    return load(path.resolve(path.dirname(file), id));
  } }, { filename: file + '.ets' });
  return exports;
}

async function main() {
  const { LinuxSerial } = load(path.join(root, 'services/LinuxSerial'));
  const { Cancellation } = load(path.join(root, 'services/Cancellation'));
  const events = [], output = [];
  const observer = { ready: () => events.push('ready'), output: bytes => output.push(Buffer.from(bytes)),
    failed: error => events.push(error.message) };
  const stream = new LinuxSerial(observer);
  await stream.connect('/cache/tty', new Cancellation());
  const tty = sockets.at(-1);
  await stream.input('ignored before handshake');
  assert.equal(tty.sent.length, 0);
  tty.emit([84, 66]);
  tty.emit([67, 53, 1, 3]);
  tty.emit([0, 0xe7, 0x8c, 0xab]);
  assert.deepEqual(events, ['ready']);
  assert.equal(Buffer.concat(output).toString(), '猫');
  // A socket callback can contain the tail of one frame and several whole
  // frames, or just one byte of a maximum-size payload.
  const full = Buffer.alloc(16384, 0x78);
  tty.emit([1, 0, 64]);
  for (const byte of full.subarray(0, 512)) tty.emit([byte]);
  tty.emit([...full.subarray(512), 1, 1, 0, 0x79, 1, 2, 0, 0x7a]);
  tty.emit([0x21]);
  assert.deepEqual(output.slice(-3), [full, Buffer.from('y'), Buffer.from('z!')]);
  await stream.resize(120, 36);
  await stream.input('\x03猫');
  assert.deepEqual([...tty.sent[0]], [2, 4, 0, 120, 0, 36, 0]);
  assert.deepEqual([...tty.sent[1]], [1, 4, 0, 3, 0xe7, 0x8c, 0xab]);
  await stream.input('x'.repeat(16385));
  assert.deepEqual(tty.sent.slice(-2).map(frame => frame.readUInt16LE(1)), [16384, 1]);
  await assert.rejects(stream.input('x'.repeat(140000)), /input queue is full/);
  await stream.input('still connected');
  assert.equal(tty.sent.at(-1).subarray(3).toString(), 'still connected');
  const transcript = [];
  const record = bytes => transcript.push(Buffer.from(bytes).toString());
  const sharedStart = tty.sent.length;
  const job = stream.runJob(new Cancellation(), 30, true, '{}', record);
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(tty.sent.length, sharedStart + 1);
  assert.deepEqual([...tty.sent.at(-1)], [8, 2, 0, 123, 125, 5, 1, 0, 0]);
  tty.emit([1, 1, 0, 65, 6, 2, 0, 66]);
  tty.emit([67, 8, 1, 0, 0xe7, 8, 2, 0, 0x8c]);
  tty.emit([0xab, 3, 1, 0, 0, 1, 1, 0, 68]);
  assert.equal(await job, '猫');
  assert.deepEqual(transcript, ['BC']);
  assert.deepEqual(output.slice(-3).map(bytes => bytes.toString()), ['A', 'BC', 'D']);
  const long = 'a'.repeat(16383) + '猫'.repeat(24000);
  const start = tty.sent.length;
  const privateJob = stream.runJob(new Cancellation(), 30, false, long, record);
  await new Promise(resolve => setImmediate(resolve));
  const parts = tty.sent.slice(start);
  assert.deepEqual([...parts.at(-1).subarray(-4)], [3, 1, 0, 0]);
  parts[parts.length - 1] = parts.at(-1).subarray(0, -4);
  assert.ok(parts.length > 1 && parts.every(p => p[0] === 8 && p.length <= 16387));
  assert.equal(Buffer.concat(parts.map(p=>p.subarray(3))).toString(), long);
  tty.emit([6, 1, 0, 69]);
  for (const part of parts) tty.emit(part);
  tty.emit([3, 1, 0, 0]);
  assert.equal(await privateJob, long);
  const simple = stream.runJob(new Cancellation(), 30, false, '{}');
  await new Promise(resolve => setImmediate(resolve));
  tty.emit([8, 2, 0, 123, 125, 3, 1, 0, 0]);
  assert.equal(await simple, '{}', 'A single receipt may share a socket buffer with the status');
  const mirror = stream.setPackageMirror('tencent');
  await new Promise(resolve => setImmediate(resolve));
  const packet = tty.sent.at(-1);
  assert.equal(packet[0], 8);
  assert.deepEqual(JSON.parse(packet.subarray(3, -4)), { packageMirror: 'tencent' });
  assert.deepEqual([...packet.subarray(-4)], [3, 1, 0, 0]);
  tty.emit(packet);
  await mirror;
  const wrong = stream.setPackageMirror('aliyun');
  await new Promise(resolve => setImmediate(resolve));
  tty.emit(packet);
  await assert.rejects(wrong, /Unexpected Linux mirror response/);
  const missing = stream.runJob(new Cancellation(), 30, false, '{}');
  tty.emit([3, 1, 0, 0]);
  await assert.rejects(missing,/Missing Linux task response/);
  await assert.rejects(stream.runJob(new Cancellation(), 30, false, 'x'.repeat(2097153)), {code:'LIMIT_EXCEEDED'});
  assert.deepEqual(transcript, ['BC', 'E']);
  assert.equal(output.at(-1).toString(), 'D');
  const web = new Cancellation();
  let releaseOpening;
  const serving = stream.runJob(web, 30, false, '{}', record, { port: 8000, listen() {
    return new Promise(resolve => { releaseOpening = resolve; });
  } });
  await new Promise(resolve => setImmediate(resolve));
  assert.deepEqual([...tty.sent.at(-1)], [8, 2, 0, 123, 125, 7, 2, 0, 0x40, 0x1f]);
  tty.emit([6, 1, 0, 1]);
  assert.equal(releaseOpening, undefined, 'Script output cannot announce a listener');
  tty.emit([7, 1]); tty.emit([0, 1]);
  assert.equal(typeof releaseOpening, 'function');
  web.cancel();
  let settled = false;
  const stopped = assert.rejects(serving, { code: 'CANCELLED' }).then(() => { settled = true; });
  tty.emit([3, 1, 0, 1]);
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(settled, false, 'Cleanup must wait for an in-flight port open');
  releaseOpening(); await stopped;
  const rejected = stream.runJob(new Cancellation(), 30, false, '{}', record, { port: 8000,
    async listen() { throw new Error('Port already in use'); } });
  tty.emit([7, 1, 0, 1]);
  await new Promise(resolve => setImmediate(resolve));
  assert.deepEqual([...tty.sent.at(-1)], [4, 1, 0, 0]);
  tty.emit([3, 1, 0, 1]);
  await assert.rejects(rejected, /Port already in use/);
  const lost = stream.runJob(new Cancellation(), 30, false, '{}', record, { port: 8000, async listen() {} });
  tty.emit([7, 1, 0, 1, 7, 1, 0, 2, 3, 1, 0, 1]);
  await assert.rejects(lost, /listener closed/);
  const busy = stream.runJob(new Cancellation(), 30, true, '{}');
  await new Promise(resolve => setImmediate(resolve));
  tty.emit([3, 1, 0, 2]);
  await assert.rejects(busy, { code: 'BUSY', message: /unfinished input/ });
  const stop = new Cancellation();
  const interrupted = stream.runJob(stop, 30, false, '{}');
  stop.cancel();
  await new Promise(resolve => setImmediate(resolve));
  assert.deepEqual([...tty.sent.at(-1)], [4, 1, 0, 0]);
  tty.emit([3, 1, 0, 1]);
  await assert.rejects(interrupted, { code: 'CANCELLED' });
  await stream.close();

  const broken = new LinuxSerial(observer);
  await broken.connect('/cache/tty', new Cancellation());
  sockets.at(-1).emit([0, 84, 66, 67, 49]);
  assert.match(events.at(-1), /Invalid Linux console startup response/);
  await broken.close();
  const networkFailure = new LinuxSerial(observer);
  await networkFailure.connect('/cache/tty', new Cancellation());
  sockets.at(-1).emit([78]);
  assert.match(events.at(-1), /guest network setup failed/);
  assert.equal(networkFailure.ready, false);
  await networkFailure.close();

  const engine = fs.readFileSync(path.join(root, '../cpp/linux_engine.h'), 'utf8');
  assert.match(engine, /virtio-net-pci,netdev=tinybot-net,addr=8,romfile="/, 'Direct boot must never load the PCI option ROM');
  assert.match(engine, /"-S"/, 'Direct boot must wait for the offline link policy');
  const { LinuxControl } = load(path.join(root, 'services/LinuxControl'));
  const failures = [];
  const control = new LinuxControl(error => failures.push(error.message));
  const connected = control.connect('/cache');
  const qmp = sockets.at(-1);
  const tick = () => new Promise(resolve => setImmediate(resolve));
  await tick();
  qmp.emit(Buffer.from('{"QM')); qmp.emit(Buffer.from('P":{}}\n'));
  await tick();
  assert.deepEqual(JSON.parse(qmp.sent[0]), { execute: 'qmp_capabilities', id: 1 });
  qmp.emit(Buffer.from('{"event":"RESUME"}\n{"id":1,"return":{}}\n'));
  await connected;
  const resume = control.setRunning(true);
  qmp.emit(Buffer.from('{"id":2,"return":{}}\n')); // reply before send() resumes
  await resume;
  const pause = control.setRunning(false);
  await tick();
  qmp.emit(Buffer.from('{"id":2,"return":{}}\n{"id":3,"error":{"desc":"denied"}}\n'));
  await assert.rejects(pause, /denied/);
  const disconnect = control.setNetwork(false);
  assert.deepEqual(JSON.parse(qmp.sent.at(-1)), { execute: 'set_link', id: 4, arguments: { name: 'tinybot-net', up: false } });
  qmp.emit(Buffer.from('{"id":4,"return":{}}\n'));
  await disconnect;
  const { validWebPort, localWebOptions, webOptions, webUrl, verifyWebAddress } = load(path.join(root, 'services/LinuxWeb'));
  for (const port of ['1024', '8080', '65535']) assert.ok(validWebPort(port));
  for (const port of ['', '1023', '65536', ' 8080', '01024', '8e03', '88.8', '8080\n']) {
    assert.equal(validWebPort(port), false);
    assert.throws(() => localWebOptions(port,'8000'));
    assert.throws(() => localWebOptions('8080',port));
    await assert.rejects(webOptions(port, '8000', false));
    await assert.rejects(webOptions('8080', port, false));
  }
  const local = await webOptions('8080', '8000', false);
  assert.deepEqual(localWebOptions('8080','8000'), local);
  assert.equal(webUrl(localWebOptions('9191','9000')), 'http://127.0.0.1:9191/');
  assert.equal(webUrl(local), 'http://127.0.0.1:8080/');
  for (const address of ['0.0.0.0', '10.01.2.3', '10.0.0.1234', '8.8.8.8', '::1', '127.0.0.1\nquit', '192.168.2.1 extra']) {
    await assert.rejects(control.setForward({ ...local, address, netId: 5 }, true));
  }
  for (const invalid of [-1, 0, 80, 1234.5, 65536, '8080-:22']) {
    await assert.rejects(control.setForward({ ...local, hostPort: invalid }, true));
    await assert.rejects(control.setForward({ ...local, guestPort: invalid }, false));
  }
  assert.equal(qmp.sent.length, 4);
  let address = '192.168.1.20'; let bearer = 1, netId = 5;
  platform['@kit.NetworkKit'].connection = {
    NetBearType: { BEARER_WIFI: 1, BEARER_ETHERNET: 2 }, async getDefaultNet() { return { netId }; },
    async getNetCapabilities() { return { bearerTypes: [bearer] }; },
    async getConnectionProperties() { return { linkAddresses: [{ address: { address } }] }; }
  };
  const lan = await webOptions('8181', '8000', true);
  assert.equal(webUrl(lan), 'http://192.168.1.20:8181/');
  await verifyWebAddress(lan);
  await assert.rejects(verifyWebAddress({ ...lan, netId: undefined }));
  netId = 6;
  await assert.rejects(verifyWebAddress(lan), /局域网|network/);
  netId = 5;
  address = '192.168.2.20';
  await assert.rejects(verifyWebAddress(lan));
  bearer = 0;
  await assert.rejects(webOptions('8181', '8000', true));
  const expose = control.setForward(lan, true);
  assert.deepEqual(JSON.parse(qmp.sent.at(-1)), { execute: 'human-monitor-command', id: 5,
    arguments: { 'command-line': 'hostfwd_add tinybot-net tcp:192.168.1.20:8181-10.0.2.15:8000' } });
  qmp.emit(Buffer.from('{"id":5,"return":""}\n'));
  await expose;
  const hide = control.setForward(lan, false);
  assert.equal(JSON.parse(qmp.sent.at(-1)).arguments['command-line'], 'hostfwd_remove tinybot-net tcp:192.168.1.20:8181');
  qmp.emit(Buffer.from('{"id":6,"return":"host forwarding rule for tcp:192.168.1.20:8181 removed\\r\\n"}\n'));
  await hide;
  assert.ok(engine.includes('user,id=tinybot-local,net=192.0.2.0/24,ipv6=off,restrict=on'));
  assert.ok(engine.includes('virtio-net-pci,netdev=tinybot-local,addr=a,romfile='));
  const conflict = control.setForward(local, true);
  assert.equal(JSON.parse(qmp.sent.at(-1)).arguments['command-line'], 'hostfwd_add tinybot-local tcp:127.0.0.1:8080-192.0.2.15:8000');
  qmp.emit(Buffer.from('{"id":7,"return":"Could not set up host forwarding rule"}\n'));
  await assert.rejects(conflict, /Could not set up/);
  const invalidReply = control.setForward(local, false);
  assert.equal(JSON.parse(qmp.sent.at(-1)).arguments['command-line'], 'hostfwd_remove tinybot-local tcp:127.0.0.1:8080');
  qmp.emit(Buffer.from('{"id":8,"return":{}}\n'));
  await assert.rejects(invalidReply, /Missing Linux/);
  const interruptedControl = control.setRunning(true);
  await tick(); await qmp.close();
  await assert.rejects(interruptedControl, /closed its control connection/);
  assert.equal(failures.length, 1);
  testScreenCopy();
  console.log('PASS Linux console serial handshake, UTF-8, resize, input framing and viewport copy');
}

function testScreenCopy() {
  const rows = [
    ['off screen', false], ['wide  ', false], ['猫   ', true], ['  ', false], ['after viewport', false]
  ];
  const copies = [], input = [];
  const quotes = [];
  const host = { consoleCopy: (...args) => copies.push(args), consoleInput: text => input.push(text),
    consoleQuote: text => quotes.push(text) };
  let handleKey;
  let selected = '', native = null;
  const surface = { contains: node => node === surface };
  class Terminal {
    constructor(options) {
      this.options = options;
      this.parser = { registerOscHandler() {}, registerCsiHandler() {} };
      this.rows = 3;
      this.buffer = { active: { viewportY: 1, length: rows.length, getLine: index => ({
        isWrapped: rows[index][1], translateToString: trim => trim ? rows[index][0].trimEnd() : rows[index][0]
      }) } };
    }
    loadAddon() {} open() {} onScroll() {} onData() {}
    attachCustomKeyEventHandler(handler) { handleKey = handler; }
    getSelection() { return selected; }
  }
  let connect, writes = [], complete;
  Terminal.prototype.write = (bytes, callback) => { writes.push(Buffer.from(bytes)); complete = callback; };
  const window = { Terminal, FitAddon: { FitAddon: class {} },
    addEventListener(name, callback) { if (name === 'message') connect = callback; },
    tinybotConsoleHost: host, getSelection: () => native };
  const document = { body: { insertAdjacentHTML() {} }, getElementById: id => id === 'terminal' ? surface : { addEventListener() {} } };
  vm.runInNewContext(fs.readFileSync(path.join(root, '../resources/rawfile/linux-console/terminal-text.js'), 'utf8'), { window });
  vm.runInNewContext(fs.readFileSync(path.join(root, '../resources/rawfile/linux-console/terminal-find.js'), 'utf8'),
    { window, document, clearTimeout });
  vm.runInNewContext(fs.readFileSync(path.join(root, '../resources/rawfile/linux-console/console.js'), 'utf8'),
    { window, document, requestAnimationFrame: () => 1 });
  const ctrlC = { type: 'keydown', key: 'c', ctrlKey: true, preventDefault() {} };
  window.tinybotTerminal.setConnected(true);
  assert.equal(handleKey(ctrlC), true);
  window.tinybotTerminal.setConnected(true, true);
  assert.equal(handleKey({ ...ctrlC, shiftKey: true }), false);
  assert.deepEqual(copies.pop(), ['wide  猫', true], 'Ctrl+Shift+C copies while Ctrl+C still interrupts');
  assert.equal(handleKey(ctrlC), false);
  assert.equal(handleKey({ ...ctrlC, repeat: true }), false);
  window.tinybotTerminal.setConnected(false);
  assert.equal(handleKey(ctrlC), true);
  assert.deepEqual(input, ['\x03']);
  const acknowledgements = [];
  const port = { postMessage: value => acknowledgements.push(value) };
  connect({ data: 'tinybot-terminal-output', ports: [port] });
  port.onmessage({ data: Uint8Array.from([0x34, 0x12, 0, 0, 1, 0, 255, 0xe7, 0x8c, 0xab]).buffer });
  assert.deepEqual(writes, [Buffer.from([0, 255, 0xe7, 0x8c, 0xab])]);
  assert.deepEqual(acknowledgements, []);
  complete();
  assert.deepEqual(acknowledgements, ['4660']);
  window.tinybotTerminal.copy();
  window.tinybotTerminal.quote();
  native = { anchorNode: surface, toString: () => 'touch selection' };
  window.tinybotTerminal.quote();
  window.tinybotTerminal.copy();
  selected = 'xterm selection';
  window.tinybotTerminal.quote();
  assert.deepEqual(quotes, ['wide  猫', 'touch selection', 'xterm selection']);
  assert.deepEqual(input, ['\x03'], 'quoting must not enter a terminal command');
  window.tinybotTerminal.copy();
  assert.deepEqual(copies, [['wide  猫', true], ['touch selection', false], ['xterm selection', false]]);

  const cells = [[['猫', 2], ['', 0], ['[', 1], ['.', 1]], [['*', 1], [']', 1], ['a', 1], ['b', 1]]];
  const lines = cells.map((line, i) => ({ isWrapped: i === 1, translateToString: () => line.map(c => c[0]).join(''),
    getCell: col => ({ getChars: () => line[col][0], getWidth: () => line[col][1] }) }));
  const findTerm = { cols: 4, rows: 2, buffer: { active: { length: 2, getLine: i => lines[i] } },
    onResize() {}, onWriteParsed() {}, select: (...range) => selected = range,
    clearSelection: () => selected = null, scrollToLine() {}, focus() {} };
  const field = { parentElement: {}, value: '猫[.*]', addEventListener() {}, focus() {}, select() {} };
  const counter = {}, button = { setAttribute() {} };
  document.documentElement = { lang: 'en' };
  const showFind = window.terminalFind(findTerm, field, counter, button, button, button);
  showFind();
  assert.deepEqual(selected, [0, 0, 6]);
  assert.equal(counter.textContent, '1/1');
  field.value = '[.*]AB';
  showFind();
  assert.deepEqual(selected, [2, 0, 6]);
  field.value = 'absent';
  showFind();
  assert.equal(selected, null);
  assert.equal(counter.textContent, '0/0');
}

main().catch(error => { console.error(error); process.exitCode = 1; });
