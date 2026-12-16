import { SimpleChange } from '@angular/core';
import { UserAvatarComponent } from './user-avatar.component';

describe('UserAvatarComponent', () => {
  it('uses the first letters of both names', () => {
    const avatar = new UserAvatarComponent();
    avatar.name = ' Ana '; avatar.lastname = ' García ';
    expect(avatar.initials).toBe('AG');
  });
  it('handles missing names and email', () => {
    const avatar = new UserAvatarComponent();
    avatar.email = 'ana@example.com';
    expect(avatar.initials).toBe('A');
    avatar.email = null;
    expect(avatar.initials).toBe('?');
  });
  it('accepts valid base64 and data URI photos and rejects unsafe values', () => {
    const avatar = new UserAvatarComponent();
    avatar.name = 'Ana';
    avatar.lastname = 'García';

    avatar.photo = 'AQID';
    expect(avatar.imageSrc).toBe('data:image/jpeg;base64,AQID');
    expect(avatar.altText).toBe('Foto de Ana García');

    avatar.photo = 'data:image/png;base64,AQID';
    expect(avatar.imageSrc).toBe('data:image/png;base64,AQID');

    avatar.photo = 'javascript:alert(1)';
    expect(avatar.imageSrc).toBeNull();

    avatar.photo = 'https://example.com/photo.jpg';
    expect(avatar.imageSrc).toBeNull();
  });
  it('falls back to initials on image error and resets when photo changes', () => {
    const avatar = new UserAvatarComponent();
    avatar.photo = 'AQID';
    expect(avatar.imageSrc).toBe('data:image/jpeg;base64,AQID');

    avatar.onImageError();
    expect(avatar.imageSrc).toBeNull();

    avatar.photo = 'BAUG';
    avatar.ngOnChanges({ photo: new SimpleChange('AQID', 'BAUG', false) });
    expect(avatar.imageSrc).toBe('data:image/jpeg;base64,BAUG');
  });
});
