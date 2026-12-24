import { common } from '@kit.AbilityKit';
import { LengthMetrics } from '@kit.ArkUI';
import { util } from '@kit.ArkTS';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { IS_PC } from '../common/DeviceForm';
import { Btn, Font, Radius, Space } from '../common/Theme';
import { noticeBanner, IconButton, Segmented } from '../common/Widgets';
import { t } from '../model/I18n';
import { packageName, packageVersion } from '../model/LinuxPackages';
import { storageSize } from '../model/StoragePlan';
import { ToolResultError } from '../model/ToolFailure';
import { Cancellation, RunCancelledError } from '../services/Cancellation';
import { linuxRuntime, LinuxReceipt, LinuxRuntimeSnapshot } from '../services/LinuxRuntime';
import { LinuxWorkspace, LinuxWorkspaceScope } from '../services/LinuxWorkspace';
import { PackagePage } from '../viewmodel/LinuxPackageBrowser';
import { LinuxPackageDraft, LinuxPackageRow } from '../viewmodel/LinuxPackageDraft';
import { LinuxPackageBrowser } from './LinuxPackageBrowser';
import { linuxMirrorPicker, linuxNetworkSwitch } from './LinuxSettingsControls';
import { InputListing, LinuxInputPicker, ManifestReader } from './LinuxScriptFiles';
import { LinuxInk, LinuxProgressText } from './LinuxSource';

@Component
struct LinuxInstallStatus {
  @ObjectLink draft: LinuxPackageDraft;
  @Prop starting: boolean = false;
  @Prop stopping: boolean = false;

  private status(): string {
    if (this.stopping) { return t('正在停止任务'); }
    if (this.starting) { return t('正在启动 Linux'); }
    if (this.draft.log.includes('+ offline ') && !this.draft.log.includes('+ uv pip ')) { return 'React'; }
    if (this.draft.log.includes('+ uv pip install ')) { return 'uv pip'; }
    if (this.draft.log.includes('+ pip install ')) { return 'pip'; }
    if (this.draft.log.includes('+ npm install ')) { return 'npm'; }
    return t('正在安装依赖…');
  }

  build() {
    Row({ space: Space.sm }) {
      LoadingProgress().width(22).height(22)
      LinuxProgressText({ compId: 'linux-packages-progress', label: this.status(), startedAt: this.draft.startedAt }).layoutWeight(1)
      Button(t('取消')).id('linux-packages-cancel').attributeModifier(Btn.tonal).enabled(!this.stopping)
        .onClick(() => { this.draft.signal?.cancel(); })
    }.width('100%')
  }
}

@Component
export struct LinuxPackagesPanel {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink draft: LinuxPackageDraft;
  @Prop writable: boolean = false;
  @Prop project: boolean = false;
  @Prop showBack: boolean = false;
  @Prop fromTerminal: boolean = false;
  @Prop workspaceId: string = '';
  @Prop directory: string = '';
  @Prop threadId: string = '';
  @State private runtime: LinuxRuntimeSnapshot = linuxRuntime.snapshot();
  @State private choosing: boolean = false;
  @State private browsing: boolean = false;
  @State private wide: boolean = false;
  @State private initialPage: PackagePage = 'search';
  private initialName: string = '';
  private browserBack?: () => boolean;
  onListInputs?: InputListing;
  onReadManifest?: ManifestReader;
  private unsubscribe?: () => void;
  private contentScroller: Scroller = new Scroller();
  private logScroller: Scroller = new Scroller();
  onBack: () => void = () => {};
  onManage: () => void = () => {};
  onFocusChange: (focused: boolean) => void = () => {};

  aboutToAppear(): void {
    this.runtime = linuxRuntime.snapshot();
    this.unsubscribe = linuxRuntime.subscribe(() => { this.runtime = linuxRuntime.snapshot(); });
    this.load();
  }

  aboutToDisappear(): void {
    this.unsubscribe?.();
    this.onFocusChange(false);
  }

  private scope(): LinuxWorkspaceScope {
    return { id: this.workspaceId, project: this.project, threadId: this.threadId };
  }

  private async load(): Promise<void> {
    const draft = this.draft;
    if (draft.pending) { return; }
    draft.pending = 'read';
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      draft.loaded(await new LinuxWorkspace(context, this.scope()).packages());
    } catch (error) { draft.loadError = (error as Error).message; }
    finally { draft.pending = ''; }
  }

  private locked(): boolean {
    return !!this.draft.pending || !this.writable || this.runtime.saving || this.runtime.starting ||
      !!this.runtime.running || !this.runtime.ready;
  }

  private async readManifest(path: string): Promise<void> {
    const draft = this.draft;
    if (!this.writable || draft.pending || !this.onReadManifest) { return; }
    draft.pending = 'manifest';
    draft.clearFeedback();
    try { draft.importManifest(await this.onReadManifest(path)); }
    catch (error) { draft.error = (error as Error).message; }
    finally { draft.pending = ''; }
  }

  private manifestName(): string { return this.draft.manager === 'npm' ? 'package.json' : 'requirements.txt'; }

  @Builder
  private picker() {
    LinuxInputPicker({ single: true, writable: this.writable, onListInputs: this.onListInputs, title: this.manifestName(),
      initialDirectory: this.directory,
      accept: (name: string) => this.draft.manager === 'npm' ? name === 'package.json' : name.endsWith('.txt'),
      onAdd: (paths: string[]) => { this.readManifest(paths[0]); }, onClose: () => { this.choosing = false; } })
  }

  private browse(page: PackagePage, spec: string = ''): void {
    if (this.draft.pending || !this.writable) { return; }
    this.getUIContext().getFocusController().clearFocus();
    this.initialPage = page;
    this.initialName = spec ? packageName(spec, this.draft.manager === 'npm') : '';
    this.browsing = true;
  }

  private browserHeight(): string {
    const count = this.draft.installed().length;
    if (this.initialPage === 'updates' && count <= 3) { return '50%'; }
    if (this.initialPage === 'tree' && count <= 4) { return '54%'; }
    return '76%';
  }

  @Builder
  private browser() {
    LinuxPackageBrowser({ draft: this.draft, writable: this.writable, initial: this.initialPage, name: this.initialName,
      scope: this.scope(), onBackReady: (back: () => boolean) => { this.browserBack = back; },
      onClose: () => { this.browsing = false; } })
  }

  private askClear(): void {
    if (this.locked()) { return; }
    const draft = this.draft;
    const previous = draft.loadError ? undefined : draft.snapshot?.key;
    const scope = this.scope();
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface, title: t('清空工作区依赖？'),
      message: t('这会删除当前工作区的 npm 和 pip 依赖，保留脚本和输出文件。'),
      primaryButton: { value: t('取消'), action: () => {} },
      secondaryButton: { value: t('清空'), fontColor: $r('app.color.danger'), action: () => {
        if (!this.locked() && this.workspaceId === scope.id && draft === this.draft) {
          this.clear(draft, new LinuxWorkspace(context, scope), previous);
        }
      } } });
  }

  private async clear(draft: LinuxPackageDraft, workspace: LinuxWorkspace, previous?: string): Promise<void> {
    draft.pending = 'clear';
    try {
      await linuxRuntime.editWorkspace(() => workspace.clearPackages(previous));
      draft.loaded(undefined, true);
      draft.notice = t('已清空工作区依赖。');
    } catch (error) { draft.error = (error as Error).message; }
    finally { draft.pending = ''; }
  }

  private async install(): Promise<void> {
    const draft = this.draft;
    if (this.locked() || draft.loadError || (draft.input.trim() && !draft.add()) || !draft.changed()) { return; }
    if (!draft.count()) { this.askClear(); return; }
    this.getUIContext().getFocusController().clearFocus();
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const scope = this.scope();
    const decoder = util.TextDecoder.create('utf-8');
    const signal = new Cancellation();
    draft.startedAt = Date.now();
    draft.pending = 'install';
    draft.signal = signal;
    draft.clearFeedback();
    this.contentScroller.scrollEdge(Edge.Top);
    try {
      await linuxRuntime.installPackages(context, scope, draft.plan(), draft.snapshot?.key ?? '', signal, (frame: Uint8Array) => {
        draft.log = (draft.log + decoder.decodeToString(frame, { stream: true })).slice(-8192);
      });
      draft.loaded(await new LinuxWorkspace(context, scope).packages(), true);
      draft.notice = t('已安装，可离线使用。');
    } catch (error) {
      if (error instanceof RunCancelledError) { draft.notice = t('已取消安装。'); }
      else if (error instanceof ToolResultError) {
        const receipt = JSON.parse(error.output) as LinuxReceipt;
        draft.installFailed(receipt.stderr || draft.log || receipt.stdout);
      } else { draft.error = (error as Error).message; }
    } finally {
      draft.signal = undefined;
      draft.pending = '';
    }
  }

  private addInput(event?: SubmitEvent): void {
    if (this.draft.add()) { this.getUIContext().getFocusController().clearFocus(); }
    else if (this.draft.error) { event?.keepEditableState(); }
  }

  @Builder
  private starter(label: string, name: string) {
    if (this.draft.showStarter(name)) {
      Button(label).id('linux-package-' + label).attributeModifier(Btn.tonalSmall)
        .height(IS_PC ? 32 : 44).padding({ left: 10, right: 10 }).accessibilityText(t('添加 {0}', [label]))
        .onClick(() => {
          this.draft.addStarter(name);
          if (!this.draft.error) { this.getUIContext().getFocusController().clearFocus(); }
        })
    }
  }

  private dependencyText(item: LinuxPackageRow): string {
    if (item.change !== 'update' || !item.installed) { return item.spec; }
    return item.installed + ' → ' + (packageVersion(item.spec, this.draft.manager === 'npm') || t('最新'));
  }

  @Builder
  private dependency(item: LinuxPackageRow) {
    Row({ space: Space.sm }) {
      Row({ space: Space.xs }) {
        Text(this.dependencyText(item)).fontFamily('monospace').fontSize(14)
          .constraintSize({ maxWidth: '91%' }).wordBreak(WordBreak.BREAK_ALL)
          .fontColor(item.change === 'remove' ? $r('app.color.text_secondary') : $r('app.color.text_primary'))
          .decoration({ type: item.change === 'remove' ? TextDecorationType.LineThrough : TextDecorationType.None })
          .copyOption(CopyOptions.LocalDevice)
        if (item.change !== 'remove') {
          SymbolGlyph($r('sys.symbol.chevron_down')).fontSize(11).fontColor([$r('app.color.text_secondary')])
        }
      }.layoutWeight(1).constraintSize({ minHeight: IS_PC ? 36 : 44 }).id('linux-package-versions-' + item.spec)
        .accessibilityGroup(true).accessibilityText(item.change === 'remove' ? item.spec : t('选择 {0} 的版本', [item.spec]))
        .parallelGesture(TapGesture().onAction(() => { if (item.change !== 'remove') { this.browse('versions', item.spec); } }))
      if (item.change === 'remove') {
        Text(t('待移除')).fontSize(Font.caption).fontColor($r('app.color.danger'))
      } else if (item.change) {
        Text(item.change === 'add' ? t('待安装') : t('待更新')).fontSize(Font.caption).fontColor(this.appearance.accent)
      }
      if (item.change && item.installed) {
        IconButton({ icon: $r('sys.symbol.arrow_counterclockwise'), iconSize: 16, diameter: IS_PC ? 32 : 44, ghost: true,
          label: t('恢复 {0}', [item.installed]), compId: 'linux-package-restore-' + item.installed,
          onTap: () => this.draft.restore(item.installed!) })
          .bindTips(t('恢复 {0}', [item.installed]), { appearingTime: 450 })
      } else {
        IconButton({ icon: $r('sys.symbol.xmark'), iconSize: 13, diameter: IS_PC ? 32 : 44, ghost: true,
          label: t('移除 {0}', [item.spec]), compId: 'linux-package-remove-' + item.spec, onTap: () => this.draft.remove(item.spec) })
      }
    }.width('100%').constraintSize({ minHeight: IS_PC ? 36 : 44 })
  }

  @Builder
  private editor() {
    Column({ space: Space.md }) {
      Segmented({ options: ['npm · ' + this.draft.npm.length, 'pip · ' + this.draft.pip.length],
        selected: this.draft.manager === 'npm' ? 0 : 1, controlHeight: IS_PC ? 34 : 44,
        optionIds: ['linux-packages-npm', 'linux-packages-pip'], compIdPrefix: 'linux-packages-type',
        onSelect: (index: number) => this.draft.select(index === 0 ? 'npm' : 'pip') })
      Row({ space: Space.sm }) {
        Row() {
          IconButton({ icon: $r('sys.symbol.magnifyingglass'), iconSize: 18, diameter: IS_PC ? 38 : 44,
            label: this.draft.manager === 'npm' ? t('搜索 npm 包') : t('搜索 PyPI 包'), compId: 'linux-package-search',
            ghost: true, tint: this.appearance.accent, onTap: () => this.browse('search') })
            .bindTips(this.draft.manager === 'npm' ? t('搜索 npm 包') : t('搜索 PyPI 包'), { appearingTime: 450 })
          TextInput({ text: this.draft.input, placeholder: t('包名或版本') })
            .id('linux-package-input').layoutWeight(1).height(IS_PC ? 40 : 48).maxLength(2048)
            .fontFamily('monospace').fontSize(14).fontColor($r('app.color.text_primary')).caretColor(this.appearance.accent)
            .padding({ left: 0, right: Space.sm }).backgroundColor(Color.Transparent).enterKeyType(EnterKeyType.Done)
            .accessibilityText(t('包名或版本'))
            .accessibilityDescription(this.draft.manager === 'npm' ? 'express@5.1.0' : 'humanize==4.12.3')
            .onChange((text: string) => { this.draft.input = text; this.draft.clearFeedback(); })
            .onFocus(() => this.onFocusChange(true)).onBlur(() => this.onFocusChange(false))
            .onSubmit((_action: EnterKeyType, event?: SubmitEvent) => this.addInput(event))
        }.layoutWeight(1).backgroundColor($r('app.color.surface_variant')).borderRadius(Radius.md)
        IconButton({ icon: $r('sys.symbol.plus'), label: t('添加依赖'), iconSize: 17, diameter: IS_PC ? 38 : 44,
          compId: 'linux-package-add', disabled: !this.draft.input.trim(), onTap: () => this.addInput() })
      }.width('100%')
      Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center, space: { main: LengthMetrics.vp(6), cross: LengthMetrics.vp(4) } }) {
        if (this.draft.manager === 'npm') {
          this.starter('React', 'react')
          this.starter('Vue', 'vue')
          this.starter('Express', 'express')
        } else {
          this.starter('humanize', 'humanize')
          this.starter('Markdown', 'markdown')
          this.starter('Jinja2', 'jinja2')
        }
        if (this.onListInputs && this.onReadManifest) {
          Button({ type: ButtonType.Normal }) {
            Row({ space: 5 }) {
              SymbolGlyph($r('sys.symbol.folder')).fontSize(16).fontColor([this.appearance.accent])
              Text(t('导入')).fontSize(Font.small).fontColor(this.appearance.accent)
            }
          }.id('linux-packages-import').backgroundColor(Color.Transparent).padding({ left: 8, right: 8 })
            .height(IS_PC ? 32 : 44).borderRadius(Radius.sm).accessibilityText(t('导入 {0}', [this.manifestName()]))
            .bindTips(t('导入 {0}', [this.manifestName()]), { appearingTime: 450 })
            .onClick(() => {
              if (this.draft.input.trim() && !this.draft.add()) { return; }
              this.getUIContext().getFocusController().clearFocus();
              this.choosing = true;
            })
        }
      }.width('100%')
      if (this.draft.rows().length) {
        Divider().color($r('app.color.divider')).strokeWidth(0.5)
        Column() {
          if (this.draft.installed().length) {
            Row({ space: Space.sm }) {
              Button(t('依赖树')).id('linux-packages-tree').attributeModifier(Btn.textSmall)
                .height(IS_PC ? 32 : 44).onClick(() => this.browse('tree'))
              Blank()
              Button(t('检查更新')).id('linux-packages-updates').attributeModifier(Btn.textSmall)
                .height(IS_PC ? 32 : 44).onClick(() => this.browse('updates'))
            }.width('100%')
          }
          ForEach(this.draft.rows(), (item: LinuxPackageRow) => {
            this.dependency(item)
          }, (item: LinuxPackageRow) => this.draft.manager + '/' + item.spec + '/' + item.change + '/' + item.installed)
        }.width('100%')
      }
    }.width('100%').padding(Space.md).backgroundColor($r('app.color.surface')).borderRadius(Radius.lg)
      .enabled(this.writable && !this.draft.pending)
      .bindSheet($$this.browsing, this.browser(), { radius: Radius.sheet, height: this.browserHeight(),
        detents: this.wide || IS_PC ? undefined : [this.browserHeight(), SheetSize.LARGE], dragBar: !this.wide && !IS_PC,
        preferType: this.wide || IS_PC ? SheetType.CENTER : SheetType.BOTTOM, maskColor: '#33000000', showClose: false,
        onWillDismiss: (action: DismissSheetAction) => {
          if (action.reason !== DismissReason.PRESS_BACK || !this.browserBack?.()) { action.dismiss(); }
        }, onDisappear: () => { this.browserBack = undefined; }, backgroundColor: $r('app.color.surface') })
  }

  private installLabel(): string {
    if (!this.draft.needsNetwork()) { return this.draft.bundledReact() ? t('离线安装') : t('应用更改'); }
    return this.runtime.settings.allowNetwork ? t('安装依赖') : t('联网后可安装');
  }

  @Builder
  private actions() {
    if (this.draft.pending === 'install') {
      LinuxInstallStatus({ draft: this.draft, starting: this.runtime.starting, stopping: this.runtime.stopping })
    } else if (this.draft.loadError) {
      Row({ space: Space.sm }) {
        Button(t('重试')).attributeModifier(Btn.tonal).layoutWeight(1).onClick(() => this.load())
        Button(t('清空依赖')).attributeModifier(Btn.textSmall).fontColor($r('app.color.danger')).enabled(!this.locked())
          .onClick(() => this.askClear())
      }.width('100%')
    } else if (!this.draft.count() && !this.draft.input.trim() && this.draft.snapshot) {
      Button(t('清空依赖')).id('linux-packages-clear').attributeModifier(Btn.tonal).width('100%')
        .fontColor($r('app.color.danger')).enabled(!this.locked()).onClick(() => this.askClear())
    } else if (!this.runtime.settings.enabled || this.runtime.fault || !this.runtime.settings.allowInput ||
      !this.runtime.settings.allowOutput) {
      Button(t('沙盒管理')).id('linux-packages-manage').attributeModifier(Btn.tonal).width('100%').onClick(this.onManage)
    } else if (!this.draft.changed()) {
      if (this.draft.notice && this.draft.snapshot) {
        Button(this.fromTerminal ? t('返回终端') : t('返回代码')).id('linux-packages-done').attributeModifier(Btn.primary).width('100%').onClick(this.onBack)
      }
    } else {
      Button(this.installLabel()).id('linux-packages-install').attributeModifier(Btn.primary).width('100%')
        .enabled(!this.locked() && (this.runtime.settings.allowNetwork || !this.draft.needsNetwork()) && this.draft.changed()).onClick(() => this.install())
    }
  }

  private blockReason(): string {
    if (!this.runtime.settings.allowInput || !this.runtime.settings.allowOutput) {
      return t('安装依赖需要工作区导入和导出权限。');
    }
    if (this.runtime.running?.kind === 'web') { return t('停止 Web 应用后即可安装依赖。'); }
    if (this.runtime.running && !this.draft.pending) { return t('请等待当前沙盒操作结束。'); }
    if (this.draft.pending) { return ''; }
    const hints: string[] = [];
    if (this.draft.needsNetwork('npm')) { hints.push(t('npm 安装时禁用生命周期脚本。')); }
    if (this.draft.needsNetwork('pip')) { hints.push(t('pip 仅安装兼容的 wheel 包。')); }
    return hints.join('\n');
  }

  build() {
    Column({ space: Space.sm }) {
      Row({ space: Space.sm }) {
        if (this.showBack) {
          IconButton({ chevron: 'left', label: this.fromTerminal ? t('返回终端') : t('返回代码'), compId: 'linux-packages-back', ghost: true,
            diameter: IS_PC ? 32 : 44, onTap: this.onBack })
        }
        Text(t('工作区依赖')).fontFamily(this.appearance.fontFamily).fontSize(Font.title)
          .fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary')).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        linuxMirrorPicker({ appearance: this.appearance, selected: this.runtime.settings.packageMirror, locked: this.locked(),
          compId: 'linux-packages-mirror', onError: (message: string) => { this.draft.error = message; } })
        if (this.draft.changed() && !this.draft.pending && !this.draft.loadError) {
          Button(t('撤销更改')).id('linux-packages-reset').attributeModifier(Btn.textSmall).onClick(() => this.draft.reset())
        } else if (this.draft.snapshot) {
          Text(storageSize(this.draft.snapshot.bytes)).fontSize(Font.small).fontColor($r('app.color.text_secondary'))
        }
      }.width('100%').constraintSize({ minHeight: IS_PC ? 36 : 44 }).padding({ left: this.showBack ? 0 : Space.sm, right: Space.sm })
      Scroll(this.contentScroller) {
        Column({ space: Space.md }) {
          if (this.draft.error) {
            Column() {
              noticeBanner({ appearance: this.appearance, text: this.draft.error, compId: 'linux-packages-error' })
            }.width('100%')
              .onAppear(() => this.contentScroller.scrollEdge(Edge.Top))
          }
          if (this.draft.notice) {
            Text(this.draft.notice).id('linux-packages-result').width('100%').fontSize(Font.small).fontColor(this.appearance.accent)
              .onAppear(() => this.contentScroller.scrollEdge(Edge.Top))
          }
          if (this.draft.log) {
            Scroll(this.logScroller) {
              Text(this.draft.log).id('linux-packages-log').fontFamily('monospace').fontSize(12).lineHeight(19)
                .fontColor(LinuxInk.text).copyOption(CopyOptions.LocalDevice).width('100%').padding(Space.md)
                .wordBreak(WordBreak.BREAK_ALL).onAreaChange(() => this.logScroller.scrollEdge(Edge.Bottom))
            }.width('100%').constraintSize({ maxHeight: 172 }).backgroundColor(LinuxInk.canvas).borderRadius(Radius.md)
          }
          if (this.draft.loadError) {
            noticeBanner({ appearance: this.appearance, text: this.draft.loadError, compId: 'linux-packages-read-error' })
          } else if (this.draft.pending === 'read') {
            LoadingProgress().width(26).height(26).color(this.appearance.accent)
          } else {
            this.editor()
            if (this.blockReason()) {
              Text(this.blockReason()).id('linux-packages-blocked').width('100%').fontSize(13).lineHeight(20)
                .fontFamily(this.appearance.fontFamily).fontColor($r('app.color.text_secondary'))
            }
          }
        }.width('100%').padding({ bottom: Space.md })
      }.layoutWeight(1).width('100%').align(Alignment.Top)
      if (this.draft.pending !== 'read') {
        if (!this.draft.loadError && this.draft.pending !== 'install' &&
          (this.runtime.settings.allowNetwork || this.draft.needsNetwork())) {
          Column() {
            linuxNetworkSwitch({ appearance: this.appearance, online: this.runtime.settings.allowNetwork, compId: 'linux-packages-network',
              locked: this.locked() || !this.runtime.settings.enabled || !!this.runtime.fault,
              onError: (message: string) => { this.draft.error = message; } })
          }.width('100%').borderRadius(Radius.lg).backgroundColor($r('app.color.surface'))
        }
        this.actions()
      }
    }.width('100%').height('100%').constraintSize({ maxWidth: 560 })
      .onAreaChange((_old: Area, area: Area) => { this.wide = Number(area.width) >= 480; })
      .bindSheet($$this.choosing, this.picker(), { radius: Radius.sheet, height: '72%', dragBar: true,
        showClose: false, backgroundColor: $r('app.color.surface') })
  }
}
