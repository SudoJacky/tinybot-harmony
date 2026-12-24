import { ShuffleLoader } from '../common/ShuffleLoader';
import { image } from '@kit.ImageKit';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { Motion, Btn } from '../common/Theme';
import { BoardEntry, BoardItem } from '../model/LifeBoard';
import { ChoiceTarget } from '../model/WidgetChoice';
import { PanelEntry } from '../model/LifePanel';
import { t } from '../model/I18n';
import { LifeBoards } from '../services/LifeBoards';
import { LifePanels } from '../services/LifePanels';
import { WidgetContent, WidgetInstance, widgetStatus } from '../services/BoardWidgetStore';
import { supportsDesktopEditor, supportsInlineRefresh, widgetContent, widgetStamp } from '../services/BoardWidgetSource';
import { boardWidgetFields, boardWidgetRefreshIcon } from '../widget/BoardWidgetFace';
import { boardWidgetWidth } from '../model/HomePanel';
import { BoardWidgetArtwork } from './BoardWidgetArtwork';

export interface WidgetCardChoice { item: BoardItem; entry: PanelEntry; }
export interface WidgetBoardChoice { board: BoardEntry; cards: WidgetCardChoice[]; }

@Component
export struct BoardWidgetPicker {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop boards: WidgetBoardChoice[] = [];
  @Prop instance: WidgetInstance;
  initialBoard: string = '';
  filesDir: string = '';
  onConfirm: (board: BoardEntry, card: WidgetCardChoice, original: boolean, pixel?: image.PixelMap, choices?: ChoiceTarget[]) => Promise<void> =
    async () => {};
  @State private boardKey: string = '';
  @State private mountId: string = '';
  @State private original: boolean = true;
  @State private pixel?: image.PixelMap = undefined;
  @State private pixelKey: string = '';
  @State private failure: string = '';
  @State private failureKey: string = '';
  @State private attempt: number = 0;
  @State private saving: boolean = false;
  @State private stageWidth: number = 320;
  private mounted: boolean = false;
  private availableTargets: ChoiceTarget[] = [];
  private publishingPixel?: image.PixelMap;

  private boardId(board: BoardEntry): string { return board.workspaceId + '/' + board.board.id; }
  private board(): WidgetBoardChoice { return this.boards.find((b: WidgetBoardChoice) => this.boardId(b.board) === this.boardKey) || this.boards[0]; }
  private card(): WidgetCardChoice { return this.board().cards.find((c: WidgetCardChoice) => c.item.mountId === this.mountId) || this.board().cards[0]; }
  private showsArtwork(): boolean { return this.original || !this.card().entry.panel.definition.desktop; }
  private fields(): WidgetContent { return widgetContent(this.card().entry.panel, this.card().item, false); }
  private renderKey(): string {
    return this.boardId(this.board().board) + '/' + this.card().item.mountId + '/' +
      widgetStamp(this.card().entry.panel, this.card().item) + '/' + this.attempt;
  }
  private ready(): boolean { return this.boards.length > 0 && (!this.showsArtwork() || (!!this.pixel && this.pixelKey === this.renderKey())); }
  private previewWidth(): number { return Math.min(this.stageWidth - 24, boardWidgetWidth(this.instance.size)); }
  private previewHeight(): number { return this.previewWidth() * this.instance.frameHeight / boardWidgetWidth(this.instance.size); }

  aboutToAppear(): void {
    this.mounted = true;
    const binding = this.instance.selection;
    this.boardKey = binding ? binding.boardWorkspace + '/' + binding.boardId : this.initialBoard;
    this.mountId = binding?.mountId || '';
    if (binding && this.boards.length && this.card().item.mountId === binding.mountId) { this.original = !!binding.preview; }
  }
  aboutToDisappear(): void { this.mounted = false; if (!this.saving) { this.pixel?.release(); } }
  private select(board: WidgetBoardChoice, card: WidgetCardChoice): void {
    this.boardKey = this.boardId(board.board); this.mountId = card.item.mountId!; this.original = true;
    this.failure = '';
  }
  private received(key: string, pixel: image.PixelMap, choices: ChoiceTarget[]): void {
    if (!this.mounted || !this.boards.length || key !== this.renderKey()) { pixel.release(); return; }
    const previous = this.pixel;
    this.availableTargets = choices; this.pixel = pixel; this.pixelKey = key; this.failure = '';
    if (previous !== this.publishingPixel) { previous?.release(); }
  }
  private async confirm(): Promise<void> {
    if (!this.ready() || this.saving) { return; }
    this.saving = true; this.failure = '';
    this.publishingPixel = this.showsArtwork() ? this.pixel : undefined;
    try {
      await this.onConfirm(this.board().board, this.card(), this.showsArtwork(), this.publishingPixel, this.showsArtwork() ? this.availableTargets : []);
    } catch (err) {
      if (this.mounted && this.boards.length) { this.failure = (err as Error).message; this.failureKey = this.renderKey(); }
    } finally {
      if (this.publishingPixel !== this.pixel) { this.publishingPixel?.release(); }
      this.publishingPixel = undefined; this.saving = false;
      if (!this.mounted) { this.pixel?.release(); }
    }
  }

  @Builder private summary(content: WidgetContent) {
    boardWidgetFields({ title: content.title, line1: content.lines[0] || '', line2: content.lines[1] || '',
      line3: content.lines[2] || '', status: widgetStatus(content) })
  }

  @Builder private preview() {
    Column({ space: 8 }) {
      Row() {
        Text(t('桌面预览')).fontSize(13).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_secondary')).layoutWeight(1)
        Text(this.instance.size.replace('*', ' × ')).fontSize(12).fontColor($r('app.color.text_secondary'))
      }.width('100%')
      Stack() {
        if (this.showsArtwork()) {
          ForEach([this.renderKey()], (key: string) => {
            BoardWidgetArtwork({ panel: this.card().entry.panel, formSize: this.instance.size, frameHeight: this.instance.frameHeight,
              storage: new LifePanels(this.filesDir).repository(this.card().entry.workspaceId)
                .binding(this.card().entry.panel.id, this.card().entry.panel.configRevision),
              viewStorage: new LifeBoards(this.filesDir).binding(this.board().board.workspaceId, this.board().board.board.id, this.card().item.mountId!),
              onReady: (pixel: image.PixelMap, choices: ChoiceTarget[]) => this.received(key, pixel, choices),
              onError: (reason: string) => { if (this.mounted && this.boards.length && key === this.renderKey()) { this.failureKey = key; this.failure = reason; } } })
              .hitTestBehavior(HitTestMode.None).accessibilityLevel('no-hide-descendants')
          }, (key: string) => key)
        }
        Stack() {
          Stack({ alignContent: Alignment.TopEnd }) {
            if (!this.showsArtwork()) {
              this.summary(this.fields())
            } else if (this.pixel && this.pixelKey === this.renderKey()) {
              Image(this.pixel).width('100%').height('100%').objectFit(ImageFit.Cover).accessibilityText(this.card().entry.panel.definition.title).transition(Motion.contentEnter)
            } else if (this.failure && this.failureKey === this.renderKey()) {
              Button(t('重试')).attributeModifier(Btn.tonal).align(Alignment.Center)
                .onClick(() => { this.failure = ''; this.attempt++; })
            } else {
              ShuffleLoader({ diameter: 24, label: t('等待中') }).align(Alignment.Center).transition(Motion.loadingExit)
            }
            Stack() { boardWidgetRefreshIcon({ artwork: this.showsArtwork() }) }.margin({ top: 10, right: 10 }).accessibilityLevel('no')
          }.width(this.previewWidth()).height(this.previewHeight())
            .borderRadius(20).clip(true).backgroundColor($r('app.color.surface'))
        }.width('100%').height('100%').backgroundColor($r('app.color.surface_variant'))
      }.width('100%').height(this.previewHeight() + 24)
        .borderRadius(20).clip(true).onAreaChange((_old: Area, area: Area) => { this.stageWidth = Number(area.width); })
    }.width('100%')
  }

  @Builder private list() {
    Row({ space: 8 }) {
      Text(t('看板')).fontSize(15).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary')).layoutWeight(1)
      Select(this.boards.map((b: WidgetBoardChoice): SelectOption => ({ value: b.board.board.title })))
        .selected(this.boards.indexOf(this.board())).value(this.board().board.board.title).font({ size: 14 })
        .constraintSize({ maxWidth: '76%', minHeight: 44 }).backgroundColor($r('app.color.surface_variant')).id('widget-picker-board')
        .onSelect((index: number) => { const b = this.boards[index]; if (b) { this.select(b, b.cards[0]); } })
    }.width('100%')
    Column() {
      ForEach(this.board().cards, (c: WidgetCardChoice, index: number) => {
        if (index > 0) { Divider().color($r('app.color.divider')).margin({ left: 14, right: 14 }) }
        Button({ type: ButtonType.Normal }) {
          Row({ space: 12 }) {
            Text(c.entry.panel.definition.title).fontSize(15).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
              .textAlign(TextAlign.Start).layoutWeight(1).fontColor($r('app.color.text_primary'))
            if (c.item.mountId === this.card().item.mountId) {
              SymbolGlyph($r('sys.symbol.checkmark')).fontSize(16).fontColor([this.appearance.accent])
            }
          }.width('100%').constraintSize({ minHeight: 48 }).padding({ left: 14, right: 14, top: 8, bottom: 8 })
        }.width('100%').padding(0).backgroundColor(c.item.mountId === this.card().item.mountId ? this.appearance.accentContainer : $r('app.color.surface'))
          .accessibilityText(c.entry.panel.definition.title).accessibilitySelected(c.item.mountId === this.card().item.mountId)
          .id('widget-choice-' + c.item.mountId).onClick(() => { if (c.item.mountId !== this.card().item.mountId) { this.select(this.board(), c); } })
      }, (c: WidgetCardChoice) => c.item.mountId!)
    }.width('100%').borderRadius(16).clip(true)
  }

  build() {
    Column() {
      if (this.boards.length) {
        Scroll() {
          Column({ space: 12 }) {
            this.preview()
            if (this.card().entry.panel.definition.view) {
              Text(this.showsArtwork() && this.pixelKey === this.renderKey() && this.availableTargets.length ?
                t('可在桌面点选 {0} 个按钮', [String(this.availableTargets.length)]) : !supportsDesktopEditor(this.card().entry.panel) ?
                  this.card().entry.panel.definition.source?.type === 'provider-balance' ? t('点右上角可在桌面查询余额') :
                  t('此卡片的数据源需要在 Tinybot 中运行') : t('轻点桌面卡片即可打开半屏表单'))
                .fontSize(13).fontColor($r('app.color.text_secondary')).width('100%')
            }
            if (this.card().entry.panel.definition.desktop) {
              Row({ space: 12 }) {
                Column({ space: 2 }) {
                  Text(t('数据摘要')).fontSize(15).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
                  Text(this.original ? (widgetContent(this.card().entry.panel, this.card().item, true).openToRefresh ? t('原样显示，刷新时打开 Tinybot') : t('原样显示，在桌面刷新')) : supportsInlineRefresh(this.card().entry.panel) ?
                    t('在桌面直接刷新数据') : t('只显示这张卡片的数据字段'))
                    .fontSize(12).fontColor($r('app.color.text_secondary'))
                }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                Toggle({ type: ToggleType.Switch, isOn: !this.original }).selectedColor(this.appearance.accent)
                  .accessibilityText(t('数据摘要')).id('widget-picker-summary').onChange((on: boolean) => { this.original = !on; this.failure = ''; })
              }.width('100%').padding({ left: 14, right: 10, top: 8, bottom: 8 }).backgroundColor($r('app.color.surface')).borderRadius(16)
            }
            this.list()
          }.width('100%').padding({ left: 20, right: 20, top: 4, bottom: 12 })
        }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Auto).enabled(!this.saving)
      } else {
        Text(t('先在看板中添加一张卡片')).fontSize(15).fontColor($r('app.color.text_secondary')).layoutWeight(1)
      }
      if (this.boards.length && this.failure && this.failureKey === this.renderKey()) {
        Text(this.failure).fontSize(13).fontColor($r('app.color.danger')).padding({ left: 20, right: 20 })
      }
      Button(t('显示到桌面')).attributeModifier(Btn.primary).width('100%').enabled(this.ready() && !this.saving)
        .id('widget-picker-confirm').onClick(() => { this.confirm(); })
        .margin({ top: 8, bottom: 12 }).constraintSize({ maxWidth: '90%' })
    }.width('100%').height('100%')
  }
}
