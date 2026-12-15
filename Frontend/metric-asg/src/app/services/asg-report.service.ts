import { Injectable } from '@angular/core';
import { Observable } from 'rxjs';

import { EvaluationService } from './evaluation.service';

@Injectable({
    providedIn: 'root'
})
export class AsgReportService {

    constructor(
        private evaluationService: EvaluationService
    ) { }

    downloadPdf(evaluationId: number): Observable<Blob> {
        return this.evaluationService.downloadCorporateReport(
            evaluationId
        );
    }
}