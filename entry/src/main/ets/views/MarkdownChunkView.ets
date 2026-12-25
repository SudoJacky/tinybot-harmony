import { showNotice } from '../common/Toast';
import { chevronGlyph } from '../common/Chevron';
import { Diagnostics } from '../model/Diagnostics';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { t } from '../model/I18n';
import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { isMermaidBlock, linuxCodeLanguage, MarkdownBlock, MarkdownSpan, markdownSpans, markdownSpanKey } from '../model/Markdown';
import { guideLinkId } from '../model/UserGuideLinks';
import { highlightCode } from '../model/CodeHighlight';
import { codeTokenColor, Motion, Radius, Space, gradientColor } from '../common/Theme';
import { fitTableColumns, MarkdownChunkModel } from '../viewmodel/MarkdownChunkModel';
import { InkSpan, liveInline, StreamInk } from '../viewmodel/StreamInk';
import { codePreviewStart, markMatches } from '../model/ConversationNavigation';
import { TextMatchLayout } from '../common/TextMatchLayout';
import { FrameCallback, LengthMetrics } from '@kit.ArkUI';
import { ImageViewer } from './ImageViewer';
import { MathView } from './MathView';
import { MermaidView } from './MermaidView';

// Long code blocks start collapsed so one answer does not push the conversation off screen.
const CODE_PREVIEW_LINES: number = 18;
const CODE_HEADER_HEIGHT: number = 40;
const CODE_TOP_PADDING: number = 10;

class MarkdownReleaseFrame extends FrameCallback {
  private action: () => void;
  constructor(action: () => void) { super(); this.action = action; }
  onIdle(): void { this.action(); }
}

// Non-breaking padding keeps the code highlight attached to its text when a line wraps.
const NBSP: string = String.fromCharCode(0xA0);
// A fixed height keeps a streaming answer from reflowing while a remote image loads.
const IMAGE_HEIGHT: number = 220;

@Component
export struct MarkdownChunkView {
  onGuideLink?: (id: string) => void;
  @StorageProp('tinybot.appearance.style') @Watch('invalidateMeasure') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink @Watch('refresh') model: MarkdownChunkModel;
  @Prop @Watch('invalidateMeasure') fontSize: number = 16;
  @Prop @Watch('invalidateMeasure') chatSpacing: boolean = false;
  @Prop @Watch('refreshMatch') findText: string = '';
  @Prop hitAnchor: string = '';
  onCodeLayout?: (selected: boolean, collapsedTop?: number) => void;
  onLinuxCode?: (language: string, source: string) => void;
  private matchText?: TextOptions;
  @Prop @Watch('refreshMatch') hitBlock: number = -1;
  @State private hitRow: number = -1;
  @State private hitColumn: number = -1;
  @State private previewStart: number = 0;
  private horizontalScrollers: Map<number, Scroller> = new Map();
  @Prop selectable: boolean = true;
  @Prop loadRemoteImages: boolean = true;
  blockOffset: number = 0;
  @State private visible: boolean = true;
  @State private measuredHeight: number = 0;
  private measuredWidth: number = 0;
  private perfId: number = Diagnostics.nextId();
  private previousBlocks?: MarkdownBlock[];
  @Prop @Watch('clearInk') streaming: boolean = false;
  @Prop interrupted: boolean = false;
  private ink?: StreamInk;
  @State private inkTime: number = 0;
  private inkTimer: number = -1;
  private cellCache?: WeakMap<string[], MarkdownSpan[][]>;
  private inlineCache: Map<string, MarkdownSpan[]> = new Map<string, MarkdownSpan[]>();
  @State private codeTokens: MarkdownSpan[][] = [];
  @State private tableWidths: number[][] = [];
  private naturalWidths: number[][] = [];
  private highlighted: Map<number, string> = new Map<number, string>();
  @State private copied: number = -1;
  @State private expanded: number[] = [];
  @State private wrapped: number[] = [];
  @State private lineCounts: number[] = [];
  // Failed image sources are remembered per block so a broken URL shows a tap-through card.
  @State private imageFailed: number[] = [];
  @State private previewing: boolean = false;
  @State private previewSource: string = '';
  private copyTimer: number = -1;
  private disposed: boolean = false;
  private generation: number = 0;
  private visibilityRequest: number = 0;
  private imagePreviewBuilder: CustomBuilder = () => {
    if (!this.disposed && this.previewing) { this.imagePreview(); }
  };
  aboutToAppear(): void { this.generation++; this.disposed = false; Diagnostics.adjust('render.chunks', 1); this.refresh(); }
  aboutToDisappear(): void {
    this.generation++;
    this.disposed = true;
    Diagnostics.adjust('render.chunks', -1);
    clearTimeout(this.copyTimer);
    this.previousBlocks = undefined;
    this.clearInk();
  }
  private afterRender(action: () => void): void {
    const generation = this.generation;
    Promise.resolve().then(() => { if (!this.disposed && generation === this.generation) { action(); } });
  }
  private setVisibility(visible: boolean): void {
    if (this.disposed) { return; }
    const request = ++this.visibilityRequest;
    if (visible === this.visible) { return; }
    const generation = this.generation;
    const apply = (): void => {
      if (this.disposed || generation !== this.generation || request !== this.visibilityRequest) { return; }
      if (Diagnostics.recording) { Diagnostics.event('render.visibility', { visible: visible ? 1 : 0, heightVp: this.measuredHeight }, this.perfId); }
      this.visible = visible;
      if (!visible) { this.clearInk(); }
    };
    // Visibility can turn false before aboutToDisappear. Releasing text in that
    // render would ask ArkUI to build a spacer on an already-deleting component.
    if (visible) { this.afterRender(apply); }
    else { this.getUIContext().postFrameCallback(new MarkdownReleaseFrame(apply)); }
  }
  private refresh(): void {
    if (this.disposed) { return; }
    const mark = Diagnostics.begin(this.perfId);
    const blocks = this.model.blocks;
    if (blocks !== this.previousBlocks) {
      if (this.streaming && this.visible && !this.findText && this.appearance.effectStrength > 0 && this.previousBlocks) {
        const now = Date.now();
        const ink = this.ink || new StreamInk();
        if (ink.append(this.previousBlocks, blocks, now)) {
          this.ink = ink;
          this.advanceInk(now);
        } else { this.clearInk(); }
      }
      this.measuredHeight = 0;
      const failed = this.imageFailed.filter((index: number) => index < blocks.length && blocks[index].kind === 'image');
      if (failed.length !== this.imageFailed.length) { this.imageFailed = failed; }
    }
    this.inlineCache.clear();
    this.lineCounts = blocks.map((block, index) => block.kind === 'code' ? this.codeLines(block, index) : 0);
    this.previousBlocks = blocks;
    this.refreshMatch();
    this.naturalWidths = blocks.map((block, index): number[] => block.kind === 'table' ? this.columnWidths(index) : []);
    this.tableWidths = this.naturalWidths.map((widths) => fitTableColumns(widths, this.measuredWidth));
    if (Diagnostics.recording) { Diagnostics.end('render.chunkRefresh', mark, { blocks: blocks.length, visible: this.visible ? 1 : 0, blockOffset: this.blockOffset }); }
  }
  private invalidateMeasure(): void { if (!this.disposed) { this.measuredHeight = 0; } }
  private refreshMatch(): void {
    if (this.disposed) { return; }
    const block = this.model.blocks[this.hitBlock];
    const needle = this.findText.toLocaleLowerCase();
    let column = -1;
    this.hitRow = needle && block?.kind === 'table' ? block.rows.findIndex((row) => {
      column = row.findIndex((cell) => cell.toLocaleLowerCase().includes(needle));
      return column >= 0;
    }) : -1;
    this.hitColumn = column;
    this.previewStart = block?.kind === 'code' && !isMermaidBlock(block) ?
      codePreviewStart(block.text, this.findText, this.lineCounts[this.hitBlock], CODE_PREVIEW_LINES) : 0;
    this.refreshCode();
  }
  private horizontalScroller(index: number): Scroller {
    let scroller = this.horizontalScrollers.get(index);
    if (!scroller) { scroller = new Scroller(); this.horizontalScrollers.set(index, scroller); }
    return scroller;
  }
  private textOptions(key: string): TextOptions | undefined {
    if (this.hitBlock < 0 || key !== this.hitBlock.toString()) { return undefined; }
    if (!this.matchText) { this.matchText = { controller: new TextController() }; }
    return this.matchText;
  }
  private textLayout(key: string, code: boolean): TextMatchLayout | undefined {
    const options = this.textOptions(key);
    if (!options || !this.findText) { return undefined; }
    const spans = code ? this.codeTokens[this.hitBlock] : this.inlineSpans(this.proseText(key));
    return new TextMatchLayout(options, spans.map((span) => span.text).join(''), this.findText,
      code ? CODE_HEADER_HEIGHT + CODE_TOP_PADDING : 0);
  }
  private refreshCode(): void {
    if (this.disposed) { return; }
    this.highlighted.forEach((_value: string, index: number) => {
      if (index >= this.model.blocks.length) { this.highlighted.delete(index); }
    });
    this.codeTokens = this.model.blocks.map((block: MarkdownBlock, index: number): MarkdownSpan[] => {
      if (block.kind !== 'code' || isMermaidBlock(block)) { this.highlighted.delete(index); return []; }
      const text = this.codeShown(block, index); const key = block.rows[0][0] + ':' + text;
      if (this.highlighted.get(index) === key) { return this.codeTokens[index]; }
      this.highlighted.set(index, key);
      const mark = Diagnostics.begin(this.perfId); const tokens = highlightCode(text, block.rows[0][0]);
      if (Diagnostics.recording) { Diagnostics.end('markdown.highlight', mark, { chars: text.length, tokens: tokens.length, expanded: this.expanded.includes(index) ? 1 : 0 }); }
      return tokens;
    });
  }
  private proseText(key: string): string {
    const cell = key.split(':'); const block = this.model.blocks[Number(cell[0])];
    if (cell.length === 3) { return block.rows[Number(cell[1])][Number(cell[2])]; }
    if (this.findText || Number(cell[0]) !== this.model.blocks.length - 1) { return block.text; }
    if (this.streaming) { return liveInline(block.text); }
    // A stopped answer can end halfway through emphasis. Close it for display only, without
    // restarting the ink timer, altering selection anchors or hiding a standalone marker.
    if (this.interrupted) {
      const closed = liveInline(block.text);
      if (closed.length > block.text.length) { return closed; }
    }
    return block.text;
  }
  private inlineSpans(text: string): MarkdownSpan[] {
    const cached = this.inlineCache.get(text);
    if (cached) { if (Diagnostics.recording) { Diagnostics.measure('markdown.inlineCacheHit', 1, 'count'); } return cached; }
    const mark = Diagnostics.begin(this.perfId);
    const spans = markdownSpans(text).map((span: MarkdownSpan): MarkdownSpan => {
      if (span.url.startsWith('tinybot://') && (!this.onGuideLink || !guideLinkId(span.url))) {
        return { text: span.text, kind: 'text', url: '' };
      }
      return span.kind === 'code' ? { text: NBSP + span.text + NBSP, kind: span.kind, url: span.url } : span;
    });
    this.inlineCache.set(text, spans);
    if (Diagnostics.recording) { Diagnostics.end('markdown.inline', mark, { chars: text.length, spans: spans.length }); }
    return spans;
  }
  private clearInk(): void {
    if (!this.ink) { return; }
    this.ink = undefined;
    clearTimeout(this.inkTimer); this.inkTimer = -1;
    if (!this.disposed) { this.inkTime = 0; }
  }

  // One short clock per visible tail, never a timer per token or glyph.
  private advanceInk(now: number): void {
    if (!this.ink || this.disposed) { return; }
    if (!this.ink.live(now) || !this.streaming || this.appearance.effectStrength <= 0 || this.findText) {
      this.clearInk();
      return;
    }
    this.inkTime = now;
    if (this.inkTimer !== -1) { return; }
    this.inkTimer = setTimeout(() => {
      this.inkTimer = -1;
      this.advanceInk(Date.now());
    }, 32);
  }

  private parsedSpans(key: string): MarkdownSpan[] {
    if (!key.includes(':')) { return this.inlineSpans(this.proseText(key)); }
    // Completed rows are immutable. A changed or discarded row takes its cache with it.
    const parts = key.split(':');
    const row = this.model.blocks[Number(parts[0])].rows[Number(parts[1])];
    const column = Number(parts[2]);
    if (!this.cellCache) { this.cellCache = new WeakMap(); }
    let cells = this.cellCache.get(row);
    if (!cells) { cells = []; this.cellCache.set(row, cells); }
    if (!cells[column]) { cells[column] = this.inlineSpans(row[column]); }
    return cells[column];
  }

  private proseSpans(key: string): InkSpan[] {
    const spans = this.parsedSpans(key);
    if (this.findText) { return markMatches(spans, this.findText); }
    return this.ink ? this.ink.spans(key, this.proseText(key), spans) : spans;
  }

  private proseColor(span: InkSpan, color: ResourceColor): ResourceColor {
    if (span.kind === 'link') { return this.appearance.accent; }
    // Only new spans subscribe to ticks. Do not re-parse or rebuild the paragraph to fade them.
    if (span.arrived === undefined || !this.inkTime) { return color; }
    const alpha = StreamInk.opacity(this.inkTime - span.arrived, this.appearance.effectStrength);
    return alpha < 1 ? gradientColor(color, alpha) : color;
  }

  private proseHasMath(key: string): boolean {
    return this.parsedSpans(key).some((span: MarkdownSpan) => span.kind === 'math');
  }
  private async open(url: string): Promise<void> {
    if (url.startsWith('tinybot://')) {
      const id = guideLinkId(url);
      if (id && this.onGuideLink) { this.onGuideLink(id); }
      return;
    }
    if (!/^https?:\/\//.test(url)) { return; }
    try { await (this.getUIContext().getHostContext() as common.UIAbilityContext).startAbility({ action: 'ohos.want.action.viewData', uri: url }); }
    catch (_) { showNotice(this.getUIContext(), { systemMaterial: this.appearance.surface, message: t("无法打开链接，可复制后在浏览器中打开。") }); }
  }
  private async copy(text: string, index: number): Promise<void> {
    try {
      await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text));
      if (this.disposed) { return; }
      this.copied = index; clearTimeout(this.copyTimer);
      this.copyTimer = setTimeout(() => { if (!this.disposed) { this.copied = -1; } this.copyTimer = -1; }, 1600);
    } catch (_) {
      if (!this.disposed) { showNotice(this.getUIContext(), { systemMaterial: this.appearance.surface, message: t("复制失败，请长按文本复制。") }); }
    }
  }
  private codeLines(block: MarkdownBlock, index: number): number {
    const previous = this.previousBlocks?.[index];
    const append = previous?.kind === 'code' && block.text.startsWith(previous.text);
    let lines = append ? this.lineCounts[index] : 1;
    const start = append ? previous.text.length : 0;
    for (let offset = block.text.indexOf('\n', start); offset >= 0; offset = block.text.indexOf('\n', offset + 1)) { lines++; }
    return lines;
  }
  private codeShown(block: MarkdownBlock, index: number): string {
    if (this.expanded.includes(index)) { return block.text; }
    const first = this.hitBlock === index ? this.previewStart : 0;
    let start = 0;
    for (let line = 0; line < first; line++) { start = block.text.indexOf('\n', start) + 1; }
    let end = start - 1;
    for (let line = 0; line < CODE_PREVIEW_LINES; line++) {
      end = block.text.indexOf('\n', end + 1);
      if (end < 0) { return block.text.slice(start); }
    }
    return block.text.slice(start, end);
  }
  private columnWidths(index: number): number[] {
    const mark = Diagnostics.begin(this.perfId);
    const widths = this.model.columnWidths(index);
    if (Diagnostics.recording) {
      Diagnostics.end('markdown.tableWidths', mark, { rows: this.model.blocks[index].rows.length, columns: widths.length });
    }
    return widths;
  }
  private headingSize(level: number): number {
    const increment = level <= 1 ? 5 : level === 2 ? 3 : 1;
    return this.fontSize + increment + (this.chatSpacing && level <= 2 ? 2 : 0);
  }
  // Image blocks keep [alt, url] in rows; read it from the model because keyed builders keep their arguments.
  private imageAlt(index: number): string {
    const rows = this.model.blocks[index].rows;
    return rows.length > 0 && rows[0].length > 0 ? rows[0][0] : '';
  }
  private imageUrl(index: number): string {
    const rows = this.model.blocks[index].rows;
    return rows.length > 0 && rows[0].length > 1 ? rows[0][1] : '';
  }

  // Keyed builders retain their original arguments; read changing text from the model.
  @Builder
  prose(size: number, bold: boolean, color: ResourceColor, key: string) {
    if (this.proseHasMath(key)) {
      MathView({ onOpenLink: (url: string) => this.open(url), content: this.proseText(key), inlineSpans: (source: string) => this.inlineSpans(source),
        fontSize: size, bold: bold, color: color, selectable: this.selectable })
    } else {
    Text(undefined, this.textOptions(key)) {
      ForEach(this.proseSpans(key), (span: InkSpan) => {
        if (span.kind === 'code') {
          Span(span.text).fontFamily('monospace').fontSize(size - 2)
            .fontColor(this.appearance.onAccentContainer)
            .textBackgroundStyle({ color: span.marked ? this.appearance.accentGlow : $r('app.color.surface_variant'), radius: 4 })
        } else {
          Span(span.text).fontWeight(bold || span.kind === 'bold' ? FontWeight.Bold : FontWeight.Normal)
            .fontStyle(span.kind === 'italic' ? FontStyle.Italic : FontStyle.Normal)
            .fontColor(this.proseColor(span, color))
            .textBackgroundStyle({ color: span.marked ? this.appearance.accentGlow : Color.Transparent, radius: 4 })
            .decoration({ type: span.kind === 'link' ? TextDecorationType.Underline :
              span.kind === 'strike' ? TextDecorationType.LineThrough : TextDecorationType.None, color: span.kind === 'link' ? this.appearance.accent : color })
            .onClick(() => { if (span.url) { this.open(span.url); } })
        }
      }, (span: InkSpan, index: number) => (span.arrived ?? '') + ':' + markdownSpanKey(span, index))
    }.fontFamily(this.appearance.fontFamily).fontSize(size).lineHeight(Math.round(size * 1.62)).fontColor(color).copyOption(this.selectable ? CopyOptions.LocalDevice : CopyOptions.None).width('100%')
      .id(this.hitBlock >= 0 && key === this.hitBlock.toString() ? this.hitAnchor : undefined)
      .customProperty('conversation-text', this.textLayout(key, false))
    }
  }

  @Builder
  codeHeader(index: number) {
      Row({ space: Space.xs }) {
        Text(this.model.blocks[index].rows[0][0] || 'code').fontSize(12).fontFamily('monospace').layoutWeight(1).maxLines(1)
          .fontColor($r('app.color.text_secondary'))
        if (index === this.hitBlock && this.previewStart > 0 && !this.expanded.includes(index)) {
          Text((this.previewStart + 1) + '–' + (this.previewStart + CODE_PREVIEW_LINES))
            .fontSize(12).fontWeight(FontWeight.Medium).fontColor(this.appearance.accent).maxLines(1)
            .accessibilityText(t('第 {0} 至 {1} 行', [this.previewStart + 1, this.previewStart + CODE_PREVIEW_LINES]))
        }
        if (this.onLinuxCode && linuxCodeLanguage(this.model.blocks[index])) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.code_square')).fontSize(19).fontColor([this.appearance.accent])
          }.id('linux-edit-code-' + (this.blockOffset + index)).width(40).height(40).padding(0).backgroundColor(Color.Transparent)
            .responseRegion({ x: -2, y: -2, width: 44, height: 44 })
            .accessibilityText(t('在 Linux 中编辑')).bindTips(t('在 Linux 中编辑'), { appearingTime: 450 })
            .hoverEffect(HoverEffect.Highlight)
            .clickEffect(this.appearance.effectStrength > 0 ? Motion.pressSmall : null)
            .onClick(() => {
              const block = this.model.blocks[index];
              const language = linuxCodeLanguage(block);
              if (language) { this.onLinuxCode?.(language, block.text); }
            })
        }
        if (!isMermaidBlock(this.model.blocks[index])) {
          Button({ type: ButtonType.Capsule }) {
            Row({ space: 4 }) {
              Shape() {
                Path().commands('M2 3 H16 M2 8 H13 A3 3 0 0 1 13 14 H8 M10.5 11.5 L8 14 L10.5 16.5 M2 14 H4')
                  .strokeWidth('1.35px').strokeLineCap(LineCapStyle.Round).strokeLineJoin(LineJoinStyle.Round).fill(Color.Transparent)
                  .stroke(this.wrapped.includes(index) ? this.appearance.accent : $r('app.color.text_secondary'))
              }.viewPort({ x: 0, y: 0, width: '18px', height: '18px' }).width(18).height(18).accessibilityLevel('no')
              Text(t('换行')).fontFamily(this.appearance.fontFamily).fontSize(12)
                .fontColor(this.wrapped.includes(index) ? this.appearance.accent : $r('app.color.text_secondary'))
            }
          }.height(32).padding({ left: 10, right: 10 })
            .backgroundColor(this.wrapped.includes(index) ? this.appearance.accentTint : Color.Transparent)
            .animation(this.appearance.effectStrength > 0 ? { duration: Motion.fast, curve: Motion.standard } : null)
            .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
            .accessibilityText(this.wrapped.includes(index) ? t('取消代码换行') : t('自动换行代码'))
            .onClick(() => {
              this.wrapped = this.wrapped.includes(index) ? this.wrapped.filter((item) => item !== index) : this.wrapped.concat([index]);
              this.invalidateMeasure();
              if (index === this.hitBlock) { this.onCodeLayout?.(true); }
            })
        }
        Row({ space: 4 }) {
          SymbolGlyph(this.copied === index ? $r('sys.symbol.checkmark') : $r('sys.symbol.rectangle_on_rectangle')).fontSize(18)
            .fontColor([this.copied === index ? this.appearance.accent : $r('app.color.text_secondary')])
          Text(this.copied === index ? t("已复制") : t("复制")).fontFamily(this.appearance.fontFamily).fontSize(12)
            .fontColor(this.copied === index ? this.appearance.accent : $r('app.color.text_secondary'))
        }.height(32).padding({ left: 10, right: 10 }).borderRadius(16)
        .stateStyles({ pressed: { .backgroundColor($r('app.color.divider')) }, normal: { .backgroundColor(Color.Transparent) } })
        .accessibilityText(t("复制代码")).onClick(() => this.copy(this.model.blocks[index].text, index))
      }.width('100%').padding({ left: Space.md, right: 4 }).height(CODE_HEADER_HEIGHT)
      Divider().strokeWidth(0.5).color($r('app.color.divider'))
  }

  @Builder
  mermaidBlock(index: number) {
    Column() {
      this.codeHeader(index)
      MermaidView({ content: this.model.blocks[index].text, selectable: this.selectable })
    }.borderRadius(Radius.md).clip(true).backgroundColor($r('app.color.surface_variant')).width('100%')
  }

  @Builder
  codeText(index: number) {
    Text(undefined, this.textOptions(index.toString())) {
      ForEach(this.findText ? markMatches(this.codeTokens[index], this.findText) : this.codeTokens[index], (span: MarkdownSpan) => {
        Span(span.text).fontColor(codeTokenColor(span.kind))
          .textBackgroundStyle({ color: span.marked ? this.appearance.accentGlow : Color.Transparent, radius: 3 })
      }, markdownSpanKey)
    }.fontSize(13).lineHeight(20).fontFamily('monospace').wordBreak(WordBreak.BREAK_ALL)
      .copyOption(this.selectable ? CopyOptions.LocalDevice : CopyOptions.None).fontColor($r('app.color.text_primary'))
      .padding({ left: Space.md, right: Space.md, top: CODE_TOP_PADDING, bottom: 12 })
  }

  private codeAnchor(index: number): string {
    return this.hitBlock === index ? this.hitAnchor : 'code-block-' + this.getUniqueId() + '-' + index;
  }

  private toggleCode(index: number): void {
    const closing = this.expanded.includes(index);
    const top = closing && this.onCodeLayout ?
      this.getUIContext().getFrameNodeById(this.codeAnchor(index))?.getPositionToWindow().y : undefined;
    this.expanded = closing ? this.expanded.filter((item) => item !== index) : this.expanded.concat([index]);
    this.refreshCode();
    this.onCodeLayout?.(index === this.hitBlock, top);
  }

  @Builder
  codeBlock(index: number) {
    Column() {
      this.codeHeader(index)
      if (this.wrapped.includes(index)) {
        Row() { this.codeText(index) }.width('100%')
      } else {
        Scroll(this.horizontalScroller(index)) { this.codeText(index) }.scrollable(ScrollDirection.Horizontal)
          .id(this.hitBlock === index ? this.hitAnchor + '-viewport' : undefined)
          .customProperty('conversation-scroll', this.horizontalScroller(index))
          .scrollBar(BarState.Off).width('100%').align(Alignment.Start)
          .fadingEdge(true, { fadingEdgeLength: LengthMetrics.vp(18) })
      }
      if (this.lineCounts[index] > CODE_PREVIEW_LINES) {
        Button({ type: ButtonType.Normal }) {
          Row({ space: 4 }) {
            Text(this.expanded.includes(index) ? t("收起") : t("展开全部 {0} 行", [this.lineCounts[index]]))
              .fontFamily(this.appearance.fontFamily).fontSize(13).fontColor(this.appearance.accent)
            chevronGlyph({ pointing: 'down', tint: this.appearance.accent, angle: this.expanded.includes(index) ? 180 : 0,
              animation: this.appearance.effectStrength > 0 ? { duration: Motion.fast, curve: Motion.standard } : null })
          }
        }.width('100%').height(40).backgroundColor(Color.Transparent)
        .border({ width: { top: 0.5 }, color: $r('app.color.divider') })
        .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
        .onClick(() => this.toggleCode(index))
      }
    }.borderRadius(Radius.md).clip(true).backgroundColor($r('app.color.surface_variant')).width('100%')
    .border({ width: 0.5, color: $r('app.color.divider') }).margin({ top: 2, bottom: 2 })
    .id(this.codeAnchor(index))
    .customProperty('conversation-text', this.textLayout(index.toString(), true))
  }

  @Builder
  table(blockIndex: number) {
    Scroll(this.horizontalScroller(blockIndex)) {
      Column() {
        ForEach(this.model.blocks[blockIndex].rows, (row: string[], index: number) => {
          Row() {
            ForEach(row, (_cell: string, column: number) => {
              Column() { this.prose(14, index === 0, $r('app.color.text_primary'), `${blockIndex}:${index}:${column}`) }
                .id(this.hitBlock === blockIndex && this.hitRow === index && this.hitColumn === column ? this.hitAnchor : undefined)
                .width(this.tableWidths[blockIndex][column] || 88).padding({ left: 8, right: 8, top: 9, bottom: 9 })
            }, (_cell: string, column: number) => column.toString())
          }.alignItems(VerticalAlign.Top)
          .backgroundColor(index === 0 ? gradientColor(this.appearance.accent, 0.09) : $r('app.color.surface'))
          .border({ width: { top: index > 0 ? 0.5 : 0 }, color: $r('app.color.divider') })
        }, (row: string[], index: number) => index + ':' + row.length)
      }.borderRadius(Radius.sm).clip(true).border({ width: 0.5, color: $r('app.color.divider') })
    }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).width('100%').align(Alignment.Start)
    .id(this.hitBlock === blockIndex ? this.hitAnchor + '-viewport' : undefined)
    .customProperty('conversation-scroll', this.horizontalScroller(blockIndex))
    .edgeEffect(EdgeEffect.Spring).fadingEdge(true, { fadingEdgeLength: LengthMetrics.vp(18) })
  }

  @Builder
  imagePreview() {
    ImageViewer({ source: this.previewSource, onClose: () => { this.previewing = false; } })
  }

  // A standalone image line becomes its own block. Parsing only accepts HTTPS, so a reply cannot
  // point the app at cleartext or local sources; a broken URL falls back to a tap-through card.
  @Builder
  image(index: number) {
    if (!this.loadRemoteImages) {
      Row({ space: Space.sm }) {
        SymbolGlyph($r('sys.symbol.picture')).fontSize(17).fontColor([$r('app.color.text_secondary')])
        Text(this.imageAlt(index) || this.imageUrl(index)).fontSize(13).fontFamily(this.appearance.fontFamily)
          .fontColor($r('app.color.text_secondary')).copyOption(CopyOptions.LocalDevice).layoutWeight(1)
      }.width('100%').padding(Space.md).backgroundColor($r('app.color.surface_variant')).borderRadius(Radius.md)
    } else if (this.imageFailed.includes(index)) {
      Row({ space: Space.sm }) {
        SymbolGlyph($r('sys.symbol.picture')).fontSize(18).fontColor([$r('app.color.text_secondary')])
        Column({ space: 1 }) {
          Text(this.imageAlt(index) || t('图片')).fontFamily(this.appearance.fontFamily).fontSize(13).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor($r('app.color.text_primary'))
          Text(t('图片加载失败，轻点用浏览器打开')).fontFamily(this.appearance.fontFamily).fontSize(11)
            .fontColor($r('app.color.text_secondary'))
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      }.width('100%').padding({ left: Space.md, right: Space.md, top: 10, bottom: 10 })
      .borderRadius(Radius.md).backgroundColor($r('app.color.surface_variant'))
      .border({ width: 0.5, color: $r('app.color.divider') })
      .accessibilityText(this.imageAlt(index) || t('图片'))
      .onClick(() => this.open(this.imageUrl(index)))
    } else {
      Image(this.imageUrl(index))
        .width('100%').height(IMAGE_HEIGHT).objectFit(ImageFit.Contain)
        .borderRadius(Radius.md).backgroundColor($r('app.color.surface_variant'))
        .accessibilityText(this.imageAlt(index) || t('图片'))
        .onError(() => this.afterRender(() => {
          if (this.disposed || this.imageFailed.includes(index)) { return; }
          this.imageFailed = this.imageFailed.concat([index]); this.invalidateMeasure();
        }))
        .onClick(() => { this.previewSource = this.imageUrl(index); this.previewing = true; })
    }
  }

  build() {
    Column() {
      if (this.visible || this.measuredHeight === 0 || this.hitBlock >= 0) {
        Column({ space: this.chatSpacing ? Space.lg : 10 }) {
          ForEach(this.model.blocks, (_block: MarkdownBlock, index: number) => {
            if (isMermaidBlock(this.model.blocks[index])) {
              this.mermaidBlock(index)
            } else if (this.model.blocks[index].kind === 'code') {
              this.codeBlock(index)
            } else if (this.model.blocks[index].kind === 'math') {
              MathView({ content: this.model.blocks[index].text, display: true, fontSize: this.fontSize, selectable: this.selectable })
                .margin({ top: this.chatSpacing ? 6 : 0, bottom: this.chatSpacing ? 6 : 0 })
            } else if (this.model.blocks[index].kind === 'math-pending') {
              Text(this.model.blocks[index].text).fontSize(this.fontSize).fontColor($r('app.color.text_primary'))
                .copyOption(this.selectable ? CopyOptions.LocalDevice : CopyOptions.None)
            } else if (this.model.blocks[index].kind === 'table') {
              this.table(index)
            } else if (this.model.blocks[index].kind === 'image') {
              this.image(index)
            } else if (this.model.blocks[index].kind === 'rule') {
              Divider().strokeWidth(0.5).color($r('app.color.divider')).margin({ top: 4, bottom: 4 })
            } else if (this.model.blocks[index].kind === 'quote') {
              Column() { this.prose(this.fontSize - 1, false, $r('app.color.text_secondary'), `${index}`) }
                .width('100%').padding({ left: Space.md, right: Space.md, top: 9, bottom: 9 })
                .border({ width: { left: 3 }, color: this.appearance.accentOutline })
                .borderRadius({ topLeft: 2, bottomLeft: 2, topRight: Radius.sm, bottomRight: Radius.sm })
                .backgroundColor(gradientColor(this.appearance.accent, 0.045))
            } else if (this.model.blocks[index].kind === 'list') {
              Row() {
                Text(this.model.blocks[index].rows[0][0]).fontFamily(this.appearance.fontFamily).fontSize(this.model.blocks[index].rows[0][0] === '•' ? this.fontSize + 2 : this.fontSize)
                  .lineHeight(Math.round(this.fontSize * 1.62)).constraintSize({ minWidth: 22 })
                  .fontColor(this.model.blocks[index].rows[0][0] === '☑' ? this.appearance.accent : $r('app.color.text_secondary'))
                Column() { this.prose(this.fontSize, false, $r('app.color.text_primary'), `${index}`) }.layoutWeight(1)
              }.width('100%').alignItems(VerticalAlign.Top).padding({ left: this.model.blocks[index].level * 18 }).margin({ top: -4 })
            } else if (this.model.blocks[index].kind === 'heading') {
              Column() { this.prose(this.headingSize(this.model.blocks[index].level), true, $r('app.color.text_primary'), `${index}`) }
                .margin({ top: this.blockOffset + index === 0 ? 0 : this.chatSpacing && this.model.blocks[index].level <= 2 ? Space.md : 6 })
            } else {
              this.prose(this.fontSize, false, $r('app.color.text_primary'), `${index}`)
            }
          }, (_block: MarkdownBlock, index: number) => `${index}`)
        }.width('100%').alignItems(HorizontalAlign.Start)
        .onAreaChange((previous: Area, area: Area) => {
          const height = Number(area.height);
          if (!Diagnostics.recording && previous.height === area.height && this.measuredHeight === height) { return; }
          this.afterRender(() => {
            if (this.measuredHeight !== height) { this.measuredHeight = height; }
            if (Diagnostics.recording) {
              Diagnostics.measure('layout.chunkCallback', 1, 'count');
              if (previous.height !== area.height || previous.width !== area.width) {
                Diagnostics.event('layout.chunk', { heightVp: this.measuredHeight, widthVp: Number(area.width), offset: this.blockOffset }, this.perfId);
              }
            }
          });
        })
      } else {
        // Preserve the exact measured extent while releasing offscreen Text/Span nodes.
        Blank().width('100%').height(this.measuredHeight)
      }
    }.width('100%').alignItems(HorizontalAlign.Start)
    .bindContentCover($$this.previewing, this.imagePreviewBuilder, { modalTransition: ModalTransition.ALPHA })
    .onAreaChange((previous: Area, area: Area) => {
      const width = Number(area.width);
      if (previous.width === area.width && width === this.measuredWidth) { return; }
      this.afterRender(() => {
        if (width !== this.measuredWidth) {
          if (this.measuredWidth > 0) { this.invalidateMeasure(); }
          if (this.naturalWidths.some((widths) => widths.length > 0)) {
            this.tableWidths = this.naturalWidths.map((widths) => fitTableColumns(widths, width));
          }
        }
        this.measuredWidth = width;
      });
    })
    .onVisibleAreaChange([0], (visible: boolean) => this.setVisibility(visible))
  }
}
