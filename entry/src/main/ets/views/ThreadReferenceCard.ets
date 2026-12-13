import { AppearanceStyle } from '../common/AppearanceStyle';
import { t } from '../model/I18n';
import { ThreadReference } from '../model/ThreadReferences';
import { IconButton } from '../common/Widgets';
import { gradientColor, Motion, Radius, shortTime, Space } from '../common/Theme';

@Component
export struct ThreadReferenceCard {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop reference: ThreadReference;
  removable: boolean = false;
  @Prop disabled: boolean = false;
  onRemove: () => void = () => {};
  @State private previewing: boolean = false;

  @Builder
  referenceMark() {
    Stack() {
      SymbolGlyph($r('sys.symbol.text_bubble_left_2')).fontSize(16).fontColor([this.appearance.accent])
    }.width(30).height(30).borderRadius(10).backgroundColor(gradientColor(this.appearance.accent, 0.1))
      .accessibilityLevel('no-hide-descendants')
  }

  @Builder
  preview() {
    // FIT_CONTENT sheets already supply the scrolling viewport for long snapshots.
    Column({ space: Space.md }) {
      if (this.reference.truncated) {
        Text(this.reference.fullContent !== undefined ? t('已保存完整快照，模型可按需补读；此处展示最近内容。') : t('内容较长，仅引用最近部分。'))
          .fontFamily(this.appearance.fontFamily).fontSize(13).fontColor($r('app.color.warning'))
      }
      Column({ space: Space.md }) {
        Row({ space: 10 }) {
          this.referenceMark()
          Text(this.reference.title).fontFamily(this.appearance.fontFamily).fontSize(16).fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary')).layoutWeight(1)
          if (this.reference.capturedAt > 0) {
            Text(shortTime(this.reference.capturedAt)).fontFamily(this.appearance.fontFamily).fontSize(12)
              .fontColor($r('app.color.text_secondary'))
          }
        }.width('100%')
        Divider().strokeWidth(0.5).color($r('app.color.divider'))
        Text(this.reference.content).fontFamily(this.appearance.fontFamily).fontSize(15).lineHeight(24)
          .copyOption(CopyOptions.LocalDevice).fontColor($r('app.color.text_primary')).width('100%')
      }.width('100%').padding(Space.lg).borderRadius(Radius.lg).backgroundColor($r('app.color.surface'))
      Text(t('引用的是选择时的文字快照，不含附件和工具记录。')).fontFamily(this.appearance.fontFamily)
        .fontSize(12).lineHeight(18).fontColor($r('app.color.text_secondary'))
    }.width('100%').alignItems(HorizontalAlign.Start)
      .padding({ left: Space.page, right: Space.page, top: Space.sm, bottom: Space.xl })
  }

  build() {
    Row({ space: 8 }) {
      this.referenceMark()
      Column({ space: 2 }) {
        Text(this.reference.title).fontFamily(this.appearance.fontFamily).fontSize(13).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontColor($r('app.color.text_primary')).fontWeight(FontWeight.Medium)
        Text(this.reference.truncated && this.reference.fullContent === undefined ? t('会话引用 · 最近部分') : t('会话引用 · 文字快照')).fontFamily(this.appearance.fontFamily)
          .fontSize(11).fontColor($r('app.color.text_secondary'))
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      if (this.removable) {
        IconButton({ icon: $r('sys.symbol.xmark'), label: t('移除会话引用'), compId: 'remove-reference-' + this.reference.threadId,
          diameter: 36, iconSize: 13, disabled: this.disabled, onTap: this.onRemove })
      }
    }.id('reference-' + this.reference.threadId).width('100%').padding({ left: 10, right: 6, top: 6, bottom: 6 })
    .borderRadius(Radius.md).backgroundColor(gradientColor(this.appearance.accent, 0.065))
    .hoverEffect(HoverEffect.Highlight).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
    .onClick(() => { this.previewing = true; })
    .bindSheet($$this.previewing, this.preview(), { radius: Radius.sheet, title: { title: t('会话引用') }, height: SheetSize.FIT_CONTENT, dragBar: true,
      backgroundColor: $r('app.color.page_background') })
  }
}
