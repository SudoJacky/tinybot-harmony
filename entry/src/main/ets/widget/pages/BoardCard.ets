const storage = new LocalStorage();

@Entry(storage)
@Component
struct BoardCard {
  @LocalStorageProp('widgetId') widgetId: string = '';
  @LocalStorageProp('title') title: string = '';
  @LocalStorageProp('line1') line1: string = '';
  @LocalStorageProp('line2') line2: string = '';
  @LocalStorageProp('line3') line3: string = '';
  @LocalStorageProp('picture') picture: string = '';
  @LocalStorageProp('inlineRefresh') inlineRefresh: boolean = false;
  @LocalStorageProp('status') status: string = '';

  @Builder
  actionLabel(label: Resource) {
    Text(label).fontSize(13).fontWeight(FontWeight.Medium).fontColor($r('app.color.on_accent_container'))
      .padding({ left: 10, right: 10 }).height(34).borderRadius(17).backgroundColor($r('app.color.accent_container'))
  }

  @Builder
  refreshIcon() {
    Row() {
      SymbolGlyph($r('sys.symbol.arrow_clockwise')).fontSize(14).fontColor([$r('app.color.on_accent_container')])
    }.width(24).height(24).justifyContent(FlexAlign.Center)
      .backgroundColor($r('app.color.accent_container')).borderRadius(12)
  }

  @Builder
  refreshButton() {
    if (this.inlineRefresh) {
      FormLink({ action: 'message', params: { message: 'refresh' } }) { this.refreshIcon() }
        .width(44).height(44).accessibilityText($r('app.string.board_form_refresh')).accessibilityLevel('yes')
    } else {
      FormLink({ action: 'router', abilityName: 'EntryAbility', moduleName: 'entry',
        params: { tinybotAction: 'board-widget', widgetAction: 'refresh', widgetId: this.widgetId } }) { this.refreshIcon() }
        .width(44).height(44).accessibilityText($r('app.string.board_form_refresh_app')).accessibilityLevel('yes')
    }
  }

  build() {
    Column() {
      Row() {
        FormLink({ action: 'router', abilityName: 'EntryAbility', moduleName: 'entry',
          params: { tinybotAction: 'board-widget', widgetAction: this.title ? 'open' : 'choose', widgetId: this.widgetId } }) {
          Text(this.title || $r('app.string.board_form_choose')).fontSize(16).fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%').textAlign(TextAlign.Start)
        }.layoutWeight(1).height(44)
        if (this.title) { this.refreshButton() }
      }.width('100%').padding({ left: 12 })
      FormLink({ action: 'router', abilityName: 'EntryAbility', moduleName: 'entry',
        params: { tinybotAction: 'board-widget', widgetAction: this.title ? 'open' : 'choose', widgetId: this.widgetId } }) {
        Column({ space: 4 }) {
          if (this.picture) {
            Image('memory://' + this.picture).width('100%').height('100%').objectFit(ImageFit.Contain).accessibilityText(this.title)
          } else {
            if (this.line1) { Text(this.line1).fontSize(14).maxLines(1).fontColor($r('app.color.text_primary')) }
            if (this.line2) { Text(this.line2).fontSize(13).maxLines(1).fontColor($r('app.color.text_secondary')) }
            if (this.line3) { Text(this.line3).fontSize(13).maxLines(1).fontColor($r('app.color.text_secondary')) }
          }
        }.width('100%').height('100%').alignItems(HorizontalAlign.Start).padding({ left: 12, right: 12 })
      }.width('100%').layoutWeight(1)
      Row({ space: 6 }) {
        if (this.status) {
          Text(this.status).fontSize(11).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            .fontColor($r('app.color.text_secondary')).layoutWeight(1)
        }
        if (this.title) {
          FormLink({ action: 'router', abilityName: 'EntryAbility', moduleName: 'entry',
            params: { tinybotAction: 'board-widget', widgetAction: 'choose', widgetId: this.widgetId } }) { this.actionLabel($r('app.string.board_form_edit')) }
        }
      }.width('100%').justifyContent(FlexAlign.End).padding({ left: 12, right: 12 })
    }.width('100%').height('100%').padding({ bottom: 8 }).alignItems(HorizontalAlign.Start).backgroundColor($r('app.color.surface'))
  }
}
