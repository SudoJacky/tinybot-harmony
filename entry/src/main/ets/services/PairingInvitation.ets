import { util } from '@kit.ArkTS';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { GroupDevice } from '../model/DeviceCollaboration';
import { t } from '../model/I18n';
import { validDeviceKey } from './LanCollaborationCrypto';
import { privateLanAddress } from './LanAddress';

export interface PairingInvitation { group: string; address: string; ticket: string; identity: string; }
interface LegacyInvitation { group: string; device: GroupDevice; ticket: string; }

const PREFIX = 'TB3:';
const LEGACY_PREFIX = 'tinybot-device:2:';
// RFC 9285 uses the QR alphanumeric alphabet. Each pair of bytes uses three characters.
const ALPHABET = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ $%*+-./:';
const BYTE_COUNT = 68;
const ENCODED_LENGTH = BYTE_COUNT / 2 * 3;

function hex(bytes: Uint8Array): string {
  return Array.from(bytes).map((value) => value.toString(16).padStart(2, '0')).join('');
}

function writeHex(target: Uint8Array, offset: number, value: string): void {
  for (let i = 0; i < value.length; i += 2) { target[offset + i / 2] = parseInt(value.slice(i, i + 2), 16); }
}

function invalid(): Error { return new Error(t('无效的设备组二维码。')); }

export async function pairingPin(key: string): Promise<string> {
  const hash = cryptoFramework.createMd('SHA256');
  // Pin the same public key representation that the encrypted handshake uses.
  await hash.update({ data: new util.TextEncoder().encodeInto(key) });
  return hex((await hash.digest()).data.slice(0, 16));
}

export function encodePairingInvitation(value: PairingInvitation): string {
  if (!privateLanAddress(value.address) || !/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/.test(value.group) ||
    !/^[0-9a-f]{32}$/.test(value.identity) || !/^[0-9a-f]{64}$/.test(value.ticket)) { throw invalid(); }
  const bytes = new Uint8Array(BYTE_COUNT);
  bytes.set(value.address.split('.').map((part) => Number(part)));
  writeHex(bytes, 4, value.group.replace(/-/g, ''));
  writeHex(bytes, 20, value.identity);
  writeHex(bytes, 36, value.ticket);
  let result = PREFIX;
  for (let i = 0; i < bytes.length; i += 2) {
    const pair = bytes[i] * 256 + bytes[i + 1];
    result += ALPHABET.charAt(pair % 45) + ALPHABET.charAt(Math.floor(pair / 45) % 45) + ALPHABET.charAt(Math.floor(pair / 2025));
  }
  return result;
}

export function decodePairingInvitation(text: string): PairingInvitation {
  if (text.startsWith(LEGACY_PREFIX) && text.length <= 1024) {
    let legacy: LegacyInvitation;
    try { legacy = JSON.parse(text.slice(LEGACY_PREFIX.length)) as LegacyInvitation; }
    catch (_) { throw invalid(); }
    if (!legacy?.device || !validDeviceKey(legacy.device.key) ||
      typeof legacy.device.name !== 'string' || !legacy.device.name.trim() || legacy.device.name.length > 100 ||
      !privateLanAddress(legacy.device.address) || typeof legacy.group !== 'string' || !/^[0-9a-f-]{36}$/.test(legacy.group) ||
      typeof legacy.ticket !== 'string' || !/^[a-f0-9]{64}$/.test(legacy.ticket)) { throw invalid(); }
    return { group: legacy.group, address: legacy.device.address, ticket: legacy.ticket, identity: legacy.device.key };
  }
  if (!text.startsWith(PREFIX) || text.length !== PREFIX.length + ENCODED_LENGTH) { throw invalid(); }
  const bytes = new Uint8Array(BYTE_COUNT);
  for (let i = PREFIX.length, offset = 0; i < text.length; i += 3, offset += 2) {
    const low = ALPHABET.indexOf(text.charAt(i));
    const mid = ALPHABET.indexOf(text.charAt(i + 1));
    const high = ALPHABET.indexOf(text.charAt(i + 2));
    const pair = low + mid * 45 + high * 2025;
    if (low < 0 || mid < 0 || high < 0 || pair > 65535) { throw invalid(); }
    bytes[offset] = Math.floor(pair / 256); bytes[offset + 1] = pair % 256;
  }
  const address = Array.from(bytes.slice(0, 4)).join('.');
  if (!privateLanAddress(address)) { throw invalid(); }
  const group = hex(bytes.slice(4, 20));
  return { group: [group.slice(0, 8), group.slice(8, 12), group.slice(12, 16), group.slice(16, 20), group.slice(20)].join('-'),
    address, identity: hex(bytes.slice(20, 36)), ticket: hex(bytes.slice(36)) };
}
