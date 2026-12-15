import { connection } from '@kit.NetworkKit';

export function privateLanAddress(address: string): boolean {
  if (typeof address !== 'string' || !/^\d{1,3}(?:\.\d{1,3}){3}$/.test(address)) { return false; }
  const parts = address.split('.').map((part) => Number(part));
  if (parts.length !== 4 || parts.some((part) => !Number.isInteger(part) || part < 0 || part > 255)) { return false; }
  return parts[0] === 10 || (parts[0] === 192 && parts[1] === 168) || (parts[0] === 172 && parts[1] >= 16 && parts[1] <= 31);
}

export async function defaultLanAddress(): Promise<string> {
  const net = await connection.getDefaultNet();
  if (net.netId <= 0) { return ''; }
  const caps = await connection.getNetCapabilities(net);
  if (!caps.bearerTypes.includes(connection.NetBearType.BEARER_WIFI) &&
    !caps.bearerTypes.includes(connection.NetBearType.BEARER_ETHERNET)) { return ''; }
  const properties = await connection.getConnectionProperties(net);
  return properties.linkAddresses.find(item => privateLanAddress(item.address.address))?.address.address || '';
}
