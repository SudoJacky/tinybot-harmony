import { t, getLocale } from '../model/I18n';
import { common } from '@kit.AbilityKit';
import { ColorMetrics, curves, LengthMetrics, UIContext, window } from '@kit.ArkUI';
import { SwitchSize } from './SwitchSize';
import { AppearanceStyle, currentAppearanceStyle } from './AppearanceStyle';
import { loadingTransition } from './LoadingTransition';
import { WORKBENCH_HEADER_HEIGHT } from './DeviceForm';
export { WORKBENCH_HEADER_HEIGHT };
// Shared phone/tablet tokens. Neutral surfaces live in resources; accents follow appearance preferences.
export function gradientColor(resource: ResourceColor, opacity: number): string {
  const color = ColorMetrics.resourceColor(resource);
  return ColorMetrics.rgba(color.red, color.green, color.blue, opacity).color;
}

// Motion tokens mirrored from the desktop workbench so both clients move alike. The system
// "animation scale" setting (including turning animations off) applies to every curve below.
export class Motion {
  static readonly fast: number = 160;
  static readonly desktop: number = 120;
  static readonly medium: number = 220;
  static readonly drawer: number = 280;
  // Settles quickly without overshoot; the default for state changes.
  static readonly standard: ICurve = curves.cubicBezierCurve(0.2, 0, 0, 1);
  // Sheet-like panels that follow a finger.
  static readonly drawerCurve: ICurve = curves.cubicBezierCurve(0.32, 0.72, 0, 1);
  // Content entering the screen: fast start, long soft landing.
  static readonly enter: ICurve = curves.cubicBezierCurve(0.16, 1, 0.3, 1);
  // Sliding selection thumbs (desktop uses a framer spring with the same parameters).
  static readonly thumb: ICurve = curves.interpolatingSpring(0, 0.9, 170, 21.5);
  // Press feedback: the desktop scales pressed controls to 0.97.
  static readonly press: ClickEffect = { level: ClickEffectLevel.LIGHT, scale: 0.97 };
  static readonly pressSmall: ClickEffect = { level: ClickEffectLevel.LIGHT, scale: 0.92 };

  // Animate only the handoff. A new loading state must cover the old content immediately.
  private static loadingFade(enter: boolean): TransitionEffect {
    if (AppStorage.get<AppearanceStyle>('tinybot.appearance.style')?.effectStrength === 0) { return TransitionEffect.IDENTITY; }
    return loadingTransition(enter);
  }
  static get loadingExit(): TransitionEffect { return Motion.loadingFade(false); }
  static get contentEnter(): TransitionEffect { return Motion.loadingFade(true); }

  // Move only the incoming content. Keep the host, scroll position and focus intact.
  static swap(ui: UIContext, strength: number, desktop: boolean, shift: (value: number) => void): void {
    if (strength <= 0) { shift(0); return; }
    ui.keyframeAnimateTo({}, [
      { duration: 1, curve: Curve.Linear, event: () => shift(Math.min(1, strength)) },
      { duration: desktop || strength <= 0.35 ? Motion.desktop : 180, curve: Motion.enter, event: () => shift(0) }
    ]);
  }

  // Fade up into place; index staggers siblings 40 ms apart (desktop list-enter).
  static rise(index: number = 0, distance: number = 8): TransitionEffect {
    const strength = currentAppearanceStyle().effectStrength;
    if (strength <= 0) { return TransitionEffect.IDENTITY; }
    return TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: distance * strength }))
      .animation({ duration: strength <= 0.35 ? Motion.fast : Motion.medium, curve: Motion.enter, delay: index * 40 * strength });
  }

  // Pops in from a slightly smaller size, for floating controls.
  static pop(): TransitionEffect {
    const strength = currentAppearanceStyle().effectStrength;
    if (strength <= 0) { return TransitionEffect.IDENTITY; }
    const scale = 1 - 0.12 * strength;
    return TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: scale, y: scale }))
      .animation({ duration: strength <= 0.35 ? Motion.desktop : Motion.fast, curve: Motion.standard });
  }
}

export class Space {
  static readonly xs: number = 4;
  static readonly sm: number = 8;
  static readonly md: number = 12;
  static readonly lg: number = 16;
  static readonly xl: number = 24;
  static readonly page: number = 16;
}

export const PROCESS_ROW_HEIGHT: number = 38;

export class Radius {
  // Give bindSheet a typed radius; API 26 logs an error for an omitted value.
  static readonly sheet: BorderRadiuses = { topLeft: 24, topRight: 24, bottomLeft: 24, bottomRight: 24 };
  static readonly sm: number = 10;
  static readonly md: number = 14;
  static readonly lg: number = 18;
  static readonly xl: number = 24;
}

export class Font {
  static readonly caption: number = 12;
  static readonly small: number = 14;
  static readonly body: number = 16;
  static readonly title: number = 17;
  static readonly headline: number = 24;
}

export function codeTokenColor(kind: string): ResourceColor {
  switch (kind) {
    case 'syntax-keyword': return $r('app.color.code_keyword');
    case 'syntax-string': return $r('app.color.code_string');
    case 'syntax-number': return $r('app.color.code_number');
    case 'syntax-comment': return $r('app.color.code_comment');
    case 'syntax-function': return $r('app.color.code_function');
    case 'syntax-property': return $r('app.color.code_property');
    case 'syntax-punctuation': return $r('app.color.code_punctuation');
    default: return $r('app.color.text_primary');
  }
}

export type ButtonKind = 'primary' | 'tonal' | 'text' | 'danger' | 'plain';

export class AppButton implements AttributeModifier<ButtonAttribute> {
  private kind: ButtonKind;
  private size: number;

  constructor(kind: ButtonKind, size: number) {
    this.kind = kind;
    this.size = size;
  }

  applyDisabledAttribute(instance: ButtonAttribute): void {
    instance.backgroundColor($r('app.color.surface_variant')).fontColor($r('app.color.text_secondary')).opacity(1)
      .hoverEffect(HoverEffect.None).clickEffect(null);
  }

  applyNormalAttribute(instance: ButtonAttribute): void {
    instance.opacity(1);
    const appearance = currentAppearanceStyle();
    const large = this.size >= 44;
    instance.type(ButtonType.Normal).borderRadius(large ? 12 : Radius.sm).height(this.size).fontFamily(appearance.fontFamily)
      .fontSize(large ? 15 : 13).fontWeight(FontWeight.Medium)
      .padding({ left: large ? 20 : 14, right: large ? 20 : 14 })
      .hoverEffect(HoverEffect.Highlight).clickEffect(appearance.effectStrength > 0 ? Motion.press : null);
    if (this.kind === 'primary') {
      if (large) { instance.constraintSize({ maxWidth: 320 }); }
      instance.backgroundColor(appearance.accent).fontColor(appearance.onAccent);
    } else if (this.kind === 'tonal') {
      instance.backgroundColor($r('app.color.surface_variant')).fontColor($r('app.color.text_primary'));
    } else if (this.kind === 'danger') {
      instance.backgroundColor($r('app.color.danger_container')).fontColor($r('app.color.danger'));
    } else if (this.kind === 'plain') {
      instance.backgroundColor($r('app.color.surface_variant')).fontColor($r('app.color.text_primary'));
    } else {
      instance.backgroundColor(Color.Transparent).fontColor(appearance.accent);
    }
  }
}

export class Btn {
  static readonly primary: AppButton = new AppButton('primary', 48);
  static readonly primarySmall: AppButton = new AppButton('primary', 32);
  static readonly tonal: AppButton = new AppButton('tonal', 44);
  static readonly tonalSmall: AppButton = new AppButton('tonal', 32);
  static readonly text: AppButton = new AppButton('text', 40);
  static readonly textSmall: AppButton = new AppButton('text', 32);
  static readonly danger: AppButton = new AppButton('danger', 44);
  static readonly plainSmall: AppButton = new AppButton('plain', 32);
}

export class InputStyle implements AttributeModifier<TextInputAttribute> {
  applyNormalAttribute(instance: TextInputAttribute): void {
    instance.height(48).fontSize(15).borderRadius(Radius.sm).backgroundColor($r('app.color.surface_variant'))
      .fontColor($r('app.color.text_primary')).placeholderColor($r('app.color.text_tertiary'));
  }
}

export class AreaStyle implements AttributeModifier<TextAreaAttribute> {
  applyNormalAttribute(instance: TextAreaAttribute): void {
    instance.fontSize(14).borderRadius(Radius.sm).backgroundColor($r('app.color.surface_variant'))
      .fontColor($r('app.color.text_primary')).placeholderColor($r('app.color.text_tertiary'));
  }
}

class GhostControlStyle implements AttributeModifier<ButtonAttribute> {
  private active: boolean;

  constructor(active: boolean = false) {
    this.active = active;
  }

  applyNormalAttribute(instance: ButtonAttribute): void {
    instance.type(ButtonType.Normal).borderRadius(Radius.sm)
      .backgroundColor(this.active ? $r('app.color.surface_variant') : Color.Transparent).opacity(1)
      .hoverEffect(HoverEffect.Highlight).clickEffect(null)
      .focusBox({ strokeWidth: LengthMetrics.vp(2), margin: LengthMetrics.vp(1),
        strokeColor: ColorMetrics.resourceColor(currentAppearanceStyle().accent) });
  }

  applyPressedAttribute(instance: ButtonAttribute): void {
    instance.backgroundColor($r('app.color.surface_variant'));
  }

  applyDisabledAttribute(instance: ButtonAttribute): void {
    instance.opacity(0.45).hoverEffect(HoverEffect.None);
  }
}

export class SwitchStyle implements AttributeModifier<ToggleAttribute> {
  applyNormalAttribute(instance: ToggleAttribute): void {
    const verticalInset = (SwitchSize.touchHeight - SwitchSize.nativeHeight) / 2;
    instance.width(SwitchSize.nativeWidth).height(SwitchSize.nativeHeight)
      .margin({ top: verticalInset, bottom: verticalInset })
      .responseRegion({ x: (SwitchSize.nativeWidth - SwitchSize.touchWidth) / 2, y: -verticalInset,
        width: SwitchSize.touchWidth, height: SwitchSize.touchHeight });
  }
}

export class Styles {
  static readonly input: InputStyle = new InputStyle();
  static readonly area: AreaStyle = new AreaStyle();
  static readonly toggle: SwitchStyle = new SwitchStyle();
  static readonly ghost: AttributeModifier<ButtonAttribute> = new GhostControlStyle();
  static readonly ghostActive: AttributeModifier<ButtonAttribute> = new GhostControlStyle(true);
}

const PROTOCOL_NAMES: Record<string, string> = {
  'chat-completions': 'Chat Completions',
  'responses': 'OpenAI Responses',
  'anthropic-messages': 'Anthropic Messages',
  'gemini': 'Google Gemini',
  'openai-images': 'OpenAI Images',
  'gemini-images': 'Gemini Image',
  'seedream-images': 'Seedream',
  'dashscope-images': 'DashScope'
};

export function protocolName(protocol: string): string {
  return PROTOCOL_NAMES[protocol] || protocol;
}

function startOfDay(time: number): number {
  const date = new Date(time);
  date.setHours(0, 0, 0, 0);
  return date.getTime();
}

const DAY: number = 24 * 60 * 60 * 1000;

function pad(value: number): string {
  return value < 10 ? '0' + value : value.toString();
}

// Compact timestamp for list rows: 14:05 / 昨天 / 9月3日 / 2025/9/3.
export function shortTime(time: number, now: number = Date.now()): string {
  const date = new Date(time);
  const today = startOfDay(now);
  if (time >= today) { return pad(date.getHours()) + ':' + pad(date.getMinutes()); }
  if (time >= today - DAY) { return t("昨天"); }
  if (date.getFullYear() === new Date(now).getFullYear()) {
    return getLocale() === 'zh-CN' ? t('{0}月{1}日', [date.getMonth() + 1, date.getDate()]) :
      date.toLocaleDateString('en', { month: 'short', day: 'numeric' });
  }
  return date.getFullYear() + '/' + (date.getMonth() + 1) + '/' + date.getDate();
}

export function relativeTime(time: number, now: number = Date.now()): string {
  const elapsed = Math.max(0, now - time);
  if (elapsed < 60000) { return t('刚刚'); }
  if (time >= startOfDay(now) && elapsed < 3600000) { return t('{0} 分钟前', [Math.floor(elapsed / 60000)]); }
  if (time >= startOfDay(now)) { return t('{0} 小时前', [Math.floor(elapsed / 3600000)]); }
  return shortTime(time, now);
}

export function fileSize(bytes: number): string {
  if (bytes < 1024) { return bytes + ' B'; }
  if (bytes < 1024 * 1024) { return (bytes / 1024).toFixed(bytes < 10 * 1024 ? 1 : 0) + ' KB'; }
  return (bytes / 1024 / 1024).toFixed(1) + ' MB';
}

// Token counts and other large integers: 980 / 12.4K / 3.1M.
export function compactNumber(value: number): string {
  if (value < 1000) { return Math.round(value).toString(); }
  if (value < 1000000) { return (value / 1000).toFixed(value < 10000 ? 1 : 0) + 'K'; }
  return (value / 1000000).toFixed(1) + 'M';
}

// Full-screen modals (bindContentCover) are laid out edge to edge; read the system bar insets in vp.
export async function systemInsets(ui: UIContext): Promise<number[]> {
  try {
    const host = await window.getLastWindow(ui.getHostContext() as common.UIAbilityContext);
    const area = host.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
    const indicator = host.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
    const titleHeight = AppStorage.get<number>('tinybot.windowButtonInset') ? WORKBENCH_HEADER_HEIGHT : 0;
    return [Math.max(titleHeight, ui.px2vp(area.topRect.height)), ui.px2vp(indicator.bottomRect.height)];
  } catch (_) {
    return [36, 24];
  }
}
