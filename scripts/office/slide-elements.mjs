import { children, elements, escapeXml, OFFICE_REL, PACKAGE_REL, part, relPath, saveXml, xml, xmlText } from './package.mjs';
import { addSlideChart, CHART, slideChart, updateSlideChart } from './slide-charts.mjs';
import { readSlideTable, sizeTable, TABLE_URI, tableXml, updateTable } from './slide-tables.mjs';
import { CENTER_GRADIENT, DEFAULT_SHADOW } from './slide-appearance.mjs';
import { detachObject } from './slide-assets.mjs';

export const PRESENTATION = 'http://schemas.openxmlformats.org/presentationml/2006/main';
export const DRAWING = 'http://schemas.openxmlformats.org/drawingml/2006/main';
export const SLIDE_WIDTH = 40 / 3;
export const SLIDE_HEIGHT = 7.5;
const EMU = 914400;
const THEME_SLOTS = { background: 'lt1', text: 'dk1', muted: 'dk2', accent: 'accent1', accent2: 'accent2' };
const THEME_COLORS = { background: 'FFFFFF', text: '173752', muted: '526579', accent: '207F78', accent2: 'DD7950' };
const SHAPES = new Set(['rect', 'roundRect', 'ellipse', 'triangle', 'diamond', 'hexagon', 'chevron', 'rightArrow', 'star5', 'line']);
const ALIGN = { left: 'l', center: 'ctr', right: 'r', justify: 'just' };
const STROKE_DASH = { solid: 'solid', dash: 'dash', dot: 'dot' };
const VERTICAL = { top: 't', middle: 'ctr', bottom: 'b' };

export function child(node, ns, name) {
  return node && children(node, ns, name)[0];
}

function finite(value, min, max, name) {
  if (!Number.isFinite(value) || value < min || value > max) throw new Error('Invalid slide ' + name + ': ' + value);
  return value;
}

function color(value) {
  if (typeof value !== 'string' || !/^#?[0-9a-f]{6}$/i.test(value)) throw new Error('Expected a six-digit slide color: ' + value);
  return value.replace(/^#/, '').toUpperCase();
}

function alphaXml(opacity) {
  return '<a:alpha val="' + Math.round(finite(opacity, 0, 100, 'opacity') * 1000) + '"/>';
}

function choice(value, choices, name) {
  if (!Object.hasOwn(choices, value)) throw new Error('Invalid slide ' + name + ': ' + value);
  return choices[value];
}

function paint(value, opacity = 100) {
  if (value === 'none') return '<a:noFill/>';
  const theme = Object.hasOwn(THEME_SLOTS, value);
  const tag = theme ? 'a:schemeClr' : 'a:srgbClr';
  const alpha = Math.round(finite(opacity, 0, 100, 'opacity') * 1000);
  const shade = '<' + tag + ' val="' + (theme ? THEME_SLOTS[value] : color(value)) + '">' +
    (alpha === 100000 ? '' : '<a:alpha val="' + alpha + '"/>') + '</' + tag + '>';
  return '<a:solidFill>' + shade + '</a:solidFill>';
}

function fragment(document, source) {
  const wrapper = '<root xmlns:p="' + PRESENTATION + '" xmlns:a="' + DRAWING + '" xmlns:r="' + OFFICE_REL + '">' + source + '</root>';
  const parsed = xml({ 'fragment.xml': part(wrapper) }, 'fragment.xml');
  return document.importNode(parsed.documentElement.firstChild, true);
}

function setChild(parent, ns, name, source, before) {
  const previous = child(parent, ns, name);
  const node = fragment(parent.ownerDocument, source);
  if (previous) parent.replaceChild(node, previous);
  else parent.insertBefore(node, before || null);
  return node;
}

function font(value) {
  if (typeof value !== 'string' || !value.trim() || value.length > 100) throw new Error('Invalid slide font.');
  return escapeXml(value);
}

export function setDeckTheme(entries, theme) {
  if (theme === undefined) return;
  if (!theme || typeof theme !== 'object' || Array.isArray(theme) ||
    Object.keys(theme).some((key) => !Object.hasOwn(THEME_SLOTS, key) && key !== 'name' && key !== 'fontFace')) {
    throw new Error('Expected theme name, fontFace and theme colors.');
  }
  const path = 'ppt/theme/theme1.xml';
  const document = xml(entries, path);
  const root = document.documentElement;
  const scheme = elements(root, DRAWING, 'clrScheme')[0];
  if (theme.name !== undefined) {
    font(theme.name);
    root.setAttribute('name', theme.name);
    scheme.setAttribute('name', theme.name);
  }
  for (const [key, slot] of Object.entries(THEME_SLOTS)) {
    if (theme[key] === undefined) continue;
    const target = child(scheme, DRAWING, slot);
    const previous = children(target, DRAWING)[0];
    target.replaceChild(fragment(document, '<a:srgbClr val="' + color(theme[key]) + '"/>'), previous);
  }
  if (theme.fontFace !== undefined) {
    font(theme.fontFace);
    const fonts = elements(root, DRAWING, 'fontScheme')[0];
    for (const group of ['majorFont', 'minorFont']) {
      const target = child(fonts, DRAWING, group);
      for (const slot of ['latin', 'ea', 'cs']) child(target, DRAWING, slot)?.setAttribute('typeface', theme.fontFace);
    }
  }
  saveXml(entries, path, document);
}

export function deckTheme(entries) {
  const root = xml(entries, 'ppt/theme/theme1.xml').documentElement;
  const scheme = elements(root, DRAWING, 'clrScheme')[0];
  const result = { name: root.getAttribute('name'), fontFace: elements(root, DRAWING, 'latin')[1]?.getAttribute('typeface') };
  for (const [key, slot] of Object.entries(THEME_SLOTS)) {
    const node = child(scheme, DRAWING, slot);
    const value = child(node, DRAWING, 'srgbClr')?.getAttribute('val') || child(node, DRAWING, 'sysClr')?.getAttribute('lastClr');
    result[key] = value || THEME_COLORS[key];
  }
  return result;
}

function coordinates(item) {
  return {
    x: Math.round(finite(item.x, -SLIDE_WIDTH, 2 * SLIDE_WIDTH, 'x') * EMU),
    y: Math.round(finite(item.y, -SLIDE_HEIGHT, 2 * SLIDE_HEIGHT, 'y') * EMU),
    w: Math.round(finite(item.w, 0.001, 2 * SLIDE_WIDTH, 'w') * EMU),
    h: Math.round(finite(item.h, 0.001, 2 * SLIDE_HEIGHT, 'h') * EMU),
    rotate: Math.round(finite(item.rotate ?? 0, -360, 360, 'rotate') * 60000)
  };
}

function transform(item, prefix = 'a') {
  const box = coordinates(item);
  if (prefix === 'p' && box.rotate !== 0) throw new Error('Chart rotation is unsupported.');
  return '<' + prefix + ':xfrm' + (prefix === 'a' ? ' rot="' + box.rotate + '"' : '') + '><a:off x="' + box.x + '" y="' + box.y +
    '"/><a:ext cx="' + box.w + '" cy="' + box.h + '"/></' + prefix + ':xfrm>';
}

function readBox(transform) {
  const offset = child(transform, DRAWING, 'off');
  const size = child(transform, DRAWING, 'ext');
  return offset && size ? { x: Number(offset.getAttribute('x')) / EMU, y: Number(offset.getAttribute('y')) / EMU,
    w: Number(size.getAttribute('cx')) / EMU, h: Number(size.getAttribute('cy')) / EMU,
    rotate: Number(transform.getAttribute('rot')) / 60000 } : {};
}

function updateBox(target, changes, graphic) {
  const offset = child(target, DRAWING, 'off');
  const extent = child(target, DRAWING, 'ext');
  if (!offset || !extent) throw new Error('Slide element has no editable position.');
  for (const [key, node, attr, min] of [['x', offset, 'x', -56], ['y', offset, 'y', -56],
    ['w', extent, 'cx', 0.001], ['h', extent, 'cy', 0.001]]) {
    if (Object.hasOwn(changes, key)) node.setAttribute(attr, String(Math.round(finite(changes[key], min, 112, key) * EMU)));
  }
  if (Object.hasOwn(changes, 'rotate')) {
    if (graphic) {
      if (changes.rotate === 0) return;
      throw new Error('Rotation is unsupported for this slide element.');
    }
    const angle = (finite(changes.rotate, -360, 360, 'rotate') + 360) % 360;
    target.setAttribute('rot', String(Math.round(angle * 60000)));
  }
}

function line(stroke, width) {
  return '<a:ln w="' + Math.round(finite(width ?? 1, 0, 30, 'strokeWidth') * 12700) + '">' + paint(stroke) + '</a:ln>';
}

function geometry(shape) {
  if (!SHAPES.has(shape)) throw new Error('Unsupported slide shape: ' + shape);
  return '<a:prstGeom prst="' + shape + '"><a:avLst/></a:prstGeom>';
}

function textBody(item) {
  if (typeof item.text !== 'string' || item.text.length > 5000) throw new Error('Expected slide text up to 5000 characters.');
  const align = choice(item.align ?? 'left', ALIGN, 'alignment');
  const vertical = choice(item.verticalAlign ?? 'top', VERTICAL, 'vertical alignment');
  const size = Math.round(finite(item.fontSize ?? 24, 4, 300, 'fontSize') * 100);
  if ((item.bold !== undefined && typeof item.bold !== 'boolean') || (item.italic !== undefined && typeof item.italic !== 'boolean')) {
    throw new Error('Slide text bold and italic must be booleans.');
  }
  const face = item.fontFace ? font(item.fontFace) : '+mn-lt';
  const rPr = '<a:rPr sz="' + size + '" b="' + Number(!!item.bold) + '" i="' + Number(!!item.italic) + '">' +
    paint(item.color ?? 'text') + '<a:latin typeface="' + face + '"/><a:ea typeface="' +
    (item.fontFace ? face : '+mn-ea') + '"/><a:cs typeface="' + (item.fontFace ? face : '+mn-cs') + '"/></a:rPr>';
  const paragraphs = item.text.split(/\r\n|[\r\n]/).map((lineText) =>
    '<a:p><a:pPr algn="' + align + '"/><a:r>' + rPr + '<a:t xml:space="preserve">' + escapeXml(lineText) + '</a:t></a:r></a:p>');
  return '<p:txBody><a:bodyPr lIns="0" rIns="0" tIns="0" bIns="0" anchor="' + vertical + '"/><a:lstStyle/>' +
    paragraphs.join('') + '</p:txBody>';
}

function imageFormat(data) {
  if (!(data instanceof Uint8Array) || data.length < 12 || data.length > 12 * 1024 * 1024) {
    throw new Error('Expected PNG or JPEG image bytes up to 12 MiB.');
  }
  if ([137, 80, 78, 71, 13, 10, 26, 10].every((byte, index) => data[index] === byte)) return 'png';
  if (data[0] === 255 && data[1] === 216 && data[2] === 255 && data[data.length - 2] === 255 && data[data.length - 1] === 217) return 'jpeg';
  throw new Error('Only PNG and JPEG slide images are supported.');
}

function addImage(entries, path, links, data, elementId) {
  const extension = imageFormat(data);
  if (!/^\d+$/.test(String(elementId))) throw new Error('Invalid image element ID.');
  const owner = path.slice(0, path.indexOf('/slides/'));
  if (!owner) throw new Error('Invalid slide path.');
  const stem = path.slice(path.lastIndexOf('/') + 1, -4);
  const root = links.documentElement;
  let suffix = 1;
  const used = new Set(children(root, PACKAGE_REL, 'Relationship').map((link) => link.getAttribute('Id')));
  while (used.has('rIdTinybotImage' + suffix) || Object.hasOwn(entries, owner + '/media/' + stem + '-' + elementId + '-' + suffix + '.' + extension)) suffix++;
  const id = 'rIdTinybotImage' + suffix;
  const name = stem + '-' + elementId + '-' + suffix + '.' + extension;
  entries[owner + '/media/' + name] = data.slice();
  const link = links.createElementNS(PACKAGE_REL, 'Relationship');
  link.setAttribute('Id', id);
  link.setAttribute('Type', OFFICE_REL + '/image');
  link.setAttribute('Target', '../media/' + name);
  root.appendChild(link);
  return id;
}

export function renderSlideElements(document, slide, entries, path, links) {
  if (!slide || !Array.isArray(slide.elements) || slide.elements.length > 150) throw new Error('Expected up to 150 elements per slide.');
  const contents = elements(document, PRESENTATION, 'cSld')[0];
  const tree = child(contents, PRESENTATION, 'spTree');
  for (const item of children(tree, PRESENTATION, 'sp')) tree.removeChild(item);
  updateSlideBackground(document, entries, path, links, slide.background ?? 'background');
  appendSlideElements(document, slide.elements, entries, path, links);
}

export function updateSlideBackground(document, entries, path, links, background) {
  const contents = elements(document, PRESENTATION, 'cSld')[0];
  if (background === null) {
    const current = child(contents, PRESENTATION, 'bg');
    if (current) contents.removeChild(current);
    return;
  }
  let fill;
  if (typeof background === 'string') fill = paint(background);
  else if (background?.type === 'gradient') {
    const { start, end, angle, focus = CENTER_GRADIENT, gradientKind = 'linear',
      stops = [{ color: start, offset: 0 }, { color: end, offset: 100 }] } = background;
    if (!Array.isArray(stops) || stops.length < 2) throw new Error('Expected at least two gradient stops.');
    let geometry;
    if (gradientKind === 'linear') {
      const direction = Math.round((finite(angle, -360, 360, 'gradient angle') + 360) % 360 * 60000);
      geometry = '<a:lin ang="' + direction + '" scaled="0"/>';
    } else if (gradientKind === 'radial') {
      const insets = ['l', 't', 'r', 'b'].map((key) =>
        ' ' + key + '="' + Math.round(finite(focus[key], -100, 100, 'gradient inset') * 1000) + '"').join('');
      geometry = '<a:path path="circle"><a:fillToRect' + insets + '/></a:path>';
    } else throw new Error('Invalid slide gradient type: ' + gradientKind);
    fill = '<a:gradFill><a:gsLst>' + stops.map((stop) =>
      '<a:gs pos="' + Math.round(finite(stop.offset, 0, 100, 'gradient stop') * 1000) + '"><a:srgbClr val="' +
        color(stop.color) + '">' + (stop.opacity === undefined || stop.opacity === 100 ? '' : alphaXml(stop.opacity)) +
        '</a:srgbClr></a:gs>').join('') + '</a:gsLst>' + geometry + '</a:gradFill>';
  } else if (background?.type === 'image') {
    const relation = addImage(entries, path, links, background.data, 0);
    fill = '<a:blipFill><a:blip r:embed="' + relation + '"/>' + cropXml(background.crop) +
      '<a:stretch><a:fillRect/></a:stretch></a:blipFill>';
  } else throw new Error('Invalid slide background.');
  setChild(contents, PRESENTATION, 'bg', '<p:bg><p:bgPr>' + fill + '<a:effectLst/></p:bgPr></p:bg>', child(contents, PRESENTATION, 'spTree'));
}

function rectangleAttributes(rectangle, source = false) {
  return ['l', 't', 'r', 'b'].map((key) => ' ' + key + '="' + Math.round(finite(rectangle[key] ?? 0, source ? -2147483 : 0, 99, 'image inset') * 1000) + '"').join('');
}

function cropXml(crop) {
  if (crop === undefined) return '';
  if ((crop.l ?? 0) + (crop.r ?? 0) >= 100 || (crop.t ?? 0) + (crop.b ?? 0) >= 100) throw new Error('Image crop hides the entire picture.');
  return '<a:srcRect' + rectangleAttributes(crop, true) + '/>';
}

const ID_STATE = 'urn:tinybot:slide-object-ids:1';

function allocateId(document, identities) {
  const retired = Number(elements(document, ID_STATE, 'retired')[0]?.getAttribute('max') ?? 0);
  const id = Math.max(1, retired, ...identities.map(node => Number(node.getAttribute('id')))) + 1;
  if (!Number.isSafeInteger(id) || id > 0xffffffff) throw new Error('No available slide object ID.');
  return id;
}

// A comment can outlive an object, including after saving and reopening. Keep
// one high-water mark per slide so a new object cannot inherit its identity.
function retireId(document, id) {
  let state = elements(document, ID_STATE, 'retired')[0];
  if (!state) {
    const root = document.documentElement;
    let list = child(root, PRESENTATION, 'extLst');
    if (!list) {
      list = document.createElementNS(PRESENTATION, 'p:extLst');
      root.appendChild(list);
    }
    const ext = document.createElementNS(PRESENTATION, 'p:ext');
    ext.setAttribute('uri', ID_STATE);
    state = document.createElementNS(ID_STATE, 'tb:retired');
    ext.appendChild(state);
    list.appendChild(ext);
  }
  state.setAttribute('max', String(Math.max(Number(state.getAttribute('max')), Number(id))));
}

export function appendSlideElements(document, items, entries, path, links) {
  if (!Array.isArray(items) || items.length > 150) throw new Error('Expected up to 150 elements to insert.');
  const tree = elements(document, PRESENTATION, 'spTree')[0];
  const identities = elements(tree, PRESENTATION, 'cNvPr');
  const ids = new Set(identities.map((node) => node.getAttribute('name')));
  let nextId = allocateId(document, identities);
  if (nextId + items.length - 1 > 0xffffffff) throw new Error('No available slide object ID.');
  const append = (source) => tree.insertBefore(fragment(document, source), child(tree, PRESENTATION, 'extLst') || null);
  items.forEach((item) => {
    if (!item || typeof item.id !== 'string' || !/^[a-zA-Z][a-zA-Z0-9_-]{0,63}$/.test(item.id) || ids.has(item.id)) {
      throw new Error('Each slide element needs a unique ID.');
    }
    ids.add(item.id);
    const id = nextId++;
    const description = item.alt === undefined ? '' : ' descr="' + escapeXml(item.alt) + '"';
    const identity = '<p:cNvPr id="' + id + '" name="' + item.id + '"' + description + '/>';
    if (item.type === 'chart' || item.type === 'table') {
      const box = transform(item, 'p');
      const table = item.type === 'table';
      const content = table ? tableXml(item.rows, item.w * EMU, item.h * EMU) :
        '<c:chart xmlns:c="' + CHART + '" r:id="' + addSlideChart(entries, path, links, id, item) + '"/>';
      append('<p:graphicFrame><p:nvGraphicFramePr>' + identity +
        '<p:cNvGraphicFramePr/><p:nvPr/></p:nvGraphicFramePr>' + box + '<a:graphic><a:graphicData uri="' +
        (table ? TABLE_URI : CHART) + '">' + content + '</a:graphicData></a:graphic></p:graphicFrame>');
      return;
    }
    const box = transform(item);
    if (item.type === 'image') {
      const relation = addImage(entries, path, links, item.data, id);
      append('<p:pic><p:nvPicPr>' + identity + '<p:cNvPicPr/><p:nvPr/></p:nvPicPr>' +
        '<p:blipFill><a:blip r:embed="' + relation + '"/><a:stretch><a:fillRect/></a:stretch></p:blipFill>' +
        '<p:spPr>' + box + geometry('rect') + '</p:spPr></p:pic>');
      return;
    }
    if (item.type !== 'text' && item.type !== 'shape') throw new Error('Unsupported slide element type: ' + item.type);
    const shape = item.type === 'text' ? 'rect' : item.shape;
    const properties = box + geometry(shape) + paint(item.fill ?? 'none') +
      line(item.stroke ?? (shape === 'line' ? 'accent' : 'none'), item.strokeWidth);
    append('<p:sp><p:nvSpPr>' + identity + '<p:cNvSpPr' +
      (item.type === 'text' ? ' txBox="1"' : '') + '/><p:nvPr/></p:nvSpPr><p:spPr>' + properties + '</p:spPr>' +
      (item.type === 'text' ? textBody(item) : '') + '</p:sp>');
  });
}

export function slideElements(document) {
  const tree = elements(document, PRESENTATION, 'spTree')[0];
  return children(tree, PRESENTATION).filter((item) => ['sp', 'pic', 'graphicFrame'].includes(item.localName));
}

export function slideStack(tree) {
  return Array.from(tree.childNodes).filter((node) => node.nodeType === 1 &&
    !(node.namespaceURI === PRESENTATION && ['nvGrpSpPr', 'grpSpPr', 'extLst'].includes(node.localName)));
}

function reorderLayer(item, direction) {
  const tree = item.parentNode;
  const layers = slideStack(tree);
  const from = layers.indexOf(item);
  const destinations = { front: layers.length - 1, forward: from + 1, backward: from - 1, back: 0 };
  const to = choice(direction, destinations, 'layer direction');
  if (to === from) return;
  const neighbor = layers[to];
  if (!neighbor) throw new Error('Layer movement is outside the slide.');
  tree.insertBefore(item, to < from ? neighbor : neighbor.nextSibling);
}

function identity(element) {
  return elements(element, PRESENTATION, 'cNvPr')[0];
}

function duplicateObject(item, entries, path, links, spec) {
  const tree = item.parentNode;
  const identities = elements(tree, PRESENTATION, 'cNvPr');
  if (!spec || typeof spec.id !== 'string' || !/^[a-zA-Z][a-zA-Z0-9_-]{0,63}$/.test(spec.id) ||
      identities.some(node => node.getAttribute('name') === spec.id)) throw new Error('Each slide element needs a unique ID.');
  const unsupported = () => Object.assign(new Error('Unsupported slide object copy.'), { code: 'unsupportedCopy' });
  if (elements(item, PRESENTATION, 'ph').length || elements(item, DRAWING, 'fld').length ||
      elements(item, PRESENTATION, 'oleObj').length) throw unsupported();
  const id = allocateId(item.ownerDocument, identities);
  const copy = item.cloneNode(true);
  const descriptor = identity(copy);
  descriptor.setAttribute('id', String(id));
  descriptor.setAttribute('name', spec.id);
  for (const token of elements(descriptor, '*', 'creationId')) token.parentNode.removeChild(token);
  const graphic = item.localName === 'graphicFrame';
  const box = graphic ? child(copy, PRESENTATION, 'xfrm') : child(child(copy, PRESENTATION, 'spPr'), DRAWING, 'xfrm');
  updateBox(box, { x: spec.x, y: spec.y }, graphic);
  if (graphic && !elements(copy, DRAWING, 'tbl').length) {
    const chart = slideChart(entries, path, item, links);
    if (!chart?.chartPath.startsWith('ppt/charts/tinybot-')) throw unsupported();
    const relation = addSlideChart(entries, path, links, id, chart);
    elements(copy, CHART, 'chart')[0].setAttributeNS(OFFICE_REL, 'r:id', relation);
  }
  tree.insertBefore(copy, child(tree, PRESENTATION, 'extLst') || null);
}

function readPaint(parent) {
  if (child(parent, DRAWING, 'noFill')) return 'none';
  const solid = child(parent, DRAWING, 'solidFill');
  const scheme = child(solid, DRAWING, 'schemeClr')?.getAttribute('val');
  return child(solid, DRAWING, 'srgbClr')?.getAttribute('val') ||
    Object.keys(THEME_SLOTS).find((name) => THEME_SLOTS[name] === scheme);
}

export function inspectSlideElements(document, entries, path) {
  return slideElements(document).flatMap((element) => {
    const descriptor = identity(element);
    const id = descriptor?.getAttribute('name');
    const objectId = descriptor?.getAttribute('id');
    if (element.localName === 'graphicFrame') {
      const rows = readSlideTable(element);
      if (rows) return [{ id, objectId, type: 'table', ...readBox(child(element, PRESENTATION, 'xfrm')), rows }];
      const chart = slideChart(entries, path, element);
      if (!chart) return [];
      const { chartPath: _path, ...data } = chart;
      return [{ id, objectId, type: 'chart', ...readBox(child(element, PRESENTATION, 'xfrm')), ...data }];
    }
    const properties = child(element, PRESENTATION, 'spPr');
    const shape = child(properties, DRAWING, 'prstGeom')?.getAttribute('prst');
    const transform = child(properties, DRAWING, 'xfrm');
    const text = child(element, PRESENTATION, 'txBody');
    const run = text && elements(text, DRAWING, 'rPr')[0];
    const stroke = child(properties, DRAWING, 'ln');
    return [{ id, objectId, alt: descriptor?.getAttribute('descr') || undefined,
      type: element.localName === 'pic' ? 'image' : text ? 'text' : 'shape', ...readBox(transform), shape,
      fill: readPaint(properties), stroke: readPaint(stroke),
      strokeWidth: stroke?.hasAttribute('w') ? Number(stroke.getAttribute('w')) / 12700 : undefined,
      strokeDash: child(stroke, DRAWING, 'prstDash')?.getAttribute('val'),
      fontSize: run?.hasAttribute('sz') ? Number(run.getAttribute('sz')) / 100 : undefined, color: readPaint(run),
      text: text ? children(text, DRAWING, 'p').map((p) => elements(p, DRAWING, 't').map((node) => node.textContent).join('')).join('\n') : undefined }];
  });
}

function replacePaint(parent, value, opacity) {
  const previous = children(parent, DRAWING).find((node) => ['noFill', 'solidFill', 'gradFill', 'blipFill', 'pattFill', 'grpFill'].includes(node.localName));
  const node = fragment(parent.ownerDocument, paint(value, opacity));
  if (previous) parent.replaceChild(node, previous);
  else {
    const afterFill = parent.localName === 'rPr' ? children(parent, DRAWING).find((item) => item.localName !== 'ln') :
      parent.localName === 'ln' ? children(parent, DRAWING)[0] :
        children(parent, DRAWING).find((item) => ['ln', 'effectLst', 'effectDag', 'scene3d', 'sp3d', 'extLst'].includes(item.localName));
    parent.insertBefore(node, afterFill || null);
  }
}

function updateShadow(properties, settings) {
  const fields = { blur: ['blurRad', 12700, 200], distance: ['dist', 12700, 200], direction: ['dir', 60000, 360] };
  if (typeof settings !== 'boolean' && (!settings || typeof settings !== 'object' || Array.isArray(settings) ||
      Object.keys(settings).some((key) => !Object.hasOwn(DEFAULT_SHADOW, key)))) throw new Error('Invalid slide shadow settings.');
  let effects = child(properties, DRAWING, 'effectLst');
  let shadow = child(effects, DRAWING, 'outerShdw');
  if (settings === false) {
    if (shadow) effects.removeChild(shadow);
    return;
  }
  if (!effects) {
    if (child(properties, DRAWING, 'effectDag')) throw new Error('This shape uses a custom effect stack.');
    effects = setChild(properties, DRAWING, 'effectLst', '<a:effectLst/>',
      children(properties, DRAWING).find((node) => ['scene3d', 'sp3d', 'extLst'].includes(node.localName)));
  }
  let changes = settings === true ? {} : settings;
  if (!shadow) {
    shadow = setChild(effects, DRAWING, 'outerShdw', '<a:outerShdw algn="ctr" rotWithShape="0"/>',
      children(effects, DRAWING).find((node) => ['prstShdw', 'reflection', 'softEdge'].includes(node.localName)));
    changes = { ...DEFAULT_SHADOW, ...changes };
  }
  for (const [key, [attribute, factor, max]] of Object.entries(fields)) {
    if (!Object.hasOwn(changes, key)) continue;
    const value = finite(changes[key], 0, max, 'shadow ' + key);
    shadow.setAttribute(attribute, String(Math.round((key === 'direction' ? value % 360 : value) * factor)));
  }
  let shade = children(shadow, DRAWING)[0];
  if (Object.hasOwn(changes, 'color')) {
    const alpha = child(shade, DRAWING, 'alpha');
    const next = fragment(shadow.ownerDocument, '<a:srgbClr val="' + color(changes.color) + '"/>');
    if (alpha) next.appendChild(alpha.cloneNode(true));
    if (shade) shadow.replaceChild(next, shade);
    else shadow.appendChild(next);
    shade = next;
  }
  if (Object.hasOwn(changes, 'opacity')) setChild(shade, DRAWING, 'alpha', alphaXml(changes.opacity));
}

export function updateSlideElement(document, entries, path, links, name, changes, useObjectId = false) {
  const matches = slideElements(document).filter((element) => identity(element)?.getAttribute(useObjectId ? 'id' : 'name') === name);
  if (matches.length !== 1) throw new Error('Expected one slide element with ID: ' + name);
  const item = matches[0];
  const properties = child(item, PRESENTATION, 'spPr');
  const text = child(item, PRESENTATION, 'txBody');
  const image = item.localName === 'pic';
  if (!changes || typeof changes !== 'object' || Array.isArray(changes) || !Object.keys(changes).length) throw new Error('Expected element changes.');
  if (Object.hasOwn(changes, 'duplicate') || Object.hasOwn(changes, 'remove')) {
    if (Object.keys(changes).length !== 1) throw new Error('Copy and remove require their own edit.');
    if (Object.hasOwn(changes, 'duplicate')) return duplicateObject(item, entries, path, links, changes.duplicate);
    if (changes.remove !== true) throw new Error('Expected remove:true.');
    const id = identity(item).getAttribute('id');
    if (Array.from(document.getElementsByTagName('*')).some(node => node.getAttribute('spid') === id ||
      (['stCxn', 'endCxn'].includes(node.localName) && node.getAttribute('id') === id))) {
      throw Object.assign(new Error('Slide object is linked to a connector or animation.'), { code: 'protectedObject' });
    }
    retireId(document, id);
    return detachObject(item, path, links);
  }
  if (Object.hasOwn(changes, 'layer')) {
    if (Object.keys(changes).length !== 1) throw new Error('Layer movement requires its own edit.');
    reorderLayer(item, changes.layer);
    return;
  }
  const geometryKeys = ['x', 'y', 'w', 'h', 'rotate'];
  if (item.localName === 'graphicFrame') {
    const table = elements(item, DRAWING, 'tbl')[0];
    const fields = table ? ['rows'] : ['chart', 'categories', 'series', 'title', 'legend', 'colors'];
    if (Object.keys(changes).some((key) => !geometryKeys.includes(key) && !fields.includes(key))) throw new Error('Invalid graphic change for ' + name);
    // A previous operation in this batch may have added a chart to the unsaved relationships document.
    const chart = !table && slideChart(entries, path, item, links);
    if (!table && !chart) throw new Error('Unsupported chart element: ' + name);
    if (geometryKeys.some((key) => Object.hasOwn(changes, key))) {
      updateBox(child(item, PRESENTATION, 'xfrm'), changes, true);
      if (table && ('w' in changes || 'h' in changes)) {
        sizeTable(table, changes.w && changes.w * EMU, changes.h && changes.h * EMU);
      }
    }
    if (table && Object.hasOwn(changes, 'rows')) {
      const box = readBox(child(item, PRESENTATION, 'xfrm'));
      updateTable(table, changes.rows, box.w * EMU, box.h * EMU, (body, value) => {
        const current = children(body, DRAWING, 'p').map(paragraphText).join('\n');
        const patch = slideTextPatch(current, value);
        if (patch) replaceSlideText(body, patch);
      });
    } else if (chart && fields.some((key) => Object.hasOwn(changes, key))) updateSlideChart(entries, chart, changes);
    return;
  }
  const runKeys = ['fontSize', 'fontFace', 'color', 'bold', 'italic', 'underline', 'strike', 'link'];
  const textKeys = ['text', 'textPatches', 'textRange', 'align', 'verticalAlign', ...runKeys];
  const shapeKeys = ['fill', 'fillOpacity', 'stroke', 'strokeWidth', 'strokeDash', 'shape', 'shadow'];
  const appearance = image ? ['data', 'crop', 'inset'] : text ? [...shapeKeys, ...textKeys] : shapeKeys;
  if (Object.keys(changes).some((key) => !geometryKeys.includes(key) && !appearance.includes(key))) throw new Error('Invalid change for ' + name);
  if (geometryKeys.some((key) => Object.hasOwn(changes, key))) {
    updateBox(child(properties, DRAWING, 'xfrm'), changes, false);
  }
  if (Object.hasOwn(changes, 'shape')) {
    const custom = child(properties, DRAWING, 'custGeom');
    const before = children(properties, DRAWING).find((node) => node.localName !== 'xfrm');
    setChild(properties, DRAWING, 'prstGeom', geometry(changes.shape), before);
    if (custom) properties.removeChild(custom);
  }
  if (Object.hasOwn(changes, 'fill')) replacePaint(properties, changes.fill, changes.fillOpacity);
  else if (Object.hasOwn(changes, 'fillOpacity')) {
    const solid = child(properties, DRAWING, 'solidFill');
    const shade = solid && children(solid, DRAWING)[0];
    if (!shade) throw new Error('Opacity requires a solid shape fill.');
    const alpha = Math.round(finite(changes.fillOpacity, 0, 100, 'opacity') * 1000);
    setChild(shade, DRAWING, 'alpha', '<a:alpha val="' + alpha + '"/>');
  }
  if (Object.hasOwn(changes, 'shadow')) updateShadow(properties, changes.shadow);
  if (['stroke', 'strokeWidth', 'strokeDash'].some((key) => Object.hasOwn(changes, key))) {
    const stroke = child(properties, DRAWING, 'ln') || setChild(properties, DRAWING, 'ln', line('none'),
      children(properties, DRAWING).find((node) => ['effectLst', 'effectDag', 'scene3d', 'sp3d', 'extLst'].includes(node.localName)));
    if (Object.hasOwn(changes, 'stroke')) replacePaint(stroke, changes.stroke);
    if (Object.hasOwn(changes, 'strokeWidth')) stroke.setAttribute('w', String(Math.round(finite(changes.strokeWidth, 0, 30, 'strokeWidth') * 12700)));
    if (Object.hasOwn(changes, 'strokeDash')) {
      const custom = child(stroke, DRAWING, 'custDash');
      setChild(stroke, DRAWING, 'prstDash', '<a:prstDash val="' + choice(changes.strokeDash, STROKE_DASH, 'border style') + '"/>',
        children(stroke, DRAWING).find((node) => ['custDash', 'round', 'bevel', 'miter', 'headEnd', 'tailEnd', 'extLst'].includes(node.localName)));
      if (custom) stroke.removeChild(custom);
    }
  }
  if (Object.hasOwn(changes, 'data')) {
    const relation = addImage(entries, path, links, changes.data, identity(item).getAttribute('id'));
    const blip = child(child(item, PRESENTATION, 'blipFill'), DRAWING, 'blip');
    blip.setAttributeNS(OFFICE_REL, 'r:embed', relation);
    blip.removeAttributeNS(OFFICE_REL, 'link');
  }
  if (Object.hasOwn(changes, 'crop') || Object.hasOwn(changes, 'inset')) {
    const fill = child(item, PRESENTATION, 'blipFill');
    const source = child(fill, DRAWING, 'srcRect');
    const tile = child(fill, DRAWING, 'tile');
    if (tile) fill.removeChild(tile);
    if (source) fill.removeChild(source);
    const stretch = setChild(fill, DRAWING, 'stretch', '<a:stretch><a:fillRect' + rectangleAttributes(changes.inset || {}) + '/></a:stretch>');
    const cropped = cropXml(changes.crop);
    if (cropped) setChild(fill, DRAWING, 'srcRect', cropped, stretch);
  }
  if (!text || !textKeys.some((key) => Object.hasOwn(changes, key))) return;
  if (Object.hasOwn(changes, 'text')) {
    if (typeof changes.text !== 'string') throw new Error('Expected slide text.');
    const before = children(text, DRAWING, 'p').map(paragraphText).join('\n');
    const patch = slideTextPatch(before, changes.text.replace(/\r\n?/g, '\n'));
    if (patch) replaceSlideText(text, patch);
  }
  if (Object.hasOwn(changes, 'textPatches')) {
    if (!Array.isArray(changes.textPatches)) throw new Error('Expected slide text replacements.');
    for (const patch of changes.textPatches) replaceSlideText(text, patch);
  }
  if (Object.hasOwn(changes, 'verticalAlign')) child(text, DRAWING, 'bodyPr').setAttribute('anchor', choice(changes.verticalAlign, VERTICAL, 'vertical alignment'));
  const allParagraphs = children(text, DRAWING, 'p');
  const range = changes.textRange;
  const formatRuns = runKeys.some((key) => Object.hasOwn(changes, key));
  const selectedRuns = range !== undefined && formatRuns ? splitTextRange(allParagraphs, range) : undefined;
  const aligned = Object.hasOwn(changes, 'align') ? paragraphsInRange(allParagraphs, range) : [];
  const linkId = Object.hasOwn(changes, 'link') && changes.link !== null ? addTextLink(links, changes.link) : undefined;
  for (const paragraph of aligned) {
    const format = child(paragraph, DRAWING, 'pPr') || setChild(paragraph, DRAWING, 'pPr', '<a:pPr/>', paragraph.firstChild);
    format.setAttribute('algn', choice(changes.align, ALIGN, 'alignment'));
  }
  if (!formatRuns) return;
  function applyFormat(format, isDefault = false) {
    if (Object.hasOwn(changes, 'fontSize')) format.setAttribute('sz', String(Math.round(finite(changes.fontSize, 4, 300, 'fontSize') * 100)));
    if (Object.hasOwn(changes, 'color')) replacePaint(format, changes.color);
    if (Object.hasOwn(changes, 'fontFace')) {
      const face = font(changes.fontFace);
      const order = ['latin', 'ea', 'cs', 'sym', 'hlinkClick', 'hlinkMouseOver', 'rtl', 'extLst'];
      for (const [index, slot] of order.slice(0, 3).entries()) setChild(format, DRAWING, slot, '<a:' + slot + ' typeface="' + face + '"/>',
        children(format, DRAWING).find((node) => order.indexOf(node.localName) > index));
    }
    for (const [key, attr] of [['bold', 'b'], ['italic', 'i']]) {
      if (!Object.hasOwn(changes, key)) continue;
      if (typeof changes[key] !== 'boolean') throw new Error('Slide text ' + key + ' must be boolean.');
      format.setAttribute(attr, String(Number(changes[key])));
    }
    for (const [key, attr, enabled, disabled] of [['underline', 'u', 'sng', 'none'], ['strike', 'strike', 'sngStrike', 'noStrike']]) {
      if (!Object.hasOwn(changes, key)) continue;
      if (typeof changes[key] !== 'boolean') throw new Error('Slide text ' + key + ' must be boolean.');
      format.setAttribute(attr, changes[key] ? enabled : disabled);
    }
    if (!isDefault && Object.hasOwn(changes, 'link')) {
      if (linkId) setChild(format, DRAWING, 'hlinkClick', '<a:hlinkClick r:id="' + escapeXml(linkId) + '"/>',
        children(format, DRAWING).find((node) => ['hlinkMouseOver', 'rtl', 'extLst'].includes(node.localName)));
      else {
        const link = child(format, DRAWING, 'hlinkClick');
        if (link) format.removeChild(link);
      }
    }
  }
  for (const paragraph of allParagraphs) {
    if (!selectedRuns && runKeys.some((key) => key !== 'link' && Object.hasOwn(changes, key))) {
      const props = child(paragraph, DRAWING, 'pPr') || setChild(paragraph, DRAWING, 'pPr', '<a:pPr/>', paragraph.firstChild);
      applyFormat(child(props, DRAWING, 'defRPr') || setChild(props, DRAWING, 'defRPr', '<a:defRPr/>', child(props, DRAWING, 'extLst')), true);
      applyFormat(child(paragraph, DRAWING, 'endParaRPr') || setChild(paragraph, DRAWING, 'endParaRPr', '<a:endParaRPr/>'), true);
    }
    for (const run of paragraphRuns(paragraph)) {
      if (selectedRuns && !selectedRuns.has(run)) continue;
      applyFormat(child(run, DRAWING, 'rPr') || setChild(run, DRAWING, 'rPr', '<a:rPr/>', run.firstChild));
    }
  }
}

function paragraphsInRange(paragraphs, range) {
  if (range === undefined) return paragraphs;
  const length = paragraphs.map(paragraphText).join('\n').length;
  if (!range || !Number.isInteger(range.start) || !Number.isInteger(range.end) || range.start < 0 || range.end < range.start || range.end > length) {
    throw new Error('Invalid slide paragraph selection.');
  }
  let offset = 0;
  return paragraphs.filter((paragraph) => {
    const start = offset;
    const end = start + paragraphText(paragraph).length;
    offset = end + 1;
    return range.start === range.end ? start <= range.start && range.start <= end : start < range.end && range.start <= end;
  });
}

function addTextLink(links, target) {
  if (typeof target !== 'string' || target.length > 2048 || /[\s\\<>"\u0000-\u001f\u007f]/u.test(target) ||
      !/^(?:https?:\/\/[^/?#]+|mailto:[^?]+@[^?]+)/i.test(target)) throw new Error('Enter a valid HTTP, HTTPS, or email link.');
  const type = OFFICE_REL + '/hyperlink';
  const root = links.documentElement;
  const relations = children(root, PACKAGE_REL, 'Relationship');
  const existing = relations.find((link) => link.getAttribute('Type') === type &&
    link.getAttribute('TargetMode') === 'External' && link.getAttribute('Target') === target);
  if (existing) return existing.getAttribute('Id');
  const used = new Set(relations.map((link) => link.getAttribute('Id')));
  let suffix = 1;
  while (used.has('rIdTinybotLink' + suffix)) suffix++;
  const id = 'rIdTinybotLink' + suffix;
  const link = links.createElementNS(PACKAGE_REL, 'Relationship');
  link.setAttribute('Id', id);
  link.setAttribute('Type', type);
  link.setAttribute('Target', target);
  link.setAttribute('TargetMode', 'External');
  root.appendChild(link);
  return id;
}

function splitTextRange(paragraphs, range) {
  if (!range || !Number.isInteger(range.start) || !Number.isInteger(range.end) || range.start < 0 || range.end <= range.start) {
    throw new Error('Invalid slide text selection.');
  }
  let offset = 0;
  const selected = new Set();
  for (const paragraph of paragraphs) {
    for (const run of children(paragraph, DRAWING)) {
      if (run.localName === 'br') { offset++; continue; }
      const text = child(run, DRAWING, 't');
      if (!text) continue;
      const original = text.textContent;
      const start = Math.max(0, range.start - offset), end = Math.min(original.length, range.end - offset);
      offset += original.length;
      if (run.localName !== 'r' || end <= start) continue;
      if (start === 0 && end === original.length) { selected.add(run); continue; }
      for (const [piece, used] of [[original.slice(0, start), false], [original.slice(start, end), true], [original.slice(end), false]]) {
        if (!piece) continue;
        xmlText(piece);
        const clone = run.cloneNode(true);
        child(clone, DRAWING, 't').textContent = piece;
        paragraph.insertBefore(clone, run);
        if (used) selected.add(clone);
      }
      paragraph.removeChild(run);
    }
    offset++;
  }
  if (!selected.size || range.end >= offset) throw new Error('Text selection no longer matches the slide.');
  return selected;
}

export function slideTextPatch(before, after) {
  if (before === after) return undefined;
  const oldChars = Array.from(before), chars = Array.from(after);
  let start = 0, tail = 0;
  while (start < oldChars.length && start < chars.length && oldChars[start] === chars[start]) start++;
  while (tail < oldChars.length - start && tail < chars.length - start && oldChars.at(-tail - 1) === chars.at(-tail - 1)) tail++;
  return { start: oldChars.slice(0, start).join('').length, end: oldChars.slice(0, oldChars.length - tail).join('').length,
    text: chars.slice(start, chars.length - tail).join('') };
}

const paragraphRuns = (paragraph) => children(paragraph, DRAWING).filter((node) => ['r', 'br', 'fld'].includes(node.localName));
const runText = (run) => run.localName === 'br' ? '\n' : child(run, DRAWING, 't')?.textContent || '';
const paragraphText = (paragraph) => paragraphRuns(paragraph).map(runText).join('');

function sliceRuns(paragraph, start, end) {
  let offset = 0;
  return paragraphRuns(paragraph).flatMap((run) => {
    const value = runText(run);
    const from = Math.max(0, start - offset), to = Math.min(value.length, end - offset);
    offset += value.length;
    if (from >= to) return [];
    const copy = run.cloneNode(true);
    if (from > 0 || to < value.length) {
      if (run.localName !== 'r') throw new Error('Cannot replace part of a slide field.');
      setRunText(copy, value.slice(from, to));
    }
    return [copy];
  });
}

function setRunText(run, value) {
  const content = child(run, DRAWING, 't');
  content.setAttributeNS('http://www.w3.org/XML/1998/namespace', 'xml:space', 'preserve');
  content.textContent = xmlText(value);
}

function replaceSlideText(body, { start, end, text }) {
  const paragraphs = children(body, DRAWING, 'p');
  const lines = paragraphs.map(paragraphText);
  const length = lines.join('\n').length;
  if (!Number.isInteger(start) || !Number.isInteger(end) || start < 0 || end < start || end > length ||
      /\r/.test(xmlText(text)) || length - (end - start) + text.length > Math.max(5000, length)) {
    throw new Error('Invalid slide text replacement (up to 5000 characters).');
  }
  function position(index) {
    for (let row = 0; row < lines.length; row++) {
      if (index <= lines[row].length) return { row, offset: index };
      index -= lines[row].length + 1;
    }
    throw new Error('Slide text has no paragraph at this position.');
  }
  const from = position(start), to = position(end);
  const first = paragraphs[from.row], last = paragraphs[to.row];
  const prefix = sliceRuns(first, 0, from.offset);
  const suffix = sliceRuns(last, to.offset, lines[to.row].length);
  const regular = (run) => run.localName === 'r';
  const replaced = end > start ? sliceRuns(first, from.offset, from.row === to.row ? to.offset : lines[from.row].length) : [];
  const reference = replaced.find(regular) || prefix.findLast(regular) || suffix.find(regular) || paragraphRuns(first).find(regular);
  const replacement = text.split('\n');
  replacement.forEach((value, index) => {
    const initial = index === 0, final = index === replacement.length - 1;
    const original = !initial && final ? last : first;
    const paragraph = original.cloneNode(false);
    const properties = child(original, DRAWING, 'pPr');
    if (properties) paragraph.appendChild(properties.cloneNode(true));
    const before = initial ? prefix : [];
    const after = final ? suffix : [];
    if (value || (!before.length && !after.length)) {
      const run = reference?.cloneNode(true) || fragment(body.ownerDocument, '<a:r><a:t xml:space="preserve"/></a:r>');
      const endingStyle = !reference && child(first, DRAWING, 'endParaRPr');
      if (endingStyle) {
        const props = setChild(run, DRAWING, 'rPr', '<a:rPr/>', run.firstChild);
        for (const attr of Array.from(endingStyle.attributes)) props.setAttributeNS(attr.namespaceURI, attr.name, attr.value);
        for (const node of Array.from(endingStyle.childNodes)) props.appendChild(node.cloneNode(true));
      }
      const format = child(run, DRAWING, 'rPr')?.toString();
      const sameStyle = (node) => node?.localName === 'r' && child(node, DRAWING, 'rPr')?.toString() === format;
      const lead = sameStyle(before.at(-1)) ? runText(before.pop()) : '';
      const tail = sameStyle(after[0]) ? runText(after.shift()) : '';
      setRunText(run, lead + value + tail);
      before.push(run);
    }
    for (const run of [...before, ...after]) paragraph.appendChild(run);
    const ending = child(original, DRAWING, 'endParaRPr');
    if (ending) paragraph.appendChild(ending.cloneNode(true));
    body.insertBefore(paragraph, first);
  });
  for (const paragraph of paragraphs.slice(from.row, to.row + 1)) body.removeChild(paragraph);
}

export function slideRelationships(entries, path) {
  const target = relPath(path);
  if (Object.hasOwn(entries, target)) return xml(entries, target);
  return xml({ 'rels.xml': part('<Relationships xmlns="' + PACKAGE_REL + '"/>') }, 'rels.xml');
}
