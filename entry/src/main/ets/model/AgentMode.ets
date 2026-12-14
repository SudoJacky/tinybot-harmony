import { t } from './I18n';
import { BASIC_FILE_TOOLS, OPTIONAL_TOOL_NAMES, MANAGED_TOOL_NAMES, TOOL_CAPABILITIES } from './ToolGroups';
import { isConfigurationName } from './ConfigurationValue';

export type AgentMode = 'full' | 'custom';
export const AGENT_MODES: AgentMode[] = ['full', 'custom'];
// Tools that no longer exist but may still appear in saved selections.
const RETIRED_TEAM_TOOLS: string[] = ['team_recruit', 'team_wait', 'team_inspect', 'team_read_result', 'team_control', 'team_resume',
  'team_complete_task', 'team_list_messages', 'team_read_message'];
const MERGED_TOOLS: Record<string, string> = {
  'list_life_boards': 'query_life_board', 'get_life_board': 'query_life_board',
  'list_life_panels': 'query_life_panel', 'get_life_panel': 'query_life_panel',
  'mcp_list_tools': 'mcp_discover', 'mcp_search_tools': 'mcp_discover',
  'team_task_list': 'team_task_query', 'team_task_get': 'team_task_query', 'subagent_fork': 'subagent'
};
function currentTool(name: string): string {
  return typeof MERGED_TOOLS[name] === 'string' ? MERGED_TOOLS[name] : name;
}
export const REMOVED_TOOL_NAMES: string[] = ['generate_image', 'read_tool_result', 'publish_data_view', 'run_job', 'list_mini_apps', 'publish_mini_app']
  .concat(RETIRED_TEAM_TOOLS, Object.keys(MERGED_TOOLS));
export interface ToolSelection { agentMode?: string; disabledTools?: string[]; }

export function validateAgentMode(mode: string): void {
  if (!AGENT_MODES.includes(mode as AgentMode)) { throw new Error(t('Agent 模式无效。')); }
}

export function knownDisabledTool(name: string): boolean {
  return OPTIONAL_TOOL_NAMES.concat(MANAGED_TOOL_NAMES, REMOVED_TOOL_NAMES).includes(name);
}
export function validateToolSelection(selection: ToolSelection, stored: boolean = false): void {
  if (selection.agentMode !== undefined) {
    if (!isConfigurationName(selection.agentMode)) { throw new Error(t('Agent 模式无效。')); }
    if (!stored) { validateAgentMode(selection.agentMode); }
  }
  const disabled = selection.disabledTools;
  if (disabled === undefined) { return; }
  // Accept removed tools in old saves; normalize their selections before use.
  if (!Array.isArray(disabled) || disabled.length > 256 || new Set(disabled).size !== disabled.length ||
    disabled.some((name) => !isConfigurationName(name) || BASIC_FILE_TOOLS.includes(name) || (!stored && !knownDisabledTool(name)))) {
    throw new Error(t('自定义工具设置无效。'));
  }
}

export function toolEnabled(name: string, selection: ToolSelection): boolean {
  // A newer permission mode cannot authorize any tool in an older runtime.
  if (selection.agentMode !== undefined && !AGENT_MODES.includes(selection.agentMode as AgentMode)) { return false; }
  if (BASIC_FILE_TOOLS.includes(name) || MANAGED_TOOL_NAMES.includes(name) || selection.agentMode !== 'custom') { return true; }
  const capability = TOOL_CAPABILITIES.find((item) => item.tools.includes(name));
  const tools = capability ? capability.tools : [name];
  return !selection.disabledTools?.some((tool) => tools.includes(currentTool(tool)));
}

// Preserve denials within selectable capabilities; discard obsolete memory/Skills overrides.
export function normalizeDisabledTools(names: string[]): string[] {
  // The retired chart tool shared the preview switch; retain that denial on upgrade.
  const migrated = names.map(currentTool).concat(names.includes('publish_data_view') ? ['publish_preview'] : [],
    names.includes('run_job') ? ['execute_code'] : [],
    names.some((name) => RETIRED_TEAM_TOOLS.includes(name)) ? ['team_task_query'] : []);
  return names.filter((name) => !knownDisabledTool(name)).concat(TOOL_CAPABILITIES.filter((capability) => capability.tools.some((name) => migrated.includes(name)))
    .flatMap((capability) => capability.tools));
}

export function agentModeName(mode: string): string {
  return mode === 'custom' ? t('自定义') : mode === 'full' ? t('全部') : t('当前版本不支持');
}
