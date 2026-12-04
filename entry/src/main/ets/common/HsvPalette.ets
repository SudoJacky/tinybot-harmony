import { colorHsv, HsvColor, hsvColor } from '../model/Appearance';
import { t } from '../model/I18n';
import { AppearanceStyle } from './AppearanceStyle';
import { Font } from './Theme';

@Component
export struct HsvPalette {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop @Watch('syncColor') color: string = '#000000';
  @Prop interactive: boolean = true;
  @Prop compact: boolean = false;
  idPrefix: string = '';
  onColor: (color: string) => void = () => {};
  @State private hsv: HsvColor = { hue: 0, saturation: 0, value: 0 };
  @State private paletteWidth: number = 0;
  @State private paletteHeight: number = 0;
  private shownHex: string = '';
  private readonly hueGradient: LinearGradient = new LinearGradient([
    { color: '#FF0000', offset: 0 }, { color: '#FFFF00', offset: 1 / 6 },
    { color: '#00FF00', offset: 2 / 6 }, { color: '#00FFFF', offset: 3 / 6 },
    { color: '#0000FF', offset: 4 / 6 }, { color: '#FF00FF', offset: 5 / 6 }, { color: '#FF0000', offset: 1 }
  ]);

  aboutToAppear(): void { this.syncColor(); }

  private syncColor(): void {
    const hex = this.color.toUpperCase();
    // A round trip through HEX quantizes HSV and would move the thumb during a drag.
    if (hex === this.shownHex || !/^#[0-9A-F]{6}$/.test(hex)) { return; }
    this.hsv = colorHsv(hex, this.hsv.hue);
    this.shownHex = hex;
  }

  private select(hue: number, saturation: number, value: number): void {
    this.hsv = { hue: hue, saturation: saturation, value: value };
    const hex = hsvColor(hue, saturation, value);
    if (hex === this.shownHex && hex === this.color.toUpperCase()) { return; }
    this.shownHex = hex;
    this.onColor(hex);
  }

  private selectPalette(event: GestureEvent): void {
    if (!this.interactive || this.paletteWidth <= 0 || this.paletteHeight <= 0) { return; }
    const finger = event.fingerList.find((point: FingerInfo) => !!point);
    if (!finger) { return; }
    const saturation = Math.max(0, Math.min(1, finger.localX / this.paletteWidth));
    const value = 1 - Math.max(0, Math.min(1, finger.localY / this.paletteHeight));
    this.select(this.hsv.hue, saturation, value);
  }

  @Builder
  palette() {
    Stack({ alignContent: Alignment.TopStart }) {
      Stack() {
        Column().width('100%').height('100%').backgroundColor(hsvColor(this.hsv.hue, 1, 1))
          .linearGradient({ direction: GradientDirection.Right, colors: [['#FFFFFFFF', 0], ['#00FFFFFF', 1]] })
        Column().width('100%').height('100%')
          .linearGradient({ direction: GradientDirection.Bottom, colors: [['#00000000', 0], ['#FF000000', 1]] })
      }.width('100%').height('100%').borderRadius(16).clip(true).hitTestBehavior(HitTestMode.None)
      if (this.paletteWidth > 0 && this.paletteHeight > 0) {
        Circle().width(16).height(16).fill(hsvColor(this.hsv.hue, this.hsv.saturation, this.hsv.value))
          .stroke(Color.White).strokeWidth(3).shadow({ radius: 2, color: '#66000000' })
          .position({ x: this.paletteWidth * this.hsv.saturation - 8, y: this.paletteHeight * (1 - this.hsv.value) - 8 })
          .hitTestBehavior(HitTestMode.None)
      }
    }.id(this.idPrefix + '-palette').width('100%').aspectRatio(1).accessibilityLevel('no-hide-descendants')
      .onAreaChange((_old: Area, area: Area) => {
        this.paletteWidth = Number(area.width);
        this.paletteHeight = Number(area.height);
      })
      .priorityGesture(GestureGroup(GestureMode.Exclusive,
        PanGesture({ fingers: 1, isFingerCountLimited: true, direction: PanDirection.All, distance: 0 })
          .onActionStart((event: GestureEvent) => this.selectPalette(event))
          .onActionUpdate((event: GestureEvent) => this.selectPalette(event))
          .onActionEnd((event: GestureEvent) => this.selectPalette(event)),
        TapGesture().onAction((event: GestureEvent) => this.selectPalette(event))))
  }

  build() {
    Column({ space: 9 }) {
      this.palette()
      Column() {
        Row() {
          Text(t('色相')).fontFamily(this.appearance.fontFamily).fontSize(Font.small).fontColor($r('app.color.text_primary'))
          Blank()
          Text(this.hsv.hue.toFixed(2) + '°').fontFamily(this.appearance.fontFamily).fontSize(Font.small)
            .fontColor($r('app.color.text_secondary')).accessibilityLevel('no')
        }.width('100%').padding({ left: 4, right: 4 })
        Slider({ value: this.hsv.hue, min: 0, max: 360, step: 1, style: SliderStyle.InSet })
          .id(this.idPrefix + '-hue').width('100%').height(32).enabled(this.interactive)
          .trackColor(this.hueGradient).selectedColor(Color.Transparent).trackThickness(20).blockSize({ width: 14, height: 14 })
          .blockColor(hsvColor(this.hsv.hue, 1, 1)).blockBorderColor(Color.White).blockBorderWidth(2.5)
          .accessibilityText(t('色相')).onChange((value: number) => {
            if (this.interactive) { this.select(value, this.hsv.saturation, this.hsv.value); }
          })
      }.width('100%')
    }.width('100%').constraintSize({ maxWidth: this.compact ? 216 : 270 }).padding(10)
      .borderRadius(20).backgroundColor($r('app.color.surface')).border({ width: 0.5, color: $r('app.color.divider') })
      .shadow({ radius: 10, color: '#18000000', offsetY: 3 })
  }
}
