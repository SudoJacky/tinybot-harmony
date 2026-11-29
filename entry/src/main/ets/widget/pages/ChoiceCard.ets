import { BoardWidgetFields, BoardWidgetRefreshIcon } from '../BoardWidgetFace';
import { ChoiceTarget } from '../../model/WidgetChoice';

const storage = new LocalStorage();

@Entry(storage)
@Component
struct ChoiceCard {
  @LocalStorageProp('widgetId') widgetId: string = '';
  @LocalStorageProp('title') title: string = '';
  @LocalStorageProp('line1') line1: string = '';
  @LocalStorageProp('line2') line2: string = '';
  @LocalStorageProp('line3') line3: string = '';
  @LocalStorageProp('picture') @Watch('answerChanged') picture: string = '';
  @LocalStorageProp('targets') targets: ChoiceTarget[] = [];
  @LocalStorageProp('status') status: string = '';
  @LocalStorageProp('choiceError') @Watch('answerChanged') choiceError: string = '';
  @LocalStorageProp('inlineRefresh') inlineRefresh: boolean = false;
  @State private turning: ChoiceTarget | undefined = undefined;
  @LocalStorageProp('openToRefresh') openToRefresh: boolean = false;
  @State private angle: number = 0;
  @State private refreshAngle: number = 0;
  @State private refreshing: boolean = false;
  private frameAtTap: string = '';
  private tappedAt: number = 0;
  private edgeReached: boolean = false;

  private turn(target: ChoiceTarget): void {
    this.turning = target;
    this.tappedAt = Date.now();
    this.frameAtTap = this.picture;
    this.edgeReached = false;
    animateTo({ duration: 280, curve: Curve.EaseIn, onFinish: () => {
      this.edgeReached = true;
      this.answerChanged();
    } }, () => { this.angle = 88; });
  }
  private answerChanged(): void {
    this.refreshing = false;
    if (!this.turning || !this.edgeReached || (this.picture === this.frameAtTap && !this.choiceError)) { return; }
    this.edgeReached = false;
    animateTo({ duration: 340, curve: Curve.EaseOut, onFinish: () => { this.turning = undefined; } },
      () => { this.angle = 0; });
  }
  @Builder
  face() {
    if (this.picture) {
      Image('memory://' + this.picture).width('100%').height('100%').objectFit(ImageFit.Fill).accessibilityText(this.title)
    } else if (this.title) {
      BoardWidgetFields({ title: this.title, line1: this.line1, line2: this.line2, line3: this.line3, status: this.status })
    } else {
      Column({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.plus')).fontSize(22).fontColor([$r('app.color.accent')])
        Text($r('app.string.board_form_choose')).fontSize(15).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
        if (this.status) { Text(this.status).fontSize(12).maxLines(2).fontColor($r('app.color.text_secondary')) }
      }.width('100%').height('100%').justifyContent(FlexAlign.Center)
    }
  }
  @Builder
  turnLayer(target: ChoiceTarget) {
    Stack({ alignContent: Alignment.TopStart }) {
      Stack({ alignContent: Alignment.TopStart }) {
        Image('memory://' + this.picture).width((100 / target.w) + '%').height((100 / target.h) + '%').objectFit(ImageFit.Fill)
          .position({ x: (-100 * target.x / target.w) + '%', y: (-100 * target.y / target.h) + '%' })
      }.width('100%').height('100%').clip(true).rotate({ x: 0, y: 1, z: 0, angle: this.angle })
    }.width((target.w * 100) + '%').height((target.h * 100) + '%').borderRadius(6).clip(true)
      .backgroundColor('#18202B').position({ x: (target.x * 100) + '%', y: (target.y * 100) + '%' })
      .hitTestBehavior(HitTestMode.None).accessibilityLevel('no-hide-descendants')
  }
  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Stack() { this.face() }.width('100%').height('100%').onClick(() => {
        postCardAction(this, { action: 'router', abilityName: 'EntryAbility', moduleName: 'entry',
          params: { tinybotAction: 'board-widget', widgetAction: this.title ? 'open' : 'choose', widgetId: this.widgetId } });
      })
      ForEach(this.targets, (target: ChoiceTarget) => {
        Row().width((target.w * 100) + '%').height((target.h * 100) + '%')
          .position({ x: (target.x * 100) + '%', y: (target.y * 100) + '%' })
          .accessibilityText(target.label).accessibilityLevel('yes').onClick(() => {
            if (!this.turning || Date.now() - this.tappedAt > 8000) {
              this.turn(target);
              postCardAction(this, { action: 'message', params: { message: 'chooseButton', button: target.id, frame: this.picture } });
            }
          })
      }, (target: ChoiceTarget) => this.picture + target.id)
      if (this.turning) { this.turnLayer(this.turning) }
      if (this.title) {
        Stack() { BoardWidgetRefreshIcon({ artwork: !!this.picture, busy: this.refreshing }).rotate({ angle: this.refreshAngle }) }.width(36).height(36)
          .position({ right: 0, top: 0 }).accessibilityText(this.openToRefresh && !this.inlineRefresh ? $r('app.string.board_form_refresh_app') : $r('app.string.board_form_refresh')).accessibilityLevel('yes')
          .onClick(() => {
            if (this.inlineRefresh || !this.openToRefresh) {
              this.refreshing = !!this.picture && !this.choiceError;
              animateTo({ duration: 450 }, () => { this.refreshAngle += 360; });
              postCardAction(this, { action: 'message', params: { message: 'refresh' } });
            }
            else { postCardAction(this, { action: 'router', abilityName: 'EntryAbility', moduleName: 'entry',
              params: { tinybotAction: 'board-widget', widgetAction: 'refresh', widgetId: this.widgetId } }); }
          })
      }
      if (this.choiceError && this.picture) {
        Text(this.choiceError).fontSize(12).fontColor(Color.White).backgroundColor('#D5222932').padding(6)
          .position({ bottom: 4, left: 8 }).borderRadius(6).hitTestBehavior(HitTestMode.None)
      }
    }.width('100%').height('100%').clip(true).backgroundColor($r('app.color.surface'))
  }
}
