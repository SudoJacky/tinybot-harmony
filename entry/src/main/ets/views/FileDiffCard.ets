import { showNotice } from '../common/Toast';
import { UIContext } from '@kit.ArkUI';
import { AppearanceStyle } from '../common/AppearanceStyle';
import { pasteboard } from '@kit.BasicServicesKit';
import { FileDiff, FileDiffRow, fileDiffText } from '../model/FileDiff';
import { t } from '../model/I18n';

// Key positions within a diff, but always read the current rows when a retained cell renders.
function visibleIndices(options: FileDiffOptions): number[] {
  const first = options.compact ? 0 : (options.page ?? 0) * 40;
  const end = Math.min(options.diff.rows.length, first + (options.compact ? 10 : 40));
  const indices: number[] = [];
  for (let i = first; i < end; i++) { indices.push(i); }
  return indices;
}

function rowColor(row: FileDiffRow): ResourceColor {
  return row.kind === 'added' ? $r('app.color.diff_added_background') : row.kind === 'removed' ?
    $r('app.color.diff_removed_background') : $r('app.color.surface');
}

function markColor(row: FileDiffRow, appearance: AppearanceStyle): ResourceColor {
  return row.kind === 'added' ? appearance.accent : row.kind === 'removed' ?
    $r('app.color.danger') : $r('app.color.text_tertiary');
}

async function copyDiff(options: FileDiffOptions): Promise<void> {
  try {
    await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, fileDiffText(options.diff)));
    showNotice(options.ui, { systemMaterial: options.appearance.surface, message: t('已复制') });
  } catch (_) { showNotice(options.ui, { systemMaterial: options.appearance.surface, message: t('复制失败，请长按文本选择复制。') }); }
}
interface FileDiffOptions {
  appearance: AppearanceStyle;
  ui: UIContext;
  diff: FileDiff;
  compact?: boolean;
  page?: number;
  onExpand?: () => void;
}

@Builder
export function fileDiffCard($$: FileDiffOptions) {
  Column() {
    Row({ space: 6 }) {
      Text($$.diff.path).fontFamily($$.appearance.fontFamily).fontSize(12).fontColor($r('app.color.text_secondary')).layoutWeight(1)
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      Text('+' + $$.diff.added).fontSize(12).fontFamily('monospace').fontColor($$.appearance.accent)
      Text('−' + $$.diff.removed).fontSize(12).fontFamily('monospace').fontColor($r('app.color.danger'))
      Button({ type: ButtonType.Normal }) {
        SymbolGlyph($r('sys.symbol.rectangle_on_rectangle')).fontSize(14).fontColor([$r('app.color.text_secondary')]).accessibilityLevel('no')
      }.fontFamily($$.appearance.fontFamily).width(40).height(40).padding(0).backgroundColor(Color.Transparent)
        .accessibilityText(t('复制差异')).bindTips(t('复制差异'), { appearingTime: 550 }).onClick(() => copyDiff($$))
    }.width('100%').padding({ left: 10, right: 2 }).backgroundColor($r('app.color.surface_variant'))
    ForEach(visibleIndices($$), (index: number) => {
      Column() {
        Row({ space: 0 }) {
          Text($$.diff.rows[index].oldLine ? $$.diff.rows[index].oldLine.toString() : '')
            .width(29).textAlign(TextAlign.End).fontSize(10).fontFamily('monospace').fontColor(markColor($$.diff.rows[index], $$.appearance))
          Text($$.diff.rows[index].newLine ? $$.diff.rows[index].newLine.toString() : '')
            .width(29).textAlign(TextAlign.End).fontSize(10).fontFamily('monospace').fontColor(markColor($$.diff.rows[index], $$.appearance))
          Text($$.diff.rows[index].kind === 'added' ? '+' : $$.diff.rows[index].kind === 'removed' ? '−' : '')
            .width(18).fontSize(12).fontFamily('monospace').textAlign(TextAlign.Center).fontColor(markColor($$.diff.rows[index], $$.appearance))
          Text($$.diff.rows[index].text || ' ').fontSize(12).lineHeight(19).fontFamily('monospace')
            .fontColor($r('app.color.text_primary')).layoutWeight(1).wordBreak(WordBreak.BREAK_ALL)
            .maxLines($$.compact ? 3 : 10000).textOverflow({ overflow: TextOverflow.Ellipsis })
            .copyOption(CopyOptions.LocalDevice)
        }.width('100%').alignItems(VerticalAlign.Top).padding({ top: 2, bottom: 2, right: 6 })
        if ($$.diff.rows[index].noNewline) {
          Text(t('文件末尾无换行')).fontFamily($$.appearance.fontFamily).fontSize(10).fontColor($r('app.color.text_tertiary')).width('100%')
            .padding({ left: 76, bottom: 2 })
        }
      }.width('100%').backgroundColor(rowColor($$.diff.rows[index]))
    }, (index: number) => index.toString())
    if ($$.diff.rows.length === 0) {
      Text($$.diff.created ? t('空文本') : t('内容未变化')).fontFamily($$.appearance.fontFamily).fontSize(12)
        .fontColor($r('app.color.text_tertiary')).padding(12)
    }
    if ($$.compact && $$.onExpand) {
      Button(t('查看完整差异')).fontFamily($$.appearance.fontFamily).type(ButtonType.Normal).fontSize(12).height(40).width('100%')
        .fontColor($$.appearance.accent).backgroundColor($r('app.color.surface_variant')).onClick($$.onExpand)
    }
  }.width('100%').borderRadius(10).clip(true).border({ width: 1, color: $r('app.color.divider') })
}
