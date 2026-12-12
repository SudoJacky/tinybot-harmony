import { MarkdownBlock } from '../model/Markdown';

export const MARKDOWN_CHUNK_BLOCKS: number = 16;

// Spend spare space evenly, or squeeze only the padding in almost-fitting grids.
// A genuinely wide table stays horizontally scrollable with its natural widths.
export function fitTableColumns(widths: number[], viewport: number): number[] {
  if (!widths.length || viewport <= 2) { return widths; }
  const available = Math.floor(viewport) - 2;
  const total = widths.reduce((sum: number, width: number) => sum + width, 0);
  const delta = (available - total) / widths.length;
  if (delta < -14 || delta > 82) { return widths; }
  return widths.map((width) => width + delta);
}
@Observed
export class MarkdownChunkModel {
  blocks: MarkdownBlock[];
  constructor(blocks: MarkdownBlock[]) { this.blocks = blocks; }
  update(blocks: MarkdownBlock[]): void {
    if (blocks.length === this.blocks.length && blocks.every((block, index) => block === this.blocks[index])) { return; }
    this.blocks = blocks;
  }
}
