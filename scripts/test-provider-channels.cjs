// Exercise the saved profile, registry and native streaming boundary without network access.
const assert = require('node:assert/strict');
const { randomUUID } = require('node:crypto');
const { createEtsLoader } = require('./arkts-test.cjs');
const requests = [];
class Decoder extends TextDecoder {
  decodeToString(bytes, options) { return this.decode(bytes, options); }
}
function createHttp() {
  const handlers = {};
  return {
    on(name, fn) { handlers[name] = fn; },
    destroy() {},
    requestInStream(url, options, callback) {
      requests.push({ url, headers: options.header, body: JSON.parse(options.extraData) });
      callback(null, 200);
      const chunk = { choices: [{ index: 0, delta: { content: 'OK' }, finish_reason: 'stop' }] };
      handlers.dataReceive(new TextEncoder().encode('data: ' + JSON.stringify(chunk) + '\n\ndata: [DONE]\n\n').buffer);
      handlers.dataEnd();
    }
  };
}
const load = createEtsLoader({ decorators: true, globals: { setTimeout, clearTimeout, Uint8Array }, kits: {
  '@kit.ArkTS': { util: { TextDecoder: Decoder, generateRandomUUID: randomUUID } },
  '@kit.NetworkKit': { http: { RequestMethod: { POST: 'POST' }, createHttp } },
  '@kit.PerformanceAnalysisKit': { hilog: { info() {}, warn() {}, error() {} } }
} });
const { builtinProviderInfos } = load('model/Provider');
const { ProviderEditorViewModel } = load('viewmodel/ProviderEditorViewModel');
const { profileProvider } = load('services/providers/DefaultProviders');
const { ProviderRegistry } = load('services/providers/ProviderRegistry');
const { Cancellation } = load('services/Cancellation');

async function main() {
  const presets = builtinProviderInfos();
  const editor = new ProviderEditorViewModel();
  const registry = new ProviderRegistry();
  const roots = {
    openrouter: 'https://openrouter.ai/api/v1', siliconflow: 'https://api.siliconflow.cn/v1',
    vercel: 'https://ai-gateway.vercel.sh/v1', 'opencode-go': 'https://opencode.ai/inference/go/openai/v1',
    'command-code': 'https://api.commandcode.ai/provider/v1', opendesign: 'https://amr-link.open-design.ai/v1'
  };
  for (const [id, root] of Object.entries(roots)) {
    const preset = presets.find(p => p.id === id);
    editor.reset(undefined, preset);
    assert.equal(editor.baseUrl, root);
    assert.equal(editor.modelList[0], preset.defaultModel);
    assert.match(editor.apiKeyUrl, /^https:\/\//);
    assert.equal(Boolean(editor.subscriptionHint), ['opencode-go', 'command-code', 'opendesign'].includes(id));
    const profile = { id: 'saved-' + id, presetId: id, name: editor.name, protocol: editor.protocol,
      baseUrl: root, models: editor.modelList, enabled: true, credentialAlias: 'fixture', noApiKey: false };
    registry.register(profileProvider(profile, { hydrate: async messages => messages, recordUsage() {} }));
    const send = async (threadId, baseUrl = root) => {
      const session = registry.bind({ providerId: profile.id, baseUrl, model: preset.defaultModel, credentialAlias: 'fixture' },
        { read: async () => 'fixture-key' }, { threadId, turnId: randomUUID() });
      const turn = await session.stream([{ role: 'user', content: 'Test' }], [], new Cancellation(), () => {});
      assert.equal(turn.content, 'OK');
      return requests.at(-1);
    };
    const first = await send('conversation-a');
    assert.equal(first.url, root + '/chat/completions');
    assert.equal(first.headers.Authorization, 'Bearer fixture-key');
    assert.equal(first.body.model, preset.defaultModel);
    assert.equal(first.body.stream, true);
    const header = id === 'opencode-go' ? 'x-opencode-session' : id === 'command-code' ? 'CommandCode-Session-Id' : '';
    if (header) {
      assert.equal(first.headers[header], 'conversation-a');
      assert.equal((await send('conversation-a')).headers[header], 'conversation-a');
      assert.equal((await send('conversation-b')).headers[header], 'conversation-b');
      if (id === 'opencode-go') assert.match(first.headers['User-Agent'], /^Tinybot/);
      editor.baseUrl = 'https://other.invalid/v1';
      assert.equal(editor.subscriptionHint, '');
      assert.equal((await send('conversation-a', editor.baseUrl)).headers[header], undefined);
      await assert.rejects(send('bad\r\nHeader'));
    } else {
      assert.equal(first.headers['x-opencode-session'], undefined);
      assert.equal(first.headers['CommandCode-Session-Id'], undefined);
    }
  }
  console.log('PASS six provider presets, streaming, per-conversation session headers and endpoint isolation');
}
main().catch(error => { console.error(error); process.exitCode = 1; });
