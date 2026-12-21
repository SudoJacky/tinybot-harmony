import { t } from '../model/I18n';
import { McpServer } from '../model/Productivity';
import { blankMcp, checkMcpDraft, McpDraft, McpEdit, mcpJson, McpPair, parseMcpJson, MCP_MASK } from '../model/McpConfig';

export interface McpRow extends McpPair { id: string; }

@Observed
export class McpForm {
  name: string;
  type: string;
  url: string;
  auth: string;
  token: string;
  command: string;
  cwd: string;
  enabled?: boolean;
  headers: McpRow[];
  args: McpRow[];
  env: McpRow[];
  pass: McpRow[];
  private serial: number = 0;

  constructor(draft: McpDraft) {
    this.name = draft.name;
    this.type = draft.type;
    this.url = draft.url;
    this.auth = draft.auth;
    this.token = draft.token;
    this.command = draft.command;
    this.cwd = draft.cwd;
    this.enabled = draft.enabled;
    this.headers = draft.headers.map((pair) => this.row(pair.key, pair.value));
    this.args = draft.args.map((value) => this.row('', value));
    this.env = draft.env.map((pair) => this.row(pair.key, pair.value));
    this.pass = draft.envPassthrough.map((value) => this.row('', value));
  }

  private row(key: string, value: string): McpRow {
    return { id: String(++this.serial), key: key, value: value };
  }

  rows(kind: string): McpRow[] {
    if (kind === 'header') { return this.headers; }
    if (kind === 'arg') { return this.args; }
    return kind === 'env' ? this.env : this.pass;
  }

  private updateRows(kind: string, rows: McpRow[]): void {
    if (kind === 'header') { this.headers = rows; }
    else if (kind === 'arg') { this.args = rows; }
    else if (kind === 'env') { this.env = rows; }
    else { this.pass = rows; }
  }

  add(kind: string): string {
    const row = this.row('', '');
    this.updateRows(kind, this.rows(kind).concat([row]));
    return row.id;
  }

  remove(kind: string, id: string): void {
    this.updateRows(kind, this.rows(kind).filter((row) => row.id !== id));
  }

  draft(): McpDraft {
    return { name: this.name, type: this.type, enabled: this.enabled, url: this.url, auth: this.auth,
      token: this.token, headers: this.headers.map((row): McpPair => ({ key: row.key, value: row.value })),
      command: this.command, args: this.args.map((row) => row.value), cwd: this.cwd,
      env: this.env.map((row): McpPair => ({ key: row.key, value: row.value })),
      envPassthrough: this.pass.map((row) => row.value) };
  }
}

export interface McpChoice {
  index: number;
  draft: McpDraft;
  target?: McpServer;
  checked: boolean;
  issue: string;
}

function match(draft: McpDraft, servers: McpServer[]): McpServer | undefined {
  const named = servers.filter((server) => server.name === draft.name.trim());
  const endpoint = draft.type === 'http' && draft.url.trim() ? draft.url.trim() : '';
  const matches = named.length ? named : servers.filter((server) => !!endpoint && server.url === endpoint);
  if (matches.length > 1) { throw new Error(t('匹配到多个服务，请从列表中单独编辑。')); }
  return matches[0];
}

function hasMask(draft: McpDraft): boolean {
  return draft.type === 'stdio' ? draft.env.some((pair) => pair.value === MCP_MASK) :
    draft.auth === 'bearer' && draft.token === MCP_MASK || draft.headers.some((pair) => pair.value === MCP_MASK);
}

@Observed
export class McpEditorViewModel {
  json: boolean = false;
  text: string = '';
  forms: McpForm[] = [new McpForm(blankMcp())];
  current: number = 0;
  choices: McpChoice[] = [];
  issue: string = '';
  error: string = '';
  count: number = 0;
  loading: boolean = false;
  loadFailed: boolean = false;
  dirty: boolean = false;
  editing: string = '';
  private servers: McpServer[] = [];
  private initial: string = '';
  private generated: string = '';
  private imported: boolean = false;

  start(servers: McpServer[], id: string = '', draft: McpDraft = blankMcp()): void {
    this.loadFailed = false;
    this.servers = servers;
    this.editing = id;
    this.choices = [];
    this.dirty = false;
    this.imported = false;
    this.json = false;
    this.current = 0;
    this.generated = '';
    this.text = '';
    this.error = '';
    this.forms = [new McpForm(draft)];
    this.initial = JSON.stringify(this.forms[0].draft());
    this.update([draft]);
  }

  dispose(): void {
    this.current = 0;
    this.dirty = false;
    this.forms = [new McpForm(blankMcp())];
    this.choices = [];
    this.text = '';
    this.generated = '';
    this.initial = '';
    this.servers = [];
    this.count = 0;
  }

  get multiple(): boolean { return this.choices.length > 1; }
  get review(): boolean { return !this.issue && (this.multiple || (!this.editing && !!this.choices[0]?.target)); }

  changed(): void {
    const drafts = this.forms.map((form) => form.draft());
    this.dirty = drafts.length !== 1 || JSON.stringify(drafts[0]) !== this.initial;
    this.error = '';
    this.update(drafts);
  }

  private update(drafts: McpDraft[]): void {
    this.issue = '';
    const names: Set<string> = new Set();
    const choices: McpChoice[] = [];
    const previous = new Map<string, McpChoice>();
    if (this.json) {
      for (const choice of this.choices) { previous.set(choice.draft.name, choice); }
    }
    for (let index = 0; index < drafts.length; index++) {
      const draft = drafts[index];
      const row: McpChoice = { index: index, draft: draft, checked: false, issue: '' };
      try {
        checkMcpDraft(draft);
        const name = draft.name.trim();
        if (names.has(name)) { throw new Error(t('请使用不同的服务名称。')); }
        names.add(name);
        if (this.editing) {
          row.target = this.servers.find((item) => item.id === this.editing);
          if (!row.target) { throw new Error(t('服务列表已变更，请重新打开配置。')); }
        } else if (this.imported) { row.target = match(draft, this.servers); }
        if (hasMask(draft) && (!this.editing || !row.target?.credentialAlias ||
          (draft.type === 'http' ? row.target.url !== draft.url.trim() : row.target.transport !== 'stdio'))) {
          throw new Error(t('连接信息已变更或凭据已隐藏，请重新填写隐藏的值。'));
        }
        if (draft.type === 'http' && draft.auth === 'oauth' &&
          (row.target?.authType !== 'oauth' || row.target.url !== draft.url.trim())) {
          throw new Error(t('请先保存服务，再从列表中进行 OAuth 登录。'));
        }
        const old = this.json ? previous.get(draft.name) : this.choices[index];
        const same = !this.json || (old?.draft.url === draft.url && old.draft.type === draft.type);
        const preserved = old && !old.issue && same && old.target?.id === row.target?.id;
        row.checked = preserved && (drafts.length > 1 || !!row.target) ? old.checked : !!this.editing || !row.target;
      } catch (error) { row.issue = (error as Error).message; }
      choices.push(row);
    }
    this.choices = choices;
    this.count = choices.filter((item) => item.checked).length;
  }

  select(index: number, checked: boolean): void {
    const choices = this.choices.slice();
    const item = choices[index];
    if (!item || item.issue || this.issue) { return; }
    if (checked && item.target) {
      for (const other of choices) {
        if (other.target?.id === item.target.id) { other.checked = false; }
      }
    }
    item.checked = checked;
    this.choices = choices;
    this.count = choices.filter((row) => row.checked).length;
  }

  showJson(): void {
    if (this.json) { return; }
    try {
      const drafts = this.forms.map((form) => form.draft());
      const empty = !this.editing && !this.dirty && !this.forms[0].name;
      this.text = empty ? '' : mcpJson(drafts);
      this.generated = this.text;
      this.json = true;
      this.issue = ''; this.error = '';
      if (empty) { this.choices = []; this.count = 0; }
    } catch (error) { this.error = (error as Error).message; }
  }

  input(text: string): void {
    this.text = text;
    this.error = '';
    this.dirty = true;
    this.imported = true;
    if (!text.trim()) { this.choices = []; this.count = 0; this.issue = ''; return; }
    try {
      const drafts = parseMcpJson(text);
      if (this.editing && drafts.length !== 1) { throw new Error(t('编辑时只能配置一个服务。批量导入请从添加入口打开。')); }
      if (this.editing && !drafts[0].name) { drafts[0].name = this.servers.find((item) => item.id === this.editing)?.name || ''; }
      this.update(drafts);
    } catch (error) {
      // While a JSON edit is incomplete, keep the last choices for recovery but disable all writes.
      this.count = 0;
      this.issue = (error as Error).message;
    }
  }

  discardJson(): void {
    this.json = false;
    this.text = ''; this.generated = '';
    this.changed();
  }

  showForm(): void {
    if (!this.json || this.issue) { return; }
    if (this.text.trim() && this.text !== this.generated) {
      this.forms = this.choices.map((choice) => new McpForm(choice.draft));
    } else if (!this.choices.length) { this.update(this.forms.map((form) => form.draft())); }
    this.current = Math.min(this.current, this.forms.length - 1);
    this.json = false;
    this.text = ''; this.generated = ''; this.error = '';
  }

  format(): void {
    if (this.issue || !this.text.trim()) { return; }
    this.text = JSON.stringify(JSON.parse(this.text) as Object, null, 2);
  }

  edits(): McpEdit[] {
    if (this.issue) { return []; }
    return this.choices.filter((row) => row.checked && !row.issue)
      .map((row): McpEdit => ({ id: row.target?.id, draft: row.draft }));
  }

  exportText(): string { return mcpJson(this.edits().map((row) => row.draft), true); }
}
