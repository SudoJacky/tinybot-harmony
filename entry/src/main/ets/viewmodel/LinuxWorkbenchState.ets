import { ToolExecution } from '../model/Agent';
import { MessageData } from '../model/Conversation';
import { LinuxScript, ScriptSource, linuxQuote } from './LinuxScript';
import { LinuxPackageDraft } from './LinuxPackageDraft';
import { t } from '../model/I18n';
import { linuxFileLanguage, linuxLanguageLabel } from '../model/LinuxLanguage';
import { LinuxFile } from '../services/LinuxTransfer';
import { LinuxTask } from '../services/LinuxQueue';
import { linuxProjectDirectory } from '../services/LinuxJobConfig';
import { ThreadViewModel, ToolExecutionViewModel } from './SessionViewModels';

export interface LinuxCommand extends ScriptSource {
  session?: string;
  web?: string;
  hostPort?: number;
  guestPort?: number;
}

export function webLaunch(command: LinuxCommand): boolean {
  return command.web === 'local' || command.web === 'lan';
}

export function workspaceWebTask(task: LinuxTask | undefined, threadId: string, workspaceId: string): LinuxTask | undefined {
  return task?.kind === 'web' && task.threadId === threadId && task.workspaceId === workspaceId ? task : undefined;
}

// A launch receipt is complete as soon as the port opens. Only the runtime
// can tell us whether the server is still running.
export function linuxTaskStatus(execution: ToolExecution, liveCallId: string): string {
  if (execution.status === 'complete' && webLaunch(commandFrom(execution.call.function.arguments))) {
    return liveCallId && execution.call.id === liveCallId ? 'running' : 'interrupted';
  }
  return execution.status;
}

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

export function linuxRunDetails(text: string, run?: ManualRun): string {
  const command = commandFrom(text);
  if (command.web && !webLaunch(command)) { return linuxInvocation(command); }
  const parts: string[] = [];
  if (webLaunch(command) || run?.web) {
    parts.push((run?.web ? t('Web 应用') : linuxInvocation(command)) + '\n' +
      t('访问端口') + ' ' + (run?.hostPort ?? command.hostPort ?? 8080) + ' → ' +
      t('Linux 端口') + ' ' + (run?.guestPort ?? command.guestPort ?? 8000));
  }
  if (run?.path) { parts.push(t('脚本路径') + '\n' + run.path); }
  if (typeof command.action === 'string') {
    parts.push(t('工具 ID') + '\n' + command.action);
  } else if (typeof command.script === 'string') {
    if (command.skill) { parts.push('Skill\n' + command.skill); }
    parts.push(t('脚本路径') + '\n' + command.script);
  } else if (typeof command.source !== 'string') { return text; }
  const directory = linuxProjectDirectory(run?.path || command.script || '');
  if (directory && !command.skill && (command.projectFiles ?? (!!command.script && !command.inputPath && !command.inputPaths))) {
    parts.push(t('自动导入项目文件') + '\n' + directory + '/ → /work/inputs/' + directory + '/');
  }
  parts.push(...linuxMappings(command));
  if (command.args !== undefined) {
    parts.push((command.action ? t('工具调用参数') : 'TINYBOT_ARGS') + '\n' + JSON.stringify(command.args, null, 2));
  }
  return parts.join('\n\n');
}

export function linuxLanguage(command: LinuxCommand): string {
  if (command.action) { return t('Linux 工具'); }
  return linuxLanguageLabel(command.language);
}

export function linuxInvocation(command: LinuxCommand): string {
  if (command.web === 'status') { return t('Web 应用状态'); }
  if (command.web === 'stop') { return t('停止 Web 应用'); }
  if (command.web === 'lan') { return t('局域网启动'); }
  if (command.web === 'local') { return t('本机启动'); }
  if (command.action) { return t('Linux 工具'); }
  if (command.session === 'terminal') { return t('Linux 终端'); }
  if (!command.language) { return t('运行 Linux 脚本'); }
  const origin = command.skill ? 'Skill' : command.script ? t('工作区') : 'Linux';
  return origin + ' · ' + linuxLanguage(command);
}

export function linuxReceiptQuote(execution: ToolExecutionViewModel, run?: ManualRun, transcript?: string): string {
  const command = commandFrom(execution.call.function.arguments);
  const result = resultFrom(execution.output);
  const code = typeof command.source === 'string' ? command.source : commandPreview(execution.call.function.arguments);
  const status = typeof result.exitCode === 'number' ? t('退出码 {0}', [result.exitCode]) : execution.status;
  const output = transcript || execution.linuxTranscript || [result.stdout, result.stderr].filter((text: string | undefined) => !!text).join('\n');
  const message = typeof result.error === 'string' && result.error !== 'Tool execution failed' ? result.error : '';
  return linuxQuote(t('帮我分析这次 Linux 执行，说明结果并给出改进建议。'),
    [linuxLanguage(command), command.session === 'terminal' ? t('终端') : '',
      linuxRunDetails(execution.call.function.arguments, run), command.script || command.action ? '' : code,
      status, output, message].filter((s: string) => !!s).join('\n'));
}

export interface LinuxResult {
  url?: string;
  status?: string;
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
    if (typeof command.script === 'string' && !command.language) { command.language = linuxFileLanguage(command.script); }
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

export interface LinuxImportIssue {
  target: 'inputs' | 'npm' | 'pip';
  message: string;
}

// stderr is user-controlled. It can suggest where to look, never a package
// to add to the manifest or a path to read from the workspace.
export function linuxImportIssue(output: string): LinuxImportIssue | undefined {
  const result = resultFrom(output);
  if (!result.exitCode || typeof result.stderr !== 'string') { return undefined; }
  const python = /ModuleNotFoundError: No module named '([A-Za-z0-9_.]{1,100})'/.exec(result.stderr);
  if (python) { return { target: 'pip', message: t('找不到 Python 模块 {0}，请核对包名。', [python[1]]) }; }
  const asset = /(?:ENOENT: no such file or directory, (?:open|stat)|FileNotFoundError: \[Errno 2\] No such file or directory:) ["'](?:\/work\/)?inputs\/([^'"\r\n]{1,240})["']/.exec(result.stderr);
  if (asset) { return { target: 'inputs', message: t('请检查 {0} 的路径和输入文件。', [asset[1]]) }; }
  const missing = /(?:Could not resolve|Cannot find (?:package|module)) ["']([^'"\r\n]{1,240})["']/.exec(result.stderr);
  if (!missing) { return undefined; }
  const name = missing[1];
  if (/^(\.\.?\/|\/work\/inputs\/)/.test(name)) {
    return { target: 'inputs', message: t('请检查 {0} 的路径和输入文件。', [name]) };
  }
  if (!/^(?:@[a-z0-9._-]+\/)?[a-z0-9][a-z0-9._-]*(?:\/[a-zA-Z0-9._/-]+)?$/.test(name)) { return undefined; }
  const pair = name === 'react-dom/client' || name === 'react-dom' || name === 'react/jsx-runtime';
  return { target: 'npm', message: pair ? t('请同时安装版本匹配的 react 和 react-dom。') :
    t('无法加载 {0}，请检查 npm 依赖。', [name]) };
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
  startedAt: number;
  index: number;
  step: number;
  tool: number;
  execution: ToolExecution;
}

// Read raw records. Materializing every chat bubble to find the last few
// receipts would defeat the transcript's lazy rendering on long threads.
export function linuxRecords(records: MessageData[], callId: string = ''): LinuxRecord[] {
  const result: LinuxRecord[] = [];
  for (let index = records.length - 1; index >= 0; index--) {
    const message = records[index];
    const steps = message.steps;
    if (!steps) { continue; }
    for (let step = steps.length - 1; step >= 0; step--) {
      const tools = steps[step].tools;
      for (let tool = tools.length - 1; tool >= 0; tool--) {
        const execution = tools[tool];
        if (execution.call.function.name === 'run_linux' && (!callId || execution.call.id === callId)) {
          const usage = steps[step].usage;
          const activity = usage?.tools?.find((item) => item.id === execution.call.id);
          result.push({ id: message.id + ':' + step + ':' + tool, index: index, step: step, tool: tool,
            startedAt: activity?.startedAt ?? usage?.startedAt ?? 0, execution: execution });
          if (callId || result.length === 32) { return result; }
        }
      }
    }
  }
  return result;
}

export interface ManualRun {
  web: boolean;
  hostPort?: number;
  guestPort?: number;
  path: string;
  threadId: string;
  workspaceId: string;
  execution: ToolExecutionViewModel;
  startedAt: number;
  elapsedMs?: number;
}

export interface LinuxHistoryItem {
  id: string;
  startedAt: number;
  status: string;
  execution: ToolExecution;
  record?: LinuxRecord;
  run?: ManualRun;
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
  packages: LinuxPackageDraft = new LinuxPackageDraft();
  private libraries: Map<string, LinuxPackageDraft> = new Map<string, LinuxPackageDraft>();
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
    this.packages = this.libraries.get(workspaceId) ?? new LinuxPackageDraft();
    this.libraries.set(workspaceId, this.packages);
    this.revision++;
  }

  edit(script: LinuxScript): void {
    this.drafts.set(JSON.stringify([this.threadId, this.workspaceId]), script);
    this.script = script;
    this.revision++;
    this.tab = 'script';
  }

  openPackages(manager: string = ''): void {
    if (manager && !this.packages.pending && !this.packages.input.trim()) {
      this.packages.manager = manager;
    }
    this.script.error = '';
    this.script.section = this.tab === 'terminal' && !manager ? 'terminal-packages' : 'packages';
    this.tab = 'script';
  }

  recentRuns(): ManualRun[] {
    return this.runs.filter((run) => run.threadId === this.threadId && run.workspaceId === this.workspaceId);
  }

  history(records: MessageData[], liveCallId: string): LinuxHistoryItem[] {
    const rows: LinuxHistoryItem[] = [];
    for (const record of linuxRecords(records)) {
      rows.push({ id: record.id, startedAt: record.startedAt, execution: record.execution, record: record,
        status: linuxTaskStatus(record.execution, liveCallId) });
    }
    for (const run of this.recentRuns()) {
      rows.push({ id: run.execution.call.id, startedAt: run.startedAt, execution: run.execution, run: run, status: run.execution.status });
    }
    return rows.sort((a: LinuxHistoryItem, b: LinuxHistoryItem) => {
      const first = a.status === 'running';
      const second = b.status === 'running';
      return first === second ? b.startedAt - a.startedAt : first ? -1 : 1;
    });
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
      if (this.script.section === 'web-files') {
        this.script.filesOpen = false;
        this.script.section = 'web';
        return true;
      }
      if (this.script.section === 'actions' && this.script.toolId) {
        this.script.toolId = '';
        return true;
      }
      if (this.script.section === 'terminal-packages') { this.tab = 'terminal'; }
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

  inspectWeb(thread: ThreadViewModel, task: LinuxTask): boolean {
    if (thread.id !== this.threadId || !workspaceWebTask(task, this.threadId, this.workspaceId)) { return false; }
    const run = this.recentRuns().find((item) => item.web && item.execution.call.id === task.callId);
    if (run) { this.showTask(run.execution, run); return true; }
    if (thread.activeLinux?.call.id === task.callId) { this.showTask(thread.activeLinux); return true; }
    const record = linuxRecords(thread.records, task.callId)[0];
    if (!record || !webLaunch(commandFrom(record.execution.call.function.arguments))) { return false; }
    this.select(thread, record);
    return this.selected?.call.id === task.callId;
  }

  start(execution: ToolExecutionViewModel, web: boolean = false, path: string = '', hostPort?: number, guestPort?: number): void {
    const run: ManualRun = { web: web, hostPort: hostPort, guestPort: guestPort, path: path, threadId: this.threadId, workspaceId: this.workspaceId,
      execution: execution, startedAt: Date.now() };
    this.runs = [run].concat(this.runs);
    this.showTask(execution, run);
  }

  finish(execution: ToolExecutionViewModel): void {
    const run = this.runs.find((item) => item.execution === execution);
    if (run) { run.elapsedMs = Math.max(0, Date.now() - run.startedAt); }
    // Keep only the most recent offline page, independently of the bounded text history.
    if (execution.previewContent) {
      for (const previous of this.runs) {
        if (previous.execution !== execution) { previous.execution.previewContent = undefined; }
      }
    }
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
