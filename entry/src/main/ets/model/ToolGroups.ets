// Shared inventory for custom selection and existing read-only permissions.
export interface ToolGroup { id: string; readOnly: boolean; tools: string[]; }
export const BASIC_FILE_TOOLS: string[] = ['list_files', 'find_files', 'read_file', 'search_file_content', 'write_file', 'edit_file'];
export const TOOL_GROUPS: ToolGroup[] = [
  { id: 'user-guide', readOnly: true, tools: ['search_user_guide'] },
  { id: 'workspace-read', readOnly: true, tools: ['list_files', 'find_files', 'read_file', 'search_file_content'] },
  { id: 'workspace-write', readOnly: false, tools: ['write_file', 'edit_file'] },
  { id: 'context-read', readOnly: true, tools: ['read_attachment', 'read_reference', 'view_image', 'session_search'] },
  { id: 'web', readOnly: true, tools: ['read_web', 'search_web'] },
  { id: 'mail', readOnly: true, tools: ['list_mail_accounts', 'search_mail', 'read_mail'] },
  { id: 'ima', readOnly: true, tools: ['list_ima_knowledge_bases', 'browse_ima_knowledge', 'search_ima_knowledge',
    'get_ima_knowledge_base_details', 'list_ima_writable_knowledge_bases', 'check_ima_duplicate_files', 'read_ima_knowledge'] },
  { id: 'ima-write', readOnly: false, tools: ['download_ima_knowledge', 'upload_ima_file', 'import_ima_links', 'add_ima_reference'] },
  { id: 'browser', readOnly: true, tools: ['browser_open', 'browser_snapshot', 'browser_action', 'browser_capture', 'browser_wait', 'browser_handoff', 'browser_close'] },
  { id: 'calculation', readOnly: true, tools: ['execute_code'] },
  { id: 'linux', readOnly: false, tools: ['run_linux'] },
  { id: 'orchestration', readOnly: true, tools: ['orchestrate'] },
  { id: 'interaction', readOnly: true, tools: ['request_user_input', 'update_plan'] },
  { id: 'delivery', readOnly: true, tools: ['publish_preview', 'present_files'] },
  { id: 'image-generation', readOnly: false, tools: ['image_gen'] },
  { id: 'life-panel-read', readOnly: true, tools: ['get_life_panel_catalog', 'list_life_panels', 'get_life_panel', 'list_life_boards', 'get_life_board'] },
  { id: 'life-panel-write', readOnly: false, tools: ['publish_life_panel', 'validate_life_panel', 'manage_life_board', 'manage_life_panel_task'] },
  { id: 'skill-read', readOnly: true, tools: ['read_skill', 'list_skills'] },
  { id: 'mcp-discovery', readOnly: true, tools: ['mcp_search_tools', 'mcp_list_tools'] },
  { id: 'mcp-execution', readOnly: false, tools: ['mcp_call'] },
  { id: 'extension-management', readOnly: false, tools: ['skill_manage', 'mcp_manage'] },
  { id: 'memory', readOnly: false, tools: ['memory'] },
  { id: 'subagents', readOnly: true, tools: ['subagent', 'subagent_fork', 'list_agents', 'send_message', 'interrupt_agent', 'wait_agent'] },
  { id: 'shared-tasks', readOnly: true, tools: ['team_task_create', 'team_task_list', 'team_task_get', 'team_task_update'] }
];
// App help and assistant-managed tools are independent of conversation switches.
export const MANAGED_TOOL_NAMES: string[] = ['search_user_guide', 'memory', 'read_skill', 'list_skills', 'skill_manage']
  .concat(groupTools(['subagents']));

// User-facing capabilities are independent of the read-only permission groups above.
export interface ToolCapability { id: string; section: string; tools: string[]; }
function groupTools(ids: string[]): string[] {
  return TOOL_GROUPS.filter((group) => ids.includes(group.id)).flatMap((group) => group.tools);
}
export const TOOL_CAPABILITIES: ToolCapability[] = [
  { id: 'context-read', section: 'research', tools: groupTools(['context-read']) },
  { id: 'web', section: 'research', tools: groupTools(['web']) },
  { id: 'mail', section: 'research', tools: groupTools(['mail']) },
  { id: 'ima', section: 'research', tools: groupTools(['ima', 'ima-write']) },
  { id: 'browser', section: 'research', tools: groupTools(['browser']) },
  { id: 'calculation', section: 'execution', tools: groupTools(['calculation', 'linux']) },
  { id: 'orchestration', section: 'execution', tools: groupTools(['orchestration']) },
  { id: 'user-input', section: 'execution', tools: ['request_user_input'] },
  { id: 'plan', section: 'execution', tools: ['update_plan'] },
  { id: 'team', section: 'execution', tools: groupTools(['shared-tasks']) },
  { id: 'preview', section: 'delivery', tools: ['publish_preview', 'get_life_panel_catalog', 'list_life_panels', 'get_life_panel', 'publish_life_panel', 'validate_life_panel', 'list_life_boards', 'get_life_board', 'manage_life_board', 'manage_life_panel_task'] },
  { id: 'file-delivery', section: 'delivery', tools: ['present_files'] },
  { id: 'image-generation', section: 'delivery', tools: groupTools(['image-generation']) },
  { id: 'mcp', section: 'extensions', tools: groupTools(['mcp-discovery', 'mcp-execution']) },
  { id: 'mcp-manage', section: 'extensions', tools: ['mcp_manage'] }
];
export const OPTIONAL_TOOL_NAMES: string[] = TOOL_CAPABILITIES.flatMap((capability) => capability.tools);

export const READ_ONLY_BROWSER_ACTIONS: string[] = ['scroll', 'back', 'forward', 'reload'];
