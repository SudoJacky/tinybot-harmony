import { children, elements, escapeXml } from './package.mjs';

const DRAW = 'http://schemas.openxmlformats.org/drawingml/2006/main';
export const TABLE_URI = 'http://schemas.openxmlformats.org/drawingml/2006/table';

export function readSlideTable(frame) {
  const table = elements(frame, DRAW, 'tbl')[0];
  if (!table) return undefined;
  return children(table, DRAW, 'tr').map((row) => children(row, DRAW, 'tc').map((cell) =>
    elements(cell, DRAW, 'p').map((p) => children(p, DRAW).map((run) => run.localName === 'br' ? '\n' :
      children(run, DRAW, 't')[0]?.textContent || '').join('')).join('\n')));
}

export function editableTable(table) {
  const grid = children(table, DRAW, 'tblGrid')[0];
  const columns = grid && children(grid, DRAW, 'gridCol').length;
  const rows = children(table, DRAW, 'tr');
  if (!columns || columns > 32 || !rows.length || rows.length > 100 || elements(table, DRAW, 'fld').length) return false;
  return rows.every((row) => {
    const cells = children(row, DRAW, 'tc');
    return cells.length === columns && cells.every((cell) => children(cell, DRAW, 'txBody').length && elements(cell, DRAW, 'p').length &&
      !['gridSpan', 'rowSpan', 'hMerge', 'vMerge'].some((attr) => cell.hasAttribute(attr)));
  });
}

function validateRows(rows) {
  const columns = rows?.[0]?.length;
  if (!Array.isArray(rows) || !rows.length || rows.length > 100 || !columns || columns > 32 ||
      rows.some((row) => !Array.isArray(row) || row.length !== columns)) {
    throw new Error('Expected a rectangular PowerPoint table with 1–100 rows and 1–32 columns.');
  }
  for (const row of rows) {
    if (row.some((value) => typeof value !== 'string' && !Number.isFinite(value))) throw new Error('Expected text or a finite number in a PowerPoint table cell.');
  }
  return columns;
}

export function tableXml(rows, width, height) {
  const columns = validateRows(rows);
  const share = (total, count, i) => Math.round(total * (i + 1) / count) - Math.round(total * i / count);
  const grid = Array.from({ length: columns }, (_, i) => '<a:gridCol w="' + share(width, columns, i) + '"/>').join('');
  const body = rows.map((row, index) => '<a:tr h="' + share(height, rows.length, index) + '">' + row.map((value) => {
    const paragraphs = String(value).split(/\r\n|[\r\n]/).map((line) =>
      '<a:p><a:r><a:rPr sz="1400" b="' + Number(index === 0) + '"><a:solidFill><a:schemeClr val="' +
      (index === 0 ? 'lt1' : 'dk1') + '"/></a:solidFill></a:rPr><a:t>' + escapeXml(line) + '</a:t></a:r></a:p>').join('');
    return '<a:tc><a:txBody><a:bodyPr/><a:lstStyle/>' + paragraphs +
      '</a:txBody><a:tcPr anchor="ctr"><a:solidFill><a:schemeClr val="' + (index === 0 ? 'accent1' : 'lt1') +
      '"/></a:solidFill></a:tcPr></a:tc>';
  }).join('') + '</a:tr>').join('');
  return '<a:tbl><a:tblPr firstRow="1"/><a:tblGrid>' + grid + '</a:tblGrid>' + body + '</a:tbl>';
}

// The frame and the DrawingML grid have independent extents. Preserve the original proportions.
export function sizeTable(table, width, height) {
  function distribute(nodes, attr, length) {
    if (length === undefined || !nodes.length) return;
    const sizes = nodes.map((node) => Number(node.getAttribute(attr)));
    const total = sizes.reduce((sum, size) => sum + size, 0);
    let end = 0, used = 0;
    nodes.forEach((node, index) => {
      end += total > 0 ? sizes[index] / total : 1 / sizes.length;
      const next = Math.round(end * length);
      node.setAttribute(attr, String(next - used));
      used = next;
    });
  }
  distribute(elements(table, DRAW, 'gridCol'), 'w', width);
  distribute(children(table, DRAW, 'tr'), 'h', height);
}

export function updateTable(table, values, width, height, patchText) {
  const columns = validateRows(values);
  if (!editableTable(table)) throw new Error('This PowerPoint table cannot be edited without losing its structure.');
  function resize(parent, name, count) {
    const nodes = children(parent, DRAW, name);
    while (nodes.length > count) parent.removeChild(nodes.pop());
    while (nodes.length < count) {
      const copy = nodes.at(-1).cloneNode(true);
      // New cells retain the adjacent style, but not its identifiers, links or text.
      for (const tag of ['extLst', 'hlinkClick', 'hlinkMouseOver']) {
        for (const item of elements(copy, DRAW, tag)) item.parentNode.removeChild(item);
      }
      for (const text of elements(copy, DRAW, 't')) text.textContent = '';
      parent.insertBefore(copy, nodes.at(-1).nextSibling);
      nodes.push(copy);
    }
    return nodes;
  }
  const grid = children(table, DRAW, 'tblGrid')[0];
  const changeWidth = children(grid, DRAW, 'gridCol').length !== columns;
  const changeHeight = children(table, DRAW, 'tr').length !== values.length;
  resize(grid, 'gridCol', columns);
  resize(table, 'tr', values.length).forEach((row, i) => {
    resize(row, 'tc', columns).forEach((cell, j) => patchText(children(cell, DRAW, 'txBody')[0],
      String(values[i][j]).replace(/\r\n?/g, '\n')));
  });
  sizeTable(table, changeWidth ? width : undefined, changeHeight ? height : undefined);
}
