import { TestBed } from '@angular/core/testing';
import { of } from 'rxjs';

import { AsgReportService } from './asg-report.service';
import { EvaluationService } from './evaluation.service';

describe('AsgReportService', () => {
  let service: AsgReportService;
  let evaluationService: jasmine.SpyObj<EvaluationService>;

  beforeEach(() => {
    evaluationService = jasmine.createSpyObj(
      'EvaluationService',
      ['downloadCorporateReport']
    );

    TestBed.configureTestingModule({
      providers: [
        AsgReportService,
        {
          provide: EvaluationService,
          useValue: evaluationService
        }
      ]
    });

    service = TestBed.inject(AsgReportService);
  });

  it('should delegate PDF download to EvaluationService.downloadCorporateReport', () => {
    const pdf = new Blob(['%PDF-1.7'], { type: 'application/pdf' });
    evaluationService.downloadCorporateReport.and.returnValue(of(pdf));

    let received: Blob | undefined;
    service.downloadPdf(20).subscribe(value => (received = value));

    expect(received).toBe(pdf);
    expect(evaluationService.downloadCorporateReport).toHaveBeenCalledOnceWith(20);
  });
});
