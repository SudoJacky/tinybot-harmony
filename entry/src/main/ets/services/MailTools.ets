import { ToolCall, ToolDefinition } from '../model/Agent';
import { MailQuery } from '../model/Mail';
import { AgentTools } from './AgentLoop';
import { parseToolArguments, ToolFailure } from '../model/ToolFailure';
import { Cancellation } from './Cancellation';
import { MailAccounts } from './MailAccounts';
import { MailService } from './MailService';
interface MailReadArguments { accountId: string; folder: string; uidValidity: number; uid: number; }
interface MailAccountSummary { accountId: string; name: string; allowBody: boolean; }
export class MailTools implements AgentTools {
  private service: MailService;
  constructor(service: MailService = new MailService()) { this.service = service; }
  definitions(): ToolDefinition[] {
    if (!MailAccounts.hasMail) { return []; }
    const tools: ToolDefinition[] = [
      { type: 'function', function: { name: 'list_mail_accounts', description: 'List user-enabled mailbox connection IDs, names and body-access settings. Configure accounts and authorization codes only in Settings > Mailboxes. Never request secrets in chat.', parameters: { type: 'object', properties: {}, required: [], additionalProperties: false } } },
      { type: 'function', function: { name: 'search_mail', description: 'Read-only IMAP search. Limit access to the requested account and folder. Never send or modify mail. Returns total/unread/matched counts and up to 20 headers with UIDVALIDITY+UID, newest first. No bodies or read-state changes. limited=true covers only a recent window. Use list_mail_accounts for account IDs.', parameters: { type: 'object', properties: {
        'accountId': { type: 'string', description: 'Mailbox connection ID' }, 'folder': { type: 'string', description: 'IMAP folder name; INBOX for the inbox, not the entire account' },
        'limit': { type: 'integer', minimum: 1, maximum: 20, description: 'Default 10' }, 'unreadOnly': { type: 'boolean', description: 'Only unread messages' },
        'from': { type: 'string', description: 'Optional sender substring' }, 'subject': { type: 'string', description: 'Optional subject substring' }
      }, required: ['accountId', 'folder'], additionalProperties: false } } },
      { type: 'function', function: { name: 'read_mail', description: 'Read one email as inert plain text without marking it read. Requires body access enabled for this connection. Pass UIDVALIDITY and UID from search_mail; stale mailbox identities are rejected. Maximum message size 512 KiB. No attachments or external images are loaded.', parameters: { type: 'object', properties: {
        'accountId': { type: 'string', description: 'Mailbox connection ID' }, 'folder': { type: 'string', description: 'IMAP folder name from search_mail' },
        'uidValidity': { type: 'integer', description: 'Mailbox UIDVALIDITY from search_mail' }, 'uid': { type: 'integer', description: 'Message UID from search_mail' }
      }, required: ['accountId', 'folder', 'uidValidity', 'uid'], additionalProperties: false } } }
    ];
    return MailAccounts.hasBody ? tools : tools.filter((tool) => tool.function.name !== 'read_mail');
  }
  async execute(call: ToolCall, cancellation: Cancellation): Promise<string> {
    const args = parseToolArguments(call.function.arguments); cancellation.check();
    if (!args || typeof args !== 'object' || Array.isArray(args)) { throw new Error('Expected mail tool arguments'); }
    if (call.function.name === 'list_mail_accounts') {
      if (Object.keys(args).length) { throw new Error('No arguments expected'); }
      return JSON.stringify({ accounts: (await this.service.available()).map((account): MailAccountSummary => ({ accountId: account.id, name: account.name, allowBody: account.allowBody })) });
    }
    if (call.function.name === 'search_mail') { return JSON.stringify(await this.service.query(args as MailQuery, cancellation)); }
    if (call.function.name === 'read_mail') {
      if (Object.keys(args).some((key: string) => !['accountId', 'folder', 'uidValidity', 'uid'].includes(key))) { throw new Error('Invalid mail read arguments'); }
      const read = args as MailReadArguments;
      return JSON.stringify(await this.service.read(read.accountId, read.folder, read.uidValidity, read.uid, cancellation));
    }
    throw new ToolFailure('TOOL_UNAVAILABLE', 'Unknown mail tool', 'check_available_tools');
  }
}
