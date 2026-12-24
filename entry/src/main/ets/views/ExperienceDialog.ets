import { AppearanceStyle } from '../common/AppearanceStyle';
import { Btn, Font, Radius, Space } from '../common/Theme';
import { noticeBanner, GroupCard, NavRow, rowDivider, settingsGlyph, settingsSwitch } from '../common/Widgets';
import { t } from '../model/I18n';
import { ExperiencePlan, experiencePlan } from '../services/ExperiencePlan';

@CustomDialog
struct ExperienceDetails {
  controller?: CustomDialogController;
  sample: boolean = false;
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();

  @Builder
  scope(icon: Resource, title: string, text: string) {
    Row({ space: Space.md }) {
      settingsGlyph({ icon: icon, tint: this.appearance.accent })
      Column({ space: Space.xs }) {
        Text(title).fontFamily(this.appearance.fontFamily).fontSize(Font.body).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
        Text(text).fontFamily(this.appearance.fontFamily).fontSize(Font.small).lineHeight(21)
          .fontColor($r('app.color.text_secondary'))
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
    }.width('100%').alignItems(VerticalAlign.Top)
  }

  @Builder
  metric(label: string, value: string) {
    Row({ space: Space.sm }) {
      Text(label).fontFamily(this.appearance.fontFamily).fontSize(Font.small).fontColor($r('app.color.text_secondary'))
      Text(value).layoutWeight(1).textAlign(TextAlign.End).fontFamily(this.appearance.fontFamily)
        .fontSize(Font.small).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
    }.width('100%').constraintSize({ minHeight: 38 })
  }

  @Builder
  example() {
    Row({ space: Space.sm }) {
      Text(t('表格处理')).layoutWeight(1).fontFamily(this.appearance.fontFamily)
        .fontSize(Font.body).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
      Text(t('已完成 · 12.4 秒')).fontFamily(this.appearance.fontFamily).fontSize(Font.small)
        .fontWeight(FontWeight.Medium).fontColor(this.appearance.accent)
    }.width('100%').padding(Space.md).backgroundColor(this.appearance.accentTint).borderRadius(Radius.md)
    Column() {
      this.metric(t('模型 ID'), 'demo-model')
      rowDivider(0)
      this.metric(t('输入 / 输出'), '1,240 / 320 tokens')
      rowDivider(0)
      this.metric(t('工具调用'), t('读取文件 1 次'))
      rowDivider(0)
      this.metric(t('回答评价'), t('回答不错'))
      rowDivider(0)
      this.metric(t('后续操作'), t('复制 1 次'))
    }.width('100%')
  }

  build() {
    Column({ space: Space.lg }) {
      Row({ space: Space.sm }) {
        Text(this.sample ? t('统计样例') : t('统计范围')).layoutWeight(1).fontSize(Font.title)
          .fontWeight(FontWeight.Bold).fontFamily(this.appearance.fontFamily).fontColor($r('app.color.text_primary'))
        if (this.sample) {
          Text(t('虚构数据')).fontFamily(this.appearance.fontFamily).fontSize(Font.caption)
            .fontColor($r('app.color.text_secondary'))
        }
      }.width('100%')
      Scroll() {
        Column({ space: Space.lg }) {
          if (this.sample) {
            this.example()
          } else {
            this.scope($r('sys.symbol.doc_text'), t('任务与模型'),
              t('应用版本、随机轮次编号、任务类型、模型服务与 ID、Token 用量。'))
            this.scope($r('sys.symbol.clock'), t('执行过程'),
              t('完成状态、耗时、工具与技能、审批结果、重试和错误码。'))
            this.scope($r('sys.symbol.hand_thumbsup'), t('评价与操作'),
              t('回答评价，以及复制、重新生成、预览、保存等操作次数。'))
            this.scope($r('sys.symbol.lock'), t('隐私与保存'),
              t('不上传对话和文件正文、路径、工具参数与结果原文、账号或设备标识。统计由 sudotinybot.cn 长期保存，退出后停止上传。'))
          }
        }.width('100%')
      }.width('100%').constraintSize({ maxHeight: '60%' }).scrollBar(BarState.Auto)
      Button(t('关闭')).id('experience-details-close').attributeModifier(Btn.tonal)
        .width('100%').height(44).onClick(() => this.controller?.close())
    }.width('100%').padding(Space.xl)
  }
}

@Component
struct ExperienceLink {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  sample: boolean = false;
  inline: boolean = false;
  private dialog?: CustomDialogController;

  aboutToDisappear(): void { this.dialog?.close(); }

  private show(): void {
    if (this.dialog) { return; }
    this.dialog = new CustomDialogController({
      builder: ExperienceDetails({ sample: this.sample }), alignment: DialogAlignment.Center,
      systemMaterial: this.appearance.surface, onDidDisappear: () => { this.dialog = undefined; }
    });
    this.dialog.open();
  }

  build() {
    if (this.inline) {
      Button(this.sample ? t('统计样例') : t('统计范围'))
        .id(this.sample ? 'experience-invite-sample' : 'experience-invite-scope').attributeModifier(Btn.textSmall)
        .padding({ left: 4, right: 4 }).width('100%').height(40).onClick(() => this.show())
    } else {
      NavRow({ title: this.sample ? t('统计样例') : t('统计范围'),
        icon: this.sample ? $r('sys.symbol.doc_text') : $r('sys.symbol.info_circle'),
        iconTint: this.sample ? $r('app.color.model_image_ink') : $r('app.color.model_text_ink'),
        compId: this.sample ? 'experience-sample' : 'experience-scope', onTap: () => this.show() })
    }
  }
}

@CustomDialog
export struct ExperienceDialog {
  controller?: CustomDialogController;
  @State private join: boolean = true;
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @State private error: string = '';

  private choose(value: boolean): void {
    try {
      experiencePlan.decide(value);
      this.controller?.close();
    } catch (error) { this.error = t('无法保存体验计划设置：{0}', [(error as Error).message]); }
  }

  build() {
    Column({ space: Space.lg }) {
      Row({ space: Space.md }) {
        settingsGlyph({ icon: $r('sys.symbol.checkmark_shield'), tint: this.appearance.accent })
        Text(t('帮助Tinybot做的更好')).layoutWeight(1).fontFamily(this.appearance.fontFamily).fontSize(Font.title)
          .fontWeight(FontWeight.Bold).fontColor($r('app.color.text_primary'))
      }.width('100%')
      Scroll() {
        Column({ space: Space.md }) {
          Text(t('加入后会收集任务中的脱敏数据，请放心，不会收集您的隐私信息，应用开源且接受监督。你可以随时在「设置 → 数据与用量」中退出该计划。'))
            .fontFamily(this.appearance.fontFamily).fontSize(Font.small).lineHeight(22)
            .fontColor($r('app.color.text_secondary')).width('100%')
          Column() {
            settingsSwitch({ appearance: this.appearance, title: t('加入用户体验改进计划'), compId: 'experience-invite-share',
              isOn: this.join, onChange: (value: boolean) => { this.join = value; } })
          }.width('100%').backgroundColor(this.appearance.accentTint).borderRadius(Radius.md)
          Row({ space: Space.md }) {
            ExperienceLink({ inline: true }).layoutWeight(1)
            ExperienceLink({ inline: true, sample: true }).layoutWeight(1)
          }.width('100%')
          if (this.error) { noticeBanner({ appearance: this.appearance, text: this.error }) }
        }.width('100%')
      }.constraintSize({ maxHeight: '60%' })
      Row({ space: Space.md }) {
        if (this.join) {
          Button(t('暂不加入')).id('experience-cancel').attributeModifier(Btn.tonal).layoutWeight(1)
            .height(46).onClick(() => this.choose(false))
        }
        Button(this.join ? t('同意加入') : t('确认不加入')).id('experience-confirm')
          .attributeModifier(Btn.primary).layoutWeight(1).height(46).onClick(() => this.choose(this.join))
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
  private invitation?: CustomDialogController;

  private change(value: boolean): void {
    this.error = '';
    if (!value) {
      try { this.plan.decide(false); }
      catch (error) {
        this.switchRevision++;
        this.error = t('无法保存体验计划设置：{0}', [(error as Error).message]);
      }
      return;
    }
    // The settings switch reflects saved consent while the dialog holds the draft.
    this.switchRevision++;
    if (this.invitation) { return; }
    try {
      this.invitation = new CustomDialogController({
        builder: ExperienceDialog({}), alignment: DialogAlignment.Center,
        systemMaterial: this.appearance.surface, autoCancel: false,
        onDidDisappear: () => { this.invitation = undefined; }
      });
      this.invitation.open();
    } catch (error) {
      this.invitation = undefined;
      this.error = t('界面操作失败：') + (error as Error).message;
    }
  }

  build() {
    GroupCard() {
      ForEach([this.switchRevision], (revision: number) => {
        settingsSwitch({ appearance: this.appearance, title: t('加入用户体验改进计划'), icon: $r('sys.symbol.checkmark_shield'),
          iconTint: this.appearance.accent,
          compId: 'experience-plan', highlighted: this.highlighted, isOn: this.plan.enabled,
          subtitle: t('自动上传每轮使用统计和回答评价，不含对话和文件正文。'),
          onChange: (value: boolean) => this.change(value) })
      }, (revision: number) => revision.toString())
      rowDivider(58)
      ExperienceLink()
      rowDivider(58)
      ExperienceLink({ sample: true })
      if (this.error || this.plan.error) { noticeBanner({ appearance: this.appearance, text: this.error || this.plan.error }) }
    }
  }
}
