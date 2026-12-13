import { children, elements, OFFICE_REL, PACKAGE_REL, openPackage, related, relPath, root, targetPath, xml } from './package.mjs';
import { deckTheme, slideStack } from './slide-elements.mjs';
import { CENTER_GRADIENT } from './slide-appearance.mjs';
import { slideChart } from './slide-charts.mjs';
import { editableTable, readSlideTable } from './slide-tables.mjs';
import { readSlideComments } from './slide-comments.mjs';

const WORD = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
const SHEET = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
const SLIDE = 'http://schemas.openxmlformats.org/presentationml/2006/main';
const DRAW = 'http://schemas.openxmlformats.org/drawingml/2006/main';

function first(node, ns, name) {
  return node && children(node, ns, name)[0];
}

function value(node, ns, name) {
  return node?.getAttributeNS(ns, name) || '';
}

function rgb(node, attr = 'val') {
  const color = node?.getAttribute(attr)?.slice(-6);
  return /^[\da-f]{6}$/i.test(color) ? '#' + color : undefined;
}

function image(entries, source, id) {
  if (!id) return undefined;
  const path = related(entries, source, 'image', id);
  const format = imageFormat(path);
  if (!format || !entries[path]) throw new Error('Unsupported embedded image: ' + path);
  return URL.createObjectURL(new Blob([entries[path]], { type: 'image/' + format }));
}

function imageFormat(path) {
  const extension = path.split('.').pop().toLowerCase();
  return { png: 'png', jpg: 'jpeg', jpeg: 'jpeg', gif: 'gif', webp: 'webp', bmp: 'bmp' }[extension];
}

function word(bytes) {
  const { entries, main } = openPackage(bytes, 'docx');
  const body = first(root(xml(entries, main), WORD, 'document'), WORD, 'body');
  if (!body) throw new Error('Word document has no body.');
  let paragraph = 0;
  function blocks(container) {
    return children(container, WORD).flatMap((node) => {
      if (node.localName === 'tbl') {
        return [{ rows: children(node, WORD, 'tr').map((row) => children(row, WORD, 'tc').map(blocks)) }];
      }
      if (node.localName !== 'p') return [];
      const style = value(first(first(node, WORD, 'pPr'), WORD, 'pStyle'), WORD, 'val');
      const level = /^heading\s*([1-6])$/i.exec(style)?.[1];
      const runs = elements(node, WORD, 'r').map((run) => {
        const properties = first(run, WORD, 'rPr');
        const fragments = children(run, WORD).flatMap((part) => {
          if (part.localName === 't') return [{ text: part.textContent }];
          if (part.localName === 'tab' || part.localName === 'br') return [{ text: part.localName === 'br' ? '\n' : '\t' }];
          if (part.localName !== 'drawing') return [];
          return elements(part, DRAW, 'blip').map((blip) => ({ image: image(entries, main, value(blip, OFFICE_REL, 'embed')) }));
        });
        return { fragments, bold: !!first(properties, WORD, 'b'), italic: !!first(properties, WORD, 'i'),
          color: rgb(first(properties, WORD, 'color'), 'w:val'), size: Number(value(first(properties, WORD, 'sz'), WORD, 'val')) / 2 };
      });
      return [{ paragraph: ++paragraph, level, runs }];
    });
  }
  return blocks(body);
}

function workbook(bytes) {
  const { entries, main } = openPackage(bytes, 'xlsx');
  const book = root(xml(entries, main), SHEET, 'workbook');
  const links = xml(entries, relPath(main)).documentElement;
  const has = (name) => Array.from(links.childNodes).some((node) => node.nodeType === 1 &&
    node.getAttribute('Type') === OFFICE_REL + '/' + name);
  const part = (name) => has(name) ? xml(entries, related(entries, main, name)).documentElement : undefined;
  const text = (node) => elements(node, SHEET, 't').map((item) => item.textContent).join('');
  const strings = part('sharedStrings');
  const shared = strings ? children(strings, SHEET, 'si').map(text) : [];
  const styles = part('styles');
  const list = (name) => {
    const node = first(styles, SHEET, name);
    return node ? children(node, SHEET) : [];
  };
  const fonts = list('fonts').map((node) => ({
    bold: !!first(node, SHEET, 'b'), color: rgb(first(node, SHEET, 'color'), 'rgb')
  }));
  const fills = list('fills').map((node) => rgb(first(first(node, SHEET, 'patternFill'), SHEET, 'fgColor'), 'rgb'));
  const cellStyles = list('cellXfs').map((node) => ({
    ...fonts[Number(node.getAttribute('fontId'))], background: fills[Number(node.getAttribute('fillId'))]
  }));
  return children(first(book, SHEET, 'sheets'), SHEET, 'sheet').map((item) => {
    const path = related(entries, main, 'worksheet', value(item, OFFICE_REL, 'id'));
    const sheet = root(xml(entries, path), SHEET, 'worksheet');
    const cells = new Map();
    let rows = 1;
    let columns = 1;
    for (const cell of elements(first(sheet, SHEET, 'sheetData'), SHEET, 'c')) {
      const address = cell.getAttribute('r');
      const match = /^([A-Z]{1,3})([1-9]\d{0,6})$/.exec(address);
      if (!match) throw new Error('Invalid cell address: ' + address);
      rows = Math.max(rows, Number(match[2]));
      columns = Math.max(columns, [...match[1]].reduce((result, letter) => result * 26 + letter.charCodeAt(0) - 64, 0));
      const type = cell.getAttribute('t');
      const raw = first(cell, SHEET, 'v')?.textContent;
      const formula = first(cell, SHEET, 'f')?.textContent;
      const result = type === 's' ? shared[Number(raw)] : type === 'inlineStr' ? text(cell) :
        type === 'b' ? (raw === '1' ? 'TRUE' : 'FALSE') : raw;
      cells.set(address, { text: result ?? (formula ? '=' + formula : ''), formula, style: cellStyles[Number(cell.getAttribute('s'))] });
    }
    return { name: item.getAttribute('name'), cells, rows, columns };
  });
}

const slideIdNodes = (deck) => children(first(deck, SLIDE, 'sldIdLst'), SLIDE, 'sldId');

export function readPptxSlideIds(entries, main) {
  return slideIdNodes(root(xml(entries, main), SLIDE, 'presentation')).map((node) => node.getAttribute('id'));
}

export function readPptxPreview(entries, main, slideIndex) {
  const deck = root(xml(entries, main), SLIDE, 'presentation');
  const size = first(deck, SLIDE, 'sldSz');
  const width = Number(size?.getAttribute('cx'));
  const height = Number(size?.getAttribute('cy'));
  if (!Number.isFinite(width) || !Number.isFinite(height) || width <= 0 || height <= 0) throw new Error('Invalid slide dimensions.');
  const theme = Object.hasOwn(entries, 'ppt/theme/theme1.xml') ? deckTheme(entries) : undefined;
  function shade(parent) {
    const direct = rgb(first(parent, DRAW, 'srgbClr'));
    if (direct) return direct;
    const slot = first(parent, DRAW, 'schemeClr')?.getAttribute('val');
    const names = { lt1: 'background', bg1: 'background', dk1: 'text', tx1: 'text', dk2: 'muted', tx2: 'muted', accent1: 'accent', accent2: 'accent2' };
    return slot && theme?.[names[slot]] ? '#' + theme[names[slot]] : undefined;
  }
  const paint = (parent) => shade(first(parent, DRAW, 'solidFill'));
  function tableLayout(table) {
    const shares = (nodes, attr) => {
      const lengths = nodes.map((node) => Number(node.getAttribute(attr)));
      const sum = lengths.reduce((a, b) => a + b, 0);
      return lengths.map((n) => sum > 0 ? n * 100 / sum : 100 / lengths.length);
    };
    const rows = children(table, DRAW, 'tr');
    const columns = first(table, DRAW, 'tblGrid');
    return {
      header: ['1', 'true'].includes(first(table, DRAW, 'tblPr')?.getAttribute('firstRow')),
      widths: columns ? shares(children(columns, DRAW, 'gridCol'), 'w') : [],
      heights: shares(rows, 'h'),
      cells: rows.map(row => children(row, DRAW, 'tc').map(cell => {
        const format = elements(cell, DRAW, 'rPr')[0];
        const props = first(cell, DRAW, 'tcPr');
        return { fill: paint(props), color: paint(format), size: Number(format?.getAttribute('sz')) / 100,
          bold: format?.getAttribute('b'), align: first(elements(cell, DRAW, 'p')[0], DRAW, 'pPr')?.getAttribute('algn'),
          anchor: props?.getAttribute('anchor') };
      }))
    };
  }
  function opacity(parent) {
    const color = first(parent, DRAW, 'srgbClr') || first(parent, DRAW, 'schemeClr');
    const alpha = first(color, DRAW, 'alpha');
    return alpha ? Number(alpha.getAttribute('val')) / 1000 : 100;
  }
  const rect = (node) => Object.fromEntries(['l', 't', 'r', 'b'].map((key) => [key, Number(node?.getAttribute(key)) / 1000 || 0]));
  function picture(path, fill) {
    if (!fill) return undefined;
    const blip = first(fill, DRAW, 'blip');
    const id = value(blip, OFFICE_REL, 'embed');
    if (!id) return { issue: value(blip, OFFICE_REL, 'link') ? 'linked' : 'missing' };
    const relationships = Object.hasOwn(entries, relPath(path)) ? xml(entries, relPath(path)) : undefined;
    const matches = relationships ? elements(relationships, PACKAGE_REL, 'Relationship').filter((relation) =>
      relation.getAttribute('Type') === OFFICE_REL + '/image' && relation.getAttribute('Id') === id) : [];
    if (matches.length > 1) throw new Error('Ambiguous Office image relationship: ' + id);
    if (!matches.length) return { issue: 'missing' };
    if (matches[0].getAttribute('TargetMode') === 'External') return { issue: 'linked' };
    const asset = targetPath(path, matches[0]);
    if (!entries[asset]?.length) return { issue: 'missing' };
    const format = imageFormat(asset);
    if (!format) return { issue: 'unsupported' };
    return { source: URL.createObjectURL(new Blob([entries[asset]], { type: 'image/' + format })),
      crop: rect(first(fill, DRAW, 'srcRect')), inset: rect(first(first(fill, DRAW, 'stretch'), DRAW, 'fillRect')) };
  }
  function background(slidePath, contents) {
    const props = first(first(contents, SLIDE, 'bg'), SLIDE, 'bgPr');
    if (!props) return undefined;
    const gradient = first(props, DRAW, 'gradFill');
    if (gradient) {
      const stops = children(first(gradient, DRAW, 'gsLst'), DRAW, 'gs').map((stop) => ({
        color: shade(stop), offset: Number(stop.getAttribute('pos')) / 1000, opacity: opacity(stop)
      })).filter((stop) => stop.color);
      if (stops.length >= 2) {
        const path = first(gradient, DRAW, 'path');
        if (path?.getAttribute('path') === 'circle') {
          const focus = first(path, DRAW, 'fillToRect');
          return { type: 'gradient', stops, gradientKind: 'radial', focus: focus ? rect(focus) : CENTER_GRADIENT };
        }
        return { type: 'gradient', stops, gradientKind: 'linear',
          angle: Number(first(gradient, DRAW, 'lin')?.getAttribute('ang') || 0) / 60000 };
      }
    }
    const photo = picture(slidePath, first(props, DRAW, 'blipFill'));
    if (photo) return { type: 'image', ...photo };
    const color = paint(props);
    return color ? { type: 'solid', color } : undefined;
  }
  const ids = slideIdNodes(deck);
  function readSlide(item) {
    const path = related(entries, main, 'slide', value(item, OFFICE_REL, 'id'));
    const slide = root(xml(entries, path), SLIDE, 'sld');
    const contents = first(slide, SLIDE, 'cSld');
    const slideId = item.getAttribute('id');
    const ownBackground = background(path, contents);
    const inherited = ownBackground ? undefined : inheritedBackground(entries, path, background);
    let hyperlinks;
    function textLink(format) {
      const id = value(first(format, DRAW, 'hlinkClick'), OFFICE_REL, 'id');
      if (!id) return undefined;
      if (!hyperlinks) {
        const root = Object.hasOwn(entries, relPath(path)) ? xml(entries, relPath(path)).documentElement : undefined;
        hyperlinks = new Map(children(root, PACKAGE_REL, 'Relationship').filter((relation) =>
          relation.getAttribute('Type') === OFFICE_REL + '/hyperlink' && relation.getAttribute('TargetMode') === 'External')
          .map((relation) => [relation.getAttribute('Id'), relation.getAttribute('Target')]));
      }
      return hyperlinks.get(id);
    }
    const layers = slideStack(first(contents, SLIDE, 'spTree'));
    const shapes = layers.flatMap((shape, layer) => {
      if (shape.namespaceURI !== SLIDE || !['sp', 'pic', 'graphicFrame'].includes(shape.localName)) return [];
      const chart = shape.localName === 'graphicFrame' ? slideChart(entries, path, shape) : undefined;
      const table = shape.localName === 'graphicFrame' ? readSlideTable(shape) : undefined;
      const grid = table && elements(shape, DRAW, 'tbl')[0];
      if (shape.localName === 'graphicFrame' && !chart && !table) return [];
      const properties = first(shape, SLIDE, 'spPr');
      const transform = chart || table ? first(shape, SLIDE, 'xfrm') : first(properties, DRAW, 'xfrm');
      const offset = first(transform, DRAW, 'off');
      const extent = first(transform, DRAW, 'ext');
      if (!offset || !extent) return [];
      const coordinates = {
        x: Number(offset.getAttribute('x')) / width, y: Number(offset.getAttribute('y')) / height,
        w: Number(extent.getAttribute('cx')) / width, h: Number(extent.getAttribute('cy')) / height,
        rotation: Number(transform.getAttribute('rot')) / 60000
      };
      const textBody = first(shape, SLIDE, 'txBody');
      const paragraphs = textBody ? children(textBody, DRAW, 'p').map((paragraph) => {
        const properties = first(paragraph, DRAW, 'pPr');
        const defaults = first(properties, DRAW, 'defRPr');
        const nodes = children(paragraph, DRAW).filter((run) => ['r', 'br', 'fld'].includes(run.localName));
        const runs = (nodes.length ? nodes : [undefined]).map((run) => {
          const format = run ? first(run, DRAW, 'rPr') : first(paragraph, DRAW, 'endParaRPr');
          const attr = (name) => format?.getAttribute(name) || defaults?.getAttribute(name);
          const font = (first(format, DRAW, 'latin') || first(defaults, DRAW, 'latin'))?.getAttribute('typeface');
          const underline = attr('u'), strike = attr('strike');
          const link = textLink(format);
          const directColor = rgb(first(first(format, DRAW, 'solidFill'), DRAW, 'srgbClr'));
          return { text: run?.localName === 'br' ? '\n' : first(run, DRAW, 't')?.textContent || '', size: Number(attr('sz')) / 100 || 18,
            color: link ? directColor : paint(format) || paint(defaults), font: font?.startsWith('+') ? theme?.fontFace : font,
            bold: ['1', 'true'].includes(attr('b')), italic: ['1', 'true'].includes(attr('i')),
            underline: underline ? underline !== 'none' : !!link, strike: !!strike && strike !== 'noStrike', link, field: run?.localName === 'fld' };
        });
        return { runs, bullet: !!first(properties, DRAW, 'buChar'), align: properties?.getAttribute('algn') };
      }) : [];
      const identity = elements(shape, SLIDE, 'cNvPr')[0];
      const stroke = first(properties, DRAW, 'ln');
      const effect = first(first(properties, DRAW, 'effectLst'), DRAW, 'outerShdw');
      const shadow = effect && {
        color: shade(effect) || '#000000', opacity: opacity(effect),
        blur: Number(effect.getAttribute('blurRad')) / 12700,
        distance: Number(effect.getAttribute('dist')) / 12700,
        direction: Number(effect.getAttribute('dir')) / 60000,
        followsShape: !['0', 'false'].includes(effect.getAttribute('rotWithShape'))
      };
      const photo = shape.localName === 'pic' ? (picture(path, first(shape, SLIDE, 'blipFill')) ?? { issue: 'missing' }) : undefined;
      return [{ ...coordinates, layer, paragraphs, chart, table, photo, image: photo?.source, picture: shape.localName === 'pic',
        tableLayout: grid && tableLayout(grid),
        dataEditable: chart ? chart.chartPath.startsWith('ppt/charts/tinybot-') : grid && editableTable(grid),
        label: identity?.getAttribute('name'), id: identity?.getAttribute('id'),
        alt: identity?.getAttribute('descr'), preset: first(properties, DRAW, 'prstGeom')?.getAttribute('prst'),
        verticalAlign: first(textBody, DRAW, 'bodyPr')?.getAttribute('anchor'),
        background: paint(properties), fillOpacity: opacity(first(properties, DRAW, 'solidFill')),
        shadow,
        stroke: paint(stroke), strokeWidth: Number(stroke?.getAttribute('w') || 12700),
        strokeDash: first(stroke, DRAW, 'prstDash')?.getAttribute('val') || 'solid' }];
    });
    return { id: slideId, shapes, layerCount: layers.length,
      background: ownBackground || inherited || { type: 'solid', color: theme?.background ? '#' + theme.background : '#fff' } };
  }
  if (slideIndex !== undefined) return readSlide(ids[slideIndex]);
  return { width, height, slides: ids.map(readSlide), theme, comments: readSlideComments(deck) };
}

function inheritedBackground(entries, slidePath, read) {
  let path = slidePath;
  for (const [kind, tag] of [['slideLayout', 'sldLayout'], ['slideMaster', 'sldMaster']]) {
    if (!Object.hasOwn(entries, relPath(path))) return undefined;
    const links = xml(entries, relPath(path));
    if (!Array.from(links.documentElement.childNodes).some((node) => node.nodeType === 1 && node.getAttribute('Type') === OFFICE_REL + '/' + kind)) return undefined;
    path = related(entries, path, kind);
    const contents = first(root(xml(entries, path), SLIDE, tag), SLIDE, 'cSld');
    const fill = read(path, contents);
    if (fill) return fill;
  }
}

export function readOfficePreview(bytes, format) {
  if (format === 'docx') return word(bytes);
  if (format === 'xlsx') return workbook(bytes);
  if (format === 'pptx') {
    const { entries, main } = openPackage(bytes, 'pptx');
    return readPptxPreview(entries, main);
  }
  throw new Error('Unsupported Office preview format: ' + format);
}
