import { copyData } from '../model/DataCopy';
import { TurnAction } from '../model/ExperienceMetrics';
import { experiencePlan } from './ExperiencePlan';
import { BrowserPreview } from '../model/BrowserPreview';
import { ProviderEffects } from './providers/Provider';
import { PresentTools } from './PresentTools';
import { ImageGenerationTools } from './ImageGenerationTools';
import { ImageInspectionTools } from './ImageInspectionTools';
import { NativeImageGenerator } from './NativeImageGenerator';
import { PreviewTools } from './PreviewTools';
import { LifePanels } from './LifePanels';
import { ProviderBalanceSource } from './ProviderBalanceSource';
import { LifeBoards } from './LifeBoards';
import { LifePanelTools } from './LifePanelTools';
import { MailAccounts } from './MailAccounts';
import { MailTools } from './MailTools';
import { ImaTools } from './ImaTools';
import { imaClient } from './ImaClient';
import { ImaKnowledge } from './ImaKnowledge';
import { installNativePanelAgent } from './NativePanelAgent';
import { PreviewCapture } from './PreviewCapture';
import { savePreviewRepair } from './PreviewRecovery';
import { WebSearchTools } from './WebSearchTools';
import { NativeSearchTransport } from './NativeSearchTransport';
import { BrowserSearchTransport } from './BrowserSearchTransport';
import { isSupportedSearchProvider } from '../model/WebSearch';
import { isSupportedProtocol } from '../model/ProviderEndpoint';
import { ProductivityData, Attachment, McpServer } from '../model/Productivity';
import { LiveResources, McpRequest } from '../model/ResourceManagement';
import { SkillData, SkillFile } from '../model/Skills';
import { common } from '@kit.AbilityKit';
import { prepareNativeMcp } from './NativeResourceSetup';
import { McpConnection } from './McpConnection';
import { McpStdioClient } from './McpStdioClient';
import { McpClient } from './McpClient';
import { SkillInstaller } from './SkillInstaller';
import { nativeSkillHub } from './NativeSkillHub';
import { SkillHub } from './SkillHub';
import { CodeExecutionTools } from './CodeExecutionTools';
import { actionInputs } from '../model/LinuxAction';
import { LinuxActions, actionResult } from './LinuxActions';
import { PanelLinuxRefresh } from './PanelLinuxRefresh';
import { LinuxWorkspaceScope } from './LinuxWorkspace';
import { LinuxTools } from './LinuxTools';
import { linuxRuntime } from './LinuxRuntime';
import { NativeCodeExecutor } from './NativeCodeExecutor';
import { WorkspaceCode } from './WorkspaceCode';
import { MAX_PRESENTATION_BYTES, OfficeLayoutReview } from './OfficeLayoutReview';
import { presentationImage } from './PresentationImage';
import { NativeOrchestrationExecutor } from './NativeOrchestrationExecutor';
import { WebUiPreflight } from './WebUiPreflight';
import { InteractionTools } from './InteractionTools';
import { UsageLedger } from './UsageLedger';
import { FinishRun, UsageRecorder, UsageToolActivity, RequestUsage } from '../model/Usage';
import { ModelMessage, ContextDiagnostics } from '../model/Agent';
import { Cancellation } from './Cancellation';
import { RuleTools } from './RuleTools';
import { McpTools } from './McpTools';
import { ToolApproval, requestScript } from './ToolApproval';
import { BrowserSession } from './BrowserSession';
import { BrowserTools } from './BrowserTools';
import { Attachments } from './Attachments';
import { NativeImageWorkspace } from './NativeImageWorkspace';
import { AttachmentTools } from './AttachmentTools';
import { util } from '@kit.ArkTS';
import { Diagnostics } from '../model/Diagnostics';
import { LogFields } from '../model/DiagnosticLog';
import { ArkDataConversationStore } from './ArkDataConversationStore';
import { NativeData } from './NativeData';
import { WorkspaceStore } from '../model/WorkspaceStore';
import { ProviderProfile, imageService } from '../model/ProviderProfiles';
import { ExtensionSettings } from '../model/Skills';
import { AgentRuntime } from './AgentRuntime';
import { AgentTools } from './AgentLoop';
import { CredentialStore } from './CredentialStore';
import { SessionResources } from './SessionContracts';
import { ProjectData } from '../model/Project';
import { SharedFolder } from '../model/SharedFolders';
import { t } from '../model/I18n';
import { FileAnnotation } from '../model/FileAnnotation';
import { ProjectFolderAccess } from './ProjectFolderAccess';
import { SessionService } from './SessionService';
import { NativeWorkspaceFiles } from './NativeWorkspaceFiles';
import { WorkspaceTools } from './WorkspaceTools';
import { nativeWorkspaceDiffs } from './NativeWorkspaceDiff';
import { NativeWebTransport } from './NativeWebTransport';
import { WebTools } from './WebTools';
import { SkillTools } from './SkillTools';
import { UserGuideTools } from './UserGuideTools';
import { ToolSet } from './ToolSet';
import { profileProvider } from './providers/DefaultProviders';
import { ProviderRegistry } from './providers/ProviderRegistry';
import { OUTPUT_WORD_LIST, OutputWordMatcher } from './OutputWordGuard';
import { huaweiAccount } from './HuaweiAccount';
import { backgroundGeneration } from './BackgroundGeneration';
import { completionNotifications } from './CompletionNotifications';

class NativeProviderEffects implements ProviderEffects {
  hydrate(messages: ModelMessage[], cancellation: Cancellation): Promise<ModelMessage[]> { return Attachments.hydrate(messages, cancellation); }
  recordUsage(record: RequestUsage): void { UsageLedger.record(record); }
}

class NativeUsageRecorder implements UsageRecorder {
  action(id: string, action: TurnAction): void { experiencePlan.action(id, action); }
  beginRun(): FinishRun | undefined { return experiencePlan.begin(); }
  recordTool(id: string, activity: UsageToolActivity): void { UsageLedger.recordTool(id, activity); }
  recordContext(id: string, diagnostics: ContextDiagnostics): void {
    if (Diagnostics.acceptsLog('debug')) { Diagnostics.log('debug', 'context', 'inspected', { sessionId: id, tokens: diagnostics.tokens, budget: diagnostics.inputBudget, tools: diagnostics.toolTokens, messages: diagnostics.historyTokens }); }
  }
}

export class NativeSessionResources implements SessionResources {
  authorizeGeneration(): Promise<void> { return huaweiAccount.requireLogin(); }
  async prepareGeneration(): Promise<void> {
    if (!this.context) { return; }
    await backgroundGeneration.beginTurn();
    completionNotifications.prepare().catch((error: Error) =>
      Diagnostics.log('error', 'notification', 'authorization_failed', undefined, error));
  }
  private workspaces: WorkspaceStore;
  private lifePanels: LifePanels;
  private lifeBoards: LifeBoards;
  private providers: ProviderRegistry;
  private approval: ToolApproval;
  private browser?: BrowserSession;
  private profiles: ProviderProfile[] = [];
  private context?: common.UIAbilityContext;
  private officeLibrary?: string;
  constructor(workspaceFilesDir: string, providers: ProviderRegistry, approval: ToolApproval, context?: common.UIAbilityContext, browser?: BrowserSession) {
    this.skillHub = nativeSkillHub(workspaceFilesDir);
    this.browser = browser;
    this.lifePanels = new LifePanels(workspaceFilesDir);
    this.lifeBoards = new LifeBoards(workspaceFilesDir);
    this.context = context;
    this.workspaces = new WorkspaceStore(workspaceFilesDir); this.providers = providers; this.approval = approval;
  }
  createId(): string { return util.generateRandomUUID(); }
  recoverUi(threadId: string, content: string, error: Error, cancellation: Cancellation, workspaceId?: string): Promise<string> {
    return savePreviewRepair(new NativeWorkspaceFiles(this.workspaces.pathFor(workspaceId || threadId)),
      this.createId(), content, error, cancellation);
  }
  ensureWorkspace(id: string, sharedWorkspaceId?: string): Promise<void> {
    return sharedWorkspaceId === undefined ? this.workspaces.ensureThread(id) : this.workspaces.requireWorkspace(sharedWorkspaceId);
  }
  async prepareWorkspaces(projectWorkspaceIds: string[], threadWorkspaceIds: string[]): Promise<void> {
    await this.workspaces.prepareWorkspaces(projectWorkspaceIds, threadWorkspaceIds);
    await new MailAccounts().loadCapabilities();
  }
  async prepareAttachments(items: Attachment[], threadId: string, sharedWorkspaceId?: string): Promise<Attachment[]> {
    await this.ensureWorkspace(threadId, sharedWorkspaceId);
    return Attachments.inWorkspace(items, sharedWorkspaceId ?? threadId);
  }
  async verifyFileAnnotations(threadId: string, items: FileAnnotation[], project?: ProjectData): Promise<void> {
    const files = new NativeWorkspaceFiles(this.workspaces.pathFor(project?.workspaceId || threadId), project?.sharedFolders || []);
    const versions = new Map<string, string>();
    for (const item of items) {
      let version = versions.get(item.path);
      if (version === undefined) {
        version = item.kind === 'element' ? (await files.read(item.path, new Cancellation())).version : await files.binaryVersion(item.path);
        versions.set(item.path, version);
      }
      if (item.version !== version) { throw new Error(item.path + ' · ' + t('文件已变化，请重新打开并检查。')); }
    }
  }
  persistProjectFolders(folders: SharedFolder[]): Promise<void> { return ProjectFolderAccess.persist(folders); }
  revokeProjectFolders(folders: SharedFolder[]): Promise<void> { return ProjectFolderAccess.revoke(folders); }
  activateProjectFolders(projects: ProjectData[]): Promise<void> { return ProjectFolderAccess.activateAll(projects); }
  tools(id: string, extensions: ExtensionSettings, selected: string, productivity?: ProductivityData, attachments: Attachment[] = [], live?: LiveResources, workspaceId?: string, project?: ProjectData, resolvePreview?: (previewId: string) => BrowserPreview): AgentTools {
    const root = this.workspaces.pathFor(workspaceId || id);
    const files = new NativeWorkspaceFiles(root, project?.sharedFolders || [], undefined,
      live?.askForToolApproval === false ? undefined :
        (path, cancellation) => this.approval.request(t('允许写入云端共享文件夹？'), path, cancellation));
    const workspaceTools = new WorkspaceTools(files, nativeWorkspaceDiffs);
    const context = this.context;
    const readAsset = async (archive: string, file: SkillFile, signal: Cancellation): Promise<string> => {
      const content = await this.skillHub.packages.local(archive, file, signal);
      if (content.text === undefined) { throw new Error(t('文件不是 UTF-8 文本。') + ' ' + file.path); }
      return content.text;
    };
    const groups: AgentTools[] = [workspaceTools, new AttachmentTools(attachments), new UserGuideTools(),
      new SkillTools(extensions.skills, selected, live ? () => live.skills() : undefined, context ? async (name: string, path: string) => {
        const bytes = await context.resourceManager.getRawFileContent('skills/' + name + '/' + path);
        return new util.TextDecoder('utf-8', { fatal: true }).decodeToString(bytes);
      } : undefined, readAsset), new InteractionTools(this.approval)];
    const workspaceCode = context ? new WorkspaceCode(files, workspaceTools, new NativeOrchestrationExecutor(true), async () => {
      if (this.officeLibrary === undefined) {
        const bytes = await context.resourceManager.getRawFileContent('office/office.bundle.js');
        this.officeLibrary = new util.TextDecoder('utf-8', { fatal: true }).decodeToString(bytes);
      }
      return this.officeLibrary;
    }, (encoded, cancellation) => OfficeLayoutReview.check(encoded, cancellation),
    async (bytes, cancellation) => (await presentationImage(bytes, cancellation)).bytes) : undefined;
    groups.push(new CodeExecutionTools(new NativeCodeExecutor(), workspaceCode));
    if (context && linuxRuntime.available) {
      const scope: LinuxWorkspaceScope = { id: workspaceId || id, project: project !== undefined, threadId: id };
      const actions = new LinuxActions(context, scope, () => productivity?.options?.readOnly !== true);
      groups.push(new LinuxTools(context, files, scope, this.approval,
        { list: () => live ? live.skills() : extensions.skills, selected: selected, readAsset: readAsset }, async (key, inputs, signal, callId) => {
          const result = await actions.run(key, inputs, signal, false, (action, args, cancellation) =>
            requestScript(this.approval, t('运行 Linux 工具 {0}？', [action.name]), {
              language: action.language, source: action.source, parameters: JSON.stringify(args, null, 2),
              notice: t('仅本次运行。结果将返回给助手。')
            }, cancellation), callId);
          return JSON.stringify(result);
        }));
    }
    groups.push(new LifePanelTools(this.lifePanels, workspaceId || id, id, files, this.lifeBoards,
      (page, storage, context, cancellation, options) => WebUiPreflight.validatePanel(page, storage, context, cancellation, options)));
    groups.push(new MailTools());
    const ima = context ? new ImaKnowledge(imaClient, files, context.cacheDir,
      live?.askForToolApproval === false ? undefined :
        (title, details, cancellation) => this.approval.request(title, details, cancellation)) : undefined;
    groups.push(new ImaTools(imaClient, ima));
    groups.push(new PresentTools((path: string) => files.checkedPath(path)));
    const imageFiles = new NativeImageWorkspace(files, live?.imageAttachments || (() => attachments));
    groups.push(new ImageInspectionTools((path, maximum, cancellation) => imageFiles.readJobInput(path, maximum, cancellation),
      (bytes, name) => Attachments.saveInspection(bytes, name),
      context ? async (path, slide, cancellation) =>
        OfficeLayoutReview.capture(await files.readJobInput(path, MAX_PRESENTATION_BYTES, cancellation), slide, cancellation) : undefined));
    const imageModel = productivity?.options?.imageGeneration;
    const generator = imageService(this.profiles, imageModel);
    if (generator && imageModel) {
      groups.push(new ImageGenerationTools(new NativeImageGenerator(generator, imageModel.modelId, new CredentialStore()),
        imageFiles,
        () => this.createId(), generator.protocol === 'openai-images', live?.askForToolApproval === false ? undefined :
          (input, paths, cancellation) => this.approval.request(t('允许调用图片生成服务？'),
            [generator.name + ' · ' + imageModel.modelId, generator.baseUrl,
              t('提示词和所选参考图将发送给此服务。'), input.prompt].concat(paths).join('\n'), cancellation)));
    }
    groups.push(new PreviewTools(files, (content, cancellation) => WebUiPreflight.validate(content, cancellation),
      (content, cancellation, png) => PreviewCapture.capture(content, cancellation, png),
      (path, bytes, cancellation) => files.createJobOutput(path, bytes, cancellation)));
    if (extensions.webEnabled) { groups.push(new WebTools(new NativeWebTransport())); }
    if (this.browser) {
      groups.push(new BrowserTools(this.browser, id, productivity?.options?.readOnly === true, resolvePreview,
        live?.askForToolApproval === false ? undefined : this.approval));
    }
    const search = productivity?.options?.search;
    if (extensions.webEnabled && search?.enabled && isSupportedSearchProvider(search.provider)) {
      if (search.provider === 'bing-browser') {
        if (this.browser?.policy !== 'disabled') { groups.push(new WebSearchTools(new BrowserSearchTransport(this.browser, id), 'sequential')); }
      } else {
        groups.push(new WebSearchTools(new NativeSearchTransport(search, new CredentialStore(), id, (record) => UsageLedger.record(record), () => this.profiles)));
      }
    }
    if (productivity) {
      groups.push(new McpTools(productivity.servers, this.approval, (server) => this.mcpClient(server, workspaceId || id, id),
        live ? () => live.servers() : undefined, live?.askForToolApproval !== false, productivity.options?.readOnly !== true));
    }
    return new RuleTools(new ToolSet(groups), productivity?.options?.readOnly === true);
  }
  async afterTask(threadId: string, messageId: string, content: string, workspaceId?: string): Promise<void> {
    await new NativeWorkspaceFiles(this.workspaces.pathFor(workspaceId || threadId)).write('任务结果/' + messageId + '.md', content, new Cancellation());
  }
  configureProviders(profiles: ProviderProfile[]): void {
    this.profiles = copyData(profiles);
    ProviderBalanceSource.configure(this.profiles);
    for (const info of this.providers.list()) { this.providers.unregister(info.id); }
    for (const profile of profiles) {
      if (isSupportedProtocol(profile.protocol)) { this.providers.register(profileProvider(profile, new NativeProviderEffects())); }
    }
  }
  reportError(event: string, error: Error | string, fields?: LogFields): void { Diagnostics.log('error', 'session', event, fields, error); }
  scheduleMemory(callback: () => void, delay: number): () => void {
    const timer = setTimeout(callback, delay);
    return () => { clearTimeout(timer); };
  }
  reportMemory(event: string, fields?: LogFields): void { Diagnostics.log('info', 'memory', event, fields); }
  reportResources(event: string, fields?: LogFields): void { Diagnostics.log('info', 'resources', event, fields); }
  skillHub: SkillHub;
  installSkill(source: string, paths: string[], cancellation: Cancellation): Promise<SkillData> {
    return new SkillInstaller(new NativeWebTransport()).install(source, paths, cancellation);
  }
  prepareMcp(server: McpServer, request: McpRequest, cancellation: Cancellation, confirm: boolean = true): Promise<McpServer> {
    return prepareNativeMcp(server, request, this.approval, this.context, cancellation, confirm);
  }
  private mcpClient(server: McpServer, workspaceId: string, threadId: string): McpConnection {
    if (server.transport !== 'stdio') { return new McpClient(server); }
    return new McpStdioClient(server, this.context, { id: workspaceId, project: workspaceId !== threadId, threadId: threadId });
  }
  closeMcp(id: string): void { linuxRuntime.closeMcp(id); }
  async testMcp(server: McpServer, cancellation: Cancellation, workspaceId: string, threadId: string): Promise<number> {
    return (await this.mcpClient(server, workspaceId, threadId).list(cancellation)).length;
  }
}

// Native composition root. The session service can also run with an in-memory repository/model.
export function createNativeSessionService(context: common.UIAbilityContext, approval: ToolApproval, browser: BrowserSession | undefined,
  requestStreamFrame: (flush: () => void) => void, requestStartupFrame: (flush: () => void) => void): SessionService {
  const workspaceFilesDir = context.getApplicationContext().filesDir;
  const data = NativeData.forFilesDir(context.filesDir) ?? new NativeData(context, workspaceFilesDir);
  Attachments.configure(workspaceFilesDir);
  // Packaged snapshot: konsheng/Sensitive-lexicon@68a595fb24d31bd9f882c081b4252443a69ac57b.
  let outputWords: Promise<OutputWordMatcher> | undefined;
  const loadOutputWords = async (): Promise<OutputWordMatcher> => {
    const data = await context.resourceManager.getRawFileContent(OUTPUT_WORD_LIST);
    return new OutputWordMatcher(util.TextDecoder.create('utf-8').decodeToString(data));
  };
  const providers = new ProviderRegistry(() => huaweiAccount.requireLogin(), () => outputWords ?? (outputWords = loadOutputWords()));
  const credentials = new CredentialStore();
  const session = new SessionService(new ArkDataConversationStore(() => data.open()), new AgentRuntime(providers, credentials, new NativeUsageRecorder(),
    (content, cancellation) => WebUiPreflight.validate(content, cancellation), new NativeOrchestrationExecutor(), browser), credentials,
    new NativeSessionResources(workspaceFilesDir, providers, approval, context, browser), approval, requestStreamFrame, requestStartupFrame);
  const unsubscribeUsageStartup = session.subscribe((event) => {
    if (!event.state.ready) { return; }
    unsubscribeUsageStartup();
    if (!UsageLedger.isReady) {
      UsageLedger.configure(context.filesDir, () => data.open()).catch((error: Error) =>
        Diagnostics.log('error', 'storage', 'usage_load_failed', undefined, error));
    }
  });
  installNativePanelAgent(workspaceFilesDir, providers, credentials, () => session.runtimeSettings());
  PanelLinuxRefresh.install(new WorkspaceStore(workspaceFilesDir).rootDir, async (owner, id, inputs, signal, validateOnly) => {
    const actions = new LinuxActions(context, { id: owner, project: false },
      () => session.runtimeSettings().productivity?.options?.readOnly !== true);
    if (validateOnly) { return actionInputs(await actions.get(id, true), inputs); }
    return actionResult(await actions.run(id, inputs, signal, true));
  });
  backgroundGeneration.attach(session, context); completionNotifications.attach(session, context);
  if (browser) {
    browser.configure((policy) => session.setBrowserPolicy(policy), (event, fields, error) => Diagnostics.log(error === undefined ? 'info' : 'error', 'browser', event, fields, error));
    session.subscribe((event) => { if (event.data) { browser.updatePolicy(event.data.extensions?.browserPolicy || 'unset'); } });
  }
  return session;
}
