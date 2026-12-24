import { getLocale, t } from '../model/I18n';
import { HubIdentity, SkillData, SkillFile, hubLink, MAX_SKILL_TEXT, parseSkill, validHubIdentity, validateExtensions } from '../model/Skills';
import { HubCategory, HubEntry, HubFile, HubPage, HubPreview, HubReview, hubIdentity, hubNamespace, hubPackageProblem,
  hubFileProblem } from '../model/SkillHub';
import { ToolFailure } from '../model/ToolFailure';
import { Cancellation } from './Cancellation';

interface Labels { requires_api_key?: string; pricing_type?: string; }
interface Namespace { handle: string; }
interface Publisher { name: string; }
interface Listing {
  namespace?: Namespace;
  publisher?: Publisher;
  slug: string; name: string; ownerName: string; version: string; description?: string; description_zh?: string;
  category: string; downloads: number; stars: number; labels?: Labels;
}
interface Listings { code: number; data: ListingData; }
interface ListingData { total: number; skills: Listing[]; }
interface Category { key: string; name: string; nameEn: string; active: boolean; sortOrder: number; }
interface Categories { items: Category[]; }
interface Stats { downloads: number; stars: number; }
interface Descriptor {
  slug: string; displayName: string; category: string; summary?: string; summary_zh?: string; stats: Stats; labels?: Labels;
}
interface Release { version: string; changelog?: string; }
interface Author { handle: string; displayName: string; }
interface Details { namespace?: Namespace; publisher?: Publisher; skill: Descriptor; latestVersion: Release; owner: Author; }
interface Manifest { namespace?: Namespace; files: HubFile[]; count: number; version: string; }
interface ReviewItem { userReason?: string; }
interface Trust extends ReviewItem { items?: Record<string, ReviewItem>; }
interface Dimensions { trust?: Trust; }
interface Evaluation { dimensions: Dimensions; userSummary?: string; }

export type HubRead = (path: string, signal: Cancellation) => Promise<string>;
export interface HubContent { bytes: ArrayBuffer; text?: string; }
export type HubProgress = (count: number, path: string) => void;
export interface HubPackages {
  install(item: HubIdentity, files: HubFile[], skill: SkillData, signal: Cancellation, progress?: HubProgress): Promise<void>;
  local(archive: string, file: SkillFile, signal: Cancellation): Promise<HubContent>;
  remote(item: HubIdentity, file: HubFile, signal: Cancellation): Promise<HubContent>;
  available(id: string): Promise<boolean>;
  remove(id: string): Promise<void>;
  restore(id: string, item: HubIdentity, files: SkillFile[], signal: Cancellation, progress?: HubProgress): Promise<void>;
}
export const HUB_PAGE_SIZE: number = 20;
export interface HubFilters { hidePaid: boolean; noKey: boolean; }

function invalidResponse(): ToolFailure {
  return new ToolFailure('INVALID_RESPONSE', t('SkillHub 返回的数据格式不正确。'), 'inspect_service');
}

function clean(value?: string): string { return typeof value === 'string' ? value.trim() : ''; }

function entry(item: Listing): HubEntry {
  if (!item || typeof item.slug !== 'string' || !item.slug || typeof item.ownerName !== 'string' ||
    typeof item.version !== 'string' || !Number.isSafeInteger(item.downloads) || !Number.isSafeInteger(item.stars)) {
    throw invalidResponse();
  }
  const description = getLocale() === 'zh-CN' ? clean(item.description_zh) : clean(item.description);
  return { slug: item.slug, owner: item.ownerName, author: clean(item.publisher?.name) || item.ownerName,
    namespace: clean(item.namespace?.handle) || undefined, version: item.version,
    title: clean(item.name) || item.slug, summary: description || clean(item.description) || clean(item.description_zh),
    downloads: item.downloads, stars: item.stars, category: clean(item.category),
    paid: item.labels?.pricing_type === 'paid' || item.labels?.pricing_type === 'alipay',
    needsKey: item.labels?.requires_api_key === 'true' };
}

function base(item: HubIdentity): string {
  if (!validHubIdentity(item)) { throw new Error(t('SkillHub 来源信息无效。')); }
  return 'v1/skills/' + encodeURIComponent(item.slug);
}

// The API mixes enveloped search results with unwrapped versioned resources.
// Only the fixed-origin transport handles redirects and digest verification.
export class SkillHub {
  private read: HubRead;
  readonly packages: HubPackages;
  constructor(read: HubRead, packages: HubPackages) { this.read = read; this.packages = packages; }

  private async json(path: string, signal: Cancellation): Promise<Object> {
    signal.check();
    const response: Promise<string> = this.read(path, signal);
    const body = await response;
    signal.check();
    try {
      const data = JSON.parse(body) as Object;
      if (data && typeof data === 'object' && !Array.isArray(data)) { return data; }
    } catch (_) { throw invalidResponse(); }
    throw invalidResponse();
  }

  async categories(signal: Cancellation): Promise<HubCategory[]> {
    const data = await this.json('v1/categories', signal) as Categories;
    if (!Array.isArray(data.items) || data.items.some((item) => !item || !clean(item.key) || !clean(item.name))) {
      throw invalidResponse();
    }
    return data.items.filter((item) => item.active).sort((a, b) =>
      Number(a.key === 'pay-skill') - Number(b.key === 'pay-skill') || a.sortOrder - b.sortOrder)
      .map((item): HubCategory => ({ key: item.key, name: item.key === 'pay-skill' ? t('付费技能') :
        getLocale() === 'en' ? clean(item.nameEn) || item.name : item.name }));
  }

  async search(keyword: string, category: string, sort: string, page: number, signal: Cancellation,
    pageSize: number = HUB_PAGE_SIZE, options?: HubFilters): Promise<HubPage> {
    const labels: string[] = [];
    if (options?.hidePaid) { labels.push('pricing_type:!paid', 'pricing_type:!alipay'); }
    if (options?.noKey) { labels.push('requires_api_key:false'); }
    const path = 'skills?sortBy=' + encodeURIComponent(sort) + '&order=desc&page=' + page + '&pageSize=' + pageSize +
      (keyword.trim() ? '&keyword=' + encodeURIComponent(keyword.trim()) : '') +
      (category ? '&category=' + encodeURIComponent(category) : '') +
      (labels.length ? '&labels=' + encodeURIComponent(labels.join(',')) : '');
    const result = await this.json(path, signal) as Listings;
    if (result.code !== 0 || !result.data || !Array.isArray(result.data.skills) ||
      !Number.isSafeInteger(result.data.total) || result.data.total < 0) { throw invalidResponse(); }
    return { total: result.data.total, entries: result.data.skills.map((item) => entry(item)) };
  }

  async detail(item: HubIdentity, signal: Cancellation): Promise<HubEntry> {
    const data = await this.json(base(item) + hubNamespace(item, true), signal) as Details;
    const skill = data.skill;
    if (!skill?.stats || !data.latestVersion || !data.owner) { throw invalidResponse(); }
    const info = entry({ slug: skill.slug, namespace: data.namespace, publisher: data.publisher, name: skill.displayName, description: skill.summary, description_zh: skill.summary_zh,
      ownerName: data.owner.handle, version: data.latestVersion.version, category: skill.category,
      downloads: skill.stats.downloads, stars: skill.stats.stars, labels: skill.labels });
    if (!validHubIdentity(info) || info.slug !== item.slug || info.owner !== item.owner ||
      (item.namespace && info.namespace !== item.namespace)) {
      throw new Error(t('SkillHub 详情与所选技能的作者或标识不一致，已停止加载。'));
    }
    info.author = clean(data.publisher?.name) || clean(data.owner.displayName) || info.owner;
    info.changelog = clean(data.latestVersion.changelog);
    return info;
  }

  async review(item: HubIdentity, signal: Cancellation): Promise<HubReview> {
    try {
      const data = await this.json(base(item) + '/evaluation' + hubNamespace(item, true), signal) as Evaluation;
      if (!data.dimensions) { throw invalidResponse(); }
      const trust = data.dimensions.trust;
      return { scan: clean(trust?.items?.['scan']?.userReason) || clean(trust?.userReason), summary: clean(data.userSummary) };
    } catch (error) {
      if ((error as ToolFailure).details?.httpStatus === 404) { return { scan: '', summary: '' }; }
      throw error as Error;
    }
  }

  async preview(info: HubEntry, signal: Cancellation): Promise<HubPreview> {
    signal.check();
    if (info.paid) {
      return { entry: info, files: [], document: '', name: '', problem: t('暂不支持安装付费技能。') };
    }
    const data = await this.json(base(info) + '/files?version=' + encodeURIComponent(info.version) + hubNamespace(info), signal) as Manifest;
    if (data.version !== info.version || (info.namespace && data.namespace?.handle !== info.namespace) ||
      !Array.isArray(data.files) || data.files.length !== data.count) { throw invalidResponse(); }
    const preview: HubPreview = { entry: info, files: data.files, document: '', name: '',
      problem: hubPackageProblem(data.files) };
    const main = data.files.find((file) => file.path === 'SKILL.md');
    if (main && !hubFileProblem(main)) {
      try { preview.document = await this.file(info, main, signal); }
      catch (error) {
        if ((error as ToolFailure).code !== 'UNSUPPORTED_CONTENT') { throw error as Error; }
        preview.problem = (error as Error).message;
        return preview;
      }
      try { preview.name = parseSkill(preview.document, info).name; }
      catch (error) { preview.problem = preview.problem || (error as Error).message; }
    }
    return preview;
  }

  async file(item: HubIdentity, file: HubFile, signal: Cancellation): Promise<string> {
    signal.check();
    const issue = hubFileProblem(file);
    if (issue) { throw new Error(issue); }
    const content = (await this.packages.remote(item, file, signal)).text;
    signal.check();
    if (content === undefined) {
      throw new ToolFailure('UNSUPPORTED_CONTENT', t('文件不是 UTF-8 文本。') + ' ' + file.path, 'use_supported_source');
    }
    if (file.path === 'SKILL.md' && content.length > MAX_SKILL_TEXT) {
      throw new ToolFailure('UNSUPPORTED_CONTENT', t('{0} 超过 {1} 字符限制。', [file.path, MAX_SKILL_TEXT]), 'use_supported_source');
    }
    return content;
  }

  async download(preview: HubPreview, signal: Cancellation, progress?: HubProgress, localName?: string): Promise<SkillData> {
    signal.check();
    if (preview.problem) { throw new Error(preview.problem); }
    const info = preview.entry;
    if (info.paid) { throw new Error(t('暂不支持安装付费技能。')); }
    const problem = hubPackageProblem(preview.files);
    if (problem) { throw new Error(problem); }
    const skill = parseSkill(preview.document, info);
    skill.source = { url: hubLink(info), installedAt: Date.now(), modified: false, title: info.title, category: info.category,
      hub: hubIdentity(info) };
    if (localName && skill.name !== localName) { skill.name = localName; skill.source.alias = localName; }
    progress?.(1, 'SKILL.md');
    signal.check();
    try {
      if (preview.files.length > 1) { await this.packages.install(info, preview.files, skill, signal, progress); }
      signal.check();
      validateExtensions({ webEnabled: true, skills: [skill] });
      return skill;
    } catch (error) {
      if (skill.source.archive) { await this.packages.remove(skill.source.archive); }
      throw error as Error;
    }
  }
}
