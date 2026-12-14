import { ToolCall, ToolDefinition } from '../model/Agent';
import { t } from '../model/I18n';
import { parseToolArguments, ToolFailure } from '../model/ToolFailure';
import { searchUserGuide } from '../model/UserGuideSearch';
import { AgentTools } from './AgentLoop';
import { Cancellation } from './Cancellation';

interface GuideQuery { query?: string; }

export class UserGuideTools implements AgentTools {
  definitions(): ToolDefinition[] {
    const search: ToolDefinition = { type: 'function',
      promptGuidelines: ['询问 Tinybot 用法或报错时先用中文关键词调用 search_user_guide，无需先读 Skill。按命中内容回答，相关入口用 [入口名称](原样的 url) 引用 links，无链接则说明手动路径。'],
      function: { name: 'search_user_guide', description: '按小节搜索随当前 Tinybot 提供的使用手册，返回最多 3 段原文、标题、路径和可用的应用内入口 links。仅搜索本地产品文档。',
        parameters: { type: 'object', properties: {
          'query': { type: 'string', minLength: 1, maxLength: 160, description: '用户想完成的操作或界面关键词，例如「导入 DeepSeek 会话」。' }
        }, required: ['query'], additionalProperties: false } } };
    return [search];
  }

  async execute(call: ToolCall, cancellation: Cancellation): Promise<string> {
    cancellation.check();
    if (call.function.name !== 'search_user_guide') {
      throw new ToolFailure('TOOL_UNAVAILABLE', call.function.name, 'check_available_tools');
    }
    const args = parseToolArguments(call.function.arguments) as GuideQuery;
    if (!args || typeof args.query !== 'string' || !args.query.trim() || args.query.length > 160 || Object.keys(args).length !== 1) {
      throw new ToolFailure('INVALID_ARGUMENTS', t('请输入 1 至 160 个字符的手册搜索词。'), 'fix_arguments');
    }
    return JSON.stringify({ matches: searchUserGuide(args.query) });
  }
}
