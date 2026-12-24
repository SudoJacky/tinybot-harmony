import { remapThreadReferences } from './ThreadReferences';
import { AppData, MessageData, ThreadData, emptyData, parseAppData } from './Conversation';
import { ProjectData, projectIndex, validateProjects, workspaceLookup } from './Project';
import { defaultProductivity, validateProductivity } from './Productivity';
import { mergeBackupSkills } from './BackupSettings';
import { validateSubagentSessions } from './Subagent';
import { defaultExtensions } from './Skills';
import { threadWorkspacePath } from './Workspace';
import { contentVersion } from '../services/TextDigest';
import { threadAttachments } from './ThreadAttachments';
import { t } from './I18n';

export function deviceData(source: AppData): AppData {
  const data = emptyData();
  data.config.userDocument = source.config.userDocument;
  data.threads = source.threads; data.activeThreadId = source.activeThreadId;
  data.projects = (source.projects || []).map((project): ProjectData => ({ id: project.id, workspaceId: project.workspaceId,
    name: project.name, instructions: project.instructions, createdAt: project.createdAt, updatedAt: project.updatedAt }));
  data.productivity = { memories: source.productivity?.memories || [], templates: source.productivity?.templates || [], servers: [] };
  if (source.extensions) { data.extensions = { webEnabled: true, skills: source.extensions.skills }; }
  return data;
}

export interface DeviceMerge { data: AppData; roots: Map<string, string>; threads: number; branches: number; }

function messageHistory(message: MessageData): string {
  // A document can have a different physical workspace on a peer or branch.
  return JSON.stringify(message, (key: string, value: Object): Object | undefined => key === 'workspaceId' ? undefined : value);
}

function commonMessages(a: ThreadData, b: ThreadData): number {
  let count = 0;
  while (count < a.messages.length && count < b.messages.length && a.messages[count].id === b.messages[count].id &&
    messageHistory(a.messages[count]) === messageHistory(b.messages[count])) { count++; }
  return count;
}

interface FamilyMatch {
  position: number;
  shared: number;
}

// Positions stay stable while merging. A later branch in the same transfer can match an earlier one.
class ThreadFamilies {
  private readonly positions: Map<string, number[]> = new Map();
  // Incoming-only IDs have no local composer to restore.
  readonly original: Map<string, ThreadData | undefined> = new Map();
  private readonly threads: ThreadData[];

  constructor(threads: ThreadData[]) {
    this.threads = threads;
    threads.forEach((thread, position) => {
      this.original.set(thread.id, thread);
      this.index(thread, position);
    });
  }

  private index(thread: ThreadData, position: number): void {
    const family = thread.syncRootId || thread.id;
    const members = this.positions.get(family) || [];
    members.push(position);
    this.positions.set(family, members);
  }

  closest(thread: ThreadData): FamilyMatch {
    const best: FamilyMatch = { position: -1, shared: -1 };
    for (const position of this.positions.get(thread.syncRootId || thread.id) || []) {
      const sibling = this.threads[position];
      const overlap = commonMessages(sibling, thread);
      // Prefer the exact ID on ties. A peer can still send our original back as a branch.
      if (overlap > best.shared || (overlap === best.shared && sibling.id === thread.id)) {
        best.position = position;
        best.shared = overlap;
      }
    }
    return best;
  }

  accept(thread: ThreadData, position: number): void {
    if (position >= 0) { this.threads[position] = thread; return; }
    if (this.original.has(thread.id)) { throw new Error('Conflicting device branch identity'); }
    this.original.set(thread.id, undefined);
    this.index(thread, this.threads.length);
    this.threads.push(thread);
  }
}

function preserveComposer(target: ThreadData, local: ThreadData): void {
  target.draft = local.draft;
  target.attachments = local.attachments;
  target.references = local.references;
  target.annotations = local.annotations;
  target.panelContext = local.panelContext;
  target.pendingInputs = local.pendingInputs;
}

// A parent can be older on the device that added a child. Keep both catalogs in the winning parent's order.
function mergeTeamCatalogs(threads: ThreadData[]): void {
  if (!threads.some((thread) => thread.subagent || thread.subagentIds || thread.sharedTasks)) { return; }
  const children = new Map<string, string[]>();
  for (const thread of threads) {
    if (!thread.subagent || !thread.parentThreadId) { continue; }
    const ids = children.get(thread.parentThreadId) || [];
    ids.push(thread.id);
    children.set(thread.parentThreadId, ids);
  }
  for (const parent of threads) {
    const ids = children.get(parent.id);
    if (ids) { parent.subagentIds = Array.from(new Set((parent.subagentIds || []).concat(ids))); }
  }
  validateSubagentSessions(threads);
}

// The caller supplies a detached local snapshot. The owning session commits it after files are verified.
export async function mergeDeviceData(local: AppData, remote: AppData): Promise<DeviceMerge> {
  const incoming = parseAppData(JSON.stringify(remote));
  const roots = new Map<string, string>(), ids = new Map<string, string>();
  const projects = local.projects || [];
  const byProject = projectIndex(local);
  for (const project of incoming.projects || []) {
    project.sharedFolders = undefined;
    const current = byProject.get(project.id);
    if (current) {
      roots.set(project.workspaceId, current.workspaceId);
      if (project.updatedAt > current.updatedAt) {
        current.name = project.name; current.instructions = project.instructions; current.updatedAt = project.updatedAt;
      }
    } else { projects.push(project); }
  }
  local.projects = projects;
  const families = new ThreadFamilies(local.threads);
  const accepted: ThreadData[] = [];
  let branches = 0;
  const sourceWorkspace = workspaceLookup(incoming);
  for (const thread of incoming.threads) {
    const original = thread.id, family = thread.syncRootId || original;
    const workspace = sourceWorkspace(thread);
    threadWorkspacePath('', original); threadWorkspacePath('', family);
    const match = families.closest(thread);
    let current: ThreadData | undefined = local.threads[match.position];
    const shared = match.shared;
    const diverged = current !== undefined && shared < Math.min(current.messages.length, thread.messages.length);
    if (diverged && current) {
      const hash = await contentVersion(JSON.stringify([family, shared, messageHistory(thread.messages[shared])]));
      const branch = 'branch-' + hash.replace(/\+/g, '-').replace(/\//g, '_').slice(0, 43);
      if (thread.sideChatContext === undefined && !thread.subagent) {
        thread.parentThreadId = current.id;
        thread.parentMessageId = shared ? current.messages[shared - 1].id : undefined;
      }
      thread.id = branch; thread.syncRootId = family;
      thread.title = t('{0}（分支）', [thread.title]); current = undefined; branches++;
    } else if (current) {
      thread.id = current.id; thread.syncRootId = current.syncRootId;
      thread.parentThreadId = current.parentThreadId; thread.parentMessageId = current.parentMessageId;
    }
    if (original !== thread.id) {
      ids.set(original, thread.id);
      if (workspace === original) { roots.set(original, thread.id); }
    }
    if (current) {
      if (thread.messages.length < current.messages.length ||
        (thread.messages.length === current.messages.length && thread.updatedAt <= current.updatedAt)) { continue; }
    }
    thread.memoryPending = current?.memoryPending;
    thread.queuePaused = true; thread.toolApprovalMode = undefined;
    families.accept(thread, current ? match.position : -1);
    accepted.push(thread);
  }
  for (const thread of accepted) {
    if (thread.parentThreadId && thread.id !== ids.get(thread.parentThreadId)) {
      thread.parentThreadId = ids.get(thread.parentThreadId) || thread.parentThreadId;
    }
    for (const attachment of threadAttachments(thread)) {
      if (attachment.workspaceId) { attachment.workspaceId = roots.get(attachment.workspaceId) || attachment.workspaceId; }
    }
    remapThreadReferences(thread, ids);
    // Local drafts and queued input already refer to local IDs and workspaces.
    const original = families.original.get(thread.id);
    if (original) { preserveComposer(thread, original); }
  }
  const extras = local.productivity || defaultProductivity();
  for (const memory of incoming.productivity?.memories || []) {
    memory.threadId = ids.get(memory.threadId) || memory.threadId;
    if (memory.sourceThreadId) { memory.sourceThreadId = ids.get(memory.sourceThreadId) || memory.sourceThreadId; }
    const pos = extras.memories.findIndex(item => item.id === memory.id);
    if (pos < 0) { extras.memories.push(memory); } else if (memory.updatedAt > extras.memories[pos].updatedAt) { extras.memories[pos] = memory; }
  }
  for (const template of incoming.productivity?.templates || []) {
    if (!extras.templates.some(item => item.id === template.id)) { extras.templates.push(template); }
  }
  validateProductivity(extras);
  local.productivity = extras;
  if (!local.config.userDocument) { local.config.userDocument = incoming.config.userDocument; }
  local.extensions = local.extensions || defaultExtensions();
  if (incoming.extensions) {
    incoming.extensions.webEnabled = local.extensions.webEnabled;
    incoming.extensions.browserPolicy = local.extensions.browserPolicy;
    mergeBackupSkills(local, incoming);
  }
  if (!local.activeThreadId) {
    local.activeThreadId = ids.get(incoming.activeThreadId) || incoming.activeThreadId ||
      accepted.find(thread => !thread.sideChatContext)?.id || '';
  }
  mergeTeamCatalogs(local.threads);
  validateProjects(local);
  return { data: local, roots: roots, threads: accepted.length, branches: branches };
}
