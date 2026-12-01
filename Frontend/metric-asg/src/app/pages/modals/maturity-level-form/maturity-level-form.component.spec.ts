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
  it('keeps the dialog open on conflict', () => {
    setup(); service.create.and.returnValue(throwError(() => ({ status: 409 }))); component.save();
    expect(component.error).toBeTruthy(); expect(component.saving).toBeFalse(); expect(dialog.close).not.toHaveBeenCalled();
  });
});
