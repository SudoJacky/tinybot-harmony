import { AppearanceStyle } from '../common/AppearanceStyle';
import { IS_PC } from '../common/DeviceForm';
import { Font, Radius, Space } from '../common/Theme';
import { settingsSwitch } from '../common/Widgets';
import { t } from '../model/I18n';
import { LINUX_MIRRORS, LinuxMirror, linuxMirrorName } from '../model/LinuxMirrors';
import { LinuxRuntimeSettingsUpdate, linuxRuntime } from '../services/LinuxRuntime';

interface LinuxSetting {
  appearance: AppearanceStyle;
  locked: boolean;
  compId: string;
  onError: (message: string) => void;
}

interface NetworkOptions extends LinuxSetting { online: boolean; subtitle?: string; }
interface MirrorOptions extends LinuxSetting { selected: LinuxMirror; expanded?: boolean; }

async function saveSetting(control: LinuxSetting, update: LinuxRuntimeSettingsUpdate): Promise<void> {
  if (control.locked) { return; }
  try {
    control.onError('');
    await linuxRuntime.save(update);
  } catch (error) { control.onError((error as Error).message); }
}

@Builder
export function linuxNetworkSwitch($$: NetworkOptions) {
  settingsSwitch({ appearance: $$.appearance, title: t('允许沙盒联网'), subtitle: $$.subtitle, isOn: $$.online,
    disabled: $$.locked, compId: $$.compId,
    icon: $r('sys.symbol.worldclock'), onChange: (value: boolean) => {
      if (value !== $$.online) { saveSetting($$, { allowNetwork: value }); }
    } })
}

@Builder
function mirrorMenu(options: MirrorOptions) {
  Menu() {
    ForEach(LINUX_MIRRORS, (mirror: LinuxMirror) => {
      MenuItem({ content: linuxMirrorName(mirror) }).id('linux-mirror-' + mirror)
        .selected(options.selected === mirror).selectIcon(true)
        .onClick(() => {
          if (mirror !== options.selected) { saveSetting(options, { packageMirror: mirror }); }
        })
    }, (mirror: LinuxMirror) => mirror)
  }
}

@Builder
export function linuxMirrorPicker($$: MirrorOptions) {
  Button() {
    Row({ space: $$.expanded ? Space.md : Space.xs }) {
      if ($$.expanded) {
        SymbolGlyph($r('sys.symbol.archivebox')).fontSize(20).width(28).fontColor([$r('app.color.text_secondary')])
        Column({ space: 3 }) {
          Text(t('镜像源')).fontFamily($$.appearance.fontFamily).fontSize(Font.body).fontColor($r('app.color.text_primary'))
          Text('npm · PyPI · Alpine').fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      }
      Text(linuxMirrorName($$.selected)).fontFamily($$.appearance.fontFamily).fontSize(Font.small)
        .fontWeight(FontWeight.Medium).fontColor($$.appearance.accent).maxLines(1)
      SymbolGlyph($r('sys.symbol.chevron_down')).fontSize(11).fontColor([$$.appearance.accent])
    }
  }.id($$.compId).type(ButtonType.Normal).backgroundColor(Color.Transparent).borderRadius(Radius.sm)
    .width($$.expanded ? '100%' : undefined).constraintSize({ minHeight: $$.expanded ? 62 : IS_PC ? 36 : 44 })
    .padding({ left: $$.expanded ? Space.lg : Space.sm, right: $$.expanded ? Space.lg : Space.sm })
    .enabled(!$$.locked).accessibilityText(t('镜像源，{0}', [linuxMirrorName($$.selected)]))
    .bindTips(t('镜像源'), { appearingTime: 450 })
    .bindMenu(mirrorMenu($$), { systemMaterial: $$.appearance.menu, mask: false })
}
