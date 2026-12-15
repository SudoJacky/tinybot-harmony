import { t } from '../model/I18n';
import { ToolFailure } from '../model/ToolFailure';
import { workspaceRelativePath } from './WorkspaceTools';

export const LINUX_FILE_COUNT: number = 24;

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
    list.length > LINUX_FILE_COUNT || list.some((path: string) => typeof path !== 'string' || !path)) {
    throw new ToolFailure('INVALID_ARGUMENTS', t('每组可填写 1 至 {0} 个文件路径。', [LINUX_FILE_COUNT]), 'fix_arguments');
  }
  const result = list.map((path: string) => workspaceRelativePath(path, false));
  if (new Set(result).size !== result.length || result.some((path) => result.some((other) => other.startsWith(path + '/')))) {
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
