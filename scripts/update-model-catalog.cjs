// Run with Node 20+ to refresh the bundled subset of the Models.dev catalog.
const fs = require('node:fs/promises');
const path = require('node:path');

const sources = {
  alibaba: ['https://dashscope-intl.aliyuncs.com/compatible-mode/v1'],
  'alibaba-cn': ['https://dashscope.aliyuncs.com/compatible-mode/v1'],
  'alibaba-coding-plan': ['https://coding-intl.dashscope.aliyuncs.com/v1'],
  'alibaba-coding-plan-cn': ['https://coding.dashscope.aliyuncs.com/v1'],
  anthropic: ['https://api.anthropic.com/v1'],
  deepseek: ['https://api.deepseek.com', 'https://api.deepseek.com/v1', 'https://api.deepseek.com/anthropic'],
  google: ['https://generativelanguage.googleapis.com/v1beta', 'https://generativelanguage.googleapis.com/v1beta/openai'],
  minimax: ['https://api.minimax.io/v1', 'https://api.minimax.io/anthropic/v1'],
  'minimax-cn': ['https://api.minimax.cn/v1', 'https://api.minimax.cn/anthropic/v1'],
  moonshotai: ['https://api.moonshot.ai/v1'],
  'moonshotai-cn': ['https://api.moonshot.cn/v1'],
  openai: ['https://api.openai.com/v1'],
  openrouter: ['https://openrouter.ai/api/v1'],
  volcengine: ['https://ark.cn-beijing.volces.com/api/v3'],
  'volcengine-coding-plan': ['https://ark.cn-beijing.volces.com/api/coding/v3'],
  xiaomi: ['https://api.xiaomimimo.com/v1'],
  'xiaomi-token-plan-cn': ['https://token-plan-cn.xiaomimimo.com/v1'],
  zai: ['https://api.z.ai/api/paas/v4'],
  'zai-coding-plan': ['https://api.z.ai/api/coding/paas/v4'],
  zhipuai: ['https://open.bigmodel.cn/api/paas/v4'],
  'zhipuai-coding-plan': ['https://open.bigmodel.cn/api/coding/paas/v4'],
};

async function fetchProvider([id, roots]) {
  const response = await fetch('https://models.dev/experimental/v2.0/providers/' + id + '.json', {
    redirect: 'error', signal: AbortSignal.timeout(20000),
  });
  if (!response.ok) throw Error(id + ' returned HTTP ' + response.status);
  const data = await response.json();
  if (data.id !== id || !data.models || typeof data.models !== 'object' || Array.isArray(data.models)) {
    throw Error('Invalid provider: ' + id);
  }
  const models = Object.keys(data.models).sort().flatMap(modelId => {
    const model = data.models[modelId];
    const source = model?.limit;
    const limit = Object.fromEntries(['context', 'input', 'output']
      .filter(field => Number.isSafeInteger(source?.[field]) && source[field] > 0)
      .map(field => [field, source[field]]));
    const values = name => {
      const raw = model?.modalities?.[name];
      return Array.isArray(raw) ? [...new Set(raw.filter(value => typeof value === 'string')
        .map(value => value.split('/', 1)[0]))] : undefined;
    };
    const modalities = { input: values('input'), output: values('output') };
    const payload = { limit: Object.keys(limit).length ? limit : undefined,
      modalities: modalities.input || modalities.output ? modalities : undefined };
    return modelId && modelId.length <= 200 && (payload.limit || payload.modalities)
      ? ['      ' + JSON.stringify(modelId) + ': ' + JSON.stringify(payload)] : [];
  });
  if (!models.length) throw Error('No model specifications for ' + id);
  return [
    '  {',
    '    "id": ' + JSON.stringify(id) + ',',
    '    "roots": ' + JSON.stringify(roots) + ',',
    '    "models": {',
    models.join(',\n'),
    '    }',
    '  }',
  ].join('\n');
}

async function main() {
  const providers = Object.entries(sources);
  const snapshot = [];
  for (let offset = 0; offset < providers.length; offset += 4) {
    snapshot.push(...await Promise.all(providers.slice(offset, offset + 4).map(fetchProvider)));
  }
  const file = path.join(__dirname, '../entry/src/main/resources/rawfile/model-catalog.json');
  await fs.writeFile(file, '[\n' + snapshot.join(',\n') + '\n]\n');
  console.log('Updated bundled model specifications for ' + snapshot.length + ' providers.');
}

main().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
