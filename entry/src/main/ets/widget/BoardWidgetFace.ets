import { loadingTransition } from '../common/LoadingTransition';

interface BoardWidgetFieldsOptions {
  title: string;
  line1: string;
  line2: string;
  line3: string;
  status: string;
}

@Builder
export function boardWidgetFields($$: BoardWidgetFieldsOptions) {
  Column({ space: 4 }) {
    Text($$.title).fontSize(14).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_secondary'))
      .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).padding({ right: 28 })
    if ($$.line1) {
      Text($$.line1).fontSize(20).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary')).maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    if ($$.line2) { Text($$.line2).fontSize(13).fontColor($r('app.color.text_secondary')).maxLines(1)
      .wordBreak(WordBreak.BREAK_ALL).textOverflow({ overflow: TextOverflow.Ellipsis }) }
    if ($$.line3) { Text($$.line3).fontSize(13).fontColor($r('app.color.text_secondary')).maxLines(1)
      .wordBreak(WordBreak.BREAK_ALL).textOverflow({ overflow: TextOverflow.Ellipsis }) }
    Blank()
    if ($$.status) {
      Text($$.status).fontSize(11).fontColor($r('app.color.text_secondary')).maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
  }.width('100%').height('100%').alignItems(HorizontalAlign.Start).padding(14).backgroundColor($r('app.color.surface'))
}

interface BoardWidgetRefreshIconOptions { artwork: boolean; busy?: boolean; angle?: number; }

@Builder
export function boardWidgetRefreshIcon($$: BoardWidgetRefreshIconOptions) {
  Stack() {
    if ($$.busy) {
      LoadingProgress().width(14).height(14).color($$.artwork ? Color.White : $r('app.color.text_primary'))
        .transition(loadingTransition(false))
    } else {
      SymbolGlyph($r('sys.symbol.arrow_clockwise')).fontSize(14).fontColor([$$.artwork ? Color.White : $r('app.color.text_primary')])
        .transition(loadingTransition(true))
    }
  }.width(24).height(24).borderRadius(12).rotate({ angle: $$.angle ?? 0 })
    .backgroundColor($$.artwork ? '#A61B2525' : $r('app.color.surface'))
    .border({ width: 0.75, color: $$.artwork ? '#66FFFFFF' : $r('app.color.divider') })
}
