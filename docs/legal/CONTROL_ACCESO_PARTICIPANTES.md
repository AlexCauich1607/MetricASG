# Control de Acceso y Aprovisionamiento de Participantes (DEC-R07-09-A)

## Decisión aprobada
- **DEC-R07-09, opción A:** Restringir el registro público mediante `PUBLIC_REGISTRATION_ENABLED=false` en el Backend (`POST /api/auth/register` devuelve `403 Forbidden`) y aprovisionar cuentas de participantes autorizados mediante los endpoints administrativos existentes.

## Procedimiento operativo de participantes

1. **Creación de cuentas autorizadas (sin endpoint público adicional):**
   - El administrador de plataforma se autentica (`POST /api/auth/login`) y crea las cuentas autorizadas mediante `POST /api/users/` (requiere `require_admin`) o `POST /api/auth/create-admin` (requiere `require_admin`).
2. **Asignación de empresa y roles:**
   - Mediante los contratos existentes de empresas, membresías (`COMPANY_ADMIN`, `COMPANY_MEMBER`) e invitaciones empresariales legítimas (`POST /api/company-invitations`), las cuales solo operan sobre cuentas autorizadas sin habilitar registro público indirecto.
3. **Entrega segura de credenciales:**
   - Entregar credenciales iniciales por canal privado fuera del repositorio, logs y paquetes de evidencias; el participante debe cambiar su contraseña al primer acceso (`/api/auth/change-password`).
4. **Revocación de acceso y cierre:**
   - Desactivar cuentas (`active=false`) mediante gestión administrativa de usuarios cuando concluya la participación o al cierre definitivo del entorno temporal.
