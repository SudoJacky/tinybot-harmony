import { editPptxEntries } from './presentation.mjs';
import { readPptxPreview, readPptxSlideIds } from './preview.mjs';
import { zip } from './package.mjs';
import { presetKey, slideIcon } from './slide-controls.mjs';
import { draftMatch, placeSlidePins, reviewDrafts, reviewLayout } from './slide-review.mjs';
import { cropModel, dragCrop, trimPicture } from './slide-picture-crop.mjs';
import { initialDraftBounds } from './slide-draft.mjs';
import { slideTextPatch } from './slide-elements.mjs';
import { buildInlineText, showFormatSelection } from './slide-inline-text.mjs';
import { alignments, borderPatterns, fontPicker, fontSizeInput, formatPanels, formatToolbar, positionFormatTools, setSwatch, textAlign, textScope, textStyles } from './slide-format-tools.mjs';
import { animateSlideChange, moveLiquidIndicator, revealSlideSurface } from './slide-motion.mjs';
import { buildNumberAdjustment } from './slide-number-adjustment.mjs';
import { DEFAULT_SHADOW, gradientImage, slideShadow } from './slide-appearance.mjs';
import { bindObjectHandles, copyPosition } from './slide-object-controls.mjs';
import { editSlideData } from './slide-data-editor.mjs';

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

function releaseSlideMedia(slide) {
  if (slide.background.type === 'image') URL.revokeObjectURL(slide.background.source);
  for (const item of slide.shapes) if (item.image) URL.revokeObjectURL(item.image);
}

function compactEdits(sequence) {
  const seen = new Set();
  const edits = [];
  for (const { edit } of [...sequence].reverse()) {
    if (!edit) continue;
    if (Object.hasOwn(edit, 'background')) {
      const key = 'background:' + edit.slideId;
      if (seen.has(key)) continue;
      seen.add(key);
    } else if (edit.changes?.duplicate) {
      // The copy needs the picture as it was at this point in the timeline.
      seen.delete(edit.slideId + ':' + edit.objectId);
    } else if (edit.changes?.data) {
      const key = edit.slideId + ':' + edit.objectId;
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

export function drawPicture(parent, picture, onError) {
  const { source, crop, inset } = picture;
  const frame = create('div', parent, undefined, 'slide-picture');
  Object.assign(frame.style, { left: inset.l + '%', top: inset.t + '%', right: inset.r + '%', bottom: inset.b + '%' });
  const image = create('img', frame);
  image.addEventListener('error', () => {
    if (!frame.isConnected) return;
    frame.remove();
    onError();
  }, { once: true });
  image.src = source;
  image.alt = '';
  positionPicture(image, crop);
}

function positionPicture(image, crop) {
  const width = Math.max(.001, 100 - crop.l - crop.r), height = Math.max(.001, 100 - crop.t - crop.b);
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
  const ratio = await imageAspect(source) / aspect;
  const horizontal = ratio > 1;
  const size = (1 - Math.min(ratio, 1 / ratio)) * 50;
  const lr = { l: size, r: size }, tb = { t: size, b: size };
  return fit === 'cover' ? { crop: horizontal ? lr : tb, inset: {} } : { crop: {}, inset: horizontal ? tb : lr };
}

export function buildSlideEditor(view) {
  const { base, data, labels, toolbar, workbench, canvas, repaint, updatePages, active, navigate, report, commentTarget, areaMode } = view;
  const strings = labels.editor;
  const tools = create('div', toolbar, undefined, 'slide-editor-tools');
  const panel = create('section', workbench, undefined, 'slide-editor-panel');
  panel.id = 'slide-editor-panel';
  const header = create('header', panel);
  const context = create('div', header, undefined, 'slide-inspector-context');
  const typeIcon = create('span', context, undefined, 'slide-inspector-type');
  const heading = create('h2', context);
  heading.tabIndex = -1;
  const scope = create('div', header, undefined, 'slide-switch slide-review-scope');
  scope.setAttribute('role', 'group');
  scope.setAttribute('aria-label', strings.scope);
  const scopeIndicator = create('span', scope, undefined, 'slide-switch-indicator');
  const pageScope = control(scope, strings.thisPage, () => switchScope(false));
  const deckScope = control(scope, strings.wholeDeck, () => switchScope(true));
  const actions = create('div', header, undefined, 'slide-inspector-actions');
  const notice = create('div', panel, undefined, 'slide-editor-status');
  notice.setAttribute('role', 'status');
  notice.hidden = true;
  const body = create('div', panel, undefined, 'slide-editor-fields');
  body.addEventListener('focusout', () => { if (assetRequest?.ready) queueMicrotask(applyReadyAsset); });
  const footer = create('footer', panel);
  const quick = create('div', canvas.closest('.stage'), undefined, 'slide-selection-tools');
  quick.hidden = true;
  const starter = create('div', quick.parentElement, undefined, 'slide-starter');
  labeledControl(starter, strings.writeTitle, () => insert('text', active(), 'title'), 'text');
  labeledControl(starter, strings.composePage, (event) => view.composePage(event.currentTarget), 'generate');
  starter.hidden = true;
  const contextMenu = view.desktop ? create('div', workbench, undefined, 'slide-object-menu') : undefined;
  if (contextMenu) {
    contextMenu.setAttribute('popover', 'auto');
    contextMenu.setAttribute('role', 'menu');
  }
  let objectHandles;
  let suppressSlideClick = false;
  canvas.addEventListener('pointerdown', () => { suppressSlideClick = false; }, true);
  canvas.addEventListener('click', (event) => {
    if (!suppressSlideClick || event.detail === 0) return;
    suppressSlideClick = false;
    event.stopImmediatePropagation();
  }, true);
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
  const pictureFitRequests = new WeakMap();
  let backgroundDraft;
  let promptOpenFor;
  const backgroundDrafts = new Map();
  let nextElement = 1;
  const queued = new Set();
  let remaining = 20;
  let wholeDeck = false;
  let deckFilter = 'open';
  let pendingBatch;
  let currentDrafts = [];
  let outdated = [];
  let revisionResult;
  let showDirty = false;
  let entries = base.entries;
  let comments = data.comments;
  const initialComments = data.comments;
  const pageCommentDrafts = new Map();
  let selectingArea = false;
  let showLayers = false;
  let previousContext;
  let colorRequest;
  let detailRange;
  let quickContext;
  let adjustmentDraft;
  let editingData = false;
  let dataDirty = false;
  const adjustment = buildNumberAdjustment({
    parent: workbench.parentElement, panel, frame: canvas.parentElement, strings, cancelLabel: labels.cancel, create, control,
    onClose: () => {
      if (adjustmentDraft) releaseSlideMedia(adjustmentDraft);
      adjustmentDraft = undefined;
      if (assetRequest?.ready) queueMicrotask(applyReadyAsset);
    }
  });

  const formatButton = control(tools, strings.format, (event) => toggle('format', event.detail === 0), 'format');
  const commentsButton = control(tools, strings.comments, (event) => toggle('comments', event.detail === 0), 'annotate');
  const quickSave = control(tools, strings.save, () => save(), 'save');
  const quickHistory = create('div', view.desktop ? tools : toolbar.querySelector('.slide-navigation'), undefined, 'slide-quick-history');
  const quickUndo = control(quickHistory, strings.undo, () => step(-1), 'undo');
  const quickRedo = control(quickHistory, strings.redo, () => step(1), 'redo');
  quickUndo.setAttribute('aria-keyshortcuts', 'Control+Z');
  quickRedo.setAttribute('aria-keyshortcuts', 'Control+Y Control+Shift+Z');
  const layerButton = control(actions, strings.layers, (event) => {
    if (!inline.finish()) return;
    discardBackground();
    showLayers = !showLayers;
    refresh();
    if (showLayers && event.detail === 0) {
      (body.querySelector('[aria-current="true"]') || body.querySelector('button'))?.focus();
    }
  }, 'layers');
  const backgroundButton = control(actions, strings.background, () => select(undefined), 'background');
  const areaButton = control(actions, strings.areaComment, () => areaMode(), 'place');
  const inspectButton = control(actions, strings.inspectLayout, inspectLayout, 'checkLayout');
  const reviewUi = { create, control, labels };
  const draftBar = control(toolbar, strings.draftCheck, () => save(checkDrafts), 'sync');
  draftBar.className = 'slide-draft-warning';
  const draftLabel = create('span', draftBar);
  const draftAction = create('strong', draftBar);
  toolbar.after(draftBar);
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
  const quickCommands = create('div', quick, undefined, 'slide-format-commands');
  const quickPanels = formatPanels(quick, positionQuickTools);
  const quickEdit = control(quickCommands, strings.editText, () => editText(selected), 'edit');
  const quickData = labeledControl(quickCommands, strings.editData, () => editData(shape()), 'table');
  quickData.className = 'slide-edit-data';
  const quickStyle = control(quickCommands, strings.textStyle, undefined, 'textStyle');
  const quickCrop = control(quickCommands, strings.cropPicture, openCrop, 'crop');
  const quickTextColor = quickColor(quickCommands, strings.textColor, (item) => {
    const colors = new Set(item.paragraphs.flatMap((paragraph) => paragraph.runs.map((run) => run.color)));
    return colors.size === 1 ? [...colors][0] : undefined;
  }, (color) => ({ color }));
  const quickFill = control(quickCommands, strings.fill, undefined, 'fill');
  const quickBorder = control(quickCommands, strings.border, undefined, 'border');
  quickFill.classList.add('slide-format-glyph');
  quickBorder.classList.add('slide-format-glyph');
  const quickTextAlign = control(quickCommands, strings.align, undefined, 'left');
  const quickShapeAlign = control(quickCommands, strings.alignToSlide, undefined, 'left');
  const quickFormat = control(quickCommands, strings.moreFormat, showFormatDetails, 'more');
  quickFormat.setAttribute('aria-controls', panel.id);
  control(quickCommands, strings.addComment, () => commentTarget(selected), 'annotate');
  const updateQuickNavigation = formatToolbar(quickCommands, strings.formatSelection);
  const textRow = create('div', quick, undefined, 'slide-format-pane slide-object-typography');
  quickStyle.onclick = quickPanels.add(quickStyle, textRow, 'object-text-style');
  const quickSize = fontSizeInput(textRow, strings.fontSize, create);
  let quickSizeGroup;
  quickSize.onfocus = () => { quickSizeGroup = {}; };
  quickSize.oninput = () => {
    if (quickSize.value && quickSize.validity.valid) change({ fontSize: quickSize.valueAsNumber }, shape(), active(), quickSizeGroup);
  };
  quickSize.onblur = () => { if (shape()) drawSelection(); };
  const quickFace = fontPicker(textRow, strings.font, create, (fontFace) => change({ fontFace }));
  const quickToggles = create('div', textRow, undefined, 'slide-format-options');
  const quickEmphasis = textStyles.map((key) => {
    const button = control(quickToggles, strings[key], () => change({ [key]: button.getAttribute('aria-pressed') !== 'true' }), key);
    return [key, button];
  });
  const fillRow = create('div', quick, undefined, 'slide-format-pane');
  quickFill.onclick = quickPanels.add(quickFill, fillRow, 'shape-fill-options');
  const fillSwatch = quickColor(fillRow, strings.fillColor, (item) => item.background, (fill, item) => ({ fill, fillOpacity: item.fillOpacity }));
  const clearFill = control(fillRow, strings.noFill, () => change({ fill: 'none' }));
  const borderRow = create('div', quick, undefined, 'slide-format-pane');
  quickBorder.onclick = quickPanels.add(quickBorder, borderRow, 'shape-border-options');
  const strokeSwatch = quickColor(borderRow, strings.borderColor, (item) => item.stroke, (stroke, item) => withStroke(item, { stroke }));
  const dash = create('select', borderRow, undefined, 'slide-border-pattern');
  dash.setAttribute('aria-label', strings.borderStyle);
  dash.append(new Option(strings.borderStyle, ''));
  dash.firstElementChild.disabled = true;
  for (const pattern of borderPatterns) dash.append(new Option(pattern === 'solid' ? strings.solidLine : strings[pattern], pattern));
  dash.onchange = () => change(withStroke(shape(), { strokeDash: dash.value }));
  const clearStroke = control(borderRow, strings.noBorder, () => change({ stroke: 'none' }), 'close');
  const quickTextAlignment = create('div', quick, undefined, 'slide-format-pane slide-format-options');
  quickTextAlign.onclick = quickPanels.add(quickTextAlign, quickTextAlignment, 'object-text-alignment');
  const textAlignmentCommands = alignments.map((key) => [key, control(quickTextAlignment, strings[key], () => change({ align: key }), key)]);
  const quickShapeAlignment = create('div', quick, undefined, 'slide-format-pane slide-format-options');
  quickShapeAlign.onclick = quickPanels.add(quickShapeAlign, quickShapeAlignment, 'shape-alignment');
  for (const [axis, keys] of [['x', ['left', 'center', 'right']], ['y', ['top', 'middle', 'bottom']]]) {
    keys.forEach((key, index) => control(quickShapeAlignment, strings[key], () => alignObject(axis, index), key));
  }
  // Position against the final canvas geometry, before its zoom animation starts.
  view.zoom.selected = shape;
  view.zoom.onchange = positionQuickTools;
  window.visualViewport?.addEventListener('resize', positionQuickTools);
  window.visualViewport?.addEventListener('scroll', positionQuickTools);
  document.addEventListener('pointerdown', ({ target }) => { if (!quick.contains(target)) quickPanels.close(); });
  for (const trigger of [formatButton, commentsButton]) trigger.setAttribute('aria-controls', panel.id);
  const inline = buildInlineText({ canvas, strings, create, control, change: (changes, group) => change(changes, shape(), active(), group), signal, select, selectionNode,
    chooseColor, more: showFormatDetails, formatButton, inspectorId: panel.id,
    refresh: (redraw) => {
      if (redraw) repaint(active());
      refresh();
      if (assetRequest?.ready && !inline.active()) queueMicrotask(applyReadyAsset);
    } });

  function dirty() { return cursor !== saved.length || saved.some((operation, index) => operation !== history[index]); }
  let noticeTimer;
  function status(message = '') {
    clearTimeout(noticeTimer);
    notice.textContent = message;
    notice.hidden = !message;
    if (message && [strings.saved, strings.queued, strings.draftSynced].includes(message)) noticeTimer = setTimeout(() => status(), 2600);
  }
  function error(reason) {
    if (reason?.code === 'protectedObject' || reason?.code === 'unsupportedCopy') {
      if (!section) open('format');
      status(strings[reason.code]);
    } else status(reason instanceof Error ? reason.message : String(reason));
  }
  function signal() {
    const changed = dirty() || inline.dirty() || dataDirty || !!backgroundDraft?.value;
    if (showDirty !== changed) {
      showDirty = changed;
      report('slideDirty', { dirty: changed });
    }
    saveButton.disabled = !changed || !!saving || locked;
    quickSave.hidden = !!section || !changed;
    quickSave.disabled = saveButton.disabled;
    undoButton.disabled = (cursor === 0 && !backgroundDraft?.value) || !!saving || locked;
    redoButton.disabled = cursor === history.length || !!backgroundDraft?.value || !!saving || locked;
    // Finishing inline text on pointerdown must not shift the pager before its click.
    quickHistory.hidden = !!section || locked || (!history.length && !inline.dirty());
    quickUndo.disabled = undoButton.disabled && !inline.dirty();
    quickRedo.disabled = redoButton.disabled;
    draftBar.hidden = !outdated.length || locked || !!pendingBatch || inline.active() || selectingArea;
    draftBar.disabled = !!saving;
    draftLabel.textContent = strings.draftOld.replace('{0}', outdated.length);
    draftAction.textContent = changed ? strings.draftSave : strings.draftCheck;
    view.setMoveControls(locked || !!saving);
    annotateButton.hidden = section !== 'format' || !selected;
    annotateButton.disabled = locked || !!saving;
    panel.toggleAttribute('data-dirty', changed);
    tools.toggleAttribute('data-dirty', changed);
    updateQueueAction();
  }

  function requestAction(compact = false) {
    if (!dirty()) return labels.toDraft;
    if (compact) return readOnly ? strings.copyQueueShort : strings.saveQueueShort;
    return readOnly ? strings.copyAndQueue : strings.saveAndQueue;
  }

  function updateQueueAction() {
    queueButton.hidden = section !== 'comments' || !queued.size;
    queueButton.disabled = !!pendingBatch || !!saving || locked || queued.size > remaining;
    footer.classList.toggle('has-comment-queue', !queueButton.hidden);
    const count = queued.size ? ' (' + queued.size + ')' : '';
    const action = requestAction() + count;
    queueLabel.textContent = requestAction(true) + count;
    queueButton.title = queueButton.dataset.tip = action;
    queueButton.setAttribute('aria-label', action);
    const selectedCount = body.querySelector('[data-filter="selected"]');
    if (selectedCount) {
      selectedCount.hidden = !queued.size;
      selectedCount.lastElementChild.textContent = queued.size;
    }
    const bulk = body.querySelector('.slide-review-filters input');
    if (bulk) {
      const selectable = body.querySelectorAll('.slide-comment-target input').length;
      bulk.disabled = !selectable;
      bulk.checked = !!selectable && selectable === queued.size;
      bulk.indeterminate = !!queued.size && !bulk.checked;
    }
  }

  function applyTimeline(next, count, edit, forward = true, live) {
    const sequence = next.slice(0, count);
    const nextComments = sequence.reduce((list, operation) => operation.comments ?? list, initialComments);
    let nextEntries = entries;
    let replacedSlides = [];
    let page;
    let rebuilt = false;
    let moved;
    if (edit) {
      const edits = live ? [edit] : compactEdits(sequence);
      nextEntries = { ...(live?.entries ?? base.entries) };
      if (edits.length) editPptxEntries(nextEntries, base.main, edits);
      if (edit.moveSlide !== undefined) {
        const ids = readPptxSlideIds(nextEntries, base.main);
        page = ids.indexOf(slide().id);
        const from = data.slides.findIndex((item) => item.id === edit.slideId);
        const to = ids.indexOf(edit.slideId);
        const [item] = data.slides.splice(from, 1);
        data.slides.splice(to, 0, item);
        moved = { from, to };
      } else if (edit.insertSlide) {
        const before = slide().id;
        const ids = readPptxSlideIds(nextEntries, base.main);
        const anchor = ids.indexOf(edit.slideId);
        const current = ids.indexOf(before);
        const previous = new Map(data.slides.map((item) => [item.id, item]));
        data.slides = ids.map((id, index) => previous.get(id) ?? readPptxPreview(nextEntries, base.main, index));
        page = forward ? anchor + 1 : (current >= 0 ? current : anchor);
        const retained = new Set(ids);
        replacedSlides = [...previous.values()].filter((item) => !retained.has(item.id));
        rebuilt = true;
      } else {
        page = data.slides.findIndex((item) => item.id === edit.slideId);
        const updated = readPptxPreview(nextEntries, base.main, page);
        replacedSlides = [data.slides[page]];
        data.slides[page] = updated;
        if (page === active() && selected && !updated.shapes.some((item) => item.id === selected)) selected = undefined;
      }
    }
    entries = nextEntries;
    comments = nextComments;
    for (const id of queued) {
      const entry = comments.find((comment) => comment.id === id && !comment.resolved);
      const target = entry && locate(entry);
      if (!target || target.missing || draftFor(entry)) queued.delete(id);
    }
    history = next;
    cursor = count;
    if (rebuilt || moved) updatePages(page, moved);
    else if (page !== undefined) repaint(page);
    if (backgroundDraft?.value && page === active()) paintBackgroundDraft();
    for (const previous of replacedSlides) releaseSlideMedia(previous);
    status();
    refresh(!live);
  }

  function commit(operation, live) {
    if (saving || locked || pendingBatch) return false;
    try {
      const previous = history[cursor - 1];
      const replace = !!live?.key && previous?.group === live.key && previous !== saved[cursor - 1];
      const index = replace ? cursor - 1 : cursor;
      if (live) {
        live.key ??= Symbol();
        if (!replace) live.entries = entries;
        operation = { ...operation, group: live.key };
        if (replace && operation.edit?.changes) {
          const changes = { ...previous.edit.changes, ...operation.edit.changes };
          if (previous.edit.changes.textPatches && operation.edit.changes.textPatches) {
            changes.textPatches = [...previous.edit.changes.textPatches, ...operation.edit.changes.textPatches];
          }
          operation.edit = { ...operation.edit, changes };
        }
      }
      applyTimeline([...history.slice(0, index), operation], index + 1, operation.edit, true, live);
      return true;
    } catch (reason) { error(reason); return false; }
  }

  function step(direction) {
    if (!inline.finish()) return;
    if (locked || saving) return;
    if (backgroundDraft?.value && direction > 0) return;
    const trial = !!backgroundDraft?.value;
    if (backgroundDraft) { discardBackground(); refresh(); }
    if (trial) return;
    const count = cursor + direction;
    if (count < 0 || count > history.length) return;
    detailRange = undefined;
    const edit = history[Math.min(cursor, count)].edit;
    try { applyTimeline(history, count, edit, direction > 0); }
    catch (reason) { error(reason); }
  }

  function save(after) {
    if (saving || locked || pendingBatch) return;
    if (body.contains(document.activeElement) && document.activeElement.matches('input[type="number"]')) document.activeElement.blur();
    if (!inline.finish() || !applyBackground()) return;
    persist(after);
  }

  function prepareRequest() {
    if (locked || saving || pendingBatch || !inline.finish()) return false;
    if (backgroundDraft?.value) { status(strings.finishBackground); return false; }
    if (remaining === 0) {
      open('comments');
      status(strings.queueLimit.replace('{0}', remaining));
      return false;
    }
    return true;
  }

  // A request locks the canvas. Persist that exact revision before resolving its native path and digest.
  function persist(after, failed) {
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
      saving = { bytes, after, failed };
      refresh();
      status(strings.saving);
      report('slideSave', { length: bytes.length });
    } catch (reason) {
      saving = undefined;
      if (failed) { failed(reason.message); return; }
      open(section || 'format');
      error(reason);
    }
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
    const { after, failed } = saving;
    saving = undefined;
    if (!message) {
      saved = history.slice(0, cursor);
      readOnly = false;
    }
    if (message && !section && !failed) open('format');
    refresh();
    if (message && failed) failed(message);
    else {
      status(message || strings.saved);
      if (!message) after?.();
    }
    applyReadyAsset();
  }

  function open(next) {
    if (next !== 'format') discardBackground();
    if (section !== next) {
      body.scrollTop = 0;
      showLayers = false;
    }
    if (next !== 'format') detailRange = undefined;
    section = next;
    panel.inert = !section || locked;
    panel.setAttribute('aria-label', section === 'format' ? strings.format : strings.comments);
    workbench.classList.toggle('with-editor-panel', !!section);
    formatButton.setAttribute('aria-expanded', String(section === 'format'));
    commentsButton.setAttribute('aria-expanded', String(section === 'comments'));
    refresh();
  }

  function toggle(next, fromKeyboard) {
    status();
    if (next === 'format' && section !== next && inline.active()) { showFormatDetails(); return; }
    open(section === next ? undefined : next);
    if (section && fromKeyboard) (section === 'comments' ? (wholeDeck ? deckScope : pageScope) : heading).focus();
  }
  function showFormatDetails() {
    const range = inline.range();
    if (!inline.finish()) return;
    if (range) detailRange = range;
    open('format');
    heading.focus({ preventScroll: true });
  }
  function slide() { return data.slides[active()]; }
  function shape() { return slide().shapes.find((item) => item.id === selected); }
  function selectionNode() { return selected && canvas.querySelector('[data-object="' + CSS.escape(selected) + '"]'); }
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
    return caption || (item.label === kind || /^tinybot-\w+-\d+$/.test(item.label) ? labels.kinds[kind] : item.label) || labels.kinds[kind] || strings.shape;
  }
  function change(changes, item = shape(), index = active(), group) {
    return !!item && commit({ edit: { slideId: data.slides[index].id, objectId: item.id, changes } }, group);
  }
  function background(value) { return commit({ edit: { slideId: slide().id, background: value } }); }

  function discardBackground(restore = true) {
    if (!backgroundDraft) return;
    if (backgroundDraft.source) URL.revokeObjectURL(backgroundDraft.source);
    backgroundDraft = undefined;
    if (restore) view.paintBackground(slide().background);
  }

  function paintBackgroundDraft() {
    const value = backgroundDraft?.value;
    if (typeof value === 'string') view.paintBackground({ type: 'solid', color: value.startsWith('#') ? value : '#' + data.theme[value] });
    else if (value?.type === 'gradient') view.paintBackground(value);
    else if (value?.type === 'image') {
      view.paintBackground({ ...value, source: backgroundDraft.source, inset: { t: 0, r: 0, b: 0, l: 0 } });
    } else view.paintBackground(slide().background);
  }

  function stageBackground(value) {
    backgroundDraft.value = value;
    paintBackgroundDraft();
    signal();
  }

  function applyBackground() {
    const draft = backgroundDraft;
    if (!draft?.value) return true;
    backgroundDraft = undefined;
    if (!background(draft.value)) { backgroundDraft = draft; return false; }
    if (draft.source) URL.revokeObjectURL(draft.source);
    return true;
  }

  function insertElement(type, payload, page = active(), aspect, position) {
    const target = data.slides[page];
    const slideWidth = data.width / EMU, slideHeight = data.height / EMU;
    const id = objectName(type, target);
    const bounds = position ?? initialDraftBounds(type, payload.shape || payload.chart, target, slideWidth / slideHeight);
    let w = bounds.w * slideWidth, h = bounds.h * slideHeight;
    if (aspect) { w = Math.min(w, h * aspect); h = w / aspect; }
    const element = { type, id, ...payload, w, h,
      x: (bounds.x + bounds.w / 2) * slideWidth - w / 2,
      y: (bounds.y + bounds.h / 2) * slideHeight - h / 2 };
    if (!commit({ edit: { slideId: target.id, insert: [element] } })) return false;
    if (active() !== page) return true;
    const inserted = slide().shapes.find((item) => item.label === id);
    if (section === 'comments') open(undefined);
    view.zoom.reveal(inserted);
    if (type === 'text') inline.begin(inserted.id);
    else select(inserted.id);
    return true;
  }

  function objectName(type, target) {
    let id;
    do { id = 'tinybot-' + type + '-' + nextElement++; } while (target.shapes.some(item => item.label === id));
    return id;
  }

  function duplicateObject() {
    const item = shape();
    if (!item || !inline.finish()) return;
    const id = objectName(objectIcon(item), slide());
    const position = copyPosition(item, slide().shapes, data.width / EMU, data.height / EMU);
    const scroll = body.scrollTop;
    if (!change({ duplicate: { id, ...position } }, item)) return;
    const copy = slide().shapes.find(candidate => candidate.label === id);
    view.zoom.reveal(copy);
    select(copy.id);
    if (section === 'format') body.scrollTop = scroll;
    selectionNode()?.focus({ preventScroll: true });
    revealSlideSurface(canvas.querySelector('.slide-edit-outline'));
  }

  function deleteObject() {
    if (!shape() || !inline.finish() || !change({ remove: true })) return;
    select(undefined);
    if (section === 'format') open(undefined);
    canvas.focus({ preventScroll: true });
  }

  function editData(item, type = objectIcon(item), preset) {
    if (locked || saving || editingData || !inline.finish()) return;
    if (item && !item.dataEditable) { select(item.id, true); return; }
    if (item && !select(item.id)) return;
    const page = active();
    editingData = true;
    editSlideData({ type, preset, item, labels, theme: data.theme, create, control,
      apply: (payload) => item ? change(payload, item, page) : insertElement(type, payload, page),
      changed: (value) => {
        if (dataDirty === value) return;
        dataDirty = value;
        signal();
      },
      closed: (saveDocument) => {
        editingData = false;
        dataDirty = false;
        signal();
        if (saveDocument) save();
        if (assetRequest?.ready) applyReadyAsset();
      }
    });
  }

  function insert(type, page = active(), preset) {
    if (locked || saving || !inline.finish()) return;
    if (selectingArea) areaMode();
    if (backgroundDraft?.value) { status(strings.finishBackground); return; }
    view.zoom.reset();
    if (type === 'chart' || type === 'table') { editData(undefined, type, preset); return; }
    if (type === 'text' && preset === 'title') {
      const title = { text: '', fontSize: 36, bold: true, color: 'text', align: 'center', verticalAlign: 'middle' };
      if (!insertElement('text', title, page, undefined, { x: .09, y: .33, w: .82, h: .24 })) open('format');
      return;
    }
    if (type === 'shape') {
      const paint = preset === 'line' ? { stroke: 'accent', strokeWidth: 2 } : { fill: 'accent' };
      if (!insertElement(type, { shape: preset, ...paint })) open('format');
      return;
    }
    if (type === 'image') requestAsset('pick', {}, { slideId: slide().id, insert: true });
    else if (!(type === 'text' ? insertElement(type, { text: '', fontSize: 24 }) :
      commit({ edit: { slideId: data.slides[page].id, insertSlide: { blank: true } } }))) open('format');
  }

  function moveSlide(direction, index = active()) {
    if (locked || saving || !inline.finish()) return false;
    if (commit({ edit: { slideId: data.slides[index].id, moveSlide: direction } })) return true;
    if (!section) open('format');
    return false;
  }

  function select(id, reveal = false, focusText = reveal) {
    if (!inline.finish()) return false;
    if (id) discardBackground();
    showLayers = false;
    detailRange = undefined;
    selected = id;
    highlighted = undefined;
    highlightBounds = undefined;
    if (reveal) open('format');
    else refresh();
    if (focusText) body.querySelector('textarea')?.focus();
    return true;
  }

  function editText(id, point) {
    if (selectingArea || locked || saving) return;
    const item = slide().shapes.find((candidate) => candidate.id === id);
    if (item?.chart || item?.table) { editData(item); return; }
    if (item?.paragraphs.length && !item.paragraphs.some((paragraph) => paragraph.runs.some((run) => run.field))) inline.begin(id, point);
    else select(id, true);
  }

  function alignObject(axis, index) {
    const item = shape();
    const [size, scale] = axis === 'x' ? [item.w, data.width] : [item.h, data.height];
    return change({ [axis]: index * (1 - size) * scale / (2 * EMU) });
  }

  function openCrop() {
    open('format');
    const group = body.querySelector('details[data-picture-crop]');
    group.open = true;
    group.firstElementChild.focus({ preventScroll: true });
    body.scrollTop += group.getBoundingClientRect().top - body.getBoundingClientRect().top;
  }

  function layerCommands(item) {
    const isFront = item.layer === slide().layerCount - 1;
    const isBack = item.layer === 0;
    return [
      ['front', strings.layerFront, 'layerFront', isFront],
      ['forward', strings.layerForward, 'layerForward', isFront],
      ['backward', strings.layerBackward, 'layerBackward', isBack],
      ['back', strings.layerBack, 'layerBack', isBack]
    ];
  }

  function closeObjectMenu() {
    if (contextMenu?.matches(':popover-open')) contextMenu.hidePopover();
  }

  function openObjectMenu(event) {
    if (!contextMenu || locked || saving || selectingArea || inline.active() ||
        event.target.closest('button, [contenteditable]')) return;
    event.preventDefault();
    const target = event.target.closest('[data-object], .slide-edit-outline[data-edit-object]');
    const id = target?.dataset.object ?? target?.dataset.editObject;
    const anchor = (target || canvas).getBoundingClientRect();
    objectHandles?.cancel();
    if (!select(id)) return;
    const item = shape();
    contextMenu.replaceChildren();
    contextMenu.setAttribute('aria-label', item ? inspectorTitle(item) : strings.background);
    function command(parent, label, icon, action, disabled = false) {
      const button = labeledControl(parent, label, () => { closeObjectMenu(); action(); }, icon);
      button.setAttribute('role', 'menuitem');
      button.tabIndex = -1;
      button.disabled = disabled;
      return button;
    }
    if (!item) {
      command(contextMenu, strings.background, 'background', showFormatDetails);
      command(contextMenu, labels.kinds.slide, 'slide', () => insert('slide'));
    } else {
      command(contextMenu, strings.format, 'format', showFormatDetails);
      if (objectIcon(item) === 'text') command(contextMenu, strings.editText, 'edit', () => editText(id));
      if (item.dataEditable) command(contextMenu, strings.editData, 'table', () => editData(item));
      if (item.photo?.source && !selectionNode()?.dataset.imageIssue) {
        command(contextMenu, strings.cropPicture, 'crop', openCrop);
      }
      const layerGroup = create('div', contextMenu, undefined, 'slide-object-menu-group');
      layerGroup.setAttribute('role', 'group');
      layerGroup.setAttribute('aria-label', strings.layerOrder);
      for (const [layer, label, icon, disabled] of layerCommands(item)) {
        command(layerGroup, label, icon, () => {
          change({ layer }, item);
          selectionNode()?.focus({ preventScroll: true });
        }, disabled);
      }
      command(contextMenu, strings.addComment, 'annotate', () => commentTarget(id));
      const copies = command(contextMenu, strings.duplicateObject, 'duplicate', duplicateObject, !!item.chart && !item.dataEditable);
      const remove = command(contextMenu, strings.deleteObject, 'delete', deleteObject);
      remove.className = 'slide-delete-object';
      create('kbd', copies, 'Ctrl+D').setAttribute('aria-hidden', 'true');
      create('kbd', remove, 'Del').setAttribute('aria-hidden', 'true');
    }
    contextMenu.showPopover();
    const viewport = window.visualViewport;
    const left = viewport?.offsetLeft ?? 0, top = viewport?.offsetTop ?? 0;
    const width = viewport?.width ?? innerWidth, height = viewport?.height ?? innerHeight;
    const x = event.clientX ?? anchor.left + anchor.width / 2;
    const y = event.clientY ?? anchor.top + anchor.height / 2;
    const edge = 6;
    contextMenu.style.left = Math.max(left + edge, Math.min(x, left + width - contextMenu.offsetWidth - edge)) + 'px';
    contextMenu.style.top = Math.max(top + edge, Math.min(y, top + height - contextMenu.offsetHeight - edge)) + 'px';
    contextMenu.querySelector('button:enabled').focus({ preventScroll: true });
  }

  if (contextMenu) contextMenu.onkeydown = (event) => {
    const buttons = [...contextMenu.querySelectorAll('button:enabled')];
    const index = buttons.indexOf(document.activeElement);
    if (event.key === 'Escape' || event.key === 'Tab') {
      closeObjectMenu();
      (selectionNode() || canvas).focus({ preventScroll: true });
      if (event.key !== 'Escape') return;
    } else {
      const next = { ArrowDown: (index + 1) % buttons.length, ArrowUp: (index + buttons.length - 1) % buttons.length,
        Home: 0, End: buttons.length - 1 }[event.key];
      if (next === undefined) return;
      buttons[next].focus({ preventScroll: true });
    }
    event.preventDefault();
  };

  function withStroke(item, changes) {
    if (item.stroke) return changes;
    return { stroke: '#000000', ...(item.strokeWidth ? {} : { strokeWidth: 1 }), ...changes };
  }

  function quickColor(parent, label, value, changeForColor) {
    const node = control(parent, label, () => {
      const item = shape();
      chooseColor(node, label, value(item), (color, group) => {
        if (color) return change(changeForColor(color, item), shape(), active(), group);
      });
    });
    node.className = 'slide-format-swatch';
    node.title = node.dataset.tip = label;
    node.setAttribute('aria-label', label);
    node.textContent = '';
    return { node, update: (item) => setSwatch(node, value(item)) };
  }

  function positionQuickTools() {
    positionFormatTools(quick, selectionNode());
  }

  function drawSelection() {
    objectHandles?.dispose();
    objectHandles = undefined;
    canvas.querySelector('.slide-edit-outline')?.remove();
    canvas.removeAttribute('data-review-page');
    const item = shape();
    const node = item && selectionNode();
    showFormatSelection(node, detailRange);
    quick.hidden = !node || !!section || locked || saving || selectingArea || inline.active();
    const context = quick.hidden ? undefined : slide().id + ':' + selected;
    const switched = context !== quickContext;
    if (switched) {
      quickContext = context;
      quickPanels.close();
    }
    if (!quick.hidden) {
      const kind = objectIcon(item);
      quickData.hidden = !item.dataEditable;
      quickCrop.hidden = !item.photo?.source || !!node.dataset.imageIssue;
      quickStyle.hidden = quickEdit.hidden = quickTextColor.node.hidden = quickTextAlign.hidden = kind !== 'text';
      quickFill.hidden = quickBorder.hidden = kind !== 'shape';
      quickShapeAlign.hidden = kind === 'text';
      if (kind === 'shape') {
        fillSwatch.update(item);
        strokeSwatch.update(item);
        setSwatch(quickFill, item.background);
        setSwatch(quickBorder, item.stroke);
        clearFill.disabled = !item.background;
        clearStroke.disabled = !item.stroke;
        dash.value = borderPatterns.includes(item.strokeDash) ? item.strokeDash : '';
      }
      if (kind === 'text') {
        const runs = item.paragraphs.flatMap((p) => p.runs).filter((run) => run.text !== '\n');
        const common = (key) => runs.every((r) => r[key] === runs[0]?.[key]) ? runs[0]?.[key] : undefined;
        if (document.activeElement !== quickSize) quickSize.value = common('size') ?? '';
        quickFace(common('font'));
        for (const [key, button] of quickEmphasis) button.setAttribute('aria-pressed', String(common(key) ?? 'mixed'));
        quickTextColor.update(item);
        const values = new Set(item.paragraphs.map((paragraph) => textAlign[paragraph.align] || 'left'));
        const value = values.size === 1 ? [...values][0] : undefined;
        quickTextAlign.replaceChildren(slideIcon(value || 'left'));
        for (const [key, button] of textAlignmentCommands) button.setAttribute('aria-pressed', String(key === value));
      }
      updateQuickNavigation();
    }
    positionQuickTools();
    if (switched && context) revealSlideSurface(quick, 0, 0);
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
    outline.dataset.editObject = item.id;
    if (showLayers || locked || saving || selectingArea || inline.active() || (section && section !== 'format')) return;
    if (item.photo?.source && body.querySelector('details[data-picture-crop][open]')) {
      bindCropHandles(outline, item);
      return;
    }
    objectHandles = bindObjectHandles({ canvas, node, outline, item, shapes: slide().shapes,
      width: data.width / EMU, height: data.height / EMU,
      desktop: view.desktop, label: strings.move, positionTools: positionQuickTools,
      complete: (changes) => {
        suppressSlideClick = true;
        if (changes && change(changes, item) && view.desktop) selectionNode()?.focus({ preventScroll: true });
      } });
  }

  function pictureModel(item) { return cropModel(item, data.width / EMU, data.height / EMU); }

  function previewCrop(geometry) {
    const node = selectionNode(), outline = canvas.querySelector('.slide-edit-outline');
    const frame = node?.querySelector('.slide-picture');
    if (!frame || !outline) return;
    const { x, y, w, h, crop } = geometry;
    const box = { left: x * EMU / data.width * 100 + '%', top: y * EMU / data.height * 100 + '%',
      width: w * EMU / data.width * 100 + '%', height: h * EMU / data.height * 100 + '%' };
    Object.assign(node.style, box);
    Object.assign(outline.style, box);
    frame.style.inset = '0';
    positionPicture(frame.querySelector('img'), crop);
    const ghost = outline.querySelector('.slide-crop-ghost');
    if (ghost) {
      positionPicture(ghost, crop);
      const x1 = Math.max(0, crop.l), y1 = Math.max(0, crop.t);
      const x2 = Math.min(100, 100 - crop.r), y2 = Math.min(100, 100 - crop.b);
      ghost.style.clipPath = `polygon(evenodd, 0 0, 100% 0, 100% 100%, 0 100%, 0 0, ${x1}% ${y1}%, ${x1}% ${y2}%, ${x2}% ${y2}%, ${x2}% ${y1}%, ${x1}% ${y1}%)`;
    }
  }

  function bindCropHandles(outline, item) {
    outline.dataset.cropping = '';
    const model = pictureModel(item);
    const ghost = create('img', outline, undefined, 'slide-crop-ghost');
    ghost.alt = ''; ghost.draggable = false; ghost.src = item.photo.source;
    const original = { ...model.box, crop: model.margins };
    previewCrop(original);
    let drag;
    for (const handle of ['pan', 'nw', 'ne', 'se', 'sw', 'n', 'e', 's', 'w']) {
      const grip = create('span', outline, undefined, 'slide-crop-handle');
      grip.dataset.handle = handle;
      grip.setAttribute('aria-hidden', 'true');
      grip.onpointerdown = (event) => {
        if (!event.isPrimary || event.button !== 0 || drag) return;
        event.preventDefault();
        event.stopPropagation();
        drag = { id: event.pointerId, x: event.clientX, y: event.clientY, rect: canvas.getBoundingClientRect() };
        grip.setPointerCapture(drag.id);
      };
      const geometry = (event) => dragCrop(model, handle,
        (event.clientX - drag.x) * data.width / EMU / drag.rect.width,
        (event.clientY - drag.y) * data.height / EMU / drag.rect.height, event.ctrlKey);
      grip.onpointermove = (event) => {
        if (drag?.id === event.pointerId) previewCrop(geometry(event));
      };
      grip.onpointerup = (event) => {
        if (drag?.id !== event.pointerId) return;
        const next = geometry(event), moved = Math.hypot(event.clientX - drag.x, event.clientY - drag.y) >= 2;
        drag = undefined;
        if (!moved || !change(next, item)) previewCrop(original);
      };
      grip.onlostpointercapture = () => { if (drag) { drag = undefined; previewCrop(original); } };
    }
  }

  function numberField(parent, label, value, action, options) {
    const row = create('div', parent, undefined, 'slide-editor-field');
    row.dataset.field = 'number';
    create('span', row, options.caption ?? label);
    const numberControl = create('div', row, undefined, 'slide-number-control');
    const track = control(numberControl, label, () => {
      adjustment.open({
        label, value: current, start: coarse.start ?? min, min, max: upperLimit(), step: coarse.step,
        unit: options.unit === 'in' || options.unit === 'pt' ? ' ' + options.unit : options.unit ?? '',
        preview: options.preview,
        restore: () => {
          repaint(active());
          if (backgroundDraft) paintBackgroundDraft();
          drawSelection();
          drawPins();
        },
        commit: (next) => {
          if (!finish(next)) return notice.textContent || strings.textEditFailed;
          reset();
          return true;
        },
        restoreFocus: () => {
          if (!track.isConnected) {
            body.querySelector('.slide-number-track[aria-label="' + CSS.escape(label) + '"]')?.focus({ preventScroll: true });
          }
        }
      });
    });
    track.className = 'slide-number-track';
    track.textContent = '';
    track.title = label;
    track.setAttribute('aria-label', label);
    track.setAttribute('aria-haspopup', 'dialog');
    track.setAttribute('aria-controls', 'slide-number-adjustment');
    const exact = create('div', numberControl, undefined, 'slide-number-value');
    const number = create('input', exact);
    if (options.unit) create('span', exact, options.unit).setAttribute('aria-hidden', 'true');
    const coarse = options.coarse;
    const min = coarse.min ?? options.min;
    let current = value;
    number.type = 'number';
    number.min = String(options.min);
    number.max = String(options.max);
    number.step = String(options.step);
    number.setAttribute('aria-label', label);
    if (options.placeholder) number.placeholder = options.placeholder;

    const upperLimit = () => Math.min(options.max, Math.max(coarse.max ?? options.max, Math.ceil(current ?? min)));
    function syncTrack() {
      const ratio = ((current ?? coarse.start ?? min) - min) / (upperLimit() - min);
      track.style.setProperty('--drag-progress', ratio * 100 + '%');
    }
    function reset() {
      number.value = current ?? '';
      syncTrack();
    }
    options.onBind?.((value) => {
      current = value;
      reset();
    });
    let group = {};
    function finish(next, live) {
      if (next === current) return true;
      if (action(next, live) === false) {
        reset();
        return false;
      }
      current = next;
      syncTrack();
      return true;
    }
    reset();
    number.onfocus = number.onblur = () => { group = {}; };
    number.oninput = () => {
      if (!number.value || !number.validity.valid) return;
      finish(number.valueAsNumber, group);
    };
    number.onchange = () => {
      if (number.value === '' || !number.checkValidity()) {
        reset();
        return;
      }
      finish(number.valueAsNumber, group);
    };
    number.onkeydown = (event) => { if (event.key === 'Enter' && !event.isComposing) number.blur(); };
    return number;
  }

  function previewNumberChange(changes) {
    const page = active();
    const draft = { ...entries };
    editPptxEntries(draft, base.main, [{ slideId: slide().id, objectId: selected, changes }]);
    const next = readPptxPreview(draft, base.main, page);
    repaint(page, next);
    drawSelection();
    drawPins();
    if (adjustmentDraft) releaseSlideMedia(adjustmentDraft);
    adjustmentDraft = next;
  }

  function chooseColor(button, label, value, action, restoreFocus = true) {
    if (colorRequest) return;
    colorRequest = { action, button, label, restoreFocus, slideId: slide().id, objectId: selected, group: {} };
    report('slideColor', { label, value: hex(value).toUpperCase() });
  }

  function receiveColor(color, close = true) {
    const request = colorRequest;
    if (close) {
      colorRequest = undefined;
      if (assetRequest?.ready) queueMicrotask(applyReadyAsset);
    }
    if (!request || request.slideId !== slide().id || request.objectId !== selected) return;
    if (/^#[\da-f]{6}$/i.test(color) && request.lastColor !== color && request.action(color, request.group) !== false) {
      request.lastColor = color;
    }
    if (!close) return;
    request.action(undefined);
    if (!request.restoreFocus) return;
    if (request.button.isConnected) request.button.focus({ preventScroll: true });
    else body.querySelector('button[data-color][aria-label="' + CSS.escape(request.label) + '"]')?.focus({ preventScroll: true });
  }

  function field(parent, label, type, value, action, options = {}) {
    if (type === 'number') return numberField(parent, label, value, action, options);
    if (type === 'color') {
      const row = create('div', parent, undefined, 'slide-editor-field');
      row.dataset.field = type;
      create('span', row, label);
      const button = control(row, label, () => chooseColor(button, label, code.textContent, (color, group) => {
        if (!color || action(color, group) === false) return false;
        button.style.setProperty('--picked-color', color);
        code.textContent = color.toUpperCase();
      }));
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
    if (type === 'checkbox') {
      bindCheckbox(row, input, label, value, action);
      return input;
    }
    for (const [key, caption] of options.items) input.append(new Option(caption, key));
    if (options.placeholder) input.firstElementChild.disabled = true;
    input.dataset.selectField = label;
    input.value = value ?? '';
    let current = input.value;
    input.onchange = () => {
      const focused = document.activeElement === input;
      if (action(input.value) === false) input.value = current;
      current = input.value;
      if (focused && !input.isConnected) {
        body.querySelector('select[data-select-field="' + CSS.escape(label) + '"]')?.focus({ preventScroll: true });
      }
    };
    return input;
  }

  function bindCheckbox(row, input, label, value, action) {
    input.type = 'checkbox';
    input.className = 'slide-checkbox';
    input.dataset.checkbox = label;
    input.checked = !!value;
    let pointerClick = false;
    row.onpointerdown = (event) => {
      if (event.button !== 0 || !event.isPrimary || input.disabled) return;
      delete input.dataset.toggle;
      row.setAttribute('data-checkbox-press', '');
    };
    row.onpointerup = row.onpointercancel = () => row.removeAttribute('data-checkbox-press');
    input.onkeydown = () => {
      row.removeAttribute('data-checkbox-press');
      delete input.dataset.toggle;
    };
    input.onclick = ({ detail }) => { pointerClick = detail > 0; };
    input.onchange = () => {
      const focused = document.activeElement === input;
      const animate = pointerClick && window.matchMedia('(prefers-reduced-motion: no-preference)').matches;
      pointerClick = false;
      const checked = input.checked;
      if (action(checked) === false) { input.checked = !checked; return; }
      // Shape edits rebuild the inspector. Keep feedback and focus on the replacement checkbox.
      const updated = input.isConnected ? input : body.querySelector('input[data-checkbox="' + CSS.escape(label) + '"]');
      if (focused && updated !== input) updated?.focus({ preventScroll: true });
      if (animate && updated) updated.dataset.toggle = checked ? 'on' : 'off';
    };
    input.onanimationend = ({ pseudoElement }) => { if (!pseudoElement) delete input.dataset.toggle; };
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

  function liveText(input, update) {
    let group = {};
    let composing = false;
    input.oninput = (event) => { if (!composing && !event.isComposing) update(input.value, group); };
    input.addEventListener('compositionstart', () => { composing = true; });
    input.addEventListener('compositionend', () => { composing = false; update(input.value, group); });
    input.onblur = () => { group = {}; };
  }

  function requestAsset(kind, payload, target) {
    if (assetRequest || saving || locked) return;
    if (!target.insert && !target.id && !backgroundDraft) backgroundDraft = { kind: 'image' };
    assetRequest = { ...target, draft: backgroundDraft };
    report('slideAsset', { kind, ...payload });
    refresh();
    status(kind === 'generate' ? strings.generating : strings.loadingImage);
  }

  async function receiveAsset(bytes, mime, message) {
    const target = assetRequest;
    if (!target) return;
    if (message || !bytes?.length) {
      assetRequest = undefined;
      if (message && target.insert) open('format');
      refresh();
      status(message);
      return;
    }
    const source = URL.createObjectURL(new Blob([bytes], { type: mime }));
    try {
      target.ready = target.insert ? { bytes, aspect: await imageAspect(source) } :
        { bytes, mime, fitting: await imageFit(source, target.aspect, 'cover') };
      applyReadyAsset();
    } catch (reason) {
      assetRequest = undefined;
      if (!section) open('format');
      refresh();
      error(reason);
    } finally {
      URL.revokeObjectURL(source);
    }
  }

  function applyReadyAsset() {
    const target = assetRequest;
    const focused = document.activeElement;
    if (!target?.ready || locked || saving || editingData || colorRequest || inline.active() || adjustment.active() ||
        (body.contains(focused) && focused.matches('textarea, input[type="text"], input[type="number"]'))) return;
    assetRequest = undefined;
    const page = data.slides.findIndex((item) => item.id === target.slideId);
    const { bytes, mime, aspect, fitting } = target.ready;
    if (page < 0) { if (!section) open('format'); error(strings.missingPage); return; }
    if (target.insert) {
      if (!insertElement('image', { data: bytes }, page, aspect)) open('format');
    } else if (target.id) {
      const item = data.slides[page].shapes.find((object) => object.id === target.id);
      if (!item) { if (!section) open('format'); error(strings.missingElement); return; }
      if (!change({ data: bytes, ...fitting }, item, page) && !section) open('format');
    } else if (backgroundDraft === target.draft) {
      if (target.prompt && backgroundDrafts.get(target.slideId)?.trim() === target.prompt) {
        backgroundDrafts.delete(target.slideId);
        if (promptOpenFor === target.slideId) promptOpenFor = undefined;
      }
      if (backgroundDraft.source) URL.revokeObjectURL(backgroundDraft.source);
      backgroundDraft.source = URL.createObjectURL(new Blob([bytes], { type: mime }));
      stageBackground({ type: 'image', data: bytes, crop: { l: 0, r: 0, t: 0, b: 0, ...fitting.crop } });
      refresh();
    } else {
      refresh();
      status(strings.backgroundChanged);
    }
  }

  function assetControls(parent, item, issue) {
    const target = () => {
      const picture = item && shape();
      return { slideId: slide().id, id: picture?.id,
        aspect: picture ? picture.w * data.width / (picture.h * data.height) : data.width / data.height };
    };
    if (item) {
      const row = create('div', parent, undefined, 'slide-image-actions');
      if (issue) create('span', row, issue === 'linked' ? strings.linkedImage : strings.imageUnavailable, 'slide-image-issue');
      const picker = labeledControl(row, strings.chooseImage, () => requestAsset('pick', {}, target()), 'image');
      picker.className = 'slide-image-picker';
      picker.disabled = !!assetRequest;
      return;
    }
    const id = slide().id;
    const row = create('div', parent, undefined, 'slide-background-sources');
    const picker = labeledControl(row, strings.chooseImage, () => requestAsset('pick', {}, target()), 'image');
    picker.disabled = !!assetRequest;
    const previewSource = backgroundDraft?.source ?? (slide().background.type === 'image' ? slide().background.source : undefined);
    if (previewSource) {
      const thumb = document.createElement('img');
      thumb.src = previewSource;
      thumb.alt = '';
      picker.firstElementChild.replaceWith(thumb);
    }
    const toggle = labeledControl(row, strings.composeBackground, () => {
      promptOpenFor = promptOpenFor === id ? undefined : id;
      displayPrompt();
      if (!composer.hidden) revealSlideSurface(composer, 0, 3);
    }, 'generate');
    toggle.setAttribute('aria-controls', 'slide-background-prompt');
    const composer = create('div', parent, undefined, 'slide-inspector-composer slide-background-prompt');
    composer.id = 'slide-background-prompt';
    const input = create('textarea', composer);
    input.rows = 2;
    input.maxLength = 2000;
    input.placeholder = strings.promptExample;
    input.setAttribute('aria-label', strings.imagePrompt);
    input.value = backgroundDrafts.get(id) || '';
    const send = control(composer, strings.generate, () => {
      const request = target(), prompt = input.value.trim();
      if (prompt) requestAsset('generate', { prompt, aspect: request.aspect }, { ...request, prompt });
    }, 'submit');
    function displayPrompt() {
      composer.hidden = promptOpenFor !== id;
      toggle.setAttribute('aria-expanded', String(!composer.hidden));
      send.disabled = !!assetRequest || !input.value.trim();
    }
    input.oninput = () => {
      if (input.value) backgroundDrafts.set(id, input.value);
      else backgroundDrafts.delete(id);
      send.disabled = !!assetRequest || !input.value.trim();
    };
    displayPrompt();
  }

  function backgroundFields(previousFill, existingKinds) {
    const current = slide().background;
    const solid = current.color || current.stops?.[0]?.color || '#' + (data.theme?.background ?? 'FFFFFF');
    const gradient = current.type === 'gradient' ? current : { type: 'gradient', gradientKind: 'linear', angle: 0, stops: [
      { color: solid, offset: 0 }, { color: '#8cabc8', offset: 100 }
    ] };
    const bar = existingKinds?.parentElement ?? create('div', body, undefined, 'slide-background-bar');
    const type = existingKinds ?? create('div', bar, undefined, 'slide-switch slide-background-kinds');
    const kinds = [['solid', strings.solid], ['gradient', strings.gradient], ['image', labels.kinds.image]];
    if (!existingKinds) {
      type.setAttribute('role', 'group');
      type.setAttribute('aria-label', strings.fill);
      create('span', type, undefined, 'slide-switch-indicator slide-background-indicator').setAttribute('aria-hidden', 'true');
      for (const [key, label] of kinds) {
        const button = control(type, label);
        button.dataset.kind = key;
        if (key === 'image') button.prepend(slideIcon('image'));
      }
      control(bar, strings.resetBackground, () => { discardBackground(); background(null); }, 'reset').className = 'slide-background-reset';
    }
    const indicator = type.firstElementChild;
    const choices = [...type.querySelectorAll('button')];
    const fields = sectionFields(body);
    fields.classList.add('slide-background-fields');
    choices.forEach((button, index) => {
      button.onclick = () => {
        const choice = kinds[index][0];
        if (choice === fields.dataset.fill) return;
        discardBackground(false);
        if (choice !== current.type) backgroundDraft = {
          kind: choice, value: choice === 'solid' ? solid : choice === 'gradient' ? gradient : undefined
        };
        paintBackgroundDraft();
        signal();
        show(choice);
      };
    });
    function show(kind, previous = fields.dataset.fill) {
      fields.dataset.fill = kind;
      const slot = kinds.findIndex(([key]) => key === kind);
      const move = () => type.style.setProperty('--slot', slot);
      if (previous && previous !== kind) moveLiquidIndicator(indicator, move);
      else move();
      choices.forEach((button, index) => button.setAttribute('aria-pressed', String(index === slot)));
      fields.replaceChildren();
      function update(value) {
        backgroundDraft ??= { kind };
        stageBackground(value);
        actions.hidden = false;
        return true;
      }
      if (kind === 'solid') {
        const value = backgroundDraft?.value;
        const color = typeof value !== 'string' ? solid : value.startsWith('#') ? value : '#' + data.theme[value];
        const row = create('div', fields, undefined, 'slide-background-color');
        field(row, strings.color, 'color', hex(color), update);
        const themes = Object.entries(data.theme || {}).filter(([key, value]) => ['background', 'text', 'muted', 'accent', 'accent2'].includes(key) && /^[\da-f]{6}$/i.test(value));
        if (themes.length) {
          const palette = buttonRow(row);
          palette.classList.add('slide-theme-palette');
          for (const [key, value] of themes) {
            const swatch = control(palette, strings.color + ' #' + value, () => { update(key); refresh(); });
            swatch.className = 'slide-color-swatch';
            swatch.textContent = '';
            swatch.setAttribute('aria-label', strings.color + ' #' + value);
            swatch.setAttribute('aria-pressed', String(color.toLowerCase() === '#' + value.toLowerCase()));
            swatch.title = '#' + value;
            swatch.style.setProperty('--swatch', '#' + value);
          }
        }
      } else if (kind === 'gradient') gradientFields(fields, backgroundDraft?.value ?? gradient, update);
      else assetControls(fields);
      const actions = buttonRow(fields);
      actions.hidden = !backgroundDraft?.value;
      control(actions, labels.cancel, () => { discardBackground(); refresh(); });
      control(actions, strings.apply, applyBackground);
      if (previous && kind !== previous) animateSlideChange(fields, { opacity: .35 }, { opacity: 1 });
    }
    show(backgroundDraft?.kind ?? current.type, previousFill);
  }

  function gradientFields(parent, value, stage) {
    const sample = create('div', parent, undefined, 'slide-gradient-sample');
    const geometry = fieldsGrid(parent);
    const draw = () => { sample.style.backgroundImage = gradientImage(value); };
    const update = (changes) => {
      value = { ...value, ...changes };
      stage(value);
      draw();
      return true;
    };
    field(geometry, strings.gradientType, 'select', value.gradientKind, (gradientKind) => {
      update({ gradientKind, angle: value.angle ?? 0 });
      angle.closest('.slide-editor-field').hidden = gradientKind === 'radial';
    }, { items: [['linear', strings.linearGradient], ['radial', strings.radialGradient]] });
    const angle = field(geometry, strings.angle, 'number', round(value.angle ?? 0), (angle) => update({ angle }),
      { min: 0, max: 360, step: .01, unit: '°', coarse: { step: 15 },
        preview: (angle) => view.paintBackground({ ...value, angle }) });
    angle.closest('.slide-editor-field').hidden = value.gradientKind === 'radial';

    const row = create('div', parent, undefined, 'slide-gradient-stop-tools');
    const stopItems = () => value.stops.map((stop, i) => [String(i), round(stop.offset) + '%']);
    const stopPicker = field(row, strings.gradientStop, 'select', '0', () => editStop(), { items: stopItems() });
    const plus = control(row, strings.addGradientStop, () => {
      const stops = [...value.stops];
      const gaps = stops.slice(1).map((stop, i) => stop.offset - stops[i].offset);
      const left = gaps.indexOf(Math.max(...gaps));
      const offset = Number(((stops[left].offset + stops[left + 1].offset) / 2).toFixed(3));
      const color = '#' + [1, 3, 5].map((i) => Math.round((parseInt(stops[left].color.slice(i, i + 2), 16) +
        parseInt(stops[left + 1].color.slice(i, i + 2), 16)) / 2).toString(16).padStart(2, '0')).join('');
      const opacity = ((stops[left].opacity ?? 100) + (stops[left + 1].opacity ?? 100)) / 2;
      stops.splice(left + 1, 0, { offset, color, opacity });
      update({ stops });
      updateStops(left + 1);
      editStop();
    }, 'plus');
    const minus = control(row, strings.removeGradientStop, () => {
      const index = Number(stopPicker.value);
      const stops = value.stops.filter((_, i) => i !== index);
      update({ stops });
      updateStops(Math.min(index, stops.length - 1));
      editStop();
    }, 'delete');
    const fields = fieldsGrid(parent);
    function updateStops(index) {
      stopPicker.replaceChildren(...stopItems().map(([key, label]) => new Option(label, key)));
      stopPicker.value = String(index);
      minus.disabled = value.stops.length <= 2;
    }
    function editStop() {
      fields.replaceChildren();
      const index = Number(stopPicker.value);
      const stop = value.stops[index];
      const stopsWith = (changes) => value.stops.map((item, i) => i === index ? { ...item, ...changes } : item);
      const changeStop = (changes) => update({ stops: stopsWith(changes) });
      field(fields, strings.color, 'color', stop.color, (color) => changeStop({ color }));
      const min = value.stops[index - 1]?.offset ?? 0;
      const max = value.stops[index + 1]?.offset ?? 100;
      const position = field(fields, strings.stopPosition, 'number', stop.offset, (offset) => {
        changeStop({ offset });
        updateStops(index);
        return true;
      }, { min, max, step: .001, unit: '%', coarse: { min, max, step: 1 },
        preview: (offset) => view.paintBackground({ ...value, stops: stopsWith({ offset }) }) });
      if (min === max) position.closest('.slide-editor-field').querySelectorAll('input, button').forEach((node) => { node.disabled = true; });
    }
    plus.className = minus.className = 'slide-gradient-stop-action';
    updateStops(0);
    editStop();
    draw();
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
      if (key === 'rotate' && item.shadow) node.style.filter = slideShadow(item.shadow, data.width, value);
      if (outline) outline.style[property] = visual;
    }
    for (const [key, scale] of [['x', data.width], ['y', data.height], ['w', data.width], ['h', data.height]]) {
      const position = key === 'x' || key === 'y';
      const current = round(item[key] * scale / EMU);
      const fieldMin = position ? -56 : 0.01;
      field(geometry, strings[key], 'number', current, (value, group) => change({ [key]: value }, shape(), active(), group), {
        min: fieldMin, max: 112, step: 0.01, unit: 'in',
        caption: { x: 'X', y: 'Y', w: strings.width, h: strings.height }[key],
        coarse: { min: position ? Math.max(fieldMin, Math.min(0, Math.floor(current))) : Math.min(.25, Math.max(.01, current)),
          max: Math.min(112, Math.max(Math.ceil(scale / EMU), Math.ceil(current))), step: .25 },
        preview: (value) => preview(key, value)
      });
    }
    if (!item.chart && !item.table) field(view.desktop ? geometry : parent, strings.angle, 'number', round(item.rotation),
      (rotate, group) => change({ rotate }, shape(), active(), group),
      { min: -360, max: 360, step: 0.01, unit: '°', coarse: { min: Math.min(0, item.rotation), max: 360, step: 15 },
        preview: (angle) => preview('rotate', angle) });
    const align = details(parent, strings.alignToSlide);
    for (const [key, names] of [['x', ['left', 'center', 'right']], ['y', ['top', 'middle', 'bottom']]]) {
      const row = buttonRow(align);
      names.forEach((name, index) => control(row, strings[name], () => alignObject(key, index)));
    }
  }

  function paintFields(item) {
    const parent = item.paragraphs.length ? details(body, strings.fill) : sectionFields(body);
    const fillFields = fieldsGrid(parent);
    field(fillFields, strings.fill, 'color', hex(item.background),
      (fill, group) => change({ fill, fillOpacity: item.fillOpacity }, shape(), active(), group));
    if (item.background) field(fillFields, strings.opacity, 'number', round(item.fillOpacity),
      (fillOpacity, group) => change({ fillOpacity }, shape(), active(), group), {
      min: 0, max: 100, step: 0.01, unit: '%', coarse: { step: 5 }, preview: (value) => {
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
    field(strokeFields, strings.borderColor, 'color', hex(item.stroke),
      (stroke, group) => change(withStroke(item, { stroke }), shape(), active(), group));
    field(strokeFields, strings.width, 'number', round(item.strokeWidth / 12700),
      (strokeWidth, group) => change({ strokeWidth }, shape(), active(), group),
      { min: 0, max: 30, step: 0.01, unit: 'pt', coarse: { step: 1 },
        preview: (strokeWidth) => previewNumberChange({ strokeWidth }) });
    const lineStyle = field(strokeFields, strings.borderStyle, 'select', borderPatterns.includes(item.strokeDash) ? item.strokeDash : '',
      (strokeDash) => change(withStroke(item, { strokeDash })),
      { placeholder: true, items: [['', strings.borderStyle], ...borderPatterns.map((key) => [key, key === 'solid' ? strings.solidLine : strings[key]])] });
    lineStyle.className = 'slide-border-pattern';
    control(border, strings.noBorder, () => change({ stroke: 'none' })).disabled = !item.stroke;
    if (['rect', 'roundRect'].includes(item.preset)) {
      field(parent, strings.corners, 'checkbox', item.preset === 'roundRect', (round) => change({ shape: round ? 'roundRect' : 'rect' }));
    }
    const shadow = details(parent, strings.shadow);
    field(shadow, strings.showShadow, 'checkbox', item.shadow, (shadow) => change({ shadow }));
    if (!item.shadow) return;
    const controls = fieldsGrid(shadow);
    field(controls, strings.shadowColor, 'color', item.shadow.color,
      (color, group) => change({ shadow: { color } }, shape(), active(), group));
    for (const [key, label, caption, max, unit, step] of [
      ['opacity', strings.shadowOpacity, strings.opacity, 100, '%', 5],
      ['blur', strings.shadowBlur, strings.shadowBlur, 200, 'pt', 1],
      ['distance', strings.shadowDistance, strings.shadowDistance, 200, 'pt', 1],
      ['direction', strings.shadowDirection, strings.angle, 360, '°', 15]
    ]) {
      field(controls, label, 'number', round(item.shadow[key]), (value, group) =>
        change({ shadow: { [key]: value } }, shape(), active(), group),
      { min: 0, max, step: .01, unit, caption,
        coarse: { max: key === 'blur' || key === 'distance' ? Math.max(24, Math.ceil(item.shadow[key])) : max,
          start: DEFAULT_SHADOW[key], step },
        preview: (value) => previewNumberChange({ shadow: { [key]: value } }) });
    }
  }

  function textFields(item) {
    const original = textOf(item);
    const textPanel = create('div', body, undefined, 'slide-text-inspector');
    const editor = create('textarea', textPanel);
    editor.setAttribute('aria-label', labels.kinds.text);
    editor.rows = 2;
    editor.maxLength = 5000;
    editor.value = original;
    if (detailRange && detailRange.end > original.length) detailRange = undefined;
    if (detailRange) editor.setSelectionRange(detailRange.start, detailRange.end);
    liveText(editor, (value, group) => {
      const current = shape();
      if (!editor.isConnected || !current) return;
      const patch = slideTextPatch(textOf(current), value);
      if (!patch) return;
      const previous = detailRange;
      detailRange = { start: editor.selectionStart, end: editor.selectionEnd };
      if (change({ textPatches: [patch] }, current, active(), group)) {
        heading.textContent = heading.title = inspectorTitle(shape());
        updateTextValues();
      } else detailRange = previous;
    });
    function rememberRange() {
      const start = editor.selectionStart, end = editor.selectionEnd;
      if (!editor.isConnected) return;
      const range = editor.value === textOf(shape()) ? { start, end } : undefined;
      if (range?.start === detailRange?.start && range?.end === detailRange?.end) return;
      detailRange = range;
      showFormatSelection(selectionNode(), detailRange);
      updateTextValues();
    }
    editor.onselect = rememberRange;
    editor.onpointerup = rememberRange;
    editor.onkeyup = rememberRange;
    function style(changes, group = {}) {
      if (editor.value !== textOf(shape())) { status(strings.textEditFailed); return false; }
      const range = changes.verticalAlign === undefined && textScope(detailRange);
      if (!change(range ? { ...changes, textRange: range } : changes, shape(), active(), group)) return false;
      if (changes.fontSize === undefined) updateTextValues();
      return true;
    }
    function scopedRuns() {
      const range = textScope(detailRange);
      let offset = 0;
      return shape().paragraphs.flatMap((paragraph) => {
        const runs = paragraph.runs.filter((run) => {
          const start = offset;
          offset += run.text.length;
          return run.text !== '\n' && (!range || (range.start < offset && start < range.end));
        });
        offset++;
        return runs;
      });
    }
    const common = (key, runs = scopedRuns()) => runs.every((run) => run[key] === runs[0]?.[key]) ? runs[0]?.[key] : undefined;
    const typography = create('div', textPanel, undefined, 'slide-text-formatting');
    const metrics = create('div', typography, undefined, 'slide-fields-grid slide-text-metrics');
    const fontLabel = create('label', metrics, undefined, 'slide-editor-field');
    create('span', fontLabel, strings.font);
    const showFace = fontPicker(fontLabel, strings.font, create, (fontFace) => {
      if (!style({ fontFace })) return false;
      customFont.hidden = true;
    }, { placeholder: strings.mixed, custom: { label: strings.customFont, open: openCustomFont } });
    let showSize;
    numberField(metrics, strings.fontSize, common('size'), (fontSize, group) => style({ fontSize }, group),
      { min: 4, max: 300, step: 0.01, unit: 'pt', placeholder: strings.mixed,
        coarse: { max: 96, start: 24, step: 2 },
        preview: (fontSize) => {
          const range = textScope(detailRange);
          previewNumberChange(range ? { fontSize, textRange: range } : { fontSize });
        },
        onBind: (update) => { showSize = update; } });
    const customFont = create('form', typography, undefined, 'slide-custom-font');
    const fontName = create('input', customFont);
    fontName.type = 'text';
    fontName.required = true;
    fontName.maxLength = 100;
    fontName.spellcheck = false;
    fontName.setAttribute('aria-label', strings.customFont);
    fontName.placeholder = strings.customFont;
    const applyFont = control(customFont, strings.apply, undefined, 'check');
    applyFont.type = 'submit';
    let fontSelect;
    function closeCustomFont() {
      customFont.hidden = true;
      fontSelect.focus({ preventScroll: true });
    }
    control(customFont, labels.cancel, closeCustomFont, 'close');
    customFont.hidden = true;
    function openCustomFont(select) {
      fontSelect = select;
      fontName.value = '';
      applyFont.disabled = true;
      customFont.hidden = false;
      fontName.focus();
    }
    fontName.oninput = () => { applyFont.disabled = !fontName.value.trim(); };
    customFont.onsubmit = (event) => {
      event.preventDefault();
      const fontFace = fontName.value.trim();
      if (fontFace && style({ fontFace })) closeCustomFont();
    };
    customFont.onkeydown = (event) => {
      if (event.key !== 'Escape' || event.isComposing) return;
      event.preventDefault();
      closeCustomFont();
    };

    const appearance = create('div', typography, undefined, 'slide-text-appearance');
    const emphases = create('div', appearance, undefined, 'slide-segmented');
    emphases.setAttribute('role', 'group');
    emphases.setAttribute('aria-label', strings.textStyle);
    const toggles = textStyles.map((key) => [key, control(emphases, strings[key], () => style({ [key]: !common(key) }), key)]);
    const colorControl = control(appearance, strings.textColor, () => {
      chooseColor(colorControl, strings.textColor, common('color'), (color, group) => color && style({ color }, group));
    });
    colorControl.className = 'slide-format-swatch';
    colorControl.setAttribute('aria-label', strings.textColor);
    colorControl.title = strings.textColor;
    colorControl.textContent = '';

    const commands = create('div', typography, undefined, 'slide-text-alignment');
    const alignment = create('div', commands, undefined, 'slide-segmented');
    alignment.setAttribute('role', 'group');
    alignment.setAttribute('aria-label', strings.align);
    const directions = alignments.map((key) => [key, control(alignment, strings[key], () => style({ align: key }), key)]);
    const vertical = create('div', commands, undefined, 'slide-segmented');
    vertical.setAttribute('role', 'group');
    vertical.setAttribute('aria-label', strings.verticalAlign);
    const anchors = ['top', 'middle', 'bottom'].map((key) =>
      [key, control(vertical, strings[key], () => style({ verticalAlign: key }), key)]);

    function updateTextValues() {
      const runs = scopedRuns();
      showFace(common('font', runs));
      showSize(common('size', runs));
      setSwatch(colorControl, common('color', runs));
      for (const [key, button] of toggles) button.setAttribute('aria-pressed', String(common(key, runs) ?? 'mixed'));
      const current = shape();
      const anchor = { t: 'top', ctr: 'middle', b: 'bottom' }[current.verticalAlign] || 'top';
      for (const [key, button] of anchors) button.setAttribute('aria-pressed', String(key === anchor));
      let offset = 0;
      const values = new Set();
      const range = textScope(detailRange);
      for (const paragraph of current.paragraphs) {
        const end = offset + paragraph.runs.reduce((length, run) => length + run.text.length, 0);
        if (!range || (range.start <= end && offset < range.end)) {
          values.add(textAlign[paragraph.align] || 'left');
        }
        offset = end + 1;
      }
      for (const [key, button] of directions) button.setAttribute('aria-pressed', String(values.size === 1 && values.has(key)));
    }
    updateTextValues();
  }

  function pictureFields(item) {
    const issue = item.photo?.issue || selectionNode()?.dataset.imageIssue;
    assetControls(sectionFields(body), item, issue);
    if (issue || !item.photo?.source) return;
    const row = buttonRow(body);
    async function applyFit(calculate) {
      const current = shape(), page = active();
      const request = {};
      pictureFitRequests.set(current, request);
      try {
        const geometry = await calculate(current);
        if (pictureFitRequests.get(current) === request && data.slides[page]?.shapes.includes(current)) change(geometry, current, page);
      } catch (reason) { if (pictureFitRequests.get(current) === request) error(reason); }
    }
    for (const fit of ['cover', 'contain', 'stretch']) {
      control(row, strings[fit], () => applyFit((current) => fit === 'stretch' ?
        trimPicture(pictureModel(current), { l: 0, r: 0, t: 0, b: 0 }) :
        imageFit(current.photo.source, current.w * data.width / (current.h * data.height), fit)));
    }
    control(row, strings.restoreRatio, () => applyFit(async (current) => {
      const ratio = await imageAspect(current.photo.source);
      const oldWidth = current.w * data.width / EMU, oldHeight = current.h * data.height / EMU;
      const w = Math.min(oldWidth, oldHeight * ratio), h = w / ratio;
      return { x: current.x * data.width / EMU + (oldWidth - w) / 2,
        y: current.y * data.height / EMU + (oldHeight - h) / 2, w, h, crop: {}, inset: {} };
    }));
    const parent = details(body, strings.crop);
    parent.dataset.pictureCrop = '';
    parent.ontoggle = () => { if (parent.isConnected) drawSelection(); };
    const fields = fieldsGrid(parent);
    const margins = pictureModel(item).margins;
    for (const [key, label] of [['l', 'left'], ['t', 'top'], ['r', 'right'], ['b', 'bottom']]) {
      const geometry = (value) => {
        const model = pictureModel(shape());
        return trimPicture(model, { ...model.margins, [key]: value });
      };
      field(fields, strings[label], 'number', round(margins[key]), (value, group) => {
        return change(geometry(value), shape(), active(), group);
      },
        { min: -2147483, max: 99, step: 0.01, unit: '%', coarse: { min: Math.min(0, Math.floor(margins[key])), step: 1 }, preview: (value) => {
          const next = geometry(value);
          if (next.w >= .001 && next.h >= .001) previewCrop(next);
        } });
    }
  }

  function renderFormat(previousFill, backgroundKinds) {
    const item = shape();
    heading.textContent = showLayers ? strings.layers : item ? inspectorTitle(item) : strings.background;
    heading.title = heading.textContent;
    typeIcon.replaceChildren(slideIcon(showLayers ? 'layers' : objectIcon(item)));
    layerButton.hidden = !slide().shapes.length;
    layerButton.setAttribute('aria-expanded', String(showLayers));
    backgroundButton.hidden = !item;
    if (showLayers) {
      const layers = create('div', body, undefined, 'slide-layer-list');
      layers.id = 'slide-layer-list';
      layerButton.setAttribute('aria-controls', layers.id);
      for (const object of [...slide().shapes].reverse()) {
        const button = labeledControl(layers, inspectorTitle(object), (event) => {
          if (select(object.id) && event.detail === 0) layerButton.focus({ preventScroll: true });
        }, objectIcon(object));
        if (object.id === selected) button.setAttribute('aria-current', 'true');
      }
      return;
    }
    layerButton.removeAttribute('aria-controls');
    if (!item) { backgroundFields(previousFill, backgroundKinds); return; }
    if (item.picture) pictureFields(item);
    else if (item.chart || item.table) {
      if (item.dataEditable) {
        const button = labeledControl(body, strings.editData, () => editData(item), 'table');
        button.className = 'slide-data-action';
        const count = item.chart ? [item.chart.categories.length, item.chart.series.length] : [item.table.length, item.table[0].length];
        create('span', button, count.join(' × '));
      } else create('div', body, item.chart ? strings.externalChart : strings.complexTable, 'slide-data-unavailable');
    } else {
      if (item.paragraphs.length) textFields(item);
      paintFields(item);
    }
    geometryFields(item);
    const layerOrder = details(body, strings.layerOrder);
    const layerButtons = fieldsGrid(layerOrder);
    for (const [layer, label, icon, disabled] of layerCommands(item)) {
      const button = labeledControl(layerButtons, label, () => {
        const focused = document.activeElement === button;
        if (!change({ layer }, item) || !focused) return;
        const next = body.querySelector('button[data-layer="' + layer + '"]');
        (next.disabled ? next.closest('details').firstElementChild : next).focus({ preventScroll: true });
      }, icon);
      button.dataset.layer = layer;
      button.disabled = disabled;
    }
    const commands = fieldsGrid(body);
    commands.classList.add('slide-object-actions');
    labeledControl(commands, strings.duplicateObject, duplicateObject, 'duplicate').disabled = !!item.chart && !item.dataEditable;
    labeledControl(commands, strings.deleteObject, deleteObject, 'delete').className = 'slide-delete-object';
  }

  function locate(entry) {
    const page = data.slides.findIndex((candidate) => candidate.id === entry.slideId);
    if (page === -1) return undefined;
    const item = data.slides[page].shapes.find((object) => object.id === entry.objectId);
    return { page, item, missing: !!entry.objectId && !item };
  }

  function focusSlide(entry, current) {
    if (locked || saving || pendingBatch || selectingArea || backgroundDraft?.value || adjustment.active() ||
        document.querySelector('dialog[open]') || !inline.finish()) return 'busy';
    // Page numbers and rectangles from an older version can point to unrelated content.
    const exact = current && !dirty();
    const slideId = entry.slideId || (exact && data.slides[entry.slide - 1]?.id);
    const target = locate({ ...entry, slideId });
    if (!target) return 'missingPage';
    view.zoom.reset();
    if (target.page !== active()) navigate(target.page);
    if (target.page !== active()) return 'busy';
    const missing = target.missing || (entry.elementId && entry.elementId !== target.item?.label);
    selected = missing ? undefined : target.item?.id;
    highlightBounds = !missing && exact ? entry.bounds : undefined;
    highlighted = entry.id;
    detailRange = undefined;
    open(undefined);
    (selectionNode() || canvas).focus({ preventScroll: true });
    return missing ? 'missingObject' : exact ? 'ok' : 'changed';
  }

  function focusComment(entry) {
    const target = locate(entry);
    if (!target) return;
    view.zoom.reset();
    if (target.page !== active()) navigate(target.page);
    if (target.page !== active()) return;
    selected = target.item?.id;
    highlightBounds = entry.bounds;
    highlighted = target.missing ? undefined : entry.id;
    refresh();
    const link = body.querySelector('[data-comment-id="' + entry.id + '"]');
    link?.focus({ preventScroll: true });
    link?.closest('article').scrollIntoView({ block: 'nearest' });
  }

  function drawPins() {
    const frame = canvas.parentElement;
    frame.querySelectorAll('.slide-review-pin').forEach((pin) => pin.remove());
    const openPages = new Set(comments.filter((entry) => !entry.resolved).map((entry) => entry.slideId));
    commentsButton.toggleAttribute('data-has-comments', openPages.size > 0);
    view.thumbnails.forEach((node, i) => node.toggleAttribute('data-has-comments', openPages.has(data.slides[i].id)));
    if (locked || section === 'format' || inline.active() || (!section && selected)) return;
    const groups = new Map();
    for (const entry of comments) {
      if (entry.slideId !== slide().id || entry.resolved || draftMatch(entry, currentDrafts)) continue;
      const { item, missing } = locate(entry);
      if (missing) continue;
      const anchor = item || entry.bounds;
      const key = anchor ? Math.round(anchor.x * 10) + ':' + Math.round(anchor.y * 10) : 'slide';
      if (!groups.has(key)) groups.set(key, { anchor, entries: [] });
      groups.get(key).entries.push(entry);
    }
    for (const { anchor, entries: group } of groups.values()) {
      const pin = control(frame, strings.comments + ' (' + group.length + ')', () => {
        wholeDeck = false;
        open('comments');
        focusComment(group[0]);
      }, 'annotate');
      pin.className = 'slide-review-pin';
      if (group.length > 1) create('span', pin, String(group.length));
      pin.anchor = anchor;
    }
    placeSlidePins(frame);
  }

  function addComment(target, text) {
    const id = Array.from(crypto.getRandomValues(new Uint8Array(16)), (value) => value.toString(16).padStart(2, '0')).join('');
    const entry = { id, slideId: target.slideId || slide().id, objectId: target.objectId,
      bounds: target.objectId ? undefined : target.bounds, comment: text, resolved: false };
    return commit({ comments: [...comments, entry] }) ? id : undefined;
  }

  function canComment() {
    if (comments.length < 500) return true;
    error(strings.commentLimit);
    return false;
  }

  function pageOrder(items) {
    const order = new Map(data.slides.map((item, index) => [item.id, index]));
    return items.sort((a, b) => (order.get(a.slideId) ?? Infinity) - (order.get(b.slideId) ?? Infinity));
  }

  function excerpt(item) {
    if (item.chart) return [item.chart.title, ...item.chart.series.map((series) => series.name)].filter(Boolean).join(' · ');
    if (item.table) return item.table[0]?.join(' · ') || '';
    return item.alt || textOf(item);
  }

  function describeTarget(entry) {
    const target = locate(entry);
    if (!target || target.missing) return;
    const { item, page } = target;
    const { bounds, insert } = entry;
    const pageLabel = (insert?.type === 'slide' ? labels.afterPage : labels.page).replace('{0}', page + 1);
    const shapes = data.slides[page].shapes;
    const content = item ? excerpt(item) : !bounds ? shapes.map(excerpt).find(Boolean)?.slice(0, 180) : shapes.filter((shape) =>
      shape.x < bounds.x + bounds.w && shape.x + shape.w > bounds.x &&
      shape.y < bounds.y + bounds.h && shape.y + shape.h > bounds.y).map(excerpt).filter(Boolean).join('\n');
    const detail = item ? inspectorTitle(item) : insert && insert.type !== 'slide' ?
      labels.insert + ' ' + labels.kinds[presetKey(insert.type, insert.preset)] : bounds ? strings.areaComment : undefined;
    return { kind: 'slide', slide: page + 1, slideId: entry.slideId, objectId: item?.id,
      elementId: item?.label && item.label.length <= 256 ? item.label : undefined, excerpt: content?.slice(0, 1000) || undefined,
      bounds, insert, location: (detail ? pageLabel + ' · ' + detail : pageLabel).slice(0, 1000) };
  }

  function checkDrafts() {
    if (!outdated.length) return;
    reviewDrafts(reviewUi, outdated, (entry) => {
      const target = entry.slideId && describeTarget(entry);
      if (!target || target.elementId !== entry.elementId) return;
      return { revision: { id: entry.id, version: entry.version }, target, comment: entry.comment };
    }, (items, finish) => {
      revisionResult = finish;
      deliver(items);
    });
  }

  function inspectLayout() {
    const object = (page, id) => data.slides[page - 1].shapes.find((shape) => shape.id === id);
    const title = (page, id) => id === 'background' ? strings.background :
      object(page, id) ? inspectorTitle(object(page, id)) : labels.page.replace('{0}', page);
    const describe = (page, issue) => [issue.element, issue.with].filter(Boolean).map(id => title(page, id)).join(' / ');
    reviewLayout(reviewUi, view.measure, describe, (page, issue) => {
      view.zoom.reset();
      navigate(page - 1);
      select(object(page, issue.element)?.id, true, false);
      (selectionNode() || canvas).focus({ preventScroll: true });
    }, (page, issue, comment) => {
      if (!canComment()) return false;
      const target = { slideId: data.slides[page - 1].id, objectId: object(page, issue.element)?.id };
      const id = addComment(target, comment.slice(0, 2000));
      if (!id) return false;
      deckFilter = 'open';
      focusComment({ ...target, id });
      return true;
    });
  }

  function send() {
    const items = [];
    for (const entry of pageOrder(comments.filter((item) => queued.has(item.id)))) {
      if (draftFor(entry)) continue;
      const target = describeTarget(entry);
      if (!target || entry.resolved) { error(strings.missingElement); return; }
      items.push({ comment: entry.comment, target });
    }
    if (items.length) deliver(items);
  }

  function deliver(items) {
    pendingBatch = items;
    toolbar.inert = workbench.inert = true;
    refresh();
    report('slideCommentBatch', {});
  }

  function queueComments() {
    if (!queued.size || pendingBatch || queued.size > remaining) return;
    save(send);
  }
  function acknowledgeBatch(message) {
    if (!pendingBatch) return;
    const finish = revisionResult;
    revisionResult = undefined;
    if (finish && !message) {
      const ids = new Set(pendingBatch.map((input) => input.revision.id));
      outdated = outdated.filter((entry) => !ids.has(entry.id));
    }
    pendingBatch = undefined;
    toolbar.inert = workbench.inert = false;
    if (!message && !finish) {
      queued.clear();
      if (deckFilter === 'selected') deckFilter = 'open';
    }
    refresh();
    finish?.(message);
    status(message || (finish ? strings.draftSynced : strings.queued));
  }

  function pageCommentField() {
    const slideId = slide().id;
    const form = create('form', body, undefined, 'slide-inspector-composer slide-page-comment');
    const input = create('textarea', form);
    input.rows = 1;
    input.maxLength = 2000;
    input.placeholder = strings.pageCommentPrompt;
    input.setAttribute('aria-label', strings.pageCommentPrompt);
    input.value = pageCommentDrafts.get(slideId) || '';
    const check = control(form, strings.keepPageComment, undefined, 'check');
    check.type = 'submit';
    check.disabled = !input.value.trim();
    input.oninput = () => {
      if (input.value) pageCommentDrafts.set(slideId, input.value);
      else pageCommentDrafts.delete(slideId);
      check.disabled = !input.value.trim();
    };
    input.onkeydown = (event) => {
      if (!event.isComposing && (event.ctrlKey || event.metaKey) && event.key === 'Enter') {
        event.preventDefault();
        form.requestSubmit();
      }
    };
    form.onsubmit = (event) => {
      event.preventDefault();
      const text = input.value.trim();
      if (!text || !canComment()) return;
      pageCommentDrafts.delete(slideId);
      const id = addComment({ slideId }, text);
      if (!id) { pageCommentDrafts.set(slideId, input.value); return; }
      // Reveal the page comment even if the list was filtered to an object.
      if (selectingArea) areaMode();
      if (selected) select(undefined);
      const link = body.querySelector('[data-comment-id="' + id + '"]');
      link.focus({ preventScroll: true });
      if (link === body.querySelector('[data-comment-id]')) body.scrollTop = 0;
      else link.closest('article').scrollIntoView({ block: 'nearest' });
    };
  }

  function switchScope(deck) {
    if (wholeDeck === deck) return;
    wholeDeck = deck;
    if (deck && selectingArea) areaMode();
    status();
    moveLiquidIndicator(scopeIndicator, () => refresh());
  }

  function setQueued(ids, checked) {
    if (checked && ids.filter((id) => !queued.has(id)).length + queued.size > remaining) {
      status(strings.queueLimit.replace('{0}', remaining));
      return false;
    }
    status();
    for (const id of ids) {
      if (checked) queued.add(id);
      else queued.delete(id);
    }
    if (deckFilter === 'selected' && wholeDeck) refresh();
    else updateQueueAction();
    return true;
  }

  function draftFor(entry) {
    return draftMatch(entry, currentDrafts) || draftMatch(entry, outdated);
  }

  function showDraftState(row, entry) {
    const draft = draftFor(entry);
    row.querySelector('.slide-draft-state, .slide-editor-field')?.remove();
    if (draft) {
      const current = currentDrafts.includes(draft);
      const text = current ? strings.inDraft + ' #' + draft.number : strings.needsReview;
      const state = create('span', row, text, 'slide-draft-state');
      state.toggleAttribute('data-outdated', !current);
      state.title = current ? strings.queued : strings.draftCheck;
      return;
    }
    const checkbox = field(row, strings.queueComment, 'checkbox', queued.has(entry.id), (checked) => setQueued([entry.id], checked));
    checkbox.setAttribute('aria-label', strings.queueComment);
  }

  function deckComments() {
    if (deckFilter === 'selected' && !queued.size) deckFilter = 'open';
    const filters = create('div', body, undefined, 'slide-review-filters');
    filters.setAttribute('role', 'group');
    filters.setAttribute('aria-label', strings.status);
    const open = comments.filter((entry) => !entry.resolved);
    for (const [key, label, count] of [['open', strings.openComments, open.length],
      ['resolved', strings.resolved, comments.length - open.length], ['selected', strings.selectedComments, queued.size]]) {
      const button = control(filters, '', (event) => {
        if (deckFilter === key) return;
        deckFilter = key;
        refresh();
        if (!event.detail) body.querySelector('[data-filter="' + key + '"]').focus({ preventScroll: true });
      });
      create('span', button, label);
      create('span', button, count);
      button.dataset.filter = key;
      button.setAttribute('aria-pressed', String(deckFilter === key));
    }
    if (deckFilter === 'open') {
      const all = field(filters, strings.selectAllComments, 'checkbox', false, (checked) => {
        const ids = Array.from(body.querySelectorAll('.slide-comment-target:has(input) .slide-comment-jump'),
          link => link.dataset.commentId);
        if (!setQueued(ids, checked)) return false;
        for (const input of body.querySelectorAll('.slide-comment-target input')) input.checked = checked;
      });
      all.setAttribute('aria-label', strings.selectAllComments);
      all.title = strings.selectAllComments;
    }
    const visible = deckFilter === 'selected' ? open.filter((entry) => queued.has(entry.id)) :
      deckFilter === 'open' ? open : comments.filter((entry) => entry.resolved);
    if (!visible.length) create('div', body, deckFilter === 'open' ? strings.noOpenComments : strings.noResolvedComments, 'slide-review-empty');
    return pageOrder(visible);
  }

  function renderComments() {
    pageScope.setAttribute('aria-pressed', String(!wholeDeck));
    deckScope.setAttribute('aria-pressed', String(wholeDeck));
    scope.style.setProperty('--slot', wholeDeck ? 1 : 0);
    layerButton.hidden = backgroundButton.hidden = true;
    if (!wholeDeck) {
      pageCommentField();
      if (selected && shape()) {
        const clear = labeledControl(body, inspectorTitle(shape()), () => select(undefined), objectIcon(shape()));
        clear.className = 'slide-review-object';
        clear.setAttribute('aria-label', strings.showAllComments);
        clear.title = strings.showAllComments;
        clear.append(slideIcon('close'));
      }
    }
    const visible = wholeDeck ? deckComments() : comments.filter((comment) => comment.slideId === slide().id && (!selected || comment.objectId === selected))
      .sort((a, b) => Number(a.resolved) - Number(b.resolved));
    const layout = visible.map((entry) => entry.id + ':' + entry.resolved).join(',');
    const changed = body.dataset.commentLayout !== undefined && body.dataset.commentLayout !== layout;
    body.dataset.commentLayout = layout;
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
        showDraftState(targetRow, entry);
      }
      const message = create('p', article, entry.comment);
      const actions = create('div', article, undefined, 'slide-comment-actions');
      if (entry.resolved) create('span', actions, strings.resolved, 'slide-resolved-label');
      control(actions, entry.resolved ? strings.reopen : strings.resolve, () => {
        queued.delete(entry.id);
        commit({ comments: comments.map((item) => item.id === entry.id ? { ...item, resolved: !item.resolved } : item) });
      }, entry.resolved ? 'reset' : 'check');
      control(actions, strings.edit, () => {
        const input = create('textarea', article);
        input.value = message.textContent;
        input.maxLength = 2000;
        input.setAttribute('aria-label', strings.edit);
        liveText(input, (value, group) => {
          const comment = value.trim();
          if (!comment || comments.find((item) => item.id === entry.id)?.comment === comment) return;
          commit({ comments: comments.map((item) => item.id === entry.id ? { ...item, comment } : item) }, group);
        });
        input.addEventListener('blur', () => {
          const current = comments.find((item) => item.id === entry.id) || entry;
          message.textContent = current.comment;
          if (target && !target.missing && !current.resolved && draftFor(entry) !== draftFor(current)) {
            showDraftState(targetRow, current);
            updateQueueAction();
          }
          message.hidden = actions.hidden = false;
          input.remove();
        });
        actions.hidden = true;
        message.hidden = true;
        animateSlideChange(input, { opacity: .35 }, { opacity: 1 });
        input.focus();
      }, 'edit');
      control(actions, strings.delete, () => {
        queued.delete(entry.id);
        commit({ comments: comments.filter((item) => item.id !== entry.id) });
      }, 'delete').className = 'slide-delete-comment';
    }
    updateQueueAction();
    return changed;
  }

  function refresh(fields = true) {
    closeObjectMenu();
    scope.hidden = section !== 'comments';
    context.hidden = !scope.hidden;
    scope.inert = locked || !!saving || !!pendingBatch;
    areaButton.hidden = section !== 'comments' || wholeDeck;
    inspectButton.hidden = section !== 'comments' || !wholeDeck;
    areaButton.setAttribute('aria-pressed', String(selectingArea));
    workbench.classList.toggle('with-layer-list', showLayers);
    signal();
    const wasHidden = starter.hidden;
    starter.hidden = !!section || locked || !!saving || selectingArea || !!slide().layerCount ||
      slide().background.type !== 'solid' || comments.some((item) => item.slideId === slide().id && !item.resolved);
    if (wasHidden && !starter.hidden) revealSlideSurface(starter);
    drawSelection();
    drawPins();
    const caption = readOnly ? strings.saveCopy : strings.save;
    saveButton.title = saveButton.dataset.tip = caption;
    saveButton.setAttribute('aria-label', caption);
    quickSave.title = quickSave.dataset.tip = caption;
    quickSave.setAttribute('aria-label', caption);
    saveLabel.textContent = caption;
    if (!section || !fields) return;
    const contextKey = section === 'comments' && wholeDeck ? 'deck:' + deckFilter :
      (showLayers ? 'layers' : section) + ':' + slide().id + ':' + (selected || '');
    const sameContext = previousContext === contextKey;
    previousContext = contextKey;
    const scroll = sameContext ? body.scrollTop : 0;
    const previousFill = sameContext ? body.querySelector('.slide-background-fields')?.dataset.fill : undefined;
    const backgroundKinds = sameContext ? body.querySelector('.slide-background-kinds') : null;
    const expanded = new Map(Array.from(body.querySelectorAll('details'), (node) => [node.firstElementChild.textContent, node.open]));
    if (backgroundKinds) {
      const bar = backgroundKinds.parentElement;
      while (bar.nextSibling) bar.nextSibling.remove();
    } else body.replaceChildren();
    const commentLayoutChanged = section === 'comments' && renderComments();
    if (section === 'format') {
      delete body.dataset.commentLayout;
      renderFormat(previousFill, backgroundKinds);
    }
    for (const group of body.querySelectorAll('details')) {
      const previous = sameContext ? expanded.get(group.firstElementChild.textContent) : undefined;
      group.open = previous ?? group.dataset.defaultOpen === 'true';
    }
    body.inert = locked || !!saving || !!pendingBatch;
    body.scrollTop = scroll;
    if (!sameContext || commentLayoutChanged) animateSlideChange(body, { opacity: .35 }, { opacity: 1 });
    closeButton.disabled = locked;
    actions.inert = locked || !!saving;
  }

  // A toolbar click or a repaint can leave focus outside the workbench.
  document.onkeydown = (event) => {
    if (locked || saving || pendingBatch || event.defaultPrevented || event.target.closest('dialog') || adjustment.active()) return;
    if (inline.key(event) || event.isComposing) return;
    if ((event.ctrlKey || event.metaKey) && event.key.toLowerCase() === 's') {
      event.preventDefault();
      if (event.target instanceof HTMLInputElement) event.target.blur();
      save();
      return;
    }
    if (event.target.closest('textarea,input,select,[contenteditable]')) return;
    if (view.zoom.key(event)) return;
    if (view.desktop && selected && !selectingArea && section !== 'comments' && !event.altKey && !event.shiftKey &&
        (event.target === document.body || event.target === canvas || event.target === selectionNode())) {
      const modifier = event.ctrlKey || event.metaKey;
      if (modifier && event.key.toLowerCase() === 'd') {
        event.preventDefault();
        if (!event.repeat) duplicateObject();
        return;
      }
      if (!modifier && event.key === 'Delete') {
        event.preventDefault();
        if (!event.repeat) deleteObject();
        return;
      }
    }
    if (view.desktop && !event.altKey && !event.ctrlKey && !event.metaKey && ['PageDown', 'PageUp'].includes(event.key)) {
      event.preventDefault();
      const index = active() + (event.key === 'PageDown' ? 1 : -1);
      if (data.slides[index]) {
        navigate(index);
        canvas.focus({ preventScroll: true });
      }
      return;
    }
    if (event.key === 'Escape') {
      if (objectHandles?.cancel()) { event.preventDefault(); return; }
      if (quickPanels.close(quick.contains(event.target))) { event.preventDefault(); return; }
      if (showLayers) {
        event.preventDefault();
        showLayers = false;
        refresh();
        layerButton.focus({ preventScroll: true });
      } else if (selected) select(undefined);
      else if (section) closeButton.click();
      return;
    }
    const directions = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] };
    if ((section === 'format' || (view.desktop && !section)) && selectionNode() === event.target && Object.hasOwn(directions, event.key)) {
      event.preventDefault();
      const item = shape(), step = event.shiftKey ? .2 : .02;
      const [dx, dy] = directions[event.key];
      change({ x: item.x * data.width / EMU + dx * step, y: item.y * data.height / EMU + dy * step }, item);
      selectionNode()?.focus({ preventScroll: true });
      return;
    }
    const key = event.key.toLowerCase();
    if ((event.ctrlKey || event.metaKey) && !event.altKey && (key === 'z' || key === 'y')) {
      event.preventDefault();
      step(key === 'y' || event.shiftKey ? 1 : -1);
    }
  };
  open(undefined);
  return { select, insert, moveSlide, refresh, saveChunk, acknowledgeSave, receiveAsset, addComment, acknowledgeBatch,
    prepareRequest, persist, focusSlide,
    requestAction,
    openObjectMenu,
    finishText: inline.finish,
    editText,
    getBatch: () => pendingBatch,
    canComment,
    showComments: () => { wholeDeck = false; open('comments'); },
    setDrafts: (marks, value, stale) => {
      currentDrafts = marks;
      if (Number.isInteger(value)) remaining = value;
      outdated = stale;
      // Native persistence may still roll back. Keep the pending selection for retry.
      if (!pendingBatch) {
        for (const entry of comments) if (queued.has(entry.id) && draftFor(entry)) queued.delete(entry.id);
        if (queued.size > remaining) status(strings.queueLimit.replace('{0}', remaining));
      }
      if (section === 'comments' && !body.querySelector('textarea:focus')) {
        refresh();
        return;
      }
      // Updating the other rows must not replace a focused input or interrupt IME composition.
      if (section === 'comments') {
        const entries = new Map(comments.map(entry => [entry.id, entry]));
        for (const row of body.querySelectorAll('.slide-comment-target')) {
          if (!row.querySelector('.slide-editor-field, .slide-draft-state')) continue;
          const entry = entries.get(row.querySelector('.slide-comment-jump').dataset.commentId);
          if (entry) showDraftState(row, entry);
        }
      }
      signal();
      drawPins();
    },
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
    changePage: () => {
      adjustment.dismiss();
      showLayers = false;
      discardBackground(false);
      selected = highlighted = highlightBounds = detailRange = undefined;
      refresh();
    },
    setLock: (value) => {
      if (value) adjustment.dismiss();
      locked = value;
      panel.inert = !section || value;
      tools.inert = value;
      refresh();
      if (!value && assetRequest?.ready) queueMicrotask(applyReadyAsset);
    } };
}
