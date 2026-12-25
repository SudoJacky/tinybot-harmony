// Run after devecocli build: exercise the emitted file-panel recovery callbacks.
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm'), assert = require('node:assert/strict');
const { compileModule, createEtsLoader } = require('./arkts-test.cjs');
const actions = [];
const experiencePlan = { enabled: false, feedback: () => '', action: (...args) => actions.push(args) };
const source = path.resolve('entry/src/main/ets/views/WorkspacePanel.ets');
const emitted = path.resolve('entry/build/default/cache/default/default@CompileArkTS/esmodule/debug/entry/src/main/ets/views/WorkspacePanel.ts');
assert.ok(fs.statSync(emitted).mtimeMs >= fs.statSync(source).mtimeMs, 'Build WorkspacePanel before testing');
const sortSource = path.resolve('entry/src/main/ets/services/WorkspaceFiles.ets');
const sortModule = { exports: {} };
vm.runInNewContext(compileModule(fs.readFileSync(sortSource, 'utf8')), sortModule);
function model(name) {
  const result = {};
  const code = fs.readFileSync('entry/src/main/ets/model/' + name + '.ets', 'utf8');
  vm.runInNewContext(compileModule(code),
    { exports: result, require: () => ({ t: text => text }) });
  return result;
}
class Property { constructor(value) { this.value = value; } get() { return this.value; } set(v) { this.value = v; } reset(v) { this.value = v; } }
const context = { cacheDir: '/cache' }, cached = new Map(), exportsSeen = [], removed = [], dialogs = [];
const logs = []; let picked = [], pickerOptions;
class ToolFailure extends Error { constructor(code, message) { super(message); this.code = code; } }
class ViewPU {
  finalizeConstruction() {}
  declareWatch() {}
  createStorageProp() { return new Property({}); }
  getUIContext() { return { getHostContext: () => context, getPromptAction: () => ({ showToast() {} }), showAlertDialog: d => dialogs.push(d) }; }
}
const globals = { exports: {}, ViewPU, ArrayBuffer, $r: key => key,
  KeyType: { Down: 'down' }, ScrollAlign: { AUTO: 1 },
  Edge: { Top: 0 }, Scroller: class { scrollEdge(edge) { this.lastEdge = edge; } scrollToIndex(index) { this.index = index; } },
  SynchedPropertyNesedObjectPU: Property, SynchedPropertySimpleOneWayPU: Property, SynchedPropertyObjectOneWayPU: Property,
  ObservedPropertySimplePU: Property, ObservedPropertyObjectPU: Property,
  require: id => {
    if (id === '@ohos:multimodalInput.keyCode') return { KeyCode: { KEYCODE_ESCAPE: 27, KEYCODE_S: 83 } };
    if (id.includes('AnimatedPage&')) return { PageEnterFrame: class { constructor(action) { this.fire = action; } } };
    if (id.includes('KeyboardShortcuts&')) return { resultStep: (event, page) => event.page ? page : event.step };
    if (id.includes('Theme&')) return { Motion: { swap(ui, strength, desktop, shift) { shift(1); shift(0); } } };
    if (id.includes('AppearanceStyle&')) return { AppearanceStyle: class {} };
    if (id.includes('common/Toast&')) return require('./arkts-test.cjs').createEtsLoader()('common/Toast');
    if (id.includes('I18n&')) return { t: s => s };
    if (id.includes('Cancellation&')) return { Cancellation: class { cancel() { this.cancelled = true; } } };
    if (id.includes('/WorkspaceFiles&')) return sortModule.exports;
    if (id.includes('/ExperiencePlan&')) return { experiencePlan };
    if (id.includes('/Deliverables&')) return createEtsLoader()('model/Deliverables');
    if (id.includes('/RichArtifacts&')) return model('RichArtifacts');
    if (id.includes('/CodeHighlight&')) return model('CodeHighlight');
    if (id.includes('ToolFailure&')) return { ToolFailure };
    if (id.includes('Diagnostics&')) return { Diagnostics: { log: (...args) => logs.push(args) } };
    if (id === '@ohos:file.picker') return { default: { DocumentViewPicker: class {
      async select(options) { pickerOptions = options; return picked; }
    } } };
    if (id.includes('Attachments&')) return { writeBytes: async (p, bytes) => cached.set(p, Buffer.from(bytes)) };
    if (id.includes('NativeActions&')) return { exportFile: async (ctx, p, name) => exportsSeen.push({ name, content: cached.get(p).toString('utf8') }) };
    if (id === '@ohos:file.fs') return { default: { unlink: async p => { removed.push(p); cached.delete(p); } } };
    if (id === '@ohos:util') return { default: { generateRandomUUID: () => 'test', TextEncoder: class { encodeInto(s) { return new TextEncoder().encode(s); } } } };
    return {};
  }
};
vm.runInNewContext(compileModule(fs.readFileSync(emitted, 'utf8')), globals, { filename: emitted });
(async () => {
  const textPanel = new globals.exports.WorkspacePanel(undefined, { app: {} });
  textPanel.selected = 'large.txt';
  let lineWrites = 0, lineCount;
  Object.defineProperty(textPanel, 'sourceLines', { set(value) { lineWrites++; lineCount = value; } });
  textPanel.content = 'x\n'.repeat(100000);
  textPanel.prepareTextPreview();
  assert.equal(lineCount, 100001);
  assert.equal(lineWrites, 1, 'a text preview publishes only the final count');
  const focusPanel = new globals.exports.WorkspacePanel(undefined, { app: { activeWorkspaceId: 'project', active: { id: 'chat' } } });
  const request = { threadId: 'chat', requestId: 3, annotation: { path: 'report.pptx', slideId: '258' } };
  Object.assign(focusPanel, { previewing: true, ownerWorkspaceId: 'project', initialFocus: request, requestId: 3,
    selected: 'report.pptx', initialPath: 'report.pptx', officeDirty: true, officeSource: { threadId: 'chat', format: 'pptx' },
    leave() { assert.fail('A comment jump must not replace a dirty editor'); } });
  focusPanel.openRequested();
  assert.equal(focusPanel.slideFocus, request);
  assert.equal(focusPanel.officeDirty, true);
  focusPanel.requestId++;
  assert.equal(focusPanel.requestedSlide(), undefined);
  focusPanel.requestId--;
  focusPanel.app.active.id = 'other';
  assert.equal(focusPanel.requestedSlide(), undefined, 'Shared projects do not share pending draft navigation');
  focusPanel.app.active.id = 'chat';
  focusPanel.initialPath = 'second.pptx';
  assert.equal(focusPanel.requestedSlide(), undefined);
  console.log('PASS presentation jumps preserve dirty editors and match the request, thread and path');

  const creator = new globals.exports.WorkspacePanel(undefined, { app: { busy: false } });
  const blank = fs.readFileSync('entry/src/main/resources/rawfile/office/blank.pptx');
  const created = [], opened = [];
  context.resourceManager = { getRawFileContent: async name => { assert.equal(name, 'office/blank.pptx'); return blank; } };
  creator.files = {
    canReplacePresentation: p => p.startsWith('drafts/'),
    async createJobOutput(p, bytes, cancel, expectedVersion) {
      assert.equal(bytes, blank);
      assert.equal(expectedVersion, undefined, 'Creating a presentation must not replace another file');
      created.push(p);
    },
    directoryEntries: async () => created.map(p => ({ name: path.basename(p), kind: 'file' }))
  };
  creator.open = async entry => { assert.equal(creator.busy, false); opened.push(entry.name); };
  creator.directory = 'shared/Team';
  await creator.newPresentation();
  assert.equal(created.length, 0);
  creator.directory = 'drafts';
  creator.fileQuery = 'unrelated';
  await Promise.all([creator.newPresentation(), creator.newPresentation()]);
  assert.equal(creator.fileQuery, '');
  assert.equal(created.length, 1);
  assert.match(created[0], /^drafts\/演示稿-\d+-\d+\.pptx$/);
  assert.equal(opened[0], path.basename(created[0]));
  assert.equal(creator.uniqueName(opened[0], new Set(opened)), opened[0].replace('.pptx', ' (2).pptx'));
  creator.files.createJobOutput = async () => { throw new Error('could not write presentation'); };
  await creator.newPresentation();
  assert.equal(creator.error, 'could not write presentation');
  assert.equal(opened.length, 1);
  assert.equal(creator.busy, false);
  console.log('PASS new PowerPoint workspace access, double tap, safe naming, automatic opening and failed creation');
  const records = ['earlier', 'latest'].map(id => ({id, role:'assistant', steps:[{tools:[{
    call:{function:{name:'present_files'}}, status:'complete', output:JSON.stringify({files:[{path:'note.md'}]})
  }]}]}));
  const delivery = new globals.exports.WorkspacePanel(undefined, {app:{activeWorkspaceId:'project', active:{records}}});
  delivery.files = {baseline:async()=>undefined, read:async()=>({content:'abc', version:'v1'})};
  experiencePlan.enabled = true;
  delivery.ownerWorkspaceId = 'elsewhere';
  assert.equal(delivery.deliveryOwner('note.md'), '');
  delivery.ownerWorkspaceId = 'project';
  assert.equal(delivery.deliveryOwner('different.md'), '');
  await delivery.open({ name:'note.md', kind:'file' });
  assert.deepEqual(actions,[['latest','openedFile']]);
  delivery.files.read = async()=>{throw Error('read failed');};
  await delivery.open({ name:'note.md', kind:'file' });
  assert.equal(actions.length,1);
  experiencePlan.enabled = false;
  console.log('PASS only successful opens count against the latest matching delivery in the current workspace');
  const panel = new globals.exports.WorkspacePanel(undefined, { app: { busy: false } });
  panel.directory = 'shared/Vault';
  const backup = { path: 'shared/Vault/note.md', existed: true, content: '原始内容', sourceUri: 'file://docs/Vault/note.md' };
  panel.files = { baseline: async () => backup, read: async () => { throw Error('invalid UTF-8 after partial write'); } };
  await panel.open({ name: 'note.md', kind: 'file' });
  assert.match(panel.previewError, /invalid UTF-8/); assert.equal(panel.baseline, backup);
  await panel.exportBaseline();
  assert.deepEqual(exportsSeen, [{ name: '备份-note.md', content: '原始内容' }]);
  assert.equal(cached.size, 0); assert.equal(removed.length, 1);
  panel.files.write = async () => { throw Error('partial write'); };
  panel.editing = true; panel.content = 'edited'; await panel.save();
  assert.equal(panel.baseline, backup); assert.match(panel.previewError, /partial write/); assert.equal(panel.editing, true);
  panel.files.write = async () => ({version:'saved'}); panel.files.directoryEntries = async () => [];
  await panel.save(); assert.equal(panel.previewError, ''); assert.equal(panel.editing, false);
  const fresh = { ...backup, path: 'shared/Vault/new.md', existed: false, content: '' };
  panel.entries = []; panel.files.baseline = async () => fresh;
  await panel.newNote(); assert.equal(panel.baseline, fresh, 'New files cannot retain a previous file backup');
  panel.editing = false; panel.baseline = backup; panel.selected = backup.path; panel.original = 'current';
  const restored = [];
  panel.files.restore = async (p, expected) => restored.push({p, expected});
  panel.confirmRestore();
  assert.equal(restored.length,0,'Opening the restore confirmation cannot change a file');
  assert.equal(dialogs.length,1);await dialogs[0].secondaryButton.action();
  assert.deepEqual(restored,[{p:backup.path,expected:'current'}]);
  panel.baseline = fresh;panel.confirmRestore();
  panel.baseline = backup;panel.previewError='unreadable';panel.confirmRestore();
  assert.equal(dialogs.length,1,'New files and unreadable content cannot trigger destructive restoration');
  console.log('PASS emitted file-panel backup export, failed-save recovery and explicit restore without acceptance');

  let disk = {content:'first',version:'v1'}, writes = 0;
  panel.directory = ''; panel.previewError = ''; panel.error = '';
  const files = {
    directoryEntries: async () => [], baseline: async () => undefined,
    read: async p => ({path:p,...disk}),
    write: async (p, content, cancellation, guard) => {
      assert.ok(guard,'Every editor mutation must supply its observation');
      if(guard.version !== disk.version)throw new ToolFailure('FS_STALE_VERSION','changed since read');
      writes++;disk={content,version:'written-'+writes};return {version:disk.version};
    }
  };
  panel.files=files;await panel.open({name:'note.md',kind:'file'});
  panel.editing=true;panel.content='my unsaved draft';disk={content:'other session',version:'v2'};
  await panel.save();await panel.save();
  assert.equal(writes,0);assert.equal(disk.content,'other session');
  assert.equal(panel.content,'my unsaved draft');assert.equal(panel.original,'first');assert.equal(panel.version,'v1');
  assert.equal(panel.editing,true);assert.match(panel.previewError,/文件已变化/);
  assert.ok(logs.some(record=>record[1]==='workspace'&&record[2]==='mutation_failed'&&record[4].code==='FS_STALE_VERSION'));
  await panel.open({name:'note.md',kind:'file'});panel.editing=true;panel.content='combined';await panel.save();
  assert.equal(panel.version,'written-1');assert.equal(panel.original,'combined');assert.equal(panel.editing,false);
  panel.editing=true;panel.content='second edit';await panel.save();assert.equal(writes,2);
  // Input can arrive while native I/O is pending. Only the captured text was saved.
  let release;const write=files.write;
  files.write=async(...args)=>{await new Promise(r=>release=r);return write(...args);};
  panel.editing=true;panel.content='submitted';const pending=panel.save();panel.content='typed while saving';release();await pending;
  assert.equal(disk.content,'submitted');assert.equal(panel.original,'submitted');
  assert.equal(panel.content,'typed while saving');assert.equal(panel.editing,true);
  console.log('PASS stale editor saves retain drafts and receipt versions track only committed text');

  panel.previewing=false;panel.editing=false;panel.entries=[];
  const creates=[];
  files.write=async(p,content,cancellation,guard)=>{
    assert.equal(guard.version,null,'New notes and imports must create only');creates.push(p);
    throw new ToolFailure('FS_NOT_OBSERVED','another session created this name');
  };
  await panel.newNote();assert.match(panel.error,/文件已变化/);
  files.importFile=async(uri,p)=>{creates.push(p);throw new ToolFailure('FS_NOT_OBSERVED','another session created this name');};
  picked=['file://fixtures/note.txt'];await panel.importFiles();assert.match(panel.error,/文件已变化/);
  assert.equal(creates.length,2,'Collisions are reported without silently choosing a different name or overwriting');
  assert.equal(panel.busy,false);
  console.log('PASS new-note and import collisions remain visible after directory refresh');

  panel.directory = 'materials';
  panel.directoryEntries = [{ name: 'photo.png', kind: 'file' }];
  panel.entries = [];
  let importRefreshes = 0;
  files.directoryEntries = async () => { importRefreshes++; return []; };
  const imported = [];
  files.importFile = async (uri, destination) => imported.push({ uri, destination });
  picked = ['file://fixtures/photo.png', 'file://fixtures/data.zip', 'file://fixtures/README', 'file://other/photo.png'];
  await panel.importFiles();
  assert.equal(pickerOptions.maxSelectNumber, 5);
  assert.equal(Object.hasOwn(pickerOptions, 'fileSuffixFilters'), false);
  assert.deepEqual(imported, [
    { uri: picked[0], destination: 'materials/photo (2).png' },
    { uri: picked[1], destination: 'materials/data.zip' },
    { uri: picked[2], destination: 'materials/README' },
    { uri: picked[3], destination: 'materials/photo (3).png' }
  ]);
  assert.equal(importRefreshes, 1, 'A batch import refreshes the directory once');
  assert.equal(panel.error, '');
  console.log('PASS workspace imports images, archives and extensionless files without a picker filter');

  dialogs.length=0;let current='before-confirmation',deletions=0;
  files.removalVersion=async()=>current;
  files.remove=async(p,version)=>{assert.equal(p,'note.md');if(version!==current)throw new ToolFailure('FS_STALE_VERSION','changed');deletions++;};
  await panel.confirmDelete('note.md');assert.equal(deletions,0);current='after-confirmation';
  await dialogs[0].secondaryButton.action();assert.equal(deletions,0);assert.match(panel.error,/文件已变化/);
  await panel.confirmDelete('note.md');await dialogs[1].secondaryButton.action();assert.equal(deletions,1);
  await panel.confirmDelete('note.md');panel.files={...files};await dialogs[2].secondaryButton.action();
  assert.equal(deletions,1,'An old dialog cannot delete a file in a newly bound workspace');
  console.log('PASS delete confirmation preserves its file version and workspace identity');

  let completeOld, oldSignal;
  panel.directory = 'shared/Old';
  panel.entrySource.replace([{ name: 'old.txt', kind: 'file' }]);
  panel.files = {
    directoryEntries: (directory, signal) => {
      if (directory === 'shared/New') { return Promise.resolve([{ name: 'new.txt', kind: 'file' }]); }
      oldSignal = signal;
      return new Promise(resolve => { completeOld = resolve; });
    }
  };
  const stale = panel.refresh();
  panel.go('shared/New');
  assert.equal(panel.entrySource.totalCount(), 0, 'Folder navigation clears the previous entries immediately');
  assert.equal(panel.listingPending, true);
  assert.equal(oldSignal.cancelled, true);
  await Promise.resolve();
  completeOld([{ name: 'stale.txt', kind: 'file' }]);
  await stale;
  assert.equal(panel.entrySource.getData(0).name, 'new.txt');
  assert.equal(panel.listingPending, false);
  console.log('PASS folder navigation cancels old reads and keeps only the current directory result');

  panel.error = 'import failed';
  panel.files.directoryEntries = async () => { throw Error('directory unavailable'); };
  await panel.refresh();
  assert.equal(panel.listingError, 'directory unavailable');
  assert.equal(panel.error, 'import failed');
  panel.files.directoryEntries = async () => [];
  await panel.refresh();
  assert.equal(panel.listingError, '');
  assert.equal(panel.error, 'import failed');
  console.log('PASS successful listing retries clear only the directory error');

  const entries = [{ name: 'Folder', kind: 'directory' },
    { name: 'a.txt', kind: 'file', bytes: 8 }, { name: 'z.txt', kind: 'file', bytes: 1 }];
  let listingReads = 0;
  panel.files.directoryEntries = async () => { listingReads++; return entries; };
  const names = () => Array.from({ length: panel.entrySource.totalCount() }, (_, i) => panel.entrySource.getData(i).name);
  await panel.refresh();
  panel.changeSort('name', true);
  assert.deepEqual(names(), ['Folder', 'z.txt', 'a.txt']);
  panel.changeSort('bytes', panel.sort.descending);
  assert.deepEqual(names(), ['Folder', 'a.txt', 'z.txt']);
  panel.changeSort(panel.sort.field, !panel.sort.descending);
  assert.deepEqual(names(), ['Folder', 'z.txt', 'a.txt']);
  assert.equal(listingReads, 1, 'Changing the sort uses the loaded entries');

  const filler = Array.from({ length: 997 }, (_, i) => ({ name: 'file-' + i, kind: 'file', bytes: 4 }));
  let finishRefresh;
  panel.files.directoryEntries = () => { listingReads++; return new Promise(resolve => { finishRefresh = resolve; }); };
  const pendingRefresh = panel.refresh();
  panel.changeSort('bytes', true);
  assert.equal(listingReads, 2, 'Sorting during a refresh keeps the current read in flight');
  finishRefresh(entries.concat(filler));
  await pendingRefresh;
  assert.equal(panel.entrySource.totalCount(), 1000);
  assert.deepEqual(names().slice(0, 2), ['Folder', 'a.txt'], 'A pending read uses the latest sort');
  assert.equal(panel.entrySource.getData(999).name, 'z.txt', 'The lazy list can open the last file without another directory read');
  panel.changeSort('bytes', false);
  assert.deepEqual(names().slice(0, 2), ['Folder', 'z.txt'], 'Reordering can bring files from beyond the visible page');
  assert.equal(listingReads, 2, 'Accessing and reordering the full list does not read the directory again');
  panel.swipeRow = 'a.txt';
  panel.filterFiles('  TXT z  ');
  assert.deepEqual(names(), ['z.txt']);
  assert.equal(panel.entryCount, 1);
  assert.equal(panel.swipeRow, '');
  assert.equal(panel.directoryEntries.length, 1000, 'Import and new-note collision checks use the full directory');
  panel.filterFiles('.TXT');
  assert.deepEqual(names(), ['z.txt', 'a.txt']);
  panel.changeSort('bytes', true);
  assert.deepEqual(names(), ['a.txt', 'z.txt']);
  panel.filterFiles('file-996');
  assert.deepEqual(names(), ['file-996']);
  panel.filterFiles('not-found');
  assert.equal(panel.entryCount, 0);
  panel.backRequested();
  assert.equal(panel.entryCount, 1000);
  assert.equal(panel.fileQuery, '');
  assert.equal(listingReads, 2, 'Filtering, clearing, and sorting a search result use only the loaded directory');
  console.log('PASS filtering 1,000 items preserves the sorted directory and clears before back navigation');

  panel.files.directoryEntries = async () => { listingReads++; return entries.slice(0, 2); };
  panel.filterFiles('z.txt');
  await panel.refresh();
  assert.equal(panel.entryCount, 0, 'Keep the active query through an explicit refresh');
  panel.filterFiles('');
  assert.equal(listingReads, 3);
  assert.deepEqual(names(), ['Folder', 'a.txt'], 'Explicit refresh picks up directory changes');
  panel.filterFiles('folder');
  panel.go('another');
  assert.equal(panel.fileQuery, '');
  assert.equal(panel.entryCount, 0);
  console.log('PASS workspace sorting reuses the full listing, including while a refresh is pending');

  const desk = new globals.exports.WorkspacePanel(undefined, { app: { busy: false }, desktop: true });
  const operations = [];
  const frames = [], confirmations = [];
  desk.getUIContext = () => ({ showAlertDialog: dialog => confirmations.push(dialog), postFrameCallback: frame => frames.push(frame), getFocusController: () => ({
    requestFocus: key => operations.push(key), clearFocus: () => operations.push('blur')
  }) });
  desk.searchRequest = 1; desk.focusFileSearch();
  assert.equal(operations.length, 0, 'Do not focus an unmounted search field');
  desk.fileSearchVisible = true;
  desk.focusFileSearch(); desk.focusFileSearch();
  assert.deepEqual(operations.splice(0), ['workspace-search']);
  desk.directoryEntries = [{ name: 'a.txt', kind: 'file' }, { name: 'link.txt', kind: 'symlink' },
    { name: 'b.txt', kind: 'file' }, { name: 'images', kind: 'directory' }];
  desk.projectListing();
  desk.open = item => operations.push(item.name);
  const move = step => desk.fileKey({ type: 'down', step, stopPropagation() {} });
  assert.equal(move(1), true); assert.equal(desk.keyboardFile, 'a.txt');
  assert.equal(move(1), true); assert.equal(desk.keyboardFile, 'b.txt');
  assert.equal(desk.listScroller.index, 2);
  desk.confirmFile(); assert.deepEqual(operations.splice(0), ['b.txt']);
  desk.filterFiles('TXT'); assert.equal(desk.keyboardFile, 'a.txt');
  desk.fileComposing = true; assert.equal(move(1), false); desk.confirmFile();
  desk.fileComposing = false; desk.listingPending = true; desk.confirmFile(); desk.listingPending = false;
  assert.equal(operations.length, 0);
  desk.filterFiles('link'); assert.equal(move(1), false); desk.confirmFile();
  assert.equal(operations.length, 0);
  desk.fileKey({ type: 'down', keyCode: 27, stopPropagation() {} });
  assert.equal(desk.fileQuery, '');
  assert.equal(move(-1), true); desk.confirmFile();
  assert.deepEqual(operations.splice(0), ['images']);
  console.log('PASS desktop file search waits for visibility, excludes symlinks and defers to the IME');

  const saveKey = (...mods) => desk.editorKey({ keyCode: 83, type: 'down', stopPropagation() {},
    getModifierKeyState: ([key]) => mods.includes(key) });
  desk.previewing = true; desk.editing = true;
  desk.save = () => operations.push('save');
  desk.searchRequest = 2; desk.focusFileSearch();
  desk.editorComposing = true; assert.equal(saveKey('Ctrl'), false);
  desk.editorComposing = false; assert.equal(saveKey('Ctrl', 'Shift'), false);
  desk.busy = true; assert.equal(saveKey('Ctrl'), true);
  desk.busy = false; assert.equal(saveKey('Ctrl'), true);
  assert.deepEqual(operations.splice(0), ['save']);
  desk.original = 'saved'; desk.content = 'draft';
  desk.prepareTextPreview = () => {};
  desk.editorKey({ keyCode: 27, type: 'down', stopPropagation() {} });
  assert.equal(desk.content, 'draft');
  assert.equal(confirmations.length, 1);
  confirmations.pop().secondaryButton.action();
  assert.equal(desk.content, 'saved'); assert.equal(desk.editing, false);
  assert.equal(desk.previewing, true);
  desk.previewPresent = true;
  desk.officeSource = { format: 'pptx' };
  desk.searchRequest++; desk.focusFileSearch();
  assert.equal(desk.previewing, true);
  desk.officeSource = undefined;
  desk.searchRequest++; desk.focusFileSearch();
  assert.equal(desk.previewing, false);
  assert.deepEqual(operations, [], 'Wait for the outgoing file to release the search field');
  desk.previewPresenceChanged(false);
  assert.deepEqual(operations, []);
  frames.shift().fire();
  assert.deepEqual(operations.splice(0), ['workspace-search']);
  desk.ownerWorkspaceId = 'old'; desk.app.activeWorkspaceId = 'next';
  desk.editing = desk.previewing = desk.previewPresent = true;
  desk.content = 'keep this edit'; desk.selected = 'notes.md';
  desk.bindWorkspace = () => { desk.ownerWorkspaceId = 'next'; desk.editing = desk.previewing = false; };
  desk.searchRequest++; desk.openRequested(); desk.focusFileSearch();
  assert.notEqual(desk.handledSearch, desk.searchRequest, 'Find waits until the workspace switch is confirmed');
  const cancelled = confirmations.pop(); cancelled.primaryButton.action(); cancelled.onDidDisappear();
  assert.deepEqual(operations.splice(0), ['workspace-content']);
  assert.equal(desk.handledSearch, desk.searchRequest, 'Cancelling cannot steal focus later');
  assert.equal(desk.ownerWorkspaceId, 'old');
  desk.searchRequest++; desk.focusFileSearch(); desk.openRequested();
  const accepted = confirmations.pop(); accepted.secondaryButton.action(); accepted.onDidDisappear();
  assert.equal(desk.ownerWorkspaceId, 'next'); assert.deepEqual(operations, []);
  desk.previewPresenceChanged(false); frames.shift().fire();
  assert.deepEqual(operations, ['workspace-search']);
  console.log('PASS a workspace change restores either the dirty editor or the requested search field');
  console.log('PASS workspace editing saves only for Ctrl+S and Escape honors the unsaved-content guard');

  let draft = '';
  const reader = new globals.exports.WorkspacePanel(undefined, { app: { busy: false, active: { draft: 'draft' },
    setDraft: value => { draft = value; } } });
  const row = { name: 'budget.csv', kind: 'file' };
  let text = 'day,cost\nFriday,450';
  reader.files = { baseline: async () => backup, isShared: () => false,
    read: async () => ({ content: text, version: 'old' }), directoryEntries: async () => [row],
    write: async () => ({ version: 'new' }) };
  await reader.open(row);
  assert.equal(reader.csv[1][1], '450');
  reader.changePreviewMode(true);
  reader.selection = 'Friday'; reader.selectedStart = 9; reader.reference();
  assert.match(draft, /第 2 行附近：\nFriday/);
  reader.changePreviewMode(false);
  assert.equal(reader.selection, '');
  assert.equal(reader.selectedStart, 0);
  reader.editing = true; reader.content = 'day,cost\nFriday,650';
  await reader.save();
  assert.equal(reader.csv[1][1], '650', 'A successful save must replace the previous grid');
  reader.editing = true; reader.content = 'day,cost\n"unfinished';
  await reader.save();
  assert.equal(reader.csv.length, 0);
  assert.ok(reader.tableError.includes('引号'));
  assert.equal(reader.previewError, '', 'Table parsing is distinct from saving and reading the file');
  assert.equal(reader.editing, false);
  assert.equal(reader.content, 'day,cost\n"unfinished');
  reader.editing = true; reader.content = 'day,cost\nFriday,800'; await reader.save();
  assert.equal(reader.tableError, '');
  assert.equal(reader.csv[1][1], '800');
  reader.selectedStart = 30; reader.selection = 'old'; reader.showSource = true;
  text = 'const name = "京都";\nconsole.log(name);';
  await reader.open({ name: 'code.js', kind: 'file' });
  assert.equal(reader.csv.length, 0);
  assert.equal(reader.showSource, false);
  assert.ok(reader.sourceTokens.some(token => token.kind === 'syntax-keyword'));
  assert.equal(reader.sourceTokens.map(token => token.text).join(''), text);
  reader.reference();
  assert.ok(draft.includes('第 1 行附近：\n' + text));
  console.log('PASS preview mode, selection offsets, saved CSV, malformed CSV and highlighted source stay consistent');
  text = 'id,amount,note\n0012,35.6,\n0011,5,\n0010,-2,\n0020,,';
  await reader.open(row);
  const { sortedDelimitedRows } = model('RichArtifacts');
  const sorted = () => Array.from(sortedDelimitedRows(reader.csv, reader.csvSortColumn,
    reader.csvAscending, reader.csvNumeric), row => row[1]);
  assert.deepEqual(Array.from(reader.csvNumeric), [false, true, false]);
  reader.sortTable(1); assert.deepEqual(sorted(), ['-2', '5', '35.6', '']);
  reader.sortTable(1); assert.deepEqual(sorted(), ['35.6', '5', '-2', '']);
  reader.sortTable(1); assert.equal(reader.csvSortColumn, -1);
  reader.sortTable(0); assert.deepEqual(sorted(), ['-2', '5', '35.6', '']);
  reader.changePreviewMode(true); assert.equal(reader.content, text);
  assert.equal(reader.csv[1][0], '0012');
  reader.app.active.draft = '';
  reader.reference(); assert.ok(draft.startsWith('引用文件 '));
  console.log('PASS CSV sorting handles numeric values, leading zeros and blanks without reordering source or quotes');
})().catch(error => { console.error(error); process.exitCode = 1; });
