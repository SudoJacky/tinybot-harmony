import { AppearanceStyle } from './AppearanceStyle';
import { gradientColor } from './Theme';

export function filePreviewIcon(path: string): Resource {
  if (/\.(png|jpe?g|webp|gif|bmp)$/i.test(path)) { return $r('sys.symbol.picture'); }
  if (/\.(xlsx|csv|tsv)$/i.test(path)) { return $r('sys.symbol.grid'); }
  if (/\.pptx$/i.test(path)) { return $r('sys.symbol.display'); }
  if (/\.pdf$/i.test(path)) { return $r('sys.symbol.pdf_doc'); }
  if (/\.(txt|md|markdown|log)$/i.test(path)) { return $r('sys.symbol.doc_plaintext'); }
  return $r('sys.symbol.doc_text');
}

// The same paper mark identifies a file in a reply and in the workspace.
function fileLabel(path: string): string {
  if (/\.markdown$/i.test(path)) { return 'MD'; }
  const suffix = /\.([a-z\d]{1,4})$/i.exec(path);
  return suffix ? suffix[1].toUpperCase() : '';
}

function fileInk(path: string): ResourceColor {
  switch (fileLabel(path)) {
    case 'CSV': case 'TSV': case 'XLSX': case 'XLS': return $r('app.color.avatar_1_fg');
    case 'DOCX': case 'DOC': case 'MD': case 'RTF': return $r('app.color.avatar_2_fg');
    case 'PPT': case 'PPTX': case 'ZIP': case 'TAR': return $r('app.color.avatar_3_fg');
    case 'JS': case 'TS': case 'ETS': case 'PY': case 'CSS': case 'HTML': case 'JSON': case 'XML':
      return $r('app.color.avatar_4_fg');
    case 'PDF': return $r('app.color.avatar_5_fg');
    default: return $r('app.color.text_secondary');
  }
}

interface FileGlyphOptions {
  appearance: AppearanceStyle;
  path: string;
  folder?: boolean;
  cloud?: boolean;
}

@Builder
export function fileGlyph($$: FileGlyphOptions) {
  Stack() {
    if ($$.folder) {
      Shape() {
        Path().commands('M2 12 Q2 7 7 7 H14 Q16 7 18 9 L20 11 H33 Q38 11 38 16 V30 Q38 35 33 35 H7 Q2 35 2 30 Z')
          .fill($$.appearance.accent).stroke(Color.Transparent)
        Path().commands('M6 15 Q6 13 9 13 H31 Q34 13 34 16 V25 H6 Z').fill($r('app.color.surface')).stroke(Color.Transparent)
        Path().commands('M2 21 Q2 16 7 16 H33 Q38 16 38 21 V30 Q38 35 33 35 H7 Q2 35 2 30 Z')
          .fill($$.appearance.accentContainer).stroke($$.appearance.accentOutline).strokeWidth('0.8px')
      }.viewPort({ x: 0, y: 0, width: '40px', height: '40px' }).width(40).height(40)
      if ($$.cloud) {
        SymbolGlyph($r('sys.symbol.cloud')).fontSize(15).fontColor([$$.appearance.accent]).translate({ y: 5 })
      }
    } else {
      Shape() {
        Path().commands('M5 7 Q5 2 10 2 H25 L35 12 V33 Q35 38 30 38 H10 Q5 38 5 33 Z')
          .fill(gradientColor(fileInk($$.path), 0.10)).stroke(gradientColor(fileInk($$.path), 0.24)).strokeWidth('0.8px')
        Path().commands('M25 2 V9 Q25 12 28 12 H35 Z').fill(gradientColor(fileInk($$.path), 0.27)).stroke(Color.Transparent)
        Path().commands('M10 13 H19 M10 17 H24').stroke(gradientColor(fileInk($$.path), 0.48)).strokeWidth('1.4px')
          .strokeLineCap(LineCapStyle.Round).fill(Color.Transparent)
      }.viewPort({ x: 0, y: 0, width: '40px', height: '40px' }).width(40).height(40)
      if (fileLabel($$.path)) {
        Text(fileLabel($$.path)).fontSize(fileLabel($$.path).length > 3 ? 8 : 10).fontWeight(FontWeight.Bold)
          .maxFontScale(1).fontColor(fileInk($$.path)).translate({ y: 7 })
      } else {
        SymbolGlyph(filePreviewIcon($$.path)).fontSize(12).fontColor([fileInk($$.path)]).translate({ y: 7 })
      }
    }
  }.width(40).height(40).flexShrink(0).accessibilityLevel('no-hide-descendants').hitTestBehavior(HitTestMode.None)
}
