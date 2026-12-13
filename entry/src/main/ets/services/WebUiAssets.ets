import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { inflateBytes } from './Inflate';

export interface WebChartAssets { script: string; font: string; }
export interface WebUiAssets { runtime: string; three: string; charts?: WebChartAssets; }

type WebScript = 'mermaid/mermaid.min.js' | 'interactive-web/three.bundle.js' | 'interactive-web/charts.js';

export async function bundledWebScript(context: common.Context, name: WebScript): Promise<ArrayBuffer> {
  const bytes = await context.resourceManager.getRawFileContent(name + '.gz');
  // The last four bytes of a single gzip member give the uncompressed size (ISIZE).
  const size = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength).getUint32(bytes.byteLength - 4, true);
  const buffer = bytes.buffer as ArrayBuffer;
  const data = bytes.byteLength === buffer.byteLength ? buffer : buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
  return inflateBytes(data, size, 'gzip');
}

// Several cards can mount in the same frame. Share the in-flight read and allow a failed read to retry.
function sharedAsset<T>(read: (context: common.Context) => Promise<T>): (context: common.Context) => Promise<T> {
  let pending: Promise<T> | undefined;
  return (context: common.Context): Promise<T> => {
    if (!pending) {
      pending = read(context).catch((error: Error) => { pending = undefined; throw error; });
    }
    return pending;
  };
}

function decode(bytes: Uint8Array): string {
  return new util.TextDecoder('utf-8', { fatal: true }).decodeToString(bytes);
}

const runtime = sharedAsset<string>(async (context) =>
  decode(await context.resourceManager.getRawFileContent('interactive-web/host.js')));
const three = sharedAsset<string>(async (context) =>
  decode(new Uint8Array(await bundledWebScript(context, 'interactive-web/three.bundle.js'))));
const charts = sharedAsset<WebChartAssets>(async (context) => {
  const files = await Promise.all([
    bundledWebScript(context, 'interactive-web/charts.js'),
    context.resourceManager.getRawFileContent('interactive-web/inter-latin.woff2')
  ]);
  return { script: decode(new Uint8Array(files[0])), font: new util.Base64Helper().encodeToStringSync(files[1]) };
});

export async function webUiAssets(context: common.Context, library: string): Promise<WebUiAssets> {
  const assets = await Promise.all([
    runtime(context), library === 'three' ? three(context) : '', library === 'charts' ? charts(context) : undefined
  ]);
  return { runtime: assets[0], three: assets[1], charts: assets[2] };
}
