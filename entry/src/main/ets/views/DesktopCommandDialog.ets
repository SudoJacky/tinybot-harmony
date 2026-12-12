import { KeyCode } from '@kit.InputKit';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { Keycap } from '../common/Keycap';
import { resultStep } from '../common/KeyboardShortcuts';
import { Font, Motion, Radius, Space } from '../common/Theme';
import { DesktopCommandItem, desktopCommandResults } from '../model/DesktopCommandPalette';
import { t } from '../model/I18n';
import { Diagnostics } from '../model/Diagnostics';
import { ChatViewModel } from '../viewmodel/ChatViewModel';

@CustomDialog
export struct DesktopCommandDialog {
  controller?: CustomDialogController;
  @ObjectLink app: ChatViewModel;
  commands: DesktopCommandItem[] = [];
  onChoose: (item: DesktopCommandItem) => void = () => {};
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @State private query: string = '';
  @State private results: DesktopCommandItem[] = [];
  @State private selected: number = 0;
  private scroller: Scroller = new Scroller();
  private editor: TextInputController = new TextInputController();
  private accepted: boolean = false;
  private composing: boolean = false;
  private visibleResults: number = 1;

  aboutToAppear(): void { this.updateQuery(''); }

  private updateQuery(query: string, requestHistory: boolean = true): void {
    this.query = query;
    this.selected = 0;
    const needle = query.trim();
    const threads = needle.startsWith('>') || !this.app.canNavigate ? [] : this.app.filteredThreads(needle, false);
    this.results = desktopCommandResults(this.commands, query, threads, this.app.projects, t('普通聊天'),
      (thread, text) => this.app.threadSearchMatch(thread, text));
    this.scroller.scrollEdge(Edge.Top);
    if (requestHistory && this.app.canNavigate && (this.app.hasDeferredHistories || this.app.searchingHistories)) {
      const text = needle.startsWith('>') ? '' : needle;
      this.app.searchConversationHistory(text).then(() => {
        if (text && !this.accepted && this.query === query) { this.updateQuery(query, false); }
      }).catch((error: Error) => { this.app.error = error.message; });
    }
  }

  private choose(item?: DesktopCommandItem): void {
    if (this.accepted || !item) { return; }
    this.accepted = true;
    this.onChoose(item);
    this.controller?.close();
  }

  private handleKey(event: KeyEvent): boolean {
    if (event.type !== KeyType.Down || this.composing) { return false; }
    if (event.keyCode === KeyCode.KEYCODE_ESCAPE) {
      event.stopPropagation();
      this.controller?.close();
      return true;
    }
    const step = resultStep(event, this.visibleResults);
    if (!step || !this.results.length) { return false; }
    this.selected = Math.max(0, Math.min(this.results.length - 1, this.selected + step));
    this.scroller.scrollToIndex(this.selected, false, ScrollAlign.AUTO);
    event.stopPropagation();
    return true;
  }

  private commandIcon(item: DesktopCommandItem): Resource {
    switch (item.action) {
      case 'thread': return $r('sys.symbol.ellipsis_message');
      case 'new-chat': case 'standalone': return $r('sys.symbol.square_and_pencil');
      case 'history': return $r('sys.symbol.magnifyingglass');
      case 'find': return $r('sys.symbol.text_alignleft');
      case 'focus': return $r('sys.symbol.keyboard');
      case 'model': return $r('sys.symbol.arrow_left_arrow_right');
      case 'files': return $r('sys.symbol.folder');
      case 'tools': return $r('sys.symbol.lightbulb');
      case 'settings': return $r('sys.symbol.gearshape');
      case 'help': return $r('sys.symbol.questionmark_circle');
      case 'side-chat': return $r('sys.symbol.text_bubble_left_2');
      case 'life-panels': return $r('sys.symbol.square_grid_2x2');
      case 'skills': return $r('sys.symbol.wand_and_stars');
      case 'browser': return $r('sys.symbol.worldclock');
      case 'detail': return $r('sys.symbol.grid');
    }
  }

  private commandsOnly(): boolean { return this.query.trimStart().startsWith('>'); }

  private toggleCommands(): void {
    if (this.composing) { return; }
    const query = this.commandsOnly() ? this.query.trimStart().slice(1).trimStart() : '> ' + this.query;
    this.updateQuery(query);
    try {
      this.getUIContext().getFocusController().requestFocus('desktop-command-input');
      this.editor.caretPosition(query.length);
    } catch (error) { Diagnostics.log('warn', 'focus', 'command_input_focus_failed', undefined, error as Error); }
  }

  @Builder
  result(item: DesktopCommandItem, index: number) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: Space.sm }) {
        SymbolGlyph(this.commandIcon(item)).fontSize(16).width(24)
          .fontColor([this.selected === index ? this.appearance.accent : $r('app.color.text_secondary')]).accessibilityLevel('no')
        Column({ space: 3 }) {
          Text(item.label).fontFamily(this.appearance.fontFamily).fontSize(Font.small).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor($r('app.color.text_primary'))
          if (item.excerpt) {
            Text(item.excerpt).fontFamily(this.appearance.fontFamily).fontSize(Font.caption).maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor($r('app.color.text_secondary'))
          }
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        if (item.detail) {
          Text(item.detail).fontFamily(this.appearance.fontFamily).fontSize(Font.caption).maxLines(1)
            .constraintSize({ maxWidth: '38%' }).textOverflow({ overflow: TextOverflow.Ellipsis })
            .fontColor($r('app.color.text_secondary'))
        }
        if (item.shortcut) {
          Keycap({ chord: item.shortcut })
        }
      }.width('100%')
    }.id('desktop-command-' + item.action + '-' + item.id).width('100%').height(item.excerpt ? 52 : 40)
      .padding({ left: 8, right: 12 }).borderRadius(Radius.sm)
      .backgroundColor(this.selected === index ? $r('app.color.selection') : Color.Transparent)
      .animation(this.appearance.effectStrength > 0 ? { duration: Motion.desktop, curve: Motion.standard } : null)
      .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
      .accessibilitySelected(this.selected === index).focusOnTouch(false)
      .onHover((hover: boolean) => { if (hover) { this.selected = index; } })
      .onClick(() => this.choose(item))
  }

  build() {
    Column({ space: Space.sm }) {
      Row({ space: Space.sm }) {
        SymbolGlyph($r('sys.symbol.magnifyingglass')).fontSize(18).fontColor([$r('app.color.text_secondary')])
        TextInput({ text: this.query, placeholder: t('搜索对话或命令'), controller: this.editor }).id('desktop-command-input')
          .layoutWeight(1).height(42).padding(0).fontFamily(this.appearance.fontFamily).fontSize(Font.small)
          .backgroundColor(Color.Transparent).fontColor($r('app.color.text_primary')).defaultFocus(true)
          .cancelButton({ style: CancelButtonStyle.INPUT }).enterKeyType(EnterKeyType.Go).accessibilityText(t('搜索对话或命令'))
          .onKeyEvent((event: KeyEvent) => this.handleKey(event))
          .onChange((value: string, preview?: PreviewText) => {
            this.composing = !!preview?.value;
            if (!this.composing) { this.updateQuery(value); }
          })
          .onBlur(() => { this.composing = false; })
          .onSubmit(() => { if (!this.composing) { this.choose(this.results[this.selected]); } })
        Button('Esc').id('desktop-command-close').fontSize(Font.caption).height(28).padding({ left: 8, right: 8 })
          .borderRadius(Radius.sm).backgroundColor($r('app.color.surface_variant')).fontColor($r('app.color.text_secondary'))
          .accessibilityText(t('关闭')).onClick(() => this.controller?.close())
      }.width('100%').padding({ left: 10, right: 6 }).borderRadius(Radius.sm).backgroundColor($r('app.color.surface'))
      if (this.results.length === 0 && this.query.trim() && !this.query.trim().startsWith('>') && this.app.searchingHistories) {
        Column() {
          LoadingProgress().width(24).height(24).color(this.appearance.accent)
        }.layoutWeight(1).width('100%').justifyContent(FlexAlign.Center)
      } else if (this.results.length === 0) {
        Text(t('没有匹配项')).fontFamily(this.appearance.fontFamily).fontSize(Font.small)
          .fontColor($r('app.color.text_secondary')).layoutWeight(1).width('100%').textAlign(TextAlign.Center)
      } else {
        List({ scroller: this.scroller }) {
          ForEach(this.results, (item: DesktopCommandItem, index: number) => {
            ListItem() { this.result(item, index) }
          }, (item: DesktopCommandItem, index: number) => item.action + ':' + item.id + ':' + item.messageId + ':' + item.query + ':' + index)
        }.width('100%').layoutWeight(1).scrollBar(BarState.Auto).edgeEffect(EdgeEffect.None)
          .onScrollIndex((first: number, last: number) => { this.visibleResults = Math.max(1, last - first + 1); })
      }
      Row({ space: 6 }) {
        Keycap({ chord: '↑+↓' })
        Text(t('选择')).fontFamily(this.appearance.fontFamily).fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
        Keycap({ chord: 'Enter' }).margin({ left: 6 })
        Text(t('打开')).fontFamily(this.appearance.fontFamily).fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
        Blank().layoutWeight(1)
        Button({ type: ButtonType.Normal }) {
          Row({ space: 6 }) {
            Keycap({ chord: '>' })
            Text(t('只看命令')).fontFamily(this.appearance.fontFamily).fontSize(Font.caption).maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
              .fontColor(this.commandsOnly() ? this.appearance.accent : $r('app.color.text_secondary'))
          }.accessibilityLevel('no-hide-descendants')
        }.id('desktop-commands-only').height(30).padding({ left: 7, right: 7 }).borderRadius(Radius.sm).flexShrink(1)
          .backgroundColor(this.commandsOnly() ? $r('app.color.selection') : Color.Transparent)
          .hoverEffect(HoverEffect.Highlight).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
          .focusOnTouch(false).accessibilityText(t('只看命令')).accessibilitySelected(this.commandsOnly())
          .onClick(() => this.toggleCommands())
      }.width('100%').padding({ left: 8, right: 4, top: 6 }).margin({ top: 3 })
        .border({ width: { top: 0.5 }, color: $r('app.color.divider') })
    }.id('desktop-command-dialog').width('100%').height(482).constraintSize({ maxHeight: '82%' })
      .padding(12).onKeyEvent((event: KeyEvent) => { this.handleKey(event); })
  }
}
