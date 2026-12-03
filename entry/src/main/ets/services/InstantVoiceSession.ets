import { ModelMessage } from '../model/Agent';
import { estimateContextTokens } from '../model/ConversationContext';
import { Diagnostics } from '../model/Diagnostics';
import { t } from '../model/I18n';
import { InstantVoiceTurn, joinVoiceText, voiceAcknowledgement, voiceEndpointDelay, voiceRequest,
  voiceTurnMessages, VoiceSentences } from '../model/InstantVoiceContext';
import { Cancellation } from './Cancellation';
import { ModelSession } from './providers/Provider';

export type InstantVoicePhase = 'starting' | 'listening' | 'thinking' | 'speaking' | 'paused' | 'error' | 'closed';

export interface InstantVoiceTarget {
  model: ModelSession;
  inputBudget: number;
}

export interface InstantVoiceEvents {
  activity: (speaking: boolean, speechEndedAt?: number) => void;
  transcript: (text: string, final: boolean) => void;
  settled: () => void;
  failed: (error: Error) => void;
}

export interface InstantVoiceAudio {
  start(events: InstantVoiceEvents): Promise<void>;
  play(text: string, started: () => void): Promise<boolean>;
  setPaused(paused: boolean): Promise<void>;
  discard(): Promise<void>;
  close(): Promise<void>;
}

interface VoiceReply {
  input: string;
  cancellation: Cancellation;
  sentences: VoiceSentences;
  queue: string[];
  spoken: string;
  startedAt: number;
  speechEndedAt: number;
  committed: boolean;
  audible: boolean;
  pumping: boolean;
  complete: boolean;
}

const RECOGNITION_SETTLE_LIMIT: number = 1400;
const SUMMARY_THRESHOLD: number = 10;
const RECENT_TURNS: number = 6;
const MAX_RETAINED_TURNS: number = 64;

@Observed
export class InstantVoiceSession {
  phase: InstantVoicePhase = 'starting';
  userSpeaking: boolean = false;
  error: string = '';
  private readonly audio: InstantVoiceAudio;
  private readonly target: InstantVoiceTarget;
  private closed: boolean = false;
  private quietAt: number = 0;
  private speechEndedAt: number = 0;
  private pendingSpeech: number = 0;
  private timer: number = -1;
  private paused: boolean = false;
  private stable: string = '';
  private interim: string = '';
  private preflightUsed: boolean = false;
  private reply?: VoiceReply;
  private history: InstantVoiceTurn[] = [];
  private summary: string = '';
  private summaryWork?: Cancellation;

  constructor(audio: InstantVoiceAudio, target: InstantVoiceTarget) {
    this.audio = audio;
    this.target = target;
  }

  async start(): Promise<void> {
    try {
      await this.audio.start({
        activity: (speaking, speechEndedAt) => this.activity(speaking, speechEndedAt),
        transcript: (text, final) => this.transcript(text, final),
        settled: () => { this.pendingSpeech--; this.considerEndpoint(); },
        failed: (error) => this.fail('audio_failed', error, t('即时语音设备出现错误，请重新打开。'))
      });
      if (!this.closed) { this.refresh(); }
    } catch (error) {
      this.fail('start_failed', error as Error, (error as Error).message || t('无法启动即时语音。'));
    }
  }

  close(): void {
    this.shutdown();
    this.phase = 'closed';
  }

  interrupt(): void {
    if (this.closed || !this.reply) { return; }
    this.stopReply(this.reply, true, 'manual_interrupt');
    this.resetInput();
    this.setPaused(false);
    this.refresh();
  }

  private activity(speaking: boolean, speechEndedAt?: number): void {
    if (this.closed) { return; }
    this.userSpeaking = speaking;
    clearTimeout(this.timer);
    if (speaking) {
      this.pendingSpeech++;
      this.quietAt = 0;
      this.summaryWork?.cancel();
      this.setPaused(true);
    } else {
      this.quietAt = Date.now();
      this.speechEndedAt = speechEndedAt ?? this.quietAt;
      this.considerEndpoint();
    }
    this.refresh();
  }

  private transcript(text: string, final: boolean): void {
    if (this.closed) { return; }
    if (!this.userSpeaking && !this.quietAt) {
      this.quietAt = Date.now();
      this.speechEndedAt = this.quietAt;
      this.summaryWork?.cancel();
      this.setPaused(true);
    }
    if (final) {
      this.stable = joinVoiceText(this.stable, text);
      this.interim = '';
    } else {
      this.interim = text;
    }
    const reply = this.reply;
    if (reply && !reply.audible && reply.input !== joinVoiceText(this.stable, this.interim)) {
      this.stopReply(reply, false, 'transcript_changed');
    }
    if (!this.userSpeaking) { this.considerEndpoint(); }
    this.refresh();
  }

  private considerEndpoint(): void {
    clearTimeout(this.timer);
    if (this.closed || this.userSpeaking || !this.quietAt) { return; }
    const elapsed = Date.now() - this.quietAt;
    const awaitingTranscript = this.pendingSpeech > 0 || !!this.interim;
    if (awaitingTranscript && elapsed >= RECOGNITION_SETTLE_LIMIT) {
      this.fail('transcript_timeout', new Error('Final transcript missing'), t('语音识别未完成，请重新打开后再试。'));
      return;
    }
    const remaining = (awaitingTranscript ? RECOGNITION_SETTLE_LIMIT : voiceEndpointDelay(this.stable)) - elapsed;
    if (remaining > 0) {
      if (!this.interim && this.stable && !this.reply && !this.preflightUsed) {
        this.preflightUsed = true;
        this.generate(this.stable, false);
      }
      this.timer = setTimeout(() => this.considerEndpoint(), remaining);
      return;
    }
    const reply = this.reply;
    const input = this.stable;
    if (reply?.audible && (!input || voiceAcknowledgement(input))) {
      Diagnostics.log('info', 'voice', 'instant_interruption_resumed', { elapsedMs: elapsed });
      this.resetInput();
      this.setPaused(false);
      this.pump(reply);
    } else if (input) {
      this.quietAt = 0;
      if (reply && (reply.audible || reply.input !== input)) {
        this.stopReply(reply, true, reply.audible ? 'barge_in' : 'transcript_changed');
      }
      this.setPaused(false);
      const candidate = this.reply;
      if (candidate) {
        candidate.committed = true;
        candidate.speechEndedAt = this.speechEndedAt;
        Diagnostics.log('info', 'voice', 'instant_preflight_adopted', { elapsedMs: Date.now() - candidate.startedAt });
        this.pump(candidate);
      } else {
        this.generate(input, true);
      }
    } else {
      this.resetInput();
      this.setPaused(false);
    }
    this.refresh();
  }

  private generate(input: string, committed: boolean): void {
    const messages = voiceRequest(this.history, this.summary, input, this.target.inputBudget);
    if (!messages.length) {
      if (committed) { this.fail('input_limit', new Error('Voice input exceeds budget'), t('这段语音太长，请缩短后重试。')); }
      return;
    }
    this.summaryWork?.cancel();
    const reply: VoiceReply = { input: input, cancellation: new Cancellation(), sentences: new VoiceSentences(),
      queue: [], spoken: '', startedAt: Date.now(), speechEndedAt: this.speechEndedAt, committed: committed, audible: false, pumping: false, complete: false };
    this.reply = reply;
    this.request(reply, messages);
  }

  private async request(reply: VoiceReply, messages: ModelMessage[]): Promise<void> {
    try {
      let hasText = false;
      const result = await this.target.model.stream(messages, [], reply.cancellation, (text) => {
        if (this.reply !== reply) { return; }
        if (!hasText && text.length > 0) {
          hasText = true;
          Diagnostics.log('info', 'voice', 'instant_first_text', { elapsedMs: Date.now() - reply.startedAt });
        }
        reply.queue.push(...reply.sentences.push(text));
        this.pump(reply);
      }, { maxOutputTokens: 1024, usagePurpose: 'instant_voice' });
      if (this.reply !== reply) { return; }
      if (result.toolCalls.length > 0) { throw new Error('Unexpected tool call in Instant Voice'); }
      if (!hasText) { reply.queue.push(...reply.sentences.push(result.content)); }
      const last = reply.sentences.finish();
      if (last) { reply.queue.push(last); }
      if (!reply.queue.length && !reply.pumping && !reply.spoken) { throw new Error('No speakable text'); }
      reply.complete = true;
      this.pump(reply);
    } catch (error) {
      if (this.reply !== reply) { return; }
      if (reply.committed) {
        this.fail('model_failed', error as Error, t('模型暂时无法完成语音回答，请重新打开后再试。'));
      } else {
        this.reply = undefined;
        Diagnostics.log('warn', 'voice', 'instant_preflight_failed', { elapsedMs: Date.now() - reply.startedAt });
      }
    }
  }

  private async pump(reply: VoiceReply): Promise<void> {
    if (reply.pumping || this.reply !== reply || !reply.committed || this.paused) { return; }
    reply.pumping = true;
    try {
      while (this.reply === reply && !this.paused && reply.queue.length > 0) {
        const text = reply.queue.shift() as string;
        const played = await this.audio.play(text, () => {
          if (this.reply !== reply || reply.audible) { return; }
          reply.audible = true;
          if (this.paused) {
            if (this.stable.startsWith(reply.input)) { this.stable = this.stable.slice(reply.input.length).trim(); }
            this.preflightUsed = false;
          } else {
            this.resetInput();
          }
          const now = Date.now();
          Diagnostics.log('info', 'voice', 'instant_first_audio', { elapsedMs: now - reply.startedAt,
            delayMs: now - reply.speechEndedAt });
          this.refresh();
        });
        if (this.reply !== reply) { return; }
        if (!played) { throw new Error('Voice playback ended before the sentence finished'); }
        reply.spoken = joinVoiceText(reply.spoken, text);
      }
      if (this.reply === reply && !this.paused && reply.complete && !reply.queue.length) {
        this.remember(reply, false);
        this.reply = undefined;
        this.resetInput();
        this.compact();
        this.refresh();
      }
    } catch (error) {
      if (this.reply === reply) { this.fail('playback_failed', error as Error, t('系统朗读失败，请重新打开后再试。')); }
    } finally { reply.pumping = false; }
  }

  private stopReply(reply: VoiceReply, keepAudible: boolean, event: string): void {
    this.reply = undefined;
    reply.cancellation.cancel();
    if (keepAudible && reply.audible) {
      this.remember(reply, !reply.complete || reply.pumping || reply.queue.length > 0);
    }
    Diagnostics.log('info', 'voice', 'instant_' + event, { elapsedMs: Date.now() - reply.startedAt });
    this.audio.discard().catch((error: Error) => this.fail('discard_failed', error, t('无法停止语音播放。')));
  }

  private resetInput(): void {
    clearTimeout(this.timer);
    this.quietAt = 0;
    this.speechEndedAt = 0;
    this.stable = '';
    this.interim = '';
    this.preflightUsed = false;
  }

  private setPaused(paused: boolean): void {
    if (paused === this.paused) { return; }
    this.paused = paused;
    this.audio.setPaused(paused).catch((error: Error) => this.fail('pause_failed', error, t('无法控制语音播放。')));
  }

  private refresh(): void {
    if (this.closed) { return; }
    const reply = this.reply;
    this.phase = reply?.audible ? this.paused ? 'paused' : 'speaking' :
      reply?.committed && !this.paused ? 'thinking' : 'listening';
  }

  private remember(reply: VoiceReply, interrupted: boolean): void {
    this.history.push({ input: reply.input, spoken: reply.spoken, interrupted: interrupted });
    if (this.history.length > MAX_RETAINED_TURNS) { this.history.shift(); }
  }

  private async compact(): Promise<void> {
    if (this.history.length < SUMMARY_THRESHOLD) { return; }
    const oldest = this.history.slice(0, this.history.length - RECENT_TURNS);
    const messages: ModelMessage[] = [{ role: 'system', content: 'Summarize this spoken conversation briefly. Preserve ' +
      'confirmed facts, constraints and corrections. [Playback interrupted] means only the preceding words were played.' }];
    if (this.summary) { messages.push({ role: 'user', content: 'Earlier summary: ' + this.summary }); }
    let count = 0;
    for (const turn of oldest) {
      const next = messages.concat(voiceTurnMessages(turn));
      if (estimateContextTokens(next) > this.target.inputBudget) { break; }
      messages.push(...voiceTurnMessages(turn));
      count++;
    }
    if (!count) { return; }
    messages.push({ role: 'user', content: 'Update the earlier summary using the conversation above.' });
    const work = new Cancellation();
    this.summaryWork = work;
    try {
      const result = await this.target.model.stream(messages, [], work, () => {},
        { maxOutputTokens: 480, usagePurpose: 'instant_voice_summary' });
      if (work.cancelled || this.summaryWork !== work) { return; }
      if (result.toolCalls.length || !result.content.trim()) { throw new Error('Invalid voice summary'); }
      this.summary = result.content;
      this.history.splice(0, count);
    } catch (error) {
      if (!work.cancelled) { Diagnostics.log('warn', 'voice', 'instant_summary_failed', undefined, error as Error); }
    } finally {
      if (this.summaryWork === work) { this.summaryWork = undefined; }
    }
  }

  private fail(stage: string, error: Error, message: string): void {
    if (this.closed) { return; }
    Diagnostics.log('error', 'voice', 'instant_' + stage, undefined, error);
    this.shutdown();
    this.error = message;
    this.phase = 'error';
  }

  private shutdown(): void {
    if (this.closed) { return; }
    this.closed = true;
    this.resetInput();
    this.userSpeaking = false;
    const reply = this.reply;
    this.reply = undefined;
    reply?.cancellation.cancel();
    this.summaryWork?.cancel();
    this.summaryWork = undefined;
    this.history = [];
    this.summary = '';
    this.audio.close().catch((error: Error) =>
      Diagnostics.log('error', 'voice', 'instant_cleanup_failed', undefined, error));
  }
}
