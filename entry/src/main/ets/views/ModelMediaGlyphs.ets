import { AppearanceStyle } from '../common/AppearanceStyle';
import { ModelMedia, modelMediaDescription } from '../model/ModelMetadata';

interface MediaOptions {
  appearance: AppearanceStyle;
  framed?: boolean;
}

interface MediaSide extends MediaOptions { text: boolean; image: boolean; }
interface ModelMediaOptions extends MediaOptions { media?: ModelMedia; }

@Builder
function mediaSide($$: MediaSide) {
  if ($$.framed) {
    Row({ space: 4 }) {
      if ($$.text) {
        Text('T').fontSize(15).fontWeight(FontWeight.Medium).fontFamily($$.appearance.fontFamily)
          .fontColor($r('app.color.model_text_ink')).width(23).height(23).textAlign(TextAlign.Center)
          .backgroundColor($r('app.color.model_text_fill')).borderRadius(6)
          .border({ width: 0.5, color: $r('app.color.model_text_rim') })
      }
      if ($$.image) {
        Stack() {
          SymbolGlyph($r('sys.symbol.picture')).fontSize(14).fontColor([$r('app.color.model_image_ink')])
        }.width(23).height(23).backgroundColor($r('app.color.model_image_fill')).borderRadius(6)
          .border({ width: 0.5, color: $r('app.color.model_image_rim') })
      }
      if (!$$.text && !$$.image) {
        Text('?').fontSize(13).width(23).height(23).textAlign(TextAlign.Center)
          .fontColor($r('app.color.text_secondary')).backgroundColor($r('app.color.surface_variant')).borderRadius(6)
      }
    }.accessibilityLevel('no-hide-descendants')
  } else {
    Row({ space: 3 }) {
      if ($$.image) {
        SymbolGlyph($r('sys.symbol.picture')).fontSize(13).fontColor([$r('app.color.text_secondary')])
          .accessibilityLevel('no')
      }
      if ($$.text) {
        Text('T').fontFamily($$.appearance.fontFamily).fontSize(11).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_secondary')).accessibilityLevel('no')
      }
      if (!$$.image && !$$.text) {
        Text('?').fontFamily($$.appearance.fontFamily).fontSize(11)
          .fontColor($r('app.color.text_tertiary')).accessibilityLevel('no')
      }
    }
  }
}

@Builder
export function modelMediaGlyphs($$: ModelMediaOptions) {
  if (modelMediaDescription($$.media)) {
    Row({ space: $$.framed ? 8 : 4 }) {
      mediaSide({ appearance: $$.appearance, framed: $$.framed,
        text: $$.media?.textInput === true, image: $$.media?.imageInput === true })
      if ($$.framed) {
        SymbolGlyph($r('sys.symbol.arrow_right')).fontSize(17).fontWeight(FontWeight.Lighter)
          .scale({ x: 1.15, y: 0.85 }).width(20).fontColor([$r('app.color.text_tertiary')]).accessibilityLevel('no')
      } else {
        Text('→').fontFamily($$.appearance.fontFamily).fontSize(12).fontColor($r('app.color.text_tertiary')).accessibilityLevel('no')
      }
      mediaSide({ appearance: $$.appearance, framed: $$.framed,
        text: $$.media?.textOutput === true, image: $$.media?.imageOutput === true })
    }.flexShrink(0).accessibilityGroup(true).accessibilityText(modelMediaDescription($$.media))
  }
}
