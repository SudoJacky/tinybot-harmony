import { AppearanceStyle } from './AppearanceStyle';
import { Motion, Space } from './Theme';
import { SpeechOrb } from './SpeechOrb';
import { t } from '../model/I18n';
import { VoiceAction } from '../model/VoiceGesture';
import { SpeechPhase } from '../services/SpeechInput';

interface VoiceTargetOptions {
  appearance: AppearanceStyle;
  kind: VoiceAction;
  action: VoiceAction;
  icon: Resource;
  label: string;
  onClick: () => void;
}

@Builder
function voiceTarget($$: VoiceTargetOptions) {
  Column({ space: 4 }) {
    Button({ type: ButtonType.Capsule, stateEffect: false }) {
      SymbolGlyph($$.icon).fontSize(22).fontColor([$$.action === $$.kind ?
        $$.kind === 'cancel' ? $r('app.color.on_danger') : $$.appearance.onAccent : $r('app.color.text_primary')])
    }.id($$.kind === 'cancel' ? 'cancel-voice-message' : 'edit-voice-message').width(64).height(48).padding(0).borderRadius(24)
      .backgroundColor($$.action === $$.kind ? $$.kind === 'cancel' ? $r('app.color.danger') : $$.appearance.accent : $r('app.color.surface'))
      .scale({ x: $$.action === $$.kind ? 1 + 0.1 * $$.appearance.effectStrength : 1,
        y: $$.action === $$.kind ? 1 + 0.1 * $$.appearance.effectStrength : 1 })
      .shadow({ radius: 12, color: '#16000000', offsetY: 3 })
      .animation($$.appearance.effectStrength > 0 ? { duration: Motion.fast, curve: Motion.standard } : null)
      .accessibilityText($$.label).onClick(() => { $$.onClick(); })
    Text($$.label).fontFamily($$.appearance.fontFamily).fontSize(12)
      .fontColor($$.action === $$.kind && $$.kind === 'cancel' ? $r('app.color.danger') : $r('app.color.text_secondary'))
  }.id('voice-target-' + $$.kind).width(80)
}

interface VoiceRecordingOverlayOptions {
  appearance: AppearanceStyle;
  phase: SpeechPhase;
  text: string;
  speaking: boolean;
  action: VoiceAction;
  onCancel: () => void;
  onEdit: () => void;
}

@Builder
export function voiceRecordingOverlay($$: VoiceRecordingOverlayOptions) {
  Column({ space: Space.sm }) {
    if ($$.text.trim().length > 0) {
      Scroll() {
        Text($$.text).id('voice-transcript').fontFamily($$.appearance.fontFamily).fontSize(17).lineHeight(25)
          .fontColor($r('app.color.text_primary')).width('100%').padding(16)
      }.id('voice-transcript-panel').width('100%').constraintSize({ maxHeight: 120 }).scrollBar(BarState.Auto)
        .backgroundColor($r('app.color.surface')).borderRadius(22)
        .shadow({ radius: 18, color: '#12000000', offsetY: 4 })
        .transition($$.appearance.effectStrength > 0 ? Motion.rise(0, 4) : TransitionEffect.IDENTITY)
    }
    Column({ space: Space.sm }) {
      SpeechOrb({ phase: $$.phase, speaking: $$.speaking })
      Row() {
        voiceTarget({ appearance: $$.appearance, kind: 'cancel', action: $$.action,
          icon: $r('sys.symbol.xmark'), label: t('取消'), onClick: $$.onCancel })
        Blank()
        voiceTarget({ appearance: $$.appearance, kind: 'edit', action: $$.action,
          icon: $r('sys.symbol.square_and_pencil'), label: t('编辑'), onClick: $$.onEdit })
      }.width('100%')
    }.width('100%')
  }.id('voice-recording-overlay').width('100%').padding({ left: Space.lg, right: Space.lg, bottom: Space.md })
    .hitTestBehavior(HitTestMode.Transparent)
}
