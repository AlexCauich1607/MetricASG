import { Component, ChangeDetectionStrategy } from '@angular/core';
import { NavigationEnd, Router, RouterOutlet } from '@angular/router';
import { NavbarComponent } from './shared/navbar/navbar.component';
import { FooterComponent } from './shared/footer/footer.component';

@Component({
  selector: 'app-root',
  standalone: true,
  imports: [
    NavbarComponent,
    FooterComponent,
    RouterOutlet
  ],
  templateUrl: './app.component.html',
  changeDetection: ChangeDetectionStrategy.Eager,
  styleUrl: './app.component.css'
})
export class AppComponent {
  title = 'metric-asg';
  showNavbar = true;

  constructor(private router: Router) {
    this.showNavbar = !this.isProtectedUrl(this.router.url);

    this.router.events.subscribe(event => {
      if (event instanceof NavigationEnd) {
        this.showNavbar = !this.isProtectedUrl(event.urlAfterRedirects);
      }
    });
  }

  private isProtectedUrl(url: string): boolean {
    const path = (url || '/').split(/[?#]/)[0];
    const firstSegment = path.split('/').filter(Boolean)[0] ?? '';
    return firstSegment === 'admin' || firstSegment === 'user';
  }
}
