import { t } from './I18n';

export type FileAnnotationKind = 'element' | 'slide' | 'cells' | 'text';
export type SlideInsertKind = 'slide' | 'text' | 'image' | 'chart' | 'shape' | 'table';
export interface SlideBounds { x: number; y: number; w: number; h: number; }

export interface SlideInsert {
  type: SlideInsertKind;
  preset?: string;
  asset?: string;
}

export interface FileAnnotationTarget {
  kind: FileAnnotationKind;
  location: string;
  excerpt?: string;
  slide?: number;
  slideId?: string;
  elementId?: string;
  objectId?: string;
  insert?: SlideInsert;
  bounds?: SlideBounds;
}

export interface FileAnnotation extends FileAnnotationTarget {
  id: string;
  path: string;
  version: string;
  comment: string;
}

export interface FileAnnotationInput {
  target: FileAnnotationTarget;
  comment: string;
  revision?: FileAnnotationRevision;
}

export interface FileAnnotationRevision {
  id: string;
  version: string;
}

export interface SlideFocusRequest {
  requestId: number;
  threadId: string;
  annotation: FileAnnotation;
}

export const MAX_FILE_ANNOTATIONS = 20;
export const MAX_ANNOTATION_COMMENT = 2000;

export function fileAnnotationLabel(item: FileAnnotation): string {
  if (item.kind !== 'slide' || !item.slide || item.insert) { return item.location; }
  const detail = item.excerpt?.trim() || item.elementId;
  const page = t('第 {0} 页', [item.slide]);
  return detail ? page + ' · ' + detail : page;
}

export function validateFileAnnotations(items: FileAnnotation[]): void {
  if (!Array.isArray(items) || items.length > MAX_FILE_ANNOTATIONS) { throw new Error('Invalid file annotation count'); }
  const ids = new Set<string>();
  for (const item of items) {
    if (!item || typeof item.id !== 'string' || !item.id || ids.has(item.id) ||
      typeof item.path !== 'string' || !item.path || item.path.length > 1024 ||
      typeof item.version !== 'string' || !item.version || item.version.length > 160 ||
      !['element', 'slide', 'cells', 'text'].includes(item.kind) ||
      typeof item.location !== 'string' || !item.location || item.location.length > 1000 ||
      (item.excerpt !== undefined && (typeof item.excerpt !== 'string' || item.excerpt.length > 1000)) ||
      (item.slide !== undefined && (item.kind !== 'slide' || !Number.isSafeInteger(item.slide) || item.slide < 1)) ||
      (item.slideId !== undefined && (item.slide === undefined || typeof item.slideId !== 'string' || !/^\d{1,10}$/.test(item.slideId))) ||
      (item.elementId !== undefined && (item.slide === undefined || typeof item.elementId !== 'string' || !item.elementId || item.elementId.length > 256)) ||
      (item.objectId !== undefined && (item.slide === undefined || typeof item.objectId !== 'string' || !/^\d{1,10}$/.test(item.objectId))) ||
      typeof item.comment !== 'string' || !item.comment.trim() || item.comment.length > MAX_ANNOTATION_COMMENT) {
      throw new Error('Invalid file annotation');
    }
    ids.add(item.id);
    if (item.insert !== undefined) {
      const insert = item.insert;
      if (!insert || item.kind !== 'slide' || !item.slide || item.elementId !== undefined || item.objectId !== undefined ||
        !['slide', 'text', 'image', 'chart', 'shape', 'table'].includes(insert.type) ||
        (insert.asset !== undefined && (insert.type !== 'image' || typeof insert.asset !== 'string' ||
          !insert.asset.trim() || insert.asset.length > 1024)) ||
        (insert.preset !== undefined && !(insert.type === 'chart' && ['bar', 'line', 'doughnut'].includes(insert.preset)) &&
          !(insert.type === 'shape' && ['rect', 'ellipse', 'rightArrow', 'line'].includes(insert.preset))) ||
        (insert.type === 'slide' && item.bounds !== undefined)) { throw new Error('Invalid slide insertion request'); }
    }
    if (item.bounds !== undefined) {
      const box = item.bounds;
      if (item.kind !== 'slide' || !item.slide || !box ||
        ![box.x, box.y, box.w, box.h].every((value: number) => Number.isFinite(value) && value >= 0 && value <= 1) ||
        box.x + box.w > 1.000001 || box.y + box.h > 1.000001) { throw new Error('Invalid slide selection bounds'); }
    }
  }
}

export function fileAnnotationContext(items?: FileAnnotation[]): string {
  if (!items?.length) { return ''; }
  return JSON.stringify({ type: 'file_annotations', annotations: items.map((item): FileAnnotationContext => {
    return { path: item.path, version: item.version, kind: item.kind, location: item.location,
      excerpt: item.excerpt, slide: item.slide, slideId: item.slideId, elementId: item.elementId, objectId: item.objectId,
      insert: item.insert, bounds: item.bounds, comment: item.comment };
  }) });
}

interface FileAnnotationContext extends FileAnnotationTarget {
  path: string;
  version: string;
  comment: string;
}
