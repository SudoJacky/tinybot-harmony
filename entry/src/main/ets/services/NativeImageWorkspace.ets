import { Attachment } from '../model/Productivity';
import { Attachments } from './Attachments';
import { Cancellation } from './Cancellation';
import { readBoundedFile } from './FileBytes';
import { NativeWorkspaceFiles } from './NativeWorkspaceFiles';
import { FileJobWorkspace } from './WorkspaceFiles';

export function conversationPhoto(items: Attachment[], path: string): Attachment | undefined {
  return items.find((item) => !item.original && item.mime === 'image/jpeg' && item.path === path);
}

export class NativeImageWorkspace implements FileJobWorkspace {
  private files: NativeWorkspaceFiles;
  private attachments: () => Attachment[];

  constructor(files: NativeWorkspaceFiles, attachments: () => Attachment[]) {
    this.files = files;
    this.attachments = attachments;
  }

  async readJobInput(path: string, maximum: number, cancellation: Cancellation): Promise<Uint8Array> {
    const photo = conversationPhoto(this.attachments(), path);
    if (!photo) { return this.files.readJobInput(path, maximum, cancellation); }
    const bytes = await readBoundedFile(Attachments.path(photo), Math.min(photo.size, maximum), cancellation);
    cancellation.check();
    return new Uint8Array(bytes);
  }

  createJobOutput(path: string, bytes: Uint8Array, cancellation: Cancellation): Promise<void> {
    return this.files.createJobOutput(path, bytes, cancellation);
  }
}
