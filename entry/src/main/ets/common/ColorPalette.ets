import { colorHsv, hsvColor } from '../model/Appearance';
import { t } from '../model/I18n';
import { Radius } from './Theme';

@Component
export struct ColorPalette {
  @Prop @Watch('syncColor') color: string = '#000000';
  paletteHeight: number = 92;
  onColor: (color: string) => void = () => {};
  @State private hue: number = 0;
  @State private saturation: number = 0;
  @State private hsvValue: number = 0;
  @State private paletteWidth: number = 1;
  private readonly spectrum: LinearGradient = new LinearGradient([
    { color: '#FF0000', offset: 0 }, { color: '#FFFF00', offset: 1 / 6 }, { color: '#00FF00', offset: 2 / 6 },
    { color: '#00FFFF', offset: 3 / 6 }, { color: '#0000FF', offset: 4 / 6 }, { color: '#FF00FF', offset: 5 / 6 },
    { color: '#FF0000', offset: 1 }
  ]);

  aboutToAppear(): void { this.syncColor(); }

  private syncColor(): void {
    if (!/^#[\da-f]{6}$/i.test(this.color) || this.color.toUpperCase() === hsvColor(this.hue, this.saturation, this.hsvValue)) { return; }
    const value = colorHsv(this.color, this.hue);
    this.hue = value.hue;
    this.saturation = value.saturation;
    this.hsvValue = value.value;
  }

  private choosePoint(event: GestureEvent): void {
    const finger = event.fingerList.find((point: FingerInfo) => !!point);
    if (!finger) { return; }
    this.saturation = Math.max(0, Math.min(1, finger.localX / this.paletteWidth));
    this.hsvValue = 1 - Math.max(0, Math.min(1, finger.localY / this.paletteHeight));
    this.onColor(hsvColor(this.hue, this.saturation, this.hsvValue));
  }

  build() {
    Column({ space: 2 }) {
      Stack({ alignContent: Alignment.TopStart }) {
        Stack() {
          Column().width('100%').height('100%').backgroundColor(hsvColor(this.hue, 1, 1))
            .linearGradient({ direction: GradientDirection.Right, colors: [['#FFFFFFFF', 0], ['#00FFFFFF', 1]] })
          Column().width('100%').height('100%')
            .linearGradient({ direction: GradientDirection.Bottom, colors: [['#00000000', 0], ['#FF000000', 1]] })
        }.width('100%').height('100%').borderRadius(Radius.sm).clip(true).hitTestBehavior(HitTestMode.None)
        Circle().width(16).height(16).fill(hsvColor(this.hue, this.saturation, this.hsvValue))
          .stroke(Color.White).strokeWidth(2).shadow({ radius: 2, color: '#66000000' })
          .position({ x: this.paletteWidth * this.saturation - 8, y: this.paletteHeight * (1 - this.hsvValue) - 8 })
          .hitTestBehavior(HitTestMode.None)
      }.width('100%').height(this.paletteHeight).accessibilityLevel('no-hide-descendants')
        .onAreaChange((_old: Area, area: Area) => { this.paletteWidth = Math.max(1, Number(area.width)); })
        .priorityGesture(GestureGroup(GestureMode.Exclusive,
          PanGesture({ fingers: 1, isFingerCountLimited: true, direction: PanDirection.All, distance: 0 })
            .onActionStart((event: GestureEvent) => this.choosePoint(event))
            .onActionUpdate((event: GestureEvent) => this.choosePoint(event))
            .onActionEnd((event: GestureEvent) => this.choosePoint(event)),
          TapGesture().onAction((event: GestureEvent) => this.choosePoint(event))))
      Slider({ value: this.hue, min: 0, max: 360, step: 1 }).width('100%').height(30)
        .trackColor(this.spectrum).trackThickness(10).selectedColor(Color.Transparent).blockSize({ width: 16, height: 16 })
        .blockColor(hsvColor(this.hue, 1, 1)).blockBorderColor(Color.White).blockBorderWidth(2)
        .accessibilityText(t('色相')).onChange((hue: number) => {
          this.hue = hue;
          this.onColor(hsvColor(hue, this.saturation, this.hsvValue));
        })
    }.width('100%')
  }
}
