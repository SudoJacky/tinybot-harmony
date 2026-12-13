import { slideIcon } from './slide-controls.mjs';
import { revealSlideSurface } from './slide-motion.mjs';

// An existing draft may also have a document comment at the same anchor.
// A different instruction (or an insert at the same position) stays independent.
export function draftMatch(entry, drafts) {
  return drafts.find(mark => !mark.insert && mark.slideId === entry.slideId &&
    mark.objectId === entry.objectId && mark.comment.trim() === entry.comment.trim() &&
    ['x', 'y', 'w', 'h'].every(key => mark.bounds?.[key] === entry.bounds?.[key]));
}

// Both kinds of pins live in screen pixels outside the scaled slide. Place
// them together so a second thread at the same point can still be opened.
export function placeSlidePins(frame) {
  if (frame.placingPins || !frame.querySelector('.stage-mark,.slide-review-pin')) return;
  frame.placingPins = true;
  requestAnimationFrame(() => {
    frame.placingPins = false;
    const width = frame.clientWidth, height = frame.clientHeight;
    const pins = Array.from(frame.querySelectorAll('.stage-mark,.slide-review-pin'), pin =>
      ({ pin, w: pin.offsetWidth, h: pin.offsetHeight, anchor: pin.anchor }));
    const placed = [];
    for (const { pin, w, h, anchor } of pins) {
      const x = anchor ? Math.max(0, Math.min(width - w, anchor.x * width - w / 2 - 9)) : width - w;
      const y = anchor ? Math.max(0, Math.min(height - h, anchor.y * height - h / 2 - 9)) : 0;
      const positions = [[0, 0], [-w, 0], [w, 0], [0, -h], [0, h], [-w, h], [w, h], [-w, -h], [w, -h]];
      const choices = positions.map(([dx, dy]) => ({
        left: Math.max(0, Math.min(width - w, Math.round(x + dx))),
        top: Math.max(0, Math.min(height - h, Math.round(y + dy))), w, h
      }));
      const position = choices.find(p => placed.every(q => p.left + w <= q.left || q.left + q.w <= p.left ||
        p.top + h <= q.top || q.top + q.h <= p.top)) || choices[0];
      placed.push(position);
      pin.style.left = position.left + 'px';
      pin.style.top = position.top + 'px';
      pin.style.right = 'auto';
    }
  });
}

function reviewDialog({ labels, create, control }, title, icon) {
  const dialog = create('dialog', document.body, undefined, 'slide-review-dialog');
  dialog.setAttribute('aria-label', title);
  const header = create('header', dialog);
  header.append(slideIcon(icon));
  create('h2', header, title);
  const close = control(header, labels.close, () => dialog.close(), 'close');
  const list = create('div', dialog, undefined, 'review-list');
  const footer = create('footer', dialog);
  const status = create('span', footer, '');
  status.setAttribute('role', 'status');
  dialog.onclose = () => dialog.remove();
  dialog.showModal();
  revealSlideSurface(dialog);
  return { dialog, close, list, footer, status };
}

export function reviewDrafts(ui, entries, describe, apply) {
  const { labels, create, control } = ui;
  const strings = labels.editor;
  const { dialog, close, list, footer, status } = reviewDialog(ui, strings.draftCheck, 'sync');
  const selected = new Set();
  const confirm = control(footer, strings.draftMoved, () => {
    if (!selected.size) return;
    status.textContent = '';
    dialog.oncancel = (event) => event.preventDefault();
    list.inert = close.disabled = confirm.disabled = true;
    apply([...selected], (message) => {
      if (!message) { dialog.close(); return; }
      dialog.oncancel = null;
      list.inert = close.disabled = confirm.disabled = false;
      status.textContent = message;
    });
  });
  confirm.className = 'review-confirm';
  confirm.disabled = true;
  for (const entry of entries) {
    const next = describe(entry);
    const row = create('label', list, undefined, 'draft-revision');
    const checkbox = create('input', row, undefined, 'slide-checkbox');
    checkbox.type = 'checkbox';
    checkbox.disabled = !next;
    const body = create('div', row);
    create('strong', body, entry.comment);
    if (!next || entry.location !== next.target.location) create('del', body, entry.location);
    if (next) {
      const target = next.target;
      const current = create('div', body, undefined, 'draft-location');
      current.append(slideIcon('rightArrow'));
      create('span', current, target.location);
      if (target.excerpt && !target.location.includes(target.excerpt)) create('small', body, target.excerpt);
      checkbox.onchange = () => {
        if (checkbox.checked) selected.add(next);
        else selected.delete(next);
        confirm.disabled = !selected.size;
        confirm.textContent = strings.draftMoved + (selected.size ? ' (' + selected.size + ')' : '');
      };
    } else create('small', body, strings.draftMissing);
  }
}

export async function reviewLayout(ui, measure, describe, focus, annotate) {
  const { labels, create, control } = ui;
  const strings = labels.editor;
  const names = { 'off-slide': strings.inspectOff, 'text-overflow': strings.inspectText,
    'table-overflow': strings.inspectTable, 'small-body-text': strings.inspectSmall,
    'image-unavailable': strings.inspectImage, overlap: strings.inspectOverlap };
  const { dialog, list, status } = reviewDialog(ui, strings.inspectLayout, 'checkLayout');
  list.setAttribute('aria-busy', 'true');
  try {
    await measure(({ page, issues }, total) => {
      if (!dialog.open) return false;
      status.textContent = strings.inspectProgress.replace('{0}', page).replace('{1}', total);
      if (!issues.length) return;
      const title = labels.page.replace('{0}', page);
      create('h3', list, title);
      for (const issue of issues) {
        const row = create('div', list, undefined, 'review-issue');
        const name = names[issue.kind];
        const detail = describe(page, issue);
        const jump = control(row, name, () => { dialog.close(); focus(page, issue); });
        jump.title = strings.inspectFocus;
        create('span', jump, detail);
        const comment = control(row, strings.inspectComment, () => {
          if (annotate(page, issue, name + ' · ' + detail)) dialog.close();
          else status.textContent = strings.commentLimit;
        }, 'annotate');
        comment.className = 'review-annotate';
      }
    });
    if (dialog.open && !list.childElementCount) {
      const empty = create('div', list, undefined, 'review-clear');
      empty.append(slideIcon('check'));
      create('p', empty, strings.inspectClear);
    }
  } catch (error) {
    status.textContent = error.message || String(error);
  } finally {
    list.setAttribute('aria-busy', 'false');
  }
}
