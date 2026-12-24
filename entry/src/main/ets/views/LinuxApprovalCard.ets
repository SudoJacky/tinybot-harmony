import { AppearanceStyle } from '../common/AppearanceStyle';
import { chevronGlyph } from '../common/Chevron';
import { IS_PC } from '../common/DeviceForm';
import { Btn, Font, Radius, Space } from '../common/Theme';
import { IconButton } from '../common/Widgets';
import { linuxLanguageLabel } from '../model/LinuxLanguage';
import { t } from '../model/I18n';
import { ReviewedScript, ToolApproval } from '../services/ToolApproval';
import { LinuxInk, LinuxSource } from './LinuxSource';
import { scriptLineLabel } from '../viewmodel/LinuxScript';

@Component
struct ScriptRequest {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop title: string = '';
  @Prop script: ReviewedScript;
  @Prop modal: boolean = false;
  @State private expanded: boolean = false;
  onAnswer: (accepted: boolean) => void = () => {};

  aboutToAppear(): void { this.expanded = this.modal; }

  @Builder
  private heading(full: boolean) {
    Row({ space: Space.sm }) {
      SymbolGlyph($r('sys.symbol.lock')).fontSize(16).fontColor([this.appearance.accent])
      Text(this.title).fontFamily(this.appearance.fontFamily).fontSize(full ? Font.title : Font.small)
        .id(full ? 'linux-review-title' : 'approval-title').fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary')).layoutWeight(1).maxLines(full ? 6 : 2).textOverflow({ overflow: TextOverflow.Ellipsis })
      if (full) {
        IconButton({ icon: $r('sys.symbol.xmark'), label: t('关闭'), compId: 'linux-review-dismiss',
          ghost: true, diameter: IS_PC ? 32 : 44, onTap: () => { this.expanded = false; } })
      }
    }.width('100%')
  }

  @Builder
  private buttons(full: boolean) {
    Row({ space: Space.sm }) {
      Button(t('拒绝')).id(full ? 'linux-review-deny' : 'deny-tool').attributeModifier(Btn.tonal).layoutWeight(1)
        .padding({ left: 8, right: 8 }).labelStyle({ minFontSize: 11, maxFontSize: 15, maxLines: 1 })
        .onClick(() => this.onAnswer(false))
      Button(t('允许本次')).id(full ? 'linux-review-allow' : 'approve-tool').attributeModifier(Btn.primary).height(44)
        .padding({ left: 8, right: 8 }).labelStyle({ minFontSize: 11, maxFontSize: 15, maxLines: 1 })
        .layoutWeight(1).onClick(() => this.onAnswer(true))
    }.width('100%')
  }

  @Builder
  private review() {
    Column({ space: Space.md }) {
      this.heading(true)
      Scroll() {
        Column({ space: Space.sm }) {
          Text(this.script.notice).fontSize(Font.small).fontFamily(this.appearance.fontFamily).lineHeight(21)
            .width('100%').fontColor($r('app.color.text_primary')).copyOption(CopyOptions.LocalDevice)
          if (this.script.parameters) {
            Text(this.script.parameters).id('linux-review-parameters').fontSize(13).lineHeight(20).fontFamily('monospace')
              .fontColor($r('app.color.text_primary')).width('100%').copyOption(CopyOptions.LocalDevice)
              .padding(Space.md).borderRadius(Radius.md).backgroundColor($r('app.color.surface_variant'))
          }
        }.width('100%')
      }.width('100%').constraintSize({ maxHeight: '30%' }).scrollBar(BarState.Auto)
      Column() {
        Row() {
          Text(linuxLanguageLabel(this.script.language)).fontFamily('monospace').fontSize(13).fontColor(LinuxInk.mint)
          Blank()
          Text(scriptLineLabel(this.script.source)).fontSize(12).fontColor(LinuxInk.muted)
        }.width('100%').padding(Space.md).backgroundColor(LinuxInk.bar)
        LinuxSource({ source: this.script.source, language: this.script.language }).layoutWeight(1)
      }.width('100%').layoutWeight(1).clip(true).borderRadius(Radius.lg)
      this.buttons(true)
    }.width('100%').height('100%').padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.xl })
  }

  build() {
    Column({ space: Space.sm }) {
      if (!this.modal) {
        this.heading(false)
        Text(this.script.notice).fontFamily(this.appearance.fontFamily).fontSize(Font.caption).lineHeight(18)
          .fontColor($r('app.color.text_secondary')).width('100%')
        Button() {
          Row({ space: Space.sm }) {
            Text(this.script.language === 'python' ? 'Py' : this.script.language === 'shell' ? 'sh' : linuxLanguageLabel(this.script.language)).fontFamily('monospace').fontSize(13).fontColor(LinuxInk.mint)
            Text(this.script.source.trimStart()).fontFamily('monospace').fontSize(13).lineHeight(18).fontColor(LinuxInk.text)
              .layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(t('详情')).fontSize(Font.caption).fontColor(LinuxInk.mint)
            chevronGlyph({ pointing: 'right', tint: LinuxInk.mint })
          }.width('100%')
        }.id('linux-review-open').type(ButtonType.Normal).backgroundColor(LinuxInk.bar).borderRadius(Radius.md)
          .width('100%').constraintSize({ minHeight: 44 }).padding({ left: 12, right: 12, top: 8, bottom: 8 })
          .onClick(() => { this.expanded = true; })
        this.buttons(false)
      }
    }.width('100%').padding(this.modal ? 0 : Space.md)
      .backgroundColor($r('app.color.surface')).border({ width: this.modal ? 0 : 0.5, radius: Radius.lg, color: $r('app.color.divider') })
      .bindSheet($$this.expanded, this.review(), { height: '90%', dragBar: false, showClose: false, radius: Radius.sheet,
        preferType: SheetType.BOTTOM, backgroundColor: $r('app.color.surface'),
        onDisappear: () => { if (this.modal) { this.onAnswer(false); } } })
  }
}

@Component
export struct LinuxApprovalCard {
  @ObjectLink approval: ToolApproval;
  @Prop modal: boolean = false;

  build() {
    Column() {
      ForEach([this.approval.revision], (revision: number) => {
        if (this.approval.script) {
          ScriptRequest({ title: this.approval.title, script: this.approval.script, modal: this.modal,
            onAnswer: (accepted: boolean) => this.approval.respond(accepted, revision) })
        }
      }, (revision: number) => String(revision))
    }.width('100%')
  }
}
