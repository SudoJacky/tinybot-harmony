import { CONTENT_TYPES, OFFICE_REL, PACKAGE_REL, children, elements, openPackage,
  part, related, relPath, root, saveXml, xml, xmlText, zip } from './package.mjs';
import { replaceUnique } from './replace-text.mjs';
import { layoutSlide } from './slide-layouts.mjs';
import { appendSlideElements, deckTheme, DRAWING, inspectSlideElements, PRESENTATION as NS, renderSlideElements, setDeckTheme,
  slideRelationships, updateSlideBackground, updateSlideElement } from './slide-elements.mjs';
import { writeSlideComments } from './slide-comments.mjs';
import { releaseSlideAssets } from './slide-assets.mjs';

const SLIDE_MIME = 'application/vnd.openxmlformats-officedocument.presentationml.slide+xml';
const EXTENDED = 'http://schemas.openxmlformats.org/officeDocument/2006/extended-properties';
const SECTION = 'http://schemas.microsoft.com/office/powerpoint/2010/main';

function slideText(value, maximum) {
  if (!xmlText(value).trim() || value.length > maximum || /[\r\n\t]/.test(value)) {
    throw new Error('Expected a single slide line of 1–' + maximum + ' characters.');
  }
  return value;
}

function addAssetTypes(entries, types) {
  const root = types.documentElement;
  for (const [extension, mime, directory] of [
    ['png', 'image/png', 'ppt/media/'], ['jpeg', 'image/jpeg', 'ppt/media/'],
    ['xlsx', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', 'ppt/embeddings/']
  ]) {
    if (!Object.keys(entries).some((path) => path.startsWith(directory) && path.endsWith('.' + extension)) ||
      children(root, CONTENT_TYPES, 'Default').some((node) => node.getAttribute('Extension') === extension)) continue;
    const item = types.createElementNS(CONTENT_TYPES, 'Default');
    item.setAttribute('Extension', extension);
    item.setAttribute('ContentType', mime);
    root.insertBefore(item, children(root, CONTENT_TYPES, 'Override')[0] || null);
  }
  const existing = new Set(children(root, CONTENT_TYPES, 'Override').map((node) => node.getAttribute('PartName')));
  for (const path of Object.keys(entries).filter((name) => /^ppt\/charts\/tinybot-[^/]+\.xml$/.test(name))) {
    if (existing.has('/' + path)) continue;
    const item = types.createElementNS(CONTENT_TYPES, 'Override');
    item.setAttribute('PartName', '/' + path);
    item.setAttribute('ContentType', 'application/vnd.openxmlformats-officedocument.drawingml.chart+xml');
    root.appendChild(item);
  }
}

export function pptx(input) {
  const rich = !Array.isArray(input);
  const slides = rich ? input?.slides : input;
  if (!Array.isArray(slides) || !slides.length || slides.length > 100) throw new Error('Expected 1–100 slides.');
  const { entries, main } = openPackage(Uint8Array.fromBase64(__SLIDE_TEMPLATE__), 'pptx');
  if (rich) {
    setDeckTheme(entries, input.theme);
    if (slides.some((slide) => slide?.layout) && !input.theme?.fontFace) {
      setDeckTheme(entries, { fontFace: 'Microsoft YaHei' });
    }
  }
  const presentation = xml(entries, main);
  const ids = children(root(presentation, NS, 'presentation'), NS, 'sldIdLst')[0];
  ids.removeChild(children(ids, NS, 'sldId')[0]);
  const relsPath = relPath(main);
  const links = xml(entries, relsPath);
  const relationships = root(links, PACKAGE_REL, 'Relationships');
  const templateLink = elements(links, PACKAGE_REL, 'Relationship').find((node) => node.getAttribute('Type') === OFFICE_REL + '/slide');
  relationships.removeChild(templateLink);
  const types = xml(entries, '[Content_Types].xml');
  const overrides = root(types, CONTENT_TYPES, 'Types');
  for (const item of children(overrides, CONTENT_TYPES, 'Override')) {
    const path = item.getAttribute('PartName');
    if (path === '/ppt/slides/slide1.xml' || path.startsWith('/ppt/notesSlides/')) overrides.removeChild(item);
  }
  for (const path of Object.keys(entries)) {
    if (path.startsWith('ppt/notesSlides/')) delete entries[path];
  }
  const slideTemplate = { 'slide.xml': entries['ppt/slides/slide1.xml'] };
  const slideRels = xml(entries, 'ppt/slides/_rels/slide1.xml.rels');
  const notes = elements(slideRels, PACKAGE_REL, 'Relationship').find((node) => node.getAttribute('Type') === OFFICE_REL + '/notesSlide');
  notes.parentNode.removeChild(notes);

  for (let index = 0; index < slides.length; index++) {
    const slide = xml(slideTemplate, 'slide.xml');
    const number = index + 1;
    const name = 'slides/slide' + number + '.xml';
    const path = 'ppt/' + name;
    const relations = slideRels.cloneNode(true);
    if (rich) renderSlideElements(slide, layoutSlide(slides[index]), entries, path, relations);
    else legacySlide(slide, slides[index]);
    elements(slide, NS, 'cSld')[0].setAttribute('name', 'Slide ' + number);
    saveXml(entries, path, slide);
    saveXml(entries, relPath(path), relations);

    const id = 'rIdSlide' + number;
    const node = presentation.createElementNS(NS, 'p:sldId');
    node.setAttribute('id', String(256 + index));
    node.setAttributeNS(OFFICE_REL, 'r:id', id);
    ids.appendChild(node);
    const link = links.createElementNS(PACKAGE_REL, 'Relationship');
    link.setAttribute('Id', id);
    link.setAttribute('Type', OFFICE_REL + '/slide');
    link.setAttribute('Target', name);
    relationships.appendChild(link);
    const override = types.createElementNS(CONTENT_TYPES, 'Override');
    override.setAttribute('PartName', '/ppt/' + name);
    override.setAttribute('ContentType', SLIDE_MIME);
    overrides.appendChild(override);
  }
  saveXml(entries, main, presentation);
  saveXml(entries, relsPath, links);
  addAssetTypes(entries, types);
  saveXml(entries, '[Content_Types].xml', types);
  entries['docProps/app.xml'] = part(`<Properties xmlns="${EXTENDED}"><Application>TinyBot</Application>` +
    '<PresentationFormat>On-screen Show (16:9)</PresentationFormat><Slides>' + slides.length + '</Slides><Notes>0</Notes></Properties>');
  return zip(entries);
}

function legacySlide(slide, { title, body = [] }) {
  const heading = slideText(title, 96);
  if (!Array.isArray(body) || body.length > 8) throw new Error('Each slide supports up to eight bullet points.');
  const [titleBox, bodyBox] = elements(slide, NS, 'txBody');
  elements(titleBox, DRAWING, 't')[0].textContent = heading;
  const paragraph = children(bodyBox, DRAWING, 'p')[0];
  for (const bullet of body) {
    const line = paragraph.cloneNode(true);
    elements(line, DRAWING, 't')[0].textContent = slideText(bullet, 180);
    bodyBox.appendChild(line);
  }
  bodyBox.removeChild(paragraph);
  if (!body.length) bodyBox.parentNode.parentNode.removeChild(bodyBox.parentNode);
}

export function inspectPptx(bytes, slide) {
  const { entries, main } = openPackage(bytes, 'pptx');
  const presentation = root(xml(entries, main), NS, 'presentation');
  const ids = children(children(presentation, NS, 'sldIdLst')[0], NS, 'sldId');
  if (!Number.isInteger(slide) || slide < 1 || slide > ids.length) throw new Error('Invalid PowerPoint slide number: ' + slide);
  const path = related(entries, main, 'slide', ids[slide - 1].getAttributeNS(OFFICE_REL, 'id'));
  const size = children(presentation, NS, 'sldSz')[0];
  return { slide, slideId: ids[slide - 1].getAttribute('id'), slideCount: ids.length, width: Number(size.getAttribute('cx')) / 914400,
    height: Number(size.getAttribute('cy')) / 914400, theme: Object.hasOwn(entries, 'ppt/theme/theme1.xml') ? deckTheme(entries) : undefined,
    elements: inspectSlideElements(xml(entries, path), entries, path) };
}

export function editPptx(bytes, edits, options = {}) {
  const { entries, main } = openPackage(bytes, 'pptx');
  editPptxEntries(entries, main, edits, options);
  return zip(entries);
}

export function editPptxEntries(entries, main, edits, options = {}) {
  if (!Array.isArray(edits) || (!edits.length && options.theme === undefined && options.comments === undefined)) {
    throw new Error('Expected a PowerPoint edit.');
  }
  if (options.theme !== undefined) setDeckTheme(entries, options.theme);
  const presentation = xml(entries, main);
  const list = children(root(presentation, NS, 'presentation'), NS, 'sldIdLst')[0];
  const ids = children(list, NS, 'sldId');
  const sectionLists = elements(presentation, SECTION, 'sldIdLst');
  const sectionIds = new Map(sectionLists.flatMap((section) =>
    children(section, SECTION, 'sldId').map((node) => [node.getAttribute('id'), node])));
  const types = xml(entries, '[Content_Types].xml');
  const links = xml(entries, relPath(main));
  let added = 0;
  let reordered = false;
  let nextSlideId = Math.max(255, ...ids.map((node) => Number(node.getAttribute('id')))) + 1;
  const slides = new Map();
  const insertedPaths = new Map();
  const detached = new Set();
  for (const { slide, slideId, find, replace, element, objectId, changes, background, insert, insertSlide, moveSlide } of edits) {
    const anchor = slideId === undefined ? (Number.isInteger(slide) ? ids[slide - 1] : undefined) :
      children(list, NS, 'sldId').find((node) => node.getAttribute('id') === slideId);
    if (!anchor) throw new Error('Invalid PowerPoint slide: ' + (slideId ?? slide));
    if ([find, element, objectId, background, insert, insertSlide, moveSlide].filter((value) => value !== undefined).length !== 1) {
      throw new Error('Choose one PowerPoint edit per operation.');
    }
    if (moveSlide !== undefined) {
      if (!Number.isSafeInteger(moveSlide) || moveSlide === 0) throw new Error('Slide movement must be a nonzero integer.');
      const order = children(list, NS, 'sldId');
      const neighbor = order[order.indexOf(anchor) + moveSlide];
      if (!neighbor) throw new Error('Slide movement is outside the presentation.');
      if (sectionLists.length) {
        const entry = sectionEntry(sectionIds, anchor);
        const target = sectionEntry(sectionIds, neighbor);
        target.parentNode.insertBefore(entry, moveSlide < 0 ? target : target.nextSibling);
      }
      list.insertBefore(anchor, moveSlide < 0 ? neighbor : neighbor.nextSibling);
      reordered = true;
      continue;
    }
    const path = insertedPaths.get(anchor) || related(entries, main, 'slide', anchor.getAttributeNS(OFFICE_REL, 'id'));
    if (insertSlide !== undefined) {
      const dir = path.slice(0, path.lastIndexOf('/') + 1);
      const id = nextSlideId++;
      let suffix = ids.length + added + 1;
      let dest, relation;
      do {
        dest = dir + 'slide' + suffix + '.xml';
        relation = 'rIdTinybotSlide' + suffix++;
      } while (Object.hasOwn(entries, dest) || elements(links, PACKAGE_REL, 'Relationship').some((r) => r.getAttribute('Id') === relation));
      const layout = related(entries, path, 'slideLayout');
      const relations = slideRelationships(entries, dest);
      appendXml(relations, PACKAGE_REL, 'Relationship', { Id: 'rIdLayout', Type: OFFICE_REL + '/slideLayout', Target: '/' + layout });
      const blank = insertSlide.blank === true;
      const doc = xml({ slide: part('<p:sld xmlns:p="' + NS + '" xmlns:a="' + DRAWING + '" xmlns:r="' + OFFICE_REL + '"' +
        (blank ? ' showMasterSp="0"' : '') + '>' +
        '<p:cSld><p:spTree><p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>' +
        '<p:grpSpPr/></p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>') }, 'slide');
      renderSlideElements(doc, blank ? { elements: [] } : layoutSlide(insertSlide), entries, dest, relations);
      saveXml(entries, dest, doc);
      saveXml(entries, relPath(dest), relations);
      const node = presentation.createElementNS(NS, 'p:sldId');
      node.setAttribute('id', String(id));
      node.setAttributeNS(OFFICE_REL, 'r:id', relation);
      list.insertBefore(node, (slideId === undefined ? ids[slide] : anchor.nextSibling) || null);
      if (sectionLists.length) {
        const order = children(list, NS, 'sldId');
        const index = order.indexOf(node);
        const target = sectionEntry(sectionIds, order[index === 0 ? 1 : index - 1]);
        const entry = presentation.createElementNS(SECTION, target.nodeName);
        entry.setAttribute('id', String(id));
        target.parentNode.insertBefore(entry, index === 0 ? target : target.nextSibling);
        sectionIds.set(String(id), entry);
      }
      insertedPaths.set(node, dest);
      appendXml(links, PACKAGE_REL, 'Relationship', { Id: relation, Type: OFFICE_REL + '/slide', Target: '/' + dest });
      appendXml(types, CONTENT_TYPES, 'Override', { PartName: '/' + dest, ContentType: SLIDE_MIME });
      added++;
      continue;
    }
    if (!slides.has(path)) slides.set(path, { document: xml(entries, path), links: undefined });
    const record = slides.get(path);
    if (insert !== undefined) {
      if (!Array.isArray(insert) || !insert.length) throw new Error('Expected elements to insert.');
      record.links ??= slideRelationships(entries, path);
      appendSlideElements(record.document, insert, entries, path, record.links);
    } else if (background !== undefined) {
      record.links ??= slideRelationships(entries, path);
      updateSlideBackground(record.document, entries, path, record.links, background);
    } else if (element !== undefined || objectId !== undefined) {
      const id = objectId ?? element;
      if (typeof id !== 'string' || !id || find !== undefined || replace !== undefined) throw new Error('Expected an element ID and changes.');
      record.links ??= slideRelationships(entries, path);
      const removed = updateSlideElement(record.document, entries, path, record.links, id, changes, objectId !== undefined);
      if (removed) for (const asset of removed) detached.add(asset);
    } else {
      const paragraphs = elements(root(record.document, NS, 'sld'), DRAWING, 'p');
      replaceUnique(paragraphs, DRAWING, ['p', 'br', 'fld'], find, replace);
    }
  }
  for (const [path, record] of slides) {
    saveXml(entries, path, record.document);
    if (record.links) saveXml(entries, relPath(path), record.links);
  }
  releaseSlideAssets(entries, types, detached);
  if (options.comments !== undefined) writeSlideComments(presentation, options.comments);
  if (added || reordered || options.comments !== undefined) saveXml(entries, main, presentation);
  if (added) {
    saveXml(entries, relPath(main), links);
    if (Object.hasOwn(entries, 'docProps/app.xml')) {
      const props = xml(entries, 'docProps/app.xml');
      const count = elements(props, EXTENDED, 'Slides')[0];
      if (count) { count.textContent = String(ids.length + added); saveXml(entries, 'docProps/app.xml', props); }
    }
  }
  addAssetTypes(entries, types);
  saveXml(entries, '[Content_Types].xml', types);
}

function sectionEntry(sectionIds, slide) {
  const id = slide.getAttribute('id');
  const entry = sectionIds.get(id);
  if (!entry) throw new Error('Missing PowerPoint section entry for slide ' + id + '.');
  return entry;
}

function appendXml(document, ns, name, attributes) {
  const element = document.createElementNS(ns, name);
  for (const [key, value] of Object.entries(attributes)) element.setAttribute(key, value);
  document.documentElement.appendChild(element);
}
