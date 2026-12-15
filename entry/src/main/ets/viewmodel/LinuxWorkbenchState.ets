import { ToolExecution } from '../model/Agent';
import { MessageData } from '../model/Conversation';
import { LinuxScript, ScriptSource, linuxQuote } from './LinuxScript';
import { t } from '../model/I18n';
import { LinuxFile } from '../services/LinuxTransfer';
import { ThreadViewModel, ToolExecutionViewModel } from './SessionViewModels';

export interface LinuxCommand extends ScriptSource { session?: string; }

export function linuxDuration(ms: number): string {
  return ms < 1000 ? ms + ' ms' : t('{0} 秒', [(ms / 1000).toFixed(1)]);
}

export function linuxMappings(command: LinuxCommand): string[] {
  const labels: string[] = [];
  if (typeof command.inputPath === 'string') { labels.push(command.inputPath + ' → /work/input'); }
  if (Array.isArray(command.inputPaths)) {
    for (const path of command.inputPaths) { if (typeof path === 'string') { labels.push(path + ' → /work/inputs/' + path); } }
  }
  if (typeof command.outputPath === 'string') { labels.push('/work/output → ' + command.outputPath); }
  if (Array.isArray(command.outputPaths)) {
    for (const path of command.outputPaths) { if (typeof path === 'string') { labels.push('/work/outputs/' + path + ' → ' + path); } }
  }
  return labels;
}

export function linuxRunDetails(text: string): string {
  const command = commandFrom(text);
  const parts: string[] = [];
  if (typeof command.action === 'string') {
    parts.push(t('工具 ID') + '\n' + command.action);
  } else if (typeof command.script === 'string') {
    if (command.skill) { parts.push('Skill\n' + command.skill); }
    parts.push(t('脚本路径') + '\n' + command.script);
  } else if (typeof command.source !== 'string') { return text; }
  parts.push(...linuxMappings(command));
  if (command.args !== undefined) {
    parts.push((command.action ? t('工具调用参数') : 'TINYBOT_ARGS') + '\n' + JSON.stringify(command.args, null, 2));
  }
  return parts.join('\n\n');
}

export function linuxLanguage(command: LinuxCommand): string {
  if (command.action) { return t('Linux 工具'); }
  return command.language === 'python' ? 'Python' : 'Shell';
}

export function linuxInvocation(command: LinuxCommand): string {
  if (command.action) { return t('Linux 工具'); }
  if (command.session === 'terminal') { return t('Linux 终端'); }
  if (!command.language) { return t('运行 Linux 脚本'); }
  const origin = command.skill ? 'Skill' : command.script ? t('工作区') : 'Linux';
  return origin + ' · ' + linuxLanguage(command);
}

export function linuxReceiptQuote(execution: ToolExecutionViewModel): string {
  const command = commandFrom(execution.call.function.arguments);
  const result = resultFrom(execution.output);
  const code = typeof command.source === 'string' ? command.source : commandPreview(execution.call.function.arguments);
  const status = typeof result.exitCode === 'number' ? t('退出码 {0}', [result.exitCode]) : execution.status;
  const output = execution.linuxTranscript || [result.stdout, result.stderr].filter((text: string | undefined) => !!text).join('\n');
  const message = typeof result.error === 'string' && result.error !== 'Tool execution failed' ? result.error : '';
  return linuxQuote(t('帮我分析这次 Linux 执行，说明结果并给出改进建议。'),
    [linuxLanguage(command), command.session === 'terminal' ? t('终端') : t('独立任务'),
      linuxMappings(command).join('\n'), command.args ? JSON.stringify(command.args) : '', code, status, output, message].filter((s: string) => !!s).join('\n'));
}

export interface LinuxResult {
  exitCode?: number;
  stdout?: string;
  stderr?: string;
  truncated?: boolean;
  error?: string;
  outputPath?: string;
  bytes?: number;
  outputs?: LinuxFile[];
}

export function commandFrom(text: string): LinuxCommand {
  try {
    const command = JSON.parse(text) as LinuxCommand;
    if (!command || typeof command !== 'object') { return {}; }
    if (typeof command.script === 'string' && !command.language) { command.language = /\.py$/i.test(command.script) ? 'python' : 'shell'; }
    return command;
  } catch (_) { return {}; }
}

export function commandPreview(text: string): string {
  const command = commandFrom(text);
  if (typeof command.action === 'string') { return command.action; }
  if (typeof command.script === 'string') { return (command.skill ? command.skill + '/' : '') + command.script; }
  const source = command.source;
  return typeof source === 'string' ? source.trimStart().split('\n', 1)[0].slice(0, 120) : '';
}

export function resultFrom(text: string): LinuxResult {
  if (!text) { return {}; }
  try { return (JSON.parse(text) as LinuxResult) || {}; } catch (_) { return { error: text }; }
}

export function linuxArtifacts(text: string): LinuxFile[] {
  const result = resultFrom(text);
  if (result.exitCode !== 0) { return []; }
  const outputs = Array.isArray(result.outputs) ? result.outputs :
    result.outputPath ? [{ path: result.outputPath, bytes: result.bytes ?? 0 } as LinuxFile] : [];
  return outputs.filter((file: LinuxFile) => !!file && typeof file.path === 'string' && !!file.path &&
    Number.isSafeInteger(file.bytes) && file.bytes >= 0).slice(0, 24);
}

export interface LinuxRecord {
  id: string;
  index: number;
  step: number;
  tool: number;
  execution: ToolExecution;
}

// Read raw records. Materializing every chat bubble to find the last few
// receipts would defeat the transcript's lazy rendering on long threads.
export function linuxRecords(records: MessageData[]): LinuxRecord[] {
  const result: LinuxRecord[] = [];
  for (let index = records.length - 1; index >= 0; index--) {
    const message = records[index];
    const steps = message.steps;
    if (!steps) { continue; }
    for (let step = steps.length - 1; step >= 0; step--) {
      const tools = steps[step].tools;
      for (let tool = tools.length - 1; tool >= 0; tool--) {
        const execution = tools[tool];
        if (execution.call.function.name === 'run_linux') {
          result.push({ id: message.id + ':' + step + ':' + tool, index: index, step: step, tool: tool, execution: execution });
          if (result.length === 32) { return result; }
        }
      }
    }
  }
  return result;
}

export interface ManualRun {
  web: boolean;
  path: string;
  threadId: string;
  workspaceId: string;
  execution: ToolExecutionViewModel;
  startedAt: number;
  elapsedMs?: number;
}

@Observed
export class LinuxWorkbenchState {
  threadId: string = '';
  tab: string = 'terminal';
  selected?: ToolExecutionViewModel;
  selectedRun?: ManualRun;
  revision: number = 0;

  workspaceId: string = '';
  script: LinuxScript = new LinuxScript();
  runs: ManualRun[] = [];
  private drafts: Map<string, LinuxScript> = new Map<string, LinuxScript>();

  bind(threadId: string, workspaceId: string = threadId): void {
    if (this.threadId === threadId && this.workspaceId === workspaceId) { return; }
    this.threadId = threadId;
    this.workspaceId = workspaceId;
    this.selected = undefined;
    this.selectedRun = undefined;
    const key = JSON.stringify([threadId, workspaceId]);
    this.script = this.drafts.get(key) ?? new LinuxScript();
    this.drafts.set(key, this.script);
    this.revision++;
  }

  edit(script: LinuxScript): void {
    this.drafts.set(JSON.stringify([this.threadId, this.workspaceId]), script);
    this.script = script;
    this.revision++;
    this.tab = 'script';
  }

  recentRuns(): ManualRun[] {
    return this.runs.filter((run) => run.threadId === this.threadId && run.workspaceId === this.workspaceId);
  }

  // Only the single-file protocol has a guest path independent of the user's
  // filename. This is a suggestion, never permission to replace a disk file.
  suggestOutput(script: LinuxScript, existing: string[]): string {
    if (!script.singleOutput || !script.outputs.trim()) { return ''; }
    const path = script.outputs.trim();
    const used = new Set<string>(existing);
    for (const run of this.recentRuns()) {
      if (run.execution.status !== 'running') { continue; }
      const command = commandFrom(run.execution.call.function.arguments);
      if (command.outputPath) { used.add(command.outputPath); }
      for (const output of command.outputPaths || []) { used.add(output); }
    }
    if (!used.has(path)) { return ''; }
    const dot = path.lastIndexOf('.');
    const extension = dot > path.lastIndexOf('/') + 1 ? path.slice(dot) : '';
    const stem = path.slice(0, path.length - extension.length);
    const suffix = /-([1-9][0-9]{0,6})$/.exec(stem);
    const base = suffix ? stem.slice(0, suffix.index) : stem;
    let n = suffix ? Number(suffix[1]) + 1 : 2;
    while (used.has(base + '-' + n + extension) || script.hasInput(base + '-' + n + extension)) { n++; }
    return base + '-' + n + extension;
  }

  back(): boolean {
    if (this.tab === 'tasks' && this.selected) {
      this.inspect(this.threadId);
      return true;
    }
    if (this.tab === 'script' && (this.script.section || this.script.filesOpen)) {
      if (this.script.section === 'actions' && this.script.toolId) {
        this.script.toolId = '';
        return true;
      }
      this.script.showCode();
      return true;
    }
    return false;
  }

  // ForEach can wrap a row in a new observed object. Resolve manual clicks against
  // local history, never infer replay permission from a chat tool's call ID.
  inspectRun(id: string): void {
    const run = this.recentRuns().find((item) => item.execution.call.id === id);
    if (run) { this.showTask(run.execution, run); }
  }

  start(execution: ToolExecutionViewModel, web: boolean = false, path: string = ''): void {
    const run: ManualRun = { web: web, path: path, threadId: this.threadId, workspaceId: this.workspaceId,
      execution: execution, startedAt: Date.now() };
    this.runs = [run].concat(this.runs);
    this.showTask(execution, run);
  }

  finish(execution: ToolExecutionViewModel): void {
    const run = this.runs.find((item) => item.execution === execution);
    if (run) { run.elapsedMs = Math.max(0, Date.now() - run.startedAt); }
    let completed = 0;
    this.runs = this.runs.filter((run) => run.execution.status === 'running' || ++completed <= 16);
  }

  inspect(threadId: string, execution?: ToolExecutionViewModel): void {
    if (threadId !== this.threadId) { this.bind(threadId); }
    this.showTask(execution);
  }

  private showTask(execution?: ToolExecutionViewModel, run?: ManualRun): void {
    this.selectedRun = run;
    this.selected = execution;
    this.revision++;
    this.tab = 'tasks';
  }

  select(thread: ThreadViewModel, record: LinuxRecord): void {
    if (record.id !== thread.records[record.index]?.id + ':' + record.step + ':' + record.tool) { return; }
    const execution = thread.messageAt(record.index)?.stepViews[record.step]?.tools[record.tool];
    if (execution && execution.call.id === record.execution.call.id) { this.inspect(thread.id, execution); }
  }
}
