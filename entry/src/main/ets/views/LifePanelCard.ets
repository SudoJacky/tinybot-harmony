import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { BoardEditorFrame } from '../services/WidgetSurface';
import { PanelInputs, resolvePanelInputs } from '../model/PanelContract';
import { MailBody, MailReadRequest } from '../model/Mail';
import { Cancellation } from '../services/Cancellation';
import { panelErrorText } from '../model/PanelPresentation';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { Btn, Radius, Motion, gradientColor } from '../common/Theme';
import { t, getLocale } from '../model/I18n';
import { WebUiStorage, WebUiPanelContext, WebUiSpec } from '../model/WebUi';
import { WebUiView } from './WebUiView';
import { IconButton } from '../common/Widgets';
import { PanelNode, PanelRecord, PanelItem, PanelBinding, panelValue, panelText, panelNumber, panelItems, panelPoints } from '../model/LifePanel';

function toneColor(tone?: string): Resource {
  if (tone === 'positive') { return $r('app.color.avatar_1_fg'); }
  if (tone === 'warning') { return $r('app.color.avatar_3_fg'); }
  if (tone === 'negative') { return $r('app.color.avatar_5_fg'); }
  if (tone === 'neutral') { return $r('app.color.text_primary'); }
  return $r('app.color.accent');
}
@Component
struct PanelSparkline {
  @Prop @Watch('draw') points: number[] = [];
  @Prop @Watch('draw') tone: string = 'accent';
  @StorageProp('tinybot.appearance.dark') @Watch('draw') private dark: boolean = false;
  private canvas: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private ready: boolean = false;
  private draw(): void {
    if (!this.ready) { return; }
    const width = this.canvas.width, height = this.canvas.height;
    this.canvas.clearRect(0, 0, width, height);
    const min = Math.min(...this.points), max = Math.max(...this.points), range = max - min || 1;
    const color = this.getUIContext().getHostContext()!.resourceManager.getColorSync(toneColor(this.tone).id) >>> 0;
    this.canvas.strokeStyle = 'rgb(' + ((color >> 16) & 255) + ',' + ((color >> 8) & 255) + ',' + (color & 255) + ')';
    this.canvas.lineWidth = 2.5; this.canvas.lineJoin = 'round';
    this.canvas.beginPath();
    this.points.forEach((value: number, index: number) => {
      const x = 3 + index / (this.points.length - 1) * (width - 6), y = height - 4 - (value - min) / range * (height - 8);
      if (index === 0) { this.canvas.moveTo(x, y); } else { this.canvas.lineTo(x, y); }
    });
    this.canvas.stroke();
  }
  build() {
    Canvas(this.canvas).width('100%').height(72).onReady(() => { this.ready = true; this.draw(); })
      .onAreaChange(() => this.draw())
      .accessibilityText(t('趋势：{0}', [this.points.join(', ')]))
  }
}
@Component
struct PanelComponent {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop panel: PanelRecord;
  @Prop node: PanelNode;
  @Prop interactive: boolean = true;
  @Prop expanded: boolean = false;
  @Prop compact: boolean = false;
  onToggle: (node: string, item: string, done: boolean) => void = () => {};
  onRefresh: () => void = () => {};
  @State private revealed: boolean = false;
  private value(binding: PanelBinding): Object | null { return panelValue(binding, this.panel.data, this.panel.user); }
  private label(): string { return this.node.text ? panelText(this.value(this.node.text)) : ''; }
  private children(): PanelNode[] { return this.panel.definition.nodes.filter((node: PanelNode) => node.parent === this.node.id); }
  private items(): PanelItem[] { return panelItems(this.value(this.node.items!)); }
  private checked(item: PanelItem): boolean {
    const key = this.node.id + ':' + item.id;
    return Object.keys(this.panel.user).includes(key) ? this.panel.user[key] : item.done === true;
  }
  private completed(): number { return this.items().filter((item: PanelItem) => this.checked(item)).length; }
  private metric(): string { return panelNumber(this.value(this.node.value!)).toFixed(this.node.decimals === undefined ? 0 : this.node.decimals) + (this.node.suffix || ''); }
  @Builder private caption() {
    if (this.node.text) {
      Text(this.label()).fontFamily(this.appearance.fontFamily).fontSize(12).fontColor($r('app.color.text_secondary')).maxLines(2)
    }
  }
  build() {
    if (this.node.kind === 'Row') {
      Row({ space: 12 }) {
        ForEach(this.children(), (child: PanelNode) => {
          PanelComponent({ panel: this.panel, node: child, interactive: this.interactive, expanded: this.expanded, compact: this.compact, onToggle: this.onToggle, onRefresh: this.onRefresh }).layoutWeight(1)
        }, (child: PanelNode) => child.id)
      }.width('100%').alignItems(VerticalAlign.Top)
    } else if (this.node.kind === 'Column') {
      Column({ space: 10 }) {
        ForEach(this.children(), (child: PanelNode) => {
          PanelComponent({ panel: this.panel, node: child, interactive: this.interactive, expanded: this.expanded, compact: this.compact, onToggle: this.onToggle, onRefresh: this.onRefresh })
        }, (child: PanelNode) => child.id)
      }.width('100%').alignItems(HorizontalAlign.Start)
    } else if (this.node.kind === 'Text') {
      Text(this.label()).fontFamily(this.appearance.fontFamily).fontSize(14).fontColor(toneColor(this.node.tone)).width('100%')
    } else if (this.node.kind === 'Metric') {
      Column({ space: 4 }) {
        this.caption()
        if (this.node.private) {
          Button(this.revealed ? this.metric() : '••••').type(ButtonType.Normal).backgroundColor(Color.Transparent)
            .fontSize(28).fontWeight(FontWeight.Medium).fontColor(toneColor(this.node.tone)).padding(0)
            .accessibilityText(this.revealed ? t('隐藏数值') : t('显示数值')).onClick(() => { this.revealed = !this.revealed; })
        } else {
          Text(this.metric()).fontFamily(this.appearance.fontFamily).fontSize(28).fontWeight(FontWeight.Medium)
            .fontColor(toneColor(this.node.tone)).maxLines(1).minFontSize(18).maxFontSize(28)
        }
      }.width('100%').alignItems(HorizontalAlign.Start)
    } else if (this.node.kind === 'Progress') {
      Column({ space: 8 }) {
        this.caption()
        Text(panelNumber(this.value(this.node.value!)).toString() + ' / ' + panelNumber(this.value(this.node.max!)).toString())
          .fontSize(18).fontColor(toneColor(this.node.tone))
        Progress({ value: panelNumber(this.value(this.node.value!)), total: panelNumber(this.value(this.node.max!)), type: ProgressType.Linear })
          .color(toneColor(this.node.tone)).width('100%').style({ strokeWidth: 6 })
      }.width('100%').alignItems(HorizontalAlign.Start)
    } else if (this.node.kind === 'Sparkline') {
      Column({ space: 4 }) {
        this.caption()
        PanelSparkline({ points: panelPoints(this.value(this.node.value!)), tone: this.node.tone || 'accent' })
      }.width('100%')
    } else if (this.node.kind === 'ItemList' || this.node.kind === 'Checklist') {
      Column({ space: 8 }) {
        this.caption()
        if (this.node.kind === 'Checklist') {
          Row() {
            Text(t('已完成 {0}/{1}', [this.completed(), this.items().length])).fontSize(12).fontColor(toneColor(this.node.tone))
          }.width('100%')
          Progress({ value: this.completed(), total: Math.max(1, this.items().length), type: ProgressType.Linear })
            .color(toneColor(this.node.tone)).width('100%').style({ strokeWidth: 4 })
        }
        ForEach(this.items().slice(0, this.compact ? 0 : this.expanded ? 100 : Math.min(this.node.limit || 3, 3)), (item: PanelItem) => {
          Row({ space: 8 }) {
            if (this.node.kind === 'Checklist') {
              Checkbox({ name: item.id, group: this.node.id }).select(this.checked(item)).enabled(this.interactive)
                .selectedColor(toneColor(this.node.tone)).width(22).height(22).margin(0)
                .accessibilityText(item.label).onChange((done: boolean) => { if (done !== this.checked(item)) { this.onToggle(this.node.id, item.id, done); } })
            }
            Text(item.label).fontFamily(this.appearance.fontFamily).fontSize(14).layoutWeight(1)
              .fontColor(this.node.kind === 'Checklist' && this.checked(item) ? $r('app.color.text_tertiary') : $r('app.color.text_primary'))
              .decoration({ type: this.node.kind === 'Checklist' && this.checked(item) ? TextDecorationType.LineThrough : TextDecorationType.None }).maxLines(2)
            if (item.value !== undefined) { Text(item.value).fontSize(12).fontColor($r('app.color.text_secondary')).maxLines(1) }
          }.width('100%').constraintSize({ minHeight: 32 })
        }, (item: PanelItem) => item.id)
        if (!this.expanded && this.items().length > (this.compact ? 0 : Math.min(this.node.limit || 3, 3))) {
          Text(t('还有 {0} 项', [this.items().length - (this.compact ? 0 : Math.min(this.node.limit || 3, 3))])).fontSize(12).fontColor($r('app.color.text_tertiary'))
        }
      }.width('100%').alignItems(HorizontalAlign.Start)
    } else if (this.node.kind === 'ActionButton' && this.interactive) {
      Button(this.label()).attributeModifier(Btn.tonal).enabled(this.interactive).onClick(this.onRefresh)
    }
  }
}
@Component
export struct LifePanelCard {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @StorageProp('tinybot.appearance.dark') private dark: boolean = false;
  @Prop panel: PanelRecord;
  @Prop busy: boolean = false;
  @Prop interactive: boolean = true;
  @Prop onBoard: boolean = false;
  @Prop cardSize: string = '';
  @Prop detail: boolean = false;
  @Prop snapshotMode: boolean = false;
  @Prop sharedCardId: string = '';
  desktopArtwork: boolean = false;
  widgetProbe: string = '';
  widgetActivation?: Promise<string>;
  widgetContext?: common.ExtensionContext;
  onSnapshot?: (pixel: image.PixelMap, report?: string) => void;
  onEditorReady?: (capture: (aspect: number) => Promise<BoardEditorFrame>) => void;
  onEditorFinish?: () => void;
  onSnapshotError: (error: string) => void = () => {};
  @Prop timestamp: string = '';
  @Prop showFooter: boolean = true;
  @Prop editing: boolean = false;
  @Prop viewHeight: number = 0;
  @Prop frameHeight: number = 0;
  @State private menuVisible: boolean = false;
  @State private menuAnchor: Position = { x: 0, y: 0 };
  @State private layoutAction: string = '';
  private cardWidth: number = 0;
  private cardHeight: number = 0;
  private contentHeight: number = 0;
  pageScroller?: Scroller;
  private pageScrollY: number = 0;
  private scrollPage(event: GestureEvent): void {
    if (!this.pageScroller || this.detail || this.layoutAction) { return; }
    const delta = event.offsetY - this.pageScrollY;
    this.pageScrollY = event.offsetY;
    this.pageScroller.scrollBy(0, -delta);
  }
  private finishPageScroll(event: GestureEvent): void {
    if (!this.pageScroller || this.detail || this.layoutAction) { return; }
    this.scrollPage(event);
    if (event.velocityY !== 0) { this.pageScroller.fling(event.velocityY); }
  }
  storage?: WebUiStorage;
  viewStorage?: WebUiStorage;
  onRun: (inputs?: PanelInputs) => Promise<void> = async () => {};
  onReadMail?: (request: MailReadRequest, cancellation: Cancellation) => Promise<MailBody>;
  onRuntimeError: (message: string, revision: number) => void = () => {};
  onMoveStart: (event: GestureEvent) => void = () => {};
  onMoveUpdate: (event: GestureEvent) => void = () => {};
  onMoveEnd: (event: GestureEvent) => void = () => {};
  onMoveCancel: () => void = () => {};
  onResize: (event: GestureEvent, finished: boolean, height: number) => void = () => {};
  private cornerAction(event: BaseGestureEvent): string {
    if (!this.onBoard || !this.interactive || this.detail || this.editing || this.panel.archived) { return ''; }
    const finger = event.fingerList.find((point: FingerInfo) => !!point);
    if (!finger || this.cardWidth <= 0 || this.cardHeight <= 0) { return ''; }
    const cornerX = Math.min(48, this.cardWidth / 2), cornerY = Math.min(48, this.cardHeight / 2);
    if (finger.localX >= 0 && finger.localX < cornerX && finger.localY >= 0 && finger.localY < cornerY) { return 'move'; }
    if (finger.localX >= this.cardWidth - cornerX && finger.localX <= this.cardWidth &&
      finger.localY >= this.cardHeight - cornerY && finger.localY <= this.cardHeight) { return 'resize'; }
    return '';
  }
  private beginPress(event: GestureEvent): void {
    this.layoutAction = this.cornerAction(event);
    if (this.layoutAction === 'move') { this.onMoveStart(event); }
    else if (!this.layoutAction) {
      const finger = event.fingerList.find((point: FingerInfo) => !!point);
      if (!finger) { return; }
      this.menuAnchor = { x: finger.localX, y: finger.localY };
      this.menuVisible = true;
    }
  }
  private panLayout(event: GestureEvent, finished: boolean): void {
    if (this.layoutAction === 'move') {
      if (finished) { this.onMoveEnd(event); } else { this.onMoveUpdate(event); }
    } else if (this.layoutAction === 'resize') { this.onResize(event, finished, this.contentHeight); }
    if (finished) { this.layoutAction = ''; }
  }
  private cancelPress(): void {
    if (this.layoutAction) { this.layoutAction = ''; this.onMoveCancel(); }
  }
  @Builder private layoutHints() {
    Stack({ alignContent: Alignment.TopStart }) {
      Stack({ alignContent: Alignment.BottomEnd }) {
      Shape() {
        Path().commands('M16 44 H28 Q44 44 44 28 V16').hitTestBehavior(HitTestMode.None)
      }.viewPort({ x: 0, y: 0, width: '48px', height: '48px' })
        .width(48).height(48).constraintSize({ maxWidth: '50%', maxHeight: '50%' }).fill(Color.Transparent).stroke(this.appearance.accent)
        .strokeWidth('4px').strokeLineCap(LineCapStyle.Round).strokeLineJoin(LineJoinStyle.Round)
        .opacity(this.layoutAction === 'resize' ? 0.65 : 0.22)
        .hitTestBehavior(HitTestMode.None)
        .id('panel-resize-hint-' + this.panel.id)
      }.width('100%').height('100%').hitTestBehavior(HitTestMode.None).id('panel-resize-anchor-' + this.panel.id)
    }.width('100%').height('100%').hitTestBehavior(HitTestMode.None)
      .accessibilityLevel('no-hide-descendants').id('panel-layout-hints-' + this.panel.id)
  }
  private viewContent(): string {
    const view = this.panel.definition.view!;
    // The definition height is a starting viewport; inline cards follow their actual content.
    // Long presses belong to native card actions. Keep text entry selectable.
    // Content-measured lists must not feed their viewport height back into the card.
    // A board/detail supplies an explicit viewport, so viewport-filling layouts are safe there.
    const height = this.viewHeight > 0 ? '100vh' : 'auto';
    const desktopCss = this.desktopArtwork && this.panel.definition.source?.type === 'provider-balance' ?
      '\narticle.wallet #refresh.icon-button{visibility:hidden!important}' +
      '@media(max-height:204px){article.wallet:has(#wallet-header){padding:8px 16px;border:0;border-radius:0}' +
      'article.wallet #wallet-header button{min-height:32px}article.wallet #wallet-header .icon-button{height:32px}' +
      'article.wallet .hero{padding-top:4px}article.wallet #time{margin-top:4px}}' : '';
    const css = view.css + desktopCss + '\nhtml{--tinybot-card-height:' + height + ';user-select:none;-webkit-user-select:none}input,textarea,[contenteditable=true]{user-select:text;-webkit-user-select:text}';
    const content: WebUiSpec = { version: view.version, html: view.html, css: css, js: view.js,
      library: view.library, height: view.height, autoHeight: true };
    return JSON.stringify(content);
  }
  private context(): WebUiPanelContext {
    return { data: this.panel.data, title: this.panel.definition.title, status: this.busy ? 'running' : this.panel.error ? 'failed' : 'ready',
      canRefresh: !!this.panel.definition.source && !this.panel.archived,
      canReadMail: this.panel.definition.source?.type === 'mail' && !this.panel.archived && !!this.onReadMail,
      locale: getLocale(), theme: this.dark ? 'dark' : 'light', inputs: resolvePanelInputs(this.panel.definition.inputs, this.panel.inputs || {}),
      tokens: { 'text': gradientColor($r('app.color.text_primary'), 1), 'surface': gradientColor($r('app.color.surface'), 1), 'accent': gradientColor(this.appearance.accent, 1),
        'on-accent': gradientColor(this.appearance.onAccent, 1), 'text-secondary': gradientColor($r('app.color.text_secondary'), 1),
        'surface-muted': gradientColor($r('app.color.surface_variant'), 1), 'danger': gradientColor($r('app.color.danger'), 1) } };
  }
  onOpen: () => void = () => {};
  onRefresh: () => void = () => {};
  onToggle: (node: string, item: string, done: boolean) => void = () => {};
  onArchive: () => void = () => {};
  onConnect: () => void = () => {};
  onPin: () => void = () => {};
  onUnpin: () => void = () => {};
  onTask: () => void = () => {};
  onEdit: () => void = () => {};
  @Builder private menu() {
    Menu() {
      MenuItemGroup({ header: this.panel.definition.title, footer: this.timestamp }) {
        if (!this.detail) { MenuItem({ content: t('展开卡片') }).onClick(this.onOpen) }
        if (this.panel.definition.source && !this.panel.archived) {
          MenuItem({ content: this.busy ? t('刷新中') : t('刷新') }).enabled(!this.busy).onClick(this.onRefresh)
        }
      }
      MenuItem({ content: t('用 AI 修改卡片') }).onClick(this.onEdit)
      MenuItem({ content: t('固定到看板') }).onClick(this.onPin)
      if (this.onBoard) { MenuItem({ content: t('从此看板移除') }).onClick(this.onUnpin) }
      if (this.panel.definition.source) { MenuItem({ content: t('刷新任务与记录') }).onClick(this.onTask) }
      if (this.panel.definition.source?.auth) { MenuItem({ content: t('API 连接') }).onClick(this.onConnect) }
      MenuItem({ content: this.panel.archived ? t('恢复') : t('移除') }).onClick(this.onArchive)
    }
  }
  @Builder private content() {
    Column({ space: this.panel.definition.view ? 0 : 10 }) {
      if (!this.panel.definition.view || this.editing) {
      Row({ space: 6 }) {
        if (this.editing) {
          Text('⠿').fontSize(24).fontColor($r('app.color.text_secondary')).width(40).height(44).textAlign(TextAlign.Center)
            .clickEffect(Motion.pressSmall).accessibilityText(t('拖动卡片')).id('panel-drag-' + this.panel.id)
            .gesture(PanGesture().onActionStart(this.onMoveStart).onActionUpdate(this.onMoveUpdate).onActionEnd(this.onMoveEnd).onActionCancel(this.onMoveCancel))
        }
        Button({ type: ButtonType.Normal }) {
          Text(this.panel.definition.title).fontSize(14).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%').textAlign(TextAlign.Start)
        }.backgroundColor(Color.Transparent).padding(0).layoutWeight(1).constraintSize({ minHeight: 40 })
          .clickEffect(Motion.press).onClick(() => { if (!this.editing) { this.onOpen(); } })
          .accessibilityText(t('打开卡片「{0}」', [this.panel.definition.title]))
        if (this.interactive && !this.editing) {
          Button({ type: ButtonType.Normal }) { Text('⋯').fontSize(24).fontColor($r('app.color.text_secondary')) }
            .backgroundColor(Color.Transparent).borderRadius(8).width(36).height(40).padding(0)
            .clickEffect(Motion.pressSmall).bindMenu(this.menu()).accessibilityText(t('卡片选项'))
        } else if (!this.interactive && !this.snapshotMode) {
          IconButton({ chevron: 'right', label: t('打开卡片「{0}」', [this.panel.definition.title]),
            diameter: 36, onTap: this.onOpen })
        }
      }.width('100%').padding(this.panel.definition.view ? { left: 12, right: 12, top: 4, bottom: 4 } : 0)
      }
      if (!this.snapshotMode || !this.panel.definition.view) {
        if (this.panel.runtimeError) {
          Text(this.panel.runtimeError).fontSize(12).fontColor($r('app.color.danger')).maxLines(3).padding(12)
          if (this.interactive) { Button(t('让 AI 修复')).attributeModifier(Btn.tonal).onClick(this.onEdit).margin(8) }
        }
        if (this.panel.error) {
          Text(panelErrorText(this.panel.error)).fontSize(12).fontColor($r('app.color.danger')).maxLines(this.detail ? 8 : 3)
            .width('100%').accessibilityText(t('刷新失败：{0}', [panelErrorText(this.panel.error)]))
            .padding(this.panel.definition.view ? { left: 12, right: 12, bottom: 8 } : 0)
        }
        if (this.panel.definition.source && !this.panel.refreshedAt) {
          Text(t('初始数据 · 尚未从数据源更新')).fontSize(11).fontColor($r('app.color.text_secondary')).width('100%')
            .padding(this.panel.definition.view ? { left: 12, right: 12, bottom: 8 } : 0)
        }
        if (this.panel.paused && this.panel.definition.source) {
          Text(t('自动更新已暂停')).fontSize(11).fontColor($r('app.color.text_secondary')).width('100%')
            .padding(this.panel.definition.view ? { left: 12, right: 12, bottom: 8 } : 0)
        }
      }
      if (this.panel.definition.view) {
        if (this.storage) {
          WebUiView({ content: this.viewContent(), storage: this.storage, viewStorage: this.viewStorage, panelContext: this.context(),
            onEditorReady: this.onEditorReady, onEditorFinish: this.onEditorFinish,
            widgetProbe: this.widgetProbe, widgetActivation: this.widgetActivation, widgetContext: this.widgetContext, snapshotMode: this.snapshotMode, preflight: this.snapshotMode, onSnapshot: this.onSnapshot, onValidation: this.onSnapshotError,
            interactive: this.interactive && !this.panel.archived && !this.editing && !this.layoutAction, preferParentScroll: !this.detail, viewportHeight: this.viewHeight, onPanelRefresh: this.onRun, onPanelReadMail: this.onReadMail,
            onHeight: (height: number) => { this.contentHeight = height; },
            onRuntimeError: (message: string) => this.onRuntimeError(message, this.panel.configRevision) })
        } else {
          Button(t('打开交互卡片')).attributeModifier(Btn.tonal).onClick(this.onOpen)
            .margin({ left: 12, right: 12, top: 8, bottom: 8 })
        }
      } else {
      Column({ space: 10 }) {
        ForEach(this.panel.definition.nodes.filter((node: PanelNode) => !node.parent), (node: PanelNode) => {
          PanelComponent({ panel: this.panel, node: node, interactive: this.interactive && !this.editing && !this.layoutAction && !this.busy && !this.panel.archived,
            expanded: this.detail || (this.cardSize || this.panel.layout?.size || this.panel.definition.size) === 'L', compact: !this.detail && (this.cardSize || this.panel.layout?.size || this.panel.definition.size) === 'S',
            onToggle: this.onToggle, onRefresh: this.onRefresh })
        }, (node: PanelNode) => node.id)
      }.width('100%').alignItems(HorizontalAlign.Start)
      }
      if (this.showFooter && !this.panel.definition.view) {
      Row({ space: 4 }) {
        Text(this.timestamp).fontSize(11).fontColor($r('app.color.text_secondary')).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.interactive && this.panel.definition.source && !this.panel.archived) {
          Button(this.busy ? t('刷新中') : t('刷新')).type(ButtonType.Normal).fontSize(11).padding({ left: 4, right: 4 })
            .height(40).constraintSize({ minWidth: 40 }).backgroundColor(Color.Transparent).fontColor($r('app.color.text_secondary')).enabled(this.interactive && !this.busy && !this.editing).onClick(this.onRefresh)
        }
      }.width('100%').padding(this.panel.definition.view ? { left: 12, right: 12, top: 4, bottom: 4 } : 0)
      }
      if (this.editing) {
        Row() {
          Text(t('拖动调整尺寸')).fontSize(11).fontColor($r('app.color.text_secondary')).layoutWeight(1)
          Text('↘').fontSize(24).width(44).height(44).textAlign(TextAlign.Center).id('panel-resize-' + this.panel.id)
            .clickEffect(Motion.pressSmall).accessibilityText(t('调整卡片尺寸')).gesture(PanGesture()
              .onActionStart((event: GestureEvent) => this.onResize(event, false, this.contentHeight))
              .onActionUpdate((event: GestureEvent) => this.onResize(event, false, this.contentHeight))
              .onActionEnd((event: GestureEvent) => this.onResize(event, true, this.contentHeight)).onActionCancel(this.onMoveCancel))
        }.width('100%').padding(this.panel.definition.view ? { left: 12, right: 12 } : 0)
      }
    }.width('100%').padding(this.panel.definition.view ? 0 : 14)
  }
  build() {
    Stack({ alignContent: Alignment.TopStart }) {
    Column() {
      if (this.frameHeight > 0) {
        Scroll() { this.content() }
          .width('100%').height(this.frameHeight).align(Alignment.Top)
          .scrollable(this.panel.definition.view ? ScrollDirection.None : ScrollDirection.Vertical)
          // Relay Web gestures through this frame too, so fixed-size cards cannot trap board scrolling.
          .scrollBar(BarState.Off).nestedScroll({ scrollForward: this.detail ? NestedScrollMode.SELF_FIRST : NestedScrollMode.PARENT_FIRST,
            scrollBackward: this.detail ? NestedScrollMode.SELF_FIRST : NestedScrollMode.PARENT_FIRST })
      } else { this.content() }
    }.width('100%').height(this.frameHeight > 0 ? this.frameHeight : undefined)
      if (this.onBoard && this.interactive && !this.detail && !this.editing && !this.panel.archived) {
        this.layoutHints()
      }
    }.width('100%').height(this.frameHeight > 0 ? this.frameHeight : undefined)
      .backgroundColor(this.panel.definition.view ? Color.Transparent : $r('app.color.surface'))
      .borderRadius(Radius.lg).border({ width: this.panel.definition.view ? 0 : 1, color: $r('app.color.divider') })
      .geometryTransition(this.sharedCardId).transition(this.sharedCardId ? TransitionEffect.OPACITY : TransitionEffect.IDENTITY)
      .clip(this.frameHeight > 0 || !!this.panel.definition.view)
      .onAreaChange((_old: Area, area: Area) => { this.cardWidth = Number(area.width); this.cardHeight = Number(area.height); })
      // DOM overflow areas inside an iframe consume touch before Web.nestedScroll.
      // Own only vertical pans here; taps/horizontal gestures stay with the card,
      // and holding a corner still selects the existing move/resize sequence.
      .priorityGesture(GestureGroup(GestureMode.Exclusive,
        GestureGroup(GestureMode.Sequence,
        LongPressGesture({ repeat: false, duration: 350 }).tag('panel-press').onAction((event: GestureEvent) => this.beginPress(event)),
        PanGesture().onActionStart((event: GestureEvent) => this.panLayout(event, false))
          .onActionUpdate((event: GestureEvent) => this.panLayout(event, false))
          .onActionEnd((event: GestureEvent) => this.panLayout(event, true))).onCancel(() => this.cancelPress()),
        PanGesture({ direction: PanDirection.Vertical }).tag('panel-scroll')
          .onActionStart((event: GestureEvent) => { this.pageScrollY = 0; this.scrollPage(event); })
          .onActionUpdate((event: GestureEvent) => this.scrollPage(event))
          .onActionEnd((event: GestureEvent) => this.finishPageScroll(event))))
      .onGestureRecognizerJudgeBegin((event: BaseGestureEvent, recognizer: GestureRecognizer) => {
        if (recognizer.getTag() === 'panel-scroll') {
          return this.pageScroller && !this.detail && !this.editing && !this.layoutAction ? GestureJudgeResult.CONTINUE : GestureJudgeResult.REJECT;
        }
        return recognizer.getTag() === 'panel-press' && !this.cornerAction(event) && (!this.panel.definition.view || !this.interactive || this.editing)
          ? GestureJudgeResult.REJECT : GestureJudgeResult.CONTINUE;
      })
      .bindContextMenu(this.menuVisible, this.menu, { systemMaterial: this.appearance.menu, mask: false,
        anchorPosition: this.menuAnchor,
        onDisappear: () => { this.menuVisible = false; } })
      .onClick(() => { if (!this.interactive) { this.onOpen(); } })
  }
}
