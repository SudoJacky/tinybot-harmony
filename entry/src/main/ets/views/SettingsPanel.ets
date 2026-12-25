import { copyData } from '../model/DataCopy';
import { ExperienceSettings } from './ExperienceDialog';
import { PageStyles } from '../common/PageStyles';
import { FrameCallback, LengthMetrics } from '@kit.ArkUI';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { HuaweiAccount } from '../services/HuaweiAccount';
import { t } from '../model/I18n';
import { DEFAULT_SYSTEM_PROMPT } from '../model/SystemPrompt';
import { DEFAULT_COMPACT_PERCENT } from '../model/ContextSettings';
import { searchSettingsSummary } from '../model/SearchEditor';
import { languageName } from './LanguagePanel';
import { BrowserSession } from '../services/BrowserSession';
import { ChatViewModel, SettingsViewModel } from '../viewmodel/ChatViewModel';
import { SettingsToggle } from '../services/SessionContracts';
import { ProviderInfo } from '../model/Provider';
import { ProviderProfile, imageService } from '../model/ProviderProfiles';
import { usesBalanceCredential } from '../model/BalanceSettings';
import { supportsProviderBalance } from '../services/ProviderBalance';
import { balanceProfileDraft } from '../services/ProviderBalanceCache';
import { ProviderBalanceResult } from './ProviderBalanceResult';
import { SettingsOverview } from './SettingsOverview';
import { SettingsSearchItem } from '../model/SettingsSearch';
import { AssistantOptions, defaultAssistantOptions } from '../model/AssistantOptions';
import { Btn, Font, Space, Styles, protocolName } from '../common/Theme';
import { monochromeProviderLogo, providerLogo } from '../common/ProviderBrand';
import { noticeBanner, BottomBar, GroupCard, NavRow, rowDivider, sectionHeading,
  Segmented, settingsGlyph, settingsSwitch } from '../common/Widgets';

class SettingsRevealFrame extends FrameCallback {
  private reveal: () => void;
  constructor(reveal: () => void) { super(); this.reveal = reveal; }
  onIdle(): void { this.reveal(); }
}

@Component
export struct SettingsPanel {
  @StorageProp('tinybot.developer.enabled') private developerEnabled: boolean = false;
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @StorageProp('tinybot.language') private language: string = 'system';
  @Prop presetsOnly: boolean = false;
  @Prop desktop: boolean = false;
  @Prop titled: boolean = false;
  @Prop @Watch('revealSearchTarget') active: boolean = false;
  @Prop @Watch('revealSearchTarget') searchTarget: string = '';
  @Prop viewportId: string = 'settings-items';
  @Prop @Watch('resetScroll') section: string = '';
  @State private assistantDraft: AssistantOptions = defaultAssistantOptions();
  @ObjectLink app: ChatViewModel;
  @ObjectLink settings: SettingsViewModel;
  @ObjectLink browser: BrowserSession;
  @ObjectLink account: HuaweiAccount;
  onAccount: () => void = () => {};
  onOverviewSelect: (item: SettingsSearchItem) => void = () => {};
  onEditProvider: (id: string, preset: string) => void = () => {};
  onAddProvider: () => void = () => {};
  onSkills: () => void = () => {};
  onUserDocument: () => void = () => {};
  onSystemPrompt: () => void = () => {};
  onUsage: () => void = () => {};
  onStorage: () => void = () => {};
  onSandbox: () => void = () => {};
  onModels: () => void = () => {};
  onImageGeneration: () => void = () => {};
  onSearch: () => void = () => {};
  onMail: () => void = () => {};
  onKnowledgeBases: () => void = () => {};
  onBackup: () => void = () => {};
  onAppearance: () => void = () => {};
  onLanguage: () => void = () => {};
  onSupport: (page: string) => void = () => {};
  onTools: (tab: string) => void = () => {};
  private toggleRevisions: Map<SettingsToggle, number> = new Map<SettingsToggle, number>();
  private scroller: Scroller = new Scroller();

  private resetScroll(): void {
    this.scroller.scrollTo({ xOffset: 0, yOffset: 0 });
  }

  private revealSearchTarget(): void {
    if (!this.active || !this.searchTarget) { return; }
    const target = this.searchTarget;
    const ui = this.getUIContext();
    ui.postFrameCallback(new SettingsRevealFrame(() => {
      if (!this.active || this.searchTarget !== target) { return; }
      const rects = ui.getComponentUtils();
      const item = rects.getRectangleById(target);
      const viewport = rects.getRectangleById(this.viewportId);
      if (item.size.height <= 0 || viewport.size.height <= 0) { return; }
      const top = viewport.windowOffset.y + ui.vp2px(Space.md);
      const bottom = viewport.windowOffset.y + viewport.size.height - ui.vp2px(Space.md);
      const delta = item.windowOffset.y < top ? item.windowOffset.y - top : Math.max(0, item.windowOffset.y + item.size.height - bottom);
      if (delta !== 0) { this.scroller.scrollBy(0, ui.px2vp(delta)); }
    }));
  }

  // A brief save leaves the page untouched; a reply, compaction or team run locks it with a notice.
  private blocked(): boolean { return this.app.sharedBusy && !this.app.saving; }
  // Editors need a mutable session; unsaved chat data must be resolved first.
  private canEdit(): boolean { return !this.blocked() && this.app.saveError.length === 0; }
  aboutToAppear(): void { this.resetAssistantDraft(); this.revealSearchTarget(); }

  private resetAssistantDraft(): void {
    this.assistantDraft = copyData(this.app.productivity.options || defaultAssistantOptions());
  }

  private setToggleDraft(kind: SettingsToggle, value: boolean): void {
    if (kind === 'autoMemory') { this.assistantDraft.autoMemory = value; }
    else if (kind === 'readOnly') { this.assistantDraft.readOnly = value; }
    else if (kind === 'saveSummary') { this.assistantDraft.saveSummary = value; }
    else if (kind === 'autoCompact') { this.settings.autoCompact = value; }
    else if (kind === 'newChatOnStartup') { this.settings.newChatOnStartup = value; }
    else if (kind === 'webEnabled') { this.settings.webEnabled = value; }
  }

  private savedToggleValue(kind: SettingsToggle): boolean {
    const options = this.app.productivity.options || defaultAssistantOptions();
    if (kind === 'autoMemory') { return options.autoMemory; }
    if (kind === 'readOnly') { return options.readOnly; }
    if (kind === 'saveSummary') { return options.saveSummary; }
    if (kind === 'autoCompact') { return this.app.config.autoCompact !== false; }
    if (kind === 'newChatOnStartup') { return this.app.config.newChatOnStartup === true; }
    return this.app.extensions.webEnabled;
  }

  // Respond immediately; serialize field changes without locking or resetting unrelated drafts.
  private async saveToggle(kind: SettingsToggle, value: boolean): Promise<void> {
    if (!this.canEdit()) { return; }
    this.setToggleDraft(kind, value);
    const revision = (this.toggleRevisions.get(kind) || 0) + 1;
    this.toggleRevisions.set(kind, revision);
    if (await this.app.setSettingsToggle(kind, value)) { return; }
    // An earlier failure cannot undo a newer click on the same switch.
    if (this.toggleRevisions.get(kind) === revision) { this.setToggleDraft(kind, this.savedToggleValue(kind)); }
    this.getUIContext().getPromptAction().showToast({ systemMaterial: this.appearance.surface, message: this.settings.error });
  }

  private userDocumentPreview(): string {
    const document = (this.app.config.userDocument || '').trim();
    return document.replace(/\s+/g, ' ');
  }

  private imageGenerationSummary(): string {
    const config = this.app.productivity.options?.imageGeneration;
    if (!config) { return ''; }
    const service = imageService(this.app.providerProfiles, config);
    return service ? service.name + ' · ' + this.app.modelDisplayName(config) : t('所选模型不可用');
  }

  private choosePreset(id: string): void {
    this.onEditProvider('', id);
  }

  @Builder
  presetGroup(channel: string) {
    GroupCard() {
      Column() {
        ForEach(this.app.providerPresets.filter((preset: ProviderInfo) =>
          preset.id !== 'openai-compatible' && (preset.channel || '') === channel), (preset: ProviderInfo, index: number) => {
          if (index > 0) { rowDivider() }
          NavRow({ title: preset.name, subtitle: channel || preset.name === protocolName(preset.protocol) ? '' : protocolName(preset.protocol),
            compId: 'preset-' + preset.id, image: providerLogo(preset.id), tintImage: monochromeProviderLogo(preset.id),
            icon: $r('sys.symbol.cloud'), disabled: !this.canEdit(), onTap: () => this.choosePreset(preset.id) })
        }, (preset: ProviderInfo) => preset.id)
      }
    }
  }

  @Builder
  presetsPage() {
    Scroll() {
      Column() {
        GroupCard() {
          NavRow({ title: t('添加自定义服务'), compId: 'add-custom-provider', icon: $r('sys.symbol.plus'), accent: true,
            disabled: !this.canEdit(), onTap: () => this.choosePreset('') })
        }
        sectionHeading({ appearance: this.appearance, title: t('模型服务商') })
        this.presetGroup('')
        sectionHeading({ appearance: this.appearance, title: t('中转服务') })
        this.presetGroup('gateway')
        sectionHeading({ appearance: this.appearance, title: t('订阅服务') })
        this.presetGroup('subscription')
      }.width('100%').padding(Space.page)
    }.width('100%').height('100%').attributeModifier(PageStyles.form).align(Alignment.Top).scrollBar(BarState.Auto)
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
  }

  @Builder
  statusBanners() {
    if (this.blocked()) {
      noticeBanner({ appearance: this.appearance, text: t('有任务正在进行，完成后可修改设置。'), danger: false,
        icon: $r('sys.symbol.clock'), compId: 'settings-busy', margin: { top: Space.sm } })
    }
    if (this.app.saveError.length > 0) {
      noticeBanner({ appearance: this.appearance, text: this.app.saveError, compId: 'settings-save-error', margin: { top: Space.sm } })
    } else if (this.settings.error.length > 0) {
      noticeBanner({ appearance: this.appearance, text: this.settings.error, compId: 'settings-error', margin: { top: Space.sm } })
    } else if (this.app.error.length > 0) {
      noticeBanner({ appearance: this.appearance, text: this.app.error, compId: 'provider-list-error', margin: { top: Space.sm } })
    }
  }

  @Builder
  settingsPage() {
    Scroll(this.scroller) {
      Column() {
        this.statusBanners()
        if (this.section === 'overview') {
          SettingsOverview({ canEdit: this.canEdit(), developer: this.developerEnabled, onSelect: this.onOverviewSelect })
        }
        if (!this.section || this.section === 'account') {
        if (!this.titled) { sectionHeading({ appearance: this.appearance, title: t('账号') }) }
        GroupCard() {
          NavRow({ iconTint: $r('app.color.model_text_ink'), title: t('华为账号'), value: this.account.signedIn ? t('已登录') : t('未登录'),
            icon: $r('sys.symbol.person'), compId: 'open-huawei-account', onTap: this.onAccount })
        }
        }
        if (!this.section || this.section === 'models') {
        if (!this.titled) { sectionHeading({ appearance: this.appearance, title: t('模型与服务') }) }
        GroupCard() {
          Column() {
            ForEach(this.app.providerProfiles, (profile: ProviderProfile) => {
              NavRow({ iconTint: $r('app.color.model_text_ink'), title: profile.name, compId: 'edit-provider-' + profile.id, icon: $r('sys.symbol.cloud'),
                image: providerLogo(profile.presetId || ''), tintImage: monochromeProviderLogo(profile.presetId || ''),
                subtitle: t("{0} · {1} 个模型", [protocolName(profile.protocol), profile.models.length]),
                value: profile.enabled ? '' : t("已停用"), muted: !profile.enabled, disabled: !this.canEdit(),
                onTap: () => this.onEditProvider(profile.id, '') })
              if (profile.enabled && supportsProviderBalance(profile.protocol, profile.baseUrl, profile.balance)) {
                Column() {
                  ProviderBalanceResult({ draft: balanceProfileDraft(profile), profiles: this.app.providerProfiles,
                    active: this.active, disabled: !this.canEdit(), compact: true, scope: JSON.stringify(profile),
                    canQuery: profile.balance?.mode === 'custom' && profile.balance.auth === 'none' ||
                      (usesBalanceCredential(profile.balance) ? !!profile.balanceCredentialAlias : !profile.noApiKey && !!profile.credentialAlias) })
                }.padding({ left: 12, right: 12, bottom: 8 }).width('100%')
              }
              rowDivider(58)
            }, (profile: ProviderProfile) => JSON.stringify(profile))
            NavRow({ iconTint: this.appearance.accent, title: t('添加模型服务'), compId: 'add-provider', icon: $r('sys.symbol.plus'), accent: true,
              disabled: !this.canEdit(), onTap: this.onAddProvider })
            rowDivider(58)
            NavRow({ iconTint: $r('app.color.model_text_ink'), title: t('模型分工与能力'), compId: 'open-model-settings',
              icon: $r('sys.symbol.person_2'), disabled: !this.canEdit(), onTap: () => this.onModels() })
            rowDivider(58)
            NavRow({ iconTint: $r('app.color.model_image_ink'), title: t('图片生成'), subtitle: this.imageGenerationSummary(), compId: 'open-image-generation',
              icon: $r('sys.symbol.picture'), disabled: !this.canEdit(), onTap: this.onImageGeneration })
          }
        }
        }
        if (!this.section || this.section === 'assistant') {
        if (!this.titled) { sectionHeading({ appearance: this.appearance, title: t('助手偏好') }) }
        GroupCard() {
          Column() {
            NavRow({ iconTint: $r('app.color.model_image_ink'), title: t('称呼与回答偏好'), subtitle: this.userDocumentPreview(), compId: 'open-user-document',
              icon: $r('sys.symbol.person_text_rectangle'), disabled: !this.canEdit(), onTap: () => this.onUserDocument() })
            rowDivider(58)
            NavRow({ iconTint: this.appearance.accent, title: t('系统提示词'), compId: 'open-system-prompt',
              icon: $r('sys.symbol.textformat'), disabled: !this.canEdit(), onTap: () => this.onSystemPrompt() })
            rowDivider(58)
            settingsSwitch({ appearance: this.appearance, iconTint: $r('app.color.warning'), title: t('自动保存任务结果'),
              icon: $r('sys.symbol.archivebox'), subtitle: t('把成功的回答归档到工作区的“任务结果”目录。'), compId: 'save-summary',
              isOn: this.assistantDraft.saveSummary, disabled: !this.canEdit(), highlighted: this.searchTarget === 'save-summary',
              onChange: (value: boolean) => this.saveToggle('saveSummary', value) })
          }
        }
        }
        if (!this.section || this.section === 'assistant') {
        sectionHeading({ appearance: this.appearance, title: t('记忆与上下文') })
        GroupCard() {
          Column() {
            settingsSwitch({ appearance: this.appearance, iconTint: $r('app.color.model_image_ink'),
              title: t('自动提取长期记忆'), icon: $r('sys.symbol.wand_and_stars'), compId: 'auto-memory',
              subtitle: t('切换对话、空闲 1 分钟或累计 5 轮时，额外调用模型整理记忆。'),
              isOn: this.assistantDraft.autoMemory, disabled: !this.canEdit(), highlighted: this.searchTarget === 'auto-memory',
              onChange: (value: boolean) => this.saveToggle('autoMemory', value) })
            rowDivider(58)
            NavRow({ iconTint: $r('app.color.model_text_ink'), title: t('管理长期记忆'), compId: 'open-memory',
              value: String(this.app.productivity.memories.length),
              icon: $r('sys.symbol.bookmark_notepad'), disabled: !this.canEdit(), onTap: () => this.onTools('memory') })
            rowDivider(58)
            settingsSwitch({ appearance: this.appearance, iconTint: this.appearance.accent, title: t('自动压缩历史'),
              icon: $r('sys.symbol.list_bullet'), compId: 'auto-compact', isOn: this.settings.autoCompact,
              subtitle: t('上下文占用达到 {0}% 时生成摘要，保留完整记录。', [DEFAULT_COMPACT_PERCENT]),
              disabled: !this.canEdit(), highlighted: this.searchTarget === 'auto-compact',
              onChange: (value: boolean) => this.saveToggle('autoCompact', value) })
          }
        }
        }
        if (!this.section || this.section === 'tools') {
        if (!this.titled) { sectionHeading({ appearance: this.appearance, title: t('工具与权限') }) }
        GroupCard() {
          Column() {
            settingsSwitch({ appearance: this.appearance, iconTint: $r('app.color.warning'), title: t('只读模式'),
              icon: $r('sys.symbol.lock'), subtitle: t('对所有对话生效，阻止修改文件和调用远程工具。'), compId: 'read-only',
              isOn: this.assistantDraft.readOnly, disabled: !this.canEdit(), highlighted: this.searchTarget === 'read-only',
              onChange: (value: boolean) => this.saveToggle('readOnly', value) })
            rowDivider(58)
            settingsSwitch({ appearance: this.appearance, iconTint: $r('app.color.model_text_ink'),
              title: t('允许网页读取与搜索'), icon: $r('sys.symbol.doc_text'), compId: 'web-enabled', isOn: this.settings.webEnabled,
              subtitle: t('不影响模型服务与浏览器权限。'), disabled: !this.canEdit(), highlighted: this.searchTarget === 'web-enabled',
              onChange: (value: boolean) => this.saveToggle('webEnabled', value) })
            rowDivider(58)
            NavRow({ iconTint: this.appearance.accent, title: t('搜索服务'), icon: $r('sys.symbol.magnifyingglass'), subtitle: searchSettingsSummary(this.app.productivity.options?.search), compId: 'open-search-settings',
              disabled: !this.canEdit(), onTap: this.onSearch })
            rowDivider(58)
            NavRow({ iconTint: this.appearance.accent, title: t('邮箱连接'), icon: $r('sys.symbol.envelope'), subtitle: t('只读访问邮件，为助手和卡片提供数据'), compId: 'open-mail-settings', onTap: this.onMail })
            rowDivider(58)
            NavRow({ iconTint: this.appearance.accent, title: t('知识库'), icon: $r('sys.symbol.bookmark_notepad'), subtitle: t('为助手连接可检索的资料源'),
              compId: 'open-knowledge-base-settings', onTap: this.onKnowledgeBases })
            rowDivider(58)
            NavRow({ iconTint: this.appearance.accent, title: t('沙盒管理'), icon: $r('sys.symbol.lock'), compId: 'open-sandbox-management', onTap: this.onSandbox })
            rowDivider(58)
            settingsSwitch({ appearance: this.appearance, iconTint: this.appearance.accent, title: t('应用内浏览器'),
              icon: $r('sys.symbol.worldclock'), compId: 'browser-enabled', isOn: this.browser.policy === 'enabled',
              highlighted: this.searchTarget === 'browser-enabled',
              subtitle: this.browser.policy === 'unset' ? t('尚未设置，首次使用时询问。') : this.browser.policy === 'disabled' ? t('已关闭，助手不会再次请求启用。') : t('允许助手操作网页；你可以随时接管。'),
              disabled: this.browser.permissionSaving || !this.app.ready || this.app.saveError.length > 0,
              onChange: async (value: boolean) => { try { await this.browser.setEnabled(value); }
                catch (error) { this.getUIContext().getPromptAction().showToast({ systemMaterial: this.appearance.surface, message: (error as Error).message }); } } })
            if (this.browser.policy === 'unset') {
              Button(t('不再询问启用')).fontFamily(this.appearance.fontFamily).id('browser-disable-requests').attributeModifier(Btn.textSmall).enabled(!this.browser.permissionSaving)
                .onClick(async () => { try { await this.browser.setEnabled(false); }
                  catch (error) { this.getUIContext().getPromptAction().showToast({ systemMaterial: this.appearance.surface, message: (error as Error).message }); } })
            }
            rowDivider(58)
            NavRow({ iconTint: $r('app.color.model_image_ink'), title: t('技能'), compId: 'open-skills', icon: $r('sys.symbol.wand_and_stars'),
              value: t('{0} 个已启用', [this.app.extensions.skills.filter((skill) => skill.enabled).length]),
              disabled: !this.canEdit(), onTap: () => this.onSkills() })
            rowDivider(58)
            NavRow({ iconTint: this.appearance.accent, title: t('MCP 服务'), compId: 'open-mcp', icon: $r('sys.symbol.connection'),
              disabled: !this.canEdit(), onTap: () => this.onTools('mcp') })
          }
        }
        }
        if (!this.section || this.section === 'appearance') {
        if (!this.titled) { sectionHeading({ appearance: this.appearance, title: t('界面与语言') }) }
        GroupCard() {
          Column() {
            NavRow({ iconTint: $r('app.color.model_image_ink'), title: t('界面与外观'), icon: $r('sys.symbol.paintpalette'),
              compId: 'open-appearance', onTap: () => this.onAppearance() })
            rowDivider(58)
            NavRow({ iconTint: $r('app.color.model_text_ink'), title: t('语言'), icon: $r('sys.symbol.translate'), value: languageName(this.language),
              compId: 'open-language', disabled: !this.canEdit(), onTap: this.onLanguage })
            rowDivider(58)
            Row({ space: Space.xs }) {
              Row({ space: Space.md }) {
                settingsGlyph({ icon: $r('sys.symbol.square_and_pencil'), tint: this.appearance.accent })
                Text(t('启动时打开')).fontFamily(this.appearance.fontFamily).fontSize(Font.body).fontColor($r('app.color.text_primary'))
                  .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              }.layoutWeight(1)
              Segmented({ options: [t('上次会话'), t('新建空会话')], selected: this.settings.newChatOnStartup ? 1 : 0,
                optionIds: ['startup-last-chat', 'startup-new-chat'], compIdPrefix: 'startup-chat',
                controlHeight: 36, trackRadius: 18, labelSize: 12, gap: 2, thumbShadow: false,
                onSelect: (index: number) => {
                  const newChat = index === 1;
                  if (newChat !== this.settings.newChatOnStartup) { this.saveToggle('newChatOnStartup', newChat); }
                } }).width(144).flexShrink(0).enabled(this.canEdit())
            }.id('new-chat-on-startup').width('100%').constraintSize({ minHeight: 56 })
              .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm }).opacity(this.canEdit() ? 1 : 0.4)
              .backgroundColor(this.searchTarget === 'new-chat-on-startup' ? this.appearance.accentTint : Color.Transparent)
          }
        }
        }
        if (!this.section || this.section === 'data') {
        if (!this.titled) { sectionHeading({ appearance: this.appearance, title: t('数据与用量') }) }
        GroupCard() {
          Column() {
            NavRow({ iconTint: this.appearance.accent, title: t('Token 用量'), compId: 'open-usage',
              icon: $r('sys.symbol.clock'), onTap: () => this.onUsage() })
            rowDivider(58)
            NavRow({ iconTint: $r('app.color.model_text_ink'), title: t('存储空间'), compId: 'open-storage', icon: $r('sys.symbol.externaldrive'),
              subtitle: t('查看分类占用并清理缓存'), disabled: !this.canEdit(), onTap: () => this.onStorage() })
            rowDivider(58)
            NavRow({ iconTint: $r('app.color.model_image_ink'), title: t('备份与恢复'), compId: 'open-backup', icon: $r('sys.symbol.folder_badge_plus'),
              disabled: !this.canEdit(), onTap: () => this.onBackup() })
          }
        }
        ExperienceSettings({ highlighted: this.searchTarget === 'experience-plan' }).margin({ top: Space.lg })
        }
        if (!this.section || this.section === 'help') {
        if (!this.titled) { sectionHeading({ appearance: this.appearance, title: t('帮助与关于') }) }
        GroupCard() {
          Column() {
            NavRow({ iconTint: $r('app.color.model_text_ink'), title: t('使用帮助'), icon: $r('sys.symbol.questionmark_circle'), compId: 'open-help', onTap: () => this.onSupport('help') })
            rowDivider(58)
            NavRow({ iconTint: $r('app.color.warning'), title: t('评分和评论'), icon: $r('sys.symbol.star'), compId: 'open-rating', onTap: () => this.onSupport('rating') })
            rowDivider(58)
            NavRow({ iconTint: $r('app.color.model_image_ink'), title: t('关于 Tinybot'), icon: $r('sys.symbol.info_circle'), compId: 'open-about', onTap: () => this.onSupport('about') })
            if (this.developerEnabled) {
              rowDivider(58)
              NavRow({ iconTint: this.appearance.accent, title: t('开发者模式'), icon: $r('sys.symbol.wrench_and_screwdriver'), subtitle: t('性能统计、慢操作与诊断日志'), compId: 'open-developer', onTap: () => this.onSupport('developer') })
            }
          }
        }
        }
      }.padding({ left: Space.page, right: Space.page, top: this.titled ? Space.sm : 0, bottom: Space.xl })
        .width('100%').attributeModifier(PageStyles.form)
    }.id(this.viewportId).height('100%').width('100%').scrollBar(this.desktop ? BarState.Auto : BarState.Off)
      .edgeEffect(this.desktop ? EdgeEffect.None : EdgeEffect.Spring).align(Alignment.Top)
      .fadingEdge(this.section === 'overview' && !this.desktop, { fadingEdgeLength: LengthMetrics.vp(36) })
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
  }
  build() {
    if (this.presetsOnly) { this.presetsPage() }
    else { this.settingsPage() }
  }
}

@Component
export struct UserDocumentPanel {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink app: ChatViewModel;
  @ObjectLink settings: SettingsViewModel;
  onSaved: () => void = () => {};

  build() {
    Column() {
      Column({ space: Space.md }) {
        TextArea({ text: this.settings.userDocument, placeholder: t('例如：\n# 关于我\n请称呼我为…\n\n# 回答偏好\n先给结论，再给必要的例子。') }).fontFamily(this.appearance.fontFamily).id('user-document')
          .attributeModifier(Styles.area).layoutWeight(1)
          .backgroundColor($r('app.color.surface'))
          .enabled(!this.app.sharedBusy && this.app.saveError.length === 0)
          .onChange((value: string) => { this.settings.userDocument = value; })
        if (this.settings.error.length > 0) {
          noticeBanner({ appearance: this.appearance, text: this.settings.error })
        }
      }.layoutWeight(1).padding({ left: Space.page, right: Space.page, top: Space.sm, bottom: Space.md })
      BottomBar() {
        Button(this.app.saving ? t("正在保存…") : t("保存")).fontFamily(this.appearance.fontFamily).id('save-settings').attributeModifier(Btn.primary).width('100%')
          .enabled(!this.app.sharedBusy && this.app.saveError.length === 0)
          .onClick(async () => { if (await this.app.saveSettings()) { this.onSaved(); } })
      }
    }.width('100%').height('100%').attributeModifier(PageStyles.form)
  }
}

@Component
export struct SystemPromptPanel {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink app: ChatViewModel;
  @State private prompt: string = '';
  @State private error: string = '';
  onSaved: () => void = () => {};

  aboutToAppear(): void { this.prompt = this.app.config.customSystemPrompt ?? DEFAULT_SYSTEM_PROMPT; }

  private async save(): Promise<void> {
    if (await this.app.saveSystemPrompt(this.prompt)) { this.onSaved(); }
    else { this.error = this.app.saveError || this.app.error || t('设置未保存，请稍后重试。'); }
  }

  build() {
    Column() {
      Column({ space: Space.md }) {
        TextArea({ text: this.prompt, placeholder: t('留空停用身份和风格提示') })
          .fontFamily(this.appearance.fontFamily).id('system-prompt-text').attributeModifier(Styles.area).layoutWeight(1)
          .backgroundColor($r('app.color.surface')).enabled(!this.app.sharedBusy && !this.app.saveError)
          .onChange((value: string) => { this.prompt = value; })
        if (this.error) { noticeBanner({ appearance: this.appearance, text: this.error }) }
      }.layoutWeight(1).padding({ left: Space.page, right: Space.page, top: Space.sm, bottom: Space.md })
      BottomBar() {
        Row({ space: Space.md }) {
          Button(t('恢复默认')).fontFamily(this.appearance.fontFamily).attributeModifier(Btn.text).id('reset-system-prompt')
            .enabled(!this.app.sharedBusy && this.prompt !== DEFAULT_SYSTEM_PROMPT)
            .onClick(() => { this.prompt = DEFAULT_SYSTEM_PROMPT; })
          Button(this.app.saving ? t('正在保存…') : t('保存')).fontFamily(this.appearance.fontFamily).attributeModifier(Btn.primary)
            .layoutWeight(1).id('save-system-prompt').enabled(!this.app.sharedBusy && !this.app.saveError)
            .onClick(() => this.save())
        }.width('100%')
      }
    }.width('100%').height('100%').attributeModifier(PageStyles.form)
  }
}
