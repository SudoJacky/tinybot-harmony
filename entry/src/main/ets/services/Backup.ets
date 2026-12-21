import { skillArchiveName, verifySkillBackup } from './NativeSkillPackages';
import { HUB_ARCHIVE_BYTES } from '../model/SkillHub';
import { canRestoreSkill } from '../model/BackupSettings';
import { storedContinuations } from '../model/TurnVersions';
import { BackupKeyPayload, attachBackupKeys } from './BackupKeyRestore';
import { CredentialStore } from './CredentialStore';
import { huaweiAccount } from './HuaweiAccount';
import { CredentialVault } from './ProfileSettings';
import { EncryptedBackupKeys, encryptBackupKeys, decryptBackupKeys } from './BackupKeys';
import { Diagnostics } from '../model/Diagnostics';
import { LogError } from '../model/DiagnosticLog';
import { ProjectData, validateProjects, workspaceIdFor } from '../model/Project';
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
import { contentVersion } from './TextDigest';
export type BackupConflictMode = 'skip' | 'copy';
type BackupRestoreApproval = (report: BackupRestoreReport) => Promise<boolean>;

async function approveRestore(report: BackupRestoreReport, cancellation: Cancellation, approve?: BackupRestoreApproval): Promise<void> {
  cancellation.check();
  if (approve && !await approve(report)) { throw new RunCancelledError(); }
  cancellation.check();
}

function backupThreadText(thread: ThreadData): string {
  const copy = JSON.parse(JSON.stringify(thread)) as ThreadData;
  // Queue state belongs to the running installation, independently of the saved conversation.
  copy.pendingInputs = undefined;
  copy.queuePaused = undefined;
  copy.toolApprovalMode = undefined;
  return JSON.stringify(copy);
}

function equalBackupJson(left: Object | null, right: Object | null): boolean {
  if (left === right) { return true; }
  if (left === null || right === null || typeof left !== 'object' || typeof right !== 'object') { return false; }
  if (Array.isArray(left) || Array.isArray(right)) {
    return Array.isArray(left) && Array.isArray(right) && left.length === right.length &&
      left.every((value: Object | null, index: number) => equalBackupJson(value, right[index]));
  }
  const leftRecord = left as Record<string, Object | null>;
  const rightRecord = right as Record<string, Object | null>;
  const keys = Object.keys(leftRecord);
  const rightKeys = new Set<string>(Object.keys(rightRecord));
  return keys.length === rightKeys.size && keys.every((key: string) =>
    rightKeys.has(key) && equalBackupJson(leftRecord[key], rightRecord[key]));
}

function sameBackupThread(leftText: string, rightText: string): boolean {
  if (leftText === rightText) { return true; }
  const left = JSON.parse(leftText) as ThreadData;
  const right = JSON.parse(rightText) as ThreadData;
  // The importer stores an empty list even when an older backup omits this setting.
  left.disabledMcpIds = left.disabledMcpIds ?? [];
  right.disabledMcpIds = right.disabledMcpIds ?? [];
  return equalBackupJson(left, right);
}

interface BackupFile { threadId?: string; workspaceId?: string; path: string; bytes: string; }
interface BackupAttachment { id: string; bytes: string; }
interface BackupEnvelope { skillArchives?: BackupAttachment[]; protectedKeys?: EncryptedBackupKeys; deviceState?: BackupDeviceState; orphanWorkspaceIds?: string[]; format: string; data: AppData; attachments: BackupAttachment[]; files: BackupFile[]; miniAppWorkspaceIds?: string[]; lifePanelWorkspaceIds?: string[]; lifeBoardWorkspaceIds?: string[]; lifePanelSourceWorkspaceIds?: string[]; }
interface PreparedFile { files: NativeWorkspaceFiles; path: string; version: string; }
async function rollbackPreparedFiles(files: PreparedFile[]): Promise<void> {
  const failures: string[] = [];
  for (const item of files.slice().reverse()) {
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
    let rollback: () => Promise<void>;
    try { rollback = await prepareBackupConnections(this.context.getApplicationContext().filesDir, this.local, candidate, this.connections, this.panels, this.workspaces); }
    catch (error) { await rollbackBackupFailure(error as Error, () => rollbackPreparedFiles(this.files)); throw error as Error; }
    return () => rollbackBackupActions([rollback, () => rollbackPreparedFiles(this.files)]);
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
function allAttachments(data: AppData): Attachment[] {
  const result = new Map<string, Attachment>();
  for (const thread of data.threads) { for (const item of threadAttachments(thread)) { result.set(item.id, item); } }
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
  const data = JSON.parse(JSON.stringify(settings)) as AppData;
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
  const data = JSON.parse(JSON.stringify(snapshot)) as AppData;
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
  for (const thread of data.threads) {
    for (const item of threadAttachments(thread)) {
      if (item.original) {
        if (item.workspaceId !== workspaceIdFor(data, thread)) { throw new Error(t('备份附件无效。')); }
        originals.add(item.workspaceId + '/' + item.path);
      }
    }
  }
  for (const item of allAttachments(data)) {
    cancellation?.check();
    const source = Attachments.path(item);
    if ((await fs.stat(source)).size !== item.size) { throw new Error(t('备份缺少附件或大小不一致。')); }
    envelope.attachments.push({ id: item.id, bytes: String(sources.length) }); sources.push(source);
  }
  const workspaces = new WorkspaceStore(context.getApplicationContext().filesDir);
  const projectRoots = new Set((data.projects || []).map((project) => project.workspaceId));
  const ownedRoots = Array.from(projectRoots).concat(data.threads.filter((thread) => !thread.projectId).map((thread) => thread.id));
  const ownership = await WorkspaceRetention.inventory(workspaces.rootDir);
  const appRoots = ownership.filter((item) => item.manifests.includes('mini-apps')).map((item) => item.id);
  envelope.miniAppWorkspaceIds = Array.from(new Set(appRoots.filter((id) => !ownedRoots.includes(id))));
  const panelRoots = ownership.filter((item) => item.manifests.includes('life-panels')).map((item) => item.id);
  envelope.lifePanelWorkspaceIds = Array.from(new Set(panelRoots.filter((id) => !ownedRoots.includes(id) && !envelope.miniAppWorkspaceIds!.includes(id))));
  const boardRoots = ownership.filter((item) => item.manifests.includes('life-boards')).map((item) => item.id);
  envelope.lifeBoardWorkspaceIds = Array.from(new Set(boardRoots.filter((id) => !ownedRoots.includes(id) && !envelope.miniAppWorkspaceIds!.includes(id) && !envelope.lifePanelWorkspaceIds!.includes(id))));
  const artifactRoots = ownedRoots.concat(envelope.miniAppWorkspaceIds, envelope.lifePanelWorkspaceIds, envelope.lifeBoardWorkspaceIds);
  envelope.lifePanelSourceWorkspaceIds = Array.from(new Set(ownership.flatMap((item) => item.sources).filter((id: string) => !artifactRoots.includes(id))));
  for (const id of envelope.lifePanelSourceWorkspaceIds) { await workspaces.requireWorkspace(id); }
  const roots = Array.from(new Set(artifactRoots.concat(envelope.lifePanelSourceWorkspaceIds)));
  envelope.orphanWorkspaceIds = ownership.filter((item) => !roots.includes(item.id)).map((item) => item.id);
  roots.push(...envelope.orphanWorkspaceIds);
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
  const restored = JSON.parse(JSON.stringify(envelope.data)) as AppData;
  const data = parseAppData(JSON.stringify(restored));
  // Keep record identities across devices and repeated restores. Local records win.
  const legacy = envelope.format === 'tinybot-harmony.backup.v1';
  if (legacy && ((data.projects || []).length > 0 || data.threads.some((thread) => thread.projectId !== undefined))) { throw new Error(t('备份格式无效。')); }
  const workspaceIds = new Set(data.threads.filter((thread) => !thread.projectId).map((thread) => thread.id)
    .concat((data.projects || []).map((project) => project.workspaceId)));
  const retainedRoots = envelope.miniAppWorkspaceIds || [];
  if (!Array.isArray(retainedRoots) || retainedRoots.some((id) => typeof id !== 'string') || new Set(retainedRoots).size !== retainedRoots.length ||
    (legacy && retainedRoots.length > 0)) { throw new Error(t('备份文件无效。')); }
  for (const id of retainedRoots) {
    if (workspaceIds.has(id) || !envelope.files.some((item) => item.workspaceId === id && /^mini-apps\/[^/]+\/app\.json$/.test(item.path))) {
      throw new Error(t('备份文件无效。'));
    }
    workspaceIds.add(id);
  }
  const panelRoots = envelope.lifePanelWorkspaceIds || [];
  if (!Array.isArray(panelRoots) || panelRoots.some((id) => typeof id !== 'string') || new Set(panelRoots).size !== panelRoots.length ||
    (legacy && panelRoots.length > 0)) { throw new Error(t('备份文件无效。')); }
  for (const id of panelRoots) {
    if (workspaceIds.has(id) || !envelope.files.some((item) => item.workspaceId === id && /^life-panels\/[^/]+\/panel\.json$/.test(item.path))) { throw new Error(t('备份文件无效。')); }
    workspaceIds.add(id);
  }
  const known = new Set(local.threads.map((thread) => thread.id));
  const boardRoots = envelope.lifeBoardWorkspaceIds || [];
  if (!Array.isArray(boardRoots) || boardRoots.some((id) => typeof id !== 'string') || new Set(boardRoots).size !== boardRoots.length || (legacy && boardRoots.length)) { throw new Error(t('备份文件无效。')); }
  for (const id of boardRoots) {
    if (workspaceIds.has(id) || !envelope.files.some((item) => item.workspaceId === id && /^life-boards\/[^/]+\/board\.json$/.test(item.path))) { throw new Error(t('备份文件无效。')); } workspaceIds.add(id);
  }
  const sourceRoots = envelope.lifePanelSourceWorkspaceIds || [];
  if (!Array.isArray(sourceRoots) || sourceRoots.some((id) => typeof id !== 'string' || workspaceIds.has(id)) || new Set(sourceRoots).size !== sourceRoots.length || legacy && sourceRoots.length) { throw new Error(t('备份文件无效。')); }
  sourceRoots.forEach((id: string) => workspaceIds.add(id));
  const referencedSources = new Set<string>();
  for (const item of envelope.files.filter((item) => /^life-panels\/[^/]+\/panel\.json$/.test(item.path))) {
    cancellation.check();
    const text = archive ? await archive.readText(blobIndex(item.bytes, archive)) :
      new util.TextDecoder('utf-8').decodeToString(new util.Base64Helper().decodeSync(item.bytes));
    const source = parsePanelRecord(text, item.path.split('/')[1]).definition.source;
    if (source?.type === 'workspace-json' && source.workspaceId !== undefined) {
      if (!workspaceIds.has(source.workspaceId)) { throw new Error(t('备份文件无效。')); } referencedSources.add(source.workspaceId);
    }
  }
  if (sourceRoots.some((id: string) => !referencedSources.has(id))) { throw new Error(t('备份文件无效。')); }
  const orphanRoots = envelope.orphanWorkspaceIds || [];
  if (!Array.isArray(orphanRoots) || orphanRoots.some((id) => typeof id !== 'string' || workspaceIds.has(id)) || new Set(orphanRoots).size !== orphanRoots.length || legacy && orphanRoots.length) { throw new Error(t('备份文件无效。')); }
  orphanRoots.forEach((id: string) => workspaceIds.add(id));
  const workspace = new WorkspaceStore(context.getApplicationContext().filesDir);
  for (const id of Array.from(workspaceIds)) { workspace.pathFor(id); }
  const attachmentIds = new Map<string, string>(); const binaries = new Map<string, string>(); const paths = new Set<string>();
  for (const item of envelope.attachments) {
    if (!item || typeof item.id !== 'string' || typeof item.bytes !== 'string' || binaries.has(item.id)) { throw new Error(t("备份附件无效。")); }
    payloadSize(item.bytes, archive);
    binaries.set(item.id, item.bytes); attachmentIds.set(item.id, util.generateRandomUUID());
  }
  for (const item of allAttachments(data)) { if (!binaries.has(item.id) || payloadSize(binaries.get(item.id) as string, archive) !== item.size) { throw new Error(t("备份缺少附件或大小不一致。")); } }
  for (const item of envelope.files) {
    if (!item) { throw new Error(t("备份文件无效。")); }
    const id = legacy ? item.threadId : item.workspaceId;
    if (typeof id !== 'string' || !workspaceIds.has(id) || (legacy ? item.workspaceId !== undefined : item.threadId !== undefined) || typeof item.bytes !== 'string') { throw new Error(t("备份文件无效。")); }
    workspaceRelativePath(item.path, false); const key = id + '/' + item.path;
    if (paths.has(key)) { throw new Error(t("备份包含重复文件。")); } paths.add(key);
    payloadSize(item.bytes, archive);
  }
  const packages = new Map<string, string>();
  if (envelope.skillArchives !== undefined) {
    if (!archive || !Array.isArray(envelope.skillArchives)) { throw new Error(t('备份文件无效。')); }
    for (const item of envelope.skillArchives) {
      if (!item || packages.has(item.id) || !data.extensions?.skills.some((skill) => skill.source?.archive === item.id) ||
        payloadSize(item.bytes, archive) > HUB_ARCHIVE_BYTES) { throw new Error(t('备份文件无效。')); }
      packages.set(item.id, item.bytes);
    }
  }
  if (archive) {
    const references = envelope.attachments.map((item) => item.bytes).concat(envelope.files.map((item) => item.bytes),
      Array.from(packages.values()));
    if (references.length !== archive.sizes.length || new Set(references).size !== references.length) { throw new Error(t('备份文件无效。')); }
  }
  const totalThreads = data.threads.length;
  const copiedThreads = new Map<string, string>(), copiedProjects = new Map<string, string>();
  if (conflicts === 'copy') {
    const copiedTrees = new Set<string>();
    for (const thread of data.threads) {
      if (!thread.subagent && !thread.subagentIds?.length) { continue; }
      const current = local.threads.find((item) => item.id === thread.id);
      if (current && !sameBackupThread(backupThreadText(current), backupThreadText(thread))) {
        copiedTrees.add(thread.subagent?.rootId ?? thread.id);
      }
    }
    for (const thread of data.threads) {
      cancellation.check();
      const current = local.threads.find((item) => item.id === thread.id);
      const savedThread = backupThreadText(thread);
      if (!copiedTrees.has(thread.subagent?.rootId ?? thread.id) &&
        (!current || sameBackupThread(backupThreadText(current), savedThread))) { continue; }
      const previous = thread.id;
      // Existing conflict copies use the fingerprint of the archived representation.
      const digest = (await contentVersion(savedThread)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=/g, '');
      thread.id = 'restore-' + digest;
      copiedThreads.set(previous, thread.id);
      thread.title = t('{0}（备份副本）', [thread.title]);
      if (thread.projectId && !copiedProjects.has(thread.projectId)) {
        const project = data.projects?.find((item) => item.id === thread.projectId);
        if (project) {
          const projectDigest = (await contentVersion(JSON.stringify(project))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=/g, '');
          copiedProjects.set(project.id, 'restore-' + projectDigest);
        }
      }
    }
    for (const project of data.projects || []) {
      const copied = copiedProjects.get(project.id);
      if (copied) { project.id = copied; project.name = t('{0}（备份副本）', [project.name]); }
    }
    for (const thread of data.threads) {
      if (thread.projectId) { thread.projectId = copiedProjects.get(thread.projectId) || thread.projectId; }
      if (thread.parentThreadId) { thread.parentThreadId = copiedThreads.get(thread.parentThreadId) || thread.parentThreadId; }
      if (thread.subagent) { thread.subagent.rootId = copiedThreads.get(thread.subagent.rootId) ?? thread.subagent.rootId; }
      if (thread.subagentIds) { thread.subagentIds = thread.subagentIds.map((id) => copiedThreads.get(id) ?? id); }
      for (const task of thread.sharedTasks || []) {
        if (task.ownerId) { task.ownerId = copiedThreads.get(task.ownerId) ?? task.ownerId; }
      }
      const references = (thread.references || []).concat(
        ...storedContinuations(thread).flatMap((path) => path.messages.map((message) => message.references || [])),
        ...(thread.pendingInputs || []).map((input) => input.references || []));
      for (const reference of references) { reference.threadId = copiedThreads.get(reference.threadId) || reference.threadId; }
    }
    for (const memory of data.productivity?.memories || []) {
      cancellation.check();
      const scope = memory.threadId ? copiedThreads.get(memory.threadId) : undefined;
      const source = memory.sourceThreadId ? copiedThreads.get(memory.sourceThreadId) : undefined;
      const projectScope = memory.projectId ? copiedProjects.get(memory.projectId) : undefined;
      if (scope || source || projectScope) {
        memory.projectId = projectScope || memory.projectId;
        memory.id = 'restore-' + (await contentVersion(JSON.stringify(memory))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=/g, '');
        memory.threadId = scope || memory.threadId; memory.sourceThreadId = source || memory.sourceThreadId;
      }
    }
    data.activeThreadId = copiedThreads.get(data.activeThreadId) || data.activeThreadId;
    data.threads = parseAppData(JSON.stringify(data)).threads;
  }
  const existingTrees = new Set(data.threads.filter((thread) => known.has(thread.id) &&
    (thread.subagent !== undefined || !!thread.subagentIds?.length)).map((thread) => thread.subagent?.rootId ?? thread.id));
  data.threads = data.threads.filter((thread) => !known.has(thread.id) && !existingTrees.has(thread.subagent?.rootId ?? thread.id));
  const copyIds = new Set(Array.from(copiedThreads.values()));
  report.copied = data.threads.filter((thread) => copyIds.has(thread.id)).length;
  report.added = data.threads.length - report.copied; report.skipped = totalThreads - data.threads.length;
  const additions = new Set(data.threads.map((thread) => thread.id));
  if (!additions.has(data.activeThreadId)) { data.activeThreadId = ''; }
  if (Diagnostics.acceptsLog('info')) { Diagnostics.log('info', 'backup', 'restore_prepared', { newChats: data.threads.length, skippedChats: totalThreads - data.threads.length }); };
  // New projects are restored into fresh roots; existing projects keep their local root and bytes.
  // Until the session manifest commits, prepared files are unreferenced and cannot replace local projects.
  const destinations = new Map<string, string>();
  for (const id of Array.from(workspaceIds)) { destinations.set(id, id); }
  for (const thread of data.threads) { if (!thread.projectId) { destinations.set(thread.id, thread.id); } }
  copiedThreads.forEach((target: string, source: string) => { if (workspaceIds.has(source)) { destinations.set(source, target); } });
  data.projects = (data.projects || []).map((project): ProjectData => {
    const existing = (local.projects || []).find((item) => item.id === project.id);
    if (existing) { return JSON.parse(JSON.stringify(existing)) as ProjectData; }
    const previous = project.workspaceId;
    project.workspaceId = 'project-' + util.generateRandomUUID();
    destinations.set(previous, project.workspaceId);
    return project;
  });
  const boardWorkspaceMap = new Map<string, string>();
  for (const id of Array.from(workspaceIds)) { boardWorkspaceMap.set(id, destinations.get(id) || id); }
  for (const project of envelope.data.projects || []) {
    const restored = (data.projects || []).find((item) => item.id === (copiedProjects.get(project.id) || project.id)); if (restored) { boardWorkspaceMap.set(project.workspaceId, restored.workspaceId); destinations.set(project.workspaceId, restored.workspaceId); }
  }
  boardWorkspaceMap.forEach((target: string, source: string) => { importedWorkspaces.set(source, target); });
  const merged: AppData = { version: 2, config: local.config, activeThreadId: local.activeThreadId,
    threads: local.threads.concat(data.threads), projects: (local.projects || []).concat((data.projects || [])
      .filter((project) => !(local.projects || []).some((item) => item.id === project.id))) };
  validateProjects(merged);
  validateSubagentSessions(merged.threads);
  for (const project of data.projects || []) {
    cancellation.check();
    if ((local.projects || []).some((item) => item.id === project.id)) { await workspace.requireWorkspace(project.workspaceId); }
  }
  await approveRestore(report, cancellation, approve);
  for (const skill of data.extensions?.skills || []) {
    if (!skill.source?.archive) { continue; }
    cancellation.check();
    // Never trust a restored id as a local path or let an incoming record borrow a local package.
    const source = packages.get(skill.source.archive);
    skill.source.archive = util.generateRandomUUID();
    if (source === undefined || !archive || !canRestoreSkill(local.extensions?.skills.find((item) => item.name === skill.name))) {
      continue;
    }
    const staged = await archive.extract(blobIndex(source, archive));
    await verifySkillBackup(staged, skill.files, cancellation);
    const root = context.getApplicationContext().filesDir + '/skillhub';
    if (!await fs.access(root)) { await fs.mkdir(root, true); }
    const path = skillArchiveName(skill.source.archive);
    const files = new NativeWorkspaceFiles(root);
    await copyFileBytes(staged, root + '/' + path);
    preparedFiles.push({ files: files, path: path, version: await files.removalVersion(path) });
  }
  const attachmentRoot = context.getApplicationContext().filesDir + '/attachments'; if (!await fs.access(attachmentRoot)) { await fs.mkdir(attachmentRoot); }
  const attachmentFiles = new NativeWorkspaceFiles(attachmentRoot);
  for (const item of allAttachments(data).filter((item) => !item.original)) {
    cancellation.check();
    const id = attachmentIds.get(item.id) as string;
    const path = id + (item.mime === 'image/jpeg' ? '.jpg' : '.txt');
    await writePayload(binaries.get(item.id) as string, attachmentRoot + '/' + path, archive);
    preparedFiles.push({ files: attachmentFiles, path: path, version: await attachmentFiles.removalVersion(path) });
  }
  for (const id of Array.from(destinations.values())) { cancellation.check(); await workspace.ensureThread(id); }
  const importedFiles = new Map<string, PreparedFile>();
  for (let index = 0; index < envelope.files.length; index++) {
    cancellation.check();
    const item = envelope.files[index];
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
    if (archive) {
      await files.importFile(await archive.extract(blobIndex(item.bytes, archive)), item.path, true);
    } else {
      const temporary = attachmentRoot + '/restore-' + util.generateRandomUUID() + '.bin';
      try {
        await writePayload(item.bytes, temporary);
        await files.importFile(temporary, item.path, true);
      } finally { if (await fs.access(temporary)) { await fs.unlink(temporary); } }
    }
    const prepared: PreparedFile = { files: files, path: item.path, version: await files.removalVersion(item.path) };
    preparedFiles.push(prepared); importedFiles.set(target + '/' + item.path, prepared);
  }
  // Keep service IDs until SessionService can match them against this device's settings.
  for (const item of envelope.files.filter((item) => /^life-boards\/[^/]+\/board\.json$/.test(item.path))) {
    cancellation.check();
    const destination = destinations.get(item.workspaceId || ''); if (!destination) { continue; }
    const prepared = importedFiles.get(destination + '/' + item.path); if (!prepared) { continue; }
    const files = prepared.files, file = await files.read(item.path, cancellation);
    const board = parseLifeBoard(file.content, item.path.split('/')[1]);
    board.items.forEach((reference) => { reference.workspaceId = boardWorkspaceMap.get(reference.workspaceId) || reference.workspaceId; });
    if (JSON.stringify(board) !== file.content) {
      const write = await files.writeLifeBoard(item.path, JSON.stringify(board), cancellation, { version: file.version });
      prepared.version = write.version;
    }
  }
  for (const item of envelope.files.filter((item) => /^life-panels\/[^/]+\/panel\.json$/.test(item.path))) {
    cancellation.check();
    const destination = destinations.get(item.workspaceId || ''); if (!destination) { continue; }
    const prepared = importedFiles.get(destination + '/' + item.path); if (!prepared) { continue; }
    const files = prepared.files, file = await files.read(item.path, cancellation);
    const panel = parsePanelRecord(file.content, item.path.split('/')[1]), source = panel.definition.source;
    if (source?.type === 'workspace-json' && source.workspaceId !== undefined) { source.workspaceId = boardWorkspaceMap.get(source.workspaceId) || source.workspaceId; }
    if (JSON.stringify(panel) !== file.content) {
      const write = await files.writeLifePanel(item.path, JSON.stringify(panel), cancellation, { version: file.version });
      prepared.version = write.version;
    }
    importedPanels.push({ workspaceId: destination, path: item.path });
  }
  for (const profile of data.providerProfiles || []) { profile.enabled = false; profile.noApiKey = true; profile.credentialAlias = ''; profile.balanceCredentialAlias = undefined; }
  for (const thread of data.threads) {
    cancellation.check();
    // Preserve unsent instructions and their attachments without replaying them on a new device.
    thread.queuePaused = true;
    for (const item of threadAttachments(thread)) {
      cancellation.check();
      if (item.original) {
        const workspaceId = workspaceIdFor(data, thread);
        await workspace.ensureThread(workspaceId);
        const value = binaries.get(item.id) as string;
        const files = new NativeWorkspaceFiles(workspace.pathFor(workspaceId));
        const existed = await fs.access(workspace.pathFor(workspaceId) + '/' + item.path);
        if (archive) { await files.importFile(await archive.extract(blobIndex(value, archive)), item.path, true); }
        else {
          const temporary = attachmentRoot + '/restore-' + util.generateRandomUUID() + '.bin';
          try {
            await writePayload(value, temporary);
            await files.importFile(temporary, item.path, true);
          } finally { if (await fs.access(temporary)) { await fs.unlink(temporary); } }
        }
        if (!existed) { preparedFiles.push({ files: files, path: item.path, version: await files.removalVersion(item.path) }); }
        item.workspaceId = workspaceId;
        continue;
      }
      const id = attachmentIds.get(item.id); if (id) { item.id = id; item.path = id + (item.mime === 'image/jpeg' ? '.jpg' : '.txt'); }
    }
  }
  for (const server of data.productivity?.servers || []) { server.enabled = server.enabled && !server.credentialAlias && !server.authType; server.credentialAlias = ''; server.authType = undefined; }
  if (data.productivity?.options?.search) {
    data.productivity.options.search = backupSearchConfig(data.productivity.options.search);
  }
  data.config.credentialAlias = ''; data.config.configured = false;
  return data;
}
