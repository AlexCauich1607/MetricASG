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
});
