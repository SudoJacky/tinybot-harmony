import { t } from '../model/I18n';
import { fileIo as fs, fileUri } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { Cancellation } from './Cancellation';
import { workspaceRelativePath } from './WorkspaceTools';
import { readUtf8File } from './TextFiles';
import { copyFileBytes, readBounded } from './FileBytes';
import { isDocumentPath, readDocumentFile } from './DocumentFiles';
import { TextEdit, applyTextEdits, validateEdits } from '../model/WorkspaceEdit';
import { withFileMutation } from './FileMutationQueue';
import { ToolFailure } from '../model/ToolFailure';
import { SHARED_FOLDER_ROOT, SharedFolder } from '../model/SharedFolders';
import { ProjectFolderAccess } from './ProjectFolderAccess';
import { WebDavMount as MountPath, WebDavWorkspaceFiles } from './WebDavWorkspaceFiles';
import { ArkDataWorkspace, isManagedWorkspaceRecord } from './ArkDataWorkspace';

import { WorkspaceFiles, WorkspaceEntry, WorkspaceListing, WorkspaceText, WorkspaceWrite, WorkspaceWriteGuard,
  FileBaseline, StreamingJobWorkspace, WORKSPACE_PAGE_SIZE, workspaceListing, workspacePage } from './WorkspaceFiles';

async function contentVersion(content: string): Promise<string> {
  const hash = cryptoFramework.createMd('SHA256');
  // The device encoder returns undefined for an empty string.
  if (content.length > 0) { await hash.update({ data: new util.TextEncoder().encodeInto(content) }); }
  return new util.Base64Helper().encodeToStringSync((await hash.digest()).data);
}

export interface DeviceFileResult { written: boolean; matches: boolean; }

function statEntry(name: string, stat: fs.Stat | undefined, metadata: boolean): WorkspaceEntry {
  const kind = stat?.isSymbolicLink() ? 'symlink' : stat?.isDirectory() ? 'directory' : 'file';
  const entry: WorkspaceEntry = { name: name, kind: kind };
  if (metadata && stat && kind !== 'symlink') {
    entry.modifiedAt = stat.mtime * 1000;
    if (kind === 'file') { entry.bytes = stat.size; }
  }
  return entry;
}

export class NativeWorkspaceFiles implements WorkspaceFiles, StreamingJobWorkspace {
  static contentRevision: number = 0;
  private root: string;
  private initialMounts: SharedFolder[];
  private currentMounts?: () => SharedFolder[];
  private cloud: WebDavWorkspaceFiles;
  private approveCloudWrite?: (path: string, cancellation: Cancellation) => Promise<void>;

  constructor(workspaceDir: string, sharedFolders: SharedFolder[] = [], currentMounts?: () => SharedFolder[],
    approveCloudWrite?: (path: string, cancellation: Cancellation) => Promise<void>) {
    this.root = workspaceDir;
    this.initialMounts = sharedFolders.slice();
    this.currentMounts = currentMounts;
    this.approveCloudWrite = approveCloudWrite;
    this.cloud = new WebDavWorkspaceFiles(workspaceDir);
  }

  private get mounts(): SharedFolder[] { return this.currentMounts ? this.currentMounts() : this.initialMounts; }

  isCloudPath(path: string): boolean { return this.cloudMount(path) !== undefined; }

  private managed(path: string): ArkDataWorkspace | undefined {
    return isManagedWorkspaceRecord(path) ? ArkDataWorkspace.forRoot(this.root) : undefined;
  }

  async importFile(source: string, path: string, reuse: boolean = false): Promise<void> {
    if (this.isShared(path)) { throw new Error('Import files into the private workspace.'); }
    const managed = this.managed(path);
    if (managed) {
      const file = await fs.open(source, fs.OpenMode.READ_ONLY | fs.OpenMode.NOFOLLOW);
      let content = '';
      try { content = await readUtf8File(file.fd); } finally { await fs.close(file); }
      await this.writeManaged(managed, path, content, new Cancellation(), { version: null }, reuse);
      return;
    }
    await withFileMutation(this.root + '/' + path, async () => {
      const destination = await this.resolve(path, true, new Cancellation());
      if (await this.optionalStat(destination)) {
        await this.checkedPath(path);
        if (reuse && await this.fileDigest(source) === await this.fileDigest(destination)) { return; }
        throw new ToolFailure('FS_NOT_OBSERVED', 'The destination already exists with different content: ' + path, 'read_file', { path: path });
      }
      await copyFileBytes(source, destination);
      NativeWorkspaceFiles.contentRevision++;
    });
  }

  private async fileDigest(path: string): Promise<string> {
    const file = await fs.open(path, fs.OpenMode.READ_ONLY | fs.OpenMode.NOFOLLOW);
    try {
      const hash = cryptoFramework.createMd('SHA256');
      const buffer = new ArrayBuffer(64 * 1024);
      while (true) {
        const count = await fs.read(file.fd, buffer); if (!count) { break; }
        await hash.update({ data: new Uint8Array(buffer.slice(0, count)) });
      }
      return new util.Base64Helper().encodeToStringSync((await hash.digest()).data);
    } finally { await fs.close(file); }
  }

  async readJobInput(path: string, maximum: number, cancellation: Cancellation): Promise<Uint8Array> {
    if (this.isShared(path)) {
      throw new ToolFailure('PERMISSION_DENIED', 'Copy the input into the private workspace first.', 'choose_another_path', { path: path });
    }
    if (this.managed(path)) { return new util.TextEncoder().encodeInto((await this.read(path, cancellation, maximum)).content); }
    return this.withJobInput(path, maximum, cancellation, async (fd, size) => {
      const bytes = await readBounded(fd, size);
      cancellation.check();
      return new Uint8Array(bytes);
    });
  }

  async streamJobInput(path: string, maximum: number, cancellation: Cancellation,
    consume: (source: number | Uint8Array, size: number) => Promise<void>): Promise<number> {
    if (this.managed(path)) {
      const bytes = await this.readJobInput(path, maximum, cancellation);
      await consume(bytes, bytes.length);
      return bytes.length;
    }
    return this.withJobInput<number>(path, maximum, cancellation, async (fd, size) => {
      await consume(fd, size);
      return size;
    });
  }

  async withJobInput<T>(path: string, maximum: number, cancellation: Cancellation,
    transfer: (fd: number, size: number, modifiedAt: number) => Promise<T>): Promise<T> {
    if (this.isShared(path) || this.managed(path)) {
      throw new ToolFailure('PERMISSION_DENIED', 'Copy the input into an ordinary file in the private workspace first.',
        'choose_another_path', { path: path });
    }
    return withFileMutation(await this.fileKey(path), async () => {
      const absolute = await this.resolve(path, false, cancellation);
      const file = await fs.open(absolute, fs.OpenMode.READ_ONLY | fs.OpenMode.NOFOLLOW);
      try {
        const stat = await fs.stat(file.fd);
        if (!stat.isFile()) { throw new ToolFailure('FS_INVALID_PATH', 'File job inputs must be regular files.', 'fix_path', { path: path }); }
        if (stat.size > maximum) {
          throw new ToolFailure('LIMIT_EXCEEDED', 'File job input exceeds the remaining byte budget (' + maximum + ' bytes).',
            'choose_another_path', { path: path });
        }
        cancellation.check();
        return await transfer(file.fd, stat.size, stat.mtime);
      } finally { await fs.close(file); }
    });
  }

  // Read and verify the peer bytes only when the local content differs. Resolve inside
  // the same mutation lane used by tools so an intervening edit cannot be overwritten.
  async receiveDeviceFile(path: string, digest: string, bases: string[], immutable: boolean,
    copySource: (temporary: string) => Promise<void>): Promise<DeviceFileResult> {
    workspaceRelativePath(path, false);
    if (this.isShared(path) || this.cloudMount(path) || this.managed(path)) { throw new Error('Invalid device file destination'); }
    return withFileMutation(this.root + '/' + path, async (): Promise<DeviceFileResult> => {
      const target = await this.resolve(path, true, new Cancellation());
      const stat = await this.optionalStat(target);
      if (stat && (!stat.isFile() || stat.isSymbolicLink())) { throw new Error('Invalid device file destination'); }
      const current = stat ? await this.fileDigest(target) : '';
      if (current === digest) { return { written: false, matches: true }; }
      let destination = target;
      if (current && !bases.includes(current)) {
        if (immutable) { throw new Error('Device attachment content conflicts with its identity'); }
        const leaf = target.lastIndexOf('/') + 1;
        destination = target.slice(0, leaf) + 'sync-' + digest.replace(/[^A-Za-z0-9]/g, '').slice(0, 20) + '-' + target.slice(leaf, leaf + 100);
        const other = await this.optionalStat(destination);
        if (other) {
          if (!other.isFile() || other.isSymbolicLink() || await this.fileDigest(destination) !== digest) { throw new Error('Device conflict copy has changed'); }
          return { written: false, matches: false };
        }
      }
      const temporary = target.slice(0, target.lastIndexOf('/') + 1) + '.tinybot-' + util.generateRandomUUID() + '.tmp';
      try {
        await copySource(temporary);
        if (await this.fileDigest(temporary) !== digest) { throw new Error('Device file checksum mismatch'); }
        await fs.rename(temporary, destination); NativeWorkspaceFiles.contentRevision++;
      } finally {
        if (await fs.access(temporary)) { await fs.unlink(temporary); }
      }
      return { written: true, matches: destination === target };
    });
  }

  async binaryVersion(path: string): Promise<string> {
    if (this.managed(path)) { return (await this.read(path, new Cancellation())).version; }
    return withFileMutation(await this.fileKey(path), async () => this.fileDigest(await this.checkedPath(path)));
  }

  canReplacePresentation(path: string): boolean {
    return /\.pptx$/i.test(path) && !this.isShared(path) && !/^(attachments|mini-apps|life-panels|life-boards)(\/|$)/.test(path);
  }

  private checkJobOutput(path: string): void {
    workspaceRelativePath(path, false);
    if (this.isShared(path) || /^(attachments|mini-apps|life-panels|life-boards)(\/|$)/.test(path)) {
      throw new ToolFailure('FS_INVALID_PATH', 'File jobs write only to the private workspace.', 'fix_path', { path: path });
    }
  }

  // Only list siblings when the target is taken. Probing must not create
  // directories or follow links. The publisher still checks under its locks.
  async jobOutputConflicts(path: string, cancellation: Cancellation): Promise<string[]> {
    this.checkJobOutput(path);
    const target = await this.resolve(path, false, cancellation, true);
    if (!target) { return []; }
    const prefix = path.slice(0, path.lastIndexOf('/') + 1);
    const names = await fs.listFile(target.slice(0, target.lastIndexOf('/')), { recursion: false });
    cancellation.check();
    return names.filter((name: string) => !name.startsWith('.tinybot-')).map((name: string) => prefix + name);
  }

  async createJobOutput(path: string, bytes: Uint8Array, cancellation: Cancellation, expectedVersion?: string): Promise<void> {
    this.checkJobOutput(path);
    await withFileMutation(this.root + '/' + path, async () => {
      const absolute = await this.resolve(path, true, cancellation);
      const existing = await this.optionalStat(absolute);
      if (expectedVersion !== undefined) {
        if (!/\.pptx$/i.test(path) || !existing?.isFile() || existing.isSymbolicLink() ||
          await this.fileDigest(absolute) !== expectedVersion) {
          throw new ToolFailure('FS_STALE_VERSION', 'The PowerPoint draft changed. Read it again before revising.', 'read_file', { path: path });
        }
      } else if (existing) {
        throw new ToolFailure('FS_NOT_OBSERVED', 'The output already exists. Choose a new path.', 'choose_another_path', { path: path });
      }
      await this.replaceBytes(absolute, bytes, cancellation);
    });
  }

  // Writers use the same ordered locks as the editor. Stage all files before
  // publishing any of them, then commit the associated project snapshot last.
  async createJobOutputs(paths: string[], cancellation: Cancellation, fill: (index: number, fd: number) => Promise<void>,
    commit: () => Promise<void>): Promise<void> {
    const ordered = paths.slice().sort();
    for (let i = 0; i < ordered.length; i++) {
      this.checkJobOutput(ordered[i]);
      if (i && ordered[i - 1] === ordered[i]) { throw new Error('Duplicate job destination'); }
    }
    const lock = async (index: number): Promise<void> => {
      cancellation.check();
      if (index < ordered.length) {
        return withFileMutation(this.root + '/' + ordered[index], () => lock(index + 1));
      }
      const targets: string[] = [];
      const temps: string[] = [];
      let published = 0;
      try {
        for (let i = 0; i < paths.length; i++) {
          const target = await this.resolve(paths[i], true, cancellation);
          if (await this.optionalStat(target)) {
            throw new ToolFailure('FS_NOT_OBSERVED', t('输出文件「{0}」已存在，请更换路径。', [paths[i]]), 'choose_another_path');
          }
          const temp = target.slice(0, target.lastIndexOf('/') + 1) + '.tinybot-' + util.generateRandomUUID() + '.tmp';
          const file = await fs.open(temp, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.NOFOLLOW);
          targets.push(target);
          temps.push(temp);
          try { await fill(i, file.fd); await fs.fsync(file.fd); }
          finally { await fs.close(file); }
        }
        cancellation.check();
        for (let i = 0; i < targets.length; i++) {
          if (await this.optionalStat(targets[i])) {
            throw new ToolFailure('FS_NOT_OBSERVED', t('输出文件「{0}」已存在，请更换路径。', [paths[i]]), 'choose_another_path');
          }
          await fs.rename(temps[i], targets[i]);
          published++;
        }
        await commit();
        NativeWorkspaceFiles.contentRevision++;
      } catch (error) {
        const failures: string[] = [];
        for (let i = 0; i < temps.length; i++) {
          try { await fs.unlink(i < published ? targets[i] : temps[i]); }
          catch (cleanup) { failures.push((cleanup as Error).message); }
        }
        if (failures.length) { throw new Error((error as Error).message + t('；临时文件清理也失败：') + failures.join(', ')); }
        throw error as Error;
      }
    };
    await lock(0);
  }

  private assertTextWritable(path: string): void {
    if (path.startsWith('life-boards/')) { throw new Error('Board layout is app-owned; use manage_life_board'); }
    if (path.startsWith('life-panels/')) { throw new Error('Life Panel state is app-owned; use publish_life_panel to update its definition'); }
    if (path.startsWith('attachments/') || isDocumentPath(path)) {
      throw new ToolFailure('READ_ONLY', 'Original attachments and binary documents cannot be edited as text. Save changes to a separate text file.',
        'choose_another_path', { path: path });
    }
  }

  async checkedPath(path: string): Promise<string> {
    if (this.managed(path)) { throw new Error(t('请选择普通文件。')); }
    if (this.isShared(path)) {
      const mount = await this.requireMount(path);
      const stat = await this.externalStat(mount.folder, mount.relative);
      if (!stat || !stat.isFile() || stat.isSymbolicLink()) { throw new Error(t("请选择普通文件。")); }
      return this.externalUri(mount.folder, mount.relative);
    }
    const absolute = await this.resolve(path, false, new Cancellation());
    const stat = await fs.lstat(absolute);
    if (!stat.isFile() || stat.isSymbolicLink()) { throw new Error(t("请选择普通文件。")); }
    return absolute;
  }

  async list(path: string, cancellation: Cancellation, offset: number = 0): Promise<WorkspaceListing> {
    if (!Number.isSafeInteger(offset) || offset < 0) { throw new ToolFailure('FS_INVALID_ARGUMENTS', 'Invalid directory offset.', 'fix_arguments', { path: path }); }
    return this.readDirectory(path, cancellation, offset);
  }

  async directoryEntries(path: string, cancellation: Cancellation): Promise<WorkspaceEntry[]> {
    return (await this.readDirectory(path, cancellation)).entries;
  }

  // The file browser sorts a single metadata read. Paged callers only stat their requested page.
  private async readDirectory(path: string, cancellation: Cancellation, offset?: number): Promise<WorkspaceListing> {
    cancellation.check();
    const metadata = offset === undefined;
    const cloud = this.cloudMount(path);
    if (cloud) {
      workspaceRelativePath(path, false);
      const entries = await this.cloud.directoryEntries(cloud, cancellation, metadata);
      return offset === undefined ? workspaceListing(path, entries) : workspacePage(path, entries, offset);
    }
    if (this.isShared(path)) {
      await this.activate();
      if (path === SHARED_FOLDER_ROOT) {
        const entries: WorkspaceEntry[] = this.mounts.map((folder: SharedFolder): WorkspaceEntry => {
          return { name: folder.name, kind: 'directory' };
        });
        if (offset === undefined) { return workspaceListing(path, entries); }
        entries.sort((a, b) => a.name.localeCompare(b.name));
        return workspacePage(path, entries, offset);
      }
      const mount = await this.requireMount(path);
      return this.externalList(mount, path, cancellation, offset);
    }
    const ark = ArkDataWorkspace.forRoot(this.root);
    const relative = workspaceRelativePath(path || '.', true);
    const prefix = relative ? relative + '/' : '';
    const virtual = new Map<string, WorkspaceEntry>();
    if (ark && (!relative || /^(life-panels|life-boards)(\/[^/]+)?$/.test(relative))) {
      for (const record of await ark.paths()) {
        if (!record.startsWith(prefix)) { continue; }
        const suffix = record.slice(prefix.length), name = suffix.split('/')[0];
        virtual.set(name, { name: name, kind: suffix.includes('/') ? 'directory' : 'file' });
      }
    }
    const absolute = virtual.size ? this.root + (relative ? '/' + relative : '') : await this.resolve(path, false, cancellation);
    if (virtual.size) {
      await this.resolve('', false, cancellation);
      let directory = this.root;
      for (const segment of relative ? relative.split('/') : []) {
        directory += '/' + segment;
        const stat = await this.optionalStat(directory);
        if (!stat) { break; }
        if (!stat.isDirectory() || stat.isSymbolicLink()) { throw new Error(t('请选择普通文件。')); }
      }
    } else { await this.requireDirectory(absolute); }
    cancellation.check();
    const disk = await this.optionalStat(absolute) ? await fs.listFile(absolute, { recursion: false }) : [];
    const names = Array.from(new Set(disk.filter((name: string) => !name.startsWith('.tinybot-') && !(ark && isManagedWorkspaceRecord(prefix + name)))
      .concat(Array.from(virtual.keys()))));
    const containsMounts = this.mounts.length > 0 && !relative;
    if (containsMounts && !names.includes(SHARED_FOLDER_ROOT)) { names.push(SHARED_FOLDER_ROOT); }
    return this.listNamedEntries(path || '.', names, cancellation, async (name): Promise<WorkspaceEntry> => {
      if (containsMounts && name === SHARED_FOLDER_ROOT) { return { name: name, kind: 'directory' }; }
      const entry = virtual.get(name);
      if (entry) { return entry; }
      return statEntry(name, await fs.lstat(absolute + '/' + name), metadata);
    }, offset);
  }

  private async listNamedEntries(path: string, names: string[], cancellation: Cancellation,
    readEntry: (name: string) => Promise<WorkspaceEntry>, offset?: number): Promise<WorkspaceListing> {
    const end = (offset ?? 0) + WORKSPACE_PAGE_SIZE;
    const candidates = offset === undefined ? names : names.sort().slice(offset, end);
    const entries: WorkspaceEntry[] = [];
    const batchSize = 8;
    for (let start = 0; start < candidates.length; start += batchSize) {
      cancellation.check();
      const batch = await Promise.all(candidates.slice(start, start + batchSize).map(readEntry));
      entries.push(...batch);
    }
    cancellation.check();
    return workspaceListing(path, entries, offset !== undefined && end < names.length ? end : undefined);
  }

  async read(path: string, cancellation: Cancellation, maximumTextBytes?: number, forceOcr?: boolean): Promise<WorkspaceText> {
    const cloud = this.cloudMount(path);
    if (cloud) { workspaceRelativePath(path, false); return this.cloud.read(cloud, path, cancellation, maximumTextBytes, forceOcr); }
    // Public shared-folder writes happen in place. Readers must wait for the whole
    // mutation, otherwise a partial write could become an observed file version.
    return withFileMutation(await this.fileKey(path), () => this.readUnlocked(path, cancellation, maximumTextBytes, forceOcr));
  }

  private async fileKey(path: string): Promise<string> {
    workspaceRelativePath(path, false);
    if (this.isShared(path)) {
      const mount = await this.requireMount(path);
      return this.externalUri(mount.folder, mount.relative);
    }
    return this.root + '/' + path;
  }

  private async readUnlocked(path: string, cancellation: Cancellation, maximumTextBytes?: number, forceOcr?: boolean): Promise<WorkspaceText> {
    const managed = this.managed(path);
    if (managed) {
      await this.resolve('', false, cancellation);
      const content = await managed.read(path);
      if (content === undefined) { throw new ToolFailure('FS_NOT_FOUND', 'Managed workspace record does not exist', 'list_files', { path: path }); }
      if (maximumTextBytes !== undefined && new util.TextEncoder().encodeInto(content).byteLength > maximumTextBytes) {
        throw new ToolFailure('LIMIT_EXCEEDED', 'Text exceeds the remaining workspace script byte budget.', 'reduce_input');
      }
      cancellation.check();
      return { path: path, content: content, version: await contentVersion(content) };
    }
    if (maximumTextBytes !== undefined && isDocumentPath(path)) {
      throw new ToolFailure('INVALID_ARGUMENTS', 'Use workspace.read for Office or PDF bytes, or read_file for extracted text.', 'fix_arguments', { path: path });
    }
    if (this.isShared(path)) {
      const mount = await this.requireMount(path);
      if (!mount.relative) { throw new Error(t("请选择共享文件夹中的文件。")); }
      cancellation.check();
      const file = await this.openExternal(mount.folder, mount.relative, fs.OpenMode.READ_ONLY | fs.OpenMode.NOFOLLOW);
      try {
        const content = maximumTextBytes === undefined ? await readDocumentFile(file.fd, path, this.root, cancellation, forceOcr) :
          await readUtf8File(file.fd, cancellation, maximumTextBytes);
        return { path: path, content: content, version: await contentVersion(content) };
      } finally {
        await fs.close(file);
      }
    }
    const absolute = await this.resolve(path, false, cancellation);
    cancellation.check();
    const file = await fs.open(absolute, fs.OpenMode.READ_ONLY | fs.OpenMode.NOFOLLOW);
    try {
      const content = maximumTextBytes === undefined ? await readDocumentFile(file.fd, path, this.root, cancellation, forceOcr) :
        await readUtf8File(file.fd, cancellation, maximumTextBytes);
      return { path: path, content: content, version: await contentVersion(content) };
    } finally {
      await fs.close(file);
    }
  }

  async write(path: string, content: string, cancellation: Cancellation, guard?: WorkspaceWriteGuard): Promise<WorkspaceWrite> {
    this.assertTextWritable(path);
    workspaceRelativePath(path, false);
    const cloud = this.cloudMount(path);
    if (cloud) {
      return this.writeCloud(cloud, path, content, [], guard?.version, cancellation);
    }
    if (this.isShared(path)) {
      const mount = await this.requireMount(path, true);
      return withFileMutation(this.externalUri(mount.folder, mount.relative),
        () => this.mutateExternal(mount, path, content, [], cancellation, guard));
    }
    return withFileMutation(this.root + '/' + path, () => this.mutate(path, content, [], cancellation, guard));
  }

  async edit(path: string, edits: TextEdit[], version: string, cancellation: Cancellation): Promise<WorkspaceWrite> {
    this.assertTextWritable(path);
    workspaceRelativePath(path, false);
    validateEdits(edits);
    const cloud = this.cloudMount(path);
    if (cloud) {
      return this.writeCloud(cloud, path, '', edits, version, cancellation);
    }
    if (this.isShared(path)) {
      const mount = await this.requireMount(path, true);
      return withFileMutation(this.externalUri(mount.folder, mount.relative),
        () => this.mutateExternal(mount, path, '', edits, cancellation, { version: version }));
    }
    return withFileMutation(this.root + '/' + path, () => this.mutate(path, '', edits, cancellation, { version: version }));
  }

  // App-owned state is atomic and version-checked, but is not an agent edit to review/revert.
  async writeLifePanel(path: string, content: string, cancellation: Cancellation, guard?: WorkspaceWriteGuard): Promise<WorkspaceWrite> {
    if (!/^life-panels\/[A-Za-z0-9][A-Za-z0-9_-]{0,127}\/panel\.json$/.test(path)) { throw new Error('Invalid managed Life Panel path'); }
    workspaceRelativePath(path, false);
    const managed = this.managed(path);
    if (managed) { return this.writeManaged(managed, path, content, cancellation, guard); }
    return withFileMutation(this.root + '/' + path, () => this.mutate(path, content, [], cancellation, guard, false));
  }
  async writeLifeBoard(path: string, content: string, cancellation: Cancellation, guard?: WorkspaceWriteGuard): Promise<WorkspaceWrite> {
    if (!/^life-boards\/[A-Za-z0-9][A-Za-z0-9_-]{0,127}\/board\.json$/.test(path)) { throw new Error('Invalid managed board path'); }
    workspaceRelativePath(path, false);
    const managed = this.managed(path);
    if (managed) { return this.writeManaged(managed, path, content, cancellation, guard); }
    return withFileMutation(this.root + '/' + path, () => this.mutate(path, content, [], cancellation, guard, false));
  }

  private async writeManaged(store: ArkDataWorkspace, path: string, content: string, cancellation: Cancellation,
    guard?: WorkspaceWriteGuard, reuse: boolean = false): Promise<WorkspaceWrite> {
    return withFileMutation(this.root + '/' + path, async (): Promise<WorkspaceWrite> => {
      await this.resolve('', false, cancellation);
      const before = await store.read(path);
      const version = await contentVersion(content);
      const bytes = new util.TextEncoder().encodeInto(content).byteLength;
      if (reuse && before === content) { return { path: path, bytes: bytes, written: false, version: version }; }
      if (guard?.version === null && before !== undefined) {
        throw new ToolFailure('FS_NOT_OBSERVED', t('覆盖已有文件前，请先用 read_file 读取。'), 'read_file', { path: path });
      }
      if (guard && guard.version !== null && (before === undefined || await contentVersion(before) !== guard.version)) {
        throw new ToolFailure('FS_STALE_VERSION', t('文件自上次读取后已变化，请重新读取再修改。'), 'read_file', { path: path });
      }
      cancellation.check();
      await store.writeChecked(path, content, before); NativeWorkspaceFiles.contentRevision++;
      return { path: path, bytes: bytes, written: true, before: before || '', after: content, created: before === undefined, version: version };
    });
  }

  // Capture before showing the confirmation, including for binary/image files.
  async removalVersion(path: string): Promise<string> {
    return withFileMutation(await this.fileKey(path), () => this.removalVersionUnlocked(path));
  }

  private async removalVersionUnlocked(path: string): Promise<string> {
    if (this.managed(path)) { return (await this.readUnlocked(path, new Cancellation())).version; }
    const mount = this.isShared(path) ? await this.requireMount(path) : undefined;
    const absolute = mount ? '' : await this.resolve(path, false, new Cancellation());
    const stat = mount ? await this.externalStat(mount.folder, mount.relative) : await this.optionalStat(absolute);
    if (!stat) { throw new ToolFailure('FS_STALE_VERSION', t('文件已变化，请重新打开并检查。'), 'read_file', { path: path }); }
    if (!stat.isFile() || stat.isSymbolicLink()) { throw new Error(t('请选择普通文件。')); }
    const file = mount ? await this.openExternal(mount.folder, mount.relative, fs.OpenMode.READ_ONLY | fs.OpenMode.NOFOLLOW) :
      await fs.open(absolute, fs.OpenMode.READ_ONLY | fs.OpenMode.NOFOLLOW);
    try {
      const hash = cryptoFramework.createMd('SHA256');
      const buffer = new ArrayBuffer(64 * 1024);
      while (true) {
        const count = await fs.read(file.fd, buffer);
        if (count === 0) { break; }
        await hash.update({ data: new Uint8Array(buffer, 0, count) });
      }
      return new util.Base64Helper().encodeToStringSync((await hash.digest()).data);
    } finally { await fs.close(file); }
  }

  async remove(path: string, version: string): Promise<void> {
    return withFileMutation(await this.fileKey(path), async () => {
      if (await this.removalVersionUnlocked(path) !== version) {
        throw new ToolFailure('FS_STALE_VERSION', t('文件已变化，请重新打开并检查。'), 'read_file', { path: path });
      }
      const managed = this.managed(path);
      if (managed) { await managed.write(path); }
      else if (this.isShared(path)) {
        const mount = await this.requireMount(path);
        await this.unlinkExternal(mount.folder, mount.relative);
      } else { await fs.unlink(await this.resolve(path, false, new Cancellation())); }
      NativeWorkspaceFiles.contentRevision++;
    });
  }

  private async mutate(path: string, content: string, edits: TextEdit[], cancellation: Cancellation,
    guard?: WorkspaceWriteGuard, capture: boolean = true): Promise<WorkspaceWrite> {
    cancellation.check();
    const absolute = await this.resolve(path, true, cancellation);
    const existing = await this.optionalStat(absolute);
    if (existing && (!existing.isFile() || existing.isSymbolicLink())) {
      throw new Error(t("只能写入普通文件，不能覆盖目录或符号链接。"));
    }
    if (guard && guard.version === null && existing) { throw new ToolFailure('FS_NOT_OBSERVED', t('覆盖已有文件前，请先用 read_file 读取。'), 'read_file', { path: path }); }
    const original = existing ? await this.readUnlocked(path, cancellation) : undefined;
    if (guard && guard.version !== null && (!original || original.version !== guard.version)) {
      throw new ToolFailure('FS_STALE_VERSION', t('文件自上次读取后已变化，请重新读取再修改。'), 'read_file', { path: path });
    }
    const before = original ? original.content : '';
    if (edits.length > 0) { content = applyTextEdits(before, edits); }
    // Some device SDKs return undefined for encodeInto(''), despite its declared return type.
    const bytes = content.length === 0 ? new Uint8Array(0) : new util.TextEncoder().encodeInto(content);
    if (content.includes('\u0000')) {
      throw new Error(t('文本不能包含空字符。'));
    }
    const version = await contentVersion(content);
    if (capture) { await this.capture(path, existing !== undefined, cancellation, before); }
    await this.replaceBytes(absolute, bytes, cancellation);
    return { path: path, bytes: bytes.byteLength, written: true, before: before, after: content, created: !existing, version: version };
  }

  private async replaceBytes(absolute: string, bytes: Uint8Array, cancellation: Cancellation): Promise<void> {
    cancellation.check();
    const parent = absolute.slice(0, absolute.lastIndexOf('/'));
    const temporary = parent + '/.tinybot-' + util.generateRandomUUID() + '.tmp';
    const file = await fs.open(temporary, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.NOFOLLOW);
    try {
      try {
        await this.writeFd(file.fd, bytes, cancellation);
        await fs.fsync(file.fd);
      } finally {
        await fs.close(file);
      }
      cancellation.check();
      await fs.rename(temporary, absolute);
    } catch (error) {
      try {
        await fs.unlink(temporary);
      } catch (cleanupError) {
        throw new Error((error as Error).message + t("；临时文件清理也失败：") + (cleanupError as Error).message);
      }
      throw error as Error;
    }
    NativeWorkspaceFiles.contentRevision++;
  }

  private async mutateExternal(mount: MountPath, path: string, content: string, edits: TextEdit[],
    cancellation: Cancellation, guard?: WorkspaceWriteGuard, capture: boolean = true): Promise<WorkspaceWrite> {
    if (!mount.relative) { throw new Error(t("请选择共享文件夹中的文件。")); }
    cancellation.check();
    const existing = await this.externalStat(mount.folder, mount.relative);
    if (existing && (!existing.isFile() || existing.isSymbolicLink())) {
      throw new Error(t("只能写入普通文件，不能覆盖目录或符号链接。"));
    }
    if (guard && guard.version === null && existing) { throw new ToolFailure('FS_NOT_OBSERVED', t('覆盖已有文件前，请先用 read_file 读取。'), 'read_file', { path: path }); }
    const original = existing ? await this.readUnlocked(path, cancellation) : undefined;
    if (guard && guard.version !== null && (!original || original.version !== guard.version)) {
      throw new ToolFailure('FS_STALE_VERSION', t('文件自上次读取后已变化，请重新读取再修改。'), 'read_file', { path: path });
    }
    const before = original ? original.content : '';
    if (edits.length > 0) { content = applyTextEdits(before, edits); }
    const bytes = content.length === 0 ? new Uint8Array(0) : new util.TextEncoder().encodeInto(content);
    if (content.includes('\u0000')) { throw new Error(t('文本不能包含空字符。')); }
    const version = await contentVersion(content);
    // Public providers may allow open/write while rejecting rename/unlink. Never truncate on open.
    // Keep the first unreviewed backup in our private workspace before touching target bytes.
    let stage = 'backup';
    let file: fs.File;
    try {
      if (capture) { await this.capture(path, existing !== undefined, cancellation, before); }
      cancellation.check();
      stage = 'open';
      file = await this.openExternal(mount.folder, mount.relative,
        fs.OpenMode.READ_WRITE | fs.OpenMode.NOFOLLOW | (existing ? 0 : fs.OpenMode.CREATE));
    } catch (error) {
      if (error instanceof ToolFailure) { throw error; }
      throw this.externalFailure(stage, mount.folder, mount.relative, error as BusinessError);
    }
    let failure: Error | undefined;
    try {
      stage = 'verify';
      const opened = await readUtf8File(file.fd, cancellation);
      if (opened !== before) {
        throw new ToolFailure('FS_STALE_VERSION', t('文件自上次读取后已变化，请重新读取再修改。'), 'read_file', { path: path });
      }
      stage = 'write';
      await this.writeFd(file.fd, bytes, cancellation);
      stage = 'truncate';
      cancellation.check();
      await fs.truncate(file.fd, bytes.byteLength);
      stage = 'fsync';
      await fs.fsync(file.fd);
    } catch (error) {
      failure = error as Error;
    }
    try { await fs.close(file); }
    catch (error) {
      if (!failure) { stage = 'close'; failure = error as Error; }
      else { failure = new Error(failure.message + '; close: ' + (error as Error).message); }
    }
    if (failure) {
      if (failure instanceof ToolFailure && failure.code !== 'CANCELLED') { throw failure; }
      const message = t('共享文件保存失败，文件可能只写入了一部分。请打开文件查看修改前备份，恢复或导出后再重试。') +
        ' (' + stage + '): ' + failure.message;
      if (failure instanceof ToolFailure) {
        failure.message = message; failure.recovery = 'inspect_backup';
        failure.details = { path: path, category: stage }; throw failure;
      }
      throw new ToolFailure('FS_EXTERNAL_IO', message, 'inspect_backup',
        { path: path, category: stage, nativeCode: (failure as BusinessError).code });
    }
    return { path: path, bytes: bytes.byteLength, written: true, before: before, after: content, created: !existing, version: version };
  }

  private async writeFd(fd: number, bytes: Uint8Array, cancellation: Cancellation): Promise<void> {
    let written = 0;
    while (written < bytes.byteLength) {
      cancellation.check();
      const count = await fs.write(fd, bytes.buffer.slice(written), { offset: written });
      if (count <= 0) { throw new Error(t("工作区文件写入未完成。")); }
      written += count;
    }
  }

  private async baselinePath(path: string): Promise<string> {
    const mount = this.mountPath(path);
    let key = encodeURIComponent(path);
    // Legacy local keys are ASCII. Keep every name that fits the 255-byte component
    // limit, including ".json". A literal @ cannot collide with encodeURIComponent.
    if (mount || key.length + '.json'.length > 255) {
      // A shared file keeps its URI identity even if its mount is renamed.
      const identity = mount ? this.externalUri(mount.folder, mount.relative) : path;
      key = (mount ? 'shared-' : 'local@') + (await contentVersion(identity))
        .replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
    }
    return this.root + '/.tinybot-review/' + key + '.json';
  }

  async baseline(path: string): Promise<FileBaseline | undefined> {
    if (this.isCloudPath(path)) { return undefined; }
    workspaceRelativePath(path, false);
    const location = await this.baselinePath(path);
    if (!await fs.access(location)) { return undefined; }
    const item = JSON.parse(await fs.readText(location)) as FileBaseline;
    const mount = this.mountPath(path);
    if ((mount ? item.sourceUri !== this.externalUri(mount.folder, mount.relative) : item.path !== path || item.sourceUri !== undefined) ||
      typeof item.content !== 'string' || typeof item.existed !== 'boolean') { throw new Error(t("文件基线损坏。")); }
    item.path = path;
    return item;
  }

  private async capture(path: string, existed: boolean, cancellation: Cancellation, content: string): Promise<void> {
    const directory = this.root + '/.tinybot-review';
    if (!await fs.access(directory)) { await fs.mkdir(directory, true); }
    await this.requireDirectory(directory);
    if (await this.baseline(path)) { return; }
    cancellation.check();
    const mount = this.mountPath(path);
    const text = JSON.stringify({ path: path, existed: existed, content: content,
      sourceUri: mount ? this.externalUri(mount.folder, mount.relative) : undefined } as FileBaseline);
    const temporary = directory + '/pending-' + util.generateRandomUUID();
    const file = await fs.open(temporary, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.NOFOLLOW);
    try {
      const bytes = new util.TextEncoder().encodeInto(text); let offset = 0;
      while (offset < bytes.byteLength) {
        const count = await fs.write(file.fd, bytes.buffer.slice(offset), { offset: offset });
        if (count <= 0) { throw new Error(t("文件基线写入未完成。")); } offset += count;
      }
      await fs.fsync(file.fd);
    } finally { await fs.close(file); }
    await fs.rename(temporary, await this.baselinePath(path));
  }

  private async acceptUnlocked(path: string): Promise<void> {
    if (await this.baseline(path)) { await fs.unlink(await this.baselinePath(path)); }
  }

  async restore(path: string, expected: string): Promise<void> {
    workspaceRelativePath(path, false);
    if (this.isShared(path)) {
      const mount = await this.requireMount(path);
      return withFileMutation(this.externalUri(mount.folder, mount.relative), async () => {
        const baseline = await this.baseline(path);
        if (!baseline) { throw new Error(t("没有保存的修改基线。")); }
        const current = await this.readUnlocked(path, new Cancellation());
        if (current.content !== expected) { throw new Error(t("文件已变化，请重新打开并检查。")); }
        if (baseline.existed) {
          await this.mutateExternal(mount, path, baseline.content, [], new Cancellation(), { version: current.version }, false);
        } else { await this.unlinkExternal(mount.folder, mount.relative); }
        await this.acceptUnlocked(path);
      });
    }
    return withFileMutation(this.root + '/' + path, () => this.restoreUnlocked(path, expected));
  }

  private async restoreUnlocked(path: string, expected: string): Promise<void> {
    const baseline = await this.baseline(path);
    if (!baseline) { throw new Error(t("没有保存的修改基线。")); }
    const current = await this.readUnlocked(path, new Cancellation());
    if (current.content !== expected) { throw new Error(t("文件已变化，请重新打开并检查。")); }
    if (baseline.existed) { await this.mutate(path, baseline.content, [], new Cancellation(), { version: current.version }, false); }
    else { await fs.unlink(await this.checkedPath(path)); NativeWorkspaceFiles.contentRevision++; }
    await this.acceptUnlocked(path);
  }

  isShared(path: string): boolean {
    return (this.initialMounts.length > 0 || this.mounts.length > 0) &&
      (path === SHARED_FOLDER_ROOT || path.startsWith(SHARED_FOLDER_ROOT + '/'));
  }

  private mountPath(path: string): MountPath | undefined {
    if (!this.isShared(path)) { return undefined; }
    const rest = path === SHARED_FOLDER_ROOT ? '' : path.slice(SHARED_FOLDER_ROOT.length + 1);
    const slash = rest.indexOf('/');
    const name = slash < 0 ? rest : rest.slice(0, slash);
    const folder = this.mounts.find((item: SharedFolder) => item.name === name);
    if (!folder) { return undefined; }
    return { folder: folder, relative: slash < 0 ? '' : rest.slice(slash + 1) };
  }

  private cloudMount(path: string): MountPath | undefined {
    const mount = this.mountPath(path);
    return mount?.folder.webDavConnectionId !== undefined ? mount : undefined;
  }

  private async writeCloud(mount: MountPath, path: string, content: string, edits: TextEdit[],
    version: string | null | undefined, cancellation: Cancellation): Promise<WorkspaceWrite> {
    this.requireCloudWrite(path, mount.folder);
    await this.approveCloudWrite?.(path, cancellation);
    return this.cloud.write(mount, path, content, edits, version, cancellation,
      () => this.requireCloudWrite(path, mount.folder));
  }

  private requireCloudWrite(path: string, initial: SharedFolder): void {
    const current = this.cloudMount(path)?.folder;
    if (!current || current.id !== initial.id || current.uri !== initial.uri || current.webDavConnectionId !== initial.webDavConnectionId) {
      throw new ToolFailure('SHARED_FOLDER_AUTH_REQUIRED', t('共享文件夹不存在，可能已在项目设置中移除。'), 'reselect_shared_folder');
    }
  }

  private async requireMount(path: string, createParents: boolean = false): Promise<MountPath> {
    workspaceRelativePath(path, false);
    await this.activate();
    const mount = this.mountPath(path);
    if (!mount) { throw new Error(t('共享文件夹不存在，可能已在项目设置中移除。')); }
    if (mount.folder.webDavConnectionId !== undefined) {
      throw new ToolFailure('TOOL_UNAVAILABLE', t('此操作仅支持本地文件。'), 'choose_another_path');
    }
    const parts = mount.relative.length > 0 ? mount.relative.split('/') : [];
    let relative = '';
    for (let index = -1; index < parts.length; index++) {
      if (index >= 0) { relative += (relative ? '/' : '') + parts[index]; }
      let stat = await this.externalStat(mount.folder, relative);
      if (!stat && createParents && index >= 0 && index < parts.length - 1) {
        await this.mkdirExternal(mount.folder, relative);
        stat = await this.externalStat(mount.folder, relative);
      }
      if (stat?.isSymbolicLink()) { throw new Error(t('工作区工具不允许访问符号链接。')); }
      if (index < parts.length - 1 && (!stat || !stat.isDirectory())) {
        throw new Error(t('工作区路径中的父目录不存在或不是目录。'));
      }
    }
    return mount;
  }

  private async activate(): Promise<void> {
    if (this.mounts.length > 0) { await ProjectFolderAccess.activate(this.mounts); }
  }

  private externalUri(folder: SharedFolder, relative: string): string {
    const base = folder.uri.replace(/\/+$/, '');
    if (!relative) { return base; }
    return base + '/' + relative.split('/').map((part: string) => encodeURIComponent(part)).join('/');
  }

  // Directory APIs take the structured path; the full picker URI is not a POSIX path.
  private externalPath(folder: SharedFolder, relative: string): string {
    const base = new fileUri.FileUri(folder.uri).path.replace(/\/+$/, '');
    return relative ? base + '/' + relative : base;
  }

  private async openExternal(folder: SharedFolder, relative: string, mode: number): Promise<fs.File> {
    try {
      return await fs.open(this.externalPath(folder, relative), mode);
    } catch (error) {
      try { return await fs.open(this.externalUri(folder, relative), mode); }
      catch (uriError) {
        // URI providers may only open existing files even when CREATE is requested.
        const failure = this.externalFailure('open', folder, relative, error as BusinessError);
        failure.message += '; URI (' + (uriError as BusinessError).code + '): ' + (uriError as Error).message;
        throw failure;
      }
    }
  }

  private async externalStat(folder: SharedFolder, relative: string): Promise<fs.Stat | undefined> {
    let first: Error | undefined;
    try {
      return await fs.lstat(this.externalPath(folder, relative));
    } catch (error) {
      first = error as Error;
      if ((error as BusinessError).code === 13900002) { return undefined; }
    }
    try {
      return await fs.lstat(this.externalUri(folder, relative));
    } catch (error) {
      if ((error as BusinessError).code === 13900002) { return undefined; }
      throw first || error as Error;
    }
  }

  private async externalList(mount: MountPath, path: string, cancellation: Cancellation, offset?: number): Promise<WorkspaceListing> {
    let names: string[];
    try {
      names = await fs.listFile(this.externalPath(mount.folder, mount.relative), { recursion: false });
    } catch (error) {
      try {
        names = await fs.listFile(this.externalUri(mount.folder, mount.relative), { recursion: false });
      } catch (_) {
        throw new Error(t('无法列出共享文件夹：') + (error as Error).message);
      }
    }
    names = names.filter((name: string) => !name.startsWith('.tinybot-'));
    return this.listNamedEntries(path, names, cancellation, async (name): Promise<WorkspaceEntry> => {
      const stat = await this.externalStat(mount.folder, (mount.relative ? mount.relative + '/' : '') + name);
      return statEntry(name, stat, offset === undefined);
    }, offset);
  }

  private async mkdirExternal(folder: SharedFolder, relative: string): Promise<void> {
    try {
      await fs.mkdir(this.externalPath(folder, relative), true);
    } catch (error) {
      if ((error as BusinessError).code === 13900015) { return; }
      try {
        await fs.mkdir(this.externalUri(folder, relative), true);
      } catch (fallback) {
        if ((fallback as BusinessError).code === 13900015) { return; }
        throw error as Error;
      }
    }
  }

  private externalFailure(operation: string, folder: SharedFolder, relative: string, error: BusinessError): ToolFailure {
    return new ToolFailure('FS_EXTERNAL_IO', 'Shared folder ' + operation + ' failed (' + error.code + '): ' +
      error.message, 'inspect_error', { path: SHARED_FOLDER_ROOT + '/' + folder.name + '/' + relative,
        category: operation, nativeCode: error.code });
  }

  private async unlinkExternal(folder: SharedFolder, relative: string): Promise<void> {
    try {
      await fs.unlink(this.externalPath(folder, relative));
    } catch (error) {
      await fs.unlink(this.externalUri(folder, relative));
    }
  }

  // Every component is checked: a nested symlink must never widen the workspace.
  private async resolve(path: string, createParents: boolean, cancellation: Cancellation, probe: boolean = false): Promise<string> {
    cancellation.check();
    if (!this.root.startsWith('/') || this.root.endsWith('/')) {
      throw new Error(t("会话工作区尚未就绪。"));
    }
    const relative = workspaceRelativePath(path || '.', !createParents);
    await this.requireDirectory(this.root.slice(0, this.root.lastIndexOf('/')));
    await this.requireDirectory(this.root);
    let current = this.root;
    const parts = relative.length > 0 ? relative.split('/') : [];
    for (let index = 0; index < parts.length; index++) {
      cancellation.check();
      current += '/' + parts[index];
      let stat = await this.optionalStat(current);
      if (!stat && probe) { return ''; }
      if (!stat && createParents && index < parts.length - 1) {
        await fs.mkdir(current, true);
        stat = await fs.lstat(current);
      }
      if (stat?.isSymbolicLink()) {
        throw new Error(t("工作区工具不允许访问符号链接。"));
      }
      if (index < parts.length - 1 && (!stat || !stat.isDirectory())) {
        throw new Error(t("工作区路径中的父目录不存在或不是目录。"));
      }
    }
    return current;
  }

  private async requireDirectory(path: string): Promise<void> {
    const stat = await fs.lstat(path);
    if (!stat.isDirectory() || stat.isSymbolicLink()) {
      throw new Error(t("工作区路径必须是目录，不能是符号链接。"));
    }
  }

  private async optionalStat(path: string): Promise<fs.Stat | undefined> {
    try {
      return await fs.lstat(path);
    } catch (error) {
      if ((error as BusinessError).code === 13900002) {
        return undefined;
      }
      throw error as Error;
    }
  }
}
