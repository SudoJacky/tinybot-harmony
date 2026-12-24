import { Cancellation } from './Cancellation';

export type EndNetworkTransfer = () => Promise<void>;
// Cancellation and caller cleanup can both reach the same transfer.
export class NetworkTransfer {
  private release?: EndNetworkTransfer;

  constructor(release?: EndNetworkTransfer) { this.release = release; }

  end(): Promise<void> {
    const release = this.release;
    this.release = undefined;
    return release ? release() : Promise.resolve();
  }
}

// Only native Agent request boundaries enter this scope. Forms, local tools and UI waits do not.
export class NetworkTransfers {
  private static admission?: (cancellation: Cancellation) => Promise<EndNetworkTransfer>;

  static observe(admission: (cancellation: Cancellation) => Promise<EndNetworkTransfer>): () => void {
    if (NetworkTransfers.admission) { throw new Error('Network transfer admission is already attached'); }
    NetworkTransfers.admission = admission;
    return () => { if (NetworkTransfers.admission === admission) { NetworkTransfers.admission = undefined; } };
  }

  static async begin(cancellation: Cancellation): Promise<NetworkTransfer> {
    cancellation.check();
    if (!NetworkTransfers.admission) { return new NetworkTransfer(); }
    const transfer = new NetworkTransfer(await NetworkTransfers.admission(cancellation));
    try { cancellation.check(); } catch (error) { await transfer.end(); throw error as Error; }
    return transfer;
  }
}
