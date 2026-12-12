import { AppearanceStyle } from '../common/AppearanceStyle';
import { gradientColor, Motion, Radius } from '../common/Theme';
import { t } from '../model/I18n';
import { MemoryScope } from '../model/Productivity';

export function memoryScopeIcon(scope: MemoryScope): Resource {
  if (scope === 'project') { return $r('sys.symbol.folder'); }
  if (scope === 'thread') { return $r('sys.symbol.text_bubble_left_2'); }
  return $r('sys.symbol.worldclock');
}

export function memoryScopeColor(scope: MemoryScope, accent: ResourceColor): ResourceColor {
  if (scope === 'project') { return $r('app.color.model_text_ink'); }
  if (scope === 'thread') { return $r('app.color.model_image_ink'); }
  return accent;
}

@Component
export struct MemoryScopePicker {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop scope: MemoryScope = 'thread';
  onSelect: (scope: MemoryScope) => void = () => {};
  @Prop projectLabel: string = '';
  @Prop threadLabel: string = '';
  @Prop disabled: boolean = false;
  @Prop desktop: boolean = false;

  @Builder
  scopeOption(label: string, value: MemoryScope) {
    Row({ space: 12 }) {
      SymbolGlyph(memoryScopeIcon(value)).fontSize(19).fontColor([memoryScopeColor(value, this.appearance.accent)])
      Text(label).fontFamily(this.appearance.fontFamily).fontSize(15).layoutWeight(1)
        .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor($r('app.color.text_primary'))
      Stack() {
        Circle().width(20).height(20).fill(this.scope === value ? this.appearance.accent : Color.Transparent)
          .stroke(this.scope === value ? this.appearance.accent : $r('app.color.text_tertiary')).strokeWidth(1)
        SymbolGlyph($r('sys.symbol.checkmark')).fontSize(13).fontWeight(FontWeight.Bold).fontColor([this.appearance.onAccent])
          .scale({ x: this.scope === value ? 1 : 0, y: this.scope === value ? 1 : 0 })
          .animation({ duration: this.appearance.effectStrength > 0 ? Motion.fast : 0, curve: Motion.enter })
      }.width(22).height(22)
    }.padding({ left: 16, right: 16, top: this.desktop ? 9 : 12, bottom: this.desktop ? 9 : 12 })
    .width('100%').constraintSize({ minHeight: this.desktop ? 44 : 54 })
    .focusable(this.desktop && !this.disabled).hoverEffect(this.desktop ? HoverEffect.Highlight : HoverEffect.None)
    .backgroundColor(this.scope === value ? gradientColor(this.appearance.accent, 0.08) : Color.Transparent)
    .animation({ duration: this.appearance.effectStrength > 0 ? Motion.fast : 0, curve: Motion.standard })
    .id('memory-scope-' + value).accessibilityGroup(true).accessibilitySelected(this.scope === value)
    .onClick(() => { if (!this.disabled) { this.onSelect(value); } })
  }

  build() {
    Column() {
      this.scopeOption(t('所有对话'), 'global')
      if (this.projectLabel) { this.scopeOption(this.projectLabel, 'project') }
      this.scopeOption(this.threadLabel || t('仅本对话'), 'thread')
    }.width('100%').id('memory-scope').borderRadius(Radius.lg).clip(true)
    .backgroundColor($r('app.color.surface')).border({ width: 0.5, color: $r('app.color.divider') })
  }
}
