import { t } from '../model/I18n';
import { McpEdit, McpDraft } from '../model/McpConfig';
import { mergeSavedConfiguration } from '../model/SavedConfiguration';
import { editableMcp, mcpCredential } from './McpCredentials';
import { McpServer, ProductivityData, validateProductivity } from '../model/Productivity';
import { Diagnostics } from '../model/Diagnostics';
import { McpRequest, saveMcpCandidate } from '../model/ResourceManagement';
import { Cancellation } from './Cancellation';
import { CredentialVault } from './ProfileSettings';

// Secrets are accepted only from the native editor, never from a model tool schema.
export interface McpSettingsCommand extends McpRequest {
  edits?: McpEdit[];
  token?: string;
  enabled?: boolean;
  verify?: boolean;
}
export interface McpSettingsResult { id: string; tools: number; warning: string; }
export interface McpSettingsHost {
  current: () => ProductivityData;
  check: () => void;
  prepare: (server: McpServer, request: McpRequest, cancellation: Cancellation) => Promise<McpServer>;
  test: (server: McpServer, cancellation: Cancellation) => Promise<number>;
  commit: (data: ProductivityData, id: string, action: string, previous?: McpServer) => Promise<void>;
}

// Both settings and chat commit configuration before retiring the previous credential.
export class McpSettings {
  private credentials: CredentialVault;
  private createId: () => string;
  private report: (message: string) => void;
  constructor(credentials: CredentialVault, createId: () => string, report: (message: string) => void) {
    this.credentials = credentials; this.createId = createId; this.report = report;
  }
  async execute(request: McpSettingsCommand, host: McpSettingsHost, cancellation: Cancellation): Promise<McpSettingsResult> {
    cancellation.check(); host.check();
    if (request.action === 'save' && request.edits) { return this.saveDrafts(request.edits, host, cancellation); }
    const before = host.current();
    const previous = before.servers.find((item) => item.id === request.id);
    if (request.id && !previous) { throw new Error('MCP server does not exist: ' + request.id); }
    const id = previous?.id || this.createId();
    if (request.action === 'test') {
      if (!previous) { throw new Error('MCP server does not exist.'); }
      return { id: id, tools: await host.test(previous, cancellation), warning: '' };
    }
    let createdAlias = ''; let count = 0;
    try {
      let next: ProductivityData;
      if (request.action === 'save') {
        if (request.auth === 'keep' && (!previous || previous.url !== request.url)) {
          throw new Error('Keeping credentials requires an existing server with the same URL.');
        }
        if (!['none', 'keep', 'bearer', 'oauth'].includes(request.auth || '')) { throw new Error('Invalid MCP authentication mode.'); }
        let server: McpServer = { id: id, name: request.name || '', url: request.url || '',
          enabled: request.enabled === undefined ? true : request.enabled,
          credentialAlias: request.auth === 'keep' ? previous?.credentialAlias || '' : '',
          authType: request.auth === 'keep' ? previous?.authType : undefined };
        saveMcpCandidate(before, server);
        if (request.auth === 'keep' && server.credentialAlias) { await this.credentials.read(server.credentialAlias); }
        if (request.auth === 'bearer' && request.token !== undefined) {
          if (!request.token.trim()) { throw new Error('Bearer token is required.'); }
          createdAlias = 'tinybot-mcp-' + this.createId();
          await this.credentials.write(createdAlias, request.token.trim()); server.credentialAlias = createdAlias;
        } else if (request.auth === 'bearer' || request.auth === 'oauth') {
          server = await host.prepare(server, request, cancellation);
          createdAlias = server.credentialAlias !== previous?.credentialAlias ? server.credentialAlias : '';
        }
        if (request.verify !== false) { count = await host.test(server, cancellation); }
        next = saveMcpCandidate(host.current(), server);
      } else {
        if (!previous || !['remove', 'enable', 'disable'].includes(request.action)) { throw new Error('Invalid MCP change.'); }
        next = JSON.parse(JSON.stringify(host.current())) as ProductivityData;
        if (request.action === 'remove') { next.servers = next.servers.filter((item) => item.id !== id); }
        else {
          const target = next.servers.find((item) => item.id === id);
          if (!target) { throw new Error('MCP server does not exist.'); }
          target.enabled = request.action === 'enable';
        }
        validateProductivity(next);
      }
      cancellation.check(); host.check();
      await host.commit(next, id, request.action, previous);
      createdAlias = '';
    } catch (error) {
      throw await this.rollback(createdAlias ? [createdAlias] : [], id, error as Error);
    }
    const retired = previous?.credentialAlias ? [previous.credentialAlias] : [];
    return { id: id, tools: count, warning: await this.retire(retired, host.current()) };
  }

  async draft(server: McpServer): Promise<McpDraft> {
    return editableMcp(server, this.credentials);
  }

  // Native-only bulk edits have no network or process side effects. Publish all servers in one preferences write.
  private async saveDrafts(edits: McpEdit[], host: McpSettingsHost, cancellation: Cancellation): Promise<McpSettingsResult> {
    if (!edits.length) { throw new Error(t('请至少选择一个 MCP 服务。')); }
    const before = host.current();
    const next = JSON.parse(JSON.stringify(before)) as ProductivityData;
    const replaced: Set<string> = new Set();
    const created: string[] = [];
    const retired: string[] = [];
    let id = '';
    try {
      for (const edit of edits) {
        cancellation.check();
        const previous = before.servers.find((item) => item.id === edit.id);
        if (edit.id && (!previous || replaced.has(edit.id))) { throw new Error(t('服务列表已变更，请重新打开配置。')); }
        const draft = edit.draft;
        const credential = await mcpCredential(draft, previous, this.credentials);
        id = previous?.id || this.createId();
        const local = draft.type === 'stdio';
        const server: McpServer = { id: id, name: draft.name.trim(), url: local ? '' : draft.url.trim(),
          transport: local ? 'stdio' : undefined, enabled: draft.enabled ?? previous?.enabled ?? true,
          authType: credential.type, credentialAlias: credential.keep ? previous?.credentialAlias || '' : '' };
        if (credential.secret !== undefined) {
          server.credentialAlias = 'tinybot-mcp-' + this.createId();
          await this.credentials.write(server.credentialAlias, credential.secret);
          created.push(server.credentialAlias);
        }
        if (previous) {
          replaced.add(id);
          const index = next.servers.findIndex((item) => item.id === id);
          next.servers[index] = mergeSavedConfiguration(previous, server);
          if (previous.credentialAlias && !credential.keep) { retired.push(previous.credentialAlias); }
        } else { next.servers.push(server); }
      }
      validateProductivity(next);
      cancellation.check(); host.check();
      await host.commit(next, id, 'save');
    } catch (error) {
      throw await this.rollback(created, id, error as Error);
    }
    return { id: id, tools: 0, warning: await this.retire(retired, host.current()) };
  }

  private async rollback(aliases: string[], id: string, error: Error): Promise<Error> {
    Diagnostics.log('error', 'configuration', 'save_failed', { credentialScope: 'mcp' }, error);
    let message = error.message;
    for (const alias of aliases) {
      try { await this.credentials.remove(alias); }
      catch (cleanup) {
        Diagnostics.log('error', 'resources', 'credential_rollback_failed', { credentialScope: 'mcp' }, cleanup as Error);
        message += '; MCP credential rollback failed: ' + (cleanup as Error).message;
      }
    }
    this.report('MCP setup failed: id=' + id + ' ' + message);
    return new Error(message);
  }

  private async retire(aliases: string[], current: ProductivityData): Promise<string> {
    let warning = '';
    for (const alias of new Set<string>(aliases)) {
      if (current.servers.some((item) => item.credentialAlias === alias)) { continue; }
      try { await this.credentials.remove(alias); }
      catch (error) {
        Diagnostics.log('warn', 'resources', 'credential_cleanup_failed', { credentialScope: 'mcp' }, error as Error);
        warning = 'Configuration saved, but old credential cleanup failed: ' + (error as Error).message;
        this.report(warning);
      }
    }
    return warning;
  }
}
