import { MarkdownSpan } from '../model/Markdown';
import { scriptLines } from '../viewmodel/LinuxScript';
import { Space } from '../common/Theme';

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
                })
              }.layoutWeight(1).fontFamily('monospace').fontSize(14).lineHeight(22).fontColor(LinuxInk.text)
                .wordBreak(WordBreak.BREAK_ALL).copyOption(CopyOptions.LocalDevice)
            }.width('100%').alignItems(VerticalAlign.Top)
          }
        })
        .key((_line: MarkdownSpan[], index: number) => this.revision + '-' + index)
        .virtualScroll()
    }.id('linux-source-preview').width('100%').height('100%').backgroundColor(LinuxInk.canvas)
      .contentStartOffset(Space.md).contentEndOffset(Space.md).padding({ right: Space.md })
  }
}
