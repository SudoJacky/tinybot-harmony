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
      function: { name: 'search_user_guide', description: 'Tinybot 用法或报错优先查本地手册，无需先读 Skill。返回最多 3 段原文、标题、路径及入口 links。按原文回答，用 [入口名称](原始 URL) 引用相关入口，缺失时说明操作路径。',
        parameters: { type: 'object', properties: {
          'query': { type: 'string', minLength: 1, maxLength: 160, description: '中文操作或界面关键词，例如「导入 DeepSeek 会话」。' }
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
