import { FormBuilder } from '@angular/forms';
import { of, throwError } from 'rxjs';
import { MaturityLevelFormComponent, MaturityLevelFormData } from './maturity-level-form.component';

describe('MaturityLevelFormComponent - methodology context', () => {
  const draft: MaturityLevelFormData = { methodology: { id: 2, name: 'Test', version: '1', status: 'DRAFT', is_active: false } };
  let service: any, dialog: any, component: MaturityLevelFormComponent;
  function setup(data = draft) {
    component = new MaturityLevelFormComponent(new FormBuilder(), dialog, service, data);
    component.form.patchValue({ name: 'Basic', value: 6, min_score: 6, max_score: 8, color: '#00245d' });
  }
  beforeEach(() => {
    service = jasmine.createSpyObj('levels', ['create', 'update']);
    service.create.and.returnValue(of({ id: 10, methodology_id: 2 }));
    service.update.and.returnValue(of({ id: 10, methodology_id: 2 }));
    dialog = jasmine.createSpyObj('dialog', ['close']);
  });
  afterEach(() => component?.ngOnDestroy());
  it('creates levels with explicit methodology id', () => {
    setup(); component.save();
    expect(service.create).toHaveBeenCalledWith({ name: 'Basic', value: 6, min_score: 6, max_score: 8, color: '#00245d', methodology_id: 2, is_removable: true });
    expect(dialog.close).toHaveBeenCalled();
  });
  it('rejects invalid ranges and noninteger response values', () => {
    setup(); component.form.patchValue({ max_score: 5 }); component.save();
    component.form.patchValue({ max_score: 8, value: 6.5 }); component.save();
    expect(service.create).not.toHaveBeenCalled();
  });
  it('rejects protected methodologies', () => {
    setup({ methodology: { ...draft.methodology, status: 'PUBLISHED' } }); component.save();
    expect(service.create).not.toHaveBeenCalled();
  });
  it('updates without changing the methodology or removability', () => {
    setup({ ...draft, level: { id: 10, methodology_id: 2, name: 'Basic', value: 6, min_score: 6, max_score: 8, color: '#00245d', is_removable: false } });
    component.save(); expect(service.update).toHaveBeenCalledWith(10, { name: 'Basic', value: 6, min_score: 6, max_score: 8, color: '#00245d' });
  });
  it('does not show validation messages before interaction', () => {
    setup();

    component.form.patchValue({
      name: '',
      value: 6.5,
      min_score: 9,
      max_score: 8
    });

    expect(component.fieldError('name')).toBe('');
    expect(component.fieldError('value')).toBe('');
    expect(component.rangeError).toBe('');
    expect(component.valid).toBeFalse();
  });

  it('shows required and minimum length errors for the name', () => {
    setup();

    const control = component.form.get('name')!;

    control.markAsTouched();
    control.setValue('');

    expect(component.fieldError('name')).toBeTruthy();

    control.setValue('AB');

    expect(component.fieldError('name')).toContain('3');

    control.setValue('Basic');

    expect(component.fieldError('name')).toBe('');
  });

  it('rejects whitespace-only names and excessive name length', () => {
    setup();

    const control = component.form.get('name')!;

    control.markAsTouched();
    control.setValue('   ');

    expect(component.fieldError('name')).toBeTruthy();
    expect(component.valid).toBeFalse();

    control.setValue('A'.repeat(151));

    expect(component.fieldError('name')).toContain('150');
    expect(component.valid).toBeFalse();
  });

  it('shows an error for noninteger response values', () => {
    setup();

    const control = component.form.get('value')!;

    control.markAsTouched();
    control.setValue(6.5);

    expect(component.fieldError('value')).toContain('entero');
    expect(component.valid).toBeFalse();

    control.setValue(6);

    expect(component.fieldError('value')).toBe('');
    expect(component.valid).toBeTrue();
  });

  it('shows and clears invalid score range feedback', () => {
    setup();

    const min = component.form.get('min_score')!;
    const max = component.form.get('max_score')!;

    min.markAsTouched();
    max.markAsTouched();

    min.setValue(8);
    max.setValue(8);

    expect(component.rangeError).toBeTruthy();
    expect(component.valid).toBeFalse();

    max.setValue(7);

    expect(component.rangeError).toBeTruthy();

    max.setValue(9);

    expect(component.rangeError).toBe('');
    expect(component.valid).toBeTrue();
  });

  it('shows required errors for missing scores', () => {
    setup();

    const min = component.form.get('min_score')!;
    const max = component.form.get('max_score')!;

    min.markAsTouched();
    max.markAsTouched();

    min.setValue(null);
    max.setValue(null);

    expect(component.fieldError('min_score')).toBeTruthy();
    expect(component.fieldError('max_score')).toBeTruthy();
    expect(component.rangeError).toBe('');
    expect(component.valid).toBeFalse();
  });

  it('validates the hexadecimal color and clears its error', () => {
    setup();

    const control = component.form.get('color')!;

    control.markAsTouched();
    control.setValue('blue');

    expect(component.fieldError('color')).toBeTruthy();
    expect(component.valid).toBeFalse();

    control.setValue('#00245d');

    expect(component.fieldError('color')).toBe('');
    expect(component.valid).toBeTrue();
  });

  it('keeps the dialog open on conflict', () => {
    setup(); service.create.and.returnValue(throwError(() => ({ status: 409 }))); component.save();
    expect(component.error).toBeTruthy(); expect(component.saving).toBeFalse(); expect(dialog.close).not.toHaveBeenCalled();
  });
});
