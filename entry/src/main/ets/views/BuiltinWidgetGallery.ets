import { AppearanceStyle } from '../common/AppearanceStyle';
import { SendFrame } from '../common/SendBubbleMotion';
import { Btn, Motion, gradientColor } from '../common/Theme';
import { BuiltinWidget, builtinWidgets } from '../model/BuiltinWidgets';
import { t } from '../model/I18n';

const CARD_INSET: number = 12;
const CARD_BORDER_WIDTH: number = 0.5;
const CARD_CONTENT_RADIUS: number = 12;

@Component
export struct BuiltinWidgetGallery {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop adding: string = '';
  @Prop available: boolean = true;
  @Prop balanceAvailable: boolean = false;
  @Prop animateEntrance: boolean = false;
  onAdd: (id: string) => void = () => {};
  @State private previewsVisible: boolean = true;
  @State private columns: number = 2;
  private mounted: boolean = false;

  aboutToAppear(): void {
    this.mounted = true;
    this.previewsVisible = !this.animateEntrance || this.appearance.effectStrength === 0;
  }

  aboutToDisappear(): void { this.mounted = false; }

  private revealPreviews(): void {
    if (this.previewsVisible) { return; }
    this.getUIContext().postFrameCallback(new SendFrame(() => {
      if (this.mounted) { this.previewsVisible = true; }
    }));
  }

  private previewAnimation(index: number): AnimateParam | null {
    const strength = this.appearance.effectStrength;
    if (!this.animateEntrance || strength === 0) { return null; }
    return { duration: strength <= 0.35 ? Motion.desktop : Motion.medium, curve: Motion.enter,
      delay: strength > 0.35 && index >= this.columns ? 40 : 0 };
  }

  @Builder private preview(widget: BuiltinWidget, index: number) {
    Column({ space: 7 }) {
      Row({ space: 5 }) {
        Circle().width(5).height(5).fill(widget.color)
        Text(widget.label).fontSize(10).fontColor(widget.color).maxLines(1)
      }.width('100%')
      if (widget.id === 'ascii') {
        Text('    .:-=+***+=-:.\n .:+*  .:@@:.  *+:.\n :=#  :@  @:  #=:\n  .:+*=-::-=*+:.').fontFamily('monospace').fontSize(12).lineHeight(17)
          .fontColor(widget.color).textAlign(TextAlign.Center).margin({ top: 10 })
      } else if (widget.id === 'tarot') {
        Row({ space: 5 }) {
          ForEach(['I', 'II', 'III'], (name: string) => {
            Column({ space: 3 }) {
              Text('✴').fontSize(14).fontColor('#DCC797')
              Text(name).fontSize(9).fontColor('#DCC797')
            }.width(24).height(48).justifyContent(FlexAlign.Center).borderRadius(4).backgroundColor('#253547')
          }, (name: string) => name)
        }.margin({ top: 6 })
      } else if (widget.id === 'balance') {
        Text('—').fontSize(30).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
          .height(50).margin({ top: 5 })
        Text(t('余额与额度')).fontSize(10).fontColor($r('app.color.text_secondary'))
      } else if (widget.id === 'clock') {
        Text(new Date().toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit' })).fontSize(32).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary')).margin({ top: 6 })
        Row({ space: 5 }) {
          ForEach([0, 1, 2, 3, 4, 5, 6], (day: number) => {
            Circle().width(day === 3 ? 9 : 5).height(day === 3 ? 9 : 5).fill(day === 3 ? widget.color : gradientColor(widget.color, 0.25))
          }, (day: number) => day.toString())
        }.margin({ top: 4 })
      } else if (widget.id === 'focus') {
        Stack() {
          Circle().width(72).height(72).fill(Color.Transparent).stroke(gradientColor(widget.color, 0.25)).strokeWidth(3)
          Text('25:00').fontSize(23).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
        }.margin({ top: 3 })
      } else if (widget.id === 'todo') {
        Column({ space: 12 }) {
          ForEach([0, 1, 2], (row: number) => {
            Row({ space: 8 }) {
              Circle().width(12).height(12).fill(row === 0 ? widget.color : Color.Transparent).stroke(widget.color).strokeWidth(1)
              Row().width(row === 1 ? '70%' : '50%').height(4).borderRadius(3).backgroundColor(gradientColor(widget.color, row === 0 ? 0.15 : 0.4))
            }.width('100%')
          }, (row: number) => row.toString())
        }.padding({ top: 12, bottom: 4 }).width('100%')
      } else {
        Text(t('每一个\n值得期待的日子')).fontSize(18).fontWeight(FontWeight.Medium).fontColor(widget.color)
          .lineHeight(26).width('100%').margin({ top: 10 })
      }
    }.opacity(this.previewsVisible ? 1 : 0)
      .translate({ y: !this.previewsVisible && this.appearance.effectStrength > 0.35 ? 6 : 0 })
      .animation(this.previewAnimation(index))
      .alignItems(HorizontalAlign.Center).width('100%').height(132).padding(14).borderRadius(CARD_CONTENT_RADIUS)
      .backgroundColor(gradientColor(widget.color, 0.09)).accessibilityText(widget.title)
  }
  @Builder private item(widget: BuiltinWidget, index: number) {
    Column({ space: 10 }) {
      this.preview(widget, index)
      Column({ space: 4 }) {
        Text(widget.title).fontSize(15).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary')).maxLines(1)
        Text(widget.description).fontSize(11).fontColor($r('app.color.text_secondary')).maxLines(2).height(32)
      }.width('100%').alignItems(HorizontalAlign.Start)
      Button(this.adding === widget.id ? t('正在添加…') : t('添加卡片')).attributeModifier(Btn.tonal).width('100%')
        .id('builtin-widget-add-' + widget.id).accessibilityText(t('添加「{0}」', [widget.title]))
        .enabled(this.available && !this.adding && (widget.id !== 'balance' || this.balanceAvailable))
        .onClick(() => this.onAdd(widget.id))
    }.width('100%').padding(CARD_INSET).borderRadius(CARD_CONTENT_RADIUS + CARD_INSET + CARD_BORDER_WIDTH)
      .backgroundColor($r('app.color.surface')).border({ width: CARD_BORDER_WIDTH, color: $r('app.color.divider') })
  }
  build() {
    Column({ space: 14 }) {
      Column({ space: 6 }) {
        Text(t('内置卡片')).fontSize(22).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
        Text(t('精心做好，添加就能用。')).fontSize(13).fontColor($r('app.color.text_secondary'))
      }.width('100%').alignItems(HorizontalAlign.Start)
      GridRow({ columns: { xs: 2, sm: 3 }, gutter: { x: 12, y: 12 },
        breakpoints: { value: ['640vp'], reference: BreakpointsReference.ComponentSize } }) {
        ForEach(builtinWidgets(), (widget: BuiltinWidget, index: number) => {
          GridCol() { this.item(widget, index) }
        }, (widget: BuiltinWidget) => widget.id)
      }.width('100%').onBreakpointChange((breakpoint: string) => { this.columns = breakpoint === 'xs' ? 2 : 3; })
        .onAppear(() => this.revealPreviews())
      if (!this.balanceAvailable) {
        Text(t('余额卡片需要先在模型服务设置中配置余额查询。')).fontSize(12).fontColor($r('app.color.text_secondary')).width('100%')
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
