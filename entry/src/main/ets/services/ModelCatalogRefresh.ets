import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { modelCatalog, modelCatalogEntries } from '../model/ModelCatalog';
import { Diagnostics } from '../model/Diagnostics';
import { CompatHttp } from './CompatHttp';
import { hostedPrivacy } from './HostedPrivacy';

const CATALOG_URL: string = 'https://models.dev/experimental/v2.0/providers/';
const REFRESH_INTERVAL: number = 24 * 60 * 60 * 1000;
const RETRY_INTERVAL: number = 15 * 60 * 1000;
const MAX_SHARD_BYTES: number = 2 * 1024 * 1024;
interface CachedShard { fetchedAt: number; data: Object; }

let bundled: Promise<void> | undefined;
const pending = new Map<string, Promise<boolean>>();
const nextFetch = new Map<string, number>();

export function initializeModelCatalog(context: common.Context): Promise<void> {
  if (!bundled) {
    bundled = context.resourceManager.getRawFileContent('model-catalog.json').then((data: Uint8Array) => {
      modelCatalog.loadBundled(util.TextDecoder.create('utf-8').decodeToString(data));
    }).catch((error: Error) => {
      Diagnostics.log('error', 'model-catalog', 'bundled_catalog_failed', undefined, error);
    });
  }
  return bundled;
}

export async function refreshModelCatalog(context: common.Context, protocol: string, baseUrl: string): Promise<boolean> {
  await initializeModelCatalog(context);
  const provider = modelCatalog.providerId(protocol, baseUrl);
  if (!provider) { return false; }
  const running = pending.get(provider);
  if (running) { return running; }
  if ((nextFetch.get(provider) ?? 0) > Date.now()) { return false; }
  const refresh = loadProvider(context.cacheDir, provider);
  pending.set(provider, refresh);
  try { return await refresh; }
  finally { pending.delete(provider); }
}

async function loadProvider(cacheDir: string, provider: string): Promise<boolean> {
  const path = cacheDir + '/models-dev-' + provider + '.json';
  let loaded = false;
  if (!nextFetch.has(provider)) {
    try {
      if (await fs.access(path)) {
        if ((await fs.stat(path)).size > MAX_SHARD_BYTES + 1024) { throw new Error('Model catalog cache exceeds size limit'); }
        const cache = JSON.parse(await fs.readText(path)) as CachedShard;
        if (!Number.isSafeInteger(cache.fetchedAt) || cache.fetchedAt <= 0) { throw new Error('Invalid model catalog timestamp'); }
        modelCatalog.update(provider, modelCatalogEntries(cache.data, provider));
        loaded = true;
        if (cache.fetchedAt <= Date.now() && Date.now() - cache.fetchedAt < REFRESH_INTERVAL) {
          nextFetch.set(provider, cache.fetchedAt + REFRESH_INTERVAL);
          return true;
        }
      }
    } catch (error) {
      Diagnostics.log('warn', 'model-catalog', 'cache_read_failed', { providerId: provider }, error as Error);
    }
  }
  if (!hostedPrivacy.allowed) { return loaded; }
  let status = 0;
  try {
    // The fixed public URL receives the catalog provider ID only.
    const response = await CompatHttp.request({ url: CATALOG_URL + provider + '.json', method: 'GET',
      headers: { 'Accept': 'application/json' }, connectTimeout: 5000, readTimeout: 5000,
      maxBytes: MAX_SHARD_BYTES, dataType: 'string', redirect: 'refuse' });
    status = response.status;
    if (status !== 200) { throw new Error('Models.dev HTTP ' + status); }
    const data = JSON.parse(response.text) as Object;
    modelCatalog.update(provider, modelCatalogEntries(data, provider));
    loaded = true;
    const now = Date.now();
    nextFetch.set(provider, now + REFRESH_INTERVAL);
    try { await saveCache(path, JSON.stringify({ fetchedAt: now, data: data } as CachedShard)); }
    catch (error) { Diagnostics.log('warn', 'model-catalog', 'cache_write_failed', { providerId: provider }, error as Error); }
  } catch (error) {
    nextFetch.set(provider, Date.now() + RETRY_INTERVAL);
    Diagnostics.log('warn', 'model-catalog', 'refresh_failed', { providerId: provider, http: status }, error as Error);
  }
  return loaded;
}

async function saveCache(path: string, text: string): Promise<void> {
  const temporary = path + '.tmp';
  const file = await fs.open(temporary, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
  try { await fs.write(file.fd, text); }
  finally { await fs.close(file); }
  await fs.rename(temporary, path);
}
