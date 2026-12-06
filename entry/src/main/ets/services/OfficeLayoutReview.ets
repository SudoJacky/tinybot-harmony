import { util } from '@kit.ArkTS';
import { Attachment } from '../model/Productivity';
import { Cancellation, RunCancelledError } from './Cancellation';

export const MAX_PRESENTATION_BYTES = 20 * 1024 * 1024;

export interface OfficeReviewRequest { id: number; encoded: string; slide?: number; }
interface OfficeReviewResult { report?: string; image?: Attachment; }

// The preview host renders one PowerPoint review request at a time.
export class OfficeLayoutReview {
  private static listener?: (requests: OfficeReviewRequest[]) => void;
  private static nextId: number = 0;
  private static finish?: (id: number, result?: OfficeReviewResult, error?: Error) => void;

  static subscribe(listener: (requests: OfficeReviewRequest[]) => void): () => void {
    OfficeLayoutReview.listener = listener;
    return () => {
      OfficeLayoutReview.listener = undefined;
      OfficeLayoutReview.complete(OfficeLayoutReview.nextId, undefined, new Error('The document review view closed.'));
    };
  }

  static complete(id: number, result?: OfficeReviewResult, error?: Error): void {
    OfficeLayoutReview.finish?.(id, result, error);
  }

  static async check(encoded: string, cancellation: Cancellation): Promise<string> {
    const result = await OfficeLayoutReview.run(encoded, cancellation);
    if (result.report === undefined) { throw new Error('Missing PowerPoint layout review result.'); }
    return result.report;
  }

  static async capture(bytes: Uint8Array, slide: number, cancellation: Cancellation): Promise<Attachment> {
    cancellation.check();
    const encoded = await new util.Base64Helper().encodeToString(bytes);
    const result = await OfficeLayoutReview.run(encoded, cancellation, slide);
    if (!result.image) { throw new Error('Missing PowerPoint slide screenshot.'); }
    return result.image;
  }

  private static run(encoded: string, cancellation: Cancellation, slide?: number): Promise<OfficeReviewResult> {
    cancellation.check();
    const listener = OfficeLayoutReview.listener;
    if (!listener || OfficeLayoutReview.finish) {
      return Promise.reject(new Error('PowerPoint layout review requires the open Tinybot chat view.'));
    }
    return new Promise<OfficeReviewResult>((resolve, reject) => {
      const id = ++OfficeLayoutReview.nextId;
      const timeout = setTimeout(() => OfficeLayoutReview.complete(id, undefined, new Error('PowerPoint review timed out.')), 30000);
      let unsubscribe = (): void => {};
      OfficeLayoutReview.finish = (requestId, result, error): void => {
        if (requestId !== id) { return; }
        OfficeLayoutReview.finish = undefined;
        clearTimeout(timeout);
        unsubscribe();
        OfficeLayoutReview.listener?.([]);
        if (error) { reject(error); } else { resolve(result ?? {}); }
      };
      unsubscribe = cancellation.onCancel(() => OfficeLayoutReview.complete(id, undefined, new RunCancelledError() as Error));
      listener([{ id: id, encoded: encoded, slide: slide }]);
    });
  }
}
