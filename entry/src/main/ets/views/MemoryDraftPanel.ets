import { showNotice } from '../common/Toast';
import { KeyCode } from '@kit.InputKit';
import { ShuffleLoader } from '../common/ShuffleLoader';
import { confirmEditorDiscard } from '../common/EditorDiscard';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { t } from '../model/I18n';
import { Diagnostics } from '../model/Diagnostics';
import { conversationExcerpt } from '../model/ConversationNavigation';
import { ChatViewModel } from '../viewmodel/ChatViewModel';
import { MemoryEntry, MemoryScope } from '../model/Productivity';
import { MEMORY_DRAFT_COUNT, MEMORY_DRAFT_LIMIT } from '../model/MemorySuggestions';
import { MemoryCard } from './MemoryCard';
import lazy { ProductivityPanel } from './ProductivityPanel';
import { memoryScopePicker } from './MemoryScopePicker';
import { gradientColor, Motion, Btn, Font, Radius, Space } from '../common/Theme';
import { noticeBanner, BottomBar, emptyState } from '../common/Widgets';

@Component
export struct MemoryDraftPanel {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink app: ChatViewModel;
  threadId: string = '';
  messageId: string = '';
  @Prop desktop: boolean = false;
  onReady?: (close: () => void) => void;
  manual: boolean = false;
  selection: string = '';
  onClose: () => void = () => {};
  @State private items: string[] = [];
  @State private selected: boolean[] = [];
  @State private loading: boolean = true;
  @State private saving: boolean = false;
  @State private scope: MemoryScope = 'thread';
  @State private error: string = '';
  private disposed: boolean = false;
  private initialItems: string[] = [];
  private activeDraft: number = 0;
  private draftFocused: boolean = false;
  private drafts: Scroller = new Scroller();
  aboutToAppear(): void {
    if (this.desktop) { this.onReady?.(() => this.requestClose()); }
    if (!this.manual) { this.prepare(); return; }
    const source = this.selection.trim() || this.source().trim();
    this.items = [source.length <= MEMORY_DRAFT_LIMIT ? source : ''];
    this.initialItems = this.items.slice();
    this.selected = [true];
    this.loading = false;
  }
  private source(): string {
    if (this.app.active.id !== this.threadId) { return ''; }
    return this.app.active.records.find((item) => item.id === this.messageId)?.content || '';
  }
  aboutToDisappear(): void { if (!this.disposed && this.loading) { this.app.cancelMemoryDraft(); } this.disposed = true; }
  private async prepare(): Promise<void> {
    try {
      const items = await this.app.proposeMemory(this.messageId);
      if (!this.disposed) { this.items = items; this.initialItems = items.slice(); this.selected = items.map(() => true); }
    } catch (error) { if (!this.disposed) { this.error = (error as Error).message; } }
    finally { if (!this.disposed) { this.loading = false; } }
  }
  private retry(): void {
    if (this.disposed || this.loading || this.saving || this.app.sharedBusy || this.items.length || !this.error) { return; }
    this.error = ''; this.loading = true;
    this.prepare();
  }

  private addDraft(): void {
    if (this.disposed || this.loading || this.saving || this.items.length >= MEMORY_DRAFT_COUNT) { return; }
    if (!this.items.length) { this.error = ''; }
    this.items = this.items.concat(['']); this.selected = this.selected.concat([true]);
  }

  private projectLabel(): string {
    const id = this.app.threadIndex.get(this.threadId)?.projectId;
    if (!id) { return ''; }
    return t('项目 · {0}', [this.app.projects.find((project) => project.id === id)?.name || t('未知项目')]);
  }
  private chosen(): string[] { return this.items.filter((_item, index) => this.selected[index]); }
  private ready(): boolean { return !this.loading && !this.saving && !this.app.sharedBusy && this.chosen().length > 0 && this.chosen().every((item) => item.trim().length > 0); }
  private close(): void { if (this.saving) { return; } this.disposed = true; if (this.loading) { this.app.cancelMemoryDraft(); } this.onClose(); }
  private requestClose(): void {
    if (this.saving || this.disposed) { return; }
    if (!this.desktop || !this.items.some((text, index) => text !== (this.initialItems[index] || ''))) {
      this.close(); return;
    }
    try {
      confirmEditorDiscard(this.getUIContext(), this.appearance, () => this.close(), () => this.focusDraft(this.activeDraft));
    } catch (error) {
      Diagnostics.log('error', 'navigation', 'memory_discard_prompt_failed', undefined, error as Error);
      this.error = t('界面操作失败：') + (error as Error).message;
    }
  }
  private async save(): Promise<void> {
    if (!this.ready()) { return; }
    this.saving = true; this.error = '';
    try {
      const count = await this.app.saveMemoryDraft(this.threadId, this.messageId, this.chosen(), this.scope);
      showNotice(this.getUIContext(), { systemMaterial: this.appearance.surface, message: count ? t('已保存 {0} 条记忆', [count]) : t("这些记忆已存在，未重复添加") });
      this.onClose();
    } catch (error) { this.error = (error as Error).message; }
    finally { this.saving = false; }
  }
  private focusDraft(index: number, appearing: boolean = false): void {
    if (this.disposed) { return; }
    // Only an explicit add should raise a touch keyboard. Pre-filled suggestions stay readable.
    const added = index >= this.initialItems.length;
    if (appearing && (index !== this.items.length - 1 || (!added && !(this.desktop && this.manual)))) { return; }
    try { this.getUIContext().getFocusController().requestFocus('memory-draft-' + index); }
    catch (error) { Diagnostics.log('warn', 'focus', 'memory_draft_focus_failed', undefined, error as Error); }
  }

  private revealDraft(): void {
    if (!this.draftFocused || this.disposed) { return; }
    const ui = this.getUIContext();
    try {
      const viewport = ui.getComponentUtils().getRectangleById('memory-draft-list');
      const field = ui.getComponentUtils().getRectangleById('memory-draft-' + this.activeDraft);
      // Leave caret scrolling to the editor when a long draft is taller than the available space.
      if (field.size.height <= 0 || field.size.height >= viewport.size.height) { return; }
      const top = ui.px2vp(field.windowOffset.y - viewport.windowOffset.y);
      const room = ui.px2vp(viewport.size.height - field.size.height);
      const inset = Math.min(Space.sm, room / 2);
      const delta = top - Math.min(room - inset, Math.max(inset, top));
      if (Math.abs(delta) >= 1) { this.drafts.scrollBy(0, delta); }
    } catch (error) {
      Diagnostics.log('warn', 'focus', 'memory_draft_reveal_failed', undefined, error as Error);
    }
  }

  @Builder
  scopePicker() {
    memoryScopePicker({ appearance: this.appearance, scope: this.scope, desktop: this.desktop,
      projectLabel: this.projectLabel(), disabled: this.saving,
      onSelect: (value: MemoryScope) => { this.scope = value; } })
  }

  @Builder
  draftCard(item: string, index: number) {
    Row({ space: Space.sm }) {
      if (!this.manual || this.items.length > 1) {
        Checkbox({ name: 'memory-' + index }).id('memory-select-' + index).select(this.selected[index])
          .shape(CheckBoxShape.CIRCLE).selectedColor(this.appearance.accent).width(22).height(22).margin({ top: 10 })
          .enabled(!this.saving).onChange((value) => { this.selected[index] = value; this.selected = this.selected.slice(); })
      }
      TextArea({ text: item, placeholder: t("一条简短的事实、偏好或约定") }).fontFamily(this.appearance.fontFamily).id('memory-draft-' + index)
        .onAppear(() => this.focusDraft(index, true))
        .onFocus(() => { this.activeDraft = index; this.draftFocused = true; this.revealDraft(); })
        .onBlur(() => { if (this.activeDraft === index) { this.draftFocused = false; } })
        .onAreaChange((before: Area, after: Area) => {
          if (index === this.activeDraft && before.height !== after.height) { this.revealDraft(); }
        })
        .onKeyEvent((event: KeyEvent) => {
          if (!this.desktop || event.type !== KeyType.Down || event.keyCode !== KeyCode.KEYCODE_ESCAPE) { return false; }
          event.stopPropagation(); this.requestClose(); return true;
        })
        .layoutWeight(1).constraintSize({ minHeight: 72 }).maxLength(MEMORY_DRAFT_LIMIT).showCounter(true).fontSize(15).lineHeight(22)
        .backgroundColor(Color.Transparent).borderRadius(0).padding({ left: 4, right: 4, top: 8, bottom: 8 })
        .fontColor($r('app.color.text_primary')).placeholderColor($r('app.color.text_tertiary')).enabled(!this.saving)
        .onChange((value) => { this.items[index] = value; this.items = this.items.slice(); })
    }
    .width('100%').alignItems(VerticalAlign.Top).padding({ left: Space.md, right: Space.sm, top: 4, bottom: 4 })
    .borderRadius(Radius.lg).backgroundColor($r('app.color.surface'))
    .border({ width: 1, color: this.selected[index] ? this.appearance.accentOutline : $r('app.color.divider') })
    .opacity(this.selected[index] ? 1 : 0.62)
    .animation({ duration: this.appearance.effectStrength > 0 ? Motion.fast : 0, curve: Motion.standard })
  }

  build() {
    Column() {
      if (this.loading) {
        Column({ space: Space.md }) {
          ShuffleLoader({ diameter: 36, label: t('正在提炼值得记住的信息…') })
          Text(t("正在提炼值得记住的信息…")).fontFamily(this.appearance.fontFamily).fontSize(15).fontColor($r('app.color.text_primary'))
          Text(t("确认前不会写入记忆")).fontFamily(this.appearance.fontFamily).fontSize(Font.caption).fontColor($r('app.color.text_tertiary'))
        }.layoutWeight(1).width('100%').justifyContent(FlexAlign.Center).transition(Motion.loadingExit)
      } else {
        Scroll(this.drafts) {
          Column({ space: Space.md }) {
            if (this.manual && !this.selection && this.source().trim().length > MEMORY_DRAFT_LIMIT) {
              Text(conversationExcerpt(this.source())).fontFamily(this.appearance.fontFamily).fontSize(14).lineHeight(21).maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .fontColor($r('app.color.text_secondary')).width('100%').padding({ left: Space.sm, right: Space.sm })
            } else if (!this.manual && this.source().length > 12000) {
              noticeBanner({ appearance: this.appearance, text: t("消息较长，仅提炼了前 12000 字符，可手动补充遗漏。"), danger: false })
            }
            if (!this.items.length && this.error) {
              noticeBanner({ appearance: this.appearance, text: this.error, compId: 'memory-proposal-error',
                actionLabel: t('重试'), actionId: 'retry-memory-draft',
                actionEnabled: !this.app.sharedBusy, onAction: () => this.retry() })
            } else if (!this.items.length) {
              emptyState({ appearance: this.appearance, icon: $r('sys.symbol.lightbulb'), title: t("没有发现新的长期记忆"),
                caption: t("相关内容可能已经保存过。你也可以手动写一条。"), compId: 'memory-empty' })
            }
            ForEach(this.items, (item: string, index: number) => { this.draftCard(item, index) }, (_item: string, index: number) => String(index))
            if (this.items.length < MEMORY_DRAFT_COUNT) {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.plus')).fontSize(16).fontColor([this.appearance.accent])
                Text(this.manual || this.items.length > this.initialItems.length ? t('再写一条') : t("手动写一条")).fontFamily(this.appearance.fontFamily).fontSize(14).fontColor(this.appearance.accent)
              }.id('memory-add-draft').width('100%').height(this.desktop ? 36 : 48).justifyContent(FlexAlign.Center).borderRadius(Radius.lg)
              .backgroundColor(gradientColor(this.appearance.accent, 0.08))
              .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
              .enabled(!this.saving).opacity(this.saving ? 0.4 : 1)
              .onClick(() => this.addDraft())
            }
            if (this.items.length && !this.desktop) {
              Text(t('生效范围')).fontFamily(this.appearance.fontFamily).fontSize(13).fontColor($r('app.color.text_secondary'))
                .width('100%').padding({ left: 4, top: Space.sm })
              this.scopePicker()
            }
            if (this.error && this.items.length) { noticeBanner({ appearance: this.appearance, text: this.error }) }
          }.width('100%').padding({ left: Space.page, right: Space.page, top: Space.xs, bottom: Space.lg })
        }.id('memory-draft-list').layoutWeight(1).width('100%').scrollBar(this.desktop ? BarState.Auto : BarState.Off).align(Alignment.Top)
          .onAreaChange((before: Area, after: Area) => {
            if (Number(before.height) > Number(after.height)) { this.revealDraft(); }
          })
          .edgeEffect(this.desktop ? EdgeEffect.None : EdgeEffect.Spring).transition(Motion.contentEnter)
        if (this.items.length && this.desktop) {
          Row() { this.scopePicker() }.width('100%').padding({ left: Space.page, right: Space.page, top: Space.sm, bottom: Space.md })
        }
      }
      if (this.loading && this.error) { Column() {
        noticeBanner({ appearance: this.appearance, text: this.error })
      }.width('100%').padding({ left: Space.page, right: Space.page }) }
      BottomBar({ sheet: !this.desktop }) {
        Row({ space: Space.md }) {
          Button(this.loading ? t("取消提炼") : t("取消")).fontFamily(this.appearance.fontFamily).id('cancel-memory-draft')
            .attributeModifier(this.desktop ? Btn.tonalSmall : Btn.tonal).layoutWeight(1)
            .enabled(!this.saving).onClick(() => this.requestClose())
          Button(this.saving ? t("正在保存…") : this.manual && this.items.length === 1 ? t('保存') :
            this.chosen().length > 0 ? t('保存 {0} 条', [this.chosen().length]) : t("确认保存")).fontFamily(this.appearance.fontFamily)
            .id('save-memory-draft').attributeModifier(this.desktop ? Btn.primarySmall : Btn.primary).layoutWeight(1)
            .keyboardShortcut('s', [ModifierKey.CTRL], () => { if (this.ready()) { this.save(); } })
            .bindTips(this.desktop ? t('保存') + ' · Ctrl+S' : '', { appearingTime: 500 })
            .enabled(this.ready()).onClick(() => this.save())
        }.width('100%')
      }
    }.width('100%').height('100%')
  }
}

// Reading saved entries never starts the model. The editor and draft are mounted
// only after an explicit action and retain their normal save/confirmation paths.
@Component
export struct MessageMemories {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink app: ChatViewModel;
  @Prop keyboardVisible: boolean = false;
  @Prop desktop: boolean = false;
  onDetail: (title: string, close?: () => void) => void = () => {};
  private closeEditor?: () => void;
  @State private shift: number = 0;
  threadId: string = '';
  messageId: string = '';
  @State private showDetail: boolean = false;
  @State private editing: string = '';
  @State private manual: boolean = false;

  private locked(): boolean {
    return this.app.active.id !== this.threadId || this.app.sharedBusy || !!this.app.saveError ||
      this.app.active.subagent?.mode === 'history';
  }

  private focusId(): string {
    return this.app.searchMessageId === this.messageId ? this.app.searchMemoryId : '';
  }

  private entries(): MemoryEntry[] {
    const focus = this.focusId();
    return this.app.sourceMemories(this.threadId, this.messageId).sort((a, b) =>
      Number(b.id === focus) - Number(a.id === focus) || b.updatedAt - a.updatedAt);
  }

  private open(id: string = '', manual: boolean = false): void {
    if (this.showDetail || this.locked()) { return; }
    this.editing = id;
    this.manual = manual;
    this.showDetail = true;
    if (this.desktop) {
      this.onDetail(this.detailTitle(), () => this.closeEditor?.());
      this.swap();
    }
  }

  private detailTitle(): string {
    return this.editing ? t('编辑记忆') : this.manual ? t('手动记下') : t('提炼并确认记忆');
  }

  private closeDetail(): void {
    this.closeEditor = undefined;
    this.showDetail = false;
    if (this.desktop) { this.onDetail(''); this.swap(); }
  }

  private swap(): void {
    Motion.swap(this.getUIContext(), this.appearance.effectStrength, true, (value: number) => { this.shift = value; });
  }

  @Builder
  detail() {
    if (this.editing) {
      ProductivityPanel({ app: this.app, editorOnly: true, desktop: this.desktop, inSheet: true, entryId: this.editing,
        onReady: (close: () => void) => { this.closeEditor = close; }, onClose: () => this.closeDetail() })
    } else {
      MemoryDraftPanel({ app: this.app, desktop: this.desktop, threadId: this.threadId, messageId: this.messageId, manual: this.manual,
        onReady: (close: () => void) => { this.closeEditor = close; }, onClose: () => this.closeDetail() })
    }
  }

  @Builder
  review() {
    Column() {
      List({ space: 10 }) {
        if (!this.entries().length) {
          ListItem() {
            emptyState({ appearance: this.appearance, title: t('这条消息已没有关联记忆'), icon: $r('sys.symbol.lightbulb'), compact: true })
          }
        }
        ForEach(this.entries(), (item: MemoryEntry) => {
          ListItem() {
            MemoryCard({ app: this.app, item: item, atSource: true, located: item.id === this.focusId(), disabledEdit: this.locked(),
              supplied: this.app.active.lastMemoryVersions.includes(item.id + ':' + item.updatedAt),
              onEdit: () => this.open(item.id) })
          }
        }, (item: MemoryEntry) => item.id + ':' + item.updatedAt)
      }.id('message-memories').width('100%').layoutWeight(1).scrollBar(BarState.Auto)
        .padding({ left: Space.page, right: Space.page }).contentStartOffset(Space.sm).contentEndOffset(Space.lg)
      BottomBar({ sheet: !this.desktop }) {
        Row({ space: Space.md }) {
          Button(t('手动写一条')).fontFamily(this.appearance.fontFamily).id('message-memory-write')
            .attributeModifier(this.desktop ? Btn.tonalSmall : Btn.tonal).layoutWeight(1).enabled(!this.locked()).onClick(() => this.open('', true))
          Button(t('提炼新记忆')).fontFamily(this.appearance.fontFamily).id('message-memory-extract')
            .attributeModifier(this.desktop ? Btn.tonalSmall : Btn.tonal).layoutWeight(1).enabled(!this.locked()).onClick(() => this.open())
        }.width('100%')
      }
    }.width('100%').height('100%')
  }

  build() {
    if (this.desktop) {
      // A second sheet can extend below the minimum 2in1 window. Keep the list mounted behind the form.
      Stack() {
        Column() { this.review() }.width('100%').height('100%')
          .visibility(this.showDetail ? Visibility.Hidden : Visibility.Visible)
        if (this.showDetail) { this.detail() }
      }.width('100%').height('100%').opacity(1 - this.shift * 0.36)
        .translate({ y: this.shift * 4 })
    } else {
      Column() { this.review() }.width('100%').height('100%')
        .bindSheet($$this.showDetail, this.detail(), { radius: Radius.sheet, title: { title: this.detailTitle() },
          detents: !this.keyboardVisible && (this.editing || this.manual) ? ['73%', SheetSize.LARGE] : [SheetSize.LARGE],
          dragBar: true, keyboardAvoidMode: SheetKeyboardAvoidMode.RESIZE_ONLY,
          backgroundColor: $r('app.color.page_background') })
    }
  }
}
