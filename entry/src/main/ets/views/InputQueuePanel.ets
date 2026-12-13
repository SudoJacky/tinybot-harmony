import { AppearanceStyle } from '../common/AppearanceStyle';
import { IconButton } from '../common/Widgets';
import { t } from '../model/I18n';
import { PendingInput, pendingInputOrder } from '../model/PendingInput';
import { Attachment } from '../model/Productivity';
import { ChatViewModel, ThreadViewModel } from '../viewmodel/ChatViewModel';
import { Btn, Font, Motion, Radius, Space } from '../common/Theme';

@Component
export struct InputQueuePanel {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink app: ChatViewModel;
  @ObjectLink thread: ThreadViewModel;
  @Prop desktop: boolean = false;
  @Prop panelHeight: number = 0;
  @State private saving: boolean = false;
  @State private error: string = '';
  @State private expanded: string[] = [];
  onContinue: () => void = () => {};
  onEdited: (id: string, text: string) => void = () => {};

  private occupied(): boolean {
    return !!this.app.draft.trim() || !!this.thread.attachments.length || !!this.thread.annotations.length;
  }

  private preview(text: string): string {
    // Bound layout for pasted documents while keeping the full text available in place.
    const lines = text.slice(0, 200).split('\n', 3).join('\n');
    const prefix = Array.from(lines).slice(0, 96).join('');
    return prefix.length < text.length ? prefix.trimEnd() + '…' : text;
  }

  private toggle(id: string): void {
    this.getUIContext().animateTo({ duration: this.appearance.effectStrength <= 0 ? 0 :
      this.desktop ? Motion.desktop : Motion.medium, curve: Motion.standard }, () => {
      this.expanded = this.expanded.includes(id) ? this.expanded.filter((key) => key !== id) : this.expanded.concat(id);
    });
  }

  private async remove(input: PendingInput, edit: boolean): Promise<void> {
    const owner = this.thread.id;
    if (this.saving || !this.app.canQueueInput || this.app.active.id !== owner || (edit && this.occupied())) { return; }
    this.error = '';
    this.saving = true;
    try {
      const saved = await this.app.removePendingInput(input.id, edit);
      if (this.app.active.id !== owner) { return; }
      if (!saved) { this.error = this.app.error; }
      else if (edit) { this.onEdited(owner, input.text); }
    } finally {
      this.saving = false;
    }
  }

  @Builder
  entry(input: PendingInput, index: number, preview: string) {
    Column({ space: Space.xs }) {
      Row({ space: Space.sm }) {
        Text(String(index + 1)).fontFamily(this.appearance.fontFamily).fontSize(11).fontWeight(FontWeight.Medium)
          .width(21).height(21).textAlign(TextAlign.Center).borderRadius(11)
          .fontColor(this.appearance.onAccentContainer).backgroundColor(this.appearance.accentContainer)
        Text(input.mode === 'steer' ? t('追加指令') : t('排队任务')).fontFamily(this.appearance.fontFamily)
          .fontSize(Font.caption).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontColor($r('app.color.text_secondary'))
        Button(t('撤回编辑')).fontFamily(this.appearance.fontFamily).id('edit-input-' + input.id)
          .attributeModifier(Btn.textSmall).enabled(this.app.canQueueInput && !this.saving && !this.occupied())
          .onClick(() => this.remove(input, true))
        IconButton({ icon: $r('sys.symbol.xmark'), label: t('移除待发送指令'), compId: 'remove-input-' + input.id,
          iconSize: 15, diameter: this.desktop ? 32 : 44, ghost: true, disabled: !this.app.canQueueInput || this.saving,
          onTap: () => this.remove(input, false) })
      }.width('100%')
      if (input.text.length) {
        Text(this.expanded.includes(input.id) ? input.text : preview).fontFamily(this.appearance.fontFamily)
          .fontSize(Font.small).lineHeight(21).width('100%').fontColor($r('app.color.text_primary'))
          .copyOption(CopyOptions.LocalDevice).padding({ right: Space.sm })
        if (preview !== input.text) {
          Button(this.expanded.includes(input.id) ? t('收起') : t('展开')).id('expand-input-' + input.id)
            .attributeModifier(Btn.textSmall).fontFamily(this.appearance.fontFamily)
            .accessibilitySelected(this.expanded.includes(input.id)).onClick(() => this.toggle(input.id))
        }
      }
      if (input.annotations?.length) {
        Text(t('{0} 条批注', [input.annotations.length])).fontSize(12).fontColor($r('app.color.text_secondary'))
      }
      ForEach(input.attachments || [], (item: Attachment) => {
        Text(item.name).fontFamily(this.appearance.fontFamily).fontSize(12).fontColor($r('app.color.text_secondary'))
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).ellipsisMode(EllipsisMode.CENTER)
      }, (item: Attachment) => item.id)
    }.alignItems(HorizontalAlign.Start).width('100%')
      .padding({ left: Space.md, right: Space.xs, top: this.desktop ? 5 : 2, bottom: Space.md })
      .borderRadius(Radius.md).backgroundColor($r('app.color.surface'))
  }

  @Builder
  queueStatus() {
    Column({ space: Space.sm }) {
      if (this.thread.pendingInputs.length) {
        Row({ space: Space.sm }) {
          Text((this.thread.queuePaused ? t('已暂停') : t('待发送')) + ' · ' + this.thread.pendingInputs.length)
            .fontFamily(this.appearance.fontFamily).id('queue-status').fontSize(13).layoutWeight(1)
            .fontColor($r('app.color.text_secondary'))
          if (!this.app.busy) {
            Button(t('继续执行')).fontFamily(this.appearance.fontFamily).id('resume-input-queue').attributeModifier(Btn.primarySmall)
              .enabled(!this.saving && this.app.canQueueInput && this.app.configured).onClick(() => this.onContinue())
          }
        }.width('100%').constraintSize({ minHeight: 32 })
      }
      if (this.app.saveError || this.error) {
        Text(this.app.saveError || this.error).fontSize(13).fontColor($r('app.color.danger')).width('100%')
      } else if (this.thread.pendingInputs.length && this.occupied()) {
        Text(t('请先发送或清空当前草稿，再撤回编辑。')).id('queue-draft-conflict')
          .fontFamily(this.appearance.fontFamily).fontSize(13).fontColor($r('app.color.text_secondary')).width('100%')
      }
      if (!this.thread.pendingInputs.length) {
        Text(t('没有待发送的内容')).fontFamily(this.appearance.fontFamily).fontSize(Font.small)
          .fontColor($r('app.color.text_tertiary')).padding(Space.xl)
      }
    }.width('100%').padding({ bottom: Space.sm }).backgroundColor($r('app.color.page_background'))
  }

  build() {
    // Let the list measure its header as part of the scroll range, including wrapped draft warnings.
    List() {
      ListItemGroup({ header: this.queueStatus, space: Space.sm }) {
        ForEach(pendingInputOrder(this.thread.pendingInputs), (input: PendingInput, index: number) => {
          ListItem() { this.entry(input, index, this.preview(input.text)) }
        }, (input: PendingInput, index: number) => String(index) + ':' + input.id)
      }
    }.width('100%').height(this.desktop ? 'auto' : '100%').sticky(StickyStyle.Header)
      .scrollBar(BarState.Auto).edgeEffect(this.desktop ? EdgeEffect.None : EdgeEffect.Spring)
      .constraintSize({ maxHeight: this.desktop ? Math.min(488, Math.max(144, this.panelHeight - 96)) : '100%' })
      .contentEndOffset(Space.lg).padding({ left: Space.page, right: Space.page })
  }
}
