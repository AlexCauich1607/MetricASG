import { TestBed } from '@angular/core/testing';
import { UsersSkeletonComponent } from './users-skeleton.component';
describe('UsersSkeletonComponent', () => {
  it('renders four metric placeholders and five directory rows', async () => {
    await TestBed.configureTestingModule({ imports: [UsersSkeletonComponent] }).compileComponents();
    const fixture = TestBed.createComponent(UsersSkeletonComponent);
    fixture.detectChanges();
    expect(fixture.nativeElement.querySelectorAll('.users-loading-metrics > div').length).toBe(4);
    expect(fixture.nativeElement.querySelectorAll('.users-loading-row').length).toBe(5);
  });
});
