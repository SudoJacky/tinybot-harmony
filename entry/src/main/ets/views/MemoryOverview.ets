import { AppearanceStyle } from '../common/AppearanceStyle';
import { chevronGlyph } from '../common/Chevron';
import { Font, Motion, Radius, Space, gradientColor, shortTime } from '../common/Theme';
import { noticeBanner } from '../common/Widgets';
import { t } from '../model/I18n';
import { MEMORY_CHAR_LIMIT, memoryCharacters } from '../model/MemoryMaintenance';
import { ChatViewModel } from '../viewmodel/ChatViewModel';

@Component
struct MemoryIllustration {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @State private open: boolean = false;
  @Prop reviewing: boolean = false;
  @Prop desktop: boolean = false;

  build() {
    Stack() {
      Image($r('app.media.memory_book')).width('100%').height('100%').objectFit(ImageFit.Contain)
      Image($r('app.media.memory_sprout')).width('100%').height('100%').objectFit(ImageFit.Contain)
        .scale({ x: this.open ? 1 : 0.74, y: this.open ? 1 : 0.35, centerY: '65%' })
        .rotate({ angle: this.appearance.effectStrength === 0 ? 0 : this.reviewing ? 7 : this.open ? 0 : -12, centerY: '65%' })
        .opacity(this.open ? 1 : 0)
        .animation({ duration: this.appearance.effectStrength === 0 ? 0 : 480, curve: Motion.enter })
    }.width(this.desktop ? 108 : 126).height(this.desktop ? 76 : 87).hitTestBehavior(HitTestMode.None).accessibilityLevel('no-hide-descendants')
    .onAppear(() => { this.open = true; })
  }
}

@Component
export struct MemoryOverview {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink app: ChatViewModel;
  @Prop desktop: boolean = false;
  @State private expanded: boolean = false;

  private reviewEnabled(): boolean {
    const options = this.app.productivity.options;
    return options?.autoMemory !== false && !options?.readOnly;
  }

  private reviewSummary(): string {
    const review = this.app.latestMemoryReview?.memoryReview;
    if (!review) { return ''; }
    if (review.error) { return t('整理未完成'); }
    if (review.added && !review.updated && !review.removed) { return t('新增 {0} 条', [review.added]); }
    const changes = review.added + review.updated + review.removed;
    return changes ? t('变动 {0} 条', [changes]) : t('无变化');
  }

  private toggleDetails(): void {
    this.getUIContext().animateTo({ duration: this.appearance.effectStrength > 0 ? Motion.medium : 0,
      curve: Motion.standard }, () => { this.expanded = !this.expanded; });
  }

  @Builder
  overview() {
    Row() {
      Column({ space: 4 }) {
        Text(t('长期记忆')).fontFamily(this.appearance.fontFamily).fontSize(14).fontWeight(FontWeight.Medium)
          .fontColor(this.appearance.onAccentContainer)
        Row({ space: 6 }) {
          Text(String(this.app.productivity.memories.length)).fontFamily(this.appearance.fontFamily)
            .fontSize(34).fontWeight(FontWeight.Bold).fontColor($r('app.color.text_primary'))
          Text(t('/ 100 条')).fontFamily(this.appearance.fontFamily).fontSize(14)
            .fontColor($r('app.color.text_secondary')).margin({ bottom: 5 })
        }.alignItems(VerticalAlign.Bottom)
        Text(t('{0} / {1} 字符', [memoryCharacters(this.app.productivity.memories), MEMORY_CHAR_LIMIT]))
          .fontFamily(this.appearance.fontFamily).fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
      }.layoutWeight(1).alignItems(HorizontalAlign.Start).accessibilityGroup(true).id('memory-capacity')
      MemoryIllustration({ reviewing: this.app.memoryReviewRunning, desktop: this.desktop })
    }.width('100%').padding({ left: 18, right: 12, top: 12, bottom: 10 })
  }

  @Builder
  queue() {
    Row({ space: 8 }) {
      if (this.app.memoryReviewRunning && this.appearance.effectStrength > 0) {
        LoadingProgress().width(16).height(16).color(this.appearance.accent)
      } else {
        SymbolGlyph($r('sys.symbol.clock')).fontSize(16).fontColor([this.appearance.accent])
      }
      Text(this.app.memoryReviewRunning ? t('整理记忆中') : t('待整理 {0} 轮', [this.app.pendingMemoryCount]))
        .fontFamily(this.appearance.fontFamily).fontSize(13).layoutWeight(1).fontColor($r('app.color.text_primary'))
      if (!this.app.memoryReviewRunning) {
        if (this.reviewEnabled()) {
          Button(t('立即整理')).type(ButtonType.Capsule).height(34).fontSize(13).fontWeight(FontWeight.Medium)
            .backgroundColor(this.appearance.accent).fontColor(this.appearance.onAccent).fontFamily(this.appearance.fontFamily)
            .padding({ left: 14, right: 14 }).id('review-memory-now').enabled(!this.app.sharedBusy)
            .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null).onClick(() => this.app.reviewMemoriesNow())
        } else {
          Text(t('已暂停')).fontSize(13).fontColor($r('app.color.text_secondary'))
        }
      }
    }.width('100%').constraintSize({ minHeight: 46 }).padding({ left: 16, right: 12 }).id('memory-review-queue')
  }

  @Builder
  history() {
    Column() {
      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.wand_and_stars')).fontSize(16).fontColor([this.appearance.accent])
        Text(t('最近整理')).fontFamily(this.appearance.fontFamily).fontSize(13).fontColor($r('app.color.text_primary'))
        Text(shortTime(this.app.latestMemoryReview?.memoryReview?.updatedAt || 0)).fontSize(12)
          .fontColor($r('app.color.text_secondary')).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.reviewSummary()).fontFamily(this.appearance.fontFamily).fontSize(13)
          .fontColor(this.app.latestMemoryReview?.memoryReview?.error ? $r('app.color.danger') : this.appearance.accent)
        chevronGlyph({ pointing: 'down', tint: $r('app.color.text_secondary'), subtle: true, angle: this.expanded ? 180 : 0 })
      }.id('memory-review-details').width('100%').constraintSize({ minHeight: 44 }).accessibilityGroup(true)
      .focusable(true).hoverEffect(this.desktop ? HoverEffect.Highlight : HoverEffect.None).borderRadius(Radius.sm)
      .onClick(() => this.toggleDetails())
      if (this.expanded) {
        Column({ space: 5 }) {
          Text(this.app.latestMemoryReview?.displayTitle || '').fontSize(14).fontWeight(FontWeight.Medium)
            .fontFamily(this.appearance.fontFamily).fontColor($r('app.color.text_primary')).maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (!this.app.latestMemoryReview?.memoryReview?.error) {
            Text(t('最近整理：新增 {0}，更新 {1}，删除 {2}，重复 {3}。',
              [this.app.latestMemoryReview?.memoryReview?.added || 0, this.app.latestMemoryReview?.memoryReview?.updated || 0,
                this.app.latestMemoryReview?.memoryReview?.removed || 0, this.app.latestMemoryReview?.memoryReview?.duplicates || 0]))
              .fontFamily(this.appearance.fontFamily).fontSize(13).lineHeight(20).fontColor($r('app.color.text_secondary'))
          }
        }.width('100%').alignItems(HorizontalAlign.Start).padding({ bottom: Space.md })
        .transition(this.appearance.effectStrength > 0 ? TransitionEffect.OPACITY : TransitionEffect.IDENTITY)
      }
      if (this.app.latestMemoryReview?.memoryReview?.error) {
        noticeBanner({ appearance: this.appearance, text: this.app.latestMemoryReview?.memoryReview?.error || '',
          compId: 'memory-review-error', margin: { bottom: Space.md } })
      }
    }.width('100%').padding({ left: 16, right: 16 })
  }

  build() {
    Column() {
      this.overview()
      if (this.app.pendingMemoryCount > 0 || this.app.memoryReviewRunning) {
        Divider().color(gradientColor(this.appearance.accent, 0.14)).width('90%')
        this.queue()
      }
      if (this.app.latestMemoryReview?.memoryReview) {
        Divider().color(gradientColor(this.appearance.accent, 0.14)).width('90%')
        this.history()
      }
    }.width('100%').borderRadius(Radius.xl).backgroundColor($r('app.color.surface'))
    .linearGradient({ angle: 115, colors: [[gradientColor(this.appearance.accent, 0.04), 0],
      [gradientColor(this.appearance.accent, 0.14), 1]] })
    .border({ width: 0.5, color: gradientColor(this.appearance.accent, 0.14) })
    .clip(true)
  }
}
