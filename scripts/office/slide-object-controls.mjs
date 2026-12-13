import { slideIcon } from './slide-controls.mjs';

const corners = { nw: [-1, -1], ne: [1, -1], sw: [-1, 1], se: [1, 1] };
const edges = { n: [0, -1], s: [0, 1], e: [1, 0], w: [-1, 0] };
const sizeLimit = (size) => Math.max(.08, Math.min(112, size));

// Store the visual edges, including rotation. All distances here use slide units, not CSS pixels.
function visualBounds(item, width, height) {
  const angle = item.rotation * Math.PI / 180;
  const cos = Math.abs(Math.cos(angle)), sin = Math.abs(Math.sin(angle));
  const w = item.w * width, h = item.h * height;
  const x = item.x * width + w / 2, y = item.y * height + h / 2;
  const dx = (w * cos + h * sin) / 2, dy = (w * sin + h * cos) / 2;
  return { x: [x - dx, x, x + dx], y: [y - dy, y, y + dy] };
}

// Look for the nearest free slot in the same row or column. Include rotation
// and reserve a small gutter, so the copy can be picked up independently.
export function copyPosition(item, shapes, width, height) {
  const origin = visualBounds(item, width, height);
  const occupied = shapes.filter(shape => shape === item ||
    !(shape.x <= 0 && shape.y <= 0 && shape.x + shape.w >= 1 && shape.y + shape.h >= 1))
    .map(shape => visualBounds(shape, width, height));
  const gap = .16;
  let nearest = Infinity, travel = Infinity, position;
  const x = item.x * width, y = item.y * height;
  for (const [axis, other, length, cross] of [['x','y',width,height], ['y','x',height,width]]) {
    const [start,,end] = origin[axis], [top,,bottom] = origin[other];
    if (top < 0 || bottom > cross) continue;
    const spans = occupied.filter(box => box[other][0] < bottom + gap && box[other][2] > top - gap)
      .map(box => box[axis]).sort((a, b) => a[0] - b[0]);
    spans.push([length, length, length]);
    let cursor = gap;
    for (const [left,,right] of spans) {
      if (left - gap - cursor >= end - start) {
        const shift = cursor > start ? cursor - start : left - gap - end;
        // Prefer adjacent edges over jumping past another object.
        const distance = Math.abs(shift) - (end - start);
        if (distance < nearest - 1e-6 || (Math.abs(distance - nearest) < 1e-6 && Math.abs(shift) <= travel)) {
          nearest = distance;
          travel = Math.abs(shift);
          position = axis === 'x' ? { x: x + shift, y } : { x, y: y + shift };
        }
      }
      cursor = Math.max(cursor, right + gap);
    }
  }
  if (position) return position;
  // On a packed slide, keep the usual small offset within the page.
  function offset(value, size, length) {
    const limit = Math.max(0, (1 - size) * length);
    return Math.max(0, Math.min(limit, value + (value + .24 <= limit ? .24 : -.24)));
  }
  return { x: offset(x, item.w, width), y: offset(y, item.h, height) };
}

function alignment(value, anchors, targets, threshold) {
  let distance = threshold, snap;
  for (const target of targets) {
    for (const [index, anchor] of anchors.entries()) {
      for (const [other, position] of target.entries()) {
        if ((index === 1) !== (other === 1)) continue;
        const delta = position - anchor - value;
        if (Math.abs(delta) >= distance) continue;
        distance = Math.abs(delta);
        snap = { position, offset: position - anchor };
      }
    }
  }
  return snap;
}

export function bindObjectHandles({ canvas, node, outline, item, shapes, width, height, desktop, label, complete, positionTools }) {
  const base = { x: item.x * width, y: item.y * height, w: item.w * width, h: item.h * height };
  const radians = item.rotation * Math.PI / 180;
  const cos = Math.cos(radians), sin = Math.sin(radians);
  const listeners = new AbortController();
  const options = { signal: listeners.signal };
  let drag;

  function translate(event, dx, dy) {
    if (event.shiftKey) {
      if (Math.abs(dx) > Math.abs(dy)) dy = 0;
      else dx = 0;
    }
    if (!drag.guides) {
      const peers = shapes.filter((s) => s !== item && s.w > 0 && s.h > 0).map((s) => visualBounds(s, width, height));
      const bounds = visualBounds(item, width, height);
      drag.guides = {};
      for (const [axis, length] of [['x', width], ['y', height]]) {
        const line = document.createElement('div');
        line.className = 'slide-guide slide-guide-' + axis;
        line.setAttribute('aria-hidden', 'true');
        canvas.append(line);
        drag.guides[axis] = { line, anchors: bounds[axis],
          targets: [[0, length / 2, length], ...peers.map((s) => s[axis])] };
      }
    }
    function project(axis, value, length, pixels, side) {
      const { line, anchors, targets } = drag.guides[axis];
      const threshold = (event.pointerType === 'touch' ? 5 : 4) * length / pixels;
      const snap = !event.altKey && value !== 0 && alignment(value, anchors, targets, threshold);
      line.hidden = !snap;
      if (!snap) return base[axis] + value;
      line.style[side] = snap.position * 100 / length + '%';
      return base[axis] + snap.offset;
    }
    return { x: project('x', dx, width, drag.bounds.width, 'left'), y: project('y', dy, height, drag.bounds.height, 'top') };
  }

  function geometry(event) {
    const dx = (event.clientX - drag.x) * width / drag.bounds.width;
    const dy = (event.clientY - drag.y) * height / drag.bounds.height;
    if (!drag.direction) return translate(event, dx, dy);
    const [horizontal, vertical] = drag.direction;
    let w = horizontal ? sizeLimit(base.w + horizontal * (dx * cos + dy * sin)) : base.w;
    let h = vertical ? sizeLimit(base.h + vertical * (-dx * sin + dy * cos)) : base.h;
    if ((event.shiftKey || (item.picture && horizontal && vertical)) && base.w > 0 && base.h > 0) {
      const scaleX = w / base.w, scaleY = h / base.h;
      const scale = Math.abs(scaleX - 1) > Math.abs(scaleY - 1) ? scaleX : scaleY;
      const clamped = Math.min(112 / base.w, 112 / base.h, Math.max(scale, .08 / base.w, .08 / base.h));
      w = base.w * clamped;
      h = base.h * clamped;
    }
    // Transform the local centre shift to slide coordinates, keeping the opposite side fixed.
    const dw = w - base.w, dh = h - base.h;
    return {
      x: base.x + (horizontal * dw * cos - vertical * dh * sin - dw) / 2,
      y: base.y + (horizontal * dw * sin + vertical * dh * cos - dh) / 2,
      ...(dw ? { w } : {}), ...(dh ? { h } : {})
    };
  }

  function display(changes) {
    const { x, y, w, h } = { ...base, ...changes };
    const box = { left: x * 100 / width + '%', top: y * 100 / height + '%',
      width: w * 100 / width + '%', height: h * 100 / height + '%' };
    Object.assign(node.style, box);
    Object.assign(outline.style, box);
    positionTools();
  }

  function stop(changes) {
    if (!drag) return false;
    const { handle, pointer, moved } = drag;
    if (drag.guides) for (const guide of Object.values(drag.guides)) guide.line.remove();
    drag = undefined;
    if (handle.hasPointerCapture(pointer)) handle.releasePointerCapture(pointer);
    node.removeAttribute('data-slide-dragging');
    if (moved) {
      display(base);
      const changed = changes && Object.entries(changes).some(([key, value]) => Math.abs(value - base[key]) >= .000001);
      complete(changed ? changes : undefined);
    }
    return true;
  }

  function bind(handle, direction, interior = false) {
    handle.addEventListener('pointerdown', (event) => {
      if (drag || !event.isPrimary || event.button !== 0 ||
          (interior && (event.pointerType === 'touch' || event.target.closest('button, [contenteditable]')))) return;
      event.stopPropagation();
      const bounds = canvas.getBoundingClientRect();
      drag = { handle, direction, bounds, pointer: event.pointerId, x: event.clientX, y: event.clientY, moved: false };
      handle.setPointerCapture(event.pointerId);
    }, options);
    handle.addEventListener('pointermove', (event) => {
      if (event.pointerId !== drag?.pointer) return;
      if (!drag.moved && Math.hypot(event.clientX - drag.x, event.clientY - drag.y) < 3) return;
      drag.moved = true;
      event.preventDefault();
      event.stopPropagation();
      if (!direction) node.setAttribute('data-slide-dragging', '');
      display(geometry(event));
    }, options);
    handle.addEventListener('pointerup', (event) => {
      if (event.pointerId !== drag?.pointer) return;
      event.stopPropagation();
      stop(drag.moved ? geometry(event) : undefined);
    }, options);
    const cancel = (event) => { if (event.pointerId === drag?.pointer) stop(); };
    handle.addEventListener('pointercancel', cancel, options);
    handle.addEventListener('lostpointercapture', cancel, options);
  }

  function grip(className) {
    const handle = document.createElement('span');
    handle.className = className;
    handle.setAttribute('aria-hidden', 'true');
    outline.append(handle);
    return handle;
  }

  function resizeHandle(key, name, direction) {
    const handle = grip('slide-resize-' + key);
    handle.dataset[key] = name;
    const [x, y] = direction;
    const localAngle = x && y ? (x === y ? 45 : 135) : x ? 0 : 90;
    handle.style.cursor = ['ew-resize', 'nwse-resize', 'ns-resize', 'nesw-resize'][
      Math.round((item.rotation + localAngle) / 45) % 4];
    bind(handle, direction);
  }

  const move = grip('slide-edit-move');
  // Keep the centre grip reachable for objects that end close to the slide edge.
  if (!item.rotation && item.h > 0) {
    const edge = (1 - item.y) / item.h * 100;
    const space = desktop ? 24 : 0;
    move.style.top = 'min(calc(100% + ' + space + ' * var(--slide-pixel)), calc(' + edge + '% - 15 * var(--slide-pixel)))';
  }
  move.append(slideIcon('move'));
  move.title = label;
  bind(move);
  if (desktop) {
    node.setAttribute('data-slide-draggable', '');
    node.addEventListener('dragstart', (event) => event.preventDefault(), options);
    bind(node, undefined, true);
    for (const [name, direction] of Object.entries(edges)) resizeHandle('edge', name, direction);
  }
  for (const [name, direction] of Object.entries(corners)) resizeHandle('corner', name, direction);
  return {
    cancel: () => stop(),
    dispose: () => {
      stop();
      listeners.abort();
      node.removeAttribute('data-slide-draggable');
    }
  };
}
