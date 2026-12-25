import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { deviceInfo } from '@kit.BasicServicesKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import native from 'libtinybot_sandbox.so';
import { LogFields } from '../model/DiagnosticLog';
import { Diagnostics } from '../model/Diagnostics';
import { t } from '../model/I18n';
import { DEFAULT_LINUX_MIRROR, LINUX_MIRRORS, LinuxMirror } from '../model/LinuxMirrors';
import { checkPackages, LinuxPackages, LinuxPackageSnapshot, packageNeedsNetwork, packagePlan } from '../model/LinuxPackages';
import { ToolFailure, ToolResultError } from '../model/ToolFailure';
import { Cancellation, RunCancelledError } from './Cancellation';
import { withCleanup } from './ResourceCleanup';
import { useFile } from './StorageAccess';
import { inflateBytes } from './Inflate';
import { LinuxControl } from './LinuxControl';
import { linuxImageSize, prepareLinuxImages } from './LinuxAssets';
import { createLinuxDisks, LINUX_TREE_OFFSET, readLinuxBytes, resetLinuxDisk, writeLinuxBytes } from './LinuxExchange';
import { LinuxWebOptions, validateWebOptions, verifyWebAddress, WEB_LOOPBACK, webUrl } from './LinuxWeb';
import { LinuxSerial, LinuxSerialEvents, WebLaunch } from './LinuxSerial';
import { LinuxWorkspace, LinuxWorkspaceScope } from './LinuxWorkspace';
import { StreamingJobWorkspace } from './WorkspaceFiles';
import { LinuxFile, LinuxFileOptions, LinuxTransfer } from './LinuxTransfer';
import { LinuxQueue, LinuxTask, LinuxTaskKind } from './LinuxQueue';

const SETTINGS_KEY: string = 'settings';
const PREWARM_KEY: string = 'prewarmInProgress';
const EMBEDDED_CACHE: string = '/tinybot-linux-embedded-v3';
export const LINUX_TIMEOUTS: number[] = [30, 60, 120, 300];
// npm and pip can run sequentially on one emulated CPU. Only a user-approved
// install gets this budget. Ordinary jobs still use the configured limit.
const PACKAGE_TIMEOUT_SECONDS: number = 1200;
export const LINUX_MEMORY: number[] = [192, 256, 384];
export const MIN_LINUX_MEMORY: number = 192;

export function linuxMemoryError(memory: number, limit: number): string {
  return Number.isSafeInteger(memory) && memory >= MIN_LINUX_MEMORY && memory <= limit ? '' :
    t('请输入 {0} 到 {1} MiB 之间的整数。', [MIN_LINUX_MEMORY, limit]);
}
type LinuxStartup = 'on-demand' | 'prewarm';

export interface LinuxRuntimeSettings {
  readonly enabled: boolean;
  readonly allowInput: boolean;
  readonly allowOutput: boolean;
  readonly allowNetwork: boolean;
  readonly packageMirror: LinuxMirror;
  readonly timeoutSeconds: number;
  readonly startup: LinuxStartup;
  readonly memoryMiB: number;
}

export interface LinuxRuntimeSettingsUpdate {
  enabled?: boolean;
  allowInput?: boolean;
  allowOutput?: boolean;
  allowNetwork?: boolean;
  packageMirror?: LinuxMirror;
  timeoutSeconds?: number;
  startup?: LinuxStartup;
  memoryMiB?: number;
}

export interface LinuxJob extends LinuxFileOptions {
  projectFiles?: boolean;
  callId?: string;
  session?: string;
  language: string;
  source: string;
  args?: Object;
  entry?: string;
  verify?: () => void | Promise<void>;
  webReady?: (url: string) => void;
  // Set only by the manual editor. HTML is never included in a tool receipt.
  preview?: (html: string) => void;
  mcp?: LinuxMcpTask;
}

export interface StdioResponse { result?: Object; error?: string; code?: number; }
interface LinuxMcpTask { id: string; scope: string; response?: StdioResponse; }
interface McpShutdown { mcpClose: string; }
interface McpReceipt { mcp?: StdioResponse; error?: string; closed?: boolean; }

interface ProjectSnapshot { stamp: string; key: string; }
interface PackageInstall {
  plan: LinuxPackages;
  previous: string;
  reuse?: LinuxPackageSnapshot;
  starter?: ArrayBuffer;
}
interface GuestRequest {
  mcpId?: string;
  mcpScope?: string;
  projectFiles?: boolean;
  language: string; source: string; args?: Object; entry?: string; webPort?: number; inputs?: LinuxFile[]; outputs?: string[];
  inputBytes?: number; inputCount?: number;
  projectBytes?: number; projectKey?: string; mountBytes?: number;
  packageBytes?: number; packageKey?: string;
}
interface GuestResponse {
  exitCode: number; stdout: string; stderr: string; truncated: boolean; error?: string; sizes?: number[];
  projectBytes?: number; projectUnchanged?: boolean;
  guestSetupMs?: number; guestRunMs?: number; guestCollectMs?: number; scratchDisk?: boolean;
}
export interface LinuxReceipt { exitCode: number; stdout: string; stderr: string; truncated: boolean; outputPath?: string; bytes?: number; outputs?: LinuxFile[]; }
type LinuxJobKind = 'tool' | 'warm-up';
type LinuxJobOutcome = 'complete' | 'failed' | 'cancelled';

export interface LinuxJobStatus {
  task?: LinuxTask;
  kind: LinuxJobKind;
  outcome: LinuxJobOutcome;
  elapsedMs: number;
  startedAt: number;
  error: string;
}

export interface LinuxRuntimeSnapshot {
  available: boolean;
  ready: boolean;
  saving: boolean;
  separateProcess: boolean;
  active?: LinuxJobKind;
  starting: boolean;
  running?: LinuxTask;
  queued: LinuxTask[];
  stopping: boolean;
  terminalInUse: boolean;
  webAddress: string;
  fault: string;
  settingsError: string;
  prewarmPaused: boolean;
  history: LinuxJobStatus[];
  assetsReady: boolean;
  memoryInUse?: number;
  networkInUse?: boolean;
  memoryLimit: number;
  settings: LinuxRuntimeSettings;
}

class LinuxRuntime {
  private settings: LinuxRuntimeSettings = {
    enabled: true, allowInput: true, allowOutput: true, allowNetwork: true, packageMirror: DEFAULT_LINUX_MIRROR,
    timeoutSeconds: 120, startup: 'on-demand', memoryMiB: 192
  };
  private store?: preferences.Preferences;
  private prewarmPaused: boolean = false;
  private saving: boolean = false;
  private settingsError: string = '';
  private nextTaskId: number = 0;
  private queue: LinuxQueue = new LinuxQueue(() => this.publish());
  private history: LinuxJobStatus[] = [];
  private assetsReady: boolean = false;
  private memoryInUse?: number;
  private networkInUse?: boolean;
  private memoryLimit: number = 0;
  private diskBytes: number = 0;
  private projectCache?: ProjectSnapshot;
  private packageCache: string = '';
  private pendingMcp: Set<LinuxMcpTask> = new Set();
  private mcpSessions: Set<string> = new Set();
  private retiringMcp: Set<string> = new Set();
  private boot?: Promise<void>;
  private starting: boolean = false;
  private webAddress: string = '';
  private terminalInUse: boolean = false;
  private fault: string = '';
  private startupResult?: (error?: Error) => void;
  private terminals: Set<LinuxSerialEvents> = new Set<LinuxSerialEvents>();
  private transcript?: Uint8Array;
  private transcriptEnd: number = 0;
  private transcriptBytes: number = 0;
  private listeners: Set<() => void> = new Set<() => void>();
  private control: LinuxControl = new LinuxControl((error) => this.fail(error));
  private serial: LinuxSerial = new LinuxSerial({
    ready: () => this.startupResult?.(),
    output: (bytes) => this.recordOutput(bytes),
    failed: (error) => this.fail(error)
  });

  get available(): boolean { return typeof native.startLinuxChild === 'function'; }
  get toolEnabled(): boolean {
    return this.available && this.store !== undefined && this.settings.enabled && !this.fault;
  }

  private get separateProcess(): boolean { return deviceInfo.deviceType === 'tablet' || deviceInfo.deviceType === '2in1'; }

  initialize(context: common.Context): void {
    if (!this.available || this.store) { return; }
    try {
      const store = preferences.getPreferencesSync(context, { name: 'tinybot-linux-runtime' });
      const value = store.getSync(SETTINGS_KEY, JSON.stringify(this.settings));
      if (typeof value !== 'string') { throw new Error(t('Linux 沙盒配置无效。')); }
      const saved = JSON.parse(value) as LinuxRuntimeSettings;
      if (!saved) { throw new Error(t('Linux 沙盒配置无效。')); }
      const settings: LinuxRuntimeSettings = {
        enabled: saved.enabled, allowInput: saved.allowInput, allowOutput: saved.allowOutput,
        allowNetwork: saved.allowNetwork === undefined ? this.settings.allowNetwork : saved.allowNetwork,
        packageMirror: saved.packageMirror === undefined ? DEFAULT_LINUX_MIRROR : saved.packageMirror,
        timeoutSeconds: saved.timeoutSeconds, startup: saved.startup ?? 'on-demand', memoryMiB: saved.memoryMiB ?? 192
      };
      this.validate(settings);
      this.memoryLimit = native.linuxMemoryLimit();
      this.prewarmPaused = store.getSync(PREWARM_KEY, false) === true;
      this.settings = settings;
      this.store = store;
      this.settingsError = '';
    } catch (error) {
      const failure = error as Error;
      this.settingsError = failure.message;
      Diagnostics.log('warn', 'linux-runtime', 'settings_load_failed', {}, failure);
    }
  }

  snapshot(): LinuxRuntimeSnapshot {
    return { available: this.available, ready: this.store !== undefined, saving: this.saving, separateProcess: this.separateProcess,
      running: this.queue.running, queued: this.queue.queued, terminalInUse: this.terminalInUse, webAddress: this.webAddress,
      active: this.queue.running ? 'tool' : this.starting ? 'warm-up' : undefined, starting: this.starting,
      stopping: this.queue.stopping, fault: this.fault, settingsError: this.settingsError, prewarmPaused: this.prewarmPaused,
      history: this.history, assetsReady: this.assetsReady, memoryInUse: this.memoryInUse, networkInUse: this.networkInUse,
      memoryLimit: this.memoryLimit, settings: this.settings };
  }

  subscribe(listener: () => void): () => void {
    this.listeners.add(listener);
    return () => { this.listeners.delete(listener); };
  }

  private publish(): void { this.listeners.forEach((listener) => listener()); }

  private validate(settings: LinuxRuntimeSettings): void {
    if (!settings || typeof settings.enabled !== 'boolean' || typeof settings.allowInput !== 'boolean' ||
      typeof settings.allowOutput !== 'boolean' || typeof settings.allowNetwork !== 'boolean' ||
      !LINUX_MIRRORS.includes(settings.packageMirror) || !LINUX_TIMEOUTS.includes(settings.timeoutSeconds) ||
      !Number.isSafeInteger(settings.memoryMiB) || settings.memoryMiB < MIN_LINUX_MEMORY ||
      (settings.startup !== 'on-demand' && settings.startup !== 'prewarm')) {
      throw new Error(t('Linux 沙盒配置无效。'));
    }
  }

  private validateMemory(memory: number): void {
    const error = linuxMemoryError(memory, this.memoryLimit);
    if (error) { throw new Error(error); }
  }

  async save(update: LinuxRuntimeSettingsUpdate): Promise<void> {
    const store = this.store;
    if (!store) { throw new Error(t('无法读取 Linux 沙盒配置。')); }
    const settings: LinuxRuntimeSettings = {
      enabled: update.enabled ?? this.settings.enabled,
      allowInput: update.allowInput ?? this.settings.allowInput,
      allowOutput: update.allowOutput ?? this.settings.allowOutput,
      allowNetwork: update.allowNetwork ?? this.settings.allowNetwork,
      packageMirror: update.packageMirror ?? this.settings.packageMirror,
      timeoutSeconds: update.timeoutSeconds ?? this.settings.timeoutSeconds,
      startup: update.startup ?? this.settings.startup,
      memoryMiB: update.memoryMiB ?? this.settings.memoryMiB
    };
    if (update.memoryMiB !== undefined) { this.validateMemory(update.memoryMiB); }
    this.validate(settings);
    await this.editWorkspace(async () => {
      const changePower = settings.enabled !== this.settings.enabled && this.memoryInUse !== undefined && !this.fault;
      const changeNetwork = this.networkInUse !== undefined && settings.allowNetwork !== this.networkInUse && !this.fault;
      // A paused guest cannot reply. Synchronize on resume, including
      // selections made while Linux was disabled.
      const changeMirror = settings.enabled && this.memoryInUse !== undefined && !this.fault &&
        (changePower || settings.packageMirror !== this.settings.packageMirror);
      let mirrorAttempted = false;
      let linkChanged = false;
      let powerChanged = false;
      try {
        if (this.mcpSessions.size && (!settings.enabled || changeNetwork || settings.allowInput !== this.settings.allowInput)) {
          await this.shutdownMcp('');
        }
        if (changeNetwork) { await this.control.setNetwork(settings.allowNetwork); linkChanged = true; }
        if (changePower) { await this.control.setRunning(settings.enabled); powerChanged = true; }
        if (changeMirror) {
          // If a reply is lost, the guest may already have switched.
          mirrorAttempted = true;
          await this.serial.setPackageMirror(settings.packageMirror);
        }
        store.putSync(SETTINGS_KEY, JSON.stringify(settings));
        if (settings.startup === 'on-demand' && this.prewarmPaused) { store.putSync(PREWARM_KEY, false); }
        await store.flush();
      }
      catch (error) {
        try {
          store.putSync(SETTINGS_KEY, JSON.stringify(this.settings));
          store.putSync(PREWARM_KEY, this.prewarmPaused);
        }
        finally {
          try {
            if (mirrorAttempted) { await this.serial.setPackageMirror(this.settings.packageMirror); }
          } catch (failure) {
            this.fail(failure as Error);
            throw failure as Error;
          } finally {
            try { if (powerChanged) { await this.control.setRunning(this.settings.enabled); } }
            finally { if (linkChanged) { await this.control.setNetwork(this.networkInUse === true); } }
          }
        }
        throw error as Error;
      }
      this.settings = settings;
      if (settings.startup === 'on-demand') { this.prewarmPaused = false; }
      if (linkChanged) {
        this.networkInUse = settings.allowNetwork;
        Diagnostics.log('info', 'linux-runtime', 'network_changed', { networkEnabled: settings.allowNetwork });
      }
      if (!settings.enabled) { this.terminals.forEach((view) => view.failed(new Error(t('已停用')))); }
    });
  }

  async editWorkspace(change: () => Promise<void>): Promise<void> {
    if (this.starting || this.queue.running || this.saving) { throw new Error(t('请等待当前沙盒操作结束。')); }
    this.saving = true;
    this.projectCache = undefined;
    try { this.publish(); await change(); }
    catch (error) {
      Diagnostics.log('warn', 'linux-runtime', 'settings_save_failed', {}, error as Error);
      throw error as Error;
    } finally {
      this.saving = false;
      this.scheduleMcpShutdown();
      this.publish();
    }
  }

  stop(taskId?: number): void { this.queue.stop(taskId); }

  async prewarmOnStartup(context: common.Context): Promise<void> {
    if (!this.toolEnabled || this.settings.startup !== 'prewarm') { return; }
    if (this.prewarmPaused) {
      Diagnostics.log('warn', 'linux-runtime', 'prewarm_skipped', { networkEnabled: this.settings.allowNetwork });
      return;
    }
    await this.warmUp(context);
  }

  // The embedded engine may terminate the process before ArkTS can catch an error.
  // Persist the guard before crossing that boundary, and disarm only after guest readiness.
  private async markPrewarm(pending: boolean): Promise<void> {
    const store = this.store;
    if (!store) { throw new Error(t('无法读取 Linux 沙盒配置。')); }
    store.putSync(PREWARM_KEY, pending);
    await store.flush();
  }

  warmUp(context: common.Context, waiting?: Cancellation): Promise<void> {
    waiting?.check();
    if (!this.toolEnabled || this.saving) {
      return Promise.reject(new ToolFailure('TOOL_UNAVAILABLE', this.fault || t('Linux 沙盒不可用或已停用。'), 'inspect_error'));
    }
    if (!this.boot) {
      // Publish only after the shared promise is installed: a subscriber can attach synchronously.
      this.starting = true;
      this.boot = Promise.resolve().then(() => this.bootGuest(context)).catch((error: Error) => {
        if (!this.fault) { this.boot = undefined; }
        throw error;
      });
    }
    const boot = this.boot;
    if (!waiting || !this.starting) { return boot; }
    // Detach this caller immediately. The same boot continues for the next tool or terminal.
    return new Promise<void>((resolve, reject) => {
      const detach = waiting.onCancel(() => reject(new RunCancelledError()));
      boot.then(() => { detach(); resolve(); }, (error: Error) => { detach(); reject(error); });
    });
  }

  private fail(error: Error): void {
    if (this.fault) { return; }
    this.fault = error.message || String(error);
    this.startupResult?.(error);
    this.serial.fail(error);
    this.terminals.forEach((view) => view.failed(error));
    Diagnostics.log('warn', 'linux-runtime', 'guest_failed', {}, error);
    this.publish();
  }

  private async bootGuest(context: common.Context): Promise<void> {
    const started = Date.now();
    const dir = context.cacheDir + EMBEDDED_CACHE;
    const memory = this.settings.memoryMiB;
    const network = this.settings.allowNetwork;
    let childId: string = '';
    let timer: number = -1;
    let engineStarted = false;
    let failure = '';
    try {
      this.publish();
      this.validateMemory(memory);
      const startup = new Cancellation();
      const copied = await prepareLinuxImages(context, startup);
      this.assetsReady = true;
      Diagnostics.log('info', 'linux-runtime', 'images_ready', { bytes: copied, elapsedMs: Date.now() - started });
      this.publish();
      if (await fs.access(dir)) { await fs.rmdir(dir); }
      await fs.mkdir(dir);
      this.diskBytes = native.linuxStorageBytes(context.cacheDir);
      this.projectCache = undefined;
      this.packageCache = '';
      await createLinuxDisks(dir, this.diskBytes, this.settings.startup === 'prewarm');
      const guard = !this.separateProcess && this.settings.startup === 'prewarm';
      if (guard) { await this.markPrewarm(true); }
      Diagnostics.log('info', 'linux-runtime', 'engine_starting', { isolated: this.separateProcess, networkEnabled: network });
      engineStarted = true;
      if (this.separateProcess) {
        childId = util.generateRandomUUID();
        native.startLinuxChild(childId, dir, memory, network).then((detail: string) => {
          this.fail(new Error('Linux child exited' + (detail ? ': ' + detail.trim().slice(-1000) : '')));
        }, (error: Error) => this.fail(error));
      } else { native.startEmbeddedLinux(dir, memory, network); }
      await this.control.connect(dir);
      // -S keeps every vCPU paused. A failed disconnect must never fall
      // through to cont, even on the first offline launch or prewarm.
      if (!network) { await this.control.setNetwork(false); }
      Diagnostics.log('info', 'linux-runtime', 'control_ready', { elapsedMs: Date.now() - started });
      await this.serial.connect(dir + '/tty', startup, () => !!this.fault);
      Diagnostics.log('info', 'linux-runtime', 'serial_connected', { elapsedMs: Date.now() - started });
      const ready = new Promise<void>((resolve, reject) => {
        this.startupResult = (error?: Error): void => { if (error) { reject(error); } else { resolve(); } };
        timer = setTimeout(() => reject(new Error(t('Linux 控制台启动超时。'))), 45000);
      });
      await Promise.all([ready, this.control.setRunning(true)]);
      if (this.fault) { throw new Error(this.fault); }
      if (this.settings.packageMirror !== DEFAULT_LINUX_MIRROR) {
        await this.serial.setPackageMirror(this.settings.packageMirror);
      }
      if (guard || this.prewarmPaused) {
        await this.markPrewarm(false);
        this.prewarmPaused = false;
      }
      this.memoryInUse = memory;
      this.networkInUse = network;
      Diagnostics.log('info', 'linux-runtime', 'guest_ready', { elapsedMs: Date.now() - started, networkEnabled: network });
    } catch (error) {
      failure = (error as Error).message || String(error);
      if (engineStarted) {
        this.fail(error as Error);
        if (childId) { native.cancelLinux(childId); }
        await this.serial.close();
      } else {
        Diagnostics.log('warn', 'linux-runtime', 'prepare_failed', {}, error as Error);
      }
      throw error as Error;
    } finally {
      clearTimeout(timer);
      this.startupResult = undefined;
      this.starting = false;
      const status: LinuxJobStatus = { kind: 'warm-up', startedAt: started, elapsedMs: Date.now() - started,
        outcome: failure ? 'failed' : 'complete', error: failure };
      this.history = [status].concat(this.history.slice(0, 11));
      this.publish();
    }
  }

  private recordOutput(bytes: Uint8Array): void {
    const buffer = this.transcript ?? (this.transcript = new Uint8Array(256 * 1024));
    const tail = bytes.subarray(Math.max(0, bytes.length - buffer.length));
    const first = Math.min(tail.length, buffer.length - this.transcriptEnd);
    buffer.set(tail.subarray(0, first), this.transcriptEnd);
    buffer.set(tail.subarray(first), 0);
    this.transcriptEnd = (this.transcriptEnd + tail.length) % buffer.length;
    this.transcriptBytes = Math.min(buffer.length, this.transcriptBytes + tail.length);
    this.terminals.forEach((view) => view.output(bytes));
  }

  async runConsole(context: common.Context, events: LinuxSerialEvents, signal: Cancellation): Promise<void> {
    signal.check();
    await this.warmUp(context, signal);
    signal.check();
    this.terminals.add(events);
    try {
      events.ready();
      const buffer = this.transcript;
      if (buffer && this.transcriptBytes) {
        const start = (this.transcriptEnd + buffer.length - this.transcriptBytes) % buffer.length;
        const first = Math.min(this.transcriptBytes, buffer.length - start);
        // The view may render asynchronously. Copy before live output reuses the ring.
        events.output(buffer.slice(start, start + first), true);
        if (first < this.transcriptBytes) { events.output(buffer.slice(0, this.transcriptEnd), true); }
      }
      await new Promise<void>((resolve) => signal.onCancel(resolve));
    } finally { this.terminals.delete(events); }
  }

  input(text: string): Promise<void> {
    // ash can request the cursor position before the task completion frame.
    // Only that protocol reply and Ctrl+C may pass the handoff lock.
    if (this.terminalInUse && !/^\x1b\[\d{1,3};\d{1,3}R$/.test(text)) {
      if (text === '\x03') { this.stop(); return Promise.resolve(); }
      return Promise.reject(new ToolFailure('BUSY', t('助手正在执行命令'), 'wait_then_check'));
    }
    return this.settings.enabled ? this.serial.input(text) : Promise.resolve();
  }
  resize(columns: number, rows: number): Promise<void> { return this.serial.resize(columns, rows); }

  async imageSize(context: common.Context): Promise<number> {
    return linuxImageSize(context);
  }

  async runTool(context: common.Context, job: LinuxJob, files: StreamingJobWorkspace, parent: Cancellation,
    scope?: LinuxWorkspaceScope, output?: (frame: Uint8Array) => void, web?: LinuxWebOptions): Promise<LinuxReceipt> {
    const transfer = new LinuxTransfer(job);
    if (web) {
      validateWebOptions(web);
      if (job.session === 'terminal' || transfer.outputs.length) { throw new Error(t('Web 应用仅支持独立脚本和输入文件。')); }
      if (web.address !== WEB_LOOPBACK && !this.settings.allowNetwork) {
        throw new Error(t('局域网分享需要开启沙盒联网。'));
      }
    }
    return this.withRuntime<LinuxReceipt>(parent, job, scope, async (signal) => {
      if (job.session === 'terminal' && (transfer.inputs.length || transfer.outputs.length)) {
        throw new ToolFailure('INVALID_ARGUMENTS', 'File transfers require a workspace task.', 'use_workspace');
      }
      if (transfer.inputs.length && (!this.settings.allowInput || !files)) {
        throw new ToolFailure('PERMISSION_DENIED', t('Linux 沙盒未获准从工作区导入文件。'), 'check_permissions');
      }
      if (transfer.outputs.length && (!this.settings.allowOutput || !files)) {
        throw new ToolFailure('PERMISSION_DENIED', t('Linux 沙盒未获准向工作区导出文件。'), 'check_permissions');
      }
      if (web) { return this.serve(context, job, signal, transfer, files, output, web, scope); }
      return this.execute(context, job, signal, transfer, files, scope, output);
    }, web ? 'web' : job.session === 'terminal' ? 'terminal' : 'script');
  }

  private async serve(context: common.Context, job: LinuxJob, signal: Cancellation, transfer: LinuxTransfer,
    files: StreamingJobWorkspace, output: ((frame: Uint8Array) => void) | undefined, options: LinuxWebOptions,
    scope?: LinuxWorkspaceScope): Promise<LinuxReceipt> {
    let attempted = false;
    let closed = false;
    let timer = -1;
    const launch: WebLaunch = { port: options.guestPort, listen: async (stop: (error: Error) => void) => {
      await verifyWebAddress(options);
      signal.check();
      attempted = true;
      await this.control.setForward(options, true);
      signal.check();
      this.webAddress = webUrl(options);
      job.webReady?.(this.webAddress);
      this.publish();
      Diagnostics.log('info', 'linux-runtime', 'web_started', {});
      if (options.address !== WEB_LOOPBACK) {
        const check = (): void => {
          verifyWebAddress(options).then(() => {
            if (!closed) { timer = setTimeout(check, 3000); }
          }, (error: Error) => { if (!closed) { stop(error); } });
        };
        timer = setTimeout(check, 3000);
      }
    } };
    try {
      // No implicit project directory, mounted folders or output publication for servers.
      const receipt = await this.execute(context, job, signal, transfer, files, scope, output, launch);
      if (!this.webAddress) { throw new Error(t('脚本已退出，未检测到 Web 服务。')); }
      return receipt;
    } finally {
      closed = true;
      clearTimeout(timer);
      if (attempted) {
        try {
          await this.control.setForward(options, false);
          this.webAddress = '';
          Diagnostics.log('info', 'linux-runtime', 'web_stopped', {});
        } catch (error) {
          // Do not let a later job inherit a listener whose removal was not acknowledged.
          const failure = new Error(t('无法确认端口已关闭，请完全退出应用。') + ' ' + (error as Error).message);
          this.fail(failure);
          throw failure;
        }
      }
    }
  }

  private async reactStarter(context: common.Context): Promise<ArrayBuffer> {
    const bytes = await context.resourceManager.getRawFileContent('linux/react-starter.tar.gz');
    if (bytes.length < 18) { throw new Error(t('依赖包不完整，请重新安装。')); }
    const size = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength).getUint32(bytes.length - 4, true);
    if (!size || size > 16 * 1024 * 1024) { throw new Error(t('依赖包超出可用空间。')); }
    return inflateBytes(bytes.slice().buffer as ArrayBuffer, size, 'gzip');
  }

  // The native editor and approved agent requests share this installer.
  // Only the caller's trusted workspace scope selects the package store.
  async installPackages(context: common.Context, scope: LinuxWorkspaceScope, packages: LinuxPackages, previous: string,
    parent: Cancellation, output?: (frame: Uint8Array) => void): Promise<void> {
    checkPackages(packages);
    const plan: LinuxPackages = { npm: packages.npm.slice(), pip: packages.pip.slice() };
    const job: LinuxJob = { language: 'shell', source: 'exec /usr/bin/tinybot-pack', args: plan, outputPath: 'packages.tar' };
    await this.withRuntime<void>(parent, job, scope, async (signal) => {
      if (!this.settings.allowInput || !this.settings.allowOutput) { throw new Error(t('安装依赖需要工作区导入和导出权限。')); }
      const workspace = new LinuxWorkspace(context, scope);
      const installed = await workspace.packages();
      if ((installed?.key ?? '') !== previous) { throw new Error(t('依赖已更改，请重试。')); }
      const update = packagePlan(plan, installed);
      if (packageNeedsNetwork(update) && !this.settings.allowNetwork) { throw new Error(t('请先在沙盒管理中允许联网。')); }
      const starter = update.npmMode === 'bundled' ? await this.reactStarter(context) : undefined;
      signal.check();
      if (starter && !plan.pip.length) {
        // This signed resource is already the exact archive the guest mounts.
        // Publish it through the same atomic snapshot check without booting a VM.
        await workspace.saveStarter(starter, plan, previous, signal);
        return;
      }
      job.args = update;
      const reuse = update.keep || update.pipMode || update.npmMode === 'update' || update.npmMode === 'prune';
      await this.execute(context, job, signal, new LinuxTransfer(job), undefined, scope, output, undefined,
        { plan: plan, previous: previous, reuse: reuse ? installed : undefined, starter: starter });
    }, 'packages');
  }

  // A saved action has no implicit file authority, even inside a project.
  async runAction(context: common.Context, job: LinuxJob, parent: Cancellation, scope: LinuxWorkspaceScope): Promise<LinuxReceipt> {
    return this.withRuntime<LinuxReceipt>(parent, job, scope, (signal) =>
      this.execute(context, job, signal, new LinuxTransfer({})), 'action');
  }

  // Only the active request occupies the job channel. The guest keeps the
  // initialized process in its own PID and mount namespaces between requests.
  async runMcp(context: common.Context, args: Object, parent: Cancellation, scope: LinuxWorkspaceScope,
    id: string, revision: string): Promise<StdioResponse> {
    if (new util.TextEncoder().encodeInto(JSON.stringify(args)).byteLength > 16384) {
      throw new ToolFailure('LIMIT_EXCEEDED', t('STDIO 启动配置和工具参数合计超过 16 KiB。'), 'reduce_input');
    }
    const task: LinuxMcpTask = { id: id, scope: JSON.stringify([scope.id, scope.threadId, revision]) };
    const job: LinuxJob = { language: 'python', source: '', args: args, mcp: task };
    this.pendingMcp.add(task);
    try {
      return await this.withRuntime<StdioResponse>(parent, job, scope, async (signal) => {
        if (!this.pendingMcp.has(task)) { throw new RunCancelledError(); }
        await this.execute(context, job, signal, new LinuxTransfer({}), undefined, scope);
        if (!task.response) { throw new ToolFailure('INVALID_RESPONSE', t('未收到完整的 STDIO 响应。'), 'inspect_service'); }
        return task.response;
      }, 'action');
    } finally { this.pendingMcp.delete(task); }
  }

  private async shutdownMcp(id: string): Promise<void> {
    const command: McpShutdown = { mcpClose: id };
    const reply = JSON.parse(await this.serial.runJob(new Cancellation(), 15, false, JSON.stringify(command))) as McpReceipt;
    if (!reply.closed) { throw new Error(reply.error || t('未收到完整的 STDIO 响应。')); }
    if (id) { this.mcpSessions.delete(id); }
    else { this.mcpSessions.clear(); this.retiringMcp.clear(); }
  }

  closeMcp(id: string): void {
    // Revoke queued and preparing requests even if no process has started yet.
    for (const task of this.pendingMcp) {
      if (task.id === id) { this.pendingMcp.delete(task); }
    }
    if (!this.mcpSessions.has(id)) { return; }
    this.retiringMcp.add(id);
    this.scheduleMcpShutdown();
  }

  private scheduleMcpShutdown(): void {
    if (this.retiringMcp.size && !this.queue.running && !this.saving) {
      const task: LinuxTask = { id: ++this.nextTaskId, threadId: '', workspaceId: '', callId: '',
        language: 'python', kind: 'action', queuedAt: Date.now() };
      this.queue.run<void>(task, new Cancellation(), () => this.flushMcp()).catch((error: Error) => this.fail(error));
    }
  }

  private async flushMcp(): Promise<void> {
    for (const id of this.retiringMcp) {
      await this.shutdownMcp(id);
      this.retiringMcp.delete(id);
    }
  }

  // Exercise the same serial channel as AI tasks without opening a user's workspace or shell.
  async selfTest(context: common.Context): Promise<number> {
    const job: LinuxJob = { language: 'python', source:
      'import os, sqlite3\nassert os.getuid() != 0 and os.getcwd() == "/work"\n' +
      'print(sqlite3.connect(":memory:").execute("select 6 * 7").fetchone()[0])' };
    return this.withRuntime<number>(new Cancellation(), job, undefined, async (signal) => {
      await this.warmUp(context, signal);
      const start = Date.now();
      const receipt = await this.execute(context, job, signal, new LinuxTransfer(job));
      if (receipt.stdout.trim() !== '42') { throw new Error(t('Linux 自检结果异常。')); }
      const elapsed = Date.now() - start;
      Diagnostics.log('info', 'linux-runtime', 'self_test_passed', { elapsedMs: elapsed, isolated: this.separateProcess });
      return elapsed;
    }, 'self-test');
  }

  private async withRuntime<T>(parent: Cancellation, job: LinuxJob, scope: LinuxWorkspaceScope | undefined,
    operation: (signal: Cancellation) => Promise<T>, kind: LinuxTaskKind): Promise<T> {
    parent.check();
    if (!this.available || !this.store || !this.settings.enabled) {
      throw new ToolFailure('TOOL_UNAVAILABLE', t('Linux 沙盒不可用或已停用。'), 'check_available_tools');
    }
    if (this.fault) { throw new ToolFailure('EXECUTION_FAILED', this.fault, 'inspect_error'); }
    if (this.saving) { throw new ToolFailure('BUSY', t('请等待当前沙盒操作结束。'), 'wait_then_check'); }
    this.validateMemory(this.memoryInUse ?? this.settings.memoryMiB);
    const task: LinuxTask = { id: ++this.nextTaskId, threadId: scope?.threadId ?? scope?.id ?? '', callId: job.callId ?? '',
      workspaceId: scope?.id ?? '', language: job.language, kind: kind, queuedAt: Date.now() };
    return this.queue.run<T>(task, parent, (signal) => this.runActive<T>(task, signal, operation));
  }

  private async runActive<T>(task: LinuxTask, signal: Cancellation,
    operation: (signal: Cancellation) => Promise<T>): Promise<T> {
    const started = Date.now();
    const metrics: LogFields = { queueMs: started - task.queuedAt, isolated: this.separateProcess };
    task.metrics = metrics;
    let outcome: LinuxJobOutcome = 'complete';
    let message: string = '';
    try {
      if (this.fault) { throw new ToolFailure('EXECUTION_FAILED', this.fault, 'inspect_error'); }
      const result = await operation(signal);
      metrics.elapsedMs = Date.now() - started;
      Diagnostics.log('info', 'linux-runtime', 'job_finished', metrics);
      return result;
    } catch (error) {
      const failure = error as Error;
      outcome = failure instanceof RunCancelledError ? 'cancelled' : 'failed';
      if (outcome === 'failed') {
        message = failure.message.slice(0, 500);
        metrics.elapsedMs = Date.now() - started;
        metrics.timeoutSeconds = task.kind === 'packages' ? PACKAGE_TIMEOUT_SECONDS : this.settings.timeoutSeconds;
        Diagnostics.log('warn', 'linux-runtime', 'job_failed', metrics, failure);
      }
      throw failure;
    } finally {
      if (this.retiringMcp.size && !this.fault) {
        try { await this.flushMcp(); } catch (error) { this.fail(error as Error); }
      }
      const result: LinuxJobStatus = { kind: 'tool', task: task, outcome: outcome, elapsedMs: Date.now() - started,
        startedAt: started, error: message };
      this.history = [result].concat(this.history.slice(0, 11));
    }
  }

  private async execute(context: common.Context, job: LinuxJob, signal: Cancellation, transfer: LinuxTransfer, files?: StreamingJobWorkspace,
    scope?: LinuxWorkspaceScope, output?: (frame: Uint8Array) => void, web?: WebLaunch,
    install?: PackageInstall): Promise<LinuxReceipt> {
    // Only the running ticket owns the guest channel. Never include these fields in a model receipt.
    const metrics = this.queue.running!.metrics!;
    const started = Date.now();
    const request: GuestRequest = { language: job.language, source: job.source, args: job.args, entry: job.entry, webPort: web?.port };
    if (job.projectFiles) { request.projectFiles = true; }
    if (job.mcp) { request.mcpId = job.mcp.id; request.mcpScope = job.mcp.scope; }
    const preview = job.language === 'tsx' && !web && !transfer.outputs.length ? job.preview : undefined;
    if (preview) { request.outputs = ['output']; }
    else if (transfer.outputs.length) { request.outputs = transfer.guestOutputs; }
    const shared = job.session === 'terminal';
    const workspace = !shared && scope ? new LinuxWorkspace(context, scope) : undefined;
    await this.warmUp(context, signal);
    const preparing = Date.now();
    metrics.bootMs = preparing - started;
    signal.check();
    const dir = context.cacheDir + EMBEDDED_CACHE;
    // Web services inherit the dependency library only. They never implicitly
    // receive the user's project or folder mounts. Installers start empty.
    const imports = workspace && this.settings.allowInput && !install ? workspace : undefined;
    const config = imports && !web && !job.mcp && job.language !== 'tsx' ? await imports.config() : undefined;
    const packages = await imports?.packages();
    if (packages) { request.packageKey = packages.key; }
    const loadPackages = packages !== undefined && this.packageCache !== packages.key;
    if (packages) { metrics.packageCacheHit = !loadPackages; }
    const persistent = scope?.project && config?.persistent && this.settings.allowOutput;
    // Only the active VM may reuse a base. Invalidate it before dispatch so
    // cancellation, a failed import or failed output publication forces a fresh copy.
    let snapshot: ProjectSnapshot | undefined;
    let reuse = false;
    if (persistent && workspace) {
      const stamp = await workspace.projectStamp();
      if (stamp !== undefined) {
        const previous = this.projectCache;
        if (previous && previous.stamp === stamp) {
          snapshot = previous;
          reuse = true;
        } else {
          snapshot = { stamp: stamp, key: util.generateRandomUUID() };
        }
        request.projectKey = snapshot.key;
      }
      metrics.projectCacheHit = reuse;
      this.projectCache = undefined;
    }
    const exchange = !!(persistent || config?.mounts.length || loadPackages || transfer.inputs.length || request.outputs);
    metrics.diskExchange = exchange;
    const disk = exchange ? await fs.open(dir + '/exchange', fs.OpenMode.READ_WRITE) : undefined;
    return withCleanup(async (): Promise<LinuxReceipt> => {
      if (disk && workspace && config) {
        if (persistent && !reuse) {
          request.projectBytes = await workspace.packProject(disk.fd, signal);
        }
        if (config.mounts.length > 0) {
          request.mountBytes = await workspace.packMounts(config.mounts, disk.fd, LINUX_TREE_OFFSET + (request.projectBytes ?? 0), signal);
        }
      }
      const offset = LINUX_TREE_OFFSET + (request.projectBytes ?? 0) + (request.mountBytes ?? 0);
      if (disk && imports && packages && loadPackages) {
        await imports.packPackages(packages, disk.fd, offset, signal);
        request.packageBytes = packages.bytes;
      }
      if (disk && workspace && install?.reuse) {
        await workspace.packPackages(install.reuse, disk.fd, offset, signal);
        request.inputs = [{ path: 'input', bytes: install.reuse.bytes }];
      }
      if (disk && install?.starter) {
        const start = offset + (install.reuse?.bytes ?? 0);
        if (start + install.starter.byteLength > this.diskBytes) { throw new Error(t('依赖包超出可用空间。')); }
        await writeLinuxBytes(disk.fd, install.starter, start);
        request.inputs = (request.inputs ?? []).concat([{ path: 'inputs/react.tar', bytes: install.starter.byteLength }]);
      }
      if (disk && files && transfer.inputs.length) {
        request.inputBytes = await transfer.pack(files, disk.fd, offset + (request.packageBytes ?? 0), this.diskBytes, signal);
        request.inputCount = transfer.inputs.length;
      }
      signal.check();
      if (disk && (request.projectBytes || request.mountBytes || request.packageBytes || request.inputs || request.inputBytes)) {
        await fs.fsync(disk.fd);
      }
      if (job.verify) { await Promise.resolve(job.verify()); }
      signal.check();
      const dispatch = Date.now();
      metrics.projectReadBytes = reuse ? 0 : request.projectBytes;
      if (packages) { metrics.packageReadBytes = request.packageBytes ?? 0; }
      metrics.prepareMs = dispatch - preparing;
      this.terminalInUse = shared;
      let json: string;
      try {
        this.publish();
        if (loadPackages) { this.packageCache = ''; }
        let launch = web;
        if (web && packages && loadPackages) {
          // A stopped server usually has no exit receipt. Its trusted listener
          // notification already proves that the read-only base was mounted.
          launch = { port: web.port, listen: (stop: (error: Error) => void) => {
            this.packageCache = packages.key;
            return web.listen(stop);
          } };
        }
        if (job.mcp) {
          if (!this.pendingMcp.has(job.mcp)) { throw new RunCancelledError(); }
          this.mcpSessions.add(job.mcp.id);
        }
        json = await this.serial.runJob(signal, install ? PACKAGE_TIMEOUT_SECONDS : this.settings.timeoutSeconds,
          shared, JSON.stringify(request), output, launch);
      }
      finally { metrics.executeMs = Date.now() - dispatch; this.terminalInUse = false; this.publish(); }
      signal.check();
      const publishing = Date.now();
      try {
        if (job.mcp) {
          const reply = JSON.parse(json) as McpReceipt;
          if (reply.error) { throw new ToolFailure('EXECUTION_FAILED', reply.error, 'inspect_result_before_retry'); }
          if (request.packageKey && reply.mcp && !reply.mcp.error) { this.packageCache = request.packageKey; }
          job.mcp.response = reply.mcp;
          return { exitCode: 0, stdout: '', stderr: '', truncated: false };
        }
        return await this.finishJob(json, request, transfer, signal, disk?.fd, files, workspace, snapshot, install, preview);
      } finally { metrics.publishMs = Date.now() - publishing; }
    }, async () => {
      const cleaning = Date.now();
      try {
        if (disk) {
          await useFile(disk, async (fd) => {
            if (!this.fault) { await resetLinuxDisk(fd, this.diskBytes); }
          });
        }
      } finally { metrics.cleanupMs = Date.now() - cleaning; }
    });
  }

  private async finishJob(json: string, request: GuestRequest, transfer: LinuxTransfer, signal: Cancellation, fd?: number,
    files?: StreamingJobWorkspace, workspace?: LinuxWorkspace, snapshot?: ProjectSnapshot, install?: PackageInstall,
    preview?: (html: string) => void): Promise<LinuxReceipt> {
    const result = JSON.parse(json) as GuestResponse;
    const metrics = this.queue.running!.metrics!;
    metrics.guestSetupMs = result.guestSetupMs;
    metrics.guestRunMs = result.guestRunMs;
    metrics.guestCollectMs = result.guestCollectMs;
    metrics.scratchDisk = result.scratchDisk;
    metrics.projectWriteBytes = result.projectUnchanged ? 0 : result.projectBytes;
    if (result.error) { throw new ToolFailure('EXECUTION_FAILED', result.error, 'fix_code'); }
    if (!Number.isInteger(result.exitCode) || typeof result.stdout !== 'string' || typeof result.stderr !== 'string' ||
      typeof result.truncated !== 'boolean') {
      throw new ToolFailure('INVALID_RESPONSE', 'Invalid Linux result.', 'inspect_result_before_retry');
    }
    // Setup errors produce an error envelope above. An exit code means setup
    // completed, even if compilation failed. Task writes stay in the overlay.
    if (request.packageKey) { this.packageCache = request.packageKey; }
    const receipt: LinuxReceipt = { exitCode: result.exitCode, stdout: result.stdout, stderr: result.stderr, truncated: result.truncated };
    if (receipt.exitCode !== 0) { throw new ToolResultError(JSON.stringify(receipt), 'EXECUTION_FAILED', 'fix_code'); }
    if (preview) {
      const size = result.sizes?.[0] ?? 0;
      if (fd === undefined || !Array.isArray(result.sizes) || result.sizes.length !== 1 || !Number.isSafeInteger(size) ||
        size <= 0 || result.projectBytes !== undefined || result.projectUnchanged !== undefined) {
        throw new ToolFailure('INVALID_RESPONSE', t('未收到完整的 HTML 页面。'), 'inspect_result_before_retry');
      }
      if (size > 2 * 1024 * 1024) { throw new Error(t('页面超过 2 MiB，请导出 HTML 或启动 Web 应用。')); }
      const html = new ArrayBuffer(size);
      await readLinuxBytes(fd, html, LINUX_TREE_OFFSET);
      signal.check();
      preview(util.TextDecoder.create('utf-8', { fatal: true }).decodeToString(new Uint8Array(html)));
      return receipt;
    }
    if (install) {
      if (!workspace || fd === undefined || !Array.isArray(result.sizes) || result.sizes.length !== 1 ||
        result.projectBytes !== undefined || result.projectUnchanged !== undefined) {
        throw new ToolFailure('INVALID_RESPONSE', t('依赖包不完整，请重新安装。'), 'inspect_result_before_retry');
      }
      const resolved = JSON.parse(receipt.stdout) as LinuxPackages;
      checkPackages(resolved, install.plan);
      await workspace.savePackages(fd, result.sizes[0], resolved, install.previous, signal);
      return receipt;
    }
    const persistent = request.projectBytes !== undefined || request.projectKey !== undefined;
    const unchanged = result.projectUnchanged === true;
    if ((result.projectUnchanged !== undefined && (!unchanged || !snapshot)) ||
      ((persistent && !unchanged) !== (result.projectBytes !== undefined))) {
      throw new ToolFailure('INVALID_RESPONSE', 'Inconsistent Linux project receipt.', 'inspect_result_before_retry');
    }
    if (fd === undefined) {
      if (transfer.outputs.length || persistent || result.sizes) {
        throw new ToolFailure('INVALID_RESPONSE', 'Unexpected file receipt for an in-memory task.', 'inspect_result_before_retry');
      }
      return receipt;
    }
    if (result.projectBytes !== undefined && (!Number.isSafeInteger(result.projectBytes) ||
      result.projectBytes < 0 || result.projectBytes > (await fs.stat(fd)).size - LINUX_TREE_OFFSET)) {
      throw new ToolFailure('INVALID_RESPONSE', 'Missing Linux project snapshot.', 'inspect_result_before_retry');
    }
    const publishOutput = async (commit: () => Promise<void>): Promise<void> => {
      signal.check();
      if (files && transfer.outputs.length) {
        const offset = LINUX_TREE_OFFSET + (result.projectBytes ?? 0);
        receipt.outputs = await transfer.publish(files, fd, offset, this.diskBytes, result.sizes, signal, commit);
        if (receipt.outputs.length === 1) {
          receipt.outputPath = receipt.outputs[0].path;
          receipt.bytes = receipt.outputs[0].bytes;
        }
      } else { await commit(); }
    };
    if (workspace && result.projectBytes !== undefined) {
      await workspace.saveProject(fd, result.projectBytes, signal, publishOutput);
    } else {
      await publishOutput(() => Promise.resolve());
    }
    if (unchanged) { this.projectCache = snapshot; }
    return receipt;
  }
}

export const linuxRuntime: LinuxRuntime = new LinuxRuntime();
