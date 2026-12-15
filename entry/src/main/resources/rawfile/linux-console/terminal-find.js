// Read logical lines from xterm's scrollback. Only translate cell positions
// for the chosen match. A CJK character can span two columns and a grapheme
// can contain multiple JS code units.
(() => {
  function cellRange(buffer, cols, first, end, offset, length) {
    let count = 0, start;
    for (let row = first; row < end; ++row) {
      const line = buffer.getLine(row);
      const width = row + 1 < end && window.terminalWrapGap(line, buffer.getLine(row + 1)) ? cols - 1 : cols;
      for (let col = 0; col < width; ++col) {
        const cell = line.getCell(col);
        if (!cell || !cell.getWidth()) continue;
        const pos = row * cols + col;
        count += (cell.getChars() || ' ').length;
        if (count > offset && start === undefined) start = pos;
        if (count >= offset + length) return [start % cols, Math.floor(start / cols), pos + cell.getWidth() - start];
      }
    }
  }

  window.terminalFind = (terminal, field, counter, previous, next, close, copyShortcut) => {
    const panel = field.parentElement;
    let selected = -1, timer, lastQuery;
    // Refresh the count as the command streams. Keep the reader's selection and scroll position.
    terminal.onWriteParsed(() => {
      if (panel.hidden || !field.value || timer) return;
      timer = setTimeout(() => search(0, true), 250);
    });
    // ArkWeb changes the viewport after a search field gains focus. Re-resolve
    // the same match after the keyboard animation and any line reflow.
    terminal.onResize(() => {
      if (panel.hidden || !terminal.hasSelection() || lastQuery !== field.value) return;
      clearTimeout(timer);
      timer = setTimeout(() => {
        timer = undefined;
        if (terminal.hasSelection()) search(0);
      }, 60);
    });
    function search(direction, streaming = false) {
      clearTimeout(timer);
      timer = undefined;
      const query = field.value;
      const buffer = terminal.buffer.active;
      if (direction === undefined || lastQuery !== query) selected = -1;
      lastQuery = query;
      const pattern = new RegExp(query.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), 'giu');
      const matches = [];
      if (query) {
        for (let row = 0; row < buffer.length;) {
          const first = row;
          let text = '', wrapped;
          do {
            const line = buffer.getLine(row++);
            const nextLine = row < buffer.length ? buffer.getLine(row) : undefined;
            wrapped = nextLine?.isWrapped;
            text += line.translateToString(!wrapped, 0, window.terminalWrapGap(line, nextLine) ? line.length - 1 : undefined);
          } while (wrapped);
          for (const match of text.matchAll(pattern)) {
            matches.push([first, row, match.index, match[0].length]);
            if (matches.length >= 5000) break;
          }
          if (matches.length >= 5000) break;
        }
      }
      const count = matches.length;
      if (count) {
        const keepPosition = streaming && selected >= 0 && selected < count;
        selected = selected < 0 ? count - 1 : (selected + direction + count) % count;
        const range = !keepPosition && cellRange(buffer, terminal.cols, ...matches[selected]);
        if (range) {
          terminal.scrollToLine(Math.max(0, range[1] - Math.floor(terminal.rows / 2)));
          terminal.select(...range);
        }
      } else {
        selected = -1;
        terminal.clearSelection();
      }
      counter.textContent = query ? (selected + 1) + '/' + count + (count >= 5000 ? '+' : '') : '';
      previous.disabled = next.disabled = count < 2;
    }

    function hide() {
      clearTimeout(timer);
      panel.hidden = true;
      terminal.clearSelection();
      terminal.focus();
    }
    field.addEventListener('input', event => {
      clearTimeout(timer);
      if (!event.isComposing) timer = setTimeout(() => search(), 100);
    });
    field.addEventListener('keydown', event => {
      if (event.isComposing || copyShortcut?.(event)) return;
      if (event.ctrlKey && event.key.toLowerCase() === 'f') { event.preventDefault(); field.select(); }
      if (event.key === 'Escape') { event.preventDefault(); event.stopPropagation(); hide(); }
      if (event.key === 'Enter') { event.preventDefault(); search(event.shiftKey ? -1 : 1); }
    });
    previous.onclick = () => search(-1);
    next.onclick = () => search(1);
    close.onclick = hide;
    return () => {
      const zh = document.documentElement.lang.startsWith('zh');
      field.placeholder = field.ariaLabel || (zh ? '查找终端输出' : 'Find in terminal');
      previous.setAttribute('aria-label', zh ? '上一个' : 'Previous');
      next.setAttribute('aria-label', zh ? '下一个' : 'Next');
      close.setAttribute('aria-label', zh ? '关闭' : 'Close');
      panel.hidden = false;
      field.focus();
      field.select();
      search();
    };
  };
  // Both terminal surfaces use the same touch targets and scrollback controls.
  window.terminalControls = (terminal, copyShortcut) => {
    document.body.insertAdjacentHTML('beforeend', `
      <div id="find" hidden>
        <input id="find-text" type="search" autocomplete="off" autocapitalize="off" spellcheck="false" enterkeyhint="search" maxlength="256">
        <span id="find-count" aria-live="polite"></span>
        <button id="find-prev" type="button">↑</button>
        <button id="find-next" type="button">↓</button>
        <button id="find-close" type="button">×</button>
      </div>
      <button id="latest" type="button" hidden>↓</button>`);
    const byId = id => document.getElementById(id);
    const latest = byId('latest');
    function updateScrollButton() {
      const buffer = terminal.buffer.active;
      latest.hidden = buffer.viewportY >= buffer.baseY;
    }
    terminal.onScroll(updateScrollButton);
    latest.addEventListener('pointerdown', event => event.preventDefault());
    latest.addEventListener('click', () => {
      terminal.clearSelection();
      terminal.scrollToBottom();
    });
    let openSearch;
    return {
      updateScrollButton,
      configure(label, language, latestLabel, searchLabel) {
        document.documentElement.lang = language;
        byId('terminal').setAttribute('aria-label', label);
        terminal.textarea?.setAttribute('aria-label', label);
        latest.setAttribute('aria-label', latestLabel);
        latest.title = latestLabel;
        if (searchLabel) byId('find-text').ariaLabel = searchLabel;
      },
      find() {
        openSearch ??= window.terminalFind(terminal, byId('find-text'), byId('find-count'),
          byId('find-prev'), byId('find-next'), byId('find-close'), copyShortcut);
        openSearch();
      }
    };
  };
})();
