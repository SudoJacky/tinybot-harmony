import { ThreadViewModel } from './SessionViewModels';

export interface BranchRow {
  thread: ThreadViewModel;
  depth: number;
}

// The ordered list owns the view models. Index references only, never transcripts or copies.
export class ThreadIndex {
  readonly threads: ThreadViewModel[];
  private byId: Map<string, ThreadViewModel> = new Map();
  private sides: Map<string, ThreadViewModel[]> = new Map();
  private agents: Map<string, ThreadViewModel[]> = new Map();
  private branchRows?: BranchRow[];

  constructor(threads: ThreadViewModel[]) {
    this.threads = threads;
    for (const thread of threads) {
      this.byId.set(thread.id, thread);
      if (thread.sideChat && thread.parentThreadId) { this.collect(this.sides, thread.parentThreadId, thread); }
      if (thread.subagent) { this.collect(this.agents, thread.subagent.rootId, thread); }
    }
  }

  private collect(groups: Map<string, ThreadViewModel[]>, id: string, thread: ThreadViewModel): void {
    const group = groups.get(id);
    if (group) { group.push(thread); } else { groups.set(id, [thread]); }
  }

  get(id?: string): ThreadViewModel | undefined { return id ? this.byId.get(id) : undefined; }
  sideChats(parentId: string): ThreadViewModel[] { return this.sides.get(parentId) || []; }
  subagents(rootId: string): ThreadViewModel[] { return this.agents.get(rootId) || []; }

  // Only the branches screen needs the tree. Keep sibling order and avoid recursion on deep imports.
  branches(): BranchRow[] {
    if (this.branchRows) { return this.branchRows; }
    const children = new Map<string, ThreadViewModel[]>();
    const stack: BranchRow[] = [];
    for (const thread of this.threads) {
      if (thread.sideChat) { continue; }
      const parent = this.get(thread.parentThreadId);
      if (!parent || parent.sideChat) { stack.push({ thread: thread, depth: parent ? this.depth(thread) : 0 }); }
      else { this.collect(children, parent.id, thread); }
    }
    stack.reverse();
    const rows: BranchRow[] = [];
    const seen = new Set<string>();
    while (stack.length) {
      const row = stack.pop()!;
      seen.add(row.thread.id);
      const group = children.get(row.thread.id);
      if (group || row.depth > 0) { rows.push(row); }
      if (group) {
        const depth = Math.min(12, row.depth + 1);
        for (let i = group.length - 1; i >= 0; i--) { stack.push({ thread: group[i], depth: depth }); }
      }
    }
    // Parent cycles have no root. Retain those rows once in their original order.
    for (const thread of this.threads) {
      if (!thread.sideChat && !seen.has(thread.id)) { rows.push({ thread: thread, depth: this.depth(thread) }); }
    }
    this.branchRows = rows;
    return rows;
  }

  private depth(thread: ThreadViewModel): number {
    let depth = 0;
    const seen = new Set<string>();
    let current = thread;
    while (depth < 12 && current.parentThreadId && !seen.has(current.id)) {
      const parent = this.byId.get(current.parentThreadId);
      if (!parent) { break; }
      seen.add(current.id);
      current = parent;
      depth++;
    }
    return depth;
  }
}
