import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { Btn, Font, Radius, Space } from '../common/Theme';
import { Banner, IconButton } from '../common/Widgets';
import { t } from '../model/I18n';
import { LinuxAction, actionFields, parseActionFields } from '../model/LinuxAction';
import { ToolResultError } from '../model/ToolFailure';
import { Cancellation, RunCancelledError } from '../services/Cancellation';
import { LinuxActions } from '../services/LinuxActions';
import { LinuxScript } from '../viewmodel/LinuxScript';

@Component
export struct LinuxActionPanel {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink script: LinuxScript;
  @Prop workspaceId: string = '';
  @Prop threadId: string = '';
  @Prop project: boolean = false;
  @Prop writable: boolean = false;
  @Prop create: boolean = false;
  onBack: () => void = () => {};
  @State private items: LinuxAction[] = [];
  @State private current: LinuxAction | undefined = undefined;
  @State private name: string = '';
  @State private allowPanels: boolean = false;
  @State private fields: Record<string, string> = {};
  @State private error: string = '';
  @State private result: string = '';
  @State private busy: boolean = false;
  @State private running: boolean = false;
  private visible: boolean = false;
  private cancellation?: Cancellation;
  private tools?: LinuxActions;

  aboutToAppear(): void {
    this.visible = true;
    const id = this.workspaceId;
    this.name = this.script.path.split('/').pop()?.replace(/\.(py|sh)$/i, '') || '';
    this.tools = new LinuxActions(this.getUIContext().getHostContext() as common.UIAbilityContext,
      { id: id, project: this.project, threadId: this.threadId }, () => this.visible && this.writable && this.workspaceId === id);
    if (!this.create) { this.reload(); }
  }

  aboutToDisappear(): void { this.visible = false; this.cancellation?.cancel(); }

  private async reload(): Promise<void> {
    this.busy = true;
    try { this.items = await this.tools!.list(); }
    catch (error) { this.error = (error as Error).message; }
    finally { this.busy = false; }
  }

  private select(item?: LinuxAction): void {
    this.fields = item ? actionFields(item) : {};
    this.current = item;
    this.result = '';
    this.error = '';
  }

  private async save(): Promise<void> {
    if (!this.visible || !this.writable || this.busy) { return; }
    this.busy = true;
    try {
      const saved = await this.tools!.save(this.name, this.script.job(), this.allowPanels);
      this.create = false;
      this.select(saved);
      await this.reload();
    } catch (error) { this.error = (error as Error).message; }
    finally { this.busy = false; }
  }

  private async remove(item: LinuxAction): Promise<void> {
    if (!this.visible || !this.writable || this.busy) { return; }
    this.busy = true;
    try {
      await this.tools!.remove(item.id);
      this.select();
      await this.reload();
    } catch (error) { this.error = (error as Error).message; }
    finally { this.busy = false; }
  }

  private async copy(item: LinuxAction): Promise<void> {
    try {
      await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, item.id));
      this.getUIContext().getPromptAction().showToast({ message: t('已复制') });
    } catch (error) { this.error = t('复制失败：') + (error as Error).message; }
  }

  private async run(item: LinuxAction): Promise<void> {
    if (this.running || !this.writable || !this.visible) { return; }
    this.running = true;
    this.cancellation = new Cancellation();
    this.result = '';
    this.error = '';
    try {
      const receipt = await this.tools!.run(item.id, parseActionFields(item, this.fields), this.cancellation, false);
      this.result = [receipt.stdout, receipt.stderr, receipt.truncated ? t('已省略部分内容') : ''].filter((s) => !!s).join('\n') || t('执行完成');
    } catch (error) {
      if (error instanceof RunCancelledError) { this.result = t('已停止'); }
      else { this.error = error instanceof ToolResultError ? error.output : (error as Error).message; }
    } finally { this.running = false; this.cancellation = undefined; }
  }

  @Builder
  private editor() {
    TextInput({ text: this.name, placeholder: t('工具名称') }).id('linux-action-name').maxLength(64)
      .onChange((value) => { this.name = value; })
    Row() {
      Text(t('允许本工作区的看板调用')).layoutWeight(1).fontColor($r('app.color.text_primary')).fontSize(Font.body)
      Toggle({ type: ToggleType.Switch, isOn: this.allowPanels }).id('linux-action-allow-panels')
        .onChange((value: boolean) => { this.allowPanels = value; })
    }.width('100%')
    if (this.allowPanels) {
      Text(t('看板可在前台定时运行此代码，无需逐次确认。脚本使用当前沙盒联网权限。'))
        .fontSize(Font.small).fontColor($r('app.color.text_secondary'))
    }
    if (this.script.parameters) { this.code(this.script.parameters) }
    this.code(this.script.source)
    Button(t('保存为工具')).id('linux-action-save').attributeModifier(Btn.primarySmall)
      .enabled(this.writable && !this.busy && !!this.name.trim()).onClick(() => this.save())
  }

  @Builder
  private code(text: string) {
    Text(text).fontFamily('monospace').fontSize(13).fontColor($r('app.color.text_primary')).width('100%')
      .backgroundColor($r('app.color.surface')).padding(Space.sm).borderRadius(Radius.md).copyOption(CopyOptions.LocalDevice)
  }

  @Builder
  private form(item: LinuxAction) {
    ForEach(Object.keys(item.defaults), (key: string) => {
      Row({ space: Space.sm }) {
        Text(key).fontSize(Font.small).fontColor($r('app.color.text_primary')).constraintSize({ maxWidth: '45%' })
        if (typeof item.defaults[key] === 'boolean') {
          Blank()
          Toggle({ type: ToggleType.Switch, isOn: this.fields[key] === 'true' }).id('linux-action-input-' + key)
            .onChange((value: boolean) => { this.fields[key] = String(value); })
        } else {
          TextInput({ text: this.fields[key] }).id('linux-action-input-' + key).layoutWeight(1)
            .onChange((value) => { this.fields[key] = value; })
        }
      }.width('100%').enabled(!this.running)
    }, (key: string) => item.id + key)
    Row({ space: Space.sm }) {
      if (this.running) {
        Button(t('停止')).id('linux-action-stop').attributeModifier(Btn.tonalSmall).onClick(() => this.cancellation?.cancel())
      } else {
        Button(t('运行')).id('linux-action-run').attributeModifier(Btn.primarySmall).enabled(this.writable && !this.busy)
          .onClick(() => this.run(item))
      }
      Button(t('复制工具 ID')).id('linux-action-copy').attributeModifier(Btn.textSmall).onClick(() => this.copy(item))
      Blank()
      IconButton({ icon: $r('sys.symbol.trash'), label: t('删除'), compId: 'linux-action-remove', disabled: this.running || this.busy || !this.writable,
        onTap: () => this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface,
          message: t('删除工具 {0}？使用它的看板将无法再刷新。', [item.name]),
          primaryButton: { value: t('取消'), action: () => {} }, secondaryButton: { value: t('删除'), action: () => this.remove(item) } }) })
    }.width('100%')
    if (this.result) { this.code(this.result) }
    if (item.allowPanels) {
      Text(t('已允许看板调用')).fontSize(Font.small).fontColor($r('app.color.text_secondary'))
    }
    this.code(item.source)
  }

  build() {
    Column({ space: Space.md }) {
      Row() {
        IconButton({ chevron: 'left', label: t('返回'), compId: 'linux-actions-back', disabled: this.busy,
          onTap: () => {
            if (this.current) { this.cancellation?.cancel(); this.select(); }
            else { this.onBack(); }
          } })
        Text(this.current?.name || (this.create ? t('保存为工具') : t('我的工具'))).fontSize(Font.title)
          .fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary')).layoutWeight(1)
      }.width('100%')
      if (this.error) { Banner({ text: this.error, compId: 'linux-actions-error' }) }
      if (this.create) {
        this.editor()
      } else if (this.current) {
        this.form(this.current)
      } else if (!this.items.length && !this.busy) {
        Text(t('此工作区还没有保存的工具。')).fontSize(Font.body).fontColor($r('app.color.text_secondary'))
      } else {
        ForEach(this.items, (item: LinuxAction) => {
          Button(item.name).id('linux-action-' + item.id).attributeModifier(Btn.tonalSmall)
            .enabled(!this.busy && !this.running).onClick(() => this.select(item))
        }, (item: LinuxAction) => item.id)
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding({ bottom: Space.md })
  }
}
