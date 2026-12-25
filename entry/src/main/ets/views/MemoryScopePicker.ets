import { AppearanceStyle } from '../common/AppearanceStyle';
import { Segmented, settingsHeading } from '../common/Widgets';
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

interface ScopeOptions {
  title?: string;
  appearance: AppearanceStyle;
  scope: MemoryScope;
  projectLabel: string;
  threadLabel?: string;
  disabled: boolean;
  desktop: boolean;
  onSelect: (scope: MemoryScope) => void;
}

function scopes(options: ScopeOptions): MemoryScope[] {
  return options.projectLabel ? ['global', 'project', 'thread'] : ['global', 'thread'];
}

function scopeLabel(options: ScopeOptions, value: MemoryScope): string {
  if (value === 'global') { return t('所有对话'); }
  return value === 'project' ? options.projectLabel : options.threadLabel || t('仅本对话');
}

@Builder
function scopeOption(options: ScopeOptions, value: MemoryScope) {
  Row({ space: 12 }) {
    SymbolGlyph(memoryScopeIcon(value)).fontSize(19).fontColor([memoryScopeColor(value, options.appearance.accent)])
    Text(scopeLabel(options, value)).fontFamily(options.appearance.fontFamily).fontSize(15).layoutWeight(1)
      .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor($r('app.color.text_primary'))
    Stack() {
      Column().width(20).height(20).borderRadius(10)
        .backgroundColor(options.scope === value ? options.appearance.accent : Color.Transparent)
        .border({ color: options.scope === value ? options.appearance.accent : $r('app.color.text_tertiary'), width: 1 })
      SymbolGlyph($r('sys.symbol.checkmark')).fontSize(13).fontWeight(FontWeight.Bold).fontColor([options.appearance.onAccent])
        .scale({ x: options.scope === value ? 1 : 0, y: options.scope === value ? 1 : 0 })
        .animation({ duration: options.appearance.effectStrength > 0 ? Motion.fast : 0, curve: Motion.enter })
    }.width(22).height(22)
  }.padding({ left: 16, right: 16, top: 12, bottom: 12 })
  .width('100%').constraintSize({ minHeight: 54 }).focusable(false)
  .backgroundColor(options.scope === value ? gradientColor(options.appearance.accent, 0.08) : Color.Transparent)
  .animation({ duration: options.appearance.effectStrength > 0 ? Motion.fast : 0, curve: Motion.standard })
  .id('memory-scope-' + value).accessibilityGroup(true).accessibilitySelected(options.scope === value)
  .onClick(() => { if (!options.disabled) { options.onSelect(value); } })
}

@Builder
export function memoryScopePicker($$: ScopeOptions) {
  if ($$.desktop) {
    Segmented({ options: scopes($$).map((scope: MemoryScope) => scopeLabel($$, scope)),
      selected: scopes($$).indexOf($$.scope), compIdPrefix: 'memory-scope',
      optionIds: scopes($$).map((scope: MemoryScope) => 'memory-scope-' + scope),
      onSelect: (index: number) => { if (!$$.disabled) { $$.onSelect(scopes($$)[index]); } } })
      .id('memory-scope').width('100%').enabled(!$$.disabled)
      .accessibilityDescription(t('生效范围')).bindTips(t('生效范围') + ' · ' + scopeLabel($$, $$.scope), { appearingTime: 500 })
  } else {
    Column() {
      if ($$.title) { settingsHeading({ appearance: $$.appearance, title: $$.title, first: true }) }
      scopeOption($$, 'global')
      if ($$.projectLabel) { scopeOption($$, 'project') }
      scopeOption($$, 'thread')
    }.width('100%').id('memory-scope').borderRadius(Radius.lg).clip(true)
    .backgroundColor($r('app.color.surface'))
  }
}
