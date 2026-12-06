import { children, xmlText } from './package.mjs';
import { PRESENTATION } from './slide-elements.mjs';

const URI = '{EA803C69-D08D-4787-BE83-15EC2DA6ABCA}';
const NS = 'urn:tinybot:slide-comments:1';

function validate(comments) {
  if (!Array.isArray(comments) || comments.length > 500) throw new Error('Expected at most 500 slide comments.');
  const ids = new Set();
  for (const { id, slideId, objectId, bounds, comment, resolved } of comments) {
    if (typeof id !== 'string' || !/^[\da-z-]{1,64}$/i.test(id) || ids.has(id) ||
        typeof slideId !== 'string' || !/^\d+$/.test(slideId) ||
        (objectId !== undefined && (typeof objectId !== 'string' || !/^\d+$/.test(objectId))) ||
        (bounds !== undefined && (!bounds || ![bounds.x, bounds.y, bounds.w, bounds.h].every((n) => Number.isFinite(n) && n >= 0 && n <= 1) ||
          bounds.x + bounds.w > 1.000001 || bounds.y + bounds.h > 1.000001)) ||
        !xmlText(comment).trim() || comment.length > 2000 || typeof resolved !== 'boolean') throw new Error('Invalid slide comment.');
    ids.add(id);
  }
  return comments;
}

function extension(presentation) {
  const list = children(presentation, PRESENTATION, 'extLst')[0];
  return { list, node: list && children(list, PRESENTATION, 'ext').find((ext) => ext.getAttribute('uri') === URI) };
}

export function readSlideComments(presentation) {
  const { node } = extension(presentation);
  if (!node) return [];
  const review = children(node, NS, 'comments')[0];
  if (!review) throw new Error('Missing slide comments.');
  return validate(JSON.parse(review.textContent));
}

export function writeSlideComments(document, comments) {
  validate(comments);
  const presentation = document.documentElement;
  let { list, node } = extension(presentation);
  if (node) list.removeChild(node);
  if (!comments.length) return;
  if (!list) {
    list = document.createElementNS(PRESENTATION, 'p:extLst');
    presentation.appendChild(list);
  }
  node = document.createElementNS(PRESENTATION, 'p:ext');
  node.setAttribute('uri', URI);
  const review = document.createElementNS(NS, 'tb:comments');
  review.textContent = JSON.stringify(comments);
  node.appendChild(review);
  list.appendChild(node);
}
