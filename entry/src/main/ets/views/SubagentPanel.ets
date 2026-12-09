import { AppearanceStyle } from '../common/AppearanceStyle';
import { Btn, Font, Radius, Space } from '../common/Theme';
import { t } from '../model/I18n';
import { SharedTask, SharedTaskStatus } from '../model/Subagent';
import { ChatViewModel, ThreadViewModel } from '../viewmodel/ChatViewModel';

@Component
export struct SubagentPanel {
  @ObjectLink app: ChatViewModel;
  @ObjectLink thread: ThreadViewModel;
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @State private open: boolean = false;

  private root(): ThreadViewModel {
    return this.app.threads.find((item) => item.id === this.thread.subagent?.rootId) ?? this.thread;
  }

  private members(): ThreadViewModel[] {
    const rootId = this.root().id;
    return this.app.threads.filter((member) => member.subagent?.rootId === rootId);
  }

  private memberName(member: ThreadViewModel): string {
    const parent = this.app.threads.find((item) => item.id === member.parentThreadId);
    const name = member.subagent?.name ?? member.displayTitle;
    return parent?.subagent ? this.memberName(parent) + '/' + name : name;
  }

  private tasks(): SharedTask[] {
    return this.root().teamEnabled ? this.root().sharedTasks.filter((task) => task.status !== 'deleted') : [];
  }

  private status(value: SharedTaskStatus): string {
    switch (value) {
      case 'completed': return t('已完成');
      case 'in_progress': return t('正在执行');
      default: return t('等待执行');
    }
  }

  @Builder
  content() {
    Scroll() {
      Column({ space: Space.sm }) {
        ForEach(this.members(), (member: ThreadViewModel) => {
          Button({ type: ButtonType.Normal }) {
            Row({ space: Space.sm }) {
              Text(this.memberName(member)).layoutWeight(1).textAlign(TextAlign.Start)
                .fontSize(Font.small).fontColor($r('app.color.text_primary'))
              Text(this.app.runningThreadIds.includes(member.id) ? t('正在执行') : t('空闲'))
                .fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
            }.width('100%').padding({ left: Space.md, right: Space.md })
          }.id('subagent-open-' + member.id).width('100%').height(44).borderRadius(Radius.md)
            .backgroundColor($r('app.color.surface_variant')).enabled(this.app.canNavigate)
            .onClick(async () => { if (await this.app.selectThread(member.id)) { this.open = false; } })
        }, (member: ThreadViewModel) => member.id)
        if (this.root().teamEnabled) {
          if (this.members().length > 0) {
            Text(t('共享任务板')).fontSize(Font.small).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
          }
          if (!this.tasks().length) { Text(t('暂无团队任务')).fontSize(Font.caption).fontColor($r('app.color.text_secondary')) }
          ForEach(this.tasks(), (task: SharedTask) => {
            Row({ space: Space.sm }) {
              Text(task.title).layoutWeight(1).fontSize(Font.small).fontColor($r('app.color.text_primary'))
              Text(this.status(task.status)).fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
            }.width('100%').constraintSize({ minHeight: 36 })
          }, (task: SharedTask) => task.id + ':' + task.revision)
        }
      }.width('100%').alignItems(HorizontalAlign.Start).padding(Space.lg)
    }.width('100%')
  }

  build() {
    Row({ space: Space.sm }) {
      if (this.thread.subagent) {
        Button(t('返回主会话')).fontFamily(this.appearance.fontFamily).attributeModifier(Btn.textSmall)
          .enabled(this.app.canNavigate).onClick(() => { this.app.selectThread(this.thread.subagent!.rootId); })
      }
      Button(this.root().subagentIds.length > 0 ? t('子智能体') + ' · ' + this.members().length : t('共享任务板'))
        .id('open-subagent-panel').fontFamily(this.appearance.fontFamily).attributeModifier(Btn.textSmall)
        .onClick(() => { this.open = true; })
        .bindSheet($$this.open, this.content(), {
          title: { title: this.root().subagentIds.length > 0 ? t('子智能体') : t('共享任务板') },
          detents: [SheetSize.MEDIUM, SheetSize.LARGE], dragBar: true, backgroundColor: $r('app.color.page_background')
        })
    }.width('100%')
  }
}
