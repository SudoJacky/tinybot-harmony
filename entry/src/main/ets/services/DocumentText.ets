import { t } from '../model/I18n';
import { pdfService } from '@kit.PDFKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { Cancellation } from './Cancellation';

// PDFKit is a separate system module. On HarmonyOS 6.0.0(20) it is not installed at all, so the
// pdfService namespace itself is undefined and no page API can be reached. Probing the namespace
// is the only reliable capability check: presence of the syscap does not mean the module exists.
let pdfModuleChecked = false;
let pdfModuleAvailable = false;

export function pdfTextAvailable(): boolean {
  if (!pdfModuleChecked) {
    pdfModuleChecked = true;
    try { pdfModuleAvailable = pdfService.PdfDocument !== undefined; } catch (_) { pdfModuleAvailable = false; }
  }
  return pdfModuleAvailable;
}

// Called before a PDF is read or an attachment is created, so the user sees the system
// requirement instead of an empty text copy or a failed import after the file was accepted.
export function assertPdfTextAvailable(): void {
  if (!pdfTextAvailable()) {
    throw new Error(t('此系统的 PDF 组件未提供文字提取。请把 PDF 页面截图作为图片发送，或改用 Office/文本文件。'));
  }
}

// pdfService.PdfPage.getTextContent() arrives with 6.1.0(23). On a system that has PDFKit but not
// that method, the graphics-object listing (5.0.0(12)) exposes the same text runs through
// TextObject.text, so extraction keeps working instead of returning an empty page.
function pageText(page: pdfService.PdfPage): string {
  if (deviceInfo.sdkApiVersion >= 23) { return page.getTextContent(); }
  const lines: string[] = [];
  for (const object of page.getGraphicsObjects()) {
    if (object.type !== pdfService.GraphicsObjectType.OBJECT_TEXT) { continue; }
    const text = (object as pdfService.TextObject).text;
    if (typeof text === 'string' && text.trim().length > 0) { lines.push(text); }
  }
  return lines.join('\n');
}

export async function pdfText(path: string, cancellation: Cancellation = new Cancellation(), forceOcr: boolean = false): Promise<string> {
  assertPdfTextAvailable();
  const ocrAvailable = canIUse('SystemCapability.AI.OCR.TextRecognition');
  if (forceOcr && !ocrAvailable) { throw new Error(t('此设备不支持强制 OCR。')); }
  const document = new pdfService.PdfDocument();
  try {
    const result = document.loadDocument(path);
    if (result !== pdfService.ParseResult.PARSE_SUCCESS) {
      throw new Error(t('PDF 打开失败（PDFKit 错误码 {0}）。', [result]));
    }
    const count = document.getPageCount();
    const sections: string[] = [];
    let hasText = false;
    let unavailable = '';
    for (let i = 0; i < count; i++) {
      cancellation.check();
      const page = document.getPage(i);
      try {
        const header = '\n[第 ' + (i + 1) + ' 页]\n';
        let content = forceOcr ? '' : pageText(page);
        if (!content.trim()) {
          if (!ocrAvailable) {
            const message = t('第 {0} 页没有文字层，此设备不支持文字识别。', [i + 1]);
            if (!unavailable) { unavailable = message; }
            sections.push(header + message);
            continue;
          }
          try {
            const ocr = await import('./PdfOcr');
            content = await ocr.recognizePage(page);
          } catch (error) {
            throw new Error(t('第 {0} 页文字识别失败：{1}', [i + 1, (error as Error).message]));
          }
          cancellation.check();
        }
        if (content.trim()) { hasText = true; }
        sections.push(header + content);
      } finally { page.release(); }
    }
    if (!hasText) { throw new Error(unavailable || t('PDF 没有可提取的文字，文字识别也未发现可读内容。')); }
    return sections.join('');
  } finally { document.releaseDocument(); }
}
