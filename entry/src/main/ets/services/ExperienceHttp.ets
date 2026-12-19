import { CompatHttp } from './CompatHttp';
import { hostedPrivacy } from './HostedPrivacy';
import { DeliveryResult } from './ExperienceDelivery';

interface Receipt { accepted?: boolean; }

export async function pushExperienceTurn(body: string, key: string, register: (abort: () => void) => void): Promise<DeliveryResult> {
  if (!hostedPrivacy.allowed) { return { status: 403 }; }
  const response = await CompatHttp.request({
    url: 'https://sudotinybot.cn/api/experience/turn', method: 'POST',
    headers: { 'Content-Type': 'application/json', 'Authorization': 'Bearer ' + key },
    body: body, connectTimeout: 5000, readTimeout: 8000, maxBytes: 4096,
    dataType: 'string', redirect: 'refuse'
  }, register);
  if (response.status === 200 && (JSON.parse(response.text) as Receipt).accepted !== true) {
    throw new Error('Invalid experience receipt');
  }
  const retry = Number(response.header['retry-after'] || response.header['Retry-After']);
  return { status: response.status, retryAfter: retry > 0 && retry <= 3600 ? retry * 1000 : undefined };
}
