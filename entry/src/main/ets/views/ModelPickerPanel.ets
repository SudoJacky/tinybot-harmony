import { AppearanceStyle } from '../common/AppearanceStyle';
import { t } from '../model/I18n';
import { ChatViewModel, ThreadViewModel } from '../viewmodel/ChatViewModel';
import { ModelChoice, providerModelSpec } from '../model/ProviderProfiles';
import { ModelMedia } from '../model/ModelMetadata';
import { modelMediaGlyphs } from './ModelMediaGlyphs';
import { Font, Radius, Space, Styles, Motion } from '../common/Theme';
import { providerGlyph } from '../common/ProviderBrand';
import { chevronGlyph } from '../common/Chevron';
import { noticeBanner, emptyState, IconButton } from '../common/Widgets';
import { KeyCode } from '@kit.InputKit';
import { resultStep } from '../common/KeyboardShortcuts';
import { keycap } from '../common/Keycap';
import { Diagnostics } from '../model/Diagnostics';

class ProviderGroup {
  providerId: string;
  name: string;
  choices: ModelChoice[] = [];
  offset: number = 0;

  constructor(providerId: string, name: string) {
    this.providerId = providerId;
    this.name = name;
  }
}

@Component
export struct ModelPickerPanel {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink app: ChatViewModel;
  @ObjectLink thread: ThreadViewModel;
  @Prop remote: boolean = false;
  @Prop desktop: boolean = false;
  onBack: () => void = () => {};
  @Prop hasEffortPage: boolean = false;
  onSettings: () => void = () => {};
  @State private query: string = '';
  @State private folded: string[] = [];
  @State private cursor: number = 0;
  private scroller: ListScroller = new ListScroller();
  private composing: boolean = false;
  private focusedOnce: boolean = false;
  private pageSize: number = 4;

  private expanded(id: string): boolean {
    return !!this.query.trim() || !this.folded.includes(id);
  }

  private toggleGroup(id: string): void {
    if (this.query.trim()) { return; }
    this.cursor = 0;
    this.getUIContext().animateTo({ duration: this.appearance.effectStrength > 0 ? (this.desktop ? Motion.desktop : Motion.fast) : 0,
      curve: Motion.standard }, () => {
      this.folded = this.folded.includes(id) ? this.folded.filter((item) => item !== id) : this.folded.concat([id]);
    });
  }

  // Alternating plain and matching runs keep punctuation and the original model ID intact.
  private runs(value: string): string[] {
    const words = this.query.trim().toLocaleLowerCase().split(/\s+/);
    const label = value.toLocaleLowerCase();
    const parts: string[] = [];
    let start = 0;
    for (let i = 0; i < label.length; i++) {
      let length = 0;
      for (const word of words) {
        if (word.length > length && label.startsWith(word, i)) { length = word.length; }
      }
      if (!length) { continue; }
      parts.push(value.slice(start, i), value.slice(i, i + length));
      start = i + length;
      i = start - 1;
    }
    parts.push(value.slice(start));
    return parts;
  }

  @Builder
  highlighted(value: string) {
    if (this.query.trim()) {
      ForEach(this.runs(value), (part: string, index: number) => {
        if (index % 2) {
          Span(part).fontWeight(FontWeight.Bold).fontColor(this.appearance.accent)
        } else {
          Span(part)
        }
      }, (part: string, index: number) => index + ':' + part)
    } else {
      Span(value)
    }
  }

  private groups(): ProviderGroup[] {
    const words = this.query.trim().toLocaleLowerCase().split(/\s+/);
    const result: ProviderGroup[] = [];
    for (const choice of this.app.modelChoices) {
      const label = (choice.providerName + ' ' + choice.modelId + ' ' + (choice.alias || '')).toLocaleLowerCase();
      if (!words.every((word) => label.includes(word))) { continue; }
      let group = result.find((item: ProviderGroup) => item.providerId === choice.providerId);
      if (!group) {
        group = new ProviderGroup(choice.providerId, choice.providerName);
        result.push(group);
      }
      if (this.isCurrent(choice)) { group.choices.unshift(choice); }
      else { group.choices.push(choice); }
    }
    const current = result.findIndex((group) => group.providerId === this.thread.modelRef?.providerId);
    if (current > 0) { result.unshift(result.splice(current, 1)[0]); }
    if (this.desktop) {
      let offset = 0;
      for (const group of result) {
        group.offset = offset;
        if (this.expanded(group.providerId)) { offset += group.choices.length; }
      }
    }
    return result;
  }

  private filter(value: string): void {
    if (this.query === value) { return; }
    this.query = value;
    this.cursor = 0;
    this.scroller.scrollEdge(Edge.Top);
  }

  private selectedGroup(groups: ProviderGroup[]): number {
    return groups.findIndex((group) => this.expanded(group.providerId) &&
      this.cursor >= group.offset && this.cursor < group.offset + group.choices.length);
  }

  private handleKey(event: KeyEvent): boolean {
    if (this.composing || event.type !== KeyType.Down) { return false; }
    if (event.keyCode === KeyCode.KEYCODE_ESCAPE) {
      event.stopPropagation();
      if (this.hasEffortPage) { this.getUIContext().getFocusController().activate(true); }
      this.onBack();
      return true;
    }
    const step = resultStep(event, this.pageSize);
    if (!step) { return false; }
    const groups = this.groups();
    const total = groups.reduce((count: number, group: ProviderGroup) =>
      count + (this.expanded(group.providerId) ? group.choices.length : 0), 0);
    if (total === 0) { return false; }
    this.cursor = Math.min(total - 1, Math.max(0, this.cursor + step));
    const index = this.selectedGroup(groups);
    try { this.scroller.scrollToItemInGroup(index, this.cursor - groups[index].offset, false, ScrollAlign.AUTO); }
    catch (error) { Diagnostics.log('warn', 'navigation', 'model_scroll_failed', undefined, error as Error); }
    event.stopPropagation();
    return true;
  }

  private async choose(choice: ModelChoice, keyboard: boolean = false): Promise<void> {
    if (this.app.busy || this.thread.archived || this.app.saveError) { return; }
    if (await this.app.selectModel(choice.providerId, choice.modelId)) {
      if (keyboard && this.hasEffortPage) { this.getUIContext().getFocusController().activate(true); }
      this.onBack();
    }
  }

  private async confirm(): Promise<void> {
    if (this.composing) { return; }
    const groups = this.groups();
    const group = groups[this.selectedGroup(groups)];
    if (group) { await this.choose(group.choices[this.cursor - group.offset], true); }
  }

  private isCurrent(choice: ModelChoice): boolean {
    return this.thread.modelRef?.providerId === choice.providerId && this.thread.modelRef?.modelId === choice.modelId;
  }

  private isDefault(choice: ModelChoice): boolean {
    const model = this.app.defaultChatModel;
    return model?.providerId === choice.providerId && model?.modelId === choice.modelId;
  }

  private modelMedia(choice: ModelChoice): ModelMedia | undefined {
    const profile = this.app.providerProfiles.find((item) => item.id === choice.providerId);
    return profile ? providerModelSpec(profile.protocol, profile.baseUrl, choice.modelId, profile.modelSpecs)?.media : undefined;
  }

  @Builder
  groupHeader(group: ProviderGroup) {
    Row({ space: 7 }) {
      providerGlyph({ preset: this.app.providerProfiles.find((item) => item.id === group.providerId)?.presetId || '', iconSize: 18 })
      Text() { this.highlighted(group.name) }
        .fontFamily(this.appearance.fontFamily).fontSize(13).fontWeight(FontWeight.Medium)
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1).fontColor($r('app.color.text_secondary'))
      Text(String(group.choices.length)).fontSize(11).fontColor($r('app.color.text_secondary'))
        .padding({ left: 6, right: 6 }).height(18).borderRadius(9).backgroundColor($r('app.color.surface_variant'))
      if (!this.query.trim()) {
        chevronGlyph({ pointing: 'down', subtle: true, angle: this.expanded(group.providerId) ? 0 : -90 })
      }
    }.id('picker-provider-' + group.providerId).width('100%').height(this.desktop ? 34 : 42)
      .focusable(this.desktop && !this.query.trim()).focusOnTouch(false)
      .padding({ left: 10, right: 12 }).backgroundColor($r('app.color.surface'))
      .hoverEffect(this.query.trim() ? HoverEffect.None : HoverEffect.Highlight)
      .accessibilityGroup(true).accessibilityText(this.query.trim() ? group.name :
        (this.expanded(group.providerId) ? t('收起') : t('展开')) + ' ' + group.name)
      .onClick(this.query.trim() ? undefined : () => this.toggleGroup(group.providerId))
  }

  @Builder
  choiceRow(choice: ModelChoice, media: ModelMedia | undefined, index: number) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: Space.sm }) {
        Column({ space: 2 }) {
          Row({ space: Space.xs }) {
            Text() { this.highlighted(choice.alias || choice.modelId) }
              .fontFamily(this.appearance.fontFamily).fontSize(Font.small).maxLines(2)
              .flexShrink(1).constraintSize({ minWidth: 0 }).textOverflow({ overflow: TextOverflow.Ellipsis })
              .fontWeight(this.isCurrent(choice) ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.isCurrent(choice) ? this.appearance.onAccentContainer : $r('app.color.text_primary'))
            if (media) { modelMediaGlyphs({ appearance: this.appearance, media: media }) }
          }.width('100%')
          if (choice.alias) {
            Text() { this.highlighted(choice.modelId) }
              .fontFamily(this.appearance.fontFamily).fontSize(11).fontColor($r('app.color.text_secondary'))
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          if (this.isDefault(choice)) {
            Text(t('新对话默认')).fontFamily(this.appearance.fontFamily).fontSize(11).fontColor($r('app.color.text_secondary'))
          }
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        if (this.desktop) {
          keycap({ appearance: this.appearance, chord: 'Enter', selectionHint: index === this.cursor })
        }
        if (this.isCurrent(choice)) {
          SymbolGlyph($r('sys.symbol.checkmark_circle_fill')).fontSize(20).fontColor([this.appearance.accent])
            .accessibilityLevel('no')
        }
      }.width('100%')
    }.id('choose-model-' + choice.providerId + '-' + choice.modelId)
    .width('100%').constraintSize({ minHeight: this.desktop ? 40 : 46 }).padding({ left: 12, right: 10, top: 8, bottom: 8 })
    .attributeModifier(Styles.ghost)
    .backgroundColor(this.desktop ? (index === this.cursor ? $r('app.color.selection') : Color.Transparent) :
      (this.isCurrent(choice) ? this.appearance.accentContainer : Color.Transparent))
    .animation(this.desktop && this.appearance.effectStrength > 0 ? { duration: Motion.desktop, curve: Motion.standard } : null)
    .borderRadius(this.desktop ? Radius.sm : Radius.md).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
    .accessibilitySelected(this.isCurrent(choice))
    .focusOnTouch(false).enabled(!this.app.busy && !this.thread.archived && !this.app.saveError)
    .onClick(() => this.choose(choice))
  }

  @Builder
  choices() {
    if (this.groups().length === 0) {
      Column() {
        emptyState({ appearance: this.appearance, icon: $r('sys.symbol.magnifyingglass'), title: t('没有匹配的模型'), compact: true })
      }.layoutWeight(1).width('100%').justifyContent(FlexAlign.Center)
    } else {
      List({ scroller: this.scroller, space: Space.xs }) {
        ForEach(this.groups(), (group: ProviderGroup) => {
          ListItemGroup({ header: this.groupHeader(group), space: Space.xs }) {
            ForEach(this.expanded(group.providerId) ? group.choices : [], (choice: ModelChoice, index: number) => {
              ListItem() { this.choiceRow(choice, this.modelMedia(choice), group.offset + index) }
            }, (choice: ModelChoice) => choice.providerId + '/' + choice.modelId)
          }
        }, (group: ProviderGroup) => group.offset + ':' + group.providerId + ':' + group.name + ':' +
          JSON.stringify(group.choices.map((choice: ModelChoice) => [choice.modelId, choice.alias])))
      }.layoutWeight(1).width('100%').padding({ right: this.desktop ? 6 : 0 })
        .scrollBar(this.desktop ? BarState.Auto : BarState.Off).sticky(StickyStyle.Header)
        .edgeEffect(this.desktop ? EdgeEffect.None : EdgeEffect.Spring)
        .onAreaChange((_old: Area, area: Area) => { this.pageSize = Math.max(1, Math.floor((Number(area.height) - 34) / 44)); })
    }
  }

  @Builder
  desktopSearch() {
    Row({ space: 4 }) {
      if (this.hasEffortPage) {
        IconButton({ chevron: 'left', diameter: 32, label: t('返回'), compId: 'model-back', onTap: this.onBack })
      }
      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.magnifyingglass')).fontSize(15).fontColor([$r('app.color.text_secondary')])
        TextInput({ text: this.query, placeholder: t('搜索服务或模型') }).id('model-search').layoutWeight(1).height(36)
          .fontFamily(this.appearance.fontFamily).fontSize(14).padding(0).backgroundColor(Color.Transparent)
          .fontColor($r('app.color.text_primary')).cancelButton({ style: CancelButtonStyle.INPUT })
          .accessibilityText(t('搜索服务或模型')).enterKeyType(EnterKeyType.Go).defaultFocus(true)
          .onVisibleAreaChange([0], (visible: boolean) => {
            if (visible && !this.focusedOnce) {
              this.focusedOnce = true;
              this.getUIContext().getFocusController().requestFocus('model-search');
            }
          })
          .onKeyEvent((event: KeyEvent) => this.handleKey(event))
          .onChange((value: string, preview?: PreviewText) => {
            this.composing = !!preview?.value;
            if (!this.composing) { this.filter(value); }
          })
          .onBlur(() => { this.composing = false; })
          .onSubmit(() => this.confirm())
      }.layoutWeight(1).height(36).padding({ left: 12, right: 6 }).borderRadius(Radius.sm)
        .backgroundColor($r('app.color.surface_variant'))
    }.width('100%')
  }

  build() {
    Column({ space: Space.sm }) {
      if (this.desktop) {
        this.desktopSearch()
      } else {
        Search({ value: this.query, placeholder: t("搜索服务或模型") }).textFont({ family: this.appearance.fontFamily })
          .placeholderFont({ family: this.appearance.fontFamily }).id('model-search').height(44).borderRadius(Radius.sm)
          .enableKeyboardOnFocus(false)
          .backgroundColor($r('app.color.surface_variant')).placeholderColor($r('app.color.text_tertiary'))
          .onChange((value: string) => this.filter(value))
      }
      if (this.app.modelChoices.length === 0) {
        Column() {
          emptyState({ appearance: this.appearance, icon: $r('sys.symbol.cloud'), title: t('尚无已启用的模型服务'), compact: true,
            caption: this.remote ? t('请先在执行设备配置可用模型。') : '',
            actionLabel: this.remote ? '' : t('添加模型服务'), actionId: 'picker-add-provider', onAction: () => this.onSettings() })
        }.layoutWeight(1).width('100%').justifyContent(FlexAlign.Center)
      } else {
        this.choices()
      }
      if (this.app.error.length > 0) { noticeBanner({ appearance: this.appearance, text: this.app.error, compId: 'model-picker-error' }) }
    }.padding(Space.sm).width('100%').height('100%')
  }
}
