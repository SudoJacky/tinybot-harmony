import { showNotice } from '../common/Toast';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { common } from '@kit.AbilityKit';
import { chevronGlyph } from '../common/Chevron';
import { skillFileSummary } from '../model/SkillReading';
import { PageStyles } from '../common/PageStyles';
import { Btn, Font, Radius, Space } from '../common/Theme';
import { noticeBanner, BottomBar, emptyState, GroupCard, iconBadge, statusTag } from '../common/Widgets';
import { AdaptiveUi } from '../model/AdaptiveUi';
import { t } from '../model/I18n';
import { HubIdentity, SkillData, hubLink } from '../model/Skills';
import { SkillQuery } from '../model/SkillCompletion';
import { HubEntry, HubPreview, HubReview, hubCount, hubSize, hubInstalled, hubInstallName, hubNewer,
  hubRequirements } from '../model/SkillHub';
import { Cancellation } from '../services/Cancellation';
import { ChatViewModel } from '../viewmodel/ChatViewModel';
import { SkillSynopsis } from './SkillResultText';
import { skillIcon } from './SkillIcon';

import { SkillFileList, SkillFilePage, skillFileRow, marketFiles, installedFiles } from './SkillFiles';

export interface SkillMarketTarget { item: HubIdentity; listing?: HubEntry; query?: SkillQuery; }

@Component
export struct SkillMarketDetail {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink app: ChatViewModel;
  @Prop target: SkillMarketTarget;
  onFile: (page: SkillFilePage) => void = () => {};
  onFiles: (list: SkillFileList) => void = () => {};
  onUse: () => void = () => {};
  @State private info?: HubEntry = undefined;
  @State private preview?: HubPreview = undefined;
  @State private review?: HubReview = undefined;
  @State private reviewError: string = '';
  @State private error: string = '';
  @State private installError: string = '';
  @State private progress: number = 0;
  @State private currentFile: string = '';
  @State private saving: boolean = false;
  @State private wide: boolean = false;
  private loadSignal: Cancellation = new Cancellation();
  private downloadSignal?: Cancellation;

  aboutToAppear(): void { this.load(); }
  aboutToDisappear(): void { this.loadSignal.cancel(); this.downloadSignal?.cancel(); }

  private async load(): Promise<void> {
    this.loadSignal.cancel();
    const signal = new Cancellation();
    this.loadSignal = signal;
    this.info = undefined;
    this.error = ''; this.installError = ''; this.reviewError = ''; this.preview = undefined; this.review = undefined;
    try {
      const info = await this.app.skillHub.detail(this.target.item, signal);
      signal.check();
      this.info = info;
      this.loadReview(info, signal);
      const preview = await this.app.skillHub.preview(info, signal);
      signal.check();
      preview.files.sort((a, b) => a.path === 'SKILL.md' ? -1 : b.path === 'SKILL.md' ? 1 : a.path.localeCompare(b.path));
      this.preview = preview;
    } catch (error) { if (!signal.cancelled) { this.error = (error as Error).message; } }
  }

  private async loadReview(item: HubEntry, signal: Cancellation): Promise<void> {
    this.reviewError = '';
    try {
      const review = await this.app.skillHub.review(item, signal);
      if (!signal.cancelled) { this.review = review; }
    } catch (error) { if (!signal.cancelled) { this.reviewError = (error as Error).message; } }
  }

  private local(): SkillData | undefined { return hubInstalled(this.app.extensions.skills, this.target.item); }
  private update(): boolean {
    const current = this.local()?.source?.hub;
    return !!current && !!this.info && hubNewer(this.info.version, current.version);
  }

  private problem(): string {
    return this.preview?.problem || '';
  }

  private localName(): string {
    if (!this.preview) { return ''; }
    if (this.local() && !this.update()) { return this.local()!.name; }
    return hubInstallName(this.app.extensions.skills, this.preview);
  }

  private chooseInstall(): void {
    const current = this.local();
    if (!current) { this.install(); return; }
    if (!this.update()) { return; }
    this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface,
      title: t('更新到 v{0}？', [this.info!.version]),
      message: current.source?.modified ? t('你编辑过此技能。更新会替换本地正文和参考文件，无法撤销。') :
        t('更新会替换此技能的正文和参考文件，保留启用状态。'),
      primaryButton: { value: t('取消'), action: () => {} },
      secondaryButton: { value: current.source?.modified ? t('覆盖并更新') : t('更新'),
        fontColor: current.source?.modified ? $r('app.color.danger') : this.appearance.accent,
        action: () => this.install(current) } });
  }

  private async install(previous?: SkillData): Promise<void> {
    if (!this.preview || this.problem() || this.downloadSignal || this.loadSignal.cancelled) { return; }
    const signal = new Cancellation();
    this.downloadSignal = signal;
    this.installError = ''; this.progress = 1; this.currentFile = '';
    try {
      const skill = await this.app.skillHub.download(this.preview, signal, (done: number, path: string) => {
        this.progress = done; this.currentFile = path;
      }, this.localName());
      if (signal.cancelled) {
        if (skill.source?.archive) { await this.app.skillHub.packages.remove(skill.source.archive); }
        return;
      }
      this.saving = true;
      if (!await this.app.installHubSkill(skill, previous)) {
        throw new Error(this.app.saveError || this.app.error || t('设置未保存，请稍后重试。'));
      }
      if (!signal.cancelled) {
        showNotice(this.getUIContext(), { systemMaterial: this.appearance.surface,
          message: previous ? t('技能已更新') : t('技能已安装') });
      }
    } catch (error) {
      if (!signal.cancelled) { this.installError = (error as Error).message; }
    } finally {
      this.downloadSignal = undefined; this.progress = 0; this.saving = false;
    }
  }

  private async openPublisher(): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      await context.startAbility({ action: 'ohos.want.action.viewData', uri: hubLink(this.info || this.target.item) });
    } catch (error) { this.installError = (error as Error).message; }
  }

  private fileList(preview: HubPreview): SkillFileList {
    const local = this.local();
    if (local?.source?.hub?.version === preview.entry.version && !local.source.modified) {
      return installedFiles(local);
    }
    return marketFiles(preview);
  }

  private item(): HubEntry { return this.info || this.target.listing!; }

  private publisher(): string {
    const item = this.item();
    const handle = '@' + (item.namespace || item.owner);
    return !item.author || item.author === item.owner || item.author === item.namespace ? handle : item.author + '  ·  ' + handle;
  }

  private metric(index: number): string {
    const item = this.item();
    if (index === 0) { return hubCount(item.downloads); }
    return index === 1 ? hubCount(item.stars) : item.version;
  }

  @Builder
  stat(index: number, label: string) {
    Column({ space: 3 }) {
      Text(this.metric(index)).fontFamily(this.appearance.fontFamily).fontSize(17).fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(label).fontFamily(this.appearance.fontFamily).fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
    }.layoutWeight(1).accessibilityGroup(true).accessibilityText(label + ' ' + this.metric(index))
  }

  @Builder
  overview() {
    Column({ space: Space.md }) {
      Row({ space: Space.md }) {
        skillIcon({ appearance: this.appearance, plain: true, category: this.item().category, diameter: 52 })
        Column({ space: 4 }) {
          Text(this.item().title).fontFamily(this.appearance.fontFamily).fontSize(19).fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary')).copyOption(CopyOptions.LocalDevice)
          Text(this.publisher()).fontFamily(this.appearance.fontFamily).fontSize(13)
            .fontColor($r('app.color.text_secondary')).copyOption(CopyOptions.LocalDevice)
          if (this.preview?.name) {
            Text('/skill:' + this.localName()).id('hub-command').fontFamily('monospace').fontSize(12)
              .fontColor(this.appearance.accent).copyOption(CopyOptions.LocalDevice)
          } else if (!this.preview && !this.error && !this.item().paid) {
            Row().width(124).height(14).borderRadius(6).backgroundColor($r('app.color.surface_variant'))
              .accessibilityLevel('no')
          }
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      }.width('100%')
      Row() {
        this.stat(0, t('下载'))
        Divider().vertical(true).height(26).color($r('app.color.divider'))
        this.stat(1, t('收藏'))
        Divider().vertical(true).height(26).color($r('app.color.divider'))
        this.stat(2, t('版本'))
      }.width('100%').padding({ top: 10, bottom: 10 }).borderRadius(Radius.md).backgroundColor($r('app.color.page_background'))
      if (this.item().summary) {
        SkillSynopsis({ content: this.item().summary, wide: this.wide }).id('hub-introduction')
      }
      if (this.preview) {
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(hubRequirements(this.preview.entry, this.preview.files), (label: string) => {
            statusTag({ appearance: this.appearance, text: label, strong: !this.preview!.entry.paid,
              margin: { right: Space.sm, bottom: 4 } })
          }, (label: string) => label)
          if (this.local()?.source?.modified) { statusTag({ appearance: this.appearance, text: t('本地已修改') }) }
        }.width('100%')
      } else if (!this.error) {
        Row({ space: Space.sm }) {
          Row().width(88).height(20).borderRadius(10).backgroundColor($r('app.color.surface_variant'))
          Row().width(66).height(20).borderRadius(10).backgroundColor($r('app.color.surface_variant'))
        }.width('100%').height(24).accessibilityLevel('no-hide-descendants')
      }
    }.width('100%').padding(Space.lg).borderRadius(Radius.lg).backgroundColor($r('app.color.surface'))
    if (this.problem() && !this.preview!.entry.paid) {
      noticeBanner({ appearance: this.appearance, text: this.problem(), compId: 'hub-incompatible', danger: false,
        margin: { top: Space.md } })
    }
    if (this.preview?.name && !this.local() && this.localName() !== this.preview.name) {
      noticeBanner({ appearance: this.appearance, text: t('已有同名技能，将使用 /skill:{0}，原技能保留。', [this.localName()]),
        danger: false, margin: { top: Space.md } })
    }
  }

  private visibleFiles(): SkillFilePage[] {
    const entries = this.fileList(this.preview!).entries;
    return entries.length <= 3 ? entries : entries.slice(0, this.wide ? 3 : 1);
  }

  @Builder
  files() {
    Row({ space: Space.sm }) {
      Text(t('技能文件 · {0}', [this.preview!.files.length])).fontSize(14).fontWeight(FontWeight.Medium)
        .fontFamily(this.appearance.fontFamily).fontColor($r('app.color.text_primary')).layoutWeight(1)
      Text(hubSize(this.preview!.files.reduce((sum, file) => sum + file.size, 0)))
        .fontSize(13).fontColor($r('app.color.text_secondary'))
    }.width('100%').padding({ left: 4, right: 4, top: this.wide ? 0 : Space.lg, bottom: Space.sm })
    GroupCard() {
      ForEach(this.visibleFiles(), (page: SkillFilePage, index: number) => {
        if (index > 0) { Divider().color($r('app.color.divider')).strokeWidth(0.5).margin({ left: 60 }) }
        skillFileRow({ appearance: this.appearance, page: page, index: index, onFile: this.onFile,
          instruction: page.file.path === 'SKILL.md', disabled: !!this.progress })
      }, (page: SkillFilePage) => (page.archive || (page.item ? 'market' : 'local')) + ':' + page.file.path + page.file.sha256)
      if (this.preview!.files.length > 3) {
        Divider().color($r('app.color.divider')).strokeWidth(0.5).margin({ left: 60 })
        Row({ space: Space.md }) {
          iconBadge({ appearance: this.appearance, icon: $r('sys.symbol.folder'), diameter: 34, tint: $r('app.color.model_text_ink'),
            fill: $r('app.color.model_text_fill') })
          Column({ space: 3 }) {
            Text(t('查看全部 {0} 个文件', [this.preview!.files.length])).fontFamily(this.appearance.fontFamily)
              .fontSize(Font.small).fontColor($r('app.color.text_primary'))
            Text(skillFileSummary(this.preview!.files)).fontFamily(this.appearance.fontFamily).fontSize(Font.caption)
              .fontColor($r('app.color.text_secondary')).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          chevronGlyph({ pointing: 'right', subtle: true })
        }.id('hub-all-files').width('100%').padding({ left: Space.lg, right: Space.md, top: 10, bottom: 10 })
          .hoverEffect(HoverEffect.Highlight).accessibilityGroup(true).enabled(!this.progress)
          .onClick(() => this.onFiles(this.fileList(this.preview!)))
      }
    }
  }

  @Builder
  evaluation() {
    GroupCard({ title: t('SkillHub 评测') }) {
      if (this.reviewError) {
        noticeBanner({ appearance: this.appearance, text: this.reviewError, actionLabel: t('重试'),
          onAction: () => this.loadReview(this.info!, this.loadSignal) })
      } else if (this.review) {
        Column({ space: Space.sm }) {
          Row({ space: Space.sm }) {
            SymbolGlyph($r('sys.symbol.doc_text')).fontSize(18).fontColor([$r('app.color.text_primary')]).accessibilityLevel('no')
            Text(this.review.scan || t('暂无安全扫描结果')).fontFamily(this.appearance.fontFamily)
              .fontSize(14).fontWeight(FontWeight.Medium).lineHeight(21).fontColor($r('app.color.text_primary')).layoutWeight(1)
              .copyOption(CopyOptions.LocalDevice)
          }.width('100%')
          if (this.review.summary && this.review.summary !== this.review.scan) {
            SkillSynopsis({ content: this.review.summary, small: true, wide: this.wide }).id('hub-review-more')
          }
        }.width('100%').padding({ left: Space.lg, right: Space.lg, bottom: Space.lg })
      } else {
        LoadingProgress().width(24).height(24).color(this.appearance.accent).margin({ bottom: Space.lg })
      }
    }
  }

  @Builder
  packageInfo() {
    if (this.preview && this.preview.files.length > 0) {
      this.files()
    } else if (!this.preview && !this.error) {
      Column({ space: Space.sm }) {
        Row().width('35%').height(14).borderRadius(6).backgroundColor($r('app.color.surface_variant'))
        Column() {
          ForEach([0, 1], (index: number) => {
            Row({ space: Space.md }) {
              Row().width(34).height(34).borderRadius(Radius.sm).backgroundColor($r('app.color.surface_variant'))
              Column({ space: 5 }) {
                Row().width(index ? '58%' : '36%').height(13).borderRadius(6).backgroundColor($r('app.color.surface_variant'))
                Row().width(index ? '68%' : '26%').height(10).borderRadius(5).backgroundColor($r('app.color.surface_variant'))
              }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            }.width('100%').height(54)
          }, (index: number) => index.toString())
        }.width('100%').padding({ left: Space.lg, right: Space.lg })
          .borderRadius(Radius.lg).backgroundColor($r('app.color.surface'))
      }.alignItems(HorizontalAlign.Start).padding({ top: this.wide ? 0 : Space.lg }).width('100%')
        .accessibilityLevel('no-hide-descendants')
    }
    if (this.info) {
      Column({ space: Space.md }) {
        if (this.update()) {
          GroupCard({ title: t('版本更新') }) {
            Column({ space: Space.sm }) {
              Text('v' + this.local()!.source!.hub!.version + '   →   v' + this.info!.version)
                .fontSize(Font.small).fontWeight(FontWeight.Medium).fontColor(this.appearance.accent)
              if (this.info!.changelog) {
                Text(this.info!.changelog).fontFamily(this.appearance.fontFamily).fontSize(13).lineHeight(20)
                  .fontColor($r('app.color.text_secondary')).copyOption(CopyOptions.LocalDevice)
              }
            }.alignItems(HorizontalAlign.Start).width('100%').padding({ left: Space.lg, right: Space.lg, bottom: Space.lg })
          }
        }
        this.evaluation()
      }.width('100%').margin({ top: Space.md })
    }
    if (this.info && this.preview && !this.problem()) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: 5 }) {
          Text(t('在 SkillHub 查看')).fontSize(13).fontColor($r('app.color.text_secondary'))
          SymbolGlyph($r('sys.symbol.arrow_up_right')).fontSize(13).fontColor([$r('app.color.text_secondary')])
        }
      }.height(44).backgroundColor(Color.Transparent).margin({ top: Space.sm }).onClick(() => this.openPublisher())
    }
  }

  @Builder
  actions() {
    BottomBar() {
      Column({ space: Space.sm }) {
        if (this.installError) { noticeBanner({ appearance: this.appearance, text: this.installError, compId: 'hub-install-error' }) }
        if (this.error) {
          noticeBanner({ appearance: this.appearance, text: this.error, actionLabel: t('重试'), onAction: () => this.load() })
        } else if (!this.preview) {
          Row({ space: Space.sm }) {
            LoadingProgress().width(20).height(20).color(this.appearance.accent)
            Text(this.info ? t('正在读取技能文件…') : t('正在获取技能详情…'))
              .fontFamily(this.appearance.fontFamily).fontSize(Font.small).fontColor($r('app.color.text_secondary'))
          }.width('100%').height(70).justifyContent(FlexAlign.Center)
        } else if (this.progress > 0) {
          Row({ space: Space.md }) {
            Column({ space: 4 }) {
              Text(this.saving ? t('正在保存…') : this.progress === 1 ? t('正在下载技能包…') :
                t('正在校验 {0}/{1}', [this.progress, this.preview!.files.length]))
                .fontSize(Font.small).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
              Text(this.currentFile || 'SKILL.md').fontSize(Font.caption).maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor($r('app.color.text_secondary'))
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            if (this.progress === 1 || this.saving) { LoadingProgress().width(22).height(22).color(this.appearance.accent) }
            Button(t('取消')).id('hub-cancel').attributeModifier(Btn.textSmall).height(44)
              .enabled(!this.saving).onClick(() => this.downloadSignal?.cancel())
          }.width('100%')
          Progress({ value: this.progress, total: this.preview!.files.length, type: ProgressType.Linear })
            .width('100%').color(this.appearance.accent).backgroundColor($r('app.color.divider'))
        } else if (this.local() && !this.update()) {
          Button(this.local()!.enabled ? t('在对话中使用') : t('启用技能')).id('hub-use')
            .attributeModifier(Btn.primary).width('100%').enabled(!this.app.sharedBusy && !this.app.saveError &&
              (!this.local()!.enabled || !this.app.active.archived))
            .onClick(async () => {
              const skill = this.local();
              if (!skill) { return; }
              if (!skill.enabled) {
                if (!await this.app.changeSkill(skill.name)) { this.installError = this.app.error; }
              } else if (this.app.useSkill(skill.name, this.target.query, (message: string) => {
                this.installError = message;
              })) { this.onUse(); }
            })
        } else if (this.problem()) {
          Button(t('在 SkillHub 查看')).id('hub-publisher').attributeModifier(Btn.tonal).width('100%')
            .onClick(() => this.openPublisher())
        } else {
          Text(t('安装不会执行脚本。启用后，技能内容可发送给模型。')).fontFamily(this.appearance.fontFamily)
            .fontSize(Font.caption).fontColor($r('app.color.text_tertiary')).textAlign(TextAlign.Center)
          Button(this.update() ? t('更新技能') : t('安装并启用')).id('hub-install')
            .attributeModifier(Btn.primary).width('100%').enabled(!this.app.sharedBusy && !this.app.saveError)
            .onClick(() => this.chooseInstall())
        }
      }.width('100%')
    }
  }

  @Builder
  details() {
    if (this.wide) {
      Row({ space: Space.lg }) {
        Column() {
          Scroll() {
            Column() {
              this.overview()
            }.width('100%').padding({ top: Space.sm, bottom: Space.lg })
          }.width('100%').flexShrink(1).align(Alignment.Top)
          this.actions()
        }.height('100%').layoutWeight(1)
        Scroll() {
          Column() {
            this.packageInfo()
          }.width('100%').padding({ top: Space.sm, bottom: Space.xl })
        }.layoutWeight(1).height('100%').align(Alignment.Top)
      }.width('100%').height('100%').padding({ left: Space.page, right: Space.page })
    } else {
      Column() {
        Scroll() {
          Column() {
            this.overview()
            this.packageInfo()
          }.width('100%').padding({ left: Space.page, right: Space.page, top: Space.sm, bottom: Space.xl })
        }.width('100%').layoutWeight(1).align(Alignment.Top)
        this.actions()
      }.height('100%').attributeModifier(PageStyles.form)
    }
  }

  build() {
    Column() {
      if (this.info || this.target.listing) {
        this.details()
      } else if (this.error) {
        emptyState({ appearance: this.appearance, title: t('无法加载技能'), caption: this.error, actionLabel: t('重试'),
          onAction: () => this.load() })
      } else {
        LoadingProgress().width(32).height(32).color(this.appearance.accent)
      }
    }.width('100%').height('100%').constraintSize({ maxWidth: AdaptiveUi.skillWidth }).justifyContent(FlexAlign.Center)
      .onAreaChange((_old, area) => { this.wide = Number(area.width) >= 740 && Number(area.height) >= 400; })
  }
}
