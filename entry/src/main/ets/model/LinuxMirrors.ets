import { t } from './I18n';

export type LinuxMirror = 'aliyun' | 'tencent' | 'official';
export const LINUX_MIRRORS: LinuxMirror[] = ['aliyun', 'tencent', 'official'];
export const DEFAULT_LINUX_MIRROR: LinuxMirror = 'aliyun';

export interface LinuxMirrorRoots {
  npm: string;
  pip: string;
  alpine: string;
}

export function linuxMirrorName(id: LinuxMirror): string {
  if (id === 'aliyun') { return t('阿里云'); }
  if (id === 'tencent') { return t('腾讯云'); }
  return t('官方源');
}
