import { Want } from '@kit.AbilityKit';
import { FormExtensionAbility, formBindingData, formInfo, formProvider } from '@kit.FormKit';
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
    const params = want.parameters;
    const dimension = params?.[formInfo.FormParam.DIMENSION_KEY];
    store.create(id, dimension === formInfo.FormDimension.Dimension_4_4 ? '4*4' :
      dimension === formInfo.FormDimension.Dimension_2_4 ? '2*4' : '2*2',
      Number(params?.[formInfo.FormParam.WIDTH_KEY]), Number(params?.[formInfo.FormParam.HEIGHT_KEY]), params?.[formInfo.FormParam.NAME_KEY] === 'tiny_board_choices');
    const selection = store.get(id).selection;
    const cached = selection ? store.cached(id, selection.token) : undefined;
    const result = store.bindingData(id, cached);
    if (cached?.imageName && !cached.stamp?.endsWith('|desktop-actions-v2')) { setTimeout(() => this.refresh(id, false), 0); }
    // The native callback marshals the returned descriptor before yielding the JS event loop.
    if (result.file) { const file = result.file; setTimeout(() => fs.closeSync(file), 0); }
    return result.data;
  }
  onFormEvent(id: string, message: string): void {
    let action: Record<string, string>;
    try { action = JSON.parse(message) as Record<string, string>; }
    catch (error) { console.error('Invalid board widget action: ' + (error as Error).message); return; }
    try {
      if (action.message === 'chooseButton') {
        LanguagePreferences.initialize(this.context);
        BoardWidgetSource.choose(this.context, id, action.frame, action.button)
          .catch((error: Error) => console.error('Board choice failed: ' + error.message));
      } else if (action.message === 'editWidget') {
        formProvider.openFormEditAbility('ability://BoardEditAbility', id);
      } else if (action.message === 'refresh') { this.refresh(id, true); }
    } catch (error) { console.error('Board widget ' + action?.message + ' failed for ' + id + ': ' + (error as Error).message); }
  }
  onUpdateForm(id: string): void { this.refresh(id, false); }
  private refresh(id: string, manual: boolean): void {
    LanguagePreferences.initialize(this.context);
    BoardWidgetSource.update(this.context, id, manual).catch((error: Error) => console.error('Board widget refresh failed: ' + error.message));
  }
  onRemoveForm(id: string): void { this.store().remove(id); }
}
