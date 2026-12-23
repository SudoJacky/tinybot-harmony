import { MAX_REASONING_CONTENT } from './Agent';
import { MessageData, ThreadData } from './Conversation';
import { Diagnostics } from './Diagnostics';
import { MAX_MESSAGE_ATTACHMENTS } from './Productivity';
import { t } from './I18n';

export const DEEPSEEK_IMPORT_GROUP: string = '@imported';
export const DEEPSEEK_SESSION_PATH: RegExp = /^chat_sessions\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\.json$/i;
export interface DeepSeekFile { path: string; name: string; image: boolean; }
export class DeepSeekPlan {
  threads: ThreadData[] = [];
  files: Map<string, DeepSeekFile[]> = new Map();
  omittedFiles: Map<string, number> = new Map();
  skipped: number = 0;
}
interface SourceFile { file_name: string; export_path: string | null; is_image: boolean; }
interface SourceLink { title?: string | null; url?: string | null; }
interface Fragment extends SourceLink { type: string; content?: string; files?: SourceFile[]; results?: SourceLink[]; }
interface SourceMessage { id: number; parent_id: number | null; role: string; status: string; fragments: Fragment[]; }
interface SourceSession {
  id: string; title: string; pinned: boolean; current_message_id: number | null;
  inserted_at: string; updated_at: string; messages: SourceMessage[];
}

export class DeepSeekDataError extends Error {}

function invalidSession(reason: string): DeepSeekDataError {
  Diagnostics.log('warn', 'backup', 'deepseek_session_invalid', { reason: reason });
  return new DeepSeekDataError(t('DeepSeek 会话数据不完整或格式无效。'));
}

function addSource(sources: Map<string, string>, source: SourceLink): void {
  if (!source || typeof source.url !== 'string' || !/^https?:\/\/[^\s<>\\]+$/i.test(source.url) ||
    source.url.length > 4096 || sources.has(source.url)) { return; }
  const title = typeof source.title === 'string' ? source.title.replace(/[\r\n]+/g, ' ').slice(0, 250).trim() : '';
  sources.set(source.url, title);
}

function importMessage(session: string, entry: SourceMessage, plan: DeepSeekPlan): MessageData {
  const assistant = entry.role === 'ASSISTANT';
  if ((!assistant && entry.role !== 'USER') || !Array.isArray(entry.fragments)) {
    throw invalidSession('message_fields');
  }
  const id = 'ds-' + session + '-' + entry.id;
  const content: string[] = [], reasoning: string[] = [], notes: string[] = [];
  const sources = new Map<string, string>(), files: DeepSeekFile[] = [];
  const filePaths = new Set<string>();
  let omitted = 0;
  let missing = 0;
  let invalidReasoning = false;
  for (const fragment of entry.fragments) {
    if (!fragment || typeof fragment.type !== 'string') { throw invalidSession('fragment_type'); }
    if (fragment.type === 'REQUEST' || fragment.type === 'RESPONSE' || fragment.type === 'TEMPLATE_RESPONSE') {
      if (typeof fragment.content !== 'string') { throw invalidSession('message_content'); }
      content.push(fragment.content);
    } else if (fragment.type === 'THINK' && assistant) {
      if (typeof fragment.content === 'string') { reasoning.push(fragment.content); }
      else { invalidReasoning = true; }
    } else if ((fragment.type === 'TIP' || fragment.type === 'CONTENT_RISK') && typeof fragment.content === 'string') {
      notes.push(fragment.content);
    } else if (fragment.type === 'TOOL_SEARCH' && assistant && Array.isArray(fragment.results)) {
      fragment.results.forEach((source: SourceLink) => addSource(sources, source));
    } else if (fragment.type === 'TOOL_OPEN' && assistant) {
      addSource(sources, fragment);
    } else if (fragment.type === 'FILE') {
      if (!Array.isArray(fragment.files)) { omitted++; continue; }
      for (const file of fragment.files) {
        if (!file || typeof file.file_name !== 'string' || !file.file_name) { omitted++; continue; }
        const path = file.export_path;
        if (path === null || path === '') {
          notes.push(t('DeepSeek 导出包中缺少附件：{0}', [file.file_name.slice(0, 200)]));
          missing++;
          continue;
        }
        const prefix = 'chat_sessions/' + session + '_files/';
        if (typeof path !== 'string' || !path.startsWith(prefix) || !/^[^/\\\u0000-\u001f]+$/.test(path.slice(prefix.length)) ||
          ['.', '..'].includes(path.slice(prefix.length))) {
          Diagnostics.log('warn', 'backup', 'deepseek_attachment_skipped', { reason: 'attachment_path' });
          omitted++;
          continue;
        }
        if (filePaths.has(path)) { continue; }
        filePaths.add(path);
        if (files.length >= MAX_MESSAGE_ATTACHMENTS) { omitted++; continue; }
        files.push({ path: path, name: file.file_name, image: file.is_image === true });
      }
    }
  }
  if (missing + omitted > 0) { plan.omittedFiles.set(id, missing + omitted); }
  if (omitted > 0) { notes.push(t('有 {0} 个附件未能导入。', [omitted])); }
  if (files.length > 0) { plan.files.set(id, files); }
  const sourceLines: string[] = [];
  sources.forEach((title: string, url: string) => {
    sourceLines.push('- ' + (title ? title.replace(/[\\\[\]<>*_]/g, '\\$&') + ' · ' : '') + '<' + url + '>');
  });
  let reasoningContent = reasoning.join('\n\n');
  if (invalidReasoning || reasoningContent.length > MAX_REASONING_CONTENT) {
    Diagnostics.log('warn', 'backup', 'deepseek_session_invalid',
      { reason: invalidReasoning ? 'reasoning_content' : 'reasoning_limit' });
    notes.push(t('这条回复的思考内容未能导入。'));
    reasoningContent = '';
  }
  const body = [content.join('\n\n'), notes.join('\n\n'),
    sourceLines.length ? '**' + t('DeepSeek 搜索来源') + '**\n\n' + sourceLines.join('\n') : ''].filter(line => line.length > 0).join('\n\n');
  const complete = !assistant || entry.status === 'FINISHED';
  return { id: id, role: assistant ? 'assistant' : 'user', content: body, status: complete ? 'complete' : 'stopped',
    error: complete ? '' : t('这条回复在 DeepSeek 中未完成。'),
    steps: reasoningContent ? [{ content: body, reasoningContent: reasoningContent, tools: [] }] : undefined };
}

export function appendDeepSeekSession(plan: DeepSeekPlan, sessionId: string, json: string): void {
  const session = JSON.parse(json) as SourceSession;
  if (!session || session.id !== sessionId ||
    !Array.isArray(session.messages) || session.messages.length > 10000) { throw invalidSession('session_fields'); }
  if (session.messages.length === 0) { return; }
  let updated = Date.parse(session.updated_at);
  if (!Number.isFinite(updated)) { updated = Date.parse(session.inserted_at); }
  if (!Number.isFinite(updated)) { throw invalidSession('session_timestamp'); }
  const nodes = new Map<number, SourceMessage>(), parents = new Set<number>();
  for (const node of session.messages) {
    if (!node || !Number.isSafeInteger(node.id) || node.id < 0 || nodes.has(node.id) ||
      (node.parent_id !== null && (!Number.isSafeInteger(node.parent_id) || node.parent_id < 0))) {
      throw invalidSession('message_links');
    }
    nodes.set(node.id, node);
    if (node.parent_id !== null) { parents.add(node.parent_id); }
  }
  const active = session.current_message_id;
  const endpoints = Array.from(nodes.keys()).filter(id => id !== active && !parents.has(id));
  if (active !== null && nodes.has(active)) { endpoints.unshift(active); }
  else if (!endpoints.length) { throw invalidSession('current_message'); }
  if (endpoints.length > 200) { throw invalidSession('branch_limit'); }
  const converted = new Map<number, MessageData>();
  const rootId = 'deepseek-' + sessionId;
  let primary: MessageData[] = [];
  let expanded = 0;
  let branch = 0;
  const title = (typeof session.title === 'string' && session.title.trim()) || t('无标题');
  const branchMessages = (endpoint: number): MessageData[] => {
    const ancestry = new Set<number>(), messages: MessageData[] = [];
    let current: number | null = endpoint;
    while (current !== null) {
      if (++expanded > 50000) { throw invalidSession('branch_walk_limit'); }
      if (ancestry.has(current)) { throw invalidSession('branch_cycle'); }
      ancestry.add(current);
      const source = nodes.get(current);
      if (!source) { throw invalidSession('missing_parent'); }
      let message = converted.get(current);
      if (!message) { message = importMessage(sessionId, source, plan); converted.set(current, message); }
      messages.push(message);
      current = source.parent_id;
    }
    messages.reverse();
    if (messages.some((message, index) => message.role !== (index % 2 === 0 ? 'user' : 'assistant'))) {
      throw invalidSession('role_order');
    }
    // Local history stores complete turns. An unanswered question has no reply text.
    if (messages.length % 2 !== 0) {
      messages.push({ id: 'ds-' + sessionId + '-' + endpoint + '-stopped', role: 'assistant',
        status: 'stopped', content: '', error: t('这条回复在 DeepSeek 中未完成。') });
    }
    return messages;
  };
  for (const endpoint of endpoints) {
    let messages: MessageData[];
    try { messages = branchMessages(endpoint); }
    catch (error) {
      if (!(error instanceof DeepSeekDataError) || expanded > 50000) { throw error as Error; }
      plan.skipped++;
      continue;
    }
    if (endpoint === active) { primary = messages; }
    let common = 0;
    while (endpoint !== active && common < primary.length && common < messages.length && primary[common].id === messages[common].id) { common++; }
    plan.threads.push({ id: endpoint === active ? rootId : rootId + '-' + endpoint,
      title: endpoint === active || !primary.length ? title : t('{0}（分支 {1}）', [title, ++branch]),
      updatedAt: updated, messages: messages, pinned: endpoint === active && session.pinned === true, titleEdited: true, importSource: 'deepseek',
      parentThreadId: endpoint === active || !primary.length ? undefined : rootId,
      parentMessageId: common > 0 ? primary[common - 1].id : undefined });
  }
  if (!plan.skipped && converted.size !== nodes.size) {
    Diagnostics.log('warn', 'backup', 'deepseek_session_invalid', { reason: 'unreachable_messages' });
    plan.skipped++;
  }
}
