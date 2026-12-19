import { common } from '@kit.AbilityKit';
import { picker } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { Btn, Font, Space } from '../common/Theme';
import { Banner, GroupCard, NavRow, RowDivider, SettingsGlyph, SwitchRow } from '../common/Widgets';
import { t } from '../model/I18n';
import { exampleReport } from '../model/ExperienceReport';
import { ExperiencePlan, experiencePlan } from '../services/ExperiencePlan';
import { writeBytes } from '../services/FileBytes';

function sharingScope(): string {
  return t('每轮结束后向 sudotinybot.cn 发送应用版本、随机轮次编号、任务类型、模型 ID、用量、工具与 Skill、耗时和错误统计。后续评价和操作会更新本轮。服务器长期保存统计，关闭后停止发送。');
}

function showScope(ui: UIContext, appearance: AppearanceStyle): void {
  const sections = [
    t('任务与模型：任务类型、输入长度、附件类型和大小区间、应用与模型配置、模型 ID、上下文和缓存用量。'),
    t('执行过程：Skill 使用、工具调用与重复次数、审批、耗时和错误码。'),
    t('回答与操作：评价、改写、重新生成、版本切换、复制、保存记忆、预览交互、打开和导出文件。'),
    t('不记录对话和文件正文、路径、工具参数与结果原文、账号或设备标识。'),
    t('本机仅在内存中保留最近 200 轮。关闭计划或进程结束时清除。'),
    t('自动上传默认关闭。开启后只发送新轮次，关闭不会删除已上传的统计。'),
    sharingScope()
  ];
  ui.showAlertDialog({ systemMaterial: appearance.surface, title: t('统计范围'), message: sections.join('\n\n'),
    confirm: { value: t('关闭'), action: () => {} } });
}

function sample(ui: UIContext, appearance: AppearanceStyle): void {
  ui.showAlertDialog({ systemMaterial: appearance.surface, title: t('统计样例（虚构数据）'),
    message: JSON.stringify(exampleReport(), null, 2), confirm: { value: t('关闭'), action: () => {} } });
}

@CustomDialog
export struct ExperienceDialog {
  controller?: CustomDialogController;
  @State private share: boolean = false;
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @State private error: string = '';

  private choose(value: boolean): void {
    try {
      experiencePlan.decide(value, value && this.share);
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

  @Builder
  privacyRow(icon: Resource, text: string) {
    Row({ space: Space.sm }) {
      SymbolGlyph(icon).fontSize(17).width(20).margin({ top: 2 }).fontColor([this.appearance.accent])
        .accessibilityLevel('no')
      Text(text).layoutWeight(1).fontFamily(this.appearance.fontFamily).fontSize(Font.small)
        .lineHeight(21).fontColor($r('app.color.text_secondary'))
    }.width('100%').alignItems(VerticalAlign.Top)
  }

  build() {
    Column({ space: Space.lg }) {
      Row({ space: Space.md }) {
        SettingsGlyph({ icon: $r('sys.symbol.checkmark_shield'), tint: this.appearance.accent })
        Text(t('用户体验改进计划')).layoutWeight(1).fontFamily(this.appearance.fontFamily).fontSize(Font.title)
          .fontWeight(FontWeight.Bold).fontColor($r('app.color.text_primary'))
      }.width('100%')
      Scroll() {
        Column({ space: Space.md }) {
          Text(t('加入后可评价回答，并在设置中导出任务、模型和工具的使用报告。'))
            .fontFamily(this.appearance.fontFamily).fontSize(Font.body).lineHeight(24)
            .fontColor($r('app.color.text_primary')).width('100%')
          this.privacyRow($r('sys.symbol.lock'), t('不记录对话和文件正文、路径、工具参数与结果原文、账号或设备标识。'))
          this.privacyRow($r('sys.symbol.clock'), t('本机仅在内存中保留最近 200 轮。关闭计划或进程结束时清除。'))
          SwitchRow({ title: t('自动上传体验统计'), compId: 'experience-invite-share', isOn: this.share,
            subtitle: sharingScope(), onChange: (value: boolean) => { this.share = value; } })
          Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
            Button(t('统计范围')).id('experience-invite-scope').attributeModifier(Btn.textSmall)
              .padding({ left: 4, right: 4 }).height(40).onClick(() => showScope(this.getUIContext(), this.appearance))
            Button(t('统计样例')).id('experience-invite-sample').attributeModifier(Btn.textSmall)
              .padding({ left: 4, right: 4 }).height(40).onClick(() => sample(this.getUIContext(), this.appearance))
            Button(t('开源代码')).id('experience-source').attributeModifier(Btn.textSmall)
              .padding({ left: 4, right: 4 }).height(40).onClick(() => this.source())
          }.width('100%')
          if (this.error) { Banner({ text: this.error }) }
        }.width('100%')
      }.constraintSize({ maxHeight: '60%' })
      Row({ space: Space.md }) {
        Button(t('暂不加入')).id('experience-cancel').attributeModifier(Btn.tonal).layoutWeight(1)
          .height(46).onClick(() => this.choose(false))
        Button(t('同意加入')).id('experience-confirm').attributeModifier(Btn.primary).layoutWeight(1)
          .height(46).onClick(() => this.choose(true))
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
    GroupCard() {
      ForEach([this.switchRevision], (revision: number) => {
        SwitchRow({ title: t('用户体验改进计划'), icon: $r('sys.symbol.checkmark_shield'), iconTint: this.appearance.accent,
          compId: 'experience-plan', highlighted: this.highlighted, isOn: this.plan.enabled,
          subtitle: t('本机仅在内存中保留最近 200 轮。关闭计划或进程结束时清除。'),
          onChange: (value: boolean) => {
            try { this.plan.decide(value); this.error = ''; }
            catch (error) { this.switchRevision++; this.error = t('无法保存体验计划设置：{0}', [(error as Error).message]); }
          } })
      }, (revision: number) => revision.toString())
      if (this.plan.enabled) {
        RowDivider({ inset: 58 })
        ForEach([this.switchRevision], (revision: number) => {
          SwitchRow({ title: t('自动上传体验统计'), compId: 'experience-share', isOn: this.plan.sharing,
            subtitle: sharingScope(), onChange: (value: boolean) => {
              try { this.plan.decide(true, value); this.error = ''; }
              catch (error) { this.switchRevision++; this.error = t('无法保存体验计划设置：{0}', [(error as Error).message]); }
            } })
        }, (revision: number) => revision.toString())
      }
      RowDivider({ inset: 58 })
      NavRow({ title: t('统计范围'), icon: $r('sys.symbol.info_circle'), iconTint: $r('app.color.model_text_ink'),
        compId: 'experience-scope', onTap: () => showScope(this.getUIContext(), this.appearance) })
      RowDivider({ inset: 58 })
      NavRow({ title: t('查看统计样例'), icon: $r('sys.symbol.doc_text'), iconTint: $r('app.color.model_image_ink'),
        compId: 'experience-sample', onTap: () => sample(this.getUIContext(), this.appearance) })
      if (this.plan.enabled) {
        RowDivider({ inset: 58 })
        NavRow({ title: t('导出体验报告'), icon: $r('sys.symbol.square_and_arrow_down'), iconTint: this.appearance.accent,
          compId: 'experience-export', onTap: () => this.exportReport() })
      }
      if (this.error || this.plan.error) { Banner({ text: this.error || this.plan.error }) }
      if (this.plan.uploadError) { Banner({ text: this.plan.uploadError }) }
    }
  }
}
