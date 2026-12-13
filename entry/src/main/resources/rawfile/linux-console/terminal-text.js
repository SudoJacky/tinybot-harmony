// A wide glyph can leave the last cell of a wrapped row unused. An
// intentional space has a character and must be preserved.
window.terminalWrapGap = function (line, next) {
  if (!next?.isWrapped || !line.length) return false;
  const last = line.getCell(line.length - 1);
  return last?.getWidth() === 1 && !last.getChars() && next.getCell(0)?.getWidth() === 2;
};

// Join soft-wrapped rows and retain intentional whitespace inside a line.
window.terminalText = function (buffer, start, end) {
  const lines = [];
  for (let row = start; row < end; row++) {
    const line = buffer.getLine(row);
    const next = row + 1 < end ? buffer.getLine(row + 1) : undefined;
    const text = line.translateToString(!next?.isWrapped, 0, window.terminalWrapGap(line, next) ? line.length - 1 : undefined);
    if (line.isWrapped && lines.length) lines[lines.length - 1] += text;
    else lines.push(text);
  }
  while (lines.length && !lines[lines.length - 1]) lines.pop();
  return lines.join('\n');
};
