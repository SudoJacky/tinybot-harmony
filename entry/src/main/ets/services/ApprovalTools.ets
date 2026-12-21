import { ToolCall, ToolDefinition } from '../model/Agent';
import { TOOL_GROUPS } from '../model/ToolGroups';
import { parseToolArguments } from '../model/ToolFailure';
import { AgentTools, ToolInvocationContext } from './AgentLoop';
import { Cancellation } from './Cancellation';
import { ToolApproval } from './ToolApproval';

// Tools with provider-specific approval show the destination and inputs themselves.
const APPROVAL_TOOLS = new Set(TOOL_GROUPS.filter((group) => !group.readOnly).flatMap((group) => group.tools)
  .filter((name) => !['mcp_call', 'validate_life_panel', 'image_gen', 'linux_packages'].includes(name)));

interface ApprovalArguments { skill?: string; session?: string; action?: string; web?: string; path?: string; operations?: Object[]; }

export class ApprovalTools implements AgentTools {
  private inner: AgentTools;
  private approval: ToolApproval;
  private threadTitle: string;
  private handlesFileApproval?: (path: string) => boolean;

  private waiting?: (callId: string, pending: boolean) => void;

  constructor(inner: AgentTools, approval: ToolApproval, threadTitle: string, handlesFileApproval?: (path: string) => boolean,
    waiting?: (callId: string, pending: boolean) => void) {
    this.inner = inner;
    this.approval = approval;
    this.threadTitle = threadTitle;
    this.handlesFileApproval = handlesFileApproval; this.waiting = waiting;
  }

  definitions(): ToolDefinition[] { return this.inner.definitions(); }

  beforeFinish(cancellation: Cancellation): Promise<string | undefined> {
    return this.inner.beforeFinish ? this.inner.beforeFinish(cancellation) : Promise.resolve(undefined);
  }

  async execute(call: ToolCall, cancellation: Cancellation, context?: ToolInvocationContext): Promise<string> {
    cancellation.check();
    const name = call.function.name;
    if (APPROVAL_TOOLS.has(name) && this.definitions().some((definition) => definition.function.name === name)) {
      const args = parseToolArguments(call.function.arguments) as ApprovalArguments;
      const folderApproval = (name === 'write_file' || name === 'edit_file') && typeof args?.path === 'string' &&
        this.handlesFileApproval?.(args.path);
      const readOnly = (name === 'skill_manage' && args?.action === 'search') ||
        (name === 'mcp_manage' && (args?.action === 'list' || args?.action === 'test')) ||
        (name === 'memory' && Array.isArray(args?.operations) && args.operations.length === 0) ||
        (name === 'run_linux' && args?.web === 'status');
      // LinuxTools requires a separate, single-command confirmation even in automatic mode.
      const linuxReview = name === 'run_linux' && (args?.web === 'lan' || args?.session === 'terminal' ||
        args?.skill !== undefined || args?.action !== undefined);
      // SkillHub presents the resolved publisher, version and files even in full-access mode.
      const hubReview = name === 'skill_manage' && args?.action === 'install_hub';
      if (!folderApproval && !readOnly && !linuxReview && !hubReview) {
        this.waiting?.(call.id, true);
        try { await this.approval.request(this.threadTitle + ' · ' + name, call.function.arguments, cancellation); }
        finally { this.waiting?.(call.id, false); }
      }
    }
    return this.inner.execute(call, cancellation, context);
  }
}
