import { AppearanceStyle } from '../common/AppearanceStyle';
import { Font, Motion, Radius, gradientColor, shortTime } from '../common/Theme';
import { t } from '../model/I18n';
import { ConversationEntry } from '../model/ConversationNavigation';
import { materialMenuContent } from '../common/MaterialMenu';
import { MemoryEntry, MemoryScope } from '../model/Productivity';
import { ChatViewModel } from '../viewmodel/ChatViewModel';
import { memoryScopeColor, memoryScopeIcon } from './MemoryScopePicker';

export function memoryLabel(app: ChatViewModel, threadId: string, projectId?: string): string {
  if (projectId) { return t('项目 · {0}', [app.projects.find((p) => p.id === projectId)?.name || t('未知项目')]); }
  if (!threadId) { return t('所有对话'); }
  if (threadId === app.active.id) { return t('仅本对话'); }
  return t('对话 · {0}', [app.threadIndex.get(threadId)?.displayTitle.slice(0, 12) || t('其他对话')]);
}

@Component
export struct MemoryCard {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink app: ChatViewModel;
  @Prop item: MemoryEntry;
  @Prop atSource: boolean = false;
  @Prop desktop: boolean = false;
  @Prop hit: ConversationEntry | undefined = undefined;
  @State private hovered: boolean = false;
  @Prop located: boolean = false;
  @Prop disabledEdit: boolean = false;
  @Prop supplied: boolean = false;
  @State private opening: boolean = false;
  onEdit: () => void = () => {};
  onDelete: () => void = () => {};
  onUse: () => void = () => {};
  onSourceError: (text: string) => void = () => {};

  private scope(): MemoryScope { return this.item.projectId ? 'project' : this.item.threadId ? 'thread' : 'global'; }

  private async openSource(): Promise<void> {
    if (this.opening) { return; }
    this.opening = true;
    try {
      await this.app.openMemorySource(this.item);
      this.onUse();
    } catch (error) { this.onSourceError((error as Error).message); }
    finally { this.opening = false; }
  }

  @Builder
  cardAction() {
    Button({ type: ButtonType.Capsule }) {
      Row({ space: 4 }) {
        Text(this.atSource ? t('编辑') : t('来源')).fontFamily(this.appearance.fontFamily).fontSize(12).fontColor(this.appearance.accent)
        if (this.opening) {
          LoadingProgress().width(12).height(12).color(this.appearance.accent)
        } else {
          SymbolGlyph(this.atSource ? $r('sys.symbol.square_and_pencil') : $r('sys.symbol.arrow_up_right'))
            .fontSize(12).fontColor([this.appearance.accent])
        }
      }
    }.height(28).padding({ left: 10, right: 10 }).backgroundColor(gradientColor(this.appearance.accent, 0.08))
      .responseRegion({ x: -6, y: -6, width: '120%', height: 40 }).id((this.atSource ? 'memory-edit-' : 'memory-source-') + this.item.id)
      .enabled(!this.opening && (!this.atSource || !this.disabledEdit))
      .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
      .accessibilityText(this.atSource ? t('编辑记忆') : t('查看记忆来源'))
      .onClick(() => { if (this.atSource) { this.onEdit(); } else { this.openSource(); } })
  }

  @Builder
  editLabel() { materialMenuContent({ label: t('编辑记忆'), icon: $r('sys.symbol.square_and_pencil') }) }

  @Builder
  deleteLabel() { materialMenuContent({ label: t('删除'), icon: $r('sys.symbol.trash'), danger: true }) }

  @Builder
  actionsMenu() {
    Menu() {
      MenuItem(this.editLabel).enabled(!this.disabledEdit).onClick(() => this.onEdit())
      MenuItem(this.deleteLabel).enabled(!this.disabledEdit).onClick(() => this.onDelete())
    }
  }

  @Builder
  content() {
    Text() {
      if (this.hit) {
        Span(this.hit.before)
        Span(this.hit.match).fontWeight(FontWeight.Medium).fontColor(this.appearance.accent)
          .textBackgroundStyle({ color: this.appearance.accentGlow, radius: 3 })
        Span(this.hit.after)
      } else {
        Span(this.item.content)
      }
    }.fontFamily(this.appearance.fontFamily).fontSize(this.desktop ? 15 : 16).lineHeight(this.desktop ? 22 : 24)
      .maxLines(this.atSource ? undefined : 4).copyOption(this.atSource || this.desktop ? CopyOptions.InApp : CopyOptions.None)
      .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%').fontColor($r('app.color.text_primary'))
  }

  @Builder
  card() {
    Column({ space: this.desktop ? 4 : 8 }) {
      Row({ space: 6 }) {
        SymbolGlyph(memoryScopeIcon(this.scope()))
          .fontSize(15).fontColor([memoryScopeColor(this.scope(), this.appearance.accent)])
        Text(memoryLabel(this.app, this.item.threadId, this.item.projectId)).fontFamily(this.appearance.fontFamily)
          .fontSize(13).fontWeight(FontWeight.Medium).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontColor(memoryScopeColor(this.scope(), this.appearance.accent))
        Text(shortTime(this.item.updatedAt)).fontFamily(this.appearance.fontFamily).fontSize(Font.caption)
          .fontColor($r('app.color.text_secondary'))
        if (this.desktop) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.ellipsis_circle')).fontSize(16).fontColor([$r('app.color.text_secondary')])
          }.id('memory-actions-' + this.item.id).width(28).height(28).padding(0).backgroundColor(Color.Transparent)
            .accessibilityText(t('更多操作') + ' · ' + t('这条记忆')).hoverEffect(HoverEffect.Highlight)
            .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
            .bindMenu(this.actionsMenu, { systemMaterial: this.appearance.menu, mask: false })
        }
        if (this.located) {
          SymbolGlyph($r('sys.symbol.checkmark')).fontSize(15).fontColor([this.appearance.accent])
            .accessibilityText(t('当前定位'))
        }
      }.width('100%')
      this.content()
      Row({ space: 5 }) {
        SymbolGlyph(this.item.automatic ? $r('sys.symbol.wand_and_stars') : $r('sys.symbol.pencil_tip'))
          .fontSize(13).fontColor([$r('app.color.text_secondary')])
        Text((this.item.automatic ? t('自动提取') : t('手动添加')) + (this.supplied ? ' · ' + t('上轮已提供给模型') : ''))
          .fontFamily(this.appearance.fontFamily).fontSize(Font.caption).fontColor($r('app.color.text_secondary')).layoutWeight(1)
        if (this.atSource || (this.item.sourceThreadId && this.item.sourceMessageId)) {
          this.cardAction()
        }
      }.width('100%').constraintSize({ minHeight: 22 })
    }.padding({ left: 16, right: 16, top: this.desktop ? 8 : 14, bottom: 10 }).width('100%').backgroundColor($r('app.color.surface'))
      .borderRadius(Radius.lg).border({ width: this.located ? 1 : 0.5,
        color: this.located || this.hovered ? this.appearance.accentOutline : $r('app.color.divider') })
      .animation(this.desktop && this.appearance.effectStrength > 0 ? { duration: Motion.desktop, curve: Motion.standard } : null)
      .stateStyles({ pressed: { .opacity(this.desktop ? 0.94 : 0.75) }, normal: { .opacity(1) } })
      .onClick(() => { if (!this.disabledEdit) { this.onEdit(); } })
  }

  build() {
    if (this.desktop) {
      Column() { this.card() }.width('100%').id('memory-card-' + this.item.id)
        .onHover((over: boolean) => { this.hovered = over; })
        .bindContextMenu(this.actionsMenu, ResponseType.RightClick, { systemMaterial: this.appearance.menu, mask: false })
    } else {
      this.card()
    }
  }
}
