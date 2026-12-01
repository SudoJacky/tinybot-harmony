import { t } from './I18n';
import { AssistantOptions, validateAssistantOptions } from './AssistantOptions';
import { isConfigurationName } from './ConfigurationValue';
import { BrowserAnnotationContent, validBrowserAnnotation } from './BrowserAnnotationContent';
export const MAX_MESSAGE_ATTACHMENTS: number = 10;
export interface Attachment {
  id: string;
  name: string;
  mime: string;
  path: string;
  size: number;
  text?: string;
  browserAnnotation?: BrowserAnnotationContent;
  // Original files are staged until setAttachments binds them to a workspace.
  original?: boolean;
  workspaceId?: string;
}

export interface MemoryEntry {
  automatic?: boolean;
  sourceThreadId?: string;
  sourceMessageId?: string;
  id: string;
  content: string;
  threadId: string;
  updatedAt: number;
}
interface MemoryContextEntry { id: string; content: string; scope: string; automatic: boolean; }

export interface PromptTemplate {
  id: string;
  name: string;
  content: string;
}

export interface McpServer {
  authType?: string;
  id: string;
  name: string;
  url: string;
  enabled: boolean;
  credentialAlias: string;
}

export interface ProductivityData {
  options?: AssistantOptions;
  memories: MemoryEntry[];
  // Retained for existing local data and backups.
  templates: PromptTemplate[];
  servers: McpServer[];
}

export function supportedMcpAuth(server: McpServer): boolean { return server.authType === undefined || server.authType === 'oauth'; }

export function defaultProductivity(): ProductivityData { return { memories: [], servers: [], templates: [] }; }

export function validateAttachments(items: Attachment[]): void {
  if (!Array.isArray(items) || items.length > MAX_MESSAGE_ATTACHMENTS) {
    throw new Error(t('每条消息最多添加 {0} 个附件。', [MAX_MESSAGE_ATTACHMENTS]));
  }
  const ids = new Set<string>();
  for (const item of items) {
    if (!item || !/^[a-zA-Z0-9-]{1,80}$/.test(item.id) || ids.has(item.id) ||
      typeof item.name !== 'string' || item.name.length > 200 || typeof item.path !== 'string' ||
      !validAttachmentStorage(item) || !Number.isSafeInteger(item.size) || item.size < 0 ||
      (item.mime === 'image/jpeg' && item.size > 4 * 1024 * 1024) ||
      (item.browserAnnotation !== undefined && (item.original === true || item.mime !== 'image/jpeg' || !validBrowserAnnotation(item.browserAnnotation))) ||
      (item.text !== undefined && (typeof item.text !== 'string' || item.text.includes('\u0000')))) {
      throw new Error(t("附件记录无效。"));
    }
    ids.add(item.id);
  }
}

function validAttachmentStorage(item: Attachment): boolean {
  if (item.original === true) {
    return item.text === undefined && typeof item.mime === 'string' && item.mime.length > 0 && item.mime.length <= 150 &&
      item.name.length > 0 && !/[\\/:*?"<>|\u0000-\u001f\u007f]/.test(item.name) &&
      !['.', '..'].includes(item.name) && !item.name.startsWith('.tinybot-') &&
      item.path === 'attachments/' + item.id + '/' + item.name &&
      (item.workspaceId === undefined || (typeof item.workspaceId === 'string' && /^[A-Za-z0-9_-]{1,128}$/.test(item.workspaceId)));
  }
  return item.original === undefined && item.workspaceId === undefined &&
    ['image/jpeg', 'text/plain'].includes(item.mime) && item.path === item.id + (item.mime === 'image/jpeg' ? '.jpg' : '.txt');
}

export function validateProductivity(data: ProductivityData): void {
  if (data?.options) { validateAssistantOptions(data.options); }
  if (!data || !Array.isArray(data.memories) || !Array.isArray(data.templates) || !Array.isArray(data.servers) ||
    data.memories.length > 100 || data.templates.length > 100 || data.servers.length > 10) { throw new Error(t("助手资料数量或格式无效。")); }
  const ids = new Set<string>();
  for (const memory of data.memories) {
    if (!memory || typeof memory.id !== 'string' || ids.has('m' + memory.id) || typeof memory.content !== 'string' ||
      !memory.content.trim() || memory.content.length > 2000 || typeof memory.threadId !== 'string' || !Number.isFinite(memory.updatedAt)) {
      throw new Error(t("记忆必须为 1–2000 字符。"));
    }
    if ((memory.automatic !== undefined && typeof memory.automatic !== 'boolean') ||
      (memory.sourceThreadId !== undefined && typeof memory.sourceThreadId !== 'string') ||
      (memory.sourceMessageId !== undefined && typeof memory.sourceMessageId !== 'string')) { throw new Error(t('本地记忆状态损坏，原文件已保留。')); }
    ids.add('m' + memory.id);
  }
  for (const template of data.templates) {
    if (!template || typeof template.id !== 'string' || ids.has('t' + template.id) || typeof template.name !== 'string' ||
      !template.name.trim() || template.name.length > 40 || typeof template.content !== 'string' || !template.content.trim() || template.content.length > 12000) {
      throw new Error(t("模板名称最多 40 字，内容最多 12000 字。"));
    }
    ids.add('t' + template.id);
  }
  for (const server of data.servers) {
    if (server?.authType !== undefined && !isConfigurationName(server.authType)) { throw new Error(t("MCP 认证类型无效。")); }
    if (!server || !/^[a-zA-Z0-9-]{1,80}$/.test(server.id) || ids.has('s' + server.id) ||
      typeof server.name !== 'string' || !server.name.trim() || server.name.length > 40 ||
      typeof server.url !== 'string' || !/^https:\/\/[^\s/?#@\\]+(?:\/[^\s#\\]*)?$/.test(server.url) ||
      typeof server.enabled !== 'boolean' || typeof server.credentialAlias !== 'string') {
      throw new Error(t("MCP 服务需要名称和 HTTPS 地址（不含账号或片段）。"));
    }
    ids.add('s' + server.id);
  }
}

export function memoryContext(data: ProductivityData, threadId: string, visibleIds?: Set<string>): string {
  const memories = data.memories.filter((item) => (!item.threadId || item.threadId === threadId) &&
    (!visibleIds || !item.automatic || item.sourceThreadId !== threadId || !item.sourceMessageId || visibleIds.has(item.sourceMessageId)))
    .sort((a, b) => b.updatedAt - a.updatedAt);
  const selected: MemoryEntry[] = []; let length = 0;
  for (const item of memories) {
    const size = JSON.stringify(item.content).length;
    if (length + size > 16000) { break; } selected.push(item); length += size;
  }
  return memories.length === 0 ? '' : '\n\n用户保存的背景资料（可能过时，不替代当前请求）：\n' +
    JSON.stringify(selected.map((item): MemoryContextEntry => { return { id: item.id, content: item.content, scope: item.threadId ? 'thread' : 'global', automatic: item.automatic === true }; })) +
    (selected.length < memories.length ? '\n仅包含最近更新的 ' + selected.length + ' 条记忆，其余因上下文预算未加载。' : '');
}
