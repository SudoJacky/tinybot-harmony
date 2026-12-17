import { LinuxWebOptions } from '../services/LinuxWeb';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { t } from '../model/I18n';
import { linuxFileLanguage } from '../model/LinuxLanguage';
import lazy { BUILTIN_SKILL_DOCUMENTS } from '../model/BuiltinSkillCatalog';
import { Diagnostics } from '../model/Diagnostics';
import { WorkspaceStore } from '../model/WorkspaceStore';
import { ToolFailure, ToolResultError } from '../model/ToolFailure';
import { Cancellation, RunCancelledError } from '../services/Cancellation';
import { LinuxTools } from '../services/LinuxTools';
import { linuxRuntime } from '../services/LinuxRuntime';
import { writeLinuxBytes } from '../services/LinuxExchange';
import { NativeWorkspaceFiles } from '../services/NativeWorkspaceFiles';
import { WorkspaceListing } from '../services/WorkspaceFiles';
import { ChatViewModel } from './ChatViewModel';
import { ToolExecutionViewModel } from './SessionViewModels';
import { LinuxScript, SCRIPT_LIMIT } from './LinuxScript';
import { LinuxCommand, LinuxWorkbenchState, linuxArtifacts } from './LinuxWorkbenchState';

// Capture the target before the first await. Navigating to another conversation
// while a job is queued must never change its workspace or its execution record.
export class LinuxScriptActions {
  private context: common.Context;
  private files: NativeWorkspaceFiles;
  private project: boolean;
  private workspaceId: string;
  private threadId: string;

  constructor(context: common.Context, app: ChatViewModel, desk: LinuxWorkbenchState) {
    if (!app.canQueueInput || app.active.id !== desk.threadId || app.activeWorkspaceId !== desk.workspaceId ||
      app.productivity.options?.readOnly || app.saveError) {
      throw new Error(app.saveError || t('当前对话无法保存或运行脚本。'));
    }
    this.context = context;
    this.workspaceId = desk.workspaceId;
    this.threadId = desk.threadId;
    this.project = !!app.activeProject;
    const store = new WorkspaceStore(context.getApplicationContext().filesDir);
    const id = this.workspaceId;
    this.files = new NativeWorkspaceFiles(store.pathFor(id), app.activeProject?.sharedFolders || [],
      () => app.projects.find((project) => project.workspaceId === id)?.sharedFolders || []);
  }

  async outputConflicts(path: string, signal: Cancellation): Promise<string[]> {
    return this.files.jobOutputConflicts(path, signal);
  }

  async listInputs(directory: string, signal: Cancellation, offset: number): Promise<WorkspaceListing> {
    const result = await this.files.list(directory || '.', signal, offset);
    result.entries = result.entries.filter((entry) => {
      const path = directory ? directory + '/' + entry.name : entry.name;
      return (entry.kind === 'file' || entry.kind === 'directory') && !this.files.isShared(path);
    });
    return result;
  }

  async readManifest(path: string): Promise<string> {
    const bytes = await this.files.readJobInput(path, 128 * 1024, new Cancellation());
    try { return util.TextDecoder.create('utf-8', { fatal: true }).decodeToString(bytes); }
    catch (_) { throw new Error(t('请使用 UTF-8 编码的依赖清单。')); }
  }

  async openScript(command: LinuxCommand, signal: Cancellation): Promise<LinuxScript> {
    const path = command.script;
    if (typeof path !== 'string' || !linuxFileLanguage(path) || command.source !== undefined ||
      command.skill !== undefined || command.action !== undefined || path.startsWith('attachments/') || this.files.isShared(path)) {
      throw new Error(t('记录中没有可编辑的脚本。'));
    }
    // A receipt references a path, never an authority to overwrite an older version.
    const file = await this.files.read(path, signal, 4 * SCRIPT_LIMIT);
    signal.check();
    if (file.content.length > SCRIPT_LIMIT) { throw new Error(t('脚本需要包含 1 至 32768 个字符。')); }
    return LinuxScript.fromCommand(command, LinuxScript.fromFile(path, file.content, file.version));
  }

  async exportPreview(desk: LinuxWorkbenchState, execution: ToolExecutionViewModel, path: string,
    signal: Cancellation): Promise<void> {
    const run = desk.selectedRun;
    if (!run || run.web || run.execution !== execution || desk.selected !== execution ||
      run.threadId !== this.threadId || run.workspaceId !== this.workspaceId || execution.status !== 'complete' ||
      !execution.previewContent) { throw new Error(t('预览已失效，请重新运行。')); }
    if (!linuxRuntime.snapshot().settings.allowOutput) { throw new Error(t('Linux 沙盒未获准向工作区导出文件。')); }
    if (!/\.html?$/i.test(path)) { throw new Error(t('请填写 .html 输出路径，留空可直接预览。')); }
    // Save the bundle that was reviewed, even if the source or dependencies have since changed.
    const html = new util.TextEncoder().encodeInto(execution.previewContent);
    await this.files.createJobOutput(path, html, signal);
    execution.previewExport = { path: path, bytes: html.byteLength };
  }

  async createWebProject(): Promise<LinuxScript> {
    const signal = new Cancellation();
    const names = ['server.mjs', 'app.tsx', 'style.css'];
    const example = BUILTIN_SKILL_DOCUMENTS.find((item) => item.name === 'linux');
    const contents = names.map((name: string) => {
      const source = example?.files.find((file) => file.path === 'references/poll/' + name)?.content;
      if (!source) { throw new Error(t('找不到内置 Web 示例。')); }
      return new util.TextEncoder().encodeInto(source);
    });
    const existing = new Set<string>(await this.files.jobOutputConflicts('web-poll', signal));
    let folder = 'web-poll';
    for (let n = 2; existing.has(folder); n++) { folder = 'web-poll-' + n; }
    const paths = names.map((name: string) => folder + '/' + name);
    // Use the same staged, create-only publication as multi-file job outputs.
    await this.files.createJobOutputs(paths, signal, (i: number, fd: number) =>
      writeLinuxBytes(fd, contents[i].buffer as ArrayBuffer, 0), async () => {});
    const entry = await this.files.read(paths[0], signal);
    const script = LinuxScript.fromFile(paths[0], entry.content, entry.version);
    script.showCode();
    script.webExample = true;
    return script;
  }

  async save(script: LinuxScript): Promise<void> {
    if (script.saving) { return; }
    const path = script.destination();
    const content = script.source;
    const version = script.writeVersion(path);
    if (this.files.isShared(path)) { throw new Error(t('请将脚本保存到私有工作区。')); }
    script.saving = true;
    try {
      const saved = await this.files.write(path, content, new Cancellation(), { version: version });
      script.path = path;
      script.saved(path, content, saved.version);
    } catch (error) {
      if (error instanceof ToolFailure && error.code === 'FS_NOT_OBSERVED' && version === null) {
        throw new Error(t('该文件已存在，请从工作区打开或换一个文件名。'));
      }
      if (error instanceof ToolFailure && (error.code === 'FS_STALE_VERSION' || error.code === 'FS_NOT_OBSERVED')) {
        throw new Error(t('文件已变化，请重新打开并检查。'));
      }
      throw error as Error;
    } finally { script.saving = false; }
  }

  async run(desk: LinuxWorkbenchState, script: LinuxScript, web?: LinuxWebOptions): Promise<boolean> {
    const job = script.job();
    const execution = new ToolExecutionViewModel({
      call: { id: util.generateRandomUUID(), type: 'function', function: { name: 'run_linux', arguments: JSON.stringify(job) } },
      status: 'running', output: '', linuxTranscript: ''
    });
    const tools = new LinuxTools(this.context, this.files, {
      id: this.workspaceId, project: this.project, threadId: this.threadId
    });
    // Store the launch options, not the resolved list of files.
    desk.start(execution, web !== undefined, script.path.trim(), web?.hostPort, web?.guestPort);
    try {
      execution.output = await tools.runScript(execution, new Cancellation(), web, script.destination());
      execution.status = 'complete';
      return linuxArtifacts(execution.output).length > 0;
    } catch (error) {
      const interrupted = error instanceof RunCancelledError;
      execution.output = error instanceof ToolResultError ? error.output :
        JSON.stringify({ error: interrupted ? t('已停止') : (error as Error).message });
      execution.status = interrupted ? 'interrupted' : 'failed';
      if (!interrupted) { Diagnostics.log('warn', 'linux-script', 'execution_failed', {}, error as Error); }
      return false;
    } finally { desk.finish(execution); }
  }
}
