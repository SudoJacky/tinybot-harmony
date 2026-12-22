import { t } from '../../model/I18n';
import { AnthropicContentBlock, validateAnthropicContent } from '../../model/AnthropicContent';
import { fileAnnotationContext } from '../../model/FileAnnotation';
import { ModelMessage, ToolDefinition, ToolParameters } from '../../model/Agent';
import { supportsReasoningEffort } from '../../model/ReasoningEffort';
import { COMMAND_CODE_URL, OPENCODE_GO_URL } from '../../model/Provider';
import { providerEndpointRoot } from '../../model/ProviderEndpoint';

export function protocolHeaders(protocol: string, apiKey: string, endpoint: string = '', sessionId: string = ''): Record<string, string> {
  const headers: Record<string, string> = { 'Content-Type': 'application/json', 'Accept': 'text/event-stream' };
  if (protocol === 'anthropic-messages') { headers['anthropic-version'] = '2023-06-01'; }
  if (apiKey.length > 0) {
    if (protocol === 'anthropic-messages') { headers['x-api-key'] = apiKey; }
    else if (protocol === 'gemini') { headers['x-goog-api-key'] = apiKey; }
    else { headers['Authorization'] = 'Bearer ' + apiKey; }
  }
  // A preset's URL is editable. Only send conversation identifiers to the actual service.
  const root = providerEndpointRoot(endpoint);
  if (root === OPENCODE_GO_URL || root === COMMAND_CODE_URL) {
    if (!/^[a-zA-Z0-9_.-]{1,256}$/.test(sessionId)) { throw new Error(t('模型服务的会话标识无效。')); }
    if (root === OPENCODE_GO_URL) {
      headers['User-Agent'] = 'Tinybot-Harmony';
      headers['x-opencode-session'] = sessionId;
    } else {
      headers['CommandCode-Session-Id'] = sessionId;
    }
  }
  return headers;
}

interface ResponsesContent { type: string; text?: string; image_url?: string; }
export interface ResponsesInput {
  type?: string;
  role?: string;
  content?: string | ResponsesContent[];
  call_id?: string;
  name?: string;
  arguments?: string;
  output?: string;
}
interface ResponsesTool {
  type: string;
  name: string;
  description: string;
  parameters: ToolParameters;
  strict: boolean;
}
export interface ResponsesRequest {
  reasoning?: ResponsesReasoningOptions;
  model: string;
  stream: boolean;
  store: boolean;
  instructions?: string;
  input: ResponsesInput[];
  tools?: ResponsesTool[];
  max_output_tokens?: number;
}
interface ReasoningOptions { effort: string; }
interface ResponsesReasoningOptions { effort?: string; summary?: string; }

export function responsesRequest(model: string, messages: ModelMessage[], tools: ToolDefinition[],
  maxOutput?: number): ResponsesRequest {
  const input: ResponsesInput[] = [];
  const instructions: string[] = [];
  for (const message of messages) {
    if (message.role === 'system') { instructions.push(message.content); }
    else if (message.role === 'tool') {
      if (!message.toolCallId) { throw new Error(t("工具结果缺少调用 ID。")); }
      input.push({ type: 'function_call_output', call_id: message.toolCallId, output: message.content });
    } else {
      if (message.role !== 'user' && message.role !== 'assistant') { throw new Error(t("不支持的消息角色。")); }
      const annotations = fileAnnotationContext(message.annotations);
      if (annotations || message.images?.length) {
        const content: ResponsesContent[] = [];
        if (message.content.length > 0) { content.push({ type: 'input_text', text: message.content }); }
        if (annotations) { content.push({ type: 'input_text', text: annotations }); }
        for (const url of message.images || []) { content.push({ type: 'input_image', image_url: url }); }
        input.push({ role: message.role, content: content });
      } else if (message.content.length > 0) { input.push({ role: message.role, content: message.content }); }
      for (const call of message.toolCalls || []) {
        input.push({ type: 'function_call', call_id: call.id, name: call.function.name, arguments: call.function.arguments });
      }
    }
  }
  return { model: model, stream: true, store: false, instructions: instructions.length > 0 ? instructions.join('\n\n') : undefined,
    reasoning: supportsReasoningEffort('responses', model) ? { summary: 'auto' } : undefined,
    input: input, max_output_tokens: maxOutput,
    tools: tools.length > 0 ? tools.map((tool: ToolDefinition): ResponsesTool => {
      return { type: 'function', name: tool.function.name, description: tool.function.description,
        parameters: tool.function.parameters, strict: false };
    }) : undefined };
}

interface ImageSource { type: string; media_type: string; data: string; }
export interface AnthropicBlock {
  cache_control?: AnthropicCacheControl;
  thinking?: string;
  signature?: string;
  data?: string;
  source?: ImageSource;
  type: string;
  text?: string;
  id?: string;
  name?: string;
  input?: Object;
  tool_use_id?: string;
  content?: string;
}
interface AnthropicMessage {
  role: string;
  content: AnthropicBlock[];
}
interface AnthropicTool {
  name: string;
  description: string;
  input_schema: ToolParameters;
}
export interface AnthropicRequest {
  cache_control?: AnthropicCacheControl;
  output_config?: ReasoningOptions;
  thinking?: AnthropicThinkingOptions;
  model: string;
  stream: boolean;
  max_tokens: number;
  system?: string | AnthropicBlock[];
  messages: AnthropicMessage[];
  tools?: AnthropicTool[];
}

interface AnthropicThinkingOptions { type: string; }
interface AnthropicCacheControl { type: string; }

export const ANTHROPIC_DEFAULT_MAX_OUTPUT: number = 4096;

export function anthropicRequest(model: string, messages: ModelMessage[], tools: ToolDefinition[],
  // Messages requires max_tokens; retain the compatible fallback for unknown models.
  maxOutput: number = ANTHROPIC_DEFAULT_MAX_OUTPUT, promptCaching: boolean = false): AnthropicRequest {
  const result: AnthropicMessage[] = [];
  const system: string[] = [];
  for (const message of messages) {
    if (message.role === 'system') { system.push(message.content); continue; }
    if (message.role === 'assistant' && message.anthropicContent && message.anthropicContent.length > 0) {
      validateAnthropicContent(message.anthropicContent);
      // Replay signed blocks verbatim, in order, rather than regenerating thinking/text/tool blocks.
      const content = JSON.parse(JSON.stringify(message.anthropicContent)) as AnthropicContentBlock[];
      const previous = result[result.length - 1];
      if (previous?.role === 'assistant') previous.content = previous.content.concat(content);
      else result.push({ role: 'assistant', content: content });
      continue;
    }
    const blocks: AnthropicBlock[] = [];
    const role = message.role === 'tool' ? 'user' : message.role;
    if (role !== 'user' && role !== 'assistant') { throw new Error(t("不支持的消息角色。")); }
    if (message.role === 'tool') {
      if (!message.toolCallId) { throw new Error(t("工具结果缺少调用 ID。")); }
      blocks.push({ type: 'tool_result', tool_use_id: message.toolCallId, content: message.content });
    } else {
      if (message.content.length > 0) { blocks.push({ type: 'text', text: message.content }); }
      const annotations = fileAnnotationContext(message.annotations);
      if (annotations) { blocks.push({ type: 'text', text: annotations }); }
      for (const url of message.images || []) { blocks.push({ type: 'image', source: { type: 'base64', media_type: 'image/jpeg', data: url.slice(url.indexOf(',') + 1) } }); }
      for (const call of message.toolCalls || []) {
        const input = JSON.parse(call.function.arguments) as Object;
        if (!input || typeof input !== 'object' || Array.isArray(input)) { throw new Error(t("工具参数必须是 JSON 对象。")); }
        blocks.push({ type: 'tool_use', id: call.id, name: call.function.name, input: input });
      }
    }
    if (blocks.length === 0) { continue; }
    const previous = result[result.length - 1];
    if (previous && previous.role === role) { previous.content = previous.content.concat(blocks); }
    else { result.push({ role: role, content: blocks }); }
  }
  const systemText = system.join('\n\n');
  return { model: model, stream: true, max_tokens: maxOutput,
    cache_control: promptCaching ? { type: 'ephemeral' } : undefined,
    system: !systemText ? undefined : promptCaching ? [{ type: 'text', text: systemText, cache_control: { type: 'ephemeral' } }] : systemText,
    messages: result, tools: tools.length > 0 ? tools.map((tool: ToolDefinition): AnthropicTool => {
      return { name: tool.function.name, description: tool.function.description, input_schema: tool.function.parameters };
    }) : undefined };
}
