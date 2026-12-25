import { ShuffleLoader } from '../common/ShuffleLoader';
import { PageStyles } from '../common/PageStyles';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { t } from '../model/I18n';
import { common } from '@kit.AbilityKit';
import { ChatViewModel } from '../viewmodel/ChatViewModel';
import { StorageUsage } from '../services/StorageUsage';
import { Cancellation } from '../services/Cancellation';
import { StorageCategorySummary, StorageEntry, StorageEntryResult, StorageReport, emptyStorageEntryResult,
  emptyStorageReport, storageCategoryKey, storageSize } from '../model/StoragePlan';
import { Motion, Btn, Font, Radius, Space } from '../common/Theme';
import { noticeBanner, emptyState, GroupCard, IconButton, NavRow, rowDivider, statusTag } from '../common/Widgets';

function categoryIcon(id: string): Resource {
  if (id === 'sessions') { return $r('sys.symbol.ellipsis_message'); }
  if (id === 'workspace') { return $r('sys.symbol.folder'); }
  if (id === 'attachments') { return $r('sys.symbol.doc'); }
  if (id === 'backups') { return $r('sys.symbol.archivebox'); }
  if (id === 'usage') { return $r('sys.symbol.clock'); }
  if (id === 'diagnostics') { return $r('sys.symbol.wrench_and_screwdriver'); }
  if (id === 'cache') { return $r('sys.symbol.rectangle_stack'); }
  return $r('sys.symbol.doc_text');
}

@Component
export struct StoragePanel {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @StorageProp('tinybot.storage.revision') @Watch('storageChanged') private storageRevision: number = 0;
  @ObjectLink app: ChatViewModel;
  onCategory: (id: string) => void = () => {};
  @State private report: StorageReport = emptyStorageReport();
  @State private loading: boolean = true;
  @State private error: string = '';
  @State private status: string = '';
  @State private busy: boolean = false;
  private mounted: boolean = false;
  private scanRequest?: Cancellation;

  aboutToAppear(): void { this.mounted = true; this.scan(); }
  aboutToDisappear(): void { this.mounted = false; this.scanRequest?.cancel(); this.scanRequest = undefined; }
  private context(): common.UIAbilityContext { return this.getUIContext().getHostContext() as common.UIAbilityContext; }
  private locked(): boolean { return this.app.busy || this.busy; }
  // A category page deletes an item; refresh the overview underneath it right away.
  private storageChanged(): void { if (this.mounted) { this.scan(); } }

  private async scan(): Promise<void> {
    this.scanRequest?.cancel();
    const request = new Cancellation();
    this.scanRequest = request;
    this.loading = true; this.error = '';
    try {
      const report = await StorageUsage.scan(this.context(), await this.app.storageIndex('overview', request), request);
      if (this.scanRequest === request) { this.report = report; }
    } catch (error) {
      if (this.scanRequest === request) { this.error = (error as Error).message; }
    } finally {
      if (this.scanRequest === request) { this.scanRequest = undefined; this.loading = false; }
    }
  }

  private confirmClean(): void {
    if (this.locked() || this.report.safeBytes <= 0) { return; }
    this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface, title: t('清理这些数据？'),
      message: t('将删除缓存、临时文件、未使用的附件和已删除会话残留的工作区，共 {0}。聊天记录和工作区文件不会被删除。', [storageSize(this.report.safeBytes)]),
      primaryButton: { value: t('取消'), action: () => {} },
      secondaryButton: { value: t('清理'), fontColor: $r('app.color.danger'), action: () => this.clean() } });
  }

  private async clean(): Promise<void> {
    if (this.locked()) { return; }
    this.busy = true; this.status = ''; this.error = '';
    try {
      const result = await StorageUsage.cleanSafe(this.context(), await this.app.storageIndex('overview'));
      let message = result.failed > 0 ? t('已释放 {0}，有 {1} 项未能删除。', [storageSize(result.freedBytes), result.failed])
        : t('已释放 {0}。', [storageSize(result.freedBytes)]);
      if (result.incomplete) { message = t('部分目录无法读取，清理可能不完整。') + ' ' + message; }
      this.status = message;
      if (this.mounted) { await this.scan(); }
    } catch (error) { this.error = (error as Error).message; }
    finally { if (this.mounted) { this.busy = false; } }
  }

  private deviceKnown(): boolean {
    return this.report.deviceBytes > 0 && this.report.freeBytes > 0 && this.report.freeBytes <= this.report.deviceBytes;
  }
  private deviceUsed(): number { return this.deviceKnown() ? this.report.deviceBytes - this.report.freeBytes : 0; }
  private devicePercent(): number {
    if (!this.deviceKnown()) { return 0; }
    return Math.min(100, Math.round(this.deviceUsed() / this.report.deviceBytes * 100));
  }

  @Builder
  summary() {
    GroupCard() {
      Column({ space: Space.md }) {
        Row() {
          Column({ space: 2 }) {
            Text(t('应用占用')).fontFamily(this.appearance.fontFamily).fontSize(13).fontColor($r('app.color.text_secondary'))
            Text(this.report.bundle ? storageSize(this.report.bundle.totalBytes) : '—').fontFamily(this.appearance.fontFamily)
              .fontSize(28).fontWeight(FontWeight.Bold).fontColor($r('app.color.text_primary'))
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          if (this.deviceKnown()) {
            Column({ space: 2 }) {
              Text(t('设备可用')).fontFamily(this.appearance.fontFamily).fontSize(13).fontColor($r('app.color.text_secondary'))
              Text(storageSize(this.report.freeBytes)).fontFamily(this.appearance.fontFamily)
                .fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
            }.alignItems(HorizontalAlign.End)
          }
        }.width('100%')
        if (this.report.bundle && this.deviceKnown()) {
          Progress({ value: this.report.bundle.totalBytes, total: this.report.deviceBytes, type: ProgressType.Linear })
            .width('100%').color(this.appearance.accent).backgroundColor($r('app.color.surface_variant'))
          Text(t('Tinybot 占设备空间 {0}% · 设备整体已用 {1}%',
            [this.report.bundle.totalBytes > 0 && this.report.bundle.totalBytes / this.report.deviceBytes < 0.0001 ? '<0.01' :
              (this.report.bundle.totalBytes / this.report.deviceBytes * 100).toFixed(2), this.devicePercent()])).fontFamily(this.appearance.fontFamily)
            .fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
        }
        if (this.report.bundle) {
          Text(t('安装文件 {0} · 数据 {1} · 系统缓存 {2}', [storageSize(this.report.bundle.appBytes),
            storageSize(this.report.bundle.dataBytes), storageSize(this.report.bundle.cacheBytes)]))
            .fontFamily(this.appearance.fontFamily).fontSize(Font.caption).lineHeight(18).fontColor($r('app.color.text_secondary'))
        } else if (!this.loading && this.error.length === 0) {
          Text(t('无法读取系统存储统计')).fontFamily(this.appearance.fontFamily)
            .fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
        }
      }.width('100%').padding(Space.lg)
    }
  }

  @Builder
  cleanCard() {
    GroupCard() {
      Column({ space: Space.md }) {
        Row({ space: Space.md }) {
          Column({ space: 3 }) {
            Row({ space: Space.sm }) {
              Text(t('建议清理')).fontFamily(this.appearance.fontFamily).fontSize(Font.body).fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.text_primary'))
              if (this.report.safeBytes > 0) {
                statusTag({ appearance: this.appearance, text: t('可释放 {0}', [storageSize(this.report.safeBytes)]), strong: true })
              }
            }.width('100%')
            Text(t('缓存、临时文件、未使用的附件和已删除会话残留的工作区。聊天记录与工作区文件不会被删除。'))
              .fontFamily(this.appearance.fontFamily).fontSize(Font.caption).lineHeight(18)
              .fontColor($r('app.color.text_secondary'))
            if (this.report.safeBytes > 0) {
              Text(t('缓存 {0} · 未使用附件 {1} · 残留工作区 {2}', [storageSize(this.report.cacheCleanBytes),
                storageSize(this.report.orphanAttachmentBytes), storageSize(this.report.orphanWorkspaceBytes)]))
                .fontFamily(this.appearance.fontFamily).fontSize(Font.caption).lineHeight(18)
                .fontColor($r('app.color.text_tertiary'))
            }
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          if (this.busy) {
            LoadingProgress().width(24).height(24).color(this.appearance.accent).transition(Motion.loadingExit)
          }
        }.width('100%').alignItems(VerticalAlign.Top)
        Button(t('清理')).fontFamily(this.appearance.fontFamily).id('clean-storage').attributeModifier(Btn.primarySmall)
          .enabled(!this.locked() && this.report.safeBytes > 0 && !this.loading)
          .onClick(() => this.confirmClean())
      }.width('100%').padding(Space.lg)
    }
  }

  @Builder
  categories() {
    GroupCard({ title: t('占用明细'), caption: t('已分类 {0} · 点按类别查看占用最大的文件',
      [storageSize(this.report.categorizedBytes)]) }) {
      Column() {
        ForEach(this.report.categories, (item: StorageCategorySummary, index: number) => {
          if (index > 0) { rowDivider(Space.lg, Space.lg) }
          NavRow({ title: t(storageCategoryKey(item.id)), icon: categoryIcon(item.id), value: storageSize(item.bytes),
            subtitle: t('{0} 个文件', [item.files]), compId: 'storage-category-' + item.id,
            disabled: this.loading, onTap: () => this.onCategory(item.id) })
        }, (item: StorageCategorySummary) => item.id + ':' + item.bytes + ':' + item.files)
      }
    }
  }

  build() {
    Scroll() {
      Column({ space: Space.md }) {
        if (this.loading) {
          Row({ space: Space.sm }) {
            ShuffleLoader({ diameter: 20, label: t('正在统计存储占用…') })
            Text(t('正在统计存储占用…')).fontFamily(this.appearance.fontFamily).fontSize(13)
              .fontColor($r('app.color.text_secondary'))
          }.width('100%').padding({ top: Space.sm }).transition(Motion.loadingExit)
        }
        if (this.status.length > 0) {
          noticeBanner({ appearance: this.appearance, text: this.status, danger: false, compId: 'storage-status' })
        }
        if (this.error.length > 0) { noticeBanner({ appearance: this.appearance, text: this.error, compId: 'storage-error' }) }
        if (this.report.incomplete) {
          noticeBanner({ appearance: this.appearance, text: t('部分目录无法读取，统计结果可能不完整。'), danger: false,
            icon: $r('sys.symbol.exclamationmark_circle'), compId: 'storage-incomplete' })
        }
        this.summary()
        this.cleanCard()
        this.categories()
        Row({ space: Space.sm }) {
          SymbolGlyph($r('sys.symbol.lock')).fontSize(16).fontColor([$r('app.color.text_secondary')])
          Text(t('删除会话、清理工作区或导出备份，请分别使用「会话」「文件」和「备份与恢复」。'))
            .fontFamily(this.appearance.fontFamily).fontSize(Font.caption).lineHeight(18).layoutWeight(1)
            .fontColor($r('app.color.text_secondary'))
        }.width('100%').alignItems(VerticalAlign.Top).padding(Space.md).borderRadius(Radius.md)
        .backgroundColor($r('app.color.surface_variant'))
        Button(t('重新统计')).fontFamily(this.appearance.fontFamily).id('refresh-storage').attributeModifier(Btn.tonalSmall)
          .enabled(!this.locked() && !this.loading).onClick(() => this.scan())
      }.width('100%').padding({ left: Space.page, right: Space.page, top: Space.sm, bottom: Space.xl }).attributeModifier(PageStyles.form)
    }.width('100%').height('100%').scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring).align(Alignment.Top)
  }
}

@Component
export struct StorageCategoryPanel {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink app: ChatViewModel;
  @Prop category: string = 'sessions';
  @State private result: StorageEntryResult = emptyStorageEntryResult();
  @State private loading: boolean = true;
  @State private error: string = '';
  @State private status: string = '';
  @State private busy: boolean = false;
  private mounted: boolean = false;
  private loadRequest?: Cancellation;

  aboutToAppear(): void { this.mounted = true; this.load(); }
  aboutToDisappear(): void { this.mounted = false; this.loadRequest?.cancel(); this.loadRequest = undefined; }
  private context(): common.UIAbilityContext { return this.getUIContext().getHostContext() as common.UIAbilityContext; }
  private locked(): boolean { return this.app.busy || this.busy; }

  private note(): string {
    if (this.category === 'sessions') { return t('会话文件由应用维护，不能单独删除。'); }
    if (this.category === 'workspace') { return t('工作区文件请在文件面板中管理；已删除会话残留的文件可以直接删除，整个目录请使用“建议清理”。'); }
    if (this.category === 'attachments') { return t('只删除没有被任何会话引用的附件；使用中的附件会保留。'); }
    if (this.category === 'backups') { return t('删除修改备份后，将无法再恢复对应的修改前内容。'); }
    if (this.category === 'cache') { return t('缓存可以随时清理；刚生成的文件稍后才会出现清理入口。'); }
    if (this.category === 'diagnostics') { return t('诊断日志在开发者模式中清除。'); }
    if (this.category === 'feedback') { return t('反馈附件随反馈记录管理。'); }
    return t('用量账本用于统计，不建议删除。');
  }

  private total(): number {
    let total = 0;
    for (const entry of this.result.entries) { total += entry.bytes; }
    return total;
  }

  private async load(): Promise<void> {
    this.loadRequest?.cancel();
    const request = new Cancellation();
    this.loadRequest = request;
    this.loading = true; this.error = '';
    try {
      const category = this.category;
      const index = await this.app.storageIndex(category, request);
      const result = await StorageUsage.entries(this.context(), index, category, request);
      if (this.loadRequest === request) { this.result = result; }
    } catch (error) {
      if (this.loadRequest === request) { this.error = (error as Error).message; }
    } finally {
      if (this.loadRequest === request) { this.loadRequest = undefined; this.loading = false; }
    }
  }

  private entryDetail(entry: StorageEntry): string {
    const parts = entry.label.split(' / ');
    if (parts.length < 2) { return entry.detail; }
    const folders = parts.slice(1).join(' / ').split('/');
    const folder = folders.length > 1 ? folders[folders.length - 2] : '';
    const context = folder.replace(/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/ig,
      (id: string): string => id.slice(0, 8));
    return parts[0] + (context ? ' · ' + context : '');
  }

  private confirmDelete(entry: StorageEntry): void {
    if (this.locked()) { return; }
    const warning = entry.directory ? t('将删除整个残留工作区，删除后无法恢复。') : t('删除后无法恢复。');
    this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface, title: t('删除这项？'),
      message: entry.label + '\n' + warning,
      primaryButton: { value: t('取消'), action: () => {} },
      secondaryButton: { value: t('删除'), fontColor: $r('app.color.danger'), action: () => this.remove(entry) } });
  }

  private async remove(entry: StorageEntry): Promise<void> {
    if (this.locked()) { return; }
    this.busy = true; this.error = ''; this.status = '';
    try {
      const result = await StorageUsage.remove(this.context(), [entry], await this.app.storageIndex(entry.category));
      if (result.removed > 0 || result.freedBytes > 0) {
        this.status = result.failed > 0
          ? t('已释放 {0}，有 {1} 项未能删除。', [storageSize(result.freedBytes), result.failed])
          : t('已释放 {0}。', [storageSize(result.freedBytes)]);
        AppStorage.setOrCreate('tinybot.storage.revision', Date.now());
      } else { this.error = t('未能删除，请稍后重试。'); }
      if (this.mounted) { await this.load(); }
    } catch (error) { this.error = (error as Error).message; }
    finally { if (this.mounted) { this.busy = false; } }
  }

  build() {
    Scroll() {
      Column({ space: Space.md }) {
        GroupCard() {
          Column({ space: 4 }) {
            Row() {
              Text(t(storageCategoryKey(this.category))).fontFamily(this.appearance.fontFamily)
                .fontSize(Font.body).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary')).layoutWeight(1)
              Text(storageSize(this.total())).fontFamily(this.appearance.fontFamily).fontSize(Font.body)
                .fontColor(this.appearance.accent)
            }.width('100%')
            Text(this.note()).fontFamily(this.appearance.fontFamily).fontSize(Font.caption).lineHeight(18)
              .fontColor($r('app.color.text_secondary'))
          }.width('100%').padding(Space.lg)
        }
        if (this.status.length > 0) {
          noticeBanner({ appearance: this.appearance, text: this.status, danger: false, compId: 'storage-category-status' })
        }
        if (this.error.length > 0) { noticeBanner({ appearance: this.appearance, text: this.error, compId: 'storage-category-error' }) }
        if (this.result.incomplete) {
          noticeBanner({ appearance: this.appearance, text: t('部分目录无法读取，统计结果可能不完整。'), danger: false,
            icon: $r('sys.symbol.exclamationmark_circle'), compId: 'storage-category-incomplete' })
        }
        if (this.loading) {
          Row({ space: Space.sm }) {
            ShuffleLoader({ diameter: 20, label: t('正在统计存储占用…') })
            Text(t('正在统计存储占用…')).fontFamily(this.appearance.fontFamily).fontSize(13)
              .fontColor($r('app.color.text_secondary'))
          }.width('100%').padding(Space.md).transition(Motion.loadingExit)
        } else if (this.result.entries.length === 0) {
          GroupCard() {
            emptyState({ appearance: this.appearance, icon: $r('sys.symbol.folder'), title: t('这里还没有占用空间的文件'),
              transition: Motion.contentEnter })
          }
        } else {
          GroupCard() {
            Column() {
              ForEach(this.result.entries, (entry: StorageEntry, index: number) => {
                if (index > 0) { rowDivider(Space.lg, Space.lg) }
                Row({ space: Space.sm }) {
                  Column({ space: 3 }) {
                    Text((entry.label.split(' / ').pop() || entry.label).split('/').pop() || entry.label).fontFamily(this.appearance.fontFamily).fontSize(Font.small).maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor($r('app.color.text_primary'))
                    Text(this.entryDetail(entry)).fontFamily(this.appearance.fontFamily).fontSize(Font.caption).maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor($r('app.color.text_secondary'))
                  }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                  Text(storageSize(entry.bytes)).fontFamily(this.appearance.fontFamily).fontSize(13)
                    .fontColor($r('app.color.text_tertiary'))
                  if (entry.removable) {
                    IconButton({ icon: $r('sys.symbol.trash'), tint: $r('app.color.danger'), label: t('删除') + ' ' + entry.label,
                      diameter: 36, iconSize: 18, compId: 'storage-entry-delete-' + index,
                      disabled: this.locked(), onTap: () => this.confirmDelete(entry) })
                  }
                }.width('100%').constraintSize({ minHeight: 56 })
                .padding({ left: Space.lg, right: Space.xs, top: 8, bottom: 8 })
              }, (entry: StorageEntry) => entry.path + ':' + entry.bytes)
            }.transition(Motion.contentEnter)
          }
          if (this.result.entries.length >= 300) {
            Text(t('仅显示占用最大的 300 项。')).fontFamily(this.appearance.fontFamily).fontSize(Font.caption)
              .fontColor($r('app.color.text_tertiary')).width('100%')
          }
        }
      }.width('100%').padding({ left: Space.page, right: Space.page, top: Space.sm, bottom: Space.xl }).attributeModifier(PageStyles.form)
    }.width('100%').height('100%').scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring).align(Alignment.Top)
  }
}
