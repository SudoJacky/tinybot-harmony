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

  build() {
    Column({ space: 4 }) {
      FormLink({ action: 'router', abilityName: 'EntryAbility', moduleName: 'entry',
        params: { tinybotAction: 'board-widget', widgetAction: this.title ? 'open' : 'choose', widgetId: this.widgetId } }) {
        Column({ space: 4 }) {
          if (this.picture) {
            Image('memory://' + this.picture).width('100%').height('100%').objectFit(ImageFit.Contain).accessibilityText(this.title)
          } else {
            Text(this.title || $r('app.string.board_form_choose')).fontSize(16).fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            if (this.line1) { Text(this.line1).fontSize(14).maxLines(1).fontColor($r('app.color.text_primary')) }
            if (this.line2) { Text(this.line2).fontSize(13).maxLines(1).fontColor($r('app.color.text_secondary')) }
            if (this.line3) { Text(this.line3).fontSize(13).maxLines(1).fontColor($r('app.color.text_secondary')) }
          }
        }.width('100%').height('100%').alignItems(HorizontalAlign.Start)
      }.width('100%').layoutWeight(1)
      if (this.status) { Text(this.status).fontSize(11).maxLines(2).fontColor($r('app.color.text_secondary')).width('100%') }
      if (this.title) {
        Row({ space: 6 }) {
          if (this.inlineRefresh) {
            FormLink({ action: 'message', params: { message: 'refresh' } }) { this.actionLabel($r('app.string.board_form_refresh')) }
          } else {
            FormLink({ action: 'router', abilityName: 'EntryAbility', moduleName: 'entry',
              params: { tinybotAction: 'board-widget', widgetAction: 'refresh', widgetId: this.widgetId } }) { this.actionLabel($r('app.string.board_form_refresh_app')) }
          }
          FormLink({ action: 'router', abilityName: 'EntryAbility', moduleName: 'entry',
            params: { tinybotAction: 'board-widget', widgetAction: 'choose', widgetId: this.widgetId } }) { this.actionLabel($r('app.string.board_form_edit')) }
        }.width('100%')
      }
    }.width('100%').height('100%').padding(12).alignItems(HorizontalAlign.Start).backgroundColor($r('app.color.surface'))
  }
}
