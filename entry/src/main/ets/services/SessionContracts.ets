import { BrowserPreview } from '../model/BrowserPreview';
import { LogFields } from '../model/DiagnosticLog';
import { ProductivityData, Attachment, McpServer } from '../model/Productivity';
import { AppData, DeferredHistory, MessageData, ModelConfig, ThreadData } from '../model/Conversation';
import { ModelReference, ProviderProfile } from '../model/ProviderProfiles';
import { ExtensionSettings, SkillData } from '../model/Skills';
import { LiveResources, McpRequest } from '../model/ResourceManagement';
import { ThreadSearchMatch } from '../model/SessionManagement';
import { Cancellation } from './Cancellation';
import { SkillHub } from './SkillHub';
import { AgentTools } from './AgentLoop';
import { ContextTokenItem } from '../model/ContextBreakdown';
import { ProjectData } from '../model/Project';
import { SharedFolder } from '../model/SharedFolders';
import { ToolExecution } from '../model/Agent';
import { FileAnnotation } from '../model/FileAnnotation';

export interface ThreadCheckpoint { threadId: string; messageId?: string; }

export interface SessionRepository {
  loadStartup?(): Promise<AppData>;
  promoteHistoryOrders?(): Promise<void>;
  loadHistory?(thread: ThreadData, retainRows?: boolean): Promise<MessageData[]>;
  loadHistoryPage?(thread: ThreadData, end: number, limit: number): Promise<MessageData[]>;
  releaseHistory?(thread: ThreadData): DeferredHistory | undefined;
  discardStagedHistories?(live: ThreadData[]): void;
  scheduleHistoryIndex?(): void;
  historyCandidates?(needle: string): Promise<Map<string, Set<string>> | undefined>;
  searchHistory?(thread: ThreadData, needle: string, cancellation: Cancellation, candidates?: Set<string>): Promise<ThreadSearchMatch | undefined>;
  load(): Promise<AppData>;
  // Capture call-time values synchronously. Omitted IDs mean a full save; otherwise unchanged threads are reused.
  // A checkpoint changes only metadata, or one message in addition to metadata.
  // A changed thread without a checkpoint can contain arbitrary transcript edits.
  save(data: AppData, changedThreadIds?: string[], checkpoints?: ThreadCheckpoint[]): Promise<void>;
}

export interface SessionResources {
  authorizeGeneration?(): Promise<void>;
  prepareGeneration?(): Promise<void>;
  recoverUi?(threadId: string, content: string, error: Error, cancellation: Cancellation, workspaceId?: string): Promise<string>;
  afterTask?(threadId: string, messageId: string, content: string, workspaceId?: string): Promise<void>;
  createId(): string;
  // Provision the conversation's workspace, or require its existing shared workspace.
  ensureWorkspace(threadId: string, sharedWorkspaceId?: string): Promise<void>;
  prepareWorkspaces?(projectWorkspaceIds: string[], threadWorkspaceIds: string[]): Promise<void>;
  prepareAttachments?(items: Attachment[], threadId: string, sharedWorkspaceId?: string): Promise<Attachment[]>;
  verifyFileAnnotations?(threadId: string, items: FileAnnotation[], project?: ProjectData): Promise<void>;
  tools(threadId: string, extensions: ExtensionSettings, selected: string, productivity?: ProductivityData, attachments?: Attachment[], live?: LiveResources, workspaceId?: string, project?: ProjectData, resolvePreview?: (previewId: string) => BrowserPreview): AgentTools;
  persistProjectFolders?(folders: SharedFolder[]): Promise<void>;
  revokeProjectFolders?(folders: SharedFolder[]): Promise<void>;
  activateProjectFolders?(projects: ProjectData[]): Promise<void>;
  installSkill?(source: string, paths: string[], cancellation: Cancellation): Promise<SkillData>;
  skillHub?: SkillHub;
  prepareMcp?(server: McpServer, request: McpRequest, cancellation: Cancellation, confirm?: boolean): Promise<McpServer>;
  closeMcp?(id: string): void;
  testMcp?(server: McpServer, cancellation: Cancellation, workspaceId: string, threadId: string): Promise<number>;
  reportResources?(event: string, fields?: LogFields): void;
  configureProviders(profiles: ProviderProfile[]): void;
  reportError(event: string, error: Error | string, fields?: LogFields): void;
  scheduleMemory?(callback: () => void, delay: number): () => void;
  reportMemory?(event: string, fields?: LogFields): void;
}

export type SessionPhase = 'idle' | 'loading' | 'saving' | 'running' | 'compacting' | 'memory';

export interface SessionState {
  // phase/context/error describe the selected chat; these fields describe the application.
  runningThreadIds?: string[];
  memoryReviewRunning?: boolean;
  canNavigate?: boolean;
  compatibilityWarnings?: string[];
  ready: boolean;
  phase: SessionPhase;
  error: string;
  saveError: string;
  contextStatus: string;
  contextTokens: number;
  // Stable for one prepared request. Each consumer reads its own detached rows on change.
  readContextItems?: () => ContextTokenItem[];
  contextSource?: string;
  acceptingSteering: boolean;
}

export type SettingsToggle = 'autoMemory' | 'readOnly' | 'saveSummary' | 'autoCompact' | 'webEnabled' | 'newChatOnStartup';

export interface SessionPreferences {
  config: ModelConfig;
  extensions: ExtensionSettings;
  productivity: ProductivityData;
}

export interface ModelSelection {
  threadIds: string[];
  model?: ModelReference;
  reasoning?: string;
  config?: ModelConfig;
}

export interface SessionStreamUpdate {
  threadId: string;
  messageId: string;
  step: number;
  content?: string;
  stepContent?: string;
  reasoningContent?: string;
}

export interface TranscriptMessage {
  data: MessageData;
  selected: number;
  count: number;
}

export interface TranscriptUpdate {
  start: number;
  messages: TranscriptMessage[];
  moveToFront: boolean;
  released?: boolean; // Drop the visible window. Persisted messages are unchanged.
}

// Membership changes preserve the existing transcript views. Only new chats carry message data.
export interface ArchiveChange { ids: string[]; archived: boolean; }
export interface ThreadListUpdate {
  projects?: ProjectData[];
  added?: ThreadData[];
  append?: boolean;
  parent?: ThreadData;
  removed?: string[];
  archive?: ArchiveChange;
}

// A transcript update replaces one thread's suffix.
export interface SessionEvent {
  kind: 'snapshot' | 'selection' | 'preferences' | 'model-selection' | 'message' | 'tool' | 'stream' | 'draft' | 'state' | 'thread' | 'thread-list' | 'task-complete' | 'transcript';
  state: SessionState;
  stream?: SessionStreamUpdate[];
  preferences?: SessionPreferences;
  modelSelection?: ModelSelection;
  data?: AppData;
  thread?: ThreadData;
  threadList?: ThreadListUpdate;
  activeThreadId?: string;
  transcript?: TranscriptUpdate;
  threadId?: string;
  message?: MessageData;
  messageId?: string;
  tool?: ToolExecution;
  parentToolCallId?: string;
  content?: string;
  panelContext?: string;
  step?: number;
}
