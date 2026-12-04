# Plan acelerado — 2 a 3 días

## Decisiones provisionales
Flutter/Dart, Material 3, Android. Riverpod, GoRouter, Dio y almacenamiento seguro son candidatos; elegir versiones compatibles tras inspección local y evitar dependencias innecesarias. No fijar versiones sin verificar. No duplicar modelo de negocio en Dart. Arquitectura pragmática por feature (presentation, data, models; domain solo si aporta valor). Configurar API_BASE_URL por dart-define; validar conectividad con emulador (10.0.2.2 solo para host local Android estándar, si aplica) o teléfono en red de pruebas. HTTP local únicamente en configuración debug acotada si necesario, nunca relajar TLS release. No hardcodear URLs de producción.

## Día 1 — infraestructura y corte vertical
1. Preflight: git status/HEAD, worktree aislado, flutter doctor, Android SDK/dispositivo, API de desarrollo, cuenta autorizada de prueba. Confirmar que el entorno compila. Inventario de contratos y diseño.
2. Coordinador crea Mobile/metric_asg/, config, cliente API, manejo de errores, sesión y contexto empresarial, router, tema y componentes base. Establecer interfaces antes de paralelizar.
3. Agentes implementan login/empresa y dashboard en archivos separados. Probar login real, cambio empresa, datos reales y logout. Compilar APK debug inicial.
4. Si backend inaccesible, documentar bloqueo; avanzar UI/test con mocks explícitos sin declarar integración real.

## Día 2 — operación ASG
1. Agente evaluación: flujo de preguntas, autosave, reanudación, disponibilidad, finalización, conflictos y salida segura.
2. Agente evidencia: permisos/tipos, adjuntos y manejo de errores, integración con evaluación mediante interfaz acordada; cámara solo después de archivo base.
3. Agente análisis: resultados y recomendaciones de evaluación finalizada, estados sin datos. Coordinador integra y verifica corte completo con cuenta de prueba y evaluación elegible, sin tocar producción.
4. Si no hay evaluación elegible, no alterar fechas ni reglas; pruebas de widget/contrato con fixtures y reportar integración pendiente.

## Día 3 — seguimiento y cierre
1. Plan de mejora y perfil básico; si P0 estable, elegir P1 de mayor valor: historial, notificaciones internas, cámara, comparación, benchmarking, onboarding, PDF o IA según dificultad real.
2. Reservar al menos últimas 3–4 horas para pruebas, correcciones y APK. No introducir módulos nuevos durante estabilización.
3. Entregar APK debug instalable, instrucciones de entorno, matriz de verificación, lista de pendientes y git diff. APK debug es para pruebas, no distribución productiva.

## Paralelización
Coordinador es único dueño de pubspec, router, cliente HTTP, sesión, tema y composición de módulos. Agente A auth/empresa; B inicio; C evaluación; D evidencias; E análisis; F mejora/perfil. No iniciar dependencia antes de contrato estable. Si cuotas o worktrees impiden concurrencia, ejecutar secuencialmente por prioridad, reducir P1. No se presupone acceso a seis agentes.

## Checkpoints humanos mínimos
- Inicio: aprobar alcance, entorno de prueba y rama; proporcionar credenciales por mecanismo local seguro, no en prompt ni archivos.
- Fin día 1: confirmar acceso y aspecto en emulador/dispositivo.
- Fin día 2: verificar evaluación y resultados si elegibles.
- Fin día 3: aprobar APK y cambios; decidir PR. No estimar ahorro como garantía; disponibilidad y errores pueden aumentar intervención.

## Preflight sugerido en PowerShell (lectura)
```powershell
Set-Location 'C:\Users\alexc\Documents\Alex\Projects\MetricASG'
git status --short
git branch --show-current
git log -1 --oneline
flutter --version
flutter doctor -v
flutter devices
```
Tras revisar salida, crear worktree desde main actualizado (sin cambiar checkout original):
```powershell
git fetch origin main
git worktree add -b feat/mobile-mvp ..\MetricASG-Mobile origin/main
```
Si rama/directorio existe, inspeccionar y reutilizar solo con aprobación; nunca borrar. Si la HU activa contiene contratos imprescindibles aún no fusionados, elegir una referencia compatible tras autorización, no copiar cambios sin revisar. Abrir el worktree en Antigravity, no el checkout web.
