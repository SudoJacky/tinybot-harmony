// Order releases numerically. Update suggestions only target stable releases,
// never a prerelease or a downgrade (including a moved npm "latest" tag).
export interface PackageVersions {
  name: string;
  latest: string;
  versions: string[];
}

export interface RegistryPackage {
  name: string;
  description: string;
  version: string;
}

interface Release {
  version: string;
  epoch: number;
  parts: number[];
  post: number;
  stable: boolean;
}

function release(version: string, npm: boolean): Release | undefined {
  if (typeof version !== 'string' || version.length > 128) { return undefined; }
  const match = npm ? /^()(\d+\.\d+\.\d+)(-[a-zA-Z0-9.-]+)?$/.exec(version) :
    /^(?:(\d+)!)?(\d+(?:\.\d+)*)(?:(a|b|rc)\d+)?(?:\.post(\d+))?(\.dev\d+)?(?:\+[a-z0-9.-]+)?$/i.exec(version);
  if (!match || match[0] !== version) { return undefined; }
  const parts = match[2].split('.').map((x: string) => Number(x));
  const epoch = Number(match[1] || 0);
  const post = Number(match[4] ?? -1);
  if (parts.some((n: number) => !Number.isSafeInteger(n)) || !Number.isSafeInteger(epoch) ||
    !Number.isSafeInteger(post)) { return undefined; }
  return { version: version, parts: parts, epoch: epoch, post: post, stable: !match[3] && !match[5] };
}

function compare(a: Release, b: Release): number {
  if (a.epoch !== b.epoch) { return a.epoch - b.epoch; }
  for (let i = 0; i < Math.max(a.parts.length, b.parts.length); i++) {
    const diff = (a.parts[i] ?? 0) - (b.parts[i] ?? 0);
    if (diff) { return diff; }
  }
  if (a.stable !== b.stable) { return a.stable ? 1 : -1; }
  return a.post - b.post;
}

export function newerVersion(installed: string, latest: string, npm: boolean): boolean {
  const from = release(installed, npm);
  const to = release(latest, npm);
  return !!from && !!to && to.stable && compare(to, from) > 0;
}

export function packageVersions(name: string, npm: boolean, latest: string, versions: string[]): PackageVersions {
  const available: Release[] = [];
  for (const version of versions) {
    if (name.length + version.length + (npm ? 1 : 2) > 160) { continue; }
    const parsed = release(version, npm);
    if (parsed?.stable) { available.push(parsed); }
  }
  available.sort((a: Release, b: Release) => compare(b, a));
  const list = available.map((value: Release) => value.version);
  return { name: name, latest: list.includes(latest) ? latest : '', versions: list };
}


interface WheelTarget {
  version: string;
  tags: string[];
}

interface SimpleIndex {
  name: string;
  files: Record<string, Object>[];
}

function supportsPython(spec: string, python: Release): boolean {
  if (!spec) { return true; }
  if (typeof spec !== 'string' || spec.length > 512) { return false; }
  for (const clause of spec.split(',')) {
    const match = /^(~=|==|!=|>=|<=|<|>)\s*([0-9][0-9.a-z]*?)(\.\*)?$/i.exec(clause.trim());
    if (!match) { return false; }
    const boundary = release(match[2], false);
    if (!boundary) { return false; }
    const op = match[1];
    const relation = compare(python, boundary);
    if (match[3] || op === '~=') {
      const length = boundary.parts.length - (op === '~=' ? 1 : 0);
      const same = python.parts.slice(0, length).join('.') === boundary.parts.slice(0, length).join('.');
      if (op === '~=' ? relation < 0 || !same : op === '!=' ? same : !same) { return false; }
    } else if ((op === '>=' && relation < 0) || (op === '>' && relation <= 0) ||
      (op === '<=' && relation > 0) || (op === '<' && relation >= 0) ||
      (op === '==' && relation !== 0) || (op === '!=' && relation === 0)) { return false; }
  }
  return true;
}

// A compressed wheel tag like py2.py3-none-any represents multiple tags.
function compatibleWheel(parts: string[], supported: Set<string>): boolean {
  const suffix = parts.slice(-3);
  if (supported.has(suffix.join('-'))) { return true; }
  if (!suffix.some((value: string) => value.includes('.'))) { return false; }
  for (const py of suffix[0].split('.')) {
    for (const abi of suffix[1].split('.')) {
      for (const platform of suffix[2].split('.')) {
        if (supported.has(py + '-' + abi + '-' + platform)) { return true; }
      }
    }
  }
  return false;
}

// Some Simple API mirrors only serve PEP 503 HTML. Read the filename and
// compatibility attributes as text. Never render markup or follow an href.
function readSimpleHtml(text: string, accept: (filename: string, requires: string) => void): void {
  const links = /<a\s+([^<>]{1,4096})>\s*([a-zA-Z0-9_.!+-]{1,255})\s*<\/a\s*>/gi;
  let match: RegExpExecArray | null;
  let valid = false;
  while ((match = links.exec(text)) !== null) {
    const attrs = match[1];
    if (!/(^|\s)href\s*=/i.test(attrs)) { continue; }
    valid = true;
    if (!match[2].endsWith('.whl') || /(^|\s)data-yanked(\s|=|$)/i.test(attrs)) { continue; }
    const requires = /(?:^|\s)data-requires-python\s*=\s*["']([^"']*)["']/i.exec(attrs);
    if (!requires && /(^|\s)data-requires-python\b/i.test(attrs)) { continue; }
    const spec = (requires?.[1] ?? '').replace(/&(gt|#62|#x3e);/gi, '>').replace(/&(lt|#60|#x3c);/gi, '<');
    accept(match[2], spec);
  }
  if (!valid) { throw new Error('Invalid PyPI HTML index'); }
}

// Read the PyPI Simple API. Match artifacts against the image built for this
// app, never against the Harmony device or the developer's host interpreter.
export function wheelVersions(text: string, name: string, targetText: string): PackageVersions {
  const target = JSON.parse(targetText) as WheelTarget;
  const python = release(target.version, false);
  if (!python || !Array.isArray(target.tags)) { throw new Error('Invalid guest target'); }
  const supported = new Set<string>(target.tags);
  const available = new Set<string>();
  const accept = (filename: string, requires: string): void => {
    if (typeof filename !== 'string' || filename.length > 255 || !filename.endsWith('.whl')) { return; }
    const parts = filename.slice(0, -4).split('-');
    if ((parts.length !== 5 && parts.length !== 6) || parts[0].toLowerCase().replace(/[-_.]+/g, '-') !== name ||
      available.has(parts[1]) || !compatibleWheel(parts, supported)) { return; }
    if (supportsPython(requires, python)) { available.add(parts[1]); }
  };
  if (text.trimStart().startsWith('<')) {
    readSimpleHtml(text, accept);
  } else {
    const data = JSON.parse(text) as SimpleIndex;
    if (!Array.isArray(data?.files) || typeof data.name !== 'string' ||
      data.name.toLowerCase().replace(/[-_.]+/g, '-') !== name) { throw new Error('Invalid PyPI JSON index'); }
    for (const file of data.files) {
      const yanked = file?.['yanked'];
      if (yanked === undefined || yanked === false) {
        accept(file?.['filename'] as string, file?.['requires-python'] as string);
      }
    }
  }
  const list = packageVersions(name, false, '', Array.from(available));
  list.latest = list.versions[0] ?? '';
  return list;
}

// This index contains only names. Exact lookups, version lists and updates
// always use the selected registry, including names outside the index.
export function suggestPythonPackages(names: string[], query: string): string[] {
  const prefix: string[] = [];
  const other: string[] = [];
  const term = query.trim().toLowerCase().replace(/[-_.]+/g, '-');
  if (term.length < 2) { return []; }
  for (const name of names) {
    if (name === term) { prefix.unshift(name); }
    else if (name.startsWith(term) && prefix.length < 12) { prefix.push(name); }
    else if (name.includes(term) && other.length < 12) { other.push(name); }
  }
  return prefix.concat(other).slice(0, 12);
}
