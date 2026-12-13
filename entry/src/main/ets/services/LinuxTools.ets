import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { ToolCall, ToolDefinition, ToolProperty } from '../model/Agent';
import { t } from '../model/I18n';
import { ToolApproval } from './ToolApproval';
import { ToolFailure, parseToolArguments } from '../model/ToolFailure';
import { AgentTools, ToolInvocationContext } from './AgentLoop';
import { Cancellation } from './Cancellation';
import { LinuxJob, linuxRuntime } from './LinuxRuntime';
import { LinuxWorkspaceScope } from './LinuxWorkspace';
import { FileJobWorkspace } from './WorkspaceFiles';
import { workspaceRelativePath } from './WorkspaceTools';

export class LinuxTools implements AgentTools {
  private context: common.Context;
  private files: FileJobWorkspace;
  private scope?: LinuxWorkspaceScope;
  private approval?: ToolApproval;

  constructor(context: common.Context, files: FileJobWorkspace, scope?: LinuxWorkspaceScope, approval?: ToolApproval) {
    this.context = context;
    this.files = files;
    this.scope = scope;
    this.approval = approval;
  }

  definitions(): ToolDefinition[] {
    if (!linuxRuntime.toolEnabled) { return []; }
    const runtime = linuxRuntime.snapshot();
    const settings = runtime.settings;
    const properties: Record<string, ToolProperty> = {
      'language': { type: 'string', description: 'Interpreter.', enum: ['shell', 'python'] },
      'source': { type: 'string', description: 'Program source.' },
      'session': { type: 'string', enum: this.approval ? ['workspace', 'terminal'] : ['workspace'],
        description: 'Default workspace runs an isolated task. Use terminal only when asked to operate the user’s live shell.' }
    };
    const network = (runtime.networkInUse ?? settings.allowNetwork) ? 'Sandbox network access is enabled. ' : 'The sandbox is offline. ';
    let description = 'Run shell or Python in the app’s single ARM64 Alpine Linux. ' + network +
      'Each workspace task starts fresh as an unprivileged user in /work. No variables or current directory carry over. ' +
      'Python sqlite3 and the sqlite3 CLI are installed. ';
    if (this.approval) {
      description += 'Explicit terminal access requires confirmation for each command, shares the interactive shell state and cannot transfer files. ';
    }
    if (settings.allowInput) {
      properties.inputPath = { type: 'string', description: 'Optional private input file.' };
      description += 'Optional inputPath copies one private workspace file (up to 1 MiB) to /work/input. ';
    }
    if (settings.allowOutput) {
      properties.outputPath = { type: 'string', description: 'Optional new output file.' };
      description += 'To create a new workspace file, set outputPath and write /work/output (up to 1 MiB). ';
    }
    if (this.scope && settings.allowInput) {
      description += 'User-mounted local directories are available read-only under $TINYBOT_MOUNTS_DIR when present. ';
      if (this.scope.project && settings.allowOutput) {
        description += 'If enabled for the current project, $TINYBOT_PROJECT_DIR is a writable directory saved after a successful job. ';
      }
    }
    description += 'Returns exitCode, stdout and stderr. Limit ' + settings.timeoutSeconds + ' seconds, 16 KiB per output stream.';
    return [{ type: 'function', executionMode: 'sequential', function: { name: 'run_linux', description: description,
      parameters: { type: 'object', properties: properties, required: ['language', 'source'], additionalProperties: false } } }];
  }

  async execute(call: ToolCall, cancellation: Cancellation, context?: ToolInvocationContext): Promise<string> {
    cancellation.check();
    if (call.function.name !== 'run_linux') {
      throw new ToolFailure('TOOL_UNAVAILABLE', 'Linux runtime cannot execute this tool.', 'check_available_tools');
    }
    if (context?.workspaceWrite !== undefined) {
      throw new ToolFailure('PERMISSION_DENIED', 'This context restricts workspace writes.', 'check_permissions');
    }
    const args = parseToolArguments(call.function.arguments) as LinuxJob;
    if (!args || !['shell', 'python'].includes(args.language) || typeof args.source !== 'string' ||
      !args.source.trim() || args.source.length > 32768 ||
      Object.keys(args).some((key: string) => !['language', 'source', 'session', 'inputPath', 'outputPath'].includes(key)) ||
      (args.session !== undefined && !['terminal', 'workspace'].includes(args.session)) ||
      (args.session === 'terminal' && (args.inputPath !== undefined || args.outputPath !== undefined)) ||
      (args.inputPath !== undefined && typeof args.inputPath !== 'string') ||
      (args.outputPath !== undefined && typeof args.outputPath !== 'string')) {
      throw new ToolFailure('INVALID_ARGUMENTS', 'Expected shell or python, up to 32768 characters of source, and optional file paths.', 'fix_arguments');
    }
    const job: LinuxJob = { language: args.language, source: args.source, session: args.session,
      inputPath: args.inputPath === undefined ? undefined : workspaceRelativePath(args.inputPath, false),
      outputPath: args.outputPath === undefined ? undefined : workspaceRelativePath(args.outputPath, false) };
    if (job.session === 'terminal') {
      if (!this.approval) { throw new ToolFailure('PERMISSION_DENIED', 'Interactive terminal approval unavailable.', 'use_workspace'); }
      await this.approval.request(t('允许助手操作当前终端？'),
        t('仅允许本次执行。命令可以读取和修改当前终端的环境。') + '\n\n' + job.language + '\n' + job.source, cancellation);
      cancellation.check();
    }
    if (!context) { return JSON.stringify(await linuxRuntime.runTool(this.context, job, this.files, cancellation, this.scope)); }
    // Tool execution starts after approval, including for commands that never print.
    context.execution.linuxTranscript = '';
    context.reportProgress?.();
    const decoder = util.TextDecoder.create('utf-8');
    let pending = '';
    let timer = -1;
    const flush = (): void => {
      timer = -1;
      if (pending.length) {
        context.execution.linuxTranscript = (context.execution.linuxTranscript || '') + pending;
        pending = '';
        context.reportProgress?.();
      }
    };
    try {
      const receipt = await linuxRuntime.runTool(this.context, job, this.files, cancellation, this.scope, (frame: Uint8Array) => {
        pending += decoder.decodeToString(frame, { stream: true });
        if (timer === -1) { timer = setTimeout(flush, 120); }
      });
      return JSON.stringify(receipt);
    } finally {
      clearTimeout(timer);
      pending += decoder.decodeToString(new Uint8Array(0));
      flush();
    }
  }
}
