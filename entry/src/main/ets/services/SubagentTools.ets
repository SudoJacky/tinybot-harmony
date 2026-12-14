import { ToolCall, ToolDefinition, ToolProperty } from '../model/Agent';
import { SharedTaskChange, SubagentMode } from '../model/Subagent';
import { parseToolArguments, ToolFailure } from '../model/ToolFailure';
import { AgentTools } from './AgentLoop';
import { Cancellation } from './Cancellation';

export const SUBAGENT_GUIDE: string =
  '可委派独立任务。subagent 默认新建会话，mode=fork 继承已完成的轮次。按注册名联系成员，用 wait_agent 等待回复。协调共享文件写入。';

export const SHARED_TASK_GUIDE: string =
  '多人分工、有依赖或跨轮跟踪时使用共享任务板。先查已有任务，认领就绪项，验证后标记完成。只更新自己负责的任务，必要时发消息通知成员。';

export interface SubagentArgs extends SharedTaskChange {
  mode?: SubagentMode;
  name?: string;
  prompt?: string;
  agent?: string;
  message?: string;
  timeout_ms?: number;
  task_id?: string;
}

export interface SubagentOperations {
  spawn: (mode: SubagentMode, args: SubagentArgs, signal: Cancellation) => Promise<string>;
  list: () => string;
  send: (args: SubagentArgs, signal: Cancellation) => Promise<string>;
  interrupt: (args: SubagentArgs) => string;
  wait: (args: SubagentArgs, signal: Cancellation) => Promise<string>;
  tasks: (tool: string, args: SubagentArgs, signal: Cancellation) => Promise<string>;
}

function property(description: string): ToolProperty { return { type: 'string', description }; }
function strings(description: string): ToolProperty { return { type: 'array', description, items: { type: 'string' } }; }
function tool(name: string, description: string, properties: Record<string, ToolProperty> = {}, required: string[] = [],
  parallel: boolean = false): ToolDefinition {
  return { type: 'function', executionMode: parallel ? 'parallel' : 'sequential',
    function: { name, description, parameters: { type: 'object', properties, required, additionalProperties: false } } };
}

export function subagentDefinitions(): ToolDefinition[] {
  const args: Record<string, ToolProperty> = {
    'mode': { type: 'string', enum: ['spawn', 'fork'], description: 'Default spawn starts fresh. Fork inherits completed turns.' },
    'name': property('Optional unique lowercase name within your children'), 'prompt': property('Task and stopping conditions') };
  const recipient: Record<string, ToolProperty> = { 'agent': property('Member name from list_agents'), 'message': property('Message to deliver') };
  const descendant: Record<string, ToolProperty> = { 'agent': property('Descendant name') };
  const timeout: Record<string, ToolProperty> = {
    'timeout_ms': { type: 'integer', description: 'Wait duration in milliseconds, default 30000', minimum: 10000, maximum: 3600000 }
  };
  const catalog: ToolDefinition[] = [
    tool('subagent', 'Start a background subagent and return its name.', args, ['prompt'])
  ];
  catalog.push(
    tool('list_agents', 'List the members, active status, and capacity of your subagent tree.', {}, [], true),
    tool('send_message', 'Send a message to a member of your tree and start a turn if the recipient is idle.',
      recipient, ['agent', 'message']),
    tool('interrupt_agent', 'Stop the current turn of a descendant.', descendant, ['agent']),
    tool('wait_agent', 'Wait for the next inbox message or a completion notice. Task board edits do not wake it.', timeout));
  const fields: Record<string, ToolProperty> = { 'title': property('Task title'), 'details': property('Work, evidence, and completion criteria'),
    'dependencies': strings('IDs of prerequisite tasks'), 'writeScopes': strings('Advisory relative file or directory paths') };
  const id: Record<string, ToolProperty> = { 'task_id': property('Task ID') };
  const update: Record<string, ToolProperty> = {
    'title': fields.title, 'details': fields.details, 'dependencies': fields.dependencies, 'writeScopes': fields.writeScopes,
    'task_id': id.task_id, 'revision': { type: 'integer', description: 'Last read revision', minimum: 1 },
    'action': { type: 'string', enum: ['claim', 'complete', 'release', 'reopen', 'assign', 'edit', 'delete'] },
    'owner': property('Member name for assign; omit to clear the assignment')
  };
  catalog.push(tool('team_task_create', 'Add a task to the shared task board.', fields, ['title']),
    tool('team_task_query', 'List shared tasks and revisions, or read one by task_id.', id, [], true),
    tool('team_task_update', 'Update a task by current revision. Claim ready work before completing it.', update, ['task_id', 'revision', 'action']));
  return catalog;
}

export class SubagentTools implements AgentTools {
  private readonly operations: SubagentOperations;
  constructor(operations: SubagentOperations) { this.operations = operations; }
  definitions(): ToolDefinition[] { return subagentDefinitions(); }

  async execute(call: ToolCall, signal: Cancellation): Promise<string> {
    signal.check();
    const name = call.function.name;
    if (!this.definitions().some((tool) => tool.function.name === name)) {
      throw new ToolFailure('TOOL_UNAVAILABLE', 'This agent tool is unavailable.', 'check_available_tools');
    }
    const args = parseToolArguments(call.function.arguments) as SubagentArgs;
    switch (name) {
      case 'subagent':
        if (args.mode !== undefined && args.mode !== 'spawn' && args.mode !== 'fork') {
          throw new ToolFailure('INVALID_ARGUMENTS', 'Use spawn or fork.', 'fix_arguments');
        }
        return this.operations.spawn(args.mode || 'spawn', args, signal);
      case 'team_task_query':
        if (Object.keys(args).some((key) => key !== 'task_id') || args.task_id !== undefined &&
          (typeof args.task_id !== 'string' || !args.task_id.trim())) {
          throw new ToolFailure('INVALID_ARGUMENTS', 'Omit task_id or provide a task ID.', 'fix_arguments');
        }
        return this.operations.tasks(name, args, signal);
      case 'list_agents': return this.operations.list();
      case 'send_message': return this.operations.send(args, signal);
      case 'interrupt_agent': return this.operations.interrupt(args);
      case 'wait_agent': return this.operations.wait(args, signal);
      default: return this.operations.tasks(name, args, signal);
    }
  }
}
