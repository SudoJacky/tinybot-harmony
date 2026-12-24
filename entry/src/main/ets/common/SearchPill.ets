import { UIContext } from '@kit.ArkUI';
import { KeyCode } from '@kit.InputKit';
import { AppearanceStyle } from './AppearanceStyle';
import { Motion } from './Theme';
import { IconButton } from './Widgets';
import { t } from '../model/I18n';

interface SearchPillOptions {
  appearance: AppearanceStyle;
  ui: UIContext;
  open: boolean;
  disabled?: boolean;
  diameter: number;
  expandedWidth: number;
  label: string;
  value: string;
  maxLength?: number;
  pillId: string;
  toggleId: string;
  inputId: string;
  closeId: string;
  onOpen: () => void;
  onClose: () => void;
  onChange: (value: string) => void;
  onInputVisible?: () => void;
}

@Builder
function searchLauncher(options: SearchPillOptions) {
  Stack() {
    SymbolGlyph($r('sys.symbol.magnifyingglass')).fontSize(19)
      .fontColor([$r('app.color.text_secondary')]).accessibilityLevel('no')
    if (!options.open) {
      Button({ type: ButtonType.Circle }).id(options.toggleId).width(options.diameter).height(options.diameter)
        .backgroundColor(Color.Transparent).accessibilityText(options.label).enabled(!options.disabled).onClick(options.onOpen)
    }
  }.width(options.diameter).height(options.diameter).flexShrink(0)
}

@Builder
export function searchPill($$: SearchPillOptions) {
  Flex({ direction: FlexDirection.Row, alignItems: ItemAlign.Center }) {
    searchLauncher($$)
    if ($$.open) {
      TextInput({ text: $$.value, placeholder: $$.label })
        .id($$.inputId).layoutWeight(1).height($$.diameter).padding(0)
        .fontFamily($$.appearance.fontFamily).fontSize(15).placeholderColor($r('app.color.text_tertiary'))
        .backgroundColor(Color.Transparent).enabled(!$$.disabled).accessibilityText($$.label).maxLength($$.maxLength ?? Infinity)
        .enterKeyType(EnterKeyType.Search).onSubmit(() => $$.ui.getFocusController().clearFocus())
        .onChange($$.onChange)
        .onVisibleAreaChange([0], (visible: boolean) => { if (visible) { $$.onInputVisible?.(); } })
        .onKeyEvent((event: KeyEvent) => {
          if (event.type === KeyType.Down && event.keyCode === KeyCode.KEYCODE_ESCAPE) {
            $$.onClose();
            event.stopPropagation();
          }
        })
      if ($$.value) {
        IconButton({ icon: $r('sys.symbol.xmark_circle_fill'), label: t('清空搜索'), compId: $$.inputId + '-clear',
          diameter: $$.diameter, iconSize: 17, onTap: () => { $$.onChange(''); } })
      } else {
        IconButton({ icon: $r('sys.symbol.xmark'), label: t('关闭搜索'), compId: $$.closeId,
          diameter: $$.diameter, iconSize: 15, onTap: $$.onClose })
      }
    }
  }.id($$.pillId).width($$.open ? $$.expandedWidth : $$.diameter).height($$.diameter)
    .borderRadius($$.diameter / 2).clip(true).backgroundColor($r('app.color.surface_variant'))
    .animation({ duration: $$.appearance.effectStrength > 0 ? Motion.fast : 0, curve: Motion.standard })
}
