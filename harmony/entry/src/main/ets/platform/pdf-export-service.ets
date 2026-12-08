import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileUri } from '@kit.CoreFileKit';
import { pdfService } from '@kit.PDFKit';
import { t } from '../i18n/harmony-i18n';
import { buildI18nParams } from '../state/SettingsState';
import {
  PdfExportRequest,
  PdfExportResult,
  PdfExportService,
  ShareKitService
} from './contracts';

const PAGE_WIDTH_PT = 595;
const PAGE_HEIGHT_PT = 842;
const MARGIN_X = 44;
const MARGIN_TOP = 786;
const MARGIN_BOTTOM = 54;
const MAX_CHARS_PER_LINE = 64;

export class HarmonyPdfExportService implements PdfExportService {
  private context: common.UIAbilityContext | null = null;
  private readonly shareService: ShareKitService;

  constructor(shareService: ShareKitService) {
    this.shareService = shareService;
  }

  setContext(context: common.UIAbilityContext): void {
    this.context = context;
  }

  async exportReportToPdf(request: PdfExportRequest): Promise<PdfExportResult> {
    if (!this.context) {
      return {
        ok: false,
        filePath: '',
        fileUri: '',
        pageCount: 0,
        message: t('platform.pdf.notInitialized')
      };
    }

    const doc = new pdfService.PdfDocument();
    try {
      const created = doc.createDocument(PAGE_WIDTH_PT, PAGE_HEIGHT_PT);
      if (!created) {
        return {
          ok: false,
          filePath: '',
          fileUri: '',
          pageCount: 0,
          message: t('platform.pdf.createFailed')
        };
      }

      let pageIndex = 0;
      let page = doc.getPage(pageIndex);
      let cursorY = MARGIN_TOP;

      const titleStyle = new pdfService.TextStyle();
      titleStyle.textSize = 18;
      titleStyle.textColor = 0x111111;

      const subtitleStyle = new pdfService.TextStyle();
      subtitleStyle.textSize = 11;
      subtitleStyle.textColor = 0x666666;

      const headingStyle = new pdfService.TextStyle();
      headingStyle.textSize = 13;
      headingStyle.textColor = 0x1F2937;

      const bodyStyle = new pdfService.TextStyle();
      bodyStyle.textSize = 10;
      bodyStyle.textColor = 0x333333;

      const writeLine = (line: string, style: pdfService.TextStyle, lineHeight: number): void => {
        if (cursorY < MARGIN_BOTTOM) {
          pageIndex += 1;
          page = doc.insertBlankPage(pageIndex, PAGE_WIDTH_PT, PAGE_HEIGHT_PT);
          cursorY = MARGIN_TOP;
        }
        page.addTextObject(line, MARGIN_X, cursorY, style);
        cursorY -= lineHeight;
      };

      const titleLines = wrapText(request.title || t('platform.pdf.defaultTitle'), 38);
      for (let i = 0; i < titleLines.length; i++) {
        writeLine(titleLines[i], titleStyle, 24);
      }
      if (request.subtitle && request.subtitle.trim().length > 0) {
        writeLine(request.subtitle.trim(), subtitleStyle, 18);
      }
      cursorY -= 8;

      for (let s = 0; s < request.sections.length; s++) {
        const section = request.sections[s];
        if (section.heading.trim().length > 0) {
          cursorY -= 6;
          const headingLines = wrapText(section.heading.trim(), 48);
          for (let h = 0; h < headingLines.length; h++) {
            writeLine(headingLines[h], headingStyle, 18);
          }
        }
        const bodyLines = wrapText(section.body, MAX_CHARS_PER_LINE);
        for (let b = 0; b < bodyLines.length; b++) {
          writeLine(bodyLines[b], bodyStyle, 15);
        }
        cursorY -= 6;
      }

      const safeBaseName = sanitizeFileName(request.fileName || request.title || 'orca-report');
      const finalName = safeBaseName.endsWith('.pdf') ? safeBaseName : `${safeBaseName}.pdf`;
      const targetPath = `${this.context.filesDir}/${finalName}`;
      const saved = doc.saveDocument(targetPath);
      const pageCount = Math.max(1, doc.getPageCount());
      if (!saved) {
        return {
          ok: false,
          filePath: '',
          fileUri: '',
          pageCount: 0,
          message: t('platform.pdf.saveFailed')
        };
      }
      const uri = fileUri.getUriFromPath(targetPath);
      return {
        ok: true,
        filePath: targetPath,
        fileUri: uri,
        pageCount,
        message: t('platform.pdf.generated')
      };
    } catch (err) {
      const error = err as BusinessError;
      return {
        ok: false,
        filePath: '',
        fileUri: '',
        pageCount: 0,
        message: error.message || t('platform.pdf.exportFailed')
      };
    } finally {
      try {
        doc.releaseDocument();
      } catch {
        // ignore cleanup error
      }
    }
  }

  async exportAndSharePdf(request: PdfExportRequest): Promise<PdfExportResult> {
    const exported = await this.exportReportToPdf(request);
    if (!exported.ok) {
      return exported;
    }
    const shared = await this.shareService.shareFile({
      title: request.title || t('platform.pdf.defaultShareTitle'),
      fileUri: exported.fileUri,
      mimeType: 'application/pdf',
      description: request.subtitle || ''
    });
    if (!shared.ok) {
      return {
        ok: exported.ok,
        filePath: exported.filePath,
        fileUri: exported.fileUri,
        pageCount: exported.pageCount,
        message: t('platform.pdf.savedShareIncomplete', buildI18nParams('detail', shared.message))
      };
    }
    return exported;
  }
}

function wrapText(text: string, maxChars: number): string[] {
  const result: string[] = [];
  const paragraphs = text.replace(/\r\n/g, '\n').split('\n');
  for (let p = 0; p < paragraphs.length; p++) {
    const line = paragraphs[p];
    if (line.length === 0) {
      result.push(' ');
      continue;
    }
    let start = 0;
    while (start < line.length) {
      result.push(line.slice(start, start + maxChars));
      start += maxChars;
    }
  }
  return result;
}

function sanitizeFileName(raw: string): string {
  const cleaned = raw.replace(/[^a-zA-Z0-9._\u4e00-\u9fa5-]/g, '_').replace(/_+/g, '_').trim();
  return cleaned.length > 0 ? cleaned.slice(0, 64) : `orca-report-${Date.now()}`;
}
