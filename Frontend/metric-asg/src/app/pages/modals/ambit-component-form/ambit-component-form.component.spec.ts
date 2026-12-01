import { FormBuilder } from '@angular/forms';

import {
  AmbitComponentFormComponent
} from './ambit-component-form.component';

describe('HU-060B - Component form', () => {

  let component: AmbitComponentFormComponent;
  let dialog: any;

  beforeEach(() => {

    dialog = jasmine.createSpyObj(
      'MatDialogRef',
      ['close']
    );

    component = new AmbitComponentFormComponent(
      new FormBuilder(),
      dialog,
      {
        ambitId: 10,
        ambitName: 'Environmental'
      }
    );

  });

  it('creates a valid normalized payload', () => {

    component.form.patchValue({
      name: '  Water management  ',
      description: '  Description  ',
      display_order: 2
    });

    component.save();

    expect(dialog.close).toHaveBeenCalledWith({
      ambit_id: 10,
      name: 'Water management',
      description: 'Description',
      display_order: 2
    });

  });

  it('rejects empty and whitespace-only names', () => {

    for (const name of ['', '   ']) {

      component.form.patchValue({ name });

      component.save();

    }

    expect(dialog.close).not.toHaveBeenCalled();

  });

  it('rejects names longer than 150 characters', () => {

    component.form.patchValue({
      name: 'x'.repeat(151)
    });

    component.save();

    expect(dialog.close).not.toHaveBeenCalled();

  });

  it('rejects invalid display orders', () => {

    for (const order of [-1, 1.5, 2147483648]) {

      component.form.patchValue({
        name: 'Water',
        display_order: order
      });

      component.save();

    }

    expect(dialog.close).not.toHaveBeenCalled();

  });

  it('accepts zero and an optional description', () => {

    component.form.patchValue({
      name: 'Water',
      description: '',
      display_order: 0
    });

    component.save();

    expect(dialog.close).toHaveBeenCalledWith({
      ambit_id: 10,
      name: 'Water',
      description: null,
      display_order: 0
    });

  });

  it('loads component values during editing', () => {

    const editing = new AmbitComponentFormComponent(
      new FormBuilder(),
      dialog,
      {
        ambitId: 10,
        ambitName: 'Environmental',
        component: {
          id: 100,
          ambit_id: 10,
          name: 'Energy',
          description: 'Description',
          display_order: 4
        }
      }
    );

    expect(editing.editing).toBeTrue();

    expect(editing.form.getRawValue()).toEqual({
      name: 'Energy',
      description: 'Description',
      display_order: 4
    });

  });

  it('cancels without returning a payload', () => {

    component.close();

    expect(dialog.close).toHaveBeenCalledWith(null);

  });

  it('blocks submission in consultation mode', () => {
    component = new AmbitComponentFormComponent(new FormBuilder(), dialog, {
      ambitId: 10, ambitName: 'Environmental', readOnly: true
    });
    expect(component.form.disabled).toBeTrue();
    component.save();
    expect(dialog.close).not.toHaveBeenCalled();
  });
});
