# MetricASG Mobile — Bitácora de implementación y matriz de aceptación

- **Rama**: `feat/mobile-mvp`
- **Commit base**: `290d902`
- **Proyecto**: `Mobile/metric_asg/` (`0.1.0+1`)
- **APK debug compilado**: `Mobile/metric_asg/build/app/outputs/flutter-apk/app-debug.apk`
- **Entorno verificado**: Flutter `3.29.0`, Dart `3.7.0`, Android SDK `35`, JDK `17.0.11` (JBR Android Studio), NDK `27.0.12077973`
- **URL de API dev**: No proporcionada (`API_BASE_URL` inyectable mediante `--dart-define`)

## Estado por módulo

| Módulo | Prioridad | Estado | Evidencia de validación |
|---|---|---|---|
| Infraestructura & Core | P0 | Implementado y verificado (fixtures/mocks) | `auth_api_client_test.dart`: refresh single-flight, rotación cookie, bloqueo host ajeno, HTTPS release, no replay en mutables, limpieza al expirar |
| Autenticación & Perfil | P0 + P1 | Implementado y verificado (widget/unit) | `app_screens_widget_test.dart`, `responsive_matrix_widget_test.dart`: login 320 dp + toggle contraseña + teclado; edición de perfil (`PUT /api/users/profile/me`) |
| Empresas & Contexto | P0 + P1 | Implementado y verificado (unit/widget) | `company_and_models_test.dart`, `responsive_matrix_widget_test.dart`: 0/1/N empresas, roles, bloqueo durante evaluación, onboarding y miembros |
| Inicio (Dashboard) | P0 | Implementado y verificado (widget) | `app_screens_widget_test.dart`, `responsive_matrix_widget_test.dart`: 320/360/390/430 dp con escala `1.3x`, estados 0/error/success, CTA por rol y periodo |
| Evaluación & Autosave | P0 | Implementado y verificado (unit + widget) | `evaluation_autosave_test.dart`, `evaluation_widget_test.dart`: mapa completo, serialización con revisiones locales, bloqueo evidencias/submit, `PopScope`, sin doble submit |
| Evidencias | P0 + P1 | Implementado y verificado (unit) | `company_and_models_test.dart`: `COMMENT`, `URL` (`https://`), `FILE` (`.pdf/.png/.jpg`, `<=10 MB`), descarga temporal privada, cámara/galería (`image_picker`) |
| Análisis (Resultados, Historial, Benchmark, PDF) | P0 + P1 | Implementado y verificado (widget/unit) | `analysis_improvement_widget_test.dart`, `responsive_matrix_widget_test.dart`: resultados, feedback por ámbito, evolución, benchmarking y descarga PDF backend |
| Plan de Mejora | P0 + P1 | Implementado y verificado (widget/unit) | `analysis_improvement_widget_test.dart`: selector explícito `evaluationId`, progreso, filtro, permisos `AUDITOR` vs `ASG_MANAGER`, `PATCH` estado y `POST` creación |
| Centro de Notificaciones | P1 | Implementado y verificado (widget/análisis) | `responsive_matrix_widget_test.dart`: `/me/center`, `/me/unread-count`, `PATCH /me/{id}/read` |

## Matriz de criterios de aceptación (A01–A16)

> Nota: Las pruebas ejecutadas usan mocks/fixtures derivados de los esquemas reales del backend. Ninguna prueba se reporta como integración real con servidor vivo mientras no se proporcione `API_BASE_URL` ni dispositivo Android físico.

| ID | Criterio | Estado | Evidencia |
|---|---|---|---|
| A01 | Compilación Android, cero errores de análisis y tests pasan | **PASS** | `dart format --output=none --set-exit-if-changed lib test` (0 cambios), `flutter analyze` (0 issues), `flutter test --reporter expanded` (28/28 aprobadas), `flutter build apk --debug` (exit 0) |
| A02 | Login real; errores sin filtrar secretos; logout elimina sesión | **BLOCKED** (integración real) / **PASS** (widget/unit) | UI y cliente probados con fixtures (`auth_api_client_test.dart`, `app_screens_widget_test.dart`); pendiente servidor dev |
| A03 | Almacenamiento seguro de tokens; sin contraseñas ni logs sensibles | **PASS** (revisión + unit) | `SecureSessionStore` con `EncryptedSharedPreferences`, `allowBackup=false`, sin logging de headers/tokens/passwords |
| A04 | Empresas 0/1/N; aislamiento en cambio de empresa; permisos intactos | **BLOCKED** (integración real) / **PASS** (unit/widget) | `CompanyContextNotifier` cancela `CancelToken` y aumenta `contextRevision`; `evaluation_autosave_test.dart` verifica invalidación |
| A05 | Dashboard refleja scores /10, madurez, periodo y disponibilidad CTA | **BLOCKED** (integración real) / **PASS** (unit/widget) | `EvaluationAvailability` y `DashboardScreen` probados con fixtures en `company_and_models_test.dart` y `app_screens_widget_test.dart` |
| A06 | Estados claros sin evaluación, carga, error, sin permiso y reintento | **PASS** | `AsgUiState` y estados explícitos cubiertos en `app_screens_widget_test.dart` y `responsive_matrix_widget_test.dart` |
| A07 | Evaluación inicia/continúa; preguntas reales; autosave confirmado | **BLOCKED** (integración real) / **PASS** (unit/widget) | `evaluation_autosave_test.dart` y `evaluation_widget_test.dart` verifican flujo completo y reanudación |
| A08 | Fallo de red visible, sin pérdida silenciosa, salida protegida | **PASS** | `evaluation_autosave_test.dart` (revisión local + error + retry) y `PopScope` probado en `evaluation_widget_test.dart` |
| A09 | Finalización explícita, evita doble envío, backend fija resultado | **BLOCKED** (integración real) / **PASS** (unit) | `_submitLock` y bloqueo ante errores/pendientes verificados en `evaluation_autosave_test.dart` |
| A10 | Evidencias válidas/inválidas, carga/error, sin fuga entre empresas | **BLOCKED** (integración real) / **PASS** (unit) | `EvidenceValidator` y gating `canEditEvidenceFor` verificados en pruebas unitarias |
| A11 | Resultados y recomendaciones reales sin recálculo local | **BLOCKED** (integración real) / **PASS** (widget/unit) | `EvaluationResult.fromJson` y `AnalysisScreen` verificados con fixtures reales del backend |
| A12 | Plan vinculado a `evaluationId` explícito; actualización autorizada | **BLOCKED** (integración real) / **PASS** (widget/unit) | Selector explícito y diferenciación `AUDITOR` vs `ASG_MANAGER` verificados en `analysis_improvement_widget_test.dart` |
| A13 | Perfil básico y logout accesibles; sin pantallas simuladas | **PASS** | `ProfileScreen` conectado a `/api/users/profile/me` y `/api/auth/logout`; navegación limpia |
| A14 | Diseño legible a 320/360/390/430 dp, texto ampliado y teclado | **PASS** | `responsive_matrix_widget_test.dart` (320, 360, 390, 430 dp a `1.3x` + teclado en `LoginScreen` a 320 dp) |
| A15 | Sin cambios no autorizados en `Backend/`/`Frontend/` ni secretos | **PASS** | Verificado vía `git status --short` |
| A16 | APK debug generado e instalado en Android de prueba | **PASS** (compilación) / **NOT RUN** (instalación física) | `Mobile/metric_asg/build/app/outputs/flutter-apk/app-debug.apk` compilado; sin teléfono conectado |

## Bloqueos restantes
1. **API de desarrollo (`API_BASE_URL`)**: pendiente URL y cuenta de prueba para ejecutar pruebas de integración reales (`A02`, `A04`, `A05`, `A07`, `A09`, `A10`, `A11`, `A12`).
2. **Dispositivo físico Android**: pendiente conexión por USB (`adb install`) para validar instalación y smoke test en teléfono real (`A16`).
