import { abilityAccessCtrl, common } from '@kit.AbilityKit';
import { audio } from '@kit.AudioKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { textToSpeech } from '@kit.CoreSpeechKit';
import { Diagnostics } from '../model/Diagnostics';
import { t } from '../model/I18n';
import { InstantVoiceRecognition, VOICE_PCM } from './InstantVoiceRecognition';
import { InstantVoiceAudio, InstantVoiceEvents } from './InstantVoiceSession';

interface Playback {
  id: string;
  chunks: Uint8Array[];
  offset: number;
  firstFrame: number;
  lastFrame: number;
  started: () => void;
  reachedSpeaker: boolean;
  synthesized: boolean;
  lastProgressAt: number;
  resolve: (played: boolean) => void;
  reject: (error: Error) => void;
}

export class NativeInstantVoiceAudio implements InstantVoiceAudio {
  private static cleanup: Promise<void> = Promise.resolve();
  private readonly context: common.UIAbilityContext;
  private readonly recognition: InstantVoiceRecognition = new InstantVoiceRecognition();
  private tts?: textToSpeech.TextToSpeechEngine;
  private renderer?: audio.AudioRenderer;
  private opening?: Promise<void>;
  private controls: Promise<void> = Promise.resolve();
  private playback?: Playback;
  private timer: number = -1;
  private closed: boolean = false;
  private paused: boolean = false;
  private framesWritten: number = 0;
  private playedPosition: number = 0;
  private generation: number = 0;
  private requestSequence: number = 0;

  constructor(context: common.UIAbilityContext) { this.context = context; }

  start(events: InstantVoiceEvents): Promise<void> {
    this.opening = this.open(events);
    return this.opening;
  }

  private async open(events: InstantVoiceEvents): Promise<void> {
    if (!canIUse('SystemCapability.AI.SpeechRecognizer') || !canIUse('SystemCapability.AI.TextToSpeech')) {
      throw new Error(t('此设备不支持即时语音。'));
    }
    const manager = abilityAccessCtrl.createAtManager();
    const permission = await manager.requestPermissionsFromUser(this.context, ['ohos.permission.MICROPHONE']);
    if (this.closed) { return; }
    if (permission.authResults[0] !== abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED) {
      throw new Error(t('未获得麦克风权限，请在系统设置中允许 Tinybot 使用麦克风。'));
    }
    await NativeInstantVoiceAudio.cleanup;
    if (this.closed) { return; }
    const tts = await textToSpeech.createEngine({ language: 'zh-CN', person: 0, online: 1,
      extraParams: { name: 'TinybotInstantVoice', style: 'interaction-broadcast', locate: 'CN' } });
    this.tts = tts;
    if (this.closed) { return; }
    tts.setListener({
      onStart: (id: string, response: textToSpeech.StartResponse): void => {
        const job = this.playback;
        if (job?.id === id && (response.sampleRate !== 16000 || response.sampleBit !== 16 || response.audioChannel !== 1)) {
          this.reject(job, new Error('Unexpected voice synthesis PCM format'));
        }
      },
      onData: (id: string, pcm: ArrayBuffer): void => {
        const job = this.playback;
        if (job?.id === id && pcm.byteLength) { job.chunks.push(new Uint8Array(pcm.slice(0))); }
      },
      onComplete: (id: string, response: textToSpeech.CompleteResponse): void => {
        const job = this.playback;
        if (job?.id === id && response.type === 0) { job.synthesized = true; }
      },
      onStop: (id: string): void => {
        const job = this.playback;
        if (job?.id === id) { this.reject(job, new Error('Synthesis stopped unexpectedly')); }
      },
      onError: (id: string, code: number): void => {
        const job = this.playback;
        if (job?.id === id) {
          Diagnostics.log('error', 'voice', 'instant_synthesis_failed', { code: code });
          this.reject(job, new Error('Speech synthesis failed'));
        }
      }
    });
    const renderer = await audio.createAudioRenderer({ streamInfo: VOICE_PCM,
      rendererInfo: { usage: audio.StreamUsage.STREAM_USAGE_VOICE_COMMUNICATION, rendererFlags: 0 } });
    this.renderer = renderer;
    if (this.closed) { return; }
    renderer.on('writeData', (buffer: ArrayBuffer) => this.fill(buffer));
    await renderer.start();
    if (this.closed) { return; }
    await renderer.setDefaultOutputDevice(audio.DeviceType.SPEAKER);
    if (this.closed) { return; }
    await this.recognition.start(events);
    if (this.closed) { return; }
    this.timer = setInterval(() => this.checkPlayback(), 40);
  }

  async play(text: string, started: () => void): Promise<boolean> {
    const generation = this.generation;
    await this.controls;
    if (this.closed || this.generation !== generation) { return false; }
    const tts = this.tts;
    if (!tts || this.playback) { throw new Error('Instant Voice playback is not ready'); }
    return new Promise<boolean>((resolve, reject) => {
      const job: Playback = { id: 'Instant' + Date.now() + ++this.requestSequence, chunks: [], offset: 0,
        firstFrame: -1, lastFrame: -1, started: started, reachedSpeaker: false, synthesized: false,
        lastProgressAt: Date.now(), resolve: resolve, reject: reject };
      this.playback = job;
      try {
        tts.speak(text, { requestId: job.id,
          extraParams: { languageContext: 'zh-CN', playType: 0, soundChannel: 1, audioType: 'pcm' } });
      } catch (error) { this.reject(job, error as Error); }
    });
  }

  setPaused(paused: boolean): Promise<void> {
    this.paused = paused;
    const startedAt = Date.now();
    if (paused) { this.checkPlayback(true); }
    return this.control(async () => {
      const renderer = this.renderer;
      if (!renderer || this.closed || this.paused !== paused) { return; }
      if (paused && renderer.state === audio.AudioState.STATE_RUNNING && (this.playback?.firstFrame ?? -1) >= 0) {
        await renderer.pause();
        Diagnostics.log('info', 'voice', 'instant_renderer_paused', { elapsedMs: Date.now() - startedAt });
      }
      if (!paused && renderer.state === audio.AudioState.STATE_PAUSED) { await renderer.start(); }
      const job = this.playback;
      if (job) { job.lastProgressAt = Date.now(); }
    });
  }

  discard(): Promise<void> {
    this.generation++;
    const job = this.playback;
    this.playback = undefined;
    job?.resolve(false);
    return this.control(async () => {
      if (!job || this.closed) { return; }
      try { if (!job.synthesized) { this.tts?.stop(); } }
      finally {
        if (job.firstFrame >= 0) {
          await this.renderer?.flush();
          this.framesWritten = 0;
          this.playedPosition = 0;
        }
      }
    });
  }

  close(): Promise<void> {
    if (this.closed) { return NativeInstantVoiceAudio.cleanup; }
    this.closed = true;
    this.generation++;
    clearInterval(this.timer);
    const job = this.playback;
    this.playback = undefined;
    job?.resolve(false);
    const cleaning = this.release();
    NativeInstantVoiceAudio.cleanup = cleaning.catch(() => {}); // The caller reports cleanup errors.
    return cleaning;
  }

  private async release(): Promise<void> {
    try { await this.opening; }
    catch (error) { Diagnostics.log('warn', 'voice', 'instant_start_failed', undefined, error as Error); }
    await this.controls;
    try { await this.recognition.close(); }
    finally {
      const renderer = this.renderer;
      this.renderer = undefined;
      const tts = this.tts;
      this.tts = undefined;
      try { await renderer?.release(); }
      finally { tts?.shutdown(); }
    }
  }

  private control(operation: () => Promise<void>): Promise<void> {
    const result = this.controls.then(operation);
    // The initiating caller handles a failed operation. Cleanup still gets its turn.
    this.controls = result.catch(() => {});
    return result;
  }

  private fill(buffer: ArrayBuffer): audio.AudioDataCallbackResult {
    const job = this.playback;
    if (this.closed || this.paused || !job || !job.chunks.length) { return audio.AudioDataCallbackResult.INVALID; }
    const destination = new Uint8Array(buffer);
    destination.fill(0);
    let written = 0;
    while (written < destination.length && job.chunks.length > 0) {
      const chunk = job.chunks[0];
      const count = Math.min(destination.length - written, chunk.length - job.offset);
      destination.set(chunk.subarray(job.offset, job.offset + count), written);
      job.offset += count;
      written += count;
      if (job.offset === chunk.length) {
        job.chunks.shift();
        job.offset = 0;
      }
    }
    if (job.firstFrame < 0) { job.firstFrame = this.framesWritten; }
    job.lastFrame = this.framesWritten + written / 2;
    this.framesWritten += destination.length / 2;
    return audio.AudioDataCallbackResult.VALID;
  }

  private checkPlayback(beforePause: boolean = false): void {
    const job = this.playback;
    const renderer = this.renderer;
    if (!job || !renderer || this.closed || (this.paused && !beforePause)) { return; }
    try {
      if (job.firstFrame >= 0 && renderer.state === audio.AudioState.STATE_RUNNING) {
        let frame: number;
        try { frame = renderer.getAudioTimestampInfoSync().framePos; }
        catch (error) {
          // The timestamp can be unavailable until the first PCM frame reaches the output route.
          const detail = error as BusinessError;
          if (!job.reachedSpeaker && detail.code === 6800103 && Date.now() - job.lastProgressAt < 4000) { return; }
          this.reject(job, error as Error);
          return;
        }
        if (frame < this.playedPosition) { throw new Error('The voice playback route changed'); }
        if (frame <= this.framesWritten && frame > this.playedPosition) {
          this.playedPosition = frame;
          job.lastProgressAt = Date.now();
        }
        if (!job.reachedSpeaker && this.playedPosition > job.firstFrame) {
          job.reachedSpeaker = true;
          job.started();
        }
        if (job.synthesized && !job.chunks.length && this.playedPosition >= job.lastFrame) {
          this.playback = undefined;
          job.resolve(true);
          return;
        }
      }
      if (job.synthesized && job.firstFrame < 0 && !job.chunks.length) { throw new Error('Synthesis returned no audio'); }
      const timeout = job.firstFrame < 0 ? 12000 : 4000;
      if (Date.now() - job.lastProgressAt > timeout) { throw new Error('Voice playback stopped advancing'); }
    } catch (error) { this.reject(job, error as Error); }
  }

  private reject(job: Playback, error: Error): void {
    if (this.playback !== job) { return; }
    this.playback = undefined;
    job.reject(error);
  }
}
