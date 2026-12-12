import { Chevron } from '../common/Chevron';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { systemMaterialAttribute } from '../common/MaterialAttributes';
import { ProviderGlyph } from '../common/ProviderBrand';
import { t } from '../model/I18n';
import { reasoningEffortName } from '../model/ReasoningEffort';
import { IconButton } from '../common/Widgets';
import { Motion, Radius, Styles } from '../common/Theme';

@Component
export struct ReasoningEffortPicker {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop @Watch('syncValue') value: string = 'default';
  @Prop @Watch('syncEfforts') efforts: string[] = ['default'];
  @Prop @Watch('resetPreview') selectionKey: string = '';
  @Prop modelName: string = '';
  @Prop providerPreset: string = '';
  @Prop disabled: boolean = false;
  @Prop desktop: boolean = false;
  @Prop busy: boolean = false;
  onChooseModel: () => void = () => {};
  onSelect: (value: string) => Promise<boolean> = async () => false;
  onPreview: (value: string | undefined) => void = () => {};
  @State private previewIndex: number = 0;
  @State private saving: boolean = false;
  private dragging: boolean = false;
  private focusedOnce: boolean = false;
  private effortSignature: string = '';

  aboutToAppear(): void { this.effortSignature = this.efforts.join('|'); this.resetPreview(); }
  aboutToDisappear(): void { this.dragging = false; this.onPreview(undefined); }
  private resetPreview(): void {
    this.dragging = false;
    this.previewIndex = Math.max(0, this.efforts.indexOf(this.value));
    this.onPreview(undefined);
  }
  private syncValue(): void {
    if (!this.dragging && !this.saving) this.resetPreview();
  }
  private syncEfforts(): void {
    const signature = this.efforts.join('|');
    // Parent renders allocate an equivalent array, including when saving starts.
    if (signature === this.effortSignature) return;
    this.effortSignature = signature;
    this.resetPreview();
  }
  private preview(index: number): void {
    this.previewIndex = Math.max(0, Math.min(this.efforts.length - 1, Math.round(index)));
    this.onPreview(this.efforts[this.previewIndex]);
  }
  private async select(index: number): Promise<void> {
    if (this.disabled || this.busy || this.saving) return;
    this.preview(index);
    this.dragging = false;
    const value = this.efforts[this.previewIndex];
    if (value === this.value) { this.onPreview(undefined); return; }
    const key = this.selectionKey;
    this.saving = true;
    let saved = false;
    try { saved = await this.onSelect(value); }
    finally {
      this.saving = false;
      // Keep the committed stop: @Prop delivery can lag behind the save promise.
      if (!saved && key === this.selectionKey) this.resetPreview();
    }
  }

  // Put every stop under the pointer. Splitting into balanced rows leaves room for "minimal" in small windows.
  private firstRowSize(): number {
    return this.efforts.length <= 4 ? this.efforts.length : Math.ceil(this.efforts.length / 2);
  }

  @Builder
  effortRow(stops: string[]) {
    Row({ space: 3 }) {
      ForEach(stops, (effort: string) => {
        Button(reasoningEffortName(effort)).id('effort-' + effort)
          .fontFamily(this.appearance.fontFamily).fontSize(13).layoutWeight(1).height(32).padding({ left: 2, right: 2 })
          .attributeModifier(Styles.ghost).borderRadius(8)
          .fontColor(this.efforts[this.previewIndex] === effort ? this.appearance.accent : $r('app.color.text_secondary'))
          .fontWeight(this.efforts[this.previewIndex] === effort ? FontWeight.Medium : FontWeight.Normal)
          .backgroundColor(this.efforts[this.previewIndex] === effort ? $r('app.color.surface') : Color.Transparent)
          .animation(this.appearance.effectStrength > 0 ? { duration: Motion.desktop, curve: Motion.standard } : null)
          .clickEffect(this.appearance.effectStrength > 0 ? Motion.press : null)
          .accessibilitySelected(this.efforts[this.previewIndex] === effort)
          .accessibilityText(t('推理强度') + '：' + reasoningEffortName(effort))
          // Busy can outlive the save promise by one frame. Block re-entry in select() without blurring the focused stop.
          .enabled(!this.disabled).onClick(() => this.select(this.efforts.indexOf(effort)))
      }, (effort: string) => effort)
    }.width('100%')
  }

  @Builder
  desktopPicker() {
    Column({ space: 6 }) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: 10 }) {
          ProviderGlyph({ preset: this.providerPreset, iconSize: 22 }).flexShrink(0)
          Column({ space: 2 }) {
            Text(this.modelName).fontFamily(this.appearance.fontFamily).fontSize(15).fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            if (this.efforts.length > 1) {
              Text(t('推理强度') + ' · ' + reasoningEffortName(this.efforts[this.previewIndex]))
                .fontFamily(this.appearance.fontFamily).fontSize(12).fontColor($r('app.color.text_secondary'))
            }
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          Chevron({ pointing: 'right', tint: $r('app.color.text_secondary') })
        }.width('100%')
      }.id('reasoning-choose-model').width('100%').constraintSize({ minHeight: 42 })
        .padding({ left: 10, right: 10, top: 6, bottom: 6 }).attributeModifier(Styles.ghost)
        .defaultFocus(true).enabled(!this.disabled && !this.busy && !this.saving)
        .onVisibleAreaChange([0], (visible: boolean) => {
          if (visible && !this.disabled && !this.busy && !this.focusedOnce) {
            this.focusedOnce = true;
            this.getUIContext().getFocusController().requestFocus('reasoning-choose-model');
          }
        })
        .accessibilityText(t('选择模型') + '：' + this.modelName).bindTips(t('选择模型'), { appearingTime: 550 })
        .onClick(this.onChooseModel)
      if (this.efforts.length > 1) {
        Column({ space: 3 }) {
          this.effortRow(this.efforts.slice(0, this.firstRowSize()))
          if (this.efforts.length > this.firstRowSize()) {
            this.effortRow(this.efforts.slice(this.firstRowSize()))
          }
        }.width('100%').padding(3).backgroundColor($r('app.color.surface_variant')).borderRadius(Radius.sm)
      }
    }.width('100%').padding(10)
  }

  @Builder
  touchPicker() {
    Column({ space: 4 }) {
      Row({ space: 8 }) {
        Button({ type: ButtonType.Normal }) {
          Row({ space: 8 }) {
            Column({ space: 2 }) {
              Text(reasoningEffortName(this.efforts[this.previewIndex])).fontFamily(this.appearance.fontFamily)
                .fontSize(16).fontWeight(FontWeight.Medium).fontColor($r('sys.color.font_primary'))
              Row({ space: 4 }) {
                ProviderGlyph({ preset: this.providerPreset, iconSize: 14 }).flexShrink(0)
                Text('·').fontSize(12).fontColor($r('sys.color.font_secondary')).flexShrink(0).accessibilityLevel('no')
                Text(this.modelName).fontFamily(this.appearance.fontFamily).fontSize(12).fontColor($r('sys.color.font_secondary'))
                  .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
              }.width('100%')
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            Chevron({ pointing: 'right', tint: $r('sys.color.font_secondary') })
          }.width('100%')
        }.id('reasoning-choose-model').layoutWeight(1).constraintSize({ minHeight: 54 })
          .padding({ left: 12, right: 12, top: 6, bottom: 6 }).borderRadius(12)
          .backgroundColor(Color.Transparent)
          .focusOnTouch(false).enabled(!this.disabled && !this.busy && !this.saving)
          .accessibilityText(t('选择模型') + '：' + this.modelName + ' · ' + reasoningEffortName(this.efforts[this.previewIndex]))
          .onClick(this.onChooseModel)
        if (this.efforts.length > 1) {
          IconButton({ icon: $r('sys.symbol.arrow_counterclockwise'), label: t('恢复 Auto 推理强度'),
            compId: 'reset-reasoning-effort', diameter: 32, iconSize: 17,
            tint: $r('sys.color.icon_primary'),
            disabled: this.disabled || this.busy || this.saving || this.value === 'default',
            onTap: () => { this.select(0); } })
        }
      }.width('100%')
      if (this.efforts.length > 1) {
        // Keep the native track/thumb proportions: material adds its own pressed-state enlargement.
        Slider({ value: this.previewIndex, min: 0, max: this.efforts.length - 1, step: 1, style: SliderStyle.InSet })
          .id('reasoning-effort-slider').width('100%').height(44)
          .blockColor($r('app.color.surface'))
          .selectedColor(this.appearance.accent).trackColor($r('app.color.surface_variant'))
          .showSteps(true).stepSize(4).stepColor($r('app.color.text_tertiary'))
          .enabled(!this.disabled && !this.busy && !this.saving).focusOnTouch(false)
          .accessibilityText(t('推理强度') + '：' + reasoningEffortName(this.efforts[this.previewIndex]))
          .attributeModifier(systemMaterialAttribute<SliderAttribute>(this.appearance.control))
          .onChange((value: number, mode: SliderChangeMode) => {
            if (this.disabled || this.busy || this.saving) return;
            this.dragging = mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving;
            this.preview(value);
            // Dragging only previews; persist the selected stop once the gesture commits.
            if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) this.select(this.previewIndex);
          })
      }
    }.width('100%').padding(12)
  }

  build() {
    if (this.desktop) { this.desktopPicker() }
    else { this.touchPicker() }
  }
}
