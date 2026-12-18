import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { FinishRun, RunMetrics } from '../model/Usage';
import { AgentTurn } from '../model/Agent';
import { Diagnostics } from '../model/Diagnostics';
import { buildReport, measureTurn, ResponseRating, TurnMetric } from '../model/ExperienceReport';
import { TurnAction } from '../model/ExperienceMetrics';
import { readAppInformation } from './AppInformation';

const JOINED: string = 'local-memory-v4';
const LIMIT: number = 200;
interface MemoryTurn { answerId: string; turn: TurnMetric; }

// Each event is a complete replacement. A future consumer can ignore older revisions.
// No transport is installed. Enabling transmission requires separate informed consent.
export interface TurnEvent {
  schema: number;
  version: string;
  turn: TurnMetric;
}

@Observed
export class ExperiencePlan {
  enabled: boolean = false;
  pending: boolean = false;
  error: string = '';
  private store?: preferences.Preferences;
  private generation: number = 0;
  private version: string = '';
  private recent: MemoryTurn[] = [];
  private observe?: (event: TurnEvent) => void;

  constructor(observe?: (event: TurnEvent) => void) { this.observe = observe; }

  initialize(context: common.Context): void {
    if (this.store) { return; }
    try {
      const store = preferences.getPreferencesSync(context, { name: 'tinybot-experience' });
      const saved = store.getSync('plan', '') as string;
      this.store = store;
      if (saved.startsWith('joined:') || /^turns-v[23]:/.test(saved)) {
        // Remove legacy on-disk reports. Ask once for the expanded local scope.
        store.clearSync();
        store.flushSync();
        this.pending = true;
      } else if (saved === JOINED) {
        this.version = readAppInformation().versionName;
        this.enabled = true;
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
    this.generation++;
    this.recent = [];
    this.enabled = false;
    this.pending = false;
    this.store = undefined;
    this.version = '';
  }

  decide(join: boolean): void {
    const store = this.store;
    if (!store) { throw new Error(this.error || 'Experience preferences unavailable'); }
    const version = join ? readAppInformation().versionName : '';
    const previous = store.getSync('plan', '');
    try {
      store.putSync('plan', join ? JOINED : 'off');
      store.flushSync();
    } catch (error) {
      store.putSync('plan', previous);
      Diagnostics.log('error', 'experience', 'save_failed', undefined, error as Error);
      throw error as Error;
    }
    this.generation++;
    this.recent = [];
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
    if (!this.observe) { return; }
    const event: TurnEvent = { schema: 4, version: this.version, turn: turn };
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
    const start = Date.now();
    return (status: string, turn: AgentTurn, failure?: Error, metrics?: RunMetrics): void => {
      if (!this.enabled || generation !== this.generation) { return; }
      try {
        const result = measureTurn(status, Date.now() - start, turn, failure, metrics);
        result.turnId = util.generateRandomUUID();
        this.recent = this.recent.slice(1 - LIMIT).concat([{ answerId: metrics?.answerId || '', turn: result }]);
        this.emit(result);
      } catch (error) {
        this.error = (error as Error).message;
        Diagnostics.log('error', 'experience', 'count_failed', undefined, error as Error);
      }
    };
  }
}

export const experiencePlan: ExperiencePlan = new ExperiencePlan();
