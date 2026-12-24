import { VoiceAction } from './VoiceGesture';
import { t } from './I18n';
import { MAX_INPUT_TEXT } from './PendingInput';

// A dictation owns only its own draft updates. External edits always win.
export class DictationDraft {
  private original: string;
  private latest: string;

  constructor(draft: string) { this.original = draft; this.latest = draft; }

  update(current: string, transcript: string): string {
    if (current !== this.latest) { throw new Error(t('草稿已修改，语音输入已停止。')); }
    const text = transcript.trim();
    const next = this.original + (text && this.original && !/\s$/.test(this.original) ? '\n' : '') + text;
    if (next.length > MAX_INPUT_TEXT) { throw new Error(t('草稿超过 24000 字符，语音输入已停止。可复制本次识别的完整文字。')); }
    this.latest = next;
    return next;
  }
}

// The selected conversation can change before both composer properties have rendered.
export function dictationOwner(active: string, selected: string, visible: string, enabled: boolean): string {
  return enabled && active === selected && active === visible ? active : '';
}

export interface DictationResult {
  action: 'send' | 'edit' | 'recover';
  draft?: string;
}

export class ComposerDictation {
  readonly threadId: string;
  private readonly draft: DictationDraft;
  private action?: VoiceAction;

  constructor(threadId: string, original: string) {
    this.threadId = threadId;
    this.draft = new DictationDraft(original);
  }

  release(action: VoiceAction, preparing: boolean): boolean {
    if (this.action) { return false; }
    this.action = preparing ? 'cancel' : action;
    return this.action !== 'cancel';
  }

  finish(owner: string, current: string, text: string, interrupted: boolean = false): DictationResult | undefined {
    if (this.action === 'cancel') { return undefined; }
    const action = interrupted ? 'recover' : this.action;
    if (!action) { return undefined; }
    this.action = 'cancel';
    if (!owner || owner !== this.threadId) { return undefined; }
    return { action, draft: text.trim() ? this.draft.update(current, text) : undefined };
  }
}
