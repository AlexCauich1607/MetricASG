import { HttpClient, HttpParams } from '@angular/common/http';
import { apiUrl } from '../core/config/api-origin';
import { EMPTY, Observable, defer, expand, reduce } from 'rxjs';

export interface QueryOptions {
  orderBy?: string;
  orderDir?: 'asc' | 'desc';
  filters?: Record<string, any>;
  limit?: number;
  offset?: number;
}

const DEFAULT_PAGE_LIMIT = 100;

export class BaseService<T> {
  protected apiUrl: string;

  constructor(
    protected http: HttpClient,
    endpoint: string
  ) {
    this.apiUrl = apiUrl(`/api/${endpoint}/`);
  }

  getPage(options?: QueryOptions): Observable<T[]> {
    let params = new HttpParams();

    if (options?.orderBy) {
      params = params.set('order_by', options.orderBy);
    }

    if (options?.orderDir) {
      params = params.set('order_dir', options.orderDir);
    }

    if (options?.filters) {
      params = params.set('filters', JSON.stringify(options.filters));
    }

    if (options?.limit !== undefined) {
      params = params.set('limit', String(options.limit));
    }

    if (options?.offset !== undefined) {
      params = params.set('offset', String(options.offset));
    }

    return this.http.get<T[]>(this.apiUrl, { params });
  }

  getAll(options?: QueryOptions): Observable<T[]> {
    if (options?.limit !== undefined || options?.offset !== undefined) {
      return this.getPage(options);
    }

    return defer(() => {
      let currentOffset = 0;
      return this.getPage({ ...options, limit: DEFAULT_PAGE_LIMIT, offset: 0 }).pipe(
        expand(page => {
          if (page.length < DEFAULT_PAGE_LIMIT) {
            return EMPTY;
          }
          currentOffset += page.length;
          return this.getPage({
            ...options,
            limit: DEFAULT_PAGE_LIMIT,
            offset: currentOffset
          });
        }),
        reduce((acc, page) => acc.concat(page), [] as T[])
      );
    });
  }

  getById(id: number): Observable<T> {
    return this.http.get<T>(`${this.apiUrl}${id}`);
  }

  create(data: Partial<T>): Observable<T> {
    return this.http.post<T>(this.apiUrl, data);
  }

  update(id: number, data: Partial<T>): Observable<T> {
    return this.http.put<T>(`${this.apiUrl}${id}`, data);
  }

  delete(id: number) {
    return this.http.delete(`${this.apiUrl}${id}`);
  }
}
