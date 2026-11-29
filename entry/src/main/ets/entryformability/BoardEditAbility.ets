import { UIExtensionContentSession, Want } from '@kit.AbilityKit';
import { FormEditExtensionAbility } from '@kit.FormKit';
import { LanguagePreferences } from '../services/LanguagePreferences';

export default class BoardEditAbility extends FormEditExtensionAbility {
  onForeground(): void { AppStorage.setOrCreate('tinybot.foreground', true); }
  onBackground(): void { AppStorage.setOrCreate('tinybot.foreground', false); }
  onSessionCreate(want: Want, session: UIExtensionContentSession): void {
    LanguagePreferences.initialize(this.context);
    const storage = new LocalStorage();
    if (!want.parameters?.cardId) { console.error('Widget editor opened without cardId. Keys: ' + Object.keys(want.parameters || {}).join(',')); }
    storage.setOrCreate('editorFormId', String(want.parameters?.cardId ?? ''));
    storage.setOrCreate('editorContext', this.context);
    storage.setOrCreate('editorPreviewId', String(want.parameters?.previewCardId ?? ''));
    session.loadContent('pages/BoardEditor', storage);
  }
}
