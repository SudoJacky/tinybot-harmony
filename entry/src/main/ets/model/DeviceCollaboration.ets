import { SessionPhase } from '../services/SessionContracts';
import { AgentStep } from './Agent';
import { ModelChoice, ModelReference } from './ProviderProfiles';
import { ToolApprovalMode } from './ToolApprovalMode';

export interface CollaborationThread {
  id: string; title: string; updatedAt: number; phase: SessionPhase; waiting?: boolean; status?: string; error: string; queued: number; model: string;
  modelRef?: ModelReference;
  approval?: ToolApprovalMode;
}

export function sameCollaborationThread(a: CollaborationThread, b: CollaborationThread): boolean {
  return a === b || (a.id === b.id && a.title === b.title && a.updatedAt === b.updatedAt &&
    a.phase === b.phase && a.waiting === b.waiting && a.status === b.status && a.error === b.error &&
    a.queued === b.queued && a.model === b.model && a.approval === b.approval &&
    a.modelRef?.providerId === b.modelRef?.providerId && a.modelRef?.modelId === b.modelRef?.modelId);
}

export interface CollaborationOptions { model?: ModelReference; approval?: ToolApprovalMode; }
export interface CollaborationControls {
  models: ModelChoice[];
  defaults: CollaborationOptions;
}
export type CollaborationAction = 'create' | 'configure' | 'send' | 'stop';

export interface CollaborationOutput {
  thread: CollaborationThread; messages: CollaborationMessage[];
}
export interface CollaborationTool { id: string; name: string; status: string; }
export interface CollaborationMessage {
  id: string; role: string; content: string; status: string; error: string; thinking: boolean; tools: CollaborationTool[];
  contentOffset?: number;
  modelRef?: ModelReference;
  steps?: AgentStep[];
  stepUpdate?: CollaborationStepUpdate;
}

export interface CollaborationStepUpdate {
  index: number;
  content?: string;
  contentOffset?: number;
  reasoning?: string;
  reasoningOffset?: number;
}

export type GroupDeviceForm = 'phone' | 'tablet' | '2in1';
export function groupDeviceForm(value: string | undefined): GroupDeviceForm | undefined {
  if (value === 'phone' || value === 'tablet' || value === '2in1') { return value; }
  return undefined;
}

export interface GroupDevice { key: string; name: string; address: string; endpoint?: string; form?: GroupDeviceForm; }
export interface CollaborationHistoryEntry {
  id: string; device: string; deviceName: string; form?: GroupDeviceForm; thread: string; title: string; updatedAt: number;
}

export function collaborationHistoryId(device: string, thread: string): string { return device + ':' + thread; }
export const MAX_PACKET_CHARS = 2 * 1024 * 1024;
export interface CatalogPage { revision: number; index: number; count: number; }
export interface CollaborationPacket {
  version: number;
  kind: 'auth' | 'ping' | 'pong' | 'members' | 'catalog' | 'watch' | 'output' | 'command' | 'receipt';
  member?: GroupDevice; members?: GroupDevice[]; ticket?: string; group?: string;
  epoch?: string; seq?: number; snapshot?: boolean;
  pagedCatalog?: boolean; page?: CatalogPage;
  threads?: CollaborationThread[]; controls?: CollaborationControls; threadId?: string; output?: CollaborationOutput;
  requestId?: string; action?: CollaborationAction; text?: string; options?: CollaborationOptions; error?: string;
  from?: number;
  watchId?: string;
}

// A scoped event supplies the current suffix starting at offset.
export function collaborationUpdate(previous: CollaborationOutput | undefined, current: CollaborationOutput, offset: number = 0): CollaborationPacket | undefined {
  if (!previous || previous.thread.id !== current.thread.id) {
    if (offset !== 0) { throw new Error('Collaboration update has no matching history'); }
    return { version: 2, kind: 'output', output: current, from: 0 };
  }
  if (!Number.isInteger(offset) || offset < 0 || offset > previous.messages.length) {
    throw new Error('Invalid collaboration update offset');
  }
  let unchanged = 0;
  while (unchanged < Math.min(previous.messages.length - offset, current.messages.length) &&
    JSON.stringify(previous.messages[offset + unchanged]) === JSON.stringify(current.messages[unchanged])) { unchanged++; }
  const from = offset + unchanged;
  if (from === previous.messages.length && unchanged === current.messages.length &&
    sameCollaborationThread(previous.thread, current.thread)) { return undefined; }
  const messages = current.messages.slice(unchanged).map((message, index): CollaborationMessage => {
    const old = previous.messages[from + index];
    if (!old || old.id !== message.id || !message.content.startsWith(old.content)) { return message; }
    return { id: message.id, role: message.role, content: message.content.slice(old.content.length),
      contentOffset: old.content.length, status: message.status, error: message.error, thinking: message.thinking,
      tools: message.tools, steps: message.steps, modelRef: message.modelRef };
  });
  return { version: 2, kind: 'output', from: from, output: { thread: current.thread, messages: messages } };
}

export function applyCollaborationUpdate(previous: CollaborationOutput | undefined, packet: CollaborationPacket): CollaborationOutput {
  const output = packet.output!; const from = packet.from ?? 0;
  if (!Number.isSafeInteger(from) || from < 0 || (from > 0 && (!previous || previous.thread.id !== output.thread.id || from > previous.messages.length))) {
    throw new Error('Collaboration output sequence mismatch.');
  }
  const tail = output.messages.map((message, index): CollaborationMessage => {
    const offset = message.contentOffset;
    const old = previous?.thread.id === output.thread.id ? previous.messages[from + index] : undefined;
    if (offset !== undefined && (!old || old.id !== message.id || offset !== old.content.length)) {
      throw new Error('Collaboration text sequence mismatch.');
    }
    const steps = message.stepUpdate ? applyStepUpdate(old?.steps, message.stepUpdate) : message.steps;
    return { id: message.id, role: message.role, content: (offset !== undefined ? old!.content : '') + message.content,
      status: message.status, error: message.error, thinking: message.thinking, tools: message.tools, steps, modelRef: message.modelRef };
  });
  if (!previous || previous.thread.id !== output.thread.id) {
    return { thread: output.thread, messages: tail };
  }
  // Validate the entire tail before updating the receiver's transcript in place.
  const messages = previous.messages;
  for (let index = 0; index < tail.length; index++) { messages[from + index] = tail[index]; }
  messages.length = from + tail.length;
  return { thread: output.thread, messages: messages };
}

function updatedText(previous: string, text: string | undefined, offset: number | undefined): string {
  if (text === undefined) { return previous; }
  if (offset === undefined) { return text; }
  if (offset !== previous.length) { throw new Error('Collaboration step sequence mismatch.'); }
  return previous + text;
}

function applyStepUpdate(previous: AgentStep[] | undefined, change: CollaborationStepUpdate): AgentStep[] {
  const steps = previous || [];
  if (!Number.isInteger(change.index) || change.index < 0 || change.index > steps.length) {
    throw new Error('Collaboration step sequence mismatch.');
  }
  const old: AgentStep = steps[change.index] || { content: '', tools: [] };
  const updated: AgentStep = {
    content: updatedText(old.content, change.content, change.contentOffset),
    reasoningContent: updatedText(old.reasoningContent || '', change.reasoning, change.reasoningOffset),
    tools: old.tools, requestError: old.requestError, retries: old.retries, usage: old.usage
  };
  const result = steps.slice();
  result[change.index] = updated;
  return result;
}
