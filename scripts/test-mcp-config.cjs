const assert = require('node:assert/strict');
const { createEtsLoader } = require('./arkts-test.cjs');
const load = createEtsLoader({ decorators: true });
const { checkMcpDraft, parseMcpJson, mcpHeaders, mcpJson, MCP_MASK, mcpLaunch } = load('model/McpConfig');
const { McpEditorViewModel } = load('viewmodel/McpEditorViewModel');
const { validateProductivity, supportedMcpAuth } = load('model/Productivity');
const plain = value => JSON.parse(JSON.stringify(value));
const parse = value => parseMcpJson(JSON.stringify(value));
const local = { command: 'python3', args: ['-m', 'sample module', ''], env: { A: 'A-SECRET', B: 'b\nc' },
  env_vars: ['LANG'], cwd: '/work' };
const remote = { type: 'streamable-http', url: 'https://example.org/mcp?key=QUERY-SECRET',
  headers: { Authorization: 'Bearer AUTH-SECRET', 'X-Client': 'HEADER-SECRET' }, disabled: true };
const source = JSON.stringify({ mcpServers: { Docs: remote, CLI: local } });
const drafts = parseMcpJson('\uFEFF' + source);
assert.equal(drafts.length, 2);
assert.equal(drafts[0].auth, 'bearer');
assert.equal(drafts[0].token, 'AUTH-SECRET');
assert.equal(drafts[0].enabled, false);
assert.deepEqual(plain(mcpHeaders(drafts[0])), remote.headers);
assert.deepEqual(plain(mcpLaunch(drafts[1])), { args: local.args, env: local.env, cwd: '/work', command: 'python3', envPassthrough: ['LANG'] });
assert.deepEqual(plain(parseMcpJson(mcpJson(drafts))), plain(drafts));
assert.deepEqual(plain(parse({ servers: { Docs: remote, CLI: local } })), plain(drafts));
const standalone = parse({ name: 'Single', serverUrl: 'https://example.org/mcp', token: 'abc' })[0];
assert.equal(standalone.name, 'Single');
checkMcpDraft({ ...standalone, url: 'https://[::1]:8443/mcp' });
checkMcpDraft({ ...standalone, url: 'https://docs.test:443?source=app' });
assert.equal(mcpHeaders(standalone).Authorization, 'Bearer abc');
const exportText = mcpJson(drafts, true);
assert.doesNotMatch(exportText, /SECRET|sample module|key=/);
assert.ok(exportText.includes(MCP_MASK));
assert.deepEqual(plain(local.args), ['-m', 'sample module', '']);
assert.equal(drafts[0].token, 'AUTH-SECRET');
console.log('PASS JSON envelopes, direct objects, bearer and custom headers, STDIO and redacted export');

for (const invalid of [null, [], 42, { mcpServers: [] }, { mcpServers: {} }, { mcpServers: { a: null } },
  { mcpServers: {}, servers: {} }, { ...remote, command: 'python3' }, { ...local, url: remote.url },
  { ...local, type: 'sse' }, { ...local, env: [] }, { ...local, env: { A: 2 } }, { ...local, args: [1] },
  { ...local, env_vars: 'LANG' }, { ...local, env_vars: ['TINYBOT_ARGS'] }, { ...local, env_vars: ['A'] },
  { ...local, env_vars: ['LANG', 'LANG'] }, { ...local, env: { '1TEST': 'v' } }, { ...local, command: '' },
  { ...remote, enabled: false }, { ...remote, token: 'duplicate' }, { ...remote, disabled: 'false' },
  { ...remote, url: 'http://insecure.invalid/' }, { ...remote, url: 'https://user@invalid/' },
  { ...remote, url: 'https://test.io:bad/mcp' }, { ...remote, url: 'https://test.io:65536' }, { ...remote, url: 'https://:80' },
  { ...remote, url: 'https://invalid/\x00' }, { ...remote, headers: { 'X-Test': 'a\x12b' } },
  { ...remote, url: 'https://test.io/#fragment' }, { ...remote, headers: { Accept: 'json' } },
  { ...remote, headers: { Authorization: 'Bearer hi\r\nX-new: val' } }, { ...remote, headers: { 'X-Test': 'a', 'x-test': 'b' } },
  { ...remote, headers: { 'Content-type': 'text' } }, { ...remote, headers: { 'MCP-Protocol-Version': 'invalid' } },
  { ...remote, headers: { 'X-Api': null } }, { ...remote, headers: { '': 'h' } },
  { ...remote, headers: JSON.parse('{"__proto__":"bad"}') }, { ...remote, transport: 'http' }, { ...remote, unrecognized: 1 }]) {
  assert.throws(() => {
    const entries = parse(invalid);
    for (const entry of entries) checkMcpDraft({ ...entry, name: 'Sample' });
  }, JSON.stringify(invalid));
}
assert.throws(() => parseMcpJson('{"key":"BAD-JSON-SECRET" nope}'), e => !e.message.includes('BAD-JSON-SECRET'));
assert.throws(() => parseMcpJson('{"command":"python","args":"not-a-list"}'), /args/);
const servers = Array.from({ length: 14 }, (_, i) => ({ id: 'srv' + i, name: 'S' + i, enabled: true, credentialAlias: '', url: 'https://example.org/' + i }));
validateProductivity({ memories: [], templates: [], servers });
assert.throws(() => validateProductivity({ memories: [], templates: [], servers: [{ ...servers[0], transport: 'stdio' }] }));
assert.throws(() => validateProductivity({ memories: [], templates: [], servers: [{ ...servers[0], url: '' }] }));
console.log('PASS malformed config, protected headers, injection, transport and storage validation');

const existing = { ...servers[0], name: 'Docs', credentialAlias: 'saved' };
const editor = new McpEditorViewModel();
editor.start([existing]);
assert.equal(editor.count, 0);
editor.showJson();
editor.input(source);
assert.equal(editor.count, 1);
assert.equal(editor.choices[0].target.id, existing.id);
assert.equal(editor.edits()[0].draft.type, 'stdio');
editor.select(0, true);
assert.equal(editor.edits()[0].id, existing.id);
editor.select(1, false);
editor.format();
editor.showForm();
assert.equal(editor.forms.length, 2);
assert.equal(editor.forms[0].auth, 'bearer');
assert.equal(editor.forms[0].headers[0].key, 'X-Client');
editor.current = 1;
const form = editor.forms[1];
const oldId = form.args[1].id;
const newId = form.add('arg');
form.args.at(-1).value = 'added';
form.remove('arg', oldId);
assert.equal(form.args.at(-1).id, newId);
editor.changed();
assert.equal(editor.count, 1);
assert.equal(editor.edits()[0].draft.type, 'http');
editor.showJson();
assert.deepEqual(JSON.parse(editor.text).mcpServers.CLI.args, ['-m', '', 'added']);
assert.deepEqual(Object.keys(JSON.parse(editor.exportText()).mcpServers), ['Docs']);
const previousText = editor.text;
editor.showForm(); editor.showJson(); editor.input('{"mcpServers":');
assert.ok(editor.issue);
assert.equal(editor.count, 0);
assert.deepEqual(plain(editor.edits()), []);
const original = JSON.parse(previousText).mcpServers;
editor.input(JSON.stringify({ mcpServers: { CLI: original.CLI, Docs: original.Docs } }));
assert.deepEqual(plain(editor.edits().map(row => row.draft.name)), ['Docs']);
editor.input(previousText);
assert.deepEqual(plain(editor.edits().map(row => row.draft.name)), ['Docs']);
editor.input('{"mcpServers":');
editor.showForm();
assert.equal(editor.json, true);
editor.discardJson();
assert.equal(editor.json, false);
assert.equal(editor.forms.length, 2);
assert.equal(editor.forms[1].args.at(-1).value, 'added');
assert.deepEqual(plain(editor.edits().map(row => row.draft.name)), ['Docs']);
editor.dispose();
assert.equal(editor.current, 0);
assert.ok(editor.forms[editor.current]);
assert.doesNotMatch(JSON.stringify(editor), /SECRET|sample module/);
console.log('PASS conflict selection, stable row editing, invalid JSON recovery and draft disposal');

const edit = new McpEditorViewModel();
const masked = { ...standalone, url: existing.url, token: MCP_MASK };
edit.start([existing], existing.id, masked);
assert.equal(edit.count, 1);
edit.showJson();
assert.ok(edit.text.includes(MCP_MASK));
edit.input(source); assert.equal(edit.count, 0); assert.ok(edit.issue);
edit.input(mcpJson([masked])); assert.equal(edit.edits()[0].id, existing.id);
edit.showForm();
edit.forms[0].url = 'https://different.invalid/'; edit.changed();
assert.equal(edit.count, 0);
edit.forms[0].token = 'replacement'; edit.changed();
assert.equal(edit.count, 1);
edit.forms[0].type = 'stdio'; edit.changed();
assert.equal(edit.count, 0);
edit.forms[0].command = 'node'; edit.changed();
edit.showJson();
assert.doesNotMatch(edit.text, /replacement|different.invalid/);
edit.showForm(); edit.forms[0].type = 'http'; edit.changed();
assert.equal(edit.forms[0].token, 'replacement');
const maskedImport = new McpEditorViewModel();
maskedImport.start([existing]);
maskedImport.showJson();
maskedImport.input(exportText); assert.equal(maskedImport.count, 0);
maskedImport.input(JSON.stringify({ servers: { ViaUrl: { url: existing.url }, Good: { command: 'python3' }, Bad: { url: 'invalid' } } }));
assert.equal(maskedImport.count, 1);
assert.equal(maskedImport.choices[0].target.id, existing.id);
assert.equal(maskedImport.edits()[0].draft.name, 'Good');
console.log('PASS single-server editing, changed endpoints, inactive fields and skipped conflicts');

async function approvalTest() {
  const { editableMcp, mcpCredential } = load('services/McpCredentials');
  const explicit = { ...existing, authType: 'bearer' };
  const vault = { async read() { return 'test-token'; } };
  assert.ok(supportedMcpAuth(explicit));
  assert.equal(supportedMcpAuth({ ...explicit, credentialAlias: '' }), false);
  const legacy = await editableMcp(explicit, vault);
  assert.equal(legacy.token, MCP_MASK);
  assert.equal((await mcpCredential(legacy, explicit, vault)).keep, true);
  console.log('PASS explicit bearer credentials survive legacy configuration editing');
  const { McpTools } = load('services/McpTools');
  const { Cancellation } = load('services/Cancellation');
  const server = { ...existing, name: 'CLI', url: '', transport: 'stdio' };
  let launches = 0, approvals = 0, confirmed = false;
  const connect = () => ({
    async list() { launches++; return [{ name: 'echo', inputSchema: { type: 'object' } }]; },
    async call() { launches++; return { content: [] }; }
  });
  const approval = { async request() { approvals++; if (!confirmed) throw Error('denied'); } };
  const tools = new McpTools([server], approval, connect, undefined, false);
  const discover = { function: { name: 'mcp_discover', arguments: JSON.stringify({ server: server.id }) } };
  const call = { function: { name: 'mcp_call', arguments: JSON.stringify({ server: server.id, tool: 'echo', arguments: {} }) } };
  await assert.rejects(tools.execute(discover, new Cancellation()), /denied/);
  assert.equal(launches, 0);
  confirmed = true;
  await tools.execute(discover, new Cancellation());
  await tools.execute(call, new Cancellation());
  assert.equal(approvals, 3); assert.equal(launches, 2);
  const readonly = new McpTools([server], approval, connect, undefined, true, false);
  assert.equal(readonly.definitions().length, 0);
  await assert.rejects(readonly.execute(discover, new Cancellation()));
  assert.equal(launches, 2);
  console.log('PASS STDIO requires explicit launch approval and is absent in read-only mode');
}
approvalTest().catch(error => { console.error(error); process.exitCode = 1; });
