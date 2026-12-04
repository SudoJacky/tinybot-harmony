import { Cancellation } from './Cancellation';
import { TextEdit } from '../model/WorkspaceEdit';

export interface WorkspaceEntry { name: string; kind: string; }
export interface WorkspaceListing { path: string; entries: WorkspaceEntry[]; truncated: boolean; nextOffset?: number; }
export interface WorkspaceText { path: string; content: string; version: string; }
// null means create only. Interactive editors must pass the version they opened;
// omission is an unconditional write for callers that explicitly own that policy.
export interface WorkspaceWriteGuard { version: string | null; }
export interface WorkspaceWrite {
  path: string; bytes: number; written: boolean;
  // Local write receipt metadata; WorkspaceTools excludes it from the model result.
  before?: string; after?: string; created?: boolean; version: string;
}
export interface FileBaseline { path: string; existed: boolean; content: string; sourceUri?: string; }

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
