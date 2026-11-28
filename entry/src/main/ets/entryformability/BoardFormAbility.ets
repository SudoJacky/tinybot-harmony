import { Want } from '@kit.AbilityKit';
import { FormExtensionAbility, formBindingData, formInfo } from '@kit.FormKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { BoardWidgetStore, formIdValid } from '../services/BoardWidgetStore';
import { LanguagePreferences } from '../services/LanguagePreferences';
import { BoardWidgetSource } from '../services/BoardWidgetSource';

export default class BoardFormAbility extends FormExtensionAbility {
  private store(): BoardWidgetStore { return new BoardWidgetStore(this.context.getApplicationContext().filesDir); }
  onAddForm(want: Want): formBindingData.FormBindingData {
    const id = String(want.parameters?.[formInfo.FormParam.IDENTITY_KEY] || '');
    const store = this.store();
    if (!formIdValid(id)) { return formBindingData.createFormBindingData({ widgetId: '' }); }
    store.create(id, want.parameters?.[formInfo.FormParam.DIMENSION_KEY] === formInfo.FormDimension.Dimension_2_4);
    const selection = store.get(id).selection;
    const result = store.bindingData(id, selection ? store.cached(id, selection.token) : undefined);
    // The native callback marshals the returned descriptor before yielding the JS event loop.
    if (result.file) { const file = result.file; setTimeout(() => fs.closeSync(file), 0); }
    return result.data;
  }
  // The only message action on this form is Refresh. The framework supplies the originating instance ID.
  onFormEvent(id: string, _message: string): void { this.refresh(id, true); }
  onUpdateForm(id: string): void { this.refresh(id, false); }
  private refresh(id: string, manual: boolean): void {
    LanguagePreferences.initialize(this.context);
    BoardWidgetSource.update(this.context, id, manual).catch((error: Error) => console.error('Board widget refresh failed: ' + error.message));
  }
  onRemoveForm(id: string): void { this.store().remove(id); }
}
