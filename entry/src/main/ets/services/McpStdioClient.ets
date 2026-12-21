import { common } from '@kit.AbilityKit';
import { t } from '../model/I18n';
import { McpServer, supportedMcpAuth } from '../model/Productivity';
import { ToolFailure } from '../model/ToolFailure';
import { Cancellation } from './Cancellation';
import { CredentialStore } from './CredentialStore';
import { linuxRuntime } from './LinuxRuntime';
import { LinuxWorkspaceScope } from './LinuxWorkspace';
import { McpConnection, McpToolInfo } from './McpConnection';
import { storedLaunch } from './McpCredentials';

function stdioError(error: string, code?: number): string {
  switch (error) {
    case 'packages': return t('依赖包不完整，请重新安装。');
    case 'cwd': return t('沙盒中找不到该工作目录。');
    case 'protocol': return t('MCP 协议版本不受支持。');
    case 'cursor': return t('MCP 分页游标重复。');
    case 'pages': return t('MCP 工具目录分页过多。');
    case 'count': return t('MCP 服务工具超过 200 个，请缩小服务范围。');
    case 'size': return t('STDIO 响应超过 2 MiB。');
    case 'closed': return t('STDIO 进程提前退出，请检查启动参数和依赖。');
    case 'os': return code === 2 ? t('沙盒中找不到启动命令，请检查路径和已安装的依赖。') :
      t('STDIO 进程错误，系统错误码 {0}。', [String(code)]);
    case 'rpc': return t('MCP 错误 ') + String(code);
    default: return t('未收到完整的 STDIO 响应。');
  }
}

export class McpStdioClient implements McpConnection {
  private server: McpServer;
  private context?: common.Context;
  private scope: LinuxWorkspaceScope;

  constructor(server: McpServer, context: common.Context | undefined, scope: LinuxWorkspaceScope) {
    this.server = server; this.context = context; this.scope = scope;
  }

  async list(cancellation: Cancellation): Promise<McpToolInfo[]> {
    const tools = await this.run('tools/list', undefined, cancellation) as McpToolInfo[];
    if (!Array.isArray(tools) || tools.some((tool) => !tool || typeof tool.name !== 'string' || !tool.name ||
      !tool.inputSchema || typeof tool.inputSchema !== 'object' || Array.isArray(tool.inputSchema))) {
      throw new ToolFailure('INVALID_RESPONSE', t('MCP 工具定义无效。'), 'inspect_service');
    }
    return tools;
  }

  call(name: string, args: Object, cancellation: Cancellation): Promise<Object> {
    const params: Record<string, Object> = { 'name': name, 'arguments': args };
    return this.run('tools/call', params, cancellation);
  }

  private async run(method: string, params: Object | undefined, cancellation: Cancellation): Promise<Object> {
    cancellation.check();
    if (!this.context || !linuxRuntime.available) {
      throw new ToolFailure('TOOL_UNAVAILABLE', t('当前安装包未包含 Linux 运行时。'), 'check_settings');
    }
    if (this.server.transport !== 'stdio' || !supportedMcpAuth(this.server)) {
      throw new ToolFailure('NOT_CONFIGURED', t('无法读取 STDIO 配置，请重新配置。'), 'check_settings');
    }
    const config = storedLaunch(await new CredentialStore().read(this.server.credentialAlias));
    const request: Record<string, Object> = { 'config': config, 'method': method };
    if (params) { request['params'] = params; }
    const response = await linuxRuntime.runMcp(this.context, request, cancellation, this.scope,
      this.server.id, this.server.credentialAlias);
    if (response?.error === 'env' && typeof response.code === 'number' && config.envPassthrough[response.code]) {
      throw new ToolFailure('NOT_CONFIGURED', t('沙盒中没有环境变量 {0}，请检查透传设置。', [config.envPassthrough[response.code]]), 'check_settings');
    }
    if (!response?.result || typeof response.result !== 'object' || response.error) {
      throw new ToolFailure('EXECUTION_FAILED', stdioError(response?.error || '', response?.code), 'inspect_result_before_retry');
    }
    return response.result;
  }
}
