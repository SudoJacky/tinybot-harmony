import { copyData } from '../model/DataCopy';
import { ToolFailure, parseToolArguments } from '../model/ToolFailure';
import { t } from '../model/I18n';
import { ToolCall, ToolDefinition } from '../model/Agent';
import { SKILL_PAGE_THRESHOLD, SkillData, SkillSource, SkillFile, skillPath, skillSourceForTools } from '../model/Skills';
import { AgentTools } from './AgentLoop';
import { Cancellation } from './Cancellation';
import { builtinSkillInfo, skillPathPage } from '../model/SkillReferences';
import { USER_GUIDE_PAGES } from '../model/BuiltinSkillCatalog';

interface SkillArguments { name: string; path?: string; offset?: number; limit?: number; fileOffset?: number; }
interface SkillListing { name: string; description: string; enabled: boolean; manualOnly: boolean; source?: SkillSource; }
export type SkillAssetReader = (archive: string, file: SkillFile, signal: Cancellation) => Promise<string>;

export class SkillTools implements AgentTools {
  private skills: SkillData[];
  private live?: () => SkillData[];
  private selected: string;
  private readAsset?: SkillAssetReader;
  private readResource?: (name: string, path: string) => Promise<string>;

  constructor(skills: SkillData[], selected: string = '', live?: () => SkillData[],
    readResource?: (name: string, path: string) => Promise<string>, readAsset?: SkillAssetReader) {
    this.live = live; this.selected = selected;
    this.readResource = readResource;
    this.readAsset = readAsset;
    // Freeze documents as well as visibility for the entire run.
    this.skills = copyData(skills.filter((skill: SkillData) =>
      skill.enabled && (!skill.manualOnly || skill.name === selected)));
  }

  definitions(): ToolDefinition[] {
    if (!this.live && this.skills.length === 0) { return []; }
    const definitions: ToolDefinition[] = [{ type: 'function', executionMode: 'sequential', function: {
      name: 'read_skill', description: '读取已启用 Skill 的指令或随附参考文件。先读取 SKILL.md；结果包含可读取的参考文件路径。只读取资料，不执行脚本。',
      parameters: { type: 'object', properties: {
        'name': { type: 'string', description: 'Skills 目录中的准确名称。' },
        'path': { type: 'string', description: 'Skill 内相对路径，省略时为 SKILL.md。' },
        'fileOffset': { type: 'integer', minimum: 0, description: 'List only reference paths. Start at 0 or use nextFileOffset. Omit path, offset and limit.' },
        'offset': { type: 'integer', minimum: 0, description: 'Zero-based UTF-16 offset. Use the previous nextOffset to continue.' },
        'limit': { type: 'integer', minimum: 1, maximum: 16000, description: 'Maximum characters per page.' }
      }, required: ['name'], additionalProperties: false }
    } }];
    if (this.live) { definitions.push({ type: 'function', executionMode: 'sequential', function: {
      name: 'list_skills', description: '查看最新 Skills 名称、用途、启用状态和安装来源。安装或修改后无需重启。manualOnly 的 Skill 只能由用户通过 /skill:name 显式选择使用。',
      parameters: { type: 'object', properties: {}, required: [], additionalProperties: false }
    } }); }
    return definitions;
  }

  async execute(call: ToolCall, cancellation: Cancellation): Promise<string> {
    cancellation.check();
    if (call.function.name === 'list_skills') {
      return JSON.stringify((this.live ? this.live() : this.skills).map((item): SkillListing => { return {
        name: item.name, description: item.description, enabled: item.enabled, manualOnly: item.manualOnly, source: skillSourceForTools(item)
      }; }));
    }
    if (call.function.name !== 'read_skill') { throw new ToolFailure('TOOL_UNAVAILABLE', t("不支持的 Skill 工具。"), 'check_available_tools'); }
    const args = parseToolArguments(call.function.arguments) as SkillArguments;
    if (!args || Array.isArray(args) || typeof args.name !== 'string' ||
      (args.path !== undefined && typeof args.path !== 'string') ||
      (args.offset !== undefined && (!Number.isSafeInteger(args.offset) || args.offset < 0)) ||
      (args.limit !== undefined && (!Number.isSafeInteger(args.limit) || args.limit < 1 || args.limit > 16000)) ||
      (args.fileOffset !== undefined && (!Number.isSafeInteger(args.fileOffset) || args.fileOffset < 0 ||
        args.path !== undefined || args.offset !== undefined || args.limit !== undefined)) ||
      Object.keys(args).some((key: string) => !['name', 'path', 'offset', 'limit', 'fileOffset'].includes(key))) {
      throw new ToolFailure('INVALID_ARGUMENTS', t("read_skill 参数需要 name 和可选的 path。"), 'fix_arguments');
    }
    const skill = (this.live ? this.live() : this.skills).find((item: SkillData) => item.name === args.name &&
      item.enabled && (!item.manualOnly || item.name === this.selected));
    if (!skill) { throw new ToolFailure('TOOL_UNAVAILABLE', t("Skill 未启用或本轮不可用：") + args.name, 'check_available_tools'); }
    if (args.fileOffset !== undefined) { return JSON.stringify(skillPathPage(skill, args.fileOffset)); }
    const path = skillPath(args.path === undefined ? 'SKILL.md' : args.path);
    const builtin = builtinSkillInfo(skill);
    const page = builtin?.userGuide ? USER_GUIDE_PAGES.find((file) => file.path === path) : undefined;
    const resources = builtin?.resources || [];
    const bundled = resources.includes(path);
    const file = skill.files.find((item) => item.path === path);
    let content = path === 'SKILL.md' ? skill.document : page?.content ?? file?.content;
    if (file?.asset) {
      if (file.asset.binary) {
        return JSON.stringify({ name: skill.name, path: path, kind: 'binary_attachment', bytes: file.asset.size,
          sha256: file.asset.sha256, next: 'The user can export this attachment from My skills. It cannot be read as text.' });
      }
      if (!this.readAsset || !skill.source?.archive) { throw new Error(t('本机缺少附件，请在“我的技能”中恢复。')); }
      const asset: Promise<string> = this.readAsset(skill.source.archive, file, cancellation);
      content = await asset;
      cancellation.check();
    }
    if (bundled) {
      if (!this.readResource) { throw new Error('Bundled Skill resource reader unavailable'); }
      content = await this.readResource(skill.name, path);
      cancellation.check();
    }
    if (content === undefined) { throw new ToolFailure('NOT_FOUND', t("Skill 参考文件尚未导入：") + path, 'check_resource'); }
    const paged = bundled || page !== undefined || content.length > SKILL_PAGE_THRESHOLD || args.offset !== undefined || args.limit !== undefined;
    const offset = args.offset ?? 0;
    let end = paged ? Math.min(offset + (args.limit ?? 12000), content.length) : content.length;
    if (end > offset && /[\uDC00-\uDFFF]/.test(content.charAt(end))) { end += end === offset + 1 ? 1 : -1; }
    const references = path === 'SKILL.md' && offset === 0 ? skillPathPage(skill) : undefined;
    return JSON.stringify({ name: skill.name, path: path, content: content.slice(offset, end),
      files: references?.files, nextFileOffset: references?.nextFileOffset, totalChars: paged ? content.length : undefined,
      nextOffset: end < content.length ? end : undefined, kind: path === 'SKILL.md' ? 'skill_instructions' : 'reference_data' });
  }
}
