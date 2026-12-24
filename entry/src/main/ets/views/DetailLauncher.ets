import { chevronGlyph } from '../common/Chevron';
import { ColorMetrics, LengthMetrics } from '@kit.ArkUI';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { t } from '../model/I18n';
import { Motion, Radius, Space } from '../common/Theme';
import { IconButton } from '../common/Widgets';
import { AnimatedIcon } from '../common/AnimatedIcon';
import { AnimatedIconName } from '../common/IconArtwork';

// Shares the same controls between the floating launcher and an open detail pane.
@Component
export struct DetailLauncher {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop desktop: boolean = false;
  @Prop floating: boolean = false;
  @Prop maxHeight: number = 0;
  @Prop canReturn: boolean = false;
  @Prop showCollapse: boolean = false;
  @Prop project: string = '';
  @Prop sideChatAvailable: boolean = false;
  @State private hovered: string = '';
  onFiles: () => void = () => {};
  onBrowser: () => void = () => {};
  onConsole: () => void = () => {};
  onScript: () => void = () => {};
  onSideChat: () => void = () => {};
  @BuilderParam context: () => void = this.emptyContext;
  onClose: () => void = () => {};
  onBack: () => void = () => {};

  @Builder emptyContext() {}

  @Builder
  option(icon: AnimatedIconName, label: string, compId: string, action: () => void) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: Space.md }) {
        AnimatedIcon({ iconName: icon, iconSize: this.desktop ? 16 : 19,
          tint: this.appearance.accent, interacting: this.hovered === compId })
        Text(label).fontFamily(this.appearance.fontFamily).fontSize(this.desktop ? 14 : 15).fontWeight(FontWeight.Medium)
          .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontColor($r('app.color.text_primary'))
        chevronGlyph({ pointing: 'right', subtle: true })
      }.width('100%').accessibilityLevel('no-hide-descendants')
    }.id(compId).width('100%').height(this.desktop ? 38 : 48).padding({ left: Space.md, right: Space.md })
    .borderRadius(Radius.sm).backgroundColor(this.hovered === compId ? $r('app.color.surface_variant') : $r('app.color.page_background'))
    .animation({ duration: this.appearance.effectStrength > 0 ? Motion.desktop : 0, curve: Motion.standard })
    .hoverEffect(HoverEffect.None)
    .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
    .focusBox({ strokeWidth: LengthMetrics.vp(2), strokeColor: ColorMetrics.resourceColor(this.appearance.accent),
          margin: LengthMetrics.vp(-2) })
    .accessibilityText(label).onClick(action)
    .onHover((hovered: boolean) => {
      if (hovered) { this.hovered = compId; }
      else if (this.hovered === compId) { this.hovered = ''; }
    })
  }

  build() {
    Column() {
      Row() {
        if (this.canReturn) {
          IconButton({ chevron: 'left', label: t('返回'), compId: 'detail-launcher-back', ghost: true,
            diameter: this.desktop ? 34 : 44, onTap: this.onBack })
        }
        Text(t('会话详情')).fontFamily(this.appearance.fontFamily).fontSize(this.desktop ? 15 : 16)
          .fontWeight(FontWeight.Medium).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1).fontColor($r('app.color.text_primary'))
        if (this.showCollapse) {
          IconButton({ icon: $r('sys.symbol.xmark'), label: t('关闭'), compId: 'detail-launcher-close',
            diameter: this.desktop ? 34 : 44, iconSize: 16, ghost: true, onTap: this.onClose })
        }
      }.width('100%').height(this.desktop ? 44 : 52).padding({ left: this.canReturn ? 4 : Space.page, right: 6 })
        .border({ width: { bottom: 0.5 }, color: $r('app.color.divider') })
      Scroll() {
        Column({ space: 6 }) {
          if (this.project) {
            Text(this.project).fontFamily(this.appearance.fontFamily).fontSize(13)
              .fontColor($r('app.color.text_secondary')).maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis }).padding({ left: 4, bottom: Space.xs })
          }
          this.option('folder', t('工作区文件'), 'detail-launcher-files', this.onFiles)
          this.option('browser', t('应用内浏览器'), 'detail-launcher-browser', this.onBrowser)
          this.option('code', t('Linux 终端'), 'detail-launcher-console', this.onConsole)
          this.option('document', t('Linux 脚本'), 'detail-launcher-script', this.onScript)
          if (this.sideChatAvailable) { this.option('sideChat', t('新建旁聊'), 'detail-launcher-side-chat', this.onSideChat) }
          this.context()
        }.width('100%').padding(this.desktop ? Space.md : Space.page).alignItems(HorizontalAlign.Start)
      }.width('100%').layoutWeight(this.floating ? 0 : 1).align(Alignment.Top)
        .constraintSize({ maxHeight: this.floating ? this.maxHeight - (this.desktop ? 44 : 52) : '100%' })
        .scrollBar(BarState.Auto)
    }.id('detail-launcher').width('100%').height(this.floating ? 'auto' : '100%').backgroundColor($r('app.color.surface'))
  }
}
