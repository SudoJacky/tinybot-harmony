import { showNotice } from '../common/Toast';
import { PageStyles } from '../common/PageStyles';
import { materialMenuContent } from '../common/MaterialMenu';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { t } from '../model/I18n';
import { common } from '@kit.AbilityKit';
import { FrameCallback } from '@kit.ArkUI';
import { Diagnostics } from '../model/Diagnostics';
import { ChatViewModel } from '../viewmodel/ChatViewModel';
import { Cancellation } from '../services/Cancellation';
import { discoverModels } from '../services/ModelDiscovery';
import { DiscoveredModelRow } from './DiscoveredModelRow';
import { initializeModelCatalog, refreshModelCatalog } from '../services/ModelCatalogRefresh';
import { ProviderEditorViewModel } from '../viewmodel/ProviderEditorViewModel';
import { ProviderBalanceCard } from './ProviderBalanceCard';
import { Btn, Motion, Radius, Space, Styles, protocolName } from '../common/Theme';
import { IMAGE_PROTOCOLS, isImageProtocol } from '../model/ProviderEndpoint';
import { noticeBanner, BottomBar, fieldErrorText, GroupCard, IconButton, NavRow,
  rowDivider, settingsSwitch } from '../common/Widgets';

class ProviderFocusFrame extends FrameCallback {
  private action: () => void;
  constructor(action: () => void) { super(); this.action = action; }
  onIdle(): void { this.action(); }
}

@Component
export struct ProviderEditorPanel {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink app: ChatViewModel;
  @ObjectLink editor: ProviderEditorViewModel;
  onSaved: () => void = () => {};
  @Prop page: string = 'service';
  @Prop @Watch('focusAvailabilityChanged') active: boolean = true;
  @StorageProp('tinybot.foreground') @Watch('focusAvailabilityChanged') private foreground: boolean = true;
  @Prop foundModels: string[] = [];
  @Prop initialModelError: string = '';
  onModels: (error: string) => void = () => {};
  onDiscovered: (models: string[]) => void = () => {};
  @State private discovering: boolean = false;
  @State @Watch('advancedChanged') private advanced: boolean = false;
  @State private replacingKey: boolean = false;
  @State private attempted: boolean = false;
  @State private modelError: string = '';
  @State private selectedModels: Set<string> = new Set<string>();
  private addedModels: Set<string> = new Set<string>();
  @State private modelQuery: string = '';
  @State private editingAlias: string = '';
  private alive: boolean = true;
  private discoverySignal?: Cancellation;
  private focusRequest: number = 0;
  private scroller: Scroller = new Scroller();
  private protocols: string[] = ['chat-completions', 'responses', 'anthropic-messages', 'gemini'].concat(IMAGE_PROTOCOLS);
  private protocolLabels: string[] = ['Chat Completions', 'Responses', 'Messages', 'Gemini', 'OpenAI Images', 'Gemini Image', 'Seedream', 'DashScope'];

  aboutToAppear(): void {
    this.alive = true;
    this.modelError = this.initialModelError;
    if (this.page === 'discovery') { this.addedModels = new Set(this.editor.modelList); }
  }
  aboutToDisappear(): void {
    this.alive = false;
    this.discoverySignal?.cancel();
    this.focusRequest++;
    if (this.page === 'service') { this.editor.apiKey = ''; this.editor.balanceApiKey = ''; }
  }
  private focusAvailabilityChanged(): void { if (!this.active || !this.foreground) { this.focusRequest++; } }
  private advancedChanged(): void { if (!this.advanced) { this.focusRequest++; } }
  private focusField(field: string): void {
    const request = ++this.focusRequest;
    this.getUIContext().postFrameCallback(new ProviderFocusFrame(() => {
      if (request !== this.focusRequest || !this.alive || !this.active || !this.foreground || this.page !== 'service' || this.locked()) { return; }
      if (field === 'context' && !this.advanced || field === 'key' &&
        (this.editor.noApiKey || this.editor.canKeepKey && !this.replacingKey)) { return; }
      this.scroller.scrollEdge(field === 'context' ? Edge.Bottom : Edge.Top);
      Diagnostics.log('debug', 'focus', 'provider_requested', { request: request });
      this.getUIContext().getFocusController().requestFocus(field === 'context' ? 'context-window' : 'provider-' + field);
    }));
  }
  private locked(): boolean { return this.app.sharedBusy || this.discovering; }
  private async openProviderPage(url: string): Promise<void> {
    if (!url || this.locked()) { return; }
    try {
      await (this.getUIContext().getHostContext() as common.UIAbilityContext)
        .startAbility({ action: 'ohos.want.action.viewData', uri: url });
    } catch (_) {
      if (this.alive) { showNotice(this.getUIContext(), { systemMaterial: this.appearance.surface, message: t('无法打开系统浏览器。') }); }
    }
  }
  private async discover(): Promise<void> {
    if (this.locked()) { return; }
    this.attempted = true;
    if (this.editor.fieldError('url') || this.editor.fieldError('key')) { this.scroller.scrollEdge(Edge.Top); return; }
    const draft = this.editor.snapshot();
    const signal = new Cancellation();
    this.discoverySignal = signal;
    this.discovering = true; this.editor.error = '';
    try {
      const localCatalog = initializeModelCatalog(this.getUIContext().getHostContext() as common.UIAbilityContext);
      this.refreshCatalog(draft.protocol, draft.baseUrl);
      const models = await discoverModels(draft, this.app.providerProfiles, signal);
      await localCatalog;
      if (signal.cancelled || !this.alive || !this.editor.recordDiscoveredModels(draft, models)) { return; }
      this.getUIContext().getFocusController().clearFocus();
      this.onDiscovered(models.map((model) => model.id));
    } catch (error) {
      if (!signal.cancelled && this.alive) { this.editor.error = (error as Error).message; }
    } finally {
      this.discoverySignal = undefined;
      if (this.alive) { this.discovering = false; }
    }
  }
  private refreshCatalog(protocol: string, baseUrl: string): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    refreshModelCatalog(context, protocol, baseUrl).then((changed) => {
      if (changed) { this.app.refreshModelMetadata(); }
    });
  }

  private async save(): Promise<void> {
    if (this.locked()) { return; }
    if (this.editor.modelInput.trim()) { this.addManual(); if (this.modelError) { this.onModels(this.modelError); return; } }
    this.attempted = true;
    const invalid = ['name', 'url', 'key', 'models', 'context'].find((field: string) => this.editor.fieldError(field).length > 0);
    if (invalid) {
      if (invalid === 'context') { this.advanced = true; }
      showNotice(this.getUIContext(), { systemMaterial: this.appearance.surface, message: t('请检查标出的设置项。') });
      if (invalid === 'models') { this.onModels(this.editor.fieldError('models')); return; }
      this.focusField(invalid);
      return;
    }
    this.getUIContext().getFocusController().clearFocus();
    const protocol = this.editor.protocol;
    const baseUrl = this.editor.baseUrl;
    if (await this.app.saveProvider()) { this.refreshCatalog(protocol, baseUrl); this.onSaved(); }
  }
  private addManual(): void {
    try { this.editor.addModels(this.editor.modelInput); this.editor.modelInput = ''; this.modelError = ''; }
    catch (error) { this.modelError = (error as Error).message; }
  }
  private toggleFound(id: string, selected: boolean): void {
    const next = new Set(this.selectedModels);
    if (selected) { next.add(id); } else { next.delete(id); }
    this.selectedModels = next;
  }
  private matches(): string[] {
    const query = this.modelQuery.trim().toLowerCase();
    return query ? this.foundModels.filter((id) => id.toLowerCase().includes(query)) : this.foundModels;
  }

  private matchingUnaddedModels(): string[] {
    return this.matches().filter((id) => !this.addedModels.has(id));
  }
  private allMatchingModelsSelected(models: string[]): boolean {
    return models.length > 0 && models.every((id) => this.selectedModels.has(id));
  }
  private toggleAllMatchingModels(): void {
    const models = this.matchingUnaddedModels();
    const remove = this.allMatchingModelsSelected(models);
    const next = new Set(this.selectedModels);
    for (const id of models) {
      if (remove) { next.delete(id); } else { next.add(id); }
    }
    this.selectedModels = next;
  }

  @Builder
  label(text: string) {
    Text(text).fontFamily(this.appearance.fontFamily).fontSize(13).fontColor($r('app.color.text_secondary')).width('100%').margin({ bottom: 6 })
  }
  private validationMessage(field: string): string {
    return this.attempted ? this.editor.fieldError(field) : '';
  }

  @Builder
  fieldError(field: string) {
    fieldErrorText({ appearance: this.appearance, text: this.validationMessage(field), compId: 'provider-field-error-' + field })
  }
  private protocolHint(protocol: string): string {
    if (isImageProtocol(protocol)) { return t('用于图片生成和编辑'); }
    return protocol === 'chat-completions' ? t('兼容大多数 OpenAI 格式的服务') :
      protocol === 'responses' ? t('兼容 OpenAI Responses 接口') : protocol === 'gemini' ? t('兼容 Gemini 接口') : t('兼容 Anthropic Messages 接口');
  }
  private endpointPlaceholder(): string {
    switch (this.editor.protocol) {
      case 'openai-images': return 'https://api.openai.com/v1';
      case 'gemini-images': return 'https://generativelanguage.googleapis.com/v1';
      case 'seedream-images': return 'https://ark.cn-beijing.volces.com/api/v3';
      case 'dashscope-images': return 'https://dashscope.aliyuncs.com/api/v1';
      default: return 'https://api.example.com/v1';
    }
  }
  // Two columns keep protocol names readable on phone screens.
  @Builder
  protocolPicker() {
    Column({ space: Space.sm }) {
      Grid() {
        ForEach(this.protocols, (protocol: string, index: number) => {
          GridItem() {
            Column({ space: 6 }) {
              SymbolGlyph(isImageProtocol(protocol) ? $r('sys.symbol.picture') : $r('sys.symbol.doc_text')).fontSize(24)
                .fontColor([this.editor.protocol === protocol ? this.appearance.accent : $r('app.color.text_secondary')])
                .accessibilityLevel('no')
              Text(this.protocolLabels[index]).fontFamily(this.appearance.fontFamily).fontSize(13).lineHeight(17).maxLines(2).textAlign(TextAlign.Center)
                .fontWeight(this.editor.protocol === protocol ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(this.editor.protocol === protocol ? $r('app.color.text_primary') : $r('app.color.text_secondary'))
            }
            .id('provider-protocol-' + protocol).width('100%').height('100%')
            .justifyContent(FlexAlign.Center).padding({ left: 6, right: 6, top: 10, bottom: 10 })
            .borderRadius(Radius.md)
            .backgroundColor(this.editor.protocol === protocol ? this.appearance.accentTint : $r('app.color.surface_variant'))
            .border({ width: 1.5, color: this.editor.protocol === protocol ? this.appearance.accent : Color.Transparent })
            .animation({ duration: Motion.fast, curve: Motion.standard })
            .clickEffect(Motion.press)
            .accessibilityGroup(true)
            .accessibilitySelected(this.editor.protocol === protocol)
            .accessibilityText(protocolName(protocol) + (this.editor.protocol === protocol ? t("，已选中") : ''))
            .onClick(() => { this.editor.changeProtocol(protocol); })
          }
        }, (protocol: string) => protocol)
      }.width('100%').height(344).columnsTemplate('1fr 1fr').rowsTemplate('1fr 1fr 1fr 1fr').columnsGap(Space.sm).rowsGap(Space.sm)
      Text(protocolName(this.editor.protocol) + ' · ' + this.protocolHint(this.editor.protocol)).fontFamily(this.appearance.fontFamily)
        .fontSize(12).lineHeight(18).fontColor($r('app.color.text_secondary')).width('100%')
    }.width('100%')
  }
  private confirmDelete(): void {
    this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface, title: t('删除模型服务？'),
      message: t('删除这份服务配置及其密钥，保留完整对话。使用它的会话需要重新选择模型。'),
      primaryButton: { value: t('取消'), action: () => {} },
      secondaryButton: { value: t('删除'), fontColor: $r('app.color.danger'), action: async () => {
        if (await this.app.deleteProvider(this.editor.id)) { this.onSaved(); }
      } } });
  }

  @Builder
  serviceActions() {
    Menu() {
      MenuItem(materialMenuContent({ label: t('删除此服务'), icon: $r('sys.symbol.trash'), danger: true })).id('delete-provider-' + this.editor.id)
        .enabled(!this.locked()).onClick(() => this.confirmDelete())
    }
  }


  @Builder
  modelRow(id: string) {
    Column() {
      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.checkmark')).fontSize(18).fontColor([this.appearance.accent])
        Text(id).fontFamily(this.appearance.fontFamily).fontSize(14).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1).fontColor($r('app.color.text_primary')).copyOption(CopyOptions.LocalDevice)
        Button(this.editingAlias === id ? t('完成') : t('别名')).fontFamily(this.appearance.fontFamily).attributeModifier(Btn.textSmall)
          .id('edit-model-alias-' + id).accessibilityText(t('编辑 {0} 的别名', [id])).enabled(!this.locked())
          .onClick(() => { this.editingAlias = this.editingAlias === id ? '' : id; })
        IconButton({ icon: $r('sys.symbol.xmark'), label: t('移除模型 {0}', [id]), compId: 'remove-model-' + id,
          iconSize: 12, disabled: this.locked(), onTap: () => {
            if (this.editingAlias === id) { this.editingAlias = ''; }
            this.editor.removeModel(id);
          } })
      }.width('100%').constraintSize({ minHeight: 48 }).padding({ left: 16, right: 4 })
      if (this.editingAlias === id) {
        TextInput({ text: this.editor.aliasFor(id), placeholder: t('模型别名') }).fontFamily(this.appearance.fontFamily)
          .id('model-alias-' + id).attributeModifier(Styles.input).maxLength(80).enabled(!this.locked())
          .margin({ bottom: 8 }).width('92%').onChange((value: string) => this.editor.setAlias(id, value))
          .onSubmit(() => { this.editingAlias = ''; })
      } else if (this.editor.aliasFor(id)) {
        Text(this.editor.aliasFor(id)).fontFamily(this.appearance.fontFamily).fontSize(14).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor(this.appearance.accent)
          .width('100%').padding({ left: 42, right: 16, bottom: 10 })
      }
    }.width('100%')
  }
  @Builder
  modelsPage() {
    Column({ space: Space.md }) {
      Column() {
        GroupCard({ title: t('添加模型 ID') }) {
          Column({ space: Space.md }) {
            TextArea({ text: this.editor.modelInput, placeholder: t('粘贴模型 ID，支持换行或逗号分隔') }).fontFamily(this.appearance.fontFamily).id('provider-models')
              .attributeModifier(Styles.area).lineHeight(22).padding(Space.md).constraintSize({ minHeight: 88, maxHeight: 132 })
              .onChange((value: string) => { this.editor.modelInput = value; this.modelError = ''; })
            Button(t('添加到列表')).fontFamily(this.appearance.fontFamily).id('add-manual-models').attributeModifier(Btn.tonal).width('100%')
              .enabled(this.editor.modelInput.trim().length > 0).onClick(() => this.addManual())
            if (this.modelError) { noticeBanner({ appearance: this.appearance, text: this.modelError }) }
            this.fieldError('models')
          }.padding({ left: Space.lg, right: Space.lg, bottom: Space.lg })
        }
      }.width('100%').padding({ left: Space.page, right: Space.page })
      List() {
        if (this.editor.modelList.length > 0) {
          ListItemGroup() {
            ForEach(this.editor.modelList, (id: string) => { ListItem() { this.modelRow(id) } }, (id: string) => id)
          }.backgroundColor($r('app.color.surface')).borderRadius(Radius.lg).clip(true)
            .divider({ strokeWidth: 0.5, color: $r('app.color.divider'), startMargin: Space.lg, endMargin: Space.lg })
        }
      }.layoutWeight(1).width('100%').padding({ left: Space.page, right: Space.page }).scrollBar(BarState.Auto)
      BottomBar() {
        Button(t('完成 · {0} 个模型', [this.editor.modelList.length])).fontFamily(this.appearance.fontFamily).id('finish-models').attributeModifier(Btn.primary).width('100%')
          .onClick(() => {
            if (this.editor.modelInput.trim()) { this.addManual(); if (this.modelError) { return; } }
            this.getUIContext().getFocusController().clearFocus(); this.onSaved();
          })
      }
    }.height('100%').width('100%').padding({ top: Space.sm }).attributeModifier(PageStyles.form)
  }
  @Builder
  discoveryPage() {
    Column() {
      Column() {
        Search({ value: this.modelQuery, placeholder: t('搜索模型 ID') }).textFont({ family: this.appearance.fontFamily })
          .placeholderFont({ family: this.appearance.fontFamily }).id('discovered-model-search').height(44)
          .borderRadius(Radius.md).backgroundColor($r('app.color.surface'))
          .onChange((value: string) => { this.modelQuery = value; })
        Row() {
          Text(this.modelQuery.trim() ? t('匹配 {0} 个模型', [this.matches().length]) : t('发现 {0} 个模型', [this.foundModels.length]))
            .fontSize(16).fontWeight(FontWeight.Medium).fontFamily(this.appearance.fontFamily).fontColor($r('app.color.text_primary')).layoutWeight(1)
          Button(this.allMatchingModelsSelected(this.matchingUnaddedModels()) ? t('取消全选') : t('全选'))
            .fontFamily(this.appearance.fontFamily).id('select-all-discovered-models').attributeModifier(Btn.text)
            .height(44).padding({ left: 8, right: 4 }).enabled(this.matchingUnaddedModels().length > 0)
            .onClick(() => this.toggleAllMatchingModels())
        }.width('100%').padding({ left: 4 }).margin({ top: 6 })
        if (this.matches().length === 0) { Text(t('没有匹配的模型')).fontFamily(this.appearance.fontFamily).fontColor($r('app.color.text_secondary')).padding(16) }
        List() {
          ListItemGroup() {
            ForEach(this.matches(), (id: string) => {
              ListItem() {
                DiscoveredModelRow({ modelId: id, spec: this.editor.modelSpec(id), added: this.addedModels.has(id),
                  selected: this.selectedModels.has(id), onToggle: () => this.toggleFound(id, !this.selectedModels.has(id)) })
              }
            }, (id: string) => id)
          }.backgroundColor($r('app.color.surface')).borderRadius(Radius.lg).clip(true)
            .divider({ strokeWidth: 0.5, color: $r('app.color.divider'), startMargin: 16, endMargin: 16 })
        }.layoutWeight(1).width('100%').scrollBar(BarState.Auto)
      }.layoutWeight(1).width('100%').padding({ left: Space.page, right: Space.page })
      BottomBar() {
        Column({ space: 8 }) {
          if (this.modelError) { noticeBanner({ appearance: this.appearance, text: this.modelError }) }
          Button(this.selectedModels.size ? t('添加 {0} 个模型', [this.selectedModels.size]) : t('添加所选模型'))
            .fontFamily(this.appearance.fontFamily).id('add-discovered-models')
            .attributeModifier(Btn.primary).width('100%').enabled(this.selectedModels.size > 0)
            .onClick(() => {
              try { this.editor.addModels(Array.from(this.selectedModels).join('\n')); this.onSaved(); }
              catch (error) { this.modelError = (error as Error).message; }
            })
        }
      }
    }.height('100%').width('100%').padding({ top: Space.sm }).attributeModifier(PageStyles.form)
  }

  @Builder
  servicePage() {
    Column() {
      if (this.editor.id.length > 0) {
        Row() {
          Blank()
          Button(t('更多操作')).fontFamily(this.appearance.fontFamily).id('provider-more-actions').attributeModifier(Btn.text).height(44)
            .enabled(!this.locked()).bindMenu(this.serviceActions, {
              systemMaterial: this.appearance.menu, mask: false })
        }.width('100%').padding({ left: Space.page, right: Space.page })
      }
      Scroll(this.scroller) {
        Column({ space: Space.md }) {
          GroupCard() {
            settingsSwitch({ appearance: this.appearance, title: t('启用此服务'), glyph: 'models', compId: 'provider-enabled', isOn: this.editor.enabled,
              onChange: (value: boolean) => { this.editor.enabled = value; } })
          }
          GroupCard({ title: t('连接') }) {
            Column({ space: 12 }) {
              Column() {
                this.label(t('服务名称'))
                TextInput({ text: this.editor.name, placeholder: t('例如：我的 DeepSeek、公司代理') }).fontFamily(this.appearance.fontFamily).id('provider-name')
                  .attributeModifier(Styles.input).maxLength(80).enterKeyType(EnterKeyType.Next)
                  .border({ width: 1, color: this.validationMessage('name') ? $r('app.color.danger') : Color.Transparent })
                  .accessibilityDescription(this.validationMessage('name'))
                  .onSubmit(() => this.focusField('url'))
                  .onChange((value: string) => { this.editor.name = value; })
                this.fieldError('name')
              }
              Column() {
                this.label(t('服务地址'))
                TextInput({ text: this.editor.baseUrl, placeholder: this.endpointPlaceholder() }).fontFamily(this.appearance.fontFamily).id('provider-url')
                  .attributeModifier(Styles.input).type(InputType.URL).maxLength(1024)
                  .border({ width: 1, color: this.validationMessage('url') ? $r('app.color.danger') : Color.Transparent })
                  .accessibilityDescription(this.validationMessage('url'))
                  .onChange((value: string) => { this.editor.baseUrl = value; })
                this.fieldError('url')
                if (this.editor.baseUrl.startsWith('http://')) {
                  Text(t('HTTP 连接未加密，仅适用于可信网络中的本地模型。')).fontFamily(this.appearance.fontFamily).fontSize(12).width('100%')
                    .fontColor($r('app.color.warning')).margin({ top: 6 })
                }
              }
            }.padding({ left: Space.lg, right: Space.lg, bottom: Space.lg })
          }
          GroupCard({ title: 'API Key', caption: this.editor.subscriptionHint }) {
            Column() {
              settingsSwitch({ appearance: this.appearance, title: t('使用 API Key'), subtitle: t('本地模型或内网代理可关闭'), glyph: 'read-only', compId: 'provider-no-key',
                isOn: !this.editor.noApiKey, onChange: (value: boolean) => { this.editor.noApiKey = !value; this.editor.clearDiscoveredModels(); } })
              if (!this.editor.noApiKey) {
                rowDivider(Space.lg, Space.lg)
                if (this.editor.canKeepKey && !this.replacingKey) {
                  Row({ space: 8 }) {
                    SymbolGlyph($r('sys.symbol.checkmark')).fontSize(16).fontColor([this.appearance.accent])
                    Text(t('密钥已保存')).fontFamily(this.appearance.fontFamily).fontSize(14).fontColor($r('app.color.text_primary')).layoutWeight(1)
                    Button(t('更换')).fontFamily(this.appearance.fontFamily).id('replace-provider-key').attributeModifier(Btn.text).height(44).enabled(!this.locked())
                      .onClick(() => { this.replacingKey = true; })
                  }.padding({ left: 16, right: 4 }).width('100%').constraintSize({ minHeight: 56 })
                } else {
                  Column() {
                    TextInput({ text: this.editor.apiKey, placeholder: this.editor.canKeepKey ? t('留空保留原密钥') : t('填写 API Key') }).fontFamily(this.appearance.fontFamily)
                      .id('provider-key').attributeModifier(Styles.input).type(InputType.Password).showPasswordIcon(true)
                      .border({ width: 1, color: this.validationMessage('key') ? $r('app.color.danger') : Color.Transparent })
                      .accessibilityDescription(this.validationMessage('key'))
                      .copyOption(CopyOptions.None).maxLength(512).onChange((value: string) => { this.editor.apiKey = value; this.editor.clearDiscoveredModels(); })
                    this.fieldError('key')
                    if (this.editor.hasSavedKey && !this.editor.canKeepKey && !this.attempted) {
                      Text(t('服务基础地址已改变，请重新填写密钥。')).fontFamily(this.appearance.fontFamily).fontSize(12).fontColor($r('app.color.text_secondary')).width('100%').margin({ top: 6 })
                    }
                  }.padding(12)
                }
              }
            }
          }
          if (this.editor.apiKeyUrl) {
            Button() {
              Row({ space: 6 }) {
                Text(t('获取 API Key')).fontFamily(this.appearance.fontFamily).fontSize(14).fontColor(this.appearance.accent)
                SymbolGlyph($r('sys.symbol.arrow_up_right')).fontSize(12).fontColor([this.appearance.accent])
              }
            }.fontFamily(this.appearance.fontFamily).id('get-provider-api-key').attributeModifier(Btn.text).height(44)
              .accessibilityText(t('获取 API Key，在浏览器中打开'))
              .enabled(!this.locked()).onClick(() => this.openProviderPage(this.editor.apiKeyUrl))
          }
          GroupCard({ title: t('模型列表'), caption: t('已添加 {0} 个模型', [this.editor.modelList.length]) }) {
            Column() {
              ForEach(this.editor.modelList.slice(0, 3), (id: string) => { this.modelRow(id); rowDivider(Space.lg, Space.lg) }, (id: string) => id)
              if (this.editor.modelList.length > 3) {
                NavRow({ title: t('查看全部 {0} 个模型', [this.editor.modelList.length]), compId: 'view-all-models',
                  disabled: this.locked(), onTap: () => this.onModels('') })
                rowDivider(Space.lg, Space.lg)
              }
              if (this.editor.modelList.length === 0) {
                Text(isImageProtocol(this.editor.protocol) ? t('填写图片模型 ID。') : t('添加至少一个模型，即可开始对话。')).fontFamily(this.appearance.fontFamily).fontSize(13).fontColor($r('app.color.text_secondary')).padding(16).width('100%')
              }
              Row({ space: 8 }) {
                if (!isImageProtocol(this.editor.protocol)) {
                  Button(this.discovering ? t('正在发现模型…') : t('获取模型')).fontFamily(this.appearance.fontFamily).id('discover-models').attributeModifier(Btn.tonal).layoutWeight(1)
                    .enabled(!this.locked()).onClick(() => this.discover())
                }
                Button(t('手动添加')).fontFamily(this.appearance.fontFamily).id('manage-provider-models')
                  .attributeModifier(Btn.text).height(44).layoutWeight(1).enabled(!this.locked())
                  .onClick(() => this.onModels(''))
              }.padding(12).width('100%')
            }
          }
          this.fieldError('models')
          ProviderBalanceCard({ editor: this.editor, profiles: this.app.providerProfiles, disabled: this.locked(), active: this.active,
            onOpenConsole: () => this.openProviderPage(this.editor.balanceConsoleUrl),
            scope: JSON.stringify([this.editor.id, this.editor.protocol, this.editor.baseUrl, this.editor.apiKey, this.editor.noApiKey, this.editor.balanceScope]) })
          Column() {
            GroupCard() {
              Column() {
                NavRow({ title: t('高级设置'), glyph: 'assistant', subtitle: protocolName(this.editor.protocol) + ' · ' + (this.editor.contextWindow ? this.editor.contextWindow + ' tokens' : t('按模型自动设置')),
                  trailing: 'expand', active: this.advanced, compId: 'provider-advanced', disabled: this.locked(),
                  onTap: () => { this.advanced = !this.advanced; } })
                if (this.advanced) {
                  rowDivider(Space.lg, Space.lg)
                  Column({ space: 12 }) {
                    Column() {
                      this.label(t('协议'))
                      this.protocolPicker()
                    }
                    if (!isImageProtocol(this.editor.protocol)) {
                      Column() {
                        this.label(t('上下文窗口（Token）'))
                        TextInput({ text: this.editor.contextWindow, placeholder: t('留空使用模型默认值') }).fontFamily(this.appearance.fontFamily).id('context-window').attributeModifier(Styles.input)
                          .border({ width: 1, color: this.validationMessage('context') ? $r('app.color.danger') : Color.Transparent })
                          .accessibilityDescription(this.validationMessage('context'))
                          .type(InputType.Number).maxLength(7).onChange((value: string) => { this.editor.contextWindow = value; })
                        this.fieldError('context')
                        Text(t('单模型设置优先于此处。')).fontFamily(this.appearance.fontFamily).fontSize(12).lineHeight(18)
                          .fontColor($r('app.color.text_secondary')).width('100%').margin({ top: 6 })
                      }
                    }
                  }.padding(12)
                }
              }
            }
          }
        }.padding({ left: Space.page, right: Space.page, top: Space.sm, bottom: Space.xl }).width('100%').enabled(!this.locked())
      }.layoutWeight(1).width('100%').scrollBar(BarState.Auto).align(Alignment.Top)
      BottomBar() {
        Column({ space: 8 }) {
          if (this.editor.error) { noticeBanner({ appearance: this.appearance, text: this.editor.error, compId: 'provider-error' }) }
          Button(this.app.saving ? t('正在保存…') : this.editor.id ? t('保存更改') : t('保存服务')).fontFamily(this.appearance.fontFamily).id('save-provider')
            .attributeModifier(Btn.primary).width('100%').enabled(!this.locked()).onClick(() => this.save())
        }
      }
    }.width('100%').height('100%').attributeModifier(PageStyles.form)
  }
  build() {
    if (this.page === 'models') { this.modelsPage() }
    else if (this.page === 'discovery') { this.discoveryPage() }
    else { this.servicePage() }
  }
}
