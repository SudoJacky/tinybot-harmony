import { Chevron } from '../common/Chevron';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { Font, Motion, Radius, gradientColor } from '../common/Theme';
import { t } from '../model/I18n';

const CELL_WIDTH: number = 104;

// Scrollable grid shared by data views, CSV files and document previews.
// Header taps sort (when onHeaderTap is set); cell taps select (when onCellTap is set).
@Component
export struct DataTable {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop header: string[] = [];
  @Prop rows: string[][] = [];
  @Prop numeric: boolean[] = [];
  @Prop sortColumn: number = -1;
  @Prop ascending: boolean = true;
  @Prop selectedRow: number = -1;
  @Prop selectedColumn: number = -1;
  @State private viewport: number = 0;
  maxHeight: number = 320;
  onHeaderTap?: (column: number) => void;
  onCellTap?: (row: number, column: number) => void;

  private cellAlign(column: number): TextAlign {
    return this.numeric[column] ? TextAlign.End : TextAlign.Start;
  }

  private columnWidth(): number {
    const fitted = this.header.length ? (Math.floor(this.viewport) - 2) / this.header.length : 0;
    return fitted >= 80 ? fitted : CELL_WIDTH;
  }

  @Builder
  headerCell(label: string, column: number) {
    Row({ space: 2 }) {
      Text(label).fontFamily(this.appearance.fontFamily).fontSize(Font.caption).fontWeight(FontWeight.Medium).maxLines(2).layoutWeight(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis }).textAlign(this.cellAlign(column))
        .fontColor(this.sortColumn === column ? this.appearance.accent : $r('app.color.text_primary'))
      if (this.sortColumn === column) {
        Chevron({ pointing: 'up', tint: this.appearance.accent })
          .scale({ x: 0.75, y: 0.75 }).rotate({ angle: this.ascending ? 0 : 180 })
          .animation(this.appearance.effectStrength > 0 ? { duration: Motion.medium, curve: Motion.standard } : null)
      }
    }.width(this.columnWidth()).padding({ left: 10, right: 10, top: 10, bottom: 10 })
    .clickEffect(this.onHeaderTap && this.appearance.effectStrength > 0 ? Motion.press : null)
    .accessibilityGroup(true).accessibilityDescription(this.onHeaderTap ? t('按{0}排序', [label]) : '')
    .onClick(() => { if (this.onHeaderTap) { this.onHeaderTap(column); } })
  }

  @Builder
  cell(value: string, row: number, column: number) {
    Text(value).fontFamily(this.appearance.fontFamily).width(this.columnWidth()).fontSize(13).lineHeight(18).maxLines(3)
      .textOverflow({ overflow: TextOverflow.Ellipsis }).textAlign(this.cellAlign(column))
      .padding({ left: 10, right: 10, top: 8, bottom: 8 }).fontColor($r('app.color.text_primary'))
      .backgroundColor(row === this.selectedRow && column === this.selectedColumn ? this.appearance.accentContainer : Color.Transparent)
      .copyOption(this.onCellTap ? CopyOptions.None : CopyOptions.LocalDevice)
      .onClick(() => { if (this.onCellTap) { this.onCellTap(row, column); } })
  }

  build() {
    Scroll() {
      Column() {
        if (this.header.length > 0) {
          Row() {
            ForEach(this.header, (label: string, column: number) => { this.headerCell(label, column) },
              (label: string, column: number) => column + label)
          }.backgroundColor(gradientColor(this.appearance.accent, 0.09))
        }
        ForEach(this.rows, (row: string[], index: number) => {
          Row() {
            ForEach(row, (value: string, column: number) => { this.cell(value, index, column) },
              (value: string, column: number) => column + ':' + value)
          }.border({ width: { top: index > 0 || this.header.length > 0 ? 0.5 : 0 }, color: $r('app.color.divider') })
        }, (row: string[], index: number) => index + ':' + row.join('\u0001'))
      }.alignItems(HorizontalAlign.Start)
    }
    .scrollable(ScrollDirection.FREE).scrollBar(BarState.Auto).edgeEffect(EdgeEffect.Spring)
    .onAreaChange((before: Area, after: Area) => {
      if (before.width !== after.width) { this.viewport = Number(after.width); }
    })
    .constraintSize({ maxHeight: this.maxHeight }).width('100%').align(Alignment.TopStart)
    .borderRadius(Radius.sm).clip(true).border({ width: 0.5, color: $r('app.color.divider') })
  }
}
