import { of, Subject, throwError } from 'rxjs';

import { AmbitsComponent } from './ambits.component';
import { Ambit } from '../../../models/ambit';
import { AmbitComponent } from '../../../models/ambit-component';
import { Methodology } from '../../../models/methodology';

describe('HU-060B - Administration catalog', () => {

  let component: AmbitsComponent;

  let ambits: any;
  let levels: any;
  let indicators: any;
  let dialog: any;
  let methodologies: any;
  let components: any;

  const draft: Methodology = {
    id: 1,
    name: 'ASG',
    version: '2.0',
    status: 'DRAFT',
    is_active: false
  };

  const published: Methodology = {
    id: 2,
    name: 'ASG',
    version: '1.0',
    status: 'PUBLISHED',
    is_active: true
  };

  const environmental: Ambit = {
    id: 10,
    methodology_id: 1,
    name: 'Environmental',
    description: '',
    letter: 'A',
    color: '#5D9732',
    is_removable: true
  };

  const social: Ambit = {
    ...environmental,
    id: 20,
    name: 'Social',
    letter: 'S'
  };

  const water: AmbitComponent = {
    id: 100,
    ambit_id: 10,
    name: 'Gestion del agua',
    description: 'Water consumption',
    display_order: 2
  };

  const energy: AmbitComponent = {
    id: 200,
    ambit_id: 10,
    name: 'Energy',
    description: null,
    display_order: 1
  };

  beforeEach(() => {

    ambits = jasmine.createSpyObj(
      'AmbitService',
      ['getAll', 'create', 'update', 'delete']
    );

    levels = jasmine.createSpyObj(
      'MaturityLevelService',
      ['getAll']
    );

    indicators = jasmine.createSpyObj(
      'IndicatorService',
      ['getAll']
    );

    dialog = jasmine.createSpyObj(
      'MatDialog',
      ['open']
    );

    methodologies = jasmine.createSpyObj(
      'MethodologyService',
      ['getAll', 'create', 'update', 'publish']
    );

    components = jasmine.createSpyObj(
      'AmbitComponentService',
      ['getAll', 'create', 'update', 'delete']
    );

    methodologies.getAll.and.returnValue(
      of([draft])
    );

    ambits.getAll.and.returnValue(
      of([environmental, social])
    );

    levels.getAll.and.returnValue(of([]));

    components.getAll.and.returnValue(
      of([water, energy])
    );

    indicators.getAll.and.returnValue(of([
      {
        id: 1,
        ambit_id: 10,
        title: 'Water efficiency',
        question: 'Water question',
        component_id: 100
      },
      {
        id: 2,
        ambit_id: 10,
        question: 'Legacy question',
        component_id: null
      }
    ]));

    component = new AmbitsComponent(
      ambits,
      levels,
      indicators,
      dialog,
      methodologies,
      components
    );

  });

  afterEach(() => {
    component.ngOnDestroy();
  });

  it('publishes a confirmed draft without changing the active methodology', () => {
    const result: Methodology = { ...draft, status: 'PUBLISHED' };
    methodologies.getAll.and.returnValue(of([draft, published]));
    component.ngOnInit();
    component.selectedMethodology(draft.id);
    dialog.open.and.returnValue({ afterClosed: () => of(true) });
    methodologies.publish.and.returnValue(of(result));
    component.openPublishMethodology();
    expect(methodologies.publish).toHaveBeenCalledOnceWith(draft.id);
    expect(component.methodology).toEqual(result);
    expect(component.editable).toBeFalse();
    expect(component.methodologies.find(item => item.id === published.id)).toEqual(published);
  });

  it('does not publish on cancellation or for a protected methodology', () => {
    methodologies.getAll.and.returnValue(of([draft, published]));
    component.ngOnInit();
    component.openPublishMethodology();
    expect(dialog.open).not.toHaveBeenCalled();
    component.selectedMethodology(draft.id);
    dialog.open.and.returnValue({ afterClosed: () => of(false) });
    component.openPublishMethodology();
    expect(methodologies.publish).not.toHaveBeenCalled();
    expect(component.busy).toBeFalse();
  });

  it('blocks duplicate publication while saving and reports a conflict', () => {
    component.ngOnInit();
    const pending = new Subject<Methodology>();
    methodologies.publish.and.returnValue(pending);
    dialog.open.and.returnValue({ afterClosed: () => of(true) });
    component.openPublishMethodology();
    expect(component.saving).toBeTrue();
    component.openPublishMethodology();
    expect(methodologies.publish).toHaveBeenCalledTimes(1);
    pending.error({ status: 409, error: { detail: 'Only draft methodologies can be published' } });
    expect(component.busy).toBeFalse();
    expect(component.error).toContain('Solo se pueden publicar');
    expect(component.editable).toBeTrue();
  });

  it('selects the active methodology by default', () => {

    methodologies.getAll.and.returnValue(
      of([draft, published])
    );

    component.ngOnInit();

    expect(component.methodology?.id).toBe(2);
    expect(component.editable).toBeFalse();

  });

  it('filters ambits and levels by methodology', () => {

    component.ngOnInit();

    expect(ambits.getAll).toHaveBeenCalledWith({
      filters: { methodology_id: 1 },
      orderBy: 'id',
      orderDir: 'asc'
    });

    expect(levels.getAll).toHaveBeenCalledWith({
      filters: { methodology_id: 1 },
      orderBy: 'value',
      orderDir: 'asc'
    });

  });

  it('loads components for the selected ambit', () => {

    component.ngOnInit();

    expect(components.getAll).toHaveBeenCalledWith({
      filters: { ambit_id: 10 }
    });

    expect(component.components.map(c => c.id))
      .toEqual([200, 100]);

  });

  it('filters indicators by descriptive title', () => {

    component.ngOnInit();

    component.indicatorSearch = 'efficiency';

    expect(component.filteredIndicators.map(i => i.id))
      .toEqual([1]);

  });

  it('finds legacy indicators by question', () => {

    component.ngOnInit();

    component.indicatorSearch = 'legacy';

    expect(component.filteredIndicators.map(i => i.id))
      .toEqual([2]);

  });

  it('filters unassigned indicators', () => {

    component.ngOnInit();

    component.componentFilter = 'unassigned';

    expect(component.filteredIndicators.map(i => i.id))
      .toEqual([2]);

  });

  it('filters indicators by component', () => {

    component.ngOnInit();

    component.componentFilter = 100;

    expect(component.filteredIndicators.map(i => i.id))
      .toEqual([1]);

  });

  it('normalizes case and accents during searches', () => {

    component.ngOnInit();

    component.componentSearch = 'GESTI\u00d3N';

    expect(component.filteredComponents.map(c => c.id))
      .toEqual([100]);

  });

  it('counts indicators associated with each component', () => {

    component.ngOnInit();

    expect(component.componentCount(100)).toBe(1);
    expect(component.componentCount(200)).toBe(0);

  });

  it('protects published and archived methodologies', () => {

    component.ngOnInit();

    for (const status of ['PUBLISHED', 'ARCHIVED'] as const) {

      component.methodology = {
        ...draft,
        status
      };

      component.openComponentModal();
      component.openComponentModal(water);
      component.deleteComponent(water);
      component.openIndicatorCreateModal();
      component.openIndicatorEditModal(1);
      component.openCreateModal();
      component.openUpdateAmbitModal(10);
      component.deleteAmbit(10);


      expect(component.editable).toBeFalse();

    }

    expect(dialog.open).not.toHaveBeenCalled();
    expect(components.delete).not.toHaveBeenCalled();
    expect(ambits.delete).not.toHaveBeenCalled();

  });

  it('opens protected catalog records for consultation without writing', () => {
    component.ngOnInit();
    component.methodology = published;
    dialog.open.and.returnValue({ afterClosed: () => of(null) });
    component.openComponentModal(water, true);
    expect(dialog.open.calls.mostRecent().args[1].data.readOnly).toBeTrue();
    const indicator = component.indicadores[0];
    expect(indicator).toBeDefined();
    component.openIndicatorViewModal(indicator.id);
    expect(dialog.open.calls.mostRecent().args[1].data.readOnly).toBeTrue();
    expect(components.update).not.toHaveBeenCalled();
  });

  it('creates a component from the dialog payload', () => {

    component.ngOnInit();

    const payload = {
      ambit_id: 10,
      name: 'Waste',
      description: null,
      display_order: 3
    };

    dialog.open.and.returnValue({
      afterClosed: () => of(payload)
    });

    components.create.and.returnValue(
      of({ id: 300, ...payload })
    );

    component.openComponentModal();

    expect(components.create)
      .toHaveBeenCalledWith(payload);

    expect(component.success).toBeTruthy();

  });

  it('updates a component without changing its ambit', () => {

    component.ngOnInit();

    dialog.open.and.returnValue({
      afterClosed: () => of({
        ambit_id: 10,
        name: 'Updated water',
        description: null,
        display_order: 3
      })
    });

    components.update.and.returnValue(of(water));

    component.openComponentModal(water);

    expect(components.update).toHaveBeenCalledWith(
      water.id,
      {
        name: 'Updated water',
        description: null,
        display_order: 3
      }
    );

  });

  it('does not delete a component with indicators', () => {

    component.ngOnInit();

    component.deleteComponent(water);

    expect(components.delete).not.toHaveBeenCalled();
    expect(component.error).toBeTruthy();

  });

  it('deletes an unassigned component after confirmation', () => {

    component.ngOnInit();

    dialog.open.and.returnValue({ afterClosed: () => of(true) });

    components.delete.and.returnValue(
      of({ success: true })
    );

    component.deleteComponent(energy);

    expect(components.delete)
      .toHaveBeenCalledWith(energy.id);

  });

  it('does not persist when the dialog is cancelled', () => {

    component.ngOnInit();

    dialog.open.and.returnValue({
      afterClosed: () => of(null)
    });

    component.openComponentModal();

    expect(components.create).not.toHaveBeenCalled();
    expect(component.dialogOpen).toBeFalse();

  });

  it('displays API conflicts without reporting success', () => {

    component.ngOnInit();

    dialog.open.and.returnValue({
      afterClosed: () => of({
        ambit_id: 10,
        name: 'Water',
        description: null,
        display_order: 0
      })
    });

    components.create.and.returnValue(
      throwError(() => ({
        status: 409,
        error: {
          detail:
            'Component name already exists in this ambit'
        }
      }))
    );

    component.openComponentModal();

    expect(component.error).toBeTruthy();
    expect(component.success).toBe('');
    expect(component.saving).toBeFalse();

  });

  it('ignores obsolete responses after changing ambit', () => {

    component.ngOnInit();

    const pending = new Subject<AmbitComponent[]>();

    components.getAll.and.returnValue(
      pending.asObservable()
    );

    component.selectedAmbit(10);

    expect(component.loadingDetails).toBeTrue();

    components.getAll.and.returnValue(of([
      {
        ...water,
        id: 300,
        ambit_id: 20
      }
    ]));

    component.selectedAmbit(20);

    pending.next([water]);
    pending.complete();

    expect(component.ambito?.id).toBe(20);

    expect(component.components.map(c => c.id))
      .toEqual([300]);

  });

  it('does not load unfiltered ambits without a methodology', () => {

    methodologies.getAll.and.returnValue(of([]));

    component.ngOnInit();

    expect(ambits.getAll).not.toHaveBeenCalled();
    expect(component.ambito).toBeNull();
    expect(component.loading).toBeFalse();

  });


  it('opens protected feedback in read-only mode', () => {

    component.ngOnInit();

    component.methodology = published;

    dialog.open.and.returnValue({
      afterClosed: () => of(null)
    });

    component.openFeedbackEditModal(1, 'Initial');

    expect(dialog.open.calls.mostRecent().args[1].data)
      .toEqual(jasmine.objectContaining({
        id: 10,
        nivel: 1,
        name: 'Initial',
        ambitName: environmental.name,
        ambitLetter: environmental.letter,
        ambitColor: environmental.color,
        readOnly: true
      }));

  });


  it('creates a draft from a protected methodology and selects the returned record', () => {
    methodologies.getAll.and.returnValue(of([published]));
    component.ngOnInit();
    const payload = { name: 'ASG', version: '3.0' };
    const created = { ...draft, ...payload, id: 3 };
    dialog.open.and.returnValue({ afterClosed: () => of(payload) });
    methodologies.create.and.returnValue(of(created));
    ambits.getAll.and.returnValue(of([]));
    component.openMethodologyModal();
    expect(methodologies.create).toHaveBeenCalledWith(payload);
    expect(component.methodology?.id).toBe(3);
    expect(component.success).toBeTruthy();
  });

  it('does not edit a protected methodology', () => {
    methodologies.getAll.and.returnValue(of([published]));
    component.ngOnInit();
    component.openMethodologyModal(true);
    expect(dialog.open).not.toHaveBeenCalled();
  });

  it('reports duplicate methodology versions', () => {
    component.ngOnInit();
    dialog.open.and.returnValue({ afterClosed: () => of({ name: 'ASG', version: '2.0' }) });
    methodologies.create.and.returnValue(throwError(() => ({
      status: 409, error: { detail: 'Methodology version already exists' }
    })));
    component.openMethodologyModal();
    expect(component.error).toContain('versión');
    expect(component.success).toBe('');
    expect(component.saving).toBeFalse();
  });

  it('updates draft metadata through the inherited service', () => {
    component.ngOnInit();
    const payload = { name: 'ASG revisada', version: '2.1' };
    dialog.open.and.returnValue({ afterClosed: () => of(payload) });
    methodologies.update.and.returnValue(of({ ...draft, ...payload }));
    component.openMethodologyModal(true);
    expect(methodologies.update).toHaveBeenCalledWith(draft.id, payload);
    expect(component.methodology?.version).toBe('2.1');
  });

  it('does not create a methodology after cancellation', () => {
    component.ngOnInit();
    dialog.open.and.returnValue({ afterClosed: () => of(null) });
    component.openMethodologyModal();
    expect(methodologies.create).not.toHaveBeenCalled();
    expect(component.dialogOpen).toBeFalse();
  });

  it('shows a shared unassigned notice only for a nonempty entirely unassigned catalog', () => {
    component.ngOnInit();
    expect(component.allIndicatorsUnassigned).toBeFalse();
    component.indicadores = component.indicadores.filter(i => i.component_id == null);
    expect(component.allIndicatorsUnassigned).toBeTrue();
    component.indicadores = [];
    expect(component.allIndicatorsUnassigned).toBeFalse();
  });

  it('clears indicator search and component filter together', () => {
    component.ngOnInit();
    component.indicatorSearch = 'legacy';
    component.componentFilter = 100;
    component.clearIndicatorFilters();
    expect(component.filteredIndicators.length).toBe(2);
    expect<number | 'all' | 'unassigned'>(component.componentFilter).toBe('all');
    expect(component.indicatorSearch).toBe('');
  });
  it('cancels component deletion without changing the selected ambit', () => {
    component.ngOnInit();
    dialog.open.and.returnValue({ afterClosed: () => of(false) });
    component.deleteComponent(energy);
    expect(components.delete).not.toHaveBeenCalled();
    expect(component.ambito?.id).toBe(environmental.id);
    expect(component.dialogOpen).toBeFalse();
  });
  it('cancels ambit deletion without changing selection', () => {
    component.ngOnInit();
    dialog.open.and.returnValue({ afterClosed: () => of(false) });
    component.deleteAmbit(environmental.id);
    expect(ambits.delete).not.toHaveBeenCalled();
    expect(component.ambito?.id).toBe(environmental.id);
  });
});
