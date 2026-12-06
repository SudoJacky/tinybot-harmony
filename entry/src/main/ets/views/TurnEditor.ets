import { curves, FrameCallback } from '@kit.ArkUI';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { Btn, Font } from '../common/Theme';
import { t } from '../model/I18n';
import { MAX_INPUT_TEXT } from '../model/PendingInput';

export interface BubbleAnchor { left: number; top: number; width: number; height: number; }

class TurnEditorLayoutFrame extends FrameCallback {
  private action: () => void;
  constructor(action: () => void) { super(); this.action = action; }
  onIdle(): void { this.action(); }
}

@Component
export struct TurnEditor {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  anchor?: BubbleAnchor;
  @Prop returnAnchor?: BubbleAnchor = undefined;
  @Prop committed: boolean = false;
  @Prop @Watch('closingChanged') closing: boolean = false;
  original: string = '';
  hasAttachmentsOrContext: boolean = false;
  @State private text: string = '';
  @Prop submitting: boolean = false;
  @Prop error: string = '';
  onCancel: () => void = () => {};
  onSubmit: (text: string) => void = () => {};
  onLift: () => void = () => {};
  onOpened: () => void = () => {};
  onClosed: () => void = () => {};
  @State private widthVp: number = 0;
  @State private heightVp: number = 0;
  @State private topVp: number = 0;
  @State private leftVp: number = 0;
  @State private cardHeight: number = 0;
  @State private measured: boolean = false;
  @State private expanded: boolean = false;
  private mounted: boolean = false;
  private motionRevision: number = 0;

  aboutToAppear(): void { this.text = this.original; this.mounted = true; }
  aboutToDisappear(): void { this.mounted = false; this.motionRevision++; }

  private cardWidth(): number {
    return Math.min(Math.max(0, this.widthVp - 24), Math.max(300, Math.min(520, (this.anchor?.width || 0) + 24)));
  }

  private cardLeft(): number {
    const anchor = this.anchor;
    return anchor ? Math.max(12, Math.min(this.widthVp - this.cardWidth() - 12,
      anchor.left + anchor.width - this.leftVp - this.cardWidth())) : (this.widthVp - this.cardWidth()) / 2;
  }

  private cardTop(): number {
    const top = this.anchor ? this.anchor.top - this.topVp : (this.heightVp - this.cardHeight) / 2;
    return Math.max(8, Math.min(top, this.heightVp - this.cardHeight - 8));
  }

  private destination(): BubbleAnchor | undefined { return this.closing ? this.returnAnchor ?? this.anchor : this.anchor; }

  private openWhenMeasured(): void {
    if (!this.mounted || this.measured || this.widthVp <= 24 || this.cardHeight <= 0) { return; }
    this.measured = true;
    // Establish the collapsed geometry before starting the spring.
    this.getUIContext().postFrameCallback(new TurnEditorLayoutFrame(() => {
      if (!this.mounted || this.closing) { return; }
      this.onLift();
      this.move(true);
    }));
  }

  private closingChanged(): void {
    if (!this.closing || !this.mounted) { return; }
    this.getUIContext().postFrameCallback(new TurnEditorLayoutFrame(() => {
      if (this.closing && this.mounted) { this.move(false); }
    }));
  }

  private move(open: boolean): void {
    const revision = ++this.motionRevision;
    const finish = (): void => {
      if (!this.mounted || revision !== this.motionRevision || (open && this.closing)) { return; }
      if (open) { this.onOpened(); } else { this.onClosed(); }
    };
    if (this.appearance.effectStrength === 0 || !this.measured || this.expanded === open) {
      this.expanded = open;
      finish();
      return;
    }
    this.getUIContext().animateTo({ curve: curves.springMotion(0.32, 0.82), onFinish: finish },
      () => { this.expanded = open; });
  }

  @Builder
  bubblePreview(anchor: BubbleAnchor | undefined, text: string) {
    if (anchor && text) {
      Text(text).fontFamily(this.appearance.fontFamily).fontSize(Font.body).lineHeight(24)
        .fontColor($r('app.color.text_primary')).align(Alignment.TopStart)
        .padding({ left: 14, right: 14, top: 10, bottom: 10 }).width(anchor.width).height(anchor.height).clip(true)
        .position({ x: anchor.left - this.leftVp, y: anchor.top - this.topVp })
        .opacity(this.measured && !this.expanded ? 1 : 0).hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
    }
  }

  @Builder
  editorFields() {
    Column({ space: 8 }) {
      TextArea({ text: this.text }).id('turn-edit-input').fontFamily(this.appearance.fontFamily)
        .fontSize(Font.body).fontColor($r('app.color.text_primary')).backgroundColor(Color.Transparent)
        .padding(4).maxLength(MAX_INPUT_TEXT).constraintSize({ minHeight: 46, maxHeight: Math.max(48, this.heightVp * 0.48) })
        .accessibilityText(t('改写')).enabled(!this.submitting)
        .onChange((value: string) => { this.text = value; })
      if (this.error) { Text(this.error).fontSize(Font.caption).fontColor($r('app.color.danger')) }
      Row({ space: 8 }) {
        Button(t('取消')).attributeModifier(Btn.textSmall).enabled(!this.closing && !this.submitting).onClick(this.onCancel)
        Button(t('重新发送')).id('turn-edit-send').attributeModifier(Btn.primarySmall)
          .enabled(this.expanded && !this.closing && !this.submitting &&
            this.text.trim() !== this.original.trim() && (!!this.text.trim() || this.hasAttachmentsOrContext))
          .onClick(() => this.onSubmit(this.text))
      }.justifyContent(FlexAlign.End).width('100%')
    }.width('100%').padding(12).opacity(this.expanded ? 1 : 0)
      .hitTestBehavior(this.expanded && !this.closing ? HitTestMode.Default : HitTestMode.None)
      .accessibilityLevel(this.expanded && !this.closing ? 'auto' : 'no-hide-descendants')
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column().width('100%').height('100%').backgroundColor(this.expanded ? '#14000000' : Color.Transparent)
        .backdropBlur(this.expanded ? 3 : 0)
        .onClick(() => { if (!this.submitting && !this.closing) { this.onCancel(); } })
      Stack({ alignContent: Alignment.TopStart }) {
        Column() { this.editorFields() }
          .width('100%').borderRadius({ topLeft: 20, topRight: 20, bottomLeft: 20, bottomRight: 6 })
          .backgroundColor(this.appearance.userBubble).clip(true)
          .scale({
            x: this.expanded ? 1 : (this.destination()?.width ?? this.cardWidth() * 0.96) / Math.max(1, this.cardWidth()),
            y: this.expanded ? 1 : (this.destination()?.height ?? this.cardHeight * 0.96) / Math.max(1, this.cardHeight),
            centerX: 0, centerY: 0
          }).onAreaChange((_old: Area, area: Area) => { this.cardHeight = Number(area.height); this.openWhenMeasured(); })
      }.width(this.cardWidth()).position({ x: this.cardLeft(), y: this.cardTop() })
        .translate({
          x: this.expanded || !this.destination() ? 0 : this.destination()!.left - this.leftVp - this.cardLeft(),
          y: this.expanded || !this.destination() ? 0 : this.destination()!.top - this.topVp - this.cardTop()
        }).opacity(this.measured && (this.expanded || !!this.destination()) ? 1 : 0)
      this.bubblePreview(this.destination(), this.committed ? this.text.trim() : this.original)
    }.width('100%').height('100%').onAreaChange((_old: Area, area: Area) => {
      this.widthVp = Number(area.width); this.heightVp = Number(area.height);
      this.leftVp = Number(area.globalPosition.x); this.topVp = Number(area.globalPosition.y);
      this.openWhenMeasured();
    })
  }
}
