import { FormBuilder } from '@angular/forms';
import { of, Subject, throwError } from 'rxjs';

import {
  FeedbacksFormComponent
} from './feedbacks-form.component';

describe('HU-060B - Feedback catalog', () => {

  let component: FeedbacksFormComponent;
  let dialog: any;
  let service: any;

  function setup(readOnly: boolean): void {

    component = new FeedbacksFormComponent(
      new FormBuilder(),
      dialog,
      service,
      {
        id: 10,
        nivel: 1,
        name: 'Initial',
        readOnly
      }
    );

    component.ngOnInit();

  }

  beforeEach(() => {

    dialog = jasmine.createSpyObj('MatDialogRef', ['close']);

    service = jasmine.createSpyObj(
      'FeedbackAmbitService',
      ['getAll', 'update']
    );

    service.getAll.and.returnValue(of([
      {
        id: 100,
        ambit_id: 10,
        maturity_level_id: 1,
        text: 'Historical feedback'
      }
    ]));

    service.update.and.returnValue(of({ id: 100 }));

  });

  afterEach(() => component?.ngOnDestroy());

  it('loads feedback from the selected ambit and level', () => {

    setup(true);

    expect(service.getAll).toHaveBeenCalledWith({
      filters: {
        ambit_id: 10,
        maturity_level_id: 1
      }
    });

    expect(component.form.getRawValue().text)
      .toBe('Historical feedback');

  });

  it('never saves a protected feedback', () => {

    setup(true);

    expect(component.form.disabled).toBeTrue();

    component.save();

    expect(service.update).not.toHaveBeenCalled();

  });

  it('waits for persistence before closing', () => {

    const pending = new Subject<any>();

    service.update.and.returnValue(pending.asObservable());

    setup(false);

    component.form.patchValue({ text: 'Updated feedback' });

    component.save();

    expect(service.update).toHaveBeenCalledWith(
      100,
      { text: 'Updated feedback' }
    );

    expect(dialog.close).not.toHaveBeenCalled();

    pending.next({ id: 100 });
    pending.complete();

    expect(dialog.close).toHaveBeenCalled();

  });

  it('preserves the dialog when saving fails', () => {

    service.update.and.returnValue(
      throwError(() => ({ status: 409 }))
    );

    setup(false);

    component.save();

    expect(component.error).toBeTruthy();
    expect(component.saving).toBeFalse();
    expect(dialog.close).not.toHaveBeenCalled();

  });

  it('does not save a missing feedback', () => {

    service.getAll.and.returnValue(of([]));

    setup(false);

    component.save();

    expect(component.loaded).toBeFalse();
    expect(service.update).not.toHaveBeenCalled();

  });

});
