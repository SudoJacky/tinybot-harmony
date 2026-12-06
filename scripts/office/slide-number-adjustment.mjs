import { revealSlideSurface } from './slide-motion.mjs';

const clamp = (value, min, max) => Math.max(min, Math.min(max, value));

export function buildNumberAdjustment({ parent, panel, frame, strings, cancelLabel, create, control, onClose }) {
  const dialog = create('dialog', parent, undefined, 'slide-number-adjustment');
  dialog.id = 'slide-number-adjustment';
  const veil = create('div', dialog, undefined, 'slide-number-veil');
  veil.setAttribute('aria-hidden', 'true');
  const card = create('form', dialog, undefined, 'slide-number-card');
  const header = create('header', card);
  const heading = create('h1', header);
  heading.id = dialog.id + '-title';
  dialog.setAttribute('aria-labelledby', heading.id);
  const readout = create('span', header, undefined, 'slide-number-readout');
  readout.setAttribute('aria-hidden', 'true');
  const track = create('div', card, undefined, 'slide-wake-track');
  const bars = Array.from({ length: 30 }, () => create('span', track));
  const range = create('input', track);
  range.type = 'range';
  range.autofocus = true;
  range.setAttribute('aria-labelledby', heading.id);
  const message = create('div', card, undefined, 'slide-number-error');
  message.setAttribute('role', 'status');
  message.hidden = true;
  const actions = create('footer', card);
  control(actions, cancelLabel, dismiss);
  const apply = control(actions, strings.apply);
  apply.type = 'submit';
  const viewport = window.visualViewport;
  const reduced = matchMedia('(prefers-reduced-motion: reduce)');
  const observer = new ResizeObserver(position);
  let session;
  let value, previewed, start;
  let frameId, impulse = 0, lastInput = 0, previous = 0;
  let drag, outside;

  function position() {
    const bounds = frame.getBoundingClientRect();
    for (const key of ['left', 'top', 'right', 'bottom']) {
      veil.style.setProperty('--slide-' + key, bounds[key] + 'px');
    }
    const left = viewport?.offsetLeft ?? 0, top = viewport?.offsetTop ?? 0;
    const width = viewport?.width ?? innerWidth, height = viewport?.height ?? innerHeight;
    const target = panel.getBoundingClientRect(), gap = 10;
    card.style.width = Math.max(0, Math.min(344, target.width - gap * 2, width - gap * 2)) + 'px';
    card.style.maxHeight = Math.max(0, Math.min(target.height - gap * 2, height - gap * 2)) + 'px';
    const x = (target.left + target.right - card.offsetWidth) / 2;
    const y = (target.top + target.bottom - card.offsetHeight) / 2;
    card.style.left = clamp(x, left + gap, left + width - card.offsetWidth - gap) + 'px';
    card.style.top = clamp(y, top + gap, top + height - card.offsetHeight - gap) + 'px';
  }

  function fraction() {
    return clamp(((value ?? start) - session.min) / (session.max - session.min), 0, 1);
  }

  function showValue() {
    const formatted = value === undefined ? strings.mixed : value + session.unit;
    readout.textContent = formatted;
    range.setAttribute('aria-valuetext', value === undefined ? formatted + ', ' + start + session.unit : formatted);
  }

  function paint(now) {
    frameId = undefined;
    if (!session || !dialog.open) return;
    if (previewed !== value) {
      previewed = value;
      try {
        if (value === session.value) session.restore();
        else session.preview(value);
      } catch (reason) {
        showError(reason instanceof Error ? reason.message : String(reason));
      }
    }
    const head = fraction() * (bars.length - 1);
    const strength = reduced.matches ? 0 : Math.min(1, Math.abs(impulse)) * Math.exp(-(now - lastInput) / 105);
    for (const [index, bar] of bars.entries()) {
      const distance = index - head;
      const reach = (distance * impulse < 0 ? 1.5 : .8) * (2 + strength * 5);
      const lift = strength * Math.max(0, 1 - Math.abs(distance) / reach) ** 2;
      bar.toggleAttribute('data-filled', index <= Math.round(head));
      bar.toggleAttribute('data-head', index === Math.round(head));
      bar.style.transform = 'scaleY(' + (.22 + lift * .78) + ')';
    }
    if (strength > .014) frameId = requestAnimationFrame(paint);
  }

  function schedulePaint() {
    frameId ??= requestAnimationFrame(paint);
  }

  range.onpointerdown = (event) => {
    if (event.isPrimary && event.button === 0) {
      drag = { id: event.pointerId, value };
      previous = fraction();
      lastInput = performance.now();
    }
  };
  range.oninput = () => {
    value = range.valueAsNumber;
    const now = performance.now(), next = fraction();
    impulse = drag ? clamp((next - previous) * 260 / Math.max(12, now - lastInput), -1, 1) : 0;
    previous = next;
    lastInput = now;
    message.hidden = true;
    showValue();
    schedulePaint();
  };
  range.onpointercancel = (event) => {
    if (event.pointerId !== drag?.id) return;
    value = drag.value;
    drag = undefined;
    impulse = 0;
    range.value = value ?? start;
    showValue();
    schedulePaint();
  };
  range.onpointerup = range.onlostpointercapture = (event) => {
    if (event.pointerId === drag?.id) drag = undefined;
  };
  dialog.onpointerdown = (event) => { outside = event.target === dialog; };
  dialog.onclick = (event) => { if (outside && event.target === dialog) dismiss(); };
  dialog.oncancel = (event) => { event.preventDefault(); dismiss(); };

  card.onsubmit = (event) => {
    event.preventDefault();
    if (value !== session.value) {
      const result = session.commit(value);
      if (result !== true) {
        showError(result);
        return;
      }
    }
    dialog.close('apply');
  };

  function showError(text) {
    message.textContent = text;
    message.hidden = false;
    position();
  }

  dialog.onclose = () => {
    const finished = session;
    session = undefined;
    cancelAnimationFrame(frameId);
    frameId = undefined;
    observer.disconnect();
    window.removeEventListener('resize', position);
    viewport?.removeEventListener('resize', position);
    viewport?.removeEventListener('scroll', position);
    if (dialog.returnValue !== 'apply' && previewed !== finished.value) finished.restore();
    finished.restoreFocus();
    onClose();
  };

  function dismiss() {
    if (!dialog.open) return;
    if (previewed !== session.value) {
      session.restore();
      previewed = session.value;
    }
    dialog.close();
  }

  return {
    active: () => !!session,
    dismiss,
    open(config) {
      if (session) return;
      session = config;
      value = previewed = config.value;
      impulse = 0;
      drag = undefined;
      outside = false;
      heading.textContent = config.label;
      range.min = config.min;
      range.max = config.max;
      range.step = config.step;
      range.value = value ?? config.start;
      start = range.valueAsNumber;
      message.hidden = true;
      dialog.returnValue = '';
      showValue();
      dialog.showModal();
      position();
      paint(performance.now());
      observer.observe(frame);
      observer.observe(panel);
      window.addEventListener('resize', position);
      viewport?.addEventListener('resize', position);
      viewport?.addEventListener('scroll', position);
      revealSlideSurface(card, 0, 4);
    }
  };
}
