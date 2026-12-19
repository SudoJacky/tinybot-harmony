import { AppearanceStyle } from '../common/AppearanceStyle';
import { IS_PC } from '../common/DeviceForm';
import { Font, Radius, Space } from '../common/Theme';
import { t } from '../model/I18n';
import { DEFAULT_LINUX_MIRROR, LINUX_MIRRORS, LinuxMirror, linuxMirrorName } from '../model/LinuxMirrors';
import { linuxRuntime } from '../services/LinuxRuntime';

@Component
export struct LinuxMirrorPicker {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop selected: LinuxMirror = DEFAULT_LINUX_MIRROR;
  @Prop locked: boolean = true;
  expanded: boolean = false;
  compId: string = '';
  onError: (message: string) => void = () => {};

  private async change(value: LinuxMirror): Promise<void> {
    if (this.locked || value === this.selected) { return; }
    try {
      this.onError('');
      await linuxRuntime.save({ packageMirror: value });
    } catch (error) { this.onError((error as Error).message); }
  }

  @Builder
  private options() {
    Menu() {
      ForEach(LINUX_MIRRORS, (mirror: LinuxMirror) => {
        MenuItem({ content: linuxMirrorName(mirror) }).id('linux-mirror-' + mirror)
          .selected(this.selected === mirror).selectIcon(true).onClick(() => this.change(mirror))
      }, (mirror: LinuxMirror) => mirror)
    }
  }

  build() {
    Button() {
      Row({ space: this.expanded ? Space.md : Space.xs }) {
        if (this.expanded) {
          SymbolGlyph($r('sys.symbol.archivebox')).fontSize(20).width(28).fontColor([$r('app.color.text_secondary')])
          Column({ space: 3 }) {
            Text(t('镜像源')).fontFamily(this.appearance.fontFamily).fontSize(Font.body).fontColor($r('app.color.text_primary'))
            Text('npm · PyPI · Alpine').fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
          }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        }
        Text(linuxMirrorName(this.selected)).fontFamily(this.appearance.fontFamily).fontSize(Font.small)
          .fontWeight(FontWeight.Medium).fontColor(this.appearance.accent).maxLines(1)
        SymbolGlyph($r('sys.symbol.chevron_down')).fontSize(11).fontColor([this.appearance.accent])
      }
    }.id(this.compId).type(ButtonType.Normal).backgroundColor(Color.Transparent).borderRadius(Radius.sm)
      .width(this.expanded ? '100%' : undefined).constraintSize({ minHeight: this.expanded ? 62 : IS_PC ? 36 : 44 })
      .padding({ left: this.expanded ? Space.lg : Space.sm, right: this.expanded ? Space.lg : Space.sm })
      .enabled(!this.locked).accessibilityText(t('镜像源，{0}', [linuxMirrorName(this.selected)]))
      .bindTips(t('镜像源'), { appearingTime: 450 })
      .bindMenu(this.options, { systemMaterial: this.appearance.menu, mask: false })
  }
}
