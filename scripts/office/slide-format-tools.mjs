import { allowsSlideMotion, animateSlideChange, cancelSlideMotion, revealSlideSurface } from './slide-motion.mjs';

export const textAlign = { l: 'left', ctr: 'center', r: 'right', just: 'justify' };
export const alignments = Object.values(textAlign);
export const textStyles = ['bold', 'italic', 'underline', 'strike'];
export const fontFaces = ['HarmonyOS Sans SC', 'Microsoft YaHei', 'Noto Sans CJK SC', 'Aptos', 'Arial', 'Calibri', 'Georgia', 'Times New Roman', 'Courier New'];
export function textScope(range) { return range && range.end > range.start ? range : undefined; }

export function fontSizeInput(parent, label, create) {
  const size = create('input', parent, undefined, 'slide-text-size');
  size.type = 'number';
  size.min = 4;
  size.max = 300;
  size.step = .01;
  size.placeholder = label;
  size.setAttribute('aria-label', label);
  return size;
}

export function fontPicker(parent, label, create, change, { placeholder = label, custom } = {}) {
  const face = create('select', parent, undefined, 'slide-text-font');
  if (parent.tagName !== 'LABEL') face.setAttribute('aria-label', label);
  face.append(new Option(placeholder, ''));
  face.firstElementChild.disabled = true;
  for (const family of fontFaces) face.append(new Option(family, family));
  const customOption = custom ? new Option(custom.label + '…', '') : null;
  if (customOption) face.add(customOption);
  let current = '';
  face.onchange = () => {
    if (customOption && face.selectedOptions[0] === customOption) {
      face.value = current;
      custom.open(face);
    } else if (change(face.value) === false) face.value = current;
  };
  return (value) => {
    if (value && ![...face.options].some((option) => option.value === value)) face.add(new Option(value, value), customOption);
    current = value || '';
    if (custom || document.activeElement !== face) face.value = current;
  };
}
export const borderPatterns = ['solid', 'dash', 'dot'];

export function setSwatch(button, color) {
  button.toggleAttribute('data-has-color', !!color);
  button.style.setProperty('--format-color', color || 'transparent');
}

export function positionFormatTools(tools, node) {
  if (!node || !tools.isConnected || tools.hidden) return;
  const rect = node.getBoundingClientRect(), stage = tools.parentElement.getBoundingClientRect();
  tools.style.visibility = rect.bottom < stage.top || rect.top > stage.bottom || rect.left > stage.right ||
    rect.right < stage.left ? 'hidden' : '';
  const viewport = window.visualViewport;
  const left = Math.max(0, (viewport?.offsetLeft ?? 0) - stage.left) + 4;
  const top = Math.max(0, (viewport?.offsetTop ?? 0) - stage.top) + 4;
  const right = Math.min(stage.width, (viewport?.offsetLeft ?? 0) + (viewport?.width ?? innerWidth) - stage.left) - 4;
  const bottom = Math.min(stage.height, (viewport?.offsetTop ?? 0) + (viewport?.height ?? innerHeight) - stage.top) - 4;
  tools.style.maxWidth = Math.max(0, right - left) + 'px';
  const x = (rect.left + rect.right - tools.offsetWidth) / 2 - stage.left;
  const height = tools.offsetHeight;
  const above = rect.top - stage.top - height - 8;
  const below = rect.bottom - stage.top + 8;
  const frame = node.closest('.slide-frame').getBoundingClientRect();
  // Use the phone's empty margins first. When space is tight, cover the smaller part of the object.
  const outside = frame.top - stage.top - height - 10;
  const y = stage.width < 600 && outside >= top ? outside :
    above >= top || (below + height > bottom && top - above < below + height - bottom) ? above : below;
  tools.style.left = Math.max(left, Math.min(right - tools.offsetWidth, x)) + 'px';
  tools.style.top = Math.max(top, Math.min(bottom - tools.offsetHeight, y)) + 'px';
}

// Disclosure rows stay in the same floating surface, so inputs can use normal focus and keyboard behavior.
export function formatPanels(surface, reposition) {
  const entries = new Map();
  let current;
  function show(key, clicked = false) {
    if (key === current) return;
    const before = clicked && allowsSlideMotion() && surface.getBoundingClientRect();
    if (before) cancelSlideMotion(surface);
    current = key;
    for (const [name, { trigger, row }] of entries) {
      row.hidden = name !== current;
      trigger.setAttribute('aria-expanded', String(!row.hidden));
    }
    reposition();
    if (before) {
      const after = surface.getBoundingClientRect();
      // Keep the resized toolbar inside the space covered by its two visible positions.
      const x = Math.min(before.left, Math.max(before.right, after.right) - after.width) - after.left;
      const y = Math.min(before.top, Math.max(before.bottom, after.bottom) - after.height) - after.top;
      if (x || y) animateSlideChange(surface, { translate: x + 'px ' + y + 'px' }, { translate: '0px 0px' });
      if (key) revealSlideSurface(entries.get(key).row, 0, 0);
    }
  }
  return {
    add(trigger, row, id) {
      row.id = id;
      row.hidden = true;
      row.setAttribute('role', 'group');
      row.setAttribute('aria-label', trigger.getAttribute('aria-label'));
      trigger.setAttribute('aria-controls', id);
      trigger.setAttribute('aria-expanded', 'false');
      entries.set(id, { trigger, row });
      return (event) => {
        show(current === id ? undefined : id, true);
        if (current && event?.detail === 0) row.querySelector('button:enabled, select:enabled, input:enabled')?.focus();
      };
    },
    show,
    current: () => current,
    close(restoreFocus = false) {
      if (!current) return false;
      const { trigger } = entries.get(current);
      show(undefined);
      if (restoreFocus) trigger.focus({ preventScroll: true });
      return true;
    }
  };
}

export function formatToolbar(row, label) {
  row.setAttribute('role', 'toolbar');
  row.setAttribute('aria-label', label);
  row.setAttribute('focusgroup', 'toolbar wrap');
  if ('focusGroup' in HTMLElement.prototype) return () => {};
  const buttons = () => [...row.querySelectorAll('button')].filter((node) => !node.hidden && !node.disabled);
  function setActive(target) {
    for (const button of row.querySelectorAll('button')) button.tabIndex = button === target ? 0 : -1;
  }
  row.addEventListener('focusin', ({ target }) => { if (target instanceof HTMLButtonElement) setActive(target); });
  row.addEventListener('keydown', (event) => {
    const visible = buttons();
    const index = visible.indexOf(event.target);
    if (index < 0) return;
    let target;
    if (event.key === 'Home') target = visible[0];
    if (event.key === 'End') target = visible.at(-1);
    const direction = getComputedStyle(row).direction === 'rtl' ? -1 : 1;
    if (event.key === 'ArrowLeft') target = visible[(visible.length + index - direction) % visible.length];
    if (event.key === 'ArrowRight') target = visible[(visible.length + index + direction) % visible.length];
    if (target) { event.preventDefault(); target.focus(); }
  });
  return () => {
    const visible = buttons();
    setActive(visible.find((button) => button.tabIndex === 0) || visible[0]);
  };
}
