import { ProviderProfile } from '../model/ProviderProfiles';
import { PanelInputs } from '../model/PanelContract';
import { t } from '../model/I18n';
import { BalanceAmount, ProviderBalance, queryProviderBalance, supportsProviderBalance } from './ProviderBalance';
import { BalanceQueryState, balanceProfileDraft, providerBalanceCache } from './ProviderBalanceCache';
import { Cancellation } from './Cancellation';

export interface BalancePanelAccount { id: string; name: string; presetId?: string; }
export interface BalancePanelData {
  accounts: BalancePanelAccount[]; providerId: string; providerName: string;
  amounts: BalanceAmount[]; checkedAt: number; available?: boolean; notice?: string;
}
function identity(profile: ProviderProfile): string {
  return JSON.stringify([profile.protocol, profile.baseUrl, profile.credentialAlias, profile.noApiKey,
    profile.balanceCredentialAlias, profile.balance, profile.enabled]);
}

// Only the native composition root installs profiles. HTML and agent tools receive metadata/results, never credentials.
export class ProviderBalanceSource {
  private static profiles: ProviderProfile[] = [];
  static configure(profiles: ProviderProfile[]): void {
    ProviderBalanceSource.profiles = JSON.parse(JSON.stringify(profiles)) as ProviderProfile[];
  }
  static accounts(profiles: ProviderProfile[] = ProviderBalanceSource.profiles): BalancePanelAccount[] {
    return profiles.filter((profile) => profile.enabled &&
      supportsProviderBalance(profile.protocol, profile.baseUrl, profile.balance))
      .map((profile): BalancePanelAccount => ({ id: profile.id, name: profile.name, presetId: profile.presetId }));
  }
  static async read(ids: string[], inputs: PanelInputs, cancellation: Cancellation,
    loadProfiles?: () => Promise<ProviderProfile[]>): Promise<BalancePanelData> {
    cancellation.check();
    const selected = inputs['providerId'];
    if (typeof selected !== 'string' || !ids.includes(selected)) { throw new Error(t('请选择卡片允许查询的模型服务。')); }
    const profiles = loadProfiles ? await loadProfiles() : ProviderBalanceSource.profiles;
    const accounts = ProviderBalanceSource.accounts(profiles).filter((account) => ids.includes(account.id));
    const profile = profiles.find((item) => item.id === selected);
    if (!profile || !accounts.some((account) => account.id === selected)) { throw new Error(t('此模型服务已移除、停用或未配置余额查询。')); }
    const scope = identity(profile);
    const result = loadProfiles ? await queryProviderBalance(balanceProfileDraft(profile), profiles, cancellation) :
      await ProviderBalanceSource.queryCached(profile);
    cancellation.check();
    const latest = loadProfiles ? await loadProfiles() : ProviderBalanceSource.profiles;
    const current = latest.find((item) => item.id === selected);
    if (!current || identity(current) !== scope) { throw new Error(t('余额查询配置已改变，请重新刷新。')); }
    const data: BalancePanelData = { accounts: accounts, providerId: profile.id, providerName: profile.name,
      amounts: result.amounts, checkedAt: result.checkedAt, available: result.available, notice: result.notice };
    return JSON.parse(JSON.stringify(data)) as BalancePanelData;
  }
  private static async queryCached(profile: ProviderProfile): Promise<ProviderBalance> {
    let state: BalanceQueryState = { error: '', loading: true };
    const unsubscribe = providerBalanceCache.subscribe(profile, (next: BalanceQueryState) => { state = next; });
    try {
      await providerBalanceCache.refresh(profile, true);
      if (state.error) { throw new Error(state.error); }
      if (!state.result || state.loading) { throw new Error(t('余额查询未完成，请重新刷新。')); }
      return state.result;
    } finally { unsubscribe(); }
  }
}
