import { AppearanceStyle } from '../common/AppearanceStyle';
import { ToolExecution } from '../model/Agent';
import { t } from '../model/I18n';
import { DisclosureStore } from '../viewmodel/DisclosureState';
import { ToolReceipt } from './ToolReceipt';

interface OrchestrationReceiptsOptions {
  appearance: AppearanceStyle;
  children: ToolExecution[];
  disclosures: DisclosureStore;
  onInspect: () => void;
}

@Builder
export function orchestrationReceipts($$: OrchestrationReceiptsOptions) {
  Column({ space: 4 }) {
    Text(t('工具调用')).fontFamily($$.appearance.fontFamily).fontSize(12).fontColor($r('app.color.text_tertiary'))
    // Child updates replace the array. Re-read the indexed snapshot while disclosure stays keyed by call ID.
    ForEach($$.children, (child: ToolExecution, index: number) => {
      ToolReceipt({ execution: $$.children[index],
        disclosure: $$.disclosures.get(child.call.id), onInspect: $$.onInspect })
    }, (child: ToolExecution, index: number) => index + ':' + child.call.id)
  }.width('100%').alignItems(HorizontalAlign.Start)
}
