import { inject, Injectable, InjectionToken, OnDestroy } from '@angular/core';
import { firstValueFrom, from, Observable, Subject } from 'rxjs';

export type MultiTabAuthEventType =
  | 'LOGIN'
  | 'LOGOUT'
  | 'REFRESHED'
  | 'IDENTITY_CHANGED';

export interface MultiTabAuthEvent {
  type: MultiTabAuthEventType;
  tabId: string;
  generation: number;
  userId?: number | string | null;
  timestamp: number;
}

export interface AuthCoordinationLock {
  runExclusive<T>(operation: () => Promise<T>, signal?: AbortSignal): Promise<T>;
  runExclusiveObservable<T>(factory: () => Observable<T>): Observable<T>;
}

const CHANNEL_NAME = 'metricasg_auth_coord';
const AUTH_COOKIE_LOCK_NAME = 'metricasg_auth_cookie_op';

export const WEB_LOCKS_COORDINATION_LOCK: AuthCoordinationLock = {
  runExclusive<T>(operation: () => Promise<T>, signal?: AbortSignal): Promise<T> {
    if (typeof navigator !== 'undefined' && navigator.locks?.request) {
      return navigator.locks.request(
        AUTH_COOKIE_LOCK_NAME,
        { mode: 'exclusive', ...(signal ? { signal } : {}) },
        () => operation()
      );
    }
    return operation();
  },
  runExclusiveObservable<T>(factory: () => Observable<T>): Observable<T> {
    if (typeof navigator !== 'undefined' && navigator.locks?.request) {
      return from(
        navigator.locks.request(
          AUTH_COOKIE_LOCK_NAME,
          { mode: 'exclusive' },
          () => firstValueFrom(factory())
        )
      );
    }
    return factory();
  }
};

export const PASSTHROUGH_AUTH_LOCK: AuthCoordinationLock = {
  runExclusive<T>(operation: () => Promise<T>, _signal?: AbortSignal): Promise<T> {
    return operation();
  },
  runExclusiveObservable<T>(factory: () => Observable<T>): Observable<T> {
    return factory();
  }
};

export const AUTH_COORDINATION_LOCK = new InjectionToken<AuthCoordinationLock>(
  'AUTH_COORDINATION_LOCK',
  {
    providedIn: 'root',
    factory: () => WEB_LOCKS_COORDINATION_LOCK
  }
);

@Injectable({
  providedIn: 'root'
})
export class MultiTabAuthService implements OnDestroy {
  readonly tabId =
    typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function'
      ? crypto.randomUUID()
      : `tab-${Math.random().toString(36).slice(2)}`;

  private readonly lock = inject(AUTH_COORDINATION_LOCK);
  private channel: BroadcastChannel | null = null;
  private readonly eventSubject = new Subject<MultiTabAuthEvent>();
  readonly events$ = this.eventSubject.asObservable();

  constructor() {
    if (typeof BroadcastChannel !== 'undefined') {
      this.channel = new BroadcastChannel(CHANNEL_NAME);
      this.channel.onmessage = (msg: MessageEvent<MultiTabAuthEvent>) => {
        const data = msg?.data;
        if (!data || data.tabId === this.tabId) {
          return;
        }
        // Only accept minimal coordination metadata; never process tokens/secrets.
        this.eventSubject.next({
          type: data.type,
          tabId: String(data.tabId),
          generation: Number(data.generation) || 0,
          userId: data.userId ?? null,
          timestamp: Number(data.timestamp) || Date.now()
        });
      };
    }
  }

  get supportsWebLocks(): boolean {
    return typeof navigator !== 'undefined' && Boolean(navigator.locks?.request);
  }

  get supportsBroadcastChannel(): boolean {
    return this.channel !== null;
  }

  broadcast(
    type: MultiTabAuthEventType,
    generation: number,
    userId?: number | string | null
  ): void {
    if (!this.channel) {
      return;
    }
    const payload: MultiTabAuthEvent = {
      type,
      tabId: this.tabId,
      generation,
      userId: userId ?? null,
      timestamp: Date.now()
    };
    this.channel.postMessage(payload);
  }

  runWithAuthLock<T>(operation: () => Promise<T>, signal?: AbortSignal): Promise<T> {
    return this.lock.runExclusive(operation, signal);
  }

  runWithAuthLockObservable<T>(factory: () => Observable<T>): Observable<T> {
    return this.lock.runExclusiveObservable(factory);
  }

  ngOnDestroy(): void {
    this.channel?.close();
    this.channel = null;
    this.eventSubject.complete();
  }
}
