import { SessionPhase } from '../services/SessionContracts';

export interface CollaborationThread {
  id: string; title: string; updatedAt: number; phase: SessionPhase; waiting?: boolean; status?: string; error: string; queued: number; model: string;
}

export interface CollaborationOutput {
  thread: CollaborationThread; messages: CollaborationMessage[];
}
export interface CollaborationTool { id: string; name: string; status: string; }
export interface CollaborationMessage {
  id: string; role: string; content: string; status: string; error: string; thinking: boolean; tools: CollaborationTool[];
  contentOffset?: number;
}

@Observed
export class CollaborationMessageState implements CollaborationMessage {
  id: string = ''; role: string = ''; content: string = ''; status: string = ''; error: string = '';
  thinking: boolean = false; tools: CollaborationTool[] = [];
  constructor(message: CollaborationMessage) { this.update(message); }
  update(message: CollaborationMessage): void {
    this.id = message.id; this.role = message.role; this.content = message.content;
    this.status = message.status; this.error = message.error; this.thinking = message.thinking; this.tools = message.tools;
  }
}
export interface GroupDevice { key: string; name: string; address: string; endpoint?: string; }
export const MAX_PACKET_CHARS = 2 * 1024 * 1024;
export interface CollaborationPacket {
  version: number;
  kind: 'auth' | 'ping' | 'pong' | 'members' | 'catalog' | 'watch' | 'output' | 'command' | 'receipt';
  member?: GroupDevice; members?: GroupDevice[]; ticket?: string; group?: string;
  epoch?: string; seq?: number; snapshot?: boolean;
  threads?: CollaborationThread[]; threadId?: string; output?: CollaborationOutput;
  requestId?: string; action?: 'create' | 'send' | 'stop'; text?: string; error?: string;
  from?: number;
  watchId?: string;
}

// Initial selection is a snapshot; later packets replace a changed tail and append only new text.
export function collaborationUpdate(previous: CollaborationOutput | undefined, current: CollaborationOutput): CollaborationPacket | undefined {
  if (!previous || previous.thread.id !== current.thread.id) { return { version: 2, kind: 'output', output: current, from: 0 }; }
  let from = 0;
  while (from < Math.min(previous.messages.length, current.messages.length) &&
    JSON.stringify(previous.messages[from]) === JSON.stringify(current.messages[from])) { from++; }
  if (from === previous.messages.length && from === current.messages.length &&
    JSON.stringify(previous.thread) === JSON.stringify(current.thread)) { return undefined; }
  const messages = current.messages.slice(from).map((message, index): CollaborationMessage => {
    const old = previous.messages[from + index];
    if (!old || old.id !== message.id || !message.content.startsWith(old.content)) { return message; }
    return { id: message.id, role: message.role, content: message.content.slice(old.content.length),
      contentOffset: old.content.length, status: message.status, error: message.error, thinking: message.thinking, tools: message.tools };
  });
  return { version: 2, kind: 'output', from: from, output: { thread: current.thread, messages: messages } };
}

export function applyCollaborationUpdate(previous: CollaborationOutput | undefined, packet: CollaborationPacket): CollaborationOutput {
  const output = packet.output!; const from = packet.from ?? 0;
  if (!Number.isSafeInteger(from) || from < 0 || (from > 0 && (!previous || previous.thread.id !== output.thread.id || from > previous.messages.length))) {
    throw new Error('Collaboration output sequence mismatch.');
  }
  const messages = output.messages.map((message, index): CollaborationMessage => {
    const offset = message.contentOffset;
    const old = previous?.thread.id === output.thread.id ? previous.messages[from + index] : undefined;
    if (offset !== undefined && (!old || old.id !== message.id || offset !== old.content.length)) {
      throw new Error('Collaboration text sequence mismatch.');
    }
    return { id: message.id, role: message.role, content: (offset !== undefined ? old!.content : '') + message.content,
      status: message.status, error: message.error, thinking: message.thinking, tools: message.tools };
  });
  return { thread: output.thread, messages: (from > 0 ? previous!.messages.slice(0, from) : []).concat(messages) };
}
