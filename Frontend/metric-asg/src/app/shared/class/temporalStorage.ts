import { Injectable, signal } from '@angular/core';

export type SessionStatus =
  | 'initializing'
  | 'restoring'
  | 'authenticated'
  | 'unauthenticated'
  | 'refreshing'
  | 'logging_out'
  | 'transient_error';

const LEGACY_AUTH_STORAGE_KEYS = [
  'token',
  'access_token',
  'refresh_token',
  'user',
  'role',
  'id',
  'photo',
  'first-time'
] as const;

const MEMORY_STORE = new Map<string, unknown>();
const SESSION_STATUS = signal<SessionStatus>('unauthenticated');
let SESSION_GENERATION = 0;
let CREDENTIAL_VERSION = 0;
let EXPLICIT_LOGOUT = false;

export function clearLegacyAuthStorage(): void {
  if (typeof sessionStorage !== 'undefined') {
    for (const key of LEGACY_AUTH_STORAGE_KEYS) {
      sessionStorage.removeItem(key);
    }
  }
  if (typeof localStorage !== 'undefined') {
    for (const key of LEGACY_AUTH_STORAGE_KEYS) {
      localStorage.removeItem(key);
    }
  }
}

@Injectable({
  providedIn: 'root'
})
export class SessionService {
  static readonly status = SESSION_STATUS.asReadonly();

  static get sessionGeneration(): number {
    return SESSION_GENERATION;
  }

  static get credentialVersion(): number {
    return CREDENTIAL_VERSION;
  }

  static get explicitLogout(): boolean {
    return EXPLICIT_LOGOUT;
  }

  static setStatus(status: SessionStatus): void {
    SESSION_STATUS.set(status);
  }

  static establishSession(params: {
    token: string;
    id: unknown;
    role: unknown;
    user?: unknown;
    photo?: unknown;
  }): void {
    clearLegacyAuthStorage();
    EXPLICIT_LOGOUT = false;
    SESSION_GENERATION++;
    CREDENTIAL_VERSION = 1;
    MEMORY_STORE.set('token', params.token);
    MEMORY_STORE.set('id', params.id);
    MEMORY_STORE.set('role', params.role);
    if (params.user !== undefined) {
      MEMORY_STORE.set('user', params.user);
    }
    if (params.photo !== undefined) {
      MEMORY_STORE.set('photo', params.photo);
    }
    SESSION_STATUS.set('authenticated');
  }

  static advanceCredential(newToken: string): void {
    if (!newToken || EXPLICIT_LOGOUT) {
      return;
    }
    MEMORY_STORE.set('token', newToken);
    CREDENTIAL_VERSION++;
    if (SESSION_STATUS() !== 'logging_out') {
      SESSION_STATUS.set('authenticated');
    }
  }

  static hasActiveSession(): boolean {
    return Boolean(MEMORY_STORE.get('token')) && !EXPLICIT_LOGOUT;
  }

  setSessionItem(key: string, value: unknown): void {
    SessionService.setSessionItem(key, value);
  }

  static setSessionItem(key: string, value: unknown): void {
    if (value === null || value === undefined) {
      MEMORY_STORE.delete(key);
      return;
    }
    MEMORY_STORE.set(key, value);
    if (key === 'token') {
      EXPLICIT_LOGOUT = false;
      if (CREDENTIAL_VERSION === 0) {
        CREDENTIAL_VERSION = 1;
      }
      if (SESSION_STATUS() === 'unauthenticated' || SESSION_STATUS() === 'initializing') {
        SESSION_STATUS.set('authenticated');
      }
    }
  }

  getSessionItem(key: string): any {
    return SessionService.getSessionItem(key);
  }

  static getSessionItem(key: string): any {
    return MEMORY_STORE.has(key) ? MEMORY_STORE.get(key) : null;
  }

  removeSessionItem(key: string): void {
    SessionService.removeSessionItem(key);
  }

  static removeSessionItem(key: string): void {
    MEMORY_STORE.delete(key);
  }

  static logout(): void {
    EXPLICIT_LOGOUT = true;
    SESSION_GENERATION++;
    CREDENTIAL_VERSION = 0;
    for (const key of LEGACY_AUTH_STORAGE_KEYS) {
      MEMORY_STORE.delete(key);
    }
    MEMORY_STORE.delete('company');
    clearLegacyAuthStorage();
    SESSION_STATUS.set('unauthenticated');
  }

  static resetForTest(): void {
    EXPLICIT_LOGOUT = false;
    SESSION_GENERATION = 0;
    CREDENTIAL_VERSION = 0;
    MEMORY_STORE.clear();
    clearLegacyAuthStorage();
    SESSION_STATUS.set('unauthenticated');
  }
}
