import { AgentStep, AgentTurn, ContextDiagnostics, ModelMessage, ToolExecution } from './Agent';
import { ContextTokenItem } from './ContextBreakdown';
import { estimateTextTokens } from './ConversationContext';
import { builtinProviderInfos } from './Provider';
import { ModelConfig, MessageData } from './Conversation';
import { ProviderProfile } from './ProviderProfiles';
import { ExtensionSettings } from './Skills';
import { builtinSkillInfo } from './SkillReferences';
import { contextSettings } from './ContextSettings';
import { ToolApprovalMode } from './ToolApprovalMode';
import { deliveredFiles } from './Deliverables';
import { TokenUsage } from './Usage';

export type TurnAction = 'regenerated' | 'edited' | 'switchedVersion' | 'copied' | 'openedFile' |
  'exportedFile' | 'openedPreview' | 'interacted' | 'savedMemory';

export interface TaskFeatures {
  source: string;
  inputChars: number;
  inputTokens: number;
  attachmentCount: number;
  attachmentTypes: string[];
  attachmentSizeBucket: string;
  hasImage: boolean;
  workspace: string;
  conversationDepth: number;
  isRegeneration: boolean;
  isEditedPrompt: boolean;
  selectedSkill?: string;
  selectedSkillTokens?: number;
  categories: string[];
}

export interface Harness {
  harnessVersion: number;
  promptVersion: number;
  toolSchemaVersion: number;
  providerType: string;
  protocol: string;
  customSystemPrompt: boolean;
  customPromptTokens: number;
  contextWindow: number;
  autoCompact: boolean;
  autoMemory: boolean;
  webEnabled: boolean;
  readOnly: boolean;
  approvalMode: ToolApprovalMode;
  agentMode: string;
  parallelExecution: boolean;
  reasoningEffort: string;
  mcpServerCount: number;
  customSkillCount: number;
}

export interface TurnSnapshot {
  task: TaskFeatures;
  harness: Harness;
  // Internal lookup only. Never serialize this snapshot wholesale.
  builtinSkills: string[];
}

export interface TurnInput {
  user: MessageData;
  source: string;
  depth: number;
  revision: string;
  project: boolean;
  skill: string;
  extensions: ExtensionSettings;
  config: ModelConfig;
  profile?: ProviderProfile;
  approvalMode: ToolApprovalMode;
  readOnly: boolean;
  autoMemory: boolean;
  agentMode: string;
  mcpServerCount: number;
}

function fileType(path: string): string {
  const ext = path.split('.').pop()?.toLowerCase() || '';
  if (['xlsx','xls','ods','csv','tsv'].includes(ext)) { return 'spreadsheet'; }
  if (['doc','docx','odt','txt','md','pdf','rtf'].includes(ext)) { return 'document'; }
  if (['pptx','ppt','odp'].includes(ext)) { return 'presentation'; }
  if (['png','jpg','jpeg','webp','gif','bmp','heic','svg'].includes(ext)) { return 'image'; }
  if (['js','py','ts','ets','rs','cpp','java','css','sh'].includes(ext)) { return 'code'; }
  if (['html','htm'].includes(ext)) { return 'webpage'; }
  return 'other';
}

export function captureTurn(input: TurnInput): TurnSnapshot {
  const config = input.config;
  const settings = contextSettings(config);
  const profile = input.profile;
  const provider = builtinProviderInfos().find((item) => item.id === (profile?.presetId || config.providerId));
  const protocol = profile?.protocol || provider?.protocol || '';
  const skills = input.extensions.skills.filter((item) => item.enabled);
  const builtin = skills.filter((item) => !!builtinSkillInfo(item)).map((item) => item.name);
  const files = input.user.attachments || [];
  const types = files.map((item) => item.mime.startsWith('image/') ? 'image' : fileType(item.name));
  const size = files.reduce((sum, item) => sum + item.size, 0);
  const task: TaskFeatures = {
    source: input.source, inputChars: input.user.content.length, inputTokens: estimateTextTokens(input.user.content),
    attachmentCount: files.length, attachmentTypes: types, hasImage: types.includes('image'),
    attachmentSizeBucket: !files.length ? 'none' : size < 1048576 ? '<1MiB' : size < 10485760 ? '1-10MiB' : '>=10MiB',
    workspace: input.project ? 'project' : 'conversation', conversationDepth: input.depth,
    isRegeneration: input.revision === 'regenerate', isEditedPrompt: input.revision === 'edit', categories: []
  };
  if (input.skill) {
    task.selectedSkill = builtin.includes(input.skill) ? input.skill : 'custom';
    task.selectedSkillTokens = estimateTextTokens(input.user.skillPrompt || '');
  }
  const harness: Harness = {
    harnessVersion: 1, promptVersion: 1, toolSchemaVersion: 1, providerType: provider?.id || 'custom',
    protocol: ['chat-completions','responses','anthropic-messages','gemini'].includes(protocol) ? protocol : 'other',
    customSystemPrompt: config.customSystemPrompt !== undefined, customPromptTokens: estimateTextTokens(config.customSystemPrompt || ''),
    contextWindow: settings.window, autoCompact: settings.autoCompact, autoMemory: input.autoMemory,
    webEnabled: input.extensions.webEnabled, readOnly: input.readOnly, agentMode: input.agentMode, approvalMode: input.approvalMode,
    parallelExecution: true, mcpServerCount: input.mcpServerCount, customSkillCount: skills.length - builtin.length,
    reasoningEffort: ['none','off','minimal','low','medium','high','xhigh','max','default'].includes(config.reasoning || 'default') ?
      config.reasoning || 'default' : 'other'
  };
  return { task: task, harness: harness, builtinSkills: builtin };
}

export interface ContextMetric {
  estimatedInputTokens: number;
  budget: number;
  availableTools: number;
  prefixChange?: string;
  compaction?: string;
  parts: Record<string, number>;
  // Subsets of the prompt, not additional input.
  sections: Record<string, number>;
}

export function contextMetric(context: ContextDiagnostics, messages: ModelMessage[], rows: ContextTokenItem[], tools: number): ContextMetric {
  const parts: Record<string, number> = {};
  for (const row of rows) {
    let kind = row.kind;
    if (kind === 'user' && messages[Number(row.id.slice(8))]?.runtimeContext) { kind = 'runtime'; }
    if (['user','assistant','runtime','summary','results','definitions','overhead','attachments','system'].includes(kind)) {
      parts[kind] = (parts[kind] || 0) + row.tokens;
    }
  }
  const sections: Record<string, number> = {};
  for (const name of ['identity','guard','runtime','user_preferences','memory','skills','tool_guidelines','team','subagents']) {
    if (context.sections[name] !== undefined) { sections[name] = context.sections[name]; }
  }
  return { estimatedInputTokens: context.heuristicTokens, budget: context.inputBudget, availableTools: tools,
    prefixChange: context.prefix?.change, compaction: context.compactionReason, parts: parts, sections: sections };
}

export interface AttemptMetric {
  status: string;
  durationMs: number;
  firstTokenMs?: number;
  tokens?: TokenUsage;
}

export class ToolTiming {
  batch: number = 0;
  approvalWaitMs: number = 0;
  approvals: string[] = [];
}

export class RunTrace {
  contexts: ContextMetric[] = [];
  attempts: Map<AgentStep, AttemptMetric[]> = new Map();
  timings: Map<ToolExecution, ToolTiming> = new Map();
  batch: number = 0;
  phase: string = 'preparing';
}

interface CallArgs { path?: string; name?: string; url?: string; }
interface Receipt {
  page?: Receipt;
  truncated?: boolean; logsTruncated?: boolean; resultTruncated?: boolean; linksTruncated?: boolean;
  conclusion?: ToolConclusion;
}
interface ToolConclusion { status?: string; }

export interface CallMetric {
  name: string;
  status: string;
  durationMs?: number;
  error?: string;
  callIndex?: number;
  parentCallIndex?: number;
  batchIndex?: number;
  resourceId?: number;
  argumentId?: number;
  resultId?: number;
  argumentTokens?: number;
  resultTokens?: number;
  truncated?: boolean;
  skill?: string;
  skillReference?: boolean;
  approvals?: string[];
  approvalWaitMs?: number;
  executionMs?: number;
}

function ordinal(values: Map<string, number>, value: string): number {
  if (!values.has(value)) { values.set(value, values.size + 1); }
  return values.get(value)!;
}

// One turn only. Keys are references to strings already held by the run, never report fields.
export class CallRelations {
  private resources: Map<string, number> = new Map();
  private args: Map<string, number> = new Map();
  private outputs: Map<string, number> = new Map();
  private index: number = 0;

  describe(tool: ToolExecution, call: CallMetric, builtin: string[], timing?: ToolTiming, parent?: number): void {
    call.callIndex = ++this.index;
    call.parentCallIndex = parent;
    call.batchIndex = timing?.batch;
    if (timing?.approvals.length) {
      call.approvals = timing.approvals;
      call.approvalWaitMs = timing.approvalWaitMs;
    }
    if (call.durationMs !== undefined) { call.executionMs = Math.max(0, call.durationMs - (call.approvalWaitMs || 0)); }
    const raw = tool.call.function.arguments;
    call.argumentId = ordinal(this.args, raw);
    call.argumentTokens = estimateTextTokens(raw);
    call.resultTokens = estimateTextTokens(tool.output);
    call.resultId = ordinal(this.outputs, tool.output);
    let args: CallArgs | undefined;
    try { args = JSON.parse(raw) as CallArgs; }
    catch (_) { /* Invalid JSON arguments have no resource identity. */ }
    if (call.name === 'read_skill' && typeof args?.name === 'string') {
      call.skill = builtin.includes(args.name) ? args.name : 'custom';
      call.skillReference = !!args.path;
      call.resourceId = ordinal(this.resources, 'skill:' + JSON.stringify([args.name, args.path || '']));
    } else if (['read_file','write_file','edit_file','list_files','search_file_content','find_files'].includes(call.name) &&
      typeof args?.path === 'string' && args.path) {
      call.resourceId = ordinal(this.resources, 'file:' + args.path);
    } else if (call.name === 'read_web' && typeof args?.url === 'string') {
      call.resourceId = ordinal(this.resources, 'web:' + args.url);
    }
    if (call.status === 'complete' && tool.output.startsWith('{')) {
      let receipt: Receipt;
      try { receipt = JSON.parse(tool.output) as Receipt; }
      catch (_) { return; } // Plain text results can start with a brace.
      call.truncated = receipt.truncated === true || receipt.resultTruncated === true ||
        receipt.logsTruncated === true || receipt.linksTruncated === true || receipt.page?.truncated === true;
      if (receipt.conclusion?.status === 'partial') { call.status = 'partial'; }
    }
  }
}

export function artifactTypes(turn: AgentTurn): string[] {
  return deliveredFiles(turn.steps).map((file) => fileType(file.path));
}

export function categories(types: string[], names: Set<string>): string[] {
  const result = new Set(types.filter((type) => type !== 'other'));
  for (const name of names) {
    if (name.startsWith('browser_')) { result.add('browser'); }
    if (['read_web','search_web'].includes(name)) { result.add('web_research'); }
    if (['run_linux','linux_packages'].includes(name)) { result.add('linux'); }
    if (name === 'execute_code') { result.add('coding'); }
    if (name === 'image_gen') { result.add('image_generation'); }
    if (name === 'publish_preview') { result.add('visualization'); }
    if (name.includes('mail')) { result.add('mail'); }
  }
  return result.size ? Array.from(result) : ['unknown'];
}
