import { HttpContextToken } from '@angular/common/http';

// A provisional bootstrap token must not trigger a nested cookie refresh.
export const SKIP_AUTH_REFRESH = new HttpContextToken<boolean>(() => false);
