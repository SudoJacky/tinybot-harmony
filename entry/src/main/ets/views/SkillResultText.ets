import { AppearanceStyle } from '../common/AppearanceStyle';
import { t } from '../model/I18n';
import { Font } from '../common/Theme';
import { skillFragments, SkillFragment } from '../model/SkillCompletion';

@Component
export struct SkillResultText {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop content: string;
  @Prop query: string;
  title: boolean = false;
  compact: boolean = false;
  fileName: boolean = false;

  build() {
    Text() {
      if (!this.query.trim()) {
        Span(this.content.replace(/\s+/g, ' '))
      } else {
        ForEach(skillFragments(this.content, this.query, this.title), (part: SkillFragment) => {
          if (part.hit) {
            Span(part.text).fontWeight(FontWeight.Bold).fontColor(this.appearance.onAccentContainer)
              .textBackgroundStyle({ color: this.appearance.accentContainer, radius: 3 })
          } else { Span(part.text) }
        }, (part: SkillFragment, index: number) => index + (part.hit ? '+' : '-') + part.text)
      }
    }.fontFamily(this.appearance.fontFamily)
      .fontSize(this.compact ? (this.title ? 14 : 12) : (this.title ? Font.body : Font.small))
      .fontColor(this.title || this.fileName ? $r('app.color.text_primary') : $r('app.color.text_secondary'))
      .fontWeight(this.title ? FontWeight.Medium : FontWeight.Regular)
      .lineHeight(this.compact ? (this.title ? 19 : 16) : (this.title ? 22 : 21))
      .maxLines(this.compact ? 1 : 2).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
  }
}

@Component
export struct SkillSynopsis {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop content: string;
  @State private expanded: boolean = false;
  small: boolean = false;
  @Prop wide: boolean = false;

  private limit(): number { return this.wide ? 360 : 96; }

  private long(): boolean {
    return this.content.length > this.limit() || this.content.split('\n').length > (this.wide ? 10 : 4);
  }

  private summary(): string {
    if (this.expanded || !this.long()) { return this.content; }
    const short = Array.from(this.content.replace(/\s+/g, ' ')).slice(0, this.limit()).join('').trimEnd();
    return short.length < this.content.length ? short + '…' : short;
  }

  build() {
    Text() {
      Span(this.summary())
      if (this.long()) {
        Span('  ' + (this.expanded ? t('收起') : t('展开'))).fontColor(this.appearance.accent).fontWeight(FontWeight.Medium)
      }
    }.fontFamily(this.appearance.fontFamily).fontSize(this.small ? 13 : Font.small).lineHeight(this.small ? 20 : 22)
      .fontColor($r('app.color.text_secondary')).width('100%').copyOption(CopyOptions.LocalDevice)
      .onClick(() => { if (this.long()) { this.expanded = !this.expanded; } })
  }
}
