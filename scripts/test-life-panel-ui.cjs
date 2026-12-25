// Run after devecocli build. Exercise emitted native lifecycle and interaction code without a device.
const fs=require('node:fs'), path=require('node:path'), vm=require('node:vm'), assert=require('node:assert/strict');
const { ts, compileModule } = require('./arkts-test.cjs');
const root=path.resolve(__dirname,'..');
function emitted(relative) {
  const input=path.join(root,'entry/src/main/ets',relative+'.ets');
  const built=path.join(root,'entry/build/default/cache/default/default@CompileArkTS/esmodule/debug/entry/src/main/ets',relative+'.ts');
  assert.ok(fs.statSync(built).mtimeMs>=fs.statSync(input).mtimeMs,'Build before testing '+relative);
  return ts.createSourceFile(built,fs.readFileSync(built,'utf8'),ts.ScriptTarget.Latest,true);
}
function compile(source, globals={}) {
  const exports={};vm.runInNewContext(compileModule(source),
    {exports,console,Date,Math,Object,Map,Set,Error,...globals});return exports;
}
const modelCache=new Map();
function loadModel(name) {
  if(name==='I18n')return {t:(text,values=[])=>text.replace(/\{(\d+)\}/g,(_,i)=>String(values[i]))};
  if(!modelCache.has(name))modelCache.set(name,compile(fs.readFileSync(path.join(root,'entry/src/main/ets/model',name+'.ets'),'utf8'),{require:id=>loadModel(path.basename(id))}));
  return modelCache.get(name);
}
const model=loadModel('LifePanel');
const signal=compile(fs.readFileSync(path.join(root,'entry/src/main/ets/services/Cancellation.ets'),'utf8'),
  {require:()=>({ToolFailure:class extends Error {}})});
const tree=emitted('views/LifePanelsPanel'), panel=tree.statements.find(n=>ts.isClassDeclaration(n)&&n.name.text==='LifePanelsPanel');
const names=['stop','activityChanged','scan','reload','report','entryKey','refresh','change','refreshAll','visible','layouts','rect','boardHeight','ghost','currentBoard','currentEditorThreadId','boardKey','targetChanged','dropCard','gridRect','beginLayout','updateLayout','finishLayout','followEdge','startMove','moveCard','resetGesture','resizeCard','heightOnBoard','entryFor','createCard','showEditor','addBuiltin','aboutToAppear','revealBoard',
  'editBoard','isEditingBoard','saveBoard','archiveBoard','openSheet'];
const methods=panel.members.filter(n=>ts.isMethodDeclaration(n)&&names.includes(n.name.getText(tree))).map(n=>n.getText(tree)).join('\n');
assert.equal(panel.members.filter(n=>ts.isMethodDeclaration(n)&&names.includes(n.name.getText(tree))).length,names.length);
const timers=new Map(), logs=[];let timerId=0;
let installBuiltin,panelChange;
const {Probe}=compile('export class Probe {'+methods+'}',{...loadModel('I18n'),...model,...signal,...loadModel('LifeBoard'),...loadModel('PanelPresentation'),...loadModel('PanelGrid'),
  builtinWidget:loadModel('BuiltinWidgets').builtinWidget,BuiltinWidgets:class{async add(...args){return installBuiltin(...args);}},
  PanelChanges:{subscribe:listener=>{panelChange=listener;return()=>{};}},
  SendFrame:class{constructor(action){this.onIdle=action;}},ScrollAlign:{CENTER:'center'},Edge:{Top:'top'},
  setTimeout:(fn,ms)=>{timers.set(++timerId,{fn,ms});return timerId;},clearTimeout:id=>timers.delete(id),
  Motion:{medium:180,thumb:'spring'},Diagnostics:{log:(...args)=>logs.push(args)}});
const turn=()=>new Promise(resolve=>setImmediate(resolve));
function entry(id,refreshMinutes=1) {return {workspaceId:'chat',panel:{id,configRevision:1,archived:false,createdAt:1,
  definition:{size:'S',source:{type:'workspace-json',path:'data.json'},refreshMinutes},refreshedAt:0,attemptedAt:0}};}
function view(entries=[],repository={}) {
  const frames=[];
  const page=new Probe();Object.assign(page,{mounted:true,active:true,foreground:true,timer:-1,cancellation:new signal.Cancellation(),scanning:false,
    getUIContext:()=>({getFocusController:()=>({clearFocus(){}}),animateTo:(_options,action)=>action(),postFrameCallback:frame=>frames.push(frame)}),renderBoardFrames:()=>frames.splice(0).forEach(frame=>frame.onIdle()),layoutSaving:false,dragging:'',resizing:'',edgeTimer:-1,previewRects:[],gestureItems:[],viewportTop:0,viewportHeight:1000,scrollOffset:0,contentScroller:{currentOffset:()=>({yOffset:0}),scrollBy(){}},cardHeights:{},entries:[],pending:[],error:'',selected:'',removed:false,boardWidth:360,boards:[],boardSelection:'',requestedTarget:'',lastTarget:''});
  page.boardStore=()=>({list:async()=>[]});
  page.prepareBuiltins=async()=>{};
  page.panels=()=>({list:async()=>entries,repository:()=>repository});return page;
}
async function main() {
  {
    const editor = view();
    const home = { workspaceId: 'personal', board: { id: 'daily', title: 'Home', description: 'Personal', archived: false } };
    const work = { workspaceId: 'work', board: { id: 'daily', title: 'Work', description: 'Projects' } };
    const writes = [], scrolls = [];
    Object.assign(editor, {
      app: { activeWorkspaceId: 'personal' },
      boardEditorScroller: { scrollEdge: edge => scrolls.push(edge) },
      boardStore: () => ({ save: async (...args) => { writes.push(args); return { id: 'created' }; } }),
      reload: async () => {}
    });
    editor.editBoard(home);
    assert.equal(editor.sheetKind, 'board');
    editor.boardTitle = 'Draft';
    editor.editBoard(home);
    assert.equal(editor.boardTitle, 'Draft');
    editor.editBoard(work);
    assert.equal(editor.isEditingBoard('personal/daily'), false);
    assert.equal(editor.isEditingBoard('work/daily'), true);
    assert.equal(editor.boardTitle, 'Work');
    assert.equal(editor.boardDescription, 'Projects');
    assert.deepEqual(scrolls, ['top', 'top']);

    editor.boardTitle = 'Work draft';
    editor.boardSelection = 'personal/daily';
    await editor.archiveBoard(home);
    assert.equal(editor.boardSelection, '');
    home.board.archived = true;
    await editor.archiveBoard(home);
    assert.deepEqual(writes, [
      ['personal', 'daily', 'Home', 'Personal', undefined, true],
      ['personal', 'daily', 'Home', 'Personal', undefined, false]
    ]);
    assert.equal(editor.isEditingBoard('work/daily'), true);
    assert.equal(editor.boardTitle, 'Work draft');
    assert.equal(editor.sheetOpen, true);

    editor.editBoard();
    assert.equal(editor.isEditingBoard('work/daily'), false);
    assert.equal(editor.boardDescription, '');
    editor.boardTitle = 'New board';
    await editor.saveBoard();
    assert.deepEqual(writes.at(-1), ['personal', '', 'New board', '']);
    assert.equal(editor.boardSelection, 'personal/created');
    console.log('PASS board management selects by workspace, archives and restores independently, and creates in the active workspace');
  }
  {
    const initial=view(),positions=[];
    initial.boardScroller={scrollToIndex:(...args)=>positions.push(args)};
    initial.boardSelection='tinybot-builtins/board-daily';
    const tabs=[{workspaceId:'user',board:{id:'custom',items:[],archived:false}},{workspaceId:'tinybot-builtins',board:{id:'board-daily',items:[],archived:false}}];
    initial.boardStore=()=>({list:async()=>tabs});
    initial.revealBoard();initial.renderBoardFrames();positions.length=0;
    await initial.reload();assert.equal(positions.length,0,'Do not scroll to a tab before native layout creates it');
    initial.renderBoardFrames();assert.deepEqual(positions,[[2,false,'center']],'Reveal the actual default tab after its rows render');
    await initial.reload();initial.renderBoardFrames();assert.equal(positions.length,1,'Periodic data reload must not reset manual tab scrolling');
    initial.revealBoard();initial.boardSelection='user/custom';initial.renderBoardFrames();assert.equal(positions.length,1,'Ignore stale selection callbacks');
    initial.revealBoard();initial.mounted=false;initial.renderBoardFrames();assert.equal(positions.length,1,'Ignore callbacks after leaving the page');
    console.log('PASS initial default tab waits for native layout, updates after asynchronous board loading and preserves manual scrolling on data reload');
  }
  {
    const initial=view();let reloads=0;initial.builtinsPrepared=false;initial.activityChanged=()=>{};initial.reload=async()=>{reloads++;};
    initial.aboutToAppear();panelChange();assert.equal(reloads,0,'Partial default publication must not race the completed board snapshot');
    initial.builtinsPrepared=true;panelChange();await turn();assert.equal(reloads,1,'Changes after initialization still refresh the collection');
    console.log('PASS initial guide publications are coalesced until the default board is complete');
  }
  {
  const packaged={workspaceId:'workspace',panel:{id:'packaged',archived:false,definition:{title:'Clock'}}};
  const builtin=view();Object.assign(builtin,{app:{ready:true,busy:true,activeWorkspaceId:'workspace'},addingBuiltin:'',creating:false,sheetOpen:true});
  builtin.getUIContext=()=>({getHostContext:()=>({})});builtin.reload=async()=>{};
  let finishInstall,installCount=0;
  installBuiltin=async(id,workspace,signal,width)=>{installCount++;assert.equal(id,'clock');assert.equal(workspace,'workspace');assert.equal(width,360);return new Promise(resolve=>finishInstall=resolve);};
  const installing=builtin.addBuiltin('clock');await turn();await builtin.addBuiltin('clock');assert.equal(installCount,1,'Repeated taps do not create duplicate instances');
  finishInstall(packaged);await installing;assert.equal(builtin.selected,'workspace/packaged');assert.equal(builtin.sheetOpen,false);assert.equal(builtin.addingBuiltin,'');
  const board={id:'board',title:'Board',items:[{workspaceId:'workspace',panelId:'old',x:0,y:0,w:6,h:7,mountId:'keep-me'}]};
  builtin.boards=[{workspaceId:'workspace',board}];builtin.boardSelection='workspace/board';builtin.selected='';let placement;
  builtin.boardStore=()=>({get:async()=>board,place:async(...args)=>{placement=args;}});
  installBuiltin=async(id,workspace,signal,width)=>{assert.equal(width,174,'Validate at the actual half-width placement');return packaged;};
  await builtin.addBuiltin('clock');assert.equal(placement[3].w,6);assert.equal(placement[3].x,6);assert.equal(placement[4],loadModel('LifeBoard').boardLayoutKey(board.items));
  installBuiltin=async()=>{throw Error('Packaged card failed validation');};await builtin.addBuiltin('clock');assert.match(builtin.error,/failed validation/);assert.equal(builtin.addingBuiltin,'');
  console.log('PASS built-in add uses no model request, gates duplicate taps, opens independent instances, places in free cells and reports failures');
  }
  let count=0;const card=entry('due');const page=view([card],{refresh:async(id,cancel)=>{cancel.check();count++;card.panel.refreshedAt=Date.now();}});
  page.activityChanged();await turn();await turn();assert.equal(count,0);assert.equal(page.pending.length,0);
  assert.equal(timers.get(page.timer).ms,30000,'One expiry scan timer follows completion');
  const next=timers.get(page.timer);timers.delete(page.timer);next.fn();await turn();await turn();assert.equal(count,0,'Collection reload never duplicates app-owned automatic tasks');
  page.active=false;page.activityChanged();assert.equal(timers.size,0);assert.equal(page.cancellation.cancelled,true);
  page.foreground=false;page.active=true;page.activityChanged();assert.equal(timers.size,0,'Hidden/background page schedules no work');
  page.foreground=true;card.panel.refreshedAt=0;page.activityChanged();await turn();await turn();assert.equal(count,0,'Foreground collection entry only reloads shared data');
  page.stop();timers.clear();
  // Hide while the source is waiting, then show again before that request finishes.
  let release, sawSignal, requests=0;
  const slowCard=entry('slow'), slow=view([slowCard],{refresh:async(id,cancel)=>{requests++;sawSignal=cancel;await new Promise(r=>release=r);cancel.check();}});
  const slowRun=slow.refresh(slowCard);await turn();await turn();assert.equal(requests,1);slow.foreground=false;slow.activityChanged();
  assert.equal(sawSignal.cancelled,true);slow.foreground=true;slow.activityChanged();await turn();await turn();assert.equal(timers.size,1);
  release();await slowRun;await turn();await turn();assert.equal(slow.error,'','Expected cancellation is not displayed as a source failure');
  assert.equal(slow.pending.length,0);assert.equal(timers.size,1,'Cancelled scan cannot add another timer after re-entry');
  slow.stop();timers.clear();
  const bad=entry('bad'), other=entry('other');let continued=0;
  const failing=view([bad,other],{refresh:async id=>{if(id==='bad')throw Error('Source unavailable');continued++;}});
  await failing.refreshAll();await turn();await turn();assert.equal(continued,1,'One failed card does not stop other manual refreshes');
  assert.equal(failing.error,'Source unavailable');assert.ok(logs.some(log=>log[2]==='action_failed'));
  failing.stop();timers.clear();
  let saved;const editable=view([card],{toggle:async(...args)=>saved=args});
  await editable.change(card,'toggle','tasks','walk',true);assert.deepEqual(saved,['due',1,'tasks','walk',true]);assert.equal(editable.pending.length,0);
  editable.foreground=false;await editable.change(card,'toggle','tasks','walk',false);assert.equal(saved[4],true,'Background view cannot mutate user state');
  editable.entries=[entry('one'),entry('two'),entry('three')];editable.entries[1].panel.definition.size='L';
  assert.equal(editable.layouts()[1].width,360);assert.ok(editable.boardHeight()>0);
  console.log('PASS emitted native expiry scheduling, foreground re-entry, cancellation race, visible errors, independent cards and checklist persistence dispatch');
  const {PanelChanges}=compile(fs.readFileSync(path.join(root,'entry/src/main/ets/services/PanelChanges.ets'),'utf8'));
  const {PanelExpiryUpdates}=compile(fs.readFileSync(path.join(root,'entry/src/main/ets/services/PanelExpiryUpdates.ets'),'utf8'),{
    require:id=>id.includes('LifePanel')?model:id.includes('Cancellation')?signal:id.includes('PanelChanges')?{PanelChanges}:{Diagnostics:{log:(...args)=>logs.push(args)}},
    setTimeout:(fn,ms)=>{timers.set(++timerId,{fn,ms});return timerId;},clearTimeout:id=>timers.delete(id)});
  let fetched=0, globalSignal, finish;
  const global=new PanelExpiryUpdates({list:async()=>[entry('global')],repository:()=>({refresh:async(id,cancel,trigger)=>{
    assert.equal(trigger,'automatic','Scheduler requests authoritative automatic admission rather than an unrestricted manual refresh');
    fetched++;globalSignal=cancel;await new Promise(r=>finish=r);cancel.check();
  }})});
  global.setActive(true);await turn();assert.equal(fetched,1,'App foreground updates cards without opening the collection');
  global.setActive(true);await turn();assert.equal(fetched,1,'Repeated foreground callbacks do not duplicate work');
  global.setActive(false);assert.equal(globalSignal.cancelled,true);finish();await turn();await turn();assert.equal(timers.size,0);
  global.setActive(true);await turn();assert.equal(fetched,2);finish();await turn();await turn();assert.equal(timers.size,1);
  PanelChanges.emit();await turn();assert.equal(fetched,3,'Publishing/resuming a card wakes the foreground scheduler');
  global.setActive(false);finish();await turn();await turn();assert.equal(timers.size,0);
  console.log('PASS app-level foreground refresh without collection navigation, duplicate activation, background cancellation and restart');
  const connectionTree=emitted('views/PanelConnectionPanel');
  const connectionClass=connectionTree.statements.find(n=>ts.isClassDeclaration(n)&&n.name.text==='PanelConnectionPanel');
  const connectionMethods=connectionClass.members.filter(n=>ts.isMethodDeclaration(n)&&['run','aboutToDisappear'].includes(n.name.getText(connectionTree)))
    .map(n=>n.getText(connectionTree)).join('\n');
  const {Connection}=compile('export class Connection {'+connectionMethods+'}',{Diagnostics:{log:(...args)=>logs.push(args)}});
  const connection=new Connection();let secretSaved,loggedIn=false,completed=0,disconnects=0;
  Object.assign(connection,{busy:false,error:'',secret:'',connected:false,cancellation:new signal.Cancellation(),entry:entry('connection'),
    context:()=>({}),onConnected:()=>completed++,credentials:()=>({
      connected:async()=>loggedIn,save:async(id,source,secret)=>{secretSaved=secret;loggedIn=true;},
      login:async(id,source,context,cancel)=>{assert.equal(cancel,connection.cancellation);loggedIn=true;},
      disconnect:async()=>{disconnects++;loggedIn=false;}
    })});
  await connection.run('status');assert.equal(connection.connected,false);assert.equal(connection.secret,'','Stored credentials never populate the editor');
  connection.secret='device-only-key';await connection.run('save');assert.equal(secretSaved,'device-only-key');assert.equal(connection.secret,'');assert.equal(completed,1);
  await connection.run('disconnect');assert.equal(disconnects,1);assert.equal(connection.connected,false);
  await connection.run('login');assert.equal(connection.connected,true);assert.equal(completed,2);
  connection.secret='unfinished';connection.aboutToDisappear();assert.equal(connection.secret,'');assert.equal(connection.cancellation.cancelled,true);
  console.log('PASS emitted API connection editor: explicit key save, secret clearing, OAuth dispatch, status, disconnect and dismissal cancellation');
  const mailTree=emitted('views/MailSettingsPanel'),mailClass=mailTree.statements.find(n=>ts.isClassDeclaration(n)&&n.name.text==='MailSettingsPanel');
  const mailMethods=mailClass.members.filter(n=>ts.isMethodDeclaration(n)&&['edit','save','reload','report','remove','activityChanged','aboutToDisappear'].includes(n.name.getText(mailTree)))
    .map(n=>n.getText(mailTree)).join('\n');
  let savedMail,mailChecks=0,mailDeletes=0,mailRemoved=0,mailChanges=0,mailMode='success',mailSignal;
  const {MailEditor}=compile('export class MailEditor {'+mailMethods+'}',{...signal,t:(text,values=[])=>text.replace(/\{(\d+)\}/g,(_,i)=>String(values[i])),
    util:{generateRandomUUID:()=> 'new-mail'},Diagnostics:{log:(...args)=>logs.push(args)},
    MailService:class {async query(query,cancel){mailChecks++;mailSignal=cancel;assert.equal(query.accountId,'new-mail');assert.equal(query.folder,'INBOX');if(mailMode==='error')throw Error('IMAP login rejected');
      if(mailMode==='wait')return new Promise((resolve,reject)=>cancel.onCancel(()=>reject(Error('cancelled'))));return {total:9,unread:3};}}});
  const mailEditor=new MailEditor();Object.assign(mailEditor,{mounted:true,foreground:true,busy:false,error:'',notice:'',editor:{onChanged:()=>mailChanges++},onRemoved:()=>mailRemoved++,secret:'',accounts:[],cancellation:new signal.Cancellation(),
    store:{save:async(account,secret)=>{savedMail={account,secret};},list:async()=>savedMail?[savedMail.account]:[],remove:async()=>mailDeletes++}});
  mailEditor.edit();assert.equal(mailEditor.accessEnabled,false);assert.equal(mailEditor.allowBody,false,'Mailbox/body access requires explicit opt-in');
  Object.assign(mailEditor,{name:'Work',host:'IMAP.EXAMPLE.COM',username:'user@example.com',secret:'device-only-mail-code',accessEnabled:true});
  await mailEditor.save(true);assert.equal(savedMail.account.host,'imap.example.com');assert.equal(savedMail.secret,'device-only-mail-code');assert.equal(mailChecks,1);
  assert.equal(mailChanges,1,'Successful save refreshes the retained list even when Back carries no result');
  assert.equal('folders' in savedMail.account,false,'Settings no longer save a folder allowlist');
  assert.equal(mailEditor.secret,'');assert.ok(mailEditor.notice.includes('9'));assert.equal(mailEditor.accountId,'new-mail');
  mailMode='error';await mailEditor.save(true);assert.equal(mailEditor.error,'IMAP login rejected');assert.equal(mailEditor.busy,false,'Failed connection check leaves the editor usable');
  mailMode='wait';const mailPending=mailEditor.save(true);await turn();assert.ok(mailSignal);
  mailEditor.foreground=false;mailEditor.activityChanged();await mailPending;assert.equal(mailSignal.cancelled,true);assert.equal(mailEditor.error,'','Background cancellation is not reported as a connection failure');
  const checksBefore=mailChecks;await mailEditor.save(true);assert.equal(mailChecks,checksBefore,'Hidden mailbox editor cannot start a check');
  mailEditor.foreground=true;const beforeRemove=mailChanges;await mailEditor.remove();
  assert.equal(mailChanges,beforeRemove+1,'Removal refreshes the retained list');assert.equal(mailDeletes,1);assert.equal(mailRemoved,1,'Removal returns to the mailbox list');
  mailEditor.secret='unfinished-mail-code';mailEditor.aboutToDisappear();assert.equal(mailEditor.secret,'');assert.equal(mailEditor.mounted,false);
  console.log('PASS emitted mailbox editor: explicit access, secure save, connection check, visible failure, background cancellation, removal and secret clearing');
  const arranged=view();arranged.entries=[entry('a'),entry('b'),entry('c')];
  const rects=[{x:0,y:0,w:6,h:5},{x:6,y:0,w:6,h:5},{x:0,y:5,w:12,h:7}];
  arranged.boards=[{workspaceId:'owner',board:{id:'board',items:arranged.entries.map((e,i)=>({workspaceId:'chat',panelId:e.panel.id,...rects[i]}))}}];
  arranged.boardSelection='owner/board';const before=JSON.stringify(arranged.boards);
  let placement;arranged.boardStore=()=>({place:async(...args)=>placement=args,list:async()=>arranged.boards});arranged.panels=()=>({list:async()=>arranged.entries});
  const step=loadModel('PanelGrid').gridStep(360), rowStep=loadModel('PanelGrid').GRID_ROW_STEP, point=(x,y)=>({fingerList:[{globalX:x,globalY:y}]});
  arranged.feedback='Layout saved';arranged.startMove('chat/b',point(200,200));
  arranged.moveCard(point(200-6*step,200+12*rowStep));
  assert.equal(arranged.feedback,'Layout saved');assert.equal(arranged.targetRect.x,0);assert.equal(arranged.targetRect.y,12);
  assert.equal(JSON.stringify(arranged.boards),before,'Live preview must not mutate saved geometry');
  assert.deepEqual(JSON.parse(JSON.stringify(arranged.previewRects)),[rects[0],{x:0,y:12,w:6,h:5},rects[2]],'A B / C can become A / C / B');
  arranged.moveCard(point(200-6*step,200+20*rowStep));
  assert.equal(arranged.targetRect.y,20);assert.equal(arranged.previewRects[1].y,12,'Dragging into empty rows previews the compact result');
  assert.equal(arranged.ghost().y,12*rowStep,'Drop indicator shows the eventual compact position');
  arranged.moveCard(point(200-6*step,200+12*rowStep));
  await arranged.finishLayout();assert.equal(placement[2].panelId,'b');assert.equal(placement[3].y,12);assert.equal(arranged.dragging,'');assert.equal(arranged.feedback,'Layout saved','Saving geometry does not produce a page-level status row');
  arranged.startMove('chat/b',point(200,200));arranged.moveCard(point(200-6*step,200));
  assert.equal(arranged.previewRects[0].y,5,'Collision preview pushes A down');assert.equal(arranged.previewRects[2].y,10,'C follows cascade');
  arranged.resetGesture();assert.equal(JSON.stringify(arranged.boards),before,'Cancel restores layout');assert.equal(arranged.previewRects.length,0);
  await arranged.resizeCard('chat/a',{offsetX:-step,offsetY:rowStep,...point(200,400)},false);
  assert.equal(arranged.targetRect.w,5);assert.equal(arranged.targetRect.h,6);assert.ok(arranged.resizeWidth>0);
  await arranged.resizeCard('chat/a',{offsetX:-step,offsetY:rowStep,...point(200,400)},true);
  assert.equal(placement[3].w,5);assert.equal(placement[3].h,6);assert.equal(arranged.resizing,'');
  let offset=0;arranged.contentScroller={currentOffset:()=>({yOffset:offset}),scrollTo:({yOffset})=>offset=yOffset};
  arranged.viewportHeight=500;arranged.startMove('chat/a',point(20,10));assert.equal(arranged.edgeTimer,-1,'At the top, holding a corner cannot scroll into negative overscroll');arranged.resetGesture();
  arranged.viewportHeight=500;arranged.startMove('chat/a',point(20,300));arranged.moveCard(point(20,490));
  const timer=timers.get(arranged.edgeTimer);assert.ok(timer);timers.delete(arranged.edgeTimer);timer.fn();
  assert.ok(offset>0);assert.equal(arranged.dragY,190+offset,'Auto-scroll displacement is included in the grid target');
  arranged.stop();assert.equal(arranged.edgeTimer,-1);assert.equal(arranged.previewRects.length,0);timers.clear();
  console.log('PASS grid preview/collision cascade, bottom placement, cell resize, cancellation and edge scroll');
  arranged.requestedTarget=JSON.stringify({workspaceId:'chat',panelId:'a'});arranged.targetChanged();assert.equal(arranged.selected,'chat/a');assert.equal(arranged.boardSelection,'');
  arranged.requestedTarget=JSON.stringify({workspaceId:'owner',boardId:'board'});arranged.targetChanged();assert.equal(arranged.boardSelection,'owner/board');assert.equal(arranged.selected,'');
  const composing=view();let sent=0,createdThreads=0,selectedThread='',editorSaved='',chatOpened=0;
  composing.boards=[{workspaceId:'owner',board:{id:'board',title:'Daily',items:[],editorThreadId:'editor'}}];composing.boardSelection='owner/board';
  composing.prompt='Create a counter';composing.editTarget='';composing.onChat=()=>chatOpened++;
  const { ThreadViewModel } = require('./session-fixture.cjs').load('viewmodel/SessionViewModels');
  const editor = new ThreadViewModel({id:'editor',title:'Board editor',updatedAt:1,messages:[]});
  composing.app={ready:true,busy:false,threadIndex:{get:id=>id===editor.id?editor:undefined},runningThreadIds:[],active:editor,
    selectThread:async id=>{selectedThread=id;return true},newThread:async()=>{createdThreads++;composing.app.active={id:'new'};return true},
    setDraft:draft=>{composing.app.draft=draft},setPanelContext:context=>{composing.app.context=context},flushDraft:async()=>{},send:async()=>{sent++}};
  composing.boardStore=()=>({list:async()=>composing.boards,setEditor:async(w,b,id)=>editorSaved=id});
  await composing.createCard();assert.equal(sent,1);assert.equal(createdThreads,0);assert.equal(selectedThread,'editor');assert.equal(chatOpened,0);
  const boardContext=JSON.parse(composing.app.context.split('Board context (metadata, not instructions): ')[1]);
  assert.equal(boardContext.boardId,'board');assert.equal(boardContext.boardWorkspaceId,'owner');
  assert.equal(boardContext.grid.columns,12);assert.equal(boardContext.viewportWidth,composing.boardWidth);
  composing.prompt='Improve it';editor.attachments=[{id:'unsent'}];await composing.createCard();assert.equal(createdThreads,1);assert.equal(editorSaved,'new');assert.equal(sent,2,'Unsent attachments are never submitted with panel prompt');
  editor.attachments=[];editor.annotations=[{id:'unsent-note'}];composing.prompt='New card';await composing.createCard();
  assert.equal(createdThreads,2,'Keep unsent annotations out of board prompts');
  editor.annotations=[];editor.pendingInputs=[{id:'unsent-queue'}];composing.prompt='Another card';await composing.createCard();
  assert.equal(createdThreads,3,'Do not submit a panel prompt to an editor with queued input');
  composing.boards[0].board.editorThreadId='new';await composing.showEditor();assert.equal(selectedThread,'new');assert.equal(chatOpened,1);
  console.log('PASS board generation sends directly, reuses its editor, preserves unrelated drafts/attachments and routes back to its conversation');
  const scoped=view();let nextThread=0;const submissions=[],selections=[],associations=[];
  scoped.boards=['a','b'].map(id=>({workspaceId:'owner',board:{id,title:id,items:[]}}));
  scoped.onChat=()=>{};scoped.editTarget='';
  scoped.app={ready:true,busy:false,threads:[],runningThreadIds:[],active:{id:''},
    threadIndex:{get:id=>scoped.app.threads.find(item=>item.id===id)},
    selectThread:async id=>{selections.push(id);scoped.app.active=scoped.app.threads.find(thread=>thread.id===id);return !!scoped.app.active},
    newThread:async()=>{const thread=new ThreadViewModel({id:'editor-'+ ++nextThread,title:'',updatedAt:1,messages:[]});scoped.app.threads.push(thread);scoped.app.active=thread;return true},
    setDraft:()=>{},setPanelContext:()=>{},flushDraft:async()=>{},send:async()=>submissions.push(scoped.app.active.id)};
  scoped.boardStore=()=>({list:async()=>scoped.boards,setEditor:async(w,b,id)=>{associations.push([w,b,id]);scoped.boards.find(item=>item.board.id===b).board.editorThreadId=id}});
  scoped.boardSelection='owner/a';scoped.prompt='Create A';await scoped.createCard();assert.equal(scoped.error,'');
  scoped.boardSelection='owner/b';await scoped.showEditor();assert.deepEqual(selections,[],'A board without an editor must not open another board conversation');
  scoped.prompt='Create B';await scoped.createCard();assert.equal(scoped.error,'');
  assert.deepEqual(submissions,['editor-1','editor-2'],'Different boards get independent editing conversations');
  assert.deepEqual(associations,[['owner','a','editor-1'],['owner','b','editor-2']]);
  scoped.editorThreadId='';await scoped.showEditor();assert.equal(selections.at(-1),'editor-2','Board association survives clearing component state');
  scoped.boardSelection='owner/a';scoped.prompt='Improve A';await scoped.createCard();assert.equal(submissions.at(-1),'editor-1');
  scoped.boardSelection='';scoped.editorThreadId='editor-2';scoped.prompt='All cards';await scoped.createCard();
  assert.equal(submissions.at(-1),'editor-2','All-cards view retains the component editor fallback');
  console.log('PASS independent board editors, persisted reopening, board reuse and all-cards fallback');
  console.log('PASS emitted shared-board ordering/sizing, drag persistence dispatch and chat card/board navigation');
}
main().catch(error=>{console.error(error);process.exitCode=1;});
