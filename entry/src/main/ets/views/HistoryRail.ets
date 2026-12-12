import { t } from '../model/I18n';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { Motion } from '../common/Theme';
import { AnimatedIcon } from '../common/AnimatedIcon';
import { AnimatedIconName } from '../common/IconArtwork';

@Component
struct RailButton {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  icon: AnimatedIconName = 'plus';
  @Prop label: string = '';
  @Prop disabled: boolean = false;
  @Prop selected: boolean = false;
  shortcut: string = '';
  @State private hovered: boolean = false;
  @State private pressed: boolean = false;
  compId: string = '';
  onTap: () => void = () => {};

  build() {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      AnimatedIcon({ iconName: this.icon, iconSize: 20,
        interacting: !this.disabled && (this.hovered || this.pressed),
        tint: this.selected || this.hovered ? this.appearance.accent : $r('app.color.text_secondary') })
    }
    .id(this.compId).width(36).height(36).borderRadius(12).padding(0)
    .responseRegion({ x: -4, y: -4, width: 44, height: 44 })
    .backgroundColor(this.selected ? $r('app.color.selection') : Color.Transparent)
    .animation(this.appearance.effectStrength > 0 ? { duration: Motion.desktop, curve: Motion.standard } : null)
    .hoverEffect(this.disabled ? HoverEffect.None : HoverEffect.Highlight)
    .clickEffect(this.disabled || this.appearance.effectStrength === 0 ? null : Motion.press).enabled(!this.disabled)
    .onHover((hovered: boolean) => { this.hovered = hovered; })
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) { this.pressed = true; }
      else if (event.type === TouchType.Up || event.type === TouchType.Cancel) { this.pressed = false; }
    })
    .accessibilityText(this.label).accessibilitySelected(this.selected)
    .bindTips(this.shortcut ? this.label + ' · ' + this.shortcut : this.label, { appearingTime: 450 })
    .onClick(() => this.onTap())
  }
}

@Component
export struct HistoryRail {
  @Prop active: boolean = true;
  @Prop desktop: boolean = false;
  @Prop canOpenFiles: boolean = true;
  @Prop filesSelected: boolean = false;
  @Prop section: string = '';
  onFiles: () => void = () => {};
  onMemory: () => void = () => {};
  onNewChat: () => void = () => {};
  onSearch: () => void = () => {};
  onSettings: () => void = () => {};

  build() {
    Stack() {
      Column().width('100%').height('100%').backgroundColor($r('app.color.page_background'))
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
        .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
      Column() {
        Column({ space: 12 }) {
          RailButton({ icon: 'newChat', label: t('新建对话'),
            shortcut: this.desktop ? 'Ctrl+N' : '', compId: 'workbench-rail-new-chat', disabled: !this.active, onTap: this.onNewChat })
          RailButton({ icon: 'search', label: t('搜索对话'),
            compId: 'workbench-rail-search', disabled: !this.active, onTap: this.onSearch })
          if (this.desktop) {
            Divider().width(22).strokeWidth(1).color($r('app.color.divider'))
            RailButton({ icon: 'folder', label: t('工作区文件'), shortcut: 'Ctrl+Shift+F',
              compId: 'workbench-rail-files', selected: this.filesSelected,
              disabled: !this.active || !this.canOpenFiles, onTap: this.onFiles })
            RailButton({ icon: 'tools', label: t('记忆与工具'), compId: 'workbench-rail-memory',
              selected: this.section === 'productivity', disabled: !this.active, onTap: this.onMemory })
          }
        }.width('100%').alignItems(HorizontalAlign.Center)
        Blank().layoutWeight(1)
        RailButton({ icon: 'settings', label: t('设置'), compId: 'workbench-rail-settings',
          selected: this.section === 'settings', shortcut: this.desktop ? 'Ctrl+,' : '',
          disabled: !this.active, onTap: this.onSettings })
      }.width('100%').height('100%').padding({ left: 10, right: 10, top: 12, bottom: 12 })
    }.width('100%').height('100%')
    .border({ width: { right: 0.5 }, color: $r('app.color.divider') })
  }
}
