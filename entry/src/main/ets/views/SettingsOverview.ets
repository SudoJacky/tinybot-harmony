import { AppearanceStyle } from '../common/AppearanceStyle';
import { chevronGlyph } from '../common/Chevron';
import { Motion, Radius, Space } from '../common/Theme';
import { getLocale, t } from '../model/I18n';
import { settingsEntry, SettingsSearchItem } from '../model/SettingsSearch';
import { readAppInformation } from '../services/AppInformation';

interface OverviewTile {
  item: SettingsSearchItem;
  label: string;
  path: string;
}

function tile(id: string, path: string): OverviewTile {
  const item = settingsEntry(id);
  return { item: item, label: item.overviewLabel || item.title, path: path };
}

// All glyphs share a 24-unit view box and a single stroke weight.
const ASSISTANT: OverviewTile[] = [
  tile('models', 'M12 2 22 7 12 12 2 7Z M2 12 12 17 22 12 M2 17 12 22 22 17'),
  tile('add-provider', 'M12 2a10 10 0 1 1 0 20a10 10 0 1 1 0-20 M7.5 12h9 M12 7.5v9'),
  tile('open-model-settings', 'M9 3h6v5H9Z M12 8v4 M5 16v-4h14v4 M2 16h6v5H2Z M16 16h6v5h-6Z'),
  tile('open-image-generation', 'M5 3h14q2 0 2 2v14q0 2-2 2H5q-2 0-2-2V5q0-2 2-2Z M3 17l5-5 4 4 4-5 5 5 M9 7a1 1 0 1 1 0 2a1 1 0 1 1 0-2'),
  tile('open-user-document', 'M5 3h14q2 0 2 2v11q0 2-2 2h-8l-6 4v-4q-2 0-2-2V5q0-2 2-2Z M7.5 8h9 M7.5 13h5'),
  tile('open-system-prompt', 'M3 5V3h18v2 M12 3v18 M8 21h8'),
  tile('open-memory', 'M12 5C11 1 5 2 5 7C1 8 1 13 4 15C2 20 9 24 12 19C15 24 22 20 20 15C23 13 23 8 19 7C19 2 13 1 12 5Z M12 5v14 M5 7q0 3 3 3 M19 7q0 3-3 3 M4 15q2-2 4 0 M20 15q-2-2-4 0'),
  tile('assistant', 'M3 6h4m5 0h9 M3 18h9m5 0h4 M9.5 3.5a2.5 2.5 0 1 1 0 5a2.5 2.5 0 1 1 0-5 M14.5 15.5a2.5 2.5 0 1 1 0 5a2.5 2.5 0 1 1 0-5')
];
const TOOLS: OverviewTile[] = [
  tile('open-skills', 'M3 18 15 6l3 3L6 21Z M11 10l3 3 M6 2v6 M3 5h6 M19 14v6 M16 17h6 M20 2v2 M19 3h2'),
  tile('open-mcp', 'M12 2a3 3 0 1 1 0 6a3 3 0 1 1 0-6 M5 15a3 3 0 1 1 0 6a3 3 0 1 1 0-6 M19 15a3 3 0 1 1 0 6a3 3 0 1 1 0-6 M10.5 8 6.5 15 M13.5 8 17.5 15 M8 18h8'),
  tile('open-knowledge-base-settings', 'M12 6Q8 3 2 4v15q6-1 10 2 4-3 10-2V4Q16 3 12 6v15'),
  tile('open-search-settings', 'M10.5 2.5a8 8 0 1 1 0 16a8 8 0 1 1 0-16 M16.5 16.5 22 22'),
  tile('open-mail-settings', 'M4 4.5h16q2 0 2 2v11q0 2-2 2H4q-2 0-2-2v-11q0-2 2-2Z M2.5 6 12 13 21.5 6'),
  tile('open-sandbox-management', 'M12 2 21 7v10l-9 5-9-5V7Z M3 7l9 5 9-5 M12 12v10 M7.5 4.5l9 5'),
  tile('browser-enabled', 'M12 2a10 10 0 1 1 0 20a10 10 0 1 1 0-20 M2 12h20 M12 2C6 7 6 17 12 22C18 17 18 7 12 2Z'),
  tile('tools', 'M12 2 4 5v6q0 7 8 11 8-4 8-11V5Z M8.5 11.5l2.5 2.5 5-5')
];
const MORE: OverviewTile[] = [
  tile('open-huawei-account', 'M12 2a4.5 4.5 0 1 1 0 9a4.5 4.5 0 1 1 0-9 M3.5 21q0-7 8.5-7t8.5 7'),
  tile('open-appearance', 'M12 2C6 2 2 6.5 2 12s4.5 10 10 10c3 0 3-2 2-4s0-3 2-3h2c6 0 5-13-6-13Z M7 11h.4 M10 7h.4 M15 7h.4 M18 11h.4'),
  tile('open-language', 'M2 6h12 M8 3v3 M12 6q-1 8-10 12 M5 9q1 4 6 7 M12 21l5-12 5 12 M14 17h6'),
  tile('new-chat-on-startup', 'M12 2v9 M6 5.5a9 9 0 1 0 12 0'),
  tile('open-usage', 'M3 21V11h4v10Z M10 21V3h4v18Z M17 21V7h4v14Z'),
  tile('open-storage', 'M3 7C3 2 21 2 21 7S3 12 3 7Z M3 7v10c0 5 18 5 18 0V7 M3 12c0 5 18 5 18 0'),
  tile('open-backup', 'M6 18a5 5 0 0 1-1-9.8A7 7 0 0 1 18.5 9a4.6 4.6 0 0 1-.5 9 M12 22V11 M8 15l4-4 4 4'),
  tile('experience-plan', 'M12 21 3.7 12.5C-1 7 6 0 12 6C18 0 25 7 20.3 12.5Z M6 12h3l2-3 2 6 2-3h3'),
  tile('open-help', 'M12 2a10 10 0 1 1 0 20a10 10 0 1 1 0-20 M8.8 9a3.2 3.2 0 1 1 5 2.5Q12 12.5 12 14 M12 17.5v.2'),
  tile('about-feedback', 'M21 11v8q0 2-2 2H5q-2 0-2-2V5q0-2 2-2h8 M9 15l1-4 9-9 3 3-9 9Z'),
  tile('open-rating', 'M12 2l3 6.3 7 1-5 5 1.2 7-6.2-3.4-6.2 3.4 1.2-7-5-5 7-1Z'),
  tile('open-release-notes', 'M4 3h16v18l-4-2-4 2-4-2-4 2Z M8 8h8 M8 13h5')
];
const DEVELOPER = tile('open-developer', 'M7 6 1.5 12 7 18 M17 6l5.5 6-5.5 6 M14 3l-4 18');
const ABOUT = settingsEntry('open-about');
const TILE_LABEL_SIZE = 12;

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
  glyph(path: string, size: number) {
    Shape() {
      Path().commands(path).fill(Color.Transparent).stroke($r('app.color.text_primary')).strokeWidth('1.95px')
        .strokeLineCap(LineCapStyle.Round).strokeLineJoin(LineJoinStyle.Round)
    }.viewPort({ x: 0, y: 0, width: '24px', height: '24px' }).width(size).height(size)
      .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
  }

  @Builder
  group(title: string, tiles: OverviewTile[], first: boolean = false) {
    if (!first) {
      Divider().strokeWidth(0.5).color($r('app.color.divider'))
        .margin({ left: Space.sm, right: Space.sm, top: Space.sm }).accessibilityLevel('no')
    }
    Text(title).fontFamily(this.appearance.fontFamily).fontSize(18).lineHeight(24).fontWeight(FontWeight.Bold)
      .fontColor($r('app.color.text_primary')).width('100%').padding({ left: Space.sm, top: first ? 20 : 18, bottom: 10 })
      .accessibilityGroup(true)
    Flex({ wrap: FlexWrap.Wrap }) {
      ForEach(tiles, (entry: OverviewTile) => {
        Button({ type: ButtonType.Normal }) {
          Column({ space: 10 }) {
            this.glyph(entry.path, 26)
            Text(t(entry.label)).fontFamily(this.appearance.fontFamily).fontSize(TILE_LABEL_SIZE).lineHeight(16).fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_secondary')).textAlign(TextAlign.Center).maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
          }.width('100%').padding({ top: 16, bottom: 16, left: 3, right: 3 })
        }.id('settings-tile-' + entry.item.id)
          .width(this.tileWidth).constraintSize({ minHeight: 84 }).padding(0).borderRadius(Radius.md)
          .backgroundColor(Color.Transparent).hoverEffect(HoverEffect.Highlight)
          .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
          .enabled(!entry.item.requiresEditable || this.canEdit)
          .accessibilityText(t(entry.item.title)).onClick(() => this.onSelect(entry.item))
      }, (entry: OverviewTile) => entry.item.id)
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
          this.glyph('M12 2a10 10 0 1 1 0 20a10 10 0 1 1 0-20 M12 11v6 M12 7v.2', 24)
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
