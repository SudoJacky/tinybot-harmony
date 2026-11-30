import { loadingTransition } from '../common/LoadingTransition';

@Component
export struct BoardWidgetFields {
  @Prop title: string = '';
  @Prop line1: string = '';
  @Prop line2: string = '';
  @Prop line3: string = '';
  @Prop status: string = '';

  build() {
    Column({ space: 4 }) {
      Text(this.title).fontSize(14).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_secondary'))
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).padding({ right: 28 })
      if (this.line1) {
        Text(this.line1).fontSize(20).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary')).maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      if (this.line2) { Text(this.line2).fontSize(13).fontColor($r('app.color.text_secondary')).maxLines(1)
        .wordBreak(WordBreak.BREAK_ALL).textOverflow({ overflow: TextOverflow.Ellipsis }) }
      if (this.line3) { Text(this.line3).fontSize(13).fontColor($r('app.color.text_secondary')).maxLines(1)
        .wordBreak(WordBreak.BREAK_ALL).textOverflow({ overflow: TextOverflow.Ellipsis }) }
      Blank()
      if (this.status) {
        Text(this.status).fontSize(11).fontColor($r('app.color.text_secondary')).maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }.width('100%').height('100%').alignItems(HorizontalAlign.Start).padding(14).backgroundColor($r('app.color.surface'))
  }
}

@Component
export struct BoardWidgetRefreshIcon {
  @Prop artwork: boolean = false;
  @Prop busy: boolean = false;
  build() {
    Stack() {
      if (this.busy) {
        LoadingProgress().width(14).height(14).color(this.artwork ? Color.White : $r('app.color.text_primary'))
          .transition(loadingTransition(false))
      } else {
        SymbolGlyph($r('sys.symbol.arrow_clockwise')).fontSize(14).fontColor([this.artwork ? Color.White : $r('app.color.text_primary')])
          .transition(loadingTransition(true))
      }
    }.width(24).height(24).borderRadius(12)
      .backgroundColor(this.artwork ? '#A61B2525' : $r('app.color.surface'))
      .border({ width: 0.75, color: this.artwork ? '#66FFFFFF' : $r('app.color.divider') })
  }
}
