import { savePreference } from './PreferenceWrite';
import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { ONBOARDING_STEP_KEY } from '../model/Onboarding';

// Installation-local UI history, independent of conversations and exported backups.
export class OnboardingPreferences {
  private store: preferences.Preferences;
  constructor(context: common.Context) {
    this.store = preferences.getPreferencesSync(context, { name: 'tinybot-ui' });
  }
  resumeStep(candidate: boolean): number {
    if (this.completed()) { return 0; }
    const step = this.checkpoint();
    return step || (candidate ? 1 : 0);
  }
  begin(): void {
    if (!this.completed() && this.checkpoint() === 0) { savePreference(this.store, ONBOARDING_STEP_KEY, 1); }
  }
  reach(step: number): void {
    const previous = this.checkpoint();
    if (!this.completed() && previous > 0 && step > previous) { savePreference(this.store, ONBOARDING_STEP_KEY, step); }
  }
  complete(): void {
    if (!this.completed()) { savePreference(this.store, 'onboardingComplete', true); }
  }
  private completed(): boolean { return this.store.getSync('onboardingComplete', false) === true; }
  private checkpoint(): number {
    const step = this.store.getSync(ONBOARDING_STEP_KEY, 0);
    return typeof step === 'number' && Number.isInteger(step) && step >= 1 && step <= 4 ? step : 0;
  }
}
