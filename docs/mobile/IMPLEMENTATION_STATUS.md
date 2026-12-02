# MetricASG Mobile — Bitácora de implementación y matriz de aceptación (M10)

- **Rama**: `feat/mobile-mvp`
- **Commit base de M10**: `1dc6b6a` (`feat(mobile): implement MetricASG Flutter Android MVP`)
- **Proyecto**: `Mobile/metric_asg/` (`0.1.0+1`)
- **APK debug compilado**: `Mobile/metric_asg/build/app/outputs/flutter-apk/app-debug.apk`
- **Tamaño APK**: `220,811,965` bytes (`210.58 MB`)
- **SHA-256 APK**: `57D30CDA69BDABDB633931FBD303F96FADEC15A2FA91558B97970F3EB42ECA35`
- **Entorno verificado**: Flutter `3.29.0`, Dart `3.7.0`, Android SDK `35`, JDK `17`, NDK `27.0.12077973`
- **URL de API dev compilada**: `http://127.0.0.1:8000` (vía `--dart-define=API_BASE_URL=http://127.0.0.1:8000` para uso con `adb reverse tcp:8000 tcp:8000`)

---

## Correcciones M10 (BUG-MOB-001 a BUG-MOB-008)

> Nota honesta: Todas las correcciones están respaldadas por pruebas unitarias y de widgets con fixtures/mocks del contrato backend. Los bugs detectados en dispositivo físico permanecen en **pendiente de revalidación en dispositivo físico** hasta reinstalar el nuevo APK en `SM-T733`.

| ID | Severidad | Corrección implementada | Validación automatizada | Estado físico |
| --- | --- | --- | --- | --- |
| `BUG-MOB-001` | P0 | Persistencia de contexto de captura (`PendingCameraCaptureStore` en `SharedPreferences`), ruta automática a `/evaluation` tras reinicio de `MainActivity`, navegación exacta a `(ambitIndex, questionIndex)` y recuperación única con `ImagePicker.retrieveLostData()`. | `camera_recovery_test.dart` (2 pruebas) | Pendiente revalidación física |
| `BUG-MOB-002` | P0 | `companyContextProvider` dispara `loadMemberships()` inmediatamente si `authState` ya estaba autenticado al instanciarse, evita carreras y descarta respuestas obsoletas tras logout/cambio de sesión. | `company_context_test.dart` (2 pruebas) | Pendiente revalidación física |
| `BUG-MOB-003` | P0 | Recuperación automática acotada de borradores (`recoveryDelays`), recuperación al volver a primer plano (`WidgetsBindingObserver.resumed`) y al navegar entre preguntas, manteniendo contador local vs guardado en servidor. | `evaluation_autosave_test.dart` (5 pruebas) | Pendiente revalidación física |
| `BUG-MOB-004` | P1 | Componente `AsgMaturityBadge` separado del color del ámbito que consume `maturity_color` dinámico con contraste legible en Inicio y Análisis ASG. | `m10_parity_widget_test.dart` | Pendiente revalidación física |
| `BUG-MOB-005` | P0 | Refactores modales a `StatefulWidget` (`AppFormDialog`, `_EditProfileDialog`, `CreateCompanyDialog`, `ImprovementActionFormDialog`, `AcceptInvitationDialog`, `_ChangePasswordDialog`) liberando `TextEditingController` en `State.dispose()`. | `modal_lifecycle_test.dart` (2 pruebas) | Pendiente revalidación física |
| `BUG-MOB-006` | P1 | Acción `Crear empresa` accesible tanto en `CompanySelectorSheet` como en `CompanyScreen` aun con membresías activas. | `m10_parity_widget_test.dart` | Pendiente revalidación física |
| `BUG-MOB-007` | P1 | Acción `Ingresar invitación` accesible tanto en `CompanySelectorSheet` como en `CompanyScreen` aun con membresías activas. | `m10_parity_widget_test.dart` | Pendiente revalidación física |
| `BUG-MOB-008` | P1 | Edición completa de acciones de mejora (`PATCH` de título, brecha, descripción, prioridad, responsable, fecha meta y estado) y modal de detalle. | `modal_lifecycle_test.dart`, `m10_parity_widget_test.dart` | Pendiente revalidación física |

---

## Estado por módulo (M10.2 – M10.8)

| Módulo | Mejoras implementadas en M10 | Evidencia de validación |
| --- | --- | --- |
| Sistema de diseño & Nav | `AsgPageCanvas`, `AsgGlobalHeroCard` con gauge circular y logo blanco, `AsgAmbitMetricCard` + `AsgMaturityBadge`, `AppFormDialog`, `NavigationBar` (`< 840 dp`) y `NavigationRail` (`>= 840 dp`) | `responsive_matrix_widget_test.dart` (`320, 360, 390, 430, 600, 753, 1205 dp` a `1.3x`) |
| Auth & Cuenta | Login adaptativo de 2 columnas en tablet, `RegisterScreen` (`POST /api/auth/register`), foto base64 y `POST /api/auth/change-password` en `ProfileScreen` | `app_screens_widget_test.dart`, `m10_parity_widget_test.dart`, `modal_lifecycle_test.dart` |
| Empresas & Contexto | Selector con crear/invitación siempre disponibles, resolución de nombres de sector y tamaño, ficha completa de integrantes con email/cargo/rol/estado | `company_context_test.dart`, `m10_parity_widget_test.dart` |
| Inicio (Dashboard) | Gauge circular institucional, gráfica comparativa `fl_chart`, grid adaptativo 1/2/3 columnas, `AsgMaturityBadge` dinámico | `app_screens_widget_test.dart`, `responsive_matrix_widget_test.dart` |
| Autodiagnóstico & Evidencias | Eliminada fuga de `maturityName` en opciones, navegador modal de indicadores agrupado con acceso rápido a pendientes, modal accionable de evaluación incompleta, recuperación de cámara y autosave resiliente | `evaluation_autosave_test.dart`, `evaluation_widget_test.dart`, `camera_recovery_test.dart`, `m10_parity_widget_test.dart` |
| Análisis ASG | 4 subtabs (`Resultados`, `Evolución`, `Comparación`, `Benchmark`), gráficas `fl_chart` (barras, radar, línea histórica, comparativa peer), explicación IA (`POST /ai-explanation`), comparación entre ciclos (`/compare`) y descarga PDF | `analysis_improvement_widget_test.dart`, `responsive_matrix_widget_test.dart` |
| Mejora Continua | Subtabs (`Plan de mejora`, `Recomendaciones`), búsqueda + filtro con contadores, detalle y edición completa (`BUG-MOB-008`), recomendaciones IA con aceptación/rechazo (`/ai-recommendations`, `/review`) | `analysis_improvement_widget_test.dart`, `m10_parity_widget_test.dart` |
| Notificaciones | Agrupación en `No leídas` vs `Anteriores`, badges y marcado de lectura | `responsive_matrix_widget_test.dart` |

---

## Verificación técnica ejecutada

- `dart format --output=none --set-exit-if-changed lib test`: **PASS** (`60 files`, `0 changed`)
- `flutter analyze`: **PASS** (`No issues found!`)
- `flutter test --reporter expanded`: **PASS** (`43/43` pruebas unitarias y de widgets aprobadas, `0` omitidas)
- `flutter build apk --debug --dart-define=API_BASE_URL=http://127.0.0.1:8000`: **PASS**
- `git diff --check`: **PASS** (sin cambios fuera de `Mobile/metric_asg/` y `docs/mobile/`)
