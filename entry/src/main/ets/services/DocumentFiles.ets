import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { copyOpenFileBytes } from './FileBytes';
import { readUtf8File } from './TextFiles';
import { Cancellation } from './Cancellation';

export function isDocumentPath(path: string): boolean { return /\.(pdf|docx|xlsx|pptx)$/i.test(path); }

export async function readDocumentFile(fd: number, path: string, temporaryDir: string, cancellation: Cancellation, forceOcr?: boolean): Promise<string> {
  cancellation.check();
  if (!isDocumentPath(path)) { return readUtf8File(fd, cancellation); }
  if (!/\.pdf$/i.test(path)) {
    const office = await import('./OfficeText');
    return office.officeText(fd, cancellation);
  }
  // PDFKit may be absent on API 20. Only PDF reads should load it.
  const documentText = await import('./DocumentText');
  cancellation.check();
  // PDFKit takes a path, so use a private snapshot even for a shared-folder URI.
  const temporary = temporaryDir + '/.tinybot-pdf-' + util.generateRandomUUID() + '.pdf';
  try { await copyOpenFileBytes(fd, temporary); cancellation.check(); return await documentText.pdfText(temporary, cancellation, forceOcr); }
  finally { if (await fs.access(temporary)) { await fs.unlink(temporary); } }
}
