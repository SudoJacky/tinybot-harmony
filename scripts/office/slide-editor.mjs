import { editPptxEntries } from './presentation.mjs';
import { readPptxPreview } from './preview.mjs';
import { zip } from './package.mjs';
import { slideIcon } from './slide-controls.mjs';

const EMU = 914400;
const FILE_LIMIT = 20 * 1024 * 1024;
const TRANSPORT_CHUNK = 96 * 1024;

function create(tag, parent, text, className) {
  const node = document.createElement(tag);
  if (text !== undefined) node.textContent = text;
  if (className) node.className = className;
  parent.append(node);
  return node;
}

function control(parent, label, action, icon) {
  const node = create('button', parent, icon ? '' : label);
  node.type = 'button';
  if (icon) {
    node.append(slideIcon(icon));
    node.setAttribute('aria-label', label);
    node.title = label;
    node.dataset.tip = label;
  }
  node.onclick = action;
  return node;
}

function labeledControl(parent, label, action, icon) {
  const node = control(parent, label, action, icon);
  create('span', node, label);
  return node;
}

const hex = (value) => /^#[\da-f]{6}$/i.test(value || '') ? value : '#000000';
const round = (value) => Math.round(value * 100) / 100;
const textOf = (shape) => shape.paragraphs.map((paragraph) => paragraph.runs.map((run) => run.text).join('')).join('\n');

function compactEdits(sequence) {
  const seen = new Set();
  const edits = [];
  for (const { edit } of [...sequence].reverse()) {
    if (!edit) continue;
    if (Object.hasOwn(edit, 'background')) {
      const key = 'background:' + edit.slide;
      if (seen.has(key)) continue;
      seen.add(key);
    } else if (edit.changes.data) {
      const key = edit.slide + ':' + edit.objectId;
      if (seen.has(key)) {
        const { data, ...changes } = edit.changes;
        if (Object.keys(changes).length) edits.push({ ...edit, changes });
        continue;
      }
      seen.add(key);
    }
    edits.push(edit);
  }
  return edits.reverse();
}

export function drawPicture(parent, picture) {
  const { source, crop, inset } = picture;
  const frame = create('div', parent, undefined, 'slide-picture');
  Object.assign(frame.style, { left: inset.l + '%', top: inset.t + '%', right: inset.r + '%', bottom: inset.b + '%' });
  const image = create('img', frame);
  image.src = source;
  image.alt = '';
  const width = Math.max(1, 100 - crop.l - crop.r), height = Math.max(1, 100 - crop.t - crop.b);
  Object.assign(image.style, { width: 10000 / width + '%', height: 10000 / height + '%',
    left: -100 * crop.l / width + '%', top: -100 * crop.t / height + '%' });
}

async function imageAspect(source) {
  const image = new Image();
  image.src = source;
  await image.decode();
  return image.naturalWidth / image.naturalHeight;
}

async function imageFit(source, aspect, fit) {
  if (fit === 'stretch') return { crop: {}, inset: {} };
  const ratio = await imageAspect(source) / aspect;
  const horizontal = ratio > 1;
  const size = (1 - Math.min(ratio, 1 / ratio)) * 50;
  const lr = { l: size, r: size }, tb = { t: size, b: size };
  return fit === 'cover' ? { crop: horizontal ? lr : tb, inset: {} } : { crop: {}, inset: horizontal ? tb : lr };
}

export function buildSlideEditor(view) {
  const { base, data, labels, toolbar, workbench, canvas, repaint, active, navigate, report, commentTarget, areaMode } = view;
  const strings = labels.editor;
  const tools = create('div', toolbar, undefined, 'slide-editor-tools');
  const panel = create('section', workbench, undefined, 'slide-editor-panel');
  panel.id = 'slide-editor-panel';
  const header = create('header', panel);
  const context = create('div', header, undefined, 'slide-inspector-context');
  const typeIcon = create('span', context, undefined, 'slide-inspector-type');
  const heading = create('h2', context);
  heading.tabIndex = -1;
  const actions = create('div', header, undefined, 'slide-inspector-actions');
  const notice = create('div', panel, undefined, 'slide-editor-status');
  notice.setAttribute('role', 'status');
  notice.hidden = true;
  const body = create('div', panel, undefined, 'slide-editor-fields');
  const footer = create('footer', panel);
  const quick = create('div', canvas.closest('.stage'), undefined, 'slide-selection-tools');
  quick.hidden = true;
  let section;
  let selected;
  let highlighted;
  let highlightBounds;
  let locked = false;
  let readOnly = view.copy;
  let cursor = 0;
  let history = [];
  let saved = [];
  let saving;
  let assetRequest;
  let candidate;
  const queued = new Set();
  let showDirty = false;
  let entries = base.entries;
  let comments = data.comments;
  const initialComments = data.comments;
  let selectingArea = false;
  let showLayers = false;
  let previousContext;
  let colorRequest;

  const formatButton = control(tools, strings.format, (event) => toggle('format', event.detail === 0), 'format');
  const commentsButton = control(tools, strings.comments, (event) => toggle('comments', event.detail === 0), 'annotate');
  const layerButton = control(actions, strings.layers, () => {
    showLayers = !showLayers;
    refresh();
  }, 'layers');
  const backgroundButton = control(actions, strings.background, () => { showLayers = false; select(undefined); }, 'background');
  const sizeButton = control(actions, strings.expandPanel, () => {
    const expanded = workbench.classList.toggle('with-large-editor-panel');
    const label = expanded ? strings.collapsePanel : strings.expandPanel;
    sizeButton.replaceChildren(slideIcon(expanded ? 'collapse' : 'expand'));
    sizeButton.setAttribute('aria-label', label);
    sizeButton.setAttribute('aria-pressed', String(expanded));
    sizeButton.title = label;
  }, 'expand');
  sizeButton.className = 'slide-panel-size';
  sizeButton.setAttribute('aria-pressed', 'false');
  const closeButton = control(actions, labels.close, () => {
    const trigger = section === 'comments' ? commentsButton : formatButton;
    open(undefined);
    trigger.focus();
  }, 'close');
  const historyTools = create('div', footer, undefined, 'slide-history-tools');
  const undoButton = control(historyTools, strings.undo, () => step(-1), 'undo');
  const redoButton = control(historyTools, strings.redo, () => step(1), 'redo');
  const annotateButton = control(historyTools, strings.addComment, () => commentTarget(selected), 'annotate');
  annotateButton.className = 'slide-inspector-annotate';
  const saveButton = control(footer, strings.save, () => save(), 'save');
  const saveLabel = create('span', saveButton, strings.save);
  saveButton.className = 'slide-save-button';
  const queueButton = control(footer, labels.toDraft, () => queueComments(), 'submit');
  queueButton.className = 'slide-queue-button';
  const queueLabel = create('span', queueButton, labels.toDraft);
  const quickFormat = control(quick, strings.formatSelection, () => { open('format'); heading.focus(); }, 'format');
  quickFormat.setAttribute('aria-controls', panel.id);
  control(quick, strings.addComment, () => commentTarget(selected), 'annotate');
  new ResizeObserver(positionQuickTools).observe(canvas.parentElement);
  for (const trigger of [formatButton, commentsButton]) trigger.setAttribute('aria-controls', panel.id);

  function dirty() { return cursor !== saved.length || saved.some((operation, index) => operation !== history[index]); }
  function status(message = '') { notice.textContent = message; notice.hidden = !message; }
  function error(reason) { status(reason instanceof Error ? reason.message : String(reason)); }
  function signal() {
    const changed = dirty();
    if (showDirty !== changed) {
      showDirty = changed;
      report('slideDirty', { dirty: changed });
    }
    saveButton.disabled = !changed || !!saving || locked;
    undoButton.disabled = cursor === 0 || !!saving || locked;
    redoButton.disabled = cursor === history.length || !!saving || locked;
    annotateButton.hidden = section !== 'format' || !selected;
    annotateButton.disabled = locked || !!saving;
    panel.toggleAttribute('data-dirty', changed);
    tools.toggleAttribute('data-dirty', changed);
    updateQueueAction();
  }

  function updateQueueAction() {
    queueButton.hidden = section !== 'comments' || !queued.size;
    queueButton.disabled = !!pendingBatch || !!saving || locked;
    footer.classList.toggle('has-comment-queue', !queueButton.hidden);
    queueLabel.textContent = queued.size ? labels.toDraft + ' (' + queued.size + ')' : labels.toDraft;
  }

  function applyTimeline(next, count, changedSlide) {
    const sequence = next.slice(0, count);
    const nextComments = sequence.reduce((list, operation) => operation.comments ?? list, initialComments);
    let nextEntries = entries;
    if (changedSlide !== undefined) {
      const edits = compactEdits(sequence);
      nextEntries = { ...base.entries };
      if (edits.length) editPptxEntries(nextEntries, base.main, edits);
      const previous = data.slides[changedSlide];
      const updated = readPptxPreview(nextEntries, base.main, changedSlide);
      data.slides[changedSlide] = updated;
      repaint(changedSlide);
      if (previous.background.type === 'image') URL.revokeObjectURL(previous.background.source);
      for (const shape of previous.shapes) if (shape.image) URL.revokeObjectURL(shape.image);
    }
    entries = nextEntries;
    comments = nextComments;
    for (const id of queued) {
      if (!comments.some((comment) => comment.id === id && !comment.resolved)) queued.delete(id);
    }
    history = next;
    cursor = count;
    status();
    refresh();
  }

  function commit(operation) {
    if (saving || locked) return false;
    try {
      applyTimeline([...history.slice(0, cursor), operation], cursor + 1, operation.edit ? operation.edit.slide - 1 : undefined);
      return true;
    } catch (reason) { error(reason); return false; }
  }

  function step(direction) {
    const count = cursor + direction;
    if (locked || saving || count < 0 || count > history.length) return;
    const edit = history[Math.min(cursor, count)].edit;
    try { applyTimeline(history, count, edit ? edit.slide - 1 : undefined); }
    catch (reason) { error(reason); }
  }

  function save(after) {
    if (saving || locked) return;
    if (!dirty()) { after?.(); return; }
    try {
      const output = { ...entries };
      if (comments !== initialComments) editPptxEntries(output, base.main, [], { comments });
      const parts = Object.values(output);
      if (parts.length > 2048 || parts.reduce((total, part) => total + part.length, 0) > 64 * 1024 * 1024) {
        throw new Error(strings.fileLimit);
      }
      const bytes = zip(output);
      if (bytes.length > FILE_LIMIT) throw new Error(strings.fileLimit);
      saving = { bytes, after };
      refresh();
      status(strings.saving);
      report('slideSave', { length: bytes.length });
    } catch (reason) { saving = undefined; open(section || 'format'); error(reason); }
  }

  function saveChunk(offset) {
    if (!saving || !Number.isInteger(offset) || offset < 0 || offset >= saving.bytes.length) return '';
    const bytes = saving.bytes.subarray(offset, offset + TRANSPORT_CHUNK);
    let binary = '';
    for (let index = 0; index < bytes.length; index += 8192) binary += String.fromCharCode(...bytes.subarray(index, index + 8192));
    return btoa(binary);
  }

  function acknowledgeSave(message) {
    if (!saving) return;
    const after = saving.after;
    saving = undefined;
    if (!message) {
      saved = history.slice(0, cursor);
      readOnly = false;
    }
    if (message && !section) open('format');
    refresh();
    status(message || strings.saved);
    if (!message) after?.();
  }

  function open(next) {
    if (section !== next) {
      body.scrollTop = 0;
      showLayers = false;
    }
    section = next;
    panel.hidden = !section;
    panel.setAttribute('aria-label', section === 'format' ? strings.format : strings.comments);
    workbench.classList.toggle('with-editor-panel', !!section);
    formatButton.setAttribute('aria-expanded', String(section === 'format'));
    commentsButton.setAttribute('aria-expanded', String(section === 'comments'));
    refresh();
  }

  function toggle(next, fromKeyboard) {
    status();
    open(section === next ? undefined : next);
    if (section && fromKeyboard) heading.focus();
  }
  function slide() { return data.slides[active()]; }
  function shape() { return slide().shapes.find((item) => item.id === selected); }
  function selectionNode() { return selected && canvas.querySelector('[data-object="' + CSS.escape(selected) + '"]'); }
  function title(item) { return item.alt || item.label || strings.shape; }
  function objectIcon(item) {
    if (!item) return 'background';
    if (item.picture) return 'image';
    if (item.chart) return 'chart';
    if (item.table) return 'table';
    return item.paragraphs.length ? 'text' : 'shape';
  }
  function inspectorTitle(item) {
    const kind = objectIcon(item);
    const caption = item.alt || item.chart?.title || (kind === 'text' ? textOf(item).split('\n', 1)[0].trim() : '');
    return caption || (item.label === kind ? labels.kinds[kind] : item.label) || labels.kinds[kind] || strings.shape;
  }
  function change(changes, item = shape(), index = active()) {
    return !!item && commit({ edit: { slide: index + 1, objectId: item.id, changes } });
  }
  function background(value, index = active()) { return commit({ edit: { slide: index + 1, background: value } }); }

  function select(id, reveal = false) {
    selected = id;
    highlighted = undefined;
    highlightBounds = undefined;
    if (reveal) open('format');
    else refresh();
    if (reveal) body.querySelector('textarea')?.focus();
  }

  function positionQuickTools() {
    if (quick.hidden) return;
    const node = selectionNode();
    if (!node) { quick.hidden = true; return; }
    const bounds = node.getBoundingClientRect(), stage = quick.parentElement.getBoundingClientRect();
    const width = quick.offsetWidth, height = quick.offsetHeight;
    const x = (bounds.left + bounds.right - width) / 2 - stage.left;
    const above = bounds.top - stage.top - height - 8;
    const y = above >= 4 ? above : bounds.bottom - stage.top + 8;
    quick.style.left = Math.max(4, Math.min(stage.width - width - 4, x)) + 'px';
    quick.style.top = Math.max(4, Math.min(stage.height - height - 4, y)) + 'px';
  }

  function drawSelection() {
    canvas.querySelector('.slide-edit-outline')?.remove();
    canvas.removeAttribute('data-review-page');
    const node = selectionNode();
    quick.hidden = !node || !!section || locked || saving || selectingArea;
    positionQuickTools();
    if (!node && !highlightBounds) {
      if (highlighted) canvas.setAttribute('data-review-page', '');
      return;
    }
    const outline = create('div', canvas, undefined, 'slide-edit-outline');
    outline.toggleAttribute('data-comment-target', !!highlighted);
    if (!node) {
      const box = highlightBounds;
      Object.assign(outline.style, { left: box.x * 100 + '%', top: box.y * 100 + '%', width: box.w * 100 + '%', height: box.h * 100 + '%' });
      return;
    }
    const { left, top, width, height, transform } = node.style;
    Object.assign(outline.style, { left, top, width, height, transform });
    if (section !== 'format' || locked || saving || selectingArea) return;
    const move = create('span', outline, undefined, 'slide-edit-move');
    move.append(slideIcon('move'));
    move.title = strings.move;
    move.setAttribute('aria-hidden', 'true');
    const item = shape();
    const slideWidth = data.width / EMU, slideHeight = data.height / EMU;
    const base = { x: item.x * slideWidth, y: item.y * slideHeight, w: item.w * slideWidth, h: item.h * slideHeight };
    const radians = item.rotation * Math.PI / 180;
    const cos = Math.cos(radians), sin = Math.sin(radians);
    let drag;
    function preview(event, corner) {
      if (!drag || event.pointerId !== drag.pointer) return;
      event.stopPropagation();
      const dx = (event.clientX - drag.x) * slideWidth / drag.width;
      const dy = (event.clientY - drag.y) * slideHeight / drag.height;
      if (!corner) return { ...base, x: base.x + dx, y: base.y + dy };
      const [horizontal, vertical] = corner;
      let w = Math.max(.08, base.w + horizontal * (dx * cos + dy * sin));
      let h = Math.max(.08, base.h + vertical * (-dx * sin + dy * cos));
      if ((item.picture || event.shiftKey) && base.w > 0 && base.h > 0) {
        const scaleX = w / base.w, scaleY = h / base.h;
        const scale = Math.abs(scaleX - 1) > Math.abs(scaleY - 1) ? scaleX : scaleY;
        w = Math.max(scale, .08 / base.w, .08 / base.h) * base.w;
        h = w * base.h / base.w;
      }
      // Translate the centre by the rotated resize delta so the opposite corner stays fixed.
      const dw = w - base.w, dh = h - base.h;
      return { x: base.x + (horizontal * dw * cos - vertical * dh * sin - dw) / 2,
        y: base.y + (horizontal * dw * sin + vertical * dh * cos - dh) / 2, w, h };
    }
    function display({ x, y, w, h }) {
      const box = { left: x * 100 / slideWidth + '%', top: y * 100 / slideHeight + '%',
        width: w * 100 / slideWidth + '%', height: h * 100 / slideHeight + '%' };
      Object.assign(node.style, box);
      Object.assign(outline.style, box);
    }
    function bindHandle(handle, corner) {
      handle.onpointerdown = (event) => {
        if (!event.isPrimary || event.button !== 0 || drag) return;
        event.stopPropagation();
        const rect = canvas.getBoundingClientRect();
        drag = { pointer: event.pointerId, x: event.clientX, y: event.clientY, width: rect.width, height: rect.height };
        handle.setPointerCapture(event.pointerId);
      };
      handle.onpointermove = (event) => {
        const coords = preview(event, corner);
        if (coords) display(coords);
      };
      handle.onpointerup = (event) => {
        const coords = preview(event, corner);
        if (!coords) return;
        const moved = Math.hypot(event.clientX - drag.x, event.clientY - drag.y) >= 2;
        drag = undefined;
        display(base);
        if (moved) change(corner ? coords : { x: coords.x, y: coords.y }, item);
      };
      handle.onpointercancel = () => { drag = undefined; display(base); };
    }
    bindHandle(move);
    for (const [name, directions] of Object.entries({ nw: [-1, -1], ne: [1, -1], sw: [-1, 1], se: [1, 1] })) {
      const grip = create('span', outline, undefined, 'slide-resize-corner');
      grip.dataset.corner = name;
      grip.setAttribute('aria-hidden', 'true');
      bindHandle(grip, directions);
    }
  }

  function numberField(parent, label, value, action, options) {
    const row = create('div', parent, undefined, 'slide-editor-field');
    row.dataset.field = 'number';
    create('span', row, options.caption ?? label);
    const group = create('div', row, undefined, 'slide-number-control');
    const track = create('div', group, undefined, 'slide-number-track');
    const range = create('input', track);
    const exact = create('div', group, undefined, 'slide-number-value');
    const number = create('input', exact);
    if (options.unit) create('span', exact, options.unit).setAttribute('aria-hidden', 'true');
    const coarse = options.coarse;
    let current = value;
    range.type = 'range';
    range.min = String(coarse.min ?? options.min);
    range.max = String(coarse.max ?? options.max);
    range.step = String(coarse.step);
    range.setAttribute('aria-label', label);
    number.type = 'number';
    number.min = String(options.min);
    number.max = String(options.max);
    number.step = String(options.step);
    number.setAttribute('aria-label', label);
    if (options.placeholder) number.placeholder = options.placeholder;

    function syncTrack() {
      const min = Number(range.min), max = Number(range.max);
      const fraction = max > min ? (range.valueAsNumber - min) / (max - min) : 0;
      track.style.setProperty('--drag-progress', fraction * 100 + '%');
    }
    function reset() {
      number.value = current ?? '';
      range.value = current ?? coarse.start ?? range.min;
      syncTrack();
    }
    function finish(next) {
      if (next === current) return;
      if (action(next) === false) {
        reset();
        if (current !== undefined) options.preview?.(current);
      } else current = next;
    }
    reset();
    range.oninput = () => {
      number.value = range.value;
      syncTrack();
      options.preview?.(range.valueAsNumber);
    };
    range.onchange = () => {
      const focused = document.activeElement === range;
      finish(range.valueAsNumber);
      if (focused && !range.isConnected) {
        body.querySelector('input[type="range"][aria-label="' + CSS.escape(label) + '"]')?.focus({ preventScroll: true });
      }
    };
    range.onpointercancel = () => {
      reset();
      if (current !== undefined) options.preview?.(current);
    };
    number.onchange = () => {
      if (number.value === '' || !number.checkValidity()) { reset(); return; }
      range.value = number.value;
      syncTrack();
      finish(number.valueAsNumber);
    };
    number.onkeydown = (event) => { if (event.key === 'Enter') number.blur(); };
    return number;
  }

  function receiveColor(color) {
    const request = colorRequest;
    colorRequest = undefined;
    if (!request || request.slideId !== slide().id || request.objectId !== selected) return;
    if (color && /^#[\da-f]{6}$/i.test(color)) request.action(color);
    if (request.button.isConnected) request.button.focus({ preventScroll: true });
    else body.querySelector('button[data-color][aria-label="' + CSS.escape(request.label) + '"]')?.focus({ preventScroll: true });
  }

  function field(parent, label, type, value, action, options = {}) {
    if (type === 'number') return numberField(parent, label, value, action, options);
    if (type === 'color') {
      const row = create('div', parent, undefined, 'slide-editor-field');
      row.dataset.field = type;
      create('span', row, label);
      const button = control(row, label, () => {
        if (colorRequest) return;
        colorRequest = { action: (color) => {
          if (action(color) === false) return;
          button.style.setProperty('--picked-color', color);
          code.textContent = color.toUpperCase();
        }, button, label, slideId: slide().id, objectId: selected };
        report('slideColor', { label, value: code.textContent });
      });
      button.className = 'slide-color-control';
      button.setAttribute('aria-label', label);
      button.setAttribute('data-color', '');
      button.style.setProperty('--picked-color', value);
      button.textContent = '';
      const code = create('span', button, value.toUpperCase());
      return button;
    }
    const row = create('label', parent, undefined, 'slide-editor-field');
    row.dataset.field = type;
    create('span', row, label);
    const input = create(type === 'select' ? 'select' : 'input', row);
    if (type === 'select') {
      for (const [key, caption] of options.items) input.append(new Option(caption, key));
    } else input.type = type;
    if (type === 'checkbox') input.checked = !!value;
    else input.value = value ?? '';
    for (const key of ['placeholder', 'maxLength']) {
      if (options[key] !== undefined) input.setAttribute(key, String(options[key]));
    }
    input.onchange = () => action(type === 'checkbox' ? input.checked : input.value);
    return input;
  }

  function buttonRow(parent) { return create('div', parent, undefined, 'slide-editor-row'); }
  function fieldsGrid(parent, columns = 2) {
    const grid = create('div', parent, undefined, 'slide-fields-grid');
    grid.style.setProperty('--columns', columns);
    return grid;
  }
  function details(parent, label) {
    const node = create('details', parent);
    create('summary', node, label);
    return node;
  }
  function sectionFields(parent) { return create('div', parent, undefined, 'slide-editor-section'); }

  function requestAsset(kind, payload, target) {
    if (assetRequest || saving || locked) return;
    assetRequest = target;
    report('slideAsset', { kind, ...payload });
    refresh();
    status(kind === 'generate' ? strings.generating : strings.loadingImage);
  }

  async function receiveAsset(bytes, mime, message) {
    const target = assetRequest;
    assetRequest = undefined;
    if (!target) return;
    if (message || !bytes?.length) {
      refresh();
      status(message);
      return;
    }
    const source = URL.createObjectURL(new Blob([bytes], { type: mime }));
    try {
      const fitting = await imageFit(source, target.aspect, 'cover');
      if (candidate) URL.revokeObjectURL(candidate.source);
      candidate = { ...target, bytes, source, fitting };
      status();
      open('format');
    } catch (reason) {
      URL.revokeObjectURL(source);
      refresh();
      error(reason);
    }
  }

  function candidateControls(parent) {
    if (!candidate) return;
    const pending = candidate;
    const section = sectionFields(parent);
    const page = data.slides.findIndex((item) => item.id === pending.slideId);
    const preview = create('div', section, undefined, 'slide-asset-preview');
    preview.style.aspectRatio = String(pending.aspect);
    drawPicture(preview, { source: pending.source, crop: { l: 0, r: 0, t: 0, b: 0, ...pending.fitting.crop },
      inset: { l: 0, r: 0, t: 0, b: 0 } });
    const controls = buttonRow(section);
    labeledControl(controls, strings.applyImage.replace('{0}', page + 1), () => {
      candidate = undefined;
      URL.revokeObjectURL(pending.source);
      if (pending.id) {
        const item = data.slides[page].shapes.find((object) => object.id === pending.id);
        change({ data: pending.bytes, ...pending.fitting }, item, page);
      } else background({ type: 'image', data: pending.bytes, crop: pending.fitting.crop }, page);
    }, 'check').className = 'slide-primary-action';
    control(controls, labels.cancel, () => { candidate = undefined; URL.revokeObjectURL(pending.source); refresh(); });
  }

  function assetControls(parent, item) {
    const target = { slideId: slide().id, id: item?.id, aspect: item ? item.w * data.width / (item.h * data.height) : data.width / data.height };
    const row = buttonRow(parent);
    labeledControl(row, strings.chooseImage, () => requestAsset('pick', {}, target), 'image').disabled = !!assetRequest;
    const paths = view.imagePaths();
    if (paths.length) {
      field(parent, strings.workspaceImage, 'select', '', (path) => {
        if (path) requestAsset('workspace', { path }, target);
      }, { items: [['', strings.chooseImage], ...paths.map((path) => [path, path])] }).disabled = !!assetRequest;
    }
    if (!item) {
      const group = details(parent, strings.generate);
      const input = create('textarea', group);
      input.rows = 2;
      input.maxLength = 2000;
      input.placeholder = strings.imagePrompt;
      input.setAttribute('aria-label', strings.imagePrompt);
      const generate = labeledControl(group, strings.generate, () => {
        if (input.value.trim()) requestAsset('generate', { prompt: input.value.trim(), aspect: target.aspect }, target);
      }, 'submit');
      generate.className = 'slide-primary-action';
      generate.disabled = true;
      input.oninput = () => { generate.disabled = !!assetRequest || !input.value.trim(); };
    }
  }

  function backgroundFields() {
    const current = slide().background;
    const color = current.type === 'solid' ? current.color : '#ffffff';
    const type = create('div', body, undefined, 'slide-segmented');
    type.setAttribute('role', 'group');
    type.setAttribute('aria-label', strings.fill);
    const fields = sectionFields(body);
    for (const [key, label] of [['solid', strings.solid], ['gradient', strings.gradient], ['image', labels.kinds.image]]) {
      const button = control(type, label, () => show(key));
      button.dataset.fill = key;
    }
    function show(kind) {
      for (const button of type.children) button.setAttribute('aria-pressed', String(button.dataset.fill === kind));
      fields.replaceChildren();
      if (kind === 'solid') {
        field(fields, strings.color, 'color', hex(color), background);
        const themes = Object.entries(data.theme || {}).filter(([key, value]) => ['background', 'text', 'muted', 'accent', 'accent2'].includes(key) && /^[\da-f]{6}$/i.test(value));
        if (themes.length) {
          const palette = buttonRow(fields);
          palette.classList.add('slide-theme-palette');
          for (const [key, value] of themes) {
            const swatch = control(palette, strings.color + ' #' + value, () => background(key));
            swatch.className = 'slide-color-swatch';
            swatch.textContent = '';
            swatch.setAttribute('aria-label', strings.color + ' #' + value);
            swatch.title = '#' + value;
            swatch.style.setProperty('--swatch', '#' + value);
          }
        }
      } else if (kind === 'gradient') {
        const gradient = { type: 'gradient', start: current.stops?.[0]?.color || color,
          end: current.stops?.at(-1)?.color || '#8cabc8', angle: current.angle || 0 };
        const preview = create('div', fields, undefined, 'slide-gradient-sample');
        const draw = () => { preview.style.backgroundImage = 'linear-gradient(' + (gradient.angle + 90) + 'deg, ' + gradient.start + ', ' + gradient.end + ')'; };
        const changeGradient = (key, value) => { gradient[key] = value; draw(); };
        draw();
        const colors = fieldsGrid(fields);
        field(colors, strings.startColor, 'color', hex(gradient.start), (value) => changeGradient('start', value));
        field(colors, strings.endColor, 'color', hex(gradient.end), (value) => changeGradient('end', value));
        const angle = (value) => changeGradient('angle', value);
        field(fields, strings.angle, 'number', round(gradient.angle), angle,
          { min: 0, max: 360, step: 0.01, unit: '°', coarse: { step: 15 }, preview: angle });
        control(fields, strings.apply, () => background(gradient)).className = 'slide-primary-action';
      } else assetControls(fields);
    }
    show(current.type);
    labeledControl(body, strings.resetBackground, () => background(null), 'reset').className = 'slide-quiet-action';
  }

  function geometryFields(item) {
    const parent = details(body, strings.position);
    parent.dataset.defaultOpen = String(!!item.chart || !!item.table);
    const geometry = fieldsGrid(parent);
    function preview(key, value) {
      const node = selectionNode();
      if (!node) return;
      const outline = canvas.querySelector('.slide-edit-outline');
      const property = { x: 'left', y: 'top', w: 'width', h: 'height', rotate: 'transform' }[key];
      const scale = key === 'x' || key === 'w' ? data.width : data.height;
      const visual = key === 'rotate' ? 'rotate(' + value + 'deg)' : (value * EMU * 100 / scale) + '%';
      node.style[property] = visual;
      if (outline) outline.style[property] = visual;
    }
    for (const [key, scale] of [['x', data.width], ['y', data.height], ['w', data.width], ['h', data.height]]) {
      const position = key === 'x' || key === 'y';
      const current = round(item[key] * scale / EMU);
      const fieldMin = position ? -56 : 0.01;
      field(geometry, strings[key], 'number', current, (value) => change({ [key]: value }), {
        min: fieldMin, max: 112, step: 0.01, unit: 'in',
        caption: { x: 'X', y: 'Y', w: strings.width, h: strings.height }[key],
        coarse: { min: position ? Math.max(fieldMin, Math.min(0, Math.floor(current))) : Math.min(.25, Math.max(.01, current)),
          max: Math.min(112, Math.max(Math.ceil(scale / EMU), Math.ceil(current))), step: .25 },
        preview: (value) => preview(key, value)
      });
    }
    if (!item.chart && !item.table) field(parent, strings.angle, 'number', round(item.rotation), (rotate) => change({ rotate }),
      { min: -360, max: 360, step: 0.01, unit: '°', coarse: { min: Math.min(0, item.rotation), max: 360, step: 15 },
        preview: (angle) => preview('rotate', angle) });
    const align = details(parent, strings.alignToSlide);
    for (const [key, space, scale, names] of [
      ['x', 1 - item.w, data.width, ['left', 'center', 'right']],
      ['y', 1 - item.h, data.height, ['top', 'middle', 'bottom']]
    ]) {
      const row = buttonRow(align);
      names.forEach((name, index) => control(row, strings[name], () => change({ [key]: index * space * scale / (2 * EMU) })));
    }
  }

  function paintFields(item) {
    const parent = item.paragraphs.length ? details(body, strings.fill) : sectionFields(body);
    const fillFields = fieldsGrid(parent);
    field(fillFields, strings.fill, 'color', hex(item.background), (fill) => change({ fill, fillOpacity: item.fillOpacity }));
    if (item.background) field(fillFields, strings.opacity, 'number', round(item.fillOpacity), (fillOpacity) => change({ fillOpacity }), {
      min: 0, max: 100, step: 0.01, coarse: { step: 5 }, preview: (value) => {
        const node = selectionNode();
        const vector = node?.querySelector('svg > :first-child');
        if (vector) vector.setAttribute('fill-opacity', String(value / 100));
        else if (node) node.style.backgroundColor = item.background + Math.round(value * 255 / 100).toString(16).padStart(2, '0');
      }
    });
    const row = buttonRow(parent);
    if (item.background) control(row, strings.noFill, () => change({ fill: 'none' }));
    else control(row, strings.solid, () => change({ fill: data.theme?.accent ? 'accent' : '#000000' }));
    const border = details(parent, strings.border);
    const strokeFields = fieldsGrid(border);
    field(strokeFields, strings.color, 'color', hex(item.stroke), (stroke) => change({ stroke }));
    field(strokeFields, strings.width, 'number', round(item.strokeWidth / 12700), (strokeWidth) => change({ strokeWidth }),
      { min: 0, max: 30, step: 0.01, unit: 'pt', coarse: { step: 1 } });
    control(border, strings.noFill, () => change({ stroke: 'none' })).disabled = !item.stroke;
    if (['rect', 'roundRect'].includes(item.preset)) {
      field(parent, strings.corners, 'checkbox', item.preset === 'roundRect', (round) => change({ shape: round ? 'roundRect' : 'rect' }));
    }
    field(parent, strings.shadow, 'checkbox', item.shadow, (shadow) => change({ shadow }));
  }

  function textFields(item) {
    const original = textOf(item);
    const content = sectionFields(body);
    const editor = create('textarea', content);
    editor.setAttribute('aria-label', labels.kinds.text);
    editor.rows = 2;
    editor.maxLength = 5000;
    editor.value = original;
    const applyText = labeledControl(content, strings.applyText, () => change({ text: editor.value }), 'check');
    applyText.className = 'slide-primary-action';
    applyText.hidden = true;
    editor.oninput = () => { applyText.hidden = !editor.value.trim() || editor.value === original; };
    editor.onkeydown = (event) => {
      if (!(event.ctrlKey || event.metaKey)) return;
      if (event.key === 'Enter' && !applyText.hidden) {
        event.preventDefault();
        applyText.click();
      }
      if (event.key.toLowerCase() === 's') {
        event.preventDefault();
        if (!applyText.hidden) { status(strings.applyTextFirst); return; }
        save();
      }
    };
    let selection;
    function rememberRange() {
      const start = editor.selectionStart, end = editor.selectionEnd;
      selection = editor.value === original && end > start ? { start, end } : undefined;
    }
    editor.onselect = editor.onblur = rememberRange;
    function style(changes) {
      if (editor.value !== original) { status(strings.applyTextFirst); return false; }
      return change(selection ? { ...changes, textRange: selection } : changes);
    }
    const runs = item.paragraphs.flatMap((paragraph) => paragraph.runs.filter((run) => run.text.trim()));
    const common = (key) => runs.every((run) => run[key] === runs[0]?.[key]) ? runs[0]?.[key] : undefined;
    const typography = sectionFields(body);
    const metrics = fieldsGrid(typography);
    field(metrics, strings.font, 'text', common('font'), (fontFace) => { if (fontFace.trim()) style({ fontFace }); }, { maxLength: 100, placeholder: strings.mixed });
    const size = common('size');
    field(metrics, strings.fontSize, 'number', size, (fontSize) => style({ fontSize }),
      { min: 4, max: 300, step: 0.01, unit: 'pt', placeholder: strings.mixed,
        coarse: { max: Math.max(96, Math.ceil(size || 0)), start: 24, step: 2 } });
    field(typography, strings.color, 'color', hex(common('color')), (color) => style({ color }));
    const commands = create('div', typography, undefined, 'slide-text-commands');
    const emphases = create('div', commands, undefined, 'slide-segmented');
    for (const key of ['bold', 'italic']) {
      const button = control(emphases, strings[key], () => style({ [key]: !common(key) }), key);
      button.setAttribute('aria-pressed', String(common(key) ?? 'mixed'));
    }
    const alignment = create('div', commands, undefined, 'slide-segmented');
    alignment.setAttribute('role', 'group');
    alignment.setAttribute('aria-label', strings.align);
    const value = { l: 'left', ctr: 'center', r: 'right' }[item.paragraphs[0].align] || 'left';
    for (const key of ['left', 'center', 'right']) control(alignment, strings[key], () => change({ align: key }), key)
      .setAttribute('aria-pressed', String(key === value));
  }

  function pictureFields(item) {
    assetControls(sectionFields(body), item);
    if (!item.photo) return;
    const row = buttonRow(body);
    const page = active();
    for (const fit of ['cover', 'contain', 'stretch']) {
      control(row, strings[fit], async () => {
        try {
          const geometry = await imageFit(item.photo.source, item.w * data.width / (item.h * data.height), fit);
          if (data.slides[page].shapes.includes(item)) change(geometry, item, page);
        } catch (reason) { error(reason); }
      });
    }
    control(row, strings.restoreRatio, async () => {
      try {
        const ratio = await imageAspect(item.photo.source);
        if (!data.slides[page].shapes.includes(item)) return;
        const oldWidth = item.w * data.width / EMU, oldHeight = item.h * data.height / EMU;
        const w = Math.min(oldWidth, oldHeight * ratio), h = w / ratio;
        change({ x: item.x * data.width / EMU + (oldWidth - w) / 2,
          y: item.y * data.height / EMU + (oldHeight - h) / 2, w, h, crop: {}, inset: {} }, item, page);
      } catch (reason) { error(reason); }
    });
    const parent = details(body, strings.crop);
    const fields = fieldsGrid(parent);
    const crop = { ...item.photo.crop };
    for (const [key, label] of [['l', 'left'], ['t', 'top'], ['r', 'right'], ['b', 'bottom']]) {
      field(fields, strings[label], 'number', round(crop[key]), (n) => { crop[key] = n; },
        { min: 0, max: 99, step: 0.01, coarse: { step: 5 } });
    }
    control(parent, strings.apply, () => change({ crop }));
  }

  function renderFormat() {
    const item = shape();
    heading.textContent = item ? inspectorTitle(item) : strings.background;
    heading.title = heading.textContent;
    typeIcon.replaceChildren(slideIcon(objectIcon(item)));
    layerButton.hidden = !slide().shapes.length;
    layerButton.setAttribute('aria-expanded', String(showLayers));
    backgroundButton.hidden = !item;
    if (showLayers) {
      const layers = create('div', body, undefined, 'slide-layer-list');
      layers.id = 'slide-layer-list';
      layerButton.setAttribute('aria-controls', layers.id);
      for (const object of [...slide().shapes].reverse()) {
        const button = labeledControl(layers, title(object), () => { showLayers = false; select(object.id); layerButton.focus(); }, objectIcon(object));
        button.setAttribute('aria-pressed', String(object.id === item?.id));
      }
    } else {
      layerButton.removeAttribute('aria-controls');
    }
    candidateControls(body);
    if (!item) { backgroundFields(); return; }
    if (item.picture) pictureFields(item);
    else if (!item.chart && !item.table) {
      if (item.paragraphs.length) textFields(item);
      paintFields(item);
    }
    geometryFields(item);
  }

  function locate(entry) {
    const page = data.slides.findIndex((candidate) => candidate.id === entry.slideId);
    if (page === -1) return undefined;
    const item = data.slides[page].shapes.find((object) => object.id === entry.objectId);
    return { page, item, missing: !!entry.objectId && !item };
  }

  function focusComment(entry) {
    const target = locate(entry);
    if (!target) return;
    navigate(target.page);
    selected = target.item?.id;
    highlightBounds = entry.bounds;
    highlighted = target.missing ? undefined : entry.id;
    refresh();
    Array.from(body.querySelectorAll('[data-comment-id]')).find((node) => node.dataset.commentId === entry.id)?.focus({ preventScroll: true });
  }

  function drawPins() {
    const frame = canvas.parentElement;
    frame.querySelectorAll('.slide-review-pin').forEach((pin) => pin.remove());
    if (locked) return;
    const groups = new Map();
    for (const entry of comments) {
      if (entry.slideId !== slide().id || entry.resolved) continue;
      const { item, missing } = locate(entry);
      if (missing) continue;
      const anchor = item || entry.bounds;
      const key = anchor ? Math.round(anchor.x * 10) + ':' + Math.round(anchor.y * 10) : 'slide';
      if (!groups.has(key)) groups.set(key, { anchor, entries: [] });
      groups.get(key).entries.push(entry);
    }
    for (const { anchor, entries: group } of groups.values()) {
      const pin = control(frame, strings.comments + ' (' + group.length + ')', () => {
        open('comments');
        focusComment(group[0]);
      }, 'annotate');
      pin.className = 'slide-review-pin';
      if (group.length > 1) create('span', pin, String(group.length));
      if (!anchor) continue;
      const pinCoordinate = (fraction) => 'clamp(0px, ' + fraction * 100 + '%, calc(100% - var(--tool-size)))';
      pin.style.left = pinCoordinate(anchor.x);
      pin.style.top = pinCoordinate(anchor.y);
      pin.style.right = 'auto';
    }
  }

  function addComment(target, text) {
    const id = Array.from(crypto.getRandomValues(new Uint8Array(16)), (value) => value.toString(16).padStart(2, '0')).join('');
    const entry = { id, slideId: target.slideId || slide().id, objectId: target.objectId,
      bounds: target.objectId ? undefined : target.bounds, comment: text, resolved: false };
    commit({ comments: [...comments, entry] });
  }

  function send() {
    const items = comments.filter((comment) => queued.has(comment.id) && !comment.resolved)
      .flatMap((comment) => {
        const target = locate(comment);
        if (!target || target.missing) return [];
        const { item, page } = target;
        const pageLabel = labels.page.replace('{0}', page + 1);
        return [{ comment: comment.comment, target: { kind: 'slide', slide: page + 1, objectId: item?.id,
          elementId: item?.label, excerpt: item ? (item.alt || textOf(item)).slice(0, 1000) : undefined,
          bounds: comment.bounds, location: (item ? pageLabel + ' · ' + title(item) : pageLabel).slice(0, 1000) } }];
      });
    if (!items.length) return;
    pendingBatch = items;
    updateQueueAction();
    report('slideCommentBatch', {});
  }

  let pendingBatch;
  function queueComments() { save(() => send()); }
  function acknowledgeBatch(message) {
    pendingBatch = undefined;
    if (!message) queued.clear();
    refresh();
    status(message || strings.queued);
  }

  function renderComments() {
    heading.textContent = strings.comments;
    heading.removeAttribute('title');
    typeIcon.replaceChildren(slideIcon('annotate'));
    layerButton.hidden = backgroundButton.hidden = true;
    const row = create('div', body, undefined, 'slide-comment-create');
    labeledControl(row, selected ? strings.addComment : strings.addPageComment, () => commentTarget(selected), 'plus')
      .className = 'slide-add-comment';
    const area = control(row, strings.areaComment, () => areaMode(), 'place');
    area.setAttribute('aria-pressed', String(selectingArea));
    const visible = comments.filter((comment) => comment.slideId === slide().id && (!selected || comment.objectId === selected))
      .sort((a, b) => Number(a.resolved) - Number(b.resolved));
    if (!visible.length) create('p', body, strings.noComments, 'slide-editor-empty');
    for (const entry of visible) {
      const article = create('article', body, undefined, 'slide-editor-comment');
      article.toggleAttribute('data-resolved', entry.resolved);
      const target = locate(entry);
      const page = target ? labels.page.replace('{0}', target.page + 1) : strings.missingPage;
      const name = target?.item ? page + ' · ' + inspectorTitle(target.item) : target?.missing ? page + ' · ' + strings.missingElement : page;
      const targetRow = create('div', article, undefined, 'slide-comment-target');
      const link = labeledControl(targetRow, name, () => focusComment(entry), target?.item ? objectIcon(target.item) : 'background');
      link.className = 'slide-comment-jump';
      link.dataset.commentId = entry.id;
      link.disabled = !target;
      if (highlighted === entry.id) link.setAttribute('aria-current', 'true');
      if (target && !target.missing && !entry.resolved) {
        const checkbox = field(targetRow, strings.queueComment, 'checkbox', queued.has(entry.id), (checked) => {
          if (checked) queued.add(entry.id);
          else queued.delete(entry.id);
          updateQueueAction();
        });
        checkbox.setAttribute('aria-label', strings.queueComment);
      }
      const message = create('p', article, entry.comment);
      const actions = create('div', article, undefined, 'slide-comment-actions');
      control(actions, entry.resolved ? strings.reopen : strings.resolve, () => {
        queued.delete(entry.id);
        commit({ comments: comments.map((item) => item === entry ? { ...item, resolved: !item.resolved } : item) });
      }, entry.resolved ? 'reset' : 'check');
      control(actions, strings.edit, () => {
        const input = create('textarea', article);
        input.value = entry.comment;
        input.maxLength = 2000;
        input.setAttribute('aria-label', strings.edit);
        const editActions = buttonRow(article);
        control(editActions, strings.apply, () => {
          if (input.value.trim()) commit({ comments: comments.map((item) => item === entry ? { ...item, comment: input.value.trim() } : item) });
        });
        control(editActions, labels.cancel, () => refresh());
        actions.hidden = true;
        message.hidden = true;
        input.focus();
      }, 'edit');
      control(actions, strings.delete, () => {
        queued.delete(entry.id);
        commit({ comments: comments.filter((item) => item !== entry) });
      }, 'delete').className = 'slide-delete-comment';
    }
  }

  function refresh() {
    signal();
    drawSelection();
    drawPins();
    const caption = readOnly ? strings.saveCopy : strings.save;
    saveButton.title = saveButton.dataset.tip = caption;
    saveButton.setAttribute('aria-label', caption);
    saveLabel.textContent = caption;
    if (!section) return;
    const contextKey = section + ':' + slide().id + ':' + (selected || '');
    const sameContext = previousContext === contextKey;
    previousContext = contextKey;
    const scroll = sameContext ? body.scrollTop : 0;
    const expanded = new Map(Array.from(body.querySelectorAll('details'), (node) => [node.firstElementChild.textContent, node.open]));
    body.replaceChildren();
    if (section === 'format') renderFormat();
    else renderComments();
    for (const group of body.querySelectorAll('details')) {
      const previous = sameContext ? expanded.get(group.firstElementChild.textContent) : undefined;
      group.open = previous ?? group.dataset.defaultOpen === 'true';
    }
    body.inert = locked || !!saving;
    body.scrollTop = scroll;
    closeButton.disabled = locked;
    actions.inert = locked || !!saving;
  }

  workbench.onkeydown = (event) => {
    if (locked || event.defaultPrevented) return;
    if ((event.ctrlKey || event.metaKey) && event.key.toLowerCase() === 's') {
      event.preventDefault();
      if (event.target instanceof HTMLInputElement) event.target.blur();
      save();
      return;
    }
    if (event.target.closest('textarea,input,select')) return;
    if (event.key === 'Escape') {
      if (selected) select(undefined);
      else if (section) closeButton.click();
      return;
    }
    const directions = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] };
    if (section === 'format' && selectionNode() === event.target && Object.hasOwn(directions, event.key)) {
      event.preventDefault();
      const item = shape(), step = event.shiftKey ? .2 : .02;
      const [dx, dy] = directions[event.key];
      change({ x: item.x * data.width / EMU + dx * step, y: item.y * data.height / EMU + dy * step }, item);
      selectionNode()?.focus({ preventScroll: true });
      return;
    }
    if ((event.ctrlKey || event.metaKey) && event.key.toLowerCase() === 'z') {
      event.preventDefault();
      step(event.shiftKey ? 1 : -1);
    }
  };
  open(undefined);
  return { select, refresh, saveChunk, acknowledgeSave, receiveAsset, addComment, acknowledgeBatch,
    getBatch: () => pendingBatch,
    canComment: () => {
      if (comments.length < 500) return true;
      error(strings.commentLimit);
      return false;
    },
    showComments: () => open('comments'),
    objectTitle: (id) => {
      const item = slide().shapes.find((candidate) => candidate.id === id);
      return item ? inspectorTitle(item) : undefined;
    },
    receiveColor,
    focusToolbar: () => (section === 'comments' ? commentsButton : formatButton).focus({ preventScroll: true }),
    setAreaMode: (value) => {
      selectingArea = value;
      if (value) select(undefined);
      else refresh();
    },
    changePage: () => { selected = highlighted = highlightBounds = undefined; refresh(); },
    setLock: (value) => { locked = value; tools.inert = value; refresh(); } };
}
