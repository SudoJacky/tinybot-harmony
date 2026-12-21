import { t } from '../model/I18n';
import { McpServer, supportedMcpAuth } from '../model/Productivity';
import { blankMcp, checkMcpDraft, McpDraft, McpLaunch, MCP_MASK, mcpHeaders, mcpLaunch, mcpPairs,
  mcpValues, parseMcpJson, setMcpHeaders } from '../model/McpConfig';
import { CredentialVault } from './ProfileSettings';

export interface McpCredential {
  type?: string;
  keep?: boolean;
  secret?: string;
}

export function storedHeaders(secret: string): Record<string, string> {
  let values: Object;
  try { values = JSON.parse(secret) as Object; }
  catch (_) { throw new Error(t('无法读取 MCP 请求头，请重新配置。')); }
  return mcpValues(mcpPairs(values), true);
}

export function storedLaunch(secret: string): McpLaunch {
  const entries = parseMcpJson(secret);
  if (entries.length !== 1 || entries[0].type !== 'stdio') { throw new Error(t('无法读取 STDIO 配置，请重新配置。')); }
  entries[0].name = 'STDIO';
  checkMcpDraft(entries[0]);
  return mcpLaunch(entries[0]);
}

async function savedHeaders(server: McpServer, vault: CredentialVault): Promise<Record<string, string>> {
  if (!server.credentialAlias || server.authType === 'oauth' || server.transport === 'stdio') { return {}; }
  const secret = await vault.read(server.credentialAlias);
  if (server.authType === 'headers') { return storedHeaders(secret); }
  return { 'Authorization': 'Bearer ' + secret };
}

// Never send saved header or environment values back to the form or its JSON buffer.
export async function editableMcp(server: McpServer, vault: CredentialVault): Promise<McpDraft> {
  const draft = blankMcp();
  draft.name = server.name;
  draft.enabled = server.enabled;
  draft.url = server.url;
  if (server.transport === 'stdio') {
    draft.type = 'stdio';
    if (server.credentialAlias) {
      const saved = storedLaunch(await vault.read(server.credentialAlias));
      draft.command = saved.command;
      draft.args = saved.args;
      draft.cwd = saved.cwd;
      draft.envPassthrough = saved.envPassthrough;
      draft.env = mcpPairs(saved.env);
      for (const pair of draft.env) { pair.value = MCP_MASK; }
    }
  } else if (!supportedMcpAuth(server)) {
    throw new Error(t('当前版本不支持此 MCP 认证方式，请重新配置或升级应用。'));
  } else if (server.authType === 'oauth') {
    draft.auth = 'oauth';
  } else if (server.credentialAlias) {
    if (server.authType === 'headers') {
      setMcpHeaders(draft, mcpPairs(await savedHeaders(server, vault)));
      for (const pair of draft.headers) { pair.value = MCP_MASK; }
    } else { draft.auth = 'bearer'; }
    if (draft.auth === 'bearer') { draft.token = MCP_MASK; }
  }
  return draft;
}

function missingSecret(): Error {
  return new Error(t('连接信息已变更或凭据已隐藏，请重新填写隐藏的值。'));
}

async function launchCredential(draft: McpDraft, previous: McpServer | undefined, vault: CredentialVault): Promise<McpCredential> {
  const launch = mcpLaunch(draft);
  const saved = previous?.transport === 'stdio' && previous.credentialAlias ?
    storedLaunch(await vault.read(previous.credentialAlias)) : undefined;
  if (Object.keys(launch.env).some((key) => launch.env[key] === MCP_MASK)) {
    if (!saved) { throw missingSecret(); }
    if (saved.command !== launch.command || saved.cwd !== launch.cwd || JSON.stringify(saved.args) !== JSON.stringify(launch.args) ||
      JSON.stringify(saved.envPassthrough) !== JSON.stringify(launch.envPassthrough)) { throw missingSecret(); }
    for (const key of Object.keys(launch.env)) {
      if (launch.env[key] !== MCP_MASK) { continue; }
      if (!Object.keys(saved.env).includes(key)) { throw missingSecret(); }
      launch.env[key] = saved.env[key];
    }
  }
  const secret = JSON.stringify(launch);
  return saved && secret === JSON.stringify(saved) ? { keep: true } : { secret: secret };
}

export async function mcpCredential(draft: McpDraft, previous: McpServer | undefined, vault: CredentialVault): Promise<McpCredential> {
  checkMcpDraft(draft);
  if (draft.type === 'stdio') { return launchCredential(draft, previous, vault); }
  if (draft.auth === 'oauth') {
    if (previous?.authType !== 'oauth' || !previous.credentialAlias || previous.url !== draft.url.trim()) {
      throw new Error(t('请先保存服务，再从列表中进行 OAuth 登录。'));
    }
    return { type: 'oauth', keep: true };
  }
  const headers = mcpHeaders(draft);
  const keys = Object.keys(headers);
  if (!keys.length) { return {}; }
  const placeholders = keys.filter((key) => headers[key] === MCP_MASK || headers[key] === 'Bearer ' + MCP_MASK);
  if (placeholders.length) {
    if (!previous || previous.url !== draft.url.trim() || !supportedMcpAuth(previous)) { throw missingSecret(); }
    const saved = await savedHeaders(previous, vault);
    for (const key of placeholders) {
      const original = Object.keys(saved).find((name) => name.toLowerCase() === key.toLowerCase());
      if (!original || (headers[key].startsWith('Bearer ') && !/^Bearer /i.test(saved[original]))) { throw missingSecret(); }
      headers[key] = saved[original];
    }
    if (JSON.stringify(headers) === JSON.stringify(saved)) { return { keep: true, type: previous.authType }; }
  }
  if (draft.auth === 'bearer' && keys.length === 1) { return { secret: headers['Authorization'].slice(7) }; }
  return { type: 'headers', secret: JSON.stringify(headers) };
}
