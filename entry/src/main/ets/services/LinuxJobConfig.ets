import { t } from '../model/I18n';
import { ToolFailure } from '../model/ToolFailure';
import { workspaceRelativePath } from './WorkspaceTools';

export const LINUX_OUTPUT_COUNT: number = 24;

// A workspace root can contain many unrelated projects and conversation files.
export function linuxProjectDirectory(entry: string): string {
  if (typeof entry !== 'string') { return ''; }
  const parts = entry.split('/');
  parts.pop();
  if (!parts.length || ['shared', 'attachments', 'mini-apps', 'life-panels', 'life-boards'].includes(parts[0]) ||
    parts.some((part: string) => !part || !linuxProjectItem(part))) { return ''; }
  return parts.join('/');
}

export function linuxProjectItem(name: string): boolean {
  return !name.startsWith('.') && !['node_modules', '__pycache__', 'venv'].includes(name) &&
    !/\.(pem|key|p12|pfx|jks|pyc)$/i.test(name);
}

// Validate the same serialized arguments in the editor and the runtime. One
// percent escape is one UTF-8 byte. Bound the string before encoding it.
function fitsArgs(text: string): boolean {
  return text.length <= 16384 && encodeURIComponent(text).replace(/%[0-9A-F]{2}/g, '_').length <= 16384;
}

export function validateLinuxArgs(args?: Object): void {
  if (args === undefined) { return; }
  if (!args || typeof args !== 'object' || Array.isArray(args) || !fitsArgs(JSON.stringify(args))) {
    throw new ToolFailure('INVALID_ARGUMENTS', t('参数必须是 16 KiB 以内的 JSON 对象。'), 'fix_arguments');
  }
}

export function linuxTransferPaths(single?: string, batch?: string[], inputs?: string[]): string[] {
  if (single === undefined && batch === undefined) { return []; }
  const list = single !== undefined ? [single] : batch;
  if ((single !== undefined && batch !== undefined) || !Array.isArray(list) || !list.length ||
    list.some((path: string) => typeof path !== 'string' || !path)) {
    throw new ToolFailure('INVALID_ARGUMENTS', t('请检查脚本的输入和输出路径。'), 'fix_arguments');
  }
  if (inputs !== undefined && list.length > LINUX_OUTPUT_COUNT) {
    throw new ToolFailure('INVALID_ARGUMENTS', t('最多可导出 {0} 个文件。', [LINUX_OUTPUT_COUNT]), 'fix_arguments');
  }
  const result = list.map((path: string) => workspaceRelativePath(path, false));
  const paths = new Set<string>(result);
  if (paths.size !== result.length || result.some((path: string) => {
    for (let i = path.indexOf('/'); i >= 0; i = path.indexOf('/', i + 1)) {
      if (paths.has(path.slice(0, i))) { return true; }
    }
    return false;
  })) {
    throw new ToolFailure('INVALID_ARGUMENTS', t('同一组路径不能重复或相互包含。'), 'fix_arguments');
  }
  // Inputs must exist as files and outputs may only create new files.
  if (inputs?.length) {
    const conflict = result.find((path) => inputs.some((other) =>
      path === other || path.startsWith(other + '/') || other.startsWith(path + '/')));
    if (conflict) {
      throw new ToolFailure('INVALID_ARGUMENTS', t('「{0}」与输入文件冲突，请更换输出路径。', [conflict]), 'fix_arguments');
    }
  }
  return result;
}
