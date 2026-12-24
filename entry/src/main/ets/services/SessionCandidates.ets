import { t } from '../model/I18n';
import { AppData, copyAppMetadata, MessageData, ThreadData } from '../model/Conversation';
import { copyThreadForMetadataSave } from '../model/ConversationCapture';
import { prepareBackupServices } from '../model/BackupRestore';
import { mergeBackupConfig, mergeBackupOptions, mergeBackupSkills } from '../model/BackupSettings';
import { ToolSelection } from '../model/AgentMode';
import { Attachment, PromptTemplate, defaultProductivity, validateProductivity } from '../model/Productivity';
import { defaultExtensions, validateExtensions } from '../model/Skills';
import { ProjectData, projectIndex, projectName, validateProjects } from '../model/Project';
import { SharedFolder, validateSharedFolders } from '../model/SharedFolders';
import { ThreadReference } from '../model/ThreadReferences';

export interface SessionImportCandidate { data: AppData; threads: ThreadData[]; providerIds: Map<string, string>; serverIds: Map<string, string>; }

// A customized template from an old backup still replaces an untouched factory template.
const LEGACY_BUILTIN_TEMPLATES: PromptTemplate[] = [
  { id: 'summarize', name: '总结材料', content: '请总结以下材料，提炼要点、待办事项及仍需确认的问题：\n\n{{input}}' },
  { id: 'polish', name: '润色文字', content: '请润色以下文字，保留原意，使表达清晰自然：\n\n{{input}}' }
];

// Build detached candidates only. SessionService owns admission, platform effects and commits.
export function importedSessionCandidate(local: AppData, imported: AppData, createId: () => string): SessionImportCandidate {
  const candidate = JSON.parse(JSON.stringify(local)) as AppData;
  const restored = JSON.parse(JSON.stringify(imported)) as AppData;
  // Backup history must not schedule new model requests on the receiving device.
  for (const thread of restored.threads) { thread.memoryPending = undefined; }
  for (const project of restored.projects || []) {
    if (project.sharedFolders) { project.sharedFolders = project.sharedFolders.filter((folder) => folder.webDavConnectionId === undefined); }
  }
  const known = new Set(candidate.threads.map((item) => item.id));
  restored.threads = restored.threads.filter((item) => !known.has(item.id));
  const serverIds = new Map<string, string>();
  const providerIds = prepareBackupServices(local, restored, createId, serverIds);
  const projects = projectIndex(candidate);
  candidate.projects = (candidate.projects || []).concat((restored.projects || []).filter((project) => !projects.has(project.id)));
  candidate.threads = candidate.threads.concat(restored.threads);
  validateProjects(candidate);
  // Restore preferences on a fresh install without overwriting an existing personal document.
  if (!(candidate.config.userDocument || '').trim()) { candidate.config.userDocument = restored.config.userDocument || ''; }
  candidate.config = mergeBackupConfig(candidate.config, restored.config);
  candidate.providerProfiles = (candidate.providerProfiles || []).concat(restored.providerProfiles || []);
  const extensions = candidate.extensions || defaultExtensions();
  candidate.extensions = extensions; mergeBackupSkills(candidate, restored); validateExtensions(extensions);
  const extras = candidate.productivity || defaultProductivity();
  const source = restored.productivity || defaultProductivity();
  extras.options = mergeBackupOptions(extras.options, source.options);
  for (const memory of source.memories) {
    if (!extras.memories.some((item) => item.id === memory.id)) { extras.memories.push(memory); }
  }
  for (const template of source.templates) {
    const index = extras.templates.findIndex((item) => item.id === template.id);
    const builtin = LEGACY_BUILTIN_TEMPLATES.find((item) => item.id === template.id);
    if (index >= 0 && builtin && JSON.stringify(extras.templates[index]) === JSON.stringify(builtin)) { extras.templates[index] = template; continue; }
    // Older restores regenerated template IDs, including the built-in templates.
    if (!extras.templates.some((item) => item.id === template.id ||
      (item.name === template.name && item.content === template.content))) { extras.templates.push(template); }
  }
  extras.servers = extras.servers.concat(source.servers);
  candidate.productivity = extras; validateProductivity(extras);
  return { data: candidate, threads: restored.threads, providerIds: providerIds, serverIds: serverIds };
}

export type ThreadBatchAction = 'archive' | 'restore' | 'delete';

export function threadBatchIds(threads: ThreadData[], ids: string[], action: ThreadBatchAction): Set<string> {
  const selected = new Set(ids);
  for (const thread of threads) {
    if (!thread.subagent) { continue; }
    const included = selected.has(thread.subagent.rootId);
    if (selected.has(thread.id) && (action !== 'delete' || !included)) { return new Set<string>(); }
    if (included) { selected.add(thread.id); }
  }
  if (action === 'delete') {
    for (const thread of threads) {
      if (thread.sideChatContext !== undefined && thread.parentThreadId && selected.has(thread.parentThreadId)) {
        selected.add(thread.id);
      }
    }
  }
  return selected;
}

export interface ThreadBatchCandidate { data: AppData; affected: ThreadData[]; }

// Retain the live objects for unaffected conversations, including any replies still streaming.
export function threadBatchCandidate(local: AppData, selected: Set<string>, action: ThreadBatchAction): ThreadBatchCandidate {
  const data = copyAppMetadata(local);
  const affected: ThreadData[] = [];
  const missing = new Set(selected);
  data.threads = [];
  for (const thread of local.threads) {
    if (!missing.delete(thread.id)) { data.threads.push(thread); continue; }
    if (action === 'delete') { continue; }
    if (action === 'restore' && thread.subagent?.mode === 'history') { data.threads.push(thread); continue; }
    const copy = copyThreadForMetadataSave(thread);
    copy.archived = action === 'archive';
    data.threads.push(copy);
    affected.push(thread);
  }
  if (missing.size) { throw new Error(t("对话不存在：") + Array.from(missing)[0]); }
  return { data: data, affected: affected };
}

export interface ProjectCandidate {
  data: AppData;
  project: ProjectData;
  addedFolders: SharedFolder[];
  removedFolders: SharedFolder[];
}

export function savedProjectCandidate(local: AppData, name: string, instructions: string,
  createThread: () => ThreadData, createId: () => string, id?: string, folders?: SharedFolder[]): ProjectCandidate {
  const candidate = copyAppMetadata(local);
  const projects = candidate.projects || [];
  let project = id ? projects.find((item) => item.id === id) : undefined;
  if (id && !project) { throw new Error(t('会话关联的项目不存在。')); }
  validateSharedFolders(folders);
  const previousFolders = project?.sharedFolders || [];
  const nextFolders = folders === undefined ? previousFolders.slice() : JSON.parse(JSON.stringify(folders)) as SharedFolder[];
  const now = Date.now();
  if (project) {
    project.name = projectName(name); project.instructions = instructions; project.updatedAt = now;
    project.sharedFolders = nextFolders;
  } else {
    const projectId = createId();
    project = { id: projectId, name: projectName(name), workspaceId: 'project-' + projectId,
      instructions: instructions, createdAt: now, updatedAt: now, sharedFolders: nextFolders };
    projects.push(project);
    const thread = createThread(); thread.projectId = project.id;
    candidate.threads = [thread].concat(local.threads); candidate.activeThreadId = thread.id;
  }
  candidate.projects = projects;
  validateProjects(candidate);
  const previousUris = new Set<string>(previousFolders.map((folder) => folder.uri));
  const nextUris = new Set<string>(nextFolders.map((folder) => folder.uri));
  return { data: candidate, project: project,
    addedFolders: nextFolders.filter((folder) => folder.webDavConnectionId === undefined && !previousUris.has(folder.uri)),
    removedFolders: previousFolders.filter((folder) => folder.webDavConnectionId === undefined && !nextUris.has(folder.uri) &&
      !projects.some((item) => (item.sharedFolders || []).some((shared) => shared.uri === folder.uri))) };
}

export function forkedThreadCandidate(source: ThreadData, createThread: () => ThreadData,
  selection: ToolSelection, messageId: string): ThreadData {
  const index = messageId ? source.messages.findIndex((item) => item.id === messageId) : source.messages.length - 1;
  if (messageId && index < 0) { throw new Error(t('消息已不存在。')); }
  const end = index < 0 ? 0 : index % 2 === 0 ? index : index + 1;
  const branch = createThread();
  branch.title = source.title.slice(0, 26) + t(' · 分支'); branch.titleEdited = true;
  branch.parentThreadId = source.id; branch.parentMessageId = index >= 0 ? source.messages[index].id : undefined;
  branch.modelRef = source.modelRef; branch.projectId = source.projectId; branch.reasoningEffort = source.reasoningEffort;
  branch.toolApprovalMode = source.toolApprovalMode;
  branch.agentMode = selection.agentMode; branch.disabledTools = selection.disabledTools;
  branch.disabledMcpIds = source.disabledMcpIds?.slice();
  branch.messages = JSON.parse(JSON.stringify(source.messages.slice(0, end))) as MessageData[];
  for (const message of branch.messages) { message.versions = undefined; message.replyVersions = undefined; }
  branch.draft = index >= 0 && index % 2 === 0 ? source.messages[index].content : '';
  branch.annotations = index >= 0 && index % 2 === 0 ? source.messages[index].annotations?.slice() : undefined;
  branch.attachments = index >= 0 && index % 2 === 0 ? JSON.parse(JSON.stringify(source.messages[index].attachments || [])) as Attachment[] : [];
  branch.references = index >= 0 && index % 2 === 0 ? (source.messages[index].references || []).map((item): ThreadReference => ({
    threadId: item.threadId, title: item.title, content: item.content, capturedAt: item.capturedAt,
    truncated: item.truncated, fullContent: item.fullContent })) : [];
  return branch;
}
