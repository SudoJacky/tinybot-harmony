import { Radius } from '../common/Theme';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { t } from '../model/I18n';
import { prettyToolText, toolTitle, toolStatusLabel } from '../model/ToolPresentation';
import { DetailRow, DetailSection, ToolDetailContent, compactDetailValue, detailPages, toolDetailContent } from '../model/ToolDetailContent';
import { DisclosureState } from '../viewmodel/DisclosureState';
import { Attachments } from '../services/Attachments';
import { DataViewCard } from './DataViewCard';
import { FileDiff } from '../model/FileDiff';
import { fileDiffCard } from './FileDiffCard';

interface ReceiptOptions { section: DetailSection; compact?: boolean; }

// One receipt renderer for chat, Team and nested calls. Full details live in a bounded, paged sheet.
@Component
export struct ToolDetails {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop @Watch('refresh') diff: FileDiff | undefined = undefined;
  @ObjectLink disclosure: DisclosureState;
  @Prop identity: string = '';
  @Prop @Watch('refresh') name: string = '';
  @Prop @Watch('refresh') argumentsText: string = '';
  @Prop @Watch('refresh') output: string = '';
  @Prop @Watch('refresh') status: string = '';
  onInspect: () => void = () => {};
  @State private expanded: boolean = false;
  @State private content: ToolDetailContent = toolDetailContent('', '', '', '');
  @State private pages: DetailSection[] = [];
  @State private imageError: boolean = false;
  private scroller: Scroller = new Scroller();

  aboutToAppear(): void { this.refresh(); }
  refresh(): void {
    this.imageError = false;
    this.content = toolDetailContent(this.name, this.argumentsText, this.output, this.status);
    this.updatePages();
  }
  private updatePages(): void {
    let sections = this.content.sections;
    if (this.disclosure.detailTab === 'logs') { sections = this.content.logs; }
    if (this.disclosure.detailTab === 'input') { sections = this.content.inputs; }
    if (this.disclosure.detailTab === 'raw') {
      sections = [
        { title: t('参数'), body: prettyToolText(this.argumentsText), style: 'code', rows: [] },
        { title: t('结果'), body: prettyToolText(this.output), style: 'code', rows: [] }
      ];
    }
    this.pages = detailPages(sections);
    this.disclosure.detailPage = Math.max(0, Math.min(this.disclosure.detailPage, this.pageCount() - 1));
  }
  private hasDiff(): boolean { return this.status === 'complete' && this.diff !== undefined && ['write_file', 'edit_file'].includes(this.name); }
  private showingDiff(): boolean { return this.hasDiff() && this.disclosure.detailTab === 'result'; }
  private pageCount(): number { return this.showingDiff() ? Math.max(1, Math.ceil((this.diff?.rows.length || 0) / 40)) : this.pages.length; }
  private select(tab: string): void {
    this.onInspect();
    if (this.disclosure.detailTab !== tab) { this.disclosure.detailPage = 0; }
    this.disclosure.detailTab = tab;
    this.updatePages(); this.scroller.scrollTo({ xOffset: 0, yOffset: 0 });
  }
  private inspect(tab: string): void { this.select(tab); this.expanded = true; }
  private page(delta: number): void {
    this.disclosure.detailPage += delta; this.scroller.scrollTo({ xOffset: 0, yOffset: 0 });
  }

  private sectionColor(section: DetailSection): ResourceColor {
    return section.style === 'error' || section.style === 'removed' ? $r('app.color.danger') :
      section.style === 'added' ? this.appearance.accent : $r('app.color.text_primary');
  }
  private sectionSurface(section: DetailSection): ResourceColor {
    return section.style === 'error' || section.style === 'removed' ? $r('app.color.danger_container') :
      section.style === 'added' ? this.appearance.accentContainer : $r('app.color.surface_variant');
  }

  @Builder
  receiptSection($$: ReceiptOptions) {
    Column({ space: 6 }) {
      Text($$.section.title).fontFamily(this.appearance.fontFamily).fontSize(12).fontWeight(FontWeight.Medium)
        .fontColor(this.sectionColor($$.section))
        .maxLines($$.compact ? 2 : 8).wordBreak(WordBreak.BREAK_ALL).copyOption(CopyOptions.LocalDevice)
      if ($$.section.body.length > 0) {
        Text($$.compact ? $$.section.body.slice(0, 900) : $$.section.body)
          .fontSize(13).lineHeight(20).width('100%').fontColor(this.sectionColor($$.section))
          .fontFamily(['code', 'added', 'removed'].includes($$.section.style) ? 'monospace' : this.appearance.fontFamily)
          .maxLines($$.compact ? 5 : 10000).textOverflow({ overflow: TextOverflow.Ellipsis })
          .wordBreak(WordBreak.BREAK_ALL).copyOption(CopyOptions.LocalDevice)
      }
      ForEach($$.compact ? $$.section.rows.slice(0, 2) : $$.section.rows, (_row: DetailRow, index: number) => {
        Column({ space: 3 }) {
          Text($$.section.rows[index].label).fontFamily(this.appearance.fontFamily).fontSize(12).fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_secondary'))
            .maxLines($$.compact ? 2 : 10000).wordBreak(WordBreak.BREAK_ALL).copyOption(CopyOptions.LocalDevice)
          if ($$.section.rows[index].value.length > 0) {
            Text($$.compact ? compactDetailValue($$.section.rows[index].value).slice(0, 240) : $$.section.rows[index].value)
              .fontFamily(this.appearance.fontFamily).fontSize(13).lineHeight(20).width('100%')
              .fontColor($r('app.color.text_primary')).maxLines($$.compact ? 2 : 10000)
              .textOverflow({ overflow: TextOverflow.Ellipsis }).wordBreak(WordBreak.BREAK_ALL).copyOption(CopyOptions.LocalDevice)
          }
        }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 4, bottom: 4 })
      }, (_row: DetailRow, index: number) => index.toString())
    }.width('100%').alignItems(HorizontalAlign.Start).padding(12).borderRadius(10).backgroundColor(this.sectionSurface($$.section))
  }

  @Builder
  picture() {
    if (this.content.image) {
      if (this.imageError) {
        Text(t('图片文件不可用')).fontFamily(this.appearance.fontFamily).fontSize(12).fontColor($r('app.color.text_secondary'))
      } else {
        Image(Attachments.path(this.content.image)).width('100%').height(220).objectFit(ImageFit.Contain)
          .borderRadius(10).accessibilityText(this.content.image.name).onError(() => { this.imageError = true; })
      }
    }
  }

  @Builder
  tab(label: string, value: string) {
    Button(label).fontFamily(this.appearance.fontFamily).type(ButtonType.Normal).fontSize(13).height(44).layoutWeight(1).borderRadius(8)
      .padding({ left: 4, right: 4 })
      .backgroundColor(this.disclosure.detailTab === value ? this.appearance.accentContainer : Color.Transparent)
      .fontColor(this.disclosure.detailTab === value ? this.appearance.onAccentContainer : $r('app.color.text_secondary'))
      .id('tool-tab-' + value + '-' + this.identity).onClick(() => this.select(value))
  }

  @Builder
  viewer() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Column({ space: 4 }) {
          Text(toolTitle(this.name)).fontFamily(this.appearance.fontFamily).fontSize(18).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
          Text(toolStatusLabel(this.status)).fontFamily(this.appearance.fontFamily).fontSize(12)
            .fontColor(this.status === 'failed' ? $r('app.color.danger') : $r('app.color.text_secondary'))
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Button(t('关闭')).fontFamily(this.appearance.fontFamily).height(44).fontSize(13).backgroundColor(Color.Transparent).fontColor(this.appearance.accent)
          .id('tool-detail-close-' + this.identity).onClick(() => { this.expanded = false; })
      }.width('100%')
      Row({ space: 4 }) {
        this.tab(t('结果'), 'result')
        this.tab(t('参数'), 'input')
        if (this.content.logs.length) { this.tab(t('日志'), 'logs') }
        this.tab(t('原始记录'), 'raw')
      }.width('100%')
      Scroll(this.scroller) {
        Column({ space: 12 }) {
          if (this.content.path && !this.showingDiff()) {
            Text(this.content.path).fontFamily(this.appearance.fontFamily).fontSize(12).lineHeight(18).width('100%').fontColor($r('app.color.text_secondary'))
              .wordBreak(WordBreak.BREAK_ALL).copyOption(CopyOptions.LocalDevice)
          }
          if (this.disclosure.detailTab === 'result' && this.disclosure.detailPage === 0) {
            this.picture()
            if (this.name === 'publish_data_view' && this.status === 'complete') { DataViewCard({ content: this.output }) }
          }
          if (this.showingDiff()) {
            fileDiffCard({ appearance: this.appearance, ui: this.getUIContext(), diff: this.diff as FileDiff,
              page: this.disclosure.detailPage })
          } else if (this.pages.length > 0) { this.receiptSection({ section: this.pages[this.disclosure.detailPage] }) }
          ForEach(this.content.notices, (notice: string) => {
            Text(notice).fontFamily(this.appearance.fontFamily).fontSize(12).lineHeight(18).fontColor($r('app.color.warning')).width('100%')
          }, (notice: string, index: number) => index + ':' + notice)
        }.width('100%').alignItems(HorizontalAlign.Start).padding({ bottom: 16 })
      }.layoutWeight(1).width('100%').align(Alignment.TopStart).scrollBar(BarState.Auto)
      if (this.pageCount() > 1) {
        Row({ space: 8 }) {
          Button(t('上一页')).fontFamily(this.appearance.fontFamily).height(44).fontSize(13).enabled(this.disclosure.detailPage > 0)
            .backgroundColor(Color.Transparent).fontColor(this.appearance.accent)
            .id('tool-detail-prev-' + this.identity).onClick(() => this.page(-1))
          Text((this.disclosure.detailPage + 1) + ' / ' + this.pageCount()).fontFamily(this.appearance.fontFamily).layoutWeight(1).textAlign(TextAlign.Center)
            .fontSize(12).fontColor($r('app.color.text_tertiary'))
          Button(t('下一页')).fontFamily(this.appearance.fontFamily).height(44).fontSize(13).enabled(this.disclosure.detailPage < this.pageCount() - 1)
            .backgroundColor(Color.Transparent).fontColor(this.appearance.accent)
            .id('tool-detail-next-' + this.identity).onClick(() => this.page(1))
        }.width('100%')
      }
    }.width('100%').height('100%').padding({ left: 20, right: 20, top: 12, bottom: 24 })
  }

  build() {
    Column({ space: 8 }) {
      if (this.hasDiff()) {
        fileDiffCard({ appearance: this.appearance, ui: this.getUIContext(), diff: this.diff as FileDiff,
          compact: true, onExpand: () => this.inspect('result') })
      } else {
        if (this.content.path) {
          Text(this.content.path).fontFamily(this.appearance.fontFamily).fontSize(12).lineHeight(18).maxLines(2).width('100%')
            .textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor($r('app.color.text_secondary')).copyOption(CopyOptions.LocalDevice)
        }
        if (this.content.summary) {
          Text(this.content.summary).fontFamily(this.appearance.fontFamily).fontSize(12).fontColor($r('app.color.text_tertiary'))
        }
        this.picture()
        ForEach(this.content.sections.slice(0, 2), (_section: DetailSection, index: number) => {
          this.receiptSection({ section: this.content.sections[index], compact: true })
        }, (_section: DetailSection, index: number) => index.toString())
        if (this.content.notices.length) {
          Text(this.content.notices[0]).fontFamily(this.appearance.fontFamily).fontSize(12).fontColor($r('app.color.warning'))
        }
        Text(t('仅预览本次返回内容，详情可分页查看')).fontFamily(this.appearance.fontFamily).fontSize(11).fontColor($r('app.color.text_tertiary'))
      }
      Row({ space: 16 }) {
        Text(t('查看详情')).fontFamily(this.appearance.fontFamily).id('tool-more-' + this.identity).fontSize(12).fontColor(this.appearance.accent).height(44)
          .onClick(() => this.inspect('result'))
        Text(t('参数')).fontFamily(this.appearance.fontFamily).id('tool-input-' + this.identity).fontSize(12).fontColor(this.appearance.accent).height(44)
          .onClick(() => this.inspect('input'))
        if (this.content.logs.length) {
          Text(t('日志')).fontFamily(this.appearance.fontFamily).id('tool-logs-' + this.identity).fontSize(12).fontColor(this.appearance.accent).height(44)
            .onClick(() => this.inspect('logs'))
        }
        Text(t('原始记录')).fontFamily(this.appearance.fontFamily).id('tool-raw-' + this.identity).fontSize(12).fontColor($r('app.color.text_tertiary')).height(44)
          .onClick(() => this.inspect('raw'))
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding({ bottom: 4 })
    .bindSheet($$this.expanded, this.viewer(), { radius: Radius.sheet, height: '90%', showClose: false, dragBar: true,
      backgroundColor: $r('app.color.page_background') })
  }
}
