const assert = require('node:assert/strict');
const path = require('node:path');
const { createEtsLoader, compileModule } = require('./arkts-test.cjs');

// Exercise the production editor, receipt and tool adapters with only the
// filesystem, native runtime and platform bindings replaced.
let nextId = 0, execute, write, captured;
const writes = [];
const projectFiles = new Map();
const { TextDecoder } = require('node:util');
const kits = {
  '@kit.NetworkKit': { connection: {} },
  '@kit.ArkTS': { util: { generateRandomUUID: () => 'manual-' + ++nextId,
    TextEncoder: class { encodeInto(text) { return new Uint8Array(Buffer.from(text)); } },
    TextDecoder: { create(encoding, options) {
    const decoder = new TextDecoder(encoding, options);
    return { decodeToString: (bytes, options) => decoder.decode(bytes, options) };
  } } } },
  '@kit.CoreFileKit': { fileIo: { async write(fd, bytes, {offset}) {
    assert.equal(offset,0);
    projectFiles.set(fd,Buffer.from(bytes).toString());
    return bytes.byteLength;
  } } },
  testPlatform: {
    WorkspaceStore: class { pathFor(name) { return 'root/' + name; } },
    NativeWorkspaceFiles: class {
      constructor(name) { this.root = name; }
      async jobOutputConflicts(folder,signal) {
        signal.check();
        assert.equal(folder,'web-poll');
        return ['web-poll','web-poll-2','other'];
      }
      async createJobOutput(path, bytes, signal) {
        signal.check();
        if (projectFiles.has(path)) throw new Error('already exists');
        projectFiles.set(path, Buffer.from(bytes).toString());
      }
      async createJobOutputs(paths, signal, write, commit) {
        signal.check();
        for (const [index,path] of paths.entries()) await write(index,path);
        await commit();
      }
      async read(path,signal) {
        signal.check();
        return {path,content:projectFiles.get(path),version:'web-version'};
      }
      isShared(name) { return name === 'shared' || name.startsWith('shared/'); }
      async readJobInput(path, maximum, signal) {
        signal.check();
        assert.equal(maximum,128*1024);
        return path === 'pkg/package.json' ? Buffer.from('{"dependencies":{"vue":"^3.5.0"}}') : Buffer.from([0xff]);
      }
      async list(path, signal, offset) {
        signal.check();
        return {path, entries: [{kind:'file',name:'plot.csv'}, {kind:'directory',name:'shared'},
          {kind:'symlink',name:'link'}], nextOffset:offset+3};
      }
      write(name, source, signal, guard) {
        writes.push([this.root, name, source, guard.version]);
        return write();
      }
    },
    Diagnostics: { log() {} },
    linuxRuntime: { snapshot: () => ({ settings: { allowOutput: true } }), runTool(context, job, files, signal, scope, progress, web) {
      captured = { job, root: files.root, scope, web };
      return execute(progress);
    } }
  }
};
const load = createEtsLoader({ decorators: true, kits, globals: { setTimeout, clearTimeout }, transform(file, source) {
  if (['NativeWorkspaceFiles', 'Diagnostics', 'WorkspaceStore', 'LinuxWorkspace', 'LinuxRuntime'].includes(path.basename(file, '.ets'))) {
    return 'Object.assign(exports, require("testPlatform"));';
  }
  return source;
} });
const { LinuxScript, linuxQuote, insertScriptKey, scriptLines, scriptLineLabel } = load('viewmodel/LinuxScript');
const { LinuxScriptActions } = load('viewmodel/LinuxScriptActions');
const { LinuxWorkbenchState, commandFrom, linuxImportIssue, linuxReceiptQuote, linuxMappings, linuxRunDetails,
  linuxDuration, linuxInvocation, linuxTaskStatus, workspaceWebTask } = load('viewmodel/LinuxWorkbenchState');
const { markdownBlocks, linuxCodeLanguage } = load('model/Markdown');
const { ToolFailure, ToolResultError } = load('model/ToolFailure');
const { Cancellation, RunCancelledError } = load('services/Cancellation');
const { LinuxPackageDraft } = load('viewmodel/LinuxPackageDraft');
const { packageSpecs, packageName, checkPackages, packageNeedsNetwork, packagePlan } = load('model/LinuxPackages');
const { linuxFileLanguage, linuxLanguageLabel } = load('model/LinuxLanguage');

// Exercise the example's input handlers with the workspace restrictions.
function checkPacking(source) {
  let render;
  const vue = {
    createApp: component => ({mount: () => {render = component.render;}}),
    ref: value => ({value}),
    h(tag, props, children) {
      assert.notEqual(tag,'form','Form submission is blocked in a workspace preview');
      return {tag,props,children:children ?? props};
    }
  };
  require('node:vm').runInNewContext(compileModule(source),{
    document:{createElement:()=>({}),head:{append(){}}},exports:{},
    require:name=>{assert.equal(name,'vue');return vue;}
  },{contextCodeGeneration:{strings:false,wasm:false}});
  const controls = () => render().children.at(-1).children;
  const progress = () => render().children.find(node=>node.tag==='progress').props;
  controls()[0].props.onInput({target:{value:' 水杯 '}});
  controls()[0].props.onKeydown({key:'Enter',isComposing:true});
  assert.equal(progress().max,4);
  controls()[1].props.onClick();
  assert.equal(progress().max,5);
  assert.equal(controls()[0].props.value,'');
  controls()[0].props.onInput({target:{value:'水杯'}});
  assert.equal(controls()[1].props.disabled,true);
  controls()[0].props.onInput({target:{value:'护照'}});
  controls()[0].props.onKeydown({key:'Enter'});
  assert.equal(progress().max,6);
  render().children.find(node=>node.tag==='section').children.at(-1).children[0].props.onChange({target:{checked:true}});
  assert.equal(progress().value,2);
}

function webEditor() {
  for (const extension of ['js','mjs','cjs','jsx','ts','tsx']) {
    const path = 'src/main.' + extension;
    const language = ['js','mjs','cjs'].includes(extension) ? 'javascript' : 'tsx';
    assert.equal(linuxFileLanguage(path),language);
    const script = LinuxScript.fromFile(path,'console.log(42)','etag');
    assert.equal(script.inputDirectory(),'src');
    assert.equal(script.writeVersion(path),'etag');
    assert.equal(script.job().language,language);
    assert.equal(linuxLanguageLabel(language),language==='javascript'?'Node.js':'TSX');
    assert.equal(commandFrom(JSON.stringify({script:path})).language,language);
    assert.throws(() => script.addInput(path));
    script.addInputs(['src/color.ts','main.css','main.css']);
    assert.equal(script.inputs,'src/color.ts\nmain.css');
    assert.throws(() => script.addInputs(['other.svg','../bad']));
    assert.equal(script.inputs,'src/color.ts\nmain.css','batch selection is atomic');
    const reopened = LinuxScript.fromFile(path,'console.log(42)','etag');
    assert.ok(script.sameSavedEntry(reopened));
    assert.equal(script.sameSavedEntry(LinuxScript.fromFile(path,script.source,'changed')),false);
    assert.equal(script.sameSavedEntry(LinuxScript.fromFile('other.js',script.source,'etag')),false);
    assert.equal(script.sameSavedEntry(LinuxScript.fromCommand({source:script.source,language})),false);
    script.source+=';';
    assert.equal(script.sameSavedEntry(reopened),false);
    script.source=reopened.source;
    script.chooseLanguage('python');
    assert.equal(script.path,'src/main.py');
    assert.equal(script.writeVersion(script.destination()),null);
    script.chooseLanguage(language);
    assert.equal(script.destination(),path);
    assert.equal(script.writeVersion(script.destination()),'etag');
    script.path='src/other.py';
    script.chooseLanguage('shell');
    script.chooseLanguage(language);
    assert.equal(script.path, language === 'javascript' ? 'src/other.js' : 'src/other.tsx');
  }
  assert.throws(() => LinuxScript.fromFile('src/site.css','*{}','x'));
  const renamed = new LinuxScript();
  renamed.rename('scratch/web.mjs');
  assert.equal(renamed.language,'javascript');
  assert.equal(renamed.inputDirectory(),'','Uncreated directories may not exist yet');
  renamed.rename('scratch/web.tsx');
  assert.equal(renamed.language,'tsx');
  renamed.rename('scratch/web.');
  assert.equal(renamed.language,'tsx','Keep the language while editing an extension');
  const script = new LinuxScript();
  script.insertWebExample('palette.tsx');
  assert.ok(script.previewPage());
  assert.equal(script.webExample,false);
  assert.match(script.source,/getElementById/);
  assert.equal(script.job().outputPath,undefined);
  assert.equal(script.htmlExport().job().outputPath,'palette.html');
  assert.equal(script.outputs,'','export does not turn a preview draft into a file job');
  script.outputs='file.js';
  assert.equal(script.invalidConfig(),true);
  script.outputs='file.html\nsecond.html';
  assert.equal(script.invalidConfig(),true);
  script.outputs='out/site.html';
  assert.equal(script.previewPage(),false);
  assert.equal(script.job().outputPath,'out/site.html');
  assert.equal(script.job().outputPaths,undefined);
  const packing = new LinuxScript();
  packing.insertWebExample('packing.tsx');
  assert.match(packing.source,/import .*\bh\b.* from 'vue'/);
  assert.doesNotMatch(packing.source,/\btemplate\s*:|new Function\(/,'Exported pages cannot compile templates in the workspace preview');
  checkPacking(packing.source);
  assert.ok(packing.previewPage());
  const react = new LinuxScript();
  react.insertWebExample('split.tsx');
  assert.match(react.source,/react-dom\/client/);
  assert.ok(react.previewPage());
  const node = new LinuxScript();
  node.insertWebExample('server.js');
  assert.equal(node.job().language,'javascript');
  assert.equal(node.webExample,true);
  assert.match(node.source,/process.env.PORT/);
  assert.match(node.source,/0\.0\.0\.0/);
}

function packages() {
  const desk = new LinuxWorkbenchState();
  desk.bind('one','shared');
  const draft = desk.packages;
  desk.openPackages();
  assert.equal(desk.tab,'script');
  assert.equal(desk.back(),true);
  assert.equal(desk.tab,'terminal');
  assert.equal(desk.script.section,'');
  assert.equal(draft.changed(),false);
  assert.equal(packageSpecs(' a, b，@scope/name@1.2.3-rc.2\nx ').join(','),'a,b,@scope/name@1.2.3-rc.2,x');
  assert.equal(packageName('Some_name.Foo==1.2.3',false),'some-name-foo');
  for (const name of ['../x','/absolute','a b','--prefix','a;exit','@org/../x','@scope','x@latest','x@1','a\n',
    'x@git+https://host/path','javascript:foo','https://host/file','a'.repeat(161)]) {
    assert.throws(() => checkPackages({npm:[name],pip:[]}),name);
  }
  for (const name of ['-r','--index-url','foo[extras]','module @ ./x','pkg>=1','x==1?','foo/bar']) {
    assert.throws(() => checkPackages({npm:[],pip:[name]}),name);
  }
  assert.throws(() => checkPackages({npm:[],pip:['Django_DB','django-db']}));
  assert.throws(() => checkPackages({npm:['x','x@1.2.3'],pip:[]}));
  assert.throws(() => checkPackages({npm:Array.from({length:33},(_,i)=>'n'+i),pip:[]}));
  assert.throws(() => checkPackages({npm:[],pip:[]}));
  const snapshot = {key:'first',bytes:12345,npm:['react@19.1.0'],pip:[]};
  draft.loaded(snapshot);
  draft.add('react react-dom');
  assert.equal(draft.npm.join(' '),'react@19.1.0 react-dom');
  draft.add('react@19.2.0');
  assert.equal(draft.npm[0],'react@19.2.0');
  assert.equal(snapshot.npm[0],'react@19.1.0');
  assert.equal(draft.changed(),true);
  draft.input='--registry';
  assert.equal(draft.select('pip'),false);
  assert.equal(draft.manager,'npm');
  draft.input='@scope/plugin@0.1.0';
  assert.equal(draft.select('pip'),true);
  assert.ok(draft.npm.includes('@scope/plugin@0.1.0'));
  draft.add('humanize==4.12.3');
  draft.remove('humanize==4.12.3');
  assert.equal(draft.pip.length,0);
  desk.bind('two','shared');
  assert.equal(desk.packages,draft);
  desk.bind('two','private');
  assert.ok(desk.packages instanceof LinuxPackageDraft);
  assert.equal(desk.packages.count(),0);
  draft.loaded(snapshot);
  assert.equal(draft.npm.length,3,'returning preserves staged changes');
  draft.reset();
  assert.equal(draft.changed(),false);
  assert.equal(draft.count(),1);
  assert.throws(() => checkPackages({npm:['react@19.2.0'],pip:[]},snapshot));
  checkPackages(snapshot,{npm:['react'],pip:[]});
  const combined = { ...snapshot, key:'both', pip:['humanize==4.12.3'] };
  draft.loaded(combined);
  assert.equal(draft.needsNetwork(),false);
  draft.remove(combined.pip[0]);
  assert.equal(packagePlan(draft.plan(),combined).keep,'npm');
  assert.equal(draft.needsNetwork(),false,'Removing the entire pip tree is possible offline');
  draft.add('Jinja2');
  assert.equal(draft.needsNetwork(),true);
  const plan = packagePlan({npm:['vue'], pip:combined.pip}, combined);
  assert.equal(plan.keep,'pip');
  assert.equal(plan.npmMode,undefined,'No common pins, start with a fresh npm tree');
  const added = packagePlan({npm:combined.npm.concat('vue'),pip:combined.pip},combined);
  assert.equal(added.npmMode,'update');
  assert.equal(added.keep,'pip');
  assert.ok(packageNeedsNetwork(added));
  const many = { ...combined, npm:combined.npm.concat('vue@3.5.13') };
  const removed = packagePlan(combined,many);
  assert.equal(removed.npmMode,'prune');
  assert.equal(removed.keep,'pip');
  assert.equal(packageNeedsNetwork(removed),false);
  const multi = { ...many, pip:many.pip.concat('jinja2==3.1.6') };
  const trim = packagePlan(many,multi);
  assert.equal(trim.keep,'npm');
  assert.equal(trim.pipMode,'prune');
  assert.equal(packageNeedsNetwork(trim),false);
  const more = packagePlan(multi,many);
  assert.equal(more.pipMode,'update');
  assert.equal(packageNeedsNetwork(more,'npm'),false);
  assert.equal(packageNeedsNetwork(more,'pip'),true);
  const smaller = packagePlan(combined,multi);
  assert.equal(smaller.npmMode,'prune');
  assert.equal(smaller.pipMode,'prune');
  assert.equal(packageNeedsNetwork(smaller),false);
  assert.equal(packagePlan({npm:[],pip:['jinja2==3.1.5']},multi).pipMode,undefined);
  assert.equal(packageNeedsNetwork(packagePlan({npm:combined.npm,pip:['jinja2']},many)),true);
  assert.equal(packagePlan({npm:many.npm,pip:[]},many).npmMode,undefined);
  assert.equal(packageNeedsNetwork(plan),true);
  assert.equal(packageNeedsNetwork(packagePlan({npm:[],pip:combined.pip},combined)),false);
  assert.equal(packagePlan({npm:['vue'],pip:['jinja2']},combined).keep,undefined);
  const editor = new LinuxPackageDraft();
  editor.loaded(many);
  editor.forScript('python');
  assert.equal(editor.manager,'pip');
  assert.equal(editor.showStarter('humanize'),false);
  editor.forScript('tsx');
  assert.equal(editor.manager,'npm');
  assert.ok(editor.showStarter('react'),'Offer to complete the pair');
  editor.remove(many.npm[0]);
  assert.equal(editor.showStarter('react'),false,'Do not re-offer packages marked for removal');
  assert.deepEqual(Array.from(editor.rows(), row => row.change), ['remove','']);
  editor.forScript('python');
  assert.equal(editor.manager,'npm', 'Preserve a pending change when switching scripts');
  editor.restore(many.npm[0]);
  assert.deepEqual(Array.from(editor.npm), many.npm);
  assert.equal(editor.changed(),false, 'Undo restores the exact installed order and pins');
  editor.add('react@19.2.0 @scope/thing@^2.3.4');
  assert.deepEqual(Array.from(editor.rows(), row => row.change), ['update','','add']);
  editor.add('@scope/thing');
  assert.match(editor.notice,/已有/);
  assert.equal(editor.npm[2],'@scope/thing@^2.3.4');
  editor.restore(editor.rows()[0].installed);
  assert.equal(editor.npm[0],'react@19.1.0');
  assert.equal(editor.npm[2],'@scope/thing@^2.3.4');
  editor.reset();
  editor.forScript('python');
  editor.input='Jinja2==3.1.5';
  editor.forScript('javascript');
  assert.equal(editor.manager,'pip');
  editor.add();
  assert.equal(editor.showStarter('jinja2'),false);
  assert.equal(editor.needsNetwork('pip'),true);
  assert.deepEqual(Array.from(editor.rows(), row => row.change), ['','add']);
  editor.select('npm');
  assert.equal(editor.needsNetwork('npm'),false);
  assert.equal(editor.needsNetwork('pip'),true);
  assert.deepEqual(many.npm, ['react@19.1.0','vue@3.5.13']);
  const bundled = new LinuxPackageDraft();
  bundled.addStarter('react');
  assert.deepEqual([...bundled.npm], ['react@19.3.1','react-dom@19.3.1']);
  assert.equal(packagePlan(bundled.plan()).npmMode, 'bundled');
  assert.equal(bundled.needsNetwork(), false);
  assert.equal(packageNeedsNetwork(packagePlan({npm:bundled.npm.slice().reverse(),pip:['test']})), true);
  bundled.addStarter('vue');
  assert.equal(bundled.needsNetwork(), true);
  assert.equal(packagePlan(bundled.plan()).npmMode, undefined);
  const pair = new LinuxPackageDraft();
  pair.input = 'react@18.3.1';
  pair.addStarter('react');
  assert.deepEqual(Array.from(pair.npm), ['react@18.3.1', 'react-dom@18.3.1']);
  pair.remove('react@18.3.1');
  pair.addStarter('react');
  assert.deepEqual(Array.from(pair.npm), ['react-dom@18.3.1', 'react@18.3.1']);
  pair.input = 'bad/path';
  pair.addStarter('vue');
  assert.equal(pair.npm.length, 2);
  assert.equal(pair.input, 'bad/path');
  const miss = (stderr, exitCode=1) => linuxImportIssue(JSON.stringify({exitCode, stderr}));
  assert.match(miss('✘ [ERROR] Could not resolve "react-dom/client"').message,/react-dom/);
  assert.equal(miss('✘ [ERROR] Could not resolve "../style.css"').target,'inputs');
  assert.equal(miss("Error [ERR_MODULE_NOT_FOUND]: Cannot find module '/work/inputs/test/lib.mjs'").target,'inputs');
  assert.equal(miss("ENOENT: no such file or directory, open '/work/inputs/counter/public/index.html'").target,'inputs');
  assert.equal(miss("FileNotFoundError: [Errno 2] No such file or directory: 'inputs/data.csv'").target,'inputs');
  assert.equal(miss("ENOENT: no such file or directory, open '/etc/config'"),undefined);
  assert.equal(miss("Cannot find module '@org/pkg/client'").target,'npm');
  assert.equal(miss("Cannot find package 'express' imported from /work/inputs/main.mjs").target,'npm');
  assert.equal(miss("ModuleNotFoundError: No module named 'PIL'").target,'pip');
  assert.equal(miss("Cannot find package 'bad;echo BAD'"),undefined);
  assert.equal(miss("Cannot find package 'https://invalid.local/foo'"),undefined);
  assert.equal(miss("Cannot find module 'test'",0),undefined);
  assert.equal(miss("SyntaxError: missing ) after argument list"),undefined);
  const helpDesk = new LinuxWorkbenchState();
  helpDesk.bind('help','private');
  helpDesk.script.source = 'unchanged';
  helpDesk.openPackages('pip');
  assert.equal(helpDesk.script.section, 'packages');
  assert.equal(helpDesk.packages.manager,'pip');
  helpDesk.packages.input = 'my-draft';
  helpDesk.openPackages('npm');
  assert.equal(helpDesk.packages.manager,'pip');
  assert.equal(helpDesk.packages.input,'my-draft');
  assert.equal(helpDesk.packages.count(),0);
  assert.equal(helpDesk.script.source,'unchanged');
  const fromFile = new LinuxPackageDraft();
  fromFile.installFailed('npm error code E404');
  assert.match(fromFile.error,/npm/);
  assert.doesNotMatch(fromFile.error,/已保留|retained/);
  draft.installFailed('npm error code ETIMEDOUT');
  assert.match(draft.error,/超时|timed out/);
  assert.match(draft.error,/已保留|retained/);
  assert.equal(draft.log,'npm error code ETIMEDOUT');
  draft.installFailed('No matching distribution found for pkg');
  assert.match(draft.error,/wheel/);
  fromFile.add('existing@2.0.0');
  fromFile.importManifest(JSON.stringify({dependencies:{react:'^19.1.0', '@org/helpers':'~0.1.2'},
    scripts:{install:'forbidden'}, devDependencies:{typescript:'5.8.0'}, registry:'ignored'}));
  assert.equal(fromFile.npm.join(' '),'existing@2.0.0 react@^19.1.0 @org/helpers@~0.1.2');
  for (const json of ['{', 'null', '{}', '{"dependencies":[]}', '{"dependencies":{"foo":3}}',
    '{"dependencies":{"foo":"file:../foo"}}','{"dependencies":{"foo":"^1.0.0-beta"}}']) {
    assert.throws(()=>fromFile.importManifest(json));
    assert.equal(fromFile.npm.length,3);
  }
  fromFile.select('pip');
  fromFile.importManifest('# inputs\r\nhumanize == 4.12.3 # note\nJinja2\n');
  assert.equal(fromFile.pip.join(' '),'humanize==4.12.3 Jinja2');
  for (const file of ['# only a comment','requests\n--index-url https://example.org','-r a.txt','test\nfoo>=1']) {
    assert.throws(()=>fromFile.importManifest(file));
    assert.equal(fromFile.pip.length,2);
  }
  const matches = (range,pin) => checkPackages({npm:['x@'+pin],pip:[]},{npm:['x@'+range],pip:[]});
  for (const [range,pin] of [['^1.2.3','1.4.0'],['~1.2.3','1.2.9'],['^0.2.1','0.2.3'],['^0.0.4','0.0.4']]) {
    matches(range,pin);
  }
  for (const [range,pin] of [['^1.2.3','2.0.0'],['~1.2.3','1.3.0'],['^0.2.1','0.3.0'],['^0.0.4','0.0.5'],
    ['^1.2.3','1.2.2'],['^1.2.3','1.3.0-beta'],['~1.0.0','~1.0.0']]) {
    assert.throws(()=>matches(range,pin));
  }
}

async function main() {
  webEditor();
  packages();
  assert.equal(linuxDuration(875), '875 ms');
  assert.match(linuxDuration(11945), /^11\.9 /);
  for (const [name, expected] of [['python3', 'python'], ['PY', 'python'], ['sh', 'shell'], ['shell', 'shell'],
    ['bash title', 'shell'], ['js', 'javascript'], ['node', 'javascript'], ['tsx', 'tsx'], ['jsx', 'tsx'], ['typescript', 'tsx'], ['console', ''], ['', '']]) {
    const block = markdownBlocks('~~~' + name + '\nprint(42)\n~~~')[0];
    assert.equal(linuxCodeLanguage(block), expected);
  }
  assert.equal(linuxCodeLanguage(markdownBlocks('~~~python\nprint(42)')[0]), '');
  assert.equal(linuxCodeLanguage(markdownBlocks('~~~sh\n\n~~~')[0]), '');
  const quote = linuxQuote('Review', '\x1b[31mred\x1b[0m\r\n~~~\nend\x00');
  assert.equal(quote, 'Review\n\n~~~~text\nred\n~~~\nend\n~~~~');
  assert.ok(linuxQuote('Review', 'a'.repeat(9000) + 'end').length < 8100);
  assert.match(linuxQuote('Review', 'a'.repeat(9000) + 'end'), /end\n~~~$/);
  assert.equal(insertScriptKey('print', 5, 5, '()').cursor, 6);
  assert.equal(insertScriptKey('a猫b', 1, 2, '[]').text, 'a[猫]b');
  assert.equal(insertScriptKey('div', 0, 3, '<>').text, '<div>');
  assert.equal(insertScriptKey('', 0, 0, '<>').cursor, 1);
  assert.equal(insertScriptKey('const s = ', 10, 10, '``').cursor, 11);
  assert.equal(insertScriptKey('x ', 2, 2, '=>').cursor, 4);
  assert.equal(insertScriptKey('abc', 0, 0, 'Tab').text, '    abc');
  assert.equal(scriptLineLabel('single'), '1 行');
  assert.equal(scriptLineLabel('a\nb'), '2 行');
  const block = 'head\n猫\n    print(1)\nafter';
  const indented = insertScriptKey(block, 5, block.indexOf('after'), 'Tab');
  assert.equal(indented.text, 'head\n    猫\n        print(1)\nafter');
  assert.equal(indented.text.slice(indented.cursor, indented.selectedEnd), '    猫\n        print(1)');
  assert.equal(insertScriptKey(indented.text, indented.cursor, indented.selectedEnd, 'Outdent').text, block);
  assert.equal(insertScriptKey('x\n\ty', 3, 3, 'Outdent').cursor, 2);
  assert.equal(insertScriptKey('x\n  y', 2, 2, 'Outdent').text, 'x\ny');
  assert.equal(insertScriptKey('foo', 2, 2, 'Indent').cursor, 6);
  assert.equal(insertScriptKey('猫🙂b', 3, 3, '←').cursor, 1);
  assert.equal(insertScriptKey('猫🙂b', 1, 1, '→').cursor, 3);
  assert.equal(insertScriptKey('abc', 0, 2, '→').text, 'abc');
  assert.equal(insertScriptKey('abc', 0, 2, '→').cursor, 2);
  assert.equal(insertScriptKey('abc', 1, 3, '←').cursor, 1);
  assert.equal(insertScriptKey('abc', 0, 0, '←').cursor, 0);
  assert.equal(insertScriptKey('abc', 3, 3, '→').cursor, 3);
  let nested = { text: '', cursor: 0 };
  for (const key of ['()', '[]', "''", '$']) {
    nested = insertScriptKey(nested.text, nested.cursor, nested.cursor, key);
  }
  assert.equal(nested.text, "(['$'])");
  assert.equal(nested.cursor, 4);
  const parameterized = LinuxScript.fromCommand({ language: 'python', source: 'pass', args: { n: 42 } });
  assert.equal(parameterized.job().args.n, 42);
  parameterized.parameters = '[42]';
  assert.throws(() => parameterized.job());
  assert.ok(parameterized.configError('args'));
  parameterized.parameters = JSON.stringify({text: '猫'.repeat(6000)});
  assert.match(parameterized.configError('args'), /16 KiB/);
  for (const part of ['x', '猫', '🎨', '%20']) {
    const count = Math.floor((16384 - Buffer.byteLength('{"x":""}')) / Buffer.byteLength(part));
    parameterized.parameters = JSON.stringify({x: part.repeat(count)});
    assert.equal(parameterized.configError('args'), '');
    parameterized.parameters = JSON.stringify({x: part.repeat(count + 1)});
    assert.match(parameterized.configError('args'), /16 KiB/);
  }
  parameterized.parameters = '{}';
  assert.equal(parameterized.configError('args'), '');
  const batch = Array.from({length:300}, (_, i) => 'src/file' + i);
  parameterized.addInputs(batch);
  assert.deepEqual(Array.from(parameterized.job().inputPaths), batch);
  for (const paths of ['../secret', 'a\na', 'a\na/b', 'a/b/c\na-b\na']) {
    parameterized.inputs = paths;
    assert.ok(parameterized.configError('inputs'));
    assert.equal(parameterized.configError('outputs'), '');
    assert.throws(() => parameterized.job());
  }
  assert.equal(commandFrom('{"script":"main.py"}').language, 'python');
  const isolated = LinuxScript.fromCommand({ session: 'terminal', language: 'shell', source: 'pwd' });
  assert.equal(isolated.job().session, 'workspace');
  assert.equal(isolated.destination(), 'main.sh');
  assert.throws(() => LinuxScript.fromCommand({ language: 'other', source: 'false' }));
  assert.throws(() => LinuxScript.fromCommand({ language: 'shell', source: 'false', inputPaths: 'bad' }));
  assert.throws(() => LinuxScript.fromCommand({ language: 'shell', source: 'false', outputPaths: ['a\nb'] }));
  const legacy = LinuxScript.fromCommand({ language: 'python', source: 'print(42)', inputPath: 'a', outputPath: 'b' });
  assert.equal(legacy.job().inputPath, 'a');
  assert.equal(legacy.job().outputPath, 'b');
  assert.deepEqual(Array.from(linuxMappings(legacy.job())), ['a → /work/input', '/work/output → b']);
  assert.throws(() => legacy.addInput('more'));
  legacy.source = 'x'.repeat(32769);
  assert.throws(() => legacy.job());
  const sampleSource = 'text = """Hello\n\n世界"""\nprint(text)\n';
  const lines = scriptLines(sampleSource, 'python');
  assert.equal(lines.map(line => line.map(token => token.text).join('')).join('\n'), sampleSource);
  assert.equal(lines[2][0].kind, 'syntax-string');
  const example = new LinuxScript();
  example.example();
  assert.equal(example.path, 'query.py');
  assert.equal(example.job().language, 'python');
  assert.ok(example.source.split('\n').every(line => line.length < 32), 'samples fit small terminals');
  example.example(true);
  assert.equal(example.outputs, '', 'an example cannot replace a nonempty draft');
  const csv = new LinuxScript();
  csv.example(true);
  assert.equal(csv.path, 'export.py');
  const named = new LinuxScript();
  named.path = 'reports/feb.py';
  named.example(true);
  assert.equal(named.path, 'reports/feb.py', 'an example must keep the draft name');
  const system = new LinuxScript();
  system.chooseLanguage('shell');
  system.example();
  assert.equal(system.destination(), 'system.sh');
  assert.equal(csv.job().outputPath, 'report.csv');
  assert.match(csv.job().source, /Path\('output'\)/);
  assert.equal(csv.job().session, 'workspace');
  assert.equal(linuxRunDetails(JSON.stringify(csv.job())), '/work/output → report.csv');
  csv.addInput('report.csv');
  assert.match(csv.configError('outputs'), /report\.csv/);
  assert.throws(() => csv.job(), { code: 'INVALID_ARGUMENTS' });
  csv.outputs = 'report-2.csv';
  assert.equal(csv.configError('outputs'), '');
  assert.equal(csv.job().outputPath, 'report-2.csv');
  const exportsDesk = new LinuxWorkbenchState();
  exportsDesk.bind('a', 'workspace');
  const repeated = new LinuxScript();
  repeated.example(true);
  repeated.outputs = 'reports/daily.csv';
  const recordOutput = (name) => exportsDesk.start({ status: 'running', call: { id: name,
    function: { arguments: JSON.stringify({ outputPath: name }) } } });
  assert.equal(exportsDesk.suggestOutput(repeated, []), '');
  assert.equal(exportsDesk.suggestOutput(repeated, ['reports/daily.csv', 'reports/daily-2.csv']), 'reports/daily-3.csv');
  recordOutput('reports/daily.csv');
  assert.equal(exportsDesk.suggestOutput(repeated, []), 'reports/daily-2.csv');
  recordOutput('reports/daily-2.csv');
  repeated.addInput('reports/daily-3.csv');
  assert.equal(exportsDesk.suggestOutput(repeated, []), 'reports/daily-4.csv');
  assert.equal(repeated.outputs, 'reports/daily.csv', 'a suggested copy must not mutate the draft');
  const copy = repeated.withOutput('reports/new.csv');
  assert.equal(JSON.stringify(copy.job()), JSON.stringify({ ...repeated.job(), outputPath: 'reports/new.csv' }));
  copy.outputs = 'reports/daily-3.csv';
  assert.match(copy.configError('outputs'), /daily-3/);
  assert.equal(repeated.outputs, 'reports/daily.csv');
  repeated.outputs = 'reports/daily-2.csv';
  assert.equal(exportsDesk.suggestOutput(repeated, []), 'reports/daily-4.csv');
  repeated.singleOutput = false;
  assert.equal(exportsDesk.suggestOutput(repeated, []), '', 'multi-file paths are part of the script');
  repeated.singleOutput = true;
  exportsDesk.bind('b', 'workspace');
  assert.equal(exportsDesk.suggestOutput(repeated, []), '', 'another thread must not disclose prior filenames');
  assert.equal(linuxRunDetails('{"action":"daily"}'), '工具 ID\ndaily');
  assert.equal(linuxRunDetails('{"action":"daily","args":{"count":2}}'), '工具 ID\ndaily\n\n工具调用参数\n{\n  "count": 2\n}');
  assert.equal(linuxRunDetails('{"script":"scripts/a.py","skill":"table","inputPath":"x.csv"}'),
    'Skill\ntable\n\n脚本路径\nscripts/a.py\n\nx.csv → /work/input');
  assert.equal(linuxRunDetails('{"legacy":true}'), '{"legacy":true}');
  assert.equal(linuxInvocation(commandFrom('{"script":"reports/month.py"}')), '工作区 · Python');
  assert.equal(linuxInvocation(commandFrom('{"skill":"table","script":"scripts/a.sh"}')), 'Skill · Shell');
  assert.equal(linuxInvocation(commandFrom('{"language":"shell","session":"terminal"}')), 'Linux 终端');
  assert.equal(linuxInvocation(commandFrom('{"web":"local","script":"index.tsx"}')), '本机启动');
  assert.equal(linuxInvocation(commandFrom('{"web":"status"}')), 'Web 应用状态');
  assert.equal(linuxInvocation(commandFrom('{"web":"stop"}')), '停止 Web 应用');
  assert.equal(linuxInvocation(commandFrom('{"action":"total"}')), 'Linux 工具');
  assert.equal(linuxRunDetails('{"source":"print(42)"}'), '');
  assert.match(linuxRunDetails('{"source":"pass","args":{"count":2}}'), /TINYBOT_ARGS[\s\S]*"count": 2/);
  const script = LinuxScript.fromFile('demo.py', 'print(42)', 'v1');
  assert.ok(!script.dirty());
  script.addInput('data/a.csv');
  script.addInput('data/a.csv');
  script.addInput('data/b.csv');
  assert.equal(script.hasInput('data/a.csv'), true);
  assert.equal(script.hasInput('a.csv'), false);
  assert.throws(() => script.addInput('data'), 'a directory cannot shadow a file');
  assert.throws(() => script.addInput('../outside'));
  script.outputs = 'summary.csv\nplot.png';
  assert.equal(script.fileCount(), 4);
  assert.deepEqual(Array.from(script.job().inputPaths), ['data/a.csv', 'data/b.csv']);
  assert.ok(script.sameJob(LinuxScript.fromCommand(script.job())));
  script.chooseLanguage('shell');
  assert.equal(script.destination(), 'demo.sh');
  assert.equal(script.writeVersion(script.destination()), null);
  assert.throws(() => script.writeVersion('demo.py'));
  script.chooseLanguage('python');
  assert.equal(script.writeVersion(script.destination()), 'v1');

  const desk = new LinuxWorkbenchState();
  const context = { getApplicationContext: () => ({ filesDir: 'private' }) };
  const app = { active: { id: 'one' }, activeWorkspaceId: 'alpha', activeProject: { sharedFolders: [] },
    productivity: { options: { readOnly: false } }, projects: [], canQueueInput: true };
  desk.bind('one', 'alpha');
  desk.tab = 'script';
  desk.script.parameters = '{"city":"Singapore"}';
  assert.equal(desk.script.hasDraft(), true, 'new script must warn even for an args-only draft');
  desk.script.section = 'web';
  assert.equal(desk.back(), true);
  assert.equal(desk.script.section, '');
  assert.equal(desk.script.parameters, '{"city":"Singapore"}');
  desk.script.insertToolExample();
  assert.equal(desk.script.parameters, '{"city":"Singapore"}', 'A sample must not replace existing parameters');
  const tool = new LinuxScript();
  tool.insertToolExample();
  assert.equal(tool.destination(),'total.py');
  assert.equal(tool.job().args.count,3);
  assert.equal(tool.job().args.discount,false);
  const submitted = LinuxScript.fromCommand(tool.job());
  assert.ok(tool.sameJob(submitted), 'Formatted JSON stays attached to the original draft');
  submitted.path = 'different.py';
  assert.equal(tool.sameJob(submitted), false, 'Do not reuse a saved version for another path');
  submitted.parameters = '{';
  submitted.path = tool.path;
  assert.equal(tool.sameJob(submitted), false, 'A malformed draft cannot bypass replacement confirmation');
  assert.match(tool.source,/TINYBOT_ARGS/);
  desk.script.section='actions'; desk.script.toolId='lx-total';
  assert.ok(desk.back());
  assert.equal(desk.script.section,'actions');
  assert.equal(desk.script.toolId,'');
  assert.ok(desk.back());
  assert.equal(desk.script.section,'');
  desk.script.addInput('report.csv');
  assert.equal(desk.back(), true);
  assert.equal(desk.script.filesOpen, false);
  assert.equal(desk.back(), false);
  desk.edit(script);
  const actions = new LinuxScriptActions(context, app, desk);
  assert.match(await actions.readManifest('pkg/package.json'), /vue/);
  await assert.rejects(actions.readManifest('invalid.txt'),/UTF-8/);
  const demo = await actions.createWebProject();
  assert.equal(demo.destination(),'web-poll-3/server.mjs');
  assert.equal(demo.dirty(),false);
  assert.equal(demo.writeVersion(demo.path),'web-version');
  assert.equal(demo.webExample,true);
  assert.equal(demo.filesOpen,false);
  assert.equal(demo.job().language,'javascript');
  assert.equal(demo.inputs,'','The sample runs with no hand-picked files');
  assert.equal(demo.autoDirectory(),'web-poll-3');
  assert.equal(demo.job().projectFiles,true);
  assert.equal(demo.job().inputPaths,undefined);
  const restored = LinuxScript.fromCommand(demo.job(),undefined,demo.path);
  assert.equal(restored.autoDirectory(),'web-poll-3');
  assert.equal(restored.withOutput('out.html').job().projectFiles,true);
  restored.projectFiles=false;
  assert.equal(restored.job().projectFiles,false);
  assert.equal(restored.autoDirectory(),'');
  restored.projectFiles=true;
  restored.rename('another/server.mjs');
  assert.equal(restored.job().projectFiles,undefined,'Typing a different path cannot import its contents');
  assert.match(linuxRunDetails(JSON.stringify({script:demo.path})),/自动导入项目文件\nweb-poll-3\//);
  assert.doesNotMatch(linuxRunDetails(JSON.stringify({script:demo.path,projectFiles:false})),/自动导入/);
  assert.match(demo.source,/tinybot-web/);
  assert.match(projectFiles.get('web-poll-3/app.tsx'),/react-dom/);
  assert.match(projectFiles.get('web-poll-3/style.css'),/\.choice/);
  assert.equal(projectFiles.size,3);
  const launch = { web:'lan', script:demo.path, inputPaths:['web-poll-3/app.tsx','web-poll-3/style.css'], args:{n:2}, hostPort:9090 };
  const reopened = await actions.openScript(launch,new Cancellation());
  assert.equal(reopened.savedSource, demo.source);
  assert.equal(reopened.writeVersion(demo.path), 'web-version');
  assert.equal(reopened.inputs, launch.inputPaths.join('\n'));
  assert.equal(reopened.autoDirectory(),'','Existing explicit requests retain their original scope');
  assert.equal(reopened.job().args.n, 2);
  assert.equal(reopened.job().web,undefined,'Reading the current entry never repeats a LAN grant');
  assert.match(new LinuxScript().assistantPrompt(),/Python.*需求是/);
  const help = reopened.assistantPrompt();
  assert.match(help,/web-poll-3\/server\.mjs[\s\S]*web-poll-3\/app\.tsx[\s\S]*web-poll-3\/style\.css/);
  assert.doesNotMatch(help,/tinybot-web|"n":2|~~~|9090|\["/);
  assert.equal(reopened.dirty(),false);
  const modified = LinuxScript.fromFile('test.sh','echo saved','v1');
  modified.source = 'echo draft';
  assert.match(modified.assistantPrompt(),/~~~sh\necho draft\n~~~/);
  assert.equal(modified.dirty(),true);
  for (const bad of [{skill:'demo'}, {script:'shared/server.js'}, {script:'attachments/run.py'}, {source:'x'}, {script:'data.json'}]) {
    await assert.rejects(actions.openScript({...launch,...bad},new Cancellation()),/脚本/);
  }
  const openedWeb = new LinuxWorkbenchState();
  openedWeb.bind('one','alpha');
  const launchReceipt = {status:'complete',call:{id:'launch',function:{name:'run_linux',arguments:JSON.stringify(launch)}}};
  const message = {id:'m1',steps:[{tools:[launchReceipt]}]};
  const thread = {id:'one',records:[message],messageAt:()=>({stepViews:message.steps})};
  const live = {kind:'web',threadId:'one',workspaceId:'alpha',callId:'launch'};
  assert.equal(workspaceWebTask(live,'one','alpha'),live);
  for (const different of [{threadId:'other'}, {workspaceId:'beta'}, {kind:'script'}]) {
    assert.equal(openedWeb.inspectWeb(thread,{...live,...different}),false);
  }
  assert.equal(openedWeb.inspectWeb(thread,live),true);
  assert.equal(openedWeb.selected,launchReceipt);
  assert.equal(openedWeb.selectedRun,undefined);
  assert.equal(linuxTaskStatus(launchReceipt,'launch'),'running');
  assert.equal(linuxTaskStatus(launchReceipt,''),'interrupted');
  assert.equal(linuxTaskStatus({...launchReceipt,status:'failed'},'launch'),'failed');
  assert.equal(launchReceipt.status,'complete','Live status must not rewrite chat history');
  const details=linuxRunDetails(launchReceipt.call.function.arguments);
  assert.match(details,/局域网启动\n访问端口 9090 → Linux 端口 8000/);
  assert.match(details,/脚本路径\nweb-poll-3\/server.mjs/);
  assert.match(details,/style.css → \/work\/inputs\/web-poll-3\/style.css/);
  assert.match(linuxReceiptQuote({...launchReceipt,output:'{}'},undefined,'GET / 200'),/9090[\s\S]*GET \/ 200/);
  const manual = {status:'complete',call:{id:'local-manual',function:{name:'run_linux',arguments:'{"language":"shell","source":"date"}'}}};
  openedWeb.start(manual,true,'serve.sh',9020,8001);
  const ownRun = openedWeb.selectedRun;
  ownRun.startedAt=20;
  assert.match(linuxRunDetails(manual.call.function.arguments,ownRun),/9020 → Linux 端口 8001[\s\S]*serve.sh/);
  message.steps[0].usage={startedAt:5,tools:[{id:'launch',startedAt:30}]};
  const order = liveId => Array.from(openedWeb.history(thread.records,liveId),item=>item.execution.call.id);
  assert.deepEqual(order(''),['launch','local-manual'],'A newer agent launch should lead older manual tasks');
  message.steps[0].usage.tools=[];
  assert.deepEqual(order(''),['local-manual','launch'],'Use the step time if tool timings are unavailable');
  assert.deepEqual(order('launch'),['launch','local-manual'],'Always put the live web app first');
  assert.ok(openedWeb.inspectWeb(thread,{...live,callId:'local-manual'}));
  assert.equal(openedWeb.selectedRun,ownRun);
  openedWeb.edit(reopened);
  reopened.section='web-files';
  reopened.addInput('extra.png');
  assert.equal(reopened.section,'web-files');
  assert.ok(openedWeb.back());
  assert.equal(reopened.section,'web');
  assert.equal(reopened.filesOpen,false);
  assert.ok(reopened.hasInput('extra.png'));
  assert.ok(openedWeb.back());
  assert.equal(reopened.section,'');
  const previews = new LinuxWorkbenchState();
  previews.bind(desk.threadId,desk.workspaceId);
  const preview = {status:'complete',previewContent:'<!doctype html><p>精简 🌟</p>'};
  previews.start(preview,false,'index.tsx');
  previews.finish(preview);
  const savePage = (name, signal=new Cancellation()) => actions.exportPreview(previews,preview,name,signal);
  await savePage('index.html');
  assert.equal(projectFiles.get('index.html'),preview.previewContent);
  assert.equal(preview.previewExport.path,'index.html');
  assert.equal(preview.previewExport.bytes,Buffer.byteLength(preview.previewContent));
  await assert.rejects(savePage('index.html'),/already exists/);
  await assert.rejects(savePage('index.tsx'),/html/);
  const cancelledSave = new Cancellation();
  cancelledSave.cancel();
  await assert.rejects(savePage('cancelled.html',cancelledSave),RunCancelledError);
  const runtime = kits.testPlatform.linuxRuntime;
  const savedSettings = runtime.snapshot;
  runtime.snapshot = () => ({settings:{allowOutput:false}});
  await assert.rejects(savePage('denied.html'),/未获准/);
  assert.equal(preview.previewExport.path,'index.html','Only a completed export can replace the file shortcut');
  runtime.snapshot = savedSettings;
  previews.selectedRun.web = true;
  await assert.rejects(savePage('server.html'),/失效/);
  previews.selectedRun.web = false;
  previews.selectedRun.workspaceId = 'other';
  await assert.rejects(savePage('foreign.html'),/失效/);
  previews.selectedRun.workspaceId = desk.workspaceId;
  const newer = {status:'complete',previewContent:'<p>newer</p>'};
  previews.start(newer,false);
  previews.finish(newer);
  assert.equal(preview.previewContent,undefined);
  await assert.rejects(savePage('expired.html'),/失效/);
  assert.equal(projectFiles.size,4, 'No extra files from expired, denied, or conflicting exports');
  demo.projectFiles = false;
  demo.addInputs(launch.inputPaths);
  demo.removeInput('web-poll-3/app.tsx');
  assert.equal(demo.inputs,'web-poll-3/style.css');
  assert.equal(demo.fileCount(),1);
  assert.ok(projectFiles.has('web-poll-3/app.tsx'),'Removing a mapping does not delete the input');
  demo.addInput('web-poll-3/app.tsx');
  assert.equal(demo.fileCount(),2);
  const listing = await actions.listInputs('', new Cancellation(), 0);
  assert.deepEqual(Array.from(listing.entries, e => e.name), ['plot.csv']);
  assert.equal(listing.nextOffset, 3);
  const aborted = new Cancellation();
  aborted.cancel();
  await assert.rejects(actions.listInputs('', aborted, 0), RunCancelledError);
  assert.throws(() => new LinuxScriptActions(context, { ...app, activeWorkspaceId: 'changed' }, desk));
  assert.throws(() => new LinuxScriptActions(context, { ...app, canQueueInput: false }, desk));
  assert.throws(() => new LinuxScriptActions(context, { ...app, productivity: {options: {readOnly: true}} }, desk));
  let finish;
  write = () => new Promise(resolve => { finish = resolve; });
  script.source = 'print(7)';
  const saving = actions.save(script);
  assert.equal(script.saving, true);
  script.source = 'print(8)';
  finish({version: 'v2'});
  await saving;
  assert.deepEqual(writes[0], ['root/alpha', 'demo.py', 'print(7)', 'v1']);
  assert.ok(script.dirty(), 'edits made during save must stay unsaved');
  assert.equal(script.version, 'v2');
  script.path = 'shared/test.py';
  await assert.rejects(actions.save(script));
  assert.equal(writes.length, 1);
  script.path = 'other.py';
  write = () => { throw new ToolFailure('FS_NOT_OBSERVED', 'exists', 'read_file'); };
  await assert.rejects(actions.save(script));
  assert.equal(writes.at(-1)[3], null);
  assert.equal(script.version, 'v2');
  assert.equal(script.saving, false);
  execute = async progress => {
    const cat = Buffer.from('猫');
    progress(cat.subarray(0, 1));
    progress(cat.subarray(1));
    return new Promise(resolve => { finish = resolve; });
  };
  const result = actions.run(desk, script);
  const receipt = desk.selected;
  assert.equal(receipt.status, 'running');
  assert.equal(captured.job.session, 'workspace');
  assert.equal(captured.job.callId, receipt.call.id);
  assert.equal(desk.selectedRun.path, 'other.py');
  assert.ok(!receipt.call.function.arguments.includes('other.py'), 'draft names stay out of the sandbox command');
  script.path = 'changed.py';
  assert.equal(desk.selectedRun.path, 'other.py', 'renaming the editor does not change a running task');
  assert.equal(captured.root, 'root/alpha');
  assert.equal(captured.scope.threadId, 'one');
  desk.bind('two', 'alpha');
  desk.script.source = 'second';
  assert.equal(desk.recentRuns().length, 0);
  desk.inspectRun(receipt.call.id);
  assert.equal(desk.selectedRun, undefined, 'another thread cannot open a historical run');
  finish({exitCode:0, outputs:[{path:'summary.csv', bytes:5}]});
  assert.equal(await result, true);
  assert.equal(desk.selected, undefined);
  assert.equal(receipt.status, 'complete');
  assert.equal(receipt.linuxTranscript, '猫');
  assert.equal(desk.script.source, 'second');
  desk.bind('one', 'beta');
  assert.equal(desk.script.source, '');
  desk.bind('one', 'alpha');
  assert.equal(desk.script, script);
  assert.equal(desk.recentRuns()[0].execution, receipt);
  desk.inspectRun(receipt.call.id);
  assert.equal(desk.selectedRun.path, 'other.py');
  assert.equal(desk.selected, receipt);
  desk.inspect('one', { call: receipt.call });
  assert.equal(desk.selectedRun, undefined, 'reusing a call ID cannot turn an agent task into a manual run');
  assert.ok(desk.recentRuns()[0].elapsedMs >= 0);
  assert.ok(script.sameJob(LinuxScript.fromCommand(commandFrom(receipt.call.function.arguments))));
  assert.match(linuxReceiptQuote(receipt), /\/work\/outputs\/summary\.csv/);
  execute = async () => { throw new ToolResultError('{"exitCode":2,"stderr":"invalid"}'); };
  await actions.run(desk, script);
  assert.equal(desk.selected.status, 'failed');
  assert.match(linuxReceiptQuote(desk.selected), /invalid/);
  execute = async () => { throw new RunCancelledError(); };
  await actions.run(desk, script);
  assert.equal(desk.selected.status, 'interrupted');
  assert.equal(desk.back(), true);
  assert.equal(desk.selected, undefined);
  assert.equal(desk.tab, 'tasks');
  assert.equal(desk.back(), false);
  execute = () => new Promise(resolve => { finish = resolve; });
  const web = {address:'127.0.0.1',hostPort:8080,guestPort:8000};
  const stillRunning = actions.run(desk, script, web);
  assert.equal(captured.web, web);
  assert.equal(desk.recentRuns()[0].web, true);
  assert.equal(JSON.parse(desk.selected.call.function.arguments).web, undefined, 'Replaying a script does not publish it');
  const running = desk.selected;
  execute = async () => ({ exitCode: 0 });
  for (let i = 0; i < 18; i++) { await actions.run(desk, script); }
  assert.equal(desk.recentRuns().length, 17);
  assert.equal(desk.recentRuns().at(-1).execution, running, 'running jobs remain controllable');
  assert.ok(desk.inspectWeb(thread,{...live,callId:running.call.id}));
  assert.equal(desk.selectedRun.execution,running);
  finish({exitCode:0});
  await stillRunning;
  assert.equal(desk.recentRuns().length, 16);
  console.log('PASS Linux script editing, guard versions, job ownership, streaming receipts, cancellation and assistant excerpts');
}
main().catch(error => { console.error(error); process.exitCode = 1; });
