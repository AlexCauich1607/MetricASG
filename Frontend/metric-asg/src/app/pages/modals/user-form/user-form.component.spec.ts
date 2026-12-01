import { ComponentFixture, TestBed } from '@angular/core/testing';
import { MAT_DIALOG_DATA, MatDialogRef } from '@angular/material/dialog';
import { provideHttpClient, withXhr } from '@angular/common/http';


import { AuthService } from '../../../services/auth.service';
import { Subject, throwError } from 'rxjs';
import { UserFormComponent } from './user-form.component';

describe('UserFormComponent', () => {
  let component: UserFormComponent;
  let fixture: ComponentFixture<UserFormComponent>;

  beforeEach(async () => {
    await TestBed.configureTestingModule({
      imports: [UserFormComponent],
      providers: [
        provideHttpClient(withXhr()),
        {
          provide: MAT_DIALOG_DATA,
          useValue: undefined
        },
        {
          provide: MatDialogRef,
          useValue: {
            close: jasmine.createSpy('close')
          }
        }
      ]
    })
      .compileComponents();

    fixture = TestBed.createComponent(UserFormComponent);
    component = fixture.componentInstance;
    fixture.detectChanges();
  });

  it('should create', () => {
    expect(component).toBeTruthy();
  });
  it('rejects mismatched passwords without sending a request', () => {
    const service = spyOn(TestBed.inject(AuthService), 'createAdmin');
    component.form.setValue({ name:'Ana', lastname:'Garcia', email:'ana@example.com', password:'Password123!', confirmation:'different' });
    component.save();
    expect(service).not.toHaveBeenCalled();
  });
  it('prevents duplicate submissions and omits password confirmation from the payload', () => {
    const pending = new Subject<any>();
    const service = spyOn(TestBed.inject(AuthService), 'createAdmin').and.returnValue(pending);
    component.form.setValue({ name:' Ana ', lastname:'Garcia', email:'ana@example.com', password:'Password123!', confirmation:'Password123!' });
    component.save(); component.save();
    expect(service).toHaveBeenCalledOnceWith({ name:'Ana', lastname:'Garcia', email:'ana@example.com', password:'Password123!' });
    pending.next({}); pending.complete();
    expect(TestBed.inject(MatDialogRef).close).toHaveBeenCalledWith(true);
  });
  it('displays duplicate email errors and permits retry', () => {
    spyOn(TestBed.inject(AuthService), 'createAdmin').and.returnValue(throwError(() => ({error:{detail:'Email already registered'}})));
    component.form.setValue({ name:'Ana', lastname:'Garcia', email:'ana@example.com', password:'Password123!', confirmation:'Password123!' });
    component.save();
    expect(component.error).toContain('ya está registrado');
    expect(component.saving).toBeFalse();
  });
});
