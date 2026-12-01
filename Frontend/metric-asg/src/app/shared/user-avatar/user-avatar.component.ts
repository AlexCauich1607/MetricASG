import { Component, Input } from '@angular/core';

@Component({
  selector: 'app-user-avatar',
  standalone: true,
  template: `<span aria-hidden="true">{{ initials }}</span>`,
  styles: [`:host { display: inline-grid; place-items: center; flex: 0 0 36px; width: 36px; height: 36px; border-radius: 50%; background: #e1ebf6; color: var(--asg-color-brand-primary); font-size: var(--asg-font-size-xs, .75rem); font-weight: 600; }`]
})
export class UserAvatarComponent {
  @Input() name: string | null | undefined;
  @Input() lastname: string | null | undefined;
  @Input() email: string | null | undefined;

  get initials(): string {
    const first = this.name?.trim();
    const last = this.lastname?.trim();
    const letters = [first, last].filter(Boolean).map(value => Array.from(value!)[0]).join('');
    return (letters || Array.from(this.email?.trim() || '?')[0]).toUpperCase();
  }
}
