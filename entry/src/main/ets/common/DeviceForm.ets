import { deviceInfo } from '@kit.BasicServicesKit';

export const IS_PC: boolean = deviceInfo.deviceType === '2in1';
export const IS_TABLET: boolean = deviceInfo.deviceType === 'tablet';
export const WORKBENCH_HEADER_HEIGHT: number = 48;

export function deviceFormIcon(form: string | undefined): Resource {
  if (form === 'phone') { return $r('sys.symbol.phone_1'); }
  if (form === 'tablet') { return $r('sys.symbol.pad'); }
  if (form === '2in1') { return $r('sys.symbol.matebook'); }
  return $r('sys.symbol.connection');
}

export function localDeviceIcon(): Resource { return deviceFormIcon(deviceInfo.deviceType); }
