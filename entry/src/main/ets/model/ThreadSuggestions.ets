import { ThreadViewModel } from '../viewmodel/SessionViewModels';

const MAX_SUGGESTIONS: number = 6;

export function canReference(current: ThreadViewModel, item: ThreadViewModel): boolean {
  if (item.sideChat || item.id === current.id || current.references.some((ref) => ref.threadId === item.id)) {
    return false;
  }
  // Selection hydrates deferred history and checks that it contains a complete reply.
  return (item.historySize || 0) > item.records.length ||
    item.records.some((message) => message.role === 'assistant' && message.status === 'complete');
}

function precedes(item: ThreadViewModel, other: ThreadViewModel, projectId?: string): boolean {
  if (projectId && (item.projectId === projectId) !== (other.projectId === projectId)) {
    return item.projectId === projectId;
  }
  return item.updatedAt > other.updatedAt;
}

export function matchingReferences(threads: ThreadViewModel[], current: ThreadViewModel, query: string,
  existenceOnly: boolean = false): ThreadViewModel[] {
  const search = query.trim().toLowerCase();
  const matches = (item: ThreadViewModel): boolean =>
    (!search || item.title.toLowerCase().includes(search)) && canReference(current, item);
  if (existenceOnly) {
    const first = threads.find(matches);
    return first ? [first] : [];
  }
  return recentThreads(threads, matches, current.projectId);
}

// Retain only the visible prefix, preserving input order for equal timestamps.
export function recentThreads(threads: ThreadViewModel[], accept?: (thread: ThreadViewModel) => boolean,
  projectId?: string): ThreadViewModel[] {
  const matches: ThreadViewModel[] = [];
  for (const item of threads) {
    if (matches.length === MAX_SUGGESTIONS && !precedes(item, matches[MAX_SUGGESTIONS - 1], projectId)) { continue; }
    if (accept && !accept(item)) { continue; }
    let index = matches.length;
    while (index > 0 && precedes(item, matches[index - 1], projectId)) { index--; }
    matches.splice(index, 0, item);
    if (matches.length > MAX_SUGGESTIONS) { matches.pop(); }
  }
  return matches;
}
