// Exercise production session/runtime and live dispatch; native network and vault are deterministic fixtures.
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm'), assert = require('node:assert/strict');
const { compileModule } = require('./arkts-test.cjs');
const root = path.resolve(__dirname, '../entry/src/main/ets'), cache = new Map();
let ids = 0;
const nativeSecrets = new Map(), nativeLogs = [];
function load(file) {
  file = path.resolve(file.endsWith('.ets') ? file : file + '.ets');
  if (cache.has(file)) return cache.get(file);
  const exports = {}; cache.set(file, exports);
  vm.runInNewContext(compileModule(fs.readFileSync(file, 'utf8'), { decorators: true }),
    { exports, setTimeout, clearTimeout, console, Observed: x => x, require: id => {
      if (id === '@kit.ArkTS') return { util: { generateRandomUUID: () => 'native-' + ++ids } };
      if (id === '@kit.PerformanceAnalysisKit') return { hilog: { error: (...args) => nativeLogs.push(args) } };
      if (id.startsWith('@kit.')) return {};
      return load(path.resolve(path.dirname(file), id));
    } }, { filename: file });
  return exports;
}
const from = name => load(path.join(root, name));
const stub = (name, value) => cache.set(path.join(root, name + '.ets'), value);
const connections = [], calls = [];
class FakeMcp {
  constructor(server) { this.server = structuredClone(server); connections.push(this.server); }
  async list(cancel) { cancel.check(); return [{ name: 'echo', description: 'Echo text', inputSchema: { type: 'object' } }]; }
  async call(name, args, cancel) { cancel.check(); calls.push({ server: this.server, name, args }); return { text: args.text }; }
}
stub('services/CredentialStore', { CredentialStore: class {
  async write(k, v) { nativeSecrets.set(k, v); } async read(k) { return nativeSecrets.get(k) || ''; } async remove(k) { nativeSecrets.delete(k); }
} });
stub('services/McpOAuth', { McpOAuth: { login: async () => 'oauth-alias' } });
const { emptyData, parseAppData } = from('model/Conversation');
const { defaultAssistantOptions } = from('model/AssistantOptions');
const { defaultProductivity } = from('model/Productivity');
const { modelConfig } = from('model/ProviderProfiles');
const { parseSkill, skillCatalog, validateExtensions } = from('model/Skills');
const { seedBuiltinSkills, builtinSkillInfo } = from('model/BuiltinSkills');
const { BUILTIN_SKILL_DOCUMENTS } = from('model/BuiltinSkillCatalog');
const { mergeBackupSkills } = from('model/BackupSettings');
const { parseMcpRequest, parseSkillRequest, saveSkillCandidate } = from('model/ResourceManagement');
const { Cancellation } = from('services/Cancellation');
const { ToolApproval } = from('services/ToolApproval');
const { prepareNativeMcp } = from('services/NativeResourceSetup');
const { SkillInstaller } = from('services/SkillInstaller');
const { SkillTools } = from('services/SkillTools');
const { UserGuideTools } = from('services/UserGuideTools');
const { McpTools } = from('services/McpTools');
const { ToolSet } = from('services/ToolSet');
const { ProviderRegistry } = from('services/providers/ProviderRegistry');
const { AgentRuntime } = from('services/AgentRuntime');
const { SessionService } = from('services/SessionService');
const document = (name = 'test-skill', body = 'Follow the reference.') => `---\nname: ${name}\ndescription: Test workflow\n---\n${body}\n`;
const call = (name, args) => ({ id: 'call-' + ++ids, type: 'function', function: { name, arguments: JSON.stringify(args) } });
const reply = (content = 'done', toolCalls = []) => ({ content, toolCalls });
const invoke = (tools, name, args, cancel = new Cancellation()) => tools.execute(call(name, args), cancel);
function seed() {
  const data = emptyData(), profile = { id: 'test', name: 'Test', protocol: 'chat-completions', baseUrl: 'https://example.com/v1',
    credentialAlias: '', noApiKey: true, enabled: true, models: ['model'], contextWindow: 32768 };
  data.productivity = defaultProductivity(); data.productivity.options = defaultAssistantOptions(); data.productivity.options.autoMemory = false;
  data.providerProfiles = [profile]; data.config = modelConfig([profile], { providerId: 'test', modelId: 'model' }, data.config);
  data.threads = [{ id: 'chat', title: 'Test', titleEdited: true, updatedAt: 1, messages: [], draft: '', modelRef: { providerId: 'test', modelId: 'model' } }];
  data.activeThreadId = 'chat'; return data;
}
async function fixture(data = seed(), beforeSave = async () => {}, toolApproval) {
  const requests = [], errors = [], logs = [], secrets = new Map(); let liveTools;
  const repo = { saved: JSON.stringify(data), beforeSave, load: async () => parseAppData(repo.saved),
    save: async d => { const text = JSON.stringify(d); await repo.beforeSave(d); repo.saved = text; } };
  const provider = { info: { id: 'test', name: 'Test', protocol: 'test', defaultBaseUrl: '', defaultModel: 'model' }, endpoint: b => b,
    respond: async () => reply(), stream: async (r, c, emit) => { requests.push({ ...r, messages: r.messages.slice() }); const result = await provider.respond(r); c.check(); emit(result.content); return result; } };
  const registry = new ProviderRegistry(); registry.register(provider);
  const keys = { read: async k => secrets.get(k) || '', write: async (k,v) => secrets.set(k,v), remove: async k => secrets.delete(k) };
  const approval = { request: async (_title, _detail, cancel) => cancel.check() };
  const resources = { createId: () => 'id-' + ++ids, ensureWorkspace: async () => {}, configureProviders: () => {},
    tools: (_id, extensions, selected, extras, _attachments, live) => {
      liveTools = new ToolSet([new UserGuideTools(), new SkillTools(extensions.skills, selected, () => live.skills()), new McpTools(extras.servers, approval, server => new FakeMcp(server), () => live.servers())]); return liveTools;
    }, reportError: (_event, error) => errors.push(typeof error === 'string' ? error : error.message), reportResources: s => logs.push(s),
    installSkill: async source => ({ ...parseSkill(document('downloaded')), source: { url: source, installedAt: 1, modified: false } }),
    prepareMcp: async (server, request, cancel) => { cancel.check(); if (request.auth === 'bearer') { server.credentialAlias = 'secret-' + ++ids; await keys.write(server.credentialAlias, 'PRIVATE-TOKEN'); } return server; },
    testMcp: async (_server, cancel) => { cancel.check(); return 1; } };
  const session = new SessionService(repo, new AgentRuntime(registry, keys), keys, resources, toolApproval); await session.initialize();
  return { session, repo, provider, requests, resources, errors, logs, secrets, keys, tools: () => liveTools,
    send: async script => { let i = 0; provider.respond = async () => i < script.length ? reply('', [script[i++]]) : reply(); session.setDraft('Manage my resources'); await session.send(); } };
}
const receipts = f => f.requests.flatMap(r => r.messages.filter(m => m.role === 'tool').map(m => m.content));
async function main() {
  const bundledNames = BUILTIN_SKILL_DOCUMENTS.map(item => item.name);
  const builtins = await fixture();
  assert.deepEqual(Array.from(builtins.session.snapshot().extensions.skills, item => item.name), Array.from(bundledNames));
  assert.deepEqual(Array.from((await builtins.repo.load()).extensions.seededBuiltinSkills), Array.from(bundledNames));
  const builtinTools = new SkillTools(builtins.session.snapshot().extensions.skills);
  for (const entry of BUILTIN_SKILL_DOCUMENTS) {
    const skill = builtins.session.snapshot().extensions.skills.find(item => item.name === entry.name);
    assert.equal(skill.enabled, true); assert.equal(skill.manualOnly, false);
    assert.equal(builtinSkillInfo(skill).title, entry.title);
    const read = JSON.parse(await invoke(builtinTools, 'read_skill', { name: entry.name }));
    assert.equal(read.content, entry.document); assert.equal(read.kind, 'skill_instructions');
  }
  assert.ok(skillCatalog(builtins.session.snapshot().extensions.skills).includes(bundledNames[0]));
  assert.ok(!bundledNames.some(name => ['document-brief', 'web-research', 'notes-to-actions', 'data-analysis'].includes(name)));
  const guideFiles = ['docx','xlsx','pptx','pptx-editing','financial-report'];
  const office = JSON.parse(await invoke(builtinTools,'read_skill',{name:'office'}));
  for (const id of guideFiles) {
    const path = 'references/' + id + '.md';
    assert.ok(office.content.includes(path) && office.files.includes(path));
    const ref = JSON.parse(await invoke(builtinTools,'read_skill',{name:'office',path}));
    assert.match(ref.content,/office\./);
  }
  assert.match(JSON.parse(await invoke(builtinTools,'read_skill',{name:'orchestration'})).content,/stream_settled/);
  const previewChat = await fixture();
  await previewChat.send([call('read_skill', {name:'preview'})]);
  const initial = previewChat.requests[0];
  assert.ok(initial.messages.some(m => m.runtimeContext && m.content.includes('"name":"preview"')));
  assert.ok(initial.messages.every(m => !m.content.includes('tinybot.animate')));
  const guide = JSON.parse(receipts(previewChat)[0]);
  assert.equal(guide.kind,'skill_instructions');
  for (const key of ['tinybot.animate','OrbitControls','echarts','imagePath','browser_open','reference']) {
    assert.ok(guide.content.includes(key), key);
  }
  assert.equal(guide.content, BUILTIN_SKILL_DOCUMENTS.find(item => item.name === 'preview').document);
  console.log('PASS preview authoring guide travels only in the requested Skill receipt');
  const helpName = 'tinybot-help';
  const helpData = seed();
  helpData.extensions = { webEnabled: false, skills: [], seededBuiltinSkills: bundledNames.filter(name => name !== helpName) };
  const help = await fixture(helpData);
  const installedHelp = (await help.repo.load()).extensions.skills.find(skill => skill.name === helpName);
  assert.equal(installedHelp.files.length, 0, 'Upgrades install the Skill without persisting a stale copy of the manual');
  const helpTools = new SkillTools([installedHelp]);
  const helpIndex = JSON.parse(await invoke(helpTools, 'read_skill', { name: helpName }));
  for (const [, file] of helpIndex.content.matchAll(/`((?:getting-started|guide)\/[\w-]+\.md)`/g)) {
    assert.ok(helpIndex.files.includes(file), 'Skill instructions refer to a missing guide: ' + file);
  }
  assert.ok(helpIndex.files.includes('guide/life-boards.md'));
  assert.ok(helpIndex.files.every(file => /^(getting-started|guide)\/[\w-]+\.md$/.test(file)));
  for (const file of helpIndex.files) {
    const source = fs.readFileSync(path.join(__dirname, '../docs', file), 'utf8').replace(/\r\n/g, '\n');
    let content = '', nextOffset = 0;
    do {
      const page = JSON.parse(await invoke(helpTools, 'read_skill', { name: helpName, path: file, offset: nextOffset, limit: 2048 }));
      assert.equal(page.kind, 'reference_data');
      content += page.content; nextOffset = page.nextOffset;
    } while (nextOffset !== undefined);
    assert.equal(content, source, file);
    for (const [, target] of content.matchAll(/\]\(\/(?!\/)([^)#\s]+)(?:#[^)]*)?\)/g)) {
      const chapter = (target.endsWith('/') ? target + 'index' : target) + '.md';
      assert.ok(helpIndex.files.includes(chapter), file + ' links to a chapter unavailable in chat: ' + chapter);
    }
  }
  const changed = parseSkill(document(helpName, 'My own guide.'));
  await assert.rejects(() => invoke(new SkillTools([changed]), 'read_skill', { name: helpName, path: 'guide/chat.md' }), /guide\/chat\.md/);
  const question = '换手机怎么带走聊天记录？';
  const steps = [{ name: helpName }, { name: helpName, path: 'guide/cloud-backup.md' }];
  help.provider.respond = async () => steps.length ? reply('', [call('read_skill', steps.shift())]) : reply('完成');
  help.session.setDraft(question); await help.session.send();
  assert.ok(help.requests[0].messages.some(message => message.content.includes(helpName)));
  assert.ok(help.requests[0].messages.every(message => !message.content.includes('## 本地完整备份')));
  assert.ok(receipts(help).some(content => content.includes('导出完整备份')));
  const expandedHelp = from('model/Skills').expandSkillCommand('/skill:tinybot-help 怎么做一张卡片？', [installedHelp]);
  assert.ok(expandedHelp.includes('guide/life-boards.md') && !expandedHelp.includes('## 做第一张卡片'));
  console.log('PASS normal chat and explicit help discover version-matched, paged user docs without web access or persisted chapter bodies');
  const manualData = seed();
  manualData.extensions = { webEnabled: false, skills: [], seededBuiltinSkills: bundledNames };
  const guideChat = await fixture(manualData);
  assert.equal(guideChat.session.snapshot().extensions.skills.length, 0);
  const guideQuestion = '请问怎么导入 deepseek 会话？';
  guideChat.provider.respond = async request => {
    const result = request.messages.findLast(message => message.role === 'tool');
    if (result) {
      const entry = JSON.parse(result.content).matches[0].links.find(link => link.url.endsWith('/import-deepseek'));
      return reply('打开 [' + entry.title + '](' + entry.url + ') 选择文件。');
    }
    assert.ok(request.tools.some(tool => tool.function.name === 'search_user_guide'));
    assert.ok(request.messages.every(message => !message.content.includes('选择本地 ZIP 文件')));
    return reply('', [call('search_user_guide', { query: guideQuestion })]);
  };
  guideChat.session.setDraft(guideQuestion); await guideChat.session.send();
  const found = JSON.parse(receipts(guideChat).at(-1)).matches;
  assert.equal(found[0].heading, '导入 DeepSeek 会话'); assert.equal(found[0].path, 'guide/chat.md');
  assert.match(found[0].content, /选择本地 ZIP 文件/);
  assert.ok(found.length <= 3);
  for (const hit of found) {
    const source = fs.readFileSync(path.join(__dirname, '../docs', hit.path), 'utf8').replace(/\r\n/g, '\n');
    assert.ok(hit.content.length <= 1200 && source.startsWith(hit.content, hit.offset));
  }
  const guideTools = new UserGuideTools();
  const search = async query => JSON.parse(await invoke(guideTools, 'search_user_guide', { query })).matches;
  assert.match((await search('WEBdav 文件夹'))[0].heading, /WebDAV.*文件夹/);
  assert.equal((await search('怎么让它记住我的偏好'))[0].heading, '记忆');
  assert.equal((await search('换手机怎么带走聊天记录？'))[0].path, 'guide/cloud-backup.md');
  assert.equal((await search('qzxvbnmjkl')).length, 0);
  for (const query of ['', '   ', 1, 'a'.repeat(161)]) {
    await assert.rejects(search(query), error => error.code === 'INVALID_ARGUMENTS');
  }
  console.log('PASS local guide search returns ranked, bounded source passages in ordinary chat without Skills or web access');
  const savedReply = (await guideChat.repo.load()).threads.flatMap(thread => thread.messages)
    .find(message => message.role === 'assistant' && message.content.includes('tinybot://go/'));
  assert.ok(savedReply && from('model/Markdown').markdownSpans(savedReply.content)
    .some(span => span.kind === 'link' && span.url === 'tinybot://go/import-deepseek'));
  const { GUIDE_SECTIONS, guideLinkId } = from('model/UserGuideLinks');
  const { markdownSpans } = from('model/Markdown');
  const { GUIDE_SETTINGS } = from('model/SettingsSearch');
  for (const [location, ids] of Object.entries(GUIDE_SECTIONS)) {
    const [page, heading] = location.split('#');
    const content = fs.readFileSync(path.join(__dirname, '../docs', page), 'utf8');
    if (heading) assert.ok(content.split(/\r?\n/).some(line => line.replace(/^#{1,6} /, '') === heading), location);
    for (const id of ids.split(' ').filter(Boolean)) assert.equal(guideLinkId('tinybot://go/' + id), id, location);
  }
  for (const item of GUIDE_SETTINGS) assert.equal(guideLinkId('tinybot://go/' + item.id), item.id);
  for (const [question, id] of [
    ['导入 DeepSeek 会话', 'import-deepseek'], ['只读模式', 'read-only'], ['让助手查看邮箱', 'open-mail-settings'],
    ['把 WebDAV 文件夹放进项目', 'webdav-backup-settings'], ['做第一张卡片', 'boards'], ['工作区在哪里', 'workspace']
  ]) {
    const hits = await search(question), url = 'tinybot://go/' + id;
    assert.ok(hits.some(hit => hit.links.some(link => link.url === url)), question);
    const reply = '[打开入口](' + url + ')';
    for (const text of [reply, '费用 $x=1$，' + reply]) {
      assert.equal(markdownSpans(text).find(span => span.kind === 'link').url, url);
    }
    assert.ok(!markdownSpans('`' + reply + '`').some(span => span.kind === 'link'));
  }
  for (const url of ['tinybot://go/open-developer', 'tinybot://go/open-rating', 'tinybot://go/provider?id=1',
    'tinybot://go/constructor', 'tinybot://go/not-a-page', 'https://go/read-only', 'tinybot://go/read-only/extra']) {
    assert.equal(guideLinkId(url), '');
  }
  console.log('PASS guide destinations match real manual sections, resolve stable IDs and survive chat Markdown and inline math');
  const guideIndex = JSON.parse(await invoke(builtinTools, 'read_skill', { name: 'modern-web-guidance', path: 'references/index.md' }));
  assert.match(guideIndex.content, /ui-behaviors\/animate-to-from-top-layer/);
  builtins.session.setDraft('/skill:modern-web-guidance 改进对话框动画'); await builtins.session.send();
  assert.ok(builtins.requests.some(request => request.messages.some(message => message.role === 'user' &&
    message.content.includes('<skill name="modern-web-guidance">') && message.content.includes('改进对话框动画'))));
  assert.equal(await builtins.session.changeSkill('modern-web-guidance'), true);
  assert.equal(await builtins.session.changeSkill('sketch-to-prototype', true), true);
  assert.equal(await builtins.session.saveSkill('image-generation', document('my-image', 'My edited instructions'), []), true);
  const restoredBuiltins = await fixture(await builtins.repo.load());
  const restored = restoredBuiltins.session.snapshot().extensions.skills;
  assert.equal(restored.find(item => item.name === 'modern-web-guidance').enabled, false);
  assert.ok(!restored.some(item => ['sketch-to-prototype', 'image-generation'].includes(item.name)));
  assert.equal(restored.find(item => item.name === 'my-image').document, document('my-image', 'My edited instructions'));
  await assert.rejects(() => invoke(new SkillTools(restored), 'read_skill', { name: 'modern-web-guidance' }));
  console.log('PASS bundled Skills install durably, enter the catalog/read path and explicit turns, and respect edit/rename/disable/delete after restart');

  const retiredNotes = parseSkill(fs.readFileSync(path.join(__dirname, 'fixtures/retired-notes-to-actions.md'), 'utf8')
    .replace(/\r\n/g, '\n'));
  const upgrade = seed();
  upgrade.extensions = { webEnabled: true, skills: [retiredNotes], seededBuiltinSkills: [retiredNotes.name, ...bundledNames] };
  const removed = await fixture(upgrade);
  assert.equal((await removed.repo.load()).extensions.skills.length, 0, 'Removal is persisted even on an already-seeded install');
  const fresh = await builtins.repo.load();
  mergeBackupSkills(fresh, upgrade);
  assert.ok(!fresh.extensions.skills.some(item => item.name === retiredNotes.name), 'Backup and device merges skip retired defaults');
  for (const personal of [
    parseSkill(retiredNotes.document.replace('随口说', '口述过')),
    { ...retiredNotes, files: [{ path: 'personal.md', content: 'My reference' }] },
    { ...retiredNotes, source: { url: 'https://example.com/SKILL.md', installedAt: 1, modified: false } }
  ]) {
    const personalData = seed();
    personalData.extensions = { ...upgrade.extensions, skills: [personal] };
    const preserved = await fixture(personalData);
    assert.deepEqual(Array.from((await preserved.repo.load()).extensions.skills, item => JSON.stringify(item)), [JSON.stringify(personal)]);
    const target = await builtins.repo.load();
    mergeBackupSkills(target, personalData);
    assert.equal(target.extensions.skills.find(item => item.name === personal.name), personal);
  }
  console.log('PASS startup and backup merge remove an obsolete shipped copy and retain personalized copies');

  // Reconstruct the 1.3.10 guides before Linux data sources and the consolidated queries.
  const legacyGuide = text => text
    .replace('local JSON, saved Linux tools, public/API queries','local JSON, public/API queries')
    .replace(/^\| Linux tool \| .*\n/m, '')
    .replace('query_life_board\x60 (no arguments lists boards, workspaceId + boardId reads one)', 'list_life_boards\x60, \x60get_life_board\x60')
    .replace('query_life_panel\x60 if needed, then repeat with workspaceId and panelId','list_life_panels\x60 if needed, then read \x60get_life_panel\x60')
    .replaceAll('query_life_board','get_life_board').replaceAll('query_life_panel','get_life_panel');
  const oldWallet = fs.readFileSync(path.join(__dirname, 'fixtures/balance-1.4.0.html'), 'utf8').replace(/\r\n/g, '\n');
  for (const [name, migrate] of [['widget', legacyGuide], ['widget', text => text], ['canvas', legacyGuide]]) {
    const entry = BUILTIN_SKILL_DOCUMENTS.find(item => item.name === name);
    const old = {...parseSkill(migrate(entry.document)),enabled:false,
      files:entry.files.map(file=>({path:file.path,content:file.path==='assets/balance.html'?oldWallet:migrate(file.content)}))};
    const saved = {webEnabled:true,skills:[old],seededBuiltinSkills:bundledNames};
    const custom = JSON.parse(JSON.stringify(saved));
    custom.skills[0].files[0].content += ' Personal changes';
    assert.equal(seedBuiltinSkills(custom),false);
    assert.equal(custom.skills[0].document,old.document);
    // A replacement bundle may change its discovery metadata as well as its body.
    const original = entry.document;
    try {
      entry.document = original.replace(/^description:.+$/m, 'description: Updated tool guide');
      assert.equal(seedBuiltinSkills(saved),true,name);
      assert.equal(saved.skills[0].enabled,false);
      assert.equal(saved.skills[0].description,'Updated tool guide');
      assert.equal(saved.skills[0].document,entry.document);
      assert.equal(JSON.stringify(saved.skills[0].files),JSON.stringify(entry.files));
      assert.equal(seedBuiltinSkills(saved),false);
    } finally { entry.document = original; }
  }
  const widgetNames = ['widget', 'widget-design', 'canvas'];
  const oldEntries = BUILTIN_SKILL_DOCUMENTS.filter(entry => !widgetNames.includes(entry.name) && entry.name !== 'modern-web-guidance');
  const upgradeData = seed();
  upgradeData.extensions = { webEnabled: true, skills: oldEntries.map(entry => ({ ...parseSkill(entry.document), files: entry.files })),
    seededBuiltinSkills: oldEntries.map(entry => entry.name) };
  upgradeData.extensions.skills[0].enabled = false;
  const upgraded = await fixture(upgradeData), installed = upgraded.session.snapshot().extensions.skills;
  assert.equal(installed.length, BUILTIN_SKILL_DOCUMENTS.length);
  assert.equal(installed[0].enabled, false, 'Installing new Skills preserves existing preferences');
  assert.equal(installed.find(item => item.name === 'modern-web-guidance').enabled, true);
  const widgetTools = new SkillTools(installed), discovery = skillCatalog(installed);
  assert.match(discovery, /run_linux.*scripts\/.*用户确认/);
  assert.doesNotMatch(discovery, /不能执行 Skill 附带脚本/);
  for (const name of widgetNames) {
    const skill = installed.find(item => item.name === name);
    assert.equal(skill.enabled, true);assert.equal(skill.manualOnly, false);
    assert.ok(discovery.includes(name));
    const main = JSON.parse(await invoke(widgetTools, 'read_skill', { name }));
    assert.equal(main.content, skill.document);assert.equal(main.kind, 'skill_instructions');
    for (const file of skill.files) {
      let content = '', offset;
      do {
        const page = JSON.parse(await invoke(widgetTools, 'read_skill', { name, path: file.path, offset }));
        assert.equal(page.kind, 'reference_data');
        content += page.content;
        offset = page.nextOffset;
        if (offset !== undefined) assert.ok(page.content.length && offset === content.length);
      } while (offset !== undefined);
      assert.equal(content, file.content);
    }
    for (const file of [{path:'SKILL.md',content:skill.document},...skill.files].filter(file=>file.path.endsWith('.md'))) {
      for (const match of file.content.matchAll(/\]\(([^)#]+)(?:#[^)]*)?\)/g)) {
        if (/^https?:/.test(match[1])) continue;
        const target = path.posix.normalize(path.posix.join(path.posix.dirname(file.path),match[1]));
        const linked = JSON.parse(await invoke(widgetTools,'read_skill',{name,path:target}));
        assert.ok(linked.content.length,'Linked references must be readable: '+name+'/'+target);
      }
    }
  }
  const { panelSkillCatalog } = from('model/PanelSkillCatalog');
  for (const section of ['all','html','native','sources','design']) {
    const index = JSON.parse(panelSkillCatalog(section));
    for (const resource of index.resources) {
      const read = JSON.parse(await invoke(widgetTools,'read_skill',resource));
      assert.ok(read.content.length,'Old catalog routes resolve through read_skill');
    }
  }
  assert.ok(!discovery.includes('tinybot.storage.save'),'Skill discovery exposes metadata without loading reference bodies');
  const counter=JSON.parse(await invoke(widgetTools,'read_skill',{name:'widget',path:'assets/counter.panel.json'}));
  const counterHtml=JSON.parse(await invoke(widgetTools,'read_skill',{name:'widget',path:'assets/counter.html'}));
  from('model/LifePanel').parsePanelSpec(JSON.stringify({...JSON.parse(counter.content),
    view:from('model/WebUi').webUiPage('counter.html',counterHtml.content)}));
  const wallet = installed.find(item => item.name === 'widget').files.find(file => file.path === 'assets/balance.html');
  assert.equal(wallet.content,from('model/BalancePanelTemplate').BALANCE_PANEL_HTML,'Runtime wallet and Skill reference share one source');
  console.log('PASS upgrade installs authoring Skills, preserves preferences and progressively reads all linked references, templates and catalog routes');

  const collision = parseSkill(document('modern-web-guidance', 'User instructions')); collision.enabled = false;
  const legacy = { webEnabled: false, browserPolicy: 'disabled', skills: [collision] };
  assert.equal(seedBuiltinSkills(legacy), true); validateExtensions(legacy);
  assert.equal(legacy.skills.find(item => item.name === 'modern-web-guidance'), collision);
  assert.equal(collision.enabled, false); assert.equal(builtinSkillInfo(collision), undefined);
  assert.equal(legacy.webEnabled, false); assert.equal(legacy.browserPolicy, 'disabled');
  assert.equal(seedBuiltinSkills(legacy), false);
  const manyData = seed();
  manyData.extensions = { webEnabled: true, skills: Array.from({ length: 20 }, (_, i) => parseSkill(document('user-' + i))) };
  const many = await fixture(manyData);
  assert.equal(many.session.snapshot().extensions.skills.length, 20 + bundledNames.length);
  assert.equal(await many.session.saveSkill('', document('extra-skill'), []), true);
  const reloadedMany = await fixture(await many.repo.load());
  assert.equal(reloadedMany.session.snapshot().extensions.skills.length, 21 + bundledNames.length);
  const extra = JSON.parse(await invoke(new SkillTools(reloadedMany.session.snapshot().extensions.skills), 'read_skill', { name: 'extra-skill' }));
  assert.equal(extra.content, document('extra-skill'));
  const crowded = { webEnabled: true, skills: Array.from({ length: 16 }, (_, i) => {
    const item = parseSkill(document('large-' + i)); item.files = [{ path: 'reference.txt', content: 'x'.repeat(32000 - item.document.length) }]; return item;
  }) };
  validateExtensions(crowded); assert.equal(seedBuiltinSkills(crowded), true);
  const uncapped = saveSkillCandidate(crowded, '', document('over-budget'), []);
  assert.equal(uncapped.skills.length, 17 + bundledNames.length);
  const unavailable = await fixture(seed(), async () => { throw Error('builtin disk full'); });
  assert.equal(unavailable.session.state.ready, false); assert.match(unavailable.session.state.error, /builtin disk full/);
  assert.equal((await unavailable.repo.load()).extensions, undefined);
  const retried = await fixture(await unavailable.repo.load());
  assert.equal(retried.session.snapshot().extensions.skills.length, bundledNames.length);
  assert.throws(() => validateExtensions({ webEnabled: true, skills: [], seededBuiltinSkills: ['../escape'] }));
  console.log('PASS Skills exceed the legacy shared quota through startup/save/reload/read, preserve user settings and retry failed startup persistence');

  for (const bad of [null, [], {}, { action:'save', name:'x', url:'https://x', auth:'bearer', token:'SECRET' }, { action:'remove' }, {action:'test',id:'x',url:'https://x'}]) assert.throws(() => parseMcpRequest(JSON.stringify(bad)));
  for (const bad of [{action:'create',name:'overwrite',document:document()}, {action:'update',name:'x'}, {action:'install',document:document()}]) assert.throws(() => parseSkillRequest(JSON.stringify(bad)));
  const f = await fixture();
  const create = call('skill_manage', {action:'create',document:document(),files:[{path:'references/guide.md',content:'REFERENCE'}]});
  await f.send([create, call('read_skill',{name:'test-skill'}), call('read_skill',{name:'test-skill',path:'references/guide.md'}),
    call('skill_manage',{action:'update',name:'test-skill',document:document('test-skill','Updated body'),files:[]}), call('read_skill',{name:'test-skill'})]);
  assert.ok(receipts(f).some(r => r.includes('REFERENCE'))); assert.ok(receipts(f).some(r => r.includes('Updated body')));
  assert.equal(f.session.snapshot().extensions.skills.find(item => item.name === 'test-skill').files.length,0);
  assert.equal((await f.repo.load()).threads[0].messages.at(-1).content,'done');
  const schemas = new Map();
  for (const request of f.requests) for (const tool of request.tools.filter(t => ['skill_manage','mcp_manage','read_skill','list_skills','mcp_call','mcp_discover'].includes(t.function.name))) {
    const schema = JSON.stringify(tool.function.parameters);
    if (schemas.has(tool.function.name)) assert.equal(schema, schemas.get(tool.function.name));
    else schemas.set(tool.function.name, schema);
  }
  assert.ok(schemas.has('skill_manage') && schemas.has('read_skill'), 'Invoked tools become visible with stable parameter schemas');
  const reboot = await fixture(await f.repo.load()); await reboot.send([call('read_skill',{name:'test-skill'})]); assert.ok(receipts(reboot).some(r => r.includes('Updated body')));
  await f.send([call('skill_manage',{action:'disable',name:'test-skill'}), call('read_skill',{name:'test-skill'}), call('skill_manage',{action:'remove',name:'test-skill'})]);
  assert.equal(f.session.snapshot().extensions.skills.length,bundledNames.length);
  console.log('PASS create/update/reference reads in the same turn, fixed schemas, disable/remove and restart persistence');

  const failed = await fixture(); failed.repo.beforeSave = async d => { if (d.extensions?.skills.some(item => item.name === 'test-skill')) { failed.session.setDraft('concurrent typing'); throw Error('disk full'); } };
  await failed.send([create]); assert.equal(failed.session.snapshot().extensions.skills.length,bundledNames.length); assert.equal(failed.session.snapshot().threads[0].draft,'concurrent typing');
  assert.ok(failed.errors.some(e => e.includes('disk full')));
  const ro = seed(); ro.productivity.options.readOnly = true; const readonly = await fixture(ro); await readonly.send([]);
  assert.ok(!readonly.requests[0].tools.some(t => ['skill_manage','mcp_manage'].includes(t.function.name)));
  const manual = parseSkill(document().replace('description:', 'disable-model-invocation: true\ndescription:'));
  await assert.rejects(() => invoke(new SkillTools([], '', () => [manual]),'read_skill',{name:manual.name}));
  const ui = await fixture(); assert.equal(await ui.session.saveSkill('',document(),[]),true); await ui.send([call('read_skill',{name:'test-skill'})]);
  assert.ok(receipts(ui).some(r => r.includes('Follow the reference')));
  console.log('PASS atomic save failure, concurrent drafts, UI/chat shared storage, read-only and manual-only restrictions');

  const marketId = { slug: 'market-test', version: '1.0.0', owner: 'author' };
  const published = { ...parseSkill(document('report')), source: { hub: marketId, title: 'Report',
    url: 'https://skillhub.cn/skills/market-test', installedAt: 1, modified: false } };
  const marketLookup = call('skill_manage', { action: 'search', keyword: 'report' });
  const marketInstall = call('skill_manage', { action: 'install_hub', ...marketId });
  const restricted = seed();
  restricted.threads[0].agentMode = 'custom';
  restricted.threads[0].disabledTools = ['search_web'];
  let blockedCalls = 0;
  const disabled = await fixture(restricted);
  disabled.resources.skillHub = { search: async () => { blockedCalls++; }, detail: async () => { blockedCalls++; } };
  await disabled.send([marketLookup, marketInstall]);
  const actions = disabled.requests[0].tools.find(tool => tool.function.name === 'skill_manage').function.parameters.properties.action.enum;
  assert.ok(actions.includes('create') && !actions.includes('search') && !actions.includes('install_hub'));
  assert.equal(blockedCalls, 0);
  for (const mode of ['ask', 'full']) {
    const data = seed(); data.threads[0].toolApprovalMode = mode;
    let prompts = 0, downloads = 0, searches = 0, deny = true;
    const market = await fixture(data, undefined, { request: async (title, details) => {
      prompts++;
      assert.match(title, /SkillHub/); assert.match(details, /@author/); assert.match(details, /v1.0.0/);
      assert.ok(details.includes('/skill:report') && details.includes(published.document));
      if (deny) throw new (from('model/ToolFailure').ToolFailure)('USER_DENIED', 'declined', 'respect_user_decision');
    } });
    market.resources.skillHub = {
      search: async () => { searches++; return { entries: [{ ...marketId, summary: 'x'.repeat(800) }], total: 1 }; },
      detail: async () => marketId,
      preview: async () => ({ entry: marketId, files: [{ path: 'SKILL.md' }], name: published.name, document: published.document }),
      download: async () => { downloads++; return published; }
    };
    await market.send([marketLookup, marketInstall]);
    assert.equal(searches, 1);
    assert.ok(receipts(market).some(text => text.includes('untrusted_external_data') && !text.includes('x'.repeat(301))));
    assert.equal(prompts, 1); assert.equal(downloads, 0);
    assert.ok(!market.session.snapshot().extensions.skills.some(item => item.source?.hub));
    deny = false;
    await market.send([marketInstall, call('read_skill', { name: 'report' })]);
    assert.equal(prompts, 2); assert.equal(downloads, 1);
    assert.ok(receipts(market).some(text => text.includes('Follow the reference')));
    const restored = (await market.repo.load()).extensions.skills.find(item => item.name === 'report');
    assert.equal(restored.source.hub.version, '1.0.0');
    await market.session.changeSkill('report');
    const previous = market.session.snapshot().extensions.skills.find(item => item.name === 'report');
    const upgrade = structuredClone(published); upgrade.source.hub.version = '1.1.0';
    assert.equal(await market.session.installHubSkill(upgrade, previous), true);
    const updated = (await market.repo.load()).extensions.skills.find(item => item.name === 'report');
    assert.equal(updated.enabled, false); assert.equal(updated.source.hub.version, '1.1.0');
    await market.session.setSettingsToggle('webEnabled', false);
    await market.send([marketLookup, marketInstall]);
    assert.equal(searches, 1); assert.equal(prompts, 2); assert.equal(downloads, 1);
  }
  const manualMarket = await fixture();
  await manualMarket.session.setSettingsToggle('webEnabled', false);
  assert.equal(await manualMarket.session.installHubSkill(published), true);
  assert.equal(manualMarket.session.snapshot().extensions.webEnabled, false);
  assert.ok(manualMarket.session.snapshot().extensions.skills.some(skill => skill.name === published.name));
  const diskFailure = await fixture();
  diskFailure.repo.beforeSave = async () => { throw Error('disk full'); };
  assert.equal(await diskFailure.session.installHubSkill(published), false);
  assert.ok(!diskFailure.session.snapshot().extensions.skills.some(item => item.source?.hub));
  console.log('PASS SkillHub session consent in both modes, web permission, live read, persisted updates and disk rollback');

  const racing = await fixture(); let open, entered;
  const gate = new Promise(resolve => { open = resolve; }), started = new Promise(resolve => { entered = resolve; });
  let held = false;
  racing.repo.beforeSave = async d => { if (!held && d.extensions?.skills.some(item => item.name === 'test-skill')) { held = true; entered(); await gate; } };
  const running = racing.send([create]); await started;
  racing.session.setDraft('typing during resource save'); const flush = racing.session.flushDraft();
  await Promise.resolve(); open(); await Promise.all([running,flush]);
  assert.equal((await racing.repo.load()).extensions.skills.length,bundledNames.length + 1);
  assert.equal((await racing.repo.load()).threads[0].draft,'typing during resource save');
  console.log('PASS concurrent draft persistence cannot overwrite a committed resource snapshot');

  const team = await fixture();
  let parent = 0;
  team.provider.respond = async request => {
    if (request.usageOrigin?.threadId !== 'chat') {
      if (!request.messages.some(m => m.role === 'tool')) return reply('',[create]);
      assert.ok(request.messages.some(m => m.role === 'tool' && m.content.includes('Resource changes are unavailable')));
      return reply('verified evidence');
    }
    if (++parent === 1) return reply('',[call('subagent',{name:'researcher',prompt:'Return evidence'})]);
    if (!request.messages.some(m => m.content.includes('verified evidence'))) return reply('',[call('wait_agent', { timeout_ms: 10000 })]);
    return reply('integrated final');
  };
  team.session.setDraft('research'); await team.session.send(); await team.session.waitForIdle();
  assert.ok(team.session.snapshot().threads.find(t => t.id === 'chat').messages.at(-1).content.includes('integrated final'));
  console.log('PASS subagent result delivery through resource wrappers; worker cannot change app resources');

  const m = await fixture(); let serverId;
  m.provider.respond = async r => {
    const count = m.requests.length;
    if (count === 1) return reply('',[call('mcp_manage',{action:'save',name:'Echo',url:'https://echo.example/mcp',auth:'bearer'})]);
    serverId = m.session.snapshot().productivity.servers[0]?.id;
    if (count === 2) return reply('',[call('mcp_discover',{server:serverId})]);
    if (count === 3) return reply('',[call('mcp_call',{server:serverId,tool:'echo',arguments:{text:'hello'}})]);
    return reply();
  };
  m.session.setDraft('Configure echo'); await m.session.send(); assert.equal(calls.at(-1).args.text,'hello');
  assert.ok(!JSON.stringify(m.requests).includes('PRIVATE-TOKEN')); assert.ok(!m.repo.saved.includes('PRIVATE-TOKEN'));
  assert.ok(!m.requests[0].tools.some(t=>t.function.name==='mcp_call'));
  assert.ok(m.requests[1].tools.some(t=>t.function.name==='mcp_call'));
  assert.ok(m.requests[1].tools.some(t=>t.function.description.includes(serverId)));
  const old = structuredClone(m.session.snapshot().productivity.servers[0]);
  m.resources.testMcp = async () => { throw Error('probe failed'); };
  await m.send([call('mcp_manage',{action:'save',id:serverId,name:'Changed',url:'https://other.example/mcp',auth:'bearer'})]);
  assert.equal(m.session.snapshot().productivity.servers[0].url,old.url); assert.equal(m.secrets.size,1); assert.ok(m.errors.some(e => e.includes('probe failed')));
  m.resources.testMcp = async () => 1;
  await m.send([call('mcp_discover',{server:serverId}),call('mcp_manage',{action:'save',id:serverId,name:'Changed',url:'https://other.example/mcp',auth:'none'}),
    call('mcp_call',{server:serverId,tool:'echo',arguments:{}}),call('mcp_discover',{server:serverId,query:'echo'}),call('mcp_call',{server:serverId,tool:'echo',arguments:{text:'new'}})]);
  assert.equal(calls.at(-1).server.url,'https://other.example/mcp'); assert.equal(m.secrets.size,0);
  assert.ok(receipts(m).some(r => r.includes('mcp_discover') && !r.includes('next')));
  assert.equal(await m.session.setThreadMcp(serverId, false), true);
  assert.ok(m.session.active.disabledMcpIds.includes(serverId));
  await m.send([call('mcp_manage',{action:'disable',id:serverId}),call('mcp_discover',{server:serverId}),call('mcp_manage',{action:'enable',id:serverId}),call('mcp_discover',{server:serverId}),call('mcp_manage',{action:'remove',id:serverId})]);
  assert.ok(!m.requests.at(-1).tools.some(t=>t.function.name==='mcp_call'));
  assert.equal(m.session.snapshot().productivity.servers.length,0);
  assert.ok(!m.session.active.disabledMcpIds.includes(serverId));
  assert.ok(!JSON.parse(m.repo.saved).threads.find(t => t.id === m.session.active.id).disabledMcpIds.includes(serverId));
  console.log('PASS MCP save/probe/discover/call in one turn, failure rollback, stale schema invalidation and credential cleanup');

  const batch = await fixture();
  const closed = [];
  batch.resources.closeMcp = id => closed.push(id);
  const { parseMcpJson, mcpJson, MCP_MASK } = from('model/McpConfig');
  const drafts = parseMcpJson(JSON.stringify({ mcpServers: {
    Remote: { url: 'https://example.com/mcp', headers: { Authorization: 'Bearer TEST-SECRET', 'X-Api': 'API-SECRET' } },
    Local: { type: 'stdio', command: 'python3', args: ['-m', 'LOCAL-PACKAGE'], env: { TEST_KEY: 'ENV-SECRET' } }
  } }));
  const apply = edits => batch.session.changeMcp({ action: 'save', edits }, new Cancellation());
  const saves = drafts.map(draft => ({ draft }));
  batch.resources.testMcp = async () => { throw Error('Never contact an imported server'); };
  batch.repo.beforeSave = async () => { throw Error('injected batch write failure'); };
  await assert.rejects(apply(saves), /batch write failure/);
  assert.equal(batch.secrets.size, 0);
  assert.equal(batch.session.snapshot().productivity.servers.length, 0);
  const partial = [saves[0], { draft: { ...drafts[1], command: '' } }];
  await assert.rejects(apply(partial));
  assert.equal(batch.secrets.size, 0);
  let writes = 0;
  batch.repo.beforeSave = async () => { writes++; };
  await apply(saves);
  assert.equal(writes, 1);
  const [remote, local] = batch.session.snapshot().productivity.servers;
  assert.equal(remote.authType, 'headers'); assert.equal(local.transport, 'stdio');
  assert.equal(batch.secrets.size, 2);
  assert.doesNotMatch(batch.repo.saved, /LOCAL-PACKAGE|TEST-SECRET|API-SECRET|ENV-SECRET/);
  const remoteDraft = await batch.session.mcpDraft(remote.id);
  const localDraft = await batch.session.mcpDraft(local.id);
  assert.equal(remoteDraft.token, MCP_MASK);
  assert.equal(remoteDraft.headers[0].value, MCP_MASK);
  assert.equal(localDraft.env[0].value, MCP_MASK);
  assert.doesNotMatch(mcpJson([remoteDraft, localDraft], true), /SECRET|LOCAL-PACKAGE/);
  await apply([{ id: remote.id, draft: { ...remoteDraft, name: 'Renamed' } }, { id: local.id, draft: localDraft }]);
  assert.equal(batch.secrets.size, 2);
  assert.equal(batch.session.snapshot().productivity.servers[0].credentialAlias, remote.credentialAlias);
  await assert.rejects(apply([{ id: remote.id, draft: { ...remoteDraft, url: 'https://different.example/mcp' } }]));
  await assert.rejects(apply([{ id: local.id, draft: { ...localDraft, command: 'changed' } }]));
  await assert.rejects(apply([{ id: local.id, draft: { ...localDraft, args: ['-c', 'another'] } }]));
  await assert.rejects(apply([{ id: local.id, draft: { ...localDraft, cwd: '/different' } }]));
  assert.equal(writes, 2);
  const exchanged = { ...remoteDraft, token: 'REPLACEMENT' };
  await apply([{ id: remote.id, draft: exchanged }]);
  assert.equal(batch.secrets.has(remote.credentialAlias), false);
  const replacedHeaders = JSON.parse(batch.secrets.get(batch.session.snapshot().productivity.servers[0].credentialAlias));
  assert.deepEqual(replacedHeaders, { 'X-Api': 'API-SECRET', Authorization: 'Bearer REPLACEMENT' });
  await batch.send([call('mcp_manage', { action: 'list' }), call('mcp_manage', { action: 'test', id: local.id })]);
  const serverList = JSON.parse(receipts(batch)[0]);
  assert.equal(serverList[0].transport, 'http');
  assert.equal(serverList[1].transport, 'stdio');
  assert.equal(serverList[1].auth, 'none');
  assert.equal(serverList[1].url, '');
  assert.doesNotMatch(JSON.stringify(receipts(batch)), /LOCAL-PACKAGE|TEST-SECRET|API-SECRET|ENV-SECRET|Never contact/);
  assert.deepEqual(closed, []);
  await batch.session.changeMcp({action: 'disable', id: local.id}, new Cancellation());
  assert.deepEqual(closed, [local.id]);
  await batch.session.changeMcp({action: 'enable', id: local.id}, new Cancellation());
  batch.repo.beforeSave = async () => { throw Error('reject replacement'); };
  await assert.rejects(apply([{id: local.id, draft: {...drafts[1], command: 'changed'}}]), /reject replacement/);
  assert.deepEqual(closed, [local.id]);
  batch.repo.beforeSave = async () => { writes++; };
  await apply([{id: local.id, draft: {...drafts[1], command: 'changed'}}]);
  assert.deepEqual(closed, [local.id, local.id]);
  await apply([{ id: local.id, draft: { ...drafts[0], auth: 'none', headers: [], token: '' } }]);
  assert.deepEqual(closed, [local.id, local.id, local.id]);
  const converted = batch.session.snapshot().productivity.servers.find(item => item.id === local.id);
  assert.equal(converted.transport, undefined); assert.equal(converted.credentialAlias, '');
  assert.equal(batch.secrets.has(local.credentialAlias), false);
  console.log('PASS MCP batch commit, partial rollback, masked editing, scope binding and transport changes');

  const editor = await fixture();
  const edit = request => editor.session.changeMcp(request, new Cancellation());
  const created = await edit({ action: 'save', name: 'Editor', url: 'https://editor.example/mcp', auth: 'bearer', token: 'EDITOR-SECRET', verify: false });
  const oldAlias = editor.session.snapshot().productivity.servers[0].credentialAlias;
  assert.equal(editor.secrets.get(oldAlias), 'EDITOR-SECRET');
  assert.ok(!editor.repo.saved.includes('EDITOR-SECRET'));
  editor.keys.remove = async alias => { if (alias === oldAlias) throw Error('injected cleanup failure'); editor.secrets.delete(alias); };
  const replaced = await edit({ action: 'save', id: created.id, name: 'Editor', url: 'https://editor.example/mcp', auth: 'bearer', token: 'NEW-SECRET', verify: false });
  assert.match(replaced.warning, /Configuration saved.*cleanup failure/);
  assert.ok(editor.errors.some(message => message.includes('cleanup failure')));
  const committedAlias = editor.session.snapshot().productivity.servers[0].credentialAlias;
  assert.equal(editor.secrets.get(committedAlias), 'NEW-SECRET');
  assert.equal((await editor.repo.load()).productivity.servers[0].credentialAlias, committedAlias);
  const aliases = [...editor.secrets.keys()].sort();
  editor.repo.beforeSave = async () => { throw Error('injected editor disk failure'); };
  await assert.rejects(edit({ action: 'save', id: created.id, name: 'Editor', url: 'https://editor.example/mcp', auth: 'bearer', token: 'ROLLBACK-SECRET', verify: false }), /disk failure/);
  assert.deepEqual([...editor.secrets.keys()].sort(), aliases);
  assert.equal(editor.session.snapshot().productivity.servers[0].credentialAlias, committedAlias);
  editor.repo.beforeSave = async () => {};
  await assert.rejects(edit({ action: 'save', id: created.id, name: 'Editor', url: 'https://different.example/mcp', auth: 'keep', verify: false }), /same URL/);
  const cancelledEditor = new Cancellation(); cancelledEditor.cancel();
  await assert.rejects(editor.session.changeMcp({ action: 'remove', id: created.id }, cancelledEditor));
  assert.equal(editor.session.snapshot().productivity.servers.length, 1);
  editor.keys.remove = async alias => editor.secrets.delete(alias);
  await edit({ action: 'remove', id: created.id });
  assert.equal(editor.session.snapshot().productivity.servers.length, 0);
  assert.ok(!editor.secrets.has(committedAlias));
  console.log('PASS editor and chat share credential commit/rollback, cleanup warnings, scope checks and cancellation');

  const fetched = [], docs = new Map();
  const transport = { resolve: (ref,base) => new URL(ref,base).href, get: async (url,cancel) => { cancel.check(); fetched.push(url); const body = docs.get(url); if (body === undefined) throw Error('404 '+url); return {url,contentType:'text/plain',body}; } };
  const installer = new SkillInstaller(transport), source = 'https://raw.example/a/SKILL.md';
  docs.set(source,document('downloaded','Exact\r\nsource')); docs.set('https://raw.example/a/references/a.md','exact reference');
  const downloaded = await installer.install(source,['references/a.md'],new Cancellation());
  assert.equal(downloaded.document,docs.get(source)); assert.equal(downloaded.files[0].content,'exact reference'); assert.equal(downloaded.source.modified,false);
  const settings = {webEnabled:true,skills:[downloaded]}; assert.equal(saveSkillCandidate(settings,'downloaded',downloaded.document,downloaded.files).skills[0].source.modified,true);
  for (const paths of [['../secret'],['%2e%2e/secret'],['SKILL.md'],['a','a']]) await assert.rejects(() => installer.install(source,paths,new Cancellation()));
  await assert.rejects(() => installer.install(source,['missing.md'],new Cancellation()));
  const gh = 'https://github.com/org/repo/tree/main/skill';
  docs.set('https://api.github.com/repos/org/repo/contents/skill?ref=main',JSON.stringify([{type:'file',path:'skill/SKILL.md',download_url:source},{type:'dir',path:'skill/references'}]));
  docs.set('https://api.github.com/repos/org/repo/contents/skill/references?ref=main',JSON.stringify([{type:'file',path:'skill/references/a.md',download_url:'https://raw.example/a/references/a.md'}]));
  assert.equal((await installer.install(gh,[],new Cancellation())).files[0].path,'references/a.md');
  docs.set('https://raw.example/a/references/a.md','binary\0data'); await assert.rejects(() => installer.install(gh,[],new Cancellation()));
  console.log('PASS exact-source HTTPS/GitHub installs, provenance, references and bounded path/binary/missing-file failures');

  const approval = new ToolApproval(), server = {id:'native',name:'Native',url:'https://echo.example/mcp',enabled:true,credentialAlias:''};
  const prepared = prepareNativeMcp(server,{action:'save',auth:'bearer'},approval,undefined,new Cancellation());
  assert.equal(approval.form.fields[0].type,'password'); approval.submit(['super-secret']); const result = await prepared;
  assert.equal(nativeSecrets.get(result.credentialAlias),'super-secret'); assert.ok(!JSON.stringify(result).includes('super-secret')); assert.equal(approval.form,undefined);
  const cancel = new Cancellation(), pending = prepareNativeMcp(server,{action:'save',auth:'bearer'},approval,undefined,cancel);
  cancel.cancel(); await assert.rejects(() => pending); assert.equal(approval.form,undefined);
  const dismissed = prepareNativeMcp(server,{action:'save',auth:'bearer'},approval,undefined,new Cancellation()); approval.cancelForm(); await assert.rejects(() => dismissed);
  assert.equal(nativeSecrets.size,1);
  console.log('PASS native password isolation, user cancellation and cleanup');
}
main().catch(error => { console.error(error); process.exitCode = 1; });
