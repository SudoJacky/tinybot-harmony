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

// Complete rows can only widen a column. Keep the unfinished row out of that maximum
// so a correction to the last cell can still shrink it.
class TableMeasure {
  private widths: number[] = [];
  private count: number = 0;
  private last?: string[];

  measure(rows: string[][]): number[] {
    if (this.count && this.last !== rows[this.count - 1]) { this.widths = []; this.count = 0; }
    while (this.count < rows.length - 1) {
      const row = rows[this.count++];
      this.include(this.widths, row);
      this.last = row;
    }
    const result = this.widths.slice();
    if (rows.length) { this.include(result, rows[rows.length - 1]); }
    return result;
  }

  private include(widths: number[], row: string[]): void {
    row.forEach((cell: string, column: number) => {
      if (widths[column] === 220) { return; }
      let units = 0;
      for (const char of cell) {
        units += char.charCodeAt(0) >= 0x2E80 ? 14 : 8;
        if (units >= 198) { break; }
      }
      widths[column] = Math.max(widths[column] || 0, Math.min(220, Math.max(88, units + 22)));
    });
  }
}

@Observed
export class MarkdownChunkModel {
  blocks: MarkdownBlock[];
  private readonly tables: Map<number, TableMeasure> = new Map();

  constructor(blocks: MarkdownBlock[]) { this.blocks = blocks; }
  update(blocks: MarkdownBlock[]): void {
    if (blocks.length === this.blocks.length && blocks.every((block, index) => block === this.blocks[index])) { return; }
    for (const index of this.tables.keys()) {
      if (blocks[index]?.rows[0] !== this.blocks[index]?.rows[0]) { this.tables.delete(index); }
    }
    this.blocks = blocks;
  }

  columnWidths(index: number): number[] {
    let table = this.tables.get(index);
    if (!table) { table = new TableMeasure(); this.tables.set(index, table); }
    return table.measure(this.blocks[index].rows);
  }
}
