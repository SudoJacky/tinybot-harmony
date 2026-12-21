import { getLocale, t } from './I18n';
import { HubIdentity, SkillData, MAX_SKILL_TEXT, skillPath } from './Skills';
import { linuxFileLanguage } from './LinuxLanguage';

export interface HubCategory { key: string; name: string; }
export interface HubEntry extends HubIdentity {
  title: string;
  author: string;
  summary: string;
  category: string;
  downloads: number;
  stars: number;
  needsKey: boolean;
  paid: boolean;
  changelog?: string;
}
export interface HubPage { entries: HubEntry[]; total: number; }
export interface HubFile { path: string; size: number; sha256: string; }
export interface HubPreview {
  entry: HubEntry;
  files: HubFile[];
  document: string;
  name: string;
  problem: string;
}
export interface HubReview { scan: string; summary: string; }

export function hubIdentity(item: HubIdentity): HubIdentity {
  return { slug: item.slug, owner: item.owner, version: item.version, namespace: item.namespace };
}

export function hubKey(item: HubIdentity): string {
  return JSON.stringify([item.slug, item.owner, item.namespace || '']);
}

export function hubNamespace(item: HubIdentity, first: boolean = false): string {
  return item.namespace ? (first ? '?' : '&') + 'namespace=' + encodeURIComponent(item.namespace) : '';
}

export function sameHubSkill(a: HubIdentity, b: HubIdentity): boolean {
  return a.slug === b.slug && a.owner === b.owner && (!a.namespace || !b.namespace || a.namespace === b.namespace);
}

export function hubInstalled(skills: SkillData[], item: HubIdentity): SkillData | undefined {
  return skills.find((skill: SkillData) => !!skill.source?.hub && sameHubSkill(skill.source.hub, item));
}

// Resolve collisions before the user confirms. The write transaction checks the chosen name again.
export function hubInstallName(skills: SkillData[], preview: HubPreview): string {
  const current = hubInstalled(skills, preview.entry);
  if (current?.source?.alias) { return current.name; }
  const taken = new Set(skills.filter((skill) => skill !== current).map((skill) => skill.name));
  if (!taken.has(preview.name)) { return preview.name; }
  const slug = preview.entry.slug;
  let candidate = slug;
  for (let i = 2; taken.has(candidate); i++) {
    const suffix = '-' + i;
    candidate = slug.slice(0, 128 - suffix.length) + suffix;
  }
  return candidate;
}

// Do not suggest a downgrade when the index lags behind the installed release.
export function hubNewer(version: string, installed: string): boolean {
  const pattern = /^v?(\d+)(?:\.(\d+))?(?:\.(\d+))?(?:-([0-9A-Za-z.-]+))?(?:\+[0-9A-Za-z.-]+)?$/;
  const next = pattern.exec(version);
  const current = pattern.exec(installed);
  if (!next || !current) { return false; }
  for (let i = 1; i <= 3; i++) {
    if (Number(next[i] || 0) !== Number(current[i] || 0)) { return Number(next[i] || 0) > Number(current[i] || 0); }
  }
  if (!next[4] || !current[4]) { return !!current[4]; }
  const a = next[4].split('.');
  const b = current[4].split('.');
  for (let i = 0; i < Math.min(a.length, b.length); i++) {
    if (a[i] === b[i]) { continue; }
    const an = /^\d+$/.test(a[i]);
    const bn = /^\d+$/.test(b[i]);
    if (an !== bn) { return bn; }
    return an ? Number(a[i]) > Number(b[i]) : a[i] > b[i];
  }
  return a.length > b.length;
}

// Limits are byte budgets for this device's in-memory transport and inflater, independent of other installed skills.
export const HUB_ARCHIVE_BYTES: number = 64 * 1024 * 1024;
export const HUB_ASSET_BYTES: number = 32 * 1024 * 1024;
export const HUB_EXPANDED_BYTES: number = 256 * 1024 * 1024;

export function hubSize(bytes: number): string {
  if (bytes < 1024) { return bytes + ' B'; }
  const unit = bytes < 1048576 ? 1024 : 1048576;
  return (bytes / unit).toFixed(1).replace(/\.0$/, '') + (unit === 1024 ? ' KiB' : ' MiB');
}

export function hubBinary(path: string): boolean {
  return /\.(png|jpe?g|gif|webp|ico|bmp|avif|heic|mp[34]|mov|wav|ogg|zip|gz|tgz|tar|7z|woff2?|[to]tf|pdf|docx?|xlsx?|pptx?|wasm|exe|so|dll|bin|pyc|jar)$/i.test(path);
}

export function hubFileProblem(file: HubFile): string {
  if (file.path === 'SKILL.md' && file.size > MAX_SKILL_TEXT * 3 + 3) {
    return t('{0} 超过 {1} 字符限制。', [file.path, MAX_SKILL_TEXT]);
  }
  return file.size > HUB_ASSET_BYTES ? t('文件 {0} 超过 {1}。', [file.path, hubSize(HUB_ASSET_BYTES)]) : '';
}

export function hubPackageProblem(files: HubFile[]): string {
  const seen = new Set<string>();
  for (const file of files) {
    if (!file || !Number.isSafeInteger(file.size) || file.size < 0 || typeof file.sha256 !== 'string' ||
      !/^[a-f0-9]{64}$/i.test(file.sha256) || seen.has(skillPath(file.path))) {
      throw new Error(t('SkillHub 文件清单无效或包含重复路径。'));
    }
    seen.add(file.path);
  }
  if (!seen.has('SKILL.md')) { return t('缺少根目录下的 SKILL.md。'); }
  for (const file of files) {
    const issue = hubFileProblem(file);
    if (issue) { return issue; }
  }
  if (files.reduce((sum, file) => sum + file.size, 0) > HUB_EXPANDED_BYTES) {
    return t('解压后超过 {0}，请在电脑上查看。', [hubSize(HUB_EXPANDED_BYTES)]);
  }
  return '';
}

export function hubRequirements(item: HubEntry, files: HubFile[]): string[] {
  const labels: string[] = [];
  if (files.some((file) => file.path.startsWith('scripts/') && !!linuxFileLanguage(file.path))) {
    labels.push(t('含 Linux 脚本'));
  } else if (files.some((file) => file.path.startsWith('scripts/') || !!linuxFileLanguage(file.path))) {
    labels.push(t('需核对脚本环境'));
  }
  if (item.needsKey) { labels.push(t('需要 API Key')); }
  if (item.paid) { labels.push(t('付费技能')); }
  if (files.some((file) => hubBinary(file.path))) { labels.push(t('含附件')); }
  if (!labels.length) { labels.push(t('文本技能')); }
  return labels;
}

export function hubCount(value: number): string {
  const chinese = getLocale() === 'zh-CN';
  const divisor = chinese ? 10000 : value >= 1000000 ? 1000000 : 1000;
  if (value < divisor) { return String(value); }
  return (value / divisor).toFixed(1).replace(/\.0$/, '') + (chinese ? '万' : divisor === 1000 ? 'K' : 'M');
}
