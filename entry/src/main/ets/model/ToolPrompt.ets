import { ToolDefinition } from './Agent';
import { PromptSection } from './ContextProjection';

// Contributions follow the executable catalog after permission/role filtering.
export function toolPromptSections(tools: ToolDefinition[]): PromptSection[] {
  if (!tools.length) { return []; }
  const guidelines = new Set<string>();
  guidelines.add('核对工具回执。failed/cancelled 表示未完全成功，partial 表示结果不完整。检查 code、recovery、notices 和子调用，按游标续读，勿为找回结果重做成功的写入。');
  for (const tool of tools) {
    for (const rule of tool.promptGuidelines || []) {
      if (rule.trim()) { guidelines.add(rule.trim()); }
    }
  }
  return [{ name: 'tool_guidelines', content: Array.from(guidelines).map((rule) => '- ' + rule).join('\n') }];
}
