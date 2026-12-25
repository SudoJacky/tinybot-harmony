const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const assert = require('node:assert/strict'), zlib = require('node:zlib');
const { TextEncoder, TextDecoder } = require('node:util');
const root = path.resolve(__dirname, '..');
const { compileModule } = require('./arkts-test.cjs');
const files = new Map(), writes = [], removed = [], released = [], draws = [], captureOrder = [];
const exportLogs = [];
const encoded = [], decoded = [];
let destination = 'saved', captureFailure = false, uuid = 0, packFailure = false;
const png = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a1ioAAAAASUVORK5CYII=', 'base64');
const buffer = value => { const b = Buffer.from(value); return b.buffer.slice(b.byteOffset, b.byteOffset + b.byteLength); };
const io = {
  OpenMode: {}, access: async name => files.has(name),
  open: async name => ({ fd: name }), close: async () => {}, unlink: async name => { removed.push(name); files.delete(name); }
};
const image = {
  PixelMapFormat: {}, AlphaType: {},
  createImagePacker: () => ({ packToData: async pixel => {
    encoded.push(pixel.final ? 'result' : 'capture');
    if (pixel.final && packFailure) throw Error('encoder failed');
    return buffer(png);
  }, release: async () => released.push('packer') }),
  createPixelMapSync: options => ({ final: true, options, release: async () => released.push('result') }),
  createImageSource: fd => ({ getImageInfo: async () => ({ size: { width: 400, height: 800 } }),
    createPixelMap: async () => {
      decoded.push(fd);
      return { fd, release: async () => released.push(fd) };
    },
    release: async () => released.push('source') })
};
const native = {
  '@kit.BasicServicesKit': {},
  '@kit.AbilityKit': {}, '@kit.ImageKit': { image },
  '@kit.ArkGraphics2D': { drawing: { Canvas: class { drawColor() {} drawImageRect(pixel, rect) { draws.push(rect); } } } },
  '@kit.CoreFileKit': { fileIo: io, picker: { DocumentViewPicker: class { async save() { return destination ? [destination] : []; } } } },
  '@kit.ShareKit': {}, '@kit.MediaLibraryKit': {},
  '@kit.ArkTS': { util: { generateRandomUUID: () => 'id-' + ++uuid,
    TextEncoder: class { encodeInto(value) { return new TextEncoder().encode(value); } },
    TextDecoder: class { constructor(...args) { this.decoder = new TextDecoder(...args); } decodeToString(value) { return this.decoder.decode(value); } } } }
};
const cache = new Map();
function load(name) {
  if (cache.has(name)) return cache.get(name);
  if (name === 'model/Diagnostics') return { Diagnostics: { log: (...args) => exportLogs.push(args) } };
  if (name === 'model/I18n') return { t: (s, values = []) => s.replace(/\{(\d+)\}/g, (_, n) => values[+n]) };
  if (name === 'services/FileBytes') return {
    readBoundedFile: async path => buffer(files.get(path)),
    writeBytes: async (name, bytes) => { writes.push(name); files.set(name, Buffer.from(bytes)); }
  };
  if (name === 'services/Attachments') return {
    ...load('services/FileBytes'),
    readBounded: async fd => buffer(files.get(fd)),
    Attachments: { path: item => item.path }
  };
  const exports = {}; cache.set(name, exports);
  const source = fs.readFileSync(path.join(root, 'entry/src/main/ets', name + '.ets'), 'utf8');
  vm.runInNewContext(compileModule(source), {
    exports, Uint8Array, ArrayBuffer, DataView, console,
    require: id => native[id] || load(path.posix.normalize(path.posix.join(path.posix.dirname(name), id)))
  }, { filename: name });
  return exports;
}
function chunks(bytes) {
  const result = [];
  for (let at = 8; at < bytes.length;) {
    const size = bytes.readUInt32BE(at), type = bytes.toString('ascii', at + 4, at + 8);
    result.push({ type, raw: bytes.subarray(at, at + size + 12), data: bytes.subarray(at + 8, at + 8 + size) });
    at += size + 12;
  }
  return result;
}
function crc32(bytes) {
  let c = 0xffffffff;
  for (const b of bytes) { c ^= b; for (let k = 0; k < 8; k++) c = (c >>> 1) ^ (c & 1 ? 0xedb88320 : 0); }
  return (c ^ 0xffffffff) >>> 0;
}
(async () => {
  const { exportMetadata, stampMarkdown, stampHtml, stampPng } = load('model/ExportMetadata');
  const { markdownBlocks } = load('model/Markdown');
  const metadata = exportMetadata('中文-uuid');
  const original = '# Title\n\n- **Bold**\n\n```html\n<!-- tinybot-export-aigc {} -->\n```\n';
  const stamped = stampMarkdown(original, metadata);
  assert.deepEqual(markdownBlocks(stamped), markdownBlocks(original));
  assert.equal(stampMarkdown(stamped, metadata), stamped, 're-export does not duplicate the marker');
  for (const prefix of ['---\ntitle: Test\n---\n', '\ufeff---\r\ntitle: Test\r\n---\r\n']) {
    const marked = stampMarkdown(prefix + original, metadata);
    assert.ok(marked.startsWith(prefix)); assert.equal(stampMarkdown(marked, metadata), marked);
  }
  const html = '<!doctype html>\n<!-- <head> -->\n<html lang="zh"><head data-note="a>b"><title>T</title></head><body><script>const h="<head>";</script>正文</body></html>';
  const markedHtml = stampHtml(html, metadata);
  assert.ok(markedHtml.includes('<head data-note="a>b">\n<meta name="AIGC"'));
  assert.ok(markedHtml.endsWith('<body><script>const h="<head>";</script>正文</body></html>'));
  assert.equal(stampHtml(markedHtml, metadata), markedHtml);
  assert.equal(stampHtml('<script>const s="<head>";</script>', metadata).split('\n\n')[1], '<script>const s="<head>";</script>');
  const markedPng = Buffer.from(stampPng(png, new TextEncoder().encode(JSON.stringify(metadata))));
  const originalChunks = chunks(png), markedChunks = chunks(markedPng);
  assert.deepEqual(markedChunks.filter(c => c.type !== 'iTXt').map(c => c.raw), originalChunks.map(c => c.raw));
  const itxt = markedChunks.find(c => c.type === 'iTXt');
  assert.equal(itxt.data.subarray(0, 9).toString('hex'), '414947430000000000');
  assert.deepEqual(JSON.parse(itxt.data.subarray(9).toString()), JSON.parse(JSON.stringify(metadata)));
  assert.equal(itxt.raw.readUInt32BE(itxt.raw.length - 4), crc32(itxt.raw.subarray(4, -4)));
  assert.deepEqual(zlib.inflateSync(Buffer.concat(markedChunks.filter(c => c.type === 'IDAT').map(c => c.data))),
    zlib.inflateSync(Buffer.concat(originalChunks.filter(c => c.type === 'IDAT').map(c => c.data))));
  assert.throws(() => stampPng(new Uint8Array(12), new Uint8Array()), /signature/);

  const { exportFile } = load('services/NativeActions');
  const context = { cacheDir: 'cache' };
  files.set('original', Buffer.from(original));
  assert.equal(await exportFile(context, 'original', 'chat.md', true), true);
  assert.ok(files.get('saved').toString().includes('tinybot-export-aigc')); assert.equal(files.get('original').toString(), original);
  for (const [name, ai] of [['user.md', false], ['data.csv', true], ['backup.json', false]]) {
    await exportFile(context, 'original', name, ai); assert.equal(files.get('saved').toString(), original);
  }
  files.set('html', Buffer.from(html)); await exportFile(context, 'html', 'page.html', true);
  assert.ok(files.get('saved').toString().includes('<meta name="AIGC"'));
  destination = ''; const count = writes.length;
  assert.equal(await exportFile(context, 'original', 'chat.md', true), false);
  assert.equal(writes.length, count); destination = 'saved';

  const { conversationSections } = load('model/ConversationExport');
  const { aiAssistedFile } = load('model/TurnFileChanges');
  const receipt = { status: 'complete', call: { function: { name: 'write_file', arguments: '{"path":"./page.html"}' } } };
  const long = '全文🙂'.repeat(2000);
  const thread = { id: 't', title: 'Long conversation', messages: [
    { role: 'user', content: 'first' },
    { role: 'assistant', modelRef: { providerId: 'provider', modelId: 'model-v1' }, content: long, steps: [{ content: long, tools: [receipt] }] },
    { role: 'user', content: 'last' }
  ] };
  const sections = conversationSections(thread);
  const { selectedConversation, sharingMessages, conversationMarkdown, conversationFileName } = load('model/ConversationShare');
  const selectable = { ...thread, messages: thread.messages.map((message, i) => ({ ...message, id: 'm' + i })) };
  const selected = selectedConversation(selectable, ['m2', 'm0']);
  assert.equal(selected.messages.map(message => message.id).join(','), 'm0,m2', 'selection retains conversation order');
  assert.equal(selected.messages.length, 2);
  const selectedImage = conversationSections(selected).map(section => section.text).join('\n');
  const selectedMarkdown = conversationMarkdown(selected);
  for (const output of [selectedImage, selectedMarkdown]) {
    assert.ok(output.includes('first') && output.includes('last'));
    assert.ok(!output.includes(long), 'unselected assistant must not leak into either format');
    assert.ok(output.includes('AI生成内容可能有误，请仔细鉴别。'));
  }
  selected.messages[0].content = 'changed';
  assert.equal(selectable.messages[0].content, 'first', 'export snapshot cannot mutate source messages');
  assert.throws(() => selectedConversation(selectable, []), /请至少选择/);
  assert.throws(() => selectedConversation(selectable, ['missing']), /请至少选择/);
  const manyMessages = Array.from({ length: 2000 }, (_, index) => ({ id: String(index), role: 'user', content: 'text' }));
  let selectionReads = 0;
  const manyIds = new Proxy(manyMessages.map(message => message.id).reverse(), {
    get(target, key, receiver) {
      if (typeof key === 'string' && /^\d+$/.test(key)) selectionReads++;
      return Reflect.get(target, key, receiver);
    }
  });
  const longSelection = selectedConversation({ ...selectable, messages: manyMessages }, manyIds);
  assert.equal(longSelection.messages.length, 2000);
  assert.equal(longSelection.messages[0].id, '0');
  assert.equal(selectionReads, 2000, 'each selection ID is read once');
  assert.equal(conversationFileName('a/b:c', 'png'), 'a_b_c.png');
  const processMessage = { id: 'answer', role: 'assistant', status: 'complete', error: 'PRIVATE diagnostic',
    content: 'PRIVATE narration\n\nFinal body', steps: [
      { content: 'PRIVATE narration', reasoningContent: 'PRIVATE thought', tools: [{
        status: 'complete', call: { id: 'tool', function: { name: 'read_web' } }, output: 'PRIVATE receipt'
      }] },
      { content: 'PRIVATE failed attempt', requestError: 'overflow', tools: [] },
      { content: 'Final body', reasoningContent: 'PRIVATE final thought', tools: [] }
    ] };
  const bodyOnly = selectedConversation({ title: 'Body only', messages: [processMessage] }, ['answer']);
  assert.equal(bodyOnly.messages[0].content, 'Final body');
  assert.ok(!JSON.stringify(bodyOnly).includes('PRIVATE'), 'share snapshot contains no process or reasoning fields');
  for (const output of [conversationSections(bodyOnly).map(section => section.text).join('\n'),
    conversationMarkdown({ title: 'Body only', messages: [processMessage] })]) {
    assert.ok(output.includes('Final body') && !output.includes('PRIVATE'));
  }
  assert.ok(processMessage.steps[0].reasoningContent, 'sharing does not mutate chat history');
  assert.equal(sharingMessages([{ ...processMessage, steps: [{ content: '', reasoningContent: 'thought only', tools: [] }] }]).length, 0);
  assert.equal(sharingMessages([{ ...processMessage, steps: [processMessage.steps[0]] }]).length, 0, 'no fallback to aggregate narration');
  assert.equal(sharingMessages([{ ...processMessage, steps: [{ content: 'invalid UI', uiValidation: 'failed', tools: [] }] }]).length, 0);
  assert.equal(sharingMessages([{ id: 'legacy', role: 'assistant', content: 'Legacy body' }])[0].content, 'Legacy body');
  assert.equal(sections.filter(s => s.kind === 'text' && !s.user).map(s => s.text).join(''), long);
  assert.equal(sections.at(-1).text, 'AI生成内容可能有误，请仔细鉴别。');
  assert.equal(sections.filter(s => s.kind === 'role').length, 3);
  const branded = conversationSections(thread, [{ id: 'provider', name: 'Provider name', presetId: 'deepseek' }]);
  const assistant = branded.find(s => s.kind === 'role' && !s.user);
  assert.equal(assistant.provider, 'Provider name'); assert.equal(assistant.model, 'model-v1');
  assert.equal(assistant.providerPreset, 'deepseek');
  assert.equal(branded.filter(s => s.bubbleStart).length, 2);
  assert.equal(branded.filter(s => s.bubbleEnd).length, 2);
  const preview = id => ({ status: 'complete', call: { id, function: { name: 'publish_preview' } },
    previewContent: '<div>preview</div>', output: '{"path":"chart.html","title":"Chart"}',
    previewScreenshot: { image: { name: id + '.jpg', mime: 'image/jpeg' }, width: 400, height: 1200 } });
  const previewSections = conversationSections({ title: 'Preview', messages: [{ id: 'answer', role: 'assistant', content: '',
    steps: [{ content: '', tools: [preview('old'), preview('latest')] }] }] });
  assert.equal(previewSections.filter(s => s.kind === 'attachment-image').length, 1);
  assert.equal(previewSections.find(s => s.kind === 'attachment-image').attachment.name, 'latest.jpg');
  assert.equal(previewSections.find(s => s.kind === 'attachment-image').imageRatio, 3);
  const code = 'line\n'.repeat(200);
  const codeSections = conversationSections({ title: 'Code', messages: [{ role: 'assistant', content: '```\n' + code + '```' }] });
  assert.equal(codeSections.filter(s => s.kind === 'code').map(s => s.text).join(''), code.slice(0, -1));
  assert.ok(codeSections.filter(s => s.kind === 'code').every(s => s.text.split('\n').length <= 61));
  const data = { threads: [thread] };
  assert.equal(await aiAssistedFile(data, 't', 'page.html'), true);
  assert.equal(await aiAssistedFile(data, 't', 'original.md'), false);
  assert.equal(await aiAssistedFile(data, 'another-workspace', 'page.html'), false);
  receipt.status = 'error'; assert.equal(await aiAssistedFile(data, 't', 'page.html'), false); receipt.status = 'complete';

  const { conversationImage } = load('services/ConversationImageExport');
  const capturePixel = (height = 40) => ({
    getImageInfo: async () => ({ size: { width: 720, height } }),
    getPixelBytesNumber: () => 720 * height * 4,
    release: async () => released.push('capture')
  });
  const capture = async section => {
    captureOrder.push(section.text);
    if (captureFailure && section.kind === 'footer') throw Error('snapshot failed');
    return capturePixel();
  };
  const writesBeforeImage = writes.length;
  const output = await conversationImage(context, sections, capture);
  assert.equal(captureOrder.length, sections.length); assert.equal(captureOrder.at(-1), sections.at(-1).text);
  assert.equal(draws.length, sections.length); assert.equal(draws.at(-1).bottom, sections.length * 40);
  assert.equal(output.width, 720); assert.equal(output.height, sections.length * 40);
  assert.deepEqual(encoded, ['result']);
  assert.deepEqual(decoded, []);
  assert.deepEqual(writes.slice(writesBeforeImage), [output.path]);
  assert.equal(released.filter(entry => entry === 'capture').length, sections.length);
  assert.ok(chunks(files.get(output.path)).some(c => c.type === 'iTXt'));
  assert.equal([...files.keys()].filter(name => name.startsWith('cache/')).length, 1, 'only final PNG remains');
  files.delete(output.path);

  const imageSection = { kind: 'attachment-image', user: true, text: 'portrait.jpg', attachment: { path: 'portrait.jpg' } };
  const longExportStart = draws.length;
  const longExport = await conversationImage(context, [sections[0], imageSection, sections.at(-1)], async section => {
    if (section.kind === 'attachment-image') assert.equal(section.imageRatio, 2);
    return capturePixel(3000);
  });
  assert.equal(longExport.height, 9000);
  assert.deepEqual(encoded.slice(1), ['capture', 'capture', 'result']);
  assert.equal(decoded.length, 2, 'only sections beyond the memory budget need decoding');
  assert.deepEqual(draws.slice(longExportStart).map(rect => rect.top), [0, 3000, 6000]);
  assert.ok(decoded.every(path => !files.has(path)));
  const { Cancellation } = load('services/Cancellation');
  const cancellation = new Cancellation(), progress = [];
  const releasesBeforeCancel = released.length;
  const filesBeforeCancel = [...files.keys()];
  const logsBeforeCancel = exportLogs.length;
  let captured = 0;
  await assert.rejects(conversationImage(context, sections, async () => {
    if (++captured === 3) cancellation.cancel();
    return { getImageInfo: async () => ({ size: { width: 720, height: 3000 } }),
      getPixelBytesNumber: () => 720 * 3000 * 4, release: async () => released.push('cancelled-capture') };
  }, undefined, { cancellation, onProgress: (completed, total) => progress.push([completed, total]) }), { code: 'CANCELLED' });
  assert.deepEqual(progress, [0, 1, 2].map(completed => [completed, sections.length * 2 + 1]));
  assert.equal(released.slice(releasesBeforeCancel).filter(entry => entry === 'cancelled-capture').length, 3);
  assert.deepEqual([...files.keys()], filesBeforeCancel, 'cancellation removes the spilled section');
  assert.equal(exportLogs.length, logsBeforeCancel);
  files.delete(longExport.path);

  captureFailure = true;
  const releasesBeforeFailure = released.length;
  await assert.rejects(conversationImage(context, sections, capture), /snapshot failed/);
  assert.equal(exportLogs.at(-1)[1], 'export'); assert.equal(exportLogs.at(-1)[2], 'image_failed');
  assert.equal(exportLogs.at(-1)[3].phase, 'capture');
  assert.equal(exportLogs.at(-1)[3].chunk, sections.length - 1);
  assert.equal(released.slice(releasesBeforeFailure).filter(entry => entry === 'capture').length, sections.length - 1);
  assert.equal([...files.keys()].filter(name => name.startsWith('cache/')).length, 0);
  const cleanupStart = released.length;
  let attempts = 0;
  await assert.rejects(conversationImage(context, sections, async () => {
    if (attempts++ === 2) throw Error('primary snapshot failure');
    return { getImageInfo: async () => ({ size: { width: 720, height: 200 } }),
      getPixelBytesNumber: () => 720 * 200 * 4,
      release: async () => { released.push('secondary'); throw Error('release failure'); } };
  }), /primary snapshot failure/);
  assert.deepEqual(released.slice(cleanupStart), ['secondary', 'secondary'], 'A failing release must not skip later images');
  captureFailure = false; packFailure = true;
  await assert.rejects(conversationImage(context, sections, capture), /encoder failed/);
  assert.equal(exportLogs.at(-1)[3].phase, 'encode');
  assert.equal([...files.keys()].filter(name => name.startsWith('cache/')).length, 0);
  packFailure = false;
  await assert.rejects(conversationImage(context, sections, async () => ({
    getImageInfo: async () => ({ size: { width: 720, height: 50000 } }), release: async () => released.push('too-large')
  })), /会话过长/);
  assert.equal([...files.keys()].filter(name => name.startsWith('cache/')).length, 0);
  console.log('PASS export-only Markdown/HTML metadata, PNG CRC/pixel payload, full transcript stitching and failure cleanup');
})().catch(error => { console.error(error); process.exitCode = 1; });
