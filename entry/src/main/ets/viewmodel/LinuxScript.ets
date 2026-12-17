import { LINUX_LANGUAGES, linuxExtension, linuxFileLanguage, linuxLanguageLabel } from '../model/LinuxLanguage';
import { t } from '../model/I18n';
import lazy { BUILTIN_SKILL_DOCUMENTS } from '../model/BuiltinSkillCatalog';
import { LinuxJob } from '../services/LinuxRuntime';
import { linuxProjectDirectory, linuxTransferPaths, validateLinuxArgs } from '../services/LinuxJobConfig';
import { highlightCode } from '../model/CodeHighlight';
import { MarkdownSpan } from '../model/Markdown';

export const SCRIPT_LIMIT: number = 32768;

export function scriptLineLabel(source: string): string {
  const count = source.split('\n').length;
  return count === 1 ? t('1 行') : t('{0} 行', [count]);
}

// Tokenize before splitting so multi-line strings retain their colour.
export function scriptLines(source: string, language: string): MarkdownSpan[][] {
  const lines: MarkdownSpan[][] = [[]];
  for (const token of highlightCode(source, language)) {
    const parts = token.text.split('\n');
    for (let i = 0; i < parts.length; i++) {
      if (i > 0) { lines.push([]); }
      if (parts[i]) { lines[lines.length - 1].push({ text: parts[i], kind: token.kind, url: '' }); }
    }
  }
  return lines;
}

function fileLines(value: string): string[] {
  return value.split('\n').map((line: string) => line.trim()).filter((line: string) => !!line);
}

function fileList(paths?: string[]): string {
  if (paths === undefined) { return ''; }
  if (!Array.isArray(paths) || paths.some((path: string) => typeof path !== 'string' || !path ||
    path !== path.trim() || /[\r\n]/.test(path))) {
    throw new Error(t('请检查脚本的输入和输出路径。'));
  }
  return paths.join('\n');
}

export interface ScriptSource {
  projectFiles?: boolean;
  language?: string;
  source?: string;
  script?: string;
  skill?: string;
  action?: string;
  args?: Object;
  inputPath?: string;
  outputPath?: string;
  inputPaths?: string[];
  outputPaths?: string[];
}

@Observed
export class LinuxScript {
  language: string = 'python';
  source: string = '';
  path: string = '';
  parameters: string = '';
  inputs: string = '';
  outputs: string = '';
  // Single-file calls use /work/input and /work/output. Changing these to
  // one-element lists would silently change the paths visible to the script.
  singleInput: boolean = false;
  projectFiles: boolean = true;
  private projectEntry: string = '';
  singleOutput: boolean = false;
  savedPath: string = '';
  savedSource: string = '';
  version: string | null = null;
  saving: boolean = false;
  error: string = '';
  filesOpen: boolean = false;
  inputHint: string = '';
  section: string = '';
  toolId: string = '';
  webExample: boolean = false;
  webHost: string = '8080';
  webGuest: string = '8000';

  static fromCommand(command: ScriptSource, entry?: LinuxScript, manualPath: string = ''): LinuxScript {
    const script = entry ?? new LinuxScript();
    if (!entry) {
      if (typeof command.source !== 'string' || !command.source.trim() ||
        (!command.language || !LINUX_LANGUAGES.includes(command.language))) {
        throw new Error(t('记录中没有可编辑的脚本。'));
      }
      script.language = command.language;
      script.source = command.source;
      script.path = manualPath;
      if (command.projectFiles !== undefined) { script.projectEntry = manualPath; }
    }
    script.parameters = command.args === undefined ? '' : JSON.stringify(command.args);
    script.singleInput = command.inputPath !== undefined;
    script.projectFiles = command.projectFiles ?? (!script.singleInput && command.inputPaths === undefined);
    script.singleOutput = command.outputPath !== undefined;
    if ((script.singleInput && command.inputPaths !== undefined) || (script.singleOutput && command.outputPaths !== undefined)) {
      throw new Error(t('请检查脚本的输入和输出路径。'));
    }
    script.inputs = fileList(command.inputPath !== undefined ? [command.inputPath] : command.inputPaths);
    script.outputs = fileList(command.outputPath !== undefined ? [command.outputPath] : command.outputPaths);
    return script;
  }

  static fromFile(path: string, source: string, version: string): LinuxScript {
    const script = new LinuxScript();
    script.language = linuxFileLanguage(path);
    if (!script.language) { throw new Error(t('文件扩展名应与脚本语言一致。')); }
    script.source = source;
    script.path = path;
    script.saved(path, source, version);
    return script;
  }

  saved(path: string, source: string, version: string): void {
    this.projectEntry = path;
    this.version = version;
    this.savedPath = path;
    this.savedSource = source;
  }

  dirty(): boolean { return this.source !== this.savedSource || this.path !== this.savedPath; }

  hasDraft(): boolean { return this.dirty() || this.fileCount() > 0 || !!this.parameters.trim(); }

  assistantPrompt(): string {
    if (!this.source.trim()) {
      return t('帮我编写一段在 Linux 沙盒中运行的 {0} 脚本，需求是', [linuxLanguageLabel(this.language)]) + ' ';
    }
    if (this.version !== null && this.savedPath && !this.dirty()) {
      const prompt = t('请帮我检查工作区里的脚本 {0}。', [JSON.stringify(this.savedPath)]);
      const inputs = this.configError('inputs') ? '' : this.inputFiles().map((path: string) => JSON.stringify(path)).join(', ');
      return prompt + (inputs ? '\n' + t('输入文件') + ' ' + inputs : '') + '\n';
    }
    return linuxQuote(t('帮我检查这段脚本，给出修改后的完整代码。'),
      this.source, this.language === 'shell' ? 'sh' : this.language);
  }

  showCode(): void {
    this.filesOpen = false;
    this.inputHint = '';
    this.toolId = '';
    this.section = '';
    this.error = '';
  }

  // Opening the same saved entry from the workspace should keep the inputs,
  // ports and parameters already chosen for this draft.
  sameSavedEntry(other: LinuxScript): boolean {
    return this.version !== null && this.version === other.version && this.savedPath === other.savedPath &&
      this.source === other.source && !this.dirty() && !other.hasDraft();
  }

  sameJob(other: LinuxScript): boolean {
    if ((other.path && this.path !== other.path) || this.source !== other.source || this.language !== other.language) { return false; }
    // The receipt stores parsed arguments and trimmed paths. Preserve the user's
    // formatting and saved file version when it represents the same request.
    try { return JSON.stringify(this.job()) === JSON.stringify(other.job()); }
    catch (_) { return false; } // An invalid draft still needs the replacement prompt.
  }

  destination(): string { return this.path.trim() || ('main' + linuxExtension(this.language)); }

  rename(path: string): void {
    this.path = path;
    const language = linuxFileLanguage(path.trim());
    if (language && language !== this.language) {
      this.language = language;
      this.webExample = false;
    }
    this.error = '';
  }

  inputDirectory(): string {
    return this.projectDirectory() || this.savedPath.split('/').slice(0, -1).join('/');
  }

  projectDirectory(): string {
    return !this.singleInput && this.path.trim() === this.projectEntry ? linuxProjectDirectory(this.projectEntry) : '';
  }

  autoDirectory(): string { return this.projectFiles ? this.projectDirectory() : ''; }

  writeVersion(path: string): string | null {
    if (linuxFileLanguage(path) !== this.language) {
      throw new Error(t('文件扩展名应与脚本语言一致。'));
    }
    return path === this.savedPath ? this.version : null;
  }

  chooseLanguage(language: string): void {
    if (language !== this.language && LINUX_LANGUAGES.includes(language)) {
      this.webExample = false;
      this.language = language;
      if (linuxFileLanguage(this.path)) {
        const stem = this.path.slice(0, this.path.lastIndexOf('.'));
        const restore = linuxFileLanguage(this.savedPath) === language && this.savedPath.slice(0, this.savedPath.lastIndexOf('.')) === stem;
        this.path = restore ? this.savedPath : stem + linuxExtension(language);
      }
    }
  }

  example(csv: boolean = false): void {
    if (this.source) { return; }
    this.webExample = false;
    if (csv && this.language === 'python' && !this.fileCount() && !this.singleOutput) {
      if (!this.path && !this.savedPath) { this.path = 'export.py'; }
      this.singleOutput = true;
      this.outputs = 'report.csv';
      this.source = "from pathlib import Path\n\nfile = Path('output')\n" +
        "rows = ['item,amount',\n        'A,12', 'B,30']\ndata = '\\n'.join(rows) + '\\n'\nfile.write_text(data)\nprint(data, end='')\n";
    } else if (this.language === 'python') {
      if (!this.path && !this.savedPath) { this.path = 'query.py'; }
      this.source = "import sqlite3 as sql\n\ndb = sql.connect(':memory:')\nquery = 'SELECT 6 * 7'\n" +
        'rows = db.execute(query)\nprint(rows.fetchone()[0])\ndb.close()\n';
    } else if (this.language === 'javascript') {
      if (!this.path && !this.savedPath) { this.path = 'runtime.js'; }
      this.source = "const os = process.getBuiltinModule('os');\n\nconsole.log(process.version, os.arch());\n" +
        "console.log('Free memory:', Math.round(os.freemem() / 1048576), 'MiB');\n";
    } else if (this.language === 'tsx') {
      this.insertWebExample('palette.tsx');
    } else {
      if (!this.path && !this.savedPath) { this.path = 'system.sh'; }
      this.source = 'printf "Hello from Linux\\n"\npwd\nuname -m\n';
    }
    this.error = '';
  }

  insertWebExample(name: string = 'server.py'): void {
    const language = linuxFileLanguage(name);
    if (!language || this.source || (language !== 'tsx' && this.outputs.trim())) { return; }
    const example = BUILTIN_SKILL_DOCUMENTS.find((item) => item.name === 'linux')?.files.find((file) =>
      file.path === 'references/' + name);
    if (!example) { this.error = t('找不到内置 Web 示例。'); return; }
    this.chooseLanguage(language);
    if (!this.path && !this.savedPath) { this.path = name; }
    this.source = example.content;
    this.webExample = language !== 'tsx';
    this.showCode();
  }

  insertToolExample(): void {
    if (this.source || this.fileCount() || this.parameters.trim()) { return; }
    this.chooseLanguage('python');
    if (!this.path && !this.savedPath) { this.path = 'total.py'; }
    this.source = 'import json, os\n\n' +
      'args = json.loads(\n    os.environ["TINYBOT_ARGS"]\n)\n' +
      'price = args["price"]\n' +
      'total = price * args["count"]\n' +
      'if args["discount"]:\n    total *= 0.9\n\n' +
      'print(json.dumps({\n    "total": round(total, 2)\n}))\n';
    this.parameters = '{\n  "price": 20,\n  "count": 3,\n  "discount": false\n}';
    this.webExample = false;
    this.showCode();
  }

  inputFiles(): string[] { return fileLines(this.inputs); }

  hasInput(path: string): boolean { return this.inputFiles().includes(path); }

  removeInput(path: string): void {
    this.inputs = this.inputFiles().filter((item) => item !== path).join('\n');
    this.error = '';
  }

  isEntry(path: string): boolean {
    if (this.autoDirectory() && path === this.destination()) { return true; }
    if (this.singleInput || (this.language !== 'javascript' && this.language !== 'tsx')) { return false; }
    return path === this.destination();
  }

  oneOutput(): boolean { return this.singleOutput || this.language === 'tsx'; }

  previewPage(): boolean { return this.language === 'tsx' && !this.outputs.trim(); }

  htmlExport(): LinuxScript {
    return this.withOutput(this.outputs.trim() || this.destination().replace(/\.[^./]+$/, '') + '.html');
  }

  withOutput(path: string): LinuxScript {
    const copy = new LinuxScript();
    copy.language = this.language;
    copy.path = this.path;
    copy.source = this.source;
    copy.inputs = this.inputs;
    copy.projectEntry = this.projectEntry;
    copy.projectFiles = this.projectFiles;
    copy.singleInput = this.singleInput;
    copy.parameters = this.parameters;
    copy.singleOutput = true;
    copy.outputs = path;
    return copy;
  }

  addInput(path: string): void {
    this.addInputs([path]);
  }

  addInputs(paths: string[]): void {
    const entries = new Set<string>(fileLines(this.inputs));
    for (const path of paths) {
      if (entries.has(path)) { continue; }
      if (this.singleInput && entries.size) { throw new Error(t('此脚本使用单个输入文件，请先更改输入路径。')); }
      if (path !== path.trim() || /[\r\n]/.test(path)) { throw new Error(t('请检查脚本的输入和输出路径。')); }
      if (this.isEntry(path)) { throw new Error(t('入口脚本无需再添加为输入文件。')); }
      entries.add(path);
    }
    this.inputs = linuxTransferPaths(undefined, Array.from(entries)).join('\n');
    if (this.section !== 'web-files') { this.section = ''; }
    this.filesOpen = true;
  }

  fileCount(): number { return fileLines(this.inputs).length + fileLines(this.outputs).length; }

  private args(): Object | undefined {
    if (!this.parameters.trim()) { return undefined; }
    let args: Object;
    try { args = JSON.parse(this.parameters) as Object; }
    catch (_) { throw new Error(t('参数需要使用 JSON 对象。')); }
    if (!args || Array.isArray(args) || typeof args !== 'object') { throw new Error(t('参数需要使用 JSON 对象。')); }
    validateLinuxArgs(args);
    return args;
  }

  private paths(input: boolean): string[] {
    const paths = fileLines(input ? this.inputs : this.outputs);
    if (!paths.length) { return []; }
    if ((input ? this.singleInput : this.oneOutput()) && paths.length > 1) {
      throw new Error(t('此处只能填写一个文件路径。'));
    }
    if (input && paths.some((path: string) => this.isEntry(path))) {
      throw new Error(t('入口脚本无需再添加为输入文件。'));
    }
    if (!input && this.language === 'tsx' && !/\.html?$/i.test(paths[0])) {
      throw new Error(t('请填写 .html 输出路径，留空可直接预览。'));
    }
    return linuxTransferPaths(undefined, paths, input ? undefined : fileLines(this.inputs));
  }

  configError(field: string): string {
    try {
      if (field === 'args') { this.args(); }
      else { this.paths(field === 'inputs'); }
      return '';
    } catch (error) { return (error as Error).message; }
  }

  invalidConfig(): boolean {
    return !!(this.configError('inputs') || this.configError('outputs') || this.configError('args'));
  }

  job(): LinuxJob {
    if (!this.source.trim() || this.source.length > SCRIPT_LIMIT) { throw new Error(t('脚本需要包含 1 至 32768 个字符。')); }
    // Even when the original command ran in the live terminal, editor runs
    // always go through the isolated workspace queue.
    const job: LinuxJob = { language: this.language, source: this.source, session: 'workspace' };
    if (this.projectDirectory()) { job.projectFiles = this.projectFiles; }
    const args = this.args();
    if (args) { job.args = args; }
    const inputs = this.paths(true);
    const outputs = this.paths(false);
    if (inputs.length) {
      if (this.singleInput) { job.inputPath = inputs[0]; } else { job.inputPaths = inputs; }
    }
    if (outputs.length) {
      if (this.oneOutput()) { job.outputPath = outputs[0]; } else { job.outputPaths = outputs; }
    }
    return job;
  }
}

export interface ScriptInsertion { text: string; cursor: number; selectedEnd?: number; }

function indentScript(text: string, left: number, right: number, remove: boolean): ScriptInsertion {
  const start = text.slice(0, left).lastIndexOf('\n') + 1;
  // A selection ending at column one does not include the next line.
  const last = right > left && text[right - 1] === '\n' ? right - 1 : right;
  const newline = text.indexOf('\n', last);
  const end = newline < 0 ? text.length : newline;
  const lines = text.slice(start, end).split('\n');
  const first = lines[0].length;
  for (let i = 0; i < lines.length; i++) {
    lines[i] = remove ? lines[i].replace(/^(?:\t| {1,4})/, '') : '    ' + lines[i];
  }
  const result = text.slice(0, start) + lines.join('\n') + text.slice(end);
  if (left === right) { return { text: result, cursor: Math.max(start, left + lines[0].length - first) }; }
  return { text: result, cursor: start, selectedEnd: end + result.length - text.length };
}

export function insertScriptKey(text: string, start: number, end: number, key: string): ScriptInsertion {
  const left = Math.max(0, Math.min(text.length, start));
  const right = Math.max(left, Math.min(text.length, end));
  if (key === '←' || key === '→') {
    const forward = key === '→';
    if (right > left) { return { text: text, cursor: forward ? right : left }; }
    let pos = Math.max(0, Math.min(text.length, left + (forward ? 1 : -1)));
    // TextArea uses UTF-16 offsets. Never put the insertion point inside a surrogate pair.
    if (pos > 0 && (text.codePointAt(pos - 1) ?? 0) > 0xffff) { pos += forward ? 1 : -1; }
    return { text: text, cursor: pos };
  }
  if (key === 'Indent' || key === 'Outdent' || (key === 'Tab' && right > left)) {
    return indentScript(text, left, right, key === 'Outdent');
  }
  const pair = ['()', '[]', '{}', '<>', "''", '""', '``'].includes(key);
  const value = pair ? key[0] + text.substring(left, right) + key[1] : key === 'Tab' ? '    ' : key;
  return { text: text.slice(0, left) + value + text.slice(right),
    cursor: left + value.length - (pair && left === right ? 1 : 0) };
}

// Keep a terminal excerpt visibly distinct from the user's request, even if
// its output contains Markdown fences. Never put raw control sequences in chat.
export function linuxQuote(prompt: string, content: string, syntax: string = 'text'): string {
  const clean = content.replace(/\x1B\[[0-?]*[ -/]*[@-~]/g, '').replace(/\r\n?/g, '\n')
    .replace(/[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]/g, '').trimEnd();
  const clipped = clean.length > 8000 ? clean.slice(0, 3800) + '\n… ' + t('已省略部分内容') + ' …\n' + clean.slice(-4000) : clean;
  let size = 3;
  for (const line of clipped.split('\n')) {
    const marker = line.trim();
    if (/^~{3,}$/.test(marker)) { size = Math.max(size, marker.length + 1); }
  }
  const fence = '~'.repeat(size);
  return prompt + '\n\n' + fence + syntax + '\n' + clipped + '\n' + fence;
}
