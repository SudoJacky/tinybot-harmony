import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { FinishRun, RunMetrics } from '../model/Usage';
import { AgentTurn } from '../model/Agent';
import { Diagnostics } from '../model/Diagnostics';
import { buildReport, measureTurn, ResponseRating, TurnMetric } from '../model/ExperienceReport';
import { TurnAction } from '../model/ExperienceMetrics';
import { readAppInformation } from './AppInformation';
import { ExperienceDelivery, SendTurn, TurnEvent } from './ExperienceDelivery';
import { t } from '../model/I18n';

const JOINED: string = 'local-memory-v4';
const SHARING: string = 'push-summary-v1';
const LIMIT: number = 200;
interface MemoryTurn { answerId: string; turn: TurnMetric; key?: string; }

@Observed
export class ExperiencePlan {
  enabled: boolean = false;
  sharing: boolean = false;
  uploadError: string = '';
  private send?: SendTurn;
  private delivery?: ExperienceDelivery;
  pending: boolean = false;
  error: string = '';
  private store?: preferences.Preferences;
  private generation: number = 0;
  private version: string = '';
  private recent: MemoryTurn[] = [];
  private observe?: (event: TurnEvent) => void;

  constructor(observe?: (event: TurnEvent) => void) { this.observe = observe; }

  initialize(context: common.Context, send?: SendTurn): void {
    if (this.store) { return; }
    this.send = send;
    try {
      const store = preferences.getPreferencesSync(context, { name: 'tinybot-experience' });
      const saved = store.getSync('plan', '') as string;
      this.store = store;
      if (saved.startsWith('joined:') || /^turns-v[23]:/.test(saved)) {
        // Remove legacy on-disk reports. Ask once for the expanded local scope.
        store.clearSync();
        store.flushSync();
        this.pending = true;
      } else if (saved === JOINED || saved === SHARING) {
        this.version = readAppInformation().versionName;
        this.enabled = true;
        this.configureDelivery(saved === SHARING);
      } else if (saved === '' || saved === 'off') { this.pending = saved === ''; }
      else { throw new Error('Invalid experience consent'); }
      this.error = '';
    } catch (error) {
      this.suspend();
      this.error = (error as Error).message;
      Diagnostics.log('error', 'experience', 'load_failed', undefined, error as Error);
    }
  }

  suspend(): void {
    this.configureDelivery(false);
    this.send = undefined;
    this.generation++;
    this.recent = [];
    this.enabled = false;
    this.pending = false;
    this.store = undefined;
    this.version = '';
  }

  private configureDelivery(value: boolean): void {
    this.delivery?.stop();
    this.delivery = undefined;
    this.sharing = false;
    this.uploadError = '';
    for (const item of this.recent) { item.key = undefined; }
    if (value && this.send) {
      this.delivery = new ExperienceDelivery(this.send, () => {
        this.uploadError = t('部分体验统计未能上传，本地报告仍可导出。');
      });
      this.sharing = true;
    }
  }

  decide(join: boolean, share: boolean = false): void {
    const store = this.store;
    if (!store) { throw new Error(this.error || 'Experience preferences unavailable'); }
    if (share && (!join || !this.send)) { throw new Error('Experience upload unavailable'); }
    const version = join ? readAppInformation().versionName : '';
    const previous = store.getSync('plan', '');
    try {
      store.putSync('plan', share ? SHARING : join ? JOINED : 'off');
      store.flushSync();
    } catch (error) {
      store.putSync('plan', previous);
      Diagnostics.log('error', 'experience', 'save_failed', undefined, error as Error);
      throw error as Error;
    }
    if (!this.enabled || !join) {
      this.generation++;
      this.recent = [];
    }
    this.configureDelivery(share);
    this.version = version;
    this.enabled = join;
    this.pending = false;
    this.error = '';
  }

  private find(id: string): TurnMetric | undefined {
    if (!this.enabled || !id) { return undefined; }
    return this.recent.find((item) => item.answerId === id)?.turn;
  }

  feedback(id: string): ResponseRating | '' | undefined {
    const turn = this.find(id);
    return turn ? turn.feedback || '' : undefined;
  }

  rate(id: string, rating: ResponseRating): void {
    const turn = this.find(id);
    if (!turn) { throw new Error('Response no longer available'); }
    turn.feedback = turn.feedback === rating ? undefined : rating;
    this.recent = this.recent.slice();
    this.emit(turn);
  }

  action(id: string, action: TurnAction): void {
    const turn = this.find(id);
    if (!turn) { return; }
    const behavior: Record<string, number> = turn.behavior || {};
    behavior[action] = (behavior[action] || 0) + 1;
    turn.behavior = behavior;
    this.emit(turn);
  }

  private emit(turn: TurnMetric): void {
    turn.revision = (turn.revision || 0) + 1;
    const event: TurnEvent = { schema: 4, version: this.version, turn: turn };
    if (this.delivery) {
      const key = this.recent.find((item) => item.turn.turnId === turn.turnId)?.key;
      if (key) { this.delivery.enqueue(event, key); }
    }
    if (!this.observe) { return; }
    try { this.observe(JSON.parse(JSON.stringify(event)) as TurnEvent); }
    catch (error) {
      this.error = (error as Error).message;
      Diagnostics.log('error', 'experience', 'event_failed', undefined, error as Error);
    }
  }

  // Only called by an explicit export action.
  exportText(): string {
    if (!this.enabled) { throw new Error('Experience plan disabled'); }
    return JSON.stringify(buildReport(this.version, this.recent.map((item) => item.turn)), null, 2);
  }

  begin(): FinishRun | undefined {
    if (!this.enabled) { return undefined; }
    const generation = this.generation;
    const delivery = this.delivery;
    const start = Date.now();
    return (status: string, turn: AgentTurn, failure?: Error, metrics?: RunMetrics): void => {
      if (!this.enabled || generation !== this.generation) { return; }
      try {
        const result = measureTurn(status, Date.now() - start, turn, failure, metrics);
        result.turnId = util.generateRandomUUID();
        // Only turns begun and completed under the same upload consent may be sent or revised.
        const key = delivery && delivery === this.delivery ? util.generateRandomUUID() : undefined;
        this.recent = this.recent.slice(1 - LIMIT).concat([{ answerId: metrics?.answerId || '', turn: result, key: key }]);
        this.emit(result);
      } catch (error) {
        this.error = (error as Error).message;
        Diagnostics.log('error', 'experience', 'count_failed', undefined, error as Error);
      }
    };
  }
}

export const experiencePlan: ExperiencePlan = new ExperiencePlan();
