import { AlignCenter, AlignJustify, AlignLeft, AlignRight, AlignVerticalJustifyCenter, AlignVerticalJustifyEnd,
  AlignVerticalJustifyStart, ArrowDown, ArrowRight, ArrowUp, Bold, CaseSensitive, ChartColumn, ChartLine, ChartPie, Check,
  ChevronLeft, ChevronRight, ChevronsDown, ChevronsUp, Circle, CopyPlus, Crop, Ellipsis, Image, Italic, Layers, LayoutGrid, Link2, Maximize2, MessageSquareText,
  ListChecks, Minimize2, Minus, Monitor, Move, PaintBucket, Paintbrush, PanelLeft, Paperclip, Pencil, Plus, Redo2, RefreshCw, RotateCcw,
  Rows3, Columns3, Save, Scan, Shapes, Sparkles, Square, SquareDashed, SquarePlus, Strikethrough, Table2, Trash2, Type, Underline, Undo2, X,
  ZoomIn, createElement } from 'lucide';
import { moveLiquidIndicator, revealSlideSurface } from './slide-motion.mjs';

const icons = { slide: SquarePlus, text: Type, image: Image, crop: Crop, chart: ChartColumn, shape: Shapes,
  table: Table2, annotate: MessageSquareText, pages: PanelLeft, previous: ChevronLeft, next: ChevronRight,
  checkLayout: ListChecks, sync: RefreshCw, duplicate: CopyPlus, zoom: ZoomIn,
  insert: LayoutGrid, plus: Plus, minus: Minus, rows: Rows3, columns: Columns3,
  place: Scan, move: Move, moveEarlier: ArrowUp, moveLater: ArrowDown,
  asset: Paperclip, submit: ArrowUp, generate: Sparkles, close: X,
  bar: ChartColumn, lineChart: ChartLine, doughnut: ChartPie, rect: Square, ellipse: Circle, rightArrow: ArrowRight, line: Minus,
  format: Paintbrush, save: Save, undo: Undo2, redo: Redo2, background: Monitor, layers: Layers,
  layerFront: ChevronsUp, layerForward: ArrowUp, layerBackward: ArrowDown, layerBack: ChevronsDown,
  check: Check, edit: Pencil, delete: Trash2, reset: RotateCcw, expand: Maximize2, collapse: Minimize2,
  bold: Bold, italic: Italic, underline: Underline, strike: Strikethrough, link: Link2, left: AlignLeft, center: AlignCenter,
  right: AlignRight, justify: AlignJustify, top: AlignVerticalJustifyStart, middle: AlignVerticalJustifyCenter, bottom: AlignVerticalJustifyEnd,
  textStyle: CaseSensitive, fill: PaintBucket, border: SquareDashed, more: Ellipsis };

const presets = { chart: ['bar', 'line', 'doughnut'], shape: ['rect', 'ellipse', 'rightArrow', 'line'] };

export function presetKey(type, preset) {
  return type === 'chart' && preset === 'line' ? 'lineChart' : preset || type;
}

export function slideIcon(name) {
  return createElement(icons[name], { class: 'tool-icon', 'stroke-width': '1.7', 'aria-hidden': 'true', focusable: 'false' });
}

export function buildInsertPicker(trigger, labels, choose) {
  const dialog = document.getElementById('insert-picker');
  const categories = dialog.querySelector('.insert-types');
  const detail = dialog.querySelector('.insert-presets');
  const viewport = window.visualViewport;
  let category;
  let direct = false;
  const mode = document.createElement('div');
  mode.className = 'slide-switch insert-mode';
  mode.setAttribute('role', 'group');
  mode.setAttribute('aria-label', labels.editor.insertionMode);
  const indicator = document.createElement('span');
  indicator.className = 'slide-switch-indicator';
  mode.append(indicator);
  categories.append(mode);
  const ask = action(mode, 'generate', labels.editor.askInsert, () => switchMode(false));
  const local = action(mode, 'plus', labels.editor.directInsert, () => switchMode(true));
  ask.setAttribute('aria-pressed', 'true');
  local.setAttribute('aria-pressed', 'false');

  function switchMode(value) {
    if (value === direct) return;
    direct = value;
    moveLiquidIndicator(indicator, () => mode.style.setProperty('--slot', Number(direct)));
    ask.setAttribute('aria-pressed', String(!direct));
    local.setAttribute('aria-pressed', String(direct));
    back();
  }

  function action(parent, icon, label, run) {
    const item = document.createElement('button');
    item.type = 'button';
    item.append(slideIcon(icon), label);
    item.onclick = run;
    parent.append(item);
    return item;
  }

  function position() {
    const dock = trigger.parentElement.getBoundingClientRect();
    const left = viewport?.offsetLeft ?? 0, top = viewport?.offsetTop ?? 0;
    const width = viewport?.width ?? innerWidth, height = viewport?.height ?? innerHeight;
    const compact = width <= 500;
    dialog.classList.toggle('compact', compact);
    dialog.style.setProperty('--menu-width', Math.max(0, width - 16) + 'px');
    dialog.style.setProperty('--menu-height', Math.max(0, height - 16) + 'px');
    const branchTop = category && !compact ? Math.max(0, category.offsetTop - mode.offsetTop - categories.scrollTop) : 0;
    const below = Math.max(0, top + height - 8 - (dock.bottom + 6) - detail.offsetHeight);
    dialog.style.setProperty('--branch-y', Math.min(branchTop, below) + 'px');
    // Align the first panel to the dock's trailing edge and keep both panels inside the visible viewport.
    const firstWidth = categories.offsetWidth || detail.offsetWidth;
    const aligned = Math.max(dock.left, dock.right - firstWidth);
    dialog.style.left = Math.max(left + 8, Math.min(aligned, left + width - dialog.offsetWidth - 8)) + 'px';
    dialog.style.top = Math.max(top + 8, Math.min(dock.bottom + 6, top + height - dialog.offsetHeight - 8)) + 'px';
  }

  function back() {
    const previous = category;
    category = undefined;
    detail.hidden = true;
    dialog.classList.remove('with-presets');
    previous?.setAttribute('aria-expanded', 'false');
    position();
    if (previous && dialog.open && dialog.classList.contains('compact')) revealSlideSurface(categories, -6, 0);
    return previous;
  }

  function openPresets(type, item, focus) {
    if (item !== category) {
      category?.setAttribute('aria-expanded', 'false');
      category = item;
      item.setAttribute('aria-expanded', 'true');
      detail.replaceChildren();
      const backButton = action(detail, 'previous', labels.kinds[type], () => back().focus());
      backButton.className = 'preset-back';
      backButton.setAttribute('aria-label', labels.previous);
      for (const preset of presets[type]) {
        const key = presetKey(type, preset);
        action(detail, key, labels.kinds[key], () => { dialog.close(); choose(type, preset, direct); });
      }
      detail.hidden = false;
      dialog.classList.add('with-presets');
      position();
      revealSlideSurface(detail, 6, 0);
    }
    if (focus) detail.querySelector('button:not(.preset-back)').focus();
  }

  for (const type of ['chart', 'table', 'shape', 'slide', 'text', 'image']) {
    const item = action(categories, type, labels.kinds[type], () => {
      if (presets[type]) openPresets(type, item, true);
      else { dialog.close(); choose(type, undefined, direct); }
    });
    if (presets[type]) {
      item.setAttribute('aria-expanded', 'false');
      item.append(slideIcon('next'));
    }
    item.onpointerenter = (event) => {
      if (event.pointerType !== 'mouse' || dialog.classList.contains('compact')) return;
      if (presets[type]) openPresets(type, item, false);
      else if (category) back();
    };
  }

  trigger.setAttribute('aria-haspopup', 'dialog');
  trigger.setAttribute('aria-expanded', 'false');
  trigger.setAttribute('aria-controls', dialog.id);
  dialog.setAttribute('aria-label', labels.insert);
  trigger.onclick = () => {
    back();
    dialog.showModal();
    position();
    revealSlideSurface(dialog, 0, -4);
    categories.querySelector(':scope > button').focus({ preventScroll: true });
    trigger.setAttribute('aria-expanded', 'true');
    window.addEventListener('resize', position);
    viewport?.addEventListener('resize', position);
    viewport?.addEventListener('scroll', position);
  };
  dialog.onclose = () => {
    if (dialog.open) return;
    back();
    trigger.setAttribute('aria-expanded', 'false');
    window.removeEventListener('resize', position);
    viewport?.removeEventListener('resize', position);
    viewport?.removeEventListener('scroll', position);
  };
  dialog.onclick = (event) => {
    const box = dialog.getBoundingClientRect();
    if (event.target === dialog && (event.clientX < box.left || event.clientX > box.right ||
      event.clientY < box.top || event.clientY > box.bottom)) dialog.close();
  };
  dialog.onkeydown = (event) => {
    const item = event.target.closest('button');
    if (!item) return;
    if (['ArrowDown', 'ArrowUp', 'Home', 'End'].includes(event.key)) {
      const items = [...item.parentElement.querySelectorAll(':scope > button')].filter(node => node.offsetHeight);
      const delta = event.key === 'ArrowDown' ? 1 : -1;
      const index = event.key === 'Home' ? 0 : event.key === 'End' ? items.length - 1 :
        (items.indexOf(item) + delta + items.length) % items.length;
      items[index].focus();
    } else if (mode.contains(item) && ['ArrowLeft', 'ArrowRight'].includes(event.key)) {
      const target = item === local ? ask : local;
      target.click();
      target.focus();
    } else if (event.key === 'ArrowRight' && categories.contains(item) && item.hasAttribute('aria-expanded')) {
      item.click();
    } else if ((event.key === 'ArrowLeft' || event.key === 'Escape') && category) {
      back().focus();
    } else return;
    event.preventDefault();
  };
}
