import { Chevron } from '../common/Chevron';
import { ColorMetrics, LengthMetrics } from '@kit.ArkUI';
import { materialMenuContent } from '../common/MaterialMenu';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { t } from '../model/I18n';
import { Font, Motion, Radius, Space, Styles, WORKBENCH_HEADER_HEIGHT } from '../common/Theme';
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
  onAddConsole: () => void = () => {};
  onAddScript: () => void = () => {};
  onAddSideChat: () => void = () => {};
  onCollapse: () => void = () => {};
  onMaximize: () => void = () => {};

  private labelWidth(): number {
    if (this.touch || this.stripWidth <= 0) { return TAB_LABEL_WIDTH; }
    // Allow all labels to contract before switching to the picker. Reserve the
    // same close slot in every desktop tab, including when the pointer leaves.
    const controls = 1 + Number(this.showMaximize) + Number(this.showCollapse);
    const share = (this.stripWidth - 16 - controls * 36) / Math.max(1, this.tabs.length);
    return Math.min(TAB_LABEL_WIDTH, Math.floor(share) - 70);
  }

  private useTabPicker(): boolean {
    if (this.compact) { return true; }
    if (this.stripWidth <= 0 || this.tabs.length < 2) { return false; }
    if (!this.touch) { return this.labelWidth() < 56; }
    const controls = 1 + Number(this.showMaximize) + Number(this.showCollapse);
    return this.stripWidth < this.tabs.length * (TAB_LABEL_WIDTH + 41) + controls * 48 + 56;
  }

  private closeVisible(id: string): boolean {
    return this.active === id || (!this.touch && this.hoveredTab === id);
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
      MenuItem(() => materialMenuContent.bind(this)({ label: t('Linux 终端'), icon: $r('sys.symbol.code_square') }))
        .id('detail-add-console').onClick(() => this.onAddConsole())
      MenuItem(() => materialMenuContent.bind(this)({ label: t('Linux 脚本'), icon: $r('sys.symbol.square_and_pencil') }))
        .id('detail-add-script').onClick(() => this.onAddScript())
      if (this.sideChatAvailable) {
        MenuItem(() => materialMenuContent.bind(this)({ label: t('新建旁聊'), icon: $r('sys.symbol.text_bubble_left_2') }))
          .id('detail-add-side-chat').onClick(() => this.onAddSideChat())
      }
    }.radius(Radius.md)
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
            .textOverflow({ overflow: TextOverflow.Ellipsis }).constraintSize({ maxWidth: Math.max(30, this.labelWidth()) })
            .fontColor(this.active === tab.id ? $r('app.color.text_primary') : $r('app.color.text_secondary'))
        }.accessibilityLevel('no-hide-descendants')
      }.id('detail-tab-' + tab.id).height(this.touch ? 44 : 32).padding({ left: 10, right: !this.touch || this.active === tab.id ? 4 : 10 })
        .borderRadius(Radius.sm).backgroundColor(Color.Transparent).focusOnTouch(false).nextFocus(this.tabFocus(tab.id))
        .hoverEffect(HoverEffect.None).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
        .focusBox({ strokeWidth: LengthMetrics.vp(2), strokeColor: ColorMetrics.resourceColor(this.appearance.accent),
          margin: LengthMetrics.vp(-2) })
        .accessibilityText(tab.label).accessibilitySelected(this.active === tab.id)
        .bindTips(tab.label, { appearingTime: 550 }).onClick(() => this.onSelect(tab.id))
      if (!this.touch || this.active === tab.id) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark')).fontSize(16).fontColor([$r('app.color.text_secondary')])
        }.id('detail-tab-close-' + tab.id).width(this.touch ? 40 : 26).height(this.touch ? 40 : 26).padding(0)
          .attributeModifier(Styles.ghost).focusOnTouch(false)
          .opacity(this.closeVisible(tab.id) ? 1 : 0)
          .animation(this.appearance.effectStrength > 0 ? { duration: Motion.desktop, curve: Motion.standard } : null)
          .enabled(this.closeVisible(tab.id)).accessibilityLevel(this.closeVisible(tab.id) ? 'auto' : 'no-hide-descendants')
          .accessibilityText(t('关闭') + ' · ' + tab.label)
          .bindTips(t('关闭') + ' · ' + tab.label, { appearingTime: 550 })
          .onClick(() => this.onClose(tab.id))
      }
    }
    .height(this.touch ? 44 : 32).padding({ right: !this.touch || this.active === tab.id ? 4 : 0 })
    .borderRadius(Radius.sm).backgroundColor(this.active === tab.id ? $r('app.color.surface') :
      this.hoveredTab === tab.id ? $r('app.color.surface_variant') : Color.Transparent)
    .animation({ duration: this.appearance.effectStrength > 0 ? Motion.desktop : 0, curve: Motion.standard })
    .border({ width: 0.5, color: this.active === tab.id ? $r('app.color.divider') : Color.Transparent })
    .onHover((hovered: boolean) => {
      if (hovered) { this.hoveredTab = tab.id; }
      else if (this.hoveredTab === tab.id) { this.hoveredTab = ''; }
    })
  }

  @Builder
  switchMenu() {
    Menu() {
      ForEach(this.tabs, (tab: DetailTabItem) => {
        MenuItem({ content: tab.label }).selected(this.active === tab.id).selectIcon(true)
          .id('detail-switch-' + tab.id).onClick(() => this.onSelect(tab.id))
      }, (tab: DetailTabItem) => tab.id + ':' + tab.label)
    }.width(248).radius(Radius.md).font({ size: Font.small })
  }

  private currentLabel(): string {
    return this.tabs.find(tab => tab.id === this.active)?.label || t('详情');
  }

  @Builder
  compactBar() {
    Row({ space: 4 }) {
      if (this.tabs.length > 1) {
        Button({ type: ButtonType.Normal }) {
          Row({ space: 8 }) {
            Text(this.currentLabel()).fontFamily(this.appearance.fontFamily).fontSize(14).maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor($r('app.color.text_primary')).layoutWeight(1)
            Chevron({ subtle: true, tint: $r('app.color.text_secondary') }).scale({ x: 0.8, y: 0.8 })
          }.width('100%')
        }.id('detail-switch-tab').height(this.touch ? 44 : 36).layoutWeight(1).attributeModifier(Styles.ghost)
          .accessibilityText(t('切换侧栏页签') + ' · ' + this.currentLabel())
          .bindTips(t('切换侧栏页签'), { appearingTime: 550 })
          .bindMenu(this.switchMenu, { systemMaterial: this.appearance.menu, mask: false })
      } else {
        Row({ space: 8 }) {
          AnimatedIcon({ iconName: this.tabs[0]?.icon || 'document', iconSize: 16, tint: this.appearance.accent })
          Text(this.currentLabel()).fontFamily(this.appearance.fontFamily).fontSize(14).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor($r('app.color.text_primary')).layoutWeight(1)
        }.layoutWeight(1).padding({ left: Space.sm })
      }
      IconButton({ icon: $r('sys.symbol.xmark'), label: t('关闭') + ' · ' + this.currentLabel(),
        compId: 'detail-close-active', diameter: this.touch ? 44 : 32, iconSize: 15,
        ghost: true, onTap: () => this.onClose(this.active) })
      this.trailingControls()
    }.width('100%').layoutWeight(1).padding({ left: Space.sm, right: Space.sm })
  }

  @Builder
  trailingControls() {
    // Keep both Add and Restore under the same pointer as the pane grows to full width.
    if (this.showCollapse) {
      IconButton({ animatedIcon: 'panelRight', label: t('关闭侧栏'), compId: 'detail-collapse',
        diameter: this.touch ? 44 : 32, iconSize: 17, ghost: true, onTap: this.onCollapse })
    }
    Button({ type: ButtonType.Circle }) {
      SymbolGlyph($r('sys.symbol.plus')).fontSize(16).fontColor([$r('app.color.text_secondary')])
    }.id('detail-add-tab').width(this.touch ? 44 : 32).height(this.touch ? 44 : 32).padding(0).attributeModifier(Styles.ghost)
      .accessibilityText(t('添加侧栏面板'))
      .bindTips(t('添加侧栏面板'), { appearingTime: 550 })
      .bindMenu(this.addMenu, { systemMaterial: this.appearance.menu, mask: false })
    if (this.showMaximize) {
      IconButton({ icon: this.maximized ? $r('sys.symbol.arrow_down_right_and_arrow_up_left') : $r('sys.symbol.arrow_up_left_and_arrow_down_right'),
        label: this.maximized ? t('恢复并排显示') : t('最大化侧栏'), compId: 'detail-toggle-maximized',
        diameter: this.touch ? 44 : 32, iconSize: 16, ghost: true, onTap: this.onMaximize })
    }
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
