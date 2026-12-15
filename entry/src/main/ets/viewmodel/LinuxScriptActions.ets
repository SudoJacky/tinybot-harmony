import { LinuxWebOptions } from '../services/LinuxWeb';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { t } from '../model/I18n';
import { Diagnostics } from '../model/Diagnostics';
import { WorkspaceStore } from '../model/WorkspaceStore';
import { ToolFailure, ToolResultError } from '../model/ToolFailure';
import { Cancellation, RunCancelledError } from '../services/Cancellation';
import { LinuxTools } from '../services/LinuxTools';
import { NativeWorkspaceFiles } from '../services/NativeWorkspaceFiles';
import { WorkspaceListing } from '../services/WorkspaceFiles';
import { ChatViewModel } from './ChatViewModel';
import { ToolExecutionViewModel } from './SessionViewModels';
import { LinuxScript } from './LinuxScript';
import { LinuxWorkbenchState, linuxArtifacts } from './LinuxWorkbenchState';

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
    // Keep the draft name in the local history. The guest only receives the submitted source and file mappings.
    desk.start(execution, web !== undefined, script.path.trim());
    try {
      execution.output = await tools.runScript(execution, new Cancellation(), web);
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
