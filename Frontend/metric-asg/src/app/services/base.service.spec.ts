import { provideHttpClient } from '@angular/common/http';
import { HttpTestingController, provideHttpClientTesting } from '@angular/common/http/testing';
import { HttpClient } from '@angular/common/http';
import { TestBed } from '@angular/core/testing';
import { BaseService } from './base.service';

interface DummyItem {
  id: number;
  name: string;
}

describe('BaseService pagination (IF14-08)', () => {
  let service: BaseService<DummyItem>;
  let http: HttpTestingController;

  beforeEach(() => {
    TestBed.configureTestingModule({
      providers: [provideHttpClient(), provideHttpClientTesting()]
    });
    const client = TestBed.inject(HttpClient);
    http = TestBed.inject(HttpTestingController);
    service = new BaseService<DummyItem>(client, 'company-sectors');
  });

  afterEach(() => {
    http.verify();
  });

  it('fetches successive pages in getAll when catalog exceeds 100 items', () => {
    let result: DummyItem[] | undefined;
    service.getAll().subscribe(items => {
      result = items;
    });

    const req1 = http.expectOne(
      r => r.url.endsWith('/api/company-sectors/') && r.params.get('limit') === '100' && r.params.get('offset') === '0'
    );
    req1.flush(Array.from({ length: 100 }, (_, i) => ({ id: i + 1, name: `S${i + 1}` })));

    const req2 = http.expectOne(
      r => r.url.endsWith('/api/company-sectors/') && r.params.get('limit') === '100' && r.params.get('offset') === '100'
    );
    req2.flush([{ id: 101, name: 'S101' }]);

    expect(result?.length).toBe(101);
    expect(result?.[100].id).toBe(101);
  });

  it('starts from offset zero for each subscription to the same observable', () => {
    const stream = service.getAll();
    for (let run = 0; run < 2; run++) {
      let result: DummyItem[] = [];
      stream.subscribe(items => { result = items; });
      http.expectOne(r => r.params.get('offset') === '0')
        .flush(Array.from({ length: 100 }, (_, i) => ({ id: i + 1, name: `S${i + 1}` })));
      http.expectOne(r => r.params.get('offset') === '100')
        .flush([{ id: 101, name: 'S101' }]);
      expect(result.length).toBe(101);
    }
  });

  it('fetches a single page when getPage is called with limit and offset', () => {
    let result: DummyItem[] | undefined;
    service.getPage({ limit: 25, offset: 50 }).subscribe(items => {
      result = items;
    });

    const req = http.expectOne(
      r => r.url.endsWith('/api/company-sectors/') && r.params.get('limit') === '25' && r.params.get('offset') === '50'
    );
    req.flush([{ id: 51, name: 'S51' }]);
    expect(result?.length).toBe(1);
  });
});
