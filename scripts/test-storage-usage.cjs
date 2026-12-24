// Storage scan and safe-cleanup contract with a deterministic in-memory filesystem; no phone involved.
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm'), assert = require('node:assert/strict');
const { compileModule } = require('./arkts-test.cjs');
const sourceRoot = path.resolve(__dirname, '../entry/src/main/ets');
const cache = new Map();
function load(file) {
  file = path.resolve(file.endsWith('.ets') ? file : file + '.ets');
  if (cache.has(file)) return cache.get(file);
  const exports = {}; cache.set(file, exports);
  const js = compileModule(fs.readFileSync(file, 'utf8'), { decorators: true });
  vm.runInNewContext(js, { exports, console, require: id => {
    if (id === '@kit.CoreFileKit') return { fileIo: fake, storageStatistics: stats };
    if (id === '@kit.AbilityKit') return {};
    if (id === '@kit.BasicServicesKit') return { BusinessError: class {} };
    if (id === '../model/WorkspaceStore') return { WorkspaceStore: class { constructor(filesDir) { this.rootDir = filesDir + '/workspace'; } pathFor(id) { return this.rootDir + '/' + id; } } };
    if (id === '../model/Agent') return { toolReceipts: tools => tools || [] };
    if (id === '../model/I18n') return { t: value => value };
    if (id === './ArkDataWorkspace') return { workspaceDatabase: () => undefined, ArkDataWorkspace: { forRoot: () => undefined } };
    if (id.startsWith('.')) return load(path.resolve(path.dirname(file), id));
    throw new Error('Unexpected import: ' + id);
  } }, { filename: file });
  return exports;
}

const files = new Map(), dirs = new Set(['/', '/app', '/files', '/cache']);
const now = Date.now();
let failPath = '', failUnlink = '', failMetric = '';
function put(file, size, ageMs = 0, content) {
  files.set(file, { size, modifiedAt: now - ageMs, content });
  const parts = file.split('/');
  for (let i = 1; i < parts.length; i++) dirs.add(parts.slice(0, i).join('/') || '/');
}
// Ability-level private data: conversations, usage, feedback, performance logs.
put('/files/sessions-v2/index.json', 20);
put('/files/sessions-v2/thread-1.json', 80);
put('/files/usage-records/index.json', 15);
put('/files/feedback-files/f.jpg', 5);
put('/files/performance-current.jsonl', 25);
// Application-level private data: workspaces, attachments, CPU profile.
put('/app/workspace/thread-1/notes.md', 100);
put('/app/workspace/thread-1/.tinybot-review/notes.md.json', 50);
put('/app/workspace/thread-1/.tinybot-old.tmp', 10, 2 * 60 * 60 * 1000);
put('/app/workspace/orphan/old.md', 200);
put('/app/workspace/kept/old.md', 30);
put('/app/workspace/kept/.tinybot-review/old.md.json', 40);
put('/app/attachments/a.jpg', 30);
put('/app/attachments/b.jpg', 40);
put('/app/attachments/c.jpg', 12);
put('/app/tinybot-cpu.json', 7);
put('/files/tinybot-diagnostics.json', 16);
put('/files/tinybot-diagnostics.jsonl', 9);
put('/cache/old.bin', 500, 60 * 60 * 1000);
put('/cache/new.bin', 60, 60 * 1000);
const fake = {
  access: async p => files.has(p) || dirs.has(p),
  lstat: async p => {
    if (files.has(p)) { const item = files.get(p); return { size: item.size, mtime: Math.floor(item.modifiedAt / 1000),
      isFile: () => true, isDirectory: () => false, isSymbolicLink: () => false }; }
    if (dirs.has(p)) return { size: 0, mtime: 0, isFile: () => false, isDirectory: () => true, isSymbolicLink: () => false };
    throw new Error('ENOENT ' + p);
  },
  listFile: async p => {
    if (failPath && p === failPath) throw Object.assign(new Error('EIO PRIVATE_PATH ' + p), { code: 13900013 });
    if (!dirs.has(p)) throw new Error('ENOTDIR ' + p);
    const prefix = p === '/' ? '/' : p + '/';
    return [...files.keys(), ...dirs].filter(item => item !== p && item.startsWith(prefix) &&
      !item.substring(prefix.length).includes('/')).map(item => item.substring(prefix.length));
  },
  readText: async p => files.get(p)?.content || JSON.stringify({ threads: [{ id: 'thread-1', file: 'thread-1.json' }] }),
  unlink: async p => {
    if (failUnlink && p === failUnlink) throw Object.assign(new Error('EACCES PRIVATE_PATH ' + p), { code: 13900013 });
    if (!files.delete(p)) throw new Error('ENOENT ' + p);
  },
  rmdir: async p => {
    if (!dirs.has(p)) throw new Error('ENOENT ' + p);
    if ([...files.keys(), ...dirs].some(item => item !== p && item.startsWith(p + '/'))) throw new Error('ENOTEMPTY ' + p);
    dirs.delete(p);
  }
};
const stats = {
  getCurrentBundleStats: async () => {
    if (failMetric === 'bundle') throw Object.assign(Error('PRIVATE_METRIC_PATH'), { code: 201 });
    return { appSize: 300, dataSize: 2000, cacheSize: 560 };
  },
  getFreeSize: async () => { if (failMetric === 'free') throw Object.assign(Error('PRIVATE_METRIC_PATH'), { code: 201 }); return 8000; },
  getTotalSize: async () => 10000
};
const { StorageUsage } = load(path.join(sourceRoot, 'services/StorageUsage'));
const diagnosticLogs = [];
load(path.join(sourceRoot, 'model/Diagnostics')).Diagnostics.configureLogSink(data => diagnosticLogs.push(data));
const plan = load(path.join(sourceRoot, 'model/StoragePlan'));
const { Cancellation } = load(path.join(sourceRoot, 'services/Cancellation'));
const { StorageIndex } = load(path.join(sourceRoot, 'services/StorageIndex'));
const data = {
  version: 2, activeThreadId: 'thread-1', projects: [],
  config: {}, threads: [{
    id: 'thread-1', title: 'Notes', updatedAt: 1, messages: [{
      id: 'm1', role: 'user', content: 'hi', status: 'complete', error: '',
      attachments: [
        { id: 'a', name: 'a.jpg', mime: 'image/jpeg', path: 'a.jpg', size: 30 }
      ],
      versions: { selected: 1, others: [{ messages: [
        { id: 'old-user', role: 'user', content: 'old question', status: 'complete', error: '' },
        { id: 'old-answer', role: 'assistant', content: 'old answer', status: 'complete', error: '',
          steps: [{ content: '', tools: [{ browserObservation: { frames: [
            { image: { id: 'c', name: '', mime: 'image/jpeg', path: 'c.jpg', size: 12 } }
          ] } }] }] }
      ] }] }
    }], pendingInputs: []
  }]
};
const index = (category = 'overview', source = data) => StorageIndex.read(source, category, async () => {
  throw new Error('Unexpected deferred history');
});
(async () => {
  assert.equal(plan.storageSize(33_130_000), '33.13 MB');
  assert.equal(plan.storageSize(239_720_000), '240 MB');
  assert.equal(plan.storageSize(9_500_000), '9.5 MB');
  assert.equal(plan.storageSize(0), '0 B');
  assert.deepEqual(plan.orphanAttachmentPaths(['a.jpg', 'b.jpg'], ['a.jpg']), ['b.jpg']);
  assert.equal(plan.isStaleTemporary('.tinybot-x.tmp', now - 2 * 60 * 60 * 1000, now), true);
  assert.equal(plan.isStaleTemporary('.tinybot-x.tmp', now - 1000, now), false);
  assert.equal(plan.isStaleTemporary('notes.md', now - 60 * 60 * 1000, now), false);
  assert.equal(plan.isCacheCleanable(now - 9 * 60 * 1000, now), false);
  assert.equal(plan.isCacheCleanable(now - 11 * 60 * 1000, now), true);

  const context = { filesDir: '/files', cacheDir: '/cache', getApplicationContext: () => ({ filesDir: '/app' }) };
  const originalStat = fake.lstat;
  const reads = new Map();
  fake.lstat = async file => { reads.set(file, (reads.get(file) || 0) + 1); return originalStat(file); };
  const report = await StorageUsage.scan(context, await index());
  fake.lstat = originalStat;
  for (const file of ['/app/workspace/thread-1/notes.md', '/app/workspace/orphan/old.md', '/cache/old.bin', '/app/attachments/b.jpg']) {
    assert.equal(reads.get(file), 1, 'Totals and cleanup share the file stat for ' + file);
  }
  const cancellation = new Cancellation();
  let visited = 0;
  fake.lstat = async file => { visited++; cancellation.cancel(); return originalStat(file); };
  try { await assert.rejects(StorageUsage.scan(context, await index(), cancellation), error => error.code === 'CANCELLED'); }
  finally { fake.lstat = originalStat; }
  assert.equal(visited, 1, 'Cancellation stops the inventory before the next file');
  assert.equal(report.categorizedBytes, 100 + 340 + 90 + 82 + 15 + 57 + 560 + 5);
  assert.equal(report.bundle.totalBytes, 2300, 'system data includes cache, so total adds only installation and data');
  assert.equal(report.bundle.appBytes, 300);
  assert.equal(report.bundle.dataBytes, 2000);
  assert.equal(report.bundle.cacheBytes, 560);
  assert.equal(report.categories.find(item => item.id === 'workspace').bytes, 340);
  assert.equal(report.categories.find(item => item.id === 'backups').bytes, 90);
  assert.equal(report.categories.find(item => item.id === 'attachments').bytes, 82);
  assert.equal(report.categories.find(item => item.id === 'diagnostics').bytes, 57, 'Count completed and interrupted About captures');
  assert.equal(report.cacheCleanBytes, 500);
  assert.equal(report.orphanAttachmentBytes, 40);
  assert.equal(report.orphanWorkspaceBytes, 200);
  assert.equal(report.tempBytes, 10);
  assert.equal(report.orphanAttachments, 1);
  assert.equal(report.orphanWorkspaces, 1);
  const withProject = await StorageUsage.scan(context, await index('overview', { ...data, projects: [
    { id: 'project-1', name: 'Existing project', workspaceId: 'orphan' }
  ] }));
  assert.equal(withProject.orphanWorkspaces, 0, 'Both chat and project workspaces are retained');
  assert.equal(withProject.orphanWorkspaceBytes, 0);
  assert.equal(report.safeBytes, 750, 'a leftover folder with edit baselines is not counted as cleanable');
  assert.equal(report.incomplete, false);
  assert.equal(report.freeBytes, 8000);
  assert.equal(report.deviceBytes, 10000);

  const attachments = await StorageUsage.entries(context, await index('attachments'), 'attachments');
  assert.equal(attachments.entries.find(item => item.label === 'a.jpg').removable, false);
  assert.equal(attachments.entries.find(item => item.label === 'b.jpg').removable, true);
  assert.equal(attachments.entries.find(item => item.label === 'c.jpg').removable, false, 'a parked reply still owns its screenshot');
  assert.equal(attachments.entries.find(item => item.label === 'c.jpg').detail, '使用中');
  const staleAttachment = attachments.entries.find(item => item.label === 'b.jpg');
  data.threads[0].attachments = [{ id: 'b', name: 'b.jpg', mime: 'image/jpeg', path: 'b.jpg', size: 40 }];
  const incomplete = await index('cache');
  await assert.rejects(StorageUsage.remove(context, [staleAttachment], incomplete), /not checked/);
  await assert.rejects(index('attachments', { threads: [{ deferredHistory: { count: 2 } }] }), /Unexpected deferred/);
  assert.equal((await StorageUsage.remove(context, [staleAttachment], await index('attachments'))).failed, 1);
  assert.ok(files.has('/app/attachments/b.jpg'), 'A fresh reference protects the file from a stale removal dialog');
  data.threads[0].attachments = [];
  const sessions = await StorageUsage.entries(context, await index('sessions'), 'sessions');
  assert.ok(sessions.entries.length === 1 && sessions.entries[0].removable === false && sessions.entries[0].label === 'Notes');
  const diagnostics = await StorageUsage.entries(context, await index('diagnostics'), 'diagnostics');
  assert.equal(diagnostics.entries.reduce((bytes, item) => bytes + item.bytes, 0),
    report.categories.find(item => item.id === 'diagnostics').bytes);
  assert.ok(diagnostics.entries.every(item => !item.removable));
  assert.equal(diagnostics.entries.find(item => item.label === 'tinybot-diagnostics.json').bytes, 16);
  assert.equal(diagnostics.entries.find(item => item.label === 'tinybot-diagnostics.jsonl').bytes, 9);
  const cacheEntries = await StorageUsage.entries(context, await index('cache'), 'cache');
  assert.equal(cacheEntries.entries.find(item => item.label === 'old.bin').removable, true);
  assert.equal(cacheEntries.entries.find(item => item.label === 'new.bin').removable, false);

  failPath = '/app/workspace/kept/.tinybot-review';
  const protectedScan = await StorageUsage.scan(context, await index());
  assert.equal(protectedScan.incomplete, true);
  assert.equal(protectedScan.orphanWorkspaces, 0, 'an incomplete ownership inventory cannot authorize deleting unknown dependencies');
  assert.equal(protectedScan.safeBytes, 550, 'ownership failure leaves workspace data protected while ordinary cache cleanup remains available');
  failPath = '';
  assert.equal(diagnosticLogs.findLast(data => data.event === 'scan_failed').fields.errorCode, 13900013);
  failMetric = 'free'; await StorageUsage.scan(context, await index()); failMetric = '';
  const metricFailure = diagnosticLogs.findLast(data => data.event === 'metric_failed');
  assert.equal(metricFailure.fields.operation, 'free_size'); assert.equal(metricFailure.fields.errorCode, 201);
  failMetric = 'bundle';
  const withoutBundle = await StorageUsage.scan(context, await index());
  failMetric = '';
  assert.equal(withoutBundle.bundle, undefined, 'an unavailable system total must stay unavailable');
  assert.equal(withoutBundle.categorizedBytes, report.categorizedBytes);
  assert.equal(withoutBundle.safeBytes, report.safeBytes);
  assert.equal(diagnosticLogs.findLast(data => data.event === 'metric_failed').fields.operation, 'bundle_stats');

  const result = await StorageUsage.cleanSafe(context, await index());
  assert.equal(result.freedBytes, 750); assert.equal(result.removed, 4); assert.equal(result.failed, 0);
  assert.ok(files.has('/files/sessions-v2/index.json'), 'cleanup never touches conversation history');
  assert.ok(files.has('/app/workspace/thread-1/notes.md'), 'cleanup never touches workspace files');
  assert.ok(files.has('/app/attachments/a.jpg') && files.has('/app/attachments/c.jpg'), 'current and parked attachments survive cleanup');
  assert.ok(files.has('/cache/new.bin'), 'recent cache stays');
  assert.ok(!files.has('/cache/old.bin') && !files.has('/app/attachments/b.jpg'));
  assert.ok(!files.has('/app/workspace/orphan/old.md'), 'leftover workspace without baselines is removed');
  assert.ok(files.has('/app/workspace/kept/old.md') && files.has('/app/workspace/kept/.tinybot-review/old.md.json'),
    'edit baselines inside a leftover workspace are preserved');
  const after = await StorageUsage.scan(context, await index());
  assert.equal(after.safeBytes, 0);
  assert.equal(after.orphanWorkspaces, 0);
  assert.equal(after.categories.find(item => item.id === 'backups').bytes, 90, 'edit baselines remain in their own category');

  // Deleting the last baseline leaves an empty review folder; it must not block the workspace.
  put('/app/workspace/emptied/old.md', 25);
  dirs.add('/app/workspace/emptied/.tinybot-review');
  const emptiedScan = await StorageUsage.scan(context, await index());
  assert.equal(emptiedScan.orphanWorkspaces, 1);
  assert.equal(emptiedScan.safeBytes, 25);
  const emptied = await StorageUsage.cleanSafe(context, await index());
  assert.equal(emptied.freedBytes, 25);
  assert.equal(emptied.failed, 0);
  assert.ok(!files.has('/app/workspace/emptied/old.md'));
  assert.ok(!dirs.has('/app/workspace/emptied/.tinybot-review'));

  // A partially deleted tree reports the bytes it did remove.
  put('/app/workspace/partial/a.md', 100);
  put('/app/workspace/partial/b.md', 50);
  failUnlink = '/app/workspace/partial/b.md';
  const partialEntry = { path: '/app/workspace/partial', label: 'partial', detail: '', bytes: 150,
    category: 'workspace', removable: true, directory: true };
  const partial = await StorageUsage.remove(context, [partialEntry], await index('workspace'));
  assert.equal(partial.freedBytes, 100);
  assert.equal(partial.failed, 1);
  assert.equal(partial.removed, 0);
  assert.ok(!files.has('/app/workspace/partial/a.md'));
  assert.ok(files.has('/app/workspace/partial/b.md'));
  const cleanupFailure = diagnosticLogs.find(data => data.event === 'cleanup_failed' && data.fields.operation === 'unlink');
  assert.equal(cleanupFailure.fields.errorCode, 13900013);
  assert.ok(!JSON.stringify(diagnosticLogs).includes('PRIVATE_'));
  failUnlink = '';
  const rest = await StorageUsage.remove(context, [partialEntry], await index('workspace'));
  assert.equal(rest.freedBytes, 50);
  assert.equal(rest.failed, 0);
  assert.equal(rest.removed, 1);

  // Cleanup must carry scan failures so the UI can say it may be incomplete.
  put('/app/workspace/fresh/x.md', 20);
  put('/cache/fresh.bin', 30, 60 * 60 * 1000);
  failPath = '/app/attachments';
  const incompleteClean = await StorageUsage.cleanSafe(context, await index());
  assert.equal(incompleteClean.incomplete, true);
  assert.ok(incompleteClean.failedPaths.includes('/app/attachments'));
  assert.equal(incompleteClean.freedBytes, 50);
  assert.equal(incompleteClean.failed, 0);
  failPath = '';

  failPath = '/app/attachments';
  const broken = await StorageUsage.scan(context, await index());
  assert.equal(broken.incomplete, true);
  assert.ok(broken.failedPaths.includes('/app/attachments'));
  assert.equal(broken.categories.find(item => item.id === 'attachments').bytes, 0);
  failPath = '';
  put('/app/workspace/deleted-chat/mini-apps/ledger/app.json', 100);
  put('/app/workspace/deleted-chat/mini-apps/ledger/data.json', 80);
  const appsScan = await StorageUsage.scan(context, await index());
  assert.equal(appsScan.orphanWorkspaces, 0, 'mini apps retain a deleted chat workspace without review baselines');
  const appEntries = await StorageUsage.entries(context, await index('workspace'), 'workspace');
  assert.ok(appEntries.entries.filter(item => item.path.includes('/deleted-chat/')).every(item => !item.removable));
  await StorageUsage.cleanSafe(context, await index());
  assert.ok(files.has('/app/workspace/deleted-chat/mini-apps/ledger/data.json'));
  put('/app/workspace/panel-owner/life-panels/kept/panel.json',120,0,JSON.stringify({definition:{source:{type:'workspace-json',workspaceId:'source-owner',path:'data.json'}}}));
  put('/app/workspace/source-owner/data.json',30);
  put('/app/workspace/board-owner/life-boards/empty/board.json',80);
  const persistentScan=await StorageUsage.scan(context,await index());
  assert.equal(persistentScan.orphanWorkspaces,0,'Persistent cards and empty boards retain their workspaces after chat deletion');
  const persistentEntries=await StorageUsage.entries(context,await index('workspace'),'workspace');
  assert.ok(persistentEntries.entries.filter(item=>/\/(panel-owner|board-owner)\//.test(item.path)).every(item=>!item.removable));
  // A stale scan result must not authorize deletion after a card has been published.
  const stale={path:'/app/workspace/panel-owner',label:'stale',detail:'',bytes:120,category:'workspace',removable:true,directory:true};
  const protectedRemoval=await StorageUsage.remove(context,[stale],await index('workspace'));
  assert.equal(protectedRemoval.removed,0);assert.ok(files.has('/app/workspace/panel-owner/life-panels/kept/panel.json'));
  await StorageUsage.cleanSafe(context,await index());assert.ok(files.has('/app/workspace/board-owner/life-boards/empty/board.json'));
  console.log('PASS storage dual roots, mini-app retention, baseline-safe cleanup, partial deletion and read-error reporting');
})().catch(error => { console.error(error); process.exitCode = 1; });
