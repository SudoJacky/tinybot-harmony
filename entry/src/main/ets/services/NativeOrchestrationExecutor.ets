import { util } from '@kit.ArkTS';
import sandbox from 'libtinybot_sandbox.so';
import { Cancellation, RunCancelledError } from './Cancellation';
import { OrchestrationExecutor } from './OrchestrationTools';
import { Diagnostics } from '../model/Diagnostics';
import { toolError } from '../model/Agent';

export class NativeOrchestrationExecutor implements OrchestrationExecutor {
  private static workspaceTail: Promise<void> = Promise.resolve();
  private workspaceCode: boolean;

  constructor(workspaceCode: boolean = false) { this.workspaceCode = workspaceCode; }

  async execute(source: string, catalog: string, invoke: (name: string, argumentsJson: string) => Promise<string>,
    cancellation: Cancellation): Promise<string> {
    if (!this.workspaceCode) { return this.run(source, catalog, invoke, cancellation); }
    // At most one higher-memory workspace script runs across chat and Team sessions.
    cancellation.check();
    const previous = NativeOrchestrationExecutor.workspaceTail;
    let release: () => void = () => {};
    NativeOrchestrationExecutor.workspaceTail = new Promise<void>((resolve) => { release = resolve; });
    await previous;
    try { return await this.run(source, catalog, invoke, cancellation); } finally { release(); }
  }

  private async run(source: string, catalog: string, invoke: (name: string, argumentsJson: string) => Promise<string>,
    cancellation: Cancellation): Promise<string> {
    cancellation.check();
    const id = util.generateRandomUUID();
    const pending: Promise<void>[] = [];
    let accepting = true;
    let bridgeError: Error | undefined = undefined;
    const settle = (callId: number, output: string, error: boolean): void => {
      try { sandbox.settle(id, callId, output, error); }
      catch (failure) { bridgeError = failure as Error; sandbox.cancelOrchestration(id); }
    };
    const dispatch = (callId: number, name: string, argumentsJson: string): void => {
      if (!accepting || cancellation.cancelled) { return; }
      const work = async (): Promise<void> => {
        try {
          const output = await invoke(name, argumentsJson);
          settle(callId, output, false);
        } catch (error) { settle(callId, toolError(error as Error), true); }
      };
      pending.push(work());
    };
    const launch = (): Promise<string> => sandbox.orchestrate(id, source, catalog, dispatch, this.workspaceCode);
    const unsubscribe = cancellation.onCancel(() => sandbox.cancelOrchestration(id));
    try {
      const output = await launch();
      if (bridgeError) { throw bridgeError as Error; }
      cancellation.check();
      return output;
    } catch (error) {
      if (!(error instanceof RunCancelledError)) {
        Diagnostics.log('error', 'sandbox', 'orchestration_failed', { sessionId: id }, error as Error);
      }
      throw error as Error;
    } finally {
      accepting = false;
      // Stop and drain admitted work even when JS fails or leaves a tool unawaited.
      cancellation.cancel();
      await Promise.all(pending);
      unsubscribe();
    }
  }
}
