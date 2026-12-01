# MetricASG Mobile (Android v0.1.0)

Cliente móvil Flutter para Android conectado al backend FastAPI existente de MetricASG.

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
flutter test
flutter build apk --debug --dart-define=API_BASE_URL=http://10.0.2.2:8000
```

> Nota: sustituye `http://10.0.2.2:8000` por la URL de desarrollo real de tu red (por ejemplo `http://192.168.x.x:8000` o `https://dev-api.tu-dominio`) al compilar para un dispositivo físico.

Ubicación esperada del APK debug:
`Mobile/metric_asg/build/app/outputs/flutter-apk/app-debug.apk`

## Instalación en teléfono Android

1. Activa la **Depuración USB** en el teléfono Android y conéctalo por USB (o usa `adb devices` para verificarlo).
2. Instala el APK compilado con:
   ```powershell
   adb install -r Mobile/metric_asg/build/app/outputs/flutter-apk/app-debug.apk
   ```

## Arquitectura

- `lib/app/`: configuración de entorno (`AppEnv`), enrutamiento (`GoRouter`), tema Material 3 y tokens oficiales (`#00245D`, `#5D9732`, `#37AB48`, `#1565C0`, `#4527A0`).
- `lib/core/`: cliente HTTP (`Dio`) con manejo de cookies `HttpOnly` (`refresh_token`), renovación *single-flight*, aislamiento de origen, cancelación por contexto/logout y almacenamiento cifrado (`flutter_secure_storage`).
- `lib/features/`: módulos por funcionalidad (`auth`, `company`, `dashboard`, `evaluation`, `evidence`, `analysis`, `improvement`, `notifications`).
