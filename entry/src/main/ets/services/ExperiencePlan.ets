import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { FinishRun, RunMetrics } from '../model/Usage';
import { AgentTurn } from '../model/Agent';
import { Diagnostics } from '../model/Diagnostics';
import { measureTurn, ResponseRating, TurnMetric } from '../model/ExperienceReport';
import { TurnAction } from '../model/ExperienceMetrics';
import { readAppInformation } from './AppInformation';
import { ExperienceDelivery, SendTurn, TurnEvent } from './ExperienceDelivery';
import { t } from '../model/I18n';

const SHARING: string = 'push-summary-v1';
const LIMIT: number = 200;
interface MemoryTurn { answerId: string; turn: TurnMetric; key: string; }

@Observed
export class ExperiencePlan {
  enabled: boolean = false;
  uploadError: string = '';
  private send?: SendTurn;
  private delivery?: ExperienceDelivery;
  pending: boolean = false;
  error: string = '';
  private store?: preferences.Preferences;
  private version: string = '';
  private recent: MemoryTurn[] = [];

  initialize(context: common.Context, send: SendTurn): void {
    if (this.store) { return; }
    this.send = send;
    try {
      const store = preferences.getPreferencesSync(context, { name: 'tinybot-experience' });
      const saved = store.getSync('plan', '') as string;
      this.store = store;
      if (saved.startsWith('joined:') || /^turns-v[23]:/.test(saved)) {
        // Legacy reports were local only. Never infer consent to upload them.
        store.clearSync();
        store.flushSync();
        this.pending = true;
      } else if (saved === SHARING) {
        this.version = readAppInformation().versionName;
        this.startDelivery(send);
      } else if (saved === '' || saved === 'local-memory-v4') { this.pending = true; }
      else if (saved === 'off') { this.pending = false; }
      else { throw new Error('Invalid experience consent'); }
      this.error = '';
    } catch (error) {
      this.suspend();
      this.error = (error as Error).message;
      Diagnostics.log('error', 'experience', 'load_failed', undefined, error as Error);
    }
  }

  suspend(): void {
    this.stopDelivery();
    this.send = undefined;
    this.pending = false;
    this.store = undefined;
  }

  private stopDelivery(): void {
    this.delivery?.stop();
    this.delivery = undefined;
    this.enabled = false;
    this.uploadError = '';
    this.recent = [];
    this.version = '';
  }

  private startDelivery(send: SendTurn): void {
    this.delivery = new ExperienceDelivery(send, () => {
      this.uploadError = t('部分体验统计未能上传。');
    });
    this.enabled = true;
  }

  decide(join: boolean): void {
    const store = this.store;
    const send = this.send;
    if (!store || !send) { throw new Error(this.error || 'Experience preferences unavailable'); }
    const version = join ? readAppInformation().versionName : '';
    const previous = store.getSync('plan', '') as string;
    try {
      store.putSync('plan', join ? SHARING : 'off');
      store.flushSync();
    } catch (error) {
      if (previous) { store.putSync('plan', previous); } else { store.deleteSync('plan'); }
      Diagnostics.log('error', 'experience', 'save_failed', undefined, error as Error);
      throw error as Error;
    }
    this.stopDelivery();
    if (join) {
      this.version = version;
      this.startDelivery(send);
    }
    this.pending = false;
    this.error = '';
  }

  private find(id: string): MemoryTurn | undefined {
    if (!this.enabled || !id) { return undefined; }
    return this.recent.find((item) => item.answerId === id);
  }

  feedback(id: string): ResponseRating | '' | undefined {
    const item = this.find(id);
    return item ? item.turn.feedback || '' : undefined;
  }

  rate(id: string, rating: ResponseRating): void {
    const item = this.find(id);
    if (!item) { throw new Error('Response no longer available'); }
    const turn = item.turn;
    turn.feedback = turn.feedback === rating ? undefined : rating;
    this.recent = this.recent.slice();
    this.emit(item);
  }

  action(id: string, action: TurnAction): void {
    const item = this.find(id);
    if (!item) { return; }
    const turn = item.turn;
    const behavior: Record<string, number> = turn.behavior || {};
    behavior[action] = (behavior[action] || 0) + 1;
    turn.behavior = behavior;
    this.emit(item);
  }

  private emit(item: MemoryTurn): void {
    const turn = item.turn;
    turn.revision = (turn.revision || 0) + 1;
    const event: TurnEvent = { schema: 4, version: this.version, turn: turn };
    this.delivery?.enqueue(event, item.key);
  }

  begin(): FinishRun | undefined {
    const delivery = this.delivery;
    if (!delivery) { return undefined; }
    const start = Date.now();
    return (status: string, turn: AgentTurn, failure?: Error, metrics?: RunMetrics): void => {
      if (delivery !== this.delivery) { return; }
      try {
        const result = measureTurn(status, Date.now() - start, turn, failure, metrics);
        result.turnId = util.generateRandomUUID();
        const item: MemoryTurn = { answerId: metrics?.answerId || '', turn: result, key: util.generateRandomUUID() };
        this.recent = this.recent.slice(1 - LIMIT).concat([item]);
        this.emit(item);
      } catch (error) {
        this.error = (error as Error).message;
        Diagnostics.log('error', 'experience', 'count_failed', undefined, error as Error);
      }
    };
  }
}

export const experiencePlan: ExperiencePlan = new ExperiencePlan();
