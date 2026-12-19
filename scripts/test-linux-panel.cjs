// Exercise the actual panel reader, validation, revision checks and refresh history.
// Substitute only native I/O and the Linux runner, which has separate exchange tests.
const assert = require('node:assert/strict');
const path = require('node:path');
const { createEtsLoader } = require('./arkts-test.cjs');
const { randomUUID } = require('node:crypto');
const adapters = new Set(['WorkspaceStore', 'Diagnostics', 'NativeWorkspaceFiles', 'ArkDataWorkspace', 'WorkspaceTools',
  'NativeWebTransport', 'PanelApiTransport', 'PanelCredentials', 'NativeCodeExecutor', 'MailService',
  'ProviderBalanceSource', 'WorkspaceRetention']);
const load = createEtsLoader({
  kits: {
    '@kit.CoreFileKit': { fileIo: {} },
    '@kit.ArkTS': { util: { generateRandomUUID: randomUUID } },
    adapters: {
      Diagnostics: { log() {} }, NativeWorkspaceFiles: class {}, NativeCodeExecutor: class {},
      withWorkspaceLifecycle: (id, run) => run()
    }
  },
  transform(file, source) {
    return adapters.has(path.basename(file, '.ets')) ? 'Object.assign(exports, require("adapters"));' : source;
  }
});
const { Cancellation } = load('services/Cancellation');
const { parsePanelSpec } = load('model/LifePanel');
const { PanelLinuxRefresh } = load('services/PanelLinuxRefresh');
const { NativePanelSourceReader, PanelRepository } = load('services/LifePanels');
const { actionInputs } = load('model/LinuxAction');

async function main() {
  const source = { type: 'linux', action: 'lx-revision' };
  const spec = { version: 1, title: 'Double', size: 'M', source, data: { n: 0 }, refreshMinutes: 5,
    nodes: [{ id: 'n', kind: 'Metric', value: { path: '/data/n' } }],
    inputs: { count: { type: 'number', default: 3 } } };
  parsePanelSpec(JSON.stringify(spec));
  for (const patch of [{ action: '' }, { action: '../task' }, { source: 'print(1)' }, { path: 'tool.py' },
    { workspaceId: 'other' }, { type: 'agent', prompt: 'test' }, { url: 'https://example.com' }]) {
    assert.throws(() => parsePanelSpec(JSON.stringify({ ...spec, source: { ...source, ...patch } })));
  }
  let stored;
  const files = {
    async read() { return stored; },
    async write(file, content, signal, guard) {
      signal.check();
      assert.equal(guard.version, stored?.version ?? null);
      stored = { path: file, content, version: randomUUID() };
      return stored;
    }
  };
  const signal = new Cancellation();
  const owner = '/app/workspace/one';
  const reader = new NativePanelSourceReader(files, owner);
  const repository = new PanelRepository(files, owner, reader);
  await assert.rejects(reader.validate(spec, signal), /unavailable/);
  const events = [];
  let revoked = false;
  PanelLinuxRefresh.install('/app/workspace', async (workspace, id, inputs, cancel, validateOnly) => {
    cancel.check();
    if (id !== source.action || workspace !== 'one' || revoked) throw new Error('Tool revoked');
    const args = actionInputs({ defaults: { count: 1 } }, inputs);
    if (validateOnly) return args;
    events.push(args.count);
    return { n: 2 * args.count };
  });
  await assert.rejects(new NativePanelSourceReader(files, '/app/workspace/two').read(spec, signal), /revoked/);
  await assert.rejects(reader.read(spec, signal, '', {}, { injected: 1 }), /declared/);
  await repository.publish('card', spec, 'double.panel.json', 'one', false, signal);
  assert.deepEqual(events, [], 'Publication validates the binding without running it');
  const automatic = await repository.refresh('card', signal, 'automatic');
  assert.equal(automatic.data.n, 6);
  assert.equal(automatic.runs[0].trigger, 'automatic');
  await repository.refresh('card', signal, 'automatic');
  assert.deepEqual(events, [3], 'A second foreground scan skips a fresh panel');
  await repository.pause('card', true);
  const paused = JSON.parse(stored.content);
  paused.refreshedAt = paused.attemptedAt = 0;
  stored.content = JSON.stringify(paused);
  await repository.refresh('card', signal, 'automatic');
  assert.deepEqual(events, [3], 'A paused panel cannot start a guest job');
  const manual = await repository.refresh('card', signal, 'manual', { count: 5 });
  assert.equal(manual.data.n, 10);
  assert.equal(manual.runs[0].status, 'complete');
  revoked = true;
  await assert.rejects(repository.refresh('card', signal), /revoked/);
  const failure = await repository.get('card');
  assert.equal(failure.data.n, 10);
  assert.equal(failure.runs[0].status, 'failed');
  assert.match(failure.error, /revoked/);
  console.log('PASS Linux panel source ownership, input validation, expiry, pause, manual refresh and revocation');
}

main().catch(error => { console.error(error); process.exitCode = 1; });
