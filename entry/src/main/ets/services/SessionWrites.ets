import { AppData } from '../model/Conversation';
import { SessionRepository, ThreadCheckpoint } from './SessionContracts';

export class ThreadWrite {
  readonly threadId: string;
  readonly checkpoint?: ThreadCheckpoint;

  private constructor(threadId: string, checkpoint?: ThreadCheckpoint) {
    this.threadId = threadId;
    this.checkpoint = checkpoint;
  }

  static metadata(threadId: string): ThreadWrite { return new ThreadWrite(threadId, { threadId: threadId }); }
  static message(threadId: string, messageId: string): ThreadWrite {
    return new ThreadWrite(threadId, { threadId: threadId, messageId: messageId });
  }
  static transcript(threadId: string): ThreadWrite { return new ThreadWrite(threadId); }
}

export interface SessionWrite {
  data: AppData;
  threads?: ThreadWrite[];
  apply?: () => void;
}

// Repository adapters queue disk writes and capture data at call time. This module also orders live capture after publication.
export class SessionWrites {
  private publication?: Promise<void>;
  private readonly repository: SessionRepository;

  constructor(repository: SessionRepository) { this.repository = repository; }

  load(): Promise<AppData> { return this.repository.load(); }

  async commit(data: AppData, apply: () => void, threads?: ThreadWrite[]): Promise<void> {
    if (this.publication) { throw new Error('A session commit is already in progress.'); }
    const committed = this.save(data, threads).then(apply);
    // The submitting command receives the original failure. Another conversation can checkpoint the live data once it settles.
    this.publication = committed.then(() => { this.publication = undefined; }, () => { this.publication = undefined; });
    await committed;
  }

  async checkpoint(capture: () => SessionWrite): Promise<void> {
    while (this.publication) { await this.publication; }
    const write = capture();
    if (write.apply) { await this.commit(write.data, write.apply, write.threads); }
    else { await this.save(write.data, write.threads); }
  }

  private save(data: AppData, threads?: ThreadWrite[]): Promise<void> {
    const checkpoints: ThreadCheckpoint[] = [];
    for (const thread of threads || []) {
      if (thread.checkpoint) { checkpoints.push(thread.checkpoint); }
    }
    return this.repository.save(data, threads?.map((thread) => thread.threadId), checkpoints.length > 0 ? checkpoints : undefined);
  }
}
