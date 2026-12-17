import { SimpleChange } from '@angular/core';
import { TestBed } from '@angular/core/testing';
import { UserAvatarComponent } from './user-avatar.component';

function createPngDataUri(width: number, height: number): string {
  const canvas = document.createElement('canvas');
  canvas.width = width;
  canvas.height = height;
  const ctx = canvas.getContext('2d');
  if (ctx) {
    ctx.fillStyle = '#00245d';
    ctx.fillRect(0, 0, width, height);
  }
  return canvas.toDataURL('image/png');
}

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

  it('centers and clips square, landscape, and portrait images in a 36x36 circle', async () => {
    await TestBed.configureTestingModule({
      imports: [UserAvatarComponent]
    }).compileComponents();

    const cases: Array<[number, number]> = [
      [24, 24],
      [60, 20],
      [20, 60]
    ];

    for (const [w, h] of cases) {
      const fixture = TestBed.createComponent(UserAvatarComponent);
      fixture.componentInstance.name = 'Ana';
      fixture.componentInstance.lastname = 'García';
      fixture.componentInstance.photo = createPngDataUri(w, h);
      fixture.detectChanges();

      const host = fixture.nativeElement as HTMLElement;
      const img = host.querySelector('.user-avatar__img') as HTMLImageElement;
      expect(img).toBeTruthy();

      const hostRect = host.getBoundingClientRect();
      const imgRect = img.getBoundingClientRect();
      const hostStyle = getComputedStyle(host);
      const imgStyle = getComputedStyle(img);

      expect(Math.round(hostRect.width)).toBe(36);
      expect(Math.round(hostRect.height)).toBe(36);
      expect(Math.round(imgRect.width)).toBe(36);
      expect(Math.round(imgRect.height)).toBe(36);
      expect(Math.abs(imgRect.left - hostRect.left)).toBeLessThanOrEqual(1);
      expect(Math.abs(imgRect.top - hostRect.top)).toBeLessThanOrEqual(1);
      expect(hostStyle.borderRadius).toBe('50%');
      expect(hostStyle.overflow).toBe('hidden');
      expect(imgStyle.objectFit).toBe('cover');
      expect(imgStyle.objectPosition).toBe('50% 50%');
      fixture.destroy();
    }
  });

  it('centers fallback initials when no photo is provided', async () => {
    await TestBed.configureTestingModule({
      imports: [UserAvatarComponent]
    }).compileComponents();

    const fixture = TestBed.createComponent(UserAvatarComponent);
    fixture.componentInstance.name = 'Carlos';
    fixture.componentInstance.lastname = 'López';
    fixture.detectChanges();

    const host = fixture.nativeElement as HTMLElement;
    const hostStyle = getComputedStyle(host);
    expect(host.textContent?.trim()).toBe('CL');
    expect(hostStyle.display).toBe('inline-flex');
    expect(hostStyle.alignItems).toBe('center');
    expect(hostStyle.justifyContent).toBe('center');
    fixture.destroy();
  });
});
