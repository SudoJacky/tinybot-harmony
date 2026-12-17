(() => {
  'use strict';
  const host = document.getElementById('terminal');
  const terminal = new Terminal({
    disableStdin: true, convertEol: true, cursorInactiveStyle: 'none',
    fontFamily: 'monospace', fontSize: 13, lineHeight: 1.22, scrollback: 65536,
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
  const controls = window.terminalControls(terminal);
  // A focused read-only xterm consumes keydown before it bubbles to document.
  document.addEventListener('keydown', event => {
    if (event.ctrlKey && !event.altKey && !event.metaKey && !event.shiftKey && !event.isComposing &&
        !event.defaultPrevented && event.key.toLowerCase() === 'f') {
      event.preventDefault();
      event.stopPropagation();
      if (!event.repeat) controls.find();
    }
  }, true);
  const resize = () => {
    if (host.clientWidth && host.clientHeight) {
      fit.fit();
      controls.updateScrollButton();
    }
  };
  new ResizeObserver(resize).observe(host);
  resize();

  window.transcript = Object.freeze({
    find: controls.find,
    configure(label, language, latestLabel, searchLabel, fontSize) {
      controls.configure(label, language, latestLabel, searchLabel);
      terminal.options.fontSize = fontSize;
      resize();
    },
    text() {
      const buffer = terminal.buffer.active;
      return window.terminalText(buffer, 0, buffer.length);
    },
    append(text) { terminal.write(text); },
    replace(text) { terminal.write('\x1bc' + text); }
  });
})();
