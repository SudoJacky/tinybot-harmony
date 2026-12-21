import { t } from '../model/I18n';
import { ProviderDraft } from './ProfileSettings';
import { ProviderProfile } from '../model/ProviderProfiles';
import { ListedModel, modelLimits, modelMedia, modalityIncludes } from '../model/ModelMetadata';
import { contextualError, parseServiceJson } from '../model/DetailedError';
import { Diagnostics } from '../model/Diagnostics';
import { providerDraftKey } from './ProviderAccess';
import { httpProviderError } from './providers/ProviderErrors';
import { protocolHeaders } from './providers/WireProtocols';
import { protocolUrl, providerEndpointRoot } from '../model/ProviderEndpoint';
import { Cancellation } from './Cancellation';
import { CompatHttp } from './CompatHttp';

// Some compatible endpoints return the entire catalog, including descriptions, in one page.
const MODEL_PAGE_BYTES: number = 8 * 1024 * 1024;
interface ProviderModalities {
  input_modalities?: string[];
  output_modalities?: string[];
}
interface ListedImageCapability { supported?: boolean; }
interface ListedCapabilities { image_input?: ListedImageCapability; }
interface ListedServiceModel extends ProviderModalities {
  architecture?: ProviderModalities;
  capabilities?: ListedCapabilities;
  id: string;
  context_window?: number;
  max_output_tokens?: number;
  max_input_tokens?: number | null;
  max_tokens?: number | null;
}
interface ModelList { data: ListedServiceModel[]; has_more?: boolean; last_id?: string; }
interface GeminiListedModel {
  name: string;
  supportedGenerationMethods: string[];
  inputTokenLimit?: number;
  outputTokenLimit?: number;
}
interface GeminiModelList { models?: GeminiListedModel[]; nextPageToken?: string; }

// Discovery sends the provider API key, so a redirect is refused on every supported system.
async function discoverPage(url: string, headers: Record<string, string>, signal: Cancellation): Promise<Object> {
  signal.check();
  let detach: () => void = () => {};
  try {
    const response = await CompatHttp.request({
      url: url, method: 'GET', headers: headers, connectTimeout: 15000, readTimeout: 30000,
      maxBytes: MODEL_PAGE_BYTES, dataType: 'string', redirect: 'refuse'
    }, (abort: () => void) => { detach = signal.onCancel(abort); });
    signal.check();
    if (response.status !== 200) { throw httpProviderError(response.status, response.text); }
    return parseServiceJson(response.text);
  } finally { detach(); }
}

export async function discoverModels(draft: ProviderDraft, profiles: ProviderProfile[],
  signal: Cancellation = new Cancellation()): Promise<ListedModel[]> {
  try {
    const root = providerEndpointRoot(protocolUrl(draft.protocol, draft.baseUrl, true));
    const key = await providerDraftKey(draft, profiles);
    const headers = protocolHeaders(draft.protocol, draft.noApiKey ? '' : key);
    headers['Accept'] = 'application/json';
    const endpoint = root + '/models';
    const models = draft.protocol === 'gemini' ? await discoverGemini(endpoint, headers, signal) :
      await discoverCompatible(endpoint, headers, draft.protocol === 'anthropic-messages', signal);
    if (models.length === 0) { throw new Error(t('服务返回了空模型列表。')); }
    return models;
  } catch (error) {
    signal.check();
    const failure = contextualError(t('获取模型列表失败'), 'discover', error as Error);
    Diagnostics.log('error', 'provider', 'discovery_failed', { protocol: draft.protocol }, failure);
    throw failure;
  }
}

async function discoverGemini(endpoint: string, headers: Record<string, string>, signal: Cancellation): Promise<ListedModel[]> {
  const models = new Map<string, ListedModel>();
  const pages = new Set<string>();
  let pageToken = '';
  do {
    const url = endpoint + '?pageSize=1000' + (pageToken ? '&pageToken=' + encodeURIComponent(pageToken) : '');
    const parsed = await discoverPage(url, headers, signal) as GeminiModelList;
    if (!parsed || (parsed.models !== undefined && !Array.isArray(parsed.models)) ||
      (parsed.nextPageToken !== undefined && typeof parsed.nextPageToken !== 'string')) {
      throw new Error(t('服务未返回兼容的模型列表。'));
    }
    for (const item of parsed.models || []) {
      if (!item || typeof item.name !== 'string' || !/^models\/[A-Za-z0-9][A-Za-z0-9._-]{0,199}$/.test(item.name) ||
        !Array.isArray(item.supportedGenerationMethods) || !item.supportedGenerationMethods.includes('generateContent')) { continue; }
      const id = item.name.slice(7);
      if (!models.has(id)) {
        models.set(id, { id: id, limits: modelLimits(undefined, item.inputTokenLimit, item.outputTokenLimit) });
      }
    }
    pageToken = parsed.nextPageToken || '';
    if (pageToken && pages.has(pageToken)) { throw new Error(t('服务未返回兼容的模型列表。')); }
    pages.add(pageToken);
  } while (pageToken);
  return Array.from(models.values());
}

async function discoverCompatible(endpoint: string, headers: Record<string, string>, anthropic: boolean,
  signal: Cancellation): Promise<ListedModel[]> {
  const models = new Map<string, ListedModel>();
  const pages = new Set<string>();
  let after = '';
  do {
    const url = endpoint + (after ? '?after_id=' + encodeURIComponent(after) : '');
    const parsed = await discoverPage(url, headers, signal) as ModelList;
    if (!parsed || !Array.isArray(parsed.data)) { throw new Error(t('服务未返回兼容的模型列表。')); }
    for (const item of parsed.data) {
      if (!item || typeof item.id !== 'string' || !item.id.trim() || item.id.length > 200) { continue; }
      const id = item.id.trim();
      if (!models.has(id)) {
        const output = modelLimits(undefined, undefined, item.max_output_tokens)?.maxOutputTokens ??
          (anthropic ? item.max_tokens : undefined);
        const inputText = modalityIncludes(item.input_modalities, 'text') ??
          modalityIncludes(item.architecture?.input_modalities, 'text');
        const inputImage = modalityIncludes(item.input_modalities, 'image') ??
          modalityIncludes(item.architecture?.input_modalities, 'image');
        const textOutput = modalityIncludes(item.output_modalities, 'text') ??
          modalityIncludes(item.architecture?.output_modalities, 'text');
        const imageOutput = modalityIncludes(item.output_modalities, 'image') ??
          modalityIncludes(item.architecture?.output_modalities, 'image');
        const reportedImage = anthropic ? item.capabilities?.image_input?.supported : undefined;
        const media = modelMedia(inputText, typeof reportedImage === 'boolean' ? reportedImage : inputImage, textOutput, imageOutput);
        models.set(id, { id: id, limits: modelLimits(item.context_window, item.max_input_tokens, output), media: media });
      }
    }
    if (!anthropic || parsed.has_more !== true) { break; }
    if (typeof parsed.last_id !== 'string' || !parsed.last_id || pages.has(parsed.last_id)) {
      throw new Error(t('服务未返回兼容的模型列表。'));
    }
    after = parsed.last_id;
    pages.add(after);
  } while (after);
  return Array.from(models.values());
}
