import { AppData, MessageData, ThreadData } from './Conversation';
import { storedContinuations } from './TurnVersions';
import { workspaceLookup } from './Project';
import { FileDiff } from './FileDiff';
import { AgentStep, ToolExecution } from './Agent';

export interface TurnFileChange { order: number; diff: FileDiff; }

// Receipts keep the net change as of that commit. Use commit order, not parallel call order.
export function turnFileChanges(steps: AgentStep[]): FileDiff[] {
  const latest = new Map<string, TurnFileChange>();
  const visit = (tool: ToolExecution): void => {
    if (tool.status === 'complete' && tool.turnFileChange) {
      const change = tool.turnFileChange;
      if (!latest.has(change.diff.path) || latest.get(change.diff.path)!.order < change.order) { latest.set(change.diff.path, change); }
    }
    (tool.children || []).forEach(visit);
  };
  steps.forEach((step: AgentStep) => step.tools.forEach(visit));
  return Array.from(latest.values()).map((change: TurnFileChange) => change.diff)
    .filter((diff: FileDiff) => diff.created || diff.added > 0 || diff.removed > 0)
    .sort((a: FileDiff, b: FileDiff) => a.path.localeCompare(b.path));
}

function normalized(path: string): string { return path.replace(/\\/g, '/').replace(/^(\.\/)+/, ''); }
function toolModified(tools: ToolExecution[], path: string): boolean {
  for (const tool of tools) {
    if (tool.status === 'complete' && ['write_file', 'edit_file'].includes(tool.call.function.name)) {
      const args = JSON.parse(tool.call.function.arguments) as Record<string, string>;
      if (typeof args.path === 'string' && normalized(args.path) === path) { return true; }
    }
    if (toolModified(tool.children || [], path)) { return true; }
  }
  return false;
}

// Only a successful edit in this workspace is evidence of AI authorship.
export async function aiAssistedFile(data: AppData, workspaceId: string, path: string,
  load: (thread: ThreadData) => Promise<MessageData[]>): Promise<boolean> {
  const target = normalized(path);
  const workspaceFor = workspaceLookup(data);
  for (const thread of data.threads) {
    if (workspaceFor(thread) !== workspaceId) { continue; }
    if (thread.compaction?.fileOperations?.modifiedFiles.some(file => normalized(file) === target)) { return true; }
    const messages = thread.deferredHistory ? await load(thread) : thread.messages;
    // Switching replies does not undo file writes from an earlier version.
    for (const version of storedContinuations(thread, messages)) {
      if (version.messages.some(message => message.steps?.some(step => toolModified(step.tools, target)))) { return true; }
    }
  }
  return false;
}
