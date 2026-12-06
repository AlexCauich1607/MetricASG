# Manejo de sesiones y tokens

## 1. Estrategia de autenticacion

MetricASG utiliza dos tipos de JWT:

- Access token de corta duracion.
- Refresh token asociado a una sesion persistida.

Los dos tipos de credenciales tienen propositos diferentes
y no pueden utilizarse indistintamente.

La autenticacion y autorizacion del backend constituyen
la fuente de verdad sobre el estado de la cuenta y sus permisos.

## 2. Access token

El access JWT incluye el claim `token_use` con valor `access`.

El backend verifica:

- Firma y algoritmo configurados.
- Expiracion obligatoria.
- Proposito de la credencial.
- Identidad valida del usuario.
- Existencia y estado activo de la cuenta.

Los permisos se determinan mediante el estado actual del usuario
en la base de datos y no exclusivamente mediante el rol del JWT.

Los refresh tokens no pueden utilizarse como credenciales Bearer
para acceder a recursos protegidos.

### Angular

El access token se conserva en `sessionStorage`.

Esta decision mantiene la compatibilidad con los guards actuales,
que comprueban la existencia de la sesion de forma sincrona.

Una futura migracion a almacenamiento exclusivamente en memoria
debera contemplar la restauracion inicial de sesiones.

### Flutter

El cliente movil utiliza su almacenamiento seguro de sesiones
y su coordinacion de estado de autenticacion.

La persistencia local debe respetar los cambios de generacion
de sesion para evitar restaurar credenciales obsoletas.

## 3. Refresh token

El refresh JWT incluye:

- `token_use` con valor `refresh`.
- Identidad del usuario.
- Expiracion obligatoria.
- Identificador `jti` con formato UUID canonico.

El identificador se encuentra asociado a una sesion persistida
en la tabla `refresh_sessions`.

La renovacion exige una sesion existente, perteneciente al
usuario correspondiente, no revocada y no expirada.

### Transporte

El backend entrega el refresh token mediante una cookie:

- Nombre: `refresh_token`.
- HttpOnly.
- Secure en produccion.
- SameSite=Lax.
- Duracion determinada por la configuracion del backend.

El refresh token no se incluye en el cuerpo JSON de login
ni de renovacion.

Angular utiliza peticiones con credenciales habilitadas.

Flutter procesa la cabecera Set-Cookie y conserva la credencial
mediante su almacenamiento seguro para las peticiones posteriores.

## 4. Rotacion de sesiones

Cada renovacion satisfactoria:

1. Valida el JWT de renovacion.
2. Adquiere el bloqueo transaccional de la cuenta.
3. Revalida la credencial despues de adquirir el bloqueo.
4. Consulta el estado actualizado de la sesion.
5. Revoca la sesion anterior.
6. Genera las nuevas credenciales.
7. Registra la nueva sesion.
8. Confirma la transaccion.

La reutilizacion posterior de una sesion revocada se rechaza
mediante HTTP 401.

Dos renovaciones concurrentes del mismo token no deben
generar dos sesiones sucesoras validas.

## 5. Coordinacion transaccional

Login, refresh, cambio de contrasena y logout coordinan
las operaciones sobre una misma cuenta mediante bloqueos
de fila PostgreSQL SELECT FOR UPDATE.

Las decisiones dependientes del estado de la cuenta se realizan
despues de adquirir el bloqueo y recuperar el estado actualizado.

El helper de emision de refresh tokens no confirma
transacciones de forma independiente.

Las operaciones exitosas confirman los cambios correspondientes
mediante una unica transaccion.

Ante excepciones durante las escrituras se ejecuta rollback.

Los eventos de auditoria de login fallido conservan su
persistencia conforme al comportamiento existente.

Las operaciones de lectura rechazadas o idempotentes pueden
mantener el bloqueo hasta el cierre de la sesion SQLAlchemy.

La dependencia get_db utiliza un bloque finally para cerrar
la sesion al finalizar el ciclo de vida de la solicitud.

## 6. Cambio de contrasena

El cambio de contrasena exige validar la cuenta y la
contrasena anterior bajo el bloqueo transaccional del usuario.

La operacion incluye en una misma transaccion:

- Actualizacion del hash de contrasena.
- Revocacion de todas las sesiones de refresh no revocadas
  pertenecientes al usuario.
- Registro del evento de auditoria.
- Confirmacion de los cambios.

Las sesiones de otros usuarios no se modifican.

Una contrasena anterior incorrecta no provoca revocaciones.

Si la operacion falla durante la escritura o auditoria,
los cambios deben revertirse.

La coordinacion con login y refresh evita que una operacion
concurrente basada en credenciales anteriores deje sesiones
de renovacion activas despues del cambio de contrasena.

## 7. Logout

El endpoint `/api/auth/logout` revoca la sesion correspondiente
al refresh token recibido y elimina la cookie.

La operacion es idempotente.

Una cookie ausente, invalida o correspondiente a una sesion
ya revocada no genera una nueva revocacion.

Angular elimina los datos locales de sessionStorage.

Flutter elimina los datos locales mediante su gestion de sesion.

La revocacion es individual y no implica revocar automaticamente
todas las sesiones de la cuenta ni una familia completa de tokens.

## 8. Compatibilidad HTTP

Se conservan los contratos existentes:

| Endpoint | Respuesta satisfactoria |
| --- | --- |
| POST /api/auth/login | access_token, token_type, user |
| POST /api/auth/refresh-token | token |
| POST /api/auth/change-password | success |
| POST /api/auth/logout | success |

Login y refresh entregan adicionalmente la cookie de renovacion.

Las credenciales invalidas, expiradas, revocadas o de proposito
incorrecto reciben HTTP 401 en los recursos que las requieren.

El comportamiento idempotente de logout se conserva.

No se requieren migraciones de base de datos para HU-068.

## 9. Consideraciones de despliegue

Los JWT legados sin el claim obligatorio token_use dejan de
ser aceptados por la implementacion corregida.

Los usuarios con credenciales anteriores deben autenticarse
nuevamente despues del despliegue.

No se modifican las duraciones configuradas de los tokens,
los endpoints ni los nombres de las cookies.

No se introduce una rotacion obligatoria de la clave JWT
como parte de HU-068.

## 10. Riesgos residuales y alcance

RR-068-01:
Los access JWT emitidos antes de cambiar la contrasena
pueden continuar siendo validos hasta su expiracion,
siempre que la cuenta siga activa y autorizada.

RR-068-02:
Los JWT legados requieren nueva autenticacion.

RR-068-03:
El logout de una sesion previamente rotada no revoca
automaticamente la sesion sucesora.

RR-068-04:
La reactivacion administrativa y la reutilizacion de
credenciales anteriores requieren evaluacion adicional.

RR-068-05:
La perdida de conexion durante COMMIT y la incertidumbre
sobre su resultado no estan cubiertas por las pruebas actuales.

RR-068-06:
Las carreras entre servicios fueron verificadas mediante
conexiones PostgreSQL independientes.

La concurrencia HTTP de extremo a extremo y la liberacion
dinamica de bloqueos al finalizar las solicitudes requieren
validacion adicional.

RR-068-07:
La compatibilidad focalizada de Angular y Flutter no sustituye
las pruebas de integracion contra el backend real.

RR-068-08:
El tipo de respuesta del cambio de contrasena en Angular
presenta una inconsistencia preexistente que requiere revision.

## 11. Evidencia de verificacion HU-068

Fecha de ejecucion: 2026-12-05.

| Componente | Suites | Casos aprobados |
| --- | ---: | ---: |
| Backend | 10 | 149 |
| Angular | 4 | 44 |
| Flutter | 3 | 31 |
| Total | 17 | 224 |

La regresion focalizada del backend incluye los contratos
publicos de HU-067, autenticacion, autorizacion, auditoria,
validacion JWT, atomicidad y concurrencia de sesiones.

Los cinco escenarios concurrentes comprobaron la espera
efectiva del bloqueo sobre PostgreSQL con READ COMMITTED.

Las pruebas de atomicidad utilizan inyeccion controlada
de excepciones y fallos anteriores a la confirmacion.

Los resultados corresponden a pruebas focalizadas.
No representan una medicion de cobertura estructural ni
una certificacion integral de seguridad del sistema.

Las advertencias preexistentes del backend se conservan
como observaciones para su tratamiento posterior.

## 12. Trabajo futuro

- Evaluar almacenamiento del access token en memoria en Angular.
- Revisar la coordinacion de sesiones en los clientes.
- Evaluar la invalidacion inmediata de access tokens.
- Revisar la politica de reactivacion de cuentas.
- Evaluar revocacion de familias de refresh tokens.
- Completar pruebas de integracion HTTP y cobertura.
