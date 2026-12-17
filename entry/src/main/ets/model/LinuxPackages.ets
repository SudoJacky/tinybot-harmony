import { t } from './I18n';

export interface LinuxPackages {
  npm: string[];
  pip: string[];
}

export interface LinuxPackageSnapshot extends LinuxPackages {
  key: string;
  bytes: number;
}

export interface LinuxPackagePlan extends LinuxPackages {
  keep?: string;
  npmMode?: 'prune' | 'update' | 'bundled';
  pipMode?: 'prune' | 'update';
}

// Built from the same pinned tarballs as the browser runtime. The signed
// archive can be mounted as-is or combined with Python inside Linux.
export const LINUX_REACT_PAIR: string[] = ['react@19.3.1', 'react-dom@19.3.1'];

function reconcile(specs: string[], installed: string[]): 'prune' | 'update' | undefined {
  if (!specs.some((spec: string) => installed.includes(spec))) { return undefined; }
  return specs.every((spec: string) => installed.includes(spec)) ? 'prune' : 'update';
}

// Each manager owns a separate tree. Changing pip should never cause npm to
// resolve (or potentially change) a working dependency graph, and vice versa.
export function packagePlan(specs: LinuxPackages, installed?: LinuxPackages): LinuxPackagePlan {
  const plan: LinuxPackagePlan = { npm: specs.npm.slice(), pip: specs.pip.slice() };
  if (installed && specs.npm.length && installed.npm.join(' ') === specs.npm.join(' ')) {
    plan.keep = 'npm';
  } else if (installed && specs.pip.length && installed.pip.join(' ') === specs.pip.join(' ')) {
    plan.keep = 'pip';
  }
  if (!installed?.npm.length && plan.npm.length === LINUX_REACT_PAIR.length &&
    LINUX_REACT_PAIR.every((pin: string) => plan.npm.includes(pin))) {
    plan.npmMode = 'bundled';
  } else if (installed && plan.keep !== 'npm') {
    plan.npmMode = reconcile(plan.npm, installed.npm);
  }
  if (installed && plan.keep !== 'pip') {
    plan.pipMode = reconcile(plan.pip, installed.pip);
  }
  return plan;
}

export function packageNeedsNetwork(plan: LinuxPackagePlan, manager: string = ''): boolean {
  return (manager !== 'pip' && plan.npm.length > 0 && plan.keep !== 'npm' && plan.npmMode !== 'prune' && plan.npmMode !== 'bundled') ||
    (manager !== 'npm' && plan.pip.length > 0 && plan.keep !== 'pip' && plan.pipMode !== 'prune');
}

export const LINUX_PACKAGE_LIMIT: number = 128 * 1024 * 1024;
const NPM: RegExp = /^((?:@[a-z0-9][a-z0-9._-]*\/)?[a-z0-9][a-z0-9._-]*)(?:@([~^]?\d+\.\d+\.\d+(?:-[0-9a-zA-Z.-]+)?))?$/;
const PIP: RegExp = /^([a-zA-Z0-9](?:[a-zA-Z0-9._-]*[a-zA-Z0-9])?)(?:==([0-9][0-9a-zA-Z.+!-]*))?$/;

function packageMatch(value: string, npm: boolean, pinned: boolean): RegExpExecArray {
  const match = typeof value === 'string' && value.length <= 160 ? (npm ? NPM : PIP).exec(value) : null;
  const range = npm && match && /^[~^]/.test(match[2]);
  if (!match || match[0] !== value || (pinned && !match[2]) || (range && (pinned || match[2].includes('-')))) {
    throw new Error(npm ? t('请输入 npm 包名或版本，如 react、react@19.1.0 或 react@^19.1.0。') :
      t('请输入 PyPI 包名或确切版本，如 humanize 或 humanize==4.12.3。'));
  }
  return match;
}

// Accept only complete, stable caret and tilde ranges. Validate the resolved
// version before committing it, including npm's special handling of 0.x.
function versionMatches(expected: string, actual: string): boolean {
  if (!/^[~^]/.test(expected)) { return actual === expected; }
  if (actual.includes('-')) { return false; }
  const base = expected.slice(1).split('.').map((part: string) => Number(part));
  const pin = actual.split('.').map((part: string) => Number(part));
  if (base[0] !== pin[0] || base[1] > pin[1]) { return false; }
  if (base[1] !== pin[1]) { return expected[0] === '^' && base[0] > 0; }
  if (expected[0] === '^' && base[0] === 0 && base[1] === 0) { return base[2] === pin[2]; }
  return base[2] <= pin[2];
}

export function packageName(spec: string, npm: boolean): string {
  const name = packageMatch(spec, npm, false)[1];
  return npm ? name : name.toLowerCase().replace(/[-_.]+/g, '-');
}

export function packageVersion(spec: string, npm: boolean): string {
  return packageMatch(spec, npm, false)[2] ?? '';
}

export function isPackageName(name: string, npm: boolean): boolean {
  if (typeof name !== 'string' || name.length > 160) { return false; }
  const match = (npm ? NPM : PIP).exec(name);
  return !!match && match[1] === name;
}

function checkList(list: string[], npm: boolean, requested?: string[]): void {
  if (!Array.isArray(list) || list.length > 32 || (requested && requested.length !== list.length)) {
    throw new Error(t('npm 和 pip 各可安装至多 32 个直接依赖。'));
  }
  const names = new Set<string>();
  for (let i = 0; i < list.length; i++) {
    const name = packageName(list[i], npm);
    if (names.has(name)) { throw new Error(t('依赖重复：{0}', [name])); }
    names.add(name);
    if (requested) {
      const expected = packageMatch(requested[i], npm, false)[2];
      const resolved = packageMatch(list[i], npm, true)[2];
      if (name !== packageName(requested[i], npm) || (expected && !versionMatches(expected, resolved))) {
        throw new Error(t('已解析的依赖与安装清单不一致。'));
      }
    }
  }
}

export function checkPackages(plan: LinuxPackages, requested?: LinuxPackages): void {
  if (!plan || !Array.isArray(plan.npm) || !Array.isArray(plan.pip) || (!plan.npm.length && !plan.pip.length)) {
    throw new Error(t('请先添加依赖。'));
  }
  checkList(plan.npm, true, requested?.npm);
  checkList(plan.pip, false, requested?.pip);
}

export function packageSpecs(text: string): string[] {
  return text.trim().split(/[\s,，]+/).filter((item: string) => !!item);
}

interface PackageJson {
  dependencies?: Record<string, string>;
}

// Never pass manifests, registry settings or lifecycle scripts to the guest.
// Stage only direct dependencies and reject the whole import on a bad entry.
export function manifestSpecs(content: string, npm: boolean): string[] {
  const specs: string[] = [];
  if (npm) {
    let manifest: PackageJson;
    try { manifest = JSON.parse(content.trim()) as PackageJson; }
    catch (_) { throw new Error(t('无法解析 package.json，请检查 JSON 格式。')); }
    const deps = manifest?.dependencies;
    if (!deps || typeof deps !== 'object' || Array.isArray(deps) || !Object.keys(deps).length) {
      throw new Error(t('package.json 中没有可导入的 dependencies。'));
    }
    for (const name of Object.keys(deps)) {
      const version = deps[name];
      if (typeof version !== 'string' || NPM.exec(name + '@' + version)?.[1] !== name ||
        (/^[~^]/.test(version) && version.includes('-'))) {
        throw new Error(t('无法导入 {0}，请使用完整版本号，或以 ^、~ 开头的稳定版本。', [name.slice(0, 80)]));
      }
      specs.push(name + '@' + version);
    }
  } else {
    const lines = content.split('\n');
    for (let i = 0; i < lines.length; i++) {
      const line = lines[i].trim().replace(/(^|\s)#.*$/, '').split('==').map((part: string) => part.trim()).join('==');
      if (!line) { continue; }
      if (!PIP.test(line)) { throw new Error(t('第 {0} 行只支持包名或包名==版本。', [i + 1])); }
      specs.push(line);
    }
    if (!specs.length) { throw new Error(t('清单中没有依赖。')); }
  }
  checkList(specs, npm);
  return specs;
}

// Preserve the exact pins of unrelated packages when applying a starter set.
export function addPackageSpecs(list: string[], additions: string[], npm: boolean): string[] {
  const specs = list.slice();
  for (const addition of additions) {
    const name = packageName(addition, npm);
    const index = specs.findIndex((item: string) => packageName(item, npm) === name);
    if (index < 0) { specs.push(addition); }
    else if (packageMatch(addition, npm, false)[2]) { specs[index] = addition; }
  }
  checkList(specs, npm);
  return specs;
}
