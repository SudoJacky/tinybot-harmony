import { LinuxJobMetrics } from '../model/DiagnosticLog';
import { t } from '../model/I18n';
import { ToolFailure } from '../model/ToolFailure';
import { Cancellation, RunCancelledError } from './Cancellation';

export type LinuxTaskKind = 'script' | 'terminal' | 'web' | 'action' | 'self-test' | 'packages';

export interface LinuxTask {
  id: number;
  threadId: string;
  workspaceId: string;
  callId: string;
  language: string;
  kind: LinuxTaskKind;
  queuedAt: number;
  startedAt?: number;
  metrics?: LinuxJobMetrics;
}

interface Ticket {
  task: LinuxTask;
  signal: Cancellation;
  enter: () => void;
}

// One exchange disk and one job channel. Reserve the next slot synchronously
// before notifying observers so a newly submitted job cannot jump the queue.
export class LinuxQueue {
  private current?: Ticket;
  private waiting: Ticket[] = [];
  private notify: () => void;

  constructor(notify: () => void) { this.notify = notify; }

  get running(): LinuxTask | undefined { return this.current?.task; }
  get queued(): LinuxTask[] { return this.waiting.map((ticket: Ticket) => ticket.task); }
  get stopping(): boolean { return this.current?.signal.cancelled === true; }

  stop(id?: number): void {
    if (id === undefined || id === this.current?.task.id) { this.current?.signal.cancel(); }
    else { this.waiting.find((ticket) => ticket.task.id === id)?.signal.cancel(); }
  }

  private advance(): void {
    this.current = this.waiting.shift();
    this.current?.enter();
    this.notify();
  }

  async run<T>(task: LinuxTask, parent: Cancellation, execute: (signal: Cancellation) => Promise<T>): Promise<T> {
    parent.check();
    // Never defer an approved command to a later, possibly changed, live shell.
    if (this.current && (task.kind === 'web' || this.current.task.kind === 'web')) {
      throw new ToolFailure('BUSY', t('Web 应用需要独占任务通道，请先停止当前任务。'), 'wait_then_check');
    }
    if (this.current && (task.kind === 'terminal' || this.waiting.length >= 16)) {
      throw new ToolFailure('BUSY', t('请等待当前沙盒操作结束。'), 'wait_then_check');
    }
    const signal = new Cancellation();
    const detach = parent.onCancel(() => signal.cancel());
    try {
      await new Promise<void>((resolve, reject) => {
        const ticket: Ticket = { task: task, signal: signal, enter: () => {
          task.startedAt = Date.now();
          resolve();
        } };
        signal.onCancel(() => {
          const index = this.waiting.indexOf(ticket);
          if (index >= 0) {
            this.waiting.splice(index, 1);
            reject(new RunCancelledError());
          }
          this.notify();
        });
        this.waiting.push(ticket);
        if (this.current) { this.notify(); } else { this.advance(); }
      });
      signal.check();
      return await execute(signal);
    } finally {
      detach();
      if (this.current?.task.id === task.id) { this.advance(); }
    }
  }
}
