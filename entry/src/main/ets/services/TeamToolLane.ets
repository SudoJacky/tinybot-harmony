import { ToolCall, ToolDefinition, ToolExecutionMode } from '../model/Agent';
import { AgentTools, ToolInvocationContext } from './AgentLoop';
import { Cancellation } from './Cancellation';

// Concurrent reads share the lane; exclusive tools wait for earlier reads and block later arrivals.
export class TeamToolLane {
  private tail: Promise<void> = Promise.resolve();
  private readers: Set<Promise<void>> = new Set<Promise<void>>();
  execute(tools: AgentTools, call: ToolCall, cancellation: Cancellation, context?: ToolInvocationContext): Promise<string> {
    const mode = tools.definitions().find((tool) => tool.function.name === call.function.name)?.executionMode || 'parallel';
    return this.run(mode, () => tools.execute(call, cancellation, context), cancellation);
  }
  run(mode: ToolExecutionMode, action: () => Promise<string>, cancellation: Cancellation): Promise<string> {
    const ready = mode === 'sequential' ? Promise.all([this.tail, ...Array.from(this.readers)]).then(() => {}) : this.tail;
    const work = ready.then(() => { cancellation.check(); return action(); });
    // Release scheduling barriers on failure; the original work still rejects to its caller.
    const settled = work.then(() => {}, () => {});
    if (mode === 'sequential') { this.tail = settled; this.readers.clear(); }
    else { this.readers.add(settled); settled.then(() => { this.readers.delete(settled); }); }
    return work;
  }
}
export class TeamTools implements AgentTools {
  private inner: AgentTools; private lane: TeamToolLane;
  constructor(inner: AgentTools, lane: TeamToolLane) { this.inner = inner; this.lane = lane; }
  definitions(): ToolDefinition[] { return this.inner.definitions(); }
  execute(call: ToolCall, cancellation: Cancellation, context?: ToolInvocationContext): Promise<string> { return this.lane.execute(this.inner, call, cancellation, context); }
}
