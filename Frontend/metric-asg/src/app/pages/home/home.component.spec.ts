import { ComponentFixture, TestBed } from '@angular/core/testing';
import { MatIconRegistry } from '@angular/material/icon';
import { DomSanitizer } from '@angular/platform-browser';
import { provideRouter } from '@angular/router';

import { HomeComponent } from './home.component';

describe('HomeComponent', () => {
  let component: HomeComponent;
  let fixture: ComponentFixture<HomeComponent>;
  let errorSpy: jasmine.Spy;

  beforeEach(async () => {
    errorSpy = spyOn(console, 'error').and.callThrough();

    await TestBed.configureTestingModule({
      imports: [
        HomeComponent
      ],
      providers: [
        provideRouter([])
      ]
    })
    .compileComponents();

    const iconRegistry = TestBed.inject(MatIconRegistry);
    const sanitizer = TestBed.inject(DomSanitizer);
    iconRegistry.addSvgIconLiteral(
      'metrics',
      sanitizer.bypassSecurityTrustHtml('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"></svg>')
    );

    fixture = TestBed.createComponent(HomeComponent);
    component = fixture.componentInstance;
    fixture.detectChanges();
  });

  it('should create without missing metrics svgIcon error', () => {
    expect(component).toBeTruthy();
    const iconErrors = errorSpy.calls.allArgs().filter(args =>
      args.some(arg => String(arg).includes('metrics'))
    );
    expect(iconErrors.length).toBe(0);
  });
});