import { chevronGlyph } from '../common/Chevron';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { FileDiff } from '../model/FileDiff';
import { t } from '../model/I18n';
import { fileDiffCard } from './FileDiffCard';
import { Btn } from '../common/Theme';

@Component
export struct TurnChangesCard {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop changes: FileDiff[] = [];
  @State private expanded: boolean = false;
  @State private selected: string = '';
  @State private filePage: number = 0;
  @State private diffPage: number = 0;
  private visible(): FileDiff[] { return this.changes.slice(this.filePage * 10, (this.filePage + 1) * 10); }
  build() {
    Column({ space: 4 }) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: 8 }) {
          Text(t('本轮修改 · {0} 个文件', [this.changes.length])).fontFamily(this.appearance.fontFamily).fontSize(13).layoutWeight(1).fontColor($r('app.color.text_primary'))
          chevronGlyph({ pointing: 'down', tint: $r('app.color.text_secondary'), angle: this.expanded ? 180 : 0 })
        }.width('100%')
      }.id('turn-changes-toggle').fontFamily(this.appearance.fontFamily).height(32).backgroundColor(Color.Transparent).onClick(() => { this.expanded = !this.expanded; })
      if (this.expanded) {
        ForEach(this.visible(), (diff: FileDiff) => {
          Column({ space: 4 }) {
            Button({ type: ButtonType.Normal }) {
              Row({ space: 8 }) {
                Text(diff.path).fontFamily(this.appearance.fontFamily).fontSize(12).layoutWeight(1).maxLines(2).fontColor($r('app.color.text_primary'))
                Text('+' + diff.added).fontFamily(this.appearance.fontFamily).fontSize(12).fontColor(this.appearance.accent)
                Text('−' + diff.removed).fontFamily(this.appearance.fontFamily).fontSize(12).fontColor($r('app.color.danger'))
              }.width('100%')
            }.fontFamily(this.appearance.fontFamily).constraintSize({ minHeight: 36 }).backgroundColor(Color.Transparent)
              .onClick(() => { this.selected = this.selected === diff.path ? '' : diff.path; this.diffPage = 0; })
            if (this.selected === diff.path) {
              fileDiffCard({ appearance: this.appearance, ui: this.getUIContext(), diff: diff, page: this.diffPage })
              if (diff.rows.length > 40) {
                Row({ space: 12 }) {
                  Button(t('上一页')).fontFamily(this.appearance.fontFamily).attributeModifier(Btn.textSmall).enabled(this.diffPage > 0).onClick(() => { this.diffPage--; })
                  Text((this.diffPage + 1) + ' / ' + Math.ceil(diff.rows.length / 40)).fontFamily(this.appearance.fontFamily).fontSize(12).fontColor($r('app.color.text_secondary'))
                  Button(t('下一页')).fontFamily(this.appearance.fontFamily).attributeModifier(Btn.textSmall).enabled((this.diffPage + 1) * 40 < diff.rows.length).onClick(() => { this.diffPage++; })
                }
              }
            }
          }.width('100%')
        }, (diff: FileDiff) => diff.path)
        if (this.changes.length > 10) {
          Row({ space: 12 }) {
            Button(t('上一页')).fontFamily(this.appearance.fontFamily).attributeModifier(Btn.textSmall).enabled(this.filePage > 0).onClick(() => { this.filePage--; this.selected = ''; })
            Text((this.filePage + 1) + ' / ' + Math.ceil(this.changes.length / 10)).fontFamily(this.appearance.fontFamily).fontSize(12).fontColor($r('app.color.text_secondary'))
            Button(t('下一页')).fontFamily(this.appearance.fontFamily).attributeModifier(Btn.textSmall).enabled((this.filePage + 1) * 10 < this.changes.length).onClick(() => { this.filePage++; this.selected = ''; })
          }
        }
      }
    }.id('turn-changes-card').width('100%').padding({ left: 10, right: 10, top: 6, bottom: 6 }).borderRadius(12).backgroundColor($r('app.color.surface_variant'))
  }
}
