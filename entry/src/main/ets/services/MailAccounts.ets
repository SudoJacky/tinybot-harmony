import { t } from '../model/I18n';
import { util } from '@kit.ArkTS';
import { MailAccount, mailId, validateMailAccount } from '../model/Mail';
import { CredentialStore } from './CredentialStore';
import { withFileMutation } from './FileMutationQueue';
import { Cancellation } from './Cancellation';
import { Diagnostics } from '../model/Diagnostics';
export interface StoredMailAccount { account: MailAccount; secret: string; revision: string; }
const INDEX: string = 'tinybot-mail-index-v1';
// Only capability flags are shared with the synchronous tool catalog. Execution always rechecks the vault.
const enabledAccounts: Map<string, boolean> = new Map<string, boolean>();
const active: Map<string, Set<Cancellation>> = new Map<string, Set<Cancellation>>();
function accountSettings(account: MailAccount): MailAccount {
  validateMailAccount(account);
  // Project stored records onto the current schema, dropping legacy folder allowlists.
  return { id: account.id, name: account.name, host: account.host, port: account.port, username: account.username,
    enabled: account.enabled, allowBody: account.allowBody };
}
// The account index, settings and authorization codes are all device-local secure assets.
// Backups export these connections only into the account-encrypted credential section.
export class MailAccounts {
  private vault: CredentialStore = new CredentialStore();
  static get hasMail(): boolean { return enabledAccounts.size > 0; }
  static get hasBody(): boolean { return Array.from(enabledAccounts.values()).includes(true); }
  async loadCapabilities(): Promise<void> {
    await withFileMutation(INDEX, async () => {
      const accounts = await this.list();
      enabledAccounts.clear();
      for (const account of accounts) {
        if (account.enabled) { enabledAccounts.set(account.id, account.allowBody); }
      }
    });
  }
  private async ids(): Promise<string[]> {
    const raw = await this.vault.readOptional(INDEX); if (raw === undefined) { return []; }
    const ids = JSON.parse(raw) as string[];
    if (!Array.isArray(ids) || ids.length > 8 || new Set(ids).size !== ids.length) { throw new Error('Invalid saved mailbox index'); }
    ids.forEach((id: string) => mailId(id)); return ids;
  }
  private async index(ids: string[]): Promise<void> {
    if (await this.vault.readOptional(INDEX) === undefined) { await this.vault.write(INDEX, JSON.stringify(ids)); }
    else { await this.vault.update(INDEX, JSON.stringify(ids)); }
  }
  async connection(id: string): Promise<StoredMailAccount> {
    mailId(id); if (!(await this.ids()).includes(id)) { throw new Error('Mailbox connection no longer exists'); }
    const raw = await this.vault.readOptional('tinybot-mail-' + id); if (!raw) { throw new Error('Mailbox connection is unavailable; reconnect in Settings'); }
    const stored = JSON.parse(raw) as StoredMailAccount; stored.account = accountSettings(stored.account);
    if (stored.account.id !== id || typeof stored.secret !== 'string' || !stored.secret || typeof stored.revision !== 'string') { throw new Error('Invalid saved mailbox connection'); }
    return stored;
  }
  async list(): Promise<MailAccount[]> {
    const result: MailAccount[] = [];
    for (const id of await this.ids()) { result.push((await this.connection(id)).account); } return result;
  }
  async backup(): Promise<StoredMailAccount[]> {
    const result: StoredMailAccount[] = [];
    for (const id of await this.ids()) { result.push(await this.connection(id)); }
    return result;
  }
  private revoke(id: string): void { active.get(id)?.forEach((signal: Cancellation) => signal.cancel()); }
  watch(id: string, signal: Cancellation): () => void {
    let signals = active.get(id); if (!signals) { signals = new Set<Cancellation>(); active.set(id, signals); }
    signals.add(signal);
    return () => { signals!.delete(signal); if (!signals!.size) { active.delete(id); } };
  }
  async save(account: MailAccount, secret: string): Promise<void> {
    const settings = accountSettings(account);
    await withFileMutation(INDEX, async () => {
      const ids = await this.ids(), exists = ids.includes(account.id), before = exists ? await this.connection(account.id) : undefined;
      const sameServer = before && before.account.host === account.host && before.account.port === account.port && before.account.username === account.username;
      if (!secret && !sameServer) { throw new Error(t('新增邮箱或更换服务器、账号时，请填写授权码。')); }
      const value: StoredMailAccount = { account: settings, secret: secret || before!.secret, revision: util.generateRandomUUID() };
      if (/[\u0000-\u001f\u007f]/.test(value.secret)) { throw new Error(t('授权码不能包含换行或控制字符。')); }
      const text = JSON.stringify(value);
      if (new util.TextEncoder().encodeInto(text).length > 1024) { throw new Error(t('邮箱设置超出安全存储限制，请检查连接信息。')); }
      if (!exists && ids.length >= 8) { throw new Error(t('最多支持 8 个邮箱连接。')); }
      this.revoke(account.id);
      const alias = 'tinybot-mail-' + account.id;
      if (exists) { await this.vault.update(alias, text); }
      else {
        await this.vault.write(alias, text);
        try { await this.index(ids.concat([account.id])); }
        catch (error) {
          try { await this.vault.remove(alias); } catch (cleanup) { Diagnostics.log('error', 'mail', 'cleanup_failed', {}, cleanup as Error); }
          throw error as Error;
        }
      }
      if (settings.enabled) { enabledAccounts.set(settings.id, settings.allowBody); }
      else { enabledAccounts.delete(settings.id); }
      Diagnostics.log('info', 'mail', 'account_saved', { serverId: account.id, enabled: account.enabled });
    });
  }
  async remove(id: string): Promise<void> {
    mailId(id); await withFileMutation(INDEX, async () => {
      const ids = await this.ids(); this.revoke(id);
      const remaining = ids.filter((value: string) => value !== id);
      if (remaining.length) { await this.index(remaining); }
      else { await this.vault.remove(INDEX); }
      enabledAccounts.delete(id);
      await this.vault.remove('tinybot-mail-' + id);
      Diagnostics.log('info', 'mail', 'account_removed', { serverId: id });
    });
  }
}
