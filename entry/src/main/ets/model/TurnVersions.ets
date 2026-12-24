import { MessageData, ThreadData, TurnContinuation, TurnVersions } from './Conversation';
import { t } from './I18n';

// Storage and transfer traverse every path. Prompt assembly and tools read only thread.messages.
export function storedContinuations(thread: ThreadData, messages: MessageData[] = thread.messages): TurnContinuation[] {
  const paths: TurnContinuation[] = [{ messages: messages, teams: thread.teams }];
  for (let i = 0; i < paths.length; i++) {
    for (const message of paths[i].messages) {
      for (const other of message.versions?.others || []) { paths.push(other); }
      for (const other of message.replyVersions?.others || []) { paths.push(other); }
    }
  }
  return paths;
}

export function hasLegacyTeamHistory(thread: ThreadData): boolean {
  return !!thread.teams?.length || storedContinuations(thread).some((path) => !!path.teams?.length);
}

export function replaceTurnPath(thread: ThreadData, source: MessageData, destination: number | MessageData[]): number {
  const start = thread.messages.indexOf(source);
  const isAnswer = source.role === 'assistant';
  const prompt = isAnswer ? thread.messages[start - 1] : source;
  if (start < 0 || prompt?.role !== 'user') { throw new Error(t('消息版本已变更，请重试。')); }
  const previous = isAnswer ? prompt.replyVersions : prompt.versions;
  const others = previous?.others.slice() || [];
  const selected = typeof destination === 'number' ? destination : others.length + 1;
  if (typeof destination === 'number' && (!Number.isInteger(selected) || selected < 0 ||
    selected > others.length || selected === (previous?.selected || 0))) { throw new Error(t('消息版本已变更，请重试。')); }

  const suffix = thread.messages.slice(start);
  const ids = new Set(suffix.map((message) => message.id));
  const teams = thread.teams || [];
  const parked: TurnContinuation = { messages: suffix, teams: teams.filter((run) => ids.has(run.ownerMessageId || '')) };
  // Remove the selector before parking its owner so the archive stays acyclic.
  if (!isAnswer) { source.versions = undefined; }
  others.splice(previous?.selected || 0, 0, parked);
  const next: TurnContinuation = typeof destination === 'number' ? others.splice(selected, 1)[0] : { messages: destination };
  const versions: TurnVersions = { selected: selected, others: others };
  if (isAnswer) { prompt.replyVersions = versions; } else { next.messages[0].versions = versions; }
  thread.messages = thread.messages.slice(0, start).concat(next.messages);
  thread.teams = teams.filter((run) => !ids.has(run.ownerMessageId || '')).concat(next.teams || []);
  thread.compaction = undefined;
  thread.memorySnapshot = undefined;
  thread.lastMemoryVersions = undefined;
  thread.memoryPending = thread.memoryPending?.filter((turn) => !ids.has(turn.userId) && !ids.has(turn.answerId));
  if (thread.memoryReviewedMessageId && (ids.has(thread.memoryReviewedMessageId) || thread.memoryReviewedMessageId === prompt.id)) {
    thread.memoryReviewedMessageId = undefined;
  }
  if (thread.pendingInputs?.length) { thread.queuePaused = true; }
  thread.updatedAt = Date.now();
  return start;
}
