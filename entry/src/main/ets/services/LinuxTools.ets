import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { t } from '../model/I18n';
import { ToolCall, ToolDefinition, ToolExecution, ToolProperty } from '../model/Agent';
import { LinuxActionRunner, LinuxSkillAccess, withLinuxJob } from './LinuxPrograms';
import { agentWeb, LinuxRequest } from './LinuxAgentWeb';
import { managePackages, packageDefinition } from './LinuxPackageTools';
import { ToolApproval } from './ToolApproval';
import { parseToolArguments, ToolFailure } from '../model/ToolFailure';
import { AgentTools, ToolInvocationContext } from './AgentLoop';
import { Cancellation } from './Cancellation';
import { LinuxJob, linuxRuntime } from './LinuxRuntime';
import { LinuxWebOptions } from './LinuxWeb';
import { LinuxWorkspaceScope } from './LinuxWorkspace';
import { StreamingJobWorkspace } from './WorkspaceFiles';
import { LINUX_OUTPUT_COUNT } from './LinuxJobConfig';
import { LINUX_LANGUAGES } from '../model/LinuxLanguage';

export class LinuxTools implements AgentTools {
  private context: common.Context;
  private files: StreamingJobWorkspace;
  private scope?: LinuxWorkspaceScope;
  private approval?: ToolApproval;
  private skills?: LinuxSkillAccess;
  private action?: LinuxActionRunner;

  constructor(context: common.Context, files: StreamingJobWorkspace, scope?: LinuxWorkspaceScope, approval?: ToolApproval,
    skills?: LinuxSkillAccess, action?: LinuxActionRunner) {
    this.context = context;
    this.files = files;
    this.scope = scope;
    this.approval = approval;
    this.skills = skills;
    this.action = action;
  }

  definitions(): ToolDefinition[] {
    if (!linuxRuntime.toolEnabled) { return []; }
    const runtime = linuxRuntime.snapshot();
    const settings = runtime.settings;
    const properties: Record<string, ToolProperty> = {
      'language': { type: 'string', description: 'For inline source only. javascript runs Node.js. tsx builds a browser page with esbuild. Use outputPath to save its HTML.', enum: LINUX_LANGUAGES.slice() },
      'source': { type: 'string', description: 'Inline program. Supply with language.' },
      'args': { type: 'object', additionalProperties: true, description: 'Optional JSON object in $TINYBOT_ARGS, up to 16 KiB.' },
      'session': { type: 'string', enum: this.approval ? ['workspace', 'terminal'] : ['workspace'],
        description: 'Default workspace runs an isolated task. Use terminal only when asked to operate the user’s live shell.' }
    };
    if (settings.allowInput || (this.skills && this.approval)) {
      properties.script = { type: 'string', description: 'Instead of language + source, use a .py, .sh, .js, .mjs, .cjs, .jsx, .ts or .tsx path' +
        (settings.allowInput ? ' in the private workspace or a named Skill.' : ' in a named Skill.') };
    }
    if (this.skills && this.approval) {
      properties.skill = { type: 'string', description: 'Enabled Skill name for a scripts/ path. Requires one-time approval.' };
    }
    if (this.action) {
      properties.action = { type: 'string', description: 'Saved Linux tool ID supplied by the user. Only args may accompany it. Requires approval.' };
    }
    const network = (runtime.networkInUse ?? settings.allowNetwork) ? 'Sandbox network access is enabled. ' : 'The sandbox is offline. ';
    let description = 'Run shell, Python, Node.js or build TSX in the app’s ARM64 Alpine Linux. ' + network +
      'Each workspace task starts fresh as an unprivileged user in /work. No variables or current directory carry over. ' +
      'SQLite is installed. Run tinybot-info to check web tools. TSX targets #root and accepts one HTML outputPath. ';
    if (this.approval) {
      description += 'Explicit terminal access requires confirmation for each command, shares the interactive shell state and cannot transfer files. ';
    }
    if (settings.allowInput) {
      properties.inputPath = { type: 'string', description: 'Optional private input file.' };
      properties.inputPaths = { type: 'array', minItems: 1,
        items: { type: 'string', description: 'Relative workspace path.' }, description: 'Private input files, instead of inputPath.' };
      properties.projectFiles = { type: 'boolean', description: 'Private subfolder scripts only. Set false for entry only, or true with inputPaths to add extra files to the folder.' };
      description += 'Prefer script in a dedicated private subfolder. Omit input paths to copy its folder recursively and run from there ' +
        '(128 MiB total, no hidden files, keys or node_modules). Root scripts, inline code and Skills do not auto-import. ' +
        'Explicit inputPath (/work/input) or inputPaths (/work/inputs/<path>) selects only those files by default and keeps /work as cwd. ';
    }
    if (settings.allowOutput) {
      properties.outputPath = { type: 'string', description: 'Optional new output file.' };
      properties.outputPaths = { type: 'array', minItems: 1, maxItems: LINUX_OUTPUT_COUNT,
        items: { type: 'string', description: 'New workspace path.' }, description: 'New private output files, instead of outputPath.' };
      description += 'Write outputPath to /work/output OR outputPaths to /work/outputs/<path> (128 MiB total). ' +
        'Output directories are created for you. All requested files must be new and present on success. ';
    }
    if (this.scope && settings.allowInput) {
      description += 'Workspace jobs load installed npm and pip dependencies. TSX excludes mounts and project data. ' +
        'Other workspace scripts can read user-mounted local directories under $TINYBOT_MOUNTS_DIR when present. ';
      if (this.scope.project && settings.allowOutput) {
        description += 'If enabled for the current project, $TINYBOT_PROJECT_DIR is a writable directory saved after a successful job. ';
      }
    }
    const managed = !!this.scope?.threadId && !!this.approval;
    if (managed) {
      properties.web = { type: 'string', enum: ['local', 'lan', 'status', 'stop'],
        description: 'Start a web app until stopped or the app exits. Use local (works offline) or lan (only when explicitly requested, needs network and confirmation). ' +
          (settings.allowInput ? 'Prefer {"web":"local","script":"app/server.mjs"} for existing projects. ' : '') +
          'Inline programs use language + source. TSX is served automatically. Servers must listen on 0.0.0.0:$PORT. ' +
          'No outputs, mounts, project data, terminal, skills or saved actions. Returns status and URL once listening. ' +
          'Use status or stop alone for this conversation’s server. Stop before other Linux jobs or redeploying.' };
      properties.hostPort = { type: 'integer', minimum: 1024, maximum: 65535, description: 'Web access port, default 8080.' };
      properties.guestPort = { type: 'integer', minimum: 1024, maximum: 65535, description: 'Linux PORT, default 8000.' };
    }
    description += 'One-shot jobs return exitCode, stdout and stderr. Limit ' + settings.timeoutSeconds + ' seconds, 16 KiB per output stream.';
    const tools: ToolDefinition[] = [{ type: 'function', executionMode: 'sequential', function: { name: 'run_linux', description: description,
      parameters: { type: 'object', properties: properties, required: managed || properties.script || this.action ? [] : ['language', 'source'], additionalProperties: false } } }];
    if (managed && settings.allowInput) { tools.push(packageDefinition(settings.allowOutput)); }
    return tools;
  }

  async execute(call: ToolCall, cancellation: Cancellation, context?: ToolInvocationContext): Promise<string> {
    if (context?.workspaceWrite !== undefined) {
      throw new ToolFailure('PERMISSION_DENIED', 'This context restricts workspace writes.', 'check_permissions');
    }
    cancellation.check();
    if (call.function.name === 'linux_packages') {
      if (!this.scope?.threadId || !this.approval) {
        throw new ToolFailure('TOOL_UNAVAILABLE', 'Workspace package management unavailable.', 'check_available_tools');
      }
      return managePackages(this.context, this.scope, this.approval, call.function.arguments, cancellation);
    }
    return this.run(call, cancellation, context?.execution, context?.reportProgress);
  }

  runScript(execution: ToolExecution, cancellation: Cancellation, web?: LinuxWebOptions, path?: string): Promise<string> {
    return this.run(execution.call, cancellation, execution, undefined, web,
      (html: string) => { execution.previewContent = html; }, path);
  }

  private async run(call: ToolCall, cancellation: Cancellation, execution?: ToolExecution,
    reportProgress?: () => void, web?: LinuxWebOptions, preview?: (html: string) => void, path?: string): Promise<string> {
    cancellation.check();
    if (call.function.name !== 'run_linux') {
      throw new ToolFailure('TOOL_UNAVAILABLE', 'Linux runtime cannot execute this tool.', 'check_available_tools');
    }
    const request = parseToolArguments(call.function.arguments) as LinuxRequest;
    if (request?.web !== undefined && !preview && this.scope?.threadId && this.approval) {
      if (!linuxRuntime.toolEnabled) {
        throw new ToolFailure('TOOL_UNAVAILABLE', t('Linux 沙盒不可用或已停用。'), 'check_available_tools');
      }
      return agentWeb(this.context, this.files, this.scope, this.approval, request, call.id, cancellation, () => {
        if (execution) { execution.linuxTranscript = ''; reportProgress?.(); }
      });
    }
    // Reserve inline jobs in submission order before yielding to other callers.
    return withLinuxJob(request, this.files, cancellation,
      (job: LinuxJob) => {
        if (job.entry && job.inputPaths?.includes(job.entry)) { throw new Error(t('入口脚本无需再添加为输入文件。')); }
        if (preview && !web && job.language === 'tsx' && !job.outputPath) { job.preview = preview; }
        return this.runPrepared(job, call.id, cancellation, execution, reportProgress, web);
      }, this.approval, this.skills,
      this.action, call.id, path);
  }

  private async runPrepared(job: LinuxJob, callId: string, cancellation: Cancellation, execution?: ToolExecution,
    reportProgress?: () => void, web?: LinuxWebOptions): Promise<string> {
    job.callId = callId;
    if (!execution) { return JSON.stringify(await linuxRuntime.runTool(this.context, job, this.files, cancellation, this.scope)); }
    // Tool execution starts after approval, including for commands that never print.
    execution.linuxTranscript = '';
    reportProgress?.();
    const decoder = util.TextDecoder.create('utf-8');
    let pending = '';
    let timer = -1;
    const flush = (): void => {
      timer = -1;
      if (pending.length) {
        execution.linuxTranscript = (execution.linuxTranscript || '') + pending;
        pending = '';
        reportProgress?.();
      }
    };
    try {
      const receipt = await linuxRuntime.runTool(this.context, job, this.files, cancellation, this.scope, (frame: Uint8Array) => {
        pending += decoder.decodeToString(frame, { stream: true });
        if (timer === -1) { timer = setTimeout(flush, 120); }
      }, web);
      return JSON.stringify(receipt);
    } finally {
      clearTimeout(timer);
      pending += decoder.decodeToString(new Uint8Array(0));
      flush();
    }
  }
}
