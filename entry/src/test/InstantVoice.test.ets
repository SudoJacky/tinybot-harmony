import { describe, expect, it } from '@ohos/hypium';
import { ModelMessage, ModelTurn, ToolDefinition } from '../main/ets/model/Agent';
import { VoiceSentences } from '../main/ets/model/InstantVoiceContext';
import { Cancellation } from '../main/ets/services/Cancellation';
import { InstantVoiceAudio, InstantVoiceEvents, InstantVoiceSession } from '../main/ets/services/InstantVoiceSession';
import { ModelSession } from '../main/ets/services/providers/Provider';

interface ModelCall {
  messages: ModelMessage[];
  cancellation: Cancellation;
  emit: (text: string) => void;
  finish: (turn: ModelTurn) => void;
}

class FakeVoiceModel implements ModelSession {
  calls: ModelCall[] = [];

  stream(messages: ModelMessage[], _tools: ToolDefinition[], cancellation: Cancellation,
    onText: (text: string) => void): Promise<ModelTurn> {
    return new Promise<ModelTurn>((resolve) =>
      this.calls.push({ messages: messages, cancellation: cancellation, emit: onText, finish: resolve }));
  }
}

interface PlayedSentence {
  text: string;
  start: () => void;
  finish: (played: boolean) => void;
}

class FakeVoiceAudio implements InstantVoiceAudio {
  events?: InstantVoiceEvents;
  sentences: PlayedSentence[] = [];
  running?: PlayedSentence;
  paused: boolean = false;
  discards: number = 0;

  start(events: InstantVoiceEvents): Promise<void> {
    this.events = events;
    return Promise.resolve();
  }

  speech(text: string): void {
    this.events?.activity(true);
    this.events?.transcript(text, true);
    this.events?.activity(false);
    this.events?.settled();
  }

  play(text: string, started: () => void): Promise<boolean> {
    return new Promise<boolean>((resolve) => {
      const next: PlayedSentence = { text: text, start: started, finish: (played) => {
        this.running = undefined;
        resolve(played);
      } };
      this.running = next;
      this.sentences.push(next);
    });
  }

  setPaused(paused: boolean): Promise<void> { this.paused = paused; return Promise.resolve(); }

  discard(): Promise<void> {
    this.discards++;
    this.running?.finish(false);
    return Promise.resolve();
  }

  close(): Promise<void> {
    this.running?.finish(false);
    this.events = undefined;
    return Promise.resolve();
  }
}

async function until(predicate: () => boolean): Promise<void> {
  const deadline = Date.now() + 2500;
  while (!predicate()) {
    if (Date.now() >= deadline) { throw new Error('Timed out waiting for the voice turn'); }
    await new Promise<void>((resolve) => setTimeout(resolve, 10));
  }
}

export default function instantVoiceTests(): void {
  describe('InstantVoice', () => {
    it('holds_audio_until_recognition_settles_and_discards_stale_preflight', 0, async () => {
      const model = new FakeVoiceModel();
      const audio = new FakeVoiceAudio();
      const session = new InstantVoiceSession(audio, { model: model, inputBudget: 4096 });
      await session.start();
      try {
        audio.speech('算一年的费用');
        expect(model.calls.length).assertEqual(1);
        const first = model.calls[0];
        first.emit('这是旧回答。');
        expect(audio.sentences.length).assertEqual(0);

        audio.events?.activity(true);
        audio.events?.transcript('按每月三千', true);
        audio.events?.activity(false);
        expect(first.cancellation.cancelled).assertTrue();
        first.emit('这段也过期了。');
        first.finish({ content: '', toolCalls: [] });
        await new Promise<void>((resolve) => setTimeout(resolve, 270));
        expect(model.calls.length).assertEqual(1);
        audio.events?.settled();

        await until(() => model.calls.length === 2);
        const second = model.calls[1];
        expect(second.messages[second.messages.length - 1].content).assertEqual('算一年的费用按每月三千');
        second.emit('一共三万六千。');
        second.finish({ content: '一共三万六千。', toolCalls: [] });
        await until(() => audio.sentences.length === 1);
        expect(audio.sentences[0].text).assertEqual('一共三万六千。');
      } finally { session.close(); }
    });

    it('resumes_after_an_acknowledgement_and_keeps_only_completed_audio_after_barge_in', 0, async () => {
      const model = new FakeVoiceModel();
      const audio = new FakeVoiceAudio();
      const session = new InstantVoiceSession(audio, { model: model, inputBudget: 4096 });
      await session.start();
      try {
        audio.speech('说两点');
        model.calls[0].emit('第一点先执行。第二点待讨论。');
        model.calls[0].finish({ content: '第一点先执行。第二点待讨论。', toolCalls: [] });
        await until(() => audio.sentences.length === 1);
        audio.sentences[0].start();
        audio.sentences[0].finish(true);
        await until(() => audio.sentences.length === 2);
        audio.sentences[1].start();

        audio.speech('嗯');
        expect(audio.paused).assertTrue();
        await until(() => !audio.paused);
        expect(audio.discards).assertEqual(0);

        audio.speech('等等，解释第一点');
        expect(audio.paused).assertTrue();
        await until(() => model.calls.length === 2);
        const context = model.calls[1].messages;
        expect(audio.discards).assertEqual(1);
        expect(context.length).assertEqual(4);
        expect(context[1].content).assertEqual('说两点');
        expect(context[2].content).assertEqual('第一点先执行。\n[Playback interrupted]');
        expect(context[3].content).assertEqual('等等，解释第一点');
      } finally { session.close(); }
    });

    it('does_not_split_a_decimal_across_deltas', 0, () => {
      const sentences = new VoiceSentences();
      expect(sentences.push('金额是 3.').length).assertEqual(0);
      expect(sentences.push('14 元。')[0]).assertEqual('金额是 3.14 元。');
    });
  });
}
