import { t } from '../model/I18n';
import { addPackageSpecs, isPackageName, LINUX_REACT_PAIR, LinuxPackages, LinuxPackageSnapshot, manifestSpecs, packageName, packageNeedsNetwork, packagePlan, packageSpecs } from '../model/LinuxPackages';
import { Cancellation } from '../services/Cancellation';

export interface LinuxPackageRow {
  spec: string;
  installed?: string;
  change: 'add' | 'update' | 'remove' | '';
}

// Retain unsaved changes and an in-flight installation across workbench tabs.
// Installed pins always describe the last successfully published archive.
@Observed
export class LinuxPackageDraft {
  snapshot?: LinuxPackageSnapshot;
  npm: string[] = [];
  pip: string[] = [];
  manager: string = 'npm';
  input: string = '';
  startedAt: number = 0;
  pending: string = '';
  signal?: Cancellation;
  error: string = '';
  loadError: string = '';
  log: string = '';
  notice: string = '';

  specs(): string[] { return this.manager === 'npm' ? this.npm : this.pip; }
  installed(): string[] { return (this.manager === 'npm' ? this.snapshot?.npm : this.snapshot?.pip) ?? []; }

  searchTerm(): string {
    const value = this.input.trim();
    const npm = this.manager === 'npm';
    if (isPackageName(value, npm)) { return packageName(value, npm); }
    if (value.includes(npm ? '@' : '==') && packageSpecs(value).length === 1) {
      try { return packageName(value, npm); } catch (_) { return ''; }
    }
    return '';
  }

  // A query is only replaced when the user picks a result. Preserve unrelated
  // typed specs (or reject the whole selection) and the installed row order.
  stageVersions(pins: string[], replaceQuery: boolean): boolean {
    const input = replaceQuery ? [] : packageSpecs(this.input);
    if (!this.add(input.concat(pins).join(' '))) { return false; }
    this.input = '';
    this.reorder();
    return true;
  }

  count(): number { return this.npm.length + this.pip.length; }

  forScript(language: string): void {
    if (this.pending || this.changed()) { return; }
    if (language === 'python') { this.manager = 'pip'; }
    else if (language === 'javascript' || language === 'tsx') { this.manager = 'npm'; }
  }

  showStarter(name: string): boolean {
    const names = name === 'react' ? ['react', 'react-dom'] : [name];
    const rows = this.rows().filter((row) => names.includes(packageName(row.spec, this.manager === 'npm')));
    return rows.length < names.length && !rows.some((row) => row.change === 'remove');
  }

  // Keep the installed order so a removal stays visible and can be undone in place.
  rows(): LinuxPackageRow[] {
    const npm = this.manager === 'npm';
    const installed = npm ? this.snapshot?.npm : this.snapshot?.pip;
    const next = new Map<string, string>();
    for (const spec of this.specs()) { next.set(packageName(spec, npm), spec); }
    const rows: LinuxPackageRow[] = [];
    for (const pin of installed ?? []) {
      const name = packageName(pin, npm);
      const spec = next.get(name);
      rows.push({ spec: spec ?? pin, installed: pin, change: !spec ? 'remove' : spec === pin ? '' : 'update' });
      next.delete(name);
    }
    next.forEach((spec: string) => { rows.push({ spec: spec, change: 'add' }); });
    return rows;
  }

  restore(spec: string): void {
    if (this.add(spec)) { this.reorder(); }
  }

  private reorder(): void {
    const next = this.rows().filter((row) => row.change !== 'remove').map((row) => row.spec);
    if (this.manager === 'npm') { this.npm = next; } else { this.pip = next; }
  }

  changed(manager: string = ''): boolean {
    return ((!manager || manager === this.manager) && !!this.input.trim()) ||
      (manager !== 'pip' && this.npm.join(' ') !== (this.snapshot?.npm ?? []).join(' ')) ||
      (manager !== 'npm' && this.pip.join(' ') !== (this.snapshot?.pip ?? []).join(' '));
  }

  bundledReact(): boolean {
    return !this.input.trim() && packagePlan(this.plan(), this.snapshot).npmMode === 'bundled';
  }

  needsNetwork(manager: string = ''): boolean {
    if ((!manager || manager === this.manager) && this.input.trim()) { return true; }
    return this.changed(manager) && packageNeedsNetwork(packagePlan(this.plan(), this.snapshot), manager);
  }

  plan(): LinuxPackages { return { npm: this.npm.slice(), pip: this.pip.slice() }; }

  reset(): void {
    this.npm = this.snapshot?.npm.slice() ?? [];
    this.pip = this.snapshot?.pip.slice() ?? [];
    this.input = '';
    this.clearFeedback();
  }

  installFailed(log: string): void {
    this.log = log.slice(-8192);
    let reason = t('安装失败，请查看日志。');
    const status = /(?:npm error code E|HTTP status (?:client|server) error \()(429|5\d\d)\b/i.exec(this.log);
    if (status) {
      reason = t('包源请求失败（HTTP {0}），请重试或切换镜像源。', [status[1]]);
    } else if (/npm error code (ETIMEDOUT|EAI_AGAIN|ENETUNREACH|ECONNRESET|ENOTFOUND|ECONNREFUSED)\b/i.test(this.log) ||
      /ReadTimeoutError|request timed out|dns error|connection reset|network is unreachable/i.test(this.log)) {
      reason = t('下载中断或超时，请检查网络或切换镜像源。');
    } else if (/npm error code (E404|ETARGET)\b/.test(this.log)) {
      reason = t('找不到这个 npm 包或版本，请核对清单或切换镜像源。');
    } else if (this.log.includes('npm error code ERESOLVE')) {
      reason = t('npm 依赖版本冲突，请检查相关包的版本。');
    } else if (/ENOSPC|No space left on device/i.test(this.log)) {
      reason = t('沙盒空间不足，请减少依赖后重试。');
    } else if (/No matching distribution found|there is no version of|was not found in the package registry|no wheels with a matching/i.test(this.log)) {
      reason = t('pip 没有找到匹配的 wheel，请核对包名、版本和平台。');
    } else if (this.log.includes('No solution found when resolving dependencies')) {
      reason = t('Python 依赖无法同时满足，请检查版本和平台。');
    }
    this.error = this.snapshot ? t('{0} 原有依赖已保留。', [reason]) : reason;
  }

  clearFeedback(): void {
    this.error = '';
    this.notice = '';
    this.log = '';
  }

  loaded(snapshot?: LinuxPackageSnapshot, force: boolean = false): void {
    this.loadError = '';
    if (force || this.snapshot?.key !== snapshot?.key) {
      const stale = !force && this.changed();
      this.snapshot = snapshot;
      this.reset();
      if (stale) { this.notice = t('工作区依赖已更改，已刷新清单。'); }
    }
  }

  select(manager: string): boolean {
    if (this.manager === manager) { return true; }
    if (this.input.trim() && !this.add()) { return false; }
    this.manager = manager;
    this.error = '';
    return true;
  }

  addStarter(name: string): void {
    if (this.input.trim() && !this.add()) { return; }
    if (this.manager !== 'npm' || name !== 'react') { this.add(name); return; }
    if (!this.npm.length && !this.snapshot?.npm.length) { this.add(LINUX_REACT_PAIR.join(' ')); return; }
    // Complete an existing pair without upgrading a pinned package to latest.
    const react = this.npm.find((item: string) => item.startsWith('react@'));
    const dom = this.npm.find((item: string) => item.startsWith('react-dom@'));
    if (react && !dom) { this.add(react.replace('react@', 'react-dom@')); }
    else if (dom && !react) { this.add(dom.replace('react-dom@', 'react@')); }
    else { this.add('react react-dom'); }
  }

  add(text: string = this.input): boolean {
    const specs = packageSpecs(text);
    if (!specs.length) { return false; }
    try {
      const before = this.specs();
      if (this.manager === 'npm') { this.npm = addPackageSpecs(this.npm, specs, true); }
      else { this.pip = addPackageSpecs(this.pip, specs, false); }
      if (text === this.input) { this.input = ''; }
      this.clearFeedback();
      if (this.specs().join(' ') === before.join(' ')) { this.notice = t('清单中已有这些依赖。'); }
      return true;
    } catch (error) {
      this.error = (error as Error).message;
      return false;
    }
  }

  importManifest(content: string): void {
    const npm = this.manager === 'npm';
    const specs = manifestSpecs(content, npm);
    const next = addPackageSpecs(this.specs(), specs, npm);
    if (npm) { this.npm = next; } else { this.pip = next; }
    this.clearFeedback();
    this.notice = npm ? t('已读取 dependencies 中的 {0} 项，请核对清单。', [specs.length]) :
      t('已读取 {0} 项依赖，请核对清单。', [specs.length]);
  }

  remove(spec: string): void {
    if (this.manager === 'npm') { this.npm = this.npm.filter((value: string) => value !== spec); }
    else { this.pip = this.pip.filter((value: string) => value !== spec); }
    this.clearFeedback();
  }
}
