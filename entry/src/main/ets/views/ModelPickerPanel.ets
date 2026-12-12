import { AppearanceStyle } from '../common/AppearanceStyle';
import { t } from '../model/I18n';
import { ChatViewModel, ThreadViewModel } from '../viewmodel/ChatViewModel';
import { ModelChoice, providerModelSpec } from '../model/ProviderProfiles';
import { ModelMedia } from '../model/ModelMetadata';
import { ModelMediaGlyphs } from './ModelMediaGlyphs';
import { Font, Radius, Space, Styles, Motion } from '../common/Theme';
import { ProviderGlyph } from '../common/ProviderBrand';
import { Banner, EmptyState } from '../common/Widgets';

class ProviderGroup {
  providerId: string;
  name: string;
  choices: ModelChoice[] = [];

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
  onSelected: () => void = () => {};
  onSettings: () => void = () => {};
  @State private query: string = '';

  private groups(): ProviderGroup[] {
    const words = this.query.trim().toLocaleLowerCase().split(/\s+/);
    const result: ProviderGroup[] = [];
    for (const choice of this.app.modelChoices) {
      const label = (choice.providerName + ' ' + choice.modelId).toLocaleLowerCase();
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
    return result;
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
      ProviderGlyph({ preset: this.app.providerProfiles.find((item) => item.id === group.providerId)?.presetId || '', iconSize: 18 })
      Text(group.name).fontFamily(this.appearance.fontFamily).fontSize(13).fontWeight(FontWeight.Medium)
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1).fontColor($r('app.color.text_secondary'))
      Text(String(group.choices.length)).fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
    }.width('100%').height(36).padding({ left: 10, right: 12 }).backgroundColor($r('app.color.surface'))
  }

  @Builder
  choiceRow(choice: ModelChoice, media: ModelMedia | undefined) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: Space.sm }) {
        Column({ space: 2 }) {
          Row({ space: Space.xs }) {
            Text(choice.modelId).fontFamily(this.appearance.fontFamily).fontSize(Font.small).maxLines(1)
              .flexShrink(1).constraintSize({ minWidth: 0 }).textOverflow({ overflow: TextOverflow.Ellipsis })
              .fontWeight(this.isCurrent(choice) ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.isCurrent(choice) ? this.appearance.onAccentContainer : $r('app.color.text_primary'))
            if (media) { ModelMediaGlyphs({ media: media }) }
          }.width('100%')
          if (this.isDefault(choice)) {
            Text(t('新对话默认')).fontFamily(this.appearance.fontFamily).fontSize(11).fontColor($r('app.color.text_secondary'))
          }
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        if (this.isCurrent(choice)) {
          SymbolGlyph($r('sys.symbol.checkmark_circle_fill')).fontSize(20).fontColor([this.appearance.accent])
            .accessibilityLevel('no')
        }
      }.width('100%')
    }.id('choose-model-' + choice.providerId + '-' + choice.modelId)
    .width('100%').constraintSize({ minHeight: 46 }).padding({ left: 12, right: 10, top: 8, bottom: 8 })
    .attributeModifier(Styles.ghost)
    .backgroundColor(this.isCurrent(choice) ? this.appearance.accentContainer : Color.Transparent)
    .borderRadius(Radius.md).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
    .accessibilitySelected(this.isCurrent(choice))
    .focusOnTouch(false).enabled(!this.app.busy && !this.thread.archived && !this.app.saveError)
    .onClick(async () => { if (await this.app.selectModel(choice.providerId, choice.modelId)) { this.onSelected(); } })
  }

  @Builder
  choices() {
    if (this.groups().length === 0) {
      Column() {
        EmptyState({ icon: $r('sys.symbol.magnifyingglass'), title: t('没有匹配的模型'), compact: true })
      }.layoutWeight(1).width('100%').justifyContent(FlexAlign.Center)
    } else {
      List({ space: Space.xs }) {
        ForEach(this.groups(), (group: ProviderGroup) => {
          ListItemGroup({ header: this.groupHeader(group), space: Space.xs }) {
            ForEach(group.choices, (choice: ModelChoice) => {
              ListItem() { this.choiceRow(choice, this.modelMedia(choice)) }
            }, (choice: ModelChoice) => choice.providerId + '/' + choice.modelId)
          }
        }, (group: ProviderGroup) => group.providerId + ':' + group.name + ':' +
          JSON.stringify(group.choices.map((choice: ModelChoice) => choice.modelId)))
      }.layoutWeight(1).width('100%').scrollBar(BarState.Off).sticky(StickyStyle.Header).edgeEffect(EdgeEffect.Spring)
    }
  }

  build() {
    Column({ space: Space.sm }) {
      Search({ value: this.query, placeholder: t("搜索服务或模型") }).textFont({ family: this.appearance.fontFamily })
        .placeholderFont({ family: this.appearance.fontFamily }).id('model-search').height(44).borderRadius(Radius.sm)
        .enableKeyboardOnFocus(false)
        .backgroundColor($r('app.color.surface_variant')).placeholderColor($r('app.color.text_tertiary'))
        .onChange((value: string) => { this.query = value; })
      if (this.app.modelChoices.length === 0) {
        Column() {
          EmptyState({ icon: $r('sys.symbol.cloud'), title: t('尚无已启用的模型服务'), compact: true,
            caption: this.remote ? t('请先在执行设备配置可用模型。') : '',
            actionLabel: this.remote ? '' : t('添加模型服务'), actionId: 'picker-add-provider', onAction: () => this.onSettings() })
        }.layoutWeight(1).width('100%').justifyContent(FlexAlign.Center)
      } else {
        this.choices()
      }
      if (this.app.error.length > 0) { Banner({ text: this.app.error, compId: 'model-picker-error' }) }
    }.padding(Space.sm).width('100%').height('100%')
  }
}
