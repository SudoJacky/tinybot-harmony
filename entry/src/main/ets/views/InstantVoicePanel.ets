import { common } from '@kit.AbilityKit';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { IconButton } from '../common/Widgets';
import { Space } from '../common/Theme';
import { SpeechOrb } from '../common/SpeechOrb';
import { t } from '../model/I18n';
import { NativeInstantVoiceAudio } from '../services/InstantVoiceAudio';
import { InstantVoiceSession, InstantVoiceTarget } from '../services/InstantVoiceSession';
import { SpeechPhase } from '../services/SpeechInput';

@Component
export struct InstantVoicePanel {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @State private session: InstantVoiceSession | undefined = undefined;
  @State private openingError: string = '';
  createTarget: () => InstantVoiceTarget = () => { throw new Error('Voice model is unavailable'); };
  onClose: () => void = () => {};

  aboutToAppear(): void {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.session = new InstantVoiceSession(new NativeInstantVoiceAudio(context), this.createTarget());
      this.session.start();
    } catch (error) { this.openingError = (error as Error).message; }
  }

  aboutToDisappear(): void { this.session?.close(); }

  private close(): void {
    this.session?.close();
    this.onClose();
  }

  private status(): string {
    if (this.openingError || this.session?.error) { return this.openingError || this.session?.error || ''; }
    switch (this.session?.phase) {
      case 'listening': return t('正在聆听');
      case 'thinking': return t('正在思考');
      case 'speaking': return t('正在回答');
      case 'paused': return t('已暂停播报');
      default: return t('正在准备即时语音…');
    }
  }

  private orbPhase(): SpeechPhase {
    if (this.openingError || this.session?.phase === 'error') { return 'error'; }
    if (this.session?.phase === 'thinking' || this.session?.phase === 'starting') { return 'preparing'; }
    if (this.session?.phase === 'paused') { return 'idle'; }
    return 'listening';
  }

  private canInterrupt(): boolean {
    return this.session?.phase === 'thinking' || this.session?.phase === 'speaking' || this.session?.phase === 'paused';
  }

  build() {
    Column() {
      Row() {
        Text(t('即时语音')).fontFamily(this.appearance.fontFamily).fontSize(17).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary')).layoutWeight(1)
        IconButton({ icon: $r('sys.symbol.xmark'), label: t('结束即时语音'), compId: 'instant-voice-close',
          fill: $r('app.color.surface'), onTap: () => this.close() })
      }.width('100%').padding({ left: Space.lg, right: Space.md, top: Space.md })
      Blank().layoutWeight(1)
      Column({ space: Space.md }) {
        SpeechOrb({ phase: this.orbPhase(), speaking: this.session?.userSpeaking || this.session?.phase === 'speaking' })
        Text(this.status()).id('instant-voice-status').fontFamily(this.appearance.fontFamily).fontSize(16)
          .fontColor($r('app.color.text_primary')).textAlign(TextAlign.Center)
      }.width('100%').constraintSize({ maxWidth: 420 }).padding({ left: Space.lg, right: Space.lg })
      Blank().layoutWeight(1)
      Row() {
        IconButton({ icon: $r('sys.symbol.pause'), label: t('打断回答'), compId: 'instant-voice-interrupt',
          diameter: 52, iconSize: 22, fill: $r('app.color.surface_variant'), disabled: !this.canInterrupt(),
          onTap: () => this.session?.interrupt() })
      }.justifyContent(FlexAlign.Center).width('100%').padding({ bottom: Space.xl })
    }.width('100%').height('100%').backgroundColor($r('app.color.page_background'))
  }
}
