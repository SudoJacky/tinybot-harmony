import { ShuffleLoader } from '../common/ShuffleLoader';
import { PageStyles } from '../common/PageStyles';
import { settingsIcon } from '../common/SettingsIcons';
import { AnimatedIcon } from '../common/AnimatedIcon';
import { Diagnostics } from '../model/Diagnostics';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { AppMaterials } from '../common/AppMaterials';
import { HsvPalette } from '../common/HsvPalette';
import { AppearanceOptions, AppearanceMode, AccentName, LightEffect, APPEARANCE_MODES, ACCENT_NAMES,
  FONT_SCALES, LIGHT_EFFECTS, accentPalette, defaultAppearance, copyAppearance } from '../model/Appearance';
import { AppearancePreferences } from '../services/AppearancePreferences';
import { t } from '../model/I18n';
import { Motion, Btn, Font, Radius, Space } from '../common/Theme';
import { noticeBanner, GroupCard, NavRow, rowDivider, settingsHeading, Segmented } from '../common/Widgets';
import { text } from '@kit.ArkGraphics2D';

let readingFonts: string[] | undefined;

export function appearanceChoiceTitle(choice: string): string {
  return choice === 'mode' ? t('明暗模式') : choice === 'font' ? t('界面字体') :
    choice === 'custom' ? t('自定义颜色') : t('光感效果');
}

@Component
export struct AppearancePanel {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @StorageProp('tinybot.appearance.options') private options: AppearanceOptions = defaultAppearance();
  @StorageProp('tinybot.appearance.dark') private dark: boolean = false;
  @Prop choice: string = '';
  onChoice: (choice: string) => void = () => {};
  onDone: () => void = () => {};
  @State private error: string = '';
  @State private fonts: string[] = [''];
  @State private customColor: string = '#216451';
  @State private previewColor: string = '#216451';
  @State private fontLoading: boolean = false;
  @State private saving: boolean = false;
  private mounted: boolean = false;

  aboutToAppear(): void {
    this.mounted = true;
    if (!this.choice || this.choice === 'effect') { AppMaterials.reportSupport(); }
    if (this.choice === 'custom') { this.updateColor(this.options.customColor); }
    if (this.choice === 'font') { this.loadFonts(); }
  }
  aboutToDisappear(): void { this.mounted = false; }

  private loadFonts(): void {
    if (readingFonts) { this.fonts = readingFonts; return; }
    if (this.fontLoading) { return; }
    this.fontLoading = true;
    text.matchFontDescriptors({}).then((descriptors: text.FontDescriptor[]) => {
      // Keep the list useful for general reading, rather than exposing symbol/script-only fonts.
      const reading: string[] = ['harmonyossans', 'harmonyossanssc', 'notosans', 'notoserif',
        'notosanscjksc', 'notoserifcjksc', 'notosansmono', 'roboto'];
      const families: string[] = [''];
      descriptors.forEach((descriptor: text.FontDescriptor) => {
        const family = descriptor.fontFamily || '';
        if (reading.includes(family.replace(/[ _-]/g, '').toLowerCase()) && !families.includes(family)) { families.push(family); }
      });
      if (this.options.fontFamily && !families.includes(this.options.fontFamily)) { families.push(this.options.fontFamily); }
      readingFonts = families;
      if (this.mounted) { this.fonts = families; this.fontLoading = false; }
      if (Diagnostics.acceptsLog('debug')) { Diagnostics.log('debug', 'appearance', 'fonts_loaded', { count: families.length }); };
    }).catch((error: Error) => {
      if (this.mounted) { this.error = t('无法读取设备字体：{0}', [error.message]); this.fontLoading = false; }
      Diagnostics.log('error', 'appearance', 'fonts_failed', undefined, error);
    });
  }

  private modeName(mode: AppearanceMode): string {
    return mode === 'system' ? t('跟随系统') : mode === 'light' ? t('浅色') : t('深色');
  }
  private accentName(name: AccentName): string {
    return name === 'green' ? t('森林绿') : name === 'blue' ? t('湖蓝') : name === 'purple' ? t('鸢尾紫') :
      name === 'amber' ? t('琥珀橙') : name === 'rose' ? t('玫瑰红') : t('自定义颜色');
  }
  private effectName(effect: LightEffect): string {
    return effect === 'auto' ? t('跟随设备') : effect === 'off' ? t('已关闭') : effect === 'gentle' ? t('柔和') :
      effect === 'standard' ? t('标准') : t('通透');
  }
  private effectDescription(effect: LightEffect): string {
    return effect === 'auto' ? t('根据设备能力选择材质效果。') : effect === 'off' ? t('使用纯色控件，关闭光感材质。') :
      effect === 'gentle' ? t('更厚的材质，较弱的高光，不启用交互形变。') :
      effect === 'standard' ? t('薄材质，适中的高光与交互反馈。') : t('更通透的材质，完整的高光与交互反馈。');
  }
  // API 20 always renders plain controls. Show its effective off state while keeping the saved
  // preference for systems that support immersive material.
  private materialAvailable(): boolean { return this.appearance.materialAvailable; }
  private fontName(family: string): string { return family || t('跟随系统'); }
  private scaleNames(): string[] { return [t('小'), t('标准'), t('大'), t('更大')]; }

  private async save(next: AppearanceOptions): Promise<void> {
    if (this.saving) { return; }
    this.saving = true;
    this.error = '';
    try {
      await AppearancePreferences.select(next);
      if (this.mounted && this.choice) { this.onDone(); }
    } catch (error) {
      if (this.mounted) { this.error = t('无法保存外观设置：{0}', [(error as Error).message]); }
    } finally { this.saving = false; }
  }
  private selectMode(mode: AppearanceMode): void { const next = copyAppearance(this.options); next.mode = mode; this.save(next); }
  private selectAccent(accent: AccentName): void { const next = copyAppearance(this.options); next.accent = accent; this.save(next); }
  private selectEffect(lightEffect: LightEffect): void { const next = copyAppearance(this.options); next.lightEffect = lightEffect; this.save(next); }
  private selectFont(fontFamily: string): void { const next = copyAppearance(this.options); next.fontFamily = fontFamily; this.save(next); }
  private selectScale(index: number): void { const next = copyAppearance(this.options); next.fontScale = FONT_SCALES[index]; this.save(next); }
  private applyColor(): void {
    const next = copyAppearance(this.options); next.accent = 'custom'; next.customColor = this.customColor; this.save(next);
  }
  private open(choice: string): void {
    this.onChoice(choice);
  }
  private validColor(): boolean { return /^#[0-9A-Fa-f]{6}$/.test(this.customColor); }
  private updateColor(value: string): void {
    this.customColor = value.toUpperCase();
    if (this.validColor()) { this.previewColor = this.customColor; }
  }

  @Builder
  colorEditor() {
    Column({ space: Space.sm }) {
      Row({ space: 10 }) {
        Text(t('主题色')).fontFamily(this.appearance.fontFamily).fontSize(Font.small)
          .fontColor($r('app.color.text_primary')).layoutWeight(1)
        TextInput({ text: this.customColor, placeholder: '#216451' }).fontFamily(this.appearance.fontFamily)
          .id('appearance-color-hex').width(104).height(40).padding(0).backgroundColor(Color.Transparent)
          .fontColor($r('app.color.text_secondary')).fontSize(Font.small).textAlign(TextAlign.End).maxLength(7)
          .accessibilityText(t('颜色代码')).onChange((value: string) => this.updateColor(value))
        Column().width(20).height(20).borderRadius(10).backgroundColor(this.previewColor)
          .border({ color: $r('app.color.divider'), width: 0.5 }).accessibilityLevel('no')
      }.width('100%').height(42).padding({ left: 12, right: 12 }).borderRadius(14)
        .backgroundColor($r('app.color.surface'))
      HsvPalette({ color: this.customColor, idPrefix: 'appearance-color', onColor: (value: string) => this.updateColor(value) })
      if (!this.validColor()) { noticeBanner({ appearance: this.appearance, text: t('请输入 #RRGGBB 格式的颜色代码。') }) }
      Button(t('应用颜色')).fontFamily(this.appearance.fontFamily).id('appearance-color-apply').attributeModifier(Btn.primary).width('100%')
        .enabled(this.validColor() && !this.saving).onClick(() => this.applyColor())
    }.width('100%').constraintSize({ maxWidth: 270 })
  }

  @Builder
  choices() {
    Column({ space: Space.md }) {
      if (this.choice === 'custom') { this.colorEditor() }
      else { GroupCard() {
        Column() {
          if (this.choice === 'mode') {
            ForEach(APPEARANCE_MODES, (mode: AppearanceMode, index: number) => {
              if (index > 0) { rowDivider(Space.lg, Space.lg) }
              NavRow({ title: this.modeName(mode), active: this.options.mode === mode, trailing: 'select',
                disabled: this.saving, compId: 'appearance-mode-' + mode, onTap: () => this.selectMode(mode) })
            }, (mode: AppearanceMode) => mode)
          } else if (this.choice === 'font') {
            if (this.fontLoading) {
              Row({ space: Space.sm }) {
                ShuffleLoader({ diameter: 18, label: t('正在读取字体…') })
                Text(t('正在读取字体…')).fontFamily(this.appearance.fontFamily).fontSize(Font.small).fontColor($r('app.color.text_secondary'))
              }.width('100%').padding(Space.lg).transition(Motion.loadingExit)
            }
            ForEach(this.fonts, (family: string, index: number) => {
              if (index > 0) { rowDivider(Space.lg, Space.lg) }
              NavRow({ title: this.fontName(family), active: this.options.fontFamily === family, trailing: 'select',
                titleFont: family, disabled: this.saving, compId: 'appearance-font-' + index, onTap: () => this.selectFont(family) })
                .transition(Motion.contentEnter)
            }, (family: string) => family)
          } else {
            if (!this.materialAvailable()) {
              noticeBanner({ appearance: this.appearance, text: t('当前系统不提供沉浸光感材质，界面使用普通配色。'), danger: false,
                compId: 'appearance-effect-unavailable' })
            }
            ForEach(LIGHT_EFFECTS, (effect: LightEffect, index: number) => {
              if (index > 0) { rowDivider(Space.lg, Space.lg) }
              NavRow({ title: this.effectName(effect), subtitle: this.effectDescription(effect),
                active: this.materialAvailable() ? this.options.lightEffect === effect : effect === 'off',
                trailing: 'select', disabled: this.saving || !this.materialAvailable(), compId: 'appearance-effect-' + effect,
                onTap: () => this.selectEffect(effect) })
            }, (effect: LightEffect) => effect)
          }
        }
      } }
      if (this.error) { noticeBanner({ appearance: this.appearance, text: this.error, compId: 'appearance-sheet-error' }) }
    }.width('100%').attributeModifier(PageStyles.choices).padding({ left: Space.page, right: Space.page, top: Space.sm, bottom: Space.xl })
  }

  @Builder
  modePreview(mode: AppearanceMode) {
    Button({ type: ButtonType.Normal }) {
      Column({ space: Space.sm }) {
        Column({ space: 7 }) {
          Row() {
            Column().width('25%').height(3).borderRadius(2).backgroundColor('#8B96A2')
            Column().width(4).height(4).borderRadius(2).backgroundColor('#8B96A2')
          }.width('100%').justifyContent(FlexAlign.SpaceBetween).margin({ bottom: 4 })
          Row() {
            Column().width('62%').height(11).borderRadius(6).backgroundColor('#708490A0')
          }.width('100%')
          Row() {
            Column().width('56%').height(11).borderRadius(6).backgroundColor(this.appearance.accent)
          }.width('100%').justifyContent(FlexAlign.End)
          Row() {
            Column().width(7).height(7).borderRadius(4).backgroundColor(this.appearance.accent).margin({ right: 3 })
          }.width('100%').height(13).borderRadius(7).margin({ top: 3 })
            .backgroundColor(mode === 'light' ? Color.White : '#60FFFFFF').justifyContent(FlexAlign.End)
        }.width('100%').padding(10).borderRadius(Radius.md)
          .linearGradient({ direction: GradientDirection.Right,
            colors: [[mode === 'dark' ? '#282D33' : '#EFF2F5', 0.5], [mode === 'light' ? '#EFF2F5' : '#282D33', 0.5]] })
          .border({ width: 2, color: this.options.mode === mode ? this.appearance.accent : Color.Transparent })
        Text(this.modeName(mode)).fontFamily(this.appearance.fontFamily).fontSize(13)
          .fontWeight(this.options.mode === mode ? FontWeight.Bold : FontWeight.Regular)
          .fontColor(this.options.mode === mode ? this.appearance.accent : $r('app.color.text_secondary'))
          .maxLines(2).textAlign(TextAlign.Center)
      }.width('100%')
    }.layoutWeight(1).padding(0).borderRadius(Radius.md).backgroundColor(Color.Transparent)
      .id('appearance-mode-' + mode).enabled(!this.saving).accessibilityText(this.modeName(mode))
      .accessibilitySelected(this.options.mode === mode).clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
      .onClick(() => { if (this.options.mode !== mode) { this.selectMode(mode); } })
  }

  @Builder
  accents() {
    Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
      ForEach(ACCENT_NAMES, (name: AccentName) => {
        Button({ type: ButtonType.Circle }) {
          Stack() {
            if (name === 'custom' && this.options.accent !== name) {
              settingsIcon('open-appearance', 25)
            } else {
              Column().width(30).height(30).borderRadius(15).backgroundColor(accentPalette(name, this.dark, this.options.customColor).accent)
              if (this.options.accent === name) {
                SymbolGlyph($r('sys.symbol.checkmark')).fontSize(16)
                  .fontColor([accentPalette(name, this.dark, this.options.customColor).onAccent])
                Column().width(38).height(38).borderRadius(19).border({ color: this.appearance.accent, width: 1.5 })
              }
            }
          }.width(40).height(40)
        }.id(name === 'custom' ? 'appearance-custom-color' : 'appearance-accent-' + name)
          .width(44).height(44).padding(0).backgroundColor(Color.Transparent).accessibilityText(this.accentName(name))
          .accessibilitySelected(this.options.accent === name).enabled(!this.saving)
          .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
          .onClick(() => {
            if (name === 'custom') { this.open('custom'); }
            else if (this.options.accent !== name) { this.selectAccent(name); }
          })
      }, (name: AccentName) => name)
    }.width('100%').padding({ left: 10, right: 10, bottom: Space.sm })
  }

  @Builder
  appearancePage() {
    Scroll() {
      Column({ space: Space.md }) {
        GroupCard({ title: t('明暗模式') }) {
          Row({ space: Space.md }) {
            ForEach(APPEARANCE_MODES, (mode: AppearanceMode) => {
              this.modePreview(mode)
            }, (mode: AppearanceMode) => mode)
          }.id('appearance-mode').width('100%').alignItems(VerticalAlign.Top)
            .padding({ top: Space.sm, left: Space.lg, right: Space.lg, bottom: Space.sm })
          settingsHeading({ appearance: this.appearance, title: t('主题色') })
          this.accents()
          settingsHeading({ appearance: this.appearance, title: t('显示') })
          NavRow({ title: t('界面字体'), glyph: 'display-font', value: this.fontName(this.options.fontFamily),
            compId: 'appearance-font', onTap: () => this.open('font') })
          rowDivider(50, Space.lg)
          Column({ space: Space.md }) {
            Row({ space: Space.md }) {
              settingsIcon('open-system-prompt')
              Text(t('字号')).fontFamily(this.appearance.fontFamily).fontSize(Font.body).fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.text_primary')).layoutWeight(1)
            }.width('100%')
            Segmented({ options: this.scaleNames(), selected: FONT_SCALES.indexOf(this.options.fontScale),
              optionIds: ['appearance-size-small', 'appearance-size-standard', 'appearance-size-large', 'appearance-size-larger'],
              onSelect: (index: number) => this.selectScale(index) }).enabled(!this.saving)
          }.width('100%').padding({ left: Space.lg, right: Space.lg, top: Space.md, bottom: Space.lg })
          rowDivider(50, Space.lg)
          NavRow({ title: t('光感效果'), glyph: 'light-effect',
            value: this.effectName(this.materialAvailable() ? this.options.lightEffect : 'off'),
            subtitle: this.materialAvailable() ? '' : t('使用纯色控件，关闭光感材质。'),
            compId: 'appearance-effect', onTap: () => this.open('effect') })
        }
        if (this.error) { noticeBanner({ appearance: this.appearance, text: this.error, compId: 'appearance-error' }) }
        this.preview()
        Button(t('恢复默认外观')).fontFamily(this.appearance.fontFamily).id('appearance-reset').attributeModifier(Btn.text)
          .enabled(!this.saving).onClick(() => this.save(defaultAppearance()))
      }.width('100%').padding({ left: Space.page, right: Space.page, top: Space.sm, bottom: Space.xl }).attributeModifier(PageStyles.form)
    }.width('100%').height('100%').scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring).align(Alignment.Top)
  }

  @Builder
  preview() {
    Column({ space: Space.lg }) {
      Row({ space: Space.sm }) {
        Stack() { AnimatedIcon({ iconName: 'history', tint: $r('app.color.text_secondary'), iconSize: 18 }) }
          .width(28).height(32).accessibilityLevel('no-hide-descendants')
        Text(t('今天的计划')).fontFamily(this.appearance.fontFamily).fontSize(Font.body)
          .fontWeight(FontWeight.Medium).fontColor($r('app.color.text_primary')).layoutWeight(1)
          .textAlign(TextAlign.Center).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        SymbolGlyph($r('sys.symbol.ellipsis_circle')).fontSize(18).fontColor([$r('app.color.text_secondary')])
          .width(28).height(32).accessibilityLevel('no')
        Stack() { AnimatedIcon({ iconName: 'newChat', tint: this.appearance.accent, iconSize: 18 }) }
          .width(28).height(32).accessibilityLevel('no-hide-descendants')
      }.width('100%')
      Row() {
        Text(t('帮我安排今天的工作')).fontFamily(this.appearance.fontFamily).fontSize(Font.body).lineHeight(24)
          .fontColor($r('app.color.text_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          .padding({ left: 14, right: 14, top: 10, bottom: 10 }).constraintSize({ maxWidth: '90%' })
          .borderRadius({ topLeft: 20, topRight: 20, bottomLeft: 20, bottomRight: 6 })
          .backgroundColor(this.appearance.userBubble)
      }.width('100%').justifyContent(FlexAlign.End)
      Column({ space: Space.sm }) {
        Row({ space: Space.sm }) {
          Image($r('app.media.tinybot')).width(22).height(22).accessibilityLevel('no')
          Text('Tinybot').fontFamily(this.appearance.fontFamily).fontSize(13).fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
        }.width('100%')
        Text(t('先完成最重要的任务，再留出时间休息。')).fontFamily(this.appearance.fontFamily)
          .fontSize(Font.body).lineHeight(24).fontColor($r('app.color.text_primary')).width('100%')
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
      }.width('100%').alignItems(HorizontalAlign.Start)
    }.padding(Space.lg).width('100%').backgroundColor($r('app.color.surface')).borderRadius(Radius.lg)
    .hitTestBehavior(HitTestMode.None)
  }

  build() {
    if (this.choice) {
      Scroll() { this.choices() }.width('100%').height('100%').align(Alignment.Top)
        .scrollBar(BarState.Auto).edgeEffect(EdgeEffect.Spring)
    } else { this.appearancePage() }
  }
}
