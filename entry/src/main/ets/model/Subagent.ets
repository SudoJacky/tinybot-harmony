import type { ThreadData } from './Conversation';
import { ToolFailure } from './ToolFailure';

export type SubagentMode = 'spawn' | 'fork';
export interface SubagentIdentity { rootId: string; mode: SubagentMode | 'history'; name: string; }
export type SharedTaskStatus = 'pending' | 'in_progress' | 'completed' | 'deleted';
export interface SharedTask {
  id: string;
  title: string;
  details: string;
  dependencies: string[];
  writeScopes: string[];
  ownerId?: string;
  revision: number;
  status: SharedTaskStatus;
}
export interface SharedTaskInput {
  title?: string;
  details?: string;
  dependencies?: string[];
  writeScopes?: string[];
}
export interface SharedTaskChange extends SharedTaskInput {
  action?: string;
  revision?: number;
  owner?: string;
}

export function validateSubagentSessions(threads: ThreadData[]): void {
  const byId = new Map<string, ThreadData>(threads.map((thread) => [thread.id, thread]));
  for (const thread of threads) {
    if (thread.subagentIds !== undefined && (!Array.isArray(thread.subagentIds) ||
      new Set(thread.subagentIds).size !== thread.subagentIds.length ||
      thread.subagentIds.some((id) => {
        const child = byId.get(id);
        return !child?.subagent || child.parentThreadId !== thread.id;
      }))) { throw new Error('Invalid subagent catalog.'); }
    if (thread.sharedTasks !== undefined) {
      if (thread.subagent || thread.sideChatContext !== undefined) { throw new Error('Only a root session can own a team task board.'); }
      validateSharedTasks(thread.sharedTasks);
      for (const task of thread.sharedTasks) {
        if (task.ownerId && task.ownerId !== thread.id && byId.get(task.ownerId)?.subagent?.rootId !== thread.id) {
          throw new Error('A shared task owner must be a member of its session tree.');
        }
      }
    }
    if (!thread.subagent) {
      if (thread.subagent !== undefined) { throw new Error('Invalid subagent identity.'); }
      continue;
    }
    const entry = thread.subagent;
    const root = byId.get(entry.rootId);
    const parent = byId.get(thread.parentThreadId || '');
    if (!root || root === thread || root.subagent || root.sideChatContext !== undefined || !parent ||
      !parent.subagentIds?.includes(thread.id) || (parent.subagent?.rootId ?? parent.id) !== root.id ||
      !subagentName(entry.name) || !['spawn', 'fork', 'history'].includes(entry.mode) || thread.sideChatContext !== undefined ||
      thread.projectId !== root.projectId) { throw new Error('Invalid subagent identity.'); }
    if (entry.mode === 'history' && (!thread.archived || thread.subagentIds?.length || thread.pendingInputs?.length)) {
      throw new Error('A Team history session must be read-only and cannot run tasks.');
    }
    const ancestors = new Set<string>([thread.id]);
    let ancestor: ThreadData | undefined = parent;
    while (ancestor && ancestor !== root) {
      if (ancestors.has(ancestor.id)) { throw new Error('Subagent ancestry contains a cycle.'); }
      ancestors.add(ancestor.id);
      ancestor = byId.get(ancestor.parentThreadId || '');
    }
    if (ancestor !== root) { throw new Error('Subagent is not reachable from its root.'); }
  }
  for (const thread of threads) {
    const names = (thread.subagentIds || []).map((id) => byId.get(id)?.subagent?.name);
    if (new Set(names).size !== names.length) { throw new Error('Subagent names must be unique among siblings.'); }
  }
}

export function subagentName(value: string): boolean {
  return typeof value === 'string' && /^[a-z][a-z0-9-]{0,31}$/.test(value) && value !== 'lead';
}

function taskError(message: string): ToolFailure {
  return new ToolFailure('INVALID_ARGUMENTS', message, 'fix_arguments');
}

function checkedList(values: string[], limit: number): boolean {
  return Array.isArray(values) && values.length <= limit &&
    values.every((value) => typeof value === 'string' && value.length > 0 && value.length <= 240) &&
    new Set(values).size === values.length;
}

export function validateSharedTasks(tasks: SharedTask[]): void {
  if (!Array.isArray(tasks) || tasks.length > 128) { throw taskError('The task board is limited to 128 records.'); }
  const byId = new Map<string, SharedTask>();
  for (const task of tasks) {
    if (!task || typeof task.id !== 'string' || !task.id || byId.has(task.id) ||
      typeof task.title !== 'string' || !task.title.trim() || task.title.length > 160 ||
      typeof task.details !== 'string' || task.details.length > 8000 ||
      !Number.isSafeInteger(task.revision) || task.revision < 1 ||
      !['pending', 'in_progress', 'completed', 'deleted'].includes(task.status) ||
      (task.ownerId !== undefined && (typeof task.ownerId !== 'string' || !task.ownerId)) ||
      ((task.status === 'in_progress' || task.status === 'completed') && task.ownerId === undefined) ||
      !checkedList(task.dependencies, 32) || !checkedList(task.writeScopes, 32) ||
      task.writeScopes.some((path) => /(^[\\/]|:|\\)/.test(path) || path.split('/').some((segment) => !segment || segment === '.' || segment === '..'))) {
      throw taskError('Invalid task record or workspace-relative write scope.');
    }
    byId.set(task.id, task);
  }
  const visiting = new Set<string>();
  const visited = new Set<string>();
  const visit = (task: SharedTask): void => {
    if (visiting.has(task.id)) { throw taskError('Task dependencies contain a cycle.'); }
    if (visited.has(task.id)) { return; }
    visiting.add(task.id);
    for (const id of task.dependencies) {
      const dependency = byId.get(id);
      if (!dependency || (task.status !== 'deleted' && dependency.status === 'deleted')) {
        throw taskError('Task dependency does not exist or was deleted.');
      }
      visit(dependency);
    }
    visiting.delete(task.id);
    visited.add(task.id);
  };
  tasks.forEach(visit);
}

export function taskReady(task: SharedTask, tasks: SharedTask[]): boolean {
  return task.status === 'pending' && task.dependencies.every((id) => tasks.some((item) => item.id === id && item.status === 'completed'));
}

export function newSharedTask(id: string, input: SharedTaskInput): SharedTask {
  return { id, title: input.title ?? '', details: input.details ?? '', dependencies: input.dependencies ?? [],
    writeScopes: input.writeScopes ?? [], status: 'pending', revision: 1 };
}

export function changeSharedTask(task: SharedTask, change: SharedTaskChange, caller: string, lead: string,
  tasks: SharedTask[], resolveOwner: (name: string) => string): SharedTask {
  if (task.status === 'deleted') { throw taskError('Task is deleted.'); }
  if (task.revision !== change.revision) { throw taskError('Task changed. Read the current revision before editing.'); }
  const next: SharedTask = { id: task.id, title: task.title, details: task.details, dependencies: task.dependencies,
    writeScopes: task.writeScopes, ownerId: task.ownerId, revision: task.revision + 1, status: task.status };
  if (change.action === 'claim') {
    if (!taskReady(task, tasks) || (task.ownerId !== undefined && task.ownerId !== caller)) {
      throw taskError('Only a ready task assigned to you or without an owner can be claimed.');
    }
    next.status = 'in_progress'; next.ownerId = caller;
    return next;
  }
  if (caller !== lead && task.ownerId !== caller) { throw taskError('Only the lead or task owner can update this task.'); }
  switch (change.action) {
    case 'complete':
      if (task.status !== 'in_progress') { throw taskError('Claim the task before completing it.'); }
      next.status = 'completed';
      break;
    case 'release':
    case 'reopen':
      if (task.status !== (change.action === 'release' ? 'in_progress' : 'completed')) {
        throw taskError('This task cannot be released or reopened from its current state.');
      }
      next.status = 'pending'; next.ownerId = undefined;
      break;
    case 'assign':
      if (caller !== lead || task.status !== 'pending') { throw taskError('Only the lead can assign a pending task.'); }
      next.ownerId = change.owner === undefined ? undefined : resolveOwner(change.owner);
      break;
    case 'edit':
      if (task.status !== 'pending' && task.status !== 'in_progress') { throw taskError('Only live tasks can be edited.'); }
      next.title = change.title ?? task.title; next.details = change.details ?? task.details;
      next.dependencies = change.dependencies ?? task.dependencies; next.writeScopes = change.writeScopes ?? task.writeScopes;
      break;
    case 'delete':
      if (caller !== lead || task.status === 'in_progress') { throw taskError('Only the lead can delete a task that is not in progress.'); }
      next.status = 'deleted';
      break;
    default: throw taskError('Unknown task action.');
  }
  return next;
}

function covers(scope: string, path: string): boolean { return scope === path || path.startsWith(scope + '/'); }

export function taskConflicts(task: SharedTask, tasks: SharedTask[]): string[] {
  if (task.status === 'completed' || task.status === 'deleted') { return []; }
  return tasks.filter((other) => other.id !== task.id && other.status === 'in_progress' &&
    task.writeScopes.some((left) => other.writeScopes.some((right) => covers(left, right) || covers(right, left)))).map((item) => item.id);
}
