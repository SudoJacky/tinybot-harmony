import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { t } from '../model/I18n';
import { LinuxAction, LinuxParameters, actionInputs, linuxActionId, linuxParameters } from '../model/LinuxAction';
import { ToolFailure } from '../model/ToolFailure';
import { Cancellation } from './Cancellation';
import { LinuxJob, LinuxReceipt, linuxRuntime } from './LinuxRuntime';
import { LinuxWorkspace, LinuxWorkspaceScope } from './LinuxWorkspace';

export function actionResult(receipt: LinuxReceipt): Object {
  if (receipt.truncated) { throw new Error(t('工具输出已截断，请减少输出。')); }
  let result: Object;
  try { result = JSON.parse(receipt.stdout) as Object; }
  catch (_) { throw new Error(t('工具需要向标准输出写入一个 JSON 对象。')); }
  if (!result || typeof result !== 'object' || Array.isArray(result)) {
    throw new Error(t('工具需要向标准输出写入一个 JSON 对象。'));
  }
  return result;
}

export type ReviewLinuxAction = (action: LinuxAction, args: Object, signal: Cancellation) => Promise<void>;

export function linuxActionDefaults(job: LinuxJob): LinuxParameters {
  if (job.inputPath || job.outputPath || job.inputPaths || job.outputPaths || job.session === 'terminal') {
    throw new Error(t('保存工具前，请移除文件映射。'));
  }
  const empty: LinuxParameters = {};
  return linuxParameters(job.args === undefined ? empty : job.args);
}

export class LinuxActions {
  private context: common.Context;
  private scope: LinuxWorkspaceScope;
  private workspace: LinuxWorkspace;
  private writable: () => boolean;

  constructor(context: common.Context, scope: LinuxWorkspaceScope, writable: () => boolean) {
    this.context = context;
    this.scope = scope;
    this.workspace = new LinuxWorkspace(context, scope);
    this.writable = writable;
  }

  list(): Promise<LinuxAction[]> { return this.workspace.actions(); }

  private verify(): void {
    if (!this.writable() || !linuxRuntime.toolEnabled) {
      throw new ToolFailure('PERMISSION_DENIED', t('当前无法运行或修改 Linux 工具。'), 'check_permissions');
    }
  }

  async save(name: string, job: LinuxJob, allowPanels: boolean): Promise<LinuxAction> {
    this.verify();
    const action: LinuxAction = { id: 'lx-' + util.generateRandomUUID(), name: name.trim(), language: job.language,
      source: job.source, defaults: linuxActionDefaults(job), allowPanels: allowPanels };
    await this.workspace.updateActions((items) => {
      this.verify();
      return [action].concat(items);
    });
    return action;
  }

  async remove(id: string): Promise<void> {
    this.verify();
    // The action file has its own mutation lock. Removing a grant must not
    // depend on an unrelated long-running Linux job finishing first.
    await this.workspace.updateActions((items) => {
      this.verify();
      const next = items.filter((item) => item.id !== id);
      if (next.length === items.length) { throw new Error(t('找不到此工作区的 Linux 工具。')); }
      return next;
    });
  }

  async get(id: string, forPanel: boolean): Promise<LinuxAction> {
    this.verify();
    const action = linuxActionId(id) ? (await this.list()).find((item) => item.id === id) : undefined;
    if (!action) { throw new ToolFailure('PERMISSION_DENIED', t('找不到此工作区的 Linux 工具。'), 'check_permissions'); }
    if (forPanel && !action.allowPanels) {
      throw new ToolFailure('PERMISSION_DENIED', t('此工具未获准用于看板。'), 'check_permissions');
    }
    return action;
  }

  async run(id: string, inputs: Object, signal: Cancellation, forPanel: boolean, review?: ReviewLinuxAction,
    callId?: string): Promise<LinuxReceipt> {
    signal.check();
    const action = await this.get(id, forPanel);
    const args = actionInputs(action, inputs);
    signal.check();
    if (review) {
      const approval: Promise<void> = review(action, args, signal);
      await approval;
      signal.check();
    }
    const checkAccess = (): void => {
      this.verify();
      if (forPanel && linuxRuntime.snapshot().prewarmPaused) { throw new Error(t('请先手动预热 Linux 沙盒。')); }
    };
    checkAccess();
    // Approval may be revoked during a prompt, a cold start or a queued job.
    const verify = async (): Promise<void> => {
      const current = await this.get(id, forPanel);
      checkAccess();
      if (JSON.stringify(current) !== JSON.stringify(action)) { throw new Error(t('工具已更改，请重新确认。')); }
    };
    const job: LinuxJob = { callId: callId, language: action.language, source: action.source, args: args, verify: verify };
    return linuxRuntime.runAction(this.context, job, signal, this.scope);
  }
}
