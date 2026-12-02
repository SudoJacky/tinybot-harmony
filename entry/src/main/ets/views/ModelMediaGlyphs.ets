import { AppearanceStyle } from '../common/AppearanceStyle';
import { ModelMedia, modelMediaDescription } from '../model/ModelMetadata';

@Component
export struct ModelMediaGlyphs {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop media: ModelMedia | undefined = undefined;

  @Builder
  side(image: boolean, text: boolean) {
    Row({ space: 3 }) {
      if (image) {
        SymbolGlyph($r('sys.symbol.picture')).fontSize(13).fontColor([$r('app.color.text_secondary')])
          .accessibilityLevel('no')
      }
      if (text) {
        Text('T').fontFamily(this.appearance.fontFamily).fontSize(11).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_secondary')).accessibilityLevel('no')
      }
      if (!image && !text) {
        Text('?').fontFamily(this.appearance.fontFamily).fontSize(11)
          .fontColor($r('app.color.text_tertiary')).accessibilityLevel('no')
      }
    }
  }

  build() {
    if (modelMediaDescription(this.media)) {
      Row({ space: 4 }) {
        this.side(this.media?.imageInput === true, this.media?.textInput === true)
        Text('→').fontFamily(this.appearance.fontFamily).fontSize(12)
          .fontColor($r('app.color.text_tertiary')).accessibilityLevel('no')
        this.side(this.media?.imageOutput === true, this.media?.textOutput === true)
      }.flexShrink(0).accessibilityGroup(true).accessibilityText(modelMediaDescription(this.media))
    }
  }
}
