// Source integration test with scripted provider replies and a simulated on-device catalog cache.
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const assert = require('node:assert/strict');
const root = path.resolve(__dirname, '../entry/src/main/ets');
const { compileModule } = require('./arkts-test.cjs');
const plain = data => data === undefined ? undefined : JSON.parse(JSON.stringify(data));
const bundled = fs.readFileSync(path.resolve(root, '../resources/rawfile/model-catalog.json'), 'utf8');

function runtime(disk = new Map()) {
  const modules = new Map(), requests = [];
  const privacy = { allowed: true };
  const partial = new Map();
  let reply = () => { throw Error('Unexpected network request'); };
  const replacements = {
    'services/CompatHttp': { CompatHttp: { async request(spec, registerAbort) {
      requests.push(spec);
      return { status: 200, text: JSON.stringify(reply(spec, registerAbort)) };
    } } },
    'services/HostedPrivacy': { hostedPrivacy: privacy },
    'services/ProviderAccess': { providerDraftKey: async draft => draft.apiKey },
  };
  const kits = {
    '@kit.ArkTS': { util: { TextEncoder: class { encodeInto(text) { return new Uint8Array(Buffer.from(text)); } }, TextDecoder: { create: () => ({ decodeToString: bytes => Buffer.from(bytes).toString('utf8') }) } } },
    '@kit.CoreFileKit': { fileIo: {
      OpenMode: { CREATE: 1, WRITE_ONLY: 2, TRUNC: 4 },
      access: async file => disk.has(file),
      stat: async file => ({ size: Buffer.byteLength(disk.get(file)) }),
      readText: async file => disk.get(file),
      open: async file => ({ fd: file }),
      write: async (file, content, { offset = 0 } = {}) => {
        const before = partial.get(file) ?? Buffer.alloc(0);
        assert.equal(offset, before.length);
        const chunk = Buffer.from(content).subarray(0, 17);
        partial.set(file, Buffer.concat([before, chunk]));
        return chunk.length;
      },
      fsync: async () => {},
      close: async file => { disk.set(file.fd, partial.get(file.fd).toString()); partial.delete(file.fd); },
      unlink: async file => { disk.delete(file); },
      rename: async (from, to) => { disk.set(to, disk.get(from)); disk.delete(from); },
    } },
  };
  function load(name) {
    const file = path.resolve(root, name.endsWith('.ets') ? name : name + '.ets');
    const key = path.relative(root, file).split(path.sep).join('/').slice(0, -4);
    if (replacements[key]) return replacements[key];
    if (modules.has(file)) return modules.get(file);
    const exports = {};
    modules.set(file, exports);
    const outputText = compileModule(fs.readFileSync(file, 'utf8'), { decorators: true });
    vm.runInNewContext(outputText, { exports, Uint8Array, Observed: cls => cls, require: id => {
      if (id.startsWith('.')) return load(path.resolve(path.dirname(file), id));
      assert.ok(kits[id], id);
      return kits[id];
    } }, { filename: file });
    return exports;
  }
  return { load, requests, privacy, disk, replyWith(fn) { reply = fn; } };
}
const draft = (protocol, baseUrl, models = 'fixture') => ({ id: '', name: 'Fixture', protocol, baseUrl, models,
  noApiKey: false, enabled: true, apiKey: 'fixture-secret', contextWindow: '' });
const openai = 'https://api.openai.com/v1';
const fixtureCatalog = JSON.stringify([{ id: 'openai', roots: [openai],
  models: {
    'gpt-5': { type: 'chat', modalities: { input: ['text', 'image/jpeg'], output: ['text'] },
      limit: { context: 400000, input: 272000, output: 128000 } },
    'image-model': { type: 'image', modalities: { input: ['text', 'image/png'], output: ['text', 'image/png'] } },
  } }, { id: 'openrouter', roots: ['https://openrouter.ai/api/v1'], models: {
    'router-image': { type: 'image', modalities: { output: ['image'] } },
  } }]);
const context = { cacheDir: '/cache', resourceManager: { getRawFileContent: async () => Buffer.from(fixtureCatalog) } };

async function main() {
  const app = runtime();
  const { discoverModels } = app.load('services/ModelDiscovery');
  app.replyWith(() => ({ data: [
    { id: 'fixture', context_window: 65536, max_output_tokens: 4096, input_modalities: ['image', 'text'], output_modalities: ['text'] },
    { id: 'invalid-metadata', context_window: '200000', max_input_tokens: 0, max_output_tokens: -1 },
    { id: 'fixture', context_window: 999999 },
  ] }));
  const deepseek = draft('chat-completions', 'https://api.deepseek.com');
  const discovered = plain(await discoverModels(deepseek, []));
  assert.deepEqual(discovered, [
    { id: 'fixture', limits: { contextWindow: 65536, maxOutputTokens: 4096 }, media: { textInput: true, imageInput: true, textOutput: true, imageOutput: false } }, { id: 'invalid-metadata' },
  ]);
  assert.equal(app.requests.at(-1).url, 'https://api.deepseek.com/models');
  assert.equal(app.requests.at(-1).headers.Authorization, 'Bearer fixture-secret');

  app.replyWith(spec => spec.url.includes('pageToken=second') ? {
    models: [{ name: 'models/gemini-b', supportedGenerationMethods: ['generateContent'], inputTokenLimit: 32768 }],
  } : {
    models: [{ name: 'models/gemini-a', supportedGenerationMethods: ['generateContent'], inputTokenLimit: 50000, outputTokenLimit: 2048 },
      { name: 'models/embedding', supportedGenerationMethods: ['embedContent'] }], nextPageToken: 'second',
  });
  assert.deepEqual(plain(await discoverModels(draft('gemini', 'https://generativelanguage.googleapis.com'), [])), [
    { id: 'gemini-a', limits: { maxInputTokens: 50000, maxOutputTokens: 2048 } },
    { id: 'gemini-b', limits: { maxInputTokens: 32768 } },
  ]);

  app.replyWith(spec => spec.url.endsWith('?after_id=next%2Fcursor') ? {
    data: [{ id: 'claude-b', max_input_tokens: null, max_tokens: 8192, capabilities: { image_input: { supported: false } } }], has_more: false,
  } : { data: [{ id: 'claude-a', max_input_tokens: 200000, max_tokens: 4096, capabilities: { image_input: { supported: true } } }], has_more: true, last_id: 'next/cursor' });
  assert.deepEqual(plain(await discoverModels(draft('anthropic-messages', 'https://api.anthropic.com'), [])), [
    { id: 'claude-a', limits: { maxInputTokens: 200000, maxOutputTokens: 4096 }, media: { imageInput: true } },
    { id: 'claude-b', limits: { maxOutputTokens: 8192 }, media: { imageInput: false } },
  ]);
  app.replyWith(() => ({ data: [{ id: 'compatible-vision', context_length: 128000, architecture: {
    input_modalities: ['text', 'image/png'], output_modalities: ['text'] } },
    { id: 'batch-only', endpoints: ['/api/v1/batches'] }] }));
  assert.deepEqual(plain(await discoverModels(draft('chat-completions', 'https://openrouter.ai/api/v1'), [])),
    [{ id: 'compatible-vision', limits: { contextWindow: 128000 },
      media: { textInput: true, imageInput: true, textOutput: true, imageOutput: false } }]);
  app.replyWith(() => ({ data: [{ id: 'model', type: 'chat', limit: { context: 1000000, output: 8192 },
    modalities: { input: ['text', 'image/png'], output: ['text'] } }, { id: 'vector', type: 'embedding' }] }));
  assert.deepEqual(plain(await discoverModels(draft('chat-completions', 'https://opencode.ai/inference/go/openai/v1'), [])),
    [{ id: 'model', limits: { contextWindow: 1000000, maxOutputTokens: 8192 },
      media: { textInput: true, imageInput: true, textOutput: true, imageOutput: false } }]);
  app.replyWith(() => ({ data: [{ id: 'model', type: 'language', context_window: 64000, max_tokens: 8192 },
    { id: 'speech', type: 'speech' }] }));
  assert.deepEqual(plain(await discoverModels(draft('chat-completions', 'https://ai-gateway.vercel.sh/v1'), [])),
    [{ id: 'model', limits: { contextWindow: 64000, maxOutputTokens: 8192 } }]);
  app.replyWith(() => ({ data: [{ id: 'vendor/text', supported_endpoints: ['/chat/completions'], context_length: 1000000 },
    { id: 'vendor/messages', supported_endpoints: ['/messages'] }] }));
  const command = 'https://api.commandcode.ai/provider/v1';
  assert.deepEqual(plain(await discoverModels(draft('chat-completions', command), [])),
    [{ id: 'vendor/text', limits: { contextWindow: 1000000 } }]);
  assert.equal(app.requests.at(-1).headers['CommandCode-Session-Id'], undefined);
  assert.equal((await discoverModels(draft('chat-completions', 'https://custom.invalid/v1'), [])).length, 2);
  console.log('PASS provider limits, image inputs and outputs, pagination and old ID-only lists');

  const { ModelCatalog } = app.load('model/ModelCatalog');
  const shippingCatalog = new ModelCatalog();
  shippingCatalog.loadBundled(bundled);
  assert.equal(shippingCatalog.providerId('responses', openai), 'openai');
  assert.equal(shippingCatalog.providerId('chat-completions', 'https://dashscope.aliyuncs.com/compatible-mode/v1'), 'alibaba-cn');
  const { initializeModelCatalog, refreshModelCatalog } = app.load('services/ModelCatalogRefresh');
  const { providerModelSpec, providerModelLimits, availableModels, imageGenerationDraft, imageModelsForProtocol } = app.load('model/ProviderProfiles');
  const { modelMediaDescription } = app.load('model/ModelMetadata');
  const { contextSettings } = app.load('model/ContextSettings');
  await initializeModelCatalog(context);
  assert.equal(providerModelLimits('responses', openai, 'gpt-5').contextWindow, 400000);
  assert.equal(providerModelLimits('responses', 'https://other.invalid/v1', 'gpt-5'), undefined);
  assert.equal(providerModelLimits('responses', openai + '/other', 'gpt-5'), undefined);
  assert.equal(providerModelLimits('responses', openai, 'GPT-5'), undefined);
  assert.deepEqual(plain(providerModelSpec('responses', openai, 'gpt-5').media),
    { textInput: true, imageInput: true, textOutput: true, imageOutput: false });
  assert.equal(providerModelSpec('responses', openai, 'gpt-5', [{ id: 'gpt-5', media: { imageInput: false } }]).media.imageInput, false);
  const chatProfile = { id: 'openai', name: 'OpenAI', enabled: true, protocol: 'responses', baseUrl: openai,
    models: ['image-model', 'gpt-5', 'unknown'] };
  assert.deepEqual(Array.from(availableModels([chatProfile]), choice => choice.modelId), ['image-model', 'gpt-5', 'unknown']);
  assert.equal(modelMediaDescription(providerModelSpec('responses', openai, 'gpt-5').media), '模型输入 文本和图片，输出 文本');
  assert.equal(modelMediaDescription(providerModelSpec('responses', openai, 'image-model').media), '模型输入 文本和图片，输出 文本和图片');
  assert.equal(modelMediaDescription(providerModelSpec('chat-completions', 'https://openrouter.ai/api/v1', 'router-image').media), '模型输入 未知，输出 图片');
  assert.equal(modelMediaDescription({ textInput: true, textOutput: true }), '模型输入 文本，输出 文本');
  assert.equal(modelMediaDescription({ textInput: true, imageOutput: true }), '模型输入 文本，输出 图片');
  assert.equal(modelMediaDescription(), '');
  assert.deepEqual(plain(imageGenerationDraft(chatProfile)),
    { providerId: chatProfile.id, protocol: 'openai-images', modelId: '', baseUrl: '' });
  assert.deepEqual(Array.from(imageModelsForProtocol(chatProfile, 'openai-images')), []);
  const explicitlyConfigured = { ...chatProfile, imageModels: { protocol: 'openai-images', models: ['user-model'] } };
  assert.equal(imageGenerationDraft(explicitlyConfigured).modelId, 'user-model');
  assert.deepEqual(Array.from(imageModelsForProtocol(explicitlyConfigured, 'openai-images')), ['user-model']);
  console.log('PASS media capabilities produce hints and leave chat choices and manual image generation settings alone');

  const { defaultConfig, emptyData, parseAppData } = app.load('model/Conversation');
  const config = defaultConfig();
  config.model = 'gpt-5';
  config.modelLimits = providerModelLimits('responses', openai, 'gpt-5', [{ id: 'gpt-5', limits: { maxOutputTokens: 2048 } }]);
  assert.deepEqual(plain(config.modelLimits), { contextWindow: 400000, maxInputTokens: 272000, maxOutputTokens: 2048 });
  assert.equal(contextSettings(config).inputBudget, 272000);
  config.modelLimits = providerModelLimits('responses', openai, 'gpt-5', [{ id: 'gpt-5', limits: { maxInputTokens: 200000 } }]);
  assert.equal(contextSettings(config).inputBudget, 200000);
  config.contextWindow = 32768;
  assert.equal(contextSettings(config).inputBudget, 32768);
  assert.equal(contextSettings(config).compactThreshold, 24576);
  assert.equal(contextSettings(defaultConfig()).estimated, true);
  assert.equal(contextSettings({ ...config, contextWindow: undefined, modelLimits: { contextWindow: 2097152 } }).window, 2097152);

  const calls = app.requests.length;
  assert.equal(await refreshModelCatalog(context, 'responses', 'https://other.invalid/v1'), false);
  assert.equal(app.requests.length, calls);
  app.replyWith(spec => {
    assert.equal(spec.url, 'https://models.dev/experimental/v2.0/providers/openai.json');
    assert.deepEqual(plain(spec.headers), { Accept: 'application/json' });
    return { id: 'openai', models: { 'gpt-5': { limit: { context: 410000, output: 32000 } } } };
  });
  assert.deepEqual(await Promise.all([refreshModelCatalog(context, 'responses', openai),
    refreshModelCatalog(context, 'chat-completions', openai)]), [true, true]);
  assert.equal(app.requests.length, calls + 1);
  assert.equal(providerModelLimits('responses', openai, 'gpt-5').contextWindow, 410000);
  const restarted = runtime(app.disk);
  restarted.privacy.allowed = false;
  assert.equal(await restarted.load('services/ModelCatalogRefresh').refreshModelCatalog(context, 'responses', openai), true);
  assert.equal(restarted.load('model/ProviderProfiles').providerModelSpec('responses', openai, 'gpt-5').limits.contextWindow, 410000);
  assert.equal(restarted.requests.length, 0);
  const offline = runtime();
  await offline.load('services/ModelCatalogRefresh').refreshModelCatalog(context, 'responses', openai);
  assert.equal(offline.load('model/ProviderProfiles').providerModelSpec('responses', openai, 'gpt-5').limits.contextWindow, 400000);
  console.log('PASS exact endpoint and ID matching, token budget, one public fetch per provider and offline cache');

  const { ProviderEditorViewModel } = app.load('viewmodel/ProviderEditorViewModel');
  const { ProfileSettings } = app.load('services/ProfileSettings');
  const settings = new ProfileSettings({ read: async () => 'saved', write: async () => {}, remove: async () => {},
    readOptional: async () => undefined }, () => 'specs');
  // Larger than both the old 200-model cutoff and the old 10,000-character editor limit.
  const many = Array.from({ length: 1201 }, (_, i) => ({ id: 'provider/chat-model-' + i, context_window: 65536 + i }));
  const ids = many.map(item => item.id);
  const list = { data: many.map(item => ({ ...item, description: 'x'.repeat(900) })) };
  app.replyWith(() => list);
  const bulk = new ProviderEditorViewModel();
  bulk.reset();
  Object.assign(bulk, { name: deepseek.name, baseUrl: deepseek.baseUrl, apiKey: deepseek.apiKey, models: '' });
  const largeDraft = bulk.snapshot();
  const large = await discoverModels(largeDraft, []);
  assert.deepEqual(Array.from(large, item => item.id), ids);
  assert.ok(app.requests.at(-1).maxBytes >= Buffer.byteLength(JSON.stringify(list)));
  assert.equal(bulk.recordDiscoveredModels(largeDraft, large), true);
  bulk.addModels(ids.join('\n'));
  bulk.addModels(ids.at(-1));
  assert.deepEqual(Array.from(bulk.modelList), ids);
  let restored;
  await settings.save(emptyData(), bulk.snapshot(), async data => { restored = parseAppData(JSON.stringify(data)); });
  const choices = availableModels(restored.providerProfiles);
  assert.deepEqual(Array.from(choices, item => item.modelId), ids);
  assert.equal(app.load('model/ProviderProfiles').modelConfig(restored.providerProfiles, choices.at(-1), restored.config).model, ids.at(-1));
  bulk.reset(restored.providerProfiles[0]);
  assert.equal(bulk.modelSpec(ids.at(-1)).limits.contextWindow, many.at(-1).context_window);
  assert.throws(() => bulk.addModels('x'.repeat(201)));
  for (const protocol of ['anthropic-messages', 'gemini']) {
    const gemini = protocol === 'gemini';
    let pages = 0;
    app.replyWith(({ url }) => {
      const next = url.includes(gemini ? 'pageToken=next%2Fpage' : 'after_id=next%2Fpage');
      assert.equal(next, pages++ === 1);
      const chunk = next ? many.slice(199, 421) : many.slice(0, 200);
      if (gemini) return { models: chunk.map(item => ({ name: 'models/' + item.id.replace('/', '-'),
        supportedGenerationMethods: ['generateContent'] })), nextPageToken: next ? '' : 'next/page' };
      return { data: chunk, has_more: !next, last_id: 'next/page' };
    });
    const paged = await discoverModels(draft(protocol, 'https://models.invalid'), []);
    assert.equal(pages, 2);
    assert.deepEqual(Array.from(paged, m => m.id), ids.slice(0, 421).map(id => gemini ? id.replace('/', '-') : id));
  }
  app.replyWith(() => ({ data: many.slice(0, 201), has_more: true, last_id: 'stuck' }));
  await assert.rejects(discoverModels(draft('anthropic-messages', 'https://models.invalid'), []));
  const closing = new (app.load('services/Cancellation').Cancellation)();
  let aborts = 0;
  const beforeExit = app.requests.length;
  app.replyWith((_spec, registerAbort) => {
    registerAbort(() => aborts++);
    if (app.requests.length === beforeExit + 2) closing.cancel();
    return { data: [{ id: 'first' }], has_more: true, last_id: String(app.requests.length) };
  });
  await assert.rejects(discoverModels(draft('anthropic-messages', 'https://models.invalid'), [], closing),
    error => error.code === 'CANCELLED');
  assert.equal(aborts, 1, 'Only the current page is aborted');
  assert.equal(app.requests.length, beforeExit + 2, 'Closing the editor stops pagination');
  console.log('PASS large single-page and paginated model lists, save, reload and last-model selection');

  const editor = new ProviderEditorViewModel();
  editor.reset();
  editor.name = deepseek.name; editor.baseUrl = deepseek.baseUrl; editor.apiKey = deepseek.apiKey; editor.models = deepseek.models;
  const request = editor.snapshot();
  editor.baseUrl += '/other';
  assert.equal(editor.recordDiscoveredModels(request, discovered), false);
  editor.baseUrl = deepseek.baseUrl;
  assert.equal(editor.recordDiscoveredModels(request, discovered), true);
  app.replyWith(() => ({ data: [{ id: 'fixture' }] }));
  assert.equal(editor.recordDiscoveredModels(request, await discoverModels(request, [])), true);
  let saved;
  await settings.save(emptyData(), editor.snapshot(), async data => { saved = parseAppData(JSON.stringify(data)); });
  assert.deepEqual(plain(saved.providerProfiles[0].modelSpecs), discovered.slice(0, 1));
  editor.reset(saved.providerProfiles[0]);
  assert.equal(editor.modelSpec('fixture').limits.contextWindow, 65536);
  editor.name = 'Renamed';
  await settings.save(saved, editor.snapshot(), async data => { saved = parseAppData(JSON.stringify(data)); });
  assert.equal(saved.providerProfiles[0].modelSpecs[0].limits.contextWindow, 65536);

  // A successful list can omit either a specification or an entire configured model.
  for (const item of [{ id: 'fixture' }, { id: 'unrelated' }, { id: 'fixture', max_output_tokens: 2048 }]) {
    app.replyWith(() => ({ data: [item] }));
    editor.reset(saved.providerProfiles[0]);
    const refresh = editor.snapshot();
    assert.equal(editor.recordDiscoveredModels(refresh, await discoverModels(refresh, saved.providerProfiles)), true);
    const preview = editor.modelSpec('fixture').limits;
    await settings.save(saved, editor.snapshot(), async data => { saved = parseAppData(JSON.stringify(data)); });
    const expected = { contextWindow: 65536, maxOutputTokens: item.max_output_tokens ?? 4096 };
    assert.deepEqual(plain(saved.providerProfiles[0].modelSpecs?.[0]?.limits), expected, 'A refresh preserves missing fields on save');
    assert.deepEqual(plain(preview), expected, 'The discovery preview agrees with the saved limits');
  }

  app.replyWith(() => ({ data: [{ id: 'fixture', context_window: 1024 }] }));
  editor.reset(saved.providerProfiles[0]);
  const narrowed = editor.snapshot();
  assert.equal(editor.recordDiscoveredModels(narrowed, await discoverModels(narrowed, saved.providerProfiles)), true);
  await settings.save(saved, editor.snapshot(), async data => { saved = parseAppData(JSON.stringify(data)); });
  assert.deepEqual(plain(saved.providerProfiles[0].modelSpecs[0].limits), { contextWindow: 1024 });

  assert.equal(saved.providerProfiles[0].modelSpecs[0].media.textInput, true, 'Missing input modalities keep the previous value');
  assert.equal(saved.providerProfiles[0].modelSpecs[0].media.imageInput, true, 'Missing capability fields keep the previous value');
  const imageAndText = { ...draft('chat-completions', 'https://media.invalid/v1', 'art\nchat'), apiKey: '', noApiKey: true,
    discoveredModels: [{ id: 'art', media: { imageInput: true, textOutput: false, imageOutput: true } }] };
  let mixed;
  await settings.save(emptyData(), imageAndText, async data => { mixed = parseAppData(JSON.stringify(data)); });
  assert.equal(mixed.config.model, 'art', 'Discovery metadata does not change the saved chat model order');
  assert.equal(mixed.providerProfiles[0].modelSpecs[0].media.imageOutput, true);
  const narrowedProfile = JSON.stringify(saved);
  for (const endpoint of [deepseek.baseUrl, deepseek.baseUrl + '/other']) {
    saved = parseAppData(narrowedProfile);
    editor.reset(saved.providerProfiles[0]);
    editor.baseUrl = endpoint;
    editor.apiKey = 'replacement';
    await settings.save(saved, editor.snapshot(), async data => { saved = parseAppData(JSON.stringify(data)); });
    assert.equal(saved.providerProfiles[0].modelSpecs, undefined);
  }
  assert.deepEqual(plain(providerModelLimits('gemini', 'https://private.invalid', 'gemini-a',
    [{ id: 'gemini-a', limits: { maxOutputTokens: 2048 } }], [{ id: 'models/gemini-a', limits: { maxInputTokens: 32768 } }])),
    { maxInputTokens: 32768, maxOutputTokens: 2048 });
  console.log('PASS partial refresh preserves known fields, new limits take precedence and saved specs stay in credential scope');

  const { ProviderRegistry } = app.load('services/providers/ProviderRegistry');
  const { Cancellation } = app.load('services/Cancellation');
  const registry = new ProviderRegistry();
  const requests = [];
  const stubProvider = protocol => ({
    info: { id: protocol, name: protocol, protocol },
    endpoint: () => openai,
    stream: async request => { requests.push(request); return { content: 'OK', toolCalls: [] }; },
  });
  registry.register(stubProvider('anthropic-messages'));
  registry.register(stubProvider('chat-completions'));
  const requestConfig = { ...config, modelLimits: { maxOutputTokens: 512 } };
  for (const providerId of ['anthropic-messages', 'chat-completions']) {
    const model = registry.bind({ ...requestConfig, providerId }, { read: async () => 'saved' });
    await model.stream([], [], new Cancellation(), () => {});
    await model.stream([], [], new Cancellation(), () => {}, { maxOutputTokens: 4096 });
  }
  assert.deepEqual(requests.map(request => request.maxOutputTokens), [512, 512, undefined, 512]);
  console.log('PASS explicit output limits and the Anthropic default are capped by the model spec');
}

main().catch(error => { console.error(error); process.exitCode = 1; });
