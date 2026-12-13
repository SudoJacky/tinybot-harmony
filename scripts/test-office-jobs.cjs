const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { crc32, inflateRawSync } = require('node:zlib');
const { randomUUID, createHash } = require('node:crypto');

const studio = process.env.DEVECO_STUDIO_HOME || path.join(process.env.ProgramFiles, 'Huawei/DevEco Studio');
const ts = require(studio + '/sdk/default/openharmony/ets/build-tools/ets-loader/node_modules/typescript');
const root = path.resolve(__dirname, '../entry/src/main');
const library = fs.readFileSync(path.join(root, 'resources/rawfile/office/office.bundle.js'), 'utf8');
const cache = new Map();

function load(name) {
  const file = name + '.ets';
  if (cache.has(file)) return cache.get(file);
  const exports = {};
  cache.set(file, exports);
  const source = ts.transpileModule(fs.readFileSync(file, 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021, experimentalDecorators: true },
  }).outputText;
  vm.runInNewContext(source, { exports, setTimeout, clearTimeout, Observed: (type) => type, require: (id) => {
    if (id === '@kit.CryptoArchitectureKit') return { cryptoFramework: { createMd() {
      const hash = createHash('sha256');
      return { update({ data }) { hash.update(data); }, digest() { return { data: hash.digest() }; } };
    } } };
    if (id === '@kit.ArkTS') return { util: { generateRandomUUID: randomUUID, TextEncoder: class {
      encodeInto(text) { return Buffer.from(text, 'utf8'); }
    }, Base64Helper: class {
      async encodeToString(bytes) { return Buffer.from(bytes).toString('base64'); }
      async decode(value) { return Buffer.from(value, 'base64'); }
    } } };
    return load(path.resolve(path.dirname(file), id));
  } }, { filename: file });
  return exports;
}

function parts(bytes, binary = false) {
  const output = new Map();
  const end = bytes.length - 22;
  assert.equal(bytes.readUInt32LE(end), 0x06054b50);
  let offset = bytes.readUInt32LE(end + 16);
  const count = bytes.readUInt16LE(end + 10);
  for (let index = 0; index < count; index++) {
    assert.equal(bytes.readUInt32LE(offset), 0x02014b50);
    const length = bytes.readUInt16LE(offset + 28);
    const name = bytes.toString('utf8', offset + 46, offset + 46 + length);
    const local = bytes.readUInt32LE(offset + 42);
    assert.equal(bytes.readUInt32LE(local), 0x04034b50);
    const start = local + 30 + bytes.readUInt16LE(local + 26) + bytes.readUInt16LE(local + 28);
    const entry = bytes.subarray(start, start + bytes.readUInt32LE(offset + 20));
    const unpacked = bytes.readUInt16LE(offset + 10) === 8 ? inflateRawSync(entry) : entry;
    output.set(name, binary ? unpacked : unpacked.toString('utf8'));
    offset += 46 + length + bytes.readUInt16LE(offset + 30) + bytes.readUInt16LE(offset + 32);
  }
  return output;
}

function storedZip(entries) {
  const local = [];
  const central = [];
  let offset = 0;
  for (const [name, data] of entries) {
    const filename = Buffer.from(name);
    const crc = crc32(data);
    const header = Buffer.alloc(30);
    header.writeUInt32LE(0x04034b50);
    header.writeUInt16LE(20, 4);
    header.writeUInt32LE(crc, 14);
    header.writeUInt32LE(data.length, 18);
    header.writeUInt32LE(data.length, 22);
    header.writeUInt16LE(filename.length, 26);
    local.push(header, filename, data);
    const directory = Buffer.alloc(46);
    directory.writeUInt32LE(0x02014b50);
    directory.writeUInt16LE(20, 4);
    header.copy(directory, 6, 4, 30);
    directory.writeUInt32LE(offset, 42);
    central.push(directory, filename);
    offset += header.length + filename.length + data.length;
  }
  const end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50);
  end.writeUInt16LE(entries.size, 8);
  end.writeUInt16LE(entries.size, 10);
  end.writeUInt32LE(central.reduce((total, item) => total + item.length, 0), 12);
  end.writeUInt32LE(offset, 16);
  return Buffer.concat([...local, ...central, end]);
}

const call = (name, args) => ({ id: randomUUID(), type: 'function', function: { name, arguments: JSON.stringify(args) } });
const loadModule = (name) => load(path.join(root, 'ets', name));

async function main() {
  const { WorkspaceCode } = loadModule('services/WorkspaceCode');
  const { CodeExecutionTools } = loadModule('services/CodeExecutionTools');
  const { WorkspaceTools } = loadModule('services/WorkspaceTools');
  const { RuleTools } = loadModule('services/RuleTools');
  const { PresentTools } = loadModule('services/PresentTools');
  const { Cancellation } = loadModule('services/Cancellation');
  const { executeToolBatch } = loadModule('services/ToolExecution');
  const { OrchestrationTools } = loadModule('services/OrchestrationTools');
  const { toolReceipts, validateSteps } = loadModule('model/Agent');
  const { collectFileOperations } = loadModule('model/FileOperations');
  const files = new Map([['input.csv', Buffer.from('指标,数值\n中文,12')], ['notes.txt', Buffer.from('Original text')]]);
  const version = (bytes) => createHash('sha256').update(bytes).digest('hex');
  const read = (name, maximum) => {
    const bytes = files.get(name);
    if (!bytes) throw new Error('Input missing');
    if (maximum !== undefined && bytes.length > maximum) throw new Error('Input exceeds limit');
    return bytes;
  };
  const workspace = {
    async readJobInput(name, maximum) { return read(name, maximum); },
    async createJobOutput(name, bytes, cancellation, expectedVersion) {
      cancellation.check();
      if (expectedVersion !== undefined) {
        if (!files.has(name) || createHash('sha256').update(read(name)).digest('base64') !== expectedVersion) throw new Error('Draft changed');
      } else if (files.has(name)) throw new Error('Output exists');
      files.set(name, Buffer.from(bytes));
    },
    async read(name, _cancellation, maximum) {
      const bytes = read(name, maximum);
      return { path: name, content: bytes.toString('utf8'), version: version(bytes) };
    },
    async write(name, text, cancellation, guard) {
      cancellation.check();
      const existing = files.get(name);
      assert.equal(guard.version, existing ? version(existing) : null);
      const bytes = Buffer.from(text);
      files.set(name, bytes);
      return { path: name, bytes: bytes.length, written: true, version: version(bytes) };
    },
  };
  const executor = { async execute(source, catalog, invoke) {
    const tools = Object.fromEntries(JSON.parse(catalog).map(({ name }) => [name, async (args) => JSON.parse(await invoke(name, JSON.stringify(args)))]));
    try {
      // DevEco's Node may have these methods disabled. The app's vendored QuickJS includes them.
      const base64 = 'Uint8Array.fromBase64 = value => new Uint8Array(decode(value));' +
        'Uint8Array.prototype.toBase64 = function () { return encode(this); };';
      const result = await vm.runInNewContext(base64 + '(async function(){"use strict";' + source + '\n})()', {
        tools,
        decode: (value) => Buffer.from(value, 'base64'),
        encode: (value) => Buffer.from(value).toString('base64'),
      }, { timeout: 10000 });
      return JSON.stringify({ status: 'ok', result });
    } catch (error) { return JSON.stringify({ status: 'error', error: error.message }); }
  } };
  const workspaceCode = new WorkspaceCode(workspace, new WorkspaceTools(workspace), executor, async () => library, async (encoded) => {
    const slideCount = [...parts(Buffer.from(encoded, 'base64')).keys()].filter((name) => /^ppt\/slides\/slide\d+\.xml$/.test(name)).length;
    return JSON.stringify({ slideCount });
  }, async (bytes, cancellation) => {
    cancellation.check();
    assert.deepEqual(Buffer.from(bytes), files.get('generated-images/cover.webp'));
    return files.get('dot.png');
  });
  const codeTool = new CodeExecutionTools({ execute() { throw Error('Missing invocation context'); } }, workspaceCode);
  const readOnly = new RuleTools(codeTool, true);
  const research = {
    definitions: () => codeTool.definitions(),
    execute: (incoming, signal, context) => codeTool.execute(incoming, signal, { ...context, workspaceWrite: 'text' }),
  };
  const full = new OrchestrationTools(codeTool, executor);
  async function dispatch(incoming, tools = codeTool, checkpoint = async () => {}) {
    const step = { content: '', tools: [{ call: incoming, status: 'pending', output: '' }] };
    await executeToolBatch(step, 0, tools, tools.definitions(), new Cancellation(), { checkpoint, event: () => {} });
    validateSteps([step]);
    return step.tools[0];
  }
  const run = (code, input, tools) => dispatch(call('execute_code', { code, input }), tools);
  const write = (output, expression, input = {}, tools) =>
    run('return await workspace.write(input.output, ' + expression + ');', { ...input, output }, tools);
  const success = (receipt) => {
    assert.equal(receipt.status, 'complete', receipt.output);
    return JSON.parse(receipt.output);
  };
  const failure = (receipt, error) => {
    assert.equal(receipt.status, 'failed', receipt.output);
    assert.match(receipt.output, error);
  };

  const pure = await run('return [input, typeof tools, typeof ALL_TOOLS, typeof require];', { values: [1, 2] }, readOnly);
  assert.deepEqual(success(pure).result, [{ values: [1, 2] }, 'undefined', 'undefined', 'undefined']);
  assert.equal(pure.children, undefined);
  const workbook = 'office.xlsx([{name:"数据",rows:office.text(await workspace.read(input.source)).split("\\n").map(line=>line.split(",")).concat([[true,2,{formula:"SUM(B3:B3)"}]])},{name:"其他",rows:[[0]]}])';
  const sheet = await write('data.xlsx', workbook, { source: 'input.csv' });
  assert.deepEqual(success(sheet).result, { path: 'data.xlsx', bytes: files.get('data.xlsx').length, written: true });
  assert.deepEqual(Array.from(sheet.children, ({ call: item }) => JSON.parse(item.function.arguments)), [{ path: 'input.csv' }, { path: 'data.xlsx' }]);
  assert.equal(JSON.stringify(collectFileOperations(toolReceipts([sheet]))), '{"readFiles":["input.csv"],"modifiedFiles":["data.xlsx"]}');
  const officeDoc = 'office.docx([{heading:"报告",level:2},{text:"收入 & 支出"},{table:[["项目","值"],["示例","2"]]}])';
  const deck = 'office.pptx([{title:"第一张",body:["一","二"]},{title:"第二张",body:["报告 & 原始数据"]}])';
  success(await write('report.docx', officeDoc));
  success(await write('deck.pptx', deck));

  success(await write('data-edited.xlsx', 'office.editXlsx(await workspace.read(input.source),[{sheet:"数据",cell:"b2",value:19},{sheet:"数据",cell:"AA5",value:"完成"}])', { source: 'data.xlsx' }));
  success(await write('report-edited.docx', 'office.editDocx(await workspace.read(input.source),[{find:"收入 & 支出",replace:"净收入"}])', { source: 'report.docx' }));
  success(await write('deck-edited.pptx', 'office.editPptx(await workspace.read(input.source),[{slide:2,find:"报告 & 原始数据",replace:"修订版"}])', { source: 'deck.pptx' }));
  const presentationPath = 'ppt/presentation.xml';
  const sectionDeck = parts(files.get('deck.pptx'), true);
  const presentation = sectionDeck.get(presentationPath).toString('utf8');
  const [first, second] = [...presentation.matchAll(/<p:sldId id="(\d+)"/g)].map((match) => match[1]);
  assert.ok(first && second);
  const sectionList = '<p:extLst><p:ext uri="{521415D9-36F7-43E2-AB2F-B90AF26B5E84}">' +
    '<p14:sectionLst xmlns:p14="http://schemas.microsoft.com/office/powerpoint/2010/main">' +
    `<p14:section name="First" id="{00000000-0000-4000-8000-000000000001}"><p14:sldIdLst><p14:sldId id="${first}"/></p14:sldIdLst></p14:section>` +
    `<p14:section name="Second" id="{00000000-0000-4000-8000-000000000002}"><p14:sldIdLst><p14:sldId id="${second}"/></p14:sldIdLst></p14:section>` +
    '</p14:sectionLst></p:ext></p:extLst>';
  sectionDeck.set(presentationPath, Buffer.from(presentation.replace('</p:presentation>', sectionList + '</p:presentation>')));
  files.set('sections.pptx', storedZip(sectionDeck));
  success(await write('sections-reordered.pptx',
    'office.editPptx(await workspace.read("sections.pptx"),[{slideId:input.id,moveSlide:1}])', { id: first }));
  const reordered = parts(files.get('sections-reordered.pptx'));
  const newOrder = reordered.get(presentationPath);
  const slideIds = (content, prefix) => [...content.matchAll(new RegExp(`<${prefix}:sldId id="(\\d+)"`, 'g'))].map((match) => match[1]);
  assert.deepEqual(slideIds(newOrder, 'p'), [second, first]);
  assert.deepEqual(slideIds(newOrder, 'p14'), [second, first]);
  const movedPage = success(await run('return office.inspectPptx(await workspace.read("sections-reordered.pptx"),2);', {})).result;
  assert.equal(movedPage.slideId, first);
  assert.equal(movedPage.slideCount, 2);
  assert.match(newOrder, /name="First"[^>]*><p14:sldIdLst\s*\/>/);
  for (const name of ['ppt/_rels/presentation.xml.rels', 'ppt/slides/slide1.xml', 'ppt/slides/slide2.xml']) {
    assert.equal(reordered.get(name), sectionDeck.get(name).toString('utf8'));
  }
  success(await write('sections-inserted.pptx',
    'office.editPptx(await workspace.read("sections-reordered.pptx"),[{slideId:input.id,insertSlide:{blank:true}}])', { id: second }));
  const inserted = parts(files.get('sections-inserted.pptx')).get(presentationPath);
  const insertedIds = slideIds(inserted, 'p');
  assert.equal(insertedIds.length, 3);
  assert.deepEqual([insertedIds[0], insertedIds[2]], [second, first]);
  assert.deepEqual(slideIds(inserted, 'p14'), insertedIds);
  failure(await write('invalid-move.pptx', 'office.editPptx(await workspace.read("sections.pptx"),[{slide:1,moveSlide:-1}])'),
    /Slide movement is outside the presentation/);
  const templated = success(await run(`
    const slides = [{layout:"cover",title:"财报",metrics:[{value:"62.2 亿",label:"自由现金流"}]},
      {layout:"chart",title:"自由现金流",points:["经营现金流稳定"],charts:[{chart:"bar",categories:["2024","2025"],series:[{name:"自由现金流",values:[3.581,6.220]}]}]}];
    const bytes = office.pptx({slides});
    await workspace.write("draft.pptx", bytes);
    const original = await workspace.read("draft.pptx");
    const revised = office.editPptx(original, [{slide:2,element:"point-1",changes:{text:"资本开支下降 25%"}}]);
    return { review: await workspace.reviewPptx(revised), edited: await workspace.write("draft.pptx", revised, {replace:true}) };
  `, {}));
  assert.deepEqual(templated.result.review, { slideCount: 2 });
  assert.equal(templated.result.edited.written, true);
  assert.match(parts(files.get('draft.pptx')).get('ppt/slides/slide2.xml'), /资本开支下降 25%/);
  failure(await run('return workspace.write("draft.pptx", office.pptx([{title:"Overwrite"}]), {replace:true});', {}), /before revising/);
  const financialCheck = success(await run(`
    const source = "https://www.sec.gov/Archives/edgar/data/1318605/000162828026003837/exhibit991.htm";
    const f = office.financials({source, series:[{id:"fcf",label:"自由现金流",unit:"USD billion",
      points:[7.561,4.357,3.581,6.220].map((value,i)=>({period:String(2022+i),value}))}]});
    const claims = [{id:"fcf",period:"2025",kind:"value",expected:6.22},
      {id:"fcf",period:"2025",kind:"yoy",expected:74,decimals:0},
      {id:"fcf",period:"2025",kind:"record",expected:true}];
    const wrong = f.verify(claims);
    claims[2].expected = false;
    return { rejected:wrong.failed, accepted:f.verify(claims), chart:f.chart(["fcf"],["2022","2025"]),
      source:f.point("fcf","2025").source };
  `, {})).result;
  assert.equal(financialCheck.rejected[0].previousPeak.value, 7.561);
  assert.equal(financialCheck.rejected[0].actual, false);
  assert.deepEqual(financialCheck.accepted, { ok: true, checked: 3, failed: [] });
  assert.deepEqual(financialCheck.chart.series[0].values, [7.561, 6.22]);
  assert.match(financialCheck.source, /sec\.gov/);
  failure(await run(`
    const f = office.financials({source:"https://example.com/filing",series:[{id:"rev",label:"Revenue",unit:"USD",
      points:[{period:"2022",value:10},{period:"2025",value:12}]}]});
    return f.verify([{id:"rev",period:"2025",kind:"record",expected:true}]);
  `, {}), /consecutive periods/);
  const get = (file, part) => parts(files.get(file)).get(part);
  assert.match(get('data.xlsx', 'xl/worksheets/sheet1.xml'), /<c r="B2" t="inlineStr">.*12.*<f>SUM\(B3:B3\)<\/f>/);
  assert.match(get('data-edited.xlsx', 'xl/worksheets/sheet1.xml'), /<c r="B2" t="n"><v>19<\/v>.*<c r="AA5" t="inlineStr">/);
  assert.equal(get('data.xlsx', 'xl/worksheets/sheet2.xml'), get('data-edited.xlsx', 'xl/worksheets/sheet2.xml'));
  assert.match(get('report.docx', 'word/document.xml'), /收入 &amp; 支出/);
  assert.match(get('report-edited.docx', 'word/document.xml'), /Heading2.*净收入.*<w:tbl>/);
  assert.equal(get('report.docx', 'word/styles.xml'), get('report-edited.docx', 'word/styles.xml'));
  assert.match(get('deck.pptx', 'ppt/slides/slide2.xml'), /报告 &amp; 原始数据/);
  assert.match(get('deck-edited.pptx', 'ppt/slides/slide2.xml'), /修订版/);
  assert.equal(get('deck.pptx', 'ppt/slides/slide1.xml'), get('deck-edited.pptx', 'ppt/slides/slide1.xml'));

  files.set('dot.png', Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jZioAAAAASUVORK5CYII=', 'base64'));
  files.set('generated-images/cover.webp', Buffer.from('UklGRiIAAABXRUJQVlA4IBYAAAAwAQCdASoBAAEADsD+JaQAA3AAAAAA', 'base64'));
  success(await write('styled.pptx', `office.pptx({
    theme:{name:"Coastal",fontFace:"Arial",background:"112233",text:"F8F2E4",accent:"50C8AD"},
    slides:[{elements:[
      {id:"badge",type:"shape",shape:"star5",x:1,y:1,w:2,h:2,fill:"accent",rotate:15},
      {id:"heading",type:"text",text:"Quarterly review",x:3,y:1,w:5,h:1,fontSize:36,bold:true},
      {id:"illustration",type:"image",x:8,y:1,w:3,h:3,alt:"Company illustration",data:await workspace.readSlideImage("generated-images/cover.webp")}
    ]},{elements:[]}]})`));
  const originalSlide = get('styled.pptx', 'ppt/slides/slide1.xml');
  const linked = parts(files.get('styled.pptx'), true);
  const linkedSlidePath = 'ppt/slides/slide1.xml';
  const linkedRelsPath = 'ppt/slides/_rels/slide1.xml.rels';
  linked.set(linkedSlidePath, Buffer.from(originalSlide.replace(/(<a:blip )r:embed=/, '$1r:link=')));
  const linkedRels = linked.get(linkedRelsPath).toString('utf8').replace(/Target="\.\.\/media\/[^"\r\n]+"/,
    'Target="https://example.invalid/cover.png" TargetMode="External"');
  assert.match(linkedRels, /TargetMode="External"/);
  linked.set(linkedRelsPath, Buffer.from(linkedRels));
  for (const name of linked.keys()) if (name.startsWith('ppt/media/')) linked.delete(name);
  files.set('linked.pptx', storedZip(linked));
  success(await write('linked-repaired.pptx', `office.editPptx(await workspace.read("linked.pptx"),[
    {slide:1,element:"illustration",changes:{data:await workspace.read("dot.png")}}])`));
  const repairedSlide = get('linked-repaired.pptx', linkedSlidePath);
  assert.match(repairedSlide, /<a:blip r:embed=/);
  assert.doesNotMatch(repairedSlide, /<a:blip[^>]*r:link=/);
  assert.ok([...parts(files.get('linked-repaired.pptx')).keys()].some((name) => /^ppt\/media\/.*\.png$/.test(name)));
  const sourceVersion = createHash('sha256').update(files.get('styled.pptx')).digest('base64');
  failure(await run('return await workspace.read("styled.pptx","stale");', {}), /FS_STALE_VERSION/);
  const batch = success(await run(`
    const original = await workspace.read("styled.pptx", input.version);
    const box = {x:1,y:1,w:3,h:2};
    const page = text => ({elements:[{...box,id:"title",type:"text",text}]});
    const revised = office.editPptx(original, [
      {slide:1, insertSlide:page("First addition")}, {slide:1, insertSlide:page("Second addition")},
      {slide:2, insert:[
        {...box,id:"caption",type:"text",text:"Summary"}, {...box,id:"arrow",type:"shape",shape:"rightArrow"},
        {...box,id:"photo",type:"image",data:await workspace.read("dot.png")},
        {...box,id:"mix",type:"chart",chart:"bar",categories:["Q1"],series:[{name:"Sales",values:[2]}]},
        {...box,id:"prices",type:"table",rows:[["Plan","Price"],["A & B",20]]}
      ]}
    ]);
    await workspace.write("batch.pptx", revised);
    return [2,3,4].map(n=>office.inspectPptx(revised,n));
  `, {version: sourceVersion})).result;
  assert.equal(batch[0].elements[0].text, 'First addition');
  assert.equal(batch[1].elements[0].text, 'Second addition');
  assert.equal(batch[2].slideCount, 4);
  assert.deepEqual(batch[2].elements.map(item => item.type), ['text','shape','image','chart','table']);
  assert.deepEqual(batch[2].elements[4].rows, [['Plan','Price'],['A & B','20']]);
  assert.equal(get('batch.pptx', 'ppt/slides/slide1.xml'), originalSlide);
  const tableEdit = success(await run(`
    const bytes = office.editPptx(await workspace.read("batch.pptx"),[{slide:4,element:"prices",changes:{rows:[["Revised"],[24]]}}]);
    return office.inspectPptx(bytes,4).elements[4].rows;
  `, {})).result;
  assert.deepEqual(tableEdit, [['Revised'],['24']]);
  const styledCells = parts(files.get('batch.pptx'), true);
  const tablePath = [...styledCells.keys()].find(path =>
    /^ppt\/slides\/slide\d+\.xml$/.test(path) && styledCells.get(path).includes('name="prices"'));
  const styledTable = styledCells.get(tablePath).toString('utf8')
    .replace(/<a:gridCol w="\d+"\/><a:gridCol w="\d+"\/>/, '<a:gridCol w="914400"/><a:gridCol w="1828800"/>')
    .replace('val="dk1"/></a:solidFill></a:rPr><a:t>20', 'val="accent2"/></a:solidFill></a:rPr><a:t>20');
  styledCells.set(tablePath, Buffer.from(styledTable));
  files.set('styled-table.pptx', storedZip(styledCells));
  const editTable = 'office.editPptx(await workspace.read("styled-table.pptx"),[{slide:4,element:"prices",' +
    'changes:{w:8,h:2,rows:[["Plan","Price"],["A & B",26]]}}])';
  success(await write('revised-table.pptx', editTable));
  const tableXml = get('revised-table.pptx', tablePath);
  assert.match(tableXml, /<a:gridCol w="2438400"\/><a:gridCol w="4876800"\/>/);
  assert.match(tableXml, /<a:tr h="914400">.*A &amp; B.*val="accent2"\/><\/a:solidFill><\/a:rPr><a:t[^>]*>26<\/a:t>/s);
  styledCells.set(tablePath, Buffer.from(styledTable.replace('<a:tc>', '<a:tc gridSpan="2">')));
  files.set('styled-table.pptx', storedZip(styledCells));
  failure(await write('bad-table.pptx', editTable), /without losing its structure/);
  console.log('PASS PowerPoint table run styles, unequal cell dimensions and merged-cell protection');
  console.log('PASS all six PPT insertions, original slide anchors, editable tables and stale review protection');
  const theme = get('styled.pptx', 'ppt/theme/theme1.xml');
  assert.match(theme, /<a:accent1><a:srgbClr val="50C8AD"/);
  assert.match(originalSlide, /name="badge".*prst="star5".*val="accent1"/);
  assert.match(originalSlide, /<p:pic>.*name="illustration".*r:embed="rIdTinybotImage1"/);
  assert.match(get('styled.pptx', 'ppt/slides/_rels/slide1.xml.rels'), /\.\.\/media\/slide1-4-1\.png/);
  const inspected = success(await run('return office.inspectPptx(await workspace.read("styled.pptx"),1);', {})).result;
  assert.deepEqual(inspected.elements.map(item => item.id), ['badge', 'heading', 'illustration']);
  assert.equal(inspected.elements[0].rotate, 15);
  success(await write('shared-image.pptx', `office.editPptx(await workspace.read("styled.pptx"),[
    {slide:1,element:"illustration",changes:{duplicate:{id:"photo_copy",x:5,y:1}}},
    {slide:1,element:"illustration",changes:{remove:true}}])`));
  const shared = 'ppt/media/slide1-4-1.png';
  const links = 'ppt/slides/_rels/slide1.xml.rels';
  assert.deepEqual(parts(files.get('shared-image.pptx'), true).get(shared), parts(files.get('styled.pptx'), true).get(shared));
  assert.match(get('shared-image.pptx', 'ppt/slides/slide1.xml'), /name="photo_copy".*r:embed="rIdTinybotImage1"/);
  assert.match(get('shared-image.pptx', links), /slide1-4-1\.png/);
  success(await write('no-photo.pptx', `office.editPptx(await workspace.read("shared-image.pptx"),[
    {slide:1,element:"photo_copy",changes:{remove:true}}])`));
  assert.doesNotMatch(get('no-photo.pptx', links), /slide1-4-1\.png/);
  assert.equal(parts(files.get('no-photo.pptx')).has(shared), false);
  console.log('PASS shared slide images remain accessible until the last picture is removed');
  success(await write('styled-edited.pptx', `office.editPptx(await workspace.read("styled.pptx"),[
    {slide:1,element:"badge",changes:{x:2,shape:"diamond",fill:"accent2"}},
    {slide:1,element:"heading",changes:{text:"Updated & ready",color:"text"}},
    {slide:1,element:"illustration",changes:{x:9,data:await workspace.read("dot.png")}}
  ],{theme:{accent2:"DA784F"}})`));
  const revised = get('styled-edited.pptx', 'ppt/slides/slide1.xml');
  assert.match(revised, /name="badge".*x="1828800".*prst="diamond".*val="accent2"/);
  assert.match(revised, /Updated &amp; ready/);
  assert.match(revised, /name="illustration".*r:embed="rIdTinybotImage2"/);
  assert.match(get('styled-edited.pptx', 'ppt/theme/theme1.xml'), /<a:accent2><a:srgbClr val="DA784F"/);
  assert.equal(get('styled-edited.pptx', 'ppt/slides/slide2.xml'), get('styled.pptx', 'ppt/slides/slide2.xml'));
  assert.equal(get('styled.pptx', 'ppt/slides/slide1.xml'), originalSlide);
  failure(await write('missing-object.pptx', 'office.editPptx(await workspace.read("styled.pptx"),[{slide:1,element:"missing",changes:{x:2}}])'), /Expected one slide element/);
  console.log('PASS editable PPT theme, vector shape, image relationships, element inspection and targeted copy edits');
  success(await write('charts.pptx', `office.pptx({theme:{accent:"219875",accent2:"C16A59"},slides:[{elements:[
    {id:"revenue",type:"chart",chart:"bar",x:1,y:1,w:5,h:3,title:"Revenue",categories:["Q1","Q2"],
      series:[{name:"East",values:[8,13]},{name:"West",values:[-3,10]}]},
    {id:"trend",type:"chart",chart:"line",x:6,y:1,w:5,h:3,categories:["Q1","Q2"],series:[{name:"Sales",values:[5,9]}]},
    {id:"mix",type:"chart",chart:"doughnut",x:3,y:4,w:5,h:3,categories:["East","West"],series:[{name:"Mix",values:[5,8]}]}
  ]}]})`));
  const chartParts = parts(files.get('charts.pptx'));
  const slideChart = (number) => 'ppt/charts/tinybot-slide1-' + number + '.xml';
  assert.match(chartParts.get('ppt/slides/slide1.xml'), /<p:graphicFrame>.*name="revenue".*<c:chart/s);
  assert.match(chartParts.get(slideChart(2)), /<c:barChart>.*Sheet1!\$C\$2:\$C\$3/s);
  assert.match(chartParts.get(slideChart(3)), /<c:lineChart>/);
  assert.match(chartParts.get(slideChart(4)), /<c:doughnutChart>.*<c:dPt>/s);
  const workbookBytes = parts(files.get('charts.pptx'), true).get('ppt/embeddings/tinybot-slide1-2.xlsx');
  assert.match(parts(workbookBytes).get('xl/worksheets/sheet1.xml'), /<c r="C2" t="n"><v>-3<\/v>/);
  const charts = success(await run('return office.inspectPptx(await workspace.read("charts.pptx"),1);', {})).result.elements;
  assert.deepEqual(charts.map((item) => [item.id, item.chart]), [['revenue','bar'],['trend','line'],['mix','doughnut']]);
  assert.deepEqual(charts[0].series[1].values, [-3,10]);
  success(await write('chart-copy.pptx', `office.editPptx(await workspace.read("charts.pptx"),[
    {slide:1,element:"revenue",changes:{duplicate:{id:"revenue_copy",x:1.1,y:0.9}}},
    {slide:1,element:"revenue_copy",changes:{title:"Copy only",series:[{name:"Copy",values:[4,15]}]}}])`));
  const copies = parts(files.get('chart-copy.pptx'), true);
  assert.doesNotMatch(get('chart-copy.pptx', slideChart(2)), /Copy only/);
  assert.match(get('chart-copy.pptx', slideChart(5)), /Copy only/);
  assert.match(parts(copies.get('ppt/embeddings/tinybot-slide1-5.xlsx')).get('xl/worksheets/sheet1.xml'), /<v>15<\/v>/);
  success(await write('chart-remove.pptx', `office.editPptx(await workspace.read("chart-copy.pptx"),[
    {slide:1,objectId:"5",changes:{remove:true}}])`));
  const removedChart = parts(files.get('chart-remove.pptx'), true);
  for (const path of [slideChart(5),'ppt/embeddings/tinybot-slide1-5.xlsx','ppt/charts/_rels/tinybot-slide1-5.xml.rels'])
    assert.ok(!removedChart.has(path), path);
  assert.doesNotMatch(get('chart-remove.pptx','ppt/slides/_rels/slide1.xml.rels'), /tinybot-slide1-5/);
  assert.doesNotMatch(get('chart-remove.pptx','[Content_Types].xml'), /tinybot-slide1-5/);
  const afterDelete = success(await run(`
    const restored = office.editPptx(await workspace.read('chart-remove.pptx'),[
      {slide:1,insert:[{type:'text',id:'newTitle',text:'Next',x:1,y:1,w:1,h:1}]}]);
    return office.inspectPptx(restored,1).elements.map(x=>x.objectId);`, {})).result;
  assert.deepEqual(afterDelete, ['2','3','4','6'], 'A saved annotation must never point to a later object');
  failure(await write('bad-copy.pptx', `office.editPptx(await workspace.read("charts.pptx"),[
    {slide:1,element:"revenue",changes:{duplicate:{id:"mix",x:1,y:1}}}])`), /unique ID/);
  success(await write('chart-revised.pptx', `office.editPptx(await workspace.read("charts.pptx"),[
    {slide:1,element:"revenue",changes:{x:2,title:"Revised",colors:["4472C4"],
      series:[{name:"East",values:[10,15]}]}}])`));
  assert.match(get('chart-revised.pptx', slideChart(2)), /Revised.*4472C4/s);
  const revisedSheet = parts(parts(files.get('chart-revised.pptx'), true).get('ppt/embeddings/tinybot-slide1-2.xlsx'))
    .get('xl/worksheets/sheet1.xml');
  assert.match(revisedSheet, /<c r="B2" t="n"><v>10<\/v>.*<c r="B3" t="n"><v>15<\/v>/s);
  assert.doesNotMatch(revisedSheet, /<c r="C[123]"/);
  assert.equal(get('chart-revised.pptx', slideChart(3)), chartParts.get(slideChart(3)));
  const updatedCharts = success(await run('return office.inspectPptx(await workspace.read("chart-revised.pptx"),1);', {})).result.elements;
  assert.equal(updatedCharts[0].x, 2);
  assert.deepEqual(updatedCharts[0].series[0].values, [10,15]);
  console.log('PASS native PowerPoint charts, embedded data workbook, inspection and targeted chart revision');

  failure(await write('report.docx', officeDoc), /Output exists/);
  failure(await write('../bad.docx', officeDoc), /路径|path/);
  failure(await write('wrong.xlsx', officeDoc), /does not match/);
  failure(await write('missing.docx', 'office.editDocx(await workspace.read("report.docx"),[{find:"不存在",replace:"A"}])'), /did not match/);
  failure(await write('bad.docx', 'new Uint8Array([80,75,3,4])'), /Office ZIP/);
  failure(await write('denied.docx', officeDoc, {}, readOnly), /PERMISSION_DENIED/);
  failure(await write('denied.txt', '"new text"', {}, readOnly), /PERMISSION_DENIED/);
  failure(await write('research.docx', officeDoc, {}, research), /PERMISSION_DENIED/);
  success(await run('const old = await workspace.readText(input.path); return await workspace.write(input.path, old + " edited");',
    { path: 'notes.txt' }, research));
  assert.equal(files.get('notes.txt').toString(), 'Original text edited');
  const nested = await dispatch(call('orchestrate', { code: 'return await tools.execute_code({code:' +
    JSON.stringify('return await workspace.write("nested.txt", "nested");') + '});' }), full);
  success(nested);
  assert.equal(nested.children[0].children[0].status, 'complete');
  const deniedNested = await dispatch(call('orchestrate', { code: 'return await tools.execute_code({code:' +
    JSON.stringify('return await workspace.write("nested-denied.txt", "nested");') + '});' }), new OrchestrationTools(readOnly, executor));
  failure(deniedNested, /PERMISSION_DENIED/);
  assert.ok(!files.has('nested-denied.txt'));

  const partial = await run('await workspace.write("committed.txt", "kept"); throw Error("after write");');
  failure(partial, /after write/);
  assert.equal(files.get('committed.txt').toString(), 'kept');
  assert.equal(partial.children[0].status, 'complete');
  let checkpointed = false;
  await assert.rejects(dispatch(call('execute_code', { code: 'try { await workspace.write("blocked.txt", "a"); } catch {}' }), codeTool,
    async () => { if (checkpointed) throw Error('checkpoint failed'); checkpointed = true; }), /checkpoint failed/);
  assert.ok(!files.has('blocked.txt'));

  const limit = 20 * 1024 * 1024;
  const entries = new Map(Array.from(parts(files.get('report.docx')), ([name, text]) => [name, Buffer.from(text)]));
  const types = entries.get('[Content_Types].xml').toString('utf8');
  entries.set('[Content_Types].xml', Buffer.from(types.replace('</Types>',
    '<Default Extension="bin" ContentType="application/octet-stream"/></Types>')));
  entries.set('word/attachment.bin', Buffer.alloc(0));
  entries.set('word/attachment.bin', Buffer.alloc(limit - storedZip(entries).length, 0xab));
  const boundary = storedZip(entries);
  assert.equal(boundary.length, limit);
  files.set('boundary.docx', boundary);
  const large = await write('boundary-copy.docx', 'await workspace.read("boundary.docx")');
  assert.equal(success(large).result.bytes, limit);
  assert.deepEqual(files.get('boundary-copy.docx'), boundary);
  assert.ok(JSON.stringify(large).length < 2000, 'Receipts must not retain file bytes');
  failure(await run('await workspace.read("boundary.docx"); await workspace.read("input.csv");'), /exceeds limit/);
  failure(await write('too-large.docx', 'new Uint8Array(' + (limit + 1) + ')'), /output exceeds 20 MiB/);
  for (const path of ['wrong.xlsx', 'missing.docx', 'bad.docx', 'denied.docx', 'denied.txt', 'research.docx', 'too-large.docx']) assert.ok(!files.has(path));

  const delivery = new PresentTools(async (name) => { assert.ok(files.has(name)); return name; });
  const presented = await delivery.execute(call('present_files', { files: [{ path: 'deck-edited.pptx' }] }), new Cancellation());
  assert.deepEqual(JSON.parse(presented).files, [{ path: 'deck-edited.pptx' }]);
  console.log('PASS unified code, Office generation and copy edits, 20 MiB boundary, policy, durable receipts and delivery');
}

main().catch((error) => { console.error(error); process.exitCode = 1; });
