// Driven by test-builtin-widgets-browser.cjs using the production host and packaged definitions.
async (page, host, definitions, outputDirectory, balanceMotion, departure) => {
  const failures=[],requests=[];
  page.on('pageerror',error=>failures.push(error.message));
  await page.route('**/*',route=>{requests.push(route.request().url());route.abort();});
  const check=(condition,message)=>{if(!condition)throw Error(message);};
  const capture=async(frame,id)=>{
    if(outputDirectory)await frame.locator('article').screenshot({path:outputDirectory+'/'+id+'.png'});
  };
  for(const id of ['tarot','ascii','balance','clock','focus','todo','countdown','guide-welcome','guide-move','guide-resize']){
    check(definitions[id],'Missing packaged fixture: '+id);
  }
  async function mount(spec,options={}){
    const viewport={width:options.width||page.viewportSize().width,height:spec.view.height+(options.paintStrip||0)};
    await page.setViewportSize(viewport);
    await page.goto('data:text/html;charset=utf-8,'+encodeURIComponent(host));
    await page.waitForFunction(({width,height})=>window.__tinybotHostReady===true&&innerWidth===width&&innerHeight===height,viewport);
    const context={data:spec.data,inputs:Object.fromEntries(Object.entries(spec.inputs||{}).map(([key,input])=>[key,input.default])),title:spec.title,status:'ready',canRefresh:!!spec.source,locale:options.locale||'zh-CN',theme:'light',tokens:{text:'#202822','text-secondary':'#788078',surface:'#ffffff',accent:'#286b56',border:'#e4e7e2'}};
    await page.evaluate(({spec,context,options})=>{
      window.messages=[];window.stored=options.stored||{value:null,revision:'initial'};window.failSave=false;window.seq=0;
      window.probePanel=context;
      const channel=new MessageChannel();window.nativePort=channel.port1;
      channel.port1.onmessage=event=>{
        const data=JSON.parse(event.data);window.messages.push(data);
        // Model the native viewport's small CSS/vp rounding difference on height feedback.
        if(data.type==='resize'&&options.autoHeight&&!options.fixedViewport&&window.messages.filter(message=>message.type==='resize').length<24){
          document.documentElement.style.height=(data.height+2)+'px';
        }
        if(data.type==='storageLoad' && !options.holdStartupRead)channel.port1.postMessage(JSON.stringify({type:'storageResult',id:data.id,snapshot:window.stored}));
        if(data.type==='storageSave'){
          if(window.failSave||data.revision!==window.stored.revision)channel.port1.postMessage(JSON.stringify({type:'storageResult',id:data.id,error:'Test save conflict'}));
          else {window.stored={value:data.value,revision:'saved-'+ ++window.seq};channel.port1.postMessage(JSON.stringify({type:'storageResult',id:data.id,snapshot:window.stored}));}
        }
        if(data.type==='panelRefresh'&&options.balanceMotion){
          channel.port1.postMessage(JSON.stringify({type:'panelResult',id:data.id}));
        }
      };
      window.postMessage('tinybot-web-port','*',[channel.port2]);
      const view={...spec.view,css:spec.view.css+'\nhtml{--tinybot-card-height:'+(options.autoHeight&&!options.fixedViewport?'auto':'100vh')+'}'};
      channel.port1.postMessage(JSON.stringify({type:'init',spec:view,values:{},active:true,desktopEditor:options.desktopEditor,paintStrip:options.paintStrip,widgetProbe:options.widgetProbe,snapshotMode:!!options.widgetProbe,preflight:!!(options.probe||options.widgetProbe),autoHeight:!!options.autoHeight,panel:context,
        panelProbe:options.probe?{width:options.width,height:spec.view.height,checks:spec.checks}:undefined}));
    },{spec,context,options});
    if (options.holdStartupRead) {
      await page.waitForFunction(() => messages.some(m => m.type === 'storageLoad'));
      await page.evaluate(async () => {
        for (let i = 0; i < 4; i++) await new Promise(requestAnimationFrame);
        if (messages.some(m => m.type === 'ready')) throw Error('View reported ready before restoring the card');
        const {id} = messages.find(m => m.type === 'storageLoad');
        nativePort.postMessage(JSON.stringify({type:'storageResult', id, snapshot:window.stored}));
      });
    }
    try { await page.waitForFunction(()=>messages.some(message=>message.type==='ready'||message.type==='error')); }
    catch(error){
      const observed=await page.evaluate(()=>messages.map(message=>message.type));
      throw Error('Host did not complete '+spec.title+' startup at '+viewport.width+'px. Messages: '+JSON.stringify(observed),{cause:error});
    }
    const errors=await page.evaluate(()=>messages.filter(message=>message.type==='error'));
    if (options.holdStartupRead && !errors.length) {
      await page.evaluate(() => {
        if (document.elementFromPoint(0, 0)?.tagName !== 'IFRAME' ||
            document.body.lastElementChild.style.backgroundColor !== 'rgb(0, 255, 0)') throw Error('Missing unobtrusive content paint marker');
        nativePort.postMessage(JSON.stringify({type:'contentPresentation', painted:false}));
      });
      await page.waitForFunction(() => messages.filter(m => m.type === 'ready').length >= 2);
    }
    if (!options.probe && !options.widgetProbe && !errors.length) {
      await page.evaluate(() => nativePort.postMessage(JSON.stringify({type:'contentPresentation', painted:true})));
      await page.waitForFunction(() => document.body.lastElementChild.tagName === 'IFRAME');
    }
    const frame=page.frames().find(frame=>frame.parentFrame());
    if(errors.length){
      const layout=frame&&await frame.evaluate(()=>({width:innerWidth,height:innerHeight,controls:[...document.querySelectorAll('button')]
        .map(button=>({id:button.id,width:button.getBoundingClientRect().width,height:button.getBoundingClientRect().height,
          visibility:getComputedStyle(button).visibility}))}));
      throw Error(spec.title+' at '+viewport.width+'px: '+JSON.stringify({errors,layout}));
    }
    const tap=await frame.evaluate(()=>getComputedStyle(document.documentElement).webkitTapHighlightColor);
    check(tap==='rgba(0, 0, 0, 0)','Default browser tap highlight must be transparent: '+tap);
    return frame;
  }
  async function captureChoice(spec, button, stored={value:null,revision:'initial'}) {
    const frame=await mount(spec,{width:344,widgetProbe:button,stored,paintStrip:2});
    check(await frame.evaluate(()=>innerHeight)===spec.view.height,'Paint strip changed the card viewport');
    check(!await page.evaluate(()=>document.querySelector('iframe').nextElementSibling.style.backgroundColor),'Paint strip signalled before the click');
    await page.evaluate(()=>nativePort.postMessage(JSON.stringify({type:'snapshot'})));
    await page.waitForFunction(()=>messages.some(m=>m.type==='snapshotReady'||m.type==='error'));
    return page.evaluate(revision=>{
      const result=messages.find(m=>m.type==='snapshotReady');
      if(!result) throw Error(JSON.stringify(messages));
      if(document.querySelector('iframe').nextElementSibling.style.backgroundColor!=='rgb(0, 255, 0)') throw Error('Missing presented-frame marker');
      if(stored.revision!==revision||messages.some(m=>m.type==='storageSave')) throw Error('Rehearsal wrote live data');
      return JSON.parse(result.message);
    },stored.revision);
  }
  const form = { title: 'Departure', data: {}, view: { ...definitions.tarot.view, html: departure, css: '', js: '' } };
  for (const desktopEditor of [false, true]) {
    const frame = await mount(form, { width: 344, desktopEditor, holdStartupRead: true });
    check(await frame.evaluate(() => tinybot.panel.desktopEditor) === desktopEditor, 'Desktop capability reflects the host');
    check(!await page.evaluate(() => messages.some(m => m.type === 'desktopResult')), 'Opening an editor must not publish');
    await frame.locator('#place').fill('Marina');
    if (desktopEditor) await page.waitForFunction(() => messages.some(m => m.type === 'desktopResult'));
    await frame.locator('#time').fill('10:01');
    await frame.locator('#mode').selectOption('骑行');
    await frame.locator('#generate').click();
    await frame.locator('#destination').waitFor({state:'visible'});
    check(await frame.locator('#destination').textContent() === 'Marina', 'Show the saved result');
    if (desktopEditor) {
      check(await page.evaluate(() => stored.value.place === 'Marina'), 'Generated result uses persistent storage');
      await page.evaluate(() => { messages.length = 0; });
      await frame.locator('#edit').click();
      await page.waitForFunction(() => messages.some(m => m.type === 'desktopResult'));
      await frame.locator('#place').fill('Sentosa');
      await frame.locator('#generate').click();
      await page.waitForFunction(() => stored.value.place === 'Sentosa');
    } else {
      check(!await page.evaluate(() => messages.some(m=>m.type==='desktopResult')), 'Ordinary app cards must not publish to the launcher');
    }
  }
  const mixed = { ...form, view: { ...form.view, html: `<input type="date"><div>${['prev','next','today','draw','reset'].map(id =>
    '<button id="'+id+'">'+id+'</button>').join('')}</div><script>
    let snapshot; tinybot.storage.load().then(s => {snapshot=s; document.querySelectorAll('button').forEach(b =>
      b.onclick=async()=>{snapshot=await tinybot.storage.save({action:b.id},snapshot.revision)})});</script>` } };
  const mixedTargets = await captureChoice(mixed,'?');
  check(mixedTargets.length === 5 && mixedTargets.every(t => !t.flip), 'A date picker can share a widget with five ordinary actions');
  const redraw = await captureChoice(mixed,'draw');
  check(redraw.value.action === 'draw' && redraw.targets.length === 5, 'Run the original one-tap handler alongside a date picker');
  const oldCard = await mount(definitions.tarot, { width:344, desktopEditor:true });
  await oldCard.locator('#middle').click();
  await page.waitForFunction(() => stored.value?.position === 1);
  await oldCard.locator('#again').click();
  await page.waitForFunction(() => stored.value === null);
  const tarotTargets=await captureChoice(definitions.tarot,'?');
  check(tarotTargets.map(t=>t.id).join(',')==='left,middle,right','Discover all original tarot controls in display order');
  const slowFlip={...definitions.tarot,view:{...definitions.tarot.view,
    css:definitions.tarot.view.css+' .card.face{animation-duration:900ms!important}'}};
  await captureChoice(slowFlip,'middle');
  const revealed=page.frames().find(frame=>frame.parentFrame()).locator('#middle');
  check(await revealed.evaluate(el=>getComputedStyle(el).transform==='none'),'Snapshot kept the HTML flip edge-on');
  for(const [position,target] of tarotTargets.entries()){
    const edit=await captureChoice(definitions.tarot,target.id);
    check(edit.scope==='shared'&&edit.revision==='initial'&&edit.value.position===position,'Use the actual selected HTML button');
    check(edit.targets.map(t=>t.id).join(',')==='again','The revealed card exposes its own reset control');
    const reset=await captureChoice(definitions.tarot,'again',{value:edit.value,revision:'desktop'});
    check(reset.value===null && reset.revision==='desktop' && reset.targets.length===3,'Reset restores all three draw controls');
    const frame=await mount(definitions.tarot,{stored:{value:edit.value,revision:'desktop'}});
    check(await frame.locator('#'+target.id).evaluate(el=>el.classList.contains('face')),'Original card restores the chosen face');
  }
  const anonymous = {...definitions.tarot,view:{...definitions.tarot.view,html:definitions.tarot.view.html.replace("initialize(render,value", "cards.forEach(el => el.removeAttribute('id')); initialize(render,value")}};
  const anonymousTarget=(await captureChoice(anonymous,'?'))[1];
  check(anonymousTarget.id==='@1' && (await captureChoice(anonymous,anonymousTarget.id)).value.position===1,'Adapt an old button without an ID');
  const clock=await captureChoice(definitions.clock,'format');
  check(clock.value.hour12===true,'Existing clock adapts through its original handler');
  check(await captureChoice(definitions.ascii,'warp')===null,'A transient animation must open the original');
  for(const width of [174,344]){
    await page.setViewportSize({width,height:600});
    for(const [id,spec]of Object.entries(definitions))if(id!=='guide-welcome'||width===344)await mount(spec,{probe:true,width});
  }
  {
    let ascii=await mount(definitions.ascii,{width:344});
    check(await ascii.locator('#mode').textContent()==='TINYBOT','ASCII starts with the Tinybot mascot');
    check(!(await ascii.locator('header').textContent()).includes('ASCII / 001'),'Remove the ASCII sequence label');
    const first=await ascii.locator('#ascii').textContent();
    await ascii.waitForFunction(previous=>document.getElementById('ascii').textContent!==previous,first);
    check((await ascii.locator('#ascii').textContent()).replace(/\s/g,'').length>80,'ASCII field must contain real generated geometry');
    check(Math.abs((await ascii.locator('article').boundingBox()).height-208)<1,'Banner fills the 12x5 viewport');
    check(!(await ascii.evaluate(()=>document.documentElement.scrollWidth>innerWidth||document.documentElement.scrollHeight>innerHeight)),'ASCII banner fits without scrolling');
    await capture(ascii,'ascii-mascot');
    await ascii.locator('#warp').click();await ascii.locator('#mode').filter({hasText:'ORBITAL'}).waitFor();
    const orbital=await ascii.locator('#ascii').textContent();
    await ascii.waitForFunction(previous=>document.getElementById('ascii').textContent!==previous,orbital);
    await capture(ascii,'ascii-orbital');
    await ascii.locator('#warp').click();await ascii.locator('#mode').filter({hasText:'HYPERDRIVE'}).waitFor();
    await capture(ascii,'ascii-hyperdrive');
    await ascii.locator('#warp').click();await ascii.locator('#mode').filter({hasText:'TINYBOT'}).waitFor();
    check((await page.evaluate(()=>messages)).every(message=>!['storageLoad','storageSave','panelRefresh','panelMailRead'].includes(message.type)),'Animation runs locally without storage, source or model requests');
    await page.evaluate(()=>nativePort.postMessage(JSON.stringify({type:'state',values:{},active:false,panel:probePanel})));
    await ascii.waitForFunction(()=>!tinybot.active);await page.waitForTimeout(100);
    const paused=await ascii.locator('#ascii').textContent();await page.waitForTimeout(350);check(paused===await ascii.locator('#ascii').textContent(),'Inactive ASCII animation pauses');
    await page.emulateMedia({reducedMotion:'reduce'});ascii=await mount(definitions.ascii,{width:344});
    await page.waitForTimeout(100);const still=await ascii.locator('#ascii').textContent();await page.waitForTimeout(350);
    check(still===await ascii.locator('#ascii').textContent(),'Reduced motion shows a static ASCII scene');
    await page.emulateMedia({reducedMotion:'no-preference'});
  }
  await page.setViewportSize({width:344,height:480});
  let frame=await mount(definitions.todo);
  await frame.locator('#new-task').fill('<b>A real task</b>');await frame.locator('#add-task').click();
  await frame.waitForFunction(()=>document.querySelectorAll('.task').length===1);
  check(await frame.locator('.check span').textContent()==='<b>A real task</b>','Tasks must render as text');
  check(await frame.locator('#tasks b').count()===0,'Task HTML must not execute');
  await frame.locator('.check').click();await page.waitForFunction(()=>stored.value.items[0].done===true);
  const stored=await page.evaluate(()=>stored);frame=await mount(definitions.todo,{stored});
  await frame.locator('.check[aria-pressed=true]').waitFor();
  await page.evaluate(()=>{window.failSave=true;});await frame.locator('.remove').click();
  await frame.locator('#status').filter({hasText:'Test save conflict'}).waitFor();
  check(await frame.locator('.task').count()===1,'Save failures must retain persisted tasks');
  await capture(frame,'todo');
  frame=await mount(definitions.countdown);
  await frame.locator('#event-name').fill('下一次旅行');await frame.locator('#event-date').fill('2030-01-01');await frame.locator('#save-event').click();
  await frame.locator('#event-form').waitFor({state:'hidden'});check(await frame.locator('#event').textContent()==='下一次旅行','Countdown saved event');
  await capture(frame,'countdown');
  if(outputDirectory)for(const id of ['clock','balance']){frame=await mount(definitions[id]);await capture(frame,id);}
  frame=await mount(definitions.clock,{locale:'en'});await frame.locator('#format').click();await page.waitForFunction(()=>stored.value?.hour12===true);
  await page.evaluate(()=>nativePort.postMessage(JSON.stringify({type:'state',values:{},active:true,panel:{data:{},inputs:{},locale:'en',theme:'dark',tokens:{text:'#eeeeee','text-secondary':'#a5ada7',surface:'#151b17',accent:'#8ac9ac',border:'#35443b'},canRefresh:false,status:'ready'}})));
  await frame.waitForFunction(()=>getComputedStyle(document.getElementById('time')).color==='rgb(238, 238, 238)');
  const overflow=await frame.evaluate(()=>document.documentElement.scrollWidth>innerWidth);check(!overflow,'English 12h clock overflow');
  const balance=definitions.balance;
  frame=await mount({...balance,data:{...balance.data,amounts:[{currency:'USD',label:'Account',kind:'account',total:'123.45'}],checkedAt:1}},
    {stored:{value:{balanceHidden:true},revision:'legacy'},balanceMotion:true});
  check(await frame.locator('#privacy').count()===0,'Balance has no hide control');
  check(await frame.locator('#amount').getAttribute('aria-label')==='$123.45','USD amount includes its symbol and ignores old hide preferences');
  check((await page.evaluate(()=>messages)).every(message=>message.type!=='storageLoad'&&message.type!=='storageSave'),'Balance has no privacy storage dependency');
  await frame.evaluate(balanceMotion);
  check((await page.evaluate(()=>messages.filter(message=>message.type==='panelRefresh').length))===2,'Both refreshes cross the native port');
  await frame.locator('#account').click();
  await frame.waitForFunction(() => document.getElementById('account-panel').getAnimations({ subtree: true }).length === 0);
  const pickerIsConcentric = await frame.evaluate(() => {
    const surface = document.querySelector('.panel-surface');
    const lastOption = document.querySelector('.account-option:last-child');
    const outer = surface.getBoundingClientRect();
    const inner = lastOption.getBoundingClientRect();
    const radiusDifference = parseFloat(getComputedStyle(surface).borderBottomRightRadius) -
      parseFloat(getComputedStyle(lastOption).borderBottomRightRadius);
    return [inner.left - outer.left, outer.right - inner.right, outer.bottom - inner.bottom]
      .every(inset => Math.abs(inset - radiusDifference) < 0.1);
  });
  check(pickerIsConcentric, 'The balance account picker has concentric bottom corners');
  frame=await mount({...balance,data:{...balance.data,amounts:[{currency:'CNY',label:'账户余额',kind:'account',total:'94.63'}],checkedAt:1}},{width:344});
  check(await frame.locator('#amount').getAttribute('aria-label')==='￥94.63','CNY balance includes the requested yuan symbol');
  await capture(frame,'balance-currency');
  for(const [row,expected] of [[{currency:'CNY',total:'0.00'},'￥0.00'],[{currency:'credits',total:'1234.56789'},'1,234.56789 credits'],[{currency:'CNY',unlimited:true},'无限额'],[{currency:'CNY'},'未返回额度']]){
    frame=await mount({...balance,data:{...balance.data,amounts:[{...row,label:'Balance',kind:'account'}],checkedAt:1}},{width:174});
    check(await frame.locator('#amount').getAttribute('aria-label')===expected,'Currency must preserve precision, zero and quota semantics: '+expected);
    check(!(await frame.evaluate(()=>document.documentElement.scrollWidth>innerWidth)),'Currency amount must fit a narrow card');
  }
  {
    for(const id of ['guide-welcome','guide-move','guide-resize']){
      for(const width of [174,344]){
        frame=await mount({...definitions[id],view:{...definitions[id].view,height:720}},{width,autoHeight:true});
        await page.waitForFunction(()=>messages.some(message=>message.type==='resize'));
        await page.waitForTimeout(350);
        const before=await frame.locator('article').boundingBox();
        check(before.height<500,'Inline guide must shrink to natural content: '+id);
        await page.evaluate(()=>document.documentElement.style.height=(parseFloat(document.documentElement.style.height)+120)+'px');
        await page.waitForTimeout(150);
        const after=await frame.locator('article').boundingBox();
        check(Math.abs(before.height-after.height)<1,'Inline guide must not depend on its viewport: '+id);
        check(await page.evaluate(()=>messages.filter(message=>message.type==='resize').length)<4,'Guide height feedback must settle: '+id);
      }
      frame=await mount(definitions[id],{width:344,autoHeight:true,fixedViewport:true});
      check(Math.abs((await frame.locator('article').boundingBox()).height-definitions[id].view.height)<1,'Board guide must fill its explicit viewport: '+id);
    }
    for(const id of ['guide-welcome','guide-move','guide-resize']){
      frame=await mount(definitions[id],{width:id==='guide-welcome'?344:166});
      check(!(await frame.locator('h1,h2').textContent()).includes('\\n'),'Guide line breaks must render');
      await frame.waitForFunction(()=>[...document.querySelectorAll('[data-reveal]')].every(element=>element.getAnimations().every(animation=>animation.playState==='finished')));
      await capture(frame,id);
    }
    frame=await mount(definitions['guide-move'],{width:166});
    await frame.waitForFunction(()=>document.querySelector('article').getAnimations({subtree:true}).some(animation=>animation.playState==='running'));
    await page.evaluate(()=>nativePort.postMessage(JSON.stringify({type:'state',values:{},active:false,panel:probePanel})));
    await frame.waitForFunction(()=>!tinybot.active);
    check(await frame.evaluate(()=>document.querySelector('article').getAnimations({subtree:true}).every(animation=>animation.playState!=='running')),'Guide effects must pause while inactive');
    await page.emulateMedia({reducedMotion:'reduce'});
    frame=await mount(definitions['guide-welcome']);
    check(await frame.evaluate(()=>document.querySelector('article').getAnimations({subtree:true}).length)===0,'Reduced motion must show static readable content');
    check(await frame.locator('h1').evaluate(element=>getComputedStyle(element).webkitTextFillColor)!=='rgba(0, 0, 0, 0)','Reduced-motion headline must remain visible');
    await page.emulateMedia({reducedMotion:'no-preference'});
  }
  const startedAt=Date.parse('2026-01-01T12:00:00Z');
  await page.clock.setFixedTime(startedAt);
  frame=await mount(definitions.focus,{width:344});
  await frame.locator('#toggle').click();await page.waitForFunction(()=>stored.value?.running===true);
  const timer=await page.evaluate(()=>stored);
  check(timer.value.deadline===startedAt+25*60*1000,'Starting focus must store an absolute deadline');
  await page.clock.setFixedTime(timer.value.deadline-2350);
  frame=await mount(definitions.focus,{width:344,stored:timer});
  const value=await frame.locator('#remaining').textContent();
  check(value==='00:03','Restored focus must subtract elapsed time from the persisted deadline: '+value);
  await frame.locator('#toggle').click();await page.waitForFunction(()=>stored.value?.running===false);
  await frame.locator('#mode-short').click();await page.waitForFunction(()=>stored.value.mode==='short');
  check(await frame.locator('#remaining').textContent()==='05:00','Short break duration');
  await capture(frame,'focus');
  check(!failures.length,JSON.stringify(failures));check(!requests.length,'Built-ins must not fetch external resources');
  return {cards:Object.keys(definitions).length,probeWidths:[174,344],persistence:true,saveConflict:true,timerResume:true,themes:true,tapHighlight:'transparent',guideMotion:true,guideAutoHeight:true,networkRequests:requests.length};
}
