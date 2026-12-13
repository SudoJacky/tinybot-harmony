import { ToolExecution } from '../model/Agent';
import { MessageData } from '../model/Conversation';
import { LinuxFile } from '../services/LinuxTransfer';
import { ThreadViewModel, ToolExecutionViewModel } from './SessionViewModels';

export interface LinuxCommand {
  language?: string;
  source?: string;
  session?: string;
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
  try { return (JSON.parse(text) as LinuxCommand) || {}; } catch (_) { return {}; }
}

export function commandPreview(text: string): string {
  const source = commandFrom(text).source;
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

@Observed
export class LinuxWorkbenchState {
  threadId: string = '';
  tab: string = 'terminal';
  selected?: ToolExecutionViewModel;
  revision: number = 0;

  bind(threadId: string): void {
    if (this.threadId === threadId) { return; }
    this.threadId = threadId;
    this.selected = undefined;
    this.revision++;
  }

  inspect(threadId: string, execution?: ToolExecutionViewModel): void {
    this.bind(threadId);
    this.selected = execution;
    this.revision++;
    this.tab = 'tasks';
  }

  select(thread: ThreadViewModel, record: LinuxRecord): void {
    const execution = thread.messageAt(record.index)?.stepViews[record.step]?.tools[record.tool];
    if (execution && execution.call.id === record.execution.call.id) { this.inspect(thread.id, execution); }
  }
}
