import { Attachment } from './Productivity';
import { storedContinuations } from './TurnVersions';
import { MessageData, ThreadData } from './Conversation';
import { toolReceipts } from './Agent';

export function threadAttachments(thread: ThreadData, records: MessageData[] = thread.messages): Attachment[] {
  const result = (thread.attachments || []).slice();
  for (const input of thread.pendingInputs || []) {
    if (input.attachments) { result.push(...input.attachments); }
  }
  for (const path of storedContinuations(thread, records)) {
    for (const message of path.messages) {
      if (message.attachments) { result.push(...message.attachments); }
      for (const step of message.steps || []) {
        if (step.steering?.attachments) { result.push(...step.steering.attachments); }
        for (const tool of toolReceipts(step.tools)) {
          if (tool.previewScreenshot) { result.push(tool.previewScreenshot.image); }
          if (tool.inspectedImage) { result.push(tool.inspectedImage); }
          for (const frame of tool.browserObservation?.frames || []) { result.push(frame.image); }
        }
      }
    }
  }
  return result;
}
