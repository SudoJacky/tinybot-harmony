(() => {
  'use strict';

  const surface = document.getElementById('terminal');
  const latest = document.getElementById('latest');
  const terminal = new window.Terminal({
    theme: {
      background: '#1c1e20',
      foreground: '#f2f0eb',
      cursor: '#fff3db',
      cursorAccent: '#1c1e20',
      selectionBackground: '#3d5777',
      black: '#242b38',
      red: '#ef8d8d',
      green: '#88dd9d',
      yellow: '#ebc787',
      blue: '#a5c9ff',
      magenta: '#cfabec',
      cyan: '#99d5db',
      white: '#e4e9f2',
    },
    fontFamily: '"DejaVu Sans Mono", "Courier New", monospace',
    fontSize: 12,
    lineHeight: 1,
    cursorStyle: 'block',
    cursorInactiveStyle: 'block',
    scrollback: 3000,
    disableStdin: true,
    linkHandler: { activate() {} },
  });
  const fit = new window.FitAddon.FitAddon();
  terminal.loadAddon(fit);
  terminal.parser.registerOscHandler(52, () => true);
  let writingHistory = false;
  // Replaying a past cursor or device query must not send a second reply to the shell.
  terminal.parser.registerCsiHandler({ final: 'n' }, () => writingHistory);
  terminal.parser.registerCsiHandler({ final: 'c' }, () => writingHistory);
  terminal.open(surface);

  let layoutFrame = 0;
  const host = () => window.tinybotConsoleHost;
  let reportedCols = 0, reportedRows = 0;
  function updateScrollButton() {
    const buffer = terminal.buffer.active;
    latest.hidden = buffer.viewportY >= buffer.baseY;
  }
  terminal.onScroll(updateScrollButton);
  latest.addEventListener('pointerdown', event => event.preventDefault());
  latest.addEventListener('click', () => terminal.scrollToBottom());
  function scheduleFit() {
    if (layoutFrame) return;
    layoutFrame = requestAnimationFrame(() => {
      layoutFrame = 0;
      if (surface.clientWidth > 0 && surface.clientHeight > 0) {
        fit.fit();
        if (terminal.cols !== reportedCols || terminal.rows !== reportedRows) {
          reportedCols = terminal.cols;
          reportedRows = terminal.rows;
          host().consoleSize(reportedCols, reportedRows);
        }
        updateScrollButton();
      }
    });
  }

  if ('ResizeObserver' in window) {
    new ResizeObserver(scheduleFit).observe(surface);
  } else {
    window.addEventListener('resize', scheduleFit);
  }
  terminal.onData((text) => host().consoleInput(text));
  let agentRunning = false, openSearch;
  function find() {
    const byId = id => document.getElementById(id);
    openSearch ??= window.terminalFind(terminal, byId('find-text'), byId('find-count'),
      byId('find-prev'), byId('find-next'), byId('find-close'), copyShortcut);
    openSearch();
  }
  // Some desktop IMEs reserve Ctrl+Shift+C. Ctrl+Insert also works from
  // the find field, where the keyboard focus is outside xterm.
  function copyShortcut(event) {
    if (!event.ctrlKey || event.altKey || event.metaKey || event.isComposing) return false;
    if (event.shiftKey ? event.key.toLowerCase() !== 'c' : event.key !== 'Insert') return false;
    event.preventDefault();
    if (!event.repeat) window.tinybotTerminal.copy();
    return true;
  }
  terminal.attachCustomKeyEventHandler(event => {
    if (event.type !== 'keydown' || event.isComposing) return true;
    if (copyShortcut(event)) return false;
    if (event.ctrlKey && !event.altKey && !event.metaKey && !event.shiftKey && event.key.toLowerCase() === 'f') {
      event.preventDefault();
      if (!event.repeat) find();
      return false;
    }
    if (!agentRunning || event.key.toLowerCase() !== 'c' ||
        !event.ctrlKey || event.altKey || event.shiftKey || event.metaKey) return true;
    // Read-only input suppresses xterm's normal Ctrl+C while the agent owns the shell.
    event.preventDefault();
    if (!event.repeat) host().consoleInput('\x03');
    return false;
  });

  window.addEventListener('message', (event) => {
    if (event.data !== 'tinybot-terminal-output' || event.ports.length !== 1) return;
    const port = event.ports[0];
    port.onmessage = ({ data }) => {
      const receipt = new DataView(data).getUint32(0, true);
      writingHistory = new Uint8Array(data)[4] === 1;
      terminal.write(new Uint8Array(data, 5), () => {
        writingHistory = false;
        port.postMessage(String(receipt));
      });
    };
  });

  window.tinybotTerminal = {
    find,
    configure(label, language, latestLabel, focusInput) {
      document.documentElement.lang = language;
      surface.setAttribute('aria-label', label);
      terminal.textarea?.setAttribute('aria-label', label);
      latest.setAttribute('aria-label', latestLabel);
      latest.title = latestLabel;
      if (focusInput) terminal.focus();
      scheduleFit();
    },
    setAppearance(fontSize, cursorStyle) {
      terminal.options.fontSize = fontSize;
      terminal.options.cursorStyle = cursorStyle;
      terminal.options.cursorInactiveStyle = cursorStyle;
      scheduleFit();
    },
    setConnected(connected, busy = false) {
      agentRunning = connected && busy;
      terminal.options.disableStdin = !connected || busy;
      if (connected) scheduleFit();
    },
    reset() {
      agentRunning = false;
      terminal.options.disableStdin = true;
      terminal.reset();
      scheduleFit();
    },
    key(name) {
      const keys = { esc: '\x1b', tab: '\t', interrupt: '\x03', lineStart: '\x01',
        lineEnd: '\x05', clear: '\x0c', pipe: '|', slash: '/' };
      const arrows = { up: 'A', down: 'B', right: 'C', left: 'D' };
      const prefix = terminal.modes.applicationCursorKeysMode ? '\x1bO' : '\x1b[';
      const data = keys[name] ?? (arrows[name] ? prefix + arrows[name] : '');
      if (data && !terminal.options.disableStdin) {
        host().consoleInput(data);
        terminal.focus();
      }
    },
    copy() { this.capture((text, screen) => host().consoleCopy(text, screen)); },
    quote() { this.capture(text => host().consoleQuote(text)); },
    capture(consume) {
      const nativeSelection = window.getSelection();
      const selected = terminal.getSelection() || (surface.contains(nativeSelection?.anchorNode)
        ? nativeSelection.toString() : '');
      if (selected) { consume(selected, false); return; }
      const buffer = terminal.buffer.active;
      const end = Math.min(buffer.length, buffer.viewportY + terminal.rows);
      consume(window.terminalText(buffer, buffer.viewportY, end), true);
    },
    paste(text) {
      if (terminal.options.disableStdin) return;
      terminal.paste(text);
      terminal.focus();
    },
  };
})();
