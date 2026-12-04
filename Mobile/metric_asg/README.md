# MetricASG Mobile (Android v0.1.0)

Cliente móvil Flutter para Android conectado al backend FastAPI existente de MetricASG, alineado visual y funcionalmente con el portal web modernizado.

## Requisitos previos

- Flutter `3.29.0` (Dart `3.7.0`)
- Android SDK `35` y JDK `17`
- Backend FastAPI de desarrollo accesible por red (HTTP solo permitido en `debug`; HTTPS obligatorio en `release`)

## Configuración de entorno

La URL base del backend se inyecta en tiempo de compilación mediante `--dart-define=API_BASE_URL=...`:

```powershell
cd Mobile/metric_asg
flutter pub get
```

Si la aplicación se compila sin `API_BASE_URL`, mostrará un aviso claro en Login sin utilizar URLs inventadas ni de producción.

## Comandos de validación y compilación

```powershell
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test --reporter expanded
flutter build apk --debug --dart-define=API_BASE_URL=http://127.0.0.1:8000
```

> Nota para dispositivo físico por USB: ejecuta `adb reverse tcp:8000 tcp:8000` antes de abrir la app compilada con `http://127.0.0.1:8000` para enlazar el backend local con la tableta o teléfono.

Ubicación esperada del APK debug:
`Mobile/metric_asg/build/app/outputs/flutter-apk/app-debug.apk`

## Instalación en dispositivo Android

```powershell
adb reverse tcp:8000 tcp:8000
adb install -r Mobile/metric_asg/build/app/outputs/flutter-apk/app-debug.apk
```

## Arquitectura

- `lib/app/`: configuración de entorno (`AppEnv`), enrutamiento adaptativo (`GoRouter` con `NavigationBar` y `NavigationRail`), tema Material 3 y tokens oficiales (`#00245D`, `#5D9732`, `#37AB48`, `#1565C0`, `#4527A0`).
- `lib/core/`: cliente HTTP (`Dio`) con manejo de cookies `HttpOnly` (`refresh_token`), renovación *single-flight*, aislamiento de origen, cancelación por contexto/logout, almacenamiento cifrado (`flutter_secure_storage`) y sistema de diseño (`AsgPageCanvas`, `AsgGlobalHeroCard`, `AsgMaturityBadge`, `AppFormDialog`).
- `lib/features/`: módulos por funcionalidad (`auth` incluyendo registro y cambio de contraseña, `company`, `dashboard`, `evaluation`, `evidence` incluyendo recuperación tras reinicio de cámara, `analysis` con gráficas `fl_chart`, comparación y explicación IA, `improvement` con edición completa y revisión de recomendaciones IA, `notifications`).
