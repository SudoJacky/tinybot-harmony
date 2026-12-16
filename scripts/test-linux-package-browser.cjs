const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { createEtsLoader } = require('./arkts-test.cjs');

const TARGET = JSON.stringify({version:'3.12.16',tags:['py3-none-any','cp312-cp312-musllinux_1_2_aarch64','cp311-abi3-musllinux_1_1_aarch64']});
const sources = JSON.parse(fs.readFileSync('entry/src/main/resources/rawfile/linux-mirrors.json','utf8'));
let http, reads = 0;
const kits = {
  '@kit.ArkTS': {
    util: { TextDecoder: { create(encoding, options) {
      const decoder = new TextDecoder(encoding, options);
      return { decodeToString: bytes => decoder.decode(bytes) };
    } } },
    taskpool: { execute: async (fn,...params) => fn(...params) }
  },
  '@kit.CoreFileKit': { fileIo: { async read(fd, bytes, {offset}) {
    ++reads;
    const part=fd.subarray(offset,offset+bytes.byteLength);
    new Uint8Array(bytes).set(part);
    return part.length;
  } } },
  http: { request: (...args) => http(...args) }
};
const load = createEtsLoader({ decorators:true, kits, transform(file, source) {
  if (file.endsWith('CompatHttp.ets')) return 'exports.CompatHttp=require("http");';
  return source.replaceAll('@Concurrent','');
} });
const { Cancellation, RunCancelledError }=load('services/Cancellation');
const { LinuxPackageRegistry }=load('services/LinuxPackageRegistry');
const { readPackageGraph }=load('services/LinuxPackageArchive');
const { packageVersions, newerVersion, suggestPythonPackages }=load('model/LinuxPackageVersions');
const { LinuxPackageDraft }=load('viewmodel/LinuxPackageDraft');
const { isPackageName,packageName,packageVersion,LINUX_REACT_PAIR }=load('model/LinuxPackages');

function entry(name, content='', type='0') {
  const body=Buffer.from(content);
  const b=Buffer.alloc(512);
  b.write(name,0,100);
  b.write('0000644',100);
  b.write(body.length.toString(8).padStart(11,'0'),124);
  b.fill(32,148,156);
  b.write(type,156);
  b.write('ustar  ',257);
  b.write(b.reduce((a,x) => a+x,0).toString(8).padStart(6,'0')+'\0 ',148);
  return Buffer.concat([b,body,Buffer.alloc((-body.length)&511)]);
}

async function graphTests() {
  const npm={ packages: {
    'node_modules/foo': {version:'1.0.0',dependencies:{shared:'1','@org/sub':'*',missing:'*'},
      peerDependencies:{shared:'*'},optionalDependencies:{optional:'*'}},
    'node_modules/shared': {version:'2.0.0'},
    'node_modules/foo/node_modules/shared':{version:'1.0.0',dependencies:{foo:'*'}},
    'node_modules/@org/sub': {version:'3.0.0',dependencies:{shared:'2'}},
    'node_modules/../../other': {version:'1'}
  }};
  const lock='node_modules/.package-lock.json';
  const archive=Buffer.concat([
    entry('node_modules/','','5'),
    entry('../../'+lock,'invalid'),
    entry(lock,'../../bad','2'),
    entry('node_modules/foo/large',Buffer.alloc(256*1024-5*512-1024)),
    entry(lock,JSON.stringify(npm)),
    entry('python/a.dist-info/METADATA','Name: A\nVersion: 1.3\nRequires-Dist: A_b.c (>=1)\nRequires-Dist: c; extra == "test"\n\nRequires-Dist: c\n'),
    entry('python/a_b_c.dist-info/METADATA','Name: A-b-C\r\nVersion: 1.0.1\r\n'),
    entry('python/c.dist-info/METADATA','Name: c\nVersion: 1.0'),
    Buffer.alloc(1024)
  ]);
  const pins={npm:['foo@1.0.0'],pip:['a==1.3'],bytes:archive.length};
  const fd=Buffer.concat([Buffer.alloc(16384),archive]);
  const tree=await readPackageGraph(fd,16384,pins,true,new Cancellation());
  assert.ok(reads<=4,'block cache avoids a read for every entry');
  assert.equal(tree.roots[0].name,'foo');
  const [sub,child]=tree.children(tree.roots[0]);
  assert.equal(child.version,'1.0.0');
  assert.equal(tree.children(child)[0],tree.roots[0]);
  assert.equal(sub.name,'@org/sub');
  assert.equal(tree.children(sub)[0].version,'2.0.0');
  assert.equal(tree.roots[0].children.length,2);
  const py=await readPackageGraph(fd,16384,pins,false,new Cancellation());
  assert.equal(py.roots[0].children.length,1);
  assert.equal(py.children(py.roots[0])[0].name,'a-b-c');
  // The same wheel may be present for another root even if its marker
  // doesn't apply. The guest's evaluated edges take priority over Requires-Dist.
  const lockPy = index => Buffer.concat([archive.subarray(0,-1024),
    entry('python/.tinybot-wheels.json',JSON.stringify(index)), Buffer.alloc(1024)]);
  const modern = lockPy({a:{version:'1.3',dependencies:['c']},c:{version:'1.0',dependencies:[]}});
  const active = await readPackageGraph(modern,0,{...pins,bytes:modern.length},false,new Cancellation());
  assert.equal(active.children(active.roots[0])[0].name,'c');
  const invalid = lockPy({a:{version:'1.3',dependencies:['../wrong']}});
  await assert.rejects(readPackageGraph(invalid,0,{...pins,bytes:invalid.length},false,new Cancellation()),/不完整/);
  const cancelled=new Cancellation();cancelled.cancel();
  await assert.rejects(readPackageGraph(fd,16384,pins,false,cancelled),RunCancelledError);
  await assert.rejects(readPackageGraph(fd,16384,{...pins,npm:['foo@1.0.1']},true,new Cancellation()),/不完整/);
  await assert.rejects(readPackageGraph(fd,16384,{...pins,bytes:131072},true,new Cancellation()),/不完整/);
  fd[16394]^=1;
  await assert.rejects(readPackageGraph(fd,16384,pins,true,new Cancellation()),/不完整/);
}

const reply=(data,status=200)=>({status,text:JSON.stringify(data)});
async function onlineTests() {
  assert.ok(isPackageName('@org/foo',true));
  for(const name of ['@../foo','@org/../foo','http://x','x@1.0.0','X','x\n','../../'])assert.ok(!isPackageName(name,true));
  assert.equal(packageName('A_B==1.3',false),'a-b');
  assert.equal(packageVersion('@org/foo@1.0.3',true),'1.0.3');
  for(const [a,b,npm,value] of [
    ['1.0.9','1.0.10',true,true],['1.2.3','1.2.2',true,false],['1.1.0-rc.3','1.1.0',true,true],
    ['1.2.0','2.0.0-beta.1',true,false],['1.2','1.2.0',false,false],['1.0rc2','1.0',false,true],
    ['1!1.0','2.3',false,false],['1.0.post3','1.0',false,false],['1.0','1.0.post4',false,true],
    ['1.0','1.1.dev0',false,false],['1.1','1.1+cpu',false,false]
  ])assert.equal(newerVersion(a,b,npm),value,a+' to '+b);
  const py=suggestPythonPackages(['beautifulsoup4','requests-cache','requests','requests-toolbelt','my-req','req'],'req');
  assert.equal(py[0],'req');
  assert.equal(py.at(-1),'my-req');
  const names=fs.readFileSync(path.resolve(__dirname,'../entry/src/main/resources/rawfile/linux-pypi-names.txt'),'utf8');
  assert.ok(suggestPythonPackages(names.split(/\r?\n/),'jinj').includes('jinja2'));
  let online=false;
  const registry=new LinuxPackageRegistry(()=>online,async()=>TARGET,()=>sources.official);
  const signal=new Cancellation();
  http=assert.fail;
  await assert.rejects(registry.searchNpm('hello',signal),/联网/);
  online=true;
  await assert.rejects(registry.versions('react?malicious=1',true,signal),/无效/);
  http=async req=>{
    assert.equal(req.url,'https://registry.npmjs.org/-/v1/search?size=12&text=react%20%26%20dom');
    assert.equal(req.redirect,'refuse');
    assert.equal(req.method,'GET');
    return reply({objects:['react','react','--bad','@org/foo','https://x'].map(name=>({package:{name,description:'hi\nthere',version:'2.0.0'}}))});
  };
  const found=await registry.searchNpm('react & dom',signal);
  assert.equal(found.length,2);
  assert.equal(found[0].description,'hi there');
  http=async req=>{
    assert.equal(req.url,'https://registry.npmjs.org/@org%2ffoo');
    assert.equal(req.headers.Accept,'application/vnd.npm.install-v1+json');
    return reply({name:'@org/foo','dist-tags':{latest:'1.2.10'},versions:{'1.2.1':{},'2.0.0-beta':{},'1.2.10':{},'poison':{}}});
  };
  const index=await registry.versions('@org/foo',true,signal);
  assert.equal(index.latest,'1.2.10');
  assert.equal(index.versions.join(','),'1.2.10,1.2.1');
  const whl=(v,requires='>=3.8',tag='py3-none-any')=>({
    filename:'mark_up-'+v+'-'+tag+'.whl','requires-python':requires,yanked:false});
  http=async req=>{
    assert.equal(req.url,'https://pypi.org/simple/mark-up/');
    assert.equal(req.headers.Accept,'application/vnd.pypi.simple.v1+json');
    return reply({name:'mark.Up',files:[
      whl('2.1','>=3.9,<4'),{...whl('1.2.9'),yanked:true},whl('3.0a2'),{filename:'mark-up-2.0.1.tar.gz'},
      whl('2.2','>=3.13'),whl('2.3','>=3.6','cp312-cp312-win_amd64'),whl('2.4','==3.12.*','cp312-cp312-musllinux_1_2_aarch64'),
      whl('2.5','!=3.12.*'),whl('2.6','~=3.11.1'),whl('2.7','~=3.11','py2.py3-none-any'),
      whl('2.8','==3.12.16','cp311-abi3-musllinux_1_1_aarch64'),whl('2.9','>=3.12.17'),
      whl('3.0','>=3.7','cp312-cp312-manylinux_2_17_aarch64'),{...whl('3.1'),yanked:''}
    ]});
  };
  const compatible=await registry.versions('Mark_Up',false,signal);
  assert.equal(compatible.versions.join(','),'2.8,2.7,2.4,2.1');
  assert.equal(compatible.latest,'2.8');
  http=async ()=>reply({name:'another','dist-tags':{},versions:{}});
  await assert.rejects(registry.versions('x',true,signal),/无效/);
  http=async ()=>reply({},404);
  await assert.rejects(registry.versions('x',false,signal),/找不到/);
  http=async ()=>reply({},302);
  await assert.rejects(registry.versions('x',true,signal),/302/);
  let active=0,peak=0;
  http=async req=>{
    assert.ok(req.url.endsWith('/dist-tags'));
    peak=Math.max(peak,++active);
    await new Promise(resolve=>setTimeout(resolve,5));active--;
    return req.url.includes('/d/')?reply({},429):reply({latest:req.url.includes('/c/')?'3.0.0-rc':'2.0.0'});
  };
  const rows=[];
  await registry.updates(['a@1.0.0','b@2.0.0','c@1.0.0','d@1.0.0','e@2.2.1'],true,signal,row=>rows.push(row));
  assert.equal(peak,3);
  assert.equal(rows.length,5);
  assert.equal(rows.filter(r=>r.update).map(r=>r.name).join(','),'a');
  assert.match(rows.find(r=>r.name==='d').error,/429/);
  assert.ok(rows.find(r=>r.name==='c').error);
  let stopped=false;
  http=async (req,register)=>new Promise((resolve,reject)=>register(()=>{stopped=true;reject(new Error('aborted'));}));
  const job=registry.searchNpm('x',signal);
  signal.cancel();
  await assert.rejects(job,RunCancelledError);
  assert.ok(stopped);
}

async function mirrorTests() {
  const {DEFAULT_LINUX_MIRROR,LINUX_MIRRORS}=load('model/LinuxMirrors');
  assert.equal(DEFAULT_LINUX_MIRROR,'aliyun');
  assert.deepEqual(Array.from(LINUX_MIRRORS),Object.keys(sources));
  const signal=new Cancellation();
  let current=DEFAULT_LINUX_MIRROR;
  const registry=new LinuxPackageRegistry(()=>true,async()=>TARGET,()=>sources[current]);
  const link=(v,attrs='',tag='py3-none-any',name='mark_up')=>
    '<a href="../../packages/file.whl#sha256=123" '+attrs+'>'+name+'-'+v+'-'+tag+'.whl</a><br/>';
  const html='\n<!DOCTYPE html>\n<html><body>'+[
    link('2.3','data-requires-python="&gt;=3.8,&lt;4"'),link('1.0'),
    link('2.9','data-requires-python="&#62;=3.13"'),link('2.8','data-yanked=""'),
    link('2.7','data-yanked'),link('2.6','data-yanked="reason"'),link('2.5','','cp312-cp312-win_amd64'),
    link('2.4','data-requires-python=invalid'),link('3.0','',"py3-none-any","another"),
    link('2.1',"DATA-REQUIRES-PYTHON='&#x3e;=3.12'","cp312-cp312-musllinux_1_2_aarch64"),
    '<a data-url="other">mark_up-5.0-py3-none-any.whl</a>'
  ].join('\n')+'</body></html>';
  for(current of LINUX_MIRRORS) {
    const root=sources[current];
    for(const url of Object.values(root))assert.match(url,/^https:\/\/[a-z0-9.-]+\/(?:[a-z0-9.-]+\/)*$/);
    const requests=[];
    http=async req=>{
      requests.push(req.url);
      if(req.url.includes('/-/v1/')) {
        assert.ok(req.maxBytes>687669);
        return reply({objects:[{package:{name:'react',version:'18.2.0'}}]});
      }
      if(req.url.endsWith('/dist-tags'))return reply({latest:'2.0.0'});
      if(req.url.endsWith('/mark-up/'))return {status:200,text:html};
      assert.ok(req.maxBytes>12615832);
      return reply({name:'@types/node',versions:{'1.0.0':{}}});
    };
    assert.equal((await registry.searchNpm('react',signal))[0].name,'react');
    assert.equal((await registry.versions('@types/node',true,signal)).versions[0],'1.0.0');
    assert.equal((await registry.versions('Mark.Up',false,signal)).versions.join(','),'2.3,2.1,1.0');
    const rows=[];
    await registry.updates(['@types/node@1.0.0'],true,signal,row=>rows.push(row));
    assert.ok(rows[0].update);
    assert.deepEqual(requests,[root.npm+'-/v1/search?size=12&text=react',root.npm+'@types%2fnode',
      root.pip+'mark-up/',root.npm+'-/package/@types%2fnode/dist-tags']);
    let count=0;
    http=async ()=>{++count;return reply({},503)};
    await assert.rejects(registry.searchNpm('react',signal),/503/);
    assert.equal(count,1,'No implicit registry fallback');
  }
  http=async ()=>({status:200,text:'<html><h1>Access denied</h1></html>'});
  await assert.rejects(registry.versions('demo',false,signal),/无效/);
}

async function editorTests() {
  const { LinuxPackageBrowserModel } = load('viewmodel/LinuxPackageBrowser');
  const draft = new LinuxPackageDraft();
  const snap={npm:['a@1.0.0','b@1.0.0','c@1.0.0'],pip:['b==2.3.0'],key:'k',bytes:1024};
  draft.loaded(snap);
  const registry=new LinuxPackageRegistry(()=>true,async()=>TARGET,()=>sources.official);
  const model=new LinuxPackageBrowserModel();
  draft.input='rea';
  model.open(draft,'search','');
  assert.equal(model.query,'rea');
  let resolveOld;
  http=async ()=>new Promise(resolve=>{resolveOld=resolve});
  const old=model.search(registry);
  model.edit('new');
  http=async ()=>reply({objects:[{package:{name:'new',version:'1.0.0'}}]});
  await model.search(registry);
  resolveOld(reply({objects:[{package:{name:'stale',version:'1.0.0'}}]}));
  await old;
  assert.equal(model.results[0].name,'new');
  assert.equal(model.pending,false);
  await model.showVersions('new');
  assert.equal(model.canGoBack(),true);
  model.edit('');
  assert.equal(model.query,'new','An outgoing input callback must not change the search');
  model.back();
  assert.equal(model.query,'new');
  model.edit('new');
  assert.equal(model.results[0].name,'new','Restoring the search field must preserve its results');
  assert.equal(draft.input,'rea');
  const pending=new LinuxPackageBrowserModel();
  pending.open(draft,'search','');
  pending.edit('typed only');
  pending.mirrorChanged();
  assert.equal(pending.needsLookup(),false,'Changing the mirror must not submit an edit');
  pending.edit('react');
  http=async ()=>new Promise(resolve=>{resolveOld=resolve});
  const stale=pending.search(registry);
  pending.mirrorChanged();
  assert.equal(pending.pending,false);
  assert.equal(pending.needsLookup(),true);
  http=async ()=>reply({objects:[{package:{name:'react',version:'2.0.0'}}]});
  await pending.search(registry);
  resolveOld(reply({objects:[{package:{name:'old',version:'1.0.0'}}]}));
  await stale;
  assert.equal(pending.results[0].name,'react');
  await pending.showVersions('react');
  pending.filter='2';
  pending.index={name:'react',latest:'1.0.0',versions:['1.0.0']};
  pending.mirrorChanged();
  assert.equal(pending.index,undefined);
  assert.equal(pending.results.length,0);
  assert.equal(pending.needsLookup(),true);
  await pending.showVersions('react');
  assert.equal(pending.filter,'2');
  pending.back();
  assert.equal(pending.needsLookup(),true,'Back should refresh the submitted search using the new mirror');
  await model.showVersions('new');
  assert.ok(model.apply(draft,[model.pin('new','1.0.0')]));
  assert.equal(draft.input,'');
  assert.equal(draft.npm.length,4);
  assert.equal(draft.npm[3],'new@1.0.0');
  assert.equal(snap.npm.length,3);
  draft.reset();
  draft.remove('a@1.0.0');
  draft.add('b@0.9.0');
  const updates=new LinuxPackageBrowserModel();
  updates.open(draft,'updates','');
  http=async ()=>reply({latest:'2.0.0'});
  await updates.checkUpdates(draft,registry);
  assert.equal(updates.upgrades(draft).join(','),'c@2.0.0');
  draft.input='c@1.1.0';
  assert.equal(updates.upgrades(draft).length,0);
  draft.input='';
  assert.ok(updates.apply(draft,updates.upgrades(draft)));
  assert.equal(draft.npm.join(','),'b@0.9.0,c@2.0.0');
  assert.equal(draft.pip.join(','),'b==2.3.0');
  draft.reset();
  draft.input='x y z bad#name';
  const picker=new LinuxPackageBrowserModel();
  picker.open(draft,'search','');
  assert.equal(picker.query,'');
  await picker.showVersions('d');
  assert.equal(picker.apply(draft,['d@1.0.0']),false);
  assert.equal(draft.npm.length,3);
  assert.ok(draft.input);
  draft.reset();
  draft.select('pip');
  const python=new LinuxPackageBrowserModel();
  python.open(draft,'search','');
  python.setPythonIndex('pypdf\njinja2\n');
  python.edit('jin');
  python.mirrorChanged();
  assert.equal(python.results[0].name,'jinja2');
  assert.equal(python.pin('a','0.9'),'a==0.9');
  assert.equal(python.current(draft.installed()),'');
  await python.showVersions('b');
  assert.equal(python.current(draft.installed()),'2.3.0');
  draft.installFailed('failed to download, request timed out');
  assert.match(draft.error,/超时/);
  assert.match(draft.error,/镜像源/);
  draft.installFailed('npm error code E503');
  assert.match(draft.error,/HTTP 503.*镜像源/);
  draft.installFailed('HTTP status client error (429 Too Many Requests)');
  assert.match(draft.error,/HTTP 429.*镜像源/);
  draft.installFailed('error: ENOSPC');
  assert.match(draft.error,/空间不足/);
  draft.installFailed('No solution found when resolving dependencies: there is no version of x==1');
  assert.match(draft.error,/wheel/);
  draft.installFailed('No solution found when resolving dependencies: Because requests depends on urllib3');
  assert.match(draft.error,/Python/);
  python.index={name:'b',latest:'3.0',versions:['3.0','2.9','2.3.0','1.2']};
  assert.equal(python.versions(draft).join(','),'3.0,2.3.0,2.9,1.2');
  python.filter='2';
  assert.equal(python.versions(draft).join(','),'2.9,2.3.0');
  const node={id:'n',children:['n']};
  await python.tree(async()=>({roots:[node],children:()=>[node]}));
  python.follow(node);
  python.follow(node);
  assert.equal(python.trail.length,1);
  assert.equal(python.circular(node),true);
  python.back();
  assert.equal(python.trail.length,0);
  python.trail=['first','second','third'].map(name=>({name,version:'1'}));
  assert.equal(python.breadcrumb(),'…  ›  second==1  ›  third==1');
}

async function starterTests() {
  const checksums=fs.readFileSync('scripts/linux-runtime/web-packages.sha512','utf8');
  for (const spec of LINUX_REACT_PAIR) assert.ok(checksums.includes('  '+spec.replace('@','-')+'.tgz'));
  const file='entry/src/main/resources/rawfile/linux/react-starter.tar.gz';
  if (!fs.existsSync(file)) return; // Linux image assets are generated separately.
  const tar=require('node:zlib').gunzipSync(fs.readFileSync(file),{maxOutputLength:16*1024*1024});
  const snapshot={npm:LINUX_REACT_PAIR,pip:[],bytes:tar.length};
  const graph=await readPackageGraph(tar,0,snapshot,true,new Cancellation());
  const dom=graph.roots.find(node=>node.name==='react-dom');
  assert.deepEqual(Array.from(graph.children(dom),node=>node.name),['react','scheduler']);
}

async function main() {
  await mirrorTests();
  await graphTests();
  await starterTests();
  await onlineTests();
  await editorTests();
  console.log('PASS Linux package search, versions, update checks, cancellation and installed dependency graphs');
}
main().catch(error=>{console.error(error);process.exitCode=1;});
