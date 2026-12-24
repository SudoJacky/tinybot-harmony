import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { Btn, Font, Radius, Space } from '../common/Theme';
import { noticeBanner, IconButton } from '../common/Widgets';
import { t } from '../model/I18n';
import { LinuxMirrorRoots } from '../model/LinuxMirrors';
import { LinuxPackageNode } from '../model/LinuxPackageGraph';
import { RegistryPackage } from '../model/LinuxPackageVersions';
import { Cancellation } from '../services/Cancellation';
import { LinuxPackageRegistry, PackageCheck } from '../services/LinuxPackageRegistry';
import { linuxRuntime, LinuxRuntimeSnapshot } from '../services/LinuxRuntime';
import { LinuxWorkspace, LinuxWorkspaceScope } from '../services/LinuxWorkspace';
import { LinuxPackageBrowserModel, PackagePage } from '../viewmodel/LinuxPackageBrowser';
import { LinuxPackageDraft } from '../viewmodel/LinuxPackageDraft';
import { linuxMirrorPicker, linuxNetworkSwitch } from './LinuxSettingsControls';

@Component
export struct LinuxPackageBrowser {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink draft: LinuxPackageDraft;
  @Prop writable: boolean = false;
  @State private vm: LinuxPackageBrowserModel = new LinuxPackageBrowserModel();
  @State private runtime: LinuxRuntimeSnapshot = linuxRuntime.snapshot();
  initial: PackagePage = 'search';
  name: string = '';
  scope: LinuxWorkspaceScope = { id: '', project: false };
  onClose: () => void = () => {};
  onBackReady?: (back: () => boolean) => void;
  private scroller: Scroller = new Scroller();
  private unsubscribe?: () => void;
  private active: boolean = false;
  private sources?: Record<string, LinuxMirrorRoots>;
  private registry: LinuxPackageRegistry = new LinuxPackageRegistry(() =>
    this.active && this.online() && linuxRuntime.snapshot().settings.allowNetwork, async (): Promise<string> => {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const bytes = await context.resourceManager.getRawFileContent('linux/wheel-target.json');
    return util.TextDecoder.create('utf-8').decodeToString(bytes);
  }, () => this.roots());

  private roots(): LinuxMirrorRoots {
    if (!this.sources) {
      try {
        const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
        const bytes = context.resourceManager.getRawFileContentSync('linux-mirrors.json');
        this.sources = JSON.parse(util.TextDecoder.create('utf-8').decodeToString(bytes)) as Record<string, LinuxMirrorRoots>;
      } catch (error) {
        throw new Error(t('无法读取镜像源配置。{0}', [(error as Error).message]));
      }
    }
    return this.sources[this.runtime.settings.packageMirror];
  }

  aboutToAppear(): void {
    this.active = true;
    this.vm.open(this.draft, this.initial, this.name);
    this.onBackReady?.(() => this.back());
    this.runtime = linuxRuntime.snapshot();
    this.unsubscribe = linuxRuntime.subscribe(() => {
      const previous = this.online();
      const mirror = this.runtime.settings.packageMirror;
      this.runtime = linuxRuntime.snapshot();
      if (this.vm.page === 'tree') { return; }
      const switched = mirror !== this.runtime.settings.packageMirror;
      if (switched) { this.vm.mirrorChanged(); this.scroller.scrollEdge(Edge.Top); }
      else if (previous && !this.online()) { this.vm.stop(); }
      if ((switched || !previous) && this.online() && this.vm.needsLookup()) { this.run(); }
    });
    if (this.vm.page === 'search') {
      this.vm.suggest();
      if (!this.vm.npm) { this.loadNames(); }
      // A typed PyPI prefix should show offline suggestions before an exact lookup.
      if (this.vm.npm && this.vm.query && this.online()) { this.run(); }
    } else { this.run(); }
  }

  aboutToDisappear(): void {
    this.active = false;
    this.unsubscribe?.();
    this.vm.stop();
  }

  private async loadNames(): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const names = await context.resourceManager.getRawFileContent('linux-pypi-names.txt');
      if (this.active) { this.vm.setPythonIndex(util.TextDecoder.create('utf-8').decodeToString(names)); }
    } catch (error) {
      if (this.active) { this.vm.error = (error as Error).message; }
    }
  }

  private online(): boolean {
    return this.runtime.settings.enabled && this.runtime.settings.allowNetwork && !this.runtime.fault;
  }

  private title(): string {
    if (this.vm.page === 'versions') { return this.vm.name; }
    if (this.vm.page === 'tree') { return t('依赖树') + ' · ' + this.draft.manager; }
    if (this.vm.page === 'updates') { return t('检查更新') + ' · ' + this.draft.manager; }
    return this.vm.npm ? t('搜索 npm 包') : t('搜索 PyPI 包');
  }

  private run(): void {
    this.getUIContext().getFocusController().clearFocus();
    if (this.vm.page === 'tree') {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const key = this.draft.snapshot?.key ?? '';
      const store = new LinuxWorkspace(context, this.scope);
      this.vm.tree((signal: Cancellation) => store.packageGraph(key, this.vm.npm, signal));
    } else if (this.online()) {
      if (this.vm.page === 'updates') { this.vm.checkUpdates(this.draft, this.registry); }
      else if (this.vm.page === 'versions') { this.vm.showVersions(this.vm.name, this.registry); }
      else { this.vm.search(this.registry); }
    }
  }

  private apply(pins: string[]): void {
    if (this.writable && this.vm.apply(this.draft, pins)) { this.vm.stop(); this.onClose(); }
  }

  private back(): boolean {
    if (!this.active || !this.vm.canGoBack()) { return false; }
    this.getUIContext().getFocusController().clearFocus();
    this.vm.back();
    if (this.online() && this.vm.needsLookup()) { this.run(); }
    this.scroller.scrollEdge(Edge.Top);
    return true;
  }

  @Builder
  private heading() {
    Row({ space: Space.sm }) {
      if (this.vm.canGoBack()) {
        IconButton({ chevron: 'left', compId: 'linux-browser-back', label: t('返回'),
          onTap: () => { this.back(); } })
      }
      Text(this.title()).fontFamily(this.appearance.fontFamily).fontSize(Font.title).fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary')).layoutWeight(1).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
      if (this.vm.page !== 'tree') {
        linuxMirrorPicker({ appearance: this.appearance, selected: this.runtime.settings.packageMirror, compId: 'linux-browser-mirror',
          locked: this.runtime.saving || !!this.runtime.active || !this.runtime.ready || !this.writable,
          onError: (message: string) => { this.vm.error = message; } })
      }
      IconButton({ icon: $r('sys.symbol.xmark'), iconSize: 16, compId: 'linux-browser-close',
        label: t('关闭'), onTap: () => { this.vm.stop(); this.onClose(); } })
    }.width('100%')
  }

  @Builder
  private searchField() {
    Row({ space: Space.sm }) {
      TextInput({ text: this.vm.query, placeholder: this.vm.npm ? t('包名或关键词') : t('输入包名查找版本') })
        .id('linux-browser-query').maxLength(160).layoutWeight(1).height(46).borderRadius(Radius.md)
        .fontColor($r('app.color.text_primary')).fontSize(Font.small).backgroundColor($r('app.color.surface_variant'))
        .enterKeyType(EnterKeyType.Search).cancelButton({ style: CancelButtonStyle.INPUT })
        .onChange((text: string) => { this.vm.edit(text); this.scroller.scrollEdge(Edge.Top); })
        .onSubmit(() => { if (this.vm.query.trim() && this.online()) { this.run(); } })
      Button(this.vm.npm ? t('搜索') : t('查版本')).id('linux-browser-search').attributeModifier(Btn.tonal)
        .enabled(this.online() && !!this.vm.query.trim() && !this.vm.pending).onClick(() => this.run())
    }.width('100%')
  }

  @Builder
  private resultRow(item: RegistryPackage) {
    Row({ space: Space.sm }) {
      Column({ space: Space.xs }) {
        Text(item.name).fontFamily('monospace').fontSize(Font.small).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary')).wordBreak(WordBreak.BREAK_ALL)
        if (item.description) {
          Text(item.description).fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      if (item.version) {
        Text(item.version).fontFamily('monospace').fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
          .constraintSize({ maxWidth: '34%' }).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(13).fontColor([$r('app.color.text_secondary')])
    }.id('linux-browser-package-' + item.name).width('100%').constraintSize({ minHeight: 50 })
      .padding({ top: Space.sm, bottom: Space.sm, right: Space.md }).accessibilityGroup(true).accessibilityText(t('选择 {0} 的版本', [item.name]))
      .onClick(() => {
        this.getUIContext().getFocusController().clearFocus();
        this.vm.showVersions(item.name, this.online() ? this.registry : undefined);
        this.scroller.scrollEdge(Edge.Top);
      })
  }

  @Builder
  private versionRow(version: string) {
    Row({ space: Space.sm }) {
      Text(version).fontSize(Font.small).fontFamily('monospace').layoutWeight(1).fontColor($r('app.color.text_primary'))
      if (this.vm.index?.latest === version) {
        Text(t('最新')).fontSize(Font.caption).fontColor(this.appearance.accent)
      }
      if (this.vm.current(this.draft.installed()) === version) {
        Text(t('已安装')).fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
      }
      if (this.vm.current(this.draft.specs()) === version) {
        SymbolGlyph($r('sys.symbol.checkmark')).fontSize(16).fontColor([this.appearance.accent])
      }
    }.id('linux-browser-version-' + version).width('100%').constraintSize({ minHeight: 48 }).padding({ right: Space.md })
      .accessibilityGroup(true).accessibilitySelected(this.vm.current(this.draft.specs()) === version)
      .onClick(() => this.apply([this.vm.pin(this.vm.name, version)]))
  }

  @Builder
  private checkRow(item: PackageCheck) {
    Row({ space: Space.sm }) {
      Column({ space: Space.xs }) {
        Text(item.name).fontFamily('monospace').fontSize(Font.small).fontColor($r('app.color.text_primary'))
        Text(item.error || (item.update ? item.installed + ' → ' + item.latest : item.installed))
          .fontSize(Font.caption).fontColor(item.error ? $r('app.color.danger') : $r('app.color.text_secondary'))
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      if (this.vm.canUpdate(item, this.draft)) {
        Button(t('更新')).id('linux-browser-update-' + item.name).attributeModifier(Btn.tonalSmall).height(44)
          .enabled(this.writable).accessibilityText(t('更新 {0}', [item.name]))
          .onClick(() => this.apply([this.vm.pin(item.name, item.latest)]))
      } else if (!item.error) {
        Text(item.update ? t('已编辑') : t('无需更新')).fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
      }
    }.width('100%').constraintSize({ minHeight: 58 }).padding({ top: Space.xs, bottom: Space.xs, right: Space.md })
  }

  @Builder
  private treeRow(node: LinuxPackageNode) {
    Row({ space: Space.sm }) {
      Text(this.vm.pin(node.name, node.version)).fontFamily('monospace').fontSize(Font.small).layoutWeight(1)
        .fontColor($r('app.color.text_primary')).wordBreak(WordBreak.BREAK_ALL).copyOption(CopyOptions.LocalDevice)
      if (this.vm.circular(node)) {
        Text(t('循环引用')).fontSize(Font.caption).fontColor($r('app.color.text_secondary'))
      } else if (node.children.length) {
        Text(String(node.children.length)).fontSize(Font.small).fontColor(this.appearance.accent)
        SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(13).fontColor([$r('app.color.text_secondary')])
      }
    }.id('linux-browser-node-' + node.name).width('100%').constraintSize({ minHeight: 50 }).padding({ right: Space.md })
      .accessibilityGroup(true).parallelGesture(TapGesture().onAction(() => {
        if (node.children.length && !this.vm.circular(node)) { this.vm.follow(node); this.scroller.scrollEdge(Edge.Top); }
      }))
  }

  @Builder
  private listing() {
    List({ scroller: this.scroller }) {
      if (this.vm.page === 'search') {
        ForEach(this.vm.results, (item: RegistryPackage) => {
          ListItem() { this.resultRow(item) }
        }, (item: RegistryPackage) => item.name + '/' + item.version + '/' + item.description)
        if (this.vm.searched && !this.vm.results.length) {
          ListItem() { Text(t('没有匹配的包。')).fontSize(Font.small).fontColor($r('app.color.text_secondary')) }
        }
      } else if (this.vm.page === 'versions') {
        ForEach(this.vm.versions(this.draft).slice(0, this.vm.limit), (version: string) => {
          ListItem() { this.versionRow(version) }
        }, (version: string) => this.vm.name + '/' + version)
        if (this.vm.versions(this.draft).length > this.vm.limit) {
          ListItem() {
            Button(t('加载更多')).id('linux-browser-more').attributeModifier(Btn.textSmall)
              .onClick(() => { this.vm.limit += 40; })
          }
        } else if (this.vm.index && !this.vm.versions(this.draft).length) {
          ListItem() { Text(t('没有匹配的版本。')).fontSize(Font.small).fontColor($r('app.color.text_secondary')) }
        }
      } else if (this.vm.page === 'updates') {
        ForEach(this.vm.checks, (item: PackageCheck) => {
          ListItem() { this.checkRow(item) }
        }, (item: PackageCheck) => item.name + '/' + item.latest + '/' + item.error)
      } else {
        ForEach(this.vm.branches().slice(0, this.vm.limit), (item: LinuxPackageNode) => {
          ListItem() { this.treeRow(item) }
        }, (item: LinuxPackageNode) => this.vm.trail.length + '/' + item.id)
        if (this.vm.branches().length > this.vm.limit) {
          ListItem() {
            Button(t('加载更多')).attributeModifier(Btn.textSmall).onClick(() => { this.vm.limit += 40; })
          }
        }
      }
    }.layoutWeight(1).width('100%').scrollBar(BarState.Auto)
      .divider({ strokeWidth: 0.5, color: $r('app.color.divider') })
  }

  build() {
    Column({ space: Space.sm }) {
      this.heading()
      if (this.vm.page === 'search') {
        this.searchField()
      } else if (this.vm.page === 'versions' && this.vm.index && (this.vm.index.versions.length > 10 || !!this.vm.filter)) {
        TextInput({ text: this.vm.filter, placeholder: t('筛选版本') }).id('linux-browser-filter')
          .height(44).width('100%').fontSize(Font.small).borderRadius(Radius.md).backgroundColor($r('app.color.surface_variant'))
          .fontColor($r('app.color.text_primary')).cancelButton({ style: CancelButtonStyle.INPUT })
          .onChange((value: string) => { this.vm.filter = value; this.vm.limit = 40; this.scroller.scrollEdge(Edge.Top); })
      } else if (this.vm.page === 'tree' && this.vm.trail.length) {
        Text(this.vm.breadcrumb()).id('linux-browser-trail')
          .fontFamily('monospace').fontSize(Font.small).fontColor(this.appearance.accent).width('100%')
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).copyOption(CopyOptions.LocalDevice)
      }
      if (this.vm.page !== 'tree' && !this.online()) {
        linuxNetworkSwitch({ appearance: this.appearance, online: this.runtime.settings.allowNetwork, compId: 'linux-browser-network',
          locked: this.runtime.saving || this.runtime.starting || !!this.runtime.running || !this.runtime.ready ||
            !this.runtime.settings.enabled || !!this.runtime.fault || !this.writable,
          subtitle: this.vm.npm ? t('联网查询 npm 包和版本。') : t('联网查询 PyPI 版本。'),
          onError: (message: string) => { this.vm.error = message; } })
      }
      if (this.vm.error) { noticeBanner({ appearance: this.appearance, text: this.vm.error, compId: 'linux-browser-error' }) }
      if (this.vm.pending) {
        Row({ space: Space.sm }) {
          LoadingProgress().width(24).height(24).color(this.appearance.accent)
          if (this.vm.page === 'updates') {
            Text(this.vm.checks.length + ' / ' + this.draft.installed().length)
              .fontSize(Font.small).fontColor($r('app.color.text_secondary'))
          }
        }.height(44).id('linux-browser-loading')
      }
      this.listing()
      if (!this.vm.pending && (this.vm.error || (this.vm.page === 'updates' && this.vm.checks.some((item: PackageCheck) => !!item.error)))) {
        Button(t('重试')).id('linux-browser-retry').attributeModifier(Btn.tonal).width('100%')
          .enabled(this.vm.page === 'tree' || this.online()).onClick(() => this.run())
      }
      if (this.vm.page === 'updates' && !this.vm.pending && this.vm.upgrades(this.draft).length > 1) {
        Button(t('全部加入清单（{0}）', [this.vm.upgrades(this.draft).length])).id('linux-browser-update-all')
          .attributeModifier(Btn.primary).width('100%').enabled(this.writable).onClick(() => this.apply(this.vm.upgrades(this.draft)))
      }
    }.width('100%').height('100%').padding(Space.lg)
  }
}
