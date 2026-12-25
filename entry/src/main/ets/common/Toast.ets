import { promptAction, UIContext } from '@kit.ArkUI';
import { Diagnostics } from '../model/Diagnostics';

export function showNotice(ui: UIContext, options: promptAction.ShowToastOptions): void {
  try { ui.getPromptAction().showToast(options); }
  catch (error) { Diagnostics.log('warn', 'navigation', 'toast_failed', undefined, error as Error); }
}
