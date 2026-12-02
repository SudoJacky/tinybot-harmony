import { isSupportedProtocol, protocolUrl, providerEndpointRoot } from './ProviderEndpoint';
import { ListedModel, ModelLimits, modelLimits } from './ModelMetadata';

interface CatalogLimit { context?: number; input?: number; output?: number; }
interface CatalogModel { limit?: CatalogLimit; }
interface CatalogShard { id: string; models: Record<string, CatalogModel>; }
interface BundledCatalogShard extends CatalogShard { roots: string[]; }

export function modelCatalogEntries(shard: Object, providerId: string): ListedModel[] {
  const data = shard as CatalogShard;
  if (data?.id !== providerId || !data.models || typeof data.models !== 'object' || Array.isArray(data.models)) {
    throw new Error('Invalid Models.dev provider catalog');
  }
  const result: ListedModel[] = [];
  for (const id of Object.keys(data.models)) {
    const limit = data.models[id]?.limit;
    const limits = modelLimits(limit?.context, limit?.input, limit?.output);
    if (id.length > 0 && id.length <= 200 && limits) { result.push({ id: id, limits: limits }); }
  }
  if (result.length === 0) { throw new Error('Models.dev provider catalog has no token limits'); }
  return result;
}

export class ModelCatalog {
  private providerIdsByRoot: Map<string, string> = new Map<string, string>();
  private providers: Map<string, Map<string, ModelLimits>> = new Map<string, Map<string, ModelLimits>>();

  loadBundled(text: string): void {
    const providers = JSON.parse(text) as BundledCatalogShard[];
    if (!Array.isArray(providers) || providers.length === 0) { throw new Error('Invalid bundled model catalog'); }
    const roots = new Map<string, string>();
    const models = new Map<string, Map<string, ModelLimits>>();
    for (const provider of providers) {
      if (!/^[a-z0-9-]+$/.test(provider.id) || !Array.isArray(provider.roots) || models.has(provider.id)) {
        throw new Error('Invalid bundled model catalog provider');
      }
      for (const root of provider.roots) {
        if (typeof root !== 'string' || !root.startsWith('https://') || roots.has(root)) {
          throw new Error('Invalid bundled model catalog root');
        }
        roots.set(root, provider.id);
      }
      models.set(provider.id, this.index(modelCatalogEntries(provider, provider.id)));
    }
    this.providerIdsByRoot = roots;
    this.providers = models;
  }

  providerId(protocol: string, baseUrl: string): string | undefined {
    if (!isSupportedProtocol(protocol) || !baseUrl.trim().startsWith('https://')) { return undefined; }
    try {
      const root = providerEndpointRoot(protocolUrl(protocol, baseUrl, false));
      return this.providerIdsByRoot.get(root);
    } catch (_) {
      // An unfinished editor URL has no catalog match. The editor validates it before saving.
      return undefined;
    }
  }

  limits(protocol: string, baseUrl: string, id: string): ModelLimits | undefined {
    const provider = this.providerId(protocol, baseUrl);
    if (provider === undefined) { return undefined; }
    return this.providers.get(provider)?.get(protocol === 'gemini' ? id.replace(/^models\//, '') : id);
  }

  update(providerId: string, entries: ListedModel[]): void {
    if (!this.providers.has(providerId)) { throw new Error('Unknown model catalog provider'); }
    this.providers.set(providerId, this.index(entries));
  }

  private index(entries: ListedModel[]): Map<string, ModelLimits> {
    const models = new Map<string, ModelLimits>();
    for (const entry of entries) {
      if (entry.limits) { models.set(entry.id, entry.limits); }
    }
    return models;
  }
}

export const modelCatalog: ModelCatalog = new ModelCatalog();
