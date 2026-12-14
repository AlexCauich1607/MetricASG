import {
  Injectable,
  InjectionToken,
  inject
} from '@angular/core';

import type html2canvas from 'html2canvas';
import type { jsPDF } from 'jspdf';

export const ASG_PDF_CAPTURE =
  new InjectionToken<typeof html2canvas>(
    'ASG_PDF_CAPTURE'
  );

export const ASG_PDF_DOCUMENT_FACTORY =
  new InjectionToken<() => jsPDF>(
    'ASG_PDF_DOCUMENT_FACTORY'
  );

@Injectable({
  providedIn: 'root'
})
export class AsgPdfService {

  private readonly capture =
    inject(ASG_PDF_CAPTURE, { optional: true });

  private readonly createDocument =
    inject(ASG_PDF_DOCUMENT_FACTORY, { optional: true });

  private async resolveCapture(): Promise<typeof html2canvas> {
    if (this.capture) {
      return this.capture;
    }

    const module = await import('html2canvas');
    return module.default;
  }

  private async createPdfDocument(): Promise<jsPDF> {
    if (this.createDocument) {
      return this.createDocument();
    }

    const { jsPDF: JsPdfConstructor } = await import('jspdf');
    return new JsPdfConstructor({
      orientation: 'portrait',
      unit: 'mm',
      format: 'a4',
      compress: true
    });
  }

  async generatePdf(
    pages: HTMLElement[],
    filename: string,
    shouldContinue: () => boolean = () => true
  ): Promise<void> {

    if (!shouldContinue()) {
      return;
    }

    if (pages.length === 0) {
      throw new Error(
        'El reporte no contiene páginas para exportar.'
      );
    }

    const [captureFn, pdf] =
      this.capture && this.createDocument
        ? [this.capture, this.createDocument()] as const
        : await Promise.all([
            this.resolveCapture(),
            this.createPdfDocument()
          ]);

    if (!shouldContinue()) {
      return;
    }

    const pageWidth =
      pdf.internal.pageSize.getWidth();

    const pageHeight =
      pdf.internal.pageSize.getHeight();

    for (const [index, page] of pages.entries()) {

      if (!shouldContinue()) {
        return;
      }

      const canvas = await captureFn(page, {
        scale: 2,
        backgroundColor: '#ffffff',
        useCORS: true
      });

      if (!shouldContinue()) {
        return;
      }

      if (index > 0) {
        pdf.addPage();
      }

      pdf.addImage(
        canvas.toDataURL('image/png'),
        'PNG',
        0,
        0,
        pageWidth,
        pageHeight,
        undefined,
        'FAST'
      );
    }

    if (!shouldContinue()) {
      return;
    }

    pdf.save(filename);
  }
}