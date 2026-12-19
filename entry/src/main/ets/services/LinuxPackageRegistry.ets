import { taskpool } from '@kit.ArkTS';
import { t } from '../model/I18n';
import { LinuxMirrorRoots } from '../model/LinuxMirrors';
import { isPackageName, packageName, packageVersion } from '../model/LinuxPackages';
import { newerVersion, PackageVersions, packageVersions, RegistryPackage, wheelVersions } from '../model/LinuxPackageVersions';
import { Cancellation } from './Cancellation';
import { CompatHttp, CompatResponse } from './CompatHttp';

const MAX_INDEX: number = 16 * 1024 * 1024;

interface NpmSearchItem { package: RegistryPackage; }
interface NpmSearch { objects: NpmSearchItem[]; }

export interface PackageCheck {
  name: string;
  installed: string;
  latest: string;
  update: boolean;
  error: string;
}

// A popular package can have thousands of releases. Discard the rest of the
// registry document off the UI thread, including all artifact URLs and scripts.
@Concurrent
function readIndex(text: string, name: string, npm: boolean, target: string): PackageVersions {
  if (npm) {
    const data = JSON.parse(text) as Record<string, Object>;
    const versions = data?.['versions'];
    if (data?.['name'] !== name || !versions || typeof versions !== 'object' || Array.isArray(versions)) {
      throw new Error('Invalid npm index');
    }
    const tags = data['dist-tags'] as Record<string, string>;
    return packageVersions(name, true, tags?.['latest'], Object.keys(versions));
  }
  return wheelVersions(text, name, target);
}

@Concurrent
function readSearch(raw: string): RegistryPackage[] {
  const data = JSON.parse(raw) as NpmSearch;
  if (!Array.isArray(data?.objects)) { throw new Error('Invalid npm search'); }
  const results: RegistryPackage[] = [];
  const seen = new Set<string>();
  for (const item of data.objects.slice(0, 12)) {
    const pkg = item?.package;
    if (!pkg || !isPackageName(pkg.name, true) || seen.has(pkg.name)) { continue; }
    seen.add(pkg.name);
    const description = typeof pkg.description === 'string' ?
      pkg.description.replace(/[\u0000-\u001f\u202a-\u202e\u2066-\u2069]+/g, ' ').trim().slice(0, 180) : '';
    const version = typeof pkg.version === 'string' && /^[\w.-]{1,80}$/.test(pkg.version) ? pkg.version : '';
    results.push({ name: pkg.name, description: description, version: version });
  }
  return results;
}

function invalid(): Error { return new Error(t('包源返回的版本信息无效。')); }

function npmPath(name: string): string { return name.replace('/', '%2f'); }

export class LinuxPackageRegistry {
  private online: () => boolean;
  private roots: () => LinuxMirrorRoots;

  private loadTarget: () => Promise<string>;
  private target: string = '';

  constructor(online: () => boolean, loadTarget: () => Promise<string>, roots: () => LinuxMirrorRoots) {
    this.roots = roots;
    this.online = online;
    this.loadTarget = loadTarget;
  }

  private check(signal: Cancellation): void {
    signal.check();
    if (!this.online()) { throw new Error(t('请先在沙盒管理中允许联网。')); }
  }

  private async read(url: string, limit: number, signal: Cancellation, accept: string = 'application/json'): Promise<string> {
    this.check(signal);
    let detach: () => void = () => {};
    let result: CompatResponse;
    try {
      result = await CompatHttp.request({ method: 'GET', url: url, headers: { 'Accept': accept },
        connectTimeout: 8000, readTimeout: 30000, maxBytes: limit, dataType: 'string', redirect: 'refuse' },
        (abort: () => void) => { detach = signal.onCancel(abort); });
    } catch (error) {
      this.check(signal);
      throw new Error(t('无法访问包源，请检查网络或切换镜像源。{0}', [(error as Error).message.slice(0, 160)]));
    } finally { detach(); }
    this.check(signal);
    if (result.status === 404) { throw new Error(t('找不到这个包，请核对包名或切换镜像源。')); }
    if (result.status !== 200) { throw new Error(t('包源请求失败（HTTP {0}），请重试或切换镜像源。', [result.status])); }
    return result.text;
  }

  async searchNpm(query: string, signal: Cancellation): Promise<RegistryPackage[]> {
    const term = query.trim();
    if (!term || term.length > 160) { throw new Error(t('请输入包名。')); }
    this.check(signal);
    const url = this.roots().npm + '-/v1/search?size=12&text=' + encodeURIComponent(term);
    const raw = await this.read(url, 4 * 1024 * 1024, signal);
    let results: RegistryPackage[];
    try { results = await taskpool.execute(readSearch, raw) as RegistryPackage[]; }
    catch (_) { throw invalid(); }
    this.check(signal);
    return results;
  }

  async versions(name: string, npm: boolean, signal: Cancellation): Promise<PackageVersions> {
    if (!isPackageName(name, npm)) { throw invalid(); }
    this.check(signal);
    const key = packageName(name, npm);
    if (!npm && !this.target) { this.target = await this.loadTarget(); }
    const raw = npm ?
      await this.read(this.roots().npm + npmPath(key), MAX_INDEX, signal, 'application/vnd.npm.install-v1+json') :
      await this.read(this.roots().pip + key + '/', MAX_INDEX, signal, 'application/vnd.pypi.simple.v1+json');
    let versions: PackageVersions;
    try { versions = await taskpool.execute(readIndex, raw, key, npm, this.target) as PackageVersions; }
    catch (_) { throw invalid(); }
    this.check(signal);
    if (!versions.versions.length) {
      throw new Error(npm ? t('没有可选的稳定版本。') : t('没有兼容当前 Linux 的稳定版 wheel。'));
    }
    return versions;
  }

  private async latest(name: string, npm: boolean, signal: Cancellation): Promise<string> {
    if (!npm) { return (await this.versions(name, false, signal)).latest; }
    // Dist-tags are a few hundred bytes even when the full release list is several MiB.
    const raw = await this.read(this.roots().npm + '-/package/' + npmPath(name) + '/dist-tags', 128 * 1024, signal);
    let tags: Record<string, string>;
    try { tags = JSON.parse(raw) as Record<string, string>; } catch (_) { throw invalid(); }
    const version = tags?.['latest'];
    if (typeof version !== 'string') { throw invalid(); }
    return packageVersions(name, true, version, [version]).latest;
  }

  async updates(pins: string[], npm: boolean, signal: Cancellation, report: (row: PackageCheck) => void): Promise<void> {
    let cursor = 0;
    const worker = async (): Promise<void> => {
      while (cursor < pins.length) {
        this.check(signal);
        const pin = pins[cursor++];
        const name = packageName(pin, npm);
        const installed = packageVersion(pin, npm);
        const row: PackageCheck = { name: name, installed: installed, latest: '', update: false, error: '' };
        try {
          row.latest = await this.latest(name, npm, signal);
          if (!row.latest) { throw new Error(t('没有可选的稳定版本。')); }
          row.update = newerVersion(installed, row.latest, npm);
        } catch (error) {
          this.check(signal);
          row.error = (error as Error).message;
        }
        this.check(signal);
        report(row);
      }
    };
    // PyPI returns the whole release history, so keep fewer copies in memory.
    await Promise.all(npm ? [worker(), worker(), worker()] : [worker(), worker()]);
  }
}
