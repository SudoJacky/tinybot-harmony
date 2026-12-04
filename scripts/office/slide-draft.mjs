import { presetKey, slideIcon } from './slide-controls.mjs';

// Width and height are fractions of the slide. Round objects keep their physical aspect ratio.
export function initialDraftBounds(type, preset, slide, aspect) {
  const dimensions = {
    text: [.55, .15], image: [.37, .41], chart: [.43, .42], table: [.57, .35], shape: [.23, .23]
  };
  let [w, h] = dimensions[type];
  if (preset === 'ellipse' || preset === 'doughnut') {
    h = Math.min(h, .60 * aspect);
    w = h / aspect;
  }
  if (type === 'shape' && (preset === 'rightArrow' || preset === 'line')) { w = .29; h = .13; }

  // Try the centre, each side, then the top and bottom. A full-slide background is common to all positions.
  let best;
  let leastOverlap = Infinity;
  for (const y of [(1 - h) / 2, .94 - h, .08]) {
    for (const x of [(1 - w) / 2, .94 - w, .06]) {
      let overlap = 0;
      for (const shape of slide.shapes) {
        const width = Math.max(0, Math.min(x + w, shape.x + shape.w) - Math.max(x, shape.x));
        const height = Math.max(0, Math.min(y + h, shape.y + shape.h) - Math.max(y, shape.y));
        overlap += width * height;
      }
      if (overlap < leastOverlap - 1e-8) {
        best = { x, y, w, h };
        leastOverlap = overlap;
      }
      if (overlap === 0) return best;
    }
  }
  return best;
}

export function positionDraft(box, bounds) {
  for (const [property, value] of Object.entries({ left: bounds.x, top: bounds.y, width: bounds.w, height: bounds.h })) {
    box.style[property] = value * 100 + '%';
  }
  const grip = box.querySelector('.draft-move');
  if (grip) {
    const canvas = box.parentElement;
    const size = grip.offsetHeight;
    const left = bounds.x * canvas.clientWidth, top = bounds.y * canvas.clientHeight;
    const width = bounds.w * canvas.clientWidth, height = bounds.h * canvas.clientHeight;
    const centre = Math.max(size / 2, Math.min(left + width / 2, canvas.clientWidth - size / 2));
    // Prefer the space under the object, then above it. A full-height object keeps its grip inside.
    const y = top + height + size <= canvas.clientHeight ? top + height
      : Math.max(0, top >= size ? top - size : canvas.clientHeight - size);
    grip.style.left = centre - left - box.clientLeft + 'px';
    grip.style.top = y - top - box.clientTop + 'px';
  }
}

// These are schematic placeholders. Only the requested kind, placement and user's words go to the agent.
export function decorateDraft(box, insert) {
  const kind = presetKey(insert.type, insert.preset);
  const preview = document.createElement('div');
  preview.className = 'draft-preview draft-' + kind;
  preview.setAttribute('aria-hidden', 'true');
  if (kind === 'bar' || kind === 'chart') {
    for (const heights of [[45, 62], [72, 52], [59, 83], [91, 69]]) {
      const pair = document.createElement('span');
      for (const height of heights) {
        const bar = document.createElement('i');
        bar.style.height = height + '%';
        pair.append(bar);
      }
      preview.append(pair);
    }
  } else if (kind === 'table' || kind === 'text') {
    for (let i = 0; i < (kind === 'table' ? 12 : 3); i++) preview.append(document.createElement('i'));
  } else if (!['doughnut', 'rect', 'ellipse'].includes(kind)) {
    preview.append(slideIcon(kind));
  }
  box.classList.add('insert-draft');
  box.append(preview);
  const grip = document.createElement('span');
  grip.className = 'draft-move';
  grip.setAttribute('aria-hidden', 'true');
  grip.append(slideIcon('move'));
  box.append(grip);
  for (const corner of ['nw', 'ne', 'sw', 'se']) {
    const handle = document.createElement('span');
    handle.className = 'draft-handle';
    handle.dataset.corner = corner;
    box.append(handle);
  }
}

export function bindDraftDrag(box, canvas, target, update, isLocked) {
  let drag;
  const clamp = (v, min, max) => Math.max(min, Math.min(v, max));
  box.onpointerdown = (event) => {
    if (!event.isPrimary || event.button !== 0 || isLocked()) return;
    event.preventDefault();
    box.setPointerCapture(event.pointerId);
    drag = { corner: event.target.dataset.corner, start: { ...target.bounds }, frame: canvas.getBoundingClientRect(),
      x: event.clientX, y: event.clientY, id: event.pointerId };
  };
  box.onpointermove = (event) => {
    if (!drag || event.pointerId !== drag.id) return;
    const { start, frame, corner } = drag;
    const dx = (event.clientX - drag.x) / frame.width;
    const dy = (event.clientY - drag.y) / frame.height;
    let bounds;
    if (corner) {
      const minW = Math.min(start.w, 24 / frame.width), minH = Math.min(start.h, 24 / frame.height);
      const right = start.x + start.w, bottom = start.y + start.h;
      const west = corner.endsWith('w'), north = corner.startsWith('n');
      const x = west ? clamp(start.x + dx, 0, right - minW) : start.x;
      const y = north ? clamp(start.y + dy, 0, bottom - minH) : start.y;
      bounds = { x, y, w: west ? right - x : clamp(start.w + dx, minW, 1 - x),
        h: north ? bottom - y : clamp(start.h + dy, minH, 1 - y) };
    } else {
      bounds = { ...start, x: clamp(start.x + dx, 0, 1 - start.w), y: clamp(start.y + dy, 0, 1 - start.h) };
    }
    target.bounds = bounds;
    positionDraft(box, bounds);
    update();
  };
  box.onpointerup = box.onpointercancel = (event) => {
    if (!drag || event.pointerId !== drag.id) return;
    if (event.type === 'pointercancel') {
      target.bounds = drag.start;
      positionDraft(box, target.bounds);
      update();
    }
    drag = undefined;
  };
}
