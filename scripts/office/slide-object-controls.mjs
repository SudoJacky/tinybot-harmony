import { slideIcon } from './slide-controls.mjs';

const corners = { nw: [-1, -1], ne: [1, -1], sw: [-1, 1], se: [1, 1] };
const edges = { n: [0, -1], s: [0, 1], e: [1, 0], w: [-1, 0] };
const sizeLimit = (size) => Math.max(.08, Math.min(112, size));

export function bindObjectHandles({ canvas, node, outline, item, width, height, desktop, label, complete, positionTools }) {
  const base = { x: item.x * width, y: item.y * height, w: item.w * width, h: item.h * height };
  const radians = item.rotation * Math.PI / 180;
  const cos = Math.cos(radians), sin = Math.sin(radians);
  const listeners = new AbortController();
  const options = { signal: listeners.signal };
  let drag;

  function geometry(event) {
    const dx = (event.clientX - drag.x) * width / drag.bounds.width;
    const dy = (event.clientY - drag.y) * height / drag.bounds.height;
    if (!drag.direction) return { x: base.x + dx, y: base.y + dy };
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
