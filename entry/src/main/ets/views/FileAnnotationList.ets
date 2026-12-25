import { showNotice } from '../common/Toast';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { Btn, Radius, Space } from '../common/Theme';
import { IconButton } from '../common/Widgets';
import { FileAnnotation, fileAnnotationLabel, MAX_ANNOTATION_COMMENT } from '../model/FileAnnotation';
import { t } from '../model/I18n';

@Component
export struct FileAnnotationList {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop items: FileAnnotation[] = [];
  @Prop editable: boolean = false;
  @Prop disabled: boolean = false;
  onOpenFile?: (path: string, annotation?: FileAnnotation) => void = undefined;
  onChange: (id: string, comment?: string) => Promise<void> = async () => {};
  @State private expanded: boolean = false;
  @State private editing: string = '';
  @State private comment: string = '';
  @State private saving: boolean = false;

  private async change(id: string, comment?: string): Promise<void> {
    if (this.saving || this.disabled) { return; }
    this.saving = true;
    try {
      await this.onChange(id, comment);
      this.editing = '';
    } catch (error) {
      showNotice(this.getUIContext(), { message: (error as Error).message });
    } finally { this.saving = false; }
  }

  @Builder
  private reference(item: FileAnnotation, index: number, linked: boolean) {
    Row({ space: 6 }) {
      Text(String(index + 1)).fontSize(12).fontWeight(FontWeight.Medium).width(24).height(24)
        .borderRadius(8).textAlign(TextAlign.Center).backgroundColor(this.appearance.accentContainer).fontColor(this.appearance.onAccentContainer)
      Column({ space: 2 }) {
        Text(fileAnnotationLabel(item)).fontSize(13).fontWeight(FontWeight.Medium)
          .fontColor(linked ? this.appearance.accent : $r('app.color.text_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(item.path.split('/').pop()).fontSize(11).fontColor($r('app.color.text_secondary'))
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      if (linked) {
        SymbolGlyph($r('sys.symbol.arrow_up_right')).fontSize(12).fontColor([this.appearance.accent]).accessibilityLevel('no')
      }
    }.width('100%')
  }

  @Builder
  private entry(item: FileAnnotation, index: number) {
    Column({ space: Space.sm }) {
      Row({ space: 6 }) {
        if (this.onOpenFile && item.kind === 'slide' && item.slide && /\.pptx$/i.test(item.path)) {
          Button({ type: ButtonType.Normal }) { this.reference(item, index, true) }
            .id('slide-annotation-link-' + item.id).backgroundColor(Color.Transparent).padding(0)
            .constraintSize({ minHeight: 40 }).layoutWeight(1).borderRadius(8).hoverEffect(HoverEffect.Highlight)
            .accessibilityText(t('查看批注位置') + ' · ' + item.path + ' · ' + fileAnnotationLabel(item))
            .enabled(!this.saving && !this.editing).onClick(() => this.onOpenFile?.(item.path, item))
        } else {
          Column() { this.reference(item, index, false) }.layoutWeight(1)
        }
        if (this.editable) {
          IconButton({ icon: $r('sys.symbol.square_and_pencil'), label: t('编辑批注'), iconSize: 15,
            disabled: this.disabled || this.saving, onTap: () => { this.editing = item.id; this.comment = item.comment; } })
          IconButton({ icon: $r('sys.symbol.trash'), label: t('删除批注'), iconSize: 15,
            disabled: this.disabled || this.saving, onTap: () => this.change(item.id) })
        }
      }.width('100%')
      if (this.editing === item.id) {
        TextArea({ text: this.comment }).fontFamily(this.appearance.fontFamily).maxLength(MAX_ANNOTATION_COMMENT).height(70)
          .onChange((text) => { this.comment = text; })
        Row({ space: Space.sm }) {
          Button(t('取消')).attributeModifier(Btn.tonalSmall).onClick(() => { this.editing = ''; })
          Button(t('保存')).attributeModifier(Btn.primarySmall).enabled(!this.saving && !this.disabled && this.comment.trim().length > 0)
            .onClick(() => this.change(item.id, this.comment))
        }.justifyContent(FlexAlign.End).width('100%')
      } else {
        Text(item.comment).fontFamily(this.appearance.fontFamily).fontSize(14).lineHeight(21)
          .fontColor($r('app.color.text_primary')).width('100%')
      }
    }.padding({ top: Space.md, bottom: Space.md, left: Space.md, right: Space.md })
    .width('100%').alignItems(HorizontalAlign.Start)
  }

  build() {
    Column({ space: Space.xs }) {
      if (this.expanded) {
        Scroll() {
          Column() {
            ForEach(this.items, (item: FileAnnotation, index: number) => {
              if (index > 0) {
                Divider().strokeWidth(0.5).color($r('app.color.divider')).margin({ left: Space.md, right: Space.md })
              }
              this.entry(item, index)
            }, (item: FileAnnotation, index: number) => item.id + ':' + index + ':' + item.version + ':' + item.comment)
          }.width('100%')
        }.constraintSize({ maxHeight: 238 }).scrollBar(BarState.Auto).width('100%')
          .backgroundColor($r('app.color.surface')).borderRadius(Radius.md)
          .border({ width: 0.5, color: $r('app.color.divider') })
      }
      Button(this.items.some((item: FileAnnotation) => item.insert !== undefined) ? t('{0} 条改稿要求', [this.items.length]) :
        t('{0} 条批注', [this.items.length])).fontFamily(this.appearance.fontFamily).attributeModifier(Btn.tonalSmall)
        .id(this.editable ? 'draft-file-annotations' : 'sent-file-annotations')
        .onClick(() => { this.expanded = !this.expanded; this.editing = ''; })
    }.alignItems(this.editable ? HorizontalAlign.Start : HorizontalAlign.End)
  }
}
