import { toolReceipts } from './Agent';
import { CONTENT_GUARD_REFUSAL } from './ContentGuard';
import { MessageData, ThreadData } from './Conversation';
import { PendingMemoryTurn } from './MemoryMaintenance';
import { ModelReference } from './ProviderProfiles';

export type TurnCompletion = 'paused' | 'complete' | 'queued';

// Stage the outcome with the last transcript checkpoint, before any background review can start.
export function finishTurn(thread: ThreadData, user: MessageData, answer: MessageData,
  selectedMemory: string[], memoryModel?: ModelReference): TurnCompletion {
  const steps = answer.steps || [];
  if (answer.status !== 'complete' || steps[steps.length - 1]?.content === CONTENT_GUARD_REFUSAL) {
    thread.queuePaused = true;
    return 'paused';
  }
  thread.lastMemoryVersions = selectedMemory;
  thread.memorySnapshot = undefined;
  if (!memoryModel || thread.subagent || !user.content.trim()) { return 'complete'; }
  const handled = steps.some((step) => toolReceipts(step.tools).some((tool) =>
    tool.call.function.name === 'memory' && !/"operations"\s*:\s*\[\s*\]/.test(tool.call.function.arguments)));
  if (handled) { return 'complete'; }
  const pending: PendingMemoryTurn = { userId: user.id, answerId: answer.id, queuedAt: Date.now(),
    providerId: memoryModel.providerId, modelId: memoryModel.modelId };
  thread.memoryPending = (thread.memoryPending || []).concat(pending);
  return 'queued';
}
