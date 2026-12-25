import { AppearanceStyle } from '../common/AppearanceStyle';
import { IS_PC } from '../common/DeviceForm';
import { AdaptiveUi } from '../model/AdaptiveUi';
import { settingsIcon } from '../common/SettingsIcons';
import { Motion, Radius, Space } from '../common/Theme';
import { IconButton } from '../common/Widgets';
import { t } from '../model/I18n';

// A destination owns its pose so a nested editor can slide in while its parent recedes.
// Navigation retains the outgoing page and runs the same transition for system and toolbar Back.
@Component
export struct SettingsDestination {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop label: string = '';
  @Prop iconId: string = '';
  headerWidth: number = AdaptiveUi.formWidth;
  root: boolean = false;
  editing: boolean = false;
  @BuilderParam content: () => void;
  onBack: () => boolean = () => false;
  onShown: () => void = () => {};
  onHidden: () => void = () => {};
  onWillShow: () => void = () => {};
  onWillHide: () => void = () => {};
  onLeave: () => void = () => {};
  private paths?: NavPathStack;
  @State private depth: number = 0;
  @State private slide: number = 0;
  @State private fade: number = 0;

  private motion(operation: NavigationOperation, enter: boolean): NavDestinationTransition[] | undefined {
    // Replacing a preset list with its editor moves forward just like pushing a child.
    const front = (operation !== NavigationOperation.POP) === enter;
    // Keep the system transition at the chat boundary and for non-settings entry points.
    if ((this.root && front) || !this.paths?.getAllPathName().includes('settings') ||
      this.appearance.effectStrength <= 0) { return undefined; }
    if (IS_PC || this.appearance.effectStrength <= 0.35) {
      // The rear layer stays opaque so chat cannot show through a pair of cross-fading pages.
      this.fade = front && enter ? 1 : 0;
      return [{ duration: Motion.desktop, curve: Curve.EaseOut, event: () => { this.fade = front && !enter ? 1 : 0; } }];
    }
    if (front) {
      this.slide = enter ? 1 : 0;
      return [{ duration: enter ? 325 : 280, delay: enter ? 55 : 0, curve: Curve.FastOutSlowIn,
        event: () => { this.slide = enter ? 0 : 1; } }];
    }
    this.depth = enter ? 1 : 0;
    return [{ duration: Motion.medium, delay: enter ? 90 : 0, curve: Curve.EaseOut,
      event: () => { this.depth = enter ? 0 : 1; } }];
  }

  private back(): void {
    if (!this.onBack()) { this.paths?.pop(); }
  }

  @Builder
  heading() {
    Row({ space: Space.sm }) {
      IconButton({ chevron: 'left', label: t('返回'), compId: 'settings-detail-back', diameter: IS_PC ? 36 : 44,
        onTap: () => this.back() })
      Text(this.label).fontFamily(this.appearance.fontFamily).fontSize(IS_PC ? 21 : 24).fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary')).layoutWeight(1).maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis }).accessibilityGroup(true)
      if (this.iconId) {
        Stack() { settingsIcon(this.iconId, 24) }.width(44).height(44).accessibilityLevel('no-hide-descendants')
      }
    }.width('100%').constraintSize({ maxWidth: this.headerWidth, minHeight: IS_PC ? 60 : 56 })
      .padding({ left: Space.page, right: Space.page })
  }

  build() {
    NavDestination() {
      Stack() {
        Column() {
          if (this.label) { this.heading() }
          Column() { this.content() }.width('100%').layoutWeight(1)
        }.width('100%').height('100%').backgroundColor($r('app.color.page_background'))
        Column().width('100%').height('100%').backgroundColor(Color.Black).opacity(0.13 * this.depth)
          .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
      }.width('100%').height('100%').borderRadius(Radius.xl * this.depth).clip(true)
        .scale({ x: 1 - 0.07 * this.depth, y: 1 - 0.07 * this.depth })
        .translate({ x: -5 * this.depth, y: 12 * this.depth })
    }.hideTitleBar(true)
      .backgroundColor(this.depth > 0 ? $r('app.color.settings_backdrop') : $r('app.color.page_background'))
      .borderRadius(Radius.xl * this.slide).clip(true)
      .shadow({ radius: 24 * this.slide, offsetX: -4 * this.slide, color: '#300A1018' })
      .translate({ x: (this.slide * 100) + '%' }).opacity(1 - this.fade)
      .systemTransition(IS_PC ? NavigationSystemTransitionType.FADE :
        this.editing ? NavigationSystemTransitionType.SLIDE_BOTTOM : NavigationSystemTransitionType.DEFAULT)
      .customTransition((op: NavigationOperation, enter: boolean) => this.motion(op, enter))
      .onReady((context: NavDestinationContext) => { this.paths = context.pathStack; })
      .onBackPressed(() => this.onBack())
      .onWillShow(() => { this.depth = 0; this.slide = 0; this.fade = 0; this.onWillShow(); })
      .onWillHide(() => this.onWillHide())
      .onShown(() => this.onShown())
      .onHidden(() => this.onHidden())
      .onDisAppear(() => this.onLeave())
  }
}
