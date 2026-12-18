import { common } from '@kit.AbilityKit';
import { picker } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { Btn, Font, Space } from '../common/Theme';
import { Banner, NavRow, RowDivider, SwitchRow } from '../common/Widgets';
import { t } from '../model/I18n';
import { exampleReport } from '../model/ExperienceReport';
import { ExperiencePlan, experiencePlan } from '../services/ExperiencePlan';
import { writeBytes } from '../services/FileBytes';

function sample(ui: UIContext, appearance: AppearanceStyle): void {
  ui.showAlertDialog({ systemMaterial: appearance.surface, title: t('统计样例（虚构数据）'),
    message: JSON.stringify(exampleReport(), null, 2), confirm: { value: t('关闭'), action: () => {} } });
}

@CustomDialog
export struct ExperienceDialog {
  controller?: CustomDialogController;
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @State private join: boolean = false;
  @State private error: string = '';

  private choose(value: boolean): void {
    try {
      experiencePlan.decide(value);
      this.controller?.close();
    } catch (error) { this.error = t('无法保存体验计划设置：{0}', [(error as Error).message]); }
  }

  private async source(): Promise<void> {
    try {
      await (this.getUIContext().getHostContext() as common.UIAbilityContext).startAbility({
        action: 'ohos.want.action.viewData', uri: 'https://github.com/SudoJacky/tinybot-harmony'
      });
    } catch (error) { this.error = t('无法打开系统浏览器。') + (error as Error).message; }
  }

  build() {
    Column({ space: Space.md }) {
      Text(t('帮助 Tinybot 做得更好')).fontFamily(this.appearance.fontFamily).fontSize(Font.title)
        .fontWeight(FontWeight.Bold).fontColor($r('app.color.text_primary')).width('100%')
      Scroll() {
        Column({ space: Space.sm }) {
          Text(t('经你同意，Tinybot 会在内存中统计任务类型、输入长度、附件类型和大小区间、应用与模型配置、模型 ID、上下文和缓存用量、Skill 使用、工具调用与重复情况、审批、耗时和错误码。'))
            .fontFamily(this.appearance.fontFamily).fontSize(Font.body).fontColor($r('app.color.text_secondary')).width('100%')
          Text(t('也会统计评价、改写、重新生成、切换版本、复制、保存记忆、预览交互及文件打开和导出。统计不含对话或文件正文、路径、工具参数与结果原文、账号或设备标识。'))
            .fontFamily(this.appearance.fontFamily).fontSize(Font.body).fontColor($r('app.color.text_secondary')).width('100%')
          Text(t('不上传数据。只在本次运行中保留最近 200 轮，关闭计划或进程结束即清除。可在设置中手动导出。')).fontSize(Font.caption).fontColor($r('app.color.text_secondary')).width('100%')
          Flex({ wrap: FlexWrap.Wrap }) {
            Button(t('查看统计样例')).attributeModifier(Btn.textSmall).onClick(() => sample(this.getUIContext(), this.appearance))
            Button(t('查看开源代码')).attributeModifier(Btn.textSmall).onClick(() => this.source())
          }.width('100%')
          SwitchRow({ title: t('加入用户体验改进计划'), compId: 'experience-join', isOn: this.join,
            onChange: (value: boolean) => { this.join = value; } })
          if (this.error) { Banner({ text: this.error }) }
        }.width('100%')
      }.constraintSize({ maxHeight: '65%' })
      Row({ space: Space.md }) {
        Button(t('取消')).id('experience-cancel').attributeModifier(Btn.tonal).layoutWeight(1).onClick(() => this.choose(false))
        Button(t('确定')).id('experience-confirm').attributeModifier(Btn.primary).layoutWeight(1).onClick(() => this.choose(this.join))
      }.width('100%')
    }.width('100%').padding(Space.xl)
  }
}

@Component
export struct ExperienceSettings {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @State private plan: ExperiencePlan = experiencePlan;
  @State private error: string = '';
  @State private switchRevision: number = 0;
  @Prop highlighted: boolean = false;

  private async exportReport(): Promise<void> {
    this.error = '';
    try {
      const host = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const uris = await new picker.DocumentViewPicker(host).save({ newFileNames: ['Tinybot-experience.json'] });
      if (!uris.length || !this.plan.enabled) { return; }
      await writeBytes(uris[0], new util.TextEncoder().encodeInto(this.plan.exportText()).buffer as ArrayBuffer);
      this.getUIContext().getPromptAction().showToast({ message: t('体验报告已导出'), systemMaterial: this.appearance.surface });
    } catch (error) { this.error = t('导出体验报告失败：{0}', [(error as Error).message]); }
  }

  build() {
    Column() {
      ForEach([this.switchRevision], (revision: number) => {
        SwitchRow({ title: t('用户体验改进计划'), icon: $r('sys.symbol.star'), iconTint: this.appearance.accent,
          compId: 'experience-plan', highlighted: this.highlighted, isOn: this.plan.enabled,
          subtitle: t('仅在内存中统计最近 200 轮的任务特征、配置与模型 ID、用量、工具与 Skill、审批、错误、耗时、评价和后续操作。不上传，关闭或进程结束即清除。'),
          onChange: (value: boolean) => {
            try { this.plan.decide(value); this.error = ''; }
            catch (error) { this.switchRevision++; this.error = t('无法保存体验计划设置：{0}', [(error as Error).message]); }
          } })
      }, (revision: number) => revision.toString())
      RowDivider({ inset: 58 })
      NavRow({ title: t('查看统计样例'), icon: $r('sys.symbol.doc_text'), iconTint: this.appearance.accent,
        compId: 'experience-sample', onTap: () => sample(this.getUIContext(), this.appearance) })
      if (this.plan.enabled) {
        RowDivider({ inset: 58 })
        NavRow({ title: t('导出体验报告'), icon: $r('sys.symbol.square_and_arrow_down'), iconTint: this.appearance.accent,
          compId: 'experience-export', onTap: () => this.exportReport() })
      }
      if (this.error || this.plan.error) { Banner({ text: this.error || this.plan.error }) }
    }.width('100%')
  }
}
