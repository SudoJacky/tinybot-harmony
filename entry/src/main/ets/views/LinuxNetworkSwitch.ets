import { SwitchRow } from '../common/Widgets';
import { t } from '../model/I18n';
import { linuxRuntime } from '../services/LinuxRuntime';

@Component
export struct LinuxNetworkSwitch {
  @Prop online: boolean = false;
  @Prop subtitle: string = '';
  @Prop locked: boolean = true;
  @Prop compId: string = '';
  onError: (reason: string) => void = () => {};

  private async change(value: boolean): Promise<void> {
    if (this.locked || value === this.online) { return; }
    try {
      this.onError('');
      await linuxRuntime.save({ allowNetwork: value });
    } catch (error) { this.onError((error as Error).message); }
  }

  build() {
    SwitchRow({ title: t('允许沙盒联网'), subtitle: this.subtitle, isOn: this.online, disabled: this.locked, compId: this.compId,
      icon: $r('sys.symbol.worldclock'), onChange: (value: boolean) => this.change(value) })
  }
}
