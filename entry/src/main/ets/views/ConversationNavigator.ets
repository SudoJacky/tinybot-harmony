import { AppearanceStyle } from '../common/AppearanceStyle';
import { Chevron } from '../common/Chevron';
import { Font, Motion, Radius, Space, gradientColor } from '../common/Theme';
import { EmptyState, IconButton } from '../common/Widgets';
import { ConversationEntry, conversationEntries } from '../model/ConversationNavigation';
import { t } from '../model/I18n';
import { ChatViewModel } from '../viewmodel/ChatViewModel';

const PAGE_SIZE: number = 36;

@Component
export struct ConversationNavigator {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink app: ChatViewModel;
  onPick: (id: string, query: string) => void = () => {};
  onClose: () => void = () => {};
  @State private query: string = '';
  @State private entries: ConversationEntry[] = [];
  @State private newestFirst: boolean = true;
  @State private limit: number = PAGE_SIZE;
  @State private loading: boolean = false;
  @State private error: string = '';
  private scroller: Scroller = new Scroller();
  private owner: string = '';

  aboutToAppear(): void {
    this.owner = this.app.active.id;
    this.query = this.app.searchQuery;
    this.load();
  }

  aboutToDisappear(): void { this.owner = ''; }

  private async load(): Promise<void> {
    this.error = '';
    if (this.app.active.historySize !== undefined) {
      this.loading = true;
      try {
        await this.app.loadConversationHistory(this.owner);
      } catch (error) {
        if (this.owner) { this.error = (error as Error).message; }
      } finally {
        if (this.owner) { this.loading = false; }
      }
    }
    if (!this.owner || this.error) { return; }
    if (this.owner !== this.app.active.id) { this.onClose(); return; }
    this.filter(this.query);
  }

  private filter(query: string): void {
    this.query = query;
    if (this.loading || this.error) { return; }
    const entries = conversationEntries(this.app.active.records, query);
    this.entries = this.newestFirst ? entries.reverse() : entries;
    this.resetPage();
  }

  private resetPage(): void {
    this.limit = PAGE_SIZE;
    if (this.entries.length) { this.scroller.scrollEdge(Edge.Top); }
  }

  private pick(item: ConversationEntry): void {
    if (this.owner !== this.app.active.id || !this.app.active.records.some((record) => record.id === item.id)) {
      this.onClose();
      return;
    }
    this.onPick(item.id, this.query.trim());
  }

  @Builder
  orderButton() {
    Button({ type: ButtonType.Capsule }) {
      Row({ space: 4 }) {
        Text(this.newestFirst ? t('从最新开始') : t('从最早开始')).fontFamily(this.appearance.fontFamily)
          .fontSize(Font.caption).fontColor(this.appearance.accent).maxLines(1)
        SymbolGlyph($r('sys.symbol.arrow_down')).fontSize(13).fontColor([this.appearance.accent])
          .rotate({ angle: this.newestFirst ? 0 : 180 })
          .animation(this.appearance.effectStrength > 0 ? { duration: Motion.medium, curve: Motion.standard } : null)
      }
    }.id('conversation-order').height(36).padding({ left: 9, right: 9 }).backgroundColor(Color.Transparent)
      .onClick(() => { this.newestFirst = !this.newestFirst; this.entries = this.entries.slice().reverse(); this.resetPage(); })
  }

  @Builder
  result(item: ConversationEntry) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: Space.md }) {
        Text(item.turn.toString().padStart(2, '0')).fontSize(13).fontWeight(FontWeight.Medium)
          .fontColor(item.question ? this.appearance.accent : $r('app.color.text_secondary'))
          .constraintSize({ minWidth: 32, minHeight: 30 }).textAlign(TextAlign.Center).padding({ left: 5, right: 5 })
          .borderRadius(Radius.sm).backgroundColor(item.question ?
            gradientColor(this.appearance.accent, 0.09) : $r('app.color.surface_variant'))
        Column({ space: 4 }) {
          if (this.query.trim()) {
            Text(item.question ? t('我的提问') : t('回答')).fontFamily(this.appearance.fontFamily)
              .fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
          }
          Text() {
            Span(item.before)
            Span(item.match).fontColor(this.appearance.accent).fontWeight(FontWeight.Bold)
            Span(item.after)
          }.fontSize(15).fontFamily(this.appearance.fontFamily).fontColor($r('app.color.text_primary'))
            .lineHeight(22).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        if (this.app.searchMessageId === item.id) {
          SymbolGlyph($r('sys.symbol.checkmark')).fontSize(16).fontColor([this.appearance.accent])
            .accessibilityText(t('当前定位'))
        } else {
          Chevron({ pointing: 'right', subtle: true })
        }
      }.padding({ left: Space.md, right: Space.md, top: 13, bottom: 13 }).width('100%')
    }.id('conversation-entry-' + item.id).width('100%').padding(0)
      .backgroundColor(this.app.searchMessageId === item.id ? gradientColor(this.appearance.accent, 0.08) : Color.Transparent)
      .borderRadius(Radius.md).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
      .accessibilityText(t('第 {0} 轮', [item.turn]) + ' · ' + (item.question ? t('我的提问') : t('回答')) +
        ' · ' + item.before + item.match + item.after)
      .onClick(() => this.pick(item))
  }

  build() {
    Column() {
      Search({ value: this.query, placeholder: t('查找提问和回答') }).id('conversation-search')
        .textFont({ family: this.appearance.fontFamily, size: 15 }).height(44).width('100%')
        .backgroundColor($r('app.color.surface')).borderRadius(22)
        .onChange((value: string) => this.filter(value))
        .onSubmit(() => { if (this.entries.length) { this.pick(this.entries[0]); } })
      if (this.loading) {
        LoadingProgress().width(30).height(30).color(this.appearance.accent).margin({ top: 60 })
      } else if (this.error) {
        EmptyState({ title: t('无法读取历史消息'), caption: this.error, actionLabel: t('重试'), onAction: () => this.load() })
      } else if (!this.entries.length) {
        EmptyState({ title: this.query.trim() ? t('没有匹配的消息') : t('暂无提问'), icon: $r('sys.symbol.magnifyingglass'),
          compact: true, actionLabel: this.query ? t('清空搜索') : '', onAction: () => this.filter('') })
      } else {
        Row() {
          Text(this.query.trim() ? t('匹配消息') : t('我的提问')).fontSize(13).fontFamily(this.appearance.fontFamily)
            .fontColor($r('app.color.text_secondary')).maxLines(1)
          Text(this.entries.length.toString()).fontSize(13).fontColor(this.appearance.accent)
            .fontWeight(FontWeight.Medium).margin({ left: 6 })
          Blank()
          this.orderButton()
        }.width('100%').padding({ left: 10 }).margin({ top: 7, bottom: 3 })
        List({ scroller: this.scroller }) {
          ForEach(this.entries.slice(0, this.limit), (item: ConversationEntry) => {
            ListItem() { this.result(item) }
          }, (item: ConversationEntry) => item.id + ':' + this.query)
        }.id('conversation-results').width('100%').layoutWeight(1).scrollBar(BarState.Auto)
          .divider({ strokeWidth: 0.5, color: $r('app.color.divider'), startMargin: 56, endMargin: Space.md })
          .backgroundColor($r('app.color.surface')).borderRadius(Radius.lg).clip(true)
          .onReachEnd(() => { if (this.limit < this.entries.length) { this.limit += PAGE_SIZE; } })
      }
    }.width('100%').height('100%').padding({ left: Space.page, right: Space.page, top: 6, bottom: Space.lg })
  }
}

@Component
export struct MessageLocationBar {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink app: ChatViewModel;
  @Prop @Watch('refresh') query: string = '';
  @Prop @Watch('refresh') owner: string = '';
  @Prop messageId: string = '';
  onOpen: () => void = () => {};
  onLocate: () => void = () => {};
  onDismiss: () => void = () => {};
  @State private matches: string[] = [];

  aboutToAppear(): void { this.refresh(); }

  private refresh(): void {
    const records = this.app.active.records;
    this.matches = this.query ? conversationEntries(records, this.query).map((item) => item.id) :
      records.filter((item) => item.role === 'user').map((item) => item.id);
  }

  private move(delta: number): void {
    const index = this.matches.indexOf(this.messageId);
    if (index < 0 || this.app.active.id !== this.owner) { return; }
    const target = this.matches[(index + delta + this.matches.length) % this.matches.length];
    if (!this.app.active.records.some((item) => item.id === target)) { this.refresh(); return; }
    this.app.revealMessage(target, this.query);
  }

  build() {
    Row() {
      Button({ type: ButtonType.Capsule }) {
        Row({ space: 6 }) {
          SymbolGlyph(this.query ? $r('sys.symbol.magnifyingglass') : $r('sys.symbol.list_bullet'))
            .fontSize(15).fontColor([this.appearance.accent])
          Text(this.query || t('目录')).fontFamily(this.appearance.fontFamily).fontSize(Font.small)
            .fontColor(this.appearance.accent).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
        }.width('100%')
      }.id('conversation-reopen').layoutWeight(1).height(38).padding({ left: 10, right: 4 })
        .backgroundColor(Color.Transparent).onClick(this.onOpen)
      if (this.matches.length > 1 && this.matches.includes(this.messageId)) {
        Text((this.matches.indexOf(this.messageId) + 1).toString() + ' / ' + this.matches.length)
          .fontSize(Font.caption).fontColor($r('app.color.text_secondary')).margin({ right: 4 })
        IconButton({ chevron: 'up', ghost: true, diameter: 36, compId: 'conversation-previous',
          label: this.query ? t('上一条匹配消息') : t('上一个提问'), onTap: () => this.move(-1) })
        IconButton({ chevron: 'down', ghost: true, diameter: 36, compId: 'conversation-next',
          label: this.query ? t('下一条匹配消息') : t('下一个提问'), onTap: () => this.move(1) })
      }
      Button(t('定位')).id('conversation-locate').height(38).padding({ left: 9, right: 9 }).fontFamily(this.appearance.fontFamily)
        .backgroundColor(Color.Transparent).fontSize(Font.small).fontColor(this.appearance.accent).onClick(this.onLocate)
      IconButton({ icon: $r('sys.symbol.xmark'), ghost: true, iconSize: 14, diameter: 38, label: t('关闭定位'),
        compId: 'conversation-dismiss', onTap: this.onDismiss })
    }.width('100%').padding(3).borderRadius(22).backgroundColor($r('app.color.surface'))
  }
}
