import { HttpClient } from '@angular/common/http';
import { Injectable } from '@angular/core';
import { apiUrl } from '../core/config/api-origin';
import { Evaluation } from '../models/evaluation';
import { BaseService } from './base.service';
import { EvaluationStructure } from '../models/evaluation_structure';
import { Observable, throwError } from 'rxjs';
import { EvaluationSubmitPayload } from '../models/evaluation_submit';
import { ResultEvaluation } from '../models/evaluation_result';
import { EvaluationHistory } from '../models/history_evaluations';
import { EvaluationDraft } from '../models/evaluation_draft';
import { EvaluationDraftResponse } from '../models/evaluation_draft_response';
import { EvaluationComparison } from '../models/evaluation_comparison';
import { EvaluationDashboard } from '../models/evaluation_dashboard';
import { CompanyContextService } from './company-context.service';
import { AIExplanationResponse } from '../models/ai_explanation';

@Injectable({
  providedIn: 'root'
})
export class EvaluationService extends BaseService<Evaluation> {
  endpoint = 'evaluations';
  constructor(
    http: HttpClient,
    private companyContext: CompanyContextService
  ) {
    super(http, 'evaluations');
  }
  getEvaluation(): Observable<EvaluationStructure> {
    return this.http.get<EvaluationStructure>(apiUrl(`/api/${this.endpoint}/structure/all`));
  }
  saveDraft(
    payload: EvaluationSubmitPayload
  ): Observable<EvaluationDraftResponse> {
    const companyId = this.companyContext.selectedCompanyId();

    if (companyId === null) {
      return throwError(
        () => new Error('No hay una empresa seleccionada.')
      );
    }

    return this.http.post<EvaluationDraftResponse>(
      apiUrl('/api/evaluations/draft'),
      {
        ...payload,
        company_id: companyId
      }
    );
  }


  getDraft(): Observable<EvaluationDraft | null> {
    const companyId = this.companyContext.selectedCompanyId();

    if (companyId === null) {
      return throwError(
        () => new Error('No hay una empresa seleccionada.')
      );
    }

    return this.http.get<EvaluationDraft | null>(
      apiUrl('/api/evaluations/draft'),
      {
        params: {
          company_id: companyId
        }
      }
    );
  }

  submitEvaluation(
    payload: EvaluationSubmitPayload
  ): Observable<any> {
    const companyId = this.companyContext.selectedCompanyId();

    if (companyId === null) {
      return throwError(
        () => new Error('No hay una empresa seleccionada.')
      );
    }

    return this.http.post(
      apiUrl('/api/evaluations/submit'),
      {
        ...payload,
        company_id: companyId
      }
    );
  }
  getLastEvaluationResult(): Observable<ResultEvaluation> {
    const companyId = this.companyContext.selectedCompanyId();

    if (companyId === null) {
      return throwError(
        () => new Error('No hay una empresa seleccionada.')
      );
    }

    return this.http.get<ResultEvaluation>(
      apiUrl('/api/evaluations/results/me'),
      {
        params: {
          company_id: companyId
        }
      }
    );
  }
  getEvaluationResultById(
    evaluationId: number
  ): Observable<ResultEvaluation> {
    return this.http.get<ResultEvaluation>(
      apiUrl(`/api/${this.endpoint}/${evaluationId}/results`)
    );
  }

  downloadCorporateReport(
    evaluationId: number
  ): Observable<Blob> {
    return this.http.get(
      apiUrl(`/api/${this.endpoint}/${evaluationId}/report/pdf`),
      {
        responseType: 'blob'
      }
    );
  }


  generateAIExplanation(
    evaluationId: number
  ): Observable<AIExplanationResponse> {
    return this.http.post<AIExplanationResponse>(
      apiUrl(`/api/${this.endpoint}/${evaluationId}/ai-explanation`),
      {}
    );
  }

  getEvaluationHistory(): Observable<EvaluationHistory> {
    const companyId = this.companyContext.selectedCompanyId();

    if (companyId === null) {
      return throwError(
        () => new Error('No hay una empresa seleccionada.')
      );
    }

    return this.http.get<EvaluationHistory>(
      apiUrl('/api/evaluations/history/me'),
      {
        params: {
          company_id: companyId
        }
      }
    );
  }


  getEvaluationComparison(
    evaluationId1: number,
    evaluationId2: number
  ): Observable<EvaluationComparison> {
    const companyId = this.companyContext.selectedCompanyId();

    if (companyId === null) {
      return throwError(
        () => new Error('No hay una empresa seleccionada.')
      );
    }

    return this.http.get<EvaluationComparison>(
      apiUrl(`/api/${this.endpoint}/compare`),
      {
        params: {
          evaluation_id_1: evaluationId1,
          evaluation_id_2: evaluationId2,
          company_id: companyId
        }
      }
    );
  }


  getHistoricalDashboard(): Observable<EvaluationDashboard> {
    const companyId = this.companyContext.selectedCompanyId();

    if (companyId === null) {
      return throwError(
        () => new Error('No hay una empresa seleccionada.')
      );
    }

    return this.http.get<EvaluationDashboard>(
      apiUrl(`/api/${this.endpoint}/dashboard/history/me`),
      {
        params: {
          company_id: companyId
        }
      }
    );
  }

  private getSelectedCompanyId(): number {
    const companyId = this.companyContext.selectedCompanyId();

    if (companyId === null) {
      throw new Error('No hay una empresa seleccionada.');
    }

    return companyId;
  }
}
