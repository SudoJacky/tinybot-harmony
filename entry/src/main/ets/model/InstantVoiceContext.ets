import { ModelMessage } from './Agent';
import { answerSpeechText } from './AnswerSpeechText';
import { estimateContextTokens } from './ConversationContext';

export interface InstantVoiceTurn {
  input: string;
  spoken: string;
  interrupted: boolean;
}

const VOICE_PROMPT: string = 'You are in a spoken conversation. Reply in the language the user speaks, with the answer ' +
  'first and usually in two or three short sentences. Use plain spoken text. If an ambiguity changes the answer, ask one ' +
  'brief clarifying question. [Playback interrupted] is a playback event. The user may have heard only the preceding text.';

export function joinVoiceText(first: string, second: string): string {
  first = first.trim();
  second = second.trim();
  if (!first || !second) { return first || second; }
  const space = /[a-z0-9.,!?;:]$/i.test(first) && /^[a-z0-9]/i.test(second) ? ' ' : '';
  return first + space + second;
}

export function voiceAcknowledgement(text: string): boolean {
  const words = text.trim().toLowerCase().replace(/[。！？.!?,，\s]/g, '');
  return /^(?:[嗯唔哦噢]{1,3}|对对|是是|mhm|mmhmm|uhhuh)$/.test(words);
}

export function voiceEndpointDelay(text: string): number {
  return /(?:但是|因为|比如|以及|还有|如果|然后|(?:^|\s)(?:and|but|because|for example))[，,、\s]*$/i.test(text) ? 650 : 220;
}

export function voiceTurnMessages(turn: InstantVoiceTurn): ModelMessage[] {
  const messages: ModelMessage[] = [{ role: 'user', content: turn.input }];
  if (turn.spoken || turn.interrupted) {
    messages.push({ role: 'assistant', content: turn.spoken + (turn.interrupted ? '\n[Playback interrupted]' : '') });
  }
  return messages;
}

export function voiceRequest(history: InstantVoiceTurn[], summary: string, input: string, budget: number): ModelMessage[] {
  const system: ModelMessage = { role: 'system', content: VOICE_PROMPT };
  const user: ModelMessage = { role: 'user', content: input };
  let remaining = budget - estimateContextTokens([system, user]);
  if (remaining < 0) { return []; }
  if (summary) {
    const content = '\nEarlier conversation summary: ' + summary;
    const cost = estimateContextTokens([{ role: 'system', content: content }]);
    if (cost < remaining / 3) { system.content += content; remaining -= cost; }
  }
  const recent: ModelMessage[] = [];
  for (let index = history.length - 1; index >= 0; index--) {
    const turn = voiceTurnMessages(history[index]);
    const cost = estimateContextTokens(turn);
    if (cost > remaining) { break; }
    remaining -= cost;
    recent.unshift(...turn);
  }
  return [system].concat(recent, [user]);
}

export class VoiceSentences {
  private pending: string = '';

  push(text: string): string[] {
    this.pending += text;
    const segments: string[] = [];
    // A Latin full stop needs following whitespace, so a streamed decimal stays intact.
    let boundary = /[。！？!?]+[”’」』）)]*|\.(?=\s)|\n/.exec(this.pending);
    while (boundary) {
      const end = boundary.index + boundary[0].length;
      const segment = answerSpeechText(this.pending.slice(0, end));
      if (segment) { segments.push(segment); }
      this.pending = this.pending.slice(end);
      boundary = /[。！？!?]+[”’」』）)]*|\.(?=\s)|\n/.exec(this.pending);
    }
    return segments;
  }

  finish(): string {
    const text = answerSpeechText(this.pending);
    this.pending = '';
    return text;
  }
}
