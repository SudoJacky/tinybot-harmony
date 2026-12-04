import { AppearanceStyle } from '../common/AppearanceStyle';
import { ModelMedia, modelMediaDescription } from '../model/ModelMetadata';

@Component
export struct ModelMediaGlyphs {
  @StorageProp('tinybot.appearance.style') private appearance: AppearanceStyle = new AppearanceStyle();
  @Prop media: ModelMedia | undefined = undefined;
  @Prop framed: boolean = false;

  @Builder
  framedSide(text: boolean, image: boolean) {
    Row({ space: 4 }) {
      if (text) {
        Text('T').fontSize(15).fontWeight(FontWeight.Medium).fontFamily(this.appearance.fontFamily)
          .fontColor($r('app.color.model_text_ink')).width(23).height(23).textAlign(TextAlign.Center)
          .backgroundColor($r('app.color.model_text_fill')).borderRadius(6)
          .border({ width: 0.5, color: $r('app.color.model_text_rim') })
      }
      if (image) {
        Stack() {
          SymbolGlyph($r('sys.symbol.picture')).fontSize(14).fontColor([$r('app.color.model_image_ink')])
        }.width(23).height(23).backgroundColor($r('app.color.model_image_fill')).borderRadius(6)
          .border({ width: 0.5, color: $r('app.color.model_image_rim') })
      }
      if (!text && !image) {
        Text('?').fontSize(13).width(23).height(23).textAlign(TextAlign.Center)
          .fontColor($r('app.color.text_secondary')).backgroundColor($r('app.color.surface_variant')).borderRadius(6)
      }
    }.accessibilityLevel('no-hide-descendants')
  }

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
      Row({ space: this.framed ? 8 : 4 }) {
        if (this.framed) {
          this.framedSide(this.media?.textInput === true, this.media?.imageInput === true)
          SymbolGlyph($r('sys.symbol.arrow_right')).fontSize(17).fontWeight(FontWeight.Lighter)
            .scale({ x: 1.15, y: 0.85 }).width(20).fontColor([$r('app.color.text_tertiary')]).accessibilityLevel('no')
          this.framedSide(this.media?.textOutput === true, this.media?.imageOutput === true)
        } else {
          this.side(this.media?.imageInput === true, this.media?.textInput === true)
          Text('→').fontFamily(this.appearance.fontFamily).fontSize(12)
            .fontColor($r('app.color.text_tertiary')).accessibilityLevel('no')
          this.side(this.media?.imageOutput === true, this.media?.textOutput === true)
        }
      }.flexShrink(0).accessibilityGroup(true).accessibilityText(modelMediaDescription(this.media))
    }
  }
}
