const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const studio = process.env.DEVECO_STUDIO_HOME || path.join(process.env.ProgramFiles, 'Huawei/DevEco Studio');
const ts = require(path.join(studio, 'sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript'));
const root = path.resolve(__dirname, '../entry/src/main/ets');
const jobs = [];
const logged = [];
const directories = new Set();
const files = new Map();
const fileIds = new WeakMap();
let inode = 0;
const grants = new Set();
const requests = [];
const deviceInfo = { deviceType: 'phone' };
let installTime = 1;
const boots = [];
let serialEvents;
const terminalInput = [];
let beforeGuestReady;
const power = [];
const mirrors = [];
let mirrorFailure;
const links = [];
const forwards = [];
let webReady = true;
let serverOutput;
let forwardFailure;
const MIB = 1024 * 1024;
const TREE_OFFSET = 4 * MIB;
const LARGE_FILE = Buffer.alloc(5 * MIB + 42, 0x65);
let saved;
let pendingBoot = false;
let failFlush = false;
let nativeStarted;
let packingStarted;
let finishPacking;
let nextId = 0;
let projectToken;

const store = {
  getSync: (key, fallback) => key === 'prewarmInProgress' ? pendingBoot : saved ?? fallback,
  putSync: (key, value) => { if (key === 'prewarmInProgress') pendingBoot = value; else saved = value; },
  async flush() { if (failFlush) throw new Error('Preferences flush failed'); }
};

function record(name, data) {
  const encoded = Buffer.from(name);
  const header = Buffer.alloc(13);
  header.writeUInt32LE(encoded.length);
  header.writeUInt8(data === undefined ? 0 : 1, 4);
  header.writeBigUInt64LE(BigInt(data?.length ?? 0), 5);
  return Buffer.concat(data === undefined ? [header, encoded] : [header, encoded, data]);
}

function inspectTree(disk, offset, length) {
  const files = [];
  const end = offset + length;
  while (offset < end) {
    const nameSize = disk.readUInt32LE(offset);
    const dataSize = Number(disk.readBigUInt64LE(offset + 5));
    const name = disk.toString('utf8', offset + 13, offset + 13 + nameSize);
    files.push({ name, dataSize });
    offset += 13 + nameSize + dataSize;
  }
  assert.equal(offset, end);
  return files;
}

function executeGuest(disk, json) {
  const request = JSON.parse(json);
  const project = request.projectBytes === undefined ? undefined : inspectTree(disk, TREE_OFFSET, request.projectBytes);
  const mounts = request.mountBytes === undefined ? undefined :
    inspectTree(disk, TREE_OFFSET + (request.projectBytes ?? 0), request.mountBytes);
  let position = TREE_OFFSET + (request.projectBytes ?? 0) + (request.mountBytes ?? 0);
  const packages = request.packageBytes ? Buffer.from(disk.subarray(position, position + request.packageBytes)) : undefined;
  position += request.packageBytes ?? 0;
  if (request.inputBytes !== undefined) {
    assert.equal(request.inputs, undefined, 'Input names travel on disk, outside the JSON control frame');
    request.inputs = inspectTree(disk, position, request.inputBytes).map(({ name, dataSize }) =>
      ({ path: name, bytes: dataSize }));
    assert.equal(request.inputs.length, request.inputCount);
  }
  const data = (request.inputs || []).map(item => {
    if (request.inputBytes !== undefined) {
      assert.equal(disk[position + 4], 1);
      position += 13 + Buffer.byteLength(item.path);
    }
    const bytes = Buffer.from(disk.subarray(position, position + item.bytes));
    position += item.bytes;
    return bytes;
  });
  requests.push({ ...request, project, mounts, data, packages });
  if (request.mcpId) return JSON.stringify({mcp:{result:[]}});
  if (request.mcpClose !== undefined) return JSON.stringify({closed:true});
  if (request.source === 'import-error') { return JSON.stringify({ error: 'invalid Linux package directory' }); }
  const failed = request.source === 'fail';
  const result = { exitCode: failed ? 1 : 0, stdout: request.source.includes('select 6 * 7') ? '42\n' : 'ok\n', stderr: '', truncated: false };
  Object.assign(result, {guestSetupMs: 4, guestRunMs: 9, guestCollectMs: 1, scratchDisk: !!request.outputs});
  if (request.projectKey) {
    if (project !== undefined) { projectToken = request.projectKey; }
    assert.equal(request.projectKey, projectToken, 'A warm request must refer to the last imported tree');
  }
  if (request.projectKey && request.source === 'true') {
    result.projectUnchanged = true;
  } else if (project !== undefined || request.projectKey) {
    if (request.source === 'contradictory') { result.projectUnchanged = true; }
    const state = failed || request.source === 'new-value' ? record('discarded', Buffer.from('bad')) :
      Buffer.concat([record('nested'), record('nested/result', LARGE_FILE)]);
    state.copy(disk, TREE_OFFSET);
    result.projectBytes = state.length;
  }
  if (request.outputs && !failed) {
    const payload = request.outputs.map((name, i) => name === 'output' ? Buffer.from('exported') : data[i] ?? Buffer.alloc(0));
    result.sizes = request.source === 'bad-size' ? [Number.MAX_SAFE_INTEGER] : payload.map(item => item.length);
    Buffer.concat(payload).copy(disk, TREE_OFFSET + (result.projectBytes ?? 0));
  }
  if (request.source === 'exec /usr/bin/tinybot-pack') {
    const name = request.args.npm[0];
    result.stdout = JSON.stringify({
      npm: request.args.npm.map(value => request.args.npmMode === 'bundled' || value.includes('@1.2.3') ? value :
        (value === 'mismatch' ? 'other' : value) + '@1.2.3'),
      pip: request.args.pip
    });
    if (name === 'corrupt') result.sizes = [129 * MIB];
    if (name === 'failure') Object.assign(result, {exitCode:1,stderr:'registry unavailable'});
  }
  if (request.language === 'tsx' && request.source === 'large') result.sizes = [2 * MIB + 1];
  return JSON.stringify(result);
}

function info(file) {
  const content = files.get(file);
  if (content && !fileIds.has(content)) fileIds.set(content, ++inode);
  return { size: content?.length ?? 0, ino: content ? fileIds.get(content) : 0, mtime: 1, mtimeNs: 1n, ctimeNs: 1n,
    isFile: () => files.has(file), isDirectory: () => directories.has(file),
    isSymbolicLink: () => false };
}

const native = {
  linuxMemoryLimit: () => 2048,
  linuxStorageBytes: () => 24 * MIB,
  startEmbeddedLinux(dir, memoryMiB, network) { boots.push({ mode: 'phone', memoryMiB, network, dir, bootHeader: files.get(dir + '/exchange').subarray(0, 4).toString('hex') }); },
  startLinuxChild(id, dir, memoryMiB, network) {
    boots.push({ mode: 'tablet', memoryMiB, network, dir, bootHeader: files.get(dir + '/exchange').subarray(0, 4).toString('ascii') });
    return new Promise(() => {});
  },
  async packLinuxDirectory(dir, name, fd, offset) {
    assert.equal(dir, '/' + name);
    if (packingStarted) {
      const notify = packingStarted;
      packingStarted = undefined;
      return new Promise(resolve => { finishPacking = resolve; notify(); });
    }
    const records = [record(name)];
    if (name === 'outside') {
      records.push(record(name + '/large.bin', LARGE_FILE));
      for (let index = 0; index < 300; index++) { records.push(record(name + '/file-' + index, Buffer.from('x'))); }
    }
    const archive = Buffer.concat(records);
    assert.equal(archive.copy(files.get(fd), offset), archive.length);
    return archive.length;
  },
  cancelLinuxDirectory() { finishPacking(0); }
};

const platform = {
  '@kit.NetworkKit': { connection: {} },
  '@kit.AbilityKit': { bundleManager: { BundleFlag: { GET_BUNDLE_INFO_DEFAULT: 0 },
    getBundleInfoForSelf: async () => ({ updateTime: installTime }) } },
  '@kit.ArkData': { preferences: { getPreferencesSync: () => store } },
  '@kit.ArkTS': { util: {
    generateRandomUUID: () => 'test-' + nextId++,
    Base64Helper: class {
      encodeToStringSync(bytes) { return Buffer.from(bytes).toString('base64'); }
      decodeSync(value) { return Uint8Array.from(Buffer.from(value, 'base64')); }
    },
    TextEncoder: class { encodeInto(value) { return new TextEncoder().encode(value); } },
    TextDecoder: { create: (encoding, options) => ({ decodeToString: value => new TextDecoder(encoding, options).decode(value) }) }
  } },
  '@kit.BasicServicesKit': { deviceInfo },
  '@kit.CoreFileKit': {
    fileIo: {
      OpenMode: { READ_ONLY: 0, WRITE_ONLY: 1, READ_WRITE: 2, CREATE: 64, TRUNC: 512, NOFOLLOW: 0, NONBLOCK: 0 },
      async open(file, mode) {
        if (mode & 64) files.set(file, Buffer.alloc(0));
        assert.ok(files.has(file), file);
        return { fd: file };
      },
      close: async () => {},
      dup: fd => ({ fd }),
      readText: async file => files.get(file).toString(),
      fsync: async () => {},
      access: async file => files.has(file) || directories.has(file),
      lstat: async file => info(file),
      stat: async file => info(file),
      truncate: async (file, size) => files.set(file, Buffer.alloc(size)),
      async write(file, buffer, { offset }) {
        const old = files.get(file);
        if (old.length < offset + buffer.byteLength) {
          const expanded = Buffer.alloc(offset + buffer.byteLength);
          old.copy(expanded);
          files.set(file, expanded);
        }
        return Buffer.from(buffer).copy(files.get(file), offset);
      },
      read: async (file, buffer, { offset }) => files.get(file).copy(Buffer.from(buffer), 0, offset, offset + buffer.byteLength),
      async mkdir(dir) { assert.ok(!directories.has(dir)); directories.add(dir); },
      async rmdir(dir) {
        assert.ok(directories.delete(dir));
        for (const file of files.keys()) if (file.startsWith(dir + '/')) files.delete(file);
      },
      async rename(from, to) { files.set(to, files.get(from)); assert.ok(files.delete(from)); },
      async unlink(file) { assert.ok(files.delete(file)); }
    },
    fileShare: {
      OperationMode: { READ_MODE: 1 },
      checkPersistentPermission: async policies => policies.map(({ uri }) => grants.has(uri)),
      async persistPermission(policies) { for (const policy of policies) { assert.equal(policy.operationMode, 1); grants.add(policy.uri); } },
      async activatePermission(policies) { for (const { uri } of policies) assert.ok(grants.has(uri)); }
    },
    fileUri: { FileUri: class { constructor(uri) { this.path = new URL(uri).pathname; } } }
  },
  'libtinybot_sandbox.so': { default: native },
  '../model/Diagnostics': { Diagnostics: { log: (...event) => logged.push(event) } },
  './LinuxControl': { LinuxControl: class {
    async connect(dir) { assert.ok(files.has(dir + '/exchange')); }
    async setRunning(running) { power.push(running); if (running) { if (beforeGuestReady) await beforeGuestReady(); serialEvents.ready(); } }
    async setNetwork(online) { links.push(online); }
    async setForward(options, open) {
      forwards.push({ open, ...options });
      if (open === forwardFailure) throw new Error('forwarding failed');
    }
  } },
  './LinuxSerial': { LinuxSerial: class {
    constructor(events) { this.events = events; }
    async connect(path) { this.dir = path.slice(0, -4); serialEvents = this.events; }
    async setPackageMirror(name) {
      mirrors.push(name);
      if (mirrorFailure === name) throw new Error('mirror rejected');
    }
    async close() {}
    fail(error) { this.events.failed(error); }
    async input(value) { terminalInput.push(value); }
    async runJob(signal, seconds, shared, json, output, web) {
      jobs.push({ seconds, shared });
      if (web && webReady) {
        assert.equal(web.port, JSON.parse(json).webPort);
        serverOutput = output;
        output?.(Buffer.from('serving'));
        await web.listen(assert.fail);
      }
      if (nativeStarted) {
        const notify = nativeStarted;
        nativeStarted = undefined;
        await new Promise(resolve => { signal.onCancel(resolve); notify(); });
        signal.check();
      }
      return executeGuest(files.get(this.dir + '/exchange'), json);
    }
  } },
  './Inflate': {
    async inflateBytes(source, size, format) {
      const bytes = require('node:zlib').gunzipSync(Buffer.from(source));
      assert.equal(size, bytes.length);
      assert.equal(format, 'gzip');
      return Uint8Array.from(bytes).buffer;
    }
  },
  './FileBytes': {
    async readBounded(file, limit) { assert.ok(files.get(file).length <= limit); return Uint8Array.from(files.get(file)).buffer; },
    async writeBytes(file, bytes) { files.set(file, Buffer.from(bytes)); }
  },
  './ProjectFolderAccess': { ProjectFolderAccess: { supported: () => true } },
  './WorkspaceTools': { workspaceRelativePath: value => value }
};

const modules = new Map();
function load(file) {
  if (modules.has(file)) return modules.get(file);
  const exports = {};
  modules.set(file, exports);
  const { outputText } = ts.transpileModule(fs.readFileSync(file + '.ets', 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }
  });
  vm.runInNewContext(outputText, { exports, Observed: cls => cls, setTimeout, clearTimeout, require: id => {
    if (Object.hasOwn(platform, id)) return platform[id];
    if (!id.startsWith('.')) throw new Error('Unexpected platform dependency ' + id);
    return load(path.resolve(path.dirname(file), id));
  } }, { filename: file + '.ets' });
  return exports;
}

async function main() {
  const runtimeModule = path.join(root, 'services/LinuxRuntime');
  const { linuxRuntime, linuxMemoryError } = load(runtimeModule);
  assert.equal(linuxMemoryError(192, 2048), '');
  assert.equal(linuxMemoryError(2048, 2048), '');
  for (const amount of [0, 191, 192.5, 2049, NaN]) assert.ok(linuxMemoryError(amount, 2048));
  const { LinuxTools } = load(path.join(root, 'services/LinuxTools'));
  const { watchAgentWebLog } = load(path.join(root, 'services/LinuxAgentWeb'));
  const { LinuxWorkspace } = load(path.join(root, 'services/LinuxWorkspace'));
  const { ToolSet } = load(path.join(root, 'services/ToolSet'));
  const { RuleTools } = load(path.join(root, 'services/RuleTools'));
  const { Cancellation, RunCancelledError } = load(path.join(root, 'services/Cancellation'));
  const { findSettings } = load(path.join(root, 'model/SettingsSearch'));
  const loading = [];
  let brokenImage = true;
  const context = { cacheDir: '/cache', filesDir: '/entry/files', getApplicationContext: () => ({ filesDir: '/files' }), resourceManager: {
    async getRawFileContent(name) {
      assert.equal(name, 'linux/react-starter.tar.gz');
      return Uint8Array.from(require('node:zlib').gzipSync('starter-archive'));
    },
    getRawFdSync(name) {
      loading.push(name);
      if (brokenImage && name === 'linux/root-v13-mcp.qcow2') throw new Error('Image unavailable');
      const data = Buffer.from(name);
      files.set('hap/' + name, Buffer.concat([Buffer.from('zip'), data, Buffer.from('end')]));
      return { fd: 'hap/' + name, offset: 3, length: data.length };
    },
    closeRawFdSync() {}
  } };
  const workspace = {
    streamJobInput: async () => assert.fail('Disallowed file was read'),
    createJobOutputs: async () => assert.fail('Disallowed file was created')
  };
  const tools = new LinuxTools(context, workspace);
  const outputs = new Map();
  const exchangeWorkspace = {
    async streamJobInput(path, maximum, signal, copy) {
      const bytes = path === 'big' ? LARGE_FILE : Buffer.from('imported');
      assert.ok(bytes.length < maximum);
      files.set(7, bytes);
      try { await copy(7, bytes.length); } finally { files.delete(7); }
      return bytes.length;
    },
    async createJobOutputs(targets, signal, fill, commit) {
      for (const [i, path] of targets.entries()) {
        files.set('target', Buffer.alloc(0));
        await fill(i, 'target');
        outputs.set(path, files.get('target'));
      }
      await commit();
    }
  };
  const exchangeTools = new LinuxTools(context, exchangeWorkspace);
  const catalog = new ToolSet([tools]);
  const readOnly = new RuleTools(catalog, true);
  const call = args => ({ id: 'call', type: 'function', function: { name: 'run_linux',
    arguments: JSON.stringify({ language: 'shell', source: 'true', ...args }) } });
  const properties = () => Object.keys(catalog.definitions()[0].function.parameters.properties);

  assert.equal(catalog.definitions().length, 0);
  const fresh = new linuxRuntime.constructor();
  fresh.initialize(context);
  assert.equal(fresh.snapshot().settings.allowNetwork, true, 'New installs allow outbound connections');
  saved = JSON.stringify({ enabled: true, allowInput: true, allowOutput: true, timeoutSeconds: 120 });
  linuxRuntime.initialize(context);
  assert.equal(linuxRuntime.snapshot().settings.memoryMiB, 192);
  assert.equal(linuxRuntime.snapshot().settings.allowNetwork, true, 'Missing network preferences use the current default');
  assert.match(catalog.definitions()[0].function.description, /network access is enabled/);
  assert.equal(linuxRuntime.snapshot().settings.packageMirror, 'aliyun');
  await assert.rejects(linuxRuntime.save({packageMirror:'https://invalid.test'}), /配置无效/);
  await linuxRuntime.prewarmOnStartup(context);
  assert.equal(jobs.length, 0);
  assert.deepEqual(properties(), ['language', 'source', 'args', 'session', 'script', 'inputPath', 'inputPaths', 'projectFiles', 'outputPath', 'outputPaths']);
  assert.equal(readOnly.definitions().length, 0);
  await assert.rejects(readOnly.execute(call({}), new Cancellation()), { code: 'PERMISSION_DENIED' });
  assert.equal(findSettings('Linux Runtime', [], false)[0].route, 'sandbox-management');
  assert.equal(findSettings('沙盒管理', [], false)[0].route, 'sandbox-management');
  assert.equal(findSettings('镜像源', [], false)[0].route, 'sandbox-management');

  const settings = { enabled: true, allowInput: false, allowOutput: false, allowNetwork: false, packageMirror: 'tencent', timeoutSeconds: 30, startup: 'on-demand', memoryMiB: 256 };
  await linuxRuntime.save(settings);
  assert.deepEqual(JSON.parse(saved), settings);
  const optedOut = new linuxRuntime.constructor();
  optedOut.initialize(context);
  assert.equal(optedOut.snapshot().settings.allowNetwork, false, 'An explicit offline setting survives restart');
  assert.match(catalog.definitions()[0].function.description, /sandbox is offline/);
  assert.equal(boots.length, 0);
  assert.deepEqual(mirrors, [], 'Selecting a mirror while cold must not start Linux');
  assert.deepEqual(properties(), ['language', 'source', 'args', 'session']);
  await assert.rejects(catalog.execute(call({ inputPath: 'input' }), new Cancellation()), { code: 'PERMISSION_DENIED' });
  await assert.rejects(catalog.execute(call({ outputPath: 'output' }), new Cancellation()), { code: 'PERMISSION_DENIED' });
  assert.equal(jobs.length, 0);

  failFlush = true;
  await assert.rejects(linuxRuntime.save({ ...settings, enabled: false }), /flush failed/);
  failFlush = false;
  assert.deepEqual(JSON.parse(saved), settings);
  assert.equal(linuxRuntime.snapshot().settings.enabled, true);
  assert.equal(logged.at(-1)[2], 'settings_save_failed');

  await assert.rejects(linuxRuntime.warmUp(context), /Image unavailable/);
  assert.equal(linuxRuntime.snapshot().fault, '');
  assert.equal(linuxRuntime.snapshot().history[0].outcome, 'failed');
  assert.equal(boots.length, 0);
  brokenImage = false;
  let releaseBoot, enteredBoot;
  const bootEntered = new Promise(resolve => { enteredBoot = resolve; });
  beforeGuestReady = () => new Promise(resolve => { releaseBoot = resolve; enteredBoot(); });
  let observerBoot;
  const unsubscribe = linuxRuntime.subscribe(() => {
    unsubscribe();
    observerBoot = linuxRuntime.warmUp(context);
  });
  const boot = linuxRuntime.warmUp(context);
  await bootEntered;
  assert.deepEqual(links, [false], 'Offline policy takes effect before the first cont');
  assert.equal(observerBoot, boot, 'A synchronous listener joins the published boot');
  const toolSignal = new Cancellation(), viewSignal = new Cancellation();
  const toolWait = catalog.execute(call({}), toolSignal);
  const viewWait = linuxRuntime.runConsole(context, { ready: assert.fail }, viewSignal);
  toolSignal.cancel(); viewSignal.cancel();
  await Promise.all([assert.rejects(toolWait, RunCancelledError), assert.rejects(viewWait, RunCancelledError)]);
  assert.equal(requests.length, 0);
  assert.equal(linuxRuntime.snapshot().active, 'warm-up');
  assert.equal(linuxRuntime.snapshot().starting, true);
  const next = catalog.execute(call({}), new Cancellation());
  beforeGuestReady = undefined; releaseBoot();
  await Promise.all([boot, next]);
  assert.equal(boots.length, 1);
  assert.equal(requests.length, 1);
  assert.deepEqual(mirrors, ['tencent'], 'Activate the saved source before the first script');
  assert.equal(jobs.at(-1).shared, false, 'Default AI tasks cannot see or change the live shell');
  await assert.rejects(catalog.execute(call({ session: 'terminal' }), new Cancellation()), { code: 'PERMISSION_DENIED' });
  let allow = false, confirmed = 0;
  const handoff = new LinuxTools(context, workspace, undefined, {
    async request(title, details, cancellation, script) {
      confirmed++;
      assert.ok(details.endsWith('shell\npwd'));
      assert.equal(script.source, 'pwd');
      assert.equal(script.language, 'shell');
      assert.equal(script.parameters, undefined);
      if (!allow) throw Object.assign(new Error('denied'), { code: 'USER_DENIED' });
    }
  });
  const interactive = () => handoff.execute(call({ session: 'terminal', source: 'pwd' }), new Cancellation());
  await assert.rejects(interactive(), { code: 'USER_DENIED' });
  assert.equal(jobs.length, 1);
  allow = true;
  await interactive();
  assert.equal(confirmed, 2);
  assert.equal(jobs.at(-1).shared, true);
  await assert.rejects(handoff.execute(call({ session: 'terminal', inputPath: 'a' }), new Cancellation()), { code: 'INVALID_ARGUMENTS' });
  assert.equal(confirmed, 2);
  assert.ok(await linuxRuntime.selfTest(context) >= 0);
  assert.equal(linuxRuntime.snapshot().starting, false);
  assert.equal(jobs.at(-1).shared, false);
  assert.equal(requests.at(-1).projectBytes, undefined);
  assert.equal(requests.at(-1).mountBytes, undefined);
  assert.equal(boots[0].memoryMiB, 256);
  assert.equal(boots[0].bootHeader, '00000000');
  assert.equal(linuxRuntime.snapshot().history[0].kind, 'tool');
  assert.deepEqual(Array.from(linuxRuntime.snapshot().history.slice(0, 3), item => item.task.kind),
    ['self-test', 'terminal', 'script']);
  assert.equal(linuxRuntime.snapshot().history[3].kind, 'warm-up');
  await linuxRuntime.save({ timeoutSeconds: 60 });
  await catalog.execute(call({}), new Cancellation());
  assert.equal(jobs.at(-1).seconds, 60);
  const phases = linuxRuntime.snapshot().history[0].task.metrics;
  for (const key of ['queueMs', 'bootMs', 'prepareMs', 'executeMs', 'publishMs', 'cleanupMs']) {
    assert.ok(Number.isInteger(phases[key]) && phases[key] >= 0, key);
  }
  assert.equal(phases.guestRunMs, 9);
  assert.equal(logged.at(-1)[3].guestSetupMs, 4);
  assert.ok(!('guestRunMs' in JSON.parse(await catalog.execute(call({}), new Cancellation()))));
  const io = platform['@kit.CoreFileKit'].fileIo;
  const originalOpen = io.open;
  try {
    io.open = async (file, mode) => {
      assert.ok(!file.endsWith('/exchange') && !file.endsWith('/workspace'), 'No disk access for small control messages');
      return originalOpen(file, mode);
    };
    await catalog.execute(call({}), new Cancellation());
    assert.equal(linuxRuntime.snapshot().history[0].task.metrics.diskExchange, false);
    await interactive();
    await linuxRuntime.selfTest(context);
  } finally { io.open = originalOpen; }
  {
    const { copyLinuxBytes } = load(path.join(root, 'services/LinuxExchange'));
    const read = io.read, write = io.write, chunks = new Set();
    const payload = Buffer.alloc(5 * MIB + 42);
    for (let n = 0; n < payload.length; n += MIB) payload.fill(10 + n / MIB, n, Math.min(n + MIB, payload.length));
    files.set('copy-from', payload);
    files.set('copy-to', Buffer.alloc(payload.length));
    try {
      io.read = async (file, buffer, options) => {
        chunks.add(buffer);
        return read(file, buffer, options);
      };
      await copyLinuxBytes('copy-from', 'copy-to', 0, 0, payload.length, new Cancellation());
      assert.equal(chunks.size, 2, 'All full chunks share one buffer, the tail uses a second');
      assert.ok(files.get('copy-to').equals(payload));
      files.get('copy-to').fill(0);
      io.read = async (file, buffer, {offset}) => files.get(file).copy(Buffer.from(buffer), 0, offset,
        offset + Math.min(buffer.byteLength, 786432));
      io.write = (file, buffer, options) => write(file, buffer.slice(0, 819200), options);
      await copyLinuxBytes('copy-from', 'copy-to', 0, 0, payload.length, new Cancellation());
      assert.ok(files.get('copy-to').equals(payload), 'Short reads and writes cannot reuse stale bytes');
      await assert.rejects(copyLinuxBytes('copy-from', 'copy-to', payload.length - 1, 0, 2, new Cancellation()),
        /Incomplete Linux receipt/);
      const stopCopy = new Cancellation();
      io.read = async (...args) => { stopCopy.cancel(); return read(...args); };
      io.write = assert.fail;
      await assert.rejects(copyLinuxBytes('copy-from', 'copy-to', 0, 0, MIB, stopCopy), RunCancelledError);
    } finally {
      io.read = read; io.write = write;
      files.delete('copy-from'); files.delete('copy-to');
    }
  }
  const customMemory = 768;
  await linuxRuntime.save({ memoryMiB: customMemory });
  for (const bad of [191, 192.25, 2049]) {
    await assert.rejects(linuxRuntime.save({ memoryMiB: bad }), /192.*2048/);
  }
  await linuxRuntime.warmUp(context);
  assert.equal(linuxRuntime.snapshot().memoryInUse, 256);
  assert.equal(boots.length, 1);
  assert.deepEqual(loading, ['linux/kernel', 'linux/root-v13-mcp.qcow2', 'linux/root-v13-mcp.qcow2']);
  const image = '/cache/tinybot-linux-assets-v13-mcp/root-v13-mcp.qcow2';
  assert.equal(files.get(image).toString(), 'linux/root-v13-mcp.qcow2');

  const shellStarted = new Promise(resolve => { nativeStarted = resolve; });
  const handoffJob = interactive();
  await shellStarted;
  assert.equal(linuxRuntime.snapshot().terminalInUse, true);
  await linuxRuntime.input('\x1b[12;7R');
  await assert.rejects(linuxRuntime.input('command'), { code: 'BUSY' });
  await assert.rejects(linuxRuntime.input('\x1b[12;7Rcommand'), { code: 'BUSY' });
  assert.deepEqual(terminalInput, ['\x1b[12;7R']);
  await linuxRuntime.input('\x03');
  await assert.rejects(handoffJob, RunCancelledError);
  assert.equal(linuxRuntime.snapshot().terminalInUse, false);

  const started = new Promise(resolve => { nativeStarted = resolve; });
  const parent = new Cancellation();
  const pending = catalog.execute(call({}), parent);
  await started;
  assert.equal(linuxRuntime.snapshot().active, 'tool');
  const runningId = linuxRuntime.snapshot().running.id;
  const queuedA = catalog.execute(call({ source: 'queue-a' }), new Cancellation());
  const skipped = catalog.execute(call({ source: 'skip' }), new Cancellation());
  const queuedB = catalog.execute(call({ source: 'queue-b' }), new Cancellation());
  assert.equal(linuxRuntime.snapshot().queued.length, 3);
  linuxRuntime.stop(linuxRuntime.snapshot().queued[1].id);
  await assert.rejects(skipped, RunCancelledError);
  await assert.rejects(interactive(), { code: 'BUSY' });
  assert.equal(linuxRuntime.snapshot().running.id, runningId);
  assert.equal(linuxRuntime.snapshot().queued.length, 2);
  await assert.rejects(linuxRuntime.save(settings), /current sandbox operation|当前沙盒操作/);
  linuxRuntime.stop();
  assert.equal(linuxRuntime.snapshot().stopping, true);
  await assert.rejects(pending, RunCancelledError);
  assert.equal(parent.cancelled, false);
  linuxRuntime.stop(runningId);
  await Promise.all([queuedA, queuedB]);
  assert.deepEqual(requests.slice(-2).map(req => req.source), ['queue-a', 'queue-b']);
  assert.equal(linuxRuntime.snapshot().queued.length, 0);
  assert.equal(linuxRuntime.snapshot().history[2].outcome, 'cancelled');
  assert.equal(linuxRuntime.snapshot().active, undefined);
  assert.equal(Array.from(directories).filter(dir => dir.startsWith('/cache/linux-')).length, 0);

  directories.add('/files/workspace');
  directories.add('/files/workspace/project-1');
  const scope = { id: 'project-1', project: true };
  const scoped = new LinuxWorkspace(context, scope);
  const install = (name, previous = '', signal = new Cancellation()) =>
    linuxRuntime.installPackages(context, scope, {npm:[name],pip:['humanize==4.12.3']}, previous, signal, () => {});
  const projectTools = new LinuxTools(context, workspace, scope);
  const projectRun = source => projectTools.execute(call({ source, session: 'workspace' }), new Cancellation());
  await linuxRuntime.editWorkspace(() => scoped.setPersistent(true));
  await linuxRuntime.editWorkspace(() => scoped.addMount('file:///outside'));
  for (let index = 0; index < 9; index++) {
    await linuxRuntime.editWorkspace(() => scoped.addMount('file:///folder-' + index));
  }
  assert.equal((await scoped.info()).mounts.length, 10);
  const legacyPath = '/files/workspace/project-1/.tinybot-linux-project.json';
  files.set(legacyPath, Buffer.from(JSON.stringify([{ path: 'legacy.txt', data: 'b2xk' }])));
  await projectRun('true');
  assert.equal(requests.at(-1).project, undefined, 'transfer switch suppresses persistent files');
  assert.equal(requests.at(-1).mounts, undefined, 'transfer switch suppresses mount reads');
  await linuxRuntime.save({ allowInput: true, allowOutput: true });
  const { LinuxActions, actionResult, linuxActionDefaults } = load(path.join(root, 'services/LinuxActions'));
  const { linuxParameters, actionFields, parseActionFields } = load(path.join(root, 'model/LinuxAction'));
  let writable = true;
  const actions = new LinuxActions(context, scope, () => writable);
  const actionJob = { language: 'python', source: 'print(1)', args: { name: 'jay', n: 1, active: false } };
  assert.equal(linuxActionDefaults(actionJob),actionJob.args);
  assert.throws(() => linuxActionDefaults({ ...actionJob, outputPaths:['receipt.txt'] }));
  assert.throws(() => linuxActionDefaults({ ...actionJob, args:{list:[1]} }));
  for (const value of [[], null, { a: [] }, { b: {} }, { c: 1e999 }, { prototype: true }, { constructor: true },
    { 'a b': 1 }, { n: 'x'.repeat(4097) }, Object.fromEntries(Array.from({length: 17}, (_, i) => ['n'+i, i]))]) {
    assert.throws(() => linuxParameters(value));
  }
  await assert.rejects(actions.save('A', { ...actionJob, inputPath: 'foo' }, false));
  await assert.rejects(actions.save('A', { ...actionJob, session: 'terminal' }, true));
  const fixed = await actions.save('Test', actionJob, false);
  const form = actionFields(fixed);
  assert.equal(form.n, '1');
  assert.equal(parseActionFields(fixed, { ...form, n: '42' }).n, 42);
  assert.equal(parseActionFields(fixed, { ...form, active: 'true' }).active, true);
  assert.throws(() => parseActionFields(fixed, { ...form, n: ' ' }));
  await assert.rejects(actions.save('Test', actionJob, true));
  assert.equal((await new LinuxActions(context, scope, () => true).list())[0].id, fixed.id);
  const other = new LinuxActions(context, { id: 'other', project: false }, () => true);
  await assert.rejects(other.get(fixed.id, false), { code: 'PERMISSION_DENIED' });
  await assert.rejects(actions.run(fixed.id, {}, new Cancellation(), true), { code: 'PERMISSION_DENIED' });
  await assert.rejects(actions.run(fixed.id, { n: '1' }, new Cancellation(), false));
  await assert.rejects(actions.run(fixed.id, { injected: 1 }, new Cancellation(), false));
  writable = false;
  await assert.rejects(actions.run(fixed.id, {}, new Cancellation(), false), { code: 'PERMISSION_DENIED' });
  await assert.rejects(actions.remove(fixed.id), { code: 'PERMISSION_DENIED' });
  writable = true;
  await actions.run(fixed.id, { n: 5 }, new Cancellation(), false);
  assert.equal(linuxRuntime.snapshot().history[0].task.kind,'action');
  assert.equal(requests.at(-1).project, undefined);
  assert.equal(requests.at(-1).mounts, undefined);
  assert.deepEqual(requests.at(-1).args, { name: 'jay', n: 5, active: false });
  const runsBeforeRevokeAction = jobs.length;
  await assert.rejects(actions.run(fixed.id, {}, new Cancellation(), false, async item => actions.remove(item.id)),
    { code: 'PERMISSION_DENIED' });
  const replacement = await actions.save('Test', actionJob, true);
  assert.notEqual(replacement.id, fixed.id);
  await assert.rejects(actions.get(fixed.id, false), { code: 'PERMISSION_DENIED' });
  assert.equal(jobs.length, runsBeforeRevokeAction);
  await actions.run(replacement.id, {}, new Cancellation(), true);
  let reviewed = 0;
  const named = new LinuxTools(context, workspace, scope, undefined, undefined, async (id, args, signal, callId) =>
    JSON.stringify(await actions.run(id, args, signal, false, async () => { reviewed++; }, callId)));
  const namedCall = extra => call({ language: undefined, source: undefined, action: replacement.id, ...extra });
  await named.execute(namedCall({ args: { n: 42 } }), new Cancellation());
  assert.equal(reviewed, 1);
  assert.equal(requests.at(-1).args.n, 42);
  for (const extra of [{ source: 'true' }, { script: 'other.sh' }, { session: 'terminal' }, { inputPath: 'file' }]) {
    await assert.rejects(named.execute(namedCall(extra), new Cancellation()), { code: 'INVALID_ARGUMENTS' });
  }
  assert.equal(reviewed, 1);
  assert.equal(actionResult({ stdout: '{"value":3}', truncated: false }).value, 3);
  for (const bad of [{ stdout: 'null' }, { stdout: '[]' }, { stdout: 'text' }, { stdout: '{}', truncated: true }]) {
    assert.throws(() => actionResult(bad));
  }
  const blocked = new Promise(resolve => { nativeStarted = resolve; });
  const active = catalog.execute(call({}), new Cancellation());
  await blocked;
  const beforeRevocation = jobs.length;
  const scheduled = actions.run(replacement.id, {}, new Cancellation(), true);
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(linuxRuntime.snapshot().queued.length, 1);
  await actions.remove(replacement.id);
  linuxRuntime.stop();
  await assert.rejects(active, RunCancelledError);
  await assert.rejects(scheduled, { code: 'PERMISSION_DENIED' });
  assert.equal(jobs.length, beforeRevocation, 'A removed action cannot start after leaving the queue');
  assert.equal((await actions.list()).length, 0);
  {
    const io = platform['@kit.CoreFileKit'].fileIo, { fsync, truncate, close } = io;
    const primary = Error('exchange flush failed');
    let resets = 0, closes = 0;
    try {
      io.fsync = async fd => { if (fd.endsWith('/exchange')) throw primary; return fsync(fd); };
      io.truncate = async (fd, length) => {
        if (fd.endsWith('/exchange')) { resets++; throw Error('exchange reset failed'); }
        return truncate(fd, length);
      };
      io.close = async file => {
        if (file.fd.endsWith('/exchange')) { closes++; throw Error('exchange close failed'); }
        return close(file);
      };
      await assert.rejects(exchangeTools.execute(call({ inputPath: 'in' }), new Cancellation()), error => error === primary);
      assert.equal(resets, 1);
      assert.equal(closes, 1);
    } finally { io.fsync = fsync; io.truncate = truncate; io.close = close; }
  }
  const scratchDisk = files.get(boots[0].dir + '/workspace');
  await exchangeTools.execute(call({ inputPath: 'in', outputPath: 'out' }), new Cancellation());
  assert.ok(scratchDisk);
  assert.equal(files.get(boots[0].dir + '/workspace'), scratchDisk, 'The host never truncates the mounted guest volume');
  assert.equal(requests.at(-1).data[0].toString(), 'imported');
  assert.equal(requests.at(-1).inputs[0].path, 'input');
  assert.equal(outputs.get('out').toString(), 'exported');
  const multiple = JSON.parse(await exchangeTools.execute(call({ inputPaths: ['big', 'small'],
    outputPaths: ['archive/data.csv', 'notes.txt', 'empty'] }), new Cancellation()));
  assert.deepEqual(requests.at(-1).inputs.map(item => item.path), ['inputs/big', 'inputs/small']);
  assert.deepEqual(requests.at(-1).outputs, ['outputs/archive/data.csv', 'outputs/notes.txt', 'outputs/empty']);
  assert.deepEqual(multiple.outputs.map(item => item.bytes), [LARGE_FILE.length, 8, 0]);
  assert.ok(outputs.get('archive/data.csv').equals(LARGE_FILE));
  assert.equal(outputs.get('notes.txt').toString(), 'imported');
  assert.equal(outputs.get('empty').length, 0);
  for (const args of [{ inputPath: 'x', inputPaths: ['y'] }, { outputPaths: ['a', 'a'] },
    { inputPath: 'x', outputPath: 'x' }, { inputPath: 'x', outputPaths: ['x/y'] }, { inputPaths: ['x/y'], outputPath: 'x' },
    { outputPaths: ['a', 'a/b'] }, { inputPaths: [] }, { outputPaths: ['valid', 1] }, { inputPaths: 'bad' },
    { outputPaths: Array.from({ length: 25 }, (_, i) => String(i)) }]) {
    await assert.rejects(exchangeTools.execute(call(args), new Cancellation()), { code: 'INVALID_ARGUMENTS' });
  }
  await assert.rejects(exchangeTools.execute(call({ source: 'bad-size', outputPaths: ['bad'] }), new Cancellation()),
    { code: 'INVALID_RESPONSE' });
  assert.equal(outputs.has('bad'), false);
  assert.equal(jobs.at(-1).shared, false);
  const packing = new Promise(resolve => { packingStarted = resolve; });
  const snapshotPending = projectRun('true');
  await packing;
  linuxRuntime.stop();
  await assert.rejects(snapshotPending, RunCancelledError);
  await projectRun('true');
  assert.deepEqual(requests.at(-1).project, [{ name: 'legacy.txt', dataSize: 3 }]);
  assert.equal(files.has(legacyPath), false);
  assert.equal(requests.at(-1).mounts.length, 311);
  assert.deepEqual(requests.at(-1).mounts[1], { name: 'outside/large.bin', dataSize: LARGE_FILE.length });
  assert.equal(boots.at(-1).memoryMiB, 256);
  await assert.rejects(projectRun('fail'), { code: 'EXECUTION_FAILED' });
  await assert.rejects(projectTools.execute(call({ source: 'new-value', outputPath: 'blocked' }), new Cancellation()), /Disallowed file was created/);
  await projectRun('true');
  assert.deepEqual(requests.at(-1).project, [{ name: 'nested', dataSize: 0 }, { name: 'nested/result', dataSize: LARGE_FILE.length }]);
  const archive = legacyPath.replace('.json', '.tree');
  const original = files.get(archive);
  const baseKey = requests.at(-1).projectKey;
  assert.ok(baseKey && !baseKey.includes(scope.id));
  assert.equal(linuxRuntime.snapshot().history[0].task.metrics.projectCacheHit, false);
  await projectRun('true');
  assert.equal(files.get(archive), original, 'Read-only work must not republish the project');
  assert.equal(requests.at(-1).projectBytes, undefined);
  assert.equal(requests.at(-1).projectKey, baseKey);
  assert.equal(requests.at(-1).mounts.length, 311, 'Mounted folders are always resnapshotted');
  const cached = linuxRuntime.snapshot().history[0].task.metrics;
  assert.equal(cached.projectReadBytes, 0);
  assert.equal(cached.projectWriteBytes, 0);
  assert.equal(cached.projectCacheHit, true);
  const projectFiles = new LinuxTools(context, exchangeWorkspace, scope);
  await projectFiles.execute(call({ inputPath: 'in', outputPath: 'cached' }), new Cancellation());
  assert.equal(requests.at(-1).projectBytes, undefined);
  assert.equal(requests.at(-1).data[0].toString(), 'imported');
  assert.equal(outputs.get('cached').toString(), 'exported');
  assert.equal(files.get(archive), original);
  await assert.rejects(projectRun('contradictory'), { code: 'INVALID_RESPONSE' });
  assert.equal(files.get(archive), original);
  await projectRun('true');
  assert.equal(requests.at(-1).projectBytes, original.length);
  assert.notEqual(requests.at(-1).projectKey, baseKey);
  const dispatched = new Promise(resolve => { nativeStarted = resolve; });
  const interrupted = projectRun('true');
  await dispatched;
  linuxRuntime.stop();
  await assert.rejects(interrupted, RunCancelledError);
  await projectRun('true');
  assert.equal(requests.at(-1).projectBytes, original.length, 'Cancel invalidates the old binding');
  const newBase = requests.at(-1).projectKey;
  files.set(archive, Buffer.from(original)); // Same size and mtime, different inode.
  await projectRun('true');
  assert.notEqual(requests.at(-1).projectKey, newBase);
  assert.equal(requests.at(-1).projectBytes, original.length);
  await projectFiles.execute(call({ source: 'new-value', outputPath: 'changed' }), new Cancellation());
  assert.equal(outputs.get('changed').toString(), 'exported');
  assert.equal(requests.at(-1).projectBytes, undefined, 'A warm job can become a writer');
  assert.equal(linuxRuntime.snapshot().history[0].task.metrics.projectWriteBytes, files.get(archive).length);
  await projectRun('true');
  assert.deepEqual(requests.at(-1).project, [{ name: 'discarded', dataSize: 3 }]);
  await assert.rejects(projectRun('fail'), { code: 'EXECUTION_FAILED' });
  await projectRun('true');
  assert.deepEqual(requests.at(-1).project, [{ name: 'discarded', dataSize: 3 }]);
  assert.equal((await new LinuxWorkspace(context, { id: 'other', project: true }).info()).persistent, false);
  const { mounts } = await scoped.info();
  grants.delete(mounts[0].uri);
  const runsBeforeRevoke = jobs.length;
  await assert.rejects(projectRun('true'), /expired|授权已失效/);
  assert.equal(jobs.length, runsBeforeRevoke);
  for (const mount of mounts) { await linuxRuntime.editWorkspace(() => scoped.removeMount(mount.id)); }
  const second = { id: 'project-2', project: true };
  directories.add('/files/workspace/project-2');
  await linuxRuntime.editWorkspace(() => new LinuxWorkspace(context, second).setPersistent(true));
  files.set(archive.replace('project-1', second.id), files.get(archive)); // Same inode, distinct scope.
  await projectRun('true');
  await projectRun('true');
  const firstKey = requests.at(-1).projectKey;
  await new LinuxTools(context, workspace, second).execute(call({}), new Cancellation());
  assert.notEqual(requests.at(-1).projectKey, firstKey);
  assert.equal(requests.at(-1).projectBytes, files.get(archive).length);
  await projectRun('true');
  assert.equal(requests.at(-1).projectBytes, files.get(archive).length);
  await linuxRuntime.editWorkspace(() => scoped.clearProject());
  await projectRun('true');
  assert.equal(requests.at(-1).mounts, undefined);
  assert.deepEqual(requests.at(-1).project, []);

  assert.equal(boots[0].network, false);
  assert.deepEqual(links, [false], 'Offline boot disconnects the link before the guest can run');
  await assert.rejects(install('react'), /网络|联网|network/);
  const starter = {npm:['react@19.3.1','react-dom@19.3.1'],pip:[]};
  const apply = (packages, previous = '') =>
    linuxRuntime.installPackages(context,scope,packages,previous,new Cancellation(),()=>{});
  const beforeStarter = requests.length;
  await assert.rejects(apply(starter,'stale'), /更改|changed/);
  await apply(starter);
  const installedStarter = await scoped.packages();
  assert.deepEqual([...installedStarter.npm],starter.npm);
  assert.equal(installedStarter.bytes,Buffer.byteLength('starter-archive'));
  assert.equal(requests.length,beforeStarter,'Offline starter can publish directly without booting a guest');
  await linuxRuntime.editWorkspace(() => scoped.clearPackages(installedStarter.key));
  await linuxRuntime.save({ startup: 'prewarm', allowNetwork: true });
  assert.equal(linuxRuntime.snapshot().networkInUse, true, 'Enabling networking after offline boot does not require a restart');
  assert.match(catalog.definitions()[0].function.description, /network access is enabled/);
  assert.deepEqual(links.splice(0), [false, true]);
  const scriptCall = args => call({ language: undefined, source: undefined, ...args });
  await linuxRuntime.save({allowOutput:false});
  await assert.rejects(install('react'), /权限|export/);
  await linuxRuntime.save({allowOutput:true});
  const python = {npm:[],pip:['humanize==4.12.3']};
  await apply(python);
  const firstPython = await scoped.packages();
  await apply({npm:[],pip:python.pip.concat('jinja2==3.1.6')},firstPython.key);
  assert.equal(requests.at(-1).args.pipMode,'update');
  assert.equal(requests.at(-1).data[0].toString(),'exported');
  const extendedPython = await scoped.packages();
  await linuxRuntime.save({allowNetwork:false});
  await apply(python,extendedPython.key);
  assert.equal(requests.at(-1).args.pipMode,'prune');
  assert.equal(requests.at(-1).data[0].toString(),'exported');
  const installedPython = await scoped.packages();
  await apply({npm:starter.npm,pip:python.pip},installedPython.key);
  await linuxRuntime.save({allowNetwork:true});
  assert.deepEqual(links.splice(0),[false,true],'Removing pip packages and adding bundled React needed no networking');
  assert.equal(requests.at(-1).args.keep,'pip');
  assert.equal(requests.at(-1).args.npmMode,'bundled');
  assert.deepEqual(requests.at(-1).inputs.map(file => file.path),['input','inputs/react.tar']);
  assert.deepEqual(requests.at(-1).data.map(data => data.toString()),['exported','starter-archive']);
  const combined = await scoped.packages();
  assert.deepEqual([...combined.pip],python.pip);
  assert.deepEqual([...combined.npm],starter.npm);
  await linuxRuntime.editWorkspace(() => scoped.clearPackages(combined.key));
  await install('react');
  assert.equal(jobs.at(-1).seconds,1200);
  assert.deepEqual(requests.at(-1).outputs, ['output']);
  for (const key of ['projectKey','projectBytes','packages','packageKey','inputs','mountBytes']) {
    assert.equal(requests.at(-1)[key], undefined, 'Installer must not receive ' + key);
  }
  const library = await scoped.packages();
  assert.equal(library.npm[0],'react@1.2.3');
  assert.equal(library.bytes,8);
  assert.equal((await new LinuxWorkspace(context, second).packages()), undefined);
  await assert.rejects(install('mismatch',library.key), /一致|match/);
  assert.equal(requests.at(-1).args.keep, 'pip');
  assert.equal(requests.at(-1).data[0].toString(),'exported');
  assert.equal(requests.at(-1).packageKey,undefined,'Retained packages never execute as part of installation');
  await assert.rejects(install('corrupt',library.key), /空间|space/);
  await assert.rejects(install('failure',library.key), {code:'EXECUTION_FAILED'});
  await assert.rejects(install('react','stale'), /更改|changed/);
  await assert.rejects(scoped.clearPackages('stale'), /更改|changed/);
  const stopping = new Cancellation();
  const installing = new Promise(resolve => { nativeStarted = resolve; });
  const cancelled = install('vue',library.key,stopping);
  await installing;
  assert.equal(linuxRuntime.snapshot().running.kind,'packages');
  stopping.cancel();
  await assert.rejects(cancelled, RunCancelledError);
  assert.equal((await scoped.packages()).key, library.key);
  const packageTools = new LinuxTools(context,exchangeWorkspace,scope);
  await assert.rejects(packageTools.execute(call({language:'javascript',source:'import-error'}),new Cancellation()),/invalid Linux package/);
  await assert.rejects(packageTools.execute(call({language:'javascript',source:'fail',inputPath:'hello.txt'}),new Cancellation()),
    {code:'EXECUTION_FAILED'});
  assert.equal(requests.at(-1).packageKey,library.key);
  assert.equal(requests.at(-1).packages.toString(),'exported', 'Setup errors must not mark the package tree warm');
  assert.equal(requests.at(-1).data[0].toString(),'imported');
  await projectRun('true');
  assert.equal(requests.at(-1).packageBytes,undefined,'A script error does not invalidate the package base');
  assert.equal(linuxRuntime.snapshot().history[0].task.metrics.packageCacheHit, true);
  assert.equal(linuxRuntime.snapshot().history[0].task.metrics.packageReadBytes, 0);
  assert.equal(requests.at(-1).packageKey,library.key);
  const stdioArgs = { config: { command: 'fixture', env: { KEY: 'not-for-logs' } }, method: 'tools/list' };
  assert.deepEqual(JSON.parse(JSON.stringify(await linuxRuntime.runMcp(context, stdioArgs, new Cancellation(), scope, 'server', 'alias'))), {result:[]});
  const stdio = requests.at(-1);
  assert.equal(stdio.packageKey, library.key);
  assert.equal(stdio.project, undefined);
  assert.equal(stdio.mounts, undefined);
  assert.equal(stdio.inputs, undefined);
  assert.equal(stdio.outputs, undefined);
  assert.equal(stdio.mcpId, 'server');
  assert.deepEqual(JSON.parse(stdio.mcpScope), [scope.id, scope.threadId ?? null, 'alias']);
  assert.deepEqual(stdio.args, stdioArgs);
  assert.equal(stdio.source, '');
  assert.doesNotMatch(stdio.source, /not-for-logs/);
  assert.doesNotMatch(JSON.stringify([logged, linuxRuntime.snapshot()]), /not-for-logs/);
  await assert.rejects(linuxRuntime.runMcp(context, { tooLong: 'x'.repeat(16384) }, new Cancellation(), scope, 'server', 'alias'),
    { code: 'LIMIT_EXCEEDED' });
  const ahead = linuxRuntime.runAction(context,{language:'python',source:'ok'},new Cancellation(),scope);
  const queued = linuxRuntime.runMcp(context, stdioArgs, new Cancellation(), scope, 'server', 'alias');
  linuxRuntime.closeMcp('server');
  await Promise.all([ahead, assert.rejects(queued, RunCancelledError)]);
  assert.equal(requests.filter(request => request.mcpId === 'server').length, 1, 'Revoked requests must never start a retired configuration');
  await linuxRuntime.runAction(context,{language:'python',source:'ok'},new Cancellation(),scope);
  assert.equal(requests.at(-2).mcpClose, 'server');
  assert.equal(requests.at(-1).packageKey,undefined);
  await linuxRuntime.runTool(context,{language:'shell',session:'terminal',source:'ok'},workspace,new Cancellation(),scope);
  assert.equal(requests.at(-1).packageKey,undefined);
  await linuxRuntime.save({allowInput:false});
  await projectRun('true');
  assert.equal(requests.at(-1).packageKey,undefined);
  await linuxRuntime.save({allowInput:true});
  const manual = {call:call({language:'tsx',source:'offline'})};
  const record = await packageTools.runScript(manual,new Cancellation());
  assert.equal(manual.previewContent,'exported');
  assert.ok(!record.includes('exported'),'HTML must not be part of the receipt');
  assert.equal(requests.at(-1).projectKey,undefined);
  assert.deepEqual(requests.at(-1).outputs,['output']);
  await assert.rejects(packageTools.runScript({call:call({language:'tsx',source:'large'})},new Cancellation()),/2 MiB/);
  await packageTools.execute(call({language:'tsx',source:'check'}),new Cancellation());
  assert.equal(requests.at(-1).outputs,undefined,'Model runs never publish an interactive preview');
  await packageTools.execute(call({language:'tsx',source:'export',outputPath:'app.html'}),new Cancellation());
  assert.equal(outputs.get('app.html').toString(),'exported');
  const sourceFiles = { ...workspace, async list(path) { return {path,entries:[],truncated:false}; }, async readJobInput(path, maximum) {
    assert.equal(maximum, 4 * 32768);
    if (path === 'bad.py') return Buffer.from([0xff]);
    if (path === 'huge.py') return Buffer.alloc(32769, 0x61);
    if (path === 'script.js' || path === 'script.tsx') return Buffer.from('console.log(42)');
    assert.equal(path, 'scripts/sample.py');
    return Buffer.from('print(42)');
  } };
  const scripts = new LinuxTools(context, sourceFiles);
  const scriptJob = { script: 'scripts/sample.py', args: { quote: "a' $HOME", nested: [true, 42] } };
  await scripts.execute(scriptCall(scriptJob), new Cancellation());
  assert.equal(requests.at(-1).language, 'python');
  assert.equal(requests.at(-1).source, 'print(42)');
  assert.deepEqual(requests.at(-1).args, scriptJob.args);
  assert.equal(requests.at(-1).entry,scriptJob.script);
  assert.equal(requests.at(-1).projectFiles,true);
  const projectPages = [];
  let assets = ['logo.svg'];
  const folder = { ...exchangeWorkspace,
    async readJobInput() { return Buffer.from('console.log(42)'); },
    async list(dir,signal,offset) {
      signal.check();
      projectPages.push([dir,offset]);
      const file = name => ({kind:'file',name});
      const directory = name => ({kind:'directory',name});
      if (dir === 'site/public') return { entries:assets.map(file) };
      assert.equal(dir,'site');
      if (offset) return { entries:[directory('public'),file('app.tsx')] };
      return {entries:[file('server.mjs'),file('.env'),file('server.key'),directory('.git'),
        directory('node_modules'),directory('venv'),{name:'escape',kind:'symlink'}],nextOffset:6};
    }
  };
  const folderTools = new LinuxTools(context,folder);
  const app = {script:'site/server.mjs'};
  const runFolder = args => folderTools.execute(scriptCall(args),new Cancellation());
  const inputNames = () => (requests.at(-1).inputs || []).map(item => item.path);
  await runFolder(app);
  assert.deepEqual(inputNames(),['inputs/site/app.tsx','inputs/site/public/logo.svg']);
  assert.deepEqual(projectPages.splice(0),[['site',0],['site',6],['site/public',0]]);
  assets = ['new.txt'];
  await folderTools.runScript({call:call({language:'javascript',source:'unsaved',projectFiles:true})},
    new Cancellation(),undefined,app.script);
  assert.deepEqual(inputNames(),['inputs/site/app.tsx','inputs/site/public/new.txt']);
  assert.equal(requests.at(-1).source,'unsaved');
  await runFolder({...app,projectFiles:true,inputPaths:['site/app.tsx','outside.csv']});
  assert.deepEqual(inputNames(),['inputs/site/app.tsx','inputs/outside.csv','inputs/site/public/new.txt']);
  projectPages.length=0;
  for (const args of [{...app,projectFiles:false},{script:'main.py'},{script:'attachments/main.py'},
    {script:'.hidden/main.py'},{...app,inputPaths:['outside.csv']},{...app,inputPath:'single.csv'}]) {
    await runFolder(args);
    assert.equal(requests.at(-1).projectFiles,undefined);
  }
  assert.equal(projectPages.length,0);
  assert.deepEqual(inputNames(),['input']);
  for (const args of [{script:'main.py',projectFiles:true},{...app,projectFiles:'true'},
    {source:'date',language:'shell',projectFiles:true},{...app,projectFiles:true,inputPath:'single.csv'}]) {
    await assert.rejects(runFolder(args),{code:'INVALID_ARGUMENTS'});
  }
  assets = Array.from({length:300},(_,i)=>'示例'+i+'.txt');
  await runFolder(app);
  assert.deepEqual(inputNames(),['inputs/site/app.tsx',...assets.map(name=>'inputs/site/public/'+name)]);
  assert.ok(requests.at(-1).data.every(bytes=>bytes.toString()==='imported'));
  await runFolder({...app,inputPaths:assets});
  assert.deepEqual(inputNames(),assets.map(name=>'inputs/'+name));
  assets=['index.html'];
  for (const [script,language] of [['script.js','javascript'],['script.tsx','tsx']]) {
    await scripts.execute(scriptCall({script}),new Cancellation());
    assert.equal(requests.at(-1).language,language);
    assert.equal(requests.at(-1).entry,script);
  }
  await packageTools.runScript({call:call({language:'tsx',source:'example',inputPaths:['src/site.css']})},
    new Cancellation(),undefined,'src/main.tsx');
  assert.equal(requests.at(-1).entry,'src/main.tsx');
  assert.deepEqual(requests.at(-1).inputs,[{path:'inputs/src/site.css',bytes:8}]);
  await assert.rejects(packageTools.runScript({call:call({language:'tsx',source:'example',inputPaths:['src/main.tsx']})},
    new Cancellation(),undefined,'src/main.tsx'),/入口|entry/);
  const beforeInvalid = jobs.length;
  for (const args of [{ script: 'bad.py' }, { script: 'huge.py' }, { script: 'script.rb' }, { ...scriptJob, language: 'shell' },
    { ...scriptJob, source: 'true' }, { ...scriptJob, args: null }, { ...scriptJob, args: [] }, { ...scriptJob, session: 'terminal' },
    { source:'x',language:'tsx',session:'terminal' }, { source:'x',language:'tsx',outputPaths:['a.html'] },
    { source:'x',language:'tsx',outputPath:'main.js' }, { source:'x',language:'tsx',preview:true }, {source:'x',language:'shell',packageKey:'forged'},
    { ...scriptJob, args: { a: '猫'.repeat(6000) } }, { source: 'true', language: 'shell', session: 'terminal', args: {} }]) {
    await assert.rejects(scripts.execute(scriptCall(args), new Cancellation()), { code: 'INVALID_ARGUMENTS' });
  }
  await linuxRuntime.save({ allowInput: false });
  await assert.rejects(scripts.execute(scriptCall(scriptJob), new Cancellation()), { code: 'PERMISSION_DENIED' });
  await linuxRuntime.save({ allowInput: true });
  assert.equal(jobs.length, beforeInvalid);
  const installed = { name: 'demo', enabled: true, manualOnly: true, files: [{ path: 'scripts/run.sh', content: 'echo abc' }] };
  const access = { list: () => [installed], selected: '' };
  let consent = 'deny';
  const skillTools = new LinuxTools(context, workspace, undefined, { async request(_, details, signal, script) {
    assert.match(details, /echo abc/); assert.match(details, /scripts\/run.sh/);
    assert.match(script.source, /echo abc/);
    assert.equal(JSON.parse(script.parameters).script, 'scripts/run.sh');
    if (consent === 'deny') throw Object.assign(new Error('denied'), { code: 'USER_DENIED' });
    if (consent === 'edit') installed.files[0].content = 'changed';
    if (consent === 'replace') installed.files[0].asset.sha256 = 'changed';
  } }, access);
  const skillRun = (script = 'scripts/run.sh') => skillTools.execute(scriptCall({ script, skill: 'demo' }), new Cancellation());
  await assert.rejects(skillRun(), { code: 'PERMISSION_DENIED' });
  access.selected = 'demo';
  installed.enabled = false;
  await assert.rejects(skillRun(), { code: 'PERMISSION_DENIED' });
  installed.enabled = true;
  await assert.rejects(skillRun('scripts/../run.sh'), { code: 'INVALID_ARGUMENTS' });
  await assert.rejects(skillRun('references/run.sh'), { code: 'INVALID_ARGUMENTS' });
  await assert.rejects(skillRun(), { code: 'USER_DENIED' });
  consent = 'edit';
  await assert.rejects(skillRun(), { code: 'PERMISSION_DENIED' });
  assert.equal(jobs.length, beforeInvalid);
  installed.files[0].content = 'echo abc';
  consent = 'allow';
  await skillRun();
  assert.equal(requests.at(-1).source, 'echo abc');
  assert.equal(requests.at(-1).language, 'shell');
  installed.source = { archive: 'test-bundle' };
  installed.files[0] = { path: 'scripts/run.sh', content: '', asset: { binary: false, sha256: 'initial' } };
  access.readAsset = async (id, file) => { assert.equal(id, installed.source.archive); return 'echo abc'; };
  consent = 'replace';
  await assert.rejects(skillRun(), { code: 'PERMISSION_DENIED' });
  consent = 'allow';
  installed.files[0].asset.binary = true;
  await assert.rejects(skillRun(), { code: 'PERMISSION_DENIED' });
  installed.files[0].asset.binary = false;
  await skillRun();
  assert.equal(requests.at(-1).source, 'echo abc');
  installed.files[0] = { path: 'scripts/run.sh', content: 'echo abc' };
  delete installed.source;
  const web = { address: '127.0.0.1', hostPort: 8080, guestPort: 8000 };
  const appJob = { language: 'python', source: 'server', session: 'workspace' };
  for (const hidden of [{ packageMirror: 'official' }, { web }, { webPort: 8000 }, { port: 8000 }, { forward: true }]) {
    await assert.rejects(catalog.execute(call(hidden), new Cancellation()), { code: 'INVALID_ARGUMENTS' });
  }
  const { ApprovalTools } = load(path.join(root, 'services/ApprovalTools'));
  const prompts = [];
  let approveChanges = false;
  const review = { async request(title, details) {
    prompts.push({title,details});
    if (!approveChanges) throw Object.assign(new Error('denied'), { code: 'USER_DENIED' });
  } };
  const agent = (threadId, target = second) => new LinuxTools(context, { ...sourceFiles,
    streamJobInput: exchangeWorkspace.streamJobInput }, { ...target, threadId }, review);
  const owner = agent('owner');
  const reviewedTools = new ApprovalTools(owner,review,'thread');
  const webCall = (args, tools = owner, signal = new Cancellation()) =>
    tools.execute(scriptCall(args),signal).then(JSON.parse);
  const deps = (args, tools = owner) => tools.execute({id:'deps',type:'function',function:{
    name:'linux_packages',arguments:JSON.stringify(args)}}, new Cancellation()).then(JSON.parse);
  assert.deepEqual([...owner.definitions()[0].function.parameters.properties.web.enum], ['local','lan','status','stop']);
  assert.equal(owner.definitions()[1].function.name, 'linux_packages');
  assert.equal(new RuleTools(owner,true).definitions().length,0);
  await assert.rejects(deps({action:'list'},new RuleTools(owner,true)),{code:'PERMISSION_DENIED'});
  for (const bad of [{web:'status',script:'script.js'},{web:'stop',args:{}},{web:'public'}, {web},
    ...[{session:'terminal'}, {skill:'demo'}, {action:'x'}, {address:'0.0.0.0'}, {hostPort:'8080'},
      {guestPort:null}, {outputPath:'x'}].map(fields => ({...appJob,web:'local',...fields}))]) {
    await assert.rejects(webCall(bad),{code:'INVALID_ARGUMENTS'});
  }
  for (const bad of [{action:'list',npm:['x']},{action:'add',pip:['--index-url']},{action:'remove',npm:['vue']},
    {action:'add',npm:['http://example.com/x.tgz']}, {action:'add',npm:['vue'],mirror:'official'}]) {
    await assert.rejects(deps(bad),{code:'INVALID_ARGUMENTS'});
  }
  const list = {action:'list'};
  const add = {action:'add',npm:['vue'],pip:['humanize==4.12.3']};
  assert.deepEqual((await deps(list,reviewedTools)).npm,[]);
  assert.equal(prompts.length,0);
  await assert.rejects(deps(add),{code:'USER_DENIED'});
  assert.equal(prompts.length,1);
  assert.match(prompts[0].details,/humanize==4.12.3/);
  assert.deepEqual((await deps(list)).npm,[]);
  approveChanges = true;
  assert.deepEqual((await deps(add,reviewedTools)).npm,['vue@1.2.3']);
  assert.equal(prompts.length,2,'Only one review per mutation even in approval mode');
  await linuxRuntime.save({allowOutput:false});
  assert.deepEqual([...owner.definitions()[1].function.parameters.properties.action.enum],['list']);
  await assert.rejects(deps({action:'remove',npm:['vue']}),{code:'PERMISSION_DENIED'});
  await linuxRuntime.save({allowInput:false});
  assert.equal(owner.definitions().length,1);
  await assert.rejects(deps(list),{code:'PERMISSION_DENIED'});
  await linuxRuntime.save({allowInput:true, allowOutput:true,allowNetwork:false});
  await assert.rejects(deps({action:'add',npm:['lodash']}),{code:'PERMISSION_DENIED'});
  assert.deepEqual((await deps({action:'remove',npm:['vue']})).pip,add.pip);
  assert.deepEqual((await deps({action:'remove',pip:['humanize']})).pip,[]);
  assert.equal(await new LinuxWorkspace(context,second).packages(),undefined);
  assert.equal((await scoped.packages()).key,library.key);

  const local = {web:'local',script:'script.tsx',hostPort:9010,guestPort:9000,inputPaths:['style.css']};
  assert.match(owner.definitions()[0].function.parameters.properties.web.description, /"script":"app\/server.mjs"}/);
  await assert.rejects(webCall({...local,language:'javascript'}),{code:'INVALID_ARGUMENTS'});
  await assert.rejects(webCall({...local,source:'ignored'}),{code:'INVALID_ARGUMENTS'});
  const lan = {...local,web:'lan'};
  const query = {web:'status'};
  const end = {web:'stop'};
  const folderAgent = new LinuxTools(context,folder,{...second,threadId:'owner'},review);
  const folderLaunch = {web:'local',script:app.script};
  assert.equal((await webCall(folderLaunch,folderAgent)).status,'running');
  assert.deepEqual(inputNames(),['inputs/site/app.tsx','inputs/site/public/index.html']);
  assert.equal((await webCall(end,folderAgent)).status,'stopped');
  forwards.length=0;
  prompts.length=0;
  await assert.rejects(webCall(lan),{code:'PERMISSION_DENIED'});
  await assert.rejects(webCall({...local,hostPort:80}),/1024/);
  webReady=false;
  const cancelledLaunch = new Cancellation();
  const preparing = new Promise(resolve => { nativeStarted = resolve; });
  const interruptedLaunch = webCall(local,owner,cancelledLaunch);
  await preparing;
  assert.equal((await webCall(query)).status,'starting');
  cancelledLaunch.cancel();
  await assert.rejects(interruptedLaunch,RunCancelledError);
  assert.equal((await webCall(query)).status,'stopped');
  await assert.rejects(webCall(local),/未检测|exited/);
  assert.equal((await webCall(query)).status,'failed');
  assert.equal(requests.at(-1).entry,'script.tsx');
  assert.equal(requests.at(-1).inputs[0].path,'inputs/style.css');
  webReady=true;
  forwardFailure=true;
  await assert.rejects(webCall(local),/forwarding failed/);
  forwardFailure=undefined;
  assert.deepEqual(forwards.splice(0).map(x=>x.open),[true,false]);
  const launchSignal = new Cancellation();
  nativeStarted = () => {};
  const startup = {call:scriptCall({...local,language:'tsx'}),status:'running'};
  let progress = 0;
  const live = JSON.parse(await owner.execute(startup.call,launchSignal,{execution:startup,reportProgress:()=>progress++}));
  assert.equal(progress,1);
  assert.equal(startup.linuxTranscript,'','Expose the launch to the composer as soon as it starts');
  assert.equal(linuxRuntime.snapshot().running.workspaceId,second.id);
  assert.equal(live.url,'http://127.0.0.1:9010/');
  assert.equal(live.status,'running');
  assert.equal(forwards[0].guestPort,9000);
  launchSignal.cancel();
  assert.equal((await webCall(query,agent('owner'))).stdout,'serving');
  const logs = [];
  for (const ids of [['other',second.id,startup.call.id],['owner',scope.id,startup.call.id],['owner',second.id,'other']]) {
    assert.equal(watchAgentWebLog(...ids,assert.fail),undefined);
  }
  const stopLogs = watchAgentWebLog('owner',second.id,startup.call.id,text => logs.push(text));
  assert.deepEqual(logs,['serving']);
  serverOutput(Buffer.from('\nGET /'));
  serverOutput(Buffer.from(' 200'));
  await new Promise(resolve=>setTimeout(resolve,150));
  assert.deepEqual(logs,['serving','serving\nGET / 200']);
  assert.equal(live.stdout,'serving','The saved launch result must remain unchanged');
  stopLogs();
  serverOutput(Buffer.from('\nclosed'));
  await assert.rejects(webCall(local),{code:'BUSY'});
  await assert.rejects(deps({action:'add',npm:starter.npm}),{code:'BUSY'});
  for (const other of [agent('other'),agent('owner',scope)]) {
    assert.deepEqual(await webCall(query,other),{status:'busy'});
    await assert.rejects(webCall(end,other),{code:'PERMISSION_DENIED'});
  }
  assert.equal((await webCall(end)).status,'stopped');
  assert.equal(logs.length,2,'A closed view must not receive the final log flush');
  assert.equal(linuxRuntime.snapshot().running,undefined);
  assert.deepEqual(forwards.splice(0).map(x=>x.open),[true,false]);
  assert.equal(prompts.length,0);
  const manualReady = new Promise(resolve => { nativeStarted = resolve; });
  const manualWeb = linuxRuntime.runTool(context,appJob,workspace,new Cancellation(),
    {...second,threadId:'owner'},undefined,web);
  await manualReady;
  assert.deepEqual(await webCall(query),{status:'busy'});
  await assert.rejects(webCall(end),{code:'PERMISSION_DENIED'});
  linuxRuntime.stop();
  await assert.rejects(manualWeb,RunCancelledError);
  nativeStarted = () => {};
  await webCall(local);
  linuxRuntime.stop();
  await new Promise(resolve=>setImmediate(resolve));
  assert.equal((await webCall(query)).status,'stopped');
  await webCall({...appJob,web:'local',source:'fail'});
  await new Promise(resolve=>setImmediate(resolve));
  const exited = await webCall(query);
  assert.equal(exited.status,'failed');
  assert.equal(exited.url,undefined);
  assert.match(exited.error,/exitCode/);
  assert.deepEqual(forwards.splice(0).map(x=>x.open),[true,false,true,false,true,false]);
  await linuxRuntime.save({allowNetwork:true});
  assert.deepEqual(links.splice(0),[false,true]);
  Object.assign(platform['@kit.NetworkKit'].connection,{
    NetBearType:{BEARER_WIFI:1},getDefaultNet:async()=>({netId:5}),
    getNetCapabilities:async()=>({bearerTypes:[1]}),
    getConnectionProperties:async()=>({linkAddresses:[{address:{address:'192.168.1.20'}}]})
  });
  approveChanges=false;
  await assert.rejects(webCall(lan),{code:'USER_DENIED'});
  assert.equal(forwards.length,0);
  assert.match(prompts[0].details,/192\.168\.1\.20:9010/);
  assert.match(prompts[0].details,/style\.css/);
  approveChanges=true;
  const moved = new LinuxTools(context,sourceFiles,{...second,threadId:'owner'},{
    async request() { platform['@kit.NetworkKit'].connection.getDefaultNet = async()=>({netId:6}); }
  });
  await assert.rejects(webCall({...lan,inputPaths:undefined},moved),/局域网已变化|network changed/);
  assert.equal(forwards.length,0,'Recheck the LAN identity after approval, even with the same address');
  nativeStarted = () => {};
  assert.equal((await webCall(lan,reviewedTools)).url,'http://192.168.1.20:9010/');
  assert.equal((await webCall(query,reviewedTools)).status,'running');
  assert.equal(prompts.length,2);
  await webCall(end);
  assert.deepEqual(forwards.splice(0).map(x=>x.open),[true,false]);
  console.log('PASS Agent web readiness, scoped control, LAN approval and workspace package changes');
  deviceInfo.deviceType = 'tablet';
  modules.delete(runtimeModule);
  const restored = load(runtimeModule).linuxRuntime;
  restored.initialize(context);
  assert.equal(restored.snapshot().ready, true);
  assert.deepEqual(JSON.parse(JSON.stringify(restored.snapshot().settings)), {
    ...settings, timeoutSeconds: 60, allowInput: true, allowOutput: true, allowNetwork: true, startup: 'prewarm', memoryMiB: customMemory
  });
  const count = requests.length;
  const stop = new Cancellation();
  let attach;
  const attached = new Promise(resolve => { attach = resolve; });
  const output = [];
  const observer = { ready: attach, output: bytes => output.push(Buffer.from(bytes).toString()), failed: assert.fail };
  const firstView = restored.runConsole(context, observer, stop);
  await Promise.all([attached, restored.prewarmOnStartup(context), restored.prewarmOnStartup(context)]);
  assert.equal(boots.length, 2);
  assert.equal(boots.at(-1).mode, 'tablet');
  assert.equal(boots.at(-1).network, true);
  assert.equal(restored.snapshot().networkInUse, true);
  await restored.save({ allowNetwork: false });
  assert.equal(restored.snapshot().networkInUse, false);
  assert.deepEqual(links, [false]);
  assert.equal(mirrors.at(-1), 'tencent', 'Selections survive a restart');
  await restored.save({ packageMirror:'official' });
  assert.equal(mirrors.at(-1),'official');
  assert.equal(restored.snapshot().settings.allowNetwork,false);
  assert.deepEqual(links,[false]);
  failFlush=true;
  await assert.rejects(restored.save({ packageMirror:'aliyun' }),/flush failed/);
  failFlush=false;
  assert.deepEqual(mirrors.slice(-2),['aliyun','official']);
  assert.equal(JSON.parse(saved).packageMirror,'official');
  assert.equal(restored.snapshot().settings.packageMirror,'official');
  mirrorFailure='tencent';
  await assert.rejects(restored.save({ packageMirror:'tencent' }),/mirror rejected/);
  mirrorFailure=undefined;
  assert.deepEqual(mirrors.slice(-2),['tencent','official'],'Restore the last known source after a lost acknowledgement');
  assert.equal(JSON.parse(saved).packageMirror,'official');
  await restored.save({ packageMirror:'tencent' });
  assert.equal(boots.length,2,'Switches must not restart the Linux session');

  failFlush = true;
  await assert.rejects(restored.save({ allowNetwork: true }), /flush failed/);
  failFlush = false;
  assert.deepEqual(links, [false, true, false], 'Rollback restores the existing guest link');
  assert.equal(restored.snapshot().settings.allowNetwork, false);
  assert.equal(restored.snapshot().networkInUse, false);
  await restored.save({ allowNetwork: true });
  assert.equal(restored.snapshot().networkInUse, true);
  assert.equal(links.at(-1), true);
  assert.equal(boots.at(-1).bootHeader, 'TBW1');
  assert.equal(loading.length, 3, 'Restart reused the installed images');
  assert.equal(requests.length, count);
  serialEvents.output(Buffer.from('before'));
  stop.cancel();
  await firstView;
  serialEvents.output(Buffer.from('after'));
  const again = new Cancellation();
  let replay;
  const reconnected = new Promise(resolve => { replay = resolve; });
  const reattach = restored.runConsole(context, { ...observer, ready: replay }, again);
  await reconnected;
  assert.deepEqual(output, ['before', 'beforeafter']);
  await restored.runTool(context, { language: 'shell', source: 'true' }, workspace, new Cancellation());
  assert.equal(boots.length, 2);
  again.cancel();
  await reattach;
  const tiny = Buffer.from('x');
  for (let n = 0; n < 5000; n++) serialEvents.output(tiny);
  const history = [];
  const fragmentView = new Cancellation();
  setImmediate(() => fragmentView.cancel());
  await restored.runConsole(context, { ready() {}, failed: assert.fail,
    output: block => history.push(Buffer.from(block)) }, fragmentView);
  assert.equal(Buffer.concat(history).toString(), 'beforeafter' + 'x'.repeat(5000));
  const over = Buffer.alloc(256 * 1024 + 61, 65);
  over.fill(66, 256 * 1024);
  serialEvents.output(over);
  history.length = 0;
  const wrappedView = new Cancellation();
  setImmediate(() => wrappedView.cancel());
  await restored.runConsole(context, { ready() {}, failed: assert.fail,
    output: block => history.push(Buffer.from(block)) }, wrappedView);
  assert.deepEqual(Buffer.concat(history), over.subarray(61));

  const runServer = (job = appJob) => restored.runTool(context, job, workspace, new Cancellation(), scope, undefined, web);
  await restored.save({ allowNetwork: false });
  const share = { ...web, address: '192.168.1.20', netId: 5 };
  await assert.rejects(restored.runTool(context, appJob, workspace, new Cancellation(), scope, undefined, share), /network|联网/);
  assert.equal(forwards.length, 0);
  await restored.save({ allowNetwork: true });
  await assert.rejects(runServer({ ...appJob, outputPath: 'public' }), /input|独立/);
  await assert.rejects(runServer({ ...appJob, session: 'terminal' }), /input|独立/);
  webReady = false;
  await assert.rejects(runServer(), /未检测|exited/);
  assert.equal(forwards.length, 0);
  assert.equal(requests.at(-1).webPort, web.guestPort);
  assert.equal(requests.at(-1).project, undefined, 'Servers must not inherit a project directory');
  assert.equal(requests.at(-1).mounts, undefined);
  assert.equal(requests.at(-1).packageKey, library.key);
  assert.equal(requests.at(-1).packages.toString(), 'exported', 'A restarted guest must receive the installed package archive again');
  await restored.save({allowNetwork:false});
  await restored.installPackages(context,scope,{npm:library.npm,pip:[]},library.key,new Cancellation(),()=>{});
  assert.equal(requests.at(-1).args.keep,'npm');
  assert.equal(requests.at(-1).data[0].toString(),'exported');
  const npmOnly = await scoped.packages();
  assert.notEqual(npmOnly.key,library.key);
  assert.equal(npmOnly.pip.length,0);
  assert.equal(npmOnly.npm[0],library.npm[0]);
  const extended = {npm:npmOnly.npm.concat('vue'),pip:[]};
  await assert.rejects(restored.installPackages(context,scope,extended,npmOnly.key,new Cancellation(),()=>{}),/网络|联网|network/);
  await restored.save({allowNetwork:true});
  await restored.installPackages(context,scope,extended,npmOnly.key,new Cancellation(),()=>{});
  assert.equal(requests.at(-1).args.npmMode,'update');
  assert.equal(requests.at(-1).args.keep,undefined);
  assert.equal(requests.at(-1).packageKey,undefined);
  assert.equal(requests.at(-1).data[0].toString(),'exported');
  const withVue=await scoped.packages();
  await restored.save({allowNetwork:false});
  await restored.installPackages(context,scope,npmOnly,withVue.key,new Cancellation(),()=>{});
  assert.equal(requests.at(-1).args.npmMode,'prune');
  assert.equal(requests.at(-1).data[0].toString(),'exported');
  const pruned=await scoped.packages();
  assert.deepEqual(pruned.npm,npmOnly.npm);
  webReady = true;
  const loaded = new Promise(resolve => { nativeStarted = resolve; });
  const firstLaunch = runServer();
  await loaded;
  assert.equal(restored.snapshot().running.metrics.packageReadBytes, pruned.bytes);
  restored.stop();
  await assert.rejects(firstLaunch, RunCancelledError);
  await runServer();
  assert.equal(requests.at(-1).packageBytes,undefined,'A stopped listener leaves the read-only dependency tree in place');
  assert.equal(requests.at(-1).packageKey,pruned.key);
  assert.deepEqual(forwards.splice(0).map(item => item.open), [true,false,true,false]);
  await restored.editWorkspace(() => scoped.clearPackages(pruned.key));
  assert.equal(await scoped.packages(),undefined);
  const beforeLocalStart = links.length;
  webReady = true;
  forwardFailure = true;
  await assert.rejects(runServer(), /forwarding failed/);
  assert.deepEqual(forwards.map(item => item.open), [true, false]);
  assert.equal(restored.snapshot().webAddress, '');
  forwardFailure = undefined;
  const serving = new Promise(resolve => { nativeStarted = resolve; });
  const server = runServer();
  await serving;
  assert.equal(restored.snapshot().webAddress, 'http://127.0.0.1:8080/');
  assert.equal(restored.snapshot().running.kind, 'web');
  assert.equal(restored.snapshot().networkInUse, false);
  assert.equal(links.length, beforeLocalStart, 'A loopback launch must not bring the outbound link up');
  await assert.rejects(runServer(), { code: 'BUSY' });
  await assert.rejects(restored.runTool(context, appJob, workspace, new Cancellation()), { code: 'BUSY' });
  assert.equal(restored.snapshot().queued.length, 0);
  restored.stop();
  await assert.rejects(server, RunCancelledError);
  assert.equal(links.length, beforeLocalStart);
  await restored.save({ allowNetwork: true });
  assert.equal(restored.snapshot().webAddress, '');
  await restored.runTool(context, { language: 'shell', source: 'after-stop' }, workspace, new Cancellation());
  assert.equal(requests.at(-1).source, 'after-stop');
  assert.equal(requests.at(-1).packageKey,undefined);
  assert.equal(requests.at(-1).webPort, undefined);
  await runServer();
  assert.deepEqual(forwards.map(item => item.open), [true, false, true, false, true, false]);
  forwardFailure = false;
  await assert.rejects(runServer(), /端口|port/);
  assert.match(restored.snapshot().fault, /端口|port/);
  assert.equal(restored.toolEnabled, false);
  forwardFailure = undefined;

  const { prepareLinuxImages } = load(path.join(root, 'services/LinuxAssets'));
  files.set(image, Buffer.alloc(0));
  {
    const io = platform['@kit.CoreFileKit'].fileIo, resources = context.resourceManager;
    const { close, dup } = io, release = resources.closeRawFdSync;
    const rawFailure = Error('raw release failed'), duplicateFailure = Error('dup failed');
    let closes = 0, releases = 0;
    try {
      io.close = async () => { closes++; throw Error('secondary file close failure'); };
      resources.closeRawFdSync = () => { releases++; throw rawFailure; };
      await assert.rejects(prepareLinuxImages(context, new Cancellation()), error => error === rawFailure);
      assert.equal(closes, 1, 'Close the duplicated image descriptor when releasing the raw asset fails');
      io.dup = () => { throw duplicateFailure; };
      await assert.rejects(prepareLinuxImages(context, new Cancellation()), error => error === duplicateFailure);
      assert.equal(closes, 1);
      assert.equal(releases, 2);
      assert.equal(files.has(image + '.part'), false);
    } finally {
      io.close = close; io.dup = dup; resources.closeRawFdSync = release;
    }
  }
  assert.equal(await prepareLinuxImages(context, new Cancellation()), Buffer.byteLength('linux/root-v13-mcp.qcow2'));
  assert.equal(files.get(image).toString(), 'linux/root-v13-mcp.qcow2');
  installTime++;
  assert.equal(await prepareLinuxImages(context, new Cancellation()), Buffer.byteLength('linux/kernellinux/root-v13-mcp.qcow2'));
  deviceInfo.deviceType = 'phone';
  pendingBoot = true;
  modules.delete(runtimeModule);
  const recovered = load(runtimeModule).linuxRuntime;
  recovered.initialize(context);
  await recovered.prewarmOnStartup(context);
  assert.equal(boots.length, 2, 'An interrupted prewarm must not restart the engine automatically');
  assert.equal(recovered.snapshot().prewarmPaused, true);
  assert.equal(logged.at(-1)[2], 'prewarm_skipped');
  failFlush = true;
  await assert.rejects(recovered.warmUp(context), /flush failed/);
  assert.equal(boots.length, 2, 'Do not launch an unguarded engine');
  failFlush = false;
  beforeGuestReady = () => assert.equal(pendingBoot, true);
  await recovered.warmUp(context);
  assert.equal(boots.length, 3);
  assert.equal(boots.at(-1).network, true);
  assert.equal(pendingBoot, false);
  assert.equal(recovered.snapshot().prewarmPaused, false);
  assert.deepEqual(logged.slice(-4).map(item => item[2]), ['engine_starting', 'control_ready', 'serial_connected', 'guest_ready']);
  beforeGuestReady = undefined;
  await linuxRuntime.save({ enabled: false });
  assert.equal(catalog.definitions().length, 0);
  await assert.rejects(linuxRuntime.runConsole(context, {}, new Cancellation()), { code: 'TOOL_UNAVAILABLE' });
  await assert.rejects(tools.execute(call({}), new Cancellation()), { code: 'TOOL_UNAVAILABLE' });
  await assert.rejects(linuxRuntime.warmUp(context), { code: 'TOOL_UNAVAILABLE' });
  assert.equal(power.at(-1), false);
  const switches = mirrors.length;
  await linuxRuntime.save({ packageMirror:'official' });
  assert.equal(mirrors.length, switches, 'Never wait for a paused guest to respond');
  await linuxRuntime.save({ enabled:true });
  assert.equal(power.at(-1), true);
  assert.equal(mirrors.at(-1), 'official');
  assert.equal(mirrors.length, switches+1);
  assert.equal(boots.length,3);
  console.log('PASS Linux streaming exchange, directory trees, project migration, memory, live package mirrors and network rollback');
}

main().catch(error => { console.error(error); process.exitCode = 1; });
