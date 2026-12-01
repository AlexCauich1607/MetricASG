# MetricASG Mobile — reglas de agentes

Objetivo: entregar un MVP Android Flutter conectado al backend existente en un máximo objetivo de 3 días. No garantizar paridad web ni producción. El usuario aprueba cambios sensibles y merges.

## Límites
- Inspeccionar el repositorio en modo lectura antes de editar. Registrar HEAD, rama, git status, versiones de Flutter/Dart y flutter doctor. No limpiar, restaurar ni hacer stash de cambios ajenos.
- Crear una rama feat/mobile-mvp desde una referencia main actualizada y un worktree separado; no cambiar la rama del checkout web activo. Si no es posible, detener la escritura y explicar el bloqueo. No usar git reset --hard, clean, force push, merge automático ni modificar ramas ajenas.
- Escribir únicamente en Mobile/metric_asg/ y, si se acuerda, docs/mobile/. No tocar Backend/, Frontend/, CI global ni base de datos sin aprobación específica. No instalar herramientas globales ni cambiar configuración del sistema sin permiso.
- Usar exclusivamente ambiente de desarrollo y cuentas de prueba. No leer ni mostrar secretos innecesarios, copiar .env, subir tokens, almacenar contraseñas ni registrar cabeceras o contenido sensible. Nunca enviar datos reales a servicios externos no autorizados. No desactivar TLS ni permisos del servidor para resolver bloqueos.
- API, metodología, puntuaciones, disponibilidad de evaluación y autorización son autoridad del backend. No inventar endpoints, datos, niveles ni cálculos. No usar mocks en ejecución real; mocks etiquetados solo en tests o modo demo separado.
- Aislar datos por empresa y usuario, borrar caché y cancelar peticiones al cambiar contexto o cerrar sesión; no permitir cambio de empresa durante evaluación activa sin resolver guardado/salida según contrato web.
- Agentes concurrentes: coordinador define contratos y archivos comunes primero. Cada agente posee un conjunto de archivos disjunto, preferentemente worktree propio; coordinador integra cambios después de validar. No escribir simultáneamente pubspec, router, tema o contratos compartidos.
- Comandos locales seguros (lectura, format, analyze, test, build debug) pueden automatizarse según permisos del entorno. Acciones destructivas, instalación global, cambios backend, publicación, credenciales y operaciones remotas requieren aprobación.

## Forma de trabajo
1. Leer MOBILE_SPEC.md, IMPLEMENTATION_PLAN.md y ACCEPTANCE_CRITERIA.md.
2. Inspeccionar rutas, servicios Angular, esquemas/controladores FastAPI, pruebas, tokens y activos. Documentar matriz de endpoints: método, ruta, auth, contexto empresa, request/response, errores, fuente archivo:línea y estado verificado. No exponer secretos.
3. Entregar un plan breve con bloqueos y seguir autónomamente dentro de límites. Preguntar solo si una decisión irreversible o bloqueo real impide avanzar; continuar tareas independientes.
4. Implementar cortes verticales P0 antes de P1. Validar cada uno con formato, análisis, tests y evidencia de integración cuando haya entorno disponible.
5. Mantener docs/mobile o Mobile/metric_asg/docs/ con estado por módulo: no iniciado, implementado, probado con mock, probado con API, bloqueado. Reportar diferencias y deuda; nunca declarar éxito sin evidencia.
6. Al finalizar, entregar ruta del APK si existe, comandos reproducibles, resultados reales, limitaciones y cambios Git. No hacer push/PR/merge sin autorización.
