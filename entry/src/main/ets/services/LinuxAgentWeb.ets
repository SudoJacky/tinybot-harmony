import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { t } from '../model/I18n';
import { ToolFailure, ToolResultError } from '../model/ToolFailure';
import { Cancellation, RunCancelledError } from './Cancellation';
import { linuxTransferPaths } from './LinuxJobConfig';
import { ProgramRequest, withLinuxJob } from './LinuxPrograms';
import { LinuxJob, linuxRuntime } from './LinuxRuntime';
import { LinuxWebOptions, webOptions, webUrl } from './LinuxWeb';
import { LinuxWorkspaceScope } from './LinuxWorkspace';
import { requestScript, ToolApproval } from './ToolApproval';
import { StreamingJobWorkspace } from './WorkspaceFiles';

export interface LinuxRequest extends ProgramRequest {
  web?: string;
  hostPort?: number;
  guestPort?: number;
}

// The VM has one exclusive job channel. Keep its lifetime independent of
// the launching model turn only after the guest and host are both listening.
class AgentServer {
  scope: LinuxWorkspaceScope;
  callId: string;
  listeners: Set<(log: string) => void> = new Set<(log: string) => void>();
  signal: Cancellation = new Cancellation();
  finished?: Promise<void>;
  failure?: Error;
  url: string = '';
  log: string = '';
  truncated: boolean = false;

  constructor(scope: LinuxWorkspaceScope, callId: string) { this.scope = scope; this.callId = callId; }

  start(context: common.Context, files: StreamingJobWorkspace, job: LinuxJob, options: LinuxWebOptions,
    parent: Cancellation): Promise<string> {
    parent.check();
    const detach = parent.onCancel(() => this.signal.cancel());
    const decoder = util.TextDecoder.create('utf-8');
    let timer = -1;
    const flush = (): void => {
      timer = -1;
      this.listeners.forEach((listener) => listener(this.log));
    };
    return new Promise<string>((resolve, reject) => {
      job.webReady = (url: string): void => {
        detach();
        this.url = url;
        resolve(this.status());
      };
      this.finished = linuxRuntime.runTool(context, job, files, this.signal, this.scope, (frame: Uint8Array) => {
        const text = this.log + decoder.decodeToString(frame, { stream: true });
        if (text.length > 8192) { this.truncated = true; }
        this.log = text.slice(-8192);
        if (this.listeners.size && timer === -1) { timer = setTimeout(flush, 120); }
      }, options).then(() => {
        this.url = '';
      }, (error: Error) => {
        if (!this.url) { reject(error); }
        if (!(error instanceof RunCancelledError)) { this.failure = error; }
        this.url = '';
      }).finally(() => {
        detach();
        this.finished = undefined;
        if (timer !== -1) { clearTimeout(timer); flush(); }
        this.listeners.clear();
      });
    });
  }

  status(): string {
    const stopping = this.finished && (this.signal.cancelled || linuxRuntime.snapshot().stopping);
    const state = stopping ? 'stopping' : this.url ? 'running' : this.failure ? 'failed' : this.finished ? 'starting' : 'stopped';
    return JSON.stringify({ status: state, url: stopping ? undefined : this.url || undefined, stdout: this.log, truncated: this.truncated,
      error: this.failure instanceof ToolResultError ? this.failure.output : this.failure?.message });
  }
}

let server: AgentServer | undefined;

// Keep live output out of the saved model receipt, which describes the launch only.
export function watchAgentWebLog(threadId: string, workspaceId: string, callId: string,
  update: (log: string) => void): (() => void) | undefined {
  const current = server;
  if (!current || current.callId !== callId || current.scope.threadId !== threadId || current.scope.id !== workspaceId) {
    return undefined;
  }
  update(current.log);
  if (!current.finished) { return undefined; }
  current.listeners.add(update);
  return () => { current.listeners.delete(update); };
}

async function control(scope: LinuxWorkspaceScope, stop: boolean): Promise<string> {
  const current = server;
  const running = linuxRuntime.snapshot().running;
  if (!current || current.scope.threadId !== scope.threadId || current.scope.id !== scope.id ||
    (!current.finished && running?.kind === 'web')) {
    if (running?.kind === 'web' || current?.finished) {
      if (stop) { throw new ToolFailure('PERMISSION_DENIED', 'Only the launching agent conversation can stop this server.', 'check_permissions'); }
      return JSON.stringify({ status: 'busy' });
    }
    return JSON.stringify({ status: 'stopped' });
  }
  if (stop && current.finished) {
    current.signal.cancel();
    await current.finished;
    if (current.failure) { throw current.failure; }
  }
  return current.status();
}

function invalidWeb(): ToolFailure {
  return new ToolFailure('INVALID_ARGUMENTS', 'Use web status or stop alone. For local or lan, supply a workspace program, optional inputs and integer ports.', 'fix_arguments');
}

export async function agentWeb(context: common.Context, files: StreamingJobWorkspace, scope: LinuxWorkspaceScope,
  approval: ToolApproval, request: LinuxRequest, callId: string, signal: Cancellation, onStart: () => void): Promise<string> {
  if (request.web === 'status' || request.web === 'stop') {
    if (Object.keys(request).length !== 1) { throw invalidWeb(); }
    return control(scope, request.web === 'stop');
  }
  const lan = request.web === 'lan';
  if ((!lan && request.web !== 'local') || (request.session !== undefined && request.session !== 'workspace') ||
    Object.keys(request).some((key) => !['web', 'hostPort', 'guestPort', 'session', 'source', 'language', 'script',
      'args', 'inputPath', 'inputPaths', 'projectFiles'].includes(key)) ||
    (request.hostPort !== undefined && !Number.isInteger(request.hostPort)) ||
    (request.guestPort !== undefined && !Number.isInteger(request.guestPort))) { throw invalidWeb(); }
  if (lan && !linuxRuntime.snapshot().settings.allowNetwork) {
    throw new ToolFailure('PERMISSION_DENIED', t('局域网分享需要开启沙盒联网。'), 'check_permissions');
  }
  const inputs = linuxTransferPaths(request.inputPath, request.inputPaths);
  if (inputs.length && !linuxRuntime.snapshot().settings.allowInput) {
    throw new ToolFailure('PERMISSION_DENIED', t('Linux 沙盒未获准从工作区导入文件。'), 'check_permissions');
  }
  const options = await webOptions(String(request.hostPort ?? 8080), String(request.guestPort ?? 8000), lan);
  signal.check();
  const program: ProgramRequest = { language: request.language, source: request.source, script: request.script,
    args: request.args, inputPath: request.inputPath, inputPaths: request.inputPaths, projectFiles: request.projectFiles };
  return withLinuxJob(program, files, signal, async (job: LinuxJob) => {
    if (job.entry && inputs.includes(job.entry)) { throw new Error(t('入口脚本无需再添加为输入文件。')); }
    if (lan) {
      await requestScript(approval, t('允许局域网访问？'), {
        language: job.language, source: job.source,
        notice: webUrl(options) + '\n' + t('同一网络的其他设备可访问此服务。连接未加密，Tinybot 不提供登录保护。仅在可信网络上分享。'),
        parameters: JSON.stringify({ script: request.script, guestPort: options.guestPort, args: job.args,
          inputPath: job.inputPath, inputPaths: job.inputPaths }, null, 2)
      }, signal);
    }
    signal.check();
    if (server?.finished || linuxRuntime.snapshot().running) {
      throw new ToolFailure('BUSY', t('Web 应用需要独占任务通道，请先停止当前任务。'), 'wait_then_check');
    }
    job.callId = callId;
    server = new AgentServer(scope, callId);
    const ready = server.start(context, files, job, options, signal);
    onStart();
    return ready;
  });
}
