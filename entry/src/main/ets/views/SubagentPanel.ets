import { AppearanceStyle } from '../common/AppearanceStyle';
import { Chevron } from '../common/Chevron';
import { Btn, Font, Radius, Space } from '../common/Theme';
import { t } from '../model/I18n';
import { SharedTask, taskReady } from '../model/Subagent';
import { ChatViewModel, ThreadViewModel } from '../viewmodel/ChatViewModel';

const FOLD_LIMIT: number = 5;

type CollaborationState = 'pending' | 'active' | 'done' | 'blocked' | 'history';

interface MemberRow {
  thread: ThreadViewModel;
  depth: number;
}

@Component
export struct SubagentPanel {
  @ObjectLink app: ChatViewModel;
  @ObjectLink thread: ThreadViewModel;
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @State private open: boolean = false;
  @State private expandedTask: string = '';
  @State private expandedMembers: string[] = [];
  @State private allTasks: boolean = false;
  @State private allMembers: boolean = false;

  private root(): ThreadViewModel {
    return this.app.threads.find((item) => item.id === this.thread.subagent?.rootId) ?? this.thread;
  }

  private children(parent: ThreadViewModel): ThreadViewModel[] {
    const running = this.app.runningThreadIds;
    return this.app.threads.filter((member) => parent.subagentIds.includes(member.id))
      .sort((left, right) => Number(running.includes(right.id)) - Number(running.includes(left.id)) ||
        right.updatedAt - left.updatedAt);
  }

  private memberRows(members: ThreadViewModel[], depth: number = 0): MemberRow[] {
    const rows: MemberRow[] = [];
    for (const member of members) {
      rows.push({ thread: member, depth });
      if (this.expandedMembers.includes(member.id)) {
        rows.push(...this.memberRows(this.children(member), depth + 1));
      }
    }
    return rows;
  }

  private memberName(member: ThreadViewModel): string {
    return member.subagent?.mode === 'history' ? member.displayTitle : member.subagent?.name ?? member.displayTitle;
  }

  private ownerPath(member: ThreadViewModel): string {
    const parent = this.app.threads.find((item) => item.id === member.parentThreadId);
    return parent?.subagent ? this.ownerPath(parent) + '/' + this.memberName(member) : this.memberName(member);
  }

  private ownerName(task: SharedTask): string {
    if (!task.ownerId) { return t('未分配'); }
    if (task.ownerId === this.root().id) { return t('主会话助手'); }
    const member = this.app.threads.find((item) => item.id === task.ownerId);
    return member ? this.ownerPath(member) : task.ownerId;
  }

  private tasks(): SharedTask[] {
    return this.root().visibleSharedTasks;
  }

  private orderedTasks(tasks: SharedTask[]): SharedTask[] {
    return tasks.filter((task) => task.status === 'in_progress')
      .concat(tasks.filter((task) => task.status === 'pending'), tasks.filter((task) => task.status === 'completed').reverse());
  }

  private panelLabel(): string {
    const taskCount = this.tasks().length;
    return taskCount > 0 ? t('共享任务板') + ' · ' + taskCount : t('子智能体') + ' · ' + this.root().subagentIds.length;
  }

  private taskState(task: SharedTask): CollaborationState {
    if (task.status === 'completed') { return 'done'; }
    if (task.status === 'in_progress') { return 'active'; }
    return taskReady(task, this.root().sharedTasks) ? 'pending' : 'blocked';
  }

  private taskStatus(task: SharedTask): string {
    switch (this.taskState(task)) {
      case 'done': return t('已完成');
      case 'active': return t('执行中');
      case 'blocked': return t('依赖未完成');
      default: return t('等待执行');
    }
  }

  private taskProgress(tasks: SharedTask[]): string {
    const done = tasks.filter((task) => task.status === 'completed').length;
    const active = tasks.filter((task) => task.status === 'in_progress').length;
    const pending = tasks.length - done - active;
    return [
      done > 0 ? t('{0} 项已完成', [String(done)]) : '',
      active > 0 ? t('{0} 项执行中', [String(active)]) : '',
      pending > 0 ? t('{0} 项等待执行', [String(pending)]) : ''
    ].filter((label) => label.length > 0).join(' · ');
  }

  private memberState(member: ThreadViewModel): CollaborationState {
    if (member.archived) { return 'history'; }
    return this.app.runningThreadIds.includes(member.id) ? 'active' : 'pending';
  }

  private memberStatus(member: ThreadViewModel): string {
    switch (this.memberState(member)) {
      case 'history': return t('只读');
      case 'active': return t('执行中');
      default: return t('空闲');
    }
  }

  private memberProgress(members: ThreadViewModel[]): string {
    const running = members.filter((member) => this.memberState(member) === 'active').length;
    const total = t('{0} 个子智能体', [String(members.length)]);
    return running > 0 ? total + ' · ' + t('{0} 个执行中', [String(running)]) : total;
  }

  private shownCount(count: number, expanded: boolean): number {
    return expanded || count <= FOLD_LIMIT + 1 ? count : FOLD_LIMIT;
  }

  private shownTasks(): SharedTask[] {
    const tasks = this.tasks();
    return this.orderedTasks(tasks).slice(0, this.shownCount(tasks.length, this.allTasks));
  }

  private shownMembers(): MemberRow[] {
    const members = this.children(this.root());
    return this.memberRows(members.slice(0, this.shownCount(members.length, this.allMembers)));
  }

  private taskDependencies(task: SharedTask): string {
    const tasks = this.root().sharedTasks;
    return t('依赖任务：{0}', [task.dependencies.map((id) => tasks.find((item) => item.id === id)?.title ?? id).join(' · ')]);
  }

  private foldLabel(isTaskSection: boolean): string {
    if (isTaskSection) {
      return this.allTasks ? t('收起') : t('再显示 {0} 项任务', [String(this.tasks().length - FOLD_LIMIT)]);
    }
    return this.allMembers ? t('收起') :
      t('再显示 {0} 个子智能体', [String(this.root().subagentIds.length - FOLD_LIMIT)]);
  }

  private toggleBranch(id: string): void {
    this.expandedMembers = this.expandedMembers.includes(id) ?
      this.expandedMembers.filter((member) => member !== id) : this.expandedMembers.concat(id);
  }

  private stateIcon(state: CollaborationState): Resource {
    switch (state) {
      case 'done': return $r('sys.symbol.checkmark_circle_fill');
      case 'blocked': return $r('sys.symbol.exclamationmark_circle');
      case 'active': return $r('sys.symbol.clock');
      case 'history': return $r('sys.symbol.archivebox');
      default: return $r('sys.symbol.circle');
    }
  }

  private stateColor(state: CollaborationState): ResourceColor {
    if (state === 'active' || state === 'done') { return this.appearance.accent; }
    return state === 'blocked' ? $r('app.color.warning') : $r('app.color.text_tertiary');
  }

  @Builder
  stateGlyph(readState: () => CollaborationState) {
    SymbolGlyph(this.stateIcon(readState()))
      .fontSize(16).width(18).flexShrink(0).accessibilityLevel('no')
      .fontColor([this.stateColor(readState())])
  }

  @Builder
  sectionHeader(isTaskSection: boolean) {
    Column({ space: Space.xs }) {
      Text(isTaskSection ? t('共享任务板') : t('子智能体'))
        .fontFamily(this.appearance.fontFamily).fontSize(Font.body).fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
      Text(isTaskSection ? this.taskProgress(this.tasks()) : this.memberProgress(this.children(this.root())))
        .fontFamily(this.appearance.fontFamily).fontSize(Font.caption)
        .fontColor($r('app.color.text_secondary'))
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  listFold(isTaskSection: boolean) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: Space.sm }) {
        Text(this.foldLabel(isTaskSection)).fontFamily(this.appearance.fontFamily).fontSize(Font.small).fontColor(this.appearance.accent)
        Chevron({ pointing: (isTaskSection ? this.allTasks : this.allMembers) ? 'up' : 'down',
          tint: this.appearance.accent, subtle: true })
      }.width('100%').padding({ left: Space.md, right: Space.md })
    }.id(isTaskSection ? 'shared-task-fold' : 'subagent-fold').width('100%').height(48).backgroundColor(Color.Transparent)
      .hoverEffect(HoverEffect.Highlight).onClick(() => {
        if (isTaskSection) { this.allTasks = !this.allTasks; } else { this.allMembers = !this.allMembers; }
      })
  }

  @Builder
  detailLine(readValue: () => string) {
    Text(readValue()).fontFamily(this.appearance.fontFamily).fontSize(Font.small).lineHeight(21).width('100%')
      .fontColor($r('app.color.text_secondary')).copyOption(CopyOptions.LocalDevice)
  }

  @Builder
  taskRow(task: SharedTask) {
    Column() {
      Button({ type: ButtonType.Normal }) {
        Row({ space: Space.sm }) {
          this.stateGlyph(() => this.taskState(task))
          Text(task.title).layoutWeight(1).fontFamily(this.appearance.fontFamily).fontSize(Font.small)
            .maxLines(this.expandedTask === task.id ? 10 : 1).textOverflow({ overflow: TextOverflow.Ellipsis })
            .fontColor($r('app.color.text_primary'))
          Text(this.taskStatus(task)).fontFamily(this.appearance.fontFamily).fontSize(Font.caption)
            .fontColor(this.taskState(task) === 'blocked' ? $r('app.color.warning') : $r('app.color.text_secondary'))
          Chevron({ pointing: this.expandedTask === task.id ? 'up' : 'down', subtle: true })
        }.width('100%').constraintSize({ minHeight: 48 }).padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
      }.id('shared-task-' + task.id).width('100%').backgroundColor(Color.Transparent)
        .hoverEffect(HoverEffect.Highlight)
        .accessibilityText(task.title + '，' + this.taskStatus(task) + '，' + (this.expandedTask === task.id ? t('收起') : t('展开')))
        .onClick(() => { this.expandedTask = this.expandedTask === task.id ? '' : task.id; })
      if (this.expandedTask === task.id) {
        Column({ space: Space.xs }) {
          if (task.details) { this.detailLine(() => task.details) }
          this.detailLine(() => t('负责人：{0}', [this.ownerName(task)]))
          if (task.dependencies.length > 0) {
            this.detailLine(() => this.taskDependencies(task))
          }
        }.id('shared-task-details-' + task.id).width('100%')
          .padding({ left: 38, right: Space.md, bottom: Space.md })
      }
    }.width('100%')
  }

  @Builder
  memberRow(row: MemberRow) {
    Row() {
      Button({ type: ButtonType.Normal }) {
        Row({ space: Space.sm }) {
          this.stateGlyph(() => this.memberState(row.thread))
          Text(this.memberName(row.thread)).layoutWeight(1).fontFamily(this.appearance.fontFamily).fontSize(Font.small)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor($r('app.color.text_primary'))
          Text(this.memberStatus(row.thread)).fontFamily(this.appearance.fontFamily).fontSize(Font.caption)
            .fontColor($r('app.color.text_secondary'))
          Chevron({ pointing: 'right', subtle: true })
        }.width('100%').padding({ left: Space.md, right: Space.md })
      }.id('subagent-open-' + row.thread.id).layoutWeight(1).height(48).backgroundColor(Color.Transparent)
        .hoverEffect(HoverEffect.Highlight).enabled(this.app.canNavigate)
        .accessibilityText(this.memberName(row.thread) + '，' + this.memberStatus(row.thread))
        .onClick(async () => { if (await this.app.selectThread(row.thread.id)) { this.open = false; } })
      if (row.thread.subagentIds.length > 0) {
        Button({ type: ButtonType.Normal }) {
          Chevron({ pointing: this.expandedMembers.includes(row.thread.id) ? 'up' : 'down', subtle: true })
        }.id('subagent-branch-' + row.thread.id).width(48).height(48).backgroundColor(Color.Transparent)
          .hoverEffect(HoverEffect.Highlight)
          .accessibilityText((this.expandedMembers.includes(row.thread.id) ?
            t('收起 {0} 的子智能体', [this.memberName(row.thread)]) : t('展开 {0} 的子智能体', [this.memberName(row.thread)])))
          .onClick(() => this.toggleBranch(row.thread.id))
      }
    }.width('100%').padding({ left: Math.min(row.depth, 3) * Space.lg })
  }

  @Builder
  taskSection() {
    Column({ space: Space.sm }) {
      this.sectionHeader(true)
      Column() {
        ForEach(this.shownTasks(), (task: SharedTask) => {
          this.taskRow(task)
        }, (task: SharedTask) => task.id + ':' + task.revision + ':' + this.taskState(task))
        if (this.tasks().length > FOLD_LIMIT + 1) {
          this.listFold(true)
        }
      }.width('100%').borderRadius(Radius.md).clip(true).backgroundColor($r('app.color.surface'))
    }.width('100%')
  }

  @Builder
  memberSection() {
    Column({ space: Space.sm }) {
      this.sectionHeader(false)
      Column() {
        ForEach(this.shownMembers(), (row: MemberRow) => {
          this.memberRow(row)
        }, (row: MemberRow) => row.thread.id)
        if (this.root().subagentIds.length > FOLD_LIMIT + 1) {
          this.listFold(false)
        }
      }.width('100%').borderRadius(Radius.md).clip(true).backgroundColor($r('app.color.surface'))
    }.width('100%')
  }

  @Builder
  content() {
    Scroll() {
      Column({ space: Space.xl }) {
        if (this.tasks().length > 0) { this.taskSection() }
        if (this.root().subagentIds.length > 0) { this.memberSection() }
      }.width('100%').alignItems(HorizontalAlign.Start).padding(Space.lg)
    }.width('100%')
  }

  build() {
    Row({ space: Space.sm }) {
      if (this.thread.subagent) {
        Button(t('返回主会话')).fontFamily(this.appearance.fontFamily).attributeModifier(Btn.textSmall)
          .enabled(this.app.canNavigate).onClick(() => { this.app.selectThread(this.thread.subagent!.rootId); })
      }
      if (this.tasks().length > 0 || this.root().subagentIds.length > 0) {
        Button(this.panelLabel())
          .id('open-subagent-panel').fontFamily(this.appearance.fontFamily).attributeModifier(Btn.textSmall)
          .onClick(() => {
            this.expandedTask = '';
            this.expandedMembers = [];
            this.allTasks = false;
            this.allMembers = false;
            this.open = true;
          })
          .bindSheet($$this.open, this.content(), {
            title: { title: t('会话协作') }, radius: Radius.sheet,
            detents: [SheetSize.MEDIUM, SheetSize.LARGE], dragBar: true, backgroundColor: $r('app.color.page_background')
          })
      }
    }.width('100%')
  }
}
