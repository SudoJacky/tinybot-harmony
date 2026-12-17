import { Cancellation } from './Cancellation';
import { TextEdit } from '../model/WorkspaceEdit';

export interface WorkspaceEntry { name: string; kind: string; modifiedAt?: number; bytes?: number; }
export interface WorkspaceListing { path: string; entries: WorkspaceEntry[]; truncated: boolean; nextOffset?: number; }
export type WorkspaceSortField = 'name' | 'modifiedAt' | 'bytes';
export interface WorkspaceSort { field: WorkspaceSortField; descending: boolean; }
export interface WorkspaceText { path: string; content: string; version: string; }

export const WORKSPACE_PAGE_SIZE: number = 200;

export function sortWorkspaceEntries(entries: WorkspaceEntry[], sort: WorkspaceSort): WorkspaceEntry[] {
  return entries.slice().sort((a, b) => {
    if (a.kind === 'directory' && b.kind !== 'directory') { return -1; }
    if (b.kind === 'directory' && a.kind !== 'directory') { return 1; }

    const byName = a.name.localeCompare(b.name);
    const direction = sort.descending ? -1 : 1;
    if (sort.field === 'name') { return direction * byName; }
    if (sort.field === 'bytes' && a.kind === 'directory') { return byName; }

    const first = sort.field === 'modifiedAt' ? a.modifiedAt : a.bytes;
    const second = sort.field === 'modifiedAt' ? b.modifiedAt : b.bytes;
    if (first === undefined) { return second === undefined ? byName : 1; }
    if (second === undefined) { return -1; }
    return direction * (first - second) || byName;
  });
}

export function workspacePage(path: string, entries: WorkspaceEntry[], offset: number, sort?: WorkspaceSort): WorkspaceListing {
  const ordered = sort ? sortWorkspaceEntries(entries, sort) : entries;
  const end = offset + WORKSPACE_PAGE_SIZE;
  return workspaceListing(path, ordered.slice(offset, end), end < ordered.length ? end : undefined);
}

export function workspaceListing(path: string, entries: WorkspaceEntry[], nextOffset?: number): WorkspaceListing {
  return { path: path, entries: entries, truncated: nextOffset !== undefined, nextOffset: nextOffset };
}
// null means create only. Interactive editors must pass the version they opened;
// omission is an unconditional write for callers that explicitly own that policy.
export interface WorkspaceWriteGuard { version: string | null; }
export interface WorkspaceWrite {
  path: string; bytes: number; written: boolean;
  // Local write receipt metadata; WorkspaceTools excludes it from the model result.
  before?: string; after?: string; created?: boolean; version: string;
}
export interface FileBaseline { path: string; existed: boolean; content: string; sourceUri?: string; }

export interface StreamingJobWorkspace extends FileJobWorkspace {
  list(path: string, cancellation: Cancellation, offset?: number): Promise<WorkspaceListing>;
  streamJobInput(path: string, maximum: number, cancellation: Cancellation,
    consume: (source: number | Uint8Array, size: number) => Promise<void>): Promise<number>;
  createJobOutputs(paths: string[], cancellation: Cancellation, fill: (index: number, fd: number) => Promise<void>,
    commit: () => Promise<void>): Promise<void>;
}

export interface FileJobWorkspace {
  readJobInput(path: string, maximum: number, cancellation: Cancellation): Promise<Uint8Array>;
  createJobOutput(path: string, bytes: Uint8Array, cancellation: Cancellation, expectedVersion?: string): Promise<void>;
}

// Native storage and in-memory adapters share typed results. Tool dispatch owns JSON encoding.
export interface WorkspaceFiles {
  list(path: string, cancellation: Cancellation, offset?: number): Promise<WorkspaceListing>;
  read(path: string, cancellation: Cancellation, maximumTextBytes?: number, forceOcr?: boolean): Promise<WorkspaceText>;
  write(path: string, content: string, cancellation: Cancellation, guard?: WorkspaceWriteGuard): Promise<WorkspaceWrite>;
  edit(path: string, edits: TextEdit[], version: string, cancellation: Cancellation): Promise<WorkspaceWrite>;
}
