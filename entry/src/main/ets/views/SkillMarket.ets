import { AppearanceStyle } from '../common/AppearanceStyle';
import { chevronGlyph } from '../common/Chevron';
import { Btn, Font, Motion, Radius, Space, gradientColor } from '../common/Theme';
import { skillResultText } from './SkillResultText';
import { skillIcon } from './SkillIcon';
import { emptyState, statusTag } from '../common/Widgets';
import { getLocale, t } from '../model/I18n';
import { HubCategory, HubEntry, hubInstalled, hubNewer, hubCount, hubKey, hubIdentity } from '../model/SkillHub';
import { skillResultCount } from '../model/SkillReading';
import { HubIdentity } from '../model/Skills';
import { ChatViewModel } from '../viewmodel/ChatViewModel';
import { SkillMarketViewModel } from '../viewmodel/SkillMarketViewModel';

@Component
export struct SkillMarket {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink app: ChatViewModel;
  @ObjectLink market: SkillMarketViewModel;
  @Prop wide: boolean = false;
  @Prop @Watch('activityChanged') active: boolean = true;
  @State private showFilters: boolean = false;
  @State private draftCategory: string = '';
  @State private draftHidePaid: boolean = false;
  @State private draftNoKey: boolean = false;
  @State private canReturn: boolean = false;
  @State private compact: boolean = false;
  private results: Scroller = new Scroller();
  onOpen: (item: HubIdentity, listing?: HubEntry) => void = () => {};
  private categories: Scroller = new Scroller();

  aboutToAppear(): void { this.activityChanged(); }

  private activityChanged(): void {
    if (!this.active) { this.market.cancel(); return; }
    if (!this.market.categories.length) { this.market.loadCategories(this.app.skillHub); }
    if (!this.market.page) { this.market.reset(this.app.skillHub); }
  }

  aboutToDisappear(): void { this.market.cancel(); }

  private sortLabel(key: string): string {
    if (key === 'score') { return t('综合排序'); }
    if (key === 'stars') { return t('收藏最多'); }
    if (key === 'updated_at') { return t('最近更新'); }
    return t('热门下载');
  }

  private resultCount(): string {
    if (!this.market.page) { return 'SkillHub'; }
    const count = skillResultCount(this.market.total);
    return this.wide || (getLocale() === 'zh-CN' && !this.filterCount()) ? 'SkillHub  ·  ' + count : count;
  }

  private status(item: HubEntry): string {
    const installed = hubInstalled(this.app.extensions.skills, item)?.source?.hub;
    return installed ? (hubNewer(item.version, installed.version) ? t('更新') : t('已安装')) : '';
  }

  private ranked(index: number): boolean {
    return index < 3 && !this.market.keyword.trim() && ['downloads', 'stars'].includes(this.market.sort);
  }

  private categoryOptions(): HubCategory[] {
    const all: HubCategory = { key: '', name: t('全部') };
    return [all].concat(this.market.categories);
  }

  private open(item: HubEntry): void {
    this.getUIContext().getFocusController().clearFocus();
    this.onOpen(hubIdentity(item), item);
  }

  private subtitle(item: HubEntry): string {
    if (this.market.duplicateSlugs.includes(item.slug)) {
      return '@' + (item.namespace || item.owner) + '  ·  ' + item.slug;
    }
    if (item.author && item.author !== item.owner && item.author !== item.title) { return item.author; }
    if (item.slug.toLowerCase() !== item.title.toLowerCase()) { return item.slug; }
    return this.market.categories.find((category) => category.key === item.category)?.name || '@' + item.owner;
  }

  private chooseCategory(key: string, index: number): void {
    if (this.market.category === key) { return; }
    this.getUIContext().getFocusController().clearFocus();
    this.categories.scrollToIndex(index, this.appearance.effectStrength > 0, ScrollAlign.CENTER);
    this.market.applyFilters(this.app.skillHub, key, this.market.hidePaid, this.market.noKey);
  }

  private openFilters(): void {
    this.getUIContext().getFocusController().clearFocus();
    this.draftCategory = this.market.category;
    this.draftHidePaid = this.market.hidePaid;
    this.draftNoKey = this.market.noKey;
    this.showFilters = true;
  }

  private applyFilters(): void {
    this.showFilters = false;
    const index = this.categoryOptions().findIndex((item) => item.key === this.draftCategory);
    this.categories.scrollToIndex(Math.max(index, 0), false, ScrollAlign.CENTER);
    this.market.applyFilters(this.app.skillHub, this.draftCategory, this.draftHidePaid, this.draftNoKey);
  }

  private selectedOption(key: string): boolean {
    return key === 'hide-paid' ? this.draftHidePaid : this.draftNoKey;
  }

  @Builder
  filterOption(key: string, label: string) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: Space.sm }) {
        if (this.selectedOption(key)) {
          SymbolGlyph($r('sys.symbol.checkmark_circle')).fontSize(19).fontColor([this.appearance.accent])
        } else {
          Row().width(17).height(17).borderRadius(9).border({ width: 1.4, color: $r('app.color.text_tertiary') })
        }
        Text(label).fontFamily(this.appearance.fontFamily).fontSize(14).fontWeight(FontWeight.Medium)
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
          .fontColor(this.selectedOption(key) ? this.appearance.onAccentContainer : $r('app.color.text_primary'))
      }.width('100%').justifyContent(FlexAlign.Center).padding({ left: Space.sm, right: Space.sm })
    }.id('hub-' + key).layoutWeight(1).height(46).borderRadius(Radius.md)
      .accessibilitySelected(this.selectedOption(key))
      .backgroundColor(this.selectedOption(key) ? this.appearance.accentContainer : $r('app.color.surface'))
      .onClick(() => {
        if (key === 'hide-paid') {
          this.draftHidePaid = !this.draftHidePaid;
          if (this.draftHidePaid && this.draftCategory === 'pay-skill') { this.draftCategory = ''; }
        } else { this.draftNoKey = !this.draftNoKey; }
      })
  }

  @Builder
  filterSheet() {
    Column() {
      Row({ space: Space.sm }) {
        this.filterOption('hide-paid', t('隐藏付费技能'))
        this.filterOption('no-key', t('无需 API Key'))
      }.padding({ left: Space.page, right: Space.page, bottom: Space.md }).width('100%')
      if (this.market.categories.length) {
        Scroll() {
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(this.categoryOptions(), (item: HubCategory) => {
              Column() {
                Button({ type: ButtonType.Normal }) {
                  Row({ space: Space.sm }) {
                    skillIcon({ appearance: this.appearance, plain: true, category: item.key || 'all', diameter: 32 })
                    Text(item.key ? item.name : t('全部分类')).fontFamily(this.appearance.fontFamily).fontSize(14)
                      .layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).fontWeight(FontWeight.Medium)
                      .fontColor(this.draftCategory === item.key ? this.appearance.onAccentContainer : $r('app.color.text_primary'))
                  }.width('100%').padding({ left: 10, right: 8 })
                }.id('hub-pick-' + (item.key || 'all')).width('100%').height(54).borderRadius(Radius.md)
                  .accessibilitySelected(this.draftCategory === item.key)
                  .backgroundColor(this.draftCategory === item.key ? this.appearance.accentContainer : $r('app.color.surface'))
                  .onClick(() => {
                    this.draftCategory = item.key;
                    if (item.key === 'pay-skill') { this.draftHidePaid = false; }
                  })
              }.width('50%').padding(4)
            }, (item: HubCategory) => item.key)
          }.width('100%').padding({ left: Space.md, right: Space.md })
        }.width('100%').flexShrink(1).scrollBar(BarState.Auto)
      }
      Row({ space: Space.md }) {
        Button(t('重置')).attributeModifier(Btn.tonal).layoutWeight(1).id('hub-clear-filters')
          .enabled(!!this.draftCategory || this.draftHidePaid || this.draftNoKey)
          .onClick(() => { this.draftCategory = ''; this.draftHidePaid = false; this.draftNoKey = false; })
        Button(t('应用筛选')).attributeModifier(Btn.primary).layoutWeight(2).id('hub-apply-filters')
          .onClick(() => this.applyFilters())
      }.width('100%').padding({ left: Space.page, right: Space.page, top: Space.md, bottom: 28 })
    }.width('100%')
  }

  @Builder
  sortMenu() {
    Menu() {
      ForEach(['score', 'downloads', 'stars', 'updated_at'], (key: string) => {
        MenuItem({ content: this.sortLabel(key) }).selected(this.market.sort === key).selectIcon(true)
          .id('hub-sort-' + key).onClick(() => {
            if (key !== this.market.sort) { this.market.sort = key; this.market.reset(this.app.skillHub); }
          })
      }, (key: string) => key)
    }
  }

  private filterCount(): number {
    return Number(this.market.hidePaid) + Number(this.market.noKey) + Number(!!this.market.category);
  }

  @Builder
  selectedFilter(label: string, paid: boolean) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: Space.xs }) {
        Text(label).fontFamily(this.appearance.fontFamily).fontSize(12).maxLines(1)
          .fontColor(this.appearance.onAccentContainer).textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
        SymbolGlyph($r('sys.symbol.xmark')).fontSize(10).fontColor([this.appearance.onAccentContainer])
      }
    }.height(28).padding({ left: 10, right: 9 }).borderRadius(14).flexShrink(1)
      .responseRegion({ x: 0, y: -8, width: '100%', height: 44 })
      .backgroundColor(this.appearance.accentContainer).accessibilityText(t('移除筛选：{0}', [label]))
      .id(paid ? 'hub-remove-paid' : 'hub-remove-no-key')
      .onClick(() => this.market.applyFilters(this.app.skillHub, this.market.category,
        paid ? false : this.market.hidePaid, paid ? this.market.noKey : false))
  }

  @Builder
  searchBar() {
    Row({ space: Space.sm }) {
      Search({ value: this.market.keyword, placeholder: t('搜索 SkillHub 技能') }).id('hub-query')
        .textFont({ family: this.appearance.fontFamily, size: 15 }).placeholderFont({ family: this.appearance.fontFamily, size: 15 })
        .height(44).maxLength(120).borderRadius(Radius.md).backgroundColor($r('app.color.surface')).layoutWeight(1)
        .placeholderColor($r('app.color.text_tertiary')).fontColor($r('app.color.text_primary'))
        .onChange((value: string) => this.market.search(this.app.skillHub, value, !!value.trim()))
        .onSubmit((value: string) => {
          this.getUIContext().getFocusController().clearFocus();
          this.market.submit(this.app.skillHub, value);
        })
      Button({ type: ButtonType.Normal }) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.square_grid_2x2')).fontSize(16)
            .fontColor([this.filterCount() ? this.appearance.onAccentContainer : $r('app.color.text_secondary')])
          Text(t('筛选') + (this.filterCount() ? ' ' + this.filterCount() : ''))
            .fontFamily(this.appearance.fontFamily).fontSize(14).fontWeight(FontWeight.Medium)
            .fontColor(this.filterCount() ? this.appearance.onAccentContainer : $r('app.color.text_primary'))
        }
      }.height(44).borderRadius(Radius.md).padding({ left: 14, right: 14 }).id('hub-filters')
        .backgroundColor(this.filterCount() ? this.appearance.accentContainer : $r('app.color.surface'))
        .onClick(() => this.openFilters())
        .bindSheet($$this.showFilters, this.filterSheet(), { radius: Radius.sheet, title: { title: t('筛选技能') },
          backgroundColor: $r('app.color.page_background'), preferType: this.wide ? SheetType.CENTER : SheetType.BOTTOM,
          height: SheetSize.FIT_CONTENT, dragBar: !this.wide })
    }.width('100%').margin({ bottom: Space.xs })
  }

  @Builder
  categoryChip(key: string, title: string, index: number) {
    Button(title).id('hub-category-' + (key || 'all')).fontFamily(this.appearance.fontFamily)
      .fontSize(13).fontWeight(this.market.category === key ? FontWeight.Medium : FontWeight.Regular)
      .height(34).padding({ left: 14, right: 14 }).borderRadius(17)
      .responseRegion({ x: 0, y: -5, width: '100%', height: 44 }).accessibilitySelected(this.market.category === key)
      .backgroundColor(this.market.category === key ? this.appearance.accent : $r('app.color.surface'))
      .fontColor(this.market.category === key ? this.appearance.onAccent : $r('app.color.text_secondary'))
      .clickEffect(this.appearance.effectStrength ? Motion.press : null)
      .onClick(() => this.chooseCategory(key, index))
  }

  @Builder
  filters() {
    this.searchBar()
    if (this.market.categoryError) {
      Row({ space: Space.sm }) {
        Text(this.market.categoryError).fontSize(Font.caption).fontColor($r('app.color.danger')).layoutWeight(1)
        Button(t('重试')).attributeModifier(Btn.textSmall).onClick(() => this.market.loadCategories(this.app.skillHub))
      }.width('100%')
    } else if (!this.compact) {
      Row() {
        Stack({ alignContent: Alignment.End }) {
          List({ scroller: this.categories, space: Space.sm }) {
            ListItem() { this.categoryChip('', t('全部'), 0) }
            ForEach(this.market.categories, (item: HubCategory, index: number) => {
              ListItem() { this.categoryChip(item.key, item.name, index + 1) }
            }, (item: HubCategory) => item.key)
          }.width('100%').height(42).listDirection(Axis.Horizontal).alignListItem(ListItemAlign.Center).scrollBar(BarState.Off).contentEndOffset(14)
          Row().width(18).height(42).hitTestBehavior(HitTestMode.None).linearGradient({ angle: 90,
            colors: [[gradientColor($r('app.color.page_background'), 0), 0], [$r('app.color.page_background'), 1]] })
        }.layoutWeight(1)
      }.width('100%')
    }
    Row({ space: Space.sm }) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: 5 }) {
          Text(this.sortLabel(this.market.sort)).fontFamily(this.appearance.fontFamily).fontSize(15).maxLines(1)
            .fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
          SymbolGlyph($r('sys.symbol.chevron_down')).fontSize(12).fontColor([$r('app.color.text_secondary')])
        }
      }.id('hub-sort').backgroundColor(Color.Transparent).padding({ right: Space.sm }).height(44)
        .bindMenu(this.sortMenu, { systemMaterial: this.appearance.menu, mask: false })
      Blank()
      Text(this.resultCount())
        .fontFamily(this.appearance.fontFamily).fontSize(Font.caption).fontColor($r('app.color.text_tertiary'))
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
      if (this.canReturn && this.market.page) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.arrow_up')).fontSize(17).fontColor([this.appearance.accent])
        }.id('hub-top').width(38).height(38).backgroundColor(this.appearance.accentContainer)
          .responseRegion({ x: -3, y: -3, width: 44, height: 44 })
          .accessibilityText(t('回到顶部')).bindTips(t('回到顶部'), { appearingTime: 450 })
          .onClick(() => this.results.scrollToIndex(0, this.appearance.effectStrength > 0, ScrollAlign.START))
      }
      Button({ type: ButtonType.Circle }) {
        if (this.market.busy && !this.market.page) { LoadingProgress().width(18).height(18).color(this.appearance.accent) }
        else { SymbolGlyph($r('sys.symbol.arrow_clockwise')).fontSize(16).fontColor([$r('app.color.text_secondary')]) }
      }.id('hub-refresh').width(40).height(40).backgroundColor(Color.Transparent)
        .responseRegion({ x: -2, y: -2, width: 44, height: 44 })
        .accessibilityText(t('刷新')).enabled(!this.market.busy).onClick(() => this.market.reset(this.app.skillHub))
    }.width('100%').height(40)
    if (!this.compact && (this.market.hidePaid || this.market.noKey) && (!this.canReturn || this.wide)) {
      Row({ space: Space.sm }) {
        if (this.market.hidePaid) { this.selectedFilter(t('隐藏付费技能'), true) }
        if (this.market.noKey) { this.selectedFilter(t('无需 API Key'), false) }
      }.width('100%').padding({ bottom: Space.md, top: 2 })
    }
  }

  @Builder
  metric(icon: Resource, value: number, label: string) {
    Row({ space: 4 }) {
      SymbolGlyph(icon).fontSize(13).fontColor([$r('app.color.text_tertiary')])
      Text(hubCount(value)).fontFamily(this.appearance.fontFamily).fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
    }.accessibilityGroup(true).accessibilityText(label + ' ' + value)
  }

  @Builder
  card(item: HubEntry, index: number) {
    Column({ space: 10 }) {
      Row({ space: Space.md }) {
        skillIcon({ appearance: this.appearance, plain: true, category: item.category, diameter: 44 })
        Column({ space: 4 }) {
          skillResultText({ appearance: this.appearance, content: item.title, query: this.market.keyword, title: true })
          Text(this.subtitle(item)).fontFamily(this.appearance.fontFamily).fontSize(Font.caption).fontColor($r('app.color.text_tertiary'))
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        if (this.ranked(index)) {
          Text('0' + (index + 1)).fontSize(23).fontWeight(FontWeight.Bold)
            .fontColor(gradientColor(this.appearance.accent, index === 0 ? 0.86 : 0.64))
        } else {
          chevronGlyph({ pointing: 'right', subtle: true })
        }
      }.width('100%').constraintSize({ minHeight: this.wide ? 64 : 44 })
      if (item.summary || this.wide) {
        Row() {
          skillResultText({ appearance: this.appearance, content: item.summary, query: this.market.keyword })
        }.width('100%').constraintSize({ minHeight: this.wide ? 42 : 0 })
      }
      Row({ space: Space.md }) {
        this.metric($r('sys.symbol.arrow_down'), item.downloads, t('下载'))
        this.metric($r('sys.symbol.star'), item.stars, t('收藏'))
        Text('v' + item.version).fontFamily(this.appearance.fontFamily).fontSize(Font.caption)
          .fontColor($r('app.color.text_tertiary')).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.status(item)) {
          statusTag({ appearance: this.appearance, text: this.status(item), strong: this.status(item) === t('更新') })
        }
        else if (item.paid) { statusTag({ appearance: this.appearance, text: t('付费技能') }) }
        else if (item.needsKey) { statusTag({ appearance: this.appearance, text: t('需要 API Key') }) }
      }.width('100%').constraintSize({ minHeight: 20 })
    }.padding(Space.lg).backgroundColor($r('app.color.surface')).borderRadius(Radius.lg).width('100%')
      .linearGradient({ angle: 125, colors: [[gradientColor(this.appearance.accent, 0), 0.42],
        [gradientColor(this.appearance.accent, this.ranked(index) ? 0.055 : 0), 1]] })
      .id('hub-item-' + item.slug + '-' + item.owner).hoverEffect(HoverEffect.Highlight)
      .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
      .accessibilityGroup(true).onClick(() => this.open(item))
  }

  @Builder
  slowRequest() {
    Row({ space: Space.sm }) {
      Text(t('SkillHub 响应较慢')).fontSize(13).fontFamily(this.appearance.fontFamily)
        .fontColor($r('app.color.text_secondary')).layoutWeight(1)
      Button(t('重试')).id('hub-retry-slow').attributeModifier(Btn.textSmall).height(44)
        .onClick(() => this.market.next(this.app.skillHub, true))
    }.width('100%').padding({ left: 4 })
  }

  @Builder
  placeholders() {
    List({ space: Space.md }) {
      ForEach([0, 1, 2, 3, 4, 5], (index: number) => {
        ListItem() {
          Column({ space: Space.md }) {
            Row({ space: Space.md }) {
              Row().width(44).height(44).backgroundColor($r('app.color.surface_variant')).borderRadius(Radius.md)
              Column({ space: Space.sm }) {
                Row().width(index % 2 ? '54%' : '76%').height(15).borderRadius(6).backgroundColor($r('app.color.surface_variant'))
                Row().width('38%').height(11).borderRadius(5).backgroundColor($r('app.color.surface_variant'))
              }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            }.width('100%')
            Row().width('100%').height(12).borderRadius(6).backgroundColor($r('app.color.surface_variant'))
            Row().width('78%').height(12).borderRadius(6).backgroundColor($r('app.color.surface_variant'))
            Row().width('48%').height(12).borderRadius(6).backgroundColor($r('app.color.surface_variant'))
          }.alignItems(HorizontalAlign.Start).padding(Space.lg).backgroundColor($r('app.color.surface'))
            .borderRadius(Radius.lg).width('100%').opacity(0.75)
        }
      }, (index: number) => index.toString())
    }.id('hub-loading').lanes(this.wide ? 2 : 1, Space.md).width('100%').layoutWeight(1)
      .enableScrollInteraction(false).accessibilityLevel('no-hide-descendants')
  }

  build() {
    Column() {
      this.filters()
      if (!this.market.entries.length && this.market.busy) {
        if (this.market.slow) { this.slowRequest() }
        this.placeholders()
      } else if (!this.market.entries.length) {
        Column() {
          if (this.market.error) {
            emptyState({ appearance: this.appearance, icon: $r('sys.symbol.cloud'), title: t('无法加载技能'), compact: true,
              caption: this.market.error,
              actionLabel: t('重试'), actionId: 'hub-retry', onAction: () => this.market.reset(this.app.skillHub) })
          } else {
            emptyState({ appearance: this.appearance, icon: $r('sys.symbol.magnifyingglass'), title: t('没有找到匹配的技能'), compact: true,
              actionLabel: this.filterCount() ? t('清除筛选') : t('清空搜索'), actionId: 'hub-clear', onAction: () => {
                const keepQuery = this.filterCount();
                this.market.clearFilters();
                this.categories.scrollToIndex(0);
                this.market.search(this.app.skillHub, keepQuery ? this.market.keyword : '', false);
              } })
          }
        }.layoutWeight(1).width('100%').justifyContent(FlexAlign.Center)
      } else {
        List({ space: Space.md, scroller: this.results }) {
          ForEach(this.market.entries, (item: HubEntry, index: number) => {
            ListItem() { this.card(item, index) }
          }, (item: HubEntry) => hubKey(item))
          if (this.market.more) {
            ListItem() {
              Column({ space: Space.sm }) {
                if (this.market.slow) {
                  this.slowRequest()
                } else if (this.market.busy) {
                  LoadingProgress().width(28).height(28).color(this.appearance.accent)
                } else {
                  if (this.market.error) {
                    Text(this.market.error).fontSize(Font.small).fontColor($r('app.color.danger'))
                  }
                  Button(this.market.error ? t('重试') : t('加载更多')).attributeModifier(Btn.textSmall)
                    .id('hub-next').onClick(() => this.market.next(this.app.skillHub))
                }
              }.width('100%').padding(Space.sm)
            }
          }
        }.lanes(this.wide ? 2 : 1, Space.md).layoutWeight(1).width('100%').contentEndOffset(Space.xl)
          .scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring)
          .onScrollStart(() => this.getUIContext().getFocusController().clearFocus())
          .onScrollIndex((first) => {
            if (first >= 4) { this.canReturn = true; }
            else if (first <= 1) { this.canReturn = false; }
          })
          .onReachEnd(() => {
            if (this.active && this.market.more && !this.market.busy && !this.market.error) { this.market.next(this.app.skillHub); }
          })
      }
    }.padding({ left: Space.page, right: Space.page, top: Space.xs }).width('100%').height('100%')
      .onAreaChange((_old, area) => { this.compact = Number(area.height) < 300; })
  }
}
