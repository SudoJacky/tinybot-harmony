import { AppearanceStyle } from '../common/AppearanceStyle';
import { chevronGlyph } from '../common/Chevron';
import { settingsIcon } from '../common/SettingsIcons';
import { Motion, Radius, Space } from '../common/Theme';
import { getLocale, t } from '../model/I18n';
import { settingsEntry, SettingsSearchItem } from '../model/SettingsSearch';
import { readAppInformation } from '../services/AppInformation';

const TILE_LABEL_SIZE = 12;

interface TileOptions {
  appearance: AppearanceStyle;
  item: SettingsSearchItem;
  canEdit: boolean;
  compId: string;
  width: string;
  onTap: () => void;
}

@Builder
export function settingsTile($$: TileOptions) {
  Button({ type: ButtonType.Normal }) {
    Column({ space: 10 }) {
      settingsIcon($$.item.id, 26)
      Text(t($$.item.overviewLabel || $$.item.title)).fontFamily($$.appearance.fontFamily)
        .fontSize(TILE_LABEL_SIZE).lineHeight(16).fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_secondary')).textAlign(TextAlign.Center).maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
    }.width('100%').padding({ top: 16, bottom: 16, left: 3, right: 3 })
  }.id($$.compId).width($$.width).constraintSize({ minHeight: 84 }).padding(0).borderRadius(Radius.md)
    .backgroundColor(Color.Transparent).hoverEffect(HoverEffect.Highlight)
    .clickEffect($$.appearance.effectStrength > 0 ? Motion.press : null)
    .enabled(!$$.item.requiresEditable || $$.canEdit)
    .accessibilityText(t($$.item.title)).onClick(() => $$.onTap())
}

const ASSISTANT: SettingsSearchItem[] = [
  settingsEntry('models'), settingsEntry('add-provider'), settingsEntry('open-model-settings'), settingsEntry('open-image-generation'),
  settingsEntry('open-user-document'), settingsEntry('open-system-prompt'), settingsEntry('open-memory'), settingsEntry('assistant')
];
const TOOLS: SettingsSearchItem[] = [
  settingsEntry('open-skills'), settingsEntry('open-mcp'), settingsEntry('open-knowledge-base-settings'), settingsEntry('open-search-settings'),
  settingsEntry('open-mail-settings'), settingsEntry('open-sandbox-management'), settingsEntry('browser-enabled'), settingsEntry('tools')
];
const MORE: SettingsSearchItem[] = [
  settingsEntry('open-huawei-account'), settingsEntry('open-appearance'), settingsEntry('open-language'), settingsEntry('new-chat-on-startup'),
  settingsEntry('open-usage'), settingsEntry('open-storage'), settingsEntry('open-backup'), settingsEntry('experience-plan'),
  settingsEntry('open-help'), settingsEntry('about-feedback'), settingsEntry('open-rating'), settingsEntry('open-release-notes')
];
const DEVELOPER = settingsEntry('open-developer');
const ABOUT = settingsEntry('open-about');

@Component
export struct SettingsOverview {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop canEdit: boolean = true;
  @Prop developer: boolean = false;
  @State private tileWidth: string = '25%';
  private version: string = '';
  onSelect: (item: SettingsSearchItem) => void = () => {};

  aboutToAppear(): void {
    try { this.version = readAppInformation().versionName; }
    catch (error) { this.version = t('无法读取应用版本：{0}', [(error as Error).message]); }
  }

  private updateColumns(width: number): void {
    if (width <= 0) { return; }
    const ui = this.getUIContext();
    const labelSize = ui.px2vp(ui.fp2px(TILE_LABEL_SIZE));
    const minWidth = Math.max(76, labelSize * (getLocale() === 'en' ? 7.5 : 5) + 10);
    const available = width - 2 * Space.sm;
    this.tileWidth = available >= 4 * minWidth ? '25%' : available >= 3 * minWidth ? '33.33%' : '50%';
  }

  @Builder
  group(title: string, tiles: SettingsSearchItem[], first: boolean = false) {
    if (!first) {
      Divider().strokeWidth(0.5).color($r('app.color.divider'))
        .margin({ left: Space.sm, right: Space.sm, top: Space.sm }).accessibilityLevel('no')
    }
    Text(title).fontFamily(this.appearance.fontFamily).fontSize(18).lineHeight(24).fontWeight(FontWeight.Bold)
      .fontColor($r('app.color.text_primary')).width('100%').padding({ left: Space.sm, top: first ? 20 : 18, bottom: 10 })
      .accessibilityGroup(true)
    Flex({ wrap: FlexWrap.Wrap }) {
      ForEach(tiles, (item: SettingsSearchItem) => {
        settingsTile({ appearance: this.appearance, item: item, canEdit: this.canEdit,
          compId: 'settings-tile-' + item.id, width: this.tileWidth, onTap: () => this.onSelect(item) })
      }, (item: SettingsSearchItem) => item.id)
    }.width('100%')
  }

  build() {
    Column({ space: Space.lg }) {
      Column() {
        this.group(t('模型与助手'), ASSISTANT, true)
        this.group(t('工具与连接'), TOOLS)
        this.group(t('更多'), this.developer ? MORE.concat([DEVELOPER]) : MORE)
      }.width('100%').backgroundColor($r('app.color.surface')).borderRadius(Radius.lg)
        .padding({ left: Space.sm, right: Space.sm, top: 4, bottom: Space.lg })
        .onAreaChange((_old: Area, area: Area) => this.updateColumns(Number(area.width)))
      Button({ type: ButtonType.Normal }) {
        Row({ space: Space.lg }) {
          settingsIcon(ABOUT.id, 24)
          Text(t(ABOUT.title)).fontFamily(this.appearance.fontFamily).fontSize(16).lineHeight(22).fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary')).layoutWeight(1)
          Row({ space: Space.xs }) {
            Text(this.version).fontFamily(this.appearance.fontFamily).fontSize(14).fontWeight(FontWeight.Regular)
              .fontColor($r('app.color.text_tertiary')).maxLines(1)
            chevronGlyph({ pointing: 'right', subtle: true })
          }
        }.width('100%')
      }.width('100%').constraintSize({ minHeight: 64 }).padding({ left: 18, right: 16 }).borderRadius(Radius.lg)
        .id('settings-tile-open-about').backgroundColor($r('app.color.surface')).hoverEffect(HoverEffect.Highlight)
        .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
        .accessibilityText(t(ABOUT.title) + ' ' + this.version).onClick(() => this.onSelect(ABOUT))
    }.width('100%').padding({ top: Space.sm, bottom: Space.sm })
  }
}
