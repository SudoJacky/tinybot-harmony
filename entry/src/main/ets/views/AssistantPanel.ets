import { showNotice } from '../common/Toast';
import { copyData } from '../model/DataCopy';
import { settingsIcon } from '../common/SettingsIcons';
import { chevronGlyph } from '../common/Chevron';
import { PageStyles } from '../common/PageStyles';
import { materialMenuContent } from '../common/MaterialMenu';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { t } from '../model/I18n';
import { resolveContextWindow } from '../model/ContextSettings';
import { reasoningEfforts, reasoningEffortName } from '../model/ReasoningEffort';
import { AssistantOptions, ModelCapability, defaultAssistantOptions } from '../model/AssistantOptions';
import { mergeSavedConfiguration } from '../model/SavedConfiguration';
import { ModelReference, providerModelLimits } from '../model/ProviderProfiles';
import { ChatViewModel } from '../viewmodel/ChatViewModel';
import { Btn, Font, Space } from '../common/Theme';
import { noticeBanner, BottomBar, emptyState, GroupCard, rowDivider, settingsHeading, settingsSwitch } from '../common/Widgets';

type DedicatedModel = 'memory' | 'title' | 'teamWorker';

interface ModelChoice {
  glyph?: string;
  title: string;
  subtitle?: string;
  options: string[];
  selected: number;
  selectable?: boolean;
  onSelect: (index: number) => void;
}

@Component
export struct ModelSettingsPanel {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink app: ChatViewModel;
  @State private options: AssistantOptions = defaultAssistantOptions();
  @State private capabilityIndex: number = 0;
  @State private images: boolean = true;
  @State private usage: boolean = true;
  @State private reasoning: string = 'default';
  @State private contextWindow: string = '';
  @State private error: string = '';
  aboutToAppear(): void { this.options = copyData(this.app.productivity.options || defaultAssistantOptions()); this.loadCapability(); }
  private choices(): string[] { return [t("跟随当前模型")].concat(this.app.modelChoices.map((item) => item.providerName + ' · ' + (item.alias || item.modelId))); }
  private reference(index: number): ModelReference | undefined { const item = this.app.modelChoices[index - 1]; return item ? { providerId: item.providerId, modelId: item.modelId } : undefined; }
  private efforts(): string[] {
    const reference = this.reference(this.capabilityIndex + 1);
    const protocol = this.app.providerProfiles.find((item) => item.id === reference?.providerId)?.protocol || '';
    return reasoningEfforts(protocol, reference?.modelId || '');
  }
  private supportsReasoning(): boolean { return this.efforts().length > 1; }
  private chosen(reference?: ModelReference): number {
    if (!reference) { return 0; }
    const index = this.app.modelChoices.findIndex((item) => item.providerId === reference.providerId && item.modelId === reference.modelId);
    return index < 0 ? -1 : index + 1;
  }
  private loadCapability(): void {
    const reference = this.reference(this.capabilityIndex + 1);
    const item = this.options.capabilities.find((item) => item.providerId === reference?.providerId && item.modelId === reference?.modelId);
    this.images = item?.images !== false; this.usage = item?.requestUsage !== false;
    this.reasoning = item?.reasoning || 'default';
    this.contextWindow = item?.contextWindow === undefined ? '' : String(item.contextWindow);
  }
  private contextPlaceholder(): string {
    const reference = this.reference(this.capabilityIndex + 1);
    const profile = this.app.providerProfiles.find((item) => item.id === reference?.providerId);
    const id = reference?.modelId || '';
    const limits = profile ? providerModelLimits(profile.protocol, profile.baseUrl, id, profile.modelSpecs) : undefined;
    const context = resolveContextWindow(id, profile?.contextWindow, limits);
    return context.estimated ? t('自动估算（{0}）', [context.window]) : t('自动（{0}）', [context.window]);
  }
  private async save(): Promise<void> {
    this.error = ''; const extras = copyData(this.app.productivity);
    const reference = this.reference(this.capabilityIndex + 1);
    if (reference) {
      const capability: ModelCapability = { providerId: reference.providerId, modelId: reference.modelId, images: this.images,
        reasoning: this.reasoning, requestUsage: this.usage, contextWindow: this.contextWindow.trim() ? Number(this.contextWindow) : undefined };
      const previous = this.options.capabilities.find((item) => item.providerId === reference.providerId && item.modelId === reference.modelId);
      const saved = mergeSavedConfiguration(previous, capability);
      this.options.capabilities = this.options.capabilities.filter((item) => item.providerId !== reference.providerId || item.modelId !== reference.modelId).concat([saved]);
    }
    this.options.imageGeneration = extras.options?.imageGeneration;
    extras.options = this.options;
    if (!await this.app.saveProductivity(extras)) { this.error = this.app.error; }
    else { showNotice(this.getUIContext(), { systemMaterial: this.appearance.surface, message: t("模型设置已保存") }); }
  }
  private setDedicatedModel(kind: DedicatedModel, index: number): void {
    const options = copyData(this.options);
    const reference = this.reference(index);
    if (kind === 'memory') { options.memory = reference; }
    else if (kind === 'title') { options.title = reference; }
    else { options.teamWorker = reference; }
    this.options = options;
  }

  @Builder
  choiceMenu(choice: ModelChoice) {
    Menu() {
      ForEach(choice.options, (label: string, index: number) => {
        MenuItem(materialMenuContent({ label: label, selected: index === choice.selected }))
          .selected(index === choice.selected).onClick(() => choice.onSelect(index))
      }, (label: string, index: number) => index + label)
    }
  }

  @Builder
  modelChoiceRow($$: ModelChoice) {
    Column({ space: Space.xs }) {
      Row({ space: Space.sm }) {
        if ($$.glyph) { settingsIcon($$.glyph) }
        Text($$.title).fontFamily(this.appearance.fontFamily).fontSize(Font.body).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary')).layoutWeight(1)
        Text($$.selected < 0 ? t('所选模型不可用') : $$.options[$$.selected] || $$.options[0] || '')
          .fontFamily(this.appearance.fontFamily).fontSize(13).maxLines(2).textAlign(TextAlign.End)
          .constraintSize({ maxWidth: '44%' }).textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontColor($$.selected < 0 ? $r('app.color.danger') : $$.selected > 0 ? this.appearance.accent : $r('app.color.text_secondary'))
        chevronGlyph({ pointing: 'down', subtle: true })
      }.width('100%')
      if ($$.subtitle) {
        Text($$.subtitle).fontFamily(this.appearance.fontFamily).fontSize(Font.caption).lineHeight(18)
          .fontColor($r('app.color.text_secondary')).width('100%').padding({ left: $$.glyph ? 30 : 0 })
      }
    }
    .width('100%').constraintSize({ minHeight: 56 }).padding({ left: Space.lg, right: Space.lg, top: 12, bottom: 12 })
    .opacity($$.selectable !== false ? 1 : 0.4).enabled($$.selectable !== false)
    .stateStyles({ pressed: { .backgroundColor($r('app.color.surface_variant')) }, normal: { .backgroundColor(Color.Transparent) } })
    .bindMenu(this.choiceMenu($$), { systemMaterial: this.appearance.menu, mask: false })
  }

  @Builder
  settingsTab() {
    Column() {
      Scroll() {
        Column() {
          GroupCard({ title: t("专用模型") }) {
            this.modelChoiceRow({ glyph: 'open-memory', title: t("记忆整理"), options: this.choices(), selected: this.chosen(this.options.memory),
              onSelect: (index: number) => this.setDedicatedModel('memory', index) })
            rowDivider(46, Space.lg)
            this.modelChoiceRow({ glyph: 'open-user-document', title: t('会话起名'), options: this.choices(), selected: this.chosen(this.options.title),
              onSelect: (index: number) => this.setDedicatedModel('title', index) })
            rowDivider(46, Space.lg)
            this.modelChoiceRow({ glyph: 'open-model-settings', title: t('子智能体默认模型'), subtitle: t('新建子会话可使用此模型，继承父会话上下文时沿用父会话模型。'),
              options: this.choices(), selected: this.chosen(this.options.teamWorker),
              onSelect: (index: number) => this.setDedicatedModel('teamWorker', index) })
            settingsHeading({ appearance: this.appearance, title: t('子智能体') })
            this.modelChoiceRow({ title: t('最大委派深度'), options: ['0', '1', '2', '3', '4'], selected: this.options.subagentDepth ?? 1,
              onSelect: (index: number) => { this.options = mergeSavedConfiguration(this.options, this.options);
                this.options.subagentDepth = index; } })
            rowDivider(Space.lg, Space.lg)
            this.modelChoiceRow({ title: t('子智能体并发上限'),
              options: ['1', '2', '3', '4', '5', '6', '7', '8', '9', '10', '11', '12', '13', '14', '15', '16'],
              selected: (this.options.maxActiveSubagents ?? 8) - 1,
              onSelect: (index: number) => { this.options = mergeSavedConfiguration(this.options, this.options);
                this.options.maxActiveSubagents = index + 1; } })
            settingsHeading({ appearance: this.appearance, title: t("模型能力") })
            if (this.app.modelChoices.length) {
              this.modelChoiceRow({ title: t("模型"), options: this.choices().slice(1), selected: this.capabilityIndex,
                onSelect: (index: number) => { this.capabilityIndex = index; this.loadCapability(); } })
              rowDivider(Space.lg, Space.lg)
              settingsSwitch({ appearance: this.appearance, title: t("支持图片输入"), compId: 'capability-images',
                isOn: this.images, onChange: (value) => { this.images = value; } })
              rowDivider(Space.lg, Space.lg)
              settingsSwitch({ appearance: this.appearance, title: t("请求流式用量"),
                subtitle: t("适用于支持 stream_options 的 Chat Completions 服务。"), compId: 'capability-usage',
                isOn: this.usage, onChange: (value) => { this.usage = value; } })
              rowDivider(Space.lg, Space.lg)
              this.modelChoiceRow({ title: t("推理强度"), subtitle: this.supportsReasoning() ? '' : t('当前模型使用服务默认设置'),
                options: this.efforts().map((value) => reasoningEffortName(value)),
                selected: Math.max(0, this.efforts().indexOf(this.reasoning)), selectable: this.supportsReasoning(),
                onSelect: (index: number) => { this.reasoning = this.efforts()[index]; } })
              rowDivider(Space.lg, Space.lg)
              Row({ space: Space.md }) {
                Text(t("上下文窗口")).fontFamily(this.appearance.fontFamily).fontSize(Font.body).fontColor($r('app.color.text_primary'))
                TextInput({ text: this.contextWindow, placeholder: this.contextPlaceholder() }).fontFamily(this.appearance.fontFamily).id('capability-context').type(InputType.Number)
                  .layoutWeight(1).height(40).fontSize(15).textAlign(TextAlign.End).backgroundColor(Color.Transparent)
                  .fontColor($r('app.color.text_primary')).placeholderColor($r('app.color.text_tertiary'))
                  .onChange((value) => { this.contextWindow = value; })
                Text('Token').fontFamily(this.appearance.fontFamily).fontSize(13).fontColor($r('app.color.text_tertiary'))
              }.width('100%').height(56).padding({ left: Space.lg, right: Space.lg })
            } else {
              emptyState({ appearance: this.appearance, compact: true, glyph: 'models', title: t("还没有可用的模型"),
                caption: t("先在“设置 › 模型服务”中添加并启用服务。") })
            }
          }
          if (this.error) { noticeBanner({ appearance: this.appearance, text: this.error, margin: { top: Space.md } }) }
        }.width('100%').padding({ left: Space.page, right: Space.page, top: Space.sm, bottom: Space.lg })
      }.layoutWeight(1).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring).align(Alignment.Top)
      BottomBar() {
        Button(this.app.busy ? t("请等待当前任务完成") : t("保存")).fontFamily(this.appearance.fontFamily).id('save-assistant-options').attributeModifier(Btn.primary).width('100%')
          .enabled(!this.app.busy && !this.app.saveError).onClick(() => this.save())
      }
    }.width('100%').height('100%').attributeModifier(PageStyles.form)
  }

  build() { this.settingsTab() }
}
