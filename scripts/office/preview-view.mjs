import { readOfficePreview, readPptxPreview } from './preview.mjs';
import { openPackage } from './package.mjs';
import { drawSlideChart } from './slide-chart-view.mjs';
import { buildInsertPicker, presetKey, slideIcon } from './slide-controls.mjs';
import { bindDraftDrag, decorateDraft, initialDraftBounds, positionDraft } from './slide-draft.mjs';
import { buildSlideEditor, drawPicture } from './slide-editor.mjs';
import { placeSlidePins } from './slide-review.mjs';
import { slideZoom } from './slide-zoom.mjs';
import { gradientImage, slideShadow } from './slide-appearance.mjs';
import { allowsSlideMotion, animateSlideChange, cancelSlideMotion, revealSlideSurface } from './slide-motion.mjs';

const toolbar = document.getElementById('toolbar');
const viewport = document.getElementById('viewport');
const form = document.getElementById('comment');
const note = form.querySelector('textarea');
const commentExcerpt = document.getElementById('comment-excerpt');
const selectionAction = document.getElementById('text-action');
const modeButton = document.getElementById('annotate');
const targetTitle = document.getElementById('target-title');
const heading = document.getElementById('comment-heading');
const pageContext = document.getElementById('target-page');
const assetField = document.getElementById('asset-field');
const imagePath = document.getElementById('image-path');
const placementButton = document.getElementById('placement-action');
const cancelComment = document.getElementById('cancel-comment');
const submitComment = form.querySelector('button[type=submit]');
const requestStatus = element('div', undefined, form, 'slide-request-status');
requestStatus.setAttribute('role', 'status');
requestStatus.hidden = true;
const markDialog = document.getElementById('saved-marks');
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
let placing = false;
let placementHint;
let originalPlacement;
let insertOrigin;
let slideBase;
let slideEditor;
let slideCopy;
let assetChunks = [];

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
  if (!commentAnchor || form.hidden) return;
  const width = visibleViewport?.width ?? innerWidth;
  const height = visibleViewport?.height ?? innerHeight;
  const bottomSheet = format === 'pptx' && width <= 600;
  if (!bottomSheet) viewport.style.removeProperty('--review-height');
  let { x, y } = commentAnchor;
  if (bottomSheet) {
    x = (visibleViewport?.offsetLeft ?? 0) + (width - Math.min(form.offsetWidth, width - overlayMargin * 2)) / 2;
    y = (visibleViewport?.offsetTop ?? 0) + height;
  } else if (format === 'pptx') {
    const stage = viewport.querySelector('.stage').getBoundingClientRect();
    const selection = viewport.querySelector('.request-outline');
    const box = (selection || viewport.querySelector('.stage .slide-frame')).getBoundingClientRect();
    const grip = selection?.querySelector('.draft-move')?.getBoundingClientRect();
    const selectionTop = grip ? Math.min(box.top, grip.top) : box.top;
    const selectionBottom = grip ? Math.max(box.bottom, grip.bottom) : box.bottom;
    const gap = 12, w = form.offsetWidth, h = form.offsetHeight;
    const left = Math.max(visibleViewport?.offsetLeft ?? 0, stage.left) + overlayMargin;
    const top = Math.max(visibleViewport?.offsetTop ?? 0, stage.top) + overlayMargin;
    const right = Math.min((visibleViewport?.offsetLeft ?? 0) + width, stage.right) - overlayMargin;
    const bottom = Math.min((visibleViewport?.offsetTop ?? 0) + height, stage.bottom) - overlayMargin;
    const centreX = box.left + (box.width - w) / 2, centreY = box.top + (box.height - h) / 2;
    const candidates = [[centreX, selectionTop - h - gap], [centreX, selectionBottom + gap],
      [box.right + gap, centreY], [box.left - w - gap, centreY]];
    let leastOverlap = Infinity;
    for (const [cx, cy] of candidates) {
      const px = Math.max(left, Math.min(cx, right - w)), py = Math.max(top, Math.min(cy, bottom - h));
      const overlap = Math.max(0, Math.min(px + w, box.right + gap) - Math.max(px, box.left - gap)) *
        Math.max(0, Math.min(py + h, selectionBottom + gap) - Math.max(py, selectionTop - gap));
      if (overlap < leastOverlap) { leastOverlap = overlap; x = px; y = py; }
      if (!overlap) break;
    }
  }
  position(form, x, y);
  if (bottomSheet) viewport.style.setProperty('--review-height', Math.max(0, form.getBoundingClientRect().top - viewport.getBoundingClientRect().top) + 'px');
}

// The keyboard can change the visible bounds after focus without resizing the layout viewport.
window.addEventListener('resize', positionComment);
visibleViewport?.addEventListener('resize', positionComment);
visibleViewport?.addEventListener('scroll', positionComment);
let lastFormWidth = 0;
new ResizeObserver(([entry]) => {
  const width = entry.contentRect.width;
  if (format === 'pptx' && width && width !== lastFormWidth) fitNote();
  lastFormWidth = width;
  positionComment();
}).observe(form);

function clearTarget() {
  if (submitting) return;
  form.hidden = true;
  selectionAction.hidden = true;
  const wasInserting = !!insertOrigin;
  const previousElement = pending?.elementId;
  const wasReviewing = !!pending && format === 'pptx';
  pending = undefined;
  if (wasReviewing) lockSlideControls(false);
  placing = false;
  placementHint?.setAttribute('hidden', '');
  placementButton.hidden = true;
  originalPlacement = undefined;
  heading.hidden = imagePath.hidden = assetField.hidden = true;
  viewport.style.removeProperty('--review-height');
  imagePath.value = '';
  viewport.querySelector('.request-outline')?.remove();
  viewport.classList.toggle('annotating', mode);
  commentAnchor = undefined;
  cellStart = undefined;
  CSS.highlights?.delete('office-annotation');
  commentExcerpt.textContent = '';
  commentExcerpt.hidden = true;
  for (const cell of viewport.querySelectorAll('td.selected')) cell.classList.remove('selected');
  const cellRange = document.getElementById('cell-range');
  if (cellRange) cellRange.hidden = true;
  if (wasInserting) {
    insertOrigin?.removeAttribute('data-editing');
    insertOrigin?.focus({ preventScroll: true });
    insertOrigin = undefined;
  }
  else if (wasReviewing) {
    const target = viewport.querySelector('.stage [data-element="' + CSS.escape(previousElement || '') + '"]');
    if (target) target.focus({ preventScroll: true });
    else slideEditor?.focusToolbar();
  }
}

function lockSlideControls(locked) {
  for (const tool of toolbar.querySelectorAll('.creation-tools button')) tool.disabled = locked;
  modeButton.disabled = locked;
  const thumbnails = viewport.querySelector('.slides');
  if (thumbnails) thumbnails.inert = locked || !thumbnails.closest('.deck').classList.contains('with-rail');
  const pager = toolbar.querySelector('.slide-navigation');
  if (pager) pager.inert = locked;
  viewport.classList.toggle('writing', locked);
  slideEditor?.setLock(locked);
}

function openComment(target, x, y, range) {
  pending = target;
  if (format === 'pptx') lockSlideControls(true);
  commentAnchor = { x, y };
  selectionAction.hidden = true;
  form.hidden = false;
  note.value = '';
  requestStatus.hidden = true;
  submitComment.textContent = target.insert ? labels.toDraft : labels.add;
  if (format === 'pptx') {
    const action = insertOrigin ? slideEditor.requestAction() : labels.add;
    const type = target.insert?.type;
    const key = type && presetKey(type, target.insert.preset);
    form.toggleAttribute('data-slide-comment', !insertOrigin);
    submitComment.replaceChildren(slideIcon(insertOrigin ? 'submit' : 'check'));
    if (insertOrigin) element('span', action, submitComment);
    submitComment.setAttribute('aria-label', action);
    submitComment.title = action;
    submitComment.disabled = true;
    heading.hidden = false;
    const caption = type ? labels.kinds[key] : insertOrigin ? labels.editor.composePage : target.objectId ? slideEditor?.objectTitle(target.objectId) :
      target.bounds ? labels.editor.areaComment : labels.annotate;
    targetTitle.replaceChildren(slideIcon(key || (insertOrigin ? 'generate' : 'annotate')), element('span', caption || labels.annotate));
    pageContext.textContent = (type === 'slide' ? labels.afterPage : labels.page).replace('{0}', target.slide);
  }
  imagePath.hidden = assetField.hidden = target.insert?.type !== 'image';
  placementButton.hidden = !target.insert || target.insert.type === 'slide';
  note.placeholder = target.insert ? labels.prompts[target.insert.type] : insertOrigin ? labels.editor.pagePrompt : labels.placeholder;
  if (note.placeholder !== labels.placeholder) note.setAttribute('aria-description', note.placeholder);
  else note.removeAttribute('aria-description');
  if (format === 'pptx') {
    note.rows = 1;
    fitNote();
  }
  drawRequestOutline();
  if (range) {
    CSS.highlights?.set('office-annotation', new Highlight(range));
    commentExcerpt.textContent = target.excerpt;
    commentExcerpt.hidden = false;
  }
  positionComment();
  if (format === 'pptx') animateSlideChange(form, { opacity: .25 }, { opacity: 1 });
  note.focus({ preventScroll: true });
}

form.addEventListener('submit', (event) => {
  event.preventDefault();
  if (!pending || !note.value.trim() || submitting) return;
  if (slideEditor && !insertOrigin) {
    const target = pending;
    const comment = note.value.trim();
    if (!slideEditor.canComment()) return;
    if (mode) setAnnotationMode(false);
    clearTarget();
    slideEditor.addComment(target, comment);
    slideEditor.showComments();
    return;
  }
  submitting = true;
  requestStatus.hidden = true;
  note.readOnly = imagePath.readOnly = true;
  placementButton.disabled = true;
  cancelComment.disabled = true;
  form.querySelector('button[type=submit]').disabled = true;
  if (pending.insert?.type === 'image') pending.insert.asset = imagePath.value.trim() || undefined;
  submission = { target: pending, comment: note.value };
  const submit = () => report('annotation', {});
  if (insertOrigin) slideEditor.persist(submit, (message) => window.ackOfficeAnnotation(false, message));
  else submit();
});
function fitNote() {
  note.style.height = 'auto';
  note.style.height = Math.min(note.scrollHeight, 84) + 'px';
}
note.addEventListener('input', () => {
  if (format === 'pptx') {
    submitComment.disabled = submitting || !note.value.trim();
    fitNote();
  }
});
window.getOfficeAnnotation = () => JSON.stringify(submission);
window.ackOfficeAnnotation = (saved, message) => {
  submission = undefined;
  submitting = false;
  note.readOnly = imagePath.readOnly = false;
  placementButton.disabled = false;
  cancelComment.disabled = false;
  form.querySelector('button[type=submit]').disabled = false;
  if (saved) clearTarget();
  else if (insertOrigin) {
    const action = slideEditor.requestAction();
    submitComment.setAttribute('aria-label', action);
    submitComment.title = action;
    submitComment.querySelector('span').textContent = action;
    if (message) {
      requestStatus.hidden = false;
      requestStatus.textContent = message;
    }
    note.focus({ preventScroll: true });
  }
};
cancelComment.onclick = clearTarget;
form.addEventListener('keydown', (event) => {
  if (event.isComposing) return;
  if (event.key === 'Enter' && (event.ctrlKey || event.metaKey)) {
    event.preventDefault();
    form.requestSubmit();
  }
  if (event.key === 'Escape') clearTarget();
});
modeButton.onclick = () => {
  if (submitting || (format === 'pptx' && pending)) { if (!form.hidden) note.focus(); return; }
  clearTarget();
  setAnnotationMode(!mode);
};

function setAnnotationMode(value) {
  mode = value;
  modeButton.setAttribute('aria-pressed', String(mode));
  viewport.classList.toggle('annotating', mode);
  slideEditor?.setAreaMode(mode);
  for (const node of viewport.querySelectorAll('[data-object]')) node.tabIndex = mode || slideEditor ? 0 : -1;
}

window.updateOfficeImages = (paths) => {
  const list = document.getElementById('image-files');
  list.replaceChildren(...paths.map((path) => new Option(path, path)));
};

window.updateSlideTheme = (dark, colors) => {
  const root = document.documentElement;
  root.dataset.dark = String(dark);
  ['--accent', '--on-accent', '--tint', '--on-tint'].forEach((key, index) => {
    const color = colors[index];
    if (typeof color === 'string') root.style.setProperty(key, color);
    else root.style.removeProperty(key);
  });
};

function relativeBox(node, canvas) {
  const frame = canvas.getBoundingClientRect();
  const rect = node.getBoundingClientRect();
  const fraction = (p, origin, size) => Math.max(0, Math.min(1, (p - origin) / size));
  const x = fraction(rect.left, frame.left, frame.width), y = fraction(rect.top, frame.top, frame.height);
  return { x, y, w: fraction(rect.right, frame.left, frame.width) - x, h: fraction(rect.bottom, frame.top, frame.height) - y };
}

function drawRequestOutline() {
  const canvas = viewport.querySelector('.stage .slide');
  canvas?.querySelector('.request-outline')?.remove();
  if (!canvas || !pending?.bounds) return;
  const box = element('div', undefined, canvas, 'request-outline');
  if (pending.insert) {
    decorateDraft(box, pending.insert);
    bindDraftDrag(box, canvas, pending, positionComment, () => placing || submitting);
  }
  positionDraft(box, pending.bounds);
}

function markers() {
  if (markDialog.open) markDialog.close();
  for (const node of viewport.querySelectorAll('.pin, .stage-mark')) node.remove();
  const frame = viewport.querySelector('.stage .slide-frame');
  const groups = new Map();
  for (const mark of marks) {
    if (mark.slideId && format === 'pptx' ? mark.slideId !== data.slides[active].id : mark.slide && mark.slide !== active + 1) continue;
    if (frame && mark.slide) {
      const object = mark.objectId && data.slides[active].shapes.find((shape) => shape.id === mark.objectId);
      const bounds = object || mark.bounds;
      const key = bounds ? bounds.x.toFixed(2) + ',' + bounds.y.toFixed(2) : 'slide';
      if (!groups.has(key)) groups.set(key, []);
      groups.get(key).push({ ...mark, bounds });
      continue;
    }
    const key = mark.location.split(' · ')[0];
    const location = format === 'xlsx' ? key.split(':')[0] : key;
    const anchor = Array.from(viewport.querySelectorAll('[data-location]')).find((node) => node.dataset.location === location);
    if (anchor) element('span', String(mark.number), anchor, 'pin').title = mark.comment;
  }
  for (const group of groups.values()) {
    const first = group[0];
    const label = group.map((mark) => '#' + mark.number + ' ' + mark.label).join(', ');
    const pin = button(String(first.number) + (group.length > 1 ? ' +' + (group.length - 1) : ''), frame, () => {
      const list = markDialog.querySelector('section');
      list.replaceChildren();
      for (const mark of group) {
        const entry = element('article', undefined, list);
        const title = element('strong', undefined, entry);
        element('span', String(mark.number), title, 'mark-number');
        title.append(mark.label);
        element('p', mark.comment, entry);
      }
      markDialog.showModal();
      if (format === 'pptx') revealSlideSurface(markDialog);
    }, label);
    pin.className = 'stage-mark';
    pin.classList.toggle('grouped', group.length > 1);
    pin.anchor = first.bounds;
  }
  if (frame) placeSlidePins(frame);
}

function styleRun(node, run) {
  node.style.fontWeight = run.bold ? '700' : '';
  node.style.fontStyle = run.italic ? 'italic' : '';
  node.style.color = run.color || '';
  if (run.font) node.style.fontFamily = run.font + ', sans-serif';
}

function styleSlideText(node, run, annotate) {
  styleRun(node, run);
  node.style.textDecorationLine = [run.underline && 'underline', run.strike && 'line-through'].filter(Boolean).join(' ');
  if (!annotate) return;
  node.dataset.textSize = String(run.size);
  if (run.font) node.dataset.textFont = run.font;
  if (run.color) node.dataset.textColor = run.color;
  for (const key of ['bold', 'italic', 'underline', 'strike']) node.toggleAttribute('data-text-' + key, run[key]);
  if (run.link) node.dataset.textLink = run.link;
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
  const desktop = document.documentElement.hasAttribute('data-slide-desktop');
  const workbench = element('div', undefined, viewport, 'slide-workbench');
  const deck = element('div', undefined, workbench, 'deck');
  const railTrack = element('div', undefined, deck, 'slide-rail');
  const railClip = element('div', undefined, railTrack, 'slide-rail-clip');
  const rail = element('nav', undefined, railClip, 'slides');
  rail.id = 'slide-thumbnails';
  rail.setAttribute('aria-label', labels.thumbnails);
  const railHeader = desktop ? element('div', undefined, rail, 'slide-rail-header') : null;
  const strip = element('div', undefined, rail, 'thumbnail-strip');
  const stage = element('section', undefined, deck, 'stage');
  const frame = element('div', undefined, stage, 'slide-frame');
  const navigation = element('div', undefined, undefined, 'slide-navigation');
  toolbar.prepend(navigation);
  const narrow = window.matchMedia(desktop ? '(max-width: 560px)' : '(max-width: 760px)');
  const pages = button('', navigation, () => {
    const open = pages.getAttribute('aria-expanded') !== 'true';
    setRail(open);
    if (open) revealCurrent();
  });
  pages.append(slideIcon('pages'));
  const counter = element('span', undefined, railHeader ?? pages);
  counter.setAttribute('aria-live', 'polite');
  pages.className = 'page-switch';
  pages.setAttribute('aria-controls', rail.id);
  function setRail(open) {
    deck.classList.toggle('with-rail', open);
    rail.inert = !open || viewport.classList.contains('writing');
    pages.setAttribute('aria-expanded', String(open));
    if (railHeader) {
      const focused = document.activeElement === pages;
      navigation.hidden = open;
      if (open) railHeader.append(counter, pages);
      else {
        pages.append(counter);
        navigation.prepend(pages);
      }
      if (focused) pages.focus({ preventScroll: true });
    }
  }
  railTrack.addEventListener('transitionend', (event) => {
    if (event.target === railTrack && event.propertyName === 'grid-template-rows') revealCurrent();
  });
  deck.addEventListener('transitionend', (event) => {
    if (event.target === deck && event.propertyName === 'grid-template-columns') revealCurrent();
  });
  setRail(!narrow.matches);
  narrow.onchange = () => setRail(!narrow.matches);
  const previous = button('', navigation, () => show(active - 1), labels.previous);
  previous.append(slideIcon('previous'));
  const next = button('', navigation, () => show(active + 1), labels.next);
  next.append(slideIcon('next'));
  slideResize = new ResizeObserver((entries) => {
    for (const { target, contentRect } of entries) {
      target.resizeSlide(contentRect);
    }
  });
  const thumbnails = [];
  let dragged;
  let dropTarget;
  function clearDrop() {
    dropTarget?.removeAttribute('data-drop-position');
    dropTarget = undefined;
  }

  function dropPosition(event) {
    const target = event.target.closest('.slide-thumbnail');
    if (!dragged || !target || target === dragged || rail.inert || appendPage.disabled) return;
    const from = thumbnails.indexOf(dragged);
    const index = thumbnails.indexOf(target);
    const bounds = target.getBoundingClientRect();
    const before = event.clientY < bounds.top + bounds.height / 2;
    const to = index + Number(!before) - Number(from < index);
    if (from !== to) return { target, from, to, before };
  }

  if (desktop) {
    strip.ondragover = (event) => {
      clearDrop();
      const position = dropPosition(event);
      if (!position) return;
      event.preventDefault();
      event.dataTransfer.dropEffect = 'move';
      dropTarget = position.target;
      dropTarget.dataset.dropPosition = position.before ? 'before' : 'after';
    };
    strip.ondragleave = (event) => {
      if (!strip.contains(event.relatedTarget)) clearDrop();
    };
    strip.ondrop = (event) => {
      const position = dropPosition(event);
      clearDrop();
      if (!position) return;
      event.preventDefault();
      slideEditor.moveSlide(position.to - position.from, position.from);
    };
  }

  function numberThumbnail(item, index) {
    item.setAttribute('aria-label', labels.page.replace('{0}', index + 1));
    item.lastElementChild.textContent = index + 1;
  }
  function buildThumbnails() {
    for (const item of thumbnails) slideResize.unobserve(item.firstElementChild);
    thumbnails.length = 0;
    strip.replaceChildren();
    data.slides.forEach((slide, index) => {
      const item = button('', strip, () => show(thumbnails.indexOf(item)));
      item.className = 'slide-thumbnail';
      if (desktop) {
        item.draggable = true;
        item.ondragstart = (event) => {
          if (appendPage.disabled || !slideEditor.finishText()) { event.preventDefault(); return; }
          dragged = item;
          item.classList.add('dragging');
          event.dataTransfer.effectAllowed = 'move';
          event.dataTransfer.setData('text/plain', '');
        };
        item.ondragend = () => {
          item.classList.remove('dragging');
          dragged = undefined;
          clearDrop();
        };
        item.onkeydown = (event) => {
          if (event.ctrlKey || event.metaKey || !['ArrowUp', 'ArrowDown'].includes(event.key)) return;
          const direction = event.key === 'ArrowUp' ? -1 : 1;
          const index = thumbnails.indexOf(item);
          event.preventDefault();
          if (!thumbnails[index + direction]) return;
          if (event.altKey) slideEditor.moveSlide(direction, index);
          else {
            show(index + direction);
            if (active === index + direction) thumbnails[active].focus({ preventScroll: true });
          }
        };
      }
      const miniature = element('span', undefined, item, 'slide-frame thumbnail');
      miniature.setAttribute('aria-hidden', 'true');
      const preview = element('span', undefined, miniature, 'slide');
      drawSlide(preview, slide, index + 1, false);
      element('span', undefined, item, 'slide-number');
      numberThumbnail(item, index);
      thumbnails.push(item);
      scaleSlide(miniature, preview);
    });
    if (desktop) strip.append(appendPage);
  }

  function updatePages(index, moved) {
    if (!moved) {
      buildThumbnails();
      show(index);
      return;
    }
    const focused = document.activeElement;
    const { from, to } = moved;
    const first = Math.min(from, to), last = Math.max(from, to);
    const before = allowsSlideMotion() && thumbnails.slice(first, last + 1).map((node) => [node, node.getBoundingClientRect()]);
    for (const [node] of before || []) cancelSlideMotion(node);
    const [item] = thumbnails.splice(from, 1);
    thumbnails.splice(to, 0, item);
    strip.insertBefore(item, thumbnails[to + 1] ?? (desktop ? appendPage : null));
    for (let i = first; i <= last; i++) numberThumbnail(thumbnails[i], i);
    show(index, true);
    if (focused === item) item.focus({ preventScroll: true });
    for (const [node, origin] of before || []) {
      const end = node.getBoundingClientRect();
      animateSlideChange(node, { translate: (origin.left - end.left) + 'px ' + (origin.top - end.top) + 'px' },
        { translate: '0px 0px' }, 190);
    }
  }
  const canvas = element('div', undefined, frame, 'slide');
  canvas.tabIndex = -1;
  const zoom = scaleSlide(stage, canvas, frame, desktop);
  const creation = element('div', undefined, undefined, 'creation-tools');
  toolbar.prepend(creation);
  const quick = (type) => {
    const item = button('', creation, () => slideEditor.insert(type), labels.kinds[type]);
    item.append(slideIcon(type));
    item.removeAttribute('title');
    item.dataset.tip = labels.kinds[type];
    return item;
  };
  quick('slide');
  quick('text');
  quick('image');
  const more = button('', creation, undefined, labels.insert);
  more.append(slideIcon('insert'));
  more.className = 'insert-trigger';
  more.removeAttribute('title');
  more.dataset.tip = labels.insert;
  buildInsertPicker(more, labels, (type, preset, direct) => {
    if (direct) slideEditor.insert(type, active, preset);
    else requestInsert(type, preset);
  });
  const railActions = desktop ? null : element('div', undefined, rail, 'rail-actions');
  const moveEarlier = desktop ? null : moveControl(-1, labels.editor.moveSlideEarlier, 'moveEarlier');
  const moveLater = desktop ? null : moveControl(1, labels.editor.moveSlideLater, 'moveLater');
  function moveControl(direction, label, icon) {
    const control = button('', railActions, (event) => {
      if (slideEditor.moveSlide(direction) && control.disabled && event.detail === 0) {
        thumbnails[active].focus({ preventScroll: true });
      }
    }, label);
    control.className = 'rail-move';
    control.append(slideIcon(icon));
    return control;
  }
  const appendPage = button('', railActions ?? strip, () => {
    if (desktop) slideEditor.insert('slide', data.slides.length - 1);
    else slideEditor.insert('slide');
  }, labels.kinds.slide);
  appendPage.className = 'rail-add';
  if (desktop) {
    const tile = element('span', undefined, appendPage, 'thumbnail');
    tile.style.aspectRatio = data.width + ' / ' + data.height;
    tile.append(slideIcon('plus'));
  } else appendPage.append(slideIcon('plus'));
  modeButton.replaceChildren(slideIcon('annotate'));
  modeButton.setAttribute('aria-label', labels.annotate);
  modeButton.dataset.tip = labels.annotate;
  modeButton.hidden = true;
  placementHint = element('span', undefined, toolbar);
  placementHint.id = 'placement-hint';
  placementHint.setAttribute('role', 'status');
  element('span', labels.chooseArea, placementHint);
  button(labels.cancel, placementHint, () => finishPlacement(originalPlacement, commentAnchor.x, commentAnchor.y));
  placementHint.hidden = true;
  placementButton.replaceChildren(slideIcon('place'), element('span', labels.place));
  placementButton.setAttribute('aria-label', labels.place);
  placementButton.title = labels.place;
  placementButton.onclick = () => {
    originalPlacement = { ...pending.bounds };
    placing = true;
    form.hidden = true;
    viewport.style.removeProperty('--review-height');
    placementHint.hidden = false;
    viewport.classList.add('annotating');
    // Coordinate selection starts on the final canvas geometry.
    for (const animation of workbench.getAnimations({ subtree: true })) {
      if (animation.transitionProperty?.startsWith('grid-template-')) animation.finish();
    }
    revealSlideSurface(placementHint);
    canvas.focus({ preventScroll: true });
  };
  imagePath.placeholder = labels.asset;
  imagePath.setAttribute('aria-label', labels.asset);
  assetField.replaceChildren(slideIcon('asset'), imagePath);
  cancelComment.replaceChildren(slideIcon('close'));
  cancelComment.setAttribute('aria-label', labels.cancel);
  cancelComment.title = labels.cancel;
  heading.append(placementButton, cancelComment);
  const promptRow = element('div', undefined, undefined, 'prompt-row');
  note.before(promptRow);
  promptRow.append(note, submitComment);
  form.append(requestStatus);
  function requestInsert(type, preset) {
    if (!slideEditor.prepareRequest()) return;
    zoom.reset();
    insertOrigin = more;
    more.setAttribute('data-editing', '');
    const location = type === 'slide' ? labels.afterPage.replace('{0}', active + 1) :
      labels.page.replace('{0}', active + 1) + ' · ' + labels.insert + ' ' + labels.kinds[presetKey(type, preset)];
    const rect = canvas.getBoundingClientRect();
    const bounds = type === 'slide' ? undefined : initialDraftBounds(type, preset, data.slides[active], data.width / data.height);
    openComment({ kind: 'slide', slide: active + 1, slideId: data.slides[active].id, location, insert: { type, preset }, bounds },
      rect.left + rect.width / 2, rect.top);
  }

  function revealCurrent() {
    if (!rail.inert && rail.clientWidth) thumbnails[active]?.scrollIntoView({ block: 'nearest', inline: 'nearest' });
  }

  function repaint(index, draft) {
    const slide = draft ?? data.slides[index];
    if (!draft) {
      const thumbnail = thumbnails[index].querySelector('.slide');
      thumbnail.replaceChildren();
      drawSlide(thumbnail, slide, index + 1, false);
    }
    if (index === active) {
      canvas.replaceChildren();
      drawSlide(canvas, slide, index + 1, true);
      markers();
    }
  }

  function show(index, keepSelection = false) {
    const slide = data.slides[index];
    if (!slide || submitting || pending || (slideEditor && !slideEditor.finishText())) return;
    const direction = index - active;
    if (direction) zoom.reset();
    active = index;
    clearTarget();
    canvas.setAttribute('aria-label', labels.page.replace('{0}', index + 1));
    thumbnails.forEach((item, i) => item.setAttribute('aria-current', String(i === index)));
    counter.textContent = (index + 1) + ' / ' + data.slides.length;
    pages.setAttribute('aria-label', labels.thumbnails + ' · ' + counter.textContent);
    pages.title = labels.thumbnails;
    appendPage.setAttribute('aria-label', labels.afterPage.replace('{0}', desktop ? data.slides.length : index + 1));
    appendPage.title = appendPage.getAttribute('aria-label');
    previous.disabled = index === 0;
    next.disabled = index + 1 === data.slides.length;
    canvas.replaceChildren();
    drawSlide(canvas, slide, index + 1, true);
    markers();
    if (!keepSelection) slideEditor?.changePage();
    if (!keepSelection && direction) revealSlideSurface(frame, Math.sign(direction) * 10, 0);
    revealCurrent();
  }

  if (!data.slides.length) throw new Error('Presentation has no slides.');
  buildThumbnails();
  slideEditor = buildSlideEditor({ base: slideBase, data, labels, toolbar, workbench, canvas, repaint, report, copy: slideCopy,
    paintBackground: (background) => drawSlideBackground(canvas, background, true),
    updatePages, desktop, thumbnails, zoom, measure: (visit) => measureSlides(visit, true),
    setMoveControls: (busy) => {
      if (moveEarlier) moveEarlier.disabled = busy || active === 0;
      if (moveLater) moveLater.disabled = busy || active === data.slides.length - 1;
      if (desktop) appendPage.disabled = busy;
    },
    active: () => active, navigate: show,
    composePage: (origin) => {
      if (!slideEditor.prepareRequest()) return;
      insertOrigin = origin;
      const location = labels.page.replace('{0}', active + 1);
      const rect = canvas.getBoundingClientRect();
      openComment({ kind: 'slide', slide: active + 1, slideId: data.slides[active].id, location },
        rect.left + rect.width / 2, rect.top + rect.height / 2);
    },
    areaMode: () => {
      setAnnotationMode(!mode);
      if (mode) canvas.focus({ preventScroll: true });
    },
    commentTarget: (id) => {
      if (pending) return;
      if (mode) setAnnotationMode(false);
      const node = id && canvas.querySelector('[data-object="' + CSS.escape(id) + '"]');
      const anchor = node || canvas;
      const rect = anchor.getBoundingClientRect();
      openComment({ kind: 'slide', slide: active + 1, slideId: data.slides[active].id, objectId: id,
        elementId: node?.dataset.element, location: anchor.dataset.location, bounds: node ? relativeBox(node, canvas) : undefined },
      rect.left + rect.width / 2, rect.top);
    } });
  show(active);
  bindSlideAnnotations(canvas);
}

function finishPlacement(bounds, x, y) {
  pending.bounds = bounds;
  placing = false;
  placementHint.hidden = true;
  viewport.classList.toggle('annotating', mode);
  drawRequestOutline();
  commentAnchor = { x, y };
  form.hidden = false;
  fitNote();
  positionComment();
  animateSlideChange(form, { opacity: .25 }, { opacity: 1 });
  note.focus({ preventScroll: true });
}

function scaleSlide(container, canvas, frame, desktop) {
  const width = data.width / 9525;
  const height = data.height / 9525;
  canvas.style.width = width + 'px';
  canvas.style.height = height + 'px';
  if (!frame) {
    container.style.aspectRatio = width + ' / ' + height;
    container.resizeSlide = bounds => { canvas.style.transform = 'scale(' + bounds.width / width + ')'; };
    slideResize.observe(container);
    return;
  }
  const zoom = slideZoom({ stage: container, frame, strings: labels.editor, width, height, desktop,
    locked: () => mode || !!pending || !!container.querySelector('[contenteditable]'),
    paint(scale) {
      frame.style.width = width * scale + 'px';
      frame.style.height = height * scale + 'px';
      canvas.style.transform = 'scale(' + scale + ')';
      if (scale > 0) {
        placeSlidePins(frame);
        canvas.style.setProperty('--slide-pixel', 1 / scale + 'px');
        const draft = canvas.querySelector('.insert-draft');
        if (draft && pending?.bounds) positionDraft(draft, pending.bounds);
      }
      if (pending && (visibleViewport?.width ?? innerWidth) > 600) positionComment();
    }
  });
  container.resizeSlide = zoom.resize;
  slideResize.observe(container);
  return zoom;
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
    if (event.target.closest('[contenteditable]')) return;
    if (placing) {
      const box = pending.bounds;
      const directions = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] };
      if (Object.hasOwn(directions, event.key)) {
        const [dx, dy] = directions[event.key];
        if (event.shiftKey) {
          box.w = Math.min(1 - box.x, Math.max(.025, box.w + dx * .05));
          box.h = Math.min(1 - box.y, Math.max(.025, box.h + dy * .05));
        } else {
          box.x = Math.max(0, Math.min(1 - box.w, box.x + dx * .05));
          box.y = Math.max(0, Math.min(1 - box.h, box.y + dy * .05));
        }
        drawRequestOutline();
      } else if (['Enter', ' ', 'Escape'].includes(event.key)) {
        finishPlacement(event.key === 'Escape' ? originalPlacement : box, commentAnchor.x, commentAnchor.y);
      }
      else return;
      event.preventDefault();
      return;
    }
    if (pending) return;
    if (event.key === 'Escape' && mode) { setAnnotationMode(false); return; }
    if (!mode && (event.key === 'ContextMenu' || (event.shiftKey && event.key === 'F10'))) {
      slideEditor?.openObjectMenu(event);
      return;
    }
    if (event.key !== 'Enter' && event.key !== ' ') return;
    const anchor = event.target.closest('[data-object]');
    if (!anchor) return;
    highlight(null);
    event.preventDefault();
    if (!mode) { slideEditor?.editText(anchor.dataset.object); return; }
    const bounds = anchor.getBoundingClientRect();
    openComment({ kind: 'slide', slide: active + 1, slideId: data.slides[active].id, objectId: anchor.dataset.object,
      elementId: anchor.dataset.element, location: anchor.dataset.location,
      bounds: relativeBox(anchor, canvas), excerpt: (anchor.dataset.excerpt || anchor.textContent).slice(0, 1000) }, bounds.right, bounds.bottom);
  };
  canvas.onclick = (event) => {
    if (!mode && !pending && !event.target.closest('button, .slide-edit-outline, [contenteditable]')) {
      slideEditor?.select(shapeAt(event.target)?.dataset.object);
    }
  };
  canvas.oncontextmenu = (event) => {
    if (!mode && !pending) slideEditor?.openObjectMenu(event);
  };
  canvas.ondblclick = (event) => {
    const id = shapeAt(event.target)?.dataset.object;
    if (id && !mode && !pending) slideEditor?.editText(id, event);
  };
  let drag;
  canvas.onpointerdown = (event) => {
    if ((!placing && (!mode || pending)) || submitting || event.button !== 0 || !event.isPrimary) return;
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
    const selected = { x: Number(left), y: Number(top), w: Number(right) - Number(left), h: Number(bottom) - Number(top) };
    if (placing) {
      if (!region || !selected.w || !selected.h) {
        const { w, h } = pending.bounds;
        Object.assign(selected, { x: Math.max(0, Math.min(1 - w, selected.x - w / 2)),
          y: Math.max(0, Math.min(1 - h, selected.y - h / 2)), w, h });
      }
      finishPlacement(selected, event.clientX + 8, event.clientY + 8);
      return;
    }
    const location = (region ? canvas : anchor).dataset.location + ' · x=' + left + ', y=' + top +
      (region ? ' to x=' + right + ', y=' + bottom : '');
    const excerpt = region ? [...canvas.querySelectorAll('.shape')].filter((node) => {
      const box = node.getBoundingClientRect();
      return box.right >= bounds.left + Number(left) * bounds.width && box.left <= bounds.left + Number(right) * bounds.width &&
        box.bottom >= bounds.top + Number(top) * bounds.height && box.top <= bounds.top + Number(bottom) * bounds.height;
    }).map((node) => node.dataset.excerpt || node.textContent).join('\n') : anchor === canvas ? '' : anchor.dataset.excerpt || anchor.textContent;
    openComment({ kind: 'slide', slide: active + 1, slideId: data.slides[active].id, objectId: region ? undefined : anchor.dataset.object,
      elementId: region ? undefined : anchor.dataset.element, location,
      bounds: region ? selected : anchor === canvas ? undefined : relativeBox(anchor, canvas),
      excerpt: excerpt.slice(0, 1000) }, event.clientX + 8, event.clientY + 8);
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
  path.setAttribute('fill-opacity', String(shape.fillOpacity / 100));
  path.setAttribute('stroke', shape.stroke || 'none');
  path.setAttribute('vector-effect', 'non-scaling-stroke');
  const strokeWidth = shape.strokeWidth / data.width * 100;
  path.style.strokeWidth = strokeWidth + 'cqw';
  const dashes = { dot: [1, 3], dash: [4, 3], lgDash: [8, 3], dashDot: [4, 3, 1, 3], lgDashDot: [8, 3, 1, 3],
    lgDashDotDot: [8, 3, 1, 3, 1, 3], sysDot: [1, 1], sysDash: [3, 1], sysDashDot: [3, 1, 1, 1], sysDashDotDot: [3, 1, 1, 1, 1, 1] }[shape.strokeDash];
  if (dashes && strokeWidth > 0) path.style.strokeDasharray = dashes.map((length) => strokeWidth * length + 'cqw').join(' ');
  svg.append(path);
  box.append(svg);
}

function drawSlidePicture(box, picture, annotate) {
  const unavailable = (reason) => {
    box.dataset.imageIssue = reason;
    const label = reason === 'linked' ? labels?.editor.linkedImage || 'Linked image' : labels?.editor.imageUnavailable || 'Image unavailable';
    const placeholder = element('div', undefined, box, 'slide-picture-placeholder');
    if (annotate) {
      placeholder.setAttribute('role', 'img');
      placeholder.setAttribute('aria-label', label);
      placeholder.title = label;
    }
    placeholder.append(slideIcon('image'));
  };
  if (picture.issue) unavailable(picture.issue);
  else drawPicture(box, picture, () => unavailable('decode'));
}

function drawSlideBackground(canvas, background, annotate) {
  canvas.querySelector(':scope > :is(.slide-picture, .slide-picture-placeholder)')?.remove();
  canvas.removeAttribute('data-image-issue');
  canvas.style.background = background.type === 'solid' ? background.color : background.type === 'gradient' ?
    gradientImage(background) : '#fff';
  if (background.type === 'image') drawSlidePicture(canvas, background, annotate);
}

function drawSlide(canvas, slide, number, annotate) {
  drawSlideBackground(canvas, slide.background, annotate);
  if (annotate) canvas.dataset.location = 'Slide ' + number;
  for (const shape of slide.shapes) {
    const box = element('div', undefined, canvas, 'shape');
    if (annotate) {
      box.dataset.location = canvas.dataset.location + ' / ' + (shape.label || 'Shape') + ' #' + shape.id;
      if (shape.id) box.dataset.object = shape.id;
      if (shape.label) box.dataset.element = shape.label;
      box.dataset.excerpt = shape.alt || shape.chart?.title || shape.chart?.series.map((item) => item.name).join(', ') || '';
      box.setAttribute('role', 'group');
      box.setAttribute('aria-label', shape.alt || shape.label || box.dataset.location);
      box.tabIndex = slideEditor || mode ? 0 : -1;
    }
    box.style.left = shape.x * 100 + '%';
    box.style.top = shape.y * 100 + '%';
    box.style.width = shape.w * 100 + '%';
    box.style.height = shape.h * 100 + '%';
    if (shape.rotation) box.style.transform = 'rotate(' + shape.rotation + 'deg)';
    if (shape.chart) {
      drawSlideChart(box, shape.chart, data.theme);
    } else if (shape.table) {
      const table = element('table', undefined, box, 'slide-table');
      const layout = shape.tableLayout;
      const columns = element('colgroup', undefined, table);
      for (const width of layout.widths) element('col', undefined, columns).style.width = width + '%';
      table.style.setProperty('--header', '#' + (data.theme?.accent || '207f78'));
      shape.table.forEach((row, index) => {
        const tr = element('tr', undefined, table);
        tr.style.height = layout.heights[index] + '%';
        row.forEach((value, column) => {
          const cell = element(index === 0 && layout.header ? 'th' : 'td', value, tr);
          const style = layout.cells[index][column];
          if (style.fill) cell.style.backgroundColor = style.fill;
          if (style.color) cell.style.color = style.color;
          if (style.size) cell.style.fontSize = style.size * 12700 / data.width * 100 + 'cqw';
          if (style.bold) cell.style.fontWeight = ['1','true'].includes(style.bold) ? '700' : '400';
          cell.style.textAlign = { ctr: 'center', r: 'right' }[style.align] || 'left';
          cell.style.verticalAlign = { t: 'top', b: 'bottom' }[style.anchor] || 'middle';
        });
      });
    } else if (shape.photo) {
      drawSlidePicture(box, shape.photo, annotate);
    } else if (!shape.paragraphs.length) {
      drawVector(box, shape);
    } else {
      box.style.backgroundColor = shape.background || '';
      if (shape.background && shape.fillOpacity < 100) box.style.backgroundColor = shape.background + Math.round(shape.fillOpacity * 2.55).toString(16).padStart(2, '0');
      if (shape.preset === 'roundRect') box.style.borderRadius = '12%';
      const borderStyle = shape.strokeDash === 'solid' ? 'solid' :
        /^(?:dot|sysDot)$/.test(shape.strokeDash) ? 'dotted' : 'dashed';
      if (shape.stroke) box.style.border = shape.strokeWidth / data.width * 100 + 'cqw ' + borderStyle + ' ' + shape.stroke;
      if (shape.verticalAlign === 'ctr' || shape.verticalAlign === 'b') {
        box.style.display = 'flex';
        box.style.flexDirection = 'column';
        box.style.justifyContent = shape.verticalAlign === 'ctr' ? 'center' : 'flex-end';
      }
    }
    if (shape.shadow) box.style.filter = slideShadow(shape.shadow, data.width, shape.rotation);
    for (const paragraph of shape.paragraphs) {
      const p = element('p', undefined, box);
      const fontSize = Math.max(0, ...paragraph.runs.map((run) => run.size));
      if (fontSize) p.style.fontSize = (fontSize * 12700 / data.width * 100) + 'cqw';
      p.style.textAlign = { ctr: 'center', r: 'right', just: 'justify' }[paragraph.align] || 'left';
      if (annotate) {
        p.dataset.textSize = String(fontSize || 18);
        p.dataset.textAlign = p.style.textAlign;
      }
      // A browser can insert the first character beside the empty span, directly in <p>.
      if (paragraph.runs.length && paragraph.runs.every((run) => !run.text)) {
        styleSlideText(p, paragraph.runs[0], annotate);
      }
      if (paragraph.bullet) {
        const bullet = element('span', '• ', p);
        bullet.setAttribute('data-slide-bullet', '');
        bullet.contentEditable = 'false';
      }
      for (const run of paragraph.runs) {
        if (run.text === '\n') { element('br', undefined, p).setAttribute('data-slide-break', ''); continue; }
        const span = element('span', run.text, p);
        span.style.fontSize = (run.size * 12700 / data.width * 100) + 'cqw';
        styleSlideText(span, run, annotate);
        if (run.link) {
          span.title = run.link;
          if (!run.color) span.style.color = 'var(--slide-link, #2855a6)';
        }
      }
      if (!paragraph.runs.length || !paragraph.runs.at(-1).text || paragraph.runs.at(-1).text === '\n') element('br', undefined, p);
    }
  }
}

function slideIssues(canvas, interactive) {
  const page = canvas.getBoundingClientRect();
  const objects = [];
  const issues = [];
  if (canvas.dataset.imageIssue) issues.push({ kind: 'image-unavailable', element: 'background', reason: canvas.dataset.imageIssue });
  const overflow = (box, boundary) => box.left < boundary.left - 2 || box.top < boundary.top - 2 ||
    box.right > boundary.right + 2 || box.bottom > boundary.bottom + 2;
  for (const node of canvas.children) {
    if (!node.classList.contains('shape')) continue;
    const box = node.getBoundingClientRect();
    const id = interactive ? node.dataset.object : node.dataset.element || node.dataset.location;
    if (node.dataset.imageIssue) issues.push({ kind: 'image-unavailable', element: id, reason: node.dataset.imageIssue });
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
    const table = node.querySelector('table');
    if (table && overflow(table.getBoundingClientRect(), box)) issues.push({ kind: 'table-overflow', element: id });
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
    if (paragraph || node.querySelector('img, svg text, table')) {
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
  return { issues: interactive ? issues : issues.slice(0, 8), issueCount: issues.length };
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
  document.onkeydown = null;
  toolbar.replaceChildren(modeButton);
  viewport.replaceChildren();
  if (format === 'docx') renderWord();
  if (format === 'pptx') renderSlides();
  if (format === 'xlsx') renderSheet();
  markers();
}

window.updateOfficeAnnotations = (annotations, remaining, outdated = []) => {
  marks = annotations;
  markers();
  slideEditor?.setDrafts(annotations, remaining, outdated);
};
window.focusOfficeSlide = (entry, current) => slideEditor.focusSlide(entry, current);
window.appendOfficeBytes = (chunk) => { loaded.push(chunk); };
window.getOfficeSlideSaveChunk = (offset) => slideEditor.saveChunk(offset);
window.ackOfficeSlideSave = (message) => slideEditor.acknowledgeSave(message);
window.getOfficeSlideCommentBatch = () => JSON.stringify(slideEditor.getBatch());
window.ackOfficeSlideCommentBatch = (message) => slideEditor.acknowledgeBatch(message);
window.previewOfficeSlideColor = (color) => slideEditor.receiveColor(color, false);
window.finishOfficeSlideColor = (color) => slideEditor.receiveColor(color);
window.appendOfficeSlideAsset = (chunk) => { assetChunks.push(chunk); };
window.finishOfficeSlideAsset = (mime, message) => {
  const size = assetChunks.reduce((total, chunk) => total + chunk.length, 0);
  const bytes = new Uint8Array(size);
  let offset = 0;
  for (const chunk of assetChunks) {
    const raw = atob(chunk);
    for (let i = 0; i < raw.length; i++) bytes[offset++] = raw.charCodeAt(i);
  }
  assetChunks = [];
  void slideEditor.receiveAsset(bytes.subarray(0, offset), mime, message);
};
function readLoadedOffice(type) {
  const raw = atob(loaded.join(''));
  loaded = [];
  const bytes = Uint8Array.from(raw, (char) => char.charCodeAt(0));
  if (type !== 'pptx') return readOfficePreview(bytes, type);
  slideBase = openPackage(bytes, 'pptx');
  return readPptxPreview(slideBase.entries, slideBase.main);
}

let officeReview;
window.getOfficeReview = () => JSON.stringify(officeReview);
function reviewCanvas(className) {
  const frame = element('div', undefined, viewport, 'slide-frame ' + className);
  const canvas = element('div', undefined, frame, 'slide');
  canvas.style.width = data.width / 9525 + 'px';
  canvas.style.height = data.height / 9525 + 'px';
  return canvas;
}

function decodeSlideImages(canvas) {
  return Promise.all([...canvas.querySelectorAll('img')].map((image) => image.decode().catch(() => image.dispatchEvent(new Event('error')))));
}

window.captureOfficeSlide = async (page, paintStrip) => {
  try {
    data = readLoadedOffice('pptx');
    if (!Number.isSafeInteger(page) || page < 1 || page > data.slides.length) {
      throw new Error('PowerPoint slide number must be between 1 and ' + data.slides.length + '.');
    }
    toolbar.hidden = true;
    viewport.style.overflow = 'hidden';
    const canvas = reviewCanvas('capture-frame');
    const frame = canvas.parentElement;
    const width = data.width / 9525;
    const height = data.height / 9525;
    const viewportWidth = viewport.clientWidth;
    const viewportHeight = viewport.clientHeight;
    const scale = Math.min(viewportWidth / width, (viewportHeight - paintStrip) / height);
    if (!(scale > 0)) throw new Error('PowerPoint screenshot viewport is empty.');
    frame.style.width = width * scale + 'px';
    frame.style.height = height * scale + 'px';
    canvas.style.transform = 'scale(' + scale + ')';
    drawSlide(canvas, data.slides[page - 1], page, false);
    await Promise.all([document.fonts.ready, decodeSlideImages(canvas)]);
    // The native capture waits for this strip in the actual surface buffer and crops it out.
    const strip = element('div', undefined, viewport);
    strip.style.cssText = 'position:fixed;bottom:0;left:0;width:100%;background:#00ff00;height:' + paintStrip + 'px';
    await new Promise((resolve) => requestAnimationFrame(() => requestAnimationFrame(resolve)));
    report('capture', { widthRatio: Math.min(1, width * scale / viewportWidth),
      heightRatio: Math.min(1, height * scale / viewportHeight) });
  } catch (error) {
    report('error', { message: String(error.message || error).slice(0, 300) });
  }
};

// Measure the actual slide geometry independently of the inspector, device width and zoom.
async function measureSlides(visit, interactive = false) {
  const canvas = reviewCanvas('review-frame');
  Object.assign(canvas.parentElement.style, { position: 'fixed', visibility: 'hidden', pointerEvents: 'none', left: '0', top: '0' });
  try {
    for (const [index, slide] of data.slides.entries()) {
      canvas.replaceChildren();
      drawSlide(canvas, slide, index + 1, true);
      await Promise.all([document.fonts.ready, decodeSlideImages(canvas)]);
      const result = { page: index + 1, charts: slide.shapes.filter((shape) => shape.chart).length,
        ...slideIssues(canvas, interactive) };
      if (visit(result, data.slides.length) === false) break;
      if (interactive && index % 4 === 3) await new Promise(requestAnimationFrame);
    }
  } finally { canvas.parentElement.remove(); }
}

window.reviewOfficeSlides = async () => {
  try {
    data = readLoadedOffice('pptx');
    const pages = [];
    await measureSlides(page => pages.push(page));
    officeReview = { engine: 'Tinybot PPT preview', slideCount: pages.length,
      issueCount: pages.reduce((count, page) => count + page.issueCount, 0), pages };
    report('review', {});
  } catch (error) {
    report('error', { message: String(error.message || error).slice(0, 300) });
  }
};
window.renderOffice = (type, strings, copy = false, desktop = false) => {
  try {
    format = type;
    document.documentElement.classList.toggle('presentation', type === 'pptx');
    document.documentElement.toggleAttribute('data-slide-desktop', type === 'pptx' && desktop);
    document.documentElement.removeAttribute('data-slide-pointer');
    labels = strings;
    slideCopy = copy;
    data = readLoadedOffice(format);
    note.placeholder = labels.placeholder;
    note.setAttribute('aria-label', labels.placeholder);
    selectionAction.textContent = modeButton.textContent = labels.annotate;
    form.querySelector('button[type=submit]').textContent = labels.add;
    cancelComment.textContent = labels.cancel;
    markDialog.setAttribute('aria-label', labels.annotate);
    markDialog.querySelector('button').textContent = labels.close;
    modeButton.hidden = format === 'docx';
    render();
    requestAnimationFrame(() => requestAnimationFrame(() => report('ready', {})));
  } catch (error) {
    report('error', { message: String(error.message || error).slice(0, 300) });
  }
};
