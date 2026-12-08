import { PreviewScreenshot } from '../model/Agent';
import { UiDiagnosticError } from '../model/UiRepair';
import { Cancellation, RunCancelledError } from './Cancellation';

export interface PreviewCaptureRequest { id: number; content: string; png?: boolean; }
export interface PreviewCaptureResult extends PreviewScreenshot { png?: Uint8Array; }
interface PendingCapture {
  request: PreviewCaptureRequest;
  start: () => void;
  ready: () => void;
  pause: () => void;
  finish: (result?: PreviewCaptureResult, error?: Error) => void;
}

// The UI host renders one whole card at a time at the same width as the chat.
export class PreviewCapture {
  private static sequence: number = 0;
  private static queue: PendingCapture[] = [];
  private static listener?: (requests: PreviewCaptureRequest[]) => void;
  private static foreground: boolean = true;
  static setForeground(foreground: boolean): void {
    if (PreviewCapture.foreground === foreground) { return; }
    PreviewCapture.foreground = foreground;
    if (!foreground) { PreviewCapture.queue[0]?.pause(); }
    PreviewCapture.publish();
  }
  static subscribe(listener: (requests: PreviewCaptureRequest[]) => void): () => void {
    if (PreviewCapture.listener) { throw new Error('Preview capture host already attached'); }
    PreviewCapture.listener = listener; PreviewCapture.publish();
    return () => {
      PreviewCapture.listener = undefined;
      for (const item of PreviewCapture.queue.slice()) { item.finish(undefined, new Error('Preview capture host detached')); }
    };
  }
  private static publish(): void {
    if (!PreviewCapture.foreground) { PreviewCapture.listener?.([]); return; }
    PreviewCapture.queue[0]?.start();
    PreviewCapture.listener?.(PreviewCapture.queue.slice(0, 1).map((item) => item.request));
  }
  static complete(id: number, result?: PreviewCaptureResult, error?: Error): void {
    if (!PreviewCapture.foreground) { return; }
    PreviewCapture.queue.find((item) => item.request.id === id)?.finish(result, error);
  }
  static isCurrent(id: number): boolean {
    return PreviewCapture.foreground && PreviewCapture.queue[0]?.request.id === id;
  }
  static webReady(id: number): void {
    if (PreviewCapture.isCurrent(id)) { PreviewCapture.queue[0].ready(); }
  }
  static capture(content: string, cancellation: Cancellation, png: boolean = false): Promise<PreviewCaptureResult> {
    cancellation.check();
    if (!PreviewCapture.listener) {
      return Promise.reject(new UiDiagnosticError('WEB_STARTUP_FAILED', 'Preview capture host is unavailable'));
    }
    return new Promise<PreviewCaptureResult>((resolve, reject) => {
      let settled = false, timer = -1;
      let webReady = false;
      let unsubscribe = (): void => {};
      const finish = (result?: PreviewCaptureResult, error?: Error): void => {
        if (settled) { return; }
        settled = true; clearTimeout(timer); unsubscribe();
        PreviewCapture.queue = PreviewCapture.queue.filter((item) => item !== pending); PreviewCapture.publish();
        if (error) { reject(error); } else if (result) { resolve(result); } else { reject(new Error('Preview capture returned no image')); }
      };
      const pending: PendingCapture = {
        request: { id: ++PreviewCapture.sequence, content: content, png: png || undefined }, finish: finish,
        start: (): void => {
          const id = pending.request.id;
          if (timer < 0) {
            timer = setTimeout(() => PreviewCapture.complete(id, undefined, new UiDiagnosticError(
              webReady ? 'SCREENSHOT_FAILED' : 'WEB_STARTUP_FAILED',
              webReady ? 'Preview capture timed out' : 'Preview Web startup timed out') as Error), 30000);
          }
        },
        ready: (): void => {
          if (webReady) { return; }
          webReady = true;
          clearTimeout(timer); timer = -1;
          pending.start();
        },
        pause: (): void => {
          clearTimeout(timer); timer = -1;
          webReady = false;
          pending.request = { id: ++PreviewCapture.sequence, content: content, png: png || undefined };
        }
      };
      PreviewCapture.queue.push(pending);
      unsubscribe = cancellation.onCancel(() => finish(undefined, new RunCancelledError() as Error));
      PreviewCapture.publish();
    });
  }
}
