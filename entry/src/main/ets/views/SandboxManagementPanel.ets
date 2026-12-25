import { common } from '@kit.AbilityKit';
import { picker } from '@kit.CoreFileKit';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { PageStyles } from '../common/PageStyles';
import { LinuxComputerIcon } from '../common/LinuxComputerIcon';
import { LiquidToggle } from '../common/LiquidToggle';
import { IS_PC } from '../common/DeviceForm';
import { LinuxTask } from '../services/LinuxQueue';
import { Btn, Font, Radius, Space, Styles } from '../common/Theme';
import { noticeBanner, GroupCard, IconButton, rowDivider, Segmented, settingsSwitch } from '../common/Widgets';
import { linuxLanguageLabel } from '../model/LinuxLanguage';
import { t } from '../model/I18n';
import { SharedFolder } from '../model/SharedFolders';
import { storageSize } from '../model/StoragePlan';
import { RunCancelledError } from '../services/Cancellation';
import { linuxMirrorPicker } from './LinuxSettingsControls';
import { linuxWebLink } from './LinuxWebPanel';
import { LINUX_MEMORY, LINUX_TIMEOUTS, MIN_LINUX_MEMORY, linuxMemoryError, LinuxJobStatus, LinuxRuntimeSettingsUpdate, LinuxRuntimeSnapshot, linuxRuntime } from '../services/LinuxRuntime';
import { LinuxWorkspace, LinuxWorkspaceInfo } from '../services/LinuxWorkspace';
import { ProjectFolderAccess } from '../services/ProjectFolderAccess';
import { linuxDuration } from '../viewmodel/LinuxWorkbenchState';

@Component
export struct SandboxManagementPanel {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop readOnly: boolean = false;
  onConsole: () => void = () => {};
  @Prop @Watch('scopeChanged') workspaceId: string = '';
  @Prop projectName: string = '';
  @State private runtime: LinuxRuntimeSnapshot = linuxRuntime.snapshot();
  @State private error: string = '';
  @State private workspaceError: string = '';
  @State private workspace: LinuxWorkspaceInfo = { persistent: false, mounts: [], storedBytes: 0 };
  @State private scopeReady: boolean = false;
  @State private picking: boolean = false;
  @State private folderSupported: boolean = false;
  @State private assetBytes: number = 0;
  @State private testMs: number = -1;
  @State private editingMemory: boolean = false;
  @State private memoryDraft: string = '';
  private unsubscribe?: () => void;

  aboutToAppear(): void {
    this.runtime = linuxRuntime.snapshot();
    this.unsubscribe = linuxRuntime.subscribe(() => {
      const previous = this.runtime.history[0]?.startedAt;
      this.runtime = linuxRuntime.snapshot();
      const latest = this.runtime.history[0];
      if (latest?.startedAt !== previous && latest?.task?.kind === 'script') { this.refreshWorkspace(); }
    });
    if (this.runtime.available) {
      this.folderSupported = ProjectFolderAccess.canSelectFolders() && ProjectFolderAccess.supported();
      this.refreshWorkspace();
      this.loadImageSize();
    }
  }

  aboutToDisappear(): void {
    this.unsubscribe?.();
    this.unsubscribe = undefined;
  }

  private host(): common.UIAbilityContext { return this.getUIContext().getHostContext() as common.UIAbilityContext; }

  private scopedWorkspace(): LinuxWorkspace {
    return new LinuxWorkspace(this.host(), { id: this.workspaceId, project: this.projectName.length > 0 });
  }

  private scopeChanged(): void {
    this.scopeReady = false;
    this.workspace = { persistent: false, mounts: [], storedBytes: 0 };
    this.workspaceError = '';
    if (this.runtime.available && this.unsubscribe) { this.refreshWorkspace(); }
  }

  private async loadImageSize(): Promise<void> {
    try {
      const bytes = await linuxRuntime.imageSize(this.host());
      if (this.unsubscribe) { this.assetBytes = bytes; }
    } catch (error) { if (this.unsubscribe) { this.error = (error as Error).message; } }
  }

  private async refreshWorkspace(): Promise<void> {
    if (!this.workspaceId) { return; }
    const id = this.workspaceId;
    try {
      const info = await this.scopedWorkspace().info();
      if (!this.unsubscribe || id !== this.workspaceId) { return; }
      this.workspace = info;
      this.workspaceError = '';
      this.scopeReady = true;
    } catch (error) {
      if (!this.unsubscribe || id !== this.workspaceId) { return; }
      this.scopeReady = false;
      this.workspaceError = (error as Error).message;
    }
  }

  private async editWorkspace(change: (workspace: LinuxWorkspace) => Promise<void>): Promise<void> {
    const id = this.workspaceId;
    this.workspaceError = '';
    try {
      const workspace = this.scopedWorkspace();
      await linuxRuntime.editWorkspace(() => change(workspace));
      if (this.unsubscribe && id === this.workspaceId) { await this.refreshWorkspace(); }
    } catch (error) { if (this.unsubscribe && id === this.workspaceId) { this.workspaceError = (error as Error).message; } }
  }

  private async pickFolder(): Promise<void> {
    if (this.locked() || this.picking || !this.folderSupported) { return; }
    this.picking = true;
    this.workspaceError = '';
    const id = this.workspaceId;
    try {
      const options = new picker.DocumentSelectOptions();
      options.selectMode = picker.DocumentSelectMode.FOLDER;
      options.maxSelectNumber = 1;
      const uris = await new picker.DocumentViewPicker(this.host()).select(options);
      if (this.unsubscribe && id === this.workspaceId && uris.length > 0) {
        await this.editWorkspace((workspace) => workspace.addMount(uris[0].replace(/\/+$/, '')));
      }
    } catch (error) { if (this.unsubscribe && id === this.workspaceId) { this.workspaceError = (error as Error).message; } }
    finally { if (this.unsubscribe) { this.picking = false; } }
  }

  private confirmClear(): void {
    const id = this.workspaceId;
    this.getUIContext().showAlertDialog({
      systemMaterial: this.appearance.surface, title: t('清空 Linux 项目目录？'),
      message: this.projectName + ' · ' + storageSize(this.workspace.storedBytes) + '\n' + t('此操作将删除此项目保存的 Linux 文件。'),
      primaryButton: { value: t('取消'), action: () => {} },
      secondaryButton: { value: t('清空'), fontColor: $r('app.color.danger'), action: () => {
        if (this.unsubscribe && this.workspaceId === id) { this.editWorkspace((workspace) => workspace.clearProject()); }
      } }
    });
  }

  private confirmUnmount(mount: SharedFolder): void {
    const id = this.workspaceId;
    this.getUIContext().showAlertDialog({
      systemMaterial: this.appearance.surface, title: t('卸载目录「{0}」？', [mount.name]),
      message: t('将从当前工作区移除此挂载，设备中的文件会保留。'),
      primaryButton: { value: t('取消'), action: () => {} },
      secondaryButton: { value: t('卸载'), fontColor: $r('app.color.danger'), action: () => {
        if (this.unsubscribe && id === this.workspaceId) {
          this.editWorkspace((workspace) => workspace.removeMount(mount.id));
        }
      } }
    });
  }

  private status(): string {
    if (!this.runtime.available) { return t('当前安装包未包含 Linux 运行时'); }
    if (!this.runtime.ready) { return t('无法读取 Linux 沙盒配置。'); }
    if (this.runtime.fault) { return t('需要重启应用'); }
    if (!this.runtime.settings.enabled) { return t('Linux 沙盒已停用'); }
    if (this.runtime.stopping) { return t('正在停止任务'); }
    if (this.runtime.active === 'warm-up') { return t('正在预热'); }
    if (this.runtime.running?.kind === 'web') {
      return this.runtime.webAddress ? t('Web 应用运行中') : t('正在启动 Web 应用');
    }
    if (this.runtime.running?.kind === 'self-test') { return t('正在运行自检'); }
    if (this.runtime.queued.length) { return t('运行中 · {0} 项排队', [this.runtime.queued.length]); }
    if (this.runtime.active) { return t('运行中'); }
    if (this.runtime.memoryInUse !== undefined) { return t('Linux 已就绪'); }
    return this.runtime.assetsReady ? t('镜像已就绪') : t('待命');
  }

  private iconStatus(): string {
    if (!this.runtime.available || !this.runtime.ready || this.runtime.fault) { return 'failed'; }
    if (this.runtime.active) { return 'running'; }
    return this.runtime.settings.enabled && this.runtime.memoryInUse !== undefined ? 'complete' : 'pending';
  }

  private taskLabel(task: LinuxTask): string {
    const language = linuxLanguageLabel(task.language);
    if (task.kind === 'packages') { return t('安装依赖'); }
    if (task.kind === 'self-test') { return t('沙盒自检'); }
    if (task.kind === 'web') { return t('Web 应用') + ' · ' + language; }
    if (task.kind === 'action') { return t('Linux 工具') + ' · ' + language; }
    return (task.kind === 'terminal' ? t('终端') : t('独立任务')) + ' · ' + language;
  }

  private timestamp(start: number): string {
    const date = new Date(start);
    const time = [date.getHours(), date.getMinutes(), date.getSeconds()].map((v: number) => String(v).padStart(2, '0')).join(':');
    return date.toDateString() === new Date().toDateString() ? time : date.toLocaleDateString() + ' ' + time;
  }

  private locked(): boolean { return !this.runtime.ready || this.runtime.saving || !!this.runtime.active; }

  private canStart(): boolean {
    return this.runtime.ready && this.runtime.settings.enabled && !this.runtime.fault && !this.runtime.saving;
  }

  private async save(update: LinuxRuntimeSettingsUpdate): Promise<void> {
    this.error = '';
    try {
      await linuxRuntime.save(update);
      if (this.unsubscribe && update.memoryMiB !== undefined) { this.editingMemory = false; }
    } catch (error) { if (this.unsubscribe) { this.error = (error as Error).message; } }
  }

  private presets(): number[] {
    return LINUX_MEMORY.filter((size: number) => size <= this.runtime.memoryLimit);
  }

  private pickMemory(index: number): void {
    const presets = this.presets();
    if (index === presets.length) {
      if (!this.editingMemory) { this.memoryDraft = String(this.runtime.settings.memoryMiB); }
      this.editingMemory = true;
      return;
    }
    this.getUIContext().getFocusController().clearFocus();
    this.editingMemory = false;
    this.save({ memoryMiB: presets[index] });
  }

  private memoryProfile(): number {
    const presets = this.presets();
    const preset = presets.indexOf(this.runtime.settings.memoryMiB);
    return this.editingMemory || preset < 0 ? presets.length : preset;
  }

  private memoryError(): string {
    return linuxMemoryError(this.editingMemory ? Number(this.memoryDraft) : this.runtime.settings.memoryMiB, this.runtime.memoryLimit);
  }

  private canApplyMemory(): boolean {
    return !this.locked() && this.runtime.settings.enabled && this.editingMemory && !this.memoryError() &&
      Number(this.memoryDraft) !== this.runtime.settings.memoryMiB;
  }

  private applyCustomMemory(): void {
    if (!this.canApplyMemory()) { return; }
    this.getUIContext().getFocusController().clearFocus();
    this.save({ memoryMiB: Number(this.memoryDraft) });
  }

  private async selfTest(): Promise<void> {
    this.testMs = -1;
    this.error = '';
    try {
      const elapsed = await linuxRuntime.selfTest(this.host());
      if (this.unsubscribe) { this.testMs = elapsed; }
    } catch (error) {
      if (this.unsubscribe && !(error instanceof RunCancelledError)) { this.error = (error as Error).message; }
    }
  }

  private async warmUp(): Promise<void> {
    this.error = '';
    try { await linuxRuntime.warmUp(this.host()); }
    catch (error) {
      if (this.unsubscribe && !(error instanceof RunCancelledError)) { this.error = (error as Error).message; }
    }
  }

  @Builder
  private metrics() {
    Row({ space: Space.xs }) {
      Column({ space: 4 }) {
        Text('1 vCPU').fontSize(15).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
        Text(this.runtime.separateProcess ? t('独立进程') : t('应用内虚拟机')).fontFamily(this.appearance.fontFamily)
          .fontSize(Font.caption).fontColor($r('app.color.text_secondary')).textAlign(TextAlign.Center)
      }.layoutWeight(1)
      Divider().vertical(true).height(26).strokeWidth(0.5).color($r('app.color.divider'))
      Column({ space: 4 }) {
        Text((this.runtime.memoryInUse ?? this.runtime.settings.memoryMiB) + ' MiB').fontSize(15)
          .fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
        Text(t('虚拟机内存')).fontFamily(this.appearance.fontFamily).fontSize(Font.caption)
          .fontColor($r('app.color.text_secondary')).textAlign(TextAlign.Center)
      }.layoutWeight(1)
      Divider().vertical(true).height(26).strokeWidth(0.5).color($r('app.color.divider'))
      Column({ space: 4 }) {
        Text(this.assetBytes ? (this.assetBytes / 1048576).toFixed(1) + ' MiB' : '—')
          .fontSize(15).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
        Text(t('内核与镜像')).fontFamily(this.appearance.fontFamily).fontSize(Font.caption)
          .fontColor($r('app.color.text_secondary')).textAlign(TextAlign.Center)
      }.layoutWeight(1)
    }.width('100%').alignItems(VerticalAlign.Top).padding({ top: 12, bottom: 12, left: 4, right: 4 })
      .backgroundColor($r('app.color.surface_variant')).borderRadius(Radius.md)
  }

  @Builder
  private activeJobs() {
    if (this.runtime.running) {
      ForEach([this.runtime.running], (task: LinuxTask) => {
        Row({ space: Space.sm }) {
          LoadingProgress().color(this.appearance.accent).width(18).height(18)
          Column({ space: 3 }) {
            Text(this.taskLabel(task)).fontFamily(this.appearance.fontFamily).fontSize(Font.small)
              .fontColor($r('app.color.text_primary'))
            Text(this.timestamp(task.startedAt ?? task.queuedAt)).fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          Button(t('停止')).id('linux-runtime-stop').attributeModifier(Btn.danger).height(IS_PC ? 36 : 44)
            .enabled(!this.runtime.stopping).onClick(() => linuxRuntime.stop(task.id))
        }.width('100%')
      }, (task: LinuxTask) => String(task.id))
    }
    if (this.runtime.webAddress && !this.runtime.stopping) {
      linuxWebLink({ appearance: this.appearance, ui: this.getUIContext(), url: this.runtime.webAddress })
    }
    ForEach(this.runtime.queued, (task: LinuxTask, index: number) => {
      Row({ space: Space.sm }) {
        Text(String(index + 1)).fontFamily('monospace').fontSize(13).fontColor($r('app.color.text_secondary')).width(18)
        Text(this.taskLabel(task)).fontFamily(this.appearance.fontFamily).fontSize(Font.small)
          .fontColor($r('app.color.text_primary')).layoutWeight(1)
        Button(t('取消排队')).id('linux-queue-cancel-' + task.id).attributeModifier(Btn.textSmall)
          .height(IS_PC ? 32 : 44).onClick(() => linuxRuntime.stop(task.id))
      }.width('100%')
    }, (task: LinuxTask, index: number) => task.id + '-' + index)
  }

  @Builder
  private overview() {
    GroupCard() {
      Column({ space: Space.md }) {
        Row({ space: Space.md }) {
          LinuxComputerIcon({ status: this.iconStatus(), iconSize: 54 })
          Column({ space: 6 }) {
            Text(this.status()).id('linux-runtime-status').fontFamily(this.appearance.fontFamily)
              .fontSize(18).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
            if (this.runtime.available) {
              Text((this.runtime.networkInUse ?? this.runtime.settings.allowNetwork) ?
                t('Alpine Linux · ARM64 · 联网模式') : t('Alpine Linux · ARM64 · 离线'))
                .fontFamily(this.appearance.fontFamily).fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
            }
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          if (this.runtime.available) {
            LiquidToggle({ label: t('启用 Linux 沙盒'), isOn: this.runtime.ready && this.runtime.settings.enabled,
              disabled: this.locked(), compId: 'linux-runtime-enabled',
              onChange: (value: boolean) => this.save({ enabled: value }) })
          }
        }.width('100%')
        if (this.runtime.available && this.runtime.ready && this.runtime.settings.enabled) {
          this.metrics()
          this.activeJobs()
          if (this.testMs >= 0) {
            Row({ space: Space.sm }) {
              SymbolGlyph($r('sys.symbol.checkmark_circle_fill')).fontSize(16).fontColor([this.appearance.accent])
              Text(t('Python 与 SQLite 自检通过')).id('linux-self-test-result')
                .fontFamily(this.appearance.fontFamily).fontSize(Font.caption).lineHeight(18)
                .fontColor($r('app.color.text_primary')).layoutWeight(1)
              Text(linuxDuration(this.testMs)).fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
            }.width('100%')
          }
          Row({ space: Space.sm }) {
            Button(t('打开终端')).id('linux-runtime-open-console').attributeModifier(Btn.primary).height(44)
              .padding({ left: 8, right: 8 }).labelStyle({ minFontSize: 11, maxFontSize: 15, maxLines: 1 })
              .layoutWeight(1).enabled(this.canStart()).onClick(this.onConsole)
            Button(t('运行自检')).id('linux-self-test').attributeModifier(Btn.tonal)
              .padding({ left: 8, right: 8 }).labelStyle({ minFontSize: 11, maxFontSize: 15, maxLines: 1 })
              .layoutWeight(1).enabled(this.canStart() && !this.locked()).onClick(() => this.selfTest())
          }.width('100%')
        }
      }.width('100%').padding(Space.lg)
    }
  }

  @Builder
  private access() {
    GroupCard() {
      Column() {
        settingsSwitch({ appearance: this.appearance, title: t('允许沙盒联网'), isOn: this.runtime.ready && this.runtime.settings.allowNetwork,
          icon: $r('sys.symbol.worldclock'),
          disabled: this.locked() || !this.runtime.settings.enabled, compId: 'linux-runtime-network',
          onChange: (value: boolean) => this.save({ allowNetwork: value }) })
        rowDivider(56)
        linuxMirrorPicker({ appearance: this.appearance, selected: this.runtime.settings.packageMirror,
          locked: this.locked(), expanded: true,
          compId: 'linux-runtime-mirror', onError: (message: string) => { this.error = message; } })
        rowDivider(56)
        settingsSwitch({ appearance: this.appearance, title: t('允许从工作区导入文件'), isOn: this.runtime.ready && this.runtime.settings.allowInput,
          icon: $r('sys.symbol.arrow_down'), disabled: this.locked() || !this.runtime.settings.enabled,
          compId: 'linux-runtime-import', onChange: (value: boolean) => this.save({ allowInput: value }) })
        rowDivider(56)
        settingsSwitch({ appearance: this.appearance, title: t('允许向工作区导出文件'),
          isOn: this.runtime.ready && this.runtime.settings.allowOutput,
          icon: $r('sys.symbol.arrow_up'), disabled: this.locked() || !this.runtime.settings.enabled,
          compId: 'linux-runtime-export', onChange: (value: boolean) => this.save({ allowOutput: value }) })
      }
    }
  }

  @Builder
  private resources() {
    GroupCard() {
      Column() {
        settingsSwitch({ appearance: this.appearance, title: t('打开应用后预热'), isOn: this.runtime.settings.startup === 'prewarm',
          disabled: this.locked() || !this.runtime.settings.enabled, compId: 'linux-runtime-startup',
          onChange: (value: boolean) => this.save({ startup: value ? 'prewarm' : 'on-demand' }) })
        if (this.runtime.memoryInUse === undefined && !this.runtime.active && !this.runtime.fault) {
          Row() {
            Button(t('手动预热')).id('linux-runtime-warm-up').attributeModifier(Btn.tonal).width('100%')
              .enabled(this.canStart()).onClick(() => this.warmUp())
          }.width('100%').padding({ left: Space.lg, right: Space.lg, bottom: Space.md })
        }
        rowDivider(Space.lg, Space.lg)
        Column({ space: Space.md }) {
          Text(t('任务超时')).fontFamily(this.appearance.fontFamily).fontSize(Font.body).fontColor($r('app.color.text_primary'))
          Segmented({ options: LINUX_TIMEOUTS.map((seconds: number) => t('{0} 秒', [seconds])),
            controlHeight: IS_PC ? 32 : 44, labelSize: 13, minLabelSize: 10,
            selected: LINUX_TIMEOUTS.indexOf(this.runtime.settings.timeoutSeconds), compIdPrefix: 'linux-runtime-timeout',
            onSelect: (index: number) => this.save({ timeoutSeconds: LINUX_TIMEOUTS[index] }) })
            .width('100%').enabled(!this.locked() && this.runtime.settings.enabled)
        }.id('linux-runtime-timeout').width('100%').alignItems(HorizontalAlign.Start).padding(Space.lg)
        rowDivider(Space.lg, Space.lg)
        Column({ space: Space.md }) {
          Text(t('虚拟机内存（MiB）')).fontFamily(this.appearance.fontFamily).fontSize(Font.body).fontColor($r('app.color.text_primary'))
          Segmented({ options: this.presets().map((memory: number) => String(memory)).concat(t('自定义')),
            selected: this.memoryProfile(), compIdPrefix: 'linux-runtime-memory', controlHeight: IS_PC ? 32 : 44,
            labelSize: 13, minLabelSize: 10, onSelect: (index: number) => this.pickMemory(index) })
            .width('100%').enabled(!this.locked() && this.runtime.settings.enabled)
          if (this.memoryProfile() === this.presets().length) {
            Row({ space: Space.sm }) {
              TextInput({ text: this.editingMemory ? this.memoryDraft : String(this.runtime.settings.memoryMiB), placeholder: 'MiB' })
                .id('linux-runtime-custom-memory').fontFamily('monospace').attributeModifier(Styles.input)
                .type(InputType.Number).layoutWeight(1).accessibilityText(t('虚拟机内存（MiB）')).maxLength(8)
                .enabled(!this.locked() && this.runtime.settings.enabled)
                .onChange((value: string) => { this.editingMemory = true; this.memoryDraft = value; })
                .onSubmit(() => this.applyCustomMemory())
              Button(t('保存')).id('linux-runtime-save-memory').attributeModifier(Btn.tonal)
                .enabled(this.canApplyMemory())
                .onClick(() => this.applyCustomMemory())
            }.width('100%')
            Text(this.memoryError() || t('可用范围 {0}–{1} MiB', [MIN_LINUX_MEMORY, this.runtime.memoryLimit]))
              .id('linux-memory-range').fontFamily(this.appearance.fontFamily).fontSize(Font.caption)
              .fontColor(this.memoryError() ? $r('app.color.danger') : $r('app.color.text_secondary'))
          }
          if (this.runtime.memoryInUse !== undefined && this.runtime.memoryInUse !== this.runtime.settings.memoryMiB) {
            Text(t('当前使用 {0} MiB，重启应用后将使用 {1} MiB。', [this.runtime.memoryInUse, this.runtime.settings.memoryMiB]))
              .id('linux-memory-restart').fontFamily(this.appearance.fontFamily).fontSize(Font.caption)
              .fontColor($r('app.color.text_secondary'))
          }
        }.width('100%').alignItems(HorizontalAlign.Start).padding(Space.lg)
      }
    }
  }

  build() {
    Scroll() {
      Column({ space: Space.md }) {
        this.overview()
        if (this.error || this.runtime.settingsError || this.runtime.fault) {
          noticeBanner({ appearance: this.appearance, text: this.error || this.runtime.settingsError || this.runtime.fault,
            compId: 'linux-runtime-error' })
        } else if (this.runtime.prewarmPaused && this.runtime.settings.startup === 'prewarm') {
          noticeBanner({ appearance: this.appearance, text: t('上次启动 Linux 被中断，已暂停自动预热。手动预热成功后将恢复。'), compId: 'linux-prewarm-paused' })
        }
        if (this.runtime.available && this.runtime.ready) {
          if (this.readOnly && this.runtime.settings.enabled) {
            noticeBanner({ appearance: this.appearance, text: t('只读模式已开启，助手无法调用 Linux 沙盒。'), danger: false,
              compId: 'linux-runtime-read-only' })
          }
          if (this.runtime.settings.enabled) {
            this.access()
            this.resources()
          }
          if (this.workspaceId && (this.runtime.settings.enabled || this.workspace.mounts.length ||
            this.workspace.storedBytes || this.workspaceError)) { this.directories() }
          if (this.runtime.history.length) { this.history() }
        }
      }.width('100%').padding({ left: Space.page, right: Space.page, top: Space.sm, bottom: Space.xl }).attributeModifier(PageStyles.form)
    }.width('100%').height('100%').align(Alignment.Top).backgroundColor($r('app.color.page_background'))
  }

  @Builder
  private directories() {
    GroupCard({ title: this.projectName || t('当前对话') }) {
      Column() {
        if (this.projectName) {
          settingsSwitch({ appearance: this.appearance, title: t('项目持久目录'),
            subtitle: this.workspace.persistent && (!this.runtime.settings.allowInput || !this.runtime.settings.allowOutput) ?
            t('启用工作区导入和导出后，任务才能使用项目持久目录。') : '/work/project',
            isOn: this.workspace.persistent, disabled: this.locked() || !this.scopeReady, compId: 'linux-project-persistent',
            onChange: (value: boolean) => this.editWorkspace((workspace) => workspace.setPersistent(value)) })
          if (this.workspace.storedBytes > 0) {
            Row({ space: Space.sm }) {
              Text(t('占用 {0}', [storageSize(this.workspace.storedBytes)]))
                .fontFamily(this.appearance.fontFamily).fontSize(Font.caption).fontColor($r('app.color.text_secondary')).layoutWeight(1)
              Button(t('清空')).id('linux-project-clear').attributeModifier(Btn.danger).height(IS_PC ? 32 : 44)
                .enabled(!this.locked() && this.scopeReady).onClick(() => this.confirmClear())
            }.width('100%').padding({ left: Space.lg, right: Space.lg, bottom: Space.md })
          }
          rowDivider(Space.lg, Space.lg)
        }
        Row({ space: Space.md }) {
          Column({ space: Space.xs }) {
            Text(t('挂载本机目录')).fontFamily(this.appearance.fontFamily).fontSize(Font.body).fontColor($r('app.color.text_primary'))
            Text(this.folderSupported ? t('每次任务读取只读目录快照') : t('当前设备不支持目录授权。'))
              .fontFamily(this.appearance.fontFamily).fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          if (this.folderSupported) {
            IconButton({ icon: $r('sys.symbol.plus'), label: t('选择目录'), compId: 'linux-mount-add',
              diameter: IS_PC ? 36 : 44, iconSize: 17, fill: this.appearance.accentContainer, tint: this.appearance.onAccentContainer,
              disabled: this.locked() || !this.scopeReady || this.picking || !this.runtime.settings.enabled,
              onTap: () => this.pickFolder() })
          }
        }.width('100%').padding(Space.lg)
        ForEach(this.workspace.mounts, (mount: SharedFolder) => {
          rowDivider(Space.lg, Space.lg)
          Row({ space: Space.sm }) {
            Text('/work/mounts/' + mount.name).fontFamily('monospace').fontSize(Font.small).copyOption(CopyOptions.LocalDevice)
              .fontColor($r('app.color.text_primary')).layoutWeight(1).wordBreak(WordBreak.BREAK_ALL)
            Button(t('卸载')).id('linux-mount-remove-' + mount.id).attributeModifier(Btn.textSmall)
              .height(IS_PC ? 32 : 44).enabled(!this.locked() && this.scopeReady && !this.picking)
              .onClick(() => this.confirmUnmount(mount))
          }.width('100%').padding({ left: Space.lg, right: Space.lg, top: Space.sm, bottom: Space.sm })
        }, (mount: SharedFolder) => mount.id)
      }
    }
    if (this.workspace.mounts.length > 0 && !this.runtime.settings.allowInput) {
      noticeBanner({ appearance: this.appearance, text: t('启用工作区导入后，任务才能读取挂载的目录。'), danger: false })
    }
    if (this.workspaceError) {
      noticeBanner({ appearance: this.appearance, text: this.workspaceError, compId: 'linux-workspace-error',
        actionLabel: this.scopeReady ? '' : t('重试'),
        actionId: 'linux-reload-folders', onAction: () => this.refreshWorkspace() })
    }
  }

  @Builder
  private history() {
    GroupCard({ title: t('最近沙盒任务') }) {
      Column() {
        ForEach(this.runtime.history, (job: LinuxJobStatus, index: number) => {
          if (index > 0) { rowDivider(50) }
          Column({ space: Space.sm }) {
            Row({ space: Space.md }) {
              SymbolGlyph(job.outcome === 'complete' ? $r('sys.symbol.checkmark_circle') :
                job.outcome === 'cancelled' ? $r('sys.symbol.stop_circle') : $r('sys.symbol.exclamationmark_circle'))
                .fontSize(18).fontColor([job.outcome === 'complete' ? this.appearance.accent :
                  job.outcome === 'cancelled' ? $r('app.color.text_secondary') : $r('app.color.danger')])
              Column({ space: 4 }) {
                Text(job.task ? this.taskLabel(job.task) : t('启动 Linux')).fontFamily(this.appearance.fontFamily)
                  .fontSize(Font.small).fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary'))
                Text(this.timestamp(job.startedAt) + ' · ' + (job.outcome === 'complete' ? t('已完成') :
                  job.outcome === 'cancelled' ? t('已停止') : t('失败')))
                  .fontFamily(this.appearance.fontFamily).fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
              }.layoutWeight(1).alignItems(HorizontalAlign.Start)
              Text(linuxDuration(job.elapsedMs))
                .fontSize(13).fontFamily(this.appearance.fontFamily).fontColor($r('app.color.text_secondary'))
            }.width('100%')
            if (job.error) {
              Text(job.error).fontFamily(this.appearance.fontFamily).fontSize(13).lineHeight(19)
                .fontColor($r('app.color.danger')).copyOption(CopyOptions.LocalDevice).padding({ left: 30 })
            }
          }.width('100%').alignItems(HorizontalAlign.Start)
            .padding({ left: Space.lg, right: Space.lg, top: Space.md, bottom: Space.md })
        }, (job: LinuxJobStatus, index: number) => job.startedAt + ':' + (job.task?.id ?? job.kind) + ':' + index)
      }
    }
  }
}
