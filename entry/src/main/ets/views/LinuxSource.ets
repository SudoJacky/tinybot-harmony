import { MarkdownSpan, markdownSpanKey } from '../model/Markdown';
import { scriptLineLabel, scriptLines } from '../viewmodel/LinuxScript';
import { IS_PC } from '../common/DeviceForm';
import { Radius, Space } from '../common/Theme';
import { IconButton } from '../common/Widgets';
import { linuxLanguageLabel } from '../model/LinuxLanguage';
import { t } from '../model/I18n';

// The code surface stays dark in both appearance modes, like the terminal.
export class LinuxInk {
  static readonly canvas: string = '#1C1E20';
  static readonly bar: string = '#24282A';
  static readonly edge: string = '#393F41';
  static readonly text: string = '#F2F0EA';
  static readonly muted: string = '#A8B3B2';
  static readonly mint: string = '#9ADBC5';

  static syntax(kind: string): string {
    switch (kind) {
      case 'syntax-keyword': return '#CEB4FF';
      case 'syntax-string': return LinuxInk.mint;
      case 'syntax-number': return '#FFCA83';
      case 'syntax-comment': return LinuxInk.muted;
      case 'syntax-function': return '#98CCFF';
      case 'syntax-punctuation': return '#CED5D8';
      default: return LinuxInk.text;
    }
  }
}

// Keep the one-second clock local. A tick should not refresh a transcript,
// the embedded browser or the package list.
@Component
export struct LinuxProgressText {
  @Prop startedAt: number = 0;
  @Prop label: string = '';
  @Prop dark: boolean = false;
  @Prop compId: string = '';
  @State private now: number = Date.now();
  private timer: number = -1;

  aboutToAppear(): void { this.timer = setInterval(() => { this.now = Date.now(); }, 1000); }
  aboutToDisappear(): void { clearInterval(this.timer); }

  private elapsed(): string {
    const seconds = Math.max(0, Math.floor((this.now - this.startedAt) / 1000));
    return Math.floor(seconds / 60) + ':' + String(seconds % 60).padStart(2, '0');
  }

  build() {
    Text(this.label + ' · ' + this.elapsed()).id(this.compId).fontSize(13)
      .fontColor(this.dark ? LinuxInk.muted : $r('app.color.text_primary'))
  }
}

@Component
export struct LinuxSource {
  @Prop @Watch('refresh') source: string = '';
  @Prop @Watch('refresh') language: string = '';
  @State private lines: MarkdownSpan[][] = [];
  private revision: number = 0;

  aboutToAppear(): void { this.refresh(); }
  private refresh(): void { this.revision++; this.lines = scriptLines(this.source, this.language); }

  build() {
    List() {
      Repeat<MarkdownSpan[]>(this.lines)
        .each((line: RepeatItem<MarkdownSpan[]>) => {
          ListItem() {
            Row({ space: Space.md }) {
              Text(String(line.index + 1)).width(12 + String(this.lines.length).length * 8).textAlign(TextAlign.End)
                .fontFamily('monospace').fontSize(12).lineHeight(22).fontColor(LinuxInk.muted).accessibilityLevel('no')
              Text() {
                ForEach(line.item, (span: MarkdownSpan) => {
                  Span(span.text).fontColor(LinuxInk.syntax(span.kind))
                }, markdownSpanKey)
              }.layoutWeight(1).fontFamily('monospace').fontSize(14).lineHeight(22).fontColor(LinuxInk.text)
                .wordBreak(WordBreak.BREAK_ALL).copyOption(CopyOptions.LocalDevice)
            }.width('100%').alignItems(VerticalAlign.Top)
          }
        })
        .key((_line: MarkdownSpan[], index: number) => this.revision + '-' + index)
        .virtualScroll()
    }.id('linux-source-preview').width('100%').height('100%').backgroundColor(LinuxInk.canvas)
      .nestedScroll({ scrollForward: NestedScrollMode.SELF_FIRST, scrollBackward: NestedScrollMode.SELF_FIRST })
      .contentStartOffset(Space.md).contentEndOffset(Space.md).padding({ right: Space.md })
  }
}

@Component
export struct LinuxCodeReview {
  @Prop source: string = '';
  @Prop language: string = '';
  @State private expanded: boolean = false;

  @Builder
  private bar(full: boolean) {
    Row({ space: Space.sm }) {
      Text(linuxLanguageLabel(this.language)).fontFamily('monospace').fontSize(13)
        .fontColor(LinuxInk.mint).layoutWeight(1)
      Text(scriptLineLabel(this.source)).fontSize(12).fontColor(LinuxInk.muted)
      IconButton({ icon: full ? $r('sys.symbol.xmark') : $r('sys.symbol.arrow_up_left_and_arrow_down_right'),
        label: full ? t('关闭') : t('预览代码'), compId: full ? 'linux-review-close' : 'linux-review-expand',
        diameter: IS_PC ? 32 : 44, iconSize: 16, fill: LinuxInk.bar, tint: LinuxInk.text, onTap: () => { this.expanded = !full; } })
    }.width('100%').padding({ left: 14, right: 4 }).backgroundColor(LinuxInk.bar)
  }

  @Builder
  private fullSource() {
    Column() {
      this.bar(true)
      LinuxSource({ source: this.source, language: this.language }).layoutWeight(1)
    }.width('100%').height('100%').backgroundColor(LinuxInk.canvas)
  }

  build() {
    Column() {
      this.bar(false)
      LinuxSource({ source: this.source, language: this.language })
        .height(Math.min(200, Math.max(84, this.source.split('\n').length * 22 + Space.md * 2)))
    }.width('100%').borderRadius(Radius.lg).clip(true)
      .bindSheet($$this.expanded, this.fullSource(), { height: '90%', dragBar: false, showClose: false,
        radius: Radius.sheet, backgroundColor: LinuxInk.canvas, preferType: SheetType.BOTTOM })
  }
}
