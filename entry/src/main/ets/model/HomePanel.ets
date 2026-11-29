import { jsonPointer } from './PanelTransform';

export type BoardWidgetSize = '2*2' | '2*4' | '4*4';

export function boardWidgetWidth(size: BoardWidgetSize): number { return size === '2*2' ? 172 : 368; }
// Grid rows include space between launcher items, so a four-row form can be taller than it is wide.
export function boardWidgetHeight(size: BoardWidgetSize, width: number = 0, height: number = 0): number {
  if (width > 0 && height > 0 && Number.isFinite(width) && Number.isFinite(height)) {
    return Math.round(boardWidgetWidth(size) * height / width);
  }
  return size === '4*4' ? 388 : 172;
}

export interface DesktopField { label: string; path: string; suffix?: string; }

export function desktopLines(fields: DesktopField[], data: Object): string[] {
  if (!Array.isArray(fields) || fields.length < 1 || fields.length > 3) {
    throw new Error('desktop must declare one to three display fields');
  }
  return fields.map((field: DesktopField) => {
    if (!field || Object.keys(field).some((key: string) => !['label', 'path', 'suffix'].includes(key)) ||
      typeof field.label !== 'string' || !field.label.trim() || field.label.length > 32 ||
      typeof field.path !== 'string' || field.path.length > 256 ||
      (field.suffix !== undefined && (typeof field.suffix !== 'string' || field.suffix.length > 16))) {
      throw new Error('Invalid desktop display field');
    }
    const value = jsonPointer(data, field.path);
    if (value !== null && !['number', 'string', 'boolean'].includes(typeof value)) {
      throw new Error('Desktop field must select a scalar at ' + field.path);
    }
    return field.label + '  ' + (value === null ? '—' : String(value).slice(0, 100) + (field.suffix || ''));
  });
}
