import { copyData } from '../model/DataCopy';
import { skillArchiveName, verifySkillBackup } from './NativeSkillPackages';
import { HUB_ARCHIVE_BYTES } from '../model/SkillHub';
import { canRestoreSkill } from '../model/BackupSettings';
import { resolveBackupConflicts } from './BackupConflicts';
import { BackupKeyPayload, attachBackupKeys } from './BackupKeyRestore';
import { CredentialStore } from './CredentialStore';
import { huaweiAccount } from './HuaweiAccount';
import { CredentialVault } from './ProfileSettings';
import { EncryptedBackupKeys, encryptBackupKeys, decryptBackupKeys } from './BackupKeys';
import { Diagnostics } from '../model/Diagnostics';
import { LogError } from '../model/DiagnosticLog';
import { ProjectData, projectIndex, validateProjects, workspaceLookup } from '../model/Project';
import { t } from '../model/I18n';
import { common } from '@kit.AbilityKit';
import { fileIo as fs, picker } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { cloudConfiguration } from '../model/CloudConfiguration';
import { AppData, ThreadData, parseAppData } from '../model/Conversation';
import { Attachment } from '../model/Productivity';
import { threadAttachments } from '../model/ThreadAttachments';
import { WorkspaceStore } from '../model/WorkspaceStore';
import { workspaceRelativePath } from './WorkspaceTools';
import { Attachments, writeBytes } from './Attachments';
import { copyFileBytes } from './FileBytes';
import { readUtf8File } from './TextFiles';
import { BackupBlob, OpenBackupArchive, openBackupArchive, writeBackupArchive } from './BackupArchive';
import { NativeWorkspaceFiles } from './NativeWorkspaceFiles';
import { ArkDataWorkspace, isManagedWorkspaceRecord } from './ArkDataWorkspace';
import { parseLifeBoard } from '../model/LifeBoard';
import { Cancellation, RunCancelledError } from './Cancellation';
import { WorkspaceRetention } from './WorkspaceRetention';
import { parsePanelRecord } from '../model/LifePanel';
import { BackupDeviceState, captureBackupDeviceState, validateBackupDeviceState, mergeBackupDeviceState } from './BackupDeviceState';
import { captureBackupConnections, prepareBackupConnections, RestoredPanelFile } from './BackupConnectionsIO';
import { attachBackupImport, BackupImportActions, rollbackBackupActions, rollbackBackupFailure } from '../model/BackupImport';
import { SessionImportCandidate } from './SessionCandidates';
import { BackupConnections, backupSearchConfig } from '../model/BackupConnections';
import { validateSubagentSessions } from '../model/Subagent';
import { BackupRestoreReport, attachBackupRestoreReport } from '../model/BackupRestoreReport';
export type BackupConflictMode = 'skip' | 'copy';
type BackupRestoreApproval = (report: BackupRestoreReport) => Promise<boolean>;

async function approveRestore(report: BackupRestoreReport, cancellation: Cancellation,
  approve?: (report: BackupRestoreReport) => Promise<boolean>): Promise<void> {
  cancellation.check();
  if (approve && !await approve(report)) { throw new RunCancelledError(); }
  cancellation.check();
}

interface BackupFile { threadId?: string; workspaceId?: string; path: string; bytes: string; }
interface BackupAttachment { id: string; bytes: string; }
interface BackupEnvelope { skillArchives?: BackupAttachment[]; protectedKeys?: EncryptedBackupKeys; deviceState?: BackupDeviceState; orphanWorkspaceIds?: string[]; format: string; data: AppData; attachments: BackupAttachment[]; files: BackupFile[]; miniAppWorkspaceIds?: string[]; lifePanelWorkspaceIds?: string[]; lifeBoardWorkspaceIds?: string[]; lifePanelSourceWorkspaceIds?: string[]; }
// The first category to claim a workspace determines its position and owner in the archive.
function claimWorkspaces(roots: Set<string>, ids: string[]): string[] {
  const added: string[] = [];
  for (const id of ids) {
    if (roots.has(id)) { continue; }
    roots.add(id);
    added.push(id);
  }
  return added;
}

interface PreparedFile { files: NativeWorkspaceFiles; path: string; version: string; }
async function rollbackPreparedFiles(files: PreparedFile[]): Promise<void> {
  const failures: string[] = [];
  for (let i = files.length - 1; i >= 0; i--) {
    const item: PreparedFile = files[i];
    try { await item.files.remove(item.path, item.version); }
    catch (error) { failures.push((error as Error).message); }
  }
  if (failures.length) { throw new Error('Backup file rollback failed: ' + failures.join('; ')); }
}
class NativeBackupImport implements BackupImportActions {
  private context: common.UIAbilityContext;
  private local: AppData;
  private connections?: BackupConnections;
  private panels: RestoredPanelFile[];
  private workspaces: Map<string, string>;
  private deviceState?: BackupDeviceState;
  private files: PreparedFile[];
  constructor(context: common.UIAbilityContext, local: AppData, connections: BackupConnections | undefined,
    panels: RestoredPanelFile[], workspaces: Map<string, string>, deviceState: BackupDeviceState | undefined, files: PreparedFile[]) {
    this.context = context; this.local = local; this.connections = connections;
    this.panels = panels; this.workspaces = workspaces; this.deviceState = deviceState;
    this.files = files;
  }
  async prepare(candidate: SessionImportCandidate): Promise<() => Promise<void>> {
    const discard = (): Promise<void> => rollbackPreparedFiles(this.files);
    try {
      const preparing: Promise<() => Promise<void>> = prepareBackupConnections(this.context.getApplicationContext().filesDir,
        this.local, candidate, this.connections, this.panels, this.workspaces);
      const rollback = await preparing;
      return () => rollbackBackupActions([rollback, discard]);
    } catch (error) {
      await rollbackBackupFailure(error as Error, discard);
      throw error as Error;
    }
  }
  finish(): Promise<void> { return mergeBackupDeviceState(this.context, this.deviceState); }
  discard(): Promise<void> { return rollbackPreparedFiles(this.files); }
}
// v3 bytes fields are canonical decimal blob indices; v1/v2 fields contain Base64.
function blobIndex(value: string, archive: OpenBackupArchive): number {
  const index = Number(value);
  if (!Number.isSafeInteger(index) || index < 0 || index >= archive.sizes.length || String(index) !== value) {
    throw new Error(t('备份文件无效。'));
  }
  return index;
}
function payloadSize(value: string, archive?: OpenBackupArchive): number {
  if (archive) { return archive.sizes[blobIndex(value, archive)]; }
  return new util.Base64Helper().decodeSync(value).byteLength;
}
async function writePayload(value: string, path: string, archive?: OpenBackupArchive): Promise<void> {
  if (archive) { await copyFileBytes(await archive.extract(blobIndex(value, archive)), path); }
  else { await writeBytes(path, new util.Base64Helper().decodeSync(value).buffer as ArrayBuffer); }
}
function allAttachments(data: AppData, inspect?: (thread: ThreadData, item: Attachment) => void): Attachment[] {
  const result = new Map<string, Attachment>();
  for (const thread of data.threads) {
    for (const item of threadAttachments(thread)) {
      const previous = result.get(item.id);
      if (previous && previous.size !== item.size) { throw new Error(t('备份缺少附件或大小不一致。')); }
      inspect?.(thread, item);
      result.set(item.id, item);
    }
  }
  return Array.from(result.values());
}
// Serialize backup operations across storage destinations, including after a page is reopened.
let operating: boolean = false;
export function backupBusy(): boolean { return operating; }
export async function withBackupOperation<T>(action: () => Promise<T>): Promise<T> {
  if (operating) { throw new Error(t('另一项备份操作正在进行，请稍后再试。')); }
  operating = true;
  try { return await action(); } finally { operating = false; }
}

function redactBackupSettings(data: AppData): void {
  data.config.credentialAlias = ''; data.config.configured = false;
  for (const profile of data.providerProfiles || []) { profile.credentialAlias = ''; profile.balanceCredentialAlias = undefined; profile.noApiKey = true; profile.enabled = false; }
  for (const server of data.productivity?.servers || []) { server.enabled = server.enabled && !server.credentialAlias && !server.authType; server.credentialAlias = ''; server.authType = undefined; }
  if (data.productivity?.options?.search) {
    data.productivity.options.search = backupSearchConfig(data.productivity.options.search);
  }
}

// Cloud writers have no access to an archive builder that enumerates workspace files.
export async function createConfigurationFile(context: common.UIAbilityContext, source: AppData, openID: string,
  cancellation?: Cancellation): Promise<string> {
  cancellation?.check();
  const settings = cloudConfiguration(source);
  const data = copyData(settings);
  redactBackupSettings(data);
  const connections = await captureBackupConnections(settings, context.getApplicationContext().filesDir, [], false);
  const envelope: BackupEnvelope = { format: 'tinybot-harmony.config.v1', data: data, attachments: [], files: [],
    deviceState: await captureBackupDeviceState(context, true) };
  if (settings.providerProfiles?.length || connections.mcp?.length || connections.mail?.length ||
    connections.search?.key || connections.search?.tavilyKey) {
    envelope.protectedKeys = await encryptBackupKeys(settings, openID, new CredentialStore(), connections);
  }
  const path = context.cacheDir + '/backup-' + util.generateRandomUUID() + '.tinybot';
  await writeBackupArchive(path, JSON.stringify(envelope), [], cancellation);
  return path;
}

// All destinations share one archive; API keys only appear in the encrypted section.
export async function createBackupFile(context: common.UIAbilityContext, snapshot: AppData, vault: CredentialVault = new CredentialStore(), authorizedOpenID?: string, cancellation?: Cancellation): Promise<string> {
  cancellation?.check();
  const openID = authorizedOpenID ?? await huaweiAccount.backupOpenID(context);
  cancellation?.check();
  const data = copyData(snapshot);
  // Keep the field for older readers, without exporting retired prompt templates.
  if (data.productivity) { data.productivity.templates = []; }
  const envelope: BackupEnvelope = { format: 'tinybot-harmony.backup.v4', data: data, attachments: [], files: [], deviceState: await captureBackupDeviceState(context) };
  validateProjects(data);
  for (const project of data.projects || []) {
    if (project.sharedFolders) { project.sharedFolders = project.sharedFolders.filter((folder) => folder.webDavConnectionId === undefined); }
  }
  cancellation?.check();
  redactBackupSettings(data);
  const sources: BackupBlob[] = [];
  for (const skill of data.extensions?.skills || []) {
    cancellation?.check();
    const id = skill.source?.archive;
    if (!id) { continue; }
    const path = context.getApplicationContext().filesDir + '/skillhub/' + skillArchiveName(id);
    // A configuration from another device may still be awaiting an explicit download.
    if (!await fs.access(path)) { continue; }
    if (!envelope.skillArchives) { envelope.skillArchives = []; }
    envelope.skillArchives.push({ id: id, bytes: String(sources.length) });
    sources.push(path);
  }
  const originals = new Set<string>();
  const workspaceFor = workspaceLookup(data);
  const attachments = allAttachments(data, (thread, item) => {
    if (!item.original) { return; }
    if (item.workspaceId !== workspaceFor(thread)) { throw new Error(t('备份附件无效。')); }
    originals.add(item.workspaceId + '/' + item.path);
  });
  for (const item of attachments) {
    cancellation?.check();
    const source = Attachments.path(item);
    if ((await fs.stat(source)).size !== item.size) { throw new Error(t('备份缺少附件或大小不一致。')); }
    envelope.attachments.push({ id: item.id, bytes: String(sources.length) }); sources.push(source);
  }
  const workspaces = new WorkspaceStore(context.getApplicationContext().filesDir);
  const projectRoots = new Set((data.projects || []).map((project) => project.workspaceId));
  const roots = new Set(projectRoots);
  for (const thread of data.threads) { if (!thread.projectId) { roots.add(thread.id); } }
  const ownership = await WorkspaceRetention.inventory(workspaces.rootDir, cancellation);
  const claimManifest = (kind: string): string[] =>
    claimWorkspaces(roots, ownership.filter((item) => item.manifests.includes(kind)).map((item) => item.id));
  envelope.miniAppWorkspaceIds = claimManifest('mini-apps');
  envelope.lifePanelWorkspaceIds = claimManifest('life-panels');
  envelope.lifeBoardWorkspaceIds = claimManifest('life-boards');
  envelope.lifePanelSourceWorkspaceIds = claimWorkspaces(roots, ownership.flatMap((item) => item.sources));
  for (const id of envelope.lifePanelSourceWorkspaceIds) { await workspaces.requireWorkspace(id); }
  envelope.orphanWorkspaceIds = claimWorkspaces(roots, ownership.map((item) => item.id));
  for (const workspaceId of roots) {
    const root = workspaces.pathFor(workspaceId); const pending = [''];
    if (!projectRoots.has(workspaceId) && !await fs.access(root)) { continue; }
    await workspaces.requireWorkspace(workspaceId);
    const managed = ArkDataWorkspace.forRoot(root);
    if (managed) {
      for (const path of await managed.paths()) {
        cancellation?.check();
        const text = await managed.read(path), parts = path.split('/');
        if (text === undefined) { throw new Error(t('备份文件无效。')); }
        if (parts[0] === 'life-panels') { parsePanelRecord(text, parts[1]); }
        else { parseLifeBoard(text, parts[1]); }
        envelope.files.push({ workspaceId: workspaceId, path: path, bytes: String(sources.length) });
        sources.push(new util.TextEncoder().encodeInto(text));
      }
    }
    while (pending.length) {
      cancellation?.check();
      const directory = pending.shift() || '';
      for (const name of await fs.listFile(root + (directory ? '/' + directory : ''))) {
        if (name.startsWith('.tinybot-')) { continue; }
        const path = (directory ? directory + '/' : '') + name; workspaceRelativePath(path, false);
        if (managed && isManagedWorkspaceRecord(path)) { continue; }
        const absolute = root + '/' + path; const stat = await fs.lstat(absolute);
        if (stat.isSymbolicLink()) { throw new Error(t("备份不支持符号链接：") + path); }
        if (stat.isDirectory()) { pending.push(path); }
        else if (stat.isFile()) {
          // Retired mini-app files are opaque user data; keep their original bytes in backups.
          if (/^(life-panels|life-boards)\/[^/]+\/(panel|board)\.json$/.test(path)) {
            const text = await fs.readText(absolute), parts = path.split('/');
            if (parts[0] === 'life-panels') { parsePanelRecord(text, parts[1]); }
            else { parseLifeBoard(text, parts[1]); }
          }
          // Original attachment bytes are already in the attachment section, including shared project copies.
          if (originals.has(workspaceId + '/' + path)) { continue; }
          envelope.files.push({ workspaceId: workspaceId, path: path, bytes: String(sources.length) }); sources.push(absolute);
        }
      }
    }
  }
  const connections = await captureBackupConnections(snapshot, context.getApplicationContext().filesDir, ownership);
  if ((snapshot.providerProfiles || []).length || (connections.mcp || []).length || (connections.mail || []).length ||
    (connections.panels || []).length || connections.search?.key || connections.search?.tavilyKey || connections.feedbackIdentity) {
    envelope.protectedKeys = await encryptBackupKeys(snapshot, openID, vault, connections);
  }
  const path = context.cacheDir + '/backup-' + util.generateRandomUUID() + '.tinybot';
  await writeBackupArchive(path, JSON.stringify(envelope), sources, cancellation);
  return path;
}
export async function exportBackup(context: common.UIAbilityContext, data: AppData): Promise<boolean> {
  const path = await createBackupFile(context, data);
  try {
    const timestamp = new Date().toISOString().replace(/[:.]/g, '-');
    const uris = await new picker.DocumentViewPicker(context).save({ newFileNames: ['Tinybot-' + timestamp + '.tinybot'] });
    if (!uris.length) { return false; }
    const input = await fs.open(path, fs.OpenMode.READ_ONLY | fs.OpenMode.NOFOLLOW);
    try {
      const output = await fs.open(uris[0], fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
      try {
        await fs.copyFile(input.fd, output.fd);
        if ((await fs.stat(input.fd)).size !== (await fs.stat(output.fd)).size) { throw new Error(t('文件写入未完成。')); }
        await fs.fsync(output.fd);
      } finally { await fs.close(output); }
    } finally { await fs.close(input); }
    return true;
  }
  finally { await fs.unlink(path); }
}
export async function readBackup(context: common.UIAbilityContext, local: AppData, cancellation?: Cancellation,
  approve?: BackupRestoreApproval): Promise<AppData | undefined> {
  cancellation?.check();
  const openID = await huaweiAccount.backupOpenID(context);
  cancellation?.check();
  const uris = await new picker.DocumentViewPicker(context).select({ maxSelectNumber: 1, fileSuffixFilters: ['Tinybot 备份|.tinybot,.json'] });
  cancellation?.check();
  if (!uris.length) { return undefined; }
  return readBackupFile(context, uris[0], local, openID, 'copy', cancellation, approve);
}
async function readBackupKeys(envelope: BackupEnvelope, openID: string): Promise<BackupKeyPayload | undefined> {
  if (envelope?.protectedKeys === undefined) { return undefined; }
  if (!envelope.protectedKeys || envelope.protectedKeys.version !== 2) { throw new Error(t('备份密钥格式无效。')); }
  return decryptBackupKeys(envelope.protectedKeys, openID, envelope.data);
}

function readConfigurationData(envelope: BackupEnvelope, fileCount: number, keys?: BackupKeyPayload): AppData {
  if (envelope?.format !== 'tinybot-harmony.config.v1' || !Array.isArray(envelope.files) ||
    !Array.isArray(envelope.attachments) || envelope.skillArchives !== undefined || fileCount || envelope.files.length || envelope.attachments.length ||
    !envelope.data?.config || !Array.isArray(envelope.data.threads) || envelope.data.threads.length ||
    envelope.data.projects?.length || envelope.deviceState?.usage.length ||
    keys?.connections?.panels?.length) { throw new Error(t('备份格式无效。')); }
  return parseAppData(JSON.stringify(cloudConfiguration(envelope.data)));
}

export async function verifyConfigurationBackup(context: common.UIAbilityContext, path: string, openID: string): Promise<void> {
  const archive = await openBackupArchive(path, context.cacheDir, async (metadata: string, fileCount: number) => {
    const envelope = JSON.parse(metadata) as BackupEnvelope;
    if (envelope?.deviceState !== undefined) { validateBackupDeviceState(envelope.deviceState); }
    readConfigurationData(envelope, fileCount, await readBackupKeys(envelope, openID));
  });
  if (!archive) { throw new Error(t('备份格式无效。')); }
  await archive.close();
}

export async function readBackupFile(context: common.UIAbilityContext, path: string, local: AppData, authorizedOpenID?: string,
  conflicts: BackupConflictMode = 'skip', cancellation: Cancellation = new Cancellation(), approve?: BackupRestoreApproval): Promise<AppData> {
  cancellation.check();
  const openID = authorizedOpenID ?? await huaweiAccount.backupOpenID(context);
  const started = Date.now();
  let archive: OpenBackupArchive | undefined;
  const preparedFiles: PreparedFile[] = [];
  try {
    let keys: BackupKeyPayload | undefined;
    archive = await openBackupArchive(path, context.cacheDir, async (metadata: string) => {
      keys = await readBackupKeys(JSON.parse(metadata) as BackupEnvelope, openID);
    }, cancellation);
    let text = archive?.metadata || '';
    if (!archive) {
      const file = await fs.open(path, fs.OpenMode.READ_ONLY | fs.OpenMode.NOFOLLOW);
      try { text = await readUtf8File(file.fd, cancellation); }
      finally { await fs.close(file); }
    }
    const envelope = JSON.parse(text) as BackupEnvelope;
    const formats = archive ? ['tinybot-harmony.backup.v3', 'tinybot-harmony.backup.v4', 'tinybot-harmony.config.v1'] : ['tinybot-harmony.backup.v1', 'tinybot-harmony.backup.v2'];
    if (!envelope || !formats.includes(envelope.format) || !Array.isArray(envelope.attachments) || !Array.isArray(envelope.files)) { throw new Error(t('备份格式无效。')); }
    if (!archive) { keys = await readBackupKeys(envelope, openID); }
    if (envelope.deviceState !== undefined) { validateBackupDeviceState(envelope.deviceState); }
    const importedPanels: RestoredPanelFile[] = [], importedWorkspaces = new Map<string, string>();
    const report: BackupRestoreReport = { added: 0, skipped: 0, copied: 0 };
    let result: AppData;
    if (envelope.format === 'tinybot-harmony.config.v1') {
      result = readConfigurationData(envelope, archive?.sizes.length ?? 0, keys);
      report.configurationOnly = true;
      await approveRestore(report, cancellation, approve);
    } else {
      result = await restoreEnvelope(context, local, envelope, archive, importedPanels, importedWorkspaces, preparedFiles, conflicts, report, cancellation, approve);
    }
    cancellation.check();
    attachBackupRestoreReport(result, report);
    if (keys) { attachBackupKeys(result, keys); }
    attachBackupImport(result, new NativeBackupImport(context, local, keys?.connections, importedPanels, importedWorkspaces, envelope.deviceState, preparedFiles));
    Diagnostics.log('info', 'backup', 'restore_completed', { durationMs: Date.now() - started, newChats: result.threads.length });
    return result;
  } catch (error) {
    if ((error as LogError).code !== 'CANCELLED') {
      Diagnostics.log('error', 'backup', 'restore_failed', { durationMs: Date.now() - started }, error as Error);
    }
    await rollbackBackupFailure(error as Error, () => rollbackPreparedFiles(preparedFiles));
    throw error as Error;
  } finally { await archive?.close(); }
}

async function restoreEnvelope(context: common.UIAbilityContext, local: AppData, envelope: BackupEnvelope,
  archive: OpenBackupArchive | undefined, importedPanels: RestoredPanelFile[], importedWorkspaces: Map<string, string>,
  preparedFiles: PreparedFile[], conflicts: BackupConflictMode, report: BackupRestoreReport,
  cancellation: Cancellation, approve?: BackupRestoreApproval): Promise<AppData> {
  const data = parseAppData(JSON.stringify(envelope.data));
  const legacy = envelope.format === 'tinybot-harmony.backup.v1';
  const root = context.getApplicationContext().filesDir;
  const workspace = new WorkspaceStore(root);
  const ids = await backupWorkspaceIds(envelope, data, legacy, archive, cancellation);
  for (const id of ids) { workspace.pathFor(id); }
  const payloads = validatePayloads(envelope, data, legacy, ids, archive, cancellation);
  const copied = await resolveBackupConflicts(local, data, conflicts === 'copy', report, cancellation);
  await planWorkspaces(local, data, ids, copied, workspace, importedWorkspaces, cancellation);
  Diagnostics.log('info', 'backup', 'restore_prepared', { newChats: data.threads.length, skippedChats: report.skipped });
  await approveRestore(report, cancellation, approve);

  // The caller owns rollback for every file staged after approval.
  const state: RestoreFiles = { workspace, attachmentRoot: root + '/attachments', archive, cancellation, preparedFiles };
  await stageSkills(root + '/skillhub', local, data, payloads.packages, state);
  await stageAttachments(data, payloads, state);
  const files = await stageWorkspaceFiles(envelope, legacy, importedWorkspaces, state);
  await remapPanels(envelope, importedWorkspaces, files, importedPanels, cancellation);
  await restoreThreadAttachments(data, payloads, state);
  redactBackupSettings(data);
  return data;
}

function addWorkspaceIds(roots: Set<string>, ids: string[] | undefined, legacy: boolean, manifests?: Set<string>): void {
  if (ids === undefined) { return; }
  if (!Array.isArray(ids) || (legacy && ids.length)) { throw new Error(t('备份文件无效。')); }
  for (const id of ids) {
    if (typeof id !== 'string' || roots.has(id) || (manifests && !manifests.has(id))) {
      throw new Error(t('备份文件无效。'));
    }
    roots.add(id);
  }
}

async function backupWorkspaceIds(envelope: BackupEnvelope, data: AppData, legacy: boolean,
  archive: OpenBackupArchive | undefined, cancellation: Cancellation): Promise<Set<string>> {
  if (legacy && (data.projects?.length || data.threads.some((thread) => thread.projectId !== undefined))) {
    throw new Error(t('备份格式无效。'));
  }
  const ids = new Set(data.threads.filter((thread) => !thread.projectId).map((thread) => thread.id)
    .concat((data.projects || []).map((project) => project.workspaceId)));
  const apps = new Set<string>(), panels = new Set<string>(), boards = new Set<string>();
  const panelFiles: BackupFile[] = [];
  for (const file of envelope.files) {
    if (!file || typeof file.path !== 'string') { throw new Error(t('备份文件无效。')); }
    const id = file.workspaceId;
    if (id && /^mini-apps\/[^/]+\/app\.json$/.test(file.path)) { apps.add(id); }
    if (id && /^life-boards\/[^/]+\/board\.json$/.test(file.path)) { boards.add(id); }
    if (/^life-panels\/[^/]+\/panel\.json$/.test(file.path)) {
      if (id) { panels.add(id); }
      panelFiles.push(file);
    }
  }
  addWorkspaceIds(ids, envelope.miniAppWorkspaceIds, legacy, apps);
  addWorkspaceIds(ids, envelope.lifePanelWorkspaceIds, legacy, panels);
  addWorkspaceIds(ids, envelope.lifeBoardWorkspaceIds, legacy, boards);
  addWorkspaceIds(ids, envelope.lifePanelSourceWorkspaceIds, legacy);
  const referenced = new Set<string>();
  for (const file of panelFiles) {
    cancellation.check();
    const text = archive ? await archive.readText(blobIndex(file.bytes, archive)) :
      new util.TextDecoder('utf-8').decodeToString(new util.Base64Helper().decodeSync(file.bytes));
    const source = parsePanelRecord(text, file.path.split('/')[1]).definition.source;
    if (source?.type === 'workspace-json' && source.workspaceId !== undefined) {
      if (!ids.has(source.workspaceId)) { throw new Error(t('备份文件无效。')); }
      referenced.add(source.workspaceId);
    }
  }
  if (envelope.lifePanelSourceWorkspaceIds?.some((id) => !referenced.has(id))) { throw new Error(t('备份文件无效。')); }
  addWorkspaceIds(ids, envelope.orphanWorkspaceIds, legacy);
  return ids;
}

interface RestoreAttachment {
  id: string;
  bytes: string;
  size: number;
}

interface RestorePayloads {
  attachments: Map<string, RestoreAttachment>;
  packages: Map<string, string>;
}

function validatePayloads(envelope: BackupEnvelope, data: AppData, legacy: boolean, workspaceIds: Set<string>,
  archive: OpenBackupArchive | undefined, cancellation: Cancellation): RestorePayloads {
  const attachments = new Map<string, RestoreAttachment>();
  for (const item of envelope.attachments) {
    cancellation.check();
    if (!item || typeof item.id !== 'string' || typeof item.bytes !== 'string' || attachments.has(item.id)) {
      throw new Error(t('备份附件无效。'));
    }
    attachments.set(item.id, { id: util.generateRandomUUID(), bytes: item.bytes, size: payloadSize(item.bytes, archive) });
  }
  for (const thread of data.threads) {
    cancellation.check();
    for (const item of threadAttachments(thread)) {
      if (attachments.get(item.id)?.size !== item.size) { throw new Error(t('备份缺少附件或大小不一致。')); }
    }
  }
  const paths = new Set<string>();
  for (const item of envelope.files) {
    cancellation.check();
    if (!item) { throw new Error(t("备份文件无效。")); }
    const id = legacy ? item.threadId : item.workspaceId;
    if (typeof id !== 'string' || !workspaceIds.has(id) || typeof item.bytes !== 'string' ||
      (legacy ? item.workspaceId !== undefined : item.threadId !== undefined)) {
      throw new Error(t('备份文件无效。'));
    }
    workspaceRelativePath(item.path, false);
    const key = id + '/' + item.path;
    if (paths.has(key)) { throw new Error(t('备份包含重复文件。')); }
    paths.add(key);
    payloadSize(item.bytes, archive);
  }
  const packages = new Map<string, string>();
  if (envelope.skillArchives !== undefined) {
    if (!archive || !Array.isArray(envelope.skillArchives)) { throw new Error(t('备份文件无效。')); }
    const archives = new Set((data.extensions?.skills || []).map((skill) => skill.source?.archive));
    for (const item of envelope.skillArchives) {
      if (!item || packages.has(item.id) || !archives.has(item.id) ||
        payloadSize(item.bytes, archive) > HUB_ARCHIVE_BYTES) { throw new Error(t('备份文件无效。')); }
      packages.set(item.id, item.bytes);
    }
  }
  if (archive) {
    const references = envelope.attachments.map((item) => item.bytes).concat(envelope.files.map((item) => item.bytes),
      Array.from(packages.values()));
    if (references.length !== archive.sizes.length || new Set(references).size !== references.length) { throw new Error(t('备份文件无效。')); }
  }
  return { attachments, packages };
}

async function planWorkspaces(local: AppData, data: AppData, workspaceIds: Set<string>, copiedThreads: Map<string, string>,
  workspace: WorkspaceStore, destinations: Map<string, string>, cancellation: Cancellation): Promise<void> {
  // Existing projects keep their roots. Only the staged copy can claim a new workspace.
  for (const id of workspaceIds) { destinations.set(id, copiedThreads.get(id) ?? id); }
  const localProjects = projectIndex(local);
  data.projects = (data.projects || []).map((project): ProjectData => {
    const previous = project.workspaceId;
    const existing = localProjects.get(project.id);
    if (existing) { project = copyData(existing); }
    else { project.workspaceId = 'project-' + util.generateRandomUUID(); }
    destinations.set(previous, project.workspaceId);
    return project;
  });
  const merged: AppData = { version: 2, config: local.config, activeThreadId: local.activeThreadId,
    threads: local.threads.concat(data.threads), projects: (local.projects || []).concat(data.projects
      .filter((project) => !localProjects.has(project.id))) };
  validateProjects(merged);
  validateSubagentSessions(merged.threads);
  for (const project of data.projects || []) {
    cancellation.check();
    if (localProjects.has(project.id)) { await workspace.requireWorkspace(project.workspaceId); }
  }
}

interface RestoreFiles {
  workspace: WorkspaceStore;
  attachmentRoot: string;
  archive?: OpenBackupArchive;
  preparedFiles: PreparedFile[];
  cancellation: Cancellation;
}

async function stageSkills(root: string, local: AppData, data: AppData, packages: Map<string, string>, state: RestoreFiles): Promise<void> {
  const cancellation = state.cancellation, archive = state.archive, preparedFiles = state.preparedFiles;
  const existing = new Map((local.extensions?.skills || []).map((skill) => [skill.name, skill]));
  for (const skill of data.extensions?.skills || []) {
    if (!skill.source?.archive) { continue; }
    cancellation.check();
    // Never trust a restored id as a local path or let an incoming record borrow a local package.
    const source = packages.get(skill.source.archive);
    skill.source.archive = util.generateRandomUUID();
    if (source === undefined || !archive || !canRestoreSkill(existing.get(skill.name))) {
      continue;
    }
    const staged = await archive.extract(blobIndex(source, archive));
    await verifySkillBackup(staged, skill.files, cancellation);
    if (!await fs.access(root)) { await fs.mkdir(root, true); }
    const path = skillArchiveName(skill.source.archive);
    const files = new NativeWorkspaceFiles(root);
    await copyFileBytes(staged, root + '/' + path);
    preparedFiles.push({ files: files, path: path, version: await files.removalVersion(path) });
  }
}

function restoredAttachmentPath(id: string, mime: string): string {
  return id + (mime === 'image/jpeg' ? '.jpg' : '.txt');
}

async function stageAttachments(data: AppData, payloads: RestorePayloads, state: RestoreFiles): Promise<void> {
  const root = state.attachmentRoot;
  if (!await fs.access(root)) { await fs.mkdir(root); }
  const files = new NativeWorkspaceFiles(root);
  for (const item of allAttachments(data)) {
    if (item.original) { continue; }
    state.cancellation.check();
    const payload = payloads.attachments.get(item.id)!;
    const path = restoredAttachmentPath(payload.id, item.mime);
    await writePayload(payload.bytes, root + '/' + path, state.archive);
    state.preparedFiles.push({ files, path, version: await files.removalVersion(path) });
  }
}

async function stagePayload(files: NativeWorkspaceFiles, path: string, value: string, state: RestoreFiles): Promise<void> {
  const archive = state.archive;
  if (archive) {
    await files.importFile(await archive.extract(blobIndex(value, archive)), path, true);
    return;
  }
  const temporary = state.attachmentRoot + '/restore-' + util.generateRandomUUID() + '.bin';
  try {
    await writePayload(value, temporary);
    await files.importFile(temporary, path, true);
  } finally { if (await fs.access(temporary)) { await fs.unlink(temporary); } }
}

async function stageWorkspaceFiles(envelope: BackupEnvelope, legacy: boolean, destinations: Map<string, string>,
  state: RestoreFiles): Promise<Map<string, PreparedFile>> {
  const workspace = state.workspace, cancellation = state.cancellation, preparedFiles = state.preparedFiles, archive = state.archive;
  for (const id of destinations.values()) { cancellation.check(); await workspace.ensureThread(id); }
  const importedFiles = new Map<string, PreparedFile>();
  for (const item of envelope.files) {
    cancellation.check();
    const target = destinations.get((legacy ? item.threadId : item.workspaceId) as string);
    if (!target) { continue; }
    const root = workspace.pathFor(target); const parts = item.path.split('/'); let directory = root;
    const files = new NativeWorkspaceFiles(root);
    const managed = isManagedWorkspaceRecord(item.path) ? ArkDataWorkspace.forRoot(root) : undefined;
    if (managed) {
      if (await managed.read(item.path) !== undefined) { continue; }
      const text = archive ? await archive.readText(blobIndex(item.bytes, archive)) :
        new util.TextDecoder('utf-8', { fatal: true }).decodeToString(new util.Base64Helper().decodeSync(item.bytes));
      const write = parts[0] === 'life-boards' ? await files.writeLifeBoard(item.path, text, cancellation, { version: null }) :
        await files.writeLifePanel(item.path, text, cancellation, { version: null });
      const prepared: PreparedFile = { files: files, path: item.path, version: write.version };
      preparedFiles.push(prepared); importedFiles.set(target + '/' + item.path, prepared);
      continue;
    }
    for (const part of parts.slice(0, -1)) {
      directory += '/' + part;
      if (!await fs.access(directory)) { await fs.mkdir(directory); }
      const stat = await fs.lstat(directory);
      if (!stat.isDirectory() || stat.isSymbolicLink()) { throw new Error(t('工作区路径必须是目录，不能是符号链接。')); }
    }
    if (await fs.access(root + '/' + item.path)) {
      const stat = await fs.lstat(root + '/' + item.path);
      if (!stat.isFile() || stat.isSymbolicLink()) { throw new Error(t('备份文件无效。')); }
      continue;
    }
    await stagePayload(files, item.path, item.bytes, state);
    const prepared: PreparedFile = { files: files, path: item.path, version: await files.removalVersion(item.path) };
    preparedFiles.push(prepared); importedFiles.set(target + '/' + item.path, prepared);
  }
  return importedFiles;
}

async function remapPanels(envelope: BackupEnvelope, destinations: Map<string, string>, importedFiles: Map<string, PreparedFile>,
  importedPanels: RestoredPanelFile[], cancellation: Cancellation): Promise<void> {
  // Keep service IDs until SessionService can match them against this device's settings.
  for (const item of envelope.files.filter((item) => /^life-boards\/[^/]+\/board\.json$/.test(item.path))) {
    cancellation.check();
    const destination = destinations.get(item.workspaceId || ''); if (!destination) { continue; }
    const prepared = importedFiles.get(destination + '/' + item.path); if (!prepared) { continue; }
    const files = prepared.files, file = await files.read(item.path, cancellation);
    const board = parseLifeBoard(file.content, item.path.split('/')[1]);
    board.items.forEach((reference) => { reference.workspaceId = destinations.get(reference.workspaceId) || reference.workspaceId; });
    const text = JSON.stringify(board);
    if (text !== file.content) {
      const write = await files.writeLifeBoard(item.path, text, cancellation, { version: file.version });
      prepared.version = write.version;
    }
  }
  for (const item of envelope.files.filter((item) => /^life-panels\/[^/]+\/panel\.json$/.test(item.path))) {
    cancellation.check();
    const destination = destinations.get(item.workspaceId || ''); if (!destination) { continue; }
    const prepared = importedFiles.get(destination + '/' + item.path); if (!prepared) { continue; }
    const files = prepared.files, file = await files.read(item.path, cancellation);
    const panel = parsePanelRecord(file.content, item.path.split('/')[1]), source = panel.definition.source;
    if (source?.type === 'workspace-json' && source.workspaceId !== undefined) { source.workspaceId = destinations.get(source.workspaceId) || source.workspaceId; }
    const text = JSON.stringify(panel);
    if (text !== file.content) {
      const write = await files.writeLifePanel(item.path, text, cancellation, { version: file.version });
      prepared.version = write.version;
    }
    importedPanels.push({ workspaceId: destination, path: item.path });
  }
}

async function restoreThreadAttachments(data: AppData, payloads: RestorePayloads, state: RestoreFiles): Promise<void> {
  const workspace = state.workspace, cancellation = state.cancellation, preparedFiles = state.preparedFiles;
  const workspaceFor = workspaceLookup(data);
  for (const thread of data.threads) {
    cancellation.check();
    // Preserve unsent instructions and their attachments without replaying them on a new device.
    thread.queuePaused = true;
    for (const item of threadAttachments(thread)) {
      cancellation.check();
      const payload = payloads.attachments.get(item.id)!;
      if (item.original) {
        const workspaceId = workspaceFor(thread);
        await workspace.ensureThread(workspaceId);
        const files = new NativeWorkspaceFiles(workspace.pathFor(workspaceId));
        const existed = await fs.access(workspace.pathFor(workspaceId) + '/' + item.path);
        await stagePayload(files, item.path, payload.bytes, state);
        if (!existed) { preparedFiles.push({ files: files, path: item.path, version: await files.removalVersion(item.path) }); }
        item.workspaceId = workspaceId;
        continue;
      }
      item.id = payload.id;
      item.path = restoredAttachmentPath(payload.id, item.mime);
    }
  }
}
