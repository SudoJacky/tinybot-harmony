import { t } from '../model/I18n';
import { MAX_SKILL_REFERENCE, MAX_SKILL_FILES, SkillData, SkillFile, SkillHeader, skillPath,
  parseSkill, readSkillHeader, validSkillName } from '../model/Skills';

const EMPTY_DOCUMENT: string = '---\nname: ""\ndescription: ""\n---\n\n';

// Keep the original header intact, including unknown keys, comments, BOM and line endings.
// Replace only the fields changed in the form. Range ends include YAML block continuations.
function formDocument(source: string, header: SkillHeader, changes: Record<string, string>, body: string): string {
  const prefix = source.slice(0, header.bodyStart);
  const eol = prefix.includes('\r\n') ? '\r\n' : '\n';
  const lines = prefix.split('\n');
  const end = prefix.endsWith('\n') ? lines.length - 2 : lines.length - 1;
  const keys = Object.keys(changes).sort((a, b) => (header.ranges[b]?.start ?? end) - (header.ranges[a]?.start ?? end));
  for (const key of keys) {
    const range = header.ranges[key];
    const field = key + ': ' + changes[key];
    if (!range) { lines[end] = field + eol + lines[end]; continue; }
    const line = lines[range.start];
    lines.splice(range.start, range.end - range.start + 1, field + range.comment + (line.endsWith('\r') ? '\r' : ''));
  }
  const beforeBody = lines.join('\n');
  const gap = source.slice(header.bodyStart).match(/^\r?\n/)?.[0] || '';
  return beforeBody + (!prefix.endsWith('\n') && body ? eol : '') + gap + body;
}

@Observed
export class SkillEditorViewModel {
  originalName: string = '';
  savedName: string = '';
  sourceText: string = EMPTY_DOCUMENT;
  sourceMode: boolean = false;
  name: string = '';
  description: string = '';
  body: string = '';
  manualOnly: boolean = false;
  files: SkillFile[] = [];
  referencePath: string = '';
  referenceText: string = '';
  editingPath: string = '';
  referenceError: string = '';
  error: string = '';
  invalidField: string = '';
  private original?: SkillData;
  private formSource: string = EMPTY_DOCUMENT;
  private header: SkillHeader = readSkillHeader(EMPTY_DOCUMENT);
  private initialName: string = '';

  reset(skill?: SkillData): void {
    this.original = skill;
    this.savedName = '';
    this.originalName = skill?.name || '';
    this.files = skill ? skill.files.slice() : [];
    this.beginReference();
    this.importDocument(skill?.document || EMPTY_DOCUMENT);
  }

  importDocument(text: string): void {
    this.clearError();
    this.sourceText = text;
    this.sourceMode = true;
    if (!this.original && !this.sourceText) { this.sourceText = EMPTY_DOCUMENT; }
    try {
      this.header = readSkillHeader(this.sourceText);
      const fields = this.header.fields;
      const declared = fields['name'] || '';
      const old = this.original;
      const unchanged = old?.source?.hub && declared === readSkillHeader(old.document).fields['name'];
      this.initialName = unchanged ? old!.name : declared;
      this.name = this.initialName;
      this.description = fields['description'] || '';
      this.manualOnly = fields['disable-model-invocation'] === 'true';
      this.body = this.sourceText.slice(this.header.bodyStart).replace(/^\r?\n/, '');
    } catch (error) {
      this.error = (error as Error).message;
      this.invalidField = 'skill-document';
      return;
    }
    this.formSource = this.sourceText;
    this.sourceMode = false;
  }

  switchSource(raw: boolean): void {
    if (raw === this.sourceMode) { return; }
    this.clearError();
    if (raw) {
      const text = this.document;
      this.sourceText = !this.original && text === EMPTY_DOCUMENT ? '' : text;
      this.sourceMode = true;
    } else {
      // Viewing generated YAML must not make it the new editing baseline.
      if (!this.original && !this.sourceText) { this.sourceText = EMPTY_DOCUMENT; }
      if (this.sourceText === this.renderForm()) { this.sourceMode = false; }
      else { this.importDocument(this.sourceText); }
    }
  }

  get document(): string { return this.sourceMode ? this.sourceText : this.renderForm(); }

  private renderForm(): string {
    const fields = this.header.fields;
    const changes: Record<string, string> = {};
    if (this.initialName !== this.name) {
      changes['name'] = validSkillName(this.name) ? this.name : JSON.stringify(this.name);
    }
    if ((fields['description'] || '') !== this.description) { changes['description'] = JSON.stringify(this.description); }
    if ((fields['disable-model-invocation'] === 'true') !== this.manualOnly) {
      changes['disable-model-invocation'] = this.manualOnly ? 'true' : 'false';
    }
    return formDocument(this.formSource, this.header, changes, this.body);
  }

  get documentChanged(): boolean {
    if (!this.original && this.sourceMode && !this.sourceText) { return false; }
    return this.document !== (this.original?.document || EMPTY_DOCUMENT);
  }

  get hasChanges(): boolean {
    const original = this.original?.files || [];
    return this.documentChanged || this.files.length !== original.length ||
      this.files.some((file, index) => file.path !== original[index].path || file.content !== original[index].content ||
        file.asset?.sha256 !== original[index].asset?.sha256) || this.referenceChanged;
  }

  clearError(): void {
    this.error = '';
    this.invalidField = '';
  }

  validate(skills: SkillData[]): boolean {
    this.clearError();
    if (this.referenceChanged) {
      this.error = t('请先保存或取消本次文件编辑。');
      return false;
    }
    if (!this.sourceMode) {
      if (!validSkillName(this.name)) {
        this.invalidField = 'skill-name';
        this.error = this.name.trim() ? t('技能名最多 128 字符，支持中英文、数字、点、连字符和下划线。') : t('请输入调用名。');
      } else if (!this.description.trim() || this.description.length > 8192) {
        this.invalidField = 'skill-description';
        this.error = this.description.trim() ? t('技能简介需要 1 至 8192 字符。') : t('请描述何时使用这项技能。');
      } else if (!this.body.trim()) {
        this.invalidField = 'skill-body';
        this.error = t('请填写技能的工作步骤。');
      }
      if (this.error) { return false; }
    }
    try {
      const source = this.original?.source;
      const parsed = parseSkill(this.document, source?.hub);
      const name = source?.alias && this.original && parseSkill(this.original.document, source.hub).name === parsed.name ?
        source.alias : parsed.name;
      this.savedName = name;
      if (skills.some((skill) => skill.name === name && name !== this.originalName)) {
        this.invalidField = this.sourceMode ? 'skill-document' : 'skill-name';
        this.error = t('已有同名技能，请换一个调用名。');
      }
    } catch (error) {
      this.invalidField = this.sourceMode ? 'skill-document' : 'skill-body';
      this.error = (error as Error).message;
    }
    return !this.error;
  }

  beginReference(file?: SkillFile): void {
    this.editingPath = file?.path || '';
    this.referencePath = this.editingPath;
    this.referenceText = file?.content || '';
    this.referenceError = '';
  }

  get referenceChanged(): boolean {
    const current = this.editingPath ? this.files.find((file) => file.path === this.editingPath) : undefined;
    return this.referencePath !== this.editingPath || this.referenceText !== (current?.content || '');
  }

  saveReference(): boolean {
    this.referenceError = '';
    try {
      const path = skillPath(this.referencePath.trim());
      if (path === 'SKILL.md' || this.files.some((file) => file.path === path && path !== this.editingPath)) {
        throw new Error(t('文件名已被占用，请修改相对路径。'));
      }
      if ((!this.editingPath && this.files.length >= MAX_SKILL_FILES) ||
        this.referenceText.length > MAX_SKILL_REFERENCE || this.referenceText.includes('\u0000')) {
        throw new Error(t('最多添加 {0} 个参考文件，每个文件最多 {1} 字符，且必须是文本。', [MAX_SKILL_FILES, MAX_SKILL_REFERENCE]));
      }
      const next: SkillFile = { path: path, content: this.referenceText };
      this.files = this.editingPath ? this.files.map((file) => file.path === this.editingPath ? next : file) :
        this.files.concat([next]);
      this.beginReference();
      this.clearError();
      return true;
    } catch (error) {
      this.referenceError = (error as Error).message;
      return false;
    }
  }
}
