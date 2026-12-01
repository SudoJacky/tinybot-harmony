import { AppearanceStyle } from '../common/AppearanceStyle';
import { Btn, Font } from '../common/Theme';
import { t } from '../model/I18n';
import { MAX_INPUT_TEXT } from '../model/PendingInput';

export interface BubbleAnchor { top: number; right: number; width: number; }

@Component
export struct TurnEditor {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  anchor: BubbleAnchor = { top: 0, right: 0, width: 280 };
  original: string = '';
  hasAttachmentsOrContext: boolean = false;
  @State private text: string = '';
  @Prop submitting: boolean = false;
  @Prop error: string = '';
  onCancel: () => void = () => {};
  onSubmit: (text: string) => void = () => {};
  @State private widthVp: number = 0;
  @State private heightVp: number = 0;
  @State private topVp: number = 0;
  @State private leftVp: number = 0;
  @State private cardHeight: number = 120;

  aboutToAppear(): void { this.text = this.original; }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column().width('100%').height('100%').backgroundColor('#22000000').backdropBlur(12)
        .onClick(() => { if (!this.submitting) { this.onCancel(); } })
      Column({ space: 8 }) {
        TextArea({ text: this.text }).id('turn-edit-input').fontFamily(this.appearance.fontFamily)
          .fontSize(Font.body).fontColor($r('app.color.text_primary')).backgroundColor(Color.Transparent)
          .padding(4).maxLength(MAX_INPUT_TEXT).constraintSize({ minHeight: 46, maxHeight: Math.max(48, this.heightVp * 0.48) })
          .accessibilityText(t('改写')).defaultFocus(true).enabled(!this.submitting)
          .onChange((value: string) => { this.text = value; })
        if (this.error) { Text(this.error).fontSize(Font.caption).fontColor($r('app.color.danger')) }
        Row({ space: 8 }) {
          Button(t('取消')).attributeModifier(Btn.textSmall).enabled(!this.submitting).onClick(this.onCancel)
          Button(t('重新发送')).id('turn-edit-send').attributeModifier(Btn.primarySmall)
            .enabled(!this.submitting && this.text.trim() !== this.original.trim() && (!!this.text.trim() || this.hasAttachmentsOrContext))
            .onClick(() => this.onSubmit(this.text))
        }.justifyContent(FlexAlign.End).width('100%')
      }.padding(12).borderRadius({ topLeft: 20, topRight: 20, bottomLeft: 20, bottomRight: 6 })
        .backgroundColor(this.appearance.userBubble)
        .width(Math.min(this.anchor.width, Math.max(0, this.widthVp - 24)))
        .position({
          x: Math.max(12, Math.min(this.widthVp - 12, this.anchor.right - this.leftVp) - this.anchor.width),
          y: Math.max(8, Math.min(this.anchor.top - this.topVp, this.heightVp - this.cardHeight - 8))
        }).onAreaChange((_old: Area, area: Area) => { this.cardHeight = Number(area.height); })
    }.width('100%').height('100%').onAreaChange((_old: Area, area: Area) => {
      this.widthVp = Number(area.width); this.heightVp = Number(area.height);
      this.leftVp = Number(area.globalPosition.x); this.topVp = Number(area.globalPosition.y);
    })
  }
}
