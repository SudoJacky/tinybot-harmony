import { ToolFailure, ToolResultError, parseToolArguments } from '../model/ToolFailure';
import { ToolCall, ToolDefinition, ToolExecution, validateToolCalls, toolError } from '../model/Agent';
import { AgentTools, ToolInvocationContext } from './AgentLoop';
import { Cancellation } from './Cancellation';

export interface OrchestrationExecutor {
  execute(source: string, catalog: string, invoke: (name: string, argumentsJson: string) => Promise<string>,
    cancellation: Cancellation): Promise<string>;
}
interface CodeArguments { code: string; }
interface ChildReference { callId: string; tool: string; status: string; }
interface ChildIssue { callId: string; tool: string; status: string; receipt: Object; }
interface ChildFailure { code?: string; recovery?: string; conclusion?: Object; }
interface ExecutionStatus { status: string; calls?: ChildReference[]; issues?: ChildIssue[]; }
interface CatalogEntry { name: string; description: string; parameters: Object; }
const NESTED_TOOLS: string[] = ['find_files', 'list_files', 'read_file', 'read_attachment', 'search_file_content',
  'write_file', 'edit_file', 'read_web', 'search_web', 'read_reference', 'read_skill', 'mcp_list_tools', 'mcp_search_tools', 'mcp_call',
  'execute_code', 'publish_preview', 'present_files'];

// Wrap the final policy-filtered catalog, outside any TeamToolLane. Only children enter that lane.
export class OrchestrationTools implements AgentTools {
  private inner: AgentTools;
  private executor: OrchestrationExecutor;
  constructor(inner: AgentTools, executor: OrchestrationExecutor) { this.inner = inner; this.executor = executor; }
  private nested(): ToolDefinition[] { return this.inner.definitions().filter((tool) => NESTED_TOOLS.includes(tool.function.name)); }
  definitions(): ToolDefinition[] {
    return this.inner.definitions().concat([{ type: 'function', executionMode: 'sequential', function: {
      name: 'orchestrate',
      description: 'Compose tools in an async JS function body. Use await tools.NAME(args). ALL_TOOLS lists callable schemas. ' +
        'Parallelize independent reads. Await all calls, report partial failures and return compact JSON with paths and preview references. ' +
        'For as_settled, stream_settled and examples read the orchestration Skill if available. ' +
        'No direct network, filesystem, modules, timers or nested orchestration. Approvals still apply. ' +
        'Limits: 32 calls, 4 active host tools, 2 seconds script computation, 120 seconds elapsed, 32 MiB JS memory. No separate code, argument or result size caps. ' +
        'Child receipts persist even on failure. ' +
        'Use direct calls for simple one-step work and Team/user-interaction tools. Available nested tools: ' +
        this.nested().map((tool) => tool.function.name).join(', '),
      parameters: { type: 'object', properties: { 'code': { type: 'string',
        description: 'Async function body. Example: const r = await tools.read_file({path:"data.json"}); return JSON.parse(r.content).length;' }
      }, required: ['code'], additionalProperties: false }
    } }]);
  }
  beforeFinish(cancellation: Cancellation): Promise<string | undefined> {
    return this.inner.beforeFinish ? this.inner.beforeFinish(cancellation) : Promise.resolve(undefined);
  }
  async execute(call: ToolCall, cancellation: Cancellation, context?: ToolInvocationContext): Promise<string> {
    if (call.function.name !== 'orchestrate') { return this.inner.execute(call, cancellation, context); }
    cancellation.check();
    const args = parseToolArguments(call.function.arguments) as CodeArguments;
    if (!args || Array.isArray(args) || typeof args.code !== 'string' || !args.code.trim() || Object.keys(args).some((key) => key !== 'code')) {
      throw new ToolFailure('INVALID_ARGUMENTS', 'Expected an object containing only a non-empty code string', 'fix_arguments');
    }
    if (!context) { throw new Error('Orchestration requires a durable tool invocation context'); }
    const invocation = context;
    const catalog = this.nested();
    const signal = new Cancellation();
    const unsubscribe = cancellation.onCancel(() => signal.cancel());
    const children: ToolExecution[] = []; invocation.execution.children = children;
    let fatal: Error | undefined = undefined;
    let tail: Promise<void> = Promise.resolve();
    const readers: Promise<void>[] = [];
    const admitted: Promise<void>[] = [];
    // Four lanes bound concurrent host work; serial operations form a barrier across them.
    const slots: Promise<void>[] = [Promise.resolve(), Promise.resolve(), Promise.resolve(), Promise.resolve()];
    let slot = 0;
    const invoke = (name: string, argumentsJson: string): Promise<string> => {
      signal.check();
      const definition = catalog.find((tool) => tool.function.name === name);
      if (!definition || !this.nested().some((tool) => tool.function.name === name)) { throw new ToolFailure('TOOL_UNAVAILABLE', 'Tool unavailable: ' + name, 'check_available_tools'); }
      if (children.length >= 32) { throw new ToolFailure('LIMIT_EXCEEDED', 'Orchestration exceeded 32 tool calls', 'reduce_input'); }
      const child: ToolExecution = { call: { id: call.id.slice(0, 115) + '_child_' + (children.length + 1),
        type: 'function', function: { name: name, arguments: argumentsJson } }, status: 'pending', output: '' };
      validateToolCalls([child.call]); children.push(child);
      const serial = definition.executionMode === 'sequential';
      const index = slot++ % slots.length;
      const ready = serial ? Promise.all([tail, ...readers]).then(() => {}) : Promise.all([tail, slots[index]]).then(() => {});
      const work = ready.then(async (): Promise<string> => {
        signal.check();
        try { await invocation.executeChild(child, this.inner, signal); }
        catch (error) { fatal = error as Error; signal.cancel(); throw error as Error; }
        if (child.status !== 'complete') {
          const failure = JSON.parse(child.output) as ChildFailure;
          throw new ToolResultError(child.output, failure.code || 'EXECUTION_FAILED', failure.recovery || 'inspect_result_before_retry');
        }
        return child.output;
      });
      const settled = work.then(() => {}, () => {}); admitted.push(settled);
      if (serial) { tail = settled; readers.length = 0; }
      else { slots[index] = settled; readers.push(settled); }
      return work;
    };
    let result = '';
    try {
      result = await this.executor.execute(args.code,
        JSON.stringify(catalog.map((tool): CatalogEntry => ({ name: tool.function.name,
          description: tool.function.description, parameters: tool.function.parameters }))), invoke, signal);
    } finally {
      signal.cancel();
      await Promise.all(admitted);
      unsubscribe();
      for (const child of children) {
        if (child.status === 'pending') { child.status = 'cancelled'; child.output = toolError(new ToolFailure('NOT_EXECUTED', 'Orchestration ended before this call started', 'none')); }
      }
      if (fatal) { throw fatal as Error; }
    }
    cancellation.check();
    const status = JSON.parse(result) as ExecutionStatus;
    status.calls = children.map((child): ChildReference => ({ callId: child.call.id, tool: child.call.function.name, status: child.status }));
    status.issues = [];
    for (const child of children) {
      let receipt: Object;
      try { receipt = JSON.parse(child.output) as Object; } catch (_) { receipt = child.output; }
      if (child.status !== 'complete' || (receipt as ChildFailure)?.conclusion) {
        status.issues.push({ callId: child.call.id, tool: child.call.function.name, status: child.status, receipt: receipt });
      }
    }
    const output = JSON.stringify(status);
    if (status.status !== 'ok') { throw new ToolResultError(output, status.status === 'timeout' ? 'TIMEOUT' : 'EXECUTION_FAILED', 'inspect_children_before_retry'); }
    return output;
  }
}
