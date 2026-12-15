import { inject } from '@angular/core';
import { CanActivateFn, Router } from '@angular/router';
import { SessionService } from '../../shared/class/temporalStorage';
import { AuthSessionManager } from '../services/auth-session-manager.service';

function evaluateUser(router: Router): boolean {
  if (
    !SessionService.hasActiveSession() ||
    SessionService.getSessionItem('role') !== 'user'
  ) {
    router.navigate(['/']);
    return false;
  }

  return true;
}

export const userGuard: CanActivateFn = () => {
  const router = inject(Router);
  const sessionManager = inject(AuthSessionManager);

  const status = SessionService.status();
  if (status === 'initializing' || status === 'restoring') {
    return sessionManager.whenReady().then(() => evaluateUser(router));
  }

  return evaluateUser(router);
};
