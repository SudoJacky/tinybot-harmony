import { text } from '@kit.ArkGraphics2D';
import { matchOffset } from '../model/ConversationNavigation';

// The native text layout knows the actual wrapping, font size and line heights.
// Keep only the matched range on the node, never a second copy of the document.
export class TextMatchLayout {
  private controller: TextController;
  private range: TextRange;
  readonly inset: number;

  constructor(options: TextOptions, content: string, query: string, inset: number) {
    this.controller = options.controller;
    const start = matchOffset(content, query);
    this.range = { start, end: start + query.length };
    this.inset = inset;
  }

  firstLine(): TextBox | undefined {
    if (this.range.start === undefined || this.range.start < 0) { return undefined; }
    return this.controller.getLayoutManager().getRectsForRange(this.range,
      text.RectWidthStyle.TIGHT, text.RectHeightStyle.TIGHT)[0];
  }
}
