import { AppearanceStyle } from '../common/AppearanceStyle';
import { PageStyles } from '../common/PageStyles';
import { util } from '@kit.ArkTS';
import { Motion, Btn, Space, Styles } from '../common/Theme';
import { noticeBanner, GroupCard, NavRow, rowDivider, settingsSwitch, BottomBar, emptyState } from '../common/Widgets';
import { MailAccount } from '../model/Mail';
import { t } from '../model/I18n';
import { Diagnostics } from '../model/Diagnostics';
import { MailAccounts } from '../services/MailAccounts';
import { MailService } from '../services/MailService';
import { Cancellation } from '../services/Cancellation';

export interface MailEditorRoute {
  account?: MailAccount;
  onChanged: () => void;
}

@Component
export struct MailSettingsPanel {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @StorageProp('tinybot.foreground') @Watch('activityChanged') private foreground: boolean = true;
  @State private accounts: MailAccount[] = [];
  editor?: MailEditorRoute;
  onEdit: (request: MailEditorRoute) => void = () => {};
  onRemoved: () => void = () => {};
  @State private accountId: string = '';
  @State private name: string = '';
  @State private host: string = '';
  @State private port: string = '993';
  @State private username: string = '';
  @State private secret: string = '';
  @State private accessEnabled: boolean = false;
  @State private allowBody: boolean = false;
  @State private busy: boolean = false;
  @State private error: string = '';
  @State private notice: string = '';
  private cancellation: Cancellation = new Cancellation();
  private mounted: boolean = false;
  private store: MailAccounts = new MailAccounts();
  aboutToAppear(): void {
    this.mounted = true;
    if (this.editor) { this.edit(this.editor.account); } else { this.reload(); }
  }
  aboutToDisappear(): void { this.mounted = false; this.cancellation.cancel(); this.secret = ''; }
  private activityChanged(): void { if (!this.foreground) { this.cancellation.cancel(); this.secret = ''; } }
  private async reload(): Promise<void> {
    try { const accounts = await this.store.list(); if (this.mounted) { this.accounts = accounts; this.error = ''; } }
    catch (error) { this.report(error as Error); }
  }
  private report(error: Error): void {
    if (this.mounted) { this.error = error.message; }
    Diagnostics.log('error', 'mail', 'settings_failed', {}, error);
  }
  private edit(account?: MailAccount): void {
    this.accountId = account?.id || ''; this.name = account?.name || ''; this.host = account?.host || '';
    this.port = String(account?.port || 993); this.username = account?.username || '';
    this.accessEnabled = account?.enabled === true; this.allowBody = account?.allowBody === true;
    this.secret = ''; this.error = ''; this.notice = '';
  }
  private async save(check: boolean): Promise<void> {
    if (this.busy || !this.foreground) { return; } this.busy = true; this.error = ''; this.notice = ''; this.cancellation = new Cancellation();
    const cancellation = this.cancellation;
    try {
      const account: MailAccount = { id: this.accountId || util.generateRandomUUID(), name: this.name.trim(), host: this.host.trim().toLowerCase(), port: Number(this.port),
        username: this.username.trim(), enabled: this.accessEnabled, allowBody: this.allowBody };
      await this.store.save(account, this.secret);
      this.secret = ''; this.accountId = account.id;
      this.editor?.onChanged();
      cancellation.check(); this.notice = t('邮箱连接已保存');
      if (check) {
        const snapshot = await new MailService(this.store).query({ accountId: account.id, folder: 'INBOX', limit: 1 }, cancellation);
        cancellation.check(); this.notice = t('连接成功：收件箱 {0} 封邮件，{1} 封未读', [snapshot.total, snapshot.unread]);
      }
    } catch (error) { if (!cancellation.cancelled) { this.report(error as Error); } }
    finally { this.secret = ''; this.busy = false; }
  }
  private async remove(): Promise<void> {
    if (this.busy || !this.accountId) { return; } this.busy = true; this.error = ''; this.notice = '';
    try {
      await this.store.remove(this.accountId);
      this.secret = '';
      this.editor?.onChanged();
      if (this.mounted) { this.onRemoved(); }
    } catch (error) { this.report(error as Error); } finally { this.busy = false; }
  }
  @Builder
  editorFields() {
    Column({ space: Space.md }) {
      GroupCard() {
        Column({ space: Space.sm }) {
          Text(t('连接名称')).fontFamily(this.appearance.fontFamily).fontSize(13).fontColor($r('app.color.text_secondary')).width('100%')
          TextInput({ text: this.name, placeholder: t('连接名称，例如工作邮箱') })
            .fontFamily(this.appearance.fontFamily).attributeModifier(Styles.input).id('mail-name')
            .onChange((value: string) => { this.name = value; })
          Text(t('IMAP 服务器')).fontFamily(this.appearance.fontFamily).fontSize(13).fontColor($r('app.color.text_secondary')).width('100%')
          TextInput({ text: this.host, placeholder: 'imap.example.com' })
            .fontFamily(this.appearance.fontFamily).attributeModifier(Styles.input).id('mail-host')
            .onChange((value: string) => { this.host = value; })
          Text(t('TLS 端口')).fontFamily(this.appearance.fontFamily).fontSize(13).fontColor($r('app.color.text_secondary')).width('100%')
          TextInput({ text: this.port, placeholder: t('TLS 端口，通常为 993') }).type(InputType.Number)
            .fontFamily(this.appearance.fontFamily).attributeModifier(Styles.input).id('mail-port')
            .onChange((value: string) => { this.port = value; })
          Text(t('邮箱登录账号')).fontFamily(this.appearance.fontFamily).fontSize(13).fontColor($r('app.color.text_secondary')).width('100%')
          TextInput({ text: this.username, placeholder: t('邮箱登录账号') })
            .fontFamily(this.appearance.fontFamily).attributeModifier(Styles.input).id('mail-username')
            .onChange((value: string) => { this.username = value; })
          Text(t('授权码或应用专用密码')).fontFamily(this.appearance.fontFamily).fontSize(13).fontColor($r('app.color.text_secondary')).width('100%')
          TextInput({ text: this.secret, placeholder: this.accountId ? t('已保存，输入可替换') : t('邮箱授权码或应用专用密码') })
            .type(InputType.Password).showPasswordIcon(true).copyOption(CopyOptions.None)
            .fontFamily(this.appearance.fontFamily).attributeModifier(Styles.input).id('mail-secret')
            .onChange((value: string) => { this.secret = value; })
        }.width('100%').padding(Space.lg)
      }
      GroupCard() {
        Column() {
          settingsSwitch({ appearance: this.appearance, title: t('允许助手和卡片读取邮件'), subtitle: t('邮件标题和发件人可发送给当前模型。'),
            glyph: 'open-mail-settings', isOn: this.accessEnabled,
            onChange: (value: boolean) => { this.accessEnabled = value; } })
          rowDivider(Space.lg, Space.lg)
          settingsSwitch({ appearance: this.appearance, title: t('允许读取邮件正文'), subtitle: t('开启后，助手可按任务需要读取正文并发送给当前模型。'),
            glyph: 'open-release-notes', isOn: this.allowBody,
            onChange: (value: boolean) => { this.allowBody = value; } })
        }
      }
      Text(t('请在邮箱服务商处开启 IMAP，获取授权码，并使用 TLS 端口。'))
        .fontFamily(this.appearance.fontFamily).fontSize(12).lineHeight(18).fontColor($r('app.color.text_secondary'))

      if (this.accountId) { Button(t('移除邮箱连接')).attributeModifier(Btn.textSmall).fontColor($r('app.color.danger')).id('mail-remove').onClick(() => { this.remove(); }) }
    }.enabled(!this.busy).width('100%')
  }
  build() {
    Column() {
      if (this.error) { Column() {
        noticeBanner({ appearance: this.appearance, text: this.error, compId: 'mail-error' })
      }.width('100%').padding({ left: Space.page, right: Space.page, top: Space.sm }) }
      if (this.notice) { Column() {
        noticeBanner({ appearance: this.appearance, text: this.notice, danger: false, compId: 'mail-notice' })
      }.width('100%').padding({ left: Space.page, right: Space.page, top: Space.sm }) }
      Scroll() {
        Column({ space: Space.md }) {
          if (this.editor) { this.editorFields() }
          else {
            GroupCard() {
              if (this.accounts.length === 0) {
                emptyState({ appearance: this.appearance, glyph: 'open-mail-settings', title: t('还没有邮箱连接'),
                  caption: t('连接邮箱后，可让助手读取未读数量和邮件。') })
              } else {
                ForEach(this.accounts, (account: MailAccount, index: number) => {
                  if (index > 0) { rowDivider(Space.lg, Space.lg) }
                  NavRow({ title: account.name, subtitle: account.username, value: account.enabled ? t('已启用') : t('已停用'),
                    glyph: 'open-mail-settings', onTap: () => this.onEdit({ account: account, onChanged: () => this.reload() }) })
                }, (account: MailAccount, index: number) => index + JSON.stringify(account))
              }
            }
          }
          if (this.busy) { LoadingProgress().width(28).height(28).transition(Motion.loadingExit) }
        }.width('100%').padding({ left: Space.page, right: Space.page, top: Space.sm, bottom: Space.xl })
      }.layoutWeight(1).width('100%').align(Alignment.Top)
      BottomBar() {
        if (this.editor) {
          Row({ space: Space.md }) {
            Button(t('保存')).attributeModifier(Btn.primary).layoutWeight(1).id('mail-save').onClick(() => { this.save(false); })
            Button(t('保存并检查连接')).attributeModifier(Btn.tonal).height(48).layoutWeight(2).id('mail-test')
              .enabled(this.accessEnabled).onClick(() => { this.save(true); })
          }.width('100%').enabled(!this.busy)
        } else {
          Button(t('添加邮箱连接')).attributeModifier(Btn.primary).width('100%').id('mail-add').enabled(!this.busy)
            .onClick(() => this.onEdit({ onChanged: () => this.reload() }))
        }
      }
    }.height('100%').width('100%').attributeModifier(PageStyles.form).backgroundColor($r('app.color.page_background'))
  }
}
