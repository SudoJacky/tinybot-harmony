import { util } from '@kit.ArkTS';
import { t } from '../model/I18n';
import { LinuxPackageGraph } from '../model/LinuxPackageGraph';
import { LinuxPackageSnapshot } from '../model/LinuxPackages';
import { Cancellation } from './Cancellation';
import { readLinuxBytes } from './LinuxExchange';

const BLOCK: number = 512;
const WINDOW: number = 256 * 1024;
const MAX_METADATA: number = 8 * 1024 * 1024;

function corrupt(): Error { return new Error(t('依赖包不完整，请重新安装。')); }

function octal(header: Uint8Array, start: number, end: number): number {
  let value = 0;
  for (let i = start; i < end; i++) {
    const digit = header[i];
    if (!digit || digit === 32) { continue; }
    if (digit < 48 || digit > 55) { throw corrupt(); }
    value = value * 8 + digit - 48;
  }
  return value;
}

// Only inspect fixed metadata entries in the BusyBox tar produced by tinybot-pack.
// Never extract, follow a link or pass a name from this file to a filesystem API.
export async function readPackageGraph(fd: number, offset: number, snapshot: LinuxPackageSnapshot,
  npm: boolean, signal: Cancellation): Promise<LinuxPackageGraph> {
  const graph = new LinuxPackageGraph();
  const legacy: string[] = [];
  const decoder = util.TextDecoder.create('utf-8', { fatal: true });
  let window = new ArrayBuffer(0);
  let start = 0;
  let cursor = 0;
  let total = 0;
  let extended = false;
  while (cursor + BLOCK <= snapshot.bytes) {
    signal.check();
    if (cursor + BLOCK > start + window.byteLength) {
      start = cursor;
      window = new ArrayBuffer(Math.min(WINDOW, snapshot.bytes - cursor));
      await readLinuxBytes(fd, window, offset + cursor);
    }
    const bytes = new Uint8Array(window, cursor - start, BLOCK);
    if (bytes[0] === 0) { break; }
    let sum = 0;
    for (let i = 0; i < BLOCK; i++) { sum += i >= 148 && i < 156 ? 32 : bytes[i]; }
    if (sum !== octal(bytes, 148, 156)) { throw corrupt(); }
    const size = octal(bytes, 124, 136);
    const body = cursor + BLOCK;
    cursor = body + Math.ceil(size / BLOCK) * BLOCK;
    if (cursor > snapshot.bytes) { throw corrupt(); }
    const type = bytes[156];
    const skip = extended || bytes[345] !== 0;
    extended = type === 76 || type === 75 || type === 120; // Long name/link or PAX header.
    if (skip || (type !== 48 && type !== 0)) { continue; }
    if (bytes[0] !== (npm ? 110 : 112)) { continue; }
    // Both selected paths consist of ASCII only. Other filenames can contain arbitrary bytes.
    let path = '';
    for (let i = 0; i < 100 && bytes[i]; i++) { path += String.fromCharCode(bytes[i]); }
    const wheels = path === 'python/.tinybot-wheels.json';
    if (npm ? path !== 'node_modules/.package-lock.json' : !wheels && !/^python\/[^/]+\.dist-info\/METADATA$/.test(path)) { continue; }
    total += size;
    if (!size || total > MAX_METADATA) { throw new Error(t('依赖信息过大，无法显示依赖树。')); }
    let data: Uint8Array;
    if (body + size <= start + window.byteLength) {
      data = new Uint8Array(window, body - start, size);
    } else {
      const buffer = new ArrayBuffer(size);
      await readLinuxBytes(fd, buffer, offset + body);
      data = new Uint8Array(buffer);
    }
    signal.check();
    const text = decoder.decodeToString(data);
    if (npm) { graph.addLock(text); break; }
    if (wheels) { graph.addWheelIndex(text); legacy.length = 0; break; }
    legacy.push(text);
  }
  for (const header of legacy) { graph.addWheel(header); }
  signal.check();
  graph.finish(npm ? snapshot.npm : snapshot.pip, npm);
  return graph;
}
