import { common } from '@kit.AbilityKit';
import { ToolDefinition } from '../model/Agent';
import { t } from '../model/I18n';
import { addPackageSpecs, checkPackages, isPackageName, LinuxPackages, packageName, packageNeedsNetwork, packagePlan } from '../model/LinuxPackages';
import { parseToolArguments, ToolFailure } from '../model/ToolFailure';
import { Cancellation } from './Cancellation';
import { linuxRuntime } from './LinuxRuntime';
import { LinuxWorkspace, LinuxWorkspaceScope } from './LinuxWorkspace';
import { ToolApproval } from './ToolApproval';

interface PackageRequest {
  action: string;
  npm?: string[];
  pip?: string[];
}

export function packageDefinition(writable: boolean): ToolDefinition {
  const tool: ToolDefinition = { type: 'function', executionMode: 'sequential', function: {
    name: 'linux_packages', description: 'List direct workspace dependencies and the current mirror. ' +
      (writable ? 'Add or update named dependencies, or remove by bare name. Unrelated pins are preserved. ' +
        'Changes require confirmation. Stop web apps before changes. Downloads require sandbox network access.' : ''),
    parameters: { type: 'object', additionalProperties: false, required: ['action'], properties: {
      'action': { type: 'string', enum: writable ? ['list', 'add', 'remove'] : ['list'] }
    } }
  } };
  if (writable) {
    const properties = tool.function.parameters.properties;
    properties.npm = { type: 'array', minItems: 1, maxItems: 32, items: { type: 'string' },
      description: 'npm names or specs such as react@19.3.1.' };
    properties.pip = { type: 'array', minItems: 1, maxItems: 32, items: { type: 'string' },
      description: 'Python names or specs such as humanize==4.12.3.' };
  }
  return tool;
}

function invalidPackages(): ToolFailure {
  return new ToolFailure('INVALID_ARGUMENTS', 'Use list alone, add with npm/pip specs, or remove with installed package names.', 'fix_arguments');
}

function change(installed: string[], specs: string[], npm: boolean, remove: boolean): string[] {
  if (!remove) { return addPackageSpecs(installed, specs, npm); }
  const names = specs.map((spec) => {
    if (!isPackageName(spec, npm)) { throw invalidPackages(); }
    return packageName(spec, npm);
  });
  const kept = installed.filter((spec) => !names.includes(packageName(spec, npm)));
  if (installed.length - kept.length !== names.length) { throw invalidPackages(); }
  return kept;
}

function checkAccess(write: boolean): void {
  const settings = linuxRuntime.snapshot().settings;
  if (!linuxRuntime.toolEnabled || !settings.allowInput || (write && !settings.allowOutput)) {
    throw new ToolFailure('PERMISSION_DENIED', write ? t('安装依赖需要工作区导入和导出权限。') :
      t('Linux 沙盒未获准从工作区导入文件。'), 'check_permissions');
  }
}

export async function managePackages(context: common.Context, scope: LinuxWorkspaceScope, approval: ToolApproval,
  text: string, signal: Cancellation): Promise<string> {
  const request = parseToolArguments(text) as PackageRequest;
  if (!request || !['list', 'add', 'remove'].includes(request.action) ||
    Object.keys(request).some((key) => !['action', 'npm', 'pip'].includes(key)) ||
    (request.action === 'list' && Object.keys(request).length !== 1) ||
    (request.npm !== undefined && (!Array.isArray(request.npm) || !request.npm.length)) ||
    (request.pip !== undefined && (!Array.isArray(request.pip) || !request.pip.length))) { throw invalidPackages(); }
  const write = request.action !== 'list';
  checkAccess(write);
  const workspace = new LinuxWorkspace(context, scope);
  const installed = await workspace.packages();
  signal.check();
  checkAccess(write);
  const before: LinuxPackages = { npm: installed?.npm ?? [], pip: installed?.pip ?? [] };
  const settings = linuxRuntime.snapshot().settings;
  if (write) {
    const specs: LinuxPackages = { npm: request.npm ?? [], pip: request.pip ?? [] };
    const remove = request.action === 'remove';
    let plan: LinuxPackages;
    try {
      checkPackages(specs);
      plan = { npm: change(before.npm, specs.npm, true, remove), pip: change(before.pip, specs.pip, false, remove) };
    } catch (error) {
      throw new ToolFailure('INVALID_ARGUMENTS', (error as Error).message, 'fix_arguments');
    }
    if (JSON.stringify(plan) !== JSON.stringify(before)) {
      if (linuxRuntime.snapshot().running?.kind === 'web') {
        throw new ToolFailure('BUSY', t('Web 应用需要独占任务通道，请先停止当前任务。'), 'wait_then_check');
      }
      const download = packageNeedsNetwork(packagePlan(plan, installed));
      if (download && !settings.allowNetwork) {
        throw new ToolFailure('PERMISSION_DENIED', t('请先在沙盒管理中允许联网。'), 'check_permissions');
      }
      await approval.request(t('允许更改工作区依赖？'), t('当前依赖') + '\n' + JSON.stringify(before, null, 2) +
        '\n\n' + t('更改后') + '\n' + JSON.stringify(plan, null, 2) +
        (download ? '\n\n' + t('镜像源') + ' · ' + settings.packageMirror : ''), signal);
      signal.check();
      checkAccess(true);
      if (download && linuxRuntime.snapshot().settings.packageMirror !== settings.packageMirror) {
        throw new ToolFailure('PERMISSION_DENIED', t('镜像源已更改，请重新确认。'), 'check_permissions');
      }
      if (installed && !plan.npm.length && !plan.pip.length) {
        await linuxRuntime.editWorkspace(() => workspace.clearPackages(installed.key));
      } else {
        await linuxRuntime.installPackages(context, scope, plan, installed?.key ?? '', signal);
      }
    }
  }
  const current = write ? await workspace.packages() : installed;
  signal.check();
  checkAccess(false);
  return JSON.stringify({ npm: current?.npm ?? [], pip: current?.pip ?? [], mirror: linuxRuntime.snapshot().settings.packageMirror });
}
