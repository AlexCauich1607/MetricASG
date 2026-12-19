# Aviso de Privacidad — Entorno de Preproducción MetricASG

> **[BORRADOR — PENDIENTE DE VALIDACIÓN HUMANA Y LEGAL]**
> No publicar como documento definitivo hasta completar y validar los campos marcados como `[PENDIENTE DE VALIDACIÓN]`.

## 1. Identidad del responsable y naturaleza del entorno

- **Responsable / Institución titular:** `[PENDIENTE DE VALIDACIÓN: Razón social o institución titular]`
- **Domicilio:** `[PENDIENTE DE VALIDACIÓN: Domicilio oficial]`
- **Contacto de privacidad:** `[PENDIENTE DE VALIDACIÓN: Correo o mecanismo oficial de contacto]`
- **Jurisdicción y fundamento jurídico aplicable:** `[PENDIENTE DE VALIDACIÓN: Marco normativo y fundamento jurídico]`

Este entorno corresponde a una **instancia temporal académica y demostrativa de preproducción** (DEC-R07-04-A). **No está destinado al tratamiento de datos personales reales ni información empresarial confidencial real.**

## 2. Datos tratados en el entorno (mecanismos técnicos verificados)

De acuerdo con la arquitectura actual de MetricASG:

1. **Registro y autenticación (`/api/auth/*`):** nombre, apellido, puesto, correo electrónico, teléfono y contraseña almacenada mediante hash seguro (`Backend/app/controllers/auth_controller.py`).
2. **Sesiones y cookies (`csrf.py`, `auth_controller.py`):**
   - Cookie `refresh_token` (`HttpOnly`, `Secure=true`, `SameSite=Lax`).
   - Cookie `csrf_token` (doble envío CSRF junto con cabecera `X-CSRF-Token`).
   - Token de acceso JWT en memoria/autorización Bearer.
3. **Evaluaciones y evidencias (`/data/evidences`):** respuestas ASG y archivos de evidencia (hasta 10 MiB por archivo) almacenados en volumen privado.
4. **Correo electrónico (`email_outbox` + Amazon SES):** invitaciones y notificaciones cifradas en cola transaccional (`OUTBOX_ENCRYPTION_KEY`) enviadas por SMTP STARTTLS (puerto 587) únicamente a cuentas/destinatarios autorizados.
5. **Módulo de IA opcional (Gemini):** deshabilitado en pruebas de carga/regresión (`AI_ENABLED=false`). Cuando se habilite en aceptación controlada, únicamente se procesarán textos sintéticos sin datos personales o empresariales reales.

## 3. Regla de datos sintéticos

Los participantes autorizados deberán utilizar exclusivamente datos sintéticos o ficticios durante las pruebas de preproducción.
