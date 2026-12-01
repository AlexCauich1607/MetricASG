import { FormBuilder } from '@angular/forms';
import { of, Subject, throwError } from 'rxjs';

import {
  IndicatorFormData,
  IndicatorsFormComponent
} from './indicators-form.component';

import { Indicator } from '../../../models/indicator';

describe('HU-060B - Indicator catalog form', () => {

  let component: IndicatorsFormComponent;

  let dialog: any;
  let confirmation: any;
  let indicators: any;
  let levels: any;
  let answers: any;
  let components: any;
  let ambits: any;

  const saved: Indicator = {
    id: 50,
    ambit_id: 10,
    question: 'Water question',
    title: 'Water efficiency',
    component_id: 100
  };

  function setup(
    data: Partial<IndicatorFormData> = {}
  ): void {

    component = new IndicatorsFormComponent(
      new FormBuilder(),
      dialog,
      indicators,
      levels,
      answers,
      components,
      ambits,
      {
        id: 10,
        methodologyId: 1,
        components: [
          {
            id: 100,
            ambit_id: 10,
            name: 'Water',
            description: null,
            display_order: 1
          },
          {
            id: 200,
            ambit_id: 20,
            name: 'External component',
            description: null,
            display_order: 1
          }
        ],
        ...data
      },
      confirmation
    );

    component.ngOnInit();

  }

  function fillForm(): void {

    component.form.patchValue({
      title: '  Water efficiency  ',
      question: 'Water question',
      component_id: 100
    });

    component.preguntas[0].text = 'Initial response';

  }

  beforeEach(() => {
    confirmation = jasmine.createSpyObj('MatDialog', ['open']);
    confirmation.open.and.returnValue({ afterClosed: () => of(false) });

    dialog = jasmine.createSpyObj(
      'MatDialogRef',
      ['close']
    );

    indicators = jasmine.createSpyObj(
      'IndicatorService',
      ['create', 'update', 'delete']
    );

    levels = jasmine.createSpyObj(
      'MaturityLevelService',
      ['getAll']
    );

    answers = jasmine.createSpyObj(
      'IndicatorAnswerService',
      ['getAll', 'update']
    );

    components = jasmine.createSpyObj(
      'AmbitComponentService',
      ['getAll']
    );

    ambits = jasmine.createSpyObj(
      'AmbitService',
      ['getById']
    );

    levels.getAll.and.returnValue(of([
      {
        id: 1,
        name: 'Initial',
        value: 0
      }
    ]));

    answers.getAll.and.returnValue(of([
      {
        id: 500,
        indicator_id: 50,
        maturity_level_id: 1,
        text: ''
      }
    ]));

    answers.update.and.returnValue(of({}));

    indicators.create.and.returnValue(of(saved));
    indicators.update.and.returnValue(of(saved));

  });

  afterEach(() => {
    component?.ngOnDestroy();
  });

  it('loads levels from the selected methodology', () => {

    setup();

    expect(levels.getAll).toHaveBeenCalledWith({
      filters: { methodology_id: 1 },
      orderBy: 'value',
      orderDir: 'asc'
    });

    expect(component.loaded).toBeTrue();

  });

  it('only exposes components belonging to its ambit', () => {

    setup();

    expect(component.components.map(c => c.id))
      .toEqual([100]);

  });

  it('creates an indicator without sending an id', () => {

    setup();
    fillForm();

    component.save();

    expect(indicators.create).toHaveBeenCalledWith({
      ambit_id: 10,
      title: 'Water efficiency',
      question: 'Water question',
      component_id: 100
    });

    expect(dialog.close).toHaveBeenCalledWith(saved);

  });

  it('supports indicators without titles or components', () => {

    setup();
    fillForm();

    component.form.patchValue({
      title: '',
      component_id: null
    });

    component.save();

    expect(indicators.create).toHaveBeenCalledWith({
      ambit_id: 10,
      title: null,
      question: 'Water question',
      component_id: null
    });

  });

  it('loads the original association when editing', () => {

    setup({ indicator: saved });

    expect(component.form.get('title')?.value)
      .toBe(saved.title);

    expect(component.form.get('component_id')?.value)
      .toBe(100);

  });

  it('allows explicit disassociation', () => {

    setup({ indicator: saved });
    fillForm();

    component.form.patchValue({
      component_id: null
    });

    component.save();

    expect(indicators.update).toHaveBeenCalledWith(
      50,
      {
        title: 'Water efficiency',
        question: 'Water question',
        component_id: null
      }
    );

  });

  it('rejects components from another ambit', () => {

    setup();
    fillForm();

    component.form.patchValue({
      component_id: 200
    });

    component.save();

    expect(indicators.create).not.toHaveBeenCalled();
    expect(component.error).toBeTruthy();

  });

  it('rejects titles longer than 255 characters', () => {

    setup();
    fillForm();

    component.form.patchValue({
      title: 'x'.repeat(256)
    });

    component.save();

    expect(indicators.create).not.toHaveBeenCalled();

  });

  it('rejects empty maturity responses', () => {

    setup();
    fillForm();

    component.preguntas[0].text = '   ';

    component.save();

    expect(indicators.create).not.toHaveBeenCalled();

    expect(component.error).toBeTruthy();

  });

  it('waits for answer persistence before closing', () => {

    const pending = new Subject<any>();

    answers.update.and.returnValue(
      pending.asObservable()
    );

    setup();
    fillForm();

    component.save();

    expect(dialog.close).not.toHaveBeenCalled();
    expect(component.saving).toBeTrue();

    pending.next({});
    pending.complete();

    expect(dialog.close).toHaveBeenCalledWith(saved);
    expect(component.saving).toBeFalse();

  });

  it('retries partial persistence without duplicating indicators', () => {

    answers.update.and.returnValue(
      throwError(() => ({ status: 500 }))
    );

    setup();
    fillForm();

    component.save();

    expect(dialog.close).not.toHaveBeenCalled();
    expect(component.error).toBeTruthy();
    expect(component.editing).toBeTrue();
    expect(component.saving).toBeFalse();

    answers.update.and.returnValue(of({}));

    component.save();

    expect(indicators.create.calls.count()).toBe(1);
    expect(indicators.update.calls.count()).toBe(1);

    expect(dialog.close).toHaveBeenCalledWith(saved);

  });

  it('displays a methodology conflict without closing', () => {

    indicators.create.and.returnValue(
      throwError(() => ({ status: 409 }))
    );

    setup();
    fillForm();

    component.save();

    expect(component.error).toBeTruthy();
    expect(component.saving).toBeFalse();
    expect(dialog.close).not.toHaveBeenCalled();

  });

  it('does not submit twice during persistence', () => {

    const pending = new Subject<Indicator>();

    indicators.create.and.returnValue(
      pending.asObservable()
    );

    setup();
    fillForm();

    component.save();
    component.save();

    expect(indicators.create.calls.count()).toBe(1);

    pending.next(saved);
    pending.complete();

  });

  it('does not save without valid maturity levels', () => {

    levels.getAll.and.returnValue(of([]));

    setup();

    component.save();

    expect(component.loaded).toBeFalse();
    expect(component.error).toBeTruthy();
    expect(indicators.create).not.toHaveBeenCalled();

  });

  it('does not close while an operation is pending', () => {

    const pending = new Subject<Indicator>();

    indicators.create.and.returnValue(
      pending.asObservable()
    );

    setup();
    fillForm();

    component.save();
    component.close();

    expect(dialog.close).not.toHaveBeenCalled();

  });

  it('does not delete when confirmation is cancelled', () => {
    setup({ indicator: saved });
    component.delete();
    expect(indicators.delete).not.toHaveBeenCalled();
    expect(component.saving).toBeFalse();
  });
  it('deletes the indicator after confirmation', () => {
    setup({ indicator: saved });
    confirmation.open.and.returnValue({ afterClosed: () => of(true) });
    indicators.delete.and.returnValue(of({}));
    component.delete();
    expect(indicators.delete).toHaveBeenCalledOnceWith(saved.id);
  });
  it('blocks all writes when consulting a protected indicator', () => {
    setup({ indicator: saved, readOnly: true });
    expect(component.loaded).toBeTrue();
    expect(component.form.disabled).toBeTrue();
    expect(component.canSave).toBeFalse();
    component.save();
    component.delete();
    expect(indicators.create).not.toHaveBeenCalled();
    expect(indicators.update).not.toHaveBeenCalled();
    expect(indicators.delete).not.toHaveBeenCalled();
    expect(answers.update).not.toHaveBeenCalled();
  });

  it('saves an existing indicator directly from the general section', () => {
    setup({ indicator: saved });
    const save = spyOn(component, 'save');
    component.submitStep();
    expect(save).toHaveBeenCalledTimes(1);
    expect(component.step).toBe(1);
  });

  it('does not advance or persist an invalid general step', () => {
    setup();
    component.form.patchValue({ question: '   ' });
    component.submitStep();
    expect(component.step).toBe(1);
    expect(indicators.create).not.toHaveBeenCalled();
  });

  it('preserves the general fields and answers across steps without persisting on next', () => {
    setup();
    fillForm();
    component.submitStep();
    expect(component.step).toBe(2);
    expect(indicators.create).not.toHaveBeenCalled();
    expect(component.completedAnswers).toBe(1);
    component.goToStep(1);
    expect(component.form.get('question')?.value).toBe('Water question');
    component.goToStep(2);
    expect(component.preguntas[0].text).toBe('Initial response');
  });
});
