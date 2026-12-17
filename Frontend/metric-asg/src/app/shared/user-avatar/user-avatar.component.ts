import { Component, Input, OnChanges, SimpleChanges } from '@angular/core';

const DATA_URI_PATTERN = /^data:image\/(?:jpeg|jpg|png|webp|gif);base64,[A-Za-z0-9+/=\s]+$/i;
const RAW_BASE64_PATTERN = /^[A-Za-z0-9+/=\s]+$/;

@Component({
  selector: 'app-user-avatar',
  standalone: true,
  template: `
    @if (imageSrc) {
      <img
        class="user-avatar__img"
        [src]="imageSrc"
        [alt]="altText"
        (error)="onImageError()" />
    } @else {
      <span aria-hidden="true">{{ initials }}</span>
    }
  `,
  styles: [`
    :host {
      display: inline-flex;
      align-items: center;
      justify-content: center;
      flex: 0 0 36px;
      width: 36px;
      height: 36px;
      border-radius: 50%;
      overflow: hidden;
      background: var(--asg-color-surface-blue, #e1ebf6);
      color: var(--asg-color-brand-primary);
      font-size: var(--asg-font-size-xs, .75rem);
      font-weight: var(--asg-font-weight-semibold, 600);
      line-height: 1;
      vertical-align: middle;
    }

    .user-avatar__img {
      width: 100%;
      height: 100%;
      min-width: 0;
      min-height: 0;
      max-width: none;
      max-height: none;
      object-fit: cover;
      object-position: center;
      display: block;
    }
  `]
})
export class UserAvatarComponent implements OnChanges {
  @Input() name: string | null | undefined;
  @Input() lastname: string | null | undefined;
  @Input() email: string | null | undefined;
  @Input() photo: string | null | undefined;

  imageFailed = false;

  ngOnChanges(changes: SimpleChanges): void {
    if (changes['photo']) {
      this.imageFailed = false;
    }
  }

  onImageError(): void {
    this.imageFailed = true;
  }

  get altText(): string {
    const fullName = [this.name, this.lastname]
      .filter((value): value is string => Boolean(value?.trim()))
      .map(value => value.trim())
      .join(' ');
    return fullName ? `Foto de ${fullName}` : 'Foto de perfil';
  }

  get imageSrc(): string | null {
    if (this.imageFailed || !this.photo) {
      return null;
    }

    const trimmed = this.photo.trim();
    if (!trimmed) {
      return null;
    }

    if (DATA_URI_PATTERN.test(trimmed)) {
      return trimmed;
    }

    if (RAW_BASE64_PATTERN.test(trimmed)) {
      return `data:image/jpeg;base64,${trimmed}`;
    }

    return null;
  }

  get initials(): string {
    const first = this.name?.trim();
    const last = this.lastname?.trim();
    const letters = [first, last].filter(Boolean).map(value => Array.from(value!)[0]).join('');
    return (letters || Array.from(this.email?.trim() || '?')[0]).toUpperCase();
  }
}
