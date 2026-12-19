import { Diagnostics } from '../model/Diagnostics';
import { TurnMetric } from '../model/ExperienceReport';

export interface TurnEvent {
  schema: number;
  version: string;
  turn: TurnMetric;
}

export interface DeliveryResult { status: number; retryAfter?: number; }
export type SendTurn = (body: string, key: string, register: (abort: () => void) => void) => Promise<DeliveryResult>;
interface PendingTurn { event: TurnEvent; key: string; tries: number; }

// Only fields consumed by the statistics service. Never serialize the local report or snapshot.
const FIELDS: string[] = [
  'schema', 'version', 'turn', 'turnId', 'revision', 'status', 'elapsedMs', 'feedback', 'error',
  'task', 'categories', 'selectedSkill', 'harness', 'providerType', 'steps', 'model', 'attempts',
  'tokens', 'input', 'output', 'cached', 'inputTokens', 'outputTokens', 'cachedTokens', 'firstTokenMs',
  'retries', 'calls', 'name', 'skill', 'approvals', 'executionMs', 'argumentId', 'behavior',
  'regenerated', 'edited', 'switchedVersion', 'copied', 'openedFile', 'exportedFile', 'openedPreview',
  'interacted', 'savedMemory'
];

export class ExperienceDelivery {
  private queue: Map<string, PendingTurn> = new Map();
  private running: boolean = false;
  private timer: number = -1;
  private abort?: () => void;
  private stopped: boolean = false;
  private send: SendTurn;
  private failed: () => void;

  constructor(send: SendTurn, failed: () => void) {
    this.send = send;
    this.failed = failed;
  }

  enqueue(event: TurnEvent, key: string): void {
    const id = event.turn.turnId;
    if (this.stopped || !id) { return; }
    if (!this.queue.has(id) && this.queue.size >= 200) {
      this.queue.delete(this.queue.keys().next().value as string);
      this.failure(0);
    }
    this.queue.set(id, { event: event, key: key, tries: 0 });
    this.drain();
  }

  stop(): void {
    this.stopped = true;
    this.queue.clear();
    if (this.timer !== -1) { clearTimeout(this.timer); }
    try { this.abort?.(); }
    catch (error) { Diagnostics.log('warn', 'experience', 'event_failed', undefined, error as Error); }
  }

  private failure(status: number): void {
    Diagnostics.log('warn', 'experience', 'push_failed', { http: status });
    this.failed();
  }

  private async drain(): Promise<void> {
    if (this.stopped || this.running || this.timer !== -1) { return; }
    this.running = true;
    try {
      while (!this.stopped && this.queue.size > 0) {
        const id = this.queue.keys().next().value as string;
        const item = this.queue.get(id)!;
        let result: DeliveryResult = { status: 0 };
        try {
          const body = JSON.stringify(item.event, FIELDS);
          result = await this.send(body, item.key, (abort: () => void) => { this.abort = abort; });
        } catch (error) {
          if (!this.stopped) { Diagnostics.log('warn', 'experience', 'event_failed', undefined, error as Error); }
        } finally { this.abort = undefined; }
        if (this.stopped) { return; }
        const current = this.queue.get(id) === item;
        const status = result.status;
        const retryable = status === 0 || status === 408 || status === 429 || status >= 500;
        if (current && (status === 200 || !retryable || ++item.tries >= 3)) {
          this.queue.delete(id);
          if (status !== 200) { this.failure(status); }
        }
        if (retryable && this.queue.size) {
          const delay = result.retryAfter || (item.tries > 1 ? 15000 : 2000);
          this.timer = setTimeout(() => { this.timer = -1; this.drain(); }, delay);
          return;
        }
      }
    } finally { this.running = false; }
  }
}
