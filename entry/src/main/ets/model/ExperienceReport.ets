import { AgentTurn, ToolExecution } from './Agent';
import { AttemptMetric, CallMetric, CallRelations, ContextMetric, Harness, TaskFeatures, artifactTypes, categories } from './ExperienceMetrics';
import { RunMetrics } from './Usage';
import { DetailedError } from './DetailedError';
import { TOOL_GROUPS } from './ToolGroups';

const BUILTINS: string[] = TOOL_GROUPS.flatMap((group) => group.tools);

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
