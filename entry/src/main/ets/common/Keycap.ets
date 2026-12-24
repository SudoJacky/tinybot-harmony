import { AppearanceStyle } from './AppearanceStyle';

// A chord is read as one label, with a separate cap for each physical key.
interface KeycapOptions {
  appearance: AppearanceStyle;
  chord: string;
  // Selection hints reserve space but should not be read again with the row label.
  selectionHint?: boolean;
  leftMargin?: number;
}

@Builder
export function keycap($$: KeycapOptions) {
  Row({ space: 3 }) {
    ForEach($$.chord.split('+'), (key: string) => {
      Text(key).fontFamily($$.appearance.fontFamily).fontSize(11).fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_secondary')).maxLines(1).textAlign(TextAlign.Center)
        .constraintSize({ minWidth: 18, minHeight: 19 }).padding({ left: 5, right: 5, top: 1, bottom: 1 })
        .backgroundColor($r('app.color.surface')).borderRadius(5)
        .border({ width: { top: 0.5, left: 0.5, right: 0.5, bottom: 1.25 }, color: $r('app.color.divider') })
    }, (key: string) => key)
  }.margin({ left: $$.leftMargin ?? 0 }).visibility($$.selectionHint === false ? Visibility.Hidden : Visibility.Visible)
    .accessibilityLevel($$.selectionHint === undefined ? 'auto' : 'no-hide-descendants')
      .accessibilityGroup(true).accessibilityText($$.chord).hitTestBehavior(HitTestMode.None)
}
