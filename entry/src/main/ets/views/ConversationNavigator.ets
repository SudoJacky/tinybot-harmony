import { KeyCode } from '@kit.InputKit';
import { resultStep } from '../common/KeyboardShortcuts';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { chevronGlyph } from '../common/Chevron';
import { Font, Motion, Radius, Space, gradientColor } from '../common/Theme';
import { emptyState, IconButton } from '../common/Widgets';
import { ConversationEntry, ConversationMemory, conversationEntries, memoryEntries, memorySources } from '../model/ConversationNavigation';
import { MemoryEntry } from '../model/Productivity';
import { t } from '../model/I18n';
import { ChatViewModel } from '../viewmodel/ChatViewModel';
import { memoryLabel } from './MemoryCard';

const PAGE_SIZE: number = 36;

@Component
export struct ConversationNavigator {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink app: ChatViewModel;
  @Prop @Watch('refreshMemories') saved: MemoryEntry[] = [];
  @Prop bottomInset: number = Space.lg;
  focusMessages: boolean = false;
  desktop: boolean = false;
  @State private selected: number = 0;
  @State private searching: boolean = false;
  private composing: boolean = false;
  private visibleResults: number = 1;
  onPick: (id: string, query: string, memoryId: string) => void = () => {};
  onClose: () => void = () => {};
  @State private query: string = '';
  @State private entries: ConversationEntry[] = [];
  @State private sources: ConversationMemory[] = [];
  @State private showMemories: boolean = false;
  @State private questionCount: number = 0;
  @State private newestFirst: boolean = true;
  @State private limit: number = PAGE_SIZE;
  @State private loading: boolean = false;
  @State private error: string = '';
  private scroller: Scroller = new Scroller();
  private owner: string = '';

  aboutToAppear(): void {
    this.owner = this.app.active.id;
    this.showMemories = this.app.memorySearch && !this.focusMessages;
    this.query = this.app.memorySearch && this.focusMessages ? '' : this.app.searchQuery;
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
    this.refreshMemories();
  }

  private refreshMemories(): void {
    if (!this.owner || this.owner !== this.app.active.id || this.loading || this.error) { return; }
    this.sources = memorySources(this.app.active.records, this.saved);
    if (this.sources.length) {
      this.questionCount = this.app.active.records.reduce((n: number, item) => n + (item.role === 'user' ? 1 : 0), 0);
    }
    if (!this.sources.length) { this.showMemories = false; }
    this.filter(this.query);
  }

  private filter(query: string): void {
    this.query = query;
    if (this.loading || this.error) { return; }
    const entries = this.showMemories ? memoryEntries(this.sources, query) : conversationEntries(this.app.active.records, query);
    this.entries = this.newestFirst ? entries.reverse() : entries;
    this.resetPage();
  }

  private resetPage(): void {
    this.selected = 0;
    this.limit = PAGE_SIZE;
    if (this.entries.length) { this.scroller.scrollEdge(Edge.Top); }
  }

  private handleKey(event: KeyEvent): boolean {
    if (event.type !== KeyType.Down || this.composing) { return false; }
    if (event.keyCode === KeyCode.KEYCODE_ESCAPE) {
      event.stopPropagation();
      this.onClose();
      return true;
    }
    const step = resultStep(event, this.visibleResults);
    if (!step || !this.entries.length || this.loading || this.error) { return false; }
    this.searching = true;
    this.selected = Math.max(0, Math.min(this.entries.length - 1, this.selected + step));
    if (this.selected >= this.limit) { this.limit += PAGE_SIZE; }
    this.scroller.scrollToIndex(this.selected, false, ScrollAlign.AUTO);
    event.stopPropagation();
    return true;
  }

  private pick(item: ConversationEntry): void {
    if (this.owner !== this.app.active.id || !this.app.active.records.some((record) => record.id === item.id)) {
      this.onClose();
      return;
    }
    this.onPick(item.id, this.query.trim(), item.memory?.id || '');
  }

  private located(item: ConversationEntry): boolean {
    return this.app.searchMessageId === item.id && (!item.memory || item.memory.id === this.app.searchMemoryId);
  }

  @Builder
  section(memories: boolean) {
    Button({ type: ButtonType.Capsule }) {
      Row({ space: 4 }) {
        if (memories) {
          SymbolGlyph($r('sys.symbol.lightbulb')).fontSize(14)
            .fontColor([this.showMemories ? this.appearance.accent : $r('app.color.text_secondary')])
        }
        Text(memories ? t('记忆') : this.query.trim() ? t('消息') : t('提问'))
          .fontFamily(this.appearance.fontFamily).fontSize(13).minFontSize(11).maxFontSize(13).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
          .fontWeight(this.showMemories === memories ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(this.showMemories === memories ? this.appearance.accent : $r('app.color.text_secondary'))
        if (!this.query.trim() || this.showMemories === memories) {
          Text((this.showMemories === memories ? this.entries.length : memories ? this.sources.length : this.questionCount).toString())
            .fontSize(13).fontColor(this.showMemories === memories ? this.appearance.accent : $r('app.color.text_secondary'))
        }
      }
    }.id(memories ? 'conversation-memories' : 'conversation-messages').layoutWeight(1)
      .height(32).padding({ left: 5, right: 5 }).responseRegion({ x: 0, y: -5, width: '100%', height: 42 })
      .backgroundColor(Color.Transparent).hoverEffect(HoverEffect.Highlight)
      .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
      .accessibilitySelected(this.showMemories === memories)
      .accessibilityText(memories ? t('这段对话的记忆') : t('消息'))
      .onClick(() => {
        if (memories === this.showMemories) { return; }
        this.showMemories = memories;
        this.filter(this.query);
      })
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
  result(item: ConversationEntry, index: number) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: Space.md }) {
        Text(item.turn.toString().padStart(2, '0')).fontSize(13).fontWeight(FontWeight.Medium)
          .fontColor(item.question ? this.appearance.accent : $r('app.color.text_secondary'))
          .constraintSize({ minWidth: 32, minHeight: 30 }).textAlign(TextAlign.Center).padding({ left: 5, right: 5 })
          .borderRadius(Radius.sm).backgroundColor(item.question ?
            gradientColor(this.appearance.accent, 0.09) : $r('app.color.surface_variant'))
        Column({ space: 4 }) {
          if (item.memory) {
            Row({ space: 5 }) {
              SymbolGlyph(item.memory.automatic ? $r('sys.symbol.wand_and_stars') : $r('sys.symbol.pencil_tip'))
                .fontSize(12).fontColor([$r('app.color.text_secondary')])
              Text((item.memory.automatic ? t('自动提取') : t('手动添加')) + ' · ' +
                memoryLabel(this.app, item.memory.threadId, item.memory.projectId)).fontFamily(this.appearance.fontFamily)
                .fontSize(Font.caption).fontColor($r('app.color.text_secondary')).maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
            }.width('100%')
          } else if (this.query.trim()) {
            Text(item.question ? t('我的提问') : t('回答'))
              .fontFamily(this.appearance.fontFamily)
              .fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
          }
          Text() {
            Span(item.before)
            Span(item.match).fontColor(this.appearance.accent).fontWeight(FontWeight.Bold)
            Span(item.after)
          }.fontSize(15).fontFamily(this.appearance.fontFamily).fontColor($r('app.color.text_primary'))
            .lineHeight(22).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        if (this.located(item)) {
          SymbolGlyph($r('sys.symbol.checkmark')).fontSize(16).fontColor([this.appearance.accent])
            .accessibilityText(t('当前定位'))
        } else {
          chevronGlyph({ pointing: 'right', subtle: true })
        }
      }.padding({ left: Space.md, right: Space.md, top: this.desktop ? 9 : 13, bottom: this.desktop ? 9 : 13 }).width('100%')
    }.id(item.memory ? 'conversation-memory-' + item.memory.id : 'conversation-entry-' + item.id).width('100%').padding(0)
      .backgroundColor(this.searching && index === this.selected ? $r('app.color.selection') :
        this.located(item) ? gradientColor(this.appearance.accent, 0.08) : Color.Transparent)
      .animation(this.appearance.effectStrength > 0 ? { duration: Motion.desktop, curve: Motion.standard } : null)
      .hoverEffect(HoverEffect.Highlight)
      .accessibilitySelected(this.searching ? index === this.selected : this.located(item))
      .borderRadius(Radius.md).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
      .accessibilityText(t('第 {0} 轮', [item.turn]) + ' · ' + (item.question ? t('我的提问') : t('回答')) +
        ' · ' + item.before + item.match + item.after)
      .onClick(() => this.pick(item))
  }

  build() {
    Column() {
      Search({ value: this.query, placeholder: this.showMemories ? t('查找本对话保存的记忆') : t('查找提问和回答') }).id('conversation-search')
        .textFont({ family: this.appearance.fontFamily, size: 15 }).height(this.desktop ? 38 : 44).width('100%')
        .backgroundColor($r('app.color.surface')).borderRadius(this.desktop ? Radius.md : 22)
        .onFocus(() => { this.searching = this.desktop; })
        .onBlur(() => { this.searching = false; this.composing = false; })
        .onKeyEvent((event: KeyEvent) => this.handleKey(event))
        .onChange((value: string, preview?: PreviewText) => {
          this.composing = !!preview?.value;
          if (!this.composing) { this.filter(value); }
        })
        .onSubmit(() => { if (!this.composing && this.entries[this.selected]) { this.pick(this.entries[this.selected]); } })
      if (this.loading) {
        LoadingProgress().width(30).height(30).color(this.appearance.accent).margin({ top: 60 })
      } else if (this.error) {
        emptyState({ appearance: this.appearance, title: t('无法读取历史消息'), caption: this.error, actionLabel: t('重试'),
          onAction: () => this.load() })
      } else {
        Row() {
          if (this.sources.length) {
            Stack({ alignContent: Alignment.Start }) {
              Row().height(32).width('50%').borderRadius(16).hitTestBehavior(HitTestMode.None)
                .backgroundColor(gradientColor(this.appearance.accent, 0.11))
                .translate({ x: this.showMemories ? '100%' : '0%' })
                .animation(this.appearance.effectStrength > 0 ? { duration: Motion.medium, curve: Motion.thumb } : null)
              Row() {
                this.section(false)
                this.section(true)
              }.width('100%')
            }.width('61%').constraintSize({ maxWidth: 212 })
          } else {
            Text(this.query.trim() ? t('匹配消息') : t('我的提问')).fontSize(13).fontFamily(this.appearance.fontFamily)
              .fontColor($r('app.color.text_secondary')).maxLines(1)
            Text(this.entries.length.toString()).fontSize(13).fontColor(this.appearance.accent)
              .fontWeight(FontWeight.Medium).margin({ left: 6 })
          }
          Blank()
          if (this.entries.length > 1) { this.orderButton() }
        }.width('100%').constraintSize({ minHeight: 36 }).padding({ left: this.sources.length ? 0 : 10 })
          .margin({ top: 7, bottom: this.sources.length ? 7 : 3 })
        if (!this.entries.length) {
          emptyState({ appearance: this.appearance, title: this.showMemories ? t('没有匹配的记忆') : this.query.trim() ? t('没有匹配的消息') : t('暂无提问'),
            icon: $r('sys.symbol.magnifyingglass'), compact: true, actionLabel: this.query ? t('清空搜索') : '', onAction: () => this.filter('') })
        } else {
          Column() {
            List({ scroller: this.scroller }) {
              ForEach(this.entries.slice(0, this.limit), (item: ConversationEntry, index: number) => {
                ListItem() { this.result(item, index) }
              }, (item: ConversationEntry, index: number) => index + ':' + (item.memory ? 'm:' + item.memory.id + ':' + item.memory.updatedAt : 'c:' + item.id) + ':' + this.query)
            }.id('conversation-results').width('100%').constraintSize({ maxHeight: '100%' }).scrollBar(BarState.Auto)
              .divider({ strokeWidth: 0.5, color: $r('app.color.divider'), startMargin: 56, endMargin: Space.md })
              .backgroundColor($r('app.color.surface')).borderRadius(Radius.lg).clip(true)
              .onScrollIndex((first: number, last: number) => { this.visibleResults = Math.max(1, last - first + 1); })
              .onReachEnd(() => { if (this.limit < this.entries.length) { this.limit += PAGE_SIZE; } })
          }.width('100%').layoutWeight(1)
        }
      }
    }.width('100%').height('100%').padding({ left: Space.page, right: Space.page, top: 6, bottom: this.bottomInset })
  }
}

@Component
export struct MessageLocationBar {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink app: ChatViewModel;
  @Prop @Watch('refresh') query: string = '';
  @Prop @Watch('refresh') owner: string = '';
  @Prop @Watch('refresh') byMemory: boolean = false;
  @Prop @Watch('savedChanged') saved: MemoryEntry[] = [];
  @Prop messageId: string = '';
  onOpen: () => void = () => {};
  onLocate: () => void = () => {};
  onDismiss: () => void = () => {};
  @State private matches: string[] = [];
  private memoryTargets: Map<string, string> = new Map();

  aboutToAppear(): void { this.refresh(); }

  private savedChanged(): void { if (this.byMemory) { this.refresh(); } }

  private refresh(): void {
    const records = this.app.active.records;
    this.memoryTargets.clear();
    if (this.byMemory) {
      // The arrows visit each source once. Within a source, prefer the latest
      // matching note, never an unrelated newer note attached to the same reply.
      for (const row of memoryEntries(memorySources(records, this.saved), this.query)) {
        if (row.memory) { this.memoryTargets.set(row.id, row.memory.id); }
      }
      this.matches = Array.from(this.memoryTargets.keys());
      return;
    }
    this.matches = this.query ? conversationEntries(records, this.query).map((item) => item.id) :
      records.filter((item) => item.role === 'user').map((item) => item.id);
  }

  private move(delta: number): void {
    const index = this.matches.indexOf(this.messageId);
    if (index < 0 || this.app.active.id !== this.owner) { return; }
    const target = this.matches[(index + delta + this.matches.length) % this.matches.length];
    if (!this.app.active.records.some((item) => item.id === target)) { this.refresh(); return; }
    this.app.revealMessage(target, this.query, this.memoryTargets.get(target) || '');
  }

  build() {
    Row() {
      Button({ type: ButtonType.Capsule }) {
        Row({ space: 6 }) {
          SymbolGlyph(this.byMemory ? $r('sys.symbol.lightbulb') : this.query ? $r('sys.symbol.magnifyingglass') : $r('sys.symbol.list_bullet'))
            .fontSize(15).fontColor([this.appearance.accent])
          Text(this.query || (this.byMemory ? t('记忆来源') : t('目录'))).fontFamily(this.appearance.fontFamily).fontSize(Font.small)
            .minFontSize(11).maxFontSize(Font.small)
            .fontColor(this.appearance.accent).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
        }.width('100%')
      }.id('conversation-reopen').layoutWeight(1).height(38).padding({ left: 10, right: 4 })
        .backgroundColor(Color.Transparent).onClick(this.onOpen)
      if (this.matches.length > 1 && this.matches.includes(this.messageId)) {
        Text((this.matches.indexOf(this.messageId) + 1).toString() + ' / ' + this.matches.length)
          .fontSize(Font.caption).fontColor($r('app.color.text_secondary')).margin({ right: 4 })
        IconButton({ chevron: 'up', ghost: true, diameter: 36, compId: 'conversation-previous',
          label: this.byMemory ? t('上一处记忆来源') : this.query ? t('上一条匹配消息') : t('上一个提问'), onTap: () => this.move(-1) })
        IconButton({ chevron: 'down', ghost: true, diameter: 36, compId: 'conversation-next',
          label: this.byMemory ? t('下一处记忆来源') : this.query ? t('下一条匹配消息') : t('下一个提问'), onTap: () => this.move(1) })
      }
      Button(t('定位')).id('conversation-locate').height(38).padding({ left: 9, right: 9 }).fontFamily(this.appearance.fontFamily)
        .backgroundColor(Color.Transparent).fontSize(Font.small).fontColor(this.appearance.accent).onClick(this.onLocate)
      IconButton({ icon: $r('sys.symbol.xmark'), ghost: true, iconSize: 14, diameter: 38, label: t('关闭定位'),
        compId: 'conversation-dismiss', onTap: this.onDismiss })
    }.width('100%').padding(3).borderRadius(22).backgroundColor($r('app.color.surface'))
  }
}
