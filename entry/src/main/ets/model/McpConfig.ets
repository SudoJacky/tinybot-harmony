import { t } from './I18n';
import { mcpHttps } from './Productivity';

export const MCP_MASK: string = '••••••••';
export interface McpPair { key: string; value: string; }
export interface McpDraft {
  name: string;
  type: string;
  enabled?: boolean;
  url: string;
  auth: string;
  token: string;
  headers: McpPair[];
  command: string;
  args: string[];
  env: McpPair[];
  envPassthrough: string[];
  cwd: string;
}
export interface McpEdit { id?: string; draft: McpDraft; }
export interface McpLaunch {
  command: string;
  args: string[];
  env: Record<string, string>;
  envPassthrough: string[];
  cwd: string;
}

export function blankMcp(): McpDraft {
  return { name: '', type: 'http', url: '', auth: 'none', token: '', headers: [],
    command: '', args: [], env: [], envPassthrough: [], cwd: '' };
}

const MANAGED_HEADERS: string[] = ['host', 'connection', 'content-length', 'transfer-encoding', 'te', 'trailer',
  'upgrade', 'proxy-authorization', 'proxy-connection', 'accept', 'content-type', 'mcp-session-id', 'mcp-protocol-version'];
const SECRET_KEY: string = 'Authorization';

function checkKey(key: string, header: boolean): void {
  if (key === '__proto__' || (header ? !/^[!#$%&'*+.^_|~0-9A-Za-z-]+$/.test(key) : !/^[a-zA-Z_]\w*$/.test(key))) {
    throw new Error(header ? t('请填写有效的请求头名称。') : t('请填写有效的环境变量名。'));
  }
  if (header && MANAGED_HEADERS.includes(key.toLowerCase())) { throw new Error(t('请求头 {0} 由 Tinybot 管理。', [key])); }
  if (!header && key === 'TINYBOT_ARGS') { throw new Error(t('TINYBOT_ARGS 由沙盒管理。')); }
}

export function mcpValues(pairs: McpPair[], header: boolean): Record<string, string> {
  const output: Record<string, string> = {};
  const used: Set<string> = new Set();
  for (const pair of pairs) {
    const key = pair.key.trim();
    if (!key && !pair.value) { continue; }
    checkKey(key, header);
    const normalized = header ? key.toLowerCase() : key;
    if (used.has(normalized)) { throw new Error(t('名称重复，请检查 {0}。', [key])); }
    if (pair.value.includes('\0') || (header && /[\x01-\x08\x0a-\x1f\x7f]/.test(pair.value))) {
      throw new Error(t('请检查 {0} 的值，不能包含控制字符。', [key]));
    }
    used.add(normalized);
    output[key] = pair.value;
  }
  return output;
}

export function mcpHeaders(draft: McpDraft): Record<string, string> {
  const all = draft.headers.slice();
  if (draft.auth === 'bearer') {
    if (/[\r\n\0]/.test(draft.token)) { throw new Error(t('请检查访问令牌，不能包含换行符。')); }
    all.push({ key: SECRET_KEY, value: 'Bearer ' + draft.token.trim() });
  }
  return mcpValues(all, true);
}

export function mcpLaunch(draft: McpDraft): McpLaunch {
  const env = mcpValues(draft.env, false);
  const passthrough = draft.envPassthrough.map((name) => name.trim()).filter((name) => !!name);
  const used = new Set<string>(Object.keys(env));
  for (const key of passthrough) {
    checkKey(key, false);
    if (used.has(key)) { throw new Error(t('名称重复，请检查 {0}。', [key])); }
    used.add(key);
  }
  return { command: draft.command.trim(), args: draft.args.slice(), env: env, envPassthrough: passthrough, cwd: draft.cwd.trim() };
}

export function checkMcpDraft(draft: McpDraft): void {
  if (!draft.name.trim() || draft.name.trim().length > 40 || /[\r\n\0]/.test(draft.name) || draft.name.trim() === '__proto__') {
    throw new Error(t('请填写 1–40 个字符的服务名称。'));
  }
  if (draft.type === 'stdio') {
    const config = mcpLaunch(draft);
    if (!config.command || /[\r\n\0]/.test(config.command)) { throw new Error(t('请填写 Linux 沙盒中的启动命令。')); }
    if (config.args.includes(MCP_MASK)) { throw new Error(t('请补填模板中隐藏的启动参数。')); }
    if (config.args.some((item) => item.includes('\0')) || /[\r\n\0]/.test(config.cwd)) {
      throw new Error(t('请检查启动参数和工作目录。'));
    }
    return;
  }
  const url = draft.url.trim();
  const endpoint = /^https:\/\/(?:\[[\da-fA-F:.]+\]|[^:/?#\[\]]+)(?::(\d+))?(?:[/?]|$)/.exec(url);
  if (draft.type !== 'http' || !mcpHttps(url) || /[\x00-\x1f\x7f]/.test(url) || !endpoint ||
    (endpoint[1] !== undefined && (Number(endpoint[1]) < 1 || Number(endpoint[1]) > 65535))) {
    throw new Error(t('请填写完整的 HTTPS 地址，不含账号或片段。'));
  }
  if (draft.auth === 'bearer' && !draft.token.trim()) { throw new Error(t('请填写访问令牌。')); }
  if (draft.auth === 'oauth' && draft.headers.length) { throw new Error(t('OAuth 登录不能与自定义请求头同时使用。')); }
  mcpHeaders(draft);
}

function asMap(value: Object): Record<string, Object> {
  if (!value || typeof value !== 'object' || Array.isArray(value)) { throw new Error(t('MCP 配置应为 JSON 对象。')); }
  return value as Record<string, Object>;
}
function readText(row: Record<string, Object>, key: string): string {
  const value = row[key];
  if (value === undefined) { return ''; }
  if (typeof value !== 'string') { throw new Error(t('{0} 应为字符串。', [key])); }
  return value as string;
}
function readStrings(row: Record<string, Object>, key: string): string[] {
  const value = row[key];
  if (value === undefined) { return []; }
  if (!Array.isArray(value) || (value as string[]).some((item) => typeof item !== 'string')) {
    throw new Error(t('{0} 应为字符串数组。', [key]));
  }
  return value as string[];
}
export function mcpPairs(value: Object | undefined): McpPair[] {
  if (value === undefined) { return []; }
  const map = asMap(value);
  return Object.keys(map).map((key): McpPair => {
    if (!key.trim()) { throw new Error(t('键名不能为空。')); }
    return { key: key, value: readText(map, key) };
  });
}
function only(row: Record<string, Object>, allowed: string[]): void {
  const key = Object.keys(row).find((name) => !allowed.includes(name));
  if (key !== undefined) { throw new Error(t('不支持字段 {0}，请检查配置。', [key])); }
}
function pick(row: Record<string, Object>, options: string[]): string {
  const keys = options.filter((key) => row[key] !== undefined);
  if (keys.length > 1) { throw new Error(t('以下字段只能保留一个：{0}。', [keys.join(' / ')])); }
  return keys[0] || options[0];
}

export function setMcpHeaders(draft: McpDraft, pairs: McpPair[]): void {
  draft.headers = [];
  for (const pair of pairs) {
    if (pair.key.toLowerCase() === 'authorization' && /^Bearer /i.test(pair.value)) {
      if (draft.auth !== 'none') { throw new Error(t('请只设置一种认证方式。')); }
      draft.auth = 'bearer';
      draft.token = pair.value.slice(7);
    } else { draft.headers.push(pair); }
  }
}

function parseServer(input: Object, name?: string): McpDraft {
  const row = asMap(input);
  const draft = blankMcp();
  draft.name = name === undefined ? readText(row, 'name') : name;
  const keys = ['type', 'transport', 'enabled', 'disabled'];
  if (name === undefined) { keys.push('name'); }
  const state = pick(row, ['enabled', 'disabled']);
  if (row[state] !== undefined) {
    if (typeof row[state] !== 'boolean') { throw new Error(t('enabled 和 disabled 应为布尔值。')); }
    draft.enabled = state === 'enabled' ? row[state] as boolean : !row[state];
  }
  const type = readText(row, pick(row, ['type', 'transport'])).toLowerCase().replace(/[-_]/g, '');
  if (type === 'stdio' || (!type && row['command'] !== undefined)) {
    draft.type = 'stdio';
    const pass = ['envPassthrough', 'env_passthrough', 'env_vars', 'envVars'];
    only(row, keys.concat(['command', 'args', 'cwd', 'env']).concat(pass));
    draft.command = readText(row, 'command');
    draft.args = readStrings(row, 'args');
    draft.env = mcpPairs(row['env']);
    draft.envPassthrough = readStrings(row, pick(row, pass));
    draft.cwd = readText(row, 'cwd');
  } else {
    if (type && !['http', 'https', 'streamablehttp'].includes(type)) {
      throw new Error(t('仅支持 Streamable HTTP 和 STDIO。'));
    }
    only(row, keys.concat(['url', 'serverUrl', 'headers', 'http_headers', 'token', 'bearerToken', 'auth']));
    draft.url = readText(row, pick(row, ['url', 'serverUrl']));
    const token = pick(row, ['token', 'bearerToken']);
    draft.auth = readText(row, 'auth') || (row[token] !== undefined ? 'bearer' : 'none');
    if (!['bearer', 'oauth', 'none'].includes(draft.auth) || (row[token] !== undefined && draft.auth !== 'bearer')) {
      throw new Error(t('请只设置一种认证方式。'));
    }
    draft.token = readText(row, token);
    setMcpHeaders(draft, mcpPairs(row[pick(row, ['headers', 'http_headers'])]));
  }
  return draft;
}

export function parseMcpJson(source: string): McpDraft[] {
  let value: Object;
  const text = source.trim();
  try { value = JSON.parse(text) as Object; }
  catch (error) {
    const position = /position\s+(\d+)/i.exec((error as Error).message);
    if (position) {
      const lines = text.slice(0, Number(position[1])).split('\n');
      throw new Error(t('第 {0} 行、第 {1} 列附近的 JSON 格式有误。', [String(lines.length), String(lines[lines.length - 1].length + 1)]));
    }
    throw new Error(t('JSON 格式有误，请检查引号、逗号和括号。'));
  }
  const document = asMap(value);
  const key = pick(document, ['mcpServers', 'servers']);
  if (document[key] === undefined) { return [parseServer(document)]; }
  only(document, [key, '$schema']);
  const servers = asMap(document[key]);
  const names = Object.keys(servers);
  if (!names.length) { throw new Error(t('请至少添加一个 MCP 服务。')); }
  return names.map((name) => {
    try { return parseServer(servers[name], name); }
    catch (error) { throw new Error(name + ' · ' + (error as Error).message); }
  });
}

interface McpJsonServer {
  name?: string;
  type: string;
  enabled?: boolean;
  url?: string;
  headers?: Record<string, string>;
  auth?: string;
  command?: string;
  args?: string[];
  env?: Record<string, string>;
  envPassthrough?: string[];
  cwd?: string;
}
interface McpJsonFile { mcpServers: Record<string, McpJsonServer>; }

function masked(values: Record<string, string>): Record<string, string> {
  for (const key of Object.keys(values)) {
    values[key] = (key.toLowerCase() === 'authorization' && /^Bearer /i.test(values[key]) ? 'Bearer ' : '') + MCP_MASK;
  }
  return values;
}

// The native JSON editor retains unsaved input. Files never carry credential values or command arguments.
export function mcpJson(drafts: McpDraft[], redact: boolean = false): string {
  const servers: Record<string, McpJsonServer> = {};
  const seen: Set<string> = new Set();
  for (const draft of drafts) {
    const name = draft.name.trim();
    if (name === '__proto__' || seen.has(name)) { throw new Error(t('请使用不同的服务名称。')); }
    seen.add(name);
    const item: McpJsonServer = { type: draft.type, enabled: draft.enabled };
    if (draft.type === 'stdio') {
      const launch = mcpLaunch(draft);
      item.command = launch.command;
      item.args = redact ? launch.args.map(() => MCP_MASK) : launch.args;
      if (Object.keys(launch.env).length) { item.env = redact ? masked(launch.env) : launch.env; }
      if (launch.envPassthrough.length) { item.envPassthrough = launch.envPassthrough; }
      if (launch.cwd) { item.cwd = launch.cwd; }
    } else {
      item.url = redact ? draft.url.split('?')[0] : draft.url;
      const headers = mcpHeaders(draft);
      if (Object.keys(headers).length) { item.headers = redact ? masked(headers) : headers; }
      if (draft.auth === 'oauth') { item.auth = 'oauth'; }
    }
    if (!name && drafts.length === 1) { item.name = ''; return JSON.stringify(item, null, 2); }
    servers[name] = item;
  }
  const document: McpJsonFile = { mcpServers: servers };
  return JSON.stringify(document, null, 2);
}
