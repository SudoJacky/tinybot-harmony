import { AppearanceStyle } from '../common/AppearanceStyle';
import { Segmented } from '../common/Widgets';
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

  private scopes(): MemoryScope[] {
    return this.projectLabel ? ['global', 'project', 'thread'] : ['global', 'thread'];
  }

  private label(value: MemoryScope): string {
    if (value === 'global') { return t('所有对话'); }
    return value === 'project' ? this.projectLabel : this.threadLabel || t('仅本对话');
  }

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
    }.padding({ left: 16, right: 16, top: 12, bottom: 12 })
    .width('100%').constraintSize({ minHeight: 54 }).focusable(false)
    .backgroundColor(this.scope === value ? gradientColor(this.appearance.accent, 0.08) : Color.Transparent)
    .animation({ duration: this.appearance.effectStrength > 0 ? Motion.fast : 0, curve: Motion.standard })
    .id('memory-scope-' + value).accessibilityGroup(true).accessibilitySelected(this.scope === value)
    .onClick(() => { if (!this.disabled) { this.onSelect(value); } })
  }

  build() {
    if (this.desktop) {
      Segmented({ options: this.scopes().map((scope: MemoryScope) => this.label(scope)),
        selected: this.scopes().indexOf(this.scope), compIdPrefix: 'memory-scope',
        optionIds: this.scopes().map((scope: MemoryScope) => 'memory-scope-' + scope),
        onSelect: (index: number) => { if (!this.disabled) { this.onSelect(this.scopes()[index]); } } })
        .id('memory-scope').width('100%').enabled(!this.disabled)
        .accessibilityDescription(t('生效范围')).bindTips(t('生效范围') + ' · ' + this.label(this.scope), { appearingTime: 500 })
    } else {
      Column() {
        this.scopeOption(this.label('global'), 'global')
        if (this.projectLabel) { this.scopeOption(this.label('project'), 'project') }
        this.scopeOption(this.label('thread'), 'thread')
      }.width('100%').id('memory-scope').borderRadius(Radius.lg).clip(true)
      .backgroundColor($r('app.color.surface')).border({ width: 0.5, color: $r('app.color.divider') })
    }
  }
}
