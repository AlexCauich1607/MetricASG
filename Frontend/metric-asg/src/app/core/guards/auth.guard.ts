import { inject } from '@angular/core';
import { CanActivateFn, Router } from '@angular/router';
import { SessionService } from '../../shared/class/temporalStorage';
import { LogoutStateService } from '../../services/logout-state.service';
import { AuthSessionManager } from '../services/auth-session-manager.service';

function evaluateAuth(router: Router, logoutState: LogoutStateService): boolean {
  if (logoutState.isLoggingOut()) {
    router.navigate(['/home']);
    return false;
  }

  if (!SessionService.hasActiveSession()) {
    router.navigate(['/login']);
    return false;
  }

  return true;
}

export const authGuard: CanActivateFn = () => {
  const router = inject(Router);
  const logoutState = inject(LogoutStateService);
  const sessionManager = inject(AuthSessionManager);

  const status = SessionService.status();
  if (status === 'initializing' || status === 'restoring') {
    return sessionManager.whenReady().then(() => evaluateAuth(router, logoutState));
  }

  return evaluateAuth(router, logoutState);
};
