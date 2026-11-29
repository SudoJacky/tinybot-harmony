(() => {
  'use strict';
  const host = document.getElementById('terminal');
  const terminal = new Terminal({
    disableStdin: true, convertEol: true, cursorInactiveStyle: 'none',
    fontFamily: 'monospace', fontSize: 13, lineHeight: 1.08, scrollback: 65536,
    screenReaderMode: true, minimumContrastRatio: 4.5,
    theme: {
      background: '#1c1e20', foreground: '#e4e9e7', cursor: '#1c1e20',
      selectionBackground: '#3d5777', red: '#ef8d8d', green: '#88dd9d', yellow: '#ebc787',
      blue: '#a5c9ff', magenta: '#cfabec', cyan: '#99d5db'
    }
  });
  const fit = new FitAddon.FitAddon();
  terminal.loadAddon(fit);
  terminal.open(host);
  terminal.textarea.readOnly = true;
  terminal.textarea.tabIndex = -1;
  terminal.textarea.setAttribute('inputmode', 'none');
  // Treat links and clipboard directives as output in this view.
  terminal.parser.registerOscHandler(8, () => true);
  terminal.parser.registerOscHandler(52, () => true);
  const resize = () => { if (host.clientWidth && host.clientHeight) fit.fit(); };
  new ResizeObserver(resize).observe(host);
  resize();

  let heading = '';
  window.transcript = Object.freeze({
    start(source, language) {
      const printable = source.replace(/[\x00-\x08\x0b-\x1f\x7f-\x9f]/g, '');
      heading = '\x1b[38;2;134;211;163m' + language + ' ›\x1b[0m ' + printable + '\r\n\r\n';
      terminal.write(heading);
    },
    text() {
      const buffer = terminal.buffer.active;
      return window.terminalText(buffer, 0, buffer.length);
    },
    append(text) { terminal.write(text); },
    replace(text) { terminal.write('\x1bc' + heading + text); }
  });
})();
