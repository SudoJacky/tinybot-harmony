import { slideIcon } from './slide-controls.mjs';
import { animateSlideChange, cancelSlideMotion } from './slide-motion.mjs';

// Only the canvas is scaled. Pointer targets and editing tools keep their
// screen size. x/y are the offsets of the slide centre from the stage centre.
export function slideZoom({ stage, frame, strings, desktop, width, height, paint, locked }) {
  const toggle = document.createElement('button');
  toggle.className = 'slide-zoom';
  toggle.type = 'button';
  const label = document.createElement('span');
  toggle.append(slideIcon('zoom'), label);
  stage.append(toggle);
  let ratio = 1, x = 0, y = 0, fit = 0, size;
  const pointers = new Map();
  let gesture, dragged = false;
  const clamp = (offset, extent) => Math.sign(offset) * Math.min(Math.abs(offset), Math.max(0, extent / 2));

  function render() {
    if (!size) return;
    const enlarged = ratio > 1;
    const scale = fit * ratio;
    x = clamp(x, width * scale - size.width);
    y = clamp(y, height * scale - size.height);
    stage.toggleAttribute('data-zoomed', enlarged);
    frame.style.transform = enlarged ? 'translate(-50%, -50%) translate(' + x + 'px,' + y + 'px)' : '';
    label.textContent = enlarged ? +ratio.toFixed(ratio < 1.05 ? 2 : 1) + '×' : '';
    toggle.title = enlarged ? strings.fitSlide : strings.zoomSlide;
    toggle.setAttribute('aria-label', toggle.title);
    paint(scale);
    api.onchange?.();
  }
  function resize(bounds) {
    size = bounds;
    const next = Math.min(1, size.width / width, size.height / height);
    if (fit) { x *= next / fit; y *= next / fit; }
    fit = next;
    render();
  }
  function reset() {
    cancelSlideMotion(frame);
    if (ratio === 1) return;
    ratio = 1;
    x = y = 0;
    render();
  }
  function centreItem(item, force) {
    if (!item || ratio === 1) return;
    const cx = (item.x + item.w / 2 - .5) * width * fit * ratio;
    const cy = (item.y + item.h / 2 - .5) * height * fit * ratio;
    if (force || Math.abs(cx + x) > size.width / 2 || Math.abs(cy + y) > size.height / 2) {
      x = -cx;
      y = -cy;
    }
  }
  function reveal(item) {
    if (ratio === 1) return;
    centreItem(item, false);
    render();
  }
  function change(next, animate) {
    const before = ratio, fromX = x, fromY = y;
    ratio = Math.max(1, Math.min(4, next));
    if (animate) {
      cancelSlideMotion(frame);
      centreItem(api.selected?.(), true);
    }
    render();
    if (animate && ratio !== before) {
      // Scale the artwork around its centre without scaling the stage translation.
      const end = frame.style.transform;
      const start = end + ' translate(' + (fromX - x) + 'px,' + (fromY - y) + 'px) scale(' + before / ratio + ')';
      animateSlideChange(frame, { transform: start }, { transform: end || 'none' }, 170);
    }
  }
  toggle.onclick = () => {
    if (locked()) return;
    if (ratio > 1) { change(1, true); return; }
    // When practical, show the entire selected object, including its handles.
    // Very wide objects still need a useful magnification for reading details.
    const bounds = frame.querySelector('.slide-edit-outline[data-edit-object]')?.getBoundingClientRect();
    let next = 2;
    if (bounds && size) {
      const tools = stage.querySelector('.slide-selection-tools').offsetHeight;
      const available = Math.min(size.width / bounds.width, (size.height - tools * 2) / bounds.height);
      if (available >= 1.2) next = Math.min(2, Math.floor(available * 10) / 10);
    }
    change(next, true);
  };
  function key(event) {
    if (!desktop || locked() || !(event.ctrlKey || event.metaKey) || event.altKey) return false;
    if (!['+', '=', '-', '0'].includes(event.key)) return false;
    event.preventDefault();
    change(event.key === '0' ? 1 : ratio * (event.key === '-' ? .8 : 1.25), true);
    return true;
  }
  function point(event) {
    const rect = stage.getBoundingClientRect();
    return { x: event.clientX - rect.left - rect.width / 2, y: event.clientY - rect.top - rect.height / 2 };
  }
  function move(from, to, next) {
    const factor = Math.max(1, Math.min(4, next)) / ratio;
    x = to.x - (from.x - x) * factor;
    y = to.y - (from.y - y) * factor;
    change(next);
  }
  stage.addEventListener('wheel', event => {
    if (locked() || event.target.closest('button, input, textarea, select, [contenteditable]')) return;
    if (!event.ctrlKey && !event.metaKey && ratio === 1) return;
    event.preventDefault();
    cancelSlideMotion(frame);
    const step = event.deltaMode === 1 ? 16 : event.deltaMode === 2 ? size.height : 1;
    if (event.ctrlKey || event.metaKey) {
      const cursor = point(event);
      move(cursor, cursor, ratio * Math.exp(-event.deltaY * step * .003));
    } else {
      const horizontal = event.shiftKey || height * fit * ratio <= size.height;
      x -= (event.deltaX + (horizontal ? event.deltaY : 0)) * step;
      if (!horizontal) y -= event.deltaY * step;
      render();
    }
  }, { passive: false });

  function centre() {
    const [a, b] = pointers.values();
    if (!b) return a;
    return { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2, span: Math.max(1, Math.hypot(a.x - b.x, a.y - b.y)) };
  }
  stage.addEventListener('pointerdown', event => {
    // A mouse can leave the stage before crossing the capture threshold.
    if (event.isPrimary && pointers.size) {
      pointers.clear();
      stage.removeAttribute('data-panning');
    }
    if (!pointers.size) dragged = false;
    if (locked() || pointers.size >= 2 ||
        event.target.closest('button,.slide-edit-outline,.slide-selection-tools,.slide-text-tools,[contenteditable]')) return;
    if (event.pointerType !== 'touch' && (ratio === 1 ||
        (event.button !== 1 && (event.button !== 0 || event.target.closest('[data-object]'))))) return;
    pointers.set(event.pointerId, point(event));
    gesture = centre();
    if (pointers.size === 2) capture();
  }, true);
  function capture() {
    cancelSlideMotion(frame);
    dragged = true;
    stage.setAttribute('data-panning', '');
    for (const id of pointers.keys()) stage.setPointerCapture(id);
  }
  stage.addEventListener('pointermove', event => {
    if (!pointers.has(event.pointerId)) return;
    pointers.set(event.pointerId, point(event));
    const next = centre();
    if (!dragged) {
      if (ratio === 1 || Math.hypot(next.x - gesture.x, next.y - gesture.y) < 5) return;
      capture();
    }
    event.stopPropagation();
    move(gesture, next, next.span ? ratio * next.span / gesture.span : ratio);
    gesture = next;
  }, true);
  function end(event) {
    if (event.type === 'lostpointercapture' && event.target !== stage) return;
    if (!pointers.delete(event.pointerId)) return;
    if (dragged) event.stopPropagation();
    gesture = centre();
    if (!pointers.size) {
      stage.removeAttribute('data-panning');
      if (ratio < 1.02) reset();
    }
  }
  stage.addEventListener('pointerup', end, true);
  stage.addEventListener('pointercancel', end, true);
  stage.addEventListener('lostpointercapture', end, true);
  stage.addEventListener('click', event => {
    if (dragged && event.detail) {
      event.preventDefault();
      event.stopImmediatePropagation();
    }
  }, true);
  const api = { resize, reset, reveal, key };
  return api;
}
