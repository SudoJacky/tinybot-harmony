import { showNotice } from '../common/Toast';
import { ExperienceDialog } from '../views/ExperienceDialog';
import { experiencePlan } from '../services/ExperiencePlan';
import { pushExperienceTurn } from '../services/ExperienceHttp';
import { LinuxWebOptions } from '../services/LinuxWeb';
import { DeviceGroup } from '../services/DeviceGroup';
import { CollaborationHistoryEntry, GroupDevice } from '../model/DeviceCollaboration';
import { deviceFormIcon, IS_PC, localDeviceIcon } from '../common/DeviceForm';
import { CollaborationHistory } from '../services/CollaborationHistory';
import { CollaborationChatViewModel } from '../viewmodel/CollaborationChatViewModel';
import { chevronGlyph } from '../common/Chevron';
import lazy { DeviceGroupPanel } from '../views/DeviceGroupPanel';
import { ShuffleLoader } from '../common/ShuffleLoader';
import { AppData } from '../model/Conversation';
import { ConversationShareData, sharingMessages } from '../model/ConversationShare';
import lazy { ConversationSharePanel } from '../views/ConversationSharePanel';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { searchPill } from '../common/SearchPill';
import { chatShortcuts, NavigationShortcut } from '../common/KeyboardShortcuts';
import { KeyboardShortcutsDialog } from '../views/KeyboardShortcutsDialog';
import lazy { DesktopCommandDialog } from '../views/DesktopCommandDialog';
import { DesktopCommandItem } from '../model/DesktopCommandPalette';
import { WindowHistory } from '../views/WindowHistory';
import { SideChatPanel } from '../views/SideChatPanel';
import { ThreadViewModel, ToolExecutionViewModel } from '../viewmodel/SessionViewModels';
import { recentDeliveries, PresentedFile } from '../model/Deliverables';
import { systemMaterialAttribute } from '../common/MaterialAttributes';
import { WebUiPreflightHost } from '../views/WebUiPreflightHost';
import { BoardWidgetHost } from '../views/BoardWidgetHost';
import { PreviewCaptureHost } from '../views/PreviewCaptureHost';
import { OfficeReviewHost } from '../views/OfficeReviewHost';
import { BrowserPanel } from '../views/BrowserPanel';
import lazy { LinuxWorkbenchPanel } from '../views/LinuxWorkbenchPanel';
import { MAX_INPUT_TEXT } from '../model/PendingInput';
import { LinuxScript } from '../viewmodel/LinuxScript';
import lazy { LinuxScriptActions } from '../viewmodel/LinuxScriptActions';
import { LinuxWorkbenchState, commandFrom, webLaunch } from '../viewmodel/LinuxWorkbenchState';
import { BrowserSession } from '../services/BrowserSession';
import { AnnotationPage } from '../model/BrowserAnnotation';
import { FileAnnotation, SlideFocusRequest } from '../model/FileAnnotation';
import { browserAnnotationContent } from '../model/BrowserAnnotationContent';
import { BrowserStartPreview } from '../model/BrowserAddress';
import { recentBrowserPreviews, stepPreviews } from '../model/PublishedPreview';
import { image } from '@kit.ImageKit';
import { Attachments } from '../services/Attachments';
import { MAX_MESSAGE_ATTACHMENTS } from '../model/Productivity';
import { getLocale, t } from '../model/I18n';
import { agentModeName } from '../model/AgentMode';
import lazy { ToolScopePanel } from '../views/ToolScopePanel';
import lazy { LIBRARY_WIDTH, ProductivityPanel, ProductivityEditorRoute, productivityEditorTitle } from '../views/ProductivityPanel';
import lazy { ModelSettingsPanel } from '../views/AssistantPanel';
import lazy { ImageGenerationPanel } from '../views/ImageGenerationPanel';
import { ProviderProfile } from '../model/ProviderProfiles';
import lazy { BackupPanel } from '../views/BackupPanel';
import lazy { WebDavBackupPanel } from '../views/WebDavBackupPanel';
import lazy { UsagePanel } from '../views/UsagePanel';
import lazy { StorageCategoryPanel, StoragePanel } from '../views/StoragePanel';
import { storageCategoryKey } from '../model/StoragePlan';
import lazy { BranchesPanel } from '../views/BranchesPanel';
import lazy { WorkspacePanel } from '../views/WorkspacePanel';
import lazy { LifePanelsPanel } from '../views/LifePanelsPanel';
import { parsePanelTarget } from '../model/LifeBoard';
import { LifePanels } from '../services/LifePanels';
import { PanelExpiryUpdates } from '../services/PanelExpiryUpdates';
import lazy { SearchSettingsPanel } from '../views/SearchSettingsPanel';
import lazy { MailEditorRoute, MailSettingsPanel } from '../views/MailSettingsPanel';
import lazy { ImaSettingsPanel } from '../views/ImaSettingsPanel';
import lazy { SandboxManagementPanel } from '../views/SandboxManagementPanel';
import { linuxRuntime } from '../services/LinuxRuntime';
import lazy { KnowledgeBaseSettingsPanel } from '../views/KnowledgeBaseSettingsPanel';
import { imaClient } from '../services/ImaClient';
import { knowledgeBaseAccess } from '../services/KnowledgeBaseAccess';
import lazy { SearchProviderPanel } from '../views/SearchProviderPanel';
import { SearchEditorDraft, SearchProviderRoute, searchProviderName } from '../model/SearchEditor';
import { ToolApproval } from '../services/ToolApproval';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { requestAppReview } from '../services/AppInformation';
import { ReviewPreferences } from '../services/ReviewPreferences';
import { ReviewChoice, ReviewInvitationDialog } from '../views/ReviewInvitationDialog';
import { curves, FrameCallback, KeyboardAvoidMode } from '@kit.ArkUI';
import { materialMenuContent, materialMenuHeader } from '../common/MaterialMenu';
import { ShareInbox } from '../services/NativeActions';
import { ChatViewModel } from '../viewmodel/ChatViewModel';
import { ChatPanel } from '../views/ChatPanel';
import { SETTINGS_CATEGORIES, SettingsCategory, SettingsCategoryBar, SettingsNavigation, settingsCategoryIndex } from '../views/SettingsNavigation';
import { SettingsPanel, UserDocumentPanel, SystemPromptPanel } from '../views/SettingsPanel';
import { SettingsDestination } from '../views/SettingsDestination';
import { SettingsSearchPanel } from '../views/SettingsSearchPanel';
import { GUIDE_SETTINGS, SettingsSearchItem, settingsEntry, settingsSectionTitle } from '../model/SettingsSearch';
import { AppearancePanel, appearanceChoiceTitle } from '../views/AppearancePanel';
import { LanguagePanel } from '../views/LanguagePanel';
import { SupportPanel, supportTitle } from '../views/SupportPanel';
import { ThreadList } from '../views/ThreadList';
import lazy { ProviderEditorPanel } from '../views/ProviderEditorPanel';
import lazy { SkillsPanel } from '../views/SkillsPanel';
import lazy { SkillMarketDetail, SkillMarketTarget } from '../views/SkillMarketDetail';
import lazy { SkillMarketFile, SkillFilesPanel, SkillFileList, SkillFilePage } from '../views/SkillFiles';
import { SkillQuery } from '../model/SkillCompletion';
import { HubIdentity } from '../model/Skills';
import { HubEntry } from '../model/SkillHub';
import lazy { SkillEditorPanel } from '../views/SkillEditorPanel';
import { SessionService } from '../services/SessionService';
import { createNativeSessionService } from '../services/NativeSessionService';
import { LegacyRecoverySource, NativeData } from '../services/NativeData';
import { UsageLedger } from '../services/UsageLedger';
import { Btn, Motion, Radius, Space, WORKBENCH_HEADER_HEIGHT } from '../common/Theme';
import { IconButton } from '../common/Widgets';
import { LaunchActions } from '../services/LaunchActions';
import { OnboardingPanel } from '../views/OnboardingPanel';
import { OnboardingPreferences } from '../services/OnboardingPreferences';
import { StartupBackup } from '../services/StartupBackup';
import { CloudBackup, CloudBackupItem, cloudBackupError, latestCloudBackup } from '../services/CloudBackup';
import { StartupBackupDialog } from '../views/StartupBackupDialog';
import { BackupLoginRequired, HuaweiAccount, huaweiAccount } from '../services/HuaweiAccount';
import { HuaweiAccountPanel } from '../views/HuaweiAccountPanel';
import { HostedPrivacy, hostedPrivacy } from '../services/HostedPrivacy';
import { autoCloudBackup } from '../services/AutoCloudBackup';
import { announcements } from '../services/Announcements';
import { initializeModelCatalog, refreshModelCatalog } from '../services/ModelCatalogRefresh';
import { AnnouncementDialog } from '../views/AnnouncementDialog';
import { Diagnostics } from '../model/Diagnostics';
import { DetailTabOrder } from '../model/DetailTabOrder';
import { WorkbenchLayout } from '../model/WorkbenchLayout';
import { keycap } from '../common/Keycap';
import { PageStyles } from '../common/PageStyles';
import { AdaptiveUi } from '../model/AdaptiveUi';
import { DesktopLayoutPreferences } from '../services/DesktopLayoutPreferences';
import { KeyCode } from '@kit.InputKit';
import { PreviewPanel } from '../views/PreviewPanel';
import { AnimatedPage } from '../common/AnimatedPage';
import { historyRail } from '../views/HistoryRail';
import { PaneDivider } from '../common/PaneDivider';
import { DetailLauncher } from '../views/DetailLauncher';
import { DetailTabItem, DetailTabs } from '../views/DetailTabs';

const DRAWER_MAX_WIDTH: number = 340;
const LAUNCHER_WIDTH: number = 320;
const LAUNCHER_GAP: number = 12;
const CHAT_HEADER_HEIGHT: number = 56;
const SETTINGS_PAGE_SPRING: ICurve = curves.interpolatingSpring(-1, 1, 360, 34);

class SessionStreamFrame extends FrameCallback {
  private readonly flush: () => void;
  constructor(flush: () => void) { super(); this.flush = flush; }
  onFrame(): void { this.flush(); }
}

interface SettingsDetailRoute {
  id: string;
  target: string;
}

interface LinuxFilesRoute {
  path: string;
  fromSheet: boolean;
}

class SessionStartupFrame extends FrameCallback {
  private readonly flush: () => void;
  constructor(flush: () => void) { super(); this.flush = flush; }
  onFrame(): void {}
  onIdle(): void { this.flush(); }
}

@Extend(NavDestination)
function pageChrome(label: string, appearance: AppearanceStyle) {
  .title(label, { systemMaterial: appearance.control, barStyle: BarStyle.STANDARD, backgroundColor: $r('app.color.page_background') })
  .backgroundColor($r('app.color.page_background'))
  .systemTransition(IS_PC ? NavigationSystemTransitionType.FADE : NavigationSystemTransitionType.DEFAULT)
}

@Entry
@Component
struct Index {
  @State private privacy: HostedPrivacy = hostedPrivacy;
  @StorageProp('tinybot.privacy.allowed') @Watch('privacyChanged') private privacyAllowed: boolean = false;
  @StorageProp('tinybot.foreground') @Watch('foregroundChanged') private foreground: boolean = false;
  @StorageProp('tinybot.pcWindowVisible') @Watch('pcWindowVisibilityChanged') private pcWindowVisible: boolean = true;
  @StorageProp('tinybot.appearance.style') @Watch('navigationMotionChanged') private appearance: AppearanceStyle = new AppearanceStyle();
  @StorageProp('tinybot.locale') @Watch('syncNavigationLocale') private locale: string = 'zh-CN';
  @State private navigationLocale: string = getLocale();
  // Window width drives layout. A floating tablet window still needs touch-sized controls.
  private readonly desktop: boolean = IS_PC;
  @State private deviceGroup: DeviceGroup = new DeviceGroup();
  @State private remoteChat: CollaborationChatViewModel = new CollaborationChatViewModel(this.deviceGroup.sessions);
  @State private app: ChatViewModel = new ChatViewModel();
  @State private account: HuaweiAccount = huaweiAccount;
  @State private windowWidth: number = 0;
  @StorageProp('tinybot.windowButtonInset') private windowButtonInset: number = 0;
  @State private navigatorRequest: number = 0;
  @State private largeScreen: boolean = IS_PC;
  @State private windowHeight: number = 0;
  @State private workspaceOpen: boolean = false;
  @State private workspacePresent: boolean = false;
  @State private previewPresent: boolean = false;
  @State private browserPresent: boolean = false;
  @State private previewVisible: boolean = false;
  private browserClosing: boolean = false;
  private workspaceOwnerId: string = '';
  @State private workspacePath: string = '';
  @State private workspaceFocus: SlideFocusRequest | undefined = undefined;
  @State private workspaceRequest: number = 0;
  @State private workspaceSearchRequest: number = 0;
  @State private workspaceCloseRequest: number = 0;
  @State private workspaceTabCloseRequest: number = 0;
  // Docked detail panes are tabs. Presence flags above stay the source of truth
  // for each panel; these track order, focus and whether the column is shown.
  @State private detailPaneOpen: boolean = false;
  @State private detailMaximized: boolean = false;
  @State private showDetailContext: boolean = false;
  // 0 = the column is fully off-screen, 1 = fully docked. The chat width and
  // the column geometry both read this value so they move as one animation.
  @State private detailReveal: number = 0;
  // Kept true until the close animation completes: the reveal state already
  // holds its 0 target, so it cannot by itself keep the host visible.
  @State private detailClosing: boolean = false;
  @State private detailClosingLauncher: boolean = false;
  private detailAnim: number = 0;
  @State private detailTabs: string[] = [];
  @State private activeDetailTab: string = '';
  @State private previewId: string = '';
  @State private previewMessageId: string = '';
  @State private previewThreadId: string = '';
  @State private drawerOpen: boolean = false;
  @State private drawerContentActive: boolean = false;
  private drawerAnimation: number = 0;
  // History column preference: collapsed shows the rail, the width only changes on drag.
  @State private historyCollapsed: boolean = false;
  @State private historyPreferredWidth: number = 0;
  @State private detailPreferredWidth: number = 0;
  private desktopLayoutPreferences?: DesktopLayoutPreferences;
  @State private enterToSend: boolean = false;
  @State private guideHistorySheet: string = '';
  @State private historySearchRequest: number = 0;
  @StorageProp('tinybot.life-panel.target') @Watch('panelLinkChanged') private panelLink: string = '';
  @State private lifePanelTarget: string = '';
  private lastPanelLink: string = '';
  private resizeBase: number = 0;
  private resizeStartPreference: number = 0;
  @State private resizeCollapsePane: string = '';
  @State private chatVisible: boolean = true;
  @State private deviceGroupVisible: boolean = false;
  @State private drawerReveal: number = 0;
  @State private drawerDragging: boolean = false;
  @State private drawerWidth: number = DRAWER_MAX_WIDTH;
  private drawerDragStart: number = 0;
  private paths: NavPathStack = new NavPathStack();
  private session?: SessionService;
  @State private recoveryNeeded: boolean = false;
  @State private recoveryBusy: boolean = false;
  @State private recoveryLegacy: LegacyRecoverySource | undefined = undefined;
  @State private recoveryCloud: CloudBackupItem | undefined = undefined;
  @State private recoveryError: string = '';
  @State private recoveryCloudStatus: string = '';
  @State private approval: ToolApproval = new ToolApproval();
  @State private browser: BrowserSession = new BrowserSession();
  @State @Watch('offerAnnouncement') private showToolScope: boolean = false;
  @State private keyboardShortcutsOpen: boolean = false;
  private keyboardShortcutsDialog?: CustomDialogController;
  @State private desktopCommandsOpen: boolean = false;
  private desktopCommandsDialog?: CustomDialogController;
  private chosenDesktopCommand?: DesktopCommandItem;
  @State private historyProjectSheetOpen: boolean = false;
  private experienceDialog?: CustomDialogController;
  private announcementDialog?: CustomDialogController;
  private receiving: boolean = false;
  private ratingOpen: boolean = false;
  private reviewDialog?: CustomDialogController;
  private reviewTimer: number = -1;
  private reviewAfterDismiss: boolean = false;
  private reviewDisposed: boolean = false;
  private unsubscribeLaunch?: () => void;
  private launching: boolean = false;
  @State private voiceRequest: string = '';
  private startupBackup?: StartupBackup;
  private panelUpdates?: PanelExpiryUpdates;
  private startupBackupChecking: boolean = false;
  private startupBackupRestoring: boolean = false;
  private startupBackupDialog?: CustomDialogController;
  private onboardingChecked: boolean = false;
  private onboardingStep: number = 1;
  @State private onboardingBackRequest: number = 0;
  @State private onboardingActive: boolean = false;
  @State private providerEditorActive: boolean = false;
  @State private settingsActive: boolean = false;
  @State private settingsDetailActive: boolean = false;
  @State private linuxConsoleShown: boolean = false;
  @State private linuxSheetOpen: boolean = false;
  @State private linuxWebSheet: boolean = false;
  @State private linuxFocus: boolean = false;
  @State private linuxFilesChanged: number = 0;
  @State private linuxFilesBack: number = 0;
  @State private feedbackBack: number = 0;
  @State private mcpEditorBack: number = 0;
  @State private linuxDesk: LinuxWorkbenchState = new LinuxWorkbenchState();
  private toolMenuOpen: boolean = false;
  @State private rootSection: string = '';
  private toolsOrigin: string = 'productivity';
  @State private libraryVisible: boolean = false;
  @State private focusDraftRequest: number = 0;
  private skillDraftThread: string = '';
  @State private singleSkillReader: boolean = false;
  @State private modelPickerRequest: number = 0;
  @State @Watch('settingsSectionChanged') private settingsSection: string = 'overview';
  private settingsFromOverview: boolean = false;
  @State private settingsShift: number = 0;
  @State private settingsPageProgress: number = -1;
  private settingsPagesScrolling: boolean = false;
  @State private settingsSearchTarget: string = '';
  @State private settingsSearchOpen: boolean = false;
  @State private settingsSearchQuery: string = '';
  @State private settingsSearchWidth: number = 44;
  private settingsSearchRevision: number = 0;
  private settingsSearchFocusPending: boolean = false;
  @State private toolsTab: string = 'memory';
  @State private toolsTabRequest: number = 0;

  private navigationMotionChanged(): void {
    this.paths.disableAnimation(this.appearance.effectStrength <= 0);
  }

  onPageShow(): void {
    this.reviewDisposed = false;
    this.navigationMotionChanged();
    this.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE_WITH_CARET);
    const wasAllowed = this.privacy.allowed;
    this.privacy.onPageShow();
    // A newly granted result starts business through privacyChanged().
    if (wasAllowed && this.privacy.allowed) { this.startBusiness(); }
  }

  private async refreshModelCatalogs(context: common.Context): Promise<void> {
    await initializeModelCatalog(context);
    this.app.refreshModelMetadata();
    for (const profile of this.app.providerProfiles.filter((item: ProviderProfile) => item.enabled)) {
      refreshModelCatalog(context, profile.protocol, profile.baseUrl).then((changed) => {
        if (changed) { this.app.refreshModelMetadata(); }
      });
    }
  }

  onPageHide(): void {
    this.privacy.onPageHide();
  }

  private startBusiness(): void {
    if (!this.privacy.allowed) { return; }
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    experiencePlan.initialize(context, pushExperienceTurn);
    this.account.onForeground(context);
    const starting = !this.session;
    if (!this.session) {
      linuxRuntime.initialize(context);
      linuxRuntime.prewarmOnStartup(context).catch((error: Error) => {
        Diagnostics.log('warn', 'linux-runtime', 'startup_prewarm_failed', {}, error);
      });
      try { knowledgeBaseAccess.initialize(context); }
      catch (error) { Diagnostics.log('warn', 'knowledge-base', 'load_failed', {}, error as Error); }
      imaClient.load().catch((error: Error) => { Diagnostics.log('warn', 'ima', 'settings_failed', {}, error); });
      if (this.desktop) { this.restoreDesktopLayout(context); }
      try { this.startupBackup = new StartupBackup(context); }
      catch (error) { Diagnostics.log('warn', 'backup', 'startup_capture_failed', undefined, error as Error); }
      const ui = this.getUIContext();
      this.session = createNativeSessionService(context, this.approval, this.browser,
        (flush) => ui.postFrameCallback(new SessionStreamFrame(flush)),
        (flush) => ui.postFrameCallback(new SessionStartupFrame(flush)));
      this.session.subscribe((event) => {
        if (event.state.canNavigate && ShareInbox.peek()) { this.receiveShare(); }
        if (event.kind === 'task-complete' && event.threadId) { this.taskCompleted(event.threadId); }
      });
    }
    this.app.initialize(this.session, LaunchActions.peek() === 'continue-chat').then(() => {
      if (!this.privacy.allowed) { return; }
      announcements.checkOnStartup(context).then(() => this.offerAnnouncement());
      this.deviceGroup.initialize(context); this.deviceGroup.sessions.attach(this.session!);
      const data = NativeData.forFilesDir(context.filesDir);
      if (this.app.ready) {
        this.getUIContext().postFrameCallback(new SessionStartupFrame(() => {
          if (this.reviewDisposed || !this.privacy.allowed) { return; }
          this.deviceGroup.restore(); this.refreshModelCatalogs(context);
          if (data) { this.remoteChat.loadHistory(new CollaborationHistory(data)); }
        }));
      }
      this.recoveryNeeded = !this.app.ready && data?.needsRecovery === true;
      if (this.recoveryNeeded && data) { this.findRecoverySources(context, data); }
      if (!this.panelUpdates) { this.panelUpdates = new PanelExpiryUpdates(new LifePanels(context.getApplicationContext().filesDir)); }
      this.updateLifePanelActivity();
      this.panelLinkChanged();
      try {
        autoCloudBackup.initialize(context, () => this.app.configurationSnapshot(), () =>
          this.app.ready && (data?.autoBackupReady() ?? true) && !this.app.saving && !this.app.saveError && !this.startupBackupChecking &&
          !this.startupBackupRestoring && !this.startupBackupDialog);
      } catch (error) { Diagnostics.log('warn', 'backup', 'auto_settings_failed', undefined, error as Error); }
      ShareInbox.subscribe(() => this.receiveShare());
      if (this.app.ready && !this.unsubscribeLaunch) {
        this.unsubscribeLaunch = LaunchActions.subscribe(() => this.receiveLaunch());
      }
      this.offerOnboarding();
      if (starting && this.app.ready && !this.onboardingActive && this.paths.size() === 0) { this.restoreDetailSelection(); }
      this.offerStartupBackup();
      this.offerAnnouncement();
    });
  }

  private findRecoverySources(context: common.UIAbilityContext, data: NativeData): void {
    data.legacyRecoverySource().then((source) => {
      if (this.recoveryNeeded) { this.recoveryLegacy = source; }
    }).catch((error: Error) => { this.recoveryError = error.message; });
    CloudBackup.list(context).then((items) => {
      if (this.recoveryNeeded) { this.recoveryCloud = latestCloudBackup(items); }
    }).catch((error: Error) => { Diagnostics.log('warn', 'backup', 'cloud_list_failed', undefined, error); });
  }

  private async checkRecoveryCloud(): Promise<void> {
    if (this.recoveryBusy) { return; }
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.recoveryBusy = true; this.recoveryCloudStatus = '';
    try {
      if (!await CloudBackup.sync()) { throw new Error(t('云端同步尚未完成，请稍后重试恢复备份。')); }
      this.recoveryCloud = latestCloudBackup(await CloudBackup.list(context));
      if (!this.recoveryCloud) { this.recoveryCloudStatus = t('云端暂无可恢复的备份，请先在原设备完成备份。'); }
    } catch (error) { this.recoveryCloudStatus = cloudBackupError(error as Error); }
    finally { this.recoveryBusy = false; }
  }

  private async recoverStorage(useLegacy: boolean): Promise<void> {
    if (!this.recoveryNeeded || this.recoveryBusy) { return; }
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const data = NativeData.forFilesDir(context.filesDir);
    if (!data) { return; }
    this.recoveryBusy = true; this.recoveryError = '';
    try {
      await data.recover(useLegacy);
      await UsageLedger.configure(context.filesDir, () => data.open());
      await this.app.initialize(this.session!);
      if (!this.app.ready) { throw new Error(this.app.error); }
      this.startBusiness();
      if (!useLegacy) { this.paths.pushPath({ name: 'backup' }); }
    } catch (error) {
      this.recoveryError = (error as Error).message;
      Diagnostics.log('error', 'configuration', 'load_failed', undefined, error as Error);
    } finally { this.recoveryBusy = false; }
  }

  private offerExperience(): void {
    if (!experiencePlan.pending || !this.canOfferReview(this.app.active.id) || !this.app.canNavigate) { return; }
    const width = WorkbenchLayout.dialogWidth(this.windowWidth);
    try {
      this.experienceDialog = new CustomDialogController({
        builder: ExperienceDialog({}), systemMaterial: this.appearance.surface, autoCancel: false,
        alignment: DialogAlignment.Center, width: width > 0 ? width : undefined,
        onDidAppear: () => {
          if (!this.privacy.allowed || !experiencePlan.pending) { this.experienceDialog?.close(); return; }
        },
        onDidDisappear: () => { this.experienceDialog = undefined; }
      });
      this.experienceDialog.open();
    } catch (error) {
      this.experienceDialog = undefined;
      Diagnostics.log('error', 'experience', 'present_failed', undefined, error as Error);
    }
  }

  private offerAnnouncement(): void {
    if (!this.privacy.allowed || !this.foreground || !this.app.ready || !this.onboardingChecked || this.startupBackupChecking || this.startupBackupDialog ||
      this.paths.size() > 0 || this.detailTabs.includes('browser') || this.showToolScope || this.desktopCommandsOpen || this.ratingOpen ||
      this.reviewDialog || this.announcementDialog || this.experienceDialog) { return; }
    const item = announcements.pending();
    if (!item) { this.offerExperience(); return; }
    // Tablets and wide windows follow the window width; 0 keeps the platform default.
    const width = WorkbenchLayout.dialogWidth(this.windowWidth);
    try {
      this.announcementDialog = new CustomDialogController({
        builder: AnnouncementDialog({ announcement: item, onConfirm: () => {
          announcements.acknowledge(item.id);
          this.closeAnnouncement();
        } }),
        // A dense frosted backing keeps long announcements readable over arbitrary chat content.
        systemMaterial: this.appearance.noMaterial,
        backgroundBlurStyle: BlurStyle.COMPONENT_ULTRA_THICK,
        backgroundBlurStyleOptions: {
          colorMode: AppStorage.get<boolean>('tinybot.appearance.dark') === true ? ThemeColorMode.DARK : ThemeColorMode.LIGHT
        },
        autoCancel: false, alignment: DialogAlignment.Center,
        width: width > 0 ? width : undefined,
        onDidAppear: () => {
          if (!this.privacy.allowed) { this.closeAnnouncement(); return; }
          announcements.didOffer();
        },
        onDidDisappear: () => { this.announcementDialog = undefined; }
      });
      this.announcementDialog.open();
    } catch (error) {
      this.announcementDialog = undefined;
      Diagnostics.log('error', 'announcements', 'present_failed', undefined, error as Error);
    }
  }

  private closeAnnouncement(): void {
    this.announcementDialog?.close();
  }

  private reviewPreferences(): ReviewPreferences {
    return new ReviewPreferences(this.getUIContext().getHostContext() as common.UIAbilityContext);
  }

  private reviewSaveFailed(error: Error): void {
    Diagnostics.log('error', 'review', 'save_failed', undefined, error);
    showNotice(this.getUIContext(), { systemMaterial: this.appearance.surface,
      message: t('无法保存评分邀请记录：{0}', [error.message]) });
  }

  private taskCompleted(threadId: string): void {
    if (!this.privacy.allowed || this.reviewDisposed) { return; }
    try {
      const history = this.reviewPreferences(); history.recordTask();
      Diagnostics.log('info', 'review', 'task_completed');
      if (!this.foreground || !history.shouldAsk(Date.now())) { return; }
    } catch (error) { this.reviewSaveFailed(error as Error); return; }
    clearTimeout(this.reviewTimer);
    // Let the final answer settle and queued work finish. A blocked opportunity is discarded,
    // never replayed on startup, foreground entry or return from a settings page.
    this.reviewTimer = setTimeout(() => { this.reviewTimer = -1; this.offerReviewInvitation(threadId); }, 1500);
  }

  private canOfferReview(threadId: string): boolean {
    return !this.reviewDisposed && this.privacy.allowed && this.foreground && this.app.ready && !this.app.busy &&
      !this.app.error && !this.app.saveError && this.app.active.id === threadId && !this.app.draft.trim() &&
      this.app.active.attachments.length === 0 && this.app.active.references.length === 0 &&
      this.app.active.pendingInputs.length === 0 && this.paths.size() === 0 && this.chatVisible &&
      !this.onboardingActive && !this.startupBackupDialog && !this.startupBackupRestoring && !this.receiving && !this.launching && !ShareInbox.peek() &&
      !this.drawerOpen && !this.drawerDragging && !this.detailPaneOpen && !this.detailTabs.includes('browser') && !this.showToolScope && !this.desktopCommandsOpen &&
      !this.voiceRequest && !this.approval.title && !this.approval.form && !this.ratingOpen &&
      !this.experienceDialog && !this.announcementDialog && !announcements.loading && !announcements.pending();
  }

  private offerReviewInvitation(threadId: string): void {
    if (this.reviewDialog || !this.canOfferReview(threadId)) { return; }
    try {
      if (!this.reviewPreferences().shouldAsk(Date.now())) { return; }
      const width = WorkbenchLayout.dialogWidth(this.windowWidth);
      this.reviewDialog = new CustomDialogController({
        builder: ReviewInvitationDialog({ onChoose: (choice: ReviewChoice) => this.chooseReviewInvitation(choice) }),
        systemMaterial: this.appearance.surface, autoCancel: true, alignment: DialogAlignment.Center,
        width: width > 0 ? width : undefined,
        onDidAppear: () => {
          if (!this.canOfferReview(threadId)) { this.closeReviewInvitation(); return; }
          try { this.reviewPreferences().didAsk(Date.now()); Diagnostics.log('info', 'review', 'presented'); }
          catch (error) { this.closeReviewInvitation(); this.reviewSaveFailed(error as Error); }
        },
        onDidDisappear: () => {
          const open = this.reviewAfterDismiss; this.reviewAfterDismiss = false; this.reviewDialog = undefined;
          if (open && !this.reviewDisposed && this.privacy.allowed && this.foreground) { this.openSupport('rating'); }
        }
      });
      this.reviewDialog.open();
    } catch (error) {
      this.reviewDialog = undefined;
      Diagnostics.log('error', 'review', 'present_failed', undefined, error as Error);
      showNotice(this.getUIContext(), { systemMaterial: this.appearance.surface,
        message: t('无法显示评分邀请：{0}', [(error as Error).message]) });
    }
  }

  private chooseReviewInvitation(choice: ReviewChoice): void {
    if (choice === 'never') {
      try { this.reviewPreferences().stopInvitations(); }
      catch (error) { Diagnostics.log('error', 'review', 'save_failed', undefined, error as Error); throw error as Error; }
    }
    Diagnostics.log('info', 'review', choice === 'review' ? 'accepted' : choice === 'never' ? 'disabled' : 'deferred');
    this.reviewAfterDismiss = choice === 'review'; this.reviewDialog?.close();
  }

  private closeReviewInvitation(): void {
    this.cancelReviewOffer(); this.reviewAfterDismiss = false;
    this.reviewDialog?.close();
  }

  private cancelReviewOffer(): void {
    clearTimeout(this.reviewTimer); this.reviewTimer = -1;
  }

  private foregroundChanged(): void {
    this.updateLifePanelActivity();
    if (!this.foreground) {
      this.chosenDesktopCommand = undefined;
      this.desktopCommandsDialog?.close();
      this.closeReviewInvitation(); this.startupBackupDialog?.close();
    }
    if (this.foreground) { this.offerStartupBackup(); }
    this.offerAnnouncement();
  }

  private pcWindowVisibilityChanged(): void {
    if (this.pcWindowVisible) { return; }
    this.app.flushDraft().catch((error: Error) => Diagnostics.log('error', 'app', 'pc_draft_flush_failed', undefined, error));
  }

  private updateLifePanelActivity(): void { this.panelUpdates?.setActive(this.foreground && this.privacy.allowed && this.app.ready && !this.reviewDisposed); }

  private onboardingPreferences(): OnboardingPreferences {
    return new OnboardingPreferences(this.getUIContext().getHostContext() as common.UIAbilityContext);
  }

  private syncNavigationLocale(): void {
    // The guide translates in place. Apply the new key to the rest of the shell after the guide leaves the stack.
    if (!this.paths.getAllPathName().includes('onboarding')) { this.navigationLocale = this.locale; }
  }

  private privacyChanged(): void {
    if (this.privacyAllowed) { this.startBusiness(); }
    else {
      this.experienceDialog?.close(); experiencePlan.suspend();
      this.remoteChat.close();
      this.deviceGroup.disable();
      this.panelUpdates?.setActive(false);
      autoCloudBackup.dispose();
      this.closeAnnouncement();
      this.keyboardShortcutsDialog?.close();
      this.chosenDesktopCommand = undefined;
      this.desktopCommandsDialog?.close();
      this.closeReviewInvitation(); this.startupBackupDialog?.close();
      this.app.stop(); this.browser.close(); this.showToolScope = false;
      this.voiceRequest = ''; this.paths.clear(); this.rootSection = ''; this.setDrawer(false);
      this.workspaceOwnerId = ''; this.workspaceOpen = false; this.previewVisible = false; this.previewId = '';
      this.detailAnim++; this.detailPaneOpen = false; this.detailReveal = 0; this.detailClosing = false;
      this.detailMaximized = false; this.showDetailContext = false;
      this.detailClosingLauncher = false; this.detailTabs = []; this.activeDetailTab = '';
      this.linuxSheetOpen = false; this.linuxDesk = new LinuxWorkbenchState();
      this.workspacePresent = false; this.previewPresent = false; this.browserPresent = false; this.browserClosing = false;
    }
  }

  private offerOnboarding(): void {
    if (!this.app.ready || this.onboardingChecked) { return; }
    this.onboardingChecked = true;
    if (this.receiving || this.launching || ShareInbox.peek() || this.paths.size() > 0) { return; }
    try {
      const preferences = this.onboardingPreferences();
      const step = preferences.resumeStep(this.app.onboardingCandidate);
      if (step > 0) { preferences.begin(); this.openOnboarding(step); }
    } catch (error) { this.app.error = t('无法读取首次使用记录：{0}', [(error as Error).message]); }
  }

  private openOnboarding(step: number): void {
    this.onboardingStep = step;
    this.onboardingActive = true;
    this.paths.pushPath({ name: 'onboarding' });
  }

  private moveOnboarding(step: number, forward: boolean): void {
    if (forward) { this.onboardingPreferences().reach(step); }
    this.onboardingStep = step;
  }

  private canOfferStartupBackup(): boolean {
    return !this.reviewDisposed && this.privacy.allowed && this.foreground && this.app.ready && this.app.canNavigate &&
      !this.app.busy && !this.receiving && !this.launching && !ShareInbox.peek() && !this.providerEditorActive &&
      !this.experienceDialog && !this.announcementDialog && !this.reviewDialog && (this.paths.size() === 0 || this.onboardingActive) &&
      this.startupBackup !== undefined && this.startupBackup.untouched(this.app.startupBackupCandidate);
  }

  private async offerStartupBackup(): Promise<void> {
    if (!this.startupBackup || this.startupBackupChecking || this.startupBackupDialog || !this.canOfferStartupBackup()) { return; }
    this.startupBackupChecking = true;
    try {
      const item = await this.startupBackup.find(this.app.startupBackupCandidate);
      if (!item || !this.canOfferStartupBackup()) { return; }
      const width = WorkbenchLayout.dialogWidth(this.windowWidth);
      this.startupBackupDialog = new CustomDialogController({
        builder: StartupBackupDialog({ configurationOnly: item.name.startsWith('tinybot-config-'), date: new Date(item.createdAt).toLocaleString(getLocale()),
          onRestore: () => this.restoreStartupBackup(item),
          onLogin: async () => {
            await this.account.signIn();
            if (!this.account.signedIn) {
              throw new Error(this.account.error || t('请先登录华为账号，再备份或恢复。'));
            }
          } }),
        systemMaterial: this.appearance.surface, autoCancel: false, alignment: DialogAlignment.Center,
        width: width > 0 ? width : undefined,
        onDidAppear: () => {
          if (!this.canOfferStartupBackup()) { this.startupBackupDialog?.close(); return; }
          try { this.startupBackup?.finish(); }
          catch (error) {
            this.startupBackupDialog?.close();
            this.app.error = (error as Error).message;
            Diagnostics.log('error', 'backup', 'startup_marker_failed', undefined, error as Error);
          }
        },
        onDidDisappear: () => {
          this.startupBackupDialog = undefined;
          if (!this.reviewDisposed && this.privacy.allowed && this.foreground) {
            this.receiveShare(); this.receiveLaunch(); this.offerAnnouncement();
          }
        }
      });
      this.startupBackupDialog.open();
    } catch (error) {
      this.startupBackupDialog = undefined;
      Diagnostics.log('warn', 'backup', 'startup_lookup_failed', undefined, error as Error);
    } finally { this.startupBackupChecking = false; this.offerAnnouncement(); }
  }

  private async restoreStartupBackup(item: CloudBackupItem): Promise<void> {
    if (this.startupBackupRestoring || !this.canOfferStartupBackup()) { throw new Error(t('当前已开始配置，请到设置中手动恢复备份。')); }
    this.startupBackupRestoring = true;
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const restored = await CloudBackup.restore(context, item.name, await this.app.exportSnapshot());
      if (!this.canOfferStartupBackup()) { throw new Error(t('当前已开始配置，请到设置中手动恢复备份。')); }
      if (!await this.app.importSnapshot(restored)) { throw new Error(this.app.error || this.app.saveError); }
      this.onboardingPreferences().complete();
      this.paths.clear(); this.onboardingActive = false;
      showNotice(this.getUIContext(), { systemMaterial: this.appearance.surface, message: t('备份已恢复，已跳过已有内容') });
    } catch (error) {
      if (error instanceof BackupLoginRequired) { throw error; }
      throw new Error(cloudBackupError(error as Error));
    }
    finally { this.startupBackupRestoring = false; }
  }

  private closeOnboarding(completed: boolean): void {
    if (!this.onboardingActive) { return; }
    if (completed) {
      this.onboardingPreferences().complete();
      this.refreshModelCatalogs(this.getUIContext().getHostContext() as common.UIAbilityContext);
    }
    this.onboardingActive = false;
    this.revealChat();
    this.syncNavigationLocale();
    this.receiveShare(); this.receiveLaunch();
  }

  private async createChat(projectId?: string): Promise<void> {
    if (this.remoteChat.device && projectId === undefined) {
      this.openRemoteChat(this.remoteChat.device);
      return;
    }
    if (!this.app.canNavigate) {
      Diagnostics.log('warn', 'navigation', 'new_chat_blocked', { count: this.paths.size() });
      showNotice(this.getUIContext(), { systemMaterial: this.appearance.surface,
        message: this.app.saveError || this.app.error || t('请先完成当前操作或保存，再使用快捷入口。') });
      return;
    }
    const previousId = this.app.active.id;
    // SessionService decides whether the current chat is untouched and reusable.
    if (!await this.app.newThread(projectId)) {
      Diagnostics.log('error', 'navigation', 'new_chat_failed', { count: this.paths.size() }, this.app.saveError || this.app.error);
      showNotice(this.getUIContext(), { systemMaterial: this.appearance.surface,
        message: this.app.saveError || this.app.error || t('无法创建新对话。') });
      return;
    }
    this.remoteChat.close();
    Diagnostics.log('info', 'navigation', 'new_chat_revealed', { count: this.paths.size() });
    this.revealChat();
    if (this.desktop) { this.focusDraftRequest++; }
    if (this.app.active.id === previousId) {
      showNotice(this.getUIContext(), {
        systemMaterial: this.appearance.surface, message: t('已在新对话中'), duration: 1600
      });
    }
  }

  private async receiveLaunch(): Promise<void> {
    if (!this.privacy.allowed || this.startupBackupDialog || this.startupBackupRestoring) { return; }
    const action = LaunchActions.take();
    if (!action) { return; }
    if (action === 'board-widget') {
      const widget = LaunchActions.takeWidget();
      if (widget) { this.openLifePanels(false, JSON.stringify({ widget: widget, request: Date.now() })); }
      return;
    }
    // Continue-chat keeps the current conversation unless the intent specifies a thread.
    if (action === 'continue-chat') {
      const threadId = LaunchActions.takeThreadId();
      if (this.launching || this.receiving || this.onboardingActive) { return; }
      if (threadId && threadId !== this.app.active.id) {
        this.launching = true;
        try {
          await this.app.flushDraft();
          if (this.app.saveError) { throw new Error(this.app.saveError); }
          if (!LaunchActions.isForeground()) { return; }
          if (!await this.app.selectThread(threadId)) {
            throw new Error(this.app.error || this.app.saveError || t('无法打开通知对应的对话。'));
          }
        } catch (error) {
          showNotice(this.getUIContext(), { systemMaterial: this.appearance.surface, message: (error as Error).message });
          return;
        } finally { this.launching = false; }
      }
      if (threadId) { this.remoteChat.close(); }
      this.voiceRequest = '';
      this.revealChat();
      return;
    }
    if (this.launching || this.receiving || !this.app.canNavigate) {
      showNotice(this.getUIContext(), { systemMaterial: this.appearance.surface, message: t('请先完成当前操作或保存，再使用快捷入口。') });
      return;
    }
    this.launching = true;
    try {
      await this.app.flushDraft();
      if (this.app.saveError) { throw new Error(this.app.saveError); }
      if (!LaunchActions.isForeground()) { return; }
      // Desktop shortcuts always create a standalone chat, regardless of the previously selected project.
      if (!await this.app.newThread('')) { throw new Error(this.app.error || this.app.saveError || t('无法创建新对话。')); }
      this.remoteChat.close();
      this.revealChat();
      this.voiceRequest = action === 'voice-input' && LaunchActions.isForeground() ? this.app.active.id : '';
    } catch (error) {
      showNotice(this.getUIContext(), { systemMaterial: this.appearance.surface, message: (error as Error).message });
    } finally { this.launching = false; }
  }

  private async receiveShare(): Promise<void> {
    if (!this.privacy.allowed) { return; }
    if (this.receiving || this.startupBackupDialog || this.startupBackupRestoring || !this.session || !this.app.ready) { return; }
    this.receiving = true;
    try {
      if (!this.session.canNavigate) { return; }
      let input = ShareInbox.peek();
      while (input) {
        if (input.error) { this.app.error = input.error; }
        else if (await this.app.newThread()) {
          this.app.setDraft(input.text);
          if (!await this.app.setAttachments(input.attachments)) { return; }
          await this.app.flushDraft(); this.remoteChat.close(); this.revealChat();
          if (this.app.saveError) { return; }
        } else { return; }
        ShareInbox.take(); input = ShareInbox.peek();
      }
    } finally { this.receiving = false; }
  }

  private revealChat(): void {
    if (this.paths.size() > 0) { this.paths.clear(); }
    this.rootSection = ''; this.setDrawer(false);
    // Collapse the phone overlay without disposing retained editors or their drafts.
    if (!this.workbench().docked && this.detailPaneOpen) { this.setDetailPane(false); }
  }

  private openRemoteChat(device: GroupDevice, thread: string = '', draft?: string): void {
    this.remoteChat.open(device, thread, draft);
    this.revealChat();
    if (this.desktop) { this.focusDraftRequest++; }
  }

  private openRemoteHistory(entry: CollaborationHistoryEntry): void {
    const device = this.deviceGroup.peers.find((peer) => peer.key === entry.device) ||
      { key: entry.device, name: entry.deviceName, form: entry.form, address: '' };
    this.openRemoteChat(device, entry.thread);
    if (!this.deviceGroup.enabled) { this.deviceGroup.enable(); }
  }

  private leaveRemoteChat(): void {
    this.remoteChat.close();
    this.revealChat();
  }

  private openSkillFiles(list: SkillFileList): void {
    this.singleSkillReader = false;
    this.paths.pushPath({ name: 'skill-files', param: list });
  }

  private closeSkillReader(): boolean {
    if (!this.singleSkillReader) { return false; }
    this.singleSkillReader = false;
    return true;
  }

  private showSkillDraft(): void {
    this.skillDraftThread = this.app.active.id;
    this.leaveRemoteChat();
    this.focusSkillDraft();
  }

  private focusSkillDraft(): void {
    if (!this.chatVisible || !this.skillDraftThread) { return; }
    const thread = this.skillDraftThread;
    this.skillDraftThread = '';
    if (this.foreground && !this.remoteChat.device && this.app.active.id === thread && !this.app.active.archived) {
      this.focusDraftRequest++;
    } else {
      this.app.pendingSkillFocus = undefined;
    }
  }

  private visibleChat(remote: boolean): ChatViewModel { return remote ? this.remoteChat : this.app; }

  private executionName(): string {
    const name = this.remoteChat.device?.name;
    return name ? name.replace(/^HUAWEI\s+/, '') : t('本机');
  }

  private hasPreview(): boolean { return this.previewId.length > 0 && this.previewThreadId === this.app.active.id; }
  private browserStartPreviews(): BrowserStartPreview[] {
    if (!this.detailTabVisible('browser') || this.browser.url || this.browser.loading) { return []; }
    return recentBrowserPreviews(this.app.active.records, this.app.active.latestPreviewIds);
  }

  // The pane stays laid out through its exit animations: the reveal keeps an
  // empty launcher visible while it slides away, and the presence flags are
  // raised until AnimatedPage reports that an outgoing body is gone.
  private detailOpen(): boolean {
    if (this.rootSection || this.deviceGroupVisible || this.remoteChat?.device) { return false; }
    return !!(this.detailPaneOpen || this.detailClosing || this.workspacePresent ||
      this.previewPresent || this.browserPresent);
  }

  private detailCoversChat(): boolean { return this.detailOpen() && !this.workbench().docked && !this.compactDetailLauncher(); }

  // Geometry for the open column, independent of the exit-presence flags. The
  // reveal scales this width so the chat gains exactly what the column loses.
  private detailGeometry(): WorkbenchLayout {
    return new WorkbenchLayout(this.windowWidth, true, !this.historyCollapsed,
      this.historyPreferredWidth, this.detailPreferredWidth, this.desktop);
  }

  private setDetailPane(open: boolean, fromLauncher: boolean = false): void {
    const token = ++this.detailAnim;
    this.detailPaneOpen = open;
    this.detailClosing = !open;
    this.detailClosingLauncher = !open && fromLauncher;
    if (!open) { this.showDetailContext = false; }
    const target = open ? 1 : 0;
    this.getUIContext().animateTo({ duration: this.appearance.effectStrength <= 0 ? 0 :
      this.desktop ? Motion.desktop : open ? Motion.medium : Motion.fast, curve: Motion.standard,
      onFinish: () => { if (token === this.detailAnim) { this.detailClosing = false; this.detailClosingLauncher = false; } } }, () => {
        this.detailReveal = target;
      });
    this.saveDetailSelection();
  }

  private changeDetailLayout(change: () => void): void {
    if (this.appearance.effectStrength <= 0) { change(); return; }
    this.getUIContext().animateTo({ duration: this.desktop || this.appearance.effectStrength <= 0.35 ?
      Motion.desktop : Motion.medium, curve: Motion.standard }, change);
  }

  private toggleDetailMaximized(): void {
    this.changeDetailLayout(() => { this.detailMaximized = !this.detailMaximized; });
  }

  private sideChatForTab(tab: string): ThreadViewModel | undefined {
    const thread = this.app.threadIndex.get(tab.slice(5));
    return thread?.sideChat && thread.parentThreadId === this.app.active.id ? thread : undefined;
  }

  private detailTabOrder(): DetailTabOrder {
    return new DetailTabOrder(this.detailTabs, this.activeDetailTab, {
      files: this.workspaceOpen, preview: this.previewVisible && this.hasPreview(),
      browser: this.browser.open, sideChat: (tab: string) => !!this.sideChatForTab(tab)
    });
  }

  private hasDetailTabs(): boolean {
    return this.detailTabs.length > 0 && !!this.detailTabOrder().current();
  }

  private currentDetailTab(): string {
    return this.showDetailContext || !this.detailTabs.length ? '' : this.detailTabOrder().current();
  }

  private detailTabVisible(tab: string): boolean {
    return this.detailPaneOpen && this.currentDetailTab() === tab;
  }

  private detailTabItems(): DetailTabItem[] {
    const items: DetailTabItem[] = [];
    for (const tab of this.detailTabOrder().available()) {
      if (tab === 'linux') {
        items.push(new DetailTabItem('linux', t('Tinybot 的电脑'), 'code'));
      } else if (tab === 'files') {
        items.push(new DetailTabItem('files', t('工作区文件'), 'folder'));
      } else if (tab === 'preview') {
        items.push(new DetailTabItem('preview', t('预览'), 'document'));
      } else if (tab === 'browser') {
        const title = this.browser.title.trim();
        items.push(new DetailTabItem('browser', title.length > 0 && title !== 'about:blank' ? title : t('应用内浏览器'),
          'browser'));
      } else if (tab.startsWith('side:')) {
        const thread = this.sideChatForTab(tab);
        if (thread) { items.push(new DetailTabItem(tab, thread.records.length ? thread.displayTitle : t('旁聊'), 'sideChat')); }
      }
    }
    return items;
  }

  private openDetailTab(tab: string): void {
    const activate = (): void => {
      if (!this.detailTabs.length) { this.detailMaximized = false; }
      const tabs = DetailTabOrder.open(this.detailTabs, tab);
      if (tabs !== this.detailTabs) { this.detailTabs = tabs; }
      this.activeDetailTab = tab;
      this.showDetailContext = false;
    };
    // The launcher is already revealed. Animate the new column geometry without replaying its entrance.
    if (this.detailPaneOpen && !this.detailTabs.length) { this.changeDetailLayout(activate); }
    else { activate(); }
    this.setDetailPane(true);
    this.getUIContext().getFocusController().clearFocus();
    this.setDrawer(false);
  }

  private selectDetailTab(tab: string): void {
    const order = this.detailTabOrder();
    if (!order.canSelect(tab) || (!this.showDetailContext && order.current() === tab)) { return; }
    this.activeDetailTab = tab;
    this.saveDetailSelection();
  }

  private removeDetailTab(tab: string): void {
    const next = this.detailTabOrder().close(tab, this.desktop);
    this.detailTabs = next.tabs;
    if (next.active !== this.activeDetailTab) { this.activeDetailTab = next.active; }
    if (next.empty) { this.setDetailPane(false); }
    else { this.saveDetailSelection(); }
  }

  private closeDetailTab(tab: string): void {
    if (tab.startsWith('side:')) {
      const thread = this.sideChatForTab(tab);
      if (thread && !thread.historySize && !thread.records.length && !thread.hasDraft && !thread.panelContext &&
        !thread.pendingInputs.length && !this.app.runningThreadIds.includes(thread.id)) {
        this.app.deleteThread(thread.id).then((deleted: boolean) => { if (deleted) { this.removeDetailTab(tab); } });
      } else { this.removeDetailTab(tab); }
      return;
    }
    if (tab === 'linux') { this.removeDetailTab(tab); return; }
    if (tab === 'browser') { this.closeBrowser(); return; }
    if (tab === 'preview') { this.closePreview(); return; }
    if (tab === 'files') { this.workspaceTabCloseRequest++; }
  }

  private canCreateSideChat(): boolean {
    return this.largeScreen && this.app.canNavigate && !this.app.active.archived && this.app.active.records.length > 0;
  }

  private async createSideChat(): Promise<void> {
    if (!this.canCreateSideChat()) { return; }
    const parent = this.app.active.id;
    const id = await this.app.createSideChat(parent);
    if (id && this.app.active.id === parent) { this.openDetailTab('side:' + id); }
  }

  private confirmDeleteSideChat(id: string): void {
    this.getUIContext().showAlertDialog({ title: t('删除旁聊？'), message: t('删除后无法恢复这段旁聊。'),
      primaryButton: { value: t('取消'), action: () => {} },
      secondaryButton: { value: t('删除'), action: () => {
        this.app.deleteThread(id).then((deleted: boolean) => { if (deleted) { this.removeDetailTab('side:' + id); } });
      } } });
  }

  private openConversationDetails(): void {
    this.getUIContext().getFocusController().clearFocus();
    this.showDetailContext = this.hasDetailTabs();
    if (!this.showDetailContext) { this.detailMaximized = false; }
    this.setDetailPane(true);
  }

  private compactDetailLauncher(): boolean {
    // With a tab open, details take its place without moving the divider or the conversation.
    const exitingTab = !this.detailPaneOpen && (this.workspacePresent || this.previewPresent || this.browserPresent);
    return (this.desktop || this.windowWidth >= 1240) && !exitingTab && !this.hasDetailTabs();
  }

  private detailHostVisible(): boolean { return this.detailOpen() && !this.compactDetailLauncher(); }

  private launcherInset(): number {
    if (!this.detailOpen() || !this.compactDetailLauncher()) { return 0; }
    const available = this.workbench().chatWidth;
    const reserve = LAUNCHER_WIDTH + LAUNCHER_GAP * 2;
    if (available < WorkbenchLayout.CHAT_MIN + reserve) { return 0; }
    // Move the centered transcript only as far as needed to clear the card.
    const slack = available - (this.desktop ? 784 : 800);
    return Math.max(0, Math.min(reserve, 2 * reserve - slack)) * this.detailReveal;
  }

  @Builder
  detailLauncher(floating: boolean) {
    DetailLauncher({ onFiles: () => this.addFilesTab(), onBrowser: () => this.openBrowser(),
      onConsole: () => this.openLinuxConsole(), onScript: () => this.openLinuxConsole('script'),
      desktop: this.desktop, floating: floating, maxHeight: Math.max(128, this.windowHeight - 72),
      project: this.app.activeProject?.name || this.app.active.displayTitle,
      sideChatAvailable: this.canCreateSideChat(), onSideChat: () => this.createSideChat(),
      context: () => { this.detailContext() }, canReturn: this.showDetailContext,
      showCollapse: this.detailCoversChat() || floating, onBack: () => { this.showDetailContext = false; },
      onClose: () => { this.setDetailPane(false, true); } })
  }

  @Builder
  detailLink(icon: Resource, label: string, compId: string, action: () => void) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: Space.md }) {
        SymbolGlyph(icon).fontSize(16).fontColor([$r('app.color.text_secondary')]).accessibilityLevel('no')
        Text(label).fontFamily(this.appearance.fontFamily).fontSize(14).layoutWeight(1).maxLines(1)
          .fontColor($r('app.color.text_primary')).ellipsisMode(EllipsisMode.CENTER)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }.width('100%')
    }.id(compId).width('100%').height(this.desktop ? 34 : 44).borderRadius(Radius.sm)
      .padding({ left: Space.md, right: Space.md }).backgroundColor(Color.Transparent)
      .hoverEffect(HoverEffect.Highlight).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
      .accessibilityText(label).bindTips(label, { appearingTime: 550 }).onClick(action)
  }

  @Builder
  detailContext() {
    if (this.app.sideChats().length) {
      Text(t('旁聊')).fontSize(13).fontWeight(FontWeight.Medium).padding({ top: Space.md, bottom: Space.xs })
      ForEach(this.app.sideChats(), (thread: ThreadViewModel) => {
        this.detailLink($r('sys.symbol.text_bubble_left_2'), thread.records.length ? thread.displayTitle : t('旁聊'),
          'reopen-side-chat-' + thread.id, () => this.openDetailTab('side:' + thread.id))
      }, (thread: ThreadViewModel) => thread.id)
    }
    ForEach(recentDeliveries(this.app.active.records), (file: PresentedFile, index: number) => {
      if (index === 0) {
        Text(t('最近产物')).fontSize(13).fontWeight(FontWeight.Medium).padding({ top: Space.md, bottom: Space.xs })
      }
      this.detailLink($r('sys.symbol.doc_text'), file.path, 'detail-file-' + index, () => this.openFiles(file.path))
    }, (file: PresentedFile, index: number) => index + ':' + file.path)
    if (this.desktop) {
      ForEach(recentBrowserPreviews(this.app.active.records, this.app.active.latestPreviewIds),
        (preview: BrowserStartPreview, index: number) => {
          if (index === 0) {
            Text(t('预览')).fontSize(13).fontWeight(FontWeight.Medium).padding({ top: Space.md, bottom: Space.xs })
          }
          this.detailLink($r('sys.symbol.worldclock'), preview.title || t('预览'), 'detail-preview-' + preview.id,
            () => this.openPreview(preview.messageId, preview.id))
        }, (preview: BrowserStartPreview, index: number) => index + ':' + preview.id)
    }
  }

  private workspaceClosed(): void {
    this.workspaceSearchRequest = 0;
    this.workspaceOwnerId = '';
    this.workspaceOpen = false;
    this.removeDetailTab('files');
  }

  private closePreview(): void {
    this.previewVisible = false;
    this.removeDetailTab('preview');
  }

  // Reuse an editor only within its workspace. A cancelled discard dialog keeps the old owner.
  private addFilesTab(find: boolean = false): void {
    if (!this.workspaceOpen || (this.workspaceOwnerId && this.workspaceOwnerId !== this.app.activeWorkspaceId)) {
      this.openFiles();
    } else if (!this.detailTabVisible('files')) { this.openDetailTab('files'); }
    if (find && this.desktop) { this.workspaceSearchRequest++; }
  }

  private toggleDetailPane(): void {
    this.getUIContext().getFocusController().clearFocus();
    if (this.detailPaneOpen) { this.setDetailPane(false, this.showDetailContext || !this.hasDetailTabs()); return; }
    const current = this.detailTabOrder().current();
    if (!current) { this.detailMaximized = false; }
    this.setDetailPane(true);
    if (current !== this.activeDetailTab) { this.activeDetailTab = current; }
    this.setDrawer(false);
  }

  private previewPresenceChanged(present: boolean): void {
    this.previewPresent = present;
    if (!present && !this.previewVisible) { this.previewId = ''; }
  }

  private browserPresenceChanged(present: boolean): void {
    this.browserPresent = present;
    if (present) { return; }
    if (this.browserClosing) {
      this.browserClosing = false;
      if (this.browser.open) { this.browser.close(); }
    }
    if (!this.browser.open) { this.hideBrowserTab(); }
  }

  private closeBrowser(): void {
    if (this.currentDetailTab() === 'browser') { this.getUIContext().getFocusController().clearFocus(); }
    this.browser.takeOver();
    this.browserClosing = this.browserPresent;
    this.hideBrowserTab();
    if (!this.browserClosing && this.browser.open) { this.browser.close(); }
  }

  // Collapsing the phone header hides the tab without closing the browser
  // session; the chat's browser status card can bring it back as a tab.
  private hideBrowserTab(): void {
    if (!this.detailTabs.includes('browser')) { return; }
    this.removeDetailTab('browser');
    this.offerAnnouncement();
  }
  private workbench(): WorkbenchLayout {
    return new WorkbenchLayout(this.onboardingActive ? 0 : this.windowWidth,
      this.detailOpen() && !this.detailMaximized && !this.compactDetailLauncher(), !this.historyCollapsed,
      this.historyPreferredWidth, this.detailPreferredWidth, this.desktop);
  }

  // Narrow windows open the drawer when the history column cannot fit.
  private toggleHistory(): void {
    if (this.drawerOpen) { this.setDrawer(false); return; }
    const layout = this.workbench();
    if (layout.expanded) { this.setHistoryCollapsed(true); }
    else if (layout.canExpand) { this.setHistoryCollapsed(false); }
    else { this.setDrawer(true); }
  }

  private setHistoryCollapsed(collapsed: boolean): void {
    if (this.historyCollapsed === collapsed) { return; }
    this.getUIContext().animateTo({ duration: this.appearance.effectStrength <= 0 ? 0 :
      this.desktop ? Motion.desktop : Motion.medium, curve: Motion.standard }, () => {
      this.historyCollapsed = collapsed;
    });
    if (this.desktop) {
      try { this.desktopLayoutPreferences?.saveCollapsed(collapsed); }
      catch (error) { Diagnostics.log('error', 'navigation', 'desktop_layout_save_failed', undefined, error as Error); }
    }
  }

  private restoreDesktopLayout(context: common.Context): void {
    try {
      const preferences = new DesktopLayoutPreferences(context);
      this.historyCollapsed = preferences.historyCollapsed();
      this.enterToSend = preferences.enterToSend();
      this.historyPreferredWidth = preferences.paneWidth(false);
      this.detailPreferredWidth = preferences.paneWidth(true);
      this.desktopLayoutPreferences = preferences;
    } catch (error) { Diagnostics.log('error', 'navigation', 'desktop_layout_load_failed', undefined, error as Error); }
  }

  private setEnterToSend(enabled: boolean): void {
    if (!this.desktop || this.enterToSend === enabled) { return; }
    try {
      if (!this.desktopLayoutPreferences) { throw new Error('Desktop preferences unavailable'); }
      this.desktopLayoutPreferences.saveEnterToSend(enabled);
      this.enterToSend = enabled;
    } catch (error) {
      Diagnostics.log('error', 'navigation', 'send_shortcut_save_failed', undefined, error as Error);
      this.shortcutNotice(t('无法保存发送快捷键，请重试。'));
    }
  }

  private saveDetailSelection(): void {
    const preferences = this.desktopLayoutPreferences;
    if (!this.desktop || !preferences || this.showDetailContext) { return; }
    const tab = this.currentDetailTab();
    try {
      if (this.detailPaneOpen && (tab === 'files' || tab === 'preview' || tab.startsWith('side:'))) {
        preferences.savePanelSelection({ threadId: this.app.active.id, tab: tab,
          messageId: tab === 'preview' ? this.previewMessageId : undefined,
          previewId: tab === 'preview' ? this.previewId : undefined });
      } else { preferences.savePanelSelection(); }
    } catch (error) { Diagnostics.log('error', 'navigation', 'desktop_layout_save_failed', undefined, error as Error); }
  }

  private async restoreDetailSelection(): Promise<void> {
    try {
      const selection = this.desktopLayoutPreferences?.panelSelection();
      if (!selection || selection.threadId !== this.app.active.id || this.detailPaneOpen) { return; }
      if (selection.tab === 'files') { this.addFilesTab(); }
      else if (selection.tab === 'preview' && selection.messageId && selection.previewId) {
        let message = this.app.active.records.find(item => item.id === selection.messageId);
        if (!message && this.app.active.historySize !== undefined) {
          await this.app.loadConversationHistory(selection.threadId);
          if (selection.threadId !== this.app.active.id || this.detailPaneOpen) { return; }
          message = this.app.active.records.find(item => item.id === selection.messageId);
        }
        const previewMessage = message;
        if (previewMessage && (previewMessage.steps || []).some((step, index) => stepPreviews(previewMessage.id, step, index,
          this.app.active.latestPreviewIds, true).some(preview => preview.id === selection.previewId))) {
          this.openPreview(selection.messageId, selection.previewId);
        }
      } else if (selection.tab.startsWith('side:') && this.sideChatForTab(selection.tab)) { this.openDetailTab(selection.tab); }
    } catch (error) { Diagnostics.log('error', 'navigation', 'desktop_layout_load_failed', undefined, error as Error); }
  }

  // Focus search in the sidebar when present, otherwise reveal the overlay drawer.
  private openHistorySearch(): void {
    if (!this.workbench().expanded) { this.setDrawer(true); }
    this.historySearchRequest++;
  }

  private runNavigationShortcut(action: NavigationShortcut): void {
    if (!this.foreground || !this.app.ready || this.paths.size() > 0 || this.onboardingActive ||
      this.showToolScope || this.keyboardShortcutsOpen || this.historyProjectSheetOpen || this.startupBackupDialog || this.startupBackupRestoring ||
      this.experienceDialog || this.announcementDialog || this.reviewDialog || this.ratingOpen || this.drawerDragging) { return; }
    switch (action) {
      case 'new-chat':
        this.createChat(this.desktop && !this.remoteChat.device ? this.app.activeProject?.id : undefined);
        break;
      case 'search':
        if (this.largeScreen) { this.showDesktopCommands(); }
        else if (this.app.canNavigate) { this.openHistorySearch(); }
        break;
      case 'history':
        if (this.drawerOpen) { this.setDrawer(false); } else { this.toggleHistory(); }
        break;
      case 'settings':
        if (this.drawerOpen) { this.setDrawer(false); }
        this.openSettings();
        break;
      case 'linux-console':
        if (this.detailTabVisible('linux') && this.linuxDesk.tab === 'terminal') { this.setDetailPane(false); }
        else { this.openLinuxConsole(); }
        break;
      case 'workspace':
        if (!this.app.busy) {
          if (this.drawerOpen) { this.setDrawer(false); }
          this.addFilesTab(true);
        }
        break;
      case 'help':
        this.showKeyboardShortcuts();
        break;
    }
  }

  private showKeyboardShortcuts(): void {
    if (this.keyboardShortcutsOpen) { return; }
    const width = Math.min(600, WorkbenchLayout.dialogWidth(this.windowWidth));
    this.keyboardShortcutsOpen = true;
    try {
      this.keyboardShortcutsDialog = new CustomDialogController({
        builder: KeyboardShortcutsDialog({ desktop: this.desktop, commandSearch: this.largeScreen, enterToSend: this.enterToSend }),
        autoCancel: true, alignment: DialogAlignment.Center, width: width > 0 ? width : undefined,
        cornerRadius: Radius.xl, backgroundColor: $r('app.color.page_background'),
        systemMaterial: this.appearance.noMaterial,
        onDidDisappear: () => { this.keyboardShortcutsDialog = undefined; this.keyboardShortcutsOpen = false; }
      });
      this.keyboardShortcutsDialog.open();
    } catch (error) {
      this.keyboardShortcutsDialog = undefined; this.keyboardShortcutsOpen = false;
      Diagnostics.log('error', 'navigation', 'keyboard_shortcuts_open_failed', undefined, error as Error);
      this.shortcutNotice(t('界面操作失败：') + (error as Error).message);
    }
  }

  private desktopCommandsAvailable(): boolean {
    return this.largeScreen && this.foreground && this.app.ready && this.privacyAllowed && this.paths.size() === 0 &&
      !this.onboardingActive && !this.showToolScope && !this.keyboardShortcutsOpen && !this.historyProjectSheetOpen &&
      !this.startupBackupDialog && !this.startupBackupRestoring && !this.experienceDialog && !this.announcementDialog && !this.reviewDialog &&
      !this.ratingOpen && !this.drawerDragging;
  }

  private desktopCommands(): DesktopCommandItem[] {
    const items: DesktopCommandItem[] = [];
    if (this.app.canNavigate) {
      const project = this.app.activeProject;
      items.push(new DesktopCommandItem('new-chat', t('新建对话'), project?.name || t('普通聊天')));
      if (project) { items.push(new DesktopCommandItem('standalone', t('新建普通对话'))); }
      items.push(new DesktopCommandItem('history', t('搜索对话')));
    }
    if (!this.remoteChat.device && !this.detailCoversChat()) {
      if (this.app.active.records.length) { items.push(new DesktopCommandItem('find', t('在对话中查找'))); }
      if (!this.app.active.archived) { items.push(new DesktopCommandItem('focus', t('聚焦消息输入框'))); }
      if (this.desktop && !this.app.active.archived && !this.app.busy && !this.app.saveError) {
        items.push(new DesktopCommandItem('model', t('选择模型'), this.app.modelDisplayName(this.app.active.modelRef)));
      }
    }
    if (!this.app.busy) { items.push(new DesktopCommandItem('files', t('工作区文件'))); }
    if (!this.browser.permissionSaving && !this.app.saveError) { items.push(new DesktopCommandItem('browser', t('应用内浏览器'))); }
    items.push(new DesktopCommandItem('linux-console', t('Linux 终端')),
      new DesktopCommandItem('linux-script', t('Linux 脚本'), 'Python · Shell · Node.js · TSX'),
      new DesktopCommandItem('detail', this.detailPaneOpen ? t('关闭侧栏') : t('打开侧栏')),
      new DesktopCommandItem('tools', t('记忆与工具')), new DesktopCommandItem('skills', t('技能')),
      new DesktopCommandItem('life-panels', t('生活看板')), new DesktopCommandItem('settings', t('设置')),
      new DesktopCommandItem('help', t('键盘快捷键')));
    if (this.canCreateSideChat()) { items.push(new DesktopCommandItem('side-chat', t('新建旁聊'))); }
    const shortcuts = chatShortcuts(this.desktop, this.largeScreen);
    for (const item of items) {
      const action = item.action === 'files' ? 'workspace' : item.action;
      if (action !== 'history') {
        item.shortcut = shortcuts.find(shortcut => shortcut.action === action)?.chord || '';
      }
    }
    return items;
  }

  private showDesktopCommands(): void {
    // Keep the launcher focusable while the modal manages focus and blocks clicks behind it.
    if (this.desktopCommandsOpen || !this.desktopCommandsAvailable()) { return; }
    this.desktopCommandsOpen = true;
    this.chosenDesktopCommand = undefined;
    const width = Math.min(560, WorkbenchLayout.dialogWidth(this.windowWidth));
    try {
      this.desktopCommandsDialog = new CustomDialogController({
        builder: DesktopCommandDialog({ app: this.app, desktop: this.desktop, commands: this.desktopCommands(),
          onChoose: (item: DesktopCommandItem) => { this.chosenDesktopCommand = item; } }),
        autoCancel: true, alignment: this.desktop ? DialogAlignment.Top : DialogAlignment.Center,
        offset: this.desktop ? { dx: 0, dy: '14%' } : undefined, width: width > 0 ? width : undefined,
        cornerRadius: Radius.lg, backgroundColor: $r('app.color.page_background'), systemMaterial: this.appearance.noMaterial,
        onDidDisappear: () => {
          const command = this.chosenDesktopCommand;
          this.chosenDesktopCommand = undefined;
          this.desktopCommandsDialog = undefined;
          this.desktopCommandsOpen = false;
          if (command && this.desktopCommandsAvailable()) {
            this.runDesktopCommand(command).catch((error: Error) => this.desktopCommandFailed(error));
          } else { this.offerAnnouncement(); }
        }
      });
      this.desktopCommandsDialog.open();
    } catch (error) {
      this.desktopCommandsDialog = undefined;
      this.desktopCommandsOpen = false;
      this.desktopCommandFailed(error as Error);
    }
  }

  private shortcutNotice(message: string): void {
    try { this.getUIContext().getPromptAction().showToast({ systemMaterial: this.appearance.surface, message: message }); }
    catch (error) { Diagnostics.log('warn', 'navigation', 'shortcut_notice_failed', undefined, error as Error); }
  }

  private desktopCommandFailed(error: Error): void {
    Diagnostics.log('error', 'navigation', 'desktop_command_failed', undefined, error);
    this.shortcutNotice(t('界面操作失败：') + error.message);
  }

  private async runDesktopCommand(item: DesktopCommandItem): Promise<void> {
    if (item.action !== 'history' && this.drawerOpen) { this.setDrawer(false); }
    switch (item.action) {
      case 'thread': {
        if (!this.app.canNavigate) { return; }
        const opened = item.messageId ? await this.app.openMessage(item.id, item.messageId, item.query) : await this.app.selectThread(item.id);
        if (opened) { this.leaveRemoteChat(); }
        else { throw new Error(this.app.saveError || this.app.error || t('无法打开对话。')); }
        break;
      }
      case 'new-chat': await this.createChat(this.remoteChat.device ? undefined : this.app.activeProject?.id); break;
      case 'standalone': await this.createChat(); break;
      case 'history':
        if (this.app.canNavigate) {
          if (this.detailPaneOpen && !this.workbench().docked) { this.setDetailPane(false); }
          this.openHistorySearch();
        }
        break;
      case 'find': if (!this.remoteChat.device && !this.detailCoversChat()) { this.navigatorRequest++; } break;
      case 'focus': if (!this.remoteChat.device && !this.detailCoversChat()) { this.focusDraftRequest++; } break;
      case 'model': if (this.desktop && !this.remoteChat.device && !this.detailCoversChat()) { this.modelPickerRequest++; } break;
      case 'files':
        if (!this.app.busy) { this.addFilesTab(true); }
        break;
      case 'browser': if (!this.app.saveError) { this.openBrowser(); } break;
      case 'linux-console': this.openLinuxConsole(); break;
      case 'linux-script': this.openLinuxConsole('script'); break;
      case 'detail': this.toggleDetailPane(); break;
      case 'side-chat': await this.createSideChat(); break;
      case 'tools': this.openTools('memory'); break;
      case 'skills': this.paths.pushPath({ name: 'skills' }); break;
      case 'life-panels': this.openLifePanels(); break;
      case 'settings': this.openSettings(); break;
      case 'help': this.showKeyboardShortcuts(); break;
    }
  }

  private beginResize(detail: boolean): void {
    const layout = this.workbench();
    this.resizeBase = detail ? layout.detailWidth : layout.historyWidth;
    this.resizeStartPreference = detail ? this.detailPreferredWidth : this.historyPreferredWidth;
    this.resizeCollapsePane = '';
  }

  private resizeHistory(dx: number): void {
    const layout = this.workbench();
    const width = this.resizeBase + dx;
    this.resizeCollapsePane = width <= layout.historyMinWidth - WorkbenchLayout.RESIZE_COLLAPSE_OVERSHOOT ? 'history' : '';
    this.historyPreferredWidth = Math.max(layout.historyMinWidth, Math.min(layout.historyMaxWidth, width));
  }

  private resizeDetail(dx: number): void {
    const layout = this.workbench();
    const width = this.resizeBase - dx;
    this.resizeCollapsePane = width <= WorkbenchLayout.DETAIL_MIN - WorkbenchLayout.RESIZE_COLLAPSE_OVERSHOOT ? 'detail' : '';
    this.detailPreferredWidth = Math.max(WorkbenchLayout.DETAIL_MIN, Math.min(layout.detailMaxWidth, width));
  }

  private endResize(detail: boolean, cancelled: boolean): void {
    const collapse = this.resizeCollapsePane === (detail ? 'detail' : 'history');
    this.resizeCollapsePane = '';
    if (cancelled || collapse) {
      if (detail) { this.detailPreferredWidth = this.resizeStartPreference; }
      else { this.historyPreferredWidth = this.resizeStartPreference; }
      if (!cancelled) {
        if (detail) { this.toggleDetailPane(); }
        else { this.setHistoryCollapsed(true); }
      }
      return;
    }
    const layout = this.workbench();
    if (detail ? !layout.docked : !layout.expanded) { return; }
    const width = detail ? layout.detailWidth : layout.historyWidth;
    if (detail) { this.detailPreferredWidth = width; }
    else { this.historyPreferredWidth = width; }
    if (this.desktop) { this.saveDesktopPaneWidth(detail, width); }
  }

  private saveDesktopPaneWidth(detail: boolean, width: number): void {
    try { this.desktopLayoutPreferences?.saveWidth(detail, width); }
    catch (error) { Diagnostics.log('error', 'navigation', 'desktop_layout_save_failed', undefined, error as Error); }
  }

  private resetDesktopPane(detail: boolean): void {
    if (detail) { this.detailPreferredWidth = 0; }
    else { this.historyPreferredWidth = 0; }
    this.saveDesktopPaneWidth(detail, 0);
  }

  private windowChanged(width: number): void {
    if (width <= 0 || width === this.windowWidth) { return; }
    this.windowWidth = width;
    this.largeScreen = this.desktop || width >= WorkbenchLayout.WORKBENCH_MIN;
    if (!this.largeScreen && this.detailPaneOpen) {
      // A compact touch window has no launcher. Reveal the retained tab or the chat.
      this.showDetailContext = false;
      if (!this.currentDetailTab()) { this.setDetailPane(false, true); }
    }
    if (this.desktop ? this.workbench().expanded : this.workbench().historyWidth > 0) {
      // Invalidate any closing animation; the same history host becomes the sidebar.
      this.drawerAnimation++; this.drawerOpen = false; this.drawerDragging = false;
      this.drawerReveal = 0; this.drawerContentActive = false;
    }
  }

  private handleWorkbenchEscape(event: KeyEvent): void {
    if (event.type !== KeyType.Down || event.keyCode !== KeyCode.KEYCODE_ESCAPE || this.paths.size() > 0) { return; }
    if (this.drawerOpen) { this.setDrawer(false); }
    else if (this.detailPaneOpen && this.showDetailContext) { this.showDetailContext = false; }
    else if (this.detailPaneOpen) { this.setDetailPane(false, !this.currentDetailTab()); }
    else { return; }
    event.stopPropagation();
  }
  private openPreview(messageId: string, previewId: string): void {
    experiencePlan.action(messageId, 'openedPreview');
    this.previewThreadId = this.app.active.id; this.previewMessageId = messageId; this.previewId = previewId; this.previewVisible = true;
    this.openDetailTab('preview');
  }

  onBackPress(): boolean {
    if (this.deviceGroupVisible) { return false; }
    if (this.remoteChat?.device && !this.drawerOpen && this.paths.size() === 0) {
      this.leaveRemoteChat(); return true;
    }
    const active = this.currentDetailTab();
    if (this.detailPaneOpen && active === 'browser') {
      if (this.browser.editingAddress) { this.getUIContext().getFocusController().clearFocus(); return true; }
      if (this.browser.owner === 'user' && this.browser.userBack()) { return true; }
      this.hideBrowserTab(); return true;
    }
    if (this.drawerOpen || this.drawerDragging) {
      this.setDrawer(false);
      return true;
    }
    if (this.detailPaneOpen && this.showDetailContext) { this.showDetailContext = false; return true; }
    if (this.detailPaneOpen && active === 'linux' && this.linuxDesk.back()) { return true; }
    if (this.detailPaneOpen && active === 'preview' && this.hasPreview()) { this.closePreview(); return true; }
    if (this.detailPaneOpen && active === 'files' && this.workspaceOpen) { this.workspaceCloseRequest++; return true; }
    if (this.detailPaneOpen) { this.setDetailPane(false, !this.hasDetailTabs()); return true; }
    return false;
  }

  private revealBrowserTab(): void {
    this.browserClosing = false;
    this.openDetailTab('browser');
  }

  private async openUtilityMenu(): Promise<void> {
    if (!this.app.ready || this.toolMenuOpen) { return; }
    this.toolMenuOpen = true;
    try {
      const result = await this.getUIContext().getPromptAction().showActionMenu({ buttons: [
        { text: t('应用内浏览器'), color: $r('app.color.text_primary') },
        { text: t('Linux 终端'), color: $r('app.color.text_primary') },
        { text: t('Linux 脚本'), color: $r('app.color.text_primary') },
        { text: t('Linux 运行记录'), color: $r('app.color.text_primary') }
      ] });
      if (!this.foreground) { return; }
      if (result.index === 0) { this.openBrowser(); }
      if (result.index === 1) { this.openLinuxConsole(); }
      if (result.index === 2) { this.openLinuxConsole('script'); }
      if (result.index === 3) { this.openLinuxConsole('tasks'); }
    } catch (error) {
      const failure = error as BusinessError;
      if (!failure.message.toLowerCase().includes('cancel')) {
        Diagnostics.log('warn', 'linux-console', 'menu_failed', {}, failure);
        showNotice(this.getUIContext(), { systemMaterial: this.appearance.surface, message: t('无法打开工具列表。') });
      }
    } finally { this.toolMenuOpen = false; }
  }

  private manageLinux(place: string): void {
    this.linuxSheetOpen = false;
    // Keep the dock mounted, but yield its full window to the settings destination.
    // Returning to the navigation bar restores the same pane and its maximization.
    if (place === 'detail') {
      this.settingsSection = 'tools';
      this.rootSection = 'settings';
    }
    this.paths.pushPath({ name: 'sandbox-management', param: place }, { launchMode: LaunchMode.POP_TO_SINGLETON });
  }

  private openLinuxConsole(tab: 'terminal' | 'script' | 'tasks' = 'terminal', fromDetailSettings: boolean = false): void {
    this.linuxDesk.bind(this.app.active.id, this.app.activeWorkspaceId);
    // Mounting the terminal starts the VM and fixes the available network adapter for this session.
    if (tab === 'tasks') { this.linuxDesk.inspect(this.app.active.id); }
    else { this.linuxDesk.tab = tab; }
    if (fromDetailSettings && this.detailTabVisible('linux')) {
      this.paths.pop();
      return;
    }
    if (this.largeScreen && !this.paths.size() && !this.remoteChat.device) {
      this.openDetailTab('linux');
      return;
    }
    if (this.detailOpen()) { this.setDetailPane(false); }
    this.paths.pushPath({ name: 'linux-console' }, { launchMode: LaunchMode.POP_TO_SINGLETON });
  }

  private inspectLinuxTask(execution: ToolExecutionViewModel): void {
    this.linuxDesk.bind(this.app.active.id, this.app.activeWorkspaceId);
    this.linuxDesk.inspect(this.app.active.id, execution);
    this.showLinuxTask(webLaunch(commandFrom(execution.call.function.arguments)));
  }

  private showLinuxTask(web: boolean): void {
    if (this.largeScreen) { this.openDetailTab('linux'); }
    else { this.linuxWebSheet = web; this.linuxSheetOpen = true; }
  }

  private inspectLinuxWeb(taskId: number): void {
    const runtime = linuxRuntime.snapshot();
    this.linuxDesk.bind(this.app.active.id, this.app.activeWorkspaceId);
    if (runtime.running?.id !== taskId || runtime.stopping || runtime.fault) {
      this.linuxNotice(t('Web 应用已停止。'));
      return;
    }
    if (this.linuxDesk.inspectWeb(this.app.active, runtime.running)) { this.showLinuxTask(true); }
    else { this.linuxNotice(t('找不到启动记录，请在沙盒管理中查看当前任务。')); }
  }

  private linuxNotice(message: string): void {
    showNotice(this.getUIContext(), { systemMaterial: this.appearance.surface, message: message });
  }

  private canEditLinux(): boolean {
    return this.app.canQueueInput && !this.app.saveError && this.app.productivity.options?.readOnly !== true && !this.remoteChat.device;
  }

  private editLinuxScript(script: LinuxScript, reveal?: () => void): void {
    if (!this.canEditLinux()) { return; }
    const threadId = this.app.active.id;
    const owner = this.app.activeWorkspaceId;
    this.linuxDesk.bind(threadId, owner);
    const current = this.linuxDesk.script;
    if (current.saving) { this.linuxNotice(t('保存中…')); return; }
    if (reveal && script !== current && current.sameSavedEntry(script)) {
      current.showCode();
      script = current;
    }
    const open = (): void => {
      if (this.app.active.id !== threadId || this.app.activeWorkspaceId !== owner || !this.canEditLinux()) { return; }
      this.getUIContext().getFocusController().clearFocus();
      this.linuxDesk.edit(script);
      if (reveal) { reveal(); }
      else if (this.linuxSheetOpen) {
        this.linuxSheetOpen = false;
        this.paths.pushPath({ name: 'linux-console' }, { launchMode: LaunchMode.POP_TO_SINGLETON });
      }
    };
    if (current !== script && current.hasDraft()) {
      this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface, title: t('替换当前脚本草稿？'),
        message: t('当前代码、文件映射和参数将被替换。'),
        primaryButton: { value: t('继续编辑'), action: () => {} },
        secondaryButton: { value: t('替换'), fontColor: $r('app.color.danger'), action: open } });
    } else { open(); }
  }

  private linuxInput(path: string, reveal: () => void): void {
    if (!this.canEditLinux()) { return; }
    this.linuxDesk.bind(this.app.active.id, this.app.activeWorkspaceId);
    try {
      this.linuxDesk.script.addInput(path);
      this.editLinuxScript(this.linuxDesk.script, reveal);
    } catch (error) { this.linuxNotice((error as Error).message); }
  }

  private async createLinuxWebProject(): Promise<void> {
    const desk = this.linuxDesk;
    const current = desk.script;
    if (!this.canEditLinux() || current.saving || current.hasDraft() || current.savedPath) { return; }
    const owner = desk.workspaceId;
    current.saving = true;
    try {
      const actions = new LinuxScriptActions(this.getUIContext().getHostContext() as common.UIAbilityContext, this.app, desk);
      const entry = await actions.createWebProject();
      if (owner === this.workspaceOwnerId) { this.linuxFilesChanged++; }
      if (desk.script === current && !current.hasDraft() && this.app.activeWorkspaceId === owner) {
        desk.edit(entry);
        this.linuxNotice(t('已创建 {0}', [entry.path]));
      }
    } catch (error) { current.error = (error as Error).message; }
    finally { current.saving = false; }
  }

  private async saveLinuxScript(): Promise<void> {
    const desk = this.linuxDesk;
    const script = desk.script;
    const owner = desk.workspaceId;
    if (script.saving) { return; }
    script.error = '';
    try {
      const actions = new LinuxScriptActions(this.getUIContext().getHostContext() as common.UIAbilityContext, this.app, desk);
      await actions.save(script);
      if (owner === this.workspaceOwnerId) { this.linuxFilesChanged++; }
      if (this.linuxDesk.script === script) { this.linuxNotice(t('已保存') + ' · ' + script.savedPath); }
    } catch (error) { script.error = (error as Error).message; }
  }

  private async runLinuxScript(script: LinuxScript, web?: LinuxWebOptions): Promise<void> {
    const desk = this.linuxDesk;
    const owner = desk.workspaceId;
    if (script.saving || !this.canEditLinux()) { return; }
    script.error = '';
    try {
      this.getUIContext().getFocusController().clearFocus();
      const actions = new LinuxScriptActions(this.getUIContext().getHostContext() as common.UIAbilityContext, this.app, desk);
      const published = await actions.run(desk, script, web);
      if (published && owner === this.workspaceOwnerId) { this.linuxFilesChanged++; }
    } catch (error) {
      if (desk.script === script && desk.tab === 'script') { script.error = (error as Error).message; }
      else { this.linuxNotice((error as Error).message); }
    }
  }

  private quoteLinux(text: string): void {
    const threadId = this.linuxDesk.threadId;
    const insert = (): void => {
      if (this.remoteChat.device || !this.app.canQueueInput || this.app.active.id !== threadId || !text) { return; }
      const draft = this.app.draft;
      const content = draft ? draft + '\n\n' + text : text;
      if (content.length > MAX_INPUT_TEXT) {
        this.linuxNotice(t('草稿过长，请精简后再引用。'));
        return;
      }
      this.app.setDraft(content, threadId);
      this.linuxSheetOpen = false;
      this.revealChat();
      if (this.detailCoversChat()) { this.setDetailPane(false); }
      this.focusDraftRequest++;
    };
    if (this.paths.size()) { this.returnFromSettings(false, insert); } else { insert(); }
  }

  @Builder
  private linuxPanel(place: string) {
    LinuxWorkbenchPanel({ desk: this.linuxDesk, project: !!this.app.activeProject, thread: this.app.active, sheet: place === 'sheet',
      workspaceId: this.app.ready ? this.app.activeWorkspaceId : '', writable: this.canEditLinux(),
      canAsk: !this.remoteChat.device && this.app.canQueueInput,
      onEdit: (script: LinuxScript) => this.editLinuxScript(script),
      onOpenScript: (command, signal) => new LinuxScriptActions(
        this.getUIContext().getHostContext() as common.UIAbilityContext, this.app, this.linuxDesk).openScript(command, signal),
      onListInputs: (directory, signal, offset) => new LinuxScriptActions(
        this.getUIContext().getHostContext() as common.UIAbilityContext, this.app, this.linuxDesk).listInputs(directory, signal, offset),
      onReadManifest: (path: string) => new LinuxScriptActions(
        this.getUIContext().getHostContext() as common.UIAbilityContext, this.app, this.linuxDesk).readManifest(path),
      onCreateWebProject: () => this.createLinuxWebProject(),
      onExportPreview: async (execution, path, signal) => {
        const desk = this.linuxDesk;
        const owner = desk.workspaceId;
        const actions = new LinuxScriptActions(this.getUIContext().getHostContext() as common.UIAbilityContext, this.app, desk);
        await actions.exportPreview(desk, execution, path, signal);
        if (owner === this.workspaceOwnerId) { this.linuxFilesChanged++; }
        if (this.app.activeWorkspaceId === owner) { this.linuxNotice(t('已保存') + ' · ' + path); }
      },
      onOutputConflicts: (path, signal) => new LinuxScriptActions(
        this.getUIContext().getHostContext() as common.UIAbilityContext, this.app, this.linuxDesk).outputConflicts(path, signal),
      onSave: () => this.saveLinuxScript(), onRun: (script: LinuxScript, web?: LinuxWebOptions) => this.runLinuxScript(script, web),
      onAsk: (text: string) => this.quoteLinux(text),
      onFocusChange: (focused: boolean) => { this.linuxFocus = focused; },
      tabbed: place === 'detail' && (this.largeScreen || this.workbench().docked),
      active: this.foreground && (place === 'page' ? this.linuxConsoleShown :
        place === 'sheet' ? this.linuxSheetOpen : this.detailTabVisible('linux') && this.chatVisible && !this.rootSection && !this.linuxSheetOpen),
      onBack: () => {
        if (place === 'sheet') { this.linuxSheetOpen = false; }
        else if (this.linuxDesk.back()) { return; }
        else if (place === 'page') { this.paths.pop(); }
        else { this.setDetailPane(false); }
      },
      onManage: () => this.manageLinux(place),
      onFile: (path: string) => this.openLinuxFiles(place, path) })
  }

  private openLinuxFiles(place: string, path: string): void {
    if (place === 'detail' && (this.largeScreen || this.workbench().docked)) {
      this.openFiles(path);
      return;
    }
    // Stack the file over the phone workbench. Clearing the stack here loses
    // the live receipt, terminal viewport and any settings page underneath.
    if (place === 'detail') { this.rootSection = 'files'; }
    const route: LinuxFilesRoute = { path: path, fromSheet: place === 'sheet' };
    this.linuxSheetOpen = false;
    this.paths.pushPath({ name: 'linux-files', param: route }, { launchMode: LaunchMode.POP_TO_SINGLETON });
  }

  private closeLinuxFiles(route: LinuxFilesRoute): void {
    this.paths.pop();
    if (route.fromSheet) { this.linuxSheetOpen = true; }
    if (this.workspaceOwnerId === this.app.activeWorkspaceId) { this.linuxFilesChanged++; }
  }

  @Builder
  private linuxFilesPage(route: LinuxFilesRoute) {
    NavDestination() {
      WorkspacePanel({ app: this.app, desktop: this.desktop, embedded: true, initialPath: route.path,
        returnFromPreview: !!route.path, closeRequest: this.linuxFilesBack,
        linuxFilesChanged: this.linuxFilesChanged, linuxEditable: this.canEditLinux() && linuxRuntime.available,
        onLinuxScript: (path: string, content: string, version: string) =>
          this.editLinuxScript(LinuxScript.fromFile(path, content, version), () => this.closeLinuxFiles(route)),
        onLinuxInput: (path: string) => this.linuxInput(path, () => this.closeLinuxFiles(route)),
        onClose: () => this.closeLinuxFiles(route) })
    }
      .hideTitleBar(true).backgroundColor($r('app.color.page_background'))
      .onBackPressed(() => { this.linuxFilesBack++; return true; })
  }

  private openBrowser(): void {
    if (this.browser.permissionSaving) { return; }
    if (this.browser.policy !== 'enabled') {
      this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface, title: t('允许启用应用内浏览器？'),
        message: t('启用后，你和 Tinybot 可以使用同一个浏览器。你可以随时接管，也可以在设置中关闭。助手读取的网页内容会发送给当前模型。'),
        primaryButton: { value: t('取消'), action: () => {} },
        secondaryButton: { value: t('允许并启用'), action: () => this.enableAndOpenBrowser() } });
      return;
    }
    try { this.browser.openForUser(); this.revealBrowserTab(); }
    catch (error) {
      this.browser.report((error as Error).message);
      showNotice(this.getUIContext(), { systemMaterial: this.appearance.surface, message: (error as Error).message });
    }
  }

  private async enableAndOpenBrowser(): Promise<void> {
    if (this.browser.permissionSaving) { return; }
    try { await this.browser.setEnabled(true); this.openBrowser(); }
    catch (error) {
      showNotice(this.getUIContext(), { systemMaterial: this.appearance.surface, message: (error as Error).message });
    }
  }
  private async addBrowserAnnotation(threadId: string, pixel: image.PixelMap, page: AnnotationPage | undefined, note: string): Promise<void> {
    if (threadId !== this.app.active.id) { throw new Error(t('对话已切换，请在当前对话重新添加附件。')); }
    if (!this.app.canQueueInput || this.app.active.attachments.length >= MAX_MESSAGE_ATTACHMENTS) { throw new Error(t('当前无法添加附件，请稍后重试。')); }
    const item = page ? await Attachments.saveBrowserAnnotation(pixel) : await Attachments.saveBrowserScreenshot(pixel);
    if (page) { item.browserAnnotation = browserAnnotationContent(page, note); }
    await this.app.appendDraftAttachment(threadId, item);
    this.paths.clear(); this.rootSection = ''; this.setDrawer(false); this.hideBrowserTab();
  }

  aboutToDisappear(): void {
    this.deviceGroup.disable();
    this.privacy.onPageHide();
    this.panelUpdates?.setActive(false);
    autoCloudBackup.dispose();
    this.experienceDialog?.close();
    this.reviewDisposed = true; this.closeReviewInvitation(); this.startupBackupDialog?.close();
    this.closeAnnouncement();
    this.keyboardShortcutsDialog?.close();
    this.chosenDesktopCommand = undefined;
    this.desktopCommandsDialog?.close();
    this.unsubscribeLaunch?.(); this.unsubscribeLaunch = undefined;
    this.app.stop();
    this.app.flushDraft();
    this.app.providerEditor.apiKey = '';
  }

  private setDrawer(open: boolean): void {
    this.getUIContext().getFocusController().clearFocus();
    this.drawerDragging = false;
    this.drawerOpen = open;
    if (open) { this.drawerContentActive = true; }
    const animation = ++this.drawerAnimation;
    const duration = this.appearance.effectStrength <= 0 ? 0 :
      this.desktop || this.appearance.effectStrength <= 0.35 ? Motion.fast : Motion.drawer;
    this.getUIContext().animateTo({ duration, curve: Motion.drawerCurve, onFinish: () => {
      if (animation === this.drawerAnimation && !this.drawerOpen && !this.drawerDragging) {
        this.drawerContentActive = false;
      }
    } }, () => {
      this.drawerReveal = open ? 1 : 0;
    });
  }

  private startDrawerDrag(event: GestureEvent, fromChat: boolean = false): void {
    if (this.workbench().expanded || !this.app.ready || (fromChat && (this.drawerOpen || event.offsetX <= 0 ||
      event.offsetX <= Math.abs(event.offsetY) * 1.5))) { return; }
    this.getUIContext().getFocusController().clearFocus();
    this.drawerDragStart = this.drawerReveal;
    this.drawerAnimation++;
    this.drawerContentActive = true;
    this.drawerDragging = true;
    this.updateDrawerDrag(event);
  }

  private updateDrawerDrag(event: GestureEvent): void {
    if (!this.drawerDragging) { return; }
    // No animation during the gesture: pausing or reversing the finger immediately moves the drawer.
    this.drawerReveal = Math.max(0, Math.min(1, this.drawerDragStart + event.offsetX / this.drawerWidth));
  }

  private endDrawerDrag(event: GestureEvent): void {
    if (!this.drawerDragging) { return; }
    this.updateDrawerDrag(event);
    // A deliberate flick follows its direction; a slow release settles at the nearest edge.
    const open = Math.abs(event.velocityX) >= 600 ? event.velocityX > 0 : this.drawerReveal >= 0.5;
    this.setDrawer(open);
  }

  private cancelDrawerDrag(): void {
    if (this.drawerDragging) { this.setDrawer(this.drawerOpen); }
  }

  private confirmProviderDiscard(onDiscard: () => void): boolean {
    if (this.app.busy) { return true; }
    if (!this.app.providerEditor.hasChanges) { return false; }
    this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface, title: t('放弃未保存的修改？'), message: t('离开后，本次对服务配置的修改不会保存。'),
      primaryButton: { value: t('继续编辑'), action: () => {} },
      secondaryButton: { value: t('放弃'), fontColor: $r('app.color.danger'), action: onDiscard } });
    return true;
  }

  private confirmSkillDiscard(onDiscard: () => void): boolean {
    if (this.app.sharedBusy) { return true; }
    if (!this.app.skillEditor.hasChanges) { return false; }
    this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface, title: t('放弃未保存的修改？'),
      message: t('离开后，本次对技能和参考文件的修改都会丢失。'),
      primaryButton: { value: t('继续编辑'), action: () => {} },
      secondaryButton: { value: t('放弃'), fontColor: $r('app.color.danger'), action: onDiscard } });
    return true;
  }

  private confirmRootNavigation(name: string, discardConfirmed: boolean, onDiscard: () => void): boolean {
    const names = this.paths.getAllPathName();
    const root = names.indexOf(name);
    if (root < 0) { return false; }
    const nested = names.slice(root + 1);
    if (nested.includes('skill-editor')) {
      return discardConfirmed ? this.app.sharedBusy : this.confirmSkillDiscard(onDiscard);
    }
    if (!nested.includes('provider')) { return false; }
    if (discardConfirmed) { return this.app.busy; }
    return this.confirmProviderDiscard(onDiscard);
  }

  private returnFromSettings(confirmed: boolean = false, resume: () => void = () => this.revealChat()): void {
    if (this.paths.getAllPathName().includes('skill-editor') && !confirmed &&
      this.confirmSkillDiscard(() => this.returnFromSettings(true, resume))) { return; }
    if (this.paths.getAllPathName().includes('provider') && !confirmed &&
      this.confirmProviderDiscard(() => this.returnFromSettings(true, resume))) { return; }
    if (this.app.busy) { return; }
    resume();
  }

  private selectSettingsSection(section: string, confirmed: boolean = false): void {
    if (this.confirmRootNavigation('settings', confirmed, () => this.selectSettingsSection(section, true))) { return; }
    this.closeSettingsSearch();
    this.settingsFromOverview = false;
    this.settingsSearchTarget = '';
    this.settingsSection = section;
    this.openSettings(true, section);
  }

  private settingsSectionChanged(): void {
    if (!this.desktop || !this.settingsActive || this.settingsSearchOpen) { return; }
    Motion.swap(this.getUIContext(), this.appearance.effectStrength, true, (value: number) => {
      this.settingsShift = value;
    });
  }

  private settingsPageChanged(index: number): void {
    const section = SETTINGS_CATEGORIES[index]?.key;
    if (!section || this.settingsSection === 'overview' || this.settingsSection === section || !this.settingsActive) { return; }
    this.settingsSearchTarget = '';
    this.settingsSection = section;
  }

  private settingsPageScrolled(index: number, position: number): void {
    if (!this.settingsPagesScrolling || !this.settingsActive || this.settingsSearchOpen) { return; }
    // Each visible page reports its own position, so their index minus position gives the same progress.
    const progress = Math.max(0, Math.min(SETTINGS_CATEGORIES.length - 1, index - position));
    if (Math.abs(progress - this.settingsPageProgress) >= 0.001) { this.settingsPageProgress = progress; }
  }

  private settingsPageScrollState(state: ScrollState): void {
    this.settingsPagesScrolling = state !== ScrollState.Idle;
    if (!this.settingsPagesScrolling) { this.settingsPageProgress = -1; }
  }

  private openSettings(discardConfirmed: boolean = false, initialSection: string = 'overview'): void {
    if (this.confirmRootNavigation('settings', discardConfirmed, () => this.openSettings(true, initialSection))) { return; }
    this.rootSection = 'settings';
    const names = this.paths.getAllPathName();
    if (names[names.length - 1] === 'settings') {
      Diagnostics.log('debug', 'navigation', 'settings_repeated', { count: names.length });
      return;
    }
    // Persistent tablet navigation must reuse roots and preserve their settings drafts.
    if (!names.includes('settings')) {
      this.settingsSection = initialSection;
      this.settingsFromOverview = false;
      this.settingsSearchTarget = '';
      this.app.openSettings();
    }
    this.paths.pushPath({ name: 'settings' }, { launchMode: LaunchMode.POP_TO_SINGLETON });
    Diagnostics.log('info', 'navigation', 'settings_opened', { count: names.length, total: this.paths.size() });
  }

  private openSettingPage(route: string, param: string = ''): void {
    if (route === 'provider') {
      if (this.app.beginProvider('', param)) { this.paths.pushPath({ name: route }); }
    } else if (route === 'productivity') { this.openTools(param); }
    else if (route === 'support') { this.openSupport(param); }
    else if (route === 'ima-settings' && !knowledgeBaseAccess.enabled) { this.paths.pushPath({ name: 'knowledge-base-settings' }); }
    else { this.paths.pushPath({ name: route, param: param || undefined }); }
  }

  private openSettingsSearch(): void {
    if (this.settingsSearchOpen) { return; }
    this.settingsSearchTarget = '';
    this.settingsPageProgress = -1;
    this.settingsSearchRevision++;
    this.settingsSearchFocusPending = true;
    this.settingsSearchOpen = true;
  }

  private focusSettingsSearch(): void {
    if (!this.settingsSearchFocusPending || !this.settingsSearchOpen || !this.settingsActive || !this.foreground) { return; }
    this.settingsSearchFocusPending = false;
    try { this.getUIContext().getFocusController().requestFocus('settings-search-input'); }
    catch (error) { Diagnostics.log('warn', 'focus', 'settings_search_focus_failed', undefined, error as Error); }
  }

  private updateSettingsSearch(value: string): void {
    const revision = ++this.settingsSearchRevision;
    // Apply only the last value once the native input callbacks have returned.
    Promise.resolve().then(() => {
      if (revision === this.settingsSearchRevision && this.settingsSearchOpen && this.settingsActive) {
        this.settingsSearchQuery = value;
      }
    });
  }

  private closeSettingsSearch(): boolean {
    if (!this.settingsSearchOpen) { return false; }
    this.settingsSearchRevision++;
    this.settingsSearchFocusPending = false;
    this.settingsSearchOpen = false;
    this.settingsSearchQuery = '';
    if (this.settingsActive) { this.getUIContext().getFocusController().clearFocus(); }
    return true;
  }

  private openGuideLink(id: string, sideChat: boolean = false): void {
    const setting = GUIDE_SETTINGS.find((item: SettingsSearchItem) => item.id === id);
    const busy = this.app.busy;
    if (!this.app.ready || this.paths.size() > 0) { return; }
    if (sideChat && ['share-chat', 'branches', 'tool-scope'].includes(id)) {
      showNotice(this.getUIContext(), { message: t('请在主对话中打开此入口。') });
      return;
    }
    if (setting) {
      if (setting.requiresEditable && ((this.app.sharedBusy && !this.app.saving) || this.app.saveError)) {
        showNotice(this.getUIContext(), { message: this.app.saveError || t('有任务正在进行，完成后可修改设置。') });
        return;
      }
      // Direct subpages need the same fresh drafts as opening them from Settings.
      if (setting.route) { this.app.openSettings(); } else { this.openSettings(); }
      this.selectSettingsResult(setting);
      return;
    }
    switch (id) {
      case 'providers': this.selectSettingsSection('models'); return;
      case 'projects':
        if (this.app.canNavigate) {
          if (!this.workbench().expanded) { this.setDrawer(true); }
          return;
        }
        break;
      case 'settings-search': this.openSettings(); this.openSettingsSearch(); return;
      case 'boards': this.openLifePanels(); return;
      case 'shortcuts': this.showKeyboardShortcuts(); return;
      case 'history-search': if (this.app.canNavigate) { this.openHistorySearch(); return; } break;
      case 'workspace': if (!busy) { this.addFilesTab(); return; } break;
      case 'browser': if (!this.browser.permissionSaving && !this.app.saveError) { this.openBrowser(); return; } break;
      case 'branches': if (!busy) { this.paths.pushPath({ name: 'branches' }); return; } break;
      case 'share-chat': if (!busy) { this.openConversationShare(); return; } break;
      case 'tool-scope':
        if (!busy && !this.app.active.archived && !this.app.saveError) { this.showToolScope = true; return; }
        break;
      case 'import-deepseek':
      case 'new-project':
        if (!this.app.sharedBusy && !this.app.saveError) {
          if (!this.workbench().expanded) { this.setDrawer(true); }
          this.guideHistorySheet = id;
          return;
        }
        break;
      default: return;
    }
    showNotice(this.getUIContext(), { message: this.app.saveError || t('当前对话状态下无法打开此入口。') });
  }

  private openOverviewItem(item: SettingsSearchItem): void {
    // Ignore repeated taps while the outgoing overview is still on screen.
    const names = this.paths.getAllPathName();
    if (!this.settingsActive || names[names.length - 1] !== 'settings') { return; }
    if (item.route) { this.openSettingPage(item.route, item.param); return; }
    const dedicated = ['browser-enabled', 'new-chat-on-startup', 'experience-plan'].includes(item.id);
    const detail: SettingsDetailRoute = { id: dedicated ? item.id : item.section,
      target: dedicated || item.id === item.section ? '' : item.id };
    this.paths.pushPath({ name: 'settings-detail', param: detail });
  }

  private selectSettingsResult(item: SettingsSearchItem): void {
    if (this.settingsSearchOpen && this.settingsSection === 'overview' && !this.workbench().expanded) {
      this.openOverviewItem(item);
      return;
    }
    if (item.route) {
      if (this.desktop && this.settingsSection !== 'overview') { this.settingsSection = item.section; }
      this.openSettingPage(item.route, item.param);
      return;
    }
    if (this.settingsSection === 'overview' && this.settingsActive) { this.settingsFromOverview = true; }
    this.closeSettingsSearch();
    this.settingsSection = item.section;
    this.settingsSearchTarget = item.id === item.section ? '' : item.id;
  }

  private settingsBack(): boolean {
    if (this.closeSettingsSearch()) { return true; }
    if (!this.settingsFromOverview || this.settingsSection === 'overview') { return false; }
    this.settingsFromOverview = false;
    this.settingsSearchTarget = '';
    this.settingsPageScrollState(ScrollState.Idle);
    this.settingsSection = 'overview';
    return true;
  }

  private async openSupport(page: string): Promise<void> {
    if (page === 'privacy') { await this.openSupport('view-privacy'); return; }
    if (page === 'revoke-privacy') {
      this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface, title: t('拒绝隐私政策？'),
        message: t('拒绝后将撤回隐私授权，停止当前对话并退出应用。下次打开时，需重新同意才能继续使用。已有会话、文件和设置会保留。'),
        primaryButton: { value: t('取消'), action: () => {} },
        secondaryButton: { value: t('拒绝并退出'), fontColor: $r('app.color.danger'), action: () => {
          try { this.privacy.revokeConsent(); }
          catch (error) {
            showNotice(this.getUIContext(), { message: (error as Error).message });
          }
        } } });
      return;
    }
    if (page === 'view-privacy') {
      try { await this.privacy.openPolicy(this.getUIContext().getHostContext() as common.UIAbilityContext); }
      catch (error) {
        showNotice(this.getUIContext(), { message: t('无法打开托管隐私政策，请重试。') });
      }
      return;
    }
    if (page === 'guide') {
      try {
        const preferences = this.onboardingPreferences();
        const step = preferences.resumeStep(this.app.onboardingCandidate);
        if (step > 0) { preferences.begin(); }
        this.openOnboarding(step || 1);
      } catch (error) {
        showNotice(this.getUIContext(), { message: t('无法读取首次使用记录：{0}', [(error as Error).message]) });
      }
      return;
    }
    if (page !== 'rating') {
      this.paths.pushPath({ name: 'support', param: page });
      return;
    }
    if (this.ratingOpen) { return; }
    this.ratingOpen = true;
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      await requestAppReview(context);
      Diagnostics.log('info', 'review', 'request_completed');
      // Stop automatic requests after accepting the system flow, even if the user dismissed it.
      // This is invitation history, not proof that a rating was submitted. Manual access stays available.
      try { this.reviewPreferences().stopInvitations(); }
      catch (error) { this.reviewSaveFailed(error as Error); }
    } catch (error) {
      const failure = error as BusinessError;
      Diagnostics.log('error', 'review', 'request_failed', undefined, failure);
      if (failure.code === 1021500007 || failure.code === 1021500009) {
        try { this.reviewPreferences().stopInvitations(); }
        catch (storageError) { this.reviewSaveFailed(storageError as Error); }
        showNotice(this.getUIContext(), { systemMaterial: this.appearance.surface,
          message: t('你已评价过此应用，感谢反馈。') });
        return;
      }
      const detail = failure.code ? failure.code + ' · ' + failure.message : failure.message;
      this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface, title: t('评分和评论'),
        message: t('暂时无法打开评分和评论，请稍后重试。错误：{0}', [detail]),
        confirm: { value: t('关闭'), action: () => {} } });
    } finally { this.ratingOpen = false; }
  }

  private openFiles(path: string = '', annotation?: FileAnnotation): void {
    this.getUIContext().getFocusController().clearFocus();
    this.workspaceFocus = annotation ? { requestId: this.workspaceRequest + 1, threadId: this.app.active.id, annotation: annotation } : undefined;
    this.workspacePath = path; this.workspaceRequest++; this.workspaceOpen = true;
    this.openDetailTab('files');
  }

  private openImageFile(path: string): void {
    this.getUIContext().getFocusController().clearFocus();
    this.paths.pushPath({ name: 'image-file', param: path });
  }

  private panelLinkChanged(): void {
    if (!this.panelLink || this.panelLink === this.lastPanelLink || !this.app.ready || !this.privacy.allowed) { return; }
    try { parsePanelTarget(this.panelLink); this.lastPanelLink = this.panelLink; this.openLifePanels(false, this.panelLink); }
    catch (error) { Diagnostics.log('error', 'life-panel', 'action_failed', {}, error as Error); }
  }
  private openLifePanels(discardConfirmed: boolean = false, target: string = ''): void {
    if (this.confirmRootNavigation('life-panels', discardConfirmed, () => this.openLifePanels(true, target))) { return; }
    this.rootSection = 'life-panels';
    this.lifePanelTarget = target;
    this.getUIContext().getFocusController().clearFocus();
    this.paths.pushPath({ name: 'life-panels' }, { launchMode: LaunchMode.POP_TO_SINGLETON });
  }

  private openTools(tab: string, discardConfirmed: boolean = false): void {
    if (this.confirmRootNavigation('productivity', discardConfirmed, () => this.openTools(tab, true))) { return; }
    this.toolsOrigin = this.rootSection === 'settings' ? 'settings' : 'productivity';
    this.rootSection = this.toolsOrigin;
    this.toolsTab = tab;
    this.toolsTabRequest++;
    const names = this.paths.getAllPathName();
    if (names[names.length - 1] === 'productivity') {
      Diagnostics.log('debug', 'navigation', 'tools_repeated', { count: names.length });
      return;
    }
    this.getUIContext().getFocusController().clearFocus();
    this.paths.pushPath({ name: 'productivity', param: tab }, { launchMode: LaunchMode.POP_TO_SINGLETON });
    Diagnostics.log('info', 'navigation', 'tools_opened', { count: names.length, total: this.paths.size() });
  }

  private async fork(): Promise<void> {
    if (await this.app.forkThread()) {
      showNotice(this.getUIContext(), { systemMaterial: this.appearance.surface, message: t("已切换到新分支，原对话保留在列表中") });
    }
  }

  private async openConversationShare(): Promise<void> {
    if (!this.app.ready || this.app.busy || !this.app.active.records.length) { return; }
    let snapshot: AppData;
    try { snapshot = await this.app.activeSnapshot(); }
    catch (error) { this.app.error = (error as Error).message; return; }
    const data: ConversationShareData = {
      thread: snapshot.threads.find((thread) => thread.id === this.app.active.id)!,
      profiles: snapshot.providerProfiles || []
    };
    data.thread.messages = sharingMessages(data.thread.messages);
    if (!data.thread.messages.length) {
      showNotice(this.getUIContext(), { message: t('暂无可分享的正文') });
      return;
    }
    this.paths.pushPath({ name: 'share-conversation', param: data });
  }

  // Conversation-level actions live in the header; the composer "+" sheet holds per-message inputs.
  @Builder
  toolScopeSheet() {
    ToolScopePanel({ app: this.app, thread: this.app.active })
  }

  @Builder
  moreMenuHeader() {
    materialMenuHeader(t('本对话'))
  }

  @Builder
  moreMenuContent(icon: Resource, label: string, image: boolean = false) {
    materialMenuContent({ label: label, icon: icon, image: image })
  }

  @Builder
  moreMenu() {
    Menu() {
      if (!this.remoteChat.device) {
      MenuItemGroup({ header: this.moreMenuHeader }) {
        if (this.app.active.records.length > 0) {
          MenuItem(() => this.moreMenuContent($r('sys.symbol.magnifyingglass'), t('在对话中查找')))
            .id('open-conversation-search').onClick(() => { this.navigatorRequest++; })
        }
        MenuItem(() => this.moreMenuContent($r('sys.symbol.wrench_and_screwdriver'),
          t('工具范围：{0}', [agentModeName(this.app.active.agentMode)]))).id('open-tool-scope')
          .enabled(this.app.ready && !this.app.busy && !this.app.active.archived && this.app.saveError.length === 0)
          .onClick(() => { this.showToolScope = true; })
        MenuItem(() => this.moreMenuContent($r('sys.symbol.folder'), t('工作区文件')))
          .enabled(!this.app.busy).onClick(() => this.addFilesTab())
        if (this.largeScreen) {
          MenuItem(() => this.moreMenuContent($r('sys.symbol.worldclock'), t('应用内浏览器')))
            .id('open-browser').enabled(this.app.ready && !this.browser.permissionSaving && this.app.saveError.length === 0)
            .onClick(() => this.openBrowser())
          MenuItem(() => this.moreMenuContent($r('sys.symbol.code_square'), t('Linux 终端')))
            .id('open-linux-console').enabled(this.app.ready).onClick(() => this.openLinuxConsole())
          MenuItem(() => this.moreMenuContent($r('sys.symbol.square_and_pencil'), t('Linux 脚本')))
            .id('open-linux-script').enabled(this.app.ready).onClick(() => this.openLinuxConsole('script'))
          MenuItem(() => this.moreMenuContent($r('sys.symbol.ellipsis_message'), t('会话详情')))
            .id('open-conversation-detail').enabled(this.app.ready).onClick(() => this.openConversationDetails())
        } else {
          MenuItem(() => this.moreMenuContent($r('sys.symbol.worldclock'), t('浏览器与 Linux')))
            .id('open-browser').enabled(this.app.ready).onClick(() => this.openUtilityMenu())
        }
        if (!this.largeScreen && this.currentDetailTab().startsWith('side:')) {
          MenuItem(() => this.moreMenuContent($r('sys.symbol.text_bubble_left_2'), t('旁聊')))
            .id('resume-side-chat').enabled(this.app.ready).onClick(() => this.toggleDetailPane())
        }
        MenuItem(() => this.moreMenuContent($r('app.media.message_branch'), t('分支关系'), true))
          .enabled(!this.app.busy).onClick(() => this.paths.pushPath({ name: 'branches' }))
        MenuItem(() => this.moreMenuContent($r('app.media.message_branch'), t('创建分支'), true))
          .enabled(!this.app.busy && this.app.saveError.length === 0 && this.app.active.records.length > 0)
          .onClick(() => this.fork())
        MenuItem(() => this.moreMenuContent($r('sys.symbol.share'), t('分享会话')))
          .id('share-conversation').enabled(this.app.ready && !this.app.busy && this.app.active.records.length > 0)
          .onClick(() => this.openConversationShare())
      }
      } else if (this.deviceGroup.online.length === 0) {
        MenuItem(() => this.moreMenuContent(localDeviceIcon(), t('返回本机对话')))
          .id('return-local-chat').onClick(() => this.leaveRemoteChat())
      }
      MenuItem(() => this.moreMenuContent($r('sys.symbol.square_grid_2x2'), t('生活看板')))
        .id('open-life-panels-menu').enabled(this.app.ready).onClick(() => this.openLifePanels())
      MenuItem(() => this.moreMenuContent($r('sys.symbol.connection'), t('设备组'))).id('open-device-group')
        .enabled(this.app.ready).onClick(() => { this.remoteChat.close(); this.paths.pushPath({ name: 'device-group' }); })
      MenuItem(() => this.moreMenuContent($r('sys.symbol.gearshape'), t('设置')))
        .onClick(() => this.openSettings())
      MenuItem(() => this.moreMenuContent($r('sys.symbol.keyboard'), t('键盘快捷键')))
        .id('open-keyboard-shortcuts').onClick(() => this.showKeyboardShortcuts())
    }
  }

  @Builder
  desktopSettingsTitle() {
    Row({ space: 10 }) {
      if (!this.workbench().expanded || this.paths.size() > 1) {
        IconButton({ chevron: 'left', label: t('返回'), compId: 'settings-back', diameter: 36,
          onTap: () => { if (!this.settingsBack()) { this.paths.pop(); } } })
      }
      Text(this.workbench().expanded ? settingsSectionTitle(this.settingsSection) : t('设置'))
        .fontFamily(this.appearance.fontFamily).fontSize(21).fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      Button({ type: ButtonType.Normal }) {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.magnifyingglass')).fontSize(15).fontColor([$r('app.color.text_secondary')])
          Text(t('搜索设置')).fontFamily(this.appearance.fontFamily).fontSize(13).fontColor($r('app.color.text_secondary'))
          keycap({ appearance: this.appearance, chord: 'Ctrl+F' })
        }.accessibilityLevel('no-hide-descendants')
      }.id('open-settings-search').height(34).padding({ left: 12, right: 8 }).borderRadius(Radius.md)
        .backgroundColor($r('app.color.surface_variant')).hoverEffect(HoverEffect.Highlight)
        .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
        .accessibilityText(t('搜索设置') + ' · Ctrl+F').enabled(this.settingsActive && this.foreground)
        .keyboardShortcut('f', [ModifierKey.CTRL], () => this.openSettingsSearch())
        .onClick(() => this.openSettingsSearch())
    }.attributeModifier(PageStyles.form).height(60).padding({ left: Space.page, right: Space.page })
  }

  @Builder
  settingsTitle() {
    Row({ space: Space.sm }) {
      IconButton({ chevron: 'left', label: t('返回'), compId: 'settings-back', diameter: 44,
        onTap: () => { if (!this.settingsBack()) { this.paths.pop(); } } })
      Stack({ alignContent: Alignment.End }) {
        if (!this.settingsSearchOpen) {
          Text(this.workbench().expanded ? settingsSectionTitle(this.settingsSection) : t('设置'))
            .fontFamily(this.appearance.fontFamily).fontSize(24).fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%').padding({ right: 56 })
        }
        searchPill({ appearance: this.appearance, ui: this.getUIContext(),
          diameter: 44, open: this.settingsSearchOpen, expandedWidth: this.settingsSearchWidth,
          label: t('搜索设置'), value: this.settingsSearchQuery, maxLength: 120,
          pillId: 'settings-search-pill', toggleId: 'open-settings-search',
          inputId: 'settings-search-input', closeId: 'close-settings-search', onOpen: () => this.openSettingsSearch(),
          onClose: () => { this.closeSettingsSearch(); }, onChange: (value: string) => this.updateSettingsSearch(value),
          onInputVisible: () => this.focusSettingsSearch() })
      }.height(56).layoutWeight(1)
        .onAreaChange((_previous: Area, current: Area) => { this.settingsSearchWidth = Math.max(44, Number(current.width)); })
    }.width('100%').height(56).padding({ left: Space.page, right: Space.page })
  }

  @Builder
  settingsContent(section: string, detail?: SettingsDetailRoute) {
    SettingsPanel({ app: this.app, section: section, settings: this.app.settings, account: this.account,
      desktop: this.desktop,
      active: detail ? this.settingsDetailActive && this.foreground : this.settingsActive && this.foreground && !this.settingsSearchOpen && section === this.settingsSection,
      viewportId: 'settings-items-' + section,
      searchTarget: detail ? detail.target : section === this.settingsSection ? this.settingsSearchTarget : '',
      onOverviewSelect: (item: SettingsSearchItem) => this.openOverviewItem(item),
      onAccount: () => this.openSettingPage('account'),
      browser: this.browser,
      onAddProvider: () => this.openSettingPage('provider-presets'),
      onUsage: () => this.openSettingPage('usage'),
      onStorage: () => this.openSettingPage('storage'),
      onSandbox: () => this.openSettingPage('sandbox-management'),
      onModels: () => this.openSettingPage('model-settings'),
      onImageGeneration: () => this.openSettingPage('image-generation'),
      onSearch: () => this.openSettingPage('search-settings'),
      onMail: () => this.openSettingPage('mail-settings'),
      onKnowledgeBases: () => this.openSettingPage('knowledge-base-settings'),
      onAppearance: () => this.openSettingPage('appearance'),
      onLanguage: () => this.openSettingPage('language'),
      onBackup: () => this.openSettingPage('backup'),
      onSupport: (page: string) => this.openSettingPage('support', page),
      onTools: (tab: string) => this.openSettingPage('productivity', tab),
      onSkills: () => this.openSettingPage('skills'),
      onUserDocument: () => this.openSettingPage('user-document'),
      onSystemPrompt: () => this.openSettingPage('system-prompt'),
      onEditProvider: (id: string, _preset: string) => this.openSettingPage('provider', id) }).layoutWeight(1)
  }

  @Builder
  settingsPages() {
    Swiper() {
      ForEach(SETTINGS_CATEGORIES, (item: SettingsCategory) => {
        Column() {
          this.settingsContent(item.key)
        }.width('100%').height('100%')
      }, (item: SettingsCategory) => item.key)
    }.id('settings-pages').width('100%').layoutWeight(1).clip(true)
      .index(settingsCategoryIndex(this.settingsSection)).loop(false).indicator(false).cachedCount(1)
      .disableSwipe(this.desktop || !this.settingsActive || !this.foreground || this.settingsSearchOpen)
      .opacity(1 - 0.36 * this.settingsShift).translate({ y: 4 * this.settingsShift })
      .effectMode(this.appearance.effectStrength > 0 ? EdgeEffect.Spring : EdgeEffect.None)
      .duration(this.desktop || this.appearance.effectStrength <= 0 ? 0 : this.appearance.effectStrength <= 0.35 ? Motion.fast : Motion.medium)
      .curve(!this.desktop && this.appearance.effectStrength > 0 ? SETTINGS_PAGE_SPRING : Curve.Linear)
      .onContentDidScroll((_selected: number, index: number, position: number) => this.settingsPageScrolled(index, position))
      .onScrollStateChanged((state: ScrollState) => this.settingsPageScrollState(state))
      .onChange((index: number) => this.settingsPageChanged(index))
  }

  @Builder
  destination(name: string, param: Object) {
    if (name === 'device-group') {
      NavDestination() {
        DeviceGroupPanel({ group: this.deviceGroup, sessions: this.deviceGroup.sessions,
          initialText: typeof param === 'string' ? param as string : '',
          onOpenChat: (device: GroupDevice, thread: string, draft?: string) => this.openRemoteChat(device, thread, draft),
          onBack: () => { this.paths.pop(); } })
      }.hideTitleBar(true).backgroundColor($r('app.color.page_background'))
        .systemTransition(this.desktop ? NavigationSystemTransitionType.FADE : NavigationSystemTransitionType.DEFAULT)
        .onShown(() => { this.deviceGroupVisible = true; })
        .onHidden(() => { this.deviceGroupVisible = false; })
    } else if (name === 'onboarding') {
      NavDestination() {
        OnboardingPanel({ app: this.app, active: this.onboardingActive, account: this.account,
          initialStep: this.onboardingStep, backRequest: this.onboardingBackRequest,
          onMove: (step: number, forward: boolean) => this.moveOnboarding(step, forward),
          onClose: (completed: boolean) => this.closeOnboarding(completed),
          onLegal: (page: string) => { this.openSupport(page); } })
      }.hideTitleBar(true).backgroundColor($r('app.color.page_background'))
        .systemTransition(this.desktop ? NavigationSystemTransitionType.FADE : NavigationSystemTransitionType.DEFAULT)
        .onBackPressed(() => { this.onboardingBackRequest++; return true; })
        .onShown(() => { this.onboardingActive = true; })
        .onHidden(() => { this.onboardingActive = false; })
        .onDisAppear(() => this.syncNavigationLocale())
    } else if (name === 'linux-console') {
      NavDestination() {
        this.linuxPanel('page')
      }
        .hideTitleBar(true).backgroundColor($r('app.color.console_canvas'))
        .onBackPressed(() => this.linuxDesk.back())
        .onShown(() => { this.linuxConsoleShown = true; })
        .onHidden(() => { this.linuxConsoleShown = false; })
    } else if (name === 'linux-files') {
      this.linuxFilesPage(param as LinuxFilesRoute)
    } else if (name === 'life-panels') {
      LifePanelsPanel({ app: this.app, onShown: () => { this.rootSection = 'life-panels'; }, onChat: () => this.revealChat(), requestedTarget: this.lifePanelTarget })
    } else if (name === 'branches') {
      NavDestination() { BranchesPanel({ app: this.app, onSelected: () => this.paths.clear() }) }.pageChrome(t("会话分支"), this.appearance)
    } else if (name === 'appearance') {
      SettingsDestination({ label: t('界面与外观'), iconId: 'open-appearance' }) {
        AppearancePanel({ onChoice: (choice: string) => { this.paths.pushPath({ name: 'appearance-choice', param: choice }); } })
      }
    } else if (name === 'appearance-choice') {
      SettingsDestination({ label: appearanceChoiceTitle(param as string), iconId: 'open-appearance',
        headerWidth: AdaptiveUi.choiceWidth }) {
        AppearancePanel({ choice: param as string, onDone: () => { this.paths.pop(); } })
      }
    } else if (name === 'language') {
      SettingsDestination({ label: t('语言'), iconId: 'open-language', headerWidth: AdaptiveUi.choiceWidth }) {
        LanguagePanel({ app: this.app })
      }
    } else if (name === 'model-settings') {
      SettingsDestination({ label: t('模型分工与能力'), iconId: 'open-model-settings' }) {
        ModelSettingsPanel({ app: this.app })
      }
    } else if (name === 'image-generation') {
      SettingsDestination({ label: t('图片生成'), iconId: 'open-image-generation' }) {
        ImageGenerationPanel({ app: this.app, onSaved: () => { this.paths.pop(); },
          onAddProvider: (protocol: string, onReturn: (provider: ProviderProfile) => void) => {
            if (!this.app.beginProvider()) { return; }
            const existing = new Set(this.app.providerProfiles.map((item) => item.id));
            this.app.providerEditor.protocol = protocol;
            this.paths.pushPath({ name: 'provider', onPop: (_info: PopInfo) => {
              const added = this.app.providerProfiles.find((item) => !existing.has(item.id));
              if (added?.enabled) { onReturn(added); }
            } });
          } })
      }
    } else if (name === 'backup') {
      SettingsDestination({ label: t('备份与恢复'), iconId: 'open-backup' }) {
        BackupPanel({ app: this.app, onWebDav: () => this.paths.pushPath({ name: 'webdav-backup' }),
          onLogin: () => this.paths.pushPath({ name: 'account' }) })
      }
    } else if (name === 'webdav-backup') {
      SettingsDestination({ label: t('WebDAV'), iconId: 'open-backup',
        onBack: () => {
          if (param !== 'project') { return false; }
          // NavPathStack only calls onPop when a result is supplied.
          this.paths.pop('');
          return true;
        } }) {
        WebDavBackupPanel({ app: this.app, onLogin: () => this.paths.pushPath({ name: 'account' }) })
      }
    } else if (name === 'usage') {
      SettingsDestination({ label: t('Token 用量'), iconId: 'open-usage' }) {
        UsagePanel({ app: this.app })
      }
    } else if (name === 'storage') {
      SettingsDestination({ label: t('存储空间'), iconId: 'open-storage' }) {
        StoragePanel({ app: this.app, onCategory: (id: string) => { this.paths.pushPath({ name: 'storage-category', param: id }); } })
      }
    } else if (name === 'storage-category') {
      SettingsDestination({ label: t(storageCategoryKey(param as string)), iconId: 'open-storage' }) {
        StorageCategoryPanel({ app: this.app, category: param as string })
      }
    } else if (name === 'sandbox-management') {
      SettingsDestination({ label: t('沙盒管理'), iconId: 'open-sandbox-management' }) {
        SandboxManagementPanel({ readOnly: this.app.productivity.options?.readOnly === true, onConsole: () => this.openLinuxConsole('terminal', param === 'detail'),
          workspaceId: this.app.ready ? this.app.activeWorkspaceId : '', projectName: this.app.activeProject?.name || '' })
      }
    } else if (name === 'productivity') {
      SettingsDestination({ label: !this.desktop && this.toolsOrigin === 'settings' ?
        (this.toolsTab === 'mcp' ? t('MCP 服务') : t('长期记忆')) : t('记忆与工具'),
        iconId: !this.desktop && this.toolsOrigin === 'settings' ? (this.toolsTab === 'mcp' ? 'open-mcp' : 'open-memory') : '',
        headerWidth: this.desktop ? LIBRARY_WIDTH : AdaptiveUi.formWidth,
        onShown: () => { this.rootSection = this.toolsOrigin; this.libraryVisible = true; },
        onHidden: () => { this.libraryVisible = false; } }) {
        ProductivityPanel({ app: this.app, tab: (param as string) || 'memory', focused: !this.desktop && this.toolsOrigin === 'settings',
        desktop: this.desktop, panelWidth: this.workbench().chatWidth, active: this.libraryVisible,
        requestedTab: this.toolsTab, tabRequest: this.toolsTabRequest, onUse: () => { this.paths.clear(); },
        onEdit: (tab: string, id: string, onReturn: (warning: string) => void) => {
          const request: ProductivityEditorRoute = { tab: tab, id: id };
          this.paths.pushPath({ name: 'productivity-editor', param: request,
            onPop: (info: PopInfo) => { onReturn(typeof info.result === 'string' ? info.result : ''); } });
        } })
      }
    } else if (name === 'productivity-editor') {
      SettingsDestination({ editing: true, label: productivityEditorTitle((param as ProductivityEditorRoute).tab, (param as ProductivityEditorRoute).id),
        onBack: () => {
          if ((param as ProductivityEditorRoute).tab !== 'mcp') { return this.app.busy; }
          this.mcpEditorBack++; return true;
        } }) {
        ProductivityPanel({ app: this.app, tab: (param as ProductivityEditorRoute).tab, entryId: (param as ProductivityEditorRoute).id,
          editorOnly: true, backRequest: this.mcpEditorBack, onClose: (warning: string) => { this.paths.pop(warning); } })
      }
    } else if (name === 'mail-settings') {
      SettingsDestination({ label: t('邮箱连接'), iconId: 'open-mail-settings' }) {
        MailSettingsPanel({ onEdit: (request: MailEditorRoute) => this.paths.pushPath({ name: 'mail-editor', param: request }) })
      }
    } else if (name === 'mail-editor') {
      SettingsDestination({ label: (param as MailEditorRoute).account ? t('邮箱连接') : t('添加邮箱连接'), iconId: 'open-mail-settings' }) {
        MailSettingsPanel({ editor: param as MailEditorRoute, onRemoved: () => { this.paths.pop(); } })
      }
    } else if (name === 'knowledge-base-settings') {
      SettingsDestination({ label: t('知识库'), iconId: 'open-knowledge-base-settings' }) {
        KnowledgeBaseSettingsPanel({ onIma: (onReturn: () => void) => {
          if (knowledgeBaseAccess.enabled) { this.paths.pushPath({ name: 'ima-settings', onPop: (_info: PopInfo) => onReturn() }); }
        } })
      }
    } else if (name === 'ima-settings') {
      SettingsDestination({ label: t('腾讯 ima 知识库'), iconId: 'open-knowledge-base-settings',
        onBack: () => { this.paths.pop(''); return true; } }) {
        ImaSettingsPanel()
      }
    } else if (name === 'search-settings') {
      SettingsDestination({ label: t('搜索服务'), iconId: 'open-search-settings' }) {
        SearchSettingsPanel({ app: this.app, onEdit: (request: SearchProviderRoute, onReturn: (draft?: SearchEditorDraft) => void) => {
          this.paths.pushPath({ name: 'search-provider', param: request,
            onPop: (info: PopInfo) => { onReturn(info.result as SearchEditorDraft | undefined); } });
        } })
      }
    } else if (name === 'search-provider') {
      SettingsDestination({ label: searchProviderName((param as SearchProviderRoute).provider), iconId: 'open-search-settings' }) {
        SearchProviderPanel({ app: this.app, request: param as SearchProviderRoute,
          onDone: (draft?: SearchEditorDraft) => { this.paths.pop(draft); } })
      }
    } else if (name === 'share-conversation') {
      ConversationSharePanel({ data: param as ConversationShareData })
    } else if (name === 'files') {
      WorkspacePanel({ app: this.app, desktop: this.desktop, initialPath: (param as string) || '' })
    } else if (name === 'image-file') {
      WorkspacePanel({ app: this.app, desktop: this.desktop, initialPath: param as string, directImage: true, onClose: () => { this.paths.pop(); } })
    } else if (name === 'account') {
      SettingsDestination({ label: t('华为账号'), iconId: 'open-huawei-account' }) {
        HuaweiAccountPanel({ account: this.account, taskBusy: this.app.sharedBusy, onSupport: (page: string) => this.openSupport(page) })
      }
    } else if (name === 'settings') {
      SettingsDestination({ root: true,
        onBack: () => this.settingsBack(),
        onShown: () => {
          this.settingsActive = true; this.rootSection = 'settings';
          if (this.desktop && this.settingsSearchOpen) {
            this.settingsSearchFocusPending = true;
            this.focusSettingsSearch();
          }
        },
        onHidden: () => { this.settingsActive = false; this.settingsPageScrollState(ScrollState.Idle); },
        onLeave: () => { this.closeSettingsSearch(); } }) {
        Column() {
          if (this.desktop) {
            if (!this.settingsSearchOpen) { this.desktopSettingsTitle() }
          } else { this.settingsTitle() }
          Stack() {
            // Keep the overview mounted while searching or browsing sidebar categories.
            Column() {
              this.settingsContent('overview')
            }.width('100%').height('100%')
              .visibility(this.settingsSection === 'overview' && !this.settingsSearchOpen ? Visibility.Visible : Visibility.Hidden)
              .accessibilityLevel(this.settingsSection === 'overview' && !this.settingsSearchOpen ? 'auto' : 'no-hide-descendants')
            if (this.settingsSection !== 'overview') {
              Column() {
                if (!this.workbench().expanded) {
                  SettingsCategoryBar({ selected: this.settingsSection, pageProgress: this.settingsPageProgress,
                    onSelect: (section: string) => { this.settingsSearchTarget = ''; this.settingsSection = section; } })
                }
                this.settingsPages()
              }.width('100%').height('100%').visibility(this.settingsSearchOpen ? Visibility.Hidden : Visibility.Visible)
                .accessibilityLevel(this.settingsSearchOpen ? 'no-hide-descendants' : 'auto').enabled(!this.settingsSearchOpen)
            }
            if (this.settingsSearchOpen) {
              SettingsSearchPanel({ app: this.app, query: this.settingsSearchQuery, desktop: this.desktop,
                onInputVisible: () => this.focusSettingsSearch(), onClose: () => { this.closeSettingsSearch(); },
                onChange: (value: string) => this.updateSettingsSearch(value),
                onSelect: (item: SettingsSearchItem) => this.selectSettingsResult(item) })
            }
          }.width('100%').layoutWeight(1)
        }.width('100%').height('100%')
      }
    } else if (name === 'settings-detail') {
      SettingsDestination({ label: t(settingsEntry((param as SettingsDetailRoute).id).title),
        iconId: (param as SettingsDetailRoute).id,
        onShown: () => { this.settingsDetailActive = true; },
        onHidden: () => { this.settingsDetailActive = false; } }) {
        this.settingsContent((param as SettingsDetailRoute).id, param as SettingsDetailRoute)
      }
    } else if (name === 'provider-presets') {
      SettingsDestination({ label: t('添加模型服务'), iconId: 'add-provider' }) {
        SettingsPanel({ app: this.app, section: this.windowWidth >= 840 ? this.settingsSection : '', settings: this.app.settings, account: this.account, browser: this.browser, presetsOnly: true,
          onEditProvider: (_id: string, preset: string) => {
            if (this.app.beginProvider(preset, '')) { this.paths.replacePath({ name: 'provider' }); }
          } })
      }
    } else if (name === 'support') {
      SettingsDestination({ label: param === 'feedback' ? '' : supportTitle(param as string), headerWidth: AdaptiveUi.readingWidth,
        onBack: () => {
          if (param !== 'feedback') { return false; }
          this.feedbackBack++;
          return true;
        },
        iconId: param === 'help' ? 'open-help' : param === 'updates' ? 'open-release-notes' : 'open-about' }) {
        SupportPanel({ page: param as string, feedbackBack: this.feedbackBack,
          onOpen: (page: string) => this.openSupport(page), onClose: () => { this.paths.pop(); } })
      }
    } else if (name === 'system-prompt') {
      SettingsDestination({ label: t('系统提示词'), iconId: 'open-system-prompt' }) {
        SystemPromptPanel({ app: this.app, onSaved: () => { this.paths.pop(); } })
      }
    } else if (name === 'user-document') {
      SettingsDestination({ label: t('称呼与回答偏好'), iconId: 'open-user-document',
        onHidden: () => { this.app.settings.userDocument = this.app.config.userDocument || ''; } }) {
        UserDocumentPanel({ app: this.app, settings: this.app.settings, onSaved: () => { this.paths.pop(); } })
      }
    } else if (name === 'skills') {
      SettingsDestination({ label: t('技能'), iconId: 'open-skills', headerWidth: AdaptiveUi.skillWidth }) {
        SkillsPanel({ app: this.app, query: param as SkillQuery,
          onFiles: (list: SkillFileList) => this.openSkillFiles(list),
          onOpen: (item: HubIdentity, listing?: HubEntry) => {
            const target: SkillMarketTarget = { item: item, listing: listing, query: param as SkillQuery };
            this.paths.pushPath({ name: 'skill-market-detail', param: target });
          },
          onFile: (file: SkillFilePage) => this.paths.pushPath({ name: 'skill-market-file', param: file }),
          onEdit: (skill: string, done: (name: string) => void) => {
            if (!this.app.beginSkill(skill)) {
              showNotice(this.getUIContext(), { message: t('暂时无法编辑技能，请稍后重试。'),
                systemMaterial: this.appearance.surface });
              return;
            }
            this.paths.pushPath({ name: 'skill-editor',
              onPop: (info: PopInfo) => { if (typeof info.result === 'string') { done(info.result); } } });
          }, onUse: () => this.showSkillDraft() })
      }
    } else if (name === 'skill-market-detail') {
      SettingsDestination({ label: t('技能详情'), iconId: 'open-skills', headerWidth: AdaptiveUi.skillWidth }) {
        SkillMarketDetail({ app: this.app, target: param as SkillMarketTarget,
          onFiles: (list: SkillFileList) => this.openSkillFiles(list),
          onFile: (file: SkillFilePage) => this.paths.pushPath({ name: 'skill-market-file', param: file }),
          onUse: () => this.showSkillDraft() })
      }
    } else if (name === 'skill-files') {
      SettingsDestination({ label: this.singleSkillReader ? t('文件预览') : t('技能文件'), iconId: 'open-skills',
        headerWidth: 400 + AdaptiveUi.readingWidth, onBack: () => this.closeSkillReader() }) {
        SkillFilesPanel({ app: this.app, list: param as SkillFileList, single: this.singleSkillReader })
      }
    } else if (name === 'skill-market-file') {
      SettingsDestination({ label: t('文件预览'), iconId: 'open-skills', headerWidth: AdaptiveUi.readingWidth }) {
        SkillMarketFile({ app: this.app, page: param as SkillFilePage })
      }
    } else if (name === 'skill-editor') {
      SettingsDestination({ editing: true, label: this.app.skillEditor.originalName.length > 0 ? t('编辑技能') : t('新建技能'), iconId: 'open-skills',
        onBack: () => this.confirmSkillDiscard(() => { this.paths.pop(); }) }) {
        SkillEditorPanel({ app: this.app, editor: this.app.skillEditor, onSaved: (name: string) => { this.paths.pop(name); },
          onFile: (file: SkillFilePage) => this.paths.pushPath({ name: 'skill-market-file', param: file }) })
      }
    } else if (name === 'provider') {
      SettingsDestination({ editing: true, label: this.app.providerEditor.id.length > 0 ? t("编辑服务") : t("添加服务"), iconId: 'models',
        onWillShow: () => { this.providerEditorActive = true; },
        onWillHide: () => { this.providerEditorActive = false; },
        onBack: () => this.confirmProviderDiscard(() => { this.paths.pop(); }) }) {
        ProviderEditorPanel({ app: this.app, editor: this.app.providerEditor, active: this.providerEditorActive && this.foreground,
          onSaved: () => { this.paths.pop('saved'); },
          onModels: (error: string) => { this.paths.pushPath({ name: 'provider-models', param: error }); },
          onDiscovered: (models: string[]) => { this.paths.pushPath({ name: 'provider-discovery', param: models }); } })
      }
    } else if (name === 'provider-models') {
      SettingsDestination({ label: t('管理模型'), iconId: 'models' }) {
        ProviderEditorPanel({ app: this.app, editor: this.app.providerEditor, page: 'models', initialModelError: (param as string) || '',
          onSaved: () => { this.paths.pop(); } })
      }
    } else if (name === 'provider-discovery') {
      SettingsDestination({ label: t('添加模型'), iconId: 'models' }) {
        ProviderEditorPanel({ app: this.app, editor: this.app.providerEditor, page: 'discovery', foundModels: param as string[],
          onSaved: () => { this.paths.pop(); } })
      }
    }
  }

  @Builder
  executionMenu() {
    Menu() {
      MenuItem(materialMenuContent({ label: t('本机'), icon: localDeviceIcon(), selected: !this.remoteChat.device }))
        .id('execute-on-local').onClick(() => this.leaveRemoteChat())
      ForEach(this.deviceGroup.peers, (peer: GroupDevice) => {
        MenuItem(materialMenuContent({
          label: this.deviceGroup.online.includes(peer.key) ? peer.name : peer.name + ' · ' + t('离线'),
          icon: deviceFormIcon(peer.form), selected: this.remoteChat.device?.key === peer.key
        })).id('execute-on-peer-' + peer.key).enabled(this.deviceGroup.online.includes(peer.key)).onClick(() => {
          if (this.remoteChat.device?.key !== peer.key) {
            const draft = !this.remoteChat.device && this.app.active.records.length === 0 ? this.app.draft : undefined;
            this.openRemoteChat(peer, '', draft);
          }
        })
      }, (peer: GroupDevice) => peer.key + ':' + (peer.form || '') + ':' + peer.name)
    }
  }

  @Builder
  executionButton() {
    if (this.app.ready && this.deviceGroup.online.length > 0) {
      Button({ type: ButtonType.Capsule, stateEffect: true }) {
        Row({ space: 5 }) {
          SymbolGlyph(this.remoteChat.device ? deviceFormIcon(this.remoteChat.device.form) : localDeviceIcon())
            .fontSize(16).fontColor([$r('sys.color.font_primary')]).accessibilityLevel('no')
          if (!this.windowButtonInset || this.headerWidth() >= 520) {
            Text(this.executionName()).fontFamily(this.appearance.fontFamily).fontSize(13)
              .fontColor($r('sys.color.font_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: this.windowWidth < 340 ? 88 : 128 })
            chevronGlyph({ pointing: 'down', tint: $r('sys.color.font_secondary') })
          }
        }.padding({ left: 10, right: 10 })
      }.id('chat-execution-device').height(this.desktop ? 34 : 40).padding(0).borderRadius(this.desktop ? 17 : 20)
        .backgroundColor(this.appearance.controlBackground)
        .border({ width: this.appearance.materialEnabled ? 0 : 0.5, color: $r('app.color.divider') })
        .hoverEffect(HoverEffect.Highlight)
        .clickEffect(!this.appearance.materialEnabled && this.appearance.effectStrength > 0 ? Motion.press : null)
        .attributeModifier(systemMaterialAttribute<ButtonAttribute>(this.appearance.control))
        .accessibilityText(t('选择执行设备') + ' · ' + (this.remoteChat.device?.name || t('本机')))
        .bindMenu(this.executionMenu, { systemMaterial: this.appearance.menu, mask: false })
    }
  }

  @Builder
  header() {
    if (this.windowButtonInset > 0) {
      Blank()
    } else if (this.largeScreen) {
      this.desktopHeader()
    } else { this.phoneHeader() }
  }

  private headerWidth(): number {
    return this.windowButtonInset ? this.windowWidth - this.windowButtonInset : this.workbench().chatWidth;
  }

  @Builder
  windowMenu(actions: string[]) {
    Menu() {
      ForEach(this.desktopCommands().filter((item: DesktopCommandItem) => actions.includes(item.action)),
        (item: DesktopCommandItem) => {
          MenuItem({ content: item.label, labelInfo: this.desktop ? item.shortcut : '' })
            .id('window-command-' + item.action)
            .onClick(() => {
              if (this.desktopCommandsAvailable()) {
                this.runDesktopCommand(item).catch((error: Error) => this.desktopCommandFailed(error))
              }
            })
        }, (item: DesktopCommandItem) => item.action)
    }
  }

  @Builder
  windowMenuButton(label: string, actions: string[]) {
    Button(label, { type: ButtonType.Normal }).height(this.desktop ? 34 : 44)
      .padding({ left: 10, right: 10 }).fontSize(14).fontWeight(FontWeight.Regular)
      .fontColor($r('app.color.text_secondary')).backgroundColor(Color.Transparent)
      .borderRadius(Radius.sm).hoverEffect(HoverEffect.Highlight)
      .bindMenu(this.windowMenu(actions), { systemMaterial: this.appearance.menu, mask: false })
  }

  @Builder
  windowHeader() {
    if (this.privacyAllowed && this.app.ready) {
      // Keep the visit history mounted while a settings page covers the chat.
      Row() { this.desktopHeader() }
        .visibility(this.chatVisible && !this.onboardingActive && !this.detailCoversChat() ? Visibility.Visible : Visibility.None)
    }
    if (!this.privacyAllowed || !this.app.ready || !this.chatVisible || this.onboardingActive || this.detailCoversChat()) {
      Row() {
        Text('Tinybot').fontSize(14).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_secondary'))
      }.width('100%').height(WORKBENCH_HEADER_HEIGHT).padding({ left: Space.lg, right: this.windowButtonInset })
    }
  }

  @Builder
  desktopHeader() {
    Row({ space: 4 }) {
      IconButton({ animatedIcon: 'panelLeft', animatedSelected: this.workbench().expanded || this.drawerOpen,
        label: this.workbench().expanded || this.drawerOpen ? t('收起会话栏') : t('展开会话列表'), compId: 'open-history',
        tint: this.workbench().expanded || this.drawerOpen ? this.appearance.accent : $r('app.color.text_primary'),
        diameter: this.desktop ? 36 : 44, iconSize: 18, fill: this.windowButtonInset ? $r('app.color.page_background') : $r('app.color.surface'),
        disabled: !this.app.ready, onTap: () => this.toggleHistory() })
      if (this.windowButtonInset > 0) {
        WindowHistory({ app: this.app, threadId: this.app.active.id,
          disabled: !this.app.canNavigate || !!this.remoteChat.device,
          onOpen: (id: string) => this.runDesktopCommand(new DesktopCommandItem('thread', '', '', id))
            .catch((error: Error) => this.desktopCommandFailed(error)) })
          .visibility(this.headerWidth() >= 580 ? Visibility.Visible : Visibility.None)
        if (this.largeScreen && this.headerWidth() >= (this.deviceGroup.online.length ? 980 : 800)) {
          this.windowMenuButton(t('文件'), ['new-chat', 'standalone', 'side-chat', 'files', 'settings'])
          this.windowMenuButton(t('编辑'), ['history', 'find', 'focus', 'model', 'tools'])
          this.windowMenuButton(t('视图'), ['detail', 'browser', 'linux-console', 'linux-script', 'skills', 'life-panels'])
          this.windowMenuButton(t('帮助'), ['help'])
        }
      }
      this.executionButton()
      if (!this.windowButtonInset || this.headerWidth() >= 420) {
        Row({ space: 2 }) {
          if (!this.windowButtonInset && !this.remoteChat?.device && this.app.ready && this.workbench().chatWidth >= 560) {
            Text(this.app.activeProject?.name || t('普通聊天')).fontFamily(this.appearance.fontFamily).fontSize(13)
              .fontColor($r('app.color.text_secondary')).maxLines(1).constraintSize({ maxWidth: 128 })
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text('/').fontSize(13).fontColor($r('app.color.text_tertiary')).margin({ left: 4 }).accessibilityLevel('no')
          }
          if (this.app.ready && !this.remoteChat?.device && this.app.active.records.length > 0) {
            Button({ type: ButtonType.Normal }) {
              Row({ space: 6 }) {
                Text(this.app.active.displayTitle).id('pc-chat-title').fontFamily(this.appearance.fontFamily)
                  .fontSize(this.desktop ? 14 : 15).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
                  .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
                chevronGlyph({ pointing: 'down', subtle: true })
              }.constraintSize({ maxWidth: '100%' })
            }.id('workbench-conversation-title').height(this.desktop ? 34 : 44).flexShrink(1)
              .padding({ left: 8, right: 8 }).borderRadius(Radius.sm).backgroundColor(Color.Transparent)
              .hoverEffect(HoverEffect.Highlight).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
              .bindTips(this.desktop ? t('对话目录') + ' · Ctrl+F' : t('对话目录'), { appearingTime: 500 })
              .accessibilityText(this.app.active.displayTitle + ' · ' + t('对话目录'))
              .onClick(() => { this.navigatorRequest++; })
          } else {
            Text(this.app.ready ? (this.remoteChat?.device ? this.remoteChat.active.displayTitle : this.app.active.displayTitle) : 'Tinybot')
              .id('pc-chat-title').fontFamily(this.appearance.fontFamily).margin({ left: 8 }).flexShrink(1)
              .fontSize(this.desktop ? 14 : 15).fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }.layoutWeight(1).padding({ right: this.windowButtonInset ? 64 : 0 })
      } else { Blank().layoutWeight(1) }
      if (this.workbench().historyWidth === 0 && (!this.windowButtonInset || !this.deviceGroup.online.length || this.headerWidth() >= 260)) {
        IconButton({ label: t('新建对话'), compId: 'new-chat',
          animatedIcon: 'newChat', diameter: this.desktop ? 36 : 44, iconSize: 18, fill: $r('app.color.surface'),
          disabled: !this.app.canNavigate, onTap: () => { this.createChat(this.remoteChat.device ? undefined : this.app.activeProject?.id); } })
      }
      if (this.largeScreen && this.headerWidth() >= (this.windowButtonInset ? 1020 : 620)) {
        Button({ type: ButtonType.Normal }) {
          Row({ space: Space.sm }) {
            SymbolGlyph($r('sys.symbol.magnifyingglass')).fontSize(15).fontColor([$r('app.color.text_secondary')])
            Text(t('搜索对话或命令')).fontSize(13).fontColor($r('app.color.text_primary'))
            if (this.desktop) { keycap({ appearance: this.appearance, chord: 'Ctrl+K' }) }
          }.accessibilityLevel('no-hide-descendants')
        }.id('pc-open-commands').height(this.desktop ? 34 : 44).padding({ left: 10, right: 8 }).borderRadius(Radius.sm)
          .backgroundColor($r('app.color.surface_variant')).enabled(this.app.ready)
          .hoverEffect(HoverEffect.Highlight).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
          .accessibilityText(this.desktop ? t('搜索对话或命令') + ' · Ctrl+K' : t('搜索对话或命令')).onClick(() => this.showDesktopCommands())
      } else if (this.largeScreen && (!this.windowButtonInset || this.headerWidth() >= 340)) {
        IconButton({ icon: $r('sys.symbol.magnifyingglass'), label: this.desktop ? t('搜索对话或命令') + ' · Ctrl+K' : t('搜索对话或命令'),
          compId: 'pc-open-commands', diameter: this.desktop ? 36 : 44, iconSize: 17, fill: this.windowButtonInset ? $r('app.color.page_background') : $r('app.color.surface'), disabled: !this.app.ready,
          onTap: () => this.showDesktopCommands() })
      }
      Button({ type: ButtonType.Normal }) {
        SymbolGlyph($r('sys.symbol.ellipsis_circle')).fontSize(18).fontColor([$r('app.color.text_secondary')])
      }.id('pc-chat-more').width(this.desktop ? 36 : 44).height(this.desktop ? 36 : 44).padding(0).borderRadius(Radius.sm)
        .backgroundColor(Color.Transparent).accessibilityText(t('会话操作')).enabled(this.app.ready)
        .hoverEffect(HoverEffect.Highlight).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
        .bindTips(t('会话操作'), { appearingTime: 550 })
        .bindMenu(this.moreMenu, { systemMaterial: this.appearance.menu, mask: false })
      if (this.largeScreen && !this.detailCoversChat() && (!this.windowButtonInset || this.headerWidth() >= 290)) {
        IconButton({ animatedIcon: 'panelRight', animatedSelected: this.detailPaneOpen,
          label: this.detailPaneOpen ? t('关闭侧栏') : t('打开侧栏'), compId: 'workbench-toggle-detail',
          tint: this.detailPaneOpen ? this.appearance.accent : $r('app.color.text_primary'),
          diameter: this.desktop ? 36 : 44, iconSize: 18, fill: this.detailPaneOpen ? $r('app.color.surface_variant') :
            (this.windowButtonInset ? $r('app.color.page_background') : $r('app.color.surface')),
          disabled: !this.app.ready, onTap: () => this.toggleDetailPane() })
      }
    }.width('100%').height(WORKBENCH_HEADER_HEIGHT).padding({ left: Space.md, right: Space.sm + this.windowButtonInset })
      .border({ width: { bottom: this.windowButtonInset ? 0 : 0.5 }, color: $r('app.color.divider') })
  }

  @Builder
  phoneHeader() {
    Row({ space: 4 }) {
      IconButton({ icon: $r('sys.symbol.line_3_horizontal'), label: t("对话列表"), compId: 'open-history',
        animatedIcon: 'history', material: this.appearance.control, tint: $r('sys.color.font_primary'),
        disabled: !this.app.ready, onTap: () => this.setDrawer(true) })
      this.executionButton()
      if (this.windowWidth >= 330 && !this.remoteChat.device && !this.deviceGroup.online.length && this.app.active.records.length > 0) {
        Row() {
          Button({ type: ButtonType.Capsule }) {
            Row({ space: 5 }) {
              Text(this.app.active.title || t('对话目录')).fontFamily(this.appearance.fontFamily).fontWeight(FontWeight.Medium)
                .fontSize(15).fontColor($r('app.color.text_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                .flexShrink(1)
              chevronGlyph({ pointing: 'down', subtle: true })
            }.constraintSize({ maxWidth: '100%' })
          }.id('conversation-title').height(42).constraintSize({ maxWidth: '100%' })
            .padding({ left: 8, right: 8 }).backgroundColor(Color.Transparent)
            .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
            .accessibilityText(this.app.active.title + ' · ' + t('对话目录'))
            .onClick(() => { this.navigatorRequest++; })
        }.layoutWeight(1)
      } else { Blank().layoutWeight(1) }
      Button({ type: ButtonType.Circle, stateEffect: true }) {
        SymbolGlyph($r('sys.symbol.ellipsis_circle')).fontSize(20).fontColor([$r('sys.color.font_primary')])
      }.id('chat-more').width(44).height(44).borderRadius(22).backgroundColor(this.appearance.controlBackground)
        .border({ width: this.appearance.materialEnabled ? 0 : 0.5, color: $r('app.color.divider') })
        .hoverEffect(HoverEffect.Highlight)
        .clickEffect(!this.appearance.control && this.appearance.effectStrength > 0 ? Motion.press : null)
        .attributeModifier(systemMaterialAttribute<ButtonAttribute>(this.appearance.control)).accessibilityText(t('会话操作'))
        .bindTips(t('会话操作'), { appearingTime: 550 })
        .enabled(this.app.ready).bindMenu(this.moreMenu, { systemMaterial: this.appearance.menu, mask: false })
      if (this.remoteChat?.device || this.app.active.records.length > 0) {
        IconButton({ label: t('新建对话'), compId: 'new-chat', animatedIcon: 'newChat',
          material: this.appearance.control, tint: $r('sys.color.font_primary'),
          disabled: !this.app.canNavigate, onTap: () => { this.createChat(); } })
      } else {
        IconButton({ animatedIcon: 'browser', label: t('浏览器与 Linux'), compId: 'empty-open-browser',
          material: this.appearance.control, tint: $r('sys.color.font_primary'),
          disabled: !this.app.ready, onTap: () => this.openUtilityMenu() })
      }
    }.width('100%').height(CHAT_HEADER_HEIGHT).padding({ left: 6, right: 6 })
      .hitTestBehavior(HitTestMode.Transparent)
      .translate({ x: this.drawerReveal * 28 })
  }

  @Builder
  drawer() {
    Stack({ alignContent: Alignment.Start }) {
      Column()
        .width('100%').height('100%').backgroundColor($r('app.color.scrim'))
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
        .opacity(this.workbench().expanded ? 0 : this.drawerReveal)
        .hitTestBehavior(this.workbench().expanded ? HitTestMode.None : HitTestMode.Default)
        .onClick(() => this.setDrawer(false))
      Stack() {
        Column().width('100%').height('100%').backgroundColor($r('app.color.page_background'))
          .borderRadius({ topRight: this.workbench().expanded ? 0 : 20, bottomRight: this.workbench().expanded ? 0 : 20 })
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
        if (this.rootSection === 'settings' && this.workbench().expanded) {
          SettingsNavigation({ selected: this.settingsSection, desktop: this.desktop, onSelect: (key: string) => this.selectSettingsSection(key),
            onChat: () => this.returnFromSettings() })
        } else {
        ThreadList({ app: this.app, selectedSection: this.rootSection, workbench: this.largeScreen, desktop: this.desktop,
          remoteHistory: this.remoteChat.history, remoteHistoryError: this.remoteChat.historyError,
          remoteSelected: this.remoteChat.device ? this.remoteChat.active.id : '',
          onRemoteSelected: (entry: CollaborationHistoryEntry) => this.openRemoteHistory(entry),
          onRemoveRemote: (id: string) => { this.remoteChat.removeHistory(id); },
          onLifePanels: () => { this.setDrawer(false); this.openLifePanels(); },
          onMemory: () => { this.setDrawer(false); this.openTools('memory'); },
          searchRequest: this.historySearchRequest, guideSheet: this.guideHistorySheet,
          onGuideSheetHandled: (returnToChat: boolean) => {
            this.guideHistorySheet = '';
            if (returnToChat && this.drawerOpen) { this.setDrawer(false); }
          },
          onProjectSheetVisibility: (visible) => { this.historyProjectSheetOpen = visible; },
          onConfigureWebDav: (onReturn: () => void) => {
            this.setDrawer(false);
            this.paths.pushPath({ name: 'webdav-backup', param: 'project', onPop: (_info: PopInfo) => {
              if (!this.workbench().expanded) { this.setDrawer(true); }
              onReturn();
            } });
          },
          onNewChat: (projectId?: string) => { this.createChat(projectId); },
          active: !this.onboardingActive && (this.workbench().expanded || this.drawerContentActive),
          onSelected: () => this.leaveRemoteChat(), onFiles: () => { this.remoteChat.close(); this.setDrawer(false); this.addFilesTab(); }, onSettings: () => {
          this.setDrawer(false);
          this.openSettings();
        } })
        }
      }
      .width(this.workbench().expanded ? this.workbench().historyWidth : '84%')
      .constraintSize({ maxWidth: this.workbench().expanded ? this.workbench().historyWidth : DRAWER_MAX_WIDTH }).height('100%')
      .id('history-drawer')
      .translate({ x: this.workbench().expanded ? 0 : (this.drawerReveal - 1) * this.drawerWidth })
      .onAreaChange((_old: Area, next: Area) => { this.drawerWidth = Math.max(1, next.width as number); })
    }.width(this.workbench().expanded ? this.workbench().historyWidth : '100%').height('100%')
    .position({ x: 0, y: 0 })
    .border({ width: { right: this.workbench().expanded ? 0.5 : 0 }, color: $r('app.color.divider') })
    .hitTestBehavior(this.workbench().expanded || this.drawerOpen || this.drawerDragging ? HitTestMode.Default : HitTestMode.None)
    .enabled(this.workbench().expanded || this.drawerOpen || this.drawerDragging)
    // A transparent scrim still covers system permission buttons. Keep it
    // visible through the exit animation only, without unmounting history.
    .visibility(this.workbench().expanded || this.drawerContentActive ? Visibility.Visible : Visibility.Hidden)
    .accessibilityLevel(this.workbench().expanded || this.drawerOpen || this.drawerDragging ? 'auto' : 'no-hide-descendants')
    .gesture(PanGesture({ fingers: 1, isFingerCountLimited: true, direction: PanDirection.Horizontal, distance: 8 })
      .onActionStart((event: GestureEvent) => this.startDrawerDrag(event))
      .onActionUpdate((event: GestureEvent) => this.updateDrawerDrag(event))
      .onActionEnd((event: GestureEvent) => this.endDrawerDrag(event))
      .onActionCancel(() => this.cancelDrawerDrag()))
  }

  build() {
    Column() {
      if (this.windowButtonInset > 0) { this.windowHeader() }
      this.workspace()
    }.width('100%').height('100%').backgroundColor($r('app.color.page_background'))
    .onTouch((event: TouchEvent) => { if (event.type === TouchType.Down) { this.cancelReviewOffer(); } })
    .onKeyEvent((event: KeyEvent) => this.handleWorkbenchEscape(event))
  }

  @Builder
  workspace() {
    Stack() {
      Column().width(0).height(0).accessibilityLevel('no')
        .bindSheet($$this.linuxSheetOpen, this.linuxPanel('sheet'), { radius: Radius.sheet, preferType: SheetType.BOTTOM,
          height: this.linuxWebSheet ? SheetSize.LARGE : SheetSize.MEDIUM,
          detents: this.linuxWebSheet ? undefined : [SheetSize.MEDIUM, SheetSize.LARGE], showClose: false, dragBar: true,
          maskColor: '#33000000', backgroundColor: $r('app.color.console_canvas') })
      Column().width('100%').height('100%').backgroundColor($r('app.color.page_background'))
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM]).hitTestBehavior(HitTestMode.None)
      if (!this.privacyAllowed) {
        Column({ space: Space.lg }) {
          Text('Tinybot').fontSize(28).fontWeight(FontWeight.Bold).fontColor($r('app.color.text_primary'))
            .focusable(!this.privacy.simulatorDebug).defaultFocus(!this.privacy.simulatorDebug)
          if (this.privacy.simulatorDebug) {
            if (this.privacy.error) {
              Text(this.privacy.error).id('privacy-status').fontColor($r('app.color.text_secondary')).textAlign(TextAlign.Center)
              Button(t('退出应用')).id('exit-debug-privacy').attributeModifier(Btn.tonal).onClick(() => this.privacy.exit())
            }
          } else if (this.privacy.checking) {
            Text(t('正在确认隐私授权…')).id('privacy-status').fontColor($r('app.color.text_secondary')).textAlign(TextAlign.Center)
          } else {
            Text(this.privacy.error || t('请在系统弹窗中确认隐私政策；若弹窗未出现，请点击“继续授权”。'))
              .id('privacy-status').fontColor($r('app.color.text_secondary')).textAlign(TextAlign.Center)
            Button(this.privacy.error ? t('重试') : t('继续授权')).id('retry-privacy').attributeModifier(Btn.primary)
              .enabled(!this.privacy.busy).onClick(() => this.privacy.requestConsent())
            Button(t('退出应用')).id('exit-privacy').attributeModifier(Btn.tonal).onClick(() => this.privacy.exit())
          }
        }.padding(Space.xl).width('100%').height('100%').justifyContent(FlexAlign.Center)
          .backgroundColor($r('app.color.page_background'))
          .onFocus(() => this.privacy.onGateFocus(true)).onBlur(() => this.privacy.onGateFocus(false))
      } else {
      ForEach([this.navigationLocale], (_locale: string) => {
    Stack() {
    Row() {
    if (this.workbench().rail) {
      historyRail({ width: this.workbench().historyWidth, active: this.app.ready, desktop: this.desktop,
        canOpenFiles: !this.app.busy && !this.remoteChat.device,
        section: this.rootSection, filesSelected: this.detailOpen() && this.currentDetailTab() === 'files',
        onFiles: () => this.returnFromSettings(false, () => { this.revealChat(); this.addFilesTab(); }),
        onMemory: () => this.openTools('memory'),
        onNewChat: () => this.returnFromSettings(false, () => {
          this.createChat(this.desktop && !this.remoteChat.device ? this.app.activeProject?.id : undefined);
        }),
        onSearch: () => this.returnFromSettings(false, () => { this.revealChat(); this.openHistorySearch(); }),
        onSettings: () => this.openSettings() })
    } else {
      Column().width(this.workbench().historyWidth).height('100%')
    }
    Navigation(this.paths) {
      Stack() {
        // Render the capture card at chat width behind the opaque page.
        if (this.app.ready && this.privacy.allowed) { BoardWidgetHost() }
        PreviewCaptureHost()
        OfficeReviewHost()
        Column().width('100%').height('100%').backgroundColor(this.desktop || this.windowWidth >= 840 ? $r('app.color.surface') : $r('app.color.page_background'))
          .expandSafeArea([SafeAreaType.SYSTEM], this.desktop ? [] :
            (this.windowWidth >= 840 ? [SafeAreaEdge.BOTTOM] : [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM]))
        Column() {
          if (this.app.ready) {
            ForEach([!!this.remoteChat.device], (remote: boolean) => {
            ChatPanel({ app: this.visibleChat(remote), thread: this.visibleChat(remote).active, remoteSession: remote,
                devicesOnline: !remote && this.deviceGroup.online.length > 0,
                onDeviceGroup: (text: string) => this.paths.pushPath({ name: 'device-group', param: text }),
                onGuideLink: (id: string) => this.openGuideLink(id), workbench: this.desktop || this.windowWidth >= 840,
                desktop: this.desktop, commandSearch: this.largeScreen, focusDraftRequest: this.focusDraftRequest,
                enterToSend: this.enterToSend, onEnterToSend: (enabled: boolean) => this.setEnterToSend(enabled),
                shortcutsEnabled: !remote && this.chatVisible && !this.rootSection && !this.onboardingActive && !this.showToolScope &&
                  !this.keyboardShortcutsOpen && !this.desktopCommandsOpen && !this.historyProjectSheetOpen,
                linuxFocus: this.linuxFocus && this.detailTabVisible('linux'),
                shortcutsCovered: this.detailCoversChat() || this.linuxSheetOpen,
                messageSearchRequest: this.app.messageSearchRequest,
                navigatorRequest: this.navigatorRequest, modelPickerRequest: this.modelPickerRequest,
                onNavigationShortcut: (action: NavigationShortcut) => this.runNavigationShortcut(action),
                onToolScope: () => { this.showToolScope = true; }, approval: this.approval, browser: this.browser, account: this.account,
                onAccount: () => { this.paths.pushPath({ name: 'account' }); },
                onBrowser: () => this.revealBrowserTab(),
                onLinuxTask: remote ? undefined : (execution: ToolExecutionViewModel) => this.inspectLinuxTask(execution),
                onLinuxWeb: remote ? undefined : (taskId: number) => this.inspectLinuxWeb(taskId),
                onLinuxCode: remote || !linuxRuntime.available || !this.canEditLinux() ? undefined :
                  (language: string, source: string) => this.editLinuxScript(LinuxScript.fromCommand({ language: language, source: source }),
                    () => this.openDetailTab('linux')),
                onSettings: () => this.openSettings(),
                onSkillMarket: remote ? undefined : (query: SkillQuery) => this.paths.pushPath({ name: 'skills', param: query }),
                topInset: this.windowButtonInset || this.largeScreen || this.windowWidth >= 840 ? 0 : CHAT_HEADER_HEIGHT,
                voiceRequest: this.voiceRequest, onVoiceShortcutConsumed: () => { this.voiceRequest = ''; },
                activeThreadId: this.visibleChat(remote).active.id,
                speechEnabled: !remote && this.chatVisible && !this.drawerOpen && !this.drawerDragging && (!this.detailOpen() || this.workbench().docked),
                onHistoryDragStart: (event: GestureEvent) => this.startDrawerDrag(event, true),
                onHistoryDragUpdate: (event: GestureEvent) => this.updateDrawerDrag(event),
                onHistoryDragEnd: (event: GestureEvent) => this.endDrawerDrag(event),
                onHistoryDragCancel: () => this.cancelDrawerDrag(),
                onFiles: () => { if (!remote) { this.addFilesTab(); } },
                onOpenFile: (path: string, annotation?: FileAnnotation) => { if (!remote) { this.openFiles(path, annotation); } },
                onOpenImage: (path: string) => { if (!remote) { this.openImageFile(path); } },
                previewInspectable: !remote, inspectedPreviewId: !remote && this.hasPreview() ? this.previewId : '',
                onInspectPreview: (messageId: string, previewId: string) => this.openPreview(messageId, previewId) })
              .width('100%').constraintSize({ maxWidth: this.desktop ? 784 : 800 }).layoutWeight(1).transition(Motion.contentEnter)
            }, (remote: boolean) => remote ? 'remote-chat' : 'local-chat')
          } else {
            Column({ space: Space.lg }) {
              if (this.app.loading) {
                ShuffleLoader({ diameter: 32, label: t('正在打开本地会话…') })
                Text(t("正在打开本地会话…")).fontColor($r('app.color.text_secondary'))
              } else {
                Text(this.app.error).fontColor($r('app.color.danger')).textAlign(TextAlign.Center)
                if (this.recoveryNeeded) {
                  Text(t('本机数据库密钥无法读取。恢复会使用新的加密数据库，原数据库和文件会保留。'))
                    .fontColor($r('app.color.text_secondary')).textAlign(TextAlign.Center)
                  if (this.recoveryCloud) {
                    Text(t('可用云备份 · {0}', [new Date(this.recoveryCloud.createdAt).toLocaleString(getLocale())]))
                      .id('storage-recovery-cloud-date').fontColor($r('app.color.text_secondary'))
                    Button(t('打开云备份恢复')).id('storage-recover-cloud').attributeModifier(Btn.tonal)
                      .enabled(!this.recoveryBusy).onClick(() => this.recoverStorage(false))
                  } else {
                    Button(t('检查云备份')).id('storage-recovery-check-cloud').attributeModifier(Btn.tonal)
                      .enabled(!this.recoveryBusy).onClick(() => this.checkRecoveryCloud())
                  }
                  if (this.recoveryCloudStatus) {
                    Text(this.recoveryCloudStatus).id('storage-recovery-cloud-status')
                      .fontColor($r('app.color.text_secondary')).textAlign(TextAlign.Center)
                  }
                  Button(t('打开备份与恢复')).id('storage-recover-options').attributeModifier(Btn.tonal)
                    .enabled(!this.recoveryBusy).onClick(() => this.recoverStorage(false))
                  if (this.recoveryLegacy) {
                    Text(t('升级前副本 · {0} 个会话 · {1}', [this.recoveryLegacy.threads,
                      new Date(this.recoveryLegacy.savedAt).toLocaleString(getLocale())]))
                      .id('storage-recovery-legacy-date').fontColor($r('app.color.text_secondary')).textAlign(TextAlign.Center)
                    Button(t('恢复升级前数据')).id('storage-recover-legacy').attributeModifier(Btn.tonal)
                      .enabled(!this.recoveryBusy).onClick(() => this.recoverStorage(true))
                  }
                  if (this.recoveryError) { Text(this.recoveryError).fontColor($r('app.color.danger')).textAlign(TextAlign.Center) }
                }
                Button(t("重试读取")).attributeModifier(Btn.tonal).enabled(!this.recoveryBusy).onClick(() => this.startBusiness())
              }
            }.padding(Space.xl).layoutWeight(1).width('100%').justifyContent(FlexAlign.Center).transition(Motion.loadingExit)
          }
        }.width('100%').height('100%')
        .padding({ right: this.launcherInset() })
        // The page drifts aside a little under the drawer, giving the layers depth.
        .translate({ x: this.desktop ? 0 : this.drawerReveal * 28 })
        WebUiPreflightHost()
      }.width('100%').height('100%')
    }
    .backgroundColor(this.desktop || this.windowWidth >= 840 ? $r('app.color.surface') : $r('app.color.page_background'))
    // Native button materials only work inside the actual navigation title bar.
    .title({ builder: this.header, height: this.largeScreen ? WORKBENCH_HEADER_HEIGHT : CHAT_HEADER_HEIGHT }, {
      barStyle: this.largeScreen || this.windowWidth >= 840 ? BarStyle.STANDARD : BarStyle.STACK,
      backgroundColor: this.largeScreen || this.windowWidth >= 840 ? $r('app.color.surface') : Color.Transparent,
      systemMaterial: this.appearance.noMaterial,
      backgroundEffect: { radius: 0, color: Color.Transparent }
    })
    .hideTitleBar(this.windowButtonInset > 0)
    .hideBackButton(true).titleMode(NavigationTitleMode.Mini).hideToolBar(true).mode(NavigationMode.Stack)
    .onNavBarStateChange((visible: boolean) => {
      this.chatVisible = visible;
      if (visible) { this.rootSection = ''; this.focusSkillDraft(); this.offerAnnouncement(); }
    })
    .navDestination(this.destination).layoutWeight(1).height(!this.desktop && this.windowWidth >= 840 ? 'calc(100% - 12vp)' : '100%')
    .margin({ top: !this.desktop && this.windowWidth >= 840 ? 6 : 0, bottom: !this.desktop && this.windowWidth >= 840 ? 6 : 0,
      right: !this.desktop && this.windowWidth >= 840 && !this.workbench().docked ? 6 : 0 })
    .borderRadius(this.windowButtonInset ? { topLeft: Radius.xl, topRight: Radius.xl } :
      (!this.desktop && this.windowWidth >= 840 ? Radius.xl : 0)).clip(this.windowButtonInset > 0 || this.desktop || this.windowWidth >= 840)
    Column().width(this.workbench().docked && !this.compactDetailLauncher() ? this.detailGeometry().detailWidth * this.detailReveal : 0).height('100%')
    }.width('100%').height('100%')
    // Cover both the navigation title bar and content, keeping the measured drawer mounted.
    if (this.app.ready && !this.onboardingActive) {
      this.drawer()
    }
    // The history grip belongs to the persistent column, never the overlay drawer.
    if (this.app.ready && this.workbench().expanded) {
      PaneDivider({ label: t('调整会话栏宽度'), compId: 'workbench-history-divider', collapseArmed: this.resizeCollapsePane === 'history',
        desktop: this.desktop, onReset: () => this.resetDesktopPane(false),
        onResizeStart: () => this.beginResize(false),
        onResize: (dx: number) => this.resizeHistory(dx),
        onResizeEnd: (cancelled: boolean) => this.endResize(false, cancelled) })
        .width(this.desktop ? 12 : 20).height(this.desktop ? '100%' : 'calc(100% - 12vp)')
        .position({ x: this.workbench().historyWidth - (this.desktop ? 6 : 8), y: this.desktop ? 0 : 6 })
    }
    }.width('100%').height('100%')
      }, (locale: string) => locale)
      // These hosts keep their position in the tree across all width breakpoints.
      // Only their geometry changes; resizing never reinitializes the session or editor.
      // One docked surface owns the strip and the panel bodies. The bodies keep
      // their position in the tree across tab switches so editors, previews and
      // the Web host keep their state; only the tab strip decides which is shown.
      Stack({ alignContent: Alignment.TopStart }) {
        Column() {
          if (this.detailOpen() && !this.showDetailContext && !this.detailClosingLauncher && (this.largeScreen || this.workbench().docked) && this.hasDetailTabs()) {
            DetailTabs({ tabs: this.detailTabItems(), active: this.currentDetailTab(), showCollapse: this.largeScreen && this.detailCoversChat(),
              compact: !this.workbench().docked && this.windowWidth < 840, touch: !this.desktop,
              showMaximize: this.largeScreen && this.windowWidth >= 840,
              sideChatAvailable: this.canCreateSideChat(),
              maximized: this.detailMaximized, onMaximize: () => this.toggleDetailMaximized(),
              onSelect: (id: string) => this.selectDetailTab(id),
              onClose: (id: string) => this.closeDetailTab(id),
              onAddFiles: () => this.addFilesTab(),
              onAddBrowser: () => this.openBrowser(),
              onAddConsole: () => this.openLinuxConsole(), onAddScript: () => this.openLinuxConsole('script'),
              onAddSideChat: () => this.createSideChat(),
              onCollapse: () => { this.setDetailPane(false); } })
              .opacity(this.workbench().docked ? 1 : this.detailReveal)
          }
          Stack() {
            AnimatedPage({ fullScreen: this.detailCoversChat(), visible: this.detailTabVisible('linux'),
              retained: this.detailTabs.includes('linux'), vertical: !this.largeScreen }) {
              this.linuxPanel('detail')
            }
            AnimatedPage({ fullScreen: this.detailCoversChat(), visible: this.detailTabVisible('files'), retained: this.workspaceOpen,
              onPresenceChanged: (present: boolean) => { this.workspacePresent = present; } }) {
              WorkspacePanel({ app: this.app, desktop: this.desktop, embedded: true, tabbed: this.largeScreen || this.workbench().docked,
                initialPath: this.workspacePath, initialFocus: this.workspaceFocus, requestId: this.workspaceRequest, searchRequest: this.workspaceSearchRequest,
                closeRequest: this.workspaceCloseRequest, tabCloseRequest: this.workspaceTabCloseRequest,
                onWorkspaceBound: (workspaceId: string) => { this.workspaceOwnerId = workspaceId; },
                linuxFilesChanged: this.linuxFilesChanged, linuxEditable: this.canEditLinux() && linuxRuntime.available,
                onLinuxScript: (path: string, content: string, version: string) =>
                  this.editLinuxScript(LinuxScript.fromFile(path, content, version), () => this.openDetailTab('linux')),
                onLinuxInput: (path: string) => this.linuxInput(path, () => this.openDetailTab('linux')),
                onClose: () => this.workspaceClosed() })
            }
            AnimatedPage({ fullScreen: this.detailCoversChat(), visible: this.detailTabVisible('preview') && this.hasPreview(),
              retained: this.previewVisible && this.hasPreview(),
              onPresenceChanged: (present: boolean) => this.previewPresenceChanged(present) }) {
              PreviewPanel({ app: this.app, threadId: this.previewThreadId, messageId: this.previewMessageId,
                previewId: this.previewId, tabbed: this.largeScreen || this.workbench().docked, onClose: () => this.closePreview() })
            }
            // The Web host stays mounted even when its tab is closed: the browser
            // session opens against an attached view, and reopening a tab reuses it.
            AnimatedPage({ fullScreen: this.detailCoversChat(), visible: this.detailTabVisible('browser'), retained: true,
              vertical: this.desktop ? !this.workbench().docked : this.windowWidth < 840,
              onPresenceChanged: (present: boolean) => this.browserPresenceChanged(present) }) {
              BrowserPanel({ browser: this.browser, expanded: this.detailTabVisible('browser'), presented: this.browserPresent,
                onPresent: () => this.revealBrowserTab(),
                tabbed: this.largeScreen || this.workbench().docked, threadId: this.app.active.id,
                startPreviews: this.browserStartPreviews(), onOpenPreview: (messageId, previewId) => this.openPreview(messageId, previewId),
                canAnnotate: this.app.canQueueInput && this.app.active.attachments.length < MAX_MESSAGE_ATTACHMENTS,
                onAnnotation: (threadId: string, pixel: image.PixelMap, page: AnnotationPage, note: string) => this.addBrowserAnnotation(threadId, pixel, page, note),
                onScreenshot: (threadId: string, pixel: image.PixelMap) => this.addBrowserAnnotation(threadId, pixel, undefined, ''),
                onSettings: () => { this.hideBrowserTab(); this.openSettings(); },
                onClose: () => this.closeBrowser(), onDismiss: () => this.hideBrowserTab() })
            }
            ForEach(this.app.sideChats(), (thread: ThreadViewModel) => {
              AnimatedPage({ visible: this.detailTabVisible('side:' + thread.id), vertical: !this.largeScreen }) {
                SideChatPanel({ app: this.app, thread: thread, desktop: this.desktop, enterToSend: this.enterToSend,
                  tabbed: this.largeScreen, onBack: () => this.setDetailPane(false),
                  active: this.detailTabVisible('side:' + thread.id), onGuideLink: (id: string) => this.openGuideLink(id, true),
                  onDelete: () => this.confirmDeleteSideChat(thread.id) })
              }
            }, (thread: ThreadViewModel) => thread.id)
            AnimatedPage({ visible: this.largeScreen && !this.compactDetailLauncher() && this.detailOpen() &&
              ((this.detailPaneOpen && (this.showDetailContext || !this.hasDetailTabs())) ||
                (this.detailClosing && this.detailClosingLauncher)) }) {
              this.detailLauncher(false)
            }
          }.width('100%').layoutWeight(1)
        }.width(this.workbench().docked ? this.detailGeometry().detailWidth - (this.desktop ? 0 : 6) : '100%')
        // A full-screen page carries its own surface. Keeping an opaque host until the
        // last exit callback would cover the chat after the page itself has faded.
        .height('100%').backgroundColor(this.workbench().docked ? $r('app.color.surface') : Color.Transparent)
      }.width(this.compactDetailLauncher() ? LAUNCHER_WIDTH :
        this.workbench().docked ? Math.max(0, this.detailGeometry().detailWidth * this.detailReveal - (this.desktop ? 0 : 6)) : '100%')
        .height(!this.desktop && this.windowWidth >= 840 ? 'calc(100% - 12vp)' : '100%')
        .borderRadius(!this.desktop && this.windowWidth >= 840 ? Radius.xl : 0).clip(true)
        .position({ x: this.compactDetailLauncher() ? this.windowWidth - LAUNCHER_WIDTH :
          this.workbench().docked ? this.windowWidth - this.detailGeometry().detailWidth * this.detailReveal : 0,
          y: !this.desktop && this.windowWidth >= 840 ? 6 : 0 })
        .hitTestBehavior(this.detailHostVisible() ? HitTestMode.Default : HitTestMode.None)
        .enabled(this.detailHostVisible())
        // A closed host keeps its retained bodies mounted but must not lay a
        // full-window transparent layer over the page.
        .visibility(this.detailHostVisible() ? Visibility.Visible : Visibility.Hidden)
        .accessibilityLevel(this.detailHostVisible() ? 'auto' : 'no-hide-descendants')
        .border({ width: { left: this.workbench().docked ? 0.5 : 0 }, color: $r('app.color.divider') })
      if (this.detailOpen() && this.compactDetailLauncher() && (this.detailPaneOpen || this.detailClosingLauncher)) {
        if (this.workbench().chatWidth < WorkbenchLayout.CHAT_MIN + LAUNCHER_WIDTH + 2 * LAUNCHER_GAP) {
          Column().width('100%').height('100%').accessibilityLevel('no')
            .onClick(() => this.setDetailPane(false, true))
        }
        Column() { this.detailLauncher(true) }
          .width(LAUNCHER_WIDTH).borderRadius(Radius.lg).clip(true)
          .position({ x: this.windowWidth - LAUNCHER_WIDTH - LAUNCHER_GAP, y: this.windowButtonInset ? 8 : WORKBENCH_HEADER_HEIGHT + 8 })
          .backgroundColor($r('app.color.surface')).border({ width: 0.5, color: $r('app.color.divider') })
          .shadow({ radius: 22, offsetY: 6, color: '#18000000' })
          .opacity(this.detailReveal).translate({ y: (this.detailReveal - 1) * 8 * this.appearance.effectStrength })
          .enabled(this.detailPaneOpen)
      }
      // Keep the entire drag target above both panels. The file list otherwise captures its right half.
      if (this.app.ready && this.workbench().docked && !this.compactDetailLauncher() && this.detailReveal >= 1 && !this.drawerOpen && !this.drawerDragging && this.drawerReveal <= 0) {
        PaneDivider({ label: t('调整侧区宽度'), compId: 'workbench-detail-divider', collapseArmed: this.resizeCollapsePane === 'detail',
          desktop: this.desktop, onReset: () => this.resetDesktopPane(true),
          onResizeStart: () => this.beginResize(true),
          onResize: (dx: number) => this.resizeDetail(dx),
          onResizeEnd: (cancelled: boolean) => this.endResize(true, cancelled) })
          .width(this.desktop ? 12 : 20).height(this.desktop ? '100%' : 'calc(100% - 12vp)')
          .position({ x: this.detailGeometry().detailX - (this.desktop ? 6 : 12), y: this.desktop ? 0 : 6 })
      }
      }
    }.width('100%').layoutWeight(1)
    .backgroundColor($r('app.color.page_background'))
    .onAreaChange((_old: Area, area: Area) => { this.windowHeight = Number(area.height); this.windowChanged(Number(area.width)); })
    .bindSheet($$this.showToolScope, this.toolScopeSheet(), { radius: Radius.sheet, title: { title: t('工具范围') },
      height: this.app.active.agentMode === 'custom' ? SheetSize.LARGE : SheetSize.FIT_CONTENT,
      detents: this.app.active.agentMode === 'custom' ? [SheetSize.LARGE] : undefined,
      preferType: this.windowWidth >= 840 ? SheetType.CENTER : SheetType.BOTTOM,
      maskColor: '#33000000',
      dragBar: true, backgroundColor: $r('app.color.page_background'), systemMaterial: this.appearance.readingSurface })
  }
}
