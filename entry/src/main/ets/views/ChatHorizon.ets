import { AppearanceStyle } from '../common/AppearanceStyle';
import { Motion } from '../common/Theme';

// Keep the landscape steady. Only the glider moves, once per welcome screen.
@Component
export struct ChatHorizon {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @State private landed: boolean = false;

  build() {
    Stack() {
      Image($r('app.media.chat_horizon')).objectFit(ImageFit.Contain).width('100%').height('100%')
      Image($r('app.media.chat_glider')).objectFit(ImageFit.Contain).width('100%').height('100%')
        .rotate({ angle: this.landed ? 0 : -12 * this.appearance.effectStrength })
        .translate({ x: this.landed ? 0 : -36 * this.appearance.effectStrength,
          y: this.landed ? 0 : 15 * this.appearance.effectStrength })
        .opacity(this.landed || this.appearance.effectStrength === 0 ? 1 : 0)
        .animation({ duration: this.appearance.effectStrength > 0 ? 560 : 0, curve: Motion.enter })
    }.width('100%').height('100%').accessibilityLevel('no-hide-descendants').hitTestBehavior(HitTestMode.None)
    .onAppear(() => { this.landed = true; })
  }
}
