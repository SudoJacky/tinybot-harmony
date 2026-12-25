import { AppearanceStyle } from '../common/AppearanceStyle';
import { systemMaterialAttribute } from '../common/MaterialAttributes';
import { Motion, Radius, Space, Styles } from '../common/Theme';
import { Segmented } from '../common/Widgets';
import { t } from '../model/I18n';
import { Diagnostics } from '../model/Diagnostics';
import { MCP_MASK } from '../model/McpConfig';
import { McpForm, McpRow } from '../viewmodel/McpEditorViewModel';

@Extend(TextInput)
function mcpField(desktop: boolean, focused: boolean, color: ResourceColor) {
  .height(desktop ? 42 : 48).padding({ left: 13, right: 12 })
  .backgroundColor($r('app.color.surface_variant')).borderRadius(Radius.md)
  .border({ width: 1.5, color: focused ? color : Color.Transparent })
}

@Component
export struct McpFormFields {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink form: McpForm;
  @Prop desktop: boolean = false;
  @Prop oauth: boolean = false;
  @Prop saved: boolean = false;
  onChange: () => void = () => {};
  @State private focus: string = '';
  @State private compact: boolean = false;
  private pendingFocus: string = '';

  private add(kind: string): void {
    const id = this.form.add(kind);
    this.pendingFocus = 'mcp-' + kind + '-' + id + (this.paired(kind) ? '-key' : '');
    this.onChange();
  }

  private paired(kind: string): boolean { return kind === 'env' || kind === 'header'; }

  private focusNew(id: string): void {
    if (id !== this.pendingFocus) { return; }
    this.pendingFocus = '';
    try { this.getUIContext().getFocusController().requestFocus(id); }
    catch (error) { Diagnostics.log('warn', 'focus', 'mcp_field_focus_failed', undefined, error as Error); }
  }

  @Builder
  label(title: string) {
    Text(title).fontFamily(this.appearance.fontFamily).fontSize(15).fontWeight(FontWeight.Medium)
      .fontColor($r('app.color.text_primary'))
  }

  @Builder
  field(id: string, label: string, read: () => string, hint: string, set: (value: string) => void, type: InputType = InputType.Normal) {
    TextInput({ text: type === InputType.Password && read() === MCP_MASK ? '' : read(),
      placeholder: type === InputType.Password && read() === MCP_MASK ?
        this.saved ? (id === 'mcp-token' ? t('已保存，输入可替换') : t('已保存')) : t('请重新填写') : hint })
      .id(id).fontFamily(this.appearance.fontFamily).type(type).defaultFocus(id === 'productivity-name' && this.desktop)
      .attributeModifier(Styles.input).mcpField(this.desktop, this.focus === id, this.appearance.accent)
      .copyOption(type === InputType.Password ? CopyOptions.None : CopyOptions.LocalDevice)
      .showPasswordIcon(type === InputType.Password && read() !== MCP_MASK)
      .accessibilityText(label)
      .onAppear(() => this.focusNew(id))
      .onFocus(() => { this.focus = id; })
      .onBlur(() => { if (this.focus === id) { this.focus = ''; } })
      .onChange((value) => { set(value); this.onChange(); })
  }

  @Builder
  transport() {
    Segmented({ options: ['Streamable HTTP', 'STDIO'], selected: this.form.type === 'stdio' ? 1 : 0,
      controlHeight: this.desktop ? 34 : 38, labelSize: 13, minLabelSize: 11, compIdPrefix: 'mcp-type',
      onSelect: (index) => {
        this.getUIContext().getFocusController().clearFocus();
        this.form.type = index === 1 ? 'stdio' : 'http'; this.onChange();
      } }).width(this.compact ? '100%' : 248)
  }

  @Builder
  row(kind: string, item: McpRow, title: string, placeholder: string) {
    Row({ space: Space.xs }) {
      Row({ space: Space.sm }) {
        if (this.paired(kind)) {
          Column() {
            this.field('mcp-' + kind + '-' + item.id + '-key', kind === 'env' ? t('变量名') : t('请求头名称'),
              () => item.key, kind === 'env' ? t('变量名') : t('请求头名称'), (value) => { item.key = value; })
          }.layoutWeight(0.9)
        }
        Column() {
          this.field('mcp-' + kind + '-' + item.id, title, () => item.value, placeholder, (value) => { item.value = value; },
            this.paired(kind) ? InputType.Password : InputType.Normal)
        }.layoutWeight(1.1)
      }.layoutWeight(1)
      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.trash')).fontSize(17).fontColor([$r('app.color.text_secondary')])
      }.id('remove-mcp-' + kind + '-' + item.id).width(40).height(40).padding(0)
        .hoverEffect(HoverEffect.Highlight).backgroundColor(Color.Transparent)
        .accessibilityText(t('删除{0}', [title])).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
        .onClick(() => { this.form.remove(kind, item.id); this.onChange(); })
    }.width('100%')
  }

  @Builder
  repeatable(kind: string, title: string, action: string, placeholder: string) {
    Column({ space: 9 }) {
      this.label(title)
      ForEach(this.form.rows(kind), (item: McpRow) => {
        this.row(kind, item, title, placeholder)
      }, (item: McpRow) => kind + '-' + item.id)
      Button({ type: ButtonType.Normal }) {
        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.plus')).fontSize(14).fontColor([this.appearance.accent])
          Text(action).fontFamily(this.appearance.fontFamily).fontSize(14).fontWeight(FontWeight.Medium)
            .fontColor(this.appearance.accent)
        }.accessibilityLevel('no-hide-descendants')
      }.id('add-mcp-' + kind).height(this.desktop ? 36 : 42).width('100%').borderRadius(Radius.sm)
        .backgroundColor($r('app.color.surface_variant')).accessibilityText(action)
        .hoverEffect(HoverEffect.Highlight).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
        .onClick(() => this.add(kind))
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  remote() {
    Column({ space: Space.sm }) {
      this.label(t('服务地址'))
      this.field('mcp-url', t('服务地址'), () => this.form.url, 'https://example.com/mcp', (value) => { this.form.url = value; }, InputType.URL)
    }.width('100%').alignItems(HorizontalAlign.Start)
    Column({ space: Space.sm }) {
      if (this.oauth) {
        this.label(t('认证方式'))
        Segmented({ options: [t('无认证'), t('访问令牌'), 'OAuth'],
          selected: this.form.auth === 'oauth' ? 2 : this.form.auth === 'bearer' ? 1 : 0,
          controlHeight: this.desktop ? 34 : 38, compIdPrefix: 'mcp-auth',
          onSelect: (index) => {
            this.form.auth = index === 2 ? 'oauth' : index === 1 ? 'bearer' : 'none';
            this.onChange();
          } })
      } else {
        Row({ space: Space.sm }) {
          this.label(t('使用访问令牌'))
          Blank()
          Toggle({ type: ToggleType.Switch, isOn: this.form.auth === 'bearer' }).id('mcp-no-auth')
            .attributeModifier(Styles.toggle).selectedColor(this.appearance.accent)
            .attributeModifier(systemMaterialAttribute<ToggleAttribute>(this.appearance.control))
            .onChange((enabled) => {
              this.form.auth = enabled ? 'bearer' : 'none';
              this.onChange();
            })
        }.width('100%').constraintSize({ minHeight: 40 })
      }
      if (this.form.auth === 'bearer') {
        this.field('mcp-token', t('访问令牌'), () => this.form.token, 'Bearer Token', (value) => { this.form.token = value; }, InputType.Password)
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
    if (this.form.auth !== 'oauth') {
      Divider().strokeWidth(0.5).color($r('app.color.divider'))
      this.repeatable('header', t('请求头'), t('添加请求头'), t('值'))
    }
  }

  @Builder
  local() {
    Column({ space: Space.sm }) {
      Row() {
        this.label(t('启动命令'))
        Blank()
        Text(t('Linux 沙盒')).fontFamily(this.appearance.fontFamily).fontSize(13).fontColor($r('app.color.text_secondary'))
      }.width('100%')
      this.field('mcp-command', t('启动命令'), () => this.form.command, 'python3', (value) => { this.form.command = value; })
    }.width('100%')
    Divider().strokeWidth(0.5).color($r('app.color.divider'))
    this.repeatable('arg', t('启动参数'), t('添加参数'), t('单个参数'))
    Divider().strokeWidth(0.5).color($r('app.color.divider'))
    this.repeatable('env', t('环境变量'), t('添加环境变量'), t('值'))
    Divider().strokeWidth(0.5).color($r('app.color.divider'))
    this.repeatable('pass', t('透传沙盒环境变量'), t('添加变量'), t('变量名'))
    Divider().strokeWidth(0.5).color($r('app.color.divider'))
    Column({ space: Space.sm }) {
      this.label(t('工作目录'))
      this.field('mcp-cwd', t('工作目录'), () => this.form.cwd, '/work', (value) => { this.form.cwd = value; })
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  build() {
    Column({ space: this.desktop ? 14 : 17 }) {
      Column({ space: Space.sm }) {
        this.label(t('服务名称'))
        this.field('productivity-name', t('服务名称'), () => this.form.name, t('例如：公司知识库'), (value) => { this.form.name = value; })
      }.width('100%').alignItems(HorizontalAlign.Start)
      Divider().strokeWidth(0.5).color($r('app.color.divider'))
      if (this.compact) {
        Column({ space: Space.sm }) {
          this.label(t('连接方式'))
          this.transport()
        }.width('100%').alignItems(HorizontalAlign.Start)
      } else {
        Row({ space: Space.sm }) {
          this.label(t('连接方式'))
          Blank()
          this.transport()
        }.width('100%')
      }
      if (this.form.type === 'stdio') { this.local() }
      else { this.remote() }
    }.width('100%').alignItems(HorizontalAlign.Start).padding(Space.lg)
      .backgroundColor($r('app.color.surface')).borderRadius(Radius.lg)
      .onAreaChange((_old, size) => { this.compact = Number(size.width) < 348; })
  }
}
