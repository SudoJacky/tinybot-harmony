import { t } from './I18n';
import { Attachment, validateAttachments } from './Productivity';
import { FileAnnotation, validateFileAnnotations } from './FileAnnotation';
import { ThreadReference, validateThreadReferences } from './ThreadReferences';
export type InputMode = 'steer' | 'followUp';
export const MAX_PENDING_INPUTS: number = 20;
export const MAX_INPUT_TEXT: number = 24000;

export interface PendingInput {
  id: string;
  mode: InputMode;
  text: string;
  attachments?: Attachment[];
  annotations?: FileAnnotation[];
  references?: ThreadReference[];
}

export function validatePendingInput(input: PendingInput): void {
  if (!input || typeof input.id !== 'string' || !/^[A-Za-z0-9_-]{1,128}$/.test(input.id) ||
    (input.mode !== 'steer' && input.mode !== 'followUp') || typeof input.text !== 'string' ||
    (!input.text.trim() && !input.annotations?.length && !input.attachments?.length && !input.references?.length) || input.text.length > MAX_INPUT_TEXT) {
    throw new Error(t("待发送指令无效，正文需要 1 至 24000 字符。"));
  }
  if (input.attachments !== undefined) { validateAttachments(input.attachments); }
  if (input.annotations !== undefined) { validateFileAnnotations(input.annotations); }
  if (input.references !== undefined) { validateThreadReferences(input.references); }
}

export function validatePendingInputs(inputs: PendingInput[]): void {
  if (!Array.isArray(inputs) || inputs.length > MAX_PENDING_INPUTS) { throw new Error(t("每段对话最多保留 20 条待发送指令。")); }
  const ids = new Set<string>();
  for (const input of inputs) {
    validatePendingInput(input);
    if (ids.has(input.id)) { throw new Error(t("待发送指令 ID 重复。")); }
    ids.add(input.id);
  }
}

// Present the exact order in which resuming would drain the queue. Never sort the persisted array.
export function pendingInputOrder(inputs: PendingInput[]): PendingInput[] {
  return inputs.filter((item) => item.mode === 'steer').concat(inputs.filter((item) => item.mode === 'followUp'));
}

// Steering has priority; both lanes preserve insertion order. Paused queues are never drained.
export function nextPendingInput(inputs: PendingInput[], paused: boolean, steeringOnly: boolean = false): PendingInput | undefined {
  if (paused) { return undefined; }
  return inputs.find((input: PendingInput) => input.mode === 'steer') || (steeringOnly ? undefined : inputs[0]);
}
