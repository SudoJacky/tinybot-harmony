import { audio } from '@kit.AudioKit';
import { speechRecognizer } from '@kit.CoreSpeechKit';
import { Diagnostics } from '../model/Diagnostics';
import { t } from '../model/I18n';
import { InstantVoiceEvents } from './InstantVoiceSession';

export const VOICE_PCM: audio.AudioStreamInfo = { samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_16000,
  channels: audio.AudioChannel.CHANNEL_1, sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
  encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW };

const FRAME_BYTES: number = 640; // 20 ms, mono S16LE at 16 kHz.
const START_FRAMES: number = 3;
const TAIL_FRAMES: number = 26;
const LEAD_FRAMES: number = 9;
const MAX_UTTERANCE_FRAMES: number = 2200;
const RECOGNIZER_DEADLINE: number = 5000;

interface Utterance {
  id: string;
  frames: Uint8Array[];
  ready: boolean;
  ending: boolean;
  finishing: boolean;
  capturedFrames: number;
}

export class InstantVoiceRecognition {
  private events?: InstantVoiceEvents;
  private engine?: speechRecognizer.SpeechRecognitionEngine;
  private capturer?: audio.AudioCapturer;
  private capture?: Utterance;
  private recognizing?: Utterance;
  private queued: Utterance[] = [];
  private preRoll: Uint8Array[] = [];
  private frame: Uint8Array = new Uint8Array(FRAME_BYTES);
  private offset: number = 0;
  private highFrames: number = 0;
  private lowFrames: number = 0;
  private noise: number = 120;
  private deadline: number = -1;
  private sequence: number = 0;
  private closed: boolean = false;
  private opening?: Promise<void>;

  start(events: InstantVoiceEvents): Promise<void> {
    this.events = events;
    this.opening = this.open();
    return this.opening;
  }

  private async open(): Promise<void> {
    const engine = await speechRecognizer.createEngine({ language: 'zh-CN', online: 1,
      extraParams: { recognizerMode: 'short' } });
    this.engine = engine;
    if (this.closed) { return; }
    engine.setListener({
      onStart: (id: string): void => {
        const turn = this.recognizing;
        if (this.closed || turn?.id !== id) { return; }
        clearTimeout(this.deadline);
        turn.ready = true;
        this.sendFrames(turn);
      },
      onEvent: (): void => {},
      onResult: (id: string, result: speechRecognizer.SpeechRecognitionResult): void => {
        if (this.recognizing?.id === id) { this.events?.transcript(result.result, result.isFinal || result.isLast); }
      },
      onComplete: (id: string): void => {
        if (this.recognizing?.id !== id || this.closed) { return; }
        clearTimeout(this.deadline);
        if (this.capture === this.recognizing) {
          this.capture = undefined;
          this.highFrames = 0;
          this.events?.activity(false);
        }
        this.recognizing = undefined;
        this.events?.settled();
        this.startNext();
      },
      onError: (id: string, code: number): void => {
        if (this.recognizing?.id === id) {
          Diagnostics.log('error', 'voice', 'instant_recognition_failed', { code: code });
          this.events?.failed(new Error('Speech recognition failed'));
        }
      }
    });
    const capturer = await audio.createAudioCapturer({ streamInfo: VOICE_PCM,
      capturerInfo: { source: audio.SourceType.SOURCE_TYPE_VOICE_COMMUNICATION, capturerFlags: 0 } });
    this.capturer = capturer;
    if (this.closed) { return; }
    capturer.on('readData', (buffer: ArrayBuffer) => this.read(buffer));
    await capturer.start();
  }

  private read(buffer: ArrayBuffer): void {
    if (this.closed) { return; }
    const data = new Uint8Array(buffer);
    for (let start = 0; start < data.length;) {
      const size = Math.min(FRAME_BYTES - this.offset, data.length - start);
      this.frame.set(data.subarray(start, start + size), this.offset);
      this.offset += size;
      start += size;
      if (this.offset === FRAME_BYTES) {
        const frame = this.frame;
        this.frame = new Uint8Array(FRAME_BYTES);
        this.offset = 0;
        this.accept(frame);
      }
    }
  }

  private accept(frame: Uint8Array): void {
    if (this.closed) { return; }
    const samples = new Int16Array(frame.buffer);
    let squares = 0;
    for (let index = 0; index < samples.length; index++) { squares += samples[index] * samples[index]; }
    const rms = Math.sqrt(squares / samples.length);
    const hasVoice = rms >= Math.max(260, this.noise * 2.8);
    const turn = this.capture;
    if (turn) {
      this.lowFrames = hasVoice ? 0 : this.lowFrames + 1;
      turn.frames.push(frame);
      turn.capturedFrames++;
      if (this.lowFrames >= TAIL_FRAMES || turn.capturedFrames >= MAX_UTTERANCE_FRAMES) {
        this.capture = undefined;
        this.highFrames = 0;
        turn.ending = true;
        this.events?.activity(false, Date.now() - this.lowFrames * 20);
      }
      if (turn === this.recognizing) { this.sendFrames(turn); }
      return;
    }
    if (!hasVoice) { this.noise = this.noise * 0.97 + rms * 0.03; }
    this.preRoll.push(frame);
    if (this.preRoll.length > LEAD_FRAMES) { this.preRoll.shift(); }
    this.highFrames = hasVoice ? this.highFrames + 1 : 0;
    if (this.highFrames < START_FRAMES) { return; }
    this.lowFrames = 0;
    const next: Utterance = { id: 'instant-' + Date.now() + '-' + ++this.sequence, frames: this.preRoll,
      ready: false, ending: false, finishing: false, capturedFrames: this.preRoll.length };
    this.preRoll = [];
    this.capture = next;
    this.queued.push(next);
    this.events?.activity(true);
    this.startNext();
  }

  private startNext(): void {
    if (this.closed || this.recognizing || this.queued.length === 0) { return; }
    const engine = this.engine;
    if (!engine) { this.events?.failed(new Error('Speech recognizer is not ready')); return; }
    const turn = this.queued.shift() as Utterance;
    this.recognizing = turn;
    this.scheduleDeadline(turn);
    try {
      engine.startListening({ sessionId: turn.id,
        audioInfo: { audioType: 'pcm', sampleRate: 16000, soundChannel: 1, sampleBit: 16 },
        extraParams: { recognitionMode: 1, vadBegin: 2000, vadEnd: 1400, maxAudioDuration: 46000 } });
    } catch (error) { this.events?.failed(error as Error); }
  }

  private sendFrames(turn: Utterance): void {
    if (this.closed || !turn.ready || turn.finishing) { return; }
    const engine = this.engine;
    if (!engine) { return; }
    try {
      for (const frame of turn.frames) { engine.writeAudio(turn.id, frame); }
      turn.frames = [];
      if (turn.ending) {
        turn.finishing = true;
        this.scheduleDeadline(turn);
        engine.finish(turn.id);
      }
    } catch (error) { this.events?.failed(error as Error); }
  }

  private scheduleDeadline(turn: Utterance): void {
    clearTimeout(this.deadline);
    this.deadline = setTimeout(() => {
      if (this.recognizing === turn) { this.events?.failed(new Error('Speech recognition timed out')); }
    }, RECOGNIZER_DEADLINE);
  }

  async close(): Promise<void> {
    this.closed = true;
    this.events = undefined;
    clearTimeout(this.deadline);
    this.capture = undefined;
    this.queued = [];
    this.preRoll = [];
    try { await this.opening; }
    catch (error) { Diagnostics.log('warn', 'voice', 'instant_recognition_failed', undefined, error as Error); }
    const engine = this.engine;
    this.engine = undefined;
    try { engine?.shutdown(); }
    finally {
      this.recognizing = undefined;
      const capturer = this.capturer;
      this.capturer = undefined;
      await capturer?.release();
    }
  }
}
