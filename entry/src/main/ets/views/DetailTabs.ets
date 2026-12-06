import { Chevron } from '../common/Chevron';
import { ColorMetrics, LengthMetrics } from '@kit.ArkUI';
import { materialMenuContent } from '../common/MaterialMenu';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { t } from '../model/I18n';
import { Motion, Radius, Space, WORKBENCH_HEADER_HEIGHT } from '../common/Theme';
import { IconButton } from '../common/Widgets';
import { AnimatedIcon } from '../common/AnimatedIcon';
import { AnimatedIconName } from '../common/IconArtwork';

const TAB_LABEL_WIDTH: number = 150;

export class DetailTabItem {
  id: string;
  label: string;
  icon: AnimatedIconName;

  constructor(id: string, label: string, icon: AnimatedIconName) {
    this.id = id;
    this.label = label;
    this.icon = icon;
  }
}

// Desktop-parity strip above the docked detail pane: one chip per open panel,
// a menu that adds the two panel kinds, and the collapse control at the end.
@Component
export struct DetailTabs {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop tabs: DetailTabItem[] = [];
  @Prop active: string = '';
  @Prop showCollapse: boolean = true;
  @Prop compact: boolean = false;
  @Prop showMaximize: boolean = false;
  @Prop maximized: boolean = false;
  @Prop sideChatAvailable: boolean = false;
  @Prop touch: boolean = false;
  @State private hoveredTab: string = '';
  @State private stripWidth: number = 0;
  onSelect: (id: string) => void = () => {};
  onClose: (id: string) => void = () => {};
  onAddFiles: () => void = () => {};
  onAddBrowser: () => void = () => {};
  onAddSideChat: () => void = () => {};
  onCollapse: () => void = () => {};
  onMaximize: () => void = () => {};

  private useTabPicker(): boolean {
    const controlCount = 1 + (this.showMaximize ? 1 : 0) + (this.showCollapse ? 1 : 0);
    const controlWidth = this.touch ? 44 : 32;
    const fullWidth = this.tabs.length * (TAB_LABEL_WIDTH + 41) + controlWidth + controlCount * (controlWidth + 4) + 12;
    return this.compact || (this.stripWidth > 0 && this.tabs.length > 1 && this.stripWidth < fullWidth);
  }

  private tabFocus(id: string): FocusMovement {
    const index = this.tabs.findIndex(tab => tab.id === id);
    const left = this.tabs[index - 1];
    const right = this.tabs[index + 1];
    return { left: left ? 'detail-tab-' + left.id : '', right: right ? 'detail-tab-' + right.id : '' };
  }

  @Builder
  addMenu() {
    Menu() {
      MenuItem(() => materialMenuContent.bind(this)({ label: t('工作区文件'), icon: $r('sys.symbol.folder') }))
        .id('detail-add-files').onClick(() => this.onAddFiles())
      MenuItem(() => materialMenuContent.bind(this)({ label: t('应用内浏览器'), icon: $r('sys.symbol.worldclock') }))
        .id('detail-add-browser').onClick(() => this.onAddBrowser())
      if (this.sideChatAvailable) {
        MenuItem(() => materialMenuContent.bind(this)({ label: t('新建旁聊'), icon: $r('sys.symbol.text_bubble_left_2') }))
          .id('detail-add-side-chat').onClick(() => this.onAddSideChat())
      }
    }
  }

  @Builder
  chip(tab: DetailTabItem) {
    Row() {
      Button({ type: ButtonType.Normal }) {
        Row({ space: 6 }) {
          AnimatedIcon({ iconName: tab.icon, iconSize: 15, selected: this.active === tab.id,
            interacting: this.hoveredTab === tab.id,
            tint: this.active === tab.id ? this.appearance.accent : $r('app.color.text_secondary') })
          Text(tab.label).fontFamily(this.appearance.fontFamily).fontSize(13).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis }).constraintSize({ maxWidth: TAB_LABEL_WIDTH })
            .fontColor(this.active === tab.id ? $r('app.color.text_primary') : $r('app.color.text_secondary'))
        }.accessibilityLevel('no-hide-descendants')
      }.id('detail-tab-' + tab.id).height(this.touch ? 44 : 32).padding({ left: 10, right: this.active === tab.id ? 4 : 10 })
        .borderRadius(Radius.sm).backgroundColor(Color.Transparent).focusOnTouch(false).nextFocus(this.tabFocus(tab.id))
        .hoverEffect(HoverEffect.None).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
        .focusBox({ strokeWidth: LengthMetrics.vp(2), strokeColor: ColorMetrics.resourceColor(this.appearance.accent),
          margin: LengthMetrics.vp(-2) })
        .accessibilityText(tab.label).accessibilitySelected(this.active === tab.id)
        .bindTips(tab.label, { appearingTime: 550 }).onClick(() => this.onSelect(tab.id))
      if (this.active === tab.id) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark')).fontSize(16).fontColor([$r('app.color.text_secondary')])
        }.id('detail-tab-close-' + tab.id).width(this.touch ? 40 : 26).height(this.touch ? 40 : 26).padding(0).backgroundColor(Color.Transparent)
          .hoverEffect(HoverEffect.Highlight).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
          .accessibilityText(t('关闭') + ' · ' + tab.label)
          .bindTips(t('关闭') + ' · ' + tab.label, { appearingTime: 550 })
          .onClick(() => this.onClose(tab.id))
      }
    }
    .height(this.touch ? 44 : 32).padding({ right: this.active === tab.id ? 4 : 0 })
    .borderRadius(Radius.sm).backgroundColor(this.active === tab.id ? $r('app.color.surface') :
      this.hoveredTab === tab.id ? $r('app.color.surface_variant') : Color.Transparent)
    .animation({ duration: this.appearance.effectStrength > 0 ? Motion.desktop : 0, curve: Motion.standard })
    .border({ width: this.active === tab.id ? 0.5 : 0, color: $r('app.color.divider') })
    .onHover((hovered: boolean) => {
      if (hovered) { this.hoveredTab = tab.id; }
      else if (this.hoveredTab === tab.id) { this.hoveredTab = ''; }
    })
  }

  @Builder
  switchMenu() {
    Menu() {
      ForEach(this.tabs, (tab: DetailTabItem) => {
        MenuItem(() => materialMenuContent.bind(this)({ label: tab.label, selected: this.active === tab.id }))
          .id('detail-switch-' + tab.id).onClick(() => this.onSelect(tab.id))
      }, (tab: DetailTabItem) => tab.id + ':' + tab.label)
    }
  }

  @Builder
  compactBar() {
    Row({ space: 4 }) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: 8 }) {
          Text(this.tabs.find((tab: DetailTabItem) => tab.id === this.active)?.label || t('详情'))
            .fontFamily(this.appearance.fontFamily).fontSize(14).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor($r('app.color.text_primary')).layoutWeight(1)
          if (this.tabs.length > 1) {
            Chevron({ pointing: 'down', tint: $r('app.color.text_secondary') })
          }
        }.width('100%')
      }.id('detail-switch-tab').height(40).layoutWeight(1).borderRadius(Radius.sm)
        .backgroundColor(Color.Transparent).enabled(this.tabs.length > 1)
        .hoverEffect(this.tabs.length > 1 ? HoverEffect.Highlight : HoverEffect.None)
        .clickEffect(this.tabs.length > 1 && this.appearance.effectStrength > 0 ? Motion.press : null)
        .accessibilityText(t('切换侧栏页签') + ' · ' + (this.tabs.find(tab => tab.id === this.active)?.label || t('详情')))
        .bindTips(t('切换侧栏页签'), { appearingTime: 550 })
        .bindMenu(this.switchMenu, { systemMaterial: this.appearance.menu, mask: false })
      IconButton({ icon: $r('sys.symbol.xmark'), label: t('关闭') + ' · ' +
        (this.tabs.find((tab: DetailTabItem) => tab.id === this.active)?.label || t('详情')), compId: 'detail-close-active',
        diameter: this.touch ? 44 : 32, iconSize: 15, onTap: () => this.onClose(this.active) })
      this.trailingControls()
    }.width('100%').layoutWeight(1).padding({ left: Space.sm, right: Space.sm })
  }

  @Builder
  trailingControls() {
    Button({ type: ButtonType.Circle }) {
      SymbolGlyph($r('sys.symbol.plus')).fontSize(16).fontColor([$r('app.color.text_secondary')])
    }.id('detail-add-tab').width(this.touch ? 44 : 32).height(this.touch ? 44 : 32).padding(0).backgroundColor(Color.Transparent)
      .hoverEffect(HoverEffect.Highlight).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
      .accessibilityText(t('添加侧栏面板'))
      .bindTips(t('添加侧栏面板'), { appearingTime: 550 })
      .bindMenu(this.addMenu, { systemMaterial: this.appearance.menu, mask: false })
    if (this.showMaximize) {
      IconButton({ icon: this.maximized ? $r('sys.symbol.arrow_down_right_and_arrow_up_left') : $r('sys.symbol.arrow_up_left_and_arrow_down_right'),
        label: this.maximized ? t('恢复并排显示') : t('最大化侧栏'), compId: 'detail-toggle-maximized',
        diameter: this.touch ? 44 : 32, iconSize: 16, onTap: this.onMaximize })
    }
    if (this.showCollapse) { IconButton({ animatedIcon: 'panelRight', label: t('关闭侧栏'), compId: 'detail-collapse',
      diameter: this.touch ? 44 : 32, iconSize: 17, onTap: this.onCollapse }) }
  }

  @Builder
  dockedBar() {
    Row({ space: 4 }) {
      Scroll() {
        Row({ space: 4 }) {
          ForEach(this.tabs, (tab: DetailTabItem) => { this.chip(tab) },
            (tab: DetailTabItem) => tab.id + ':' + tab.label)
        }.padding({ left: Space.sm })
      }.layoutWeight(1).scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).align(Alignment.Start)
      this.trailingControls()
    }.width('100%').layoutWeight(1).padding({ right: 4 })
  }

  build() {
    Column() {
      if (this.useTabPicker()) { this.compactBar() }
      else { this.dockedBar() }
    }.width('100%').height(this.touch && this.useTabPicker() ? 44 : WORKBENCH_HEADER_HEIGHT)
      .backgroundColor($r('app.color.page_background'))
      .border({ width: { bottom: 0.5 }, color: $r('app.color.divider') })
      .onAreaChange((_old: Area, area: Area) => { this.stripWidth = Number(area.width); })
  }
}
