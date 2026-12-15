import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { ToolCall, ToolDefinition, ToolExecution, ToolProperty } from '../model/Agent';
import { LinuxActionRunner, LinuxSkillAccess, withLinuxJob } from './LinuxPrograms';
import { ToolApproval } from './ToolApproval';
import { ToolFailure } from '../model/ToolFailure';
import { AgentTools, ToolInvocationContext } from './AgentLoop';
import { Cancellation } from './Cancellation';
import { LinuxJob, linuxRuntime } from './LinuxRuntime';
import { LinuxWebOptions } from './LinuxWeb';
import { LinuxWorkspaceScope } from './LinuxWorkspace';
import { StreamingJobWorkspace } from './WorkspaceFiles';
import { LINUX_FILE_COUNT } from './LinuxJobConfig';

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
      'language': { type: 'string', description: 'Interpreter.', enum: ['shell', 'python'] },
      'source': { type: 'string', description: 'Inline program. Supply with language.' },
      'args': { type: 'object', additionalProperties: true, description: 'Optional JSON object in $TINYBOT_ARGS, up to 16 KiB.' },
      'session': { type: 'string', enum: this.approval ? ['workspace', 'terminal'] : ['workspace'],
        description: 'Default workspace runs an isolated task. Use terminal only when asked to operate the user’s live shell.' }
    };
    if (settings.allowInput || (this.skills && this.approval)) {
      properties.script = { type: 'string', description: 'Instead of language + source, use a .py or .sh path' +
        (settings.allowInput ? ' in the private workspace or a named Skill.' : ' in a named Skill.') };
    }
    if (this.skills && this.approval) {
      properties.skill = { type: 'string', description: 'Enabled Skill name for a scripts/ path. Requires one-time approval.' };
    }
    if (this.action) {
      properties.action = { type: 'string', description: 'Saved Linux tool ID supplied by the user. Only args may accompany it. Requires approval.' };
    }
    const network = (runtime.networkInUse ?? settings.allowNetwork) ? 'Sandbox network access is enabled. ' : 'The sandbox is offline. ';
    let description = 'Run shell or Python in the app’s single ARM64 Alpine Linux. ' + network +
      'Each workspace task starts fresh as an unprivileged user in /work. No variables or current directory carry over. ' +
      'SQLite is installed. Run tinybot-info in shell for packages and versions. ';
    if (this.approval) {
      description += 'Explicit terminal access requires confirmation for each command, shares the interactive shell state and cannot transfer files. ';
    }
    if (settings.allowInput) {
      properties.inputPath = { type: 'string', description: 'Optional private input file.' };
      properties.inputPaths = { type: 'array', minItems: 1, maxItems: LINUX_FILE_COUNT,
        items: { type: 'string', description: 'Relative workspace path.' }, description: 'Private input files, instead of inputPath.' };
      description += 'Read inputPath at /work/input OR inputPaths at /work/inputs/<path> (128 MiB total). ';
    }
    if (settings.allowOutput) {
      properties.outputPath = { type: 'string', description: 'Optional new output file.' };
      properties.outputPaths = { type: 'array', minItems: 1, maxItems: LINUX_FILE_COUNT,
        items: { type: 'string', description: 'New workspace path.' }, description: 'New private output files, instead of outputPath.' };
      description += 'Write outputPath to /work/output OR outputPaths to /work/outputs/<path> (128 MiB total). ' +
        'Output directories are created for you. All requested files must be new and present on success. ';
    }
    if (this.scope && settings.allowInput) {
      description += 'User-mounted local directories are available read-only under $TINYBOT_MOUNTS_DIR when present. ';
      if (this.scope.project && settings.allowOutput) {
        description += 'If enabled for the current project, $TINYBOT_PROJECT_DIR is a writable directory saved after a successful job. ';
      }
    }
    description += 'Returns exitCode, stdout and stderr. Limit ' + settings.timeoutSeconds + ' seconds, 16 KiB per output stream.';
    return [{ type: 'function', executionMode: 'sequential', function: { name: 'run_linux', description: description,
      parameters: { type: 'object', properties: properties, required: properties.script || this.action ? [] : ['language', 'source'], additionalProperties: false } } }];
  }

  async execute(call: ToolCall, cancellation: Cancellation, context?: ToolInvocationContext): Promise<string> {
    if (context?.workspaceWrite !== undefined) {
      throw new ToolFailure('PERMISSION_DENIED', 'This context restricts workspace writes.', 'check_permissions');
    }
    return this.run(call, cancellation, context?.execution, context?.reportProgress);
  }

  runScript(execution: ToolExecution, cancellation: Cancellation, web?: LinuxWebOptions): Promise<string> {
    return this.run(execution.call, cancellation, execution, undefined, web);
  }

  private async run(call: ToolCall, cancellation: Cancellation, execution?: ToolExecution,
    reportProgress?: () => void, web?: LinuxWebOptions): Promise<string> {
    cancellation.check();
    if (call.function.name !== 'run_linux') {
      throw new ToolFailure('TOOL_UNAVAILABLE', 'Linux runtime cannot execute this tool.', 'check_available_tools');
    }
    // Reserve inline jobs in submission order before yielding to other callers.
    return withLinuxJob(call.function.arguments, this.files, cancellation,
      (job: LinuxJob) => this.runPrepared(job, call.id, cancellation, execution, reportProgress, web), this.approval, this.skills,
      this.action, call.id);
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
