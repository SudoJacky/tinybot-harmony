import { showNotice } from '../common/Toast';
import { PageEnterFrame } from '../common/AnimatedPage';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { systemMaterialAttribute } from '../common/MaterialAttributes';
import { AdaptiveUi } from '../model/AdaptiveUi';
import { t } from '../model/I18n';
import { ChatViewModel } from '../viewmodel/ChatViewModel';
import { HubIdentity, SkillData } from '../model/Skills';
import { HubEntry, hubNewer, sameHubSkill, hubIdentity } from '../model/SkillHub';
import { skillFileCount, skillResultCount } from '../model/SkillReading';
import { SkillQuery, skillDisplayName, skillDescription, matchingSkills } from '../model/SkillCompletion';
import { Cancellation } from '../services/Cancellation';
import { SkillMarketViewModel } from '../viewmodel/SkillMarketViewModel';
import { skillResultText, SkillSynopsis } from './SkillResultText';
import { skillIcon, skillArtwork } from './SkillIcon';
import { SkillMarket } from './SkillMarket';
import { SkillFileList, SkillFilePage, localSkillFile, installedFiles } from './SkillFiles';
import { builtinSkillInfo, skillReferencePaths } from '../model/SkillReferences';
import { Btn, Font, Motion, Radius, Space, Styles } from '../common/Theme';
import { noticeBanner, emptyState, Segmented, statusTag, NavRow, rowDivider, GroupCard } from '../common/Widgets';

@Component
export struct SkillsPanel {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @ObjectLink app: ChatViewModel;
  onEdit: (name: string, done: (name: string) => void) => void = () => {};
  onFile: (file: SkillFilePage) => void = () => {};
  onFiles: (list: SkillFileList) => void = () => {};
  onUse: () => void = () => {};
  onOpen: (item: HubIdentity, listing?: HubEntry) => void = () => {};
  query?: SkillQuery;
  @State private market: SkillMarketViewModel = new SkillMarketViewModel();
  @State private tab: number = 0;
  @State private marketOnly: boolean = false;
  @State private latest: HubIdentity[] = [];
  @State private checking: boolean = false;
  @State private updateError: string = '';
  @State private search: string = '';
  @State private filter: string = 'all';
  @State private missing: string[] = [];
  @State private restoring: string = '';
  @State private restored: number = 0;
  @State private wide: boolean = false;
  @State private inspectedName: string = '';
  @State private showing: boolean = false;
  private pending?: () => void;
  private alive: boolean = false;
  private updateSignal?: Cancellation;
  private restoreSignal?: Cancellation;
  private localScroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.alive = true;
    this.checkFiles();
    if (this.query) {
      this.tab = 1;
      this.market.keyword = this.query.text.slice(0, 120);
      if (this.market.keyword) { this.market.sort = 'score'; }
    }
  }
  aboutToDisappear(): void { this.alive = false; this.updateSignal?.cancel(); this.restoreSignal?.cancel(); }

  private async checkFiles(): Promise<void> {
    try { this.missing = await this.app.missingSkillArchives(); }
    catch (error) { this.updateError = (error as Error).message; }
  }

  private async restore(name: string): Promise<void> {
    const skill = this.app.extensions.skills.find((entry) => entry.name === name);
    if (!skill) { return; }
    const source = skill.source;
    if (this.restoring || !source?.archive || !source.hub || !this.canBrowse()) { return; }
    const signal = new Cancellation();
    this.restoreSignal = signal;
    this.restoring = source.archive; this.restored = 0; this.updateError = '';
    try {
      await this.app.skillHub.packages.restore(source.archive, source.hub, skill.files, signal, (count: number) => {
        this.restored = count;
      });
      if (!signal.cancelled) { await this.checkFiles(); }
    } catch (error) {
      if (!signal.cancelled) { this.updateError = (error as Error).message; }
    } finally { this.restoring = ''; this.restoreSignal = undefined; }
  }

  private selectedSkills(): SkillData[] {
    const skills = this.app.extensions.skills;
    const custom = skills.filter((skill) => !builtinSkillInfo(skill)).reverse();
    const builtins = skills.filter((skill) => !!builtinSkillInfo(skill));
    const list = custom.concat(builtins).filter((skill) => {
      switch (this.filter) {
        case 'enabled': return skill.enabled;
        case 'disabled': return !skill.enabled;
        case 'market': return !!skill.source?.hub;
        case 'builtin': return !!builtinSkillInfo(skill);
        case 'custom': return !skill.source?.hub && !builtinSkillInfo(skill);
        case 'updates': return this.newer(skill);
        default: return true;
      }
    });
    return matchingSkills(list, this.search, true);
  }

  private filterLabel(key: string): string {
    if (key === 'enabled') { return t('已启用'); }
    if (key === 'disabled') { return t('已停用'); }
    if (key === 'market') { return 'SkillHub'; }
    if (key === 'builtin') { return t('内置'); }
    if (key === 'custom') { return t('自定义'); }
    if (key === 'updates') { return t('可更新'); }
    return t('全部技能');
  }

  private sourceLabel(skill: SkillData): string {
    if (skill.source?.hub) { return 'SkillHub  ·  v' + skill.source.hub.version; }
    if (builtinSkillInfo(skill)) { return t('内置'); }
    return skill.source ? t('已导入') : t('自定义');
  }

  private subtitle(skill: SkillData): string {
    const source = this.sourceLabel(skill);
    const hub = skill.source?.hub;
    if (hub && this.search.trim()) {
      const query = this.search.trim().toLowerCase();
      const publisher = hub.namespace || hub.owner;
      if (publisher.toLowerCase().includes(query)) { return 'SkillHub  ·  @' + publisher; }
      if (skill.name.toLowerCase().includes(query)) { return 'SkillHub  ·  /skill:' + skill.name; }
    }
    if (skill.source?.modified) { return source + '  ·  ' + t('本地已修改'); }
    if (skill.manualOnly) { return source + '  ·  ' + t('仅手动调用'); }
    if (skill.source?.alias) { return 'SkillHub  ·  /skill:' + skill.name; }
    if (!hub && skillDisplayName(skill) !== skill.name) { return source + '  ·  /skill:' + skill.name; }
    return source;
  }

  private showActions(skill: SkillData): void {
    this.getUIContext().getFocusController().clearFocus();
    this.inspectedName = skill.name;
    this.showing = true;
  }

  private inspected(): SkillData | undefined {
    return this.app.extensions.skills.find((skill) => skill.name === this.inspectedName);
  }

  private afterSheet(action: () => void): void {
    this.pending = action;
    this.showing = false;
  }

  private edit(name: string): void {
    this.getUIContext().getFocusController().clearFocus();
    this.onEdit(name, (saved: string) => {
      if (!saved || !this.alive) { return; }
      if (!this.selectedSkills().some((item) => item.name === saved)) { this.search = ''; this.filter = 'all'; }
      this.getUIContext().postFrameCallback(new PageEnterFrame(() => {
        if (!this.alive || this.tab !== 0) { return; }
        const index = this.selectedSkills().findIndex((item) => item.name === saved);
        if (index >= 0) { this.localScroller.scrollToIndex(index, false, ScrollAlign.CENTER); }
      }));
      showNotice(this.getUIContext(), { message: name ? t('技能已保存') : t('技能已创建并启用'),
        systemMaterial: this.appearance.surface });
    });
  }

  private showLocalFiles(name: string): void {
    this.getUIContext().getFocusController().clearFocus();
    const skill = this.app.extensions.skills.find((entry) => entry.name === name);
    if (!skill) { return; }
    const list = installedFiles(skill);
    if (list.entries.length === 1) { this.onFile(list.entries[0]); }
    else { this.onFiles(list); }
  }

  private use(skill: SkillData): void {
    const applied = this.app.useSkill(skill.name, this.query, (message: string) => {
      showNotice(this.getUIContext(), { message: message, systemMaterial: this.appearance.surface });
    });
    if (applied) { this.onUse(); }
  }

  private installed(): SkillData[] {
    return this.app.extensions.skills.filter((skill) => !!skill.source?.hub);
  }

  private newer(skill: SkillData): boolean {
    const hub = skill.source?.hub;
    return !!hub && this.latest.some((item) => sameHubSkill(item, hub) && hubNewer(item.version, hub.version));
  }

  private async checkUpdates(): Promise<void> {
    if (this.checking) { return; }
    const signal = new Cancellation();
    this.updateSignal = signal;
    this.checking = true; this.updateError = '';
    const installed = this.installed();
    const versions: HubIdentity[] = [];
    let updateError = '';
    try {
      for (let i = 0; i < installed.length; i += 3) {
        if (signal.cancelled) { return; }
        await Promise.all(installed.slice(i, i + 3).map(async (skill) => {
          try {
            const detail = await this.app.skillHub.detail(skill.source!.hub!, signal);
            versions.push(hubIdentity(detail));
          }
          catch (error) { updateError = skill.name + ' · ' + (error as Error).message; }
        }));
      }
      if (!signal.cancelled) {
        this.latest = versions;
        if (updateError) { this.updateError = updateError; }
      }
    } finally { this.checking = false; }
  }

  private updateStatus(): string {
    if (this.checking) { return t('正在检查…'); }
    const installed = this.installed();
    const count = installed.filter((skill) => this.newer(skill)).length;
    if (count === 1) { return t('1 个技能可更新'); }
    if (count) { return t('{0} 个技能可更新', [count]); }
    const current = installed.every((skill) => this.latest.some((item) => sameHubSkill(item, skill.source!.hub!) && item.version === skill.source!.hub!.version));
    return installed.length && current && !this.updateError ? t('已是最新版本') : '';
  }

  private canBrowse(): boolean {
    return this.marketOnly || this.app.extensions.webEnabled;
  }

  private withMarketAccess(action: () => void): void {
    if (this.canBrowse()) { action(); return; }
    this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface, title: t('技能市场需要联网'),
      message: t('仅在本次管理技能时连接 SkillHub，助手的网页读取与搜索仍保持关闭。'),
      primaryButton: { value: t('取消'), action: () => {} },
      secondaryButton: { value: t('仅本次允许'), action: () => { this.marketOnly = true; action(); } } });
  }

  private browse(): void {
    this.getUIContext().getFocusController().clearFocus();
    if (this.search.trim()) {
      this.market.cancel();
      this.market.page = 0;
      this.market.clearFilters();
      this.market.keyword = this.search.trim().slice(0, 120);
      this.market.sort = 'score';
    }
    this.tab = 1;
  }

  private emptyTitle(): string {
    if (!this.search && this.filter === 'updates') {
      if (this.checking) { return t('正在检查…'); }
      if (this.updateStatus() === t('已是最新版本')) { return t('已是最新版本'); }
      if (!this.installed().length) { return t('还没有从 SkillHub 安装技能'); }
      return t('检查技能更新');
    }
    if (!this.search && this.filter === 'market') { return t('还没有从 SkillHub 安装技能'); }
    return t('没有找到匹配的技能');
  }

  private locked(): boolean {
    return this.app.sharedBusy || this.app.saveError.length > 0 || !!this.restoring;
  }

  private confirmDelete(skill: SkillData): void {
    this.getUIContext().showAlertDialog({ systemMaterial: this.appearance.surface, title: t('删除技能？'), message: skill.name + t("\n已保存的对话记录会保留。"),
      primaryButton: { value: t("取消"), action: () => {} },
      secondaryButton: { value: t("删除"), fontColor: $r('app.color.danger'),
        action: () => { this.app.changeSkill(skill.name, true); } } });
  }

  @Builder
  filterMenu() {
    Menu() {
      ForEach(['all', 'enabled', 'disabled', 'custom', 'market', 'builtin', 'updates'], (key: string) => {
        MenuItem({ content: this.filterLabel(key) }).id('skill-filter-' + key)
          .selected(this.filter === key).selectIcon(true).onClick(() => {
            this.filter = key; this.localScroller.scrollToIndex(0);
          })
      }, (key: string) => key)
    }
  }

  @Builder
  localToolbar() {
    Row({ space: Space.sm }) {
      Search({ value: this.search, placeholder: t('搜索我的技能') }).id('skill-local-search')
        .textFont({ family: this.appearance.fontFamily, size: 15 }).placeholderFont({ family: this.appearance.fontFamily, size: 15 })
        .height(44).layoutWeight(1).backgroundColor($r('app.color.surface')).borderRadius(Radius.md)
        .placeholderColor($r('app.color.text_tertiary')).fontColor($r('app.color.text_primary'))
        .onChange((value: string) => { this.search = value; this.localScroller.scrollToIndex(0); })
        .onSubmit(() => this.getUIContext().getFocusController().clearFocus())
      Button({ type: ButtonType.Normal }) {
        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.plus')).fontSize(16).fontColor([this.appearance.onAccent]).accessibilityLevel('no')
          Text(t('新建技能')).fontSize(14).fontWeight(FontWeight.Medium).fontFamily(this.appearance.fontFamily)
            .fontColor(this.appearance.onAccent)
        }
      }.id('add-skill').height(44).padding({ left: 14, right: 16 }).borderRadius(Radius.md)
        .backgroundColor(this.appearance.accent).accessibilityText(t('新建技能')).enabled(!this.locked())
        .clickEffect(this.appearance.effectStrength ? Motion.press : null).onClick(() => this.edit(''))
    }.width('100%').padding({ left: Space.page, right: Space.page, top: Space.xs })
    Row({ space: Space.sm }) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: 5 }) {
          Text(this.filterLabel(this.filter)).fontSize(15).fontFamily(this.appearance.fontFamily).fontWeight(FontWeight.Medium)
            .fontColor(this.filter === 'all' ? $r('app.color.text_primary') : this.appearance.accent)
          SymbolGlyph($r('sys.symbol.chevron_down')).fontSize(12)
            .fontColor([this.filter === 'all' ? $r('app.color.text_secondary') : this.appearance.accent])
        }
      }.id('skill-local-filter').height(44).padding({ right: 4 }).backgroundColor(Color.Transparent)
        .bindMenu(this.filterMenu, { systemMaterial: this.appearance.menu, mask: false })
      Text(this.search.trim() || this.filter !== 'all' ? skillResultCount(this.selectedSkills().length) :
        this.updateStatus() ? this.updateStatus() :
          t('已启用 {0}/{1}', [this.app.extensions.skills.filter((item) => item.enabled).length, this.app.extensions.skills.length]))
        .fontFamily(this.appearance.fontFamily).fontSize(13).fontColor($r('app.color.text_secondary'))
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
      if (this.installed().length) {
        if (this.checking) { LoadingProgress().width(18).height(18).color(this.appearance.accent) }
        Button(t('检查更新')).id('hub-check-updates').attributeModifier(Btn.textSmall).height(44)
          .padding({ left: 4, right: 4 }).enabled(!this.checking && !this.restoring)
          .onClick(() => this.withMarketAccess(() => this.checkUpdates()))
      }
    }.height(46).width('100%').padding({ left: Space.page + 2, right: Space.page })
    if (this.updateError) {
      Column() {
        noticeBanner({ appearance: this.appearance, text: this.updateError, actionLabel: t('关闭'),
          onAction: () => { this.updateError = ''; } })
      }.width('100%')
        .padding({ left: Space.page, right: Space.page, bottom: Space.sm })
    }
  }

  @Builder
  actionSheet(skill: SkillData) {
    Scroll() {
      Column({ space: Space.md }) {
        Column({ space: Space.md }) {
          Row({ space: Space.md }) {
            skillIcon({ appearance: this.appearance, plain: true, category: skillArtwork(skill), diameter: 48 })
            Column({ space: Space.xs }) {
              Text(skillDisplayName(skill)).fontFamily(this.appearance.fontFamily).fontSize(18).fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.text_primary')).copyOption(CopyOptions.LocalDevice)
              Text('/skill:' + skill.name).id('local-skill-command').fontFamily('monospace').fontSize(13)
                .fontColor(this.appearance.accent).copyOption(CopyOptions.LocalDevice)
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
          }.width('100%')
          SkillSynopsis({ content: skillDescription(skill) })
          Flex({ wrap: FlexWrap.Wrap }) {
            statusTag({ appearance: this.appearance, text: this.sourceLabel(skill), margin: { right: 6, bottom: 4 } })
            if (skill.manualOnly) { statusTag({ appearance: this.appearance, text: t('仅手动调用'), margin: { right: 6, bottom: 4 } }) }
            if (skill.source?.modified) { statusTag({ appearance: this.appearance, text: t('本地已修改'), margin: { right: 6, bottom: 4 } }) }
          }.width('100%')
        }.width('100%').alignItems(HorizontalAlign.Start).padding(Space.lg).backgroundColor($r('app.color.surface')).borderRadius(Radius.lg)
        if (skill.enabled) {
          Button(t('在对话中使用')).id('sheet-use-skill').attributeModifier(Btn.primary).width('100%')
            .enabled(!this.app.busy && !this.app.active.archived && !this.app.saveError)
            .onClick(() => this.afterSheet(() => this.use(skill)))
        } else {
          Button(t('启用技能')).id('sheet-enable-skill').attributeModifier(Btn.primary).width('100%')
            .enabled(!this.locked()).onClick(() => this.afterSheet(() => this.app.changeSkill(skill.name)))
        }
        GroupCard() {
          NavRow({ icon: $r('sys.symbol.doc_text'), title: t('查看指令'), value: 'SKILL.md', compId: 'view-instructions',
            onTap: () => this.afterSheet(() => this.onFile(localSkillFile({ path: 'SKILL.md', content: skill.document }))) })
          if (skillReferencePaths(skill).length) {
            rowDivider(54)
            NavRow({ icon: $r('sys.symbol.folder'), title: t('技能文件'),
              value: skillFileCount(skillReferencePaths(skill).length + 1), compId: 'sheet-skill-files',
              onTap: () => this.afterSheet(() => this.showLocalFiles(skill.name)) })
          }
          if (skill.source?.hub) {
            rowDivider(54)
            NavRow({ icon: $r('sys.symbol.wand_and_stars'), title: t('查看市场详情'),
              value: '@' + (skill.source.hub.namespace || skill.source.hub.owner), compId: 'view-market-skill',
              onTap: () => this.afterSheet(() => this.withMarketAccess(() => this.onOpen(skill.source!.hub!))) })
          }
          rowDivider(54)
          NavRow({ icon: $r('sys.symbol.square_and_pencil'), title: t('编辑技能'), compId: 'edit-skill-' + skill.name,
            disabled: this.locked(), onTap: () => this.afterSheet(() => this.edit(skill.name)) })
        }
        if (!builtinSkillInfo(skill)) {
          Button(t('删除技能')).id('delete-skill-' + skill.name).attributeModifier(Btn.text).width('100%').height(44).fontColor($r('app.color.danger'))
            .enabled(!this.locked()).onClick(() => this.afterSheet(() => this.confirmDelete(skill)))
        }
      }.padding({ left: Space.page, right: Space.page, top: 4, bottom: 32 }).width('100%')
    }.width('100%').scrollBar(BarState.Auto)
  }

  @Builder
  sheet() {
    if (this.inspected()) { this.actionSheet(this.inspected()!) }
  }

  @Builder
  restoreState(skill: SkillData) {
    if (skill.source?.archive && this.missing.includes(skill.source.archive)) {
      if (this.restoring === skill.source.archive) {
        Row({ space: Space.sm }) {
          LoadingProgress().width(20).height(20).color(this.appearance.accent)
          Text(t('正在恢复 {0}/{1}', [this.restored, skill.files.filter((file) => !!file.asset).length]))
            .layoutWeight(1).fontSize(13).fontColor($r('app.color.text_primary'))
          Button(t('取消')).attributeModifier(Btn.textSmall).onClick(() => this.restoreSignal?.cancel())
        }.width('100%')
      } else {
        noticeBanner({ appearance: this.appearance, text: this.canBrowse() ? t('本机缺少此版本的附件') : t('联网后可恢复附件'), danger: false,
          actionLabel: t('恢复附件'), actionEnabled: !this.locked(),
          onAction: () => this.withMarketAccess(() => this.restore(skill.name)) })
      }
    }
  }

  @Builder
  skillCard(skill: SkillData) {
    Column({ space: 4 }) {
      Row({ space: Space.sm }) {
        Row({ space: Space.md }) {
          skillIcon({ appearance: this.appearance, plain: true, category: skillArtwork(skill), diameter: 40 })
          Column({ space: 3 }) {
            skillResultText({ appearance: this.appearance, content: skillDisplayName(skill), query: this.search, title: true })
            Text(this.subtitle(skill))
              .fontFamily(this.appearance.fontFamily).fontSize(Font.caption).maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor($r('app.color.text_tertiary'))
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        }.layoutWeight(1).id('hub-local-' + skill.name).accessibilityGroup(true)
          .hoverEffect(HoverEffect.Highlight).onClick(() => this.showActions(skill))
        Toggle({ type: ToggleType.Switch, isOn: skill.enabled }).id('toggle-skill-' + skill.name)
          .attributeModifier(Styles.toggle).accessibilityText(skillDisplayName(skill))
          .selectedColor(this.appearance.accent).enabled(!this.locked())
          .attributeModifier(systemMaterialAttribute<ToggleAttribute>(this.appearance.control))
          .onChange((value: boolean) => { if (value !== skill.enabled) { this.app.changeSkill(skill.name); } })
      }.width('100%').constraintSize({ minHeight: this.wide ? 48 : 44 })
      Row() {
        skillResultText({ appearance: this.appearance, content: skillDescription(skill), query: this.search })
      }.width('100%').constraintSize({ minHeight: this.wide ? 42 : 0 })
        .onClick(() => this.showActions(skill))
      this.restoreState(skill)
      Row({ space: 4 }) {
        Button({ type: ButtonType.Normal }) {
          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.folder')).fontSize(15).fontColor([$r('app.color.text_secondary')]).accessibilityLevel('no')
            Text(skillFileCount(skillReferencePaths(skill).length + 1)).fontFamily(this.appearance.fontFamily)
              .fontSize(13).maxLines(1).fontColor($r('app.color.text_secondary')).textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }.id('skill-files-' + skill.name).height(44).padding({ right: 6 }).backgroundColor(Color.Transparent).flexShrink(1)
          .onClick(() => this.showLocalFiles(skill.name))
        Blank()
        if (this.newer(skill)) {
          Button(t('更新')).attributeModifier(Btn.textSmall).height(44).padding({ left: 8, right: 8 })
            .onClick(() => this.onOpen(skill.source!.hub!))
        }
        if (skill.enabled) {
          Button(t('在对话中使用')).id('use-skill-' + skill.name).attributeModifier(Btn.tonalSmall)
            .height(34).padding({ left: 12, right: 12 }).borderRadius(17).fontColor(this.appearance.onAccentContainer)
            .backgroundColor(this.appearance.accentContainer).responseRegion({ x: 0, y: -5, width: '100%', height: 44 })
            .enabled(!this.app.busy && !this.app.active.archived && !this.app.saveError)
            .onClick(() => this.use(skill))
        } else {
          Text(t('已停用')).fontSize(13).fontColor($r('app.color.text_tertiary')).padding({ right: 8 })
        }
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.ellipsis_circle')).fontSize(20).fontColor([$r('app.color.text_secondary')])
        }.id('skill-more-' + skill.name).width(44).height(44).backgroundColor(Color.Transparent).margin({ right: -8 })
          .accessibilityText(t('更多操作') + ' · ' + skillDisplayName(skill)).onClick(() => this.showActions(skill))
      }.width('100%')
    }.padding({ top: 10, left: 14, right: 14, bottom: 4 }).borderRadius(Radius.lg)
      .alignItems(HorizontalAlign.Start).width('100%').backgroundColor($r('app.color.surface'))
  }

  @Builder
  localSkills() {
    Column() {
      this.localToolbar()
      if (!this.selectedSkills().length) {
        Column() {
          if (this.search.trim() || this.filter === 'market' || !this.app.extensions.skills.length ||
            (this.filter === 'updates' && !this.installed().length)) {
            emptyState({ appearance: this.appearance, icon: $r('sys.symbol.magnifyingglass'), title: this.emptyTitle(),
              actionLabel: this.search.trim() ? t('在 SkillHub 搜索') : t('技能市场'),
              compact: true, actionId: 'hub-search-local', onAction: () => this.browse() })
          } else {
            emptyState({ appearance: this.appearance,
              icon: this.filter === 'updates' ? $r('sys.symbol.arrow_clockwise') : $r('sys.symbol.magnifyingglass'),
              title: this.emptyTitle(), compact: true, actionLabel: t('清除筛选'), onAction: () => { this.search = ''; this.filter = 'all'; } })
          }
        }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center)
      } else {
        List({ space: 10, scroller: this.localScroller }) {
          ForEach(this.selectedSkills(), (skill: SkillData) => {
            ListItem() { this.skillCard(skill) }
          }, (skill: SkillData) => JSON.stringify([skill.name, skill.description, skill.source, skill.enabled,
            skill.manualOnly, skill.files.length, !!builtinSkillInfo(skill), this.newer(skill)]))
          if (this.search.trim()) {
            ListItem() {
              Button(t('在 SkillHub 搜索')).id('hub-search-local').attributeModifier(Btn.textSmall)
                .width('100%').height(44).onClick(() => this.browse())
            }
          }
          if (this.app.error.length > 0) {
            ListItem() { noticeBanner({ appearance: this.appearance, text: this.app.error }) }
          }
        }.lanes(this.wide ? 2 : 1, Space.md).layoutWeight(1).width('100%')
          .padding({ left: Space.page, right: Space.page }).scrollBar(BarState.Off)
          .onScrollStart(() => this.getUIContext().getFocusController().clearFocus())
          .contentEndOffset(Space.lg).edgeEffect(EdgeEffect.Spring)
      }
    }.width('100%').layoutWeight(1).visibility(this.tab === 0 ? Visibility.Visible : Visibility.None)
  }

  build() {
    Column() {
      Row() {
        Segmented({ options: [t('我的技能'), t('技能市场')], selected: this.tab, controlHeight: 40,
          optionIds: ['skills-local', 'skills-market'],
          onSelect: (index: number) => { this.getUIContext().getFocusController().clearFocus(); this.tab = index; } })
      }.width('100%').constraintSize({ maxWidth: 520 })
        .padding({ left: Space.page, right: Space.page, top: Space.xs, bottom: Space.xs })
      this.localSkills()
      if (this.canBrowse() && (this.tab === 1 || this.market.page > 0)) {
        SkillMarket({ app: this.app, market: this.market, active: this.tab === 1, onOpen: this.onOpen, wide: this.wide })
          .layoutWeight(1).visibility(this.tab === 1 ? Visibility.Visible : Visibility.None)
      } else if (this.tab === 1) {
        Column() {
          emptyState({ appearance: this.appearance, icon: $r('sys.symbol.cloud'), title: t('技能市场需要联网'),
            caption: t('仅在本次管理技能时连接 SkillHub，助手的网页读取与搜索仍保持关闭。'),
            actionLabel: t('仅本次访问 SkillHub'), actionId: 'hub-enable-once', onAction: () => { this.marketOnly = true; } })
        }.layoutWeight(1).width('100%').justifyContent(FlexAlign.Center)
      }
    }.width('100%').height('100%').constraintSize({ maxWidth: AdaptiveUi.skillWidth })
      .onAreaChange((_old, area) => { this.wide = Number(area.width) >= 720; })
      .bindSheet($$this.showing, this.sheet(), { title: { title: t('技能详情') }, radius: Radius.sheet,
        backgroundColor: $r('app.color.page_background'), height: SheetSize.FIT_CONTENT,
        preferType: this.wide ? SheetType.CENTER : SheetType.BOTTOM, dragBar: !this.wide,
        onDisappear: () => {
          const action = this.pending;
          this.pending = undefined;
          this.inspectedName = '';
          if (this.alive) { action?.(); }
        } })
  }
}
