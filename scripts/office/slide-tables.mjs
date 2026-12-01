import { children, elements, escapeXml } from './package.mjs';

const DRAW = 'http://schemas.openxmlformats.org/drawingml/2006/main';
export const TABLE_URI = 'http://schemas.openxmlformats.org/drawingml/2006/table';

export function readSlideTable(frame) {
  const table = elements(frame, DRAW, 'tbl')[0];
  if (!table) return undefined;
  return children(table, DRAW, 'tr').map((row) => children(row, DRAW, 'tc').map((cell) =>
    elements(cell, DRAW, 'p').map((p) => elements(p, DRAW, 't').map((run) => run.textContent).join('')).join('\n')));
}

export function tableXml(rows, width, height) {
  const columns = rows?.[0]?.length;
  if (!Array.isArray(rows) || !rows.length || rows.length > 100 || !columns || columns > 32 ||
      rows.some((row) => !Array.isArray(row) || row.length !== columns)) {
    throw new Error('Expected a rectangular PowerPoint table with 1–100 rows and 1–32 columns.');
  }
  const grid = Array.from({ length: columns }, () => '<a:gridCol w="' + Math.round(width / columns) + '"/>').join('');
  const body = rows.map((row, index) => '<a:tr h="' + Math.round(height / rows.length) + '">' + row.map((value) => {
    if (typeof value !== 'string' && !Number.isFinite(value)) throw new Error('Expected text or a finite number in a PowerPoint table cell.');
    const paragraphs = String(value).split(/\r\n|[\r\n]/).map((line) =>
      '<a:p><a:r><a:rPr sz="1400" b="' + Number(index === 0) + '"><a:solidFill><a:schemeClr val="' +
      (index === 0 ? 'lt1' : 'dk1') + '"/></a:solidFill></a:rPr><a:t>' + escapeXml(line) + '</a:t></a:r></a:p>').join('');
    return '<a:tc><a:txBody><a:bodyPr/><a:lstStyle/>' + paragraphs +
      '</a:txBody><a:tcPr><a:solidFill><a:schemeClr val="' + (index === 0 ? 'accent1' : 'lt1') +
      '"/></a:solidFill></a:tcPr></a:tc>';
  }).join('') + '</a:tr>').join('');
  return '<a:tbl><a:tblPr firstRow="1"/><a:tblGrid>' + grid + '</a:tblGrid>' + body + '</a:tbl>';
}
