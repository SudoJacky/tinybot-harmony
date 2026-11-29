import { readOfficePreview } from './preview.mjs';
import { drawSlideChart } from './slide-chart-view.mjs';

const toolbar = document.getElementById('toolbar');
const viewport = document.getElementById('viewport');
const form = document.getElementById('comment');
const note = form.querySelector('textarea');
const commentExcerpt = document.getElementById('comment-excerpt');
const selectionAction = document.getElementById('text-action');
const modeButton = document.getElementById('annotate');
const visibleViewport = window.visualViewport;
const overlayMargin = 8;
let labels;
let format;
let data;
let active = 0;
let rowStart = 1;
let colStart = 1;
let sequence = 0;
let mode = false;
let pending;
let commentAnchor;
let marks = [];
let loaded = [];
let cellStart;
let selectionTimer;
let submitting = false;
let submission;
let slideResize;

function element(tag, text, parent, className) {
  const node = document.createElement(tag);
  if (text !== undefined) node.textContent = text;
  if (className) node.className = className;
  parent?.append(node);
  return node;
}

function button(text, parent, action, label) {
  const node = element('button', text, parent);
  node.type = 'button';
  node.onclick = action;
  if (label) {
    node.setAttribute('aria-label', label);
    node.title = label;
  }
  return node;
}

function report(type, detail) {
  document.title = 'office:' + JSON.stringify({ type, sequence: ++sequence, ...detail });
}

function position(node, x, y) {
  const left = visibleViewport?.offsetLeft ?? 0;
  const top = visibleViewport?.offsetTop ?? 0;
  const width = visibleViewport?.width ?? window.innerWidth;
  const height = visibleViewport?.height ?? window.innerHeight;
  node.style.maxWidth = Math.max(0, width - 2 * overlayMargin) + 'px';
  node.style.maxHeight = Math.max(0, height - 2 * overlayMargin) + 'px';
  node.style.left = Math.max(left + overlayMargin, Math.min(x, left + width - node.offsetWidth - overlayMargin)) + 'px';
  node.style.top = Math.max(top + overlayMargin, Math.min(y, top + height - node.offsetHeight - overlayMargin)) + 'px';
}

function positionComment() {
  if (commentAnchor) position(form, commentAnchor.x, commentAnchor.y);
}

// The keyboard can change the visible bounds after focus without resizing the layout viewport.
window.addEventListener('resize', positionComment);
visibleViewport?.addEventListener('resize', positionComment);
visibleViewport?.addEventListener('scroll', positionComment);
new ResizeObserver(positionComment).observe(form);

function clearTarget() {
  if (submitting) return;
  form.hidden = true;
  selectionAction.hidden = true;
  pending = undefined;
  commentAnchor = undefined;
  cellStart = undefined;
  CSS.highlights?.delete('office-annotation');
  commentExcerpt.textContent = '';
  commentExcerpt.hidden = true;
  for (const cell of viewport.querySelectorAll('td.selected')) cell.classList.remove('selected');
  const cellRange = document.getElementById('cell-range');
  if (cellRange) cellRange.hidden = true;
}

function openComment(target, x, y, range) {
  pending = target;
  commentAnchor = { x, y };
  selectionAction.hidden = true;
  form.hidden = false;
  note.value = '';
  if (range) {
    CSS.highlights?.set('office-annotation', new Highlight(range));
    commentExcerpt.textContent = target.excerpt;
    commentExcerpt.hidden = false;
  }
  positionComment();
  note.focus({ preventScroll: true });
}

form.addEventListener('submit', (event) => {
  event.preventDefault();
  if (!pending || !note.value.trim() || submitting) return;
  submitting = true;
  form.querySelector('button[type=submit]').disabled = true;
  submission = { target: pending, comment: note.value };
  report('annotation', {});
});
window.getOfficeAnnotation = () => JSON.stringify(submission);
window.ackOfficeAnnotation = (saved) => {
  submission = undefined;
  submitting = false;
  form.querySelector('button[type=submit]').disabled = false;
  if (saved) clearTarget();
};
form.querySelector('button[type=button]').onclick = clearTarget;
form.addEventListener('keydown', (event) => {
  if (event.key === 'Escape') clearTarget();
});
modeButton.onclick = () => {
  mode = !mode;
  clearTarget();
  modeButton.setAttribute('aria-pressed', String(mode));
  viewport.classList.toggle('annotating', mode);
  for (const node of viewport.querySelectorAll('[data-element]')) node.tabIndex = mode ? 0 : -1;
};

function markers() {
  for (const node of viewport.querySelectorAll('.pin')) node.remove();
  for (const mark of marks) {
    const key = mark.location.split(' · ')[0];
    const location = format === 'xlsx' ? key.split(':')[0] : key;
    const anchor = Array.from(viewport.querySelectorAll('[data-location]')).find((node) => node.dataset.location === location);
    if (anchor) element('span', String(mark.number), anchor, 'pin').title = mark.comment;
  }
}

function styleRun(node, run) {
  node.style.fontWeight = run.bold ? '700' : '';
  node.style.fontStyle = run.italic ? 'italic' : '';
  node.style.color = run.color || '';
  if (run.font) node.style.fontFamily = run.font + ', sans-serif';
}

function renderWord() {
  const page = element('article', undefined, viewport, 'word');
  function blocks(list, parent) {
    for (const block of list) {
      if (block.rows) {
        const table = element('table', undefined, parent);
        for (const row of block.rows) {
          const tr = element('tr', undefined, table);
          for (const cell of row) blocks(cell, element('td', undefined, tr));
        }
      } else {
        const p = element(block.level ? 'h' + block.level : 'p', undefined, parent);
        p.dataset.location = '¶ ' + block.paragraph;
        for (const run of block.runs) {
          const span = element('span', undefined, p);
          styleRun(span, run);
          if (run.size) span.style.fontSize = run.size + 'pt';
          for (const fragment of run.fragments) {
            if (fragment.image) element('img', undefined, span).src = fragment.image;
            else span.append(document.createTextNode(fragment.text ?? ''));
          }
        }
      }
    }
  }
  blocks(data, page);
}

document.addEventListener('selectionchange', () => {
  clearTimeout(selectionTimer);
  if (format !== 'docx' || !form.hidden) return;
  selectionTimer = setTimeout(() => {
    const selection = window.getSelection();
    const text = selection?.toString().trim();
    if (!text || !selection.rangeCount || !viewport.contains(selection.anchorNode) || !viewport.contains(selection.focusNode)) {
      selectionAction.hidden = true;
      return;
    }
    const range = selection.getRangeAt(0);
    const paragraph = (node) => (node.nodeType === Node.TEXT_NODE ? node.parentElement : node).closest('[data-location]');
    const from = paragraph(range.startContainer);
    const to = paragraph(range.endContainer);
    if (!from || !to) return;
    const preceding = document.createRange();
    preceding.selectNodeContents(from);
    preceding.setEnd(range.startContainer, range.startOffset);
    const offset = preceding.toString().length;
    const location = from.dataset.location + ' · ' + (from === to ? 'UTF-16 offset ' + offset :
      'through ' + to.dataset.location + ', start offset ' + offset);
    const bounds = range.getBoundingClientRect();
    selectionAction.hidden = false;
    position(selectionAction, bounds.left, bounds.bottom + 4);
    selectionAction.onclick = () => openComment({ kind: 'text', location, excerpt: text.slice(0, 1000) },
      bounds.left, bounds.bottom + 4, range.cloneRange());
  }, 160);
});
selectionAction.onpointerdown = (event) => event.preventDefault();

function renderSlides() {
  const deck = element('div', undefined, viewport, 'deck');
  const rail = element('nav', undefined, deck, 'slides');
  rail.id = 'slide-thumbnails';
  rail.setAttribute('aria-label', labels.thumbnails);
  const stage = element('section', undefined, deck, 'stage');
  const frame = element('div', undefined, stage, 'slide-frame');
  const navigation = element('nav', undefined, deck, 'slide-navigation');
  const previous = button('‹', navigation, () => show(active - 1), labels.previous);
  const pages = button('', navigation, () => {
    const open = deck.classList.toggle('show-thumbnails');
    pages.setAttribute('aria-expanded', String(open));
    if (open) revealCurrent();
  });
  pages.setAttribute('aria-controls', rail.id);
  pages.setAttribute('aria-expanded', 'false');
  const next = button('›', navigation, () => show(active + 1), labels.next);
  slideResize = new ResizeObserver((entries) => {
    for (const { target, contentRect } of entries) {
      target.resizeSlide(contentRect);
    }
  });
  const thumbnails = [];
  for (let index = 0; index < data.slides.length; index++) {
    const item = button('', rail, () => show(index));
    const miniature = element('span', undefined, item, 'slide-frame thumbnail');
    miniature.setAttribute('aria-hidden', 'true');
    const canvas = element('span', undefined, miniature, 'slide');
    drawSlide(canvas, data.slides[index], index + 1, false);
    element('span', String(index + 1), item, 'slide-number');
    thumbnails.push(item);
    scaleSlide(miniature, canvas);
  }
  const canvas = element('div', undefined, frame, 'slide');
  scaleSlide(stage, canvas, frame);

  function revealCurrent() {
    if (rail.clientWidth) thumbnails[active].scrollIntoView({ block: 'nearest', inline: 'nearest' });
  }

  function show(index) {
    const slide = data.slides[index];
    if (!slide || submitting) return;
    clearTarget();
    active = index;
    thumbnails.forEach((item, i) => item.setAttribute('aria-current', String(i === index)));
    pages.textContent = (index + 1) + ' / ' + data.slides.length;
    pages.setAttribute('aria-label', labels.thumbnails + ' · ' + pages.textContent);
    previous.disabled = index === 0;
    next.disabled = index + 1 === data.slides.length;
    canvas.replaceChildren();
    drawSlide(canvas, slide, index + 1, true);
    markers();
    revealCurrent();
  }

  if (!data.slides.length) throw new Error('Presentation has no slides.');
  show(active);
  bindSlideAnnotations(canvas);
}

function scaleSlide(container, canvas, frame) {
  const width = data.width / 9525;
  const height = data.height / 9525;
  canvas.style.width = width + 'px';
  canvas.style.height = height + 'px';
  if (!frame) container.style.aspectRatio = width + ' / ' + height;
  container.resizeSlide = ({ width: availableWidth, height: availableHeight }) => {
    const scale = frame ? Math.min(1, availableWidth / width, availableHeight / height) : availableWidth / width;
    if (frame) {
      frame.style.width = width * scale + 'px';
      frame.style.height = height * scale + 'px';
    }
    canvas.style.transform = 'scale(' + scale + ')';
  };
  slideResize.observe(container);
}

function bindSlideAnnotations(canvas) {
  // Draw above the artwork without changing the shapes' paint order or hit targets.
  const hoverOutline = element('div', undefined, undefined, 'slide-hover');
  hoverOutline.setAttribute('aria-hidden', 'true');
  const shapeAt = (target) => target.closest('.shape');
  let hoveredShape = null;
  function highlight(shape) {
    if (shape === hoveredShape) return;
    hoveredShape = shape;
    if (!shape) {
      hoverOutline.remove();
      return;
    }
    const { left, top, width, height, transform } = shape.style;
    Object.assign(hoverOutline.style, { left, top, width, height, transform });
    canvas.append(hoverOutline);
  }

  canvas.onkeydown = (event) => {
    if (!mode || (event.key !== 'Enter' && event.key !== ' ')) return;
    const anchor = event.target.closest('[data-element]');
    if (!anchor) return;
    highlight(null);
    event.preventDefault();
    const bounds = anchor.getBoundingClientRect();
    openComment({ kind: 'slide', slide: active + 1, elementId: anchor.dataset.element, location: anchor.dataset.location,
      excerpt: (anchor.dataset.excerpt || anchor.textContent).slice(0, 1000) }, bounds.right, bounds.bottom);
  };
  let drag;
  canvas.onpointerdown = (event) => {
    if (!mode || submitting || event.button !== 0) return;
    highlight(null);
    const bounds = canvas.getBoundingClientRect();
    drag = { x: event.clientX, y: event.clientY, bounds, anchor: shapeAt(event.target) || canvas,
      outline: element('div', undefined, canvas, 'slide-selection') };
    canvas.setPointerCapture(event.pointerId);
  };
  canvas.onpointermove = (event) => {
    if (!drag) {
      const mouseHover = mode && form.hidden && event.pointerType === 'mouse' && event.buttons === 0;
      highlight(mouseHover ? shapeAt(event.target) : null);
      return;
    }
    const { bounds } = drag;
    const x = (Math.min(drag.x, event.clientX) - bounds.left) / bounds.width;
    const y = (Math.min(drag.y, event.clientY) - bounds.top) / bounds.height;
    Object.assign(drag.outline.style, { left: x * 100 + '%', top: y * 100 + '%',
      width: Math.abs(drag.x - event.clientX) / bounds.width * 100 + '%',
      height: Math.abs(drag.y - event.clientY) / bounds.height * 100 + '%' });
  };
  canvas.onpointerleave = () => highlight(null);
  canvas.onpointercancel = () => { drag?.outline.remove(); drag = undefined; };
  canvas.onpointerup = (event) => {
    if (!drag) return;
    const { x, y, bounds, anchor, outline } = drag;
    drag = undefined;
    outline.remove();
    const normalize = (value, length) => Math.max(0, Math.min(1, value / length)).toFixed(3);
    const region = Math.hypot(event.clientX - x, event.clientY - y) > 8;
    const left = normalize(Math.min(x, event.clientX) - bounds.left, bounds.width);
    const top = normalize(Math.min(y, event.clientY) - bounds.top, bounds.height);
    const right = normalize(Math.max(x, event.clientX) - bounds.left, bounds.width);
    const bottom = normalize(Math.max(y, event.clientY) - bounds.top, bounds.height);
    const location = (region ? canvas : anchor).dataset.location + ' · x=' + left + ', y=' + top +
      (region ? ' to x=' + right + ', y=' + bottom : '');
    const excerpt = region ? [...canvas.querySelectorAll('.shape')].filter((node) => {
      const box = node.getBoundingClientRect();
      return box.right >= bounds.left + Number(left) * bounds.width && box.left <= bounds.left + Number(right) * bounds.width &&
        box.bottom >= bounds.top + Number(top) * bounds.height && box.top <= bounds.top + Number(bottom) * bounds.height;
    }).map((node) => node.dataset.excerpt || node.textContent).join('\n') : anchor === canvas ? '' : anchor.dataset.excerpt || anchor.textContent;
    openComment({ kind: 'slide', slide: active + 1, elementId: region ? undefined : anchor.dataset.element,
      location, excerpt: excerpt.slice(0, 1000) }, event.clientX + 8, event.clientY + 8);
  };
}

const VECTOR_GEOMETRY = {
  rect: ['rect', { width: 100, height: 100 }],
  roundRect: ['rect', { width: 100, height: 100, rx: 14 }],
  ellipse: ['ellipse', { cx: 50, cy: 50, rx: 50, ry: 50 }],
  triangle: ['polygon', { points: '50,0 100,100 0,100' }],
  diamond: ['polygon', { points: '50,0 100,50 50,100 0,50' }],
  hexagon: ['polygon', { points: '25,0 75,0 100,50 75,100 25,100 0,50' }],
  chevron: ['polygon', { points: '0,0 65,0 100,50 65,100 0,100 35,50' }],
  rightArrow: ['polygon', { points: '0,25 55,25 55,0 100,50 55,100 55,75 0,75' }],
  star5: ['polygon', { points: '50,0 62,35 100,38 70,62 81,100 50,78 19,100 30,62 0,38 38,35' }],
  line: ['line', { x1: 0, y1: 0, x2: 100, y2: 100 }]
};

function drawVector(box, shape) {
  const ns = 'http://www.w3.org/2000/svg';
  const [tag, attributes] = VECTOR_GEOMETRY[shape.preset] || VECTOR_GEOMETRY.rect;
  const svg = document.createElementNS(ns, 'svg');
  svg.setAttribute('viewBox', '0 0 100 100');
  svg.setAttribute('preserveAspectRatio', 'none');
  svg.setAttribute('aria-hidden', 'true');
  const path = document.createElementNS(ns, tag);
  for (const [key, value] of Object.entries(attributes)) path.setAttribute(key, value);
  path.setAttribute('fill', shape.background || 'none');
  path.setAttribute('stroke', shape.stroke || 'none');
  path.setAttribute('vector-effect', 'non-scaling-stroke');
  path.style.strokeWidth = shape.strokeWidth / data.width * 100 + 'cqw';
  svg.append(path);
  box.append(svg);
}

function drawSlide(canvas, slide, number, annotate) {
  canvas.style.backgroundColor = slide.background || '#fff';
  if (annotate) canvas.dataset.location = 'Slide ' + number;
  for (const shape of slide.shapes) {
    const box = element('div', undefined, canvas, 'shape');
    if (annotate) {
      box.dataset.location = canvas.dataset.location + ' / ' + (shape.label || 'Shape') + ' #' + shape.id;
      if (shape.label) box.dataset.element = shape.label;
      box.dataset.excerpt = shape.alt || shape.chart?.title || shape.chart?.series.map((item) => item.name).join(', ') || '';
      box.setAttribute('aria-label', shape.alt || shape.label || box.dataset.location);
      box.tabIndex = mode ? 0 : -1;
    }
    box.style.left = shape.x * 100 + '%';
    box.style.top = shape.y * 100 + '%';
    box.style.width = shape.w * 100 + '%';
    box.style.height = shape.h * 100 + '%';
    if (shape.rotation) box.style.transform = 'rotate(' + shape.rotation + 'deg)';
    if (shape.chart) {
      drawSlideChart(box, shape.chart, data.theme);
    } else if (shape.image) {
      const image = element('img', undefined, box);
      image.src = shape.image;
      image.alt = shape.alt || '';
    } else if (!shape.paragraphs.length) {
      drawVector(box, shape);
    } else {
      box.style.backgroundColor = shape.background || '';
      if (shape.stroke) box.style.border = shape.strokeWidth / data.width * 100 + 'cqw solid ' + shape.stroke;
      if (shape.verticalAlign === 'ctr' || shape.verticalAlign === 'b') {
        box.style.display = 'flex';
        box.style.flexDirection = 'column';
        box.style.justifyContent = shape.verticalAlign === 'ctr' ? 'center' : 'flex-end';
      }
    }
    for (const paragraph of shape.paragraphs) {
      const p = element('p', paragraph.bullet ? '• ' : '', box);
      const fontSize = Math.max(0, ...paragraph.runs.map((run) => run.size));
      if (fontSize) p.style.fontSize = (fontSize * 12700 / data.width * 100) + 'cqw';
      p.style.textAlign = { ctr: 'center', r: 'right', just: 'justify' }[paragraph.align] || 'left';
      for (const run of paragraph.runs) {
        const span = element('span', run.text, p);
        span.style.fontSize = (run.size * 12700 / data.width * 100) + 'cqw';
        styleRun(span, run);
      }
    }
  }
}

function slideIssues(canvas) {
  const page = canvas.getBoundingClientRect();
  const objects = [];
  const issues = [];
  const overflow = (box, boundary) => box.left < boundary.left - 2 || box.top < boundary.top - 2 ||
    box.right > boundary.right + 2 || box.bottom > boundary.bottom + 2;
  for (const node of canvas.children) {
    const box = node.getBoundingClientRect();
    const id = node.dataset.element || node.dataset.location;
    const paragraph = node.querySelector('p');
    const lines = [];
    if (paragraph) {
      const walker = document.createTreeWalker(node, NodeFilter.SHOW_TEXT);
      const range = document.createRange();
      while (walker.nextNode()) {
        range.selectNodeContents(walker.currentNode);
        lines.push(...[...range.getClientRects()].filter((rect) => rect.width && rect.height));
      }
    }
    const text = node.textContent.trim();
    if ((box.width > 0 && box.height > 0 && overflow(box, page)) || lines.some((line) => overflow(line, page))) {
      issues.push({ kind: 'off-slide', element: id });
    }
    if (paragraph && ([...node.querySelectorAll('p')].some((p) => overflow(p.getBoundingClientRect(), box)) ||
        lines.some((line) => line.left < box.left - 2 || line.right > box.right + 2))) {
      issues.push({ kind: 'text-overflow', element: id });
    }
    if (paragraph && text.length > 24 && box.top < page.bottom - page.height * 0.1 &&
      [...node.querySelectorAll('p span')].some((run) => parseFloat(getComputedStyle(run).fontSize) < 56 / 3)) {
      issues.push({ kind: 'small-body-text', element: id });
    }
    if (paragraph || node.querySelector('img, svg text')) {
      const rects = paragraph ? lines : [box];
      for (const previous of objects) {
        if (rects.some((a) => previous.rects.some((b) =>
          Math.min(a.right, b.right) - Math.max(a.left, b.left) > 3 &&
          Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top) > 3))) {
          issues.push({ kind: 'overlap', element: id, with: previous.id });
        }
      }
      objects.push({ id, rects });
    }
  }
  return { issues: issues.slice(0, 8), issueCount: issues.length };
}

function columnName(number) {
  let name = '';
  while (number > 0) {
    number--;
    name = String.fromCharCode(65 + number % 26) + name;
    number = Math.floor(number / 26);
  }
  return name;
}

function renderSheet() {
  const sheet = data[active];
  if (!sheet) throw new Error('Workbook has no worksheets.');
  for (const [index, entry] of data.entries()) {
    const tab = button(entry.name, toolbar, () => choose(index));
    tab.setAttribute('aria-current', index === active ? 'true' : 'false');
  }
  const grid = element('div', undefined, viewport, 'grid');
  const controls = element('div', undefined, grid, 'grid-controls');
  const maxRow = Math.max(20, sheet.rows);
  const maxCol = Math.max(8, sheet.columns);
  const rowEnd = Math.min(rowStart + 99, maxRow);
  const colEnd = Math.min(colStart + 23, maxCol);
  const scroll = element('div', undefined, grid, 'grid-scroll');
  const table = element('table', undefined, scroll);
  const header = element('tr', undefined, element('thead', undefined, table));
  element('th', '', header);
  for (let col = colStart; col <= colEnd; col++) element('th', columnName(col), header);
  const body = element('tbody', undefined, table);
  for (let row = rowStart; row <= rowEnd; row++) {
    const tr = element('tr', undefined, body);
    element('th', String(row), tr);
    for (let col = colStart; col <= colEnd; col++) {
      const address = columnName(col) + row;
      const cell = sheet.cells.get(address);
      const td = element('td', cell?.text || '', tr);
      td.dataset.location = sheet.name + '!' + address;
      td.dataset.row = row;
      td.dataset.col = col;
      td.title = cell?.formula ? '=' + cell.formula : td.textContent;
      if (cell?.style) {
        td.style.backgroundColor = cell.style.background || '';
        styleRun(td, cell.style);
      }
    }
  }
  const cellAt = (event) => document.elementFromPoint(event.clientX, event.clientY)?.closest('td');
  let hoveredCell;
  let lastCell;
  let dragPointer;
  function highlight(cell) {
    if (cell === hoveredCell) return;
    hoveredCell?.classList.remove('cell-hover');
    hoveredCell = cell;
    hoveredCell?.classList.add('cell-hover');
  }
  function select(first, last) {
    const left = Math.min(+first.dataset.col, +last.dataset.col);
    const right = Math.max(+first.dataset.col, +last.dataset.col);
    const top = Math.min(+first.dataset.row, +last.dataset.row);
    const bottom = Math.max(+first.dataset.row, +last.dataset.row);
    const start = columnName(left) + top;
    const end = columnName(right) + bottom;
    const address = start === end ? start : start + ':' + end;
    for (const td of table.querySelectorAll('td')) {
      const col = +td.dataset.col;
      const row = +td.dataset.row;
      const selected = col >= left && col <= right && row >= top && row <= bottom;
      td.classList.toggle('selected', selected);
      if (selected) {
        td.dataset.edges = (row === top ? 'top ' : '') + (row === bottom ? 'bottom ' : '') +
          (col === left ? 'left ' : '') + (col === right ? 'right' : '');
      }
    }
    rangeLabel.textContent = address;
    rangeLabel.hidden = false;
    return { kind: 'cells', location: sheet.name + '!' + address,
      excerpt: sheet.cells.get(start)?.text?.slice(0, 1000) || '' };
  }
  table.onpointerdown = (event) => {
    if (!mode || submitting || event.button !== 0) return;
    const cell = cellAt(event);
    if (!cell) return;
    highlight(undefined);
    if (!event.shiftKey || !cellStart) cellStart = cell;
    dragPointer = event.pointerId;
    lastCell = cell;
    cell.setPointerCapture(event.pointerId);
    select(cellStart, cell);
  };
  table.onpointermove = (event) => {
    if (dragPointer === event.pointerId && cellStart) {
      const cell = cellAt(event);
      if (cell && cell !== lastCell) { lastCell = cell; select(cellStart, cell); }
      return;
    }
    const mouseHover = mode && form.hidden && event.pointerType === 'mouse' && event.buttons === 0;
    highlight(mouseHover ? cellAt(event) : undefined);
  };
  table.onpointerleave = () => highlight(undefined);
  table.onpointerup = (event) => {
    if (dragPointer !== event.pointerId) return;
    dragPointer = undefined;
    const cell = cellStart && cellAt(event);
    if (cell) openComment(select(cellStart, cell), event.clientX + 8, event.clientY + 8);
    else clearTarget();
  };
  table.onpointercancel = (event) => {
    if (dragPointer !== event.pointerId) return;
    dragPointer = undefined;
    clearTarget();
  };
  button('↑', controls, () => { rowStart -= 100; render(); }, labels.previousRows).disabled = rowStart === 1;
  button('↓', controls, () => { rowStart += 100; render(); }, labels.nextRows).disabled = rowEnd >= maxRow;
  button('←', controls, () => { colStart -= 24; render(); }, labels.previousColumns).disabled = colStart === 1;
  button('→', controls, () => { colStart += 24; render(); }, labels.nextColumns).disabled = colEnd >= maxCol;
  element('span', columnName(colStart) + rowStart + ' – ' + columnName(colEnd) + rowEnd, controls);
  const rangeLabel = element('span', undefined, controls, 'cell-range');
  rangeLabel.id = 'cell-range';
  rangeLabel.hidden = true;
}

function choose(index) {
  active = index;
  rowStart = colStart = 1;
  render();
}

function render() {
  clearTarget();
  slideResize?.disconnect();
  toolbar.replaceChildren(modeButton);
  viewport.replaceChildren();
  if (format === 'docx') renderWord();
  if (format === 'pptx') renderSlides();
  if (format === 'xlsx') renderSheet();
  markers();
}

window.updateOfficeAnnotations = (annotations) => { marks = annotations; markers(); };
window.appendOfficeBytes = (chunk) => { loaded.push(chunk); };
function readLoadedOffice(type) {
  const raw = atob(loaded.join(''));
  loaded = [];
  return readOfficePreview(Uint8Array.from(raw, (char) => char.charCodeAt(0)), type);
}

let officeReview;
window.getOfficeReview = () => JSON.stringify(officeReview);
window.reviewOfficeSlides = async () => {
  try {
    data = readLoadedOffice('pptx');
    const frame = element('div', undefined, viewport, 'slide-frame review-frame');
    const canvas = element('div', undefined, frame, 'slide');
    canvas.style.width = data.width / 9525 + 'px';
    canvas.style.height = data.height / 9525 + 'px';
    drawSlide(canvas, data.slides[0], 1, true);
    await document.fonts.ready;
    const pages = data.slides.map((slide, index) => {
      canvas.replaceChildren();
      drawSlide(canvas, slide, index + 1, true);
      return { page: index + 1, charts: slide.shapes.filter((shape) => shape.chart).length, ...slideIssues(canvas) };
    });
    officeReview = { engine: 'Tinybot PPT preview', slideCount: pages.length,
      issueCount: pages.reduce((count, page) => count + page.issueCount, 0), pages };
    frame.remove();
    report('review', {});
  } catch (error) {
    report('error', { message: String(error.message || error).slice(0, 300) });
  }
};
window.renderOffice = (type, strings) => {
  try {
    format = type;
    labels = strings;
    data = readLoadedOffice(format);
    note.placeholder = labels.placeholder;
    note.setAttribute('aria-label', labels.placeholder);
    selectionAction.textContent = modeButton.textContent = labels.annotate;
    form.querySelector('button[type=submit]').textContent = labels.add;
    form.querySelector('button[type=button]').textContent = labels.cancel;
    modeButton.hidden = format === 'docx';
    render();
    requestAnimationFrame(() => requestAnimationFrame(() => report('ready', {})));
  } catch (error) {
    report('error', { message: String(error.message || error).slice(0, 300) });
  }
};
