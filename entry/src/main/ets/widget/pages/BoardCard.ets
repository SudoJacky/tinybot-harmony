import { BoardWidgetFields, BoardWidgetRefreshIcon } from '../BoardWidgetFace';

const storage = new LocalStorage();

@Entry(storage)
@Component
struct BoardCard {
  @LocalStorageProp('widgetId') widgetId: string = '';
  @LocalStorageProp('title') title: string = '';
  @LocalStorageProp('line1') line1: string = '';
  @LocalStorageProp('line2') line2: string = '';
  @LocalStorageProp('line3') line3: string = '';
  @LocalStorageProp('editor') editor: boolean = false;
  @LocalStorageProp('picture') picture: string = '';
  @LocalStorageProp('inlineRefresh') inlineRefresh: boolean = false;
  @LocalStorageProp('status') status: string = '';

  @Builder
  refreshButton() {
    if (this.inlineRefresh) {
      FormLink({ action: 'message', params: { message: 'refresh' } }) { BoardWidgetRefreshIcon({ artwork: !!this.picture }) }
        .width(44).height(44).accessibilityText($r('app.string.board_form_refresh')).accessibilityLevel('yes')
    } else {
      FormLink({ action: 'router', abilityName: 'EntryAbility', moduleName: 'entry',
        params: { tinybotAction: 'board-widget', widgetAction: 'refresh', widgetId: this.widgetId } }) { BoardWidgetRefreshIcon({ artwork: !!this.picture }) }
        .width(44).height(44).accessibilityText($r('app.string.board_form_refresh_app')).accessibilityLevel('yes')
    }
  }

  @Builder
  face() {
    if (this.picture) {
      Image('memory://' + this.picture).width('100%').height('100%').objectFit(ImageFit.Cover).accessibilityText(this.title)
    } else if (this.title) {
      BoardWidgetFields({ title: this.title, line1: this.line1, line2: this.line2, line3: this.line3, status: this.status })
    } else {
      Column({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.plus')).fontSize(22).fontColor([$r('app.color.accent')])
        Text($r('app.string.board_form_choose')).fontSize(15).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
        if (this.status) { Text(this.status).fontSize(12).textAlign(TextAlign.Center).maxLines(2).fontColor($r('app.color.text_secondary')) }
      }.width('100%').height('100%').padding(12).justifyContent(FlexAlign.Center)
    }
  }

  build() {
    Stack({ alignContent: Alignment.TopEnd }) {
      if (this.editor && this.title) {
        FormLink({ action: 'message', params: { message: 'editWidget' } }) { this.face() }.width('100%').height('100%')
      } else {
        FormLink({ action: 'router', abilityName: 'EntryAbility', moduleName: 'entry',
          params: { tinybotAction: 'board-widget', widgetAction: this.title ? 'open' : 'choose', widgetId: this.widgetId } }) { this.face() }
          .width('100%').height('100%')
      }
      if (this.title) { this.refreshButton() }
    }.width('100%').height('100%').clip(true).backgroundColor($r('app.color.surface'))
  }
}
