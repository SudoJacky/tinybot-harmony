import { AppData, ThreadData, parseAppData } from '../model/Conversation';
import { projectIndex } from '../model/Project';
import { recordJsonWithout } from '../model/ConversationCapture';
import { BackupRestoreReport } from '../model/BackupRestoreReport';
import { remapThreadReferences } from '../model/ThreadReferences';
import { t } from '../model/I18n';
import { Cancellation } from './Cancellation';
import { contentVersion } from './TextDigest';

function backupThreadText(thread: ThreadData): string {
  // Queue state belongs to the running installation, independently of the saved conversation.
  return recordJsonWithout(thread, 'pendingInputs', 'queuePaused', 'toolApprovalMode');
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

async function copyId(text: string): Promise<string> {
  // IDs must match copies produced by earlier restores of the same archive.
  return 'restore-' + (await contentVersion(text)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=/g, '');
}

async function planCopies(known: Map<string, ThreadData>, data: AppData, cancellation: Cancellation,
  copiedThreads: Map<string, string>, copiedProjects: Map<string, string>): Promise<void> {
  const changed = new Set<string>();
  for (const thread of data.threads) {
    cancellation.check();
    const current = known.get(thread.id);
    if (current && !sameBackupThread(backupThreadText(current), backupThreadText(thread))) {
      changed.add(thread.subagent?.rootId ?? thread.id);
    }
  }
  if (!changed.size) { return; }

  // A disagreement anywhere in a subagent tree copies the tree as a unit.
  const projects = projectIndex(data);
  for (const thread of data.threads) {
    if (!changed.has(thread.subagent?.rootId ?? thread.id)) { continue; }
    cancellation.check();
    copiedThreads.set(thread.id, await copyId(backupThreadText(thread)));
    if (thread.projectId && !copiedProjects.has(thread.projectId)) {
      const project = projects.get(thread.projectId);
      if (project) { copiedProjects.set(project.id, await copyId(JSON.stringify(project))); }
    }
  }
}

async function applyCopies(data: AppData, copiedThreads: Map<string, string>, copiedProjects: Map<string, string>,
  cancellation: Cancellation): Promise<void> {
  for (const thread of data.threads) {
    const copied = copiedThreads.get(thread.id);
    if (copied) { thread.id = copied; thread.title = t('{0}（备份副本）', [thread.title]); }
  }
  for (const project of data.projects || []) {
    const copied = copiedProjects.get(project.id);
    if (copied) { project.id = copied; project.name = t('{0}（备份副本）', [project.name]); }
  }
  for (const thread of data.threads) {
    if (thread.projectId) { thread.projectId = copiedProjects.get(thread.projectId) || thread.projectId; }
    if (thread.parentThreadId) { thread.parentThreadId = copiedThreads.get(thread.parentThreadId) || thread.parentThreadId; }
    remapThreadReferences(thread, copiedThreads);
  }
  for (const memory of data.productivity?.memories || []) {
    cancellation.check();
    const scope = memory.threadId ? copiedThreads.get(memory.threadId) : undefined;
    const source = memory.sourceThreadId ? copiedThreads.get(memory.sourceThreadId) : undefined;
    const projectScope = memory.projectId ? copiedProjects.get(memory.projectId) : undefined;
    if (scope || source || projectScope) {
      memory.projectId = projectScope || memory.projectId;
      memory.id = await copyId(JSON.stringify(memory));
      memory.threadId = scope || memory.threadId; memory.sourceThreadId = source || memory.sourceThreadId;
    }
  }
  data.activeThreadId = copiedThreads.get(data.activeThreadId) || data.activeThreadId;
  data.threads = parseAppData(JSON.stringify(data)).threads;
}

// Only mutate the detached archive. No workspace, key or file writes occur while planning.
export async function resolveBackupConflicts(local: AppData, data: AppData, copy: boolean,
  report: BackupRestoreReport, cancellation: Cancellation): Promise<Map<string, string>> {
  const known = new Map(local.threads.map((thread) => [thread.id, thread]));
  const totalThreads = data.threads.length;
  const copiedThreads = new Map<string, string>();
  if (copy) {
    const copiedProjects = new Map<string, string>();
    await planCopies(known, data, cancellation, copiedThreads, copiedProjects);
    if (copiedThreads.size) { await applyCopies(data, copiedThreads, copiedProjects, cancellation); }
  }
  const existingTrees = new Set(data.threads.filter((thread) => known.has(thread.id) &&
    (thread.subagent !== undefined || !!thread.subagentIds?.length)).map((thread) => thread.subagent?.rootId ?? thread.id));
  data.threads = data.threads.filter((thread) => !known.has(thread.id) && !existingTrees.has(thread.subagent?.rootId ?? thread.id));
  const copyIds = new Set(Array.from(copiedThreads.values()));
  report.copied = data.threads.filter((thread) => copyIds.has(thread.id)).length;
  report.added = data.threads.length - report.copied; report.skipped = totalThreads - data.threads.length;
  const additions = new Set(data.threads.map((thread) => thread.id));
  if (!additions.has(data.activeThreadId)) { data.activeThreadId = ''; }
  return copiedThreads;
}
