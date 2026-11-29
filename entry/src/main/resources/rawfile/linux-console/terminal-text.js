// Join soft-wrapped rows and retain intentional whitespace inside a line.
window.terminalText = function (buffer, start, end) {
  const lines = [];
  for (let row = start; row < end; row++) {
    const line = buffer.getLine(row);
    const wraps = row + 1 < end && buffer.getLine(row + 1)?.isWrapped;
    const text = line.translateToString(!wraps);
    if (line.isWrapped && lines.length) lines[lines.length - 1] += text;
    else lines.push(text);
  }
  while (lines.length && !lines[lines.length - 1]) lines.pop();
  return lines.join('\n');
};
