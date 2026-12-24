import { boardWidgetFields, boardWidgetRefreshIcon } from '../BoardWidgetFace';
import { loadingTransition } from '../../common/LoadingTransition';
import { ChoiceTarget } from '../../model/WidgetChoice';

const storage = new LocalStorage();

@Entry(storage)
@Component
struct ChoiceCard {
  @LocalStorageProp('widgetId') widgetId: string = '';
  @LocalStorageProp('title') title: string = '';
  @LocalStorageProp('editor') editor: boolean = false;
  @LocalStorageProp('line1') line1: string = '';
  @LocalStorageProp('line2') line2: string = '';
  @LocalStorageProp('line3') line3: string = '';
  @LocalStorageProp('picture') @Watch('answerChanged') picture: string = '';
  @LocalStorageProp('targets') targets: ChoiceTarget[] = [];
  @LocalStorageProp('status') status: string = '';
  @LocalStorageProp('choiceError') @Watch('answerChanged') choiceError: string = '';
  @LocalStorageProp('inlineRefresh') inlineRefresh: boolean = false;
  @LocalStorageProp('openToRefresh') openToRefresh: boolean = false;
  @State private turning: ChoiceTarget | undefined = undefined;
  @State private frontPicture: string = '';
  @State private frontReady: boolean = false;
  @State private flipping: boolean = false;
  @State private showPending: boolean = false;
  @State private frontAngle: number = 0;
  @State private backAngle: number = -90;
  @State private refreshAngle: number = 0;
  @State private refreshing: boolean = false;
  private tappedAt: number = 0;

  private turn(target: ChoiceTarget): void {
    this.tappedAt = Date.now();
    this.refreshing = false;
    this.frontPicture = this.picture;
    this.frontReady = false;
    this.frontAngle = 0;
    this.backAngle = -90;
    this.flipping = false;
    this.showPending = false;
    this.turning = target;
    this.tiltBack(this.tappedAt, 33, 420);
  }

  private tiltBack(tap: number, angle: number, duration: number): void {
    // The next face may arrive at any point, including during a cold start. Approach the edge continuously
    // while leaving enough of the back visible to finish the turn once that face is decoded.
    animateTo({ duration: duration, curve: Curve.Linear, onFinish: () => {
      if (!this.turning || this.flipping || tap !== this.tappedAt) { return; }
      const remaining = 80 - angle;
      if (Date.now() - tap > 2000 || remaining < 3) { this.showPending = true; }
      if (remaining >= 3) { this.tiltBack(tap, angle + remaining / 3, 760); }
    } }, () => { this.frontAngle = angle; });
  }

  private finishTurn(): void {
    this.turning = undefined;
    this.frontPicture = '';
    this.flipping = false;
  }

  private answerChanged(field: string): void {
    this.refreshing = false;
    if (!this.picture || (field === 'choiceError' && this.choiceError)) { this.finishTurn(); }
  }

  private playFlip(picture: string): void {
    if (!this.turning || this.flipping || picture !== this.picture || picture === this.frontPicture) { return; }
    this.flipping = true;
    // The back is already decoded. Forms do not support animation delay, so chain the two local halves.
    animateTo({ duration: 160, curve: Curve.EaseIn, onFinish: () => {
      if (!this.flipping) { return; }
      animateTo({ duration: 280, curve: Curve.EaseOut, onFinish: () => this.finishTurn() },
        () => { this.backAngle = 0; });
    } }, () => { this.frontAngle = 90; });
  }

  private actionPending(): boolean {
    return this.flipping || ((!!this.turning || this.refreshing) && Date.now() - this.tappedAt < 8000);
  }

  @Builder
  face() {
    if (this.picture) {
      Image('memory://' + (this.turning && this.backAngle < 0 ? this.frontPicture : this.picture))
        .width('100%').height('100%').objectFit(ImageFit.Fill).accessibilityText(this.title)
    } else if (this.title) {
      boardWidgetFields({ title: this.title, line1: this.line1, line2: this.line2, line3: this.line3, status: this.status })
    } else {
      Column({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.plus')).fontSize(22).fontColor([$r('app.color.accent')])
        Text($r('app.string.board_form_choose')).fontSize(15).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
        if (this.status) { Text(this.status).fontSize(12).maxLines(2).fontColor($r('app.color.text_secondary')) }
      }.width('100%').height('100%').justifyContent(FlexAlign.Center)
    }
  }
  @Builder
  croppedFace(target: ChoiceTarget, picture: string, incoming: boolean) {
    Stack({ alignContent: Alignment.TopStart }) {
      Image('memory://' + picture).width((100 / target.w) + '%').height((100 / target.h) + '%').objectFit(ImageFit.Fill)
        .position({ x: (-100 * target.x / target.w) + '%', y: (-100 * target.y / target.h) + '%' })
        .onComplete((event) => {
          if (event?.loadingStatus === 1) {
            if (incoming) { this.playFlip(picture); }
            else if (picture === this.frontPicture) { this.frontReady = true; }
          }
        })
        .onError(() => {
          if (incoming && picture === this.picture) {
            postCardAction(this, { action: 'message', params: { message: 'imageLoadFailed' } });
            this.finishTurn();
          }
        })
    }.width('100%').height('100%').clip(true).rotate({ x: 0, y: 1, z: 0, angle: incoming ? this.backAngle : this.frontAngle })
  }

  @Builder
  turnLayer(target: ChoiceTarget) {
    Stack() {
      this.croppedFace(target, this.frontPicture, false)
      if (this.picture && this.picture !== this.frontPicture) { this.croppedFace(target, this.picture, true) }
      if (this.showPending && !this.flipping) {
        Stack() { boardWidgetRefreshIcon({ artwork: true, busy: true }) }.transition(loadingTransition(false))
      }
    }.width((target.w * 100) + '%').height((target.h * 100) + '%').borderRadius(6).clip(true)
      .backgroundColor(this.frontReady || this.flipping ? '#18202B' : Color.Transparent)
      .position({ x: (target.x * 100) + '%', y: (target.y * 100) + '%' })
      .hitTestBehavior(HitTestMode.None).accessibilityLevel('no-hide-descendants')
  }
  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Stack() { this.face() }.width('100%').height('100%').onClick(() => {
        if (this.turning && this.actionPending()) { return; }
        if (this.editor) {
          postCardAction(this, { action: 'message', params: { message: 'editWidget' } });
          return;
        }
        postCardAction(this, { action: 'router', abilityName: 'EntryAbility', moduleName: 'entry',
          params: { tinybotAction: 'board-widget', widgetAction: this.title ? 'open' : 'choose', widgetId: this.widgetId } });
      })
      ForEach(this.targets, (target: ChoiceTarget) => {
        Row().width((target.w * 100) + '%').height((target.h * 100) + '%')
          .position({ x: (target.x * 100) + '%', y: (target.y * 100) + '%' })
          .accessibilityText(target.label).accessibilityLevel('yes').onClick(() => {
            if (!this.actionPending()) {
              if (target.flip !== false) { this.turn(target); }
              else { this.tappedAt = Date.now(); this.refreshing = true; }
              postCardAction(this, { action: 'message', params: { message: 'chooseButton', button: target.id, frame: this.picture } });
            }
          })
      }, (target: ChoiceTarget) => this.picture + target.id)
      if (this.turning) { this.turnLayer(this.turning) }
      if (this.title) {
        Stack() {
          boardWidgetRefreshIcon({ artwork: !!this.picture, busy: this.refreshing, angle: this.refreshAngle })
        }.width(36).height(36)
          .position({ right: 0, top: 0 }).accessibilityText(this.openToRefresh && !this.inlineRefresh ? $r('app.string.board_form_refresh_app') : $r('app.string.board_form_refresh')).accessibilityLevel('yes')
          .onClick(() => {
            if (this.actionPending()) { return; }
            if (this.turning) { this.finishTurn(); }
            if (this.inlineRefresh || !this.openToRefresh) {
              this.tappedAt = Date.now();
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
