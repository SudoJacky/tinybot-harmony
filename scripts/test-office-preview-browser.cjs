const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { chromium } = require('playwright');

const assets = path.resolve(__dirname, '../entry/src/main/resources/rawfile/office');
const { office, asBytes } = vm.runInNewContext('Uint8Array.fromBase64 = value => new Uint8Array(decode(value));\n' +
  fs.readFileSync(path.join(assets, 'office.bundle.js'), 'utf8') + '\n;({office:OfficeJob, asBytes:data=>new Uint8Array(data)})', {
  decode: (value) => Buffer.from(value, 'base64'),
});
const labels = { annotate: 'Annotate', placeholder: 'Describe a change', add: 'Add annotation', cancel: 'Cancel',
  previous: 'Previous', next: 'Next', close: 'Close', thumbnails: 'Slide thumbnails', insert: 'Insert', page: 'Slide {0}',
  afterPage: 'Insert slide after slide {0}', place: 'Adjust placement', chooseArea: 'Tap a position or drag an area',
  toDraft: 'Add to draft', asset: 'Workspace image path', prompts: {slide:'What is this slide about?', text:'What should it say?',
    image:'What image?', chart:'What data?', shape:'What should it connect?', table:'Which columns?'},
  kinds: { slide: 'New slide', text: 'Text', image: 'Image',
    chart: 'Chart', table: 'Table', shape: 'Shape', bar: 'Column', line: 'Line', lineChart: 'Line chart',
    doughnut: 'Doughnut', rect: 'Rectangle', ellipse: 'Ellipse', rightArrow: 'Right arrow' },
  editor: { comments: 'Comments', format: 'Format and style', areaComment: 'Select comment region', save: 'Save',
    saveQueueShort: 'Save & add', copyQueueShort: 'Copy & add',
    zoomSlide: 'Zoom in on slide', fitSlide: 'Fit slide to window',
    duplicateObject: 'Duplicate object', deleteObject: 'Delete object',
    protectedObject: 'This object is connected to a line or animation. Unlink it in the original presentation first.',
    unsupportedCopy: 'This object cannot be duplicated here.',
    inDraft: 'In draft', needsReview: 'Check draft',
    draftCheck: 'Review draft', draftOld: 'Draft references to an older version · {0}',
    draftMoved: 'Update to this version', draftSave: 'Save and review',
    draftMissing: 'Original target unavailable. Remove this comment in the message draft and select the target again.',
    draftSynced: 'Message draft updated', inspectLayout: 'Check layout',
    inspectClear: 'No obvious layout issues found', inspectProgress: 'Checked {0} of {1} slides',
    inspectOff: 'Outside the slide', inspectText: 'Text overflows its box',
    inspectTable: 'Content overflows the table', inspectSmall: 'Small body text', inspectOverlap: 'Possible overlap',
    inspectComment: 'Add as comment', inspectFocus: 'Show on slide', inspectImage: 'Image unavailable',
    writeTitle: 'Add a title', composePage: 'Draft with assistant',
    pagePrompt: 'What should this slide say? Enter a topic, key points or a reference file.',
    cellLimit: 'Each cell supports up to 5,000 characters.',
    dataEditFailed: 'Could not apply changes. Check the data.',
    finishBackground: 'Apply or cancel the background preview first.',
    directInsert: 'Insert directly', askInsert: 'Ask assistant', insertionMode: 'Insert mode',
    saveAndQueue: 'Save and add to draft', copyAndQueue: 'Save a copy and add to draft', editData: 'Edit data',
    chartTitle: 'Chart title', chartLegend: 'Show legend', category: 'Category', series: 'Series', addRow: 'Add row',
    removeRow: 'Remove last row', addColumn: 'Add column', removeColumn: 'Remove last column',
    chartType: 'Chart type', dataLabel: 'Enter category and series names.',
    numberRequired: 'Enter a number for each category.',
    doughnutLimit: 'Use one non-negative series with at least one positive value.',
    tableLimit: 'Tables can contain up to 100 rows and 32 columns.',
    chartLimit: 'Charts can contain up to 30 categories and 6 series.', cell: 'Row {0}, column {1}',
    externalChart: 'Data editing is available for charts created in Tinybot.',
    complexTable: 'Editing tables with merged cells or fields is unavailable.', chartPreview: 'Chart preview',
    invalidPaste: 'Paste a rectangular block of cells.',
    selectedComments: 'Selected', selectAllComments: 'Select all open comments',
    showAllComments: 'All comments on this slide', noOpenComments: 'No open comments',
    noResolvedComments: 'No resolved comments', queueLimit: 'Space for {0} more comments in this message.',
    queued: 'Added to message draft', missingElement: 'Element deleted', reopen: 'Reopen', delete: 'Delete',
    saved: 'Saved', saving: 'Saving…',
    formatSelection: 'Format selection', expandPanel: 'Expand editor panel', collapsePanel: 'Shrink editor panel',
    pageCommentPrompt: 'Write a comment on this slide…', keepPageComment: 'Add comment to this slide',
    addComment: 'Comment on selection', queueComment: 'Select', resolve: 'Mark resolved', edit: 'Edit comment',
    scope: 'Scope', status: 'Status', openComments: 'Pending', resolved: 'Resolved', thisPage: 'This slide', wholeDeck: 'All slides',
    undo: 'Undo', redo: 'Redo', background: 'Slide background', fontSize: 'Font size', layers: 'Layers',
    layerOrder: 'Layer order', layerFront: 'Bring to front', layerForward: 'Bring forward',
    layerBackward: 'Send backward', layerBack: 'Send to back',
    moveSlideEarlier: 'Move slide earlier', moveSlideLater: 'Move slide later',
    underline: 'Underline', link: 'Link', linkAddress: 'Link address', missingPage: 'Slide deleted',
    moreFormat: 'More formatting options', editText: 'Edit text', textStyle: 'Text style', font: 'Font family', bold: 'Bold',
    customFont: 'Custom font', apply: 'Apply', mixed: 'Mixed',
    italic: 'Italic', strike: 'Strikethrough', textColor: 'Text color', fillColor: 'Fill color', border: 'Border',
    borderColor: 'Border color', borderStyle: 'Border style', noBorder: 'Remove border', noFill: 'No fill', solidLine: 'Solid line',
    dash: 'Dashed', dot: 'Dotted',
    align: 'Alignment', alignToSlide: 'Align to slide', verticalAlign: 'Vertical alignment', left: 'Align left', center: 'Center',
    right: 'Align right', justify: 'Justify', top: 'Top', middle: 'Center vertically', bottom: 'Bottom', width: 'Width',
    invalidLink: 'Enter a valid web or email link.', textEditFailed: 'Could not apply text changes.',
    fill: 'Fill', solid: 'Solid', color: 'Color', gradient: 'Gradient', angle: 'Angle', gradientType: 'Gradient type',
    linearGradient: 'Linear', radialGradient: 'Radial', gradientStop: 'Gradient stop', stopPosition: 'Stop position',
    addGradientStop: 'Add gradient stop', removeGradientStop: 'Remove gradient stop',
    shadow: 'Shadow', showShadow: 'Show shadow', shadowColor: 'Shadow color', shadowBlur: 'Blur radius',
    shadowDistance: 'Offset distance', shadowOpacity: 'Shadow opacity', shadowDirection: 'Shadow direction', opacity: 'Opacity (%)',
    position: 'Position and size', x: 'Horizontal position (in)', move: 'Move', generate: 'Generate background', crop: 'Crop (%)', cropPicture: 'Crop picture',
    composeBackground: 'Generate image', promptExample: 'Try a soft green gradient with an open center',
    resetBackground: 'Reset to theme background', imagePrompt: 'Describe the background', backgroundChanged: 'The background changed. Choose the image again.',
    saveCopy: 'Save a copy', chooseImage: 'Choose image', cover: 'Fill frame', contain: 'Fit frame', stretch: 'Reset crop' } };
const viewport = { width: 400, height: 800 };

async function openOffice(page, format, input, desktop = false) {
  await openOfficeBytes(page, format, Buffer.from(office[format](input)), desktop);
}

async function openOfficeBytes(page, format, file, desktop = false) {
  const bytes = file.toString('base64');
  await page.route('https://office-preview.test/**', (route) => route.fulfill({
    path: path.join(assets, new URL(route.request().url()).pathname.slice(1)),
  }));
  await page.goto('https://office-preview.test/preview.html');
  await page.evaluate(({ bytes, format, labels, desktop }) => {
    window.appendOfficeBytes(bytes);
    window.renderOffice(format, labels, false, desktop);
  }, { bytes, format, labels, desktop });
  await page.waitForFunction(() => document.title.startsWith('office:'));
  assert.equal(JSON.parse((await page.title()).slice(7)).type, 'ready');
}

async function checkDesktopSlideRail(browser) {
  const viewport = { width: 1120, height: 740 };
  const page = await browser.newPage({ viewport, reducedMotion: 'reduce' });
  try {
    await openOffice(page, 'pptx', { slides: ['North', 'East', 'South'].map((text) => ({
      elements: [{ id: 'title', type: 'text', text, x: 1, y: 1, w: 4, h: 1, fontSize: 24 }]
    })) }, true);
    const rail = page.getByRole('navigation', { name: labels.thumbnails });
    const toggle = page.locator('.page-switch');
    const slideButtons = rail.locator('.slide-thumbnail');
    const add = rail.locator('.rail-add');
    const order = () => slideButtons.locator('.slide').allTextContents();
    assert.equal(await rail.locator('.rail-move').count(), 0);
    assert.equal(await page.getByRole('button', { name: labels.previous, exact: true }).count(), 0);
    assert.equal(await page.getByRole('button', { name: labels.next, exact: true }).count(), 0);
    assert.equal(await rail.locator('.slide-rail-header .page-switch').count(), 1);
    await toggle.click();
    assert.equal(await toggle.getAttribute('aria-expanded'), 'false');
    assert.equal(await page.locator('#toolbar .page-switch').count(), 1);
    await toggle.press('Enter');
    assert.equal(await toggle.getAttribute('aria-expanded'), 'true');
    assert.equal(await rail.locator('.slide-rail-header .page-switch').count(), 1);
    const thumbnail = await slideButtons.first().locator('.thumbnail').boundingBox();
    const tile = await add.locator('.thumbnail').boundingBox();
    assert.ok(Math.abs(thumbnail.width - tile.width) < 1 && Math.abs(thumbnail.height - tile.height) < 1);
    await slideButtons.first().dragTo(slideButtons.nth(2), { targetPosition: { x: 30, y: thumbnail.height } });
    assert.deepEqual(await order(), ['East', 'South', 'North']);
    await page.getByRole('button', { name: labels.editor.format, exact: true }).click();
    await page.getByRole('button', { name: labels.editor.undo, exact: true }).click();
    assert.deepEqual(await order(), ['North', 'East', 'South']);
    await slideButtons.first().focus();
    await page.keyboard.press('Alt+ArrowDown');
    assert.deepEqual(await order(), ['East', 'North', 'South']);
    await slideButtons.first().click();
    await add.click();
    assert.deepEqual(await order(), ['East', 'North', 'South', '']);
    assert.equal(await page.locator('.stage .slide').getAttribute('aria-label'), 'Slide 4');
    const file = await savePresentation(page);
    const reopened = await browser.newPage({ viewport });
    try {
      await openOfficeBytes(reopened, 'pptx', file, true);
      assert.deepEqual(await reopened.locator('.slide-thumbnail .slide').allTextContents(), ['East', 'North', 'South', '']);
    } finally { await reopened.close(); }
    console.log('Desktop thumbnail controls, drag reordering, undo and full-size add tile survive saving');
  } finally { await page.close(); }
}

async function checkSlideCapture(browser) {
  const page = await browser.newPage({ viewport, isMobile: true, hasTouch: true });
  try {
    const bytes = Buffer.from(office.pptx({ slides: [
      { background: '1557CE', elements: [{ id: 'first', type: 'text', text: 'First slide', x: 1, y: 1, w: 5, h: 1 }] },
      { background: 'C41756', elements: [{ id: 'second', type: 'text', text: 'Second slide', x: 1, y: 1, w: 5, h: 1 }] },
    ] })).toString('base64');
    await page.route('https://office-preview.test/**', (route) =>
      route.fulfill({ path: path.join(assets, new URL(route.request().url()).pathname.slice(1)) }));
    async function capture(slide) {
      await page.goto('https://office-preview.test/preview.html');
      await page.evaluate(({ bytes, slide }) => {
        window.appendOfficeBytes(bytes);
        void window.captureOfficeSlide(slide, 2);
      }, { bytes, slide });
      await page.waitForFunction(() => document.title.startsWith('office:'));
      return JSON.parse((await page.title()).slice(7));
    }
    const result = await capture(2);
    assert.equal(result.type, 'capture');
    assert.equal(result.widthRatio, 1);
    assert.ok(result.heightRatio > 0 && result.heightRatio < 1);
    assert.equal(await page.locator('.capture-frame .slide').textContent(), 'Second slide');
    assert.equal(await page.locator('.capture-frame .slide').evaluate((node) => getComputedStyle(node).backgroundColor), 'rgb(196, 23, 86)');
    const invalid = await capture(3);
    assert.equal(invalid.type, 'error');
    assert.match(invalid.message, /between 1 and 2/);
  } finally { await page.close(); }
}

async function checkBackgroundDrafts(browser) {
  const page = await browser.newPage({ viewport: { width: 1050, height: 750 } });
  try {
    const background = { type: 'gradient', start: '112233', end: '8899AA', angle: 15, stops: [
      { color: '112233', offset: 0 }, { color: '405060', offset: 42 }, { color: '8899AA', offset: 100 }
    ] };
    await openOffice(page, 'pptx', { slides: [{ background, elements: [] }] });
    const button = (name) => page.getByRole('button', { name, exact: true });
    const canvas = page.locator('.stage .slide');
    const gradient = () => canvas.evaluate((node) => node.style.backgroundImage);
    const original = await gradient();
    await button(labels.editor.format).click();
    await button(labels.editor.solid).click();
    await button(labels.editor.color).click();
    await page.evaluate(() => window.finishOfficeSlideColor('#CC3300'));
    assert.equal(await canvas.evaluate((node) => node.style.backgroundColor), 'rgb(204, 51, 0)');
    await button(labels.editor.gradient).click();
    assert.equal(await gradient(), original, 'Switching types restores the original gradient');
    assert.equal(await button(labels.editor.undo).isDisabled(), true);
    assert.match(original, /rgb\(64, 80, 96\) 42%/);
    await page.getByRole('spinbutton', { name: labels.editor.angle, exact: true }).fill('40');
    await button(labels.cancel).click();
    assert.equal(await gradient(), original);
    await page.getByRole('spinbutton', { name: labels.editor.angle, exact: true }).fill('45');
    await button(labels.editor.apply).click();
    const applied = await gradient();
    assert.match(applied, /135deg/);
    assert.match(applied, /rgb\(64, 80, 96\) 42%/);
    await button(labels.editor.undo).click();
    assert.equal(await gradient(), original, 'Applying a background creates one undo step');
    await button(labels.editor.redo).click();
    const imageTab = page.getByRole('group', { name: labels.editor.fill, exact: true })
      .getByRole('button', { name: labels.kinds.image, exact: true });
    await imageTab.click();
    await button(labels.editor.chooseImage).click();
    await page.evaluate(() => {
      window.appendOfficeSlideAsset('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jMI0AAAAASUVORK5CYII=');
      window.finishOfficeSlideAsset('image/png', '');
    });
    await canvas.locator(':scope > .slide-picture img').waitFor();
    assert.equal(await canvas.evaluate((node) => getComputedStyle(node).backgroundImage), 'none');
    await button(labels.editor.gradient).click();
    assert.equal(await gradient(), applied);
    assert.equal(await canvas.locator(':scope > .slide-picture').count(), 0);
    const saved = await savePresentation(page);
    await openOfficeBytes(page, 'pptx', saved);
    assert.equal(await gradient(), applied);
    assert.equal(await canvas.locator(':scope > .slide-picture').count(), 0);
    console.log('Background mode changes drop drafts, preserve gradient stops and apply one undoable edit');
  } finally { await page.close(); }
}

async function checkDetailedSlideStyles(browser) {
  const page = await browser.newPage({ viewport: { width: 1120, height: 780 } });
  try {
    const { unzipSync, strFromU8 } = require('./office/node_modules/fflate');
    const background = { type: 'gradient', angle: 35, stops: [
      { color: '112233', offset: 0 }, { color: '405060', offset: 42 }, { color: '8899AA', offset: 100 }
    ] };
    await openOffice(page, 'pptx', { slides: [{ background, elements: [
      { type: 'shape', id: 'sample', shape: 'ellipse', x: 2, y: 2, w: 4, h: 3, fill: '#eaa274' }
    ] }] }, true);
    const canvas = page.locator('.stage .slide');
    const sample = canvas.locator('[data-element=sample]');
    const inspector = page.locator('.slide-editor-panel');
    const button = (key) => page.getByRole('button', { name: labels.editor[key], exact: true });
    const select = (key) => inspector.getByRole('combobox', { name: labels.editor[key], exact: true });
    const number = (key, scope = inspector) => scope.getByRole('spinbutton', { name: labels.editor[key], exact: true });
    const paintedGradient = () => canvas.evaluate((node) => node.style.backgroundImage);
    const gradientSample = page.locator('.slide-gradient-sample');
    await button('format').click();
    const type = select('gradientType');
    await type.selectOption('radial');
    assert.equal(await number('angle').count(), 0);
    assert.match(await paintedGradient(), /^radial-gradient/);
    assert.equal(await paintedGradient(), await gradientSample.evaluate((node) => node.style.backgroundImage));
    await page.getByRole('button', { name: labels.cancel, exact: true }).click();
    assert.match(await paintedGradient(), /^linear-gradient\(125deg/);
    await type.selectOption('radial');
    const stops = select('gradientStop');
    await button('addGradientStop').click();
    assert.deepEqual(await stops.locator('option').allTextContents(), ['0%', '42%', '71%', '100%']);
    await number('stopPosition').fill('60');
    assert.match(await paintedGradient(), /60%/);
    await button('removeGradientStop').click();
    assert.deepEqual(await stops.locator('option').allTextContents(), ['0%', '42%', '100%']);
    await stops.selectOption('1');
    await number('stopPosition').fill('47');
    await button('apply').click();
    const radial = await paintedGradient();
    assert.match(radial, /rgb\(64, 80, 96\) 47%/);

    await sample.click();
    await inspector.getByText(labels.editor.border, { exact: true }).click();
    const line = select('borderStyle');
    await line.click();
    assert.equal(await line.evaluate((node) => node.matches(':open')), true);
    assert.notEqual(await line.evaluate((node) => getComputedStyle(node, '::picker(select)').backgroundColor), 'rgba(0, 0, 0, 0)');
    await page.keyboard.press('ArrowDown');
    await page.keyboard.press('Enter');
    assert.equal(await line.inputValue(), 'dash');
    await inspector.getByText(labels.editor.shadow, { exact: true }).click();
    await inspector.getByRole('checkbox', { name: labels.editor.showShadow }).check();
    const shadow = inspector.locator('details').filter({ has: page.getByText(labels.editor.shadow, { exact: true }) });
    const blur = number('shadowBlur', shadow);
    const initial = await sample.evaluate((node) => node.style.filter);
    assert.match(initial, /^drop-shadow/);
    await button('shadowBlur').press('Enter');
    const slider = page.getByRole('dialog', { name: labels.editor.shadowBlur }).getByRole('slider');
    await slider.press('ArrowRight');
    await page.waitForFunction((filter) => document.querySelector('.stage [data-element=sample]').style.filter !== filter, initial);
    await slider.press('Escape');
    assert.equal(await sample.evaluate((node) => node.style.filter), initial);
    await blur.fill('12');
    await number('shadowDistance', shadow).fill('8');
    await number('shadowDirection', shadow).fill('45');
    await number('shadowOpacity', shadow).fill('50');
    await button('shadowColor').click();
    await page.evaluate(() => window.finishOfficeSlideColor('#4D2233'));
    const paintedShadow = await sample.evaluate((node) => node.style.filter);
    assert.match(paintedShadow, /rgba\(77, 34, 51, 0\.5/);
    await inspector.getByRole('checkbox', { name: labels.editor.showShadow }).uncheck();
    assert.equal(await sample.evaluate((node) => node.style.filter), '');
    await button('undo').click();
    assert.equal(await sample.evaluate((node) => node.style.filter), paintedShadow);

    const saved = await savePresentation(page);
    const slide = strFromU8(unzipSync(saved)['ppt/slides/slide1.xml']);
    assert.match(slide, /<a:path path="circle"><a:fillToRect l="50000" t="50000" r="50000" b="50000"\/>/);
    assert.match(slide, /<a:outerShdw[^>]*blurRad="152400"[^>]*dist="101600"[^>]*dir="2700000"[^>]*><a:srgbClr val="4D2233"><a:alpha val="50000"\/>/);
    await openOfficeBytes(page, 'pptx', saved, true);
    assert.equal(await paintedGradient(), radial);
    assert.equal(await sample.evaluate((node) => node.style.filter), paintedShadow);
    console.log('Styled PowerPoint picker, radial gradient stops and editable shape shadow round-trip');
  } finally { await page.close(); }
}

async function checkDesktopObjectControls(browser) {
  const page = await browser.newPage({ viewport: { width: 1190, height: 790 } });
  try {
    await openOffice(page, 'pptx', { slides: [{ elements: [
      { id: 'back', type: 'shape', shape: 'rect', x: 3.7, y: 2.5, w: 2, h: 2, fill: '#35b862' },
      { id: 'sample', type: 'shape', shape: 'rect', x: 1.6, y: 1.7, w: 2.4, h: 1.8, fill: '#eaa274' },
      { id: 'title', type: 'text', x: 1.3, y: 5.2, w: 3, h: .55, text: 'Editable title' },
      { id: 'table', type: 'table', x: 8, y: 3.8, w: 3, h: 2, rows: [['Key', 'Value'], ['A', '1']] }
    ] }] }, true);
    const canvas = page.locator('.stage .slide');
    const selection = canvas.locator('.slide-edit-outline');
    const shape = (id) => canvas.locator('[data-element="' + id + '"]');
    const order = () => canvas.locator(':scope > .shape').evaluateAll((items) => items.map((item) => item.dataset.element));
    const bounds = (id = 'sample') => shape(id).evaluate((item) => ['left', 'top', 'width', 'height'].map((key) => parseFloat(item.style[key])));
    const same = (a, b) => assert.ok(Math.abs(a - b) < .002, `${a} should be close to ${b}`);
    const drag = async (locator, dx, dy, cancel = false) => {
      const box = await locator.boundingBox();
      const x = box.x + box.width / 2, y = box.y + box.height / 2;
      await page.mouse.move(x, y);
      await page.mouse.down();
      await page.mouse.move(x + dx, y + dy, { steps: 5 });
      if (cancel) await page.keyboard.press('Escape');
      await page.mouse.up();
    };
    const menu = page.getByRole('menu');
    const action = (key) => menu.getByRole('menuitem', { name: labels.editor[key], exact: true });
    await shape('sample').click();
    const initial = await bounds();
    await drag(shape('sample'), 32, 16);
    const moved = await bounds();
    assert.ok(moved[0] > initial[0] && moved[1] > initial[1]);
    same(moved[2], initial[2]);
    same(moved[3], initial[3]);
    assert.equal(await selection.count(), 1);
    for (const [edge, dx, dy, fixed, resized] of [
      ['e', 25, 0, [0, 1, 3], 2], ['s', 0, 22, [0, 1, 2], 3],
      ['w', -25, 0, [1, 3], 2], ['n', 0, -22, [0, 2], 3]
    ]) {
      const before = await bounds();
      await drag(selection.locator('[data-edge=' + edge + ']'), dx, dy);
      const after = await bounds();
      assert.ok(after[resized] > before[resized], 'Dragging ' + edge + ' should resize the object.');
      for (const key of fixed) same(before[key], after[key]);
      if (edge === 'w') same(before[0] + before[2], after[0] + after[2]);
      if (edge === 'n') same(before[1] + before[3], after[1] + after[3]);
    }
    const enlarged = await bounds();
    await drag(shape('sample'), 40, 0, true);
    assert.deepEqual(await bounds(), enlarged);

    await shape('sample').click({ button: 'right', position: { x: 20, y: 20 } });
    assert.equal(await action('format').evaluate((button) => document.activeElement === button), true);
    await page.keyboard.press('ArrowDown');
    assert.equal(await action('layerFront').evaluate((button) => document.activeElement === button), true);
    await page.keyboard.press('Enter');
    assert.deepEqual(await order(), ['back', 'title', 'table', 'sample']);
    assert.equal(await menu.count(), 0);
    await page.keyboard.press('Control+z');
    assert.deepEqual(await order(), ['back', 'sample', 'title', 'table']);

    await shape('title').click({ button: 'right' });
    await action('editText').click();
    assert.equal(await shape('title').evaluate((item) => item.isContentEditable), true);
    await page.keyboard.press('Escape');
    await shape('title').locator('p').dblclick();
    assert.equal(await shape('title').evaluate((item) => item.isContentEditable), true);
    await page.keyboard.press('Escape');
    await shape('table').click({ button: 'right' });
    assert.equal(await action('layerFront').isDisabled(), true);
    await action('format').click();
    const panel = page.locator('.slide-editor-panel');
    await panel.getByText(labels.editor.layerOrder, { exact: true }).click();
    await panel.getByRole('button', { name: labels.editor.layerBackward, exact: true }).click();
    assert.deepEqual(await order(), ['back', 'sample', 'table', 'title']);
    await panel.getByRole('button', { name: labels.editor.layerBack, exact: true }).click();
    assert.deepEqual(await order(), ['table', 'back', 'sample', 'title']);
    assert.equal(await panel.getByRole('button', { name: labels.editor.layerBack, exact: true }).isDisabled(), true);
    await shape('table').focus();
    await page.keyboard.press('Shift+F10');
    await action('layerForward').click();
    assert.deepEqual(await order(), ['back', 'table', 'sample', 'title']);
    const pptx = await savePresentation(page);
    await openOfficeBytes(page, 'pptx', pptx, true);
    assert.deepEqual(await order(), ['back', 'table', 'sample', 'title']);
    assert.deepEqual(await bounds(), enlarged);
    await canvas.click({ button: 'right', position: { x: 18, y: 18 } });
    assert.equal(await action('background').isVisible(), true);
    await page.keyboard.press('Escape');
    assert.equal(await menu.count(), 0);
    console.log('Desktop object dragging, all four resize edges, context menu and layer order survive saving');
  } finally { await page.close(); }
}

async function selectCommentRegion(page) {
  const comments = page.getByRole('button', { name: labels.editor.comments, exact: true });
  if (await comments.getAttribute('aria-expanded') === 'false') await comments.click();
  await page.getByRole('button', { name: labels.editor.areaComment, exact: true }).click();
}

async function savePresentation(page, trigger = labels.editor.save) {
  await page.getByRole('button', { name: trigger, exact: true }).click();
  return takeSavedPresentation(page);
}

async function takeSavedPresentation(page) {
  const bytes = await page.evaluate(() => {
    const { type, length } = JSON.parse(document.title.slice(7));
    if (type !== 'slideSave') throw new Error(document.title);
    const chunks = [];
    for (let offset = 0; offset < length; offset += 96 * 1024) chunks.push(window.getOfficeSlideSaveChunk(offset));
    window.ackOfficeSlideSave('');
    return chunks;
  });
  return Buffer.concat(bytes.map((chunk) => Buffer.from(chunk, 'base64')));
}

async function expectCommentInView(page) {
  await page.waitForFunction(() => {
    const { offsetLeft, offsetTop, width, height } = visualViewport;
    const form = document.getElementById('comment');
    const bounds = form.getBoundingClientRect();
    return !form.hidden && bounds.left >= offsetLeft && bounds.top >= offsetTop &&
      bounds.right <= offsetLeft + width && bounds.bottom <= offsetTop + height &&
      [...form.querySelectorAll('textarea, button:not([hidden]), input:not([hidden])')].every((control) => {
        const { left, top, right, bottom, height: controlHeight } = control.getBoundingClientRect();
        return controlHeight > 0 && left >= bounds.left && top >= bounds.top &&
          right <= bounds.right && bottom <= bounds.bottom;
      });
  }, undefined, { timeout: 2500 });
}

async function checkMouseHighlight(browser) {
  const page = await browser.newPage({ viewport: { width: 960, height: 700 } });
  await openOffice(page, 'pptx', { slides: [{ elements: [
    { id: 'back', type: 'shape', shape: 'rect', x: 2, y: 1, w: 7, h: 4, fill: 'accent' },
    { id: 'front', type: 'text', text: 'Front shape', x: 5, y: 2, w: 3, h: 1.5, rotate: 15 },
  ] }] });
  const slide = page.locator('.stage .slide');
  const back = slide.locator('[data-element=back]');
  const front = slide.locator('[data-element=front]');
  const outline = slide.locator('.slide-hover');
  async function expectOutlineAt(shape) {
    const highlight = await outline.boundingBox({ timeout: 2500 });
    const target = await shape.boundingBox();
    for (const key of ['x', 'y', 'width', 'height']) {
      assert.ok(Math.abs(highlight[key] - target[key]) < 0.5, `Highlight ${key} should match the hit shape`);
    }
  }

  await front.hover();
  assert.equal(await outline.isVisible(), false);
  await selectCommentRegion(page);
  await back.hover({ position: { x: 10, y: 10 } });
  await expectOutlineAt(back);
  await front.hover();
  await expectOutlineAt(front);
  await slide.hover({ position: { x: 8, y: 8 } });
  assert.equal(await outline.isVisible(), false);
  await front.hover();
  await page.mouse.move(0, 0);
  assert.equal(await outline.isVisible(), false);

  await front.hover();
  await page.mouse.down();
  assert.equal(await outline.isVisible(), false);
  await page.mouse.up();
  const note = page.getByRole('textbox', { name: labels.placeholder });
  await note.fill('This annotation belongs to the top shape');
  await page.getByRole('button', { name: labels.add }).click();
  assert.equal(await page.getByRole('button', { name: 'Slide 1 · Front shape' }).count(), 1);

  await selectCommentRegion(page);
  await front.hover();
  await page.mouse.down();
  const bounds = await slide.boundingBox();
  await page.mouse.move(bounds.x + bounds.width * .8, bounds.y + bounds.height * .8);
  assert.equal(await slide.locator('.slide-selection').isVisible(), true);
  assert.equal(await outline.isVisible(), false);
  await page.mouse.up();
  await page.getByRole('button', { name: labels.cancel }).click();
  await page.close();
}

async function checkSheetAnnotation(browser) {
  const page = await browser.newPage();
  await openOffice(page, 'xlsx', [{ name: 'Budget', rows: [['Cost', 5, 8], ['Sales', 6, 10]] }]);
  const first = page.locator('td[data-location="Budget!B1"]');
  const last = page.locator('td[data-location="Budget!C2"]');
  const range = page.locator('#cell-range');
  await first.hover();
  assert.equal(await page.locator('.cell-hover').count(), 0);
  await page.getByRole('button', { name: labels.annotate }).click();
  await first.hover();
  assert.equal(await first.evaluate((cell) => cell.classList.contains('cell-hover')), true);
  await page.mouse.down();
  await last.hover();
  assert.equal(await page.locator('.cell-hover').count(), 0);
  assert.equal(await range.innerText(), 'B1:C2');
  assert.equal(await first.getAttribute('data-edges'), 'top left ');
  assert.equal(await last.getAttribute('data-edges'), 'bottom right');
  assert.equal(await page.locator('td.selected').count(), 4);
  await page.mouse.up();
  await page.getByRole('button', { name: labels.cancel }).click();
  assert.equal(await page.locator('td.selected').count(), 0);
  assert.equal(await range.isVisible(), false);

  await last.click();
  await page.getByRole('textbox', { name: labels.placeholder }).fill('Check the value');
  await page.getByRole('button', { name: labels.add }).click();
  const { target } = await page.evaluate(() => JSON.parse(window.getOfficeAnnotation()));
  assert.equal(target.location, 'Budget!C2');
  await page.evaluate(() => window.ackOfficeAnnotation(true));
  assert.equal(await page.locator('td.selected').count(), 0);
  assert.equal(await range.isVisible(), false);
  await page.close();
}

async function checkWordAnnotation(browser) {
  const page = await browser.newPage({ viewport: { width: 440, height: 700 } });
  await openOffice(page, 'docx', [
    { text: 'The delivery team completed testing. The remaining work focuses on operational readiness.' },
    { text: 'Keep this second paragraph in view.' },
  ]);
  const selected = await page.evaluate(() => {
    const paragraphs = document.querySelectorAll('.word p');
    const range = document.createRange();
    range.setStart(paragraphs[0].querySelector('span').firstChild, 4);
    range.setEnd(paragraphs[1].querySelector('span').firstChild, 16);
    const selection = getSelection();
    selection.addRange(range);
    return { text: range.toString().trim(), excerpt: selection.toString().trim() };
  });
  await page.getByRole('button', { name: labels.annotate }).click();
  const note = page.getByRole('textbox', { name: labels.placeholder });
  assert.equal(await note.evaluate((node) => node === document.activeElement), true);
  await page.evaluate(() => getSelection().removeAllRanges());
  const highlight = await page.evaluate(() => {
    const [range] = CSS.highlights.get('office-annotation');
    return { text: range.toString().trim(), rectangles: range.getClientRects().length };
  });
  assert.equal(highlight.text, selected.text);
  assert.ok(highlight.rectangles > 1);
  assert.equal(await page.locator('#comment-excerpt').textContent(), selected.excerpt);
  await page.getByRole('button', { name: labels.cancel }).click();
  assert.equal(await page.evaluate(() => CSS.highlights.has('office-annotation')), false);
  assert.equal(await page.locator('#comment-excerpt').isVisible(), false);
  await page.close();
}

async function checkMobileInspector(browser) {
  const page = await browser.newPage({ viewport: { width: 360, height: 520 }, hasTouch: true, isMobile: true });
  await openOffice(page, 'pptx', { slides: [{ elements: Array.from({ length: 12 }, (_, index) => ({
    type: 'text', id: 'layer-' + (index + 1), text: 'Layer ' + (index + 1),
    x: 1, y: .4 + index * .55, w: 5, h: .42, fontSize: 22,
  })) }, { elements: [] }] });
  const panel = page.locator('.slide-editor-panel');
  const fields = panel.locator('.slide-editor-fields');
  const layerButton = panel.getByRole('button', { name: labels.editor.layers, exact: true });
  await page.locator('.stage [data-element="layer-1"]').tap();
  await page.getByRole('button', { name: labels.editor.format, exact: true }).tap();
  await panel.evaluate((node) => Promise.all(node.parentElement.getAnimations().map((animation) => animation.finished)));
  const originalScroll = await fields.evaluate((node) => { node.scrollTop = node.scrollHeight; return node.scrollTop; });
  assert.ok(originalScroll > 0);
  await layerButton.tap();
  const layers = panel.locator('.slide-layer-list');
  const firstLayer = layers.getByRole('button').first();
  const placement = await firstLayer.evaluate((row) => {
    const { x, y, width, height } = row.getBoundingClientRect();
    const scroller = row.closest('.slide-editor-fields');
    return { hittable: row.contains(document.elementFromPoint(x + width / 2, y + height / 2)), scroll: scroller.scrollTop };
  });
  assert.equal(placement.hittable, true, 'Layer list opened outside the visible fields: ' + JSON.stringify({ originalScroll, ...placement }));
  assert.equal(await panel.locator('h2').textContent(), labels.editor.layers);
  assert.equal(await fields.locator('details').count(), 0);
  assert.equal(await layers.getByRole('button').count(), 12);
  await fields.evaluate((node) => { node.scrollTop = node.scrollHeight; });
  assert.equal(await layers.getByRole('button').last().evaluate((row) => {
    const { x, y, width, height } = row.getBoundingClientRect();
    return row.contains(document.elementFromPoint(x + width / 2, y + height / 2));
  }), true);
  await fields.evaluate((node) => { node.scrollTop = 0; });
  await firstLayer.tap();
  assert.equal(await layers.count(), 0);
  assert.equal(await panel.locator('h2').textContent(), 'Layer 12');
  await layerButton.press('Enter');
  assert.equal(await layers.getByRole('button', { name: 'Layer 12' }).evaluate((row) => document.activeElement === row), true);
  await page.keyboard.press('Escape');
  assert.equal(await layerButton.getAttribute('aria-expanded'), 'false');
  assert.equal(await layerButton.evaluate((button) => document.activeElement === button), true);
  await layerButton.tap();
  await page.getByRole('button', { name: labels.next, exact: true }).tap();
  assert.equal(await layers.count(), 0);
  assert.equal(await layerButton.isVisible(), false);

  await page.setViewportSize({ width: 320, height: 520 });
  const fills = panel.getByRole('group', { name: labels.editor.fill, exact: true });
  const solid = fills.getByRole('button', { name: labels.editor.solid, exact: true });
  const gradient = fills.getByRole('button', { name: labels.editor.gradient, exact: true });
  const image = fills.getByRole('button', { name: labels.kinds.image, exact: true });
  assert.ok((await fills.boundingBox()).height <= 44);
  assert.equal(await solid.getAttribute('aria-pressed'), 'true');
  const palette = panel.locator('.slide-background-color');
  const layout = await palette.evaluate((node) => {
    const chip = node.querySelector('.slide-color-control').getBoundingClientRect();
    const swatches = [...node.querySelectorAll('.slide-color-swatch')];
    return swatches.map((swatch) => {
      const bounds = swatch.getBoundingClientRect();
      return bounds.left >= chip.right && bounds.top === chip.top && bounds.right <= node.getBoundingClientRect().right &&
        bounds.width >= 30 && getComputedStyle(swatch, '::before').borderRadius === '50%';
    });
  });
  assert.deepEqual(layout, [true, true, true, true, true]);
  const swatches = palette.locator('.slide-theme-palette');
  const picked = swatches.getByRole('button', { pressed: true });
  const original = await picked.getAttribute('aria-label');
  const alternative = await swatches.getByRole('button', { pressed: false }).first().getAttribute('aria-label');
  await swatches.getByRole('button', { name: alternative, exact: true }).tap();
  assert.equal(await picked.getAttribute('aria-label'), alternative);
  await panel.getByRole('button', { name: labels.editor.apply, exact: true }).tap();
  await panel.getByRole('button', { name: labels.editor.undo, exact: true }).tap();
  assert.equal(await picked.getAttribute('aria-label'), original);
  await gradient.tap();
  const preview = await panel.locator('.slide-gradient-sample').boundingBox();
  const stopColor = panel.getByRole('button', { name: labels.editor.color, exact: true });
  const colors = await stopColor.boundingBox();
  assert.ok(preview.x <= colors.x && preview.width >= colors.width && preview.y + preview.height <= colors.y);
  await stopColor.scrollIntoViewIfNeeded();
  const visibleColor = await stopColor.boundingBox();
  const fieldBox = await fields.boundingBox();
  assert.ok(visibleColor.y + visibleColor.height <= fieldBox.y + fieldBox.height);
  assert.equal(await stopColor.evaluate((button) => {
    const { x, y, width, height } = button.getBoundingClientRect();
    return button.contains(document.elementFromPoint(x + width / 2, y + height / 2));
  }), true);
  await image.tap();
  const picker = panel.getByRole('button', { name: labels.editor.chooseImage });
  const compose = panel.getByRole('button', { name: labels.editor.composeBackground });
  assert.equal(await panel.locator('.slide-background-sources button').evaluateAll(([pick, generate]) =>
    pick.getBoundingClientRect().y === generate.getBoundingClientRect().y), true);
  await compose.tap();
  const prompt = panel.getByRole('textbox', { name: labels.editor.imagePrompt });
  const send = panel.getByRole('button', { name: labels.editor.generate, exact: true });
  assert.equal(await send.isDisabled(), true);
  await prompt.fill('Keep this draft');
  await compose.tap();
  assert.equal(await prompt.isVisible(), false);
  await compose.tap();
  assert.equal(await prompt.inputValue(), 'Keep this draft');
  assert.equal(await send.isEnabled(), true);
  await picker.tap();
  assert.equal(JSON.parse((await page.title()).slice(7)).kind, 'pick');
  await page.evaluate(() => window.finishOfficeSlideAsset('', ''));
  assert.equal(await prompt.inputValue(), 'Keep this draft');
  await page.setViewportSize({ width: 366, height: 660 });
  await panel.evaluate(node => Promise.all(node.parentElement.getAnimations().map(animation => animation.finished)));
  await fields.evaluate(node => { node.scrollTop = 0; });
  for (const control of [image, picker, compose, send, panel.locator('.slide-save-button')]) {
    assert.equal(await control.evaluate(node => {
      const r = node.getBoundingClientRect();
      return node.contains(document.elementFromPoint(r.x + r.width / 2, r.y + r.height / 2));
    }), true, await control.getAttribute('aria-label') || await control.textContent());
  }
  await prompt.focus();
  await page.setViewportSize({ width: 366, height: 375 });
  await panel.evaluate(node => Promise.all(node.parentElement.getAnimations().map(animation => animation.finished)));
  assert.equal(await page.locator('.slide-navigation').isVisible(), false);
  assert.equal(await send.evaluate(node => {
    const r = node.getBoundingClientRect(), body = node.closest('.slide-editor-fields').getBoundingClientRect();
    return r.top >= body.top && r.bottom <= body.bottom;
  }), true);
  await page.setViewportSize({ width: 366, height: 660 });
  assert.equal(await image.evaluate((button) => getComputedStyle(button).webkitTapHighlightColor), 'rgba(0, 0, 0, 0)');
  const close = panel.getByRole('button', { name: labels.close, exact: true });
  const closeBounds = await close.boundingBox();
  await page.mouse.move(closeBounds.x + closeBounds.width / 2, closeBounds.y + closeBounds.height / 2);
  await page.mouse.down();
  const pressed = await close.evaluate((button) => ({ active: button.matches(':active'), shadow: getComputedStyle(button).boxShadow }));
  assert.equal(pressed.active, true);
  assert.notEqual(pressed.shadow, 'none');
  assert.doesNotMatch(pressed.shadow, /rgb(a)?\(23, 73, 180/);
  await page.mouse.up();
  await page.close();
}

async function checkSlideMotion(browser, touch) {
  const page = await browser.newPage({
    viewport: { width: touch ? 390 : 980, height: 680 }, hasTouch: touch, isMobile: touch,
    reducedMotion: 'no-preference',
  });
  await openOffice(page, 'pptx', [{ title: 'First page', body: ['Content'] }, { title: 'Second page' }]);

  const inspect = page.getByRole('button', { name: labels.editor.format, exact: true });
  const pages = page.getByRole('button', { name: new RegExp('^' + labels.thumbnails) });
  const panel = page.locator('.slide-editor-panel');
  const workbench = page.locator('.slide-workbench');
  const split = touch ? 'grid-template-rows' : 'grid-template-columns';
  const railTrack = page.locator(touch ? '.slide-rail' : '.deck');
  const tap = (button) => touch ? button.tap() : button.click();

  async function sample(button, target, property, dimension) {
    // Sample the actual transition at fixed times, independent of host frame rate.
    await target.evaluate((node, { property, dimension }) => {
      window.slideMotionSample = new Promise((resolve) => {
        document.addEventListener('click', () => requestAnimationFrame(() => {
          if (node.matches('details')) {
            const heights = [];
            const measure = () => {
              heights.push(node.getBoundingClientRect().height);
              if (heights.length < 14) requestAnimationFrame(measure);
              else resolve([heights[0], heights[3], heights.at(-1)]);
            };
            measure();
            return;
          }
          const animation = node.getAnimations().find((candidate) => property ?
            candidate.transitionProperty === property : !candidate.transitionProperty);
          if (!animation) { resolve(undefined); return; }
          const { duration } = animation.effect.getComputedTiming();
          animation.pause();
          const values = [0, duration / 3, duration].map((time) => {
            animation.currentTime = time;
            if (dimension) return (node.querySelector('.stage') || node).getBoundingClientRect()[dimension];
            return Number(getComputedStyle(node).opacity);
          });
          animation.finish();
          resolve(values);
        }), { once: true });
      });
    }, { property, dimension });
    await tap(button);
    const values = await page.evaluate(() => window.slideMotionSample);
    assert.ok(values, 'Missing transition on ' + target);
    assert.ok(values[1] > Math.min(values[0], values[2]) && values[1] < Math.max(values[0], values[2]),
      'No intermediate layout or opacity on ' + target + ': ' + values);
    return values;
  }

  const axis = touch ? 'height' : 'width';
  const open = await sample(inspect, workbench, split, axis);
  assert.ok(open[0] > open[2]);
  const layers = panel.getByRole('button', { name: labels.editor.layers, exact: true });
  if (touch) {
    const bigger = await sample(panel.getByRole('button', { name: labels.editor.expandPanel }), workbench, split, 'height');
    assert.ok(bigger[0] > bigger[2]);
    await sample(panel.getByRole('button', { name: labels.editor.collapsePanel }), workbench, split, 'height');
    await sample(layers, workbench, split, 'height');
    await sample(layers, workbench, split, 'height');
    const indicator = panel.locator('.slide-background-indicator');
    const gradient = panel.locator('.slide-background-kinds').getByRole('button', { name: labels.editor.gradient, exact: true });
    const selection = await sample(gradient, indicator, undefined, 'x');
    assert.ok(selection[0] < selection[2]);
    const image = panel.locator('.slide-background-kinds').getByRole('button', { name: labels.kinds.image, exact: true });
    await sample(image, panel.locator('.slide-background-fields'));
    const generate = panel.getByRole('button', { name: labels.editor.composeBackground });
    await sample(generate, panel.locator('.slide-background-prompt'));
    await tap(generate);
    assert.equal(await generate.getAttribute('aria-expanded'), 'false');
  } else await sample(layers, panel.locator('.slide-editor-fields'));
  await sample(panel.getByRole('button', { name: labels.close, exact: true }), workbench, split, axis);
  assert.equal(await panel.evaluate((node) => node.inert), true);

  const rail = page.locator('.slides');
  await sample(pages, railTrack, split, axis);
  assert.equal(await rail.evaluate((node) => node.inert), !touch);
  await sample(pages, railTrack, split, axis);
  assert.equal(await rail.evaluate((node) => node.inert), touch);

  const frame = page.locator('.stage .slide-frame');
  const next = page.getByRole('button', { name: labels.next, exact: true });
  await sample(next, frame);
  const previous = page.getByRole('button', { name: labels.previous, exact: true });
  await previous.press('Enter');
  assert.equal(await frame.evaluate((node) => node.getAnimations().length), 0);

  const clickAt = touch ? page.touchscreen.tap.bind(page.touchscreen) : page.mouse.click.bind(page.mouse);
  for (let attempt = 0; attempt < 2; attempt++) {
    const bounds = await inspect.boundingBox();
    await clickAt(bounds.x + bounds.width / 2, bounds.y + bounds.height / 2);
  }
  assert.equal(await inspect.getAttribute('aria-expanded'), 'false');
  assert.equal(await panel.evaluate((node) => node.inert), true);

  await page.emulateMedia({ reducedMotion: 'reduce' });
  await page.waitForFunction(() => !document.querySelector('.slide-workbench').getAnimations({ subtree: true })
    .some((animation) => animation.id === 'ppt-layout'));
  await tap(inspect);
  assert.equal(await workbench.evaluate((node) => node.getAnimations({ subtree: true })
    .filter((animation) => !['background-color', 'visibility'].includes(animation.transitionProperty)).length), 0);
  assert.equal(await panel.evaluate((node) => node.inert), false);
  await page.close();
}

async function checkSlideOrder(browser, width, touch = false) {
  const viewport = { width, height: 800 };
  const page = await browser.newPage({ viewport, hasTouch: touch, isMobile: touch });
  await openOffice(page, 'pptx', ['North', 'East', 'South'].map((title) => ({ title, body: [] })));
  const rail = page.getByRole('navigation', { name: labels.thumbnails });
  const button = (name) => page.getByRole('button', { name, exact: true });
  const deck = page.locator('.stage .slide');
  const order = (view) => view.locator('.thumbnail-strip button').evaluateAll((nodes) =>
    nodes.map((node) => node.querySelector('.slide .shape').textContent.trim()));
  const earlier = button(labels.editor.moveSlideEarlier);
  const later = button(labels.editor.moveSlideLater);
  if (width <= 760) await button(labels.thumbnails + ' · 1 / 3').tap();
  assert.equal(await earlier.isDisabled(), true);
  const railBox = await rail.boundingBox();
  assert.ok(railBox.x >= 0 && railBox.x + railBox.width <= viewport.width + 1, 'Thumbnail rail must fit the visible viewport');
  for (const control of [earlier, later, button(labels.afterPage.replace('{0}', 1))]) {
    const bounds = await control.boundingBox();
    assert.ok(bounds.x >= railBox.x && bounds.x + bounds.width <= railBox.x + railBox.width);
  }
  await rail.getByRole('button', { name: 'Slide 2', exact: true }).click();
  await button(labels.editor.comments).click();
  const input = page.getByRole('textbox', { name: labels.editor.pageCommentPrompt });
  const check = button(labels.editor.keepPageComment);
  await input.fill('  ');
  assert.equal(await check.isDisabled(), true);
  await input.fill('Keep this comment on East.');
  await button(labels.next).click();
  assert.equal(await input.inputValue(), '');
  await button(labels.previous).click();
  assert.equal(await input.inputValue(), 'Keep this comment on East.');
  assert.equal(await page.locator('#comment').isVisible(), false);
  await check.click();
  assert.equal(await input.inputValue(), '');
  assert.equal(await check.isDisabled(), true);
  if (touch) await later.tap();
  else await later.press('Enter');
  assert.deepEqual(await order(page), ['North', 'South', 'East']);
  assert.equal(await deck.getAttribute('aria-label'), 'Slide 3');
  assert.equal(await deck.locator('.shape').first().innerText(), 'East');
  assert.equal(await later.isDisabled(), true);
  if (!touch) assert.equal(await rail.getByRole('button', { name: 'Slide 3', exact: true })
    .evaluate((node) => document.activeElement === node), true);
  assert.deepEqual(await page.locator('.slide-editor-comment p').allTextContents(), ['Keep this comment on East.']);

  await button(labels.editor.undo).click();
  assert.deepEqual(await order(page), ['North', 'East', 'South']);
  assert.equal(await deck.getAttribute('aria-label'), 'Slide 2');
  await button(labels.editor.redo).click();
  assert.deepEqual(await order(page), ['North', 'South', 'East']);
  await earlier.click();
  await earlier.click();
  assert.deepEqual(await order(page), ['East', 'North', 'South']);
  assert.equal(await earlier.isDisabled(), true);
  await rail.getByRole('button', { name: 'Slide 2', exact: true }).click();
  assert.equal(await deck.locator('.shape').first().innerText(), 'North');

  const file = await savePresentation(page);
  const reopened = await browser.newPage({ viewport });
  await openOfficeBytes(reopened, 'pptx', file);
  assert.deepEqual(await order(reopened), ['East', 'North', 'South']);
  await reopened.getByRole('button', { name: labels.editor.comments, exact: true }).click();
  assert.deepEqual(await reopened.locator('.slide-editor-comment p').allTextContents(), ['Keep this comment on East.']);
  await reopened.getByRole('button', { name: labels.next, exact: true }).click();
  assert.equal(await reopened.locator('.slide-editor-comment p').count(), 0);
  await reopened.close();
  await page.close();
}

async function checkInserts(browser, width) {
  const narrow = width <= 600;
  const page = await browser.newPage({ viewport: {width, height: 750}, hasTouch: narrow, isMobile: narrow });
  await openOffice(page, 'pptx', {slides: [{elements:[]}, {elements:[
    {type:'table', id:'costs', x:1, y:1, w:4, h:2, rows:[['Plan','Cost'],['East',12]]}
  ]}]});
  const railOpen = width > 760;
  assert.equal(await page.locator('#slide-thumbnails').isVisible(), railOpen);
  if (railOpen) await page.locator('#slide-thumbnails button').nth(1).click();
  else await page.getByRole('button', {name:'Next', exact:true}).click();
  const dock = await page.locator('.creation-tools').boundingBox();
  const annotate = await page.locator('.slide-editor-tools').boundingBox();
  assert.ok(Math.abs(dock.height - annotate.height) <= 1 && Math.abs(dock.y - annotate.y) <= 1);
  assert.equal(await page.locator('.stage .slide-table td').last().innerText(), '12');
  const insert = page.getByRole('button', {name:labels.insert, exact:true});
  await insert.focus();
  await page.keyboard.press('Enter');
  await page.keyboard.press('ArrowRight');
  assert.equal(await page.locator(':focus').innerText(), labels.kinds.bar);
  await page.keyboard.press('ArrowDown');
  assert.equal(await page.locator(':focus').innerText(), labels.kinds.lineChart);
  await page.keyboard.press('Escape');
  assert.equal(await page.locator(':focus').innerText(), labels.kinds.chart);
  await page.keyboard.press('Escape');
  assert.equal(await insert.evaluate(node => node === document.activeElement), true);
  await insert.click();
  const picker = page.getByRole('dialog', {name:labels.insert});
  const shape = picker.getByRole('button', {name:labels.kinds.shape, exact:true});
  await shape.click();
  const branch = await picker.locator('.insert-presets').boundingBox();
  if (width > 500) {
    const parent = await shape.boundingBox();
    const firstChoice = await picker.getByRole('button', {name:labels.kinds.rect, exact:true}).boundingBox();
    assert.ok(branch.x > parent.x + parent.width && Math.abs(firstChoice.y - parent.y) < 2);
    assert.ok(branch.x + branch.width <= width - 7);
  } else {
    assert.equal(await picker.locator('.insert-types').isVisible(), false);
  }
  await picker.getByRole('button', {name:labels.kinds.ellipse, exact:true}).click();
  const ellipse = await page.locator('.insert-draft').boundingBox();
  assert.ok(Math.abs(ellipse.width - ellipse.height) < 2);
  await page.getByRole('button', {name:labels.cancel}).click();
  const artwork = page.locator('.stage .slide');
  const paper = await artwork.evaluate(node => getComputedStyle(node).backgroundColor);
  await page.evaluate(() => window.updateSlideTheme(true, ['#a2d8b9','#143528','#244a3a','#cdebd9']));
  assert.equal(await insert.evaluate(node => getComputedStyle(node).getPropertyValue('--accent').trim()), '#a2d8b9');
  assert.equal(await artwork.evaluate(node => getComputedStyle(node).backgroundColor), paper);
  async function pick(value) {
    const [kind, preset] = value.split(':');
    if (['slide', 'text', 'image'].includes(kind)) {
      await page.locator('.creation-tools').getByRole('button', {name:labels.kinds[kind], exact:true}).click();
      return;
    }
    await insert.click();
    const picker = page.getByRole('dialog', {name:labels.insert});
    await picker.getByRole('button', {name:labels.kinds[kind], exact:true}).click();
    if (preset) {
      const key = kind === 'chart' && preset === 'line' ? 'lineChart' : preset;
      await picker.getByRole('button', {name:labels.kinds[key],exact:true}).click();
    }
  }
  const area = page.locator('.stage .slide');
  const note = page.getByRole('textbox', {name:labels.placeholder});
  const marks = [];
  for (const value of ['chart:line','shape:rightArrow','table']) {
    await pick(value);
    await note.fill('Use the prior quarter for ' + value);
    if (narrow) {
      await page.waitForFunction(() => document.querySelector('.stage .slide-frame').getBoundingClientRect().bottom <=
        document.querySelector('#comment').getBoundingClientRect().top);
    }
    if (!narrow) {
      const formBox = await page.locator('#comment').boundingBox();
      const stage = await page.locator('.stage').boundingBox();
      assert.ok(formBox.x >= stage.x && formBox.y >= stage.y);
    }
    if (value === 'table') {
      await page.getByRole('button', {name:labels.place}).click();
      const rect = await area.boundingBox();
      if (narrow) await page.touchscreen.tap(rect.x + rect.width * .75, rect.y + rect.height * .86);
      else {
        await page.mouse.move(rect.x + rect.width * .6, rect.y + rect.height * .72);
        await page.mouse.down();
        await page.mouse.move(rect.x + rect.width * .9, rect.y + rect.height * .94, {steps:4});
        await page.mouse.up();
      }
      assert.equal(await note.inputValue(), 'Use the prior quarter for table');
      assert.equal(await area.locator('.request-outline').isVisible(), true);
    }
    if (narrow && value === 'shape:rightArrow') {
      await page.setViewportSize({ width, height: 290 });
      await expectCommentInView(page);
      await page.setViewportSize({ width, height: 750 });
    }
    await page.getByRole('button', {name:labels.toDraft}).click();
    const {target,comment} = await page.evaluate(() => JSON.parse(window.getOfficeAnnotation()));
    const [type, preset] = value.split(':');
    assert.equal(target.slide, 2);
    assert.equal(target.insert.type, type);
    assert.equal(target.insert.preset, preset);
    if (type === 'table') assert.ok(target.bounds.x >= .4 - .01 && target.bounds.y > (narrow ? .62 : .3));
    marks.push({...target, label:target.location, comment, number:marks.length + 1});
    await page.evaluate((items) => { window.ackOfficeAnnotation(true); window.updateOfficeAnnotations(items); }, marks);
  }
  const byType = Object.fromEntries(marks.map(mark => [mark.insert.type, mark.bounds]));
  assert.ok(byType.chart.h > byType.shape.h);
  const duplicate = {...marks[1], number:7, comment:'Use the smaller arrow'};
  await page.evaluate(items => window.updateOfficeAnnotations(items), [...marks,duplicate]);
  const pins = page.locator('.stage-mark');
  const pinCount = await pins.count();
  assert.ok(pinCount >= 3);
  await pins.filter({hasText:'2 +1'}).click();
  assert.equal(await page.locator('#saved-marks p').count(), 2);
  assert.equal(await page.locator('#saved-marks p').first().textContent(), 'Use the prior quarter for shape:rightArrow');
  await page.getByRole('button', {name:'Close'}).click();
  await pick('image');
  const { type: assetType, kind: assetKind } = JSON.parse((await page.title()).slice(7));
  assert.equal(assetType, 'slideAsset');
  assert.equal(assetKind, 'pick');
  await page.evaluate(() => window.finishOfficeSlideAsset('', ''));
  assert.equal(await page.locator('#comment').isVisible(), false);
  await pick('chart:bar');
  const initialBounds = await area.locator('.insert-draft').evaluate(node => ({
    x: parseFloat(node.style.left)/100, w: parseFloat(node.style.width)/100, h: parseFloat(node.style.height)/100
  }));
  await page.getByRole('button', {name:labels.place}).click();
  await page.keyboard.press('Shift+ArrowRight');
  await page.keyboard.press('Escape');
  const outline = area.locator('.insert-draft');
  assert.equal(await outline.locator('.draft-bar i').count(), 8);
  assert.equal(await outline.evaluate(node => parseFloat(node.style.width)/100), initialBounds.w);
  const initial = await outline.boundingBox();
  const corner = await outline.locator('[data-corner=se]').boundingBox();
  const slideRect = await area.boundingBox();
  async function dragBy(x, y, dx, dy) {
    if (narrow) {
      const session = await page.context().newCDPSession(page);
      for (const [type, points] of [['touchStart', [{x,y}]], ['touchMove', [{x:x+dx,y:y+dy}]], ['touchEnd', []]]) {
        await session.send('Input.dispatchTouchEvent', {type, touchPoints:points});
      }
      await session.detach();
    } else {
      await page.mouse.move(x,y);
      await page.mouse.down();
      await page.mouse.move(x+dx,y+dy,{steps:5});
      await page.mouse.up();
    }
  }
  await dragBy(corner.x + corner.width / 2, corner.y + corner.height / 2, -slideRect.width * .07, -slideRect.height * .07);
  await dragBy(initial.x + initial.width / 2, initial.y + initial.height / 2, -slideRect.width * .04, 0);
  const grip = outline.locator('.draft-move');
  async function dragGrip(dx, dy) {
    const centre = await grip.evaluate(node => {
      const rect = node.getBoundingClientRect();
      const x = rect.left + rect.width / 2, y = rect.top + rect.height / 2;
      if (!node.contains(document.elementFromPoint(x, y))) throw new Error('Move handle is covered');
      return {x, y};
    });
    await dragBy(centre.x, centre.y, dx, dy);
  }
  const resized = await outline.boundingBox();
  const beforeDrag = await area.boundingBox();
  await dragGrip(0, beforeDrag.y + beforeDrag.height - resized.y - resized.height + 3);
  const atBottom = await outline.boundingBox();
  const afterDrag = await area.boundingBox();
  assert.ok(Math.abs(atBottom.y + atBottom.height - afterDrag.y - afterDrag.height) < 2);
  const flipped = await grip.boundingBox();
  assert.ok(flipped.y + flipped.height <= atBottom.y + 2);
  await dragGrip(slideRect.width * .04, -slideRect.height * .15);
  await note.fill('Compare channels');
  await page.getByRole('button', {name:labels.toDraft}).click();
  const updated = await page.evaluate(() => JSON.parse(window.getOfficeAnnotation()).target);
  assert.ok(Math.abs(updated.bounds.w - (initialBounds.w - .07)) < .02 && Math.abs(updated.bounds.h - (initialBounds.h - .07)) < .02);
  assert.ok(Math.abs(updated.bounds.x - initialBounds.x) < .02 && Math.abs(updated.bounds.y + updated.bounds.h - .85) < .02);
  await page.evaluate(() => window.ackOfficeAnnotation(true));
  assert.equal(await area.locator('.request-outline').count(), 0);
  assert.equal(await pins.count(), pinCount);
  const pages = page.getByRole('button', {name:labels.thumbnails + ' · 2 / 2'});
  if (await pages.getAttribute('aria-expanded') === 'false') await pages.click();
  await page.getByRole('button', {name:labels.afterPage.replace('{0}', 2),exact:true}).click();
  assert.equal(await area.getAttribute('aria-label'), 'Slide 3');
  assert.equal(await area.locator('.shape').count(), 0);
  await pick('text');
  await page.keyboard.insertText('New text');
  await page.keyboard.press('Control+A');
  const textTools = page.locator('.slide-text-tools');
  await textTools.getByRole('button', { name:labels.editor.textStyle }).click();
  assert.equal(await textTools.getByRole('combobox', { name:labels.editor.font }).isVisible(), true);
  const bounds = await textTools.boundingBox();
  assert.ok(bounds.x >= 0 && bounds.x + bounds.width <= width && bounds.y >= 0 && bounds.y + bounds.height <= 750);
  await textTools.getByRole('combobox', { name:labels.editor.font }).selectOption('Arial');
  await page.locator('.creation-tools').getByRole('button', { name: labels.kinds.text }).focus();
  assert.equal(await area.locator('.shape').innerText(), 'New text');
  await page.close();
}

async function checkContextFormatting(browser) {
  const page = await browser.newPage({ viewport: { width: 1080, height: 720 } });
  await openOffice(page, 'pptx', { slides: [{ elements: [
    { id:'heading', type:'text', text:'Edit these words\nKeep this paragraph', x:1, y:1, w:9, h:2, fontSize:24 },
    { id:'callout', type:'shape', shape:'ellipse', x:2, y:4, w:5, h:2, fill:'DDDDDD' },
  ] }] });
  const inline = page.locator('.slide-text-tools');
  const canvas = page.locator('.stage .slide');
  const heading = canvas.locator('[data-element=heading]');
  const shape = canvas.locator('[data-element=callout]');
  const quick = page.locator('.slide-selection-tools');
  const panel = page.locator('.slide-editor-panel');
  const button = (parent, key) => parent.getByRole('button', { name: labels.editor[key], exact: true });
  async function chooseColor(parent, key, value) {
    await button(parent, key).click();
    const request = JSON.parse((await page.title()).slice(7));
    assert.equal(request.type, 'slideColor');
    assert.equal(request.label, labels.editor[key]);
    await page.evaluate((color) => window.finishOfficeSlideColor(color), value);
  }

  await heading.locator('p').first().dblclick();
  await heading.locator('p span').first().evaluate((node) => getSelection().setBaseAndExtent(node.firstChild, 0, node.firstChild, 4));
  await button(inline, 'textStyle').click();
  const inlineFont = inline.getByRole('combobox', { name: labels.editor.font });
  const presetFonts = await inlineFont.locator('option:enabled').allTextContents();
  await inlineFont.selectOption('Georgia');
  await button(inline, 'bold').click();
  await button(inline, 'italic').click();
  await button(inline, 'strike').click();
  await chooseColor(inline, 'textColor', '#ad362d');
  await button(inline, 'align').click();
  await button(inline, 'right').click();
  assert.equal(await heading.locator('p').first().evaluate((node) => node.style.textAlign), 'right');
  assert.equal(await heading.locator('p').last().evaluate((node) => node.style.textAlign), 'left');
  assert.equal(await page.evaluate(() => getSelection().toString()), 'Edit');
  await button(inline, 'moreFormat').click();
  await panel.waitFor({ state: 'visible' });
  const inspectorFont = panel.getByRole('combobox', { name: labels.editor.font, exact: true });
  const run = heading.locator('p span').first();
  assert.deepEqual((await inspectorFont.locator('option:enabled').allTextContents()).slice(0, presetFonts.length), presetFonts);
  assert.equal(await inspectorFont.inputValue(), 'Georgia');
  await inspectorFont.focus();
  await inspectorFont.selectOption('Arial');
  assert.equal(await inspectorFont.evaluate((input) => document.activeElement === input), true);
  assert.equal(await run.getAttribute('data-text-font'), 'Arial');
  assert.notEqual(await heading.locator('p span').nth(1).getAttribute('data-text-font'), 'Arial');
  const other = { label: labels.editor.customFont + '…' };
  await inspectorFont.selectOption(other);
  const customFont = panel.getByRole('textbox', { name: labels.editor.customFont, exact: true });
  assert.equal(await customFont.evaluate((input) => document.activeElement === input), true);
  await customFont.press('Escape');
  assert.equal(await customFont.isVisible(), false);
  assert.equal(await inspectorFont.inputValue(), 'Arial');
  await inspectorFont.selectOption(other);
  await customFont.fill('Trebuchet MS');
  await customFont.press('Enter');
  assert.equal(await inspectorFont.inputValue(), 'Trebuchet MS');
  assert.equal(await run.getAttribute('data-text-font'), 'Trebuchet MS');
  const sizeTrigger = panel.getByRole('button', { name: labels.editor.fontSize, exact: true });
  await sizeTrigger.press('Enter');
  const sizeAdjustment = page.getByRole('dialog', { name: labels.editor.fontSize });
  const sizeSlider = sizeAdjustment.getByRole('slider');
  assert.equal(await sizeSlider.evaluate((node) => document.activeElement === node), true);
  await sizeSlider.press('ArrowRight');
  await page.waitForFunction(() => document.querySelector('.stage [data-element=heading] span').dataset.textSize === '26');
  assert.equal(await heading.locator('p span').nth(1).getAttribute('data-text-size'), '24');
  await sizeSlider.press('Escape');
  await sizeAdjustment.waitFor({ state: 'hidden' });
  assert.equal(await run.getAttribute('data-text-size'), '24');
  assert.equal(await sizeTrigger.evaluate((node) => document.activeElement === node), true);
  const exactSize = panel.getByRole('spinbutton', { name: labels.editor.fontSize, exact: true });
  await exactSize.fill('36');
  await exactSize.press('Tab');
  assert.equal(await run.getAttribute('data-text-size'), '36');
  assert.equal(await heading.locator('p span').nth(1).getAttribute('data-text-size'), '24');
  const inspectorText = panel.getByRole('textbox', { name: labels.kinds.text, exact: true });
  assert.deepEqual(await inspectorText.evaluate((node) => [node.selectionStart, node.selectionEnd]), [0, 4]);
  await inspectorText.evaluate(node => { node.focus(); node.setSelectionRange(6, 9); node.dispatchEvent(new Event('select')); });
  assert.equal(await exactSize.inputValue(), '24');
  await inspectorText.evaluate(node => { node.setSelectionRange(7, 7); node.dispatchEvent(new Event('select')); });
  assert.equal(await exactSize.inputValue(), '');
  assert.equal(await inspectorFont.inputValue(), '');
  await page.getByRole('button', {name:labels.close, exact:true}).click();

  await shape.click();
  await button(quick, 'fill').click();
  await chooseColor(quick, 'fillColor', '#aaddcc');
  assert.equal(await shape.locator('ellipse').getAttribute('fill'), '#AADDCC');
  await button(quick, 'border').click();
  await chooseColor(quick, 'borderColor', '#236c5d');
  await quick.getByRole('combobox', { name:labels.editor.borderStyle }).selectOption('dash');
  assert.equal(await shape.locator('ellipse').getAttribute('stroke'), '#236C5D');
  assert.ok(await shape.locator('ellipse').evaluate((node) => node.style.strokeDasharray.length > 0));
  await button(quick, 'moreFormat').click();
  const border = panel.locator('details').filter({ has: page.getByText(labels.editor.border, { exact:true }) });
  await border.locator('summary').click();
  const borderWidth = border.getByRole('spinbutton', { name:labels.editor.width, exact:true });
  await borderWidth.fill('4');
  await borderWidth.press('Tab');
  await heading.click();
  const editor = panel.getByRole('textbox', { name: labels.kinds.text, exact: true });
  await editor.fill('Draft heading\nKeep this paragraph');
  assert.match(await heading.innerText(), /Draft heading/);
  await editor.evaluate((input) => {
    input.dispatchEvent(new CompositionEvent('compositionstart', { bubbles: true }));
    input.value = '中文标题\nKeep this paragraph';
    input.dispatchEvent(new InputEvent('input', { bubbles: true, isComposing: true }));
  });
  assert.match(await heading.innerText(), /Draft heading/);
  await editor.dispatchEvent('compositionend');
  assert.match(await heading.innerText(), /中文标题/);
  assert.equal(await editor.evaluate((input) => document.activeElement === input), true);
  await button(panel, 'undo').click();
  assert.deepEqual(await heading.locator('p').allTextContents(), ['Edit these words', 'Keep this paragraph']);
  const file = await savePresentation(page);
  const reopened = await browser.newPage({ viewport: { width:1080, height:720 } });
  await openOfficeBytes(reopened, 'pptx', file);
  const styled = reopened.locator('.stage [data-element=heading] p span').first();
  assert.equal(await styled.textContent(), 'Edit');
  assert.equal(await styled.getAttribute('data-text-font'), 'Trebuchet MS');
  assert.equal(await styled.getAttribute('data-text-color'), '#AD362D');
  for (const attr of ['bold','italic','strike']) assert.equal(await styled.getAttribute('data-text-' + attr), '');
  assert.equal(await styled.getAttribute('data-text-size'), '36');
  assert.deepEqual(await reopened.locator('.stage [data-element=heading] p').evaluateAll((nodes) => nodes.map((node) => node.style.textAlign)), ['right', 'left']);
  const ellipse = reopened.locator('.stage [data-element=callout] ellipse');
  assert.equal(await ellipse.getAttribute('fill'), '#AADDCC');
  assert.equal(await ellipse.getAttribute('stroke'), '#236C5D');
  assert.ok(parseFloat(await ellipse.evaluate((node) => node.style.strokeWidth)) > .4);
  assert.ok(await ellipse.evaluate((node) => node.style.strokeDasharray.length > 0));
  await reopened.close();
  await page.close();
}

async function checkWholeTextFormatting(browser) {
  const page = await browser.newPage({ viewport: { width: 390, height: 720 }, hasTouch: true });
  const { unzipSync, zipSync, strToU8, strFromU8 } = require('./office/node_modules/fflate');
  const pkg = unzipSync(Buffer.from(office.pptx({ slides: [{ elements: [
    { id:'box', type:'text', text:'First line\nSecond line', x:1, y:1, w:8, h:2, fontSize:20 },
    { id:'empty', type:'text', text:'EMPTY', x:1, y:4, w:8, h:2, fontSize:24 },
  ] }] })));
  const part = 'ppt/slides/slide1.xml';
  pkg[part] = strToU8(strFromU8(pkg[part]).replace(/<a:r>(?:(?!<\/a:r>)[\s\S])*?<a:t[^>]*>EMPTY<\/a:t><\/a:r>/,
    '<a:endParaRPr sz="2700" i="1"/>'));
  await openOfficeBytes(page, 'pptx', Buffer.from(zipSync(pkg)));
  const tools = page.locator('.slide-text-tools'), quick = page.locator('.slide-selection-tools');
  const box = page.locator('.stage [data-element=box]'), empty = page.locator('.stage [data-element=empty]');
  const button = (p, key) => p.getByRole('button', { name: labels.editor[key], exact:true });
  const size = p => p.getByRole('spinbutton', {name: labels.editor.fontSize, exact:true});
  const sizes = p => p.locator('span[data-text-size]').evaluateAll(nodes => nodes.map(n => n.dataset.textSize));
  await box.tap();
  await button(quick, 'textStyle').tap();
  await size(quick).fill('32');
  assert.deepEqual(await sizes(box), ['32','32']);
  await button(quick,'bold').tap();
  await quick.getByRole('combobox').selectOption('Georgia');
  await button(quick,'editText').tap();
  assert.equal(await page.evaluate(() => getSelection().isCollapsed), true);
  const text = box.locator('p span').first();
  await text.evaluate(n => getSelection().setBaseAndExtent(n.firstChild, 0, n.firstChild, 5));
  await page.waitForFunction(() => getSelection().toString() === 'First');
  await button(tools,'underline').tap();
  assert.deepEqual(await box.locator('[data-text-underline]').allTextContents(), ['First']);
  await page.keyboard.press('ArrowRight');
  await size(tools).fill('36');
  await size(tools).press('Enter');
  assert.equal(await page.evaluate(() => getSelection().isCollapsed), true);
  assert.deepEqual(await sizes(box), ['36','36','36']);
  assert.deepEqual(await box.locator('[data-text-underline]').allTextContents(), ['First']);
  await button(tools, 'align').tap();
  await button(tools, 'center').tap();
  assert.deepEqual(await box.locator('p').evaluateAll(ps => ps.map(p => p.style.textAlign)), ['center','center']);
  await empty.dblclick();
  assert.equal(await size(tools).inputValue(), '27');
  await size(tools).fill('42');
  await size(tools).press('Enter');
  await button(tools, 'textStyle').tap();
  await button(tools, 'bold').tap();
  await page.keyboard.insertText('空框首字');
  await page.keyboard.press('Control+Enter');
  assert.deepEqual(await sizes(empty), ['42']);
  assert.equal(await empty.locator('span[data-text-bold][data-text-italic]').textContent(), '空框首字');
  await page.getByRole('button', { name:labels.editor.format, exact:true }).click();
  const panel = page.locator('.slide-editor-panel');
  await button(panel,'undo').click();
  assert.equal(await empty.textContent(), '');
  await button(panel,'redo').click();
  assert.equal(await empty.locator('span[data-text-bold][data-text-italic]').textContent(), '空框首字');
  await page.setViewportSize({ width: 320, height: 720 });
  await box.tap();
  const inspectorFont = panel.getByRole('combobox', { name: labels.editor.font, exact: true });
  assert.equal(await inspectorFont.inputValue(), 'Georgia');
  await inspectorFont.selectOption('Arial');
  assert.equal(await box.locator('span[data-text-font="Arial"]').count(), 3);
  const controlsFit = await panel.locator('.slide-text-inspector').evaluate((card) => {
    const { left, right } = card.getBoundingClientRect();
    return [...card.querySelectorAll('.slide-text-appearance button, .slide-text-alignment button')].every((button) => {
      const bounds = button.getBoundingClientRect();
      return bounds.left >= left && bounds.right <= right && bounds.width >= 44 && bounds.height >= 44;
    });
  });
  assert.equal(controlsFit, true, 'Text formatting buttons should fit a narrow touch inspector');
  const bytes = await savePresentation(page);
  const reopened = await browser.newPage();
  await openOfficeBytes(reopened, 'pptx', bytes);
  assert.deepEqual(await sizes(reopened.locator('.stage [data-element=box]')), ['36','36','36']);
  assert.equal(await reopened.locator('.stage [data-element=box] span[data-text-font="Arial"]').count(), 3);
  assert.equal(await reopened.locator('.stage [data-element=empty] [data-text-size="42"][data-text-bold][data-text-italic]').textContent(), '空框首字');
  await reopened.close(); await page.close();
}

async function checkInlineTextAndDirectInserts(browser) {
  const page = await browser.newPage({ viewport: { width: 1040, height: 720 } });
  await openOffice(page, 'pptx', { slides: [{ elements: [
    { id:'title', type:'text', text:'Quarterly outlook\nSecond paragraph', x:1, y:1, w:8, h:2, fontSize:24 },
  ] }, { elements: [{ id:'original', type:'text', text:'Original second page', x:2, y:3, w:6, h:2 }] }] });
  const canvas = page.locator('.stage .slide');
  const title = canvas.locator('[data-element=title]');
  const live = page.locator('.slide-text-tools');
  const button = (name) => page.getByRole('button', { name, exact: true });
  await title.locator('p').first().dblclick();
  assert.equal(await title.getAttribute('contenteditable'), 'plaintext-only');
  await page.keyboard.press('Home');
  await page.keyboard.insertText('FY27 ');
  await page.keyboard.press('Shift+Home');
  const size = live.getByRole('spinbutton', { name: labels.editor.fontSize });
  await page.waitForFunction(() => document.querySelector('.slide-text-tools .slide-text-size').value === '24');
  assert.equal(await size.inputValue(), '24');
  await size.fill('36.5');
  assert.equal(await title.locator('span').first().getAttribute('data-text-size'), '36.5');
  assert.equal(await size.evaluate((input) => document.activeElement === input), true);
  await size.press('Enter');
  assert.equal(await page.evaluate(() => getSelection().toString()), 'FY27 ');
  await live.getByRole('button', { name: labels.editor.underline }).click();
  await live.getByRole('button', { name: labels.editor.link, exact: true }).click();
  const address = live.getByRole('textbox', { name: labels.editor.linkAddress });
  await address.fill('javascript:alert(1)');
  assert.equal(await live.locator('[role=status]').innerText(), labels.editor.invalidLink);
  const url = 'https://example.com/reports?q=one&year=27';
  await address.fill(url);
  assert.equal(await title.locator('[data-text-link]').getAttribute('data-text-link'), url);
  assert.equal(await address.evaluate((input) => document.activeElement === input), true);
  await address.press('Enter');
  await live.getByRole('button', { name: labels.editor.textColor, exact: true }).click();
  await page.evaluate(() => window.previewOfficeSlideColor('#D54C32'));
  assert.equal(await title.locator('[data-text-link]').getAttribute('data-text-color'), '#D54C32');
  await page.evaluate(() => window.previewOfficeSlideColor('#247658'));
  assert.equal(await title.locator('[data-text-link]').getAttribute('data-text-color'), '#247658');
  await page.evaluate(() => window.finishOfficeSlideColor(''));
  await page.keyboard.press('End');
  await page.keyboard.press('Enter');
  await page.keyboard.insertText('Inline line');
  assert.match(await title.innerText(), /Inline line/);
  const create = page.locator('.creation-tools');
  await create.getByRole('button', { name: labels.kinds.slide }).click();
  assert.equal(await canvas.getAttribute('aria-label'), 'Slide 2');
  assert.equal(await canvas.locator('.shape').count(), 0);
  await button(labels.editor.format).click();
  await button(labels.editor.undo).click();
  assert.equal(await canvas.getAttribute('aria-label'), 'Slide 1');
  assert.equal(await page.locator('.thumbnail-strip button').count(), 2);
  await button(labels.editor.redo).click();
  assert.equal(await canvas.getAttribute('aria-label'), 'Slide 2');
  await button(labels.close).click();
  await create.getByRole('button', { name: labels.kinds.text }).click();
  await page.keyboard.insertText('中文 and English');
  await button(labels.next).click();
  assert.equal(await canvas.locator('.shape').innerText(), 'Original second page');
  await button(labels.previous).click();
  assert.equal(await canvas.locator('.shape').innerText(), '中文 and English');
  await create.getByRole('button', { name: labels.kinds.image }).click();
  await button(labels.next).click();
  await page.evaluate(() => {
    window.appendOfficeSlideAsset('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jMI0AAAAASUVORK5CYII=');
    window.finishOfficeSlideAsset('image/png', '');
  });
  await page.locator('.thumbnail-strip button').nth(1).locator('img').waitFor({ state: 'attached' });
  assert.equal(await canvas.locator('img').count(), 0);
  await button(labels.previous).click();
  await canvas.locator('.shape:has(img)').click();
  await button(labels.editor.cropPicture).click();
  const cropLeft = page.getByRole('spinbutton', { name: labels.editor.left, exact: true });
  const cropAdjustment = page.getByRole('dialog', { name: labels.editor.left, exact: true });
  const cropSlider = cropAdjustment.getByRole('slider');
  const picture = canvas.locator('.shape img');
  const frame = canvas.locator('.shape:has(.slide-picture)');
  await canvas.locator('[data-cropping]').waitFor();
  await page.evaluate(() => Promise.all(document.getAnimations()
    .filter((a) => Number.isFinite(a.effect?.getComputedTiming().endTime)).map((a) => a.finished.catch(() => {}))));
  const originalFrame = await frame.boundingBox();
  const originalPicture = await picture.boundingBox();
  const near = (actual, expected) => assert.ok(Math.abs(actual - expected) < .75, `${actual} vs ${expected}`);
  async function checkLeftTrim(percent) {
    const box = await frame.boundingBox(), pixels = await picture.boundingBox();
    near(box.x, originalFrame.x + originalFrame.width * percent / 100);
    near(box.width, originalFrame.width * (1 - percent / 100));
    near(box.y, originalFrame.y);
    near(box.height, originalFrame.height);
    for (const key of ['x', 'y', 'width', 'height']) near(pixels[key], originalPicture[key]);
  }
  await page.getByRole('button', { name: labels.editor.left, exact: true }).click();
  await cropSlider.dispatchEvent('pointerdown', { pointerId: 1, isPrimary: true, button: 0 });
  await cropSlider.fill('20');
  await page.waitForFunction(() => document.querySelector('.stage .slide-picture img').style.left === '-25%');
  await checkLeftTrim(20);
  await cropSlider.dispatchEvent('pointercancel', { pointerId: 1, isPrimary: true });
  await page.waitForFunction(() => document.querySelector('.stage .slide-picture img').style.left === '0%');
  await checkLeftTrim(0);
  await cropAdjustment.getByRole('button', { name: labels.cancel }).click();
  await cropLeft.fill('10');
  await cropLeft.fill('20');
  await checkLeftTrim(20);
  assert.equal(await picture.evaluate((image) => image.style.left), '-25%');
  await button(labels.editor.undo).click();
  assert.equal(await picture.evaluate((image) => image.style.left), '0%');
  await checkLeftTrim(0);
  await button(labels.editor.redo).click();
  assert.equal(await picture.evaluate((image) => image.style.left), '-25%');
  await checkLeftTrim(20);
  async function dragHandle(handle, dx, dy) {
    const grip = canvas.locator(`.slide-crop-handle[data-handle="${handle}"]`);
    // Changing the crop or undoing it rebuilds the outline. Hover waits for the current handle to be stable and hittable.
    await grip.hover();
    const { x, y } = await grip.evaluate(node => {
      const rect = node.getBoundingClientRect();
      return { x: rect.left + rect.width / 2, y: rect.top + rect.height / 2 };
    });
    await page.mouse.down();
    await page.mouse.move(x + dx, y + dy, { steps: 4 }); await page.mouse.up();
  }
  await dragHandle('w', originalFrame.width * .2, 0);
  await checkLeftTrim(40);
  const beforePan = await frame.boundingBox();
  await dragHandle('pan', originalFrame.width * .1, 0);
  const afterPan = await frame.boundingBox(), panned = await picture.boundingBox();
  for (const key of ['x', 'y', 'width', 'height']) near(afterPan[key], beforePan[key]);
  near(panned.x, originalPicture.x + originalFrame.width * .1);
  near(panned.width, originalPicture.width);
  await button(labels.editor.undo).click();
  await button(labels.editor.undo).click();
  await checkLeftTrim(20);
  await dragHandle('ne', -originalFrame.width * .1, originalFrame.height * .15);
  const corner = await frame.boundingBox(), afterCorner = await picture.boundingBox();
  near(corner.x, originalFrame.x + originalFrame.width * .2);
  near(corner.y, originalFrame.y + originalFrame.height * .15);
  near(corner.width, originalFrame.width * .7);
  near(corner.y + corner.height, originalFrame.y + originalFrame.height);
  for (const key of ['x', 'y', 'width', 'height']) near(afterCorner[key], originalPicture[key]);
  await button(labels.editor.undo).click();
  for (const [fit, scale] of [[labels.editor.cover, 1], [labels.editor.contain, .8]]) {
    await button(fit).click();
    await page.waitForFunction((expected) => Math.abs(Number(document.querySelector('input[type="number"][aria-label="Align left"]')?.value) - expected) < .02,
      scale === 1 ? 10 : 0);
    const fitted = await frame.boundingBox(), pixels = await picture.boundingBox();
    near(fitted.width, originalFrame.width * .8);
    near(fitted.height, originalFrame.height);
    near(pixels.width, originalPicture.width * scale);
    near(pixels.height, originalPicture.height * scale);
    await button(labels.editor.undo).click();
  }
  await page.evaluate(() => {
    const decode = HTMLImageElement.prototype.decode;
    const queued = [];
    HTMLImageElement.prototype.decode = function () {
      return new Promise((resolve, reject) => queued.push(() => decode.call(this).then(resolve, reject)));
    };
    window.completeFitRequests = async () => {
      HTMLImageElement.prototype.decode = decode;
      for (const resume of queued) await resume();
    };
  });
  await button(labels.editor.cover).click();
  await button(labels.editor.contain).click();
  await page.evaluate(() => window.completeFitRequests());
  const latestPicture = await picture.boundingBox();
  near(latestPicture.width, originalPicture.width * .8);
  await button(labels.editor.undo).click();
  await checkLeftTrim(20);
  await button(labels.editor.stretch).click();
  await checkLeftTrim(0);
  await button(labels.editor.undo).click();
  await checkLeftTrim(20);
  const savedFrame = await frame.evaluate((node) => [node.style.left, node.style.top, node.style.width, node.style.height]);
  const file = await savePresentation(page);
  const reopened = await browser.newPage({ viewport: { width: 1040, height: 720 } });
  await openOfficeBytes(reopened, 'pptx', file);
  const result = reopened.locator('.stage [data-element=title]');
  assert.deepEqual(await result.locator('p').allTextContents(), ['FY27 Quarterly outlook', 'Inline line', 'Second paragraph']);
  assert.deepEqual(await result.locator('p').first().locator('span').allTextContents(), ['FY27 ', 'Quarterly outlook']);
  assert.equal(await result.locator('[data-text-underline]').getAttribute('data-text-size'), '36.5');
  assert.equal(await result.locator('[data-text-link]').getAttribute('data-text-link'), url);
  assert.equal(await result.locator('[data-text-link]').getAttribute('data-text-color'), '#247658');
  await reopened.getByRole('button', {name:labels.next,exact:true}).click();
  assert.equal(await reopened.locator('.stage [data-element^=tinybot-text]').innerText(), '中文 and English');
  assert.equal(await reopened.locator('.stage img').count(), 1);
  assert.deepEqual(await reopened.locator('.stage .shape:has(img)').evaluate((node) =>
    [node.style.left, node.style.top, node.style.width, node.style.height]), savedFrame);
  assert.equal(await reopened.locator('.stage img').evaluate(async (image) => {
    await image.decode();
    return image.naturalWidth;
  }), 1);
  assert.equal(await reopened.locator('.stage img').evaluate((image) => image.style.left), '-25%');
  await reopened.close();
  await page.close();
}

async function checkPresentationEdits(browser) {
  const page = await browser.newPage({ viewport: { width: 1050, height: 750 } });
  await openOffice(page, 'pptx', { slides: [{ elements: [
    { id: 'summary', type: 'text', text: 'Sales outlook', x: 1, y: 1, w: 8, h: 1, fontSize: 24 },
    { id: 'trend', type: 'chart', chart: 'bar', x: 2, y: 3, w: 5, h: 3,
      categories: ['Q1', 'Q2'], series: [{ name: 'Sales', values: [5, 12] }] },
  ] }, { elements: [] }] });
  const button = (name) => page.getByRole('button', { name, exact: true });
  const slide = page.locator('.stage .slide');
  const title = slide.locator('[data-element="summary"]');
  const trend = slide.locator('[data-element="trend"]');
  await title.click();
  assert.equal(await page.locator('.slide-selection-tools').isVisible(), true);
  await button(labels.editor.moreFormat).click();
  assert.equal(await page.locator('.slide-selection-tools').isVisible(), false);
  const text = page.locator('.slide-editor-panel textarea');
  await text.evaluate((node) => {
    node.focus();
    node.setSelectionRange(0, 5);
    node.dispatchEvent(new Event('select'));
  });
  const size = page.getByRole('spinbutton', { name: labels.editor.fontSize });
  await size.fill('36');
  await size.press('Tab');
  assert.deepEqual(await title.locator('span').allTextContents(), ['Sales', ' outlook'],
    await page.locator('.slide-editor-status').textContent());
  const fontSizes = () => title.locator('span').evaluateAll((nodes) => nodes.map((node) => parseFloat(getComputedStyle(node).fontSize)));
  const [larger, regular] = await fontSizes();
  assert.ok(larger > regular);
  await button(labels.editor.undo).click();
  assert.deepEqual(await title.locator('span').allTextContents(), ['Sales outlook']);
  await button(labels.editor.redo).click();
  assert.deepEqual(await fontSizes(), [larger, regular]);

  await trend.click();
  await button(labels.editor.addComment).click();
  await page.getByRole('textbox', { name: labels.placeholder }).fill('Label the second bar.');
  await button(labels.add).click();
  const comments = page.locator('.slide-editor-comment p');
  assert.deepEqual(await comments.allTextContents(), ['Label the second bar.']);
  assert.equal(await page.locator('.slide-editor-panel select').count(), 0);
  // Even with a chart selected the inline field belongs to the current slide.
  await page.getByRole('textbox', { name: labels.editor.pageCommentPrompt }).fill('Page overview.');
  await button(labels.editor.keepPageComment).click();
  assert.deepEqual(await comments.allTextContents(), ['Label the second bar.', 'Page overview.']);
  await page.locator('.slide-editor-comment').last().getByRole('button', { name: labels.editor.edit }).click();
  const commentEdit = page.locator('.slide-editor-comment').getByRole('textbox', { name: labels.editor.edit });
  await commentEdit.fill('Updated overview.');
  await commentEdit.press('Tab');
  assert.deepEqual(await comments.allTextContents(), ['Label the second bar.', 'Updated overview.']);
  const edited = page.locator('.slide-editor-comment').last();
  await edited.getByRole('button', { name: labels.editor.resolve }).click();
  assert.equal(await edited.getAttribute('data-resolved'), '', 'Resolve must act on the latest comment after editing');
  await button(labels.editor.undo).click();
  assert.deepEqual(await comments.allTextContents(), ['Label the second bar.', 'Updated overview.']);
  await button(labels.editor.undo).click();
  assert.deepEqual(await comments.allTextContents(), ['Label the second bar.', 'Page overview.']);
  await trend.click();
  assert.deepEqual(await comments.allTextContents(), ['Label the second bar.']);
  await button(labels.next).click();
  assert.equal(await comments.count(), 0);
  await button(labels.previous).click();
  await trend.click();
  await button(labels.editor.format).click();

  const adjustX = page.getByRole('dialog', { name: labels.editor.x, exact: true });
  const range = adjustX.getByRole('slider');
  const precision = page.getByRole('spinbutton', { name: labels.editor.x, exact: true });
  assert.equal(await precision.inputValue(), '2');
  const oldPosition = (await trend.boundingBox()).x;
  await page.getByRole('button', { name: labels.editor.x, exact: true }).click();
  const card = page.locator('.slide-number-card');
  assert.ok((await card.boundingBox()).x > (await slide.boundingBox()).x + (await slide.boundingBox()).width);
  assert.equal(await adjustX.locator('.slide-number-veil').evaluate((el) =>
    getComputedStyle(el).backdropFilter === (matchMedia('(prefers-reduced-transparency: reduce)').matches ? 'none' : 'blur(4px)') &&
    getComputedStyle(el).clipPath.startsWith('polygon(evenodd,')), true);
  const track = await range.boundingBox();
  await page.mouse.move(track.x + track.width * .2, track.y + track.height / 2);
  await page.mouse.down();
  await page.mouse.move(track.x + track.width * .45, track.y + track.height / 2, { steps: 4 });
  await page.waitForFunction((left) => document.querySelector('.stage [data-element="trend"]').getBoundingClientRect().x > left, oldPosition);
  assert.ok((await trend.boundingBox()).x > oldPosition);
  await page.mouse.up();
  await adjustX.getByRole('button', { name: labels.editor.apply, exact: true }).click();
  assert.ok(Number(await precision.inputValue()) > 2);
  await button(labels.editor.undo).click();
  assert.equal(await precision.inputValue(), '2');
  await precision.fill('2.13');
  await precision.press('Enter');
  assert.equal(await precision.inputValue(), '2.13');
  const before = await trend.boundingBox();
  const move = await slide.locator('.slide-edit-move').boundingBox();
  await page.mouse.move(move.x + move.width / 2, move.y + move.height / 2);
  await page.mouse.down();
  await page.mouse.move(move.x + move.width / 2 + 40, move.y + move.height / 2 - 20, { steps: 4 });
  await page.mouse.up();
  const after = await trend.boundingBox();
  assert.ok(after.x > before.x + 35 && after.y < before.y - 15);
  const corner = await slide.locator('.slide-resize-corner[data-corner="se"]').boundingBox();
  const cornerX = corner.x + corner.width / 2, cornerY = corner.y + corner.height / 2;
  await page.mouse.move(cornerX, cornerY);
  await page.mouse.down();
  await page.mouse.move(cornerX + 30, cornerY + 20, { steps: 4 });
  await page.mouse.up();
  const resized = await trend.boundingBox();
  assert.ok(Math.abs(resized.x - after.x) < 1 && Math.abs(resized.y - after.y) < 1);
  assert.ok(resized.width > after.width + 25 && resized.height > after.height + 15);

  await button(labels.editor.background).click();
  const fill = page.getByRole('group', { name: labels.editor.fill, exact: true });
  await fill.getByRole('button', { name: labels.kinds.image, exact: true }).click();
  await button(labels.editor.composeBackground).click();
  await page.getByRole('textbox', { name: labels.editor.imagePrompt }).fill('An understated background');
  await button(labels.editor.generate).click();
  const request = JSON.parse((await page.title()).slice(7));
  assert.equal(request.kind, 'generate');
  assert.equal(request.prompt, 'An understated background');
  assert.ok(request.aspect > 1);
  await page.evaluate(() => {
    window.appendOfficeSlideAsset('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jMI0AAAAASUVORK5CYII=');
    window.finishOfficeSlideAsset('image/png', '');
  });
  await button(labels.editor.apply).click();
  await button(labels.next).click();
  await page.locator('.thumbnail-strip button').first().locator('.slide-picture img').waitFor({ state: 'attached' });
  assert.equal(await slide.locator(':scope > .slide-picture').count(), 0);
  await button(labels.editor.color).click();
  const colorRequest = JSON.parse((await page.title()).slice(7));
  assert.equal(colorRequest.type, 'slideColor');
  const oldColor = await slide.evaluate((node) => node.style.backgroundColor);
  await page.evaluate(() => window.previewOfficeSlideColor('#204060'));
  assert.equal(await slide.evaluate((node) => node.style.backgroundColor), 'rgb(32, 64, 96)');
  await page.evaluate(() => window.previewOfficeSlideColor('#749EC4'));
  assert.equal(await slide.evaluate((node) => node.style.backgroundColor), 'rgb(116, 158, 196)');
  await page.evaluate(() => window.finishOfficeSlideColor(''));
  await button(labels.editor.apply).click();
  await button(labels.editor.undo).click();
  assert.equal(await slide.evaluate((node) => node.style.backgroundColor), oldColor);
  await button(labels.editor.redo).click();
  await button(labels.editor.color).click();
  await page.evaluate(() => window.finishOfficeSlideColor(''));
  assert.equal(await slide.evaluate((node) => node.style.backgroundColor), 'rgb(116, 158, 196)');
  await fill.getByRole('button', { name: labels.editor.gradient, exact: true }).click();
  assert.match(await slide.evaluate((node) => node.style.backgroundImage), /linear-gradient/);
  await button(labels.editor.apply).click();
  const angle = page.getByRole('spinbutton', { name: labels.editor.angle, exact: true });
  await angle.fill('30');
  await angle.fill('45');
  assert.match(await slide.evaluate((node) => node.style.backgroundImage), /135deg/);
  await button(labels.editor.apply).click();
  await button(labels.editor.undo).click();
  assert.match(await slide.evaluate((node) => node.style.backgroundImage), /90deg/);
  await button(labels.editor.redo).click();
  assert.match(await slide.evaluate((node) => node.style.backgroundImage), /135deg/);

  const bytes = await savePresentation(page);
  await page.close();
  const reopened = await browser.newPage({ viewport: { width: 1050, height: 750 } });
  await openOfficeBytes(reopened, 'pptx', bytes);
  await reopened.getByRole('button', { name: labels.editor.comments, exact: true }).click();
  await reopened.getByRole('button', { name: 'Slide 1 · trend', exact: true }).click();
  const reopenedSlide = reopened.locator('.stage .slide');
  assert.equal(await reopenedSlide.locator(':scope > .slide-picture img').evaluate((image) => image.complete && image.naturalWidth > 0), true);
  const boxes = await reopenedSlide.evaluate((node) => {
    const bounds = (selector) => {
      const { x, y, width, height } = node.querySelector(selector).getBoundingClientRect();
      return [x, y, width, height];
    };
    return [bounds('[data-element="trend"]'), bounds('.slide-edit-outline')];
  });
  assert.deepEqual(boxes[0], boxes[1]);
  await reopened.getByRole('button', { name: labels.next, exact: true }).click();
  assert.match(await reopenedSlide.evaluate((node) => node.style.backgroundImage), /linear-gradient/);
  assert.match(await reopenedSlide.evaluate((node) => node.style.backgroundImage), /135deg/);
  await reopened.close();
}

async function checkDeckReview(browser) {
  const page = await browser.newPage({ viewport: { width: 360, height: 610 }, hasTouch: true, isMobile: true });
  const errors = [];
  page.on('pageerror', error => errors.push(error.message));
  try {
    await openOffice(page, 'pptx', { slides: [
      { elements: [{ type: 'table', id: 'costs', x: 1, y: 1, w: 6, h: 3, rows: [['Plan','Cost'],['East',12]] }] },
      { elements: [] }
    ] });
    const button = name => page.getByRole('button', { name, exact: true });
    const cards = page.locator('.slide-editor-comment');
    const queue = page.locator('.slide-queue-button');
    await page.locator('.stage .slide-table').tap();
    await button(labels.editor.addComment).tap();
    await page.locator('#comment textarea').fill('Keep the currency.');
    await button(labels.add).tap();
    await button(labels.next).tap();
    const input = page.locator('.slide-page-comment textarea');
    await input.fill('Explain the estimate.');
    await input.press('Control+Enter');
    await button(labels.editor.wholeDeck).tap();
    const checks = cards.getByRole('checkbox');
    const all = page.getByRole('checkbox', { name: labels.editor.selectAllComments });
    assert.equal(await page.locator('.slide-thumbnail[data-has-comments]').count(), 2);
    assert.deepEqual(await cards.locator('p').allTextContents(), ['Keep the currency.', 'Explain the estimate.']);
    await page.evaluate(() => window.updateOfficeAnnotations([], 1));
    await all.click();
    assert.equal(await page.locator('.slide-editor-status').innerText(), labels.editor.queueLimit.replace('{0}', 1));
    assert.equal(await page.locator('.slide-editor-comment input:checked').count(), 0);
    await checks.last().check();
    await page.evaluate(() => window.updateOfficeAnnotations([], 3));
    await all.check();
    assert.equal(await page.locator('.slide-editor-comment input:checked').count(), 2);
    await page.locator('[data-filter="selected"]').tap();
    await cards.first().locator('.slide-comment-jump').tap();
    assert.equal(await page.locator('.stage .slide').getAttribute('aria-label'), 'Slide 1');
    assert.equal(await cards.count(), 2);
    assert.equal(await page.locator('.slide-edit-outline[data-comment-target]').count(), 1);
    await button(labels.thumbnails + ' · 1 / 2').tap();
    await button(labels.editor.moveSlideLater).tap();
    assert.deepEqual(await cards.locator('p').allTextContents(), ['Explain the estimate.', 'Keep the currency.']);
    assert.equal(await queue.getAttribute('aria-label'), labels.editor.saveAndQueue + ' (2)');
    await queue.tap();
    await page.evaluate(() => window.ackOfficeSlideSave('Version changed'));
    assert.equal(await page.locator('.slide-editor-status').innerText(), 'Version changed');
    assert.equal(await page.evaluate(() => window.getOfficeSlideCommentBatch()), undefined);
    const handoff = await savePresentation(page, labels.editor.saveAndQueue + ' (2)');
    const items = await page.evaluate(() => JSON.parse(window.getOfficeSlideCommentBatch()));
    assert.deepEqual(items.map(({target}) => [target.slide, target.slideId]), [[1,'257'], [2,'256']]);
    assert.equal(items[1].target.excerpt, 'Plan · Cost');
    assert.equal(items[1].target.elementId, 'costs');
    assert.equal(await queue.isDisabled(), true);
    await page.evaluate(() => window.ackOfficeSlideCommentBatch('Try again'));
    assert.equal(await queue.isEnabled(), true);
    assert.equal(await queue.getAttribute('aria-label'), labels.toDraft + ' (2)');
    await queue.tap();
    assert.deepEqual(await page.evaluate(() => JSON.parse(window.getOfficeSlideCommentBatch())), items);
    const marks = items.map(({target, comment}, i) => ({...target, label:target.location, comment, number:i+1}));
    await page.evaluate(marks => window.updateOfficeAnnotations(marks, 1), marks);
    await page.evaluate(() => window.ackOfficeSlideCommentBatch(''));
    assert.equal(await queue.isVisible(), false);
    assert.equal(await page.locator('.slide-review-pin').count(), 0);
    assert.deepEqual(await page.locator('.slide-draft-state').allTextContents(), ['In draft #1', 'In draft #2']);
    assert.equal(await all.isDisabled(), true);
    await page.evaluate(marks => window.updateOfficeAnnotations([marks[1]], 1, [marks[0]]), marks);
    assert.equal(await cards.first().locator('.slide-draft-state').textContent(), labels.editor.needsReview);
    assert.equal(await all.isDisabled(), true);
    await page.evaluate(marks => window.updateOfficeAnnotations(marks, 1), marks);
    await cards.first().getByRole('button', { name: labels.editor.resolve }).tap();
    await page.locator('[data-filter="resolved"]').tap();
    assert.equal(await cards.locator('p').innerText(), 'Explain the estimate.');
    await cards.getByRole('button', { name: labels.editor.reopen }).tap();
    assert.equal(await cards.count(), 0);
    await page.locator('[data-filter="open"]').tap();
    const last = cards.last();
    await last.getByRole('button', { name: labels.editor.edit }).tap();
    await last.locator('textarea').fill('Use EUR.');
    await last.locator('textarea').evaluate(input => input.setSelectionRange(4, 7));
    await page.evaluate(marks => window.updateOfficeAnnotations([marks[1]], 1), marks);
    assert.equal(await cards.first().getByRole('checkbox').count(), 1);
    await page.evaluate(marks => window.updateOfficeAnnotations(marks, 0), marks);
    assert.equal(await cards.first().locator('.slide-draft-state').innerText(), 'In draft #1');
    assert.deepEqual(await last.locator('textarea').evaluate(input =>
      [input === document.activeElement, input.value, input.selectionStart, input.selectionEnd]), [true, 'Use EUR.', 4, 7]);
    await page.evaluate(marks => window.updateOfficeAnnotations(marks, 1), marks);
    await last.locator('textarea').press('Tab');
    assert.equal(await checks.count(), 1);
    await all.check();
    assert.equal(await checks.isChecked(), true);
    await all.uncheck();
    const draftPin = await page.locator('.stage-mark').boundingBox();
    const pin = await page.locator('.slide-review-pin').boundingBox();
    assert.ok(Math.abs(pin.x - draftPin.x) >= pin.width - 1 || Math.abs(pin.y - draftPin.y) >= pin.height - 1);
    await last.getByRole('button', { name: labels.editor.delete }).tap();
    assert.equal(await cards.count(), 1);
    await button(labels.editor.undo).tap();
    assert.equal(await last.locator('p').innerText(), 'Use EUR.');

    // Use the real editor's saved bytes and targets as input to a deterministic assistant edit.
    const source = asBytes(handoff);
    const [pageNote, tableNote] = items.map(item => item.target);
    for (const target of [pageNote, tableNote]) {
      assert.equal(office.inspectPptx(source, target.slide).slideId, target.slideId);
    }
    const revised = office.editPptx(source, [
      {slide:pageNote.slide, insert:[{type:'text', id:'estimate', text:'Based on 12 months', x:1,y:1,w:8,h:1}]},
      {slide:pageNote.slide, insertSlide:{blank:true}},
      {slide:tableNote.slide, objectId:tableNote.objectId, changes:{rows:[['Plan','Cost'],['East','12 USD']]}}
    ]);
    assert.equal(office.inspectPptx(revised, 3).slideId, tableNote.slideId);
    await openOfficeBytes(page, 'pptx', Buffer.from(revised));
    assert.match(await page.locator('.stage .slide').innerText(), /Based on 12 months/);
    assert.equal(await page.evaluate(note => window.focusOfficeSlide(note, false), tableNote), 'changed');
    assert.equal(await page.locator('.stage .slide').getAttribute('aria-label'), 'Slide 3');
    assert.match(await page.locator('.stage .slide-table').innerText(), /12 USD/);
    await button(labels.editor.comments).tap();
    await button(labels.editor.wholeDeck).tap();
    assert.deepEqual(await cards.locator('p').allTextContents(), ['Explain the estimate.', 'Keep the currency.']);
    assert.match(await cards.last().locator('.slide-comment-jump').innerText(), /Slide 3/);
    assert.deepEqual(errors, []);
  } finally { await page.close(); }
}

async function checkSlideData(browser) {
  const page = await browser.newPage({ viewport: { width: 1080, height: 720 }, reducedMotion: 'reduce' });
  const errors = [];
  page.on('pageerror', error => errors.push(error.message));
  const button = name => page.getByRole('button', { name, exact: true });
  const dialog = page.locator('.slide-data-editor');
  const desk = page.locator('.stage .slide');
  const picker = page.locator('#insert-picker');
  const pick = async (kind, preset) => {
    await page.locator('.insert-trigger').click();
    await button(labels.editor.directInsert).click();
    await picker.getByRole('button', { name: labels.kinds[kind], exact: true }).click();
    if (preset) await picker.getByRole('button', { name: labels.kinds[preset], exact: true }).click();
  };
  const cell = (i, j) => dialog.locator('tr').nth(i).locator('textarea').nth(j);
  const paste = (text) => cell(0, 0).evaluate((input, value) => {
    const clipboardData = new DataTransfer();
    clipboardData.setData('text/plain', value);
    input.dispatchEvent(new ClipboardEvent('paste', { clipboardData, cancelable: true }));
  }, text);
  const apply = () => button(labels.editor.apply).click();
  const insert = () => dialog.getByRole('button', { name: labels.insert, exact: true }).click();
  try {
    await openOfficeBytes(page, 'pptx', fs.readFileSync(path.join(assets, 'blank.pptx')), true);
    assert.equal(await desk.locator('.shape').count(), 0);
    const event = async () => JSON.parse((await page.title()).slice(7));
    await pick('table');
    assert.equal((await event()).type, 'ready');
    await cell(0, 0).fill('Unsaved data');
    assert.equal((await event()).type, 'slideDirty');
    assert.equal((await event()).dirty, true);
    await cell(0, 0).fill('');
    assert.equal((await event()).dirty, false);
    await cell(0, 0).fill('Discard');
    await button(labels.cancel).click();
    await dialog.waitFor({state:'detached'});
    assert.equal((await event()).dirty, false);
    assert.equal(await desk.locator('.shape').count(), 0);
    await pick('chart', 'bar');
    await insert();
    assert.equal(await dialog.locator('.data-error').innerText(), labels.editor.numberRequired);
    await paste('Region\tSales\nWest\t12\n');
    assert.equal(await dialog.locator('tr').count(), 2);
    assert.equal(await dialog.locator('.data-chart-preview svg rect').count(), 1);
    await paste('Region\tSales\tBudget\r\nWest\t12\t10\r\nEast\t8\t9\r\n');
    await dialog.getByRole('textbox', { name: labels.editor.chartTitle }).fill('Regional results');
    assert.equal(await dialog.locator('.data-chart-preview svg rect').count(), 4);
    await button(labels.kinds.doughnut).click();
    await insert();
    assert.equal(await dialog.locator('.data-error').innerText(), labels.editor.doughnutLimit);
    await button(labels.kinds.lineChart).click();
    await insert();
    const chart = desk.locator('[data-element^="tinybot-chart-"]');
    assert.equal(await chart.locator('polyline').count(), 2);
    await button(labels.editor.editData).click();
    await cell(1, 1).fill('0x10');
    await apply();
    assert.equal(await dialog.locator('.data-error').innerText(), labels.editor.numberRequired);
    await cell(1, 1).fill('-6.5');
    await button(labels.editor.addRow).click();
    await cell(3, 0).fill('North');
    await cell(3, 1).fill('14');
    await cell(3, 2).fill('16');
    await dialog.getByRole('textbox', { name: labels.editor.chartTitle }).fill('');
    await dialog.getByRole('checkbox', { name: labels.editor.chartLegend }).check();
    await page.keyboard.press('Control+Enter');
    assert.equal(await chart.locator('polyline').first().getAttribute('points').then(s => s.split(' ').length), 3);
    await button(labels.editor.format).click();
    await button(labels.editor.undo).click();
    assert.match(await chart.textContent(), /Regional results/);
    await button(labels.editor.redo).click();
    assert.doesNotMatch(await chart.textContent(), /Regional results/);
    await button(labels.editor.editData).click();
    assert.equal(await cell(1, 1).inputValue(), '-6.5');
    await cell(1, 1).fill('300');
    await button(labels.cancel).click();
    await pick('table');
    await paste('Item\tCount\nA\t3\n');
    assert.equal(await dialog.locator('textarea').count(), 4);
    await paste('Item\tCount\tNote\nA\t0004\t"two\nlines"\nB\t10\tDone\n');
    assert.equal(await cell(1, 2).inputValue(), 'two\nlines');
    await paste('A\tB\nbad\n');
    assert.equal(await dialog.locator('.data-error').innerText(), labels.editor.invalidPaste);
    assert.equal(await cell(1, 1).inputValue(), '0004');
    await insert();
    assert.equal(await desk.locator('table tr').count(), 3);
    await button(labels.editor.editData).click();
    await button(labels.editor.addColumn).click();
    await cell(0, 3).fill('Owner');
    await cell(2, 3).fill('Lin');
    await apply();
    await pick('shape', 'ellipse');
    const ellipse = await desk.locator('[data-element^="tinybot-shape-"]').boundingBox();
    assert.ok(Math.abs(ellipse.width - ellipse.height) < 1);
    const bytes = await savePresentation(page);
    const { elements } = office.inspectPptx(asBytes(bytes), 1);
    assert.equal(elements[0].title, undefined);
    assert.equal(elements[0].legend, true);
    assert.equal(elements[0].chart, 'line');
    assert.deepEqual([...elements[0].series[0].values], [-6.5,8,14]);
    assert.deepEqual([...elements[1].rows[1]], ['A','0004','two\nlines','']);
    assert.equal(elements[1].rows[2][3], 'Lin');
    assert.equal(elements[2].shape, 'ellipse');
    await chart.dblclick();
    await cell(1, 1).fill('x');
    await page.keyboard.press('Control+s');
    assert.equal(await dialog.isVisible(), true);
    assert.equal((await event()).dirty, true);
    await cell(1, 1).fill('22');
    await page.keyboard.press('Control+s');
    await dialog.waitFor({state:'detached'});
    const saved = await takeSavedPresentation(page);
    assert.equal(office.inspectPptx(asBytes(saved), 1).elements[0].series[0].values[0], 22);
    assert.equal((await event()).dirty, false);
    const reopened = await browser.newPage({ viewport: {width: 360, height: 620}, hasTouch: true, isMobile: true });
    try {
      await openOfficeBytes(reopened, 'pptx', bytes);
      await reopened.getByRole('button', { name: labels.editor.format, exact: true }).tap();
      await reopened.getByRole('button', { name: labels.editor.layers, exact: true }).tap();
      await reopened.locator('.slide-layer-list button').last().tap();
      await reopened.getByRole('button', { name: labels.editor.editData }).tap();
      await reopened.setViewportSize({ width: 360, height: 310 });
      await reopened.waitForFunction(() => innerHeight === 310 && !document.querySelector('.data-chart-preview').offsetHeight &&
        !document.querySelector('.slide-data-editor').getAnimations().length);
      const box = await reopened.locator('.slide-data-editor').boundingBox();
      assert.ok(box.y >= 0 && box.y + box.height <= 310, JSON.stringify(box));
      assert.ok((await reopened.locator('.data-sheet').boundingBox()).height >= 72);
      assert.equal(await reopened.locator('.data-sheet tr').nth(1).locator('textarea').nth(1).inputValue(), '-6.5');
    } finally { await reopened.close(); }
    assert.deepEqual(errors, []);
  } finally { await page.close(); }
}

async function checkInsertHandoff(browser) {
  const page = await browser.newPage({ viewport: { width: 360, height: 630 }, hasTouch: true, isMobile: true });
  try {
    await openOffice(page, 'pptx', [{ title: 'Update' }]);
    const button = name => page.getByRole('button', { name, exact: true });
    await page.locator('.creation-tools').getByRole('button', { name: labels.kinds.slide, exact: true }).tap();
    const note = page.locator('#comment textarea');
    const request = async (kind) => {
      await page.locator('.insert-trigger').tap();
      await page.locator('#insert-picker').getByRole('button', { name: labels.kinds[kind], exact: true }).tap();
      await note.fill('Add ' + kind);
    };
    await request('slide');
    assert.equal(await page.locator('.insert-draft').count(), 0);
    await button(labels.editor.saveAndQueue).tap();
    assert.equal(JSON.parse((await page.title()).slice(7)).type, 'slideSave');
    await page.evaluate(() => window.ackOfficeSlideSave('Version changed'));
    assert.equal(await page.locator('.slide-request-status').innerText(), 'Version changed');
    assert.equal(await note.inputValue(), 'Add slide');
    assert.equal(await page.evaluate(() => window.getOfficeAnnotation()), undefined);
    const bytes = await savePresentation(page, labels.editor.saveAndQueue);
    assert.equal(office.inspectPptx(asBytes(bytes), 2).slideCount, 2);
    assert.equal(JSON.parse((await page.title()).slice(7)).type, 'annotation');
    const { target } = await page.evaluate(() => JSON.parse(window.getOfficeAnnotation()));
    assert.equal(target.slideId, '257');
    assert.equal(target.insert.type, 'slide');
    assert.equal(target.bounds, undefined);
    await page.evaluate(() => window.ackOfficeAnnotation(true));
    for (const type of ['image', 'text']) {
      await request(type);
      if (type === 'image') await page.locator('#image-path').fill('coast.png');
      await button(labels.toDraft).tap();
      const { target } = await page.evaluate(() => JSON.parse(window.getOfficeAnnotation()));
      assert.equal(target.slideId, '257');
      assert.equal(target.insert.type, type);
      assert.equal(target.insert.asset, type === 'image' ? 'coast.png' : undefined);
      assert.ok(target.bounds.w > 0 && target.bounds.h > 0);
      await page.evaluate(() => window.ackOfficeAnnotation(true));
    }
  } finally { await page.close(); }
}

async function checkSlideAlignment(browser) {
  for (const desktop of [true, false]) {
    const page = await browser.newPage({ viewport: desktop ? { width: 1120, height: 740 } : { width: 320, height: 570 },
      hasTouch: !desktop, isMobile: !desktop, reducedMotion: 'reduce' });
    try {
      await openOffice(page, 'pptx', { slides: [{ elements: [
        { id: 'guide', type: 'shape', shape: 'rect', x: 1, y: 1, w: 2, h: 1, fill: '#35b862' },
        { id: 'card', type: 'shape', shape: 'rect', x: 8.4, y: 4, w: 4, h: 1.5, fill: '#eaa274' }
      ] }, { elements: [] }] }, desktop);
      const canvas = page.locator('.stage .slide');
      const card = canvas.locator('[data-element="card"]');
      const peer = await canvas.locator('[data-element="guide"]').boundingBox();
      const button = label => page.getByRole('button', { name: label, exact: true });
      await card.click();
      const before = await card.boundingBox();
      const box = await canvas.boundingBox();
      const center = box.x + (box.width - before.width) / 2;
      const guides = canvas.locator('.slide-guide:visible');
      const begin = async () => {
        const handle = await canvas.locator('.slide-edit-move').boundingBox();
        const x = handle.x + handle.width / 2, y = handle.y + handle.height / 2;
        await page.mouse.move(x, y);
        await page.mouse.down();
        await page.mouse.move(x + center - before.x + 2, y + peer.y - before.y + 2, { steps: 4 });
      };
      await begin();
      assert.equal(await guides.count(), 2);
      assert.ok(Math.abs((await card.boundingBox()).x - center) < 0.1);
      assert.ok(Math.abs((await card.boundingBox()).y - peer.y) < 0.1);
      await page.keyboard.press('Escape');
      await page.mouse.up();
      assert.equal(await guides.count(), 0);
      assert.deepEqual(await card.boundingBox(), before);
      await begin();
      await page.mouse.up();
      assert.equal(await guides.count(), 0);
      assert.ok(Math.abs((await card.boundingBox()).x - center) < 0.1);
      await button(labels.editor.undo).click();
      assert.deepEqual(await card.boundingBox(), before);
      await page.keyboard.press('Control+y');
      assert.ok(Math.abs((await card.boundingBox()).x - center) < 0.1);
      await page.keyboard.press('Control+z');
      assert.deepEqual(await card.boundingBox(), before);
      await page.keyboard.down('Alt');
      await begin();
      assert.equal(await guides.count(), 0);
      await page.mouse.up();
      await page.keyboard.up('Alt');
      assert.ok(Math.abs((await card.boundingBox()).x - center - 2) < 1.1);
      await button(labels.editor.undo).click();
      await page.keyboard.down('Shift');
      await begin();
      assert.equal(await guides.count(), 1);
      await page.mouse.up();
      await page.keyboard.up('Shift');
      assert.equal((await card.boundingBox()).y, before.y);
      assert.ok(await page.locator('.slide-quick-history').evaluate(el => el.getBoundingClientRect().right <= innerWidth));
      if (desktop) {
        await page.keyboard.press('PageDown');
        assert.equal(await card.count(), 0);
        await page.keyboard.press('PageUp');
        assert.equal(await card.count(), 1);
      }
    } finally { await page.close(); }
  }
}

async function checkReviewTools(browser) {
  const page = await browser.newPage({ viewport: { width: 360, height: 615 }, hasTouch: true, isMobile: true, reducedMotion: 'reduce' });
  const errors = [];
  page.on('pageerror', e => errors.push(e.message));
  const strings = labels.editor;
  const click = name => page.getByRole('button', {name, exact: true}).click();
  const dialog = page.locator('.slide-review-dialog');
  const inspect = () => click(strings.inspectLayout);
  try {
    const bytes = office.pptx({ slides: [{elements:[]}, {elements:[
      { id:'trouble', type:'text', x:2, y:1, w:4, h:.2, text:'This paragraph overflows.\nCheck the whole deck.', fontSize:12 },
      { id:'edge', type:'shape', shape:'rect', x:12, y:4, w:3, h:1, fill:'accent' },
      { id:'values', type:'table', rows:[['Measure'],['Count']], x:2, y:4, w:3, h:.14 }
    ]}] });
    const { slideId, elements } = office.inspectPptx(bytes, 2);
    await openOfficeBytes(page, 'pptx', Buffer.from(bytes));
    await click(strings.comments);
    await click(strings.wholeDeck);
    await inspect();
    await dialog.locator('[aria-busy="false"]').waitFor();
    const issues = dialog.locator('.review-issue');
    for (const name of [strings.inspectText, strings.inspectSmall, strings.inspectOff, strings.inspectTable]) {
      assert.equal(await issues.filter({hasText: name}).count(), 1, name);
    }
    await issues.filter({hasText: strings.inspectText}).locator('button').first().click();
    assert.equal(await page.locator('.stage .slide').getAttribute('aria-label'), 'Slide 2');
    assert.equal(await page.locator('.slide-edit-outline').getAttribute('data-edit-object'), elements[0].objectId);
    await click(strings.comments);
    await inspect();
    await issues.filter({hasText: strings.inspectOff}).getByRole('button', {name:strings.inspectComment}).click();
    // dialog.close() queues the close event that removes the dialog from the DOM.
    await dialog.waitFor({ state: 'detached' });
    assert.equal(await page.locator('.review-frame').count(), 0);
    const card = page.locator('.slide-editor-comment');
    assert.match(await card.textContent(), /Outside the slide/);
    await click(strings.undo);
    assert.equal(await card.count(), 0);
    await click(labels.close);
    const previous = { id:'draft-1', version:'v1', kind:'slide', slideId, slide:1, elementId:'trouble',
      objectId:elements[0].objectId, comment:'Shorten this paragraph', location:'Slide 1 · Notes' };
    await page.evaluate(old => window.updateOfficeAnnotations([], 0, [old, {...old, id:'draft-2',objectId:'300'}]), previous);
    const warning = page.locator('.slide-draft-warning');
    await warning.click();
    const entries = dialog.locator('.draft-revision');
    const confirm = dialog.locator('.review-confirm');
    assert.equal(await entries.count(), 2);
    assert.equal(await confirm.isDisabled(), true);
    assert.equal(await entries.last().getByRole('checkbox').isDisabled(), true);
    assert.match(await entries.first().textContent(), /Slide 2/);
    await entries.first().click();
    await confirm.click();
    const items = await page.evaluate(() => JSON.parse(window.getOfficeSlideCommentBatch()));
    assert.deepEqual(items.map(x=>x.revision), [{id:'draft-1',version:'v1'}]);
    assert.equal(items[0].target.slide, 2);
    assert.equal(items[0].target.slideId, slideId);
    assert.equal(items[0].target.objectId, previous.objectId);
    await page.evaluate(() => window.ackOfficeSlideCommentBatch('Conflict'));
    assert.equal(await dialog.locator('[role=status]').textContent(), 'Conflict');
    assert.ok(await entries.first().getByRole('checkbox').isChecked());
    await confirm.click();
    await page.evaluate(() => window.ackOfficeSlideCommentBatch(''));
    assert.ok((await warning.textContent()).includes(labels.editor.draftOld.replace('{0}', '1')));
    await page.evaluate(() => window.updateOfficeAnnotations([], 20));
    assert.ok(await warning.isHidden());
    await page.evaluate(async encoded => {
      window.appendOfficeBytes(encoded);
      await window.reviewOfficeSlides();
    }, Buffer.from(bytes).toString('base64'));
    const report = await page.evaluate(() => JSON.parse(window.getOfficeReview()));
    assert.ok(report.pages[1].issues.some(x => x.kind === 'text-overflow' && x.element === 'trouble'));
    assert.equal(report.pages[0].issueCount, 0);
    assert.deepEqual(errors, []);
  } finally { await page.close(); }
}

async function checkBlankPresentation(browser) {
  const page = await browser.newPage({viewport:{width:320,height:610},hasTouch:true,isMobile:true});
  const blank = fs.readFileSync(path.join(assets, 'blank.pptx'));
  const press = name => page.getByRole('button',{name, exact:true}).tap();
  try {
    await openOfficeBytes(page, 'pptx', blank);
    const starter = page.locator('.slide-starter');
    assert.equal(await starter.isVisible(), true);
    await press(labels.editor.composePage);
    const prompt = page.locator('#comment textarea');
    await prompt.fill('Make an opening slide about the coast');
    await press(labels.toDraft);
    const task = await page.evaluate(()=>JSON.parse(window.getOfficeAnnotation()));
    assert.equal(task.target.slideId, '256');
    assert.equal(task.target.slide, 1);
    assert.equal(task.target.insert, undefined, 'A blank slide request should use the current page');
    assert.equal(task.target.kind, 'slide');
    await page.evaluate(() => window.ackOfficeAnnotation(false, 'File changed'));
    assert.match(await prompt.inputValue(), /coast/);
    await press(labels.cancel);
    await press(labels.editor.writeTitle);
    await page.keyboard.insertText('第一张幻灯片');
    await page.keyboard.press('Control+Enter');
    assert.equal(await starter.isVisible(), false);
    assert.equal(await page.locator('.thumbnail .slide-starter').count(), 0);
    const bytes = await savePresentation(page);
    const slide = office.inspectPptx(asBytes(bytes),1);
    assert.equal(slide.elements[0].text, '第一张幻灯片');
    assert.equal(slide.elements.length, 1);
    await page.locator('.creation-tools').getByRole('button',{name:labels.kinds.slide}).tap();
    await press(labels.editor.composePage);
    await prompt.fill('Now add an agenda');
    await press(labels.editor.saveAndQueue);
    const saved = await page.evaluate(() => {
      const event = JSON.parse(document.title.slice(7));
      window.ackOfficeSlideSave('');
      return { event, task: JSON.parse(window.getOfficeAnnotation()) };
    });
    assert.equal(saved.event.type, 'slideSave');
    assert.equal(saved.task.target.slide, 2);
    assert.equal(saved.task.target.slideId, '257');
    await page.evaluate(() => window.ackOfficeAnnotation(true));
    assert.equal(await prompt.isVisible(), false);
  } finally { await page.close(); }
}

async function checkSlideLinks(browser) {
  const page = await browser.newPage({ viewport: { width: 406, height: 630 }, reducedMotion: 'reduce' });
  try {
    const slides = ['East', 'North', 'South'].map(text => ({
      elements: [{ id: 'title', type: 'text', text, x: 1, y: 1, w: 4, h: 1, fontSize: 24 }]
    }));
    await openOffice(page, 'pptx', { slides }, true);
    const jump = (entry, current = true) => page.evaluate(args => window.focusOfficeSlide(...args), [entry, current]);
    const toggle = page.locator('.page-switch');
    const stage = page.locator('.stage .slide');
    assert.equal(await toggle.getAttribute('aria-expanded'), 'false');
    assert.ok((await stage.boundingBox()).width > 360);
    await page.getByRole('button', {name:labels.next,exact:true}).click();
    const objectId = await stage.locator('[data-element="title"]').getAttribute('data-object');
    const link = { id:'abc', slide:2, slideId:'257', objectId, elementId:'title' };
    await page.getByRole('button', {name:labels.previous,exact:true}).click();
    assert.equal(await jump(link), 'ok');
    assert.match(await stage.innerText(), /North/);
    const focus = stage.locator('[data-comment-target]');
    assert.equal(await focus.getAttribute('data-edit-object'), objectId);
    assert.equal(await jump({...link, slide:1, slideId:'258'}, false), 'changed');
    assert.match(await stage.innerText(), /South/);
    assert.equal(await jump({...link, elementId:'another'}, false), 'missingObject');
    assert.equal(await focus.count(), 0);
    assert.match(await stage.innerText(), /North/);
    assert.equal(await jump({id:'legacy',slide:3}, false), 'missingPage');
    assert.match(await stage.innerText(), /North/);
    assert.equal(await jump({id:'legacy',slide:3}), 'ok');
    assert.equal(await stage.getAttribute('data-review-page'), '');
    const bounds = {x:.1,y:.3,w:.5,h:.25};
    assert.equal(await jump({id:'area', slideId:'256', slide:1, bounds}), 'ok');
    assert.equal(await focus.evaluate(node => node.style.width), '50%');
    await toggle.click();
    assert.equal(await toggle.getAttribute('aria-expanded'), 'true');
    await page.setViewportSize({width:1090,height:700});
    await page.locator('.slide-thumbnail').first().click();
    await page.keyboard.press('PageDown');
    assert.match(await stage.innerText(), /North/);
    await page.setViewportSize({width:396,height:620});
    await page.waitForFunction(() => document.querySelector('.page-switch').getAttribute('aria-expanded') === 'false');
    assert.equal(await toggle.innerText(), '2 / 3');
    assert.ok((await stage.boundingBox()).width > 355);
    await page.locator('.insert-trigger').click();
    await page.getByRole('button', {name:labels.editor.directInsert,exact:true}).click();
    await page.locator('#insert-picker').getByRole('button', {name:labels.kinds.table,exact:true}).click();
    assert.equal(await jump(link), 'busy');
    assert.equal(await page.locator('.slide-data-editor').isVisible(), true);
  } finally { await page.close(); }
}

async function checkObjectCopies(browser) {
  const page = await browser.newPage({viewport:{ width: 1060, height: 670 }, reducedMotion:'reduce'});
  const errors = [];
  page.on('pageerror', error => errors.push(error.message));
  const stage = page.locator('.stage .slide');
  const byName = id => stage.locator('[data-element="' + id + '"]');
  const byAction = (key, role = 'button') => page.getByRole(role, {name: labels.editor[key], exact:true});
  const copy = stage.locator('[data-element^="tinybot-"]');
  try {
    await openOffice(page, 'pptx', {slides: [{elements:[
      {type:'text',id:'title', text:'Name', x:1, y:1, w:5, h:1, color:'123456', fontSize:24, bold:true },
      {type:'table',id:'table', x:1, y:3, w:6, h:2, rows:[['Region','Share'],['West','40%']]}
    ]}]}, true);
    await byName('title').click({button:'right'});
    await byAction('duplicateObject','menuitem').click();
    assert.equal(await copy.count(), 1);
    assert.equal(await copy.innerText(), 'Name');
    const original = await byName('title').boundingBox();
    const second = await copy.boundingBox();
    assert.ok(second.x > original.x + original.width && Math.abs(second.y - original.y) < .1);
    await page.keyboard.press('Delete');
    assert.equal(await copy.count(), 0);
    await page.keyboard.press('Control+z');
    assert.equal(await copy.count(), 1);
    await page.keyboard.press('Control+y');
    assert.equal(await copy.count(), 0);
    await byName('table').click();
    await page.keyboard.press('Control+d');
    assert.equal(await stage.locator('table').count(), 2);
    await byAction('editData').click();
    const cell = page.locator('.slide-data-editor tr').nth(1).locator('textarea').nth(1);
    await cell.fill('65%');
    await cell.press('Delete');
    assert.equal(await cell.inputValue(), '65%');
    await byAction('apply').click();
    const bytes = await savePresentation(page);
    const elements = office.inspectPptx(asBytes(bytes), 1).elements;
    assert.equal(elements.length, 3);
    assert.equal(elements[1].rows[1][1], '40%');
    assert.equal(elements[2].rows[1][1], '65%');
    assert.ok(elements[2].y >= elements[1].y + elements[1].h && elements[2].x === elements[1].x);
    assert.equal(elements[2].objectId, '5');
    await page.setViewportSize({width:355,height:616});
    await openOfficeBytes(page, 'pptx', bytes);
    await byName('title').click();
    await byAction('moreFormat').click();
    await byAction('duplicateObject').click();
    assert.equal(await stage.locator('[data-element^="tinybot-text"]').count(), 1);
    await byAction('deleteObject').click();
    assert.equal(await stage.locator('[data-element^="tinybot-text"]').count(), 0);
    await byAction('undo').click();
    assert.equal(await stage.locator('[data-element^="tinybot-text"]').count(), 1);
    assert.deepEqual(errors, []);
  } finally { await page.close(); }
}

async function checkSlideZoom(browser) {
  for (const desktop of [false,true]) {
    const page = await browser.newPage({ viewport:desktop ? {width:1080,height:700} : {width:360,height:657},
      isMobile:!desktop, hasTouch:!desktop, reducedMotion:'reduce' });
    const errors = [];
    page.on('pageerror', e => errors.push(e.message));
    try {
      await openOffice(page, 'pptx', {slides:[
        {elements:[{id:'target',type:'shape',shape:'rect',fill:'accent',x:5,y:3,w:2,h:1}]}, {elements:[]}
      ]}, desktop);
      const frame = page.locator('.stage .slide-frame');
      const shape = frame.locator('[data-element="target"]');
      const tool = page.locator('.slide-zoom');
      const fit = await frame.boundingBox();
      const x = fit.x + fit.width / 2, y = fit.y + fit.height / 2;
      const close = (a,b) => assert.ok(Math.abs(a-b)<2, a + ' != ' + b);
      if (desktop) {
        await page.keyboard.press('Control+=');
        close((await frame.boundingBox()).width, fit.width*1.25);
        await page.keyboard.press('Control+0');
        const cx = x - fit.width / 5;
        await page.mouse.move(cx,y);
        await page.keyboard.down('Control');
        await page.mouse.wheel(0, -160);
        await page.keyboard.up('Control');
        await page.waitForFunction(() => document.querySelector('.stage').hasAttribute('data-zoomed'));
        const zoomed = await frame.boundingBox();
        close((cx - zoomed.x) * fit.width / zoomed.width, cx - fit.x);
        await tool.click();
        await tool.click();
      } else {
        const session = await page.context().newCDPSession(page);
        const send = (type, xs) => session.send('Input.dispatchTouchEvent',{type, touchPoints:xs.map((px,id)=>({id,x:px,y}))});
        await send('touchStart',[x-40,x+40]);
        await send('touchMove',[x-57,x+57]);
        await send('touchMove',[x-80,x+80]);
        await send('touchEnd',[]);
        close((await frame.boundingBox()).width,fit.width*2);
        const before = await frame.boundingBox();
        await send('touchStart',[x]);
        await send('touchMove',[x+20]);
        await send('touchMove',[x+50]);
        await send('touchEnd',[]);
        close((await frame.boundingBox()).x, before.x + 50);
        assert.equal(await page.locator('.slide-edit-outline').count(),0);
      }
      close((await frame.boundingBox()).width,fit.width*2);
      const enlarged = await frame.boundingBox();
      close(enlarged.y + enlarged.height / 2, y);
      assert.equal(await tool.getAttribute('aria-label'),labels.editor.fitSlide);
      assert.equal(await page.locator('.slide-quick-history').isVisible(),false);
      await shape.click();
      const move = frame.locator('.slide-edit-move');
      const handle = await move.boundingBox();
      assert.ok(handle.width >= 29 && handle.width <= 39);
      const start = await shape.boundingBox();
      await page.mouse.move(handle.x+handle.width/2,handle.y+handle.height/2);
      await page.mouse.down();
      await page.mouse.move(handle.x+handle.width/2+29,handle.y+handle.height/2,{steps:4});
      await page.mouse.up();
      close((await shape.boundingBox()).x,start.x+29);
      const bytes = await savePresentation(page);
      const edited = office.inspectPptx(asBytes(bytes),1);
      close((edited.elements[0].x - 5)*fit.width*2/edited.width,29);
      await page.getByRole('button', {name:labels.editor.comments, exact:true}).click();
      await page.getByRole('button', {name:labels.editor.areaComment, exact:true}).click();
      const regionFrame = await frame.boundingBox();
      const surface = await page.locator('.stage').boundingBox();
      const left = surface.x + surface.width / 2 - 45, top = surface.y + surface.height / 2 - 20;
      await page.mouse.move(left, top);
      await page.mouse.down();
      await page.mouse.move(left + 84, top + 42, {steps: 5});
      await page.mouse.up();
      await page.locator('#comment textarea').fill('Check the second figure.');
      await page.getByRole('button',{name:labels.add,exact:true}).click();
      await page.locator('.slide-comment-jump').click();
      const region = await frame.locator('[data-comment-target]').boundingBox();
      const resultFrame = await frame.boundingBox();
      close(region.x-resultFrame.x, (left-regionFrame.x)*resultFrame.width/regionFrame.width);
      close(region.y-resultFrame.y, (top-regionFrame.y)*resultFrame.height/regionFrame.height);
      close(region.width,84*resultFrame.width/regionFrame.width);
      await page.getByRole('button',{name:labels.editor.comments,exact:true}).click();
      await tool.click();
      close((await frame.boundingBox()).width,fit.width*2);
      if (desktop) await page.keyboard.press('PageDown');
      else await page.getByRole('button',{name:labels.next,exact:true}).click();
      close((await frame.boundingBox()).width,fit.width);
      assert.equal(await page.locator('.stage .slide').getAttribute('aria-label'),'Slide 2');
      assert.deepEqual(errors,[]);
    } finally { await page.close(); }
  }
}

async function checkGeneratedLayouts(browser) {
  const page = await browser.newPage({viewport:{width:1060,height:700}, reducedMotion:'reduce'});
  const chart = (title, values, chart = 'bar') => ({chart, title, categories:['春季','夏季','秋季','冬季'],
    series:[{name:'East', values}]});
  const bytes = Buffer.from(office.pptx({ slides: [
    {layout:'chart', title:'海岸清洁计划', subtitle:'季度回顾', source:'示例数据', points:['参与人数继续增长'],
      charts:[chart('新增', [0,0,0,0]), chart('环比变化', [-3.6,2.2,3.4,-1.8], 'line')]},
    {layout:'chart', title:'观测记录', charts:[chart('测量差异', [1e-9,5e-9,8e-9,9e-9])],
      points:['相同站点','相同时间','相同设备']},
    {layout:'summary', title:'行动回顾', metrics:[{value:'68%',label:'复访率'},{value:'1,240 h',label:'累计时长'}],
      points:['保留固定场次','增设夜间巡护']},
    {layout:'cover', title:'一公里海岸的改变', subtitle:'冬季行动计划'}
  ] }));
  try {
    await openOfficeBytes(page, 'pptx', bytes, true);
    const visuals = page.locator('.stage [data-element^="chart-"] svg');
    const inspect = async index => {
      const graphic = visuals.nth(index);
      assert.doesNotMatch(await graphic.innerHTML(), /NaN|Infinity/);
      const ticks = await graphic.locator('text[text-anchor=end]').allTextContents();
      assert.ok(ticks.length > 1 && ticks.length <= 8);
      assert.equal(new Set(ticks).size, ticks.length);
      assert.equal(await graphic.locator('text[text-anchor=middle]').count(), 4);
      return ticks;
    };
    assert.deepEqual(await inspect(0), ['0','1']);
    assert.ok((await inspect(1)).includes('0'));
    const y = await visuals.nth(1).locator('circle[cy]').evaluateAll(nodes => nodes.map(n => Number(n.getAttribute('cy'))));
    assert.ok(y[0] > y[1] && y[1] > y[2] && y[2] < y[3]);
    await page.locator('.slide-thumbnail').nth(1).click();
    await inspect(0);
    const bars = await visuals.first().locator('rect').evaluateAll(nodes => nodes.map(n => Number(n.getAttribute('height'))));
    assert.equal(bars.length, 4);
    assert.ok(bars.every((v, i) => v > (bars[i-1] || 0)));
    const review = await page.evaluate(async encoded => {
      window.appendOfficeBytes(encoded);
      await window.reviewOfficeSlides();
      return JSON.parse(window.getOfficeReview());
    }, bytes.toString('base64'));
    assert.equal(review.slideCount, 4);
    assert.equal(review.issueCount, 0, JSON.stringify(review.pages));
  } finally { await page.close(); }
}

async function checkReviewControls(browser) {
  const source = office.pptx({ slides:[{elements:[]}] });
  const bytes = Buffer.from(office.editPptx(source, [], {comments: Array.from({length:22}, (_, index) => ({
    id:'note'+index, slideId:'256', comment:'Note '+index, resolved:index >= 12
  }))}));
  for (const [width, desktop] of [[320,false],[820,true],[820,false]]) {
    const page = await browser.newPage({ viewport:{width,height:610}, hasTouch:!desktop, isMobile:!desktop, reducedMotion:'reduce' });
    const button = name => page.getByRole('button', {name, exact:true});
    try {
      await openOfficeBytes(page, 'pptx', bytes, desktop);
      await page.evaluate(() => window.updateSlideTheme(true, ['#a2d8b9','#143528','#244a3a','#cdebd9']));
      await button(labels.editor.comments).click();
      await button(labels.editor.wholeDeck).click();
      await page.locator('.slide-review-filters input').check();
      const queue = page.locator('.slide-queue-button');
      assert.equal(await queue.getAttribute('aria-label'), labels.toDraft + ' (12)');
      const problems = await page.locator('.slide-editor-panel').evaluate(panel => {
        const bad = [];
        const buttons = Array.from(panel.querySelectorAll('footer button,.slide-review-scope button,.slide-review-filters button'))
          .filter(item => item.offsetWidth > 0);
        for (const item of buttons) {
          const { x, y, width, height } = item.getBoundingClientRect();
          if (x < 0 || x + width > innerWidth || width < 31 || height < 31 ||
            !item.contains(document.elementFromPoint(x + width / 2, y + height / 2))) bad.push(item.outerHTML.slice(0,100));
          if (item.closest('footer') && buttons.some(other => other !== item && other.closest('footer') &&
              other.getBoundingClientRect().left < x + width - .5 && other.getBoundingClientRect().right > x + .5)) bad.push('overlap');
          if (item.dataset.filter) {
            const count = item.lastElementChild;
            if (item.firstElementChild.scrollWidth > item.firstElementChild.clientWidth) bad.push(item.innerText);
            if (count.getBoundingClientRect().right > x + width || count.scrollWidth > count.clientWidth) bad.push(count.innerText);
          }
        }
        return bad;
      });
      assert.deepEqual(problems, [], 'Check ' + width + 'px controls: ' + JSON.stringify(problems));
      assert.deepEqual(await page.locator('.slide-review-filters button span:last-child').allTextContents(), ['12','10','12']);
      assert.ok(await queue.locator('span:last-child').evaluate(label => label.offsetHeight <= 22));
    } finally { await page.close(); }
  }
}

async function checkFocusedZoom(browser) {
  for (const [width, height, desktop] of [[360,697,false],[1120,710,true]]) {
    const page = await browser.newPage({viewport:{width,height}, hasTouch:!desktop, isMobile:!desktop, reducedMotion:'no-preference'});
    try {
      await openOffice(page, 'pptx', {slides:[{elements:[
        {id:'trend',type:'chart',chart:'line',x:.75,y:2.26,w:7.32,h:4.48,title:'Monthly visits',
          categories:['April','May','June'],series:[{name:'East',values:[36,45,58]}]}
      ]}]}, desktop);
      const chart = page.locator('.stage [data-element=trend]');
      const stage = await page.locator('.stage').boundingBox();
      const original = await chart.boundingBox();
      await chart.click();
      for (const zoomed of [true, false]) {
        await page.locator('.slide-zoom').click();
        await page.locator('.stage .slide-frame').evaluate(frame => Promise.all(frame.getAnimations().map(a => a.finished)));
        const box = await chart.boundingBox();
        const tools = await page.locator('.slide-selection-tools').boundingBox();
        assert.ok(box.x >= stage.x && box.x + box.width <= stage.x + stage.width);
        assert.ok(tools.y + tools.height <= box.y || tools.y >= box.y + box.height);
        if (zoomed) assert.ok(box.width > original.width * 1.2);
        else assert.ok(Math.abs(original.x - box.x) < 1 && Math.abs(original.width - box.width) < 1);
        await page.evaluate(() => window.visualViewport.dispatchEvent(new Event('resize')));
        assert.deepEqual(await page.locator('.slide-selection-tools').boundingBox(), tools);
      }
    } finally { await page.close(); }
  }
}

async function main() {
  const browser = await chromium.launch({ channel: 'msedge', headless: true });
  try {
    await checkBackgroundDrafts(browser);
    await checkDetailedSlideStyles(browser);
    await checkDesktopObjectControls(browser);
    await checkDesktopSlideRail(browser);
    await checkFocusedZoom(browser);
    console.log('PASS animated zoom keeps the selected chart, its axes and its toolbar in view');
    await checkReviewControls(browser);
    console.log('PASS narrow touch and desktop review counts, independent hit targets and compact actions');
    await checkGeneratedLayouts(browser);
    console.log('PASS generated cover, chart and summary layouts with zero, signed and small data ranges');
    await checkSlideZoom(browser);
    console.log('PASS cursor zoom, two-finger pinch, pan, hit targets and document coordinates across devices');
    await checkObjectCopies(browser);
    console.log('PASS independent object copies and reversible deletion via keyboard, menus and the compact inspector');
    await checkSlideLinks(browser);
    console.log('PASS compact desktop navigation and safe chat links to pages, objects and regions');
    await checkBlankPresentation(browser);
    console.log('PASS workspace blank deck, title entry, draft request, cancellation and save before page handoff');
    await checkReviewTools(browser);
    console.log('PASS full-deck layout checks, object focus, local comments and reviewed stale draft refresh');
    await checkSlideAlignment(browser);
    console.log('PASS alignment guides, cancellation, Alt bypass, Shift lock and quick history with or without a panel');
    await checkInsertHandoff(browser);
    console.log('Assistant requests wait for a confirmed save and retain their draft on failure');
    await checkSlideData(browser);
    console.log('Pasted chart and table data, native shapes, validation and undo survive a desktop to phone round trip');
    await checkDeckReview(browser);
    console.log('Deck review keeps targets, page order, filters and selections through failed saves and retries');
    await checkSlideCapture(browser);
    const page = await browser.newPage({ viewport, isMobile: true, hasTouch: true });
    await openOffice(page, 'pptx', [{ title: 'Review this slide', body: ['Slide content'] }]);
    await page.getByRole('button', { name: labels.editor.format, exact: true }).tap();
    const inspector = page.locator('.slide-editor-panel');
    await inspector.evaluate((node) => Promise.all(node.parentElement.getAnimations().map((animation) => animation.finished)));
    const compact = (await inspector.boundingBox()).height;
    await page.getByRole('button', { name: labels.editor.expandPanel, exact: true }).tap();
    await inspector.evaluate((node) => Promise.all(node.parentElement.getAnimations().map((animation) => animation.finished)));
    assert.ok((await inspector.boundingBox()).height > compact + 90);
    assert.ok((await page.locator('.stage .slide').boundingBox()).height > 120);
    await page.getByRole('button', { name: labels.editor.collapsePanel, exact: true }).tap();
    await selectCommentRegion(page);

    await page.locator('.stage .shape').filter({ hasText: 'Slide content' }).tap();
    const note = page.getByRole('textbox', { name: labels.placeholder });
    await note.fill('Keep this draft');
    const originalTop = await note.evaluate((node) => node.getBoundingClientRect().top);
    // Simulate both layout and visual viewports shrinking when the keyboard appears.
    await page.setViewportSize({ width: 400, height: 235 });
    await expectCommentInView(page);
    await page.setViewportSize({ width: 400, height: 125 });
    await expectCommentInView(page);
    assert.equal(await note.evaluate((node) => node === document.activeElement), true);
    await page.setViewportSize(viewport);
    await page.waitForFunction((top) => document.querySelector('#comment textarea').getBoundingClientRect().top === top,
      originalTop, { timeout: 2500 });
    assert.equal(await note.inputValue(), 'Keep this draft');
    await page.getByRole('button', { name: labels.cancel }).tap();

    const slide = await page.locator('.stage .slide').boundingBox();
    await page.mouse.move(slide.x + slide.width * .2, slide.y + slide.height * .5);
    await page.mouse.down();
    await page.mouse.move(slide.x + slide.width * .8, slide.y + slide.height * .9, { steps: 4 });
    await page.mouse.up();
    await note.fill('Check this region');
    // Shrink only the visual viewport while the layout viewport keeps its original size.
    const session = await page.context().newCDPSession(page);
    await session.send('Emulation.setPageScaleFactor', { pageScaleFactor: 2 });
    await page.waitForFunction(() => visualViewport.height < innerHeight);
    await expectCommentInView(page);
    assert.equal(await note.inputValue(), 'Check this region');
    await page.getByRole('button', { name: labels.add }).tap();
    await session.send('Emulation.setPageScaleFactor', { pageScaleFactor: 1 });
    assert.equal(await page.locator('.slide-editor-comment p').innerText(), 'Check this region');
    await page.getByRole('checkbox', { name: labels.editor.queueComment }).check();
    await savePresentation(page, labels.editor.saveAndQueue + ' (1)');
    const [entry] = await page.evaluate(() => JSON.parse(window.getOfficeSlideCommentBatch()));
    assert.ok(entry.target.bounds.w > 0 && entry.target.bounds.h > 0);
    assert.equal(entry.comment, 'Check this region');
    await page.evaluate(() => window.ackOfficeSlideCommentBatch(''));
    console.log('Office annotation stays visible after layout and visual viewport changes');
    await page.close();

    await checkMouseHighlight(browser);
    await checkPresentationEdits(browser);
    console.log('PPT formatting, image and gradient backgrounds, undo/redo and object-anchored comments survive saving');
    await checkWholeTextFormatting(browser);
    console.log('Whole-box, caret, range and initially empty text styles survive reopening');
    await checkInlineTextAndDirectInserts(browser);
    console.log('Inline text, range formatting, hyperlinks and direct insertion survive reopening the PPTX');
    await checkContextFormatting(browser);
    console.log('Contextual type and shape formatting share the inspector and survive reopening the PPTX');
    await checkMobileInspector(browser);
    console.log('The phone inspector keeps layers visible and background controls compact with themed tap feedback');
    await checkSlideMotion(browser, true);
    await checkSlideMotion(browser, false);
    console.log('PPT panels, thumbnails and slide navigation have intermediate motion on touch and desktop');
    await checkSlideOrder(browser, 980);
    await checkSlideOrder(browser, 680, true);
    await checkSlideOrder(browser, 320, true);
    console.log('Slide order, undo/redo and slide comments survive saving on desktop and touch layouts');
    await checkInserts(browser, 320);
    await checkInserts(browser, 390);
    await checkInserts(browser, 680);
    await checkInserts(browser, 980);
    console.log('Direct insertion and the Agent insertion requests work across touch and desktop layouts');
    console.log('PowerPoint mouse highlight matches the click target and clears during region selection');
    await checkSheetAnnotation(browser);
    console.log('Excel highlights the hit cell and clears the addressed range after cancelling or saving');
    await checkWordAnnotation(browser);
    console.log('Word keeps the selected text highlighted while the comment has focus');
  } finally {
    await browser.close();
  }
}

main().catch((error) => { console.error(error); process.exitCode = 1; });
