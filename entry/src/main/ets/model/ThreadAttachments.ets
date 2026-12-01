import { Attachment } from './Productivity';
import { storedContinuations } from './TurnVersions';
import { ThreadData } from './Conversation';
import { toolReceipts } from './Agent';

export function threadAttachments(thread: ThreadData): Attachment[] {
  const messages = storedContinuations(thread).flatMap((path) => path.messages);
  const result = (thread.attachments || []).slice();
  result.push(...(thread.pendingInputs || []).flatMap((input) => input.attachments || []));
  for (const message of messages) {
    result.push(...message.attachments || []);
    for (const step of message.steps || []) {
      result.push(...step.steering?.attachments || []);
      for (const tool of toolReceipts(step.tools)) { if (tool.previewScreenshot) { result.push(tool.previewScreenshot.image); }
        if (tool.inspectedImage) { result.push(tool.inspectedImage); }
        for (const frame of tool.browserObservation?.frames || []) { result.push(frame.image); } }
    }
  }
  return result;
}
