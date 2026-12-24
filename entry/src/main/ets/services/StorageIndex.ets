import { AppData, MessageData, ThreadData, threadMessageCount } from '../model/Conversation';
import { threadAttachments } from '../model/ThreadAttachments';
import { Cancellation } from './Cancellation';

interface StorageThread {
  title: string;
  count: number;
}

// Keep only the ownership information the selected category needs. A partial scan
// must never be mistaken for an empty list of protected files.
export class StorageIndex {
  readonly sessions: Map<string, StorageThread> = new Map();
  private owners?: Map<string, string>;
  private references?: Map<string, string>;

  get workspaces(): Map<string, string> {
    if (!this.owners) { throw new Error('Workspace ownership was not checked'); }
    return this.owners;
  }

  get attachments(): Map<string, string> {
    if (!this.references) { throw new Error('Attachment references were not checked'); }
    return this.references;
  }

  static needsHistory(category: string): boolean {
    return category === 'overview' || category === 'attachments';
  }

  static async read(data: AppData, category: string, load: (thread: ThreadData) => Promise<MessageData[]>,
    cancellation?: Cancellation): Promise<StorageIndex> {
    cancellation?.check();
    const index = new StorageIndex();
    if (category === 'sessions') {
      for (const thread of data.threads) {
        index.sessions.set(thread.id, { title: thread.title, count: threadMessageCount(thread) });
      }
    }
    if (category === 'overview' || category === 'workspace' || category === 'backups') {
      const owners = new Map<string, string>();
      for (const thread of data.threads) {
        if (!thread.projectId) { owners.set(thread.id, thread.title || thread.id); }
      }
      for (const project of data.projects || []) { owners.set(project.workspaceId, project.name); }
      index.owners = owners;
    }
    if (StorageIndex.needsHistory(category)) {
      const files = new Map<string, string>();
      for (const thread of data.threads) {
        cancellation?.check();
        const messages = thread.deferredHistory ? await load(thread) : thread.messages;
        cancellation?.check();
        for (const item of threadAttachments(thread, messages)) {
          if (item.path && !item.workspaceId) { files.set(item.path, item.name); }
        }
      }
      index.references = files;
    }
    return index;
  }
}
