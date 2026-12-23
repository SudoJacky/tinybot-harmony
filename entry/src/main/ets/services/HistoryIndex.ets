import { MessageData } from '../model/Conversation';

export const MESSAGE_SCOPE_PREFIX = 'thread-messages:';

// FTS4 phrase search over individual characters preserves substring matches even
// inside Chinese words, identifiers and punctuation. Only generated tokens enter MATCH.
function tokens(value: string, limit: number = value.length): string {
  let result = '';
  for (const ch of value) {
    if (limit-- === 0) { break; }
    const code = ch.charCodeAt(0);
    if (result) { result += ' '; }
    if ((code >= 97 && code <= 122) || (code >= 48 && code <= 57) ||
      (code >= 0x4e00 && code <= 0x9fff)) { result += ch; }
    else { result += 'u' + ch.codePointAt(0)!.toString(16); }
  }
  return result;
}

export function historyDocument(message: MessageData): string {
  let text = tokens(message.content.toLocaleLowerCase());
  for (const step of message.steps || []) {
    if (step.steering) { text += ' boundary ' + tokens(step.steering.text.toLocaleLowerCase()); }
  }
  return text;
}

export function historyPhrase(needle: string): string {
  // Bound the SQL expression. The original message is always checked for the full query.
  return '"' + tokens(needle, 64) + '"';
}
