import { util } from '@kit.ArkTS';
import { NativeSkillPackages } from './NativeSkillPackages';
import { t } from '../model/I18n';
import { ToolFailure, toolHttpFailure } from '../model/ToolFailure';
import { Cancellation, RunCancelledError } from './Cancellation';
import { SkillHub } from './SkillHub';
import { NativeWebTransport } from './NativeWebTransport';

function checkOrigin(address: string, file: boolean): void {
  if (address.startsWith('https://api.skillhub.cn/api/')) { return; }
  if (file && /^https:\/\/skillhub-\d+\.cos\.[a-z0-9-]+\.myqcloud\.com\//i.test(address)) { return; }
  throw new Error(t('SkillHub 返回了不受信任的下载地址。'));
}

function waitForRetry(signal: Cancellation, delay: number): Promise<void> {
  signal.check();
  return new Promise<void>((resolve, reject) => {
    const timer = setTimeout(() => { remove(); resolve(); }, delay);
    const remove = signal.onCancel(() => { clearTimeout(timer); reject(new RunCancelledError()); });
  });
}

export function nativeSkillHub(filesDir: string): SkillHub {
  const transport = new NativeWebTransport();
  const fetch = async (path: string, signal: Cancellation, limit: number, allowStorage: boolean): Promise<ArrayBuffer> => {
    const url = 'https://api.skillhub.cn/api/' + path;
    for (let attempt = 0; ; attempt++) {
      try {
        const response = await transport.getBytes(url, signal, limit, (address) => checkOrigin(address, allowStorage));
        return response.bytes;
      } catch (error) {
        signal.check();
        const failure = error as ToolFailure;
        const status = failure.details?.httpStatus || 0;
        if (failure.code === 'TIMEOUT') {
          throw new ToolFailure('TIMEOUT', t('SkillHub 响应超时，请重试。'), 'check_connection');
        }
        if (attempt < 2 && (status === 429 || status >= 500)) {
          await waitForRetry(signal, 600 * (1 << attempt));
          continue;
        }
        if (status) {
          const message = status === 429 ? t('SkillHub 请求频繁，请稍后再试。') : t('SkillHub 请求失败（HTTP {0}）。', [status]);
          throw toolHttpFailure(status, message, 'skillhub');
        }
        throw error as Error;
      }
    }
  };
  return new SkillHub(async (path: string, signal: Cancellation): Promise<string> => {
    const bytes = await fetch(path, signal, 4 * 1024 * 1024, false);
    try { return new util.TextDecoder('utf-8', { fatal: true }).decodeToString(new Uint8Array(bytes)); }
    catch (_) { throw new Error(t('SkillHub 返回的数据格式不正确。')); }
  }, new NativeSkillPackages(filesDir, fetch));
}
