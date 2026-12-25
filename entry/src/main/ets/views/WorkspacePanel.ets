import { showNotice } from '../common/Toast';
import { experiencePlan } from '../services/ExperiencePlan';
import { deliveredFiles } from '../model/Deliverables';
import { ShuffleLoader } from '../common/ShuffleLoader';
import { chevronGlyph } from '../common/Chevron';
import { materialMenuContent } from '../common/MaterialMenu';
import { AnimatedPage, PageEnterFrame } from '../common/AnimatedPage';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { KeyCode } from '@kit.InputKit';
import { resultStep } from '../common/KeyboardShortcuts';
import { linuxFileLanguage } from '../model/LinuxLanguage';
import { t } from '../model/I18n';
import { SwipeRow } from '../common/SwipeRow';
import { common } from '@kit.AbilityKit';
import { fileIo as fs, picker } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { ChatViewModel } from '../viewmodel/ChatViewModel';
import { WorkspaceStore } from '../model/WorkspaceStore';
import { NativeWorkspaceFiles } from '../services/NativeWorkspaceFiles';
import { Cancellation } from '../services/Cancellation';
import { writeBytes } from '../services/Attachments';
import { isDocumentPath } from '../services/DocumentFiles';
import { exportFile, shareFile } from '../services/NativeActions';
import { MarkdownView } from './MarkdownView';
import { DataTable } from './DataTable';
import { OfficeFileVersion, OfficePreview, OfficePreviewSource, OfficeSlideAssetRequest } from './OfficePreview';
import { MAX_PRESENTATION_BYTES } from '../services/OfficeLayoutReview';
import { FileAnnotationInput, FileAnnotationTarget, SlideFocusRequest } from '../model/FileAnnotation';
import { generatePresentationImage, pickPresentationImage, PresentationImage, presentationImage } from '../services/PresentationImage';
import { MAX_IMAGE_BYTES } from '../services/ImageGenerationTools';
import { fileGlyph } from '../common/FileArtwork';
import { HtmlFilePreview } from './HtmlFilePreview';
import { WebUiSpec, htmlPreviewLibrary } from '../model/WebUi';
import { numericDelimitedColumns, parseDelimited, sortedDelimitedRows } from '../model/RichArtifacts';
import { LengthMetrics } from '@kit.ArkUI';
import { FileBaseline, WorkspaceEntry, WorkspaceSort, WorkspaceSortField, sortWorkspaceEntries } from '../services/WorkspaceFiles';
import { ToolFailure } from '../model/ToolFailure';
import { Diagnostics } from '../model/Diagnostics';
import { Btn, Font, Motion, Radius, Space, Styles, codeTokenColor, fileSize, shortTime, systemInsets } from '../common/Theme';
import { noticeBanner, BottomBar, emptyState, IconButton, Segmented } from '../common/Widgets';
import { highlightCode } from '../model/CodeHighlight';
import { MarkdownSpan, markdownSpanKey } from '../model/Markdown';

const IMAGE_FILE: RegExp = /\.(png|jpe?g|webp|gif|bmp)$/i;
const MARKDOWN_FILE: RegExp = /\.(md|markdown)$/i;
const OFFICE_FILE: RegExp = /\.(docx|xlsx|pptx)$/i;
const HTML_FILE: RegExp = /\.html?$/i;
const SORT_FIELDS: WorkspaceSortField[] = ['name', 'modifiedAt', 'bytes'];

interface PresentationImageChoice { path?: string; gallery?: boolean; }

function pad(value: number): string { return value < 10 ? '0' + value : value.toString(); }
async function binaryDigest(bytes: Uint8Array): Promise<string> {
  const hash = cryptoFramework.createMd('SHA256');
  await hash.update({ data: bytes });
  return new util.Base64Helper().encodeToStringSync((await hash.digest()).data);
}

class WorkspaceEntrySource implements IDataSource {
  private entries: WorkspaceEntry[] = [];
  private listeners: Set<DataChangeListener> = new Set();

  replace(entries: WorkspaceEntry[]): void {
    this.entries = entries;
    if (this.listeners.size > 0) {
      const operations: DataOperation[] = [{ type: DataOperationType.RELOAD }];
      this.listeners.forEach((listener) => listener.onDatasetChange(operations));
    }
  }
  totalCount(): number { return this.entries.length; }
  getData(index: number): WorkspaceEntry { return this.entries[index]; }
  registerDataChangeListener(listener: DataChangeListener): void { this.listeners.add(listener); }
  unregisterDataChangeListener(listener: DataChangeListener): void { this.listeners.delete(listener); }
}

@Component
export struct WorkspacePanel {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop initialPath: string = '';
  @Prop initialFocus: SlideFocusRequest | undefined = undefined;
  @Prop directImage: boolean = false;
  @Prop returnFromPreview: boolean = false;
  @Prop embedded: boolean = false;
  @Prop desktop: boolean = false;
  // The docked detail strip owns the title and close control; keep only the
  // file preview's own navigation inside the tab body.
  @Prop tabbed: boolean = false;
  @Prop @Watch('openRequested') requestId: number = 0;
  @Prop @Watch('focusFileSearch') searchRequest: number = 0;
  @Prop @Watch('backRequested') closeRequest: number = 0;
  // The docked tab's own close control skips the breadcrumb navigation that
  // Back performs and still runs the unsaved-changes guard.
  @Prop @Watch('tabCloseRequested') tabCloseRequest: number = 0;
  onClose: () => void = () => {};
  onWorkspaceBound: (workspaceId: string) => void = () => {};
  @Prop linuxEditable: boolean = false;
  @Prop @Watch('refreshLinuxFiles') linuxFilesChanged: number = 0;
  onLinuxScript: (path: string, content: string, version: string) => void = () => {};
  onLinuxInput: (path: string) => void = () => {};
  @State private workspaceTitle: string = '';
  @State private ownerWorkspaceId: string = '';
  private ownerProject: boolean = false;
  @ObjectLink app: ChatViewModel;
  @State private directory: string = '';
  @State private swipeRow: string = '';
  @State private entryCount: number = 0;
  @State private fileQuery: string = '';
  @State private fileSearchFocused: boolean = false;
  @State private keyboardFile: string = '';
  @State private modeShift: number = 0;
  private fileCursor: number = -1;
  private pageSize: number = 5;
  private fileComposing: boolean = false;
  private fileSearchVisible: boolean = false;
  private handledSearch: number = 0;
  private focusNewEditor: boolean = false;
  @State private editorComposing: boolean = false;
  @State private folderShift: number = 0;
  private listScroller: Scroller = new Scroller();
  private crumbScroller: Scroller = new Scroller();
  private entrySource: WorkspaceEntrySource = new WorkspaceEntrySource();
  @State private sort: WorkspaceSort = { field: 'name', descending: false };
  @State private sortMenuOpen: boolean = false;
  @State private selected: string = '';
  @State private content: string = '';
  @State private original: string = '';
  private version: string = '';
  private fileThreadId: string = '';
  @State private imagePath: string = '';
  @State private imageDecoded: boolean = false;
  @State private officeSource: OfficePreviewSource | undefined = undefined;
  @State private slideFocus: SlideFocusRequest | undefined = undefined;
  @State private officeDirty: boolean = false;
  private officeVersion: string = '';
  @State private previewError: string = '';
  @State private previewing: boolean = false;
  @State private previewPresent: boolean = false;
  @State private editing: boolean = false;
  @State private busy: boolean = false;
  @State private refreshing: boolean = false;
  @State private listingPending: boolean = false;
  @State private listingError: string = '';
  @State private error: string = '';
  @State private baseline: FileBaseline | undefined = undefined;
  @State private csv: string[][] = [];
  @State private csvNumeric: boolean[] = [];
  @State private csvSortColumn: number = -1;
  @State private csvAscending: boolean = true;
  @State private tableError: string = '';
  @State private showSource: boolean = false;
  @State private sourceMounted: boolean = false;
  @State private sourceLines: number = 0;
  @State private sourceTokens: MarkdownSpan[] = [];
  @State private selection: string = '';
  @State private selectedStart: number = 0;
  @State private insetTop: number = 0;
  @State private insetBottom: number = 0;
  @State private showImagePicker: boolean = false;
  @State private imagePickerPath: string = '';
  @State private imageEntries: WorkspaceEntry[] = [];
  @State private imageListingPending: boolean = false;
  @State private imagePickerError: string = '';
  @State private imageNextOffset: number = -1;
  private imageListing?: Cancellation;
  private imageChoice?: PresentationImageChoice;
  private completeImageChoice?: (choice: PresentationImageChoice | undefined) => void;
  private cancelImageChoice?: () => void;
  private files?: NativeWorkspaceFiles;
  private listingRequest?: Cancellation;
  private directoryEntries: WorkspaceEntry[] = [];
  aboutToAppear(): void {
    this.bindWorkspace();
    systemInsets(this.getUIContext()).then((insets: number[]) => { this.insetTop = insets[0]; this.insetBottom = insets[1]; });
  }

  aboutToDisappear(): void {
    this.fileSearchVisible = false;
    this.listingRequest?.cancel();
    this.listingRequest = undefined;
  }

  private bindWorkspace(): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.ownerWorkspaceId = this.app.activeWorkspaceId;
    this.ownerProject = !!this.app.activeProject;
    this.workspaceTitle = this.app.activeProject ? t('项目文件') + ' · ' + this.app.activeProject.name : t('工作区文件');
    const owner = this.ownerWorkspaceId;
    this.files = new NativeWorkspaceFiles(new WorkspaceStore(context.getApplicationContext().filesDir).pathFor(owner),
      this.app.activeProject?.sharedFolders || [], () => this.app.projects.find((project) => project.workspaceId === owner)?.sharedFolders || []);
    this.directory = ''; this.previewing = false; this.editing = false; this.officeDirty = false; this.error = '';
    this.clearListing();
    this.onWorkspaceBound(owner);
    if (this.initialPath) {
      const slash = this.initialPath.lastIndexOf('/');
      this.directory = slash < 0 ? '' : this.initialPath.slice(0, slash);
      this.open({ name: this.initialPath.slice(slash + 1), kind: 'file' }, this.requestedSlide());
    }
    if (!this.directImage) { this.refresh(); }
  }

  private leave(action: () => void): void {
    if (this.busy) { return; }
    if (!this.dirty()) { action(); return; }
    let discarded = false;
    const files = this.files;
    this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface, title: t('放弃未保存的修改？'),
      message: this.fileName(this.selected), primaryButton: { value: t('继续编辑'), action: () => {} },
      secondaryButton: { value: t('放弃'), fontColor: $r('app.color.danger'), action: () => { discarded = true; action(); } },
      onDidDisappear: () => {
        if (discarded || files !== this.files) { return; }
        this.handledSearch = this.searchRequest;
        if (this.desktop && this.editing && this.previewing) { this.focusWorkspaceField('workspace-content'); }
      } });
  }
  private requestedSlide(): SlideFocusRequest | undefined {
    const focus = this.initialFocus;
    return focus && focus.requestId === this.requestId && focus.threadId === this.app.active.id &&
      focus.annotation.path === this.initialPath ? focus : undefined;
  }

  private openRequested(): void {
    if (this.previewing && this.initialPath === this.selected && this.ownerWorkspaceId === this.app.activeWorkspaceId) {
      const focus = this.requestedSlide();
      if (focus && this.officeSource?.format === 'pptx' && this.officeSource.threadId === focus.threadId) {
        this.slideFocus = focus;
        return;
      }
      if (this.editing || this.officeDirty) { return; }
    }
    this.leave(() => this.bindWorkspace());
  }

  private ownerName(): string {
    const name = this.ownerProject ? this.app.projects.find(project => project.workspaceId === this.ownerWorkspaceId)?.name :
      this.app.threadIndex.get(this.ownerWorkspaceId)?.displayTitle;
    return name || this.workspaceTitle;
  }

  private showOwner(): boolean {
    return this.embedded && this.tabbed && (!this.desktop || this.ownerProject || this.ownerWorkspaceId !== this.app.active.id);
  }

  private previewCaption(): string {
    const status = this.officeDirty ? t('有未保存的修改') : this.editing ? (this.dirty() ? t('编辑中 · 未保存') : t('编辑中')) :
      this.files?.isCloudPath(this.selected) ? t('WebDAV · {0}', [this.directory]) : this.crumbs().slice(-2).join(' / ');
    if (!status) { return this.embedded ? this.ownerName() : t('工作区'); }
    return this.embedded && (this.ownerProject || this.ownerWorkspaceId !== this.app.active.id) ?
      status + ' · ' + this.ownerName() : status;
  }

  private requestClose(): void { this.leave(this.onClose); }
  private tabCloseRequested(): void { this.requestClose(); }
  private backRequested(): void {
    if (this.busy) { return; }
    if (this.previewing) { this.closePreview(); }
    else if (this.fileQuery) { this.filterFiles(''); }
    else if (this.directory) { this.go(this.crumbs().slice(0, -1).join('/')); }
    else { this.requestClose(); }
  }

  private locked(): boolean { return this.busy || this.app.busy; }
  private localPresentation(): boolean { return this.officeSource?.format === 'pptx' && !this.files?.isCloudPath(this.selected); }
  private join(name: string): string { return (this.directory ? this.directory + '/' : '') + name; }
  private fileName(path: string): string { return path.split('/').pop() || t("文件.txt"); }
  private toast(message: string): void { showNotice(this.getUIContext(), { systemMaterial: this.appearance.surface, message: message }); }
  private crumbs(): string[] { return this.directory ? this.directory.split('/') : []; }
  private dirty(): boolean { return this.officeDirty || (this.editing && this.content !== this.original); }

  private mutationError(error: Error): string {
    Diagnostics.log('warn', 'workspace', 'mutation_failed', undefined, error);
    return error instanceof ToolFailure && (error.code === 'FS_STALE_VERSION' || error.code === 'FS_NOT_OBSERVED') ?
      t('文件已变化，请重新打开并检查。') : error.message;
  }

  private async refresh(): Promise<void> {
    if (!this.files) { return; }
    this.listingRequest?.cancel();
    const request = new Cancellation();
    const files = this.files; const directory = this.directory;
    this.listingRequest = request;
    this.listingPending = true;
    this.listingError = '';
    try {
      const entries = await files.directoryEntries(directory || '.', request);
      if (this.listingRequest !== request) { return; }
      this.directoryEntries = sortWorkspaceEntries(entries, this.sort);
      this.projectListing();
      if (this.folderShift) {
        this.getUIContext().animateTo({ duration: this.desktop ? Motion.desktop : Motion.medium,
          curve: Motion.enter }, () => { this.folderShift = 0; });
      }
    } catch (error) {
      if (this.listingRequest === request) {
        this.folderShift = 0;
        this.listingError = (error as Error).message;
        Diagnostics.log('warn', 'workspace', 'listing_failed', undefined, error as Error);
      }
    } finally {
      if (this.listingRequest === request) {
        this.listingRequest = undefined;
        this.listingPending = false;
        this.refreshing = false;
      }
    }
  }

  private clearListing(): void {
    this.fileQuery = '';
    this.setFileCursor(-1);
    this.directoryEntries = [];
    this.entrySource.replace([]);
    this.entryCount = 0;
    this.swipeRow = '';
  }

  private projectListing(): void {
    // Keep the complete sorted directory for imports and name collision checks.
    const query = this.fileQuery.trim().toLocaleLowerCase();
    const terms = query.split(/\s+/);
    const visible = query ? this.directoryEntries.filter((entry) => {
      const name = entry.name.toLocaleLowerCase();
      return terms.every((term) => name.includes(term));
    }) : this.directoryEntries;
    this.entrySource.replace(visible);
    this.entryCount = visible.length;
    if (this.desktop) { this.setFileCursor(query ? visible.findIndex(entry => entry.kind !== 'symlink') : -1); }
  }

  private focusWorkspaceField(id: string): void {
    try { this.getUIContext().getFocusController().requestFocus(id); }
    catch (error) { Diagnostics.log('warn', 'focus', 'workspace_field_focus_failed', undefined, error as Error); }
  }

  private focusFileSearch(): void {
    if (!this.desktop || !this.searchRequest || this.handledSearch === this.searchRequest) { return; }
    if (this.previewing) {
      // A workspace change has its own discard prompt. Keep Find pending until the answer.
      if (this.ownerWorkspaceId && this.ownerWorkspaceId !== this.app.activeWorkspaceId && this.dirty()) { return; }
      // Never unmount an editor (including an embedded document) to satisfy a find request.
      if (this.locked() || this.editing || this.officeSource || this.officeDirty || HTML_FILE.test(this.selected)) {
        this.handledSearch = this.searchRequest;
      } else {
        this.closePreview();
      }
      return;
    }
    if (this.previewPresent || !this.fileSearchVisible) { return; }
    this.handledSearch = this.searchRequest;
    this.focusWorkspaceField('workspace-search');
  }

  private previewPresenceChanged(present: boolean): void {
    this.previewPresent = present;
    if (present || !this.searchRequest || this.handledSearch === this.searchRequest) { return; }
    // The entry list stays disabled for the full exit transition. Wait for its first enabled layout.
    const request = this.searchRequest;
    this.getUIContext().postFrameCallback(new PageEnterFrame(() => {
      if (!this.previewing && request === this.searchRequest) { this.focusFileSearch(); }
    }));
  }

  private setFileCursor(index: number): void {
    this.fileCursor = index;
    this.keyboardFile = index < 0 ? '' : this.entrySource.getData(index).name;
  }

  private fileKey(event: KeyEvent): boolean {
    if (this.fileComposing || event.type !== KeyType.Down) { return false; }
    if (event.keyCode === KeyCode.KEYCODE_ESCAPE) {
      event.stopPropagation();
      if (this.fileQuery) { this.filterFiles(''); }
      else { this.getUIContext().getFocusController().clearFocus(); }
      return true;
    }
    const step = resultStep(event, this.pageSize);
    if (!step || !this.entryCount || this.listingPending) { return false; }
    const direction = step > 0 ? 1 : -1;
    const start = this.fileCursor < 0 && step < 0 ? this.entryCount : this.fileCursor;
    const target = Math.min(this.entryCount - 1, Math.max(0, start + step));
    let next = this.fileCursor;
    for (let i = start + direction; i >= 0 && i < this.entryCount; i += direction) {
      if (this.entrySource.getData(i).kind === 'symlink') { continue; }
      next = i;
      if ((i - target) * direction >= 0) { break; }
    }
    if (next < 0) { return false; }
    this.setFileCursor(next);
    this.listScroller.scrollToIndex(next, false, ScrollAlign.AUTO);
    event.stopPropagation();
    return true;
  }

  private confirmFile(): void {
    if (this.fileComposing || this.locked() || this.listingPending || this.fileCursor < 0 || this.fileCursor >= this.entryCount) { return; }
    const entry = this.entrySource.getData(this.fileCursor);
    if (entry.name === this.keyboardFile && entry.kind !== 'symlink') { this.open(entry); }
  }

  private editorKey(event: KeyEvent): boolean {
    if (!this.desktop || !this.editing || !this.previewing || this.editorComposing || event.type !== KeyType.Down) { return false; }
    if (event.keyCode === KeyCode.KEYCODE_ESCAPE) {
      event.stopPropagation();
      this.leave(() => {
        this.content = this.original;
        this.editing = false;
        this.prepareTextPreview();
      });
      return true;
    }
    if (event.keyCode !== KeyCode.KEYCODE_S || !event.getModifierKeyState?.(['Ctrl']) || event.metaKey ||
      event.getModifierKeyState?.(['Alt']) || event.getModifierKeyState?.(['Shift'])) { return false; }
    event.stopPropagation();
    if (!this.locked()) { this.save(); }
    return true;
  }

  private filterFiles(value: string): void {
    if (value === this.fileQuery) { return; }
    this.fileQuery = value;
    this.swipeRow = '';
    this.projectListing();
    this.listScroller.scrollEdge(Edge.Top);
  }

  private changeSort(field: WorkspaceSortField, descending: boolean): void {
    if (this.sort.field === field && this.sort.descending === descending) { return; }
    this.sort = { field: field, descending: descending };
    this.swipeRow = '';
    this.directoryEntries = sortWorkspaceEntries(this.directoryEntries, this.sort);
    this.projectListing();
    this.listScroller.scrollEdge(Edge.Top);
  }

  private sortLabel(field: WorkspaceSortField): string {
    switch (field) {
      case 'name': return t('名称');
      case 'modifiedAt': return t('修改时间');
      case 'bytes': return t('大小');
    }
  }

  private go(directory: string): void {
    if (this.busy || this.directory === directory) { return; }
    this.folderShift = this.appearance.effectStrength > 0 ?
      (directory.length > this.directory.length ? 1 : -1) * (this.desktop ? 5 : 14) * this.appearance.effectStrength : 0;
    this.directory = directory;
    this.clearListing(); this.error = '';
    this.refresh();
  }

  private resetPreview(path: string): void {
    this.editorComposing = false;
    this.imageDecoded = false; this.imagePath = ''; this.previewError = '';
    this.selected = path; this.editing = false; this.content = ''; this.original = ''; this.version = '';
    this.baseline = undefined; this.csv = []; this.officeSource = undefined; this.fileThreadId = '';
    this.officeDirty = false; this.officeVersion = '';
    this.tableError = ''; this.showSource = false; this.sourceMounted = false; this.sourceLines = 0; this.sourceTokens = [];
    this.selection = ''; this.selectedStart = 0;
  }

  private prepareTextPreview(): void {
    this.selection = ''; this.selectedStart = 0;
    const text = this.content;
    let lines = text ? 1 : 0;
    for (let i = text.indexOf('\n'); i >= 0; i = text.indexOf('\n', i + 1)) { lines++; }
    this.sourceLines = lines;
    this.csvSortColumn = -1; this.csvAscending = true;
    let rows: string[][] = [];
    let numeric: boolean[] = [];
    let tokens: MarkdownSpan[] = [];
    let tableError = '';
    if (/\.(csv|tsv)$/i.test(this.selected)) {
      try {
        rows = parseDelimited(text, /\.tsv$/i.test(this.selected) ? '\t' : ',');
        numeric = numericDelimitedColumns(rows);
      } catch (error) {
        // A malformed or oversized grid still has readable and editable source.
        tableError = (error as Error).message;
        Diagnostics.log('warn', 'workspace', 'table_preview_failed', undefined, error as Error);
      }
    } else if (text.length <= 32000 && !MARKDOWN_FILE.test(this.selected) && !HTML_FILE.test(this.selected)) {
      tokens = highlightCode(text, this.selected.split('.').pop() || '');
    }
    this.csv = rows; this.csvNumeric = numeric; this.tableError = tableError; this.sourceTokens = tokens;
    if (!text || tableError) { this.showSource = false; this.sourceMounted = false; }
  }

  private sortTable(column: number): void {
    if (column !== this.csvSortColumn) { this.csvSortColumn = column; this.csvAscending = true; }
    else if (this.csvAscending) { this.csvAscending = false; }
    else { this.csvSortColumn = -1; this.csvAscending = true; }
  }

  private deliveryOwner(path: string): string {
    if (!experiencePlan.enabled || this.ownerWorkspaceId !== this.app.activeWorkspaceId) { return ''; }
    const records = this.app.active.records;
    for (let i = records.length - 1; i >= 0; i--) {
      const item = records[i];
      if (item.role === 'assistant' && experiencePlan.feedback(item.id) !== undefined &&
        deliveredFiles(item.steps || []).some((file) => file.path === path)) { return item.id; }
    }
    return '';
  }

  private async open(entry: WorkspaceEntry, focus?: SlideFocusRequest): Promise<void> {
    if (!this.files || this.busy || entry.kind === 'symlink') { return; }
    if (this.fileSearchFocused && (!this.desktop || entry.kind !== 'directory')) {
      this.getUIContext().getFocusController().clearFocus();
    }
    const path = this.join(entry.name);
    if (entry.kind === 'directory') { this.go(path); return; }
    const office = OFFICE_FILE.test(path) && !this.files.isShared(path);
    const threadId = office || HTML_FILE.test(path) ? this.app.active.id : '';
    this.busy = true;
    this.resetPreview(path);
    this.slideFocus = focus;
    this.fileThreadId = threadId;
    const owner = this.deliveryOwner(path);
    try {
      this.baseline = await this.files.baseline(path);
      if (this.directImage || IMAGE_FILE.test(path)) { this.imagePath = await this.files.checkedPath(path); }
      else if (office) {
        const bytes = await this.files.readJobInput(path, MAX_PRESENTATION_BYTES, new Cancellation());
        const base64 = new util.Base64Helper();
        this.officeVersion = await binaryDigest(bytes);
        this.officeSource = { path: path, threadId: threadId, format: path.slice(-4).toLowerCase(), encoded: base64.encodeToStringSync(bytes),
          version: this.officeVersion };
      }
      else {
        const read = await this.files.read(path, new Cancellation());
        this.content = read.content; this.original = read.content; this.version = read.version;
        this.prepareTextPreview();
      }
    } catch (error) {
      Diagnostics.log('warn', 'workspace', 'preview_failed', undefined, error as Error);
      this.previewError = t("无法预览：") + (error as Error).message;
    }
    if (!this.previewError && owner) { experiencePlan.action(owner, 'openedFile'); }
    this.previewing = true; this.busy = false;
  }

  private htmlPreviewContent(): string {
    const spec: WebUiSpec = { version: 1, html: this.content, js: '', css: '', library: htmlPreviewLibrary(this.content), height: 400 };
    return JSON.stringify(spec);
  }

  private async savePresentation(bytes: Uint8Array): Promise<OfficeFileVersion> {
    const files = this.files;
    if (!files || this.busy || this.officeSource?.format !== 'pptx' || bytes.length > MAX_PRESENTATION_BYTES ||
      bytes[0] !== 80 || bytes[1] !== 75 || bytes[2] !== 3 || bytes[3] !== 4) {
      throw new Error(t('当前无法保存演示稿。'));
    }
    const source = this.selected;
    const version = this.officeVersion;
    const overwrite = files.canReplacePresentation(source);
    const target = overwrite ? source : this.fileName(source).slice(0, -5).slice(0, 72) + '-' +
      util.generateRandomUUID().slice(0, 8) + '.pptx';
    this.busy = true;
    try {
      const updated = await binaryDigest(bytes);
      if (!overwrite && await files.binaryVersion(source) !== version) { throw new Error(t('文件已变化，请重新打开并检查。')); }
      await files.createJobOutput(target, bytes, new Cancellation(), overwrite ? version : undefined);
      this.selected = target;
      this.officeVersion = updated;
      return { path: target, version: updated };
    } catch (error) { throw new Error(this.mutationError(error as Error)); }
    finally { this.busy = false; }
  }

  private async presentationAsset(request: OfficeSlideAssetRequest, cancellation: Cancellation): Promise<PresentationImage | undefined> {
    if (request.kind === 'pick' && this.files) {
      const files = this.files;
      const choice = await this.choosePresentationImage(cancellation);
      cancellation.check();
      if (!choice) { return undefined; }
      if (choice.gallery) { return await pickPresentationImage(cancellation); }
      if (choice.path) {
        return await presentationImage(await files.readJobInput(choice.path, MAX_IMAGE_BYTES, cancellation), cancellation);
      }
    }
    if (request.kind === 'generate') {
      return await generatePresentationImage(this.app.providerProfiles, this.app.productivity.options?.imageGeneration,
        request.prompt ?? '', request.aspect ?? 0, cancellation);
    }
    throw new Error(t('图片加载失败'));
  }

  private choosePresentationImage(cancellation: Cancellation): Promise<PresentationImageChoice | undefined> {
    cancellation.check();
    return new Promise<PresentationImageChoice | undefined>((resolve) => {
      this.imageChoice = undefined;
      this.completeImageChoice = resolve;
      this.cancelImageChoice = cancellation.onCancel(() => {
        this.imageChoice = undefined;
        this.showImagePicker = false;
        this.imagePickerClosed();
      });
      this.showImagePicker = true;
      this.listPresentationImages('');
    });
  }

  private imagePickerClosed(): void {
    const complete = this.completeImageChoice;
    this.completeImageChoice = undefined;
    this.cancelImageChoice?.();
    this.cancelImageChoice = undefined;
    this.imageListing?.cancel();
    this.imageListing = undefined;
    complete?.(this.imageChoice);
    this.imageChoice = undefined;
  }

  private async listPresentationImages(directory: string, offset: number = 0): Promise<void> {
    const files = this.files;
    if (!files) { return; }
    this.imageListing?.cancel();
    const request = new Cancellation();
    this.imageListing = request;
    this.imagePickerPath = directory;
    if (!offset) { this.imageEntries = []; }
    this.imageListingPending = true;
    this.imagePickerError = '';
    this.imageNextOffset = -1;
    try {
      const listed = await files.list(directory || '.', request, offset);
      if (this.imageListing !== request) { return; }
      const entries = listed.entries.filter((entry: WorkspaceEntry) => {
        const path = directory ? directory + '/' + entry.name : entry.name;
        return !files.isShared(path) && (entry.kind === 'directory' || entry.kind === 'file' && IMAGE_FILE.test(entry.name));
      });
      this.imageEntries = this.imageEntries.concat(entries).sort((a, b) =>
        (a.kind === 'directory' ? 0 : 1) - (b.kind === 'directory' ? 0 : 1) || a.name.localeCompare(b.name));
      this.imageNextOffset = listed.nextOffset ?? -1;
    } catch (error) {
      if (this.imageListing === request) {
        Diagnostics.log('warn', 'workspace', 'mutation_failed', undefined, error as Error);
        this.imagePickerError = (error as Error).message;
      }
    } finally {
      if (this.imageListing === request) { this.imageListingPending = false; }
    }
  }

  private usePresentationImage(choice: PresentationImageChoice): void {
    this.imageChoice = choice;
    this.showImagePicker = false;
  }

  @Builder
  private presentationImagePicker() {
    Column({ space: Space.sm }) {
      Row({ space: Space.sm }) {
        if (this.imagePickerPath) {
          Button(t('上一级')).attributeModifier(Btn.textSmall).onClick(() =>
            this.listPresentationImages(this.imagePickerPath.split('/').slice(0, -1).join('/')))
        }
        Text(this.imagePickerPath || t('工作区')).fontFamily(this.appearance.fontFamily).fontSize(Font.small)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
        Button(t('从系统相册选择')).attributeModifier(Btn.textSmall).onClick(() => this.usePresentationImage({ gallery: true }))
      }.width('100%')
      if (this.imagePickerError) { noticeBanner({ appearance: this.appearance, text: this.imagePickerError }) }
      List() {
        ForEach(this.imageEntries, (entry: WorkspaceEntry) => {
          ListItem() {
            Button() {
              Row({ space: Space.sm }) {
                SymbolGlyph(entry.kind === 'directory' ? $r('sys.symbol.folder') : $r('sys.symbol.picture'))
                  .fontSize(19).fontColor([$r('app.color.text_secondary')]).accessibilityLevel('no')
                Text(entry.name).fontFamily(this.appearance.fontFamily).fontSize(Font.body)
                  .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
              }.width('100%').padding({ left: Space.sm, right: Space.sm })
            }.width('100%').height(48).backgroundColor(Color.Transparent)
              .onClick(() => {
                const path = this.imagePickerPath ? this.imagePickerPath + '/' + entry.name : entry.name;
                if (entry.kind === 'directory') { this.listPresentationImages(path); }
                else { this.usePresentationImage({ path: path }); }
              })
          }
        }, (entry: WorkspaceEntry) => this.imagePickerPath + '/' + entry.name)
        if (this.imageListingPending) {
          ListItem() { ShuffleLoader({ diameter: 28, label: t('等待中') }).width('100%').padding(Space.sm) }
        } else if (this.imageNextOffset >= 0) {
          ListItem() {
            Button(t('加载更多')).attributeModifier(Btn.textSmall)
              .onClick(() => this.listPresentationImages(this.imagePickerPath, this.imageNextOffset))
          }
        } else if (!this.imageEntries.length && !this.imagePickerError) {
          ListItem() { Text(t('此文件夹没有可选图片')).fontSize(Font.small).padding(Space.sm) }
        }
      }.width('100%').layoutWeight(1)
    }.width('100%').height('100%').padding({ left: Space.page, right: Space.page, top: Space.sm, bottom: Space.page })
  }

  private async annotateOffice(source: OfficePreviewSource, target: FileAnnotationTarget, comment: string): Promise<void> {
    if (source.format === 'pptx') {
      if (this.officeDirty) { throw new Error(t('请先保存演示稿。')); }
      await this.queuePresentationComments(source.threadId, [{ target: target, comment: comment }]);
      return;
    }
    await this.app.addFileAnnotation(source.threadId, source.path, source.version, target, comment);
  }

  private async queuePresentationComments(threadId: string, items: FileAnnotationInput[]): Promise<void> {
    if (!this.files || !items.length) { throw new Error(t('当前无法保存批注。')); }
    const path = this.selected;
    const version = this.officeVersion;
    if (await this.files.binaryVersion(path) !== version || this.selected !== path || this.officeVersion !== version) {
      throw new Error(t('文件已变化，请重新打开并检查。'));
    }
    await this.app.addFileAnnotations(threadId, path, version, items);
  }


  private uniqueName(name: string, taken: Set<string>): string {
    if (!taken.has(name)) { return name; }
    const dot = name.lastIndexOf('.'); const stem = dot > 0 ? name.slice(0, dot) : name; const ext = dot > 0 ? name.slice(dot) : '';
    let index = 2;
    while (taken.has(stem + ' (' + index + ')' + ext)) { index++; }
    return stem + ' (' + index + ')' + ext;
  }

  private async importFiles(): Promise<void> {
    if (!this.files || this.locked()) { return; }
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.busy = true; this.error = '';
    try {
      const uris = await new picker.DocumentViewPicker(context).select({ maxSelectNumber: 5 });
      if (!uris.length) { return; }
      const taken = new Set<string>(this.directoryEntries.map((entry) => entry.name));
      let count = 0;
      for (const uri of uris) {
        let name = uri.slice(uri.lastIndexOf('/') + 1).split('?')[0];
        try { name = decodeURIComponent(name); } catch (_) { /* Keep literal URI name. */ }
        name = name.replace(/[\\/:*?"<>|\u0000-\u001f]/g, '_').slice(-80) || t("导入-") + Date.now() + '.txt';
        const destination = this.uniqueName(name, taken);
        await this.files.importFile(uri, this.join(destination));
        taken.add(destination);
        count++;
      }
      this.toast(t("已导入 ") + count + t(" 个文件"));
      this.filterFiles('');
    } catch (error) { this.error = this.mutationError(error as Error); }
    finally { this.busy = false; await this.refresh(); }
  }

  private newFileName(prefix: string, extension: string): string {
    const now = new Date();
    const name = prefix + (now.getMonth() + 1) + pad(now.getDate()) + '-' + pad(now.getHours()) + pad(now.getMinutes()) + extension;
    return this.uniqueName(name, new Set<string>(this.directoryEntries.map((entry) => entry.name)));
  }

  private canCreatePresentation(): boolean {
    return !!this.files?.canReplacePresentation(this.join('blank.pptx'));
  }

  private async newPresentation(): Promise<void> {
    const files = this.files;
    if (!files || this.locked() || this.listingPending || !this.canCreatePresentation()) { return; }
    const name = this.newFileName(t('演示稿-'), '.pptx');
    const path = this.join(name);
    this.busy = true; this.error = '';
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const bytes = await context.resourceManager.getRawFileContent('office/blank.pptx');
      await files.createJobOutput(path, bytes, new Cancellation());
      this.filterFiles('');
      await this.refresh();
    } catch (error) {
      this.error = this.mutationError(error as Error);
      return;
    } finally { this.busy = false; }
    await this.open({ name: name, kind: 'file' });
  }

  private async newNote(): Promise<void> {
    if (!this.files || this.locked()) { return; }
    const path = this.join(this.newFileName(t('笔记-'), '.md'));
    this.busy = true; this.error = '';
    try {
      const saved = await this.files.write(path, '', new Cancellation(), { version: null });
      this.filterFiles('');
      await this.refresh();
      this.resetPreview(path);
      this.baseline = await this.files.baseline(path);
      this.version = saved.version;
      this.focusNewEditor = this.desktop;
      this.editing = true; this.previewing = true;
    } catch (error) { this.error = this.mutationError(error as Error); }
    finally { this.busy = false; }
  }

  private async save(): Promise<void> {
    if (!this.files || this.locked()) { return; }
    this.busy = true;
    try {
      const content = this.content;
      const saved = await this.files.write(this.selected, content, new Cancellation(), { version: this.version });
      this.version = saved.version; this.original = content;
      this.baseline = await this.files.baseline(this.selected);
      this.editing = this.content !== content;
      if (!this.editing) { this.prepareTextPreview(); }
      this.previewError = ''; this.toast(t("已保存")); await this.refresh();
    } catch (error) {
      this.previewError = this.mutationError(error as Error);
      try { this.baseline = await this.files.baseline(this.selected); }
      catch (backupError) { this.previewError += '\n' + (backupError as Error).message; }
    }
    finally { this.busy = false; }
  }

  private async exportBaseline(): Promise<void> {
    if (!this.baseline?.existed || this.locked()) { return; }
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const temporary = context.cacheDir + '/file-backup-' + util.generateRandomUUID() + '.txt';
    this.busy = true;
    try {
      const bytes: ArrayBuffer = this.baseline.content.length > 0 ?
        new util.TextEncoder().encodeInto(this.baseline.content).buffer as ArrayBuffer : new ArrayBuffer(0);
      await writeBytes(temporary, bytes);
      try { await exportFile(context, temporary, t('备份-') + this.fileName(this.selected)); }
      finally { await fs.unlink(temporary); }
    } catch (error) { this.previewError = (error as Error).message; }
    finally { this.busy = false; }
  }

  private async restoreBackup(): Promise<void> {
    if (!this.files || !this.baseline?.existed || this.locked() || this.editing || this.previewError) { return; }
    this.busy = true;
    try {
      await this.files.restore(this.selected, this.original);
      this.previewing = false; await this.refresh();
    } catch (error) { this.previewError = (error as Error).message; }
    finally { this.busy = false; }
  }

  private confirmRestore(): void {
    if (!this.baseline?.existed || this.locked() || this.editing || this.previewError) { return; }
    const scope = this.baseline.sourceUri ? t('共享文件将直接写回备份内容；恢复失败时备份会保留。') :
      this.ownerProject ? t('这会恢复项目中的累计修改，可能包含其他会话的改动。') : '';
    this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface, title: t('恢复修改前版本？'),
      message: (scope ? scope + '\n' : '') + t('当前内容将被保存基线替换。'),
      primaryButton: { value: t('取消'), action: () => {} },
      secondaryButton: { value: t('恢复'), fontColor: $r('app.color.danger'), action: () => this.restoreBackup() } });
  }
  private reference(): void {
    if (this.embedded && this.app.activeWorkspaceId !== this.ownerWorkspaceId) {
      this.toast(t('请先切换回此文件所属的对话或项目。')); return;
    }
    const text = this.selection || this.content.slice(0, 4000);
    const line = this.selection ? this.content.slice(0, this.selectedStart).split('\n').length : 1;
    const draft = this.app.active.draft;
    const prefix = t("\n\n引用文件 ");
    this.app.setDraft(draft + (draft ? prefix : prefix.trimStart()) + this.selected + t("，第 ") + line +
      t(" 行附近：\n") + text.slice(0, 4000) + t("\n修改要求："));
    this.previewing = false; this.toast(t("引用已加入当前对话草稿"));
  }

  private async fileAction(kind: string, path: string, version: string = ''): Promise<void> {
    if (!this.files || this.locked()) { return; }
    if (this.officeDirty && path === this.selected && (kind === 'export' || kind === 'share')) {
      this.toast(t('请先保存演示稿。'));
      return;
    }
    this.busy = true; this.error = '';
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    try {
      if (kind === 'delete') {
        await this.files.remove(path, version);
        this.toast(t("已删除"));
        if (this.selected === path) {
          if (this.directImage) { this.onClose(); }
          else { this.previewing = false; this.selected = ''; }
        }
        return;
      }
      const absolute = await this.files.checkedPath(path);
      if (kind === 'export') {
        const owner = this.deliveryOwner(path);
        const exported = await exportFile(context, absolute, this.fileName(path),
          await this.app.aiAssistedFile(this.ownerWorkspaceId, path));
        if (exported && owner) { experiencePlan.action(owner, 'exportedFile'); }
      }
      if (kind === 'share') { await shareFile(context, absolute, this.fileName(path)); }
    } catch (error) { if (this.previewing) { this.previewError = this.mutationError(error as Error); } else { this.error = this.mutationError(error as Error); } }
    finally { this.busy = false; if (!this.directImage) { await this.refresh(); } }
  }

  private async confirmDelete(path: string): Promise<void> {
    if (!this.files || this.locked()) { return; }
    const files = this.files;
    this.busy = true; this.error = '';
    try {
      const version = await files.removalVersion(path);
      this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface, title: t("删除文件？"), message: this.fileName(path) + t("\n删除后无法恢复。"),
        primaryButton: { value: t("取消"), action: () => {} },
        secondaryButton: { value: t("删除"), fontColor: $r('app.color.danger'), action: async () => {
          if (files === this.files) { await this.fileAction('delete', path, version); }
        } } });
    } catch (error) { if (this.previewing) { this.previewError = this.mutationError(error as Error); } else { this.error = this.mutationError(error as Error); } }
    finally { this.busy = false; }
  }

  private closePreview(): void {
    if (this.directImage || (this.returnFromPreview && this.initialPath === this.selected)) { this.requestClose(); return; }
    this.leave(() => {
      if (this.editing) { this.content = this.original; }
      this.editing = false; this.officeDirty = false; this.previewing = false;
    });
  }

  private entryDetail(entry: WorkspaceEntry): string {
    const modified = entry.modifiedAt ? shortTime(entry.modifiedAt) : '';
    if (entry.kind === 'directory') {
      const kind = this.files?.isCloudPath(this.join(entry.name)) ? t('云端文件夹') : t('文件夹');
      return modified ? kind + ' · ' + modified : kind;
    }
    if (entry.kind === 'symlink') { return t("链接 · 不支持打开"); }
    if (modified) { return modified; }
    const dot = entry.name.lastIndexOf('.');
    return dot > 0 ? entry.name.slice(dot + 1).toUpperCase() + t(" 文件") : t("文件");
  }

  private highlighted(entry: WorkspaceEntry): boolean {
    return this.desktop && this.fileSearchFocused && this.keyboardFile === entry.name;
  }

  @Builder
  entryRow(entry: WorkspaceEntry) {
    Row({ space: Space.md }) {
      if (entry.kind === 'symlink') {
        SymbolGlyph($r('sys.symbol.link')).fontSize(22).width(40).fontColor([$r('app.color.text_secondary')]).accessibilityLevel('no')
      } else {
        fileGlyph({ appearance: this.appearance, path: entry.name, folder: entry.kind === 'directory',
          cloud: entry.kind === 'directory' && !!this.files?.isCloudPath(this.join(entry.name)) })
      }
      Column({ space: 4 }) {
        Text(entry.name).fontFamily(this.appearance.fontFamily).fontSize(this.desktop ? 14 : 15).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis }).ellipsisMode(this.desktop ? EllipsisMode.CENTER : EllipsisMode.END)
          .fontColor(this.highlighted(entry) ? this.appearance.accent : $r('app.color.text_primary'))
        Text(this.entryDetail(entry)).fontFamily(this.appearance.fontFamily).fontSize(Font.caption).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor($r('app.color.text_secondary'))
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      if (entry.kind === 'directory') {
        chevronGlyph({ pointing: 'right', subtle: true })
      } else if (entry.bytes !== undefined) {
        Text(fileSize(entry.bytes)).fontSize(Font.caption).fontColor($r('app.color.text_secondary')).maxLines(1)
      }
    }
    .width('100%').height(this.desktop ? 52 : 64).padding({ left: this.desktop ? 10 : Space.page, right: Space.lg })
    .focusable(this.desktop && entry.kind !== 'symlink').focusOnTouch(false)
    .accessibilitySelected(this.highlighted(entry))
    .opacity(entry.kind === 'symlink' ? 0.5 : 1)
    .hoverEffect(entry.kind === 'symlink' ? HoverEffect.None : HoverEffect.Highlight)
    .clickEffect(entry.kind !== 'symlink' && this.appearance.effectStrength > 0 ? Motion.press : null)
    .accessibilityGroup(true).accessibilityRole(AccessibilityRoleType.BUTTON)
    .accessibilityLevel(entry.kind === 'symlink' ? 'auto' : 'yes')
    .stateStyles({ pressed: { .backgroundColor($r('app.color.surface_variant')) },
      normal: { .backgroundColor(this.highlighted(entry) ? $r('app.color.selection') : $r('app.color.surface')) } })
    .onClick(() => this.open(entry))
  }

  @Builder
  breadcrumbs() {
    Scroll(this.crumbScroller) {
      Row({ space: 2 }) {
        Text(this.showOwner() ? this.ownerName() : t("工作区")).fontFamily(this.appearance.fontFamily).fontSize(14)
          .padding({ left: 8, right: 8 }).height(this.desktop ? 32 : 44).borderRadius(16)
          .constraintSize({ maxWidth: 156 }).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          .fontColor(this.directory ? this.appearance.accent : $r('app.color.text_primary'))
          .fontWeight(this.directory ? FontWeight.Normal : FontWeight.Medium)
          .onClick(() => { if (this.directory) { this.go(''); } })
        ForEach(this.crumbs(), (part: string, index: number) => {
          chevronGlyph({ pointing: 'right', subtle: true, scale: 0.72 })
          Text(part).fontFamily(this.appearance.fontFamily).fontSize(14).padding({ left: 8, right: 8 })
            .height(this.desktop ? 32 : 44).borderRadius(16).maxLines(1)
            .constraintSize({ maxWidth: 188 }).textOverflow({ overflow: TextOverflow.Ellipsis })
            .fontColor(index === this.crumbs().length - 1 ? $r('app.color.text_primary') : this.appearance.accent)
            .fontWeight(index === this.crumbs().length - 1 ? FontWeight.Medium : FontWeight.Normal)
            .onClick(() => { this.go(this.crumbs().slice(0, index + 1).join('/')); })
        }, (part: string, index: number) => index + part)
      }.onAreaChange((before: Area, after: Area) => {
        if (before.width !== after.width) { this.crumbScroller.scrollEdge(Edge.End); }
      })
    }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).layoutWeight(1).align(Alignment.Start)
      .fadingEdge(true, { fadingEdgeLength: LengthMetrics.vp(18) })
  }

  @Builder
  sortMenu() {
    Menu() {
      ForEach(SORT_FIELDS, (field: WorkspaceSortField) => {
        MenuItem({ content: this.sortLabel(field) })
          .id('workspace-sort-field-' + field)
          .selected(this.sort.field === field)
          .selectIcon(true)
          .onClick(() => this.changeSort(field, this.sort.descending))
      }, (field: WorkspaceSortField) => field)
    }.width(176).radius(Radius.md).font({ size: Font.small })
  }

  @Builder
  toolbarButton(icon: Resource, label: string, compId: string, danger: boolean, action: () => void, selection: boolean = false) {
    Column({ space: 3 }) {
      SymbolGlyph(icon).fontSize(22).fontColor([danger ? $r('app.color.danger') :
        selection && this.selection ? this.appearance.accent : $r('app.color.text_primary')])
      Text(selection && this.selection ? t('引用选区') : label).fontFamily(this.appearance.fontFamily).fontSize(11)
        .fontColor(danger ? $r('app.color.danger') : selection && this.selection ? this.appearance.accent : $r('app.color.text_secondary'))
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
    }.id(compId).layoutWeight(1).height(56).justifyContent(FlexAlign.Center).enabled(!this.locked())
    .opacity(this.locked() ? 0.4 : 1)
    .hoverEffect(this.locked() ? HoverEffect.None : HoverEffect.Highlight)
    .stateStyles({ pressed: { .backgroundColor($r('app.color.surface_variant')) }, normal: { .backgroundColor(Color.Transparent) } })
    .onClick(action)
  }

  private linuxActions(): boolean {
    return this.linuxEditable && !this.directImage && this.ownerWorkspaceId === this.app.activeWorkspaceId &&
      !!this.selected && !this.files?.isShared(this.selected);
  }

  private canOpenScript(): boolean {
    return this.linuxActions() && !!linuxFileLanguage(this.selected) && !this.previewError && !!this.version &&
      !this.selected.startsWith('attachments/');
  }

  private refreshLinuxFiles(): void {
    if (this.ownerWorkspaceId !== this.app.activeWorkspaceId || this.directImage) { return; }
    this.refresh();
    if (this.previewing && !this.editing && !this.busy && this.canOpenScript()) {
      this.open({ name: this.selected.slice(this.selected.lastIndexOf('/') + 1), kind: 'file' });
    }
  }

  private menuFileActions(): boolean {
    return this.localPresentation() || (this.desktop && !this.files?.isCloudPath(this.selected));
  }

  private canReference(): boolean {
    return !this.imagePath && !this.officeSource && !HTML_FILE.test(this.selected) && !this.previewError;
  }

  @Builder
  fileMenu() {
    Menu() {
      if (this.canOpenScript()) {
        MenuItem({ content: t('在 Linux 中编辑') }).id('workspace-linux-edit')
          .onClick(() => this.onLinuxScript(this.selected, this.content, this.version))
      }
      if (this.linuxActions()) {
        MenuItem({ content: t('加入 Linux 输入文件') }).id('workspace-linux-input')
          .onClick(() => this.onLinuxInput(this.selected))
      }
      if (this.menuFileActions()) {
        MenuItem(materialMenuContent({ label: t('分享'), icon: $r('sys.symbol.share') })).id('workspace-share')
          .onClick(() => this.fileAction('share', this.selected))
        MenuItem(materialMenuContent({ label: t('导出'), icon: $r('sys.symbol.square_and_arrow_down') })).id('workspace-export')
          .onClick(() => this.fileAction('export', this.selected))
      }
      if (this.baseline?.existed) {
        MenuItem(materialMenuContent({ label: t('导出修改前备份') })).id('workspace-export-backup')
          .enabled(!this.locked()).onClick(() => this.exportBaseline())
        MenuItem(materialMenuContent({ label: t('恢复原版') })).id('workspace-restore')
          .enabled(!this.locked() && this.previewError.length === 0).onClick(() => this.confirmRestore())
      }
      if (this.menuFileActions()) {
        MenuItem(materialMenuContent({ label: t('删除'), icon: $r('sys.symbol.trash'), danger: true })).id('workspace-delete')
          .onClick(() => this.confirmDelete(this.selected))
      }
    }
  }

  private changePreviewMode(source: boolean): void {
    if (this.showSource === source) { return; }
    this.selection = ''; this.selectedStart = 0;
    if (source) { this.sourceMounted = true; }
    this.showSource = source;
    Motion.swap(this.getUIContext(), this.appearance.effectStrength, this.desktop, (value: number) => { this.modeShift = value; });
  }

  @Builder
  textModes() {
    Row({ space: Space.sm }) {
      Column() {
        Segmented({ options: [t('预览'), t('原文')], selected: this.showSource ? 1 : 0,
          labelSize: 13, controlHeight: 34, compIdPrefix: 'workspace-text-mode',
          optionIds: ['workspace-formatted', 'workspace-source'], onSelect: (index: number) => this.changePreviewMode(index === 1) })
      }.width(172).flexShrink(1)
      Blank()
      Text(!this.showSource && this.csv.length ? this.csv.length + ' × ' + this.csv[0].length :
        this.sourceLines === 1 ? t('1 行') : t('{0} 行', [this.sourceLines])).fontFamily(this.appearance.fontFamily)
        .fontSize(Font.caption).fontColor($r('app.color.text_secondary')).maxLines(1)
    }.padding({ left: Space.page, right: Space.page, top: 2, bottom: Space.sm }).width('100%')
  }

  @Builder
  textSource() {
    Text() {
      if (this.sourceTokens.length) {
        ForEach(this.sourceTokens, (span: MarkdownSpan) => {
          Span(span.text).fontColor(codeTokenColor(span.kind))
        }, markdownSpanKey)
      } else {
        Span(this.content)
      }
    }.id('workspace-source-text').fontSize(13).lineHeight(21).fontFamily('monospace').width('100%')
      .copyOption(CopyOptions.LocalDevice).fontColor($r('app.color.text_primary'))
      .onTextSelectionChange((start, end) => {
        this.selectedStart = start >= 0 && end > start ? start : 0;
        this.selection = start >= 0 && end > start ? this.content.slice(start, end) : '';
      })
  }

  @Builder
  readingPane(source: boolean) {
    Scroll() {
      Column() {
        if (this.previewError.length === 0 && this.content.length === 0) {
          emptyState({ appearance: this.appearance, icon: $r('sys.symbol.doc_text'), title: t("空文件"),
            caption: this.files?.isCloudPath(this.selected) && this.version.length === 0 ? '' : t("点右上角“编辑”开始写内容。") })
        } else if (source) {
          this.textSource()
        } else if (this.csv.length > 0) {
          DataTable({ header: this.csv[0], rows: sortedDelimitedRows(this.csv, this.csvSortColumn, this.csvAscending, this.csvNumeric),
            numeric: this.csvNumeric, sortColumn: this.csvSortColumn, ascending: this.csvAscending,
            onHeaderTap: (column: number) => this.sortTable(column), maxHeight: 4000 })
        } else if (MARKDOWN_FILE.test(this.selected)) {
          MarkdownView({ content: this.content, fontSize: 15 })
        } else {
          this.textSource()
        }
      }.width('100%').padding({ left: Space.page, right: Space.page, top: Space.sm, bottom: Space.xl })
    }.width('100%').height('100%').scrollBar(BarState.Auto).align(Alignment.Top)
      .edgeEffect(this.desktop ? EdgeEffect.None : EdgeEffect.Spring)
      .opacity(1 - this.modeShift * 0.35).translate({ y: this.modeShift * (this.desktop ? 3 : 6) })
      // Move the segmented thumb, but never composite two layers of text.
      // Hidden keeps both layouts and their native scroll positions intact.
      .visibility(this.showSource === source ? Visibility.Visible : Visibility.Hidden)
      .accessibilityLevel(this.showSource === source ? 'auto' : 'no-hide-descendants')
  }

  @Builder
  preview() {
    Column() {
      Row({ space: 4 }) {
        Button({ type: ButtonType.Circle }) {
          chevronGlyph({ pointing: 'left', tint: $r('app.color.text_primary') })
        }.id('workspace-preview-back').fontFamily(this.appearance.fontFamily).width(this.desktop ? 32 : 44)
          .height(this.desktop ? 32 : 44).backgroundColor(Color.Transparent)
          .hoverEffect(HoverEffect.Highlight).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
          .accessibilityText(t('返回')).bindTips(t('返回'), { appearingTime: 550 }).onClick(() => this.closePreview())
        Column({ space: 1 }) {
          Text(this.fileName(this.selected)).fontFamily(this.appearance.fontFamily).fontSize(this.desktop ? 14 : 16)
            .fontWeight(FontWeight.Medium).maxLines(1).ellipsisMode(this.desktop ? EllipsisMode.CENTER : EllipsisMode.END)
            .textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor($r('app.color.text_primary'))
          if (!this.desktop || this.editing || this.officeDirty || this.directory || this.showOwner()) {
            Text(this.previewCaption())
              .fontFamily(this.appearance.fontFamily).fontSize(Font.caption).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              .fontColor(this.dirty() ? this.appearance.accent : $r('app.color.text_tertiary'))
          }
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        if (this.desktop && !this.editing && this.canReference()) {
          IconButton({ icon: $r('sys.symbol.quote'), label: this.selection ? t('引用选区') : t('引用'),
            compId: 'workspace-reference', diameter: 32, iconSize: 17, ghost: true, disabled: this.locked(),
            tint: this.selection ? this.appearance.accent : $r('app.color.text_primary'), onTap: () => this.reference() })
        }
        if (this.desktop && !this.editing && this.canOpenScript()) {
          IconButton({ icon: $r('sys.symbol.code_square'), label: t('在 Linux 中编辑'), compId: 'workspace-open-script',
            diameter: 32, iconSize: 18, ghost: true, disabled: this.locked(), tint: this.appearance.accent,
            onTap: () => this.onLinuxScript(this.selected, this.content, this.version) })
        }
        if (this.editing) {
          Button(this.busy ? t("保存中…") : t("保存")).fontFamily(this.appearance.fontFamily).id('workspace-edit-save').attributeModifier(Btn.primarySmall)
            .enabled(!this.locked() && !this.editorComposing)
            .bindTips(this.desktop ? t('保存') + ' · Ctrl+S' : t('保存'), { appearingTime: 500 }).onClick(() => this.save())
        } else if (this.imagePath.length === 0 && this.previewError.length === 0 && !isDocumentPath(this.selected) && !this.selected.startsWith('attachments/') &&
          (!this.files?.isCloudPath(this.selected) || this.version.length > 0)) {
          Button(t("编辑")).fontFamily(this.appearance.fontFamily).id('workspace-edit-save').attributeModifier(Btn.tonalSmall).enabled(!this.locked())
            .onClick(() => { this.focusNewEditor = this.desktop; this.editing = true; })
        }
        if (!this.editing && (this.baseline?.existed || this.menuFileActions() || this.linuxActions())) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.ellipsis_circle')).fontSize(this.desktop ? 18 : 22)
              .fontColor([$r('app.color.text_primary')]).accessibilityLevel('no')
          }.fontFamily(this.appearance.fontFamily).id('workspace-backup-menu').width(this.desktop ? 32 : 44).height(this.desktop ? 32 : 44)
            .backgroundColor(Color.Transparent).accessibilityText(t('文件操作')).bindTips(t('文件操作'), { appearingTime: 550 })
            .hoverEffect(this.locked() ? HoverEffect.None : HoverEffect.Highlight)
            .clickEffect(!this.locked() && this.appearance.effectStrength > 0 ? Motion.press : null)
            .enabled(!this.locked())
            .bindMenu(this.fileMenu, { systemMaterial: this.appearance.menu, mask: false })
        }
        if (this.embedded && !this.tabbed && !(this.returnFromPreview && this.initialPath === this.selected)) {
          IconButton({ icon: $r('sys.symbol.xmark'), label: t('关闭文件'), compId: 'close-workbench-file-preview',
            disabled: this.busy, onTap: () => this.requestClose() })
        }
      }.width('100%').height(this.desktop ? 50 : 56).padding({ left: 4, right: this.desktop ? 8 : Space.page })
      if (this.previewError.length > 0) {
        Column() {
          noticeBanner({ appearance: this.appearance, text: this.previewError })
        }.width('100%').padding({ left: Space.page, right: Space.page })
      } else if (!this.editing && this.files?.isCloudPath(this.selected) && !isDocumentPath(this.selected) && this.version.length === 0) {
        Column() {
          noticeBanner({ appearance: this.appearance, text: t('服务器未提供文件版本，此文件仅供预览。'), danger: false, icon: $r('sys.symbol.lock') })
        }.width('100%')
          .padding({ left: Space.page, right: Space.page })
      }
      if (this.editing) {
        TextArea({ text: this.content, placeholder: t("开始输入…") }).fontFamily(this.appearance.fontFamily).id('workspace-content')
          .fontSize(15).lineHeight(24).layoutWeight(1).width('100%').maxLength(32000).defaultFocus(true)
          .backgroundColor(Color.Transparent).borderRadius(0).padding({ left: Space.page, right: Space.page, top: Space.sm })
          .fontColor($r('app.color.text_primary')).placeholderColor($r('app.color.text_tertiary'))
          .onVisibleAreaChange([0], (visible: boolean) => {
            if (visible && this.focusNewEditor && this.previewing && this.editing) {
              this.focusNewEditor = false;
              this.focusWorkspaceField('workspace-content');
            }
          })
          .onKeyEvent((event: KeyEvent) => this.editorKey(event))
          .onChange((value: string, preview?: PreviewText) => {
            this.editorComposing = !!preview?.value;
            if (!this.editorComposing) { this.content = value; }
          })
          .onBlur(() => { this.editorComposing = false; })
      } else if (this.imagePath.length > 0) {
        Stack() {
          Image('file://' + this.imagePath).width('100%').height('100%').objectFit(ImageFit.Contain)
            .onComplete((event) => { if (event?.loadingStatus === 1) { this.imageDecoded = true; } })
            .onError(() => { this.previewError = t('图片加载失败'); })
          if (!this.imageDecoded && !this.previewError) {
            Stack() { ShuffleLoader({ diameter: 32, label: t('等待中') }) }
              .width('100%').height('100%').backgroundColor($r('app.color.page_background'))
              .hitTestBehavior(HitTestMode.None).transition(Motion.loadingExit)
          }
        }.width('100%').layoutWeight(1)
      } else if (this.officeSource) {
        ForEach([this.officeSource], (source: OfficePreviewSource) => {
          Column() {
            OfficePreview({ source: source, annotations: source.threadId === this.app.active.id ? this.app.draftAnnotations : [],
              focusRequest: this.slideFocus,
              imagePaths: this.directoryEntries.filter((entry: WorkspaceEntry) => entry.kind === 'file' && IMAGE_FILE.test(entry.name))
                .map((entry: WorkspaceEntry) => this.join(entry.name)),
              onAnnotation: (target, comment) => this.annotateOffice(source, target, comment),
              slideCopy: !this.files?.canReplacePresentation(source.path),
              onSlideSave: (bytes) => this.savePresentation(bytes),
              onSlideDirty: (dirty) => { this.officeDirty = dirty; },
              onSlideAsset: (request, cancellation) => this.presentationAsset(request, cancellation),
              onSlideComments: (items) => this.queuePresentationComments(source.threadId, items) })
          }.width('100%').layoutWeight(1)
            .bindSheet($$this.showImagePicker, this.presentationImagePicker(), { radius: Radius.sheet, title: { title: t('选图') },
              height: SheetSize.LARGE, showClose: true, systemMaterial: this.appearance.surface,
              onDisappear: () => this.imagePickerClosed() })
        }, (source: OfficePreviewSource) => source.path + ':' + source.version)
      } else if (HTML_FILE.test(this.selected) && !this.previewError) {
        ForEach([this.selected], (path: string) => {
          Column() {
            HtmlFilePreview({ app: this.app, content: this.htmlPreviewContent(), threadId: this.fileThreadId,
              path: path, version: this.version })
          }.width('100%').layoutWeight(1)
        }, (path: string) => path + ':' + this.version)
      } else {
        if (this.tableError) {
          Column() {
            noticeBanner({ appearance: this.appearance, text: this.tableError })
          }.width('100%').padding({ left: Space.page, right: Space.page, bottom: Space.sm })
        } else if (!this.previewError && this.content && (this.csv.length > 0 || MARKDOWN_FILE.test(this.selected))) {
          this.textModes()
        }
        // Independent native scroll offsets keep each reading position across switches.
        Stack() {
          this.readingPane(false)
          if (this.sourceMounted) { this.readingPane(true) }
        }.layoutWeight(1).width('100%').clip(true)
      }
      if (!this.desktop && !this.editing && this.officeSource?.format !== 'pptx') {
        Row() {
          if (this.canReference()) {
            this.toolbarButton($r('sys.symbol.quote'), t("引用"), 'workspace-reference', false, () => this.reference(), true)
          }
          if (this.canOpenScript()) {
            this.toolbarButton($r('sys.symbol.code_square'), 'Linux', 'workspace-open-script', false,
              () => this.onLinuxScript(this.selected, this.content, this.version))
          }
          if (!this.files?.isCloudPath(this.selected)) {
            this.toolbarButton($r('sys.symbol.share'), t("分享"), 'workspace-share', false, () => this.fileAction('share', this.selected))
            this.toolbarButton($r('sys.symbol.square_and_arrow_down'), t("导出"), 'workspace-export', false,
              () => this.fileAction('export', this.selected))
            this.toolbarButton($r('sys.symbol.trash'), t("删除"), 'workspace-delete', true, () => this.confirmDelete(this.selected))
          }
        }.width('100%').padding({ left: Space.page, right: Space.page })
        .border({ width: { top: 0.5 }, color: $r('app.color.divider') })
      }
    }.width('100%').height('100%').backgroundColor(this.embedded ? $r('app.color.surface') : $r('app.color.page_background'))
    .padding({ top: this.embedded ? 0 : this.insetTop, bottom: this.editing ? 0 : this.insetBottom })
  }

  @Builder
  sortControls() {
    Row({ space: Space.xs }) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: Space.xs }) {
          Text(this.sortLabel(this.sort.field)).fontFamily(this.appearance.fontFamily).fontSize(Font.small)
            .fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary')).maxLines(1)
          chevronGlyph({ subtle: true, tint: $r('app.color.text_secondary'), scale: 0.8, angle: this.sortMenuOpen ? 180 : 0,
            animation: this.appearance.effectStrength > 0 ? { duration: Motion.medium, curve: Motion.standard } : null })
        }
      }.id('workspace-sort').height(this.desktop ? 32 : 44).padding({ left: Space.sm, right: Space.sm })
        .attributeModifier(this.sortMenuOpen ? Styles.ghostActive : Styles.ghost)
        .accessibilityText(t('按{0}排序', [this.sortLabel(this.sort.field)]))
        .bindMenu(this.sortMenu, {
          placement: Placement.BottomRight, systemMaterial: this.appearance.menu, mask: false,
          onWillAppear: () => { this.sortMenuOpen = true; },
          onWillDisappear: () => { this.sortMenuOpen = false; }
        })
      Button({ type: ButtonType.Normal }) {
        SymbolGlyph($r('sys.symbol.arrow_down')).fontSize(17).fontColor([this.appearance.accent])
          .rotate({ angle: this.sort.descending ? 0 : 180 })
          .animation(this.appearance.effectStrength > 0 ? { duration: Motion.medium, curve: Motion.standard } : null)
          .accessibilityLevel('no')
      }.id('workspace-sort-direction').width(this.desktop ? 32 : 44).height(this.desktop ? 32 : 44)
        .padding(0).attributeModifier(Styles.ghost)
        .accessibilityText(this.sort.descending ? t('降序') : t('升序')).accessibilityDescription(t('切换排序方向'))
        .bindTips(this.sort.descending ? t('降序') : t('升序'), { appearingTime: 550 })
        .onClick(() => this.changeSort(this.sort.field, !this.sort.descending))
    }.flexShrink(0)
  }

  @Builder
  desktopActions() {
    Row({ space: 4 }) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.plus')).fontSize(14).fontColor([this.appearance.onAccentContainer])
            .accessibilityLevel('no')
          Text(t('新建笔记')).fontFamily(this.appearance.fontFamily).fontSize(13).fontColor(this.appearance.onAccentContainer)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
        }
      }.id('workspace-new').height(32).padding({ left: 10, right: 10 }).borderRadius(Radius.sm).flexShrink(1)
        .enabled(!this.locked() && !this.listingPending).backgroundColor(this.appearance.accentContainer)
        .hoverEffect(HoverEffect.Highlight).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
        .accessibilityText(t('新建笔记')).onClick(() => this.newNote())
      if (this.canCreatePresentation()) {
        IconButton({ icon: $r('sys.symbol.display'), label: t('新建演示稿'), compId: 'workspace-new-pptx',
          diameter: 32, iconSize: 17, ghost: true, disabled: this.locked() || this.listingPending,
          onTap: () => this.newPresentation() })
      }
      if (!this.files?.isCloudPath(this.directory)) {
        IconButton({ icon: $r('sys.symbol.square_and_arrow_down'), label: t('导入文件'),
          compId: 'workspace-import', diameter: 32, iconSize: 17, ghost: true, disabled: this.locked() || this.listingPending,
          onTap: () => this.importFiles() })
      }
      IconButton({ icon: $r('sys.symbol.arrow_clockwise'), label: t('刷新'), compId: 'workspace-refresh',
        diameter: 32, iconSize: 16, ghost: true, disabled: this.locked() || this.listingPending,
        onTap: () => { this.error = ''; this.refresh(); } })
      Blank().layoutWeight(1)
      this.sortControls()
    }.padding({ left: 10, right: 8, top: 8, bottom: 4 }).width('100%')
  }

  @Builder
  fileSearch() {
    Row({ space: 6 }) {
      if (this.desktop) {
        SymbolGlyph($r('sys.symbol.magnifyingglass')).fontSize(15).fontColor([$r('app.color.text_secondary')])
          .margin({ left: 11 }).accessibilityLevel('no')
        TextInput({ text: this.fileQuery, placeholder: t('查找当前目录中的文件') }).id('workspace-search')
          .fontFamily(this.appearance.fontFamily).fontSize(13).height(34).layoutWeight(1).padding(0)
          .fontColor($r('app.color.text_primary')).backgroundColor(Color.Transparent).enterKeyType(EnterKeyType.Go)
          .cancelButton({ style: CancelButtonStyle.INPUT }).accessibilityText(t('查找当前目录中的文件'))
          .onChange((value: string, preview?: PreviewText) => {
            this.fileComposing = !!preview?.value;
            if (!this.fileComposing) { this.filterFiles(value); }
          })
          .onVisibleAreaChange([0], (visible: boolean) => {
            this.fileSearchVisible = visible;
            if (visible) { this.focusFileSearch(); }
          })
          .onKeyEvent((event: KeyEvent) => this.fileKey(event)).onSubmit(() => this.confirmFile())
          .onFocus(() => { this.fileSearchFocused = true; this.swipeRow = ''; })
          .onBlur(() => { this.fileSearchFocused = false; this.fileComposing = false; })
      } else {
        Search({ value: this.fileQuery, placeholder: t('查找当前目录中的文件') }).id('workspace-search')
          .textFont({ family: this.appearance.fontFamily, size: 14 }).height(40).layoutWeight(1)
          .backgroundColor(Color.Transparent).onChange((value: string) => this.filterFiles(value))
          .onSubmit(() => this.getUIContext().getFocusController().clearFocus())
          .onFocus(() => { this.fileSearchFocused = true; this.swipeRow = ''; })
          .onBlur(() => { this.fileSearchFocused = false; })
      }
      Text(this.entryCount === 1 ? t('1 项') : t('{0} 项', [this.entryCount])).fontSize(Font.caption).maxLines(1)
        .fontFamily(this.appearance.fontFamily).margin({ right: 14 })
        .fontColor(this.fileQuery.trim() ? this.appearance.accent : $r('app.color.text_secondary'))
    }.height(this.desktop ? 34 : 42).width('100%').borderRadius(this.desktop ? Radius.sm : 21)
      .backgroundColor($r('app.color.surface_variant'))
      .outline({ width: this.fileSearchFocused ? 1 : 0, color: this.appearance.accentOutline, radius: this.desktop ? Radius.sm : 21 })
      .animation(this.appearance.effectStrength > 0 ? { duration: Motion.fast, curve: Motion.standard } : null)
  }

  @Builder
  listing() {
      Column() {
        if (this.desktop) { this.desktopActions() }
        if (this.directory || this.showOwner() || (!this.desktop && !this.embedded)) {
          Row({ space: Space.sm }) {
            if (this.directory) {
              this.breadcrumbs()
            } else if (this.showOwner()) {
              SymbolGlyph(this.ownerProject ? $r('sys.symbol.folder') : $r('sys.symbol.ellipsis_message'))
                .fontSize(15).fontColor([$r('app.color.text_secondary')]).margin({ left: Space.sm }).accessibilityLevel('no')
              Text(this.ownerName()).id('workspace-owner').fontFamily(this.appearance.fontFamily).fontSize(Font.small)
                .fontColor($r('app.color.text_secondary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1).height(this.desktop ? 30 : 44)
            } else {
              Blank().layoutWeight(1)
            }
            if (!this.desktop && (!this.embedded || this.tabbed)) {
              this.sortControls()
            }
          }.width('100%').padding({ left: Space.sm, right: Space.page })
        }
        if (this.desktop || this.entryCount > 0 || this.fileQuery || this.listingPending) {
          Column() { this.fileSearch() }.width('100%')
            .padding({ left: this.desktop ? 10 : Space.page, right: this.desktop ? 10 : Space.page, top: 4, bottom: 9 })
        }
        if (this.error || this.listingError) {
          Column() {
            noticeBanner({ appearance: this.appearance, text: this.error || this.listingError, actionLabel: this.error ? t("关闭") : t('重试'),
              onAction: () => { if (this.error) { this.error = ''; } else { this.refresh(); } } })
          }.width('100%')
            .padding({ left: Space.page, right: Space.page, bottom: Space.sm })
        }
        Refresh({ refreshing: $$this.refreshing }) {
          Stack({ alignContent: Alignment.Top }) {
            List({ scroller: this.listScroller }) {
              if (!this.listingPending && this.entryCount === 0 && !this.error && !this.listingError) {
                ListItem() {
                  if (this.fileQuery.trim()) {
                    emptyState({ appearance: this.appearance, icon: $r('sys.symbol.magnifyingglass'), title: t('没有匹配的文件'), compact: true,
                      actionLabel: t('清空搜索'), actionId: 'workspace-clear-search', onAction: () => this.filterFiles('') })
                  } else {
                    emptyState({ appearance: this.appearance, icon: $r('sys.symbol.folder'),
                      title: this.directory ? t("文件夹是空的") : t("这里还没有文件"),
                      caption: this.files?.isCloudPath(this.directory) ? t('在此新建的笔记会保存到 WebDAV。') :
                        this.canCreatePresentation() ? t('导入文件，或创建笔记与演示稿。') :
                          t("导入资料或新建笔记；助手在对话中写入的文件也会出现在这里。") })
                  }
                }
              }
              LazyForEach(this.entrySource, (entry: WorkspaceEntry) => {
                ListItem() {
                  if (entry.kind === 'file' && !this.files?.isCloudPath(this.join(entry.name))) {
                    SwipeRow({ rowKey: this.join(entry.name), label: entry.name, radius: 0, highlighted: this.highlighted(entry),
                      activeRow: this.swipeRow, disabled: this.locked(), onOpen: (key: string) => { this.swipeRow = key; },
                      onShare: () => this.fileAction('share', this.join(entry.name)),
                      onExport: () => this.fileAction('export', this.join(entry.name)),
                      onDelete: () => this.confirmDelete(this.join(entry.name)) }) {
                      this.entryRow(entry)
                    }
                  } else {
                    this.entryRow(entry)
                  }
                }
              }, (entry: WorkspaceEntry) => entry.kind + ':' + entry.modifiedAt + ':' + entry.bytes + ':' + this.join(entry.name))
            }.width('100%').height('100%').cachedCount(4)
            .divider({ strokeWidth: 0.5, color: $r('app.color.divider'), startMargin: 68, endMargin: Space.page })
            .scrollBar(BarState.Auto).edgeEffect(this.desktop ? EdgeEffect.None : EdgeEffect.Spring).contentEndOffset(Space.lg)
            .onScrollIndex((first: number, last: number) => { this.pageSize = Math.max(1, last - first); })
            .translate({ x: this.folderShift }).opacity(this.folderShift ? (this.desktop ? 0.74 : 0.4) : 1)
            if (this.listingPending && this.entryCount === 0) {
              Column() {
                Row({ space: Space.sm }) {
                  ShuffleLoader({ diameter: 20, label: t('等待中') })
                  Text(this.files?.isCloudPath(this.directory) ? t('正在读取云端目录…') : t('正在读取目录…'))
                    .fontFamily(this.appearance.fontFamily).fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
                }.id('workspace-list-loading').justifyContent(FlexAlign.Center).padding(Space.xl)
              }.width('100%').height('100%').backgroundColor($r('app.color.page_background')).transition(Motion.loadingExit)
            }
          }.width('100%').height('100%')
        }.layoutWeight(1).pullToRefresh(!this.desktop).onRefreshing(() => { this.error = ''; this.refresh(); })
        if (!this.desktop) {
          BottomBar() {
            Row({ space: Space.md }) {
              if (this.canCreatePresentation()) {
                IconButton({ icon: $r('sys.symbol.square_and_arrow_down'), label: t('导入文件'), compId: 'workspace-import',
                  diameter: 48, iconSize: 20, fill: $r('app.color.surface_variant'), disabled: this.locked() || this.listingPending,
                  onTap: () => this.importFiles() })
                Button(t('新建 PPT')).fontFamily(this.appearance.fontFamily).id('workspace-new-pptx')
                  .attributeModifier(Btn.tonal).height(48).layoutWeight(1).accessibilityText(t('新建演示稿'))
                  .enabled(!this.locked() && !this.listingPending).onClick(() => this.newPresentation())
              } else if (!this.files?.isCloudPath(this.directory)) {
                Button(this.busy ? t("处理中…") : t("导入文件")).fontFamily(this.appearance.fontFamily).id('workspace-import')
                  .attributeModifier(Btn.tonal).height(48).layoutWeight(1)
                  .enabled(!this.locked() && !this.listingPending).onClick(() => this.importFiles())
              }
              Button(t("新建笔记")).fontFamily(this.appearance.fontFamily).id('workspace-new').attributeModifier(Btn.primary).layoutWeight(1)
                .enabled(!this.locked() && !this.listingPending).onClick(() => this.newNote())
            }.width('100%')
          }
        }
      }.width('100%').height('100%')

  }

  build() {
    if (this.directImage) {
      NavDestination() {
        Stack() {
          if (this.previewing) { Column() { this.preview() }.width('100%').height('100%').transition(Motion.contentEnter) }
          else { ShuffleLoader({ diameter: 32, label: t('等待中') }).transition(Motion.loadingExit) }
        }.width('100%').height('100%')
      }.hideTitleBar(true).backgroundColor($r('app.color.page_background'))
        .onBackPressed(() => this.previewing && this.busy)
    } else if (this.embedded) {
      Stack() {
      Column() {
        if (!this.tabbed) {
          Row({ space: Space.xs }) {
            Text(this.workspaceTitle).fontSize(16).fontWeight(FontWeight.Medium).maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1).fontColor($r('app.color.text_primary'))
            this.sortControls()
            IconButton({ icon: $r('sys.symbol.xmark'), label: t('关闭文件'), compId: 'close-workbench-files',
              ghost: true, disabled: this.busy, onTap: () => this.requestClose() })
          }.height(56).width('100%').padding({ left: 16, right: 6 })
            .border({ width: { bottom: 0.5 }, color: $r('app.color.divider') })
        }
        Column() { this.listing() }.layoutWeight(1).width('100%')
      }.width('100%').height('100%').backgroundColor($r('app.color.surface'))
        .enabled(!this.previewing && !this.previewPresent)
        .accessibilityLevel(this.previewing || this.previewPresent ? 'no-hide-descendants' : 'auto')
      Stack() {
      AnimatedPage({ visible: this.previewing,
        onPresenceChanged: (present: boolean) => this.previewPresenceChanged(present) }) { this.preview() }
      }.width('100%').height('100%').hitTestBehavior(this.previewing ? HitTestMode.Default : HitTestMode.None)
      }.width('100%').height('100%')
    } else {
    NavDestination() {
      Column() { this.listing() }.width('100%').height('100%')
      .bindContentCover($$this.previewing, this.preview(), {
        modalTransition: ModalTransition.DEFAULT, backgroundColor: $r('app.color.page_background'),
        onWillDismiss: (action: DismissContentCoverAction) => { if (this.dirty()) { this.closePreview(); } else { action.dismiss(); } }
      })
    }
    .title(this.crumbs().length > 0 ? this.crumbs()[this.crumbs().length - 1] : this.workspaceTitle, { systemMaterial: this.appearance.control })
    .backgroundColor($r('app.color.page_background'))
    // Back goes up one folder before leaving the page, matching system file managers.
    .onBackPressed(() => {
      if (this.fileQuery) { this.filterFiles(''); return true; }
      if (!this.directory) { return false; }
      this.go(this.crumbs().slice(0, -1).join('/')); return true;
    })
    }
  }
}
