import { AppearanceStyle } from '../common/AppearanceStyle';
import { chevronGlyph } from '../common/Chevron';
import { Motion, Radius } from '../common/Theme';
import { getLocale, t } from '../model/I18n';
import { ListedModel, ModelLimits, modelMediaDescription } from '../model/ModelMetadata';
import { modelMediaGlyphs } from './ModelMediaGlyphs';

function compactLimit(value: number): string {
  if (value % 1000000 === 0) { return (value / 1000000) + 'M'; }
  if (value % 1048576 === 0) { return (value / 1048576) + 'M'; }
  if (value % 1000 === 0) { return (value / 1000) + 'K'; }
  if (value % 1024 === 0) { return (value / 1024) + 'K'; }
  return value.toLocaleString(getLocale());
}

@Component
export struct DiscoveredModelRow {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop modelId: string = '';
  @Prop spec: ListedModel | undefined = undefined;
  @Prop selected: boolean = false;
  @Prop added: boolean = false;
  onToggle: () => void = () => {};
  @State private expanded: boolean = false;

  private toggleDetails(): void {
    this.getUIContext().animateTo({ duration: this.appearance.effectStrength > 0 ? Motion.medium : 0, curve: Motion.standard },
      () => { this.expanded = !this.expanded; });
  }

  @Builder
  selectionButton() {
    Button({ type: ButtonType.Normal, stateEffect: false }) {
      Row({ space: 12 }) {
        Text(this.modelId).fontFamily(this.appearance.fontFamily).fontSize(17).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary')).layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.added) {
          Text(t('已添加')).fontSize(12).fontColor($r('app.color.text_secondary'))
        } else {
          Stack() {
            SymbolGlyph($r('sys.symbol.checkmark')).fontSize(14).fontWeight(FontWeight.Bold).fontColor([this.appearance.onAccent])
              .scale({ x: this.selected ? 1 : 0.65, y: this.selected ? 1 : 0.65 }).opacity(this.selected ? 1 : 0)
              .animation({ duration: this.appearance.effectStrength > 0 ? Motion.fast : 0, curve: Motion.enter })
          }.width(22).height(22).borderRadius(11).backgroundColor(this.selected ? this.appearance.accent : Color.Transparent)
            .border({ width: 1.5, color: this.selected ? this.appearance.accent : $r('app.color.switch_outline') })
            .animation({ duration: this.appearance.effectStrength > 0 ? Motion.fast : 0, curve: Motion.standard })
        }
      }.width('100%')
    }.id('discovered-select-' + this.modelId).padding(0).width('100%').constraintSize({ minHeight: 44 })
      .height('auto').backgroundColor(Color.Transparent).enabled(!this.added)
      .accessibilityRole(AccessibilityRoleType.CHECKBOX).accessibilityChecked(this.added || this.selected)
      .accessibilityText(this.added ? t('{0}，已添加', [this.modelId]) : this.modelId).onClick(this.onToggle)
  }

  @Builder
  limitButton(limits: ModelLimits) {
    Button({ type: ButtonType.Normal, stateEffect: false }) {
      Row({ space: 5 }) {
        Text(limits.contextWindow !== undefined ? t('上下文') : t('Token 上限')).fontSize(12)
          .fontFamily(this.appearance.fontFamily).fontColor($r('app.color.text_secondary'))
        if (limits.contextWindow !== undefined) {
          Text(compactLimit(limits.contextWindow)).fontSize(14).fontFamily(this.appearance.fontFamily)
            .fontColor($r('app.color.text_primary')).fontWeight(FontWeight.Medium)
        }
        chevronGlyph({ subtle: true, scale: 0.8, angle: this.expanded ? 180 : 0 })
      }
    }.id('discovered-limits-' + this.modelId).height(44).padding(0).backgroundColor(Color.Transparent)
      .accessibilityText((limits.contextWindow !== undefined ? t('上下文 {0} tokens', [limits.contextWindow]) : t('Token 上限')) +
        ' · ' + (this.expanded ? t('已展开') : t('已收起'))).onClick(() => this.toggleDetails())
  }

  @Builder
  metric(label: string, value: number) {
    Column({ space: 2 }) {
      Text(label).fontFamily(this.appearance.fontFamily).fontSize(12).fontColor($r('app.color.text_secondary'))
      Text(value.toLocaleString(getLocale())).fontFamily(this.appearance.fontFamily).fontSize(14)
        .fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
    }.alignItems(HorizontalAlign.Start).flexGrow(1).padding({ right: 6, bottom: 3 })
  }

  @Builder
  limitDetails(limits: ModelLimits) {
    Column({ space: 8 }) {
      Text(t('Token 上限')).fontFamily(this.appearance.fontFamily).fontSize(12).fontColor($r('app.color.text_secondary'))
      Flex({ wrap: FlexWrap.Wrap }) {
        if (limits.contextWindow !== undefined) { this.metric(t('上下文窗口'), limits.contextWindow) }
        if (limits.maxInputTokens !== undefined) { this.metric(t('最大输入'), limits.maxInputTokens) }
        if (limits.maxOutputTokens !== undefined) { this.metric(t('最大输出'), limits.maxOutputTokens) }
      }.width('100%')
    }.id('discovered-details-' + this.modelId).width('100%').alignItems(HorizontalAlign.Start)
      .padding({ left: 12, right: 12, top: 10, bottom: 8 }).margin({ bottom: 8 })
      .borderRadius(Radius.sm).backgroundColor($r('app.color.page_background'))
      .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -4 })))
  }

  build() {
    Column() {
      this.selectionButton()
      if (modelMediaDescription(this.spec?.media) || this.spec?.limits) {
        Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center,
          justifyContent: modelMediaDescription(this.spec?.media) ? FlexAlign.SpaceBetween : FlexAlign.End }) {
          if (modelMediaDescription(this.spec?.media)) {
            modelMediaGlyphs({ appearance: this.appearance, media: this.spec?.media, framed: true })
          }
          if (this.spec?.limits) { this.limitButton(this.spec.limits) }
        }.width('100%').constraintSize({ minHeight: 32 })
      }
      if (this.expanded && this.spec?.limits) { this.limitDetails(this.spec.limits) }
    }.width('100%').padding({ left: 16, right: 16, top: 4, bottom: 4 }).clip(true)
  }
}
