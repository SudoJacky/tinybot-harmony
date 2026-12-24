import { AppearanceStyle } from '../common/AppearanceStyle';
import { t } from '../model/I18n';
import { Font } from '../common/Theme';
import { skillFragments, SkillFragment } from '../model/SkillCompletion';

interface SkillResultTextOptions {
  appearance: AppearanceStyle;
  content: string;
  query: string;
  title?: boolean;
  compact?: boolean;
  fileName?: boolean;
}

@Builder
export function skillResultText($$: SkillResultTextOptions) {
  Text() {
    if (!$$.query.trim()) {
      Span($$.content.replace(/\s+/g, ' '))
    } else {
      ForEach(skillFragments($$.content, $$.query, !!$$.title), (part: SkillFragment) => {
        if (part.hit) {
          Span(part.text).fontWeight(FontWeight.Bold).fontColor($$.appearance.onAccentContainer)
            .textBackgroundStyle({ color: $$.appearance.accentContainer, radius: 3 })
        } else { Span(part.text) }
      }, (part: SkillFragment, index: number) => index + (part.hit ? '+' : '-') + part.text)
    }
  }.fontFamily($$.appearance.fontFamily)
    .fontSize($$.compact ? ($$.title ? 14 : 12) : ($$.title ? Font.body : Font.small))
    .fontColor($$.title || $$.fileName ? $r('app.color.text_primary') : $r('app.color.text_secondary'))
    .fontWeight($$.title ? FontWeight.Medium : FontWeight.Regular)
    .lineHeight($$.compact ? ($$.title ? 19 : 16) : ($$.title ? 22 : 21))
    .maxLines($$.compact ? 1 : 2).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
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
