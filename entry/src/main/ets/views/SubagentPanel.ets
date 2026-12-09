import { AppearanceStyle } from '../common/AppearanceStyle';
import { Chevron } from '../common/Chevron';
import { Btn, Font, Motion, Radius, Space } from '../common/Theme';
import { t } from '../model/I18n';
import { SharedTask, SharedTaskStatus, taskReady } from '../model/Subagent';
import { ChatViewModel, ThreadViewModel } from '../viewmodel/ChatViewModel';

const FOLD_LIMIT: number = 5;
const MEMBER_ROW_HEIGHT: number = 52;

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

  private members(): ThreadViewModel[] {
    const rootId = this.root().id;
    return this.app.threads.filter((member) => member.subagent?.rootId === rootId);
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
    return taskCount > 0 ? t('共享任务板') + ' · ' + taskCount : t('子智能体') + ' · ' + this.members().length;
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

  private taskCount(status: SharedTaskStatus): number {
    return this.root().sharedTasks.filter((task) => task.status === status).length;
  }

  private waitingSummary(): string {
    const active = this.taskCount('in_progress');
    const pending = this.taskCount('pending');
    return [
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

  private toggleTask(id: string): void {
    const next = this.expandedTask === id ? '' : id;
    if (this.appearance.effectStrength === 0) {
      this.expandedTask = next;
      return;
    }
    this.getUIContext().animateTo({ duration: Motion.fast, curve: Motion.standard }, () => { this.expandedTask = next; });
  }

  private stateIcon(state: CollaborationState): Resource {
    switch (state) {
      case 'done': return $r('sys.symbol.checkmark_circle_fill');
      case 'blocked': return $r('sys.symbol.exclamationmark_circle');
      case 'active': return $r('sys.symbol.clock');
      default: return $r('sys.symbol.circle');
    }
  }

  private stateColor(state: CollaborationState): ResourceColor {
    if (state === 'active' || state === 'done') { return this.appearance.accent; }
    return state === 'blocked' ? $r('app.color.warning') : $r('app.color.text_tertiary');
  }

  private statusInk(state: CollaborationState): ResourceColor {
    if (state === 'blocked') { return $r('app.color.warning'); }
    return state === 'active' || state === 'done' ? this.appearance.onAccentContainer : $r('app.color.text_secondary');
  }

  private statusFill(state: CollaborationState): ResourceColor {
    switch (state) {
      case 'blocked': return $r('app.color.warning_container');
      case 'active': return this.appearance.accentContainer;
      case 'done': return this.appearance.accentTint;
      case 'history': return $r('app.color.surface_variant');
      default: return Color.Transparent;
    }
  }

  @Builder
  stateGlyph(readState: () => CollaborationState) {
    SymbolGlyph(this.stateIcon(readState()))
      .fontSize(16).width(18).flexShrink(0).accessibilityLevel('no')
      .fontColor([this.stateColor(readState())])
  }

  @Builder
  statusLabel(readLabel: () => string, readState: () => CollaborationState) {
    Text(readLabel()).fontFamily(this.appearance.fontFamily).fontSize(Font.caption)
      .fontWeight(readState() === 'pending' ? FontWeight.Normal : FontWeight.Medium)
      .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).constraintSize({ maxWidth: '38%' })
      .padding({ left: 8, right: 8, top: 3, bottom: 3 }).borderRadius(12)
      .fontColor(this.statusInk(readState())).backgroundColor(this.statusFill(readState()))
  }

  @Builder
  memberAvatar(readState: () => CollaborationState) {
    Stack() {
      SymbolGlyph(readState() === 'history' ? $r('sys.symbol.archivebox') : $r('sys.symbol.person'))
        .fontSize(15).fontColor([readState() === 'active' ? this.appearance.onAccentContainer : $r('app.color.text_secondary')])
    }.width(28).height(28).borderRadius(9).flexShrink(0).accessibilityLevel('no-hide-descendants')
      .backgroundColor(readState() === 'active' ? this.appearance.accentContainer : $r('app.color.surface_variant'))
  }

  @Builder
  sectionHeader(isTaskSection: boolean) {
    Row({ space: 10 }) {
      Stack() {
        SymbolGlyph(isTaskSection ? $r('sys.symbol.list_bullet') : $r('sys.symbol.person_2')).fontSize(17)
          .fontColor([isTaskSection ? this.appearance.onAccentContainer : $r('app.color.text_secondary')])
      }.width(34).height(34).borderRadius(11).flexShrink(0).accessibilityLevel('no-hide-descendants')
        .backgroundColor(isTaskSection ? this.appearance.accentTint : $r('app.color.surface_variant'))
      Column({ space: 3 }) {
        Text(isTaskSection ? t('共享任务板') : t('子智能体'))
          .fontFamily(this.appearance.fontFamily).fontSize(Font.body).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
        if (!isTaskSection) {
          Text(this.memberProgress(this.members()))
            .fontFamily(this.appearance.fontFamily).fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      if (isTaskSection) {
        Text(t('已完成 {0}/{1}', [String(this.taskCount('completed')), String(this.tasks().length)]))
          .id('shared-task-progress-count').fontFamily(this.appearance.fontFamily).fontSize(Font.caption)
          .fontWeight(FontWeight.Medium).fontColor(this.appearance.accent)
      }
    }.width('100%')
  }

  @Builder
  progressTrack() {
    Row({ space: 3 }) {
      if (this.taskCount('completed') > 0) {
        Row().layoutWeight(this.taskCount('completed')).height(5).borderRadius(3).backgroundColor(this.appearance.accent)
      }
      if (this.taskCount('in_progress') > 0) {
        Row().layoutWeight(this.taskCount('in_progress')).height(5).borderRadius(3).backgroundColor(this.appearance.accentOutline)
      }
      if (this.taskCount('pending') > 0) {
        Row().layoutWeight(this.taskCount('pending')).height(5).borderRadius(3).backgroundColor($r('app.color.surface_variant'))
      }
    }.id('shared-task-progress-track').width('100%').accessibilityLevel('no-hide-descendants')
  }

  @Builder
  insetDivider(left: number) {
    Divider().strokeWidth(0.5).color($r('app.color.divider')).margin({ left, right: Space.lg }).opacity(0.8)
  }

  @Builder
  listFold(isTaskSection: boolean) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: Space.sm }) {
        Text(this.foldLabel(isTaskSection)).fontFamily(this.appearance.fontFamily).fontSize(Font.small)
          .fontWeight(FontWeight.Medium).fontColor(this.appearance.accent)
        Chevron({ pointing: (isTaskSection ? this.allTasks : this.allMembers) ? 'up' : 'down',
          tint: this.appearance.accent, subtle: true })
      }.width('100%').padding({ left: Space.lg, right: Space.lg })
    }.id(isTaskSection ? 'shared-task-fold' : 'subagent-fold').width('100%').height(48).backgroundColor(Color.Transparent)
      .hoverEffect(HoverEffect.Highlight).onClick(() => {
        if (isTaskSection) { this.allTasks = !this.allTasks; } else { this.allMembers = !this.allMembers; }
      })
  }

  @Builder
  detailLine(readValue: () => string, description: boolean = false) {
    Text(readValue()).fontFamily(this.appearance.fontFamily).fontSize(description ? Font.small : Font.caption)
      .lineHeight(description ? 21 : 18).width('100%')
      .fontColor(description ? $r('app.color.text_primary') : $r('app.color.text_secondary')).copyOption(CopyOptions.LocalDevice)
  }

  @Builder
  taskRow(task: SharedTask) {
    Column() {
      Button({ type: ButtonType.Normal }) {
        Row({ space: 10 }) {
          this.stateGlyph(() => this.taskState(task))
          Text(task.title).layoutWeight(1).fontFamily(this.appearance.fontFamily).fontSize(Font.small)
            .fontWeight(this.expandedTask === task.id || task.status === 'in_progress' ? FontWeight.Medium : FontWeight.Normal)
            .maxLines(this.expandedTask === task.id ? 10 : 2).textOverflow({ overflow: TextOverflow.Ellipsis })
            .fontColor($r('app.color.text_primary'))
          this.statusLabel(() => this.taskStatus(task), () => this.taskState(task))
          Chevron({ pointing: this.expandedTask === task.id ? 'up' : 'down', subtle: true })
        }.width('100%').constraintSize({ minHeight: 50 })
          .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
      }.id('shared-task-' + task.id).width('100%').backgroundColor(Color.Transparent)
        .hoverEffect(HoverEffect.Highlight)
        .accessibilityText(task.title + '，' + this.taskStatus(task) + '，' + (this.expandedTask === task.id ? t('收起') : t('展开')))
        .onClick(() => this.toggleTask(task.id))
      if (this.expandedTask === task.id) {
        Column() {
          Column({ space: 6 }) {
            if (task.details) { this.detailLine(() => task.details, true) }
            this.detailLine(() => t('负责人：{0}', [this.ownerName(task)]))
            if (task.dependencies.length > 0) {
              this.detailLine(() => this.taskDependencies(task))
            }
          }.width('100%').padding(Space.md).borderRadius(Radius.sm).backgroundColor($r('app.color.surface_variant'))
        }.id('shared-task-details-' + task.id).width('100%').padding({ left: 44, right: Space.lg, bottom: Space.md })
      }
    }.width('100%')
  }

  @Builder
  memberRow(row: MemberRow) {
    Row() {
      if (row.depth > 0) {
        Shape() {
          Path().commands('M 2 0 V 18 Q 2 26 10 26 H 15').fill(Color.Transparent)
            .stroke($r('app.color.divider')).strokeWidth('1px').strokeLineCap(LineCapStyle.Round)
        }.viewPort({ x: 0, y: 0, width: '16px', height: '52px' }).width(16).height(MEMBER_ROW_HEIGHT)
          .accessibilityLevel('no').hitTestBehavior(HitTestMode.None)
      }
      Button({ type: ButtonType.Normal }) {
        Row({ space: 10 }) {
          this.memberAvatar(() => this.memberState(row.thread))
          Text(this.memberName(row.thread)).layoutWeight(1).fontFamily(this.appearance.fontFamily).fontSize(Font.small)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor($r('app.color.text_primary'))
          this.statusLabel(() => this.memberStatus(row.thread), () => this.memberState(row.thread))
          Chevron({ pointing: 'right', subtle: true })
        }.width('100%').padding({ left: row.depth > 0 ? Space.xs : Space.lg,
          right: row.thread.subagentIds.length > 0 ? Space.xs : Space.lg })
      }.id('subagent-open-' + row.thread.id).layoutWeight(1).height(MEMBER_ROW_HEIGHT).backgroundColor(Color.Transparent)
        .hoverEffect(HoverEffect.Highlight).enabled(this.app.canNavigate)
        .accessibilityText(this.memberName(row.thread) + '，' + this.memberStatus(row.thread))
        .onClick(async () => { if (await this.app.selectThread(row.thread.id)) { this.open = false; } })
      if (row.thread.subagentIds.length > 0) {
        Button({ type: ButtonType.Normal }) {
          Stack() {
            Chevron({ pointing: this.expandedMembers.includes(row.thread.id) ? 'up' : 'down', subtle: true })
          }.width(28).height(28).borderRadius(9)
            .backgroundColor(this.expandedMembers.includes(row.thread.id) ? this.appearance.accentTint : $r('app.color.surface_variant'))
        }.id('subagent-branch-' + row.thread.id).width(46).height(MEMBER_ROW_HEIGHT).backgroundColor(Color.Transparent)
          .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
          .hoverEffect(HoverEffect.Highlight)
          .accessibilityText((this.expandedMembers.includes(row.thread.id) ?
            t('收起 {0} 的子智能体', [this.memberName(row.thread)]) : t('展开 {0} 的子智能体', [this.memberName(row.thread)])))
          .onClick(() => this.toggleBranch(row.thread.id))
      }
    }.width('100%').padding({ left: row.depth > 0 ? 28 + Math.min(row.depth - 1, 2) * Space.lg : 0 })
  }

  @Builder
  taskSection() {
    Column() {
      Column({ space: 10 }) {
        this.sectionHeader(true)
        this.progressTrack()
        if (this.waitingSummary()) {
          Text(this.waitingSummary()).fontFamily(this.appearance.fontFamily).fontSize(Font.caption)
            .fontColor($r('app.color.text_secondary')).width('100%')
        }
      }.width('100%').padding({ left: Space.lg, right: Space.lg, top: 14, bottom: Space.md })
      this.insetDivider(Space.lg)
      Column() {
        ForEach(this.shownTasks(), (task: SharedTask, index: number) => {
          if (index > 0) { this.insetDivider(44) }
          this.taskRow(task)
        }, (task: SharedTask, index: number) => task.id + ':' + task.revision + ':' + this.taskState(task) + ':' + (index === 0))
        if (this.tasks().length > FOLD_LIMIT + 1) {
          this.insetDivider(Space.lg)
          this.listFold(true)
        }
      }.width('100%')
    }.width('100%').borderRadius(Radius.lg).clip(true).backgroundColor($r('app.color.surface'))
      .border({ width: 0.5, color: $r('app.color.divider') })
  }

  @Builder
  memberSection() {
    Column() {
      Column() {
        this.sectionHeader(false)
      }.width('100%').padding({ left: Space.lg, right: Space.lg, top: 14, bottom: Space.md })
      this.insetDivider(Space.lg)
      Column() {
        ForEach(this.shownMembers(), (row: MemberRow, index: number) => {
          if (index > 0 && row.depth === 0) { this.insetDivider(54) }
          this.memberRow(row)
        }, (row: MemberRow, index: number) => row.thread.id + ':' + (index === 0))
        if (this.root().subagentIds.length > FOLD_LIMIT + 1) {
          this.insetDivider(Space.lg)
          this.listFold(false)
        }
      }.width('100%')
    }.width('100%').borderRadius(Radius.lg).clip(true).backgroundColor($r('app.color.surface'))
      .border({ width: 0.5, color: $r('app.color.divider') })
  }

  @Builder
  content() {
    Scroll() {
      Column({ space: Space.md }) {
        if (this.tasks().length > 0) { this.taskSection() }
        if (this.root().subagentIds.length > 0) { this.memberSection() }
      }.width('100%').constraintSize({ maxWidth: 560 })
        .padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.xl })
    }.width('100%').align(Alignment.Top).scrollBar(BarState.Auto)
  }

  build() {
    Row({ space: Space.sm }) {
      if (this.thread.subagent) {
        Button(t('返回主会话')).fontFamily(this.appearance.fontFamily).attributeModifier(Btn.textSmall)
          .enabled(this.app.canNavigate).onClick(() => { this.app.selectThread(this.thread.subagent!.rootId); })
      }
      if (this.tasks().length > 0 || this.root().subagentIds.length > 0) {
        Button({ type: ButtonType.Capsule }) {
          Row({ space: 6 }) {
            SymbolGlyph(this.tasks().length > 0 ? $r('sys.symbol.list_bullet') : $r('sys.symbol.person_2'))
              .fontSize(14).fontColor([this.appearance.onAccentContainer]).accessibilityLevel('no')
            Text(this.panelLabel()).fontFamily(this.appearance.fontFamily).fontSize(13).fontWeight(FontWeight.Medium)
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor(this.appearance.onAccentContainer)
          }.padding({ left: Space.md, right: Space.md })
        }.id('open-subagent-panel').height(34).backgroundColor(this.appearance.accentTint)
          .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
          .accessibilityText(this.panelLabel())
          .onClick(() => {
            this.expandedTask = '';
            this.expandedMembers = [];
            this.allTasks = false;
            this.allMembers = false;
            this.open = true;
          })
          .bindSheet($$this.open, this.content(), {
            title: { title: t('会话协作') }, radius: Radius.sheet,
            detents: this.tasks().length > 0 && this.root().subagentIds.length > 0 ?
              [SheetSize.LARGE, SheetSize.MEDIUM] : [SheetSize.MEDIUM, SheetSize.LARGE],
            dragBar: true, backgroundColor: $r('app.color.page_background')
          })
      }
    }.width('100%')
  }
}
