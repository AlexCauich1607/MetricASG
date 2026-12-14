import { TestBed } from '@angular/core/testing';
import { AsgPdfService } from './asg-pdf.service';

describe('AsgPdfService real browser integration', () => {

  it('should generate a real PDF using dynamically imported libraries',
    async () => {

      TestBed.configureTestingModule({});

      const service = TestBed.inject(AsgPdfService);

      const page = document.createElement('div');

      page.style.width = '320px';
      page.style.height = '180px';
      page.style.backgroundColor = '#ffffff';
      page.style.color = '#000000';
      page.style.padding = '12px';
      page.style.fontFamily = 'Arial, sans-serif';

      page.textContent = 'MetricASG synthetic PDF integration test';

      document.body.appendChild(page);

      let generatedBlob: Blob | undefined;

      const createUrl = URL.createObjectURL.bind(URL);

      spyOn(URL, 'createObjectURL').and.callFake(
        (object: Blob | MediaSource): string => {

          if (
            object instanceof Blob &&
            object.type === 'application/pdf'
          ) {
            generatedBlob = object;
          }

          return createUrl(object);
        }
      );

      const dispatchedDownloads: string[] = [];

      const originalDispatch =
        HTMLAnchorElement.prototype.dispatchEvent;

      spyOn(
        HTMLAnchorElement.prototype,
        'dispatchEvent'
      ).and.callFake(function (
        this: HTMLAnchorElement,
        event: Event
      ): boolean {

        if (
          event.type === 'click' &&
          this.download === 'hu075-synthetic.pdf'
        ) {
          dispatchedDownloads.push(this.download);
          return true;
        }

        return originalDispatch.call(this, event);
      });

      const originalClick =
        HTMLAnchorElement.prototype.click;

      spyOn(
        HTMLAnchorElement.prototype,
        'click'
      ).and.callFake(function (
        this: HTMLAnchorElement
      ): void {

        if (this.download === 'hu075-synthetic.pdf') {
          dispatchedDownloads.push(this.download);
          return;
        }

        originalClick.call(this);
      });

      try {

        await service.generatePdf(
          [page],
          'hu075-synthetic.pdf'
        );

        // FileSaver can dispatch the download asynchronously.
        for (
          let i = 0;
          i < 100 && dispatchedDownloads.length === 0;
          i++
        ) {
          await new Promise<void>(
            resolve => setTimeout(resolve, 25)
          );
        }

        expect(generatedBlob).toBeDefined();
        expect(dispatchedDownloads).toContain(
          'hu075-synthetic.pdf'
        );

        if (!generatedBlob) {
          throw new Error('No PDF blob was generated.');
        }

        expect(generatedBlob.type).toBe('application/pdf');
        expect(generatedBlob.size).toBeGreaterThan(1000);

        const header = await generatedBlob
          .slice(0, 8)
          .text();

        const trailer = await generatedBlob
          .slice(-128)
          .text();

        expect(header).toMatch(/^%PDF-/);
        expect(trailer).toContain('%%EOF');

        console.info(
          '[HU075-PDF-REAL]',
          JSON.stringify({
            mime: generatedBlob.type,
            bytes: generatedBlob.size,
            header,
            eof: trailer.includes('%%EOF'),
            filename: dispatchedDownloads[0],
            realLibraries: true
          })
        );

      } finally {

        page.remove();

      }

    }, 60000);

});