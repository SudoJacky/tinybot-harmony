import { children, elements, xml, relPath, targetPath, PACKAGE_REL, OFFICE_REL, CONTENT_TYPES } from './package.mjs';

function relationshipIds(root) {
  const ids = new Set();
  for (const node of [root, ...Array.from(root.getElementsByTagName('*'))]) {
    for (const attribute of Array.from(node.attributes)) {
      if (attribute.namespaceURI === OFFICE_REL) ids.add(attribute.value);
    }
  }
  return ids;
}

// Copies of a picture can share their media. Detach only links actually lost
// with the deleted object, never another shape's embed or hyperlink.
export function detachObject(item, path, links) {
  const ids = relationshipIds(item);
  const slide = item.ownerDocument.documentElement;
  item.parentNode.removeChild(item);
  if (!ids.size) return;
  const remaining = relationshipIds(slide);
  const detached = [];
  for (const link of children(links.documentElement, PACKAGE_REL, 'Relationship')) {
    const id = link.getAttribute('Id');
    if (!ids.has(id) || remaining.has(id)) continue;
    if (link.getAttribute('TargetMode') !== 'External') detached.push(targetPath(path, link));
    link.parentNode.removeChild(link);
  }
  return detached;
}

// Only visit media detached by this edit. Leave other parts of imported decks
// alone, including charts, images and workbooks shared with another slide.
export function releaseSlideAssets(entries, types, detached) {
  if (!detached.size) return;
  const owners = new Map(), outgoing = new Map();
  for (const file of Object.keys(entries)) {
    if (!file.endsWith('.rels')) continue;
    const source = file.replace(/(^|\/)_rels\//, '$1').slice(0, -5);
    const targets = new Set();
    for (const link of elements(xml(entries, file), PACKAGE_REL, 'Relationship')) {
      if (link.getAttribute('TargetMode') === 'External') continue;
      const target = targetPath(source, link);
      targets.add(target);
      if (!owners.has(target)) owners.set(target, new Set());
      owners.get(target).add(source);
    }
    outgoing.set(source, targets);
  }
  const pending = [...detached];
  const removed = new Set();
  while (pending.length) {
    const path = pending.pop();
    if (removed.has(path) || owners.get(path)?.size || !/^ppt\/(charts|media|embeddings)\//.test(path)) continue;
    removed.add(path);
    delete entries[path];
    delete entries[relPath(path)];
    for (const target of outgoing.get(path) || []) {
      owners.get(target).delete(path);
      pending.push(target);
    }
  }
  for (const type of children(types.documentElement, CONTENT_TYPES, 'Override')) {
    if (removed.has(type.getAttribute('PartName').slice(1))) type.parentNode.removeChild(type);
  }
}
