import { AppearanceStyle } from '../common/AppearanceStyle';
import { PageStyles } from '../common/PageStyles';
import { Font, Motion, Radius, Space } from '../common/Theme';
import { GroupCard, NavRow, RowDivider, SettingsGlyph } from '../common/Widgets';
import { t } from '../model/I18n';
import { KeyCode } from '@kit.InputKit';
import { Keycap } from '../common/Keycap';
import { resultStep } from '../common/KeyboardShortcuts';
import { SETTINGS_SHORTCUTS, SHORTCUT_LABELS, SettingsSearchItem, findSettings, settingsSectionTitle } from '../model/SettingsSearch';
import { ChatViewModel } from '../viewmodel/ChatViewModel';

@Component
struct SettingsSearchResults {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop items: SettingsSearchItem[] = [];
  @Prop desktop: boolean = false;
  @Prop @Watch('resetSelection') query: string = '';
  @State private index: number = 0;
  private scroller: Scroller = new Scroller();
  private composing: boolean = false;
  private visibleCount: number = 1;
  onChange: (value: string) => void = () => {};
  onClose: () => void = () => {};
  onInputVisible: () => void = () => {};
  @Prop locale: string = 'zh-CN';
  @Prop editable: boolean = true;
  @Prop shortcuts: boolean = false;
  onSelect: (item: SettingsSearchItem) => void = () => {};

  private unavailable(item: SettingsSearchItem): boolean {
    return item.requiresEditable === true && !this.editable;
  }

  private select(item: SettingsSearchItem): void {
    if (this.unavailable(item)) { return; }
    this.getUIContext().getFocusController().clearFocus();
    this.onSelect(item);
  }

  private icon(item: SettingsSearchItem): Resource {
    switch (item.id) {
      case 'open-memory': return $r('sys.symbol.bookmark_notepad');
      case 'auto-memory':
      case 'open-skills': return $r('sys.symbol.wand_and_stars');
      case 'auto-compact': return $r('sys.symbol.list_bullet');
      case 'open-language': return $r('sys.symbol.translate');
      case 'open-usage': return $r('sys.symbol.clock');
      case 'open-search-settings': return $r('sys.symbol.magnifyingglass');
      case 'open-backup': return $r('sys.symbol.folder_badge_plus');
    }
    switch (item.section) {
      case 'account': return $r('sys.symbol.person');
      case 'models': return item.route === 'model-settings' ? $r('sys.symbol.person_2') : $r('sys.symbol.cloud');
      case 'assistant': return $r('sys.symbol.person_text_rectangle');
      case 'tools': return $r('sys.symbol.wrench_and_screwdriver');
      case 'appearance': return $r('sys.symbol.paintpalette');
      case 'data': return $r('sys.symbol.externaldrive');
      default: return $r('sys.symbol.questionmark_circle');
    }
  }

  private tint(item: SettingsSearchItem): ResourceColor {
    if (item.section === 'models' || item.id === 'open-language') { return $r('app.color.model_text_ink'); }
    if (item.id === 'open-skills' || item.id === 'open-backup' || item.id === 'open-user-document' ||
      item.id === 'auto-memory' || item.section === 'appearance') { return $r('app.color.model_image_ink'); }
    return this.appearance.accent;
  }

  private selection(): number {
    if (this.items[this.index] && !this.unavailable(this.items[this.index])) { return this.index; }
    return this.items.findIndex((item) => !this.unavailable(item));
  }

  private resetSelection(): void {
    this.index = 0;
    this.scroller.scrollEdge(Edge.Top);
  }

  private handleKey(event: KeyEvent): boolean {
    if (this.composing || event.type !== KeyType.Down) { return false; }
    if (event.keyCode === KeyCode.KEYCODE_ESCAPE) {
      event.stopPropagation(); this.onClose(); return true;
    }
    const step = resultStep(event, this.visibleCount);
    const current = this.selection();
    if (!step || current < 0) { return false; }
    const direction = step > 0 ? 1 : -1;
    const target = Math.max(0, Math.min(this.items.length - 1, current + step));
    let next = current;
    for (let i = current + direction; i >= 0 && i < this.items.length; i += direction) {
      if (!this.unavailable(this.items[i])) {
        next = i;
        if ((i - target) * direction >= 0) { break; }
      }
    }
    this.index = next;
    this.scroller.scrollToIndex(next, false, ScrollAlign.AUTO);
    event.stopPropagation();
    return true;
  }

  private confirmResult(): void {
    const index = this.selection();
    if (index >= 0 && !this.composing) { this.select(this.items[index]); }
  }

  @Builder
  desktopResult(item: SettingsSearchItem, index: number) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 10 }) {
        SettingsGlyph({ icon: this.icon(item), tint: this.tint(item) })
        Text(item.route === 'provider' ? item.title : t(item.title)).fontFamily(this.appearance.fontFamily)
          .fontSize(15).fontColor($r('app.color.text_primary')).layoutWeight(1).maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(item.group ? t(item.group) : settingsSectionTitle(item.section)).fontFamily(this.appearance.fontFamily)
          .fontSize(12).fontColor($r('app.color.text_secondary')).constraintSize({ maxWidth: '32%' }).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Keycap({ chord: 'Enter' }).visibility(index === this.selection() ? Visibility.Visible : Visibility.Hidden)
          .accessibilityLevel('no-hide-descendants')
      }.width('100%')
    }.id('settings-result-' + item.id).width('100%').constraintSize({ minHeight: 44 })
      .padding({ left: 10, right: 10, top: 6, bottom: 6 }).borderRadius(Radius.md)
      .enabled(!this.unavailable(item)).accessibilitySelected(index === this.selection()).focusOnTouch(false)
      .backgroundColor(index === this.selection() ? $r('app.color.selection') : Color.Transparent)
      .animation(this.appearance.effectStrength > 0 ? { duration: Motion.desktop, curve: Motion.standard } : null)
      .hoverEffect(HoverEffect.Highlight).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
      .onClick(() => this.select(item))
  }

  @Builder
  desktopFinder() {
    Column({ space: Space.sm }) {
      Row({ space: 10 }) {
        SymbolGlyph($r('sys.symbol.magnifyingglass')).fontSize(16).fontColor([$r('app.color.text_secondary')])
        TextInput({ text: this.query, placeholder: t('搜索设置') }).id('settings-search-input')
          .fontFamily(this.appearance.fontFamily).fontSize(15).layoutWeight(1).height(38).maxLength(120).padding(0)
          .fontColor($r('app.color.text_primary')).backgroundColor(Color.Transparent).enterKeyType(EnterKeyType.Go)
          .cancelButton({ style: CancelButtonStyle.INPUT }).accessibilityText(t('搜索设置')).defaultFocus(true)
          .onVisibleAreaChange([0], (visible: boolean) => { if (visible) { this.onInputVisible(); } })
          .onKeyEvent((event: KeyEvent) => this.handleKey(event))
          .onChange((value: string, preview?: PreviewText) => {
            this.composing = !!preview?.value;
            if (!this.composing) { this.onChange(value); }
          })
          .onBlur(() => { this.composing = false; })
          .onSubmit(() => this.confirmResult())
        Button('Esc').id('close-settings-search').fontSize(12).height(26).padding({ left: 8, right: 8 })
          .borderRadius(Radius.sm).backgroundColor($r('app.color.surface_variant')).fontColor($r('app.color.text_secondary'))
          .accessibilityText(t('关闭搜索')).onClick(this.onClose)
      }.id('settings-search-pill').width('100%').height(40).padding({ left: 12, right: 7 })
        .border({ width: 1, color: this.appearance.accentOutline })
        .backgroundColor($r('app.color.surface')).borderRadius(Radius.md)
      List({ scroller: this.scroller, space: 2 }) {
        if (!this.items.length) {
          ListItem() {
            Text(t('没有匹配项')).id('settings-search-empty').fontFamily(this.appearance.fontFamily)
              .fontSize(Font.small).fontColor($r('app.color.text_secondary')).width('100%')
              .textAlign(TextAlign.Center).padding({ top: 36 })
          }
        }
        ForEach(this.items, (item: SettingsSearchItem, index: number) => {
          ListItem() { this.desktopResult(item, index) }
        }, (item: SettingsSearchItem, index: number) => this.locale + ':' + index + ':' + item.id + ':' + item.title)
      }.width('100%').layoutWeight(1).scrollBar(BarState.Auto).edgeEffect(EdgeEffect.None)
        .onScrollIndex((first: number, last: number) => { this.visibleCount = Math.max(1, last - first + 1); })
    }.attributeModifier(PageStyles.form).height('100%').padding({ left: Space.page, right: Space.page, top: 10, bottom: Space.page })
      .transition(this.appearance.effectStrength > 0 ?
        TransitionEffect.asymmetric(Motion.rise(0, -4), TransitionEffect.IDENTITY) : TransitionEffect.IDENTITY)
  }

  @Builder
  shortcut(item: SettingsSearchItem) {
    Button({ type: ButtonType.Normal }) {
      Column({ space: Space.sm }) {
        SettingsGlyph({ icon: this.icon(item), tint: this.tint(item) })
        Text(t(SHORTCUT_LABELS[item.id])).fontFamily(this.appearance.fontFamily).fontSize(Font.small)
          .fontColor($r('app.color.text_primary')).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          .textAlign(TextAlign.Center)
      }.width('100%')
    }.id('settings-shortcut-' + item.id).width('100%').constraintSize({ minHeight: 82 })
      .padding({ top: Space.sm, bottom: Space.sm, left: Space.xs, right: Space.xs })
      .backgroundColor(Color.Transparent).borderRadius(Radius.md)
      .enabled(!this.unavailable(item)).accessibilityText(t(item.title))
      .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null).onClick(() => this.select(item))
  }

  build() {
    if (this.desktop) {
      this.desktopFinder()
    } else if (this.shortcuts) {
      GridRow({ columns: 3, gutter: Space.xs }) {
        ForEach(this.items, (item: SettingsSearchItem) => {
          GridCol() { this.shortcut(item) }
        }, (item: SettingsSearchItem) => this.locale + ':' + item.id)
      }.width('100%').padding(Space.sm).borderRadius(Radius.lg).backgroundColor($r('app.color.surface'))
        .transition(this.appearance.effectStrength > 0 ?
          TransitionEffect.asymmetric(Motion.rise(0, 6), TransitionEffect.IDENTITY) : TransitionEffect.IDENTITY)
    } else if (this.items.length === 0) {
      Text(t('没有匹配项')).id('settings-search-empty').fontFamily(this.appearance.fontFamily).fontSize(Font.body)
        .fontColor($r('app.color.text_secondary')).width('100%').textAlign(TextAlign.Center).padding({ top: Space.xl })
    } else {
      GroupCard() {
        Column() {
          ForEach(this.items, (item: SettingsSearchItem, index: number) => {
            if (index > 0) { RowDivider({ inset: 58 }) }
            NavRow({ icon: this.icon(item), iconTint: this.tint(item),
              title: item.route === 'provider' ? item.title : t(item.title), compId: 'settings-result-' + item.id,
              subtitle: item.group ? t(item.group) : settingsSectionTitle(item.section), disabled: this.unavailable(item),
              onTap: () => this.select(item) })
          }, (item: SettingsSearchItem, index: number) => this.locale + ':' + index + ':' + item.id + ':' + item.title)
        }
      }
    }
  }
}

@Component
export struct SettingsSearchPanel {
  @StorageProp('tinybot.developer.enabled') private developerEnabled: boolean = false;
  @StorageProp('tinybot.locale') private locale: string = 'zh-CN';
  @ObjectLink app: ChatViewModel;
  @Prop @Watch('queryChanged') query: string = '';
  @Prop desktop: boolean = false;
  onChange: (value: string) => void = () => {};
  onClose: () => void = () => {};
  onInputVisible: () => void = () => {};
  onSelect: (item: SettingsSearchItem) => void = () => {};
  private scroller: Scroller = new Scroller();

  private queryChanged(): void {
    if (!this.desktop) { this.scroller.scrollTo({ xOffset: 0, yOffset: 0 }); }
  }

  build() {
    Column() {
      if (this.desktop) {
        SettingsSearchResults({ desktop: true, query: this.query,
          items: this.query.trim() ? findSettings(this.query, this.app.providerProfiles, this.developerEnabled) : SETTINGS_SHORTCUTS,
          locale: this.locale, editable: (!this.app.sharedBusy || this.app.saving) && !this.app.saveError, onSelect: this.onSelect,
          onInputVisible: this.onInputVisible, onChange: this.onChange, onClose: this.onClose })
      } else {
        Scroll(this.scroller) {
          Column() {
            SettingsSearchResults({ shortcuts: !this.query.trim(),
              items: this.query.trim() ? findSettings(this.query, this.app.providerProfiles, this.developerEnabled) : SETTINGS_SHORTCUTS,
              locale: this.locale, editable: (!this.app.sharedBusy || this.app.saving) && !this.app.saveError, onSelect: this.onSelect })
          }.attributeModifier(PageStyles.form).padding({ left: Space.page, right: Space.page, top: Space.sm, bottom: Space.xl })
        }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off)
      }
    }.width('100%').height('100%').backgroundColor($r('app.color.page_background'))
  }
}
