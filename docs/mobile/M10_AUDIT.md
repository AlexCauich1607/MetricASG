# MetricASG Mobile — Auditoría Técnica M10 (Paridad Web vs Móvil)

**Fecha:** 2026-12-01
**Repositorio base:** `MetricASG-Mobile` (rama `feat/mobile-mvp`, commit `1dc6b6a`)
**Referencia visual/funcional:** `MetricASG/Frontend/metric-asg` y `Backend/app` (solo lectura)
**Objetivo:** Consolidar los hallazgos reales de estabilidad, diseño visual institucional, diseño adaptativo y paridad funcional para ejecutar M10.1 a M10.8 sin romper el MVP existente.

---

## 1. Causas Raíz Confirmadas (BUG-MOB-001 a BUG-MOB-008)

| ID | Severidad | Archivo(s) afectado(s) | Causa raíz verificada en código | Estrategia de corrección |
| --- | --- | --- | --- | --- |
| `BUG-MOB-001` | P0 | `indicator_evidences_panel.dart`, `app_router.dart`, `app.dart`, `evaluation_screen.dart` | Al abrir cámara nativa, Android puede destruir `MainActivity`. Al volver, `MetricAsgApp` reinicia en `/splash -> /home`, no llama `ImagePicker.retrieveLostData()` y pierde `evaluationId`, `indicatorId`, `ambitIndex` y `questionIndex`. | Persistir contexto de captura pendiente en `SharedPreferences` (`userId`, `companyId`, `evaluationId`, `indicatorId`, `ambitIndex`, `questionIndex`, `createdAt`), recuperar `retrieveLostData()` al restaurar sesión, validar coincidencia de usuario/empresa/respuesta guardada y subir sin duplicar. |
| `BUG-MOB-002` | P0 | `lib/core/session/company_context.dart` | `companyContextProvider` solo usa `ref.listen<AuthState>(authStateProvider, ...)` al construirse. Cuando `restoreSession()` completa antes de que el dashboard monte y observe `companyContextProvider`, el listener no dispara para el estado ya autenticado y queda `memberships = []`, `loading = false`, mostrando erróneamente estado sin empresas. | En la creación de `companyContextProvider`, inicializar `loading: auth.isAuthenticated` y disparar `loadMemberships()` si ya está autenticado; agregar control de generación para descartar respuestas obsoletas y evitar peticiones duplicadas. |
| `BUG-MOB-003` | P0 | `evaluation_controller.dart`, `evaluation_screen.dart` | Tras un fallo de `saveDraft` (`AutosaveStatus.error`), la recuperación dependía de tocar manualmente el chip pequeño o cambiar respuestas; no había reintento controlado al volver a primer plano (`AppLifecycleState.resumed`), al navegar entre preguntas o con backoff acotado, ni distinción clara entre respuestas locales y confirmadas en servidor. | Separar `localRevision` vs `savedRevision` y conteo confirmado, agregar recuperación automática acotada al volver a primer plano / navegar / reintentar, más banner/acción clara de reintento manteniendo compatibilidad con operaciones offline. |
| `BUG-MOB-004` | P1 | `dashboard_screen.dart`, `analysis_screen.dart` | Las tarjetas de ámbito mostraban el texto del nivel de madurez en gris neutro ignorando `ambit.maturityColor` (`#a6074c`, `#13b46e`, `#0a4057`), o confundían el acento de ámbito (`A`, `S`, `G`) con madurez. | Crear componente `MaturityBadge` siguiendo `ambit-card.component.scss`: pill con fondo `8%`, borde `20%`, punto `7px` y texto oscurecido legible con `maturityColor`, separado del color del ámbito (`colorHex`). |
| `BUG-MOB-005` | P0 | `profile_screen.dart`, `company_screen.dart`, `improvement_screen.dart` | `_showEditProfileDialog` (y diálogos equivalentes) creaban `TextEditingController` locales y llamaban `dispose()` síncronamente justo después de `await showDialog(...)`, mientras la animación de cierre del diálogo seguía escuchando los controladores (`_dependents.isEmpty` / `used after disposed`). | Migrar formularios modales a clases `StatefulWidget` dedicadas donde `State.dispose()` libere los controladores tras finalizar la ruta, protegiendo `mounted`, doble envío y preservación de errores recuperables. |
| `BUG-MOB-006` | P1 | `company_selector_sheet.dart`, `company_screen.dart` | `Crear empresa` solo aparecía cuando `memberships.isEmpty`; usuarios con al menos una empresa no veían la acción en el selector ni en Empresa. | Exponer `Crear empresa` tanto en `CompanySelectorSheet` como en `CompanyScreen` independientemente de cuántas membresías existan. |
| `BUG-MOB-007` | P1 | `company_selector_sheet.dart`, `company_screen.dart` | `Aceptar invitación` solo aparecía en onboarding sin empresas. | Exponer `Ingresar invitación` tanto en `CompanySelectorSheet` como en `CompanyScreen` para todos los usuarios autenticados. |
| `BUG-MOB-008` | P1 | `improvement_screen.dart`, `improvement_repository.dart` | La app solo ofrecía creación (`POST`) y cambio rápido de estado (`PATCH {status}`), sin edición completa de título, brecha, descripción, indicador, responsable, prioridad y fecha límite que el backend sí soporta en `PATCH /improvement-actions/{id}`. | Implementar modal/formulario compartido Crear/Editar acción con validación completa y control de rol (`COMPANY_ADMIN` / `ASG_MANAGER`). |

---

## 2. Discrepancias Verificadas (Web vs Backend vs Móvil)

1. **Período mostrado en Dashboard vs Resultados (Angular Web):**
   - `user-home.component.ts` calcula el período de 6 meses usando `month - 5` (`Junio – Noviembre 2026`).
   - `results.component.ts` calcula `month - 6` (`Mayo – Noviembre 2026`).
   - El backend únicamente persiste la fecha puntual de la evaluación (`evaluation.date`).
   - **Decisión M10:** En móvil mantener de forma consistente la ventana inclusiva de 6 meses (`month - 5`) entre Dashboard y Análisis/Resultados y documentar que proviene del período mostrado en Inicio.

2. **Delta histórico (-0.3 vs diferencia aparente de números redondeados):**
   - `evaluations_service.py` calcula `current["global_score"] - previous["global_score"]` sobre los valores float sin redondear de base de datos, mientras las vistas web/móvil formatean cada puntuación a 1 decimal (`toFixed(1)` / `toStringAsFixed(1)`).
   - **Decisión M10:** Mostrar siempre el `delta` calculado por backend sin recalcularlo en cliente desde números ya redondeados.

3. **Fuga de etiqueta de madurez en opciones del Autodiagnóstico:**
   - El MVP móvil mostraba `answer.maturityName` ("Básico", "Intermedio", "Avanzado") sobre el texto de cada opción.
   - Angular (`evaluation.component.html`) muestra únicamente `answer.text` para evitar sesgo en la respuesta.
   - **Decisión M10:** Eliminar la etiqueta `maturityName` de las tarjetas de respuesta y agregar el navegador lateral/inferior de preguntas por ámbito y componente.

---

## 3. Tokens Visuales Oficiales (Alineación con Web Angular)

- **Fondo institucional:** gradiente sutil con base `#F4F7F3`, acento radial superior izquierdo verde (`rgb(93 151 50 / 12%)`) y acento radial inferior derecho azul-índigo (`rgba(21, 6, 117, 0.14)`).
- **Tarjeta Global (`GlobalScoreCard`):** gradiente lineal `#00245D -> #123D73`, tipografía blanca, etiquetas `#D8E6F7`, anillo circular de progreso `#A6D47D`.
- **Ámbitos ASG (desde backend con fallback):** Ambiental `#37AB48`, Social `#1565C0`, Gobernanza `#4527A0`.
- **Niveles de Madurez (dinámicos desde backend, separados del color de ámbito):**
  - Básico `#A6074C`
  - Intermedio `#13B46E`
  - Avanzado `#0A4057`
- **Breakpoints adaptativos Material 3:**
  - Compacto (`< 600 dp`): `NavigationBar` inferior (Inicio, Empresa, Análisis ASG, Mejora).
  - Mediano (`600 – 899 dp`): layout con ancho máximo contenido y cuadrículas adaptativas; `NavigationBar` o `NavigationRail` según ancho.
  - Expandido (`>= 900 dp`, ej. Galaxy Tab S7 FE `753 dp` vertical / `1205 dp` horizontal): `NavigationRail` en horizontal (`>= 840-900 dp`), grillas de 2-3 columnas y vistas de detalle sin desperdicio de espacio.

---

## 4. Matriz de Paridad Funcional (Endpoints Reales Verificados)

| Área | Endpoint Backend | Estado en MVP (`1dc6b6a`) | Alcance M10 |
| --- | --- | --- | --- |
| Auth / Registro | `POST /api/auth/login`, `/register`, `/refresh-token`, `/logout`, `/change-password` | Login + Refresh + Logout | Añadir Registro (`RegisterScreen`) y Cambio de contraseña en Cuenta |
| Perfil / Cuenta | `GET/PUT /api/users/profile/me` | Edición básica en modal con crash (`BUG-MOB-005`) | Pantalla/secciones de Cuenta (info personal, contacto, foto base64, contraseña) sin bug de dispose |
| Empresas | `GET/POST /api/companies`, `/me/memberships`, `/{id}`, `/{id}/members`, `/company-invitations/accept` | Selector básico; Crear/Aceptar ocultos con membresía | Selector con Crear + Aceptar siempre visibles, sectores/tamaños legibles, detalle miembros completo |
| Dashboard | `GET /api/evaluations/results/me`, `/dashboard/history/me` | Lista simple y filas | Gauge circular SVG/CustomPaint con logo, gráfico histórico barras/línea, tarjetas con madurez dinámica |
| Autodiagnóstico | `GET /structure/all`, `GET/POST /draft`, `POST /submit`, Evidencias | Preguntas con fuga de madurez, autosave sin auto-recovery, cámara sin recovery | Sin fuga de madurez, navegador de preguntas por ámbito/componente, modales de incompleto/confirmación, cámara recuperable, autosave resiliente |
| Análisis ASG | `GET /results/me`, `/{id}/results`, `/{id}/report/pdf`, `/history/me`, `/compare`, `/benchmark`, `POST /{id}/ai-explanation` | Resultados básicos + historial lista + benchmark texto | Gráficos `fl_chart` (barras horizontales, radar, línea evolución), comparación de evaluaciones, explicación IA, PDF |
| Mejora Continua | `GET/POST /ai-recommendations`, `POST /ai-recommendations/review`, CRUD `/improvement-actions`, `/progress` | Solo lista plan + crear + cambiar estado | Subtabs (`Recomendaciones` \| `Plan de mejora`), feedback + IA con revisión, búsqueda + filtro + contadores, Detalle + Edición completa (`BUG-MOB-008`) |
| Notificaciones | `GET /me`, `/me/center`, `/me/unread-count`, `PATCH /me/{id}/read`, `/preferences/me` | Centro básico | Agrupación leídas/no leídas, badges, preferencias claras |

## M10 - Revalidacion fisica y regresion final

Fecha: 2026-12-01.

### Validacion fisica

Dispositivo: Samsung Galaxy Tab S7 FE (SM-T733).
Android 14. Validacion reportada por el usuario.

| Identificador | Escenario | Resultado |
|---|---|---|
| BUG-MOB-001 | Recuperacion de camara y evidencias | PASS |
| BUG-MOB-002 | Contexto empresarial | PASS |
| BUG-MOB-003 | Autoguardado y reconexion | PASS |
| BUG-MOB-004 | Colores dinamicos de madurez | PASS |
| BUG-MOB-005 | Edicion de perfil | PASS |
| BUG-MOB-006 | Creacion de empresa | PASS |
| BUG-MOB-007 | Invitacion empresarial | PASS |
| BUG-MOB-008 | Edicion completa de acciones | PASS |

Resultado: 8/8 escenarios reportados como aprobados.
Sin observaciones adicionales reportadas.

### Regresion automatizada final

- Flutter: 3.29.0.
- Dart: 3.7.0.
- Formato Dart: 60 archivos, 0 cambios requeridos.
- Flutter Analyze: sin incidencias.
- Flutter Test: 43/43 pruebas aprobadas.
- Git diff check: aprobado.
- Backend y Frontend: sin cambios.
- Alcance M10: 39 archivos.
- Documentacion y skills M12 excluidas del checkpoint.

### Hallazgos posteriores

Los hallazgos identificados durante M12.01 no forman
parte de las ocho correcciones fisicas aprobadas:

- BUG-MOB-009: escala del radar ASG.
- BUG-MOB-010: distribucion del eje temporal.
- BUG-MOB-011: asociacion de indicadores en acciones,
  pendiente de verificar contra el contrato de API.
- BUG-MOB-012: procedencia e indicador en detalles,
  pendiente de verificar contra modelos y API.

Estos hallazgos permanecen abiertos para M12.

La aprobacion de M10 establece una base funcional
para el refinamiento visual posterior. No constituye
certificacion integral para produccion.
