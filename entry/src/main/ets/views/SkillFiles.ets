import { showNotice } from '../common/Toast';
import { PageEnterFrame } from '../common/AnimatedPage';
import { text as graphicsText } from '@kit.ArkGraphics2D';
import { skillFileCount, skillCharacters, skillFileKind, skillFileTypeLabel, skillPageStarts, skillReadPage, SkillTextSearch } from '../model/SkillReading';
import { highlightCode } from '../model/CodeHighlight';
import { MarkdownSpan, markdownSpanKey } from '../model/Markdown';
import { MarkdownView } from './MarkdownView';
import { skillResultText } from './SkillResultText';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { picker } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { chevronGlyph } from '../common/Chevron';
import { AdaptiveUi } from '../model/AdaptiveUi';
import { PageStyles } from '../common/PageStyles';
import { Btn, Font, Radius, Space, codeTokenColor } from '../common/Theme';
import { noticeBanner, Segmented, emptyState, iconBadge } from '../common/Widgets';
import { t } from '../model/I18n';
import { USER_GUIDE_PAGES } from '../model/BuiltinSkillCatalog';
import { builtinSkillInfo } from '../model/SkillReferences';
import { HubIdentity, SkillData, SkillFile } from '../model/Skills';
import { HubFile, HubPreview, hubBinary, hubFileProblem, hubSize } from '../model/SkillHub';
import { Cancellation } from '../services/Cancellation';
import { writeBytes } from '../services/FileBytes';
import { HubContent } from '../services/SkillHub';
import { ChatViewModel } from '../viewmodel/ChatViewModel';

export interface SkillFilePage {
  file: HubFile;
  item?: HubIdentity;
  content?: string;
  local?: SkillFile;
  archive?: string;
  resource?: string;
}
export interface SkillFileList { name: string; entries: SkillFilePage[]; }

export function localSkillFile(file: SkillFile, archive?: string): SkillFilePage {
  return { file: { path: file.path, size: file.asset?.size ?? -1, sha256: file.asset?.sha256 || '' },
    local: file, archive: archive, content: file.asset ? undefined : file.content };
}

export function installedFiles(skill: SkillData): SkillFileList {
  const entries = [localSkillFile({ path: 'SKILL.md', content: skill.document })];
  for (const ref of skill.files) { entries.push(localSkillFile(ref, skill.source?.archive)); }
  const builtIn = builtinSkillInfo(skill);
  if (builtIn?.userGuide) {
    for (const page of USER_GUIDE_PAGES) { entries.push(localSkillFile(page)); }
  }
  for (const path of builtIn?.resources || []) {
    entries.push({ file: { path: path, size: -1, sha256: '' }, resource: 'skills/' + skill.name + '/' + path });
  }
  return { name: skill.name, entries: entries };
}

export function marketFiles(preview: HubPreview): SkillFileList {
  const entries = preview.files.map((file: HubFile): SkillFilePage => ({
    item: preview.entry, file: file, content: file.path === 'SKILL.md' && preview.document ? preview.document : undefined
  }));
  return { name: preview.name || preview.entry.slug, entries: entries };
}

function fileIcon(path: string): Resource {
  if (/\.(png|jpe?g|gif|webp|bmp|ico|avif|heic)$/i.test(path)) { return $r('sys.symbol.paintpalette'); }
  if (hubBinary(path)) { return $r('sys.symbol.archivebox'); }
  if (/\.(py|sh|[cm]?js|tsx?|jsx|css|html|json|ya?ml)$/i.test(path)) { return $r('sys.symbol.code_square'); }
  return $r('sys.symbol.doc_text');
}

function fileSize(page: SkillFilePage): string {
  if (page.file.size >= 0) { return hubSize(page.file.size); }
  return hubSize(page.content ? new util.TextEncoder().encodeInto(page.content).byteLength : 0);
}

interface SkillFileIconOptions { appearance: AppearanceStyle; path: string; }

@Builder
export function skillFileIcon($$: SkillFileIconOptions) {
  if ($$.path === 'SKILL.md') {
    iconBadge({ appearance: $$.appearance, icon: $r('sys.symbol.wand_and_stars'), diameter: 34 })
  } else if (skillFileKind($$.path) === 'code') {
    iconBadge({ appearance: $$.appearance, icon: $r('sys.symbol.code_square'), diameter: 34,
      tint: $r('app.color.model_image_ink'), fill: $r('app.color.model_image_fill') })
  } else if (skillFileKind($$.path) === 'documents') {
    iconBadge({ appearance: $$.appearance, icon: $r('sys.symbol.doc_text'), diameter: 34,
      tint: $r('app.color.model_text_ink'), fill: $r('app.color.model_text_fill') })
  } else if (skillFileKind($$.path) === 'images') {
    iconBadge({ appearance: $$.appearance, icon: $r('sys.symbol.picture'), diameter: 34,
      tint: $r('app.color.warning'), fill: $r('app.color.warning_container') })
  } else {
    iconBadge({ appearance: $$.appearance, icon: fileIcon($$.path), diameter: 34, tint: $r('app.color.text_secondary'),
      fill: $r('app.color.surface_variant') })
  }
}

interface SkillFileLabelOptions { appearance: AppearanceStyle; path: string; query: string; }

@Builder
export function skillFileLabel($$: SkillFileLabelOptions) {
  Column({ space: 2 }) {
    skillResultText({ appearance: $$.appearance, content: $$.path.split('/').pop()!, query: $$.query, fileName: true })
    if ($$.path.includes('/')) {
      skillResultText({ appearance: $$.appearance, content: $$.path.slice(0, $$.path.lastIndexOf('/')), query: $$.query, compact: true })
    }
  }.width('100%').alignItems(HorizontalAlign.Start)
}

interface SkillFileRowOptions {
  appearance: AppearanceStyle;
  page: SkillFilePage;
  index: number;
  instruction?: boolean;
  split?: boolean;
  selected?: boolean;
  disabled?: boolean;
  query?: string;
  onFile: (page: SkillFilePage) => void;
}

@Builder
export function skillFileRow($$: SkillFileRowOptions) {
  Row({ space: Space.md }) {
    skillFileIcon({ appearance: $$.appearance, path: $$.page.file.path })
    Column({ space: 3 }) {
      if ($$.instruction) {
        Text(t('查看指令')).fontFamily($$.appearance.fontFamily).fontSize(Font.small).fontColor($r('app.color.text_primary'))
        Text($$.page.file.path).fontSize(Font.caption).fontFamily('monospace').fontColor($r('app.color.text_secondary'))
      } else {
        skillFileLabel({ appearance: $$.appearance, path: $$.page.file.path, query: $$.query ?? '' })
      }
      if (hubFileProblem($$.page.file)) {
        Text(hubFileProblem($$.page.file)).fontFamily($$.appearance.fontFamily)
          .fontSize(Font.caption).fontColor($r('app.color.danger'))
      }
    }.layoutWeight(1).alignItems(HorizontalAlign.Start)
    if (!$$.page.resource) {
      Text(fileSize($$.page)).fontSize(Font.caption).fontColor($r('app.color.text_tertiary'))
    }
    if (!$$.split && !hubFileProblem($$.page.file)) { chevronGlyph({ pointing: 'right', subtle: true }) }
  }.width('100%').constraintSize({ minHeight: 52 }).padding({ left: Space.lg, right: Space.md, top: 10, bottom: 10 })
    .id('hub-file-' + $$.index).enabled(!$$.disabled && !hubFileProblem($$.page.file)).accessibilityGroup(true)
    .accessibilitySelected(!!$$.selected).hoverEffect(HoverEffect.Highlight).onClick(() => $$.onFile($$.page))
}

@Component
export struct SkillFilesPanel {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink app: ChatViewModel;
  @Prop list: SkillFileList;
  @State private split: boolean = false;
  @State private current?: SkillFilePage = undefined;
  @Link @Watch('readerChanged') single: boolean;
  private readingFile: boolean = false;
  @State private query: string = '';
  @State private limit: number = 40;
  @State private type: string = '';
  @State private kinds: string[] = [];
  @State private pages: SkillFilePage[] = [];
  private scroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.pages = this.list.entries;
    this.kinds = Array.from(new Set(this.list.entries.map((item) => skillFileKind(item.file.path))));
  }

  private readerChanged(): void {
    if (!this.split && !this.single) { this.current = undefined; }
  }

  private select(page: SkillFilePage): void {
    this.getUIContext().getFocusController().clearFocus();
    this.current = page;
    this.readingFile = true;
    this.single = !this.split;
  }

  private resize(width: number): void {
    if (width <= 0 || this.split === (width >= 740)) { return; }
    this.split = width >= 740;
    if (!this.split) {
      // Preserve the active side on fold. A default preview is not a file selection.
      this.single = this.readingFile && !!this.current;
      return;
    }
    this.readingFile = this.single;
    this.single = false;
    if (!this.current) {
      // Only select an already available document. Fetch other files on an explicit tap.
      this.current = this.list.entries.find((page) => page.file.path === 'SKILL.md' && page.content !== undefined);
    }
  }

  private matches(): SkillFilePage[] {
    const key = this.query.trim().toLowerCase();
    if (!key && !this.type) { return this.list.entries; }
    const terms = key.split(/\s+/);
    return this.list.entries.filter((item) => {
      if (this.type && skillFileKind(item.file.path) !== this.type) { return false; }
      const path = item.file.path.toLowerCase();
      return terms.every((term) => path.includes(term));
    });
  }

  private filter(query: string, kind: string): void {
    this.readingFile = false;
    this.query = query; this.type = kind; this.limit = 40;
    this.pages = this.matches();
    this.scroller.scrollToIndex(0);
  }

  @Builder
  types() {
    Menu() {
      ForEach([''].concat(this.kinds), (kind: string) => {
        MenuItem({ content: skillFileTypeLabel(kind) }).id('file-type-' + (kind || 'all'))
          .selected(this.type === kind).selectIcon(true).onClick(() => this.filter(this.query, kind))
      }, (kind: string) => kind)
    }
  }

  @Builder
  fileList() {
    Row({ space: Space.sm }) {
      Text(this.list.name).fontFamily(this.appearance.fontFamily).fontSize(13).fontColor($r('app.color.text_secondary'))
        .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(skillFileCount(this.pages.length)).fontSize(13).fontColor($r('app.color.text_secondary'))
    }.width('100%').constraintSize({ minHeight: this.split ? 36 : 18 }).padding({ left: 4, right: 4 })
    if (this.pages.length) {
      List({ scroller: this.scroller }) {
        ForEach(this.pages.slice(0, this.limit), (page: SkillFilePage, index: number) => {
          ListItem() {
            skillFileRow({ appearance: this.appearance, page: page, index: index, split: this.split, query: this.query,
              selected: this.split && this.current?.file.path === page.file.path,
              onFile: (selected) => this.select(selected) })
          }.backgroundColor(this.split && this.current?.file.path === page.file.path ?
            this.appearance.accentContainer : $r('app.color.surface'))
            .borderRadius({ topLeft: index === 0 ? Radius.lg : 0, topRight: index === 0 ? Radius.lg : 0,
              bottomLeft: index === this.pages.length - 1 ? Radius.lg : 0, bottomRight: index === this.pages.length - 1 ? Radius.lg : 0 })
        }, (page: SkillFilePage, index: number) => index + '/' + this.pages.length + '/' + page.file.path)
      }.width('100%').layoutWeight(1).borderRadius(Radius.lg).clip(true)
        .divider({ strokeWidth: 0.5, color: $r('app.color.divider'), startMargin: 60 })
        .onScrollStart(() => this.getUIContext().getFocusController().clearFocus())
        .onReachEnd(() => { if (this.limit < this.pages.length) { this.limit += 40; } })
    } else {
      Column() {
        emptyState({ appearance: this.appearance, icon: $r('sys.symbol.magnifyingglass'), title: t('没有匹配的文件'), compact: true,
          actionLabel: t('清除筛选'), onAction: () => this.filter('', '') })
      }.layoutWeight(1).width('100%').justifyContent(FlexAlign.Center)
    }
  }

  @Builder
  directory() {
    Column({ space: Space.md }) {
      Row({ space: Space.sm }) {
        Search({ value: this.query, placeholder: t('搜索文件') }).id('skill-file-search')
          .accessibilityText(t('搜索文件名或路径')).margin(0)
          .textFont({ family: this.appearance.fontFamily, size: 15 }).placeholderFont({ family: this.appearance.fontFamily, size: 15 })
          .height(44).borderRadius(Radius.md).backgroundColor($r('app.color.surface')).fontColor($r('app.color.text_primary'))
          .placeholderColor($r('app.color.text_tertiary')).onSubmit(() => this.getUIContext().getFocusController().clearFocus())
          .onChange((value) => this.filter(value, this.type)).layoutWeight(1)
        if (this.kinds.length > 1) {
          Button({ type: ButtonType.Normal }) {
            Row({ space: 6 }) {
              Text(skillFileTypeLabel(this.type)).fontFamily(this.appearance.fontFamily).fontSize(14)
                .fontColor(this.type ? this.appearance.onAccentContainer : $r('app.color.text_primary'))
              SymbolGlyph($r('sys.symbol.chevron_down')).fontSize(11)
                .fontColor([this.type ? this.appearance.onAccentContainer : $r('app.color.text_secondary')])
            }
          }.id('skill-file-type').height(44).borderRadius(Radius.md).padding({ left: 12, right: 12 })
            .backgroundColor(this.type ? this.appearance.accentContainer : $r('app.color.surface'))
            .bindMenu(this.types, { systemMaterial: this.appearance.menu, mask: false })
        }
      }.width('100%').height(44)
      this.fileList()
    }.width(this.split ? '40%' : '100%').height('100%')
      .constraintSize({ maxWidth: this.split ? 400 : AdaptiveUi.readingWidth })
      .padding({ left: Space.page, right: this.split ? 0 : Space.page, top: this.split ? 6 : Space.sm, bottom: Space.lg })
      .visibility(this.single ? Visibility.None : Visibility.Visible)
      .onTouch(() => { this.readingFile = false; })
  }

  build() {
    Row() {
      this.directory()
      if (this.split || this.current) {
        Column() {
          if (this.current) {
            // Give each reader its own request, search state, scroll position and image lifetime.
            ForEach([this.current], (page: SkillFilePage) => {
              SkillMarketFile({ app: this.app, page: page })
            }, (page: SkillFilePage) => page.file.path)
          } else {
            emptyState({ appearance: this.appearance, icon: $r('sys.symbol.folder'), title: t('选择文件'), compact: true })
          }
        }.height('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
          .visibility(this.split || this.single ? Visibility.Visible : Visibility.None)
          .onTouch(() => { this.readingFile = true; })
      }
    }.width('100%').height('100%').constraintSize({ maxWidth: 400 + AdaptiveUi.readingWidth }).justifyContent(FlexAlign.Center)
      .onAreaChange((_old, area) => { this.resize(Number(area.width)); })
  }
}

@Component
export struct SkillMarketFile {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink app: ChatViewModel;
  @Prop page: SkillFilePage;
  @State private ready: boolean = false;
  @State private pageIndex: number = 0;
  @State private picture?: image.PixelMap = undefined;
  @State private error: string = '';
  @State private actionError: string = '';
  @State private saving: boolean = false;
  private data?: HubContent;
  private signal: Cancellation = new Cancellation();
  private scroller: Scroller = new Scroller();

  aboutToAppear(): void { this.load(); }
  aboutToDisappear(): void { clearTimeout(this.timer); this.signal.cancel(); this.picture?.release(); }

  private async load(): Promise<void> {
    this.error = '';
    try {
      if (this.page.content !== undefined) {
        const text = this.page.content;
        this.data = { text: text, bytes: text.length ? new util.TextEncoder().encodeInto(text).buffer as ArrayBuffer : new ArrayBuffer(0) };
      } else if (this.page.resource) {
        const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
        const bytes = await context.resourceManager.getRawFileContent(this.page.resource);
        const text = new util.TextDecoder('utf-8', { fatal: true }).decodeToString(bytes);
        this.data = { text: text, bytes: bytes.slice().buffer as ArrayBuffer };
      } else if (this.page.archive && this.page.local) {
        this.data = await this.app.localSkillFile(this.page.archive, this.page.local, this.signal);
      } else if (this.page.item) {
        this.data = await this.app.skillHub.packages.remote(this.page.item, this.page.file, this.signal);
      } else { throw new Error(t('本机缺少附件，请在“我的技能”中恢复。')); }
      this.signal.check();
      if (this.data.text === undefined && /\.(png|jpe?g|gif|webp|bmp)$/i.test(this.page.file.path)) {
        try {
          const source = image.createImageSource(this.data.bytes);
          try {
            const size = (await source.getImageInfo()).size;
            const scale = Math.min(1, 1600 / Math.max(size.width, size.height));
            const picture = await source.createPixelMap({ desiredSize: {
              width: Math.max(1, Math.round(size.width * scale)), height: Math.max(1, Math.round(size.height * scale)) } });
            if (this.signal.cancelled) { await picture.release(); } else { this.picture = picture; }
          } finally { await source.release(); }
        } catch (error) { this.actionError = t('无法预览文件') + ' · ' + (error as Error).message; }
      }
      if (!this.signal.cancelled) {
        this.starts = skillPageStarts(this.source());
        this.reading = this.markdown();
        this.changePage(0);
        this.ready = true;
      }
    } catch (error) { if (!this.signal.cancelled) { this.error = (error as Error).message; } }
  }

  private async save(): Promise<void> {
    if (!this.data || this.saving) { return; }
    this.saving = true; this.actionError = '';
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const name = this.page.file.path.split('/').pop()!;
      const uris = await new picker.DocumentViewPicker(context).save({ newFileNames: [name] });
      if (!uris.length || this.signal.cancelled) { return; }
      await writeBytes(uris[0], this.data.bytes);
      showNotice(this.getUIContext(), { message: t('文件已保存'), systemMaterial: this.appearance.surface });
    } catch (error) { this.actionError = (error as Error).message; }
    finally { this.saving = false; }
  }

  @State private reading: boolean = false;
  @State private finding: boolean = false;
  @State private query: string = '';
  @State private match: number = -1;
  @State private searching: boolean = false;
  @State private tokens: MarkdownSpan[] = [];
  private results?: SkillTextSearch;
  private starts: number[] = [0];
  private timer: number = -1;
  private textOptions: TextOptions = { controller: new TextController() };

  private markdown(): boolean { return /\.(md|markdown)$/i.test(this.page.file.path); }

  private source(): string { return this.data?.text || ''; }

  private excerpt(): string {
    const end = this.starts[this.pageIndex + 1] ?? this.source().length;
    return this.source().slice(this.starts[this.pageIndex], this.match < 0 ? end : Math.max(end, this.match + this.query.length));
  }

  private body(): string { return skillReadPage(this.excerpt(), this.page.file.path, this.pageIndex === 0); }

  private changePage(index: number): void {
    this.pageIndex = index;
    this.match = -1;
    if (!this.markdown() && this.source()) {
      const extension = this.page.file.path.split('.').pop() || '';
      this.tokens = highlightCode(this.excerpt(), extension);
    }
    if (this.ready) { this.scroller.scrollEdge(Edge.Top); }
  }

  private showFind(active: boolean): void {
    this.finding = active;
    if (!active) {
      clearTimeout(this.timer);
      this.searching = false;
      this.query = ''; this.match = -1; this.results = undefined;
      this.getUIContext().getFocusController().clearFocus();
      return;
    }
    this.getUIContext().postFrameCallback(new PageEnterFrame(() => {
      if (this.finding && !this.signal.cancelled) {
        this.getUIContext().getFocusController().requestFocus('skill-find-text');
      }
    }));
  }

  private search(value: string): void {
    clearTimeout(this.timer);
    this.query = value;
    this.match = -1;
    this.results = undefined;
    this.searching = !!value;
    if (value) { this.timer = setTimeout(() => this.step(false), 180); }
  }

  private step(backwards: boolean): void {
    clearTimeout(this.timer);
    this.searching = false;
    if (!this.results) { this.results = new SkillTextSearch(this.source(), this.query); }
    const next = this.results.step(this.match, backwards);
    if (next < 0) { this.match = -1; return; }
    const after = this.starts.findIndex((start) => start > next);
    const page = (after < 0 ? this.starts.length : after) - 1;
    if (page !== this.pageIndex) { this.changePage(page); }
    this.match = next;
    this.revealMatch(next);
  }

  private revealMatch(next: number): void {
    this.getUIContext().postFrameCallback(new PageEnterFrame(() => {
      if (this.signal.cancelled || this.match !== next || !this.finding) { return; }
      const offset = next - this.starts[this.pageIndex];
      const rects = this.textOptions.controller.getLayoutManager().getRectsForRange(
        { start: offset, end: offset + this.query.length }, graphicsText.RectWidthStyle.TIGHT, graphicsText.RectHeightStyle.TIGHT);
      const top = rects.length ? this.getUIContext().px2vp(rects[0].rect.top) : 0;
      this.scroller.scrollTo({ xOffset: 0, yOffset: Math.max(0, top - 44) });
    }));
  }

  @Builder
  textTools() {
    if (this.finding) {
      Row({ space: 2 }) {
        Search({ value: this.query, placeholder: t('搜索文件内容') }).id('skill-find-text')
          .textFont({ family: this.appearance.fontFamily, size: 14 }).placeholderFont({ family: this.appearance.fontFamily, size: 14 })
          .height(42).borderRadius(Radius.md).backgroundColor($r('app.color.surface')).fontColor($r('app.color.text_primary'))
          .placeholderColor($r('app.color.text_tertiary')).layoutWeight(1)
          .onChange((value: string) => this.search(value))
          .onSubmit(() => {
            this.getUIContext().getFocusController().clearFocus();
            if (this.searching) { this.step(false); }
          })
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.arrow_up')).fontSize(17).fontColor([this.appearance.accent])
        }.id('skill-find-prev').accessibilityText(t('上一处')).width(42).height(42).backgroundColor(Color.Transparent)
          .enabled(this.match >= 0).onClick(() => this.step(true))
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.arrow_down')).fontSize(17).fontColor([this.appearance.accent])
        }.id('skill-find-next').accessibilityText(t('下一处')).width(42).height(42).backgroundColor(Color.Transparent)
          .enabled(this.match >= 0).onClick(() => this.step(false))
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark')).fontSize(17).fontColor([$r('app.color.text_secondary')])
        }.id('skill-find-close').accessibilityText(t('关闭')).width(42).height(42).backgroundColor(Color.Transparent)
          .onClick(() => this.showFind(false))
      }.width('100%').padding({ left: Space.page, right: Space.sm, bottom: Space.sm })
      if (this.query && !this.searching && this.match < 0) {
        Text(t('未找到匹配内容')).fontSize(13).fontColor($r('app.color.text_secondary')).width('100%')
          .padding({ left: Space.page + 4, bottom: Space.sm })
      }
    } else if (this.markdown()) {
      Row() {
        Column() {
          Segmented({ options: [t('预览'), t('原文')], selected: this.reading ? 0 : 1, labelSize: 13, controlHeight: 36,
            optionIds: ['skill-file-formatted', 'skill-file-source'],
            onSelect: (index: number) => {
              if (this.reading !== (index === 0)) { this.reading = index === 0; this.scroller.scrollEdge(Edge.Top); }
            } })
        }.width(184).flexShrink(1)
        Blank()
        Text(skillCharacters(this.source().length)).fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
      }.padding({ left: Space.page, right: Space.page + 4, bottom: Space.md }).width('100%')
    }
  }

  private matchOffset(): number { return this.match - this.starts[this.pageIndex]; }

  @Builder
  rawText() {
    Text(undefined, this.textOptions) {
      if (this.match >= 0 && this.query) {
        Span(this.excerpt().slice(0, this.matchOffset()))
        Span(this.source().slice(this.match, this.match + this.query.length)).fontWeight(FontWeight.Bold)
          .fontColor(this.appearance.onAccent).textBackgroundStyle({ color: this.appearance.accent, radius: 3 })
        Span(this.excerpt().slice(this.matchOffset() + this.query.length))
      } else if (this.tokens.length > 1) {
        ForEach(this.tokens, (part: MarkdownSpan) => {
          Span(part.text).fontColor(codeTokenColor(part.kind))
        }, markdownSpanKey)
      } else { Span(this.excerpt()) }
    }.id('hub-file-text').fontFamily('monospace').fontSize(14).lineHeight(22)
      .width('100%').fontColor($r('app.color.text_primary')).copyOption(CopyOptions.LocalDevice)
  }

  @Builder
  textContents() {
    this.textTools()
    Scroll(this.scroller) {
      Column() {
        if (this.reading && !this.finding) {
          MarkdownView({ content: this.body(), fontSize: 15, loadRemoteImages: false })
        } else { this.rawText() }
      }.width('100%').padding(Space.lg).borderRadius(Radius.lg).backgroundColor($r('app.color.surface'))
    }.layoutWeight(1).width('100%').align(Alignment.Top).padding({ left: Space.page, right: Space.page })
    if (this.starts.length > 1) {
      Row({ space: Space.md }) {
        Button(t('上一页')).id('skill-file-previous').attributeModifier(Btn.textSmall).height(44).enabled(this.pageIndex > 0)
          .onClick(() => { this.showFind(false); this.changePage(this.pageIndex - 1); })
        Text((this.pageIndex + 1) + ' / ' + this.starts.length).layoutWeight(1).fontSize(13).textAlign(TextAlign.Center)
          .fontColor($r('app.color.text_secondary'))
        Button(t('下一页')).id('skill-file-next').attributeModifier(Btn.textSmall).height(44).enabled(this.pageIndex + 1 < this.starts.length)
          .onClick(() => { this.showFind(false); this.changePage(this.pageIndex + 1); })
      }.width('100%').padding({ left: Space.sm, right: Space.sm })
    }
  }

  @Builder
  header() {
    Row({ space: Space.sm }) {
      skillFileIcon({ appearance: this.appearance, path: this.page.file.path })
      Column({ space: 3 }) {
        Text(this.page.file.path.split('/').pop()).fontFamily(this.appearance.fontFamily)
          .fontSize(Font.body).fontWeight(FontWeight.Medium).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontColor($r('app.color.text_primary')).copyOption(CopyOptions.LocalDevice)
        Text(hubSize(this.data!.bytes.byteLength) + (this.page.file.path.includes('/') ?
          '   ·   ' + this.page.file.path.slice(0, this.page.file.path.lastIndexOf('/')) : ''))
          .fontFamily(this.appearance.fontFamily).fontSize(12).fontColor($r('app.color.text_secondary')).maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis }).copyOption(CopyOptions.LocalDevice)
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      if (this.source() && !this.finding) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.magnifyingglass')).fontSize(18).fontColor([$r('app.color.text_secondary')])
        }.id('skill-find').width(44).height(44).backgroundColor(Color.Transparent).accessibilityText(t('搜索文件内容'))
          .bindTips(t('搜索文件内容'), { appearingTime: 450 }).onClick(() => this.showFind(true))
      } else if (this.finding && this.match >= 0) {
        Text(this.results!.label(this.match)).id('skill-find-position').fontFamily(this.appearance.fontFamily)
          .fontSize(13).fontWeight(FontWeight.Medium).fontColor(this.appearance.accent).maxLines(1)
      }
      Button({ type: ButtonType.Circle }) {
        if (this.saving) { LoadingProgress().width(20).height(20).color(this.appearance.accent) }
        else { SymbolGlyph($r('sys.symbol.square_and_arrow_down')).fontSize(19).fontColor([this.appearance.accent]) }
      }.id('skill-file-export').width(44).height(44).backgroundColor(this.appearance.accentContainer)
        .accessibilityText(t('保存到文件')).bindTips(t('保存到文件'), { appearingTime: 450 })
        .enabled(!this.saving).onClick(() => this.save())
    }.width('100%').padding({ left: Space.page, right: Space.page, top: 6, bottom: Space.md })
  }

  build() {
    Column() {
      if (this.error) {
        emptyState({ appearance: this.appearance, title: t('无法预览文件'), caption: this.error, actionLabel: t('重试'),
          onAction: () => this.load() })
      } else if (this.ready) {
        this.header()
        if (this.actionError) {
          noticeBanner({ appearance: this.appearance, text: this.actionError, actionLabel: t('关闭'),
            onAction: () => { this.actionError = ''; }, margin: { left: Space.page, right: Space.page, bottom: Space.sm } })
        }
        if (this.source()) {
          this.textContents()
        } else if (this.picture) {
          Image(this.picture).objectFit(ImageFit.Contain).width('100%').layoutWeight(1).padding(Space.page)
            .accessibilityText(this.page.file.path)
        } else {
          Column() {
            emptyState({ appearance: this.appearance, icon: fileIcon(this.page.file.path),
              title: this.data!.text === '' ? t('文件为空') : t('此附件可保存到本机'),
              actionLabel: t('保存到文件'), onAction: () => this.save() })
          }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
        }
      } else { LoadingProgress().width(32).height(32).color(this.appearance.accent) }
    }.width('100%').height('100%').attributeModifier(PageStyles.reading).justifyContent(FlexAlign.Center)
      .padding({ bottom: this.starts.length > 1 ? Space.sm : Space.lg })
      .onAreaChange((old, area) => {
        if (this.match >= 0 && Number(area.width) > 0 && Number(area.width) !== Number(old.width)) {
          this.revealMatch(this.match);
        }
      })
  }
}
