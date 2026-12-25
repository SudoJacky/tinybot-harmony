import { showNotice } from '../common/Toast';
import { ShuffleLoader } from '../common/ShuffleLoader';
import { AnimatedIcon } from '../common/AnimatedIcon';
import { chevronGlyph } from '../common/Chevron';
import { systemMaterialAttribute } from '../common/MaterialAttributes';
import { materialMenuContent } from '../common/MaterialMenu';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { searchPill } from '../common/SearchPill';
import { t } from '../model/I18n';
import { CollaborationHistoryEntry } from '../model/DeviceCollaboration';
import { deviceFormIcon, IS_PC } from '../common/DeviceForm';
import { ColorMetrics, FrameCallback, LengthMetrics, SymbolGlyphModifier } from '@kit.ArkUI';
import { KeyCode } from '@kit.InputKit';
import { Diagnostics } from '../model/Diagnostics';
import { common } from '@kit.AbilityKit';
import { picker } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { ChatViewModel, HistoryFilter, ThreadViewModel } from '../viewmodel/ChatViewModel';
import { ProjectData } from '../model/Project';
import { DEEPSEEK_IMPORT_GROUP } from '../model/DeepSeekImport';
import { chooseDeepSeekArchive, importDeepSeekArchive, PrepareImportedFiles } from '../services/DeepSeekArchive';
import { DEEPSEEK_LINK_LIMIT, withDeepSeekDownload } from '../services/DeepSeekDownload';
import { ThreadData } from '../model/Conversation';
import { MAX_PROJECT_SHARED_FOLDERS, SharedFolder, sharedFolderNameFromUri, uniqueSharedFolderName } from '../model/SharedFolders';
import { ProjectFolderAccess } from '../services/ProjectFolderAccess';
import { Cancellation } from '../services/Cancellation';
import { webDavSettings, webDavShareRoot, WebDavSettings } from '../services/WebDavConnection';
import { listWebDavDirectory, WebDavDirectoryEntry } from '../services/WebDavWorkspaceFiles';
import { Btn, Font, Motion, Radius, Space, Styles, gradientColor, shortTime } from '../common/Theme';
import { noticeBanner, BottomBar, emptyState, GroupCard, IconButton, NavRow, rowDivider, sectionHeading } from '../common/Widgets';

const ROW_MENU_SIZE: number = 32;
const RENAME_CONTROL_HEIGHT: number = 36;
const ROW_MENU_RIGHT_INSET: number = 4;
const NEW_CHAT_FOOTER_HEIGHT: number = 84;
const HISTORY_TOP_FADE_HEIGHT: number = 36;

class ThreadSection {
  id: string;
  title: string;
  threads: ThreadViewModel[] = [];
  positions: Map<string, number> = new Map();

  constructor(id: string, title: string) {
    this.id = id; this.title = title;
  }
}

interface ThreadSections {
  threads: ThreadViewModel[];
  projects: ProjectData[];
  scope: string | null;
  hideEmpty: boolean;
  filter: HistoryFilter;
  revision: number;
  drafts: number;
  pinned: number;
  queued: number;
  sections: ThreadSection[];
  byId: Map<string, ThreadSection>;
}

@Component
struct ThreadRow {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop query: string = '';
  @Prop historyFilter: HistoryFilter = '';
  @Prop searchExcerpt: string = '';
  @Prop workbench: boolean = false;
  @Prop desktop: boolean = false;
  @Prop lastBranch: boolean = false;
  @Prop activePath: boolean = false;
  @Prop current: boolean = false;
  @Prop navigationLocked: boolean = false;
  @Prop running: boolean = false;
  @Prop selecting: boolean = false;
  @Prop selected: boolean = false;
  @State private rowHeight: number = 40;
  @ObjectLink thread: ThreadViewModel;
  @Require app: ChatViewModel;
  onSelected: () => void = () => {};
  onSelectionChanged: (selected: boolean) => void = () => {};
  onModifiedSelection: (range: boolean, additive: boolean) => void = () => {};
  @State private editing: boolean = false;
  @State private opening: boolean = false;
  @State private name: string = '';
  @State private hovered: boolean = false;
  @State private menuOpen: boolean = false;

  private rowMinHeight(): number {
    if (this.searchExcerpt) { return this.desktop ? 44 : this.workbench ? 46 : 52; }
    return this.desktop ? 36 : this.workbench ? 38 : 44;
  }
  private showDraft(): boolean { return this.thread.hasDraft && this.historyFilter !== 'draft'; }

  @Builder
  unsent() {
    Row({ space: 3 }) {
      SymbolGlyph(this.showDraft() ? $r('sys.symbol.pencil_tip') : $r('sys.symbol.clock'))
        .fontSize(12).fontColor([this.appearance.accent])
      if (!this.workbench) {
        Text(this.showDraft() ? t('草稿') : t('待发送') + ' ' + this.thread.pendingInputs.length)
          .fontFamily(this.appearance.fontFamily).fontSize(11).fontWeight(FontWeight.Medium).maxLines(1)
          .fontColor(this.appearance.accent)
      }
    }.id('thread-unsent-' + this.thread.id).height(22)
      .padding({ left: this.workbench ? 2 : 6, right: this.workbench ? 2 : 6 }).borderRadius(11)
      .backgroundColor(this.workbench ? Color.Transparent : gradientColor(this.appearance.accent, 0.08))
      .accessibilityGroup(true).accessibilityText(this.showDraft() ? t('草稿') : t('待发送') + ' ' + this.thread.pendingInputs.length)
      .transition(this.appearance.effectStrength > 0 ? Motion.pop() : TransitionEffect.IDENTITY)
  }

  private matchOffset(): number {
    const needle = this.query.trim().toLocaleLowerCase();
    return needle ? this.searchExcerpt.toLocaleLowerCase().indexOf(needle) : -1;
  }

  private matchPrefix(): string {
    const prefix = this.searchExcerpt.slice(0, this.matchOffset());
    if (this.workbench || prefix.length <= 11) { return prefix; }
    const chars = Array.from(prefix);
    return chars.length > 11 ? '…' + chars.slice(-10).join('').trimStart() : prefix;
  }

  @Builder
  excerpt() {
    Text() {
      if (this.matchOffset() < 0) {
        Span(this.searchExcerpt)
      } else {
        Span(this.matchPrefix())
        Span(this.searchExcerpt.slice(this.matchOffset(), this.matchOffset() + this.query.trim().length))
          .fontColor(this.appearance.accent).fontWeight(FontWeight.Bold)
        Span(this.searchExcerpt.slice(this.matchOffset() + this.query.trim().length))
      }
    }.fontFamily(this.appearance.fontFamily).fontSize(12).lineHeight(17).fontColor($r('app.color.text_secondary'))
      .width('100%').maxLines(this.workbench || !this.query.trim() ? 1 : 2).textOverflow({ overflow: TextOverflow.Ellipsis })
      .id('thread-match-' + this.thread.id)
  }

  private rowKeyEvent(event: KeyEvent): void {
    if (event.type !== KeyType.Down || event.keyCode !== KeyCode.KEYCODE_F2 ||
      this.selecting || this.locked() || this.editing) { return; }
    this.name = this.thread.title; this.editing = true;
    event.stopPropagation();
  }

  private locked(): boolean {
    return this.navigationLocked;
  }

  private active(): boolean {
    return this.current;
  }
  private matchId(): string { return this.app.threadSearchMatch(this.thread, this.query, this.historyFilter)?.messageId || ''; }

  private async openThread(): Promise<void> {
    this.opening = true;
    try {
      const query = this.query.trim();
      if (query) { await this.app.openMessage(this.thread.id, this.matchId(), query, this.onSelected); }
      else { await this.app.selectThread(this.thread.id, this.onSelected); }
    } finally { this.opening = false; }
  }

  @Builder
  actions() {
    Menu() {
      if (!this.selecting && !this.locked()) {
        MenuItem(materialMenuContent({ label: t("重命名"), icon: $r('sys.symbol.square_and_pencil') }))
          .onClick(() => { this.name = this.thread.title; this.editing = true; })
        MenuItem(materialMenuContent({ label: this.thread.pinned ? t('取消置顶') : t('置顶'),
          icon: this.thread.pinned ? $r('sys.symbol.pin_slash') : $r('sys.symbol.pin') }))
          .onClick(() => this.app.pinThread(this.thread.id))
        MenuItem(materialMenuContent({ label: this.thread.archived ? t('恢复对话') : t('归档'),
          icon: this.thread.archived ? $r('sys.symbol.arrow_right_and_square') : $r('sys.symbol.archivebox') }))
          .enabled(!this.running)
          .onClick(() => this.app.archiveThread(this.thread.id))
        MenuItem(materialMenuContent({ label: t("删除"), icon: $r('sys.symbol.trash'), danger: true }))
          .enabled(!this.running)
          .onClick(() => {
            this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface,
              title: t("删除这段对话？"), message: this.thread.title + t("\n会话工作区中的文件会保留。"),
              primaryButton: { value: t("取消"), action: () => {} },
              secondaryButton: { value: t("删除"), fontColor: $r('app.color.danger'),
                action: () => { this.app.deleteThread(this.thread.id); } }
            });
          })
      }
    }
  }

  @Builder
  renameEditor() {
    Row({ space: 4 }) {
      TextInput({ text: this.name, placeholder: t("对话名称") }).fontFamily(this.appearance.fontFamily).maxLength(80)
        .layoutWeight(1).height(RENAME_CONTROL_HEIGHT)
        .fontSize(15).backgroundColor($r('app.color.surface')).defaultFocus(true)
        .onChange((value: string) => { this.name = value; })
        .onKeyEvent((event: KeyEvent) => {
          if (event.type === KeyType.Down && event.keyCode === KeyCode.KEYCODE_ESCAPE) {
            this.editing = false; event.stopPropagation();
          }
        })
        .onSubmit(async () => { if (await this.app.renameThread(this.thread.id, this.name)) { this.editing = false; } })
      IconButton({ icon: $r('sys.symbol.xmark'), label: t("取消"), diameter: RENAME_CONTROL_HEIGHT, iconSize: 18,
        tint: $r('app.color.text_secondary'), onTap: () => { this.editing = false; } })
      IconButton({ icon: $r('sys.symbol.checkmark'), label: t("保存名称"), diameter: RENAME_CONTROL_HEIGHT, iconSize: 18,
        tint: this.appearance.accent, disabled: this.locked(),
        onTap: async () => { if (await this.app.renameThread(this.thread.id, this.name)) { this.editing = false; } } })
    }.width('100%').padding({ left: Space.sm, right: 4, top: 1, bottom: 1 }).constraintSize({ minHeight: this.rowMinHeight() })
  }

  build() {
    Stack({ alignContent: Alignment.End }) {
    Column() {
      if (this.editing && !this.selecting) {
        this.renameEditor()
      } else {
        Row() {
          Stack({ alignContent: Alignment.Start }) {
            Checkbox({ name: this.thread.id }).id('thread-select-' + this.thread.id).select(this.selected)
              .shape(CheckBoxShape.CIRCLE).selectedColor(this.appearance.accent).width(22).height(22)
              .margin(0).opacity(this.selecting ? 1 : 0)
              .animation(this.appearance.effectStrength > 0 ? { duration: Motion.fast, curve: Motion.standard, delay: this.selecting ? 60 : 0 } : null)
              .enabled(this.selecting && !this.locked()).accessibilityText(this.thread.displayTitle)
              .accessibilityLevel(this.selecting ? 'auto' : 'no')
              .onChange((value: boolean) => { if (this.selecting && !this.locked()) { this.onSelectionChanged(value); } })
          }.width(this.selecting ? 30 : 0).height(32).clip(true)
            .animation(this.appearance.effectStrength > 0 ? { duration: Motion.medium, curve: Motion.standard } : null)
            .hitTestBehavior(this.selecting ? HitTestMode.Default : HitTestMode.None)
          Row({ space: 4 }) {
            if (this.running || this.opening) {
              LoadingProgress().width(14).height(14).color(this.appearance.accent)
                .accessibilityText(t(this.opening ? '正在打开本地会话…' : '正在执行')).transition(Motion.loadingExit)
            }
            if (this.thread.pinned) {
              SymbolGlyph($r('sys.symbol.pin_fill')).fontSize(13).fontColor([this.appearance.accent])
            }
            Column({ space: 2 }) {
              Row({ space: 6 }) {
                Text(this.thread.displayTitle).fontFamily(this.appearance.fontFamily).fontSize(this.desktop ? 13 : 15).maxLines(1).layoutWeight(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .fontWeight(this.active() ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(!this.workbench && this.active() ? this.appearance.onAccentContainer : $r('app.color.text_primary'))
                if (!this.selecting && (this.showDraft() || (this.historyFilter !== 'queued' && this.thread.pendingInputs.length > 0))) {
                  this.unsent()
                } else if (!this.workbench && !this.selecting && this.thread.updatedAt > 0) {
                  Text(shortTime(this.thread.updatedAt)).fontFamily(this.appearance.fontFamily).fontSize(11)
                    .fontColor(this.active() ? this.appearance.accent : $r('app.color.text_secondary')).maxLines(1)
                }
              }.width('100%')
              if (this.searchExcerpt) { this.excerpt() }
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          }.layoutWeight(1)
        }
        .width('100%').padding({ left: this.workbench && !this.thread.parentThreadId ? 28 : Space.md, right: Space.md,
          top: this.desktop ? 2 : 3, bottom: this.desktop ? 2 : 3 }).constraintSize({ minHeight: this.rowMinHeight() })
        .focusable(!this.locked())
        .stateStyles({ pressed: { .opacity(this.locked() ? 1 : 0.75) }, normal: { .opacity(1) } })
        .accessibilitySelected(this.selecting ? this.selected : this.active())
        .focusOnTouch(false).focusBox({ strokeWidth: LengthMetrics.vp(2), strokeColor: ColorMetrics.resourceColor(this.appearance.accent),
          margin: LengthMetrics.vp(-2) })
        .onKeyEvent((event: KeyEvent) => this.rowKeyEvent(event))
        .onClick(async (event: ClickEvent) => {
          if (!this.app.canNavigateNow) { return; }
          const range = event?.getModifierKeyState?.(['Shift']) === true;
          const additive = event?.getModifierKeyState?.(['Ctrl']) === true;
          if (range || additive) { this.onModifiedSelection(range, additive); return; }
          if (this.selecting) { this.onSelectionChanged(!this.selected); return; }
          await this.openThread();
        })
        .gesture(LongPressGesture().onAction(() => {
          if (!this.selecting && !this.locked()) { this.menuOpen = true; }
        }))
      }
    }
    .width(this.workbench && !this.thread.parentThreadId ? '100%' : 'calc(100% - 28vp)').borderRadius(this.workbench ? 10 : Radius.md)
    .backgroundColor(this.menuOpen ? $r('app.color.surface')
      : (this.selecting ? this.selected : this.active()) ? this.workbench ? $r('app.color.selection') : this.appearance.accentContainer
        : this.hovered && !this.locked() ? $r('app.color.surface_variant') : Color.Transparent)
    .shadow(this.menuOpen ? ShadowStyle.OUTER_DEFAULT_SM : undefined)
    .animation({ duration: this.appearance.effectStrength > 0 ? Motion.desktop : 0, curve: Motion.standard })
    .onHover((hovered: boolean) => { this.hovered = hovered; })
    .bindContextMenu(this.menuOpen, this.actions, { systemMaterial: this.appearance.menu, mask: false,
      onDisappear: () => { this.menuOpen = false; } })
    .opacity(this.locked() && !this.active() ? 0.6 : 1)
    .onAreaChange((_old: Area, area: Area) => { this.rowHeight = Number(area.height); })
    Shape() {
      Path().commands(`M12 0 V${this.lastBranch ? this.rowHeight / 2 - 8 : this.rowHeight} M12 ${this.rowHeight / 2 - 8} Q12 ${this.rowHeight / 2} 20 ${this.rowHeight / 2} H28`)
        .stroke($r('app.color.divider'))
      Path().commands(this.active() ? `M12 0 V${this.rowHeight / 2 - 8} Q12 ${this.rowHeight / 2} 20 ${this.rowHeight / 2} H28` : `M12 0 V${this.rowHeight}`)
        .stroke(this.appearance.accent).strokeDashArray([this.rowHeight + 28, this.rowHeight + 28])
        .strokeDashOffset(this.activePath ? 0 : this.rowHeight + 28)
        .animation({ duration: this.appearance.effectStrength > 0 ? Motion.drawer : 0, curve: Motion.standard })
    }.viewPort({ x: 0, y: 0, width: '28px', height: this.rowHeight + 'px' })
      .width(28).height(this.rowHeight).fill(Color.Transparent).strokeWidth('1.25px')
      .strokeLineCap(LineCapStyle.Round).position({ x: 0, y: 0 })
      .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
      .visibility(this.workbench && !this.thread.parentThreadId ? Visibility.None : Visibility.Visible)
    }.id('thread-row-' + this.thread.id).width('100%')
  }
}

// Project tree; presentation grouping never changes a thread's stored project membership.
class ThreadSearchFrame extends FrameCallback {
  private action: () => void;
  constructor(action: () => void) { super(); this.action = action; }
  onIdle(): void { this.action(); }
}

@Component
export struct ThreadList {
  @Prop remoteHistory: CollaborationHistoryEntry[] = [];
  @Prop remoteHistoryError: string = '';
  @Prop remoteSelected: string = '';
  onRemoteSelected: (entry: CollaborationHistoryEntry) => void = () => {};
  onRemoveRemote: (id: string) => void = () => {};
  @Prop selectedSection: string = '';
  @Prop @Watch('searchAvailabilityChanged') active: boolean = true;
  @StorageProp('tinybot.foreground') @Watch('searchAvailabilityChanged') private foreground: boolean = true;
  @Prop workbench: boolean = false;
  @Prop desktop: boolean = false;
  @Prop @Watch('openGuideSheet') guideSheet: string = '';
  onGuideSheetHandled: (returnToChat: boolean) => void = () => {};
  @Prop @Watch('searchRequested') searchRequest: number = 0;
  @State @Watch('searchVisibilityChanged') private searchOpen: boolean = false;
  @State private toolbarWidth: number = 44;
  @State private historyTopFade: number = 0;
  @State private remoteMenuThread: string = '';
  private historyScroller: Scroller = new Scroller();
  private mounted: boolean = false;
  private sectionCache?: ThreadSections;
  private focusRequest: number = 0;
  private searchInputRevision: number = 0;
  onNewChat: (projectId?: string) => void = () => {};
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink app: ChatViewModel;
  onSelected: () => void = () => {};
  onSettings: () => void = () => {};
  onMemory: () => void = () => {};
  @State private overNewChat: boolean = false;
  @State private overMemory: boolean = false;
  onConfigureWebDav: (onReturn: () => void) => void = () => {};
  onLifePanels: () => void = () => {};
  onFiles: () => void = () => {};
  onProjectSheetVisibility: (visible: boolean) => void = () => {};
  @State private query: string = '';
  @State private historyFilter: HistoryFilter = '';
  @State private collapsedMatches: string[] = [];
  @State private archived: boolean = false;
  @State private projectFilter: string | null = null;
  @State private importingDeepSeek: boolean = false;
  @State private importingDeepSeekLink: boolean = false;
  @State private deepSeekImportOpen: boolean = false;
  @State private deepSeekLink: string = '';
  private pendingDeepSeekImport?: string;
  @State private importError: string = '';
  @State private selecting: boolean = false;
  private selectionAnchor: string = '';
  @State private selectedIds: Set<string> = new Set<string>();
  @State private visibleCounts: Record<string, number> = {};
  @State private collapsedProjects: string[] = [];
  @State @Watch('projectEditorChanged') private projectEditing: boolean = false;
  @State private projectId: string = '';
  @State private projectName: string = '';
  @State private projectInstructions: string = '';
  @State private projectFolders: SharedFolder[] = [];
  @State private projectFolderError: string = '';
  @State private webDavConnections: WebDavSettings[] = [];
  @State private webDavConnectionState: 'loading' | 'ready' | 'failed' = 'loading';
  @State private choosingCloudConnection: boolean = false;
  @State private cloudPath: WebDavDirectoryEntry[] = [];
  @State private cloudEntries: WebDavDirectoryEntry[] = [];
  @State private cloudLoading: boolean = false;
  @State private cloudListed: boolean = false;
  private cloudConnectionId: string = '';
  private cloudRequest?: Cancellation;
  private projectConnectionLoad: number = 0;
  private configureWebDavOnDismiss: boolean = false;

  aboutToAppear(): void {
    this.mounted = true;
    this.openGuideSheet();
    if (this.searchRequest > 0) { this.searchRequested(); }
  }
  aboutToDisappear(): void {
    this.mounted = false; this.focusRequest++; this.searchInputRevision++; this.closeCloudPicker();
    if (this.query.trim()) { this.app.stopHistorySearch(); }
    this.deepSeekLink = ''; this.pendingDeepSeekImport = undefined;
  }
  private openGuideSheet(): void {
    if (!this.guideSheet) { return; }
    const sheet = this.guideSheet;
    Promise.resolve().then(() => {
      if (!this.mounted || this.guideSheet !== sheet) { return; }
      if (this.app.sharedBusy || this.app.saveError || this.importingDeepSeek) {
        this.onGuideSheetHandled(true);
        showNotice(this.getUIContext(), { message: this.app.saveError || t('有任务正在进行，请稍后重试。') });
        return;
      }
      if (this.projectEditing || this.deepSeekImportOpen) { return; }
      if (sheet === 'new-project') { this.editProject(); }
      else if (sheet === 'import-deepseek') { this.openDeepSeekImport(); }
    });
  }

  private openDeepSeekImport(): void { this.importError = ''; this.deepSeekImportOpen = true; }

  private searchAvailabilityChanged(): void { if (!this.active || !this.foreground) { this.focusRequest++; } }
  private searchVisibilityChanged(): void { if (!this.searchOpen) { this.focusRequest++; this.searchInputRevision++; } }

  // The rail can mount the search field and request its focus in the same frame.
  private searchRequested(): void {
    if (this.locked()) { return; }
    if (this.selecting) { this.endSelection(); }
    this.searchOpen = true;
    const request = ++this.focusRequest;
    this.getUIContext().postFrameCallback(new ThreadSearchFrame(() => {
      if (request !== this.focusRequest || !this.mounted || !this.searchOpen || !this.active || !this.foreground || this.locked()) { return; }
      Diagnostics.log('debug', 'focus', 'search_requested', { request: request });
      this.getUIContext().getFocusController().requestFocus('search-threads');
    }));
  }

  private closeSearch(): void {
    if (!this.searchOpen) { return; }
    this.searchOpen = false;
    this.historyFilter = '';
    this.collapsedMatches = [];
    this.getUIContext().getFocusController().clearFocus();
    this.updateQuery('');
  }

  private searchInputChanged(value: string): void {
    const revision = ++this.searchInputRevision;
    // The native editor can deliver a pending change during another view update.
    Promise.resolve().then(() => {
      if (this.mounted && this.searchOpen && revision === this.searchInputRevision) { this.updateQuery(value); }
    });
  }

  private updateQuery(query: string): void {
    if (this.query === query) { return; }
    this.query = query;
    this.collapsedMatches = [];
    if (this.app.hasDeferredHistories || this.app.searchingHistories) {
      this.app.searchConversationHistory(query).catch((error: Error) => { this.app.error = error.message; });
    }
    this.visibleCounts = {};
    this.selectedIds.clear();
    this.selectionAnchor = '';
  }

  private setScope(archived: boolean, project: string | null): void {
    if (this.archived === archived && this.projectFilter === project) { return; }
    this.archived = archived;
    this.projectFilter = project;
    this.visibleCounts = {};
    this.selectedIds.clear();
    this.selectionAnchor = '';
  }

  private filtered(): ThreadViewModel[] {
    const all = this.app.filteredThreads(this.query, this.archived);
    const threads = this.historyFilter ? all.filter((thread) => this.matchesFilter(thread)) : all;
    const project = this.projectFilter;
    if (project === null) { return threads; }
    const projectIds = new Set(this.app.projects.map((item) => item.id));
    return threads.filter((thread) => this.threadProject(thread, projectIds) === project);
  }

  private matchesFilter(thread: ThreadViewModel): boolean {
    if (this.historyFilter === 'draft') { return thread.hasDraft; }
    if (this.historyFilter === 'pinned') { return thread.pinned; }
    if (this.historyFilter === 'queued') { return thread.pendingInputs.length > 0; }
    return true;
  }

  private toggleFilter(filter: HistoryFilter): void {
    if (this.selecting || !this.searchOpen) { return; }
    this.historyFilter = this.historyFilter === filter ? '' : filter;
    this.collapsedMatches = [];
    this.visibleCounts = {};
    this.selectedIds.clear();
    this.selectionAnchor = '';
    this.historyScroller.scrollEdge(Edge.Top);
  }

  private threadProject(thread: ThreadViewModel, projects: Set<string>): string {
    const project = thread.projectId || '';
    if (projects.has(project)) { return project; }
    return thread.importSource === 'deepseek' ? DEEPSEEK_IMPORT_GROUP : '';
  }
  private submitDeepSeekImport(useLink: boolean): void {
    const link = useLink ? this.deepSeekLink.trim() : '';
    if (useLink && !link) { return; }
    this.pendingDeepSeekImport = link;
    this.deepSeekLink = '';
    this.deepSeekImportOpen = false;
  }
  private deepSeekSheetClosed(): void {
    this.onProjectSheetVisibility(false);
    this.deepSeekLink = '';
    const link = this.pendingDeepSeekImport; this.pendingDeepSeekImport = undefined;
    if (this.guideSheet === 'import-deepseek') { this.onGuideSheetHandled(link === undefined); }
    if (this.mounted && link !== undefined) { this.importDeepSeek(link); }
  }
  private async importDeepSeek(link: string): Promise<void> {
    if (this.importingDeepSeek || this.app.sharedBusy || this.app.saveError) { return; }
    this.importingDeepSeek = true; this.importingDeepSeekLink = link.length > 0; this.importError = '';
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const commit = (threads: ThreadData[], prepare: PrepareImportedFiles): Promise<number> => this.app.importDeepSeek(threads, prepare);
      const result = link ? await withDeepSeekDownload(context.cacheDir, link, path => importDeepSeekArchive(path, commit)) :
        await chooseDeepSeekArchive(context, commit);
      if (result === undefined || !this.mounted) { return; }
      const count = result.imported;
      if (count < 0) { throw new Error(this.app.error || this.app.saveError || t('当前无法导入数据。')); }
      if (count > 0) {
        this.closeSearch();
        this.setScope(false, null);
        this.collapsedProjects = this.collapsedProjects.filter(id => id !== DEEPSEEK_IMPORT_GROUP);
      }
      const summary = count > 0 ? t('已导入 {0} 段 DeepSeek 对话。', [count]) : t('此 ZIP 中的 DeepSeek 会话已导入。');
      const partial = result.skipped > 0 || result.skippedFiles > 0;
      showNotice(this.getUIContext(), { systemMaterial: this.appearance.surface,
        duration: partial ? 5000 : 2500,
        message: partial ? t('导入 {0} 段，已有 {1} 段，跳过 {2} 段。未导入附件 {3} 个。',
          [count, result.existing, result.skipped, result.skippedFiles]) : summary });
    } catch (error) {
      this.importError = t('导入 DeepSeek 会话失败：{0}', [(error as Error).message]);
    } finally { this.importingDeepSeek = false; this.importingDeepSeekLink = false; }
  }

  @Builder
  deepSeekImportSheet() {
    Column({ space: Space.sm }) {
      TextInput({ text: this.deepSeekLink, placeholder: t('粘贴 DeepSeek 导出包的下载链接') })
        .id('deepseek-download-link').fontFamily(this.appearance.fontFamily).attributeModifier(Styles.input)
        .type(InputType.URL).maxLength(DEEPSEEK_LINK_LIMIT).enterKeyType(EnterKeyType.Go)
        .onChange((link: string) => { this.deepSeekLink = link; }).onSubmit(() => this.submitDeepSeekImport(true))
      Button(t('下载并导入')).id('deepseek-download-import').fontFamily(this.appearance.fontFamily)
        .attributeModifier(Btn.primary).width('100%').enabled(this.deepSeekLink.trim().length > 0)
        .onClick(() => this.submitDeepSeekImport(true))
      Button(t('选择本地 ZIP 文件')).id('deepseek-import-local-zip').fontFamily(this.appearance.fontFamily)
        .attributeModifier(Btn.text).width('100%').onClick(() => this.submitDeepSeekImport(false))
    }.width('100%').padding({ left: Space.page, right: Space.page, top: Space.sm, bottom: Space.lg })
  }
  private locked(): boolean { return !this.app.canNavigate; }
  private endSelection(): void { this.selecting = false; this.selectedIds.clear(); this.selectionAnchor = ''; }
  private selectThread(id: string, selected: boolean): void {
    if (this.locked()) { return; }
    this.selectionAnchor = id;
    if (selected) { this.selectedIds.add(id); } else { this.selectedIds.delete(id); }
  }

  private modifySelection(id: string, range: boolean, additive: boolean, visible: string[]): void {
    if (this.locked()) { return; }
    this.selecting = true;
    if (!range) { this.selectThread(id, !this.selectedIds.has(id)); return; }
    const end = visible.indexOf(id);
    const start = visible.indexOf(this.selectionAnchor || this.app.active.id);
    const ids = start < 0 || end < 0 ? [id] : visible.slice(Math.min(start, end), Math.max(start, end) + 1);
    if (!this.selectionAnchor || start < 0) { this.selectionAnchor = start < 0 ? id : visible[start]; }
    const selected = additive ? new Set(this.selectedIds) : new Set<string>();
    for (const item of ids) { selected.add(item); }
    this.selectedIds = selected;
  }

  private visibleThreadIds(): string[] {
    return this.sections().filter(section => this.groupOpen(section.id)).flatMap(section =>
      section.threads.slice(0, this.visibleCount(section.id)).map(thread => thread.id));
  }
  private allSelected(threads: ThreadViewModel[] = this.filtered()): boolean {
    if (!threads.length || this.selectedIds.size < threads.length) { return false; }
    const selected = this.selectedIds;
    return threads.every((thread) => selected.has(thread.id));
  }
  private selectAll(): void {
    if (this.locked()) { return; }
    const threads = this.filtered();
    if (this.allSelected(threads)) { this.selectedIds.clear(); }
    else { this.selectedIds = new Set(threads.map((thread) => thread.id)); }
  }
  private canChangeSelected(): boolean {
    return !this.locked() && this.selectedIds.size > 0 && !this.app.runningThreadIds.some((id) => this.selectedIds.has(id));
  }
  private async archiveSelected(): Promise<void> {
    if (!this.canChangeSelected()) { return; }
    if (await this.app.archiveThreads(Array.from(this.selectedIds), !this.archived)) { this.endSelection(); }
  }
  private confirmDeleteSelected(): void {
    if (!this.canChangeSelected()) { return; }
    const ids = Array.from(this.selectedIds);
    this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface,
      title: t('删除选中的 {0} 段对话？', [ids.length]),
      message: t('删除后无法恢复。会话工作区中的文件会保留。'),
      primaryButton: { value: t('取消'), action: () => {} },
      secondaryButton: { value: t('删除'), fontColor: $r('app.color.danger'),
        action: async () => { if (await this.app.deleteThreads(ids)) { this.endSelection(); } } }
    });
  }
  private groupOpen(id: string): boolean {
    return !(this.query.trim() || this.historyFilter ? this.collapsedMatches : this.collapsedProjects).includes(id);
  }
  private visibleCount(id: string): number { return this.visibleCounts[id] || 20; }
  private onActivePath(id: string, threadId: string): boolean {
    const section = this.section(id);
    const index = section?.positions.get(threadId) ?? -1;
    const activeIndex = section?.positions.get(this.app.active.id) ?? -1;
    return index >= 0 && activeIndex >= index && activeIndex < this.visibleCount(id);
  }
  private lastBranch(id: string, threadId: string): boolean {
    const threads = this.sectionThreads(id);
    return threads[Math.min(threads.length, this.visibleCount(id)) - 1]?.id === threadId;
  }
  private sectionThreads(id: string): ThreadViewModel[] {
    return this.section(id)?.threads || [];
  }
  private section(id: string): ThreadSection | undefined {
    return this.grouped().byId.get(id);
  }
  private sectionTitle(id: string): string {
    if (id === DEEPSEEK_IMPORT_GROUP) { return t('导入的会话'); }
    return this.app.projects.find((project) => project.id === id)?.name || t('普通聊天');
  }
  private loadMore(id: string): void {
    const next: Record<string, number> = {};
    for (const key of Object.keys(this.visibleCounts)) { next[key] = this.visibleCounts[key]; }
    next[id] = this.visibleCount(id) + 20;
    this.visibleCounts = next;
  }
  private toggleGroup(id: string): void {
    this.getUIContext().animateTo({ duration: this.appearance.effectStrength > 0 ? Motion.medium : 0, curve: Motion.standard }, () => {
      const searching = !!this.query.trim() || !!this.historyFilter;
      const old = searching ? this.collapsedMatches : this.collapsedProjects;
      const next = old.includes(id) ? old.filter((item) => item !== id) : old.concat(id);
      if (searching) { this.collapsedMatches = next; } else { this.collapsedProjects = next; }
    });
  }
  private editProject(id: string = ''): void {
    const project = this.app.projects.find((item) => item.id === id);
    this.projectId = id; this.projectName = project?.name || ''; this.projectInstructions = project?.instructions || '';
    this.projectFolders = (project?.sharedFolders || []).slice(); this.projectFolderError = '';
    this.closeCloudPicker();
    this.webDavConnections = [];
    this.projectEditing = true;
    this.loadWebDavConnections();
  }

  private async loadWebDavConnections(): Promise<boolean> {
    const load = ++this.projectConnectionLoad;
    this.webDavConnectionState = 'loading';
    try {
      const settings = await webDavSettings();
      if (!this.projectEditing || this.projectConnectionLoad !== load) { return false; }
      this.webDavConnections = settings;
      this.webDavConnectionState = 'ready';
      return true;
    } catch (error) {
      if (this.projectEditing && this.projectConnectionLoad === load) {
        this.webDavConnectionState = 'failed';
        this.projectFolderError = (error as Error).message;
      }
      return false;
    }
  }

  private cloudPickerDisabled(): boolean {
    return this.locked() || this.cloudLoading || this.webDavConnectionState === 'loading' ||
      this.projectFolders.length >= MAX_PROJECT_SHARED_FOLDERS;
  }

  private async openCloudPicker(): Promise<void> {
    if (this.cloudPickerDisabled()) { return; }
    this.projectFolderError = '';
    if (this.webDavConnectionState === 'failed' && !await this.loadWebDavConnections()) { return; }
    if (this.locked()) { return; }
    if (this.webDavConnections.length === 0) {
      this.configureWebDavOnDismiss = true;
      this.projectEditing = false;
    } else if (this.webDavConnections.length === 1) { this.openCloudConnection(this.webDavConnections[0]); }
    else { this.choosingCloudConnection = true; }
  }

  private projectSheetDisappeared(): void {
    this.onProjectSheetVisibility(false);
    if (this.guideSheet === 'new-project' && !this.configureWebDavOnDismiss) { this.onGuideSheetHandled(true); }
    if (!this.configureWebDavOnDismiss) { return; }
    this.configureWebDavOnDismiss = false;
    const load = this.projectConnectionLoad;
    this.onConfigureWebDav(() => {
      if (!this.mounted || this.projectEditing || this.projectConnectionLoad !== load) { return; }
      this.projectEditing = true;
      this.loadWebDavConnections();
    });
  }

  private async openCloudConnection(connection: WebDavSettings): Promise<void> {
    if (this.locked() || this.cloudLoading) { return; }
    const pending = new Cancellation();
    this.cloudRequest = pending;
    this.cloudLoading = true;
    this.projectFolderError = '';
    try {
      const root = await webDavShareRoot(connection.id);
      if (!this.projectEditing || this.cloudRequest !== pending) { return; }
      this.cloudConnectionId = root.id;
      connection.grantId = root.id;
      this.choosingCloudConnection = false;
      await this.browseCloud([{ name: connection.name, uri: root.directory, kind: 'directory' }]);
    } catch (error) {
      if (this.cloudRequest === pending) { this.projectFolderError = (error as Error).message; }
    } finally {
      if (this.cloudRequest === pending) { this.cloudLoading = false; }
    }
  }

  private async browseCloud(path: WebDavDirectoryEntry[]): Promise<void> {
    this.cloudRequest?.cancel();
    const request = new Cancellation();
    this.cloudRequest = request;
    this.cloudPath = path;
    this.cloudEntries = [];
    this.cloudListed = false;
    this.cloudLoading = true;
    this.projectFolderError = '';
    try {
      const entries = await listWebDavDirectory(this.cloudConnectionId, path[path.length - 1].uri, request);
      if (this.cloudRequest !== request) { return; }
      this.cloudEntries = entries.filter((entry) => entry.kind === 'directory');
      this.cloudListed = true;
    } catch (error) {
      if (this.cloudRequest === request) { this.projectFolderError = (error as Error).message; }
    } finally {
      if (this.cloudRequest === request) { this.cloudLoading = false; }
    }
  }

  private closeCloudPicker(): void {
    const request = this.cloudRequest;
    this.cloudRequest = undefined;
    request?.cancel();
    this.cloudPath = []; this.cloudEntries = []; this.cloudListed = false; this.cloudLoading = false;
    this.choosingCloudConnection = false;
    this.projectFolderError = '';
  }

  private projectEditorChanged(): void { if (!this.projectEditing) { this.closeCloudPicker(); } }

  private cloudFolderAdded(): boolean {
    const current = this.cloudPath[this.cloudPath.length - 1];
    return current !== undefined && this.projectFolders.some((folder) =>
      folder.uri === current.uri && folder.webDavConnectionId === this.cloudConnectionId);
  }

  private cloudBack(): void {
    if (this.cloudPath.length > 1) { this.browseCloud(this.cloudPath.slice(0, -1)); return; }
    this.closeCloudPicker();
    this.choosingCloudConnection = this.webDavConnections.length > 1;
  }

  private projectFolderSource(folder: SharedFolder): string {
    if (folder.webDavConnectionId === undefined) { return t('本地文件夹'); }
    return this.webDavConnections.find((connection) => connection.grantId === folder.webDavConnectionId)?.name || t('WebDAV');
  }

  private selectCloudFolder(): void {
    if (!this.cloudListed || !this.cloudPath.length || this.locked()) { return; }
    const chosen = this.cloudPath[this.cloudPath.length - 1];
    if (this.cloudFolderAdded()) { return; }
    if (this.projectFolders.length >= MAX_PROJECT_SHARED_FOLDERS) { return; }
    const name = this.cloudPath.length === 1 ? t('WebDAV 根目录') : chosen.name;
    this.projectFolders = this.projectFolders.concat({
      id: util.generateRandomUUID(), name: uniqueSharedFolderName(name, this.projectFolders),
      uri: chosen.uri, addedAt: Date.now(), webDavConnectionId: this.cloudConnectionId
    });
    this.closeCloudPicker();
  }

  private async addProjectFolders(): Promise<void> {
    if (this.locked()) { return; }
    if (this.projectFolders.length >= MAX_PROJECT_SHARED_FOLDERS) {
      this.projectFolderError = t('每个项目最多添加 {0} 个共享文件夹。', [MAX_PROJECT_SHARED_FOLDERS]); return;
    }
    if (!ProjectFolderAccess.canSelectFolders() || !ProjectFolderAccess.supported()) {
      this.projectFolderError = t('当前设备不支持项目共享文件夹。'); return;
    }
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    try {
      const options = new picker.DocumentSelectOptions();
      options.selectMode = picker.DocumentSelectMode.FOLDER;
      options.maxSelectNumber = 1;
      const uris = await new picker.DocumentViewPicker(context).select(options);
      let next = this.projectFolders.slice();
      for (const uri of uris) {
        if (!uri.startsWith('file://') || next.some((item: SharedFolder) => item.uri === uri)) { continue; }
        const base = sharedFolderNameFromUri(uri);
        next = next.concat({ id: util.generateRandomUUID(), name: uniqueSharedFolderName(base, next),
          uri: uri.replace(/\/+$/, ''), addedAt: Date.now() });
      }
      this.projectFolders = next; this.projectFolderError = '';
    } catch (error) {
      this.projectFolderError = t('无法选择文件夹：') + (error as Error).message;
    }
  }
  private removeProjectFolder(id: string): void {
    this.projectFolders = this.projectFolders.filter((item: SharedFolder) => item.id !== id);
  }

  @Builder
  projectFolderRow(folder: SharedFolder) {
    Row({ space: Space.md }) {
      SymbolGlyph(folder.webDavConnectionId === undefined ? $r('sys.symbol.folder') : $r('sys.symbol.cloud'))
        .fontSize(20).fontColor([this.appearance.accent]).width(28).accessibilityLevel('no')
      Column({ space: 2 }) {
        Text(folder.name).fontFamily(this.appearance.fontFamily).fontSize(Font.body).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor($r('app.color.text_primary'))
        Text(this.projectFolderSource(folder)).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontFamily(this.appearance.fontFamily).fontSize(Font.caption).fontColor($r('app.color.text_tertiary'))
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Button(t('移除')).fontFamily(this.appearance.fontFamily).id('project-remove-folder-' + folder.id)
        .attributeModifier(Btn.textSmall).constraintSize({ minHeight: 44 }).accessibilityText(t('移除') + ' ' + folder.name)
        .enabled(!this.locked()).onClick(() => this.removeProjectFolder(folder.id))
    }.width('100%').constraintSize({ minHeight: 60 }).padding({ left: Space.lg, right: Space.md, top: 6, bottom: 6 })
  }

  @Builder
  cloudConnectionPicker() {
    Column() {
      Row({ space: Space.md }) {
        IconButton({ chevron: 'left', label: t('返回项目'), compId: 'project-cloud-connection-back',
          onTap: () => this.closeCloudPicker() })
      }.width('100%').padding({ left: Space.md, right: Space.lg, bottom: Space.sm })
      Scroll() {
        Column({ space: Space.md }) {
          GroupCard() {
            Column() {
              ForEach(this.webDavConnections, (connection: WebDavSettings, index: number) => {
                if (index > 0) { rowDivider() }
                NavRow({ title: connection.name, subtitle: connection.username + ' · ' + connection.directory,
                  icon: $r('sys.symbol.cloud'), compId: 'project-cloud-connection-' + index,
                  disabled: this.cloudLoading, onTap: () => this.openCloudConnection(connection) })
              }, (connection: WebDavSettings) => connection.id)
            }
          }
          if (this.projectFolderError) { noticeBanner({ appearance: this.appearance, text: this.projectFolderError }) }
        }.width('100%').padding({ left: Space.lg, right: Space.lg, bottom: Space.lg })
      }.width('100%').layoutWeight(1).align(Alignment.Top)
    }.width('100%').height('100%')
  }

  @Builder
  cloudFolderPicker() {
    Column() {
      Row({ space: Space.md }) {
        IconButton({ chevron: 'left', compId: 'project-cloud-back',
          label: this.cloudPath.length > 1 ? t('上一级') : this.webDavConnections.length > 1 ? t('返回连接列表') : t('返回项目'),
          onTap: () => this.cloudBack() })
        Column({ space: 3 }) {
          Text(this.cloudPath[this.cloudPath.length - 1]?.name || t('WebDAV 根目录'))
            .fontFamily(this.appearance.fontFamily).fontSize(Font.body).fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.cloudPath.length > 1) {
            Text(this.cloudPath.slice(0, -1).map((entry: WebDavDirectoryEntry) => entry.name).join(' / '))
              .fontFamily(this.appearance.fontFamily).fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Button(t('取消')).attributeModifier(Btn.textSmall).constraintSize({ minHeight: 44 }).onClick(() => this.closeCloudPicker())
      }.width('100%').padding({ left: Space.md, right: Space.lg, bottom: Space.sm })
      Scroll() {
        Column({ space: Space.md }) {
          if (this.cloudLoading) {
            Row({ space: Space.sm }) {
              ShuffleLoader({ diameter: 20, label: t('正在读取云端目录…') })
              Text(t('正在读取云端目录…')).fontFamily(this.appearance.fontFamily).fontSize(Font.small)
                .fontColor($r('app.color.text_secondary'))
            }.width('100%').justifyContent(FlexAlign.Center).padding(Space.xl).transition(Motion.loadingExit)
          } else if (this.projectFolderError) {
            noticeBanner({ appearance: this.appearance, text: this.projectFolderError, actionLabel: t('重试'),
              actionId: 'project-cloud-retry',
              onAction: () => this.browseCloud(this.cloudPath.slice()) })
          } else if (this.cloudEntries.length === 0) {
            emptyState({ appearance: this.appearance, icon: $r('sys.symbol.folder'), title: t('没有子文件夹'),
              caption: t('可以将当前文件夹添加到项目。'), transition: Motion.contentEnter })
          } else {
            GroupCard() {
              Column() {
                ForEach(this.cloudEntries, (entry: WebDavDirectoryEntry, index: number) => {
                  if (index > 0) { rowDivider() }
                  NavRow({ title: entry.name, icon: $r('sys.symbol.folder'), compId: 'project-cloud-folder-' + index,
                    onTap: () => this.browseCloud(this.cloudPath.concat(entry)) })
                }, (entry: WebDavDirectoryEntry) => entry.uri)
              }.transition(Motion.contentEnter)
            }
          }
        }.width('100%').padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.lg })
      }.width('100%').layoutWeight(1).align(Alignment.Top)
      BottomBar({ sheet: true }) {
        Button(this.cloudFolderAdded() ? t('已添加到项目') : t('添加当前文件夹')).id('project-cloud-select')
          .attributeModifier(Btn.primary).width('100%')
          .enabled(this.cloudListed && !this.cloudFolderAdded() && !this.app.sharedBusy).onClick(() => this.selectCloudFolder())
      }
    }.width('100%').height('100%')
  }

  @Builder
  projectEditor() {
    if (this.cloudPath.length > 0) {
      this.cloudFolderPicker()
    } else if (this.choosingCloudConnection) {
      this.cloudConnectionPicker()
    } else {
      Column() {
        Scroll() {
          Column() {
            sectionHeading({ appearance: this.appearance, title: t('项目信息') })
            GroupCard() {
              Column({ space: Space.sm }) {
                Text(t('项目名称')).fontFamily(this.appearance.fontFamily).fontSize(Font.small)
                  .fontColor($r('app.color.text_secondary')).width('100%')
                TextInput({ text: this.projectName, placeholder: t('项目名称') }).id('project-name').maxLength(80)
                  .attributeModifier(Styles.input).accessibilityText(t('项目名称'))
                  .onChange((value: string) => { this.projectName = value; })
                Text(t('项目说明与约定（可选）')).fontFamily(this.appearance.fontFamily).fontSize(Font.small)
                  .fontColor($r('app.color.text_secondary')).width('100%').margin({ top: Space.xs })
                TextArea({ text: this.projectInstructions }).fontFamily(this.appearance.fontFamily).id('project-instructions')
                  .fontSize(Font.body).height(92).maxLength(16000).borderRadius(Radius.sm)
                  .backgroundColor($r('app.color.surface_variant')).fontColor($r('app.color.text_primary'))
                  .accessibilityText(t('项目说明与约定（可选）'))
                  .onChange((value: string) => { this.projectInstructions = value; })
              }.width('100%').padding(Space.md)
            }
            sectionHeading({ appearance: this.appearance, title: t('共享文件夹'),
              caption: this.webDavConnections.length > 0 || this.projectFolders.some((folder) => folder.webDavConnectionId !== undefined) ?
                t('云端文件夹仅对本项目开放，写入遵循会话的工具审批设置。') : t('项目内的会话可以读写这些文件夹。') })
            GroupCard() {
              Column() {
                ForEach(this.projectFolders, (folder: SharedFolder) => {
                  this.projectFolderRow(folder)
                  rowDivider()
                }, (folder: SharedFolder) => folder.id)
                NavRow({ title: t('添加本地文件夹'), icon: $r('sys.symbol.folder_badge_plus'), compId: 'project-add-folder',
                  disabled: this.locked() || this.projectFolders.length >= MAX_PROJECT_SHARED_FOLDERS, onTap: () => this.addProjectFolders() })
                rowDivider()
                NavRow({ title: this.cloudLoading ? t('正在读取云端目录…') : t('添加 WebDAV'),
                  subtitle: this.webDavConnectionState === 'ready' && this.webDavConnections.length === 0 ? t('未配置 WebDAV') : '',
                  icon: $r('sys.symbol.cloud'), compId: 'project-add-cloud-folder',
                  disabled: this.cloudPickerDisabled(), onTap: () => this.openCloudPicker() })
              }
            }
            if (this.projectFolders.length >= MAX_PROJECT_SHARED_FOLDERS) {
              Text(t('每个项目最多添加 {0} 个共享文件夹。', [MAX_PROJECT_SHARED_FOLDERS]))
                .fontFamily(this.appearance.fontFamily).fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
                .width('100%').margin({ top: Space.sm })
            }
            if (this.projectFolderError.length > 0) {
              noticeBanner({ appearance: this.appearance, text: this.projectFolderError, margin: { top: Space.sm } })
            }
            if (this.app.error) { noticeBanner({ appearance: this.appearance, text: this.app.error, margin: { top: Space.sm } }) }
          }.width('100%').padding({ left: Space.lg, right: Space.lg, bottom: Space.lg })
        }.width('100%').layoutWeight(1).align(Alignment.Top)
        BottomBar({ sheet: true }) {
          Button(t('保存')).fontFamily(this.appearance.fontFamily).id('project-save').attributeModifier(Btn.primary).width('100%')
            .enabled(!this.app.sharedBusy && !this.app.saveError && this.projectName.trim().length > 0)
            .onClick(async () => {
              const creating = !this.projectId;
              if (await this.app.saveProject(this.projectName, this.projectInstructions, this.projectId || undefined, this.projectFolders)) {
                const id = this.projectId || this.app.active.projectId || '';
                // A newly created project must be visible even when launched from search or archives.
                if (creating) { this.updateQuery(''); this.setScope(false, null); }
                this.collapsedProjects = this.collapsedProjects.filter((item) => item !== id);
                this.projectEditing = false;
              }
            })
        }
      }.width('100%').height('100%')
    }
  }

  private sections(): ThreadSection[] { return this.grouped().sections; }

  private grouped(): ThreadSections {
    const threads = this.app.filteredThreads(this.query, this.archived);
    const projects = this.app.projects;
    const scope = this.projectFilter;
    const hideEmpty = !!this.query.trim() || this.archived || !!this.historyFilter;
    const revision = this.searchOpen ? this.app.historyStatusRevision : -1;
    const cached = this.sectionCache;
    if (cached && cached.threads === threads && cached.projects === projects && cached.scope === scope &&
      cached.filter === this.historyFilter && cached.revision === revision && cached.hideEmpty === hideEmpty) { return cached; }
    const result = projects.map((project) => new ThreadSection(project.id, project.name));
    const imported = new ThreadSection(DEEPSEEK_IMPORT_GROUP, t('导入的会话'));
    const ordinary = new ThreadSection('', t('普通聊天'));
    result.push(imported, ordinary);
    const byId = new Map<string, ThreadSection>();
    const projectIds = new Set(projects.map(project => project.id));
    let drafts = 0;
    let pinned = 0;
    let queued = 0;
    for (const section of result) { byId.set(section.id, section); }
    for (const thread of threads) {
      const section = byId.get(this.threadProject(thread, projectIds)) || ordinary;
      if (scope !== null && section.id !== scope) { continue; }
      if (this.searchOpen) {
        if (thread.hasDraft) { drafts++; }
        if (thread.pinned) { pinned++; }
        if (thread.pendingInputs.length) { queued++; }
      }
      if (!this.matchesFilter(thread)) { continue; }
      section.positions.set(thread.id, section.threads.length);
      section.threads.push(thread);
    }
    const sections = result.filter((section) => (scope === null || section.id === scope) &&
      ((!hideEmpty && section.id !== DEEPSEEK_IMPORT_GROUP) || section.threads.length > 0));
    this.sectionCache = { threads: threads, projects: projects, scope: scope, hideEmpty: hideEmpty, sections: sections, byId: byId,
      filter: this.historyFilter, revision: revision, drafts: drafts, pinned: pinned, queued: queued };
    return this.sectionCache;
  }

  @Builder
  projectActions(id: string) {
    Menu() {
      if (this.desktop && !this.archived) {
        MenuItem(materialMenuContent({ label: t('在此项目中新建对话'), icon: $r('sys.symbol.wave_bubble_badge_plus') }))
          .enabled(!this.locked()).onClick(() => this.onNewChat(id))
      }
      MenuItem(materialMenuContent({ label: t('项目文件'), icon: $r('sys.symbol.folder') }))
        .onClick(async () => { if (await this.app.openProject(id)) { this.onFiles(); } })
      MenuItem(materialMenuContent({ label: t('编辑项目'), icon: $r('sys.symbol.square_and_pencil') }))
        .onClick(() => this.editProject(id))
    }
  }

  @Builder
  scopeMenu() {
    Menu() {
      MenuItem(materialMenuContent({ label: t('对话'), selected: !this.archived }))
        .id('active-threads').onClick(() => this.setScope(false, this.projectFilter))
      MenuItem(materialMenuContent({ label: this.workbench ?
        t('已归档 · {0}', [this.app.filteredThreads('', true).length]) : t('已归档'), selected: this.archived }))
        .id('archived-threads').onClick(() => this.setScope(true, this.projectFilter))
      MenuItemGroup() {
        MenuItem(materialMenuContent({ label: t('全部项目'), selected: this.projectFilter === null }))
          .id('threads-all-projects').onClick(() => this.setScope(this.archived, null))
        MenuItem(materialMenuContent({ label: t('普通聊天'), selected: this.projectFilter === '' }))
          .id('threads-ordinary').onClick(() => this.setScope(this.archived, ''))
        if (this.app.threads.some(thread => thread.importSource === 'deepseek')) {
          MenuItem(materialMenuContent({ label: t('导入的会话'), selected: this.projectFilter === DEEPSEEK_IMPORT_GROUP }))
            .id('threads-imported').onClick(() => this.setScope(this.archived, DEEPSEEK_IMPORT_GROUP))
        }
        ForEach(this.app.projects, (project: ProjectData) => {
          MenuItem(materialMenuContent({ label: project.name, selected: this.projectFilter === project.id }))
            .id('threads-project-' + project.id).onClick(() => this.setScope(this.archived, project.id))
        }, (project: ProjectData) => project.id)
      }
      MenuItemGroup() {
        MenuItem({ content: t('多选'), symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.checkmark_circle')) })
          .id('thread-selection-mode').enabled(this.filtered().length > 0)
          .onClick(() => { this.selecting = true; })
        MenuItem({ content: t('新建项目'), symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.folder_badge_plus')) })
          .id('project-create').enabled(!this.app.sharedBusy && !this.app.saveError)
          .onClick(() => this.editProject())
        MenuItem({ content: this.importingDeepSeek ? t('正在导入 DeepSeek 会话…') : t('导入 DeepSeek 会话'),
          symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.square_and_arrow_down')) })
          .id('import-deepseek-sessions').enabled(!this.importingDeepSeek && !this.app.sharedBusy && !this.app.saveError)
          .onClick(() => this.openDeepSeekImport())
      }
    }
  }

  private searchHeight(): number { return this.desktop ? 36 : 44; }

  @Builder
  searchControl() {
    searchPill({ appearance: this.appearance, ui: this.getUIContext(),
      open: this.searchOpen, diameter: this.searchHeight(), expandedWidth: this.toolbarWidth, disabled: this.locked(),
      label: t('搜索对话'), value: this.query, pillId: 'thread-search-pill', toggleId: 'thread-search-toggle',
      inputId: 'search-threads', closeId: 'close-thread-search', onOpen: () => this.searchRequested(),
      onClose: () => this.closeSearch(), onChange: (value: string) => this.searchInputChanged(value) })
  }

  @Builder
  filterChip(filter: HistoryFilter, label: string, icon: Resource, count: () => number) {
    Button({ type: ButtonType.Capsule }) {
      Row({ space: 5 }) {
        SymbolGlyph(icon).fontSize(13).fontColor([this.historyFilter === filter ? this.appearance.accent : $r('app.color.text_secondary')])
        Text(label).fontFamily(this.appearance.fontFamily).fontSize(13).maxLines(1)
          .fontWeight(this.historyFilter === filter ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(this.historyFilter === filter ? this.appearance.accent : $r('app.color.text_primary'))
        Text(count().toString()).fontSize(12).fontColor(this.historyFilter === filter ? this.appearance.accent : $r('app.color.text_secondary'))
      }
    }.id('history-filter-' + filter).height(32).padding({ left: 10, right: 10 })
      .responseRegion({ x: 0, y: -4, width: '100%', height: 40 })
      .backgroundColor(this.historyFilter === filter ? gradientColor(this.appearance.accent, 0.12) : $r('app.color.surface'))
      .animation(this.appearance.effectStrength > 0 ? { duration: Motion.fast, curve: Motion.standard } : null)
      .accessibilitySelected(this.historyFilter === filter).accessibilityText(label + ' ' + count())
      .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
      .onClick(() => this.toggleFilter(filter))
  }

  @Builder
  searchFilters() {
    Scroll() {
      Row({ space: Space.sm }) {
        if (this.archived) { this.activeScope(true) }
        if (this.projectFilter !== null) { this.activeScope(false) }
        if (this.searchOpen && !this.selecting) {
          if (this.grouped().drafts || this.historyFilter === 'draft') {
            this.filterChip('draft', t('草稿'), $r('sys.symbol.pencil_tip'), () => this.grouped().drafts)
          }
          if (this.grouped().pinned || this.historyFilter === 'pinned') {
            this.filterChip('pinned', t('已置顶'), $r('sys.symbol.pin_fill'), () => this.grouped().pinned)
          }
          if (this.grouped().queued || this.historyFilter === 'queued') {
            this.filterChip('queued', t('待发送'), $r('sys.symbol.clock'), () => this.grouped().queued)
          }
        }
      }
    }.width('100%').height(40).align(Alignment.Start).scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring)
      .transition(this.appearance.effectStrength > 0 ? Motion.rise(0, -5) : TransitionEffect.IDENTITY)
  }

  @Builder
  historyToolbar() {
    if (this.selecting) {
      Row({ space: Space.sm }) {
        Text(t('已选中 {0} 个会话', [this.selectedIds.size])).fontFamily(this.appearance.fontFamily).id('thread-selection-count')
          .fontSize(Font.small).fontColor($r('app.color.text_secondary')).layoutWeight(1)
        IconButton({ icon: $r('sys.symbol.xmark'), label: t('取消'), compId: 'thread-selection-cancel', diameter: this.searchHeight(),
          iconSize: 17, onTap: () => this.endSelection() })
      }.width('100%').height(this.searchHeight())
    } else {
      Stack({ alignContent: Alignment.Start }) {
        Row() {
          if (this.desktop) { Blank().width(this.searchHeight() + 4) }
          else { Blank().layoutWeight(1) }
          IconButton({ icon: $r('sys.symbol.square_grid_2x2'), label: t('生活看板'), compId: 'open-life-panels',
            diameter: this.searchHeight(), iconSize: 19, disabled: !this.app.ready, onTap: this.onLifePanels })
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.list_bullet')).fontSize(18)
              .fontColor([this.archived || this.projectFilter !== null ? this.appearance.accent : $r('app.color.text_secondary')])
          }.id('thread-scope-menu').width(this.searchHeight()).height(this.searchHeight())
            .backgroundColor(this.archived || this.projectFilter !== null ? this.appearance.accentContainer : Color.Transparent)
            .accessibilityText(t('筛选对话')).enabled(!this.locked()).bindTips(t('筛选对话'), { appearingTime: 500 })
            .hoverEffect(HoverEffect.Highlight).clickEffect(this.appearance.effectStrength > 0 ? Motion.pressSmall : null)
            .bindMenu(this.scopeMenu, { systemMaterial: this.appearance.menu, mask: false })
          if (this.desktop) {
            Button({ type: ButtonType.Normal }) {
              Row({ space: 6 }) {
                AnimatedIcon({ iconName: 'newChat', iconSize: 17, tint: this.appearance.accent,
                  interacting: this.overNewChat && !this.locked() })
                Text(t('新建对话')).fontFamily(this.appearance.fontFamily).fontWeight(FontWeight.Medium)
                  .fontColor(this.appearance.accent).fontSize(14).minFontSize(11).maxFontSize(14)
                  .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
              }.accessibilityLevel('no-hide-descendants')
            }.id('workbench-new-chat').layoutWeight(1).height(34).padding({ left: 6, right: 6 }).margin({ left: 6 })
              .borderRadius(Radius.md).backgroundColor(gradientColor(this.appearance.accent, this.overNewChat ? 0.14 : 0.08))
              .animation(this.appearance.effectStrength > 0 ? { duration: Motion.desktop, curve: Motion.standard } : null)
              .hoverEffect(HoverEffect.None).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
              .accessibilityText(t('新建对话') + ' · Ctrl+N').bindTips(t('新建对话') + ' · Ctrl+N', { appearingTime: 500 })
              .enabled(!this.locked()).onHover((over: boolean) => { this.overNewChat = over; })
              .onClick(() => this.createNewChat())
          }
        }.width('100%').height(this.searchHeight()).enabled(!this.searchOpen)
          .accessibilityLevel(this.searchOpen ? 'no-hide-descendants' : 'auto')
        this.searchControl()
      }.width('100%').height(this.searchHeight())
        .onAreaChange((_oldArea: Area, area: Area) => { this.toolbarWidth = Math.max(this.searchHeight(), Number(area.width)); })
        .bindSheet($$this.deepSeekImportOpen, this.deepSeekImportSheet(), { radius: Radius.sheet, title: { title: t('导入 DeepSeek 会话') },
          height: SheetSize.FIT_CONTENT, preferType: this.desktop ? SheetType.CENTER : SheetType.BOTTOM,
          dragBar: !this.desktop, keyboardAvoidMode: SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE,
          systemMaterial: this.appearance.surface, onWillAppear: () => this.onProjectSheetVisibility(true),
          onDisappear: () => this.deepSeekSheetClosed() })
    }
  }

  @Builder
  sectionHeader(id: string) {
    Row({ space: 2 }) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: 7 }) {
          Stack({ alignContent: Alignment.Center }) {
            if (this.workbench) {
              SymbolGlyph($r('sys.symbol.folder')).fontSize(18).fontColor([$r('app.color.text_tertiary')])
            } else {
              SymbolGlyph(id ? $r('sys.symbol.folder') : $r('sys.symbol.text_bubble_left_2')).fontSize(17)
                .fontColor([id ? $r('app.color.model_text_ink') : this.appearance.accent])
            }
          }.width(24).height(24)
            .backgroundColor(this.workbench ? Color.Transparent : id ? $r('app.color.model_text_fill') : this.appearance.accentContainer)
            .borderRadius(8)
          Text(this.sectionTitle(id)).fontFamily(this.appearance.fontFamily).fontSize(14).fontWeight(FontWeight.Medium).maxLines(1).layoutWeight(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .fontColor((this.app.active.projectId || (this.app.active.importSource === 'deepseek' ? DEEPSEEK_IMPORT_GROUP : '')) === id ?
              this.appearance.accent : $r('app.color.text_secondary'))
          if (this.desktop || !this.workbench) {
            chevronGlyph({ pointing: 'down', angle: this.groupOpen(id) ? 0 : -90,
              animation: { duration: this.appearance.effectStrength > 0 ? Motion.medium : 0, curve: Motion.standard } })
          }
        }.width('100%')
      }.fontFamily(this.appearance.fontFamily).id('project-group-' + (id || 'ordinary')).layoutWeight(1).height((this.desktop ? 36 : 38)).padding({ right: 4 })
        .backgroundColor(Color.Transparent).borderRadius(10)
        .hoverEffect(HoverEffect.Highlight).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
        .onClick(() => this.toggleGroup(id))
        .accessibilityText(this.sectionTitle(id) + '，' + (this.groupOpen(id) ? t('收起') : t('展开')))
      if (!this.selecting && id !== DEEPSEEK_IMPORT_GROUP) {
        if (this.desktop && id && !this.archived) {
          Button({ type: ButtonType.Normal }) {
            SymbolGlyph($r('sys.symbol.wave_bubble_badge_plus')).fontSize(16).fontColor([$r('app.color.text_secondary')]).accessibilityLevel('no')
          }.id('pc-new-chat-in-' + id).width(ROW_MENU_SIZE).height(ROW_MENU_SIZE).padding(0).borderRadius(8)
            .backgroundColor(Color.Transparent).enabled(!this.locked())
            .hoverEffect(this.locked() ? HoverEffect.None : HoverEffect.Highlight)
            .clickEffect(!this.locked() && this.appearance.effectStrength > 0 ? Motion.press : null)
            .accessibilityText(t('在此项目中新建对话') + ' · ' + this.sectionTitle(id))
            .bindTips(t('在此项目中新建对话'), { appearingTime: 550 })
            .onClick(() => this.onNewChat(id))
        }
        if (id) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.ellipsis_circle')).fontSize(16).fontColor([$r('app.color.text_tertiary')]).accessibilityLevel('no')
          }.fontFamily(this.appearance.fontFamily).id('project-actions-' + id)
            .width(ROW_MENU_SIZE).height(ROW_MENU_SIZE).backgroundColor(Color.Transparent)
            .hoverEffect(HoverEffect.Highlight).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
            .accessibilityText(t('项目操作') + ' · ' + this.sectionTitle(id)).enabled(!this.app.sharedBusy && !this.app.saveError)
            .bindTips(t('项目操作'), { appearingTime: 550 })
            .bindMenu(this.projectActions(id), { systemMaterial: this.appearance.menu, mask: false })
        }
      }
    }.width('100%').padding({ top: 2, right: ROW_MENU_RIGHT_INSET }).backgroundColor($r('app.color.page_background'))
  }

  build() {
    Column() {
      if (this.active) { this.listContent() }
    }.width('100%').height('100%')
  }

  @Builder
  remoteHistoryTitle() {
    Text(t('远端会话')).fontFamily(this.appearance.fontFamily).fontSize(Font.caption)
      .fontColor($r('app.color.text_secondary')).padding({ left: Space.sm, bottom: Space.xs, top: Space.sm })
  }

  private remoteRows(): CollaborationHistoryEntry[] {
    if (this.selecting || this.archived || this.projectFilter !== null || this.historyFilter) { return []; }
    const query = this.query.trim().toLowerCase();
    return this.remoteHistory.filter((entry) => !query ||
      (entry.title + ' ' + entry.deviceName).toLowerCase().includes(query));
  }

  @Builder
  remoteHistoryMenu(id: string) {
    Menu() {
      MenuItem({ content: t('从本机历史移除') }).onClick(() => this.onRemoveRemote(id))
    }
  }

  @Builder
  remoteHistoryRow(entry: CollaborationHistoryEntry) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: Space.sm }) {
        SymbolGlyph(deviceFormIcon(entry.form)).fontSize(17)
          .fontColor([this.remoteSelected === entry.id ? this.appearance.accent : $r('app.color.text_secondary')])
          .accessibilityLevel('no')
        Column({ space: 2 }) {
          Text(entry.title).fontFamily(this.appearance.fontFamily).fontSize(Font.small)
            .fontColor($r('app.color.text_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(entry.deviceName).fontFamily(this.appearance.fontFamily).fontSize(Font.caption)
            .fontColor($r('app.color.text_tertiary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      }.width('100%').padding({ left: Space.sm, right: Space.sm })
    }.id('remote-thread-' + entry.id).height(this.desktop ? 44 : 50).width('100%').borderRadius(Radius.md)
      .backgroundColor(this.remoteMenuThread === entry.id ? $r('app.color.surface') :
        this.remoteSelected === entry.id ? this.appearance.accentContainer : Color.Transparent)
      .shadow(this.remoteMenuThread === entry.id ? ShadowStyle.OUTER_DEFAULT_SM : undefined)
      .padding(0).hoverEffect(HoverEffect.Highlight)
      .onClick(() => { this.closeSearch(); this.onRemoteSelected(entry); })
      .gesture(LongPressGesture().onAction(() => { this.remoteMenuThread = entry.id; }))
      .bindContextMenu(this.remoteMenuThread === entry.id, this.remoteHistoryMenu(entry.id), {
        systemMaterial: this.appearance.menu, mask: false,
        onDisappear: () => { if (this.remoteMenuThread === entry.id) { this.remoteMenuThread = ''; } }
      })
  }

  private showFloatingNewChat(): boolean { return !IS_PC && !this.selecting && !this.searchOpen; }

  private createNewChat(): void {
    this.onNewChat(this.projectFilter === null && this.workbench ? this.app.activeProject?.id :
      this.projectFilter === DEEPSEEK_IMPORT_GROUP ? undefined : this.projectFilter || undefined);
  }

  private updateHistoryTopFade(): void {
    const offset = this.historyScroller.currentOffset().yOffset;
    this.historyTopFade = Math.min(1, Math.max(0, offset / HISTORY_TOP_FADE_HEIGHT));
  }

  @Builder
  newChatButtonContent(color: ResourceColor) {
    Row({ space: Space.sm }) {
      AnimatedIcon({ iconName: 'newChat', iconSize: 22, tint: color })
      Text(t('新建')).fontFamily(this.appearance.fontFamily).fontSize(Font.body).fontWeight(FontWeight.Medium)
        .fontColor(color)
    }.padding({ left: Space.lg, right: Space.lg })
  }

  @Builder
  newChatButton() {
    if (this.appearance.materialEnabled && this.appearance.control !== undefined) {
      // Toggle supports native material in the drawer and exposes this action as a button.
      Toggle({ type: ToggleType.Button, isOn: false }) {
        this.newChatButtonContent($r('sys.color.font_primary'))
      }.id('workbench-new-chat-material').height(52).constraintSize({ minWidth: 140 }).margin({ bottom: Space.sm })
        .padding(0).borderRadius(26).backgroundColor(Color.Transparent).selectedColor(Color.Transparent)
        .attributeModifier(systemMaterialAttribute<ToggleAttribute>(this.appearance.control))
        .enabled(!this.locked()).accessibilityText(t('新建对话')).accessibilityRole(AccessibilityRoleType.BUTTON)
        .onClick(() => this.createNewChat())
    } else {
      Button({ type: ButtonType.Capsule }) {
        this.newChatButtonContent($r('app.color.text_primary'))
      }.id('workbench-new-chat').height(52).constraintSize({ minWidth: 140 }).margin({ bottom: Space.sm })
        .backgroundColor($r('app.color.surface'))
        .shadow({ radius: 20, offsetY: 6, color: '#1A000000' }).enabled(!this.locked()).accessibilityText(t('新建对话'))
        .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
        .onClick(() => this.createNewChat())
    }
  }

  @Builder
  historyFade(direction: GradientDirection, height: number) {
    Column().width('100%').height(height)
      .position(direction === GradientDirection.Top ? { left: 0, top: 0 } : { left: 0, bottom: 0 })
      .linearGradient({ direction: direction, colors: [
        [gradientColor($r('app.color.page_background'), 0), 0],
        [gradientColor($r('app.color.page_background'), 0.16), 0.28],
        [gradientColor($r('app.color.page_background'), 0.82), 0.75],
        [$r('app.color.page_background'), 1]
      ] })
      .opacity(direction === GradientDirection.Top ? this.historyTopFade : 1)
      .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
  }

  @Builder
  historyItems() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (this.sections().length === 0 && this.remoteRows().length === 0) {
        Column({ space: Space.sm }) {
          if (this.query.trim() && this.app.searchingHistories) {
            LoadingProgress().width(24).height(24).color(this.appearance.accent)
          } else {
            SymbolGlyph(this.query.trim().length > 0 ? $r('sys.symbol.magnifyingglass') : $r('sys.symbol.ellipsis_message'))
              .fontSize(32).fontColor([$r('app.color.text_tertiary')])
            Text(this.query.trim().length > 0 || this.historyFilter ? t("没有匹配的对话") : this.archived ? t("没有归档的对话") : t("还没有对话")).fontFamily(this.appearance.fontFamily)
              .fontSize(Font.small).fontColor($r('app.color.text_secondary'))
          }
        }.height('100%').width('100%').justifyContent(FlexAlign.Center)
      } else {
        List({ space: 6, scroller: this.historyScroller }) {
          if (this.remoteRows().length > 0) {
            ListItemGroup({ header: this.remoteHistoryTitle, space: 2 }) {
              ForEach(this.remoteRows(), (entry: CollaborationHistoryEntry) => {
                ListItem() { this.remoteHistoryRow(entry) }
              }, (entry: CollaborationHistoryEntry) => entry.id + ':' + entry.title + ':' + entry.deviceName + ':' + (entry.form || ''))
            }
          }
          // Retained ForEach nodes may capture IDs, never a derived section/array snapshot.
          ForEach(this.sections().map((section) => section.id),
            (id: string) => {
              ListItemGroup({ header: this.sectionHeader(id), space: 0 }) {
                if (this.groupOpen(id)) {
                  ForEach(this.sectionThreads(id).slice(0, this.visibleCount(id)), (thread: ThreadViewModel) => {
                    ListItem() { ThreadRow({ thread: thread, app: this.app, current: !this.remoteSelected && this.selectedSection === '' && this.app.active.id === thread.id,
                      navigationLocked: !this.app.canNavigate, running: this.app.runningThreadIds.includes(thread.id),
                      historyFilter: this.historyFilter,
                      workbench: this.workbench, desktop: this.desktop, query: this.query, onSelected: () => { this.closeSearch(); this.onSelected(); },
                      searchExcerpt: this.app.threadSearchMatch(thread, this.query, this.historyFilter)?.excerpt || '',
                      selecting: this.selecting, selected: this.selectedIds.has(thread.id),
                      onSelectionChanged: (selected: boolean) => this.selectThread(thread.id, selected),
                      onModifiedSelection: (range: boolean, additive: boolean) => this.modifySelection(thread.id, range, additive,
                        range ? this.visibleThreadIds() : []),
                      lastBranch: this.lastBranch(id, thread.id),
                      activePath: this.onActivePath(id, thread.id) }) }
                      .transition(this.appearance.effectStrength > 0 ?
                        TransitionEffect.OPACITY.animation({ duration: Motion.fast, curve: Motion.standard }) : TransitionEffect.IDENTITY)
                  }, (thread: ThreadViewModel) => thread.id)
                  if (this.sectionThreads(id).length === 0) {
                    ListItem() { Text(t('还没有对话')).fontFamily(this.appearance.fontFamily).fontSize(12).fontColor($r('app.color.text_tertiary'))
                      .padding({ left: 32, top: 8, bottom: 16 }) }
                  }
                  if (this.sectionThreads(id).length > this.visibleCount(id)) {
                    ListItem() {
                      Button(t('加载更多对话')).fontFamily(this.appearance.fontFamily).id('load-more-threads-' + (id || 'ordinary')).attributeModifier(Btn.textSmall)
                        .margin({ left: 28 }).onClick(() => this.loadMore(id))
                    }
                  }
                }
              }
            }, (id: string) => id || 'ordinary')
        }.id('project-thread-tree').height('100%').width('100%').scrollBar(this.desktop ? BarState.Auto : BarState.Off)
          .edgeEffect(this.desktop ? EdgeEffect.None : EdgeEffect.Spring)
          .contentEndOffset(this.showFloatingNewChat() ? NEW_CHAT_FOOTER_HEIGHT : 0)
          .onDidScroll(() => { if (!IS_PC) { this.updateHistoryTopFade(); } })
          .onReachStart(() => { this.historyTopFade = 0; })
          .onDisAppear(() => { this.historyTopFade = 0; })
      }
      if (this.showFloatingNewChat()) {
        if (this.historyTopFade > 0) { this.historyFade(GradientDirection.Top, HISTORY_TOP_FADE_HEIGHT); }
        this.historyFade(GradientDirection.Bottom, NEW_CHAT_FOOTER_HEIGHT)
        this.newChatButton()
      }
    }.layoutWeight(1).width('100%')
  }

  @Builder
  activeScope(archive: boolean) {
    Button({ type: ButtonType.Capsule }) {
      Row({ space: 6 }) {
        Text(archive ? t('已归档') : this.sectionTitle(this.projectFilter || '')).fontFamily(this.appearance.fontFamily)
          .fontSize(Font.caption).fontColor(this.appearance.accent).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: 144 })
        if (!this.selecting) {
          SymbolGlyph($r('sys.symbol.xmark')).fontSize(10).fontColor([this.appearance.accent])
        }
      }
    }.id(archive ? 'clear-archived-scope' : 'clear-project-scope').padding({ left: 10, right: 10 }).height(30)
      .backgroundColor(gradientColor(this.appearance.accent, 0.1)).enabled(!this.selecting && !this.locked())
      .responseRegion({ x: 0, y: -5, width: '100%', height: 40 })
      .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
      .accessibilityText(t('清除筛选：{0}', [archive ? t('已归档') : this.sectionTitle(this.projectFilter || '')]))
      .onClick(() => { this.setScope(archive ? false : this.archived, archive ? this.projectFilter : null); })
  }

  @Builder
  desktopFooter() {
    Row({ space: 6 }) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.lightbulb')).fontSize(17)
            .fontColor([this.selectedSection === 'productivity' || this.overMemory ? this.appearance.accent : $r('app.color.text_secondary')])
          Text(t('记忆与工具')).fontFamily(this.appearance.fontFamily).fontSize(14).maxLines(1)
            .fontColor(this.selectedSection === 'productivity' ? this.appearance.accent : $r('app.color.text_primary'))
            .textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
          if (this.app.memoryReviewRunning && this.appearance.effectStrength > 0) {
            LoadingProgress().width(15).height(15).color(this.appearance.accent)
          } else if (this.app.productivity.memories.length) {
            Text(String(this.app.productivity.memories.length)).fontFamily(this.appearance.fontFamily)
              .fontSize(12).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_secondary'))
          }
        }.width('100%').accessibilityLevel('no-hide-descendants')
      }.id('sidebar-memory').layoutWeight(1).height(36).padding({ left: 8, right: 10 }).borderRadius(Radius.md)
        .accessibilityText(t('记忆与工具') + ' · ' + (this.app.memoryReviewRunning ? t('整理记忆中') : this.app.productivity.memories.length))
        .accessibilitySelected(this.selectedSection === 'productivity').bindTips(t('记忆与工具'), { appearingTime: 500 })
        .backgroundColor(this.selectedSection === 'productivity' ? gradientColor(this.appearance.accent, 0.1) : Color.Transparent)
        .animation(this.appearance.effectStrength > 0 ? { duration: Motion.desktop, curve: Motion.standard } : null)
        .enabled(this.app.ready).hoverEffect(HoverEffect.Highlight).onHover((over: boolean) => { this.overMemory = over; })
        .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null).onClick(this.onMemory)
      IconButton({ animatedIcon: 'settings', label: t('设置') + ' · Ctrl+,', compId: 'open-settings',
        diameter: 36, iconSize: 18, ghost: true, onTap: this.onSettings })
    }.width('100%').padding({ top: 6 })
      .border({ width: { top: 0.5 }, color: $r('app.color.divider') })
  }

  @Builder
  listContent() {
    Column({ space: Space.sm }) {
      this.historyToolbar()
      if (this.archived || this.projectFilter !== null || (this.searchOpen && !this.selecting &&
        (this.historyFilter || this.grouped().drafts || this.grouped().pinned || this.grouped().queued))) {
        this.searchFilters()
      }
      this.historyItems()
      if (this.remoteHistoryError) {
        noticeBanner({ appearance: this.appearance, text: this.remoteHistoryError, compId: 'remote-history-error' })
      }
      if (this.app.saveError.length > 0) {
        noticeBanner({ appearance: this.appearance, text: this.app.saveError, actionLabel: t("重试"), actionEnabled: !this.app.sharedBusy,
          onAction: () => { this.app.retrySave(); } })
      } else if (this.importingDeepSeek) {
        noticeBanner({ appearance: this.appearance,
          text: this.importingDeepSeekLink ? t('正在下载并导入 DeepSeek 会话…') : t('正在导入 DeepSeek 会话…'), danger: false })
      } else if (this.importError.length > 0) {
        noticeBanner({ appearance: this.appearance, text: this.importError, compId: 'deepseek-import-error' })
      } else if (this.app.error.length > 0) {
        noticeBanner({ appearance: this.appearance, text: this.app.error })
      }
      if (this.selecting) {
        Divider().strokeWidth(0.5).color($r('app.color.divider'))
        Row({ space: Space.sm }) {
          Button(this.allSelected() ? t('取消全选') : t('全选')).fontFamily(this.appearance.fontFamily).id('thread-select-all').attributeModifier(Btn.textSmall)
            .enabled(!this.locked() && this.filtered().length > 0).onClick(() => this.selectAll())
          Button(this.archived ? t('恢复对话') : t('归档')).fontFamily(this.appearance.fontFamily).id('thread-batch-archive')
            .attributeModifier(Btn.tonal).layoutWeight(1).enabled(this.canChangeSelected())
            .onClick(() => this.archiveSelected())
          Button(t('删除')).fontFamily(this.appearance.fontFamily).id('thread-batch-delete').attributeModifier(Btn.danger).layoutWeight(1)
            .enabled(this.canChangeSelected()).onClick(() => this.confirmDeleteSelected())
        }.width('100%')
      } else if (this.desktop) {
        this.desktopFooter()
      } else {
        Row({ space: Space.sm }) {
          SymbolGlyph($r('sys.symbol.gearshape')).fontSize(20).fontColor([$r('app.color.text_secondary')])
          Text(t('设置')).fontFamily(this.appearance.fontFamily).fontSize(15).flexShrink(0)
            .fontColor($r('app.color.text_primary')).maxLines(1)
          if (!this.workbench) {
            Text(t('已配置 {0} 个模型服务', [this.app.providerProfiles.length])).fontFamily(this.appearance.fontFamily)
              .layoutWeight(1).textAlign(TextAlign.End).minFontSize(10).maxFontSize(Font.caption)
              .fontSize(Font.caption).fontColor($r('app.color.text_tertiary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            chevronGlyph({ pointing: 'right' })
          }
        }.id('open-settings').width('100%').height(48).padding({ left: Space.sm, right: Space.sm }).borderRadius(Radius.md)
          .stateStyles({ pressed: { .backgroundColor($r('app.color.surface_variant')) }, normal: { .backgroundColor(Color.Transparent) } })
          .onClick(this.onSettings)
      }
    }
    .padding({ left: Space.md, right: Space.md, top: Space.sm, bottom: Space.sm })
    .height('100%').width('100%').backgroundColor($r('app.color.page_background'))
    .onKeyEvent((event: KeyEvent) => {
      if (this.selecting && event.type === KeyType.Down && event.keyCode === KeyCode.KEYCODE_ESCAPE) {
        this.endSelection(); event.stopPropagation();
      }
    })
    .bindSheet($$this.projectEditing, this.projectEditor(), { radius: Radius.sheet, title: {
      title: this.cloudPath.length > 0 ? t('选择云端文件夹') : this.choosingCloudConnection ? t('选择 WebDAV 连接') :
        this.projectId ? t('编辑项目') : t('新建项目') },
      detents: [SheetSize.LARGE], preferType: this.desktop ? SheetType.CENTER : SheetType.BOTTOM,
      dragBar: !this.desktop, keyboardAvoidMode: SheetKeyboardAvoidMode.RESIZE_ONLY,
      onWillAppear: () => this.onProjectSheetVisibility(true), onDisappear: () => this.projectSheetDisappeared() })
  }
}
