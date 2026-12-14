import { TestBed } from '@angular/core/testing';
import { NavigationEnd, provideRouter, Router } from '@angular/router';
import { Subject } from 'rxjs';
import { AppComponent } from './app.component';

describe('AppComponent', () => {
  beforeEach(async () => {
    await TestBed.configureTestingModule({
      imports: [
        AppComponent
      ],
      providers: [
        provideRouter([])
      ]
    }).compileComponents();
  });

  it('should create the app', () => {
    const fixture = TestBed.createComponent(AppComponent);
    const app = fixture.componentInstance;
    expect(app).toBeTruthy();
  });

  it(`should have as title 'metric-asg'`, () => {
    const fixture = TestBed.createComponent(AppComponent);
    const app = fixture.componentInstance;
    expect(app.title).toEqual('metric-asg');
  });

  it('should classify navbar visibility using urlAfterRedirects and route segments', () => {
    const events$ = new Subject<NavigationEnd>();
    const router = TestBed.inject(Router);
    spyOnProperty(router, 'events', 'get').and.returnValue(events$.asObservable());

    const fixture = TestBed.createComponent(AppComponent);
    const app = fixture.componentInstance;

    expect(app.showNavbar).toBeTrue();

    // Guard redirect from /user/home to /login must keep public navbar visible
    events$.next(new NavigationEnd(1, '/user/home', '/login'));
    expect(app.showNavbar).toBeTrue();

    // Legacy redirect from /evaluation to /user/evaluation must hide public navbar
    events$.next(new NavigationEnd(2, '/evaluation', '/user/evaluation'));
    expect(app.showNavbar).toBeFalse();

    // Admin route with query params and fragment must hide public navbar
    events$.next(new NavigationEnd(3, '/admin/dashboard?tab=1#top', '/admin/dashboard?tab=1#top'));
    expect(app.showNavbar).toBeFalse();

    // Segment check: /users is not /user
    events$.next(new NavigationEnd(4, '/users', '/users'));
    expect(app.showNavbar).toBeTrue();
  });
});