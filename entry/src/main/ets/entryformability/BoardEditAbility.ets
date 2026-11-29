import { Diagnostics } from '../model/Diagnostics';
import { configureNativeDiagnosticLog } from '../services/NativeDiagnosticLog';
import { UIExtensionContentSession, Want } from '@kit.AbilityKit';
import { FormEditExtensionAbility } from '@kit.FormKit';
import { LanguagePreferences } from '../services/LanguagePreferences';

export default class BoardEditAbility extends FormEditExtensionAbility {
  onForeground(): void { AppStorage.setOrCreate('tinybot.foreground', true); }
  onBackground(): void { AppStorage.setOrCreate('tinybot.foreground', false); }
  onSessionCreate(want: Want, session: UIExtensionContentSession): void {
    configureNativeDiagnosticLog();
    LanguagePreferences.initialize(this.context);
    const storage = new LocalStorage();
    if (!want.parameters?.cardId) { Diagnostics.log('error', 'widget', 'missing_form_id'); }
    storage.setOrCreate('editorFormId', String(want.parameters?.cardId ?? ''));
    storage.setOrCreate('editorContext', this.context);
    storage.setOrCreate('editorPreviewId', String(want.parameters?.previewCardId ?? ''));
    session.loadContent('pages/BoardEditor', storage);
  }
}
