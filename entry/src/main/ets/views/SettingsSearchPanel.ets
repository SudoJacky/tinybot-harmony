import { AppearanceStyle } from '../common/AppearanceStyle';
import { PageStyles } from '../common/PageStyles';
import { Font, Motion, Radius, Space } from '../common/Theme';
import { GroupCard, NavRow, RowDivider, SettingsGlyph } from '../common/Widgets';
import { t } from '../model/I18n';
import { SETTINGS_SHORTCUTS, SHORTCUT_LABELS, SettingsSearchItem, findSettings, settingsSectionTitle } from '../model/SettingsSearch';
import { ChatViewModel } from '../viewmodel/ChatViewModel';

@Component
struct SettingsSearchResults {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop items: SettingsSearchItem[] = [];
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
    if (this.shortcuts) {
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
  onSelect: (item: SettingsSearchItem) => void = () => {};
  private scroller: Scroller = new Scroller();

  private queryChanged(): void { this.scroller.scrollTo({ xOffset: 0, yOffset: 0 }); }

  build() {
    Column() {
      Scroll(this.scroller) {
        Column() {
          SettingsSearchResults({ shortcuts: !this.query.trim(),
            items: this.query.trim() ? findSettings(this.query, this.app.providerProfiles, this.developerEnabled) : SETTINGS_SHORTCUTS,
            locale: this.locale, editable: (!this.app.sharedBusy || this.app.saving) && !this.app.saveError, onSelect: this.onSelect })
        }.attributeModifier(PageStyles.form).padding({ left: Space.page, right: Space.page, top: Space.sm, bottom: Space.xl })
      }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off)
    }.width('100%').height('100%').backgroundColor($r('app.color.page_background'))
  }
}
