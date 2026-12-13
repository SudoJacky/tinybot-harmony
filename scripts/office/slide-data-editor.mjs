import { drawSlideChart } from './slide-chart-view.mjs';
import { PALETTE } from './slide-charts.mjs';
import { slideIcon } from './slide-controls.mjs';
import { revealSlideSurface } from './slide-motion.mjs';

// Spreadsheet clipboard text uses tabs between cells and may quote newlines and doubled quotes.
function pastedRows(text) {
  const rows = [[]];
  let cell = '', quoted = false;
  text = text.replace(/\r\n?/g, '\n').replace(/\n$/, '');
  for (let i = 0; i < text.length; i++) {
    const c = text[i];
    if (c === '"' && quoted && text[i + 1] === '"') { cell += '"'; i++; }
    else if (c === '"' && (quoted || !cell)) quoted = !quoted;
    else if (!quoted && (c === '\t' || c === '\n')) {
      rows.at(-1).push(cell);
      if (c === '\n') rows.push([]);
      cell = '';
    } else cell += c;
  }
  rows.at(-1).push(cell);
  if (quoted || rows.some((row) => row.length !== rows[0].length)) return undefined;
  return rows;
}

const number = /^[+-]?(?:\d+\.?\d*|\.\d+)(?:e[+-]?\d+)?$/i;

export function editSlideData({ type, preset, item, labels, theme, create, control, apply, changed, closed }) {
  const s = labels.editor;
  const isChart = type === 'chart';
  const source = item?.chart;
  let kind = source?.chart ?? preset;
  const category = s.category;
  const rows = isChart ? source ?
    [[category, ...source.series.map((series) => series.name)], ...source.categories.map((name, i) =>
      [name, ...source.series.map((series) => String(series.values[i]))])] :
    [[category, s.series + ' 1'], ['A', ''], ['B', '']] :
    item ? item.table.map((row) => row.slice()) : Array.from({ length: 3 }, () => ['', '', '']);
  const initial = rows.map(row => row.slice());
  function sameCells() {
    return rows.length === initial.length && rows.every((row, i) => row.length === initial[i].length &&
      row.every((value, j) => value === initial[i][j]));
  }
  const maxRows = isChart ? 31 : 100;
  const maxColumns = isChart ? 7 : 32;
  const min = isChart ? 2 : 1;
  const dialog = create('dialog', document.body, undefined, 'slide-data-editor');
  const name = item ? s.editData : labels.kinds[type];
  dialog.setAttribute('aria-label', name);
  dialog.toggleAttribute('data-chart', isChart);
  const header = create('header', dialog);
  header.append(slideIcon(type));
  create('h2', header, name);
  let title, legend, preview;
  const choices = new Map();
  if (isChart) {
    const switcher = create('div', header, undefined, 'data-chart-kinds');
    switcher.setAttribute('role', 'group');
    switcher.setAttribute('aria-label', s.chartType);
    for (const key of ['bar', 'line', 'doughnut']) {
      const icon = key === 'line' ? 'lineChart' : key;
      const button = control(switcher, labels.kinds[icon], () => { kind = key; update(); }, icon);
      choices.set(key, button);
    }
    const attributes = create('div', dialog, undefined, 'data-chart-properties');
    title = create('input', attributes);
    title.setAttribute('aria-label', s.chartTitle);
    title.placeholder = s.chartTitle;
    title.value = source?.title || '';
    title.maxLength = 160;
    const toggle = create('label', attributes);
    legend = create('input', toggle);
    legend.type = 'checkbox';
    legend.checked = source?.legend ?? (kind === 'doughnut');
    toggle.append(s.chartLegend);
    preview = create('div', dialog, undefined, 'data-chart-preview');
    preview.setAttribute('role', 'img');
    preview.setAttribute('aria-label', s.chartPreview);
  }

  const region = create('div', dialog, undefined, 'data-sheet');
  const table = create('table', region);
  const bar = create('div', dialog, undefined, 'data-actions');
  const notice = create('div', dialog, undefined, 'data-error');
  notice.setAttribute('role', 'status');
  const footer = create('footer', dialog);
  control(footer, labels.cancel, () => dialog.close());
  const confirm = control(footer, item ? s.apply : labels.insert, () => submit());
  confirm.className = 'data-apply';
  const initialKind = kind, initialTitle = title?.value, initialLegend = legend?.checked;
  function modified() {
    return initialKind !== kind || initialTitle !== title?.value || initialLegend !== legend?.checked || !sameCells();
  }

  function resize(height, width) {
    while (rows.length < height) rows.push(Array(rows[0].length).fill(''));
    rows.length = height;
    for (const [i, row] of rows.entries()) {
      while (row.length < width) row.push(isChart && !i ? s.series + ' ' + row.length : '');
      row.length = width;
    }
  }

  function dimension(icon, add, remove, change) {
    const group = create('div', bar, undefined, 'data-dimension');
    const less = control(group, remove, () => change(-1), 'minus');
    group.append(slideIcon(icon));
    const count = create('span', group);
    const more = control(group, add, () => change(1), 'plus');
    return (value, maximum) => {
      count.textContent = value - (isChart ? 1 : 0);
      less.disabled = value <= min;
      more.disabled = value >= maximum;
    };
  }
  const rowCount = dimension('rows', s.addRow, s.removeRow, (delta) => {
    resize(rows.length + delta, rows[0].length);
    render();
    region.scrollTop = region.scrollHeight;
  });
  const columnCount = dimension('columns', s.addColumn, s.removeColumn, (delta) => {
    resize(rows.length, rows[0].length + delta);
    render();
    region.scrollLeft = region.scrollWidth;
  });

  function result() {
    if (!isChart) return { rows };
    const categories = rows.slice(1).map((row) => row[0]);
    const series = rows[0].slice(1).map((name, i) => ({ name, values: rows.slice(1).map((row) => Number(row[i+1])) }));
    const count = kind === 'doughnut' ? categories.length : series.length;
    const colors = Array.from({ length: count }, (_, i) => source?.colors[i] || PALETTE[i % PALETTE.length]);
    return { chart: kind, categories, series, title: title.value.trim() || (item ? null : undefined), legend: legend.checked, colors };
  }

  function invalid() {
    for (const [i, row] of rows.entries()) {
      for (const [j, value] of row.entries()) {
        if (!isChart) {
          if (value.length > Math.max(5000, item?.table[i]?.[j]?.length || 0)) return { i, j, message: s.cellLimit };
        } else if (!i || !j) {
          if (!value.trim() || value.length > 120 || /[\r\n]/.test(value)) return { i, j, message: s.dataLabel };
        } else if (!number.test(value.trim()) || !Number.isFinite(Number(value))) return { i, j, message: s.numberRequired };
      }
    }
    if (kind === 'doughnut' && (rows[0].length !== 2 || rows.slice(1).some((row) => Number(row[1]) < 0) ||
        !rows.slice(1).some((row) => Number(row[1]) > 0))) return { i: 1, j: 1, message: s.doughnutLimit };
  }

  function update() {
    changed(modified());
    notice.textContent = '';
    table.querySelector('[aria-invalid]')?.removeAttribute('aria-invalid');
    for (const [key, button] of choices) button.setAttribute('aria-pressed', String(key === kind));
    rowCount(rows.length, maxRows);
    columnCount(rows[0].length, kind === 'doughnut' ? 2 : maxColumns);
    if (!preview) return;
    const issue = invalid();
    preview.replaceChildren();
    if (issue) {
      preview.style.removeProperty('background');
      preview.append(slideIcon(kind === 'line' ? 'lineChart' : kind));
      create('span', preview, issue.message);
    } else {
      preview.style.background = '#' + (theme?.background || 'fff');
      drawSlideChart(preview, result(), theme);
    }
  }

  function focusCell(i, j) {
    const next = table.rows[i]?.cells[j]?.firstElementChild;
    if (!next) return;
    next.focus();
    next.select();
  }

  function paste(event, i, j) {
    const text = event.clipboardData?.getData('text/plain');
    if (!text || !/[\t\n\r]/.test(text)) return;
    event.preventDefault();
    const values = pastedRows(text);
    if (!values) { notice.textContent = s.invalidPaste; return; }
    const height = i + values.length, width = j + values[0].length;
    if (height > maxRows || width > maxColumns) { notice.textContent = isChart ? s.chartLimit : s.tableLimit; return; }
    // Replace starter cells only. Never truncate data the author has entered.
    if (!item && !i && !j && sameCells()) resize(Math.max(height, min), Math.max(width, min));
    else resize(Math.max(height, rows.length), Math.max(width, rows[0].length));
    values.forEach((line, index) => rows[i + index].splice(j, line.length, ...line));
    if (isChart) rows[0][0] = category;
    render();
    focusCell(i, j);
  }

  function render() {
    table.replaceChildren();
    table.style.setProperty('--columns', rows[0].length);
    rows.forEach((row, i) => {
      const tr = table.insertRow();
      row.forEach((value, j) => {
        const cell = create(i ? 'td' : 'th', tr);
        const input = create('textarea', cell);
        input.rows = 1;
        input.spellcheck = false;
        input.setAttribute('aria-label', s.cell.replace('{0}', i + 1).replace('{1}', j + 1));
        input.value = value;
        if (isChart && !i && !j) {
          input.setAttribute('aria-readonly', 'true');
          input.onbeforeinput = (event) => event.preventDefault();
        }
        if (isChart && i && j) input.inputMode = 'decimal';
        input.oninput = () => { row[j] = input.value; update(); };
        input.onpaste = (event) => paste(event, i, j);
        input.onkeydown = (event) => {
          if (event.isComposing || event.ctrlKey || event.metaKey || event.shiftKey) return;
          if (event.key === 'Enter' || (event.altKey && ['ArrowDown', 'ArrowUp', 'ArrowLeft', 'ArrowRight'].includes(event.key))) {
            event.preventDefault();
            const dy = event.key === 'ArrowUp' ? -1 : ['Enter','ArrowDown'].includes(event.key) ? 1 : 0;
            focusCell(i + dy, j + (event.key === 'ArrowLeft' ? -1 : event.key === 'ArrowRight' ? 1 : 0));
          }
        };
      });
    });
    update();
  }

  function submit(saveDocument = false) {
    const issue = invalid();
    if (issue) {
      notice.textContent = issue.message;
      table.rows[issue.i].cells[issue.j].firstElementChild.setAttribute('aria-invalid', 'true');
      focusCell(issue.i, issue.j);
      return;
    }
    if ((item && !modified()) || apply(result())) dialog.close(saveDocument ? 'save' : 'apply');
    else notice.textContent = s.dataEditFailed;
  }

  dialog.onkeydown = (event) => {
    if (event.isComposing || !(event.metaKey || event.ctrlKey)) return;
    if (event.key === 'Enter' || event.key.toLowerCase() === 's') {
      event.preventDefault();
      submit(event.key !== 'Enter');
    }
  };
  if (isChart) { title.oninput = update; legend.onchange = update; }
  dialog.onclose = () => { dialog.remove(); closed(dialog.returnValue === 'save'); };
  render();
  dialog.showModal();
  revealSlideSurface(dialog, 0, 8);
}
