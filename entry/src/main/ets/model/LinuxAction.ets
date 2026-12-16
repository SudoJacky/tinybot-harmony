import { t } from './I18n';

export type LinuxParameters = Record<string, string | number | boolean>;

// Each ID identifies one immutable revision. Reusing a display name never
// transfers approval to another script or another workspace.
export interface LinuxAction {
  id: string;
  name: string;
  language: string;
  source: string;
  defaults: LinuxParameters;
  allowPanels: boolean;
}

export function linuxActionId(id: string): boolean {
  return typeof id === 'string' && /^lx-[a-zA-Z0-9_-]{1,64}$/.test(id);
}

export function linuxParameters(value: Object): LinuxParameters {
  const parameters = value as LinuxParameters;
  if (!parameters || typeof parameters !== 'object' || Array.isArray(parameters) ||
    Object.keys(parameters).length > 16 || JSON.stringify(parameters).length > 4096 ||
    Object.keys(parameters).some((key: string) => {
      const item = parameters[key];
      return !/^[a-zA-Z][a-zA-Z0-9_]{0,63}$/.test(key) || key === 'constructor' || key === 'prototype' ||
        (typeof item !== 'string' && typeof item !== 'boolean' && !Number.isFinite(item));
    })) {
    throw new Error(t('工具参数最多 16 项、4096 个字符。键名用英文字母开头，值使用文本、数字或布尔值。'));
  }
  return parameters;
}

export function actionInputs(action: LinuxAction, overrides: Object): LinuxParameters {
  const inputs = linuxParameters(overrides);
  const result: LinuxParameters = {};
  for (const key of Object.keys(action.defaults)) { result[key] = action.defaults[key]; }
  for (const key of Object.keys(inputs)) {
    if (!Object.keys(action.defaults).includes(key) || typeof inputs[key] !== typeof action.defaults[key]) {
      throw new Error(t('工具参数未声明或类型不匹配：{0}', [key]));
    }
    result[key] = inputs[key];
  }
  return linuxParameters(result);
}

export function validateLinuxActions(actions: LinuxAction[]): void {
  if (!Array.isArray(actions) || actions.length > 16) { throw new Error(t('每个工作区最多保存 16 个 Linux 工具。')); }
  const ids = new Set<string>();
  const names = new Set<string>();
  for (const action of actions) {
    if (!action || !linuxActionId(action.id) || ids.has(action.id) || typeof action.name !== 'string' ||
      !action.name.trim() || action.name.length > 64 || /[\x00-\x1f]/.test(action.name) ||
      !['python', 'shell', 'javascript'].includes(action.language) || typeof action.source !== 'string' ||
      !action.source.trim() || action.source.length > 32768 || action.source.includes('\0') ||
      typeof action.allowPanels !== 'boolean') { throw new Error(t('Linux 工具配置无效。')); }
    if (names.has(action.name)) { throw new Error(t('此名称已被使用，请换一个工具名称。')); }
    linuxParameters(action.defaults);
    ids.add(action.id); names.add(action.name);
  }
}

export function actionFields(action: LinuxAction): Record<string, string> {
  const fields: Record<string, string> = {};
  for (const key of Object.keys(action.defaults)) { fields[key] = String(action.defaults[key]); }
  return fields;
}

export function parseActionFields(action: LinuxAction, fields: Record<string, string>): LinuxParameters {
  const inputs: LinuxParameters = {};
  for (const key of Object.keys(action.defaults)) {
    const value = fields[key];
    if (typeof action.defaults[key] === 'number') {
      if (!value.trim() || !Number.isFinite(Number(value))) { throw new Error(t('请输入有效数字：{0}', [key])); }
      inputs[key] = Number(value);
    } else if (typeof action.defaults[key] === 'boolean') { inputs[key] = value === 'true'; }
    else { inputs[key] = value; }
  }
  return actionInputs(action, inputs);
}
