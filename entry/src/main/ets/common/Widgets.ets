import { chevronGlyph, CHEVRON_SIZE, ChevronDirection } from './Chevron';
import { AppearanceStyle } from './AppearanceStyle';
import { systemMaterialAttribute } from './MaterialAttributes';
import { t } from '../model/I18n';
import { Btn, Font, Motion, Radius, Space, Styles, gradientColor } from './Theme';
import { settingsIcon } from './SettingsIcons';
import { LiquidToggle } from './LiquidToggle';
import { AnimatorResult, ColorMetrics, uiMaterial } from '@kit.ArkUI';
import { SegmentFrame, SegmentedMotion } from './SegmentedMotion';
import { IS_PC } from './DeviceForm';
import { AdaptiveUi } from '../model/AdaptiveUi';
import { WindowViewport } from '../viewmodel/WindowViewport';
import { AnimatedIcon } from './AnimatedIcon';
import { AnimatedIconName } from './IconArtwork';

@Component
export struct IconButton {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop icon: Resource = $r('sys.symbol.plus');
  @Prop chevron: ChevronDirection | undefined = undefined;
  @Prop tint: ResourceColor = $r('app.color.text_primary');
  @Prop fill: ResourceColor = Color.Transparent;
  @Prop ghost: boolean = false;
  @Prop @Watch('disabledChanged') disabled: boolean = false;
  @Prop label: string = '';
  compId: string = '';
  @Prop diameter: number = 44;
  @Prop animatedSelected: boolean = false;
  @State private iconHovered: boolean = false;
  @State private mousePressed: boolean = false;
  @State private touchPressed: boolean = false;
  iconSize: number = 22;
  @Prop animatedIcon: AnimatedIconName | undefined = undefined;
  // Native material is supported when the button lives in a navigation title bar.
  material?: uiMaterial.Material;
  onTap: () => void = () => {};

  private pressed(): boolean { return !this.disabled && (this.mousePressed || this.touchPressed); }

  private iconScale(): number {
    if (this.disabled || this.ghost) { return 1; }
    return 1 + (this.pressed() ? -0.08 : this.iconHovered ? 0.045 : 0) * this.appearance.effectStrength;
  }

  private disabledChanged(): void {
    if (!this.disabled) { return; }
    this.iconHovered = false;
    this.mousePressed = false;
    this.touchPressed = false;
  }

  private iconHover(hovered: boolean): void {
    this.iconHovered = hovered && !this.disabled;
    if (!hovered) { this.mousePressed = false; }
  }

  private iconMouse(event: MouseEvent): void {
    if (event.button !== MouseButton.Left) { return; }
    if (event.action === MouseAction.Press) { this.mousePressed = !this.disabled; }
    else if (event.action === MouseAction.Release) { this.mousePressed = false; }
  }

  private iconTouch(event: TouchEvent): void {
    if (event.source === SourceType.Mouse) { return; }
    if (event.type === TouchType.Down) { this.touchPressed = !this.disabled; }
    else if (event.type === TouchType.Up || event.type === TouchType.Cancel) { this.touchPressed = false; }
  }

  build() {
    Button({ type: ButtonType.Circle, stateEffect: true }) {
      Stack() {
        if (this.animatedIcon) {
          AnimatedIcon({ iconName: this.animatedIcon, iconSize: this.iconSize, tint: this.tint,
            interacting: !this.disabled && this.iconHovered, pressed: this.pressed(), selected: !this.disabled && this.animatedSelected })
        } else if (this.chevron) {
          chevronGlyph({ pointing: this.chevron, tint: this.tint })
        } else {
          SymbolGlyph(this.icon).fontSize(this.iconSize).fontColor([this.tint])
        }
      }
      .width(this.chevron ? CHEVRON_SIZE : this.iconSize)
      .height(this.chevron ? CHEVRON_SIZE : this.iconSize)
      .scale({ x: this.iconScale(), y: this.iconScale() })
      .animation(this.appearance.effectStrength > 0 ? { duration: Motion.desktop, curve: Motion.standard } : null)
      .hitTestBehavior(HitTestMode.None).accessibilityLevel('no-hide-descendants')
    }.fontFamily(this.appearance.fontFamily)
    .id(this.compId).width(this.diameter).height(this.diameter)
    .backgroundColor(this.fill === Color.Transparent ? this.appearance.controlBackground : this.fill)
    .border({ width: !this.ghost && !this.appearance.materialEnabled && this.fill === Color.Transparent ? 0.5 : 0,
      color: $r('app.color.divider') })
    // API 20 resets the native button color during repaint. Apply plain fills immediately so
    // draft/message updates cannot interpolate through the system's green accent color.
    .animation(this.appearance.materialEnabled ? { duration: Motion.fast, curve: Motion.standard } : null)
    .hoverEffect(this.disabled ? HoverEffect.None : HoverEffect.Highlight)
    .clickEffect(this.disabled || this.material || this.appearance.effectStrength === 0 ? null : Motion.press)
    .onHover((hovered: boolean) => this.iconHover(hovered))
    .onMouse((event: MouseEvent) => this.iconMouse(event))
    .onTouch((event: TouchEvent) => this.iconTouch(event))
    .enabled(!this.disabled).accessibilityText(this.label).onClick(() => this.onTap())
    .bindTips(this.label, { appearingTime: 550, disappearingTime: 80 })
    .borderRadius(this.diameter / 2)
    .attributeModifier(this.ghost ? Styles.ghost : systemMaterialAttribute<ButtonAttribute>(this.material))
  }
}

interface SectionHeaderOptions { appearance: AppearanceStyle; title: string; caption?: string; }

@Builder
export function sectionHeading($$: SectionHeaderOptions) {
  Column({ space: 2 }) {
    Text($$.title).fontFamily($$.appearance.fontFamily).fontSize(13).fontWeight(FontWeight.Medium)
      .fontColor($r('app.color.text_secondary'))
    if ($$.caption) {
      Text($$.caption).fontFamily($$.appearance.fontFamily).fontSize(Font.caption).lineHeight(18).fontColor($r('app.color.text_tertiary'))
    }
  }.width('100%').alignItems(HorizontalAlign.Start).padding({ left: 4, right: 4, top: Space.lg, bottom: Space.sm })
}

// Settings panels keep headings inside the same surface as their controls.
interface SettingsHeadingOptions extends SectionHeaderOptions { first?: boolean; }

@Builder
export function settingsHeading($$: SettingsHeadingOptions) {
  if (!$$.first) {
    Divider().strokeWidth(0.5).color($r('app.color.divider')).margin({ left: Space.lg, right: Space.lg, top: Space.sm })
      .accessibilityLevel('no')
  }
  Column({ space: Space.xs }) {
    Text($$.title).fontFamily($$.appearance.fontFamily).fontSize(18).lineHeight(24).fontWeight(FontWeight.Bold)
      .fontColor($r('app.color.text_primary')).width('100%').accessibilityGroup(true)
    if ($$.caption) {
      Text($$.caption).fontFamily($$.appearance.fontFamily).fontSize(Font.caption).lineHeight(18)
        .fontColor($r('app.color.text_secondary')).width('100%')
    }
  }.width('100%').padding({ left: Space.lg, right: Space.lg, top: $$.first ? 20 : 18, bottom: Space.sm })
}

// The card owns the trailing content slot. A global builder cannot accept a trailing closure.
@Component
// eslint-disable-next-line @performance/avoid-overusing-custom-component-check
export struct GroupCard {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop title: string = '';
  @Prop caption: string = '';
  @BuilderParam content: () => void;

  build() {
    Column() {
      if (this.title) { settingsHeading({ appearance: this.appearance, title: this.title, caption: this.caption, first: true }) }
      this.content()
    }.width('100%').backgroundColor($r('app.color.surface')).borderRadius(Radius.lg).clip(true)
  }
}

@Builder
export function rowDivider(inset: number = Space.lg, end: number = 0) {
  Divider().strokeWidth(0.5).color($r('app.color.divider')).margin({ left: inset, right: end })
}

interface SettingsGlyphOptions { icon: Resource; tint: ResourceColor; }

@Builder
export function settingsGlyph($$: SettingsGlyphOptions) {
  Stack() {
    SymbolGlyph($$.icon).fontSize(18).fontColor([$$.tint])
  }.width(30).height(30).borderRadius(10).backgroundColor(gradientColor($$.tint, 0.11))
    .accessibilityLevel('no-hide-descendants')
}

// The trailing mark tells what a tap does: 'chevron' opens another page,
// 'select' marks the chosen option in a list, 'expand' folds content in place.
export type RowTrailing = 'chevron' | 'select' | 'expand';

// Tappable list row with a trailing value and mark.
@Component
export struct NavRow {
  glyph: string = '';
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop title: string = '';
  @Prop titleFont: string = '';
  @Prop subtitle: string = '';
  @Prop value: string = '';
  @Prop disabled: boolean = false;
  @Prop accent: boolean = false;
  // Still tappable but de-emphasized, e.g. a disabled provider.
  @Prop muted: boolean = false;
  @Prop trailing: RowTrailing = 'chevron';
  // Selected for 'select', expanded for 'expand'.
  @Prop active: boolean = false;
  icon?: Resource;
  animatedIcon?: AnimatedIconName;
  @State private iconHovered: boolean = false;
  @State private iconPressed: boolean = false;
  image?: Resource;
  tintImage: boolean = false;
  compId: string = '';
  onTap: () => void = () => {};
  actionLabel: string = '';
  actionId: string = '';
  onAction: () => void = () => {};

  build() {
    Row({ space: Space.md }) {
      if (this.glyph && !this.image) {
        settingsIcon(this.glyph)
      } else if (this.image || this.icon || this.animatedIcon) {
        Stack() {
          if (this.animatedIcon) {
            AnimatedIcon({ iconName: this.animatedIcon, iconSize: 20, tint: $r('app.color.text_secondary'),
              interacting: !this.disabled && this.iconHovered, pressed: !this.disabled && this.iconPressed })
          } else if (this.image) {
            if (this.tintImage) {
              Image(this.image).width(28).height(28).objectFit(ImageFit.Contain)
                .fillColor(this.muted ? $r('app.color.text_tertiary') : $r('app.color.text_primary'))
            } else {
              Image(this.image).width(28).height(28).objectFit(ImageFit.Contain).opacity(this.muted ? 0.5 : 1)
            }
          } else if (this.icon) {
            SymbolGlyph(this.icon).fontSize(20)
              .fontColor([this.accent ? this.appearance.accent : this.muted ? $r('app.color.text_tertiary') : $r('app.color.text_secondary')])
          }
        }.width(28).height(28).accessibilityLevel('no-hide-descendants')
      }
      Column({ space: 3 }) {
        Text(this.title).fontFamily(this.titleFont || this.appearance.fontFamily).fontSize(Font.body)
          .maxLines(this.glyph ? 2 : 1).textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontColor(this.accent ? this.appearance.accent : this.muted ? $r('app.color.text_secondary') : $r('app.color.text_primary'))
          .fontWeight(this.accent || this.glyph ? FontWeight.Medium : FontWeight.Normal)
        if (this.subtitle.length > 0) {
          Text(this.subtitle).fontFamily(this.appearance.fontFamily).fontSize(Font.caption).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            .fontColor(this.muted ? $r('app.color.text_tertiary') : $r('app.color.text_secondary'))
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      if (this.actionLabel.length > 0) {
        Button(this.actionLabel).fontFamily(this.appearance.fontFamily).attributeModifier(Btn.textSmall)
          .id(this.actionId).constraintSize({ minHeight: 44 }).enabled(!this.disabled)
          .accessibilityText(this.title + '，' + this.actionLabel)
          // ArkUI click gestures do not bubble: the child button wins over the row.
          .onClick(() => this.onAction())
      }
      if (this.value.length > 0) {
        Text(this.value).fontFamily(this.appearance.fontFamily).fontSize(13).maxLines(1).fontColor($r('app.color.text_tertiary'))
          .constraintSize({ maxWidth: '42%' }).textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      if (this.trailing === 'select') {
        SymbolGlyph($r('sys.symbol.checkmark')).fontSize(18).fontColor([this.appearance.accent]).opacity(this.active ? 1 : 0)
      } else if (this.trailing === 'expand') {
        chevronGlyph({ pointing: 'down', angle: this.active ? 180 : 0,
          animation: this.appearance.effectStrength > 0 ? { duration: IS_PC ? Motion.desktop : Motion.fast, curve: Motion.standard } : null })
      } else if (!this.accent) {
        chevronGlyph({ pointing: 'right' })
      }
    }
    .id(this.compId).width('100%').constraintSize({ minHeight: 56 }).padding({ left: Space.lg, right: Space.lg, top: 10, bottom: 10 })
    .opacity(this.disabled ? 0.4 : 1).enabled(!this.disabled)
    .hoverEffect(this.disabled ? HoverEffect.None : HoverEffect.Highlight)
    .onHover((hovered: boolean) => {
      if (!this.animatedIcon) { return; }
      this.iconHovered = hovered;
      if (!hovered) { this.iconPressed = false; }
    })
    .onMouse((event: MouseEvent) => {
      if (!this.animatedIcon || event.button !== MouseButton.Left) { return; }
      if (event.action === MouseAction.Press) { this.iconPressed = !this.disabled; }
      else if (event.action === MouseAction.Release) { this.iconPressed = false; }
    })
    .onTouch((event: TouchEvent) => {
      if (!this.animatedIcon || event.source === SourceType.Mouse) { return; }
      if (event.type === TouchType.Down) { this.iconPressed = !this.disabled; }
      else if (event.type === TouchType.Up || event.type === TouchType.Cancel) { this.iconPressed = false; }
    })
    .accessibilityText(this.trailing === 'select' && this.active ? this.title + t("，已选中") : '')
    .stateStyles({ pressed: { .backgroundColor($r('app.color.surface_variant')) }, normal: { .backgroundColor(Color.Transparent) } })
    .onClick(() => this.onTap())
  }
}

interface SwitchRowOptions {
  glyph?: string;
  appearance: AppearanceStyle;
  title: string;
  titleFont?: string;
  subtitle?: string;
  icon?: Resource;
  isOn: boolean;
  disabled?: boolean;
  highlighted?: boolean;
  compId?: string;
  onChange: (value: boolean) => void;
}

@Builder
export function settingsSwitch($$: SwitchRowOptions) {
  Row({ space: Space.md }) {
    if ($$.glyph) {
      settingsIcon($$.glyph)
    } else if ($$.icon) {
      Stack() {
        SymbolGlyph($$.icon).fontSize(20).fontColor([$r('app.color.text_secondary')])
      }.width(28).height(28).accessibilityLevel('no-hide-descendants')
    }
    Column({ space: 3 }) {
      Text($$.title).fontFamily($$.titleFont || $$.appearance.fontFamily).fontSize(Font.body).fontColor($r('app.color.text_primary'))
        .fontWeight($$.glyph ? FontWeight.Medium : FontWeight.Normal)
      if ($$.subtitle) {
        Text($$.subtitle).fontFamily($$.appearance.fontFamily).fontSize(Font.caption).lineHeight(17)
          .fontColor($r('app.color.text_secondary'))
      }
    }.layoutWeight(1).alignItems(HorizontalAlign.Start)
    LiquidToggle({ isOn: $$.isOn, disabled: !!$$.disabled, label: $$.title, compId: $$.compId ?? '',
      onChange: (value: boolean) => $$.onChange(value) })
  }.width('100%').constraintSize({ minHeight: 56 }).padding({ left: Space.lg, right: Space.md, top: 10, bottom: 10 })
  .backgroundColor($$.highlighted ? $$.appearance.accentTint : Color.Transparent)
  .opacity($$.disabled ? 0.4 : 1)
}

interface FieldErrorOptions { text: string; compId: string; appearance: AppearanceStyle; }

@Builder
export function fieldErrorText($$: FieldErrorOptions) {
  if ($$.text) {
    Text($$.text).id($$.compId).width('100%').fontFamily($$.appearance.fontFamily)
      .fontSize(Font.caption).lineHeight(18).fontColor($r('app.color.danger')).margin({ top: Space.xs })
  }
}

// Inline status message with an optional action, e.g. save failures.
interface BannerOptions {
  appearance: AppearanceStyle;
  text: string;
  danger?: boolean;
  icon?: Resource;
  compId?: string;
  margin?: Margin;
  actionLabel?: string;
  actionId?: string;
  actionEnabled?: boolean;
  onAction?: () => void;
}

@Builder
export function noticeBanner($$: BannerOptions) {
  Row({ space: Space.sm }) {
    SymbolGlyph($$.danger !== false ? $r('sys.symbol.exclamationmark_circle') : $$.icon ?? $r('sys.symbol.archivebox')).fontSize(18)
      .fontColor([$$.danger !== false ? $r('app.color.danger') : $r('app.color.text_secondary')])
    Text($$.text).fontFamily($$.appearance.fontFamily).id($$.compId).fontSize(13).lineHeight(19).layoutWeight(1)
      .fontColor($$.danger !== false ? $r('app.color.danger') : $r('app.color.text_primary'))
    if ($$.actionLabel && $$.onAction) {
      Button($$.actionLabel).fontFamily($$.appearance.fontFamily).id($$.actionId).attributeModifier(Btn.textSmall)
        .enabled($$.actionEnabled !== false).onClick($$.onAction)
    }
  }
  .width('100%').margin($$.margin ?? 0).padding({ left: Space.md, right: Space.xs, top: 6, bottom: 6 }).constraintSize({ minHeight: 44 })
  .borderRadius(Radius.md)
  .backgroundColor($$.danger !== false ? $r('app.color.danger_container') : $r('app.color.surface_variant'))
  .transition($$.appearance.effectStrength > 0 ? (IS_PC ?
    TransitionEffect.OPACITY.animation({ duration: Motion.desktop, curve: Motion.standard }) : Motion.rise()) : TransitionEffect.IDENTITY)
}

// Sticky footer for primary actions on form pages.
@Component
export struct BottomBar {
  @BuilderParam content: () => void;
  @Prop sheet: boolean = false;
  @State private viewport: WindowViewport = new WindowViewport();
  aboutToAppear(): void { if (this.sheet || !IS_PC) { this.viewport.observe(this.getUIContext()); } }
  aboutToDisappear(): void { this.viewport.dispose(); }

  build() {
    Column() {
      Row() { this.content() }.width('100%').constraintSize({ maxWidth: 320 })
    }
    .alignItems(HorizontalAlign.Center)
    .width('100%').padding({ left: Space.page, right: Space.page, top: 10,
      bottom: this.viewport.keyboardHeight > 0 || (IS_PC && !this.sheet) ? 12 :
        AdaptiveUi.bottomControlPadding(this.viewport.bottom, 12, this.sheet) })
    .backgroundColor($r('app.color.page_background'))
    .border({ width: { top: 0.5 }, color: $r('app.color.divider') })
  }
}

// Centered placeholder for empty lists.
interface EmptyStateOptions {
  glyph?: string;
  appearance: AppearanceStyle;
  title: string;
  icon?: Resource;
  caption?: string;
  compact?: boolean;
  actionLabel?: string;
  actionId?: string;
  onAction?: () => void;
  animatedIcon?: AnimatedIconName;
  compId?: string;
  transition?: TransitionEffect;
}

@Builder
export function emptyState($$: EmptyStateOptions) {
  Column({ space: Space.sm }) {
    Stack() {
      if ($$.glyph) {
        settingsIcon($$.glyph, $$.compact ? 22 : 26)
      } else if ($$.animatedIcon) {
        AnimatedIcon({ iconName: $$.animatedIcon, iconSize: $$.compact ? 20 : 24, tint: $r('app.color.text_secondary') })
      } else {
        SymbolGlyph($$.icon ?? $r('sys.symbol.doc_text')).fontSize($$.compact ? 20 : 24).fontColor([$r('app.color.text_secondary')])
      }
    }.width($$.compact ? 40 : 48).height($$.compact ? 40 : 48).borderRadius(Radius.xl)
      .backgroundColor($r('app.color.surface_variant'))
      .accessibilityLevel('no-hide-descendants')
    Text($$.title).fontFamily($$.appearance.fontFamily).fontSize(Font.body).fontWeight(FontWeight.Medium)
      .textAlign(TextAlign.Center).fontColor($r('app.color.text_primary'))
    if ($$.caption) {
      Text($$.caption).fontFamily($$.appearance.fontFamily).fontSize(13).lineHeight(19).textAlign(TextAlign.Center)
        .fontColor($r('app.color.text_secondary')).constraintSize({ maxWidth: 320 })
    }
    if ($$.actionLabel && $$.onAction) {
      Button($$.actionLabel).id($$.actionId).attributeModifier(Btn.tonal).margin({ top: Space.xs })
        .onClick($$.onAction)
    }
  }.width('100%').id($$.compId).transition($$.transition).padding({ left: Space.xl, right: Space.xl,
    top: $$.compact ? Space.md : 56, bottom: $$.compact ? Space.md : 56 })
}

const SEGMENT_TRACK_INSET: number = 3;

// iOS/HarmonyOS-style segmented control. Options are short labels; onSelect receives the index.
// Shared rubber motion; each surface keeps its existing dimensions and styling.
@Component
export struct Segmented {
  @StorageProp('tinybot.appearance.style') @Watch('motionChanged') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop @Watch('resetGeometry') options: string[] = [];
  @Prop @Watch('syncSelection') selected: number = 0;
  @State private segmentWidth: number = 0;
  @State private thumbLeft: number = 0;
  @State private thumbRight: number = 0;
  controlHeight: number = 36;
  labelSize: number = 14;
  minLabelSize?: number;
  trackRadius: number = Radius.sm;
  gap: number = 0;
  thumbShadow: boolean = true;
  accentThumb: boolean = false;
  trackFill: ResourceColor = $r('app.color.surface_variant');
  trackOutline?: ResourceColor;
  optionIds: string[] = [];
  compIdPrefix: string = 'segment';
  onSelect: (index: number) => void = () => {};
  private trackWidth: number = 0;
  private animator?: AnimatorResult;
  private generation: number = 0;

  aboutToDisappear(): void { this.stopAnimation(); }

  private stopAnimation(): void {
    this.generation++;
    this.animator?.cancel();
    this.animator = undefined;
  }

  private target(): SegmentFrame {
    const index = Math.max(0, Math.min(this.options.length - 1, this.selected));
    const left = index * (this.segmentWidth + this.gap);
    return { left: left, right: left + this.segmentWidth };
  }

  private resetGeometry(): void {
    const width = this.options.length > 0 ?
      Math.max(0, (this.trackWidth - this.gap * (this.options.length - 1)) / this.options.length) : 0;
    // Callers often rebuild their label array when selection changes. That must
    // not cancel an in-flight animation when the measured slots are unchanged.
    if (Math.abs(width - this.segmentWidth) < 0.01) return;
    this.stopAnimation();
    this.segmentWidth = width;
    const target = this.target();
    this.thumbLeft = target.left;
    this.thumbRight = target.right;
  }

  private syncSelection(): void {
    this.stopAnimation();
    if (this.segmentWidth <= 0) return;
    const from: SegmentFrame = { left: this.thumbLeft, right: this.thumbRight };
    const target = this.target();
    if (this.appearance.effectStrength === 0) {
      this.thumbLeft = target.left;
      this.thumbRight = target.right;
      return;
    }
    if (Math.abs(from.left - target.left) + Math.abs(from.right - target.right) < 0.01) return;
    const generation = this.generation;
    const stretch = !IS_PC && this.appearance.effectStrength > 0.35;
    const animator = this.getUIContext().createAnimator({
      duration: SegmentedMotion.duration(IS_PC, this.appearance.effectStrength), easing: 'linear', delay: 0, fill: 'forwards',
      direction: 'normal', iterations: 1, begin: 0, end: 1
    });
    animator.onFrame = (progress: number): void => {
      if (generation !== this.generation) return;
      const frame = SegmentedMotion.sample(from, target, progress, stretch);
      this.thumbLeft = frame.left;
      this.thumbRight = frame.right;
    };
    animator.onFinish = (): void => {
      if (generation !== this.generation) return;
      this.thumbLeft = target.left;
      this.thumbRight = target.right;
      this.animator = undefined;
    };
    this.animator = animator;
    animator.play();
  }

  private motionChanged(): void {
    if (this.appearance.effectStrength === 0 && this.animator) { this.syncSelection(); }
  }

  build() {
    Stack({ alignContent: Alignment.Start }) {
      if (this.segmentWidth > 0) {
        Column().id(this.compIdPrefix + '-selection').width(this.thumbRight - this.thumbLeft).height('100%')
          .border({ radius: this.trackRadius - SEGMENT_TRACK_INSET, width: this.accentThumb ? 1 : 0,
            color: this.accentThumb ? this.appearance.accentOutline : Color.Transparent })
          .backgroundColor(this.accentThumb ? this.appearance.accentContainer : $r('app.color.surface'))
          .shadow({ radius: this.thumbShadow ? 4 : 0, color: this.thumbShadow ? '#14000000' : '#00000000', offsetY: 1 })
          .translate({ x: this.thumbLeft }).hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
      }
      Row({ space: this.gap }) {
        ForEach(this.options.map((_label: string, index: number): number => index), (index: number) => {
          Text(this.options[index]).fontFamily(this.appearance.fontFamily).id(this.optionIds[index] || this.compIdPrefix + '-' + index)
            .fontSize(this.labelSize).minFontSize(this.minLabelSize).maxFontSize(this.minLabelSize ? this.labelSize : undefined)
            .padding({ left: this.minLabelSize ? 4 : 0, right: this.minLabelSize ? 4 : 0 })
            .layoutWeight(1).height('100%').textAlign(TextAlign.Center)
            .fontWeight(index === this.selected ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(index === this.selected ?
              this.accentThumb ? this.appearance.onAccentContainer : $r('app.color.text_primary') : $r('app.color.text_secondary'))
            .animation(this.appearance.effectStrength > 0 ? { duration: IS_PC ? Motion.desktop : Motion.fast, curve: Motion.standard } : null)
            .borderRadius(this.trackRadius - SEGMENT_TRACK_INSET).focusable(true).focusOnTouch(false)
            .hoverEffect(HoverEffect.Highlight).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            .accessibilityText(this.options[index]).accessibilitySelected(index === this.selected)
            .onClick(() => this.onSelect(index))
        }, (index: number) => String(index))
      }.width('100%').height('100%')
      .onAreaChange((_old: Area, next: Area) => {
        const width = next.width as number;
        if (Math.abs(width - this.trackWidth) > 0.01) {
          this.trackWidth = width;
          this.resetGeometry();
        }
      })
    }.width('100%').height(this.controlHeight).padding(SEGMENT_TRACK_INSET).borderRadius(this.trackRadius)
    .backgroundColor(this.trackFill)
    .border({ width: this.trackOutline === undefined ? 0 : 1, color: this.trackOutline, radius: this.trackRadius })
  }
}

// One retained status line: breathe/sheen while working, then softly settle into its final label.
@Component
export struct ThinkingLine {
  @StorageProp('tinybot.appearance.style') @Watch('syncMotion') private appearance: AppearanceStyle = new AppearanceStyle();
  @StorageProp('tinybot.foreground') @Watch('syncMotion') private foreground: boolean = true;
  @Prop @Watch('syncState') label: string = t("正在思考…");
  @Prop @Watch('syncState') working: boolean = true;
  @Prop compact: boolean = false;
  @Prop icon: Resource = $r('sys.symbol.lightbulb');
  @Prop danger: boolean = false;
  @State private breath: number = 0.58;
  @State private sweep: number = -100;
  @State private currentLabel: string = '';
  @State private currentGlyphs: string[] = [];
  @State private previousLabel: string = '';
  @State private labelMix: number = 1;
  private mounted: boolean = false;
  private visible: boolean = false;
  private loop?: AnimatorResult;
  private settling?: AnimatorResult;
  private ink: ColorMetrics = ColorMetrics.rgba(0, 0, 0, 1);

  aboutToAppear(): void { this.mounted = true; this.currentLabel = this.label; this.currentGlyphs = Array.from(this.label); }
  aboutToDisappear(): void {
    this.mounted = false; this.visible = false; this.stopLoop(); this.stopSettle();
  }
  private stopLoop(): void { const loop = this.loop; this.loop = undefined; loop?.cancel(); }
  private stopSettle(): void { const settling = this.settling; this.settling = undefined; settling?.cancel(); }
  private syncMotion(): void {
    if (this.mounted) { this.ink = ColorMetrics.resourceColor($r('app.color.text_primary')); }
    if (!this.mounted || !this.visible || !this.foreground || this.appearance.effectStrength === 0) {
      this.stopLoop(); this.stopSettle(); this.labelMix = 1; this.previousLabel = ''; return;
    }
    if (!this.working) { this.stopLoop(); return; }
    if (this.loop) { return; }
    const loop = this.getUIContext().createAnimator({ duration: 1800, easing: 'linear', delay: 0,
      fill: 'none', direction: 'normal', iterations: -1, begin: 0, end: 1 });
    loop.onFrame = (phase: number) => {
      if (this.loop !== loop) { return; }
      this.breath = 0.58 + 0.42 * (1 - Math.cos(phase * Math.PI * 2)) / 2;
      this.sweep = -100 + phase * 400;
    };
    this.loop = loop; loop.play();
  }
  private syncState(): void {
    if (!this.mounted) { return; }
    this.syncMotion();
    if (this.currentLabel === this.label) { return; }
    this.stopSettle();
    const animate = this.visible && this.foreground && this.appearance.effectStrength > 0;
    this.previousLabel = animate ? this.currentLabel : '';
    this.currentLabel = this.label;
    this.currentGlyphs = Array.from(this.label);
    if (!animate) { this.labelMix = 1; return; }
    this.labelMix = 0;
    const settling = this.getUIContext().createAnimator({ duration: 280, easing: 'ease-out', delay: 0,
      fill: 'forwards', direction: 'normal', iterations: 1, begin: 0, end: 1 });
    settling.onFrame = (phase: number) => { if (this.settling === settling) { this.labelMix = phase; } };
    settling.onFinish = () => {
      if (this.settling !== settling) { return; }
      this.labelMix = 1; this.previousLabel = ''; this.settling = undefined;
    };
    this.settling = settling; settling.play();
  }
  private visibilityChanged(visible: boolean): void {
    this.visible = visible;
    if (!visible) { this.stopSettle(); this.labelMix = 1; this.previousLabel = ''; }
    this.syncMotion();
  }

  // Paint the sheen in glyph ink, so no compositing rectangle can escape a text mask.
  private sheenColor(index: number): ResourceColor {
    if (this.danger) { return $r('app.color.danger'); }
    if (!this.working) { return $r('app.color.text_tertiary'); }
    if (!this.foreground || this.appearance.effectStrength === 0) { return $r('app.color.text_secondary'); }
    const position = (index + 0.5) * 100 / Math.max(1, this.currentGlyphs.length);
    const shine = Math.max(0, 1 - Math.abs(position - this.sweep) / 55);
    return ColorMetrics.rgba(this.ink.red, this.ink.green, this.ink.blue, this.ink.alpha / 255 * (0.55 + 0.45 * shine)).color;
  }

  build() {
    Row({ space: this.compact ? 6 : Space.sm }) {
      if (this.compact) {
        SymbolGlyph(this.icon).fontSize(14)
          .fontColor([this.danger ? $r('app.color.danger') : $r('app.color.text_secondary')])
          .opacity(this.danger ? 1 : this.working ? this.breath : 0.62 + (this.breath - 0.62) * (1 - this.labelMix))
      } else {
        Image($r('app.media.tinybot')).width(18).height(18)
          .opacity(this.working ? this.breath : 0.62)
      }
      Stack({ alignContent: Alignment.Start }) {
        Text() {
          ForEach(this.currentGlyphs, (glyph: string, index: number) => {
            Span(glyph).fontColor(this.sheenColor(index))
          }, (glyph: string, index: number) => `${index}:${glyph}`)
        }.fontFamily(this.appearance.fontFamily).fontSize(this.compact ? 13 : 15).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .opacity(this.labelMix).blur(2 * (1 - this.labelMix)).translate({ y: 2 * (1 - this.labelMix) })
        if (this.previousLabel) {
          Text(this.previousLabel).fontFamily(this.appearance.fontFamily).fontSize(this.compact ? 13 : 15).maxLines(1).width('100%')
            .textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor($r('app.color.text_tertiary'))
            .opacity(1 - this.labelMix).blur(2 * this.labelMix).translate({ y: -2 * this.labelMix })
            .position({ x: 0, y: 0 }).accessibilityLevel('no')
        }
      }
      .flexShrink(1)
    }
    .constraintSize({ maxWidth: '100%' }).flexShrink(1)
    .accessibilityText(this.label)
    .transition(this.appearance.effectStrength > 0 ? TransitionEffect.OPACITY.animation({
      duration: IS_PC ? Motion.desktop : Motion.fast, curve: Motion.standard }) : TransitionEffect.IDENTITY)
    .onVisibleAreaChange([0], (visible: boolean) => this.visibilityChanged(visible))
  }
}

// Rounded-square symbol used as the leading visual of cards and rows.
interface IconBadgeOptions {
  appearance: AppearanceStyle;
  icon: Resource;
  diameter: number;
  tint?: ResourceColor;
  fill?: ResourceColor;
  animatedIcon?: AnimatedIconName;
}

@Builder
export function iconBadge($$: IconBadgeOptions) {
  Column() {
    if ($$.animatedIcon) {
      AnimatedIcon({ iconName: $$.animatedIcon, iconSize: Math.round($$.diameter * 0.55), tint: $$.tint || $$.appearance.accent })
    } else {
      SymbolGlyph($$.icon).fontSize(Math.round($$.diameter * 0.55)).fontColor([$$.tint || $$.appearance.accent]).accessibilityLevel('no')
    }
  }.width($$.diameter).height($$.diameter).borderRadius(Math.round($$.diameter * 0.3))
  .justifyContent(FlexAlign.Center).backgroundColor($$.fill || $$.appearance.accentContainer)
}

// Small status pill, e.g. "仅本对话" / "OAuth" / "失败".
interface TagOptions {
  appearance: AppearanceStyle;
  text: string;
  strong?: boolean;
  danger?: boolean;
  margin?: Margin;
}

@Builder
export function statusTag($$: TagOptions) {
  Text($$.text).fontFamily($$.appearance.fontFamily).fontSize(11).height(20).padding({ left: 8, right: 8 }).borderRadius(10)
    .maxLines(1).margin($$.margin ?? 0)
    .fontColor($$.danger ? $r('app.color.danger') : $$.strong ? $$.appearance.onAccentContainer : $r('app.color.text_secondary'))
    .backgroundColor($$.danger ? $r('app.color.danger_container') : $$.strong ? $$.appearance.accentContainer : $r('app.color.surface_variant'))
}
