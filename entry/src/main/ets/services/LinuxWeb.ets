import { t } from '../model/I18n';
import { defaultLanNetwork, privateLanAddress } from './LanAddress';

export const WEB_LOOPBACK: string = '127.0.0.1';

export interface LinuxWebOptions {
  readonly address: string;
  readonly netId?: number;
  readonly hostPort: number;
  readonly guestPort: number;
}

export function webUrl(options: LinuxWebOptions): string {
  return 'http://' + options.address + ':' + options.hostPort + '/';
}

function validPort(value: number): boolean {
  return Number.isInteger(value) && value >= 1024 && value <= 65535;
}

export function validWebPort(text: string): boolean {
  return /^[1-9]\d{3,4}$/.test(text) && validPort(Number(text));
}

// HMP has a text-based command parser. Only canonical, typed numbers and IPv4
// literals may cross this boundary, even if a future caller bypasses the UI.
export function validateWebOptions(options: LinuxWebOptions): void {
  if (!validPort(options.guestPort) || !validPort(options.hostPort)) {
    throw new Error(t('端口必须是 1024 到 65535 之间的整数。'));
  }
  const host = options.address;
  if (host !== WEB_LOOPBACK && (!Number.isInteger(options.netId) || (options.netId ?? 0) <= 0 ||
    !privateLanAddress(host) || host.split('.').some((part) => String(Number(part)) !== part))) {
    throw new Error(t('请选择可用的局域网地址。'));
  }
}

export function localWebOptions(host: string, guest: string): LinuxWebOptions {
  if (!validWebPort(host) || !validWebPort(guest)) {
    throw new Error(t('端口必须是 1024 到 65535 之间的整数。'));
  }
  return { address: WEB_LOOPBACK, hostPort: Number(host), guestPort: Number(guest) };
}

export async function webOptions(host: string, guest: string, lan: boolean): Promise<LinuxWebOptions> {
  const local = localWebOptions(host, guest);
  if (!lan) { return local; }
  const network = await defaultLanNetwork();
  const options: LinuxWebOptions = {
    address: network?.address ?? '', netId: network?.netId,
    hostPort: local.hostPort, guestPort: local.guestPort
  };
  validateWebOptions(options);
  return options;
}

export async function verifyWebAddress(options: LinuxWebOptions): Promise<void> {
  validateWebOptions(options);
  if (options.address === WEB_LOOPBACK) { return; }
  // Two different Wi-Fi networks can assign the same private address.
  const network = await defaultLanNetwork();
  if (network?.netId !== options.netId || network?.address !== options.address) {
    throw new Error(t('局域网已变化，请重新启动 Web 应用。'));
  }
}
