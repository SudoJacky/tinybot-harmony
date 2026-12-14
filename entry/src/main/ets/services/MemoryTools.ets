import { ToolFailure, parseToolArguments } from '../model/ToolFailure';
import { ToolCall, ToolDefinition } from '../model/Agent';
import { MemoryOperation, parseMemoryOperations } from '../model/MemoryMaintenance';
import { AgentTools } from './AgentLoop';
import { Cancellation } from './Cancellation';

interface MemoryArguments { operations: MemoryOperation[]; }

export class MemoryTools implements AgentTools {
  private apply: (operations: MemoryOperation[], cancellation: Cancellation) => Promise<string>;
  constructor(apply: (operations: MemoryOperation[], cancellation: Cancellation) => Promise<string>) { this.apply = apply; }
  definitions(): ToolDefinition[] {
    return [{ type: 'function', executionMode: 'sequential',
      promptGuidelines: ['根据本轮用户消息主动判断记忆变更。只保存用户明确表达且长期有用的事实或偏好，替代旧事实时更新。仅在用户要求忘记或明确失效且无替代时删除。勿存推测、临时进度、密码或密钥。无可靠变更不调用，拒绝后不重复提议。'],
      function: { name: 'memory', description: '当轮读写本地长期记忆；operations 是 JSON 数组，最多5项。' +
        'add:{action:"add",scope:"global|project|thread",content:"事实"}；update:{action:"update",id:"记忆ID",content:"完整新事实"}；' +
        'remove:{action:"remove",id:"记忆ID"}。更新和删除仅允许 automatic:true 的记忆；不修改手动记忆。' +
        '有项目时项目约定用 project，仅限本对话用 thread，跨对话稳定偏好用 global。每条最多500字符，库最多100条/16000字符。' +
        '重复不要新增。一次批量修改按最终容量校验，失败不写入。' +
        'operations:[] 可查看最新记忆及容量，更新或删除前先查看最新条目，使用返回的 ID。',
      parameters: { type: 'object', properties: { 'operations': { type: 'array', description: '记忆操作数组；[] 读取当前记忆。', maxItems: 5,
        items: { type: 'object', description: '一项记忆操作；add 需要 scope/content，update 需要 id/content，remove 需要 id。',
          properties: { 'action': { type: 'string', description: '操作', enum: ['add', 'update', 'remove'] },
            'scope': { type: 'string', description: '新增记忆的作用域', enum: ['global', 'project', 'thread'] },
            'id': { type: 'string', description: '已有记忆 ID' },
            'content': { type: 'string', description: '完整事实', minLength: 1, maxLength: 500 } },
          required: ['action'], additionalProperties: false } } },
        required: ['operations'], additionalProperties: false } } }];
  }
  async execute(call: ToolCall, cancellation: Cancellation): Promise<string> {
    cancellation.check();
    const args = parseToolArguments(call.function.arguments) as MemoryArguments;
    if (!args || !Array.isArray(args.operations)) { throw new ToolFailure('INVALID_ARGUMENTS', 'Memory requires an operations array.', 'fix_arguments'); }
    return this.apply(parseMemoryOperations(JSON.stringify(args.operations)), cancellation);
  }
}
