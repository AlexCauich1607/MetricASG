import { ComponentFixture, TestBed } from '@angular/core/testing';
import { MatDialogModule } from '@angular/material/dialog';

import { ProfilePhotoComponent } from './profile-photo.component';

describe('ProfilePhotoComponent', () => {
  let component: ProfilePhotoComponent;
  let fixture: ComponentFixture<ProfilePhotoComponent>;

  beforeEach(async () => {
    await TestBed.configureTestingModule({
      imports: [
        ProfilePhotoComponent,
        MatDialogModule
      ]
    })
    .compileComponents();

    fixture = TestBed.createComponent(ProfilePhotoComponent);
    component = fixture.componentInstance;
    fixture.detectChanges();
  });

  it('crops the account photo without stretching it', () => {
    component.photo = 'AQID';
    fixture.detectChanges();
    const image = fixture.nativeElement.querySelector('img') as HTMLImageElement;
    expect(image).toBeTruthy();
    expect(getComputedStyle(image).objectFit).toBe('cover');
    expect(getComputedStyle(image).objectPosition).toBe('50% 50%');
  });

  it('should create', () => {
    expect(component).toBeTruthy();
  });
});
