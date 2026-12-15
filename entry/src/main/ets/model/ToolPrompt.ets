import { ToolDefinition } from './Agent';
import { PromptSection } from './ContextProjection';

// Contributions follow the executable catalog after permission/role filtering.
export function toolPromptSections(tools: ToolDefinition[]): PromptSection[] {
  if (!tools.length) { return []; }
  const guidelines = new Set<string>();
  guidelines.add('核对回执和子调用。failed/cancelled 未完全成功，partial 结果不全。查看 code、recovery、notices，按游标续读，勿重复成功的写入。');
  for (const tool of tools) {
    for (const rule of tool.promptGuidelines || []) {
      if (rule.trim()) { guidelines.add(rule.trim()); }
    }
  }
  return [{ name: 'tool_guidelines', content: Array.from(guidelines).map((rule) => '- ' + rule).join('\n') }];
}
