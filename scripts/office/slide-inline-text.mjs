import { slideTextPatch } from './slide-elements.mjs';
import { slideIcon } from './slide-controls.mjs';
import { alignments, formatPanels, formatToolbar, positionFormatTools, setSwatch, textStyles } from './slide-format-tools.mjs';
import { revealSlideSurface } from './slide-motion.mjs';

const fontFaces = ['HarmonyOS Sans SC', 'Microsoft YaHei', 'Noto Sans CJK SC', 'Aptos', 'Arial', 'Calibri', 'Georgia', 'Times New Roman', 'Courier New'];

// The browser may add block wrappers and caret-only breaks when editing. Use the same
// text offsets for the live selection, pending replacements, and the DrawingML runs.
function readText(editor) {
  let text = '';
  const offsets = new WeakMap();
  const points = [];
  const runs = [];
  const paragraphs = [];
  function visit(node) {
    if (node.nodeType === Node.TEXT_NODE) {
      const start = text.length;
      offsets.set(node, start);
      text += node.data;
      points.push({ node, start, end: text.length });
      const style = node.parentElement.closest('[data-text-size]');
      if (style && text.length > start) runs.push({ start, end: text.length, style });
      return;
    }
    if (node.nodeType !== Node.ELEMENT_NODE || node.hasAttribute('data-slide-bullet')) return;
    if (node.tagName === 'BR') {
      if (node.hasAttribute('data-slide-break') || node.nextSibling) text += '\n';
      return;
    }
    const positions = [text.length];
    const start = text.length;
    offsets.set(node, positions);
    let previousBlock = false;
    let seen = false;
    for (const [index, child] of [...node.childNodes].entries()) {
      const block = child.nodeType === Node.ELEMENT_NODE && /^(DIV|P)$/.test(child.tagName);
      if (seen && (block || previousBlock)) text += '\n';
      positions[index] = text.length;
      const before = text.length;
      visit(child);
      if (block || text.length !== before) {
        seen = true;
        previousBlock = block;
      }
      positions[index + 1] = text.length;
    }
    if (node !== editor && /^(DIV|P)$/.test(node.tagName) && !node.querySelector('p, div')) {
      paragraphs.push({ start, end: text.length, align: node.dataset.textAlign || 'left' });
    }
    if (!seen) points.push({ node, start: text.length, end: text.length });
  }
  visit(editor);
  return {
    text, runs, paragraphs,
    offset: (node, index) => node?.nodeType === Node.TEXT_NODE ?
      (offsets.has(node) ? offsets.get(node) + index : undefined) : offsets.get(node)?.[index],
    point(index, end) {
      const matches = points.filter((point) => point.start <= index && point.end >= index);
      const match = end ? matches[0] : matches.at(-1);
      return match ? [match.node, index - match.start] : [editor, end ? editor.childNodes.length : 0];
    }
  };
}

export function showFormatSelection(node, range) {
  if (!CSS.highlights) return;
  CSS.highlights.delete('office-format-selection');
  if (!node || !range || range.start === range.end) return;
  const model = readText(node);
  if (range.end > model.text.length) return;
  const selection = new Range();
  selection.setStart(...model.point(range.start, false));
  selection.setEnd(...model.point(range.end, true));
  CSS.highlights.set('office-format-selection', new Highlight(selection));
}

export function buildInlineText({ canvas, strings, create, control, change, signal, refresh, select, selectionNode,
  chooseColor, more, formatButton, inspectorId }) {
  const tools = create('div', canvas.closest('.stage'), undefined, 'slide-text-tools');
  const row = create('div', tools, undefined, 'slide-text-tool-row');
  tools.hidden = true;
  const size = create('input', row, undefined, 'slide-text-size');
  size.type = 'number';
  size.min = 4;
  size.max = 300;
  size.step = .01;
  size.placeholder = strings.fontSize;
  size.setAttribute('aria-label', strings.fontSize);
  const commands = create('div', row, undefined, 'slide-format-commands');
  const styles = control(commands, strings.textStyle, undefined, 'textStyle');
  function toggleStyle(parent, key) {
    const button = control(parent, strings[key], () => apply({ [key]: button.getAttribute('aria-pressed') !== 'true' }), key);
    return [key, button];
  }
  const underline = toggleStyle(commands, 'underline');
  const color = control(commands, strings.textColor, () => {
    const { id, range, color: currentColor } = session;
    chooseColor(color, strings.textColor, currentColor, (value, group) => {
      if (session?.id !== id) return false;
      if (value) return apply({ color: value }, range, group);
      place(range);
    }, false);
  });
  color.className = 'slide-format-swatch';
  color.title = color.dataset.tip = strings.textColor;
  color.setAttribute('aria-label', strings.textColor);
  color.textContent = '';
  const align = control(commands, strings.align, undefined, 'left');
  const link = control(commands, strings.link, editLink, 'link');
  const moreButton = control(commands, strings.moreFormat, more, 'more');
  moreButton.setAttribute('aria-controls', inspectorId);
  const updateNavigation = formatToolbar(commands, strings.formatSelection);
  const panels = formatPanels(tools, position);
  const styleRow = create('div', tools, undefined, 'slide-format-pane slide-text-style');
  styles.onclick = panels.add(styles, styleRow, 'inline-text-style');
  const face = create('select', styleRow, undefined, 'slide-text-font');
  face.setAttribute('aria-label', strings.font);
  face.append(new Option(strings.font, ''));
  face.firstElementChild.disabled = true;
  for (const family of fontFaces) face.append(new Option(family, family));
  face.onchange = () => apply({ fontFace: face.value });
  const toggles = create('div', styleRow, undefined, 'slide-format-options');
  const emphasis = [underline, ...textStyles.filter((key) => key !== 'underline').map((key) => toggleStyle(toggles, key))];
  const alignRow = create('div', tools, undefined, 'slide-format-pane slide-format-options');
  align.onclick = panels.add(align, alignRow, 'inline-text-alignment');
  const alignment = alignments.map((key) => [key, control(alignRow, strings[key], () => apply({ align: key }), key)]);
  const linkRow = create('div', tools, undefined, 'slide-text-tool-row slide-text-link');
  panels.add(link, linkRow, 'inline-text-link');
  const address = create('input', linkRow);
  address.type = 'text';
  address.inputMode = 'url';
  address.maxLength = 2048;
  address.autocomplete = 'off';
  address.placeholder = 'https://';
  address.setAttribute('aria-label', strings.linkAddress);
  const notice = create('div', tools, undefined, 'slide-text-notice');
  notice.setAttribute('role', 'status');
  notice.hidden = true;
  let session;
  let sizeGroup, linkGroup;

  function setNotice(message = '') {
    notice.hidden = !message;
    notice.textContent = message;
    position();
  }

  function position() { positionFormatTools(tools, session?.node); }

  function selection(model) {
    const range = document.getSelection();
    if (!session.node.contains(range.anchorNode) || !session.node.contains(range.focusNode)) return undefined;
    const anchor = model.offset(range.anchorNode, range.anchorOffset), focus = model.offset(range.focusNode, range.focusOffset);
    return anchor === undefined || focus === undefined ? undefined : { start: Math.min(anchor, focus), end: Math.max(anchor, focus) };
  }

  function place(range) {
    const model = readText(session.node);
    const [start, from] = model.point(range.start, false);
    const [end, to] = range.start === range.end ? [start, from] : model.point(range.end, true);
    session.node.focus({ preventScroll: true });
    document.getSelection().setBaseAndExtent(start, from, end, to);
    session.range = range;
    updateTools();
  }

  function updateTools() {
    if (!session) return;
    const model = readText(session.node);
    if (!tools.contains(document.activeElement)) session.range = selection(model) ?? session.range;
    const { start, end } = session.range;
    const selected = model.runs.filter((run) => run.start < end && start < run.end && start < end);
    const values = (name) => new Set(selected.map(({ style }) => style.dataset[name]));
    const sizes = values('textSize');
    if (document.activeElement !== size) size.value = sizes.size === 1 ? [...sizes][0] : '';
    size.disabled = styles.disabled = color.disabled = link.disabled = !selected.length;
    for (const [key, button] of emphasis) {
      const states = new Set(selected.map(({ style }) => style.hasAttribute('data-text-' + key)));
      button.disabled = !selected.length;
      button.setAttribute('aria-pressed', states.size > 1 ? 'mixed' : String(states.has(true)));
    }
    const families = values('textFont');
    const currentFont = families.size === 1 ? [...families][0] : '';
    if (currentFont && ![...face.options].some((option) => option.value === currentFont)) face.append(new Option(currentFont, currentFont));
    if (document.activeElement !== face) face.value = currentFont || '';
    face.disabled = !selected.length;
    const colors = values('textColor');
    session.color = colors.size === 1 ? [...colors][0] : undefined;
    setSwatch(color, session.color);
    const paragraphStyles = new Set(model.paragraphs.filter((paragraph) => start <= paragraph.end &&
      (start === end ? paragraph.start <= start : paragraph.start < end)).map((paragraph) => paragraph.align));
    const currentAlign = paragraphStyles.size === 1 ? [...paragraphStyles][0] : undefined;
    if (align.dataset.align !== (currentAlign || 'left')) {
      align.dataset.align = currentAlign || 'left';
      align.replaceChildren(slideIcon(align.dataset.align));
    }
    for (const [key, button] of alignment) button.setAttribute('aria-pressed', String(key === currentAlign));
    const urls = values('textLink');
    session.address = urls.size === 1 ? [...urls][0] : undefined;
    link.toggleAttribute('data-linked', [...urls].some(Boolean));
    if (!selected.length && panels.current() !== 'inline-text-alignment') panels.close();
    updateNavigation();
    position();
  }

  function sync() {
    const model = readText(session.node);
    const { start, end } = session.intent || {};
    const insertedEnd = model.text.length - session.text.length + end;
    const atSelection = insertedEnd >= start && session.text.slice(0, start) === model.text.slice(0, start) &&
      session.text.slice(end) === model.text.slice(insertedEnd);
    const patch = session.text === model.text ? undefined : atSelection ?
      { start, end, text: model.text.slice(start, insertedEnd) } : slideTextPatch(session.text, model.text);
    session.intent = undefined;
    if (patch) {
      session.patches.push(patch);
      session.text = model.text;
      signal();
    }
    return model;
  }

  function activate(id, range, point, keepFocus = false) {
    const node = selectionNode();
    if (!node) return;
    const caret = point && document.caretRangeFromPoint?.(point.clientX, point.clientY);
    const model = readText(node);
    const index = caret && model.offset(caret.startContainer, caret.startOffset);
    const composition = new AbortController();
    session = { id, node, text: model.text, original: model.text, patches: [], range: { start: 0, end: 0 }, composition };
    node.contentEditable = 'plaintext-only';
    node.setAttribute('role', 'textbox');
    node.setAttribute('aria-multiline', 'true');
    node.onbeforeinput = () => { if (!session.composing) session.intent = selection(readText(node)); };
    node.oninput = () => {
      if (!session.composing) { sync(); updateTools(); }
    };
    node.addEventListener('compositionstart', () => { session.composing = true; }, { signal: composition.signal });
    node.addEventListener('compositionend', () => { session.composing = false; sync(); updateTools(); }, { signal: composition.signal });
    if (tools.hidden) {
      tools.hidden = false;
      revealSlideSurface(tools, 0, 0);
    }
    const offset = index ?? model.text.length;
    refresh();
    session.range = range ?? { start: offset, end: offset };
    if (keepFocus) updateTools();
    else place(session.range);
  }

  function detach(current, keepTools = false) {
    const { node } = current;
    node.removeAttribute('contenteditable');
    node.removeAttribute('aria-multiline');
    node.setAttribute('role', 'group');
    node.onbeforeinput = node.oninput = null;
    current.composition.abort();
    session = undefined;
    if (keepTools) return;
    tools.hidden = true;
    panels.close();
    setNotice();
  }

  function finish(format, cancel = false, group) {
    if (!session) return true;
    if (session.composing) return false;
    const model = sync();
    const current = session;
    const openPanel = panels.current();
    if (model.text.length > Math.max(5000, current.original.length) && !cancel) {
      setNotice(strings.textLimit);
      return false;
    }
    const modified = current.text !== current.original;
    if (!cancel && (format || modified)) {
      const changes = modified ? { textPatches: current.patches, ...format } : format;
      session = undefined;
      if (!change(changes, group)) { session = current; setNotice(strings.textEditFailed); return false; }
    }
    detach(current, !!group);
    refresh(current.patches.length > 0 && (cancel || !modified));
    if (format) {
      activate(current.id, current.range, undefined, !!group);
      if (openPanel && (group || openPanel !== 'inline-text-link')) panels.show(openPanel);
    }
    else if (document.activeElement === current.node || tools.contains(document.activeElement)) selectionNode()?.focus({ preventScroll: true });
    return true;
  }

  function apply(format, range = session?.range, group) {
    return !!range && (range.start !== range.end || format.align) && finish({ ...format, textRange: range }, false, group);
  }

  function editLink() {
    if (!linkRow.hidden) { hideLink(); return; }
    address.value = session.address ?? '';
    panels.show('inline-text-link');
    address.focus({ preventScroll: true });
    address.select();
  }

  function hideLink() {
    panels.close();
    setNotice();
    place(session.range);
  }

  function updateLink() {
    if (!session) return;
    const value = address.value.trim();
    if (value) {
      try {
        const url = new URL(value);
        if (!/^(?:https?:\/\/[^/?#]+|mailto:[^?]+@[^?]+)/i.test(value) || /[\s\\<>"]/u.test(value) ||
            (url.protocol !== 'mailto:' && !url.hostname)) throw new Error();
      } catch { setNotice(strings.invalidLink); return; }
    }
    if (value === (session.address ?? '') || apply({ link: value || null }, session.range, linkGroup ??= {})) setNotice();
  }

  address.onfocus = () => { linkGroup = {}; };
  address.oninput = (event) => { if (!event.isComposing) updateLink(); };
  address.addEventListener('compositionend', updateLink);
  size.onfocus = () => { sizeGroup = {}; };
  size.oninput = () => {
    if (size.value && size.validity.valid) apply({ fontSize: Number(size.value) }, session?.range, sizeGroup ??= {});
  };
  tools.addEventListener('pointerdown', (event) => {
    if (event.target.closest('button')) event.preventDefault();
  });
  document.addEventListener('selectionchange', updateTools);
  document.addEventListener('pointerdown', (event) => {
    if (session && !canvas.contains(event.target) && !tools.contains(event.target) && !formatButton.contains(event.target)) finish();
  });
  document.addEventListener('focusin', (event) => {
    if (session && !canvas.contains(event.target) && !tools.contains(event.target) && !formatButton.contains(event.target)) finish();
  });
  new ResizeObserver(position).observe(tools.parentElement);
  window.visualViewport?.addEventListener('resize', position);
  window.visualViewport?.addEventListener('scroll', position);

  function key(event) {
    if (!session || !(session.node.contains(event.target) || tools.contains(event.target)) || event.isComposing || session.composing) return false;
    const modified = event.ctrlKey || event.metaKey;
    if (modified) updateTools();
    if (event.key === 'Escape') {
      if (!linkRow.hidden) hideLink();
      else if (panels.close()) place(session.range);
      else finish(undefined, true);
    } else if (event.key === 'Enter' && event.target === address) {
      if (notice.hidden) hideLink();
    } else if (event.key === 'Enter' && event.target === size) {
      if (size.value && size.checkValidity()) place(session.range);
      else size.reportValidity();
    }
    else if (event.key === 'Enter' && modified) finish();
    else if (event.key.toLowerCase() === 'k' && modified && !link.disabled) editLink();
    else if (modified && !event.target.closest('input,select') && ['b', 'i', 'u'].includes(event.key.toLowerCase())) {
      const key = { b: 'bold', i: 'italic', u: 'underline' }[event.key.toLowerCase()];
      emphasis.find(([style]) => style === key)[1].click();
    }
    else return false;
    event.preventDefault();
    return true;
  }

  return {
    begin(id, point) {
      if (session?.id === id) return true;
      if (!finish()) return false;
      if (!select(id)) return false;
      activate(id, undefined, point);
      return !!session;
    },
    finish: () => finish(), key,
    range() {
      if (!session) return undefined;
      updateTools();
      return { ...session.range };
    },
    active: () => !!session,
    dirty: () => !!session && session.text !== session.original
  };
}
