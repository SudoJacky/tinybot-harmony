import { AgentTurn, ToolExecution } from './Agent';
import { AttemptMetric, CallMetric, CallRelations, ContextMetric, Harness, TaskFeatures, artifactTypes, categories } from './ExperienceMetrics';
import { RunMetrics } from './Usage';
import { DetailedError } from './DetailedError';
import { TOOL_GROUPS } from './ToolGroups';

const BUILTINS: string[] = TOOL_GROUPS.flatMap((group) => group.tools);

export class ToolCounts {
  complete: number = 0;
  failed: number = 0;
  cancelled: number = 0;
  partial: number = 0;
  repeated: number = 0;
  repeatedArguments: number = 0;
  identicalResults: number = 0;
  turns: number = 0;
  turnsWithFailure: number = 0;
  firstCallFailures: number = 0;
  completedAfterFailure: number = 0;
}

const CODES: string[] = [
  'INVALID_ARGUMENTS', 'INVALID_RESPONSE', 'PERMISSION_DENIED', 'TOOL_UNAVAILABLE', 'LIMIT_EXCEEDED',
  'FS_NOT_OBSERVED', 'NOT_FOUND', 'FS_STALE_VERSION', 'NOT_CONFIGURED', 'TIMEOUT', 'BUSY', 'FS_INVALID_ARGUMENTS',
  'NETWORK_ERROR', 'STALE_BROWSER_SNAPSHOT', 'INVALID_STATE', 'BROWSER_UNAVAILABLE', 'NOT_EXECUTED',
  'FS_INVALID_PATH', 'UNSUPPORTED_CONTENT', 'BROWSER_BUSY', 'EXECUTION_FAILED', 'FS_INVALID_EDITS',
  'BROWSER_NOT_OWNED', 'BROWSER_CLOSED', 'SHARED_FOLDER_AUTH_REQUIRED', 'REMOTE_TOOL_ERROR', 'IMAGE_SERVICE_ERROR',
  'READ_ONLY', 'PANEL_REVISION_CONFLICT', 'PREVIEW_NOT_FOUND', 'PREVIEW_INVALID', 'ALREADY_EXISTS', 'USER_DENIED',
  'FS_EXTERNAL_IO', 'BROWSER_OBSERVATION_INTERRUPTED', 'BROWSER_NOT_VISIBLE', 'INTERNAL_ERROR', 'AUTH_REQUIRED',
  'BROWSER_HISTORY_EMPTY', 'BROWSER_LOAD_FAILED', 'UNSUPPORTED_FORMAT', 'RATE_LIMITED', 'SCHEMA_REQUIRED',
  'HTTP_ERROR', 'UNKNOWN_ERROR', 'timeout', 'transport', 'context_overflow'
];

interface ReceiptCode { code?: string; }
interface StepMetric {
  context?: ContextMetric;
  attempts?: AttemptMetric[];
  reasoningTokens?: number;
  cachedTokens?: number;
  cacheWriteTokens?: number;
  model: string;
  inputTokens?: number;
  outputTokens?: number;
  firstTokenMs?: number;
  durationMs?: number;
  retries?: string[];
  error?: string;
  calls: CallMetric[];
}
export type ResponseRating = 'good' | 'bad';
export interface TurnMetric {
  turnId?: string;
  revision?: number;
  task?: TaskFeatures;
  harness?: Harness;
  behavior?: Record<string, number>;
  artifacts?: string[];
  stopPhase?: string;
  feedback?: ResponseRating;
  status: string;
  elapsedMs: number;
  error?: string;
  steps: StepMetric[];
}

function safeCode(code?: string): string {
  if (typeof code !== 'string') { return 'UNKNOWN_ERROR'; }
  return CODES.includes(code) || /^http_[45][0-9]{2}$/.test(code) ? code : 'UNKNOWN_ERROR';
}

function receiptCode(output: string): string {
  // Never export messages, details, arbitrary provider codes or unstructured errors.
  try { return safeCode((JSON.parse(output) as ReceiptCode)?.code); }
  catch (_) { return 'UNKNOWN_ERROR'; }
}

function terminalCode(error?: Error): string {
  if (error?.name === 'ContextOverflowError') { return 'context_overflow'; }
  if (error instanceof DetailedError) {
    if (error.httpStatus !== undefined) { return safeCode('http_' + error.httpStatus); }
    if (typeof error.code === 'string') { return safeCode(error.code); }
  }
  return 'UNKNOWN_ERROR';
}

// Use the request ID, never a local alias or provider URL.
function modelId(id?: string): string {
  if (!id || !/^[a-zA-Z0-9][a-zA-Z0-9._:/+-]{0,159}$/.test(id) || id.includes('://') ||
    /^(sk-|AIza|ghp_|github_pat_)/i.test(id)) { return 'unknown'; }
  return id;
}

export function measureTurn(status: string, elapsedMs: number, turn: AgentTurn, failure?: Error, metrics?: RunMetrics): TurnMetric {
  if (!['complete', 'failed', 'stopped'].includes(status)) { throw new Error('Invalid turn status'); }
  const result: TurnMetric = { status: status, elapsedMs: Math.max(0, elapsedMs), steps: [] };
  if (status === 'failed') { result.error = terminalCode(failure); }
  const relations = new CallRelations();
  const names = new Set<string>();
  result.task = metrics?.snapshot?.task;
  result.harness = metrics?.snapshot?.harness;
  result.artifacts = artifactTypes(turn);
  if (status === 'stopped') { result.stopPhase = metrics?.trace?.phase; }
  const builtin = metrics?.snapshot?.builtinSkills || [];
  for (const step of turn.steps) {
    const usage = step.usage;
    const item: StepMetric = { model: modelId(usage?.model || metrics?.model), calls: [] };
    item.context = metrics?.trace?.contexts[result.steps.length];
    const attempts = metrics?.trace?.attempts.get(step);
    if (attempts?.length) { item.attempts = attempts; }
    if (usage?.tokens) {
      item.cachedTokens = usage.tokens.cached;
      item.cacheWriteTokens = usage.tokens.cacheWrite;
      item.reasoningTokens = usage.tokens.reasoning;
      item.inputTokens = usage.tokens.input;
      item.outputTokens = usage.tokens.output;
    }
    if (usage?.firstTokenMs !== undefined) { item.firstTokenMs = Math.max(0, usage.firstTokenMs); }
    if (usage?.durationMs !== undefined) { item.durationMs = Math.max(0, usage.durationMs); }
    if (step.retries?.length) { item.retries = step.retries.map((retry) => safeCode(retry.code)); }
    if (step.requestError) { item.error = safeCode(step.requestError); }
    else if (result.error && step === turn.steps[turn.steps.length - 1] && attempts?.length &&
      attempts[attempts.length - 1].status === 'failed' && attempts.length > (item.retries?.length || 0)) {
      // A failed final request is not in the list of requests retried.
      item.error = result.error;
    }
    // Preserve parent/child structure without recording external call IDs.
    const visit = (tools: ToolExecution[], parent?: number): void => {
      for (const tool of tools) {
        const name = BUILTINS.includes(tool.call.function.name) ? tool.call.function.name : 'other';
        const status = ['complete', 'failed', 'cancelled'].includes(tool.status) ? tool.status : 'interrupted';
        const call: CallMetric = { name: name, status: status };
        call.durationMs = metrics?.durations.get(tool);
        if (status === 'failed') { call.error = receiptCode(tool.output); }
        relations.describe(tool, call, builtin, metrics?.trace?.timings.get(tool), parent);
        names.add(name);
        if (name === 'publish_preview' && status === 'complete') { result.artifacts?.push('preview'); }
        item.calls.push(call);
        if (tool.children) { visit(tool.children, call.callIndex); }
      }
    };
    visit(step.tools);
    result.steps.push(item);
  }
  if (result.task) {
    result.task.categories = categories(result.task.attachmentTypes.concat(result.artifacts || []), names);
  }
  return result;
}

class ModelToolStats {
  providerType: string;
  protocol: string;
  model: string;
  tool: string;
  complete: number = 0;
  failed: number = 0;
  cancelled: number = 0;
  partial: number = 0;
  turns: number = 0;
  turnsWithFailure: number = 0;
  firstCallFailures: number = 0;
  denialCount: number = 0;
  timedCalls: number = 0;
  totalDurationMs: number = 0;
  failureRate?: number;
  meanDurationMs?: number;
  errors: Record<string, number> = {};

  constructor(providerType: string, protocol: string, model: string, tool: string) {
    this.providerType = providerType;
    this.protocol = protocol;
    this.model = model;
    this.tool = tool;
  }
}

class SkillTotals {
  explicitSelections: number = 0;
  reads: number = 0;
  references: number = 0;
  failed: number = 0;
  estimatedTokens: number = 0;
}

export class ExperienceReport {
  schema: number = 4;
  skills: Record<string, SkillTotals> = {};
  modelTools: ModelToolStats[] = [];
  goodResponses: number = 0;
  badResponses: number = 0;
  version: string = '';
  complete: number = 0;
  failed: number = 0;
  stopped: number = 0;
  elapsedMs: number = 0;
  steps: number = 0;
  tokenSamples: number = 0;
  inputTokens: number = 0;
  outputTokens: number = 0;
  cacheSamples: number = 0;
  cachedTokens: number = 0;
  firstTokenSamples: number = 0;
  firstTokenMs: number = 0;
  tools: Record<string, ToolCounts> = {};
  toolErrors: Record<string, number> = {};
  turnErrors: Record<string, number> = {};
  requestErrors: Record<string, number> = {};
  turns: TurnMetric[] = [];
}

function increment(counts: Record<string, number>, code: string): void {
  counts[code] = (counts[code] || 0) + 1;
}

function addUsage(report: ExperienceReport, input?: number, output?: number, cached?: number, first?: number): void {
  if (input !== undefined && output !== undefined) {
    report.tokenSamples++;
    report.inputTokens += input;
    report.outputTokens += output;
  }
  if (cached !== undefined) { report.cacheSamples++; report.cachedTokens += cached; }
  if (first !== undefined) { report.firstTokenSamples++; report.firstTokenMs += first; }
}

export function buildReport(version: string, turns: TurnMetric[]): ExperienceReport {
  const report = new ExperienceReport();
  const groups = new Map<string, ModelToolStats>();
  report.version = version;
  report.turns = turns;
  for (const turn of turns) {
    if (turn.task?.selectedSkill) {
      const name = turn.task.selectedSkill;
      const totals = report.skills[name] || new SkillTotals();
      totals.explicitSelections++;
      totals.estimatedTokens += turn.task.selectedSkillTokens || 0;
      report.skills[name] = totals;
    }
    if (turn.feedback === 'good') { report.goodResponses++; }
    if (turn.feedback === 'bad') { report.badResponses++; }
    if (turn.status === 'complete') { report.complete++; }
    else if (turn.status === 'failed') { report.failed++; }
    else { report.stopped++; }
    if (turn.error) { increment(report.turnErrors, turn.error); }
    report.elapsedMs += turn.elapsedMs;
    report.steps += turn.steps.length;
    const seen = new Set<string>();
    const failed = new Set<string>();
    const failedNames = new Set<string>();
    const groupSeen = new Set<string>();
    const groupFailed = new Set<string>();
    const argumentsSeen = new Set<string>();
    const resultsSeen = new Set<string>();
    const provider = turn.harness?.providerType || 'unknown';
    const protocol = turn.harness?.protocol || 'unknown';
    for (const step of turn.steps) {
      if (step.error) { increment(report.requestErrors, step.error); }
      for (const retry of step.retries || []) { increment(report.requestErrors, retry); }
      if (step.attempts?.length) {
        for (const attempt of step.attempts) {
          addUsage(report, attempt.tokens?.input, attempt.tokens?.output, attempt.tokens?.cached, attempt.firstTokenMs);
        }
      } else { addUsage(report, step.inputTokens, step.outputTokens, step.cachedTokens, step.firstTokenMs); }
      for (const call of step.calls) {
        const name = call.name;
        const key = [provider, protocol, step.model, name].join('|');
        let group = groups.get(key);
        if (!group) {
          group = new ModelToolStats(provider, protocol, step.model, name);
          groups.set(key, group);
        }
        const counts = report.tools[name] || new ToolCounts();
        report.tools[name] = counts;
        if (call.skill && call.status !== 'cancelled' && call.status !== 'interrupted') {
          const skill = report.skills[call.skill] || new SkillTotals();
          skill.reads++;
          if (call.skillReference) { skill.references++; }
          if (call.status === 'failed') { skill.failed++; }
          else { skill.estimatedTokens += call.resultTokens || 0; }
          report.skills[call.skill] = skill;
        }
        if (call.status === 'cancelled' || call.status === 'interrupted') { group.cancelled++; counts.cancelled++; continue; }
        if (!seen.has(name)) {
          counts.turns++;
          if (call.status === 'failed') { counts.firstCallFailures++; }
        } else if (name !== 'other') { counts.repeated++; }
        seen.add(name);
        if (!groupSeen.has(key)) {
          groupSeen.add(key);
          group.turns++;
          if (call.status === 'failed') { group.firstCallFailures++; }
        }
        const args = name + ':' + call.argumentId;
        const result = args + ':' + call.resultId;
        if (name !== 'other' && call.argumentId !== undefined) {
          if (argumentsSeen.has(args)) { counts.repeatedArguments++; }
          if (resultsSeen.has(result)) { counts.identicalResults++; }
          argumentsSeen.add(args);
          resultsSeen.add(result);
        }
        if (call.error) { increment(group.errors, call.error); increment(report.toolErrors, call.error); }
        if (call.approvals?.includes('denied')) { group.denialCount++; }
        const duration = call.executionMs ?? call.durationMs;
        if (duration !== undefined) { group.timedCalls++; group.totalDurationMs += duration; }
        if (call.status === 'failed') {
          counts.failed++; group.failed++;
          if (!failedNames.has(name)) { counts.turnsWithFailure++; failedNames.add(name); }
          if (!groupFailed.has(key)) { group.turnsWithFailure++; groupFailed.add(key); }
        } else if (call.status === 'partial') { group.partial++; counts.partial++; }
        else {
          counts.complete++; group.complete++;
          if (call.resourceId !== undefined && failed.delete(name + ':' + call.resourceId)) { counts.completedAfterFailure++; }
        }
      }
      for (const call of step.calls) {
        if (call.status === 'failed' && call.resourceId !== undefined) { failed.add(call.name + ':' + call.resourceId); }
      }
    }
  }
  report.modelTools = Array.from(groups.values());
  for (const group of report.modelTools) {
    const attempts = group.complete + group.failed + group.partial;
    if (attempts) { group.failureRate = group.failed / attempts; }
    if (group.timedCalls) { group.meanDurationMs = group.totalDurationMs / group.timedCalls; }
  }
  return report;
}

export function exampleReport(): ExperienceReport {
  const sample: TurnMetric = {
    turnId: 'demo', revision: 2, status: 'complete', feedback: 'good', elapsedMs: 12400,
    task: { source: 'conversation', inputChars: 48, inputTokens: 55, attachmentCount: 1,
      attachmentTypes: ['spreadsheet'], attachmentSizeBucket: '<1MiB', hasImage: false, workspace: 'project',
      conversationDepth: 2, isRegeneration: false, isEditedPrompt: false, categories: ['spreadsheet'] },
    harness: { harnessVersion: 1, promptVersion: 1, toolSchemaVersion: 1, providerType: 'custom', protocol: 'responses',
      customSystemPrompt: false, customPromptTokens: 0, contextWindow: 128000, autoCompact: true, autoMemory: false,
      webEnabled: true, readOnly: false, agentMode: 'full', approvalMode: 'ask', parallelExecution: true, reasoningEffort: 'default',
      mcpServerCount: 0, customSkillCount: 1 },
    artifacts: ['spreadsheet'], behavior: { 'openedFile': 1 },
    steps: [
      { model: 'demo-model', durationMs: 4200, firstTokenMs: 800, inputTokens: 9200, cachedTokens: 4000, outputTokens: 100,
        context: { estimatedInputTokens: 9250, budget: 110000, availableTools: 22, prefixChange: 'cold',
          parts: { 'system': 1200, 'definitions': 7000, 'user': 650, 'runtime': 380, 'overhead': 20 }, sections: { 'skills': 120 } },
        calls: [{ callIndex: 1, batchIndex: 1, name: 'read_skill', skill: 'custom', durationMs: 18, status: 'complete',
          argumentId: 1, resultId: 1, resourceId: 1, argumentTokens: 12, resultTokens: 730 }] },
      { model: 'demo-model', durationMs: 3000, calls: [{ callIndex: 2, batchIndex: 2, name: 'edit_file', durationMs: 850,
        approvals: ['approved'], approvalWaitMs: 800, executionMs: 50, resourceId: 2, status: 'complete' }] },
      { model: 'demo-model', durationMs: 2100, calls: [{ callIndex: 3, batchIndex: 3, name: 'present_files', status: 'complete' }] },
      { model: 'demo-model', durationMs: 1800, calls: [] }
    ]
  };
  return buildReport('1.4.0', [sample]);
}
