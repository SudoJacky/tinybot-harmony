import { t } from '../model/I18n';
import { toolEnabled, ToolSelection, validateToolSelection } from '../model/AgentMode';
import { SelectedTools } from './SelectedTools';
import { AgentTurn, MAX_AGENT_STEPS, ModelMessage, ModelTurn, ToolDefinition, ToolExecutionMode } from '../model/Agent';
import { ModelConfig, copyModelConfig } from '../model/Conversation';
import { UsageOrigin, UsageRecorder } from '../model/Usage';
import { AgentTools, ExecutionGate, LoopEvent, LoopEventType, SteeringInput, runAgentLoop } from './AgentLoop';
import { Cancellation, RunCancelledError } from './Cancellation';
import { CredentialReader, ModelRequestOptions, ModelSession } from './providers/Provider';
import { ProviderRegistry } from './providers/ProviderRegistry';
import { contextSettings } from '../model/ContextSettings';
import { PromptSection, runEntries } from '../model/ContextProjection';
import { ContextSource, PreparedRequest, RequestContext } from './RequestContext';
import { OrchestrationExecutor, OrchestrationTools } from './OrchestrationTools';
import { orderedToolDefinitions, ToolCatalog } from './ToolCatalog';

export type RunStatus = 'running' | 'complete' | 'stopped' | 'failed';
export type RunPhase = 'preparing' | 'executing' | 'finalizing';
export type AgentEventType = LoopEventType | 'run_start' | 'run_stopping' | 'run_finishing' | 'run_end';

export interface AgentRunState {
  id: number;
  sessionId: string;
  phase: RunPhase;
  status: RunStatus;
  error: string;
  turn: AgentTurn;
}

export interface AgentEvent {
  type: AgentEventType;
  run: AgentRunState;
  step?: number;
  toolCallId?: string;
  parentToolCallId?: string;
  delta?: string;
}

export interface AgentRunRequest {
  toolSelection?: ToolSelection;
  toolExecution?: ToolExecutionMode;
  usageOrigin?: UsageOrigin;
  sessionId: string;
  config: ModelConfig;
  messages: ModelMessage[];
  tools: AgentTools;
  maxSteps?: number;
  contextOnly?: boolean;
}

export interface AgentRunHooks {
  recoverUi?: (content: string, error: Error, cancellation: Cancellation) => Promise<string>;
  contextChanged?: (request: PreparedRequest) => void;
  context?: ContextSource;
  prepare: (cancellation: Cancellation) => Promise<void>;
  checkpoint: () => Promise<void>;
  steering?: SteeringInput;
  prepareContext?: (model: ModelSession, messages: ModelMessage[], cancellation: Cancellation) => Promise<ModelMessage[]>;
}

interface ActiveRun {
  state: AgentRunState;
  stopReason?: string;
  cancellation: Cancellation;
  idle: Promise<void>;
  resolveIdle: () => void;
}

// Also covers context-summary requests, which run outside the main agent loop.
class ControlledModel implements ModelSession {
  private model: ModelSession;
  private gate: ExecutionGate;
  constructor(model: ModelSession, gate: ExecutionGate) { this.model = model; this.gate = gate; }
  async stream(messages: ModelMessage[], tools: ToolDefinition[], cancellation: Cancellation,
    onText: (text: string) => void, options?: ModelRequestOptions): Promise<ModelTurn> {
    await this.gate.wait(cancellation); cancellation.check();
    let response: ModelTurn;
    try { response = await this.model.stream(messages, tools, cancellation, onText, options); }
    catch (error) { await this.gate.wait(cancellation); cancellation.check(); throw error as Error; }
    await this.gate.wait(cancellation); cancellation.check(); return response;
  }
}

// Owns one active run, from preflight through the final persistence barrier.
export class AgentRuntime {
  private providers: ProviderRegistry;
  private credentials: CredentialReader;
  private usage?: UsageRecorder;
  private validateAnswer?: (content: string, cancellation: Cancellation) => Promise<void>;
  private active?: ActiveRun;
  private orchestrator?: OrchestrationExecutor;
  private sequence: number = 0;
  private gate?: ExecutionGate;
  private listeners: Set<(event: AgentEvent) => void> = new Set<(event: AgentEvent) => void>();

  constructor(providers: ProviderRegistry, credentials: CredentialReader, usage?: UsageRecorder,
    validateAnswer?: (content: string, cancellation: Cancellation) => Promise<void>, orchestrator?: OrchestrationExecutor,
    gate?: ExecutionGate) {
    this.gate = gate;
    this.providers = providers;
    this.credentials = credentials;
    this.usage = usage;
    this.validateAnswer = validateAnswer;
    this.orchestrator = orchestrator;
  }

  fork(): AgentRuntime { return new AgentRuntime(this.providers, this.credentials, this.usage, this.validateAnswer, this.orchestrator, this.gate); }

  bindModel(config: ModelConfig, origin?: UsageOrigin): ModelSession {
    const model = this.providers.bind(config, this.credentials, origin);
    return this.gate ? new ControlledModel(model, this.gate) : model;
  }

  private contextTools(tools: AgentTools, selection: ToolSelection = {}): AgentTools {
    validateToolSelection(selection, true);
    const contextTools = new SelectedTools(tools, selection);
    const composed = this.orchestrator && toolEnabled('orchestrate', selection) ? new OrchestrationTools(contextTools, this.orchestrator) : contextTools;
    return composed;
  }

  inspectContext(source: ContextSource, config: ModelConfig, tools: AgentTools, extra: ToolDefinition[] = [], selection: ToolSelection = {}): PreparedRequest {
    return new RequestContext(source, config).inspect(this.contextDefinitions(tools, extra, selection));
  }

  contextDefinitions(tools: AgentTools, extra: ToolDefinition[], selection: ToolSelection): ToolDefinition[] {
    return orderedToolDefinitions(this.contextTools(tools, selection).definitions()
      .concat(extra.filter((tool) => toolEnabled(tool.function.name, selection))));
  }

  get isRunning(): boolean {
    return this.active !== undefined;
  }

  get acceptsSteering(): boolean {
    return this.active !== undefined && this.active.state.phase !== 'finalizing' && !this.active.cancellation.cancelled;
  }

  // UI subscriptions are synchronous. Durable work belongs in the awaited checkpoint hook.
  subscribe(listener: (event: AgentEvent) => void): () => void {
    this.listeners.add(listener);
    return () => { this.listeners.delete(listener); };
  }

  abort(reason?: string): void {
    const active = this.active;
    if (!active || active.state.phase === 'finalizing' || active.cancellation.cancelled) {
      return;
    }
    active.stopReason = reason;
    active.cancellation.cancel();
    this.emit({ type: 'run_stopping', run: active.state });
  }

  waitForIdle(): Promise<void> {
    return this.active?.idle || Promise.resolve();
  }

  async run(request: AgentRunRequest, hooks: AgentRunHooks): Promise<AgentRunState> {
    if (this.active) {
      throw new Error(t("Agent 正在执行，请等待本轮结束。"));
    }
    let resolveIdle = (): void => {};
    const idle = new Promise<void>((resolve) => { resolveIdle = resolve; });
    const active: ActiveRun = {
      state: { id: ++this.sequence, sessionId: request.sessionId, phase: 'preparing', status: 'running',
        error: '', turn: { content: '', steps: [] } },
      cancellation: new Cancellation(), idle: idle, resolveIdle: resolveIdle
    };
    this.active = active;
    try {
      try {
        // Freeze routing/config/history before the first await or caller notification.
        let model: ModelSession | undefined = undefined;
        let bindingError: Error | undefined = undefined;
        const config = copyModelConfig(request.config);
        const selection = JSON.parse(JSON.stringify(request.toolSelection || {})) as ToolSelection;
        validateToolSelection(selection, true);
        try {
          model = this.bindModel(config, request.usageOrigin);
        } catch (error) {
          bindingError = error as Error;
        }
        let messages = JSON.parse(JSON.stringify(request.messages)) as ModelMessage[];
        const window = contextSettings(config).window;
        const limit = request.maxSteps === undefined ? MAX_AGENT_STEPS : request.maxSteps;
        const tools = request.tools;
        const toolExecution = request.toolExecution;
        const contextOnly = request.contextOnly === true;
        this.emit({ type: 'run_start', run: active.state });
        if (bindingError) {
          throw bindingError;
        }
        if (!model) {
          throw new Error(t("模型服务未能完成绑定。"));
        }
        await hooks.checkpoint();
        active.cancellation.check();
        await hooks.prepare(active.cancellation);
        active.cancellation.check();
        if (hooks.prepareContext) {
          messages = await hooks.prepareContext(model, messages, active.cancellation);
          active.cancellation.check();
        }
        active.state.phase = 'executing';
        if (!contextOnly) {
          const defaultSource: ContextSource = { state: active.state.turn,
            entries: () => runEntries(messages, active.state.turn, request.sessionId),
            sections: () => messages.filter((message) => message.role === 'system').map((message, index): PromptSection => ({ name: 'instructions_' + index, content: message.content })),
            persist: hooks.checkpoint, progress: () => {} };
          const source = hooks.context || defaultSource;
          const preparedContext = new RequestContext(source, config);
          const executionTools = new ToolCatalog(this.contextTools(tools, selection));
          const boundModel = model;
          await runAgentLoop({ model: model, messages: messages, tools: executionTools, toolExecution: toolExecution,
            prepareRequest: async (definitions, pending, cancellation, recoverOverflow) => {
              const prepared = await preparedContext.prepare(boundModel, definitions, cancellation, pending, false, recoverOverflow);
              this.usage?.recordContext?.(request.sessionId, prepared.context);
              hooks.contextChanged?.(prepared);
              return prepared;
            },
            recordResponse: (response) => preparedContext.recordResponse(response),
            turn: active.state.turn, maxSteps: limit, contextWindow: window, validateAnswer: this.validateAnswer,
            recoverUi: hooks.recoverUi }, active.cancellation, {
            event: (event: LoopEvent) => {
              if (this.active === active) {
                this.emit({ type: event.type, run: active.state, step: event.step,
                  toolCallId: event.toolCallId, parentToolCallId: event.parentToolCallId, delta: event.delta });
              }
            },
            checkpoint: hooks.checkpoint, steering: hooks.steering,
            waitForExecution: this.gate ? (cancellation) => this.gate!.wait(cancellation) : undefined,
            refreshToolResult: this.gate?.refreshResult ? (call, output, cancellation) => this.gate!.refreshResult!(call, output, cancellation) : undefined,
            toolActivity: (id, activity) => { this.usage?.recordTool(id, activity); }
          });
        }
        active.state.status = 'complete';
      } catch (error) {
        active.state.status = error instanceof RunCancelledError ? 'stopped' : 'failed';
        active.state.error = error instanceof RunCancelledError && active.stopReason ? active.stopReason : (error as Error).message;
      }
      active.state.phase = 'finalizing';
      this.emit({ type: 'run_finishing', run: active.state });
      try {
        await hooks.checkpoint();
      } catch (error) {
        active.state.status = 'failed';
        active.state.error = (error as Error).message;
      }
      this.emit({ type: 'run_end', run: active.state });
      return active.state;
    } finally {
      // Includes synchronous run_end listeners; no next run can overlap final persistence.
      this.active = undefined;
      this.gate?.release(active.cancellation);
      active.resolveIdle();
    }
  }

  private emit(event: AgentEvent): void {
    for (const listener of Array.from(this.listeners)) {
      listener(event);
    }
  }
}
