# Matriz Ejecutable de Cobertura E2E Conectada (GATE-R07)

Reconcilia las pruebas conectadas existentes sin duplicar cobertura previamente acreditada:

| Dominio funcional | Suite / Archivo | Estado | Observaciones |
| :--- | :--- | :--- | :--- |
| Autenticación, sesiones, CSRF y no reactivación tras logout | `e2e/preprod-connected.spec.ts` | Lista (B3.5B) | Verifica `POST /api/auth/login`, ausencia de tokens en `localStorage`/`sessionStorage`, `POST /api/auth/logout` y bloqueo de `/user/company-settings` post-logout. |
| Empresas, membresías e invitaciones | `e2e/hu077-notification-center.connected.spec.ts` | Existente (reutilizada) | Cubre invitación por `COMPANY_ADMIN`, recepción por usuario autorizado y aislamiento. |
| Administración de empresas | `e2e/hu079-admin-companies.connected.spec.ts` | Existente (reutilizada) | Cubre panel administrativo de empresas conectado. |
| Notificaciones | `e2e/hu077-notification-center.connected.spec.ts` | Existente (reutilizada) | Cubre badge, marcado como leída y persistencia tras recarga. |
| Evaluaciones, evidencias y resultados/reportes | `e2e/preprod-connected.spec.ts` + `k6/preprod_load.js` + validación manual guiada B3.5B | Parcial (B3.5B) | Endpoints `/api/methodologies/`, `/api/evaluations/{id}/evidences`, `/api/evaluations/{id}/report/pdf` validados en flujo conectado. |

## Ejecución en B3.5B (local o remoto)

```powershell
cd Frontend\metric-asg
$env:E2E_CONNECTED = "1"
$env:PLAYWRIGHT_BASE_URL = "http://127.0.0.1:8080"
$env:E2E_USER_EMAIL = "<usuario_sintetico>"
$env:E2E_USER_PASSWORD = "<password_sintetico>"
npx playwright test --config=playwright.preprod.config.ts
```
