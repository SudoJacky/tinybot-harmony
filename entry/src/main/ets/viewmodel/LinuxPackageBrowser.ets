import { t } from '../model/I18n';
import { isPackageName, packageName, packageSpecs, packageVersion } from '../model/LinuxPackages';
import { LinuxPackageGraph, LinuxPackageNode } from '../model/LinuxPackageGraph';
import { PackageVersions, RegistryPackage, suggestPythonPackages } from '../model/LinuxPackageVersions';
import { Cancellation } from '../services/Cancellation';
import { LinuxPackageRegistry, PackageCheck } from '../services/LinuxPackageRegistry';
import { LinuxPackageDraft } from './LinuxPackageDraft';

export type PackagePage = 'search' | 'versions' | 'updates' | 'tree';

@Observed
export class LinuxPackageBrowserModel {
  page: PackagePage = 'search';
  npm: boolean = true;
  query: string = '';
  name: string = '';
  results: RegistryPackage[] = [];
  index?: PackageVersions;
  filter: string = '';
  limit: number = 40;
  checks: PackageCheck[] = [];
  graph?: LinuxPackageGraph;
  trail: LinuxPackageNode[] = [];
  pending: boolean = false;
  searched: boolean = false;
  error: string = '';
  private pythonNames: string[] = [];
  private backToSearch: boolean = false;
  private submitted: boolean = false;
  private signal?: Cancellation;
  private initialTerm: string = '';

  open(draft: LinuxPackageDraft, page: PackagePage, name: string): void {
    this.page = page;
    this.npm = draft.manager === 'npm';
    this.name = name;
    if (page === 'search') {
      this.initialTerm = draft.searchTerm();
      this.query = this.initialTerm;
    }
  }

  stop(): void {
    const previous = this.signal;
    this.signal = undefined;
    previous?.cancel();
    this.pending = false;
  }

  // Keep local suggestions and unsubmitted edits private. Never show a previous
  // mirror's results, even if its slower response arrives after the switch.
  mirrorChanged(): void {
    this.stop();
    this.error = '';
    this.index = undefined;
    this.checks = [];
    if (this.submitted) { this.results = []; this.searched = false; }
  }

  needsLookup(): boolean {
    return this.page === 'versions' || this.page === 'updates' ||
      (this.page === 'search' && this.submitted && !this.searched);
  }

  private async run(operation: (signal: Cancellation) => Promise<void>): Promise<void> {
    this.stop();
    const signal = new Cancellation();
    this.signal = signal;
    this.pending = true;
    this.error = '';
    try { await operation(signal); }
    catch (error) { if (!signal.cancelled) { this.error = (error as Error).message; } }
    finally {
      if (this.signal === signal) { this.pending = false; this.signal = undefined; }
    }
  }

  setPythonIndex(names: string): void {
    this.pythonNames = names.split(/\r?\n/);
    this.suggest();
  }

  edit(text: string): void {
    // On returning from a version list, ArkUI can replay the field's initial
    // text. Only a new query should discard results or cancel an in-flight GET.
    if (this.page !== 'search' || this.query === text) { return; }
    this.stop();
    this.query = text;
    this.submitted = false;
    this.searched = false;
    this.results = [];
    this.error = '';
    this.suggest();
  }

  suggest(): void {
    const term = this.query.trim();
    if (this.npm && term) { return; }
    const names = term ? suggestPythonPackages(this.pythonNames, term) :
      this.npm ? ['dayjs', 'lodash', 'axios', 'marked', 'zod', 'preact', 'lit', 'zustand'] :
        ['requests', 'beautifulsoup4', 'pydantic', 'httpx', 'rich', 'python-dateutil', 'pypdf', 'openpyxl'];
    this.results = names.map((name: string): RegistryPackage => ({ name: name, version: '', description: '' }));
  }

  search(registry: LinuxPackageRegistry): Promise<void> {
    const query = this.query.trim();
    if (!this.npm) {
      if (!isPackageName(query, false)) { this.error = t('请输入完整的 PyPI 包名。'); return Promise.resolve(); }
      return this.showVersions(packageName(query, false), registry);
    }
    this.submitted = true;
    this.searched = false;
    this.results = [];
    return this.run(async (signal: Cancellation) => {
      const results = await registry.searchNpm(query, signal);
      signal.check();
      this.results = results;
      this.searched = true;
    });
  }

  showVersions(name: string, registry?: LinuxPackageRegistry): Promise<void> {
    if (this.page === 'search') { this.backToSearch = true; }
    if (this.page !== 'versions' || this.name !== name) { this.filter = ''; }
    this.page = 'versions';
    this.name = name;
    this.error = '';
    this.limit = 40;
    this.index = undefined;
    if (!registry) { this.stop(); return Promise.resolve(); }
    return this.run(async (signal: Cancellation) => {
      const result = await registry.versions(name, this.npm, signal);
      signal.check();
      this.index = result;
    });
  }

  versions(draft: LinuxPackageDraft): string[] {
    if (!this.index) { return []; }
    const prefix = this.filter.trim();
    const versions = this.index.versions;
    if (prefix) { return versions.filter((version: string) => version.startsWith(prefix)); }
    const first = new Set<string>([this.index.latest, this.current(draft.specs()), this.current(draft.installed())]);
    return Array.from(first).filter((version: string) => !!version && versions.includes(version))
      .concat(versions.filter((version: string) => !first.has(version)));
  }

  current(specs: string[]): string {
    const spec = specs.find((value: string) => packageName(value, this.npm) === this.name);
    return spec ? packageVersion(spec, this.npm) : '';
  }

  checkUpdates(draft: LinuxPackageDraft, registry: LinuxPackageRegistry): Promise<void> {
    this.checks = [];
    const pins = draft.installed();
    return this.run(async (signal: Cancellation) => {
      await registry.updates(pins, this.npm, signal, (item: PackageCheck) => {
        signal.check();
        this.checks = this.checks.concat([item]);
      });
      signal.check();
      const rank = (item: PackageCheck): number => item.error ? 1 : item.update ? 0 : 2;
      this.checks = this.checks.slice().sort((a: PackageCheck, b: PackageCheck) =>
        rank(a) - rank(b) || a.name.localeCompare(b.name));
    });
  }

  canUpdate(row: PackageCheck, draft: LinuxPackageDraft): boolean {
    if (!row.update) { return false; }
    // A typed version is still part of the draft even before the + button is pressed.
    for (const typed of packageSpecs(draft.input)) {
      try { if (packageName(typed, this.npm) === row.name) { return false; } }
      catch (_) { return false; }
    }
    return draft.specs().some((spec: string) =>
      packageName(spec, this.npm) === row.name && packageVersion(spec, this.npm) === row.installed);
  }

  upgrades(draft: LinuxPackageDraft): string[] {
    return this.checks.filter((row: PackageCheck) => this.canUpdate(row, draft))
      .map((row: PackageCheck) => this.pin(row.name, row.latest));
  }

  pin(name: string, version: string): string { return name + (this.npm ? '@' : '==') + version; }

  apply(draft: LinuxPackageDraft, pins: string[]): boolean {
    if (!pins.length || draft.pending || this.npm !== (draft.manager === 'npm')) { return false; }
    const replace = this.backToSearch && !!this.initialTerm && this.initialTerm === draft.searchTerm();
    if (draft.stageVersions(pins, replace)) { return true; }
    this.error = draft.error;
    return false;
  }

  tree(read: (signal: Cancellation) => Promise<LinuxPackageGraph>): Promise<void> {
    return this.run(async (signal: Cancellation) => {
      const graph = await read(signal);
      signal.check();
      this.graph = graph;
    });
  }

  branches(): LinuxPackageNode[] {
    if (!this.graph) { return []; }
    return this.trail.length ? this.graph.children(this.trail[this.trail.length - 1]) : this.graph.roots;
  }

  breadcrumb(): string {
    const recent = this.trail.slice(-2).map((item: LinuxPackageNode) => this.pin(item.name, item.version));
    return (this.trail.length > recent.length ? '…  ›  ' : '') + recent.join('  ›  ');
  }

  circular(node: LinuxPackageNode): boolean { return this.trail.some((item: LinuxPackageNode) => item.id === node.id); }

  follow(node: LinuxPackageNode): void {
    if (node.children.length && !this.circular(node)) { this.trail = this.trail.concat([node]); }
  }

  canGoBack(): boolean { return !!this.trail.length || (this.page === 'versions' && this.backToSearch); }

  back(): void {
    this.stop();
    this.error = '';
    if (this.trail.length) { this.trail = this.trail.slice(0, -1); }
    else { this.page = 'search'; this.backToSearch = false; }
  }
}
