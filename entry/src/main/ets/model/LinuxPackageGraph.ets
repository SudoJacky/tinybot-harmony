import { t } from './I18n';
import { isPackageName, packageName, packageVersion } from './LinuxPackages';

export interface LinuxPackageNode {
  id: string;
  name: string;
  version: string;
  children: string[];
}

interface NpmPackage {
  version: string;
  dependencies?: Record<string, string>;
  optionalDependencies?: Record<string, string>;
  peerDependencies?: Record<string, string>;
}

interface InstalledWheel {
  version: string;
  dependencies: string[];
}

interface NpmLock {
  packages: Record<string, NpmPackage>;
}

function failure(): Error { return new Error(t('依赖信息不完整，请重新安装后再查看。')); }

function names(entries?: Record<string, string>): string[] {
  return entries ? Object.keys(entries) : [];
}

function parent(id: string): string {
  const cut = id.lastIndexOf('/node_modules/');
  return cut < 0 ? '' : id.slice(0, cut);
}

// Keys identify installed copies, not just names. Node looks in the package's
// own node_modules first, then in its ancestors, then at the root.
function resolve(id: string, name: string, nodes: Map<string, LinuxPackageNode>): string {
  while (id) {
    const target = id + '/node_modules/' + name;
    if (nodes.has(target)) { return target; }
    id = parent(id);
  }
  return 'node_modules/' + name;
}

export class LinuxPackageGraph {
  private nodes: Map<string, LinuxPackageNode> = new Map<string, LinuxPackageNode>();
  roots: LinuxPackageNode[] = [];

  private insert(id: string, name: string, version: string, deps: string[]): void {
    if (this.nodes.size >= 4096 || deps.length > 2048 || this.nodes.has(id) || typeof version !== 'string' ||
      !/^[0-9][0-9a-zA-Z.!+-]{0,126}$/.test(version)) { throw failure(); }
    this.nodes.set(id, { id: id, name: name, version: version, children: deps });
  }

  // npm writes a hidden lock describing the physical tree after resolution.
  addLock(text: string): void {
    const lock = JSON.parse(text) as NpmLock;
    if (!lock?.packages || typeof lock.packages !== 'object' || Array.isArray(lock.packages)) { throw failure(); }
    for (const id of Object.keys(lock.packages)) {
      if (!id.startsWith('node_modules/') || id.length > 2048) { continue; }
      const segments = id.slice(13).split('/node_modules/');
      if (segments.some((part: string) => !isPackageName(part, true))) { continue; }
      const pkg = lock.packages[id];
      if (!pkg) { throw failure(); }
      const deps = names(pkg.dependencies).concat(names(pkg.optionalDependencies), names(pkg.peerDependencies));
      this.insert(id, segments[segments.length - 1], pkg.version, Array.from(new Set<string>(deps)));
    }
  }

  addWheelIndex(text: string): void {
    const index = JSON.parse(text) as Record<string, InstalledWheel>;
    if (!index || typeof index !== 'object' || Array.isArray(index)) { throw failure(); }
    for (const name of Object.keys(index)) {
      const item = index[name];
      if (!isPackageName(name, false) || !Array.isArray(item?.dependencies) ||
        !item.dependencies.every((dep: string) => isPackageName(dep, false))) { throw failure(); }
      this.insert(name, name, item.version, item.dependencies);
    }
  }

  // Older workspace archives have METADATA but no guest-resolved wheel index.
  addWheel(text: string): void {
    const header = text.split(/\r?\n\r?\n/, 1)[0].replace(/\r?\n[ \t]+/g, ' ');
    const rawName = /^Name:\s*([^\s]+)\s*$/im.exec(header)?.[1] ?? '';
    const version = /^Version:\s*([^\s]+)\s*$/im.exec(header)?.[1] ?? '';
    if (!isPackageName(rawName, false)) { throw failure(); }
    const name = packageName(rawName, false);
    const deps = new Set<string>();
    for (const line of header.split(/\r?\n/)) {
      const dep = /^Requires-Dist:\s*([a-zA-Z0-9._-]+)/i.exec(line)?.[1];
      // The editor never requests project extras. Check actual installed
      // distributions before showing any optional or conditional edge.
      if (dep && isPackageName(dep, false) && !/;.*\bextra\s*==/i.test(line)) {
        deps.add(packageName(dep, false));
      }
    }
    this.insert(name, name, version, Array.from(deps));
  }

  finish(pins: string[], npm: boolean): void {
    this.roots = pins.map((pin: string): LinuxPackageNode => {
      const node = this.nodes.get((npm ? 'node_modules/' : '') + packageName(pin, npm));
      if (!node || node.version !== packageVersion(pin, npm)) { throw failure(); }
      return node;
    });
    this.nodes.forEach((node: LinuxPackageNode) => {
      const deps: string[] = [];
      for (const name of node.children.sort()) {
        if (!isPackageName(name, npm)) { continue; }
        const target = npm ? resolve(node.id, name, this.nodes) : name;
        if (this.nodes.has(target)) { deps.push(target); }
      }
      node.children = deps;
    });
  }

  children(node: LinuxPackageNode): LinuxPackageNode[] {
    return node.children.map((id: string) => this.nodes.get(id)!);
  }
}
