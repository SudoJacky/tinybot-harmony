import { UIContext } from '@kit.ArkUI';
import { t } from '../model/I18n';
import { AppearanceStyle } from './AppearanceStyle';

// The alert still owns keyboard focus during button callbacks. Resume after it leaves the window.
export function confirmEditorDiscard(ui: UIContext, appearance: AppearanceStyle,
  discard: () => void, resume: () => void): void {
  let discarded = false;
  ui.showAlertDialog({
    systemMaterial: appearance.surface, message: t('修改尚未保存，确定放弃吗？'),
    primaryButton: { value: t('继续编辑'), action: () => {} },
    secondaryButton: { value: t('放弃修改'), fontColor: $r('app.color.danger'), action: () => {
      discarded = true; discard();
    } },
    onDidDisappear: () => { if (!discarded) { resume(); } }
  });
}
