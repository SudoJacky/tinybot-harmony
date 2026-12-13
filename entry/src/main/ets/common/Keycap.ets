import { AppearanceStyle } from './AppearanceStyle';

// A chord is read as one label, with a separate cap for each physical key.
@Component
export struct Keycap {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop chord: string = '';

  build() {
    Row({ space: 3 }) {
      ForEach(this.chord.split('+'), (key: string) => {
        Text(key).fontFamily(this.appearance.fontFamily).fontSize(11).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_secondary')).maxLines(1).textAlign(TextAlign.Center)
          .constraintSize({ minWidth: 18, minHeight: 19 }).padding({ left: 5, right: 5, top: 1, bottom: 1 })
          .backgroundColor($r('app.color.surface')).borderRadius(5)
          .border({ width: { top: 0.5, left: 0.5, right: 0.5, bottom: 1.25 }, color: $r('app.color.divider') })
      }, (key: string) => key)
    }.accessibilityGroup(true).accessibilityText(this.chord).hitTestBehavior(HitTestMode.None)
  }
}
