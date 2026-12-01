import { of, Subject } from 'rxjs';
import { MaturityLevelsComponent } from './maturity-levels.component';
import { Methodology } from '../../../models/methodology';
import { MaturityLevel } from '../../../models/maturity_level';

describe('MaturityLevelsComponent - methodology catalog', () => {
  const published: Methodology = { id: 1, name: 'ASG', version: '1', status: 'PUBLISHED', is_active: true };
  const draft: Methodology = { id: 2, name: 'Test', version: '2', status: 'DRAFT', is_active: false };
  const level: MaturityLevel = { id: 10, methodology_id: 2, name: 'Basic', value: 6, min_score: 6, max_score: 8, color: '#00245d', is_removable: true };
  let component: MaturityLevelsComponent;
  let service: any, dialog: any, methods: any;
  beforeEach(() => {
    service = jasmine.createSpyObj('levels', ['getAll', 'delete']);
    service.getAll.and.returnValue(of([]));
    service.delete.and.returnValue(of({}));
    dialog = jasmine.createSpyObj('dialog', ['open']);
    dialog.open.and.returnValue({ afterClosed: () => of(undefined) });
    methods = jasmine.createSpyObj('methods', ['getAll']);
    methods.getAll.and.returnValue(of([draft, published]));
    component = new MaturityLevelsComponent(service, dialog, methods);
    component.ngOnInit();
  });
  afterEach(() => component.ngOnDestroy());
  it('selects the active methodology and supports empty catalogs', () => {
    expect(component.methodology).toEqual(published);
    expect(component.nivel).toBeNull();
    expect(service.getAll).toHaveBeenCalledWith({ filters: { methodology_id: 1 }, orderBy: 'value', orderDir: 'asc' });
  });
  it('does not allow changes to published methodologies', () => {
    component.openCreateModal(); component.openEditModal(); component.deleteLevel();
    expect(dialog.open).not.toHaveBeenCalled(); expect(service.delete).not.toHaveBeenCalled();
  });
  it('passes the draft context and excludes levels from other methodologies', () => {
    service.getAll.and.returnValue(of([level, { ...level, id: 11, methodology_id: 1 }]));
    component.selectedMethodology(2);
    expect(component.niveles).toEqual([level]);
    component.openCreateModal();
    expect(dialog.open.calls.mostRecent().args[1].data.methodology).toEqual(draft);
  });
  it('ignores stale level responses when switching context', () => {
    const pending = new Subject<MaturityLevel[]>();
    service.getAll.and.returnValue(pending);
    component.selectedMethodology(2);
    service.getAll.and.returnValue(of([]));
    component.selectedMethodology(1);
    pending.next([level]);
    expect(component.niveles).toEqual([]);
  });
  it('selects another level without opening a dialog', () => {
    service.getAll.and.returnValue(of([level, { ...level, id: 12 }]));
    component.selectedMethodology(2); component.selectLevel(12);
    expect(component.nivel?.id).toBe(12); expect(dialog.open).not.toHaveBeenCalled();
  });
  it('cancels deletion without changing the selected level', () => {
    service.getAll.and.returnValue(of([level]));
    component.selectedMethodology(2);
    dialog.open.and.returnValue({ afterClosed: () => of(false) });
    component.deleteLevel();
    expect(service.delete).not.toHaveBeenCalled();
    expect(component.nivel?.id).toBe(level.id);
    expect(component.busy).toBeFalse();
  });
  it('deletes only after explicit confirmation', () => {
    service.getAll.and.returnValue(of([level]));
    component.selectedMethodology(2);
    dialog.open.and.returnValue({ afterClosed: () => of(true) });
    component.deleteLevel();
    expect(service.delete).toHaveBeenCalledOnceWith(level.id);
  });
});
