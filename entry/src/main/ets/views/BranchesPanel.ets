import { AppearanceStyle } from '../common/AppearanceStyle';
import { t } from '../model/I18n';
import { ChatViewModel, ThreadViewModel } from '../viewmodel/ChatViewModel';
import { BranchRow } from '../viewmodel/ThreadIndex';
import { Btn, Font, Radius, Space, shortTime } from '../common/Theme';
import { emptyState, iconBadge, statusTag } from '../common/Widgets';

const INDENT: number = 20;

// Conversation family tree: only threads that have a parent or children are listed, roots first, depth-first.
@Component
export struct BranchesPanel {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink app: ChatViewModel;
  onSelected: () => void = () => {};
  private async open(thread: ThreadViewModel): Promise<void> {
    if (await this.app.selectThread(thread.id)) { this.onSelected(); }
  }

  @Builder
  row(thread: ThreadViewModel, depth: number) {
    Row() {
      if (depth > 0) {
        Column().width((depth - 1) * INDENT + 8)
        Column().width(12).height(30).margin({ right: 4, bottom: 30 })
          .border({ width: { left: 1.5, bottom: 1.5 }, color: $r('app.color.divider') }).borderRadius({ bottomLeft: 8 })
      }
      Row({ space: Space.md }) {
        iconBadge({ appearance: this.appearance, diameter: 36, icon: $r('sys.symbol.ellipsis_message'),
          animatedIcon: thread.parentThreadId ? 'branch' : undefined,
          tint: thread.id === this.app.active.id ? this.appearance.accent : $r('app.color.text_secondary'),
          fill: thread.id === this.app.active.id ? this.appearance.accentContainer : $r('app.color.surface_variant') })
        Column({ space: 4 }) {
          Text(thread.displayTitle).fontFamily(this.appearance.fontFamily).fontSize(15).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            .fontWeight(thread.id === this.app.active.id ? FontWeight.Medium : FontWeight.Normal)
            .fontColor($r('app.color.text_primary'))
          Row({ space: 6 }) {
            if (thread.id === this.app.active.id) { statusTag({ appearance: this.appearance, text: t("当前"), strong: true }) }
            if (thread.archived) { statusTag({ appearance: this.appearance, text: t("已归档") }) }
            Text((thread.historySize ?? thread.records.length) + t(" 条消息 · ") + shortTime(thread.updatedAt)).fontFamily(this.appearance.fontFamily).fontSize(Font.caption).maxLines(1)
              .fontColor($r('app.color.text_tertiary'))
          }
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        if (thread.parentThreadId && thread.parentMessageId && this.app.threadIndex.get(thread.parentThreadId)) {
          Button(t("起点")).fontFamily(this.appearance.fontFamily).attributeModifier(Btn.textSmall).padding({ left: 10, right: 10 })
            .accessibilityText(t("回到分支起点消息"))
            .onClick(async () => {
              if (await this.app.openMessage(thread.parentThreadId || '', thread.parentMessageId || '')) { this.onSelected(); }
            })
        }
      }
      .layoutWeight(1).padding({ left: Space.md, right: 4, top: 10, bottom: 10 }).borderRadius(Radius.md)
      .backgroundColor($r('app.color.surface'))
      .border({ width: thread.id === this.app.active.id ? 1 : 0, color: this.appearance.accentContainer })
      .stateStyles({ pressed: { .opacity(0.7) }, normal: { .opacity(1) } })
      .onClick(() => this.open(thread))
    }.width('100%').alignItems(VerticalAlign.Center)
  }

  build() {
    List({ space: Space.sm }) {
      if (this.app.threadIndex.branches().length === 0) {
        ListItem() {
          emptyState({ appearance: this.appearance, animatedIcon: 'branch', title: t("还没有分支"),
            caption: t("长按任意消息，选择“从这里创建分支”，即可在不影响原对话的情况下尝试另一种方向。") })
        }
      }
      ForEach(this.app.threadIndex.branches(), (row: BranchRow, index: number) => {
        ListItem() { this.row(row.thread, row.depth) }
          .margin({ top: index > 0 && !row.thread.parentThreadId ? Space.lg : 0 })
      }, (row: BranchRow) => row.thread.id + ':' + row.depth + ':' + row.thread.title + ':' + row.thread.updatedAt +
        ':' + (row.thread.id === this.app.active.id))
    }.padding({ left: Space.page, right: Space.page, top: Space.sm }).width('100%').height('100%')
    .scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring).contentEndOffset(Space.xl)
  }
}
